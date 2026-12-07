extends RefCounted

## 袭击者（含纵火工兵/吹箭伏兵）、商人与死亡结算。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const DT := 0.1

const Move := preload("res://scripts/sim/ai/pawn_move.gd")
const Combat := preload("res://scripts/sim/ai/pawn_combat.gd")

# ---------------------------------------------------------------- 商人AI
static func _merchant_ai(w, p) -> void:
	if w.t >= int(p.leave_at):
		if not p.leaving:
			p.leaving = true
			p.order_cell = w.nearest_edge_cell(p.cell)
			Move.path_towards(w, p, p.order_cell)
			return
		if p.cell == p.order_cell or (p.path.is_empty() and p.order_cell != Vector2i(-1, -1) and p.pos.distance_to(Vector2(p.order_cell) + Vector2(0.5, 0.5)) < 1.5):
			w.despawn_wanderer(p)
		elif p.path.is_empty() and p.order_cell.x >= 0:
			Move.path_towards(w, p, p.order_cell)
		return
	# 抵达营地附近后驻足
	if not p.has_meta("arrived"):
		if p.cell == p.order_cell or (p.order_cell.x >= 0 and w.is_adjacent(p.cell, p.order_cell)):
			p.set_meta("arrived", true)
		elif p.path.is_empty():
			Move.path_towards(w, p, p.order_cell)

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
			Move.path_towards(w, p, p.order_cell)
		elif p.cell == p.order_cell:
			w.despawn_raider(p)
		elif p.path.is_empty():
			Move.path_towards(w, p, p.order_cell)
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
		Combat.try_attack(w, p, t2)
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
		Combat.try_attack(w, p, t2)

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
		if not Move.path_towards(w, p, dst):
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
			Move.path_towards(w, p, away)
		return true
	if dist <= float(ws.range) and w.los_clear_v(p.pos, vic.pos):
		p.path.clear()
		Combat.try_attack(w, p, vic)
		return true
	if p.path.is_empty():
		var dst: Vector2i = w.nearest_adjacent(vic.cell, p.cell)
		if dst != Vector2i(-1, -1):
			Move.path_towards(w, p, dst)
	return true

# ---------------------------------------------------------------- 死亡
static func _check_death(w, p) -> void:
	if p.hp <= 0.0 and not p.dead:
		w.on_pawn_death(p)
