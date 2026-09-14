extends Control
## 选中人物浮动菜单：跟随被选中的殖民者，提供针对该人物的操作。
## 多选时菜单出现在首个选中者旁，操作作用于全部选中者。

const TU := preload("res://scripts/ui/theme_util.gd")

var hud
var menu_panel: PanelContainer
var btn_box: VBoxContainer
var title_label: Label
var built_for := -2  # -2=未构建

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = TU.COL_BG
	sb.border_color = TU.COL_ACCENT
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	menu_panel.add_theme_stylebox_override("panel", sb)
	add_child(menu_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	menu_panel.add_child(v)
	title_label = TU.label("", 12, TU.COL_ACCENT)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title_label)
	btn_box = VBoxContainer.new()
	btn_box.add_theme_constant_override("separation", 2)
	v.add_child(btn_box)
	visible = false

func _buttons() -> Array:
	var w = Session.world
	if w == null:
		return []
	var gv = hud._gv()
	if gv == null:
		return []
	var ids: Array = []
	for id in gv.selection:
		var e = w.entities.get(id)
		if e != null and e.etype == "pawn" and e.faction == 0 and not e.dead:
			ids.append(id)
	if ids.is_empty():
		return []
	var p = w.entities.get(ids[0])
	var out: Array = []
	var any_undrafted := false
	var any_drafted := false
	for id in ids:
		var pp = w.entities.get(id)
		if pp != null:
			if pp.drafted:
				any_drafted = true
			else:
				any_undrafted = true
	if any_undrafted:
		out.append(["征召 (D)", func() -> void: _set_draft(ids, true)])
	if any_drafted:
		out.append(["解除征召", func() -> void: _set_draft(ids, false)])
	out.append(["停止行动", func() -> void: _stop(ids)])
	if ids.size() == 1:
		out.append(["工作优先级", func() -> void: hud.open_priority_for(int(ids[0]))])
	else:
		out.append(["工作优先级", func() -> void: hud.toggle_priority()])
	# 装备最优武器：存在更优武器时显示
	var want_equip := false
	for id in ids:
		var pp2 = w.entities.get(id)
		if pp2 != null and pp2.weapon == "" or (pp2 != null and w.best_weapon_pref_index(pp2.pos) < w.weapon_pref_index(str(pp2.weapon))):
			want_equip = true
			break
	if want_equip:
		out.append(["装备最优武器", func() -> void:
			for id2 in ids:
				Session.request_command({"op": "equip_best", "pawn": int(id2)})
			hud.close_menus()])
	return out

func _set_draft(ids: Array, on: bool) -> void:
	Session.request_command({"op": "draft", "ids": ids.duplicate(), "on": on})
	hud.close_menus()

func _stop(ids: Array) -> void:
	Session.request_command({"op": "stop", "ids": ids.duplicate()})
	hud.close_menus()

func refresh() -> void:
	var w = Session.world
	var gv = hud._gv()
	if w == null or gv == null or gv.selection.is_empty():
		visible = false
		return
	var ids: Array = []
	for id in gv.selection:
		var e = w.entities.get(id)
		if e != null and e.etype == "pawn" and e.faction == 0 and not e.dead:
			ids.append(id)
	if ids.is_empty():
		visible = false
		return
	var p = w.entities.get(ids[0])
	# 菜单按钮集变化时重建
	if built_for != ids.size() * 1000000 + int(p.drafted):
		_rebuild(ids)
	# 跟随人物（世界→屏幕坐标）
	var screen_pos: Vector2 = gv.get_canvas_transform() * (p.rpos * 32.0)
	var vp := get_viewport_rect().size
	var size := menu_panel.get_combined_minimum_size()
	var pos := screen_pos + Vector2(26, -size.y - 14)
	pos.x = clampf(pos.x, 6, vp.x - size.x - 6)
	pos.y = clampf(pos.y, 6, vp.y - size.y - 100)
	menu_panel.position = pos
	visible = true

func _rebuild(ids: Array) -> void:
	built_for = ids.size() * 1000000 + int(Session.world.entities.get(ids[0]).drafted)
	for c in btn_box.get_children():
		c.queue_free()
	title_label.text = "已选 %d 人" % ids.size() if ids.size() > 1 else str(Session.world.entities.get(ids[0]).pname)
	for item in _buttons():
		var b := TU.btn(str(item[0]), item[1], Vector2(150, 28))
		btn_box.add_child(b)
