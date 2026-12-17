extends SceneTree
## 无头专用服务器（v2.3）：让玩家把殖民地跑在一台常开的机器/VPS 上，朋友直接加入。
##
## 用法：
##   godot --headless --path . -s tools/dedicated_server.gd -- \
##       --port 7777 --room "朋友的殖民地" --password "" --slot dedicated \
##       --autosave 120 --speed 1 [--fresh] [--upnp] [--exit-after 0]
##
## 参数：
##   --port <n>         UDP 端口（默认 7777）
##   --room <name>      房间名（显示在局域网列表/房间名中）
##   --password <p>     房间密码（可空）
##   --slot <id>        专用存档槽（默认 dedicated，位于 user://saves/colony_<id>.json）
##   --fresh            忽略已有存档，强制新开局
##   --seed <n>         新开局种子
##   --biome <id>       rainforest / highlands / coast / volcanic
##   --difficulty <0-2> 难度剧本
##   --speed <0-3>      服务器初始游戏速度（0=暂停，默认 1）
##   --autosave <秒>    自动存档间隔（0=关闭，默认 120）
##   --upnp             尝试 UPnP 自动端口映射（有公网路由器时）
##   --max-clients <1-3> 允许加入的副总督数量（默认 3）
##   --query-port <n>   状态查询 UDP 端口（默认游戏端口 + 10；0=自动）
##   --no-query         关闭状态查询
##   --web-port <n>     只读 Web 面板 TCP 端口（默认 0=关闭；与游戏/查询端口互不相同）
##   --web-bind <addr>  Web 面板绑定地址（默认 0.0.0.0；本机自用可填 127.0.0.1）
##   --web-token <s>    只读 Web 访问口令（默认空=不校验；配置后需 ?token=...）
##   --log-file <path>  运行日志镜像文件（如 user://logs/dedicated.log；默认关闭）
##   --exit-after <秒>  运行指定秒数后存档退出（CI/自检用）
##
## 说明：
##   * 服务器没有本地玩家：总督仍由第一批殖民者中的队长担任，客户端都是「副总督」；
##   * 任意客户端都可以暂停/变速（服务器默认不锁权限）；
##   * 中途加入的客户端会自动收到全量快照；
##   * 进程被强制结束时只损失最后一次自动存档之后的进度（默认 2 分钟）；
##   * Web 面板为只读：GET /（HTML）、/status.json、/history.json、/events.json（v2.10 事件时间线）、
##     /access.json（v2.10 访问日志摘要）、/log（日志镜像，可带 ?tail= / ?contains=）。

const SAVE_DIR := "user://saves"
const ServerWeb := preload("res://scripts/net/server_web.gd")
var _session
var _net
var _cfg: Dictionary = {}
var _autosave_timer: Timer = null
var _status_timer: Timer = null
var _exit_timer: Timer = null
var _query_udp: PacketPeerUDP = null
var _query_timer: Timer = null
var _web = null
var _web_timer: Timer = null
var _log_timer: Timer = null
var _log_lines: Array = []
var _log_seen_seq := -1
var _mirror: FileAccess = null
var _started_ms := 0

## 解析命令行（拆出来便于单测）
static func parse_args(args: Array) -> Dictionary:
	var out := {
		"port": 7777, "room": "专用服务器", "password": "", "slot": "dedicated",
		"fresh": false, "seed": 20261207, "biome": "rainforest", "difficulty": 1,
		"speed": 1, "autosave": 120.0, "upnp": false, "exit_after": 0.0,
		"max_clients": 3, "query_port": 0, "no_query": false,
		"web_port": 0, "web_bind": "0.0.0.0", "log_file": "", "web_token": "",
	}
	var i := 0
	while i < args.size():
		var k := str(args[i])
		var has_next := i + 1 < args.size()
		var v := str(args[i + 1]) if has_next else ""
		match k:
			"--port":
				out.port = int(v)
				i += 2
			"--room":
				out.room = v
				i += 2
			"--password":
				out.password = v
				i += 2
			"--slot":
				out.slot = v
				i += 2
			"--seed":
				out.seed = int(v)
				i += 2
			"--biome":
				out.biome = v
				i += 2
			"--difficulty":
				out.difficulty = int(v)
				i += 2
			"--speed":
				out.speed = int(v)
				i += 2
			"--autosave":
				out.autosave = float(v)
				i += 2
			"--exit-after":
				out.exit_after = float(v)
				i += 2
			"--max-clients":
				out.max_clients = int(v)
				i += 2
			"--query-port":
				out.query_port = int(v)
				i += 2
			"--web-port":
				out.web_port = int(v)
				i += 2
			"--web-bind":
				out.web_bind = v
				i += 2
			"--log-file":
				out.log_file = v
				i += 2
			"--web-token":
				out.web_token = v
				i += 2
			"--no-query":
				out.no_query = true
				i += 1
			"--fresh":
				out.fresh = true
				i += 1
			"--upnp":
				out.upnp = true
				i += 1
			_:
				i += 1
	return out

## Web 口令也支持环境变量 NW_WEB_TOKEN（v2.9）：避免口令出现在进程参数（ps/top）里。
## 命令行 --web-token 优先；两者都为空则不校验。
static func apply_env_token(cfg: Dictionary) -> Dictionary:
	var out: Dictionary = cfg.duplicate(true)
	if str(out.get("web_token", "")) == "":
		var env := OS.get_environment("NW_WEB_TOKEN").strip_edges()
		if env != "":
			out["web_token"] = env
	return out

## 配置校验：返回空串表示合法，否则返回错误文本
static func validate(cfg: Dictionary) -> String:
	var port := int(cfg.get("port", 0))
	if port <= 0 or port >= 65536:
		return "端口不合法：%d" % port
	var slot := str(cfg.get("slot", ""))
	if slot == "" or slot.contains("/") or slot.contains("\\"):
		return "存档槽名不合法：%s" % slot
	if float(cfg.get("autosave", 0.0)) < 0.0:
		return "自动存档间隔不能为负"
	if float(cfg.get("exit_after", 0.0)) < 0.0:
		return "退出延时不能为负"
	var mc := int(cfg.get("max_clients", 3))
	if mc < 1 or mc > 3:
		return "客户端上限需在 1..3（4 人共治设计）：%d" % mc
	var qp := int(cfg.get("query_port", 0))
	if qp != 0 and (qp < 1 or qp >= 65536):
		return "查询端口不合法：%d" % qp
	if qp != 0 and qp == port:
		return "查询端口不能与游戏端口相同"
	var wp := int(cfg.get("web_port", 0))
	if wp != 0 and (wp < 1 or wp >= 65536):
		return "Web 面板端口不合法：%d" % wp
	if wp != 0 and wp == port:
		return "Web 面板端口不能与游戏端口相同"
	if wp != 0 and qp != 0 and wp == qp:
		return "Web 面板端口不能与查询端口相同"
	var bind := str(cfg.get("web_bind", "0.0.0.0"))
	if bind.strip_edges() == "":
		return "Web 面板绑定地址不能为空"
	var tok := str(cfg.get("web_token", ""))
	if tok.length() > 64:
		return "Web 访问口令过长（≤64 字符）"
	if tok.contains("&") or tok.contains("#") or tok.contains(" "):
		return "Web 访问口令不能包含空格、& 或 #"
	return ""

func _initialize() -> void:
	await process_frame
	_cfg = parse_args(OS.get_cmdline_user_args())
	_cfg = apply_env_token(_cfg)
	var bad := validate(_cfg)
	if bad != "":
		print("DEDICATED_FAIL ", bad)
		quit(1)
		return
	_session = root.get_node_or_null("/root/Session")
	_net = root.get_node_or_null("/root/Net")
	if _session == null or _net == null:
		print("DEDICATED_FAIL 缺少 Session/Net 自动加载（请用 --path 指向工程根目录）")
		quit(1)
		return
	# 1) 先开房：这样 start_new/load_game 会广播快照，客户端可从主菜单加入
	var err: int = _net.host_game(int(_cfg.port), str(_cfg.room), str(_cfg.password),
		bool(_cfg.upnp), int(_cfg.max_clients))
	if err != OK:
		print("DEDICATED_FAIL 无法监听 UDP %d（错误码 %d，端口被占用？）" % [int(_cfg.port), err])
		quit(1)
		return
	# 2) 读档或新开局
	var slot := str(_cfg.slot)
	var loaded := false
	if not bool(_cfg.fresh) and _session.has_save(slot):
		loaded = _session.load_game(slot)
		if not loaded:
			print("DEDICATED_WARN 存档读取失败，改为新开局")
	if not loaded:
		var picked: Array = _session.gen_candidates(4)
		_session.start_new(int(_cfg.seed), picked, str(_cfg.biome), int(_cfg.difficulty))
	# 3) 速度与自动存档
	_session.world.speed = clampi(int(_cfg.speed), 0, 3)
	if float(_cfg.autosave) > 0.0:
		_autosave_timer = _make_timer(float(_cfg.autosave), _autosave)
	_status_timer = _make_timer(60.0, _print_status)
	if float(_cfg.exit_after) > 0.0:
		_exit_timer = _make_timer(float(_cfg.exit_after), _graceful_exit)
	_setup_query()
	_setup_log()
	_setup_web()
	print("DEDICATED_OK 端口=%d 房间=「%s」 存档槽=%s 读档=%s 群系=%s 难度=%d 玩家上限=%d" % [
		int(_cfg.port), str(_cfg.room), slot, str(loaded), str(_session.world.biome),
		int(_session.world.difficulty), int(_cfg.max_clients)])
	var qp_show: int = int(_cfg.query_port) if int(_cfg.query_port) > 0 else int(_cfg.port) + 10
	print("DEDICATED_READY 客户端在主菜单输入 <本机IP> 与端口 %d 即可加入（状态查询端口 %d）"
		% [int(_cfg.port), qp_show])

## 状态查询（v2.4）：独立 UDP 端口回包，不占用 ENet 联机端口
func _setup_query() -> void:
	if bool(_cfg.get("no_query", false)):
		return
	var qp: int = int(_cfg.query_port)
	if qp <= 0:
		qp = int(_cfg.port) + 10
	if qp >= 65536 or qp == int(_cfg.port):
		print("DEDICATED_WARN 查询端口无效（%d），状态查询关闭" % qp)
		return
	_query_udp = PacketPeerUDP.new()
	if _query_udp.bind(qp, "*") != OK:
		print("DEDICATED_WARN 无法监听查询端口 %d，状态查询关闭（端口被占用？）" % qp)
		_query_udp = null
		return
	_query_udp.set_broadcast_enabled(true)
	_query_timer = _make_timer(0.2, _poll_query)
	print("DEDICATED_QUERY 状态查询 UDP 端口=%d（客户端可用 tools/query_server.gd 查询）" % qp)

## 殖民者平均心情（只读面板用；无人时返回 0）
func _avg_mood(w) -> int:
	if w == null or w.colonists.is_empty():
		return 0
	var total := 0.0
	var n := 0
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p != null and not p.dead:
			total += float(p.mood)
			n += 1
	return int(round(total / float(n))) if n > 0 else 0

func _poll_query() -> void:
	if _query_udp == null:
		return
	while _query_udp.get_available_packet_count() > 0:
		var data := _query_udp.get_packet()
		var from_ip := _query_udp.get_packet_ip()
		var from_port := _query_udp.get_packet_port()
		if data.get_string_from_utf8().strip_edges() != "NWQ1":
			continue
		var reply: Dictionary = _status_reply()
		_query_udp.set_dest_address(from_ip, from_port)
		_query_udp.put_packet(JSON.stringify(reply).to_utf8_buffer())

## 只读状态快照（v2.7：UDP 状态查询与 Web /status.json 共用同一份字段，避免两套口径）
func _status_reply() -> Dictionary:
	var w = _session.world if _session != null else null
	var events: Array = []
	if w != null:
		# 只读面板：最近 5 条事件文本（供远程监控，不含存档/玩家名等敏感信息）
		var logs: Array = w.events_log
		var from: int = maxi(0, logs.size() - 5)
		for i in range(from, logs.size()):
			var ev = logs[i]
			if typeof(ev) == TYPE_DICTIONARY:
				events.append(str(ev.get("txt", "")))
			else:
				events.append(str(ev))
	return {
		"magic": "NWQ1",
		"room": str(_cfg.room),
		"day": int(w.day()) if w != null else 0,
		"pop": w.colonists.size() if w != null else 0,
		"players": _net.players.size() if _net != null else 0,
		"max": int(_cfg.max_clients),
		"password": str(_cfg.password) != "",
		"speed": int(w.speed) if w != null else 0,
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"food_days": snappedf(float(w.food_days()), 0.1) if w != null else 0.0,
		"avg_mood": _avg_mood(w),
		"techs": w.research_done.size() if w != null else 0,
		"raiders": w.count_faction(1) if w != null else 0,
		"over": bool(w.over) if w != null else false,
		"web": int(_cfg.get("web_port", 0)) > 0,
		"auth": str(_cfg.get("web_token", "")) != "",
		"events": events,
	}

# ---------------------------------------------------------------- v2.7：日志镜像与只读 Web
func _query_port_used() -> int:
	if bool(_cfg.get("no_query", false)):
		return 0
	var qp := int(_cfg.get("query_port", 0))
	return qp if qp > 0 else int(_cfg.get("port", 0)) + 10

func _setup_log() -> void:
	_started_ms = Time.get_ticks_msec()
	var path := str(_cfg.get("log_file", ""))
	if path != "":
		_mirror = FileAccess.open(path, FileAccess.WRITE)
		if _mirror == null:
			print("DEDICATED_WARN 无法写入日志镜像 %s（错误码 %d），仅保留内存日志"
				% [path, FileAccess.get_open_error()])
	_log_line("服务器启动：房间「%s」 game=udp/%d query=udp/%d web=tcp/%d" % [
		str(_cfg.room), int(_cfg.port), _query_port_used(), int(_cfg.get("web_port", 0))])
	_log_timer = _make_timer(1.0, _collect_world_log)

## 追加一行到内存环形日志（同时写镜像文件；Web /log 与 --log-file 内容一致）
func _log_line(txt: String) -> void:
	var w = _session.world if _session != null else null
	var stamp := "d%d" % int(w.day()) if w != null else "d0"
	var line := "[%s %s] %s" % [stamp, Time.get_time_string_from_system(), txt]
	_log_lines.append(line)
	if _log_lines.size() > 200:
		_log_lines.pop_front()
	if _mirror != null:
		_mirror.store_line(line)
		_mirror.flush()

func log_lines() -> Array:
	return _log_lines.duplicate()

## 每秒把世界新事件同步进日志镜像（避免日志被"最近 30 条"截断后遗漏）
func _collect_world_log() -> void:
	if _session == null or _session.world == null:
		return
	var w = _session.world
	var logs: Array = w.events_log
	if logs.is_empty():
		return
	var last_ev = logs[logs.size() - 1]
	var last_seq := int(last_ev.get("seq", -1)) if typeof(last_ev) == TYPE_DICTIONARY else -1
	if _log_seen_seq < 0 or last_seq < _log_seen_seq:
		_log_seen_seq = last_seq
		return
	for ev in logs:
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var sq := int(ev.get("seq", -1))
		if sq <= _log_seen_seq:
			continue
		_log_line(str(ev.get("txt", "")))
	_log_seen_seq = last_seq

func _setup_web() -> void:
	var wp := int(_cfg.get("web_port", 0))
	if wp <= 0:
		return
	_web = ServerWeb.new()
	if not _web.listen(wp, str(_cfg.get("web_bind", "0.0.0.0"))):
		print("DEDICATED_WEB_FAIL ", str(_web.last_error))
		_web = null
		return
	_web.token = str(_cfg.get("web_token", ""))
	_web_timer = _make_timer(0.1, _poll_web)
	print("DEDICATED_WEB 只读面板 http://<本机IP>:%d/ （/status.json、/history.json、/events.json、/access.json、/log%s）" % [
		wp, "，需口令" if _web.token != "" else ""])
	_log_line("Web 只读面板已监听 tcp/%d%s" % [wp, "（已启用访问口令）" if _web.token != "" else ""])

func _poll_web() -> void:
	if _web == null:
		return
	_web.poll(_status_reply, func() -> Array: return _log_lines.duplicate(), _history_snapshot,
		_events_snapshot)

## 事件快照（v2.10）：最近 200 条世界事件，字典原样返回（供 /events.json 与首页事件时间线）
func _events_snapshot() -> Array:
	var w = _session.world if _session != null else null
	if w == null:
		return []
	var out: Array = []
	var logs: Array = w.events_log
	for i in range(maxi(0, logs.size() - 200), logs.size()):
		var ev = logs[i]
		if typeof(ev) == TYPE_DICTIONARY:
			out.append(ev)
	return out

## 历史快照（v2.8）：最近 60 个每日统计，供 /history.json 与首页趋势图
func _history_snapshot() -> Array:
	var w = _session.world if _session != null else null
	if w == null:
		return []
	var out: Array = []
	var hist: Array = w.history
	for i in range(maxi(0, hist.size() - 60), hist.size()):
		var e = hist[i]
		if typeof(e) != TYPE_DICTIONARY:
			continue
		out.append({"d": int(e.get("d", 0)), "pop": int(e.get("pop", 0)),
			"food": float(e.get("food", 0)), "mood": int(e.get("mood", 0)),
			"wealth": int(e.get("wealth", 0))})
	return out

func _make_timer(secs: float, cb: Callable) -> Timer:
	var t := Timer.new()
	t.wait_time = maxf(0.1, secs)
	t.one_shot = false
	t.autostart = true
	t.timeout.connect(cb)
	root.add_child(t)
	return t

func _autosave() -> void:
	if _session == null or _session.world == null:
		return
	var ok: bool = _session.save_game(str(_cfg.slot), true)
	var line := "自动存档 %s day=%d pop=%d size=%d" % [
		"成功" if ok else "失败", int(_session.world.day()), _session.world.colonists.size(),
		FileAccess.get_file_as_bytes("%s/colony_%s.json" % [SAVE_DIR, str(_cfg.slot)]).size()]
	print("DEDICATED_AUTOSAVE ", line)
	_log_line(line)

func _print_status() -> void:
	if _session == null or _session.world == null:
		return
	var w = _session.world
	print("DEDICATED_STATUS day=%d pop=%d peers=%d speed=%d over=%s" % [
		int(w.day()), w.colonists.size(), _net.players.size(), int(w.speed), str(w.over)])

func _graceful_exit() -> void:
	_autosave()
	if _query_udp != null:
		_query_udp.close()
		_query_udp = null
	var served := 0
	if _web != null:
		served = int(_web.served_total)
		_web.stop()
		_web = null
	_log_line("服务器正常退出（运行 %.1f 秒，Web 响应 %d 次）" % [
		float(Time.get_ticks_msec() - _started_ms) / 1000.0, served])
	if _mirror != null:
		_mirror.flush()
		_mirror.close()
		_mirror = null
	print("DEDICATED_EXIT 存档完成，退出")
	quit(0)
