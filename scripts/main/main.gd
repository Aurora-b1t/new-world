extends Node
## Main — 应用入口：管理 主菜单/开场/选人/游戏/结算 各界面切换。
## UI 重制版：ESC 菜单升级（保存/存档管理/设置），结算界面与横幅统一新视觉。

const TU := preload("res://scripts/ui/theme_util.gd")
const MainMenu := preload("res://scripts/ui/main_menu.gd")
const PublicNet := preload("res://scripts/net/public_net.gd")
const Intro := preload("res://scripts/ui/intro.gd")
const CharSelect := preload("res://scripts/ui/char_select.gd")
const GameView := preload("res://scripts/render/game_view.gd")
const HUD := preload("res://scripts/ui/hud.gd")
const SettingsWindow := preload("res://scripts/ui/settings_window.gd")
const SavesWindow := preload("res://scripts/ui/saves_window.gd")

var ui_layer: CanvasLayer
var menu: Control
var intro: Control
var select: Control
var game_view = null
var hud = null
var over_overlay: Control = null
var esc_menu: Control = null
var esc_panel: PanelContainer = null
var win_banner: Control = null
var win_card: PanelContainer = null
var settings_win = null
var saves_win = null

func _ready() -> void:
	get_window().theme = TU.build()
	ui_layer = CanvasLayer.new()
	# P0-05：模态层（暂停菜单/设置/存档/结算/主菜单）必须盖住 HUD（HUD.layer = 10）
	ui_layer.layer = 20
	add_child(ui_layer)
	menu = MainMenu.new()
	intro = Intro.new()
	select = CharSelect.new()
	for s in [menu, intro, select]:
		s.set_anchors_preset(Control.PRESET_FULL_RECT)
		ui_layer.add_child(s)
		s.visible = false
	menu.start_intro.connect(_goto_intro)
	# 「继续上次游戏」经由 Session.load_game → game_started 进入，不能再额外连接一次，
	# 否则读档会连续调用两次 _enter_game()（重复重建 GameView/HUD）
	menu.start_load.connect(func() -> void: pass)
	menu.quit_game.connect(func() -> void: get_tree().quit())
	intro.proceed.connect(func() -> void: _show_select())
	select.launch.connect(func(picked: Array, biome: String, difficulty: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		Session.start_new(rng.randi(), picked, biome, difficulty))
	Session.game_started.connect(_on_game_started)
	Session.colony_over.connect(_on_colony_over)
	Session.colony_win.connect(_on_colony_win)
	Session.win_reached.connect(_on_win_reached)
	Session.back_to_menu.connect(_show_menu)
	# P1-15：Net 已经在 _abort_connection 里调用 Session.client_drop() 完成退菜单+释放世界+提示，
	# 这里只兜底保证主菜单可见，避免重复报警把真正原因吞掉。
	Net.server_gone.connect(func(_reason: String) -> void: _show_menu())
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
	# v2.8：押送/救援扛人的「背着走」观感 + 牢房囚床可视化
	var w_shot = Session.world
	if w_shot != null and w_shot.colonists.size() >= 2:
		var c1 = w_shot.entities.get(int(w_shot.colonists[0]))
		var c2 = w_shot.entities.get(int(w_shot.colonists[1]))
		if c1 != null and c2 != null:
			c1.carrying_pawn = int(c2.id)
			c2.downed = true
			c2.cell = c1.cell
			c2.pos = c1.pos
			c2.rpos = c1.rpos
			game_view.center_on(c1.cell)
			await _wait(0.5)
			await _snap(dir + "/07b_carry.png")
			c1.carrying_pawn = 0
			c2.downed = false
	if w_shot != null:
		var pb = w_shot.spawn_building("bed", w_shot.find_nearby_passable(
			w_shot.home + Vector2i(1, 1), 3), true)
		if pb != null:
			w_shot.prison_beds[int(pb.id)] = true
			var gen_shot = load("res://scripts/sim/pawn_gen.gd")
			var pr_shot = gen_shot.gen_raider(w_shot.rng, w_shot, pb.cell, 0)
			w_shot.adopt_entity(pr_shot)
			pr_shot.downed = true
			pr_shot.cell = pb.cell
			pr_shot.pos = Vector2(pb.cell) + Vector2(0.5, 0.5)
			pr_shot.rpos = pr_shot.pos
			w_shot.captives[int(pr_shot.id)] = true
			game_view.center_on(pb.cell)
			await _wait(0.5)
			await _snap(dir + "/07c_prison.png")
			w_shot.captives.erase(int(pr_shot.id))
			w_shot.prison_beds.erase(int(pb.id))
			w_shot.remove_entity(pr_shot)
			w_shot.remove_entity(pb)
	# 优先级面板
	hud.toggle_priority()
	await _wait(0.3)
	await _snap(dir + "/08_priority.png")
	hud.toggle_priority()
	# 建造菜单（浮层向上展开，摆在屏幕中部偏上避免底边裁切）
	hud._toggle_popup(hud.build_popup, null)
	await _wait(0.3)
	await _snap(dir + "/09_build_menu.png")
	hud.build_popup.visible = false
	# 战斗：刷3名袭击者在殖民者附近
	var gen = load("res://scripts/sim/pawn_gen.gd")
	for i in 3:
		var c: Vector2i = Session.world.home + Vector2i(6 + i, 2)
		c = Session.world.find_nearby_passable(c, 3)
		var r = gen.gen_raider(Session.world.rng, Session.world, c, i)
		Session.world.adopt_entity(r)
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
		hud.open_context(some_animal, sp, some_animal.cell)
		await _wait(0.3)
		await _snap(dir + "/15_context_menu.png")
		hud.context.close()
	# 商人 + 交易窗口
	var gen2 = load("res://scripts/sim/pawn_gen.gd")
	var tc: Vector2i = Session.world.find_nearby_passable(Session.world.home + Vector2i(5, 1), 3)
	if tc != Vector2i(-1, -1):
		var trader = gen2.gen_trader(Session.world.rng, Session.world, tc)
		trader.leave_at = Session.world.t + 100000
		trader.order_cell = tc
		Session.world.adopt_entity(trader)
		hud.open_trade(trader.id)
		await _wait(0.4)
		await _snap(dir + "/16_trade.png")
		hud.trade_win.visible = false
		hud.trade_win.card.visible = false
	# 帮助浮层
	hud.help_overlay.toggle()
	await _wait(0.3)
	await _snap(dir + "/17_help.png")
	hud.help_overlay.toggle()
	# ESC 菜单（含设置入口）与设置窗口
	_toggle_esc()
	await _wait(0.3)
	await _snap(dir + "/18_esc_menu.png")
	_toggle_esc()
	settings_win.open_centered()
	await _wait(0.3)
	await _snap(dir + "/19_settings.png")
	settings_win.close_win()
	# 存档管理窗口
	saves_win.open_game_mode()
	await _wait(0.3)
	await _snap(dir + "/20_saves.png")
	saves_win.close_win()
	# 下雨
	Session.world.weather = "rain"
	Session.world.weather_until = Session.world.t + 999999
	Session.world.push_event("下起了雨。作物生长加速，但人心有些沉闷。", "info")
	await _wait(0.6)
	await _snap(dir + "/21_rain.png")
	Session.world.weather = "clear"
	Session.world.weather_until = Session.world.t + 999999
	# 火盆夜景：火盆(light=2)与火把(light=1)分开摆放，光圈大小差异目检
	var bz: Vector2i = Session.world.find_nearby_passable(Session.world.home + Vector2i(3, 3), 2)
	if bz != Vector2i(-1, -1):
		Session.world.spawn_building("brazier", bz, true)
		print("shot brazier at ", bz)
	var tk: Vector2i = Session.world.find_nearby_passable(Session.world.home + Vector2i(-4, 2), 2)
	if tk != Vector2i(-1, -1):
		Session.world.spawn_building("torch", tk, true)
		print("shot torch at ", tk)
	Session.world.t = (Session.world.t / 2400) * 2400 + 2200  # 22:00
	game_view.center_on(Session.world.home)
	await _wait(0.8)
	await _snap(dir + "/22_brazier_night.png")
	# 陷阱遮挡：尸体（y_sort 实体）躺在陷阱格上半部，应画在坑口之上
	var tr: Vector2i = Session.world.find_nearby_passable(Session.world.home + Vector2i(-1, 0), 2)
	if tr != Vector2i(-1, -1):
		Session.world.spawn_building("trap", tr, true)
		Session.world.spawn_item("corpse_human", 1, tr)
	game_view.center_on(tr if tr != Vector2i(-1, -1) else Session.world.home)
	await _wait(0.5)
	await _snap(dir + "/23_trap.png")
	Session.quick_save()
	print("save exists=", Session.has_save())
	print("SHOT driver done")
	get_tree().quit()

# ---------------------------------------------------------------- 界面切换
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
	# P1-21：退回主菜单必须停掉局内的雨声/战鼓，背景音乐回到和平曲
	var sfx = get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("on_return_to_menu"):
		sfx.on_return_to_menu()
	_close_overlays()
	_show_screen(menu)

func _goto_intro() -> void:
	_show_screen(intro)
	# 每次进入开场都从头播放（P1-19）
	if intro != null and intro.has_method("restart"):
		intro.restart()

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
	# P1-20：读档会再次进入这里。HUD 必须整体重建，否则旧子窗口、旧缓存签名与旧选中态
	# 会残留在新世界上（表现是「读档后窗口还开着、信息卡显示上一局的死人」）。
	if hud != null:
		hud.queue_free()
		hud = null
	hud = HUD.new()
	hud.main = self
	ui_layer.add_child(hud)
	if settings_win == null:
		settings_win = SettingsWindow.new()
		ui_layer.add_child(settings_win)
	if saves_win == null:
		saves_win = SavesWindow.new()
		ui_layer.add_child(saves_win)
	_show_screen(null)
	# 世界就绪后镜头定位到营地
	if Session.world != null:
		game_view.center_on(Session.world.home)

func _on_colony_over() -> void:
	if over_overlay != null:
		return
	over_overlay = _build_over_overlay()
	ui_layer.add_child(over_overlay)

func _on_colony_win() -> void:
	if over_overlay != null:
		return
	_close_win_banner()
	over_overlay = _build_win_overlay()
	ui_layer.add_child(over_overlay)

## 帝国抵达：进入自由沙盒。非阻断横幅，可继续经营或随时撤离
func _on_win_reached() -> void:
	if win_banner != null or over_overlay != null:
		return
	win_banner = _build_win_banner()
	ui_layer.add_child(win_banner)

func _close_win_banner() -> void:
	if win_banner != null:
		win_banner.queue_free()
		win_banner = null

# ---------------------------------------------------------------- 结算浮层
func _build_win_banner() -> Control:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	var panel := PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT, TU.R_PANEL, 20)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var box := TU.vbox(12)
	panel.add_child(box)
	var gold := Color(0.95, 0.80, 0.35)
	box.add_child(TU.title("帝  国  已  至", 26, gold))
	box.add_child(TU.label("狼烟引来帝国的远征军——归途已开。\n你可以继续经营这片新大陆，也可以随时启程回国。", 15, TU.COL_TEXT))
	box.add_child(TU.primary_btn("继续经营", func() -> void:
		_close_win_banner(), Vector2(240, 42)))
	box.add_child(TU.btn("启程回国（结算通关）", func() -> void:
		Session.request_command({"op": "depart"}), Vector2(240, 42)))
	box.add_child(TU.btn("留下建立自由城邦（结局）", func() -> void:
		Session.request_command({"op": "declare_free"}), Vector2(240, 42)))
	layer.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(layer, "modulate:a", 1.0, 0.35)
	return layer

func _dim_layer() -> Array:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.015, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	return [layer, center]

func _days() -> int:
	return Session.world.day() if Session.world != null else 0

func _stats_line() -> String:
	var w = Session.world
	var stats: Dictionary = w.stats if w != null else {}
	var slain: int = int(stats.get("raiders_slain", 0))
	var techs: int = w.research_done.size() if w != null else 0
	var folks: int = w.colonists.size() if w != null else 0
	return "坚持了 %d 天 ｜ 击退袭击者 %d 名 ｜ 研究 %d 项技艺 ｜ 幸存 %d 人" % [_days(), slain, techs, folks]

func _build_over_overlay() -> Control:
	var pair := _dim_layer()
	var layer: Control = pair[0]
	var center: Control = pair[1]
	var box := TU.vbox(18)
	center.add_child(box)
	var t1 := TU.title("殖  民  地  陷  落", 46, TU.COL_DANGER)
	t1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t1)
	var t2 := TU.label("远征队在美洲腹地坚持了 %d 天。\n他们的故事就此落幕……" % _days(), 18, TU.COL_TEXT)
	t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t2)
	box.add_child(TU.btn("回到主菜单", func() -> void:
		Session.reset_to_menu(), Vector2(220, 44)))
	box.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_interval(0.05)
	tw.tween_property(box, "modulate:a", 1.0, 0.4)
	return layer

func _build_win_overlay() -> Control:
	var pair := _dim_layer()
	var layer: Control = pair[0]
	var center: Control = pair[1]
	var box := TU.vbox(16)
	center.add_child(box)
	var gold := Color(0.95, 0.80, 0.35)
	var ending: String = str(Session.world.ending_id) if Session.world != null else "return"
	var title_txt := "归  途  已  开"
	var body_txt := "狼烟升起，鹰旗终于向东而来。\n帝国远征军找到了这座灯塔般的营地——\n远征队带着幸存者踏上归途。"
	match ending:
		"serpent":
			title_txt = "羽  蛇  之  盟"
			body_txt = "殖民者与羽蛇部族歃血为盟。\n你们不再是入侵者，而是雨林的一部分——\n祭司为这座营地刻下了新的图腾。"
		"empire":
			title_txt = "黄  金  之  臣"
			body_txt = "内陆黄金帝国的使者带来了金箔与羽冠。\n殖民地宣誓归顺黄金之城，\n你们的传奇将被刻进帝国的石壁。"
		"free_city":
			title_txt = "自  由  之  城"
			body_txt = "你们没有回国，也没有归顺任何帝国。\n殖民者在新大陆竖起自己的旗帜——\n自由之城从此出现在海图上。"
	var t1 := TU.title(title_txt, 46, gold)
	t1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t1)
	var t2 := TU.label(body_txt, 18, TU.COL_TEXT)
	t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t2)
	var t3 := TU.title(_stats_line(), 15, TU.COL_ACCENT)
	t3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t3)
	box.add_child(TU.primary_btn("回到主菜单", func() -> void:
		Session.reset_to_menu(), Vector2(220, 44)))
	box.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_interval(0.05)
	tw.tween_property(box, "modulate:a", 1.0, 0.4)
	return layer

func _close_overlays() -> void:
	_close_win_banner()
	if over_overlay != null:
		over_overlay.queue_free()
		over_overlay = null
	if esc_menu != null:
		esc_menu.queue_free()
		esc_menu = null

# ---------------------------------------------------------------- ESC 菜单
## ESC 层级退出（P1-18）：结算画面 → 不响应；设置/存档窗 → 关闭；HUD 子窗口 → 关闭；否则开关暂停菜单
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == AppSettings.key_of("menu")):
		return
	if Session.world == null:
		return
	# 结算/失败画面是模态的：ESC 不应在其上再叠一个暂停菜单
	if over_overlay != null:
		get_viewport().set_input_as_handled()
		return
	if esc_menu != null:
		_toggle_esc()
		get_viewport().set_input_as_handled()
		return
	if settings_win != null and settings_win.visible:
		settings_win.close_win()
		get_viewport().set_input_as_handled()
		return
	if saves_win != null and saves_win.visible:
		saves_win.close_win()
		get_viewport().set_input_as_handled()
		return
	if hud != null and hud.close_menus():
		get_viewport().set_input_as_handled()
		return
	_toggle_esc()
	get_viewport().set_input_as_handled()

func _toggle_esc() -> void:
	if esc_menu != null:
		esc_menu.queue_free()
		esc_menu = null
		return
	esc_menu = _build_esc_menu()
	ui_layer.add_child(esc_menu)
	TU.appear(esc_panel, 0.14, Vector2(0, 10))

func _build_esc_menu() -> Control:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_toggle_esc())
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT_DARK, TU.R_PANEL, 22)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	esc_panel = panel
	var box := TU.vbox(8)
	panel.add_child(box)
	var trow := TU.hbox(8)
	box.add_child(trow)
	var ttl := TU.title("—— 暂停 ——", 19)
	ttl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(ttl)
	trow.add_child(TU.icon_btn("✕", func() -> void: _toggle_esc(), Vector2(30, 30), "关闭"))
	box.add_child(TU.primary_btn("返回游戏", func() -> void:
		_toggle_esc(), Vector2(260, 42)))
	if Session.world != null and Session.world.is_authority:
		box.add_child(TU.btn("保存游戏（快捷槽）", func() -> void:
			Session.quick_save()
			_toggle_esc(), Vector2(260, 40)))
		# 自由沙盒中：随时可启程回国结算
		if Session.world.won and not Session.world.over:
			box.add_child(TU.btn("启程回国（结算通关）", func() -> void:
				Session.request_command({"op": "depart"}), Vector2(260, 40)))
			# P1-18：关闭帝国抵达横幅后，「自由城邦」结局不能就此永久失去入口
			box.add_child(TU.btn("留下建立自由城邦（结局）", func() -> void:
				Session.request_command({"op": "declare_free"}), Vector2(260, 40)))
	var info_txt := "游戏模式 · 单人（存档保存在本机）"
	if Net.active:
		info_txt = "游戏模式 · 联机「%s」（在线：%s）" % [Net.room_name, ", ".join(Net.player_names())]
	if Session.world != null and not Session.world.is_authority:
		info_txt += "（副总督视角，存档由总督负责）"
	var info := TU.label(info_txt, 12, TU.COL_TEXT_DIM)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(info)
	# v2.3：主机在暂停菜单直接看到公网地址（发给朋友即可直连）
	if Net.active and Net.is_server:
		if PublicNet.state == "mapped":
			var addr_l := TU.label("公网地址：%s（已 UPnP 映射）" % PublicNet.public_address(), 12, TU.COL_OK)
			addr_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(addr_l)
		elif PublicNet.state == "probing":
			var probing_l := TU.label("正在尝试 UPnP 公网端口映射……", 12, TU.COL_WARN)
			probing_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(probing_l)
	# 主机房管理（Sprint C）：暂停/变速权限锁定 + 踢人
	if Net.active and Net.is_server:
		var mgmt := TU.hbox(6)
		mgmt.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_child(mgmt)
		mgmt.add_child(TU.btn("变速锁定：" + ("开" if Net.speed_locked else "关"), func() -> void:
			Net.set_speed_locked(not Net.speed_locked)
			_toggle_esc()
			_toggle_esc(), Vector2(120, 28)))
		mgmt.add_child(TU.btn("暂停锁定：" + ("开" if Net.pause_locked else "关"), func() -> void:
			Net.set_pause_locked(not Net.pause_locked)
			_toggle_esc()
			_toggle_esc(), Vector2(120, 28)))
		for pid in Net.players.keys():
			if int(pid) == 1:
				continue
			var peer_id := int(pid)
			var pname := str(Net.players[pid])
			var kick := TU.btn("踢出 " + pname, func() -> void:
				Net.kick_peer(peer_id)
				_toggle_esc()
				_toggle_esc(), Vector2(110, 28))
			kick.add_theme_color_override("font_color", TU.COL_DANGER)
			box.add_child(kick)
	box.add_child(TU.btn("存档管理……", func() -> void:
		_toggle_esc()
		saves_win.open_game_mode(), Vector2(260, 40)))
	box.add_child(TU.btn("设  置……", func() -> void:
		_toggle_esc()
		settings_win.open_centered(), Vector2(260, 40)))
	box.add_child(TU.btn("退出到主菜单", func() -> void:
		if Session.world != null and Session.world.is_authority:
			Session.save_game(Session.SLOT_AUTO, true)
		Session.reset_to_menu(), Vector2(260, 40)))
	return layer
