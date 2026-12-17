extends RefCounted

## 牢房与俘虏：囚床校验、押送后关押、每日喂食/劝降/越狱、归化结算。
## 全部函数以显式 w（SimWorld）参数工作；world.gd 保留同名薄委托。

const Defs := preload("res://scripts/data/defs.gd")
const Factions := preload("res://scripts/sim/factions.gd")
const PawnGen := preload("res://scripts/sim/pawn_gen.gd")

static func is_prison_bed(w, bed_id: int) -> bool:
	return w.prison_beds.has(int(bed_id))

## 找一张空闲囚床。for_prisoner 给出时，忽略「已为该俘虏排定」的那张；
## 其余押送令已经预定的床不再重复发放（v2.10：押送队列一人一床）。
static func find_free_prison_bed(w, for_prisoner := 0):
	for bid in w.prison_beds:
		var b = w.entities.get(int(bid))
		if b == null or b.state != "ok":
			continue
		if not bool(Defs.BUILDINGS.get(b.def_id, {}).get("bed", false)):
			continue
		if int(b.bed_user) != 0 and w.entities.has(int(b.bed_user)):
			continue
		var taken := false
		for pid in w.escort_orders:
			if int(pid) != int(for_prisoner) and int(w.escort_orders[pid]) == int(b.id):
				taken = true
				break
		if taken:
			continue
		return b
	return null

# ---------------------------------------------------------------- 囚车押送队列（v2.10）
## 某俘虏是否已在别人的押送队列里（返回看守 id，0=不在）
static func carried_by(w, pr_id: int) -> int:
	for gid in w.escort_chains:
		if (w.escort_chains[gid] as Array).has(int(pr_id)):
			return int(gid)
	return 0

## 囚车容量：每辆已建成的囚车可多带 2 名随车俘虏（上限 4）；没有囚车则为 0（一次押一人）
static func cart_capacity(w) -> int:
	return mini(4, w.count_built("prison_cart") * 2)

## 押送队列：把看守周围 4 格内、已下押送令且仍倒地的其他俘虏一并押上囚车
static func chain_nearby(w, guard, primary_id: int) -> Array:
	var cap: int = cart_capacity(w)
	var out: Array = []
	if cap <= 0:
		return out
	for pid in w.escort_orders:
		if out.size() >= cap:
			break
		var id := int(pid)
		if id == int(primary_id) or carried_by(w, id) != 0 or w.captives.has(id):
			continue
		var pr = w.entities.get(id)
		if pr == null or pr.dead or not bool(pr.downed) or int(pr.faction) != 1:
			continue
		if Vector2(pr.cell).distance_to(Vector2(guard.cell)) > 4.0:
			continue
		out.append(id)
	return out

## 把一名俘虏关进囚床（押送到位的唯一收口点）
static func imprison(w, pr, bed) -> void:
	pr.cell = bed.cell
	pr.pos = Vector2(bed.cell) + Vector2(0.5, 0.5)
	pr.path.clear()
	pr.bed_id = int(bed.id)
	bed.bed_user = int(pr.id)
	if int(bed.bed_owner) == 0:
		bed.bed_owner = int(pr.id)
	w.captives[int(pr.id)] = true
	w.escort_orders.erase(int(pr.id))
	w.mark_dirty(int(pr.id))
	w.mark_dirty(int(bed.id))
	w.push_event("%s 被押进了牢房。" % str(pr.pname), "info", false)

## 随车俘虏的囚床：优先押送令指定的床，否则任意空闲囚床
static func chain_bed(w, pr_id: int):
	var bed = w.entities.get(int(w.escort_orders.get(int(pr_id), 0)))
	if bed != null and bed.etype == "bld" and bed.state == "ok" and w.is_prison_bed(int(bed.id)) \
			and (int(bed.bed_user) == 0 or int(bed.bed_user) == int(pr_id)):
		return bed
	return w.find_free_prison_bed(int(pr_id))

## 解散某看守的押送队列：随车俘虏就地放下（押送令保留，等重新派工）
static func drop_chain(w, guard, reason := "") -> void:
	var ids: Array = w.escort_chains.get(int(guard.id), [])
	w.escort_chains.erase(int(guard.id))
	for xid in ids:
		var xp = w.entities.get(int(xid))
		if xp == null or xp.dead:
			continue
		xp.cell = guard.cell
		xp.pos = guard.pos
		xp.rpos = xp.pos
		xp.path.clear()
		w.mark_dirty(int(xp.id))
	if reason != "" and not ids.is_empty():
		w.push_event("%s 的押送队列散了（%s）。" % [guard.display_name(), reason], "info", false)

## 队列卫生：清掉看守已不存在/已死/没在扛人，或随车俘虏已失效的条目（每 10 tick 兜底一次）
static func validate_chains(w) -> void:
	for gid in w.escort_chains.keys():
		var g = w.entities.get(int(gid))
		if g == null or g.dead:
			w.escort_chains.erase(int(gid))
			continue
		if int(g.carrying_pawn) == 0:
			drop_chain(w, g)
			continue
		var kept: Array = []
		for xid in w.escort_chains[gid]:
			var xp = w.entities.get(int(xid))
			if xp != null and not xp.dead and bool(xp.downed) and int(xp.faction) == 1 \
					and not w.captives.has(int(xid)):
				kept.append(int(xid))
		if kept.is_empty():
			w.escort_chains.erase(int(gid))
		else:
			w.escort_chains[gid] = kept

static func prison_room_ok(w, cell_v: Vector2i) -> bool:
	if not w.in_bounds(cell_v) or not w.terrain_passable(cell_v):
		return false
	var seen := {cell_v: true}
	var queue: Array = [cell_v]
	while not queue.is_empty():
		if seen.size() > 64:
			return false
		var cur: Vector2i = queue.pop_front()
		for d in w.ORTHO:
			var n: Vector2i = cur + d
			if not w.in_bounds(n):
				return false  # 摸到地图边缘 = 露天
			if seen.has(n):
				continue
			if not w.terrain_passable(n) or w.block_cell.has(n):
				continue
			var b = w.bld_at(n)
			if b != null and b.state == "ok":
				var def: Dictionary = Defs.BUILDINGS.get(b.def_id, {})
				if bool(def.get("door", false)):
					continue  # 门：牢房边界（看守入口）
				if not bool(def.get("passable", false)):
					continue
			seen[n] = true
			queue.append(n)
	return true

static func clear_prison_bed(w, pawn_id: int) -> void:
	for bid in w.prison_beds:
		var b = w.entities.get(int(bid))
		if b == null:
			continue
		if int(b.bed_user) == int(pawn_id):
			b.bed_user = 0
	for cid in w.captives.keys():
		if int(cid) == int(pawn_id):
			w.captives.erase(cid)

static func convert_prisoner(w, pr, helper = null) -> void:
	if pr == null or pr.dead:
		return
	pr.faction = 0
	pr.downed = false
	pr.hp = maxf(float(pr.hp), 45.0)
	pr.title = "归化者"
	pr.ai_role = ""
	pr.governor = false
	# P1-11：招降后必须清掉「离场」状态，否则新殖民者永远不可点选/不可指挥
	pr.leaving = false
	pr.order_cell = Vector2i(-1, -1)
	pr.priorities = {}
	for work in Defs.WORKS:
		pr.priorities[str(work)] = 2
	pr.schedule = PawnGen.standard_schedule()
	pr.rels = {}
	for cid2 in w.colonists:
		pr.rels[int(cid2)] = 50.0
	pr.mood = 60.0
	w.clear_prison_bed(int(pr.id))
	w.escort_orders.erase(int(pr.id))
	w.colonists.append(int(pr.id))
	# 招降后必须整包同步：客户端只认 fc=0 + 全量字段才能把人加进名单
	w.mark_full_sync(int(pr.id))
	Factions.on_prisoner_recruited(w, str(pr.faction_id))
	w.apply_mood_all("收编新血", 6.0, 0.6)
	w.apply_mood_buff(pr, "重获新生", 10.0, 1.0)
	var who: String = str(helper.display_name()) if helper != null else "看守卫"
	w.push_event("%s 说服了袭击者「%s」归顺殖民地！" % [who, str(pr.pname)], "info")

static func _tick_prison(w) -> void:
	if w.captives.is_empty():
		return
	var best_social: int = 0
	for cid in w.colonists:
		var c = w.entities.get(int(cid))
		if c != null and not c.dead and not c.downed:
			best_social = maxi(best_social, int(c.skill("intellect")))
	var food_ok: bool = w.count_item("meal") + w.count_item("corn_bread") + w.count_item("fish_soup") \
		+ w.count_item("herbal_broth") + w.count_item("smoked_fish") + w.count_item("roasted_potato") > 0
	for pid in w.captives.keys():
		var pr = w.entities.get(int(pid))
		if pr == null or pr.dead or int(pr.faction) != 1:
			w.clear_prison_bed(int(pid))
			continue
		# ① 喂食：炖菜/玉米饼/鱼汤/药膳都行；没有则挨饿掉血
		var fed_item := ""
		if food_ok:
			for it in ["meal", "corn_bread", "fish_soup", "herbal_broth", "smoked_fish", "roasted_potato"]:
				if w.remove_items(str(it), 1):
					fed_item = str(it)
					break
		if fed_item != "":
			var nut: float = float(Defs.ITEMS.get(fed_item, {}).get("nutrition", 40))
			pr.hp = minf(pr.max_hp, float(pr.hp) + maxf(6.0, nut * 0.12))
			pr.hunger = minf(100.0, float(pr.hunger) + 60.0)
		else:
			pr.hunger = maxf(0.0, float(pr.hunger) - 40.0)
			w.push_event("牢里的俘虏饿得发慌……", "warn", false)
		# ② 每日劝降：看守的博学（说服）越高越容易成功
		var chance: float = clampf(0.06 + 0.03 * float(best_social), 0.06, 0.40)
		if w.rng.randf() < chance:
			w.convert_prisoner(pr)
			continue
		# ③ 牢房被拆开/改成露天 → 先给出越狱预警，再按概率真逃
		if not w.prison_room_ok(pr.cell):
			w.push_event("牢房不封闭——俘虏「%s」正在寻找越狱的机会！" % str(pr.pname), "warn")
			if w.rng.randf() < 0.35:
				# v2.8 越狱追捕：附近有被征召的看守时有机会当场按回去
				var guard = nearest_drafted_guard(w, pr.pos, 8.0)
				if guard != null and w.rng.randf() < 0.45:
					w.push_fx({"k": "alarm", "a": Vector2(pr.cell) + Vector2(0.5, 0.5)})
					w.push_event("看守%s及时发现了越狱，把俘虏「%s」按了回去！"
						% [guard.display_name(), str(pr.pname)], "warn")
					continue
				var bed = w.entities.get(int(pr.bed_id)) if int(pr.bed_id) != 0 else null
				if bed != null:
					bed.bed_user = 0
				pr.bed_id = 0
				w.captives.erase(int(pid))
				pr.downed = false
				pr.leaving = true
				pr.order_cell = w.nearest_edge_cell(pr.cell)
				# v2.7：越狱必须在画面与小地图上都看得见（红色警报波 + 危险事件）
				w.push_fx({"k": "alarm", "a": Vector2(pr.cell) + Vector2(0.5, 0.5)})
				w.push_event("牢房不封闭，俘虏「%s」越狱逃走了！" % str(pr.pname), "danger")
				w.mark_dirty(int(pr.id))

## 越狱追捕（v2.8）：找最近的、仍在岗（征召/未倒地/未死）的殖民者看守
static func nearest_drafted_guard(w, pos: Vector2, max_dist: float):
	var best = null
	var bd := max_dist
	for cid in w.colonists:
		var c = w.entities.get(int(cid))
		if c == null or c.dead or c.downed or c.leaving:
			continue
		if not bool(c.drafted):
			continue
		var d: float = c.pos.distance_to(pos)
		if d <= bd:
			bd = d
			best = c
	return best

## 审讯（v2.4）：从俘虏口中撬出情报，转化为研究点；每名俘虏一天只能审一次
static func interrogate(w, pr_id: int) -> bool:
	var pr = w.entities.get(int(pr_id))
	if pr == null or pr.dead or not w.captives.has(int(pr_id)):
		w.push_event("只有牢里的俘虏才能审讯。", "warn", false)
		return false
	if int(w.t) < int(pr.get_meta("interro_until", 0)):
		w.push_event("「%s」刚被审讯过，先让他缓一缓。" % str(pr.pname), "warn", false)
		return false
	pr.set_meta("interro_until", int(w.t) + int(w.DAY_TICKS))
	var best := 0
	for cid in w.colonists:
		var c = w.entities.get(int(cid))
		if c != null and not c.dead and not c.downed:
			best = maxi(best, int(c.skill("intellect")))
	var chance: float = clampf(0.45 + 0.05 * float(best), 0.45, 0.85)
	if w.rng.randf() > chance:
		w.push_event("俘虏「%s」咬紧牙关，什么也不肯说。" % str(pr.pname), "warn", false)
		return true
	var pts: float = w.rng.randf_range(12.0, 24.0)
	w.add_research_points(pts)
	if str(pr.faction_id) != "":
		Factions.add_rel(w, str(pr.faction_id), -1.0, "审讯俘虏")
	w.push_event("审讯有收获：俘虏「%s」供出了部落的见闻（研究点 +%d）。"
		% [str(pr.pname), int(pts)], "info")
	return true

## 赎金释放（v2.4）：向俘虏所属部落索要赎金后放人（比白放更划算，但归化机会没了）
static func ransom(w, pr_id: int) -> bool:
	var pr = w.entities.get(int(pr_id))
	if pr == null or pr.dead or not w.captives.has(int(pr_id)):
		w.push_event("只有牢里的俘虏才能换赎金。", "warn", false)
		return false
	var amount: int = clampi(6 + int(pr.skill("melee")) + int(pr.skill("shooting")), 6, 18)
	var at: Vector2i = w.find_nearby_passable(pr.cell, 2)
	if at == Vector2i(-1, -1):
		at = w.home
	w.add_item("gold", amount, at)
	if str(pr.faction_id) != "":
		Factions.add_rel(w, str(pr.faction_id), 2.0, "释放俘虏")
	var pname_s: String = str(pr.pname)
	w.clear_prison_bed(int(pr.id))
	w.despawn_raider(pr)
	w.push_event("殖民地收下 %d 金赎金，放回了俘虏「%s」。" % [amount, pname_s], "info")
	return true

# ---------------------------------------------------------------- 分支叙事事件（Phase 5）
## 待玩家抉择的事件（遗迹探索等）：UI 弹出选项，玩家选择后由 world_ops 的 choose 指令结算。
## 无玩家操作时由事件自身设置截止时间兜底（例如远征队会自动选择稳妥方案）。
