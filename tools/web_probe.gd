extends SceneTree
## 只读 Web 面板探针（v2.7，CI/自检用）：
##   godot --headless --path . -s tools/web_probe.gd -- --host 127.0.0.1 --port 7921
## 校验：GET /status.json（JSON 字段）、GET /history.json（每日快照）、GET /log（日志镜像）、
##       GET /（HTML + 趋势图）、未知路径 404、POST 405（只读）、口令模式 401。
## v2.10 追加：GET /events.json（结构、排序、since/kind/limit、非法参数）、/log 的 tail/contains、
##       /history.json 的 days、GET /access.json（聚合计数 + 不含查询串/口令）、首页时间线与访问摘要。
## 成功输出 WEB_OK（退出码 0），失败 WEB_FAIL（退出码 1）。

var host := "127.0.0.1"
var port := 7921
var token := ""
var fails: Array = []
var checks := 0
var issued := 0   # 已收到响应的请求数（用来核对 /access.json 的 total）

func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails.append(msg)

## 解析 JSON 响应里的数组字段（缺失/类型不对时返回空数组，探针本身不会崩）
func _json_array(body: String, key: String) -> Array:
	var data = JSON.parse_string(body)
	if typeof(data) != TYPE_DICTIONARY:
		return []
	var v = (data as Dictionary).get(key, null)
	return v if typeof(v) == TYPE_ARRAY else []

## 解析 JSON 响应里的整数字段（缺失/非法时返回 def）
func _json_int(body: String, key: String, def := -1) -> int:
	var data = JSON.parse_string(body)
	if typeof(data) != TYPE_DICTIONARY:
		return def
	var v = (data as Dictionary).get(key, null)
	return int(v) if (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) else def

## 文本行数（空行不计）
func _line_count(body: String) -> int:
	return body.split("\n", false).size()

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := str(args[i])
		var v := str(args[i + 1]) if i + 1 < args.size() else ""
		match a:
			"--host":
				host = v
				i += 2
			"--port":
				port = int(v) if v.is_valid_int() else port
				i += 2
			"--token":
				token = v
				i += 2
			_:
				i += 1
	# 等服务器把 Web 面板挂起来（探针可能比服务器先起）
	for attempt in 20:
		var ping := await _request("GET", "/status.json")
		if int(ping.get("code", 0)) == 200:
			break
		await create_timer(0.25).timeout
	var st := await _request("GET", "/status.json")
	_check(int(st.get("code", 0)) == 200, "status.json 应返回 200（实际 %d %s）"
		% [int(st.get("code", 0)), str(st.get("error", ""))])
	var data = JSON.parse_string(str(st.get("body", "")))
	_check(typeof(data) == TYPE_DICTIONARY, "status.json 应为合法 JSON")
	if typeof(data) == TYPE_DICTIONARY:
		var d: Dictionary = data
		_check(str(d.get("magic", "")) == "NWQ1", "status.json 缺少查询协议标记 magic")
		_check(d.has("room") and d.has("day") and d.has("pop"), "status.json 缺少 room/day/pop")
		_check(bool(d.get("web", false)), "status.json 应标记 web=true")
		print("WEB_STATUS day=%d pop=%d room=%s players=%d" % [
			int(d.get("day", 0)), int(d.get("pop", 0)), str(d.get("room", "?")),
			int(d.get("players", 0))])
	var lg := await _request("GET", "/log")
	_check(int(lg.get("code", 0)) == 200, "log 应返回 200（实际 %d）" % int(lg.get("code", 0)))
	_check(str(lg.get("body", "")).contains("服务器启动"), "/log 应包含启动日志行")
	var html := await _request("GET", "/")
	_check(int(html.get("code", 0)) == 200, "首页应返回 200（实际 %d）" % int(html.get("code", 0)))
	_check(str(html.get("body", "")).contains("<html"), "首页应为 HTML")
	_check(str(html.get("body", "")).contains("只读服务器面板"), "首页应包含面板标题")
	var hist := await _request("GET", "/history.json")
	_check(int(hist.get("code", 0)) == 200, "history.json 应返回 200（实际 %d）" % int(hist.get("code", 0)))
	var hdata = JSON.parse_string(str(hist.get("body", "")))
	_check(typeof(hdata) == TYPE_DICTIONARY, "history.json 应为合法 JSON")
	if typeof(hdata) == TYPE_DICTIONARY:
		_check((hdata as Dictionary).has("history") and (hdata.history as Array).size() >= 1,
			"history.json 应至少包含 1 条每日快照")
		_check(str(hist.get("body", "")).contains("mood"), "history.json 应包含心情字段")
		_check(str(hist.get("body", "")).contains("pop") and str(hist.get("body", "")).contains("wealth"),
			"history.json 应包含人口与财富字段")
	_check(str(html.get("body", "")).contains("<svg"), "首页应包含趋势图 SVG")
	_check(str(html.get("body", "")).count("<svg") >= 4, "首页应包含存粮/心情/人口/财富四条曲线")
	if token != "":
		var no_tok := await _request("GET", "/status.json", false)
		_check(int(no_tok.get("code", 0)) == 401, "配置口令后无 token 应返回 401（实际 %d）" % int(no_tok.get("code", 0)))
		var bad_tok := await _request("GET", "/status.json", true, "wrong")
		_check(int(bad_tok.get("code", 0)) == 401, "错误 token 应返回 401（实际 %d）" % int(bad_tok.get("code", 0)))
	var nf := await _request("GET", "/nope")
	_check(int(nf.get("code", 0)) == 404, "未知路径应返回 404（实际 %d）" % int(nf.get("code", 0)))
	var post := await _request("POST", "/status.json")
	_check(int(post.get("code", 0)) == 405, "写请求应被拒绝为 405（实际 %d）" % int(post.get("code", 0)))
	# ---------------- v2.10：事件时间线 / 查询参数 / 访问日志 ----------------
	var ev := await _request("GET", "/events.json?limit=200")
	_check(int(ev.get("code", 0)) == 200, "/events.json 应返回 200（实际 %d）" % int(ev.get("code", 0)))
	var ev_body := str(ev.get("body", ""))
	var events: Array = _json_array(ev_body, "events")
	_check(typeof(JSON.parse_string(ev_body)) == TYPE_DICTIONARY, "/events.json 应为合法 JSON")
	_check(_json_int(ev_body, "n", -1) == events.size(), "/events.json 的 n 应等于 events 条数")
	_check(_json_int(ev_body, "total", -1) >= events.size(), "/events.json 的 total 应 ≥ n")
	_check(events.size() >= 1, "/events.json 应至少包含 1 条世界事件")
	_check(events.size() <= 200, "/events.json 单页最多 200 条")
	var min_seq := 1 << 60
	var max_seq := -1
	var shape_ok := events.size() > 0
	var sorted_ok := true
	var clock_ok := true
	var prev_seq := -1
	for e in events:
		if typeof(e) != TYPE_DICTIONARY:
			shape_ok = false
			continue
		var d: Dictionary = e
		if not (d.has("seq") and d.has("t") and d.has("day") and d.has("clock")
				and d.has("kind") and d.has("text")):
			shape_ok = false
		var sq := int(d.get("seq", -1))
		if sq < prev_seq:
			sorted_ok = false
		prev_seq = sq
		min_seq = mini(min_seq, sq)
		max_seq = maxi(max_seq, sq)
		var ck := str(d.get("clock", ""))
		if ck.length() != 5 or ck.substr(2, 1) != ":" or not ck.substr(0, 2).is_valid_int() \
				or not ck.substr(3, 2).is_valid_int():
			clock_ok = false
		if int(d.get("day", 0)) != int(d.get("t", 0)) / 2400 + 1:
			shape_ok = false
	_check(shape_ok, "/events.json 每条应含 seq/t/day/clock/kind/text 且 day = t/2400+1")
	_check(sorted_ok, "/events.json 应按 seq 升序")
	_check(clock_ok, "/events.json 的 clock 应为 HH:MM")
	print("WEB_EVENTS n=%d total=%d seq=%d..%d" % [events.size(),
		_json_int(ev_body, "total", 0), mini(min_seq, max_seq), max_seq])
	# limit：越界夹紧
	var ev1 := await _request("GET", "/events.json?limit=1")
	_check(int(ev1.get("code", 0)) == 200
		and _json_array(str(ev1.get("body", "")), "events").size() <= 1,
		"/events.json?limit=1 应返回 ≤1 条")
	var ev_big := await _request("GET", "/events.json?limit=99999")
	_check(int(ev_big.get("code", 0)) == 200
		and _json_array(str(ev_big.get("body", "")), "events").size() <= 200,
		"/events.json?limit=99999 应夹紧到 200 条")
	# kind：按事件类型过滤（可逗号分隔；无匹配时允许为空）
	var evk := await _request("GET", "/events.json?kind=danger&limit=200")
	var kbody := str(evk.get("body", ""))
	var karr := _json_array(kbody, "events")
	var only_danger := true
	for e2 in karr:
		if typeof(e2) != TYPE_DICTIONARY or str((e2 as Dictionary).get("kind", "")) != "danger":
			only_danger = false
	_check(int(evk.get("code", 0)) == 200 and only_danger,
		"/events.json?kind=danger 只应返回 danger 事件（或为空）")
	_check(_json_int(kbody, "n", -1) == karr.size() and _json_int(kbody, "total", -1) == karr.size(),
		"/events.json?kind=danger 的 n/total 应等于过滤后的条数")
	var evk2 := await _request("GET", "/events.json?kind=danger,warn&limit=200")
	var karr2 := _json_array(str(evk2.get("body", "")), "events")
	var kinds_ok := true
	for e3 in karr2:
		if typeof(e3) != TYPE_DICTIONARY:
			kinds_ok = false
			continue
		var kd := str((e3 as Dictionary).get("kind", ""))
		if kd != "danger" and kd != "warn":
			kinds_ok = false
	_check(int(evk2.get("code", 0)) == 200 and kinds_ok,
		"/events.json?kind=danger,warn 只应返回这两类事件")
	# since：排除旧事件（不含 seq 本身）
	var evs_max := await _request("GET", "/events.json?since=%d&limit=200" % max_seq)
	_check(int(evs_max.get("code", 0)) == 200
		and _json_array(str(evs_max.get("body", "")), "events").is_empty(),
		"/events.json?since=<最新 seq> 之后应没有事件")
	var evs_min := await _request("GET", "/events.json?since=%d&limit=200" % mini(min_seq, max_seq))
	var arr_min := _json_array(str(evs_min.get("body", "")), "events")
	var older := 0
	for e4 in arr_min:
		if typeof(e4) == TYPE_DICTIONARY and int((e4 as Dictionary).get("seq", 0)) <= mini(min_seq, max_seq):
			older += 1
	_check(int(evs_min.get("code", 0)) == 200 and older == 0
		and arr_min.size() == maxi(0, events.size() - 1),
		"/events.json?since=<最老 seq> 应排除该条旧事件")
	# 非法参数：全部忽略，服务端不崩
	var ev_bad := await _request("GET", "/events.json?since=abc&kind=&limit=xyz")
	_check(int(ev_bad.get("code", 0)) == 200
		and _json_array(str(ev_bad.get("body", "")), "events").size() == mini(events.size(), 50),
		"非法 since/kind/limit 应被忽略并按默认返回")
	# /log 查询参数
	var lg1 := await _request("GET", "/log?tail=1")
	var lg1_body := str(lg1.get("body", ""))
	_check(int(lg1.get("code", 0)) == 200 and _line_count(lg1_body) == 1,
		"/log?tail=1 应只有 1 行（实际 %d 行）" % _line_count(lg1_body))
	var lg0 := await _request("GET", "/log?tail=0")
	_check(int(lg0.get("code", 0)) == 200 and _line_count(str(lg0.get("body", ""))) == 1,
		"/log?tail=0 应夹紧为 1 行")
	var lgc := await _request("GET", "/log?contains=" + "服务器启动".uri_encode())
	var lgc_body := str(lgc.get("body", ""))
	_check(int(lgc.get("code", 0)) == 200 and lgc_body.contains("服务器启动"),
		"/log?contains= 应只返回包含子串的行")
	var lgi := await _request("GET", "/log?contains=" + "GAME=UDP".uri_encode())
	_check(int(lgi.get("code", 0)) == 200 and str(lgi.get("body", "")).contains("game=udp"),
		"/log?contains= 应不区分大小写")
	var lgt := await _request("GET", "/log?tail=1&contains=" + "服务器启动".uri_encode())
	var lgt_body := str(lgt.get("body", ""))
	_check(int(lgt.get("code", 0)) == 200 and _line_count(lgt_body) == 1
		and lgt_body.contains("服务器启动"), "/log 的 tail 与 contains 应可组合")
	# /history.json 查询参数
	var h1 := await _request("GET", "/history.json?days=1")
	_check(int(h1.get("code", 0)) == 200
		and _json_array(str(h1.get("body", "")), "history").size() <= 1,
		"/history.json?days=1 应 ≤1 条")
	var h60 := await _request("GET", "/history.json?days=999")
	_check(int(h60.get("code", 0)) == 200
		and _json_array(str(h60.get("body", "")), "history").size() <= 60,
		"/history.json?days=999 应夹紧到 60 条")
	# /access.json 访问日志摘要（先记下此前已收到的响应数：摘要不含当前这次请求）
	var before := issued
	var acc := await _request("GET", "/access.json")
	var acc_body := str(acc.get("body", ""))
	_check(int(acc.get("code", 0)) == 200, "/access.json 应返回 200（实际 %d）" % int(acc.get("code", 0)))
	var acc_data = JSON.parse_string(acc_body)
	_check(typeof(acc_data) == TYPE_DICTIONARY, "/access.json 应为合法 JSON")
	if typeof(acc_data) == TYPE_DICTIONARY:
		var a: Dictionary = acc_data
		_check(a.has("total") and a.has("codes") and a.has("paths") and a.has("unique_ips")
			and a.has("bytes") and a.has("recent"),
			"/access.json 应含 total/codes/paths/unique_ips/bytes/recent")
		_check(int(a.get("total", 0)) >= before,
			"/access.json 的 total（%d）应 ≥ 之前发出的请求数（%d）" % [int(a.get("total", 0)), before])
		_check(int(a.get("unique_ips", 0)) >= 1, "/access.json 应至少统计到 1 个客户端 IP")
		_check(int(a.get("bytes", 0)) > 0, "/access.json 的字节总数应 > 0")
		var codes = a.get("codes", {})
		_check(typeof(codes) == TYPE_DICTIONARY and (codes as Dictionary).has("200"),
			"/access.json 应按状态码统计到 200")
		var recent = a.get("recent", [])
		var recent_arr: Array = recent if typeof(recent) == TYPE_ARRAY else []
		_check(recent_arr.size() >= 1 and recent_arr.size() <= 20,
			"/access.json 的 recent 应为 1..20 条（实际 %d）" % recent_arr.size())
		var leak := false
		var query_leak := false
		for r in recent_arr:
			if typeof(r) != TYPE_DICTIONARY:
				continue
			var rd: Dictionary = r
			if token != "" and JSON.stringify(rd).contains(token):
				leak = true
			if str(rd.get("path", "")).contains("?"):
				query_leak = true
		_check(not leak, "/access.json 的 recent 条目不应包含口令字符串")
		_check(not query_leak, "/access.json 记录的 path 不应含查询串")
	_check(acc_body.find("token=") < 0, "/access.json 响应不应出现 token= 查询串")
	# 首页：事件时间线与访问摘要
	var html2 := await _request("GET", "/")
	var hb2 := str(html2.get("body", ""))
	_check(int(html2.get("code", 0)) == 200 and hb2.contains("事件时间线"), "首页应包含事件时间线区块")
	_check(hb2.contains("class=\"ev-"), "首页时间线应按 kind 上色")
	_check(hb2.contains("访问摘要") and hb2.contains("总请求"), "首页应包含访问摘要一行")
	if token != "":
		var ev_no_tok := await _request("GET", "/events.json", false)
		_check(int(ev_no_tok.get("code", 0)) == 401,
			"配置口令后 /events.json 无 token 应返回 401（实际 %d）" % int(ev_no_tok.get("code", 0)))
		var acc_no_tok := await _request("GET", "/access.json", false)
		_check(int(acc_no_tok.get("code", 0)) == 401,
			"配置口令后 /access.json 无 token 应返回 401（实际 %d）" % int(acc_no_tok.get("code", 0)))
	var post_ev := await _request("POST", "/events.json")
	_check(int(post_ev.get("code", 0)) == 405, "POST /events.json 应被拒绝为 405（实际 %d）" % int(post_ev.get("code", 0)))
	var post_acc := await _request("POST", "/access.json")
	_check(int(post_acc.get("code", 0)) == 405, "POST /access.json 应被拒绝为 405（实际 %d）" % int(post_acc.get("code", 0)))
	if fails.is_empty():
		print("WEB_OK 通过 %d 项检查" % checks)
		quit(0)
	else:
		for m in fails:
			print("WEB_FAIL ", m)
		print("WEB_FAIL 共 %d/%d 项失败" % [fails.size(), checks])
		quit(1)

## 发一个 HTTP 请求（HTTPClient 是异步的，用协程等它完成）
func _request(method: String, path: String, with_token := true, tok_override := "") -> Dictionary:
	var tok := tok_override if tok_override != "" else token
	if with_token and tok != "":
		path += ("&" if path.contains("?") else "?") + "token=" + tok.uri_encode()
	var c := HTTPClient.new()
	if c.connect_to_host(host, port) != OK:
		return {"code": 0, "body": "", "error": "无法连接 %s:%d" % [host, port]}
	var deadline := Time.get_ticks_msec() + 4000
	while c.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		c.poll()
		await process_frame
		if Time.get_ticks_msec() > deadline:
			break
	if c.get_status() != HTTPClient.STATUS_CONNECTED:
		c.close()
		return {"code": 0, "body": "", "error": "连接未建立（%d）" % c.get_status()}
	var m: int = HTTPClient.METHOD_GET
	if method == "POST":
		m = HTTPClient.METHOD_POST
	var err := c.request(m, path, PackedStringArray())
	if err != OK:
		c.close()
		return {"code": 0, "body": "", "error": "request 错误 %d" % err}
	deadline = Time.get_ticks_msec() + 5000
	while c.get_status() in [HTTPClient.STATUS_REQUESTING, HTTPClient.STATUS_CONNECTING]:
		c.poll()
		await process_frame
		if Time.get_ticks_msec() > deadline:
			c.close()
			return {"code": 0, "body": "", "error": "请求超时"}
	if not c.has_response():
		c.close()
		return {"code": 0, "body": "", "error": "无响应"}
	var code := c.get_response_code()
	issued += 1
	var body := ""
	while c.get_status() == HTTPClient.STATUS_BODY:
		c.poll()
		var chunk := c.read_response_body_chunk()
		if chunk.size() > 0:
			body += chunk.get_string_from_utf8()
		await process_frame
		if Time.get_ticks_msec() > deadline + 4000:
			break
	c.close()
	return {"code": code, "body": body}
