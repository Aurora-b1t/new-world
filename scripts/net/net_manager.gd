extends Node
## Net — 自动加载单例：ENet 联机（主机权威 + 快照/增量同步 + 指令RPC + 聊天）。

signal join_ok
signal join_fail(reason: String)
signal server_gone(reason: String)
signal peer_left(name: String)
signal rooms_changed

const PublicNet := preload("res://scripts/net/public_net.gd")

const DEFAULT_PORT := 7777
const DISCOVERY_PORT := 7778
const MAX_CLIENTS := 3  # 1总督 + 3副总督

## 房间信息（Sprint C：主机房管理 + 局域网发现）
var room_name := ""
var room_password := ""
var speed_locked := false
var pause_locked := false
var discovery_enabled := false
var _discovery_udp: PacketPeerUDP = null
var _discovery_cd := 0.0
var discovered_rooms: Array = []   # [{ip, port, name, players, day, ver, at}]
var _last_discovery: PacketPeerUDP = null

var active := false
var is_server := false
var players := {}        # 服务器：peer_id -> 名字；客户端：名字 -> 名字（两者 values() 均为玩家名）
var player_colors := {}  # peer_id -> 颜色索引（0..3）
var peer_cursors := {}   # peer_id -> {"cell": Vector2i, "at": int}
var pings: Array = []    # [{name, color, cell, until}]
var my_name := "副总督"
## 联机协作（Phase 4）：四位玩家的主题色
const COLORS := [
	Color(0.95, 0.80, 0.35), Color(0.45, 0.80, 1.0),
	Color(0.55, 0.95, 0.60), Color(0.95, 0.60, 0.85),
]
## 断线自动重连
var last_ip := ""
var last_port := DEFAULT_PORT
var join_password := ""
var reconnect_attempts := 0
var reconnect_timer := -1.0
var was_in_game := false   # 本次连接期间是否已进入对局（决定重连失败后退菜单还是只提示）
const RECONNECT_MAX := 3

## 统一取玩家名列表（服务器/客户端结构不同，UI 只依赖这个接口）
func color_of(peer_id: int) -> Color:
	return COLORS[int(player_colors.get(peer_id, 0)) % COLORS.size()]

## 名字 → 颜色（客户端只知道名字，按名字顺序取色）
func color_of_name(n: String) -> Color:
	for k in players:
		if str(players[k]) == n:
			return COLORS[int(player_colors.get(k, 0)) % COLORS.size()]
	return COLORS[0]

## 当前网络往返延迟（毫秒，-1=单机/无连接）
## P0-01：multiplayer 是 SceneMultiplayer，没有 get_peer()；必须先取 ENetMultiplayerPeer。
## 同时 multiplayer.get_peers() 返回 PackedInt32Array（不是 Array），不能赋给 Array 变量。
func latency_ms() -> int:
	if not active or not multiplayer.has_multiplayer_peer():
		return -1
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp == null:
		return -1
	var ids: PackedInt32Array = multiplayer.get_peers()
	if is_server:
		if ids.is_empty():
			return -1
		return _peer_stat(mp, ids[0], true)
	if not ids.is_empty() or mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		return _peer_stat(mp, 1, true)
	return -1

## 丢包率（%，-1=不可用）——Sprint C 网络健康图标
func packet_loss_pct() -> int:
	if not active or not multiplayer.has_multiplayer_peer():
		return -1
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp == null:
		return -1
	var ids: PackedInt32Array = multiplayer.get_peers()
	var target: int = 1
	if is_server:
		if ids.is_empty():
			return -1
		target = ids[0]
	else:
		if ids.is_empty() and mp.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			return -1
	var v := _peer_stat(mp, target, false)
	return v

## 读取 ENet 对端统计；rtt=true 取往返时间(ms)，否则取丢包率(%)
func _peer_stat(mp: ENetMultiplayerPeer, peer_id: int, rtt: bool) -> int:
	var p: ENetPacketPeer = mp.get_peer(peer_id)
	if p == null:
		return -1
	var kind: int = ENetPacketPeer.PEER_ROUND_TRIP_TIME if rtt else ENetPacketPeer.PEER_PACKET_LOSS
	# PEER_PACKET_LOSS 是 0..1 的浮点比例，延迟是浮点毫秒
	var v: float = p.get_statistic(kind)
	if rtt:
		return int(v)
	return int(round(v * 100.0))

func player_names() -> Array:
	var out: Array = []
	for v in players.values():
		out.append(str(v))
	return out

func host_game(port: int, p_room_name := "", p_password := "", auto_upnp := false,
		p_max_clients := MAX_CLIENTS) -> Error:
	leave(false)
	var peer := ENetMultiplayerPeer.new()
	# 4 人共治设计：最多 3 名副总督；允许调低（例如双人服务器）
	var err := peer.create_server(port, clampi(int(p_max_clients), 1, MAX_CLIENTS))
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_server = true
	active = true
	was_in_game = false
	room_name = str(p_room_name) if str(p_room_name).strip_edges() != "" else "总督的房间"
	room_password = str(p_password)
	if auto_upnp:
		PublicNet.map(port)
	last_port = port
	speed_locked = false
	pause_locked = false
	players.clear()
	player_colors.clear()
	players[1] = "总督"
	player_colors[1] = 0
	_multiplayer_signals(true)
	_start_discovery(int(port))
	return OK

func join_game(ip: String, port: int, p_name: String, p_password := "") -> void:
	leave(false)
	last_ip = ip
	last_port = port
	my_name = p_name if p_name.strip_edges() != "" else "副总督"
	join_password = str(p_password)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		join_fail.emit("无法连接（%d）" % err)
		return
	multiplayer.multiplayer_peer = peer
	is_server = false
	active = true
	# 记录「这次连接期间是否已经在局内」，重连失败时据此决定退回主菜单还是只提示
	was_in_game = Session.world != null
	_multiplayer_signals(true)

## hard=true 为玩家主动离开（清空重连意图）；内部重连/换房走 hard=false
func leave(hard := true) -> void:
	if multiplayer.multiplayer_peer != null:
		_multiplayer_signals(false)
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	_stop_discovery()
	# v2.3：主机离开时删除 UPnP 映射，避免路由器上残留端口
	if is_server:
		PublicNet.unmap()
	active = false
	is_server = false
	room_name = ""
	room_password = ""
	join_password = ""
	speed_locked = false
	pause_locked = false
	players.clear()
	player_colors.clear()
	peer_cursors.clear()
	pings.clear()
	# P1-15：退回主菜单/开单人局后，后台的重连计时器不得再劫持并摧毁新房间
	reconnect_timer = -1.0
	reconnect_attempts = 0
	if hard:
		was_in_game = false
		last_ip = ""

func in_session() -> bool:
	return active

## 是否真的可以向对端发包（peer 已断开时再 rpc 会刷 ERROR 日志）
func _can_send() -> bool:
	if not active or not multiplayer.has_multiplayer_peer():
		return false
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp == null:
		return false
	return mp.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED

# ---------------------------------------------------------------- 房间管理（Sprint C）
## 主机踢人：先通知对方原因，再断开该 peer
func kick_peer(peer_id: int, reason := "你已被房主移出房间") -> void:
	if not is_server or peer_id == 1 or not _can_send():
		return
	rpc_id(peer_id, "rpc_kicked", reason)
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(peer_id)
	rooms_changed.emit()

## 暂停/变速权限：锁定后只有总督（peer 1）能改
func set_speed_locked(on: bool) -> void:
	speed_locked = on
	if is_server and _can_send():
		rpc("rpc_room_state", speed_locked, pause_locked)

func set_pause_locked(on: bool) -> void:
	pause_locked = on
	if is_server and _can_send():
		rpc("rpc_room_state", speed_locked, pause_locked)

func can_change_speed(peer_id: int) -> bool:
	if not speed_locked:
		return true
	return peer_id == 1

func can_pause(peer_id: int) -> bool:
	if not pause_locked:
		return true
	return peer_id == 1

@rpc("authority", "call_remote", "reliable")
func rpc_room_state(p_speed_locked: bool, p_pause_locked: bool) -> void:
	speed_locked = p_speed_locked
	pause_locked = p_pause_locked
	rooms_changed.emit()

@rpc("authority", "call_remote", "reliable")
func rpc_kicked(reason: String) -> void:
	_abort_connection(reason)
	join_fail.emit(reason)

# ---------------------------------------------------------------- 局域网发现（UDP 广播）
func _start_discovery(port: int) -> void:
	_stop_discovery()
	discovery_enabled = true
	var udp := PacketPeerUDP.new()
	var err := udp.bind(0)  # 任意本地端口发广播
	if err != OK:
		discovery_enabled = false
		return
	_discovery_udp = udp
	_discovery_cd = 0.0

func _stop_discovery() -> void:
	discovery_enabled = false
	if _discovery_udp != null:
		_discovery_udp.close()
		_discovery_udp = null
	if _last_discovery != null:
		_last_discovery.close()
		_last_discovery = null

## 加入页：开始监听局域网广播（主菜单打开加入面板时调用）
func start_scanning() -> void:
	if _last_discovery != null:
		return
	var udp := PacketPeerUDP.new()
	udp.set_broadcast_enabled(true)
	var err := udp.bind(DISCOVERY_PORT)
	if err != OK:
		return
	_last_discovery = udp
	discovered_rooms.clear()

func stop_scanning() -> void:
	if _last_discovery != null:
		_last_discovery.close()
		_last_discovery = null

## 局域网房间列表（10 秒内广播过）
func rooms_fresh() -> Array:
	var now := Time.get_ticks_msec()
	var out: Array = []
	for r in discovered_rooms:
		if now - int(r.get("at", 0)) < 10000:
			out.append(r)
	return out

func _tick_discovery(delta: float) -> void:
	# 主机：每 1 秒广播一次房间信息
	if discovery_enabled and is_server and _discovery_udp != null:
		_discovery_cd -= delta
		if _discovery_cd <= 0.0:
			_discovery_cd = 1.0
			var payload := {
				"n": room_name,
				"v": 1,
				"pl": players.size(),
				"day": Session.world.day() if Session.world != null else 0,
				"pw": 1 if room_password != "" else 0,
				"port": _host_port(),
			}
			var data: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
			_discovery_udp.set_dest_address("255.255.255.255", DISCOVERY_PORT)
			_discovery_udp.put_packet(data)
			if is_instance_valid(_discovery_udp):
				_discovery_udp.set_dest_address("127.0.0.1", DISCOVERY_PORT)
				_discovery_udp.put_packet(data)
	# 加入页：收集广播
	if _last_discovery != null:
		while _last_discovery.get_available_packet_count() > 0:
			var raw := _last_discovery.get_packet()
			var parsed = JSON.parse_string(raw.get_string_from_utf8())
			if typeof(parsed) != TYPE_DICTIONARY or not (parsed as Dictionary).has("n"):
				continue
			var ip: String = _last_discovery.get_packet_ip()
			if ip == "" or ip == "0.0.0.0":
				ip = "127.0.0.1"
			var rec := {
				"ip": ip, "port": int((parsed as Dictionary).get("port", DEFAULT_PORT)),
				"name": str(parsed.n), "players": int(parsed.get("pl", 1)),
				"day": int(parsed.get("day", 0)), "pw": int(parsed.get("pw", 0)),
				"at": Time.get_ticks_msec(),
			}
			var replaced := false
			for i in discovered_rooms.size():
				var old: Dictionary = discovered_rooms[i]
				if str(old.get("ip", "")) == ip and int(old.get("port", 0)) == int(rec.port):
					discovered_rooms[i] = rec
					replaced = true
					break
			if not replaced:
				discovered_rooms.append(rec)

## 当前主机端口（ENet 服务器实际监听端口）
func _host_port() -> int:
	if not is_server:
		return DEFAULT_PORT
	return last_port if last_port > 0 else DEFAULT_PORT
func _multiplayer_signals(on: bool) -> void:
	var mp := multiplayer
	if on:
		mp.peer_connected.connect(_on_peer_connected)
		mp.peer_disconnected.connect(_on_peer_disconnected)
		mp.connected_to_server.connect(_on_connected)
		mp.connection_failed.connect(_on_connect_failed)
		mp.server_disconnected.connect(_on_server_disconnected)
	else:
		if mp.peer_connected.is_connected(_on_peer_connected):
			mp.peer_connected.disconnect(_on_peer_connected)
			mp.peer_disconnected.disconnect(_on_peer_disconnected)
			mp.connected_to_server.disconnect(_on_connected)
			mp.connection_failed.disconnect(_on_connect_failed)
			mp.server_disconnected.disconnect(_on_server_disconnected)

## 服务器：玩家名 + 主题色索引（客户端据此显示队友颜色）
func _players_payload() -> Array:
	var out: Array = []
	for pid in players:
		out.append([str(players[pid]), int(player_colors.get(pid, 0))])
	return out

func _on_peer_connected(id: int) -> void:
	if is_server and Session.world != null:
		# 中途加入：直接发全量快照
		rpc_id(id, "rpc_snapshot", Session.world.to_dict())
		rpc_id(id, "rpc_players", _players_payload())
		rpc("rpc_players", _players_payload())

func _on_peer_disconnected(id: int) -> void:
	if is_server:
		var n: String = players.get(id, "副总督")
		players.erase(id)
		player_colors.erase(id)
		peer_cursors.erase(id)
		peer_left.emit(n)
		rpc("rpc_players", _players_payload())

func _on_connect_failed() -> void:
	var ip := last_ip
	var port := last_port
	leave(false)
	if ip != "" and reconnect_attempts < RECONNECT_MAX:
		reconnect_attempts += 1
		reconnect_timer = 2.0
		last_ip = ip
		last_port = port
		if was_in_game:
			Session.alert.emit("与主机断开连接，正在尝试重连（%d/%d）……" %
				[reconnect_attempts, RECONNECT_MAX], "warn")
		return
	# P0-08：重连走的是 connection_failed 而不是 server_disconnected。
	# 原先这里只发隐藏主菜单监听的 join_fail，导致 server_gone 永不可达、客户端永久卡死在冻结世界。
	if was_in_game:
		_abort_connection("与主机断开连接，重连失败。")
	else:
		reconnect_attempts = 0
		join_fail.emit("连接失败：请检查IP与端口。")

func _on_server_disconnected() -> void:
	var ip := last_ip
	var port := last_port
	leave(false)
	if ip != "" and reconnect_attempts < RECONNECT_MAX:
		reconnect_attempts += 1
		reconnect_timer = 2.0
		last_ip = ip
		last_port = port
		Session.alert.emit("与主机断开连接，正在尝试重连（%d/%d）……" %
			[reconnect_attempts, RECONNECT_MAX], "warn")
		return
	_abort_connection("与主机断开连接。")

## 彻底断开：退主菜单 + 释放世界 + 通知 UI（失败重连的全部出口汇聚到这里）
func _abort_connection(reason: String) -> void:
	var in_game: bool = was_in_game or Session.world != null
	was_in_game = false
	reconnect_attempts = 0
	reconnect_timer = -1.0
	if in_game:
		# 统一走 Session.client_drop：释放冻结世界、回主菜单并提示
		Session.client_drop(reason)
	else:
		Session.alert.emit(reason, "danger")
	server_gone.emit(reason)

## 重连计时（由 _process 驱动）
func try_reconnect_now() -> void:
	if last_ip == "":
		return
	join_game(last_ip, last_port, my_name)

func _on_connected() -> void:
	reconnect_attempts = 0
	reconnect_timer = -1.0
	rpc_id(1, "rpc_register", my_name, join_password)

# ---------------------------------------------------------------- RPC
@rpc("any_peer", "call_remote", "reliable")
func rpc_register(p_name: String, p_pass := "") -> void:
	if is_server:
		var pid := multiplayer.get_remote_sender_id()
		# 房间密码校验（Sprint C）：不匹配直接拒绝并断开
		if room_password != "" and str(p_pass) != room_password:
			rpc_id(pid, "rpc_kicked", "房间密码错误")
			rpc_id(pid, "rpc_players", _players_payload())
			if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
				(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(pid, true)
			return
		players[pid] = p_name
		# 分配未占用的主题色
		var used: Array = []
		for k in player_colors:
			used.append(int(player_colors[k]))
		var ci := 0
		while used.has(ci) and ci < COLORS.size() - 1:
			ci += 1
		player_colors[pid] = ci
		rpc("rpc_players", _players_payload())

@rpc("authority", "call_remote", "reliable")
func rpc_players(list: Array) -> void:
	Session.players_changed.emit()
	players.clear()
	player_colors.clear()
	# 载荷：[名字, 颜色索引]；键值都存名字，避免 UI 显示 "true"
	var ci := 0
	for item in list:
		var nm := ""
		var col := ci
		if typeof(item) == TYPE_ARRAY and (item as Array).size() >= 2:
			nm = str(item[0])
			col = int(item[1])
		else:
			nm = str(item)
		players[nm] = nm
		player_colors[nm] = col
		ci += 1

@rpc("any_peer", "call_remote", "reliable")
func rpc_command(cmd: Dictionary) -> void:
	if is_server:
		Session.apply_command(cmd, multiplayer.get_remote_sender_id())

@rpc("authority", "call_remote", "reliable")
func rpc_snapshot(snap: Dictionary) -> void:
	Session.start_client_from_snapshot(snap)
	join_ok.emit()

@rpc("authority", "call_remote", "reliable")
func rpc_delta(d: Dictionary) -> void:
	Session.client_apply_delta(d)

@rpc("any_peer", "call_remote", "reliable")
func rpc_chat(text: String, sender: String) -> void:
	if is_server:
		var origin := multiplayer.get_remote_sender_id()
		for id in multiplayer.get_peers():
			if id != origin:
				rpc_id(id, "rpc_chat", text, sender)
	Session.chat_msg.emit(sender, text)

@rpc("any_peer", "call_remote", "unreliable")
func rpc_cursor(peer_id: int, cell: Vector2i, color_idx: int = 0) -> void:
	if is_server:
		var origin := multiplayer.get_remote_sender_id()
		var ci: int = int(player_colors.get(origin, color_idx))
		peer_cursors[origin] = {"cell": cell, "at": Time.get_ticks_msec(), "color": ci}
		for id in multiplayer.get_peers():
			if id != origin:
				rpc_id(id, "rpc_cursor", origin, cell, ci)
	else:
		peer_cursors[peer_id] = {"cell": cell, "at": Time.get_ticks_msec(), "color": color_idx}

@rpc("any_peer", "call_remote", "reliable")
func rpc_ping(cell: Vector2i, who: String, color_idx: int) -> void:
	if is_server:
		var origin := multiplayer.get_remote_sender_id()
		var nm: String = str(players.get(origin, who))
		var ci: int = int(player_colors.get(origin, color_idx))
		_apply_ping(nm, ci, cell)
		for id in multiplayer.get_peers():
			if id != origin:
				rpc_id(id, "rpc_ping", cell, nm, ci)
	else:
		_apply_ping(who, color_idx, cell)

# ---------------------------------------------------------------- 客户端调用
func send_command(cmd: Dictionary) -> void:
	if active and not is_server:
		rpc_id(1, "rpc_command", cmd)
	elif is_server:
		Session.apply_command(cmd)

func broadcast_delta(d: Dictionary) -> void:
	if is_server and _can_send():
		rpc("rpc_delta", d)

func broadcast_snapshot(snap: Dictionary) -> void:
	if is_server and _can_send():
		rpc("rpc_snapshot", snap)

## 发送镜头位置（每 0.4s 调用，Unreliable）
func send_cursor(cell: Vector2i) -> void:
	if not _can_send():
		return
	if is_server:
		for id in multiplayer.get_peers():
			rpc_id(id, "rpc_cursor", 1, cell, int(player_colors.get(1, 0)))
	else:
		rpc_id(1, "rpc_cursor", 0, cell, 0)

## 发送地图标记（P 键）
func send_ping(cell: Vector2i) -> void:
	var who := "总督" if is_server else my_name
	var ci := int(player_colors.get(1, 0)) if is_server else int(player_colors.get(my_name, 1))
	# 本地立即显示（队友由服务器转发）
	_apply_ping(who, ci, cell)
	if not _can_send():
		return
	if is_server:
		for id in multiplayer.get_peers():
			rpc_id(id, "rpc_ping", cell, who, ci)
	else:
		rpc_id(1, "rpc_ping", cell, who, ci)

func _apply_ping(who: String, color_idx: int, cell: Vector2i) -> void:
	pings.append({"name": who, "color": COLORS[color_idx % COLORS.size()],
		"cell": cell, "until": Time.get_ticks_msec() + 3000})
	if pings.size() > 12:
		pings = pings.slice(pings.size() - 12)
	Session.chat_msg.emit("📍 " + who, "标记了 (%d, %d)" % [cell.x, cell.y])

func _process(delta: float) -> void:
	_tick_discovery(delta)
	# 重连计时
	if reconnect_timer > 0.0:
		reconnect_timer -= delta
		if reconnect_timer <= 0.0:
			reconnect_timer = -1.0
			try_reconnect_now()
	# 清理过期标记/光标
	var now := Time.get_ticks_msec()
	if not pings.is_empty():
		var keep: Array = []
		for p in pings:
			if int(p.until) > now:
				keep.append(p)
		pings = keep
	if not peer_cursors.is_empty():
		for pid in peer_cursors.keys():
			if now - int(peer_cursors[pid].get("at", 0)) > 6000:
				peer_cursors.erase(pid)

func send_chat(text: String) -> void:
	var sender := "总督" if is_server else my_name
	Session.chat_msg.emit(sender, text)
	if not _can_send():
		return
	if is_server:
		for id in multiplayer.get_peers():
			rpc_id(id, "rpc_chat", text, sender)
	else:
		rpc_id(1, "rpc_chat", text, sender)
