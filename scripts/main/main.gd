extends Node
## Main — 应用入口：管理 主菜单/开场/选人/游戏/结算 各界面切换。

const TU := preload("res://scripts/ui/theme_util.gd")
const MainMenu := preload("res://scripts/ui/main_menu.gd")
const Intro := preload("res://scripts/ui/intro.gd")
const CharSelect := preload("res://scripts/ui/char_select.gd")
const GameView := preload("res://scripts/render/game_view.gd")
const HUD := preload("res://scripts/ui/hud.gd")

var ui_layer: CanvasLayer
var menu: Control
var intro: Control
var select: Control
var game_view = null
var hud = null
var over_overlay: Control = null
var esc_menu: Control = null

func _ready() -> void:
	get_window().theme = TU.build()
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	menu = MainMenu.new()
	intro = Intro.new()
	select = CharSelect.new()
	for s in [menu, intro, select]:
		s.set_anchors_preset(Control.PRESET_FULL_RECT)
		ui_layer.add_child(s)
		s.visible = false
	menu.start_intro.connect(_goto_intro)
	menu.start_load.connect(_enter_game)
	menu.quit_game.connect(func() -> void: get_tree().quit())
	intro.proceed.connect(func() -> void: _show_select())
	select.launch.connect(func(picked: Array) -> void:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		Session.start_new(rng.randi(), picked))
	Session.game_started.connect(_on_game_started)
	Session.colony_over.connect(_on_colony_over)
	Session.back_to_menu.connect(_show_menu)
	Net.server_gone.connect(func(reason: String) -> void:
		_show_menu()
		Session.alert.emit(reason, "danger"))
	Net.join_ok.connect(func() -> void: pass)
	_show_menu()
	if OS.get_environment("NW_SHOT") != "":
		_shot_driver(OS.get_environment("NW_SHOT"))

# ---------------------------------------------------------------- 自动截图驱动（视觉验收用）
func _wait(t: float) -> void:
	await get_tree().create_timer(t).timeout

func _snap(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT saved: ", path)

func _shot_driver(dir: String) -> void:
	await _wait(0.8)
	await _snap(dir + "/01_menu.png")
	# 加入面板
	menu._toggle_join()
	await _wait(0.3)
	await _snap(dir + "/02_join.png")
	menu._toggle_join()
	# 开场
	Session.candidates = Session.gen_candidates(8)
	_goto_intro()
	await _wait(0.3)
	await _snap(dir + "/03_intro.png")
	# 选人
	_show_select()
	await _wait(0.3)
	await _snap(dir + "/04_select.png")
	print("menu.size=", menu.size, " select.size=", select.size, " menu_center=", str(menu.get_child(2).size))
	# 开局（选4人）
	var picked: Array = Session.candidates.slice(0, 4)
	Session.start_new(20260913, picked)
	await _wait(1.2)
	await _snap(dir + "/05_game.png")
	if Session.world == null:
		get_tree().quit()
		return
	# 建造模式
	game_view.enter_mode(1, "wall_wood")
	await _wait(0.3)
	await _snap(dir + "/06_build_mode.png")
	game_view.mode = 0
	# 选中殖民者
	game_view.selection = Session.world.colonists.slice(0, 2)
	game_view.hud_refresh_selection()
	await _wait(0.4)
	await _snap(dir + "/07_selected.png")
	# 优先级面板
	hud.toggle_priority()
	await _wait(0.3)
	await _snap(dir + "/08_priority.png")
	hud.toggle_priority()
	# 建造菜单
	hud.build_popup.popup(Rect2i(Vector2i(560, 600), Vector2i(10, 10)))
	await _wait(0.3)
	await _snap(dir + "/09_build_menu.png")
	hud.build_popup.hide()
	# 战斗：刷3名袭击者在殖民者附近
	var gen = load("res://scripts/sim/pawn_gen.gd")
	for i in 3:
		var c: Vector2i = Session.world.home + Vector2i(6 + i, 2)
		c = Session.world.find_nearby_passable(c, 3)
		var r = gen.gen_raider(Session.world.rng, Session.world, c, i)
		Session.world.entities[r.id] = r
	Session.world.push_event("第%d天 %s — 3名部落袭击者从东北方袭来！" % [Session.world.day(), Session.world.clock_text()], "danger")
	await _wait(2.2)
	await _snap(dir + "/10_combat.png")
	await _wait(2.0)
	await _snap(dir + "/11_combat2.png")
	# 交互冒烟：框选全体→征召→移动指令→存档
	game_view.box_select(Rect2(Vector2(0, 0), Vector2(99999, 99999)))
	await _wait(0.3)
	await _snap(dir + "/12_multiselect.png")
	hud._multi_draft(game_view.selected_colonists(Session.world), true)
	await _wait(0.3)
	await _snap(dir + "/13_radial_menu.png")
	hud._multi_draft(game_view.selected_colonists(Session.world), false)
	var ids: Array = game_view.selection.duplicate()
	Session.request_command({"op": "move", "ids": ids, "cell": [Session.world.home.x + 3, Session.world.home.y - 3]})
	await _wait(0.8)
	await _snap(dir + "/14_orders.png")
	# 右键上下文菜单（选中一只动物）
	var some_animal = null
	for e in Session.world.all_of_etype("animal"):
		some_animal = e
		break
	if some_animal != null:
		game_view.selection = []
		var sp: Vector2 = game_view.get_canvas_transform() * (some_animal.rpos * 32.0)
		hud.open_context(some_animal, sp)
		await _wait(0.3)
		await _snap(dir + "/15_context_menu.png")
		hud.context.close()
	# 商人 + 交易窗口
	var gen2 = load("res://scripts/sim/pawn_gen.gd")
	var tc: Vector2i = Session.world.find_nearby_passable(Session.world.home + Vector2i(5, 1), 3)
	if tc != Vector2i(-1, -1):
		var trader = gen2.gen_trader(Session.world.rng, Session.world, tc)
		trader.set_meta("leave_at", Session.world.t + 100000)
		trader.order_cell = tc
		Session.world.entities[trader.id] = trader
		hud.open_trade(trader.id)
		await _wait(0.4)
		await _snap(dir + "/16_trade.png")
		hud.trade_win.visible = false
	# 帮助浮层
	hud.help_overlay.toggle()
	await _wait(0.3)
	await _snap(dir + "/17_help.png")
	hud.help_overlay.toggle()
	# 下雨
	Session.world.weather = "rain"
	Session.world.weather_until = Session.world.t + 999999
	Session.world.push_event("下起了雨。作物生长加速，但人心有些沉闷。", "info")
	await _wait(0.6)
	await _snap(dir + "/18_rain.png")
	Session.save_game(true)
	print("save exists=", Session.has_save())
	print("SHOT driver done")
	get_tree().quit()

func _show_screen(s: Control) -> void:
	for x in [menu, intro, select]:
		x.visible = x == s

func _show_menu() -> void:
	if game_view != null:
		game_view.queue_free()
		game_view = null
	if hud != null:
		hud.queue_free()
		hud = null
	_close_overlays()
	_show_screen(menu)

func _goto_intro() -> void:
	_show_screen(intro)

func _show_select() -> void:
	select.populate()
	_show_screen(select)

func _on_game_started() -> void:
	_enter_game()

func _enter_game() -> void:
	_close_overlays()
	if game_view == null:
		game_view = GameView.new()
		add_child(game_view)
	game_view.rebuild()
	if hud == null:
		hud = HUD.new()
		hud.main = self
		ui_layer.add_child(hud)
	_show_screen(null)
	# 世界就绪后镜头定位到营地
	if Session.world != null:
		game_view.center_on(Session.world.home)

func _on_colony_over() -> void:
	if over_overlay != null:
		return
	over_overlay = _build_over_overlay()
	ui_layer.add_child(over_overlay)

func _build_over_overlay() -> Control:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.66)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)
	var days: int = Session.world.day() if Session.world != null else 0
	var t1 := TU.label("殖 民 地 陷 落", 46, TU.COL_DANGER)
	t1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t1)
	var t2 := TU.label("远征队在美洲腹地坚持了 %d 天。\n他们的故事就此落幕……" % days, 18, TU.COL_TEXT)
	t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t2)
	box.add_child(TU.btn("回到主菜单", func() -> void:
		Session.reset_to_menu(), Vector2(220, 44)))
	return layer

func _close_overlays() -> void:
	if over_overlay != null:
		over_overlay.queue_free()
		over_overlay = null
	if esc_menu != null:
		esc_menu.queue_free()
		esc_menu = null

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if Session.world == null:
			return
		if esc_menu != null:
			esc_menu.queue_free()
			esc_menu = null
		else:
			esc_menu = _build_esc_menu()
			ui_layer.add_child(esc_menu)

func _build_esc_menu() -> Control:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			layer.queue_free()
			if esc_menu == layer:
				esc_menu = null)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(TU.label("—— 暂停菜单 ——", 18, TU.COL_ACCENT))
	box.add_child(TU.btn("返回游戏", func() -> void:
		layer.queue_free()
		esc_menu = null, Vector2(240, 40)))
	if Session.world != null and Session.world.is_authority:
		box.add_child(TU.btn("保存游戏", func() -> void:
			Session.save_game()
			layer.queue_free()
			esc_menu = null, Vector2(240, 40)))
	var info := TU.label("在线：%s" % ", ".join(Net.players.values()) if Net.active else "单人模式", 13, TU.COL_TEXT_DIM)
	box.add_child(info)
	box.add_child(TU.btn("退出到主菜单", func() -> void:
		if Session.world != null and Session.world.is_authority:
			Session.save_game(true)
		Session.reset_to_menu(), Vector2(240, 40)))
	return layer
