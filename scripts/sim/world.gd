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

var size := Vector2i(144, 144)
var terrain := PackedInt32Array()
var seed_v := 0
var rng := RandomNumberGenerator.new()
var t := 0
var speed := 1
var is_authority := true
var over := false

var entities := {}          # id -> entity
var next_id := 1
var bld_cell := {}          # Vector2i -> building id（普通建筑；地板独立成层）
var floor_cell := {}        # Vector2i -> 地板建筑 id（可与建筑/储物区/农田共存）
var block_cell := {}        # Vector2i -> 阻挡实体id（树/巨石）
var item_index := {}        # Vector2i -> {item_id: entity}（地面物品索引）
var path_fail := {}         # 寻路失败缓存: "x1,y1|x2,y2" -> 失效tick
var removed_ids: Array = [] # 供增量同步

var stock_zones := {}       # Vector2i -> true
var stock_cfg := {}         # Vector2i -> {"cats": Array[String], "pri": 1..4}（储物区过滤与优先级）
var farm_zones := {}        # Vector2i -> {"crop","g","sown"}
var pasture_zones := {}     # Vector2i -> true（围栏区：家畜活动/产出范围）
var tame_des := {}          # animal_id -> true（驯化标记）
var slaughter_des := {}     # animal_id -> true（屠宰标记，仅家畜）
var fish_des := {}          # Vector2i -> true（捕鱼点：水面格）
var fish_cd := {}           # Vector2i -> 冷却截止tick（防竭泽）
var breed_at := {}          # species -> 下次繁殖截止tick
var chop_des := {}          # Vector2i -> true
var mine_des := {}          # Vector2i -> true
var forage_des := {}        # Vector2i -> true（浆果/草药灌木采集标记）
var clear_bush_des := {}    # Vector2i -> true（清除灌木标记：挖掉不再保留）
var hunt_des := {}          # animal_id -> true
var decon_des := {}         # building_id -> true

var colonists: Array = []   # 殖民者 pawn id
var governor = null
var home := Vector2i(48, 48)

var events_log: Array = []
var ev_seq := 0
var weather := "clear"     # clear / rain（天气为季节之上的二层）
var weather_until := 0
var season := "dry"        # dry 旱季 / wet 雨季 / storm 风暴季
var season_until := int(DAY_TICKS * float(Defs.SEASONS["dry"].days))
var fires := {}            # Vector2i -> 剩余燃烧tick（旱季野火）
var fires_dirty := false   # 野火格集合变更标记：只在变化时同步，避免每包重发上百个火格
var hazards := true        # 灾害开关（野火/风暴倒树；测试夹具可关闭以保证确定性）
var on_event := Callable()  # Session 注入：func(text, kind)
var director := {}
var board = null
var fx: Array = []          # 兼容字段：本地渲染特效队列（= render_fx）
var render_fx: Array = []   # 本机渲染消费（主机/单机）
var net_fx: Array = []      # 仅联机广播消费（广播后清空，客户端不再丢特效）
var dirty_ids := {}         # 联机增量：本周期内属性发生变化的实体 id
var new_net_ids := {}       # 本周期新出现的实体（首包需携带静态字段）
var net_full_t := -99999    # 上次全量纠偏的 tick（低频兜底，防止漏标产生幽灵状态）
# 渲染层增量：动态实体索引（人/动物/建筑/地面物资，通常 <200）与静态植被/地板变更队列，
# 使渲染层不再每帧遍历 3,700+ 静态实体。
var dynamic_ids := {}
var flora_changed: Array = []   # [[cell, sprite_kind]]；kind="" 表示移除
var floor_changed: Array = []   # [[cell, def_id]]；def_id="" 表示移除
# 分类索引：把每 tick / 每次工作板重扫的全表遍历降到按类小集合（性能）
var pawn_list: Array = []       # 全部人物（殖民者/袭击者/商人）
var animal_list: Array = []
var bld_list: Array = []
var ground_item_ids := {}       # 非植被地面物资 id -> true
var bush_ids := {}              # 浆果/草药灌木 id -> true
var corpse_ids := {}            # 尸体 id -> true
var indexed_count := 0          # 已登记索引的实体数（用于检测外部直接插入）

# 科技研究：prog 为各科技的进度（工作量），done 为已完成科技 id 列表
var research_prog := {}     # tech id -> float
var research_done: Array = []
var research_target := ""

# ---------------------------------------------------------------- 目标系统
## 线性目标链：从生存到终局的里程碑清单（HUD「当前目标」卡展示进度）。
## 每项完成后自动进入下一项；最后一项「帝国信标」建成即通关。
const MILESTONES := [
	{"id": "beds", "name": "安身之所", "goal": "建造 2 张床铺",
		"hint": "建造菜单 → 床铺。夜里殖民者会自己回床睡，不再蜷在地上。"},
	{"id": "stove", "name": "灶火", "goal": "建一座灶台",
		"hint": "灶台自动把生食炖成炖菜——确保有人承担「烹饪」工作。"},
	{"id": "farm", "name": "开垦", "goal": "划定 ≥6 格农田",
		"hint": "区域菜单 → 农田（玉米）。雨季生长最快，旱季可研究「灌溉」抵消减产。"},
	{"id": "bedroom", "name": "围屋", "goal": "让一张床住进「围在屋里、夜里灯火」的卧室",
		"hint": "用墙+门把床围进房间，床边放盏火把——睡眠质量大幅提升。"},
	{"id": "research", "name": "求知", "goal": "建制图研究台并完成任意一项研究",
		"hint": "底栏「研究」面板点选目标；不选则自动研究最便宜的一项。"},
	{"id": "food", "name": "蓄粮", "goal": "食物储备 ≥ 4 天",
		"hint": "狩猎/采集/农获 → 灶台炖煮；熏肉更耐存放，储物区入库。"},
	{"id": "walls", "name": "设防", "goal": "建成 ≥ 12 格墙体",
		"hint": "木墙/石墙围出营地——袭击会越来越猛，风暴季尤甚。"},
	{"id": "defend", "name": "御敌", "goal": "击退袭击：击毙 3 名袭击者",
		"hint": "征召（D）持武器的殖民者迎战；陷阱与瞭望塔是好帮手。"},
	{"id": "iron", "name": "铁器", "goal": "研究「铁器」并建成锻炉",
		"hint": "铁矿脉需先研究「铁器」才能用「指令→采石」开采。"},
	{"id": "livestock", "name": "畜渔", "goal": "驯化一只家畜或开辟渔场",
		"hint": "右键鹿/野猪/火鸡「派人驯化」，或研究「捕鱼」后圈定池塘。"},
	{"id": "fun", "name": "欢聚", "goal": "建成娱乐设施并累计消遣 8 次",
		"hint": "骰子桌/琴乐架让殖民者闲时放松——社交与娱乐需求得以恢复，心情更稳。"},
	{"id": "attire", "name": "锦衣", "goal": "累计缝制 3 套新衣",
		"hint": "制皮架缝衣（皮革×3），或研究棉田供布匹；新衣让殖民者心情大好。"},
	{"id": "beacon", "name": "归途", "goal": "研究「远征营地」并建造帝国信标",
		"hint": "研究线：制图学 → 部落外交 → 远征营地。信标落成即通关！"},
]
var milestone_idx := 0           # 当前目标下标（>=MILESTONES.size() 即全部完成）
var stats := {"raiders_slain": 0, "fun_n": 0, "clothes_n": 0}  # 全局统计（击毙袭击者数/消遣次数/缝衣数）
var won := false                 # 通关（区别于殖民地产量的 over）
var win_at := 0                  # 信标点燃后帝国抵达的时间
var advisors := {}               # 顾问警报冷却：kind -> 上次触发tick

# ---------------------------------------------------------------- 初始化
func _init() -> void:
	board = Board.new()
	board.w = self  # JobBoard 内部以 WeakRef 持有，避免循环引用
	# 开局清晨 07:00：玩家不会一睁眼就是漆黑午夜与缺床警报
	t = 700
	season_until = t + int(DAY_TICKS * float(Defs.SEASONS["dry"].days))

## 显式断环：切换存档/返回主菜单前调用，确保 RefCounted 世界图可被回收。
func dispose() -> void:
	if board != null:
		board.w = null
		board.jobs.clear()
	on_event = Callable()
	director = {}
	entities.clear()
	item_index.clear()
	bld_cell.clear()
	floor_cell.clear()
	block_cell.clear()
	stock_cfg.clear()
	dynamic_ids.clear()
	pawn_list.clear()
	animal_list.clear()
	bld_list.clear()
	ground_item_ids.clear()
	bush_ids.clear()
	corpse_ids.clear()
	indexed_count = 0
	fires_dirty = false
	flora_changed.clear()
	floor_changed.clear()
	path_fail.clear()
	colonists.clear()
	governor = null
	events_log.clear()
	research_prog.clear()
	tick_pawns.clear()
	tick_animals.clear()
	render_fx.clear()
	net_fx.clear()
	dirty_ids.clear()
	new_net_ids.clear()
	removed_ids.clear()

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
	for pi in 5:
		var pc := Vector2i(rng.randi_range(8, size.x - 8), rng.randi_range(8, size.y - 8))
		if Vector2(pc).distance_to(Vector2(home)) < 16:
			continue
		_blob(pc, rng.randi_range(4, 7), Defs.T_WATER)
	# 岩壁山脊
	for ri in 3:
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
	# 植被（雨林：树木要密；营地近旁留出空地）
	for y in size.y:
		for x in size.x:
			var c2 := Vector2i(x, y)
			var i3 := y * size.x + x
			var ter := terrain[i3]
			if ter != Defs.T_GRASS and ter != Defs.T_JUNGLE:
				continue
			var dist_home := Vector2(c2).distance_to(Vector2(home))
			var m2: float = moist[y][x]
			if ter == Defs.T_JUNGLE and m2 > 0.64 and rng.randf() < 0.55:
				_spawn_flora("_tree", c2)
			elif ter == Defs.T_JUNGLE and rng.randf() < 0.08:
				_spawn_flora("_tree", c2)
			elif ter == Defs.T_GRASS and m2 > 0.5 and rng.randf() < 0.2 and dist_home > 6.0:
				_spawn_flora("_tree", c2)
			elif rng.randf() < 0.032 and dist_home > 5.0:
				_spawn_flora("_berry_bush", c2)
			elif rng.randf() < 0.02 and dist_home > 4.0:
				_spawn_flora("_herb_bush", c2)
			elif rng.randf() < 0.02 and dist_home > 7.0:
				_spawn_flora("_boulder", c2)
			elif rng.randf() < 0.009 and dist_home > 7.0:
				_spawn_flora("_boulder_iron", c2)
			elif rng.randf() < 0.004 and dist_home > 7.0:
				_spawn_flora("_boulder_gold", c2)
	# 野生动物
	var counts := {"deer": 8, "boar": 5, "turkey": 6, "jaguar": 2}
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

## 地板层查询：地板不占建筑格，可与床/墙/工作台共存
func floor_at(c: Vector2i):
	if floor_cell.has(c):
		return entities.get(floor_cell[c])
	return null

func has_floor_at(c: Vector2i) -> bool:
	var f = floor_at(c)
	return f != null and f.state == "ok"

func pawn_can_enter(c: Vector2i, p) -> bool:
	if not terrain_passable(c):
		return false
	if block_cell.has(c):
		return false
	var b = bld_at(c)
	if b != null:
		if b.state == "bp":
			return true  # 蓝图尚未成型，只是地面框线，可通行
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

## 连通区域（RimWorld 的 region 思路）：定期对全图做洪水填充分区，
## 寻路前先比对待出发点/目标点是否同区——不同区直接判不可达，
## 避免密集雨林里动辄上百毫秒的失败 A*（逐格搜遍所有可达格才认输）。
## 门在人物区域图中视作可通过（乐观剪枝：误判只会让 A* 照旧失败并缓存，
## 绝不会错杀真实可达的路线）。
var region_p := PackedInt32Array()   # 人物通行分区（0=不可通行/未分配）
var region_a := PackedInt32Array()   # 动物通行分区（任何建筑都挡）
var region_dirty := true

func _regions_mark_dirty() -> void:
	region_dirty = true
	_mark_astar_dirty()

func _region_pass_p(c: Vector2i) -> bool:
	if not in_bounds(c) or not terrain_passable(c):
		return false
	if block_cell.has(c):
		return false
	var b = bld_at(c)
	if b != null:
		if b.state == "bp":
			return true  # 蓝图只是地面框线，可通行
		var def: Dictionary = Defs.BUILDINGS[b.def_id]
		return bool(def.get("passable", false)) or bool(def.get("door", false))
	return true

func _region_pass_a(c: Vector2i) -> bool:
	if not in_bounds(c) or not terrain_passable(c):
		return false
	return not block_cell.has(c) and not bld_cell.has(c)

func _ensure_regions() -> void:
	if not region_dirty:
		return
	region_dirty = false
	region_p.resize(size.x * size.y)
	region_a.resize(size.x * size.y)
	region_p.fill(0)
	region_a.fill(0)
	var comp := 0
	for y in size.y:
		for x in size.x:
			var c := Vector2i(x, y)
			var i := y * size.x + x
			if region_p[i] != 0 or not _region_pass_p(c):
				continue
			comp += 1
			var stack: Array = [c]
			region_p[i] = comp
			while not stack.is_empty():
				var cur: Vector2i = stack.pop_back()
				for d in PF.DIRS:
					var n: Vector2i = cur + d
					if not in_bounds(n):
						continue
					# 与 A* 一致：斜向不许穿角（两个正交邻格都要可通行）
					if d.x != 0 and d.y != 0:
						if not _region_pass_p(cur + Vector2i(d.x, 0)) \
								or not _region_pass_p(cur + Vector2i(0, d.y)):
							continue
					var ni := n.y * size.x + n.x
					if region_p[ni] == 0 and _region_pass_p(n):
						region_p[ni] = comp
						stack.append(n)
	comp = 0
	for y in size.y:
		for x in size.x:
			var c2 := Vector2i(x, y)
			var i2 := y * size.x + x
			if region_a[i2] != 0 or not _region_pass_a(c2):
				continue
			comp += 1
			var stack2: Array = [c2]
			region_a[i2] = comp
			while not stack2.is_empty():
				var cur2: Vector2i = stack2.pop_back()
				for d in PF.DIRS:
					var n2: Vector2i = cur2 + d
					if not in_bounds(n2):
						continue
					if d.x != 0 and d.y != 0:
						if not _region_pass_a(cur2 + Vector2i(d.x, 0)) \
								or not _region_pass_a(cur2 + Vector2i(0, d.y)):
							continue
					var ni2 := n2.y * size.x + n2.x
					if region_a[ni2] == 0 and _region_pass_a(n2):
						region_a[ni2] = comp
						stack2.append(n2)

## 同一分区才能互相走通（两端都有效时才剪枝）
func _region_reachable(from: Vector2i, to: Vector2i, animal: bool) -> bool:
	_ensure_regions()
	var reg := region_a if animal else region_p
	var rf := reg[from.y * size.x + from.x]
	var rt := reg[to.y * size.x + to.x]
	return rf == 0 or rt == 0 or rf == rt

## ---------------------------------------------------------------- 原生寻路
## 用 Godot 4 内置 C++ AStarGrid2D 取代纯脚本 A*（10 倍以上吞吐），
## 并为每格赋移动代价：石板路 0.72 / 木地板 0.85 / 丛林 1.25 / 门 1.15。
var _astar_p: AStarGrid2D = null
var _astar_a: AStarGrid2D = null
var _astar_ver := -1
var _astar_want := 0

func _mark_astar_dirty() -> void:
	_astar_want += 1

## 某格的移动代价权重（寻路偏好：铺装道路更划算）
func _path_weight(c: Vector2i) -> float:
	var b = bld_at(c)
	if b != null and b.state == "ok":
		var def: Dictionary = Defs.BUILDINGS[b.def_id]
		if bool(def.get("floor", false)):
			return 0.72 if str(b.def_id).contains("stone") else 0.85
		if bool(def.get("door", false)):
			return 1.15
	if in_bounds(c) and terrain[idx(c)] == Defs.T_JUNGLE:
		return 1.25
	return 1.0

func _make_astar(animal: bool) -> AStarGrid2D:
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, size.x, size.y)
	g.cell_size = Vector2(1, 1)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.update()
	for y in size.y:
		for x in size.x:
			var c := Vector2i(x, y)
			var passable: bool = _region_pass_a(c) if animal else _region_pass_p(c)
			if not passable:
				g.set_point_solid(c, true)
			elif not animal:
				var wgt := _path_weight(c)
				if not is_equal_approx(wgt, 1.0):
					g.set_point_weight_scale(c, wgt)
	return g

func _ensure_astar() -> void:
	if _astar_p != null and _astar_ver == _astar_want:
		return
	_astar_ver = _astar_want
	_astar_p = _make_astar(false)
	_astar_a = _make_astar(true)

func find_path(from: Vector2i, to: Vector2i, p) -> Array:
	var key := _fail_key(from, to)
	if path_fail.has(key) and int(path_fail[key]) > t:
		return []
	if not in_bounds(from) or not in_bounds(to):
		return []
	# 目标不可通行（如走到建筑旁施工）：改走最近的相邻可通行格
	if not pawn_can_enter(to, p):
		var alt: Vector2i = nearest_adjacent(to, from)
		if alt == Vector2i(-1, -1):
			path_fail[key] = t + 40
			return []
		to = alt
	if from == to:
		return []
	# 区域预检：不同连通区直接判不可达（省掉全图搜索）
	if not _region_reachable(from, to, false):
		path_fail[key] = t + 40
		return []
	_ensure_astar()
	var ids: Array = _astar_p.get_id_path(from, to)
	if ids.size() > 0:
		ids.remove_at(0)
	if ids.is_empty():
		path_fail[key] = t + 40
	return ids

func find_path_animal(from: Vector2i, to: Vector2i) -> Array:
	var key := _fail_key(from, to)
	if path_fail.has(key) and int(path_fail[key]) > t:
		return []
	if not in_bounds(from) or not in_bounds(to):
		return []
	if not animal_can_enter(to):
		var alt: Vector2i = nearest_animal_adjacent(to, from)
		if alt == Vector2i(-1, -1):
			path_fail[key] = t + 40
			return []
		to = alt
	if from == to:
		return []
	if not _region_reachable(from, to, true):
		path_fail[key] = t + 40
		return []
	_ensure_astar()
	var ids2: Array = _astar_a.get_id_path(from, to)
	if ids2.size() > 0:
		ids2.remove_at(0)
	if ids2.is_empty():
		path_fail[key] = t + 40
	return ids2

## 动物版最近相邻可通行格（门与建筑都阻挡动物）
func nearest_animal_adjacent(target: Vector2i, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for d in PF.DIRS:
		var n: Vector2i = target + d
		if animal_can_enter(n):
			var dd: int = absi(n.x - from.x) + absi(n.y - from.y)
			if dd < bd:
				bd = dd
				best = n
	return best

# ---------------------------------------------------------------- 实体管理
func new_id() -> int:
	var i := next_id
	next_id += 1
	return i

func _is_static_flora(item_id: String) -> bool:
	return item_id in ["_tree", "_berry_bush", "_herb_bush", "_boulder", "_boulder_iron", "_boulder_gold"]

## 外部（事件导演/调试）直接创建实体时的统一入口：登记索引与分类集合
func adopt_entity(e) -> void:
	if e == null:
		return
	entities[e.id] = e
	if e.etype == "bld":
		if bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
			floor_cell[e.cell] = e.id
			floor_changed.append([e.cell, str(e.def_id)])
		else:
			bld_cell[e.cell] = e.id
	elif e.etype == "item":
		if not item_index.has(e.cell):
			item_index[e.cell] = {}
		item_index[e.cell][e.item_id] = e
		if _is_static_flora(str(e.item_id)):
			flora_changed.append([e.cell, str(e.item_id)])
			if str(e.item_id) in ["_tree", "_boulder", "_boulder_gold", "_boulder_iron"]:
				block_cell[e.cell] = e.id
	dynamic_ids[e.id] = true
	_track_entity(e)

## 全量重建分类索引（正常流程不需要；仅在检测到外部直插实体时兜底）
func _reindex_all() -> void:
	pawn_list.clear()
	animal_list.clear()
	bld_list.clear()
	ground_item_ids.clear()
	bush_ids.clear()
	corpse_ids.clear()
	indexed_count = 0
	for e in entities.values():
		_track_entity(e)

## 登记分类索引（实体创建后调用一次）
func _track_entity(e) -> void:
	new_net_ids[e.id] = true
	indexed_count += 1
	match str(e.etype):
		"pawn":
			pawn_list.append(e)
		"animal":
			animal_list.append(e)
		"bld":
			bld_list.append(e)
		"item":
			var iid: String = str(e.item_id)
			if iid == "_berry_bush" or iid == "_herb_bush":
				bush_ids[e.id] = true
			elif not iid.begins_with("_"):
				ground_item_ids[e.id] = true
				if Defs.ITEMS.has(iid) and Defs.ITEMS[iid].get("cat", "") == "corpse":
					corpse_ids[e.id] = true

func _untrack_entity(e) -> void:
	if indexed_count > 0:
		indexed_count -= 1
	bush_ids.erase(e.id)
	ground_item_ids.erase(e.id)
	corpse_ids.erase(e.id)
	if e.etype == "pawn":
		pawn_list.erase(e)
	elif e.etype == "animal":
		animal_list.erase(e)
	elif e.etype == "bld":
		bld_list.erase(e)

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
	_track_entity(e)
	# 植被同样登记进物品索引，供采集扫描/点选查询
	if not item_index.has(c):
		item_index[c] = {}
	item_index[c][kind] = e
	if kind == "_tree" or kind in ["_boulder", "_boulder_gold", "_boulder_iron"]:
		block_cell[c] = e.id
	# 通知渲染层增量更新图块（不再为每株植被创建独立 Node2D）
	flora_changed.append([c, kind])

func spawn_item(item_id: String, count: int, c: Vector2i):
	var e = ItemC.new()
	e.setup_item(new_id(), item_id, count, clamp_cell(c))
	entities[e.id] = e
	_track_entity(e)
	if not item_index.has(e.cell):
		item_index[e.cell] = {}
	item_index[e.cell][item_id] = e
	if not _is_static_flora(item_id):
		dynamic_ids[e.id] = true
	mark_dirty(e.id)
	return e

func add_item(item_id: String, count: int, c: Vector2i, merge_adj := true) -> void:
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
			var n0: int = int(e.count)
			# 新鲜度按数量加权：新货按满保鲜期并入，避免整堆瞬间被旧货拖坏
			var shelf: float = float(Defs.ITEMS[item_id].get("shelf", -1.0))
			if shelf > 0.0 and e.fresh > 0.0:
				e.fresh = (e.fresh * float(n0) + shelf * float(count)) / float(n0 + count)
			e.count = n0 + count
			mark_dirty(e.id)
			return
		item_index[c].erase(item_id)
	# 相邻同类合并（减少散落）：不得把储物区格上的货物合并出去——
	# 否则刚入库的货物会被吸回区外旧料堆，搬运工永远来回搬
	if merge_adj and not Defs.ITEMS[item_id].get("weapon", false):
		for d in PF.DIRS:
			var nc: Vector2i = c + d
			if stock_zones.has(c) and not stock_zones.has(nc):
				continue
			if item_index.has(nc) and item_index[nc].has(item_id):
				var e2 = item_index[nc][item_id]
				if is_instance_valid(e2) and entities.has(e2.id):
					e2.count = int(e2.count) + count
					mark_dirty(e2.id)
					return
				item_index[nc].erase(item_id)
	spawn_item(item_id, count, c)

func take_from_item(e, n: int) -> void:
	e.count = int(e.count) - n
	mark_dirty(e.id)
	if int(e.count) <= 0:
		remove_entity(e)

func remove_entity(e) -> void:
	if entities.has(e.id):
		entities.erase(e.id)
	removed_ids.append(e.id)
	dirty_ids.erase(e.id)
	dynamic_ids.erase(e.id)
	_untrack_entity(e)
	# 渲染层增量：植被与地板拆除后清掉对应图块
	if e.etype == "item" and _is_static_flora(str(e.item_id)):
		flora_changed.append([e.cell, ""])
	elif e.etype == "bld" and bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
		floor_changed.append([e.cell, ""])
	if bld_cell.get(e.cell, 0) == e.id:
		bld_cell.erase(e.cell)
	if floor_cell.get(e.cell, 0) == e.id:
		floor_cell.erase(e.cell)
		_mark_astar_dirty()
	if block_cell.get(e.cell, 0) == e.id:
		block_cell.erase(e.cell)
	# 建筑与阻挡植被的增删会改变通行连通性：区域图失效
	if e.etype == "bld" or (e.etype == "item" and e.item_id in \
			["_tree", "_boulder", "_boulder_gold", "_boulder_iron"]):
		_regions_mark_dirty()
	# 床被拆/被毁：解除认领与占用；餐桌被拆：清空占用并通知用餐者
	if e.etype == "bld" and int(e.bed_owner) != 0:
		var op = entities.get(int(e.bed_owner))
		if op != null and int(op.bed_id) == int(e.id):
			op.bed_id = 0
	if e.etype == "bld" and int(e.bed_user) != 0:
		var up = entities.get(int(e.bed_user))
		if up != null and int(up.bed_id) == int(e.id):
			up.bed_id = 0
	if e.etype == "bld" and not e.users.is_empty():
		for uid in e.users.duplicate():
			var up2 = entities.get(int(uid))
			if up2 != null and int(up2.table_id) == int(e.id):
				up2.table_id = 0
				if not up2.job.is_empty() and str(up2.job.get("type", "")) == "eat":
					release_job(up2)
					up2.job = {}
		e.users.clear()
	if e.etype == "item" and item_index.has(e.cell) and item_index[e.cell].get(e.item_id) == e:
		item_index[e.cell].erase(e.item_id)
		if item_index[e.cell].is_empty():
			item_index.erase(e.cell)
	hunt_des.erase(e.id)
	decon_des.erase(e.id)
	tame_des.erase(e.id)
	slaughter_des.erase(e.id)
	# 只有被移除的确实是该格的灌木时才清采集/清除标记：
	# 否则搬走灌木旁边的浆果堆会误删玩家的采集指令
	if e.etype == "item" and (e.item_id == "_berry_bush" or e.item_id == "_herb_bush"):
		forage_des.erase(e.cell)
		clear_bush_des.erase(e.cell)
	board.release_for(e.id)

func spawn_animal(species: String, c: Vector2i):
	var a = AnimalC.new()
	a.setup_animal(new_id(), species, c)
	entities[a.id] = a
	dynamic_ids[a.id] = true
	_track_entity(a)
	return a

## 驯化完成：成为家畜，安家最近的围栏（无围栏则营地附近游荡）
func finish_tame(a) -> void:
	a.domestic = true
	a.temper = "docile"
	a.state = "wander"
	a.tame_prog = 0.0
	a.pen = _find_pen(a)
	a.prod_at = t + int(DAY_TICKS * float(Defs.ANIMAL_OUTPUT.get(a.species, {}).get("days", 4.0)))
	tame_des.erase(a.id)
	push_event("「%s」被驯化了！它现在是有主的家畜，会待在围栏里。" % Defs.ANIMALS[a.species].name, "info")
	apply_mood_all("新伙伴", 3.0, 0.5)

## 屠宰家畜：原地留下兽尸（走既有屠宰→烹饪链）
func slaughter_animal(a) -> void:
	var cell: Vector2i = a.cell
	slaughter_des.erase(a.id)
	remove_entity(a)
	spawn_item("corpse_animal", 1, cell)
	push_event("一头家畜被宰杀了。", "info", false)

## 捕鱼收网：鱼获落在岸边格，并进入冷却（防竭泽）
func finish_fish(cell: Vector2i, shore: Vector2i) -> void:
	fish_cd[cell] = t + int(DAY_TICKS * 0.8)
	add_item("fish", 2, shore)


## 家畜所属围栏：最近的围栏格；没有围栏时以营地为中心活动
func _find_pen(a) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1e18
	for c in pasture_zones:
		var d: float = Vector2(c).distance_to(Vector2(a.cell))
		if d < bd:
			bd = d
			best = c
	if best == Vector2i(-1, -1):
		best = home
	return best


func spawn_building(def_id: String, c: Vector2i, instant: bool):
	if not in_bounds(c) or not terrain_passable(c):
		return null
	var e = BldC.new()
	e.setup_bld(new_id(), def_id, c)
	if instant:
		e.state = "ok"
		e.hp = float(Defs.BUILDINGS[def_id].hp)
	entities[e.id] = e
	dynamic_ids[e.id] = true
	_track_entity(e)
	var is_floor: bool = bool(Defs.BUILDINGS[def_id].get("floor", false))
	if is_floor:
		# 地板独立成层：不占 bld_cell，可与床/墙/工作台/储物区/农田共存
		floor_cell[c] = e.id
		floor_changed.append([c, def_id])
		_mark_astar_dirty()
	else:
		bld_cell[c] = e.id
		_regions_mark_dirty()
	# 地板可通行，允许压在物资上建造（不挪动储物/货物）；普通建筑才清走脚下物资
	if item_index.has(c) and not is_floor:
		var buried: Array = []
		for it_e in item_index[c].values():
			if not str(it_e.item_id).begins_with("_"):
				buried.append(it_e)
		for it_e in buried:
			var cnt: int = int(it_e.count)
			var iid: String = str(it_e.item_id)
			remove_entity(it_e)
			var spot := Vector2i(-1, -1)
			for d in PF.DIRS:
				var nc: Vector2i = c + d
				if in_bounds(nc) and terrain_passable(nc) and not bld_cell.has(nc):
					spot = nc
					break
			if spot == Vector2i(-1, -1):
				spot = find_nearby_passable(c, 4)
			add_item(iid, cnt, spot)
	# 地板不抢占区域（储物区/农田可铺地板）；普通建筑占掉农田/储物区/围栏/渔场
	if not is_floor:
		farm_zones.erase(c)
		stock_zones.erase(c)
		stock_cfg.erase(c)
		pasture_zones.erase(c)
		fish_des.erase(c)
	return e
func spawn_colonist(pdata: Dictionary, c: Vector2i):
	var p = PawnGen.from_data(pdata, 0, self, c)
	entities[p.id] = p
	dynamic_ids[p.id] = true
	_track_entity(p)
	colonists.append(p.id)
	if p.governor:
		governor = p
	return p

# ---------------------------------------------------------------- 查询
func all_of_etype(et: String) -> Array:
	match et:
		"bld":
			return bld_list.duplicate()
		"animal":
			return animal_list.duplicate()
		"pawn":
			return pawn_list.duplicate()
	var out: Array = []
	for e in entities.values():
		if e.etype == et:
			out.append(e)
	return out

func nearest_hostile(pos: Vector2, range_f: float):
	var best = null
	var bd := range_f
	var pawns: Array = tick_pawns if _pawns_fresh() else _scan_etype("pawn")
	var animals: Array = tick_animals if _animals_fresh() else _scan_etype("animal")
	for e in pawns:
		if e.faction == 1 and not e.dead and not e.leaving:
			var d: float = e.pos.distance_to(pos)
			if d < bd:
				bd = d
				best = e
	for e in animals:
		if e.temper == "predator" and e.hp > 0:
			var d2: float = e.pos.distance_to(pos)
			if d2 < bd:
				bd = d2
				best = e
	return best

## 从全实体表筛出某类实体（tick 外的查询回退用）
func _scan_etype(et: String) -> Array:
	var out: Array = []
	for e in entities.values():
		if e.etype == et:
			out.append(e)
	return out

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
	var pawns: Array = tick_pawns if _pawns_fresh() else _scan_etype("pawn")
	for e in pawns:
		if e.faction == f and not e.dead:
			n += 1
	return n

## 空闲床：无主人、或主人已死亡/换床释放的床（bed_owner 为「认领主人」，
## bed_user 为「此刻睡着的人」，两者独立）
func find_free_bed(from_cell: Vector2i):
	return find_free_bed_ex(from_cell, 0)

func find_free_bed_ex(from_cell: Vector2i, exclude_owner: int):
	var best = null
	var bd := 1 << 30
	for e in bld_list:
		if e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("bed", false)):
			if e.bed_owner != 0 and e.bed_owner != exclude_owner:
				continue  # 已认领给他人
			if e.bed_user != 0:
				continue  # 此刻有人占用（睡着/被抬上床）
			var dd: int = absi(e.cell.x - from_cell.x) + absi(e.cell.y - from_cell.y)
			if dd < bd:
				bd = dd
				best = e
	return best

## 认领床铺：每张床对应一人；认领后他人不再使用，除非该人转床或死亡
func release_bed(p) -> void:
	if p.bed_id != 0 and entities.has(p.bed_id):
		var b = entities[p.bed_id]
		if b.etype == "bld" and int(b.bed_owner) == int(p.id):
			b.bed_owner = 0
		if int(b.bed_user) == int(p.id):
			b.bed_user = 0
	p.bed_id = 0

## 找一张有空位的餐桌（最近的）
func find_free_table(pos: Vector2, max_d: float = 18.0):
	var best = null
	var bd := max_d
	for e in bld_list:
		if e.state != "ok":
			continue
		if not bool(Defs.BUILDINGS[e.def_id].get("dine", false)):
			continue
		if e.users.size() >= int(Defs.BUILDINGS[e.def_id].get("seats", 1)):
			continue
		var d: float = e.pos.distance_to(pos)
		if d < bd:
			bd = d
			best = e
	return best

## 释放殖民者占用的餐位（幂等）
func release_table_seat(p) -> void:
	if p.table_id != 0 and entities.has(p.table_id):
		var b = entities[p.table_id]
		if b.etype == "bld":
			b.users.erase(int(p.id))
	p.table_id = 0

## 最近的已点亮光源（篝火/灶台/火把/火盆），供夜晚围火取暖等行为使用；
## light 等级越高，有效吸引半径越大（火盆比火把更远）
func nearest_light_source(pos: Vector2, radius: float):
	var best = null
	var bd := radius
	for e in bld_list:
		if e.state == "ok" and int(Defs.BUILDINGS[e.def_id].get("light", 0)) > 0:
			var lv := int(Defs.BUILDINGS[e.def_id].get("light", 1))
			var d: float = e.pos.distance_to(pos) - (lv - 1) * 6.0
			if d < bd:
				bd = d
				best = e
	return best

## 某格附近是否有已铺装的地板（卧室铺装判定；地板独立成层后直接查地板表）
func has_floor_near(c: Vector2i, r: int) -> bool:
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var f = floor_at(Vector2i(x, y))
			if f != null and f.state == "ok":
				return true
	return false

## 房间内地板覆盖率（0..1），用于铺装卧室评定
func floor_ratio(c: Vector2i, max_cells := 24) -> float:
	var seen := {}
	var queue: Array = [c]
	seen[c] = true
	var total := 0
	var floored := 0
	while not queue.is_empty() and seen.size() <= max_cells:
		var cur: Vector2i = queue.pop_front()
		total += 1
		if has_floor_at(cur):
			floored += 1
		for d in ORTHO:
			var n: Vector2i = cur + d
			if not in_bounds(n) or seen.has(n):
				continue
			if not terrain_passable(n) or block_cell.has(n):
				continue
			var b = bld_at(n)
			if b != null and b.state == "ok" \
					and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
				continue
			seen[n] = true
			queue.append(n)
	if total <= 0:
		return 0.0
	return float(floored) / float(total)

## 某格附近是否有光源（卧室照明判定）
func has_light_near(c: Vector2i, r: int) -> bool:
	for e in bld_list:
		if e.state == "ok" and int(Defs.BUILDINGS[e.def_id].get("light", 0)) > 0:
			var rr := r + (int(Defs.BUILDINGS[e.def_id].get("light", 1)) - 1)
			if absi(e.cell.x - c.x) <= rr and absi(e.cell.y - c.y) <= rr:
				return true
	return false

func nearest_free_grave(from_cell: Vector2i):
	var best = null
	var bd := 1 << 30
	for e in bld_list:
		if e.state == "ok" \
				and bool(Defs.BUILDINGS[e.def_id].get("grave", false)) and not e.used:
			var dd: int = absi(e.cell.x - from_cell.x) + absi(e.cell.y - from_cell.y)
			if dd < bd:
				bd = dd
				best = e
	return best

## 营地附近（半径20格）是否存在未安葬的人类尸体
## （心情结算每 pawn 每 tick 都查，按 tick 缓存结果）
var unburied_cache := false
var unburied_cache_t := -1

func unburied_corpse_near_home() -> bool:
	if unburied_cache_t == t:
		return unburied_cache
	unburied_cache_t = t
	unburied_cache = false
	for cid in corpse_ids:
		var e = entities.get(int(cid))
		if e != null and e.item_id == "corpse_human" \
				and Vector2(e.cell).distance_to(Vector2(home)) < 20.0:
			unburied_cache = true
			break
	return unburied_cache

## 地面非植被物资列表（通常 <200；替代每次遍历含 4,000+ 植被的 item_index）
func ground_items() -> Array:
	var out: Array = []
	for gid in ground_item_ids:
		var e = entities.get(int(gid))
		if e != null:
			out.append(e)
	return out

func find_weapon(pos: Vector2) -> int:
	var best_id := 0
	var bd := 1e18
	for e in ground_items():
		if not Defs.WEAPONS.has(e.item_id):
			continue
		var d: float = e.pos.distance_to(pos)
		if d < bd:
			bd = d
			best_id = e.id
	return best_id

func find_food(pos: Vector2) -> int:
	# 优先地面（炖菜>生食），其次建筑库存（灶台）
	var best_id := 0
	var bd := 1e18
	for e in ground_items():
		var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
		var cat: String = def.get("cat", "")
		var pri := 0 if cat == "meal" else (1 if cat == "food" else 99)
		if pri == 99 or int(e.count) <= int(e.reserved):
			continue
		var d: float = e.pos.distance_to(pos) + pri * 30.0
		if d < bd:
			bd = d
			best_id = e.id
	if best_id != 0:
		return best_id
	for e in bld_list:
		if e.state != "ok":
			continue
		for fid in ["meal", "berries", "corn", "cassava", "raw_meat", "smoked_meat", "fish", "egg"]:
			if int(e.inv.get(fid, 0)) > 0:
				var d2: float = e.pos.distance_to(pos) + (0.0 if fid == "meal" else 30.0)
				if d2 < bd:
					bd = d2
					best_id = -e.id  # 负数表示来自建筑库存
	return best_id

func find_raw_food(pos: Vector2) -> int:
	var best_id := 0
	var bd := 1e18
	for e in ground_items():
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
	for cid in corpse_ids:
		var e = entities.get(int(cid))
		if e == null:
			continue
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
	for e in ground_items():
		if str(e.item_id) != item_id:
			continue
		if int(e.count) <= int(e.reserved):
			continue
		var d: float = e.pos.distance_to(pos)
		if d < bd:
			bd = d
			best_id = e.id
	return best_id

## 储物格最多并存的堆数（不同物品可同格叠放，像 RimWorld 一样密实存放）
const STOCK_CELL_STACKS := 4

## 储物区是否接受某物品（未配置 = 一律接受；配置了分类白名单则按分类过滤）
func stock_accepts(c: Vector2i, item_id: String) -> bool:
	var cfg: Dictionary = stock_cfg.get(c, {})
	var cats: Array = cfg.get("cats", [])
	if cats.is_empty():
		return true
	var cat: String = str(Defs.ITEMS.get(item_id, {}).get("cat", ""))
	return cats.has(cat)

## 与 c 连通（8 向）的整片储物区
func stock_region(c: Vector2i, max_cells := 600) -> Array:
	var out: Array = []
	if not stock_zones.has(c):
		return out
	var seen := {c: true}
	var queue: Array = [c]
	while not queue.is_empty() and out.size() < max_cells:
		var cur: Vector2i = queue.pop_front()
		out.append(cur)
		for d in PF.DIRS:
			var n: Vector2i = cur + d
			if seen.has(n) or not stock_zones.has(n):
				continue
			seen[n] = true
			queue.append(n)
	return out

func find_stock_dest(item_id: String, n: int, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_key := -1e18
	# 优先级（紧急>重要>普通>低）优先，其次「归堆/空格/混放」，最后取最近
	for c in stock_zones:
		if not stock_accepts(c, item_id):
			continue
		var cell_items: Dictionary = item_index.get(c, {})
		var kind := -1
		if cell_items.has(item_id):
			var e = cell_items[item_id]
			if is_instance_valid(e) and entities.has(e.id):
				kind = 0
		elif cell_items.is_empty():
			kind = 1
		elif cell_items.size() < STOCK_CELL_STACKS:
			kind = 2
		if kind < 0:
			continue
		var pr: int = int(stock_cfg.get(c, {}).get("pri", 2))
		var dist: int = absi(c.x - from.x) + absi(c.y - from.y)
		var score: float = float(pr) * 1000.0 - float(kind) * 100.0 - float(dist)
		if score > best_key:
			best_key = score
			best = c
	return best

func meals_count() -> int:
	var n := 0
	for cell_map in item_index.values():
		if cell_map.has("meal"):
			n += int(cell_map["meal"].count)
	for e in bld_list:
		n += int(e.inv.get("meal", 0))
	return n

func wealth() -> int:
	var v: int = colonists.size() * 15
	for e in bld_list:
		if e.state == "ok":
			for k in Defs.BUILDINGS[e.def_id].cost:
				v += int(Defs.BUILDINGS[e.def_id].cost[k]) * 2
	for e in ground_items():
		if e.item_id == "gold":
			v += int(e.count) * 5
		elif e.item_id == "meal":
			v += int(e.count) * 2
	return v

## 统计已建成的某类建筑数量
func count_built_any(def_ids: Array) -> int:
	var n := 0
	for e in bld_list:
		if e.state == "ok" and def_ids.has(e.def_id):
			n += 1
	return n

func count_built(def_id: String) -> int:
	return count_built_any([def_id])

## 食物储备天数：全部可食用营养 ÷（140 营养/人·天 × 人口），与物资总账口径一致
func food_days() -> float:
	var nutrition := 0.0
	for e in ground_items():
		var n: float = float(Defs.ITEMS.get(str(e.item_id), {}).get("nutrition", 0.0))
		if n > 0.0:
			nutrition += n * float(e.count)
	for e in bld_list:
		for k in e.inv:
			if int(e.inv[k]) > 0:
				nutrition += float(Defs.ITEMS.get(str(k), {}).get("nutrition", 0.0)) * float(e.inv[k])
	if colonists.is_empty():
		return 9.0
	return nutrition / (140.0 * float(colonists.size()))

# ---------------------------------------------------------------- 目标链
func current_milestone() -> Dictionary:
	if milestone_idx >= MILESTONES.size():
		return {}
	return MILESTONES[milestone_idx]

## 目标进度 [已达成, 需要]，供 HUD 目标卡画进度条
func milestone_progress() -> Array:
	var ms: Dictionary = current_milestone()
	if ms.is_empty():
		return []
	match str(ms.id):
		"beds":
			return [mini(count_built("bed"), 2), 2]
		"stove":
			return [mini(count_built("stove"), 1), 1]
		"farm":
			return [mini(farm_zones.size(), 6), 6]
		"bedroom":
			return [1 if _ms_check("bedroom") else 0, 1]
		"research":
			var n: int = (1 if count_built("research_table") >= 1 else 0) \
					+ (1 if research_done.size() >= 1 else 0)
			return [n, 2]
		"food":
			return [roundi(minf(food_days(), 4.0) * 10.0) / 10.0, 4]
		"walls":
			return [mini(count_built_any(["wall_wood", "wall_stone"]), 12), 12]
		"defend":
			return [mini(int(stats.get("raiders_slain", 0)), 3), 3]
		"iron":
			var n2: int = (1 if tech_done("i_iron") else 0) + (1 if count_built("forge") >= 1 else 0)
			return [n2, 2]
		"livestock":
			return [1 if _ms_check("livestock") else 0, 1]
		"fun":
			return [mini(int(stats.get("fun_n", 0)), 8), 8]
		"attire":
			return [mini(int(stats.get("clothes_n", 0)), 3), 3]
		"beacon":
			var n3: int = (1 if tech_done("x_camp") else 0) + (1 if count_built("beacon") >= 1 else 0)
			return [n3, 2]
	return []

func _ms_check(id: String) -> bool:
	match id:
		"beds":
			return count_built("bed") >= 2
		"stove":
			return count_built("stove") >= 1
		"farm":
			return farm_zones.size() >= 6
		"bedroom":
			for e in entities.values():
				if e.etype == "bld" and e.state == "ok" \
						and bool(Defs.BUILDINGS[e.def_id].get("bed", false)):
					if room_at(e.cell).enclosed and has_light_near(e.cell, 2):
						return true
			return false
		"research":
			return count_built("research_table") >= 1 and research_done.size() >= 1
		"food":
			return food_days() >= 4.0
		"walls":
			return count_built_any(["wall_wood", "wall_stone"]) >= 12
		"defend":
			return int(stats.get("raiders_slain", 0)) >= 3
		"iron":
			return tech_done("i_iron") and count_built("forge") >= 1
		"livestock":
			for e in entities.values():
				if e.etype == "animal" and bool(e.domestic):
					return true
			return fish_des.size() >= 2
		"fun":
			var has_rec := false
			for bid in bld_cell.values():
				var b = entities.get(bid)
				if b != null and b.etype == "bld" and b.state == "ok" \
						and str(Defs.BUILDINGS[b.def_id].get("entertain", "")) != "":
					has_rec = true
					break
			return has_rec and int(stats.get("fun_n", 0)) >= 8
		"attire":
			return int(stats.get("clothes_n", 0)) >= 3
		"beacon":
			return tech_done("x_camp") and count_built("beacon") >= 1
	return false

## 慢tick：检查当前目标是否达成 → 推进目标链并广播
func _tick_milestones() -> void:
	var ms: Dictionary = current_milestone()
	if ms.is_empty() or not _ms_check(str(ms.id)):
		return
	milestone_idx += 1
	apply_mood_all("目标达成：" + str(ms.name), 8.0, 1.0)
	if milestone_idx < MILESTONES.size():
		var nxt: Dictionary = MILESTONES[milestone_idx]
		push_event("目标达成：「%s」——%s。当前目标：%s" % [ms.name, ms.goal, nxt.goal], "info")
	else:
		push_event("所有目标都已达成——殖民地在这片大陆上站稳了脚跟！", "info")

## 慢tick：顾问警报（重要状态异常时定期提醒，带各自冷却）
func _tick_advisors() -> void:
	if food_days() < 1.0 and not colonists.is_empty():
		_advise("food_low", "物资告急：食物储备不足一天！赶紧狩猎、收割或烹饪。", "danger")
	for pid in colonists:
		var p = entities.get(pid)
		if p != null and not p.dead and float(p.hunger) < 10.0:
			_advise("starving", "%s 快饿晕了，而营地里几乎没有能吃的东西！" % p.display_name(), "danger")
			break
	if unburied_corpse_near_home():
		_advise("corpse", "营地里还有未安葬的逝者（全员士气受损）——建一座坟墓让他们入土为安。", "danger")
	if colonists.size() > count_built("bed"):
		_advise("nobed", "还有人没有床——夜里只能蜷在地上打盹，恢复又慢又伤心。", "info")
	if day() >= 2 and count_built("stove") == 0:
		_advise("nostove", "还没有灶台：生食没法炖成炖菜，殖民者只能生吞凑合。", "info")

func _advise(kind: String, txt: String, kind2: String) -> void:
	if t - int(advisors.get(kind, -DAY_TICKS)) < DAY_TICKS:
		return
	advisors[kind] = t
	push_event(txt, kind2)

## 慢tick：信标点燃后帝国远征军抵达 → 进入自由沙盒（可继续经营，随时撤离）
func _tick_win() -> void:
	if won or win_at <= 0 or t < int(win_at):
		return
	won = true
	push_event("帝国的远征军循着狼烟找到了这里——归途已开。可以就此启程回国，也可以留在这片新大陆继续经营。", "info")

## 房间判定：从 c 出发做有限泛洪，统计格数与是否被墙/门封闭。
## max_cells 之内视为一个「房间」；超出或触到地图边缘视为露天。
## 正交 4 邻：房间封闭性判定不能用 8 向，否则不建四角墙体的房间会从斜角漏风
const ORTHO := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

func room_at(c: Vector2i, max_cells: int = 64) -> Dictionary:
	if not in_bounds(c) or not terrain_passable(c):
		return {"enclosed": false, "cells": 0}
	var seen := {}
	var queue: Array = [c]
	seen[c] = true
	var enclosed := true
	while not queue.is_empty():
		if seen.size() > max_cells:
			enclosed = false
			break
		var cur: Vector2i = queue.pop_front()
		for d in ORTHO:
			var n: Vector2i = cur + d
			if not in_bounds(n):
				enclosed = false  # 摸到地图边缘：算露天
				continue
			if seen.has(n):
				continue
			# 墙/门/巨石/树挡住泛洪（门算封闭但可通行）
			if not terrain_passable(n) or block_cell.has(n):
				continue
			var b = bld_at(n)
			if b != null and b.state == "ok" and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
				continue
			seen[n] = true
			queue.append(n)
	return {"enclosed": enclosed, "cells": seen.size()}

## 供模拟层调用：给某个 pawn 叠加心情事件
func apply_mood_buff(p, txt: String, val: float, days: float) -> void:
	if p == null or p.etype != "pawn" or p.faction != 0:
		return
	p.mood_buffs.append({"txt": txt, "val": val, "until": t + int(DAY_TICKS * days)})
	if p.mood_buffs.size() > 12:
		p.mood_buffs.pop_front()

## 某格附近是否有光源（卧室照明判定）

func apply_mood_all(txt: String, val: float, days: float) -> void:
	for pid in colonists:
		var p = entities.get(pid)
		if p != null:
			apply_mood_buff(p, txt, val, days)

func weapon_pref_index(item_id: String) -> int:
	var i: int = Defs.WEAPON_PREF.find(item_id)
	return i if i >= 0 else 99

# ---------------------------------------------------------------- 科技研究
## 某项科技是否已解锁（空 tech 视为始终可用）
func tech_done(tech: String) -> bool:
	return tech == "" or research_done.has(tech)

## 某科技当前是否可选（未完成且前置齐备）
func tech_available(tech: String) -> bool:
	if research_done.has(tech) or not Defs.RESEARCH.has(tech):
		return false
	for r in Defs.RESEARCH[tech].req:
		if not research_done.has(r):
			return false
	return true

func research_progress(tech: String) -> float:
	return float(research_prog.get(tech, 0.0))

## 设定当前研究目标（仅可选科技生效）
func set_research_target(tech: String) -> void:
	if tech == "" or tech_available(tech):
		research_target = tech

## 研究工作量的累积入口：达标即解锁并自动选择下一项
func add_research_points(n: float) -> void:
	if research_target == "" or research_done.has(research_target):
		return
	research_prog[research_target] = research_progress(research_target) + n
	var def: Dictionary = Defs.RESEARCH[research_target]
	if float(research_prog[research_target]) >= float(def.cost):
		research_done.append(research_target)
		push_event("研究完成：「%s」——%s" % [def.name, def.desc], "info")
		apply_mood_all("知识进步", 4.0, 0.5)
		research_target = ""
		_auto_research_target()

## 没有目标时自动挑一项最便宜的可选科技
func _auto_research_target() -> void:
	if research_target != "":
		return
	var best := ""
	var bc := 1 << 30
	for tech in Defs.RESEARCH:
		if tech_available(tech) and float(Defs.RESEARCH[tech].cost) < bc:
			bc = int(Defs.RESEARCH[tech].cost)
			best = tech
	if best != "":
		research_target = best

## 工作中被动技能成长：每完成 12 个同类任务 +1（上限 10）
func finish_work(p, sk: String) -> void:
	if p == null or p.etype != "pawn" or p.faction != 0:
		return
	var key := "wk_" + sk
	var n: int = int(p.get_meta(key, 0)) + 1
	p.set_meta(key, n)
	if n % 12 != 0:
		return
	var lv: int = p.skill(sk)
	if lv >= 10:
		return
	p.skills[sk] = lv + 1
	if lv + 1 >= 8:
		push_event("%s 的%s在工作中提升到 %d 级。" % [p.display_name(), Defs.SKILL_NAMES[sk], lv + 1], "info", false)

## 陷阱触发：袭击者/野兽踩中受伤，陷阱一次性损毁
func check_trap(target) -> void:
	var b = bld_at(target.cell)
	if b == null or b.state != "ok" or not bool(Defs.BUILDINGS[b.def_id].get("trap", false)):
		return
	remove_entity(b)
	if target.etype == "pawn":
		push_event("%s 踩中了陷阱！" % target.display_name(), "danger", false)
	elif target.etype == "animal":
		push_event("一只%s踩中了陷阱。" % Defs.ANIMALS[target.species].name, "info", false)
	apply_damage(target, 22.0, null)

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
		for e in bld_list:
			if int(e.inv.get(item_id, 0)) > 0:
				var take2: int = mini(int(e.inv[item_id]), n)
				e.inv[item_id] = int(e.inv[item_id]) - take2
				n -= take2
	return true

## kind: "none" 徒手 / "herbs" 草药 / "medicine" 熬制药剂（疗效递增）
## 科技定位：m_apoth 解锁药剂熬制（允许包扎用药剂）；m_surgery 让药剂疗效 +30%、
## 卧床静养翻倍，并在后续版本解锁外科手术台。
func finish_tend(doctor, target, kind: String) -> void:
	var heal: float = {"none": 13.0, "herbs": 28.0, "medicine": 44.0}.get(kind, 13.0)
	if kind == "medicine" and tech_done("m_surgery"):
		heal *= 1.3
	if kind == "medicine" and not tech_done("m_apoth"):
		# 未研究药剂学：没有熬制手段，药剂的疗效不可能兑现
		heal = 28.0
		kind = "herbs"
	target.hp = minf(target.max_hp, float(target.hp) + heal)
	target.tended_until = t + int(DAY_TICKS * 0.4)
	apply_mood_buff(target, "得到救治", 6.0, 0.4)
	apply_mood_buff(doctor, "救死扶伤", 4.0, 0.3)
	if kind == "medicine":
		push_event("%s 用熬制的药剂精心医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)
	elif kind == "herbs":
		push_event("%s 用草药精心医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)
	else:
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

func is_night() -> bool:
	var hour := day_frac() * 24.0
	return hour >= 20.0 or hour < 5.0

# ---------------------------------------------------------------- 伤害与死亡
## 特效双写：本地渲染队列 + 联机广播队列（互不消费，客户端不会再丢战斗特效）
func push_fx(fx_d: Dictionary) -> void:
	render_fx.append(fx_d)
	net_fx.append(fx_d)
	if render_fx.size() > 80:
		render_fx = render_fx.slice(render_fx.size() - 80)
	if net_fx.size() > 80:
		net_fx = net_fx.slice(net_fx.size() - 80)

## 标记实体属性已变更：下一个增量包会带上它（客户端幽灵状态由低频全量纠偏兜底）
func mark_dirty(id: int) -> void:
	if id != 0:
		dirty_ids[id] = true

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
			# 被惊醒只清占用，认领关系保留
			if target.bed_id != 0 and entities.has(target.bed_id):
				entities[target.bed_id].bed_user = 0
		if target.hp <= 0.0:
			on_pawn_death(target, attacker)
		elif target.faction == 0 and target.hp <= 30.0 and not target.downed:
			target.downed = true
			if not target.job.is_empty():
				release_job(target)
				target.job = {}
			# 倒地后拿不住东西：携带物掉在原地
			if not target.carried.is_empty():
				add_item(target.carried[0], int(target.carried[1]), target.cell)
				target.carried = []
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
	release_bed(p)
	release_table_seat(p)
	if p.weapon != "":
		add_item(p.weapon, 1, p.cell)
	if not p.carried.is_empty():
		add_item(p.carried[0], int(p.carried[1]), p.cell)
	if not p.job.is_empty():
		board.release_for(p.job.get("target", 0))
	var corpse = spawn_item("corpse_human", 1, p.cell)
	corpse.set_meta("who", str(p.pname))
	remove_entity(p)
	if p.faction == 0:
		colonists.erase(p.id)
		push_event("%s 陨落了。" % p.display_name(), "danger")
		if governor == p:
			governor = null
		# 逝者的交情：挚友悲痛，宿敌如释重负；同时清除对他人的记忆
		for cid in colonists:
			var q = entities.get(cid)
			if q == null or q.dead:
				continue
			var rel: float = q.rel_of(p.id)
			if rel >= Defs.REL_BEST:
				apply_mood_buff(q, Defs.REL_DEAD_MOOD, -10.0, 1.2)
				push_event("%s 悲痛欲绝——失去了一位挚友。" % q.display_name(), "danger", false)
			elif rel <= Defs.REL_RIVAL:
				apply_mood_buff(q, Defs.REL_RIVAL_DEAD_MOOD, 6.0, 0.8)
		# 所有殖民者抹去对逝者的记忆
		for e2 in entities.values():
			if e2 != null and e2.etype == "pawn" and not e2.dead:
				e2.rels.erase(p.id)
		if colonists.is_empty():
			over = true
			push_event("殖民地陷落了……", "danger")
	elif int(p.faction) == 1:
		stats["raiders_slain"] = int(stats.get("raiders_slain", 0)) + 1
		push_event("一名袭击者被击毙。", "info", false)
	elif int(p.faction) == 2:
		# 部落商人不是袭击者：误杀会断掉贸易往来并让商队记恨
		push_event("部落商人「%s」遇难了——贸易之路断了。" % str(p.pname), "danger")
		apply_mood_all("商人遇难", -4.0, 0.6)

func despawn_raider(p) -> void:
	if p.dead:
		return
	p.dead = true
	remove_entity(p)

# ---------------------------------------------------------------- 任务接口（pawn_ai 调用）
func finish_construct(b) -> void:
	b.state = "ok"
	b.hp = float(Defs.BUILDINGS[b.def_id].hp)
	# 地板蓝图完工：通知渲染层刷新（半透明蓝图 → 实心地板）
	if bool(Defs.BUILDINGS[b.def_id].get("floor", false)):
		floor_changed.append([b.cell, b.def_id])
		_mark_astar_dirty()
	# 建成的床铺发布认领（每床对应一人）
	if bool(Defs.BUILDINGS[b.def_id].get("bed", false)) and int(b.bed_owner) == 0:
		var taker = null
		var bd := 1 << 30
		for pid in colonists:
			var q = entities.get(pid)
			if q == null or q.dead or q.bed_id != 0:
				continue
			var dd: int = absi(q.cell.x - b.cell.x) + absi(q.cell.y - b.cell.y)
			if dd < bd:
				bd = dd
				taker = q
		if taker != null:
			b.bed_owner = taker.id
			taker.bed_id = b.id
	if pawns_in_cell(b.cell).size() > 0 and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
		var nb: Vector2i = find_nearby_passable(b.cell, 2)
		if nb != Vector2i(-1, -1):
			for p in pawns_in_cell(b.cell):
				p.cell = nb
				p.pos = Vector2(nb) + Vector2(0.5, 0.5)
				p.rpos = p.pos
				p.path.clear()
	# 餐桌建成：广播让玩家知道可以开饭了
	if bool(Defs.BUILDINGS[b.def_id].get("dine", false)):
		push_event("餐桌建好了——殖民者会坐下来好好吃饭。", "info", false)
	# 瞭望塔建成：提示登塔射击玩法
	if bool(Defs.BUILDINGS[b.def_id].get("tower", false)):
		push_event("瞭望塔建成了——征召的殖民者站上塔顶，远程射程大幅延伸。", "info", false)
	# 帝国信标点燃：终局开始，帝国远征军即将抵达
	if bool(Defs.BUILDINGS[b.def_id].get("beacon", false)):
		win_at = t + int(DAY_TICKS * 0.6)
		apply_mood_all("点燃归途之火", 12.0, 1.0)
		push_event("帝国信标燃起了狼烟——方圆百里都能看到！帝国的斥候很快就会把这里标进海图……", "info")
	push_event("%s 建造完成。" % Defs.BUILDINGS[b.def_id].name, "info", false)

func finish_chop(tr) -> void:
	add_item("wood", rng.randi_range(8, 13), tr.cell)
	chop_des.erase(tr.cell)
	remove_entity(tr)

func finish_mine(b_ent) -> void:
	if b_ent.item_id == "_boulder_gold":
		add_item("gold", 8, b_ent.cell)
	elif b_ent.item_id == "_boulder_iron":
		add_item("iron", 10, b_ent.cell)
	else:
		add_item("stone", 12, b_ent.cell)
	mine_des.erase(b_ent.cell)
	remove_entity(b_ent)

## 阴凉储藏室：封闭房间且至少一面石墙 → 食物腐败速度减半（地窖/储藏室的雏形）
func is_cellar(c: Vector2i) -> bool:
	var room: Dictionary = room_at(c, 48)
	if not bool(room.get("enclosed", false)):
		return false
	for d in ORTHO:
		var b = bld_at(c + d)
		if b != null and b.state == "ok" and str(b.def_id).contains("stone"):
			return true
	return false

## 食物变质：整堆转为腐坏食物（不可食用，只能扔掉）
func spoil_item(e) -> void:
	if e == null or not entities.has(e.id):
		return
	var old_id: String = str(e.item_id)
	e.item_id = "rotten"
	e.fresh = -1.0
	if item_index.has(e.cell) and item_index[e.cell].get(old_id) == e:
		item_index[e.cell].erase(old_id)
	var other = item_index.get(e.cell, {}).get("rotten")
	if other != null and is_instance_valid(other) and int(other.id) != int(e.id):
		other.count = int(other.count) + int(e.count)
		mark_dirty(other.id)
		remove_entity(e)
		return
	if not item_index.has(e.cell):
		item_index[e.cell] = {}
	item_index[e.cell]["rotten"] = e
	mark_dirty(e.id)

## 扑灭一处野火（消防任务结算）：移除火格并给出反馈
func extinguish_fire(c: Vector2i, p = null) -> void:
	if not fires.has(c):
		return
	fires.erase(c)
	fires_dirty = true
	push_fx({"k": "flash", "a": Vector2(c) + Vector2(0.5, 0.5)})
	if p != null:
		push_event("%s 扑灭了一处野火。" % p.display_name(), "info", false)
		apply_mood_buff(p, "扑灭野火", 2.0, 0.3)
		finish_work(p, "plants")
	else:
		push_event("一处野火被扑灭了。", "info", false)

func finish_cook(stove) -> void:
	# 5份任意生食 -> 2份炖菜（鱼、蛋、肉、菜皆可下锅）
	var need := 5
	for k in ["berries", "corn", "cassava", "raw_meat", "fish", "egg"]:
		while need > 0 and int(stove.inv.get(k, 0)) > 0:
			var use: int = mini(need, int(stove.inv[k]))
			stove.inv[k] = int(stove.inv[k]) - use
			need -= use
		if int(stove.inv.get(k, 0)) <= 0 and stove.inv.has(k):
			stove.inv.erase(k)
	stove.inv["meal"] = int(stove.inv.get("meal", 0)) + 2
	_bill_progress(stove, "cook")

func finish_butcher(stove) -> void:
	for k in stove.inv.keys():
		if Defs.ITEMS.has(k) and Defs.ITEMS[k].get("cat", "") == "corpse":
			var def: Dictionary = Defs.ITEMS[k]
			stove.inv["raw_meat"] = int(stove.inv.get("raw_meat", 0)) + int(def.get("meat", 20))
			stove.inv["hide"] = int(stove.inv.get("hide", 0)) + int(def.get("hides", 1))
			stove.inv.erase(k)
			break

## 某建筑可配置的工单配方（已研究科技；灶台额外支持「炖菜」= cook）
func recipes_for_bld(def_id: String) -> Array:
	var out: Array = []
	for rid in Defs.RECIPES:
		if str(Defs.RECIPES[rid].get("bld", "")) == def_id \
				and tech_done(str(Defs.RECIPE_TECH.get(rid, ""))):
			out.append(rid)
	if float(Defs.BUILDINGS.get(def_id, {}).get("cook", 0)) > 0:
		out.append("cook")
	return out

func bill_name(rid: String) -> String:
	if rid == "cook":
		return "炖菜"
	return str(Defs.RECIPES.get(rid, {}).get("name", rid))

func bill_mode_text(rid: String, mode, qty: int) -> String:
	match str(mode):
		"times":
			return "制作 %d 次" % qty
		"maintain":
			return "维持 %d 份" % qty
		_:
			return "持续制作"

## 完成一次配方后推进对应工单计数（times 模式）
func _bill_progress(b, rid: String) -> void:
	for bill in b.bills:
		if str(bill.get("recipe", "")) != rid:
			continue
		if str(bill.get("mode", "forever")) == "times":
			bill["done"] = int(bill.get("done", 0)) + 1
		mark_dirty(b.id)
		return

func finish_craft(b, recipe_id: String) -> void:
	# 原料已在建筑库存（备料阶段送达），结算产出
	var r: Dictionary = Defs.RECIPES.get(recipe_id, {})
	if r.is_empty():
		return
	for k in r["in"]:
		var use: int = mini(int(r["in"][k]), int(b.inv.get(k, 0)))
		b.inv[k] = int(b.inv.get(k, 0)) - use
		if int(b.inv[k]) <= 0:
			b.inv.erase(k)
	for k in r["out"]:
		b.inv[k] = int(b.inv.get(k, 0)) + int(r["out"][k])
	_bill_progress(b, recipe_id)
	if r.has("mood"):
		apply_mood_all(str(r.mood[0]), float(r.mood[1]), float(r.mood[2]))
	if recipe_id == "clothes":
		stats["clothes_n"] = int(stats.get("clothes_n", 0)) + 1
	push_event("%s 完成：%s。" % [Defs.BUILDINGS[b.def_id].name, r.name], "info", false)

func finish_bury(p, corpse, grave) -> void:
	if is_instance_valid(corpse) and entities.has(corpse.id):
		remove_entity(corpse)
	grave.used = true
	apply_mood_all(Defs.BURIED_MOOD, 6.0, 1.0)
	push_event("%s 被安葬了。愿他安息。" % str(p.get_meta("bury_name", "逝者")), "info", false)

func finish_train(p, dummy) -> void:
	var sk: String = p.get_meta("train_skill", "melee")
	var lv: int = p.skill(sk)
	if lv < 10:
		p.skills[sk] = lv + 1
		if lv + 1 >= 8:
			push_event("%s 的%s练到了 %d 级。" % [p.display_name(), Defs.SKILL_NAMES[sk], lv + 1], "info", false)

func finish_deconstruct(b) -> void:
	if b.state == "ok":
		for k in Defs.BUILDINGS[b.def_id].cost:
			var back: int = int(ceil(float(Defs.BUILDINGS[b.def_id].cost[k]) * 0.5))
			if back > 0:
				add_item(k, back, b.cell)
	for id in b.inv:
		if int(b.inv[id]) > 0:
			add_item(id, int(b.inv[id]), b.cell)
	# 拆餐桌时坐在上面的殖民者换个地方继续吃
	if bool(Defs.BUILDINGS.get(b.def_id, {}).get("dine", false)) and not b.users.is_empty():
		var near_t: Vector2i = find_nearby_passable(b.cell, 2)
		for uid in b.users.duplicate():
			var dp = entities.get(int(uid))
			if dp != null and int(dp.table_id) == int(b.id) \
					and not dp.job.is_empty() and str(dp.job.type) == "eat":
				dp.table_id = 0
				dp.job.table = 0
				if near_t != Vector2i(-1, -1) and dp.cell == b.cell:
					dp.cell = near_t
					dp.pos = Vector2(near_t) + Vector2(0.5, 0.5)
					dp.rpos = dp.pos
					dp.path.clear()
		b.users.clear()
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
	release_table_seat(p)
	# 微任务（聊天/消遣）不在任务板上：无需清理
	if str(job.get("type", "")) in ["chat", "recreate"]:
		return
	if jobs_target_removed(job):
		return
	if job.has("id") and board.jobs.has(job.id):
		board.jobs.erase(job.id)

func jobs_target_removed(_job) -> bool:
	return false

func release_job(p) -> void:
	release_table_seat(p)
	var job: Dictionary = p.job
	if job.is_empty():
		return
	# 微任务不在任务板上：无认领需要释放
	if str(job.get("type", "")) in ["chat", "recreate"]:
		return
	if job.has("id") and board.jobs.has(job.id):
		var j: Dictionary = board.jobs[job.id]
		if int(j.get("claimed", 0)) == p.id:
			j.claimed = 0

func job_valid(p, job: Dictionary) -> bool:
	if job.is_empty():
		return false
	match job.type:
		"chat":
			# 交谈对象还在且能对话：任务有效
			var ct = entities.get(int(job.get("target", 0)))
			return ct != null and ct.etype == "pawn" and not ct.dead and not ct.downed
		"recreate":
			var rb = entities.get(int(job.get("target", 0)))
			return rb != null and rb.etype == "bld" and rb.state == "ok" \
					and str(Defs.BUILDINGS[rb.def_id].get("entertain", "")) == str(job.get("kind", ""))
		"eat":
			# 手里端着饭（取餐后/搬运工拿的是口粮）：任务始终有效
			if p != null and not p.carried.is_empty() \
					and str(p.job.get("stage", "")) in ["table", "eat"] \
					and str(p.carried[0]) == str(job.get("item", p.carried[0])):
				return true
			var eid := int(job.target)
			# 预约的餐桌没了：任务仍有效（就地站着吃），座位会在取食时重新结算
			if eid >= 0:
				return entities.has(eid)
			var b = entities.get(-eid)  # 建筑库存食物
			return b != null and b.etype == "bld" and int(b.inv.get(job.item, 0)) > 0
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
		"clear_bush":
			var cb = entities.get(job.target)
			return cb != null and cb.etype == "item" \
					and (str(cb.item_id) == "_berry_bush" or str(cb.item_id) == "_herb_bush") \
					and clear_bush_des.has(cb.cell)
		"firefight":
			var fc: Vector2i = Vector2i(int(job.cell[0]), int(job.cell[1]))
			return fires.has(fc)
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
		"tame":
			var ta = entities.get(job.target)
			return tame_des.has(job.target) and ta != null and ta.etype == "animal" \
					and not bool(ta.domestic)
		"slaughter":
			var sl = entities.get(job.target)
			return slaughter_des.has(job.target) and sl != null and sl.etype == "animal" \
					and bool(sl.domestic)
		"fish":
			var fc: Vector2i = Vector2i(int(job.cell[0]), int(job.cell[1]))
			return fish_des.has(fc) and tech_done("s_fish") \
					and t >= int(fish_cd.get(fc, 0))
		"rescue":
			var rp = entities.get(job.target)
			return rp != null and rp.etype == "pawn" and rp.downed and not rp.dead
		"tend":
			var tp2 = entities.get(job.target)
			return tp2 != null and tp2.etype == "pawn" and not tp2.dead \
					and float(tp2.hp) < float(tp2.max_hp) * 0.75 and int(tp2.tended_until) <= t
		"bury":
			# 尸体被背起后已从世界移除：此时只要坟墓可用即有效
			if p != null and not p.carried.is_empty() and str(p.carried[0]) == "corpse_human":
				var g2 = entities.get(int(job.grave))
				return g2 != null and g2.etype == "bld" and g2.state == "ok" and not g2.used
			var c = entities.get(job.target)
			return c != null and c.etype == "item" and str(c.item_id) == "corpse_human" \
					and entities.has(int(job.grave)) and entities[int(job.grave)].etype == "bld" \
					and entities[int(job.grave)].state == "ok" and not entities[int(job.grave)].used
		"train":
			var d3 = entities.get(job.target)
			return d3 != null and d3.etype == "bld" and d3.state == "ok" \
					and bool(Defs.BUILDINGS[d3.def_id].get("train", false))
		"research":
			var tb = entities.get(job.target)
			return tb != null and tb.etype == "bld" and tb.state == "ok" \
					and bool(Defs.BUILDINGS[tb.def_id].get("research", false)) \
					and research_target != "" and tech_available(research_target)
		"craft":
			var cb = entities.get(job.target)
			if cb == null or cb.etype != "bld" or cb.state != "ok":
				return false
			var rid: String = str(job.get("recipe", ""))
			var r: Dictionary = Defs.RECIPES.get(rid, {})
			return not r.is_empty() and str(r.get("bld", "")) == str(cb.def_id) \
					and tech_done(str(Defs.RECIPE_TECH.get(rid, "")))
		"haul_inv":
			var s2 = entities.get(job.target)
			if s2 == null or s2.etype != "bld" or s2.state != "ok":
				return false
			if p != null and not p.carried.is_empty():
				return str(p.carried[0]) == str(job.item)
			return int(s2.inv.get(job.item, 0)) > 0
	return false

# ---------------------------------------------------------------- 主循环
## 每 tick 的人物/动物实体清单（tick 开头收集，供邻近查询等高频调用复用，
## 避免每次都遍历包含数千植被的 entities 全表）。
## tick_list_t 记录清单所属 tick：只有当前 tick 内（或tick刚收集后）才可信，
## tick 之外（测试直调等场景）回退全表扫描保证正确性。
var tick_pawns: Array = []
var tick_animals: Array = []
var tick_list_t := -1

func _pawns_fresh() -> bool:
	return tick_list_t == t and not tick_pawns.is_empty()

func _animals_fresh() -> bool:
	return tick_list_t == t and not tick_animals.is_empty()

func tick() -> void:
	t += 1
	tick_list_t = t
	# 兜底：外部（测试/事件脚本）若绕过 spawn_* 直接写入 entities，这里自动重建一次索引
	if indexed_count != entities.size():
		_reindex_all()
	# 分类索引快照：不再每 tick 遍历 5,000 个实体（其中 4,000+ 是静态植被）
	tick_pawns = pawn_list.duplicate()
	tick_animals = animal_list.duplicate()
	for p in tick_pawns:
		if not p.dead:
			PawnAI.tick(self, p)
			p.job_label = _pawn_label(p)
	for a in tick_animals:
		AnimalAI.tick(self, a)
	if t % 10 == 0:
		_slow_tick()
	if not fx.is_empty():
		# 防止特效无限累积（渲染层实时消费）
		if fx.size() > 60:
			fx = fx.slice(fx.size() - 60)

## 权威端的人物状态文案（客户端由 net_dict 同步，单机/主机由此维护）
func _pawn_label(p) -> String:
	if p.sleeping:
		return "睡觉中"
	if p.downed:
		return "倒地"
	if p.breaking:
		return "精神崩溃……"
	if not p.job.is_empty():
		var jt: String = str(p.job.get("type", ""))
		if jt == "craft":
			jt = "craft_" + str(p.job.get("recipe", ""))
		return str(Defs.JOB_LABELS.get(jt, "忙碌"))
	return ""

func _slow_tick() -> void:
	# 作物生长：季节基准（旱0.75/雨1.15/风暴1.0）×雨天1.25；
	# 研究「灌溉」后临水农田再加速25%，且旱季不受减产影响（生长抬回正常）
	var sdef: Dictionary = Defs.SEASONS[season]
	for c in farm_zones:
		var z: Dictionary = farm_zones[c]
		if z.sown and z.crop != "":
			var days: float = float(Defs.CROPS[z.crop].days)
			var mul: float = float(sdef.growth)
			if weather == "rain":
				mul *= 1.25
			var irrigated := false
			if tech_done("f_irrig") and _is_irrigated(c):
				mul *= 1.25
				irrigated = true
			if season == "dry" and irrigated:
				mul = maxf(mul, 1.0)
			z.g = minf(1.0, float(z.g) + 1.0 / (days * DAY_TICKS) * 10.0 * mul)
	_tick_fires()
	_tick_animals()
	# 浆果灌木再生与尸体腐烂（_slow_tick 每 10 tick 一次，故每次推进 10.0，
	# 否则实际耗时会比设计慢 10 倍）。只遍历灌木/尸体小集合，不再扫全图物品表。
	var rotten: Array = []
	for bid in bush_ids:
		var e = entities.get(int(bid))
		if e == null or e.has_berries:
			continue
		e.regrow += 10.0
		if e.regrow > DAY_TICKS * 1.2:
			e.has_berries = true
			e.regrow = 0.0
			mark_dirty(e.id)
			flora_changed.append([e.cell, str(e.item_id)])
	for cid in corpse_ids:
		var e2 = entities.get(int(cid))
		if e2 == null:
			continue
		e2.rot += 10.0
		if e2.rot > DAY_TICKS * 2.0:
			rotten.append(e2)
	# 食物腐败与保鲜：生肉/炖菜很快变质，熏肉与玉米耐放；阴凉封闭储藏室减半
	var spoiled: Array = []
	var dry: bool = season == "dry"
	var per_tick: float = 10.0 / float(DAY_TICKS)
	var cellar_cache := {}
	for gid in ground_item_ids:
		var fe = entities.get(int(gid))
		if fe == null or fe.fresh <= 0.0:
			continue
		if not Defs.ITEMS.get(str(fe.item_id), {}).has("shelf"):
			continue
		var mult: float = 1.3 if dry else 1.0
		if not cellar_cache.has(fe.cell):
			cellar_cache[fe.cell] = is_cellar(fe.cell)
		if bool(cellar_cache[fe.cell]):
			mult *= 0.5
		fe.fresh -= per_tick * mult
		mark_dirty(fe.id)
		if fe.fresh <= 0.0:
			spoiled.append(fe)
	for fe2 in spoiled:
		spoil_item(fe2)
	if not spoiled.is_empty():
		push_event("有 %d 堆食物腐坏了……（熏制或阴凉封闭储藏室可减缓腐败）" % spoiled.size(),
			"warn", false)
	for e in rotten:
		remove_entity(e)
	Director.tick(self)
	board.rescan()
	_tick_milestones()
	_tick_advisors()
	_tick_win()

## 野火蔓延：火借风势向相邻树木扩散；雨天全部扑灭；火中之人受伤
func _tick_fires() -> void:
	if fires.is_empty():
		return
	if weather == "rain":
		if not fires.is_empty():
			fires.clear()
			fires_dirty = true
			push_event("一场大雨浇灭了野火。", "info", false)
		return
	var burnt: Array = []
	for c in fires.keys():
		fires[c] = int(fires[c]) - 10
		push_fx({"k": "flash", "a": Vector2(c) + Vector2(0.5, 0.5)})
		# 火格上的殖民者被灼伤
		for pid in colonists:
			var p = entities.get(pid)
			if p != null and not p.dead and p.cell == c:
				apply_damage(p, 6.0, null)
		# 向相邻树木蔓延
		for d in PF.DIRS:
			var n: Vector2i = c + d
			if fires.has(n):
				continue
			if item_index.has(n) and item_index[n].has("_tree") \
					and block_cell.get(n, 0) == item_index[n]["_tree"].id \
					and rng.randf() < 0.35:
				fires[n] = int(DAY_TICKS * 0.8)
				fires_dirty = true
		if int(fires[c]) <= 0:
			burnt.append(c)
	for c in burnt:
		fires.erase(c)
		fires_dirty = true
		var tr = item_index.get(c, {}).get("_tree")
		if tr != null:
			remove_entity(tr)
			push_event("野火烧毁了一片林地。", "info", false)

## 家畜成长/产出/繁殖（并入 slow tick）
func _tick_animals() -> void:
	var domestic_count := {}
	for e in animal_list:
		# 幼崽成长
		var adult_at := float(DAY_TICKS) * 2.5
		if float(e.age) < adult_at:
			e.age = float(e.age) + 10.0
			continue
		if not e.domestic:
			continue
		domestic_count[e.species] = int(domestic_count.get(e.species, 0)) + 1
		# 周期产出（火鸡下蛋/鹿产皮）
		var out_d: Dictionary = Defs.ANIMAL_OUTPUT.get(e.species, {})
		if not out_d.is_empty() and t >= int(e.prod_at):
			add_item(str(out_d.item), int(out_d.n), e.cell)
			e.prod_at = t + int(DAY_TICKS * float(out_d.days)) \
					+ rng.randi_range(0, int(DAY_TICKS * 0.3))
	# 繁殖：同种成年家畜≥2、总数未超围栏容量时定期添丁
	var cap: int = clampi(pasture_zones.size() / 3, 2, 12)
	for sp in domestic_count:
		if int(domestic_count[sp]) < 2 or int(domestic_count[sp]) >= cap:
			continue
		var key: String = str(sp)
		if t < int(breed_at.get(key, 0)):
			continue
		breed_at[key] = t + int(DAY_TICKS * float(Defs.ANIMAL_BREED_DAYS.get(sp, 3.0)))
		var parents: Array = []
		for e in animal_list:
			if e.species == sp and e.domestic \
					and float(e.age) >= float(DAY_TICKS) * 2.5:
				parents.append(e)
		if parents.size() < 2:
			continue
		var parent = parents[rng.randi_range(0, parents.size() - 1)]
		var c: Vector2i = find_nearby_passable(parent.cell, 2)
		if c == Vector2i(-1, -1):
			continue
		var baby = spawn_animal(sp, c)
		if baby != null:
			baby.domestic = true
			baby.age = 0.0
			baby.pen = parent.pen
			baby.prod_at = t + int(DAY_TICKS * 4.0)

## 农田是否临水（灌溉加成判定；不含自身）
func _is_irrigated(c: Vector2i) -> bool:
	for d in PF.DIRS:
		var n: Vector2i = c + d
		if in_bounds(n) and terrain[idx(n)] == Defs.T_WATER:
			return true
	return false

# ---------------------------------------------------------------- 指令（权威端）
func exec_op(cmd: Dictionary) -> void:
	var op: String = cmd.get("op", "")
	match op:
		"build":
			var bdef: Dictionary = Defs.BUILDINGS.get(cmd.get("def", ""), {})
			if not tech_done(str(bdef.get("tech", ""))):
				push_event("尚未研究「%s」，无法建造 %s。" % [Defs.RESEARCH[bdef.tech].name, bdef.name], "danger", false)
				return
			for c in cmd.cells:
				var cell := Vector2i(int(c[0]), int(c[1]))
				if not can_build_at(cell, str(cmd.get("def", ""))):
					continue
				var is_floor_new: bool = bool(bdef.get("floor", false))
				if is_floor_new:
					# 重铺地板：替换该格旧地板；普通建筑保留（地板铺在建筑下方）
					var old_f = floor_at(cell)
					if old_f != null:
						remove_entity(old_f)
				else:
					# 覆盖旧建筑（地板独立成层，不在这里删除）
					var old_b = bld_at(cell)
					if old_b != null:
						remove_entity(old_b)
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
					stock_cfg.erase(cell2)
		"stock_cfg":
			# 储物区过滤与优先级：设置作用于与点击格连通的整片储物区
			var scell := Vector2i(int(cmd.cell[0]), int(cmd.cell[1]))
			if stock_zones.has(scell):
				var region: Array = stock_region(scell)
				var cats: Array = cmd.get("cats", [])
				var pri: int = clampi(int(cmd.get("pri", 2)), 1, 4)
				for rc in region:
					stock_cfg[rc] = {"cats": cats.duplicate(), "pri": pri}
				push_event("储物区设置已更新（%d 格）" % region.size(), "info", false)
		"zone_farm":
			var crop_id: String = str(cmd.get("crop", "corn"))
			if not Defs.CROPS.has(crop_id) or not tech_done(str(Defs.CROPS[crop_id].get("tech", ""))):
				push_event("尚未研究该作物的种植方法。", "danger", false)
				return
			for c in cmd.cells:
				var cell3 := Vector2i(int(c[0]), int(c[1]))
				if not in_bounds(cell3):
					continue
				if bool(cmd.on):
					if terrain_passable(cell3) and not bld_cell.has(cell3):
						stock_zones.erase(cell3)
						pasture_zones.erase(cell3)
						farm_zones[cell3] = {"crop": crop_id, "g": 0.0, "sown": false}
				else:
					farm_zones.erase(cell3)
		"zone_pasture":
			for c in cmd.cells:
				var cell8 := Vector2i(int(c[0]), int(c[1]))
				if not in_bounds(cell8):
					continue
				if bool(cmd.on):
					if terrain_passable(cell8) and not bld_cell.has(cell8):
						farm_zones.erase(cell8)
						stock_zones.erase(cell8)
						pasture_zones[cell8] = true
				else:
					pasture_zones.erase(cell8)
					# 围栏被清：家畜把营地当活动中心
					for e in entities.values():
						if e.etype == "animal" and e.domestic and e.pen == cell8:
							e.pen = home
		"tame":
			var tid := int(cmd.id)
			if bool(cmd.on) and entities.has(tid) and entities[tid].etype == "animal":
				tame_des[tid] = true
				hunt_des.erase(tid)  # 驯化与狩猎互斥
			else:
				tame_des.erase(tid)
		"slaughter":
			var sid := int(cmd.id)
			var sa = entities.get(sid)
			if bool(cmd.on) and sa != null and sa.etype == "animal" and bool(sa.domestic):
				slaughter_des[sid] = true
				tame_des.erase(sid)
			else:
				slaughter_des.erase(sid)
		"fish":
			if not tech_done("s_fish"):
				push_event("尚未研究「捕鱼」。", "danger", false)
				return
			for c in cmd.cells:
				var cell9 := Vector2i(int(c[0]), int(c[1]))
				if not in_bounds(cell9):
					continue
				if bool(cmd.on):
					if terrain[idx(cell9)] == Defs.T_WATER:
						fish_des[cell9] = true
				else:
					fish_des.erase(cell9)
		"set_research":
			set_research_target(str(cmd.get("tech", "")))
		"chop":
			for c in cmd.cells:
				var cell4 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if block_cell.has(cell4) and entities.has(block_cell[cell4]) \
							and entities[block_cell[cell4]].item_id == "_tree":
						chop_des[cell4] = true
				else:
					chop_des.erase(cell4)
		"forage":
			# 标记/取消采集浆果·草药灌木（灌木不阻挡，查 item_index）；与清除互斥
			for c in cmd.cells:
				var cell7 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if item_index.has(cell7) \
							and (item_index[cell7].has("_berry_bush") or item_index[cell7].has("_herb_bush")):
						forage_des[cell7] = true
						clear_bush_des.erase(cell7)
				else:
					forage_des.erase(cell7)
		"clear_bush":
			# 清除灌木（挖掉不保留）：与采集标记互斥
			for c in cmd.cells:
				var cellc := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if item_index.has(cellc) \
							and (item_index[cellc].has("_berry_bush") or item_index[cellc].has("_herb_bush")):
						clear_bush_des[cellc] = true
						forage_des.erase(cellc)
				else:
					clear_bush_des.erase(cellc)
		"mine":
			for c in cmd.cells:
				var cell5 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if not block_cell.has(cell5) or not entities.has(block_cell[cell5]):
						continue
					var boulder = entities[block_cell[cell5]]
					if not (str(boulder.item_id) in ["_boulder", "_boulder_iron", "_boulder_gold"]):
						continue
					# 铁矿脉需要「铁器」科技：未研究时不允许标记开采
					if str(boulder.item_id) == "_boulder_iron" and not tech_done("i_iron"):
						push_event("尚未研究「铁器」，无法开采铁矿脉。", "danger", false)
						continue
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
				# 0 = 禁用该类工作（其余 1 最优先 → 4 最低）
				p.priorities[cmd.work] = clampi(int(cmd.v), 0, 4)
		"bill_add":
			var bld_add = entities.get(int(cmd.get("bld", 0)))
			if bld_add != null and bld_add.etype == "bld":
				var rid_add := str(cmd.get("recipe", ""))
				if recipes_for_bld(bld_add.def_id).has(rid_add):
					var qty_add: int = clampi(int(cmd.get("qty", 1)), 1, 99)
					bld_add.bills.append({"recipe": rid_add,
						"mode": str(cmd.get("mode", "forever")),
						"qty": qty_add, "done": 0, "paused": false})
					mark_dirty(bld_add.id)
					push_event("工单已添加：%s（%s）" % [bill_name(rid_add), bill_mode_text(rid_add, cmd.get("mode", "forever"), qty_add)], "info", false)
		"bill_del":
			var bld_del = entities.get(int(cmd.get("bld", 0)))
			if bld_del != null and bld_del.etype == "bld":
				var i_del := int(cmd.get("idx", -1))
				if i_del >= 0 and i_del < bld_del.bills.size():
					bld_del.bills.remove_at(i_del)
					mark_dirty(bld_del.id)
		"bill_set":
			var bld_set = entities.get(int(cmd.get("bld", 0)))
			if bld_set != null and bld_set.etype == "bld":
				var i_set := int(cmd.get("idx", -1))
				if i_set >= 0 and i_set < bld_set.bills.size():
					var b_set: Dictionary = bld_set.bills[i_set]
					if cmd.has("mode"):
						b_set["mode"] = str(cmd.mode)
						b_set["done"] = 0
					if cmd.has("qty"):
						b_set["qty"] = clampi(int(cmd.qty), 1, 99)
					if cmd.has("paused"):
						b_set["paused"] = bool(cmd.paused)
					mark_dirty(bld_set.id)
		"bill_move":
			var bld_mv = entities.get(int(cmd.get("bld", 0)))
			if bld_mv != null and bld_mv.etype == "bld":
				var i_mv := int(cmd.get("idx", -1))
				var dir_mv: int = 1 if int(cmd.get("dir", 1)) > 0 else -1
				var j_mv: int = i_mv + dir_mv
				if i_mv >= 0 and i_mv < bld_mv.bills.size() and j_mv >= 0 and j_mv < bld_mv.bills.size():
					var tmp = bld_mv.bills[i_mv]
					bld_mv.bills[i_mv] = bld_mv.bills[j_mv]
					bld_mv.bills[j_mv] = tmp
					mark_dirty(bld_mv.id)
		"assign_bed":
			# 床位认领：每张床对应一人（bed=0 表示改回自动认领）
			var pab = entities.get(int(cmd.pawn))
			if pab != null and pab.etype == "pawn" and pab.faction == 0 and not pab.dead:
				var bid := int(cmd.bed)
				if bid == 0:
					release_bed(pab)
				elif entities.has(bid):
					var b8 = entities[bid]
					if b8.etype == "bld" and b8.state == "ok" \
							and bool(Defs.BUILDINGS[b8.def_id].get("bed", false)):
						# 该床若已认领给他人，先解除对方认领
						if int(b8.bed_owner) != 0 and int(b8.bed_owner) != int(pab.id) \
								and entities.has(int(b8.bed_owner)) \
								and int(entities[b8.bed_owner].bed_id) == int(b8.id):
							entities[b8.bed_owner].bed_id = 0
						release_bed(pab)
						b8.bed_owner = pab.id
						pab.bed_id = bid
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
		"depart":
			# 自由沙盒中启程回国：结算通关（仅信标点燃后可用）
			if won and not over:
				over = true
				push_event("殖民者们收拾行装，随帝国的远征军踏上归途——这段传奇，将被人传颂。", "info")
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
		"bury_here":
			# 玩家手动指定尸体→坟墓（殖民者会自动接手安葬任务）
			var corpse_id := int(cmd.corpse)
			var grave_id := int(cmd.grave)
			if entities.has(corpse_id) and entities.has(grave_id) \
					and entities[corpse_id].item_id == "corpse_human" \
					and entities[grave_id].etype == "bld" and not entities[grave_id].used:
				var has_job := false
				for j in board.jobs.values():
					if str(j.type) == "bury" and int(j.target) == corpse_id:
						has_job = true
						break
				if not has_job:
					var ccell: Vector2i = entities[corpse_id].cell
					board.jobs[board.next_id] = {"id": board.next_id, "type": "bury", "target": corpse_id,
						"cell": [ccell.x, ccell.y], "claimed": 0, "grave": grave_id,
						"who": str(entities[corpse_id].get_meta("who", "逝者"))}
					board.next_id += 1

func _wake_pawn(p) -> void:
	if p.sleeping:
		p.sleeping = false
		# 征召惊醒只清占用，认领关系保留
		if p.bed_id != 0 and entities.has(p.bed_id):
			entities[p.bed_id].bed_user = 0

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

func can_build_at(c: Vector2i, def_id := "") -> bool:
	if not in_bounds(c) or not terrain_passable(c):
		return false
	var is_floor_new: bool = bool(Defs.BUILDINGS.get(def_id, {}).get("floor", false))
	if bld_cell.has(c):
		# 已有建筑占格：只有「铺地板」可以继续（地板铺在建筑下方）
		return is_floor_new
	if block_cell.has(c):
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
	var scfg: Array = []
	for c in stock_cfg:
		var cf: Dictionary = stock_cfg[c]
		scfg.append([c.x, c.y, cf.get("cats", []), int(cf.get("pri", 2))])
	var past: Array = []
	for c in pasture_zones:
		past.append([c.x, c.y])
	var fishes: Array = []
	for c in fish_des:
		fishes.append([c.x, c.y])
	var fcd: Array = []
	for c in fish_cd:
		fcd.append([c.x, c.y, int(fish_cd[c])])
	var fired: Array = []
	for c in fires:
		fired.append([c.x, c.y, int(fires[c])])
	var tames: Array = []
	for id in tame_des:
		tames.append(id)
	var slaughters: Array = []
	for id in slaughter_des:
		slaughters.append(id)
	var chop: Array = []
	for c in chop_des:
		chop.append([c.x, c.y])
	var mine: Array = []
	for c in mine_des:
		mine.append([c.x, c.y])
	var forage: Array = []
	for c in forage_des:
		forage.append([c.x, c.y])
	var cbush: Array = []
	for c in clear_bush_des:
		cbush.append([c.x, c.y])
	var hunt: Array = []
	for id in hunt_des:
		hunt.append(id)
	var decon: Array = []
	for id in decon_des:
		decon.append(id)
	# 餐桌占用座位随存档/快照保留
	var table_users: Array = []
	for e in entities.values():
		if e.etype == "bld" and not e.users.is_empty():
			table_users.append([e.id, e.users.duplicate()])
	return {
		"v": 1, "sv": seed_v, "sz": [size.x, size.y], "t": t, "sp": speed,
		"ter": rle, "home": [home.x, home.y], "nid": next_id,
		"col": colonists, "gov": governor.id if governor != null else 0,
		"ents": ents,
		"stock": stock, "scfg": scfg, "farm": farm, "chop": chop, "mine": mine,
		"forage": forage, "cbush": cbush,
		"hunt": hunt, "decon": decon, "tu": table_users,
		"pz": past, "fs": fishes, "fcd": fcd, "fr": fired,
		"td": tames, "sd": slaughters, "ba": breed_at,
		"dir": director, "log": events_log.slice(maxi(0, events_log.size() - 40)),
		"evseq": ev_seq, "over": over, "we": weather, "wu": weather_until,
		"se": season, "su": season_until,
		"rprog": research_prog, "rdone": research_done, "rtgt": research_target,
		"msi": milestone_idx, "st": stats,
		"wn": won, "wat": win_at, "haz": hazards,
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
				e = AnimalC.from_dict(ed)
			"item":
				e = ItemC.from_dict(ed)
			"bld":
				e = BldC.from_dict(ed)
		if e != null:
			w.entities[e.id] = e
			if e.etype == "bld":
				if bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
					w.floor_cell[e.cell] = e.id
				else:
					w.bld_cell[e.cell] = e.id
			elif e.etype == "item":
				if not w.item_index.has(e.cell):
					w.item_index[e.cell] = {}
				w.item_index[e.cell][e.item_id] = e
				if e.item_id in ["_tree", "_boulder", "_boulder_gold", "_boulder_iron"]:
					w.block_cell[e.cell] = e.id
			elif e.etype == "pawn" and e.faction == 0:
				w.colonists.append(e.id)
				if bool(e.governor):
					w.governor = e
	# 重建分类/渲染索引（必须早于目标链与各类查询，否则 bld_list 为空会误判进度）
	for e0 in w.entities.values():
		w._track_entity(e0)
		if e0.etype == "item" and w._is_static_flora(str(e0.item_id)):
			continue
		w.dynamic_ids[e0.id] = true
	for c in d.stock:
		w.stock_zones[Vector2i(int(c[0]), int(c[1]))] = true
	for c in d.get("scfg", []):
		w.stock_cfg[Vector2i(int(c[0]), int(c[1]))] = {
			"cats": (c[2] as Array).duplicate(), "pri": int(c[3])}
	for c in d.get("pz", []):
		w.pasture_zones[Vector2i(int(c[0]), int(c[1]))] = true
	for c in d.get("fs", []):
		w.fish_des[Vector2i(int(c[0]), int(c[1]))] = true
	for c in d.get("fcd", []):
		w.fish_cd[Vector2i(int(c[0]), int(c[1]))] = int(c[2])
	for c in d.get("fr", []):
		w.fires[Vector2i(int(c[0]), int(c[1]))] = int(c[2])
	for id in d.get("td", []):
		w.tame_des[int(id)] = true
	for id in d.get("sd", []):
		w.slaughter_des[int(id)] = true
	for sp in d.get("ba", {}):
		w.breed_at[str(sp)] = int(d.ba[sp])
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
	for c in d.get("forage", []):
		w.forage_des[Vector2i(int(c[0]), int(c[1]))] = true
	for c in d.get("cbush", []):
		w.clear_bush_des[Vector2i(int(c[0]), int(c[1]))] = true
	for id in d.hunt:
		w.hunt_des[int(id)] = true
	for id in d.decon:
		w.decon_des[int(id)] = true
	# 恢复餐桌占用（丢弃已不存在的使用者，防旧档残留）
	for pair in d.get("tu", []):
		var tb = w.entities.get(int(pair[0]))
		if tb != null and tb.etype == "bld":
			for uid in pair[1]:
				if w.entities.has(int(uid)) and w.entities[int(uid)].etype == "pawn":
					if not tb.users.has(int(uid)):
						tb.users.append(int(uid))
					if w.entities[int(uid)].table_id != int(tb.id):
						w.entities[int(uid)].table_id = int(tb.id)
	w.director = d.get("dir", {}).duplicate(true)
	w.events_log = d.get("log", []).duplicate(true)
	w.ev_seq = int(d.get("evseq", 0))
	w.weather = str(d.get("we", "clear"))
	w.weather_until = int(d.get("wu", 0))
	w.season = str(d.get("se", "dry"))
	w.season_until = int(d.get("su", int(w.DAY_TICKS * float(Defs.SEASONS["dry"].days))))
	# 科技研究（旧档缺键时保持空状态）
	w.research_prog = d.get("rprog", {}).duplicate(true)
	w.research_done = d.get("rdone", []).duplicate(true)
	w.research_target = str(d.get("rtgt", ""))
	if w.research_target != "" and not w.tech_available(w.research_target):
		w.research_target = ""
	# 目标链与统计（旧档缺键时从零开始，但快进已满足的目标会在下个周期立即结算）
	w.milestone_idx = clampi(int(d.get("msi", 0)), 0, MILESTONES.size())
	w.stats = d.get("st", {"raiders_slain": 0, "fun_n": 0, "clothes_n": 0}).duplicate(true)
	w.won = bool(d.get("wn", false))
	w.win_at = int(d.get("wat", 0))
	w.hazards = bool(d.get("haz", true))
	# 旧档升级：已满足的目标静默快进（不广播），避免读档瞬间刷屏
	if not d.has("msi"):
		while w.milestone_idx < MILESTONES.size() \
				and w._ms_check(str(MILESTONES[w.milestone_idx].id)):
			w.milestone_idx += 1
	# 兼容旧存档：清掉当年被误加进阻挡表的灌木，并补齐物品索引
	for c in w.block_cell.keys():
		var be = w.entities.get(w.block_cell[c])
		if be != null and be.etype == "item" \
				and be.item_id in ["_berry_bush", "_herb_bush"]:
			w.block_cell.erase(c)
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

## 储物区过滤配置的紧凑序列化
func net_scfg() -> Array:
	var out: Array = []
	for c in stock_cfg:
		var cf: Dictionary = stock_cfg[c]
		out.append([c.x, c.y, cf.get("cats", []), int(cf.get("pri", 2))])
	return out

## 生成增量包：始终发送动态实体（人物/动物/建筑，通常 <200 个）+ 本周期脏物品/植被
## + 删除列表 + 区域/科技/事件 + 独立特效队列；每 600 tick（约 60 秒）做一次全量纠偏，
## 低频兜底漏标造成的客户端幽灵状态，同时避免 10 秒一次几十万字节的全量包。
func delta_dict(since_ev: int) -> Dictionary:
	var full: bool = t - net_full_t >= 600
	if full:
		net_full_t = t
	var ents: Array = []
	for e in entities.values():
		var et: String = str(e.etype)
		# 静态植被/物资仅在变更或全量纠偏时打包（3,700+ 常量实体不再每 0.25 秒全量重发）
		if et != "pawn" and et != "animal" and et != "bld" and not full and not dirty_ids.has(e.id):
			continue
		# 新实体首包带全字段，之后只发变化字段（包体压缩一半）
		ents.append(e.net_dict(full or new_net_ids.has(e.id)))
	var d := {
		"t": t, "sp": speed, "ov": over, "we": weather, "se": season,
		"ents": ents, "del": removed_ids.duplicate(),
		"stock": net_cells(stock_zones), "scfg": net_scfg(), "farm": net_farm(),
		"pz": net_cells(pasture_zones), "fs": net_cells(fish_des),
		"td": tame_des.keys(), "sd": slaughter_des.keys(),
		"chop": net_cells(chop_des), "mine": net_cells(mine_des),
		"forage": net_cells(forage_des), "cbush": net_cells(clear_bush_des),
		"hunt": hunt_des.keys(), "decon": decon_des.keys(),
		"ev": events_since(since_ev), "fx": net_fx.duplicate(true),
		"home": [home.x, home.y],
		"rprog": research_prog.duplicate(), "rdone": research_done.duplicate(),
		"rtgt": research_target,
		"msi": milestone_idx, "st": stats.duplicate(),
		"wn": won, "wat": win_at,
	}
	# 野火只在集合变化时同步（只发格子坐标，客户端仅渲染火层）
	if fires_dirty:
		var fired: Array = []
		for c in fires:
			fired.append([c.x, c.y])
		d["fr"] = fired
	return d

## 权威端广播成功后清空本周期待同步队列（必须在 delta_dict 之后调用）
func net_ack() -> void:
	dirty_ids.clear()
	new_net_ids.clear()
	removed_ids.clear()
	net_fx.clear()
	fires_dirty = false

func events_since(since: int) -> Array:
	var out: Array = []
	for ev in events_log:
		if int(ev.seq) > since:
			out.append(ev)
	return out

## 供UI日志面板读取的最近事件
func events_recent(n: int) -> Array:
	if events_log.size() <= n:
		return events_log.duplicate()
	return events_log.slice(events_log.size() - n)

func apply_delta(d: Dictionary) -> void:
	## 客户端：应用权威增量
	t = int(d.t)
	speed = int(d.sp)
	over = bool(d.ov)
	weather = str(d.get("we", "clear"))
	season = str(d.get("se", "dry"))
	for rid in d.del:
		var old = entities.get(int(rid))
		if old != null:
			entities.erase(int(rid))
			if bld_cell.get(old.cell, 0) == int(rid):
				bld_cell.erase(old.cell)
			if floor_cell.get(old.cell, 0) == int(rid):
				floor_cell.erase(old.cell)
				_mark_astar_dirty()
			if block_cell.get(old.cell, 0) == int(rid):
				block_cell.erase(old.cell)
			if old.etype == "item" and item_index.has(old.cell) \
					and item_index[old.cell].get(old.item_id) == old:
				item_index[old.cell].erase(old.item_id)
				if item_index[old.cell].is_empty():
					item_index.erase(old.cell)
			# 人物死亡/离场：同步 colonists 与 governor，客户端列表不能留幽灵
			if old.etype == "pawn":
				colonists.erase(int(rid))
				if governor == old:
					governor = null
			# 被删实体若是餐桌/床：清掉引用它的人的占用
			if old.etype == "bld":
				for e2 in entities.values():
					if e2.etype == "pawn" and int(e2.table_id) == int(rid):
						e2.table_id = 0
					if e2.etype == "pawn" and int(e2.bed_id) == int(rid):
						e2.bed_id = 0
	for ed in d.ents:
		var id := int(ed.i)
		var e = entities.get(id)
		if e == null:
			e = _spawn_from_net(ed)
			if e == null:
				continue
			entities[id] = e
			_sync_indexes_add(e)
			# 新出现的殖民者加入名单（击杀/离场时由 del 分支移除）
			if e.etype == "pawn" and int(ed.get("fc", 0)) == 0 and not colonists.has(id):
				colonists.append(id)
		_apply_net_fields(e, ed)
	# 野火状态（仅集合变化时携带；客户端只用于渲染火层）
	if d.has("fr"):
		fires.clear()
		for fc in d.fr:
			fires[Vector2i(int(fc[0]), int(fc[1]))] = 1
		fires_dirty = false
	stock_zones.clear()
	for c in d.stock:
		stock_zones[Vector2i(int(c[0]), int(c[1]))] = true
	stock_cfg.clear()
	for c in d.get("scfg", []):
		stock_cfg[Vector2i(int(c[0]), int(c[1]))] = {
			"cats": (c[2] as Array).duplicate(), "pri": int(c[3])}
	pasture_zones.clear()
	for c in d.get("pz", []):
		pasture_zones[Vector2i(int(c[0]), int(c[1]))] = true
	fish_des.clear()
	for c in d.get("fs", []):
		fish_des[Vector2i(int(c[0]), int(c[1]))] = true
	tame_des.clear()
	for id in d.get("td", []):
		tame_des[int(id)] = true
	slaughter_des.clear()
	for id in d.get("sd", []):
		slaughter_des[int(id)] = true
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
	forage_des.clear()
	for c in d.get("forage", []):
		forage_des[Vector2i(int(c[0]), int(c[1]))] = true
	clear_bush_des.clear()
	for c in d.get("cbush", []):
		clear_bush_des[Vector2i(int(c[0]), int(c[1]))] = true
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
	render_fx.append_array(d.fx)
	if render_fx.size() > 80:
		render_fx = render_fx.slice(render_fx.size() - 80)
	# 科技研究状态（全量覆盖，体积很小）
	research_prog = d.get("rprog", {}).duplicate(true)
	research_done = d.get("rdone", []).duplicate(true)
	research_target = str(d.get("rtgt", ""))
	# 目标链与统计（客户端副本同样展示「当前目标」卡）
	milestone_idx = clampi(int(d.get("msi", 0)), 0, MILESTONES.size())
	stats = d.get("st", {"raiders_slain": 0}).duplicate(true)
	won = bool(d.get("wn", false))
	win_at = int(d.get("wat", 0))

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
			if ed.has("nm"):
				e.pname = ed.get("nm", "")
			if ed.has("ti"):
				e.title = ed.get("ti", "")
				e.governor = str(ed.ti) == "总督"
			if ed.has("gd"):
				e.gender = ed.get("gd", "m")
			if ed.has("ag"):
				e.age = int(ed.get("ag", 30))
			e.hp = float(ed.hp)
			if ed.has("mx"):
				e.max_hp = float(ed.get("mx", 100))
			e.hunger = float(ed.hu)
			e.sleep = float(ed.sl)
			e.weapon = ed.get("wp", "")
			e.drafted = bool(ed.get("dr", 0))
			e.downed = bool(ed.get("ds", 0))
			e.sleeping = bool(ed.get("sg", 0))
			if ed.has("tr"):
				e.traits = ed.get("tr", [])
			if ed.has("sk"):
				e.skills = ed.get("sk", {})
			if ed.has("pr4"):
				e.priorities = ed.get("pr4", {})
			if ed.has("ca"):
				e.carried = ed.ca
			else:
				e.carried = []
			e.job_label = ed.get("jb", "")
			e.governor = bool(e.governor) or str(e.title) == "总督"
			e.mood = float(ed.get("md", 50))
			e.breaking = bool(ed.get("bk", 0))
			e.bed_id = int(ed.get("bd", 0))
			e.carrying_pawn = int(ed.get("cp", 0))
			e.mood_buffs = []
			# 主机序列化时压缩为 [txt, val, until]，客户端必须还原为字典数组，
			# 否则信息卡按 Dictionary 读取 b.txt / b.val 会直接崩溃。
			for b in ed.get("mb", []):
				if typeof(b) == TYPE_DICTIONARY:
					e.mood_buffs.append(b.duplicate())
				elif typeof(b) == TYPE_ARRAY and b.size() >= 3:
					e.mood_buffs.append({"txt": str(b[0]), "val": float(b[1]), "until": int(b[2])})
			e.social = float(ed.get("so", 70))
			e.fun = float(ed.get("fn", 70))
			e.rels = {}
			if ed.has("rl"):
				for rpid in ed.rl:
					e.rels[int(rpid)] = float(ed.rl[rpid])
		"animal":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			if ed.has("p"):
				e.pos = Vector2(float(ed.p[0]), float(ed.p[1]))
			else:
				e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.hp = float(ed.hp)
			e.max_hp = float(ed.get("mx", e.max_hp))
			e.state = ed.get("st", "wander")
			e.species = str(ed.get("sp", e.species))
			e.domestic = bool(ed.get("dm", e.domestic))
			# 幼崽/成年与驯化进度：客户端悬停/信息卡与缩放都要显示正确
			e.age = float(ed.get("ag", e.age))
			e.tame_prog = float(ed.get("tp", e.tame_prog))
			if str(ed.get("tm", "")) != "":
				e.temper = str(ed.tm)
			elif e.domestic:
				e.temper = "docile"
		"item":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.item_id = ed.it
			e.count = int(ed.n)
			e.variant = int(ed.get("vr", e.variant))
			# 灌木结果/再生状态（采集剧情与图像切换）
			e.has_berries = int(ed.get("hb", 1)) == 1
			if ed.has("fr"):
				e.fresh = float(ed.fr) / 10.0
		"bld":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.def_id = ed.df
			e.state = "ok" if int(ed.get("bp", 0)) == 0 else "bp"
			e.hp = float(ed.hp)
			e.build_progress = float(ed.get("pr", 0)) / 100.0
			e.deconstruct = bool(ed.get("dc", 0))
			# 库存整体重建：增量里缺省的键代表已经归零，不能保留旧值
			var new_inv := {}
			if ed.has("iv"):
				for pair in ed.iv:
					if int(pair[1]) > 0:
						new_inv[str(pair[0])] = int(pair[1])
			e.inv = new_inv
			if ed.has("dl"):
				for pair2 in ed.dl:
					e.delivered[pair2[0]] = int(pair2[1])
			if ed.has("us"):
				e.used = int(ed.us) == 1
			e.bed_user = int(ed.get("bu", 0))
			e.bed_owner = int(ed.get("ow", 0))
			e.users = []
			if ed.has("tu"):
				for uid in ed.tu:
					e.users.append(int(uid))
			e.bills = []
			if ed.has("bl"):
				for bl in ed.bl:
					if bl.size() < 3:
						continue
					e.bills.append({"recipe": str(bl[0]), "mode": str(bl[1]),
						"qty": int(bl[2]), "done": int(bl[3]) if bl.size() > 3 else 0,
						"paused": (int(bl[4]) == 1) if bl.size() > 4 else false})

func _sync_indexes_add(e) -> void:
	if e.etype == "bld":
		if bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
			floor_cell[e.cell] = e.id
			floor_changed.append([e.cell, e.def_id])
			_mark_astar_dirty()
		else:
			bld_cell[e.cell] = e.id
		dynamic_ids[e.id] = true
	elif e.etype == "item":
		if not item_index.has(e.cell):
			item_index[e.cell] = {}
		item_index[e.cell][e.item_id] = e
		if e.item_id in ["_tree", "_boulder", "_boulder_gold", "_boulder_iron"]:
			block_cell[e.cell] = e.id
		if _is_static_flora(str(e.item_id)):
			flora_changed.append([e.cell, str(e.item_id)])
		else:
			dynamic_ids[e.id] = true
	elif e.etype == "pawn" or e.etype == "animal":
		dynamic_ids[e.id] = true
	_track_entity(e)
