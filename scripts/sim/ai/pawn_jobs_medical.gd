extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 医疗与尸体处理类任务（Phase 5 从 pawn_jobs_care.gd 拆出）：
##   - 外科手术：医师带材料到手术台，把伤员扶上台后施工；
##   - 押送俘虏：把倒地俘虏扛进牢房囚床；
##   - 安葬：背起人类尸体送到坟墓。

const AI := preload("res://scripts/sim/pawn_ai.gd")
const Move := preload("res://scripts/sim/ai/pawn_move.gd")

## 外科手术（Phase 5 任务化）：医师携带材料到手术台，把伤员扶上台后施工。
## 阶段：goto_table（走到台边）→ fetch（备料/取料）→ operate（手术 6 秒）。
static func _do_surgery(w, p) -> void:
	var pat = w.entities.get(int(p.job.get("target", 0)))
	var tbl = w.entities.get(int(p.job.get("table", 0)))
	if pat == null or pat.etype != "pawn" or pat.dead or tbl == null or tbl.state != "ok" \
			or int(pat.id) == int(p.id):
		AI._abort(w, p)
		return
	var part := str(p.job.get("part", ""))
	var stage: String = str(p.job.get("stage", "goto_table"))
	if stage == "goto_table":
		AI._approach(w, p, tbl.cell, "fetch", 1.0, true)
		return
	if stage == "fetch":
		# 备料：优先把地面散料拿到手上；没有散料就上台后从仓库支取（见 consume_surgery_cost）
		var cost: Dictionary = w.surgery_cost(part)
		var mat := ""
		var need := 1
		for k in cost:
			mat = str(k)
			need = int(cost[k])
			break
		if mat == "":
			AI._abort(w, p)
			return
		if p.carried.is_empty():
			var src: int = w.find_item_source(mat, p.pos, need)
			if src != 0:
				var se = w.entities.get(src)
				if se != null and int(se.count) > 0:
					if w.is_adjacent(p.cell, se.cell) or p.cell == se.cell:
						var got: int = mini(need, int(se.count))
						w.take_from_item(se, got)
						p.carried = [mat, got]
						return
					if p.path.is_empty():
						var sdst: Vector2i = se.cell if w.pawn_can_enter(se.cell, p) else w.nearest_adjacent(se.cell, p.cell)
						if sdst == Vector2i(-1, -1):
							AI._abort(w, p)
							return
						if not Move._goto(w, p, sdst):
							return
					return
		if not (w.is_adjacent(p.cell, tbl.cell) or p.cell == tbl.cell):
			AI._approach(w, p, tbl.cell, "fetch", 1.0, true)
			return
		p.job.stage = "operate"
		p.job.wt = 0.0
		p.job.need = 6.0
		# v2.7 手术动画：器械就位（白色十字闪一下）
		w.push_fx({"k": "surgery_start", "a": Vector2(tbl.cell) + Vector2(0.5, 0.5)})
		return
	# ---- operate：站台边 → 伤员上台 → 手术进度 ----
	if not (w.is_adjacent(p.cell, tbl.cell) or p.cell == tbl.cell):
		if p.path.is_empty():
			var tdst: Vector2i = w.nearest_adjacent(tbl.cell, p.cell)
			if tdst == Vector2i(-1, -1):
				AI._abort(w, p)
				return
			if not Move._goto(w, p, tdst):
				return
		return
	# 伤员不在台边：由医师扶上手术台（倒地/睡着的伤员更需要搀扶）
	if not (w.is_adjacent(pat.cell, tbl.cell) or pat.cell == tbl.cell):
		if not pat.path.is_empty():
			return  # 伤员正在自己走过来
		var spot: Vector2i = w.find_nearby_passable(tbl.cell, 2)
		if spot == Vector2i(-1, -1) or not w.pawn_can_enter(spot, pat):
			spot = w.nearest_adjacent(tbl.cell, pat.cell)
		if spot == Vector2i(-1, -1):
			AI._abort(w, p)
			return
		pat.cell = spot
		pat.pos = Vector2(spot) + Vector2(0.5, 0.5)
		pat.path.clear()
		pat.set_meta("surgery_table", int(tbl.id))
		w.mark_dirty(int(pat.id))
		w.push_event("%s 把 %s 扶上了手术台。" % [p.display_name(), pat.display_name()], "info", false)
		return
	# 手术动画：每满一秒在手术台打一发脉冲（带当前进度，供 FxLayer 画进度弧）
	var before_wt := float(p.job.get("wt", 0.0))
	var need_wt := maxf(0.1, float(p.job.get("need", 6.0)))
	p.job.wt = before_wt + AI._work_rate(w, p) * 0.1
	if int(float(p.job.wt)) > int(before_wt):
		w.push_fx({"k": "surgery", "a": Vector2(tbl.cell) + Vector2(0.5, 0.5),
			"p": clampf(float(p.job.wt) / need_wt, 0.0, 1.0)})
	if float(p.job.wt) < need_wt:
		return
	if w.finish_surgery(p, pat, part):
		AI._finish(w, p)
	else:
		w.push_event("手术材料不足，手术中止。", "warn", false)
		AI._abort(w, p)

## 押送俘虏（Phase 5 牢房）：把倒地俘虏扛到囚床上关押。
## 复用救援的 carrying_pawn 扛人机制；送达后登记俘虏名单与床位占用。
static func _do_escort(w, p) -> void:
	var pr = w.entities.get(int(p.job.get("target", 0)))
	var bed = w.entities.get(int(p.job.get("bed", 0)))
	if pr == null or pr.dead or int(pr.faction) != 1 or bed == null or bed.state != "ok":
		if p.carrying_pawn != 0:
			p.carrying_pawn = 0
		w.drop_chain(p)
		AI._abort(w, p)
		return
	_prune_chain(w, p)
	if p.carrying_pawn == 0:
		# 走到俘虏身边并扛起
		if p.cell == pr.cell or w.is_adjacent(p.cell, pr.cell):
			p.carrying_pawn = int(pr.id)
			pr.cell = p.cell
			pr.pos = p.pos
			pr.path.clear()
			w.mark_dirty(int(pr.id))
			# v2.10 囚车押送队列：附近已下押送令的俘虏一并押走
			var extra: Array = w.chain_nearby(p, int(pr.id))
			if not extra.is_empty():
				w.escort_chains[int(p.id)] = extra
				for xid in extra:
					var xp = w.entities.get(int(xid))
					if xp != null:
						xp.cell = p.cell
						xp.pos = p.pos
						xp.path.clear()
						w.mark_dirty(int(xid))
				w.push_event("%s 用囚车一次押走 %d 名俘虏。" % [p.display_name(), extra.size() + 1],
					"info", false)
			p.job.stage = "deliver"
			return
		if p.path.is_empty():
			var dst: Vector2i = pr.cell if w.pawn_can_enter(pr.cell, p) else w.nearest_adjacent(pr.cell, p.cell)
			if dst == Vector2i(-1, -1):
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst):
				return
		return
	# 扛着走向囚床
	if p.cell == bed.cell or w.is_adjacent(p.cell, bed.cell):
		p.carrying_pawn = 0
		w.imprison(pr, bed)
		# v2.10：随车俘虏各送进自己的囚床（没有空床就就地放下，押送令保留待重新派工）
		var chain: Array = w.escort_chains.get(int(p.id), [])
		w.escort_chains.erase(int(p.id))
		for xid in chain:
			var xp = w.entities.get(int(xid))
			if xp == null or xp.dead or not bool(xp.downed) or int(xp.faction) != 1:
				continue
			var xbed = w.chain_bed(int(xid))
			if xbed != null:
				w.imprison(xp, xbed)
			else:
				xp.cell = p.cell
				xp.pos = p.pos
				xp.path.clear()
				w.mark_dirty(int(xid))
		AI._finish(w, p)
		return
	if p.path.is_empty():
		# 牢房的门是唯一入口：nearest_adjacent 会把门当作建筑格排除掉，
		# 这里用 find_nearby_passable（允许门/可通行建筑）找落点。
		var d2: Vector2i = bed.cell if w.pawn_can_enter(bed.cell, p) else w.find_nearby_passable(bed.cell, 2)
		if d2 == Vector2i(-1, -1):
			p.carrying_pawn = 0
			w.drop_chain(p)
			AI._abort(w, p)
			return
		if not Move._goto(w, p, d2):
			return

## 剔除押送队列里已失效的随车俘虏（死亡/自愈/已入狱）
static func _prune_chain(w, p) -> void:
	if not w.escort_chains.has(int(p.id)):
		return
	var kept: Array = []
	for xid in w.escort_chains[int(p.id)]:
		var xp = w.entities.get(int(xid))
		if xp != null and not xp.dead and bool(xp.downed) and int(xp.faction) == 1 \
				and not w.captives.has(int(xid)):
			kept.append(int(xid))
	if kept.is_empty():
		w.escort_chains.erase(int(p.id))
	else:
		w.escort_chains[int(p.id)] = kept

static func _do_bury(w, p) -> void:
	var grave = w.entities.get(int(p.job.get("grave", 0)))
	var stage0: String = p.job.get("stage", "fetch")
	# deliver 阶段尸体已被背起（实体已移除），只校验坟墓
	if stage0 == "deliver":
		if grave == null or grave.etype != "bld" or grave.state != "ok" or grave.used:
			if not p.carried.is_empty() and str(p.carried[0]) == "corpse_human":
				w.add_item("corpse_human", 1, p.cell)
				p.carried = []
			AI._abort(w, p)
			return
	else:
		var corpse = w.entities.get(p.job.target)
		if corpse == null or corpse.etype != "item" or str(corpse.item_id) != "corpse_human" \
				or grave == null or grave.etype != "bld" or grave.state != "ok" or grave.used:
			if not p.carried.is_empty() and str(p.carried[0]) == "corpse_human":
				w.add_item("corpse_human", 1, p.cell)
				p.carried = []
			AI._abort(w, p)
			return
	var stage: String = stage0
	if stage == "fetch":
		var corpse = w.entities.get(p.job.target)
		if not p.carried.is_empty():
			if str(p.carried[0]) == "corpse_human":
				p.job.stage = "deliver"
			else:
				w.add_item(p.carried[0], int(p.carried[1]), p.cell)
				p.carried = []
			return
		if p.cell == corpse.cell and p.path.is_empty():
			p.carried = ["corpse_human", 1]
			w.remove_entity(corpse)
			p.job.stage = "deliver"
			return
		if p.path.is_empty():
			var dst: Vector2i = corpse.cell if w.pawn_can_enter(corpse.cell, p) else w.nearest_adjacent(corpse.cell, p.cell)
			if dst == Vector2i(-1, -1):
				AI._abort(w, p)
				return
			if not Move._goto(w, p, dst):
				return
	elif stage == "deliver":
		if w.is_adjacent(p.cell, grave.cell) or p.cell == grave.cell:
			# 入葬
			if not p.carried.is_empty() and str(p.carried[0]) == "corpse_human":
				p.set_meta("bury_name", str(p.job.get("who", "逝者")))
				w.finish_bury(p, null, grave)
				p.carried = []
			AI._abort(w, p)
		else:
			if p.path.is_empty():
				var dst2: Vector2i = w.nearest_adjacent(grave.cell, p.cell)
				if dst2 == Vector2i(-1, -1):
					AI._abort(w, p)
					return
				if not Move._goto(w, p, dst2):
					return
