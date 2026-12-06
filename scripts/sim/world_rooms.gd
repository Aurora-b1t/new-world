extends RefCounted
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

## 阴凉储藏室：封闭房间且至少一面石墙 → 食物腐败速度减半（地窖/储藏室的雏形）
static func is_cellar(w, c: Vector2i) -> bool:
	var room: Dictionary = w.room_at(c, 48)
	if not bool(room.get("enclosed", false)):
		return false
	for d in w.ORTHO:
		var b = w.bld_at(c + d)
		if b != null and b.state == "ok" and str(b.def_id).contains("stone"):
			return true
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
