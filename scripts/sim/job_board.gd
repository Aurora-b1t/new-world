extends RefCounted
## 工作板：任务生成与认领（仅权威端）。

var w = null
var jobs := {}   # id -> job dict
var next_id := 1

const WORK_TYPES := {
	"construct": ["construct", "deconstruct", "mine"],
	"plants": ["chop", "sow", "harvest", "harvest_bush", "harvest_herb"],
	"cook": ["cook", "butcher"],
	"haul": ["haul", "haul_bp"],
	"hunt": ["hunt"],
	"medical": ["rescue", "tend"],
}

func rescan() -> void:
	for id in jobs.keys():
		if int(jobs[id].get("claimed", 0)) == 0:
			jobs.erase(id)
	_scan_blueprints()
	_scan_decon()
	_scan_designations()
	_scan_farm()
	_scan_bushes()
	_scan_cooking()
	_scan_haul()
	_scan_hunt()
	_scan_medical()

func _add(type: String, target: int, cell: Vector2i, extra: Dictionary = {}) -> void:
	var j := {"id": next_id, "type": type, "target": target, "cell": [cell.x, cell.y], "claimed": 0}
	j.merge(extra, true)
	jobs[next_id] = j
	next_id += 1

func _scan_blueprints() -> void:
	for e in w.entities.values():
		if e.etype != "bld" or e.state != "bp":
			continue
		var missing := false
		for item in e.cost():
			var need: int = int(e.cost()[item]) - int(e.delivered.get(item, 0))
			if need > 0:
				missing = true
				# 只有存在原料来源时才发布搬运任务
				if w.find_item_source(item, e.pos, need) != 0:
					_add("haul_bp", e.id, e.cell, {"item": item})
		if not missing:
			_add("construct", e.id, e.cell)

func _scan_decon() -> void:
	for id in w.decon_des:
		if w.entities.has(id):
			_add("deconstruct", id, w.entities[id].cell)

func _scan_designations() -> void:
	for c in w.chop_des:
		if w.block_cell.has(c) and w.entities.has(w.block_cell[c]):
			_add("chop", w.block_cell[c], c)
	for c in w.mine_des:
		if w.block_cell.has(c) and w.entities.has(w.block_cell[c]):
			_add("mine", w.block_cell[c], c)

func _scan_farm() -> void:
	for c in w.farm_zones:
		var z: Dictionary = w.farm_zones[c]
		if z.crop != "" and not z.sown:
			_add("sow", 0, c)
		elif z.sown and float(z.g) >= 1.0:
			_add("harvest", 0, c)

func _scan_bushes() -> void:
	for cell_map in w.item_index.values():
		if cell_map.has("_berry_bush"):
			var e = cell_map["_berry_bush"]
			if e.has_berries and Vector2(e.cell).distance_to(Vector2(w.home)) < 30.0:
				_add("harvest_bush", e.id, e.cell)
		if cell_map.has("_herb_bush"):
			var e2 = cell_map["_herb_bush"]
			if e2.has_berries and Vector2(e2.cell).distance_to(Vector2(w.home)) < 40.0:
				_add("harvest_herb", e2.id, e2.cell)

func _scan_cooking() -> void:
	var target: int = w.colonists.size() * 2 + 4
	var stoves: Array = []
	for e in w.entities.values():
		if e.etype == "bld" and e.state == "ok" and float(Defs.BUILDINGS[e.def_id].get("cook", 0)) > 0:
			stoves.append(e)
	if stoves.is_empty():
		return
	if w.meals_count() < target:
		for s in stoves:
			_add("cook", s.id, s.cell)
	# 屠宰：有可屠宰尸体即可
	if w.find_corpse(Vector2(w.home)) != 0:
		for s in stoves:
			_add("butcher", s.id, s.cell)

func _scan_haul() -> void:
	for cell_map in w.item_index.values():
		for e in cell_map.values():
			if e.item_id.begins_with("_"):
				continue
			if w.stock_zones.has(e.cell):
				continue
			if int(e.count) <= int(e.reserved):
				continue
			if w.find_stock_dest(e.item_id, int(e.count), e.cell) == Vector2i(-1, -1):
				continue
			_add("haul", e.id, e.cell)

func _scan_medical() -> void:
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead:
			continue
		# 倒地且不在床上 → 救援
		if p.downed and p.bed_id == 0:
			_add("rescue", pid, p.cell)
		# 受伤且未在治疗冷却 → 治疗
		elif float(p.hp) < float(p.max_hp) * 0.75 and int(p.tended_until) <= w.t:
			_add("tend", pid, p.cell)

func _scan_hunt() -> void:
	for id in w.hunt_des:
		var a = w.entities.get(id)
		if a != null and a.etype == "animal" and a.hp > 0:
			_add("hunt", id, a.cell)

func acquire(p, work: String) -> Dictionary:
	var types: Array = WORK_TYPES.get(work, [])
	var best: Dictionary = {}
	var bd := 1e18
	for j in jobs.values():
		if int(j.claimed) != 0 or not types.has(j.type):
			continue
		if not w.job_valid(p, j):
			continue
		if j.type == "hunt" and (p.weapon == "" or not bool(p.weapon_stats().ranged)):
			continue
		if j.type == "haul_bp" and int(j.get("reserved_n", 0)) > 0:
			continue
		var pos: Vector2 = _job_pos(j)
		var d: float = pos.distance_to(p.pos)
		if d < bd:
			bd = d
			best = j
	if not best.is_empty():
		best.claimed = p.id
		return best.duplicate()
	return {}

func _job_pos(j: Dictionary) -> Vector2:
	if w.entities.has(j.target):
		return w.entities[j.target].pos
	return Vector2(int(j.cell[0]), int(j.cell[1])) + Vector2(0.5, 0.5)

func release_for(ent_id: int) -> void:
	for id in jobs.keys():
		if int(jobs[id].get("target", -1)) == ent_id:
			jobs.erase(id)
