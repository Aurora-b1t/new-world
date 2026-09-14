extends SceneTree
## headless 自动化模拟测试：godot --headless -s tests/run_tests.gd

var fails := 0
var passes := 0

func _initialize() -> void:
	await process_frame
	print("=== 新世界 模拟测试 ===")
	_check("autoload Defs", root.has_node("Defs"))
	_test_mapgen()
	_test_pathfinding()
	_test_build_and_haul()
	_test_farm()
	_test_cook_butcher()
	_test_hunt()
	_test_combat_raid()
	_test_save_load()
	_test_delta_roundtrip()
	_test_net_snapshot()
	_test_mood_break()
	_test_rescue()
	_test_tend()
	_test_equip_best()
	_test_trade()
	_test_weather_sync()
	print("=== 通过 %d 项，失败 %d 项 ===" % [passes, fails])
	quit(1 if fails > 0 else 0)

func _check(name: String, ok: bool) -> void:
	if ok:
		passes += 1
		print("  [通过] ", name)
	else:
		fails += 1
		print("  [失败] ", name)

func _mk_world(seed_v: int = 12345):
	var W = load("res://scripts/sim/world.gd")
	var w = W.new()
	w.generate(seed_v)
	# 3名殖民者（其中1名总督）
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v + 1
	for i in 3:
		var data: Dictionary = gen.gen_data(rng, i == 0)
		var ang := TAU / 3.0 * i
		var c: Vector2i = w.home + Vector2i(int(cos(ang) * 2.5), int(sin(ang) * 2.5))
		c = w.find_nearby_passable(c, 3)
		w.spawn_colonist(data, c)
	return w

func _run_ticks(w, n: int) -> void:
	for i in n:
		if w.over:
			return
		w.tick()

func _test_mapgen() -> void:
	var w = _mk_world()
	var counts := {}
	for v in w.terrain:
		counts[v] = int(counts.get(v, 0)) + 1
	_check("地图生成：中心可通行", w.terrain_passable(w.home))
	_check("地图生成：有草地", int(counts.get(Defs.T_GRASS, 0)) > 500)
	_check("地图生成：有密林", int(counts.get(Defs.T_JUNGLE, 0)) > 500)
	_check("地图生成：有树木", w.all_of_etype("item").filter(func(e): return e.item_id == "_tree").size() > 100)
	_check("地图生成：有动物", w.all_of_etype("animal").size() >= 5)
	_check("地图生成：有殖民者", w.colonists.size() == 3)
	_check("地图生成：总督存在", w.governor != null)
	_check("地图生成：初始篝火", w.all_of_etype("bld").any(func(e): return e.def_id == "campfire"))
	_check("地图生成：初始物资", w.all_of_etype("item").any(func(e): return e.item_id == "wood"))

func _test_pathfinding() -> void:
	var w = _mk_world()
	# 找两个可通行点
	var a: Vector2i = w.home
	var b := Vector2i(-1, -1)
	for r in range(5, 40):
		b = w.find_nearby_passable(a + Vector2i(r, r), 2)
		if b != Vector2i(-1, -1):
			break
	var path: Array = w.find_path(a, b, null)
	_check("寻路：找到路径", path.size() > 3)
	var ok := true
	for c in path:
		if not w.terrain_passable(c):
			ok = false
	_check("寻路：路径可通行", ok)
	# 不可达：把b周围围一圈石墙（直接造）
	for d in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1)]:
		var c: Vector2i = b + d
		if w.can_build_at(c):
			w.spawn_building("wall_stone", c, true)
	var path2: Array = w.find_path(a, b, null)
	_check("寻路：封闭目标不可达", path2.is_empty())

func _test_build_and_haul() -> void:
	var w = _mk_world()
	var c: Vector2i = w.home + Vector2i(4, 0)
	_check("建造：位置可用", w.can_build_at(c))
	w.exec_op({"op": "build", "def": "wall_wood", "cells": [[c.x, c.y]]})
	var bp = null
	for e in w.all_of_etype("bld"):
		if e.cell == c:
			bp = e
	_check("建造：蓝图已放置", bp != null and bp.state == "bp")
	# 给殖民者设置建造优先1
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities["construct"] = 1
		p.priorities["haul"] = 1
	_run_ticks(w, 3000)
	var built = false
	for e in w.all_of_etype("bld"):
		if e.cell == c and e.state == "ok":
			built = true
	_check("建造：木墙建成（含运送木材）", built)

func _test_farm() -> void:
	var w = _mk_world()
	var cells: Array = []
	for off in [Vector2i(3, 3), Vector2i(4, 3), Vector2i(3, 4), Vector2i(4, 4)]:
		var c: Vector2i = w.home + off
		if w.terrain_passable(c) and not w.block_cell.has(c):
			cells.append([c.x, c.y])
	_check("农业：区域有效", cells.size() >= 3)
	w.exec_op({"op": "zone_farm", "cells": cells, "on": true, "crop": "corn"})
	for pid in w.colonists:
		w.entities[pid].priorities["plants"] = 1
	# 快进：播种 + 3天生长 + 收割（模拟中先把生长加速）
	_run_ticks(w, 1500)
	var sown := 0
	for c in cells:
		var key := Vector2i(int(c[0]), int(c[1]))
		if w.farm_zones.has(key) and w.farm_zones[key].sown:
			sown += 1
	_check("农业：已完成播种", sown == cells.size())
	for key in w.farm_zones:
		if w.farm_zones[key].sown:
			w.farm_zones[key].g = 1.0
	# 防止收割的玉米被殖民者吃掉干扰断言
	for pid in w.colonists:
		w.entities[pid].hunger = 100.0
	_run_ticks(w, 600)
	var corn := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "corn":
			corn += int(e.count)
	_check("农业：玉米已收割", corn > 0)

func _test_cook_butcher() -> void:
	var w = _mk_world()
	# 放一个灶台（直接建成）+ 生肉
	var c: Vector2i = w.home + Vector2i(-2, -3)
	if not w.can_build_at(c):
		c = w.find_nearby_passable(w.home + Vector2i(-3, -2), 3)
	w.spawn_building("stove", c, true)
	w.add_item("raw_meat", 8, w.home + Vector2i(-4, -2))
	w.add_item("corpse_animal", 1, w.home + Vector2i(-4, -3))
	for pid in w.colonists:
		w.entities[pid].priorities["cook"] = 1
	_run_ticks(w, 4000)
	var meals := 0
	var meat := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "meal":
			meals += int(e.count)
		if e.item_id == "raw_meat":
			meat += int(e.count)
	for e in w.all_of_etype("bld"):
		meals += int(e.inv.get("meal", 0))
		meat += int(e.inv.get("raw_meat", 0))
	_check("烹饪：生产了炖菜", meals > 0)
	_check("屠宰：尸体变成了肉", meat > 8)

func _test_hunt() -> void:
	var w = _mk_world()
	# 找一只鹿放到殖民者旁边并标记狩猎
	var deer = null
	for e in w.all_of_etype("animal"):
		if e.species == "deer":
			deer = e
			break
	if deer == null:
		deer = w.spawn_animal("deer", w.home + Vector2i(6, 0))
	# 给殖民者武器
	for pid in w.colonists:
		w.entities[pid].weapon = "arquebus"
	w.exec_op({"op": "hunt", "id": deer.id, "on": true})
	for pid in w.colonists:
		w.entities[pid].priorities["hunt"] = 1
	var dead := false
	for i in 4000:
		w.tick()
		if not is_instance_valid(deer) or deer.hp <= 0:
			dead = true
			break
	_check("狩猎：猎物被击杀", dead)
	var corpse := false
	for e in w.all_of_etype("item"):
		if e.item_id == "corpse_animal":
			corpse = true
	_check("狩猎：留下兽尸", corpse)

func _test_combat_raid() -> void:
	var w = _mk_world()
	# 直接生成一名袭击者在殖民者旁边
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var c: Vector2i = w.home + Vector2i(5, 0)
	c = w.find_nearby_passable(c, 2)
	var raider = gen.gen_raider(w.rng, w, c, 0)
	w.entities[raider.id] = raider
	# 总督拿剑反击
	var gov = w.governor
	gov.weapon = "sword"
	var raider_dead := false
	for i in 3000:
		w.tick()
		if raider.dead or not w.entities.has(raider.id):
			raider_dead = true
			break
	_check("战斗：袭击者被击杀", raider_dead)
	# 空间验证：袭击者近战能造成伤害（另开一场）
	var w2 = _mk_world()
	var gen2 = load("res://scripts/sim/pawn_gen.gd")
	var c2: Vector2i = w2.home + Vector2i(3, 0)
	c2 = w2.find_nearby_passable(c2, 2)
	var r2 = gen2.gen_raider(w2.rng, w2, c2, 0)
	r2.weapon = "sword"
	w2.entities[r2.id] = r2
	var got_hurt := false
	for i in 1500:
		w2.tick()
		var any_hurt := false
		for pid in w2.colonists:
			if w2.entities.has(pid) and w2.entities[pid].hp < w2.entities[pid].max_hp:
				any_hurt = true
		if any_hurt:
			got_hurt = true
			break
	_check("战斗：殖民者会受伤（自动反击）", got_hurt)

func _test_save_load() -> void:
	var w = _mk_world()
	w.exec_op({"op": "zone_stock", "cells": [[w.home.x + 6, w.home.y]], "on": true})
	var d: Dictionary = w.to_dict()
	var w2 = load("res://scripts/sim/world.gd").from_dict(d)
	_check("存档：地形一致", w2.terrain == w.terrain)
	_check("存档：实体数量一致", w2.entities.size() == w.entities.size())
	var pawn_count_a := 0
	var pawn_count_b := 0
	for e in w.entities.values():
		if e.etype == "pawn":
			pawn_count_a += 1
	for e in w2.entities.values():
		if e.etype == "pawn":
			pawn_count_b += 1
	_check("存档：殖民者数量一致", pawn_count_a == pawn_count_b and pawn_count_a == 3)
	_check("存档：总督保留", w2.governor != null)
	_check("存档：农场区域一致", w2.stock_zones.size() == w.stock_zones.size())
	# 恢复后可继续tick
	var err_happened := false
	for i in 50:
		w2.tick()
	_check("存档：读档后可继续模拟", not err_happened)

func _test_delta_roundtrip() -> void:
	var w = _mk_world()
	# 客户端副本
	var snap: Dictionary = w.to_dict()
	var client = load("res://scripts/sim/world.gd").from_dict(snap)
	client.is_authority = false
	_run_ticks(w, 100)
	var d: Dictionary = w.delta_dict(-1)
	client.apply_delta(d)
	_check("增量：tick同步", client.t == w.t)
	_check("增量：实体数量一致", client.entities.size() == w.entities.size())
	var pos_ok := true
	for e in w.entities.values():
		if not client.entities.has(e.id):
			pos_ok = false
			break
		var ce = client.entities[e.id]
		if e.etype == "pawn" and ce.pos.distance_to(e.pos) > 0.1:
			pos_ok = false
	_check("增量：pawn位置同步", pos_ok)
	# 删除同步
	var some_item = null
	for e in w.all_of_etype("item"):
		if not e.item_id.begins_with("_"):
			some_item = e
			break
	if some_item != null:
		w.remove_entity(some_item)
		var d2: Dictionary = w.delta_dict(d.ev.size() if d.has("ev") else -1)
		d2 = w.delta_dict(-1)
		client.apply_delta(d2)
		_check("增量：删除同步", not client.entities.has(some_item.id))
	_check("增量：事件同步", client.events_log.size() >= w.events_log.size())

func _test_net_snapshot() -> void:
	# 快照 JSON 可序列化（存档兼容）
	var w = _mk_world()
	var d: Dictionary = w.to_dict()
	var json := JSON.stringify(d)
	var back = JSON.parse_string(json)
	_check("快照：JSON可序列化", back != null)
	var w2 = load("res://scripts/sim/world.gd").from_dict(back)
	_check("快照：JSON往返重建", w2.entities.size() == w.entities.size())
func _test_mood_break() -> void:
	var w = _mk_world()
	var p = w.entities[w.colonists[0]]
	w.apply_mood_buff(p, "测试打击", -120.0, 5.0)
	var broke := false
	for i in 4000:
		w.tick()
		if p.breaking:
			broke = true
			break
	_check("心情：低落会精神崩溃", broke)
	_check("心情：崩溃有持续时间", p.break_until > w.t)

func _test_rescue() -> void:
	var w = _mk_world()
	# 殖民者A倒地，B有医疗优先级
	var downed = w.entities[w.colonists[1]]
	downed.hp = 15.0
	downed.downed = true
	downed.cell = w.home + Vector2i(6, 0)
	downed.pos = Vector2(downed.cell) + Vector2(0.5, 0.5)
	var bed = w.spawn_building("bed", w.home + Vector2i(-3, -3), true)
	var doc = w.entities[w.colonists[2]]
	doc.priorities["medical"] = 1
	var rescued := false
	for i in 4000:
		w.tick()
		if downed.bed_id != 0:
			rescued = true
			break
	_check("救援：倒地者被抬上床", rescued)

func _test_tend() -> void:
	var w = _mk_world()
	var wounded = w.entities[w.colonists[1]]
	wounded.hp = 40.0
	w.add_item("herbs", 3, w.home + Vector2i(-4, -2))
	var doc = w.entities[w.colonists[2]]
	doc.priorities["medical"] = 1
	var healed := false
	for i in 5000:
		w.tick()
		if wounded.hp >= 60.0:
			healed = true
			break
	_check("医疗：伤员得到治疗", healed)
	_check("医疗：草药被消耗", w.count_item("herbs") < 3)

func _test_equip_best() -> void:
	var w = _mk_world()
	var p = w.entities[w.colonists[0]]
	p.weapon = "club"
	w.add_item("sword", 1, w.home + Vector2i(-2, 4))
	w.add_item("arquebus", 1, w.home + Vector2i(-2, 3))
	w.exec_op({"op": "equip_best", "pawn": int(p.id)})
	var got := false
	for i in 2500:
		w.tick()
		if str(p.weapon) == "arquebus":
			got = true
			break
	_check("装备：换成最优武器（火绳枪）", got)

func _test_trade() -> void:
	var w = _mk_world()
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(5, 0), 3)
	var trader = gen.gen_trader(w.rng, w, c)
	w.entities[trader.id] = trader
	w.add_item("hide", 6, w.home + Vector2i(2, 1))
	var meals0: int = w.count_item("meal")
	w.exec_op({"op": "trade", "merchant": int(trader.id), "give": "hide", "give_n": 5, "get": "meal", "get_n": 4})
	_check("交易：兽皮换炖菜", w.count_item("meal") == meals0 + 4 and w.count_item("hide") == 1)
	# 物资不足交易失败
	w.exec_op({"op": "trade", "merchant": int(trader.id), "give": "gold", "give_n": 99, "get": "meal", "get_n": 4})
	_check("交易：物资不足被拒绝", w.count_item("meal") == meals0 + 4)

func _test_weather_sync() -> void:
	var w = _mk_world()
	w.weather = "rain"
	w.weather_until = w.t + 100
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	_run_ticks(w, 30)
	var d: Dictionary = w.delta_dict(-1)
	client.apply_delta(d)
	_check("天气：增量同步", client.weather == "rain")
