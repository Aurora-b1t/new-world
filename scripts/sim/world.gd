extends RefCounted
## 世界核心：权威模拟（主机/单机）与客户端副本共用。
## tick() 只在权威端调用；客户端通过 apply_delta() 更新。

const PF := preload("res://scripts/sim/pathfinding.gd")
const PawnC := preload("res://scripts/sim/pawn.gd")
const AnimalC := preload("res://scripts/sim/animal.gd")
const ItemC := preload("res://scripts/sim/item_entity.gd")
const BldC := preload("res://scripts/sim/building.gd")
const PawnAI := preload("res://scripts/sim/pawn_ai.gd")
const AnimalAI := preload("res://scripts/sim/animal_ai.gd")
const Board := preload("res://scripts/sim/job_board.gd")
const Director := preload("res://scripts/sim/director.gd")
const PawnGen := preload("res://scripts/sim/pawn_gen.gd")

const DAY_TICKS := 2400  # 240秒 @ 10tps = 1游戏日

var size := Vector2i(96, 96)
var terrain := PackedInt32Array()
var seed_v := 0
var rng := RandomNumberGenerator.new()
var t := 0
var speed := 1
var is_authority := true
var over := false

var entities := {}          # id -> entity
var next_id := 1
var bld_cell := {}          # Vector2i -> building id
var block_cell := {}        # Vector2i -> 阻挡实体id（树/巨石）
var item_index := {}        # Vector2i -> {item_id: entity}（地面物品索引）
var path_fail := {}         # 寻路失败缓存: "x1,y1|x2,y2" -> 失效tick
var removed_ids: Array = [] # 供增量同步

var stock_zones := {}       # Vector2i -> true
var farm_zones := {}        # Vector2i -> {"crop","g","sown"}
var chop_des := {}          # Vector2i -> true
var mine_des := {}          # Vector2i -> true
var hunt_des := {}          # animal_id -> true
var decon_des := {}         # building_id -> true

var colonists: Array = []   # 殖民者 pawn id
var governor = null
var home := Vector2i(48, 48)

var events_log: Array = []
var ev_seq := 0
var weather := "clear"     # clear / rain
var weather_until := 0
var on_event := Callable()  # Session 注入：func(text, kind)
var director := {}
var board = null
var fx: Array = []          # 战斗特效（广播前清空）

# ---------------------------------------------------------------- 初始化
func _init() -> void:
	board = Board.new()
	board.w = self

func generate(p_seed: int) -> void:
	seed_v = p_seed
	rng.seed = p_seed
	terrain.resize(size.x * size.y)
	var moist := _noise_field(p_seed + 11, 9)
	var dense := _noise_field(p_seed + 77, 5)
	for y in size.y:
		for x in size.x:
			var i := y * size.x + x
			var m: float = moist[y][x]
			var dn: float = dense[y][x]
			if m > 0.62 and dn > 0.45:
				terrain[i] = Defs.T_JUNGLE
			elif m < 0.3:
				terrain[i] = Defs.T_DIRT
			else:
				terrain[i] = Defs.T_GRASS
	home = Vector2i(size.x / 2, size.y / 2)
	# 池塘（避开中心）
	for pi in 3:
		var pc := Vector2i(rng.randi_range(8, size.x - 8), rng.randi_range(8, size.y - 8))
		if Vector2(pc).distance_to(Vector2(home)) < 16:
			continue
		_blob(pc, rng.randi_range(4, 7), Defs.T_WATER)
	# 岩壁山脊
	for ri in 2:
		var rc := Vector2i(rng.randi_range(6, size.x - 6), rng.randi_range(6, size.y - 6))
		if Vector2(rc).distance_to(Vector2(home)) < 18:
			continue
		var dir := Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
		if dir == Vector2i.ZERO:
			dir = Vector2i(1, 0)
		var steps := rng.randi_range(10, 18)
		var c := rc
		for si in steps:
			_blob(c, rng.randi_range(1, 2), Defs.T_ROCK)
			c += dir + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
			c = Vector2i(clampi(c.x, 2, size.x - 3), clampi(c.y, 2, size.y - 3))
	# 家园空地：清出泥土与草地
	for y in range(home.y - 8, home.y + 9):
		for x in range(home.x - 8, home.x + 8):
			var d := Vector2(x, y).distance_to(Vector2(home))
			if d < 8.5:
				var i2 := y * size.x + x
				if terrain[i2] == Defs.T_WATER:
					continue
				terrain[i2] = Defs.T_DIRT if d < 5.0 else Defs.T_GRASS
	# 植被
	for y in size.y:
		for x in size.x:
			var c2 := Vector2i(x, y)
			var i3 := y * size.x + x
			var ter := terrain[i3]
			if ter != Defs.T_GRASS and ter != Defs.T_JUNGLE:
				continue
			var dist_home := Vector2(c2).distance_to(Vector2(home))
			var m2: float = moist[y][x]
			if ter == Defs.T_JUNGLE and m2 > 0.66 and rng.randf() < 0.42:
				_spawn_flora("_tree", c2)
			elif ter == Defs.T_GRASS and m2 > 0.52 and rng.randf() < 0.14 and dist_home > 6.0:
				_spawn_flora("_tree", c2)
			elif rng.randf() < 0.02 and dist_home > 5.0:
				_spawn_flora("_berry_bush", c2)
			elif rng.randf() < 0.012 and dist_home > 4.0:
				_spawn_flora("_herb_bush", c2)
			elif rng.randf() < 0.014 and dist_home > 7.0:
				_spawn_flora("_boulder", c2)
			elif rng.randf() < 0.0025 and dist_home > 7.0:
				_spawn_flora("_boulder_gold", c2)
	# 野生动物
	var counts := {"deer": 5, "boar": 3, "jaguar": 1}
	for sp in counts:
		for n in counts[sp]:
			var c3 := _rand_passable_far(14)
			if c3 != Vector2i(-1, -1):
				spawn_animal(sp, c3)
	# 初始营地
	spawn_building("campfire", home, true)
	for off in [Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3), Vector2i(-3, 0), Vector2i(-3, 1)]:
		var sc: Vector2i = home + off
		if in_bounds(sc) and terrain[idx(sc)] != Defs.T_WATER:
			stock_zones[sc] = true
	for item in Defs.START_ITEMS:
		add_item(item, int(Defs.START_ITEMS[item]), home + Vector2i(2, 1))
	push_event("远征队终于走出密林，在林间空地扎营。", "info")

func _noise_field(p_seed: int, grid_n: int) -> Array:
	var gr: Array = []
	for gy in grid_n + 1:
		var row: Array = []
		for gx in grid_n + 1:
			row.append(rng.randf())
		gr.append(row)
	var out: Array = []
	var sx := float(size.x) / float(grid_n)
	var sy := float(size.y) / float(grid_n)
	for y in size.y:
		var row2: Array = []
		var fy := float(y) / sy
		var y0 := int(fy)
		var ty := fy - float(y0)
		for x in size.x:
			var fx := float(x) / sx
			var x0 := int(fx)
			var tx := fx - float(x0)
			var v00: float = gr[y0][x0]
			var v10: float = gr[y0][x0 + 1]
			var v01: float = gr[y0 + 1][x0]
			var v11: float = gr[y0 + 1][x0 + 1]
			var v: float = lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), ty)
			row2.append(v)
		out.append(row2)
	return out

func _blob(center: Vector2i, r: int, tile: int) -> void:
	for y in range(center.y - r, center.y + r + 1):
		for x in range(center.x - r, center.x + r + 1):
			var c := Vector2i(x, y)
			if not in_bounds(c):
				continue
			if Vector2(c).distance_to(Vector2(center)) <= r * (0.7 + rng.randf() * 0.5):
				terrain[idx(c)] = tile

func idx(c: Vector2i) -> int:
	return c.y * size.x + c.x

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y

func clamp_cell(c: Vector2i) -> Vector2i:
	return Vector2i(clampi(c.x, 0, size.x - 1), clampi(c.y, 0, size.y - 1))

func _rand_passable_far(min_dist: int) -> Vector2i:
	for attempt in 60:
		var c := Vector2i(rng.randi_range(2, size.x - 3), rng.randi_range(2, size.y - 3))
		if Vector2(c).distance_to(Vector2(home)) < min_dist:
			continue
		if terrain_passable(c):
			return c
	return Vector2i(-1, -1)

# ---------------------------------------------------------------- 通行性
func terrain_passable(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	return Defs.TERRAIN_PASSABLE[terrain[idx(c)]]

func bld_at(c: Vector2i):
	if bld_cell.has(c):
		return entities.get(bld_cell[c])
	return null

func pawn_can_enter(c: Vector2i, p) -> bool:
	if not terrain_passable(c):
		return false
	if block_cell.has(c):
		return false
	var b = bld_at(c)
	if b != null:
		var def: Dictionary = Defs.BUILDINGS[b.def_id]
		if bool(def.get("passable", false)):
			return true
		if bool(def.get("door", false)):
			return p != null and p.faction == 0
		return false
	return true

func animal_can_enter(c: Vector2i) -> bool:
	if not terrain_passable(c):
		return false
	if block_cell.has(c) or bld_cell.has(c):
		return false
	return true

func sight_blocked(c: Vector2i) -> bool:
	if not in_bounds(c):
		return true
	if Defs.TERRAIN_SIGHT[terrain[idx(c)]] == false:
		return true
	var b = bld_at(c)
	if b != null and bool(Defs.BUILDINGS[b.def_id].get("sight", false)):
		return true
	return false

func is_adjacent(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) <= 1 and absi(a.y - b.y) <= 1

func nearest_adjacent(target: Vector2i, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for d in PF.DIRS:
		var n: Vector2i = target + d
		if not in_bounds(n):
			continue
		var tmp_pawn = null
		if terrain_passable(n) and not block_cell.has(n) and _non_bld_blocked(n):
			var dd: int = absi(n.x - from.x) + absi(n.y - from.y)
			if dd < bd:
				bd = dd
				best = n
	return best

func _non_bld_blocked(c: Vector2i) -> bool:
	var b = bld_at(c)
	if b == null:
		return true
	return bool(Defs.BUILDINGS[b.def_id].get("passable", false))

func find_nearby_passable(center: Vector2i, radius: int) -> Vector2i:
	if terrain_passable(center):
		return center
	for r in range(1, radius + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var c := clamp_cell(center + Vector2i(dx, dy))
				if terrain_passable(c):
					return c
	return Vector2i(-1, -1)

func nearest_edge_cell(from: Vector2i) -> Vector2i:
	var cands := [
		Vector2i(from.x, 1), Vector2i(from.x, size.y - 2),
		Vector2i(1, from.y), Vector2i(size.x - 2, from.y),
	]
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for c in cands:
		c = find_nearby_passable(clamp_cell(c), 6)
		if c == Vector2i(-1, -1):
			continue
		var dd: int = absi(c.x - from.x) + absi(c.y - from.y)
		if dd < bd:
			bd = dd
			best = c
	return best

func approach_cell_towards(from: Vector2i, to: Vector2i, standoff: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for dy in range(-standoff, standoff + 1):
		for dx in range(-standoff, standoff + 1):
			if maxi(absi(dx), absi(dy)) != standoff:
				continue
			var c: Vector2i = to + Vector2i(dx, dy)
			if not in_bounds(c):
				continue
			var tmp = null
			if not (terrain_passable(c) and not block_cell.has(c)):
				continue
			var b = bld_at(c)
			if b != null and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
				continue
			var dd: int = absi(c.x - from.x) + absi(c.y - from.y)
			if dd < bd:
				bd = dd
				best = c
	return best

func los_clear_v(a: Vector2, b: Vector2) -> bool:
	# DDA 逐格视线检查
	var from := Vector2i(a)
	var to := Vector2i(b)
	if from == to:
		return true
	var steps: int = int(absi(to.x - from.x) + absi(to.y - from.y)) * 2 + 2
	var step_vec := (b - a) / float(steps)
	var p := a
	for i in steps:
		p += step_vec
		var c := Vector2i(p)
		if c == to:
			return true
		if sight_blocked(c):
			return false
	return true

## 沿 from->to 直线找第一个可破坏的敌建筑（袭击者撞墙用）
func find_blocker_near(from: Vector2i, to: Vector2i):
	var steps: int = absi(to.x - from.x) + absi(to.y - from.y)
	if steps == 0:
		return null
	var dv := Vector2(to - from) / float(steps)
	var p := Vector2(from) + Vector2(0.5, 0.5)
	for i in steps:
		p += dv
		var c := Vector2i(p)
		var b = bld_at(c)
		if b != null and b.state == "ok":
			return b
	return null

# ---------------------------------------------------------------- 寻路
func _fail_key(a: Vector2i, b: Vector2i) -> String:
	return "%d,%d|%d,%d" % [a.x, a.y, b.x, b.y]

func find_path(from: Vector2i, to: Vector2i, p) -> Array:
	var key := _fail_key(from, to)
	if path_fail.has(key) and int(path_fail[key]) > t:
		return []
	var fn := func(c: Vector2i) -> bool: return pawn_can_enter(c, p)
	var path: Array = PF.find_path(self, from, to, fn)
	if path.is_empty():
		path_fail[key] = t + 40
	return path

func find_path_animal(from: Vector2i, to: Vector2i) -> Array:
	var key := _fail_key(from, to)
	if path_fail.has(key) and int(path_fail[key]) > t:
		return []
	var fn := func(c: Vector2i) -> bool: return animal_can_enter(c)
	var path: Array = PF.find_path(self, from, to, fn, 2500)
	if path.is_empty():
		path_fail[key] = t + 40
	return path

# ---------------------------------------------------------------- 实体管理
func new_id() -> int:
	var i := next_id
	next_id += 1
	return i

func _spawn_flora(kind: String, c: Vector2i) -> void:
	if not in_bounds(c) or bld_cell.has(c) or block_cell.has(c):
		return
	if not terrain_passable(c):
		return
	var e = ItemC.new()
	e.setup_item(new_id(), kind, 1, c)
	e.variant = rng.randi_range(0, 1)
	e.has_berries = kind == "_berry_bush" or kind == "_herb_bush"
	entities[e.id] = e
	if kind == "_tree" or kind == "_boulder" or kind == "_boulder_gold":
		block_cell[c] = e.id

func spawn_item(item_id: String, count: int, c: Vector2i):
	var e = ItemC.new()
	e.setup_item(new_id(), item_id, count, clamp_cell(c))
	entities[e.id] = e
	if not item_index.has(e.cell):
		item_index[e.cell] = {}
	item_index[e.cell][item_id] = e
	return e

func add_item(item_id: String, count: int, c: Vector2i) -> void:
	# 地图外安全落点
	c = clamp_cell(c)
	if not terrain_passable(c):
		c = find_nearby_passable(c, 4)
		if c == Vector2i(-1, -1):
			return
	# 同格同类合并（每格每种物品只保留一堆）
	if item_index.has(c) and item_index[c].has(item_id):
		var e = item_index[c][item_id]
		if is_instance_valid(e) and entities.has(e.id):
			e.count = int(e.count) + count
			return
		item_index[c].erase(item_id)
	if not Defs.ITEMS[item_id].get("weapon", false):
		# 相邻格同类合并（减少散落）
		for d in PF.DIRS:
			var nc: Vector2i = c + d
			if item_index.has(nc) and item_index[nc].has(item_id):
				var e2 = item_index[nc][item_id]
				if is_instance_valid(e2) and entities.has(e2.id):
					e2.count = int(e2.count) + count
					return
				item_index[nc].erase(item_id)
	spawn_item(item_id, count, c)

func take_from_item(e, n: int) -> void:
	e.count = int(e.count) - n
	if int(e.count) <= 0:
		remove_entity(e)

func remove_entity(e) -> void:
	if entities.has(e.id):
		entities.erase(e.id)
	removed_ids.append(e.id)
	if bld_cell.get(e.cell, 0) == e.id:
		bld_cell.erase(e.cell)
	if block_cell.get(e.cell, 0) == e.id:
		block_cell.erase(e.cell)
	if e.etype == "item" and item_index.has(e.cell) and item_index[e.cell].get(e.item_id) == e:
		item_index[e.cell].erase(e.item_id)
		if item_index[e.cell].is_empty():
			item_index.erase(e.cell)
	hunt_des.erase(e.id)
	decon_des.erase(e.id)
	board.release_for(e.id)

func spawn_animal(species: String, c: Vector2i):
	var a = AnimalC.new()
	a.setup_animal(new_id(), species, c)
	entities[a.id] = a
	return a

func spawn_building(def_id: String, c: Vector2i, instant: bool):
	if not in_bounds(c) or not terrain_passable(c):
		return null
	var e = BldC.new()
	e.setup_bld(new_id(), def_id, c)
	if instant:
		e.state = "ok"
		e.hp = float(Defs.BUILDINGS[def_id].hp)
	entities[e.id] = e
	bld_cell[c] = e.id
	# 建筑占掉农田/储物区
	farm_zones.erase(c)
	stock_zones.erase(c)
	return e

func spawn_colonist(pdata: Dictionary, c: Vector2i):
	var p = PawnGen.from_data(pdata, 0, self, c)
	entities[p.id] = p
	colonists.append(p.id)
	if p.governor:
		governor = p
	return p

# ---------------------------------------------------------------- 查询
func all_of_etype(et: String) -> Array:
	var out: Array = []
	for e in entities.values():
		if e.etype == et:
			out.append(e)
	return out

func nearest_hostile(pos: Vector2, range_f: float):
	var best = null
	var bd := range_f
	for e in entities.values():
		if e.etype == "pawn" and e.faction == 1 and not e.dead and not e.leaving:
			var d: float = e.pos.distance_to(pos)
			if d < bd:
				bd = d
				best = e
		elif e.etype == "animal" and e.temper == "predator" and e.hp > 0:
			var d2: float = e.pos.distance_to(pos)
			if d2 < bd:
				bd = d2
				best = e
	return best

func nearest_standing_colonist(pos: Vector2):
	var best = null
	var bd := 1e18
	for pid in colonists:
		var p = entities.get(pid)
		if p == null or p.dead or p.downed:
			continue
		var d: float = p.pos.distance_to(pos)
		if d < bd:
			bd = d
			best = p
	return best

func count_faction(f: int) -> int:
	var n := 0
	for e in entities.values():
		if e.etype == "pawn" and e.faction == f and not e.dead:
			n += 1
	return n

func find_free_bed(from_cell: Vector2i):
	var best = null
	var bd := 1 << 30
	for e in entities.values():
		if e.etype == "bld" and e.state == "ok" \
				and bool(Defs.BUILDINGS[e.def_id].get("bed", false)) and e.bed_user == 0:
			var dd: int = absi(e.cell.x - from_cell.x) + absi(e.cell.y - from_cell.y)
			if dd < bd:
				bd = dd
				best = e
	return best

func find_weapon(pos: Vector2) -> int:
	var best_id := 0
	var bd := 1e18
	for cell_map in item_index.values():
		for e in cell_map.values():
			if not Defs.WEAPONS.has(e.item_id):
				continue
			var d: float = e.pos.distance_to(pos)
			if d < bd:
				bd = d
				best_id = e.id
	return best_id

func find_food(pos: Vector2) -> int:
	var best_id := 0
	var bd := 1e18
	for cell_map in item_index.values():
		for e in cell_map.values():
			var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
			var cat: String = def.get("cat", "")
			var pri := 0 if cat == "meal" else (1 if cat == "food" else 99)
			if pri == 99 or int(e.count) <= int(e.reserved):
				continue
			var d: float = e.pos.distance_to(pos) + pri * 30.0
			if d < bd:
				bd = d
				best_id = e.id
	return best_id

func find_raw_food(pos: Vector2) -> int:
	var best_id := 0
	var bd := 1e18
	for cell_map in item_index.values():
		for e in cell_map.values():
			var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
			if def.get("cat", "") != "food" or int(e.count) <= int(e.reserved):
				continue
			var d: float = e.pos.distance_to(pos)
			if d < bd:
				bd = d
				best_id = e.id
	return best_id

func find_corpse(pos: Vector2) -> int:
	var best_id := 0
	var bd := 1e18
	for cell_map in item_index.values():
		for e in cell_map.values():
			var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
			if def.get("cat", "") != "corpse" or bool(def.get("human", false)):
				continue
			var d: float = e.pos.distance_to(pos)
			if d < bd:
				bd = d
				best_id = e.id
	return best_id

func find_item_source(item_id: String, pos: Vector2, _max_n: int) -> int:
	var best_id := 0
	var bd := 1e18
	for cell_map in item_index.values():
		if not cell_map.has(item_id):
			continue
		var e = cell_map[item_id]
		if int(e.count) <= int(e.reserved):
			continue
		var d: float = e.pos.distance_to(pos)
		if d < bd:
			bd = d
			best_id = e.id
	return best_id

func find_stock_dest(item_id: String, n: int, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for c in stock_zones:
		var ok := false
		if item_index.has(c) and item_index[c].has(item_id):
			var e = item_index[c][item_id]
			if is_instance_valid(e) and entities.has(e.id):
				ok = true
		elif not item_index.has(c) or item_index[c].is_empty():
			ok = true
		if ok:
			var dd: int = absi(c.x - from.x) + absi(c.y - from.y)
			if dd < bd:
				bd = dd
				best = c
	return best

func meals_count() -> int:
	var n := 0
	for cell_map in item_index.values():
		if cell_map.has("meal"):
			n += int(cell_map["meal"].count)
	for e in entities.values():
		if e.etype == "bld":
			n += int(e.inv.get("meal", 0))
	return n

func wealth() -> int:
	var v: int = colonists.size() * 15
	for e in entities.values():
		if e.etype == "bld" and e.state == "ok":
			for k in Defs.BUILDINGS[e.def_id].cost:
				v += int(Defs.BUILDINGS[e.def_id].cost[k]) * 2
		elif e.etype == "item":
			if e.item_id == "gold":
				v += int(e.count) * 5
			elif e.item_id == "meal":
				v += int(e.count) * 2
	return v

func apply_mood_buff(p, txt: String, val: float, days: float) -> void:
	if p == null or p.etype != "pawn" or p.faction != 0:
		return
	p.mood_buffs.append({"txt": txt, "val": val, "until": t + int(DAY_TICKS * days)})
	if p.mood_buffs.size() > 12:
		p.mood_buffs.pop_front()

func apply_mood_all(txt: String, val: float, days: float) -> void:
	for pid in colonists:
		var p = entities.get(pid)
		if p != null:
			apply_mood_buff(p, txt, val, days)

func weapon_pref_index(item_id: String) -> int:
	var i: int = Defs.WEAPON_PREF.find(item_id)
	return i if i >= 0 else 99

func best_weapon_pref_index(pos: Vector2) -> int:
	var best := 99
	for cell_map in item_index.values():
		for e in cell_map.values():
			if not Defs.WEAPONS.has(e.item_id):
				continue
			if e.pos.distance_to(pos) > 60.0:
				continue
			best = mini(best, weapon_pref_index(str(e.item_id)))
	return best

func count_item(item_id: String) -> int:
	var n := 0
	for cell_map in item_index.values():
		if cell_map.has(item_id):
			n += int(cell_map[item_id].count)
	for e in entities.values():
		if e.etype == "bld":
			n += int(e.inv.get(item_id, 0))
	return n

func remove_items(item_id: String, n: int) -> bool:
	if count_item(item_id) < n:
		return false
	# 先从地面拿
	for cell_map in item_index.values():
		if n <= 0:
			break
		if cell_map.has(item_id):
			var e = cell_map[item_id]
			var take: int = mini(int(e.count), n)
			take_from_item(e, take)
			n -= take
	# 再从灶台库存拿
	if n > 0:
		for e in entities.values():
			if e.etype == "bld" and int(e.inv.get(item_id, 0)) > 0:
				var take2: int = mini(int(e.inv[item_id]), n)
				e.inv[item_id] = int(e.inv[item_id]) - take2
				n -= take2
	return true

func finish_tend(doctor, target, had_herb: bool) -> void:
	var heal: float = 28.0 if had_herb else 13.0
	target.hp = minf(target.max_hp, float(target.hp) + heal)
	target.tended_until = t + int(DAY_TICKS * 0.4)
	apply_mood_buff(target, "得到救治", 6.0, 0.4)
	apply_mood_buff(doctor, "救死扶伤", 4.0, 0.3)
	push_event("%s 医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)

func despawn_wanderer(p) -> void:
	if p.dead:
		return
	p.dead = true
	remove_entity(p)

func day() -> int:
	return t / DAY_TICKS + 1

func day_frac() -> float:
	return float(t % DAY_TICKS) / float(DAY_TICKS)

func clock_text() -> String:
	var hour := int(day_frac() * 24.0)
	var minute := int(fmod(day_frac() * 24.0, 1.0) * 60.0)
	return "%02d:%02d" % [hour, minute]

# ---------------------------------------------------------------- 伤害与死亡
func push_fx(fx_d: Dictionary) -> void:
	fx.append(fx_d)

func push_event(txt: String, kind: String = "info", important := true) -> void:
	var ev := {"seq": ev_seq, "t": t, "txt": txt, "kind": kind}
	ev_seq += 1
	events_log.append(ev)
	if events_log.size() > 200:
		events_log.pop_front()
	if on_event.is_valid():
		on_event.call(txt, kind)

func apply_damage(target, dmg: float, attacker) -> void:
	target.hp = float(target.hp) - dmg
	push_fx({"k": "hit", "a": target.pos})
	if target.etype == "pawn":
		if target.sleeping:
			target.sleeping = false
			if target.bed_id != 0 and entities.has(target.bed_id):
				entities[target.bed_id].set("bed_user", 0)
			target.bed_id = 0
		if target.hp <= 0.0:
			on_pawn_death(target, attacker)
		elif target.faction == 0 and target.hp <= 30.0 and not target.downed:
			target.downed = true
			if not target.job.is_empty():
				release_job(target)
				target.job = {}
	elif target.etype == "animal":
		target.flee_from = attacker.cell if attacker != null and "cell" in attacker else target.cell
		if target.temper == "retaliate" and attacker != null and attacker.etype == "pawn":
			target.target_id = attacker.id
		if target.hp <= 0.0:
			spawn_item("corpse_animal", 1, target.cell)
			hunt_des.erase(target.id)
			remove_entity(target)
	elif target.etype == "bld":
		if target.hp <= 0.0:
			push_event("%s 被摧毁了！" % Defs.BUILDINGS[target.def_id].name, "danger")
			remove_entity(target)

func on_pawn_death(p, _attacker = null) -> void:
	if p.dead:
		return
	p.dead = true
	if p.bed_id != 0 and entities.has(p.bed_id):
		entities[p.bed_id].set("bed_user", 0)
	if p.weapon != "":
		add_item(p.weapon, 1, p.cell)
	if not p.carried.is_empty():
		add_item(p.carried[0], int(p.carried[1]), p.cell)
	if not p.job.is_empty():
		board.release_for(p.job.get("target", 0))
	spawn_item("corpse_human", 1, p.cell)
	remove_entity(p)
	if p.faction == 0:
		colonists.erase(p.id)
		push_event("%s 陨落了。" % p.display_name(), "danger")
		if governor == p:
			governor = null
		if colonists.is_empty():
			over = true
			push_event("殖民地陷落了……", "danger")
	else:
		push_event("一名袭击者被击毙。", "info", false)

func despawn_raider(p) -> void:
	if p.dead:
		return
	p.dead = true
	remove_entity(p)

# ---------------------------------------------------------------- 任务接口（pawn_ai 调用）
func finish_construct(b) -> void:
	b.state = "ok"
	b.hp = float(Defs.BUILDINGS[b.def_id].hp)
	if pawns_in_cell(b.cell).size() > 0 and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
		var nb: Vector2i = find_nearby_passable(b.cell, 2)
		if nb != Vector2i(-1, -1):
			for p in pawns_in_cell(b.cell):
				p.cell = nb
				p.pos = Vector2(nb) + Vector2(0.5, 0.5)
				p.path.clear()
	push_event("%s 建造完成。" % Defs.BUILDINGS[b.def_id].name, "info", false)

func finish_chop(tr) -> void:
	add_item("wood", rng.randi_range(8, 13), tr.cell)
	chop_des.erase(tr.cell)
	remove_entity(tr)

func finish_mine(b_ent) -> void:
	if b_ent.item_id == "_boulder_gold":
		add_item("gold", 8, b_ent.cell)
	else:
		add_item("stone", 12, b_ent.cell)
	mine_des.erase(b_ent.cell)
	remove_entity(b_ent)

func finish_cook(stove) -> void:
	# 5份任意生食 -> 2份炖菜
	var need := 5
	for k in ["berries", "corn", "cassava", "raw_meat"]:
		while need > 0 and int(stove.inv.get(k, 0)) > 0:
			var use: int = mini(need, int(stove.inv[k]))
			stove.inv[k] = int(stove.inv[k]) - use
			need -= use
		if int(stove.inv.get(k, 0)) <= 0 and stove.inv.has(k):
			stove.inv.erase(k)
	stove.inv["meal"] = int(stove.inv.get("meal", 0)) + 2

func finish_butcher(stove) -> void:
	for k in stove.inv.keys():
		if Defs.ITEMS.has(k) and Defs.ITEMS[k].get("cat", "") == "corpse":
			var def: Dictionary = Defs.ITEMS[k]
			stove.inv["raw_meat"] = int(stove.inv.get("raw_meat", 0)) + int(def.get("meat", 20))
			stove.inv["hide"] = int(stove.inv.get("hide", 0)) + int(def.get("hides", 1))
			stove.inv.erase(k)
			break

func finish_deconstruct(b) -> void:
	if b.state == "ok":
		for k in Defs.BUILDINGS[b.def_id].cost:
			var back: int = int(ceil(float(Defs.BUILDINGS[b.def_id].cost[k]) * 0.5))
			if back > 0:
				add_item(k, back, b.cell)
	for id in b.inv:
		if int(b.inv[id]) > 0:
			add_item(id, int(b.inv[id]), b.cell)
	decon_des.erase(b.id)
	remove_entity(b)

func pawns_in_cell(c: Vector2i) -> Array:
	var out: Array = []
	for pid in colonists:
		var p = entities.get(pid)
		if p != null and p.cell == c:
			out.append(p)
	return out

func finish_job(p, job) -> void:
	if jobs_target_removed(job):
		return
	if job.has("id") and board.jobs.has(job.id):
		board.jobs.erase(job.id)

func jobs_target_removed(_job) -> bool:
	return false

func release_job(p) -> void:
	var job: Dictionary = p.job
	if job.is_empty():
		return
	if job.has("id") and board.jobs.has(job.id):
		var j: Dictionary = board.jobs[job.id]
		if int(j.get("claimed", 0)) == p.id:
			j.claimed = 0

func job_valid(p, job: Dictionary) -> bool:
	match job.type:
		"eat":
			return entities.has(job.target)
		"equip":
			return entities.has(job.target)
		"construct":
			var b = entities.get(job.target)
			return b != null and b.etype == "bld" and b.state == "bp"
		"deconstruct":
			return decon_des.has(job.target) and entities.has(job.target)
		"chop":
			return chop_des.has(entities.get(job.target).cell if entities.has(job.target) else Vector2i(-9, -9))
		"mine":
			return entities.has(job.target) and mine_des.has(entities[job.target].cell)
		"sow":
			var c: Vector2i = Vector2i(int(job.cell[0]), int(job.cell[1]))
			return farm_zones.has(c) and farm_zones[c].crop != "" and not farm_zones[c].sown
		"harvest":
			var c2: Vector2i = Vector2i(int(job.cell[0]), int(job.cell[1]))
			return farm_zones.has(c2) and farm_zones[c2].sown and float(farm_zones[c2].g) >= 1.0
		"harvest_bush", "harvest_herb":
			var bush = entities.get(job.target)
			return bush != null and bush.has_berries
		"cook":
			var s = entities.get(job.target)
			return s != null and s.etype == "bld" and s.state == "ok" \
					and float(Defs.BUILDINGS[s.def_id].get("cook", 0)) > 0
		"butcher":
			return entities.has(job.target) and entities[job.target].state == "ok"
		"haul_bp":
			var b2 = entities.get(job.target)
			if b2 == null or b2.etype != "bld" or b2.state != "bp":
				return false
			if p != null and not p.carried.is_empty():
				return str(p.carried[0]) == str(job.item)
			return int(b2.cost().get(job.item, 0)) - int(b2.delivered.get(job.item, 0)) > 0
		"haul":
			if p != null and not p.carried.is_empty():
				return true  # 已取货在途
			return entities.has(job.target)
		"hunt":
			return hunt_des.has(job.target) and entities.has(job.target)
		"rescue":
			var rp = entities.get(job.target)
			return rp != null and rp.etype == "pawn" and rp.downed and not rp.dead
		"tend":
			var tp2 = entities.get(job.target)
			return tp2 != null and tp2.etype == "pawn" and not tp2.dead \
					and float(tp2.hp) < float(tp2.max_hp) * 0.75 and int(tp2.tended_until) <= t
	return false

# ---------------------------------------------------------------- 主循环
func tick() -> void:
	t += 1
	var pawn_ids: Array = []
	for e in entities.values():
		if e.etype == "pawn":
			pawn_ids.append(e.id)
	for pid in pawn_ids:
		var p = entities.get(pid)
		if p != null:
			PawnAI.tick(self, p)
	var animal_ids: Array = []
	for e in entities.values():
		if e.etype == "animal":
			animal_ids.append(e.id)
	for aid in animal_ids:
		var a = entities.get(aid)
		if a != null:
			AnimalAI.tick(self, a)
	if t % 10 == 0:
		_slow_tick()
	if not fx.is_empty():
		# 防止特效无限累积（渲染层实时消费）
		if fx.size() > 60:
			fx = fx.slice(fx.size() - 60)

func _slow_tick() -> void:
	# 作物生长
	for c in farm_zones:
		var z: Dictionary = farm_zones[c]
		if z.sown and z.crop != "":
			var days: float = float(Defs.CROPS[z.crop].days)
			z.g = minf(1.0, float(z.g) + 1.0 / (days * DAY_TICKS) * 10.0)
	# 浆果灌木再生与尸体腐烂
	var rotten: Array = []
	for cell_map in item_index.values():
		for e in cell_map.values():
			if (e.item_id == "_berry_bush" or e.item_id == "_herb_bush") and not e.has_berries:
				e.regrow += 1.0
				if e.regrow > DAY_TICKS * 1.2:
					e.has_berries = true
			elif Defs.ITEMS.has(e.item_id) and Defs.ITEMS[e.item_id].get("cat", "") == "corpse":
				e.rot += 1.0
				if e.rot > DAY_TICKS * 2.0:
					rotten.append(e)
	for e in rotten:
		remove_entity(e)
	Director.tick(self)
	board.rescan()

# ---------------------------------------------------------------- 指令（权威端）
func exec_op(cmd: Dictionary) -> void:
	var op: String = cmd.get("op", "")
	match op:
		"build":
			for c in cmd.cells:
				var cell := Vector2i(int(c[0]), int(c[1]))
				if can_build_at(cell):
					spawn_building(cmd.def, cell, false)
		"cancel_bp":
			for id in cmd.ids:
				var b = entities.get(int(id))
				if b != null and b.etype == "bld" and b.state == "bp":
					for k in b.delivered:
						if int(b.delivered[k]) > 0:
							add_item(k, int(b.delivered[k]), b.cell)
					remove_entity(b)
		"decon":
			for id in cmd.ids:
				var bid := int(id)
				if entities.has(bid) and entities[bid].etype == "bld" and entities[bid].state == "ok":
					if bool(cmd.on):
						decon_des[bid] = true
					else:
						decon_des.erase(bid)
		"zone_stock":
			for c in cmd.cells:
				var cell2 := Vector2i(int(c[0]), int(c[1]))
				if not in_bounds(cell2):
					continue
				if bool(cmd.on):
					if terrain_passable(cell2) and not bld_cell.has(cell2):
						farm_zones.erase(cell2)
						stock_zones[cell2] = true
				else:
					stock_zones.erase(cell2)
		"zone_farm":
			for c in cmd.cells:
				var cell3 := Vector2i(int(c[0]), int(c[1]))
				if not in_bounds(cell3):
					continue
				if bool(cmd.on):
					if terrain_passable(cell3) and not bld_cell.has(cell3):
						stock_zones.erase(cell3)
						farm_zones[cell3] = {"crop": cmd.get("crop", "corn"), "g": 0.0, "sown": false}
				else:
					farm_zones.erase(cell3)
		"chop":
			for c in cmd.cells:
				var cell4 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if block_cell.has(cell4) and entities.has(block_cell[cell4]) \
							and entities[block_cell[cell4]].item_id == "_tree":
						chop_des[cell4] = true
				else:
					chop_des.erase(cell4)
		"mine":
			for c in cmd.cells:
				var cell5 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if block_cell.has(cell5) and entities.has(block_cell[cell5]) \
							and entities[block_cell[cell5]].item_id.begins_with("_boulder"):
						mine_des[cell5] = true
				else:
					mine_des.erase(cell5)
		"hunt":
			var aid := int(cmd.id)
			if bool(cmd.on) and entities.has(aid) and entities[aid].etype == "animal":
				hunt_des[aid] = true
			else:
				hunt_des.erase(aid)
		"pri":
			var p = entities.get(int(cmd.pawn))
			if p != null and p.etype == "pawn" and Defs.WORKS.has(cmd.work):
				p.priorities[cmd.work] = clampi(int(cmd.v), 1, 4)
		"draft":
			for id in cmd.ids:
				var p2 = entities.get(int(id))
				if p2 != null and p2.etype == "pawn" and p2.faction == 0 and not p2.downed:
					p2.drafted = bool(cmd.on)
					if p2.drafted:
						_wake_pawn(p2)
		"move":
			for id in cmd.ids:
				var p3 = entities.get(int(id))
				if p3 != null and p3.etype == "pawn" and p3.drafted:
					var cell6 := Vector2i(int(cmd.cell[0]), int(cmd.cell[1]))
					var dst: Vector2i = find_nearby_passable(cell6, 3)
					if dst != Vector2i(-1, -1):
						p3.order_cell = dst
						p3.order_target = 0
						p3.path = find_path(p3.cell, dst, p3)
		"atk":
			for id in cmd.ids:
				var p4 = entities.get(int(id))
				if p4 != null and p4.etype == "pawn" and p4.drafted:
					p4.order_target = int(cmd.target)
					p4.order_cell = Vector2i(-1, -1)
					p4.path.clear()
		"speed":
			speed = clampi(int(cmd.v), 0, 3)
		"equip_best":
			var p5 = entities.get(int(cmd.pawn))
			if p5 != null and p5.etype == "pawn" and p5.faction == 0:
				var wid2: int = find_best_weapon_item(p5)
				if wid2 != 0:
					if not p5.job.is_empty():
						release_job(p5)
					p5.job = {}
					p5.set_meta("swap_weapon", p5.weapon != "")
					p5.job = {"type": "equip", "target": wid2, "stage": "goto"}
		"stop":
			for id in cmd.ids:
				var p6 = entities.get(int(id))
				if p6 != null and p6.etype == "pawn" and p6.faction == 0:
					if not p6.job.is_empty():
						release_job(p6)
					p6.job = {}
					p6.path.clear()
					p6.order_cell = Vector2i(-1, -1)
					p6.order_target = 0
		"trade":
			_do_trade(cmd)
		"force_equip":
			var p7 = entities.get(int(cmd.pawn))
			var it2 = entities.get(int(cmd.item))
			if p7 != null and p7.etype == "pawn" and p7.faction == 0 \
					and it2 != null and it2.etype == "item" and Defs.WEAPONS.has(it2.item_id):
				if not p7.job.is_empty():
					release_job(p7)
					p7.job = {}
				p7.set_meta("swap_weapon", p7.weapon != "")
				p7.job = {"type": "equip", "target": int(cmd.item), "stage": "goto"}

func _wake_pawn(p) -> void:
	if p.sleeping:
		p.sleeping = false
		if p.bed_id != 0 and entities.has(p.bed_id):
			entities[p.bed_id].set("bed_user", 0)
		p.bed_id = 0

func find_best_weapon(pos: Vector2, current_weapon: String) -> int:
	var best_id := 0
	var best_i: int = weapon_pref_index(str(current_weapon))
	var bd := 1e18
	for cell_map in item_index.values():
		for e in cell_map.values():
			if not Defs.WEAPONS.has(e.item_id):
				continue
			var pi: int = weapon_pref_index(str(e.item_id))
			if pi >= best_i:
				continue
			var d: float = e.pos.distance_to(pos)
			if d < bd:
				bd = d
				best_id = e.id
	return best_id

func find_best_weapon_item(p) -> int:
	var best_id := 0
	var best_i: int = weapon_pref_index(str(p.weapon))
	var bd := 1e18
	for cell_map in item_index.values():
		for e in cell_map.values():
			if not Defs.WEAPONS.has(e.item_id):
				continue
			var pi: int = weapon_pref_index(str(e.item_id))
			if pi >= best_i:
				continue
			var d: float = e.pos.distance_to(p.pos)
			if d < bd or (pi < weapon_pref_index(str(entities[best_id].item_id)) if best_id != 0 else false):
				if d < bd:
					bd = d
					best_id = e.id
				best_i = pi
	return best_id

func _do_trade(cmd: Dictionary) -> void:
	var m = entities.get(int(cmd.get("merchant", 0)))
	if m == null or m.etype != "pawn" or int(m.faction) != 2:
		return
	var give: String = str(cmd.give)
	var get_: String = str(cmd.get("get"))
	var gn: int = int(cmd.give_n)
	var qn: int = int(cmd.get_n)
	if count_item(give) < gn:
		push_event("物资不足，交易失败。", "danger", false)
		return
	remove_items(give, gn)
	add_item(get_, qn, m.cell)
	apply_mood_all("以物易物", 3.0, 0.3)
	push_event("与部落商人完成了交易：%s×%d 换来 %s×%d。" % [
		Defs.ITEMS[give].name, gn, Defs.ITEMS[get_].name, qn], "info")

func can_build_at(c: Vector2i) -> bool:
	if not in_bounds(c) or not terrain_passable(c):
		return false
	if bld_cell.has(c) or block_cell.has(c):
		return false
	return true

# ---------------------------------------------------------------- 序列化
func to_dict() -> Dictionary:
	var rle: Array = []
	var run_t := terrain[0]
	var run_n := 0
	for v in terrain:
		if v == run_t:
			run_n += 1
		else:
			rle.append(run_t)
			rle.append(run_n)
			run_t = v
			run_n = 1
	rle.append(run_t)
	rle.append(run_n)
	var ents: Array = []
	for e in entities.values():
		ents.append(e.to_dict())
	var farm := {}
	for c in farm_zones:
		var z: Dictionary = farm_zones[c]
		farm["%d,%d" % [c.x, c.y]] = [z.crop, int(z.g * 1000), z.sown]
	var stock: Array = []
	for c in stock_zones:
		stock.append([c.x, c.y])
	var chop: Array = []
	for c in chop_des:
		chop.append([c.x, c.y])
	var mine: Array = []
	for c in mine_des:
		mine.append([c.x, c.y])
	var hunt: Array = []
	for id in hunt_des:
		hunt.append(id)
	var decon: Array = []
	for id in decon_des:
		decon.append(id)
	return {
		"v": 1, "sv": seed_v, "sz": [size.x, size.y], "t": t, "sp": speed,
		"ter": rle, "home": [home.x, home.y], "nid": next_id,
		"col": colonists, "gov": governor.id if governor != null else 0,
		"ents": ents,
		"stock": stock, "farm": farm, "chop": chop, "mine": mine,
		"hunt": hunt, "decon": decon,
		"dir": director, "log": events_log.slice(maxi(0, events_log.size() - 40)),
		"evseq": ev_seq, "over": over, "we": weather, "wu": weather_until,
	}

static func from_dict(d: Dictionary):
	var w = load("res://scripts/sim/world.gd").new()
	w.seed_v = int(d.sv)
	w.size = Vector2i(int(d.sz[0]), int(d.sz[1]))
	w.t = int(d.t)
	w.speed = int(d.sp)
	w.home = Vector2i(int(d.home[0]), int(d.home[1]))
	w.next_id = int(d.nid)
	w.over = bool(d.get("over", false))
	# 地形 RLE
	w.terrain.resize(w.size.x * w.size.y)
	var i := 0
	var rle: Array = d.ter
	var k := 0
	while k < rle.size():
		var tile: int = rle[k]
		var n: int = rle[k + 1]
		for j in n:
			w.terrain[i] = tile
			i += 1
		k += 2
	# 实体
	for ed in d.ents:
		var e = null
		match ed.et:
			"pawn":
				e = load("res://scripts/sim/pawn_gen.gd").from_dict(ed)
			"animal":
				e = AnimalC.new()
				e.setup_animal(int(ed.id), ed.sp, Vector2i(int(ed.cell[0]), int(ed.cell[1])))
				e.hp = float(ed.hp)
			"item":
				e = ItemC.from_dict(ed)
			"bld":
				e = BldC.from_dict(ed)
		if e != null:
			w.entities[e.id] = e
			if e.etype == "bld":
				w.bld_cell[e.cell] = e.id
			elif e.etype == "item":
				if not w.item_index.has(e.cell):
					w.item_index[e.cell] = {}
				w.item_index[e.cell][e.item_id] = e
				if e.item_id.begins_with("_"):
					w.block_cell[e.cell] = e.id
			elif e.etype == "pawn" and e.faction == 0:
				w.colonists.append(e.id)
				if bool(e.governor):
					w.governor = e
	for c in d.stock:
		w.stock_zones[Vector2i(int(c[0]), int(c[1]))] = true
	for key in d.farm:
		var parts: PackedStringArray = key.split(",")
		var arr: Array = d.farm[key]
		w.farm_zones[Vector2i(int(parts[0]), int(parts[1]))] = {
			"crop": arr[0], "g": float(arr[1]) / 1000.0, "sown": bool(arr[2]),
		}
	for c in d.chop:
		w.chop_des[Vector2i(int(c[0]), int(c[1]))] = true
	for c in d.mine:
		w.mine_des[Vector2i(int(c[0]), int(c[1]))] = true
	for id in d.hunt:
		w.hunt_des[int(id)] = true
	for id in d.decon:
		w.decon_des[int(id)] = true
	w.director = d.get("dir", {}).duplicate(true)
	w.events_log = d.get("log", []).duplicate(true)
	w.ev_seq = int(d.get("evseq", 0))
	w.weather = str(d.get("we", "clear"))
	w.weather_until = int(d.get("wu", 0))
	return w

# ---------------------------------------------------------------- 网络增量
func net_farm() -> Dictionary:
	var out := {}
	for c in farm_zones:
		var z: Dictionary = farm_zones[c]
		out["%d,%d" % [c.x, c.y]] = [z.crop, int(z.g * 100), 1 if z.sown else 0]
	return out

func net_cells(dict: Dictionary) -> Array:
	var out: Array = []
	for c in dict:
		out.append([c.x, c.y])
	return out

func delta_dict(since_ev: int) -> Dictionary:
	var ents: Array = []
	for e in entities.values():
		ents.append(e.net_dict())
	return {
		"t": t, "sp": speed, "ov": over, "we": weather,
		"ents": ents, "del": removed_ids.duplicate(),
		"stock": net_cells(stock_zones), "farm": net_farm(),
		"chop": net_cells(chop_des), "mine": net_cells(mine_des),
		"hunt": hunt_des.keys(), "decon": decon_des.keys(),
		"ev": events_since(since_ev), "fx": fx.duplicate(true),
		"home": [home.x, home.y],
	}

func events_since(since: int) -> Array:
	var out: Array = []
	for ev in events_log:
		if int(ev.seq) > since:
			out.append(ev)
	return out

func apply_delta(d: Dictionary) -> void:
	## 客户端：应用权威增量
	t = int(d.t)
	speed = int(d.sp)
	over = bool(d.ov)
	weather = str(d.get("we", "clear"))
	for rid in d.del:
		var old = entities.get(int(rid))
		if old != null:
			entities.erase(int(rid))
			if bld_cell.get(old.cell, 0) == int(rid):
				bld_cell.erase(old.cell)
			if block_cell.get(old.cell, 0) == int(rid):
				block_cell.erase(int(rid))
	for ed in d.ents:
		var id := int(ed.i)
		var e = entities.get(id)
		if e == null:
			e = _spawn_from_net(ed)
			if e == null:
				continue
			entities[id] = e
			_sync_indexes_add(e)
		_apply_net_fields(e, ed)
	stock_zones.clear()
	for c in d.stock:
		stock_zones[Vector2i(int(c[0]), int(c[1]))] = true
	farm_zones.clear()
	for key in d.farm:
		var parts: PackedStringArray = key.split(",")
		var arr: Array = d.farm[key]
		farm_zones[Vector2i(int(parts[0]), int(parts[1]))] = {
			"crop": arr[0], "g": float(arr[1]) / 100.0, "sown": bool(arr[2]),
		}
	chop_des.clear()
	for c in d.chop:
		chop_des[Vector2i(int(c[0]), int(c[1]))] = true
	mine_des.clear()
	for c in d.mine:
		mine_des[Vector2i(int(c[0]), int(c[1]))] = true
	hunt_des.clear()
	for id in d.hunt:
		hunt_des[int(id)] = true
	decon_des.clear()
	for id in d.decon:
		decon_des[int(id)] = true
	for ev in d.ev:
		events_log.append(ev)
		if on_event.is_valid():
			on_event.call(ev.txt, ev.kind)
	fx.append_array(d.fx)

func _spawn_from_net(ed: Dictionary):
	match ed.et:
		"pawn":
			var p = PawnC.new()
			p.setup_pawn(int(ed.i), int(ed.get("fc", 0)), Vector2i(int(ed.c[0]), int(ed.c[1])))
			return p
		"animal":
			var a = AnimalC.new()
			a.setup_animal(int(ed.i), ed.sp, Vector2i(int(ed.c[0]), int(ed.c[1])))
			return a
		"item":
			var it = ItemC.new()
			it.setup_item(int(ed.i), ed.it, int(ed.n), Vector2i(int(ed.c[0]), int(ed.c[1])))
			return it
		"bld":
			var b = BldC.new()
			b.setup_bld(int(ed.i), ed.df, Vector2i(int(ed.c[0]), int(ed.c[1])))
			b.state = "ok" if int(ed.get("bp", 0)) == 0 else "bp"
			return b
	return null

func _apply_net_fields(e, ed: Dictionary) -> void:
	match e.etype:
		"pawn":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(float(ed.p[0]), float(ed.p[1]))
			e.faction = int(ed.get("fc", 0))
			e.pname = ed.get("nm", "")
			e.title = ed.get("ti", "")
			e.gender = ed.get("gd", "m")
			e.age = int(ed.get("ag", 30))
			e.hp = float(ed.hp)
			e.max_hp = float(ed.get("mx", 100))
			e.hunger = float(ed.hu)
			e.sleep = float(ed.sl)
			e.weapon = ed.get("wp", "")
			e.drafted = bool(ed.get("dr", 0))
			e.downed = bool(ed.get("ds", 0))
			e.sleeping = bool(ed.get("sg", 0))
			e.traits = ed.get("tr", [])
			e.skills = ed.get("sk", {})
			e.priorities = ed.get("pr4", {})
			if ed.has("ca"):
				e.carried = ed.ca
			else:
				e.carried = []
			e.job_label = ed.get("jb", "")
			e.governor = ed.ti == "总督"
			e.mood = float(ed.get("md", 50))
			e.breaking = bool(ed.get("bk", 0))
			e.carrying_pawn = int(ed.get("cp", 0))
			e.mood_buffs = ed.get("mb", []).duplicate(true) if ed.has("mb") else []
		"animal":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			if ed.has("p"):
				e.pos = Vector2(float(ed.p[0]), float(ed.p[1]))
			e.hp = float(ed.hp)
			e.max_hp = float(ed.get("mx", e.max_hp))
			e.state = ed.get("st", "wander")
		"item":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.item_id = ed.it
			e.count = int(ed.n)
		"bld":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.def_id = ed.df
			e.state = "ok" if int(ed.get("bp", 0)) == 0 else "bp"
			e.hp = float(ed.hp)
			e.build_progress = float(ed.get("pr", 0)) / 100.0
			e.deconstruct = bool(ed.get("dc", 0))
			if ed.has("iv"):
				for pair in ed.iv:
					e.inv[pair[0]] = int(pair[1])
			else:
				e.inv = {}
			if ed.has("dl"):
				for pair2 in ed.dl:
					e.delivered[pair2[0]] = int(pair2[1])

func _sync_indexes_add(e) -> void:
	if e.etype == "bld":
		bld_cell[e.cell] = e.id
	elif e.etype == "item":
		if not item_index.has(e.cell):
			item_index[e.cell] = {}
		item_index[e.cell][e.item_id] = e
		if e.item_id.begins_with("_"):
			block_cell[e.cell] = e.id
