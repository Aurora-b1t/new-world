extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 工作板：任务生成与认领（仅权威端）。

const Health := preload("res://scripts/sim/health.gd")

## 弱引用持有 SimWorld：SimWorld → JobBoard 为强引用，反向必须弱引用，
## 否则 RefCounted 循环引用会让整张世界图（含 3,700+ 实体）永远无法释放。
var _w_ref: WeakRef = null
var w:
	get:
		return _w_ref.get_ref() if _w_ref != null else null
	set(value):
		_w_ref = weakref(value) if value != null else null
var jobs := {}   # id -> job dict
var next_id := 1

const WORK_TYPES := {
	"firefight": ["firefight"],
	"construct": ["construct", "deconstruct", "mine"],
	"plants": ["chop", "sow", "harvest", "harvest_bush", "harvest_herb", "clear_bush"],
	"cook": ["cook", "butcher", "slaughter"],
	"craft": ["craft"],
	"haul": ["haul", "haul_bp", "haul_inv", "bury"],
	"hunt": ["hunt", "train", "tame", "fish"],
	"medical": ["rescue", "tend", "surgery", "escort"],
	"research": ["research"],
}

func rescan() -> void:
	w._perf_count("rescan")
	for id in jobs.keys():
		# 玩家手动下达的任务（如「安葬于此」）不会被每秒重扫清掉
		if int(jobs[id].get("claimed", 0)) == 0 and not bool(jobs[id].get("manual", false)):
			jobs.erase(id)
	_rebuild_dedupe()
	var pt: int = w._perf_now()
	_scan_blueprints()
	w._perf_mark("b_blueprints", pt)
	pt = w._perf_now()
	_scan_decon()
	w._perf_mark("b_decon", pt)
	pt = w._perf_now()
	_scan_designations()
	w._perf_mark("b_desig", pt)
	pt = w._perf_now()
	_scan_fires()
	w._perf_mark("b_fires", pt)
	pt = w._perf_now()
	_scan_farm()
	w._perf_mark("b_farm", pt)
	pt = w._perf_now()
	_scan_bushes()
	w._perf_mark("b_bushes", pt)
	pt = w._perf_now()
	_scan_clear()
	w._perf_mark("b_clear", pt)
	pt = w._perf_now()
	_scan_cooking()
	w._perf_mark("b_cooking", pt)
	pt = w._perf_now()
	_scan_crafts()
	w._perf_mark("b_crafts", pt)
	pt = w._perf_now()
	_scan_research()
	w._perf_mark("b_research", pt)
	pt = w._perf_now()
	_scan_haul()
	w._perf_mark("b_haul", pt)
	pt = w._perf_now()
	_scan_hunt()
	w._perf_mark("b_hunt", pt)
	pt = w._perf_now()
	_scan_tame()
	w._perf_mark("b_tame", pt)
	pt = w._perf_now()
	_scan_fishing()
	w._perf_mark("b_fishing", pt)
	pt = w._perf_now()
	_scan_slaughter()
	w._perf_mark("b_slaughter", pt)
	pt = w._perf_now()
	_scan_medical()
	w._perf_mark("b_medical", pt)
	pt = w._perf_now()
	_scan_bury()
	w._perf_mark("b_bury", pt)
	pt = w._perf_now()
	_scan_train()
	w._perf_mark("b_train", pt)
	pt = w._perf_now()
	_scan_surgery()
	w._perf_mark("b_surgery", pt)
	pt = w._perf_now()
	_scan_escort()
	w._perf_mark("b_escort", pt)
	pt = w._perf_now()
	_scan_stove_inv()
	w._perf_mark("b_stove", pt)

func _add(type: String, target: int, cell: Vector2i, extra: Dictionary = {}) -> void:
	# P1-10：同一目标/格子上已有同类任务（含已被认领的）就不再重复发布。
	# rescan 每秒执行一次，旧实现不查重，正在施工的建筑会不断堆出重复工单，
	# 认领后又被回收，形成「认领→中止→再认领」的空转。
	# Phase 5：改用 rescan 开头重建的去重索引，避免每加一条任务都遍历全部任务表
	#（700 丛灌木时旧实现是 O(灌木×任务) 的字符串比较，单次 rescan 就要 1 ms 以上）。
	var tkey := "%s|%d" % [type, target]
	if target != 0 and _dup_target.has(tkey):
		return
	var ckey := "%s|%d,%d" % [type, cell.x, cell.y]
	if _dup_cell.has(ckey):
		return
	var j := {"id": next_id, "type": type, "target": target, "cell": [cell.x, cell.y], "claimed": 0}
	j.merge(extra, true)
	jobs[next_id] = j
	next_id += 1
	if target != 0:
		_dup_target[tkey] = true
	_dup_cell[ckey] = true

## 任务去重索引（Phase 5 性能）：rescan 开头按现存任务重建，_add 时 O(1) 查重。
var _dup_target := {}
var _dup_cell := {}

func _rebuild_dedupe() -> void:
	_dup_target.clear()
	_dup_cell.clear()
	for j in jobs.values():
		var t := str(j.type)
		var tgt := int(j.get("target", 0))
		if tgt != 0:
			_dup_target["%s|%d" % [t, tgt]] = true
		var jc = j.get("cell", null)
		if jc != null:
			_dup_cell["%s|%d,%d" % [t, int(jc[0]), int(jc[1])]] = true

func _scan_blueprints() -> void:
	for e in w.bld_list:
		if e.state != "bp":
			continue
		var missing := false
		for item in e.cost():
			var need: int = int(e.cost()[item]) - int(e.delivered.get(item, 0))
			if need > 0:
				missing = true
				# 只有存在原料来源时才发布搬运任务
				if w.find_item_source(item, e.pos, need) != 0:
					_add("haul_bp", e.id, e.cell, {"item": item})
		if not missing:
			_add("construct", e.id, e.cell)

func _scan_decon() -> void:
	for id in w.decon_des:
		if w.entities.has(id):
			_add("deconstruct", id, w.entities[id].cell)

func _scan_designations() -> void:
	for c in w.chop_des:
		if w.block_cell.has(c) and w.entities.has(w.block_cell[c]):
			_add("chop", w.block_cell[c], c)
	for c in w.mine_des:
		if not w.block_cell.has(c) or not w.entities.has(w.block_cell[c]):
			continue
		# 铁矿脉受「铁器」科技门控：未研究时跳过（科技完成后重扫自动放行）
		var b = w.entities[w.block_cell[c]]
		if str(b.item_id) == "_boulder_iron" and not w.tech_done("i_iron"):
			continue
		_add("mine", w.block_cell[c], c)

## 灭火：营地周边（30 格内）的野火按距离由近到远发布，最多同时派出与殖民者数量相当的队伍，
## 避免大范围火场一次生成上百个任务把所有人手全部钉死在救火上。
func _scan_fires() -> void:
	if w.fires.is_empty():
		return
	var busy := {}
	for j in jobs.values():
		if str(j.type) == "firefight":
			busy["%d,%d" % [int(j.cell[0]), int(j.cell[1])]] = true
	var cand: Array = []
	for c in w.fires:
		var d: float = Vector2(c).distance_to(Vector2(w.home))
		if d > 30.0:
			continue
		var key := "%d,%d" % [c.x, c.y]
		if busy.has(key):
			continue
		cand.append([d, c])
	if cand.is_empty():
		return
	cand.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var slots: int = maxi(1, w.colonists.size()) - busy.size()
	for i in mini(slots, cand.size()):
		_add("firefight", 0, cand[i][1])

func _scan_farm() -> void:
	for c in w.farm_zones:
		var z: Dictionary = w.farm_zones[c]
		if z.crop != "" and not z.sown:
			_add("sow", 0, c)
		elif z.sown and float(z.g) >= 1.0:
			_add("harvest", 0, c)

func _scan_bushes() -> void:
	# Phase 5：输入改为「已结果实且落在自动采收半径内」的预筛选集合（通常十几株）。
	# 旧实现每秒遍历全部 700+ 灌木并逐个算距离，单次 rescan 就要 1 ms 以上。
	w.ensure_bush_indexes()
	for bid in w.ripe_near_bushes:
		var e = w.entities.get(int(bid))
		if e == null or not e.has_berries or w.clear_bush_des.has(e.cell):
			continue
		_add("harvest_bush" if str(e.item_id) == "_berry_bush" else "harvest_herb", e.id, e.cell)
	# 玩家用「采集」指令圈定的灌木（不限距离）
	for c in w.forage_des:
		if not w.item_index.has(c):
			continue
		for kind in ["_berry_bush", "_herb_bush"]:
			if w.item_index[c].has(kind):
				var be = w.item_index[c][kind]
				if be.has_berries:
					_add("harvest_herb" if kind == "_herb_bush" else "harvest_bush", be.id, be.cell)

## 清除灌木：玩家标记挖除的灌木（浆果/草药丛不再保留）
func _scan_clear() -> void:
	for c in w.clear_bush_des:
		if not w.item_index.has(c):
			continue
		var e = w.item_index[c]["_berry_bush"] if w.item_index[c].has("_berry_bush") \
				else w.item_index[c].get("_herb_bush")
		if e != null and is_instance_valid(e) and w.entities.has(e.id):
			_add("clear_bush", e.id, c)

func _scan_cooking() -> void:
	var target: int = w.colonists.size() * 2 + 4
	var stoves: Array = []
	for e in w.bld_list:
		if e.state == "ok" and float(Defs.BUILDINGS[e.def_id].get("cook", 0)) > 0:
			stoves.append(e)
	if stoves.is_empty():
		return
	# 灶台去重：已有 cook/butcher 任务在身（或被认领）的灶台不重复发布，
	# 否则 rescan 每秒全量补发会导致全员反复认领→中止→再认领的振荡
	var busy := {}
	for j in jobs.values():
		if j.type == "cook" or j.type == "butcher":
			busy[int(j.target)] = true
	# P1-04：
	#   ① 按「每台灶」独立判定工单，不能因为有一台灶设了工单就让其余灶台全线停产；
	#   ② 灶台没备料但地上有生食时也要发布烹饪任务——「取料」正是烹饪任务的第一阶段，
	#      否则玩家给空灶台下了工单，厨师永远等不到派工（永久死锁）。
	var have_raw_ground: bool = w.find_raw_food(Vector2(w.home)) != 0
	for s in stoves:
		if busy.has(int(s.id)):
			continue
		var has_bill: bool = not s.bills.is_empty()
		if has_bill:
			if not _cook_bill_active(s):
				continue
		else:
			# 没有工单的灶台：仅在全村熟食不足时自动补给
			if w.meals_count() >= target:
				continue
		if _stove_raw_count(s) >= 5 or have_raw_ground:
			_add("cook", s.id, s.cell)
	# 屠宰：有可屠宰尸体即可（每灶台一个）
	if w.find_corpse(Vector2(w.home)) != 0:
		for s in stoves:
			if not busy.has(int(s.id)):
				_add("butcher", s.id, s.cell)

## 灶台工单是否还想继续做炖菜（times 未完成 / maintain 库存不足 / forever）
func _cook_bill_active(stove) -> bool:
	for bill in stove.bills:
		if str(bill.get("recipe", "")) != "cook":
			continue
		if bool(bill.get("paused", false)):
			continue
		var mode := str(bill.get("mode", "forever"))
		if mode == "times" and int(bill.get("done", 0)) >= int(bill.get("qty", 1)):
			continue
		if mode == "maintain" and w.meals_count() >= int(bill.get("qty", 1)):
			continue
		return true
	return false

func _stove_raw_count(stove) -> int:
	var n := 0
	for k in stove.inv:
		if Defs.RAW_FOODS.has(str(k)):
			n += int(stove.inv[k])
	return n

# 产出上限：避免无节制生产占满储物区
const CRAFT_CAPS := {"sword": 6, "crossbow": 6, "arquebus": 4, "medicine": 12, "leather": 14, "cloth": 14,
	"work_clothes": 16, "leather_coat": 6, "leather_armor": 6, "iron_breastplate": 4, "morion": 4,
	"chicha": 8, "roasted_potato": 20}

## 选定某工艺建筑下一个可执行的配方（原料够、科技已研究、产出未超上限）
## 有玩家工单时严格按工单顺序执行；没有工单才回退到按建筑固定的自动配方顺序。
func _pick_recipe(e) -> String:
	if not e.bills.is_empty():
		for bill in e.bills:
			if bool(bill.get("paused", false)):
				continue
			var rid := str(bill.get("recipe", ""))
			if rid == "" or not Defs.RECIPES.has(rid):
				continue
			if not w.tech_done(str(Defs.RECIPE_TECH.get(rid, ""))):
				continue
			var mode := str(bill.get("mode", "forever"))
			if mode == "times" and int(bill.get("done", 0)) >= int(bill.get("qty", 1)):
				continue
			var r0: Dictionary = Defs.RECIPES[rid]
			if mode == "maintain":
				var out_ok := true
				for k in r0["out"]:
					# count_item 已包含建筑库存，不能再加一次 e.inv（P1-05 双倍计数）
					if w.count_item(k) >= int(bill.get("qty", 1)):
						out_ok = false
						break
				if not out_ok:
					continue
			if _can_craft(e, r0):
				return rid
		return ""
	var order := {
		"smoker": ["smoke", "smoke_fish"], "tannery": ["tan", "clothes", "leather_coat", "leather_armor"],
		"apothecary": ["apothecary"], "forge": ["forge_sword", "forge_crossbow", "forge_arquebus",
			"forge_breastplate", "forge_morion"],
	}
	for rid in order.get(str(e.def_id), []):
		if not w.tech_done(str(Defs.RECIPE_TECH.get(rid, ""))):
			continue
		var r: Dictionary = Defs.RECIPES[rid]
		var ok := true
		for k in r["in"]:
			# count_item 已包含建筑库存（含本台），不能重复叠加
			if w.count_item(k) < int(r["in"][k]):
				ok = false
				break
		if ok:
			for k in r["out"]:
				if CRAFT_CAPS.has(k) and w.count_item(k) >= int(CRAFT_CAPS[k]):
					ok = false
					break
		if ok:
			return rid
	return ""

## 原料是否充足（不计产出上限：工单由玩家显式指定要产多少）
## count_item 已统计全部地面堆 + 所有建筑库存，不能再加一次 e.inv（P1-05）
func _can_craft(e, r: Dictionary) -> bool:
	for k in r["in"]:
		if w.count_item(k) < int(r["in"][k]):
			return false
	return true

func _scan_crafts() -> void:
	var busy := {}
	for j in jobs.values():
		if str(j.type) == "craft":
			busy[int(j.target)] = true
	for e in w.bld_list:
		if e.state != "ok" or not Defs.BUILDINGS[e.def_id].has("craft"):
			continue
		if busy.has(int(e.id)):
			continue
		var rid := _pick_recipe(e)
		if rid != "":
			_add("craft", e.id, e.cell, {"recipe": rid})

func _scan_research() -> void:
	# 有制图研究台且当前有研究目标 → 发布研究任务（每周期一个，多人接力）
	if w.research_target == "" or not w.tech_available(w.research_target):
		return
	var table = null
	for e in w.bld_list:
		if e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("research", false)):
			table = e
			break
	if table == null:
		return
	for j in jobs.values():
		if str(j.type) == "research":
			return
	_add("research", int(table.id), table.cell)

func _scan_haul() -> void:
	for gid in w.ground_item_ids:
		var e = w.entities.get(int(gid))
		if e == null:
			continue
		# 人类尸体只走安葬流程，不进储物区
		if e.item_id == "corpse_human":
			continue
		if int(e.count) <= int(e.reserved):
			continue
		# P1-06：库内物品也要能被重新搬运。
		# 旧实现直接 `if stock_zones.has(cell): continue`，导致调整过滤器/优先级后，
		# 以及食物腐坏成 rotten 之后，物品永远留在不合适的储物格里无人处理。
		if w.stock_zones.has(e.cell):
			var cur_ok: bool = w.stock_accepts(e.cell, str(e.item_id))
			var cur_pri: int = int(w.stock_cfg.get(e.cell, {}).get("pri", 2))
			var dst: Vector2i = w.find_stock_dest(e.item_id, int(e.count), e.cell, e.cell)
			if dst == Vector2i(-1, -1):
				continue
			var dst_pri: int = int(w.stock_cfg.get(dst, {}).get("pri", 2))
			# 当前格不再接受它 → 必须搬走；仍接受但存在更高优先级的库位 → 也可搬
			if cur_ok and dst_pri <= cur_pri:
				continue
			_add("haul", e.id, e.cell)
			continue
		if w.find_stock_dest(e.item_id, int(e.count), e.cell) == Vector2i(-1, -1):
			continue
		_add("haul", e.id, e.cell)

func _scan_medical() -> void:
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead:
			continue
		# 倒地且没躺在（自己认领的）床上 → 救援
		var in_bed_now: bool = p.bed_id != 0 and w.entities.has(p.bed_id) \
				and int(w.entities[p.bed_id].bed_user) == int(p.id)
		if p.downed and not in_bed_now:
			_add("rescue", pid, p.cell)
		# 受伤且未在治疗冷却 → 治疗
		# P1-10：判据改为「生命不满 / 有流血 / 有感染 / 有病」，不再只看 hp<75%，
		# 否则一个 76% 生命却在流血感染的殖民者永远不会被治疗。
		elif int(p.tended_until) <= w.t and _needs_medical(p):
			_add("tend", pid, p.cell)

## 外科手术工单（Phase 5）：已排队的手术在「有手术台 + 部位仍残废」时发布给医师。
func _scan_surgery() -> void:
	if w.surgery_orders.is_empty():
		return
	var table = w.find_surgery_table()
	if table == null:
		return
	for pid in w.surgery_orders:
		var pt = w.entities.get(int(pid))
		if pt == null or pt.dead:
			continue
		var part := str(w.surgery_orders[int(pid)].get("part", ""))
		if part == "" or pt.prosthetics.has(part) or float(pt.health_parts.get(part, 1.0)) > 0.0:
			continue
		_add("surgery", int(pid), table.cell, {"part": part, "table": table.id})

## 押送俘虏（Phase 5 牢房）：已下达押送令且俘虏仍倒地时，发布 escort 工单给看守。
func _scan_escort() -> void:
	if w.escort_orders.is_empty():
		return
	for pid in w.escort_orders.keys():
		var pr = w.entities.get(int(pid))
		var bed = w.entities.get(int(w.escort_orders[int(pid)]))
		if pr == null or pr.dead or not bool(pr.downed) or int(pr.faction) != 1 \
				or w.captives.has(int(pid)) or bed == null or bed.state != "ok" \
				or not w.is_prison_bed(int(bed.id)):
			w.escort_orders.erase(pid)
			continue
		# v2.10：已在别人囚车队列里的俘虏不再重复派工
		if w.carried_by(int(pid)) != 0:
			continue
		_add("escort", int(pid), pr.cell, {"bed": int(bed.id)})

## 该殖民者是否需要医生（生命损失、流血、感染、疾病任一成立）
func _needs_medical(p) -> bool:
	if float(p.hp) < float(p.max_hp) * 0.75:
		return true
	if Health.bleeding(p) > 0.0 or Health.infected(p):
		return true
	if p.diseases != null and not p.diseases.is_empty():
		return true
	# 有未包扎的伤口也要处理（即使生命还高）
	for inj in p.injuries:
		if int(inj.get("band", 0)) == 0:
			return true
	return false

func _scan_hunt() -> void:
	for id in w.hunt_des:
		var a = w.entities.get(id)
		if a != null and a.etype == "animal" and a.hp > 0:
			_add("hunt", id, a.cell)

func _scan_tame() -> void:
	# 驯化：标记的野兽，备料（玉米/木薯/浆果）+ 喂食
	for id in w.tame_des:
		var a = w.entities.get(id)
		if a != null and a.etype == "animal" and a.hp > 0 and not bool(a.domestic):
			_add("tame", id, a.cell)

func _scan_slaughter() -> void:
	# 屠宰家畜：与 butcher 同属烹饪优先级
	for id in w.slaughter_des:
		var a = w.entities.get(id)
		if a != null and a.etype == "animal" and a.hp > 0:
			_add("slaughter", id, a.cell)

func _scan_fishing() -> void:
	# 捕鱼点：冷却已过即可出工（防竭泽）；同一渔场不重复发布
	var busy := {}
	for j in jobs.values():
		if str(j.type) == "fish":
			busy["%d,%d" % [int(j.cell[0]), int(j.cell[1])]] = true
	for c in w.fish_des:
		if w.t >= int(w.fish_cd.get(c, 0)) \
				and not busy.has("%d,%d" % [int(c.x), int(c.y)]):
			_add("fish", 0, c)

func _scan_bury() -> void:
	# 人类尸体 + 有空坟墓 → 安葬任务
	for cid in w.corpse_ids:
		var c = w.entities.get(int(cid))
		if c == null or c.item_id != "corpse_human":
			continue
		if Vector2(c.cell).distance_to(Vector2(w.home)) > 40.0:
			continue
		var g = w.nearest_free_grave(c.cell)
		if g != null:
			_add("bury", c.id, c.cell, {"grave": g.id, "who": c.get_meta("who", "逝者")})

func _scan_train() -> void:
	# 白天且无威胁时，技能较低的殖民者可以去训练桩练级
	if w.count_faction(1) > 0 or w.colonists.size() < 2:
		return
	var hour: float = w.day_frac() * 24.0
	if hour < 8.0 or hour > 18.0:
		return
	var dummies: Array = []
	for e in w.bld_list:
		if e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("train", false)):
			dummies.append(e)
	if dummies.is_empty():
		return
	# 预约制：每人最多挂一个自己的训练任务，避免同灶台抢站位；
	# 已在练（或已认领）就不再发布，直到完成或被释放
	var pending := {}
	for j in jobs.values():
		if str(j.type) == "train" and int(j.get("pawn", 0)) != 0:
			pending[int(j.pawn)] = true
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead or p.downed or p.sleeping or p.drafted or pending.has(int(pid)):
			continue
		var sk := "melee" if int(p.skill("melee")) <= int(p.skill("shooting")) else "shooting"
		if int(p.skill(sk)) >= 8:
			continue
		if not p.carried.is_empty():
			continue
		var dm = dummies[w.rng.randi_range(0, dummies.size() - 1)]
		_add("train", dm.id, dm.cell, {"pawn": pid, "sk": sk})

func _scan_stove_inv() -> void:
	# 灶台/工艺建筑库存搬到储物区（烹饪产出与误存的原料都入库统一管理）
	for e in w.bld_list:
		if e.state != "ok":
			continue
		var is_cook: bool = float(Defs.BUILDINGS[e.def_id].get("cook", 0)) > 0.0
		var is_craft: bool = Defs.BUILDINGS[e.def_id].has("craft")
		if not is_cook and not is_craft:
			continue
		# 工艺建筑：只保留「正在做/即将被自动选中」的配方原料，其余全部运回储物区
		var keep := {}
		if is_cook:
			# 灶台保留生食（烹饪原料）；熟食等其它物品照常入库
			for k in Defs.RAW_FOODS:
				keep[str(k)] = true
		for bill in e.bills:
			if bool(bill.get("paused", false)):
				continue
			var brid := str(bill.get("recipe", ""))
			if Defs.RECIPES.has(brid):
				for k in Defs.RECIPES[brid]["in"]:
					keep[str(k)] = true
		if e.bills.is_empty() and is_craft:
			# P1-05：无工单的工艺台不再死守整套自动配方原料。
			# 旧实现把皮革/生肉等原料长期锁在台内，别的工位（锻炉制弩、熏制台）永远取不到，
			# 于是「备料→找不到原料→中止」每秒循环。这里只保留当前自动选中的那一份配方原料。
			var auto_rid := _pick_recipe(e)
			if Defs.RECIPES.has(auto_rid):
				for k in Defs.RECIPES[auto_rid]["in"]:
					keep[str(k)] = true
		for k in e.inv.keys():
			if int(e.inv[k]) <= 0:
				continue
			# 烹饪原料留在灶台：正在烧（或等着烧）时搬走会造成原料/库存来回倒腾
			if is_cook and Defs.RAW_FOODS.has(str(k)):
				continue
			if keep.has(k):
				continue
			if w.find_stock_dest(k, int(e.inv[k]), e.cell) != Vector2i(-1, -1):
				_add("haul_inv", e.id, e.cell, {"item": k})

func acquire(p, work: String) -> Dictionary:
	w._perf_count("acquire")
	var pt: int = w._perf_now()
	var result := _acquire_impl(p, work)
	w._perf_mark("b_acquire", pt)
	return result

func _acquire_impl(p, work: String) -> Dictionary:
	var types: Array = WORK_TYPES.get(work, [])
	var best: Dictionary = {}
	var bd := 1e18
	var now := int(w.t)
	var fails: Dictionary = p.get_meta("nav_fails", {})
	for j in jobs.values():
		if int(j.claimed) != 0 or not types.has(j.type):
			continue
		# 此前寻路失败的目标：短时间内不再认领，避免原地反复中止卡死
		# P1-10：target==0 的任务没有 "t0" 键，不能因为格子坐标以外的原因被连坐
		var jtgt: int = int(j.get("target", 0))
		if jtgt != 0 and int(fails.get("t%d" % jtgt, 0)) > now:
			continue
		if j.has("cell") and int(fails.get("c%d,%d" % [int(j.cell[0]), int(j.cell[1])], 0)) > now:
			continue
		if not w.job_valid(p, j):
			continue
		# 避难模式：未征召平民只接安全区内的工作（救援/治疗/安葬除外）
		if w.shelter_restricted(p) and not (str(j.type) in ["rescue", "tend", "bury"]):
			var jc: Vector2i = Vector2i(_job_pos(j))
			if not w.area_allows(p, jc):
				continue
		if j.type == "hunt" and (p.weapon == "" or not bool(p.weapon_stats().ranged)):
			continue
		# 外科手术：伤员不能给自己开刀
		if str(j.type) == "surgery" and int(j.get("target", 0)) == int(p.id):
			continue
		if j.type == "haul_bp" and int(j.get("reserved_n", 0)) > 0:
			continue
		if j.type == "train":
			if int(j.get("pawn", 0)) != int(p.id) or int(j.get("claimed", 0)) != 0:
				continue
		var pos: Vector2 = _job_pos(j)
		var d: float = pos.distance_to(p.pos)
		if d < bd:
			bd = d
			best = j
	if not best.is_empty():
		best.claimed = p.id
		return best.duplicate()
	return {}

func _job_pos(j: Dictionary) -> Vector2:
	if w.entities.has(j.target):
		return w.entities[j.target].pos
	return Vector2(int(j.cell[0]), int(j.cell[1])) + Vector2(0.5, 0.5)

func release_for(ent_id: int) -> void:
	for id in jobs.keys():
		if int(jobs[id].get("target", -1)) == ent_id:
			jobs.erase(id)
