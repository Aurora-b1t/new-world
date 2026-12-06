extends Control

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 部落商人交易窗口（居中模态 + 开合动画）。

const TU := preload("res://scripts/ui/theme_util.gd")
const Factions := preload("res://scripts/sim/factions.gd")

const OFFERS := [
	{"give": "hide", "give_n": 5, "get": "meal", "get_n": 4},
	{"give": "hide", "give_n": 8, "get": "herbs", "get_n": 6},
	{"give": "corn", "give_n": 10, "get": "hide", "get_n": 3},
	{"give": "gold", "give_n": 4, "get": "arquebus", "get_n": 1},
	{"give": "tobacco", "give_n": 6, "get": "meal", "get_n": 6},
	{"give": "tobacco", "give_n": 10, "get": "gold", "get_n": 2},
]

var hud
var rows_box: VBoxContainer
var merchant_id := 0
var dim: ColorRect = null
var center: CenterContainer = null
var card: PanelContainer = null
var title_l: Label = null
var rel_l: Label = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			close())
	add_child(dim)
	center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	card = PanelContainer.new()
	card.custom_minimum_size = Vector2(470, 0)
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT_DARK, TU.R_PANEL, 20)
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var v := TU.vbox(8)
	card.add_child(v)
	var head := TU.hbox(8)
	v.add_child(head)
	var t := TU.title("—— 商人的货物 ——", 19)
	title_l = t
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(TU.icon_btn("✕", func() -> void: close(), Vector2(30, 28), "关闭"))
	var tip := TU.label("用殖民地的物资以物易物。商人停留一天后离开。关系越好，要价越便宜。", 12, TU.COL_TEXT_DIM)
	v.add_child(tip)
	rel_l = TU.label("", 12, TU.COL_TEXT_DIM)
	v.add_child(rel_l)
	rows_box = TU.vbox(6)
	v.add_child(rows_box)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(foot)
	foot.add_child(TU.btn("告辞", func() -> void: close(), Vector2(120, 36)))
	visible = false

func open(p_merchant_id: int) -> void:
	merchant_id = p_merchant_id
	var w0 = Session.world
	var m0 = w0.entities.get(merchant_id) if w0 != null else null
	if m0 != null and title_l != null:
		title_l.text = "—— %s的货物 ——" % str(m0.title)
	if m0 != null and rel_l != null and str(m0.faction_id) != "":
		var rv: float = Factions.rel(w0, str(m0.faction_id))
		rel_l.text = "与%s的关系：%s（%.0f）" % [Factions.name_of(str(m0.faction_id)),
			Factions.status(rv), rv]
		rel_l.add_theme_color_override("font_color", Factions.status_color(rv))
	var vp: Vector2 = get_viewport().get_visible_rect().size
	size = vp
	dim.size = vp
	center.size = vp
	_rebuild_rows()
	TU.appear(card, 0.18, Vector2(0, 14))
	visible = true

func close() -> void:
	# 必须淡出并隐藏整个窗口（含全屏遮罩 dim）：只隐藏内部卡片会让 dim
	# 继续拦截鼠标，导致关闭交易窗后地图无法点击、Tooltip 永久消失。
	if not visible:
		return
	TU.vanish(card, 0.13)
	TU.vanish(self, 0.13, func() -> void:
		visible = false
		modulate = Color.WHITE)

func _rebuild_rows() -> void:
	var w = Session.world
	if w == null:
		return
	for c in rows_box.get_children():
		rows_box.remove_child(c)
		c.queue_free()
	var m = w.entities.get(merchant_id)
	var offers: Array = OFFERS
	if m != null and not m.trade_offers.is_empty():
		offers = m.trade_offers
	for offer in offers:
		rows_box.add_child(_offer_row(offer, w))

func _offer_row(offer: Dictionary, w) -> Control:
	var row := PanelContainer.new()
	var rs := StyleBoxFlat.new()
	rs.bg_color = Color(0.135, 0.155, 0.112, 0.9)
	rs.set_corner_radius_all(TU.R_BTN)
	rs.content_margin_left = 12
	rs.content_margin_right = 10
	rs.content_margin_top = 7
	rs.content_margin_bottom = 7
	row.add_theme_stylebox_override("panel", rs)
	var h := TU.hbox(10)
	row.add_child(h)
	var give_have: int = w.count_item(str(offer.give))
	var give_col: Color = TU.COL_TEXT if give_have >= int(offer.give_n) else TU.COL_DANGER
	var desc := RichTextLabel.new()
	desc.bbcode_enabled = true
	desc.fit_content = true
	desc.scroll_active = false
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.custom_minimum_size = Vector2(240, 24)
	desc.text = "[color=%s]%s ×%d[/color]  →  [color=#e8c878]%s ×%d[/color]" % [
		give_col.to_html(false), Defs.ITEMS[offer.give].name, int(offer.give_n),
		Defs.ITEMS[offer.get].name, int(offer.get_n)]
	h.add_child(desc)
	var have_l := TU.label("（现有 %d）" % give_have, 11, TU.COL_TEXT_DIM)
	have_l.custom_minimum_size = Vector2(64, 0)
	have_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(have_l)
	var can: bool = give_have >= int(offer.give_n)
	var oid := merchant_id
	var o: Dictionary = offer
	var b := TU.primary_btn("兑换", func() -> void:
		Session.request_command({"op": "trade", "merchant": oid, "give": o.give,
			"give_n": int(o.give_n), "get": o.get, "get_n": int(o.get_n)})
		_rebuild_rows(), Vector2(78, 30))
	b.disabled = not can
	h.add_child(b)
	return row
