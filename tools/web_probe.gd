extends SceneTree
## 只读 Web 面板探针（v2.7，CI/自检用）：
##   godot --headless --path . -s tools/web_probe.gd -- --host 127.0.0.1 --port 7921
## 校验：GET /status.json（JSON 字段）、GET /history.json（每日快照）、GET /log（日志镜像）、
##       GET /（HTML + 趋势图）、未知路径 404、POST 405（只读）、口令模式 401。
## 成功输出 WEB_OK（退出码 0），失败 WEB_FAIL（退出码 1）。

var host := "127.0.0.1"
var port := 7921
var token := ""
var fails: Array = []
var checks := 0

func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails.append(msg)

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
