extends Control
## UIWindow — 可拖动浮窗基类：标题栏（拖动/关闭）+ 内容区，开合带动画。
## 子类把内容塞进 `content`（VBox），并在 open/close 时调用 open_win/close_win。

const TU := preload("res://scripts/ui/theme_util.gd")

var panel: PanelContainer
var head: PanelContainer
var content: VBoxContainer
var close_btn: Button
var title_label: Label
var _drag := false
var _drag_off := Vector2.ZERO
var _moved := false          # 玩家手动拖过后不再自动复位
var _default_pos := Vector2(200, 80)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _window_style())
	add_child(panel)
	var v := TU.vbox(7)
	panel.add_child(v)
	head = PanelContainer.new()
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0.155, 0.175, 0.122)
	hsb.set_corner_radius_all(TU.R_CHIP)
	hsb.content_margin_left = 10
	hsb.content_margin_right = 6
	hsb.content_margin_top = 4
	hsb.content_margin_bottom = 4
	head.add_theme_stylebox_override("panel", hsb)
	head.mouse_default_cursor_shape = Control.CURSOR_MOVE
	head.gui_input.connect(_on_head_input)
	v.add_child(head)
	var hh := TU.hbox(8)
	head.add_child(hh)
	title_label = TU.title("", 16)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(title_label)
	close_btn = TU.icon_btn("✕", _on_close, Vector2(30, 26), "关闭")
	hh.add_child(close_btn)
	content = TU.vbox(6)
	v.add_child(content)
	visible = false

func _window_style() -> StyleBoxFlat:
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT_DARK, TU.R_PANEL, 18)
	sb.border_color = Color(TU.COL_ACCENT.r, TU.COL_ACCENT.g, TU.COL_ACCENT.b, 0.75)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	return sb

func set_title(t: String) -> void:
	title_label.text = "≡ " + t

func _on_close() -> void:
	close_win()

## 打开（pos 为空则用默认位置）
func open_win(pos := Vector2(-1, -1)) -> void:
	visible = true
	if pos.x >= 0:
		place(pos)
		_moved = true
	elif not _moved:
		place(_default_pos)
	_to_front()
	TU.appear(panel, 0.16, Vector2(0, 10))

func close_win() -> void:
	TU.vanish(panel, 0.12, func() -> void: visible = false)

func toggle() -> void:
	if visible:
		close_win()
	else:
		open_win()

## 摆放浮窗并夹在视口内
func place(pos: Vector2) -> void:
	panel.position = pos
	panel.reset_size()
	var vp := get_viewport_rect().size
	var sz := panel.get_combined_minimum_size()
	panel.position = pos.clamp(Vector2(6, 6), Vector2.ZERO.max(vp - sz - Vector2(6, 40)))

func _on_head_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_drag = ev.pressed
		if _drag:
			_drag_off = panel.position - get_global_mouse_position()
			_moved = true
			_to_front()
	elif ev is InputEventMouseMotion and _drag:
		var vp := get_viewport_rect().size
		var sz := panel.size
		var lim := Vector2(maxf(0.0, vp.x - sz.x), maxf(30.0, vp.y - sz.y))
		panel.position = (get_global_mouse_position() + _drag_off).clamp(Vector2.ZERO, lim)

## 提到同层最前
func _to_front() -> void:
	var p := get_parent()
	if p != null and is_instance_valid(p):
		p.move_child(self, p.get_child_count() - 1)
