extends "res://scripts/ui/ui_window.gd"
## 存档管理窗口：多槽位存档列表（快捷保存 + 6 个手动槽 + 自动存档）。
## mode = "menu"：读取 / 删除；mode = "game"：存入 / 读取 / 删除。
## 删除采用两步确认（点一下变「确认删除」，3 秒内再点才真删）。


var mode := "menu"
var rows_box: VBoxContainer
var _pending_del := {}    # slot -> 时间戳（两步删除确认）

func _ready() -> void:
	super()
	set_title("存档管理")
	content.custom_minimum_size = Vector2(560, 0)
	rows_box = TU.vbox(6)
	content.add_child(rows_box)

func open_menu_mode() -> void:
	mode = "menu"
	var vp := get_viewport_rect().size
	_default_pos = Vector2((vp.x - 580.0) * 0.5, 195.0)
	open_win()

func open_game_mode() -> void:
	mode = "game"
	var vp := get_viewport_rect().size
	_default_pos = Vector2((vp.x - 580.0) * 0.5, 195.0)
	open_win()

func open_win(pos := Vector2(-1, -1)) -> void:
	_rebuild()
	super()

func close_win() -> void:
	_pending_del.clear()
	super()

func _slot_label(slot: String) -> String:
	match slot:
		Session.SLOT_AUTO:
			return "自动存档"
		Session.SLOT_QUICK:
			return "快捷保存"
		_:
			return "存档 " + slot.substr(4)

func _meta_text(meta: Dictionary) -> String:
	if meta.is_empty():
		return ""
	var parts: Array = []
	if meta.has("day"):
		parts.append("第%d天" % int(meta.day))
		if meta.has("clock"):
			parts.append(str(meta.clock))
	if meta.has("colonists"):
		parts.append("%d 名殖民者" % int(meta.colonists))
	if meta.has("research"):
		parts.append("研究 %d 项" % int(meta.research))
	if bool(meta.get("multiplayer", false)):
		parts.append("联机")
	return " ｜ ".join(parts)

func _time_text(meta: Dictionary) -> String:
	if meta.has("saved_at") and str(meta.saved_at) != "":
		var t := str(meta.saved_at).replace("T", " ")
		return "存于 " + t
	if bool(meta.get("legacy", false)):
		return "旧版存档"
	return ""

# ---------------------------------------------------------------- 列表
func _rebuild() -> void:
	for c in rows_box.get_children():
		rows_box.remove_child(c)
		c.queue_free()
	var can_save: bool = Session.world != null and Session.world.is_authority
	for entry in Session.list_saves():
		rows_box.add_child(_slot_row(entry.slot, entry.meta, can_save))
	if mode == "game" and not can_save:
		var hint := TU.label("（联机副总督无法存档——存档由总督负责）", 12, TU.COL_TEXT_DIM)
		rows_box.add_child(hint)

func _slot_row(slot: String, meta: Dictionary, can_save: bool) -> Control:
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = TU.COL_CARD
	sb.border_color = TU.COL_BORDER if meta.is_empty() else TU.COL_ACCENT_DARK
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(TU.R_BTN)
	sb.content_margin_left = 12
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", sb)
	var h := TU.hbox(10)
	card.add_child(h)
	# 左侧：槽位名 + 信息
	var left := TU.vbox(2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	var row1 := TU.hbox(8)
	left.add_child(row1)
	var nm_col: Color = TU.COL_TEXT if meta.is_empty() else TU.COL_ACCENT
	var nm := TU.label(_slot_label(slot), 14, nm_col)
	row1.add_child(nm)
	var mtxt := _meta_text(meta)
	if mtxt != "":
		row1.add_child(TU.label(mtxt, 12, TU.COL_TEXT_DIM))
	var ttxt := _time_text(meta)
	if ttxt != "":
		left.add_child(TU.label(ttxt, 11, TU.COL_TEXT_DIM))
	if meta.is_empty():
		left.add_child(TU.label("—— 空槽位 ——", 11, Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.6)))
	# 右侧：操作按钮
	var btns := TU.hbox(6)
	btns.alignment = BoxContainer.ALIGNMENT_END
	h.add_child(btns)
	if mode == "game" and can_save:
		var sb2 := TU.btn("存入", func() -> void:
			Session.save_game(slot, false)
			_rebuild(), Vector2(62, 30))
		btns.add_child(sb2)
	if not meta.is_empty():
		btns.add_child(TU.primary_btn("读取", func() -> void:
			_do_load(slot), Vector2(62, 30)))
	btns.add_child(_del_btn(slot, meta))
	return card

func _del_btn(slot: String, meta: Dictionary) -> Button:
	var b := TU.btn("删除", func() -> void: pass, Vector2(58, 30))
	b.pressed.connect(_on_del.bind(slot, meta, b))
	return b

func _on_del(slot: String, meta: Dictionary, b: Button) -> void:
	if meta.is_empty():
		return
	var now := Time.get_ticks_msec()
	if not _pending_del.has(slot) or now - int(_pending_del[slot]) > 3000:
		_pending_del[slot] = now
		b.text = "确认？"
		b.add_theme_color_override("font_color", TU.COL_DANGER)
		return
	_pending_del.erase(slot)
	Session.delete_save(slot)
	_rebuild()

func _do_load(slot: String) -> void:
	var w = Session.world
	if w != null:
		# P1-16：联机副总督在本地读档会把自己变成 is_authority=true 的独立世界，仍连着服务器
		if not w.is_authority:
			Session.alert.emit("联机副总督无法读取存档——请由总督读取。", "danger")
			return
		# P0-07：读「自动存档」前先写自动存档会立刻覆盖掉要读的那份存档，永久毁档
		if slot != Session.SLOT_AUTO:
			Session.save_game(Session.SLOT_AUTO, true)
	if Session.load_game(slot):
		close_win()
	else:
		var l := TU.label("读取失败：存档已损坏。", 12, TU.COL_DANGER)
		rows_box.add_child(l)
