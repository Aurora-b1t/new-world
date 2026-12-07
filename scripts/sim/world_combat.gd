extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 命中 / 伤害 / 陷阱 / 死亡结算（Phase 5 从 world.gd 拆出的领域模块）。
## 所有函数以显式 w（SimWorld）参数工作；world.gd 里保留同名薄委托，
## 因此既有调用点（w.apply_damage(...) 等）无需改动。

const Health := preload("res://scripts/sim/health.gd")
const Factions := preload("res://scripts/sim/factions.gd")

const ORTHO := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## 陷阱与尖桩阵结算：踩上去按建筑定义造成伤害。
##  — 尖桩阵：任何踩上去的单位每 2 秒被扎伤一次，永久存在；
##  — 一次性陷阱：只对敌对者生效（自己人与部落商人不会踩响），触发后销毁。
static func check_trap(w, target) -> void:
	var b = w.bld_at(target.cell)
	if b == null or b.state != "ok":
		return
	var def: Dictionary = Defs.BUILDINGS.get(b.def_id, {})
	# 尖桩阵：任何踩上去的人都会持续被扎伤（每 2 秒一次），永久存在
	if bool(def.get("spike", false)):
		if int(target.get_meta("spike_cd", 0)) > w.t:
			return
		target.set_meta("spike_cd", w.t + 20)
		apply_damage(w, target, 4.0, null)
		return
	if not bool(def.get("trap", false)):
		return
	# 一次性陷阱：只对敌对者生效（自己人不会踩响，部落商人也不该被自家陷阱扎伤）
	if target.etype == "pawn" and int(target.faction) in [0, 2]:
		return
	w.remove_entity(b)
	if target.etype == "pawn":
		w.push_event("%s 踩中了陷阱！" % target.display_name(), "danger", false)
	elif target.etype == "animal":
		w.push_event("一只%s踩中了陷阱。" % Defs.ANIMALS[target.species].name, "info", false)
	apply_damage(w, target, 22.0, null)

## 某格提供的远程掩体闪避率（自身格或相邻格的工事，取最大值）
static func cover_value(w, c: Vector2i) -> float:
	var best := 0.0
	for d in [Vector2i.ZERO] + ORTHO:
		var b = w.bld_at(c + d)
		if b == null or b.state != "ok":
			continue
		best = maxf(best, float(Defs.BUILDINGS.get(b.def_id, {}).get("cover", 0.0)))
	return best

## 统一伤害入口：护甲减免 → 记录伤口 → 护甲磨损 → 倒地/死亡分支。
static func apply_damage(w, target, dmg: float, attacker) -> void:
	var incoming: float = dmg
	var kind := "blunt"
	if target.etype == "pawn":
		# 伤口类型（用于护甲减免与伤口分类）
		if attacker != null:
			if str(attacker.etype) == "animal":
				kind = "bite"
			elif str(attacker.etype) == "pawn":
				kind = Health.weapon_kind(str(attacker.weapon))
		incoming = Health.reduce_damage(target, dmg, kind)
	target.hp = float(target.hp) - incoming
	w.push_fx({"k": "hit", "a": target.pos})
	if target.etype == "pawn":
		Health.apply_hit(w, target, incoming, kind, w.rng)
		# 护甲被磨损/击碎
		var broken: Array = Health.wear_gear(target, dmg)
		if not broken.is_empty():
			w.apply_mood_buff(target, "衣衫褴褛", -3.0, 0.6)
			for br in broken:
				var iname: String = str(Defs.ITEMS.get(str(br.item), {}).get("name", str(br.item)))
				w.push_event("%s 的%s被打坏了。" % [target.display_name(), iname], "warn", false)
		if target.sleeping:
			target.sleeping = false
			# 被惊醒只清占用，认领关系保留
			if target.bed_id != 0 and w.entities.has(target.bed_id):
				w.entities[target.bed_id].bed_user = 0
		if target.hp <= 0.0:
			on_pawn_death(w, target, attacker)
		elif int(target.faction) == 1 and target.hp <= 12.0 and not target.downed:
			# 重伤的袭击者倒地：可被殖民者招降或放走（Phase 2 俘虏系统）
			target.downed = true
			if not target.job.is_empty():
				w.release_job(target)
				target.job = {}
			target.path.clear()
			w.push_event("一名袭击者倒下了——可以派人劝降，或放他一条生路。", "info", false)
		elif target.faction == 0 and target.hp <= 30.0 and not target.downed:
			target.downed = true
			if not target.job.is_empty():
				w.release_job(target)
				target.job = {}
			# 倒地后拿不住东西：携带物掉在原地
			if not target.carried.is_empty():
				w.add_item(target.carried[0], int(target.carried[1]), target.cell)
				target.carried = []
	elif target.etype == "animal":
		target.flee_from = attacker.cell if attacker != null and "cell" in attacker else target.cell
		if target.temper == "retaliate" and attacker != null and attacker.etype == "pawn":
			target.target_id = attacker.id
		if target.hp <= 0.0:
			w.spawn_item("corpse_animal", 1, target.cell)
			w.hunt_des.erase(target.id)
			w.remove_entity(target)
	elif target.etype == "bld":
		if target.hp <= 0.0:
			w.push_event("%s 被摧毁了！" % Defs.BUILDINGS[target.def_id].name, "danger")
			w.remove_entity(target)

## 人物死亡结算：释放床位/座位、掉落装备与携带物、生成尸体、阵营善后与判负。
static func on_pawn_death(w, p, _attacker = null) -> void:
	if p.dead:
		return
	p.dead = true
	w.release_bed(p)
	w.release_table_seat(p)
	if p.weapon != "":
		w.add_item(p.weapon, 1, p.cell)
	if not p.carried.is_empty():
		w.add_item(p.carried[0], int(p.carried[1]), p.cell)
	if not p.job.is_empty():
		# P2：原先用 release_for(target) —— target==0 的任务（灭火/播种/捕鱼）会被整批误删。
		# 改为只释放这个 pawn 自己认领的那一条。
		w.release_job(p)
		p.job = {}
	var corpse = w.spawn_item("corpse_human", 1, p.cell)
	corpse.set_meta("who", str(p.pname))
	w.remove_entity(p)
	if p.faction == 0:
		w.colonists.erase(p.id)
		w.push_event("%s 陨落了。" % p.display_name(), "danger")
		if w.governor == p:
			w.governor = null
		# Phase 6：情感羁绊断链——伴侣痛失爱人、师徒关系解除
		if int(p.partner) != 0:
			var pt2 = w.entities.get(int(p.partner))
			if pt2 != null and not pt2.dead:
				pt2.partner = 0
				w.apply_mood_buff(pt2, "痛失伴侣", -10.0, 2.0)
				w.push_event("%s 痛失伴侣 %s，久久无法释怀。" % [pt2.display_name(), p.display_name()],
					"danger", false)
		if int(p.mentor_id) != 0:
			var mn = w.entities.get(int(p.mentor_id))
			if mn != null and int(mn.apprentice_id) == int(p.id):
				mn.apprentice_id = 0
				w.apply_mood_buff(mn, "痛失爱徒", -4.0, 1.2)
		if int(p.apprentice_id) != 0:
			var ap = w.entities.get(int(p.apprentice_id))
			if ap != null and int(ap.mentor_id) == int(p.id):
				ap.mentor_id = 0
				w.apply_mood_buff(ap, "良师已逝", -5.0, 1.2)
		# 纪念碑：有纪念碑时全队到碑前悼念
		if w.has_monument():
			w.apply_mood_all("在纪念碑前悼念", 6.0, 0.8)
		# 逝者的交情：挚友悲痛，宿敌如释重负；同时清除对他人的记忆
		for cid in w.colonists:
			var q = w.entities.get(cid)
			if q == null or q.dead:
				continue
			var rel: float = q.rel_of(p.id)
			if rel >= Defs.REL_BEST:
				w.apply_mood_buff(q, Defs.REL_DEAD_MOOD, -10.0, 1.2)
				w.push_event("%s 悲痛欲绝——失去了一位挚友。" % q.display_name(), "danger", false)
			elif rel <= Defs.REL_RIVAL:
				w.apply_mood_buff(q, Defs.REL_RIVAL_DEAD_MOOD, 6.0, 0.8)
		# 所有殖民者抹去对逝者的记忆
		for e2 in w.entities.values():
			if e2 != null and e2.etype == "pawn" and not e2.dead:
				e2.rels.erase(p.id)
		# P1-07：还有在外的远征队时不能直接判负——留守者阵亡但队伍还在，殖民地不算陷落
		if w.colonists.is_empty() and w.caravans.is_empty():
			w.over = true
			w.push_event("殖民地陷落了……", "danger")
		elif w.colonists.is_empty():
			w.push_event("留守的殖民者全部阵亡，殖民地只剩在外远征队……", "danger")
	elif int(p.faction) == 1:
		w.stats["raiders_slain"] = int(w.stats.get("raiders_slain", 0)) + 1
		Factions.on_raider_killed(w, str(p.faction_id))
		w.push_event("一名袭击者被击毙。", "info", false)
	elif int(p.faction) == 2:
		# 部落商人不是袭击者：误杀会断掉贸易往来并让商队记恨
		w.push_event("部落商人「%s」遇难了——贸易之路断了。" % str(p.pname), "danger")
		w.apply_mood_all("商人遇难", -4.0, 0.6)

## 离场/逃走：只标记死亡并从世界移除，不触发死亡结算（不掉落、不判负）
static func despawn_raider(w, p) -> void:
	if p.dead:
		return
	p.dead = true
	w.remove_entity(p)

## 流浪者/游商离场（同 despawn_raider，语义化别名）
static func despawn_wanderer(w, p) -> void:
	if p.dead:
		return
	p.dead = true
	w.remove_entity(p)
