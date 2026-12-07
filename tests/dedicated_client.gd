extends SceneTree
## 专用服务器冒烟客户端（v2.3）：
##   godot --headless --path . -s tests/dedicated_client.gd -- --port 7911
## 连接本机专用服务器，等待全量快照并断言客户端世界可用。

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var port := 7777
	for i in args.size():
		if str(args[i]) == "--port" and i + 1 < args.size():
			port = int(str(args[i + 1]))
	var net = root.get_node_or_null("/root/Net")
	var s = root.get_node_or_null("/root/Session")
	if net == null or s == null:
		print("DEDICATED_CLIENT_FAIL 缺少 Net/Session 自动加载")
		quit(1)
		return
	net.join_game("127.0.0.1", port, "CI副总督")
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if s.world != null:
			break
	if s.world == null:
		print("DEDICATED_CLIENT_FAIL 15 秒内未收到世界快照（服务器未启动/端口不符/密码错误）")
		quit(1)
		return
	var ok: bool = (not bool(s.world.is_authority)) and s.world.colonists.size() > 0 \
			and s.world.entities.size() > 0
	print("DEDICATED_CLIENT_%s authority=%s pop=%d entities=%d" % [
		"OK" if ok else "FAIL", str(s.world.is_authority),
		s.world.colonists.size(), s.world.entities.size()])
	net.leave()
	quit(0 if ok else 1)
