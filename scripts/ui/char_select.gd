extends Control
## 开局选人：从8名随机幸存者中挑选3-6名。

signal launch(picked: Array)

const TU := preload("res://scripts/ui/theme_util.gd")

var picked: Array = []
var cards := {}   # index -> card panel
var _built := false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

func populate() -> void:
	picked.clear()
	cards.clear()
	if _built:
		for c in get_children():
			if c.name != "Bg":
				c.queue_free()
		_built = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = Color(0.06, 0.08, 0.055)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 60
	root.offset_right = -60
	root.offset_top = 24
	root.offset_bottom = -20
	root.add_theme_constant_override("separation", 12)
	add_child(root)
	var title := TU.label("挑选你的远征队（3 - 6人）", 26, TU.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)
	var hint := TU.label("点击卡片选择或取消。第一位成员将被任命为总督。", 14, TU.COL_TEXT_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)
	for i in Session.candidates.size():
		var card := _make_card(i, Session.candidates[i])
		grid.add_child(card)
		cards[i] = card
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 16)
	root.add_child(bottom)
	var count_label := TU.label("已选 0 人", 16)
	bottom.add_child(count_label)
	var launch_btn := TU.btn("启 程", func() -> void: _launch(), Vector2(200, 44))
	bottom.add_child(launch_btn)
	count_label.name = "CountLabel"

func _make_card(idx: int, data: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 300)
	_style(panel, false)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	panel.add_child(v)
	var gov := bool(data.get("gv", false))
	var name_l := TU.label(("★ " if gov else "") + str(data.nm), 19, TU.COL_ACCENT if gov else TU.COL_TEXT)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(name_l)
	var sub := TU.label("%s · %d岁" % ["男" if data.gd == "m" else "女", int(data.ag)], 13, TU.COL_TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var title_l := TU.label("总督" if gov else str(data.ti), 14, TU.COL_TEXT)
	title_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title_l)
	v.add_child(HSeparator.new())
	v.add_child(TU.label("技能", 13, TU.COL_TEXT_DIM))
	for s in Defs.SKILLS:
		var row := HBoxContainer.new()
		v.add_child(row)
		row.add_child(TU.label(Defs.SKILL_NAMES[s], 13, TU.COL_TEXT_DIM))
		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = 10
		bar.value = int(data.sk[s])
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(120, 12)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(bar)
		var vl := TU.label(str(int(data.sk[s])), 13)
		row.add_child(vl)
	v.add_child(TU.label("特性", 13, TU.COL_TEXT_DIM))
	var tr_txt := "无"
	if not data.tr.is_empty():
		var parts: Array = []
		for t in data.tr:
			parts.append(Defs.TRAITS[t].name)
		tr_txt = "、".join(parts)
	v.add_child(TU.label(tr_txt, 13, TU.COL_OK))
	var tip := TU.label("", 12, TU.COL_TEXT_DIM)
	tip.name = "Tip"
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tip)
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_toggle(idx, data, panel))
	return panel

func _toggle(idx: int, data: Dictionary, panel: PanelContainer) -> void:
	if picked.has(idx):
		picked.erase(idx)
		_style(panel, false)
		(panel.get_node("VBoxContainer/Tip") as Label).text = ""
	else:
		if picked.size() >= 6:
			return
		picked.append(idx)
		_style(panel, true)
	var order := picked.find(idx)
	if order >= 0:
		var tip := panel.get_node("VBoxContainer/Tip") as Label
		tip.text = "第%d位（%s）" % [order + 1, "总督" if order == 0 else "队员"]
	var cl := get_node("../..") as Control
	# 更新计数
	_update_count()

func _update_count() -> void:
	var l := find_child("CountLabel", true, false) as Label
	if l != null:
		l.text = "已选 %d 人" % picked.size()

func _style(panel: PanelContainer, sel: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = TU.COL_PANEL if not sel else Color(0.20, 0.22, 0.12)
	sb.border_color = TU.COL_ACCENT if sel else TU.COL_ACCENT_DARK
	sb.set_border_width_all(2 if sel else 1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", sb)

func _launch() -> void:
	if picked.size() < 3:
		return
	var out: Array = []
	for i in picked:
		out.append(Session.candidates[i])
	launch.emit(out)
