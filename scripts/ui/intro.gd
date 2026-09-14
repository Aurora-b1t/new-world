extends Control
## 开场剧情文字。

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

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.08, 0.055)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 26)
	center.add_child(box)
	var text := TU.label(STORY, 19, TU.COL_TEXT)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(text)
	var btn := TU.btn("—— 挑选幸存者 ——", func() -> void: proceed.emit(), Vector2(280, 46))
	var wrap := CenterContainer.new()
	wrap.add_child(btn)
	box.add_child(wrap)
