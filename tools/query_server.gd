extends SceneTree
## 专用服务器状态查询 CLI（v2.4）：
##   godot --headless --path . -s tools/query_server.gd -- --ip 1.2.3.4 --port 7777
## 默认查询端口 = 游戏端口 + 10；服务器可用 --query-port 覆盖。
## 成功输出 QUERY_OK 与一行摘要（退出码 0），失败输出 QUERY_FAIL（退出码 1）。

const ServerQuery := preload("res://scripts/net/server_query.gd")

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var ip := "127.0.0.1"
	var port := 7777
	var qport := -1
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
			_:
				i += 1
	ServerQuery.query(ip, port, qport, 1200)
	var deadline := Time.get_ticks_msec() + 4000
	while ServerQuery.state == "querying" and Time.get_ticks_msec() < deadline:
		await process_frame
		ServerQuery.poll()
	if ServerQuery.state == "ok":
		print("QUERY_OK ", ServerQuery.format_status(ServerQuery.result))
		print("QUERY_JSON ", JSON.stringify(ServerQuery.result))
		quit(0)
	else:
		print("QUERY_FAIL ", ServerQuery.message)
		quit(1)
