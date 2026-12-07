extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 世界指令执行（从 world.gd 拆出的领域模块）：
##   建造/拆除/区域/工作指令/工单/作息/交易等权威端指令校验与执行。
## 所有函数以显式 w（SimWorld）参数工作，便于单独测试与维护。

const PawnGen := preload("res://scripts/sim/pawn_gen.gd")
const Health := preload("res://scripts/sim/health.gd")
const Factions := preload("res://scripts/sim/factions.gd")
const Director := preload("res://scripts/sim/director.gd")
const Caravan := preload("res://scripts/sim/caravan.gd")
const Story := preload("res://scripts/sim/story.gd")

## 是否存在已建成的外科手术台
static func _has_surgery_table(w) -> bool:
	return w.has_surgery_table()

static func exec_op(w, cmd: Dictionary) -> void:
	var op: String = cmd.get("op", "")
	match op:
		"build":
			# P1-12：指令校验——缺 def / def 非法 / cells 不是数组都直接丢弃，
			# 否则异常或恶意包会让主机在读 Defs.BUILDINGS[...] 时空指针崩溃
			var build_def := str(cmd.get("def", ""))
			if not Defs.BUILDINGS.has(build_def):
				return
			if typeof(cmd.get("cells", null)) != TYPE_ARRAY:
				return
			var bdef: Dictionary = Defs.BUILDINGS[build_def]
			if not w.tech_done(str(bdef.get("tech", ""))):
				w.push_event("尚未研究「%s」，无法建造 %s。" % [Defs.RESEARCH[bdef.tech].name, bdef.name], "danger", false)
				return
			for c in cmd.cells:
				if typeof(c) != TYPE_ARRAY or (c as Array).size() < 2:
					continue
				var cell := Vector2i(int(c[0]), int(c[1]))
				if not w.can_build_at(cell, build_def):
					continue
				var is_floor_new: bool = bool(bdef.get("floor", false))
				if is_floor_new:
					# 重铺地板：替换该格旧地板，并返还一半材料（原先直接删掉、零返料）
					var old_f = w.floor_at(cell)
					if old_f != null:
						for ik in Defs.BUILDINGS.get(str(old_f.def_id), {}).get("cost", {}):
							var back: int = int(Defs.BUILDINGS[old_f.def_id].cost[ik]) / 2
							if back > 0:
								w.add_item(str(ik), back, cell)
						w.remove_entity(old_f)
				else:
					# 覆盖旧建筑（地板独立成层，不在这里删除）
					var old_b = w.bld_at(cell)
					if old_b != null:
						w.remove_entity(old_b)
				w.spawn_building(build_def, cell, false)
		"cancel_bp":
			for id in cmd.ids:
				var b = w.entities.get(int(id))
				if b != null and b.etype == "bld" and b.state == "bp":
					for k in b.delivered:
						if int(b.delivered[k]) > 0:
							w.add_item(k, int(b.delivered[k]), b.cell)
					w.remove_entity(b)
		"decon":
			for id in cmd.ids:
				var bid := int(id)
				if w.entities.has(bid) and w.entities[bid].etype == "bld" and w.entities[bid].state == "ok":
					if bool(cmd.on):
						w.decon_des[bid] = true
					else:
						w.decon_des.erase(bid)
		"zone_stock":
			for c in cmd.cells:
				var cell2 := Vector2i(int(c[0]), int(c[1]))
				if not w.in_bounds(cell2):
					continue
				if bool(cmd.on):
					if w.terrain_passable(cell2) and not w.bld_cell.has(cell2):
						w.farm_zones.erase(cell2)
						w.stock_zones[cell2] = true
				else:
					w.stock_zones.erase(cell2)
					w.stock_cfg.erase(cell2)
		"stock_cfg":
			# 储物区过滤与优先级：设置作用于与点击格连通的整片储物区
			var scell := Vector2i(int(cmd.cell[0]), int(cmd.cell[1]))
			if w.stock_zones.has(scell):
				var region: Array = w.stock_region(scell)
				var cats: Array = cmd.get("cats", [])
				var pri: int = clampi(int(cmd.get("pri", 2)), 1, 4)
				for rc in region:
					w.stock_cfg[rc] = {"cats": cats.duplicate(), "pri": pri}
				w.push_event("储物区设置已更新（%d 格）" % region.size(), "info", false)
		"zone_farm":
			var crop_id: String = str(cmd.get("crop", "corn"))
			if not Defs.CROPS.has(crop_id) or not w.tech_done(str(Defs.CROPS[crop_id].get("tech", ""))):
				w.push_event("尚未研究该作物的种植方法。", "danger", false)
				return
			for c in cmd.cells:
				var cell3 := Vector2i(int(c[0]), int(c[1]))
				if not w.in_bounds(cell3):
					continue
				if bool(cmd.on):
					if w.terrain_passable(cell3) and not w.bld_cell.has(cell3):
						w.stock_zones.erase(cell3)
						w.pasture_zones.erase(cell3)
						w.farm_zones[cell3] = {"crop": crop_id, "g": 0.0, "sown": false}
				else:
					w.farm_zones.erase(cell3)
		"zone_pasture":
			for c in cmd.cells:
				var cell8 := Vector2i(int(c[0]), int(c[1]))
				if not w.in_bounds(cell8):
					continue
				if bool(cmd.on):
					if w.terrain_passable(cell8) and not w.bld_cell.has(cell8):
						w.farm_zones.erase(cell8)
						w.stock_zones.erase(cell8)
						w.pasture_zones[cell8] = true
				else:
					w.pasture_zones.erase(cell8)
					# 围栏被清：家畜把营地当活动中心
					for e in w.animal_list:
						if bool(e.domestic) and e.pen == cell8:
							e.pen = w.home
		"zone_area":
			# 安全区（活动区）：避难时未征召平民只在区内活动
			for c in cmd.cells:
				var ca := Vector2i(int(c[0]), int(c[1]))
				if not w.in_bounds(ca):
					continue
				if bool(cmd.on):
					if w.terrain_passable(ca):
						w.activity_area[ca] = true
				else:
					w.activity_area.erase(ca)
		"shelter":
			var on_s := bool(cmd.get("on", true))
			if on_s != w.shelter:
				w.shelter = on_s
				if w.shelter:
					w.push_event("避难警报！非战斗平民将撤入安全区。", "warn")
				else:
					w.push_event("解除避难，平民恢复日常活动。", "info", false)
		"caravan_start":
			var res: Dictionary = Caravan.start(w, str(cmd.get("dest", "")), cmd.get("members", []))
			if not bool(res.ok):
				w.push_event(str(res.msg), "warn", false)
		"gift":
			# 外交赠礼：消耗物资提升指定派系好感
			var fid := str(cmd.get("faction", ""))
			var item_id := str(cmd.get("item", ""))
			var item_n: int = clampi(int(cmd.get("n", 0)), 1, 50)
			if Factions.IDS.has(fid) and Factions.met(w, fid) \
					and Factions.GIFT_VALUE.has(item_id):
				if w.count_item(item_id) < item_n:
					w.push_event("赠礼物资不足（%s×%d）。" % [
						str(Defs.ITEMS[item_id].name), item_n], "warn", false)
				else:
					w.remove_items(item_id, item_n)
					var gain: float = float(Factions.GIFT_VALUE[item_id]) * float(item_n)
					Factions.add_rel(w, fid, gain, "赠礼")
					w.push_event("向%s赠送了%s×%d，好感 +%.0f。" % [
						Factions.name_of(fid), str(Defs.ITEMS[item_id].name), item_n, gain], "info")
		"call_trader":
			# 派信使请商队：关系 ≥25 且研究部落外交，花费黄金 3
			var fid2 := str(cmd.get("faction", ""))
			if not Factions.IDS.has(fid2) or not Factions.met(w, fid2):
				w.push_event("尚未与这个派系建立联系。", "warn", false)
			elif not Factions.can_call_trader(w, fid2):
				w.push_event("需要研究「部落外交」，且关系达到「友善」（≥25）。", "warn", false)
			elif w.count_item("gold") < 3:
				w.push_event("请商队需要黄金 3。", "warn", false)
			else:
				var has_trader := false
				for e in w.pawn_list:
					if int(e.faction) == 2:
						has_trader = true
						break
				if has_trader:
					w.push_event("已经有一位商人在营地里了。", "warn", false)
				else:
					w.remove_items("gold", 3)
					Director.call_trader(w, fid2)
					Factions.add_rel(w, fid2, 2.0, "派出信使")
		"choose":
			# 分支叙事事件（Phase 5）：遗迹探索等抉择由玩家在弹窗中选定
			var ch = w.find_choice(int(cmd.get("id", 0)))
			if ch != null:
				var key := str(cmd.get("option", ""))
				if str(ch.kind) == "ruins":
					var cvs: Array = w.caravans
					var cvp = null
					for c in cvs:
						if int(c.get("id", 0)) == int(ch.ctx.get("caravan", 0)):
							cvp = c
							break
					if cvp != null:
						Caravan.resolve_ruins_choice(w, cvp, key)
				elif str(ch.kind) == "imperial":
					Story.resolve_choice(w, str(ch.ctx.get("beat", "")), key)
				w.drop_choice(int(ch.id))
		"recruit":
			# 招降倒地的袭击者/牢里的俘虏：由附近社交/博学最好的殖民者劝说
			var rid := int(cmd.get("id", 0))
			var rr = w.entities.get(rid)
			var is_captive: bool = rr != null and w.captives.has(rid)
			if rr != null and rr.etype == "pawn" and int(rr.faction) == 1 and not rr.dead \
					and (bool(rr.downed) or is_captive):
				if w.colonists.size() >= 12:
					w.push_event("殖民地已经容不下更多人了。", "warn", false)
					return
				var helper = null
				var bd := 5.0 if not is_captive else 14.0
				for cid in w.colonists:
					var c = w.entities.get(int(cid))
					if c == null or c.dead or c.downed:
						continue
					var d: float = c.pos.distance_to(rr.pos)
					if d < bd:
						bd = d
						helper = c
				if helper == null:
					w.push_event("需要一名殖民者靠近才能劝降。", "warn", false)
					return
				var chance: float = 0.25 + float(helper.skill("intellect")) * 0.04 \
						+ (0.20 if helper.has_trait("kind") else 0.0)
				chance = clampf(chance, 0.10, 0.90)
				if w.rng.randf() < chance:
					w.convert_prisoner(rr, helper)
				else:
					w.apply_mood_buff(helper, "劝降失败", -2.0, 0.3)
					w.push_event("%s 试图劝降袭击者，但对方拒绝了。" % helper.display_name(),
						"info", false)
		"interrogate":
			w.interrogate_captive(int(cmd.get("id", 0)))
		"ransom":
			w.ransom_captive(int(cmd.get("id", 0)))
		"release":
			var r2 = w.entities.get(int(cmd.get("id", 0)))
			if r2 != null and r2.etype == "pawn" and int(r2.faction) == 1 \
					and (bool(r2.downed) or w.captives.has(int(r2.id))):
				var rname: String = str(r2.pname)
				w.clear_prison_bed(int(r2.id))
				Factions.on_prisoner_released(w, str(r2.faction_id))
				w.despawn_raider(r2)
				w.apply_mood_all("宽厚待人", 6.0, 0.6)
				w.push_event("殖民者放走了俘虏「%s」。" % rname, "info", false)
		"prison_bed":
			# 指定/取消囚床：必须在封闭房间里（真实牢房）
			var pbed = w.entities.get(int(cmd.get("bed", 0)))
			if pbed != null and pbed.etype == "bld" and pbed.state == "ok" \
					and bool(Defs.BUILDINGS.get(pbed.def_id, {}).get("bed", false)):
				if bool(cmd.get("on", true)):
					if not w.prison_room_ok(pbed.cell):
						w.push_event("囚床必须放在封闭的房间里（用墙/门围起来）。", "warn", false)
					else:
						w.prison_beds[int(pbed.id)] = true
						w.push_event("这张床已被设为囚床。", "info", false)
				else:
					w.prison_beds.erase(int(pbed.id))
					w.push_event("这张床不再作为囚床。", "info", false)
		"escort":
			# 把倒地俘虏押进牢房：登记后由殖民者执行 escort 工单
			var pr = w.entities.get(int(cmd.get("id", 0)))
			if pr != null and pr.etype == "pawn" and int(pr.faction) == 1 \
					and bool(pr.downed) and not pr.dead:
				if w.captives.has(int(pr.id)):
					w.push_event("这名俘虏已经在牢里了。", "info", false)
					return
				var free_bed = w.find_free_prison_bed()
				if free_bed == null:
					w.push_event("没有空闲的囚床（先在封闭房间里放床并设为囚床）。", "warn", false)
					return
				w.escort_orders[int(pr.id)] = int(free_bed.id)
				w.push_event("下令把俘虏「%s」押进牢房。" % str(pr.pname), "info", false)
		"surgery":
			# 外科手术（Phase 5 任务化）：这里只做资格校验与排队，
			# 真正的手术由医师在「外科手术台」上带材料施工（工单类型 surgery）。
			var ps = w.entities.get(int(cmd.get("pawn", 0)))
			if ps != null and ps.etype == "pawn" and int(ps.faction) == 0 and not ps.dead:
				var part := str(cmd.get("part", ""))
				if (part in Health.PARTS) \
						and float(ps.health_parts.get(part, 1.0)) <= 0.0 \
						and not ps.prosthetics.has(part):
					if not _has_surgery_table(w):
						w.push_event("需要先建造「外科手术台」才能做手术。", "warn", false)
					elif w.surgery_order_part(int(ps.id)) != "":
						w.push_event("%s 已经在等待手术了。" % ps.display_name(), "info", false)
					else:
						var cost: Dictionary = w.surgery_cost(part)
						var mats_ok := true
						for k in cost:
							if w.count_item(str(k)) < int(cost[k]):
								mats_ok = false
								break
						if not mats_ok:
							w.push_event("安装义肢的材料不足。", "warn", false)
						else:
							w.queue_surgery(int(ps.id), part)
		"tame":
			var tid := int(cmd.id)
			if bool(cmd.on) and w.entities.has(tid) and w.entities[tid].etype == "animal":
				w.tame_des[tid] = true
				w.hunt_des.erase(tid)  # 驯化与狩猎互斥
			else:
				w.tame_des.erase(tid)
		"slaughter":
			var sid := int(cmd.id)
			var sa = w.entities.get(sid)
			if bool(cmd.on) and sa != null and sa.etype == "animal" and bool(sa.domestic):
				w.slaughter_des[sid] = true
				w.tame_des.erase(sid)
			else:
				w.slaughter_des.erase(sid)
		"fish":
			if not w.tech_done("s_fish"):
				w.push_event("尚未研究「捕鱼」。", "danger", false)
				return
			for c in cmd.cells:
				var cell9 := Vector2i(int(c[0]), int(c[1]))
				if not w.in_bounds(cell9):
					continue
				if bool(cmd.on):
					if w.terrain[w.idx(cell9)] == Defs.T_WATER:
						w.fish_des[cell9] = true
				else:
					w.fish_des.erase(cell9)
		"set_research":
			w.set_research_target(str(cmd.get("tech", "")))
		"chop":
			for c in cmd.cells:
				var cell4 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if w.block_cell.has(cell4) and w.entities.has(w.block_cell[cell4]) \
							and w.entities[w.block_cell[cell4]].item_id == "_tree":
						w.chop_des[cell4] = true
				else:
					w.chop_des.erase(cell4)
		"forage":
			# 标记/取消采集浆果·草药灌木（灌木不阻挡，查 item_index）；与清除互斥
			for c in cmd.cells:
				var cell7 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if w.item_index.has(cell7) \
							and (w.item_index[cell7].has("_berry_bush") or w.item_index[cell7].has("_herb_bush")):
						w.forage_des[cell7] = true
						w.clear_bush_des.erase(cell7)
				else:
					w.forage_des.erase(cell7)
		"clear_bush":
			# 清除灌木（挖掉不保留）：与采集标记互斥
			for c in cmd.cells:
				var cellc := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if w.item_index.has(cellc) \
							and (w.item_index[cellc].has("_berry_bush") or w.item_index[cellc].has("_herb_bush")):
						w.clear_bush_des[cellc] = true
						w.forage_des.erase(cellc)
				else:
					w.clear_bush_des.erase(cellc)
		"mine":
			for c in cmd.cells:
				var cell5 := Vector2i(int(c[0]), int(c[1]))
				if bool(cmd.on):
					if not w.block_cell.has(cell5) or not w.entities.has(w.block_cell[cell5]):
						continue
					var boulder = w.entities[w.block_cell[cell5]]
					if not (str(boulder.item_id) in ["_boulder", "_boulder_iron", "_boulder_gold"]):
						continue
					# 铁矿脉需要「铁器」科技：未研究时不允许标记开采
					if str(boulder.item_id) == "_boulder_iron" and not w.tech_done("i_iron"):
						w.push_event("尚未研究「铁器」，无法开采铁矿脉。", "danger", false)
						continue
					w.mine_des[cell5] = true
				else:
					w.mine_des.erase(cell5)
		"hunt":
			var aid := int(cmd.id)
			if bool(cmd.on) and w.entities.has(aid) and w.entities[aid].etype == "animal":
				w.hunt_des[aid] = true
			else:
				w.hunt_des.erase(aid)
		"pri":
			var p = w.entities.get(int(cmd.pawn))
			if p != null and p.etype == "pawn" and Defs.WORKS.has(cmd.work):
				# 0 = 禁用该类工作（其余 1 最优先 → 4 最低）
				p.priorities[cmd.work] = clampi(int(cmd.v), 0, 4)
				w.mark_full_sync(int(p.id))
		"sched":
			var ps = w.entities.get(int(cmd.get("pawn", 0)))
			if ps != null and ps.etype == "pawn" and int(ps.faction) == 0:
				var hh: int = clampi(int(cmd.get("hour", -1)), 0, 23)
				if hh >= 0:
					if ps.schedule.size() != 24:
						ps.schedule = PawnGen.standard_schedule()
					ps.schedule[hh] = clampi(int(cmd.get("v", 0)), 0, 3)
					w.mark_full_sync(int(ps.id))
		"sched_preset":
			var ps2 = w.entities.get(int(cmd.get("pawn", 0)))
			if ps2 != null and ps2.etype == "pawn" and int(ps2.faction) == 0:
				ps2.schedule = PawnGen.preset_schedule(str(cmd.get("preset", "standard")))
				w.mark_full_sync(int(ps2.id))
		"bill_add":
			var bld_add = w.entities.get(int(cmd.get("bld", 0)))
			if bld_add != null and bld_add.etype == "bld":
				var rid_add := str(cmd.get("recipe", ""))
				if w.recipes_for_bld(bld_add.def_id).has(rid_add):
					var qty_add: int = clampi(int(cmd.get("qty", 1)), 1, 99)
					bld_add.bills.append({"recipe": rid_add,
						"mode": str(cmd.get("mode", "forever")),
						"qty": qty_add, "done": 0, "paused": false})
					w.mark_dirty(bld_add.id)
					w.push_event("工单已添加：%s（%s）" % [w.bill_name(rid_add), w.bill_mode_text(rid_add, cmd.get("mode", "forever"), qty_add)], "info", false)
		"bill_del":
			var bld_del = w.entities.get(int(cmd.get("bld", 0)))
			if bld_del != null and bld_del.etype == "bld":
				var i_del := int(cmd.get("idx", -1))
				if i_del >= 0 and i_del < bld_del.bills.size():
					bld_del.bills.remove_at(i_del)
					w.mark_dirty(bld_del.id)
		"bill_set":
			var bld_set = w.entities.get(int(cmd.get("bld", 0)))
			if bld_set != null and bld_set.etype == "bld":
				var i_set := int(cmd.get("idx", -1))
				if i_set >= 0 and i_set < bld_set.bills.size():
					var b_set: Dictionary = bld_set.bills[i_set]
					if cmd.has("mode"):
						b_set["mode"] = str(cmd.mode)
						b_set["done"] = 0
					if cmd.has("qty"):
						b_set["qty"] = clampi(int(cmd.qty), 1, 99)
					if cmd.has("paused"):
						b_set["paused"] = bool(cmd.paused)
					w.mark_dirty(bld_set.id)
		"bill_move":
			var bld_mv = w.entities.get(int(cmd.get("bld", 0)))
			if bld_mv != null and bld_mv.etype == "bld":
				var i_mv := int(cmd.get("idx", -1))
				var dir_mv: int = 1 if int(cmd.get("dir", 1)) > 0 else -1
				var j_mv: int = i_mv + dir_mv
				if i_mv >= 0 and i_mv < bld_mv.bills.size() and j_mv >= 0 and j_mv < bld_mv.bills.size():
					var tmp = bld_mv.bills[i_mv]
					bld_mv.bills[i_mv] = bld_mv.bills[j_mv]
					bld_mv.bills[j_mv] = tmp
					w.mark_dirty(bld_mv.id)
		"assign_bed":
			# 床位认领：每张床对应一人（bed=0 表示改回自动认领）
			var pab = w.entities.get(int(cmd.pawn))
			if pab != null and pab.etype == "pawn" and pab.faction == 0 and not pab.dead:
				var bid := int(cmd.bed)
				if bid == 0:
					w.release_bed(pab)
				elif w.entities.has(bid):
					var b8 = w.entities[bid]
					if b8.etype == "bld" and b8.state == "ok" \
							and bool(Defs.BUILDINGS[b8.def_id].get("bed", false)):
						# 该床若已认领给他人，先解除对方认领
						if int(b8.bed_owner) != 0 and int(b8.bed_owner) != int(pab.id) \
								and w.entities.has(int(b8.bed_owner)) \
								and int(w.entities[b8.bed_owner].bed_id) == int(b8.id):
							w.entities[b8.bed_owner].bed_id = 0
						# P1-11：床上有别人睡着时必须先清 bed_user，
						# 否则床永远显示「占用」，新人睡不进去、旧人也无法再入睡。
						if int(b8.bed_user) != 0 and int(b8.bed_user) != int(pab.id):
							var prev = w.entities.get(int(b8.bed_user))
							if prev != null and prev.etype == "pawn" and int(prev.bed_id) == int(b8.id):
								prev.bed_id = 0
							b8.bed_user = 0
						w.release_bed(pab)
						b8.bed_owner = pab.id
						pab.bed_id = bid
		"draft":
			for id in cmd.ids:
				var p2 = w.entities.get(int(id))
				if p2 != null and p2.etype == "pawn" and p2.faction == 0 and not p2.downed:
					p2.drafted = bool(cmd.on)
					if p2.drafted:
						# P0-13：被征召时若还扛着伤员，先放下（并释放任务），否则士兵会背着人上阵
						w.drop_carried(p2, "被征召")
						if not p2.job.is_empty():
							w.release_job(p2)
							p2.job = {}
						p2.set_meta("goto_bed", false)
						w._wake_pawn(p2)
		"move":
			for id in cmd.ids:
				var p3 = w.entities.get(int(id))
				if p3 != null and p3.etype == "pawn" and p3.drafted:
					var cell6 := Vector2i(int(cmd.cell[0]), int(cmd.cell[1]))
					var dst: Vector2i = w.find_nearby_passable(cell6, 3)
					if dst != Vector2i(-1, -1):
						p3.order_cell = dst
						p3.order_target = 0
						p3.path = w.find_path(p3.cell, dst, p3)
		"atk":
			for id in cmd.ids:
				var p4 = w.entities.get(int(id))
				if p4 != null and p4.etype == "pawn" and p4.drafted:
					p4.order_target = int(cmd.target)
					p4.order_cell = Vector2i(-1, -1)
					p4.path.clear()
		"speed":
			w.speed = clampi(int(cmd.v), 0, 3)
		"depart":
			# 自由沙盒中启程回国：按外交关系决定结局（仅信标点燃后可用）
			if w.won and not w.over:
				var ending := "return"
				if Factions.met(w, "serpent") and Factions.rel(w, "serpent") >= 60.0:
					ending = "serpent"
				elif Factions.met(w, "empire") and Factions.rel(w, "empire") >= 60.0:
					ending = "empire"
				w.ending_id = ending
				w.over = true
				if ending == "serpent":
					w.push_event("殖民者与羽蛇部族结盟，决定留在雨林——羽蛇之盟。", "info")
				elif ending == "empire":
					w.push_event("驶向黄金帝国，向皇帝献上新大陆的版图——黄金之臣。", "info")
				else:
					w.push_event("殖民者们收拾行装，随帝国的远征军踏上归途——这段传奇，将被人传颂。", "info")
		"declare_free":
			# 新结局：留在新大陆建立独立城邦
			if w.won and not w.over:
				w.ending_id = "free_city"
				w.over = true
				w.push_event("殖民者升起自己的旗帜：自由之城宣告建立！", "info")
		"equip_best":
			var p5 = w.entities.get(int(cmd.pawn))
			if p5 != null and p5.etype == "pawn" and p5.faction == 0:
				var wid2: int = w.find_best_weapon_item(p5)
				if wid2 != 0:
					if not p5.job.is_empty():
						w.release_job(p5)
					p5.job = {}
					p5.set_meta("swap_weapon", p5.weapon != "")
					p5.job = {"type": "equip", "target": wid2, "stage": "goto"}
		"stop":
			for id in cmd.ids:
				var p6 = w.entities.get(int(id))
				if p6 != null and p6.etype == "pawn" and p6.faction == 0:
					if not p6.job.is_empty():
						w.release_job(p6)
					p6.job = {}
					p6.path.clear()
					p6.order_cell = Vector2i(-1, -1)
					p6.order_target = 0
		"trade":
			w._do_trade(cmd)
		"force_equip":
			var p7 = w.entities.get(int(cmd.pawn))
			var it2 = w.entities.get(int(cmd.item))
			if p7 != null and p7.etype == "pawn" and p7.faction == 0 \
					and it2 != null and it2.etype == "item" and Defs.WEAPONS.has(it2.item_id):
				if not p7.job.is_empty():
					w.release_job(p7)
					p7.job = {}
				p7.set_meta("swap_weapon", p7.weapon != "")
				p7.job = {"type": "equip", "target": int(cmd.item), "stage": "goto"}
		"bury_here":
			# 玩家手动指定尸体→坟墓（殖民者会自动接手安葬任务）
			var corpse_id := int(cmd.get("corpse", 0))
			var grave_id := int(cmd.get("grave", 0))
			if w.entities.has(corpse_id) and w.entities.has(grave_id) \
					and str(w.entities[corpse_id].item_id) == "corpse_human" \
					and w.entities[grave_id].etype == "bld" \
					and bool(Defs.BUILDINGS[w.entities[grave_id].def_id].get("grave", false)) \
					and not w.entities[grave_id].used:
				var has_job := false
				for j in w.board.jobs.values():
					if str(j.type) == "bury" and int(j.target) == corpse_id:
						has_job = true
						break
				if not has_job:
					var ccell: Vector2i = w.entities[corpse_id].cell
					# manual=true：rescan 不会把玩家手动下的安葬令当成过期任务删掉
					w.board.jobs[w.board.next_id] = {"id": w.board.next_id, "type": "bury", "target": corpse_id,
						"cell": [ccell.x, ccell.y], "claimed": 0, "grave": grave_id, "manual": true,
						"who": str(w.entities[corpse_id].get_meta("who", "逝者"))}
					w.board.next_id += 1


static func _do_trade(w, cmd: Dictionary) -> void:
	# P1-12：恶意/异常包可能缺字段，全部用 get 并做类型校验，避免主机崩溃
	var m = w.entities.get(int(cmd.get("merchant", 0)))
	if m == null or m.etype != "pawn" or int(m.faction) != 2:
		return
	if not (cmd.has("give") and cmd.has("get") and cmd.has("give_n") and cmd.has("get_n")):
		return
	var give: String = str(cmd.get("give", ""))
	var get_: String = str(cmd.get("get", ""))
	var gn: int = int(cmd.get("give_n", 0))
	var qn: int = int(cmd.get("get_n", 0))
	if not Defs.ITEMS.has(give) or not Defs.ITEMS.has(get_) or gn <= 0 or qn <= 0:
		return
	# 动态货单校验：只接受该商人当前挂出的交易（防止旧 UI/作弊指令凭空造物）
	if not m.trade_offers.is_empty():
		var matched := false
		for off in m.trade_offers:
			if str(off.give) == give and str(off.get) == get_ \
					and int(off.give_n) == gn and int(off.get_n) == qn:
				matched = true
				break
		if not matched:
			w.push_event("商人没有这样的报价。", "warn", false)
			return
	if w.count_item(give) < gn:
		w.push_event("物资不足，交易失败。", "danger", false)
		return
	w.remove_items(give, gn)
	w.add_item(get_, qn, m.cell)
	w.apply_mood_all("以物易物", 3.0, 0.3)
	# 派系关系：交易额越大越增好感
	if str(m.faction_id) != "":
		Factions.on_trade(w, str(m.faction_id), gn + qn)
	w.push_event("与%s完成了交易：%s×%d 换来 %s×%d。" % [
		str(m.title), Defs.ITEMS[give].name, gn, Defs.ITEMS[get_].name, qn], "info")

