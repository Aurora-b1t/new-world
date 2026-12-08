extends RefCounted

## 服务器状态查询（v2.4）：向专用服务器发一个 UDP 探测包，拿回房间名/天数/人口/玩家数。
##
## 协议（极简，避免依赖联机握手）：
##   客户端 → 服务器：ASCII "NWQ1"
##   服务器 → 客户端：UTF-8 JSON {"magic":"NWQ1","room":...,"day":...,"pop":...,
##                                "players":...,"max":...,"password":bool,"version":...}
##
## 线程化：UDP 收发在后台线程完成，主线程每帧 poll()，避免卡 UI。
## 默认查询端口 = 游戏端口 + 10（专用服务器的 --query-port；避免与 7778 局域网发现冲突）。

const MAGIC := "NWQ1"
const QUERY_PORT_OFFSET := 10
const DEFAULT_TIMEOUT := 900

## idle | querying | ok | failed
static var state := "idle"
static var result: Dictionary = {}
static var message := ""

static var _thread: Thread = null
static var _ip := ""
static var _port := 0
static var _query_port := 0
static var _timeout := DEFAULT_TIMEOUT

## 解析服务器回包（也用于单测）
## 先做「必须是 JSON 对象」的前置校验：直接对垃圾字节调 JSON.parse_string 会让引擎
## 往 stderr 打 ERROR，CI 的「stderr 零错误」门禁会因此误报（v2.7 修正）。
static func parse_reply(data: PackedByteArray) -> Dictionary:
	var txt := data.get_string_from_utf8().strip_edges()
	if not txt.begins_with("{"):
		return {}
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	if str(d.get("magic", "")) != MAGIC:
		return {}
	if not d.has("room") or not d.has("day") or not d.has("pop"):
		return {}
	return d

## 状态文案
static func format_status(d: Dictionary) -> String:
	if d.is_empty():
		return ""
	return "房间「%s」· 第 %d 天 · 人口 %d · 玩家 %d/%d%s" % [
		str(d.get("room", "?")), int(d.get("day", 0)), int(d.get("pop", 0)),
		int(d.get("players", 0)), int(d.get("max", 0)),
		"（有密码）" if bool(d.get("password", false)) else ""]

## 只读监控面板（多行）：房间/进度/食物/心情/科技/敌对 + 最近事件
static func format_panel(d: Dictionary) -> String:
	if d.is_empty():
		return ""
	var head := format_status(d)
	var lines: Array = [head]
	var stat := "食物 %.1f 天 ｜ 平均心情 %d ｜ 已研究 %d 项 ｜ 敌对单位 %d" % [
		float(d.get("food_days", 0.0)), int(d.get("avg_mood", 0)),
		int(d.get("techs", 0)), int(d.get("raiders", 0))]
	lines.append(stat)
	var events: Array = d.get("events", [])
	if not events.is_empty():
		lines.append("最近事件：")
		for i in range(maxi(0, events.size() - 5), events.size()):
			lines.append("  · " + str(events[i]))
	return "\n".join(lines)

## 发起查询：query_port < 0 时按 game_port + 10 推断
static func query(ip: String, game_port: int, query_port := -1, timeout_ms := DEFAULT_TIMEOUT) -> void:
	if state == "querying":
		return
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_ip = ip.strip_edges()
	if _ip == "":
		state = "failed"
		message = "请先填写服务器 IP"
		return
	_port = game_port
	_query_port = query_port if query_port > 0 else game_port + QUERY_PORT_OFFSET
	_timeout = maxi(200, timeout_ms)
	state = "querying"
	result = {}
	message = "正在查询服务器……"
	_thread = Thread.new()
	var err := _thread.start(_worker)
	if err != OK:
		_thread = null
		state = "failed"
		message = "无法启动查询线程（错误码 %d）" % err

## 主线程每帧调用：线程结束后回收（状态由工作线程写入）
static func poll() -> void:
	if _thread == null:
		return
	if _thread.is_alive():
		return
	_thread.wait_to_finish()
	_thread = null

static func reset() -> void:
	if _thread != null:
		if _thread.is_alive():
			_thread.wait_to_finish()
		_thread = null
	state = "idle"
	result = {}
	message = ""

static func _worker() -> void:
	var udp := PacketPeerUDP.new()
	if udp.bind(0) != OK:
		state = "failed"
		message = "无法创建查询套接字"
		return
	if udp.set_dest_address(_ip, _query_port) != OK:
		udp.close()
		state = "failed"
		message = "地址无效：%s" % _ip
		return
	udp.put_packet(MAGIC.to_utf8_buffer())
	var deadline := Time.get_ticks_msec() + _timeout
	while Time.get_ticks_msec() < deadline:
		if udp.get_available_packet_count() > 0:
			var d := parse_reply(udp.get_packet())
			if not d.is_empty():
				result = d
				state = "ok"
				message = ""
				udp.close()
				return
			continue
		OS.delay_msec(15)
	udp.close()
	state = "failed"
	message = "无响应：服务器未开、查询端口 %d 未放行，或该服务器未启用状态查询" % _query_port
