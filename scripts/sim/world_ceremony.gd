extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 仪式与节庆演出（v2.10）：殖民者放下手头的活，聚到营地空地/篝火旁参加演出，
## 结束后按参与情况结算心情、娱乐与交情。
## 状态放在 w.ceremony = {kind, cell:[x,y], start, until, n, wine}，随存档与增量同步；
## 渲染层只读状态与特效队列，不做业务判断。全部函数以显式 w（SimWorld）参数工作。

const Social := preload("res://scripts/sim/ai/pawn_social.gd")

const KINDS := {
	"festival": {"name": "部落节庆", "mood": 8.0, "bubble": "🎶"},
	"harvest": {"name": "丰收节", "mood": 6.0, "bubble": "🥁"},
	"memorial": {"name": "悼念仪式", "mood": 4.0, "bubble": "🕯"},
}
const DURATION_TICKS := 300   # 30 秒（10 tick/秒）
const RADIUS := 3.0
const HARVEST_EVERY_DAYS := 10
const HARVEST_MEALS := 12
const HOST_MEALS := 8

static func active(w) -> bool:
	return not w.ceremony.is_empty() and int(w.ceremony.get("until", 0)) > int(w.t)

static func cell_of(w) -> Vector2i:
	var c = w.ceremony.get("cell", [-1, -1])
	if typeof(c) != TYPE_ARRAY or (c as Array).size() < 2:
		return Vector2i(-1, -1)
	return Vector2i(int(c[0]), int(c[1]))

static func kind_of(w) -> String:
	return str(w.ceremony.get("kind", ""))

static func can_start(w) -> bool:
	return w.ceremony.is_empty() and w.count_faction(1) == 0 and not w.colonists.is_empty()

## 演出场地：优先篝火/火盆/部落鼓旁，否则营地中心
static func spot_for(w) -> Vector2i:
	for b in w.bld_list:
		if b.state != "ok":
			continue
		if int(Defs.BUILDINGS.get(b.def_id, {}).get("light", 0)) > 0 or str(b.def_id) == "drum":
			var c: Vector2i = w.find_nearby_passable(b.cell, 2)
			if c != Vector2i(-1, -1):
				return c
	return w.find_nearby_passable(w.home, 3)

static func start(w, kind: String) -> bool:
	if not KINDS.has(kind) or not can_start(w):
		return false
	var c: Vector2i = spot_for(w)
	if c == Vector2i(-1, -1):
		return false
	w.ceremony = {"kind": kind, "cell": [c.x, c.y], "start": int(w.t),
		"until": int(w.t) + DURATION_TICKS, "n": 0, "wine": 0}
	w.push_event("%s开始了——殖民者放下手头的活，围到营地旁。" % str(KINDS[kind].name), "ok")
	w.push_fx({"k": "ceremony", "a": Vector2(c) + Vector2(0.5, 0.5)})
	return true

## 玩家主动办节庆（指令面板）：消耗 8 份炖菜，有玉米酒再添 2 份
static func host(w) -> bool:
	if not can_start(w):
		w.push_event("现在没法办节庆（有袭击或已经在办）。", "warn", false)
		return false
	if w.count_item("meal") < HOST_MEALS:
		w.push_event("办节庆需要 %d 份炖菜。" % HOST_MEALS, "warn", false)
		return false
	w.remove_items("meal", HOST_MEALS)
	var wine: int = mini(2, w.count_item("chicha"))
	if wine > 0:
		w.remove_items("chicha", wine)
	if not start(w, "festival"):
		return false
	w.ceremony["wine"] = wine
	return true

## 每 10 tick 推进一次：袭击打断、演出特效、在场人数统计、结束结算与丰收节排期
static func tick(w) -> void:
	if not w.ceremony.is_empty():
		if not active(w):
			_finish(w)
		elif w.count_faction(1) > 0:
			w.push_event("袭击打断了演出，人群四散！", "danger")
			w.push_fx({"k": "alarm", "a": Vector2(cell_of(w)) + Vector2(0.5, 0.5)})
			w.ceremony = {}
		else:
			_perform(w)
	_maybe_harvest(w)

## 演出中：音符在场地上空飘起，并统计在场人数
static func _perform(w) -> void:
	var c: Vector2i = cell_of(w)
	w.push_fx({"k": "note", "a": Vector2(c) + Vector2(w.rng.randf_range(-2.5, 2.5),
		w.rng.randf_range(-2.0, 2.0))})
	var n := 0
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p != null and not p.dead and Vector2(p.cell).distance_to(Vector2(c)) <= RADIUS + 1.0:
			n += 1
	w.ceremony["n"] = n

## 落幕：参与者心情/娱乐/社交恢复，两两交情 +1；玉米酒与部落鼓追加加成
static func _finish(w) -> void:
	var def: Dictionary = KINDS.get(kind_of(w), {})
	var c: Vector2i = cell_of(w)
	var mood: float = float(def.get("mood", 6.0))
	if int(w.ceremony.get("wine", 0)) > 0:
		mood += 4.0
	if w.count_built("drum") > 0:
		mood += 2.0
	var joined: Array = []
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p == null or p.dead:
			continue
		if str(p.job.get("type", "")) == "ceremony" \
				or Vector2(p.cell).distance_to(Vector2(c)) <= RADIUS + 1.0:
			joined.append(p)
	for p in joined:
		w.apply_mood_buff(p, str(def.get("name", "节庆")), mood, 1.0)
		p.fun = minf(100.0, float(p.fun) + 25.0)
		p.social = minf(100.0, float(p.social) + 20.0)
		if str(p.job.get("type", "")) == "ceremony":
			p.job = {}
		w.push_fx({"k": "firework", "a": Vector2(p.cell) + Vector2(0.5, 0.5)})
	# 在场者两两交情 +1（最多前 8 人，避免人数多时 O(n²) 失控）
	var cap: int = mini(joined.size(), 8)
	for i in cap:
		for j in range(i + 1, cap):
			Social._rel_both(w, joined[i], joined[j], 1.0)
	w.push_event("%s落幕：%d 人尽兴而归（心情 +%d）。" % [
		str(def.get("name", "节庆")), joined.size(), int(mood)], "ok")
	w.ceremony = {}

## 丰收节：第 5 天起、存粮充足（炖菜 ≥12）时每 10 天一次；hazards 关闭的测试夹具不触发
static func _maybe_harvest(w) -> void:
	if not w.hazards or w.day() < 5 or not can_start(w):
		return
	var next_at: int = int(w.stats.get("harvest_fest_at", 0))
	if next_at == 0:
		w.stats["harvest_fest_at"] = int(w.t) + int(w.DAY_TICKS) * HARVEST_EVERY_DAYS
		return
	if w.t < next_at:
		return
	if w.count_item("meal") < HARVEST_MEALS:
		# 存粮不够：两天后再看
		w.stats["harvest_fest_at"] = int(w.t) + int(w.DAY_TICKS) * 2
		return
	w.stats["harvest_fest_at"] = int(w.t) + int(w.DAY_TICKS) * HARVEST_EVERY_DAYS
	start(w, "harvest")
