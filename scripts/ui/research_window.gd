extends "res://scripts/ui/ui_window.gd"
## 研究窗口：科技树面板（按分支分组，点选设定研究目标）。
## 现代重制版：分支分节卡片 + 状态徽标 + 平滑进度条。


var hud
var scroll: ScrollContainer
var tree_box: VBoxContainer
var prog_label: Label
var prog_bar = null
var rows := {}          # tech -> {"btn": Button, "st": Label}
var _sig := ""

func _ready() -> void:
	super()
	set_title("研究与技艺")
	prog_label = TU.label("", 13)
	content.add_child(prog_label)
	prog_bar = TU.bar(TU.COL_ACCENT, 560.0, 8.0)
	content.add_child(prog_bar)
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(580, 410)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	tree_box = TU.vbox(5)
	tree_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(tree_box)

func toggle() -> void:
	if visible:
		close_win()
		return
	var vp := get_viewport_rect().size
	_default_pos = Vector2(clampf(vp.x * 0.5 - 310.0, 20.0, maxf(20.0, vp.x - 640.0)), 64.0)
	_sig = ""
	super()
	refresh(true)

func refresh(force := false) -> void:
	if not visible:
		return
	var w = Session.world
	if w == null:
		close_win()
		return
	# 结构变化（完成集/目标变化）才重建整棵树；进度条每帧更新
	var sig := "%s|%s" % [",".join(w.research_done), w.research_target]
	if force or sig != _sig:
		_sig = sig
		_rebuild(w)
	_update_prog(w)

func _update_prog(w) -> void:
	if w.research_target == "":
		prog_label.text = "当前没有进行中的研究——在下方选择一项（不选则自动研究最便宜的可选项）。"
		prog_bar.set_target(0.0)
		return
	var def: Dictionary = Defs.RESEARCH[w.research_target]
	var g: float = w.research_progress(w.research_target)
	prog_label.text = "正在研究「%s」：%d / %d" % [def.name, int(g), int(def.cost)]
	prog_bar.set_target(clampf(g / float(def.cost), 0.0, 1.0))

func _rebuild(w) -> void:
	for c in tree_box.get_children():
		tree_box.remove_child(c)
		c.queue_free()
	rows.clear()
	# 按分支分组渲染
	var by_branch := {}
	for tech in Defs.RESEARCH:
		by_branch_add(by_branch, tech)
	for br in Defs.RESEARCH_BRANCHES:
		if not by_branch.has(br):
			continue
		var sec := TU.label("—— %s ——" % str(Defs.RESEARCH_BRANCHES[br]), 14, TU.COL_ACCENT)
		sec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tree_box.add_child(sec)
		for tech in by_branch[br]:
			tree_box.add_child(_tech_row(w, str(tech)))

func by_branch_add(m: Dictionary, tech: String) -> void:
	var br: String = str(Defs.RESEARCH[tech].branch)
	if not m.has(br):
		m[br] = []
	m[br].append(tech)

func _tech_row(w, tech: String) -> Control:
	var def: Dictionary = Defs.RESEARCH[tech]
	var done: bool = w.research_done.has(tech)
	var avail: bool = w.tech_available(tech)
	var is_target: bool = str(w.research_target) == tech
	var locked: bool = not done and not avail
	var card := PanelContainer.new()
	var cs := StyleBoxFlat.new()
	cs.bg_color = Color(0.135, 0.155, 0.112, 0.92)
	cs.set_corner_radius_all(TU.R_BTN)
	cs.content_margin_left = 10
	cs.content_margin_right = 10
	cs.content_margin_top = 6
	cs.content_margin_bottom = 8
	if done:
		cs.border_color = Color(TU.COL_OK.r, TU.COL_OK.g, TU.COL_OK.b, 0.5)
	elif is_target:
		cs.border_color = TU.COL_ACCENT
		cs.set_border_width_all(1)
	else:
		cs.border_color = TU.COL_BORDER
	card.add_theme_stylebox_override("panel", cs)
	var row := TU.hbox(10)
	card.add_child(row)
	# 状态图标
	var ic := TU.label("✓" if done else ("🔒" if locked else ("●" if is_target else "○")),
			15, TU.COL_OK if done else (TU.COL_ACCENT if is_target else TU.COL_TEXT_DIM))
	ic.custom_minimum_size = Vector2(20, 0)
	ic.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(ic)
	# 名称按钮
	var b := TU.btn("", func() -> void: pass, Vector2(200, 28))
	if not done and avail:
		b.text = "%s（%d）" % [str(def.name), int(def.cost)]
		b.pressed.connect(func() -> void:
			Session.request_command({"op": "set_research", "tech": tech}))
	elif done:
		b.text = str(def.name)
		b.disabled = true
	else:
		b.text = "%s（%d）" % [str(def.name), int(def.cost)]
		b.disabled = true
	if is_target:
		b.add_theme_color_override("font_color", TU.COL_ACCENT_HI)
	elif done:
		b.add_theme_color_override("font_color", TU.COL_OK)
	row.add_child(b)
	# 右侧说明与进度
	var right := TU.vbox(2)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var prg := int(w.research_progress(tech))
	var status := ""
	if done:
		status = "已解锁"
	elif is_target:
		status = "研究中 %d/%d" % [prg, int(def.cost)]
	elif locked:
		status = "需先研究：" + _req_names(def)
	elif avail:
		status = "点击开始研究"
	var st := TU.label(status + "  ·  " + str(def.desc), 11, TU.COL_TEXT_DIM)
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(st)
	if is_target:
		var mini := TU.bar(TU.COL_ACCENT, 200.0, 5.0, float(prg) / maxf(1.0, float(def.cost)))
		right.add_child(mini)
	rows[tech] = {"btn": b, "st": st}
	return card

func _req_names(def: Dictionary) -> String:
	var parts: Array = []
	for r in def.req:
		parts.append(str(Defs.RESEARCH[r].name))
	return "、".join(parts)
