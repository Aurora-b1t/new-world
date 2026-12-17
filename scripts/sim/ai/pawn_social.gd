extends RefCounted

## 社交需求、交谈、消遣、关系与情绪联动。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

const AI := preload("res://scripts/sim/pawn_ai.gd")
const Move := preload("res://scripts/sim/ai/pawn_move.gd")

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
		AI._abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		if int(w.t) > int(p.job.get("until", 0)):
			# 对方一直走动追不上：作罢
			AI._abort(w, p)
			return
		if w.is_adjacent(p.cell, t.cell) or p.cell == t.cell:
			p.job.stage = "talk"
			p.job.until = int(w.t) + 40
			return
		if p.path.is_empty():
			var dst: Vector2i = t.cell if w.pawn_can_enter(t.cell, p) else w.nearest_adjacent(t.cell, p.cell)
			if dst == Vector2i(-1, -1) or not Move.path_towards(w, p, dst):
				p.set_meta("chat_cd", int(w.t) + int(w.DAY_TICKS * 0.2))
				AI._abort(w, p)
			return
		# P1-10：仍在赶路时必须在 goto 分支结束，不能落到下面的「交谈结算」，
		# 否则相隔两张地图的两人会在 2 tick 内瞬间完成交流。
		return
	# 交谈中：聊到点子上了结
	if int(w.t) < int(p.job.get("until", 0)):
		return
	_chat_resolve(w, p, t)
	AI._abort(w, p)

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
		AI._abort(w, p)
		return
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		if w.is_adjacent(p.cell, b.cell) or p.cell == b.cell:
			p.job.stage = "play"
			p.job.until = int(w.t) + 60
			return
		if p.path.is_empty():
			var dst: Vector2i = b.cell if w.pawn_can_enter(b.cell, p) else w.nearest_adjacent(b.cell, p.cell)
			if dst == Vector2i(-1, -1) or not Move.path_towards(w, p, dst):
				# 走不到娱乐设施：冷却后不再反复尝试
				p.set_meta("recreate_cd", int(w.t) + int(w.DAY_TICKS * 0.3))
				AI._abort(w, p)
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
	AI._abort(w, p)

## 双向好感调整
## 参加仪式/节庆演出（v2.10）：走到场地附近，然后原地庆祝到仪式结束
static func _do_ceremony(w, p) -> void:
	if not w.ceremony_active():
		AI._abort(w, p)
		return
	var c: Vector2i = w.ceremony_cell()
	var stage: String = str(p.job.get("stage", "goto"))
	if stage == "goto":
		if Vector2(p.cell).distance_to(Vector2(c)) <= 2.5:
			p.job.stage = "dance"
			p.path.clear()
			return
		if p.path.is_empty():
			var dst: Vector2i = w.find_nearby_passable(
				c + Vector2i(w.rng.randi_range(-2, 2), w.rng.randi_range(-2, 2)), 2)
			if dst == Vector2i(-1, -1) or not Move.path_towards(w, p, dst):
				# 走不到场地：冷却一会儿再试，不反复空转
				p.set_meta("ceremony_cd", int(w.t) + 200)
				AI._abort(w, p)
			return
		# 赶路途中不能落到下面的「庆祝恢复」
		return
	# 庆祝中：缓慢恢复娱乐与社交，并时不时冒出音符气泡
	p.fun = minf(100.0, float(p.fun) + 0.3)
	p.social = minf(100.0, float(p.social) + 0.2)
	if int(w.t) % 60 == 0:
		var WC = load("res://scripts/sim/world_ceremony.gd")
		_bubble(w, p, str(WC.KINDS.get(str(w.ceremony.get("kind", "")), {}).get("bubble", "🎶")), 4.0)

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

# ---------------------------------------------------------------- Phase 6：情感羁绊
## 每日结算：清理悬空指向 → 尝试结为伴侣 → 尝试收徒/拜师。
## 结果写入 pawn.partner / mentor_id / apprentice_id，随存档与全量同步。
static func tick_daily(w) -> void:
	ensure_links(w)
	_try_partners(w)
	_try_mentors(w)

## 死亡/离场后清理双向指向，避免出现「伴侣/师父指向已不存在的实体」
static func ensure_links(w) -> void:
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p == null or p.dead:
			continue
		if int(p.partner) != 0:
			var q = w.entities.get(int(p.partner))
			if q == null or q.dead or int(q.partner) != int(p.id):
				p.partner = 0
		if int(p.mentor_id) != 0:
			var m = w.entities.get(int(p.mentor_id))
			if m == null or m.dead or int(m.apprentice_id) != int(p.id):
				p.mentor_id = 0
		if int(p.apprentice_id) != 0:
			var a = w.entities.get(int(p.apprentice_id))
			if a == null or a.dead or int(a.mentor_id) != int(p.id):
				p.apprentice_id = 0

## 结为伴侣：双方未婚、好感 ≥85、心情 ≥55，每日 6% 概率（每次最多成一对）
static func _try_partners(w) -> void:
	var cols: Array = []
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p != null and not p.dead and not p.downed:
			cols.append(p)
	for i in cols.size():
		for j in range(i + 1, cols.size()):
			var a = cols[i]
			var b = cols[j]
			if int(a.partner) != 0 or int(b.partner) != 0:
				continue
			if float(a.rel_of(int(b.id))) < 85.0:
				continue
			if float(a.mood) < 55.0 or float(b.mood) < 55.0:
				continue
			if w.rng.randf() >= 0.06:
				continue
			a.partner = int(b.id)
			b.partner = int(a.id)
			w.apply_mood_buff(a, "喜结连理", 10.0, 2.0)
			w.apply_mood_buff(b, "喜结连理", 10.0, 2.0)
			w.apply_mood_all("同喜", 2.0, 0.5)
			w.push_event("%s 与 %s 在篝火前结为伴侣。" % [a.display_name(), b.display_name()], "info")
			w.mark_full_sync(int(a.id))
			w.mark_full_sync(int(b.id))
			return

## 收徒：徒弟某项技能 ≤2、师父同项 ≥7、彼此好感 ≥50；每日每人 8% 概率
static func _try_mentors(w) -> void:
	var types := ["construct", "plants", "cook", "craft", "medical", "shooting", "melee"]
	for pid in w.colonists:
		var a = w.entities.get(int(pid))
		if a == null or a.dead or int(a.apprentice_id) != 0:
			continue
		for sk in types:
			if int(a.skill(str(sk))) > 2:
				continue
			for id2 in w.colonists:
				if int(id2) == int(a.id):
					continue
				var m = w.entities.get(int(id2))
				if m == null or m.dead or int(m.apprentice_id) != 0:
					continue
				if int(m.skill(str(sk))) < 7:
					continue
				if float(a.rel_of(int(m.id))) < 50.0:
					continue
				if w.rng.randf() >= 0.08:
					continue
				a.mentor_id = int(m.id)
				m.apprentice_id = int(a.id)
				w.apply_mood_buff(a, "拜师学艺", 6.0, 1.5)
				w.apply_mood_buff(m, "收徒传艺", 6.0, 1.5)
				w.push_event("%s 拜 %s 为师，学习%s。" % [a.display_name(), m.display_name(),
					str(Defs.SKILL_NAMES.get(str(sk), str(sk)))], "info", false)
				w.mark_full_sync(int(a.id))
				w.mark_full_sync(int(m.id))
				return

## 关系摘要（UI 用）：["伴侣：X", "师父：Y", "徒弟：Z"]
static func bonds_text(w, p) -> Array:
	var out: Array = []
	var q = w.entities.get(int(p.partner)) if int(p.partner) != 0 else null
	if q != null and not q.dead:
		out.append("伴侣：" + str(q.pname))
	var m = w.entities.get(int(p.mentor_id)) if int(p.mentor_id) != 0 else null
	if m != null and not m.dead:
		out.append("师父：" + str(m.pname))
	var a = w.entities.get(int(p.apprentice_id)) if int(p.apprentice_id) != 0 else null
	if a != null and not a.dead:
		out.append("徒弟：" + str(a.pname))
	return out
