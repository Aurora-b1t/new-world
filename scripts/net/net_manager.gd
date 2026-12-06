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
var my_name := "副总督"

## 统一取玩家名列表（服务器/客户端结构不同，UI 只依赖这个接口）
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
	players[1] = "总督"
	_multiplayer_signals(true)
	return OK

func join_game(ip: String, port: int, p_name: String) -> void:
	leave()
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

func _on_peer_connected(id: int) -> void:
	if is_server and Session.world != null:
		# 中途加入：直接发全量快照
		rpc_id(id, "rpc_snapshot", Session.world.to_dict())
		rpc("rpc_players", players.values())

func _on_peer_disconnected(id: int) -> void:
	if is_server:
		var n: String = players.get(id, "副总督")
		players.erase(id)
		peer_left.emit(n)
		rpc("rpc_players", players.values())

func _on_connected() -> void:
	rpc_id(1, "rpc_register", my_name)

func _on_connect_failed() -> void:
	leave()
	join_fail.emit("连接失败：请检查IP与端口。")

func _on_server_disconnected() -> void:
	leave()
	server_gone.emit("与主机断开连接。")

# ---------------------------------------------------------------- RPC
@rpc("any_peer", "call_remote", "reliable")
func rpc_register(p_name: String) -> void:
	if is_server:
		players[multiplayer.get_remote_sender_id()] = p_name
		rpc("rpc_players", players.values())

@rpc("authority", "call_remote", "reliable")
func rpc_players(list: Array) -> void:
	Session.players_changed.emit()
	players.clear()
	# 客户端只拿到名字列表：键值都存名字，避免 UI 显示 "true"
	for n in list:
		players[str(n)] = str(n)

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

func send_chat(text: String) -> void:
	var sender := "总督" if is_server else my_name
	Session.chat_msg.emit(sender, text)
	if is_server:
		for id in multiplayer.get_peers():
			rpc_id(id, "rpc_chat", text, sender)
	else:
		rpc_id(1, "rpc_chat", text, sender)
