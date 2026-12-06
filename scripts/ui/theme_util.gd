extends RefCounted
## UI 主题与控件工厂（全中文界面，殖民风格深色调）。
## 一套现代观感的统一视觉语言：
##   深色半透卡片 + 古铜描边 + 柔和外阴影 + 圆角 + 金色点缀 + 动效（滑入/弹出/平滑进度条）。

# ---------------------------------------------------------------- 调色板
const COL_BG := Color(0.086, 0.102, 0.078, 0.90)        # 深色半透底（大面板）
const COL_BG_SOLID := Color(0.070, 0.085, 0.066, 1.0)   # 不透明深底（弹层/浮窗）
const COL_CARD := Color(0.125, 0.145, 0.105, 0.97)      # 卡片
const COL_PANEL := Color(0.125, 0.145, 0.105, 0.97)     # 兼容别名
const COL_INSET := Color(0.052, 0.062, 0.048, 0.9)      # 凹槽（输入/进度底）
const COL_HOVER := Color(0.20, 0.22, 0.155, 1.0)        # 悬停底色
const COL_PRESSED := Color(0.255, 0.27, 0.185, 1.0)     # 按下底色
const COL_BORDER := Color(0.34, 0.31, 0.21, 0.85)       # 日常描边
const COL_ACCENT := Color(0.788, 0.635, 0.302)          # 殖民金
const COL_ACCENT_HI := Color(0.94, 0.80, 0.47)          # 亮金（悬停）
const COL_ACCENT_DARK := Color(0.46, 0.38, 0.205)       # 暗金（描边）
const COL_TEXT := Color(0.94, 0.905, 0.80)
const COL_TEXT_DIM := Color(0.655, 0.625, 0.53)
const COL_DANGER := Color(0.90, 0.38, 0.30)
const COL_OK := Color(0.45, 0.78, 0.42)
const COL_WARN := Color(0.92, 0.72, 0.28)
const COL_BLUE := Color(0.42, 0.68, 0.92)
const COL_PURPLE := Color(0.72, 0.55, 0.85)

# 圆角基准
const R_BTN := 8
const R_PANEL := 12
const R_CHIP := 6
const R_BAR := 4

static var _theme_cache: Theme = null

## 退出前释放主题缓存：static 变量会活到进程结束，否则 Theme/字体/StyleBox 会被计为泄漏
static func clear_cache() -> void:
	_theme_cache = null

static func font() -> FontFile:
	return load("res://assets/fonts/NotoSansSC-Regular.otf")

## 动效全局开关（设置里的「减少动效」可关）
static func anim_on() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var s: Node = (ml as SceneTree).root.get_node_or_null("AppSettings")
		if s != null and bool(s.get("ui_no_anim")):
			return false
	return true

# ---------------------------------------------------------------- 主题
static func build() -> Theme:
	if _theme_cache != null:
		return _theme_cache
	var th := Theme.new()
	th.default_font = font()
	th.default_font_size = 15

	# ── 按钮 ──────────────────────────────────────────────
	th.set_stylebox("normal", "Button", _btn_style(COL_HOVER.lerp(Color(0.145, 0.165, 0.118), 0.55), COL_BORDER))
	th.set_stylebox("hover", "Button", _btn_style(COL_HOVER, COL_ACCENT.lerp(COL_BORDER, 0.35)))
	th.set_stylebox("pressed", "Button", _btn_style(COL_PRESSED, COL_ACCENT))
	th.set_stylebox("disabled", "Button", _btn_style(Color(0.13, 0.145, 0.105, 0.55), Color(0.25, 0.24, 0.18, 0.5)))
	var focus_empty := StyleBoxEmpty.new()
	th.set_stylebox("focus", "Button", focus_empty)
	th.set_color("font_color", "Button", COL_TEXT)
	th.set_color("font_hover_color", "Button", Color.WHITE)
	th.set_color("font_pressed_color", "Button", COL_ACCENT_HI)
	th.set_color("font_focus_color", "Button", COL_TEXT)
	th.set_color("font_disabled_color", "Button", Color(COL_TEXT_DIM.r, COL_TEXT_DIM.g, COL_TEXT_DIM.b, 0.55))

	# ── 面板 ──────────────────────────────────────────────
	th.set_stylebox("panel", "PanelContainer", _panel_style(COL_CARD, COL_BORDER, R_PANEL, 14))
	th.set_stylebox("panel", "Panel", _panel_style(COL_CARD, COL_BORDER, R_PANEL, 10))

	# ── 标签 ──────────────────────────────────────────────
	th.set_color("font_color", "Label", COL_TEXT)

	# ── 输入框 ────────────────────────────────────────────
	var line := _flat(COL_INSET, COL_BORDER, R_BTN)
	line.content_margin_left = 10
	line.content_margin_right = 10
	line.content_margin_top = 5
	line.content_margin_bottom = 5
	th.set_stylebox("normal", "LineEdit", line)
	var line_f: StyleBoxFlat = line.duplicate()
	line_f.border_color = COL_ACCENT
	line_f.bg_color = COL_INSET.lerp(Color(0.075, 0.088, 0.062), 0.5)
	th.set_stylebox("focus", "LineEdit", line_f)
	th.set_stylebox("read_only", "LineEdit", _flat(Color(0.09, 0.10, 0.08), Color(0.2, 0.2, 0.16), R_BTN))
	th.set_color("font_color", "LineEdit", COL_TEXT)
	th.set_color("font_placeholder_color", "LineEdit", Color(COL_TEXT_DIM.r, COL_TEXT_DIM.g, COL_TEXT_DIM.b, 0.6))
	th.set_color("caret_color", "LineEdit", COL_ACCENT)
	th.set_color("selection_color", "LineEdit", Color(COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 0.30))

	# ── 进度条 ────────────────────────────────────────────
	var pb_bg := _flat(COL_INSET, Color(0, 0, 0, 0), R_BAR)
	var pb_fg := _flat(COL_ACCENT, Color(0, 0, 0, 0), R_BAR)
	th.set_stylebox("background", "ProgressBar", pb_bg)
	th.set_stylebox("fill", "ProgressBar", pb_fg)

	# ── 滚动条 ────────────────────────────────────────────
	for bar_type in ["VScrollBar", "HScrollBar"]:
		var grab := _flat(Color(0.30, 0.30, 0.215, 0.75), Color(0, 0, 0, 0), 4)
		var grab_hl: StyleBoxFlat = grab.duplicate()
		grab_hl.bg_color = Color(0.42, 0.41, 0.30, 0.9)
		var grab_dg: StyleBoxFlat = grab.duplicate()
		grab_dg.bg_color = Color(0.24, 0.245, 0.18, 0.7)
		var track := _flat(Color(0.05, 0.058, 0.045, 0.55), Color(0, 0, 0, 0), 4)
		th.set_stylebox("grabber", bar_type, grab)
		th.set_stylebox("grabber_highlight", bar_type, grab_hl)
		th.set_stylebox("grabber_pressed", bar_type, grab_dg)
		th.set_stylebox("scroll", bar_type, track)
	# ScrollContainer 本体透明
	th.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())

	# ── 复选/开关 ─────────────────────────────────────────
	th.set_color("font_color", "CheckBox", COL_TEXT)
	th.set_color("font_color", "CheckButton", COL_TEXT)
	var cb_on := _flat(COL_ACCENT, COL_ACCENT_DARK, 4)
	var cb_off := _flat(COL_INSET, COL_BORDER, 4)
	for nm in ["checked", "checked_pressed", "checked_hover", "checked_disabled"]:
		th.set_stylebox(nm, "CheckBox", cb_on)
	for nm2 in ["unchecked", "unchecked_pressed", "unchecked_hover", "unchecked_disabled"]:
		th.set_stylebox(nm2, "CheckBox", cb_off)
	th.set_color("font_checked_color", "CheckBox", COL_TEXT)
	th.set_color("font_unchecked_color", "CheckBox", COL_TEXT_DIM)

	# ── 下拉框（OptionButton + PopupMenu）────────────────
	th.set_stylebox("normal", "OptionButton", _btn_style(Color(0.145, 0.165, 0.118), COL_BORDER))
	th.set_stylebox("hover", "OptionButton", _btn_style(COL_HOVER, COL_ACCENT.lerp(COL_BORDER, 0.35)))
	th.set_stylebox("pressed", "OptionButton", _btn_style(COL_PRESSED, COL_ACCENT))
	th.set_stylebox("disabled", "OptionButton", _btn_style(Color(0.13, 0.145, 0.105, 0.55), Color(0.25, 0.24, 0.18, 0.5)))
	th.set_stylebox("focus", "OptionButton", focus_empty)
	th.set_color("font_color", "OptionButton", COL_TEXT)
	th.set_color("font_hover_color", "OptionButton", Color.WHITE)
	th.set_color("font_disabled_color", "OptionButton", Color(COL_TEXT_DIM.r, COL_TEXT_DIM.g, COL_TEXT_DIM.b, 0.55))
	var pm := _flat(COL_BG_SOLID, COL_ACCENT_DARK, R_BTN, 8)
	th.set_stylebox("panel", "PopupMenu", pm)
	th.set_stylebox("hover", "PopupMenu", _flat(COL_HOVER, Color(0, 0, 0, 0), 4))
	th.set_color("font_color", "PopupMenu", COL_TEXT)
	th.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	th.set_color("font_disabled_color", "PopupMenu", COL_TEXT_DIM)

	# ── 滑杆 ──────────────────────────────────────────────
	var slider := _flat(COL_INSET, Color(0, 0, 0, 0), 3)
	slider.content_margin_top = 4
	slider.content_margin_bottom = 4
	th.set_stylebox("slider", "HSlider", slider)
	th.set_stylebox("grabber_area", "HSlider", _flat(COL_ACCENT, Color(0, 0, 0, 0), 3))
	th.set_stylebox("grabber_area_highlight", "HSlider", _flat(COL_ACCENT_HI, Color(0, 0, 0, 0), 3))

	# ── 分隔线 / 内嵌提示 ──────────────────────────────────
	var sep := StyleBoxLine.new()
	sep.color = Color(COL_BORDER.r, COL_BORDER.g, COL_BORDER.b, 0.5)
	sep.grow_begin = -4
	sep.grow_end = -4
	th.set_stylebox("separator", "HSeparator", sep)

	# ── 浮窗（PopupPanel 兜底）─────────────────────────────
	th.set_stylebox("panel", "PopupPanel", _panel_style(COL_BG_SOLID, COL_ACCENT_DARK, R_PANEL, 16))

	# ── 默认 Tooltip ──────────────────────────────────────
	th.set_stylebox("panel", "TooltipPanel", _flat(Color(0.055, 0.065, 0.05, 0.96), COL_BORDER, 6, 2))
	th.set_color("font_color", "TooltipLabel", COL_TEXT)

	_theme_cache = th
	return th

# ---------------------------------------------------------------- 样式构造
static func _flat(bg: Color, border: Color, radius := 0, border_w := 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	return sb

static func _btn_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := _flat(bg, border, R_BTN)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb

static func _panel_style(bg: Color, border: Color, radius := R_PANEL, shadow := 0) -> StyleBoxFlat:
	var sb := _flat(bg, border, radius)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	if shadow > 0:
		sb.shadow_size = shadow
		sb.shadow_color = Color(0, 0, 0, 0.42)
		sb.shadow_offset = Vector2(0, 3)
	return sb

## 给任意 Panel/PanelContainer 上卡片样式（兼容旧签名）
static func panel_style(c: Control, bg := COL_PANEL, border := COL_ACCENT_DARK, radius := R_PANEL) -> void:
	var sb := _panel_style(bg, border, radius, 10)
	if c is PanelContainer:
		(c as PanelContainer).add_theme_stylebox_override("panel", sb)
	elif c is Panel:
		(c as Panel).add_theme_stylebox_override("panel", sb)

# ---------------------------------------------------------------- 控件工厂
static func label(text: String, size := 15, color := COL_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func title(text: String, size := 18, color := COL_ACCENT) -> Label:
	var l := label(text, size, color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

## 普通按钮（兼容旧签名：文本 / 回调 / 最小尺寸）
static func btn(text: String, cb: Callable, min_size := Vector2(0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	if min_size != Vector2(0, 0):
		b.custom_minimum_size = min_size
	b.pressed.connect(cb)
	return _wire_button(b, false)

## 主操作按钮：金色填充、深色文字
static func primary_btn(text: String, cb: Callable, min_size := Vector2(0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	if min_size != Vector2(0, 0):
		b.custom_minimum_size = min_size
	b.pressed.connect(cb)
	var bg := _flat(COL_ACCENT, COL_ACCENT_DARK, R_BTN)
	bg.content_margin_left = 16
	bg.content_margin_right = 16
	bg.content_margin_top = 7
	bg.content_margin_bottom = 7
	var bg_h: StyleBoxFlat = bg.duplicate()
	bg_h.bg_color = COL_ACCENT_HI
	var bg_p: StyleBoxFlat = bg.duplicate()
	bg_p.bg_color = COL_ACCENT.lerp(Color(0.55, 0.42, 0.16), 0.45)
	var bg_d: StyleBoxFlat = _flat(Color(0.145, 0.155, 0.115, 0.9), Color(0.24, 0.23, 0.17, 0.6), R_BTN)
	bg_d.content_margin_left = 16
	bg_d.content_margin_right = 16
	bg_d.content_margin_top = 7
	bg_d.content_margin_bottom = 7
	b.add_theme_stylebox_override("normal", bg)
	b.add_theme_stylebox_override("hover", bg_h)
	b.add_theme_stylebox_override("pressed", bg_p)
	b.add_theme_stylebox_override("disabled", bg_d)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", Color(0.16, 0.12, 0.04))
	b.add_theme_color_override("font_hover_color", Color(0.10, 0.075, 0.02))
	b.add_theme_color_override("font_pressed_color", Color(0.12, 0.09, 0.03))
	b.add_theme_color_override("font_disabled_color", Color(0.52, 0.50, 0.42, 0.75))
	return _wire_button(b, false)

## 图标/极简按钮（透明底，悬停浮起）——工具条用
static func icon_btn(text: String, cb: Callable, min_size := Vector2(34, 30), tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	if min_size != Vector2(0, 0):
		b.custom_minimum_size = min_size
	b.pressed.connect(cb)
	var nb := _flat(Color(1, 1, 1, 0.02), Color(1, 1, 1, 0.06), R_CHIP)
	var hb := _flat(COL_HOVER, COL_ACCENT.lerp(COL_BORDER, 0.4), R_CHIP)
	var pb2 := _flat(COL_PRESSED, COL_ACCENT, R_CHIP)
	b.add_theme_stylebox_override("normal", nb)
	b.add_theme_stylebox_override("hover", hb)
	b.add_theme_stylebox_override("pressed", pb2)
	b.add_theme_stylebox_override("disabled", nb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", COL_TEXT_DIM)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", COL_ACCENT_HI)
	b.add_theme_color_override("font_disabled_color", Color(COL_TEXT_DIM.r, COL_TEXT_DIM.g, COL_TEXT_DIM.b, 0.5))
	return _wire_button(b, true)

## 小徽章/胶囊
static func chip(text: String, color := COL_ACCENT, size := 12) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := _flat(Color(color.r, color.g, color.b, 0.14), Color(color.r, color.g, color.b, 0.55), 999)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(label(text, size, color))
	return p

## 平滑动画进度条（赋值走 set_target / set_col）
static func bar(col := COL_ACCENT, w := 120.0, h := 8.0, val := 0.0) -> SmoothBar:
	var b := SmoothBar.new()
	b.set_col(col)
	b.custom_minimum_size = Vector2(w, h)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.set_target(val)
	return b

## 薄分隔线（自带留白）
static func divider(alpha := 0.5) -> Control:
	var c := ColorRect.new()
	c.color = Color(COL_BORDER.r, COL_BORDER.g, COL_BORDER.b, alpha * 0.5)
	c.custom_minimum_size = Vector2(0, 1)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func spacer(w := 0.0, h := 6.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func hbox(sep := 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func vbox(sep := 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

# ---------------------------------------------------------------- 按钮接线（音效 / 悬停微动）
static func _wire_button(b: Button, hover_tick := false) -> Button:
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sfx = _sfx()
	if sfx != null:
		b.pressed.connect(func() -> void: sfx.play("click"))
		if hover_tick:
			b.mouse_entered.connect(func() -> void: sfx.play("tick"))
	b.mouse_entered.connect(func() -> void:
		if b.disabled or not anim_on():
			return
		var tw := _tween(b, "hover")
		tw.tween_property(b, "modulate", Color(1.06, 1.06, 1.06, 1.0), 0.06))
	b.mouse_exited.connect(func() -> void:
		var tw2 := _tween(b, "hover")
		tw2.tween_property(b, "modulate", Color.WHITE, 0.12))
	return b

static func _sfx():
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Sfx")
	return null

## 节点级 Tween 管理：同名旧 tween 自动取消，避免叠加打架
static func _tween(c: CanvasItem, key := "tu") -> Tween:
	if c.has_meta("tw_" + key):
		var old = c.get_meta("tw_" + key)
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw2 := c.create_tween()
	c.set_meta("tw_" + key, tw2)
	return tw2

# ---------------------------------------------------------------- 动效
## 浮层出现：淡入 + 轻微上浮（容器管理的子控件只做淡入，避免补间覆盖容器排序）
static func appear(c: Control, dur := 0.16, slide := Vector2(0, 8)) -> void:
	c.visible = true
	var base := c.position
	var in_container: bool = c.get_parent() is Container
	if not anim_on():
		c.modulate = Color.WHITE
		c.position = base
		return
	c.modulate = Color(1, 1, 1, 0.0)
	if not in_container:
		c.position = base + slide
	var tw := _tween(c, "anim")
	tw.set_parallel(true)
	tw.tween_property(c, "modulate:a", 1.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if not in_container:
		tw.tween_property(c, "position", base, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## 浮层消失：淡出（可带回回调；结束后自动隐藏）
static func vanish(c: Control, dur := 0.14, cb := Callable()) -> void:
	if not anim_on():
		c.visible = false
		c.modulate = Color.WHITE
		if cb.is_valid():
			cb.call()
		return
	var tw := _tween(c, "anim")
	tw.set_parallel(true)
	tw.tween_property(c, "modulate:a", 0.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func() -> void:
		c.visible = false
		c.modulate = Color.WHITE
		if cb.is_valid():
			cb.call())

## 轻微弹跳（如完成目标的强调）
static func pulse(c: Control) -> void:
	if not anim_on():
		return
	c.pivot_offset = c.get_size() * 0.5
	var tw := _tween(c, "anim")
	tw.tween_property(c, "scale", Vector2(1.035, 1.035), 0.09).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

# ---------------------------------------------------------------- 平滑进度条
class SmoothBar extends ProgressBar:
	## 带目标值缓动的进度条；直接赋 value 也可用（无动画）
	## （内部类不能隐式访问外部静态函数，色值在此本地化）
	const INSET := Color(0.052, 0.062, 0.048, 0.9)
	const ACCENT := Color(0.788, 0.635, 0.302)
	const BAR_R := 4

	var _target := 0.0

	func _init() -> void:
		min_value = 0.0
		max_value = 1.0
		step = 0.0001
		show_percentage = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = INSET
		sb.set_corner_radius_all(BAR_R)
		add_theme_stylebox_override("background", sb)
		set_col(ACCENT)

	func set_target(v: float) -> void:
		_target = clampf(v, 0.0, 1.0)

	func set_col(c: Color) -> void:
		var fg := StyleBoxFlat.new()
		fg.bg_color = c
		fg.set_corner_radius_all(BAR_R)
		add_theme_stylebox_override("fill", fg)

	func _process(delta: float) -> void:
		if absf(value - _target) > 0.001:
			value = lerpf(float(value), _target, minf(1.0, delta * 9.0))
