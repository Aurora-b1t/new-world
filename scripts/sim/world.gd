extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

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
const Health := preload("res://scripts/sim/health.gd")
const Factions := preload("res://scripts/sim/factions.gd")
const Caravan := preload("res://scripts/sim/caravan.gd")
const NetDelta := preload("res://scripts/sim/world_net.gd")
const WorldIO := preload("res://scripts/sim/world_io.gd")
const WorldOps := preload("res://scripts/sim/world_ops.gd")
const WorldRooms := preload("res://scripts/sim/world_rooms.gd")
const WorldGen := preload("res://scripts/sim/world_gen.gd")
const WorldCombat := preload("res://scripts/sim/world_combat.gd")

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

## 轻量性能剖析（默认关闭，零开销分支）：tests/perf_profile.gd 打开后按阶段累计微秒。
## Phase 5 性能收债用它定位热点，也便于后续回归对比。
var perf_profile := false
var perf_acc := {}
var perf_counts := {}

var stock_zones := {}       # Vector2i -> true
var stock_cfg := {}         # Vector2i -> {"cats": Array[String], "pri": 1..4}（储物区过滤与优先级）
var farm_zones := {}        # Vector2i -> {"crop","g","sown"}
var pasture_zones := {}     # Vector2i -> true（围栏区：家畜活动/产出范围）
var activity_area := {}     # Vector2i -> true（安全区：避难时平民活动范围）
var shelter := false        # 避难模式：未征召平民只在安全区内活动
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
var ripe_bushes := {}           # 当前已结果实的灌木 id -> true（Phase 5：工单扫描只遍历这一小集）
var ripe_near_bushes := {}      # 已结果实且落在自动采收半径内的灌木（工单扫描的实际输入）
var _bush_home := Vector2i(-99999, -99999)
var corpse_ids := {}            # 尸体 id -> true
var indexed_count := 0          # 已登记索引的实体数（用于检测外部直接插入）

# 科技研究：prog 为各科技的进度（工作量），done 为已完成科技 id 列表
var research_prog := {}     # tech id -> float
var research_done: Array = []
var research_target := ""
## 生物群系与难度剧本（Phase 3 自定义开局）
var biome := "rainforest"
var difficulty := 1
## 结局标识：return/empire/serpent/free_city
var ending_id := ""
## 每日统计快照（Phase 4 统计图表）：[{d,pop,food,mood,wealth,wood,stone,iron,gold}]
var history: Array = []
## 多派系外交（Phase 3）：派系 id -> 好感度 -100..100；是否已接触
var faction_rel := {}
var factions_met := {}
## 世界大地图远征商队（Phase 3）：进行中的远征 [{id,dest,members,cargo,depart_t,arrive_t,return_t,phase}]
var caravans: Array = []
var next_caravan_id := 1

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
	activity_area.clear()
	shelter = false
	faction_rel.clear()
	factions_met.clear()
	caravans.clear()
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

## 生成整张地图（实现见 world_gen.gd）
func generate(p_seed: int) -> void:
	WorldGen.generate(self, p_seed)

## 双线性插值噪声（实现见 world_gen.gd）
func _noise_field(p_seed: int, grid_n: int) -> Array:
	return WorldGen._noise_field(self, p_seed, grid_n)

## 不规则斑块地形（实现见 world_gen.gd）
func _blob(center: Vector2i, r: int, tile: int) -> void:
	WorldGen._blob(self, center, r, tile)

func idx(c: Vector2i) -> int:
	return c.y * size.x + c.x

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y

func clamp_cell(c: Vector2i) -> Vector2i:
	return Vector2i(clampi(c.x, 0, size.x - 1), clampi(c.y, 0, size.y - 1))

## 距营地外的随机可通行格（实现见 world_gen.gd）
func _rand_passable_far(min_dist: int) -> Vector2i:
	return WorldGen._rand_passable_far(self, min_dist)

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
	if block_cell.has(c):
		return false
	var b = bld_at(c)
	if b != null:
		if b.state == "bp":
			return true  # 蓝图不挡路
		var def: Dictionary = Defs.BUILDINGS[b.def_id]
		# P2/城防：陷阱、尖桩阵不是实体路障，野兽可以踩上去（否则永远不触发陷阱）
		if bool(def.get("trap", false)) or bool(def.get("spike", false)):
			return true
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

## 最近的可站立格（P1-09：必须避开树木/巨石等阻挡格与不可通行建筑，
## 否则动物会被刷在树上永久瘫痪、建墙后的「把人挤出格」也会返回原格成为空操作）
func find_nearby_passable(center: Vector2i, radius: int, avoid_obstacles := true) -> Vector2i:
	_perf_count("near")
	var pt := _perf_now()
	var result := _find_nearby_passable_impl(center, radius, avoid_obstacles)
	_perf_mark("w_near", pt)
	return result

func _find_nearby_passable_impl(center: Vector2i, radius: int, avoid_obstacles := true) -> Vector2i:
	var ok := func(c: Vector2i) -> bool:
		if not terrain_passable(c):
			return false
		if not avoid_obstacles:
			return true
		if block_cell.has(c):
			return false
		var b = bld_at(c)
		if b != null and b.state == "ok" \
				and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)) \
				and not bool(Defs.BUILDINGS[b.def_id].get("door", false)):
			return false
		return true
	if ok.call(center):
		return center
	for r in range(1, radius + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var c := clamp_cell(center + Vector2i(dx, dy))
				if ok.call(c):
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
var region_h := PackedInt32Array()   # 敌对者通行分区（门视作实体墙，P0-11）
var region_dirty := true

## Phase 5 性能收债：通行掩码 / 移动权重缓存（几何版本号变化时重建一次，之后洪水填充与
## A* 建图都只读字节数组，避免每格反复做 block_cell/bld_at/BUILDINGS 字典查询）。
var geo_ver := 0
var _mask_ver := -1
var pass_p := PackedByteArray()      # 1=人物可通行
var pass_a := PackedByteArray()      # 1=动物可通行
var pass_h := PackedByteArray()      # 1=敌对者可通行
var _weight_ver := -1
var path_weight_cache := PackedFloat32Array()

func _regions_mark_dirty() -> void:
	region_dirty = true
	geo_ver += 1
	_mark_astar_dirty()

func _build_pass_mask(kind: int) -> PackedByteArray:
	var mask := PackedByteArray()
	var n: int = size.x * size.y
	mask.resize(n)
	var i := 0
	for y in size.y:
		for x in size.x:
			mask[i] = 1 if _region_pass_kind(Vector2i(x, y), kind) else 0
			i += 1
	return mask

## 取某种类的通行掩码（0=人物 1=动物 2=敌对者；动物/敌对者按需构建）
func _pass_mask(kind: int) -> PackedByteArray:
	if _mask_ver != geo_ver:
		_mask_ver = geo_ver
		pass_p = _build_pass_mask(0)
		pass_a = PackedByteArray()
		pass_h = PackedByteArray()
	if kind == 1:
		if pass_a.is_empty():
			pass_a = _build_pass_mask(1)
		return pass_a
	if kind == 2:
		if pass_h.is_empty():
			pass_h = _build_pass_mask(2)
		return pass_h
	return pass_p

## 每格 A* 移动权重缓存（优先级：地板 > 门 > 丛林 > 1.0，与 _path_weight 完全一致）
func _ensure_path_weights() -> void:
	if _weight_ver == geo_ver and not path_weight_cache.is_empty():
		return
	_weight_ver = geo_ver
	var n: int = size.x * size.y
	var wx: int = size.x
	path_weight_cache.resize(n)
	path_weight_cache.fill(1.0)
	# ① 门 1.15（先铺，地板会覆盖它，与 _path_weight 的判定顺序一致）
	for c in bld_cell:
		var b = entities.get(int(bld_cell[c]))
		if b != null and b.state == "ok" and bool(Defs.BUILDINGS.get(b.def_id, {}).get("door", false)):
			var i: int = int(c.y) * wx + int(c.x)
			if i >= 0 and i < n:
				path_weight_cache[i] = 1.15
	# ② 地板（石板路 0.72 / 木地板 0.85）覆盖门权重
	for c in floor_cell:
		var f = entities.get(int(floor_cell[c]))
		if f != null and f.state == "ok":
			var i2: int = int(c.y) * wx + int(c.x)
			if i2 >= 0 and i2 < n:
				path_weight_cache[i2] = 0.72 if str(f.def_id).contains("stone") else 0.85
	# ③ 丛林 1.25（仅对仍是默认权重的格生效）
	var i3 := 0
	for y2 in size.y:
		for x2 in wx:
			if terrain[i3] == Defs.T_JUNGLE and is_equal_approx(path_weight_cache[i3], 1.0):
				path_weight_cache[i3] = 1.25
			i3 += 1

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

## P0-11：袭击者不会开殖民者的门。旧实现里所有人物共用「门可通行」的寻路图，
## find_path 永远能给出穿门路线，破墙分支永不触发，于是每 tick 反复重算 40 次 A* 并撞门冻结。
func _region_pass_h(c: Vector2i) -> bool:
	if not in_bounds(c) or not terrain_passable(c):
		return false
	if block_cell.has(c):
		return false
	var b = bld_at(c)
	if b != null:
		if b.state == "bp":
			return true
		var def: Dictionary = Defs.BUILDINGS[b.def_id]
		if bool(def.get("door", false)):
			return false
		return bool(def.get("passable", false))
	return true

func _region_pass_kind(c: Vector2i, kind: int) -> bool:
	match kind:
		1:
			return _region_pass_a(c)
		2:
			return _region_pass_h(c)
		_:
			return _region_pass_p(c)

func _ensure_regions() -> void:
	if not region_dirty:
		return
	region_dirty = false
	region_p = _flood_regions(0)
	# 动物/敌对者分区按需构建：和平期只维护殖民者分区，省下两次全图泛洪
	region_a = PackedInt32Array()
	region_h = PackedInt32Array()

## 按需要构建分区表（1=动物 2=敌对者）
func _ensure_region_kind(kind: int) -> void:
	if kind == 1 and region_a.is_empty():
		region_a = _flood_regions(1)
	elif kind == 2 and region_h.is_empty():
		region_h = _flood_regions(2)

## 全图洪水填充分区（kind：0=人物 1=动物 2=敌对者）
## Phase 5 性能收债：改为「通行掩码 + 预分配索引队列」的整数 BFS。
## 旧实现每格/每邻格都调 _region_pass_kind（多次字典查询）并用 Vector2i 栈，
## 在 144×144 下两次泛洪要 600 ms 以上；这里只读 PackedByteArray，耗时降到个位数毫秒级。
@warning_ignore("integer_division")
func _flood_regions(kind: int) -> PackedInt32Array:
	_perf_count("flood")
	var pt := _perf_now()
	var wx: int = size.x
	var hy: int = size.y
	var total: int = wx * hy
	var mask := _pass_mask(kind)
	var reg := PackedInt32Array()
	reg.resize(total)
	reg.fill(0)
	var queue := PackedInt32Array()
	queue.resize(total)
	var comp := 0
	for i in total:
		if reg[i] != 0 or mask[i] == 0:
			continue
		comp += 1
		var head := 0
		var tail := 0
		queue[tail] = i
		tail += 1
		reg[i] = comp
		while head < tail:
			var cur: int = queue[head]
			head += 1
			var cx: int = cur % wx
			var cy: int = cur / wx
			# 正交四向
			if cx > 0:
				var n1: int = cur - 1
				if mask[n1] != 0 and reg[n1] == 0:
					reg[n1] = comp
					queue[tail] = n1
					tail += 1
			if cx + 1 < wx:
				var n2: int = cur + 1
				if mask[n2] != 0 and reg[n2] == 0:
					reg[n2] = comp
					queue[tail] = n2
					tail += 1
			if cy > 0:
				var n3: int = cur - wx
				if mask[n3] != 0 and reg[n3] == 0:
					reg[n3] = comp
					queue[tail] = n3
					tail += 1
			if cy + 1 < hy:
				var n4: int = cur + wx
				if mask[n4] != 0 and reg[n4] == 0:
					reg[n4] = comp
					queue[tail] = n4
					tail += 1
			# 斜向：与 A* 的 DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES 一致，要求两个正交邻格都可通行
			if cx > 0 and cy > 0 and mask[cur - 1] != 0 and mask[cur - wx] != 0:
				var n5: int = cur - wx - 1
				if mask[n5] != 0 and reg[n5] == 0:
					reg[n5] = comp
					queue[tail] = n5
					tail += 1
			if cx + 1 < wx and cy > 0 and mask[cur + 1] != 0 and mask[cur - wx] != 0:
				var n6: int = cur - wx + 1
				if mask[n6] != 0 and reg[n6] == 0:
					reg[n6] = comp
					queue[tail] = n6
					tail += 1
			if cx > 0 and cy + 1 < hy and mask[cur - 1] != 0 and mask[cur + wx] != 0:
				var n7: int = cur + wx - 1
				if mask[n7] != 0 and reg[n7] == 0:
					reg[n7] = comp
					queue[tail] = n7
					tail += 1
			if cx + 1 < wx and cy + 1 < hy and mask[cur + 1] != 0 and mask[cur + wx] != 0:
				var n8: int = cur + wx + 1
				if mask[n8] != 0 and reg[n8] == 0:
					reg[n8] = comp
					queue[tail] = n8
					tail += 1
	_perf_mark("w_flood", pt)
	return reg

## 同一分区才能互相走通（两端都有效时才剪枝）
func _region_reachable(from: Vector2i, to: Vector2i, kind := 0) -> bool:
	_ensure_regions()
	if kind != 0:
		_ensure_region_kind(kind)
	var reg: PackedInt32Array = region_p
	if kind == 1:
		reg = region_a
	elif kind == 2:
		reg = region_h
	if reg.is_empty():
		return true
	var rf := reg[from.y * size.x + from.x]
	var rt := reg[to.y * size.x + to.x]
	return rf == 0 or rt == 0 or rf == rt

## ---------------------------------------------------------------- 原生寻路
## 用 Godot 4 内置 C++ AStarGrid2D 取代纯脚本 A*（10 倍以上吞吐），
## 并为每格赋移动代价：石板路 0.72 / 木地板 0.85 / 丛林 1.25 / 门 1.15。
var _astar_p: AStarGrid2D = null
var _astar_a: AStarGrid2D = null
var _astar_h: AStarGrid2D = null   # 敌对者专用（门=实体墙）
var _astar_ver := -1
var _astar_want := 0

func _mark_astar_dirty() -> void:
	_astar_want += 1

## 某格的移动代价权重（寻路偏好：铺装道路更划算）
## 注意：地板不占 bld_cell，必须查 floor_at，否则铺路权重永远是死代码（P2）
## Phase 5：改读每格缓存表（与原先的判定顺序完全一致：地板 > 门 > 丛林 > 1.0）。
func _path_weight(c: Vector2i) -> float:
	if not in_bounds(c):
		return 1.0
	_ensure_path_weights()
	return float(path_weight_cache[int(c.y) * size.x + int(c.x)])

func _make_astar(kind: int) -> AStarGrid2D:
	_perf_count("mkastar")
	var pt := _perf_now()
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, size.x, size.y)
	g.cell_size = Vector2(1, 1)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.update()
	var mask := _pass_mask(kind)
	var weights := PackedFloat32Array()
	if kind != 1:
		_ensure_path_weights()
		weights = path_weight_cache
	var i := 0
	for y in size.y:
		for x in size.x:
			if mask[i] == 0:
				g.set_point_solid(Vector2i(x, y), true)
			elif kind != 1 and not is_equal_approx(float(weights[i]), 1.0):
				g.set_point_weight_scale(Vector2i(x, y), float(weights[i]))
			i += 1
	_perf_mark("w_mkastar", pt)
	return g

func _ensure_astar() -> void:
	if _astar_p != null and _astar_ver == _astar_want:
		return
	_astar_ver = _astar_want
	_astar_p = _make_astar(0)
	# 动物/敌对者寻路图按需构建（首次真正用到时才建，省下两次 2 万格重建）
	_astar_a = null
	_astar_h = null

## 取某种类的 A* 图（0=人物 1=动物 2=敌对者）
func _astar_for(kind: int) -> AStarGrid2D:
	_ensure_astar()
	match kind:
		1:
			if _astar_a == null:
				_astar_a = _make_astar(1)
			return _astar_a
		2:
			if _astar_h == null:
				_astar_h = _make_astar(2)
			return _astar_h
	return _astar_p

func find_path(from: Vector2i, to: Vector2i, p) -> Array:
	_perf_count("path_pawn")
	var pt := _perf_now()
	var result := _find_path_impl(from, to, p)
	_perf_mark("w_pathpawn", pt)
	return result

func _find_path_impl(from: Vector2i, to: Vector2i, p) -> Array:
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
	# P0-11：非殖民者（袭击者/商人）走独立的「门不可通行」寻路图
	var hostile: bool = p != null and p.etype == "pawn" and int(p.faction) != 0
	# 区域预检：不同连通区直接判不可达（省掉全图搜索）
	if not _region_reachable(from, to, 2 if hostile else 0):
		path_fail[key] = t + 40
		return []
	_ensure_astar()
	var graph: AStarGrid2D = _astar_for(2 if hostile else 0)
	var ids: Array = graph.get_id_path(from, to)
	if ids.size() > 0:
		ids.remove_at(0)
	if ids.is_empty():
		path_fail[key] = t + 40
	return ids

func find_path_animal(from: Vector2i, to: Vector2i) -> Array:
	_perf_count("path_animal")
	var pt := _perf_now()
	var result := _find_path_animal_impl(from, to)
	_perf_mark("w_pathanim", pt)
	return result

func _find_path_animal_impl(from: Vector2i, to: Vector2i) -> Array:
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
	if not _region_reachable(from, to, 1):
		_perf_count("panim_regfail")
		path_fail[key] = t + 40
		return []
	_ensure_astar()
	var ids2: Array = _astar_for(1).get_id_path(from, to)
	if ids2.size() > 0:
		ids2.remove_at(0)
	if ids2.is_empty():
		_perf_count("panim_astarfail")
		path_fail[key] = t + 40
	else:
		_perf_count("panim_ok")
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
## 自动采收半径（浆果 12 格 / 草药 16 格，与历史工单规则一致）
func bush_auto_range(item_id: String) -> float:
	return 12.0 if item_id == "_berry_bush" else 16.0

## 登记「结果实」的灌木（Phase 5）：ripe_near_bushes 只保留自动采收半径内的，
## 工单扫描因此从 700+ 株灌木降到十余株。
func _mark_bush_ripe(e) -> void:
	if e == null:
		return
	ripe_bushes[e.id] = true
	if _bush_home == home \
			and Vector2(e.cell).distance_to(Vector2(home)) < bush_auto_range(str(e.item_id)):
		ripe_near_bushes[e.id] = true

func _unmark_bush(e_id: int) -> void:
	ripe_bushes.erase(e_id)
	ripe_near_bushes.erase(e_id)

## home 变化（读档重建）或首次使用时重建灌木索引；之后只增量维护
func ensure_bush_indexes() -> void:
	if _bush_home == home:
		return
	_bush_home = home
	ripe_bushes.clear()
	ripe_near_bushes.clear()
	var hv := Vector2(home)
	for bid in bush_ids:
		var e = entities.get(int(bid))
		if e == null or not bool(e.has_berries):
			continue
		ripe_bushes[int(bid)] = true
		if Vector2(e.cell).distance_to(hv) < bush_auto_range(str(e.item_id)):
			ripe_near_bushes[int(bid)] = true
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
				if bool(e.has_berries):
					_mark_bush_ripe(e)
			elif not iid.begins_with("_"):
				ground_item_ids[e.id] = true
				if Defs.ITEMS.has(iid) and Defs.ITEMS[iid].get("cat", "") == "corpse":
					corpse_ids[e.id] = true

func _untrack_entity(e) -> void:
	if indexed_count > 0:
		indexed_count -= 1
	bush_ids.erase(e.id)
	_unmark_bush(int(e.id))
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
					# P2：相邻合并同样要按数量加权保鲜期，否则新采的鲜肉并进旧堆会瞬间变质
					var shelf2: float = float(Defs.ITEMS[item_id].get("shelf", -1.0))
					if shelf2 > 0.0 and e2.fresh > 0.0:
						e2.fresh = (float(e2.fresh) * float(e2.count) + shelf2 * float(count)) \
								/ float(int(e2.count) + count)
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
	# 单机时没有网络消费者会清空删除表：限制长度，避免内存随局长无界增长
	if removed_ids.size() > 512:
		removed_ids = removed_ids.slice(removed_ids.size() - 512)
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
	# P1-09：动物不能刷在树/石/墙里，否则整局瘫痪在原地
	var cell: Vector2i = c
	if not animal_can_enter(cell):
		cell = find_nearby_passable(cell, 6)
		if cell == Vector2i(-1, -1):
			return null
	var a = AnimalC.new()
	a.setup_animal(new_id(), species, cell)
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
		# 蓝图仍然可通行，无需重建连通区；直接落成的建筑才会改变通行性
		if instant:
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
	# 第 1 天统计快照：必须在殖民者就位之后记录，否则人口恒为 0
	if history.is_empty():
		record_history()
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
		if e.faction == 1 and not e.dead and not e.leaving and not e.downed:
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

## 找最近的空床。P1-11：优先只返回「从 from_cell 真的走得到」的床，
## 免得睡着的人选了不可达的床（旧实现会把他瞬移过去穿墙）。
## 若全都不通，退回最近的那张（调用方会再判定，走不到就地睡）。
func find_free_bed_ex(from_cell: Vector2i, exclude_owner: int):
	var best = null
	var bd := 1 << 30
	var fallback = null
	var fbd := 1 << 30
	for e in bld_list:
		if e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("bed", false)):
			if e.bed_owner != 0 and e.bed_owner != exclude_owner:
				continue  # 已认领给他人
			if e.bed_user != 0:
				continue  # 此刻有人占用（睡着/被抬上床）
			var dd: int = absi(e.cell.x - from_cell.x) + absi(e.cell.y - from_cell.y)
			if dd < fbd:
				fbd = dd
				fallback = e
			if not _region_reachable(from_cell, e.cell, 0):
				continue
			if dd < bd:
				bd = dd
				best = e
	if best == null:
		return fallback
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
	return WorldRooms.has_floor_near(self, c, r)

func floor_ratio(c: Vector2i, max_cells := 24) -> float:
	return WorldRooms.floor_ratio(self, c, max_cells)

func has_light_near(c: Vector2i, r: int) -> bool:
	return WorldRooms.has_light_near(self, c, r)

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

## 地面上一件比当前更好的护甲（slot=body/head），没有返回 0
func find_best_gear(pos: Vector2, slot: String, p) -> int:
	var cur_score: float = Health.armor_score(p.body_item if slot == "body" else p.head_item)
	var best := 0
	var bd := 1e18
	for e in ground_items():
		var d: Dictionary = Defs.ITEMS.get(str(e.item_id), {})
		if str(d.get("cat", "")) != "apparel" or str(d.get("slot", "")) != slot:
			continue
		if Health.armor_score(str(e.item_id)) <= cur_score + 0.001:
			continue
		if int(e.count) <= int(e.reserved):
			continue
		var dist: float = e.pos.distance_to(pos)
		if dist < bd:
			bd = dist
			best = int(e.id)
	return best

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
		if not Defs.RAW_FOODS.has(str(e.item_id)):
			continue
		if int(e.count) <= int(e.reserved):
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

func find_stock_dest(item_id: String, n: int, from: Vector2i, avoid := Vector2i(-1, -1)) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_key := -1e18
	# 优先级（紧急>重要>普通>低）优先，其次「归堆/空格/混放」，最后取最近
	for c in stock_zones:
		if avoid.x >= 0 and c == avoid:
			continue  # 已在库内的物品重新搬运时，不要把同一格当成目的地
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

## 已做好的炖菜总量（Phase 5：只扫地面物资 + 建筑库存，不再遍历含 4,000+ 植被的 item_index）
func meals_count() -> int:
	var n := 0
	for gid in ground_item_ids:
		var e = entities.get(int(gid))
		if e != null and str(e.item_id) == "meal":
			n += int(e.count)
	for e2 in bld_list:
		n += int(e2.inv.get("meal", 0))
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
	return WorldRooms.room_at(self, c, max_cells)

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
	# P2：没有研究目标时先自动选一项，避免斥候/遗迹带回的研究点被直接丢弃
	if research_target == "" or research_done.has(research_target):
		_auto_research_target()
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
	# P0-14：技能键必须存在于 SKILL_NAMES，否则第 96 次完成时 push_event 会取到 null 直接崩
	if not Defs.SKILL_NAMES.has(sk):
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
## 陷阱/尖桩阵结算（实现见 world_combat.gd）
func check_trap(target) -> void:
	WorldCombat.check_trap(self, target)
func is_flammable(def_id: String) -> bool:
	return Defs.FLAMMABLE.has(def_id)

## 掩体闪避率（实现见 world_combat.gd）
func cover_value(c: Vector2i) -> float:
	return WorldCombat.cover_value(self, c)
func best_weapon_pref_index(pos: Vector2) -> int:
	_perf_count("bestwep")
	var pt := _perf_now()
	var best := 99
	for e in ground_items():
		if not Defs.WEAPONS.has(e.item_id):
			continue
		if e.pos.distance_to(pos) > 60.0:
			continue
		best = mini(best, weapon_pref_index(str(e.item_id)))
	_perf_mark("w_bestwep", pt)
	return best

## 全地图某物品总量（地面 + 建筑库存）。
## Phase 5：地面部分只扫 ground_items（不含 4,000+ 植被），建筑库存只扫 bld_list，
## 语义与旧实现（遍历 item_index + 全部实体）完全一致，单次耗时从 ~1.2 ms 降到 ~10 µs。
func count_item(item_id: String) -> int:
	_perf_count("count_item")
	var pt := _perf_now()
	var n := 0
	for gid in ground_item_ids:
		var e = entities.get(int(gid))
		if e != null and str(e.item_id) == item_id:
			n += int(e.count)
	for e in bld_list:
		n += int(e.inv.get(item_id, 0))
	_perf_mark("w_countitem", pt)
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
	# 健康系统：包扎最严重的未包扎伤口 + 处理感染（医疗水平=博学技能）
	var quality: int = {"none": 1, "herbs": 2, "medicine": 3}.get(kind, 1)
	var med_skill: int = int(doctor.skill("intellect"))
	var band_res: Dictionary = Health.bandage(target, quality, med_skill)
	if bool(band_res.get("ok", false)):
		push_event("%s 为 %s %s。" % [doctor.display_name(), target.display_name(),
			str(band_res.get("txt", ""))], "info", false)
	Health.treat_infection(target, quality)
	if kind == "medicine":
		push_event("%s 用熬制的药剂精心医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)
	elif kind == "herbs":
		push_event("%s 用草药精心医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)
	else:
		push_event("%s 医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)

# ---------------------------------------------------------------- 外科手术（Phase 5 任务化）
## 术后任务队列：patient_id -> {"part": String}。
## 旧版 exec_op("surgery") 是「点一下就装好」的瞬时结算；现在只登记排队，
## 由医师在「外科手术台」上带材料施工（工单类型 surgery，见 job_board.gd）。
var surgery_orders := {}

## 义肢材料（与旧版即时手术一致：腿用木头、臂用铁、其它用布）
func surgery_cost(part: String) -> Dictionary:
	if str(part).contains("leg"):
		return {"wood": 2}
	if str(part).contains("arm"):
		return {"iron": 2}
	return {"cloth": 1}

## 第一张可用的外科手术台（没有返回 null）
func find_surgery_table():
	for b in bld_list:
		if b.state == "ok" and bool(Defs.BUILDINGS.get(b.def_id, {}).get("surgery", false)):
			return b
	return null

func has_surgery_table() -> bool:
	return find_surgery_table() != null

## 登记一台外科手术（同一伤员只保留一个部位）
func queue_surgery(patient_id: int, part: String) -> void:
	surgery_orders[int(patient_id)] = {"part": str(part)}
	push_event("已排定外科手术：医师会携带材料到手术台执行。", "info", false)

## 该伤员待手术的部位（没有待办返回空串）
func surgery_order_part(patient_id: int) -> String:
	if not surgery_orders.has(int(patient_id)):
		return ""
	return str(surgery_orders[int(patient_id)].get("part", ""))

## 扣除手术材料：优先消耗医师随身携带的那一份，不足时从仓库支取
func consume_surgery_cost(doctor, part: String) -> bool:
	var cost: Dictionary = surgery_cost(part)
	for k in cost:
		var need: int = int(cost[k])
		if doctor != null and not doctor.carried.is_empty() \
				and str(doctor.carried[0]) == str(k):
			if int(doctor.carried[1]) < need:
				return false
			doctor.carried[1] = int(doctor.carried[1]) - need
			if int(doctor.carried[1]) <= 0:
				doctor.carried = []
			continue
		if count_item(str(k)) < need:
			return false
		remove_items(str(k), need)
	return true

## 手术完工结算：扣材料 + 安装义肢 + 心情与事件（材料不足返回 false，订单保留）
func finish_surgery(doctor, patient, part: String) -> bool:
	if patient == null or patient.dead or patient.prosthetics.has(part):
		return false
	if not consume_surgery_cost(doctor, part):
		return false
	if not Health.install_prosthetic(patient, part):
		return false
	apply_mood_buff(patient, "装上义肢", 4.0, 0.6)
	apply_mood_buff(doctor, "妙手回春", 3.0, 0.4)
	push_event("%s 的%s装上了%s。" % [patient.display_name(),
		Health.PART_NAMES[part], Health.prosthetic_name(str(patient.prosthetics[part]))], "info")
	surgery_orders.erase(int(patient.id))
	return true

# ---------------------------------------------------------------- 监狱与俘虏（Phase 5）
## 真实牢房：玩家把封闭房间里的床标记为囚床，殖民者把倒地俘虏押进去，
## 之后每日喂食与劝降（成功即归化），也可随时放走。
var prison_beds := {}      # bed_id -> true
var captives := {}         # pawn_id -> true
var escort_orders := {}    # prisoner_id -> bed_id

func is_prison_bed(bed_id: int) -> bool:
	return prison_beds.has(int(bed_id))

## 一张空地囚床（已建成、未占用、仍是囚床）
func find_free_prison_bed():
	for bid in prison_beds:
		var b = entities.get(int(bid))
		if b == null or b.state != "ok":
			continue
		if bool(Defs.BUILDINGS.get(b.def_id, {}).get("bed", false)) \
				and (int(b.bed_user) == 0 or not entities.has(int(b.bed_user))):
			return b
	return null

## 该床是否在封闭牢房里：从床格向四周泛洪，把「墙 / 门 / 树石 / 水」都当作边界。
## 门算边界但不算露天——它是看守的入口（否则没人能进去押送/送饭）。
## 泛洪摸到地图边缘或超过 64 格即视为不封闭。
func prison_room_ok(cell_v: Vector2i) -> bool:
	if not in_bounds(cell_v) or not terrain_passable(cell_v):
		return false
	var seen := {cell_v: true}
	var queue: Array = [cell_v]
	while not queue.is_empty():
		if seen.size() > 64:
			return false
		var cur: Vector2i = queue.pop_front()
		for d in ORTHO:
			var n: Vector2i = cur + d
			if not in_bounds(n):
				return false  # 摸到地图边缘 = 露天
			if seen.has(n):
				continue
			if not terrain_passable(n) or block_cell.has(n):
				continue
			var b = bld_at(n)
			if b != null and b.state == "ok":
				var def: Dictionary = Defs.BUILDINGS.get(b.def_id, {})
				if bool(def.get("door", false)):
					continue  # 门：牢房边界（看守入口）
				if not bool(def.get("passable", false)):
					continue
			seen[n] = true
			queue.append(n)
	return true

## 把人从囚床上放下来（释放/归化/死亡时调用）
func clear_prison_bed(pawn_id: int) -> void:
	for bid in prison_beds:
		var b = entities.get(int(bid))
		if b == null:
			continue
		if int(b.bed_user) == int(pawn_id):
			b.bed_user = 0
	for cid in captives.keys():
		if int(cid) == int(pawn_id):
			captives.erase(cid)

## 俘虏归顺：转为殖民者（招降指令与监狱每日劝降共用一套结算）
func convert_prisoner(pr, helper = null) -> void:
	if pr == null or pr.dead:
		return
	pr.faction = 0
	pr.downed = false
	pr.hp = maxf(float(pr.hp), 45.0)
	pr.title = "归化者"
	pr.ai_role = ""
	pr.governor = false
	# P1-11：招降后必须清掉「离场」状态，否则新殖民者永远不可点选/不可指挥
	pr.leaving = false
	pr.order_cell = Vector2i(-1, -1)
	pr.priorities = {}
	for work in Defs.WORKS:
		pr.priorities[str(work)] = 2
	pr.schedule = PawnGen.standard_schedule()
	pr.rels = {}
	for cid2 in colonists:
		pr.rels[int(cid2)] = 50.0
	pr.mood = 60.0
	clear_prison_bed(int(pr.id))
	escort_orders.erase(int(pr.id))
	colonists.append(int(pr.id))
	# 招降后必须整包同步：客户端只认 fc=0 + 全量字段才能把人加进名单
	mark_full_sync(int(pr.id))
	Factions.on_prisoner_recruited(self, str(pr.faction_id))
	apply_mood_all("收编新血", 6.0, 0.6)
	apply_mood_buff(pr, "重获新生", 10.0, 1.0)
	var who: String = str(helper.display_name()) if helper != null else "看守卫"
	push_event("%s 说服了袭击者「%s」归顺殖民地！" % [who, str(pr.pname)], "info")

## 每游戏日一次的监狱结算：喂食 + 每日劝降 + 越狱检查
func _tick_prison() -> void:
	if captives.is_empty():
		return
	var best_social: int = 0
	for cid in colonists:
		var c = entities.get(int(cid))
		if c != null and not c.dead and not c.downed:
			best_social = maxi(best_social, int(c.skill("intellect")))
	var food_ok: bool = meals_count() > 0
	for pid in captives.keys():
		var pr = entities.get(int(pid))
		if pr == null or pr.dead or int(pr.faction) != 1:
			clear_prison_bed(int(pid))
			continue
		# ① 喂食：有炖菜就从仓库取一份；没有则挨饿掉血
		if food_ok and remove_items("meal", 1):
			pr.hp = minf(pr.max_hp, float(pr.hp) + 8.0)
			pr.hunger = minf(100.0, float(pr.hunger) + 60.0)
		else:
			pr.hunger = maxf(0.0, float(pr.hunger) - 40.0)
			push_event("牢里的俘虏饿得发慌……", "warn", false)
		# ② 每日劝降：看守的博学（说服）越高越容易成功
		var chance: float = clampf(0.06 + 0.03 * float(best_social), 0.06, 0.40)
		if rng.randf() < chance:
			convert_prisoner(pr)
			continue
		# ③ 牢房被拆开/改成露天 → 有概率越狱
		if not prison_room_ok(pr.cell) and rng.randf() < 0.35:
			var bed = entities.get(int(pr.bed_id)) if int(pr.bed_id) != 0 else null
			if bed != null:
				bed.bed_user = 0
			pr.bed_id = 0
			captives.erase(int(pid))
			pr.downed = false
			pr.leaving = true
			pr.order_cell = nearest_edge_cell(pr.cell)
			push_event("牢房不封闭，俘虏「%s」越狱逃走了！" % str(pr.pname), "danger")

# ---------------------------------------------------------------- 分支叙事事件（Phase 5）
## 待玩家抉择的事件（遗迹探索等）：UI 弹出选项，玩家选择后由 world_ops 的 choose 指令结算。
## 无玩家操作时由事件自身设置截止时间兜底（例如远征队会自动选择稳妥方案）。
var pending_choices: Array = []
var next_choice_id := 1

func push_choice(kind: String, title: String, text: String, options: Array, ctx: Dictionary = {}) -> int:
	var cid := next_choice_id
	next_choice_id += 1
	pending_choices.append({
		"id": cid, "kind": kind, "title": title, "text": text,
		"options": options.duplicate(true), "ctx": ctx.duplicate(true),
	})
	push_event(text, "warn")
	return cid

func find_choice(cid: int):
	for c in pending_choices:
		if int(c.id) == int(cid):
			return c
	return null

func drop_choice(cid: int) -> void:
	for i in range(pending_choices.size() - 1, -1, -1):
		if int(pending_choices[i].id) == int(cid):
			pending_choices.remove_at(i)

## 当前最旧的一条待决事件（UI 逐条弹出）
func next_choice():
	if pending_choices.is_empty():
		return null
	return pending_choices[0]


## 流浪者离场（实现见 world_combat.gd）
func despawn_wanderer(p) -> void:
	WorldCombat.despawn_wanderer(self, p)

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

## 让某个实体在本周期发送完整字段（P1-14）：
## 优先级/作息/技能/头衔等只在 full 包里的字段，改动后必须立刻要一次全量，
## 否则客户端要等 60 秒的全量纠偏（暂停时永远等不到）。
func mark_full_sync(id: int) -> void:
	if id != 0:
		dirty_ids[id] = true
		new_net_ids[id] = true

func push_event(txt: String, kind: String = "info", important := true) -> void:
	var ev := {"seq": ev_seq, "t": t, "txt": txt, "kind": kind}
	ev_seq += 1
	events_log.append(ev)
	if events_log.size() > 200:
		events_log.pop_front()
	if on_event.is_valid():
		on_event.call(txt, kind)

## 统一伤害入口（实现见 world_combat.gd）
func apply_damage(target, dmg: float, attacker) -> void:
	WorldCombat.apply_damage(self, target, dmg, attacker)

## 人物死亡结算（实现见 world_combat.gd）
func on_pawn_death(p, _attacker = null) -> void:
	WorldCombat.on_pawn_death(self, p, _attacker)

## 袭击者离场（实现见 world_combat.gd）
func despawn_raider(p) -> void:
	WorldCombat.despawn_raider(self, p)

# ---------------------------------------------------------------- 任务接口（pawn_ai 调用）
func finish_construct(b) -> void:
	b.state = "ok"
	b.hp = float(Defs.BUILDINGS[b.def_id].hp)
	# 地板蓝图完工：通知渲染层刷新（半透明蓝图 → 实心地板）
	if bool(Defs.BUILDINGS[b.def_id].get("floor", false)):
		floor_changed.append([b.cell, b.def_id])
		_mark_astar_dirty()
	else:
		# P0-10：蓝图可通行、建成后（墙/门/工作台）不再可通行。
		# 原先完工不刷 A* 与连通区，寻路图里这格还是「可通行」，
		# 导致全员穿墙寻路、撞墙死循环，每 tick 空转数十次 A*。
		_regions_mark_dirty()
		if bld_cell.get(b.cell, 0) != int(b.id):
			bld_cell[b.cell] = b.id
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
	# 建造完成音效（渲染层消费 fx 队列时播放）
	push_fx({"k": "build", "a": Vector2(b.cell) + Vector2(0.5, 0.5)})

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
	return WorldRooms.is_cellar(self, c)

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
	# P0-14：只吃白名单里的生食，并且必须真的消耗满 5 份才产出，
	# 避免熏肉等成品被算作原料导致「零消耗无限产出炖菜」。
	var need := 5
	var taken := 0
	for k in Defs.RAW_FOODS:
		while need > 0 and int(stove.inv.get(k, 0)) > 0:
			var use: int = mini(need, int(stove.inv[k]))
			stove.inv[k] = int(stove.inv[k]) - use
			need -= use
			taken += use
		if int(stove.inv.get(k, 0)) <= 0 and stove.inv.has(k):
			stove.inv.erase(k)
	if taken < 5:
		return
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
		# P2：只推进「真正在跑」的那条工单。原先会命中最前面的暂停工单或已满次数的
		# times 工单，导致后面同配方的工单永远不增长（无限运行）。
		if bool(bill.get("paused", false)):
			continue
		var mode := str(bill.get("mode", "forever"))
		if mode == "times" and int(bill.get("done", 0)) >= int(bill.get("qty", 1)):
			continue
		if mode == "times":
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

## 放下正在搬运的倒地队友（P0-13 的唯一收口点）
## 被搬运者必须落在救人者所在的可行走格；找不到就退到最近可通行格。
func drop_carried(p, reason := "") -> void:
	if p == null or not ("carrying_pawn" in p) or int(p.carrying_pawn) == 0:
		return
	var tp = entities.get(int(p.carrying_pawn))
	p.carrying_pawn = 0
	if tp == null or bool(tp.dead) or not entities.has(int(tp.id)):
		return
	var cell: Vector2i = p.cell
	if not in_bounds(cell) or not pawn_can_enter(cell, p):
		cell = find_nearby_passable(p.cell, 2)
	if cell.x < 0:
		cell = p.cell
	tp.cell = cell
	tp.pos = Vector2(cell) + Vector2(0.5, 0.5)
	tp.rpos = tp.pos
	tp.path.clear()
	if reason != "":
		push_event("%s 把 %s 放下了（%s）。" % [p.display_name(), tp.display_name(), reason], "info", false)

func release_job(p) -> void:
	# P0-13：任何中止任务/征召/停止/倒地的路径都会经过这里，
	# 统一把「正在搬运的倒地队友」安全放下，避免 carrying_pawn 残留导致永久绑架。
	drop_carried(p)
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
	_perf_count("job_valid")
	var pt := _perf_now()
	var result := _job_valid_impl(p, job)
	_perf_mark("w_jobvalid", pt)
	return result

func _job_valid_impl(p, job: Dictionary) -> bool:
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
		"equip_gear":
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
		"escort":
			var ep = entities.get(int(job.get("target", 0)))
			if ep == null or ep.etype != "pawn" or ep.dead or int(ep.faction) != 1:
				return false
			if not bool(ep.downed) or captives.has(int(ep.id)):
				return false
			var eb = entities.get(int(job.get("bed", 0)))
			return eb != null and eb.etype == "bld" and eb.state == "ok" \
					and is_prison_bed(int(eb.id))
		"surgery":
			var sp = entities.get(int(job.get("target", 0)))
			if sp == null or sp.etype != "pawn" or sp.dead:
				return false
			var tb2 = entities.get(int(job.get("table", 0)))
			if tb2 == null or tb2.etype != "bld" or tb2.state != "ok":
				return false
			return surgery_order_part(int(sp.id)) == str(job.get("part", ""))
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
	var pt := _perf_now()
	for p in tick_pawns:
		if not p.dead:
			# P1-11：逃跑中的袭击者一旦倒地，必须清掉 leaving，
			# 否则它既不会撤离（倒地不走）又永远处于离场态，玩家既招降不了也点选不到。
			if p.downed and int(p.faction) != 0 and bool(p.leaving):
				p.leaving = false
				p.order_cell = Vector2i(-1, -1)
			PawnAI.tick(self, p)
			p.job_label = _pawn_label(p)
	_perf_mark("pawns", pt)
	pt = _perf_now()
	for a in tick_animals:
		AnimalAI.tick(self, a)
	_perf_mark("animals", pt)
	pt = _perf_now()
	if t % 10 == 0:
		_slow_tick()
	_perf_mark("slow", pt)
	pt = _perf_now()
	# 每日存档统计快照（供殖民者统计图表使用）
	if t % DAY_TICKS == 0:
		record_history()
	_perf_mark("history", pt)
	pt = _perf_now()
	if not fx.is_empty():
		# 防止特效无限累积（渲染层实时消费）
		if fx.size() > 60:
			fx = fx.slice(fx.size() - 60)
	_perf_mark("fx", pt)

## 性能剖析：用调用方局部时间戳累计耗时（perf_profile 关闭时 since=0，零归因风险）。
## 相比共享栈实现，提前 return / 嵌套调用都不会造成阶段错配。
func _perf_mark(tag: String, since: int) -> void:
	if perf_profile and since != 0:
		perf_acc[tag] = int(perf_acc.get(tag, 0)) + (Time.get_ticks_usec() - since)

func _perf_now() -> int:
	return Time.get_ticks_usec() if perf_profile else 0

## 性能剖析：调用次数统计（定位高频查询）
func _perf_count(tag: String) -> void:
	if perf_profile:
		perf_counts[tag] = int(perf_counts.get(tag, 0)) + 1

## 取某阶段累计耗时（毫秒）
func perf_ms(tag: String) -> float:
	return float(int(perf_acc.get(tag, 0))) / 1000.0

## 记录一天的统计快照（人口/食物/平均心情/财富/关键资源）
func record_history() -> void:
	var pop: int = colonists.size()
	var food: int = 0
	for iid in ["meal", "smoked_meat", "berries", "corn", "cassava", "raw_meat", "fish", "egg"]:
		food += count_item(str(iid))
	var mood_sum := 0.0
	for pid in colonists:
		var p = entities.get(int(pid))
		if p != null:
			mood_sum += float(p.mood)
	history.append({
		"d": day(),
		"pop": pop,
		"food": food,
		"mood": int(roundf(mood_sum / float(maxi(1, pop)))),
		"wealth": int(wealth()),
		"wood": count_item("wood"), "stone": count_item("stone"),
		"iron": count_item("iron"), "gold": count_item("gold"),
	})
	if history.size() > 90:
		history.pop_front()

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
	var pt := _perf_now()
	# 作物生长：季节基准（旱0.75/雨1.15/风暴1.0）×雨天1.25；
	# 研究「灌溉」后临水农田再加速25%，且旱季不受减产影响（生长抬回正常）
	pt = _perf_now()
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
	_perf_mark("s_farm", pt)
	pt = _perf_now()
	_tick_fires()
	_perf_mark("s_fires", pt)
	pt = _perf_now()
	_tick_animals()
	_perf_mark("s_animals", pt)
	# 雨季/风暴季蚊虫滋生：疟疾风险（健康系统；测试夹具可用 hazards=false 关闭）
	pt = _perf_now()
	if season != "dry" and hazards:
		for pid in colonists:
			var pc = entities.get(int(pid))
			if pc == null or pc.dead or pc.diseases.has("malaria"):
				continue
			var bio_m: float = float(Defs.BIOMES.get(biome, {}).get("malaria", 1.0))
			var diff_m: Dictionary = Defs.DIFFICULTIES.get(difficulty, Defs.DIFFICULTIES[1])
			var dis_m: float = float(diff_m.get("disease", 1.0))
			if rng.randf() < 0.00015 * bio_m * dis_m:
				Health.add_disease(pc, "malaria", 2.5)
				push_event("%s 被蚊虫叮咬，染上了疟疾……" % pc.display_name(), "warn")
	_perf_mark("s_malaria", pt)
	pt = _perf_now()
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
			_mark_bush_ripe(e)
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
	_perf_mark("s_bush", pt)
	pt = _perf_now()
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
		var diff_sp: Dictionary = Defs.DIFFICULTIES.get(difficulty, Defs.DIFFICULTIES[1])
		mult *= float(diff_sp.get("spoilage", 1.0))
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
	_perf_mark("s_spoil", pt)
	pt = _perf_now()
	for e in rotten:
		remove_entity(e)
	_perf_mark("s_corpse", pt)
	pt = _perf_now()
	Director.tick(self)
	_perf_mark("s_director", pt)
	pt = _perf_now()
	Caravan.tick(self)
	_perf_mark("s_caravan", pt)
	pt = _perf_now()
	board.rescan()
	_perf_mark("s_board", pt)
	pt = _perf_now()
	_tick_milestones()
	_perf_mark("s_milestone", pt)
	pt = _perf_now()
	_tick_advisors()
	_perf_mark("s_advisors", pt)
	pt = _perf_now()
	_tick_win()
	_perf_mark("s_win", pt)
	pt = _perf_now()
	if t % DAY_TICKS == 0:
		_tick_prison()
	_perf_mark("s_prison", pt)
	pt = _perf_now()
	_prune_buffers()
	_perf_mark("s_prune", pt)

## 长局内存卫生（Sprint B 30 日挂机稳定性）：
##   - 单机没有网络消费者，dirty_ids/new_net_ids/removed_ids/net_fx 会随局长无限增长；
##   - headless 下没有渲染层消费 flora_changed/floor_changed；
##   - path_fail 的过期条目也需要回收。
func _prune_buffers() -> void:
	var ml := Engine.get_main_loop()
	var net_host: bool = false
	if ml is SceneTree:
		var net = (ml as SceneTree).root.get_node_or_null("Net")
		if net != null:
			net_host = bool(net.active) and bool(net.is_server)
	if not net_host:
		# 单机没有网络消费者，脏集合会随局长增长；但不直接清空——
		# 测试与存档/回放仍可能用当前世界生成一次增量包。
		if dirty_ids.size() > 10000:
			dirty_ids.clear()
		if new_net_ids.size() > 10000:
			new_net_ids.clear()
		if removed_ids.size() > 512:
			removed_ids = removed_ids.slice(removed_ids.size() - 512)
		net_fx.clear()
	if flora_changed.size() > 4000:
		flora_changed = flora_changed.slice(flora_changed.size() - 4000)
	if floor_changed.size() > 4000:
		floor_changed = floor_changed.slice(floor_changed.size() - 4000)
	if not path_fail.is_empty():
		var drop: Array = []
		for k in path_fail:
			if int(path_fail[k]) <= int(t):
				drop.append(k)
		for k in drop:
			path_fail.erase(k)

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
		# 火烧木质建筑（纵火工兵/野火都能烧毁工事）
		var fb = bld_at(c)
		if fb != null and fb.state == "ok" and is_flammable(str(fb.def_id)):
			apply_damage(fb, 8.0, null)
		# 向相邻树木蔓延（全场火点上限 30，避免整图失控连烧）
		for d in PF.DIRS:
			if fires.size() >= 30:
				break
			var n: Vector2i = c + d
			if fires.has(n):
				continue
			if item_index.has(n) and item_index[n].has("_tree") \
					and block_cell.get(n, 0) == item_index[n]["_tree"].id \
					and rng.randf() < 0.12 * float(Defs.BIOMES.get(biome, {}).get("fire", 1.0)):
				fires[n] = int(DAY_TICKS * 0.8)
				fires_dirty = true
			var nb = bld_at(n)
			if nb != null and nb.state == "ok" and is_flammable(str(nb.def_id)) \
					and rng.randf() < 0.06:
				fires[n] = int(DAY_TICKS * 0.5)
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

## 安全区判定与避难限制
func in_activity_area(c: Vector2i) -> bool:
	return activity_area.has(c)

## 安全区内离 from 最近的可通行格（无则返回 -1,-1）
func nearest_area_cell(from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for c in activity_area:
		if not terrain_passable(c) or block_cell.has(c):
			continue
		var b = bld_at(c)
		if b != null and b.state == "ok" \
				and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
			continue
		var dd: int = absi(c.x - from.x) + absi(c.y - from.y)
		if dd < bd:
			bd = dd
			best = c
	return best

## 该人物此刻是否受避难限制（未征召平民 + 避难模式 + 安全区非空）
func shelter_restricted(p) -> bool:
	if p == null or str(p.etype) != "pawn" or int(p.faction) != 0:
		return false
	if p.drafted or activity_area.is_empty() or not shelter:
		return false
	return true

## 某格是否允许受限平民前往（避难时目标必须在安全区内）
func area_allows(p, c: Vector2i) -> bool:
	if not shelter_restricted(p):
		return true
	return activity_area.has(c)

# ---------------------------------------------------------------- 指令（权威端）
# ---------------------------------------------------------------- 指令（权威端，实现见 world_ops.gd）
func exec_op(cmd: Dictionary) -> void:
	WorldOps.exec_op(self, cmd)

func _wake_pawn(p) -> void:
	if p.sleeping:
		p.sleeping = false
		# 征召惊醒只清占用，认领关系保留
		if p.bed_id != 0 and entities.has(p.bed_id):
			entities[p.bed_id].bed_user = 0

## 挑选更优武器（P1-12）：先比武器档次，同档次再比距离。
## 原实现只比距离，导致近处的木棒压过远处的火绳枪。
## Phase 5：同 best_weapon_pref_index 一样只扫地面物资，不再遍历含植被的 item_index。
func find_best_weapon(pos: Vector2, current_weapon: String) -> int:
	var best_id := 0
	var best_i: int = weapon_pref_index(str(current_weapon))
	var bd := 1e18
	for e in ground_items():
		if not Defs.WEAPONS.has(str(e.item_id)):
			continue
		var pi: int = weapon_pref_index(str(e.item_id))
		if pi >= best_i:
			continue
		var d: float = e.pos.distance_to(pos)
		if pi < best_i or (pi == best_i and d < bd):
			best_i = pi
			bd = d
			best_id = int(e.id)
	return best_id

func find_best_weapon_item(p) -> int:
	return find_best_weapon(p.pos, str(p.weapon))

# ---------------------------------------------------------------- 交易（实现见 world_ops.gd）
func _do_trade(cmd: Dictionary) -> void:
	WorldOps._do_trade(self, cmd)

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

# ---------------------------------------------------------------- 序列化（实现见 world_io.gd）
func to_dict() -> Dictionary:
	return WorldIO.to_dict(self)

static func from_dict(d: Dictionary):
	return WorldIO.from_dict(d)

# ---------------------------------------------------------------- 网络增量（实现见 world_net.gd）
func net_farm() -> Dictionary:
	return NetDelta.net_farm(self)
func net_cells(dict: Dictionary) -> Array:
	return NetDelta.net_cells(self, dict)
func net_scfg() -> Array:
	return NetDelta.net_scfg(self)
func delta_dict(since_ev: int) -> Dictionary:
	return NetDelta.delta_dict(self, since_ev)
func net_ack() -> void:
	NetDelta.net_ack(self)
func events_since(since: int) -> Array:
	return NetDelta.events_since(self, since)
func events_recent(n: int) -> Array:
	return NetDelta.events_recent(self, n)
func apply_delta(d: Dictionary) -> void:
	NetDelta.apply_delta(self, d)
func _spawn_from_net(ed: Dictionary):
	return NetDelta._spawn_from_net(self, ed)
func _apply_net_fields(e, ed: Dictionary) -> void:
	NetDelta._apply_net_fields(self, e, ed)
func _sync_indexes_add(e) -> void:
	NetDelta._sync_indexes_add(self, e)
