extends Control
## 选中人物浮动菜单：跟随被选中的殖民者，提供针对该人物的操作。
## 多选时菜单出现在首个选中者旁，操作作用于全部选中者。

const TU := preload("res://scripts/ui/theme_util.gd")

var hud
var menu_panel: PanelContainer
var btn_box: VBoxContainer
var title_label: Label
var built_for := "-2"  # 选中者 id 集合+征召态的签名；未构建为 "-2"
var _was_visible := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_panel = PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG, TU.COL_ACCENT_DARK, TU.R_PANEL, 12)
	menu_panel.add_theme_stylebox_override("panel", sb)
	add_child(menu_panel)
	var v := TU.vbox(3)
	menu_panel.add_child(v)
	title_label = TU.title("", 12)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title_label)
	btn_box = TU.vbox(2)
	v.add_child(btn_box)
	visible = false

func _buttons(ids: Array) -> Array:
	var w = Session.world
	if w == null:
		return []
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
		out.append(["人物管理", func() -> void: hud.open_priority_for(int(ids[0]))])
	else:
		out.append(["人物管理", func() -> void: hud.toggle_priority()])
	# 装备最优武器：存在更优武器时显示
	var want_equip := false
	for id in ids:
		var pp2 = w.entities.get(id)
		if pp2 != null and (pp2.weapon == "" or w.best_weapon_pref_index(pp2.pos) < w.weapon_pref_index(str(pp2.weapon))):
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
		if visible:
			visible = false
		_was_visible = false
		return
	# 右键菜单打开时让位，避免两菜单重叠
	if hud.context != null and hud.context.is_open():
		if visible:
			visible = false
			_was_visible = false
		return
	var ids: Array = []
	for id in gv.selection:
		var e = w.entities.get(id)
		if e != null and e.etype == "pawn" and e.faction == 0 and not e.dead:
			ids.append(id)
	if ids.is_empty():
		if visible:
			visible = false
		_was_visible = false
		return
	var p = w.entities.get(ids[0])
	# 签名包含选中者身份：换人即重建，杜绝「菜单始终是同一个人」
	var ids_key := ""
	for id in ids:
		ids_key += "%d," % int(id)
	var key := ids_key + "|%d" % int(p.drafted)
	if built_for != key:
		_rebuild(ids, key)
	# 跟随人物（世界→屏幕坐标）
	var screen_pos: Vector2 = gv.get_canvas_transform() * (p.rpos * 32.0)
	var vp := get_viewport_rect().size
	var size := menu_panel.get_combined_minimum_size()
	var pos := screen_pos + Vector2(26, -size.y - 14)
	pos.x = clampf(pos.x, 6, vp.x - size.x - 6)
	pos.y = clampf(pos.y, 6, vp.y - size.y - 100)
	menu_panel.position = pos
	visible = true
	if visible and not _was_visible:
		menu_panel.modulate.a = 1.0  # 跟随菜单不做重动画，保持稳定
	_was_visible = visible

func _rebuild(ids: Array, key: String) -> void:
	built_for = key
	for c in btn_box.get_children():
		btn_box.remove_child(c)
		c.queue_free()
	var w = Session.world
	var first = w.entities.get(ids[0])
	title_label.text = "已选 %d 人" % ids.size() if ids.size() > 1 else str(first.pname)
	for item in _buttons(ids):
		btn_box.add_child(TU.btn(str(item[0]), item[1], Vector2(156, 28)))
