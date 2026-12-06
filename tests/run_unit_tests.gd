extends SceneTree
## 轻量单元测试（48×48 小地图夹具，目标 < 20 秒）：
##   godot --headless --path . -s tests/run_unit_tests.gd
## 覆盖 Phase 0 修复点：铁矿链、搬运送货、耗时结算、睡眠质量、房间正交泛洪、
## 存档字段往返、联机增量（脏集合/索引/心情格式）、商人死亡统计、灶台进食扣库存等。

var fails := 0
var passes := 0
var t0 := 0

func _initialize() -> void:
	await process_frame
	t0 = Time.get_ticks_msec()
	print("=== 新世界 轻量单元测试 ===")
	_test_world_defaults()
	_test_iron_mining()
	_test_iron_tech_gate()
	_test_job_progress_time()
	_test_haul_inv_deliver()
	_test_sleep_quality_repeatable()
	_test_bush_regrow_speed()
	_test_room_orthogonal()
	_test_animal_save_roundtrip()
	_test_item_save_roundtrip()
	_test_pawn_save_roundtrip()
	_test_net_dirty_delta()
	_test_net_mood_buffs()
	_test_net_indexes_consistency()
	_test_merchant_death_not_raider()
	_test_stove_eat_consumes()
	_test_rescue_mood_on_bed()
	_test_save_delete_latest()
	var secs: float = float(Time.get_ticks_msec() - t0) / 1000.0
	print("=== 通过 %d 项，失败 %d 项（耗时 %.2fs）===" % [passes, fails, secs])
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
	w.size = Vector2i(48, 48)
	w.generate(seed_v)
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

# ---------------------------------------------------------------- 基础
func _test_world_defaults() -> void:
	var w = load("res://scripts/sim/world.gd").new()
	_check("默认地图 144×144", w.size == Vector2i(144, 144))
	_check("开局清晨 07:00（不再午夜开局）", w.t == 700 and w.clock_text().begins_with("07:"))
	_check("开局为旱季", w.season == "dry")

# ---------------------------------------------------------------- P0-01 铁矿
func _test_iron_mining() -> void:
	var w = _mk_world(7001)
	w.research_done.append("i_iron")
	# 找一块铁矿脉（没有就人造一块）
	var iron = null
	for e in w.all_of_etype("item"):
		if e.item_id == "_boulder_iron":
			iron = e
			break
	if iron == null:
		var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(5, 5), 3)
		w.spawn_item("_boulder_iron", 1, c)
		w.block_cell[c] = w.item_index[c]["_boulder_iron"].id
		iron = w.item_index[c]["_boulder_iron"]
	w.exec_op({"op": "mine", "cells": [[iron.cell.x, iron.cell.y]], "on": true})
	_check("铁矿：可标记开采", w.mine_des.has(iron.cell))
	for pid in w.colonists:
		w.entities[pid].priorities["construct"] = 1
	var iron_before: int = w.count_item("iron")
	_run_ticks(w, 2400)
	_check("铁矿：开采产出铁（技能/耗时正常）", w.count_item("iron") > iron_before)

func _test_iron_tech_gate() -> void:
	var w = _mk_world(7002)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 4), 3)
	w.spawn_item("_boulder_iron", 1, c)
	w.block_cell[c] = w.item_index[c]["_boulder_iron"].id
	var bid: int = w.item_index[c]["_boulder_iron"].id
	w.exec_op({"op": "mine", "cells": [[c.x, c.y]], "on": true})
	_check("铁矿：未研究铁器时禁止标记", not w.mine_des.has(c))
	# 即使强行写入标记，认领后的任务也会被放弃（不会永远卡住）
	w.mine_des[c] = true
	w.board.rescan()
	var j = w.board.jobs.values().filter(func(jj): return str(jj.type) == "mine")
	_check("铁矿：未研究时不发布采矿任务", j.is_empty())
	w.mine_des.erase(c)
	_check("铁矿：矿脉仍在（未被误删）", w.entities.has(bid))

# ---------------------------------------------------------------- P1-03 工作耗时
func _test_job_progress_time() -> void:
	var w = _mk_world(7003)
	# 农田播种：进入 work 阶段后必须先累积工时，不能瞬间完成
	var c: Vector2i = w.home + Vector2i(2, 2)
	c = w.find_nearby_passable(c, 2)
	w.farm_zones[c] = {"crop": "corn", "g": 0.0, "sown": false}
	var p = w.entities[w.colonists[0]]
	p.cell = c
	p.pos = Vector2(c) + Vector2(0.5, 0.5)
	p.job = {"type": "sow", "target": 0, "cell": [c.x, c.y], "stage": "work", "need": 1.6, "wt": 0.0}
	var AI = load("res://scripts/sim/pawn_ai.gd")
	AI._do_sow(w, p)
	_check("播种：首 tick 不会瞬完成", not w.farm_zones[c].sown)
	for i in 30:
		if p.job.is_empty():
			break
		AI._do_sow(w, p)
	_check("播种：累积工时后完成", w.farm_zones[c].sown)

# ---------------------------------------------------------------- P0-10 搬运送货
func _test_haul_inv_deliver() -> void:
	var w = _mk_world(7004)
	var stove_pos: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 3), 3)
	var stove = w.spawn_building("campfire", stove_pos, true)
	stove.inv["meal"] = 1
	var dest: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 0), 2)
	w.stock_zones.clear()
	w.stock_zones[dest] = true
	var p = w.entities[w.colonists[0]]
	p.cell = dest
	p.pos = Vector2(dest) + Vector2(0.5, 0.5)
	p.path.clear()
	p.carried = ["meal", 1]
	p.job = {"type": "haul_inv", "target": stove.id, "item": "meal", "stage": "deliver",
		"cell": [stove.cell.x, stove.cell.y], "dest": [dest.x, dest.y]}
	var AI = load("res://scripts/sim/pawn_ai.gd")
	# 库存已清零：送货阶段不应把货扔在脚下
	stove.inv["meal"] = 0
	for i in 120:
		if p.job.is_empty():
			break
		AI._do_haul_inv(w, p)
	var at_dest: bool = w.item_index.has(dest) and w.item_index[dest].has("meal")
	_check("搬运：库存清零仍把货送到储物区", at_dest)
	_check("搬运：任务正常结束", p.job.is_empty())

# ---------------------------------------------------------------- P1-02 睡眠质量
func _test_sleep_quality_repeatable() -> void:
	var w = _mk_world(7005)
	var p = w.entities[w.colonists[0]]
	p.set_meta("sleep_quality_done", true)
	p.set_meta("sleep_quality_until", 0)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	AI._needs(w, p)
	_check("睡眠质量：冷却到期后会重置判定标记", not bool(p.get_meta("sleep_quality_done", true)))

# ---------------------------------------------------------------- P1-04 再生速度
func _test_bush_regrow_speed() -> void:
	var w = _mk_world(7006)
	var big := 1 << 30
	w.director["raid_at"] = big
	w.director["event_at"] = big
	w.director["last_raid"] = 0
	var cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 1), 2)
	var bush = w.spawn_item("_berry_bush", 1, cell)
	bush.has_berries = false
	bush.regrow = 0.0
	w.item_index[cell]["_berry_bush"] = bush
	# 1.2 游戏日 = 2880 tick；_slow_tick 每 10 tick 一次（阈值比较用 >，多跑一点）
	_run_ticks(w, 2900)
	_check("灌木：1.2 天内重新结果（原先慢 10 倍）", bush.has_berries)

# ---------------------------------------------------------------- P1-10 房间正交泛洪
func _test_room_orthogonal() -> void:
	var w = _mk_world(7007)
	var base: Vector2i = w.find_nearby_passable(w.home + Vector2i(-6, -6), 4)
	# 清理 5×5 区域的阻挡植被
	for dy in range(0, 5):
		for dx in range(0, 5):
			var c := base + Vector2i(dx, dy)
			if w.block_cell.has(c):
				var tr = w.entities.get(w.block_cell[c])
				if tr != null:
					w.remove_entity(tr)
	# 只围四边、不建四角：4 向泛洪判定应封闭
	for dx in range(0, 5):
		for dy in range(0, 5):
			var edge: bool = dx == 0 or dx == 4 or dy == 0 or dy == 4
			var corner: bool = (dx == 0 or dx == 4) and (dy == 0 or dy == 4)
			if edge and not corner:
				w.spawn_building("wall_wood", base + Vector2i(dx, dy), true)
	var inner: Vector2i = base + Vector2i(2, 2)
	var room: Dictionary = w.room_at(inner)
	_check("房间：无角柱也判为封闭（4 向泛洪）", bool(room.enclosed))

# ---------------------------------------------------------------- P2 存档字段
func _test_animal_save_roundtrip() -> void:
	var w = _mk_world(7008)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 2)
	var a = w.spawn_animal("turkey", c)
	a.domestic = true
	a.temper = "docile"
	a.tame_prog = 1.5
	a.age = 100.0
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var a2 = w2.entities.get(a.id)
	_check("存档：动物存在", a2 != null)
	_check("存档：驯化进度保留", a2 != null and is_equal_approx(float(a2.tame_prog), 1.5))
	_check("存档：家畜性情恢复温顺", a2 != null and a2.temper == "docile")
	_check("存档：年龄保留", a2 != null and is_equal_approx(float(a2.age), 100.0))

func _test_item_save_roundtrip() -> void:
	var w = _mk_world(7009)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 4), 2)
	var corpse = w.spawn_item("corpse_human", 1, c)
	corpse.set_meta("who", "测试者")
	corpse.rot = 333.0
	var bc: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 2), 2)
	var bush = w.spawn_item("_berry_bush", 1, bc)
	bush.has_berries = false
	bush.regrow = 777.0
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var c2 = w2.entities.get(corpse.id)
	_check("存档：尸体腐烂进度保留", c2 != null and is_equal_approx(float(c2.rot), 333.0))
	_check("存档：逝者姓名保留", c2 != null and str(c2.get_meta("who", "")) == "测试者")
	var b2 = w2.entities.get(bush.id)
	_check("存档：灌木再生进度保留", b2 != null and is_equal_approx(float(b2.regrow), 777.0))

func _test_pawn_save_roundtrip() -> void:
	var w = _mk_world(7010)
	var p = w.entities[w.colonists[0]]
	p.leave_at = 99999
	p.set_meta("wk_plants", 7)
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var p2 = w2.entities.get(p.id)
	_check("存档：技能成长计数保留", p2 != null and int(p2.get_meta("wk_plants", 0)) == 7)
	_check("存档：商人离开时刻保留", p2 != null and int(p2.leave_at) == 99999)

# ---------------------------------------------------------------- P0-09 增量
func _test_net_dirty_delta() -> void:
	var w = _mk_world(7011)
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	var d0: Dictionary = w.delta_dict(-1)
	client.apply_delta(d0)
	_check("增量：首包为全量纠偏", d0.ents.size() == w.entities.size())
	w.net_ack()
	_check("增量：广播后清空队列", w.dirty_ids.is_empty() and w.removed_ids.is_empty())
	# 只改一堆物资 → 只应打包该物资（外加动态实体）
	var pile = null
	for e in w.all_of_etype("item"):
		if e.item_id == "wood":
			pile = e
			break
	if pile != null:
		w.add_item("wood", 5, pile.cell)
		var d1: Dictionary = w.delta_dict(-1)
		var has_pile: bool = d1.ents.any(func(ed): return int(ed.i) == int(pile.id))
		_check("增量：脏物品会被打包", has_pile)
		w.net_ack()
		client.apply_delta(d1)
		_check("增量：客户端物资数量同步", int(client.entities[pile.id].count) == int(pile.count))
	# 删除同步
	if pile != null:
		var pid := int(pile.id)
		w.remove_entity(pile)
		var d2: Dictionary = w.delta_dict(-1)
		_check("增量：删除列表包含被删实体", d2.del.has(pid))
		client.apply_delta(d2)
		_check("增量：客户端删除实体并清索引", not client.entities.has(pid)
			and not client.item_index.get(pile.cell, {}).has("wood"))
		w.net_ack()

func _test_net_mood_buffs() -> void:
	var w = _mk_world(7012)
	var p = w.entities[w.colonists[0]]
	w.apply_mood_buff(p, "测试增益", 7.5, 1.0)
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	var d: Dictionary = w.delta_dict(-1)
	client.apply_delta(d)
	var cp = client.entities[p.id]
	_check("增量：mood_buffs 还原为字典（信息卡不再崩溃）",
		not cp.mood_buffs.is_empty() and typeof(cp.mood_buffs[0]) == TYPE_DICTIONARY
		and str(cp.mood_buffs[0].txt) == "测试增益")
	# 直接构造压缩数组也要能还原
	client.entities[p.id].mood_buffs = []
	var fake: Dictionary = p.net_dict()
	fake["mb"] = [["压缩测试", 3, 999999]]
	client._apply_net_fields(client.entities[p.id], fake)
	_check("增量：压缩数组格式可反序列化",
		not cp.mood_buffs.is_empty() and str(cp.mood_buffs[0].txt) == "压缩测试"
		and is_equal_approx(float(cp.mood_buffs[0].val), 3.0))

func _test_net_indexes_consistency() -> void:
	var w = _mk_world(7013)
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	# 击杀一名袭击者 → 客户端 colonists 不增、实体消失
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(6, 0), 3)
	var raider = gen.gen_raider(w.rng, w, c, 0)
	w.entities[raider.id] = raider
	w.dynamic_ids[raider.id] = true
	w.on_pawn_death(raider, null)
	var d: Dictionary = w.delta_dict(-1)
	client.apply_delta(d)
	w.net_ack()
	_check("增量：袭击者死亡后客户端实体移除", not client.entities.has(raider.id))
	# 殖民者死亡 → 客户端 colonists 同步移除
	var p = w.entities[w.colonists[0]]
	var pid := int(p.id)
	w.on_pawn_death(p, null)
	var d2: Dictionary = w.delta_dict(-1)
	client.apply_delta(d2)
	w.net_ack()
	_check("增量：殖民者死亡后客户端名单移除", not client.colonists.has(pid))

# ---------------------------------------------------------------- P1-09 商人死亡
func _test_merchant_death_not_raider() -> void:
	var w = _mk_world(7014)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(5, 5), 3)
	var trader = gen.gen_trader(w.rng, w, c)
	w.entities[trader.id] = trader
	var before: int = int(w.stats.get("raiders_slain", 0))
	w.on_pawn_death(trader, null)
	_check("死亡统计：商人遇难不计入击毙袭击者",
		int(w.stats.get("raiders_slain", 0)) == before)

# ---------------------------------------------------------------- P1-08 灶台进食
func _test_stove_eat_consumes() -> void:
	var w = _mk_world(7015)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 2), 3)
	var stove = w.spawn_building("campfire", c, true)
	stove.inv["meal"] = 3
	var p = w.entities[w.colonists[0]]
	p.cell = w.nearest_adjacent(c, w.home)
	p.pos = Vector2(p.cell) + Vector2(0.5, 0.5)
	p.carried = ["wood", 2]
	p.job = {"type": "eat", "target": -int(stove.id), "item": "meal", "stage": "goto"}
	var AI = load("res://scripts/sim/pawn_ai.gd")
	AI._eat_fetch(w, p)
	_check("灶台进食：库存扣减一份（不再白嫖）", int(stove.inv.get("meal", 0)) == 2)

# ---------------------------------------------------------------- P1-07 救援
func _test_rescue_mood_on_bed() -> void:
	var w = _mk_world(7016)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 1), 3)
	var bed = w.spawn_building("bed", c, true)
	if bed == null:
		_check("救援：缺少床建筑定义（跳过）", false)
		return
	var patient = w.entities[w.colonists[1]]
	var medic = w.entities[w.colonists[0]]
	patient.downed = true
	patient.hp = 20.0
	medic.cell = w.nearest_adjacent(bed.cell, w.home)
	medic.pos = Vector2(medic.cell) + Vector2(0.5, 0.5)
	medic.carrying_pawn = int(patient.id)
	medic.job = {"type": "rescue", "target": int(patient.id), "stage": "drop",
		"bed": int(bed.id), "cell": [patient.cell.x, patient.cell.y]}
	var buffs_before: int = patient.mood_buffs.size()
	var rel_before: float = patient.rel_of(int(medic.id))
	var AI = load("res://scripts/sim/pawn_ai.gd")
	AI._do_rescue(w, medic)
	_check("救援：抬回床上也结算心情", patient.mood_buffs.size() > buffs_before)
	_check("救援：抬回床上也涨好感", patient.rel_of(int(medic.id)) > rel_before)

# ---------------------------------------------------------------- P0-06 存档路径
func _test_save_delete_latest() -> void:
	var s = root.get_node("/root/Session")
	var picked: Array = s.gen_candidates(4)
	var W = load("res://scripts/sim/world.gd")
	s.world = W.new()
	s.world.size = Vector2i(48, 48)
	s.world.generate(7077)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	s.world.spawn_colonist(gen.gen_data(rng, true), s.world.home)
	var slot := "slot6"
	_check("存档：写入成功", s.save_game(slot, true))
	_check("存档：文件存在", s.has_save(slot))
	_check("存档：元数据可读", not s.read_meta(slot).is_empty())
	_check("存档：「继续」能找到最新槽位", s.latest_slot() != "")
	_check("存档：删除成功（路径不再多重 saves/）", s.delete_save(slot))
	_check("存档：删除后文件消失", not s.has_save(slot))
	s.reset_to_menu()
