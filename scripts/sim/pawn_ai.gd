extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## pawn 行为逻辑：需求、移动、任务执行、战斗、袭击者AI。
## 全部为静态函数，w=SimWorld，p=pawn 实例。

const DT := 0.1
const AI := preload("res://scripts/sim/pawn_ai.gd")
const Health := preload("res://scripts/sim/health.gd")

static func tick(w, p) -> void:
	if p.dead:
		return
	# 健康系统：流血/愈合/感染/疾病（可能致死）
	if Health.tick(w, p):
		return
	if not p.sleeping and not p.downed and not w.pawn_can_enter(p.cell, p):
		_escape_entombed(w, p)
	_needs(w, p)
	if p.downed:
		# 倒地的袭击者只能等人处置（流血/死亡交给健康系统）
		if int(p.faction) == 1:
			return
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
		_check_death(w, p)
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
	if _best_friend_near(w, p):
		target += 3.0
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
			path_towards(w, p, spot)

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
		_apply_buff_refresh(w, p, "没睡够就醒了", -3.0, 0.25)
	# 睡眠质量结算（殖民者）：醒来时确实躺在自己床上才算睡在床上
	if p.faction == 0 and not bool(p.get_meta("sleep_quality_done", false)):
		var slept_well := was_in_bed
		if slept_well:
			var bld = w.entities[p.bed_id]
			# 睡在自己的床上：归属感的小确幸
			if int(bld.bed_owner) == int(p.id):
				_apply_buff_refresh(w, p, "睡在自家床上", 2.0, 0.4)
			var room: Dictionary = w.room_at(bld.cell)
			var enclosed: bool = bool(room.get("enclosed", false))
			var lit: bool = w.has_light_near(bld.cell, 2)
			# 铺装卧室：床下或房间内地板覆盖率 ≥50% 才算铺装（地板独立成层后可与床共存）
			var floored: bool = w.has_floor_at(bld.cell) or w.floor_ratio(bld.cell, 24) >= 0.5
			if enclosed and lit and floored:
				_apply_buff_refresh(w, p, "华屋安眠", 8.0, 0.5)
			elif enclosed and lit:
				_apply_buff_refresh(w, p, "陋室安眠", 6.0, 0.5)
			elif enclosed and floored:
				_apply_buff_refresh(w, p, "铺装卧房", 5.0, 0.5)
			elif enclosed:
				_apply_buff_refresh(w, p, "睡得一般", 3.0, 0.5)
			else:
				_apply_buff_refresh(w, p, "黑灯瞎火", -4.0, 0.4)
		else:
			_apply_buff_refresh(w, p, "夜宿野外", -6.0, 0.4)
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

# ---------------------------------------------------------------- 移动
static func _move(w, p) -> void:
	if p.path.is_empty():
		_arrive_bed(p)
		return
	var step: float = p.move_speed() * DT
	if w.weather == "rain":
		step *= 0.85  # 雨天路滑，脚步放慢
	# 地面材质：铺装道路/地板走得更快，丛林灌木拖慢脚步（让「铺路」成为核心后勤玩法）
	step *= floor_speed_mult(w, p.cell)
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
			w.check_trap(p)
			if p.dead:
				return
		else:
			p.pos += to.normalized() * step
			step = 0.0
	if p.path.is_empty() and p.has_meta("goto_bed") and p.get_meta("goto_bed"):
		_arrive_bed(p)
	# 搬运中的倒地者跟随（并校验其仍然倒地——若中途自愈则自动放下，P0-13）
	if p.carrying_pawn != 0:
		var tp = w.entities.get(p.carrying_pawn)
		if tp == null or bool(tp.dead) or not bool(tp.downed):
			w.drop_carried(p)
		else:
			tp.cell = p.cell
			tp.pos = p.pos
			tp.rpos = p.pos

static func path_towards(w, p, dst: Vector2i) -> bool:
	if p.path.is_empty() or p.path[p.path.size() - 1] != dst:
		p.path = w.find_path(p.cell, dst, p)
		if p.path.is_empty():
			# 目标不可达：记入失败名单，防止本 pawn 之后反复认领同一目标原地空转
			_mark_nav_fail(w, p)
			return false
	return true

static func _mark_nav_fail(w, p) -> void:
	if p.job.is_empty():
		return
	var fails: Dictionary = p.get_meta("nav_fails", {})
	if fails.is_empty() or fails == null:
		fails = {}
	# P1-10：target==0 的任务（灭火/播种/收割/捕鱼）共用 "t0" 键，
	# 一处失败会把同类全部连坐 24 秒。只对有真实目标的按 target 记录，
	# 无目标的任务仅按格子坐标记录。
	var tgt: int = int(p.job.get("target", 0))
	if tgt != 0:
		fails["t%d" % tgt] = int(w.t) + 240
	var jc = p.job.get("cell", null)
	if jc != null:
		fails["c%d,%d" % [int(jc[0]), int(jc[1])]] = int(w.t) + 240
	# 防止名单无限增长：丢掉最早过期的一些条目
	while fails.size() > 24:
		var oldest_k := ""
		var oldest_v := 1 << 60
		for k in fails:
			if int(fails[k]) < oldest_v:
				oldest_v = int(fails[k])
				oldest_k = str(k)
		if oldest_k == "":
			break
		fails.erase(oldest_k)
	p.set_meta("nav_fails", fails)

static func _nav_failed(p, target_id: int, now: int) -> bool:
	## 该目标此前寻路失败且仍在冷却：内部任务（装备/进食）用这个跳过
	var fails: Dictionary = p.get_meta("nav_fails", {})
	return int(fails.get("t%d" % int(target_id), 0)) > int(now)

static func _goto(w, p, dst: Vector2i) -> bool:
	## 寻路前往 dst；失败则中止当前任务（path_towards 已记入失败名单）
	if not path_towards(w, p, dst):
		_abort(w, p)
		return false
	return true

## 地面材质移速系数：石板路 ×1.30 / 木地板 ×1.15 / 丛林 ×0.85 / 其余 ×1.0
static func floor_speed_mult(w, c: Vector2i) -> float:
	var f = w.floor_at(c)
	if f != null and f.state == "ok":
		return 1.30 if str(f.def_id).contains("stone") else 1.15
	if w.in_bounds(c) and w.terrain[w.idx(c)] == Defs.T_JUNGLE:
		return 0.85
	return 1.0

static func _escape_entombed(w, p) -> void:
	## 站在了不可通行的格子里（如墙在脚下建成）：向四周挤出脱困
	if int(p.get_meta("esc_cd", 0)) > int(w.t):
		return
	p.set_meta("esc_cd", int(w.t) + 30)
	for r in range(1, 8):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var c: Vector2i = w.clamp_cell(p.cell + Vector2i(dx, dy))
				if w.pawn_can_enter(c, p):
					p.cell = c
					p.pos = Vector2(c) + Vector2(0.5, 0.5)
					p.rpos = p.pos
					p.path.clear()
					w.push_event("%s 被困住了，挣扎着挤了出来。" % p.display_name(), "info", false)
					return

# ---------------------------------------------------------------- 战斗
## 有效射程：远程武器站在建成的瞭望塔上时，射程大幅延伸（塔顶视野开阔）
static func eff_range(w, p) -> float:
	var ws: Dictionary = p.weapon_stats()
	var r: float = float(ws.range)
	if bool(ws.ranged):
		var b = w.bld_at(p.cell)
		if b != null and b.state == "ok" \
				and bool(Defs.BUILDINGS[b.def_id].get("tower", false)):
			r += 3.5
	return r

## 命中率公式（供战斗与测试共用）：武器基础命中 × 技能/特性 ×
## 距离衰减 × 掩体闪避 × 瞭望塔高地 × 夜间照明
static func hit_chance(w, p, target) -> float:
	var ws: Dictionary = p.weapon_stats()
	var dist: float = p.pos.distance_to(target.pos)
	var skill_key := "shooting" if bool(ws.ranged) else "melee"
	var acc: float = float(ws.acc) * (0.72 + p.skill(skill_key) * 0.05)
	if bool(ws.ranged) and p.has_trait("shooter"):
		acc = minf(0.97, acc * 1.15)
	if bool(ws.ranged):
		var max_r: float = maxf(1.0, eff_range(w, p))
		acc *= clampf(1.18 - dist / max_r * 0.35, 0.55, 1.08)
		if dist > 1.6:
			acc *= 1.0 - w.cover_value(target.cell)
		var ab = w.bld_at(p.cell)
		if ab != null and ab.state == "ok" and bool(Defs.BUILDINGS[ab.def_id].get("tower", false)):
			acc *= 1.15
		if w.is_night() and not w.has_light_near(target.cell, 3):
			acc *= 0.92
	return clampf(acc, 0.05, 0.97)

static func try_attack(w, p, target) -> void:
	if p.attack_cd > 0.0:
		return
	var ws: Dictionary = p.weapon_stats()
	var dist: float = p.pos.distance_to(target.pos)
	if dist > eff_range(w, p):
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
	var acc: float = hit_chance(w, p, target)
	if w.rng.randf() > acc:
		w.push_fx({"k": "miss", "a": p.pos, "b": target.pos})
		return
	var dmg: float = float(ws.dmg) * w.rng.randf_range(0.85, 1.15)
	w.apply_damage(target, dmg, p)

static func _threat_reaction(w, p) -> bool:
	# 瞭望塔上的远程哨兵看得更远：探测半径随有效射程放大
	var scan: float = 9.0
	if bool(p.weapon_stats().ranged):
		scan = maxf(9.0, eff_range(w, p) + 0.5)
	var thr = w.nearest_hostile(p.pos, scan)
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
		if dist <= eff_range(w, p) and w.los_clear_v(p.pos, thr.pos):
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
	# 殖民者不远离营地追击（守土防御）
	if p.faction == 0 and Vector2(p.cell).distance_to(Vector2(w.home)) > 18.0:
		p.path.clear()
		return
	p.think_cd -= DT
	if p.think_cd <= 0.0:
		p.think_cd = 1.0
		var dst: Vector2i = w.nearest_adjacent(thr.cell, p.cell)
		if dst != Vector2i(-1, -1):
			path_towards(w, p, dst)
		elif p.faction == 1:
			# 目标被围死（比如关在墙里）：直接找路到目标格，撞墙拆墙
			var direct: Array = w.find_path(p.cell, thr.cell, p)
			if direct.is_empty():
				var blocker = w.find_blocker_near(p.cell, thr.cell)
				if blocker != null:
					p.combat_target = blocker.id
					return
			else:
				p.path = direct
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
		var in_r: bool = dist <= eff_range(w, p) and (not bool(ws.ranged) or w.los_clear_v(p.pos, t.pos))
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
			_claim_table(w, p)
		else:
			var fid: int = w.find_food(p.pos)
			if fid != 0 and not _nav_failed(p, fid, w.t):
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
						for fid2 in ["meal", "berries", "corn", "cassava", "raw_meat", "smoked_meat", "fish", "egg"]:
							if int(src.inv.get(fid2, 0)) > 0:
								item_id = fid2
								break
					p.job = {"type": "eat", "target": fid, "item": item_id, "stage": "goto"}
				# 有空位的餐桌就先预约（等取到餐再走过去坐下）
				_claim_table(w, p)
	# 找不到食物就继续干活（饿着）
	if p.job.is_empty():
		var sched_t: int = sched_now(w, p)
		if int(p.get_meta("think_cd", 0)) > int(w.t):
			if _try_rec_soc(w, p, sched_t == 1, sched_t == 2):
				return
			_idle(w, p)
			return
		_think(w, p)
		if p.job.is_empty():
			if _try_rec_soc(w, p, sched_t == 1, sched_t == 2):
				return
			_idle(w, p)
		return
	# 无聊透顶：放下手头活短暂消遣（比吃饭优先级低，交谈/消遣/救死扶伤不受打扰）
	var cur_jt: String = str(p.job.type)
	var fun_drop_at: float = 0.0 if sched_now(w, p) == 1 else 12.0
	if p.fun < fun_drop_at and cur_jt != "eat" and cur_jt != "recreate" and cur_jt != "chat" \
			and cur_jt != "rescue" and cur_jt != "tend" \
			and int(p.get_meta("recreate_cd", 0)) <= int(w.t):
		var rb2 = _find_entertain(w, p)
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
			_do_eat(w, p)
		"chat":
			_do_chat(w, p)
		"recreate":
			_do_recreate(w, p)
		"equip":
			_do_equip(w, p)
		"equip_gear":
			_do_equip_gear(w, p)
		"construct":
			_do_construct(w, p)
		"deconstruct":
			_do_deconstruct(w, p)
		"chop":
			_do_chop(w, p)
		"mine":
			_do_mine(w, p)
		"firefight":
			_do_firefight(w, p)
		"sow":
			_do_sow(w, p)
		"harvest":
			_do_harvest(w, p)
		"harvest_bush", "harvest_herb":
			_do_harvest_bush(w, p)
		"clear_bush":
			_do_clear_bush(w, p)
		"cook":
			_do_cook(w, p)
		"butcher":
			_do_butcher(w, p)
		"haul_bp":
			_do_haul_bp(w, p)
		"haul":
			_do_haul(w, p)
		"haul_inv":
			_do_haul_inv(w, p)
		"hunt":
			_do_hunt(w, p)
		"tame":
			_do_tame(w, p)
		"slaughter":
			_do_slaughter(w, p)
		"fish":
			_do_fish(w, p)
		"rescue":
			_do_rescue(w, p)
		"tend":
			_do_tend(w, p)
		"bury":
			_do_bury(w, p)
		"train":
			_do_train(w, p)
		"research":
			_do_research(w, p)
		"craft":
			_do_craft(w, p)
		_:
			p.job = {}

static func _think(w, p) -> void:
	# 更好的护甲：空闲时自动去捡（与自动换武器同优先级）
	if p.faction == 0:
		var gslot: String = _gear_upgrade_slot(w, p)
		if gslot != "":
			var gid: int = w.find_best_gear(p.pos, gslot, p)
			if gid != 0 and not _nav_failed(p, gid, w.t):
				p.job = {"type": "equip_gear", "target": gid, "slot": gslot, "stage": "goto"}
				return
	if p.faction == 0 and _want_better_weapon(w, p):
		var wid: int = w.find_best_weapon(p.pos, p.weapon)
		# 之前去拿过但走不到的武器：不再反复尝试，安心干活
		if wid != 0 and not _nav_failed(p, wid, w.t):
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
			_mark_nav_fail(w, p)
			_abort(w, p)
			return
	if p.cell == dst and p.path.is_empty():
		p.job.stage = stage_next
		p.job.wt = 0.0
		p.job.need = need
		return
	if p.path.is_empty():
		_goto(w, p, dst)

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
## 有空位/更优护甲可捡时返回槽位（body/head），否则 ""
static func _gear_upgrade_slot(w, p) -> String:
	for slot in ["body", "head"]:
		if w.find_best_gear(p.pos, str(slot), p) != 0:
			return str(slot)
	return ""

## 装备护甲：走到物品旁，换下旧护甲并穿上新护甲
static func _do_equip_gear(w, p) -> void:
	var it = w.entities.get(p.job.target)
	if it == null or it.etype != "item" \
			or str(Defs.ITEMS.get(str(it.item_id), {}).get("cat", "")) != "apparel":
		_abort(w, p)
		return
	if p.cell == it.cell and p.path.is_empty():
		var slot_now: String = str(Defs.ITEMS[it.item_id].get("slot", ""))
		var old: String = p.body_item if slot_now == "body" else p.head_item
		var slot: String = Health.equip_gear(p, str(it.item_id))
		if slot == "":
			_abort(w, p)
			return
		# 换下的旧装备放回地面
		if old != "":
			w.add_item(old, 1, p.cell)
		# P1-01：只取一件，不能把整堆护甲一起删掉
		w.take_from_item(it, 1)
		_abort(w, p)
		return
	if p.path.is_empty():
		var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
		if dst == Vector2i(-1, -1):
			_abort(w, p)
			return
		if not _goto(w, p, dst):
			return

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
		# P1-01：开局「火绳枪×2」只该拿走一把，整堆删除会让第二把凭空消失
		w.take_from_item(it, 1)
		_abort(w, p)
		return
	if p.path.is_empty():
		var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
		if dst == Vector2i(-1, -1):
			_abort(w, p)
			return
		if not _goto(w, p, dst):
			return

static func _do_eat(w, p) -> void:
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		_eat_fetch(w, p)
	elif stage == "table":
		_eat_to_table(w, p)
	elif stage == "eat":
		_eat_consume(w, p)
	else:
		_abort(w, p)

## 取餐：走到食物（地面堆或灶台库存）旁，拿一份端在手里
static func _eat_fetch(w, p) -> void:
	var tid := int(p.job.target)
	if tid >= 0:
		var it = w.entities.get(tid)
		if it == null or it.etype != "item":
			_abort(w, p)
			return
		# P2：目标在派工后腐坏了就不能吃（腐坏食物是废弃物，强吃会闹肚子）
		if str(it.item_id) == "rotten":
			_abort(w, p)
			return
		# 目标格被堵时允许在相邻格取食
		var at_src: bool = p.cell == it.cell \
				or (not w.pawn_can_enter(it.cell, p) and w.is_adjacent(p.cell, it.cell))
		if at_src and p.path.is_empty():
			if int(int(it.count)) <= int(it.reserved):
				_abort(w, p)
				return
			if p.carried.is_empty():
				# 立即取走一份端在手里（取走即吃，不做 reserved 预约以免占位泄漏）
				p.carried = [str(it.item_id), 1]
				w.take_from_item(it, 1)
				p.job.stage = "table"
				p.job.item = str(it.item_id)
			else:
				# 手里已拿着东西（木材等）：站在食物旁就地吃
				var def: Dictionary = Defs.ITEMS[it.item_id]
				p.hunger = minf(100.0, p.hunger + float(def.get("nutrition", 20)))
				if str(it.item_id) == "meal":
					w.apply_mood_buff(p, "吃了顿好的", 8.0, 0.5)
				else:
					w.apply_mood_buff(p, "生食难咽", -3.0, 0.25)
					_maybe_food_poison(w, p, str(it.item_id))
				w.take_from_item(it, 1)
				if w.rng.randf() < 0.3:
					w.push_event("%s 匆匆吃了一顿。" % p.display_name(), "info", false)
				_abort(w, p)
			return
		if p.path.is_empty():
			var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
			if dst == Vector2i(-1, -1):
				_abort(w, p)
				return
			if not _goto(w, p, dst):
				return
		return
	# 来自建筑（灶台）库存的食物
	var b = w.entities.get(-tid)
	if b == null or b.etype != "bld" or int(b.inv.get(str(p.job.item), 0)) <= 0:
		_abort(w, p)
		return
	if w.is_adjacent(p.cell, b.cell) or p.cell == b.cell:
		var item_id: String = str(p.job.item)
		if p.carried.is_empty():
			b.inv[item_id] = int(b.inv[item_id]) - 1
			if int(b.inv[item_id]) <= 0:
				b.inv.erase(item_id)
			p.carried = [item_id, 1]
			p.job.stage = "table"
		else:
			# 手里拿着东西：在灶台边站着吃
			var def2: Dictionary = Defs.ITEMS[item_id]
			p.hunger = minf(100.0, p.hunger + float(def2.get("nutrition", 20)))
			if item_id == "meal":
				w.apply_mood_buff(p, "吃了顿好的", 8.0, 0.5)
			else:
				w.apply_mood_buff(p, "生食难咽", -3.0, 0.25)
			# 必须真的从灶台库存扣一份，否则端着东西来灶台吃是无限白嫖
			b.inv[item_id] = int(b.inv[item_id]) - 1
			if int(b.inv[item_id]) <= 0:
				b.inv.erase(item_id)
			w.mark_dirty(b.id)
			_abort(w, p)
		return
	if p.path.is_empty():
		var dst2: Vector2i = w.nearest_adjacent(b.cell, p.cell)
		if dst2 == Vector2i(-1, -1):
			_abort(w, p)
			return
		if not _goto(w, p, dst2):
			return

## 端着饭找座位：去预约的餐桌；桌没了/满员/走不到就就地吃
static func _eat_to_table(w, p) -> void:
	# 手里的饭没了（被打掉等）：就地结束
	if p.carried.is_empty():
		p.job.stage = "eat"
		return
	# 袭击者/商人不讲究餐桌
	if p.faction != 0:
		p.job.stage = "eat"
		return
	var tbl = _valid_own_table(w, p)
	if tbl == null:
		tbl = _claim_table(w, p)
	if tbl == null:
		# 没桌可坐：就地站着吃（绝不会因此饿着）
		p.job.stage = "eat"
		return
	var spot: Vector2i = w.nearest_adjacent(tbl.cell, p.cell)
	if spot == Vector2i(-1, -1):
		spot = w.find_nearby_passable(tbl.cell, 2)
	if spot == Vector2i(-1, -1):
		w.release_table_seat(p)
		p.job.stage = "eat"
		return
	if (p.cell == spot or p.cell == tbl.cell) and p.path.is_empty():
		p.job.stage = "eat"
		return
	if p.path.is_empty():
		# 直接寻路：失败只放弃餐桌（就地吃），不中止用餐任务
		var np: Array = w.find_path(p.cell, spot, p)
		if np.is_empty():
			w.release_table_seat(p)
			p.job.stage = "eat"
		else:
			p.path = np

## 开吃：消耗手里的一份，按环境结算心情
static func _eat_consume(w, p) -> void:
	if p.carried.is_empty():
		_abort(w, p)
		return
	var item_id: String = str(p.carried[0])
	var def: Dictionary = Defs.ITEMS.get(item_id, {})
	p.hunger = minf(100.0, p.hunger + float(def.get("nutrition", 20)))
	var at_table: bool = int(p.table_id) != 0 and w.entities.has(int(p.table_id))
	if str(item_id) == "meal":
		if at_table:
			_table_social(w, p, w.entities[int(p.table_id)])
			_apply_buff_refresh(w, p, "美餐一顿", 14.0, 0.6)
			if w.rng.randf() < 0.3:
				w.push_event("%s 在餐桌旁美餐了一顿。" % p.display_name(), "info", false)
		else:
			w.apply_mood_buff(p, "吃了顿好的", 8.0, 0.5)
			if w.rng.randf() < 0.3:
				w.push_event("%s 匆匆吃了一顿。" % p.display_name(), "info", false)
	else:
		w.apply_mood_buff(p, "生食难咽", -3.0, 0.25)
		_maybe_food_poison(w, p, item_id)
		if w.rng.randf() < 0.2:
			w.push_event("%s 凑合吃了点生的。" % p.display_name(), "info", false)
	# 只吃一份：搬运途中的整堆口粮不会被一顿吃完
	if int(p.carried[1]) > 1:
		p.carried[1] = int(p.carried[1]) - 1
	else:
		p.carried = []
	w.release_table_seat(p)
	_abort(w, p)

## 校验自己占用的餐桌（不存在/损坏/被除名 → 释放）
static func _valid_own_table(w, p):
	if int(p.table_id) == 0:
		return null
	var b = w.entities.get(int(p.table_id))
	if b != null and b.etype == "bld" and b.state == "ok" 			and bool(Defs.BUILDINGS[b.def_id].get("dine", false)) 			and b.users.has(int(p.id)):
		return b
	w.release_table_seat(p)
	return null

## 预约一张有空位的餐桌（成功返回餐桌，失败返回 null）
static func _claim_table(w, p):
	var tbl = w.find_free_table(p.pos, 18.0)
	if tbl != null:
		tbl.users.append(int(p.id))
		p.table_id = int(tbl.id)
		return tbl
	return null

## 同名心情事件：叠加改为刷新时长（避免连吃两顿出现两份同名增益）
static func _apply_buff_refresh(w, p, txt: String, val: float, days: float) -> void:
	for b in p.mood_buffs:
		if str(b.txt) == txt:
			b.until = int(w.t) + int(w.DAY_TICKS * days)
			return
	w.apply_mood_buff(p, txt, val, days)

## 生食/生鱼有食物中毒风险（健康系统）
static func _maybe_food_poison(w, p, item_id: String) -> void:
	if (item_id == "raw_meat" or item_id == "fish") and w.rng.randf() < 0.06:
		Health.add_disease(p, "food_poison", 0.5)
		w.push_event("%s 吃了生食，闹起了肚子。" % p.display_name(), "warn", false)

# ---------------------------------------------------------------- 社交与消遣
## 闲时决策：先顾娱乐（快空了才去），再找人攀谈。返回 true 表示已接下微任务。
## work_mode=true（作息「工作」档）：只有需求濒临崩溃才分心；
## rec_mode=true（作息「娱乐」档）：主动寻欢，阈值大幅放宽。
static func _try_rec_soc(w, p, work_mode := false, rec_mode := false) -> bool:
	# 快闷坏了：哪怕只有片刻空闲也要去消遣
	var fun_urgent: float = 20.0 if work_mode else (90.0 if rec_mode else 40.0)
	if p.fun < fun_urgent and int(p.get_meta("recreate_cd", 0)) <= int(w.t):
		var rb = _find_entertain(w, p)
		if rb != null:
			p.path.clear()
			p.job = {"type": "recreate", "target": rb.id,
				"kind": str(Defs.BUILDINGS[rb.def_id].get("entertain", "lute")),
				"stage": "goto", "until": 0}
			return true
	# 寂寞了：找人唠唠（健谈的人阈值更高、更主动）
	var soc_th := 70.0 if p.has_trait("chatty") else 55.0
	if work_mode:
		soc_th = 25.0
	elif rec_mode:
		soc_th = 95.0
	if p.social < soc_th and int(p.get_meta("chat_cd", 0)) <= int(w.t):
		var ct = _find_chat_target(w, p)
		if ct != null:
			p.path.clear()
			p.job = {"type": "chat", "target": ct.id, "stage": "goto",
				"until": int(w.t) + 160}
			return true
	if work_mode:
		return false
	# 有点闲：消遣解闷（娱乐档几乎必然去，自由档五成概率）
	if p.fun < (92.0 if rec_mode else 75.0) and int(p.get_meta("recreate_cd", 0)) <= int(w.t):
		var rb3 = _find_entertain(w, p)
		if rb3 != null and (rec_mode or w.rng.randf() < 0.5):
			p.path.clear()
			p.job = {"type": "recreate", "target": rb3.id,
				"kind": str(Defs.BUILDINGS[rb3.def_id].get("entertain", "lute")),
				"stage": "goto", "until": 0}
			return true
	return false

## 最近的可用娱乐设施（骰子桌优先于单人琴乐架）
static func _find_entertain(w, p):
	var best = null
	var bd := 1 << 30
	for bid in w.bld_cell.values():
		var e = w.entities.get(bid)
		if e == null or e.state != "ok":
			continue
		var kind := str(Defs.BUILDINGS[e.def_id].get("entertain", ""))
		if kind == "":
			continue
		var d2: int = int(p.pos.distance_squared_to(Vector2(e.cell) + Vector2(0.5, 0.5)))
		# 骰子桌这类多人消遣的优先一些（隐性权重，鼓励凑热闹）
		if kind == "dice":
			d2 = int(d2 * 0.8)
		if d2 < bd:
			bd = d2
			best = e
	return best

## 最近的交谈对象（活着、能行动、心态正常）
static func _find_chat_target(w, p):
	var best = null
	var bd := 1 << 30
	for pid in w.colonists:
		var q = w.entities.get(pid)
		if q == null or q.id == p.id or q.dead or q.downed or q.breaking:
			continue
		var d2: int = int(p.pos.distance_squared_to(q.pos))
		if d2 < bd:
			bd = d2
			best = q
	return best

## 6 格内有没有挚友（「挚友相伴」心情加成）
static func _best_friend_near(w, p) -> bool:
	for pid in w.colonists:
		if pid == p.id:
			continue
		var q = w.entities.get(pid)
		if q == null or q.dead or q.downed:
			continue
		if p.rel_tier(q.id) == "best" and p.pos.distance_to(q.pos) <= 6.0:
			return true
	return false

## 交谈：走向对方，靠近后站定聊一阵
static func _do_chat(w, p) -> void:
	var t = w.entities.get(int(p.job.get("target", 0)))
	if t == null or t.dead or t.downed or t.etype != "pawn":
		_abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		if int(w.t) > int(p.job.get("until", 0)):
			# 对方一直走动追不上：作罢
			_abort(w, p)
			return
		if w.is_adjacent(p.cell, t.cell) or p.cell == t.cell:
			p.job.stage = "talk"
			p.job.until = int(w.t) + 40
			return
		if p.path.is_empty():
			var dst: Vector2i = t.cell if w.pawn_can_enter(t.cell, p) else w.nearest_adjacent(t.cell, p.cell)
			if dst == Vector2i(-1, -1) or not path_towards(w, p, dst):
				p.set_meta("chat_cd", int(w.t) + int(w.DAY_TICKS * 0.2))
				_abort(w, p)
			return
		# P1-10：仍在赶路时必须在 goto 分支结束，不能落到下面的「交谈结算」，
		# 否则相隔两张地图的两人会在 2 tick 内瞬间完成交流。
		return
	# 交谈中：聊到点子上了结
	if int(w.t) < int(p.job.get("until", 0)):
		return
	_chat_resolve(w, p, t)
	_abort(w, p)

## 设置短时情境气泡（渲染层读取；不入存档/网络）
static func _bubble(w, p, txt: String, secs: float) -> void:
	if p == null:
		return
	p.bubble_txt = txt
	p.bubble_until = int(w.t) + int(float(w.DAY_TICKS) / 240.0 * secs * 10.0)

## 交谈结算：社交恢复、交情增减、可能的相谈甚欢/拌嘴
static func _chat_resolve(w, p, t) -> void:
	p.set_meta("chat_cd", int(w.t) + int(w.DAY_TICKS * 0.4))
	_bubble(w, p, "💬", 2.5)
	_bubble(w, t, "💬", 2.5)
	var gain: float = 20.0
	if p.has_trait("chatty"):
		gain *= 1.5
	if p.has_trait("loner"):
		gain *= 0.5
	p.social = minf(100.0, p.social + gain)
	t.social = minf(100.0, t.social + gain * 0.6)
	var base: float = 2.0
	if p.has_trait("kind") or t.has_trait("kind"):
		base += 1.0
	if p.has_trait("loner") or t.has_trait("loner"):
		base *= 0.5
	var rel: float = p.rel_of(t.id)
	if rel < Defs.REL_RIVAL and w.rng.randf() < 0.25:
		# 交情本就不好：话不投机半句多
		_rel_both(w, p, t, -4.0)
		_bubble(w, p, "💢", 2.0)
		_bubble(w, t, "💢", 2.0)
		w.apply_mood_buff(p, "与人不快", -3.0, 0.4)
		w.apply_mood_buff(t, "与人不快", -3.0, 0.4)
		if w.rng.randf() < 0.4:
			w.push_event("%s 和 %s 拌了几句嘴。" % [p.display_name(), t.display_name()], "info", false)
		return
	_rel_both(w, p, t, base)
	if rel >= 60.0 and w.rng.randf() < 0.2:
		_rel_both(w, p, t, 4.0)
		w.apply_mood_buff(p, "相谈甚欢", 5.0, 0.4)
		w.apply_mood_buff(t, "相谈甚欢", 5.0, 0.4)
		w.push_event("%s 与 %s 相谈甚欢。" % [p.display_name(), t.display_name()], "info", false)
	elif w.rng.randf() < 0.25:
		w.push_event("%s 与 %s 聊了一会儿。" % [p.display_name(), t.display_name()], "info", false)

## 消遣：骰子桌（群体，社交+娱乐）或琴乐架（单人，娱乐）
static func _do_recreate(w, p) -> void:
	var b = w.entities.get(int(p.job.get("target", 0)))
	if b == null or b.etype != "bld" or b.state != "ok" \
			or str(Defs.BUILDINGS[b.def_id].get("entertain", "")) != str(p.job.get("kind", "")):
		_abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		if w.is_adjacent(p.cell, b.cell) or p.cell == b.cell:
			p.job.stage = "play"
			p.job.until = int(w.t) + 60
			return
		if p.path.is_empty():
			var dst: Vector2i = b.cell if w.pawn_can_enter(b.cell, p) else w.nearest_adjacent(b.cell, p.cell)
			if dst == Vector2i(-1, -1) or not path_towards(w, p, dst):
				# 走不到娱乐设施：冷却后不再反复尝试
				p.set_meta("recreate_cd", int(w.t) + int(w.DAY_TICKS * 0.3))
				_abort(w, p)
			return
		# P1-10：赶路途中不能落到下面的「娱乐恢复」，否则边走边刷娱乐值
		return
	# 玩耍中：缓慢恢复需求
	var kind: String = str(p.job.get("kind", "lute"))
	var fun_rate := 0.35
	if kind == "dice":
		fun_rate = 0.5
	p.fun = minf(100.0, p.fun + fun_rate)
	if kind == "dice":
		p.social = minf(100.0, p.social + 0.15)
	if int(w.t) < int(p.job.get("until", 0)):
		return
	# 玩尽兴了：计数并留冷却，别玩上瘾
	p.set_meta("recreate_cd", int(w.t) + int(w.DAY_TICKS * 0.3))
	w.stats["fun_n"] = int(w.stats.get("fun_n", 0)) + 1
	if kind == "dice":
		# 同桌消遣的伙伴们交情渐长
		for pid in w.colonists:
			var q = w.entities.get(pid)
			if q != null and q != p and not q.dead \
					and str(q.job.get("type", "")) == "recreate" \
					and int(q.job.get("target", 0)) == int(b.id):
				_rel_both(w, p, q, 1.0)
	w.push_event("%s 玩得挺尽兴。" % p.display_name(), "info", false)
	_abort(w, p)

## 双向好感调整
static func _rel_adjust(w, a, b, d: float) -> void:
	if a == null or b == null or a.faction != 0 or b.faction != 0 or a.id == b.id or d == 0.0:
		return
	a.rels[b.id] = clampf(a.rel_of(b.id) + d, 0.0, 100.0)

static func _rel_both(w, a, b, d: float) -> void:
	_rel_adjust(w, a, b, d)
	_rel_adjust(w, b, a, d)

## 围火夜话：夜里靠在火堆旁恢复社交/娱乐，同场者交情拉近（每人每夜一次）
static func _fire_social(w, p, fire) -> void:
	if int(p.get_meta("fire_social_day", 0)) == w.day():
		return
	p.set_meta("fire_social_day", w.day())
	p.fun = minf(100.0, p.fun + 8.0)
	p.social = minf(100.0, p.social + 10.0)
	for pid in w.colonists:
		var q = w.entities.get(pid)
		if q != null and q != p and not q.dead and q.pos.distance_to(fire.pos) <= 2.5:
			_rel_both(w, p, q, 1.0)

## 同桌用餐：共餐拉近交情，挚友同席心情大好
static func _table_social(w, p, tbl) -> void:
	for uid in tbl.users:
		var q = w.entities.get(int(uid))
		if q == null or q.id == p.id or q.dead:
			continue
		_rel_both(w, p, q, 1.0)
		p.social = minf(100.0, p.social + 6.0)
		q.social = minf(100.0, q.social + 6.0)
		if p.rel_tier(q.id) == "best":
			w.apply_mood_buff(p, "与挚友共餐", 4.0, 0.5)
			w.apply_mood_buff(q, "与挚友共餐", 4.0, 0.5)

static func _do_construct(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld":
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		# 站在相邻格施工（工作范围+1），不站上蓝图格，建成后无需再被弹出
		_approach(w, p, b.cell, "work", float(Defs.BUILDINGS[b.def_id].work), true)
		return
	b.build_progress = minf(1.0, b.build_progress + _work_rate(w, p) * DT / maxf(0.1, float(p.job.need)))
	if b.build_progress >= 1.0:
		w.finish_construct(b)
		w.finish_work(p, "construct")
		_finish(w, p)

static func _do_deconstruct(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld":
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, b.cell, "work", 2.5)
		return
	if _progress(w, p):
		w.finish_deconstruct(b)
		w.finish_work(p, "construct")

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
		w.finish_work(p, "plants")

static func _do_mine(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "item" \
			or not (str(b.item_id) in ["_boulder", "_boulder_gold", "_boulder_iron"]):
		_abort(w, p)
		return
	if str(b.item_id) == "_boulder_iron" and not w.tech_done("i_iron"):
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, b.cell, "work", 5.0)
		return
	if _progress(w, p):
		w.finish_mine(b)
		w.finish_work(p, "construct")

## 灭火：走到火格相邻处扑打（火格通常是树木，本身不可站立），耗时随火势固定 3 秒
static func _do_firefight(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.fires.has(c):
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, c, "work", 3.0, true)
		return
	if _progress(w, p):
		w.extinguish_fire(c, p)

static func _do_sow(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.farm_zones.has(c) or str(w.farm_zones[c].crop) == "" or w.farm_zones[c].sown:
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, c, "work", 1.6)
		return
	if _progress(w, p):
		w.farm_zones[c].sown = true
		w.farm_zones[c].g = 0.0
		w.finish_work(p, "plants")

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
	if _progress(w, p):
		var crop: Dictionary = Defs.CROPS[z.crop]
		w.add_item(crop.yield_item, int(crop.yield_n), c)
		w.farm_zones[c].sown = false
		w.farm_zones[c].g = 0.0
		w.finish_work(p, "plants")

static func _do_harvest_bush(w, p) -> void:
	var bush = w.entities.get(p.job.target)
	if bush == null or bush.etype != "item" \
			or (bush.item_id != "_berry_bush" and bush.item_id != "_herb_bush"):
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, bush.cell, "work", 2.0)
		return
	if _progress(w, p):
		w.add_item("berries" if str(bush.item_id) == "_berry_bush" else "herbs", 8 if str(bush.item_id) == "_berry_bush" else 4, bush.cell)
		bush.has_berries = false
		bush.regrow = 0.0
		w.mark_dirty(bush.id)
		w.flora_changed.append([bush.cell, str(bush.item_id)])
		w.finish_work(p, "plants")

## 清除灌木：彻底挖掉（玩家不想让营地周围一直长着灌木丛）
static func _do_clear_bush(w, p) -> void:
	var bush = w.entities.get(p.job.target)
	if bush == null or bush.etype != "item" \
			or (bush.item_id != "_berry_bush" and bush.item_id != "_herb_bush") \
			or not w.clear_bush_des.has(bush.cell):
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, bush.cell, "work", 1.5)
		return
	if _progress(w, p):
		w.clear_bush_des.erase(bush.cell)
		w.remove_entity(bush)
		w.finish_work(p, "plants")

## 驯化：背料→走近→喂食，循环至驯服（tame_feeds 次）
static func _do_tame(w, p) -> void:
	var a = w.entities.get(p.job.target)
	if a == null or a.etype != "animal" or bool(a.domestic) or not w.tame_des.has(p.job.target):
		_abort(w, p)
		return
	var goal: int = int(Defs.ANIMALS[a.species].get("tame_feeds", 3))
	if int(a.tame_prog) >= goal:
		w.finish_tame(a)
		w.finish_work(p, "shooting")
		_finish(w, p)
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
			_abort(w, p)
			w.push_event("没有可供驯化的饲料（玉米/木薯/浆果）。", "info", false)
			return
		var src = w.entities.get(fid)
		if p.cell == src.cell and p.path.is_empty():
			if p.carried.is_empty():
				var take: int = mini(int(src.count) - int(src.reserved), 4)
				if take <= 0:
					_abort(w, p)
					return
				p.carried = [str(src.item_id), take]
				w.take_from_item(src, take)
			p.job.stage = "goto"
		elif p.path.is_empty():
			var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
			if dst == Vector2i(-1, -1) or not _goto(w, p, dst):
				return
	elif stage == "goto":
		var a2 = w.entities.get(p.job.target)
		if a2 == null or a2.etype != "animal":
			_abort(w, p)
			return
		# 走到动物相邻格（动物会走动，每轮重找）
		var adj: Vector2i = w.nearest_adjacent(a2.cell, p.cell)
		if adj == Vector2i(-1, -1):
			_mark_nav_fail(w, p)
			_abort(w, p)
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
			if not _goto(w, p, adj):
				return
	elif stage == "feed":
		var a3 = w.entities.get(p.job.target)
		if a3 == null or a3.etype != "animal":
			_abort(w, p)
			return
		if p.cell != w.nearest_adjacent(a3.cell, p.cell) or p.carried.is_empty():
			p.job.stage = "goto"
			return
		# 喂一份：工作进度累计（不用 _progress，任务保持认领直到驯服）
		p.job.wt += _work_rate(w, p) * DT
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
		_abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		var adj: Vector2i = w.nearest_adjacent(a.cell, p.cell)
		if adj == Vector2i(-1, -1):
			_mark_nav_fail(w, p)
			_abort(w, p)
			return
		if p.cell == adj and p.path.is_empty():
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 2.0
			return
		if p.path.is_empty():
			if not _goto(w, p, adj):
				return
		return
	if p.cell != w.nearest_adjacent(a.cell, p.cell):
		p.job.stage = "goto"
		return
	if _progress(w, p):
		w.slaughter_animal(a)
		w.finish_work(p, "cook")

## 捕鱼：站到水边相邻陆地，下网一段时间收鱼（冷却由 world.fish_cd 控制）
static func _do_fish(w, p) -> void:
	var c: Vector2i = Vector2i(int(p.job.cell[0]), int(p.job.cell[1]))
	if not w.fish_des.has(c) or w.terrain[w.idx(c)] != Defs.T_WATER:
		_abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		var shore: Vector2i = w.nearest_adjacent(c, p.cell)
		if shore == Vector2i(-1, -1):
			_mark_nav_fail(w, p)
			_abort(w, p)
			return
		if p.cell == shore and p.path.is_empty():
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 6.0
			return
		if p.path.is_empty():
			if not _goto(w, p, shore):
				return
		return
	if w.nearest_adjacent(c, p.cell) != p.cell:
		p.job.stage = "goto"
		return
	if _progress(w, p):
		w.finish_fish(c, p.cell)
		w.finish_work(p, "shooting")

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
				p.carried = [src.item_id, take]
				w.take_from_item(src, take)
			p.job.stage = "deliver"
		else:
			if p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					_abort(w, p)
					return
				if not _goto(w, p, dst):
					return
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
				if not _goto(w, p, dst):
					return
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
				if not _goto(w, p, dst2):
					return
	else:
		if _stove_raw_count(stove) < 5:
			p.job.stage = "fetch"
			return
		if _progress(w, p):
			w.finish_cook(stove)
			w.finish_work(p, "cook")

static func _stove_raw_count(stove) -> int:
	var n := 0
	for k in stove.inv:
		if Defs.RAW_FOODS.has(str(k)):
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
				if not _goto(w, p, dst):
					return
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
				if not _goto(w, p, dst2):
					return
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
				if not _goto(w, p, dst3):
					return
	else:
		if _progress(w, p):
			w.finish_butcher(stove)
			w.finish_work(p, "cook")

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
				p.carried = [item, take]
				w.take_from_item(src, take)
				p.job.stage = "deliver"
			elif p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					_abort(w, p)
					return
				if not _goto(w, p, dst):
					return
	else:
		if p.carried.is_empty():
			_abort(w, p)
			return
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
					w.add_item(p.carried[0], int(p.carried[1]), p.cell)
					p.carried = []
					_abort(w, p)
					return
				if not _goto(w, p, dst2):
					return

static func _do_haul(w, p) -> void:
	var it = w.entities.get(p.job.target)
	var stage: String = p.job.get("stage", "fetch")
	if it == null or it.etype != "item":
		# 整堆取走后目标实体已被移除：只要已取货在途（deliver+dest 已定）就照常送达；
		# 否则视为目标丢失，放下手头货物中止
		if not (not p.carried.is_empty() and stage == "deliver" and p.job.has("dest")):
			if not p.carried.is_empty():
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			_abort(w, p)
			return
		it = null
	if stage == "fetch":
		# 目标格被树/蓝图/墙占住时，允许从相邻格拾取，避免在旁边永远站着
		var at_src: bool = p.cell == it.cell or (not w.pawn_can_enter(it.cell, p) and w.is_adjacent(p.cell, it.cell))
		if at_src and p.path.is_empty():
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
			# P1-06：库内物品重新搬运（过滤器改动/腐坏）时，目的地不能还是原地
			var avoid: Vector2i = it.cell if w.stock_zones.has(it.cell) else Vector2i(-1, -1)
			p.job.dest = w.find_stock_dest(it.item_id, int(take), it.cell, avoid)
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
			if not _goto(w, p, dst):
				return
	else:
		var dest: Vector2i = Vector2i(int(p.job.dest[0]), int(p.job.dest[1]))
		if p.carried.is_empty():
			_abort(w, p)
			return
		if p.cell == dest or w.is_adjacent(p.cell, dest):
			# 入库投放不做相邻同类合并，确保货物落在储物区内
			w.add_item(p.carried[0], int(p.carried[1]), dest, false)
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
				if not _goto(w, p, dst2):
					return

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
	if dist <= eff_range(w, p) - 0.5 and w.los_clear_v(p.pos, a.pos):
		p.path.clear()
		try_attack(w, p, a)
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
			_mark_nav_fail(w, p)
			_abort(w, p)
			return
		if not _goto(w, p, dst):
			return
		if p.path.is_empty():
			var near: Vector2i = w.nearest_adjacent(a.cell, p.cell)
			if near != Vector2i(-1, -1) and near != p.cell:
				if not _goto(w, p, near):
					return
			elif near == p.cell:
				pass  # 已贴身：等冷却转好直接射
			else:
				_mark_nav_fail(w, p)
				_abort(w, p)

static func _do_rescue(w, p) -> void:
	# P0-13：扛着另一个人时不再接管新伤员，先放下旧伤员
	if int(p.carrying_pawn) != 0 and int(p.carrying_pawn) != int(p.job.target):
		w.drop_carried(p, "更换救援目标")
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
			if not _goto(w, p, dst):
				return
	elif stage == "tobed":
		var bed = null
		# 优先送回伤者自己认领的床
		var tpx = w.entities.get(int(p.job.get("target", 0)))
		if tpx != null and int(tpx.bed_id) != 0 and w.entities.has(int(tpx.bed_id)):
			var ob2 = w.entities[int(tpx.bed_id)]
			if ob2.etype == "bld" and ob2.state == "ok" \
					and bool(Defs.BUILDINGS[ob2.def_id].get("bed", false)) \
					and (int(ob2.bed_user) == 0 or int(ob2.bed_user) == int(tpx.id)):
				bed = ob2
		if bed == null:
			bed = w.find_free_bed(p.cell)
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
				if not _goto(w, p, d2):
					return
	else:
		# 放下
		var tp2 = w.entities.get(p.carrying_pawn)
		p.carrying_pawn = 0
		if tp2 != null:
			if int(p.job.get("bed", 0)) != 0 and w.entities.has(int(p.job.bed)):
				var bed2 = w.entities[int(p.job.bed)]
				bed2.bed_user = tp2.id
				if int(bed2.bed_owner) == 0:
					bed2.bed_owner = tp2.id  # 被抬上床也算认领
				tp2.bed_id = bed2.id
				tp2.cell = bed2.cell
				tp2.pos = Vector2(bed2.cell) + Vector2(0.5, 0.5)
				tp2.path.clear()
				w.push_event("%s 把 %s 抬到了床上。" % [p.display_name(), tp2.display_name()], "info", false)
			else:
				tp2.cell = p.cell
				tp2.pos = p.pos
			# 无论抬上床还是就地放下，被救者都该铭记恩情、救人者亦有慰藉
			# （原先只在「没床就地放下」时结算，抬回床上反而没有心情与好感）
			w.apply_mood_buff(tp2, "被队友救起", 6.0, 0.5)
			_rel_adjust(w, tp2, p, 5.0)
			_rel_adjust(w, p, tp2, 2.0)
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
		# 优先带一株熬制的药剂（研究「药剂学」后才可能产出），没有才带草药
		if not p.carried.is_empty():
			p.job.stage = "goto"
			return
		var hid: int = 0
		if w.tech_done("m_apoth"):
			hid = w.find_item_source("medicine", p.pos, 1)
		if hid == 0:
			hid = w.find_item_source("herbs", p.pos, 1)
		if hid == 0:
			p.job.stage = "goto"
			return
		var src2 = w.entities.get(hid)
		if p.cell == src2.cell and p.path.is_empty():
			p.carried = [str(src2.item_id), 1]
			w.take_from_item(src2, 1)
			p.job.stage = "goto"
			return
		if p.path.is_empty():
			var dst: Vector2i = src2.cell if w.pawn_can_enter(src2.cell, p) else w.nearest_adjacent(src2.cell, p.cell)
			if dst == Vector2i(-1, -1):
				p.job.stage = "goto"
				return
			if not path_towards(w, p, dst):
				p.job.stage = "goto"
				return
		return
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
			if not _goto(w, p, dst2):
				return
	else:
		if _progress(w, p):
			var kind := "none"
			if not p.carried.is_empty() and str(p.carried[0]) == "herbs":
				kind = "herbs"
			elif not p.carried.is_empty() and str(p.carried[0]) == "medicine":
				kind = "medicine"
			if kind != "none":
				p.carried = []
			w.finish_tend(p, t, kind)
			# 妙手回春：伤员感激，医者也欣慰
			_rel_adjust(w, t, p, 2.0)
			_rel_adjust(w, p, t, 1.0)

static func _want_better_weapon(w, p) -> bool:
	if p.breaking:
		return false
	var cur_i: int = Defs.WEAPON_PREF.find(p.weapon)
	var best_i: int = w.best_weapon_pref_index(p.pos)
	if cur_i < 0:
		cur_i = 99
	return best_i < cur_i

static func _do_bury(w, p) -> void:
	var grave = w.entities.get(int(p.job.get("grave", 0)))
	var stage0: String = p.job.get("stage", "fetch")
	# deliver 阶段尸体已被背起（实体已移除），只校验坟墓
	if stage0 == "deliver":
		if grave == null or grave.etype != "bld" or grave.state != "ok" or grave.used:
			if not p.carried.is_empty() and str(p.carried[0]) == "corpse_human":
				w.add_item("corpse_human", 1, p.cell)
				p.carried = []
			_abort(w, p)
			return
	else:
		var corpse = w.entities.get(p.job.target)
		if corpse == null or corpse.etype != "item" or str(corpse.item_id) != "corpse_human" \
				or grave == null or grave.etype != "bld" or grave.state != "ok" or grave.used:
			if not p.carried.is_empty() and str(p.carried[0]) == "corpse_human":
				w.add_item("corpse_human", 1, p.cell)
				p.carried = []
			_abort(w, p)
			return
	var stage: String = stage0
	if stage == "fetch":
		var corpse = w.entities.get(p.job.target)
		if not p.carried.is_empty():
			if str(p.carried[0]) == "corpse_human":
				p.job.stage = "deliver"
			else:
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			return
		if p.cell == corpse.cell and p.path.is_empty():
			p.carried = ["corpse_human", 1]
			w.remove_entity(corpse)
			p.job.stage = "deliver"
			return
		if p.path.is_empty():
			var dst: Vector2i = corpse.cell if w.pawn_can_enter(corpse.cell, p) else w.nearest_adjacent(corpse.cell, p.cell)
			if dst == Vector2i(-1, -1):
				_abort(w, p)
				return
			if not _goto(w, p, dst):
				return
	elif stage == "deliver":
		if w.is_adjacent(p.cell, grave.cell) or p.cell == grave.cell:
			# 入葬
			if not p.carried.is_empty() and str(p.carried[0]) == "corpse_human":
				p.set_meta("bury_name", str(p.job.get("who", "逝者")))
				w.finish_bury(p, null, grave)
				p.carried = []
			_abort(w, p)
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(grave.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					_abort(w, p)
					return
				if not _goto(w, p, dst2):
					return

static func _do_train(w, p) -> void:
	var dummy = w.entities.get(p.job.target)
	if dummy == null or dummy.etype != "bld" or dummy.state != "ok":
		_abort(w, p)
		return
	var sk: String = str(p.job.get("sk", "melee"))
	if p.job.get("stage", "goto") == "goto":
		# 到桩边摆开架势就算开练（不强制贴身，免得抢同一个桩边站位）
		var dst: Vector2i = dummy.cell
		if not w.pawn_can_enter(dst, p):
			dst = w.nearest_adjacent(dummy.cell, p.cell)
			if dst == Vector2i(-1, -1):
				dst = w.find_nearby_passable(dummy.cell, 2)
			if dst == Vector2i(-1, -1):
				_mark_nav_fail(w, p)
				_abort(w, p)
				return
		if p.cell == dst and p.path.is_empty():
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 8.0
			return
		if p.path.is_empty():
			_goto(w, p, dst)
		return
	p.set_meta("train_skill", sk)
	if _progress(w, p):
		w.finish_train(p, dummy)

static func _do_research(w, p) -> void:
	# 在制图研究台前伏案研究：每完成一段累积研究点
	var tb = w.entities.get(p.job.target)
	if tb == null or tb.etype != "bld":
		_abort(w, p)
		return
	if p.job.get("stage", "goto") == "goto":
		_approach(w, p, tb.cell, "work", 25.0, true)
		return
	if _progress(w, p):
		w.add_research_points(25.0)
		w.finish_work(p, "intellect")

static func _do_craft(w, p) -> void:
	# 工艺三段式：备料（逐种原料搬到台内）→ 到台边 → 施工产出（复用烹饪模式）
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld" or b.state != "ok":
		_abort(w, p)
		return
	var rid: String = str(p.job.get("recipe", ""))
	var r: Dictionary = Defs.RECIPES.get(rid, {})
	if r.is_empty() or str(r["bld"]) != str(b.def_id):
		_abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		var need_id := ""
		for k in r["in"]:
			var missing: int = int(r["in"][k]) - int(b.inv.get(k, 0))
			if missing > 0:
				need_id = k
				break
		if need_id == "":
			p.job.stage = "goto"
			return
		if not p.carried.is_empty():
			if str(p.carried[0]) == need_id:
				p.job.stage = "deliver"
				return
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		var sid: int = w.find_item_source(need_id, p.pos, 40)
		if sid == 0:
			_abort(w, p)
			return
		var src = w.entities.get(sid)
		if p.cell == src.cell and p.path.is_empty():
			var take: int = mini(mini(int(src.count) - int(src.reserved),
					int(r["in"][need_id]) - int(b.inv.get(need_id, 0))), 40)
			if take <= 0:
				_abort(w, p)
				return
			p.carried = [need_id, take]
			w.take_from_item(src, take)
			p.job.stage = "deliver"
		elif p.path.is_empty():
			var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
			if dst == Vector2i(-1, -1):
				_abort(w, p)
				return
			if not _goto(w, p, dst):
				return
	elif stage == "deliver":
		if p.cell == b.cell or w.is_adjacent(p.cell, b.cell):
			if not p.carried.is_empty():
				b.inv[str(p.carried[0])] = int(b.inv.get(str(p.carried[0]), 0)) + int(p.carried[1])
				p.carried = []
			p.job.stage = "fetch"
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(b.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					_abort(w, p)
					return
				if not _goto(w, p, dst2):
					return
	elif stage == "goto":
		if w.is_adjacent(p.cell, b.cell) or p.cell == b.cell:
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = float(r.work)
		else:
			if p.path.is_empty():
				var dst3: Vector2i = w.nearest_adjacent(b.cell, p.cell)
				if dst3 == Vector2i(-1, -1):
					_abort(w, p)
					return
				if not _goto(w, p, dst3):
					return
	else:
		# 开工前再验一次备料（中途被搬走则回去续料）
		for k in r["in"]:
			if int(b.inv.get(k, 0)) < int(r["in"][k]):
				p.job.stage = "fetch"
				return
		if _progress(w, p):
			w.finish_craft(b, rid)
			w.finish_work(p, "construct")

static func _do_haul_inv(w, p) -> void:
	var s = w.entities.get(p.job.target)
	if s == null or s.etype != "bld" or s.state != "ok":
		if not p.carried.is_empty():
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		_abort(w, p)
		return
	var item: String = str(p.job.item)
	var stage: String = str(p.job.get("stage", "fetch"))
	# 仅「取货」阶段需要建筑里还有货：已经拿在手里的送货阶段即使库存清零也要送到储物区，
	# 否则搬运工会把最后一组产出当场扔在自己的脚下并中止任务。
	if stage == "fetch" and p.carried.is_empty() and int(s.inv.get(item, 0)) <= 0:
		_abort(w, p)
		return
	if stage == "fetch":
		if not p.carried.is_empty():
			if str(p.carried[0]) == item:
				p.job.stage = "deliver"
			else:
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			return
		if w.is_adjacent(p.cell, s.cell) or p.cell == s.cell:
			var take: int = mini(int(s.inv[item]), 40)
			s.inv[item] = int(s.inv[item]) - take
			if int(s.inv[item]) <= 0:
				s.inv.erase(item)
			p.carried = [item, take]
			p.job.stage = "deliver"
			return
		if p.path.is_empty():
			var dst: Vector2i = w.nearest_adjacent(s.cell, p.cell)
			if dst == Vector2i(-1, -1):
				_abort(w, p)
				return
			if not _goto(w, p, dst):
				return
	else:
		var dest: Vector2i = Vector2i(int(p.job.dest[0]), int(p.job.dest[1])) if p.job.has("dest") else Vector2i(-1, -1)
		if dest == Vector2i(-1, -1) or not w.stock_zones.has(dest):
			dest = w.find_stock_dest(item, int(p.carried[1]) if not p.carried.is_empty() else 1, p.cell)
			if dest == Vector2i(-1, -1):
				if not p.carried.is_empty():
					w.add_item(p.carried[0], int(p.carried[1]), p.cell)
					p.carried = []
				_abort(w, p)
				return
			p.job.dest = [dest.x, dest.y]
		if p.cell == dest or w.is_adjacent(p.cell, dest):
			if not p.carried.is_empty():
				# 入库投放不做相邻同类合并，确保货物落在储物区内
				w.add_item(p.carried[0], int(p.carried[1]), dest, false)
				p.carried = []
			_abort(w, p)
		else:
			if p.path.is_empty():
				var dst2: Vector2i = dest if w.pawn_can_enter(dest, p) else w.nearest_adjacent(dest, p.cell)
				if dst2 == Vector2i(-1, -1):
					if not p.carried.is_empty():
						w.add_item(p.carried[0], int(p.carried[1]), p.cell)
						p.carried = []
					_abort(w, p)
					return
				if not _goto(w, p, dst2):
					return

static func _do_idle(w, p) -> void:
	pass

# ---------------------------------------------------------------- 商人AI
static func _merchant_ai(w, p) -> void:
	if w.t >= int(p.leave_at):
		if not p.leaving:
			p.leaving = true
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
	# 避难模式：受限平民待在安全区内（不在区内先走进去，不外出闲逛）
	if w.shelter_restricted(p):
		if not w.in_activity_area(p.cell):
			if p.path.is_empty():
				var safe: Vector2i = w.nearest_area_cell(p.cell)
				if safe != Vector2i(-1, -1):
					path_towards(w, p, safe)
			return
		if p.path.is_empty() and p.idle_cd <= 0.0:
			p.idle_cd = w.rng.randf_range(2.0, 5.0)
			var spots: Array = []
			for c in w.activity_area:
				if w.pawn_can_enter(c, p):
					spots.append(c)
			if not spots.is_empty():
				path_towards(w, p, spots[w.rng.randi_range(0, spots.size() - 1)])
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
				_fire_social(w, p, fire)
			var spot: Vector2i = w.approach_cell_towards(p.cell, fire.cell, 2)
			if spot == Vector2i(-1, -1):
				spot = w.find_nearby_passable(fire.cell, 2)
			if spot != Vector2i(-1, -1) and spot != p.cell:
				path_towards(w, p, spot)
				return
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
	# 兵种分化：纵火工兵拆墙放火 / 吹箭手保持距离游走射击
	var role: String = str(p.ai_role)
	if role == "burner" and _burner_ai(w, p):
		return
	if role == "dart" and _skirmisher_ai(w, p):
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
			# 目标不可达：沿直线找第一栋建筑撞开（门优先视作障碍）
			var blocker = w.find_blocker_near(p.cell, t2.cell)
			if blocker != null:
				p.combat_target = blocker.id
				return
			# 直线上没有：放弃这个目标换下一个
			p.combat_target = 0
			p.leaving = true
			return
		p.path = np
	# 接近后近战
	if dist <= float(ws.range):
		try_attack(w, p, t2)

## 纵火工兵：优先拆烧木质建筑；附近没有可燃目标时返回 false 走普通袭击逻辑
static func _burner_ai(w, p) -> bool:
	p.think_cd -= DT
	if p.combat_target != 0:
		var t = w.entities.get(p.combat_target)
		# P0-09：只接受「已建成且可燃」的建筑。旧实现只判 dead/state，
		# 普通袭击流程把目标设成殖民者 Pawn 后，这里会保留该目标并在近身时访问 .state/.def_id 崩溃。
		if t == null or t.etype != "bld" or str(t.state) != "ok" or not w.is_flammable(str(t.def_id)):
			p.combat_target = 0
	if p.combat_target == 0:
		if p.think_cd > 0.0:
			return true
		p.think_cd = 1.5
		var b = _nearest_burn_target(w, p)
		if b == null:
			return false
		p.combat_target = int(b.id)
	var tb = w.entities.get(p.combat_target)
	if tb == null or tb.etype != "bld" or str(tb.state) != "ok" or not w.is_flammable(str(tb.def_id)):
		# 目标已消失/已毁/不可燃：交回普通袭击逻辑，避免死盯一个失效目标
		p.combat_target = 0
		return false
	if w.is_adjacent(p.cell, tb.cell) or p.cell == tb.cell:
		p.path.clear()
		if int(p.get_meta("burn_cd", 0)) <= int(w.t):
			p.set_meta("burn_cd", int(w.t) + 12)
			w.apply_damage(tb, 8.0, p)
			# 攻击后建筑可能已被摧毁：点火前必须重新校验仍在场且仍完好
			if w.entities.has(tb.id) and tb.state == "ok" and w.rng.randf() < 0.5:
				w.fires[tb.cell] = int(w.DAY_TICKS * 0.5)
				w.fires_dirty = true
				w.push_event("袭击者点燃了%s！" % str(Defs.BUILDINGS[tb.def_id].name), "danger", false)
		return true
	if p.path.is_empty():
		var dst: Vector2i = w.nearest_adjacent(tb.cell, p.cell)
		if dst == Vector2i(-1, -1):
			p.combat_target = 0
			return true
		if not path_towards(w, p, dst):
			p.combat_target = 0
	return true

## 附近最值得烧的木质建筑（营地 45 格内）
static func _nearest_burn_target(w, p):
	var best = null
	var bd := 45.0
	for b in w.bld_list:
		if b.etype != "bld" or b.state != "ok":
			continue
		if not w.is_flammable(str(b.def_id)):
			continue
		var d: float = b.pos.distance_to(p.pos)
		if d < bd:
			bd = d
			best = b
	return best

## 吹箭伏击手：保持 4-7 格游走射击，被逼近就后撤
static func _skirmisher_ai(w, p) -> bool:
	var vic = w.entities.get(p.combat_target) if p.combat_target != 0 else null
	if vic == null or bool(vic.get("dead")) or (vic.etype == "pawn" and vic.downed):
		p.combat_target = 0
		if p.think_cd > 0.0:
			return true
		p.think_cd = 1.0
		var nv = w.nearest_standing_colonist(p.pos)
		if nv == null:
			return false
		p.combat_target = int(nv.id)
		vic = nv
	var ws: Dictionary = p.weapon_stats()
	var dist: float = p.pos.distance_to(vic.pos)
	if dist < 3.0:
		# 后撤拉开距离
		var dir := Vector2i(signi(p.cell.x - vic.cell.x), signi(p.cell.y - vic.cell.y))
		if dir == Vector2i.ZERO:
			dir = Vector2i(w.rng.randi_range(-1, 1), w.rng.randi_range(-1, 1))
		var away: Vector2i = w.find_nearby_passable(w.clamp_cell(p.cell + dir * 3), 2)
		if away != Vector2i(-1, -1) and p.path.is_empty():
			path_towards(w, p, away)
		return true
	if dist <= float(ws.range) and w.los_clear_v(p.pos, vic.pos):
		p.path.clear()
		try_attack(w, p, vic)
		return true
	if p.path.is_empty():
		var dst: Vector2i = w.nearest_adjacent(vic.cell, p.cell)
		if dst != Vector2i(-1, -1):
			path_towards(w, p, dst)
	return true

# ---------------------------------------------------------------- 死亡
static func _check_death(w, p) -> void:
	if p.hp <= 0.0 and not p.dead:
		w.on_pawn_death(p)
