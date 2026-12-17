extends RefCounted

## pawn 行为总入口（Phase 5 架构收债：原 2,563 行巨石拆到 scripts/sim/ai/）。
## 本文件只保留 tick 入口、任务框架与对外薄委托；具体行为见各 ai/ 模块。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const Health := preload("res://scripts/sim/health.gd")
const DT := 0.1

const Needs := preload("res://scripts/sim/ai/pawn_needs.gd")
const Move := preload("res://scripts/sim/ai/pawn_move.gd")
const Combat := preload("res://scripts/sim/ai/pawn_combat.gd")
const Social := preload("res://scripts/sim/ai/pawn_social.gd")
const Prod := preload("res://scripts/sim/ai/pawn_jobs_prod.gd")
const Craft := preload("res://scripts/sim/ai/pawn_jobs_craft.gd")
const Care := preload("res://scripts/sim/ai/pawn_jobs_care.gd")
const Medic := preload("res://scripts/sim/ai/pawn_jobs_medical.gd")
const Hostile := preload("res://scripts/sim/ai/hostile_ai.gd")

static func tick(w, p) -> void:
	if p.dead:
		return
	# 健康系统：流血/愈合/感染/疾病（可能致死）
	if Health.tick(w, p):
		return
	if not p.sleeping and not p.downed and not w.pawn_can_enter(p.cell, p):
		Move._escape_entombed(w, p)
	Needs._needs(w, p)
	if p.downed:
		# 倒地的袭击者只能等人处置（流血/死亡交给健康系统）
		if int(p.faction) == 1:
			return
		Needs._downed(w, p)
		return
	if p.sleeping:
		Needs._sleeping(w, p)
		return
	# 牢房里的俘虏（Phase 5）：不攻击、不逃跑，守在囚床边等待每日劝降/越狱结算
	if int(p.faction) == 1 and w.captives.has(int(p.id)):
		p.path.clear()
		p.leaving = false
		if int(p.bed_id) != 0 and w.entities.has(int(p.bed_id)):
			var cb = w.entities[int(p.bed_id)]
			if p.cell != cb.cell:
				p.cell = cb.cell
				p.pos = Vector2(cb.cell) + Vector2(0.5, 0.5)
				w.mark_dirty(int(p.id))
		return
	if p.faction == 1:
		if p.attack_cd > 0.0:
			p.attack_cd -= DT
		Hostile._raider_ai(w, p)
		Move._move(w, p)
		return
	if p.faction == 2:
		Hostile._merchant_ai(w, p)
		Move._move(w, p)
		return
	if p.attack_cd > 0.0:
		p.attack_cd -= DT
	if p.drafted:
		Combat._draft_orders(w, p)
		Move._move(w, p)
		return
	# 精神崩溃：乱走，不理会任何工作
	if p.breaking:
		if w.t >= p.break_until:
			p.breaking = false
			p.mood = minf(100.0, p.mood + 15.0)
			w.push_event("%s 从恍惚中恢复了。" % p.display_name(), "info", false)
		else:
			Needs._break_wander(w, p)
			Move._move(w, p)
			return
	if Combat._threat_reaction(w, p):
		Move._move(w, p)
		return
	_job_tick(w, p)
	Move._move(w, p)

# ---------------------------------------------------------------- 任务系统
static func _job_tick(w, p) -> void:
	# 饥饿优先（确认有食物可吃且走得到时才放下手头工作）
	# 取食冷却：刚接下一单活后先干一会儿再考虑吃饭，抑制「工作↔取食」来回横跳
	if p.hunger < 52.0 and (p.job.is_empty() or str(p.job.type) != "eat") \
			and int(p.get_meta("eat_cd", 0)) <= int(w.t):
		# 已经端着能吃的东西（比如搬运途中的炖菜）：直接开饭，不去另找
		if not p.carried.is_empty() \
				and float(Defs.ITEMS.get(str(p.carried[0]), {}).get("nutrition", 0)) > 0:
			if not p.job.is_empty():
				w.release_job(p)
				p.job = {}
			p.path.clear()
			p.job = {"type": "eat", "target": 0, "item": str(p.carried[0]), "stage": "table"}
			Care._claim_table(w, p)
		else:
			var fid: int = w.find_food(p.pos)
			if fid != 0 and not Move._nav_failed(p, fid, w.t):
				if not p.job.is_empty():
					w.release_job(p)
					p.job = {}
				p.path.clear()
				if fid > 0:
					p.job = {"type": "eat", "target": fid, "stage": "goto"}
				else:
					var src = w.entities.get(-fid)
					var item_id := ""
					if src != null and src.etype == "bld":
						for fid2 in ["meal", "herbal_broth", "berries", "corn", "cassava", "raw_meat", "smoked_meat", "smoked_fish", "fish", "egg", "roasted_potato"]:
							if int(src.inv.get(fid2, 0)) > 0:
								item_id = fid2
								break
					p.job = {"type": "eat", "target": fid, "item": item_id, "stage": "goto"}
				# 有空位的餐桌就先预约（等取到餐再走过去坐下）
				Care._claim_table(w, p)
	# 找不到食物就继续干活（饿着）
	if p.job.is_empty():
		# v2.10：仪式/节庆演出期间，空闲的殖民者先去参加
		if w.ceremony_active() and _can_join_ceremony(w, p):
			p.path.clear()
			p.job = {"type": "ceremony", "target": 0, "stage": "goto"}
			return
		var sched_t: int = Needs.sched_now(w, p)
		if int(p.get_meta("think_cd", 0)) > int(w.t):
			if Social._try_rec_soc(w, p, sched_t == 1, sched_t == 2):
				return
			Needs._idle(w, p)
			return
		_think(w, p)
		if p.job.is_empty():
			if Social._try_rec_soc(w, p, sched_t == 1, sched_t == 2):
				return
			Needs._idle(w, p)
		return
	# 无聊透顶：放下手头活短暂消遣（比吃饭优先级低，交谈/消遣/救死扶伤不受打扰）
	var cur_jt: String = str(p.job.type)
	var fun_drop_at: float = 0.0 if Needs.sched_now(w, p) == 1 else 12.0
	if p.fun < fun_drop_at and cur_jt != "eat" and cur_jt != "recreate" and cur_jt != "chat" \
			and cur_jt != "rescue" and cur_jt != "tend" and cur_jt != "ceremony" \
			and int(p.get_meta("recreate_cd", 0)) <= int(w.t):
		var rb2 = Social._find_entertain(w, p)
		if rb2 != null:
			w.release_job(p)
			p.path.clear()
			p.job = {"type": "recreate", "target": rb2.id,
				"kind": str(Defs.BUILDINGS[rb2.def_id].get("entertain", "lute")),
				"stage": "goto", "until": 0}
			return
	# 正在做非取食任务：只有在「还不算饿」时才刷新取食冷却。
	# 旧实现每 tick 无条件刷新，连续工作（灭火/施工/长期搬运）会把 eat_cd 永远顶到未来，
	# 于是食物堆在旁边也会活活饿死（30 日挂机验收暴露的头号死因）。
	if not p.job.is_empty() and str(p.job.type) != "eat" and p.hunger >= 45.0:
		p.set_meta("eat_cd", int(w.t) + 12)
	if not w.job_valid(p, p.job):
		if not p.carried.is_empty():
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		w.release_job(p)
		_abort(w, p)
		return
	match str(p.job.type):
		"eat":
			Care._do_eat(w, p)
		"chat":
			Social._do_chat(w, p)
		"recreate":
			Social._do_recreate(w, p)
		"ceremony":
			Social._do_ceremony(w, p)
		"equip":
			Care._do_equip(w, p)
		"equip_gear":
			Care._do_equip_gear(w, p)
		"construct":
			Prod._do_construct(w, p)
		"deconstruct":
			Prod._do_deconstruct(w, p)
		"chop":
			Prod._do_chop(w, p)
		"mine":
			Prod._do_mine(w, p)
		"firefight":
			Prod._do_firefight(w, p)
		"sow":
			Prod._do_sow(w, p)
		"harvest":
			Prod._do_harvest(w, p)
		"harvest_bush", "harvest_herb":
			Prod._do_harvest_bush(w, p)
		"clear_bush":
			Prod._do_clear_bush(w, p)
		"cook":
			Craft._do_cook(w, p)
		"butcher":
			Craft._do_butcher(w, p)
		"haul_bp":
			Craft._do_haul_bp(w, p)
		"haul":
			Craft._do_haul(w, p)
		"haul_inv":
			Craft._do_haul_inv(w, p)
		"hunt":
			Prod._do_hunt(w, p)
		"tame":
			Prod._do_tame(w, p)
		"slaughter":
			Prod._do_slaughter(w, p)
		"fish":
			Prod._do_fish(w, p)
		"rescue":
			Care._do_rescue(w, p)
		"tend":
			Care._do_tend(w, p)
		"escort":
			Medic._do_escort(w, p)
		"surgery":
			Medic._do_surgery(w, p)
		"bury":
			Medic._do_bury(w, p)
		"train":
			Combat._do_train(w, p)
		"research":
			Prod._do_research(w, p)
		"craft":
			Craft._do_craft(w, p)
		_:
			p.job = {}

static func _think(w, p) -> void:
	# 更好的护甲：空闲时自动去捡（与自动换武器同优先级）
	if p.faction == 0:
		var gslot: String = Care._gear_upgrade_slot(w, p)
		if gslot != "":
			var gid: int = w.find_best_gear(p.pos, gslot, p)
			if gid != 0 and not Move._nav_failed(p, gid, w.t):
				p.job = {"type": "equip_gear", "target": gid, "slot": gslot, "stage": "goto"}
				return
	if p.faction == 0 and Care._want_better_weapon(w, p):
		var wid: int = w.find_best_weapon(p.pos, p.weapon)
		# 之前去拿过但走不到的武器：不再反复尝试，安心干活
		if wid != 0 and not Move._nav_failed(p, wid, w.t):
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
	# 一轮下来没找到活：稍作歇息再试，避免空转认领的高频循环
	p.set_meta("think_cd", int(w.t) + 20)

## v2.10：此刻能否放下手里的活去参加仪式（手里没货、不太饿、不太困、且不在冷却里）
static func _can_join_ceremony(w, p) -> bool:
	if not p.carried.is_empty():
		return false
	if float(p.hunger) < 30.0 or float(p.sleep) < 15.0:
		return false
	return int(p.get_meta("ceremony_cd", 0)) <= int(w.t)

static func _finish(w, p) -> void:
	w.finish_job(p, p.job)
	p.job = {}

static func _abort(w, p) -> void:
	w.release_job(p)
	p.job = {}

static func _approach(w, p, target_cell: Vector2i, stage_next: String, need: float, stand_off := false) -> void:
	# 走到目标格相邻（或其本身，若可通行）；stand_off 时优先站相邻格干活，
	# 避免站在建筑格上施工、建成后每回都被挤开
	var dst: Vector2i = target_cell
	if not w.pawn_can_enter(target_cell, p) or stand_off:
		var adj: Vector2i = w.nearest_adjacent(target_cell, p.cell)
		if adj != Vector2i(-1, -1):
			dst = adj
		elif not w.pawn_can_enter(target_cell, p):
			Move._mark_nav_fail(w, p)
			_abort(w, p)
			return
	if p.cell == dst and p.path.is_empty():
		p.job.stage = stage_next
		p.job.wt = 0.0
		p.job.need = need
		return
	if p.path.is_empty():
		Move._goto(w, p, dst)

static func _work_rate(w, p) -> float:
	var m: float = p.work_mult(p.job.type)
	if p.mood >= 65.0:
		m *= 1.10
	elif p.mood < 35.0:
		m *= 0.88
	if w.governor != null and w.governor != p and not w.governor.dead \
			and w.governor.pos.distance_to(p.pos) <= 6.0:
		m *= 1.10
	# Phase 6：有师父指点的徒弟效率 +5%
	if int(p.mentor_id) != 0 and w.entities.has(int(p.mentor_id)) \
			and not bool(w.entities[int(p.mentor_id)].dead):
		m *= 1.05
	return m

static func _progress(w, p) -> bool:
	p.job.wt += _work_rate(w, p) * DT
	if p.job.wt >= float(p.job.need):
		_finish(w, p)
		return true
	return false

# ---------------------------------------------------------------- 对外薄委托
# world.gd / 测试仍按旧 API 调用这些名字，实际实现在各自 ai/ 模块。
static func sched_now(w, p) -> int:
	return Needs.sched_now(w, p)

static func _needs(w, p) -> void:
	Needs._needs(w, p)

static func _sleeping(w, p) -> void:
	Needs._sleeping(w, p)

static func _move(w, p) -> void:
	Move._move(w, p)

static func floor_speed_mult(w, c: Vector2i) -> float:
	return Move.floor_speed_mult(w, c)

static func eff_range(w, p) -> float:
	return Combat.eff_range(w, p)

static func hit_chance(w, p, target) -> float:
	return Combat.hit_chance(w, p, target)

static func try_attack(w, p, target) -> void:
	Combat.try_attack(w, p, target)

static func _burner_ai(w, p) -> bool:
	return Hostile._burner_ai(w, p)

static func _do_equip(w, p) -> void:
	Care._do_equip(w, p)

static func _do_haul_inv(w, p) -> void:
	Craft._do_haul_inv(w, p)

static func _do_rescue(w, p) -> void:
	Care._do_rescue(w, p)

static func _do_sow(w, p) -> void:
	Prod._do_sow(w, p)

static func _eat_fetch(w, p) -> void:
	Care._eat_fetch(w, p)
