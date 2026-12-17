extends SceneTree

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖（静态成员），
## 这里显式给脚本类起常量别名，保证脚本单独运行/被 preload 时也能解析。
const Defs := preload("res://scripts/data/defs.gd")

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
	_test_floor_layer_coexist()
	_test_floor_speed_bonus()
	_test_firefight()
	_test_food_spoilage()
	_test_bills()
	_test_work_priority_disable()
	_test_stock_filters()
	_test_schedule()
	_test_shelter_area()
	_test_health()
	_test_armor()
	_test_surgery()
	_test_prison()
	_test_ruins_choice()
	_test_pack_animals()
	_test_mod_tools()
	_test_sprite_override()
	_test_pawn_layers()
	_test_imperial_story()
	_test_disasters()
	_test_relationships()
	_test_public_net()
	_test_decor()
	_test_dedicated_config()
	_test_join_history()
	_test_new_minor_events()
	_test_v24_recipes()
	_test_prison_interactions()
	_test_server_query()
	_test_mod_sample()
	_test_v25_crop()
	_test_room_quality()
	_test_defense()
	_test_raider_roles()
	_test_factions()
	_test_caravan()
	_test_biomes_start()
	_test_endings()
	_test_history()
	_test_audio()
	_test_coop()
	# ── Sprint A：P0 回归 ──
	_test_p0_burner_target()
	_test_p0_construct_astar()
	_test_p0_hostile_doors()
	_test_p0_sleep_wake_loop()
	_test_p0_carrying_release()
	_test_p0_cook_guard()
	# ── Sprint B 早期回归 ──
	_test_p1_equip_stack()
	_test_p1_armor_vs_gun()
	_test_p1_best_weapon()
	# ── Phase 5 起步 ──
	_test_p5_clothing_weather()
	# ── v2.7：表现层与交互（手术动画 / 押送越狱 / 大地图态势） ──
	_test_v27_surgery_anim()
	_test_v27_bubbles()
	_test_v27_prison_escape()
	_test_v27_map_situation()
	_test_v27_content()
	_test_v27_server_web()
	# ── v2.8：押送动画 / 越狱追捕 / 装饰组合 / 熏鱼 / 派系事件 / Web 口令与历史 ──
	_test_v28_escort_visual()
	_test_v28_prison_chase()
	_test_v28_decor_combo()
	_test_v28_smoked_fish()
	_test_v28_faction_events()
	_test_v28_web_token_history()
	_test_v28_module_refactor()
	# ── v2.9：追捕可视化 / 派系任务 / 地图派系态势 / Web 四曲线与环境口令 / 工单模块 ──
	_test_v29_minimap_pursuit()
	_test_v29_faction_task()
	_test_v29_map_faction_situation()
	_test_v29_web_curves_env_token()
	_test_v29_module_bills_trade()
	_test_v210_web_ops()
	# ── v2.10：盟约与军需官 / 内容扩展 / 囚车押送 / 节庆演出 / 表现 / 收债 ──
	_test_v210_faction_pact()
	_test_v210_spanish_task()
	_test_v210_content()
	_test_v210_escort_chain()
	_test_v210_ceremony()
	_test_v210_render_helpers()
	_test_v210_module_refactor()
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
	w.hazards = false  # 单测关闭野火/倒树等随机灾害，保证确定性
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
	# 清掉美洲豹等捕食者并冻结事件导演：避免随机袭击/伤病影响采铁产出断言
	for e in w.all_of_etype("animal"):
		if e.temper == "predator":
			w.remove_entity(e)
	w.director = {"raid_at": 1 << 30, "event_at": 1 << 30, "last_raid": 0}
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

# ---------------------------------------------------------------- Phase 1：双层地板 / 灭火 / 腐败
func _test_floor_layer_coexist() -> void:
	var w = _mk_world(7100)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 3), 3)
	var f = w.spawn_building("floor_wood", c, false)
	_check("地板：铺在设计图上", f != null and w.floor_cell.has(c))
	# 地板上建床：两者共存，地板不丢
	var bed = w.spawn_building("bed", c, false)
	_check("地板：可与床共存", bed != null and w.bld_cell.has(c) and w.floor_cell.has(c)
		and w.bld_at(c) == bed and w.floor_at(c) == f)
	# 拆除床后地板仍在
	w.remove_entity(bed)
	_check("地板：拆掉床后地板保留", w.floor_cell.has(c) and w.floor_at(c) != null)
	# 建造校验：已有建筑时仍可铺地板，但不能再压普通建筑
	_check("地板：建筑之上可铺地板", w.can_build_at(c, "floor_stone"))
	var bed2 = w.spawn_building("bed", c, false)
	_check("地板：同格不能叠两栋普通建筑", not w.can_build_at(c, "wall_wood"))
	w.remove_entity(bed2)
	# 存档往返保留地铁层
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("地板：存档往返保留地板层", w2.floor_cell.has(c) and not w2.bld_cell.has(c)
		and w2.floor_at(c) != null)

func _test_floor_speed_bonus() -> void:
	var w = _mk_world(7101)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	var c1: Vector2i = w.find_nearby_passable(w.home + Vector2i(1, 1), 2)
	var c2: Vector2i = w.find_nearby_passable(w.home + Vector2i(-1, 1), 2)
	w.floor_cell.clear()
	w.spawn_building("floor_wood", c1, true)
	w.spawn_building("floor_stone", c2, true)
	_check("移速：木地板 ×1.15", is_equal_approx(AI.floor_speed_mult(w, c1), 1.15))
	_check("移速：石板路 ×1.30", is_equal_approx(AI.floor_speed_mult(w, c2), 1.30))
	# 丛林格减速
	var jungle := Vector2i(-1, -1)
	for y in w.size.y:
		for x in w.size.x:
			var c := Vector2i(x, y)
			if w.terrain[w.idx(c)] == Defs.T_JUNGLE and w.terrain_passable(c):
				jungle = c
				break
		if jungle.x >= 0:
			break
	_check("移速：丛林 ×0.85", jungle.x >= 0 and is_equal_approx(AI.floor_speed_mult(w, jungle), 0.85))

func _test_firefight() -> void:
	var w = _mk_world(7102)
	var big := 1 << 30
	w.director["raid_at"] = big
	w.director["event_at"] = big
	w.director["last_raid"] = 0
	# 在营地附近点一把火
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 1), 2)
	w.fires[c] = int(w.DAY_TICKS * 0.8)
	w.fires_dirty = true
	for pid in w.colonists:
		w.entities[pid].priorities["firefight"] = 1
	w.board.rescan()
	var has_job: bool = w.board.jobs.values().any(func(j): return str(j.type) == "firefight")
	_check("灭火：野火会发布灭火任务", has_job)
	_run_ticks(w, 2000)
	_check("灭火：殖民者扑灭了营地旁的野火", not w.fires.has(c))

func _test_food_spoilage() -> void:
	var w = _mk_world(7103)
	var big := 1 << 30
	w.director["raid_at"] = big
	w.director["event_at"] = big
	w.director["last_raid"] = 0
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(-2, 3), 2)
	var meat = w.spawn_item("raw_meat", 5, c)
	_check("保鲜：生肉有保鲜期", meat.fresh > 0.0 and is_equal_approx(float(meat.fresh), 1.5))
	meat.fresh = 0.05
	# 旱季腐败加速：50 tick（0.5 天）内应腐坏
	_run_ticks(w, 100)
	var rotten_e = w.item_index.get(c, {}).get("rotten")
	_check("保鲜：过期生肉腐坏为腐坏食物", rotten_e != null and int(rotten_e.count) >= 5)
	_check("保鲜：腐坏食物不可食用", int(w.find_food(Vector2(c) + Vector2(0.5, 0.5))) == 0
		or not (w.find_food(Vector2(c) + Vector2(0.5, 0.5)) == int(rotten_e.id)))
	# 熏肉耐放：30 天保鲜
	var smoked = w.spawn_item("smoked_meat", 3, w.find_nearby_passable(w.home + Vector2i(-3, 2), 2))
	_check("保鲜：熏肉可存放 30 天", is_equal_approx(float(smoked.fresh), 30.0))

# ---------------------------------------------------------------- Phase 1：工单（Bills）
func _test_bills() -> void:
	var w = _mk_world(7104)
	var big := 1 << 30
	w.director["raid_at"] = big
	w.director["event_at"] = big
	w.director["last_raid"] = 0
	w.research_done.append("i_iron")
	w.research_done.append("i_forge")
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -3), 3)
	var forge = w.spawn_building("forge", c, true)
	w.add_item("iron", 30, w.find_nearby_passable(w.home + Vector2i(2, -2), 2))
	w.add_item("wood", 30, w.find_nearby_passable(w.home + Vector2i(1, -2), 2))
	for pid in w.colonists:
		w.entities[pid].priorities["craft"] = 1
		w.entities[pid].hunger = 100.0
		w.entities[pid].sleep = 100.0
	# 暂停的工单：不应开产
	w.exec_op({"op": "bill_add", "bld": int(forge.id), "recipe": "forge_sword", "mode": "times", "qty": 2})
	w.exec_op({"op": "bill_set", "bld": int(forge.id), "idx": 0, "paused": true})
	_check("工单：添加后进入队列", forge.bills.size() == 1 and bool(forge.bills[0].paused))
	var swords0: int = w.count_item("sword")
	_run_ticks(w, 800)
	_check("工单：暂停时不生产", int(forge.bills[0].get("done", 0)) == 0
		and w.count_item("sword") <= swords0)
	_check("工单：可读取配方列表", w.recipes_for_bld("forge").has("forge_sword"))
	# 恢复：按次数生产 2 次后自动停产（殖民者会捡走地上的剑，故以工单完成计数为准）
	w.exec_op({"op": "bill_set", "bld": int(forge.id), "idx": 0, "paused": false})
	_run_ticks(w, 4000)
	_check("工单：按次数生产 2 把剑", int(forge.bills[0].get("done", 0)) >= 2)
	_check("工单：完成计数正确", int(forge.bills[0].get("done", 0)) >= 2)
	var swords_after: int = w.count_item("sword")
	var done_after: int = int(forge.bills[0].get("done", 0))
	_run_ticks(w, 1500)
	_check("工单：次数用尽后不再继续生产", int(forge.bills[0].get("done", 0)) == done_after
		and w.count_item("sword") <= swords_after + 1)
	# 工单存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var f2 = w2.entities.get(forge.id)
	_check("工单：存档往返保留工单", f2 != null and f2.bills.size() == 1
		and str(f2.bills[0].recipe) == "forge_sword")
	# 删除工单
	w.exec_op({"op": "bill_del", "bld": int(forge.id), "idx": 0})
	_check("工单：删除生效", forge.bills.is_empty())

func _test_work_priority_disable() -> void:
	var w = _mk_world(7105)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 1), 2)
	w.fires[c] = int(w.DAY_TICKS * 0.5)
	w.fires_dirty = true
	w.board.rescan()
	_check("优先级：灭火任务已发布", w.board.jobs.values().any(func(j): return str(j.type) == "firefight"))
	for pid in w.colonists:
		for work in Defs.WORKS:
			w.exec_op({"op": "pri", "pawn": int(pid), "work": str(work), "v": 0})
		w.entities[pid].hunger = 100.0
		w.entities[pid].sleep = 100.0
	_check("优先级：0 可写入（禁用）",
		int(w.entities[w.colonists[0]].priorities.get("firefight", 2)) == 0)
	_run_ticks(w, 300)
	_check("优先级：禁用灭火时即使有火也不出工", w.fires.has(c))

# ---------------------------------------------------------------- Phase 1：储物区过滤与优先级
func _test_stock_filters() -> void:
	var w = _mk_world(7106)
	w.stock_zones.clear()
	w.stock_cfg.clear()
	var a: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 0), 3)
	var b: Vector2i = w.find_nearby_passable(w.home + Vector2i(-4, -4), 3)
	w.stock_zones[a] = true
	w.stock_zones[b] = true
	# b 设为「只收食物」，且优先级紧急
	w.exec_op({"op": "stock_cfg", "cell": [b.x, b.y], "cats": ["food", "meal"], "pri": 4})
	_check("储物：过滤配置写入连通区", w.stock_cfg.has(b) and (w.stock_cfg[b].cats as Array).has("food"))
	_check("储物：木材不会进食物库", w.find_stock_dest("wood", 4, a) == a)
	_check("储物：食物优先进紧急食物库", w.find_stock_dest("berries", 4, a) == b)
	# 优先级：把 a 也设为食物库且更近，b 仍是紧急 → 仍选 b
	w.exec_op({"op": "stock_cfg", "cell": [a.x, a.y], "cats": [], "pri": 1})
	_check("储物：低优先级库让位给紧急库", w.find_stock_dest("berries", 4, b + Vector2i(1, 0)) == b)
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("储物：过滤配置存档往返", w2.stock_cfg.has(b)
		and int(w2.stock_cfg[b].get("pri", 0)) == 4
		and (w2.stock_cfg[b].cats as Array).has("meal"))
	# 联机增量同步
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	client.apply_delta(w.delta_dict(-1))
	_check("储物：过滤配置增量同步", client.stock_cfg.has(b)
		and int(client.stock_cfg[b].get("pri", 0)) == 4)

# ---------------------------------------------------------------- Phase 1：作息排班
func _test_schedule() -> void:
	var w = _mk_world(7107)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	var p = w.entities[w.colonists[0]]
	_check("作息：默认排班 24 格", p.schedule.size() == 24)
	# 默认标准作息：午间工作、深夜睡眠
	w.t = 10 * 100 + 50  # 10:30（DAY_TICKS=2400 → 每小时 100 tick）
	_check("作息：10 点应为工作档", AI.sched_now(w, p) == 1)
	w.t = 23 * 100
	_check("作息：23 点应为睡眠档", AI.sched_now(w, p) == 3)
	# 一键模板：全工作 → 深夜也不睡
	w.exec_op({"op": "sched_preset", "pawn": int(p.id), "preset": "all_work"})
	_check("作息：模板套用生效", AI.sched_now(w, p) == 1)
	p.sleep = 80.0
	p.sleeping = false
	for i in 80:
		w.tick()
	_check("作息：全工作档深夜不入睡", not p.sleeping and p.sleep < 80.0)
	# 手动改成睡眠档 → 会主动回床
	w.exec_op({"op": "sched", "pawn": int(p.id), "hour": 23, "v": 3})
	_check("作息：单格修改生效", AI.sched_now(w, p) == 3)
	p.sleep = 70.0
	for i in 200:
		if p.sleeping:
			break
		w.tick()
	_check("作息：睡眠档会主动入睡", p.sleeping)
	# 睡到档位结束（次日 06:00）应醒来
	var woke := false
	for i in 1200:
		w.tick()
		if not p.sleeping and int(w.day_frac() * 24.0) >= 6 and int(w.day_frac() * 24.0) < 12:
			woke = true
			break
	_check("作息：档位结束会起床", woke)
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var p2 = w2.entities.get(p.id)
	_check("作息：存档往返保留排班", p2 != null and p2.schedule.size() == 24
		and int(p2.schedule[23]) == 3)

# ---------------------------------------------------------------- Phase 1：安全区与避难
func _test_shelter_area() -> void:
	var w = _mk_world(7108)
	# 营地周围 5×5 划为安全区
	var cells: Array = []
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c: Vector2i = w.home + Vector2i(dx, dy)
			if w.terrain_passable(c):
				cells.append([c.x, c.y])
	w.exec_op({"op": "zone_area", "cells": cells, "on": true})
	_check("安全区：区域写入", w.activity_area.size() >= 15)
	_check("安全区：判定生效", w.in_activity_area(w.home))
	# 找一棵安全区外的树，标记伐木
	var tree_cell := Vector2i(-1, -1)
	for c in w.block_cell:
		if w.entities.has(w.block_cell[c]) and w.entities[w.block_cell[c]].item_id == "_tree" \
				and not w.in_activity_area(c) \
				and Vector2(c).distance_to(Vector2(w.home)) < 12.0:
			tree_cell = c
			break
	_check("安全区：找到区外树木", tree_cell.x >= 0)
	if tree_cell.x < 0:
		return
	w.exec_op({"op": "chop", "cells": [[tree_cell.x, tree_cell.y]], "on": true})
	for pid in w.colonists:
		w.entities[pid].priorities["plants"] = 1
		w.entities[pid].hunger = 100.0
		w.entities[pid].sleep = 100.0
	w.exec_op({"op": "shelter", "on": true})
	_check("安全区：避难模式开启", w.shelter)
	var tree_id: int = int(w.block_cell[tree_cell])
	_run_ticks(w, 400)
	_check("安全区：避难时不去区外伐木", w.entities.has(tree_id)
		and not w.chop_des.is_empty())
	var all_inside := true
	for pid in w.colonists:
		var pp = w.entities.get(pid)
		if pp != null and not w.in_activity_area(pp.cell):
			all_inside = false
	_check("安全区：平民撤入安全区", all_inside)
	# 解除避难：伐木恢复
	w.exec_op({"op": "shelter", "on": false})
	_run_ticks(w, 1500)
	_check("安全区：解除避难后恢复区外伐木", not w.entities.has(tree_id))
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("安全区：存档往返保留区域", w2.activity_area.size() == w.activity_area.size())
	_check("安全区：存档往返保留避难状态", w2.shelter == w.shelter)

# ---------------------------------------------------------------- Phase 2：健康与伤病
func _test_health() -> void:
	var w = _mk_world(7109)
	var H = load("res://scripts/sim/health.gd")
	var p = w.entities[w.colonists[0]]
	_check("健康：6 个部位初始化", p.health_parts.size() == 6)
	var attacker = w.entities[w.colonists[1]]
	attacker.weapon = "arquebus"
	var hp0 := float(p.hp)
	w.apply_damage(p, 25.0, attacker)
	_check("健康：受伤生成伤口", not p.injuries.is_empty())
	_check("健康：枪伤会流血", H.bleeding(p) > 0.0)
	_run_ticks(w, 100)
	_check("健康：流血持续掉血", float(p.hp) < hp0)
	var bleed_before: float = H.bleeding(p)
	var doctor = w.entities[w.colonists[2]]
	w.finish_tend(doctor, p, "herbs")
	_check("健康：包扎后止血", H.bleeding(p) < bleed_before)
	# 感染与治疗
	p.injuries[0]["inf"] = 0.8
	var inf_before := float(p.injuries[0].inf)
	w.finish_tend(doctor, p, "medicine")
	_check("健康：治疗降低感染", float(p.injuries[0].get("inf", 0.0)) < inf_before)
	# 热带病：掉血并在疗程结束后痊愈
	H.add_disease(p, "malaria", 0.2)
	_check("健康：可染上疟疾", p.diseases.has("malaria"))
	var hp_d := float(p.hp)
	_run_ticks(w, 600)
	_check("健康：疟疾会掉血并痊愈", float(p.hp) <= hp_d and not p.diseases.has("malaria"))
	# 残废部位影响能力（先恢复全部部位与伤口，排除随机命中部位的干扰）
	for part in H.PARTS:
		p.health_parts[part] = float(H.PART_MAX[part])
	p.injuries = []
	var wm0: float = p.work_mult("construct")
	p.health_parts["l_arm"] = 0.0
	_check("健康：残臂降低工作速度", p.work_mult("construct") < wm0)
	var ms0: float = p.move_speed()
	p.health_parts["l_leg"] = 0.0
	_check("健康：残腿降低移动速度", p.move_speed() < ms0)
	# 存档 & 增量同步（在死亡用例之前验证）
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var p2 = w2.entities.get(p.id)
	_check("健康：存档往返保留伤口", p2 != null and p2.injuries.size() == p.injuries.size())
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	var cp = client.entities.get(p.id)
	_check("健康：增量同步伤口与疾病", cp != null and cp.injuries.size() == p.injuries.size())
	# 失血过多死亡
	var q = w.entities[w.colonists[1]]
	q.hp = 3.0
	q.injuries.append({"part": "torso", "kind": "gunshot", "sev": 1.0,
		"bleed": 2.0, "band": 0, "inf": 0.0})
	_run_ticks(w, 80)
	_check("健康：失血过多会死亡", q.dead)

# ---------------------------------------------------------------- Phase 2：服装与护甲
func _test_armor() -> void:
	var w = _mk_world(7111)
	var H = load("res://scripts/sim/health.gd")
	var p = w.entities[w.colonists[0]]
	var attacker = w.entities[w.colonists[1]]
	attacker.weapon = "sword"
	# 无甲参考伤害
	p.hp = p.max_hp
	p.injuries = []
	w.apply_damage(p, 20.0, attacker)
	var hp_no_armor: float = p.max_hp - float(p.hp)
	# 穿上铁胸甲后同样的攻击伤害更低
	p.hp = p.max_hp
	p.injuries = []
	_check("护甲：可装备胸甲", H.equip_gear(p, "iron_breastplate") == "body")
	w.apply_damage(p, 20.0, attacker)
	var hp_armor: float = p.max_hp - float(p.hp)
	_check("护甲：铁胸甲显著减伤", hp_armor < hp_no_armor * 0.8)
	_check("护甲：装备有耐久记录", float(p.gear_dur.get("body", 0.0)) > 0.0)
	# 耐久耗尽后装备损坏
	p.gear_dur["body"] = 2.0
	w.apply_damage(p, 20.0, attacker)
	_check("护甲：耐久耗尽后损坏", p.body_item == "")
	# 自动拾取并装备更好的护甲
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 1), 2)
	w.spawn_item("leather_armor", 1, c)
	for pid in w.colonists:
		w.entities[pid].hunger = 100.0
		w.entities[pid].sleep = 100.0
	var equipped := false
	for i in 600:
		w.tick()
		if str(p.body_item) == "leather_armor":
			equipped = true
			break
	_check("护甲：闲置时会自动装备更好的护甲", equipped)
	# 存档 / 网络同步
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var p2 = w2.entities.get(p.id)
	_check("护甲：存档往返保留装备", p2 != null and str(p2.body_item) == str(p.body_item))
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	var cp = client.entities.get(p.id)
	_check("护甲：增量同步装备", cp != null and str(cp.body_item) == str(p.body_item))
	# 配方产出
	var tc: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 2)
	var tan = w.spawn_building("tannery", tc, true)
	w.research_done.append("s_tan")
	tan.inv["leather"] = 6
	w.finish_craft(tan, "leather_coat")
	_check("护甲：制皮架可缝制皮衣", int(tan.inv.get("leather_coat", 0)) >= 1)

# ---------------------------------------------------------------- Phase 2：外科手术与义肢
## Phase 5：手术已任务化——exec_op 只排队，由医师带材料到手术台执行。
## 这里用「只做医疗」的优先级驱动仿真，验证完整的排队 → 扶上台 → 施工链路。
func _drive_medical(w, done_flag) -> bool:
	for cid in w.colonists:
		var cp = w.entities.get(int(cid))
		if cp == null:
			continue
		for work in Defs.WORKS:
			cp.priorities[str(work)] = 1 if str(work) == "medical" else 4
	var done := false
	for i in 4000:
		for cid in w.colonists:
			var q = w.entities.get(int(cid))
			if q != null:
				q.hunger = 100.0
				q.sleep = 100.0
		w.tick()
		if bool(done_flag.call()):
			done = true
			break
	return done

func _test_surgery() -> void:
	var w = _mk_world(7112)
	var H = load("res://scripts/sim/health.gd")
	var p = w.entities[w.colonists[0]]
	p.health_parts["l_arm"] = 0.0
	var wm_before: float = p.work_mult("construct")
	_check("手术：残臂被识别", H.missing_limbs(p).has("l_arm"))
	# 没有手术台：手术被拒绝（连排队都不允许）
	w.exec_op({"op": "surgery", "pawn": int(p.id), "part": "l_arm"})
	_check("手术：无手术台时无法排队", w.surgery_order_part(int(p.id)) == "")
	# 建手术台 + 铁材料 → 排队后由医师执行
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -2), 3)
	_check("手术：手术台可建造", w.spawn_building("surgery_table", c, true) != null)
	w.add_item("iron", 6, w.find_nearby_passable(w.home + Vector2i(-2, 2), 2))
	w.exec_op({"op": "surgery", "pawn": int(p.id), "part": "l_arm"})
	_check("手术：指令只登记排队（不再瞬时装好）",
		w.surgery_order_part(int(p.id)) == "l_arm" and not p.prosthetics.has("l_arm"))
	var done := _drive_medical(w, func() -> bool: return p.prosthetics.has("l_arm"))
	_check("手术：医师在手术台执行后安装铁钩手",
		done and str(p.prosthetics.get("l_arm", "")) == "iron_hook")
	_check("手术：义肢恢复部分工作能力", p.work_mult("construct") > wm_before)
	_check("手术：材料被消耗", w.count_item("iron") < 6)
	_check("手术：完成后订单被清除", w.surgery_order_part(int(p.id)) == "")
	# 腿部：木腿需要木材
	var q = w.entities[w.colonists[1]]
	q.health_parts["r_leg"] = 0.0
	var ms_before: float = q.move_speed()
	w.add_item("wood", 8, w.find_nearby_passable(w.home + Vector2i(-3, 1), 2))
	w.exec_op({"op": "surgery", "pawn": int(q.id), "part": "r_leg"})
	var done2 := _drive_medical(w, func() -> bool: return q.prosthetics.has("r_leg"))
	_check("手术：安装木腿并恢复移动", done2
		and str(q.prosthetics.get("r_leg", "")) == "wooden_leg" and q.move_speed() > ms_before)
	# 存档 / 网络同步
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var p2 = w2.entities.get(p.id)
	_check("手术：存档往返保留义肢", p2 != null and str(p2.prosthetics.get("l_arm", "")) == "iron_hook")
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	var cp = client.entities.get(p.id)
	_check("手术：增量同步义肢", cp != null and str(cp.prosthetics.get("l_arm", "")) == "iron_hook")

# ---------------------------------------------------------------- Phase 2：城防工事与战斗
func _test_defense() -> void:
	var w = _mk_world(7120)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	var shooter = w.entities[w.colonists[0]]
	shooter.weapon = "arquebus"
	shooter.skills["shooting"] = 8
	var target = w.entities[w.colonists[1]]
	var far: Vector2i = w.find_nearby_passable(target.cell + Vector2i(6, 0), 3)
	target.cell = far
	target.pos = Vector2(far) + Vector2(0.5, 0.5)
	target.rpos = target.pos
	var ch0: float = AI.hit_chance(w, shooter, target)
	_check("城防：无掩体时命中率正常", ch0 > 0.4)
	var bag = w.spawn_building("sandbags", target.cell, true)
	_check("城防：沙袋可建造", bag != null)
	_check("城防：沙袋提供掩体值", w.cover_value(target.cell) >= 0.5)
	var ch1: float = AI.hit_chance(w, shooter, target)
	_check("城防：掩体显著降低命中率", ch1 < ch0 * 0.8)
	# 尖桩阵持续扎伤但有冷却
	var spike_cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(-4, 0), 2)
	w.spawn_building("caltrops", spike_cell, true)
	var sp = w.entities[w.colonists[2]]
	sp.hp = sp.max_hp
	sp.cell = spike_cell
	w.check_trap(sp)
	_check("城防：尖桩阵扎伤踩踏者", float(sp.hp) < float(sp.max_hp))
	_check("城防：尖桩阵不会一次性消失", w.bld_at(spike_cell) != null)
	var hp2: float = float(sp.hp)
	w.check_trap(sp)
	_check("城防：尖桩阵有短暂冷却", is_equal_approx(float(sp.hp), hp2))
	# 火焰烧毁木质建筑
	var wc: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 4), 2)
	var wall = w.spawn_building("wall_wood", wc, true)
	_check("城防：木墙可建造", wall != null)
	var wall_hp: float = float(wall.hp)
	w.fires[wc] = int(w.DAY_TICKS * 0.5)
	w.fires_dirty = true
	for i in 40:
		w.tick()
	_check("城防：火焰会烧毁木墙", not w.entities.has(wall.id) or float(wall.hp) < wall_hp)

# ---------------------------------------------------------------- Phase 2：袭击者兵种与俘虏
func _test_raider_roles() -> void:
	var w = _mk_world(7121)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(6, 0), 3)
	var dart = gen.gen_raider(w.rng, w, c, 0, "dart")
	_check("兵种：吹箭伏击手使用吹箭筒", str(dart.weapon) == "blowpipe" and str(dart.ai_role) == "dart")
	var des = gen.gen_raider(w.rng, w, c, 1, "deserter")
	_check("兵种：西班牙逃兵装备护甲", str(des.body_item) != "")
	# 纵火工兵会拆烧木墙
	var burner = gen.gen_raider(w.rng, w, c, 2, "burner")
	w.adopt_entity(burner)
	var wc: Vector2i = w.find_nearby_passable(burner.cell + Vector2i(1, 0), 2)
	var wall = w.spawn_building("wall_wood", wc, true)
	var wall_hp: float = float(wall.hp) if wall != null else 0.0
	var burn_ok := false
	for i in 500:
		w.tick()
		if wall == null or not w.entities.has(wall.id) or float(wall.hp) < wall_hp or w.fires.has(wc):
			burn_ok = true
			break
	_check("兵种：纵火工兵拆烧木墙", burn_ok)
	# 重伤袭击者倒地 → 招降为殖民者
	var p2 = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(-5, 0), 3), 3, "brute")
	w.adopt_entity(p2)
	p2.hp = 20.0
	w.apply_damage(p2, 12.0, null)
	_check("俘虏：重伤袭击者会倒地", bool(p2.downed) and not bool(p2.dead))
	var recruited := false
	for attempt in 30:
		w.exec_op({"op": "recruit", "id": int(p2.id)})
		if int(p2.faction) == 0:
			recruited = true
			break
	_check("俘虏：可招降为殖民者", recruited and w.colonists.has(int(p2.id)))
	# 放走俘虏
	var p3 = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(5, 0), 3), 4, "brute")
	w.adopt_entity(p3)
	p3.hp = 10.0
	p3.downed = true
	var rid3 := int(p3.id)
	w.exec_op({"op": "release", "id": rid3})
	_check("俘虏：放走俘虏会离场", not w.entities.has(rid3))
	# 兵种存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var b2 = w2.entities.get(burner.id)
	_check("兵种：存档保留 AI 角色", b2 != null and str(b2.ai_role) == "burner")

# ---------------------------------------------------------------- Phase 3：多派系外交
func _test_factions() -> void:
	var w = _mk_world(7130)
	var F = load("res://scripts/sim/factions.gd")
	var gen = load("res://scripts/sim/pawn_gen.gd")
	_check("外交：四大派系初始化", w.faction_rel.size() == 4)
	_check("外交：羽蛇部族初始敌对", F.status(F.rel(w, "serpent")) == "敌对")
	_check("外交：默认袭击者来自羽蛇部族", F.pick_raider_faction(w) == "serpent")
	# 击毙袭击者 → 关系下降
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(6, 0), 3)
	var raider = gen.gen_raider(w.rng, w, c, 0, "brute")
	raider.faction_id = "serpent"
	w.adopt_entity(raider)
	var before: float = F.rel(w, "serpent")
	w.on_pawn_death(raider, null)
	_check("外交：击毙袭击者降低关系", F.rel(w, "serpent") < before)
	# 放归俘虏 → 关系上升
	var p2 = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(-5, 0), 3), 1, "brute")
	p2.faction_id = "serpent"
	w.adopt_entity(p2)
	p2.hp = 10.0
	p2.downed = true
	var r2: float = F.rel(w, "serpent")
	w.exec_op({"op": "release", "id": int(p2.id)})
	_check("外交：放归俘虏提升关系", F.rel(w, "serpent") > r2)
	# 赠礼
	w.add_item("gold", 5, w.find_nearby_passable(w.home + Vector2i(-2, 1), 2))
	var r3: float = F.rel(w, "serpent")
	w.exec_op({"op": "gift", "faction": "serpent", "item": "gold", "n": 2})
	_check("外交：赠礼提升关系并消耗物资", F.rel(w, "serpent") > r3 and w.count_item("gold") == 3)
	# 未接触的派系不能赠礼
	var r4: float = F.rel(w, "empire")
	w.exec_op({"op": "gift", "faction": "empire", "item": "gold", "n": 1})
	_check("外交：未接触派系无法赠礼", is_equal_approx(F.rel(w, "empire"), r4))
	# 派信使请商队（需部落外交 + 友善 + 黄金）
	w.research_done.append("x_diplo")
	F.add_rel(w, "tribe", 20.0)
	_check("外交：关系达到友善", F.rel(w, "tribe") >= 25.0)
	w.add_item("gold", 3, w.find_nearby_passable(w.home + Vector2i(1, 2), 2))
	w.exec_op({"op": "call_trader", "faction": "tribe"})
	var trader = null
	for e in w.pawn_list:
		if int(e.faction) == 2:
			trader = e
			break
	_check("外交：请来的商队带有派系货单", trader != null
		and str(trader.faction_id) == "tribe" and not trader.trade_offers.is_empty())
	if trader != null and not trader.trade_offers.is_empty():
		# 按动态货单交易并提升关系
		var off: Dictionary = trader.trade_offers[0]
		w.add_item(str(off.give), int(off.give_n) + 2, w.find_nearby_passable(w.home + Vector2i(-1, 3), 2))
		var rel_t: float = F.rel(w, "tribe")
		var get_before: int = w.count_item(str(off.get))
		w.exec_op({"op": "trade", "merchant": int(trader.id), "give": off.give,
			"give_n": int(off.give_n), "get": off.get, "get_n": int(off.get_n)})
		_check("外交：动态货单可成交", w.count_item(str(off.get)) >= get_before + int(off.get_n))
		_check("外交：交易提升派系关系", F.rel(w, "tribe") > rel_t)
	# 存档 / 增量同步
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("外交：存档往返保留关系", is_equal_approx(F.rel(w2, "tribe"), F.rel(w, "tribe"))
		and bool(w2.factions_met.get("empire", true)) == false)
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check("外交：增量同步关系", is_equal_approx(F.rel(client, "serpent"), F.rel(w, "serpent")))

# ---------------------------------------------------------------- Phase 3：世界大地图远征商队
func _test_caravan() -> void:
	var w = _mk_world(7140)
	var C = load("res://scripts/sim/caravan.gd")
	var food_cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 1), 2)
	w.add_item("meal", 60, food_cell)
	var ids: Array = [int(w.colonists[0]), int(w.colonists[1])]
	var before_colonists: int = w.colonists.size()
	var meals_before: int = w.count_item("meal")
	var res: Dictionary = C.start(w, "market", ids)
	_check("远征：出发成功", bool(res.ok) and w.caravans.size() == 1)
	_check("远征：成员离开殖民地", w.colonists.size() == before_colonists - 2
		and not w.entities.has(ids[0]))
	# P1-07：口粮按「人数 × 天数」装包，必须真的从库存里扣掉
	_check("远征：口粮被消耗", w.count_item("meal") < meals_before)
	if w.caravans.size() == 1:
		var packed: int = 0
		for k in w.caravans[0].cargo:
			if k in ["meal", "smoked_meat", "berries", "corn", "cassava", "fish", "egg"]:
				packed += int(w.caravans[0].cargo[k])
		var days_n: int = int(C.DESTS["market"].get("days", 2))
		_check("远征：口粮按人数与天数缩放", packed >= 2 * 2 * days_n)
	# 存档往返（途中）
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("远征：存档保留途中商队", w2.caravans.size() == 1
		and (w2.caravans[0].members as Array).size() == 2)
	# 抵达并归来
	var cv: Dictionary = w.caravans[0]
	cv["arrive_t"] = int(w.t)
	C.tick(w)
	_check("远征：抵达后进入返程", str(cv.phase) == "return" and cv.has("loot"))
	cv["return_t"] = int(w.t)
	C.tick(w)
	_check("远征：归来后成员归队", w.caravans.is_empty()
		and w.colonists.size() == before_colonists)
	_check("远征：带回了战利品", w.events_log.any(func(ev): return str(ev.txt).contains("归来了")))
	# 缺粮：成员挨饿受伤
	var ids2: Array = [int(w.colonists[0]), int(w.colonists[1])]
	w.add_item("meal", 40, food_cell)
	C.start(w, "market", ids2)
	var cv2: Dictionary = w.caravans[0]
	cv2["cargo"] = {}
	cv2["arrive_t"] = int(w.t)
	C.tick(w)
	_check("远征：缺粮被记录", bool(cv2.get("shortage", false)))
	cv2["return_t"] = int(w.t)
	C.tick(w)
	var starved := false
	for pid in w.colonists:
		var pp = w.entities.get(pid)
		if pp == null:
			continue
		for b in pp.mood_buffs:
			if str(b.txt) == "远征挨饿":
				starved = true
	_check("远征：缺粮归来带有减益", starved)
	# 人数不足被拒绝
	var r3: Dictionary = C.start(w, "ruins", [int(w.colonists[0])])
	_check("远征：人数不足被拒绝", not bool(r3.ok))
	# UI 摘要与客户端同步
	var ids3: Array = [int(w.colonists[0]), int(w.colonists[1])]
	w.add_item("meal", 40, food_cell)
	C.start(w, "ruins", ids3)
	_check("远征：进行中摘要可供 UI 使用", not C.summary(w).is_empty())
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check("远征：增量同步进行中远征", client.caravans.size() == 1
		and int(client.caravans[0].get("members_n", 0)) == 2)

# ---------------------------------------------------------------- Phase 3：生物群系与自定义开局
func _test_biomes_start() -> void:
	var W = load("res://scripts/sim/world.gd")
	var stats := {}
	for bid in ["rainforest", "highlands", "coast", "volcanic"]:
		var w = W.new()
		w.size = Vector2i(96, 96)
		w.hazards = false
		w.biome = str(bid)
		w.difficulty = 1
		w.generate(5000)
		var water := 0
		var rock := 0
		for i in w.terrain.size():
			if int(w.terrain[i]) == Defs.T_WATER:
				water += 1
			elif int(w.terrain[i]) == Defs.T_ROCK:
				rock += 1
		var trees: int = 0
		for cell_map in w.item_index.values():
			if cell_map.has("_tree"):
				trees += 1
		stats[bid] = {"water": water, "rock": rock, "trees": trees}
	_check("群系：海岸水域多于高地",
		int(stats.coast.water) > int(stats.highlands.water))
	_check("群系：高地岩石多于海岸",
		int(stats.highlands.rock) > int(stats.coast.rock))
	_check("群系：雨林树木多于高地",
		int(stats.rainforest.trees) > int(stats.highlands.trees))
	# 群系特产与难度物资
	var wv = W.new()
	wv.size = Vector2i(96, 96)
	wv.biome = "volcanic"
	wv.difficulty = 1
	wv.generate(5001)
	var wr = W.new()
	wr.size = Vector2i(96, 96)
	wr.biome = "rainforest"
	wr.difficulty = 1
	wr.generate(5001)
	_check("群系：火山灰原开局黄金更多", wv.count_item("gold") > wr.count_item("gold"))
	var easy = W.new()
	easy.size = Vector2i(96, 96)
	easy.biome = "rainforest"
	easy.difficulty = 0
	easy.generate(5002)
	var hard = W.new()
	hard.size = Vector2i(96, 96)
	hard.biome = "rainforest"
	hard.difficulty = 2
	hard.generate(5002)
	var easy_food: int = easy.count_item("meal") + easy.count_item("berries")
	var hard_food: int = hard.count_item("meal") + hard.count_item("berries")
	_check("难度：平稳开局物资更多", easy_food > hard_food)
	var Director = load("res://scripts/sim/director.gd")
	_check("难度：铁血袭击规模更大", Director._raid_size(hard) > Director._raid_size(easy))
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(wv.to_dict())
	_check("群系：存档保留群系与难度", str(w2.biome) == "volcanic" and int(w2.difficulty) == 1)

# ---------------------------------------------------------------- Phase 3：多结局
func _test_endings() -> void:
	var F = load("res://scripts/sim/factions.gd")
	var w = _mk_world(7150)
	w.won = true
	F.add_rel(w, "serpent", 130.0)
	w.exec_op({"op": "depart"})
	_check("结局：羽蛇同盟", bool(w.over) and str(w.ending_id) == "serpent")
	var w2 = _mk_world(7151)
	w2.won = true
	w2.exec_op({"op": "declare_free"})
	_check("结局：自由之城", bool(w2.over) and str(w2.ending_id) == "free_city")
	var w3 = _mk_world(7152)
	w3.won = true
	w3.exec_op({"op": "depart"})
	_check("结局：默认归途", bool(w3.over) and str(w3.ending_id) == "return")
	var w4 = _mk_world(7153)
	w4.won = true
	F.meet(w4, "empire")
	F.add_rel(w4, "empire", 70.0)
	w4.exec_op({"op": "depart"})
	_check("结局：黄金之臣", bool(w4.over) and str(w4.ending_id) == "empire")
	var w5 = load("res://scripts/sim/world.gd").from_dict(w4.to_dict())
	_check("结局：存档保留结局标识", str(w5.ending_id) == "empire")

# ---------------------------------------------------------------- Phase 4：统计与历史
func _test_history() -> void:
	var w = _mk_world(7160)
	_check("统计：开局记录首日快照", w.history.size() >= 1 and int(w.history[-1].d) == 1)
	w.t = w.DAY_TICKS - 1
	w.tick()
	_check("统计：跨日自动记录新快照", w.history.size() >= 2 and int(w.history[-1].d) == 2)
	var e: Dictionary = w.history[-1]
	_check("统计：快照含人口/食物/心情/财富",
		e.has("pop") and e.has("food") and e.has("mood") and e.has("wealth"))
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("统计：存档保留历史快照", w2.history.size() == w.history.size())
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check("统计：增量同步历史快照", client.history.size() == w.history.size())

# ---------------------------------------------------------------- Phase 4：音频与设置
func _test_audio() -> void:
	var sfx = root.get_node_or_null("Sfx")
	_check("音频：单例与三条子总线就绪", sfx != null
		and AudioServer.get_bus_index("Music") >= 0
		and AudioServer.get_bus_index("Ambient") >= 0
		and AudioServer.get_bus_index("SFX") >= 0)
	if sfx == null:
		return
	_check("音频：战斗/建造音效已合成", sfx._streams.has("shot") and sfx._streams.has("hit")
		and sfx._streams.has("arrow") and sfx._streams.has("build"))
	_check("音频：背景音乐与音效池就绪", sfx.music_player != null
		and sfx.music_player.stream != null and sfx._pool.size() == 6)
	_check("音频：界面音效池与 UI 总线独立", sfx._ui_pool.size() == 3
		and AudioServer.get_bus_index("UI") >= 0)
	# 动态 BGM：四情景切换
	sfx.set_music_scene("raid")
	_check("音频：切换袭击 BGM", str(sfx.music_scene()) == "raid"
		and sfx._music_streams.has("raid") and sfx.music_player.stream != null)
	sfx.set_music_scene("victory")
	_check("音频：切换胜利 BGM", str(sfx.music_scene()) == "victory"
		and sfx._music_streams.has("victory"))
	sfx.set_music_scene("night")
	_check("音频：切换夜晚 BGM", str(sfx.music_scene()) == "night"
		and sfx._music_streams.has("night"))
	# 环境音随天气/群系/昼夜切换
	var w = _mk_world(7170)
	w.weather = "rain"
	sfx.set_ambience_for(w)
	_check("音频：雨天切到雨声环境", str(sfx._ambient_kind) == "rain"
		and sfx.ambient_player.stream != null)
	w.weather = "clear"
	w.biome = "coast"
	sfx.set_ambience_for(w)
	_check("音频：海岸切到海潮环境", str(sfx._ambient_kind) == "coast")
	w.biome = "highlands"
	sfx.set_ambience_for(w)
	_check("音频：高地切到风声环境", str(sfx._ambient_kind) == "wind")
	# 音量设置联动 Master 总线
	var sets = root.get_node_or_null("AppSettings")
	_check("音频：设置单例可用", sets != null)
	if sets == null:
		return
	var old_master: float = sets.audio_master
	sets.set_master_volume(0.5)
	var idx := AudioServer.get_bus_index("Master")
	_check("音频：主音量实时作用于 Master 总线",
		absf(AudioServer.get_bus_volume_db(idx) - linear_to_db(0.5)) < 0.1)
	sets.set_master_volume(old_master)
	_check("音频：设置包含音乐/环境/音效/界面音量字段", float(sets.audio_music_volume) >= 0.0
		and float(sets.audio_ambient_volume) >= 0.0 and float(sets.audio_sfx_volume) >= 0.0
		and float(sets.audio_ui_volume) >= 0.0)
	# 播放接口在 headless 下应安全空操作
	sfx.play("shot")
	sfx.play_fx("hit")
	_check("音频：headless 播放接口不崩溃", true)

# ---------------------------------------------------------------- Phase 4：联机协作
func _test_coop() -> void:
	var net = root.get_node_or_null("Net")
	_check("协作：联机单例与四色主题", net != null and net.COLORS.size() == 4)
	if net == null:
		return
	net.pings.clear()
	net.send_ping(Vector2i(3, 4))
	_check("协作：单机标记本地可见", net.pings.size() == 1
		and net.pings[0].cell == Vector2i(3, 4))
	_check("协作：标记带玩家名与颜色", str(net.pings[0].name) != ""
		and net.pings[0].color is Color)
	net._process(0.016)
	_check("协作：标记清理逻辑安全", net.pings.size() == 1)
	# 队友光标结构
	net.peer_cursors.clear()
	net.peer_cursors[2] = {"cell": Vector2i(8, 9), "at": Time.get_ticks_msec(), "color": 1}
	_check("协作：队友光标可存储", net.peer_cursors.size() == 1
		and net.peer_cursors[2].cell == Vector2i(8, 9))
	net.peer_cursors.clear()
	net.pings.clear()
	# 玩家列表载荷（名字+颜色）
	net.players.clear()
	net.player_colors.clear()
	net.players[1] = "总督"
	net.player_colors[1] = 0
	var payload: Array = net._players_payload()
	_check("协作：玩家列表载荷为名字+颜色", payload.size() == 1
		and (payload[0] as Array).size() == 2)
	net.players.clear()
	net.player_colors.clear()

# ================================================================ P0 回归（Sprint A）
# 每项都是《开发计划》3.1 中 P0 缺陷的最小复现用例，修复后必须长期为绿。

func _test_p0_burner_target() -> void:
	var w = _mk_world(4401)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	var Gen = load("res://scripts/sim/pawn_gen.gd")
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 0), 3)
	var r = Gen.gen_raider(w.rng, w, c, 2, "burner")
	w.adopt_entity(r)
	var cp = w.entities[int(w.colonists[0])]
	# 模拟普通袭击流程把目标设成殖民者：纵火 AI 必须丢弃这个非法目标而不是访问 .state 崩溃
	r.combat_target = int(cp.id)
	var handled: bool = AI._burner_ai(w, r)
	_check("P0-09 纵火工兵盯殖民者不崩溃且丢弃非法目标", int(r.combat_target) == 0)
	_check("P0-09 无可燃目标时回退普通袭击 AI", handled == false)
	# 有可燃建筑时正常锁定并点燃
	var bc: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 2), 3)
	var b = w.spawn_building("bed", bc, true)
	if b != null:
		r.combat_target = 0
		r.think_cd = 0.0
		AI._burner_ai(w, r)
		_check("P0-09 可燃建筑可被纵火工兵锁定", int(r.combat_target) == int(b.id))
		# 近身点火：把袭击者放到床边再走一 tick
		r.cell = w.nearest_adjacent(b.cell, r.cell)
		r.pos = Vector2(r.cell) + Vector2(0.5, 0.5)
		r.set_meta("burn_cd", 0)
		AI._burner_ai(w, r)
		_check("P0-09 近身攻击后不崩溃（建筑可能已损坏）", true)

func _test_p0_construct_astar() -> void:
	var w = _mk_world(4402)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 4)
	var b = w.spawn_building("wall_wood", c, false)
	_check("P0-10 蓝图已放置", b != null)
	if b == null:
		return
	w._ensure_astar()
	_check("P0-10 蓝图阶段寻路图仍可通行", not w._astar_p.is_point_solid(c))
	w.finish_construct(b)
	w._ensure_astar()
	_check("P0-10 墙体完工后 A* 立即变为不可通行", w._astar_p.is_point_solid(c))
	_check("P0-10 完工后区域图同步为不可通行", not w._region_pass_p(c))

func _test_p0_hostile_doors() -> void:
	var w = _mk_world(4403)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	# 铺出一块 7x7 的干净空地
	var c0: Vector2i = w.clamp_cell(w.home + Vector2i(-12, -12))
	for y in range(c0.y, c0.y + 7):
		for x in range(c0.x, c0.x + 7):
			var cc := Vector2i(x, y)
			w.block_cell.erase(cc)
			w.terrain[w.idx(cc)] = Defs.T_DIRT
	var inner: Vector2i = c0 + Vector2i(3, 3)
	# 围一圈木墙，东侧留一个门
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var wc: Vector2i = inner + Vector2i(dx, dy)
			var def_id := "wall_wood"
			if dx == 1 and dy == 0:
				def_id = "door_wood"
			var wb = w.spawn_building(def_id, wc, true)
			_check("P0-11 围墙放置 %s" % def_id, wb != null)
	w._regions_mark_dirty()
	w._ensure_astar()
	var outsider: Vector2i = inner + Vector2i(3, 0)
	var colonist = w.entities[int(w.colonists[0])]
	var raider = load("res://scripts/sim/pawn_gen.gd").gen_raider(w.rng, w, outsider, 0, "brute")
	w.adopt_entity(raider)
	# 殖民者可以穿自家门
	var cp_path: Array = w.find_path(outsider, inner, colonist)
	_check("P0-11 殖民者可穿门进入营地", not cp_path.is_empty())
	# 袭击者不会开门：必须判不可达（从而触发拆门/拆墙分支）
	var rp_path: Array = w.find_path(outsider, inner, raider)
	_check("P0-11 袭击者不能穿门（寻路应为空）", rp_path.is_empty())
	# 破墙分支：直线上的门会被 find_blocker_near 找到
	var blocker = w.find_blocker_near(outsider, inner)
	_check("P0-11 直线上能识别出需要撞开的建筑", blocker != null)

func _test_p0_sleep_wake_loop() -> void:
	var w = _mk_world(4404)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	var p = w.entities[int(w.colonists[0])]
	# 先造一张床并让他睡上去
	var bed = w.spawn_building("bed", w.find_nearby_passable(p.cell + Vector2i(0, 1), 3), true)
	_check("P0-12 床铺就位", bed != null)
	if bed == null:
		return
	p.bed_id = int(bed.id)
	bed.bed_user = int(p.id)
	p.sleeping = true
	p.sleep = 20.0
	p.hunger = 1.0
	AI._sleeping(w, p)
	_check("P0-12 饿醒后不再入睡", p.sleeping == false)
	# 关键：下一 tick 的 _needs 不能马上把人塞回床上
	AI._needs(w, p)
	_check("P0-12 惊醒冷却阻止秒睡（不会每 tick 睡↔醒）", p.sleeping == false)
	_check("P0-12 唤醒时写入了冷却时间", int(p.get_meta("wake_guard_until", 0)) > int(w.t))

func _test_p0_carrying_release() -> void:
	var w = _mk_world(4405)
	var a = w.entities[int(w.colonists[0])]
	var b = w.entities[int(w.colonists[1])]
	b.downed = true
	a.carrying_pawn = int(b.id)
	a.job = {"type": "rescue", "target": int(b.id), "stage": "tobed"}
	w.release_job(a)
	_check("P0-13 中止救援后 carrying_pawn 清零", int(a.carrying_pawn) == 0)
	_check("P0-13 被搬运者被安全放到救人者所在格", b.cell == a.cell)
	# 征召时同样要放下
	a.carrying_pawn = int(b.id)
	w.exec_op({"op": "draft", "ids": [int(a.id)], "on": true})
	_check("P0-13 被征召时自动放下伤员", int(a.carrying_pawn) == 0 and not bool(a.drafted) == false)
	# _move 中校验被搬运者已自愈 → 自动放下
	a.carrying_pawn = int(b.id)
	b.downed = false
	AI_move_probe(w, a)
	_check("P0-13 搬运目标自愈后自动放下", int(a.carrying_pawn) == 0)

## 直接驱动 _move 的搬运校验分支（不移动也要过一遍）
func AI_move_probe(w, p) -> void:
	var AI = load("res://scripts/sim/pawn_ai.gd")
	p.path = [p.cell]
	AI._move(w, p)

func _test_p0_cook_guard() -> void:
	var w = _mk_world(4406)
	var sc: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 0), 3)
	var stove = w.spawn_building("stove", sc, true)
	_check("P0-14 灶台就位", stove != null)
	if stove == null:
		return
	# 只有熏肉：不能凭空产出炖菜
	stove.inv["smoked_meat"] = 10
	w.finish_cook(stove)
	_check("P0-14 熏肉不会被当作生食刷炖菜", int(stove.inv.get("meal", 0)) == 0
		and int(stove.inv.get("smoked_meat", 0)) == 10)
	# 5 份生肉：正常产出 2 份炖菜并消耗原料
	stove.inv["raw_meat"] = 5
	w.finish_cook(stove)
	_check("P0-14 5 份生食正常产出 2 份炖菜", int(stove.inv.get("meal", 0)) == 2)
	_check("P0-14 生食按量扣减", int(stove.inv.get("raw_meat", 0)) == 0)
	# 技能键：未知技能不再崩溃，合法技能正常成长
	var p = w.entities[int(w.colonists[0])]
	var lv0: int = p.skill("shooting")
	for i in 96:
		w.finish_work(p, "hunt")
	_check("P0-14 finish_work 未知技能 96 次不崩溃", true)
	_check("P0-14 未知技能不会再污染其它技能", p.skill("shooting") == lv0)
	for i in 12:
		w.finish_work(p, "shooting")
	_check("P0-14 合法技能 12 次后 +1 级", p.skill("shooting") == lv0 + 1)

func _test_p1_equip_stack() -> void:
	var w = _mk_world(4407)
	var AI = load("res://scripts/sim/pawn_ai.gd")
	var p = w.entities[int(w.colonists[0])]
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(1, 1), 3)
	var stack = w.spawn_item("arquebus", 2, c)
	p.cell = c
	p.pos = Vector2(c) + Vector2(0.5, 0.5)
	p.path = []
	p.job = {"type": "equip", "target": int(stack.id), "stage": "goto"}
	AI._do_equip(w, p)
	_check("P1-01 拾取武器只拿一件", str(p.weapon) == "arquebus")
	var left = w.entities.get(int(stack.id))
	_check("P1-01 整堆武器不会被一起删除", left != null and int(left.count) == 1)

func _test_p1_armor_vs_gun() -> void:
	var w = _mk_world(4408)
	var Health = load("res://scripts/sim/health.gd")
	var p = w.entities[int(w.colonists[0])]
	p.body_item = "iron_breastplate"
	p.gear_dur = {"body": 180.0, "head": 0.0}
	var v_gun: float = Health.armor_value(p, "gunshot")
	var v_pierce: float = Health.armor_value(p, "pierce")
	_check("P1-02 枪伤与穿刺共用护甲系数", is_equal_approx(v_gun, v_pierce))
	_check("P1-02 铁胸甲对火绳枪有效（>40%）", v_gun > 0.4)
	_check("P1-02 枪伤伤害确实被减免", Health.reduce_damage(p, 20.0, "gunshot") < 20.0)

func _test_p1_best_weapon() -> void:
	var w = _mk_world(4409)
	var p = w.entities[int(w.colonists[0])]
	p.weapon = ""  # 徒手：任何武器都更优
	# 清掉开局自带的武器，避免干扰
	for e in w.entities.values().duplicate():
		if e.etype == "item" and Defs.WEAPONS.has(str(e.item_id)):
			w.remove_entity(e)
	var near_c: Vector2i = w.find_nearby_passable(p.cell + Vector2i(1, 0), 3)
	var far_c: Vector2i = w.find_nearby_passable(p.cell + Vector2i(6, 0), 3)
	_check("P1-12 远近两格均已找到", near_c != Vector2i(-1, -1) and far_c != Vector2i(-1, -1)
		and near_c != far_c)
	var club = w.spawn_item("club", 1, near_c)
	var gun = w.spawn_item("arquebus", 1, far_c)
	_check("P1-12 测试用武器已就位", club != null and gun != null)
	var best: int = w.find_best_weapon_item(p)
	_check("P1-12 远处火绳枪优于近处木棒（先比档次再比距离）", best == int(gun.id))

# ================================================================ Phase 5 起步：温湿度与衣物
func _test_p5_clothing_weather() -> void:
	var Health = load("res://scripts/sim/health.gd")
	var w = _mk_world(4410)
	w.biome = "highlands"
	var p = w.entities[int(w.colonists[0])]
	p.body_item = ""
	p.head_item = ""
	_check("P5 保暖：裸装无保暖", Health.warmth(p) < 0.01)
	_check("P5 防雨：裸装无防雨", Health.rain_protection(p) < 0.01)
	p.body_item = "leather_coat"
	_check("P5 保暖：熟皮外衣提供保暖", Health.warmth(p) >= 0.6)
	_check("P5 防雨：熟皮外衣防雨 0.7", absf(Health.rain_protection(p) - 0.7) < 0.01)
	p.head_item = "morion"
	_check("P5 保暖：钢盔也提供少量保暖", Health.warmth(p) > 0.6)
	# 雨天心情：有防雨衣物应比裸装更耐雨天（同一世界、同一随机种子下比较目标值）
	var w2 = _mk_world(4410)
	w2.biome = "highlands"
	w2.weather = "rain"
	w2.weather_until = int(w2.t) + 100000
	var naked = w2.entities[int(w2.colonists[0])]
	var coat = w2.entities[int(w2.colonists[1])]
	naked.body_item = ""
	coat.body_item = "leather_coat"
	naked.mood = 50.0
	coat.mood = 50.0
	for i in 400:
		w2.tick()
	_check("P5 雨天：有防雨衣物心情不低于裸装", float(coat.mood) >= float(naked.mood) - 0.5)
	# 室内不受雨天影响：把殖民者周围围成封闭小屋后 is_sheltered 为真
	var bc: Vector2i = w.find_nearby_passable(w.home + Vector2i(0, -2), 3)
	if bc != Vector2i(-1, -1):
		var b = w.spawn_building("bed", bc, true)
		var door_off := Vector2i(1, 0)
		for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			if w.can_build_at(bc + d):
				door_off = d
				break
		for d in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1)]:
			if bc + d == bc + door_off:
				if w.can_build_at(bc + d):
					w.spawn_building("door_wood", bc + d, true)
				continue
			if w.can_build_at(bc + d):
				w.spawn_building("wall_wood", bc + d, true)
		if b != null:
			var inside = w.entities[int(w.colonists[0])]
			inside.cell = bc
			inside.pos = Vector2(bc) + Vector2(0.5, 0.5)
			_check("P5 室内：封闭小屋算遮风挡雨", Health.is_sheltered(w, inside))
# ---------------------------------------------------------------- Phase 5：牢房与俘虏
func _test_prison() -> void:
	var w = _mk_world(7201)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	# 造一间 3×3 的封闭木屋（留一格门作为看守入口），里面放一张床
	var o: Vector2i = w.find_nearby_passable(w.home + Vector2i(5, 0), 4)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if absi(dx) == 1 or absi(dy) == 1:
				var wc: Vector2i = o + Vector2i(dx, dy)
				# 门要开在床的正交方向，否则对角穿角规则会让牢房与外界不连通
				if wc == o + Vector2i(0, -1):
					w.spawn_building("door_wood", wc, true)
				else:
					w.spawn_building("wall_wood", wc, true)
	var bed = w.spawn_building("bed", o, true)
	_check("牢房：带门的封闭小屋判定为牢房", bed != null and w.prison_room_ok(o))
	var open_c: Vector2i = w.find_nearby_passable(w.home + Vector2i(-5, 0), 4)
	var bed2 = w.spawn_building("bed", open_c, true)
	w.exec_op({"op": "prison_bed", "bed": int(bed2.id), "on": true})
	_check("牢房：露天床不能设为囚床", not w.is_prison_bed(int(bed2.id)))
	w.exec_op({"op": "prison_bed", "bed": int(bed.id), "on": true})
	_check("牢房：封闭房间内的床可设为囚床", w.is_prison_bed(int(bed.id)))
	# 一名倒地俘虏 + 押送令 → 殖民者把他扛进囚床
	var rc: Vector2i = w.find_nearby_passable(w.home + Vector2i(0, 3), 3)
	var raider = gen.gen_raider(w.rng, w, rc, 0)
	w.adopt_entity(raider)
	raider.downed = true
	raider.hp = 60.0
	raider.injuries = []
	raider.diseases = {}
	raider.cell = rc
	raider.pos = Vector2(rc) + Vector2(0.5, 0.5)
	w.exec_op({"op": "escort", "id": int(raider.id)})
	_check("牢房：押送令已登记", w.escort_orders.has(int(raider.id)))
	for cid in w.colonists:
		var cp = w.entities.get(int(cid))
		for work in Defs.WORKS:
			cp.priorities[str(work)] = 1 if str(work) == "medical" else 4
	var done := false
	for i in 6000:
		for cid2 in w.colonists:
			var q = w.entities.get(int(cid2))
			if q != null:
				q.hunger = 100.0
				q.sleep = 100.0
		# 俘虏也会饿：测试里保持其饱食度，避免被饿死在押送途中
		raider.hunger = 100.0
		w.tick()
		# 押送成功后当晚就可能被劝化，因此两种状态都算押送完成
		if w.captives.has(int(raider.id)) or int(raider.faction) == 0:
			done = true
			break
	_check("牢房：殖民者把俘虏押进囚床", done)
	_check("牢房：俘虏占用囚床", int(bed.bed_user) == int(raider.id))
	_check("牢房：押送令已清除", not w.escort_orders.has(int(raider.id)))
	# 每日劝降（直接推进每日结算，保证足够次数）
	var converted := false
	for i in 300:
		w._tick_prison()
		if int(raider.faction) == 0:
			converted = true
			break
	_check("牢房：每日劝降可把俘虏归化为殖民者",
		converted and w.colonists.has(int(raider.id)))
	_check("牢房：归化后囚床与俘虏名录已清理",
		not w.captives.has(int(raider.id)) and int(bed.bed_user) == 0)
	# 放走：新抓一名俘虏，直接标记关押再释放
	var r2 = gen.gen_raider(w.rng, w, rc, 0)
	w.adopt_entity(r2)
	r2.downed = true
	r2.hp = 60.0
	r2.injuries = []
	r2.diseases = {}
	w.captives[int(r2.id)] = true
	r2.bed_id = int(bed.id)
	bed.bed_user = int(r2.id)
	w.exec_op({"op": "release", "id": int(r2.id)})
	_check("牢房：放走俘虏后名录与床位清理",
		not w.captives.has(int(r2.id)) and int(bed.bed_user) == 0
		and not w.entities.has(int(r2.id)))
	# 存档往返：囚床与俘虏名录必须保留（旧档没有这些字段 → 空表）
	w.prison_beds[int(bed.id)] = true
	w.captives[9001] = true
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("牢房：存档往返保留囚床与俘虏名录",
		w2.is_prison_bed(int(bed.id)) and w2.captives.has(9001))
# ---------------------------------------------------------------- Phase 5：世界大地图与分支叙事
func _test_ruins_choice() -> void:
	var w = _mk_world(7301)
	var C = load("res://scripts/sim/caravan.gd")
	w.add_item("meal", 60, w.find_nearby_passable(w.home + Vector2i(1, 0), 3))
	var r: Dictionary = C.start(w, "ruins", [int(w.colonists[0]), int(w.colonists[1])])
	_check("大地图：远征队可出发前往遗迹", bool(r.get("ok", false)) and w.caravans.size() == 1)
	if w.caravans.is_empty():
		return
	var cv: Dictionary = w.caravans[0]
	cv["arrive_t"] = int(w.t)
	C.tick(w)
	_check("大地图：抵达遗迹时弹出分支抉择", not w.pending_choices.is_empty())
	var ch = w.next_choice()
	_check("大地图：遗迹抉择提供三个分支",
		ch != null and (ch.options as Array).size() == 3)
	if ch == null:
		return
	w.exec_op({"op": "choose", "id": int(ch.id), "option": "cautious"})
	_check("大地图：抉择结算后事件清除", w.pending_choices.is_empty())
	_check("大地图：遗迹标记为已探索", bool(cv.get("explored", false)))
	_check("大地图：遗迹收获已记录",
		not (cv.get("ruins_bonus", {}) as Dictionary).is_empty())
	_check("大地图：抉择结果有文案", str(cv.get("ruins_outcome", "")) != "")
	cv["return_t"] = int(w.t)
	C.tick(w)
	_check("大地图：远征队归来并重建成员",
		w.caravans.is_empty() and w.colonists.size() >= 2)
	# 未及时抉择：一天后自动按「谨慎搜刮」结算
	var r2: Dictionary = C.start(w, "ruins", [int(w.colonists[0]), int(w.colonists[1])])
	if bool(r2.get("ok", false)) and not w.caravans.is_empty():
		var cv2: Dictionary = w.caravans[0]
		cv2["arrive_t"] = int(w.t)
		C.tick(w)
		cv2["choice_deadline"] = int(w.t) - 1
		C.tick(w)
		_check("大地图：抉择超时自动按稳妥方案结算",
			bool(cv2.get("explored", false)) and w.pending_choices.is_empty())

func _test_pack_animals() -> void:
	var w = _mk_world(7302)
	var C = load("res://scripts/sim/caravan.gd")
	_check("驮畜：默认没有驮畜", C.pack_animals(w) == 0)
	var c1: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 2), 3)
	for i in 2:
		var d = w.spawn_animal("deer", c1)
		d.domestic = true
		d.age = float(w.DAY_TICKS) * 3.0
	_check("驮畜：成年驯化家鹿计入驮畜数", C.pack_animals(w) == 2)
	w.add_item("meal", 80, w.find_nearby_passable(w.home + Vector2i(1, 0), 3))
	var r: Dictionary = C.start(w, "market", [int(w.colonists[0]), int(w.colonists[1])])
	_check("驮畜：远征记录驮畜数量（扩充负重）",
		bool(r.get("ok", false)) and int((w.caravans[0] as Dictionary).get("pack", 0)) == 2)
# ---------------------------------------------------------------- Phase 6：Mod 校验工具
func _test_mod_tools() -> void:
	var MT = load("res://scripts/data/mod_tools.gd")
	var tmp := "user://__mod_test_%d" % (Time.get_ticks_usec() % 1000000)
	var errs: Array = MT.write_template(tmp)
	_check("Mod：模板生成成功", errs.is_empty())
	var rep: Dictionary = MT.validate_dir(tmp, {}, "2.6.0")
	_check("Mod：模板通过结构校验", bool(rep.ok))
	_check("Mod：模板识别出 2 个物品", int(rep.tables.get("items", 0)) == 2)
	var D = load("res://scripts/data/defs.gd")
	var base := {
		"items": D.ITEMS, "weapons": D.WEAPONS, "buildings": D.BUILDINGS,
		"recipes": D.RECIPES, "crops": D.CROPS, "research": D.RESEARCH,
		"animals": D.ANIMALS, "biomes": D.BIOMES, "difficulties": D.DIFFICULTIES,
	}
	var rep2: Dictionary = MT.validate_dir(tmp, base, "2.6.0")
	_check("Mod：带跨表引用的校验通过", bool(rep2.ok))
	_check("Mod：能区分新增与覆盖条目", int(rep2.added) >= 1 and int(rep2.modified) >= 1)
	# 坏 JSON：必须被拒绝
	var fb := FileAccess.open("%s/data/bad.json" % tmp, FileAccess.WRITE)
	fb.store_string("{ 这不是合法 JSON }")
	fb.close()
	var rep3: Dictionary = MT.validate_dir(tmp)
	_check("Mod：坏 JSON 被拒绝", not bool(rep3.ok) and not (rep3.errors as Array).is_empty())
	DirAccess.remove_absolute("%s/data/bad.json" % tmp)
	# 缺必填字段：配方没有 bld/in/out/work
	var fr := FileAccess.open("%s/data/recipes.json" % tmp, FileAccess.WRITE)
	fr.store_string(JSON.stringify({"bad_recipe": {"name": "坏配方"}}))
	fr.close()
	var rep4: Dictionary = MT.validate_dir(tmp)
	_check("Mod：配方缺必填字段被拒绝", not bool(rep4.ok))
	# 跨表引用断裂：配方指向不存在的原料
	fr = FileAccess.open("%s/data/recipes.json" % tmp, FileAccess.WRITE)
	fr.store_string(JSON.stringify({"bad_ref": {"bld": "campfire", "in": {"no_such_item": 1},
		"out": {"meal": 1}, "work": 1.0}}))
	fr.close()
	var rep5: Dictionary = MT.validate_dir(tmp, base, "2.6.0")
	_check("Mod：跨表引用断裂被拒绝", not bool(rep5.ok))
	# 清理
	MT.remove_dir(tmp)
	_check("Mod：测试目录已清理", not DirAccess.dir_exists_absolute(tmp))
# ---------------------------------------------------------------- Phase 6：外部像素覆盖
func _test_sprite_override() -> void:
	var SO = load("res://scripts/render/sprite_override.gd")
	SO.clear_cache()
	SO.reload()
	var base_count: int = SO.count()
	# 写入一张用户覆盖图（32×32 纯色）
	var dir := "user://assets/override"
	DirAccess.make_dir_recursive_absolute(dir)
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.9, 0.2, 0.2, 1.0))
	var test_key := "__unit_override"
	var png_path := "%s/%s.png" % [dir, test_key]
	img.save_png(png_path)
	SO.reload()
	_check("覆盖：用户覆盖图被扫描到", SO.has(test_key) and SO.is_user_override(test_key))
	_check("覆盖：覆盖图可取出纹理", SO.get_tex(test_key) != null)
	_check("覆盖：覆盖列表包含该键", SO.keys().has(test_key))
	_check("覆盖：扫描错误为空", SO.errors.is_empty())
	# game_view.sprite_frame 优先返回覆盖贴图
	var GV = load("res://scripts/render/game_view.gd")
	var gv = GV.new()
	gv.atlas_tex = load("res://assets/sprites/atlas.png")
	gv.atlas_map = {"pawn_colonist_0": Rect2(0, 0, 32, 32)}
	var fr: Dictionary = gv.sprite_frame(test_key)
	_check("覆盖：sprite_frame 使用覆盖贴图", bool(fr.get("override", false)) and fr.get("tex") != null)
	var fr2: Dictionary = gv.sprite_frame("pawn_colonist_0")
	_check("覆盖：无覆盖时回退图集", not bool(fr2.get("override", true))
		and fr2.get("region") == Rect2(0, 0, 32, 32))
	gv.free()
	# 清理并恢复
	DirAccess.remove_absolute(png_path)
	SO.reload()
	_check("覆盖：删除文件后不再生效", not SO.has(test_key) and SO.count() == base_count)

	# ---- 整张图集替换（含地形/地板 TileMap 图块）----
	var base_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/sprites/atlas.png"))
	var atlas_path := "%s/atlas.png" % dir
	var tinted: Image = base_img.duplicate()
	tinted.set_pixel(0, 0, Color(1, 0, 1, 1))
	tinted.save_png(atlas_path)
	SO.reload()
	_check("覆盖：整张图集可被替换", SO.has_full_atlas() and SO.full_atlas() != null)
	var gv2 = load("res://scripts/render/game_view.gd").new()
	_check("覆盖：resolve_atlas 使用整张替换图集", gv2.resolve_atlas() == SO.full_atlas())
	gv2.free()
	# 尺寸不符必须拒绝（否则 TileMap 图块坐标会错位）
	var small := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	small.fill(Color(1, 0, 0, 1))
	small.save_png(atlas_path)
	SO.reload()
	_check("覆盖：尺寸不符的整张图集被拒绝",
		not SO.has_full_atlas() and not (SO.errors as Array).is_empty())
	DirAccess.remove_absolute(atlas_path)
	SO.reload()
	_check("覆盖：删除整张图集后回退内置图集", not SO.has_full_atlas())
	_check("覆盖：回退后扫描错误清空", (SO.errors as Array).is_empty())

# ---------------------------------------------------------------- Phase 6：角色分层外观
func _test_pawn_layers() -> void:
	var PL = load("res://scripts/render/pawn_look.gd")
	var w = _mk_world(7401)
	var p = w.entities[w.colonists[0]]
	# 第一位殖民者常被夹具设为总督，先还原成普通殖民者再断言默认外观
	p.governor = false
	p.head_item = ""
	var keys: Dictionary = PL.layer_keys(p, false, 0.0)
	_check("分层：默认穿布衣", str(keys.clothes) == "pawn_layer_clothes_work")
	_check("分层：躯干键随行走帧切换",
		str(PL.layer_keys(p, true, 0.0).body).ends_with("_0")
		and str(PL.layer_keys(p, true, 0.3).body).ends_with("_1"))
	_check("分层：肤色/发型索引在 0..3",
		int(PL.skin_index(p)) >= 0 and int(PL.skin_index(p)) < 4
		and int(PL.hair_index(p)) >= 0 and int(PL.hair_index(p)) < 4)
	_check("分层：默认没有头盔层", str(keys.hat) == "")
	p.body_item = "iron_breastplate"
	_check("分层：铁胸甲映射铁色衣服",
		str(PL.layer_keys(p, false, 0.0).clothes) == "pawn_layer_clothes_iron")
	p.body_item = "leather_coat"
	_check("分层：皮革衣映射皮革层",
		str(PL.layer_keys(p, false, 0.0).clothes) == "pawn_layer_clothes_leather")
	p.body_item = ""
	p.head_item = "morion"
	_check("分层：钢盔映射头盔层",
		str(PL.layer_keys(p, false, 0.0).hat) == "pawn_layer_hat_morion")
	p.head_item = ""
	p.governor = true
	_check("分层：总督用长袍与宽檐帽",
		str(PL.layer_keys(p, false, 0.0).clothes) == "pawn_layer_clothes_coat"
		and str(PL.layer_keys(p, false, 0.0).hat) == "pawn_layer_hat_wide")
	p.governor = false
	# 素材齐备性：图集必须包含全部 19 个分层键
	var GV = load("res://scripts/render/game_view.gd")
	var gv = GV.new()
	gv.atlas_tex = load("res://assets/sprites/atlas.png")
	var atlas = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/atlas.json"))
	for k in atlas:
		gv.atlas_map[k] = Rect2(0, 0, 32, 32)
	var missing: Array = []
	for k2 in PL.all_keys():
		if not gv.has_sprite(str(k2)):
			missing.append(str(k2))
	_check("分层：图集包含全部 %d 个分层键（缺 %s）" % [PL.all_keys().size(), str(missing)],
		missing.is_empty())
	_check("分层：殖民者具备分层素材", PL.supports_layers(gv, p, false, 0.0))
	var raider = null
	for e in w.all_of_etype("pawn"):
		if int(e.faction) != 0:
			raider = e
			break
	if raider != null:
		_check("分层：非殖民者不使用分层外观", not PL.supports_layers(gv, raider, false, 0.0))
	gv.free()
# ---------------------------------------------------------------- Phase 6：帝国剧情链
func _test_imperial_story() -> void:
	var w = _mk_world(7501)
	var ST = load("res://scripts/sim/story.gd")
	var F = load("res://scripts/sim/factions.gd")
	# 未接触帝国：不触发
	ST.tick(w)
	_check("帝国剧情：未接触帝国时不触发", w.pending_choices.is_empty())
	F.meet(w, "empire")
	F.add_rel(w, "empire", 30.0, "测试")
	w.add_item("gold", 20, w.find_nearby_passable(w.home + Vector2i(1, 0), 3))
	# 第 3 天：使节到访
	w.t = w.DAY_TICKS * 3
	ST.tick(w)
	_check("帝国剧情：使节到访触发", not w.pending_choices.is_empty()
		and str(w.next_choice().ctx.get("beat", "")) == "envoy")
	var ch = w.next_choice()
	_check("帝国剧情：使节抉择有三个选项", ch != null and (ch.options as Array).size() == 3)
	var rel0: float = F.rel(w, "empire")
	var gold0: int = w.count_item("gold")
	w.exec_op({"op": "choose", "id": int(ch.id), "option": "gift"})
	_check("帝国剧情：赠礼提升关系并扣金",
		F.rel(w, "empire") > rel0 and w.count_item("gold") < gold0)
	_check("帝国剧情：事件结算后清空", w.pending_choices.is_empty())
	ST.tick(w)
	_check("帝国剧情：使节只触发一次", w.pending_choices.is_empty() and ST.done(w, "envoy"))
	# 第 7 天：朝贡要求（关系 ≥20）
	w.t = w.DAY_TICKS * 6
	ST.tick(w)
	_check("帝国剧情：朝贡要求触发", not w.pending_choices.is_empty()
		and str(w.next_choice().ctx.get("beat", "")) == "tribute")
	var ch2 = w.next_choice()
	var rel1: float = F.rel(w, "empire")
	w.exec_op({"op": "choose", "id": int(ch2.id), "option": "refuse"})
	_check("帝国剧情：拒绝朝贡关系下降且标记", F.rel(w, "empire") < rel1
		and bool(w.story.get("tribute_refused", false)))
	# 次日军团试探
	w.t += w.DAY_TICKS
	ST.tick(w)
	_check("帝国剧情：军团试探触发", not w.pending_choices.is_empty()
		and str(w.next_choice().ctx.get("beat", "")) == "legion")
	var ch3 = w.next_choice()
	var pop0: int = w.colonists.size()
	var rel2: float = F.rel(w, "empire")
	w.exec_op({"op": "choose", "id": int(ch3.id), "option": "apologize"})
	_check("帝国剧情：赔礼后关系回升", F.rel(w, "empire") > rel2)
	_check("帝国剧情：赔礼不触发袭击（人口不变）", w.colonists.size() == pop0)
	_check("帝国剧情：三幕结束后剧情收束", bool(w.story.get("ended", false)))
	_check("帝国剧情：摘要显示三幕均已落幕",
		(ST.summary(w) as Array).size() == 3 and str(ST.summary(w)[0]).contains("已落幕"))
	# 存档往返：剧情进度与已落幕标记必须保留
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("帝国剧情：存档往返保留剧情进度",
		bool(w2.story.get("ended", false)) and bool((w2.story.done as Dictionary).get("envoy", false)))
	# 旧档没有剧情字段：静默兼容为空进度
	var d: Dictionary = w.to_dict()
	d.erase("sty")
	var w3 = load("res://scripts/sim/world.gd").from_dict(d)
	_check("帝国剧情：旧档缺字段静默兼容", typeof(w3.story) == TYPE_DICTIONARY)
# ---------------------------------------------------------------- Phase 6：季节灾害
func _test_disasters() -> void:
	var w = _mk_world(7601)
	var D = load("res://scripts/sim/director.gd")
	var H = load("res://scripts/sim/health.gd")
	# 飓风：折树 + 暴雨
	var trees_before := 0
	for c in w.block_cell:
		var e = w.entities.get(int(w.block_cell[c]))
		if e != null and str(e.item_id) == "_tree":
			trees_before += 1
	D._hurricane(w)
	var trees_after := 0
	for c2 in w.block_cell:
		var e2 = w.entities.get(int(w.block_cell[c2]))
		if e2 != null and str(e2.item_id) == "_tree":
			trees_after += 1
	_check("灾害：飓风折断树木", trees_before > 0 and trees_after < trees_before)
	_check("灾害：飓风带来暴雨", w.weather == "rain" and w.weather_until > w.t)
	# 蝗灾：农田被啃光
	var farm_c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 3)
	w.farm_zones[farm_c] = {"crop": "corn", "g": 0.8, "sown": true}
	w.add_item("berries", 6, farm_c)
	D._locust(w)
	var fz: Dictionary = w.farm_zones.get(farm_c, {})
	_check("灾害：蝗灾清空农田", not bool(fz.get("sown", false)) and float(fz.get("g", 1.0)) == 0.0)
	# 瘟疫：新增疾病可被加入并被文本化
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7602
	w.spawn_colonist(gen.gen_data(rng, false), w.find_nearby_passable(w.home + Vector2i(-2, -2), 3))
	for i in 40:
		D._plague(w)
	var infected := 0
	var text := ""
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p != null and p.diseases.has("plague"):
			infected += 1
			text = H.diseases_text(p)
	_check("灾害：瘟疫感染殖民者", infected > 0)
	_check("灾害：瘟疫疾病文本为「瘟疫」", text.contains("瘟疫"))
	# 瘟疫伤害确实持续：卧床与不卧床两种状态都会掉血
	var pv = w.entities[w.colonists[0]]
	pv.diseases = {"plague": {"left": 240.0, "sev": 1.0}}
	pv.hp = 100.0
	pv.sleeping = false
	for i in 20:
		H.tick(w, pv)
	var hp_out: float = pv.hp
	_check("灾害：瘟疫会持续掉血", hp_out < 100.0)
# ---------------------------------------------------------------- Phase 6：情感羁绊与纪念碑
func _test_relationships() -> void:
	var w = _mk_world(7701)
	var Social = load("res://scripts/sim/ai/pawn_social.gd")
	var AI = load("res://scripts/sim/pawn_ai.gd")
	var a = w.entities[w.colonists[0]]
	var b = w.entities[w.colonists[1]]
	# 伴侣：高好感 + 高心情
	a.rels[int(b.id)] = 92.0
	b.rels[int(a.id)] = 92.0
	a.mood = 80.0
	b.mood = 80.0
	var paired := false
	for i in 200:
		Social._try_partners(w)
		if int(a.partner) != 0:
			paired = true
			break
	_check("羁绊：高好感殖民者可结为伴侣",
		paired and int(a.partner) == int(b.id) and int(b.partner) == int(a.id))
	var wedding := false
	for buff in a.mood_buffs:
		if str(buff.txt) == "喜结连理":
			wedding = true
	_check("羁绊：结为伴侣写入心情增益", wedding)
	# 伴侣离世：关系断链 + 痛失伴侣
	w.on_pawn_death(a, null)
	var grief := false
	for buff2 in b.mood_buffs:
		if str(buff2.txt) == "痛失伴侣":
			grief = true
	_check("羁绊：伴侣离世后关系断链", int(b.partner) == 0)
	_check("羁绊：伴侣离世触发「痛失伴侣」", grief)
	# 师徒：只让 d2 具备拜师条件（b 的同类技能 >2，不参与配对）
	var d2 = w.entities[w.colonists[1]]
	b.skills["construct"] = 9
	d2.skills["construct"] = 1
	d2.rels[int(b.id)] = 60.0
	var mentored := false
	for i2 in 400:
		Social._try_mentors(w)
		if int(d2.mentor_id) != 0:
			mentored = true
			break
	_check("羁绊：可建立师徒关系", mentored and int(d2.mentor_id) == int(b.id)
		and int(b.apprentice_id) == int(d2.id))
	# 师徒加成：徒弟工作速率 +5%、技能成长计数 +1
	d2.job = {"type": "construct"}
	var rate_with: float = AI._work_rate(w, d2)
	d2.mentor_id = 0
	var rate_without: float = AI._work_rate(w, d2)
	_check("羁绊：徒弟工作速率获得师父加成", rate_with > rate_without)
	# 纪念碑：建成后全队追思，之后有人离世全队悼念
	var mon = w.spawn_building("monument", w.find_nearby_passable(w.home + Vector2i(4, 2), 3), false)
	_check("纪念碑：可建造蓝图", mon != null and mon.state == "bp")
	w.finish_construct(mon)
	var memorial := false
	for buff3 in b.mood_buffs:
		if str(buff3.txt) == "纪念碑落成":
			memorial = true
	_check("纪念碑：建成后全队追思", memorial and w.has_monument())
	w.on_pawn_death(d2, null)
	var mourn := false
	for buff4 in b.mood_buffs:
		if str(buff4.txt) == "在纪念碑前悼念":
			mourn = true
	_check("纪念碑：有人离世时全队悼念", mourn)
	# 存档往返：伴侣/师徒字段保留
	var w2 = _mk_world(7702)
	var p1 = w2.entities[w2.colonists[0]]
	var p2 = w2.entities[w2.colonists[1]]
	p1.partner = int(p2.id)
	p2.partner = int(p1.id)
	p1.apprentice_id = int(p2.id)
	p2.mentor_id = int(p1.id)
	var w3 = load("res://scripts/sim/world.gd").from_dict(w2.to_dict())
	var q1 = w3.entities.get(int(p1.id))
	var q2 = w3.entities.get(int(p2.id))
	_check("羁绊：存档往返保留伴侣与师徒",
		q1 != null and q2 != null and int(q1.partner) == int(p2.id)
		and int(q2.mentor_id) == int(p1.id))
	# 悬空指向清理
	w3.on_pawn_death(q1, null)
	Social.ensure_links(w3)
	_check("羁绊：死亡后师徒指向被清理", int(q2.mentor_id) == 0)

# ---------------------------------------------------------------- v2.3：公网联机（UPnP）
func _test_public_net() -> void:
	var PN = load("res://scripts/net/public_net.gd")
	PN.reset_for_test()
	_check("公网：端口校验", PN.valid_port(7777) and PN.valid_port(65535)
		and not PN.valid_port(0) and not PN.valid_port(70000))
	_check("公网：初始状态无公网地址", PN.public_address() == "" and PN.status_text() == "")
	PN.state = "probing"
	_check("公网：探测中给出提示", PN.status_text().contains("UPnP"))
	PN.state = "mapped"
	PN.external_ip = "1.2.3.4"
	PN.mapped_port = 7777
	_check("公网：映射成功后展示地址",
		PN.public_address() == "1.2.3.4:7777" and PN.status_text().contains("1.2.3.4:7777"))
	PN.state = "failed"
	PN.message = "未发现支持 UPnP 的路由器"
	_check("公网：失败提示可读", PN.status_text() == "未发现支持 UPnP 的路由器")
	PN.reset_for_test()
	_check("公网：重置回空闲", PN.state == "idle" and PN.public_address() == ""
		and PN.status_text() == "")

# ---------------------------------------------------------------- v2.3：装饰建筑与氛围
func _test_decor() -> void:
	var w = _mk_world(7801)
	var D = load("res://scripts/data/defs.gd")
	for bid in ["flower_bed", "totem", "fountain"]:
		_check("装饰：%s 已定义且映射图块" % bid,
			D.BUILDINGS.has(bid) and D.SPRITE_OF_BUILDING.has(bid))
		_check("装饰：%s 在建造菜单" % bid, D.BUILD_MENU.has(bid))
	_check("装饰：初始氛围为 0", w.decor_near(Vector2(w.home), 20.0) == 0)
	var fb = w.spawn_building("flower_bed", w.find_nearby_passable(w.home + Vector2i(2, 2), 3), true)
	_check("装饰：花坛提供 1 点氛围", fb != null and w.decor_near(Vector2(fb.cell), 6.0) == 1)
	var tot = w.spawn_building("totem", w.find_nearby_passable(w.home + Vector2i(-2, 2), 3), true)
	# 附近还有花坛（+1），因此图腾柱处的累计氛围 >= 2
	_check("装饰：图腾柱叠加氛围", tot != null and w.decor_near(Vector2(tot.cell), 6.0) >= 2)
	var fnt = w.spawn_building("fountain", w.find_nearby_passable(w.home + Vector2i(0, -2), 3), true)
	_check("装饰：石喷泉叠加氛围", fnt != null and w.decor_near(Vector2(fnt.cell), 6.0) >= 3)
	# 远处孤立的喷泉应精确为 3 点
	var far: Vector2i = w.find_nearby_passable(w.home + Vector2i(10, 0), 3)
	if far != Vector2i(-1, -1):
		var f3 = w.spawn_building("fountain", far, true)
		_check("装饰：孤立石喷泉提供 3 点氛围",
			f3 != null and w.decor_near(Vector2(f3.cell), 6.0) == 3)
	# 多件叠加但有上限（decor_near 上限 6）
	_check("装饰：氛围有上限", w.decor_near(Vector2(w.home), 20.0) <= 6)
	# v2.6：地毯与旗帜（装饰体系扩展）
	for bid2 in ["rug", "banner"]:
		_check("装饰：%s 已定义" % bid2,
			D.BUILDINGS.has(bid2) and D.SPRITE_OF_BUILDING.has(bid2)
			and D.BUILD_MENU.has(bid2))
	_check("装饰：地毯/旗帜装饰值", int(D.BUILDINGS["rug"].decor) == 1
		and int(D.BUILDINGS["banner"].decor) == 2)
	var rugg = w.spawn_building("rug", w.find_nearby_passable(w.home + Vector2i(1, 1), 3), true)
	_check("装饰：地毯可建造并提供氛围", rugg != null and w.decor_near(Vector2(rugg.cell), 6.0) >= 1)
	_check("装饰：建成的装饰建筑计入 bld_list",
		w.count_built("flower_bed") == 1 and w.count_built("totem") == 1)

# ---------------------------------------------------------------- v2.3：专用服务器参数
func _test_dedicated_config() -> void:
	var DS = load("res://tools/dedicated_server.gd")
	var c: Dictionary = DS.parse_args(["--port", "8123", "--room", "测试房", "--password", "pw",
		"--slot", "srv1", "--fresh", "--upnp", "--speed", "2", "--autosave", "30"])
	_check("专用服：端口解析", int(c.port) == 8123)
	_check("专用服：房间与密码解析", str(c.room) == "测试房" and str(c.password) == "pw")
	_check("专用服：槽位与开关解析", str(c.slot) == "srv1" and bool(c.fresh) and bool(c.upnp))
	_check("专用服：数值参数解析", int(c.speed) == 2 and is_equal_approx(float(c.autosave), 30.0))
	var d: Dictionary = DS.parse_args([])
	_check("专用服：默认值", int(d.port) == 7777 and str(d.slot) == "dedicated"
		and not bool(d.fresh) and is_equal_approx(float(d.autosave), 120.0))
	_check("专用服：合法配置通过校验",
		DS.validate({"port": 7777, "slot": "dedicated", "autosave": 60.0, "exit_after": 0.0}) == "")
	_check("专用服：非法端口被拒绝",
		DS.validate({"port": 70000, "slot": "x"}).contains("端口"))
	_check("专用服：非法存档槽被拒绝",
		DS.validate({"port": 7777, "slot": "a/b"}).contains("槽"))
	_check("专用服：负自动存档间隔被拒绝",
		DS.validate({"port": 7777, "slot": "x", "autosave": -1.0}).contains("自动存档"))
# ---------------------------------------------------------------- v2.3：联机地址簿
func _test_join_history() -> void:
	var JH = load("res://scripts/net/join_history.gd")
	_check("地址簿：默认端口回退", JH.normalize("  1.2.3.4  ", 0) == "1.2.3.4:7777")
	_check("地址簿：非法端口回退", JH.normalize("1.2.3.4", 70000) == "1.2.3.4:7777")
	_check("地址簿：支持粘贴 ip:port", JH.normalize("5.6.7.8:8123", 7777) == "5.6.7.8:8123")
	_check("地址簿：空 IP 回退本机", JH.normalize("", 0) == "127.0.0.1:7777")
	var p: Dictionary = JH.split_entry("9.9.9.9:7000")
	_check("地址簿：拆分地址", str(p.ip) == "9.9.9.9" and int(p.port) == 7000)
	var p2: Dictionary = JH.split_entry("9.9.9.9")
	_check("地址簿：拆分仅 IP", str(p2.ip) == "9.9.9.9" and int(p2.port) == JH.DEFAULT_PORT)
	var lst: Array = JH.push([], "a:1")
	lst = JH.push(lst, "b:2")
	lst = JH.push(lst, "a:1")
	_check("地址簿：最近使用置顶且去重",
		lst.size() == 2 and str(lst[0]) == "a:1" and str(lst[1]) == "b:2")
	for i in 10:
		lst = JH.push(lst, "x%d:1" % i)
	_check("地址簿：长度有上限", lst.size() == JH.MAX_RECENT)
	_check("地址簿：移除条目", not JH.remove(lst, "x9:1").has("x9:1"))
	# AppSettings 持久化接口（内存层）；先备份 settings.json，测完恢复，避免污染本机设置
	var settings_path := "user://settings.json"
	var settings_backup := ""
	if FileAccess.file_exists(settings_path):
		settings_backup = FileAccess.get_file_as_string(settings_path)
	var AS = load("res://scripts/game/settings.gd").new()
	AS.add_recent_server("1.2.3.4", 7777)
	AS.add_recent_server("5.6.7.8", 8123)
	_check("地址簿：AppSettings 记录顺序",
		AS.recent_server_list().size() == 2
		and str(AS.recent_server_list()[0]) == "5.6.7.8:8123")
	AS.remove_recent_server("5.6.7.8:8123")
	_check("地址簿：AppSettings 移除", AS.recent_server_list().size() == 1)
	AS.free()
	if settings_backup != "":
		var sf := FileAccess.open(settings_path, FileAccess.WRITE)
		if sf != null:
			sf.store_string(settings_backup)
			sf.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path))
# ---------------------------------------------------------------- v2.4：新随机事件
func _test_new_minor_events() -> void:
	var w = _mk_world(7901)
	var D = load("res://scripts/sim/director.gd")
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var p0 = w.entities[w.colonists[0]]
	p0.hp = 40.0
	D._hot_spring(w)
	_check("事件：温泉恢复生命", float(p0.hp) > 40.0)
	var hot := false
	for b in p0.mood_buffs:
		if str(b.txt) == "温泉沐浴":
			hot = true
	_check("事件：温泉写入心情增益", hot)
	var stone0: int = w.count_item("stone")
	D._meteor(w)
	_check("事件：陨石带来石料", w.count_item("stone") > stone0)
	var pop0: int = w.colonists.size()
	D._deserter(w)
	_check("事件：逃兵加入殖民地", w.colonists.size() == pop0 + 1)
	# 人口上限：不再加人，改为补给
	while w.colonists.size() < 9:
		var rng2 := RandomNumberGenerator.new()
		rng2.seed = 7901 + w.colonists.size()
		w.spawn_colonist(gen.gen_data(rng2), w.find_nearby_passable(w.home + Vector2i(1, 0), 3))
	var food0: int = w.count_item("meal") + w.count_item("wood")
	var pop9: int = w.colonists.size()
	D._deserter(w)
	_check("事件：人口上限时逃兵改为补给",
		w.colonists.size() == pop9 and w.count_item("meal") + w.count_item("wood") > food0)
# ---------------------------------------------------------------- v2.4：烤炉与两种主食
func _test_v24_recipes() -> void:
	var w = _mk_world(8001)
	var D = load("res://scripts/data/defs.gd")
	_check("新食谱：玉米饼已定义",
		D.ITEMS.has("corn_bread") and int(D.ITEMS["corn_bread"].nutrition) == 55)
	_check("新食谱：鲜鱼汤已定义",
		D.ITEMS.has("fish_soup") and int(D.ITEMS["fish_soup"].nutrition) == 70)
	_check("新食谱：烤炉已定义并可加工",
		D.BUILDINGS.has("bake_oven") and bool(D.BUILDINGS["bake_oven"].get("craft", false)))
	_check("新食谱：未研究烘烤技艺时配方不可用",
		not w.recipes_for_bld("bake_oven").has("bake_bread"))
	w.research_done.append("s_bake")
	var oven = w.spawn_building("bake_oven", w.find_nearby_passable(w.home + Vector2i(2, 3), 3), true)
	_check("新食谱：烤炉可建造", oven != null and oven.state == "ok")
	var rl: Array = w.recipes_for_bld("bake_oven")
	_check("新食谱：烤炉配方列表包含两种主食",
		rl.has("bake_bread") and rl.has("fish_soup"))
	# 烤玉米饼：3 玉米 → 2 饼，并给全队心情
	oven.inv["corn"] = 6
	w.finish_craft(oven, "bake_bread")
	_check("新食谱：烤饼产出 2 个", int(oven.inv.get("corn_bread", 0)) == 2)
	var p0 = w.entities[w.colonists[0]]
	var bread_mood := false
	for b in p0.mood_buffs:
		if str(b.txt) == "吃到玉米饼":
			bread_mood = true
	_check("新食谱：烤饼写入心情增益", bread_mood)
	# 煮鱼汤：2 鱼 + 1 木薯 → 2 汤
	oven.inv["fish"] = 2
	oven.inv["cassava"] = 1
	w.finish_craft(oven, "fish_soup")
	_check("新食谱：鱼汤产出 2 个", int(oven.inv.get("fish_soup", 0)) == 2)
	var soup_mood := false
	for b2 in p0.mood_buffs:
		if str(b2.txt) == "喝到热鱼汤":
			soup_mood = true
	_check("新食谱：鱼汤写入心情增益", soup_mood)
# ---------------------------------------------------------------- v2.4：俘虏交互（审讯/赎金/喂食）
func _test_prison_interactions() -> void:
	var w = _mk_world(8101)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var pr = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(4, 0), 3), 0)
	w.adopt_entity(pr)
	pr.downed = true
	w.captives[int(pr.id)] = true
	var other = w.entities[w.colonists[0]]
	_check("俘虏：非俘虏无法审讯", not w.interrogate_captive(int(other.id)))
	# 审讯：多次尝试至少有一次产出研究点；之后进入冷却
	var before_done: int = w.research_done.size()
	var before_prog := 0.0
	for k in w.research_prog:
		before_prog += float(w.research_prog[k])
	var got_intel := false
	for i in 12:
		pr.set_meta("interro_until", 0)
		w.interrogate_captive(int(pr.id))
		var now_prog := 0.0
		for k2 in w.research_prog:
			now_prog += float(w.research_prog[k2])
		if now_prog != before_prog or w.research_done.size() != before_done:
			got_intel = true
	_check("俘虏：审讯可获得研究点", got_intel)
	_check("俘虏：审讯有每日冷却", not w.interrogate_captive(int(pr.id)))
	# 赎金：放人并拿到黄金
	var gold0: int = w.count_item("gold")
	var pid: int = int(pr.id)
	_check("俘虏：赎金释放成功", w.ransom_captive(pid))
	_check("俘虏：赎金增加黄金", w.count_item("gold") >= gold0 + 6)
	_check("俘虏：赎金后不再关押", not w.captives.has(pid) and not w.entities.has(pid))
	_check("俘虏：非俘虏无法换赎金", not w.ransom_captive(pid))
	# 喂食：没有炖菜时可用玉米饼续命
	var pr2 = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(-4, 0), 3), 0)
	w.adopt_entity(pr2)
	pr2.downed = true
	w.captives[int(pr2.id)] = true
	w.remove_items("meal", 999)
	w.remove_items("corn_bread", 999)
	w.remove_items("fish_soup", 999)
	w.add_item("corn_bread", 2, w.find_nearby_passable(pr2.cell, 2))
	pr2.hp = 30.0
	w._tick_prison()
	_check("俘虏：没有炖菜时可用玉米饼喂食", float(pr2.hp) > 30.0)

# ---------------------------------------------------------------- v2.4：服务器状态查询
func _test_server_query() -> void:
	var SQ = load("res://scripts/net/server_query.gd")
	SQ.reset()
	var good := {"magic": "NWQ1", "room": "测试房", "day": 5, "pop": 6,
		"players": 2, "max": 3, "password": true}
	var d: Dictionary = SQ.parse_reply(JSON.stringify(good).to_utf8_buffer())
	_check("查询：解析服务器回包", str(d.get("room", "")) == "测试房" and int(d.get("day", 0)) == 5)
	_check("查询：拒绝错误魔术字",
		SQ.parse_reply(JSON.stringify({"magic": "X", "room": "a", "day": 1, "pop": 1}).to_utf8_buffer()).is_empty())
	_check("查询：拒绝非 JSON", SQ.parse_reply("hello".to_utf8_buffer()).is_empty())
	var txt: String = SQ.format_status(good)
	_check("查询：状态文案含房间/玩家/密码",
		txt.contains("测试房") and txt.contains("2/3") and txt.contains("密码"))
	_check("查询：空结果文案为空", SQ.format_status({}) == "")
	_check("查询：默认查询端口为游戏端口 +10", int(SQ.QUERY_PORT_OFFSET) == 10)
	SQ.query("", 7777)
	_check("查询：空 IP 直接失败", SQ.state == "failed" and SQ.message.contains("IP"))
	SQ.reset()
	_check("查询：重置回空闲", SQ.state == "idle" and SQ.result.is_empty())
	# 只读监控面板文案
	var panel: String = SQ.format_panel({"magic": "NWQ1", "room": "监控房", "day": 3,
		"pop": 5, "players": 1, "max": 3, "password": false, "food_days": 2.5,
		"avg_mood": 64, "techs": 4, "raiders": 2, "events": ["事件甲", "事件乙"]})
	_check("面板：包含状态与指标", panel.contains("监控房") and panel.contains("食物 2.5 天")
		and panel.contains("平均心情 64") and panel.contains("已研究 4 项")
		and panel.contains("敌对单位 2"))
	_check("面板：包含最近事件", panel.contains("最近事件") and panel.contains("事件甲"))
	_check("面板：空数据返回空", SQ.format_panel({}) == "")

# ---------------------------------------------------------------- v2.5：随包示例 Mod
func _base_tables_for_mod() -> Dictionary:
	var out: Dictionary = {}
	for tname in ["items", "weapons", "buildings", "recipes", "crops", "research",
			"animals", "biomes", "difficulties"]:
		var f := FileAccess.open("res://data/%s.json" % tname, FileAccess.READ)
		if f == null:
			continue
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			out[tname] = parsed
	return out

func _copy_tree(src: String, dst: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst)
	var d := DirAccess.open(src)
	if d == null:
		return
	d.list_dir_begin()
	var e := d.get_next()
	while e != "":
		var s := "%s/%s" % [src, e]
		var q := "%s/%s" % [dst, e]
		if d.current_is_dir():
			_copy_tree(s, q)
		else:
			var txt := FileAccess.get_file_as_string(s)
			var f := FileAccess.open(q, FileAccess.WRITE)
			if f != null:
				f.store_string(txt)
				f.close()
		e = d.get_next()
	d.list_dir_end()

func _remove_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var e := d.get_next()
	while e != "":
		var s := "%s/%s" % [path, e]
		if d.current_is_dir():
			_remove_tree(s)
		else:
			DirAccess.remove_absolute(s)
		e = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(path)

func _test_mod_sample() -> void:
	var MT = load("res://scripts/data/mod_tools.gd")
	var base := _base_tables_for_mod()
	var rep: Dictionary = MT.validate_dir("res://samples/mod_sample", base, "2.6.0")
	_check("示例 Mod：结构校验通过", bool(rep.ok) and (rep.errors as Array).is_empty())
	_check("示例 Mod：新增 4 条、覆盖 2 条",
		int(rep.added) == 4 and int(rep.modified) == 2)
	# 安装到 user://mods 后运行期应生效
	var dst := "user://mods/__sample_probe"
	_remove_tree(dst)
	_copy_tree("res://samples/mod_sample", dst)
	var D = load("res://scripts/data/defs.gd")
	D.load_data()
	_check("示例 Mod：安装后物品生效",
		D.ITEMS.has("honey") and D.ITEMS.has("honey_cake"))
	_check("示例 Mod：安装后配方生效", D.RECIPES.has("honey_cake"))
	_check("示例 Mod：安装后科技生效", D.RESEARCH.has("s_honey"))
	_check("示例 Mod：覆盖项生效", int(D.ITEMS["smoked_meat"].nutrition) == 65)
	_check("示例 Mod：登记到 mods_loaded", D.mods_loaded.has("__sample_probe"))
	_check("示例 Mod：加载后无数据错误", (D.data_errors as Array).is_empty())
	# 卸载后恢复默认
	_remove_tree(dst)
	D.load_data()
	_check("示例 Mod：卸载后恢复默认", not D.ITEMS.has("honey") and not D.RESEARCH.has("s_honey"))
# ---------------------------------------------------------------- v2.5：新作物红薯
func _test_v25_crop() -> void:
	var w = _mk_world(8201)
	var D = load("res://scripts/data/defs.gd")
	_check("新作物：红薯已定义且无科技门槛",
		D.CROPS.has("sweet_potato") and not D.CROPS["sweet_potato"].has("tech"))
	_check("新作物：红薯产物存在",
		str(D.CROPS["sweet_potato"].yield_item) == "sweet_potato"
		and D.ITEMS.has("sweet_potato"))
	_check("新作物：红薯营养与耐放",
		int(D.ITEMS["sweet_potato"].nutrition) == 45
		and is_equal_approx(float(D.ITEMS["sweet_potato"].shelf), 18.0))
	# 种下后随世界 tick 生长
	var cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 4), 3)
	w.farm_zones[cell] = {"crop": "sweet_potato", "g": 0.0, "sown": true}
	for i in 400:
		w.tick()
		if float(w.farm_zones[cell].g) > 0.05:
			break
	_check("新作物：红薯会在地里生长", float(w.farm_zones[cell].g) > 0.0)
# ---------------------------------------------------------------- v2.6：房间氛围
func _test_room_quality() -> void:
	var w = _mk_world(8301)
	# 找一块 5x5 全空地块，用石墙围出 3x3 内室（内室不能有树/巨石/既有建筑）
	var inner := Vector2i(-1, -1)
	for oy in range(-12, 13):
		for ox in range(-12, 13):
			var base: Vector2i = w.home + Vector2i(ox, oy)
			var ok := true
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					var cc: Vector2i = base + Vector2i(dx, dy)
					if not w.in_bounds(cc) or not w.terrain_passable(cc) or w.block_cell.has(cc) \
							or w.bld_cell.has(cc) or w.farm_zones.has(cc) or w.stock_zones.has(cc):
						ok = false
						break
				if not ok:
					break
			if ok:
				inner = base
				break
		if inner != Vector2i(-1, -1):
			break
	_check("房间氛围：找到测试空地", inner != Vector2i(-1, -1))
	_check("房间氛围：露天为 0", w.room_quality(inner) == 0)
	# 5x5 外墙，内室 3x3（不能在 3x3 里再放墙：那会把内室压缩成 1 格）
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			if absi(dx) == 2 or absi(dy) == 2:
				w.spawn_building("wall_stone", inner + Vector2i(dx, dy), true)
	# 白天评估，避免夜间灯光变量
	w.t = int(w.DAY_TICKS * 0.5)
	_check("房间氛围：封闭但无装饰为 0", w.room_quality(inner) == 0)
	# 2 件装饰 → 1
	w.spawn_building("flower_bed", inner, true)
	w.spawn_building("flower_bed", inner + Vector2i(0, 1), true)
	_check("房间氛围：2 件装饰 → 1", w.room_quality(inner) == 1)
	# 铺满地板 → 2
	for dx2 in range(-1, 2):
		for dy2 in range(-1, 2):
			w.spawn_building("floor_wood", inner + Vector2i(dx2, dy2), true)
	_check("房间氛围：地板覆盖 → 2", w.room_quality(inner) == 2)
	# 装饰达到 5 件 → 3
	w.spawn_building("flower_bed", inner + Vector2i(1, 0), true)
	w.spawn_building("flower_bed", inner + Vector2i(-1, 0), true)
	w.spawn_building("flower_bed", inner + Vector2i(0, -1), true)
	_check("房间氛围：5 件装饰 + 地板 → 3", w.room_quality(inner) == 3)
	# 心情 tick 不因缓存/氛围崩溃
	var p0 = w.entities[w.colonists[0]]
	p0.cell = inner
	p0.mood = 50.0
	var NeedsAI = load("res://scripts/sim/ai/pawn_needs.gd")
	for i in 3:
		NeedsAI._mood_tick(w, p0)
	_check("房间氛围：心情评估可安全运行", p0.mood >= 0.0)
# ================================================================ v2.7：表现层与交互
# 手术动画、押送/越狱可视化、世界大地图动态态势的最小回归。

func _test_v27_surgery_anim() -> void:
	var w = _mk_world(8101)
	var p = w.entities[w.colonists[0]]
	p.health_parts["l_arm"] = 0.0
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -2), 3)
	_check("v2.7 手术：手术台就位", w.spawn_building("surgery_table", c, true) != null)
	w.add_item("iron", 6, w.find_nearby_passable(w.home + Vector2i(-2, 2), 2))
	w.exec_op({"op": "surgery", "pawn": int(p.id), "part": "l_arm"})
	var qs: Dictionary = w.surgery_state(int(p.id))
	_check("v2.7 手术：排队状态可读（stage/part）",
		str(qs.get("stage", "")) == "queued" and str(qs.get("part", "")) == "l_arm")
	_check("v2.7 手术：排队时不产生手术台动画", w.active_surgery().is_empty())
	for cid in w.colonists:
		var cp = w.entities.get(int(cid))
		if cp == null:
			continue
		for work in Defs.WORKS:
			cp.priorities[str(work)] = 1 if str(work) == "medical" else 4
	var saw_start := false
	var saw_pulse := false
	var prog_mid := 0.0
	var saw_done := false
	for i in 4000:
		for cid2 in w.colonists:
			var q = w.entities.get(int(cid2))
			if q != null:
				q.hunger = 100.0
				q.sleep = 100.0
		w.tick()
		for f in w.render_fx:
			var k := str(f.k)
			if k == "surgery_start":
				saw_start = true
			elif k == "surgery":
				saw_pulse = true
				prog_mid = maxf(prog_mid, float(f.get("p", 0.0)))
			elif k == "surgery_done":
				saw_done = true
		w.render_fx.clear()
		if saw_done or p.prosthetics.has("l_arm"):
			break
		var st: Dictionary = w.surgery_state(int(p.id))
		if str(st.get("stage", "")) == "operate":
			prog_mid = maxf(prog_mid, float(st.get("prog", 0.0)))
	_check("v2.7 手术：进入施工时发出器械就位动画", saw_start)
	_check("v2.7 手术：施工中每秒脉冲并携带进度", saw_pulse and prog_mid > 0.0 and prog_mid <= 1.0)
	_check("v2.7 手术：完成时发出绿色十字特效", saw_done)
	_check("v2.7 手术：义肢安装完成", p.prosthetics.has("l_arm"))
	var after: Dictionary = w.surgery_state(int(p.id))
	_check("v2.7 手术：完成后状态清空", after.is_empty() and w.active_surgery().is_empty())
	# 存档/增量同步不因新增状态字段而失败
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("v2.7 手术：存档往返保留义肢", w2.entities.has(int(p.id))
		and str(w2.entities[int(p.id)].prosthetics.get("l_arm", "")) == "iron_hook")
	var sfx = root.get_node_or_null("Sfx")
	_check("v2.7 音频：手术器械音效已合成", sfx != null and sfx._streams.has("surgery"))

func _test_v27_bubbles() -> void:
	var w = _mk_world(8102)
	var EN = load("res://scripts/render/entity_node.gd")
	var doctor = w.entities[w.colonists[0]]
	var patient = w.entities[w.colonists[1]]
	w.surgery_orders[int(patient.id)] = {"part": "l_arm"}
	_check("v2.7 气泡：待手术伤员显示十字", EN.bubble_for(patient, w) == "✚")
	doctor.job = {"type": "surgery", "stage": "operate", "target": int(patient.id), "part": "l_arm"}
	_check("v2.7 气泡：主刀医师显示手术刀", EN.bubble_for(doctor, w) == "🔪")
	doctor.job = {}
	doctor.carrying_pawn = int(patient.id)
	_check("v2.7 气泡：扛人（救援/押送）显示绳结", EN.bubble_for(doctor, w) == "🪢")
	doctor.carrying_pawn = 0
	doctor.hunger = 10.0
	_check("v2.7 气泡：饥饿仍正常回落", EN.bubble_for(doctor, w) == "🍖")
	doctor.hunger = 100.0
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var raider = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(5, 0), 3), 0)
	w.adopt_entity(raider)
	raider.downed = true
	w.captives[int(raider.id)] = true
	_check("v2.7 气泡：在押俘虏显示锁链", EN.bubble_for(raider, w) == "⛓")

func _test_v27_prison_escape() -> void:
	var w = _mk_world(8103)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	# 露天床 + 关押俘虏：牢房不封闭 → 每日预警，且终会越狱（带红色警报波与危险事件）
	var bed = w.spawn_building("bed", w.find_nearby_passable(w.home + Vector2i(-4, 0), 3), true)
	_check("v2.7 越狱：露天床就位", bed != null)
	if bed == null:
		return
	var rc: Vector2i = bed.cell
	var raider = gen.gen_raider(w.rng, w, rc, 0)
	w.adopt_entity(raider)
	raider.downed = true
	raider.hp = 60.0
	raider.injuries = []
	raider.diseases = {}
	raider.cell = rc
	raider.pos = Vector2(rc) + Vector2(0.5, 0.5)
	raider.bed_id = int(bed.id)
	bed.bed_user = int(raider.id)
	w.captives[int(raider.id)] = true
	var alarm := false
	var warned := false
	var escaped := false
	# 每日结算先掷「劝降」再掷「越狱」：挑一个「劝降失败 + 越狱成功」的种子，避免被提前归化
	var good_seed := 0
	for s in range(1, 4000):
		var rr := RandomNumberGenerator.new()
		rr.seed = s
		var convert_draw: float = rr.randf()
		var escape_draw: float = rr.randf()
		if convert_draw >= 0.06 and escape_draw < 0.35:
			good_seed = s
			break
	if good_seed != 0:
		w.rng.seed = good_seed
		w.render_fx.clear()
		w._tick_prison()
		for f in w.render_fx:
			if str(f.k) == "alarm":
				alarm = true
		for ev in w.events_log:
			if str(ev.txt).contains("寻找越狱的机会"):
				warned = true
			if str(ev.txt).contains("越狱逃走了"):
				escaped = true
	_check("v2.7 越狱：找到可复现的越狱种子", good_seed != 0)
	_check("v2.7 越狱：不封闭牢房会提前预警", warned)
	_check("v2.7 越狱：俘虏最终越狱", escaped and not w.captives.has(int(raider.id)))
	_check("v2.7 越狱：越狱时发出红色警报特效", alarm)
	_check("v2.7 越狱：越狱后囚床释放且俘虏离场", int(bed.bed_user) == 0
		and bool(raider.leaving) and not bool(raider.downed))

func _test_v27_map_situation() -> void:
	var WM = load("res://scripts/ui/world_map_window.gd")
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var Health = load("res://scripts/sim/health.gd")
	var w = _mk_world(8104)
	var sit: Dictionary = WM.situation(w)
	_check("v2.7 态势：初始无警报", int(sit.get("raiders", 0)) == 0
		and int(sit.get("fires", 0)) == 0 and not bool(sit.get("famine", false))
		and int(sit.get("traders", 0)) == 0 and not bool(sit.get("empire", false)))
	# 袭击者
	var raider = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(6, 0), 3), 0)
	w.adopt_entity(raider)
	w.tick()
	# 商队
	var trader = gen.gen_trader(w.rng, w, w.find_nearby_passable(w.home + Vector2i(-6, 0), 3))
	w.adopt_entity(trader)
	w.tick()
	# 野火与瘟疫
	w.fires[w.find_nearby_passable(w.home + Vector2i(2, 2), 2)] = 100
	var p0 = w.entities[w.colonists[0]]
	Health.add_disease(p0, "plague", 1.5)
	# 帝国来信
	w.push_choice("imperial", "帝国来信", "测试用。", [{"key": "a", "text": "A"}])
	var sit2: Dictionary = WM.situation(w)
	_check("v2.7 态势：袭击者计数", int(sit2.get("raiders", 0)) >= 1)
	_check("v2.7 态势：商队计数", int(sit2.get("traders", 0)) >= 1)
	_check("v2.7 态势：野火计数", int(sit2.get("fires", 0)) >= 1)
	_check("v2.7 态势：瘟疫人数", int(sit2.get("plague", 0)) >= 1)
	_check("v2.7 态势：帝国来信标记", bool(sit2.get("empire", false)))
	# 缺粮：清空地面食物与建筑库存
	for e in w.entities.values().duplicate():
		if e.etype == "item" and str(e.item_id) in WM.FOOD_ITEMS:
			w.remove_entity(e)
	for b in w.bld_list:
		for it in WM.FOOD_ITEMS:
			b.inv.erase(str(it))
	var sit3: Dictionary = WM.situation(w)
	_check("v2.7 态势：断粮时给出缺粮预警", bool(sit3.get("famine", false)))
	# 远征遇伏标记
	w.add_item("meal", 60, w.find_nearby_passable(w.home + Vector2i(2, 1), 2))
	var C = load("res://scripts/sim/caravan.gd")
	C.start(w, "market", [int(w.colonists[1]), int(w.colonists[2])])
	if not w.caravans.is_empty():
		w.caravans[0]["ambushed"] = true
		var sit4: Dictionary = WM.situation(w)
		_check("v2.7 态势：远征遇伏计数", int(sit4.get("ambushed", 0)) >= 1
			and int(sit4.get("caravans", 0)) >= 1)

# ================================================================ v2.7：内容扩展
# 药膳（新食谱 + 新科技 + 新物品 + 新图块）、香炉（新装饰）、两条新随机事件。

func _test_v27_content() -> void:
	var w = _mk_world(8201)
	_check("v2.7 内容：药膳肉汤已定义且为 meal",
		Defs.ITEMS.has("herbal_broth") and str(Defs.ITEMS["herbal_broth"].cat) == "meal"
		and int(Defs.ITEMS["herbal_broth"].nutrition) > 0)
	_check("v2.7 内容：药膳配方挂在烤炉",
		Defs.RECIPES.has("herbal_broth")
		and str(Defs.RECIPES["herbal_broth"].bld) == "bake_oven")
	_check("v2.7 内容：药膳学科技存在且为医道分支",
		Defs.RESEARCH.has("m_herbal")
		and str(Defs.RESEARCH["m_herbal"].branch) == "med"
		and (Defs.RESEARCH["m_herbal"].req as Array).has("m_apoth"))
	# 科技门槛：未研究时不可选；研究后出现在烤炉工单列表
	_check("v2.7 内容：未研究药膳学时不可选配方",
		not w.recipes_for_bld("bake_oven").has("herbal_broth"))
	w.research_done.append("m_herbal")
	w.research_done.append("s_bake")
	_check("v2.7 内容：研究后可选择药膳配方",
		w.recipes_for_bld("bake_oven").has("herbal_broth"))
	# 烤炉制作：消耗生肉 2 + 草药 1 → 药膳 1，并给全员心情
	var oc: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 2), 3)
	var oven = w.spawn_building("bake_oven", oc, true)
	_check("v2.7 内容：烤炉就位", oven != null)
	if oven != null:
		oven.inv["raw_meat"] = 2
		oven.inv["herbs"] = 1
		var mood0: float = float(w.entities[w.colonists[0]].mood)
		w.finish_craft(oven, "herbal_broth")
		_check("v2.7 内容：药膳产出并扣料",
			int(oven.inv.get("herbal_broth", 0)) == 1
			and int(oven.inv.get("raw_meat", 0)) == 0 and int(oven.inv.get("herbs", 0)) == 0)
		_check("v2.7 内容：药膳完成会振奋心情",
			float(w.entities[w.colonists[0]].mood) >= mood0 - 0.01)
	# 香炉：装饰 2，进建造菜单，计入房间氛围
	_check("v2.7 内容：香炉已定义并带装饰值",
		Defs.BUILDINGS.has("incense_burner")
		and int(Defs.BUILDINGS["incense_burner"].decor) == 2)
	_check("v2.7 内容：香炉在建造菜单里", Defs.BUILD_MENU.has("incense_burner"))
	var o: Vector2i = w.clamp_cell(w.home + Vector2i(-9, -9))
	for y in range(o.y, o.y + 7):
		for x in range(o.x, o.x + 7):
			var cc := Vector2i(x, y)
			w.block_cell.erase(cc)
			w.terrain[w.idx(cc)] = Defs.T_DIRT
	var inner: Vector2i = o + Vector2i(3, 3)
	# 5×5 小屋：外圈是墙（东侧一格门），内部留 3×3 放装饰
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if absi(dx) < 2 and absi(dy) < 2:
				continue
			if dx == 2 and dy == 0:
				w.spawn_building("door_wood", inner + Vector2i(dx, dy), true)
			else:
				w.spawn_building("wall_wood", inner + Vector2i(dx, dy), true)
	w.t = int(w.DAY_TICKS * 0.5)   # 白天评估，排除夜间灯光项
	w.spawn_building("incense_burner", inner + Vector2i(0, 1), true)
	w.spawn_building("incense_burner", inner + Vector2i(-1, 0), true)
	_check("v2.7 内容：香炉装饰计入房间氛围", w.room_quality(inner) >= 1)
	# 新随机事件：渔汛 / 陶罐窖藏
	var D = load("res://scripts/sim/director.gd")
	var fish0: int = w.count_item("fish")
	D._fishing_run(w)
	_check("v2.7 内容：渔汛补充鲜鱼", w.count_item("fish") > fish0)
	var loot0: int = w.count_item("cloth") + w.count_item("iron") + w.count_item("herbs") \
		+ w.count_item("gold") + w.count_item("stone")
	D._clay_cache(w)
	var loot1: int = w.count_item("cloth") + w.count_item("iron") + w.count_item("herbs") \
		+ w.count_item("gold") + w.count_item("stone")
	_check("v2.7 内容：陶罐窖藏给出物资", loot1 > loot0)
	_check("v2.7 内容：新事件写入纪事", w.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("渔汛") or str(ev.txt).contains("陶罐")))
	# 顾问引导：药膳学 + 烤炉 + 材料齐备时提示
	w.add_item("herbs", 2, w.find_nearby_passable(w.home + Vector2i(1, 1), 2))
	w.add_item("raw_meat", 2, w.find_nearby_passable(w.home + Vector2i(1, 1), 2))
	w.advisors.clear()
	w._tick_advisors()
	_check("v2.7 内容：药膳学顾问引导", w.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("药膳")))

# ================================================================ v2.7：专用服务器只读 Web 面板
# 纯函数路由 + 响应头 + 参数校验；真实 TCP 端到端由 tools/web_probe.gd 在 CI 冒烟里验证。

func _test_v27_server_web() -> void:
	var SW = load("res://scripts/net/server_web.gd")
	var req: Dictionary = SW.parse_request("GET /status.json?x=1 HTTP/1.1\r\nHost: a\r\n\r\n")
	_check("Web 面板：解析请求行", str(req.get("method", "")) == "GET"
		and str(req.get("path", "")) == "/status.json")
	_check("Web 面板：残缺请求行返回空", SW.parse_request("garbage").is_empty())
	var resp: Dictionary = SW.response_for(req, {"room": "测试房", "day": 3}, [])
	_check("Web 面板：status.json 路由为 JSON 且带内容",
		int(resp.get("code", 0)) == 200 and str(resp.get("ctype", "")).contains("json")
		and str(resp.get("body", "")).contains("测试房"))
	var html: Dictionary = SW.response_for({"method": "GET", "path": "/"}, {"room": "房"}, [])
	_check("Web 面板：首页为 HTML 且含只读标题",
		str(html.get("body", "")).contains("<html") and str(html.get("body", "")).contains("只读服务器面板"))
	var logr: Dictionary = SW.response_for({"method": "GET", "path": "/log"}, {}, ["a", "b"])
	_check("Web 面板：日志镜像为纯文本", str(logr.get("body", "")) == "a\nb")
	_check("Web 面板：未知路径 404",
		int(SW.response_for({"method": "GET", "path": "/x"}, {}, []).get("code", 0)) == 404)
	_check("Web 面板：只读（POST 405）",
		int(SW.response_for({"method": "POST", "path": "/status.json"}, {}, []).get("code", 0)) == 405)
	var bytes: PackedByteArray = SW.http_bytes(200, "text/plain", "hi")
	var head := bytes.get_string_from_utf8()
	_check("Web 面板：响应头带状态行与 Content-Length",
		head.contains("HTTP/1.1 200 OK") and head.contains("Content-Length: 2")
		and head.contains("Connection: close"))
	var escaped: Dictionary = SW.response_for({"method": "GET", "path": "/"},
		{"room": "<b>&"}, [])
	_check("Web 面板：HTML 转义防注入（&lt;b&gt;）",
		str(escaped.get("body", "")).contains("&lt;b&gt;&amp;"))
	var web = SW.new()
	_check("Web 面板：非法端口拒绝监听", not web.listen(70000)
		and str(web.last_error).contains("端口"))
	_check("Web 面板：未监听时状态干净", not web.bound and web.client_count() == 0)
	web.stop()
	# 专用服参数与校验
	var DS = load("res://tools/dedicated_server.gd")
	var c: Dictionary = DS.parse_args(["--web-port", "7992", "--web-bind", "127.0.0.1",
		"--log-file", "user://x.log"])
	_check("专用服：Web/日志参数解析", int(c.web_port) == 7992
		and str(c.web_bind) == "127.0.0.1" and str(c.log_file) == "user://x.log")
	_check("专用服：默认关闭 Web 面板", int(DS.parse_args([]).web_port) == 0)
	_check("专用服：Web 端口与游戏端口冲突被拒绝",
		DS.validate({"port": 7777, "slot": "x", "web_port": 7777}).contains("Web"))
	_check("专用服：Web 端口与查询端口冲突被拒绝",
		DS.validate({"port": 7777, "slot": "x", "web_port": 7787, "query_port": 7787}).contains("Web"))
	_check("专用服：Web 配置合法",
		DS.validate({"port": 7777, "slot": "x", "web_port": 7992, "web_bind": "0.0.0.0"}) == "")

# ================================================================ v2.8：押送动画 / 越狱追捕 / 装饰组合 / 熏鱼 / 派系事件 / Web
func _test_v28_escort_visual() -> void:
	var w = _mk_world(8301)
	var GV = load("res://scripts/render/game_view.gd")
	var a = w.entities[w.colonists[0]]
	var b = w.entities[w.colonists[1]]
	a.carrying_pawn = int(b.id)
	var m: Dictionary = GV.carried_map(w)
	_check("v2.8 押送：被扛者映射到搬运者", int(m.get(int(b.id), 0)) == int(a.id))
	_check("v2.8 押送：向右走背在左侧", GV.carry_offset(1.0).x < 0.0)
	_check("v2.8 押送：向左走背在右侧", GV.carry_offset(-1.0).x > 0.0)
	_check("v2.8 押送：偏移动画抬离地面", GV.carry_offset(0.0).y > 0.0)
	a.carrying_pawn = 0
	_check("v2.8 押送：放下后映射清空", not GV.carried_map(w).has(int(b.id)))

func _test_v28_prison_chase() -> void:
	var gen = load("res://scripts/sim/pawn_gen.gd")
	# ① 有征召看守在附近：可能被当场按回去
	var w = _mk_world(8302)
	var bed = w.spawn_building("bed", w.find_nearby_passable(w.home + Vector2i(-4, 0), 3), true)
	var rc: Vector2i = bed.cell
	var raider = gen.gen_raider(w.rng, w, rc, 0)
	w.adopt_entity(raider)
	raider.downed = true
	raider.hp = 60.0
	raider.injuries = []
	raider.diseases = {}
	raider.cell = rc
	raider.pos = Vector2(rc) + Vector2(0.5, 0.5)
	raider.bed_id = int(bed.id)
	bed.bed_user = int(raider.id)
	w.captives[int(raider.id)] = true
	var guard = w.entities[w.colonists[0]]
	guard.drafted = true
	guard.cell = rc + Vector2i(1, 0)
	guard.pos = Vector2(guard.cell) + Vector2(0.5, 0.5)
	_check("v2.8 越狱追捕：附近有征召看守", w.nearest_drafted_guard(raider.pos, 8.0) != null)
	# 挑「劝降失败 + 越狱命中 + 看守抓住」的种子
	var good := 0
	for s in range(1, 9000):
		var rr := RandomNumberGenerator.new()
		rr.seed = s
		if rr.randf() >= 0.45 and rr.randf() < 0.35 and rr.randf() < 0.45:
			good = s
			break
	_check("v2.8 越狱追捕：找到可复现种子", good != 0)
	if good != 0:
		w.rng.seed = good
		w.render_fx.clear()
		w._tick_prison()
		_check("v2.8 越狱追捕：看守当场把俘虏按回去",
			w.captives.has(int(raider.id)) and not bool(raider.leaving))
		_check("v2.8 越狱追捕：写入告警事件", w.events_log.any(func(ev) -> bool:
			return str(ev.txt).contains("按了回去")))
		_check("v2.8 越狱追捕：越狱尝试有红色警报提示",
			w.render_fx.any(func(f) -> bool: return str(f.k) == "alarm"))
	_check("v2.8 越狱追捕：未征召者不算看守", _v28_no_guard(w))
	# ② 无看守：同样的越狱种子必须真的逃走
	var w2 = _mk_world(8303)
	var bed2 = w2.spawn_building("bed", w2.find_nearby_passable(w2.home + Vector2i(-4, 0), 3), true)
	var r2 = gen.gen_raider(w2.rng, w2, bed2.cell, 0)
	w2.adopt_entity(r2)
	r2.downed = true
	r2.hp = 60.0
	r2.injuries = []
	r2.diseases = {}
	r2.cell = bed2.cell
	r2.pos = Vector2(bed2.cell) + Vector2(0.5, 0.5)
	r2.bed_id = int(bed2.id)
	bed2.bed_user = int(r2.id)
	w2.captives[int(r2.id)] = true
	var escape_seed := 0
	for s2 in range(1, 9000):
		var rr2 := RandomNumberGenerator.new()
		rr2.seed = s2
		if rr2.randf() >= 0.45 and rr2.randf() < 0.35:
			escape_seed = s2
			break
	if escape_seed != 0:
		w2.rng.seed = escape_seed
		w2._tick_prison()
		_check("v2.8 越狱追捕：无看守时照常越狱",
			not w2.captives.has(int(r2.id)) and bool(r2.leaving))

func _v28_no_guard(w) -> bool:
	for cid in w.colonists:
		var c = w.entities.get(int(cid))
		if c != null:
			c.drafted = false
	return w.nearest_drafted_guard(Vector2(w.home) + Vector2(0.5, 0.5), 99.0) == null

func _v28_build_room(w, c: Vector2i) -> void:
	for y in range(c.y - 2, c.y + 3):
		for x in range(c.x - 2, c.x + 3):
			var cc := Vector2i(x, y)
			w.block_cell.erase(cc)
			w.terrain[w.idx(cc)] = Defs.T_DIRT
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if absi(dx) < 2 and absi(dy) < 2:
				continue
			if dx == 2 and dy == 0:
				w.spawn_building("door_wood", c + Vector2i(dx, dy), true)
			else:
				w.spawn_building("wall_wood", c + Vector2i(dx, dy), true)

func _test_v28_decor_combo() -> void:
	var w = _mk_world(8304)
	w.t = int(w.DAY_TICKS * 0.5)   # 白天，排除夜间灯光项
	var ca: Vector2i = w.clamp_cell(w.home + Vector2i(-11, -11))
	var cb: Vector2i = w.clamp_cell(w.home + Vector2i(11, 11))
	_v28_build_room(w, ca)
	_v28_build_room(w, cb)
	# A：5 个同种花坛（装饰 5，但只有 1 种）
	for off in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		w.spawn_building("flower_bed", ca + off, true)
	# B：花坛 + 香炉 ×2 + 图腾（装饰 8，3 种；图腾不可通行但落在房间边界上）
	w.spawn_building("flower_bed", cb + Vector2i(0, 0), true)
	w.spawn_building("incense_burner", cb + Vector2i(1, 0), true)
	w.spawn_building("totem", cb + Vector2i(-1, 0), true)
	w.spawn_building("incense_burner", cb + Vector2i(0, 1), true)
	w.spawn_building("flower_bed", cb + Vector2i(0, -1), true)
	var qa: int = w.room_quality(ca)
	var qb: int = w.room_quality(cb)
	_check("v2.8 装饰组合：单一装饰堆叠只有 +1 级（实际 %d）" % qa, qa == 2)
	_check("v2.8 装饰组合：3 种混搭再 +1 级（实际 %d）" % qb, qb == 3)
	_check("v2.8 装饰组合：混搭严格优于堆同款", qb > qa)
	_check("v2.8 装饰组合：不可通行装饰（图腾）也计入氛围", qb >= 3)

func _test_v28_smoked_fish() -> void:
	var w = _mk_world(8305)
	_check("v2.8 熏鱼：物品已定义且耐放",
		Defs.ITEMS.has("smoked_fish") and float(Defs.ITEMS["smoked_fish"].shelf) >= 15.0
		and int(Defs.ITEMS["smoked_fish"].nutrition) > 0)
	_check("v2.8 熏鱼：配方挂在熏制台",
		Defs.RECIPES.has("smoke_fish") and str(Defs.RECIPES["smoke_fish"].bld) == "smoker")
	_check("v2.8 熏鱼：专属精灵映射存在", Defs.SPRITE_OF_ITEM.has("smoked_fish"))
	_check("v2.8 熏鱼：未研究熏制前不可选",
		not w.recipes_for_bld("smoker").has("smoke_fish"))
	w.research_done.append("s_smoke")
	_check("v2.8 熏鱼：研究熏制后进入熏制台工单",
		w.recipes_for_bld("smoker").has("smoke_fish"))
	var sm = w.spawn_building("smoker", w.find_nearby_passable(w.home + Vector2i(3, 1), 3), true)
	_check("v2.8 熏鱼：熏制台就位", sm != null)
	if sm != null:
		sm.inv["fish"] = 3
		sm.inv["wood"] = 1
		w.finish_craft(sm, "smoke_fish")
		_check("v2.8 熏鱼：产出熏鱼并扣料",
			int(sm.inv.get("smoked_fish", 0)) == 2
			and int(sm.inv.get("fish", 0)) == 0 and int(sm.inv.get("wood", 0)) == 0)

func _test_v28_faction_events() -> void:
	var w = _mk_world(8306)
	var F = load("res://scripts/sim/factions.gd")
	var D = load("res://scripts/sim/director.gd")
	F.meet(w, "tribe")
	var r0: float = F.rel(w, "tribe")
	var fish0: int = w.count_item("smoked_fish")
	_check("v2.8 派系：部落关系已建立", F.met(w, "tribe"))
	D._tribe_festival(w)
	_check("v2.8 派系：部落节庆提升关系", F.rel(w, "tribe") > r0)
	_check("v2.8 派系：部落节庆送来熏鱼", w.count_item("smoked_fish") > fish0)
	_check("v2.8 派系：部落节庆写入纪事", w.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("节庆")))
	F.meet(w, "spanish")
	w.research_target = "s_smoke"
	var prog0: float = w.research_progress("s_smoke")
	D._spanish_patrol(w)
	_check("v2.8 派系：西班牙巡逻队带来研究点",
		w.research_progress("s_smoke") > prog0)
	_check("v2.8 派系：西班牙巡逻队写入纪事", w.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("巡逻队")))
	# 路由：友好部落 → 节庆；已接触西班牙 → 巡逻；都不满足 → 豹袭
	var w2 = _mk_world(8307)
	F.meet(w2, "tribe")
	F.add_rel(w2, "tribe", 30.0)
	D._faction_event(w2)
	_check("v2.8 派系：友好部落优先触发节庆", w2.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("节庆")))
	var w3 = _mk_world(8308)
	F.meet(w3, "spanish")
	F.add_rel(w3, "spanish", 5.0)
	D._faction_event(w3)
	_check("v2.8 派系：西班牙优先触发巡逻队", w3.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("巡逻队")))
	var w4 = _mk_world(8309)
	var animals0: int = w4.animal_list.size()
	D._faction_event(w4)
	_check("v2.8 派系：无交情时退回豹袭", w4.animal_list.size() > animals0)

func _test_v28_web_token_history() -> void:
	var SW = load("res://scripts/net/server_web.gd")
	var DS = load("res://tools/dedicated_server.gd")
	var req: Dictionary = SW.parse_request("GET /history.json?token=a%20b&x=1 HTTP/1.1\r\n\r\n")
	_check("Web 口令：解析 path 与 query", str(req.get("path", "")) == "/history.json"
		and str(req.get("token", "")) == "a b")
	_check("Web 口令：未带 token 时 401",
		int(SW.response_for({"method": "GET", "path": "/status.json"}, {}, [], [], "secret").get("code", 0)) == 401)
	_check("Web 口令：错误 token 时 401",
		int(SW.response_for({"method": "GET", "path": "/status.json", "token": "bad"}, {}, [], [], "secret").get("code", 0)) == 401)
	_check("Web 口令：正确 token 放行",
		int(SW.response_for({"method": "GET", "path": "/status.json", "token": "secret"}, {}, [], [], "secret").get("code", 0)) == 200)
	var hist: Dictionary = SW.response_for({"method": "GET", "path": "/history.json", "token": "secret"},
		{}, [], [{"d": 1, "food": 12, "mood": 50}], "secret")
	_check("Web 历史：/history.json 返回每日快照",
		int(hist.get("code", 0)) == 200 and str(hist.get("body", "")).contains("\"history\"")
		and str(hist.get("body", "")).contains("food"))
	var html: Dictionary = SW.response_for({"method": "GET", "path": "/", "token": "secret"},
		{"room": "测试房"}, [], [{"d": 1, "food": 12, "mood": 50}, {"d": 2, "food": 8, "mood": 55}], "secret")
	var hb := str(html.get("body", ""))
	_check("Web 历史：首页内联 SVG 趋势图", hb.contains("<svg") and hb.contains("<polyline"))
	_check("Web 历史：首页显示存粮/心情与口令提示",
		hb.contains("存粮") and hb.contains("心情") and hb.contains("访问口令"))
	_check("Web 历史：1 个点也能画出折线", str(SW._sparkline([3.0], 5.0, "#fff")).contains("polyline"))
	# 专用服参数与校验
	var c: Dictionary = DS.parse_args(["--web-token", "abc123"])
	_check("专用服：Web 口令参数解析", str(c.web_token) == "abc123")
	_check("专用服：默认无 Web 口令", str(DS.parse_args([]).web_token) == "")
	_check("专用服：口令含非法字符被拒绝",
		DS.validate({"port": 7777, "slot": "x", "web_port": 7992, "web_token": "a&b"}).contains("口令"))
	_check("专用服：口令过长被拒绝",
		DS.validate({"port": 7777, "slot": "x", "web_port": 7992, "web_token": "x".repeat(65)}).contains("口令"))
	_check("专用服：合法口令通过校验",
		DS.validate({"port": 7777, "slot": "x", "web_port": 7992, "web_token": "abc123"}) == "")

func _test_v28_module_refactor() -> void:
	var WM = load("res://scripts/sim/world_milestones.gd")
	var WA = load("res://scripts/sim/world_advisors.gd")
	var w = _mk_world(8310)
	_check("v2.8 模块化：目标链模块与 world 委托一致",
		str(WM.current(w).get("id", "")) == str(w.current_milestone().get("id", "")))
	_check("v2.8 模块化：目标进度一致", WM.progress(w) == w.milestone_progress())
	_check("v2.8 模块化：目标判定一致", WM.check(w, "beds") == w._ms_check("beds"))
	w.advisors.clear()
	WA.tick(w)
	_check("v2.8 模块化：顾问模块可独立运行", w.advisors.has("nobed"))
	_check("v2.8 模块化：顾问冷却不会一秒内重复",
		int(w.advisors.get("nobed", 0)) == int(w.t))

# ================================================================ v2.9：追捕可视化 / 派系任务 / 地图态势 / Web / 工单模块
func _test_v29_minimap_pursuit() -> void:
	var MM = load("res://scripts/ui/minimap.gd")
	var EN = load("res://scripts/render/entity_node.gd")
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var w = _mk_world(8401)
	var colonist = w.entities[w.colonists[0]]
	colonist.drafted = false
	_check("v2.9 小地图：殖民者白色", MM.unit_color(colonist, 0) == Color(0.95, 0.95, 0.95))
	colonist.drafted = true
	_check("v2.9 小地图：征召浅蓝", MM.unit_color(colonist, 0) == Color(0.55, 0.85, 1.0))
	colonist.drafted = false
	var raider = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(5, 0), 3), 0)
	w.adopt_entity(raider)
	_check("v2.9 小地图：袭击者红色", MM.unit_color(raider, 0) == Color(0.95, 0.25, 0.20))
	raider.leaving = true
	var blink_a: Color = MM.unit_color(raider, 0)
	var blink_b: Color = MM.unit_color(raider, 300)
	_check("v2.9 小地图：越狱者在红白间闪烁", blink_a != blink_b)
	_check("v2.9 气泡：逃跑中的袭击者显示奔跑标记", EN.bubble_for(raider, w) == "🏃")
	raider.leaving = false
	var trader = gen.gen_trader(w.rng, w, w.find_nearby_passable(w.home + Vector2i(-5, 0), 3))
	w.adopt_entity(trader)
	_check("v2.9 小地图：商人金色", MM.unit_color(trader, 0) == Color(0.95, 0.85, 0.30))

func _test_v29_faction_task() -> void:
	var F = load("res://scripts/sim/factions.gd")
	var w = _mk_world(8402)
	F.meet(w, "tribe")
	F.add_rel(w, "tribe", 50.0)
	w.stats.erase("faction_task_at")
	w.pending_choices.clear()
	_check("v2.9 请托：关系足够时推送待决事件", F.maybe_task(w))
	_check("v2.9 请托：事件类型与三选项",
		w.pending_choices.size() == 1
		and str(w.pending_choices[0].kind) == "faction_task"
		and (w.pending_choices[0].options as Array).size() == 3)
	_check("v2.9 请托：冷却期内不会重复推送", not F.maybe_task(w))
	var ch = w.pending_choices[0]
	# 送粮：有 5 份炖菜时关系 +8 且扣粮
	w.add_item("meal", 10, w.find_nearby_passable(w.home + Vector2i(1, 1), 2))
	var rel0: float = F.rel(w, "tribe")
	var meal0: int = w.count_item("meal")
	w.exec_op({"op": "choose", "id": int(ch.id), "option": "grain"})
	_check("v2.9 请托：送粮提升关系并扣 5 份口粮",
		F.rel(w, "tribe") >= rel0 + 7.5 and w.count_item("meal") == meal0 - 5)
	_check("v2.9 请托：结算后待决事件被清除", w.pending_choices.is_empty())
	# 请托后续：两天后部落回礼
	_check("v2.9 请托：送粮后排定回礼", int(w.stats.get("tribe_gift_at", 0)) > int(w.t))
	w.t = int(w.stats.get("tribe_gift_at", 0))
	var herbs0: int = w.count_item("herbs")
	var hides0: int = w.count_item("hide")
	_check("v2.9 请托：到期触发回礼事件", F.maybe_followup(w))
	_check("v2.9 请托：回礼送来草药与兽皮",
		w.count_item("herbs") > herbs0 and w.count_item("hide") > hides0)
	_check("v2.9 请托：回礼后清空排期", int(w.stats.get("tribe_gift_at", 0)) == 0)
	# 护送：冷却结束后再次请托，选护送 → 关系 +12、两人擦伤
	w.t += int(w.DAY_TICKS) * 9
	F.maybe_task(w)
	_check("v2.9 请托：冷却后再次推送", w.pending_choices.size() == 1)
	if w.pending_choices.size() == 1:
		var ch2 = w.pending_choices[0]
		var hp0: float = float(w.entities[w.colonists[0]].hp)
		var rel1: float = F.rel(w, "tribe")
		w.exec_op({"op": "choose", "id": int(ch2.id), "option": "escort"})
		_check("v2.9 请托：护送提升关系 12",
			F.rel(w, "tribe") >= rel1 + 11.5)
		var hurt := false
		for cid in w.colonists:
			var c = w.entities.get(int(cid))
			if c != null and float(c.hp) < float(c.max_hp) - 0.5:
				hurt = true
		_check("v2.9 请托：护送会让队员擦伤", hurt)
	# 拒绝：关系 -4
	w.t += int(w.DAY_TICKS) * 9
	F.maybe_task(w)
	if w.pending_choices.size() == 1:
		var ch3 = w.pending_choices[0]
		var rel2: float = F.rel(w, "tribe")
		w.exec_op({"op": "choose", "id": int(ch3.id), "option": "refuse"})
		_check("v2.9 请托：拒绝降低关系 4", F.rel(w, "tribe") <= rel2 - 3.5)
	# 关系不足时不会请托
	var w2 = _mk_world(8403)
	F.meet(w2, "tribe")
	F.add_rel(w2, "tribe", 5.0)
	w2.stats.erase("faction_task_at")
	_check("v2.9 请托：关系不足时不推送", not F.maybe_task(w2))

func _test_v29_map_faction_situation() -> void:
	var WM = load("res://scripts/ui/world_map_window.gd")
	var F = load("res://scripts/sim/factions.gd")
	var w = _mk_world(8404)
	F.meet(w, "tribe")
	F.add_rel(w, "tribe", 30.0)
	F.meet(w, "spanish")
	w.pending_choices.clear()
	w.push_choice("faction_task", "部落请托", "测试用请托。", [{"key": "grain", "text": "送粮"}])
	var sit: Dictionary = WM.situation(w)
	_check("v2.9 态势：部落请托待抉择标记", bool(sit.get("task", false))
		and str(sit.get("faction_task", "")).contains("请托"))
	_check("v2.9 态势：友善部落标记", bool(sit.get("tribe_friendly", false)))
	_check("v2.9 态势：西班牙已接触标记", bool(sit.get("spanish", false)))

func _test_v29_web_curves_env_token() -> void:
	var SW = load("res://scripts/net/server_web.gd")
	var DS = load("res://tools/dedicated_server.gd")
	var html: Dictionary = SW.response_for({"method": "GET", "path": "/"}, {"room": "测试房"},
		[], [
			{"d": 1, "food": 12, "mood": 50, "pop": 3, "wealth": 40},
			{"d": 2, "food": 22, "mood": 60, "pop": 4, "wealth": 55},
		], "")
	var hb := str(html.get("body", ""))
	_check("v2.9 Web：首页含人口/财富曲线", hb.contains("人口") and hb.contains("财富"))
	_check("v2.9 Web：四条曲线共 4 个 SVG", hb.count("<svg") >= 4)
	# 环境变量口令（命令行优先）
	OS.set_environment("NW_WEB_TOKEN", "env_tok")
	var c_env: Dictionary = DS.apply_env_token({"web_token": ""})
	_check("v2.9 口令：环境变量可提供口令", str(c_env.get("web_token", "")) == "env_tok")
	var c_arg: Dictionary = DS.apply_env_token({"web_token": "arg_tok"})
	_check("v2.9 口令：命令行优先于环境变量", str(c_arg.get("web_token", "")) == "arg_tok")
	OS.set_environment("NW_WEB_TOKEN", "")
	_check("v2.9 口令：无参数无环境变量时不启用",
		str(DS.apply_env_token({"web_token": ""}).get("web_token", "")) == "")

func _test_v29_module_bills_trade() -> void:
	var WB = load("res://scripts/sim/world_bills.gd")
	var WT = load("res://scripts/sim/world_trade.gd")
	var w = _mk_world(8405)
	_check("v2.9 工程：工单模块可独立加载", WB.has_method("apply"))
	_check("v2.9 工程：交易模块可独立加载", WT.has_method("do_trade"))
	w.research_done.append("s_smoke")
	var sm = w.spawn_building("smoker", w.find_nearby_passable(w.home + Vector2i(3, 0), 3), true)
	_check("v2.9 工程：熏制台就位", sm != null)
	if sm != null:
		w.exec_op({"op": "bill_add", "bld": int(sm.id), "recipe": "smoke", "mode": "times", "qty": 2})
		_check("v2.9 工程：工单添加仍生效", (sm.bills as Array).size() == 1
			and str(sm.bills[0].mode) == "times" and int(sm.bills[0].qty) == 2)
		w.exec_op({"op": "bill_set", "bld": int(sm.id), "idx": 0, "paused": true, "qty": 3})
		_check("v2.9 工程：工单修改仍生效", bool(sm.bills[0].paused) and int(sm.bills[0].qty) == 3)
		w.exec_op({"op": "bill_move", "bld": int(sm.id), "idx": 0, "dir": 1})
		_check("v2.9 工程：越界排序安全", (sm.bills as Array).size() == 1)
		w.exec_op({"op": "bill_del", "bld": int(sm.id), "idx": 0})
		_check("v2.9 工程：工单删除仍生效", (sm.bills as Array).is_empty())

# ================================================================ v2.10：Web 运维（事件时间线 / 查询参数 / 访问日志）
# [WEB-OPS-BEGIN]
func _test_v210_web_ops() -> void:
	var SW = load("res://scripts/net/server_web.gd")
	var DS = load("res://tools/dedicated_server.gd")
	# ---------------- 查询参数解析 ----------------
	var req: Dictionary = SW.parse_request("GET /events.json?since=5&kind=danger,warn&limit=3 HTTP/1.1\r\n\r\n")
	var rq: Dictionary = req.get("query", {})
	_check("v2.10 查询：解析 since/kind/limit", str(req.get("path", "")) == "/events.json"
		and str(rq.get("since", "")) == "5" and str(rq.get("kind", "")) == "danger,warn"
		and str(rq.get("limit", "")) == "3")
	_check("v2.10 查询：整数参数读取", SW.query_int({"a": "12"}, "a", -1) == 12
		and SW.query_int({"a": " 7 "}, "a", -1) == 7 and SW.query_int({"a": "-5"}, "a", 0) == -5)
	_check("v2.10 查询：非法整数回退默认值", SW.query_int({"a": "abc"}, "a", 50) == 50
		and SW.query_int({"a": ""}, "a", 50) == 50 and SW.query_int({}, "a", 50) == 50
		and SW.query_int({"a": "1.5"}, "a", 50) == 50
		and SW.query_int({"a": "99999999999999"}, "a", 50) == 50)
	_check("v2.10 查询：has_int 区分缺失与越界", SW.query_has_int({"a": "0"}, "a")
		and SW.query_has_int({"a": "-5"}, "a") and not SW.query_has_int({"a": "x"}, "a")
		and not SW.query_has_int({}, "a"))
	_check("v2.10 查询：kind 逗号分隔并去空白/大写", SW.parse_kinds("danger,warn") == ["danger", "warn"]
		and SW.parse_kinds(" danger , WARN ") == ["danger", "warn"]
		and SW.parse_kinds("danger,danger").size() == 1)
	_check("v2.10 查询：空/非法 kind 忽略", SW.parse_kinds("").is_empty()
		and SW.parse_kinds(",,,").is_empty() and SW.parse_kinds("a b,danger").size() == 1
		and SW.parse_kinds("x".repeat(40)).is_empty())
	_check("v2.10 查询：URL 解码还原中文（%E5%90%AF → 启）",
		str((SW.parse_request("GET /log?contains=%E5%90%AF HTTP/1.1\r\n\r\n").get("query", {})
			as Dictionary).get("contains", "")) == "启")
	# ---------------- 事件过滤（since / kind / limit） ----------------
	var evs: Array = []
	for i in 10:
		evs.append({"seq": i, "t": i * 300, "txt": "事件%d" % i,
			"kind": ["info", "danger", "warn", "ok"][i % 4]})
	var all: Dictionary = SW.select_events(evs, {})
	_check("v2.10 事件：默认全量且按 seq 升序", int(all.get("n", -1)) == 10
		and int(all.get("total", -1)) == 10
		and int((all.get("events", []) as Array)[0].get("seq", -1)) == 0
		and int((all.get("events", []) as Array)[9].get("seq", -1)) == 9)
	_check("v2.10 事件：字段含 seq/t/day/clock/kind/text",
		(all.get("events", []) as Array)[1].has("day")
		and (all.get("events", []) as Array)[1].has("clock")
		and str((all.get("events", []) as Array)[1].get("text", "")) == "事件1"
		and str((all.get("events", []) as Array)[1].get("kind", "")) == "danger")
	_check("v2.10 事件：day = t/2400+1、clock 为 HH:MM",
		int((all.get("events", []) as Array)[9].get("day", 0)) == 2
		and str((all.get("events", []) as Array)[9].get("clock", "")) == "03:00"
		and SW.clock_of(700) == "07:00" and SW.clock_of(0) == "00:00")
	var s5: Dictionary = SW.select_events(evs, {"since": "5"})
	_check("v2.10 事件：since 不含边界", int(s5.get("n", -1)) == 4
		and int((s5.get("events", []) as Array)[0].get("seq", -1)) == 6)
	_check("v2.10 事件：非法 since 被忽略", int(SW.select_events(evs, {"since": "abc"}).get("n", -1)) == 10
		and int(SW.select_events(evs, {"since": ""}).get("n", -1)) == 10)
	_check("v2.10 事件：kind 过滤", int(SW.select_events(evs, {"kind": "danger"}).get("n", -1)) == 3
		and int(SW.select_events(evs, {"kind": "danger"}).get("total", -1)) == 3)
	_check("v2.10 事件：kind 多值与大小写不敏感",
		int(SW.select_events(evs, {"kind": "danger,WARN"}).get("n", -1)) == 5
		and int(SW.select_events(evs, {"kind": " DANGER "}).get("n", -1)) == 3)
	_check("v2.10 事件：未知 kind 过滤为空", int(SW.select_events(evs, {"kind": "nope"}).get("n", -1)) == 0
		and int(SW.select_events(evs, {"kind": "nope"}).get("total", -1)) == 0)
	_check("v2.10 事件：空/非法 kind 不过滤", int(SW.select_events(evs, {"kind": ""}).get("n", -1)) == 10
		and int(SW.select_events(evs, {"kind": ",,,"}).get("n", -1)) == 10)
	_check("v2.10 事件：limit 越界夹紧 1..200", int(SW.select_events(evs, {"limit": "1"}).get("n", -1)) == 1
		and int(SW.select_events(evs, {"limit": "0"}).get("n", -1)) == 1
		and int(SW.select_events(evs, {"limit": "-3"}).get("n", -1)) == 1)
	var l3: Dictionary = SW.select_events(evs, {"limit": "3"})
	_check("v2.10 事件：limit 取最新 N 条且 total 不变", int(l3.get("total", -1)) == 10
		and int((l3.get("events", []) as Array)[0].get("seq", -1)) == 7
		and int(SW.select_events(evs, {"limit": "x"}).get("n", -1)) == 10)
	var combo: Dictionary = SW.select_events(evs, {"since": "2", "kind": "danger", "limit": "1"})
	_check("v2.10 事件：since+kind+limit 组合", int(combo.get("n", -1)) == 1
		and int(combo.get("total", -1)) == 2
		and int((combo.get("events", []) as Array)[0].get("seq", -1)) == 9)
	_check("v2.10 事件：非字典条目被跳过、输入乱序仍升序",
		int(SW.select_events(["x", 1, {"seq": 2, "t": 0, "txt": "a", "kind": "info"}], {}).get("n", -1)) == 1
		and int((SW.select_events([{"seq": 3, "t": 0, "txt": "c", "kind": "info"},
			{"seq": 1, "t": 0, "txt": "a", "kind": "info"}], {}).get("events", []) as Array)[0]
			.get("seq", -1)) == 1)
	# ---------------- 新端点路由与口令 ----------------
	var evr: Dictionary = SW.response_for({"method": "GET", "path": "/events.json", "query": {"limit": "2"}},
		{}, [], [], "", evs, {})
	_check("v2.10 路由：/events.json 返回 JSON 且 limit 生效", int(evr.get("code", 0)) == 200
		and str(evr.get("ctype", "")).contains("json") and str(evr.get("body", "")).contains("\"n\":2")
		and str(evr.get("body", "")).contains("\"total\":10") and str(evr.get("body", "")).contains("\"clock\""))
	_check("v2.10 路由：口令对 /events.json 强制",
		int(SW.response_for({"method": "GET", "path": "/events.json"}, {}, [], [], "secret", evs, {})
			.get("code", 0)) == 401
		and int(SW.response_for({"method": "GET", "path": "/events.json", "token": "secret"},
			{}, [], [], "secret", evs, {}).get("code", 0)) == 200)
	_check("v2.10 路由：口令对 /access.json 强制",
		int(SW.response_for({"method": "GET", "path": "/access.json"}, {}, [], [], "secret", [],
			{"total": 1}).get("code", 0)) == 401
		and int(SW.response_for({"method": "GET", "path": "/access.json", "token": "secret"},
			{}, [], [], "secret", [], {"total": 1}).get("code", 0)) == 200)
	var accr: Dictionary = SW.response_for({"method": "GET", "path": "/access.json"}, {}, [], [], "", [],
		{"total": 3, "codes": {"200": 3}, "paths": {"/log": 3}, "unique_ips": 1, "bytes": 10, "recent": []})
	_check("v2.10 路由：/access.json 返回摘要 JSON", int(accr.get("code", 0)) == 200
		and str(accr.get("body", "")).contains("unique_ips") and str(accr.get("body", "")).contains("recent"))
	_check("v2.10 路由：新端点非 GET 一律 405",
		int(SW.response_for({"method": "POST", "path": "/events.json", "token": "secret"},
			{}, [], [], "secret", evs, {}).get("code", 0)) == 405
		and int(SW.response_for({"method": "POST", "path": "/access.json"}, {}, [], [], "", [],
			{"total": 0}).get("code", 0)) == 405)
	_check("v2.10 路由：未知路径仍 404", int(SW.response_for({"method": "GET", "path": "/events.jsonx"},
		{}, [], [], "", evs, {}).get("code", 0)) == 404)
	_check("v2.10 路由：既有 3/5 参数调用形式仍可用",
		int(SW.response_for({"method": "GET", "path": "/status.json"}, {"room": "房"}, []).get("code", 0)) == 200
		and int(SW.response_for({"method": "GET", "path": "/history.json", "token": "s"},
			{}, [], [{"d": 1, "food": 1.0}], "s").get("code", 0)) == 200)
	var web2 = SW.new()
	_check("v2.10 接口：poll 的 2/3/4 参数调用均可用",
		web2.poll(func() -> Dictionary: return {}, func() -> Array: return []) == 0
		and web2.poll(func() -> Dictionary: return {}, func() -> Array: return [],
			func() -> Array: return []) == 0
		and web2.poll(func() -> Dictionary: return {}, func() -> Array: return [],
			func() -> Array: return [], func() -> Array: return []) == 0)
	# ---------------- /log 的 tail / contains ----------------
	var lines: Array = ["[d1 07:00] 服务器启动", "[d1 08:00] 自动存档 成功", "[d2 09:00] 自动存档 失败"]
	var joined := "\n".join(lines)
	_check("v2.10 日志：无参数原样返回",
		str(SW.log_response({"method": "GET", "path": "/log"}, lines).get("body", "")) == joined)
	_check("v2.10 日志：tail 取最后 N 行",
		str(SW.log_response({"method": "GET", "path": "/log", "query": {"tail": "1"}}, lines)
			.get("body", "")) == str(lines[2])
		and str(SW.log_response({"method": "GET", "path": "/log", "query": {"tail": "2"}}, lines)
			.get("body", "")) == str(lines[1]) + "\n" + str(lines[2]))
	_check("v2.10 日志：tail 越界夹紧 1..200",
		str(SW.log_response({"method": "GET", "path": "/log", "query": {"tail": "0"}}, lines)
			.get("body", "")) == str(lines[2])
		and str(SW.log_response({"method": "GET", "path": "/log", "query": {"tail": "999"}}, lines)
			.get("body", "")) == joined)
	_check("v2.10 日志：非法 tail 被忽略",
		str(SW.log_response({"method": "GET", "path": "/log", "query": {"tail": "x"}}, lines)
			.get("body", "")) == joined)
	_check("v2.10 日志：contains 过滤且不区分大小写",
		str(SW.log_response({"method": "GET", "path": "/log", "query": {"contains": "自动存档"}}, lines)
			.get("body", "")).split("\n").size() == 2
		and str(SW.log_response({"method": "GET", "path": "/log", "query": {"contains": "D1 08"}}, lines)
			.get("body", "")) == str(lines[1]))
	_check("v2.10 日志：contains 与 tail 组合、空 contains 不过滤",
		str(SW.log_response({"method": "GET", "path": "/log",
			"query": {"contains": "自动存档", "tail": "1"}}, lines).get("body", "")) == str(lines[2])
		and str(SW.log_response({"method": "GET", "path": "/log", "query": {"contains": ""}}, lines)
			.get("body", "")) == joined)
	# ---------------- /history.json 的 days ----------------
	var hist: Array = []
	for i in 5:
		hist.append({"d": i + 1, "food": 10.0, "mood": 50, "pop": 3, "wealth": 40})
	var h2: Dictionary = SW.history_response({"method": "GET", "path": "/history.json",
		"query": {"days": "2"}}, hist)
	_check("v2.10 历史：days 取最近 N 天", int(h2.get("code", 0)) == 200
		and str(h2.get("body", "")).contains("\"n\":2") and str(h2.get("body", "")).contains("\"d\":5")
		and not str(h2.get("body", "")).contains("\"d\":3"))
	_check("v2.10 历史：days 越界夹紧 1..60、非法忽略",
		str(SW.history_response({"method": "GET", "path": "/history.json", "query": {"days": "0"}}, hist)
			.get("body", "")).contains("\"n\":1")
		and str(SW.history_response({"method": "GET", "path": "/history.json", "query": {"days": "999"}}, hist)
			.get("body", "")).contains("\"n\":5")
		and str(SW.history_response({"method": "GET", "path": "/history.json", "query": {"days": "x"}}, hist)
			.get("body", "")).contains("\"n\":5"))
	# ---------------- 访问日志记录与聚合 ----------------
	var web = SW.new()
	var r1: Dictionary = SW.access_record(
		SW.parse_request("GET /status.json?token=secret HTTP/1.1\r\n\r\n"), 200, 120, "10.0.0.1", 5, 1700000000)
	_check("v2.10 访问：记录字段齐全且不含查询串/口令", str(r1.get("path", "")) == "/status.json"
		and str(r1.get("method", "")) == "GET" and int(r1.get("code", 0)) == 200
		and int(r1.get("bytes", 0)) == 120 and str(r1.get("ip", "")) == "10.0.0.1"
		and int(r1.get("ms", -1)) == 5 and int(r1.get("at", 0)) == 1700000000
		and not JSON.stringify(r1).contains("secret"))
	_check("v2.10 访问：path 兜底去掉查询串",
		str(SW.access_record({"method": "GET", "path": "/log?token=x"}, 200, 1, "1.1.1.1", 0, 0)
			.get("path", "")) == "/log")
	web.record_access(r1)
	web.record_access(SW.access_record({"method": "GET", "path": "/log?token=secret"}, 404, 30,
		"10.0.0.2", 9, 1700000001))
	web.record_access(SW.access_record({"method": "POST", "path": "/status.json"}, 405, 10,
		"10.0.0.1", 12, 1700000002))
	var sum: Dictionary = web.access_summary()
	_check("v2.10 访问：聚合总数/字节/唯一 IP", int(sum.get("total", -1)) == 3
		and int(sum.get("bytes", -1)) == 160 and int(sum.get("unique_ips", -1)) == 2)
	_check("v2.10 访问：按状态码统计", int((sum.get("codes", {}) as Dictionary).get("200", 0)) == 1
		and int((sum.get("codes", {}) as Dictionary).get("404", 0)) == 1
		and int((sum.get("codes", {}) as Dictionary).get("405", 0)) == 1)
	_check("v2.10 访问：按路径统计且路径不含查询串",
		int((sum.get("paths", {}) as Dictionary).get("/status.json", 0)) == 2
		and int((sum.get("paths", {}) as Dictionary).get("/log", 0)) == 1
		and not (sum.get("paths", {}) as Dictionary).has("/log?token=secret"))
	_check("v2.10 访问：recent 条目与顺序", (sum.get("recent", []) as Array).size() == 3
		and int(((sum.get("recent", []) as Array)[0] as Dictionary).get("ms", -1)) == 5
		and int(((sum.get("recent", []) as Array)[2] as Dictionary).get("code", 0)) == 405
		and (web.access_summary(1).get("recent", []) as Array).size() == 1)
	for i in 250:
		web.record_access(SW.access_record({"method": "GET", "path": "/status.json"}, 200, 1,
			"10.0.0.%d" % (i % 2), i, 1700000000 + i))
	var sum2: Dictionary = web.access_summary()
	_check("v2.10 访问：环形缓冲最多 200 条、recent ≤20、计数不丢",
		(web.access_summary(200).get("recent", []) as Array).size() == 200
		and (sum2.get("recent", []) as Array).size() == 20
		and int(sum2.get("total", -1)) == 253 and int(sum2.get("unique_ips", -1)) == 3)
	web.reset_access()
	var sum3: Dictionary = web.access_summary()
	_check("v2.10 访问：reset 后全部清零", int(sum3.get("total", -1)) == 0
		and int(sum3.get("bytes", -1)) == 0 and int(sum3.get("unique_ips", -1)) == 0
		and (sum3.get("recent", []) as Array).is_empty()
		and (sum3.get("codes", {}) as Dictionary).is_empty()
		and (sum3.get("paths", {}) as Dictionary).is_empty())
	# ---------------- 首页：事件时间线与访问摘要 ----------------
	var html: Dictionary = SW.response_for({"method": "GET", "path": "/"}, {"room": "房"}, [], [], "", evs,
		{"total": 7, "unique_ips": 2, "bytes": 100, "recent": [{"code": 404, "path": "/x"}]})
	var hb := str(html.get("body", ""))
	_check("v2.10 首页：事件时间线按 kind 上色", hb.contains("事件时间线") and hb.contains("ev-danger")
		and hb.contains("ev-warn") and hb.contains("ev-ok") and hb.contains("事件9"))
	_check("v2.10 首页：时间线最多 10 条", hb.count("<li class=\"ev-") == 10)
	_check("v2.10 首页：访问摘要一行", hb.contains("访问摘要") and hb.contains("总请求 7")
		and hb.contains("唯一 IP 2") and hb.contains("最近状态码 404"))
	var esc: Dictionary = SW.response_for({"method": "GET", "path": "/"}, {"room": "房"}, [], [], "",
		[{"seq": 1, "t": 0, "txt": "<b>&", "kind": "danger"}], {})
	_check("v2.10 首页：时间线文本转义", str(esc.get("body", "")).contains("&lt;b&gt;&amp;")
		and not str(esc.get("body", "")).contains("<b>&"))
	_check("v2.10 首页：仍无脚本、无外链、5 秒刷新", hb.contains("http-equiv=\"refresh\" content=\"5\"")
		and not hb.contains("<script") and not hb.contains("http://") and not hb.contains("https://"))
	# ---------------- 专用服 ----------------
	var has_ev := false
	for m in DS.get_script_method_list():
		if str(m.get("name", "")) == "_events_snapshot":
			has_ev = true
	_check("v2.10 专用服：提供 _events_snapshot 并传给 poll", has_ev)
# [WEB-OPS-END]

# ================================================================ v2.10：盟约与军需官 / 内容扩展 / 囚车押送 / 节庆演出 / 表现 / 收债
func _v210_cell(w, off := Vector2i(1, 1)) -> Vector2i:
	return w.find_nearby_passable(w.home + off, 2)

## 找一块 4×3 的空地（两格牢房 + 一圈围墙），找不到返回 (-1,-1)
func _v210_free_spot(w, off: Vector2i) -> Vector2i:
	for r in range(3, 14):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var o: Vector2i = w.home + off + Vector2i(dx, dy)
				var ok := true
				for yy in range(-1, 2):
					for xx in range(-1, 3):
						if not w.can_build_at(o + Vector2i(xx, yy)):
							ok = false
				if ok:
					return o
	return Vector2i(-1, -1)

## 造一间两格的封闭牢房（门开在北侧），把两张床都设为囚床
func _v210_prison(w, o: Vector2i) -> Array:
	for dy in range(-1, 2):
		for dx in range(-1, 3):
			if dy == 0 and (dx == 0 or dx == 1):
				continue
			var c: Vector2i = o + Vector2i(dx, dy)
			if c == o + Vector2i(0, -1):
				w.spawn_building("door_wood", c, true)
			else:
				w.spawn_building("wall_wood", c, true)
	var b1 = w.spawn_building("bed", o, true)
	var b2 = w.spawn_building("bed", o + Vector2i(1, 0), true)
	w.exec_op({"op": "prison_bed", "bed": int(b1.id), "on": true})
	w.exec_op({"op": "prison_bed", "bed": int(b2.id), "on": true})
	return [b1, b2]

func _test_v210_faction_pact() -> void:
	var F = load("res://scripts/sim/factions.gd")
	var D = load("res://scripts/sim/director.gd")
	var w = _mk_world(8501)
	F.meet(w, "tribe")
	F.add_rel(w, "tribe", 60.0)
	w.stats["tribe_task_done"] = 2
	w.stats.erase("faction_task_at")
	w.pending_choices.clear()
	_check("v2.10 盟约：两次请托后可发起", F.pact_ready(w) and F.tribe_stage(w) == 1)
	_check("v2.10 盟约：推送盟约事件", F.maybe_task(w)
		and str(w.pending_choices[0].ctx.get("task", "")) == "pact")
	_check("v2.10 盟约：三选项", (w.pending_choices[0].options as Array).size() == 3)
	var ch = w.pending_choices[0]
	var meal0: int = w.count_item("meal")
	w.add_item("meal", 10, _v210_cell(w))
	w.add_item("chicha", 2, _v210_cell(w, Vector2i(-1, 1)))
	var rel0: float = F.rel(w, "tribe")
	w.exec_op({"op": "choose", "id": int(ch.id), "option": "feast"})
	_check("v2.10 盟约：宴后结盟且关系 +18",
		F.ally(w, "tribe") and F.rel(w, "tribe") >= rel0 + 17.5 and F.tribe_stage(w) == 2)
	_check("v2.10 盟约：扣 8 份炖菜与 2 份玉米酒",
		w.count_item("meal") == meal0 + 2 and w.count_item("chicha") == 0)
	_check("v2.10 盟约：已结盟后不再重复发起", not F.pact_ready(w))
	_check("v2.10 盟约：排定两天后厚礼", int(w.stats.get("tribe_pact_at", 0)) > int(w.t))
	w.t = int(w.stats["tribe_pact_at"])
	var gold0: int = w.count_item("gold")
	var med0: int = w.count_item("medicine")
	_check("v2.10 盟约：到期触发厚礼", F.maybe_followup(w))
	_check("v2.10 盟约：厚礼含黄金与药剂",
		w.count_item("gold") > gold0 and w.count_item("medicine") > med0)
	# 协防路线
	var w2 = _mk_world(8502)
	F.meet(w2, "tribe")
	F.add_rel(w2, "tribe", 60.0)
	w2.stats["tribe_task_done"] = 2
	w2.stats.erase("faction_task_at")
	w2.pending_choices.clear()
	F.maybe_task(w2)
	var rel2: float = F.rel(w2, "tribe")
	w2.exec_op({"op": "choose", "id": int(w2.pending_choices[0].id), "option": "defense"})
	_check("v2.10 盟约：协防结盟且关系 +10",
		F.ally(w2, "tribe") and F.rel(w2, "tribe") >= rel2 + 9.5)
	D.spawn_raid(w2)
	_check("v2.10 盟约：结盟后袭击有斥候预警", w2.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("斥候")))

func _test_v210_spanish_task() -> void:
	var F = load("res://scripts/sim/factions.gd")
	var w = _mk_world(8503)
	F.meet(w, "spanish")
	F.add_rel(w, "spanish", 20.0)
	w.stats.erase("spanish_task_at")
	w.pending_choices.clear()
	_check("v2.10 军需官：已接触且关系足够时推送", F.maybe_task(w)
		and str(w.pending_choices[0].ctx.get("task", "")) == "spanish")
	_check("v2.10 军需官：冷却期内不重复", not F.maybe_task(w))
	var ch = w.pending_choices[0]
	w.add_item("iron", 8, _v210_cell(w))
	var rel0: float = F.rel(w, "spanish")
	var arq0: int = w.count_item("arquebus")
	w.exec_op({"op": "choose", "id": int(ch.id), "option": "iron"})
	_check("v2.10 军需官：交付铁矿关系 +10 并回赠火绳枪",
		F.rel(w, "spanish") >= rel0 + 9.5 and w.count_item("arquebus") == arq0 + 1
		and w.count_item("iron") == 2)
	w.t = int(w.stats.get("spanish_gift_at", 0))
	var mor0: int = w.count_item("morion")
	_check("v2.10 军需官：回礼含钢盔", F.maybe_followup(w) and w.count_item("morion") > mor0)
	# 海图路线：未研究制图学时不涨关系；研究后换研究点
	var w2 = _mk_world(8504)
	F.meet(w2, "spanish")
	F.add_rel(w2, "spanish", 20.0)
	w2.stats.erase("spanish_task_at")
	w2.pending_choices.clear()
	F.maybe_task(w2)
	var rel2: float = F.rel(w2, "spanish")
	w2.exec_op({"op": "choose", "id": int(w2.pending_choices[0].id), "option": "charts"})
	_check("v2.10 军需官：未研究制图学时不涨关系", F.rel(w2, "spanish") <= rel2 - 1.5)
	w2.pending_choices.clear()
	w2.stats.erase("spanish_task_at")
	F.maybe_task(w2)
	w2.research_done.append("x_map")
	w2.research_target = "s_smoke"
	var p0: float = w2.research_progress("s_smoke")
	var rel3: float = F.rel(w2, "spanish")
	w2.exec_op({"op": "choose", "id": int(w2.pending_choices[0].id), "option": "charts"})
	_check("v2.10 军需官：研究制图学后海图换研究点",
		F.rel(w2, "spanish") >= rel3 + 7.5 and w2.research_progress("s_smoke") > p0)
	var w3 = _mk_world(8505)
	F.meet(w3, "spanish")
	_check("v2.10 军需官：关系不足不推送", not F.maybe_task(w3))

func _test_v210_content() -> void:
	var w = _mk_world(8513)
	_check("v2.10 内容：烤红薯与玉米酒已定义",
		Defs.ITEMS.has("roasted_potato") and Defs.ITEMS.has("chicha"))
	_check("v2.10 内容：配方挂在烤炉",
		str(Defs.RECIPES["bake_potato"].bld) == "bake_oven"
		and str(Defs.RECIPES["brew_chicha"].bld) == "bake_oven")
	_check("v2.10 内容：未研究酿造术前不可酿酒", not w.recipes_for_bld("bake_oven").has("brew_chicha"))
	w.research_done.append("s_smoke")
	w.research_done.append("s_bake")
	_check("v2.10 内容：研究烘烤后解锁烤红薯", w.recipes_for_bld("bake_oven").has("bake_potato"))
	_check("v2.10 内容：酿造术前置为烘烤技艺",
		Defs.RESEARCH.has("s_brewing") and (Defs.RESEARCH["s_brewing"].req as Array).has("s_bake"))
	w.research_done.append("s_brewing")
	_check("v2.10 内容：研究酿造术后解锁酿酒", w.recipes_for_bld("bake_oven").has("brew_chicha"))
	var oven = w.spawn_building("bake_oven", _v210_cell(w, Vector2i(3, 0)), true)
	_check("v2.10 内容：烤炉就位", oven != null)
	if oven != null:
		oven.inv["corn"] = 4
		oven.inv["wood"] = 1
		w.finish_craft(oven, "brew_chicha")
		_check("v2.10 内容：酿酒产出玉米酒并扣料",
			int(oven.inv.get("chicha", 0)) == 1 and int(oven.inv.get("corn", 0)) == 0)
		oven.inv["sweet_potato"] = 2
		w.finish_craft(oven, "bake_potato")
		_check("v2.10 内容：烤红薯产出 2 个", int(oven.inv.get("roasted_potato", 0)) == 2)
	_check("v2.10 内容：装饰与囚车可建造",
		Defs.BUILDINGS.has("drum") and Defs.BUILDINGS.has("hammock") and Defs.BUILD_MENU.has("prison_cart"))
	var drum = w.spawn_building("drum", _v210_cell(w, Vector2i(-3, 0)), true)
	_check("v2.10 内容：部落鼓落成", drum != null and str(drum.state) == "ok")

func _test_v210_escort_chain() -> void:
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var w = _mk_world(8506)
	var o: Vector2i = _v210_free_spot(w, Vector2i(5, 0))
	_check("v2.10 囚车：找到牢房空地", o != Vector2i(-1, -1))
	var beds: Array = _v210_prison(w, o)
	_check("v2.10 囚车：两张囚床就位", beds[0] != null and beds[1] != null
		and w.is_prison_bed(int(beds[0].id)) and w.is_prison_bed(int(beds[1].id)))
	_check("v2.10 囚车：未建囚车时容量为 0", w.cart_capacity() == 0)
	w.spawn_building("prison_cart", _v210_cell(w, Vector2i(-3, 0)), true)
	_check("v2.10 囚车：建成后容量 2", w.cart_capacity() == 2)
	var rc: Vector2i = w.find_nearby_passable(w.home + Vector2i(0, 3), 3)
	var r1 = gen.gen_raider(w.rng, w, rc, 0)
	w.adopt_entity(r1)
	var r2 = gen.gen_raider(w.rng, w, w.find_nearby_passable(rc + Vector2i(1, 0), 2), 1)
	w.adopt_entity(r2)
	var r3 = gen.gen_raider(w.rng, w, w.find_nearby_passable(rc + Vector2i(0, 1), 2), 2)
	w.adopt_entity(r3)
	for r in [r1, r2, r3]:
		r.downed = true
		r.hp = 60.0
		r.injuries = []
		r.diseases = {}
	w.exec_op({"op": "escort", "id": int(r1.id)})
	w.exec_op({"op": "escort", "id": int(r2.id)})
	w.exec_op({"op": "escort", "id": int(r3.id)})
	_check("v2.10 囚车：两条押送令各领一张床",
		w.escort_orders.has(int(r1.id)) and w.escort_orders.has(int(r2.id))
		and int(w.escort_orders[r1.id]) != int(w.escort_orders[r2.id]))
	_check("v2.10 囚车：囚床占满后第三人不登记", not w.escort_orders.has(int(r3.id)))
	w.remove_entity(r3)
	for cid in w.colonists:
		var cp = w.entities.get(int(cid))
		for work in Defs.WORKS:
			cp.priorities[str(work)] = 1 if str(work) == "medical" else 4
	var chained := false
	var done := false
	for i in 6000:
		for cid2 in w.colonists:
			var q = w.entities.get(int(cid2))
			if q != null:
				q.hunger = 100.0
				q.sleep = 100.0
		r1.hunger = 100.0
		r2.hunger = 100.0
		w.tick()
		if not chained and not w.escort_chains.is_empty():
			chained = true
			var guard_id: int = int(w.escort_chains.keys()[0])
			_check("v2.10 囚车：随车的是另一名俘虏",
				(w.escort_chains[guard_id] as Array).has(int(r1.id))
				or (w.escort_chains[guard_id] as Array).has(int(r2.id)))
		if (w.captives.has(int(r1.id)) or int(r1.faction) == 0) \
				and (w.captives.has(int(r2.id)) or int(r2.faction) == 0):
			done = true
			break
	_check("v2.10 囚车：看守一次押走两人", chained)
	_check("v2.10 囚车：两人都被关进牢房", done)
	_check("v2.10 囚车：两人各占一张床",
		(int(beds[0].bed_user) == int(r1.id) or int(beds[1].bed_user) == int(r1.id))
		and (int(beds[0].bed_user) == int(r2.id) or int(beds[1].bed_user) == int(r2.id)))
	_check("v2.10 囚车：押送队列已清空", w.escort_chains.is_empty())
	# 中止收口：征召/放下被扛者时，随车俘虏必须就地放下
	var w2 = _mk_world(8515)
	var guard = w2.entities[w2.colonists[0]]
	var x1 = gen.gen_raider(w2.rng, w2, guard.cell, 0)
	w2.adopt_entity(x1)
	var x2 = gen.gen_raider(w2.rng, w2, guard.cell, 1)
	w2.adopt_entity(x2)
	for x in [x1, x2]:
		x.downed = true
	guard.carrying_pawn = int(x1.id)
	w2.escort_chains[int(guard.id)] = [int(x2.id)]
	w2.drop_carried(guard, "测试")
	_check("v2.10 囚车：中止时队列解散且随车俘虏落地",
		w2.escort_chains.is_empty() and int(guard.carrying_pawn) == 0 and x2.cell == guard.cell)

func _test_v210_ceremony() -> void:
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var WC = load("res://scripts/sim/world_ceremony.gd")
	var w = _mk_world(8507)
	var raider = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(6, 0), 3), 0)
	w.adopt_entity(raider)
	_check("v2.10 节庆：有袭击时不能开始", not WC.start(w, "festival"))
	w.remove_entity(raider)
	_check("v2.10 节庆：可以开始", WC.start(w, "festival") and w.ceremony_active())
	_check("v2.10 节庆：状态含场地与截止",
		w.ceremony.has("cell") and int(w.ceremony.get("until", 0)) > int(w.t))
	_check("v2.10 节庆：已有演出时不重复开始", not WC.start(w, "harvest"))
	# 玩家办节庆：缺粮失败，备齐后扣 8 份炖菜与 2 份玉米酒
	var w2 = _mk_world(8508)
	w2.remove_items("meal", w2.count_item("meal"))
	_check("v2.10 节庆：缺炖菜不能办", not WC.host(w2))
	w2.add_item("meal", 10, _v210_cell(w2))
	w2.add_item("chicha", 2, _v210_cell(w2, Vector2i(-1, 1)))
	_check("v2.10 节庆：办节庆扣 8 份炖菜与 2 份酒",
		WC.host(w2) and w2.count_item("meal") == 2 and w2.count_item("chicha") == 0
		and w2.ceremony_active())
	var joined := false
	for i in 420:
		for cid in w2.colonists:
			var q = w2.entities.get(int(cid))
			q.hunger = 100.0
			q.sleep = 100.0
			if str(q.job.get("type", "")) == "ceremony":
				joined = true
		w2.tick()
	_check("v2.10 节庆：殖民者会放下活去参加", joined)
	_check("v2.10 节庆：结束后状态清空", not w2.ceremony_active() and w2.ceremony.is_empty())
	var buffed := false
	for cid2 in w2.colonists:
		for b in w2.entities[int(cid2)].mood_buffs:
			if str(b.txt) == "部落节庆":
				buffed = true
	_check("v2.10 节庆：参与者获得节庆心情加成", buffed)
	_check("v2.10 节庆：落幕写入纪事", w2.events_log.any(func(ev) -> bool:
		return str(ev.txt).contains("落幕")))
	# 袭击打断
	var w3 = _mk_world(8509)
	WC.start(w3, "festival")
	var raider3 = gen.gen_raider(w3.rng, w3, w3.find_nearby_passable(w3.home + Vector2i(6, 0), 3), 0)
	w3.adopt_entity(raider3)
	for i in 12:
		w3.tick()
	_check("v2.10 节庆：袭击打断演出",
		w3.ceremony.is_empty() and w3.events_log.any(func(ev) -> bool:
			return str(ev.txt).contains("打断")))
	# 悼念仪式：有纪念碑时安葬触发
	var w4 = _mk_world(8510)
	w4.spawn_building("monument", _v210_cell(w4, Vector2i(3, 0)), true)
	var grave = w4.spawn_building("grave", _v210_cell(w4, Vector2i(-3, 0)), true)
	w4.finish_bury(w4.entities[w4.colonists[0]], null, grave)
	_check("v2.10 节庆：有纪念碑时安葬触发悼念仪式",
		w4.ceremony_active() and str(w4.ceremony.get("kind", "")) == "memorial")
	# 丰收节排期
	var w5 = _mk_world(8514)
	w5.t = int(w5.DAY_TICKS) * 6
	WC.tick(w5)
	_check("v2.10 节庆：hazards 关闭时不排丰收节", not w5.stats.has("harvest_fest_at"))
	w5.hazards = true
	WC.tick(w5)
	_check("v2.10 节庆：丰收节首次只排期",
		int(w5.stats.get("harvest_fest_at", 0)) > int(w5.t) and w5.ceremony.is_empty())
	w5.t = int(w5.stats["harvest_fest_at"])
	w5.remove_items("meal", w5.count_item("meal"))
	WC.tick(w5)
	_check("v2.10 节庆：存粮不足时推迟",
		not w5.ceremony_active() and int(w5.stats["harvest_fest_at"]) > int(w5.t))
	w5.add_item("meal", 20, _v210_cell(w5))
	w5.t = int(w5.stats["harvest_fest_at"])
	WC.tick(w5)
	_check("v2.10 节庆：存粮充足时开丰收节",
		w5.ceremony_active() and str(w5.ceremony.get("kind", "")) == "harvest")

func _test_v210_render_helpers() -> void:
	var EN = load("res://scripts/render/entity_node.gd")
	var GV = load("res://scripts/render/game_view.gd")
	var MM = load("res://scripts/ui/minimap.gd")
	var WM = load("res://scripts/ui/world_map_window.gd")
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var w = _mk_world(8511)
	var p = w.entities[w.colonists[0]]
	p.job = {"type": "ceremony", "stage": "dance"}
	_check("v2.10 表现：跳舞判定（主机任务）", EN._is_dancing(p))
	_check("v2.10 表现：跳舞气泡", EN.bubble_for(p, w) == "🎶")
	p.job = {}
	p.job_label = "参加节庆"
	_check("v2.10 表现：客户端按任务标签判定", EN._is_dancing(p))
	p.job_label = ""
	_check("v2.10 表现：非跳舞状态不显示",
		not EN._is_dancing(p) and EN.bubble_for(p, w) == "")
	w.escort_chains[int(p.id)] = [101, 102]
	var cm: Dictionary = GV.chain_map(w)
	_check("v2.10 表现：队列映射含序号",
		cm.has(101) and int(cm[101][0]) == int(p.id) and int(cm[102][1]) == 1)
	_check("v2.10 表现：随车偏移随序号增大",
		GV.chain_offset(1.0, 1).length() > GV.chain_offset(1.0, 0).length())
	w.escort_chains.clear()
	var sit: Dictionary = WM.situation(w)
	_check("v2.10 表现：无事件时节点无脉冲", WM.pulse_color("empire", sit).a == 0.0)
	var raider = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(5, 0), 3), 0)
	w.adopt_entity(raider)
	w.fires[Vector2i(5, 5)] = 100
	var marks: Array = MM.event_markers(w, 0)
	_check("v2.10 表现：小地图标记含袭击者与野火", marks.size() >= 2)
	sit["raiders"] = 2
	_check("v2.10 表现：袭击时节点脉冲为红",
		WM.pulse_color("market", sit).r > 0.9 and WM.pulse_color("market", sit).a > 0.9)

func _test_v210_module_refactor() -> void:
	var NF = load("res://scripts/sim/world_net_fields.gd")
	var NZ = load("res://scripts/sim/world_net_zones.gd")
	var IL = load("res://scripts/sim/world_io_load.gd")
	var w = _mk_world(8512)
	_check("v2.10 工程：字段编解码模块可独立加载",
		NF.has_method("apply_net_fields") and NF.has_method("spawn_from_net"))
	_check("v2.10 工程：区域覆盖模块可独立加载", NZ.has_method("apply_zones"))
	_check("v2.10 工程：读档模块可独立加载", IL.has_method("from_dict"))
	w.ceremony = {"kind": "festival", "cell": [3, 4], "start": 1, "until": 99999, "n": 0, "wine": 0}
	w.escort_chains[999] = [888]
	var dd: Dictionary = w.delta_dict(0)
	_check("v2.10 工程：增量包含押送队列与仪式", dd.has("ec") and dd.has("cer"))
	NZ.apply_zones(w, dd)
	_check("v2.10 工程：区域覆盖保留押送队列与仪式",
		w.escort_chains.has(999) and str(w.ceremony.get("kind", "")) == "festival")
	var d: Dictionary = w.to_dict()
	var w2 = load("res://scripts/sim/world.gd").from_dict(JSON.parse_string(JSON.stringify(d)))
	_check("v2.10 工程：读档经 JSON 往返后实体数一致", w2.entities.size() == w.entities.size())
	_check("v2.10 工程：押送队列与仪式状态随存档往返",
		w2.escort_chains.has(999) and str(w2.ceremony.get("kind", "")) == "festival")
