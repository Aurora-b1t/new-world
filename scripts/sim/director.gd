extends RefCounted
## 事件导演：袭击节奏与小事件（幸存者/补给/美洲豹）。

const RAIDER_NAMES := ["库鲁阿", "塔波卡", "亚雅奇", "莫罗科", "纳伊拉", "特奥亚", "库瓦坎", "奇马尔",
	"奥梅托奇", "赞特尔", "伊策利", "亚瓦特尔"]

static func tick(w) -> void:
	var d: Dictionary = w.director
	if d.is_empty():
		d["raid_at"] = int(w.DAY_TICKS * 1.6)
		d["event_at"] = int(w.DAY_TICKS * 1.0)
		d["last_raid"] = 0
	if w.t >= int(d.raid_at):
		spawn_raid(w)
		var day_f: float = float(w.day())
		var gap := clampf(2.8 - day_f * 0.14, 1.3, 2.8)
		d.raid_at = w.t + int(w.DAY_TICKS * gap + w.rng.randf_range(-0.3, 0.4) * w.DAY_TICKS)
	# 天气
	if w.weather == "rain" and w.t >= w.weather_until:
		w.weather = "clear"
		w.push_event("雨停了。", "info", false)
	elif w.weather == "clear" and w.rng.randf() < 0.004:
		w.weather = "rain"
		w.weather_until = w.t + int(w.DAY_TICKS * w.rng.randf_range(0.4, 1.0))
		w.push_event("下起了雨。作物生长加速，但人心有些沉闷。", "info")
	if w.t >= int(d.event_at):
		minor_event(w)
		d.event_at = w.t + int(w.DAY_TICKS * w.rng.randf_range(1.4, 2.6))
	var alive: int = w.count_faction(1)
	if int(d.last_raid) > 0 and alive == 0:
		w.push_event("袭击被击退了！", "info")
		w.apply_mood_all("击退了袭击", 8.0, 1.0)
	d.last_raid = alive

static func _random_edge(w) -> Vector2i:
	var probe := Vector2i(w.rng.randi_range(4, w.size.x - 5), w.rng.randi_range(4, w.size.y - 5))
	var c: Vector2i = w.nearest_edge_cell(probe)
	if c == Vector2i(-1, -1):
		c = w.find_nearby_passable(Vector2i(2, 2), 8)
	return c

static func _dir_text(w, c: Vector2i) -> String:
	var dx: int = c.x - w.home.x
	var dy: int = c.y - w.home.y
	var xs := "东" if dx > 0 else "西"
	var ys := "南" if dy > 0 else "北"
	if absi(dx) > absi(dy) * 2:
		return xs
	if absi(dy) > absi(dx) * 2:
		return ys
	return ys + xs

static func spawn_raid(w) -> void:
	var day: int = w.day()
	var n: int = clampi(1 + int(day * 0.55) + w.wealth() / 280, 1, 8)
	var base: Vector2i = _random_edge(w)
	if base == Vector2i(-1, -1):
		return
	for i in n:
		var c: Vector2i = w.find_nearby_passable(base + Vector2i(w.rng.randi_range(-2, 2), w.rng.randi_range(-2, 2)), 3)
		if c == Vector2i(-1, -1):
			continue
		var p = load("res://scripts/sim/pawn_gen.gd").gen_raider(w.rng, w, c, i)
		w.entities[p.id] = p
	w.push_event("第%d天 %s — %d名部落袭击者从%s方袭来！" % [w.day(), w.clock_text(), n, _dir_text(w, base)], "danger")
	w.apply_mood_all("袭击的恐惧", -8.0, 0.5)

static func minor_event(w) -> void:
	var r: float = w.rng.randf()
	if r < 0.38 and w.colonists.size() < 9:
		_survivor(w)
	elif r < 0.58:
		_supply(w)
	elif r < 0.72:
		_trader(w)
	elif r < 0.86:
		_imperial_scout(w)
	else:
		_jaguar(w)

static func _trader(w) -> void:
	var gen = load("res://scripts/sim/pawn_gen.gd")
	for e in w.entities.values():
		if e.etype == "pawn" and int(e.faction) == 2:
			return
	var c: Vector2i = w.find_nearby_passable(Vector2i(w.home.x + 6, w.home.y), 5)
	if c == Vector2i(-1, -1):
		return
	var p = gen.gen_trader(w.rng, w, c)
	p.set_meta("leave_at", w.t + w.DAY_TICKS)
	p.order_cell = w.find_nearby_passable(w.home + Vector2i(3, 0), 3)
	if p.order_cell == Vector2i(-1, -1):
		p.order_cell = w.home
	w.entities[p.id] = p
	w.push_event("一位部落商人带着货物来到了营地（右键他可进行交易，停留一天）。", "info")

static func _imperial_scout(w) -> void:
	w.push_event("远处的山脊上掠过一面鹰旗——那是内陆帝国的斥候。传说中的黄金之城，或许真的存在……", "info")
	var c2: Vector2i = w.find_nearby_passable(Vector2i(w.home.x - 7, w.home.y + 4), 5)
	if c2 != Vector2i(-1, -1):
		w.add_item("gold", 3, c2)

static func _survivor(w) -> void:
	var base: Vector2i = _random_edge(w)
	if base == Vector2i(-1, -1):
		return
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var data: Dictionary = gen.gen_data(w.rng)
	var p = gen.from_data(data, 0, w, base)
	w.entities[p.id] = p
	w.colonists.append(p.id)
	w.push_event("幸存者「%s」从密林中走出，加入了殖民地！" % p.display_name(), "info")

static func _supply(w) -> void:
	var ang: float = w.rng.randf() * TAU
	var dist: float = w.rng.randf_range(5.0, 9.0)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(int(cos(ang) * dist), int(sin(ang) * dist)), 4)
	if c == Vector2i(-1, -1):
		return
	w.add_item("meal", 4, c)
	w.add_item("wood", 10, c)
	w.add_item("berries", 8, c)
	if w.rng.randf() < 0.25:
		w.add_item("arquebus", 1, c)
	w.push_event("在营地附近发现了前人遗落的补给。", "info")

static func _jaguar(w) -> void:
	var base: Vector2i = _random_edge(w)
	if base == Vector2i(-1, -1):
		return
	var c: Vector2i = w.find_nearby_passable(base, 4)
	if c == Vector2i(-1, -1):
		return
	w.spawn_animal("jaguar", c)
	w.push_event("一头美洲豹在营地附近出没！", "danger")
