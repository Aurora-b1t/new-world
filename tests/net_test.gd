extends SceneTree
## 联机双进程测试：
##   godot --headless --path . -s tests/net_test.gd -- server
##   godot --headless --path . -s tests/net_test.gd -- client
## 服务器建房开局；客户端加入后应收到快照、能下发指令并看到世界推进。

var role := "server"
var frames := 0
var done := false
var Net = null
var Session = null

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		role = args[0]
	print("[%s] 启动" % role)
	await process_frame
	await process_frame
	Net = root.get_node("/root/Net")
	Session = root.get_node("/root/Session")
	if role == "server":
		_run_server()
	else:
		_run_client()

func _tick_frames(n: int) -> void:
	for i in n:
		await process_frame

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
	# 记录起始 tick：新开局现在从清晨 07:00（t=700）起步，进度判断要用相对增量
	var t_start: int = int(Session.world.t)
	# 等客户端加入（真实时间最多12秒）
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if Net.players.size() >= 2:
			break
	print("[server] players=", str(Net.players.keys()), " client_world=", Session.world != null)
	# 等待客户端指令生效（客户端请求3倍速）
	var had_client: bool = Net.players.size() >= 2
	var ping_sent := false
	var coop_ping := false
	var coop_color := false
	deadline = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		# 联机协作：每帧广播主机镜头位置；开局后发一次地图标记
		if had_client and Session.world != null:
			Net.send_cursor(Session.world.home)
			if not ping_sent:
				ping_sent = true
				Net.send_ping(Session.world.home + Vector2i(2, 0))
			if Net.pings.size() >= 1:
				coop_ping = true
			if Net.player_colors.size() >= 2:
				coop_color = true
		if Session.world != null and Session.world.t - t_start > 300:
			break
	print("[server] final t=", Session.world.t if Session.world != null else -1,
		" delta=", (Session.world.t - t_start) if Session.world != null else -1,
		" speed=", Session.world.speed if Session.world != null else -1)
	var coop_ok: bool = coop_ping and coop_color
	print("[server] coop: ping_seen=", coop_ping, " color_seen=", coop_color,
		" players=", Net.players.size(), " colors_now=", Net.player_colors.size())
	var ok: bool = Session.world != null and Session.world.t - t_start > 100 and had_client and coop_ok
	print("[server] RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _run_client() -> void:
	var joined := [false]
	var started := [false]
	Net.join_ok.connect(func() -> void: joined[0] = true)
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
	# 联机协作：客户端发送地图标记与镜头位置
	Net.send_ping(Vector2i(12, 12))
	Net.send_cursor(Vector2i(20, 30))
	var coop_ping: bool = Net.pings.size() >= 1
	var coop_cursor := false
	var coop_color: bool = Net.player_colors.size() >= 2
	# 客户端下发指令：3倍速 + 放置一个蓝图
	Session.request_command({"op": "speed", "v": 3})
	var w = Session.world
	var c: Vector2i = w.home + Vector2i(4, 0)
	Session.request_command({"op": "build", "def": "wall_wood", "cells": [[c.x, c.y]]})
	var saw_bp := [false]
	var deadline2 := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline2:
		await process_frame
		if Net.pings.size() >= 1:
			coop_ping = true
		if Net.peer_cursors.size() >= 1:
			coop_cursor = true
		if Session.world.entities.values().any(func(e): return e.etype == "bld" and e.def_id == "wall_wood"):
			saw_bp[0] = true
			break
	# 再同步8秒真实时间，验证世界持续推进
	var deadline3 := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline3:
		await process_frame
		if Net.pings.size() >= 1:
			coop_ping = true
		if Net.peer_cursors.size() >= 1:
			coop_cursor = true
	var t_now: int = Session.world.t
	var coop_ok: bool = coop_ping and coop_cursor and coop_color
	print("[client] t=", t_now, " delta=", t_now - t_snap, " blueprint=", saw_bp[0],
		" ping=", coop_ping, " cursor=", coop_cursor, " color=", coop_color,
		" cursors_now=", Net.peer_cursors.size(), " colors_now=", Net.player_colors.size())
	var ok: bool = t_now - t_snap > 100 and saw_bp[0] and not Session.world.is_authority and coop_ok
	print("[client] RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
