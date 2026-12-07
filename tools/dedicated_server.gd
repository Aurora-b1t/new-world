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
##   --exit-after <秒>  运行指定秒数后存档退出（CI/自检用）
##
## 说明：
##   * 服务器没有本地玩家：总督仍由第一批殖民者中的队长担任，客户端都是「副总督」；
##   * 任意客户端都可以暂停/变速（服务器默认不锁权限）；
##   * 中途加入的客户端会自动收到全量快照；
##   * 进程被强制结束时只损失最后一次自动存档之后的进度（默认 2 分钟）。

const SAVE_DIR := "user://saves"
var _session
var _net
var _cfg: Dictionary = {}
var _autosave_timer: Timer = null
var _status_timer: Timer = null
var _exit_timer: Timer = null
var _query_udp: PacketPeerUDP = null
var _query_timer: Timer = null

## 解析命令行（拆出来便于单测）
static func parse_args(args: Array) -> Dictionary:
	var out := {
		"port": 7777, "room": "专用服务器", "password": "", "slot": "dedicated",
		"fresh": false, "seed": 20261207, "biome": "rainforest", "difficulty": 1,
		"speed": 1, "autosave": 120.0, "upnp": false, "exit_after": 0.0,
		"max_clients": 3, "query_port": 0, "no_query": false,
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
	return ""

func _initialize() -> void:
	await process_frame
	_cfg = parse_args(OS.get_cmdline_user_args())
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
		var reply := {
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
			"events": events,
		}
		_query_udp.set_dest_address(from_ip, from_port)
		_query_udp.put_packet(JSON.stringify(reply).to_utf8_buffer())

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
	print("DEDICATED_AUTOSAVE %s day=%d pop=%d size=%d" % [
		"ok" if ok else "fail", int(_session.world.day()), _session.world.colonists.size(),
		FileAccess.get_file_as_bytes("%s/colony_%s.json" % [SAVE_DIR, str(_cfg.slot)]).size()])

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
	print("DEDICATED_EXIT 存档完成，退出")
	quit(0)
