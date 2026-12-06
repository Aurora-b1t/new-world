extends Node
## Net — 自动加载单例：ENet 联机（主机权威 + 快照/增量同步 + 指令RPC + 聊天）。

signal join_ok
signal join_fail(reason: String)
signal server_gone(reason: String)
signal peer_left(name: String)

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 3  # 1总督 + 3副总督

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
var reconnect_attempts := 0
var reconnect_timer := -1.0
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
func latency_ms() -> int:
	if not active or not multiplayer.has_multiplayer_peer():
		return -1
	var peer = null
	if is_server:
		var ids: Array = multiplayer.get_peers()
		if ids.is_empty():
			return -1
		peer = multiplayer.get_peer(ids[0])
	else:
		peer = multiplayer.get_peer(1)
	if peer is ENetPacketPeer:
		return int((peer as ENetPacketPeer).get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	return -1

func player_names() -> Array:
	var out: Array = []
	for v in players.values():
		out.append(str(v))
	return out

func host_game(port: int) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_server = true
	active = true
	players.clear()
	player_colors.clear()
	players[1] = "总督"
	player_colors[1] = 0
	_multiplayer_signals(true)
	return OK

func join_game(ip: String, port: int, p_name: String) -> void:
	leave()
	last_ip = ip
	last_port = port
	my_name = p_name if p_name.strip_edges() != "" else "副总督"
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		join_fail.emit("无法连接（%d）" % err)
		return
	multiplayer.multiplayer_peer = peer
	is_server = false
	active = true
	_multiplayer_signals(true)

func leave() -> void:
	if multiplayer.multiplayer_peer != null:
		_multiplayer_signals(false)
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	active = false
	is_server = false
	players.clear()
	player_colors.clear()
	peer_cursors.clear()
	pings.clear()

func in_session() -> bool:
	return active

# ---------------------------------------------------------------- 信号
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
	leave()
	if ip != "" and reconnect_attempts < RECONNECT_MAX:
		reconnect_attempts += 1
		reconnect_timer = 2.0
		last_ip = ip
		last_port = port
		return
	reconnect_attempts = 0
	join_fail.emit("连接失败：请检查IP与端口。")

func _on_server_disconnected() -> void:
	var ip := last_ip
	var port := last_port
	leave()
	if ip != "" and reconnect_attempts < RECONNECT_MAX:
		reconnect_attempts += 1
		reconnect_timer = 2.0
		last_ip = ip
		last_port = port
		Session.alert.emit("与主机断开连接，正在尝试重连（%d/%d）……" %
			[reconnect_attempts, RECONNECT_MAX], "warn")
		return
	reconnect_attempts = 0
	server_gone.emit("与主机断开连接。")

## 重连计时（由 _process 驱动）
func try_reconnect_now() -> void:
	if last_ip == "":
		return
	join_game(last_ip, last_port, my_name)

func _on_connected() -> void:
	reconnect_attempts = 0
	reconnect_timer = -1.0
	rpc_id(1, "rpc_register", my_name)

# ---------------------------------------------------------------- RPC
@rpc("any_peer", "call_remote", "reliable")
func rpc_register(p_name: String) -> void:
	if is_server:
		var pid := multiplayer.get_remote_sender_id()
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
	if is_server:
		rpc("rpc_delta", d)

func broadcast_snapshot(snap: Dictionary) -> void:
	if is_server:
		rpc("rpc_snapshot", snap)

## 发送镜头位置（每 0.4s 调用，Unreliable）
func send_cursor(cell: Vector2i) -> void:
	if not active:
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
	if not active:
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
	if is_server:
		for id in multiplayer.get_peers():
			rpc_id(id, "rpc_chat", text, sender)
	else:
		rpc_id(1, "rpc_chat", text, sender)
