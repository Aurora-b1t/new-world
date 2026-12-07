extends RefCounted

## 需求、情绪、作息、睡眠、床位、倒地与空闲游荡。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const Health := preload("res://scripts/sim/health.gd")
const DT := 0.1

const Move := preload("res://scripts/sim/ai/pawn_move.gd")
const Social := preload("res://scripts/sim/ai/pawn_social.gd")
const Care := preload("res://scripts/sim/ai/pawn_jobs_care.gd")
const Hostile := preload("res://scripts/sim/ai/hostile_ai.gd")

# ---------------------------------------------------------------- 需求
## 当前小时的作息档位：0=自由 / 1=工作 / 2=娱乐 / 3=睡眠（旧数据回退标准作息）
static func sched_now(w, p) -> int:
	if p == null or str(p.etype) != "pawn" or int(p.faction) != 0:
		return 1
	var sch: Array = p.schedule
	if sch.size() != 24:
		return 0
	var h: int = clampi(int(w.day_frac() * 24.0), 0, 23)
	return clampi(int(sch[h]), 0, 3)

static func _needs(w, p) -> void:
	p.hunger = maxf(0.0, p.hunger - 0.028)
	if p.hunger <= 0.0:
		p.hp -= 0.05
		Hostile._check_death(w, p)
	var in_bed: bool = p.bed_id != 0 and w.entities.has(p.bed_id) \
			and int(w.entities[p.bed_id].bed_user) == int(p.id)
	# 自然回血：受伤/流血/感染/生病/挨饿时都不回血（否则直接把伤病系统抵消掉，P1-03）
	if p.hp < p.max_hp and Health.can_heal_naturally(p):
		var hr: float = 0.003 if p.faction != 0 else (0.012 if in_bed else 0.006)
		p.hp = minf(p.max_hp, p.hp + hr)
	if p.sleeping:
		p.sleep = minf(100.0, p.sleep + (0.21 if in_bed else 0.085))
	elif p.downed:
		p.sleep = maxf(0.0, p.sleep - 0.014)
	else:
		p.sleep = maxf(0.0, p.sleep - 0.035)
	# 社交/娱乐需求：缓慢消耗（独行侠社交更耐得住寂寞）
	if p.faction == 0:
		p.social = maxf(0.0, p.social - (0.006 if p.has_trait("loner") else 0.012))
		p.fun = maxf(0.0, p.fun - 0.016)
	# 作息排班：睡眠档强制回床；自由/工作/娱乐档只在极度困倦时才就地睡
	if not p.sleeping and not p.downed:
		var sched: int = sched_now(w, p)
		# P0-12：惊醒后短暂禁止立刻重新入睡。原先 _sleeping 惊醒后 return，
		# 下 tick _needs 又先把人塞回床上，形成「睡↔醒」每 tick 死循环
		# （夜袭时原地睡死、饿醒时永远吃不上饭）。
		var guarded: bool = int(w.t) < int(p.get_meta("wake_guard_until", 0))
		var starving: bool = p.hunger <= 1.0
		var threatened: bool = p.faction == 0 and w.nearest_hostile(p.pos, 5.0) != null
		if not guarded and not starving and not threatened:
			if sched == 3 and not p.drafted and p.sleep < 99.0:
				_start_sleep(w, p)
			elif p.sleep < 1.0:
				_start_sleep(w, p)
			elif sched != 3 and not p.drafted and p.faction == 0 and p.sleep < 8.0:
				# 白天强撑不住：无论如何打一盹
				_start_sleep(w, p)
	# 睡眠质量结算的时效窗：只在刚睡醒后短时间内判定一次
	if p.has_meta("sleep_quality_done") and bool(p.get_meta("sleep_quality_done", false)) \
			and int(p.get_meta("sleep_quality_until", 0)) < int(w.t):
		p.set_meta("sleep_quality_done", false)
	# 心情（仅殖民者）
	if p.faction == 0:
		_mood_tick(w, p)

static func _mood_tick(w, p) -> void:
	# 过期事件增益
	if not p.mood_buffs.is_empty():
		p.mood_buffs = p.mood_buffs.filter(func(b): return int(b.until) > w.t)
	# 连续状态因素
	var target: float = Defs.MOOD_BASELINE
	if p.has_trait("sanguine"):
		target += 5.0  # 乐观：天性开朗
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
		# 雨天：身上的防雨衣物（工装 0.5 / 熟皮外衣 0.7）能显著减轻难受程度；
		# 待在封闭房间里则完全不受影响（Phase 5：温湿度与衣物生效）
		if not Health.is_sheltered(w, p):
			target -= 3.0 * (1.0 - Health.rain_protection(p))
	# 寒冷：云雾高地与火山灰原的夜里，保暖衣物（皮衣/铁甲/钢盔）可抵消寒意
	var cold_biome: bool = str(w.biome) in ["highlands", "volcanic"]
	if cold_biome and w.is_night() and not Health.is_sheltered(w, p):
		target -= 4.0 * (1.0 - Health.warmth(p))
	# 社交与娱乐：长期孤单、无事可做都会磨人心气
	if p.social < 20.0:
		target -= 6.0
	if p.fun < 20.0:
		target -= 5.0
	if Social._best_friend_near(w, p):
		target += 3.0
	# 房间氛围（v2.6）：封闭房间的装饰+地板+夜间照明，最高 +3；每 4 秒评估一次
	if int(p.get_meta("rq_until", 0)) <= int(w.t):
		p.set_meta("rq", w.room_quality(p.cell))
		p.set_meta("rq_until", int(w.t) + 40)
	var rq: int = int(p.get_meta("rq", 0))
	if rq > 0:
		target += float(rq)
	# 装饰氛围（v2.3）：花坛/图腾柱/石喷泉提升心情目标（最多 +3）
	var deco: int = w.decor_near(p.pos, 6.0)
	if deco > 0:
		target += minf(3.0, float(deco))
	# 情感羁绊（Phase 6）：伴侣相伴、师徒情谊
	if int(p.partner) != 0:
		var pt_bond = w.entities.get(int(p.partner))
		if pt_bond != null and not pt_bond.dead:
			target += 4.0
	if int(p.mentor_id) != 0 or int(p.apprentice_id) != 0:
		target += 2.0
	# 营地附近有未安葬的尸体：持续不安
	if w.unburied_corpse_near_home():
		target -= 6.0
	# 伤病：疼痛、感染与疾病会持续磨人
	target += Health.mood_delta(p)
	var in_bed: bool = p.bed_id != 0 and w.entities.has(p.bed_id) \
			and int(w.entities[p.bed_id].bed_user) == int(p.id)
	if p.sleeping:
		# 睡在床上：夜里有灯火照拂则安稳，漆黑房间则有些不安
		if in_bed:
			target += 4.0
			if w.is_night() and not w.has_light_near(p.cell, 2):
				target -= 5.0
		else:
			target += -4.0 if not w.is_night() else -7.0
	target = clampf(target, 0.0, 100.0)
	p.mood = move_toward(p.mood, target, 3.0 * DT)
	# 崩溃判定（每秒一次）
	p.set_meta("mood_check", float(p.get_meta("mood_check", 0.0)) - DT)
	if float(p.get_meta("mood_check", 0.0)) <= 0.0:
		p.set_meta("mood_check", 1.0)
		if not p.breaking and not p.drafted and not p.downed and p.mood < 20.0 \
				and w.rng.randf() < (0.045 if p.has_trait("sanguine") else 0.06):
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
			Move.path_towards(w, p, spot)

static func _start_sleep(w, p) -> void:
	# 入睡：彻底放下手头工作与携带物，避免睡眠期间一直占用任务/物资
	if p.job.has("type"):
		w.release_job(p)
		p.job = {}
	if not p.carried.is_empty():
		w.add_item(p.carried[0], int(p.carried[1]), p.cell)
		p.carried = []
	if p.carrying_pawn != 0:
		w.drop_carried(p, "入睡")
	# 已在前往自己预约的床：不要每 tick 换床重寻路
	if bool(p.get_meta("goto_bed", false)):
		if p.bed_id != 0 and w.entities.has(p.bed_id) \
				and int(w.entities[p.bed_id].bed_user) == int(p.id) \
				and (not p.path.is_empty() or p.cell == w.entities[p.bed_id].cell):
			return
		p.set_meta("goto_bed", false)  # 前往床铺途中被打断：重新选床
	var bed = null
	# 床铺归属：优先回自己认领的床（这张床是我的，困了基本一定回那里）；
	# 自己的床没了/被占才认领一张最近的空床，实在没床才原地睡
	if p.bed_id != 0 and w.entities.has(p.bed_id):
		var ob = w.entities[p.bed_id]
		if ob.etype == "bld" and ob.state == "ok" \
				and bool(Defs.BUILDINGS[ob.def_id].get("bed", false)) \
				and int(ob.bed_owner) == int(p.id) \
				and (int(ob.bed_user) == 0 or int(ob.bed_user) == int(p.id)):
			bed = ob
		else:
			p.bed_id = 0  # 认领的床已失效：解除，重新找床
	if bed == null:
		bed = w.find_free_bed(p.cell)
	if bed != null:
		if int(bed.bed_owner) == 0:
			bed.bed_owner = p.id  # 首次使用即认领：每张床对应一个人
		p.bed_id = bed.id
		bed.bed_user = p.id
		p.path = w.find_path(p.cell, bed.cell, p)
		if p.path.is_empty():
			# P1-11：只有真的走得到才上床；旧实现在不可达时直接把人物瞬移到床上（穿墙）
			if w._region_reachable(p.cell, bed.cell, 0) and w.pawn_can_enter(bed.cell, p):
				p.cell = bed.cell
				p.pos = Vector2(bed.cell) + Vector2(0.5, 0.5)
				p.rpos = p.pos
				p.sleeping = true
				p.set_meta("goto_bed", false)
			else:
				# 走不到床：就地躺下（不占用那张床）
				bed.bed_user = 0
				p.bed_id = 0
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
	var sched: int = sched_now(w, p)
	# 作息睡眠档：睡够也赖床到档位结束
	if sched == 3:
		return
	if p.faction == 0:
		if p.sleep < 88.0:
			return
	elif p.sleep < 99.0:
		return
	_wake(w, p)

static func _wake(w, p) -> void:
	var was_in_bed: bool = p.bed_id != 0 and w.entities.has(p.bed_id) \
			and int(w.entities[p.bed_id].bed_user) == int(p.id)
	p.sleeping = false
	# P0-12：唤醒冷却（6 秒游戏时间），期间 _needs 不会把人立刻塞回床上
	p.set_meta("wake_guard_until", int(w.t) + 60)
	# 醒来只清占用，保留床铺认领（下次还睡自己的床）
	if p.bed_id != 0 and w.entities.has(p.bed_id):
		w.entities[p.bed_id].bed_user = 0
	p.set_meta("goto_bed", false)
	# 睡到一半被饿醒：没睡够，起床气（有床睡却没睡完才怨）
	if p.faction == 0 and was_in_bed and p.sleep < 92.0:
		Care._apply_buff_refresh(w, p, "没睡够就醒了", -3.0, 0.25)
	# 睡眠质量结算（殖民者）：醒来时确实躺在自己床上才算睡在床上
	if p.faction == 0 and not bool(p.get_meta("sleep_quality_done", false)):
		var slept_well := was_in_bed
		if slept_well:
			var bld = w.entities[p.bed_id]
			# 睡在自己的床上：归属感的小确幸
			if int(bld.bed_owner) == int(p.id):
				Care._apply_buff_refresh(w, p, "睡在自家床上", 2.0, 0.4)
			var room: Dictionary = w.room_at(bld.cell)
			var enclosed: bool = bool(room.get("enclosed", false))
			var lit: bool = w.has_light_near(bld.cell, 2)
			# 铺装卧室：床下或房间内地板覆盖率 ≥50% 才算铺装（地板独立成层后可与床共存）
			var floored: bool = w.has_floor_at(bld.cell) or w.floor_ratio(bld.cell, 24) >= 0.5
			if enclosed and lit and floored:
				Care._apply_buff_refresh(w, p, "华屋安眠", 8.0, 0.5)
			elif enclosed and lit:
				Care._apply_buff_refresh(w, p, "陋室安眠", 6.0, 0.5)
			elif enclosed and floored:
				Care._apply_buff_refresh(w, p, "铺装卧房", 5.0, 0.5)
			elif enclosed:
				Care._apply_buff_refresh(w, p, "睡得一般", 3.0, 0.5)
			else:
				Care._apply_buff_refresh(w, p, "黑灯瞎火", -4.0, 0.4)
		else:
			Care._apply_buff_refresh(w, p, "夜宿野外", -6.0, 0.4)
		p.set_meta("sleep_quality_done", true)
		p.set_meta("sleep_quality_until", int(w.t) + int(w.DAY_TICKS * 0.2))
	# 睡醒顺路找吃的：床边留了口粮就不用饿着肚子干活
	if p.faction == 0 and p.hunger < 45.0:
		p.set_meta("eat_cd", 0)

static func _downed(w, p) -> void:
	# P0-13：倒地时若还扛着别人，先放下
	if int(p.carrying_pawn) != 0:
		w.drop_carried(p, "倒地")
	if p.hp >= 38.0:
		p.downed = false
		return
	# 倒地者在床上休养恢复更快（有医疗优先级的队友会把人抬回床上）；
	# 研究「外科术」后卧床静养效果翻倍
	var in_bed: bool = p.bed_id != 0 and w.entities.has(p.bed_id) \
			and int(w.entities[p.bed_id].bed_user) == int(p.id)
	if in_bed and p.hp < p.max_hp and Health.can_heal_naturally(p):
		p.hp = minf(p.max_hp, p.hp + (0.06 if w.tech_done("m_surgery") else 0.03))
	# P1-10：倒地者不再自己「远程占床」。旧实现每半天就把某张空床的 bed_user
	# 设成自己（哪怕隔着半张地图），救援者再想找床时无床可用，只能原地抱放。
	# 现在改为就地养伤，床位由救援任务在抬送时分配。

## 到达床边/床格时正式入睡。
## P1-11：旧实现的结算写在 _move 的「路径非空」分支之后，一旦路径先空掉
## （例如已经站在床格上），就会永远停在 goto_bed=true 却不入睡。
static func _arrive_bed(p) -> void:
	if not bool(p.get_meta("goto_bed", false)):
		return
	if not p.path.is_empty():
		return
	p.set_meta("goto_bed", false)
	p.sleeping = true

static func _do_idle(w, p) -> void:
	pass

# ---------------------------------------------------------------- 闲逛
static func _idle(w, p) -> void:
	# 避难模式：受限平民待在安全区内（不在区内先走进去，不外出闲逛）
	if w.shelter_restricted(p):
		if not w.in_activity_area(p.cell):
			if p.path.is_empty():
				var safe: Vector2i = w.nearest_area_cell(p.cell)
				if safe != Vector2i(-1, -1):
					Move.path_towards(w, p, safe)
			return
		if p.path.is_empty() and p.idle_cd <= 0.0:
			p.idle_cd = w.rng.randf_range(2.0, 5.0)
			var spots: Array = []
			for c in w.activity_area:
				if w.pawn_can_enter(c, p):
					spots.append(c)
			if not spots.is_empty():
				Move.path_towards(w, p, spots[w.rng.randi_range(0, spots.size() - 1)])
		else:
			p.idle_cd -= DT
		return
	p.idle_cd -= DT
	if p.idle_cd > 0.0 or not p.path.is_empty():
		return
	p.idle_cd = w.rng.randf_range(2.0, 6.0)
	# 夜里没活干的殖民者倾向围到篝火/灯火旁（心里踏实些，还能唠唠家常）
	if p.faction == 0 and w.is_night() and w.rng.randf() < 0.55:
		var fire = w.nearest_light_source(p.pos, 12.0)
		if fire != null:
			if p.pos.distance_to(fire.pos) <= 2.5:
				Social._fire_social(w, p, fire)
			var spot: Vector2i = w.approach_cell_towards(p.cell, fire.cell, 2)
			if spot == Vector2i(-1, -1):
				spot = w.find_nearby_passable(fire.cell, 2)
			if spot != Vector2i(-1, -1) and spot != p.cell:
				Move.path_towards(w, p, spot)
				return
	var c: Vector2i = w.home + Vector2i(w.rng.randi_range(-5, 5), w.rng.randi_range(-5, 5))
	if w.in_bounds(c) and w.pawn_can_enter(c, p):
		Move.path_towards(w, p, c)
		return
	var c2: Vector2i = p.cell + Vector2i(w.rng.randi_range(-4, 4), w.rng.randi_range(-4, 4))
	if w.in_bounds(c2) and w.pawn_can_enter(c2, p):
		Move.path_towards(w, p, c2)
