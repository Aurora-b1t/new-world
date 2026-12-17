extends RefCounted

## 专用服务器只读 Web 面板（v2.7；v2.10 运维扩展）：极简 HTTP/1.1 服务，不依赖任何第三方框架。
##
## 只暴露只读端点，不做写入/管理操作：
##   GET /               → 自动刷新的 HTML 状态页（v2.10：事件时间线 + 访问摘要）
##   GET /status.json    → 与 UDP 状态查询同构的 JSON 快照（NWQ1 协议字段，勿动）
##   GET /history.json   → 每日快照（?days=N 取最近 N 天）
##   GET /events.json    → 世界事件时间线（?since= / ?kind= / ?limit=）
##   GET /access.json    → 访问日志摘要（环形缓冲 + 聚合计数）
##   GET /log            → 最近的运行日志镜像（?tail=N / ?contains=子串）
##
## 设计要点：
##   * TCPServer + StreamPeerTCP 轮询，全在主线程完成，不引入线程安全风险；
##   * 请求体上限 4 KB、连接数上限 8、响应写完后短暂 hold 再断开，避免截断；
##   * 解析、路由、过滤与访问日志记录都是纯函数/实例方法，便于无头门禁直接断言；
##   * 隐私：访问日志只记录 method 与「不含查询串的 path」，绝不记录 token 值。

const MAX_CLIENTS := 8
const MAX_REQUEST_BYTES := 4096
const RESPONSE_HOLD_MS := 250

# ---- v2.10：查询参数与访问日志的上限（全部夹紧，任何参数都不会让服务器崩溃） ----
const DAY_TICKS := 2400             # 与 scripts/sim/world.gd 一致（1 游戏日 = 2400 tick）
const EVENTS_LIMIT_DEFAULT := 50    # /events.json 默认返回条数
const EVENTS_LIMIT_MAX := 200       # /events.json 条数上限
const LOG_TAIL_MAX := 200           # /log?tail= 上限
const HISTORY_DAYS_MAX := 60        # /history.json?days= 上限
const ACCESS_MAX := 200             # 访问日志环形缓冲上限
const ACCESS_RECENT := 20           # /access.json 的 recent 条数
const ACCESS_MAX_IPS := 1024        # 唯一 IP 统计上限（防扫描把内存撑爆）
const HOME_EVENTS := 10             # 首页事件时间线最多显示条数
const SINCE_NONE := -2147483647     # since 未设置/非法时的哨兵（seq 恒 ≥ 0，等价于不过滤）

var server: TCPServer = null
var port := 0
var bind_address := "0.0.0.0"
var bound := false
var last_error := ""
var served_total := 0
var token := ""       # 可选访问口令（--web-token）；为空表示不校验

var _clients := {}   # instance_id -> {peer, buf, sent_at}
# v2.10 访问日志：环形缓冲（最近 ACCESS_MAX 条）+ 聚合计数
var _access: Array = []
var _acc_total := 0
var _acc_bytes := 0
var _acc_codes := {}   # 状态码（字符串键，保证 JSON 合法）-> 次数
var _acc_paths := {}   # 路径（不含查询串）-> 次数
var _acc_ips := {}     # 客户端 IP -> 次数（用于唯一 IP 计数）
var _started_ms := 0   # 面板启动时刻（访问日志「启动后毫秒」的基准）

func _init() -> void:
	_started_ms = Time.get_ticks_msec()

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
	_started_ms = Time.get_ticks_msec()
	reset_access()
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
## status_cb() -> Dictionary；log_cb() -> Array[String]；
## history_cb() -> Array（可选）；events_cb() -> Array（可选，v2.10：原始世界事件数组）。
## 只传前两个/三个参数的旧调用方式保持不变。
func poll(status_cb: Callable, log_cb: Callable, history_cb := Callable(),
		events_cb := Callable()) -> int:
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
		var events: Array = []
		if events_cb.is_valid():
			var eres = events_cb.call()
			if typeof(eres) == TYPE_ARRAY:
				events = eres
		var resp := response_for(req, status, logs, hist, token, events, access_summary())
		var bytes := http_bytes(int(resp.get("code", 200)), str(resp.get("ctype", "text/plain")),
			str(resp.get("body", "")))
		var perr := pr.put_data(bytes)
		if int(perr) != OK:
			pr.disconnect_from_host()
			_clients.erase(key)
			continue
		# v2.10：每个已响应请求写一条访问日志（只记 method/不含查询串的 path，绝不记口令）
		record_access(access_record(req, int(resp.get("code", 200)), bytes.size(),
			pr.get_connected_host(), now - _started_ms, int(Time.get_unix_time_from_system())))
		c["sent_at"] = now
		served += 1
	served_total += served
	return served

# ---------------------------------------------------------------- v2.10：访问日志
## 生成一条访问记录（纯函数）：只取 method 与不含查询串的 path，不碰 query/token。
static func access_record(req: Dictionary, code: int, nbytes: int, ip: String,
		ms: int, unix_t: int) -> Dictionary:
	return {"ms": ms, "at": unix_t, "ip": ip, "method": str(req.get("method", "")),
		"path": _path_only(req), "code": code, "bytes": nbytes}

## 取请求路径并兜底去掉查询串（即使调用方把整条 target 塞进了 path 也不会漏口令）
static func _path_only(req: Dictionary) -> String:
	var p := str(req.get("path", ""))
	var q := p.find("?")
	if q >= 0:
		p = p.substr(0, q)
	return p

## 记录一条访问：进环形缓冲（最多 ACCESS_MAX 条）并更新聚合计数
func record_access(rec: Dictionary) -> void:
	var code := str(int(rec.get("code", 0)))
	var path := str(rec.get("path", ""))
	var ip := str(rec.get("ip", ""))
	_access.append(rec)
	if _access.size() > ACCESS_MAX:
		_access.pop_front()
	_acc_total += 1
	_acc_bytes += maxi(0, int(rec.get("bytes", 0)))
	_acc_codes[code] = int(_acc_codes.get(code, 0)) + 1
	_acc_paths[path] = int(_acc_paths.get(path, 0)) + 1
	if ip != "" and (_acc_ips.has(ip) or _acc_ips.size() < ACCESS_MAX_IPS):
		_acc_ips[ip] = int(_acc_ips.get(ip, 0)) + 1

## 访问日志摘要：总数 / 按状态码 / 按路径 / 唯一 IP / 字节总数 + 最近 limit 条（时间升序）
func access_summary(limit: int = ACCESS_RECENT) -> Dictionary:
	var n := clampi(limit, 0, ACCESS_MAX)
	var recent: Array = []
	if n > 0 and not _access.is_empty():
		recent = _access.slice(maxi(0, _access.size() - n))
	return {"total": _acc_total, "codes": _acc_codes.duplicate(),
		"paths": _acc_paths.duplicate(), "unique_ips": _acc_ips.size(),
		"bytes": _acc_bytes, "recent": recent}

## 清空访问日志与聚合计数（重新监听时调用；单测也可手动调用）
func reset_access() -> void:
	_access.clear()
	_acc_total = 0
	_acc_bytes = 0
	_acc_codes.clear()
	_acc_paths.clear()
	_acc_ips.clear()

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
	# 按字节收集后再整体按 UTF-8 解码：%E5%90%AF 这类多字节序列才能还原成中文
	var bytes := PackedByteArray()
	var i := 0
	while i < s.length():
		var ch := s[i]
		if ch == "%" and i + 2 < s.length():
			var hex := s.substr(i + 1, 2)
			if hex.is_valid_hex_number():
				bytes.append(hex.hex_to_int() & 0xFF)
				i += 3
				continue
		if ch == "+":
			bytes.append(32)
		else:
			bytes.append_array(ch.to_utf8_buffer())
		i += 1
	return bytes.get_string_from_utf8()

# ---------------------------------------------------------------- v2.10：查询参数与事件过滤
## 取请求里的 query（调用方没给或类型不对时返回空字典，绝不抛错）
static func _query_of(req: Dictionary) -> Dictionary:
	var q = req.get("query", {})
	return q if typeof(q) == TYPE_DICTIONARY else {}

## 查询参数里是否带了合法整数（用于区分「没传/非法」与「传了但越界」）
static func query_has_int(query: Dictionary, key: String) -> bool:
	var raw := str(query.get(key, "")).strip_edges()
	return raw != "" and raw.length() <= 12 and raw.is_valid_int()

## 读取查询参数里的整数；缺失/非法（非数字、超长）时返回 def
static func query_int(query: Dictionary, key: String, def: int) -> int:
	if not query_has_int(query, key):
		return def
	return int(str(query.get(key, "")).strip_edges())

## 解析 kind 过滤（逗号分隔）：返回去重后的小写合法 kind 列表，空数组表示不过滤。
## 空串、含非法字符或超长的片段直接丢弃；全部被丢弃时同样不过滤。
static func parse_kinds(raw: String) -> Array:
	var out: Array = []
	for part in raw.split(",", false):
		var k := str(part).strip_edges().to_lower()
		if k == "" or not _is_kind_token(k):
			continue
		if not out.has(k):
			out.append(k)
	return out

## kind 片段白名单：仅 [a-z0-9_-]，长度 ≤ 24
static func _is_kind_token(s: String) -> bool:
	if s == "" or s.length() > 24:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		var ok: bool = (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95 or c == 45
		if not ok:
			return false
	return true

## tick → "HH:MM"（与 world.clock_text() 同口径：1 游戏日 = 2400 tick）
static func clock_of(t: int) -> String:
	var mins := (maxi(0, t) % DAY_TICKS) * 1440 / DAY_TICKS
	return "%02d:%02d" % [mins / 60, mins % 60]

## 一条事件 → 对外字段（seq/t/day/clock/kind/text；text 取自世界日志的 txt）
static func event_row(ev: Dictionary) -> Dictionary:
	var t := maxi(0, int(ev.get("t", 0)))
	return {"seq": int(ev.get("seq", 0)), "t": t, "day": t / DAY_TICKS + 1,
		"clock": clock_of(t), "kind": str(ev.get("kind", "info")), "text": str(ev.get("txt", ""))}

## 事件时间线：按 since/kind 过滤后取最新的 limit 条，按 seq 升序输出。
## 返回 {"n": 返回条数, "total": 过滤后总条数, "events": [...]}。
static func select_events(events: Array, query: Dictionary) -> Dictionary:
	var since := SINCE_NONE
	if query_has_int(query, "since"):
		since = query_int(query, "since", SINCE_NONE)
	var kinds := parse_kinds(str(query.get("kind", "")))
	var limit := EVENTS_LIMIT_DEFAULT
	if query_has_int(query, "limit"):
		limit = clampi(query_int(query, "limit", EVENTS_LIMIT_DEFAULT), 1, EVENTS_LIMIT_MAX)
	var hit: Array = []
	for ev in events:
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = ev
		if int(d.get("seq", -1)) <= since:
			continue
		if not kinds.is_empty() and not kinds.has(str(d.get("kind", "")).to_lower()):
			continue
		hit.append(d)
	hit.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("seq", 0)) < int(b.get("seq", 0)))
	var total := hit.size()
	if total > limit:
		hit = hit.slice(total - limit)
	var out: Array = []
	for d2 in hit:
		out.append(event_row(d2))
	return {"n": out.size(), "total": total, "events": out}

## GET /events.json
static func events_response(req: Dictionary, events: Array) -> Dictionary:
	return {"code": 200, "ctype": "application/json; charset=utf-8",
		"body": JSON.stringify(select_events(events, _query_of(req)))}

## GET /log：?contains=子串（不区分大小写）先过滤，?tail=N 再取最后 N 行
static func log_response(req: Dictionary, log_lines: Array) -> Dictionary:
	var q := _query_of(req)
	var lines: Array = []
	for ln0 in log_lines:
		lines.append(str(ln0))
	var needle := str(q.get("contains", ""))
	if needle.strip_edges() != "":
		var low := needle.to_lower()
		var kept: Array = []
		for ln in lines:
			if str(ln).to_lower().contains(low):
				kept.append(ln)
		lines = kept
	if query_has_int(q, "tail"):
		var tail := clampi(query_int(q, "tail", 0), 1, LOG_TAIL_MAX)
		if lines.size() > tail:
			lines = lines.slice(lines.size() - tail)
	return {"code": 200, "ctype": "text/plain; charset=utf-8", "body": "\n".join(lines)}

## GET /history.json：?days=N 取最近 N 天（1..60）
static func history_response(req: Dictionary, history: Array) -> Dictionary:
	var rows: Array = history
	var q := _query_of(req)
	if query_has_int(q, "days"):
		var days := clampi(query_int(q, "days", 0), 1, HISTORY_DAYS_MAX)
		if rows.size() > days:
			rows = rows.slice(rows.size() - days)
	return {"code": 200, "ctype": "application/json; charset=utf-8",
		"body": JSON.stringify({"n": rows.size(), "history": rows})}

## GET /access.json：访问日志摘要（不含查询串与口令）
static func access_response(summary: Dictionary) -> Dictionary:
	return {"code": 200, "ctype": "application/json; charset=utf-8",
		"body": JSON.stringify(summary)}

## 路由：只允许 GET；未知路径 404；非 GET 405（只读面板不提供写接口）。
## 配置了访问口令（token）时，所有端点都要求 ?token=...，否则 401。
## v2.10：末尾追加可选的 events（原始事件数组）与 access（访问摘要），
## 既有的 3/5 参数调用形式保持兼容。
static func response_for(req: Dictionary, status: Dictionary, log_lines: Array,
		history: Array = [], token: String = "", events: Array = [],
		access: Dictionary = {}) -> Dictionary:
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
				"body": html_page(status, history, token != "", events, access)}
		"/status.json", "/status":
			return {"code": 200, "ctype": "application/json; charset=utf-8",
				"body": JSON.stringify(status)}
		"/history.json", "/history":
			return history_response(req, history)
		"/events.json", "/events":
			return events_response(req, events)
		"/access.json", "/access":
			return access_response(access)
		"/log", "/log.txt":
			return log_response(req, log_lines)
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
## v2.10：事件时间线（最近 ≤HOME_EVENTS 条，按 kind 上色）与访问摘要一行。
static func html_page(status: Dictionary, history: Array = [], auth := false,
		events: Array = [], access: Dictionary = {}) -> String:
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
	# v2.10 事件时间线：优先用原始事件（带 kind/时钟，按 kind 上色）；
	# 没有原始事件时回退到 status.events 的纯文本（保持旧调用方的显示效果）。
	var tl := _timeline_html(events)
	if tl != "":
		rows += "<tr><td class=\"k\">事件时间线</td><td>" + tl + "</td></tr>"
	else:
		var texts = status.get("events", [])
		if typeof(texts) == TYPE_ARRAY and not (texts as Array).is_empty():
			var texts_arr: Array = texts
			var lis := ""
			for i in range(maxi(0, texts_arr.size() - 8), texts_arr.size()):
				lis += "<li>" + _html_escape(str(texts_arr[i])) + "</li>"
			rows += "<tr><td class=\"k\">最近事件</td><td><ul>" + lis + "</ul></td></tr>"
	# v2.10 访问摘要：总请求数 / 唯一 IP / 最近一次状态码
	if not access.is_empty():
		var recent: Array = access.get("recent", [])
		var last_code := "-"
		if not recent.is_empty() and typeof(recent[recent.size() - 1]) == TYPE_DICTIONARY:
			last_code = str(int((recent[recent.size() - 1] as Dictionary).get("code", 0)))
		rows += _html_row("访问摘要", "总请求 %d · 唯一 IP %d · 最近状态码 %s" % [
			int(access.get("total", 0)), int(access.get("unique_ips", 0)), last_code])
	var note := "每 5 秒自动刷新 · 只读面板（/status.json、/history.json、/events.json、/access.json、/log）"
	if auth:
		note += " · 已启用访问口令"
	return "<!doctype html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\">" \
		+ "<meta http-equiv=\"refresh\" content=\"5\">" \
		+ "<title>新世界 · 只读服务器面板</title>" \
		+ "<style>body{background:#0e120e;color:#d8e0cc;font-family:system-ui,-apple-system,sans-serif;" \
		+ "margin:24px;line-height:1.5}h1{font-size:17px;color:#e8c86a}" \
		+ "table{border-collapse:collapse;margin-top:10px}td{padding:2px 14px 2px 0;vertical-align:top}" \
		+ ".k{color:#8fa080}ul{margin:0;padding-left:18px;color:#b8c4a8}" \
		+ ".ev-danger{color:#e8705a}.ev-warn{color:#e8c86a}.ev-ok{color:#8ac060}.ev-info{color:#b8c4a8}" \
		+ ".ts{color:#6f7d64;font-size:12px}" \
		+ ".chart{display:flex;gap:20px;flex-wrap:wrap}.chart svg{vertical-align:middle}" \
		+ ".note{color:#6f7d64;font-size:12px;margin-top:16px}</style></head><body>" \
		+ "<h1>新世界：失落的远征 · 只读服务器面板</h1>" \
		+ "<table>" + rows + "</table>" \
		+ "<p class=\"note\">" + note + "</p>" \
		+ "</body></html>"

## 事件时间线列表（最近 ≤HOME_EVENTS 条，按 kind 上色）；没有合法事件时返回空串。
## 所有动态文本（天数/时钟/正文）都过 _html_escape；class 只取白名单值。
static func _timeline_html(events: Array) -> String:
	var lis := ""
	for i in range(maxi(0, events.size() - HOME_EVENTS), events.size()):
		var ev = events[i]
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var row := event_row(ev)
		lis += "<li class=\"ev-%s\">" % _kind_class(str(row.get("kind", "info"))) \
			+ "<span class=\"ts\">第%d天 %s</span> " % [
				int(row.get("day", 1)), _html_escape(str(row.get("clock", "")))] \
			+ _html_escape(str(row.get("text", ""))) + "</li>"
	if lis == "":
		return ""
	return "<ul class=\"tl\">" + lis + "</ul>"

## kind → CSS 类名白名单（不把任意文本写进 class 属性）
static func _kind_class(kind: String) -> String:
	match kind.strip_edges().to_lower():
		"danger":
			return "danger"
		"warn":
			return "warn"
		"ok", "good":
			return "ok"
	return "info"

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
