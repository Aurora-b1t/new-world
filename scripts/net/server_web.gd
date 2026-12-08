extends RefCounted

## 专用服务器只读 Web 面板（v2.7）：极简 HTTP/1.1 服务，不依赖任何第三方框架。
##
## 只暴露三个只读端点，不做写入/管理操作：
##   GET /               → 自动刷新的 HTML 状态页
##   GET /status.json    → 与 UDP 状态查询同构的 JSON 快照
##   GET /log            → 最近的事件/运行日志镜像（纯文本）
##
## 设计要点：
##   * TCPServer + StreamPeerTCP 轮询，全在主线程完成，不引入线程安全风险；
##   * 请求体上限 4 KB、连接数上限 8、响应写完后短暂 hold 再断开，避免截断；
##   * 解析与路由都是静态纯函数，便于无头门禁直接断言。

const MAX_CLIENTS := 8
const MAX_REQUEST_BYTES := 4096
const RESPONSE_HOLD_MS := 250

var server: TCPServer = null
var port := 0
var bind_address := "0.0.0.0"
var bound := false
var last_error := ""
var served_total := 0

var _clients := {}   # instance_id -> {peer, buf, sent_at}

## 开始监听；端口非法或占用时返回 false，并把原因写进 last_error
func listen(p_port: int, p_bind := "0.0.0.0") -> bool:
	if p_port <= 0 or p_port >= 65536:
		last_error = "端口不合法：%d" % p_port
		return false
	stop()
	server = TCPServer.new()
	var err := server.listen(p_port, p_bind)
	if err != OK:
		last_error = "无法监听 TCP %d（错误码 %d，端口被占用？）" % [p_port, err]
		server = null
		return false
	port = p_port
	bind_address = p_bind
	bound = true
	last_error = ""
	return true

func stop() -> void:
	bound = false
	if server != null:
		server.stop()
		server = null
	for k in _clients.keys():
		var c: Dictionary = _clients[k]
		var pr: StreamPeerTCP = c.get("peer", null)
		if pr != null:
			pr.disconnect_from_host()
	_clients.clear()

func client_count() -> int:
	return _clients.size()

## 读取并响应所有待处理连接；返回本帧响应的请求数。
## status_cb() -> Dictionary；log_cb() -> Array[String]。
func poll(status_cb: Callable, log_cb: Callable) -> int:
	if not bound or server == null:
		return 0
	while server.is_connection_available() and _clients.size() < MAX_CLIENTS:
		var peer: StreamPeerTCP = server.take_connection()
		if peer == null:
			break
		_clients[peer.get_instance_id()] = {"peer": peer, "buf": "", "sent_at": -1}
	var now := Time.get_ticks_msec()
	var served := 0
	for key in _clients.keys():
		var c: Dictionary = _clients[key]
		var pr: StreamPeerTCP = c.get("peer", null)
		if pr == null:
			_clients.erase(key)
			continue
		pr.poll()
		if pr.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_clients.erase(key)
			continue
		if int(c.get("sent_at", -1)) >= 0:
			# 已回包：等对端把数据读走再断开（直接 disconnect 可能丢最后一段）
			if now - int(c.get("sent_at", 0)) >= RESPONSE_HOLD_MS:
				pr.disconnect_from_host()
				_clients.erase(key)
			continue
		var avail := pr.get_available_bytes()
		if avail > 0:
			var chunk: Array = pr.get_partial_data(mini(avail, MAX_REQUEST_BYTES))
			if int(chunk[0]) == OK:
				c["buf"] = str(c.get("buf", "")) + (chunk[1] as PackedByteArray).get_string_from_utf8()
		var buf := str(c.get("buf", ""))
		if buf.length() > MAX_REQUEST_BYTES:
			pr.disconnect_from_host()
			_clients.erase(key)
			continue
		var stripped := buf.strip_edges()
		if stripped == "":
			continue
		# 头部不完整就继续等（真实浏览器可能分片发送）
		if buf.find("\r\n\r\n") < 0 and buf.find("\n\n") < 0:
			continue
		var req := parse_request(buf)
		var status: Dictionary = {}
		var logs: Array = []
		if status_cb.is_valid():
			var sres = status_cb.call()
			if typeof(sres) == TYPE_DICTIONARY:
				status = sres
		if log_cb.is_valid():
			var lres = log_cb.call()
			if typeof(lres) == TYPE_ARRAY:
				logs = lres
		var resp := response_for(req, status, logs)
		var bytes := http_bytes(int(resp.get("code", 200)), str(resp.get("ctype", "text/plain")),
			str(resp.get("body", "")))
		var perr := pr.put_data(bytes)
		if int(perr) != OK:
			pr.disconnect_from_host()
			_clients.erase(key)
			continue
		c["sent_at"] = now
		served += 1
	served_total += served
	return served

# ---------------------------------------------------------------- 纯函数（可单测）
static func parse_request(raw: String) -> Dictionary:
	var line_end := raw.find("\r\n")
	if line_end < 0:
		line_end = raw.find("\n")
	if line_end < 0:
		return {}
	var first := raw.substr(0, line_end).strip_edges()
	var parts := first.split(" ", false)
	if parts.size() < 2:
		return {}
	var method := str(parts[0]).to_upper()
	var target := str(parts[1])
	var path := target
	var q := path.find("?")
	if q >= 0:
		path = path.substr(0, q)
	return {"method": method, "path": path, "target": target, "line": first}

## 路由：只允许 GET；未知路径 404；非 GET 405（只读面板不提供写接口）
static func response_for(req: Dictionary, status: Dictionary, log_lines: Array) -> Dictionary:
	var method := str(req.get("method", ""))
	if method != "GET":
		return {"code": 405, "ctype": "application/json; charset=utf-8",
			"body": JSON.stringify({"error": "read-only server", "code": 405})}
	match str(req.get("path", "")):
		"/", "/index.html":
			return {"code": 200, "ctype": "text/html; charset=utf-8", "body": html_page(status)}
		"/status.json", "/status":
			return {"code": 200, "ctype": "application/json; charset=utf-8",
				"body": JSON.stringify(status)}
		"/log", "/log.txt":
			return {"code": 200, "ctype": "text/plain; charset=utf-8",
				"body": "\n".join(log_lines)}
		_:
			return {"code": 404, "ctype": "application/json; charset=utf-8",
				"body": JSON.stringify({"error": "not found", "code": 404})}

static func reason_of(code: int) -> String:
	match code:
		200:
			return "OK"
		404:
			return "Not Found"
		405:
			return "Method Not Allowed"
		_:
			return "OK"

static func http_bytes(code: int, ctype: String, body: String) -> PackedByteArray:
	var payload := body.to_utf8_buffer()
	var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\n" % [
		code, reason_of(code), ctype, payload.size()]
	head += "Connection: close\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\n\r\n"
	return head.to_utf8_buffer() + payload

## 只读状态页（5 秒自动刷新；无脚本、无外链，弱网也能看）
static func html_page(status: Dictionary) -> String:
	var rows := ""
	rows += _html_row("房间", str(status.get("room", "?")))
	rows += _html_row("版本", str(status.get("version", "?")))
	rows += _html_row("进度", "第 %d 天 · 速度 %d" % [int(status.get("day", 0)), int(status.get("speed", 0))])
	rows += _html_row("人口", "%d 人 · 玩家 %d/%d" % [int(status.get("pop", 0)),
		int(status.get("players", 0)), int(status.get("max", 0))])
	rows += _html_row("食物储备", "%.1f 天" % float(status.get("food_days", 0.0)))
	rows += _html_row("平均心情", "%d" % int(status.get("avg_mood", 0)))
	rows += _html_row("已研究", "%d 项" % int(status.get("techs", 0)))
	rows += _html_row("敌对单位", "%d" % int(status.get("raiders", 0)))
	rows += _html_row("房间密码", "有" if bool(status.get("password", false)) else "无")
	rows += _html_row("结局状态", "已结算" if bool(status.get("over", false)) else "进行中")
	var events: Array = status.get("events", [])
	if not events.is_empty():
		var lis := ""
		for i in range(maxi(0, events.size() - 8), events.size()):
			lis += "<li>" + _html_escape(str(events[i])) + "</li>"
		rows += "<tr><td class=\"k\">最近事件</td><td><ul>" + lis + "</ul></td></tr>"
	return "<!doctype html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\">" \
		+ "<meta http-equiv=\"refresh\" content=\"5\">" \
		+ "<title>新世界 · 只读服务器面板</title>" \
		+ "<style>body{background:#0e120e;color:#d8e0cc;font-family:system-ui,-apple-system,sans-serif;" \
		+ "margin:24px;line-height:1.5}h1{font-size:17px;color:#e8c86a}" \
		+ "table{border-collapse:collapse;margin-top:10px}td{padding:2px 14px 2px 0;vertical-align:top}" \
		+ ".k{color:#8fa080}ul{margin:0;padding-left:18px;color:#b8c4a8}" \
		+ ".note{color:#6f7d64;font-size:12px;margin-top:16px}</style></head><body>" \
		+ "<h1>新世界：失落的远征 · 只读服务器面板</h1>" \
		+ "<table>" + rows + "</table>" \
		+ "<p class=\"note\">每 5 秒自动刷新 · 只读面板（/status.json 取 JSON，/log 取运行日志）</p>" \
		+ "</body></html>"

static func _html_row(k: String, v: String) -> String:
	return "<tr><td class=\"k\">%s</td><td>%s</td></tr>" % [_html_escape(k), _html_escape(v)]

static func _html_escape(s: String) -> String:
	return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
