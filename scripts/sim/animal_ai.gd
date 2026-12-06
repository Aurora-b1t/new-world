extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 野生动物行为。w=SimWorld，a=animal 实例。

const DT := 0.1

static func tick(w, a) -> void:
	if a.hp <= 0:
		return
	if a.attack_cd > 0.0:
		a.attack_cd -= DT
	# P1-09：游荡/逃跑冷却必须每 tick 统一递减。
	# 旧实现只在 _wander() 里递减，而逃跑中的鹿不会进入 _wander，
	# 于是 wander_cd 永远停在 1.0，逃跑一次就冻僵在原地。
	if a.wander_cd > 0.0:
		a.wander_cd -= DT
	if a.domestic:
		_domestic(w, a)
	else:
		match a.temper:
			"predator":
				_predator(w, a)
			"retaliate":
				_wanderer(w, a)
			_:
				_skittish(w, a)
	_move(w, a)

## 家畜：温顺待在围栏附近（无围栏时以营地为中心），不逃离、不伤人
static func _domestic(w, a) -> void:
	a.state = "wander"
	_wander_pen(w, a)

static func _nearest_threat(w, a) -> Object:
	# 4.5格内的殖民者视为威胁；家畜与驯化中的动物已经习惯人，不再视为威胁
	if a.domestic or w.tame_des.has(a.id):
		return null
	var best: Object = null
	var bd := 4.5
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead or p.downed:
			continue
		var d: float = p.pos.distance_to(a.pos)
		if d < bd:
			bd = d
			best = p
	return best

static func _skittish(w, a) -> void:
	# 受伤逃离猎人；否则见人就走
	if a.hp < a.max_hp and a.flee_from != Vector2i(-9999, -9999):
		if a.path.is_empty() or a.state != "flee":
			_flee_from(w, a, a.flee_from)
			return
	var thr = _nearest_threat(w, a)
	if thr != null:
		_flee_from(w, a, thr.cell)

static func _flee_from(w, a, from_cell: Vector2i) -> void:
	if a.wander_cd > 0.0:
		return
	a.wander_cd = 1.0
	a.state = "flee"
	var dir := Vector2i(signi(a.cell.x - from_cell.x), signi(a.cell.y - from_cell.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i(w.rng.randi_range(-1, 1), w.rng.randi_range(-1, 1))
	var dst: Vector2i = a.cell + dir * w.rng.randi_range(4, 7)
	dst = w.clamp_cell(dst)
	var spot: Vector2i = w.find_nearby_passable(dst, 3)
	if spot != Vector2i(-1, -1):
		a.path = w.find_path_animal(a.cell, spot)
	a.flee_from = from_cell

static func _wanderer(w, a) -> void:
	# 野猪：受击时反击追击攻击者
	if a.hp < a.max_hp and a.target_id != 0:
		var t = w.entities.get(a.target_id)
		if t == null or t.get("dead") or (t.etype == "pawn" and t.downed) or t.pos.distance_to(a.pos) > 14.0:
			a.target_id = 0
		elif t != null:
			var dist: float = a.pos.distance_to(t.pos)
			if dist <= 1.6:
				a.state = "chase"
				if a.attack_cd <= 0.0:
					a.attack_cd = 1.1
					w.apply_damage(t, 8.0 * w.rng.randf_range(0.85, 1.15), a)
			else:
				a.state = "chase"
				# 追击重寻路节流：目标每 tick 移动会不断生成新 key，
				# 寻路失败时若每 tick 重算整张 A* 会吃掉上百毫秒（性能基准头号热点）。
				if a.path.is_empty() and a.wander_cd <= 0.0:
					a.wander_cd = 0.8
					var dst: Vector2i = w.nearest_adjacent(t.cell, a.cell)
					if dst != Vector2i(-1, -1):
						a.path = w.find_path_animal(a.cell, dst)
			return
	_wander(w, a)

static func _predator(w, a) -> void:
	# 美洲豹：重伤逃离，否则主动袭击 6 格内的殖民者
	if a.hp < a.max_hp * 0.3:
		if a.state != "leave":
			a.state = "leave"
			a.order_cell = w.nearest_edge_cell(a.cell)
		if a.cell == a.order_cell or (a.order_cell.x < 0):
			w.remove_entity(a)
			return
		if a.path.is_empty():
			a.path = w.find_path_animal(a.cell, a.order_cell)
			if a.path.is_empty():
				w.remove_entity(a)
				return
		return
	var thr = _nearest_threat(w, a)
	if thr != null:
		var dist: float = a.pos.distance_to(thr.pos)
		if dist <= 1.6:
			a.state = "chase"
			if a.attack_cd <= 0.0:
				a.attack_cd = 1.0
				w.apply_damage(thr, 12.0 * w.rng.randf_range(0.85, 1.15), a)
		else:
			a.state = "chase"
			# 同上：追击重寻路节流，避免每 tick 全图 A*
			if a.path.is_empty() and a.wander_cd <= 0.0:
				a.wander_cd = 0.8
				var dst: Vector2i = w.nearest_adjacent(thr.cell, a.cell)
				if dst != Vector2i(-1, -1):
					a.path = w.find_path_animal(a.cell, dst)
		return
	a.state = "wander"
	_wander(w, a)

static func _wander(w, a) -> void:
	if a.wander_cd > 0.0 or not a.path.is_empty():
		return
	a.wander_cd = w.rng.randf_range(2.0, 6.0)
	var c: Vector2i = a.cell + Vector2i(w.rng.randi_range(-5, 5), w.rng.randi_range(-5, 5))
	c = w.clamp_cell(c)
	var spot: Vector2i = w.find_nearby_passable(c, 2)
	if spot != Vector2i(-1, -1):
		a.path = w.find_path_animal(a.cell, spot)

## 家畜游走：以 pen（无则以营地）为中心 ±4 格
static func _wander_pen(w, a) -> void:
	if a.wander_cd > 0.0 or not a.path.is_empty():
		return
	a.wander_cd = w.rng.randf_range(2.0, 6.0)
	var anchor: Vector2i = a.pen if a.pen != Vector2i(-1, -1) else w.home
	var c: Vector2i = anchor + Vector2i(w.rng.randi_range(-4, 4), w.rng.randi_range(-4, 4))
	c = w.clamp_cell(c)
	var spot: Vector2i = w.find_nearby_passable(c, 3)
	if spot != Vector2i(-1, -1) \
			and Vector2(spot).distance_to(Vector2(anchor)) < 7.0:
		a.path = w.find_path_animal(a.cell, spot)

static func _move(w, a) -> void:
	if a.path.is_empty():
		if a.state == "flee" or a.state == "chase":
			a.state = "wander"
		return
	var speed: float = float(Defs.ANIMALS[a.species].speed)
	var step := speed * DT
	var guard := 0
	while step > 0.0001 and not a.path.is_empty():
		guard += 1
		if guard > 40:
			break
		var nxt: Vector2i = a.path[0]
		if not w.animal_can_enter(nxt):
			a.path.clear()
			return
		var target: Vector2 = Vector2(nxt) + Vector2(0.5, 0.5)
		var to: Vector2 = target - a.pos
		var d: float = to.length()
		if d <= step:
			a.pos = target
			a.cell = nxt
			a.path.pop_front()
			step -= d
			w.check_trap(a)
			if a.hp <= 0.0:
				return
		else:
			a.pos += to.normalized() * step
			step = 0.0
