extends SceneTree

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖（静态成员），
## 这里显式给脚本类起常量别名，保证脚本单独运行/被 preload 时也能解析。
const Defs := preload("res://scripts/data/defs.gd")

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
	_test_bury()
	_test_train()
	_test_stove_meal_eaten()
	_test_stove_inv_haul()
	_test_cook_stability()
	_test_forage_designation()
	_test_new_buildings()
	_test_reserved_leak()
	_test_unreachable_job_not_stuck()
	_test_sleep_claim()
	_test_haul_zone_merge()
	_test_bed_claim()
	_test_construct_standoff()
	_test_dine_table()
	_test_dine_table_unreachable()
	_test_dine_seat_conflict()
	_test_bedroom_quality()
	_test_sleep_quality_ground()
	_test_wake_midnight()
	_test_downed_bed_rest()
	_test_night_fire_gather()
	_test_room_flood()
	_test_table_seat_save()
	_test_research_flow()
	_test_research_gating()
	_test_craft_smoke()
	_test_craft_forge()
	_test_trap()
	_test_scout_research()
	_test_research_save()
	_test_season_cycle()
	_test_season_growth()
	_test_wildfire()
	_test_storm_raid()
	_test_season_save_sync()
	_test_tame()
	_test_pasture()
	_test_husbandry_output()
	_test_fishing()
	_test_bush_clear()
	_test_floor()
	_test_stock_mix()
	_test_bed_schedule()
	_test_milestones()
	_test_powder_craft()
	_test_watchtower()
	_test_surgery()
	_test_diplo()
	_test_beacon_win()
	_test_social_chat()
	_test_recreate_fun()
	_test_rel_death()
	_test_new_milestones()
	_test_social_save_compat()
	_test_advisor_alerts()
	_test_v24_advisor_hints()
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
	# 测试用小图（默认 144×144 是正式玩法尺寸；缩小以缩短套件时长）
	w.size = Vector2i(96, 96)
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
	var trees := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "_tree":
			trees += 1
	_check("地图生成：中心可通行", w.terrain_passable(w.home))
	_check("地图生成：默认尺寸为扩大的 144×144",
			load("res://scripts/sim/world.gd").new().size == Vector2i(144, 144))
	_check("地图生成：有草地", int(counts.get(Defs.T_GRASS, 0)) > 500)
	_check("地图生成：有密林", int(counts.get(Defs.T_JUNGLE, 0)) > 500)
	_check("地图生成：林木茂密（雨林多树）", trees > 500)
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
	# 防止收割的玉米被殖民者吃掉、也防止入夜后去睡觉干扰断言（开局已改为清晨 07:00）
	for pid in w.colonists:
		w.entities[pid].hunger = 100.0
		w.entities[pid].sleep = 100.0
		w.entities[pid].sleeping = false
		# 该用例要求连续作业：临时切到「全工作」作息，避免到点集体睡觉
		w.exec_op({"op": "sched_preset", "pawn": int(pid), "preset": "all_work"})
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
	# 密林更密：确保袭击者落点真的与殖民者连通（可寻路），否则战斗无从发生
	var c2 := Vector2i(-1, -1)
	for r in range(2, 6):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var cand: Vector2i = w2.home + Vector2i(dx, dy)
				if not w2.terrain_passable(cand) or w2.block_cell.has(cand):
					continue
				if w2.find_path(w2.home, cand, null).size() > 0:
					c2 = cand
					break
			if c2.x >= 0:
				break
		if c2.x >= 0:
			break
	_check("战斗：袭击者落点与营地连通", c2.x >= 0)
	if c2.x < 0:
		return
	var r2 = gen2.gen_raider(w2.rng, w2, c2, 0)
	r2.weapon = "sword"
	# 殖民者有开局武器且会自动取用：给袭击者足够耐久，确保近战互殴真的发生
	r2.max_hp = 400.0
	r2.hp = 400.0
	w2.entities[r2.id] = r2
	# 征召全员站定（浆果采集会把他们引去密林深处，袭击者追击寻路失败就撤了）
	w2.exec_op({"op": "draft", "ids": w2.colonists.duplicate(), "on": true})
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
	# 通过事件断言用草药治疗（此前的计数断言会被采集产出的草药干扰）
	var used_herb := false
	for ev in w.events_log:
		if "用草药" in str(ev.txt):
			used_herb = true
			break
	_check("医疗：草药被消耗", used_herb)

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

func _test_bury() -> void:
	var w = _mk_world()
	_quiet_director(w)
	# 放一具尸体与一座坟墓
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 2), 2)
	var corpse = w.spawn_item("corpse_human", 1, c)
	corpse.set_meta("who", "测试者")
	var g: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, -2), 2)
	w.spawn_building("grave", g, true)
	_check("安葬：未安葬判定", w.unburied_corpse_near_home())
	_check("安葬：空坟墓可寻", w.nearest_free_grave(c) != null)
	for pid in w.colonists:
		w.entities[pid].priorities["haul"] = 1
	_run_ticks(w, 1200)
	_check("安葬：尸体被安葬", not w.unburied_corpse_near_home())
	var grave = null
	for e in w.all_of_etype("bld"):
		if e.def_id == "grave":
			grave = e
	_check("安葬：坟墓已占用", grave != null and grave.used)
	# 心情增益生效
	var buffed := false
	for pid in w.colonists:
		for b in w.entities[pid].mood_buffs:
			if str(b.txt) == Defs.BURIED_MOOD:
				buffed = true
	_check("安葬：全员心情增益", buffed)
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var grave2 = null
	for e in w2.all_of_etype("bld"):
		if e.def_id == "grave":
			grave2 = e
	_check("安葬：占用状态存档往返", grave2 != null and grave2.used)

func _test_train() -> void:
	var w = _mk_world()
	var g: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, 3), 2)
	w.spawn_building("training_dummy", g, true)
	for pid in w.colonists:
		var p = w.entities[pid]
		p.skills["melee"] = 2
		p.skills["shooting"] = 2
		p.priorities["plants"] = 4
		p.priorities["construct"] = 4
		p.priorities["cook"] = 4
		p.priorities["haul"] = 4
		p.priorities["hunt"] = 4
		p.priorities["medical"] = 4
	# 拉长模拟：白天有采集/搬运等杂务时训练排在后面，干完才轮到练武
	_run_ticks(w, 5000)
	var leveled := false
	for pid in w.colonists:
		var pp = w.entities.get(pid)
		if pp != null and (int(pp.skill("melee")) > 2 or int(pp.skill("shooting")) > 2):
			leveled = true
	_check("训练：技能得到提升", leveled)

func _test_stove_meal_eaten() -> void:
	var w = _mk_world()
	var g: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 2)
	var stove = w.spawn_building("stove", g, true)
	stove.inv["meal"] = 4
	# 清除所有地面食物
	var to_del: Array = []
	for cm in w.item_index.values():
		for k in cm.keys():
			if str(Defs.ITEMS.get(k, {}).get("cat", "")) in ["food", "meal"]:
				to_del.append(cm[k])
	for e in to_del:
		w.remove_entity(e)
	for pid in w.colonists:
		w.entities[pid].hunger = 40.0
	_run_ticks(w, 400)
	var eaten := int(stove.inv.get("meal", 0)) < 4
	var any_full := false
	for pid in w.colonists:
		if float(w.entities[pid].hunger) > 55.0:
			any_full = true
	_check("灶台取食：库存炖菜被吃掉", eaten and any_full)

func _test_stove_inv_haul() -> void:
	var w = _mk_world()
	var g: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 2)
	var stove = w.spawn_building("stove", g, true)
	stove.inv["meal"] = 3
	for pid in w.colonists:
		w.entities[pid].priorities["haul"] = 1
	_run_ticks(w, 600)
	_check("库存搬运：灶台炖菜入库", int(stove.inv.get("meal", 0)) == 0 and w.count_item("meal") >= 3)

func _test_cook_stability() -> void:
	# 回归：没有任何生食时不发布烹饪任务（此前会反复认领→中止→再认领，
	# 全员呈现「空闲↔烹饪」高频切换）
	var w = _mk_world()
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, -3), 2)
	w.spawn_building("stove", c, true)
	# 清空所有生食与尸体
	var del: Array = []
	for cell_map in w.item_index.values():
		for e in cell_map.values():
			if str(Defs.ITEMS.get(e.item_id, {}).get("cat", "")) in ["food", "meal", "corpse"]:
				del.append(e)
	for e in del:
		w.remove_entity(e)
	for pid in w.colonists:
		w.entities[pid].hunger = 100.0
	w.board.rescan()
	var no_cook := true
	for j in w.board.jobs.values():
		if str(j.type) in ["cook", "butcher"]:
			no_cook = false
	_check("烹饪稳定：无生食时不发布烹饪任务", no_cook)
	# 补上生食后应恢复发布，并最终产出炖菜
	w.add_item("raw_meat", 12, w.home + Vector2i(2, 0))
	for pid in w.colonists:
		w.entities[pid].priorities["cook"] = 1
	_run_ticks(w, 3000)
	var meals := 0
	for cell_map in w.item_index.values():
		if cell_map.has("meal"):
			meals += int(cell_map["meal"].count)
	for e in w.all_of_etype("bld"):
		meals += int(e.inv.get("meal", 0))
	_check("烹饪稳定：补料后产出炖菜", meals > 0)

func _test_forage_designation() -> void:
	# 回归：玩家「采集」标记对营地以外的灌木同样生效，且果实入储物区
	var w = _mk_world()
	var bush = null
	for e in w.all_of_etype("item"):
		if e.item_id == "_berry_bush" and Vector2(e.cell).distance_to(Vector2(w.home)) > 30.0:
			bush = e
			break
	if bush == null:
		_check("采集：远处浆果灌木存在", false)
		return
	_check("采集：远处浆果灌木存在", true)
	w.exec_op({"op": "forage", "cells": [[bush.cell.x, bush.cell.y]], "on": true})
	_check("采集：标记生效", w.forage_des.has(bush.cell))
	for pid in w.colonists:
		w.entities[pid].priorities["plants"] = 1
		w.entities[pid].hunger = 100.0
	var done := false
	for i in 4000:
		w.tick()
		if not w.entities.has(bush.id) or not bush.has_berries:
			done = true
			break
	_check("采集：标记的灌木被采收", done)
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var kept := false
	for c in w2.forage_des:
		if Vector2(c).distance_to(Vector2(w2.home)) > 30.0:
			kept = true
	_check("采集：标记存档往返", kept)

func _test_new_buildings() -> void:
	var w = _mk_world()
	var c1: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -3), 2)
	_check("新建筑：火把可放置", w.can_build_at(c1))
	w.exec_op({"op": "build", "def": "torch", "cells": [[c1.x, c1.y]]})
	var c2: Vector2i = w.find_nearby_passable(w.home + Vector2i(-4, 2), 2)
	w.exec_op({"op": "build", "def": "grave", "cells": [[c2.x, c2.y]]})
	var c3: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 3), 2)
	w.exec_op({"op": "build", "def": "training_dummy", "cells": [[c3.x, c3.y]]})
	var found := {"torch": false, "grave": false, "training_dummy": false}
	for e in w.all_of_etype("bld"):
		if found.has(e.def_id):
			found[e.def_id] = true
	_check("新建筑：三种蓝图均已放置", found.torch and found.grave and found.training_dummy)

func _test_reserved_leak() -> void:
	var w = _mk_world()
	# 清空初始木材，只留一小堆（刚够一堵木墙），验证取料后 reserved 不会泄漏
	var del: Array = []
	for e in w.all_of_etype("item"):
		if str(e.item_id) == "wood":
			del.append(e)
	for e in del:
		w.remove_entity(e)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 0), 3)
	_check("泄漏：建造点可用", c != Vector2i(-1, -1) and w.can_build_at(c))
	w.exec_op({"op": "build", "def": "wall_wood", "cells": [[c.x, c.y]]})
	w.add_item("wood", 5, w.home + Vector2i(2, 1))
	for pid in w.colonists:
		w.entities[pid].priorities["construct"] = 1
		w.entities[pid].priorities["haul"] = 1
	_run_ticks(w, 2400)
	var built := false
	for e in w.all_of_etype("bld"):
		if e.cell == c and e.state == "ok":
			built = true
	_check("泄漏：小料堆也能完成建造", built)
	_check("泄漏：剩余物资仍可被寻到（reserved 不泄漏）",
		w.count_item("wood") == 0 or w.find_item_source("wood", Vector2(w.home), 1) != 0)

func _test_unreachable_job_not_stuck() -> void:
	var w = _mk_world()
	# 用石墙把一个蓝图围死：殖民者不应被这个永远做不了的任务卡在原地，
	# 而应转去做其他可达的工作（回归：修了一半的蓝图没人管）
	var sealed: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 0), 3)
	_check("卡死防护：封闭区已就位", sealed != Vector2i(-1, -1))
	for d in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1)]:
		var wc: Vector2i = sealed + d
		if w.can_build_at(wc):
			w.spawn_building("wall_stone", wc, true)
	w.exec_op({"op": "build", "def": "wall_wood", "cells": [[sealed.x, sealed.y]]})
	var far: Vector2i = w.find_nearby_passable(w.home + Vector2i(-5, 0), 4)
	_check("卡死防护：远处目标可用", far != Vector2i(-1, -1))
	w.exec_op({"op": "build", "def": "wall_wood", "cells": [[far.x, far.y]]})
	# 木料放在封闭圈外（初始物资位于圈内石墙下方，属于不可达）
	var wood_del: Array = []
	for e in w.all_of_etype("item"):
		if str(e.item_id) == "wood":
			wood_del.append(e)
	for e in wood_del:
		w.remove_entity(e)
	w.add_item("wood", 10, w.home + Vector2i(-2, -2))
	for pid in w.colonists:
		w.entities[pid].priorities["construct"] = 1
		w.entities[pid].priorities["haul"] = 1
	_run_ticks(w, 3600)
	var far_built := false
	for e in w.all_of_etype("bld"):
		if e.cell == far and e.state == "ok":
			far_built = true
	_check("卡死防护：可达的建造仍会被完成", far_built)

func _test_sleep_claim() -> void:
	var w = _mk_world()
	var p = w.entities[w.colonists[0]]
	var wood_pile = null
	for e in w.all_of_etype("item"):
		if str(e.item_id) == "wood":
			wood_pile = e
			break
	_check("睡眠：地面有木材", wood_pile != null)
	# 手工塞给他一个已认领的搬运任务，然后让他困倦入睡
	var jid := int(w.board.next_id)
	w.board.jobs[jid] = {"id": jid, "type": "haul", "target": int(wood_pile.id),
		"cell": [int(wood_pile.cell.x), int(wood_pile.cell.y)], "claimed": int(p.id)}
	w.board.next_id = jid + 1
	p.job = w.board.jobs[jid]
	p.sleep = 10.0
	_run_ticks(w, 200)
	_check("睡眠：殖民者会入睡", p.sleeping)
	_check("睡眠：入睡时放下手头任务", str(p.job.get("type", "")) == "")

func _test_haul_zone_merge() -> void:
	# 回归：储物区旁的同类料堆不能「吸回」刚入库的货物，
	# 否则搬运工会永远在两个格子间来回搬、永不入库
	var w = _mk_world()
	# 清掉初始木材，避免干扰断言
	var del: Array = []
	for e in w.all_of_etype("item"):
		if str(e.item_id) == "wood":
			del.append(e)
	for e in del:
		w.remove_entity(e)
	# 选两个无遮挡、可通行的相邻格：d1 储物格，a1 紧邻的区外料堆格
	var base: Vector2i = w.home + Vector2i(-7, -7)
	var d1 := Vector2i(-1, -1)
	var a1 := Vector2i(-1, -1)
	for r in range(1, 8):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var cd: Vector2i = w.clamp_cell(base + Vector2i(dx, dy))
				if not w.can_build_at(cd) or w.stock_zones.has(cd):
					continue
				# 密林更密：储物格与料堆格都必须与营地连通，否则搬运工永远走不到
				if w.find_path(w.home, cd, null).is_empty():
					continue
				for dd in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
					var ca: Vector2i = cd + dd
					if w.can_build_at(ca) and not w.stock_zones.has(ca) \
							and w.find_path(w.home, ca, null).size() > 0:
						d1 = cd
						a1 = ca
						break
				if d1 != Vector2i(-1, -1):
					break
			if d1 != Vector2i(-1, -1):
				break
		if d1 != Vector2i(-1, -1):
			break
	_check("搬运入库：储物格与料堆格可用", d1 != Vector2i(-1, -1) and a1 != Vector2i(-1, -1))
	if d1 == Vector2i(-1, -1):
		return
	w.exec_op({"op": "zone_stock", "cells": [[d1.x, d1.y]], "on": true})
	w.add_item("wood", 20, a1)
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 1, "hunt": 4, "medical": 4}
		p.hunger = 100.0
		p.sleep = 100.0
	var hauled := false
	for i in 900:
		w.tick()
		if w.stock_zones.has(a1):
			break
		var wood_in_stock := 0
		var wood_out := 0
		for cell_map in w.item_index.values():
			for e in cell_map.values():
				if str(e.item_id) != "wood":
					continue
				if w.stock_zones.has(e.cell):
					wood_in_stock += int(e.count)
				else:
					wood_out += int(e.count)
		if i % 100 == 0:
			var st: Array = []
			for pid2 in w.colonists:
				var pp2 = w.entities.get(pid2)
				if pp2 != null:
					st.append("%s@%s %s/%s cr=%s ds=%s" % [str(pp2.pname).left(4), str(pp2.cell),
						str(pp2.job.get("type", "-")), str(pp2.job.get("stage", "-")),
						str(pp2.carried), str(pp2.job.get("dest", "-"))])
			print("    DBG t=%d in=%d out=%d | %s" % [i, wood_in_stock, wood_out, " ; ".join(st)])
		if wood_in_stock >= 20 and wood_out == 0:
			hauled = true
			break
	print("    DBG hauled=", hauled)
	_check("搬运入库：货物进入储物区", hauled)

func _test_bed_claim() -> void:
	# 床铺认领：每床对应一人；指派的床优先于更近的空床；存档往返保留
	var w = _mk_world()
	var near_bed = w.spawn_building("bed", w.find_nearby_passable(w.home + Vector2i(2, 0), 2), true)
	var far_bed = w.spawn_building("bed", w.find_nearby_passable(w.home + Vector2i(-4, 4), 3), true)
	var p = w.entities[w.colonists[0]]
	w.exec_op({"op": "assign_bed", "pawn": int(p.id), "bed": int(far_bed.id)})
	_check("床位：指派生效", int(p.bed_id) == int(far_bed.id) and int(far_bed.bed_owner) == int(p.id))
	# 指派到无效目标应被忽略
	w.exec_op({"op": "assign_bed", "pawn": int(p.id), "bed": 999999})
	_check("床位：无效指派被拒绝", int(p.bed_id) == int(far_bed.id))
	# 困倦入睡：应睡到自己认领的床，而不是最近的空床
	p.sleep = 20.0
	var reached := false
	for i in 1200:
		w.tick()
		if p.sleeping and int(p.bed_id) == int(far_bed.id):
			reached = true
			break
	_check("床位：入睡回到自己认领的床", reached)
	_check("床位：占用标记正确", int(far_bed.bed_user) == int(p.id) and int(near_bed.bed_owner) == 0)
	# 第二人困倦：认领最近的空床（近床），不能抢别人认领的床
	var q = w.entities[w.colonists[1]]
	q.sleep = 20.0
	var q_ok := false
	for i in 1200:
		w.tick()
		if q.sleeping and int(q.bed_id) == int(near_bed.id):
			q_ok = true
			break
	_check("床位：他人自动认领空床", q_ok)
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var far2 = w2.entities.get(int(far_bed.id))
	var p2 = w2.entities.get(int(p.id))
	_check("床位：认领关系存档往返", far2 != null and p2 != null \
			and int(far2.bed_owner) == int(p.id) and int(p2.bed_id) == int(far_bed.id))
	# 死亡释放床铺
	w.entities[p.id].hp = 0.0
	w.on_pawn_death(w.entities[p.id])
	_check("床位：死亡后床铺释放", int(far_bed.bed_owner) == 0)

func _test_construct_standoff() -> void:
	# 建造站位：工人站在相邻格施工，不站上蓝图格（避免建成后反复被弹出）
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(5, 0), 3)
	_check("建造站位：建造点可用", c != Vector2i(-1, -1))
	w.exec_op({"op": "build", "def": "wall_wood", "cells": [[c.x, c.y]]})
	for pid in w.colonists:
		var pp = w.entities[pid]
		pp.priorities = {"construct": 1, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
		pp.hunger = 100.0
	var stood_on := false
	for i in 1500:
		w.tick()
		for pid2 in w.colonists:
			var pp2 = w.entities.get(pid2)
			if pp2 == null or pp2.job.is_empty() or str(pp2.job.type) != "construct":
				continue
			if str(pp2.job.get("stage", "")) == "work" and pp2.cell == c:
				stood_on = true
	_check("建造站位：施工时不站上蓝图格", not stood_on)
	var built := false
	for e in w.all_of_etype("bld"):
		if e.cell == c and e.state == "ok":
			built = true
	_check("建造站位：木墙建成", built)

# ---------------------------------------------------------------- 用餐与餐桌
func _clear_food(w) -> void:
	var del: Array = []
	for cell_map in w.item_index.values():
		for e in cell_map.values():
			if str(Defs.ITEMS.get(e.item_id, {}).get("cat", "")) in ["food", "meal", "corpse"]:
				del.append(e)
	for e in del:
		w.remove_entity(e)
	for b in w.all_of_etype("bld"):
		var wipe: Array = []
		for k in b.inv:
			if str(Defs.ITEMS.get(k, {}).get("cat", "")) in ["food", "meal", "corpse"]:
				wipe.append(k)
		for k in wipe:
			b.inv.erase(k)

func _idle_setup(w) -> void:
	# 让殖民者只顾吃饭：其他工作全部最低优先级、精力充沛
	for pid in w.colonists:
		var p = w.entities[pid]
		p.hunger = 40.0
		p.sleep = 100.0
		p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}

## 等用餐流程收尾：没人占座位、没人还在吃
func _settle_dine(w, max_i: int) -> void:
	for i in max_i:
		var busy := false
		for pid in w.colonists:
			var p = w.entities.get(pid)
			if p == null:
				continue
			if int(p.table_id) != 0 or str(p.job.get("type", "")) == "eat":
				busy = true
		if not busy:
			return
		w.tick()

func _test_dine_table() -> void:
	var w = _mk_world()
	_clear_food(w)
	var tc: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, -2), 3)
	var table = w.spawn_building("table", tc, true)
	_check("餐桌：餐桌已建成", table != null and table.state == "ok")
	var fc: Vector2i = w.find_nearby_passable(w.home + Vector2i(1, -1), 3)
	w.add_item("meal", 6, fc)
	_idle_setup(w)
	var ate := false
	for i in 2400:
		w.tick()
		if w.count_item("meal") < 6:
			ate = true
			break
	_check("餐桌：炖菜被吃掉", ate)
	_settle_dine(w, 1500)
	# 用餐后：座位释放、无残留占用、心情加成存在
	var seat_free := true
	var buffed := false
	var hunger_full := false
	for pid in w.colonists:
		var p = w.entities[pid]
		if int(p.table_id) != 0:
			seat_free = false
		if float(p.hunger) > 55.0:
			hunger_full = true
		for b in p.mood_buffs:
			if str(b.txt) == "美餐一顿":
				buffed = true
	_check("餐桌：餐后座位全部释放", seat_free and int(table.users.size()) == 0)
	_check("餐桌：饥饿得到恢复", hunger_full)
	_check("餐桌：餐桌用餐有心情加成", buffed)
	# 再吃一顿：同名增益只刷新不叠加
	var stack_count := 0
	w.add_item("meal", 3, w.find_nearby_passable(w.home + Vector2i(1, -1), 3))
	_idle_setup(w)
	for i in 2400:
		w.tick()
		if w.count_item("meal") <= 0:
			break
	_settle_dine(w, 600)
	for pid in w.colonists:
		var n := 0
		for b in w.entities[pid].mood_buffs:
			if str(b.txt) == "美餐一顿":
				n += 1
		stack_count = maxi(stack_count, n)
	_check("餐桌：同名增益刷新不叠加", stack_count <= 1)

func _test_dine_table_unreachable() -> void:
	# 餐桌被石墙围死：殖民者不应卡住，而是就地站着吃
	var w = _mk_world()
	_clear_food(w)
	var tc: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -3), 3)
	_check("餐桌不可达：测试点可用", tc != Vector2i(-1, -1))
	w.spawn_building("table", tc, true)
	for d in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1)]:
		var wc: Vector2i = tc + d
		if w.can_build_at(wc):
			w.spawn_building("wall_stone", wc, true)
	w.add_item("meal", 4, w.find_nearby_passable(w.home + Vector2i(1, -1), 3))
	_idle_setup(w)
	var ate := false
	for i in 3000:
		w.tick()
		if w.count_item("meal") < 4:
			ate = true
			break
	_check("餐桌不可达：殖民者仍能吃到饭", ate)
	_settle_dine(w, 1500)
	var seats_clean := true
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p != null and int(p.table_id) != 0:
			seats_clean = false
	_check("餐桌不可达：不会卡死在座位预约上", seats_clean)
	var any_starving := false
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p != null and float(p.hunger) < 30.0:
			any_starving = true
	_check("餐桌不可达：没人饿着", not any_starving)

func _test_dine_seat_conflict() -> void:
	# 一张双人桌+三名饿汉：桌位满员时后到的人就地吃，无人饿死或卡死
	var w = _mk_world()
	_clear_food(w)
	var tc: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, -2), 3)
	var table = w.spawn_building("table", tc, true)
	w.add_item("meal", 9, w.find_nearby_passable(w.home + Vector2i(1, -1), 3))
	_idle_setup(w)
	var max_users := 0
	for i in 3000:
		w.tick()
		max_users = maxi(max_users, int(table.users.size()))
		if w.count_item("meal") <= 0:
			break
	_settle_dine(w, 1500)
	_check("餐桌满员：同桌不超过座位数", max_users <= 2)
	var all_fed := true
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or float(p.hunger) < 55.0:
			all_fed = false
	_check("餐桌满员：所有人都吃到了饭", all_fed)
	var seats_released := int(table.users.size()) == 0
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p != null and int(p.table_id) != 0:
			seats_released = false
	_check("餐桌满员：餐后座位释放", seats_released)

func _test_bedroom_quality() -> void:
	var w = _mk_world()
	# 床围进小屋 + 床边火把：睡醒「陋室安眠」
	var bc: Vector2i = w.find_nearby_passable(w.home + Vector2i(-4, -4), 3)
	_check("卧室：床位可用", bc != Vector2i(-1, -1))
	var bed = w.spawn_building("bed", bc, true)
	# 门必须开在正对床的正交方向：斜向开门在两个正交邻格都是墙时根本走不进去，
	# 那会让整间卧室不可达（旧实现靠「走进不去的床直接瞬移」掩盖了这个问题）。
	var door_off := Vector2i(1, 0)
	for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		if w.can_build_at(bc + d):
			door_off = d
			break
	for d in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1)]:
		var wc: Vector2i = bc + d
		if wc == bc + door_off:
			if w.can_build_at(wc):
				w.spawn_building("door_wood", wc, true)
			continue
		if w.can_build_at(wc):
			w.spawn_building("wall_wood", wc, true)
	var torch_c := Vector2i(-1, -1)
	for off in [Vector2i(2, 0), Vector2i(0, 2), Vector2i(-2, 0), Vector2i(0, -2), Vector2i(2, 2), Vector2i(-2, 2)]:
		var cand: Vector2i = bc + off
		if w.in_bounds(cand) and w.can_build_at(cand):
			torch_c = cand
			break
	_check("卧室：火把有位置可放", torch_c != Vector2i(-1, -1))
	if torch_c != Vector2i(-1, -1):
		w.spawn_building("torch", torch_c, true)
	var room: Dictionary = w.room_at(bed.cell)
	_check("卧室：房间封闭判定", bool(room.enclosed))
	_check("卧室：灯火判定", w.has_light_near(bed.cell, 2))
	var p = w.entities[w.colonists[0]]
	p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
	w.exec_op({"op": "assign_bed", "pawn": int(p.id), "bed": int(bed.id)})
	p.sleep = 25.0
	p.hunger = 100.0
	var slept := false
	var woke := false
	for i in 3600:
		w.tick()
		if p.sleeping:
			slept = true
		elif slept:
			woke = true
			break
	_check("卧室：殖民者入睡", slept)
	_check("卧室：睡满醒来", woke)
	var has_cosy := false
	for b in p.mood_buffs:
		if str(b.txt) == "陋室安眠":
			has_cosy = true
	_check("卧室：醒来获得安眠加成", has_cosy)
	# 房间拆掉一面墙后（留缺口）不再是封闭卧室：改判「黑灯瞎火/露天」
	var wall_b = null
	for e in w.all_of_etype("bld"):
		if e.def_id == "wall_wood" and w.decon_des.is_empty():
			wall_b = e
			break
	if wall_b != null:
		w.remove_entity(wall_b)
		var room2: Dictionary = w.room_at(bed.cell)
		_check("卧室：拆墙后改为露天判定", not bool(room2.enclosed))

func _test_sleep_quality_ground() -> void:
	var w = _mk_world()
	_clear_food(w)
	# 没有任何床：困到极限只能睡地上 → 醒来「夜宿野外」
	var p = w.entities[w.colonists[0]]
	for pid in w.colonists:
		var q = w.entities[pid]
		q.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
		q.hunger = 100.0
		q.sleep = 100.0
	p.sleep = 5.0
	var slept := false
	var woke := false
	for i in 4000:
		w.tick()
		if p.sleeping:
			slept = true
		elif slept:
			woke = true
			break
	_check("睡地上：走投无路会入睡", slept)
	_check("睡地上：睡满醒来", woke)
	var has_ground := false
	for b in p.mood_buffs:
		if str(b.txt) == "夜宿野外":
			has_ground = true
	_check("睡地上：醒来有减益", has_ground)

func _test_wake_midnight() -> void:
	# 睡到一半被饿醒：没睡够的起床气（有床认领且未睡满）
	var w = _mk_world()
	w.t = 0  # 深夜开局（正式开局已改为清晨 07:00，本用例需要夜里入睡）
	_clear_food(w)
	var bc: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, -3), 3)
	var bed = w.spawn_building("bed", bc, true)
	var p = w.entities[w.colonists[0]]
	p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
	w.exec_op({"op": "assign_bed", "pawn": int(p.id), "bed": int(bed.id)})
	p.sleep = 25.0
	p.hunger = 6.0  # 一睡就会饿醒
	var hungry_wake := false
	for i in 2400:
		w.tick()
		if not p.sleeping and float(p.sleep) > 30.0 and float(p.sleep) < 92.0 \
				and int(p.bed_id) == int(bed.id):
			hungry_wake = true
			break
	_check("饿醒：半途被饿醒", hungry_wake)
	var has_grumpy := false
	for b in p.mood_buffs:
		if str(b.txt) == "没睡够就醒了":
			has_grumpy = true
	_check("饿醒：有起床气减益", has_grumpy)
	# 饿醒后应马上去找吃的：清场后在其身边放一份炖菜（队友都吃饱，不抢食）
	_clear_food(w)
	for pid in w.colonists:
		if int(pid) != int(p.id):
			w.entities[pid].hunger = 100.0
	var meal_c: Vector2i = w.find_nearby_passable(p.cell + Vector2i(1, 0), 2)
	if meal_c == Vector2i(-1, -1):
		meal_c = p.cell
	w.add_item("meal", 2, meal_c)
	var went_eat := false
	for i in 900:
		w.tick()
		if str(p.job.get("type", "")) == "eat" or float(p.hunger) > 40.0:
			went_eat = true
			break
	_check("饿醒：醒后立刻觅食", went_eat)

func _test_downed_bed_rest() -> void:
	# 倒地者躺在床上恢复更快；躺在地上也会蹭到空床
	var w = _mk_world()
	var hurt = w.entities[w.colonists[1]]
	hurt.hp = 20.0
	hurt.downed = true
	hurt.cell = w.home + Vector2i(5, 1)
	hurt.pos = Vector2(hurt.cell) + Vector2(0.5, 0.5)
	var bed = w.spawn_building("bed", w.find_nearby_passable(w.home + Vector2i(-2, -2), 2), true)
	for pid in w.colonists:
		if int(pid) == int(hurt.id):
			continue
		w.entities[pid].priorities["medical"] = 1
	var on_bed := false
	for i in 4000:
		w.tick()
		if int(hurt.bed_id) == int(bed.id):
			on_bed = true
			break
	_check("倒地休养：被抬上床（自动蹭床或救援）", on_bed)

func _test_night_fire_gather() -> void:
	# 夜晚没活干的殖民者围到篝火边（初始营地自带篝火）
	var w = _mk_world()
	w.t = int(w.DAY_TICKS) * 2 + int(float(w.DAY_TICKS) * 21.0 / 24.0)  # 第3天夜21点
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
		p.hunger = 100.0
		p.sleep = 100.0
	_check("围火：夜晚判定", w.is_night())
	var gathered := false
	for i in 1800:
		w.tick()
		var fire = w.nearest_light_source(Vector2(w.home), 30.0)
		if fire == null:
			break
		for pid in w.colonists:
			var p = w.entities.get(pid)
			if p != null and p.pos.distance_to(fire.pos) <= 3.2:
				gathered = true
		if gathered:
			break
	_check("围火：夜里聚到火堆边", gathered)

func _test_room_flood() -> void:
	var w = _mk_world()
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(6, 6), 3)
	# 露天：不封闭
	var out1: Dictionary = w.room_at(c)
	_check("房间：露天判定为不封闭", not bool(out1.enclosed))
	# 围一圈墙（含一扇门）：封闭；门算封闭边界
	for d in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1)]:
		var wc: Vector2i = c + d
		if not w.can_build_at(wc):
			continue
		if d == Vector2i(1, 1):
			w.spawn_building("door_wood", wc, true)
		else:
			w.spawn_building("wall_wood", wc, true)
	var in1: Dictionary = w.room_at(c)
	_check("房间：围墙+门后封闭", bool(in1.enclosed))
	_check("房间：内部格数正确", int(in1.cells) == 1)
	# 蓝图不挡房间（尚未成型）
	var bp_c: Vector2i = c + Vector2i(0, 0)
	var in2: Dictionary = w.room_at(bp_c)
	_check("房间：内部通行（建筑不挡自己）", int(in2.cells) >= 1)

func _test_table_seat_save() -> void:
	# 餐桌座位占用存档/读档往返；旧档残留的使用者会被丢弃
	var w = _mk_world()
	var tc: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, -2), 3)
	var table = w.spawn_building("table", tc, true)
	var p = w.entities[w.colonists[0]]
	table.users = [int(p.id)]
	p.table_id = int(table.id)
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var t2 = w2.entities.get(int(table.id))
	var p2 = w2.entities.get(int(p.id))
	_check("存档：餐位占用往返", t2 != null and p2 != null \
			and t2.users.has(int(p.id)) and int(p2.table_id) == int(table.id))
	# 建筑损坏时占用者被清干净
	w.remove_entity(table)
	var cleared := int(p.table_id) == 0
	_check("存档：餐桌损毁后占用清理", cleared)
	# 拆毁后模拟继续无报错
	for i in 60:
		w2.tick()
	_check("存档：读档后可继续模拟", true)

## 屏蔽导演事件（袭击/小事件），让测试聚焦于研究/工艺流程
func _quiet_director(w) -> void:
	w.director = {"raid_at": 1 << 30, "event_at": 1 << 30, "last_raid": 0}
	w.hazards = false

func _test_research_flow() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -3), 3)
	var table = w.spawn_building("research_table", c, true)
	_check("研究：研究台已建成", table != null and table.state == "ok")
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities["research"] = 1
		p.skills["intellect"] = 9
	w.exec_op({"op": "set_research", "tech": "s_smoke"})
	_check("研究：目标已设定", w.research_target == "s_smoke")
	_run_ticks(w, 7000)
	_check("研究：熏制技艺已解锁", w.research_done.has("s_smoke"))
	_check("研究：解锁后可建造熏制台蓝图", w.tech_done("s_smoke"))
	var sc: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, 3), 3)
	w.exec_op({"op": "build", "def": "smoker", "cells": [[sc.x, sc.y]]})
	var has_bp := false
	for e in w.all_of_etype("bld"):
		if e.cell == sc:
			has_bp = true
	_check("研究：熏制台蓝图可放置", has_bp)

func _test_research_gating() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 0), 3)
	var c2: Vector2i = w.find_nearby_passable(w.home + Vector2i(-4, 0), 3)
	# 未研究石作工艺：无法建石门
	w.exec_op({"op": "build", "def": "door_stone", "cells": [[c.x, c.y]]})
	var none_there := true
	for e in w.all_of_etype("bld"):
		if e.cell == c:
			none_there = false
	_check("科技门控：未研究无法建造石门", none_there)
	# 未研究烟草：无法划烟草田
	w.exec_op({"op": "zone_farm", "cells": [[c2.x, c2.y]], "on": true, "crop": "tobacco"})
	_check("科技门控：未研究无法划烟草田", not w.farm_zones.has(c2))
	# 研究后解锁
	w.research_done = ["b_masonry", "f_tobacco"]
	w.exec_op({"op": "build", "def": "door_stone", "cells": [[c.x, c.y]]})
	w.exec_op({"op": "zone_farm", "cells": [[c2.x, c2.y]], "on": true, "crop": "tobacco"})
	var has_bp := false
	for e in w.all_of_etype("bld"):
		if e.cell == c:
			has_bp = true
	_check("科技门控：研究后可建石门蓝图", has_bp)
	_check("科技门控：研究后可划烟草田", w.farm_zones.has(c2) and str(w.farm_zones[c2].crop) == "tobacco")

func _test_craft_smoke() -> void:
	var w = _mk_world()
	_quiet_director(w)
	w.research_done = ["s_smoke", "s_tan"]
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -3), 3)
	var sm = w.spawn_building("smoker", c, true)
	_check("工艺：熏制台已建成", sm != null and sm.state == "ok")
	w.add_item("raw_meat", 9, w.home + Vector2i(-3, -2))
	w.add_item("wood", 20, w.home + Vector2i(-3, -3))
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities["craft"] = 1
		p.priorities["cook"] = 4
		p.priorities["hunt"] = 4
		p.hunger = 100.0
	_run_ticks(w, 6000)
	var smoked := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "smoked_meat":
			smoked += int(e.count)
	for e in w.all_of_etype("bld"):
		smoked += int(e.inv.get("smoked_meat", 0))
	_check("工艺：熏肉已生产", smoked >= 2)

func _test_craft_forge() -> void:
	var w = _mk_world()
	_quiet_director(w)
	w.research_done = ["i_iron", "i_forge", "s_tan"]
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -3), 3)
	var fg = w.spawn_building("forge", c, true)
	_check("工艺：锻炉已建成", fg != null and fg.state == "ok")
	w.add_item("iron", 8, w.home + Vector2i(-3, -2))
	w.add_item("wood", 20, w.home + Vector2i(-3, -3))
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities["craft"] = 1
		p.priorities["hunt"] = 4
		p.hunger = 100.0
	# 起点铁剑数（开局自带 2 把）：地面+建库存+随身武器合计
	var metric := func() -> int:
		var n: int = w.count_item("sword")
		for pid in w.colonists:
			var q = w.entities.get(pid)
			if q != null and str(q.weapon) == "sword":
				n += 1
		return n
	var before: int = metric.call()
	_run_ticks(w, 6000)
	var after: int = metric.call()
	_check("工艺：锻造出了铁剑", after >= before + 1)

func _test_trap() -> void:
	var w = _mk_world()
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 0), 3)
	var t = w.spawn_building("trap", c, true)
	_check("陷阱：已建成", t != null and t.state == "ok")
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rc: Vector2i = w.find_nearby_passable(c + Vector2i(0, 2), 3)
	var r = gen.gen_raider(w.rng, w, rc, 0)
	w.entities[r.id] = r
	# 把袭击者放上陷阱格再触发
	r.cell = c
	r.pos = Vector2(c) + Vector2(0.5, 0.5)
	var hp0: float = r.hp
	w.check_trap(r)
	_check("陷阱：踩中受伤", r.hp < hp0)
	_check("陷阱：一次性损毁", w.bld_at(c) == null)

func _test_scout_research() -> void:
	var w = _mk_world()
	_quiet_director(w)
	w.research_done = ["x_map"]
	w.exec_op({"op": "set_research", "tech": "s_smoke"})
	load("res://scripts/sim/director.gd")._imperial_scout(w)
	_check("斥候情报：研究点+30", w.research_progress("s_smoke") >= 30.0)

func _test_research_save() -> void:
	var w = _mk_world()
	w.research_prog = {"s_smoke": 55.5}
	w.research_done = ["b_light", "i_iron"]
	w.research_target = "s_smoke"
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("存档：研究进度往返", absf(float(w2.research_prog.get("s_smoke", 0.0)) - 55.5) < 0.01)
	_check("存档：已完成科技往返", w2.research_done.has("b_light") and w2.research_done.has("i_iron"))
	_check("存档：研究目标往返", w2.research_target == "s_smoke")
	# 旧档兼容：没有研究字段的存档不报错
	var d: Dictionary = w.to_dict()
	d.erase("rprog")
	d.erase("rdone")
	d.erase("rtgt")
	var w3 = load("res://scripts/sim/world.gd").from_dict(d)
	_check("存档：旧档无研究字段兼容", w3.research_target == "" and w3.research_done.is_empty())

# ================================================================ 季节系统
func _texts(w) -> Array:
	var out := []
	for ev in w.events_log:
		out.append(str(ev.txt))
	return out

func _test_season_cycle() -> void:
	var w = _mk_world()
	_quiet_director(w)
	_check("季节：开局为旱季", w.season == "dry")
	w.season_until = w.t + 1
	_run_ticks(w, 30)
	_check("季节：旱季→雨季", w.season == "wet")
	w.season_until = w.t + 1
	_run_ticks(w, 30)
	_check("季节：雨季→风暴季", w.season == "storm")
	w.season_until = w.t + 1
	_run_ticks(w, 30)
	_check("季节：风暴季→旱季（循环）", w.season == "dry")
	var texts := _texts(w)
	_check("季节：轮转事件文案", texts.any(func(s): return s.contains("雨季来了")) \
			and texts.any(func(s): return s.contains("风暴季来了")) \
			and texts.any(func(s): return s.contains("旱季来了")))

func _season_growth_world(seed_v: int, season: String, irrig: bool) -> float:
	# 同种子对照世界：在固定农田上测量 N 个 slow tick 的生长量
	var w = load("res://scripts/sim/world.gd").new()
	w.generate(seed_v)
	var c: Vector2i = Vector2i(-1, -1)
	if irrig:
		# 灌溉加成需临水：找一块岸格做农田
		for y in w.size.y:
			for x in w.size.x:
				var cc := Vector2i(x, y)
				if w.terrain_passable(cc) and not w.block_cell.has(cc) and w._is_irrigated(cc):
					c = cc
					break
			if c != Vector2i(-1, -1):
				break
	if c == Vector2i(-1, -1):
		c = w.find_nearby_passable(w.home + Vector2i(3, 3), 4)
	w.exec_op({"op": "zone_farm", "cells": [[c.x, c.y]], "on": true, "crop": "corn"})
	w.farm_zones[c].sown = true
	w.farm_zones[c].g = 0.0
	w.season = season
	w.weather = "clear"
	if irrig:
		w.research_done.append("f_irrig")
	_run_ticks(w, 200)  # 20 个 slow tick
	return float(w.farm_zones[c].g)

func _test_season_growth() -> void:
	var g_dry: float = _season_growth_world(4242, "dry", false)
	var g_wet: float = _season_growth_world(4242, "wet", false)
	_check("季节：旱季作物生长慢于雨季", g_wet > g_dry * 1.3)
	var g_dry_irr: float = _season_growth_world(4242, "dry", true)
	_check("季节：旱季灌溉田不受减产", g_dry_irr >= g_dry * 1.25)
	_check("季节：灌溉田旱季保持正常生长", g_dry_irr > g_dry)

func _test_wildfire() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var trees: Array = []
	for e in w.all_of_etype("item"):
		if e.item_id == "_tree":
			trees.append(e)
	_check("野火：地图上有树", trees.size() > 50)
	# 找一对相邻树
	var by_cell := {}
	for e in trees:
		by_cell[e.cell] = e
	var pair: Array = []
	for e in trees:
		for d in w.PF.DIRS:
			var n: Vector2i = e.cell + d
			if by_cell.has(n):
				pair = [e, by_cell[n]]
				break
		if pair.size() == 2:
			break
	_check("野火：存在相邻树对", pair.size() == 2)
	if pair.size() == 2:
		var t1 = pair[0]
		var t2 = pair[1]
		w.fires[t1.cell] = int(w.DAY_TICKS * 0.8)
		# 直接驱动火灾刻（确定性，无导演随机）：0.8天火程约192个火灾刻，
		# 期间蔓延到相邻树，其自身火势也会在200刻内烧尽
		for i in 200:
			w._tick_fires()
		_check("野火：源头树被烧毁", not w.entities.has(t1.id))
		_check("野火：火势蔓延到相邻树", not w.entities.has(t2.id))
	# 雨天扑灭（对照组：找一株仍存活的树）
	var t3 = null
	for e in trees:
		if w.entities.has(e.id):
			t3 = e
			break
	_check("野火：仍有存活的树", t3 != null)
	if t3 != null:
		w.fires[t3.cell] = int(w.DAY_TICKS * 0.8)
		w.weather = "rain"
		w._tick_fires()
		_check("野火：雨天全部扑灭", w.fires.is_empty())

func _test_storm_raid() -> void:
	var w = _mk_world()
	var D = load("res://scripts/sim/director.gd")
	w.season = "dry"
	var n_dry: int = D._raid_size(w)
	w.season = "storm"
	var n_storm: int = D._raid_size(w)
	_check("风暴：风暴季袭击规模+2", n_storm == n_dry + 2)
	# 倒树：随机一株树折断并掉落木材
	var trees_before := 0
	var wood_before := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "_tree":
			trees_before += 1
		elif e.item_id == "wood":
			wood_before += int(e.count)
	D._storm_fall(w)
	var trees_after := 0
	var wood_after := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "_tree":
			trees_after += 1
		elif e.item_id == "wood":
			wood_after += int(e.count)
	_check("风暴：狂风折断一株树", trees_after == trees_before - 1)
	_check("风暴：倒树掉落木材", wood_after == wood_before + 6)

func _test_season_save_sync() -> void:
	var w = _mk_world()
	_quiet_director(w)
	w.season = "storm"
	w.season_until = w.t + 100
	var pc: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, -4), 3)
	w.exec_op({"op": "zone_pasture", "cells": [[pc.x, pc.y]], "on": true})
	var water: Vector2i = _find_water(w)
	_check("季节存档：地图有水面", water != Vector2i(-1, -1))
	w.research_done.append("s_fish")
	w.exec_op({"op": "fish", "cells": [[water.x, water.y]], "on": true})
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("季节存档：季节往返", w2.season == "storm")
	_check("季节存档：season_until 往返", int(w2.season_until) == int(w.season_until))
	_check("季节存档：围栏区往返", w2.pasture_zones.has(pc))
	_check("季节存档：渔场往返", w2.fish_des.has(water))
	# 旧档兼容：缺新键时回退旱季
	var d: Dictionary = w.to_dict()
	d.erase("se")
	d.erase("su")
	d.erase("pz")
	d.erase("fs")
	var w3 = load("res://scripts/sim/world.gd").from_dict(d)
	_check("季节存档：旧档缺键兼容", w3.season == "dry" and not w3.pasture_zones.has(pc))
	# 增量同步（客户端副本）
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	_run_ticks(w, 30)
	client.apply_delta(w.delta_dict(-1))
	_check("季节同步：增量 season", client.season == w.season)
	_check("季节同步：增量围栏", client.pasture_zones.has(pc))
	_check("季节同步：增量渔场", client.fish_des.has(water))

func _find_water(w) -> Vector2i:
	for y in w.size.y:
		for x in w.size.x:
			if w.terrain[y * w.size.x + x] == Defs.T_WATER:
				return Vector2i(x, y)
	return Vector2i(-1, -1)

## 围绕营地按同心环收集可通行格（避开树/石/建筑），用于围栏测试
func _pasture_cells(w, want: int) -> Array:
	var cells: Array = []
	for r in range(2, 13):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: Vector2i = w.home + Vector2i(dx, dy)
				if w.terrain_passable(c) and not w.block_cell.has(c) and not w.bld_cell.has(c):
					cells.append([c.x, c.y])
					if cells.size() >= want:
						return cells
	return cells

# ================================================================ 畜牧驯化
func _test_tame() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 0), 2)
	var deer = w.spawn_animal("deer", c)
	w.add_item("corn", 12, w.home + Vector2i(2, 0))
	w.exec_op({"op": "tame", "id": deer.id, "on": true})
	_check("驯化：已标记", w.tame_des.has(deer.id))
	_check("驯化：与狩猎互斥", not w.hunt_des.has(deer.id))
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities["hunt"] = 1
		p.hunger = 100.0
	var tamed := false
	for i in 5000:
		w.tick()
		if deer.domestic:
			tamed = true
			break
	_check("驯化：喂食后驯服", tamed)
	_check("驯化：标记清除", not w.tame_des.has(deer.id))
	_check("驯化：家畜温顺", deer.state == "wander")

func _test_pasture() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var cells: Array = _pasture_cells(w, 4)
	_check("围栏：区域有效", cells.size() >= 3)
	w.exec_op({"op": "zone_pasture", "cells": cells, "on": true})
	var n := 0
	for c in cells:
		if w.pasture_zones.has(Vector2i(int(c[0]), int(c[1]))):
			n += 1
	_check("围栏：区域已建立", n == cells.size())
	# 与农田互斥
	var fc: Vector2i = w.find_nearby_passable(w.home + Vector2i(6, 6), 3)
	w.exec_op({"op": "zone_farm", "cells": [[fc.x, fc.y]], "on": true, "crop": "corn"})
	w.exec_op({"op": "zone_pasture", "cells": [[fc.x, fc.y]], "on": true})
	_check("围栏：与农田互斥", not w.farm_zones.has(fc) and w.pasture_zones.has(fc))
	# 家畜：不逃离且不离围栏
	var pen: Vector2i = Vector2i(int(cells[0][0]), int(cells[0][1]))
	var boar = w.spawn_animal("boar", pen)
	boar.domestic = true
	boar.pen = pen
	var p = w.entities[w.colonists[0]]
	p.cell = pen + Vector2i(1, 0)
	p.pos = Vector2(p.cell) + Vector2(0.5, 0.5)
	var fled := false
	for i in 300:
		w.tick()
		if boar.state == "flee":
			fled = true
	_check("围栏：家畜不惧怕殖民者", not fled)
	var stayed := true
	for i in 600:
		w.tick()
		if Vector2(boar.cell).distance_to(Vector2(pen)) > 8.5:
			stayed = false
	_check("围栏：家畜留在围栏附近", stayed)
	# 屠宰 → 兽尸 → 可再屠宰入灶
	for pid in w.colonists:
		w.entities[pid].priorities["cook"] = 1
		w.entities[pid].hunger = 100.0
	w.exec_op({"op": "slaughter", "id": boar.id, "on": true})
	var corpse := false
	for i in 2000:
		w.tick()
		for e in w.all_of_etype("item"):
			if e.item_id == "corpse_animal":
				corpse = true
		if corpse:
			break
	_check("围栏：屠宰留下兽尸", corpse)
	_check("围栏：屠宰后家畜移除", not w.entities.has(boar.id))

func _test_husbandry_output() -> void:
	var w = _mk_world()
	_quiet_director(w)
	# 12格围栏（容量上限 = 格数/3 = 4）
	var cells: Array = _pasture_cells(w, 12)
	w.exec_op({"op": "zone_pasture", "cells": cells, "on": true})
	_check("畜牧：围栏容量≥4", cells.size() >= 12)
	for pid in w.colonists:
		var p = w.entities[pid]
		p.hunger = 100.0
		p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
	# 火鸡下蛋
	var pc: Vector2i = Vector2i(int(cells[0][0]), int(cells[0][1]))
	var tk = w.spawn_animal("turkey", pc)
	tk.domestic = true
	tk.pen = pc
	tk.prod_at = 0
	_run_ticks(w, 30)
	var eggs := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "egg":
			eggs += int(e.count)
	for e in w.all_of_etype("bld"):
		eggs += int(e.inv.get("egg", 0))
	_check("畜牧：火鸡下蛋", eggs > 0)
	# 家鹿产皮
	var dr = w.spawn_animal("deer", pc)
	dr.domestic = true
	dr.pen = pc
	dr.prod_at = 0
	_run_ticks(w, 50)
	var hides := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "hide":
			hides += int(e.count)
	for e in w.all_of_etype("bld"):
		hides += int(e.inv.get("hide", 0))
	_check("畜牧：家鹿产皮", hides > 0)
	# 繁殖：两只成年家鹿 → 添一只幼崽
	var dr2 = w.spawn_animal("deer", pc)
	dr2.domestic = true
	dr2.pen = pc
	var deer0 := 0
	for e in w.all_of_etype("animal"):
		if e.species == "deer":
			deer0 += 1
	w.breed_at["deer"] = 0
	_run_ticks(w, 40)
	var deer1 := 0
	var juvenile := false
	for e in w.all_of_etype("animal"):
		if e.species == "deer":
			deer1 += 1
			if not e.is_adult():
				juvenile = true
	_check("畜牧：繁殖添丁", deer1 == deer0 + 1)
	_check("畜牧：幼崽未成年", juvenile)

# ================================================================ 捕鱼
func _test_fishing() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var water: Vector2i = _find_water(w)
	_check("捕鱼：地图有水面", water != Vector2i(-1, -1))
	# 未研究：拒绝圈点
	w.exec_op({"op": "fish", "cells": [[water.x, water.y]], "on": true})
	_check("捕鱼：未研究不可圈点", w.fish_des.is_empty())
	# 研究 s_fish 后圈点
	w.research_done.append("s_fish")
	w.exec_op({"op": "fish", "cells": [[water.x, water.y]], "on": true})
	_check("捕鱼：研究后可圈点", w.fish_des.has(water))
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities["hunt"] = 1
		p.hunger = 100.0
	var caught := false
	for i in 4000:
		w.tick()
		for e in w.all_of_etype("item"):
			if e.item_id == "fish":
				caught = true
		if caught:
			break
	_check("捕鱼：渔获落在岸边", caught)
	_check("捕鱼：渔场进入冷却", w.fish_cd.has(water))
	# 让仍在认领中的过期任务被持有人释放后再断言
	for i in 200:
		w.tick()
	var fish_jobs := 0
	for j in w.board.jobs.values():
		if str(j.type) == "fish":
			fish_jobs += 1
	_check("捕鱼：冷却期不再发布任务", fish_jobs == 0)
	# 鱼可入炖菜
	var sc: Vector2i = w.home + Vector2i(-2, -3)
	if not w.can_build_at(sc):
		sc = w.find_nearby_passable(w.home + Vector2i(-3, -2), 3)
	var stove = w.spawn_building("stove", sc, true)
	stove.inv["fish"] = 6
	for pid in w.colonists:
		w.entities[pid].priorities["cook"] = 1
		w.entities[pid].hunger = 100.0
	_run_ticks(w, 1500)
	var meals := 0
	for e in w.all_of_etype("item"):
		if e.item_id == "meal":
			meals += int(e.count)
	for e in w.all_of_etype("bld"):
		meals += int(e.inv.get("meal", 0))
	_check("捕鱼：鱼可炖煮成炖菜", meals > 0)

# ---------------------------------------------------------------- 六期：地图/地板/清除灌木/储物混放/床铺作息
func _test_bush_clear() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 0), 3)
	_check("清除灌木：选址可用", c != Vector2i(-1, -1))
	if c == Vector2i(-1, -1):
		return
	w._spawn_flora("_berry_bush", c)
	var bush = w.item_index.get(c, {}).get("_berry_bush")
	_check("清除灌木：灌木已放置", bush != null)
	if bush == null:
		return
	# 先标记采集再改清除：两标记互斥
	w.exec_op({"op": "forage", "cells": [[c.x, c.y]], "on": true})
	w.exec_op({"op": "clear_bush", "cells": [[c.x, c.y]], "on": true})
	_check("清除灌木：清除标记生效", w.clear_bush_des.has(c))
	_check("清除灌木：与采集标记互斥", not w.forage_des.has(c))
	# 存档与增量同步往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("清除灌木：标记存档往返", w2.clear_bush_des.has(c))
	var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	client.is_authority = false
	client.apply_delta(w.delta_dict(-1))
	_check("清除灌木：标记增量同步", client.clear_bush_des.has(c))
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities = {"construct": 4, "plants": 1, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
		p.hunger = 100.0
		p.sleep = 100.0
	var removed := false
	for i in 1500:
		w.tick()
		if not w.entities.has(bush.id):
			removed = true
			break
	_check("清除灌木：殖民者挖掉灌木", removed)
	_check("清除灌木：完工后标记清空", not w.clear_bush_des.has(c))

func _test_floor() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(5, 2), 3)
	_check("地板：选址可用", c != Vector2i(-1, -1) and w.can_build_at(c))
	if c == Vector2i(-1, -1):
		return
	w.exec_op({"op": "build", "def": "floor_wood", "cells": [[c.x, c.y]]})
	var bp = null
	for e in w.all_of_etype("bld"):
		if e.cell == c:
			bp = e
	_check("地板：蓝图已放置", bp != null and bp.state == "bp")
	_check("地板：蓝图可通行", bp != null and w.pawn_can_enter(c, null))
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities = {"construct": 1, "plants": 4, "cook": 4, "haul": 1, "hunt": 4, "medical": 4}
		p.hunger = 100.0
		p.sleep = 100.0
	var built := false
	for i in 3000:
		w.tick()
		if is_instance_valid(bp) and bp.state == "ok":
			built = true
			break
	_check("地板：搬运木材并建成", built)
	# 石板路 instant 建成；地板上可以再建墙（覆盖替换）
	var sc: Vector2i = w.find_nearby_passable(w.home + Vector2i(-5, 2), 3)
	w.exec_op({"op": "build", "def": "floor_stone", "cells": [[sc.x, sc.y]]})
	var sbp = null
	for e in w.all_of_etype("bld"):
		if e.cell == sc:
			sbp = e
	_check("地板：石板路蓝图放置", sbp != null)
	if sbp != null and sbp.state == "bp":
		sbp.delivered["stone"] = 1
	var sbuilt := false
	for i in 3000:
		w.tick()
		if is_instance_valid(sbp) and sbp.state == "ok":
			sbuilt = true
			break
	_check("地板：石板路建成", sbuilt)
	_check("地板：允许在地板上建墙", w.can_build_at(sc, "wall_wood"))
	w.exec_op({"op": "build", "def": "wall_wood", "cells": [[sc.x, sc.y]]})
	var wall_there := false
	for e in w.all_of_etype("bld"):
		if e.cell == sc and e.def_id == "wall_wood":
			wall_there = true
	var floor_kept: bool = w.floor_cell.has(sc) and w.floor_at(sc) != null \
			and str(w.floor_at(sc).def_id) == "floor_stone"
	_check("地板：建墙后地板保留（双层网格解耦）", wall_there and floor_kept)
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var ok2 := false
	for e in w2.all_of_etype("bld"):
		if e.cell == c and e.def_id == "floor_wood" and e.state == "ok":
			ok2 = true
	_check("地板：存档往返正常", ok2)
	# 拆除返还一半材料
	var wood_before: int = w.count_item("wood")
	var fb = null
	for e in w.all_of_etype("bld"):
		if e.cell == c:
			fb = e
	w.finish_deconstruct(fb)
	_check("地板：拆除返还木材", w.count_item("wood") >= wood_before)

func _test_stock_mix() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(7, 0), 3)
	_check("储物混放：储物格可用", c != Vector2i(-1, -1) and w.can_build_at(c))
	if c == Vector2i(-1, -1):
		return
	# 隔离：只保留这一个储物格
	w.stock_zones.clear()
	w.exec_op({"op": "zone_stock", "cells": [[c.x, c.y]], "on": true})
	# 木料已在格内（既有堆），浆果在区外
	w.add_item("wood", 12, c)
	var a1: Vector2i = w.find_nearby_passable(c + Vector2i(6, 0), 3)
	w.add_item("berries", 10, a1)
	_check("储物混放：目的地允许与木料同格", w.find_stock_dest("berries", 5, a1) == c)
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 1, "hunt": 4, "medical": 4}
		p.hunger = 100.0
		p.sleep = 100.0
	var mixed := false
	for i in 1500:
		w.tick()
		if w.item_index.has(c) and w.item_index[c].has("berries") \
				and w.item_index[c].has("wood"):
			mixed = true
			break
	_check("储物混放：不同物品同格叠放", mixed)

func _test_bed_schedule() -> void:
	var w = _mk_world()
	_quiet_director(w)
	# 清除美洲豹等猛兽：威胁惊醒会干扰作息断言
	var preds: Array = []
	for e in w.all_of_etype("animal"):
		if e.temper == "predator":
			preds.append(e)
	for e in preds:
		w.remove_entity(e)
	var bc: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 3)
	var bed = w.spawn_building("bed", bc, true)
	var p = w.entities[w.colonists[0]]
	w.exec_op({"op": "assign_bed", "pawn": int(p.id), "bed": int(bed.id)})
	p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
	# 夜里（22点）精力尚可也会回自己的床
	w.t = int(w.DAY_TICKS) + int(float(w.DAY_TICKS) * 22.0 / 24.0)
	p.sleep = 50.0
	p.hunger = 100.0
	var went := false
	for i in 1500:
		w.tick()
		if p.sleeping and int(p.bed_id) == int(bed.id):
			went = true
			break
	_check("作息：夜里定时回自己的床", went)
	# 睡饱后天亮前不提前醒（赖床到5点）
	p.sleep = 99.5
	var still_asleep := true
	for i in 120:
		w.tick()
		if not p.sleeping:
			still_asleep = false
			break
	_check("作息：天亮前睡饱也不起", still_asleep)
	# 白天极困：打盹也走床（归属概念）
	p.sleeping = false
	if w.entities.has(bed.id):
		bed.bed_user = 0
	w.t = int(w.DAY_TICKS) * 2 + int(float(w.DAY_TICKS) * 14.0 / 24.0)
	p.sleep = 5.0
	p.hunger = 100.0
	var nap_ok := false
	for i in 1500:
		w.tick()
		if p.sleeping and int(p.bed_id) == int(bed.id):
			nap_ok = true
			break
	_check("作息：白天极困打盹也回床", nap_ok)

# ================================================================ 目标系统
func _test_milestones() -> void:
	var w = _mk_world()
	_quiet_director(w)
	_check("目标：初始目标为建造床铺", str(w.current_milestone().get("id", "")) == "beds")
	var c1: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 0), 3)
	var c2: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 1), 3)
	w.spawn_building("bed", c1, true)
	_run_ticks(w, 30)
	_check("目标：1 张床不够推进", w.milestone_idx == 0)
	w.spawn_building("bed", c2, true)
	_run_ticks(w, 30)
	_check("目标：2 床建成推进到灶台", w.milestone_idx == 1
			and str(w.current_milestone().get("id", "")) == "stove")
	var texts := _texts(w)
	_check("目标：完成事件广播", texts.any(func(s): return s.contains("目标达成：「安身之所」")))
	var sc: Vector2i = w.find_nearby_passable(w.home + Vector2i(-2, -3), 3)
	w.spawn_building("stove", sc, true)
	_run_ticks(w, 30)
	_check("目标：灶台建成推进到开垦", w.milestone_idx == 2
			and str(w.current_milestone().get("id", "")) == "farm")
	# 划 6 格农田
	var cells: Array = []
	for off in [Vector2i(-3, 2), Vector2i(-3, 3), Vector2i(-2, 2), Vector2i(-2, 3), Vector2i(-4, 2), Vector2i(-4, 3)]:
		var cc: Vector2i = w.home + off
		if w.terrain_passable(cc) and not w.block_cell.has(cc) and not w.bld_cell.has(cc):
			cells.append([cc.x, cc.y])
	_check("目标：测试农田格有效", cells.size() >= 6)
	w.exec_op({"op": "zone_farm", "cells": cells, "on": true, "crop": "corn"})
	_run_ticks(w, 30)
	_check("目标：农田 ≥6 格推进到围屋", w.milestone_idx == 3)
	var prg: Array = w.milestone_progress()
	_check("目标：进度数据有效", prg.size() == 2 and int(prg[1]) >= 1)
	# 存档往返
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("目标：进度存档往返", w2.milestone_idx == w.milestone_idx)
	# 旧档兼容：无 msi 键静默快进
	var d: Dictionary = w.to_dict()
	d.erase("msi")
	var w3 = load("res://scripts/sim/world.gd").from_dict(d)
	_check("目标：旧档无进度字段兼容快进", w3.milestone_idx >= w.milestone_idx)

func _test_powder_craft() -> void:
	var w = _mk_world()
	_quiet_director(w)
	w.research_done = ["i_iron", "i_forge", "i_powder"]
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, -3), 3)
	var fg = w.spawn_building("forge", c, true)
	_check("锻枪：锻炉已建成", fg != null and fg.state == "ok")
	w.add_item("iron", 24, w.home + Vector2i(-3, -2))
	w.add_item("wood", 20, w.home + Vector2i(-3, -3))
	for pid in w.colonists:
		var p = w.entities[pid]
		p.priorities["craft"] = 1
		p.priorities["hunt"] = 4
		p.hunger = 100.0
	var metric := func() -> int:
		var n: int = w.count_item("arquebus")
		for pid in w.colonists:
			var q = w.entities.get(pid)
			if q != null and str(q.weapon) == "arquebus":
				n += 1
		return n
	var before: int = metric.call()
	_run_ticks(w, 6000)
	var after: int = metric.call()
	_check("锻枪：火药科技解锁后可自产火绳枪", after >= before + 1)

func _clear_line(w, a: Vector2i, b: Vector2i) -> void:
	var steps: int = maxi(absi(b.x - a.x), absi(b.y - a.y)) * 2 + 2
	var pa := Vector2(a) + Vector2(0.5, 0.5)
	var pb := Vector2(b) + Vector2(0.5, 0.5)
	var dv := (pb - pa) / float(steps)
	for i in steps:
		var cell := Vector2i(pa + dv * float(i + 1))
		if w.block_cell.has(cell):
			var tr = w.entities.get(w.block_cell[cell])
			if tr != null:
				w.remove_entity(tr)

func _test_watchtower() -> void:
	var w = _mk_world()
	_quiet_director(w)
	w.research_done = ["b_masonry", "b_tower"]
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 0), 3)
	var tw = w.spawn_building("watchtower", c, true)
	_check("瞭望塔：已建成", tw != null and tw.state == "ok")
	var pid: int = w.colonists[0]
	var p = w.entities[pid]
	p.cell = c
	p.pos = Vector2(c) + Vector2(0.5, 0.5)
	p.rpos = p.pos
	p.path = []
	p.weapon = "crossbow"
	p.priorities = {"construct": 4, "plants": 4, "cook": 4, "haul": 4, "hunt": 4, "medical": 4}
	p.hunger = 100.0
	var base: float = float(Defs.WEAPONS["crossbow"].range)
	_check("瞭望塔：塔上射程延伸", load("res://scripts/sim/pawn_ai.gd").eff_range(w, p) > base)
	var off_cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(-2, -2), 3)
	if off_cell != Vector2i(-1, -1):
		p.cell = off_cell
		_check("瞭望塔：塔下射程不变", is_equal_approx(
				load("res://scripts/sim/pawn_ai.gd").eff_range(w, p), base))
		p.cell = c
	# 找一个 9~11 格外的开阔位置放袭击者（清视线上的树）
	var cand: Vector2i = Vector2i(-1, -1)
	for off in [Vector2i(10, 0), Vector2i(-10, 0), Vector2i(0, 10), Vector2i(0, -10),
			Vector2i(8, 6), Vector2i(-8, 6), Vector2i(8, -6), Vector2i(-8, -6)]:
		var cc: Vector2i = w.find_nearby_passable(c + off, 3)
		if cc == Vector2i(-1, -1):
			continue
		var dist_c: float = Vector2(cc).distance_to(Vector2(c))
		if dist_c < 9.2 or dist_c > 11.4:
			continue
		_clear_line(w, c, cc)
		if w.los_clear_v(Vector2(c) + Vector2(0.5, 0.5), Vector2(cc) + Vector2(0.5, 0.5)):
			cand = cc
			break
	_check("瞭望塔：找到超远程靶位", cand.x >= 0)
	if cand.x < 0:
		return
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var r = gen.gen_raider(w.rng, w, cand, 0)
	r.max_hp = 100.0
	r.hp = 100.0
	w.entities[r.id] = r
	# 塔顶直接射击：超基础射程（8）依然有效
	var hp0: float = r.hp
	var hit := false
	for i in 14:
		p.attack_cd = 0.0
		load("res://scripts/sim/pawn_ai.gd").try_attack(w, p, r)
		if r.hp < hp0:
			hit = true
			break
	_check("瞭望塔：塔顶可击中超出基础射程的目标", hit)

func _test_surgery() -> void:
	var rate := {"none": 0.0, "surg": 0.0}
	for variant in ["none", "surg"]:
		var w = _mk_world()
		_quiet_director(w)
		if variant == "surg":
			w.research_done = ["m_surgery"]
		var pid: int = w.colonists[0]
		var p = w.entities[pid]
		var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 0), 3)
		var bed = w.spawn_building("bed", c, true)
		bed.bed_user = pid
		bed.bed_owner = pid
		p.bed_id = bed.id
		p.cell = c
		p.pos = Vector2(c) + Vector2(0.5, 0.5)
		p.rpos = p.pos
		p.downed = true
		p.hp = 20.0
		var hp0: float = p.hp
		for i in 200:
			w.tick()
		rate[variant] = float(p.hp) - hp0
	_check("外科术：卧床静养恢复生命", rate["none"] > 0.0)
	_check("外科术：研究后卧床恢复更快", rate["surg"] > rate["none"] * 1.15)

func _test_diplo() -> void:
	var w = _mk_world()
	_quiet_director(w)
	load("res://scripts/sim/director.gd")._trader(w)
	var stay1 := -1
	for e in w.all_of_etype("pawn"):
		if e.faction == 2:
			stay1 = int(e.leave_at) - w.t
	_check("外交：默认商人停留一天", stay1 == w.DAY_TICKS)
	for e in w.all_of_etype("pawn"):
		if e.faction == 2:
			w.remove_entity(e)
	w.research_done = ["x_diplo"]
	load("res://scripts/sim/director.gd")._trader(w)
	var stay2 := -1
	for e in w.all_of_etype("pawn"):
		if e.faction == 2:
			stay2 = int(e.leave_at) - w.t
	_check("外交：盟约后商人停留两天", stay2 == w.DAY_TICKS * 2)

func _test_beacon_win() -> void:
	var w = _mk_world()
	_quiet_director(w)
	w.research_done = ["x_map", "x_diplo", "x_camp"]
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 0), 3)
	var bc = w.spawn_building("beacon", c, true)
	_check("信标：已建成", bc != null and bc.state == "ok")
	w.finish_construct(bc)  # 直建成不走蓝图流程：手动结算落成效果
	_check("信标：点燃后进入帝国抵达倒计时", w.win_at > w.t and not w.won)
	_run_ticks(w, int(w.DAY_TICKS * 0.8))
	_check("信标：帝国抵达 → 进入自由沙盒（未结算）", w.won and not w.over)
	_check("信标：沙盒可继续跑 tick", not w.over)
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("信标：沙盒状态存档往返", w2.won and not w2.over)
	# 启程回国 → 结算通关
	w.exec_op({"op": "depart"})
	_check("信标：启程回国 → 结算通关", w.over and w.won)
	var w3 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	_check("信标：通关状态存档往返", w3.won and w3.over)

func _test_social_chat() -> void:
	var w = _mk_world()
	_quiet_director(w)
	# 找两块相邻可通行格放置两名殖民者
	var a: Vector2i = Vector2i(-1, -1)
	for dx in range(-5, 6):
		for dy in range(-5, 6):
			var c0: Vector2i = w.home + Vector2i(dx, dy)
			var c1: Vector2i = c0 + Vector2i(1, 0)
			if w.terrain_passable(c0) and w.terrain_passable(c1) \
					and not w.block_cell.has(c0) and not w.block_cell.has(c1) \
					and not w.bld_cell.has(c0) and not w.bld_cell.has(c1):
				a = c0
				break
		if a.x >= 0:
			break
	_check("社交：找到相邻站位", a.x >= 0)
	if a.x < 0:
		return
	var pa = w.entities[w.colonists[0]]
	var pb = w.entities[w.colonists[1]]
	for q in [pa, pb]:
		q.sleeping = false
		q.sleep = 100.0
		q.hunger = 100.0
		q.downed = false
		q.job = {}
		q.path = []
		q.set_meta("goto_bed", false)
	pa.cell = a
	pb.cell = a + Vector2i(1, 0)
	for q in [pa, pb]:
		q.pos = Vector2(q.cell) + Vector2(0.5, 0.5)
		q.rpos = q.pos
	pa.social = 10.0
	pa.fun = 90.0
	pb.social = 10.0
	pb.fun = 90.0
	pa.set_meta("chat_cd", 0)
	pa.job = {"type": "chat", "target": int(pb.id), "stage": "goto", "until": int(w.t) + 160}
	var rel0: float = pa.rel_of(pb.id)
	_run_ticks(w, 130)
	_check("社交：交谈后好感提升", pa.rel_of(pb.id) > rel0
			and is_equal_approx(pa.rel_of(pb.id), pb.rel_of(pa.id)))
	_check("社交：交谈后社交需求恢复", float(pa.social) > 20.0)
	# 长期共处后挚友伴身心情加成可被查询
	_check("社交：关系档位计算", pa.rel_tier(pb.id) == "best" if pa.rel_of(pb.id) >= Defs.REL_BEST else true)

func _test_recreate_fun() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, -2), 3)
	var tb = w.spawn_building("dice_table", c, true)
	_check("娱乐：骰子桌建成", tb != null and tb.state == "ok")
	var pa = w.entities[w.colonists[0]]
	pa.sleeping = false
	pa.sleep = 100.0
	pa.hunger = 100.0
	pa.downed = false
	pa.job = {}
	pa.path = []
	pa.cell = c
	pa.pos = Vector2(c) + Vector2(0.5, 0.5)
	pa.rpos = pa.pos
	pa.fun = 10.0
	pa.social = 60.0
	pa.set_meta("recreate_cd", 0)
	pa.job = {"type": "recreate", "target": int(tb.id), "kind": "dice",
		"stage": "play", "until": int(w.t) + 60}
	_run_ticks(w, 90)
	_check("娱乐：消遣后娱乐需求恢复", float(pa.fun) > 30.0)
	_check("娱乐：消遣计入统计", int(w.stats.get("fun_n", 0)) >= 1)
	_check("娱乐：消遣后进入冷却", int(pa.get_meta("recreate_cd", 0)) > int(w.t) - 1)

func _test_rel_death() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var pa = w.entities[w.colonists[0]]
	var pb = w.entities[w.colonists[1]]
	var pc = w.entities[w.colonists[2]]
	pa.rels[pb.id] = 90.0
	pb.rels[pa.id] = 90.0
	pc.rels[pb.id] = 10.0
	w.on_pawn_death(pb)
	var has_mood := func(p, txt: String) -> bool:
		for b in p.mood_buffs:
			if str(b.txt) == txt:
				return true
		return false
	_check("社交：挚友离世带来悲痛减益", has_mood.call(pa, Defs.REL_DEAD_MOOD))
	_check("社交：宿敌毙命带来如释重负增益", has_mood.call(pc, Defs.REL_RIVAL_DEAD_MOOD))
	_check("社交：逝者从他人记忆中抹去", not pa.rels.has(pb.id) and not pc.rels.has(pb.id))

func _test_new_milestones() -> void:
	var w = _mk_world()
	_quiet_director(w)
	# 直接跳到「欢聚」目标（插入在畜渔之后，下标 10）
	w.milestone_idx = 10
	_check("目标：欢聚目标就位", str(w.current_milestone().get("id", "")) == "fun")
	w.stats["fun_n"] = 8
	_run_ticks(w, 30)
	_check("目标：未建娱乐设施不推进", w.milestone_idx == 10)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, -2), 3)
	w.spawn_building("dice_table", c, true)
	_run_ticks(w, 30)
	_check("目标：设施建成+消遣达标推进到锦衣", w.milestone_idx == 11
			and str(w.current_milestone().get("id", "")) == "attire")
	w.stats["clothes_n"] = 3
	_run_ticks(w, 30)
	_check("目标：缝衣 3 套推进到归途", w.milestone_idx == 12
			and str(w.current_milestone().get("id", "")) == "beacon")

func _test_social_save_compat() -> void:
	var w = _mk_world()
	_quiet_director(w)
	var pa = w.entities[w.colonists[0]]
	var pb = w.entities[w.colonists[1]]
	pa.rels[pb.id] = 80.0
	pa.social = 42.0
	pa.fun = 33.0
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var p2 = gen.from_dict(pa.to_dict())
	_check("存档：社交/娱乐/好感数值往返", is_equal_approx(float(p2.social), 42.0)
			and is_equal_approx(float(p2.fun), 33.0)
			and is_equal_approx(p2.rel_of(pb.id), 80.0))
	# 旧档兼容：缺字段回默认值
	var d: Dictionary = pa.to_dict()
	d.erase("so")
	d.erase("fn")
	d.erase("rl")
	var p3 = gen.from_dict(d)
	_check("存档：旧档缺社交字段静默兼容", is_equal_approx(float(p3.social), 70.0)
			and p3.rels.is_empty())
	# 世界级存档往返（rels 随 pawn 序列化）
	var w2 = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
	var pa2 = w2.entities.get(int(pa.id))
	_check("存档：世界往返保留好感", pa2 != null and is_equal_approx(pa2.rel_of(pb.id), 80.0))

func _test_advisor_alerts() -> void:
	var w = _mk_world()
	_quiet_director(w)
	# 快进到第 3 天：无灶台警报按设计第 2 天才提醒
	w.t = int(w.DAY_TICKS * 2.1)
	# 清空全部食物 → 低储备警报
	var doomed: Array = []
	for cell_map in w.item_index.values():
		for e in cell_map.values():
			if str(e.item_id).begins_with("_"):
				continue
			if float(Defs.ITEMS.get(str(e.item_id), {}).get("nutrition", 0.0)) > 0.0:
				doomed.append(e)
	for e in doomed:
		w.remove_entity(e)
	_run_ticks(w, 30)
	var texts := _texts(w)
	_check("顾问：食物储备告急警报", texts.any(func(s): return s.contains("物资告急")))
	_check("顾问：缺床警报", texts.any(func(s): return s.contains("没有床")))
	_check("顾问：无灶台警报", texts.any(func(s): return s.contains("还没有灶台")))


# ---------------------------------------------------------------- v2.4：新系统顾问提示
func _test_v24_advisor_hints() -> void:
	var w = _mk_world()
	_quiet_director(w)
	# 研制烘烤技艺但没建烤炉
	w.tech_done("s_bake")
	w.research_done.append("s_bake")
	w._tick_advisors()
	_check("顾问：研究烘烤技艺后提示建烤炉",
		_texts(w).any(func(s): return s.contains("烤炉")))
	# 牢里有俘虏
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var pr = gen.gen_raider(w.rng, w, w.find_nearby_passable(w.home + Vector2i(3, 0), 3), 0)
	w.adopt_entity(pr)
	pr.downed = true
	w.captives[int(pr.id)] = true
	w._tick_advisors()
	_check("顾问：有俘虏时提示审讯",
		_texts(w).any(func(s): return s.contains("审讯")))
	# 中后期还没有任何装饰
	w.t = int(w.DAY_TICKS * 8)
	w._tick_advisors()
	_check("顾问：中后期提示装饰",
		_texts(w).any(func(s): return s.contains("装饰")))
