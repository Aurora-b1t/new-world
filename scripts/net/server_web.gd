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
var token := ""       # 可选访问口令（--web-token）；为空表示不校验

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
## status_cb() -> Dictionary；log_cb() -> Array[String]；history_cb() -> Array（可选）。
func poll(status_cb: Callable, log_cb: Callable, history_cb := Callable()) -> int:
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
		var hist: Array = []
		if status_cb.is_valid():
			var sres = status_cb.call()
			if typeof(sres) == TYPE_DICTIONARY:
				status = sres
		if log_cb.is_valid():
			var lres = log_cb.call()
			if typeof(lres) == TYPE_ARRAY:
				logs = lres
		if history_cb.is_valid():
			var hres = history_cb.call()
			if typeof(hres) == TYPE_ARRAY:
				hist = hres
		var resp := response_for(req, status, logs, hist, token)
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
	var query := {}
	var q := target.find("?")
	if q >= 0:
		path = target.substr(0, q)
		for pair in target.substr(q + 1).split("&", false):
			var kv := str(pair).split("=", true, 1)
			if kv.size() >= 1 and str(kv[0]) != "":
				query[_url_decode(str(kv[0]))] = _url_decode(str(kv[1])) if kv.size() > 1 else ""
	return {"method": method, "path": path, "target": target, "line": first,
		"query": query, "token": str(query.get("token", ""))}

static func _url_decode(s: String) -> String:
	var out := ""
	var i := 0
	while i < s.length():
		var ch := s[i]
		if ch == "%" and i + 2 < s.length():
			var hex := s.substr(i + 1, 2)
			if hex.is_valid_hex_number():
				out += char(hex.hex_to_int())
				i += 3
				continue
		if ch == "+":
			out += " "
		else:
			out += ch
		i += 1
	return out

## 路由：只允许 GET；未知路径 404；非 GET 405（只读面板不提供写接口）。
## 配置了访问口令（token）时，所有端点都要求 ?token=...，否则 401。
static func response_for(req: Dictionary, status: Dictionary, log_lines: Array,
		history: Array = [], token: String = "") -> Dictionary:
	var method := str(req.get("method", ""))
	if method != "GET":
		return {"code": 405, "ctype": "application/json; charset=utf-8",
			"body": JSON.stringify({"error": "read-only server", "code": 405})}
	if token != "" and str(req.get("token", "")) != token:
		return {"code": 401, "ctype": "application/json; charset=utf-8",
			"body": JSON.stringify({"error": "token required", "code": 401})}
	match str(req.get("path", "")):
		"/", "/index.html":
			return {"code": 200, "ctype": "text/html; charset=utf-8",
				"body": html_page(status, history, token != "")}
		"/status.json", "/status":
			return {"code": 200, "ctype": "application/json; charset=utf-8",
				"body": JSON.stringify(status)}
		"/history.json", "/history":
			return {"code": 200, "ctype": "application/json; charset=utf-8",
				"body": JSON.stringify({"n": history.size(), "history": history})}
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
		401:
			return "Unauthorized"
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

## 只读状态页（5 秒自动刷新；无脚本、无外链，弱网也能看）。
## v2.8：附带最近 30 天食物/心情的内联 SVG 趋势图（/history.json 同时提供原始数据）。
static func html_page(status: Dictionary, history: Array = [], auth := false) -> String:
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
	# 历史曲线（最近 30 天快照）：存粮 / 心情 / 人口 / 财富（v2.9 扩展后两项）
	if not history.is_empty():
		var food_vals: Array = []
		var mood_vals: Array = []
		var pop_vals: Array = []
		var wealth_vals: Array = []
		for e in history:
			if typeof(e) != TYPE_DICTIONARY:
				continue
			food_vals.append(float(e.get("food", 0.0)))
			mood_vals.append(float(e.get("mood", 0.0)))
			pop_vals.append(float(e.get("pop", 0.0)))
			wealth_vals.append(float(e.get("wealth", 0.0)))
		if food_vals.size() > 30:
			var cut := food_vals.size() - 30
			food_vals = food_vals.slice(cut)
			mood_vals = mood_vals.slice(cut)
			pop_vals = pop_vals.slice(cut)
			wealth_vals = wealth_vals.slice(cut)
		var fmax := 1.0
		for v in food_vals:
			fmax = maxf(fmax, float(v))
		var pmax := 1.0
		for v2 in pop_vals:
			pmax = maxf(pmax, float(v2))
		var wmax := 1.0
		for v3 in wealth_vals:
			wmax = maxf(wmax, float(v3))
		var chart := "<div class=\"chart\">"
		chart += "<div><span class=\"k\">存粮</span>" + _sparkline(food_vals, fmax, "#e8c86a") + "</div>"
		chart += "<div><span class=\"k\">心情</span>" + _sparkline(mood_vals, 100.0, "#8ac060") + "</div>"
		chart += "<div><span class=\"k\">人口</span>" + _sparkline(pop_vals, pmax, "#8ab4e8") + "</div>"
		chart += "<div><span class=\"k\">财富</span>" + _sparkline(wealth_vals, wmax, "#c8a0e8") + "</div>"
		chart += "</div>"
		rows += "<tr><td class=\"k\">历史趋势</td><td>" + chart + "</td></tr>"
	var events: Array = status.get("events", [])
	if not events.is_empty():
		var lis := ""
		for i in range(maxi(0, events.size() - 8), events.size()):
			lis += "<li>" + _html_escape(str(events[i])) + "</li>"
		rows += "<tr><td class=\"k\">最近事件</td><td><ul>" + lis + "</ul></td></tr>"
	var note := "每 5 秒自动刷新 · 只读面板（/status.json、/history.json、/log）"
	if auth:
		note += " · 已启用访问口令"
	return "<!doctype html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\">" \
		+ "<meta http-equiv=\"refresh\" content=\"5\">" \
		+ "<title>新世界 · 只读服务器面板</title>" \
		+ "<style>body{background:#0e120e;color:#d8e0cc;font-family:system-ui,-apple-system,sans-serif;" \
		+ "margin:24px;line-height:1.5}h1{font-size:17px;color:#e8c86a}" \
		+ "table{border-collapse:collapse;margin-top:10px}td{padding:2px 14px 2px 0;vertical-align:top}" \
		+ ".k{color:#8fa080}ul{margin:0;padding-left:18px;color:#b8c4a8}" \
		+ ".chart{display:flex;gap:20px;flex-wrap:wrap}.chart svg{vertical-align:middle}" \
		+ ".note{color:#6f7d64;font-size:12px;margin-top:16px}</style></head><body>" \
		+ "<h1>新世界：失落的远征 · 只读服务器面板</h1>" \
		+ "<table>" + rows + "</table>" \
		+ "<p class=\"note\">" + note + "</p>" \
		+ "</body></html>"

## 内联 SVG 折线（无脚本、无外链）：values 为数值序列，maxv 为纵轴上限
static func _sparkline(values: Array, maxv: float, color: String) -> String:
	var w := 260.0
	var h := 44.0
	var pad := 3.0
	if values.is_empty():
		return "<svg width=\"260\" height=\"44\"></svg>"
	var n := values.size()
	var pts := ""
	for i in n:
		var x: float = pad + (w - pad * 2.0) * (float(i) / float(maxi(1, n - 1)))
		var v: float = clampf(float(values[i]) / maxf(0.001, maxv), 0.0, 1.0)
		var y: float = h - pad - v * (h - pad * 2.0)
		pts += "%.1f,%.1f " % [x, y]
	var last := float(values[n - 1])
	return "<svg width=\"260\" height=\"44\" viewBox=\"0 0 260 44\">" \
		+ "<line x1=\"0\" y1=\"%.1f\" x2=\"260\" y2=\"%.1f\" stroke=\"#2a3324\" stroke-width=\"1\"/>" \
		% [h - pad, h - pad] \
		+ "<polyline points=\"" + pts.strip_edges() + "\" fill=\"none\" stroke=\"" + color \
		+ "\" stroke-width=\"1.6\"/></svg> <span class=\"k\">%.1f</span>" % last

static func _html_row(k: String, v: String) -> String:
	return "<tr><td class=\"k\">%s</td><td>%s</td></tr>" % [_html_escape(k), _html_escape(v)]

static func _html_escape(s: String) -> String:
	return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
