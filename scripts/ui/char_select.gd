extends Control

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 开局选人：从8名随机幸存者中挑选3-6名。卡片悬停微亮、选中金框徽标。

signal launch(picked: Array, biome: String, difficulty: int)

const TU := preload("res://scripts/ui/theme_util.gd")

const MAX_PICK := 6

var picked: Array = []
var biome_opt: OptionButton
var diff_opt: OptionButton
var cards := {}   # index -> card panel
var _built := false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

func populate() -> void:
	picked.clear()
	cards.clear()
	if _built:
		for c in get_children():
			c.queue_free()
		_built = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.052, 0.07, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := TU.vbox(10)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 60
	root.offset_right = -60
	root.offset_top = 22
	root.offset_bottom = -18
	add_child(root)
	# 头部
	var head := HBoxContainer.new()
	root.add_child(head)
	var hv := TU.vbox(2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hv)
	var ttl := TU.label("挑选你的远征队（3 - %d 人）" % MAX_PICK, 25, TU.COL_ACCENT)
	hv.add_child(ttl)
	var hint := TU.label("点击卡片选择或取消。第一位成员将被任命为总督。", 13, TU.COL_TEXT_DIM)
	hv.add_child(hint)
	var rand_btn := TU.btn("🎲 随机选人", func() -> void: _random_pick(), Vector2(120, 36))
	rand_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(rand_btn)
	# 生物群系 / 难度剧本（自定义开局）
	var opt_row := TU.hbox(8)
	opt_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(opt_row)
	opt_row.add_child(TU.label("群系", 12, TU.COL_TEXT_DIM))
	biome_opt = OptionButton.new()
	for bid in Defs.BIOME_ORDER:
		biome_opt.add_item(str(Defs.BIOMES[bid].name))
	biome_opt.selected = 0
	biome_opt.tooltip_text = "不同群系的资源分布、疾病与火险不同"
	opt_row.add_child(biome_opt)
	opt_row.add_child(TU.label("难度", 12, TU.COL_TEXT_DIM))
	diff_opt = OptionButton.new()
	for i in 3:
		diff_opt.add_item(str(Defs.DIFFICULTIES[i].name))
	diff_opt.selected = 1
	diff_opt.tooltip_text = "难度影响开局物资、袭击规模/频率、疾病与腐败"
	opt_row.add_child(diff_opt)
	# 卡片
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for i in Session.candidates.size():
		var card := _make_card(i, Session.candidates[i])
		grid.add_child(card)
		cards[i] = card
	# 底部
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 16)
	root.add_child(bottom)
	var count_label := TU.label("已选 0 人", 15, TU.COL_TEXT_DIM)
	bottom.add_child(count_label)
	var launch_btn := TU.primary_btn("启    程", func() -> void: _launch(), Vector2(200, 46))
	bottom.add_child(launch_btn)
	count_label.name = "CountLabel"
	_built = true
	TU.appear(root, 0.22, Vector2(0, 12))

func _random_pick() -> void:
	for idx in cards.keys():
		var panel: PanelContainer = cards[idx]
		_set_selected(int(idx), false, panel)
	picked.clear()
	var n: int = mini(MAX_PICK, Session.candidates.size())
	var order: Array = range(Session.candidates.size())
	order.shuffle()
	for i in n:
		picked.append(int(order[i]))
		_set_selected(int(order[i]), true, cards[order[i]])
	_refresh_tips()
	_update_count()

## 按当前选择顺序刷新卡片角标：第 1 位即总督
func _refresh_tips() -> void:
	for idx in cards.keys():
		var panel: PanelContainer = cards[idx]
		var tip := panel.get_node_or_null("VBox/Tip")
		if tip == null:
			continue
		var order: int = picked.find(int(idx))
		if order >= 0:
			(tip as Label).text = "第%d位（%s）" % [order + 1, "总督" if order == 0 else "队员"]
		else:
			(tip as Label).text = ""

func _make_card(idx: int, data: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 300)
	_style(panel, false)
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var v := TU.vbox(4)
	v.name = "VBox"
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
		row.add_theme_constant_override("separation", 8)
		v.add_child(row)
		var nl := TU.label(Defs.SKILL_NAMES[s], 13, TU.COL_TEXT_DIM)
		nl.custom_minimum_size = Vector2(52, 0)
		row.add_child(nl)
		var bar := TU.bar(TU.COL_ACCENT, 110.0, 9.0, float(int(data.sk[s])) / 10.0)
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
	var tr := TU.label(tr_txt, 13, TU.COL_OK)
	tr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tr)
	var tip := TU.label("", 12, TU.COL_ACCENT_HI)
	tip.name = "Tip"
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tip)
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_toggle(idx, data, panel))
	panel.mouse_entered.connect(func() -> void:
		if not picked.has(idx):
			(panel as Control).modulate = Color(1.05, 1.05, 1.05))
	panel.mouse_exited.connect(func() -> void:
		(panel as Control).modulate = Color.WHITE)
	return panel

func _toggle(idx: int, data: Dictionary, panel: PanelContainer) -> void:
	if picked.has(idx):
		_set_selected(idx, false, panel)
		picked.erase(idx)
	else:
		if picked.size() >= MAX_PICK:
			return
		picked.append(idx)
		_set_selected(idx, true, panel)
	var order := picked.find(idx)
	if order >= 0:
		var tip := panel.get_node("VBox/Tip") as Label
		tip.text = "第%d位（%s）" % [order + 1, "总督" if order == 0 else "队员"]
	_refresh_tips()
	_update_count()

func _set_selected(idx: int, sel: bool, panel: PanelContainer) -> void:
	_style(panel, sel)
	var tip := panel.get_node_or_null("VBox/Tip")
	if tip is Label and not sel:
		(tip as Label).text = ""

func _update_count() -> void:
	var l := find_child("CountLabel", true, false) as Label
	if l != null:
		l.text = "已选 %d 人" % picked.size()

func _style(panel: PanelContainer, sel: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.125, 0.145, 0.105, 0.97) if not sel else Color(0.185, 0.20, 0.115)
	sb.border_color = TU.COL_ACCENT if sel else TU.COL_BORDER
	sb.set_border_width_all(2 if sel else 1)
	sb.set_corner_radius_all(TU.R_BTN)
	sb.shadow_size = 10 if sel else 0
	sb.shadow_color = Color(TU.COL_ACCENT.r, TU.COL_ACCENT.g, TU.COL_ACCENT.b, 0.25)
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
		var data: Dictionary = (Session.candidates[i] as Dictionary).duplicate(true)
		# 第一位成为总督，其余明确取消总督标记（原先未落实，默认第 0 人未选时整局无总督）
		data["gv"] = out.is_empty()
		out.append(data)
	var biome_id := str(Defs.BIOME_ORDER[clampi(biome_opt.selected, 0, Defs.BIOME_ORDER.size() - 1)])
	launch.emit(out, biome_id, clampi(diff_opt.selected, 0, 2))
