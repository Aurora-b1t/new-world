extends RefCounted
## UI 主题与构建辅助（全中文界面，殖民风格深色调）。

const COL_BG := Color(0.10, 0.12, 0.085, 0.94)
const COL_BG_SOLID := Color(0.09, 0.11, 0.08, 1.0)
const COL_PANEL := Color(0.13, 0.15, 0.10, 0.97)
const COL_ACCENT := Color(0.784, 0.635, 0.29)
const COL_ACCENT_DARK := Color(0.55, 0.44, 0.20)
const COL_TEXT := Color(0.92, 0.88, 0.76)
const COL_TEXT_DIM := Color(0.68, 0.65, 0.55)
const COL_DANGER := Color(0.85, 0.35, 0.3)
const COL_OK := Color(0.45, 0.75, 0.4)

static func font() -> FontFile:
	return load("res://assets/fonts/NotoSansSC-Regular.otf")

static func build() -> Theme:
	var th := Theme.new()
	th.default_font = font()
	th.default_font_size = 15
	# 按钮
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.20, 0.23, 0.15)
	sb.border_color = COL_ACCENT_DARK
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	var sb_h: StyleBoxFlat = sb.duplicate()
	sb_h.bg_color = Color(0.28, 0.31, 0.20)
	sb_h.border_color = COL_ACCENT
	var sb_p: StyleBoxFlat = sb.duplicate()
	sb_p.bg_color = Color(0.35, 0.33, 0.18)
	th.set_stylebox("normal", "Button", sb)
	th.set_stylebox("hover", "Button", sb_h)
	th.set_stylebox("pressed", "Button", sb_p)
	th.set_stylebox("disabled", "Button", sb_p)
	th.set_color("font_color", "Button", COL_TEXT)
	th.set_color("font_hover_color", "Button", Color.WHITE)
	th.set_color("font_pressed_color", "Button", COL_ACCENT)
	th.set_color("font_disabled_color", "Button", COL_TEXT_DIM)
	# 面板
	var panel := StyleBoxFlat.new()
	panel.bg_color = COL_PANEL
	panel.border_color = COL_ACCENT_DARK
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(5)
	panel.content_margin_left = 10
	panel.content_margin_right = 10
	panel.content_margin_top = 8
	panel.content_margin_bottom = 8
	th.set_stylebox("panel", "PanelContainer", panel)
	th.set_stylebox("panel", "Panel", panel)
	# 标签
	th.set_color("font_color", "Label", COL_TEXT)
	# 输入框
	var line := StyleBoxFlat.new()
	line.bg_color = Color(0.06, 0.07, 0.05)
	line.border_color = Color(0.3, 0.3, 0.22)
	line.set_border_width_all(1)
	line.set_corner_radius_all(3)
	line.content_margin_left = 8
	line.content_margin_right = 8
	line.content_margin_top = 4
	line.content_margin_bottom = 4
	th.set_stylebox("normal", "LineEdit", line)
	th.set_color("font_color", "LineEdit", COL_TEXT)
	th.set_color("caret_color", "LineEdit", COL_ACCENT)
	# 进度条
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0.05, 0.06, 0.04)
	pb_bg.set_corner_radius_all(2)
	var pb_fg := StyleBoxFlat.new()
	pb_fg.bg_color = COL_ACCENT
	pb_fg.set_corner_radius_all(2)
	th.set_stylebox("background", "ProgressBar", pb_bg)
	th.set_stylebox("fill", "ProgressBar", pb_fg)
	# 滚动条 & 弹窗
	var popup := StyleBoxFlat.new()
	popup.bg_color = COL_BG_SOLID
	popup.border_color = COL_ACCENT
	popup.set_border_width_all(2)
	popup.set_corner_radius_all(6)
	popup.content_margin_left = 12
	popup.content_margin_right = 12
	popup.content_margin_top = 10
	popup.content_margin_bottom = 10
	th.set_stylebox("panel", "PopupPanel", popup)
	return th

static func btn(text: String, cb: Callable, min_size := Vector2(0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	if min_size != Vector2.ZERO:
		b.custom_minimum_size = min_size
	b.pressed.connect(cb)
	return b

static func label(text: String, size := 15, color := COL_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

static func panel_style(c: Control, bg := COL_PANEL, border := COL_ACCENT_DARK) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	if c is PanelContainer:
		(c as PanelContainer).add_theme_stylebox_override("panel", sb)
	elif c is Panel:
		(c as Panel).add_theme_stylebox_override("panel", sb)
