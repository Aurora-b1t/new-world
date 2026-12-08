extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 房间、地板与照明查询（从 world.gd 拆出的领域模块）。
## 所有函数以显式 w（SimWorld）参数工作，便于单独测试与维护。

## 房间判定：从 c 出发做正交 4 向有限泛洪，统计格数与是否被墙/门封闭。
## max_cells 之内视为一个「房间」；超出或触到地图边缘视为露天。
static func room_at(w, c: Vector2i, max_cells: int = 64) -> Dictionary:
	if not w.in_bounds(c) or not w.terrain_passable(c):
		return {"enclosed": false, "cells": 0}
	var seen := {}
	var queue: Array = [c]
	seen[c] = true
	var enclosed := true
	while not queue.is_empty():
		if seen.size() > max_cells:
			enclosed = false
			break
		var cur: Vector2i = queue.pop_front()
		for d in w.ORTHO:
			var n: Vector2i = cur + d
			if not w.in_bounds(n):
				enclosed = false  # 摸到地图边缘：算露天
				continue
			if seen.has(n):
				continue
			# 墙/门/巨石/树挡住泛洪（门算封闭但可通行）
			if not w.terrain_passable(n) or w.block_cell.has(n):
				continue
			var b = w.bld_at(n)
			if b != null and b.state == "ok" \
					and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
				continue
			seen[n] = true
			queue.append(n)
	return {"enclosed": enclosed, "cells": seen.size()}

## 房间内地板覆盖率（0..1），用于铺装卧室评定
static func floor_ratio(w, c: Vector2i, max_cells := 24) -> float:
	var seen := {}
	var queue: Array = [c]
	seen[c] = true
	var total := 0
	var floored := 0
	while not queue.is_empty() and seen.size() <= max_cells:
		var cur: Vector2i = queue.pop_front()
		total += 1
		if w.has_floor_at(cur):
			floored += 1
		for d in w.ORTHO:
			var n: Vector2i = cur + d
			if not w.in_bounds(n) or seen.has(n):
				continue
			if not w.terrain_passable(n) or w.block_cell.has(n):
				continue
			var b = w.bld_at(n)
			if b != null and b.state == "ok" \
					and not bool(Defs.BUILDINGS[b.def_id].get("passable", false)):
				continue
			seen[n] = true
			queue.append(n)
	if total <= 0:
		return 0.0
	return float(floored) / float(total)

## 房间氛围（v2.6）：封闭房间内的装饰 + 地板覆盖 + 夜间照明，返回 0..3。
## 2 件装饰 +1、5 件装饰再 +1、3 种混搭再 +1、地板覆盖 ≥50% +1、夜间有灯且已有氛围再 +1（上限 3）。
## v2.8：不可通行的装饰（图腾/旗帜/喷泉）落在房间边界上也计入氛围，按格子去重。
static func room_quality(w, c: Vector2i) -> int:
	var room: Dictionary = room_at(w, c)
	if not bool(room.get("enclosed", false)):
		return 0
	var total: int = int(room.get("cells", 0))
	if total <= 0:
		return 0
	var seen := {}
	var queue: Array = [c]
	seen[c] = true
	var deco := {"n": 0, "types": {}, "seen": {}}
	var floors := 0
	while not queue.is_empty() and seen.size() <= 64:
		var cur: Vector2i = queue.pop_front()
		_add_decor(w, cur, deco)
		if w.has_floor_at(cur):
			floors += 1
		for d in w.ORTHO:
			var n: Vector2i = cur + d
			if not w.in_bounds(n) or seen.has(n):
				continue
			if not w.terrain_passable(n) or w.block_cell.has(n):
				continue
			var b2 = w.bld_at(n)
			if b2 != null and b2.state == "ok" \
					and not bool(Defs.BUILDINGS[b2.def_id].get("passable", false)):
				# 边界上的装饰仍然属于这间屋子的氛围（但不作为可通行格继续泛洪）
				_add_decor(w, n, deco)
				continue
			seen[n] = true
			queue.append(n)
	var decor: int = int(deco["n"])
	var decor_types: Dictionary = deco["types"]
	var q := 0
	if decor >= 2:
		q += 1
	if decor >= 5:
		q += 1
	# v2.8 装饰组合：3 种以上不同装饰（花坛/香炉/图腾…）再 +1，鼓励混搭而不是堆同一种
	if decor_types.size() >= 3:
		q += 1
	if total > 0 and float(floors) / float(total) >= 0.5:
		q += 1
	if q > 0 and w.is_night() and w.has_light_near(c, 4):
		q += 1
	return mini(q, 3)

## 统计某格的装饰（按格去重；地板不计）
static func _add_decor(w, cell: Vector2i, deco: Dictionary) -> void:
	var seen: Dictionary = deco["seen"]
	if seen.has(cell):
		return
	seen[cell] = true
	var b = w.bld_at(cell)
	if b == null or b.state != "ok":
		return
	var def: Dictionary = Defs.BUILDINGS.get(b.def_id, {})
	if bool(def.get("floor", false)):
		return
	var dv: int = int(def.get("decor", 0))
	if dv <= 0:
		return
	deco["n"] = int(deco["n"]) + dv
	(deco["types"] as Dictionary)[str(b.def_id)] = true

## 阴凉储藏室：整间封闭房间的任意一面墙是石制 → 食物腐败速度减半
## （P2：原先只检查紧邻 4 格，3×3 以上的石屋中心永远不算地窖）
static func is_cellar(w, c: Vector2i) -> bool:
	var room: Dictionary = w.room_at(c, 48)
	if not bool(room.get("enclosed", false)):
		return false
	var seen := {}
	var queue: Array = [c]
	seen[c] = true
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in w.ORTHO:
			var n: Vector2i = cur + d
			var b = w.bld_at(n)
			if b != null and b.state == "ok" and str(b.def_id).contains("stone"):
				return true
			if not w.in_bounds(n) or seen.has(n):
				continue
			if not w.terrain_passable(n) or w.block_cell.has(n):
				continue
			var bb = w.bld_at(n)
			if bb != null and bb.state == "ok" \
					and not bool(Defs.BUILDINGS[bb.def_id].get("passable", false)):
				continue
			seen[n] = true
			queue.append(n)
	return false

## 某格附近是否有已铺装的地板（卧室铺装判定；地板独立成层后直接查地板表）
static func has_floor_near(w, c: Vector2i, r: int) -> bool:
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var f = w.floor_at(Vector2i(x, y))
			if f != null and f.state == "ok":
				return true
	return false

## 某格附近是否有光源（卧室照明判定；light 等级越高有效半径越大）
static func has_light_near(w, c: Vector2i, r: int) -> bool:
	for e in w.bld_list:
		if e.state == "ok" and int(Defs.BUILDINGS[e.def_id].get("light", 0)) > 0:
			var rr := r + (int(Defs.BUILDINGS[e.def_id].get("light", 1)) - 1)
			if absi(e.cell.x - c.x) <= rr and absi(e.cell.y - c.y) <= rr:
				return true
	return false
