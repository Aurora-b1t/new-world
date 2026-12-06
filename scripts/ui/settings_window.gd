extends "res://scripts/ui/ui_window.gd"
## 设置窗口：画面 / 镜头 / 音效 / 游戏 / 界面，改动即时生效并持久化。
## 主菜单与游戏内 ESC 菜单共用。


func _ready() -> void:
	super()
	set_title("设置")
	content.custom_minimum_size = Vector2(470, 0)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	capturing_label = TU.label("", 11, TU.COL_TEXT_DIM)
	content.add_child(capturing_label)
	# 设置项较多（含 10 个键位）：内容放进滚动容器，
	# 保证 1280×720 下也不会被裁掉（Sprint C 多分辨率验收）
	var host_box := content.get_parent()
	if host_box != null:
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size = Vector2(478, 496)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		host_box.remove_child(content)
		scroll.add_child(content)
		host_box.add_child(scroll)
	_refresh_all()

## 键位捕获：点击某个键位按钮后，下一次按键即改绑
var _capturing := ""
var capturing_label: Label = null

func _input(event: InputEvent) -> void:
	if _capturing == "" or not visible:
		return
	if event is InputEventKey and event.pressed and not (event as InputEventKey).echo:
		var kc: int = (event as InputEventKey).keycode
		var owner: String = AppSettings.key_owner(kc, _capturing)
		if owner != "":
			capturing_label.text = "「%s」已被「%s」占用，请换一个键。" % [
				OS.get_keycode_string(kc as Key), str(AppSettings.KEY_NAMES.get(owner, owner))]
			get_viewport().set_input_as_handled()
			return
		AppSettings.set_key(_capturing, kc)
		capturing_label.text = "已把「%s」绑定到 %s。" % [
			str(AppSettings.KEY_NAMES.get(_capturing, _capturing)), OS.get_keycode_string(kc as Key)]
		_capturing = ""
		_refresh_all()
		get_viewport().set_input_as_handled()

## 打开时居中
func open_centered() -> void:
	var vp := get_viewport_rect().size
	_default_pos = Vector2((vp.x - 500.0) * 0.5, 195.0)
	open_win()

func _refresh_all() -> void:
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()
	content.add_child(_row("全屏显示", _toggle(AppSettings.display_fullscreen, AppSettings.set_fullscreen)))
	content.add_child(_row("垂直同步", _toggle(AppSettings.display_vsync, AppSettings.set_vsync)))
	content.add_child(TU.divider())
	content.add_child(_slider_row("镜头移动速度", AppSettings.camera_pan_speed, 0.4, 2.5, 0.1,
			func(v: float) -> void: AppSettings.set_pan_speed(v)))
	content.add_child(_row("平滑滚轮缩放", _toggle(AppSettings.camera_smooth_zoom, AppSettings.set_smooth_zoom)))
	content.add_child(TU.divider())
	content.add_child(_slider_row("主音量", AppSettings.audio_master, 0.0, 1.0, 0.05,
			func(v: float) -> void: AppSettings.set_master_volume(v)))
	content.add_child(_row("界面音效", _toggle(AppSettings.audio_ui, AppSettings.set_ui_sfx)))
	content.add_child(_slider_row("界面音效音量", AppSettings.audio_ui_volume, 0.0, 1.0, 0.05,
			func(v: float) -> void: AppSettings.set_ui_volume(v)))
	content.add_child(_row("背景音乐", _toggle(AppSettings.audio_music, AppSettings.set_music)))
	content.add_child(_slider_row("音乐音量", AppSettings.audio_music_volume, 0.0, 1.0, 0.05,
			func(v: float) -> void: AppSettings.set_music_volume(v)))
	content.add_child(_row("环境音", _toggle(AppSettings.audio_ambient, AppSettings.set_ambient)))
	content.add_child(_slider_row("环境音音量", AppSettings.audio_ambient_volume, 0.0, 1.0, 0.05,
			func(v: float) -> void: AppSettings.set_ambient_volume(v)))
	content.add_child(_slider_row("战斗/建造音效音量", AppSettings.audio_sfx_volume, 0.0, 1.0, 0.05,
			func(v: float) -> void: AppSettings.set_sfx_volume(v)))
	content.add_child(TU.divider())
	content.add_child(_row("自动存档", _toggle(AppSettings.autosave_enabled, AppSettings.set_autosave)))
	content.add_child(_days_row())
	content.add_child(TU.divider())
	content.add_child(_row("减少界面动效", _toggle(AppSettings.ui_no_anim, AppSettings.set_ui_no_anim)))
	content.add_child(_row("显示帧率", _toggle(AppSettings.ui_show_fps, AppSettings.set_show_fps)))
	# 键位自定义（Sprint C）：点击按钮后按下新键即可改绑，冲突会提示且不生效
	content.add_child(TU.divider())
	content.add_child(TU.label("—— 键位（点击后按下新键）——", 12, TU.COL_ACCENT))
	for action in AppSettings.KEY_ACTIONS:
		content.add_child(_key_row(str(action)))
	content.add_child(TU.btn("恢复默认键位", func() -> void:
		AppSettings.reset_keys()
		_refresh_all(), Vector2(140, 30)))

## 一行键位：动作名 + 当前按键按钮
func _key_row(action: String) -> Control:
	var h := TU.hbox(12)
	var l := TU.label(str(AppSettings.KEY_NAMES.get(action, action)), 14)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	var b := TU.btn(AppSettings.key_text(action), func() -> void:
		_capturing = action
		(capturing_label as Label).text = "请按下「%s」的新按键……" % str(AppSettings.KEY_NAMES.get(action, action)),
		Vector2(120, 28))
	h.add_child(b)
	return h

# ---------------------------------------------------------------- 行控件
func _row(name: String, ctrl: Control) -> Control:
	var h := TU.hbox(12)
	var l := TU.label(name, 14)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	h.add_child(ctrl)
	return h

func _slider_row(name: String, val: float, lo: float, hi: float, step: float, cb: Callable) -> Control:
	var h := TU.hbox(12)
	var l := TU.label(name, 14)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	s.custom_minimum_size = Vector2(190, 26)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var vl := TU.label("", 13, TU.COL_TEXT_DIM)
	vl.custom_minimum_size = Vector2(46, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# HSlider.value_changed 会传入 1 个 float 参数，回调签名必须匹配，否则 Godot 拒绝调用（P0-02）
	var _sync := func(v: float) -> void:
		vl.text = "%.2f" % v
		if cb.is_valid():
			cb.call(v)
	s.value_changed.connect(_sync)
	h.add_child(s)
	h.add_child(vl)
	# 只初始化显示文本，不能在构建界面时回调写入设置（原先初始化即触发两次写盘）
	vl.text = "%.2f" % s.value
	return h

func _days_row() -> Control:
	var h := TU.hbox(12)
	var l := TU.label("自动存档间隔", 14)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	var opt := OptionButton.new()
	for i in [1, 2, 3, 5]:
		opt.add_item("每 %d 天" % i)
	opt.selected = [1, 2, 3, 5].find(AppSettings.autosave_days)
	if opt.selected < 0:
		opt.selected = 0
	opt.item_selected.connect(func(idx: int) -> void:
		AppSettings.set_autosave_days([1, 2, 3, 5][idx]))
	h.add_child(opt)
	return h

func _toggle(on: bool, cb: Callable) -> Control:
	var c := CheckButton.new()
	c.button_pressed = on
	c.toggled.connect(func(v: bool) -> void:
		if cb.is_valid():
			cb.call(v))
	return c
