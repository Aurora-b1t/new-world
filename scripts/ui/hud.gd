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
const HUDInfoCard := preload("res://scripts/ui/hud_info_card.gd")
const HUDBottomBar := preload("res://scripts/ui/hud_bottom_bar.gd")
const HUDPopups := preload("res://scripts/ui/hud_popups.gd")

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
var _log_alert_seq := -1   # v2.7：危险事件弹窗去重游标（越狱/袭击/野火/灾害）
var _info_was_visible := false
var _mode_prev := -2

var ui_info = null
var ui_bar = null
var ui_popups = null

func _ready() -> void:
	ui_info = HUDInfoCard.new(self)
	ui_bar = HUDBottomBar.new(self)
	ui_popups = HUDPopups.new(self)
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

func on_selection_changed() -> void:
	_info_timer = 0.0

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

# ---------------------------------------------------------------- 控制器薄委托
# 具体实现见 hud_info_card.gd / hud_bottom_bar.gd / hud_popups.gd。

func _bar(pct: float, col: Color) -> Control:
	return ui_info._bar(pct, col)

func _build_info(root: Control) -> void:
	ui_info._build_info(root)

func _gv():
	return ui_info._gv()

func _info_anim_check() -> void:
	ui_info._info_anim_check()

func _info_animal(a) -> void:
	ui_info._info_animal(a)

func _info_bills(b) -> void:
	ui_info._info_bills(b)

func _info_bld(b) -> void:
	ui_info._info_bld(b)

func _info_item(e) -> void:
	ui_info._info_item(e)

func _info_multi(cols: Array) -> void:
	ui_info._info_multi(cols)

func _info_pawn(p) -> void:
	ui_info._info_pawn(p)

func _info_row(lb: String, col: Color) -> Array:
	return ui_info._info_row(lb, col)

func _multi_draft(cols: Array, on: bool) -> void:
	ui_info._multi_draft(cols, on)

func _refresh_info() -> void:
	ui_info._refresh_info()

func w_stock_has(c: Vector2i) -> bool:
	return ui_info.w_stock_has(c)

func w_unburied() -> bool:
	return ui_info.w_unburied()

func _build_bar(root: Control) -> void:
	ui_bar._build_bar(root)

func _build_btn(def: String) -> Button:
	return ui_bar._build_btn(def)

func _build_mode_banner(root: Control) -> void:
	ui_bar._build_mode_banner(root)

func _build_popups(root: Control) -> void:
	ui_bar._build_popups(root)

func _cancel_blueprints() -> void:
	ui_bar._cancel_blueprints()

func _enter_farm(crop: String) -> void:
	ui_bar._enter_farm(crop)

func _enter_mode(m: int) -> void:
	ui_bar._enter_mode(m)

func _make_popover() -> PanelContainer:
	return ui_bar._make_popover()

func _on_colonist_btn(pid: int) -> void:
	ui_bar._on_colonist_btn(pid)

func _rebuild_build_grid() -> void:
	ui_bar._rebuild_build_grid()

func _rebuild_design_grid() -> void:
	ui_bar._rebuild_design_grid()

func _rebuild_zone_grid() -> void:
	ui_bar._rebuild_zone_grid()

func _refresh_colonists() -> void:
	ui_bar._refresh_colonists()

func _sprite_region(nm: String) -> Rect2:
	return ui_bar._sprite_region(nm)

func _toggle_popup(p: PanelContainer, anchor: Control) -> void:
	ui_bar._toggle_popup(p, anchor)

func _apply_fps() -> void:
	ui_popups._apply_fps()

func _build_alerts(root: Control) -> void:
	ui_popups._build_alerts(root)

func _build_chat(root: Control) -> void:
	ui_popups._build_chat(root)

func _build_fps(root: Control) -> void:
	ui_popups._build_fps(root)

func _build_goal(root: Control) -> void:
	ui_popups._build_goal(root)

func _build_log(root: Control) -> void:
	ui_popups._build_log(root)

func _build_res_bar(root: Control) -> void:
	ui_popups._build_res_bar(root)

func _center_top(c: Control, y := -1.0) -> void:
	ui_popups._center_top(c, y)

func _on_alert(text: String, kind: String) -> void:
	ui_popups._on_alert(text, kind)

func _on_chat(sender: String, text: String) -> void:
	ui_popups._on_chat(sender, text)

func _refresh_goal() -> void:
	ui_popups._refresh_goal()

func _refresh_log() -> void:
	ui_popups._refresh_log()

func _refresh_res_bar() -> void:
	ui_popups._refresh_res_bar()

func _toggle_chat() -> void:
	ui_popups._toggle_chat()
