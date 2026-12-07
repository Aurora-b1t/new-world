extends RefCounted

## 生产类任务：建造/拆除/砍伐/挖掘/灭火/农田/采集/驯养/屠宰/捕鱼/狩猎/研究。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const DT := 0.1

const AI := preload("res://scripts/sim/pawn_ai.gd")
const Move := preload("res://scripts/sim/ai/pawn_move.gd")
const Combat := preload("res://scripts/sim/ai/pawn_combat.gd")

static func _do_construct(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld":
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		# 站在相邻格施工（工作范围+1），不站上蓝图格，建成后无需再被弹出
		AI._approach(w, p, b.cell, "work", float(Defs.BUILDINGS[b.def_id].work), true)
		return
	b.build_progress = minf(1.0, b.build_progress + AI._work_rate(w, p) * DT / maxf(0.1, float(p.job.need)))
	if b.build_progress >= 1.0:
		w.finish_construct(b)
		w.finish_work(p, "construct")
		AI._finish(w, p)

static func _do_deconstruct(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld":
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, b.cell, "work", 2.5)
		return
	if AI._progress(w, p):
		w.finish_deconstruct(b)
		w.finish_work(p, "construct")

static func _do_chop(w, p) -> void:
	var tr = w.entities.get(p.job.target)
	if tr == null or tr.etype != "item" or tr.item_id != "_tree":
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, tr.cell, "work", 4.0)
		return
	if AI._progress(w, p):
		w.finish_chop(tr)
		w.finish_work(p, "plants")

static func _do_mine(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "item" \
			or not (str(b.item_id) in ["_boulder", "_boulder_gold", "_boulder_iron"]):
		AI._abort(w, p)
		return
	if str(b.item_id) == "_boulder_iron" and not w.tech_done("i_iron"):
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, b.cell, "work", 5.0)
		return
	if AI._progress(w, p):
		w.finish_mine(b)
		w.finish_work(p, "construct")

## 灭火：走到火格相邻处扑打（火格通常是树木，本身不可站立），耗时随火势固定 3 秒
static func _do_firefight(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.fires.has(c):
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, c, "work", 3.0, true)
		return
	if AI._progress(w, p):
		w.extinguish_fire(c, p)

static func _do_sow(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.farm_zones.has(c) or str(w.farm_zones[c].crop) == "" or w.farm_zones[c].sown:
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, c, "work", 1.6)
		return
	if AI._progress(w, p):
		w.farm_zones[c].sown = true
		w.farm_zones[c].g = 0.0
		w.finish_work(p, "plants")

static func _do_harvest(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.farm_zones.has(c):
		AI._abort(w, p)
		return
	var z: Dictionary = w.farm_zones[c]
	if z.crop == "" or float(z.g) < 1.0:
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, c, "work", 2.2)
		return
	if AI._progress(w, p):
		var crop: Dictionary = Defs.CROPS[z.crop]
		w.add_item(crop.yield_item, int(crop.yield_n), c)
		w.farm_zones[c].sown = false
		w.farm_zones[c].g = 0.0
		w.finish_work(p, "plants")

static func _do_harvest_bush(w, p) -> void:
	var bush = w.entities.get(p.job.target)
	if bush == null or bush.etype != "item" \
			or (bush.item_id != "_berry_bush" and bush.item_id != "_herb_bush"):
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, bush.cell, "work", 2.0)
		return
	if AI._progress(w, p):
		w.add_item("berries" if str(bush.item_id) == "_berry_bush" else "herbs", 8 if str(bush.item_id) == "_berry_bush" else 4, bush.cell)
		bush.has_berries = false
		bush.regrow = 0.0
		w._unmark_bush(int(bush.id))
		w.mark_dirty(bush.id)
		w.flora_changed.append([bush.cell, str(bush.item_id)])
		w.finish_work(p, "plants")

## 清除灌木：彻底挖掉（玩家不想让营地周围一直长着灌木丛）
static func _do_clear_bush(w, p) -> void:
	var bush = w.entities.get(p.job.target)
	if bush == null or bush.etype != "item" \
			or (bush.item_id != "_berry_bush" and bush.item_id != "_herb_bush") \
			or not w.clear_bush_des.has(bush.cell):
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, bush.cell, "work", 1.5)
		return
	if AI._progress(w, p):
		w.clear_bush_des.erase(bush.cell)
		w.remove_entity(bush)
		w.finish_work(p, "plants")

## 驯化：背料→走近→喂食，循环至驯服（tame_feeds 次）
static func _do_tame(w, p) -> void:
	var a = w.entities.get(p.job.target)
	if a == null or a.etype != "animal" or bool(a.domestic) or not w.tame_des.has(p.job.target):
		AI._abort(w, p)
		return
	var goal: int = int(Defs.ANIMALS[a.species].get("tame_feeds", 3))
	if int(a.tame_prog) >= goal:
		w.finish_tame(a)
		w.finish_work(p, "shooting")
		AI._finish(w, p)
		return
	var stage: String = str(p.job.get("stage", "fetch"))
	if stage == "fetch":
		# 手里有饲料就直接去喂；拿着无关物资先放下
		# P1-10：判据从「≥2 份」放宽到「≥1 份」。旧实现只剩 1 份饲料时会
		# 「取 1 份 → 因不足 2 份退回 fetch → 放下 → 再取同一份」无限循环。
		if not p.carried.is_empty() and int(p.carried[1]) >= 1 \
				and str(p.carried[0]) in ["corn", "cassava", "berries"]:
			p.job.stage = "goto"
			return
		if not p.carried.is_empty():
			w.add_item(str(p.carried[0]), int(p.carried[1]), p.cell)
			p.carried = []
		var fid := 0
		for fitem in ["corn", "cassava", "berries"]:
			fid = w.find_item_source(str(fitem), p.pos, 2)
			if fid != 0:
				p.job.set("item", str(fitem))
				break
		if fid == 0:
			AI._abort(w, p)
			w.push_event("没有可供驯化的饲料（玉米/木薯/浆果）。", "info", false)
			return
		var src = w.entities.get(fid)
		if p.cell == src.cell and p.path.is_empty():
			if p.carried.is_empty():
				var take: int = mini(int(src.count) - int(src.reserved), 4)
				if take <= 0:
					AI._abort(w, p)
					return
				p.carried = [str(src.item_id), take]
				w.take_from_item(src, take)
			p.job.stage = "goto"
		elif p.path.is_empty():
			var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
			if dst == Vector2i(-1, -1) or not Move._goto(w, p, dst):
				return
	elif stage == "goto":
		var a2 = w.entities.get(p.job.target)
		if a2 == null or a2.etype != "animal":
			AI._abort(w, p)
			return
		# 走到动物相邻格（动物会走动，每轮重找）
		var adj: Vector2i = w.nearest_adjacent(a2.cell, p.cell)
		if adj == Vector2i(-1, -1):
			Move._mark_nav_fail(w, p)
			AI._abort(w, p)
			return
		if p.cell == adj and p.path.is_empty():
			if p.carried.is_empty() or int(p.carried[1]) < 1:
				p.job.stage = "fetch"
				return
			p.job.stage = "feed"
			p.job.wt = 0.0
			p.job.need = 2.0
			return
		if p.path.is_empty():
			if not Move._goto(w, p, adj):
				return
	elif stage == "feed":
		var a3 = w.entities.get(p.job.target)
		if a3 == null or a3.etype != "animal":
			AI._abort(w, p)
			return
		if p.cell != w.nearest_adjacent(a3.cell, p.cell) or p.carried.is_empty():
			p.job.stage = "goto"
			return
		# 喂一份：工作进度累计（不用 _progress，任务保持认领直到驯服）
		p.job.wt += AI._work_rate(w, p) * DT
		if float(p.job.wt) >= float(p.job.need):
			# 以「累计投入的饲料单位」计一次有效喂食（2 单位 = 1 次），
			# 只有 1 单位时也照常消耗并累计，不会反复退还。
			var use: int = mini(2, int(p.carried[1]))
			p.carried[1] = int(p.carried[1]) - use
			if int(p.carried[1]) <= 0:
				p.carried = []
			p.job.fed = int(p.job.get("fed", 0)) + use
			if int(p.job.fed) >= 2:
				p.job.fed = 0
				a3.tame_prog = int(a3.tame_prog) + 1
			p.job.wt = 0.0
			p.job.stage = "goto"

## 屠宰家畜：走近后动刀，原地留下兽尸
static func _do_slaughter(w, p) -> void:
	var a = w.entities.get(p.job.target)
	if a == null or a.etype != "animal" or not bool(a.domestic) or not w.slaughter_des.has(p.job.target):
		AI._abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		var adj: Vector2i = w.nearest_adjacent(a.cell, p.cell)
		if adj == Vector2i(-1, -1):
			Move._mark_nav_fail(w, p)
			AI._abort(w, p)
			return
		if p.cell == adj and p.path.is_empty():
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 2.0
			return
		if p.path.is_empty():
			if not Move._goto(w, p, adj):
				return
		return
	if p.cell != w.nearest_adjacent(a.cell, p.cell):
		p.job.stage = "goto"
		return
	if AI._progress(w, p):
		w.slaughter_animal(a)
		w.finish_work(p, "cook")

## 捕鱼：站到水边相邻陆地，下网一段时间收鱼（冷却由 world.fish_cd 控制）
static func _do_fish(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.fish_des.has(c) or w.terrain[w.idx(c)] != Defs.T_WATER:
		AI._abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		var shore: Vector2i = w.nearest_adjacent(c, p.cell)
		if shore == Vector2i(-1, -1):
			Move._mark_nav_fail(w, p)
			AI._abort(w, p)
			return
		if p.cell == shore and p.path.is_empty():
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 6.0
			return
		if p.path.is_empty():
			if not Move._goto(w, p, shore):
				return
		return
	if w.nearest_adjacent(c, p.cell) != p.cell:
		p.job.stage = "goto"
		return
	if AI._progress(w, p):
		w.finish_fish(c, p.cell)
		w.finish_work(p, "shooting")

static func _do_hunt(w, p) -> void:
	var a = w.entities.get(p.job.target)
	if a == null or a.etype != "animal" or a.hp <= 0:
		AI._abort(w, p)
		return
	var ws: Dictionary = p.weapon_stats()
	if not bool(ws.ranged):
		AI._abort(w, p)
		return
	var dist: float = p.pos.distance_to(a.pos)
	if dist <= Combat.eff_range(w, p) - 0.5 and w.los_clear_v(p.pos, a.pos):
		p.path.clear()
		Combat.try_attack(w, p, a)
		return
	# 保持射程走位：瞄准点为「目标位置向自己回退 (射程-1.5)」处
	p.think_cd -= DT
	if p.think_cd <= 0.0 and p.path.is_empty():
		p.think_cd = 1.0
		var standoff := float(ws.range) - 1.5
		var dirv: Vector2 = p.pos - a.pos
		if dirv.length() < 0.5:
			dirv = Vector2(1, 0)
		var aim := Vector2(a.pos + dirv.normalized() * standoff)
		var dst: Vector2i = w.clamp_cell(Vector2i(int(floor(aim.x)), int(floor(aim.y))))
		dst = w.find_nearby_passable(dst, 4)
		if dst == Vector2i(-1, -1):
			dst = w.nearest_adjacent(a.cell, p.cell)
		if dst == Vector2i(-1, -1):
			Move._mark_nav_fail(w, p)
			AI._abort(w, p)
			return
		if not Move._goto(w, p, dst):
			return
		if p.path.is_empty():
			var near: Vector2i = w.nearest_adjacent(a.cell, p.cell)
			if near != Vector2i(-1, -1) and near != p.cell:
				if not Move._goto(w, p, near):
					return
			elif near == p.cell:
				pass  # 已贴身：等冷却转好直接射
			else:
				Move._mark_nav_fail(w, p)
				AI._abort(w, p)

static func _do_research(w, p) -> void:
	# 在制图研究台前伏案研究：每完成一段累积研究点
	var tb = w.entities.get(p.job.target)
	if tb == null or tb.etype != "bld":
		AI._abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		AI._approach(w, p, tb.cell, "work", 25.0, true)
		return
	if AI._progress(w, p):
		w.add_research_points(25.0)
		w.finish_work(p, "intellect")
