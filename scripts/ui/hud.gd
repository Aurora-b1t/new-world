extends CanvasLayer

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 全中文HUD（现代重制版）：
##   顶中：资源条 + 目标卡 / 左上：信息卡 / 右上：警报浮层（滑入淡出）
##   底部：殖民者卡片 + 菜单按钮 + 建造·区域·指令弹层（上滑浮出）
##   左下：殖民地纪事 / 右下：时间·季节·天气·变速（分段控件）
##   + 选中人物浮动菜单 / 右键上下文菜单 / 悬停提示 / 交易·帮助浮层

const TU := preload("res://scripts/ui/theme_util.gd")
const PawnMenu := preload("res://scripts/ui/pawn_menu.gd")
const ContextMenu := preload("res://scripts/ui/context_menu.gd")
const Tooltip := preload("res://scripts/ui/tooltip.gd")
const TradeWindow := preload("res://scripts/ui/trade_window.gd")
const FactionWindow := preload("res://scripts/ui/faction_window.gd")
const ExpeditionWindow := preload("res://scripts/ui/expedition_window.gd")
const WorldMapWindow := preload("res://scripts/ui/world_map_window.gd")
const ChoiceDialog := preload("res://scripts/ui/choice_dialog.gd")
const StatsWindow := preload("res://scripts/ui/stats_window.gd")
const Minimap := preload("res://scripts/ui/minimap.gd")
const HelpOverlay := preload("res://scripts/ui/help_overlay.gd")
const ColonistWindow := preload("res://scripts/ui/colonist_window.gd")
const ResearchWindow := preload("res://scripts/ui/research_window.gd")
const ItemsWindow := preload("res://scripts/ui/items_window.gd")
const Health := preload("res://scripts/sim/health.gd")

var main
var info_panel: PanelContainer
var info_box: VBoxContainer
var colonist_box: HBoxContainer
var alert_box: VBoxContainer
var goal_panel: PanelContainer
var goal_title: Label
var goal_prog: Label
var goal_bar = null   # SmoothBar
var goal_hint: Label
var clock_label: Label
var weather_label: Label
var season_label: Label
var players_label: Label
var res_box: HBoxContainer = null
var res_panel: PanelContainer = null
var bottom_bar: PanelContainer = null
var log_panel: PanelContainer = null
var log_box: VBoxContainer = null
var log_collapse_btn: Button = null
var log_expanded := false
var chat_panel: PanelContainer = null
var chat_log: VBoxContainer = null
var chat_edit: LineEdit = null
var fps_label: Label = null
var mode_banner: PanelContainer = null
var mode_label: Label = null

# 浮出弹层（建造/区域/指令）
var build_popup: PanelContainer
var zone_popup: PanelContainer
var design_popup: PanelContainer
var build_grid: GridContainer
var build_scroll: ScrollContainer
var _build_anchor: Button = null
var _zone_anchor: Button = null
var _design_anchor: Button = null
var _shelter_btn: Button = null

var col_btns := {}
var speed_btns: Array = []
var pawn_menu = null
var context = null
var colonist_window = null
var research_window = null
var items_window = null
var tooltip = null
var trade_win = null
var faction_window = null
var expedition_window = null
var world_map_window = null
var choice_dialog = null
var stats_window = null
var minimap = null
var help_overlay = null
var _info_timer := 0.0
var _net_poll := 0.0
var _net_rtt := -1
var _net_loss := -1
var _settings_cb: Callable
var _alerts := []
var _log_last_seq := -1
var _info_was_visible := false
var _mode_prev := -2

func _ready() -> void:
	# P0-05：HUD 必须低于 Main.ui_layer（模态菜单/设置/存档/结算所在层），
	# 否则暂停菜单与结算画面会被顶栏、底栏遮挡且无法点击。
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_info(root)
	_build_goal(root)
	_build_res_bar(root)
	_build_alerts(root)
	_build_log(root)
	_build_bar(root)
	_build_popups(root)
	_build_chat(root)
	_build_mode_banner(root)
	_build_fps(root)
	colonist_window = ColonistWindow.new()
	colonist_window.hud = self
	root.add_child(colonist_window)
	research_window = ResearchWindow.new()
	research_window.hud = self
	root.add_child(research_window)
	items_window = ItemsWindow.new()
	items_window.hud = self
	root.add_child(items_window)
	pawn_menu = PawnMenu.new()
	pawn_menu.hud = self
	root.add_child(pawn_menu)
	context = ContextMenu.new()
	context.hud = self
	root.add_child(context)
	tooltip = Tooltip.new()
	tooltip.hud = self
	root.add_child(tooltip)
	trade_win = TradeWindow.new()
	trade_win.hud = self
	root.add_child(trade_win)
	faction_window = FactionWindow.new()
	faction_window.hud = self
	root.add_child(faction_window)
	expedition_window = ExpeditionWindow.new()
	expedition_window.hud = self
	root.add_child(expedition_window)
	world_map_window = WorldMapWindow.new()
	world_map_window.hud = self
	root.add_child(world_map_window)
	choice_dialog = ChoiceDialog.new()
	choice_dialog.hud = self
	root.add_child(choice_dialog)
	stats_window = StatsWindow.new()
	stats_window.hud = self
	root.add_child(stats_window)
	minimap = Minimap.new()
	minimap.hud = self
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -200
	minimap.offset_right = -12
	minimap.offset_top = -282
	minimap.offset_bottom = -94
	root.add_child(minimap)
	help_overlay = HelpOverlay.new()
	help_overlay.hud = self
	root.add_child(help_overlay)
	Session.alert.connect(_on_alert)
	Session.chat_msg.connect(_on_chat)
	# P1-20：匿名 lambda 必须在 _exit_tree 里断开，否则 HUD 重建后旧实例仍被 AppSettings 持有
	_settings_cb = func(_k: String) -> void: _apply_fps()
	AppSettings.changed.connect(_settings_cb)

func _exit_tree() -> void:
	if _settings_cb.is_valid() and AppSettings.changed.is_connected(_settings_cb):
		AppSettings.changed.disconnect(_settings_cb)
	if Session.alert.is_connected(_on_alert):
		Session.alert.disconnect(_on_alert)
	if Session.chat_msg.is_connected(_on_chat):
		Session.chat_msg.disconnect(_on_chat)

## 网络健康配色：绿（良好）/ 黄（一般）/ 红（拥塞）
func _net_health_color() -> Color:
	if _net_rtt < 0:
		return TU.COL_TEXT_DIM
	if _net_rtt > 220 or (_net_loss >= 0 and _net_loss >= 8):
		return TU.COL_DANGER
	if _net_rtt > 90 or (_net_loss >= 0 and _net_loss >= 2):
		return TU.COL_ACCENT
	return TU.COL_OK

func _music_scene_for(w) -> String:
	if bool(w.won):
		return "victory"
	for p in w.pawn_list:
		if int(p.faction) == 1 and not p.dead and not p.leaving:
			return "raid"
	if w.is_night():
		return "night"
	return "peace"

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == AppSettings.key_of("minimap"):
		if minimap != null:
			minimap.visible = not minimap.visible
			if minimap.visible:
				minimap._redraw_map()
			get_viewport().set_input_as_handled()
	# 地图标记（联机时广播给队友，单机仅本地）：键位可自定义
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == AppSettings.key_of("ping"):
		var gvp = _gv()
		if gvp != null:
			Net.send_ping(gvp.mouse_cell())
			Session.alert.emit("已标记地图位置（队友可见）", "info")
			get_viewport().set_input_as_handled()

func _gv():
	if main != null and is_instance_valid(main.game_view):
		return main.game_view
	return null

# ---------------------------------------------------------------- 左上信息卡
func _build_info(root: Control) -> void:
	info_panel = PanelContainer.new()
	info_panel.position = Vector2(12, 12)
	info_panel.visible = false
	var sb := TU._panel_style(TU.COL_BG, TU.COL_BORDER, TU.R_PANEL, 14)
	info_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(info_panel)
	info_box = TU.vbox(4)
	info_panel.add_child(info_box)

func _build_alerts(root: Control) -> void:
	alert_box = VBoxContainer.new()
	alert_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# 锚点控件的 position 会叠加锚点偏移，必须用 offset 才能贴住右上角
	alert_box.offset_left = -400.0
	alert_box.offset_right = -12.0
	alert_box.offset_top = 12.0
	alert_box.offset_bottom = 12.0
	alert_box.custom_minimum_size = Vector2(388, 0)
	alert_box.alignment = BoxContainer.ALIGNMENT_END
	alert_box.add_theme_constant_override("separation", 6)
	root.add_child(alert_box)

# ---------------------------------------------------------------- 顶部目标卡
func _build_goal(root: Control) -> void:
	goal_panel = PanelContainer.new()
	goal_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	goal_panel.offset_top = 78.0
	goal_panel.offset_bottom = 78.0
	goal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := TU._panel_style(TU.COL_BG, TU.COL_ACCENT_DARK, TU.R_PANEL, 10)
	goal_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(goal_panel)
	var v := TU.vbox(3)
	goal_panel.add_child(v)
	var trow := TU.hbox(8)
	v.add_child(trow)
	var icon := TU.label("◉", 16, TU.COL_ACCENT)
	trow.add_child(icon)
	goal_title = TU.title("", 15)
	goal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(goal_title)
	goal_prog = TU.label("", 12, TU.COL_TEXT_DIM)
	goal_prog.custom_minimum_size = Vector2(64, 0)
	goal_prog.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	trow.add_child(goal_prog)
	goal_bar = TU.bar(TU.COL_ACCENT, 380.0, 6.0)
	v.add_child(goal_bar)
	goal_hint = TU.label("", 11, TU.COL_TEXT_DIM)
	goal_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	goal_hint.custom_minimum_size = Vector2(380, 0)
	v.add_child(goal_hint)

func _refresh_goal() -> void:
	var w = Session.world
	if w == null or goal_panel == null:
		return
	var ms: Dictionary = w.current_milestone()
	if ms.is_empty():
		# 全部目标完成：通关前保留一张收尾卡片，通关结算覆盖一切
		goal_panel.visible = not w.won and w.win_at > 0
		if goal_panel.visible:
			goal_title.text = "✓ 全部目标达成——等待帝国远征军抵达……"
			goal_prog.text = ""
			goal_bar.visible = false
			goal_hint.text = ""
		return
	goal_panel.visible = true
	goal_bar.visible = true
	goal_title.text = "目标「%s」：%s" % [str(ms.name), str(ms.goal)]
	var prg: Array = w.milestone_progress()
	if prg.size() == 2:
		goal_prog.text = "%s / %s" % [str(prg[0]), str(prg[1])]
		goal_bar.set_target(clampf(float(prg[0]) / maxf(1.0, float(prg[1])), 0.0, 1.0))
	else:
		goal_prog.text = ""
	goal_hint.text = str(ms.hint)
	_center_top(goal_panel)

# ---------------------------------------------------------------- 顶中资源条
func _build_res_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	res_panel = bar
	bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bar.offset_top = 10.0
	bar.offset_bottom = 10.0
	var sb := TU._panel_style(Color(0.075, 0.09, 0.068, 0.82), TU.COL_BORDER, 999, 6)
	bar.add_theme_stylebox_override("panel", sb)
	root.add_child(bar)
	res_box = TU.hbox(14)
	bar.add_child(res_box)
	_center_top(bar)

## 顶中浮层按实际内容宽度居中（P0-04）
## 注意：对锚点为 CENTER_TOP 的控件写 position 会叠加父级宽度的一半，整块面板被推到屏幕左侧外。
## 必须直接改 offset_left/right，锚点才会把它真正居中。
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
	if w == null or res_box == null:
		return
	var ids: Array = ["wood", "stone", "meal", "berries", "corn", "raw_meat", "herbs", "hide", "gold"]
	# 资源数变化才重建（子项为 chip）
	var sig := ""
	for item_id in ids:
		sig += "%s:%d;" % [item_id, w.count_item(item_id)]
	if res_box.get_meta("sig", "") != sig:
		res_box.set_meta("sig", sig)
		for c in res_box.get_children():
			res_box.remove_child(c)
			c.queue_free()
		var first := true
		for item_id in ids:
			if not first:
				var d := TU.label("·", 13, Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.5))
				res_box.add_child(d)
			first = false
			var n: int = w.count_item(item_id)
			var col := TU.COL_TEXT if n > 0 else Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.65)
			var l := TU.label("%s %d" % [Defs.ITEMS[item_id].name, n], 13, col)
			res_box.add_child(l)
		_center_top(res_panel)

# ---------------------------------------------------------------- 左下事件日志
func _build_log(root: Control) -> void:
	log_panel = PanelContainer.new()
	log_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	log_panel.offset_left = 12.0
	log_panel.offset_right = 12.0
	log_panel.offset_top = -280.0
	log_panel.offset_bottom = -280.0
	log_panel.custom_minimum_size = Vector2(360, 0)
	var sb := TU._panel_style(TU.COL_BG, TU.COL_BORDER, TU.R_PANEL, 10)
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	log_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(log_panel)
	var v := TU.vbox(4)
	log_panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := TU.title("殖民地纪事", 13)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	log_collapse_btn = TU.icon_btn("展开 ▲" if not log_expanded else "收起 ▼", func() -> void:
		log_expanded = not log_expanded
		(log_collapse_btn as Button).text = "收起 ▼" if log_expanded else "展开 ▲", Vector2(64, 22))
	head.add_child(log_collapse_btn)
	log_box = TU.vbox(3)
	v.add_child(log_box)

func _refresh_log() -> void:
	var w = Session.world
	if w == null or log_box == null:
		return
	var evs: Array = w.events_recent(30)
	var last_seq: int = int(evs[evs.size() - 1].seq) if not evs.is_empty() else -1
	# 展开/收起状态也纳入缓存键：否则点「展开」后因序列号未变而不会立即重绘
	var sig := "%d|%s" % [last_seq, str(log_expanded)]
	if sig == str(log_box.get_meta("sig", "")) and log_box.get_child_count() > 0:
		return
	log_box.set_meta("sig", sig)
	_log_last_seq = last_seq
	for c in log_box.get_children():
		log_box.remove_child(c)
		c.queue_free()
	var show_n := 9 if log_expanded else 3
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
		log_box.add_child(l)
		# 收起时只高亮最新一条；展开时最新一条（列表末尾）染金
		if log_expanded and shown == recent.size() - 1:
			l.add_theme_color_override("font_color", TU.COL_ACCENT)
		shown += 1

# ---------------------------------------------------------------- 底栏
func _build_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	bottom_bar = bar
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -64
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.062, 0.075, 0.058, 0.94)
	sb.border_color = TU.COL_BORDER
	sb.border_width_top = 1
	sb.shadow_size = 12
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	bar.add_theme_stylebox_override("panel", sb)
	root.add_child(bar)
	var h := TU.hbox(10)
	bar.add_child(h)
	# P1-20：殖民者列表放进横向滚动容器并允许压缩。
	# 旧实现把头像按钮直接塞进底栏 HBox，4–6 人或联机时整条底栏超过屏宽，把变速按钮推出屏幕。
	var col_scroll := ScrollContainer.new()
	col_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_scroll.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col_scroll.custom_minimum_size = Vector2(0, 46)
	h.add_child(col_scroll)
	colonist_box = HBoxContainer.new()
	colonist_box.add_theme_constant_override("separation", 5)
	colonist_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col_scroll.add_child(colonist_box)
	var menus := TU.hbox(6)
	menus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(menus)
	menus.add_child(TU.btn("人物", func() -> void: colonist_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("物资", func() -> void: items_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("研究", func() -> void: research_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("外交", func() -> void: faction_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("远征", func() -> void: world_map_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("统计", func() -> void: stats_window.toggle(), Vector2(60, 34)))
	_build_anchor = TU.btn("建造 ▾", func() -> void: _toggle_popup(build_popup, _build_anchor), Vector2(72, 34))
	menus.add_child(_build_anchor)
	_zone_anchor = TU.btn("区域 ▾", func() -> void: _toggle_popup(zone_popup, _zone_anchor), Vector2(72, 34))
	menus.add_child(_zone_anchor)
	_design_anchor = TU.btn("指令 ▾", func() -> void: _toggle_popup(design_popup, _design_anchor), Vector2(72, 34))
	menus.add_child(_design_anchor)
	menus.add_child(TU.icon_btn("？", func() -> void: help_overlay.toggle(), Vector2(36, 34), "帮助 (H)"))
	# 避难开关：袭击/野火时把非战斗平民限制在安全区
	_shelter_btn = TU.btn("🛡 避难", func() -> void:
		var w0 = Session.world
		if w0 != null:
			Session.request_command({"op": "shelter", "on": not w0.shelter}), Vector2(78, 34))
	_shelter_btn.toggle_mode = true
	menus.add_child(_shelter_btn)
	var right := TU.hbox(8)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(right)
	players_label = TU.label("", 13, TU.COL_TEXT_DIM)
	right.add_child(players_label)
	if Net.active:
		right.add_child(TU.btn("聊天", func() -> void: _toggle_chat(), Vector2(52, 34)))
	clock_label = TU.title("第1天 08:00", 15)
	right.add_child(clock_label)
	weather_label = TU.label("", 14)
	right.add_child(weather_label)
	season_label = TU.label("", 14)
	right.add_child(season_label)
	# 变速：分段按钮组
	var group := ButtonGroup.new()
	for s in [["⏸", 0], ["▶", 1], ["▶▶", 2], ["▶▶▶", 3]]:
		var sp: int = s[1]
		var b := TU.btn(str(s[0]), func() -> void:
			Session.request_command({"op": "speed", "v": sp}), Vector2(44, 34))
		b.toggle_mode = true
		b.button_group = group
		b.set_meta("speed", sp)
		right.add_child(b)
		speed_btns.append(b)

# ---------------------------------------------------------------- 模式横幅
func _build_mode_banner(root: Control) -> void:
	# 全宽 HBox 居中容器：内容宽度变化时始终水平居中，不被屏幕裁切
	var wrap := HBoxContainer.new()
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	wrap.offset_top = 174.0
	wrap.offset_bottom = 214.0
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wrap)
	mode_banner = PanelContainer.new()
	mode_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := TU._panel_style(Color(0.10, 0.12, 0.088, 0.9), TU.COL_ACCENT_DARK, TU.R_CHIP, 8)
	mode_banner.add_theme_stylebox_override("panel", sb)
	wrap.add_child(mode_banner)
	mode_label = TU.label("", 13, TU.COL_ACCENT)
	mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mode_banner.add_child(mode_label)
	mode_banner.visible = false

const MODE_NAMES := {
	1: "🧱 建造：左键放置 · 右键/ESC 退出",
	2: "📦 储物区：左键拖画 · 右键/ESC 退出",
	3: "🌾 农田：左键拖画 · 右键/ESC 退出",
	4: "🪓 伐木：左键拖画 · 右键/ESC 退出",
	5: "⛏ 采石：左键拖画 · 右键/ESC 退出",
	6: "🏹 狩猎：左键点击动物 · 右键/ESC 退出",
	7: "🛠 拆除：左键点击建筑 · 右键/ESC 退出",
	8: "✖ 取消标记：左键拖画 · 右键/ESC 退出",
	9: "🌿 采集：左键拖画 · 右键/ESC 退出",
	10: "🐄 围栏区：左键拖画 · 右键/ESC 退出",
	11: "🎣 捕鱼：左键拖画水面 · 右键/ESC 退出",
	12: "🛡 安全区：左键拖画 · 右键/ESC 退出（避难时平民撤入）",
}

# ---------------------------------------------------------------- 浮出弹层
func _make_popover() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT_DARK, TU.R_PANEL, 16)
	sb.border_color = Color(TU.COL_ACCENT.r, TU.COL_ACCENT.g, TU.COL_ACCENT.b, 0.7)
	p.add_theme_stylebox_override("panel", sb)
	p.visible = false
	return p

func _build_popups(root: Control) -> void:
	# 建造菜单：按钮网格包进 ScrollContainer 限高滚动，「取消蓝图」固定底部
	build_popup = _make_popover()
	root.add_child(build_popup)
	var vb := TU.vbox(8)
	build_popup.add_child(vb)
	build_scroll = ScrollContainer.new()
	build_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(build_scroll)
	build_grid = GridContainer.new()
	build_grid.name = "BuildGrid"
	build_grid.columns = 3
	build_grid.add_theme_constant_override("h_separation", 8)
	build_grid.add_theme_constant_override("v_separation", 8)
	build_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	build_scroll.add_child(build_grid)
	var brow := HBoxContainer.new()
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(brow)
	brow.add_child(TU.btn("✖ 取消全部蓝图", func() -> void:
		_cancel_blueprints(), Vector2(150, 34)))
	# 区域
	zone_popup = _make_popover()
	root.add_child(zone_popup)
	var zg := TU.vbox(5)
	zg.name = "ZoneGrid"
	zone_popup.add_child(zg)
	# 指令
	design_popup = _make_popover()
	root.add_child(design_popup)
	var dg := TU.vbox(5)
	dg.name = "DesignGrid"
	design_popup.add_child(dg)

## 打开建造菜单时重建按钮（刷新科技门控与材料红字状态）
func _rebuild_build_grid() -> void:
	for c in build_grid.get_children():
		build_grid.remove_child(c)
		c.queue_free()
	for def in Defs.BUILD_MENU:
		build_grid.add_child(_build_btn(str(def)))
	# 网格限高：内容不满 560px 时贴合内容，超出则滚动
	var need: Vector2 = build_grid.get_combined_minimum_size()
	build_scroll.custom_minimum_size = Vector2(need.x, minf(560.0, need.y))

## 打开区域菜单时重建（刷新未研究作物的置灰状态）
func _rebuild_zone_grid() -> void:
	var zg: VBoxContainer = zone_popup.get_node("ZoneGrid")
	for c in zg.get_children():
		zg.remove_child(c)
		c.queue_free()
	zg.add_child(TU.btn("📦 储物区（拖画）", func() -> void: _enter_mode(2), Vector2(180, 36)))
	zg.add_child(TU.btn("🐄 围栏区（拖画）", func() -> void: _enter_mode(10), Vector2(180, 0)))
	zg.add_child(TU.btn("🛡 安全区（拖画）", func() -> void: _enter_mode(12), Vector2(180, 0)))
	var fcrop := TU.hbox(5)
	zg.add_child(fcrop)
	for crop_btn in [["农田·玉米", "corn"], ["农田·木薯", "cassava"], ["农田·烟草", "tobacco"], ["农田·棉花", "cotton"]]:
		var cid: String = crop_btn[1]
		var fb := TU.btn(str(crop_btn[0]), func() -> void: _enter_farm(cid), Vector2(88, 0))
		# 未研究的经济作物置灰
		var w0 = Session.world
		if w0 != null and not w0.tech_done(str(Defs.CROPS[cid].get("tech", ""))):
			fb.disabled = true
			fb.text = "🔒"
			fb.tooltip_text = str(crop_btn[0]) + "（需研究）"
		fcrop.add_child(fb)
	zg.add_child(TU.btn("✖ 清除储物区（拖画）", func() -> void: _enter_mode(8), Vector2(180, 0)))
	zg.add_child(TU.btn("✖ 清除农田区（拖画）", func() -> void: _enter_mode(8), Vector2(180, 0)))

## 打开指令菜单时重建（刷新捕鱼的科技置灰状态）
func _rebuild_design_grid() -> void:
	var dg: VBoxContainer = design_popup.get_node("DesignGrid")
	for c in dg.get_children():
		dg.remove_child(c)
		c.queue_free()
	dg.add_child(TU.btn("🪓 伐木（拖画）", func() -> void: _enter_mode(4), Vector2(190, 0)))
	dg.add_child(TU.btn("⛏ 采石（拖画）", func() -> void: _enter_mode(5), Vector2(190, 0)))
	dg.add_child(TU.btn("🌿 采集果蔬（拖画）", func() -> void: _enter_mode(9), Vector2(190, 0)))
	dg.add_child(TU.btn("🏹 标记狩猎（点击动物）", func() -> void: _enter_mode(6), Vector2(190, 0)))
	dg.add_child(TU.btn("🛠 拆除建筑（点击）", func() -> void: _enter_mode(7), Vector2(190, 0)))
	var w0 = Session.world
	var fb := TU.btn("🎣 捕鱼（拖画水面）", func() -> void: _enter_mode(11), Vector2(190, 0))
	if w0 != null and not w0.tech_done("s_fish"):
		fb.disabled = true
		fb.text = "🔒 捕鱼（需研究）"
	dg.add_child(fb)
	dg.add_child(TU.btn("✖ 取消标记（拖画）", func() -> void: _enter_mode(8), Vector2(190, 0)))

func _toggle_popup(p: PanelContainer, anchor: Control) -> void:
	for x in [build_popup, zone_popup, design_popup]:
		if x != p:
			x.visible = false
	if p.visible:
		p.visible = false
		return
	if p == build_popup:
		_rebuild_build_grid()
	elif p == zone_popup:
		_rebuild_zone_grid()
	elif p == design_popup:
		_rebuild_design_grid()
	# 摆到锚点按钮上方（浮出动画）
	if anchor == null:
		var vp0 := get_viewport().get_visible_rect().size
		p.position = Vector2(vp0.x * 0.5 - 160.0, 220.0)
	else:
		var ar := anchor.get_global_rect()
		var size := p.get_combined_minimum_size() + Vector2(24, 24)
		var vp: Vector2 = get_viewport().get_visible_rect().size
		var pos := Vector2(ar.position.x + ar.size.x * 0.5 - size.x * 0.5, ar.position.y - size.y - 10)
		pos.x = clampf(pos.x, 4, maxf(4.0, vp.x - size.x - 4))
		pos.y = clampf(pos.y, 4, maxf(4.0, vp.y - size.y - 4))
		p.position = pos
	TU.appear(p, 0.15, Vector2(0, 10))

func _build_btn(def: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(104, 92)
	b.focus_mode = Control.FOCUS_NONE
	var w = Session.world
	# 科技门控：未研究的建筑置灰
	var locked: bool = w != null and not w.tech_done(str(Defs.BUILDINGS[def].get("tech", "")))
	b.disabled = locked
	var v := TU.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(v)
	var at := AtlasTexture.new()
	at.atlas = load("res://assets/sprites/atlas.png")
	at.region = _sprite_region(Defs.SPRITE_OF_BUILDING[def])
	var tex := TextureRect.new()
	tex.texture = at
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.custom_minimum_size = Vector2(42, 42)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tex.modulate = Color(1, 1, 1, 0.35) if locked else Color(1, 1, 1, 1)
	v.add_child(tex)
	var l := TU.label(("🔒" if locked else "") + Defs.BUILDINGS[def].name, 13,
			TU.COL_TEXT_DIM if locked else TU.COL_TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	var cost := []
	for k in Defs.BUILDINGS[def].cost:
		cost.append("%s%d" % [Defs.ITEMS[k].name, Defs.BUILDINGS[def].cost[k]])
	var cl := TU.label("、".join(cost), 11, TU.COL_TEXT_DIM)
	# 材料不足时红色提示
	if w != null and not locked:
		for k in Defs.BUILDINGS[def].cost:
			if w.count_item(k) < int(Defs.BUILDINGS[def].cost[k]):
				cl.add_theme_color_override("font_color", TU.COL_DANGER)
				break
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cl)
	b.pressed.connect(func() -> void:
		_gv().enter_mode(1, def)
		build_popup.visible = false)
	var sfx = TU._sfx()
	if sfx != null:
		b.pressed.connect(func() -> void: sfx.play("click"))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b

func _sprite_region(nm: String) -> Rect2:
	var gv = _gv()
	if gv != null and gv.atlas_map.has(nm):
		return gv.atlas_map[nm]
	return Rect2(0, 0, 32, 32)

func _enter_mode(m: int) -> void:
	var gv = _gv()
	if gv != null:
		gv.enter_mode(m)
	close_menus()

func _enter_farm(crop: String) -> void:
	var gv = _gv()
	if gv != null:
		gv.enter_mode(3, crop)
	close_menus()

func _cancel_blueprints() -> void:
	var w = Session.world
	if w == null:
		return
	var ids: Array = []
	for e in w.all_of_etype("bld"):
		if e.state == "bp":
			ids.append(e.id)
	if not ids.is_empty():
		Session.request_command({"op": "cancel_bp", "ids": ids})
	build_popup.visible = false

func _toggle_chat() -> void:
	chat_panel.visible = not chat_panel.visible
	if chat_panel.visible:
		chat_edit.grab_focus()

## 关闭所有 HUD 浮层/子窗口；返回是否真的关掉了东西（ESC 按层级退出的依据，P1-18）
func close_menus() -> bool:
	var closed := false
	if context != null and context.is_open():
		context.close()
		closed = true
	for p in [build_popup, zone_popup, design_popup]:
		if p != null and p.visible:
			p.visible = false
			closed = true
	for win in [colonist_window, research_window, items_window, trade_win, faction_window,
			expedition_window, stats_window, pawn_menu]:
		if win == null or not is_instance_valid(win) or not win.visible:
			continue
		if win.has_method("close_win"):
			win.close_win()
		else:
			win.visible = false
		closed = true
	if help_overlay != null and help_overlay.visible:
		help_overlay.visible = false
		closed = true
	return closed

func open_context(target, screen_pos: Vector2, cell := Vector2i(-1, -1)) -> void:
	context.open(target, screen_pos, cell)

func open_trade(merchant_id: int) -> void:
	trade_win.open(merchant_id)

# ---------------------------------------------------------------- 人物管理窗口
func toggle_priority() -> void:
	## C 键 / 旧入口：打开统一的人物管理窗口
	colonist_window.toggle()

func open_priority_for(pid: int) -> void:
	## 打开人物管理窗口并定位到指定殖民者
	colonist_window.open_for(int(pid))

# ---------------------------------------------------------------- 聊天
func _build_chat(root: Control) -> void:
	chat_panel = PanelContainer.new()
	chat_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# 放在小地图上方（小地图占 -282..-94），避让重叠（P1-20）
	chat_panel.offset_left = -430.0
	chat_panel.offset_right = -12.0
	chat_panel.offset_top = -566.0
	chat_panel.offset_bottom = -306.0
	chat_panel.custom_minimum_size = Vector2(410, 240)
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_BORDER, TU.R_PANEL, 12)
	chat_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(chat_panel)
	# 布局：标题 + 滚动日志 + 输入框
	var v := TU.vbox(6)
	chat_panel.add_child(v)
	var hh := TU.hbox(8)
	v.add_child(hh)
	var tt := TU.title("联机频道", 13)
	tt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(tt)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	chat_log = TU.vbox(2)
	chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(chat_log)
	chat_edit = LineEdit.new()
	chat_edit.placeholder_text = "回车发送消息……"
	chat_edit.text_submitted.connect(func(txt: String) -> void:
		if txt.strip_edges() != "":
			Net.send_chat(txt.strip_edges())
		chat_edit.clear())
	v.add_child(chat_edit)
	# 单人模式默认隐藏联机频道（原先常驻右下角，遮挡画面并与 FPS 角标重叠）
	chat_panel.visible = false

# ---------------------------------------------------------------- 帧率角标
func _build_fps(root: Control) -> void:
	fps_label = TU.label("", 12, TU.COL_TEXT_DIM)
	fps_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# 贴在底栏上方、联机频道面板下方，避开聊天窗与日志窗
	fps_label.offset_left = -130.0
	fps_label.offset_right = -12.0
	fps_label.offset_top = -78.0
	fps_label.offset_bottom = -56.0
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(fps_label)
	_apply_fps()

func _apply_fps() -> void:
	if fps_label == null:
		return
	fps_label.visible = AppSettings.ui_show_fps

# ---------------------------------------------------------------- 每帧
func _process(delta: float) -> void:
	var w = Session.world
	if w == null:
		return
	# Phase 5：分支叙事事件（遗迹抉择等）逐条弹出，无待决事件时自动收起
	if choice_dialog != null:
		var nc = w.next_choice()
		if nc != null:
			choice_dialog.present(nc)
		elif choice_dialog.visible:
			choice_dialog.dismiss()
	_info_timer -= delta
	clock_label.text = "第%d天 %s" % [w.day(), w.clock_text()]
	weather_label.text = "🌧 雨" if w.weather == "rain" else ""
	var sdef: Dictionary = Defs.SEASONS.get(w.season, Defs.SEASONS["dry"])
	season_label.text = "%s %s" % [str(sdef.icon), str(sdef.name)]
	season_label.add_theme_color_override("font_color", sdef.color)
	if fps_label != null and fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if Net.active:
		var names: Array = Net.player_names()
		# P0-01：延迟查询原先每帧执行（联机首帧还会因 SceneMultiplayer 没有 get_peer() 直接崩），
		# 现降频到 0.6s 一次并做健康度分色（Sprint C 网络健康可观测性）。
		_net_poll -= delta
		if _net_poll <= 0.0:
			_net_poll = 0.6
			_net_rtt = Net.latency_ms()
			_net_loss = Net.packet_loss_pct()
		players_label.text = "👥 " + "、".join(names)
		if _net_rtt >= 0:
			players_label.text += " ｜ ● %dms" % _net_rtt
			if _net_loss >= 0:
				players_label.text += " / %d%%" % _net_loss
		players_label.add_theme_color_override("font_color", _net_health_color())
	# 变速分段控件同步
	for b in speed_btns:
		var on: bool = int(b.get_meta("speed")) == w.speed
		if b.button_pressed != on:
			b.set_pressed_no_signal(on)
	# 避难按钮状态
	if _shelter_btn != null:
		if _shelter_btn.button_pressed != w.shelter:
			_shelter_btn.set_pressed_no_signal(w.shelter)
		_shelter_btn.text = "🛡 避难中" if w.shelter else "🛡 避难"
	if _info_timer <= 0.0:
		_info_timer = 0.2
		# 联机协作：每 0.4s 广播镜头位置（用于队友小地图光标）
		if Net.active:
			var gvc = _gv()
			if gvc != null and gvc.camera != null:
				var cc := Vector2i(int(gvc.camera.position.x / 32.0), int(gvc.camera.position.y / 32.0))
				Net.send_cursor(cc)
		_refresh_info()
		_refresh_colonists()
		_refresh_res_bar()
		_refresh_log()
		_refresh_goal()
		Sfx.set_ambience_for(w)
		Sfx.set_music_scene(_music_scene_for(w))
		# 窗口刷新带全图扫描：统一节流到 5Hz（原先每帧执行，浪费 CPU）
		if colonist_window != null and colonist_window.visible:
			colonist_window.refresh()
		if items_window != null and items_window.visible:
			items_window.refresh()
		if research_window != null and research_window.visible:
			research_window.refresh()
		if stats_window != null and stats_window.visible:
			stats_window.refresh()
	if pawn_menu != null:
		pawn_menu.refresh()
	if tooltip != null:
		tooltip.refresh()
	# 模式横幅
	var gv = _gv()
	var m: int = gv.mode if gv != null else 0
	if m != _mode_prev:
		_mode_prev = m
		if MODE_NAMES.has(m):
			mode_label.text = str(MODE_NAMES[m])
			TU.appear(mode_banner, 0.14)  # 容器内子控件只淡入，位置由居中容器管理
		elif mode_banner.visible:
			TU.vanish(mode_banner, 0.12)
	var now := Time.get_ticks_msec()
	var i := _alerts.size() - 1
	while i >= 0:
		if now - int(_alerts[i].born) > 8000:
			_alerts[i].panel.queue_free()
			_alerts.pop_at(i)
		i -= 1

# ---------------------------------------------------------------- 信息卡
func _refresh_info() -> void:
	var gv = _gv()
	if gv == null:
		return
	var w = Session.world
	if w == null:
		return
	var cols: Array = gv.selected_colonists(w)
	if cols.size() > 1:
		info_panel.visible = true
		_info_multi(cols)
		_info_anim_check()
		return
	var e = gv.selected_entity()
	if e == null:
		info_panel.visible = false
		_info_was_visible = false
		return
	info_panel.visible = true
	for c in info_box.get_children():
		info_box.remove_child(c)
		c.queue_free()
	match e.etype:
		"pawn":
			_info_pawn(e)
		"animal":
			_info_animal(e)
		"bld":
			_info_bld(e)
		"item":
			_info_item(e)
	_info_anim_check()

## 信息卡出现时做一次滑入动画
func _info_anim_check() -> void:
	if info_panel.visible and not _info_was_visible:
		TU.appear(info_panel, 0.16, Vector2(-14, 0))
	_info_was_visible = info_panel.visible

func _info_multi(cols: Array) -> void:
	for c in info_box.get_children():
		info_box.remove_child(c)
		c.queue_free()
	info_box.add_child(TU.title("已选中 %d 人" % cols.size(), 18))
	for i in mini(4, cols.size()):
		var p = cols[i]
		var st := str(p.job_label) if str(p.job_label) != "" else "空闲"
		if p.downed:
			st = "倒地！"
		elif p.breaking:
			st = "精神崩溃！"
		info_box.add_child(TU.label("· %s（%s）" % [str(p.pname), st], 13))
	if cols.size() > 4:
		info_box.add_child(TU.label("……等共 %d 人" % cols.size(), 12, TU.COL_TEXT_DIM))
	var row := TU.hbox(6)
	info_box.add_child(row)
	var any_und := false
	var any_dft := false
	for p in cols:
		if p.drafted:
			any_dft = true
		else:
			any_und = true
	if any_und:
		row.add_child(TU.btn("全体征召", func() -> void: _multi_draft(cols, true), Vector2(96, 28)))
	if any_dft:
		row.add_child(TU.btn("全体解除", func() -> void: _multi_draft(cols, false), Vector2(96, 28)))
	row.add_child(TU.btn("停止行动", func() -> void:
		var ids: Array = []
		for p in cols:
			ids.append(int(p.id))
		Session.request_command({"op": "stop", "ids": ids}), Vector2(96, 28)))

func _multi_draft(cols: Array, on: bool) -> void:
	var ids: Array = []
	for p in cols:
		ids.append(int(p.id))
	Session.request_command({"op": "draft", "ids": ids, "on": on})

func _bar(pct: float, col: Color) -> Control:
	var b := TU.bar(col, 180.0, 9.0, pct)
	return b

func _info_row(lb: String, col: Color) -> Array:
	## [Label, SmoothBar]——供 _info_pawn 的需求区使用
	var l := TU.label(lb, 12, TU.COL_TEXT_DIM)
	return [l, _bar(0.0, col)]

func _info_pawn(p) -> void:
	var is_col: bool = int(p.faction) == 0
	var title: String = ("★ 总督 " if p.governor else "") + str(p.pname)
	info_box.add_child(TU.title(title, 19))
	# Phase 5：牢房里的俘虏状态与狱政操作
	if not is_col and Session.world != null and Session.world.captives.has(int(p.id)):
		info_box.add_child(TU.label("囚犯：关在牢房里，每日接受劝降（也可直接放走）", 12, TU.COL_WARN))
		var prow := TU.hbox(6)
		var cpid := int(p.id)
		prow.add_child(TU.btn("劝降", func() -> void:
			Session.request_command({"op": "recruit", "id": cpid}), Vector2(84, 26)))
		prow.add_child(TU.btn("放走", func() -> void:
			Session.request_command({"op": "release", "id": cpid}), Vector2(84, 26)))
		info_box.add_child(prow)
	info_box.add_child(TU.label("%s · %d岁 · %s · 生命 %d/%d" % [
		"男" if p.gender == "m" else "女", p.age,
		"总督" if p.governor else str(p.title), int(ceil(p.hp)), int(p.max_hp)], 13))
	var needs := [
		["饥饿", p.hunger / 100.0, Color(0.85, 0.65, 0.25)],
		["精力", p.sleep / 100.0, Color(0.35, 0.6, 0.85)],
		["社交", p.social / 100.0, TU.COL_PURPLE],
		["娱乐", p.fun / 100.0, Color(0.35, 0.75, 0.65)],
	]
	for nd in needs:
		var hr := HBoxContainer.new()
		hr.add_theme_constant_override("separation", 8)
		info_box.add_child(hr)
		var hl: Label = TU.label(str(nd[0]), 12, TU.COL_TEXT_DIM)
		hl.custom_minimum_size = Vector2(34, 0)
		hr.add_child(hl)
		hr.add_child(TU.bar(Color(nd[2]), 176.0, 9.0, float(nd[1])))
	var mood_col := TU.COL_OK if p.mood >= 55 else (TU.COL_WARN if p.mood >= 30 else TU.COL_DANGER)
	var mh := HBoxContainer.new()
	mh.add_theme_constant_override("separation", 8)
	info_box.add_child(mh)
	var ml := TU.label("心情", 12, TU.COL_TEXT_DIM)
	ml.custom_minimum_size = Vector2(34, 0)
	mh.add_child(ml)
	mh.add_child(TU.bar(mood_col, 176.0, 9.0, p.mood / 100.0))
	mh.add_child(TU.label("%d%s" % [int(p.mood), " 崩溃中!" if p.breaking else ""], 11, mood_col))
	var buffs_txt: Array = []
	for b in p.mood_buffs:
		buffs_txt.append("%s%+d" % [str(b.txt), int(b.val)])
	if not buffs_txt.is_empty():
		info_box.add_child(TU.label(" ".join(buffs_txt.slice(0, 4)), 11, TU.COL_TEXT_DIM))
	# 健康：部位 / 伤口 / 疾病（Phase 2）
	var h_parts: String = Health.parts_summary(p)
	var h_col: Color = TU.COL_OK if h_parts == "完好" else TU.COL_WARN
	info_box.add_child(TU.label("健康：" + h_parts, 12, h_col))
	if Health.injured(p):
		info_box.add_child(TU.label("伤口：" + Health.injuries_text(p), 12,
			TU.COL_DANGER if Health.bleeding(p) > 0.0 else TU.COL_WARN))
	if Health.bleeding(p) > 0.0:
		info_box.add_child(TU.label("⚠ 流血中——需要队友包扎（草药/药剂更好）", 12, TU.COL_DANGER))
	if not p.diseases.is_empty():
		info_box.add_child(TU.label("疾病：" + Health.diseases_text(p), 12, TU.COL_DANGER))
	info_box.add_child(TU.label("装备：" + Health.outfit_text(p), 12, TU.COL_TEXT_DIM))
	var missing_limbs: Array = Health.missing_limbs(p) if is_col else []
	if not missing_limbs.is_empty():
		info_box.add_child(TU.label("残肢：可在外科手术台安装义肢", 12, TU.COL_DANGER))
		var srow := TU.hbox(6)
		for ml_part in missing_limbs:
			var pname: String = str(Health.PART_NAMES.get(str(ml_part), str(ml_part)))
			var pid_s := int(p.id)
			var part_s := str(ml_part)
			var queued_part: String = ""
			if Session.world != null:
				queued_part = str(Session.world.surgery_order_part(int(p.id)))
			if queued_part == part_s:
				# Phase 5：手术已改为「医师到手术台施工」，这里显示排队状态
				srow.add_child(TU.label("已排定手术，等待医师…", 12, TU.COL_WARN))
			else:
				srow.add_child(TU.btn("安装" + pname + "义肢", func() -> void:
					Session.request_command({"op": "surgery", "pawn": pid_s, "part": part_s}),
					Vector2(124, 26)))
		info_box.add_child(srow)
	# 交情：挚友与不和（仅殖民者）
	var best_f: Array = []
	var rivals: Array = []
	for rpid in p.rels:
		var qp = Session.world.entities.get(int(rpid))
		if qp == null or qp.dead:
			continue
		var tier: String = p.rel_tier(int(rpid))
		if tier == "best":
			best_f.append(str(qp.pname))
		elif tier == "rival":
			rivals.append(str(qp.pname))
	if is_col and (not best_f.is_empty() or not rivals.is_empty()):
		var rel_txt := "交情："
		if not best_f.is_empty():
			rel_txt += "挚友 " + "、".join(best_f)
		if not rivals.is_empty():
			rel_txt += ("；" if not best_f.is_empty() else "") + "不和 " + "、".join(rivals)
		info_box.add_child(TU.label(rel_txt, 12, TU.COL_TEXT_DIM))
	# 需求预警
	var warns: Array = []
	if p.hunger < 25.0:
		warns.append("快饿晕了！")
	elif p.hunger < 52.0:
		warns.append("饥肠辘辘")
	if p.sleep < 20.0:
		warns.append("困得睁不开眼")
	if p.social < 20.0:
		warns.append("形单影只（找人聊聊吧）")
	if p.fun < 20.0:
		warns.append("百无聊赖（建些娱乐设施吧）")
	if w_unburied():
		warns.append("营地里还有未安葬的尸体")
	if not warns.is_empty():
		info_box.add_child(TU.label("⚠ " + "；".join(warns), 12, TU.COL_DANGER))
	var status := str(p.job_label) if str(p.job_label) != "" else "空闲"
	if p.downed:
		status = "倒地！（等待救援）"
	elif p.breaking:
		status = "精神崩溃中"
	elif p.sleeping:
		status = "睡觉中"
	info_box.add_child(TU.label("状态：" + status + ("（征召中）" if p.drafted else ""), 13))
	# 作息档位（睡眠/工作/娱乐/自由）：仅殖民者
	if is_col:
		var hour_now: int = clampi(int(Session.world.day_frac() * 24.0), 0, 23)
		var sch: Array = p.schedule
		var sched_v: int = int(sch[hour_now]) if sch.size() == 24 else 0
		var sched_names: Array = ["自由", "工作", "娱乐", "睡眠"]
		info_box.add_child(TU.label("作息：%s（%02d:00）" % [str(sched_names[clampi(sched_v, 0, 3)]), hour_now],
			12, TU.COL_TEXT_DIM))
	if p.weapon != "":
		var wd: Dictionary = Defs.WEAPONS[p.weapon]
		info_box.add_child(TU.label("武器：%s（伤害%d · %s）" % [
			wd.name, int(wd.dmg), "远程" if bool(wd.ranged) else "近战"], 13))
	else:
		info_box.add_child(TU.label("武器：徒手（快给他找件武器！）", 13, TU.COL_DANGER))
	if not p.carried.is_empty():
		info_box.add_child(TU.label("搬运：%s×%d" % [Defs.ITEMS[p.carried[0]].name, int(p.carried[1])], 13, TU.COL_TEXT_DIM))
	var tr_txt := "特性：无"
	if not p.traits.is_empty():
		var parts: Array = []
		for t in p.traits:
			parts.append("%s（%s）" % [Defs.TRAITS[t].name, Defs.TRAITS[t].desc])
		tr_txt = "特性：" + "；".join(parts)
	if is_col:
		info_box.add_child(TU.label(tr_txt, 12, TU.COL_OK))
		var sk: Array = []
		for s in Defs.SKILLS:
			sk.append("%s%d" % [Defs.SKILL_NAMES[s], p.skill(s)])
		info_box.add_child(TU.label(" ".join(sk), 12, TU.COL_TEXT_DIM))
		var row := TU.hbox(6)
		info_box.add_child(row)
		row.add_child(TU.btn("征召" if not p.drafted else "解除", func() -> void:
			Session.request_command({"op": "draft", "ids": [int(p.id)], "on": not p.drafted}), Vector2(58, 28)))
		row.add_child(TU.btn("停止", func() -> void:
			Session.request_command({"op": "stop", "ids": [int(p.id)]}), Vector2(52, 28)))
		row.add_child(TU.btn("人物管理", func() -> void:
			open_priority_for(int(p.id)), Vector2(84, 28)))
	if int(p.faction) == 1 and bool(p.downed) and not p.dead:
		var prow := TU.hbox(6)
		info_box.add_child(prow)
		var rid_s := int(p.id)
		prow.add_child(TU.btn("尝试招降", func() -> void:
			Session.request_command({"op": "recruit", "id": rid_s}), Vector2(96, 28)))
		prow.add_child(TU.btn("放走俘虏", func() -> void:
			Session.request_command({"op": "release", "id": rid_s}), Vector2(96, 28)))

func w_unburied() -> bool:
	var w = Session.world
	return w != null and w.unburied_corpse_near_home()

func _info_animal(a) -> void:
	info_box.add_child(TU.title(str(Defs.ANIMALS[a.species].name), 19))
	info_box.add_child(TU.label("生命 %d/%d" % [int(ceil(a.hp)), int(a.max_hp)], 13))
	info_box.add_child(TU.bar(Color(0.75, 0.4, 0.3), 180.0, 9.0, a.hp / a.max_hp))
	var temper: String = {"flee": "温顺", "retaliate": "易怒",
			"predator": "猛兽", "docile": "家畜（温顺）"}.get(str(a.temper), "未知")
	if bool(a.domestic):
		# 家畜：展示成年/幼崽、围栏归属与产出周期（原先硬编码字典键会崩溃）
		info_box.add_child(TU.label("性情：%s · %s" % [temper, "成年" if a.is_adult() else "幼崽"], 13))
		var pen_txt := "营地周边"
		if (a.pen as Vector2i).x >= 0:
			pen_txt = "(%d, %d)" % [a.pen.x, a.pen.y]
		info_box.add_child(TU.label("归属围栏：" + pen_txt, 12, TU.COL_TEXT_DIM))
		var out_d: Dictionary = Defs.ANIMAL_OUTPUT.get(str(a.species), {})
		if not out_d.is_empty():
			var out_name: String = str(Defs.ITEMS.get(str(out_d.item), {}).get("name", str(out_d.item)))
			info_box.add_child(TU.label("产出：每 %.1f 天 %s×%d（右键可屠宰）" % [
				float(out_d.days), out_name, int(out_d.n)], 12, TU.COL_OK))
		else:
			info_box.add_child(TU.label("右键可标记屠宰", 12, TU.COL_TEXT_DIM))
	else:
		info_box.add_child(TU.label("性情：" + temper + "（右键可标记狩猎）", 13))

func _info_bld(b) -> void:
	var def: Dictionary = Defs.BUILDINGS[b.def_id]
	if b.state == "bp":
		info_box.add_child(TU.title(str(def.name) + "（蓝图）", 19))
		var need: Array = []
		for k in def.cost:
			var have: int = int(b.delivered.get(k, 0))
			need.append("%s %d/%d" % [Defs.ITEMS[k].name, have, int(def.cost[k])])
		info_box.add_child(TU.label("材料：" + "，".join(need), 13))
		info_box.add_child(TU.label("等待材料与施工（右键可取消）", 12, TU.COL_TEXT_DIM))
	else:
		info_box.add_child(TU.title(str(def.name), 19))
		info_box.add_child(TU.label("耐久 %d/%d" % [int(b.hp), int(def.hp)], 13))
		info_box.add_child(TU.bar(Color(0.6, 0.7, 0.5), 180.0, 9.0, b.hp / float(def.hp)))
		if bool(def.get("bed", false)):
			var owner_txt := "未被认领（谁先睡归谁）"
			if int(b.bed_owner) != 0 and Session.world.entities.has(int(b.bed_owner)):
				owner_txt = "认领人：%s" % str(Session.world.entities[int(b.bed_owner)].pname)
			var sleeper_txt := ""
			if int(b.bed_user) != 0 and Session.world.entities.has(int(b.bed_user)):
				sleeper_txt = "，%s 正在睡" % str(Session.world.entities[int(b.bed_user)].pname)
			info_box.add_child(TU.label("床位：" + owner_txt + sleeper_txt, 12, TU.COL_TEXT_DIM))
			# 卧室环境：围进房间+夜里灯火 → 睡眠质量与心情
			var room: Dictionary = Session.world.room_at(b.cell)
			var lit: bool = Session.world.has_light_near(b.cell, 2)
			if room.enclosed and lit:
				info_box.add_child(TU.label("卧室：围在屋里，夜里灯火通明（睡得安稳）", 12, TU.COL_OK))
			elif room.enclosed:
				info_box.add_child(TU.label("卧室：围在屋里，但夜里摸黑——附近放盏火把吧", 12, TU.COL_TEXT_DIM))
			else:
				info_box.add_child(TU.label("露天床位：用墙围进房间、点盏灯，睡得更好", 12, TU.COL_TEXT_DIM))
		if bool(def.get("train", false)):
			info_box.add_child(TU.label("征召的殖民者白天会在这里操练武艺", 12, TU.COL_TEXT_DIM))
		if bool(def.get("tower", false)):
			info_box.add_child(TU.label("征召的殖民者站上塔顶，远程射程大幅延伸", 12, TU.COL_OK))
		if bool(def.get("beacon", false)):
			info_box.add_child(TU.label("狼烟冲天——帝国远征军正在赶来（通关！）" if Session.world.win_at > 0 else "点燃后帝国将循着狼烟找到这里（通关目标）", 12, TU.COL_OK))
		if bool(def.get("dine", false)):
			var seats: int = int(def.get("seats", 1))
			info_box.add_child(TU.label("餐位 %d/%d（饿了的人会来这里坐下吃饭）" % [mini(b.users.size(), seats), seats], 12, TU.COL_TEXT_DIM))
		if bool(def.get("grave", false)):
			info_box.add_child(TU.label("已安葬" if b.used else "等待安葬（附近有人类尸体时殖民者会自动安葬）", 12, TU.COL_TEXT_DIM))
		if b.inv.size() > 0:
			var parts: Array = []
			for k in b.inv:
				if int(b.inv[k]) > 0:
					parts.append("%s×%d" % [Defs.ITEMS[k].name, int(b.inv[k])])
			if not parts.is_empty():
				info_box.add_child(TU.label("内存：" + "，".join(parts), 12, TU.COL_TEXT_DIM))
		# 工单（工作台生产队列）：自由配置配方、模式（持续/维持/次数）、暂停与删除
		_info_bills(b)

## 工作台工单配置区（灶台/熏制台/制皮架/药剂台/锻炉）
func _info_bills(b) -> void:
	var w = Session.world
	if w == null or b.state != "ok":
		return
	var rids: Array = w.recipes_for_bld(b.def_id)
	if rids.is_empty():
		return
	info_box.add_child(TU.label("—— 工单 ——", 12, TU.COL_ACCENT))
	if b.bills.is_empty():
		info_box.add_child(TU.label("未配置工单：按默认规则自动生产", 11, TU.COL_TEXT_DIM))
	for bi in b.bills.size():
		var bill: Dictionary = b.bills[bi]
		var paused: bool = bool(bill.get("paused", false))
		var mode := str(bill.get("mode", "forever"))
		var txt := "%s · %s" % [w.bill_name(str(bill.recipe)),
			w.bill_mode_text(str(bill.recipe), mode, int(bill.get("qty", 1)))]
		if mode == "times":
			txt += "（%d/%d）" % [int(bill.get("done", 0)), int(bill.get("qty", 1))]
		if paused:
			txt += " · 已暂停"
		var row := TU.hbox(4)
		var bl := TU.label(txt, 11, TU.COL_TEXT_DIM if paused else TU.COL_TEXT)
		bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bl)
		var bid := int(b.id)
		var idx: int = int(bi)
		# P1-05：工单支持上下排序、模式切换（持续/维持/次数）与随时删除
		row.add_child(TU.btn("▲", func() -> void:
			Session.request_command({"op": "bill_move", "bld": bid, "idx": idx, "dir": -1}), Vector2(26, 24)))
		row.add_child(TU.btn("▼", func() -> void:
			Session.request_command({"op": "bill_move", "bld": bid, "idx": idx, "dir": 1}), Vector2(26, 24)))
		var next_mode := "maintain" if mode == "forever" else ("times" if mode == "maintain" else "forever")
		row.add_child(TU.btn("模式", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx, "mode": next_mode}),
			Vector2(44, 24)))
		row.add_child(TU.btn("－", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx,
				"qty": maxi(1, int(bill.get("qty", 1)) - 1)}), Vector2(26, 24)))
		row.add_child(TU.btn("＋", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx,
				"qty": int(bill.get("qty", 1)) + 1}), Vector2(26, 24)))
		row.add_child(TU.btn("▶" if paused else "⏸", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx,
				"paused": not paused}), Vector2(30, 24)))
		row.add_child(TU.btn("✕", func() -> void:
			Session.request_command({"op": "bill_del", "bld": bid, "idx": idx}), Vector2(30, 24)))
		info_box.add_child(row)
	var addrow := TU.hbox(4)
	for rid in rids:
		var rr: String = str(rid)
		var bid2 := int(b.id)
		addrow.add_child(TU.btn("＋" + w.bill_name(rr), func() -> void:
			Session.request_command({"op": "bill_add", "bld": bid2, "recipe": rr,
				"mode": "forever", "qty": 1}), Vector2(92, 24)))
	info_box.add_child(addrow)

func _info_item(e) -> void:
	# 植被（树木/巨石/灌木等）
	if str(e.item_id).begins_with("_"):
		var fd: Dictionary = Defs.FLORA.get(str(e.item_id), {})
		info_box.add_child(TU.title(str(fd.get("name", e.item_id)), 19))
		if str(e.item_id) in ["_berry_bush", "_herb_bush"]:
			var marked: bool = Session.world != null and Session.world.forage_des.has(e.cell)
			info_box.add_child(TU.label(
				("已指派采集，果实成熟后自动采收" if marked else
				("结果实，可派人采集" if e.has_berries else "果实再生中……（指令菜单可指派采集）")), 13))
		if fd.has("desc"):
			info_box.add_child(TU.label(str(fd.desc), 12, TU.COL_TEXT_DIM))
		return
	var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
	info_box.add_child(TU.title(str(def.get("name", e.item_id)), 19))
	info_box.add_child(TU.label("数量 %d" % int(e.count), 13))
	if def.has("shelf") and e.fresh > 0.0:
		var fresh_col: Color = TU.COL_OK if e.fresh > float(def.shelf) * 0.4 else TU.COL_WARN
		if e.fresh < float(def.shelf) * 0.2:
			fresh_col = TU.COL_DANGER
		info_box.add_child(TU.label("新鲜度：还剩 %.1f 天 / 共 %.1f 天" % [e.fresh, float(def.shelf)], 13, fresh_col))
	elif str(e.item_id) == "rotten":
		info_box.add_child(TU.label("已腐坏：不能食用，堆在倾倒区或任其消失", 12, TU.COL_DANGER))
	if def.get("cat", "") == "apparel":
		var arm2: Dictionary = def.get("armor", {})
		info_box.add_child(TU.label("护甲：砍伤 -%d%% · 穿刺 -%d%% · 钝击 -%d%% · 咬伤 -%d%%" % [
			int(float(arm2.get("slash", 0.0)) * 100.0), int(float(arm2.get("pierce", 0.0)) * 100.0),
			int(float(arm2.get("blunt", 0.0)) * 100.0), int(float(arm2.get("bite", 0.0)) * 100.0)],
			12, TU.COL_OK))
		info_box.add_child(TU.label("耐久 %d · 闲置的殖民者会自动装备更好的护甲" % int(def.get("dur", 0)),
			12, TU.COL_TEXT_DIM))
	if w_stock_has(e.cell):
		info_box.add_child(TU.label("位于储物区", 12, TU.COL_TEXT_DIM))
		# 同格混放的其他物资一览（储物区允许叠放）
		var w2 = Session.world
		if w2 != null and w2.item_index.has(e.cell) and w2.item_index[e.cell].size() > 1:
			var others: Array = []
			for iid in w2.item_index[e.cell]:
				if str(iid) == str(e.item_id) or str(iid).begins_with("_"):
					continue
				var oe = w2.item_index[e.cell][iid]
				if oe != null and is_instance_valid(oe) and w2.entities.has(oe.id):
					others.append("%s×%d" % [Defs.ITEMS.get(iid, {}).get("name", iid), int(oe.count)])
			if not others.is_empty():
				info_box.add_child(TU.label("同格还有：" + "、".join(others), 12, TU.COL_TEXT_DIM))
	if def.has("desc"):
		info_box.add_child(TU.label(str(def.desc), 12, TU.COL_TEXT_DIM))
	if def.has("nutrition"):
		info_box.add_child(TU.label("食用可恢复 %d 点饥饿" % int(def.nutrition), 12, TU.COL_TEXT_DIM))
	if Defs.WEAPONS.has(str(e.item_id)):
		var wd: Dictionary = Defs.WEAPONS[str(e.item_id)]
		info_box.add_child(TU.label("伤害 %d · %s · 命中率 %d%%" % [
			int(wd.dmg), "远程" if bool(wd.ranged) else "近战", int(float(wd.acc) * 100)], 12, TU.COL_TEXT_DIM))
	if str(def.get("cat", "")) == "corpse":
		info_box.add_child(TU.label("搬至灶台可屠宰" if not bool(def.get("human", false)) else "右键可安葬；不久后会腐坏", 12, TU.COL_TEXT_DIM))

func w_stock_has(c: Vector2i) -> bool:
	var w = Session.world
	return w != null and w.stock_zones.has(c)

func _refresh_colonists() -> void:
	var w = Session.world
	if w == null:
		return
	var gv = _gv()
	var seen := {}
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null:
			continue
		seen[pid] = true
		if not col_btns.has(pid):
			var b := Button.new()
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(96, 56)
			# bind 固化 pid，避免闭包捕获串值
			b.pressed.connect(_on_colonist_btn.bind(int(pid)))
			var bs := StyleBoxFlat.new()
			bs.bg_color = TU.COL_CARD
			bs.border_color = TU.COL_BORDER
			bs.set_border_width_all(1)
			bs.set_corner_radius_all(TU.R_BTN)
			b.add_theme_stylebox_override("normal", bs)
			var bs_h: StyleBoxFlat = bs.duplicate()
			bs_h.bg_color = TU.COL_HOVER
			bs_h.border_color = TU.COL_ACCENT_DARK
			b.add_theme_stylebox_override("hover", bs_h)
			var bs_on: StyleBoxFlat = bs.duplicate()
			bs_on.bg_color = Color(0.19, 0.21, 0.12)
			bs_on.border_color = TU.COL_ACCENT
			bs_on.set_border_width_all(2)
			b.add_theme_stylebox_override("pressed", bs_on)
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
			colonist_box.add_child(b)
			var v := TU.vbox(1)
			v.set_anchors_preset(Control.PRESET_FULL_RECT)
			v.alignment = BoxContainer.ALIGNMENT_CENTER
			v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(v)
			var nm := TU.label(str(p.pname), 12)
			nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nm.clip_text = true  # 长名字截断，避免溢出挤到相邻卡片
			nm.custom_minimum_size = Vector2(88, 0)
			nm.tooltip_text = str(p.pname)
			v.add_child(nm)
			var st := TU.label("", 11, TU.COL_TEXT_DIM)
			st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(st)
			var bars := HBoxContainer.new()
			bars.alignment = BoxContainer.ALIGNMENT_CENTER
			bars.add_theme_constant_override("separation", 3)
			bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(bars)
			var hp := TU.bar(TU.COL_OK, 40.0, 5.0)
			bars.add_child(hp)
			var mood := TU.bar(TU.COL_PURPLE, 40.0, 5.0)
			bars.add_child(mood)
			col_btns[pid] = {"btn": b, "st": st, "hp": hp, "mood": mood, "nm": nm}
		var ui = col_btns[pid]
		var status := str(p.job_label) if str(p.job_label) != "" else "空闲"
		var st_col := TU.COL_TEXT_DIM
		if p.downed:
			status = "倒地！"
			st_col = TU.COL_DANGER
		elif p.breaking:
			status = "崩溃！"
			st_col = TU.COL_DANGER
		elif p.sleeping:
			status = "睡觉中"
		elif p.drafted:
			status = "征召中"
			st_col = TU.COL_WARN
		(ui.st as Label).text = status
		(ui.st as Label).add_theme_color_override("font_color", st_col)
		ui.hp.set_target(clampf(p.hp / p.max_hp, 0, 1))
		ui.mood.set_target(clampf(p.mood / 100.0, 0, 1))
		(ui.nm as Label).text = ("★" if p.governor else "") + str(p.pname)
		(ui.btn as Button).set_pressed_no_signal(gv != null and gv.selection.has(pid))
	for pid in col_btns.keys():
		if not seen.has(pid):
			(col_btns[pid].btn as Button).queue_free()
			col_btns.erase(pid)

func on_selection_changed() -> void:
	_info_timer = 0.0

## 左下角人物按钮：选中并居中该殖民者
func _on_colonist_btn(pid: int) -> void:
	var w = Session.world
	var gv = _gv()
	if w == null or gv == null:
		return
	var p = w.entities.get(pid)
	if p == null:
		return
	gv.selection = [pid]
	gv.center_on(p.cell)
	gv.hud_refresh_selection()

# ---------------------------------------------------------------- 警报与聊天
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
	alert_box.add_child(p)
	_alerts.append({"panel": p, "born": Time.get_ticks_msec()})
	TU.appear(p, 0.22, Vector2(60, 0))
	if kind == "danger" or kind == "warn":
		var sfx = TU._sfx()
		if sfx != null:
			sfx.play("alert", 0.8)

func _on_chat(sender: String, text: String) -> void:
	chat_log.add_child(TU.label("%s：%s" % [sender, text], 13))
	if chat_log.get_child_count() > 60:
		chat_log.get_child(0).queue_free()
