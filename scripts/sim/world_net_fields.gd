extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 联机增量 · 实体字段编解码（v2.10 从 world_net.gd 拆出的专题模块）：
##   客户端按增量包创建实体（spawn_from_net）、逐字段应用（apply_net_fields）
##   与补建索引（sync_indexes_add）。world_net.gd 只负责打包与编排，
##   world.gd 保留同名薄委托，旧调用点与单测无需改动。

const PawnC := preload("res://scripts/sim/pawn.gd")
const Health := preload("res://scripts/sim/health.gd")
const AnimalC := preload("res://scripts/sim/animal.gd")
const ItemC := preload("res://scripts/sim/item_entity.gd")
const BldC := preload("res://scripts/sim/building.gd")
const PawnGen := preload("res://scripts/sim/pawn_gen.gd")

static func spawn_from_net(w, ed: Dictionary):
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

static func apply_net_fields(w, e, ed: Dictionary) -> void:
	match e.etype:
		"pawn":
			_apply_pawn(w, e, ed)
		"animal":
			_apply_animal(w, e, ed)
		"item":
			_apply_item(w, e, ed)
		"bld":
			_apply_bld(w, e, ed)

static func _apply_pawn(w, e, ed: Dictionary) -> void:
	e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
	e.pos = Vector2(float(ed.p[0]), float(ed.p[1]))
	e.faction = int(ed.get("fc", 0))
	# P1-14：招降/阵亡后阵营变化要同步维护殖民者名单，
	# 原先只在「新建实体」时 join，招降的人客户端永远不在名单里。
	if e.faction == 0:
		if not w.colonists.has(int(e.id)):
			w.colonists.append(int(e.id))
	else:
		w.colonists.erase(int(e.id))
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
	if ed.has("sch"):
		e.schedule = PawnC.SCHED_PARSE(str(ed.sch), PawnGen.standard_schedule())
	if ed.has("fid"):
		e.faction_id = str(ed.fid)
	# Phase 6：情感关系（伴侣/师徒）随全量包同步
	if ed.has("pt"):
		e.partner = int(ed.pt)
		e.mentor_id = int(ed.get("mn", e.mentor_id))
		e.apprentice_id = int(ed.get("ap", e.apprentice_id))
	if ed.has("offers") and typeof(ed.offers) == TYPE_ARRAY:
		e.trade_offers = (ed.offers as Array).duplicate(true)
	# 健康系统：部位百分比 / 伤口 / 疾病（客户端信息卡与状态显示）
	if ed.has("bparts"):
		var bpa: Array = ed.bparts
		for hpi in mini(bpa.size(), Health.PARTS.size()):
			var part: String = str(Health.PARTS[hpi])
			e.health_parts[part] = float(int(bpa[hpi])) / 100.0 * float(Health.PART_MAX[part])
	e.injuries = []
	for ijs in ed.get("inj", []):
		if (ijs as Array).size() < 6:
			continue
		e.injuries.append({"part": str(ijs[0]), "kind": str(ijs[1]),
			"sev": float(ijs[2]) / 100.0, "bleed": float(ijs[3]) / 1000.0,
			"band": int(ijs[4]), "inf": float(ijs[5]) / 100.0})
	if ed.has("ot") and (ed.ot as Array).size() >= 4:
		var ot: Array = ed.ot
		e.body_item = str(ot[0])
		e.head_item = str(ot[1])
		e.gear_dur["body"] = float(ot[2])
		e.gear_dur["head"] = float(ot[3])
	e.prosthetics = {}
	if ed.has("prs") and typeof(ed.prs) == TYPE_DICTIONARY:
		e.prosthetics = (ed.prs as Dictionary).duplicate()
	e.diseases = {}
	for ds in ed.get("dis", []):
		if (ds as Array).size() < 2:
			continue
		e.diseases[str(ds[0])] = {"left": float(ds[1]), "sev": 1.0}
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

static func _apply_animal(w, e, ed: Dictionary) -> void:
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

static func _apply_item(w, e, ed: Dictionary) -> void:
	e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
	e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
	e.item_id = ed.it
	e.count = int(ed.n)
	e.variant = int(ed.get("vr", e.variant))
	# 灌木结果/再生状态（采集剧情与图像切换）
	e.has_berries = int(ed.get("hb", 1)) == 1
	if e.has_berries:
		w._mark_bush_ripe(e)
	else:
		w._unmark_bush(int(e.id))
	if ed.has("fr"):
		e.fresh = float(ed.fr) / 10.0

static func _apply_bld(w, e, ed: Dictionary) -> void:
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

static func sync_indexes_add(w, e) -> void:
	if e.etype == "bld":
		if bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
			w.floor_cell[e.cell] = e.id
			w.floor_changed.append([e.cell, e.def_id])
			w._mark_astar_dirty()
		else:
			w.bld_cell[e.cell] = e.id
		w.dynamic_ids[e.id] = true
	elif e.etype == "item":
		if not w.item_index.has(e.cell):
			w.item_index[e.cell] = {}
		w.item_index[e.cell][e.item_id] = e
		if e.item_id in ["_tree", "_boulder", "_boulder_gold", "_boulder_iron"]:
			w.block_cell[e.cell] = e.id
		if w._is_static_flora(str(e.item_id)):
			w.flora_changed.append([e.cell, str(e.item_id)])
		else:
			w.dynamic_ids[e.id] = true
	elif e.etype == "pawn" or e.etype == "animal":
		w.dynamic_ids[e.id] = true
	w._track_entity(e)
