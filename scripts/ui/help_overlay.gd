extends Control
## 帮助浮层：操作说明与生存要点（H 键或 ？ 按钮打开）。

const TU := preload("res://scripts/ui/theme_util.gd")

const HELP_TEXT := """【基础操作】
• WASD / 方向键 / 中键拖拽 —— 移动镜头；滚轮缩放
• 左键点击 / 拖拽框选 —— 选中殖民者
• 选中后人物旁出现操作菜单（征召 / 停止 / 优先级 / 装备）
• 右键点击目标 —— 上下文菜单（攻击 / 狩猎 / 交易 / 拆除……）
• 征召中：右键地面=移动，右键敌人=攻击
• 空格 暂停 | 1/2/3 变速 | H 帮助 | ESC 菜单

【生存要点】
• 划定储物区与农田，保证食物循环（狩猎→屠宰→烹饪）
• 袭击会越来越强，尽早用木墙+木门围出营地
• 倒地的殖民者会被有「医疗」优先级的队友抬回床上
• 受伤的殖民者消耗草药得到治疗——采集野外的草药丛
• 心情低落会精神崩溃：吃炖菜、睡床铺、打胜仗都能提振士气
• 部落商人偶尔到访，可用兽皮/黄金换取物资"""

var hud

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			visible = false)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var t := TU.label("—— 新世界：操作与生存指南 ——", 20, TU.COL_ACCENT)
	v.add_child(t)
	var body := TU.label(HELP_TEXT, 14)
	v.add_child(body)
	v.add_child(TU.btn("知道了", func() -> void: visible = false, Vector2(160, 36)))
	visible = false

func toggle() -> void:
	if not visible:
		var vp: Vector2 = get_viewport().get_visible_rect().size
		size = vp
		get_child(0).size = vp
		get_child(1).size = vp
	visible = not visible
