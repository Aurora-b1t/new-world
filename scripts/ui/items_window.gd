extends "res://scripts/ui/ui_window.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 物资窗口：全殖民地物资总账（地面散落 / 建筑库存 / 合计），
## 按数量排序、支持名称过滤，并给出储物区概况与食物储备天数。


const CAT_NAMES := {
	"mat": "材料", "food": "食物", "meal": "熟食", "weapon": "武器",
	"medicine": "药品", "luxury": "贵重", "corpse": "尸体", "apparel": "服饰",
}

var hud
var summary_rtl: RichTextLabel
var filter_edit: LineEdit
var scroll: ScrollContainer
var list_box: VBoxContainer
var _sig := ""

func _ready() -> void:
	super()
	set_title("物资总账")
	summary_rtl = RichTextLabel.new()
	summary_rtl.bbcode_enabled = true
	summary_rtl.fit_content = true
	summary_rtl.scroll_active = false
	summary_rtl.custom_minimum_size = Vector2(580, 22)
	content.add_child(summary_rtl)
	filter_edit = LineEdit.new()
	filter_edit.placeholder_text = "筛选物资名称……"
	filter_edit.clear_button_enabled = true
	filter_edit.text_changed.connect(func(_t: String) -> void: _sig = "")
	content.add_child(filter_edit)
	# 表头
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 8)
	content.add_child(head_row)
	for col in [["物资", 130], ["类别", 56], ["散落", 66], ["库存", 66], ["合计", 66]]:
		var l := TU.label(str(col[0]), 12, TU.COL_ACCENT)
		l.custom_minimum_size = Vector2(col[1], 0)
		head_row.add_child(l)
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(580, 400)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	list_box = TU.vbox(3)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_box)

func toggle() -> void:
	if visible:
		close_win()
		return
	var vp := get_viewport_rect().size
	_default_pos = Vector2(clampf(vp.x * 0.5 - 320.0, 20.0, maxf(20.0, vp.x - 640.0)), 64.0)
	_sig = ""
	super()
	refresh()

func refresh() -> void:
	if not visible:
		return
	var w = Session.world
	if w == null:
		close_win()
		return
	# 汇总：地面散落 + 建筑库存
	var ground := {}
	var binv := {}
	for cell_map in w.item_index.values():
		for e in cell_map.values():
			if str(e.item_id).begins_with("_"):
				continue
			ground[e.item_id] = int(ground.get(e.item_id, 0)) + int(e.count)
	for e in w.entities.values():
		if e.etype != "bld":
			continue
		for k in e.inv:
			if int(e.inv[k]) > 0:
				binv[k] = int(binv.get(k, 0)) + int(e.inv[k])
	var ids: Array = []
	for k in ground:
		ids.append(k)
	for k in binv:
		if not ground.has(k):
			ids.append(k)
	var ftxt: String = filter_edit.text.strip_edges()
	var rows: Array = []
	for k in ids:
		if not Defs.ITEMS.has(str(k)):
			continue
		if ftxt != "" and not str(Defs.ITEMS[k].name).contains(ftxt):
			continue
		rows.append(str(k))
	rows.sort_custom(func(a, b) -> bool:
		var ta: int = int(ground.get(a, 0)) + int(binv.get(a, 0))
		var tb: int = int(ground.get(b, 0)) + int(binv.get(b, 0))
		if ta != tb:
			return ta > tb
		return str(a) < str(b))
	var sig := str(ground) + "|" + str(binv) + "|" + ftxt
	if sig != _sig:
		_sig = sig
		_rebuild(w, rows, ground, binv)
	_update_summary(w, rows, ground, binv)

func _rebuild(w, rows: Array, ground: Dictionary, binv: Dictionary) -> void:
	for c in list_box.get_children():
		list_box.remove_child(c)
		c.queue_free()
	if rows.is_empty():
		list_box.add_child(TU.label("（暂无记录到的物资）", 12, TU.COL_TEXT_DIM))
		return
	var zebra := true
	for k in rows:
		var def: Dictionary = Defs.ITEMS[k]
		var g: int = int(ground.get(k, 0))
		var b: int = int(binv.get(k, 0))
		var row := PanelContainer.new()
		row.add_theme_constant_override("separation", 0)
		var rs := StyleBoxFlat.new()
		rs.bg_color = Color(1, 1, 1, 0.035) if zebra else Color(0, 0, 0, 0)
		rs.content_margin_left = 4
		rs.content_margin_right = 4
		rs.content_margin_top = 2
		rs.content_margin_bottom = 2
		rs.set_corner_radius_all(TU.R_CHIP)
		row.add_theme_stylebox_override("panel", rs)
		zebra = not zebra
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		row.add_child(h)
		var nm := TU.label(str(def.name), 13)
		nm.custom_minimum_size = Vector2(130, 0)
		nm.tooltip_text = str(def.get("desc", ""))
		h.add_child(nm)
		var cat := TU.label(str(CAT_NAMES.get(def.get("cat", ""), "其他")), 11, TU.COL_TEXT_DIM)
		cat.custom_minimum_size = Vector2(56, 0)
		h.add_child(cat)
		for val in [g, b, g + b]:
			var l := TU.label(str(val), 12,
					TU.COL_TEXT if val != 0 else Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.55))
			l.custom_minimum_size = Vector2(66, 0)
			h.add_child(l)
		list_box.add_child(row)

func _update_summary(w, rows: Array, ground: Dictionary, binv: Dictionary) -> void:
	# 储物区概况
	var used := 0
	for c in w.stock_zones:
		if w.item_index.has(c) and not w.item_index[c].is_empty():
			used += 1
	# 食物储备（按营养换算成殖民者·天数：每人每天约140点）
	# P2：必须按「全部库存」统计——旧实现用筛选后的 rows，输入筛选词会把食物天数一起改掉。
	var nutrition := 0.0
	var all_ids := {}
	for k in ground:
		all_ids[str(k)] = true
	for k in binv:
		all_ids[str(k)] = true
	for k in all_ids:
		if not Defs.ITEMS.has(str(k)):
			continue
		var def: Dictionary = Defs.ITEMS[k]
		var n: float = float(def.get("nutrition", 0.0))
		if n <= 0.0 or str(def.get("cat", "")) in ["waste", "corpse"]:
			continue
		var total: int = int(ground.get(k, 0)) + int(binv.get(k, 0))
		nutrition += n * float(total)
	var days := 0.0
	if w.colonists.size() > 0:
		days = nutrition / (140.0 * float(w.colonists.size()))
	var days_txt := "∞" if days > 9.0 else ("%.1f 天" % days)
	var days_col := "#9d9580"
	if days < 1.0:
		days_col = "#e6604c"
	elif days < 3.0:
		days_col = "#eab847"
	summary_rtl.text = "储物区 %d 格（已用 %d） ｜ 记录物资 %d 种 ｜ 食物储备约 [color=%s]%s[/color]" % [
		w.stock_zones.size(), used, rows.size(), days_col, days_txt]
