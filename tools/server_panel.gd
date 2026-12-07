extends SceneTree
## 只读服务器监控面板（v2.5）：
##   godot --headless --path . -s tools/server_panel.gd -- --ip 1.2.3.4 --port 7777 [--once] [--interval 2]
##
## 通过 UDP 状态查询（默认端口 = 游戏端口 + 10）反复读取服务器状态并打印：
##   房间/天数/人口/在线/密码、食物储备、平均心情、已研究科技数、敌对单位、最近 5 条事件。
## 纯只读，不加入对局、不需要密码；服务器不可达时打印 SERVER_PANEL_FAIL。

const ServerQuery := preload("res://scripts/net/server_query.gd")

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var ip := "127.0.0.1"
	var port := 7777
	var qport := -1
	var interval := 2.0
	var once := false
	var i := 0
	while i < args.size():
		var a := str(args[i])
		var v := str(args[i + 1]) if i + 1 < args.size() else ""
		match a:
			"--ip":
				ip = v
				i += 2
			"--port":
				port = int(v) if v.is_valid_int() else port
				i += 2
			"--query-port":
				qport = int(v) if v.is_valid_int() else -1
				i += 2
			"--interval":
				interval = maxf(0.5, float(v)) if v.is_valid_float() else interval
				i += 2
			"--once":
				once = true
				i += 1
			_:
				i += 1
	while true:
		ServerQuery.reset()
		ServerQuery.query(ip, port, qport, 1200)
		var deadline := Time.get_ticks_msec() + 4000
		while ServerQuery.state == "querying" and Time.get_ticks_msec() < deadline:
			await process_frame
			ServerQuery.poll()
		if ServerQuery.state == "ok":
			print("SERVER_PANEL_OK")
			print(ServerQuery.format_panel(ServerQuery.result))
		else:
			print("SERVER_PANEL_FAIL ", ServerQuery.message)
			if once:
				quit(1)
				return
		if once:
			quit(0 if ServerQuery.state == "ok" else 1)
			return
		await create_timer(interval).timeout
