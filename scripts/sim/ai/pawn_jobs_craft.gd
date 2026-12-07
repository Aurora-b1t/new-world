extends RefCounted

## 制作与搬运类任务：烹饪/屠宰加工/工艺/搬运/送料/入库。

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

const AI := preload("res://scripts/sim/pawn_ai.gd")
const Move := preload("res://scripts/sim/ai/pawn_move.gd")

static func _do_cook(w, p) -> void:
	var stove = w.entities.get(p.job.target)
	if stove == null or stove.etype != "bld":
		AI._abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		# 灶台原料不足：找生食搬运过来
		var need_n: int = _stove_raw_count(stove)
		if need_n >= 5:
			p.job.stage = "goto"
			return
		var fid: int = w.find_raw_food(p.pos)
		if fid == 0:
			AI._abort(w, p)
			return
		var src = w.entities.get(fid)
		if p.cell == src.cell and p.path.is_empty():
			if p.carried.is_empty():
				var take: int = mini(int(src.count) - int(src.reserved), 10)
				if take <= 0:
					AI._abort(w, p)
					return
				p.carried = [src.item_id, take]
				w.take_from_item(src, take)
			p.job.stage = "deliver"
		else:
			if p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst):
					return
	elif stage == "deliver":
		if p.cell == stove.cell or w.is_adjacent(p.cell, stove.cell):
			if not p.carried.is_empty():
				stove.inv[p.carried[0]] = int(stove.inv.get(p.carried[0], 0)) + int(p.carried[1])
				p.carried = []
			p.job.stage = "fetch"
		else:
			if p.path.is_empty():
				var dst: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst):
					return
	elif stage == "goto":
		# 原料齐了：到灶台边开火
		if w.is_adjacent(p.cell, stove.cell) or p.cell == stove.cell:
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 5.0
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst2):
					return
	else:
		if _stove_raw_count(stove) < 5:
			p.job.stage = "fetch"
			return
		if AI._progress(w, p):
			w.finish_cook(stove)
			w.finish_work(p, "cook")

static func _stove_raw_count(stove) -> int:
	var n := 0
	for k in stove.inv:
		if Defs.RAW_FOODS.has(str(k)):
			n += int(stove.inv[k])
	return n

static func _do_butcher(w, p) -> void:
	var stove = w.entities.get(p.job.target)
	if stove == null or stove.etype != "bld":
		AI._abort(w, p)
		return
	var corpse_in_stove: String = ""
	for k in stove.inv:
		if Defs.ITEMS[k].get("cat", "") == "corpse":
			corpse_in_stove = k
			break
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		if corpse_in_stove != "":
			p.job.stage = "goto"
			return
		var cid: int = w.find_corpse(p.pos)
		if cid == 0:
			AI._abort(w, p)
			return
		var src = w.entities.get(cid)
		if p.cell == src.cell and p.path.is_empty() and p.carried.is_empty():
			p.carried = [src.item_id, 1]
			w.remove_entity(src)
			p.job.stage = "deliver"
		else:
			if p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst):
					return
	elif stage == "deliver":
		if w.is_adjacent(p.cell, stove.cell) or p.cell == stove.cell:
			if not p.carried.is_empty():
				stove.inv[p.carried[0]] = int(stove.inv.get(p.carried[0], 0)) + int(p.carried[1])
				p.carried = []
			p.job.stage = "goto"
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst2):
					return
	elif stage == "goto":
		if w.is_adjacent(p.cell, stove.cell) or p.cell == stove.cell:
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = 6.0
		else:
			if p.path.is_empty():
				var dst3: Vector2i = w.nearest_adjacent(stove.cell, p.cell)
				if dst3 == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst3):
					return
	else:
		if AI._progress(w, p):
			w.finish_butcher(stove)
			w.finish_work(p, "cook")

static func _do_haul_bp(w, p) -> void:
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld" or b.state != "bp":
		if not p.carried.is_empty() and b != null:
			w.add_item(p.carried[0], int(p.carried[1]), b.cell)
			p.carried = []
		AI._abort(w, p)
		return
	var item: String = p.job.item
	var still_need: int = int(b.cost().get(item, 0)) - int(b.delivered.get(item, 0))
	if still_need <= 0:
		AI._abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		if not p.carried.is_empty():
			if p.carried[0] == item:
				p.job.stage = "deliver"
			else:
				# 放下手头的东西重新拿
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
		else:
			var sid: int = w.find_item_source(item, p.pos, 40)
			if sid == 0:
				AI._abort(w, p)
				return
			var src = w.entities.get(sid)
			if p.cell == src.cell and p.path.is_empty():
				var take: int = mini(mini(int(src.count) - int(src.reserved), still_need), 40)
				if take <= 0:
					AI._abort(w, p)
					return
				p.carried = [item, take]
				w.take_from_item(src, take)
				p.job.stage = "deliver"
			elif p.path.is_empty():
				var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
				if dst == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst):
					return
	else:
		if p.carried.is_empty():
			AI._abort(w, p)
			return
		if p.cell == b.cell or w.is_adjacent(p.cell, b.cell):
			var put: int = mini(int(p.carried[1]), still_need)
			b.delivered[item] = int(b.delivered.get(item, 0)) + put
			p.carried[1] = int(p.carried[1]) - put
			if int(p.carried[1]) <= 0:
				p.carried = []
			AI._abort(w, p)  # 送达即完成（剩余由下一个任务接手）
		else:
			if p.path.is_empty():
				var dst2: Vector2i = b.cell if w.pawn_can_enter(b.cell, p) else w.nearest_adjacent(b.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					w.add_item(p.carried[0], int(p.carried[1]), p.cell)
					p.carried = []
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst2):
					return

static func _do_haul(w, p) -> void:
	var it = w.entities.get(p.job.target)
	var stage: String = p.job.get("stage", "fetch")
	if it == null or it.etype != "item":
		# 整堆取走后目标实体已被移除：只要已取货在途（deliver+dest 已定）就照常送达；
		# 否则视为目标丢失，放下手头货物中止
		if not (not p.carried.is_empty() and stage == "deliver" and p.job.has("dest")):
			if not p.carried.is_empty():
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			AI._abort(w, p)
			return
		it = null
	if stage == "fetch":
		# 目标格被树/蓝图/墙占住时，允许从相邻格拾取，避免在旁边永远站着
		var at_src: bool = p.cell == it.cell or (not w.pawn_can_enter(it.cell, p) and w.is_adjacent(p.cell, it.cell))
		if at_src and p.path.is_empty():
			if not p.carried.is_empty():
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			var take: int = mini(int(it.count), 40)
			if take <= 0:
				AI._abort(w, p)
				return
			it.reserved += take
			p.carried = [it.item_id, take]
			w.take_from_item(it, take)
			p.job.stage = "deliver"
			# P1-06：库内物品重新搬运（过滤器改动/腐坏）时，目的地不能还是原地
			var avoid: Vector2i = it.cell if w.stock_zones.has(it.cell) else Vector2i(-1, -1)
			p.job.dest = w.find_stock_dest(it.item_id, int(take), it.cell, avoid)
			if p.job.dest == Vector2i(-1, -1):
				# 没地方放：放回
				it.reserved -= take
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
				AI._abort(w, p)
				return
			it.reserved -= take
		elif p.path.is_empty():
			var dst: Vector2i = it.cell if w.pawn_can_enter(it.cell, p) else w.nearest_adjacent(it.cell, p.cell)
			if dst == Vector2i(-1, -1):
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst):
				return
	else:
		var dest: Vector2i = Vector2i(int(p.job.dest[0]), int(p.job.dest[1]))
		if p.carried.is_empty():
			AI._abort(w, p)
			return
		if p.cell == dest or w.is_adjacent(p.cell, dest):
			# 入库投放不做相邻同类合并，确保货物落在储物区内
			w.add_item(p.carried[0], int(p.carried[1]), dest, false)
			p.carried = []
			AI._abort(w, p)
		else:
			if p.path.is_empty():
				var dst2: Vector2i = dest if w.pawn_can_enter(dest, p) else w.nearest_adjacent(dest, p.cell)
				if dst2 == Vector2i(-1, -1):
					w.add_item(p.carried[0], int(p.carried[1]), p.cell)
					p.carried = []
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst2):
					return

static func _do_craft(w, p) -> void:
	# 工艺三段式：备料（逐种原料搬到台内）→ 到台边 → 施工产出（复用烹饪模式）
	var b = w.entities.get(p.job.target)
	if b == null or b.etype != "bld" or b.state != "ok":
		AI._abort(w, p)
		return
	var rid: String = str(p.job.get("recipe", ""))
	var r: Dictionary = Defs.RECIPES.get(rid, {})
	if r.is_empty() or str(r["bld"]) != str(b.def_id):
		AI._abort(w, p)
		return
	var stage: String = p.job.get("stage", "fetch")
	if stage == "fetch":
		var need_id := ""
		for k in r["in"]:
			var missing: int = int(r["in"][k]) - int(b.inv.get(k, 0))
			if missing > 0:
				need_id = k
				break
		if need_id == "":
			p.job.stage = "goto"
			return
		if not p.carried.is_empty():
			if str(p.carried[0]) == need_id:
				p.job.stage = "deliver"
				return
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		var sid: int = w.find_item_source(need_id, p.pos, 40)
		if sid == 0:
			AI._abort(w, p)
			return
		var src = w.entities.get(sid)
		if p.cell == src.cell and p.path.is_empty():
			var take: int = mini(mini(int(src.count) - int(src.reserved),
					int(r["in"][need_id]) - int(b.inv.get(need_id, 0))), 40)
			if take <= 0:
				AI._abort(w, p)
				return
			p.carried = [need_id, take]
			w.take_from_item(src, take)
			p.job.stage = "deliver"
		elif p.path.is_empty():
			var dst: Vector2i = src.cell if w.pawn_can_enter(src.cell, p) else w.nearest_adjacent(src.cell, p.cell)
			if dst == Vector2i(-1, -1):
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst):
				return
	elif stage == "deliver":
		if p.cell == b.cell or w.is_adjacent(p.cell, b.cell):
			if not p.carried.is_empty():
				b.inv[str(p.carried[0])] = int(b.inv.get(str(p.carried[0]), 0)) + int(p.carried[1])
				p.carried = []
			p.job.stage = "fetch"
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(b.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst2):
					return
	elif stage == "goto":
		if w.is_adjacent(p.cell, b.cell) or p.cell == b.cell:
			p.job.stage = "work"
			p.job.wt = 0.0
			p.job.need = float(r.work)
		else:
			if p.path.is_empty():
				var dst3: Vector2i = w.nearest_adjacent(b.cell, p.cell)
				if dst3 == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst3):
					return
	else:
		# 开工前再验一次备料（中途被搬走则回去续料）
		for k in r["in"]:
			if int(b.inv.get(k, 0)) < int(r["in"][k]):
				p.job.stage = "fetch"
				return
		if AI._progress(w, p):
			w.finish_craft(b, rid)
			w.finish_work(p, "construct")

static func _do_haul_inv(w, p) -> void:
	var s = w.entities.get(p.job.target)
	if s == null or s.etype != "bld" or s.state != "ok":
		if not p.carried.is_empty():
			w.add_item(p.carried[0], int(p.carried[1]), p.cell)
			p.carried = []
		AI._abort(w, p)
		return
	var item: String = str(p.job.item)
	var stage: String = str(p.job.get("stage", "fetch"))
	# 仅「取货」阶段需要建筑里还有货：已经拿在手里的送货阶段即使库存清零也要送到储物区，
	# 否则搬运工会把最后一组产出当场扔在自己的脚下并中止任务。
	if stage == "fetch" and p.carried.is_empty() and int(s.inv.get(item, 0)) <= 0:
		AI._abort(w, p)
		return
	if stage == "fetch":
		if not p.carried.is_empty():
			if str(p.carried[0]) == item:
				p.job.stage = "deliver"
			else:
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			return
		if w.is_adjacent(p.cell, s.cell) or p.cell == s.cell:
			var take: int = mini(int(s.inv[item]), 40)
			s.inv[item] = int(s.inv[item]) - take
			if int(s.inv[item]) <= 0:
				s.inv.erase(item)
			p.carried = [item, take]
			p.job.stage = "deliver"
			return
		if p.path.is_empty():
			var dst: Vector2i = w.nearest_adjacent(s.cell, p.cell)
			if dst == Vector2i(-1, -1):
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst):
				return
	else:
		var dest: Vector2i = Vector2i(int(p.job.dest[0]), int(p.job.dest[1])) if p.job.has("dest") else Vector2i(-1, -1)
		if dest == Vector2i(-1, -1) or not w.stock_zones.has(dest):
			dest = w.find_stock_dest(item, int(p.carried[1]) if not p.carried.is_empty() else 1, p.cell)
			if dest == Vector2i(-1, -1):
				if not p.carried.is_empty():
					w.add_item(p.carried[0], int(p.carried[1]), p.cell)
					p.carried = []
				AI._abort(w, p)
				return
			p.job.dest = [dest.x, dest.y]
		if p.cell == dest or w.is_adjacent(p.cell, dest):
			if not p.carried.is_empty():
				# 入库投放不做相邻同类合并，确保货物落在储物区内
				w.add_item(p.carried[0], int(p.carried[1]), dest, false)
				p.carried = []
			AI._abort(w, p)
		else:
			if p.path.is_empty():
				var dst2: Vector2i = dest if w.pawn_can_enter(dest, p) else w.nearest_adjacent(dest, p.cell)
				if dst2 == Vector2i(-1, -1):
					if not p.carried.is_empty():
						w.add_item(p.carried[0], int(p.carried[1]), p.cell)
						p.carried = []
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst2):
					return
