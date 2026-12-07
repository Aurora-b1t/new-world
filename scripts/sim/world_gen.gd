extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 地图与群系生成（Phase 5 从 world.gd 拆出的领域模块）。
## 所有函数以显式 w（SimWorld）参数工作；world.gd 保留同名薄委托。

const Factions := preload("res://scripts/sim/factions.gd")

## 生成整张地图：地形噪声 → 池塘/山脊 → 营地空地 → 植被/矿脉 → 野生动物 → 营地与开局物资。
static func generate(w, p_seed: int) -> void:
	w.seed_v = p_seed
	Factions.init(w)
	w.rng.seed = p_seed
	w.terrain.resize(w.size.x * w.size.y)
	var bio: Dictionary = Defs.BIOMES.get(w.biome, Defs.BIOMES["rainforest"])
	var diff: Dictionary = Defs.DIFFICULTIES.get(w.difficulty, Defs.DIFFICULTIES[1])
	var moist := _noise_field(w, p_seed + 11, 9)
	var dense := _noise_field(w, p_seed + 77, 5)
	for y in w.size.y:
		for x in w.size.x:
			var i: int = y * w.size.x + x
			var m: float = moist[y][x]
			var dn: float = dense[y][x]
			if m > 0.62 and dn > 0.45:
				w.terrain[i] = Defs.T_JUNGLE
			elif m < 0.3:
				w.terrain[i] = Defs.T_DIRT
			else:
				w.terrain[i] = Defs.T_GRASS
	w.home = Vector2i(w.size.x / 2, w.size.y / 2)
	# 池塘（数量/大小随生物群系：海岸多水、高地少水）
	var ponds: int = int(bio.water)
	for pi in ponds:
		var pc := Vector2i(w.rng.randi_range(8, w.size.x - 8), w.rng.randi_range(8, w.size.y - 8))
		if Vector2(pc).distance_to(Vector2(w.home)) < 16:
			continue
		var rad: int = w.rng.randi_range(4, 7)
		if w.biome == "coast":
			rad += 1
		elif w.biome == "highlands":
			rad = maxi(2, rad - 2)
		_blob(w, pc, rad, Defs.T_WATER)
	# 岩壁山脊（高地/火山岩壁更多）
	var ridges: int = int(bio.ridge)
	for ri in ridges:
		var rc := Vector2i(w.rng.randi_range(6, w.size.x - 6), w.rng.randi_range(6, w.size.y - 6))
		if Vector2(rc).distance_to(Vector2(w.home)) < 18:
			continue
		var dir := Vector2i(w.rng.randi_range(-1, 1), w.rng.randi_range(-1, 1))
		if dir == Vector2i.ZERO:
			dir = Vector2i(1, 0)
		var steps: int = w.rng.randi_range(10, 18)
		var c := rc
		for si in steps:
			_blob(w, c, w.rng.randi_range(1, 2), Defs.T_ROCK)
			c += dir + Vector2i(w.rng.randi_range(-1, 1), w.rng.randi_range(-1, 1))
			c = Vector2i(clampi(c.x, 2, w.size.x - 3), clampi(c.y, 2, w.size.y - 3))
	# 家园空地：清出泥土与草地
	for y in range(w.home.y - 8, w.home.y + 9):
		for x in range(w.home.x - 8, w.home.x + 8):
			var d := Vector2(x, y).distance_to(Vector2(w.home))
			if d < 8.5:
				var i2: int = y * w.size.x + x
				if w.terrain[i2] == Defs.T_WATER:
					continue
				w.terrain[i2] = Defs.T_DIRT if d < 5.0 else Defs.T_GRASS
	# 植被：各群系的树木/浆果/草药/矿脉密度不同
	var tree_mul: float = float(bio.tree)
	var berry_mul: float = float(bio.berry)
	var herb_mul: float = float(bio.herb)
	var rock_mul: float = float(bio.rock)
	var iron_mul: float = float(bio.iron)
	var gold_mul: float = float(bio.gold)
	for y in w.size.y:
		for x in w.size.x:
			var c2 := Vector2i(x, y)
			var i3: int = y * w.size.x + x
			var ter: int = w.terrain[i3]
			if ter != Defs.T_GRASS and ter != Defs.T_JUNGLE:
				continue
			var dist_home := Vector2(c2).distance_to(Vector2(w.home))
			var m2: float = moist[y][x]
			if ter == Defs.T_JUNGLE and m2 > 0.64 and w.rng.randf() < minf(0.9, 0.55 * tree_mul):
				w._spawn_flora("_tree", c2)
			elif ter == Defs.T_JUNGLE and w.rng.randf() < minf(0.5, 0.08 * tree_mul):
				w._spawn_flora("_tree", c2)
			elif ter == Defs.T_GRASS and m2 > 0.5 and w.rng.randf() < minf(0.6, 0.2 * tree_mul) and dist_home > 6.0:
				w._spawn_flora("_tree", c2)
			elif w.rng.randf() < 0.032 * berry_mul and dist_home > 5.0:
				w._spawn_flora("_berry_bush", c2)
			elif w.rng.randf() < 0.02 * herb_mul and dist_home > 4.0:
				w._spawn_flora("_herb_bush", c2)
			elif w.rng.randf() < 0.02 * rock_mul and dist_home > 7.0:
				w._spawn_flora("_boulder", c2)
			elif w.rng.randf() < 0.009 * iron_mul and dist_home > 7.0:
				w._spawn_flora("_boulder_iron", c2)
			elif w.rng.randf() < 0.004 * gold_mul and dist_home > 7.0:
				w._spawn_flora("_boulder_gold", c2)
	# 野生动物（按群系配置）
	var counts: Dictionary = bio.get("animals", {"deer": 8, "boar": 5, "turkey": 6, "jaguar": 2})
	for sp in counts:
		for n in int(counts[sp]):
			var c3 := _rand_passable_far(w, 14)
			if c3 != Vector2i(-1, -1):
				w.spawn_animal(str(sp), c3)
	# 初始营地
	w.spawn_building("campfire", w.home, true)
	for off in [Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3), Vector2i(-3, 0), Vector2i(-3, 1)]:
		var sc: Vector2i = w.home + off
		if w.in_bounds(sc) and w.terrain[w.idx(sc)] != Defs.T_WATER:
			w.stock_zones[sc] = true
	# 开局物资：难度倍率 + 群系特产
	var start_mult: float = float(diff.get("start_mult", 1.0))
	for item in Defs.START_ITEMS:
		w.add_item(str(item), maxi(1, int(roundf(float(Defs.START_ITEMS[item]) * start_mult))),
			w.home + Vector2i(2, 1))
	for item in bio.get("start_extra", {}):
		w.add_item(str(item), int(bio.start_extra[item]), w.home + Vector2i(2, 1))
	w.push_event("远征队走出密林，在%s扎营（%s）。" % [
		str(bio.get("name", "雨林")), str(diff.get("name", "荒野求生"))], "info")
	# 开局自动选一项最便宜的可研究科技；统计快照留给 Session 在殖民者生成后再记录
	# （原先在生成殖民者之前调用，第 1 天快照恒为 pop: 0）
	w._auto_research_target()

## 双线性插值噪声：grid_n × grid_n 的随机控制点插值到整张地图
static func _noise_field(w, p_seed: int, grid_n: int) -> Array:
	var gr: Array = []
	for gy in grid_n + 1:
		var row: Array = []
		for gx in grid_n + 1:
			row.append(w.rng.randf())
		gr.append(row)
	var out: Array = []
	var sx := float(w.size.x) / float(grid_n)
	var sy := float(w.size.y) / float(grid_n)
	for y in w.size.y:
		var row2: Array = []
		var fy := float(y) / sy
		var y0 := int(fy)
		var ty := fy - float(y0)
		for x in w.size.x:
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

## 不规则斑块地形（池塘/山脊）
static func _blob(w, center: Vector2i, r: int, tile: int) -> void:
	for y in range(center.y - r, center.y + r + 1):
		for x in range(center.x - r, center.x + r + 1):
			var c := Vector2i(x, y)
			if not w.in_bounds(c):
				continue
			if Vector2(c).distance_to(Vector2(center)) <= r * (0.7 + w.rng.randf() * 0.5):
				w.terrain[w.idx(c)] = tile

## 距营地 min_dist 以外的随机可通行格（刷野生动物用）
static func _rand_passable_far(w, min_dist: int) -> Vector2i:
	for attempt in 60:
		var c := Vector2i(w.rng.randi_range(2, w.size.x - 3), w.rng.randi_range(2, w.size.y - 3))
		if Vector2(c).distance_to(Vector2(w.home)) < min_dist:
			continue
		if w.terrain_passable(c):
			return c
	return Vector2i(-1, -1)
