extends RefCounted
## pawn 行为逻辑：需求、移动、任务执行、战斗、袭击者AI。
## 全部为静态函数，w=SimWorld，p=pawn 实例。

const DT := 0.1
const AI := preload("res://scripts/sim/pawn_ai.gd")

static func tick(w, p) -> void:
	if p.dead:
		return
	_needs(w, p)
	if p.downed:
		_downed(w, p)
		return
	if p.sleeping:
		_sleeping(w, p)
		return
	if p.faction == 1:
		if p.attack_cd > 0.0:
			p.attack_cd -= DT
		_raider_ai(w, p)
		_move(w, p)
		return
	if p.faction == 2:
		_merchant_ai(w, p)
		_move(w, p)
		return
	if p.attack_cd > 0.0:
		p.attack_cd -= DT
	if p.drafted:
		_draft_orders(w, p)
		_move(w, p)
		return
	# 精神崩溃：乱走，不理会任何工作
	if p.breaking:
		if w.t >= p.break_until:
			p.breaking = false
			p.mood = minf(100.0, p.mood + 15.0)
			w.push_event("%s 从恍惚中恢复了。" % p.display_name(), "info", false)
		else:
			_break_wander(w, p)
			_move(w, p)
			return
	if _threat_reaction(w, p):
		_move(w, p)
		return
	_job_tick(w, p)
	_move(w, p)

# ---------------------------------------------------------------- 需求
static func _needs(w, p) -> void:
	p.hunger = maxf(0.0, p.hunger - 0.028)
	if p.hunger <= 0.0:
		p.hp -= 0.05
		_check_death(w, p)
	var in_bed: bool = p.bed_id != 0 and w.entities.has(p.bed_id)
	if p.sleeping:
		p.sleep = minf(100.0, p.sleep + (0.21 if in_bed else 0.085))
		if p.hp < p.max_hp:
			p.hp = minf(p.max_hp, p.hp + (0.07 if in_bed else 0.035))
	elif p.downed:
		p.sleep = maxf(0.0, p.sleep - 0.014)
		if p.hp < p.max_hp:
			p.hp = minf(p.max_hp, p.hp + 0.05)
	else:
		p.sleep = maxf(0.0, p.sleep - 0.035)
		if p.hp < p.max_hp:
			p.hp = minf(p.max_hp, p.hp + 0.02)
	# 睡眠管理
	if not p.sleeping and not p.downed and p.sleep < 1.0:
		_start_sleep(w, p, true)
	elif not p.sleeping and not p.downed and not p.drafted and p.faction == 0 and p.sleep < 28.0:
		_start_sleep(w, p, false)
	# 心情（仅殖民者）
	if p.faction == 0:
		_mood_tick(w, p)

static func _mood_tick(w, p) -> void:
	# 过期事件增益
	if not p.mood_buffs.is_empty():
		p.mood_buffs = p.mood_buffs.filter(func(b): return int(b.until) > w.t)
	# 连续状态因素
	var target: float = Defs.MOOD_BASELINE
	for b in p.mood_buffs:
		target += float(b.val)
	if p.hunger < 30.0:
		target -= 12.0
	if p.sleep < 25.0:
		target -= 8.0
	if p.hp < p.max_hp * 0.7:
		target -= 12.0
	if p.downed:
		target -= 20.0
	if w.weather == "rain":
		target -= 3.0
	var in_bed: bool = p.bed_id != 0 and w.entities.has(p.bed_id)
	if p.sleeping:
		target += 4.0 if in_bed else -4.0
	target = clampf(target, 0.0, 100.0)
	p.mood = move_toward(p.mood, target, 3.0 * DT)
	# 崩溃判定（每秒一次）
	p.set_meta("mood_check", float(p.get_meta("mood_check", 0.0)) - DT)
	if float(p.get_meta("mood_check", 0.0)) <= 0.0:
		p.set_meta("mood_check", 1.0)
		if not p.breaking and not p.drafted and not p.downed and p.mood < 20.0 and w.rng.randf() < 0.06:
			p.breaking = true
			p.break_until = w.t + int(w.DAY_TICKS * 0.25)
			if not p.job.is_empty():
				w.release_job(p)
				p.job = {}
			w.push_event("%s 精神崩溃了！他失魂落魄地游荡着……" % p.display_name(), "danger")

static func _break_wander(w, p) -> void:
	if p.path.is_empty():
		var c: Vector2i = w.clamp_cell(p.cell + Vector2i(w.rng.randi_range(-8, 8), w.rng.randi_range(-8, 8)))
		var spot: Vector2i = w.find_nearby_passable(c, 3)
		if spot != Vector2i(-1, -1):
			path_towards(w, p, spot)

static func _start_sleep(w, p, forced: bool) -> void:
	if p.job.has("type"):
		w.release_job(p)
	var bed = w.find_free_bed(p.cell) if not forced else null
	if bed != null:
		p.bed_id = bed.id
		bed.bed_user = p.id
		p.path = w.find_path(p.cell, bed.cell, p)
		if p.path.is_empty():
			p.cell = bed.cell
			p.pos = Vector2(bed.cell) + Vector2(0.5, 0.5)
			p.sleeping = true
			return
		p.set_meta("goto_bed", true)
	else:
		p.sleeping = true

static func _sleeping(w, p) -> void:
	# 饿醒 / 危险逼近时惊醒
	if p.hunger <= 2.0:
		_wake(w, p)
		return
	if p.faction == 0:
		var thr = w.nearest_hostile(p.pos, 4.5)
		if thr != null:
			_wake(w, p)
			return
	_check_wake(w, p)

static func _check_wake(w, p) -> void:
	if p.sleep >= 99.0:
		_wake(w, p)

static func _wake(w, p) -> void:
	p.sleeping = false
	if p.bed_id != 0 and w.entities.has(p.bed_id):
		w.entities[p.bed_id].set("bed_user", 0)
	p.bed_id = 0
	p.set_meta("goto_bed", false)

static func _downed(w, p) -> void:
	if p.hp >= 38.0:
		p.downed = false

# ---------------------------------------------------------------- 移动
static func _move(w, p) -> void:
	if p.path.is_empty():
		return
	var step: float = p.move_speed() * DT
	var guard := 0
	while step > 0.0001 and not p.path.is_empty():
		guard += 1
		if guard > 40:
			break
		var nxt: Vector2i = p.path[0]
		if not w.pawn_can_enter(nxt, p):
			# 路径被新建筑挡住：重新寻路
			var dst: Vector2i = p.path[p.path.size() - 1]
			p.path = w.find_path(p.cell, dst, p)
			if p.path.is_empty():
				return
			continue
		var target: Vector2 = Vector2(nxt) + Vector2(0.5, 0.5)
		var to: Vector2 = target - p.pos
		var d: float = to.length()
		if d <= step:
			p.pos = target
			p.cell = nxt
			p.path.pop_front()
			step -= d
		else:
			p.pos += to.normalized() * step
			step = 0.0
	if p.path.is_empty() and p.has_meta("goto_bed") and p.get_meta("goto_bed"):
		p.set_meta("goto_bed", false)
		p.sleeping = true
	# 搬运中的倒地者跟随
	if p.carrying_pawn != 0:
		var tp = w.entities.get(p.carrying_pawn)
		if tp != null:
			tp.cell = p.cell
			tp.pos = p.pos
			tp.rpos = p.pos

static func path_towards(w, p, dst: Vector2i) -> void:
	if p.path.is_empty() or p.path[p.path.size() - 1] != dst:
		p.path = w.find_path(p.cell, dst, p)

# ---------------------------------------------------------------- 战斗
static func try_attack(w, p, target) -> void:
	if p.attack_cd > 0.0:
		return
	var ws: Dictionary = p.weapon_stats()
	var dist: float = p.pos.distance_to(target.pos)
	if dist > float(ws.range):
		return
	if bool(ws.ranged) and not w.los_clear_v(p.pos, target.pos):
		return
	p.attack_cd = float(ws.cd)
	if bool(ws.ranged):
		if str(p.weapon) == "arquebus":
			w.push_fx({"k": "flash", "a": p.pos})
			w.push_fx({"k": "shot", "a": p.pos, "b": target.pos})
		else:
			w.push_fx({"k": "arrow", "a": p.pos, "b": target.pos})
	var skill_key := "shooting" if bool(ws.ranged) else "melee"
	var acc: float = float(ws.acc) * (0.72 + p.skill(skill_key) * 0.05)
	if bool(ws.ranged) and p.has_trait("shooter"):
		acc = minf(0.97, acc * 1.15)
	if w.rng.randf() > acc:
		w.push_fx({"k": "miss", "a": p.pos, "b": target.pos})
		return
	var dmg: float = float(ws.dmg) * w.rng.randf_range(0.85, 1.15)
	w.apply_damage(target, dmg, p)

static func _threat_reaction(w, p) -> bool:
	var thr = w.nearest_hostile(p.pos, 9.0)
	if thr == null:
		p.combat_target = 0
		return false
	# 徒手平民：不送死，逃离威胁
	if p.faction == 0 and p.weapon == "":
		if p.pos.distance_to(thr.pos) < 5.5:
			p.combat_target = thr.id
			_flee_threat(w, p, thr)
			return true
		return false
	p.combat_target = thr.id
	var ws: Dictionary = p.weapon_stats()
	var dist: float = p.pos.distance_to(thr.pos)
	if bool(ws.ranged):
		if dist <= float(ws.range) and w.los_clear_v(p.pos, thr.pos):
			p.path.clear()
			try_attack(w, p, thr)
			return true
		if p.skill("melee") >= p.skill("shooting") + 3 and dist < 7.0:
			_melee_chase(w, p, thr)
			return true
		return false  # 有枪但不在射程内：继续干自己的活
	if dist <= float(ws.range):
		try_attack(w, p, thr)
		return true
	if dist < 9.0:
		_melee_chase(w, p, thr)
		return true
	return false

static func _flee_threat(w, p, thr) -> void:
	var dir := Vector2i(signi(p.cell.x - thr.cell.x), signi(p.cell.y - thr.cell.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i(w.rng.randi_range(-1, 1), w.rng.randi_range(-1, 1))
	var dst: Vector2i = w.find_nearby_passable(w.clamp_cell(p.cell + dir * 6), 3)
	if dst != Vector2i(-1, -1) and p.path.is_empty():
		path_towards(w, p, dst)

static func _melee_chase(w, p, thr) -> void:
	if p.faction == 0 and Vector2(p.cell).distance_to(Vector2(w.home)) > 18.0:
		p.path.clear()
		return
	p.think_cd -= DT
	if p.think_cd <= 0.0:
		p.think_cd = 1.0
		var dst: Vector2i = w.nearest_adjacent(thr.cell, p.cell)
		if dst != Vector2i(-1, -1):
			path_towards(w, p, dst)
	var dist: float = p.pos.distance_to(thr.pos)
	if dist <= float(p.weapon_stats().range):
		p.path.clear()
		try_attack(w, p, thr)

static func _draft_orders(w, p) -> void:
	if p.order_target != 0:
		var t = w.entities.get(p.order_target)
		if t == null or t.get("dead") or (t.etype == "pawn" and t.downed) or (t.etype == "animal" and t.hp <= 0):
			p.order_target = 0
			return
		var ws: Dictionary = p.weapon_stats()
		var dist: float = p.pos.distance_to(t.pos)
		var in_r: bool = dist <= float(ws.range) and (not bool(ws.ranged) or w.los_clear_v(p.pos, t.pos))
		if in_r:
			p.path.clear()
			try_attack(w, p, t)
		else:
			_melee_chase(w, p, t)
	elif p.order_cell.x >= 0:
		if p.cell == p.order_cell or (p.path.is_empty() and p.pos.distance_to(Vector2(p.order_cell) + Vector2(0.5, 0.5)) < 1.2):
			p.order_cell = Vector2i(-1, -1)
		elif p.path.is_empty():
			path_towards(w, p, p.order_cell)

# ---------------------------------------------------------------- 任务系统
static func _job_tick(w, p) -> void:
	# 饥饿优先
	if p.hunger < 52.0 and (p.job.is_empty() or p.job.type != "eat"):
		if not p.job.is_empty():
			w.release_job(p)
		var fid: int = w.find_food(p.pos)
		if fid != 0:
			p.job = {"type": "eat", "target": fid, "stage": "goto"}
		# 找不到食物就继续干活（饿着）
	if p.job.is_empty():
		_think(w, p)
		if p.job.is_empty():
			_idle(w, p)
		return
	if not w.job_valid(p, p.job):
		if not p.carried.is_empty():
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		w.release_job(p)
		_abort(w, p)
		return
	match str(p.job.type):
		"eat":
			_do_eat(w, p)
		"equip":
			_do_equip(w, p)
		"construct":
			_do_construct(w, p)
		"deconstruct":
			_do_deconstruct(w, p)
		"chop":
			_do_chop(w, p)
		"mine":
			_do_mine(w, p)
		"sow":
			_do_sow(w, p)
		"harvest":
			_do_harvest(w, p)
		"harvest_bush", "harvest_herb":
			_do_harvest_bush(w, p)
		"cook":
			_do_cook(w, p)
		"butcher":
			_do_butcher(w, p)
		"haul_bp":
			_do_haul_bp(w, p)
		"haul":
			_do_haul(w, p)
		"hunt":
			_do_hunt(w, p)
		"rescue":
			_do_rescue(w, p)
		"tend":
			_do_tend(w, p)
		_:
			p.job = {}

static func _think(w, p) -> void:
	if p.faction == 0 and _want_better_weapon(w, p):
		var wid: int = w.find_best_weapon(p.pos, p.weapon)
		if wid != 0:
			p.set_meta("swap_weapon", p.weapon != "")
			p.job = {"type": "equip", "target": wid, "stage": "goto"}
			return
	var prs: Dictionary = p.priorities
	for pr in [1, 2, 3, 4]:
		for work in Defs.WORKS:
			if int(prs.get(work, 2)) != pr:
				continue
			var j = w.board.acquire(p, work)
			if not j.is_empty():
				p.job = j
				return

static func _finish(w, p) -> void:
	w.finish_job(p, p.job)
	p.job = {}

static func _abort(w, p) -> void:
	w.release_job(p)
	p.job = {}

static func _approach(w, p, target_cell: Vector2i, stage_next: String, need: float) -> void:
	# 走到目标格相邻（或其本身，若可通行）
	var dst: Vector2i = target_cell
	if not w.pawn_can_enter(target_cell, p):
		dst = w.nearest_adjacent(target_cell, p.cell)
		if dst == Vector2i(-1, -1):
			_abort(w, p)
			return
	if p.cell == dst and p.path.is_empty():
		p.job.stage = stage_next
		p.job.wt = 0.0
		p.job.need = need
		return
	if p.path.is_empty():
		path_towards(w, p, dst)
		if p.path.is_empty():
			_abort(w, p)

static func _work_rate(w, p) -> float:
	var m: float = p.work_mult(p.job.type)
	if p.mood >= 65.0:
		m *= 1.10
	elif p.mood < 35.0:
		m *= 0.88
	if w.governor != null and w.governor != p and not w.governor.dead \
			and w.governor.pos.distance_to(p.pos) <= 6.0:
		m *= 1.10
	return m

static func _progress(w, p) -> bool:
	p.job.wt += _work_rate(w, p) * DT
	if p.job.wt >= float(p.job.need):
		_finish(w, p)
		return true
	return false

# ---- 各任务执行 ----
static func _do_equip(w, p) -> void:
	var it = w.entities.get(p.job.target)
	if it == null or it.etype != "item":
		_abort(w, p)
		return
	if p.cell == it.cell and p.path.is_empty():
		if bool(p.get_meta("swap_weapon", false)) and p.weapon != "":
			w.add_item(p.weapon, 1, p.cell)
			p.set_meta("swap_weapon", false)
		p.weapon = it.item_id
		w.remove_entity(it)
		_abort(w, p)
		return
	if p.path.is_empty():
		var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
		if dst == Vector2i(-1, -1):
			_abort(w, p)
			return
		path_towards(w, p, dst)

static func _do_eat(w, p) -> void:
	var it = w.entities.get(p.job.target)
	if it == null or it.etype != "item":
		_abort(w, p)
		return
	if p.cell == it.cell and p.path.is_empty():
		var def: Dictionary = Defs.ITEMS[it.item_id]
		var nut: float = float(def.get("nutrition", 20))
		p.hunger = minf(100.0, p.hunger + nut)
		if str(it.item_id) == "meal":
			w.apply_mood_buff(p, "吃了顿好的", 8.0, 0.5)
		else:
			w.apply_mood_buff(p, "生食难咽", -3.0, 0.25)
		w.take_from_item(it, 1)
		if w.rng.randf() < 0.3:
			w.push_event("%s 勿勿吃了一顿。" % p.display_name(), "info", false)
		_abort(w, p)
		return
	if p.path.is_empty():
		var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
		if dst == Vector2i(-1, -1):
			_abort(w, p)
			return
		path_towards(w, p, dst)

static func _do_construct(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld":
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, b.cell, "work", float(Defs.BUILDINGS[b.def_id].work))
		return
	b.build_progress = minf(1.0, b.build_progress + _work_rate(w, p) * DT / maxf(0.1, float(p.job.need)))
	if b.build_progress >= 1.0:
		w.finish_construct(b)

static func _do_deconstruct(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld":
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, b.cell, "work", 2.5)
		return
	w.finish_deconstruct(b)
	_abort(w, p)

static func _do_chop(w, p) -> void:
	var tr = w.entities.get(p.job.target)
	if tr == null or tr.etype != "item" or tr.item_id != "_tree":
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, tr.cell, "work", 4.0)
		return
	if _progress(w, p):
		w.finish_chop(tr)

static func _do_mine(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "item" or (b.item_id != "_boulder" and b.item_id != "_boulder_gold"):
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, b.cell, "work", 5.0)
		return
	if _progress(w, p):
		w.finish_mine(b)

static func _do_sow(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.farm_zones.has(c) or str(w.farm_zones[c].crop) == "" or w.farm_zones[c].sown:
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, c, "work", 1.6)
		return
	w.farm_zones[c].sown = true
	w.farm_zones[c].g = 0.0
	_abort(w, p)

static func _do_harvest(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.farm_zones.has(c):
		_abort(w, p)
		return
	var z: Dictionary = w.farm_zones[c]
	if z.crop == "" or float(z.g) < 1.0:
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, c, "work", 2.2)
		return
	var crop: Dictionary = Defs.CROPS[z.crop]
	w.add_item(crop.yield_item, int(crop.yield_n), c)
	w.farm_zones[c].sown = false
	w.farm_zones[c].g = 0.0
	_finish(w, p)

static func _do_harvest_bush(w, p) -> void:
	var bush = w.entities.get(p.job.target)
	if bush == null or bush.etype != "item" \
			or (bush.item_id != "_berry_bush" and bush.item_id != "_herb_bush"):
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, bush.cell, "work", 2.0)
		return
	if str(bush.item_id) == "_berry_bush":
		w.add_item("berries", 8, bush.cell)
	else:
		w.add_item("herbs", 4, bush.cell)
	bush.has_berries = false
	bush.regrow = 0.0
	_finish(w, p)

static func _do_cook(w, p) -> void:
	var stove = w.entities.get(p.job.target)
	if stove == null or stove.etype != "bld":
		_abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		# 灶台原料不足：找生食搬运过来
		var need_n: int = _stove_raw_count(stove)
		if need_n >= 5:
			p.job.stage = "goto"
			return
		var fid: int = w.find_raw_food(p.pos)
		if fid == 0:
			_abort(w, p)
			return
		var src = w.entities.get(fid)
		if p.cell == src.cell and p.path.is_empty():
			if p.carried.is_empty():
				var take: int = mini(int(src.count) - int(src.reserved), 10)
				if take <= 0:
					_abort(w, p)
					return
				src.reserved += take
				p.carried = [src.item_id, take]
				w.take_from_item(src, take)
			p.job.stage = "deliver"
		else:
			if p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst)
	elif stage == "deliver":
		if p.cell == stove.cell or w.is_adjacent(p.cell, stove.cell):
			if not p.carried.is_empty():
				stove.inv[p.carried[0]] = int(stove.inv.get(p.carried[0], 0)) + int(p.carried[1])
				p.carried = []
			p.job.stage = "fetch"
		else:
			if p.path.is_empty():
				var dst: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst)
	elif stage == "goto":
		# 原料齐了：到灶台边开火
		if w.is_adjacent(p.cell, stove.cell) or p.cell == stove.cell:
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 5.0
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst2)
	else:
		if _stove_raw_count(stove) < 5:
			p.job.stage = "fetch"
			return
		if _progress(w, p):
			w.finish_cook(stove)

static func _stove_raw_count(stove) -> int:
	var n := 0
	for k in stove.inv:
		if Defs.ITEMS[k].get("cat", "") == "food":
			n += int(stove.inv[k])
	return n

static func _do_butcher(w, p) -> void:
	var stove = w.entities.get(p.job.target)
	if stove == null or stove.etype != "bld":
		_abort(w, p)
		return
	var corpse_in_stove: String = ""
	for k in stove.inv:
		if Defs.ITEMS[k].get("cat", "") == "corpse":
			corpse_in_stove = k
			break
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		if corpse_in_stove != "":
			p.job.stage = "goto"
			return
		var cid: int = w.find_corpse(p.pos)
		if cid == 0:
			_abort(w, p)
			return
		var src = w.entities.get(cid)
		if p.cell == src.cell and p.path.is_empty() and p.carried.is_empty():
			p.carried = [src.item_id, 1]
			w.remove_entity(src)
			p.job.stage = "deliver"
		else:
			if p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst)
	elif stage == "deliver":
		if w.is_adjacent(p.cell, stove.cell) or p.cell == stove.cell:
			if not p.carried.is_empty():
				stove.inv[p.carried[0]] = int(stove.inv.get(p.carried[0], 0)) + int(p.carried[1])
				p.carried = []
			p.job.stage = "goto"
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst2)
	elif stage == "goto":
		if w.is_adjacent(p.cell, stove.cell) or p.cell == stove.cell:
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 6.0
		else:
			if p.path.is_empty():
				var dst3: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst3 == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst3)
	else:
		if _progress(w, p):
			w.finish_butcher(stove)

static func _do_haul_bp(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld" or b.state != "bp":
		if not p.carried.is_empty() and b != null:
			w.add_item(p.carried[0], int(p.carried[1]), b.cell)
			p.carried = []
		_abort(w, p)
		return
	var item: String = p.job.item
	var still_need: int = int(b.cost().get(item, 0)) - int(b.delivered.get(item, 0))
	if still_need <= 0:
		_abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		if not p.carried.is_empty():
			if p.carried[0] == item:
				p.job.stage = "deliver"
			else:
				# 放下手头的东西重新拿
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
		else:
			var sid: int = w.find_item_source(item, p.pos, 40)
			if sid == 0:
				_abort(w, p)
				return
			var src = w.entities.get(sid)
			if p.cell == src.cell and p.path.is_empty():
				var take: int = mini(mini(int(src.count) - int(src.reserved), still_need), 40)
				if take <= 0:
					_abort(w, p)
					return
				src.reserved += take
				p.carried = [item, take]
				w.take_from_item(src, take)
				p.job.stage = "deliver"
			elif p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst)
	else:
		if p.cell == b.cell or w.is_adjacent(p.cell, b.cell):
			var put: int = mini(int(p.carried[1]), still_need)
			b.delivered[item] = int(b.delivered.get(item, 0)) + put
			p.carried[1] = int(p.carried[1]) - put
			if int(p.carried[1]) <= 0:
				p.carried = []
			_abort(w, p)  # 送达即完成（剩余由下一个任务接手）
		else:
			if p.path.is_empty():
				var dst2: Vector2i = b.cell if w.pawn_can_enter(b.cell, p) else w.nearest_adjacent(b.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, dst2)

static func _do_haul(w, p) -> void:
	var it = w.entities.get(p.job.target)
	if it == null or it.etype != "item":
		if not p.carried.is_empty():
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		_abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		if p.cell == it.cell and p.path.is_empty():
			if not p.carried.is_empty():
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			var take: int = mini(int(it.count), 40)
			if take <= 0:
				_abort(w, p)
				return
			it.reserved += take
			p.carried = [it.item_id, take]
			w.take_from_item(it, take)
			p.job.stage = "deliver"
			p.job.dest = w.find_stock_dest(it.item_id, int(take), it.cell)
			if p.job.dest == Vector2i(-1, -1):
				# 没地方放：放回
				it.reserved -= take
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
				_abort(w, p)
				return
			it.reserved -= take
		elif p.path.is_empty():
			var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
			if dst == Vector2i(-1, -1):
				_abort(w, p)
				return
			path_towards(w, p, dst)
	else:
		var dest: Vector2i = Vector2i(int(p.job.dest[0]), int(p.job.dest[1]))
		if p.cell == dest or w.is_adjacent(p.cell, dest):
			w.add_item(p.carried[0], int(p.carried[1]), dest)
			p.carried = []
			_abort(w, p)
		else:
			if p.path.is_empty():
				var dst2: Vector2i = dest if w.pawn_can_enter(dest, p) else w.nearest_adjacent(dest, p.cell)
				if dst2 == Vector2i(-1, -1):
					w.add_item(p.carried[0], int(p.carried[1]), p.cell)
					p.carried = []
					_abort(w, p)
					return
				path_towards(w, p, dst2)

static func _do_hunt(w, p) -> void:
	var a = w.entities.get(p.job.target)
	if a == null or a.etype != "animal" or a.hp <= 0:
		_abort(w, p)
		return
	var ws: Dictionary = p.weapon_stats()
	if not bool(ws.ranged):
		_abort(w, p)
		return
	var dist: float = p.pos.distance_to(a.pos)
	if dist <= float(ws.range) - 0.5 and w.los_clear_v(p.pos, a.pos):
		p.path.clear()
		try_attack(w, p, a)
	else:
		p.think_cd -= DT
		if p.think_cd <= 0.0 and p.path.is_empty():
			p.think_cd = 1.0
			path_towards(w, p, a.cell)
			if p.path.is_empty():
				var near: Vector2i = w.nearest_adjacent(a.cell, p.cell)
				if near != Vector2i(-1, -1):
					path_towards(w, p, near)
				else:
					_abort(w, p)

static func _do_rescue(w, p) -> void:
	var t = w.entities.get(p.job.target)
	if t == null or t.etype != "pawn" or not t.downed or t.dead:
		if p.carrying_pawn != 0:
			var tp = w.entities.get(p.carrying_pawn)
			if tp != null:
				w.apply_mood_buff(tp, "被队友救起", 6.0, 0.5)
			p.carrying_pawn = 0
		_abort(w, p)
		return
	var stage: String = p.job.get("stage", "goto")
	if stage == "goto":
		if p.carrying_pawn == 0 and w.is_adjacent(p.cell, t.cell):
			p.carrying_pawn = t.id
			p.job.stage = "tobed"
			return
		if p.cell == t.cell or w.is_adjacent(p.cell, t.cell):
			p.carrying_pawn = t.id
			p.job.stage = "tobed"
			return
		if p.path.is_empty():
			var dst: Vector2i = t.cell if w.pawn_can_enter(t.cell, p) else w.nearest_adjacent(t.cell, p.cell)
			if dst == Vector2i(-1, -1):
				_abort(w, p)
				return
			path_towards(w, p, dst)
	elif stage == "tobed":
		var bed = w.find_free_bed(p.cell)
		var dest: Vector2i = bed.cell if bed != null else w.home
		if p.cell == dest or w.is_adjacent(p.cell, dest):
			p.job.stage = "drop"
			p.job.bed = bed.id if bed != null else 0
		else:
			if p.path.is_empty():
				var d2: Vector2i = dest if w.pawn_can_enter(dest, p) else w.nearest_adjacent(dest, p.cell)
				if d2 == Vector2i(-1, -1):
					_abort(w, p)
					return
				path_towards(w, p, d2)
	else:
		# 放下
		var tp2 = w.entities.get(p.carrying_pawn)
		p.carrying_pawn = 0
		if tp2 != null:
			if int(p.job.get("bed", 0)) != 0 and w.entities.has(int(p.job.bed)):
				var bed2 = w.entities[int(p.job.bed)]
				bed2.bed_user = tp2.id
				tp2.bed_id = bed2.id
				tp2.cell = bed2.cell
				tp2.pos = Vector2(bed2.cell) + Vector2(0.5, 0.5)
				tp2.path.clear()
				w.push_event("%s 把 %s 抬到了床上。" % [p.display_name(), tp2.display_name()], "info", false)
			else:
				tp2.cell = p.cell
				tp2.pos = p.pos
			w.apply_mood_buff(tp2, "被队友救起", 6.0, 0.5)
		_finish(w, p)

static func _do_tend(w, p) -> void:
	var t = w.entities.get(p.job.target)
	if t == null or t.etype != "pawn" or t.dead:
		if not p.carried.is_empty():
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		_abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		if not p.carried.is_empty():
			p.job.stage = "goto"
			return
		var hid: int = w.find_item_source("herbs", p.pos, 1)
		if hid == 0:
			p.job.stage = "goto"
			return
		var src2 = w.entities.get(hid)
		if p.cell == src2.cell and p.path.is_empty():
			src2.reserved += 1
			p.carried = ["herbs", 1]
			w.take_from_item(src2, 1)
			p.job.stage = "goto"
		elif p.path.is_empty():
			var dst: Vector2i = src2.cell if w.pawn_can_enter(src2.cell, p) else w.nearest_adjacent(src2.cell, p.cell)
			if dst == Vector2i(-1, -1):
				p.job.stage = "goto"
				return
			path_towards(w, p, dst)
	elif stage == "goto":
		if w.is_adjacent(p.cell, t.cell) or p.cell == t.cell:
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 3.0
		elif p.path.is_empty():
			var dst2: Vector2i = t.cell if w.pawn_can_enter(t.cell, p) else w.nearest_adjacent(t.cell, p.cell)
			if dst2 == Vector2i(-1, -1):
				_abort(w, p)
				return
			path_towards(w, p, dst2)
	else:
		if _progress(w, p):
			var had_herb: bool = not p.carried.is_empty() and str(p.carried[0]) == "herbs"
			if had_herb:
				p.carried = []
			w.finish_tend(p, t, had_herb)

static func _want_better_weapon(w, p) -> bool:
	if p.breaking:
		return false
	var cur_i: int = Defs.WEAPON_PREF.find(p.weapon)
	var best_i: int = w.best_weapon_pref_index(p.pos)
	if cur_i < 0:
		cur_i = 99
	return best_i < cur_i

static func _do_idle(w, p) -> void:
	pass

# ---------------------------------------------------------------- 商人AI
static func _merchant_ai(w, p) -> void:
	if w.t >= int(p.get_meta("leave_at", 0)):
		if p.get_meta("leaving_m", false) != true:
			p.set_meta("leaving_m", true)
			p.order_cell = w.nearest_edge_cell(p.cell)
			path_towards(w, p, p.order_cell)
			return
		if p.cell == p.order_cell or (p.path.is_empty() and p.order_cell != Vector2i(-1, -1) and p.pos.distance_to(Vector2(p.order_cell) + Vector2(0.5, 0.5)) < 1.5):
			w.despawn_wanderer(p)
		elif p.path.is_empty() and p.order_cell.x >= 0:
			path_towards(w, p, p.order_cell)
		return
	# 抵达营地附近后驻足
	if not p.has_meta("arrived"):
		if p.cell == p.order_cell or (p.order_cell.x >= 0 and w.is_adjacent(p.cell, p.order_cell)):
			p.set_meta("arrived", true)
		elif p.path.is_empty():
			path_towards(w, p, p.order_cell)

# ---------------------------------------------------------------- 闲逛
static func _idle(w, p) -> void:
	p.idle_cd -= DT
	if p.idle_cd > 0.0 or not p.path.is_empty():
		return
	p.idle_cd = w.rng.randf_range(2.0, 6.0)
	if p.faction == 0 and w.rng.randf() < 0.5:
		# 倾向在家附近活动
		var c: Vector2i = w.home + Vector2i(w.rng.randi_range(-5, 5), w.rng.randi_range(-5, 5))
		if w.in_bounds(c) and w.pawn_can_enter(c, p):
			path_towards(w, p, c)
			return
	var c2: Vector2i = p.cell + Vector2i(w.rng.randi_range(-4, 4), w.rng.randi_range(-4, 4))
	if w.in_bounds(c2) and w.pawn_can_enter(c2, p):
		path_towards(w, p, c2)

# ---------------------------------------------------------------- 袭击者AI
static func _raider_ai(w, p) -> void:
	p.think_cd -= DT
	# 撤退判定：仅剩自己且重伤
	var raiders_alive: int = w.count_faction(1)
	if not p.leaving and raiders_alive <= 1 and p.hp < p.max_hp * 0.35:
		p.leaving = true
	# 目标维护
	if p.combat_target != 0:
		var t = w.entities.get(p.combat_target)
		if t == null or t.get("dead") or (t.etype == "pawn" and t.downed) or (t.etype == "animal" and t.hp <= 0) \
				or (t.etype == "bld" and t.state == "gone"):
			p.combat_target = 0
	if p.leaving:
		if p.order_cell.x < 0:
			p.order_cell = w.nearest_edge_cell(p.cell)
			path_towards(w, p, p.order_cell)
		elif p.cell == p.order_cell:
			w.despawn_raider(p)
		elif p.path.is_empty():
			path_towards(w, p, p.order_cell)
		return
	if p.combat_target == 0 and p.think_cd <= 0.0:
		p.think_cd = 1.2
		var vict = w.nearest_standing_colonist(p.pos)
		if vict == null:
			p.leaving = true
			return
		p.combat_target = vict.id
	if p.combat_target == 0:
		return
	var t2 = w.entities.get(p.combat_target)
	if t2 == null:
		return
	var ws: Dictionary = p.weapon_stats()
	var dist: float = p.pos.distance_to(t2.pos)
	var in_r: bool = dist <= float(ws.range) and (not bool(ws.ranged) or w.los_clear_v(p.pos, t2.pos))
	if in_r:
		p.path.clear()
		try_attack(w, p, t2)
		return
	# 靠近目标；若被墙门挡住则拆障碍
	var repath_cd: float = p.get_meta("raid_repath", 0.0)
	if repath_cd > 0.0:
		p.set_meta("raid_repath", repath_cd - DT)
	if p.get_meta("raid_repath", 0.0) <= 0.0:
		p.set_meta("raid_repath", 1.0)
		var dst: Vector2i = w.nearest_adjacent(t2.cell, p.cell)
		if dst == Vector2i(-1, -1):
			dst = t2.cell
		var np: Array = w.find_path(p.cell, dst, p)
		if np.is_empty():
			var blocker = w.find_blocker_near(p.cell, t2.cell)
			if blocker != null:
				p.combat_target = blocker.id
				return
		p.path = np
	# 接近后近战
	if dist <= float(ws.range):
		try_attack(w, p, t2)

# ---------------------------------------------------------------- 死亡
static func _check_death(w, p) -> void:
	if p.hp <= 0.0 and not p.dead:
		w.on_pawn_death(p)
