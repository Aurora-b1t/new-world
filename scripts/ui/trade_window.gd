extends Control
## 部落商人交易窗口。

const TU := preload("res://scripts/ui/theme_util.gd")

const OFFERS := [
	{"give": "hide", "give_n": 5, "get": "meal", "get_n": 4},
	{"give": "hide", "give_n": 8, "get": "herbs", "get_n": 6},
	{"give": "corn", "give_n": 10, "get": "hide", "get_n": 3},
	{"give": "gold", "give_n": 4, "get": "arquebus", "get_n": 1},
]

var hud
var panel: PanelContainer
var rows_box: VBoxContainer
var merchant_id := 0
var dim: ColorRect = null
var center: CenterContainer = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			visible = false)
	add_child(dim)
	center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(430, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var t := TU.label("—— 部落商人的货物 ——", 20, TU.COL_ACCENT)
	v.add_child(t)
	var tip := TU.label("用殖民地的物资以物易物。商人停留一天后离开。", 12, TU.COL_TEXT_DIM)
	v.add_child(tip)
	rows_box = VBoxContainer.new()
	rows_box.add_theme_constant_override("separation", 5)
	v.add_child(rows_box)
	v.add_child(TU.btn("告辞", func() -> void: visible = false, Vector2(0, 34)))
	visible = false

func open(p_merchant_id: int) -> void:
	merchant_id = p_merchant_id
	var vp: Vector2 = get_viewport().get_visible_rect().size
	size = vp
	dim.size = vp
	center.size = vp
	_rebuild_rows()
	visible = true

func _rebuild_rows() -> void:
	var w = Session.world
	if w == null:
		return
	for c in rows_box.get_children():
		c.queue_free()
	for offer in OFFERS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		rows_box.add_child(row)
		var desc: String = "%s×%d  →  %s×%d" % [
			Defs.ITEMS[offer.give].name, int(offer.give_n),
			Defs.ITEMS[offer.get].name, int(offer.get_n)]
		var have: int = w.count_item(str(offer.give))
		var lbl := TU.label("%s   （现有 %d）" % [desc, have], 14)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var can: bool = have >= int(offer.give_n)
		var oid := merchant_id
		var o: Dictionary = offer
		var b := TU.btn("兑换", func() -> void:
			Session.request_command({"op": "trade", "merchant": oid, "give": o.give,
				"give_n": int(o.give_n), "get": o.get, "get_n": int(o.get_n)})
			_rebuild_rows(), Vector2(80, 30))
		b.disabled = not can
		row.add_child(b)
