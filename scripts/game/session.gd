extends Node

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## Session — 自动加载单例：持有世界、驱动tick、应用指令、存档读档。
## 存档为多槽位：auto=自动存档 / quick=快捷保存 / slot1..slot6=手动存档。

signal alert(text: String, kind: String)
signal colony_over
signal colony_win
signal win_reached      # 帝国抵达：进入自由沙盒（不暂停，可继续经营）
signal game_started
signal players_changed
signal chat_msg(sender: String, text: String)
signal back_to_menu

const TPS := 10.0
const SAVE_DIR := "user://saves"
const SLOT_AUTO := "auto"
const SLOT_QUICK := "quick"
const SLOTS := ["quick", "slot1", "slot2", "slot3", "slot4", "slot5", "slot6", "auto"]
const MANUAL_SLOTS := ["slot1", "slot2", "slot3", "slot4", "slot5", "slot6"]

var world = null
var mode := "menu"        # menu / host / client
var accum := 0.0
var delta_accum := 0.0
var last_ev_sent := -1
var last_delta_ev := -1
var autosaved_day := 0
var over_emitted := false  # 结算（陷落/通关）只触发一次
var win_emitted := false   # 沙盒开启横幅只触发一次
var candidates: Array = []   # 开局人物候选（字典数组）
var play_secs := 0.0       # 本局游玩时长（结算与存档元数据用）

func _ready() -> void:
	world = null

func _process(delta: float) -> void:
	if world == null:
		return
	if world.is_authority:
		play_secs += delta
		if world.speed > 0:
			accum += delta * float(world.speed) * TPS
			var steps := mini(int(accum), 60)
			if steps > 0:
				accum -= float(steps)
			for i in steps:
				world.tick()
				if world.over:
					break
			if steps > 0:
				_autosave_check()
		# P1-16：结算判定必须与暂停无关。旧实现把判定塞进 tick 循环里，
		# 于是暂停状态下点「启程回国 / 自由城邦」永远不会弹结算画面。
		if world.won and not win_emitted:
			win_emitted = true
			win_reached.emit()
		if world.over and not over_emitted:
			over_emitted = true
			if world.won:
				colony_win.emit()
			else:
				colony_over.emit()
			world.speed = 0
		if Net.active and Net.is_server:
			delta_accum += delta
			if delta_accum >= 0.25:
				delta_accum = 0.0
				var d: Dictionary = world.delta_dict(last_delta_ev)
				last_delta_ev = world.ev_seq - 1
				d["players"] = Net.players.values()
				Net.broadcast_delta(d)
				# 广播成功后清空脏集合/删除表/特效队列，避免包体随局长线性膨胀
				world.net_ack()

func _autosave_check() -> void:
	if world == null or not AppSettings.autosave_enabled:
		return
	var day: int = world.day()
	if day - autosaved_day >= AppSettings.autosave_days:
		autosaved_day = day
		save_game(SLOT_AUTO, true)

# ---------------------------------------------------------------- 开局
func gen_candidates(n: int) -> Array:
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var out: Array = []
	for i in n:
		out.append(gen.gen_data(rng, i == 0))
	return out

func start_new(seed_v: int, picked: Array, p_biome := "rainforest", p_difficulty := 1) -> void:
	var W = load("res://scripts/sim/world.gd")
	_drop_world()
	world = W.new()
	world.is_authority = true
	world.on_event = _on_world_event
	# 自定义开局：生物群系 + 难度剧本（Phase 3）
	world.biome = str(p_biome)
	world.difficulty = clampi(int(p_difficulty), 0, 2)
	world.ending_id = ""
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
	play_secs = 0.0
	_after_world_entered()
	if Net.active and Net.is_server:
		last_delta_ev = world.ev_seq - 1
		Net.broadcast_snapshot(world.to_dict())

func _on_world_event(text: String, kind: String) -> void:
	alert.emit(text, kind)

# ---------------------------------------------------------------- 客户端
func start_client_from_snapshot(snap: Dictionary) -> void:
	var W = load("res://scripts/sim/world.gd")
	# P1-16：主机读档后会重发快照，客户端必须先彻底释放旧世界并重置结算标记，
	# 否则旧世界泄漏、通关/陷落弹窗再也不会出现。
	_drop_world()
	world = W.from_dict(snap)
	world.is_authority = false
	world.on_event = _on_world_event
	mode = "client"
	last_ev_sent = world.ev_seq - 1
	last_delta_ev = world.ev_seq - 1
	over_emitted = false
	win_emitted = bool(world.won)
	game_started.emit()

func client_apply_delta(d: Dictionary) -> void:
	if world != null and not world.is_authority:
		world.apply_delta(d)
		if world.won and not win_emitted:
			win_emitted = true
			win_reached.emit()
		if world.over and not over_emitted:
			over_emitted = true
			if world.won:
				colony_win.emit()
			else:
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

func apply_command(cmd: Dictionary, from_peer := 0) -> void:
	if world == null or not world.is_authority:
		return
	# Sprint C：房主的暂停/变速权限锁定（0 = 本地/主机自己）
	var op := str(cmd.get("op", ""))
	var actor: int = 1 if from_peer == 0 else from_peer
	if op == "speed":
		var v: int = int(cmd.get("v", 1))
		if v == 0:
			if Net.active and Net.is_server and not Net.can_pause(actor):
				return
		elif Net.active and Net.is_server and not Net.can_change_speed(actor):
			return
	world.exec_op(cmd)

# ---------------------------------------------------------------- 存档
func _slot_path(slot: String) -> String:
	return "%s/colony_%s.json" % [SAVE_DIR, slot]

## 丢弃当前世界：先显式断环再释放，避免 RefCounted 循环引用把整图留在内存里
func _drop_world() -> void:
	if world != null:
		world.dispose()
		world = null

func _ensure_save_dir() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")

## 存档元数据（从当前世界提取）
func _make_meta() -> Dictionary:
	var w = world
	var stats: Dictionary = w.stats if w != null else {}
	return {
		"ver": 2,
		"day": w.day(),
		"clock": w.clock_text(),
		"colonists": w.colonists.size(),
		"research": w.research_done.size(),
		"slain": int(stats.get("raiders_slain", 0)),
		"gold": w.count_item("gold"),
		"season": str(Defs.SEASONS.get(w.season, {}).get("name", "")),
		"saved_at": Time.get_datetime_string_from_system(false, true),
		"play_secs": int(play_secs),
		"multiplayer": Net.active,
	}

## 保存到指定槽位（quiet=true 不弹提示）
func save_game(slot := SLOT_QUICK, quiet := true) -> bool:
	if world == null or not world.is_authority:
		if not quiet:
			alert.emit("只有总督（主机）可以保存游戏。", "warn")
		return false
	_ensure_save_dir()
	var f := FileAccess.open(_slot_path(slot), FileAccess.WRITE)
	if f == null:
		if not quiet:
			alert.emit("存档失败！", "danger")
		return false
	var wrap := {
		"v": 2,
		"meta": _make_meta(),
		"world": world.to_dict(),
	}
	f.store_string(JSON.stringify(wrap))
	f.close()
	if not quiet:
		alert.emit("已保存到「%s」。" % _slot_label(slot), "ok")
		var sfx = _sfx()
		if sfx != null:
			sfx.play("ok")
	return true

## 快捷保存（ESC 菜单）
func quick_save() -> bool:
	return save_game(SLOT_QUICK, false)

func has_save(slot := SLOT_QUICK) -> bool:
	return FileAccess.file_exists(_slot_path(slot))

## 列出全部槽位（含空槽），meta 为存档元数据（空槽为空字典）
func list_saves() -> Array:
	var out: Array = []
	for slot in SLOTS:
		out.append({"slot": slot, "meta": read_meta(slot)})
	return out

## 读取某槽位元数据；旧档/损坏档返回尽可能的信息
func read_meta(slot: String) -> Dictionary:
	if not has_save(slot):
		return {}
	var f := FileAccess.open(_slot_path(slot), FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY or parsed.is_empty():
		return {}
	if parsed.has("meta") and typeof(parsed.meta) == TYPE_DICTIONARY:
		return parsed.meta
	# v1 旧档：裸世界字典，尽力补一点信息
	var m := {"saved_at": "", "legacy": true}
	if typeof(parsed) == TYPE_DICTIONARY and parsed.has("seed_v"):
		m["legacy"] = true
	return m

func delete_save(slot: String) -> bool:
	if not has_save(slot):
		return false
	# SAVE_DIR 已是 user://saves：这里只传文件名，不能带 "saves/" 前缀
	var d := DirAccess.open(SAVE_DIR)
	if d == null:
		return false
	var err := d.remove(_slot_path(slot).get_file())
	return err == OK

## 最近有存档的槽位（主菜单「继续」用；无存档返回 ""）
func latest_slot() -> String:
	var best := ""
	var best_t := -1.0
	for slot in SLOTS:
		if not has_save(slot):
			continue
		var t := _mtime(slot)
		if t > best_t:
			best_t = t
			best = slot
	return best

func _mtime(slot: String) -> float:
	var path := _slot_path(slot)
	if not FileAccess.file_exists(path):
		return -1.0
	return float(FileAccess.get_modified_time(path))

func load_game(slot := SLOT_QUICK) -> bool:
	if not has_save(slot):
		return false
	var f := FileAccess.open(_slot_path(slot), FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed == null or typeof(parsed) != TYPE_DICTIONARY:
		alert.emit("存档损坏，无法读取。", "danger")
		return false
	var world_d: Dictionary = parsed
	if parsed.has("world") and typeof(parsed.world) == TYPE_DICTIONARY:
		world_d = parsed.world
	var W = load("res://scripts/sim/world.gd")
	_drop_world()
	world = W.from_dict(world_d)
	world.is_authority = true
	world.on_event = _on_world_event
	mode = "host" if Net.active and Net.is_server else "single"
	_after_world_entered()
	play_secs = 0.0
	var meta: Dictionary = parsed.get("meta", {}) if typeof(parsed) == TYPE_DICTIONARY else {}
	if meta.has("play_secs"):
		play_secs = float(meta.play_secs)
	# 联机读档：主机必须把新世界重新广播给已在房间里的客户端
	if Net.active and Net.is_server:
		last_delta_ev = world.ev_seq - 1
		Net.broadcast_snapshot(world.to_dict())
	return true

## 世界就绪后的公共初始化（新开局/读档共用）
func _after_world_entered() -> void:
	autosaved_day = world.day()
	over_emitted = false
	win_emitted = bool(world.won)  # 读档时若已通关，不再弹横幅
	game_started.emit()

func _slot_label(slot: String) -> String:
	match slot:
		SLOT_AUTO:
			return "自动存档"
		SLOT_QUICK:
			return "快捷保存"
		_:
			return "存档 " + slot.substr(4)

func _sfx():
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Sfx")
	return null

func reset_to_menu() -> void:
	_drop_world()
	mode = "menu"
	accum = 0.0
	over_emitted = false
	win_emitted = false
	Net.leave()
	back_to_menu.emit()
