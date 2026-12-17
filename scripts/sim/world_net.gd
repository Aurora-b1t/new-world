extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 世界网络增量同步（从 world.gd 拆出的领域模块，v2.10 继续按专题收债）：
##   Dirty-Set 差量打包、客户端应用编排、索引维护与特效队列。
##   - 实体字段编解码 → world_net_fields.gd
##   - 区域/标记/待办状态覆盖 → world_net_zones.gd
## 所有函数以显式 w（SimWorld）参数工作，便于单独测试与维护。

const Factions := preload("res://scripts/sim/factions.gd")
const Caravan := preload("res://scripts/sim/caravan.gd")
const NetFields := preload("res://scripts/sim/world_net_fields.gd")
const NetZones := preload("res://scripts/sim/world_net_zones.gd")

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

## v2.10：囚车押送队列的紧凑序列化 [看守 id, [俘虏 id, ...]]
static func net_chains(w) -> Array:
	var out: Array = []
	for gid in w.escort_chains:
		var ids: Array = w.escort_chains[gid]
		if ids.is_empty():
			continue
		out.append([int(gid), ids.duplicate()])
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
		# v2.10：囚车押送队列与仪式演出（体积很小，随包同步）
		"ec": net_chains(w), "cer": w.ceremony.duplicate(true),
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
	_apply_removals(w, d)
	_apply_entities(w, d)
	# 区域、标记、牢房/手术/分支事件与仪式演出：整表覆盖
	NetZones.apply_zones(w, d)
	_apply_meta(w, d)

## 删除分支：统一走 remove_entity（与权威端同一条清理路径），再补客户端特有的名单维护
static func _apply_removals(w, d: Dictionary) -> void:
	for rid in d.del:
		var old = w.entities.get(int(rid))
		if old == null:
			continue
		# P1-13：原先只从 entities 里摘掉，漏清 bld_cell/item_index/动态集合/图块队列与任务索引，
		# 客户端于是长期残留「战鼓 BGM 不停 / 砍完的树还立着 / 小地图鬼影 / 每帧遍历劣化」。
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

## 实体分支：新建/更新，并把腐坏、完工、灌木结果等状态变化推回索引与渲染队列
static func _apply_entities(w, d: Dictionary) -> void:
	for ed in d.ents:
		var id := int(ed.i)
		var e = w.entities.get(id)
		if e == null:
			e = NetFields.spawn_from_net(w, ed)
			if e == null:
				continue
			w.entities[id] = e
			NetFields.sync_indexes_add(w, e)
			# 新出现的殖民者加入名单（击杀/离场时由 del 分支移除）
			if e.etype == "pawn" and int(ed.get("fc", 0)) == 0 and not w.colonists.has(id):
				w.colonists.append(id)
		# 物资腐坏/合并会改 item_id，建筑完工/拆除会改 state：先记下旧值用于重建索引与渲染队列
		var old_iid: String = str(e.item_id) if e.etype == "item" else ""
		var old_cell: Vector2i = e.cell
		var old_state: String = str(e.state) if e.etype == "bld" else ""
		NetFields.apply_net_fields(w, e, ed)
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

## 全局元数据：派系、历史、远征队、事件、特效、科技、目标链、统计与结局
static func _apply_meta(w, d: Dictionary) -> void:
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
