extends Control
## 开场剧情：逐段淡入的叙事文字 + 可随时跳过。

signal proceed

const TU := preload("res://scripts/ui/theme_util.gd")

const STORY := """公元1527年，西印度群岛。

奉王室之命寻找新航道的远征队，
在一场飓风后彻底迷失了方向。

总督带领麾下最后的士兵与平民，
在无边的密林中跋涉了四十七天。

罗盘失灵，海图作废，补给见底。
当密林终于豁然开朗——
他们发现自己站在大陆的腹地：
这里没有海岸线，没有港口，
只有雨林、野兽，和陌生的注视。

归途无望。国王的舰队不会来。
想要活下去，只有一条路：

在这片陌生的土地上，
建立一座属于西班牙的殖民地。"""

var _paragraphs: Array = []
var _t := 0.0
var _done := false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.052, 0.07, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# 顶部卷首
	var head := VBoxContainer.new()
	head.set_anchors_preset(Control.PRESET_CENTER_TOP)
	head.offset_top = 66
	head.add_theme_constant_override("separation", 2)
	add_child(head)
	var k1 := TU.label("— 失 落 的 远 征 —", 15, TU.COL_ACCENT)
	k1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(k1)
	# 正文（逐段淡入）
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 60
	add_child(center)
	var box := TU.vbox(14)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)
	var paras: Array = STORY.split("\n\n", false)
	for para in paras:
		var l := TU.label(str(para), 17, TU.COL_TEXT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.modulate = Color(1, 1, 1, 0)
		box.add_child(l)
		_paragraphs.append(l)
	# 底部按钮
	var foot := VBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	foot.offset_top = -120
	foot.add_theme_constant_override("separation", 4)
	add_child(foot)
	var btn := TU.primary_btn("—— 挑选幸存者 ——", func() -> void: proceed.emit(), Vector2(280, 48))
	var wrap := CenterContainer.new()
	wrap.add_child(btn)
	foot.add_child(wrap)
	_paragraphs.append(btn)
	# 跳过
	var skip := TU.icon_btn("跳过 ▸", func() -> void: _finish(), Vector2(74, 30), "跳过剧情")
	skip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	skip.offset_left = -96
	skip.offset_top = 18
	add_child(skip)

func _process(delta: float) -> void:
	_t += delta
	var delay := 1.0
	var interval := 1.1
	var i := 0
	for node in _paragraphs:
		var a: float = clampf((_t - delay - float(i) * interval) / 0.9, 0.0, 1.0)
		(node as CanvasItem).modulate.a = a
		i += 1
	if not _done and _t > delay + float(_paragraphs.size()) * interval + 0.4:
		_done = true

func _finish() -> void:
	_done = true
	for node in _paragraphs:
		(node as CanvasItem).modulate.a = 1.0
