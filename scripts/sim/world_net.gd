extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 世界网络增量同步（从 world.gd 拆出的领域模块）：
##   Dirty-Set 差量打包、客户端应用、索引维护与特效队列。
## 所有函数以显式 w（SimWorld）参数工作，便于单独测试与维护。

const PawnC := preload("res://scripts/sim/pawn.gd")
const Health := preload("res://scripts/sim/health.gd")
const Factions := preload("res://scripts/sim/factions.gd")
const Caravan := preload("res://scripts/sim/caravan.gd")
const AnimalC := preload("res://scripts/sim/animal.gd")
const ItemC := preload("res://scripts/sim/item_entity.gd")
const BldC := preload("res://scripts/sim/building.gd")
const PawnGen := preload("res://scripts/sim/pawn_gen.gd")

# ---------------------------------------------------------------- 网络增量
static func net_farm(w) -> Dictionary:
	var out := {}
	for c in w.farm_zones:
		var z: Dictionary = w.farm_zones[c]
		out["%d,%d" % [c.x, c.y]] = [z.crop, int(z.g * 100), 1 if z.sown else 0]
	return out

static func net_cells(w, dict: Dictionary) -> Array:
	var out: Array = []
	for c in dict:
		out.append([c.x, c.y])
	return out

## 储物区过滤配置的紧凑序列化
static func net_scfg(w) -> Array:
	var out: Array = []
	for c in w.stock_cfg:
		var cf: Dictionary = w.stock_cfg[c]
		out.append([c.x, c.y, cf.get("cats", []), int(cf.get("pri", 2))])
	return out

## 生成增量包：始终发送动态实体（人物/动物/建筑，通常 <200 个）+ 本周期脏物品/植被
## + 删除列表 + 区域/科技/事件 + 独立特效队列；每 600 tick（约 60 秒）做一次全量纠偏，
## 低频兜底漏标造成的客户端幽灵状态，同时避免 10 秒一次几十万字节的全量包。
static func delta_dict(w, since_ev: int) -> Dictionary:
	var full: bool = w.t - w.net_full_t >= 600
	if full:
		w.net_full_t = w.t
	var ents: Array = []
	for e in w.entities.values():
		var et: String = str(e.etype)
		# 静态植被/物资仅在变更或全量纠偏时打包（3,700+ 常量实体不再每 0.25 秒全量重发）
		if et != "pawn" and et != "animal" and et != "bld" and not full and not w.dirty_ids.has(e.id):
			continue
		# 新实体首包带全字段，之后只发变化字段（包体压缩一半）
		ents.append(e.net_dict(full or w.new_net_ids.has(e.id)))
	var d := {
		"t": w.t, "sp": w.speed, "ov": w.over, "we": w.weather, "se": w.season,
		"ents": ents, "del": w.removed_ids.duplicate(),
		"stock": w.net_cells(w.stock_zones), "scfg": w.net_scfg(), "farm": w.net_farm(),
		"pz": w.net_cells(w.pasture_zones), "aa": w.net_cells(w.activity_area),
		"shel": 1 if w.shelter else 0, "fs": w.net_cells(w.fish_des),
		"td": w.tame_des.keys(), "sd": w.slaughter_des.keys(),
		"chop": w.net_cells(w.chop_des), "mine": w.net_cells(w.mine_des),
		"forage": w.net_cells(w.forage_des), "cbush": w.net_cells(w.clear_bush_des),
		"hunt": w.hunt_des.keys(), "decon": w.decon_des.keys(),
		# Phase 5：牢房与术后任务（体积只有几个 id，直接随包同步）
		"pb": w.prison_beds.keys(), "cap": w.captives.keys(),
		"esc": w.escort_orders.duplicate(), "surg": w.surgery_orders.duplicate(true),
		"ch": w.pending_choices.duplicate(true),
		"sty": w.story.duplicate(true),
		"ev": w.events_since(since_ev), "fx": w.net_fx.duplicate(true),
		"home": [w.home.x, w.home.y],
		"rprog": w.research_prog.duplicate(), "rdone": w.research_done.duplicate(),
		"rtgt": w.research_target,
		"msi": w.milestone_idx, "st": w.stats.duplicate(),
		"fac": Factions.to_dict(w),
		"cvs": _caravans_net(w),
		"hist": w.history,
		"wn": w.won, "wat": w.win_at,
		# P1-14：结局 id 必须同步，否则客户端恒显「归途已开」而看不到羽蛇/黄金/自由城邦结局
		"en": str(w.ending_id),
	}
	# 野火只在集合变化时同步（只发格子坐标，客户端仅渲染火层）
	if w.fires_dirty:
		var fired: Array = []
		for c in w.fires:
			fired.append([c.x, c.y])
		d["fr"] = fired
	return d

## 远征队紧凑同步：[id, dest, phase, 人数, eta_t]
static func _caravans_net(w) -> Array:
	var out: Array = []
	for cv in w.caravans:
		var ph: String = str(cv.get("phase", "travel"))
		var eta: int = int(cv.get("arrive_t", 0)) if ph == "travel" else int(cv.get("return_t", 0))
		out.append([int(cv.get("id", 0)), str(cv.get("dest", "")), ph,
			(cv.get("members", []) as Array).size(), eta])
	return out

## 权威端广播成功后清空本周期待同步队列（必须在 w.delta_dict 之后调用）
static func net_ack(w) -> void:
	w.dirty_ids.clear()
	w.new_net_ids.clear()
	w.removed_ids.clear()
	w.net_fx.clear()
	w.fires_dirty = false

static func events_since(w, since: int) -> Array:
	var out: Array = []
	for ev in w.events_log:
		if int(ev.seq) > since:
			out.append(ev)
	return out

## 供UI日志面板读取的最近事件
static func events_recent(w, n: int) -> Array:
	if w.events_log.size() <= n:
		return w.events_log.duplicate()
	return w.events_log.slice(w.events_log.size() - n)

static func apply_delta(w, d: Dictionary) -> void:
	## 客户端：应用权威增量
	w.t = int(d.t)
	w.speed = int(d.sp)
	w.over = bool(d.ov)
	w.weather = str(d.get("we", "clear"))
	w.season = str(d.get("se", "dry"))
	for rid in d.del:
		var old = w.entities.get(int(rid))
		if old == null:
			continue
		# P1-13：原先只从 entities 里摘掉，漏清 bld_cell/item_index/动态集合/图块队列与任务索引，
		# 客户端于是长期残留「战鼓 BGM 不停 / 砍完的树还立着 / 小地图鬼影 / 每帧遍历劣化」。
		# 统一走 remove_entity（与权威端同一条清理路径），再补客户端特有的名单维护。
		w.remove_entity(old)
		# 人物死亡/离场：同步 w.colonists 与 w.governor，客户端列表不能留幽灵
		if old.etype == "pawn":
			w.colonists.erase(int(rid))
			if w.governor == old:
				w.governor = null
		# 被删实体若是餐桌/床：清掉引用它的人的占用
		if old.etype == "bld":
			for e2 in w.entities.values():
				if e2.etype == "pawn" and int(e2.table_id) == int(rid):
					e2.table_id = 0
				if e2.etype == "pawn" and int(e2.bed_id) == int(rid):
					e2.bed_id = 0
	for ed in d.ents:
		var id := int(ed.i)
		var e = w.entities.get(id)
		if e == null:
			e = w._spawn_from_net(ed)
			if e == null:
				continue
			w.entities[id] = e
			w._sync_indexes_add(e)
			# 新出现的殖民者加入名单（击杀/离场时由 del 分支移除）
			if e.etype == "pawn" and int(ed.get("fc", 0)) == 0 and not w.colonists.has(id):
				w.colonists.append(id)
		# 物资腐坏/合并会改 item_id，建筑完工/拆除会改 state：先记下旧值用于重建索引与渲染队列
		var old_iid: String = str(e.item_id) if e.etype == "item" else ""
		var old_cell: Vector2i = e.cell
		var old_state: String = str(e.state) if e.etype == "bld" else ""
		w._apply_net_fields(e, ed)
		if e.etype == "item":
			if str(e.item_id) != old_iid or e.cell != old_cell:
				if w.item_index.has(old_cell) and w.item_index[old_cell].get(old_iid) == e:
					w.item_index[old_cell].erase(old_iid)
					if w.item_index[old_cell].is_empty():
						w.item_index.erase(old_cell)
				if not w.item_index.has(e.cell):
					w.item_index[e.cell] = {}
				w.item_index[e.cell][e.item_id] = e
				w.dirty_ids[e.id] = true
			# 灌木结果/消失状态改变：客户端图块层需要重画
			if w._is_static_flora(str(e.item_id)) and (ed.has("hb") or old_iid != str(e.item_id)):
				w.flora_changed.append([e.cell, str(e.item_id)])
		elif e.etype == "bld":
			# 地板蓝图完工/被拆：客户端地板层与 A* 都要刷新
			if str(e.state) != old_state and bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
				w.floor_changed.append([e.cell, str(e.def_id) if str(e.state) == "ok" else ""])
				w._mark_astar_dirty()
			if str(e.state) != old_state and str(e.state) == "ok":
				w._regions_mark_dirty()
	# 野火状态（仅集合变化时携带；客户端只用于渲染火层）
	if d.has("fr"):
		w.fires.clear()
		for fc in d.fr:
			w.fires[Vector2i(int(fc[0]), int(fc[1]))] = 1
		w.fires_dirty = false
	w.stock_zones.clear()
	for c in d.stock:
		w.stock_zones[Vector2i(int(c[0]), int(c[1]))] = true
	w.stock_cfg.clear()
	for c in d.get("scfg", []):
		w.stock_cfg[Vector2i(int(c[0]), int(c[1]))] = {
			"cats": (c[2] as Array).duplicate(), "pri": int(c[3])}
	w.pasture_zones.clear()
	for c in d.get("pz", []):
		w.pasture_zones[Vector2i(int(c[0]), int(c[1]))] = true
	w.activity_area.clear()
	for c in d.get("aa", []):
		w.activity_area[Vector2i(int(c[0]), int(c[1]))] = true
	w.shelter = int(d.get("shel", 0)) == 1
	if d.has("fac"):
		Factions.from_dict(w, d.fac)
	if d.has("hist") and typeof(d.hist) == TYPE_ARRAY:
		w.history = (d.hist as Array).duplicate(true)
	# 远征队：客户端只用摘要显示（成员实体由主机保管）
	w.caravans = []
	for cvin in d.get("cvs", []):
		w.caravans.append({"id": int(cvin[0]), "dest": str(cvin[1]),
			"phase": str(cvin[2]), "members": [], "members_n": int(cvin[3]),
			"arrive_t": int(cvin[4]), "return_t": int(cvin[4])})
	w.fish_des.clear()
	for c in d.get("fs", []):
		w.fish_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.tame_des.clear()
	for id in d.get("td", []):
		w.tame_des[int(id)] = true
	w.slaughter_des.clear()
	for id in d.get("sd", []):
		w.slaughter_des[int(id)] = true
	# Phase 5：牢房与术后任务（旧协议没有这些键 → 保持空，不影响兼容）
	w.prison_beds.clear()
	for id2 in d.get("pb", []):
		w.prison_beds[int(id2)] = true
	w.captives.clear()
	for id3 in d.get("cap", []):
		w.captives[int(id3)] = true
	w.escort_orders.clear()
	for pair in d.get("esc", []):
		w.escort_orders[int(pair[0])] = int(pair[1])
	w.surgery_orders.clear()
	for pair2 in d.get("surg", []):
		w.surgery_orders[int(pair2[0])] = {"part": str(pair2[1])}
	# 分支叙事事件：客户端也能看到同一个抉择弹窗（选择仍由主机裁决）
	if d.has("ch") and typeof(d.ch) == TYPE_ARRAY:
		w.pending_choices = (d.ch as Array).duplicate(true)
	if d.has("sty") and typeof(d.sty) == TYPE_DICTIONARY:
		w.story = (d.sty as Dictionary).duplicate(true)
	w.farm_zones.clear()
	for key in d.farm:
		var parts: PackedStringArray = key.split(",")
		var arr: Array = d.farm[key]
		w.farm_zones[Vector2i(int(parts[0]), int(parts[1]))] = {
			"crop": arr[0], "g": float(arr[1]) / 100.0, "sown": bool(arr[2]),
		}
	w.chop_des.clear()
	for c in d.chop:
		w.chop_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.mine_des.clear()
	for c in d.mine:
		w.mine_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.forage_des.clear()
	for c in d.get("forage", []):
		w.forage_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.clear_bush_des.clear()
	for c in d.get("cbush", []):
		w.clear_bush_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.hunt_des.clear()
	for id in d.hunt:
		w.hunt_des[int(id)] = true
	w.decon_des.clear()
	for id in d.decon:
		w.decon_des[int(id)] = true
	for ev in d.ev:
		w.events_log.append(ev)
		if w.on_event.is_valid():
			w.on_event.call(ev.txt, ev.kind)
	w.render_fx.append_array(d.fx)
	if w.render_fx.size() > 80:
		w.render_fx = w.render_fx.slice(w.render_fx.size() - 80)
	# 科技研究状态（全量覆盖，体积很小）
	w.research_prog = d.get("rprog", {}).duplicate(true)
	w.research_done = d.get("rdone", []).duplicate(true)
	w.research_target = str(d.get("rtgt", ""))
	# 目标链与统计（客户端副本同样展示「当前目标」卡）
	w.milestone_idx = clampi(int(d.get("msi", 0)), 0, w.MILESTONES.size())
	w.stats = d.get("st", {"raiders_slain": 0}).duplicate(true)
	w.won = bool(d.get("wn", false))
	w.win_at = int(d.get("wat", 0))
	if d.has("en"):
		w.ending_id = str(d.en)

static func _spawn_from_net(w, ed: Dictionary):
	match ed.et:
		"pawn":
			var p = PawnC.new()
			p.setup_pawn(int(ed.i), int(ed.get("fc", 0)), Vector2i(int(ed.c[0]), int(ed.c[1])))
			return p
		"animal":
			var a = AnimalC.new()
			a.setup_animal(int(ed.i), ed.sp, Vector2i(int(ed.c[0]), int(ed.c[1])))
			return a
		"item":
			var it = ItemC.new()
			it.setup_item(int(ed.i), ed.it, int(ed.n), Vector2i(int(ed.c[0]), int(ed.c[1])))
			return it
		"bld":
			var b = BldC.new()
			b.setup_bld(int(ed.i), ed.df, Vector2i(int(ed.c[0]), int(ed.c[1])))
			b.state = "ok" if int(ed.get("bp", 0)) == 0 else "bp"
			return b
	return null

static func _apply_net_fields(w, e, ed: Dictionary) -> void:
	match e.etype:
		"pawn":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(float(ed.p[0]), float(ed.p[1]))
			e.faction = int(ed.get("fc", 0))
			# P1-14：招降/阵亡后阵营变化要同步维护殖民者名单，
			# 原先只在「新建实体」时 join，招降的人客户端永远不在名单里。
			if e.faction == 0:
				if not w.colonists.has(int(e.id)):
					w.colonists.append(int(e.id))
			else:
				w.colonists.erase(int(e.id))
			if ed.has("nm"):
				e.pname = ed.get("nm", "")
			if ed.has("ti"):
				e.title = ed.get("ti", "")
				e.governor = str(ed.ti) == "总督"
			if ed.has("gd"):
				e.gender = ed.get("gd", "m")
			if ed.has("ag"):
				e.age = int(ed.get("ag", 30))
			e.hp = float(ed.hp)
			if ed.has("mx"):
				e.max_hp = float(ed.get("mx", 100))
			e.hunger = float(ed.hu)
			e.sleep = float(ed.sl)
			e.weapon = ed.get("wp", "")
			e.drafted = bool(ed.get("dr", 0))
			e.downed = bool(ed.get("ds", 0))
			e.sleeping = bool(ed.get("sg", 0))
			if ed.has("tr"):
				e.traits = ed.get("tr", [])
			if ed.has("sk"):
				e.skills = ed.get("sk", {})
			if ed.has("pr4"):
				e.priorities = ed.get("pr4", {})
			if ed.has("sch"):
				e.schedule = PawnC.SCHED_PARSE(str(ed.sch), PawnGen.standard_schedule())
			if ed.has("fid"):
				e.faction_id = str(ed.fid)
			# Phase 6：情感关系（伴侣/师徒）随全量包同步
			if ed.has("pt"):
				e.partner = int(ed.pt)
				e.mentor_id = int(ed.get("mn", e.mentor_id))
				e.apprentice_id = int(ed.get("ap", e.apprentice_id))
			if ed.has("offers") and typeof(ed.offers) == TYPE_ARRAY:
				e.trade_offers = (ed.offers as Array).duplicate(true)
			# 健康系统：部位百分比 / 伤口 / 疾病（客户端信息卡与状态显示）
			if ed.has("bparts"):
				var bpa: Array = ed.bparts
				for hpi in mini(bpa.size(), Health.PARTS.size()):
					var part: String = str(Health.PARTS[hpi])
					e.health_parts[part] = float(int(bpa[hpi])) / 100.0 * float(Health.PART_MAX[part])
			e.injuries = []
			for ijs in ed.get("inj", []):
				if (ijs as Array).size() < 6:
					continue
				e.injuries.append({"part": str(ijs[0]), "kind": str(ijs[1]),
					"sev": float(ijs[2]) / 100.0, "bleed": float(ijs[3]) / 1000.0,
					"band": int(ijs[4]), "inf": float(ijs[5]) / 100.0})
			if ed.has("ot") and (ed.ot as Array).size() >= 4:
				var ot: Array = ed.ot
				e.body_item = str(ot[0])
				e.head_item = str(ot[1])
				e.gear_dur["body"] = float(ot[2])
				e.gear_dur["head"] = float(ot[3])
			e.prosthetics = {}
			if ed.has("prs") and typeof(ed.prs) == TYPE_DICTIONARY:
				e.prosthetics = (ed.prs as Dictionary).duplicate()
			e.diseases = {}
			for ds in ed.get("dis", []):
				if (ds as Array).size() < 2:
					continue
				e.diseases[str(ds[0])] = {"left": float(ds[1]), "sev": 1.0}
			if ed.has("ca"):
				e.carried = ed.ca
			else:
				e.carried = []
			e.job_label = ed.get("jb", "")
			e.governor = bool(e.governor) or str(e.title) == "总督"
			e.mood = float(ed.get("md", 50))
			e.breaking = bool(ed.get("bk", 0))
			e.bed_id = int(ed.get("bd", 0))
			e.carrying_pawn = int(ed.get("cp", 0))
			e.mood_buffs = []
			# 主机序列化时压缩为 [txt, val, until]，客户端必须还原为字典数组，
			# 否则信息卡按 Dictionary 读取 b.txt / b.val 会直接崩溃。
			for b in ed.get("mb", []):
				if typeof(b) == TYPE_DICTIONARY:
					e.mood_buffs.append(b.duplicate())
				elif typeof(b) == TYPE_ARRAY and b.size() >= 3:
					e.mood_buffs.append({"txt": str(b[0]), "val": float(b[1]), "until": int(b[2])})
			e.social = float(ed.get("so", 70))
			e.fun = float(ed.get("fn", 70))
			e.rels = {}
			if ed.has("rl"):
				for rpid in ed.rl:
					e.rels[int(rpid)] = float(ed.rl[rpid])
		"animal":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			if ed.has("p"):
				e.pos = Vector2(float(ed.p[0]), float(ed.p[1]))
			else:
				e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.hp = float(ed.hp)
			e.max_hp = float(ed.get("mx", e.max_hp))
			e.state = ed.get("st", "wander")
			e.species = str(ed.get("sp", e.species))
			e.domestic = bool(ed.get("dm", e.domestic))
			# 幼崽/成年与驯化进度：客户端悬停/信息卡与缩放都要显示正确
			e.age = float(ed.get("ag", e.age))
			e.tame_prog = float(ed.get("tp", e.tame_prog))
			if str(ed.get("tm", "")) != "":
				e.temper = str(ed.tm)
			elif e.domestic:
				e.temper = "docile"
		"item":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.item_id = ed.it
			e.count = int(ed.n)
			e.variant = int(ed.get("vr", e.variant))
			# 灌木结果/再生状态（采集剧情与图像切换）
			e.has_berries = int(ed.get("hb", 1)) == 1
			if e.has_berries:
				w._mark_bush_ripe(e)
			else:
				w._unmark_bush(int(e.id))
			if ed.has("fr"):
				e.fresh = float(ed.fr) / 10.0
		"bld":
			e.cell = Vector2i(int(ed.c[0]), int(ed.c[1]))
			e.pos = Vector2(e.cell) + Vector2(0.5, 0.5)
			e.def_id = ed.df
			e.state = "ok" if int(ed.get("bp", 0)) == 0 else "bp"
			e.hp = float(ed.hp)
			e.build_progress = float(ed.get("pr", 0)) / 100.0
			e.deconstruct = bool(ed.get("dc", 0))
			# 库存整体重建：增量里缺省的键代表已经归零，不能保留旧值
			var new_inv := {}
			if ed.has("iv"):
				for pair in ed.iv:
					if int(pair[1]) > 0:
						new_inv[str(pair[0])] = int(pair[1])
			e.inv = new_inv
			if ed.has("dl"):
				for pair2 in ed.dl:
					e.delivered[pair2[0]] = int(pair2[1])
			if ed.has("us"):
				e.used = int(ed.us) == 1
			e.bed_user = int(ed.get("bu", 0))
			e.bed_owner = int(ed.get("ow", 0))
			e.users = []
			if ed.has("tu"):
				for uid in ed.tu:
					e.users.append(int(uid))
			e.bills = []
			if ed.has("bl"):
				for bl in ed.bl:
					if bl.size() < 3:
						continue
					e.bills.append({"recipe": str(bl[0]), "mode": str(bl[1]),
						"qty": int(bl[2]), "done": int(bl[3]) if bl.size() > 3 else 0,
						"paused": (int(bl[4]) == 1) if bl.size() > 4 else false})

static func _sync_indexes_add(w, e) -> void:
	if e.etype == "bld":
		if bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
			w.floor_cell[e.cell] = e.id
			w.floor_changed.append([e.cell, e.def_id])
			w._mark_astar_dirty()
		else:
			w.bld_cell[e.cell] = e.id
		w.dynamic_ids[e.id] = true
	elif e.etype == "item":
		if not w.item_index.has(e.cell):
			w.item_index[e.cell] = {}
		w.item_index[e.cell][e.item_id] = e
		if e.item_id in ["_tree", "_boulder", "_boulder_gold", "_boulder_iron"]:
			w.block_cell[e.cell] = e.id
		if w._is_static_flora(str(e.item_id)):
			w.flora_changed.append([e.cell, str(e.item_id)])
		else:
			w.dynamic_ids[e.id] = true
	elif e.etype == "pawn" or e.etype == "animal":
		w.dynamic_ids[e.id] = true
	w._track_entity(e)
