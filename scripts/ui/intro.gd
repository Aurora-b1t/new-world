extends Control
## 开场剧情：逐段淡入的叙事文字 + 可随时跳过。
## P1-19：布局改为全宽居中容器（避免标题右偏 / 末段与按钮裁切出屏底）；
##         _process 不再在不可见时后台偷跑，也不会在跳过后把透明度重置回 0。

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
var _play_btn: Button = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.052, 0.07, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# 顶部卷首：全宽 HBox 居中（直接给 CENTER_TOP 控件写 offset 会从屏幕中线开始铺，标题会右偏）
	var head_wrap := HBoxContainer.new()
	head_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	head_wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	head_wrap.offset_top = 30.0
	head_wrap.offset_bottom = 58.0
	head_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(head_wrap)
	head_wrap.add_child(TU.label("— 失 落 的 远 征 —", 15, TU.COL_ACCENT))
	# 正文（逐段淡入）：全屏 VBox 垂直居中，上下各留边距
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_top = 80.0
	box.offset_bottom = -110.0
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 9)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var paras: Array = STORY.split("\n\n", false)
	for para in paras:
		var l := TU.label(str(para), 15, TU.COL_TEXT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.modulate = Color(1, 1, 1, 0)
		box.add_child(l)
		_paragraphs.append(l)
	# 底部按钮：全宽 HBox 居中，固定在底部安全边距内
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_top = -92.0
	foot.offset_bottom = -36.0
	add_child(foot)
	_play_btn = TU.primary_btn("—— 挑选幸存者 ——", func() -> void: proceed.emit(), Vector2(280, 46))
	foot.add_child(_play_btn)
	# 跳过
	var skip := TU.icon_btn("跳过 ▸", func() -> void: _finish(), Vector2(74, 30), "跳过剧情")
	skip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	skip.offset_left = -96
	skip.offset_right = -22
	skip.offset_top = 18
	skip.offset_bottom = 48
	add_child(skip)

## 每次进入开场都从头播放（从主菜单返回后剧情应重新演）
func restart() -> void:
	_t = 0.0
	_done = false
	for node in _paragraphs:
		if node != null and is_instance_valid(node):
			(node as CanvasItem).modulate.a = 0.0

func _process(delta: float) -> void:
	# 不可见时不后台偷跑（否则在主菜单停留 >10 秒，剧情已经播完了）
	if not visible or _done:
		return
	_t += delta
	var delay := 1.0
	var interval := 1.1
	var i := 0
	for node in _paragraphs:
		var a: float = clampf((_t - delay - float(i) * interval) / 0.9, 0.0, 1.0)
		if node != null and is_instance_valid(node):
			(node as CanvasItem).modulate.a = a
		i += 1
	if _t > delay + float(_paragraphs.size()) * interval + 0.4:
		_done = true

func _finish() -> void:
	_done = true
	for node in _paragraphs:
		if node != null and is_instance_valid(node):
			(node as CanvasItem).modulate.a = 1.0
