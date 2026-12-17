extends "res://scripts/ui/ui_window.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 人物管理窗口：统一查看殖民者属性（生命/饥饿/精力/心情/社交/娱乐），
## 调整工作优先级（1-4 循环），指派床位（每床对应一人）。
## 现代重制版：卡片化行布局 + 分段优先级按钮 + 开合动画。

const Health := preload("res://scripts/sim/health.gd")

var hud
var scroll: ScrollContainer
var list_box: VBoxContainer
var matrix_box: VBoxContainer
var matrix_rows := {}      # pid -> {name: Label, btns: {work: Button}}
var matrix_sig := ""
var show_matrix := true     # 总览矩阵默认展开（6-12 人规模派工效率最高）
var rows := {}            # pid -> 行内控件引用
var _sig := ""
var prison_box: VBoxContainer
var _prison_sig := "__init__"  # 首次 refresh 必须重建一次牢房区

func _ready() -> void:
	super()
	set_title("人物管理")
	# ── 全员工作优先级矩阵（行=殖民者，列=工种；左键+/右键-，0=禁用）
	var mat_head := TU.hbox(6)
	content.add_child(mat_head)
	var mt := TU.label("── 工作总览矩阵（左键 +1 / 右键 -1，0 = 禁用）──", 12, TU.COL_ACCENT)
	mt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mat_head.add_child(mt)
	var tog := TU.btn("收起" if show_matrix else "展开", func() -> void:
		show_matrix = not show_matrix
		toggle_matrix_visibility(), Vector2(56, 24))
	mat_head.add_child(tog)
	matrix_box = TU.vbox(2)
	content.add_child(matrix_box)
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(680, 420)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	list_box = TU.vbox(6)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_box)
	# Phase 6：牢房与俘虏管理（独立于殖民者卡片，始终可见）
	prison_box = TU.vbox(4)
	content.add_child(prison_box)
	_ensure_matrix_row_header()

func toggle_matrix_visibility() -> void:
	matrix_box.visible = show_matrix

## 矩阵表头：工种缩写（列宽与数据格对齐）
func _ensure_matrix_row_header() -> void:
	for c in matrix_box.get_children():
		c.queue_free()
	var head := TU.hbox(2)
	var hl := TU.label("殖民者", 11, TU.COL_TEXT_DIM)
	hl.custom_minimum_size = Vector2(88, 0)
	head.add_child(hl)
	for work in Defs.WORKS:
		var l := TU.label(str(Defs.WORK_NAMES[str(work)]), 10, TU.COL_TEXT_DIM)
		l.custom_minimum_size = Vector2(56, 0)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(l)
	matrix_box.add_child(head)

## 重建矩阵数据行（殖民者集合变化时）
func _rebuild_matrix(w) -> void:
	matrix_rows.clear()
	# 表头固定第一行
	while matrix_box.get_child_count() > 1:
		var extra = matrix_box.get_child(matrix_box.get_child_count() - 1)
		matrix_box.remove_child(extra)
		extra.queue_free()
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead:
			continue
		var row := TU.hbox(2)
		var nm := TU.label(("★" if p.governor else "") + str(p.pname), 11, TU.COL_TEXT)
		nm.custom_minimum_size = Vector2(88, 0)
		nm.clip_text = true
		row.add_child(nm)
		var btns := {}
		for work in Defs.WORKS:
			var wk: String = str(work)
			var b := Button.new()
			b.custom_minimum_size = Vector2(56, 22)
			b.focus_mode = Control.FOCUS_NONE
			b.add_theme_font_size_override("font_size", 10)
			b.gui_input.connect(_on_matrix_input.bind(int(pid), wk))
			row.add_child(b)
			btns[wk] = b
		matrix_box.add_child(row)
		matrix_rows[int(pid)] = {"name": nm, "btns": btns}

## 矩阵单元格交互：左键 +1（到 4 后回 0），右键 -1
func _on_matrix_input(ev: InputEvent, pid: int, work: String) -> void:
	if not (ev is InputEventMouseButton) or not ev.pressed:
		return
	var btn := ev as InputEventMouseButton
	var w = Session.world
	if w == null:
		return
	var p = w.entities.get(pid)
	if p == null or p.dead:
		return
	var cur: int = int(p.priorities.get(work, 2))
	var nv: int = 0
	if btn.button_index == MOUSE_BUTTON_LEFT:
		nv = (cur + 1) % 5
	elif btn.button_index == MOUSE_BUTTON_RIGHT:
		nv = (cur + 4) % 5
	else:
		return
	Session.request_command({"op": "pri", "pawn": pid, "work": work, "v": nv})
	_update_rows(w)

## 矩阵数值刷新：显示「技能★ / 优先级」
func _update_matrix(w) -> void:
	for pid in matrix_rows.keys():
		var p = w.entities.get(pid)
		if p == null or p.dead:
			continue
		var refs = matrix_rows[pid]
		(refs.name as Label).text = ("★" if p.governor else "") + str(p.pname)
		for work in Defs.WORKS:
			var wk: String = str(work)
			var v: int = int(p.priorities.get(wk, 2))
			var sk_key: String = str(p._skill_of(wk))
			var sv: int = int(p.skill(sk_key)) if sk_key != "" else -1
			var b: Button = refs.btns[wk]
			b.text = "%d·%s" % [v, "—" if sv < 0 else "★%d" % sv]
			b.tooltip_text = "%s：%s优先级 %s（左键+ / 右键-）" % [
				str(Defs.WORK_NAMES[wk]),
				"" if sv < 0 else "技能 %d，" % sv,
				"禁用" if v == 0 else str(v)]
			var col: Color
			match v:
				0: col = Color(TU.COL_DANGER.r, TU.COL_DANGER.g, TU.COL_DANGER.b, 0.55)
				1: col = TU.COL_ACCENT
				2: col = TU.COL_TEXT
				3: col = TU.COL_TEXT_DIM
				_: col = Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.55)
			b.add_theme_color_override("font_color", col)

func toggle() -> void:
	if visible:
		close_win()
		return
	open_for(0)

func open_for(pid: int) -> void:
	_sig = ""
	var vp := get_viewport_rect().size
	_default_pos = Vector2(clampf(vp.x * 0.5 + 40.0, 20.0, maxf(20.0, vp.x - 740.0)), 64.0)
	open_win()
	refresh()
	# 定位到指定人物所在行
	if pid != 0 and rows.has(pid):
		var r = rows[pid]
		if r.has("card") and is_instance_valid(r.card):
			scroll.scroll_vertical = int(maxf(0.0, (r.card as Control).position.y))

# ---------------------------------------------------------------- 构建与刷新
func _sig_of(w) -> String:
	var parts: Array = []
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead:
			continue
		parts.append("%d:%d" % [int(pid), int(p.bed_id)])
	for e in w.all_of_etype("bld"):
		if e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("bed", false)):
			parts.append("b%d:%d,%d" % [int(e.id), e.cell.x, e.cell.y])
	return ";".join(parts)

func refresh() -> void:
	if not visible:
		return
	var w = Session.world
	if w == null:
		close_win()
		return
	var sig := _sig_of(w)
	if sig != _sig:
		_sig = sig
		_rebuild(w)
	# 殖民者集合变化时重建矩阵行
	var msig := ""
	for pid in w.colonists:
		var mp = w.entities.get(pid)
		if mp != null and not mp.dead:
			msig += "%d;" % int(pid)
	if msig != matrix_sig:
		matrix_sig = msig
		_rebuild_matrix(w)
	_update_rows(w)
	_update_matrix(w)
	var psig := _prison_sig_of(w)
	if psig != _prison_sig:
		_prison_sig = psig
		_rebuild_prison(w)

func _rebuild(w) -> void:
	rows.clear()
	for c in list_box.get_children():
		list_box.remove_child(c)
		c.queue_free()
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead:
			continue
		var card := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.135, 0.155, 0.112, 0.92)
		csb.border_color = TU.COL_BORDER
		csb.set_border_width_all(1)
		csb.set_corner_radius_all(TU.R_BTN)
		csb.content_margin_left = 10
		csb.content_margin_right = 10
		csb.content_margin_top = 8
		csb.content_margin_bottom = 8
		card.add_theme_stylebox_override("panel", csb)
		list_box.add_child(card)
		var rv := TU.vbox(4)
		card.add_child(rv)
		var pid_i: int = int(pid)
		# ── 首行：名字 / 状态 / 操作按钮
		var head := TU.hbox(6)
		rv.add_child(head)
		var nm := TU.title("", 15)
		nm.custom_minimum_size = Vector2(170, 0)
		nm.clip_text = true
		head.add_child(nm)
		var st := TU.label("", 12, TU.COL_TEXT_DIM)
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		st.clip_text = true
		head.add_child(st)
		var draft := TU.btn("", func() -> void: pass, Vector2(64, 26))
		draft.pressed.connect(_on_draft.bind(pid_i))
		head.add_child(draft)
		head.add_child(TU.btn("停止", func() -> void:
			Session.request_command({"op": "stop", "ids": [pid_i]}), Vector2(52, 26)))
		head.add_child(TU.btn("装备最优", func() -> void:
			Session.request_command({"op": "equip_best", "pawn": pid_i}), Vector2(84, 26)))
		# ── 需求条（两列网格）
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 3)
		rv.add_child(grid)
		var bars := {}
		for item in [["生命", TU.COL_OK], ["饥饿", Color(0.85, 0.65, 0.25)],
				["精力", Color(0.35, 0.6, 0.85)], ["心情", TU.COL_PURPLE],
				["社交", Color(0.75, 0.55, 0.85)], ["娱乐", Color(0.35, 0.75, 0.65)]]:
			var cell := HBoxContainer.new()
			cell.add_theme_constant_override("separation", 5)
			var lb := TU.label(str(item[0]), 12, TU.COL_TEXT_DIM)
			lb.custom_minimum_size = Vector2(36, 0)
			cell.add_child(lb)
			var b := TU.bar(Color(item[1]), 200.0, 9.0)
			cell.add_child(b)
			grid.add_child(cell)
			bars[str(item[0])] = b
		# ── 技能 / 特性 / 武器
		var sk := TU.label("", 11, TU.COL_TEXT_DIM)
		sk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rv.add_child(sk)
		# ── 交情（挚友/不和）
		var rel := TU.label("", 11, TU.COL_TEXT_DIM)
		rel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rv.add_child(rel)
		# ── 工作优先级（分段胶囊按钮）
		var pri_head := TU.hbox(8)
		rv.add_child(pri_head)
		pri_head.add_child(TU.label("工作优先级（1 最优先 · 0 禁用）", 12, TU.COL_TEXT_DIM))
		var pri := HBoxContainer.new()
		pri.add_theme_constant_override("separation", 4)
		rv.add_child(pri)
		var pri_btns := {}
		for work in Defs.WORKS:
			var wk: String = str(work)
			var b := TU.btn("", func() -> void: pass, Vector2(0, 26))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.clip_text = true
			b.pressed.connect(_on_pri.bind(pid_i, wk))
			pri.add_child(b)
			pri_btns[wk] = b
		# ── 作息排班（24 小时格：0 自由 / 1 工作 / 2 娱乐 / 3 睡眠，点击轮转）
		var sched_head := TU.hbox(6)
		rv.add_child(sched_head)
		var slbl := TU.label("作息", 12, TU.COL_TEXT_DIM)
		slbl.custom_minimum_size = Vector2(34, 0)
		sched_head.add_child(slbl)
		sched_head.add_child(TU.label("工/娱/睡/闲（点击小时格切换）", 11, TU.COL_TEXT_DIM))
		var sched_row := TU.hbox(2)
		rv.add_child(sched_row)
		var sched_btns: Array = []
		for hh in 24:
			var hb := Button.new()
			hb.custom_minimum_size = Vector2(15, 20)
			hb.focus_mode = Control.FOCUS_NONE
			hb.add_theme_font_size_override("font_size", 9)
			hb.tooltip_text = "%02d:00" % hh
			hb.pressed.connect(_on_sched.bind(pid_i, hh))
			sched_row.add_child(hb)
			sched_btns.append(hb)
		var sched_opt := OptionButton.new()
		sched_opt.add_item("标准作息")
		sched_opt.add_item("全工作")
		sched_opt.add_item("夜班")
		sched_opt.add_item("自由")
		sched_opt.tooltip_text = "一键套用作息模板"
		sched_opt.item_selected.connect(_on_sched_preset.bind(pid_i))
		sched_head.add_child(TU.spacer(4, 0))
		sched_head.add_child(sched_opt)
		# ── 床位认领（每床对应一人）
		var bedrow := TU.hbox(6)
		rv.add_child(bedrow)
		var bl := TU.label("床位", 12, TU.COL_TEXT_DIM)
		bl.custom_minimum_size = Vector2(34, 0)
		bedrow.add_child(bl)
		var bed_opt := OptionButton.new()
		bed_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bed_ids: Array = [0]
		bed_opt.add_item("自动（就近空床）")
		for e in w.all_of_etype("bld"):
			if not (e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("bed", false))):
				continue
			var owner_name := ""
			for opid in w.colonists:
				var op = w.entities.get(opid)
				if op != null and not op.dead and int(op.bed_id) == int(e.id) \
						and int(e.bed_owner) == int(opid):
					owner_name = str(op.pname)
					break
			var suffix := " · 空" if owner_name == "" else (" · " + owner_name)
			bed_opt.add_item("床 (%d,%d)%s" % [e.cell.x, e.cell.y, suffix])
			bed_ids.append(int(e.id))
		var cur_idx: int = bed_ids.find(int(p.bed_id))
		bed_opt.selected = maxi(0, cur_idx)
		bed_opt.item_selected.connect(_on_bed.bind(pid_i, bed_ids))
		bedrow.add_child(bed_opt)
		rows[pid_i] = {"card": card, "nm": nm, "st": st, "draft": draft,
			"hp": bars["生命"], "hunger": bars["饥饿"], "sleep": bars["精力"],
			"mood": bars["心情"], "social": bars["社交"], "fun": bars["娱乐"],
			"sk": sk, "rel": rel, "pri_btns": pri_btns, "bed": bed_opt,
			"sched_btns": sched_btns, "sched_opt": sched_opt}

## 牢房与俘虏区签名：俘虏集合（含牢房封闭性）/ 囚床集合 / 押送令变化时重建
func _prison_sig_of(w) -> String:
	var parts: Array = []
	for pid in w.captives:
		var ce = w.entities.get(int(pid))
		var ok_room: bool = ce != null and w.prison_room_ok(ce.cell)
		parts.append("c%d:%s" % [int(pid), "1" if ok_room else "0"])
	for bid in w.prison_beds:
		parts.append("b%d" % int(bid))
	for eid in w.escort_orders:
		parts.append("e%d" % int(eid))
	for gid in w.escort_chains:
		parts.append("q%d:%s" % [int(gid), str(w.escort_chains[gid])])
	return "|".join(parts)

## 重建「牢房与俘虏」区：列出在押俘虏（可劝降/放走/审讯/赎金）、押送状态与空缺囚床
func _rebuild_prison(w) -> void:
	if prison_box == null:
		return
	for c in prison_box.get_children():
		prison_box.remove_child(c)
		c.queue_free()
	var captive_ids: Array = []
	for pid in w.captives:
		var p = w.entities.get(int(pid))
		if p != null and not p.dead and int(p.faction) == 1:
			captive_ids.append(int(pid))
	var free_beds: int = 0
	for bid in w.prison_beds:
		var b = w.entities.get(int(bid))
		if b == null or b.state != "ok":
			continue
		if int(b.bed_user) == 0 or not w.entities.has(int(b.bed_user)):
			free_beds += 1
	prison_box.add_child(TU.label("── 牢房与俘虏（在押 %d ／ 空闲囚床 %d）──" % [captive_ids.size(), free_beds],
		12, TU.COL_ACCENT))
	var unsafe := 0
	for cid0 in captive_ids:
		var ce0 = w.entities.get(int(cid0))
		if ce0 != null and not w.prison_room_ok(ce0.cell):
			unsafe += 1
	if unsafe > 0:
		prison_box.add_child(TU.label(
			"⚠ %d 名俘虏的牢房不封闭——补齐围墙与门，否则他们随时会越狱！" % unsafe,
			11, TU.COL_DANGER))
	# v2.10：押送队列（已下押送令、尚未入狱的俘虏）与囚车容量
	var queued: Array = []
	for eid2 in w.escort_orders:
		var qp = w.entities.get(int(eid2))
		if qp != null and not qp.dead:
			queued.append(str(qp.pname))
	if not queued.is_empty():
		var cap: int = w.cart_capacity()
		var cart_txt: String = ("（有囚车：一次可押 %d 人）" % (cap + 1)) if cap > 0 \
			else "（建「囚车」可一次押多人）"
		prison_box.add_child(TU.label("押送队列：%s%s" % ["、".join(queued), cart_txt], 11, TU.COL_WARN))
	if captive_ids.is_empty():
		var hint := "暂无俘虏。把封闭房间里的床设为囚床后，右键倒地的袭击者即可押送。"
		if free_beds == 0:
			hint = "暂无俘虏；也还没有空闲囚床（需在封闭房间里放床并右键设为囚床）。"
		var hl := TU.label(hint, 11, TU.COL_TEXT_DIM)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		prison_box.add_child(hl)
		return
	for cpid in captive_ids:
		var pr = w.entities.get(int(cpid))
		if pr == null:
			continue
		var room_ok: bool = w.prison_room_ok(pr.cell)
		var st := "在押"
		if w.escort_orders.has(int(cpid)):
			st = "押送中"
		elif not room_ok:
			st = "在押·牢房不封闭"
		var row := TU.hbox(8)
		prison_box.add_child(row)
		var nm := TU.label("%s（%s）" % [str(pr.pname), st], 12,
			TU.COL_DANGER if not room_ok else TU.COL_WARN)
		nm.custom_minimum_size = Vector2(220, 0)
		nm.clip_text = true
		row.add_child(nm)
		var id_i: int = int(cpid)
		row.add_child(TU.btn("劝降", func() -> void:
			Session.request_command({"op": "recruit", "id": id_i}), Vector2(72, 26)))
		row.add_child(TU.btn("放走", func() -> void:
			Session.request_command({"op": "release", "id": id_i}), Vector2(72, 26)))
		row.add_child(TU.btn("审讯", func() -> void:
			Session.request_command({"op": "interrogate", "id": id_i}), Vector2(66, 26)))
		row.add_child(TU.btn("赎金", func() -> void:
			Session.request_command({"op": "ransom", "id": id_i}), Vector2(66, 26)))
		row.add_child(TU.label("每日喂食/劝降；审讯每日一次；牢房不封闭会越狱", 11, TU.COL_TEXT_DIM))

func _update_rows(w) -> void:
	for pid in rows.keys():
		var p = w.entities.get(pid)
		var r = rows[pid]
		if p == null or p.dead:
			(r.card as Control).visible = false
			continue
		(r.card as Control).visible = true
		var role_txt: String = "总督" if p.governor else str(p.title)
		(r.nm as Label).text = ("★ " if p.governor else "") + str(p.pname) + ("" if role_txt == "" else " · " + role_txt)
		(r.st as Label).text = _status_of(p)
		(r.draft as Button).text = "解除" if p.drafted else "征召"
		(r.draft as Button).disabled = p.downed
		r.hp.set_target(clampf(float(p.hp) / float(p.max_hp), 0, 1))
		r.hunger.set_target(clampf(float(p.hunger) / 100.0, 0, 1))
		r.sleep.set_target(clampf(float(p.sleep) / 100.0, 0, 1))
		r.mood.set_target(clampf(float(p.mood) / 100.0, 0, 1))
		r.social.set_target(clampf(float(p.social) / 100.0, 0, 1))
		r.fun.set_target(clampf(float(p.fun) / 100.0, 0, 1))
		var sk_parts: Array = []
		for s in Defs.SKILLS:
			sk_parts.append("%s%d" % [Defs.SKILL_NAMES[s], p.skill(s)])
		var tr_txt := "无特性"
		if not p.traits.is_empty():
			var tp: Array = []
			for t in p.traits:
				tp.append(str(Defs.TRAITS[t].name))
			tr_txt = "；".join(tp)
		var weapon_txt := "徒手"
		if str(p.weapon) != "":
			weapon_txt = str(Defs.WEAPONS[p.weapon].name)
		(r.sk as Label).text = "技能 %s ｜ 特性 %s ｜ 武器 %s" % [
			" ".join(sk_parts), tr_txt, weapon_txt]
		# 交情行
		var best_f: Array = []
		var rivals: Array = []
		for rpid in p.rels:
			var qp = w.entities.get(int(rpid))
			if qp == null or qp.dead:
				continue
			var tier: String = p.rel_tier(int(rpid))
			if tier == "best":
				best_f.append(str(qp.pname))
			elif tier == "rival":
				rivals.append(str(qp.pname))
		var rel_txt := "交情：尚无深交"
		if not best_f.is_empty() or not rivals.is_empty():
			rel_txt = "交情："
			if not best_f.is_empty():
				rel_txt += "挚友 " + "、".join(best_f)
			if not rivals.is_empty():
				rel_txt += ("；" if not best_f.is_empty() else "") + "不和 " + "、".join(rivals)
		(r.rel as Label).text = rel_txt
		for work in Defs.WORKS:
			var wk: String = str(work)
			var v: int = int(p.priorities.get(wk, 2))
			var b: Button = r.pri_btns[wk]
			b.text = "%s %s" % [Defs.WORK_NAMES[wk], "—" if v == 0 else str(v)]
			# 优先级色阶：1 金 → 4 暗；0 为禁用（半透明红）
			var col: Color
			match v:
				0: col = Color(TU.COL_DANGER.r, TU.COL_DANGER.g, TU.COL_DANGER.b, 0.6)
				1: col = TU.COL_ACCENT
				2: col = TU.COL_TEXT
				3: col = TU.COL_TEXT_DIM
				_: col = Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.55)
			b.add_theme_color_override("font_color", col)
		# 作息排班：按当前档位着色（0 自由/1 工作/2 娱乐/3 睡眠）
		var sch: Array = p.schedule
		for hh in 24:
			var hb: Button = r.sched_btns[hh]
			var tv: int = int(sch[hh]) if sch.size() == 24 else 0
			hb.text = "·" if tv == 0 else ["", "工", "娱", "睡"][tv]
			var tc: Color = [Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.6),
				TU.COL_ACCENT, TU.COL_PURPLE, TU.COL_BLUE][tv]
			hb.add_theme_color_override("font_color", tc)

func _status_of(p) -> String:
	if p.downed:
		return "倒地！（等待救援）"
	if p.breaking:
		return "精神崩溃中"
	if p.sleeping:
		var bed_txt := "睡觉中"
		if p.bed_id != 0 and Session.world != null and Session.world.entities.has(p.bed_id):
			bed_txt = "睡觉中（自己床上）"
		return bed_txt
	var s := str(p.job_label) if str(p.job_label) != "" else "空闲"
	if int(p.faction) == 0:
		if Health.bleeding(p) > 0.0:
			s += " ｜ 流血中"
		elif Health.injured(p):
			s += " ｜ 受伤"
		if not p.diseases.is_empty():
			s += " ｜ " + Health.diseases_text(p)
	if p.drafted:
		s += "（征召中）"
	if not p.carried.is_empty():
		s += " ｜ 搬着%s×%d" % [Defs.ITEMS[p.carried[0]].name, int(p.carried[1])]
	return s

func _on_pri(pid: int, work: String) -> void:
	var w = Session.world
	if w == null:
		return
	var p = w.entities.get(pid)
	if p == null or p.dead:
		return
	var nv: int = (int(p.priorities.get(work, 2)) + 1) % 5
	Session.request_command({"op": "pri", "pawn": pid, "work": work, "v": nv})
	_update_rows(w)

## 作息小时格点击：自由 → 工作 → 娱乐 → 睡眠 → 自由
func _on_sched(pid: int, hour: int) -> void:
	var w = Session.world
	if w == null:
		return
	var p = w.entities.get(pid)
	if p == null or p.dead:
		return
	var cur: int = int(p.schedule[hour]) if p.schedule.size() == 24 else 0
	Session.request_command({"op": "sched", "pawn": pid, "hour": hour, "v": (cur + 1) % 4})
	_update_rows(w)

## 作息模板一键套用：标准 / 全工作 / 夜班 / 自由
func _on_sched_preset(idx: int, pid: int) -> void:
	var names := ["standard", "all_work", "night", "free"]
	Session.request_command({"op": "sched_preset", "pawn": pid,
		"preset": names[clampi(idx, 0, names.size() - 1)]})

func _on_bed(idx: int, pid: int, bed_ids: Array) -> void:
	if idx < 0 or idx >= bed_ids.size():
		return
	Session.request_command({"op": "assign_bed", "pawn": pid, "bed": int(bed_ids[idx])})

func _on_draft(pid: int) -> void:
	var w = Session.world
	if w == null:
		return
	var p = w.entities.get(pid)
	if p == null or p.dead:
		return
	Session.request_command({"op": "draft", "ids": [pid], "on": not p.drafted})
