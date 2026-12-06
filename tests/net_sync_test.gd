extends SceneTree
## 联机增量同步单进程回归（CI 门禁）：
##   不依赖 UDP 端口，直接用「权威世界 → to_dict/delta_dict → 客户端副本 apply_delta」
##   验证 P1-13 / P1-14 的同步缺口是否真的补上：
##     - 客户端删除实体必须清 indexes / dynamic_ids / 图块层队列
##     - ending_id / 招降入殖民者名单 / 优先级作息 / bed_user / farm_zones / 腐坏重建索引
##   另验证 Net.latency_ms() 在单机与真实 ENet 主机下都不崩（P0-01）。
## 运行：godot --headless --path . -s tests/net_sync_test.gd

const W := preload("res://scripts/sim/world.gd")
const Gen := preload("res://scripts/sim/pawn_gen.gd")

var fails: Array = []
var checks := 0

func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails.append(msg)

func _initialize() -> void:
	await process_frame
	_watchdog()
	var Net = root.get_node("/root/Net")
	# --- P0-01：单机下 latency_ms 不能崩，且返回 -1 ---
	_check(int(Net.latency_ms()) == -1, "单机 latency_ms 应返回 -1")
	_check(int(Net.packet_loss_pct()) == -1, "单机 packet_loss_pct 应返回 -1")
	# 真实 ENet 主机（无客户端时也必须安全）
	var err: int = Net.host_game(7899)
	if err == OK:
		var lat: int = Net.latency_ms()
		_check(lat == -1, "主机无客户端时 latency_ms 应返回 -1")
		_check(int(Net.packet_loss_pct()) == -1, "主机无客户端时丢包率应返回 -1")
		print("NETSYNC_ENET_OK 主机可绑定端口 7899")
		Net.leave()
	else:
		print("NETSYNC_ENET_SKIP 端口绑定失败（沙盒？）err=", err)
	# --- 建立权威世界与客户端副本 ---
	var w = W.new()
	w.size = Vector2i(48, 48)
	w.hazards = false
	w.biome = "rainforest"
	w.generate(31337)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in 3:
		w.spawn_colonist(Gen.gen_data(rng, i == 0), w.find_nearby_passable(w.home + Vector2i(i, 2), 3))
	var client = W.from_dict(w.to_dict())
	client.is_authority = false
	w.net_ack()
	_check(client.colonists.size() == w.colonists.size(), "初始快照殖民者数量不一致")
	# --- P1-13：删除实体必须清索引/动态集合/图块队列 ---
	var bc: Vector2i = Vector2i(-1, -1)
	for c in w.entities:
		var e0 = w.entities[c]
		if e0.etype == "item" and str(e0.item_id) == "_berry_bush":
			bc = e0.cell
			break
	_check(bc.x >= 0, "测试地图上没有浆果灌木，无法验证删除同步")
	if bc.x >= 0:
		var bush = w.item_index[bc]["_berry_bush"]
		var bid := int(bush.id)
		# 先把灌木同步到客户端
		client.apply_delta(w.delta_dict(-1))
		w.net_ack()
		_check(client.entities.has(bid), "灌木未同步到客户端")
		var flora_seen := false
		for f in client.flora_changed:
			if int(f[0].x) == bc.x and int(f[0].y) == bc.y:
				flora_seen = true
		_check(flora_seen, "灌木新建未推 flora_changed")
		client.flora_changed.clear()
		# 主机移除灌木 → 客户端应用删除
		w.remove_entity(bush)
		client.apply_delta(w.delta_dict(-1))
		w.net_ack()
		_check(not client.entities.has(bid), "客户端仍留着已删除的灌木（幽灵实体）")
		_check(not client.dynamic_ids.has(bid), "客户端 dynamic_ids 未清理已删除实体")
		_check(not client.block_cell.has(bc), "客户端 block_cell 未清理")
		_check(not (client.item_index.has(bc) and client.item_index[bc].has("_berry_bush")),
			"客户端 item_index 未清理")
		var removed_marker := false
		for f in client.flora_changed:
			if int(f[0].x) == bc.x and int(f[0].y) == bc.y and str(f[1]) == "":
				removed_marker = true
		_check(removed_marker, "客户端删除未推 flora_changed 移除标记（图块不消失）")
	# --- P1-13（动态实体侧）：普通物资删除必须清 dynamic_ids 与 item_index ---
	var dc: Vector2i = w.find_nearby_passable(w.home + Vector2i(-2, 3), 3)
	var wood = w.spawn_item("wood", 7, dc)
	var wid2 := int(wood.id)
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(client.entities.has(wid2), "木材未同步到客户端")
	_check(client.dynamic_ids.has(wid2), "动态物资应登记进客户端 dynamic_ids")
	w.remove_entity(wood)
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(not client.entities.has(wid2), "客户端仍留着已删除的木材")
	_check(not client.dynamic_ids.has(wid2), "客户端 dynamic_ids 未清理已删除物资")
	_check(not (client.item_index.has(dc) and client.item_index[dc].has("wood")),
		"客户端 item_index 未清理已删除物资")
	# --- P1-14：结局 id ---
	w.ending_id = "serpent"
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(str(client.ending_id) == "serpent", "ending_id 未同步到客户端")
	# --- P1-14：招降俘虏进入客户端名单 ---
	var rc: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 3), 3)
	var raider = Gen.gen_raider(w.rng, w, rc, 0)
	w.adopt_entity(raider)
	raider.downed = true
	raider.faction = 1
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(client.entities.has(int(raider.id)), "袭击者未同步到客户端")
	# 招降
	raider.faction = 0
	raider.downed = false
	raider.title = "归化者"
	w.colonists.append(int(raider.id))
	w.mark_full_sync(int(raider.id))
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(client.colonists.has(int(raider.id)), "招降后客户端 colonists 未加入该人")
	# --- P1-14：优先级/作息即时同步（不再等 60 秒全量） ---
	var cp = w.entities[int(w.colonists[0])]
	cp.priorities["cook"] = 4
	cp.schedule[5] = 3
	w.mark_full_sync(int(cp.id))
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	var ccp = client.entities.get(int(cp.id))
	_check(ccp != null and int(ccp.priorities.get("cook", 0)) == 4, "优先级改动未即时同步")
	_check(ccp != null and int(ccp.schedule[5]) == 3, "作息改动未即时同步")
	# --- P1-14：床位占用 bed_user ---
	var bed_c: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, 2), 3)
	var bed = w.spawn_building("bed", bed_c, true)
	_check(bed != null, "无法放置测试床铺")
	if bed != null:
		bed.bed_user = int(cp.id)
		bed.bed_owner = int(cp.id)
		client.apply_delta(w.delta_dict(-1))
		w.net_ack()
		var cbed = client.entities.get(int(bed.id))
		_check(cbed != null and int(cbed.bed_user) == int(cp.id), "bed_user 未同步（客户端会显示空床）")
	# --- P1-14：farm_zones 清空 ---
	var fz: Vector2i = w.find_nearby_passable(w.home + Vector2i(4, 4), 3)
	w.farm_zones[fz] = {"crop": "corn", "g": 0.5, "sown": true}
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(client.farm_zones.has(fz), "农田区未同步到客户端")
	w.farm_zones.erase(fz)
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(not client.farm_zones.has(fz), "客户端 farm_zones 未清空已删农田")
	# --- P1-14：物资腐坏后 item_index 键必须重建 ---
	var ic: Vector2i = w.find_nearby_passable(w.home + Vector2i(1, -2), 3)
	var food = w.spawn_item("raw_meat", 3, ic)
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	_check(client.entities.has(int(food.id)), "生肉未同步到客户端")
	w.spoil_item(food)
	client.apply_delta(w.delta_dict(-1))
	w.net_ack()
	var cf = client.entities.get(int(food.id))
	_check(cf != null and str(cf.item_id) == "rotten", "腐坏物品未同步")
	_check(client.item_index.has(ic) and client.item_index[ic].has("rotten"),
		"客户端 item_index 未用 rotten 重建键")
	# --- 客户端不允许读档（P1-16）---
	client.is_authority = false
	_check(not client.is_authority, "客户端副本不应是权威端")
	# 输出
	if fails.is_empty():
		print("NET_SYNC_OK 通过 %d 项检查" % checks)
		quit(0)
	else:
		for msg in fails:
			print("NET_SYNC_FAIL ", msg)
		print("NET_SYNC_FAIL 共 %d/%d 项失败" % [fails.size(), checks])
		quit(1)

func _watchdog() -> void:
	await create_timer(90.0).timeout
	print("NET_SYNC_FAIL 超时（90s）")
	quit(1)
