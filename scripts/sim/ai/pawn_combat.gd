extends RefCounted

## 战斗判定、威胁反应、近战追击、征召指令与训练。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const DT := 0.1

const AI := preload("res://scripts/sim/pawn_ai.gd")
const Move := preload("res://scripts/sim/ai/pawn_move.gd")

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
		Move.path_towards(w, p, dst)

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
			Move.path_towards(w, p, dst)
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
			Move.path_towards(w, p, p.order_cell)

static func _do_train(w, p) -> void:
	var dummy = w.entities.get(p.job.target)
	if dummy == null or dummy.etype != "bld" or dummy.state != "ok":
		AI._abort(w, p)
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
				Move._mark_nav_fail(w, p)
				AI._abort(w, p)
				return
		if p.cell == dst and p.path.is_empty():
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 8.0
			return
		if p.path.is_empty():
			Move._goto(w, p, dst)
		return
	p.set_meta("train_skill", sk)
	if AI._progress(w, p):
		w.finish_train(p, dummy)
