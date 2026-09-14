extends Node
## Session — 自动加载单例：持有世界、驱动tick、应用指令、存档读档。

signal alert(text: String, kind: String)
signal colony_over
signal game_started
signal players_changed
signal chat_msg(sender: String, text: String)
signal back_to_menu

const TPS := 10.0
const SAVE_PATH := "user://saves/colony_save.json"

var world = null
var mode := "menu"        # menu / host / client
var accum := 0.0
var delta_accum := 0.0
var last_ev_sent := -1
var last_delta_ev := -1
var autosaved_day := 0
var candidates: Array = []   # 开局人物候选（字典数组）

func _ready() -> void:
	world = null

func _process(delta: float) -> void:
	if world == null:
		return
	if world.is_authority:
		if world.speed > 0:
			accum += delta * float(world.speed) * TPS
			var steps := mini(int(accum), 60)
			if steps > 0:
				accum -= float(steps)
			for i in steps:
				world.tick()
				if world.over:
					colony_over.emit()
					world.speed = 0
					break
			if steps > 0:
				_autosave_check()
		if Net.active and Net.is_server:
			delta_accum += delta
			if delta_accum >= 0.25:
				delta_accum = 0.0
				var d: Dictionary = world.delta_dict(last_delta_ev)
				last_delta_ev = world.ev_seq - 1
				d["players"] = Net.players.values()
				Net.broadcast_delta(d)

func _autosave_check() -> void:
	if world == null:
		return
	var day: int = world.day()
	if day != autosaved_day:
		autosaved_day = day
		save_game(true)

# ---------------------------------------------------------------- 开局
func gen_candidates(n: int) -> Array:
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var out: Array = []
	for i in n:
		out.append(gen.gen_data(rng, i == 0))
	return out

func start_new(seed_v: int, picked: Array) -> void:
	var W = load("res://scripts/sim/world.gd")
	world = W.new()
	world.is_authority = true
	world.on_event = _on_world_event
	world.generate(seed_v)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v + 1
	var ang := 0.0
	for data in picked:
		ang += TAU / float(picked.size())
		var c: Vector2i = world.home + Vector2i(int(cos(ang) * 2.5), int(sin(ang) * 2.5))
		c = world.find_nearby_passable(c, 3)
		if c == Vector2i(-1, -1):
			c = world.home
		world.spawn_colonist(data, c)
	mode = "host" if Net.active and Net.is_server else "single"
	autosaved_day = world.day()
	game_started.emit()
	save_game(true)
	if Net.active and Net.is_server:
		last_delta_ev = world.ev_seq - 1
		Net.broadcast_snapshot(world.to_dict())

func _on_world_event(text: String, kind: String) -> void:
	alert.emit(text, kind)

# ---------------------------------------------------------------- 客户端
func start_client_from_snapshot(snap: Dictionary) -> void:
	var W = load("res://scripts/sim/world.gd")
	world = W.from_dict(snap)
	world.is_authority = false
	world.on_event = _on_world_event
	mode = "client"
	last_ev_sent = world.ev_seq - 1
	game_started.emit()

func client_apply_delta(d: Dictionary) -> void:
	if world != null and not world.is_authority:
		world.apply_delta(d)
		if world.over:
			colony_over.emit()

func client_drop(reason: String) -> void:
	if mode == "client":
		reset_to_menu()
		alert.emit(reason, "danger")

# ---------------------------------------------------------------- 指令
func request_command(cmd: Dictionary) -> void:
	## UI 统一入口：权威端本地执行，客户端转发主机
	if world != null and world.is_authority:
		apply_command(cmd)
	else:
		Net.send_command(cmd)

func apply_command(cmd: Dictionary, _from_peer := 0) -> void:
	if world == null or not world.is_authority:
		return
	world.exec_op(cmd)

# ---------------------------------------------------------------- 存档
func save_game(quiet := false) -> bool:
	if world == null or not world.is_authority:
		return false
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		if not quiet:
			alert.emit("存档失败！", "danger")
		return false
	f.store_string(JSON.stringify(world.to_dict()))
	f.close()
	if not quiet:
		alert.emit("已保存。", "info")
	return true

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func load_game() -> bool:
	if not has_save():
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed == null:
		alert.emit("存档损坏，无法读取。", "danger")
		return false
	var W = load("res://scripts/sim/world.gd")
	world = W.from_dict(parsed)
	world.is_authority = true
	world.on_event = _on_world_event
	mode = "host" if Net.active and Net.is_server else "single"
	autosaved_day = world.day()
	last_delta_ev = world.ev_seq - 1
	game_started.emit()
	return true

func reset_to_menu() -> void:
	world = null
	mode = "menu"
	accum = 0.0
	Net.leave()
	back_to_menu.emit()
