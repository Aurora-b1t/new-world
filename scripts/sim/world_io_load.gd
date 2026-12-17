extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 世界存档反序列化与旧档迁移（v2.10 从 world_io.gd 拆出的专题模块）：
##   from_dict 按存档重建整张世界（实体、索引、区域、派系、远征、剧情），
##   _migrate 负责旧档升级与兼容修正。world_io.gd 只保留序列化（to_dict）。

const AnimalC := preload("res://scripts/sim/animal.gd")
const ItemC := preload("res://scripts/sim/item_entity.gd")
const BldC := preload("res://scripts/sim/building.gd")
const Factions := preload("res://scripts/sim/factions.gd")
const Caravan := preload("res://scripts/sim/caravan.gd")

static func from_dict(d: Dictionary):
	var w = load("res://scripts/sim/world.gd").new()
	w.seed_v = int(d.sv)
	w.size = Vector2i(int(d.sz[0]), int(d.sz[1]))
	w.t = int(d.t)
	w.speed = int(d.sp)
	w.home = Vector2i(int(d.home[0]), int(d.home[1]))
	w.next_id = int(d.nid)
	w.over = bool(d.get("over", false))
	# 恢复随机数状态（旧档没有该字段：用种子重建，保证至少可复现）
	if d.has("rn") and (d.rn as Array).size() >= 2:
		w.rng.seed = int(d.rn[0])
		w.rng.state = int(d.rn[1])
	else:
		w.rng.seed = w.seed_v
	_load_terrain(w, d)
	_load_entities(w, d)
	_load_zones(w, d)
	_load_meta(w, d)
	_migrate(w, d)
	return w

## 地形 RLE → 平铺数组
static func _load_terrain(w, d: Dictionary) -> void:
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

## 实体：按类型还原并重建格子索引与分类索引
static func _load_entities(w, d: Dictionary) -> void:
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

## 区域、标记、牢房/手术/分支事件与仪式演出（旧档缺字段 → 保持空）
static func _load_zones(w, d: Dictionary) -> void:
	for c in d.stock:
		w.stock_zones[Vector2i(int(c[0]), int(c[1]))] = true
	for c in d.get("scfg", []):
		w.stock_cfg[Vector2i(int(c[0]), int(c[1]))] = {
			"cats": (c[2] as Array).duplicate(), "pri": int(c[3])}
	for c in d.get("pz", []):
		w.pasture_zones[Vector2i(int(c[0]), int(c[1]))] = true
	for c in d.get("aa", []):
		w.activity_area[Vector2i(int(c[0]), int(c[1]))] = true
	w.shelter = int(d.get("shel", 0)) == 1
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
	# Phase 5：牢房与术后任务（旧档没有这些字段 → 保持空）
	for id in d.get("pb", []):
		w.prison_beds[int(id)] = true
	for id in d.get("cap", []):
		w.captives[int(id)] = true
	for pair in d.get("esc", []):
		w.escort_orders[int(pair[0])] = int(pair[1])
	# v2.10：囚车押送队列与仪式演出
	for ch in d.get("ec", []):
		if (ch as Array).size() < 2:
			continue
		var ids: Array = []
		for pid in ch[1]:
			ids.append(int(pid))
		w.escort_chains[int(ch[0])] = ids
	for pair2 in d.get("surg", []):
		w.surgery_orders[int(pair2[0])] = {"part": str(pair2[1])}
	# Phase 6：帝国剧情链进度（旧档没有该字段 → 空进度，剧情会从头触发）
	if d.has("sty") and typeof(d.sty) == TYPE_DICTIONARY:
		w.story = (d.sty as Dictionary).duplicate(true)
	# v2.10：仪式/节庆演出状态
	if d.has("cer") and typeof(d.cer) == TYPE_DICTIONARY:
		w.ceremony = (d.cer as Dictionary).duplicate(true)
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

## 全局元数据：导演、纪事、天气季节、科技、目标链、派系、远征队、群系与结局
static func _load_meta(w, d: Dictionary) -> void:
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
	w.milestone_idx = clampi(int(d.get("msi", 0)), 0, w.MILESTONES.size())
	w.stats = d.get("st", {"raiders_slain": 0, "fun_n": 0, "clothes_n": 0}).duplicate(true)
	w.won = bool(d.get("wn", false))
	w.win_at = int(d.get("wat", 0))
	w.hazards = bool(d.get("haz", true))
	Factions.from_dict(w, d.get("fac", {}))
	Caravan.from_dict(w, d.get("cvs", []))
	w.biome = str(d.get("bio", "rainforest"))
	w.difficulty = clampi(int(d.get("dif", 1)), 0, 2)
	w.ending_id = str(d.get("end", ""))
	if d.has("hist") and typeof(d.hist) == TYPE_ARRAY:
		w.history = (d.hist as Array).duplicate(true)

## 旧档升级与兼容修正（读档末尾统一执行）
static func _migrate(w, d: Dictionary) -> void:
	# 旧档升级：已满足的目标静默快进（不广播），避免读档瞬间刷屏
	if not d.has("msi"):
		while w.milestone_idx < w.MILESTONES.size() \
				and w._ms_check(str(w.MILESTONES[w.milestone_idx].id)):
			w.milestone_idx += 1
	# 兼容旧存档：清掉当年被误加进阻挡表的灌木，并补齐物品索引
	for c in w.block_cell.keys():
		var be = w.entities.get(w.block_cell[c])
		if be != null and be.etype == "item" \
				and be.item_id in ["_berry_bush", "_herb_bush"]:
			w.block_cell.erase(c)
