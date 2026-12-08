extends RefCounted

## 顾问警报（v2.8 从 world.gd 拆出的领域模块）：
## 物资/饥饿/尸骸/床位/灶台等基础提醒 + 各版本新系统引导（烤炉、牢房、装饰、药膳）。
## 每条警报有独立冷却（一天一次），避免反复刷屏。全部函数以显式 w（SimWorld）参数工作。

const Defs := preload("res://scripts/data/defs.gd")

static func tick(w) -> void:
	if w.food_days() < 1.0 and not w.colonists.is_empty():
		advise(w, "food_low", "物资告急：食物储备不足一天！赶紧狩猎、收割或烹饪。", "danger")
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p != null and not p.dead and float(p.hunger) < 10.0:
			advise(w, "starving", "%s 快饿晕了，而营地里几乎没有能吃的东西！" % p.display_name(), "danger")
			break
	if w.unburied_corpse_near_home():
		advise(w, "corpse", "营地里还有未安葬的逝者（全员士气受损）——建一座坟墓让他们入土为安。", "danger")
	if w.colonists.size() > w.count_built("bed"):
		advise(w, "nobed", "还有人没有床——夜里只能蜷在地上打盹，恢复又慢又伤心。", "info")
	if w.day() >= 2 and w.count_built("stove") == 0:
		advise(w, "nostove", "还没有灶台：生食没法炖成炖菜，殖民者只能生吞凑合。", "info")
	# v2.4：新系统的引导提示
	if w.tech_done("s_bake") and w.count_built("bake_oven") == 0:
		advise(w, "nobake", "已经研究出烘烤技艺，却还没建烤炉——玉米饼和鱼汤能大幅改善伙食。", "info")
	if not w.captives.is_empty():
		advise(w, "interro", "牢里关着俘虏：可以审讯换取研究点，也可以收赎金或劝降。", "info")
	if w.day() >= 8 and w.count_decor() == 0:
		advise(w, "decor", "营地还缺少装饰：花坛、图腾柱、石喷泉能提升附近殖民者的心情。", "info")
	# v2.7：药膳学解锁后的引导
	if w.tech_done("m_herbal") and w.count_built("bake_oven") > 0 \
			and w.count_item("herbs") >= 1 and w.count_item("raw_meat") >= 2:
		advise(w, "herbal", "药膳学已解锁：在烤炉的工单里加一条「煨药膳肉汤」，补身又暖心。", "info")
	# v2.8：熏鱼与装饰组合引导
	if w.tech_done("s_smoke") and w.count_built("smoker") > 0 and w.count_item("fish") >= 3:
		advise(w, "smokefish", "熏制台也能熏鱼：鲜鱼 3 + 木材 1 熏成耐放的熏鱼，远征口粮更稳。", "info")
	if w.day() >= 12 and w.count_decor() >= 2:
		if not _has_decor_mix(w):
			advise(w, "decormix", "装饰别只堆一种：花坛/香炉/图腾等 3 种以上混搭，房间氛围会再 +1。", "info")

## 装饰种类数（顾问用；房间氛围的权威判定在 world_rooms.room_quality）
static func _has_decor_mix(w) -> bool:
	var kinds := {}
	for b in w.bld_list:
		if b.state == "ok" and int(Defs.BUILDINGS.get(str(b.def_id), {}).get("decor", 0)) > 0:
			kinds[str(b.def_id)] = true
	return kinds.size() >= 3

static func advise(w, kind: String, txt: String, kind2: String) -> void:
	if w.t - int(w.advisors.get(kind, -w.DAY_TICKS)) < w.DAY_TICKS:
		return
	w.advisors[kind] = w.t
	w.push_event(txt, kind2)
