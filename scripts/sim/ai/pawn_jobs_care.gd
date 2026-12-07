extends RefCounted

## 生活照料：进食/换装/救护/治疗/安葬。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const Health := preload("res://scripts/sim/health.gd")

const AI := preload("res://scripts/sim/pawn_ai.gd")
const Move := preload("res://scripts/sim/ai/pawn_move.gd")
const Social := preload("res://scripts/sim/ai/pawn_social.gd")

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
		AI._abort(w, p)
		return
	if p.cell == it.cell and p.path.is_empty():
		var slot_now: String = str(Defs.ITEMS[it.item_id].get("slot", ""))
		var old: String = p.body_item if slot_now == "body" else p.head_item
		var slot: String = Health.equip_gear(p, str(it.item_id))
		if slot == "":
			AI._abort(w, p)
			return
		# 换下的旧装备放回地面
		if old != "":
			w.add_item(old, 1, p.cell)
		# P1-01：只取一件，不能把整堆护甲一起删掉
		w.take_from_item(it, 1)
		AI._abort(w, p)
		return
	if p.path.is_empty():
		var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
		if dst == Vector2i(-1, -1):
			AI._abort(w, p)
			return
		if not Move._goto(w, p, dst):
			return

static func _do_equip(w, p) -> void:
	var it = w.entities.get(p.job.target)
	if it == null or it.etype != "item":
		AI._abort(w, p)
		return
	if p.cell == it.cell and p.path.is_empty():
		if bool(p.get_meta("swap_weapon", false)) and p.weapon != "":
			w.add_item(p.weapon, 1, p.cell)
			p.set_meta("swap_weapon", false)
		p.weapon = it.item_id
		# P1-01：开局「火绳枪×2」只该拿走一把，整堆删除会让第二把凭空消失
		w.take_from_item(it, 1)
		AI._abort(w, p)
		return
	if p.path.is_empty():
		var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
		if dst == Vector2i(-1, -1):
			AI._abort(w, p)
			return
		if not Move._goto(w, p, dst):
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
		AI._abort(w, p)

## 取餐：走到食物（地面堆或灶台库存）旁，拿一份端在手里
static func _eat_fetch(w, p) -> void:
	var tid := int(p.job.target)
	if tid >= 0:
		var it = w.entities.get(tid)
		if it == null or it.etype != "item":
			AI._abort(w, p)
			return
		# P2：目标在派工后腐坏了就不能吃（腐坏食物是废弃物，强吃会闹肚子）
		if str(it.item_id) == "rotten":
			AI._abort(w, p)
			return
		# 目标格被堵时允许在相邻格取食
		var at_src: bool = p.cell == it.cell \
				or (not w.pawn_can_enter(it.cell, p) and w.is_adjacent(p.cell, it.cell))
		if at_src and p.path.is_empty():
			if int(int(it.count)) <= int(it.reserved):
				AI._abort(w, p)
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
				AI._abort(w, p)
			return
		if p.path.is_empty():
			var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
			if dst == Vector2i(-1, -1):
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst):
				return
		return
	# 来自建筑（灶台）库存的食物
	var b = w.entities.get(-tid)
	if b == null or b.etype != "bld" or int(b.inv.get(str(p.job.item), 0)) <= 0:
		AI._abort(w, p)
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
			AI._abort(w, p)
		return
	if p.path.is_empty():
		var dst2: Vector2i = w.nearest_adjacent(b.cell, p.cell)
		if dst2 == Vector2i(-1, -1):
			AI._abort(w, p)
			return
		if not Move._goto(w, p, dst2):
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
		AI._abort(w, p)
		return
	var item_id: String = str(p.carried[0])
	var def: Dictionary = Defs.ITEMS.get(item_id, {})
	p.hunger = minf(100.0, p.hunger + float(def.get("nutrition", 20)))
	var at_table: bool = int(p.table_id) != 0 and w.entities.has(int(p.table_id))
	if str(item_id) == "meal":
		if at_table:
			Social._table_social(w, p, w.entities[int(p.table_id)])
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
	AI._abort(w, p)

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
		AI._abort(w, p)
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
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst):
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
					AI._abort(w, p)
					return
				if not Move._goto(w, p, d2):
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
			Social._rel_adjust(w, tp2, p, 5.0)
			Social._rel_adjust(w, p, tp2, 2.0)
			AI._finish(w, p)

static func _do_tend(w, p) -> void:
	var t = w.entities.get(p.job.target)
	if t == null or t.etype != "pawn" or t.dead:
		if not p.carried.is_empty():
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		AI._abort(w, p)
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
			if not Move.path_towards(w, p, dst):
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
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst2):
				return
	else:
		if AI._progress(w, p):
			var kind := "none"
			if not p.carried.is_empty() and str(p.carried[0]) == "herbs":
				kind = "herbs"
			elif not p.carried.is_empty() and str(p.carried[0]) == "medicine":
				kind = "medicine"
			if kind != "none":
				p.carried = []
			w.finish_tend(p, t, kind)
			# 妙手回春：伤员感激，医者也欣慰
			Social._rel_adjust(w, t, p, 2.0)
			Social._rel_adjust(w, p, t, 1.0)

static func _want_better_weapon(w, p) -> bool:
	if p.breaking:
		return false
	var cur_i: int = Defs.WEAPON_PREF.find(p.weapon)
	var best_i: int = w.best_weapon_pref_index(p.pos)
	if cur_i < 0:
		cur_i = 99
	return best_i < cur_i
