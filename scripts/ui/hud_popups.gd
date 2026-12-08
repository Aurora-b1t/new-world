extends RefCounted

## 顶栏（资源条/目标卡）、警报、纪事、聊天与 FPS。
## 持有 HUD 引用 hud_ref；hud.gd 保留同名薄委托，调用点无需改动。

const Defs := preload("res://scripts/data/defs.gd")
const TU := preload("res://scripts/ui/theme_util.gd")

var hud_ref = null

func _init(hud) -> void:
	hud_ref = hud

func _build_alerts(root: Control) -> void:
	hud_ref.alert_box = VBoxContainer.new()
	hud_ref.alert_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# 锚点控件的 position 会叠加锚点偏移，必须用 offset 才能贴住右上角
	hud_ref.alert_box.offset_left = -400.0
	hud_ref.alert_box.offset_right = -12.0
	hud_ref.alert_box.offset_top = 12.0
	hud_ref.alert_box.offset_bottom = 12.0
	hud_ref.alert_box.custom_minimum_size = Vector2(388, 0)
	hud_ref.alert_box.alignment = BoxContainer.ALIGNMENT_END
	hud_ref.alert_box.add_theme_constant_override("separation", 6)
	root.add_child(hud_ref.alert_box)

func _build_goal(root: Control) -> void:
	hud_ref.goal_panel = PanelContainer.new()
	hud_ref.goal_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hud_ref.goal_panel.offset_top = 78.0
	hud_ref.goal_panel.offset_bottom = 78.0
	hud_ref.goal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := TU._panel_style(TU.COL_BG, TU.COL_ACCENT_DARK, TU.R_PANEL, 10)
	hud_ref.goal_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(hud_ref.goal_panel)
	var v := TU.vbox(3)
	hud_ref.goal_panel.add_child(v)
	var trow := TU.hbox(8)
	v.add_child(trow)
	var icon := TU.label("◉", 16, TU.COL_ACCENT)
	trow.add_child(icon)
	hud_ref.goal_title = TU.title("", 15)
	hud_ref.goal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(hud_ref.goal_title)
	hud_ref.goal_prog = TU.label("", 12, TU.COL_TEXT_DIM)
	hud_ref.goal_prog.custom_minimum_size = Vector2(64, 0)
	hud_ref.goal_prog.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	trow.add_child(hud_ref.goal_prog)
	hud_ref.goal_bar = TU.bar(TU.COL_ACCENT, 380.0, 6.0)
	v.add_child(hud_ref.goal_bar)
	hud_ref.goal_hint = TU.label("", 11, TU.COL_TEXT_DIM)
	hud_ref.goal_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hud_ref.goal_hint.custom_minimum_size = Vector2(380, 0)
	v.add_child(hud_ref.goal_hint)

func _refresh_goal() -> void:
	var w = Session.world
	if w == null or hud_ref.goal_panel == null:
		return
	var ms: Dictionary = w.current_milestone()
	if ms.is_empty():
		# 全部目标完成：通关前保留一张收尾卡片，通关结算覆盖一切
		hud_ref.goal_panel.visible = not w.won and w.win_at > 0
		if hud_ref.goal_panel.visible:
			hud_ref.goal_title.text = "✓ 全部目标达成——等待帝国远征军抵达……"
			hud_ref.goal_prog.text = ""
			hud_ref.goal_bar.visible = false
			hud_ref.goal_hint.text = ""
		return
	hud_ref.goal_panel.visible = true
	hud_ref.goal_bar.visible = true
	hud_ref.goal_title.text = "目标「%s」：%s" % [str(ms.name), str(ms.goal)]
	var prg: Array = w.milestone_progress()
	if prg.size() == 2:
		hud_ref.goal_prog.text = "%s / %s" % [str(prg[0]), str(prg[1])]
		hud_ref.goal_bar.set_target(clampf(float(prg[0]) / maxf(1.0, float(prg[1])), 0.0, 1.0))
	else:
		hud_ref.goal_prog.text = ""
	hud_ref.goal_hint.text = str(ms.hint)
	_center_top(hud_ref.goal_panel)

func _build_res_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	hud_ref.res_panel = bar
	bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bar.offset_top = 10.0
	bar.offset_bottom = 10.0
	var sb := TU._panel_style(Color(0.075, 0.09, 0.068, 0.82), TU.COL_BORDER, 999, 6)
	bar.add_theme_stylebox_override("panel", sb)
	root.add_child(bar)
	hud_ref.res_box = TU.hbox(14)
	bar.add_child(hud_ref.res_box)
	_center_top(bar)

func _center_top(c: Control, y := -1.0) -> void:
	if c == null:
		return
	c.reset_size()
	var w: float = c.size.x
	var yy: float = c.offset_top if y < 0.0 else y
	c.offset_left = -w * 0.5
	c.offset_right = w * 0.5
	c.offset_top = yy
	c.offset_bottom = yy + c.size.y

func _refresh_res_bar() -> void:
	var w = Session.world
	if w == null or hud_ref.res_box == null:
		return
	var ids: Array = ["wood", "stone", "meal", "berries", "corn", "raw_meat", "herbs", "hide", "gold"]
	# 资源数变化才重建（子项为 chip）
	var sig := ""
	for item_id in ids:
		sig += "%s:%d;" % [item_id, w.count_item(item_id)]
	if hud_ref.res_box.get_meta("sig", "") != sig:
		hud_ref.res_box.set_meta("sig", sig)
		for c in hud_ref.res_box.get_children():
			hud_ref.res_box.remove_child(c)
			c.queue_free()
		var first := true
		for item_id in ids:
			if not first:
				var d := TU.label("·", 13, Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.5))
				hud_ref.res_box.add_child(d)
			first = false
			var n: int = w.count_item(item_id)
			var col := TU.COL_TEXT if n > 0 else Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.65)
			var l := TU.label("%s %d" % [Defs.ITEMS[item_id].name, n], 13, col)
			hud_ref.res_box.add_child(l)
		_center_top(hud_ref.res_panel)

func _build_log(root: Control) -> void:
	hud_ref.log_panel = PanelContainer.new()
	hud_ref.log_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hud_ref.log_panel.offset_left = 12.0
	hud_ref.log_panel.offset_right = 12.0
	hud_ref.log_panel.offset_top = -280.0
	hud_ref.log_panel.offset_bottom = -280.0
	hud_ref.log_panel.custom_minimum_size = Vector2(360, 0)
	var sb := TU._panel_style(TU.COL_BG, TU.COL_BORDER, TU.R_PANEL, 10)
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	hud_ref.log_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(hud_ref.log_panel)
	var v := TU.vbox(4)
	hud_ref.log_panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := TU.title("殖民地纪事", 13)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	hud_ref.log_collapse_btn = TU.icon_btn("展开 ▲" if not hud_ref.log_expanded else "收起 ▼", func() -> void:
		hud_ref.log_expanded = not hud_ref.log_expanded
		(hud_ref.log_collapse_btn as Button).text = "收起 ▼" if hud_ref.log_expanded else "展开 ▲", Vector2(64, 22))
	head.add_child(hud_ref.log_collapse_btn)
	hud_ref.log_box = TU.vbox(3)
	v.add_child(hud_ref.log_box)

func _refresh_log() -> void:
	var w = Session.world
	if w == null or hud_ref.log_box == null:
		return
	var evs: Array = w.events_recent(30)
	var last_seq: int = int(evs[evs.size() - 1].seq) if not evs.is_empty() else -1
	# v2.7：新的危险事件（越狱/袭击/野火/灾害）必须弹出右上角警报，不能只躺在纪事里
	_alert_new_danger(evs, last_seq)
	# 展开/收起状态也纳入缓存键：否则点「展开」后因序列号未变而不会立即重绘
	var sig := "%d|%s" % [last_seq, str(hud_ref.log_expanded)]
	if sig == str(hud_ref.log_box.get_meta("sig", "")) and hud_ref.log_box.get_child_count() > 0:
		return
	hud_ref.log_box.set_meta("sig", sig)
	hud_ref._log_last_seq = last_seq
	for c in hud_ref.log_box.get_children():
		hud_ref.log_box.remove_child(c)
		c.queue_free()
	var show_n := 9 if hud_ref.log_expanded else 3
	var recent: Array = evs.slice(maxi(0, evs.size() - show_n))
	var shown := 0
	for ev in recent:
		var col := TU.COL_TEXT_DIM
		if str(ev.kind) == "danger":
			col = TU.COL_DANGER
		elif str(ev.kind) == "info":
			col = TU.COL_TEXT
		elif str(ev.kind) == "ok":
			col = TU.COL_OK
		var l := TU.label("· " + str(ev.txt), 12, col)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(340, 0)
		hud_ref.log_box.add_child(l)
		# 收起时只高亮最新一条；展开时最新一条（列表末尾）染金
		if hud_ref.log_expanded and shown == recent.size() - 1:
			l.add_theme_color_override("font_color", TU.COL_ACCENT)
		shown += 1

## v2.7：把「本次刷新新增」的危险事件转成右上角弹出的警报（最多 3 条，防止刷屏）。
## 首次刷新只记录游标不弹窗——读档/进局时不应把历史事件重播成警报。
func _alert_new_danger(evs: Array, last_seq: int) -> void:
	if int(hud_ref._log_alert_seq) < 0 or last_seq < int(hud_ref._log_alert_seq):
		hud_ref._log_alert_seq = last_seq
		return
	var shown := 0
	for ev in evs:
		if int(ev.seq) <= int(hud_ref._log_alert_seq):
			continue
		if str(ev.kind) != "danger":
			continue
		hud_ref._on_alert(str(ev.txt), "danger")
		shown += 1
		if shown >= 3:
			break
	hud_ref._log_alert_seq = last_seq

func _build_chat(root: Control) -> void:
	hud_ref.chat_panel = PanelContainer.new()
	hud_ref.chat_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# 放在小地图上方（小地图占 -282..-94），避让重叠（P1-20）
	hud_ref.chat_panel.offset_left = -430.0
	hud_ref.chat_panel.offset_right = -12.0
	hud_ref.chat_panel.offset_top = -566.0
	hud_ref.chat_panel.offset_bottom = -306.0
	hud_ref.chat_panel.custom_minimum_size = Vector2(410, 240)
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_BORDER, TU.R_PANEL, 12)
	hud_ref.chat_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(hud_ref.chat_panel)
	# 布局：标题 + 滚动日志 + 输入框
	var v := TU.vbox(6)
	hud_ref.chat_panel.add_child(v)
	var hh := TU.hbox(8)
	v.add_child(hh)
	var tt := TU.title("联机频道", 13)
	tt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(tt)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	hud_ref.chat_log = TU.vbox(2)
	hud_ref.chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(hud_ref.chat_log)
	hud_ref.chat_edit = LineEdit.new()
	hud_ref.chat_edit.placeholder_text = "回车发送消息……"
	hud_ref.chat_edit.text_submitted.connect(func(txt: String) -> void:
		if txt.strip_edges() != "":
			Net.send_chat(txt.strip_edges())
		hud_ref.chat_edit.clear())
	v.add_child(hud_ref.chat_edit)
	# 单人模式默认隐藏联机频道（原先常驻右下角，遮挡画面并与 FPS 角标重叠）
	hud_ref.chat_panel.visible = false

func _build_fps(root: Control) -> void:
	hud_ref.fps_label = TU.label("", 12, TU.COL_TEXT_DIM)
	hud_ref.fps_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# 贴在底栏上方、联机频道面板下方，避开聊天窗与日志窗
	hud_ref.fps_label.offset_left = -130.0
	hud_ref.fps_label.offset_right = -12.0
	hud_ref.fps_label.offset_top = -78.0
	hud_ref.fps_label.offset_bottom = -56.0
	hud_ref.fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(hud_ref.fps_label)
	_apply_fps()

func _apply_fps() -> void:
	if hud_ref.fps_label == null:
		return
	hud_ref.fps_label.visible = AppSettings.ui_show_fps

func _toggle_chat() -> void:
	hud_ref.chat_panel.visible = not hud_ref.chat_panel.visible
	if hud_ref.chat_panel.visible:
		hud_ref.chat_edit.grab_focus()

func _on_chat(sender: String, text: String) -> void:
	hud_ref.chat_log.add_child(TU.label("%s：%s" % [sender, text], 13))
	if hud_ref.chat_log.get_child_count() > 60:
		hud_ref.chat_log.get_child(0).queue_free()

func _on_alert(text: String, kind: String) -> void:
	var icon := "ℹ"
	var col := TU.COL_TEXT
	var bcol := TU.COL_ACCENT_DARK
	match kind:
		"danger":
			icon = "⚠"
			col = TU.COL_DANGER
			bcol = TU.COL_DANGER
		"warn":
			icon = "⚠"
			col = TU.COL_WARN
			bcol = Color(TU.COL_WARN.r, TU.COL_WARN.g, TU.COL_WARN.b, 0.8)
		"ok":
			icon = "✓"
			col = TU.COL_OK
			bcol = Color(TU.COL_OK.r, TU.COL_OK.g, TU.COL_OK.b, 0.8)
	var l := TU.label("%s  %s" % [icon, text], 13, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(340, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.075, 0.088, 0.066, 0.92)
	sb.border_color = bcol
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(TU.R_BTN)
	sb.shadow_size = 10
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(l)
	hud_ref.alert_box.add_child(p)
	hud_ref._alerts.append({"panel": p, "born": Time.get_ticks_msec()})
	TU.appear(p, 0.22, Vector2(60, 0))
	if kind == "danger" or kind == "warn":
		var sfx = TU._sfx()
		if sfx != null:
			sfx.play("alert", 0.8)
