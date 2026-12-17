extends RefCounted

## 移动、寻路推进、失败节流与「被墙困住」自救。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const DT := 0.1

const AI := preload("res://scripts/sim/pawn_ai.gd")
const Needs := preload("res://scripts/sim/ai/pawn_needs.gd")

# ---------------------------------------------------------------- 移动
static func _move(w, p) -> void:
	if p.path.is_empty():
		Needs._arrive_bed(p)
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
		Needs._arrive_bed(p)
	# 搬运中的倒地者跟随（并校验其仍然倒地——若中途自愈则自动放下，P0-13）
	if p.carrying_pawn != 0:
		var tp = w.entities.get(p.carrying_pawn)
		if tp == null or bool(tp.dead) or not bool(tp.downed):
			w.drop_carried(p)
		else:
			tp.cell = p.cell
			tp.pos = p.pos
			tp.rpos = p.pos
	# v2.10：囚车押送队列里的随车俘虏跟着看守走
	var chain: Array = w.escort_chains.get(int(p.id), [])
	for xid in chain:
		var xp = w.entities.get(int(xid))
		if xp != null and not xp.dead and bool(xp.downed):
			xp.cell = p.cell
			xp.pos = p.pos
			xp.rpos = p.pos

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
		AI._abort(w, p)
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
