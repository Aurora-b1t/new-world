extends "res://scripts/ui/ui_window.gd"
## 设置窗口：画面 / 镜头 / 音效 / 游戏 / 界面，改动即时生效并持久化。
## 主菜单与游戏内 ESC 菜单共用。


func _ready() -> void:
	super()
	set_title("设置")
	content.custom_minimum_size = Vector2(470, 0)
	_refresh_all()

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
