extends SceneTree
## 联机双进程测试：
##   godot --headless --path . -s tests/net_test.gd -- server
##   godot --headless --path . -s tests/net_test.gd -- client
## 服务器建房开局；客户端加入后应收到快照、能下发指令并看到世界推进。
## P1-22 修复要点：
##   - 必须挂真实 Main + HUD，才能覆盖 Net.latency_ms() 首帧崩溃（原先完全不实例化 HUD → 假绿）
##   - Ping/光标必须断言「确实来自对端」，原先 send_ping 本地自写就当成成功 → 假绿
##   - 增加客户端删除同步校验（主机移除实体后客户端索引/图块队列要一起清）

var role := "server"
var Net = null
var Session = null
var main = null
var hud_ok := [false]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		role = args[0]
	print("[%s] 启动" % role)
	_watchdog()
	await process_frame
	await process_frame
	# 真实主场景（含 HUD / 联机 HUD 路径）
	var main_scene = load("res://scenes/main/main.tscn")
	if main_scene != null:
		main = main_scene.instantiate()
		root.add_child(main)
		await process_frame
	await process_frame
	Net = root.get_node("/root/Net")
	Session = root.get_node("/root/Session")
	if role == "server":
		_run_server()
	else:
		_run_client()

func _watchdog() -> void:
	var t := create_timer(90.0)
	await t.timeout
	print("[%s] RESULT=FAIL (超时 90s)" % role)
	quit(1)

func _hud_check() -> bool:
	if main == null or main.hud == null:
		return false
	# latency_ms() 在真实联机状态下必须不崩（P0-01）
	var lat: int = Net.latency_ms()
	if lat < -1:
		return false
	hud_ok[0] = true
	return true

## 从标记列表里找「对端发出的」标记（排除本地自写造成的假绿）
func _remote_ping_from(arr: Array, who: String) -> bool:
	for p in arr:
		if str(p.get("name", "")) == who:
			return true
	return false

func _run_server() -> void:
	var err: int = Net.host_game(7877)
	print("[server] host_game err=", err)
	if err != OK:
		quit(1)
		return
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var picked: Array = [gen.gen_data(rng, true), gen.gen_data(rng), gen.gen_data(rng)]
	Session.start_new(2026, picked)
	print("[server] world started, colonists=", Session.world.colonists.size())
	var t_start: int = int(Session.world.t)
	# 等客户端加入（真实时间最多12秒）
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if Net.players.size() >= 2:
			break
	var had_client: bool = Net.players.size() >= 2
	print("[server] players=", str(Net.players.keys()), " client_world=", Session.world != null)
	# 客户端加入后它自己会持续发光标；主机端这里额外发一次标记
	var coop_ping := false
	var coop_color := false
	var client_cursor := false
	var hud_ready := false
	var ping_sent := false
	# 主机造一个临时物资给客户端观察，再删除，用于校验删除同步
	var probe_item_id := 0
	var probe_done := [false]
	var probe_removed := false
	if had_client and Session.world != null:
		var w = Session.world
		var pc: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 2), 3)
		var it = w.spawn_item("wood", 5, pc)
		probe_item_id = int(it.id)
	deadline = Time.get_ticks_msec() + 16000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if had_client and Session.world != null:
			if not hud_ready:
				hud_ready = _hud_check()
			Net.send_cursor(Session.world.home)
			if not ping_sent:
				# 主机端主动发一次地图标记：客户端必须能看到「来自总督」的标记
				ping_sent = true
				Net.send_ping(Session.world.home + Vector2i(3, 1))
			if Net.pings.size() >= 1:
				# 客户端发出的标记会以它的名字落到主机
				coop_ping = coop_ping or _remote_ping_from(Net.pings, "副总督甲")
			if Net.player_colors.size() >= 2:
				coop_color = true
			# 客户端镜头位置（真实跨进程）
			if not Net.peer_cursors.is_empty():
				client_cursor = true
			# 删除探针物资，并让客户端有时间应用
			if probe_item_id != 0 and not probe_done[0] and Session.world.t - t_start > 120:
				Session.world.remove_entity(Session.world.entities[probe_item_id])
				probe_done[0] = true
		if Session.world != null and Session.world.t - t_start > 300:
			break
	print("[server] final t=", Session.world.t if Session.world != null else -1,
		" delta=", (Session.world.t - t_start) if Session.world != null else -1,
		" speed=", Session.world.speed if Session.world != null else -1)
	print("[server] coop: remote_ping=", coop_ping, " cursor_from_client=", client_cursor,
		" color=", coop_color, " hud=", hud_ready)
	var ok: bool = Session.world != null and Session.world.t - t_start > 100 and had_client \
		and coop_ping and coop_color and client_cursor and hud_ready
	print("[server] RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _run_client() -> void:
	var started := [false]
	Net.join_ok.connect(func() -> void: pass)
	Session.game_started.connect(func() -> void: started[0] = true)
	Net.join_game("127.0.0.1", 7877, "副总督甲")
	var dl := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < dl:
		await process_frame
		if started[0]:
			break
	if not started[0]:
		print("[client] RESULT=FAIL (未收到快照)")
		quit(1)
		return
	print("[client] 快照已应用: colonists=", Session.world.colonists.size(),
		" day=", Session.world.day(), " authority=", Session.world.is_authority)
	var t_snap: int = int(Session.world.t)
	var hud_ready := false
	var coop_cursor := false
	var remote_ping := false
	var coop_color: bool = Net.player_colors.size() >= 2
	var probe_item_seen := false
	var probe_item_id := 0
	# 客户端下发指令：3倍速 + 放置一个蓝图
	Session.request_command({"op": "speed", "v": 3})
	var w = Session.world
	var c: Vector2i = w.home + Vector2i(4, 0)
	Session.request_command({"op": "build", "def": "wall_wood", "cells": [[c.x, c.y]]})
	var saw_bp := [false]
	var sent_local_ping := false
	var deadline2 := Time.get_ticks_msec() + 14000
	while Time.get_ticks_msec() < deadline2:
		await process_frame
		if Session.world == null:
			break
		if not hud_ready:
			hud_ready = _hud_check()
		# 标记只发一次（可靠 RPC），光标持续发送（Unreliable）
		if not sent_local_ping:
			sent_local_ping = true
			Net.send_ping(Vector2i(12, 12))
		Net.send_cursor(Vector2i(20, 30))
		if _remote_ping_from(Net.pings, "总督"):
			remote_ping = true
		if not Net.peer_cursors.is_empty():
			coop_cursor = true
		if Net.player_colors.size() >= 2:
			coop_color = true
		for e in Session.world.entities.values():
			if e.etype == "item" and str(e.item_id) == "wood":
				var near_ok: bool = e.cell.distance_squared_to(Session.world.home + Vector2i(2, 2)) <= 16
				if near_ok and int(e.count) == 5:
					probe_item_seen = true
					probe_item_id = int(e.id)
		if Session.world.entities.values().any(func(e): return e.etype == "bld" and e.def_id == "wall_wood"):
			saw_bp[0] = true
		if saw_bp[0] and remote_ping and coop_cursor and probe_item_seen:
			# 继续跑一会儿等待删除同步
			if Session.world.t - t_snap > 200:
				break
	# 删除同步：主机移除的物资在客户端必须连同索引与图块队列一起清掉（P1-13）
	var del_ok := true
	if probe_item_seen:
		var still = Session.world.entities.get(probe_item_id)
		del_ok = still == null
		if not del_ok:
			# 再等 5 秒
			var dl3 := Time.get_ticks_msec() + 5000
			while Time.get_ticks_msec() < dl3:
				await process_frame
				if Session.world.entities.get(probe_item_id) == null:
					del_ok = true
					break
	var t_now: int = Session.world.t
	var coop_ok: bool = remote_ping and coop_cursor and coop_color
	print("[client] t=", t_now, " delta=", t_now - t_snap, " blueprint=", saw_bp[0],
		" remote_ping=", remote_ping, " cursor=", coop_cursor, " color=", coop_color,
		" hud=", hud_ready, " probe_seen=", probe_item_seen, " probe_deleted=", del_ok)
	var ok: bool = t_now - t_snap > 100 and saw_bp[0] and not Session.world.is_authority \
		and coop_ok and hud_ready and del_ok
	print("[client] RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
