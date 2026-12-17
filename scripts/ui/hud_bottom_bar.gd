extends RefCounted

## 底栏、建造/区域/指令弹层与殖民者卡片。
## 持有 HUD 引用 hud_ref；hud.gd 保留同名薄委托，调用点无需改动。

const Defs := preload("res://scripts/data/defs.gd")
const TU := preload("res://scripts/ui/theme_util.gd")

var hud_ref = null

func _init(hud) -> void:
	hud_ref = hud

func _build_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	hud_ref.bottom_bar = bar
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
	hud_ref.colonist_box = HBoxContainer.new()
	hud_ref.colonist_box.add_theme_constant_override("separation", 5)
	hud_ref.colonist_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col_scroll.add_child(hud_ref.colonist_box)
	var menus := TU.hbox(6)
	menus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(menus)
	menus.add_child(TU.btn("人物", func() -> void: hud_ref.colonist_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("物资", func() -> void: hud_ref.items_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("研究", func() -> void: hud_ref.research_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("外交", func() -> void: hud_ref.faction_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("远征", func() -> void: hud_ref.world_map_window.toggle(), Vector2(60, 34)))
	menus.add_child(TU.btn("统计", func() -> void: hud_ref.stats_window.toggle(), Vector2(60, 34)))
	hud_ref._build_anchor = TU.btn("建造 ▾", func() -> void: _toggle_popup(hud_ref.build_popup, hud_ref._build_anchor), Vector2(72, 34))
	menus.add_child(hud_ref._build_anchor)
	hud_ref._zone_anchor = TU.btn("区域 ▾", func() -> void: _toggle_popup(hud_ref.zone_popup, hud_ref._zone_anchor), Vector2(72, 34))
	menus.add_child(hud_ref._zone_anchor)
	hud_ref._design_anchor = TU.btn("指令 ▾", func() -> void: _toggle_popup(hud_ref.design_popup, hud_ref._design_anchor), Vector2(72, 34))
	menus.add_child(hud_ref._design_anchor)
	menus.add_child(TU.icon_btn("？", func() -> void: hud_ref.help_overlay.toggle(), Vector2(36, 34), "帮助 (H)"))
	# 避难开关：袭击/野火时把非战斗平民限制在安全区
	hud_ref._shelter_btn = TU.btn("🛡 避难", func() -> void:
		var w0 = Session.world
		if w0 != null:
			Session.request_command({"op": "shelter", "on": not w0.shelter}), Vector2(78, 34))
	hud_ref._shelter_btn.toggle_mode = true
	menus.add_child(hud_ref._shelter_btn)
	var right := TU.hbox(8)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(right)
	hud_ref.players_label = TU.label("", 13, TU.COL_TEXT_DIM)
	right.add_child(hud_ref.players_label)
	if Net.active:
		right.add_child(TU.btn("聊天", func() -> void: hud_ref._toggle_chat(), Vector2(52, 34)))
	hud_ref.clock_label = TU.title("第1天 08:00", 15)
	right.add_child(hud_ref.clock_label)
	hud_ref.weather_label = TU.label("", 14)
	right.add_child(hud_ref.weather_label)
	hud_ref.season_label = TU.label("", 14)
	right.add_child(hud_ref.season_label)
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
		hud_ref.speed_btns.append(b)

func _build_mode_banner(root: Control) -> void:
	# 全宽 HBox 居中容器：内容宽度变化时始终水平居中，不被屏幕裁切
	var wrap := HBoxContainer.new()
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	wrap.offset_top = 174.0
	wrap.offset_bottom = 214.0
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wrap)
	hud_ref.mode_banner = PanelContainer.new()
	hud_ref.mode_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := TU._panel_style(Color(0.10, 0.12, 0.088, 0.9), TU.COL_ACCENT_DARK, TU.R_CHIP, 8)
	hud_ref.mode_banner.add_theme_stylebox_override("panel", sb)
	wrap.add_child(hud_ref.mode_banner)
	hud_ref.mode_label = TU.label("", 13, TU.COL_ACCENT)
	hud_ref.mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_ref.mode_banner.add_child(hud_ref.mode_label)
	hud_ref.mode_banner.visible = false

func _make_popover() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT_DARK, TU.R_PANEL, 16)
	sb.border_color = Color(TU.COL_ACCENT.r, TU.COL_ACCENT.g, TU.COL_ACCENT.b, 0.7)
	p.add_theme_stylebox_override("panel", sb)
	p.visible = false
	return p

func _build_popups(root: Control) -> void:
	# 建造菜单：按钮网格包进 ScrollContainer 限高滚动，「取消蓝图」固定底部
	hud_ref.build_popup = _make_popover()
	root.add_child(hud_ref.build_popup)
	var vb := TU.vbox(8)
	hud_ref.build_popup.add_child(vb)
	hud_ref.build_scroll = ScrollContainer.new()
	hud_ref.build_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(hud_ref.build_scroll)
	hud_ref.build_grid = GridContainer.new()
	hud_ref.build_grid.name = "BuildGrid"
	hud_ref.build_grid.columns = 3
	hud_ref.build_grid.add_theme_constant_override("h_separation", 8)
	hud_ref.build_grid.add_theme_constant_override("v_separation", 8)
	hud_ref.build_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_ref.build_scroll.add_child(hud_ref.build_grid)
	var brow := HBoxContainer.new()
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(brow)
	brow.add_child(TU.btn("✖ 取消全部蓝图", func() -> void:
		_cancel_blueprints(), Vector2(150, 34)))
	# 区域
	hud_ref.zone_popup = _make_popover()
	root.add_child(hud_ref.zone_popup)
	var zg := TU.vbox(5)
	zg.name = "ZoneGrid"
	hud_ref.zone_popup.add_child(zg)
	# 指令
	hud_ref.design_popup = _make_popover()
	root.add_child(hud_ref.design_popup)
	var dg := TU.vbox(5)
	dg.name = "DesignGrid"
	hud_ref.design_popup.add_child(dg)

func _rebuild_build_grid() -> void:
	for c in hud_ref.build_grid.get_children():
		hud_ref.build_grid.remove_child(c)
		c.queue_free()
	for def in Defs.BUILD_MENU:
		hud_ref.build_grid.add_child(_build_btn(str(def)))
	# 网格限高：内容不满 560px 时贴合内容，超出则滚动
	var need: Vector2 = hud_ref.build_grid.get_combined_minimum_size()
	hud_ref.build_scroll.custom_minimum_size = Vector2(need.x, minf(560.0, need.y))

func _rebuild_zone_grid() -> void:
	var zg: VBoxContainer = hud_ref.zone_popup.get_node("ZoneGrid")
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

func _rebuild_design_grid() -> void:
	var dg: VBoxContainer = hud_ref.design_popup.get_node("DesignGrid")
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
	dg.add_child(TU.btn("🎉 办节庆（炖菜×8）", func() -> void:
		Session.request_command({"op": "ceremony"}), Vector2(190, 0)))
	dg.add_child(TU.btn("✖ 取消标记（拖画）", func() -> void: _enter_mode(8), Vector2(190, 0)))

func _toggle_popup(p: PanelContainer, anchor: Control) -> void:
	for x in [hud_ref.build_popup, hud_ref.zone_popup, hud_ref.design_popup]:
		if x != p:
			x.visible = false
	if p.visible:
		p.visible = false
		return
	if p == hud_ref.build_popup:
		_rebuild_build_grid()
	elif p == hud_ref.zone_popup:
		_rebuild_zone_grid()
	elif p == hud_ref.design_popup:
		_rebuild_design_grid()
	# 摆到锚点按钮上方（浮出动画）
	if anchor == null:
		var vp0 = hud_ref.get_viewport().get_visible_rect().size
		p.position = Vector2(vp0.x * 0.5 - 160.0, 220.0)
	else:
		var ar := anchor.get_global_rect()
		var size := p.get_combined_minimum_size() + Vector2(24, 24)
		var vp: Vector2 = hud_ref.get_viewport().get_visible_rect().size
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
	var key := str(Defs.SPRITE_OF_BUILDING[def])
	var gv_btn = hud_ref._gv()
	var at := AtlasTexture.new()
	if gv_btn != null:
		# Phase 6：建筑图标同样支持外部像素覆盖
		var bfr: Dictionary = gv_btn.sprite_frame(key)
		at.atlas = bfr.tex
		at.region = bfr.region
	else:
		at.atlas = load("res://assets/sprites/atlas.png")
		at.region = _sprite_region(key)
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
		hud_ref._gv().enter_mode(1, def)
		hud_ref.build_popup.visible = false)
	var sfx = TU._sfx()
	if sfx != null:
		b.pressed.connect(func() -> void: sfx.play("click"))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b

func _sprite_region(nm: String) -> Rect2:
	var gv = hud_ref._gv()
	if gv != null and gv.atlas_map.has(nm):
		return gv.atlas_map[nm]
	return Rect2(0, 0, 32, 32)

func _enter_mode(m: int) -> void:
	var gv = hud_ref._gv()
	if gv != null:
		gv.enter_mode(m)
	hud_ref.close_menus()

func _enter_farm(crop: String) -> void:
	var gv = hud_ref._gv()
	if gv != null:
		gv.enter_mode(3, crop)
	hud_ref.close_menus()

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
	hud_ref.build_popup.visible = false

func _refresh_colonists() -> void:
	var w = Session.world
	if w == null:
		return
	var gv = hud_ref._gv()
	var seen := {}
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null:
			continue
		seen[pid] = true
		if not hud_ref.col_btns.has(pid):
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
			hud_ref.colonist_box.add_child(b)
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
			hud_ref.col_btns[pid] = {"btn": b, "st": st, "hp": hp, "mood": mood, "nm": nm}
		var ui = hud_ref.col_btns[pid]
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
	for pid in hud_ref.col_btns.keys():
		if not seen.has(pid):
			(hud_ref.col_btns[pid].btn as Button).queue_free()
			hud_ref.col_btns.erase(pid)

func _on_colonist_btn(pid: int) -> void:
	var w = Session.world
	var gv = hud_ref._gv()
	if w == null or gv == null:
		return
	var p = w.entities.get(pid)
	if p == null:
		return
	gv.selection = [pid]
	gv.center_on(p.cell)
	gv.hud_refresh_selection()
