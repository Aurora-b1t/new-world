extends RefCounted

## 目标链（v2.8 从 world.gd 拆出的领域模块）：
## 初始安身 → 灶台/农田/卧室 → 研究/粮仓/围墙 → 防卫/冶金/畜牧 → 娱乐/锦衣 → 信标归途。
## 全部函数以显式 w（SimWorld）参数工作；world.gd 保留同名薄委托，存档/联机字段不变。

const Defs := preload("res://scripts/data/defs.gd")

static func current(w) -> Dictionary:
	if w.milestone_idx >= w.MILESTONES.size():
		return {}
	return w.MILESTONES[w.milestone_idx]

## 目标进度 [已达成, 需要]，供 HUD 目标卡画进度条
static func progress(w) -> Array:
	var ms: Dictionary = current(w)
	if ms.is_empty():
		return []
	match str(ms.id):
		"beds":
			return [mini(w.count_built("bed"), 2), 2]
		"stove":
			return [mini(w.count_built("stove"), 1), 1]
		"farm":
			return [mini(w.farm_zones.size(), 6), 6]
		"bedroom":
			return [1 if check(w, "bedroom") else 0, 1]
		"research":
			var n: int = (1 if w.count_built("research_table") >= 1 else 0) \
					+ (1 if w.research_done.size() >= 1 else 0)
			return [n, 2]
		"food":
			return [roundi(minf(w.food_days(), 4.0) * 10.0) / 10.0, 4]
		"walls":
			return [mini(w.count_built_any(["wall_wood", "wall_stone"]), 12), 12]
		"defend":
			return [mini(int(w.stats.get("raiders_slain", 0)), 3), 3]
		"iron":
			var n2: int = (1 if w.tech_done("i_iron") else 0) + (1 if w.count_built("forge") >= 1 else 0)
			return [n2, 2]
		"livestock":
			return [1 if check(w, "livestock") else 0, 1]
		"fun":
			return [mini(int(w.stats.get("fun_n", 0)), 8), 8]
		"attire":
			return [mini(int(w.stats.get("clothes_n", 0)), 3), 3]
		"beacon":
			var n3: int = (1 if w.tech_done("x_camp") else 0) + (1 if w.count_built("beacon") >= 1 else 0)
			return [n3, 2]
	return []

static func check(w, id: String) -> bool:
	match id:
		"beds":
			return w.count_built("bed") >= 2
		"stove":
			return w.count_built("stove") >= 1
		"farm":
			return w.farm_zones.size() >= 6
		"bedroom":
			for e in w.entities.values():
				if e.etype == "bld" and e.state == "ok" \
						and bool(Defs.BUILDINGS[e.def_id].get("bed", false)):
					if w.room_at(e.cell).enclosed and w.has_light_near(e.cell, 2):
						return true
			return false
		"research":
			return w.count_built("research_table") >= 1 and w.research_done.size() >= 1
		"food":
			return w.food_days() >= 4.0
		"walls":
			return w.count_built_any(["wall_wood", "wall_stone"]) >= 12
		"defend":
			return int(w.stats.get("raiders_slain", 0)) >= 3
		"iron":
			return w.tech_done("i_iron") and w.count_built("forge") >= 1
		"livestock":
			for e in w.entities.values():
				if e.etype == "animal" and bool(e.domestic):
					return true
			return w.fish_des.size() >= 2
		"fun":
			var has_rec := false
			for bid in w.bld_cell.values():
				var b = w.entities.get(bid)
				if b != null and b.etype == "bld" and b.state == "ok" \
						and str(Defs.BUILDINGS[b.def_id].get("entertain", "")) != "":
					has_rec = true
					break
			return has_rec and int(w.stats.get("fun_n", 0)) >= 8
		"attire":
			return int(w.stats.get("clothes_n", 0)) >= 3
		"beacon":
			return w.tech_done("x_camp") and w.count_built("beacon") >= 1
	return false

## 慢tick：检查当前目标是否达成 → 推进目标链并广播
static func tick(w) -> void:
	var ms: Dictionary = current(w)
	if ms.is_empty() or not check(w, str(ms.id)):
		return
	w.milestone_idx += 1
	w.apply_mood_all("目标达成：" + str(ms.name), 8.0, 1.0)
	if w.milestone_idx < w.MILESTONES.size():
		var nxt: Dictionary = w.MILESTONES[w.milestone_idx]
		w.push_event("目标达成：「%s」——%s。当前目标：%s" % [ms.name, ms.goal, nxt.goal], "info")
	else:
		w.push_event("所有目标都已达成——殖民地在这片大陆上站稳了脚跟！", "info")
