extends SceneTree

const Defs := preload("res://scripts/data/defs.gd")
## P0/P1 UI 回归（真实主场景 + HUD，硬断言布局/层级/交互）：
##   - P0-04 顶中资源条与目标卡必须真正水平居中且完整在屏内
##   - P0-05 HUD 层级必须低于模态层（暂停/设置/存档/结算）
##   - P0-02 设置窗口 6 个滑杆拖动必须真正写回设置
##   - P0-03 右键菜单打开后不会被同一次点击立刻关掉，点面板外才关闭
##   - P0-06 科技树节点数与科技总数一致、矩形两两不相交，且每个节点可被点击命中
##   - P0-07 读取「自动存档」不能先把它覆盖销毁
##   - P1-18 ESC 层级退出（结算画面不弹暂停菜单）
##   - P1-19 Intro 跳过与可见性
## 运行：godot --headless --path . -s tests/ui_regress_test.gd

var fails: Array = []
var checks := 0
var main = null
var hud = null

func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails.append(msg)

func _initialize() -> void:
	await process_frame
	_watchdog()
	var scene = load("res://scenes/main/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await process_frame
	var s = root.get_node("/root/Session")
	var picked: Array = s.gen_candidates(4)
	s.start_new(777, picked.slice(0, 3))
	for i in 30:
		await process_frame
	hud = main.hud
	_check(hud != null, "HUD 未创建")
	if hud == null:
		_report()
		return
	var vp: Vector2 = hud.get_viewport().get_visible_rect().size
	print("UIR_PANEL vp=", vp)
	# ---------- P0-05 层级 ----------
	_check(int(hud.layer) < int(main.ui_layer.layer), "P0-05 HUD 层级必须低于模态层")
	# ---------- P0-04 顶中面板居中 ----------
	await process_frame
	await process_frame
	var rp: Rect2 = hud.res_panel.get_global_rect()
	_check(rp.size.x > 0.0 and rp.size.y > 0.0, "P0-04 资源条尺寸为空")
	_check(absf(rp.get_center().x - vp.x * 0.5) <= 3.0,
		"P0-04 资源条未水平居中（center=%.1f 期望=%.1f）" % [rp.get_center().x, vp.x * 0.5])
	_check(rp.position.x >= -1.0 and rp.end.x <= vp.x + 1.0, "P0-04 资源条超出屏幕：%s" % str(rp))
	var gp: Rect2 = hud.goal_panel.get_global_rect()
	_check(hud.goal_panel.visible, "P0-04 目标卡应可见")
	_check(absf(gp.get_center().x - vp.x * 0.5) <= 3.0,
		"P0-04 目标卡未水平居中（center=%.1f 期望=%.1f）" % [gp.get_center().x, vp.x * 0.5])
	_check(gp.position.x >= -1.0 and gp.end.x <= vp.x + 1.0, "P0-04 目标卡超出屏幕：%s" % str(gp))
	# 目标卡不能压住左上信息卡
	var ip: Rect2 = hud.info_panel.get_global_rect()
	_check(not gp.intersects(ip) or not hud.info_panel.visible, "P0-04 目标卡压住左上信息卡")
	# ---------- 其余浮层在屏内 ----------
	hud.chat_panel.visible = true
	await process_frame
	for nm in ["alert_box", "log_panel", "chat_panel", "fps_label", "minimap"]:
		var c: Control = hud.get(nm)
		if c == null:
			continue
		var r: Rect2 = c.get_global_rect()
		_check(r.position.x >= -2.0 and r.position.y >= -2.0 \
			and r.end.x <= vp.x + 2.0 and r.end.y <= vp.y + 2.0,
			"%s 超出屏幕：%s（viewport %s）" % [nm, str(r), str(vp)])
	# 日志区不能压住底栏
	var lb: Rect2 = hud.bottom_bar.get_global_rect()
	var lg: Rect2 = hud.log_panel.get_global_rect()
	_check(lg.end.y <= lb.position.y + 1.0, "日志面板压住底栏（log.end.y=%.1f bar.top=%.1f）" % [
		lg.end.y, lb.position.y])
	# 小地图不能压住联机频道
	var mm: Rect2 = hud.minimap.get_global_rect()
	var ch: Rect2 = hud.chat_panel.get_global_rect()
	_check(not mm.intersects(ch), "小地图与联机频道重叠")
	hud.chat_panel.visible = false
	# ---------- P0-02 设置滑杆 ----------
	var AppSettings = root.get_node("/root/AppSettings")
	var old_pan: float = float(AppSettings.camera_pan_speed)
	var old_master: float = float(AppSettings.audio_master)
	main.settings_win._refresh_all()
	await process_frame
	var sliders: Array = []
	_collect(main.settings_win, "HSlider", sliders)
	_check(sliders.size() >= 6, "设置窗口滑杆数量不足：%d" % sliders.size())
	if sliders.size() >= 6:
		var s0: HSlider = sliders[0]
		s0.value = 1.5
		_check(absf(float(AppSettings.camera_pan_speed) - 1.5) < 0.01,
			"P0-02 镜头速度滑杆未写回设置（%.2f）" % float(AppSettings.camera_pan_speed))
		var s1: HSlider = sliders[1]
		s1.value = 0.5
		_check(absf(float(AppSettings.audio_master) - 0.5) < 0.01,
			"P0-02 主音量滑杆未写回设置（%.2f）" % float(AppSettings.audio_master))
		# 数值标签同步刷新
		var lbl: Label = _value_label_for(s0)
		_check(lbl != null and str(lbl.text) != "", "P0-02 滑杆数值标签未刷新")
	# 还原设置，避免影响后续用例
	AppSettings.set_pan_speed(old_pan)
	AppSettings.set_master_volume(old_master)
	# ---------- P0-03 右键上下文菜单 ----------
	hud.context.close()
	var w = s.world
	var animal = null
	for e in w.all_of_etype("animal"):
		animal = e
		break
	_check(animal != null, "地图上没有动物，无法测试右键菜单")
	if animal != null:
		var gv = main.game_view
		var sp: Vector2 = gv.get_canvas_transform() * (animal.rpos * 32.0)
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = true
		ev.position = sp
		gv._unhandled_input(ev)
		await process_frame
		_check(hud.context.is_open(), "P0-03 右键点击后菜单未打开")
		_check(gv.get_viewport().is_input_handled(), "P0-03 右键事件未被标记为已处理（会继续穿透并立刻关闭菜单）")
		# 点在面板内部：不能关
		var in_rect: Rect2 = hud.context.panel.get_global_rect()
		var ev_in := InputEventMouseButton.new()
		ev_in.button_index = MOUSE_BUTTON_LEFT
		ev_in.pressed = true
		ev_in.position = in_rect.get_center()
		hud.context._unhandled_input(ev_in)
		_check(hud.context.is_open(), "P0-03 点击面板内部不应关闭菜单")
		# 点在面板外：关闭
		var ev_out := InputEventMouseButton.new()
		ev_out.button_index = MOUSE_BUTTON_LEFT
		ev_out.pressed = true
		ev_out.position = in_rect.position - Vector2(60, 60)
		hud.context._unhandled_input(ev_out)
		_check(not hud.context.is_open(), "P0-03 点击面板外应关闭菜单")
	# ---------- P0-06 科技树 ----------
	var TechTree = load("res://scripts/ui/tech_tree_canvas.gd")
	var tc = TechTree.new()
	root.add_child(tc)
	tc.setup(w)
	await process_frame
	_check(tc.nodes.size() == Defs.RESEARCH.size(),
		"P0-06 科技树节点数应等于科技总数 %d，实为 %d" % [Defs.RESEARCH.size(), tc.nodes.size()])
	var overlaps: Array = tc.rects_overlap()
	_check(overlaps.is_empty(), "P0-06 科技树节点矩形重叠：%s" % str(overlaps))
	var hit_ok := true
	for n in tc.nodes:
		var center: Vector2 = (n.rect as Rect2).get_center()
		if tc._hit(center) != str(n.tech):
			hit_ok = false
			print("UIR_HIT_MISS ", n.tech, " -> ", tc._hit(center))
	_check(hit_ok, "P0-06 每个节点中心都应命中自身")
	tc.queue_free()
	# ---------- P0-07 自动存档不被自毁 ----------
	s.save_game(s.SLOT_AUTO, true)
	var auto_path := "user://saves/colony_auto.json"
	_check(FileAccess.file_exists(auto_path), "P0-07 自动存档未生成")
	var sig_before := _file_sig(auto_path)
	main.saves_win.open_game_mode()
	await process_frame
	main.saves_win._do_load(s.SLOT_AUTO)
	await process_frame
	# 读档会重建 HUD（P1-20），测试必须重新取引用
	hud = main.hud
	var sig_after := _file_sig(auto_path)
	_check(sig_before == sig_after, "P0-07 读取自动存档前把它自己覆盖销毁了")
	main.saves_win.close_win()
	# ---------- P1-18 ESC 层级 ----------
	# 结算画面存在时 ESC 不应再叠一个暂停菜单
	main._on_colony_win()
	await process_frame
	_check(main.over_overlay != null, "P1-18 结算画面未创建")
	main._unhandled_input(_esc_event())
	await process_frame
	_check(main.esc_menu == null, "P1-18 结算画面上不应弹出暂停菜单")
	main._close_overlays()
	await process_frame
	main._unhandled_input(_esc_event())
	await process_frame
	_check(main.esc_menu != null, "P1-18 正常场景 ESC 应打开暂停菜单")
	main._unhandled_input(_esc_event())
	await process_frame
	_check(main.esc_menu == null, "P1-18 再按 ESC 应关闭暂停菜单")
	# HUD 子窗口存在时 ESC 先关窗口
	hud.research_window.toggle()
	for i in 6:
		await process_frame
	_check(hud.research_window.visible, "P1-18 研究窗口未打开")
	main._unhandled_input(_esc_event())
	await create_timer(0.3).timeout
	_check(not hud.research_window.visible, "P1-18 ESC 应先关闭 HUD 子窗口")
	_check(main.esc_menu == null, "P1-18 关闭 HUD 子窗口时不应同时弹出暂停菜单")
	# ---------- P1-19 Intro ----------
	var intro = main.intro
	intro.visible = false
	intro.restart()
	intro._process(2.0)
	_check(intro._t == 0.0, "P1-19 不可见时剧情不应后台播放")
	intro.visible = true
	intro._process(3.0)
	_check(intro._t > 0.0, "P1-19 可见后剧情应开始播放")
	intro._finish()
	var all_visible := true
	for l in intro._paragraphs:
		if is_instance_valid(l) and float((l as CanvasItem).modulate.a) < 1.0:
			all_visible = false
	_check(all_visible, "P1-19 跳过后所有段落应立即全亮")
	intro._process(5.0)
	var still_visible := true
	for l in intro._paragraphs:
		if is_instance_valid(l) and float((l as CanvasItem).modulate.a) < 1.0:
			still_visible = false
	_check(still_visible, "P1-19 跳过后不能被 _process 重置回透明")
	intro.visible = false
	# ---------- Sprint C：键位自定义 ----------
	var old_draft: int = int(AppSettings.key_of("draft"))
	_check(int(AppSettings.key_of("menu")) == KEY_ESCAPE, "C: 菜单键默认 ESC")
	_check(AppSettings.set_key("draft", KEY_T), "C: 改绑征召键应成功")
	_check(int(AppSettings.key_of("draft")) == KEY_T, "C: 改绑后 key_of 应返回新键")
	_check(not AppSettings.set_key("draft", int(AppSettings.key_of("pause"))),
		"C: 与其它动作冲突时必须拒绝")
	_check(int(AppSettings.key_of("draft")) == KEY_T, "C: 冲突被拒绝后键位不变")
	AppSettings.reset_keys()
	_check(int(AppSettings.key_of("draft")) == old_draft, "C: 恢复默认键位生效")
	# ---------- Sprint C：小地图拖动 ----------
	hud.minimap.visible = true
	var mm_size: Vector2 = hud.minimap.size
	var cam_before: Vector2 = main.game_view.camera.position
	# _gui_input 收到的是控件局部坐标
	var drag_ev := InputEventMouseButton.new()
	drag_ev.button_index = MOUSE_BUTTON_LEFT
	drag_ev.pressed = true
	drag_ev.position = Vector2(mm_size.x * 0.8, mm_size.y * 0.8)
	hud.minimap._gui_input(drag_ev)
	await process_frame
	var cam_after: Vector2 = main.game_view.camera.position
	_check(cam_after != cam_before, "C: 小地图单击应移动镜头")
	var drag_move := InputEventMouseMotion.new()
	drag_move.position = Vector2(14, 14)
	hud.minimap._gui_input(drag_move)
	await process_frame
	_check(main.game_view.camera.position != cam_after, "C: 小地图拖动应连续移动镜头")
	var up_ev := InputEventMouseButton.new()
	up_ev.button_index = MOUSE_BUTTON_LEFT
	up_ev.pressed = false
	up_ev.position = Vector2(14, 14)
	hud.minimap._gui_input(up_ev)
	hud.minimap.visible = false
	# ---------- Sprint C：多分辨率布局（SubViewport 真实尺寸，headless 也有效）----------
	var HudScript = load("res://scripts/ui/hud.gd")
	for sz in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080)]:
		var sv := SubViewport.new()
		sv.size = sz
		sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
		root.add_child(sv)
		var hud2 = HudScript.new()
		hud2.main = main
		sv.add_child(hud2)
		for i in 3:
			await process_frame
		var vp2: Vector2 = Vector2(sz)
		var rp2: Rect2 = hud2.res_panel.get_global_rect()
		var gp2: Rect2 = hud2.goal_panel.get_global_rect()
		_check(absf(rp2.get_center().x - vp2.x * 0.5) <= 3.0,
			"C: %s 下资源条未居中（%.1f）" % [str(sz), rp2.get_center().x])
		_check(rp2.position.x >= -1.0 and rp2.end.x <= vp2.x + 1.0,
			"C: %s 下资源条越界 %s" % [str(sz), str(rp2)])
		_check(gp2.position.x >= -1.0 and gp2.end.x <= vp2.x + 1.0,
			"C: %s 下目标卡越界 %s" % [str(sz), str(gp2)])
		var bar2: Rect2 = hud2.bottom_bar.get_global_rect()
		_check(bar2.end.x <= vp2.x + 2.0 and bar2.position.x >= -2.0,
			"C: %s 下底栏越界 %s" % [str(sz), str(bar2)])
		var mm2: Rect2 = hud2.minimap.get_global_rect()
		_check(mm2.end.x <= vp2.x + 2.0 and mm2.position.x >= -2.0,
			"C: %s 下小地图越界 %s" % [str(sz), str(mm2)])
		var lg2: Rect2 = hud2.log_panel.get_global_rect()
		_check(lg2.end.y <= bar2.position.y + 1.0, "C: %s 下日志压住底栏" % str(sz))
		hud2.queue_free()
		sv.queue_free()
		for i in 2:
			await process_frame
	for i in 4:
		await process_frame
	# ---------- Phase 5：世界大地图与抉择弹窗 ----------
	var wm = main.hud.world_map_window
	_check(wm != null, "大地图：窗口未创建")
	if wm != null:
		wm.toggle()
		await process_frame
		await process_frame
		_check(wm.visible, "大地图：打开后应可见")
		_check(wm.node_btns.size() == 5, "大地图：应有 5 个目的地节点（实际 %d）" % wm.node_btns.size())
		_check(wm.lines.size() == 5, "大地图：应有 5 条连线（实际 %d）" % wm.lines.size())
		_check(wm.terrain_rect != null and wm.terrain_rect.texture != null,
			"大地图：应有地形底图")
		# v2.6：动态态势（袭击 + 帝国来信）
		_check(wm.alert_l != null, "大地图：应有态势提示")
		var wr = s.world
		var genr = load("res://scripts/sim/pawn_gen.gd")
		var rr = genr.gen_raider(wr.rng, wr,
			wr.find_nearby_passable(wr.home + Vector2i(6, 0), 3), 0)
		wr.adopt_entity(rr)
		wr.tick()  # 刷新 tick_pawns 缓存，count_faction 才能看到新实体
		var cid9: int = wr.push_choice("imperial", "帝国来信", "测试用帝国抉择。",
			[{"key": "a", "text": "A"}])
		wm.refresh()
		await process_frame
		_check(wm.alert_l.text.contains("袭击"), "大地图：袭击态势应显示")
		_check(wm.alert_l.text.contains("帝国"), "大地图：帝国来信应显示")
		wr.drop_choice(cid9)
		wr.remove_entity(rr)
		wm.refresh()
		await process_frame
		_check(not wm.alert_l.text.contains("帝国"), "大地图：抉择结算后态势应消失")
		var mr: Rect2 = wm.panel.get_global_rect()
		_check(mr.position.x >= -1.0 and mr.end.x <= vp.x + 1.0
			and mr.position.y >= -1.0 and mr.end.y <= vp.y + 1.0,
			"大地图：浮窗越界 %s" % str(mr))
		wm.close_win()
		for i in 3:
			await process_frame
	# 抉择弹窗：主机推入一条待决事件后，HUD 应自动弹出
	var w0 = s.world
	if w0 != null:
		w0.push_choice("test", "测试抉择", "这是一个用于回归测试的抉择。",
			[{"key": "a", "text": "选项 A"}, {"key": "b", "text": "选项 B"}])
		for i in 6:
			await process_frame
		var cd = main.hud.choice_dialog
		_check(cd != null and cd.visible, "抉择：有待决事件时应自动弹窗")
		if cd != null:
			_check(cd.opt_box.get_child_count() == 2, "抉择：选项按钮数量不符（%d）"
				% cd.opt_box.get_child_count())
			cd.dismiss()
		while not w0.pending_choices.is_empty():
			w0.drop_choice(int(w0.pending_choices[0].id))
		for i in 4:
			await process_frame
		_check(w0.pending_choices.is_empty(), "抉择：清理后不应残留待决事件")
		# v2.9：部落请托（派系任务）三选一弹窗
		var F9 = load("res://scripts/sim/factions.gd")
		F9.meet(w0, "tribe")
		F9.add_rel(w0, "tribe", 40.0)
		w0.stats.erase("faction_task_at")
		w0.pending_choices.clear()
		var pushed9: bool = F9.maybe_task(w0)
		for i in 6:
			await process_frame
		var cd9 = main.hud.choice_dialog
		_check(pushed9 and cd9 != null and cd9.visible,
			"v2.9 请托：有待决事件时应自动弹窗")
		if cd9 != null and cd9.visible:
			_check(cd9.opt_box.get_child_count() == 3,
				"v2.9 请托：应显示三个选项（实际 %d）" % cd9.opt_box.get_child_count())
			cd9.dismiss()
		while not w0.pending_choices.is_empty():
			w0.drop_choice(int(w0.pending_choices[0].id))
		for i in 3:
			await process_frame
	# v2.3：公网联机（UPnP）
	var mm0 = main.menu
	_check(mm0 != null and mm0.upnp_check != null and mm0.upnp_status != null,
		"公网：主菜单应有 UPnP 选项与状态行")
	_check(mm0.upnp_copy != null and mm0.upnp_copy.disabled,
		"公网：未映射时复制按钮应禁用")
	_check(mm0.recent_box != null, "地址簿：加入面板应有「最近加入」行")
	_check(mm0.query_btn != null, "查询：加入面板应有「查询服务器」按钮")
	# ---------- Phase 6：人物管理窗口的牢房与俘虏区 ----------
	var cw = main.hud.colonist_window
	cw.toggle()
	for i in 3:
		await process_frame
	_check(cw.prison_box != null and cw.prison_box.get_child_count() > 0,
		"牢房区：人物管理窗口应显示牢房区")
	var w5 = s.world
	var gen5 = load("res://scripts/sim/pawn_gen.gd")
	var rc5: Vector2i = w5.find_nearby_passable(w5.home + Vector2i(-4, 0), 3)
	var rd = gen5.gen_raider(w5.rng, w5, rc5, 0)
	w5.adopt_entity(rd)
	rd.downed = true
	w5.captives[int(rd.id)] = true
	cw.refresh()
	for i in 3:
		await process_frame
	var has_captive := false
	var has_buttons := 0
	for ch2 in cw.prison_box.get_children():
		if ch2 is HBoxContainer:
			has_captive = true
			for bc in ch2.get_children():
				if bc is Button:
					has_buttons += 1
	_check(has_captive, "牢房区：在押俘虏应出现在人物管理窗口")
	_check(has_buttons >= 4, "牢房区：俘虏行应有劝降/放走/审讯/赎金按钮（实际 %d）" % has_buttons)
	w5.captives.erase(int(rd.id))
	w5.remove_entity(rd)
	cw.refresh()
	cw.close_win()
	for i in 2:
		await process_frame
	# ---------- v2.7：危险事件自动弹警报 ----------
	var pop = hud.ui_popups
	pop.hud_ref._log_alert_seq = 100
	var ab0: int = hud.alert_box.get_child_count()
	pop._alert_new_danger([
		{"seq": 101, "t": 0, "txt": "v2.7 测试：越狱警报", "kind": "danger"},
		{"seq": 102, "t": 0, "txt": "v2.7 测试：普通信息", "kind": "info"},
	], 102)
	_check(hud.alert_box.get_child_count() == ab0 + 1,
		"v2.7 危险事件应弹警报且普通信息不弹窗（%d → %d）"
			% [ab0, hud.alert_box.get_child_count()])
	# 真实链路：世界推送 danger 事件后，下一次日志刷新应弹出警报
	var w7 = s.world
	pop.hud_ref._log_alert_seq = -1
	hud._refresh_log()   # 先对齐游标，避免把历史事件当新事件
	var ab1: int = hud.alert_box.get_child_count()
	w7.push_event("v2.7 测试：牢房不封闭，俘虏越狱逃走了！", "danger")
	await create_timer(0.45).timeout
	_check(hud.alert_box.get_child_count() > ab1,
		"v2.7 世界危险事件应经 HUD 刷新弹出警报（%d → %d）"
			% [ab1, hud.alert_box.get_child_count()])
	# ---------- v2.7：牢房区押送/不封闭状态 ----------
	var cw2 = main.hud.colonist_window
	cw2.toggle()
	for i in 3:
		await process_frame
	var w8 = s.world
	# 暂停世界推进：否则看守可能在断言前就把俘虏押到床上（escort_orders 被清空 → 状态变「在押」）
	var prev_speed8: int = int(w8.speed)
	w8.speed = 0
	var bed8 = w8.spawn_building("bed", w8.find_nearby_passable(w8.home + Vector2i(-3, 0), 3), true)
	if bed8 != null:
		w8.prison_beds[int(bed8.id)] = true
		var r8 = load("res://scripts/sim/pawn_gen.gd").gen_raider(w8.rng, w8, bed8.cell, 0)
		w8.adopt_entity(r8)
		r8.downed = true
		r8.cell = bed8.cell
		r8.pos = Vector2(bed8.cell) + Vector2(0.5, 0.5)
		w8.captives[int(r8.id)] = true
		w8.escort_orders[int(r8.id)] = int(bed8.id)
		cw2.refresh()
		for i in 3:
			await process_frame
		var ptext := ""
		for ch3 in cw2.prison_box.get_children():
			if ch3 is Label:
				ptext += str((ch3 as Label).text) + "|"
			elif ch3 is HBoxContainer:
				for cc in ch3.get_children():
					if cc is Label:
						ptext += str((cc as Label).text) + "|"
		_check(ptext.contains("押送中"), "v2.7 牢房区：应显示「押送中」状态")
		_check(ptext.contains("不封闭"), "v2.7 牢房区：应提示牢房不封闭（越狱风险）")
		w8.escort_orders.erase(int(r8.id))
		w8.captives.erase(int(r8.id))
		w8.remove_entity(r8)
		w8.prison_beds.erase(int(bed8.id))
		w8.remove_entity(bed8)
		w8.speed = prev_speed8
		cw2.refresh()
		cw2.close_win()
		for i in 2:
			await process_frame
	# ---------- v2.7：大地图动态态势扩展 ----------
	var wms = load("res://scripts/ui/world_map_window.gd")
	var wm2 = main.hud.world_map_window
	wm2.toggle()
	for i in 3:
		await process_frame
	var ww = s.world
	var H2 = load("res://scripts/sim/health.gd")
	var fire_c: Vector2i = ww.find_nearby_passable(ww.home + Vector2i(2, 2), 2)
	ww.fires[fire_c] = 100
	var pv = ww.entities[int(ww.colonists[0])]
	H2.add_disease(pv, "plague", 1.5)
	var trader2 = load("res://scripts/sim/pawn_gen.gd").gen_trader(ww.rng,
		ww, ww.find_nearby_passable(ww.home + Vector2i(-6, 0), 3))
	ww.adopt_entity(trader2)
	ww.tick()
	var sitv: Dictionary = wms.situation(ww)
	_check(int(sitv.get("fires", 0)) >= 1 and int(sitv.get("plague", 0)) >= 1
		and int(sitv.get("traders", 0)) >= 1,
		"v2.7 大地图：野火/瘟疫/商队态势应被识别")
	_check(not bool(sitv.get("famine", false)), "v2.7 大地图：存粮充足时不应报缺粮")
	wm2.refresh()
	for i in 2:
		await process_frame
	_check(wm2.alert_l.text.contains("野火"), "v2.7 大地图：态势条应显示野火")
	_check(wm2.alert_l.text.contains("瘟疫"), "v2.7 大地图：态势条应显示瘟疫")
	_check(wm2.alert_l.text.contains("商队"), "v2.7 大地图：态势条应显示商队来访")
	_check(wm2.home_alert_l != null and wm2.home_alert_l.visible,
		"v2.7 大地图：营地告急标记应可见")
	_check(str(wm2.home_alert_l.tooltip_text).contains("营地"), "v2.7 大地图：营地告急应有提示文案")
	_check(wm2.node_btns["market"].modulate != Color.WHITE,
		"v2.7 大地图：商队来访应高亮市场节点")
	# v2.9：派系态势（友善部落 / 西班牙 / 请托）
	var Fw = load("res://scripts/sim/factions.gd")
	Fw.meet(ww, "tribe")
	Fw.add_rel(ww, "tribe", 30.0)
	Fw.meet(ww, "spanish")
	var task_cid: int = ww.push_choice("faction_task", "部落请托", "测试用请托。",
		[{"key": "grain", "text": "送粮"}])
	wm2.refresh()
	for i in 2:
		await process_frame
	_check(wm2.alert_l.text.contains("部落请托"), "v2.9 大地图：请托态势应显示")
	_check(wm2.alert_l.text.contains("部落友善"), "v2.9 大地图：友善部落态势应显示")
	_check(wm2.alert_l.text.contains("西班牙"), "v2.9 大地图：西班牙接触态势应显示")
	_check(wm2.node_btns["serpent"].modulate != Color.WHITE,
		"v2.9 大地图：请托/友善应高亮羽蛇节点")
	ww.drop_choice(task_cid)
	wm2.refresh()
	# 清理
	ww.fires.clear()
	pv.diseases.clear()
	ww.remove_entity(trader2)
	wm2.refresh()
	for i in 2:
		await process_frame
	_check(not wm2.home_alert_l.visible, "v2.7 大地图：告警解除后营地标记应隐藏")
	wm2.close_win()
	for i in 2:
		await process_frame
	# ---------- v2.10：押送队列 / 办节庆按钮 / 动态标记图层 ----------
	var cw3 = main.hud.colonist_window
	var w9 = s.world
	var prev_speed9: int = int(w9.speed)
	w9.speed = 0
	cw3.toggle()
	for i in 3:
		await process_frame
	var r9 = load("res://scripts/sim/pawn_gen.gd").gen_raider(w9.rng, w9,
		w9.find_nearby_passable(w9.home + Vector2i(4, 3), 3), 0)
	w9.adopt_entity(r9)
	r9.downed = true
	w9.escort_orders[int(r9.id)] = 0   # 只为展示队列（床 id 无效，不会真的派工）
	cw3.refresh()
	for i in 2:
		await process_frame
	var qtext := ""
	for ch4 in cw3.prison_box.get_children():
		if ch4 is Label:
			qtext += str((ch4 as Label).text) + "|"
	_check(qtext.contains("押送队列") and qtext.contains(str(r9.pname)),
		"v2.10 牢房区：应列出押送队列中的俘虏")
	_check(qtext.contains("囚车"), "v2.10 牢房区：应提示建囚车可一次押多人")
	w9.escort_orders.erase(int(r9.id))
	w9.remove_entity(r9)
	cw3.refresh()
	cw3.close_win()
	main.hud._rebuild_design_grid()
	var dg: VBoxContainer = main.hud.design_popup.get_node("DesignGrid")
	var has_fest := false
	for b in dg.get_children():
		if b is Button and str((b as Button).text).contains("办节庆"):
			has_fest = true
	_check(has_fest, "v2.10 指令：应提供「办节庆」按钮")
	wm2.toggle()
	for i in 3:
		await process_frame
	var anim0: float = wm2.anim_t
	await create_timer(0.12).timeout
	_check(wm2.marker_layer != null and wm2.anim_t > anim0,
		"v2.10 大地图：动态标记图层应随时间推进")
	wm2.close_win()
	w9.speed = prev_speed9
	_report()

func _report() -> void:
	if fails.is_empty():
		print("UI_REGRESS_OK 通过 %d 项检查" % checks)
		quit(0)
	else:
		for msg in fails:
			print("UI_REGRESS_FAIL ", msg)
		print("UI_REGRESS_FAIL 共 %d/%d 项失败" % [fails.size(), checks])
		quit(1)

func _watchdog() -> void:
	await create_timer(90.0).timeout
	print("UI_REGRESS_FAIL 超时（90s）")
	quit(1)

func _esc_event() -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.pressed = true
	return e

func _file_sig(p: String) -> String:
	if not FileAccess.file_exists(p):
		return "<missing>"
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return "<unreadable>"
	var txt := f.get_as_text()
	f.close()
	return "%d:%d" % [txt.length(), hash(txt)]

## 递归收集 HUD 下所有 HSlider
func _collect(node: Node, cls: String, out: Array) -> void:
	for c in node.get_children():
		if c is HSlider:
			out.append(c)
		_collect(c, cls, out)

func hud_root() -> Node:
	return hud.get_child(0)

## 滑杆右边的数值标签：父 HBox 的最后子节点
func _value_label_for(s: HSlider) -> Label:
	var par := s.get_parent()
	if par == null:
		return null
	for c in par.get_children():
		if c is Label and c != s:
			return c
	return null
