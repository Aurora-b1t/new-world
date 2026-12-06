extends "res://scripts/ui/ui_window.gd"
## 人物管理窗口：统一查看殖民者属性（生命/饥饿/精力/心情/社交/娱乐），
## 调整工作优先级（1-4 循环），指派床位（每床对应一人）。
## 现代重制版：卡片化行布局 + 分段优先级按钮 + 开合动画。


var hud
var scroll: ScrollContainer
var list_box: VBoxContainer
var rows := {}            # pid -> 行内控件引用
var _sig := ""

func _ready() -> void:
	super()
	set_title("人物管理")
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(680, 460)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	list_box = TU.vbox(6)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_box)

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
	_update_rows(w)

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
			"sk": sk, "rel": rel, "pri_btns": pri_btns, "bed": bed_opt}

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
