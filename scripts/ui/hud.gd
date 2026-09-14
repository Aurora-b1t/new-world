extends CanvasLayer
## 全中文HUD：信息卡(左) / 警报(右上) / 殖民者列表+建造菜单(底) / 时间(右下)
## + 选中人物浮动菜单 / 右键上下文菜单 / 悬停提示 / 交易窗口 / 帮助浮层。

const TU := preload("res://scripts/ui/theme_util.gd")
const PawnMenu := preload("res://scripts/ui/pawn_menu.gd")
const ContextMenu := preload("res://scripts/ui/context_menu.gd")
const Tooltip := preload("res://scripts/ui/tooltip.gd")
const TradeWindow := preload("res://scripts/ui/trade_window.gd")
const HelpOverlay := preload("res://scripts/ui/help_overlay.gd")

var main
var info_panel: PanelContainer
var info_box: VBoxContainer
var colonist_box: HBoxContainer
var alert_box: VBoxContainer
var clock_label: Label
var weather_label: Label
var speed_label: Label
var pri_panel: PanelContainer = null
var pri_grid: GridContainer = null
var chat_panel: PanelContainer = null
var chat_log: VBoxContainer = null
var chat_edit: LineEdit = null
var players_label: Label
var build_popup: PopupPanel
var zone_popup: PopupPanel
var design_popup: PopupPanel
var col_btns := {}
var pawn_menu = null
var context = null
var tooltip = null
var trade_win = null
var help_overlay = null
var _info_timer := 0.0
var _alerts := []
var pri_single := 0

func _ready() -> void:
	layer = 12
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_info(root)
	_build_alerts(root)
	_build_bar(root)
	_build_popups(root)
	_build_pri(root)
	_build_chat(root)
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
	help_overlay = HelpOverlay.new()
	help_overlay.hud = self
	root.add_child(help_overlay)
	Session.alert.connect(_on_alert)
	Session.chat_msg.connect(_on_chat)

func _gv():
	if main != null and is_instance_valid(main.game_view):
		return main.game_view
	return null

# ---------------------------------------------------------------- 左上信息卡
func _build_info(root: Control) -> void:
	info_panel = PanelContainer.new()
	info_panel.position = Vector2(12, 12)
	info_panel.custom_minimum_size = Vector2(300, 0)
	info_panel.visible = false
	root.add_child(info_panel)
	info_box = VBoxContainer.new()
	info_box.add_theme_constant_override("separation", 4)
	info_panel.add_child(info_box)

func _build_alerts(root: Control) -> void:
	alert_box = VBoxContainer.new()
	alert_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	alert_box.position = Vector2(-400, 12)
	alert_box.custom_minimum_size = Vector2(388, 0)
	alert_box.alignment = BoxContainer.ALIGNMENT_END
	alert_box.add_theme_constant_override("separation", 4)
	root.add_child(alert_box)

# ---------------------------------------------------------------- 底栏
func _build_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -60
	var sb := StyleBoxFlat.new()
	sb.bg_color = TU.COL_BG
	sb.border_color = TU.COL_ACCENT_DARK
	sb.border_width_top = 1
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	bar.add_theme_stylebox_override("panel", sb)
	root.add_child(bar)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	bar.add_child(h)
	colonist_box = HBoxContainer.new()
	colonist_box.add_theme_constant_override("separation", 4)
	h.add_child(colonist_box)
	var mid := Control.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(mid)
	var menus := HBoxContainer.new()
	menus.add_theme_constant_override("separation", 6)
	h.add_child(menus)
	var b_btn := TU.btn("建造 ▾", func() -> void: pass)
	b_btn.pressed.connect(func() -> void: _toggle_popup(build_popup, b_btn))
	menus.add_child(b_btn)
	var z_btn := TU.btn("区域 ▾", func() -> void: pass)
	z_btn.pressed.connect(func() -> void: _toggle_popup(zone_popup, z_btn))
	menus.add_child(z_btn)
	var d_btn := TU.btn("指令 ▾", func() -> void: pass)
	d_btn.pressed.connect(func() -> void: _toggle_popup(design_popup, d_btn))
	menus.add_child(d_btn)
	menus.add_child(TU.btn("？", func() -> void: help_overlay.toggle(), Vector2(34, 0)))
	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	h.add_child(right)
	players_label = TU.label("", 13, TU.COL_TEXT_DIM)
	right.add_child(players_label)
	if Net.active:
		right.add_child(TU.btn("聊天", func() -> void: _toggle_chat()))
	clock_label = TU.label("第1天 08:00", 16, TU.COL_ACCENT)
	right.add_child(clock_label)
	weather_label = TU.label("", 14)
	right.add_child(weather_label)
	speed_label = TU.label("▶", 16)
	right.add_child(speed_label)
	for s in [["⏸", 0], ["▶", 1], ["▶▶", 2], ["▶▶▶", 3]]:
		var sp: int = s[1]
		right.add_child(TU.btn(str(s[0]), func() -> void:
			Session.request_command({"op": "speed", "v": sp}), Vector2(48, 0)))

# ---------------------------------------------------------------- 弹窗
func _build_popups(root: Control) -> void:
	build_popup = _make_popup(root)
	var bg := GridContainer.new()
	bg.columns = 3
	bg.add_theme_constant_override("h_separation", 8)
	bg.add_theme_constant_override("v_separation", 8)
	build_popup.add_child(bg)
	for def in Defs.BUILD_MENU:
		bg.add_child(_build_btn(def))
	bg.add_child(TU.btn("取消蓝图", func() -> void:
		_cancel_blueprints(), Vector2(96, 40)))
	zone_popup = _make_popup(root)
	var zg := VBoxContainer.new()
	zg.add_theme_constant_override("separation", 5)
	zone_popup.add_child(zg)
	zg.add_child(TU.btn("储物区（拖画）", func() -> void: _enter_mode(2), Vector2(160, 0)))
	var fcrop := HBoxContainer.new()
	fcrop.add_theme_constant_override("separation", 5)
	zg.add_child(fcrop)
	fcrop.add_child(TU.btn("农田·玉米", func() -> void: _enter_farm("corn")))
	fcrop.add_child(TU.btn("农田·木薯", func() -> void: _enter_farm("cassava")))
	zg.add_child(TU.btn("清除储物区(拖画)", func() -> void: _enter_mode(8), Vector2(170, 0)))
	zg.add_child(TU.btn("清除农田区(拖画)", func() -> void: _enter_mode(8), Vector2(170, 0)))
	design_popup = _make_popup(root)
	var dg := VBoxContainer.new()
	dg.add_theme_constant_override("separation", 5)
	design_popup.add_child(dg)
	dg.add_child(TU.btn("🪓 伐木（拖画）", func() -> void: _enter_mode(4)))
	dg.add_child(TU.btn("⛏ 采石（拖画）", func() -> void: _enter_mode(5)))
	dg.add_child(TU.btn("🏹 标记狩猎（点击动物）", func() -> void: _enter_mode(6)))
	dg.add_child(TU.btn("🛠 拆除建筑（点击）", func() -> void: _enter_mode(7)))
	dg.add_child(TU.btn("✖ 取消标记（拖画）", func() -> void: _enter_mode(8)))

func _make_popup(root: Control) -> PopupPanel:
	var p := PopupPanel.new()
	p.popup_window = true
	root.add_child(p)
	return p

func _toggle_popup(p: PopupPanel, anchor: Control) -> void:
	for x in [build_popup, zone_popup, design_popup]:
		if x != p:
			x.hide()
	if p.visible:
		p.hide()
		return
	var ar := anchor.get_global_rect()
	var size := p.get_contents_minimum_size() + Vector2(24, 24)
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var pos := Vector2(ar.position.x, ar.position.y - size.y - 8)
	pos.x = clampf(pos.x, 4, vp.x - size.x - 4)
	pos.y = maxf(pos.y, 4)
	p.popup(Rect2i(Vector2i(pos), Vector2i(10, 10)))

func _build_btn(def: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(96, 84)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	b.add_child(v)
	var at := AtlasTexture.new()
	at.atlas = load("res://assets/sprites/atlas.png")
	at.region = _sprite_region(Defs.SPRITE_OF_BUILDING[def])
	var tex := TextureRect.new()
	tex.texture = at
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.custom_minimum_size = Vector2(40, 40)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(tex)
	var l := TU.label(Defs.BUILDINGS[def].name, 13)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(l)
	var cost := []
	for k in Defs.BUILDINGS[def].cost:
		cost.append("%s%d" % [Defs.ITEMS[k].name, Defs.BUILDINGS[def].cost[k]])
	var cl := TU.label("、".join(cost), 11, TU.COL_TEXT_DIM)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cl)
	b.pressed.connect(func() -> void:
		_gv().enter_mode(1, def)
		build_popup.hide())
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
	build_popup.hide()

func _toggle_chat() -> void:
	chat_panel.visible = not chat_panel.visible
	if chat_panel.visible:
		chat_edit.grab_focus()

func close_menus() -> void:
	if context != null:
		context.close()
	build_popup.hide()
	zone_popup.hide()
	design_popup.hide()

func open_context(target, screen_pos: Vector2) -> void:
	context.open(target, screen_pos)

func open_trade(merchant_id: int) -> void:
	trade_win.open(merchant_id)

# ---------------------------------------------------------------- 优先级面板
func toggle_priority() -> void:
	pri_single = 0
	if pri_panel.visible:
		pri_panel.visible = false
		return
	_rebuild_priority()
	pri_panel.visible = true

func open_priority_for(pid: int) -> void:
	pri_single = pid
	_rebuild_priority()
	pri_panel.visible = true

func _build_pri(root: Control) -> void:
	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wrap)
	pri_panel = PanelContainer.new()
	pri_panel.visible = false
	wrap.add_child(pri_panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	pri_panel.add_child(pv)
	pri_grid = GridContainer.new()
	pri_grid.columns = 7
	pri_grid.add_theme_constant_override("h_separation", 6)
	pri_grid.add_theme_constant_override("v_separation", 6)
	pv.add_child(pri_grid)
	pv.add_child(TU.btn("关闭", func() -> void: pri_panel.visible = false, Vector2(120, 32)))

func _rebuild_priority() -> void:
	var w = Session.world
	if w == null or pri_grid == null:
		return
	for c in pri_grid.get_children():
		pri_grid.remove_child(c)
		c.free()
	var title := TU.label("工作优先级（1最先 · 4最后）", 17, TU.COL_ACCENT)
	pri_grid.add_child(title)
	pri_grid.add_child(TU.label("", 1))
	pri_grid.add_child(TU.label("", 1))
	pri_grid.add_child(TU.label("", 1))
	pri_grid.add_child(TU.label("", 1))
	pri_grid.add_child(TU.label("", 1))
	pri_grid.add_child(TU.label("", 1))
	pri_grid.add_child(TU.label("殖民者", 13, TU.COL_TEXT_DIM))
	for work in Defs.WORKS:
		pri_grid.add_child(TU.label(Defs.WORK_NAMES[work], 13, TU.COL_TEXT_DIM))
	for pid in w.colonists:
		if pri_single != 0 and int(pid) != pri_single:
			continue
		var p = w.entities.get(pid)
		if p == null or p.dead:
			continue
		pri_grid.add_child(TU.label(("★" if p.governor else "") + str(p.pname), 13))
		for work in Defs.WORKS:
			var pw: int = int(p.priorities.get(work, 2))
			var wk: String = work
			var pid2: int = pid
			var b := TU.btn(str(pw), func() -> void:
				var nv: int = int(p.priorities.get(wk, 2)) % 4 + 1
				Session.request_command({"op": "pri", "pawn": pid2, "work": wk, "v": nv})
				_rebuild_priority(), Vector2(44, 28))
			if pw == 1:
				b.add_theme_color_override("font_color", TU.COL_ACCENT)
			pri_grid.add_child(b)

# ---------------------------------------------------------------- 聊天
func _build_chat(root: Control) -> void:
	chat_panel = PanelContainer.new()
	chat_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	chat_panel.position = Vector2(-430, -320)
	chat_panel.custom_minimum_size = Vector2(410, 240)
	chat_panel.visible = false
	root.add_child(chat_panel)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	chat_panel.add_child(cv)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cv.add_child(scroll)
	chat_log = VBoxContainer.new()
	chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_log.add_theme_constant_override("separation", 2)
	scroll.add_child(chat_log)
	chat_edit = LineEdit.new()
	chat_edit.placeholder_text = "回车发送消息……"
	chat_edit.text_submitted.connect(func(t: String) -> void:
		if t.strip_edges() != "":
			Net.send_chat(t.strip_edges())
		chat_edit.clear())
	cv.add_child(chat_edit)

# ---------------------------------------------------------------- 每帧
func _process(delta: float) -> void:
	var w = Session.world
	if w == null:
		return
	_info_timer -= delta
	clock_label.text = "第%d天 %s" % [w.day(), w.clock_text()]
	weather_label.text = "🌧 雨" if w.weather == "rain" else ""
	speed_label.text = ["⏸ 已暂停", "▶ 1x", "▶▶ 2x", "▶▶▶ 3x"][w.speed]
	speed_label.add_theme_color_override("font_color", TU.COL_DANGER if w.speed == 0 else TU.COL_OK)
	if Net.active:
		var names: Array = []
		for n in Net.players.values():
			names.append(str(n))
		players_label.text = "在线%d人" % names.size()
	if _info_timer <= 0.0:
		_info_timer = 0.2
		_refresh_info()
		_refresh_colonists()
	if pawn_menu != null:
		pawn_menu.refresh()
	if tooltip != null:
		tooltip.refresh()
	var now := Time.get_ticks_msec()
	var i := _alerts.size() - 1
	while i >= 0:
		if now - int(_alerts[i].born) > 8000:
			_alerts[i].label.queue_free()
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
		return
	var e = gv.selected_entity()
	if e == null or (e.etype == "item" and str(e.item_id).begins_with("_")):
		info_panel.visible = false
		return
	info_panel.visible = true
	for c in info_box.get_children():
		info_box.remove_child(c)
		c.free()
	match e.etype:
		"pawn":
			_info_pawn(e)
		"animal":
			_info_animal(e)
		"bld":
			_info_bld(e)
		"item":
			_info_item(e)

func _info_multi(cols: Array) -> void:
	for c in info_box.get_children():
		info_box.remove_child(c)
		c.free()
	info_box.add_child(TU.label("已选中 %d 人" % cols.size(), 19, TU.COL_ACCENT))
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
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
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

func _bar(pct: float, col: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.min_value = 0
	b.max_value = 1
	b.value = clampf(pct, 0, 1)
	b.show_percentage = false
	b.custom_minimum_size = Vector2(180, 10)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.04)
	sb.set_corner_radius_all(2)
	b.add_theme_stylebox_override("background", sb)
	var sb2: StyleBoxFlat = sb.duplicate()
	sb2.bg_color = col
	b.add_theme_stylebox_override("fill", sb2)
	return b

func _info_pawn(p) -> void:
	var title: String = ("★ 总督 " if p.governor else "") + str(p.pname)
	info_box.add_child(TU.label(title, 19, TU.COL_ACCENT))
	info_box.add_child(TU.label("%s · %d岁 · 生命 %d/%d" % [
		"男" if p.gender == "m" else "女", p.age, int(ceil(p.hp)), int(p.max_hp)], 13))
	info_box.add_child(TU.label("饥饿", 12, TU.COL_TEXT_DIM))
	info_box.add_child(_bar(p.hunger / 100.0, Color(0.85, 0.65, 0.25)))
	info_box.add_child(TU.label("精力", 12, TU.COL_TEXT_DIM))
	info_box.add_child(_bar(p.sleep / 100.0, Color(0.35, 0.6, 0.85)))
	var mood_col := Color(0.4, 0.8, 0.4) if p.mood >= 55 else (Color(0.9, 0.75, 0.25) if p.mood >= 30 else Color(0.9, 0.3, 0.25))
	info_box.add_child(TU.label("心情 %d%s" % [int(p.mood), "（精神崩溃中！）" if p.breaking else ""], 12, TU.COL_TEXT_DIM))
	info_box.add_child(_bar(p.mood / 100.0, mood_col))
	var buffs_txt: Array = []
	for b in p.mood_buffs:
		buffs_txt.append("%s%+d" % [str(b.txt), int(b.val)])
	if not buffs_txt.is_empty():
		info_box.add_child(TU.label(" ".join(buffs_txt.slice(0, 4)), 11, TU.COL_TEXT_DIM))
	var status := str(p.job_label) if str(p.job_label) != "" else "空闲"
	if p.downed:
		status = "倒地！（等待救援）"
	elif p.breaking:
		status = "精神崩溃中"
	elif p.sleeping:
		status = "睡觉中"
	info_box.add_child(TU.label("状态：" + status + ("（征召中）" if p.drafted else ""), 13))
	if p.weapon != "":
		info_box.add_child(TU.label("武器：" + Defs.ITEMS[p.weapon].name, 13))
	if not p.carried.is_empty():
		info_box.add_child(TU.label("搬运：%s×%d" % [Defs.ITEMS[p.carried[0]].name, int(p.carried[1])], 13, TU.COL_TEXT_DIM))
	var tr_txt := "特性：无"
	if not p.traits.is_empty():
		var parts: Array = []
		for t in p.traits:
			parts.append(Defs.TRAITS[t].name)
		tr_txt = "特性：" + "、".join(parts)
	info_box.add_child(TU.label(tr_txt, 12, TU.COL_OK))
	var sk: Array = []
	for s in Defs.SKILLS:
		sk.append("%s%d" % [Defs.SKILL_NAMES[s], p.skill(s)])
	info_box.add_child(TU.label(" ".join(sk), 12, TU.COL_TEXT_DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	info_box.add_child(row)
	row.add_child(TU.btn("征召" if not p.drafted else "解除", func() -> void:
		Session.request_command({"op": "draft", "ids": [int(p.id)], "on": not p.drafted}), Vector2(58, 28)))
	row.add_child(TU.btn("停止", func() -> void:
		Session.request_command({"op": "stop", "ids": [int(p.id)]}), Vector2(52, 28)))
	row.add_child(TU.btn("优先级", func() -> void:
		open_priority_for(int(p.id)), Vector2(64, 28)))

func _info_animal(a) -> void:
	info_box.add_child(TU.label(str(Defs.ANIMALS[a.species].name), 19, TU.COL_ACCENT))
	info_box.add_child(TU.label("生命 %d/%d" % [int(ceil(a.hp)), int(a.max_hp)], 13))
	info_box.add_child(_bar(a.hp / a.max_hp, Color(0.75, 0.4, 0.3)))
	var temper: String = {"flee": "温顺", "retaliate": "易怒", "predator": "猛兽"}[a.temper]
	info_box.add_child(TU.label("性情：" + temper + "（右键可标记狩猎）", 13))

func _info_bld(b) -> void:
	var def: Dictionary = Defs.BUILDINGS[b.def_id]
	if b.state == "bp":
		info_box.add_child(TU.label(str(def.name) + "（蓝图）", 19, TU.COL_ACCENT))
		var need: Array = []
		for k in def.cost:
			var have: int = int(b.delivered.get(k, 0))
			need.append("%s %d/%d" % [Defs.ITEMS[k].name, have, int(def.cost[k])])
		info_box.add_child(TU.label("材料：" + "，".join(need), 13))
		info_box.add_child(TU.label("等待材料与施工（右键可取消）", 12, TU.COL_TEXT_DIM))
	else:
		info_box.add_child(TU.label(str(def.name), 19, TU.COL_ACCENT))
		info_box.add_child(TU.label("耐久 %d/%d" % [int(b.hp), int(def.hp)], 13))
		info_box.add_child(_bar(b.hp / float(def.hp), Color(0.6, 0.7, 0.5)))
		if b.inv.size() > 0:
			var parts: Array = []
			for k in b.inv:
				if int(b.inv[k]) > 0:
					parts.append("%s×%d" % [Defs.ITEMS[k].name, int(b.inv[k])])
			info_box.add_child(TU.label("内存：" + "，".join(parts), 12, TU.COL_TEXT_DIM))

func _info_item(e) -> void:
	var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
	info_box.add_child(TU.label(str(def.get("name", e.item_id)), 19, TU.COL_ACCENT))
	info_box.add_child(TU.label("数量 %d" % int(e.count), 13))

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
			b.custom_minimum_size = Vector2(92, 54)
			b.pressed.connect(func() -> void:
				if gv != null:
					gv.selection = [pid]
					gv.center_on(p.cell)
					gv.hud_refresh_selection())
			colonist_box.add_child(b)
			var v := VBoxContainer.new()
			v.set_anchors_preset(Control.PRESET_FULL_RECT)
			v.alignment = BoxContainer.ALIGNMENT_CENTER
			v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_theme_constant_override("separation", 1)
			b.add_child(v)
			var nm := TU.label(str(p.pname), 12)
			nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(nm)
			var st := Label.new()
			st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			st.add_theme_font_size_override("font_size", 11)
			st.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(st)
			var bars := HBoxContainer.new()
			bars.alignment = BoxContainer.ALIGNMENT_CENTER
			bars.add_theme_constant_override("separation", 2)
			bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(bars)
			var hp := ProgressBar.new()
			hp.min_value = 0
			hp.max_value = 1
			hp.show_percentage = false
			hp.custom_minimum_size = Vector2(40, 5)
			hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bars.add_child(hp)
			var mood := ProgressBar.new()
			mood.min_value = 0
			mood.max_value = 1
			mood.show_percentage = false
			mood.custom_minimum_size = Vector2(40, 5)
			mood.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bars.add_child(mood)
			col_btns[pid] = {"btn": b, "st": st, "hp": hp, "mood": mood, "nm": nm}
		var ui = col_btns[pid]
		var status := str(p.job_label) if str(p.job_label) != "" else "空闲"
		if p.downed:
			status = "倒地！"
		elif p.breaking:
			status = "崩溃！"
		elif p.sleeping:
			status = "睡觉中"
		elif p.drafted:
			status = "征召中"
		(ui.st as Label).text = status
		(ui.hp as ProgressBar).value = clampf(p.hp / p.max_hp, 0, 1)
		(ui.mood as ProgressBar).value = clampf(p.mood / 100.0, 0, 1)
		(ui.nm as Label).text = ("★" if p.governor else "") + str(p.pname)
		(ui.btn as Button).button_pressed = gv != null and gv.selection.has(pid)
	for pid in col_btns.keys():
		if not seen.has(pid):
			(col_btns[pid].btn as Button).queue_free()
			col_btns.erase(pid)

func on_selection_changed() -> void:
	_info_timer = 0.0

# ---------------------------------------------------------------- 警报与聊天
func _on_alert(text: String, kind: String) -> void:
	var col := TU.COL_TEXT
	if kind == "danger":
		col = TU.COL_DANGER
	var l := TU.label(text, 14, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(388, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.06, 0.88)
	sb.border_color = TU.COL_ACCENT_DARK if kind != "danger" else TU.COL_DANGER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(l)
	alert_box.add_child(p)
	_alerts.append({"label": p, "born": Time.get_ticks_msec()})

func _on_chat(sender: String, text: String) -> void:
	chat_log.add_child(TU.label("%s：%s" % [sender, text], 13))
	if chat_log.get_child_count() > 60:
		chat_log.get_child(0).queue_free()
