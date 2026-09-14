extends Control
## 主菜单：单人开局 / 创建联机 / 加入联机 / 继续 / 退出。

signal start_intro
signal start_load
signal quit_game

const TU := preload("res://scripts/ui/theme_util.gd")

var host_panel: PanelContainer
var join_panel: PanelContainer
var join_status: Label
var host_status: Label
var ip_edit: LineEdit
var port_edit: LineEdit
var join_port_edit: LineEdit
var name_edit: LineEdit

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.10, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# 背景装饰：暗色丛林剪影
	var deco := MenuDeco.new()
	deco.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(deco)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.custom_minimum_size = Vector2(430, 0)
	center.add_child(box)
	var title := TU.label("新 世 界", 52, TU.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := TU.label("失落的远征 · 殖民地模拟", 18, TU.COL_TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	box.add_child(HSeparator.new())
	box.add_child(TU.btn("单人新开局", func() -> void: _single_start(), Vector2(0, 44)))
	box.add_child(TU.btn("创建联机房间（总督）", func() -> void: _toggle_host(), Vector2(0, 44)))
	box.add_child(TU.btn("加入联机（副总督）", func() -> void: _toggle_join(), Vector2(0, 44)))
	box.add_child(TU.btn("继续上次游戏", func() -> void: _continue(), Vector2(0, 44)))
	box.add_child(TU.btn("退出游戏", func() -> void: quit_game.emit(), Vector2(0, 44)))
	var tip := TU.label("与朋友共治同一殖民地：一人创建房间，其余人输入IP加入。\n最多支持1名总督与3名副总督同时在线。", 12, TU.COL_TEXT_DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tip)
	# 建房面板
	host_panel = _make_panel()
	box.add_child(host_panel)
	var hb := VBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	host_panel.add_child(hb)
	hb.add_child(TU.label("—— 创建房间 ——", 15, TU.COL_ACCENT))
	var row1 := HBoxContainer.new()
	hb.add_child(row1)
	row1.add_child(TU.label("端口："))
	var port := LineEdit.new()
	port.text = str(Net.DEFAULT_PORT)
	port.custom_minimum_size = Vector2(110, 0)
	row1.add_child(port)
	port_edit = port
	host_status = TU.label("", 13, TU.COL_TEXT_DIM)
	hb.add_child(host_status)
	hb.add_child(TU.btn("创建房间并开始新开局", func() -> void: _do_host(), Vector2(0, 38)))
	host_panel.visible = false
	# 加入面板
	join_panel = _make_panel()
	box.add_child(join_panel)
	var jb := VBoxContainer.new()
	jb.add_theme_constant_override("separation", 6)
	join_panel.add_child(jb)
	jb.add_child(TU.label("—— 加入房间 ——", 15, TU.COL_ACCENT))
	var row2 := HBoxContainer.new()
	jb.add_child(row2)
	row2.add_child(TU.label("主机IP："))
	var ip := LineEdit.new()
	ip.text = "192.168.1.100"
	ip.custom_minimum_size = Vector2(180, 0)
	row2.add_child(ip)
	ip_edit = ip
	var row3 := HBoxContainer.new()
	jb.add_child(row3)
	row3.add_child(TU.label("端口："))
	var jp := LineEdit.new()
	jp.text = str(Net.DEFAULT_PORT)
	jp.custom_minimum_size = Vector2(110, 0)
	row3.add_child(jp)
	join_port_edit = jp
	row3.add_child(TU.label("  昵称："))
	var ne := LineEdit.new()
	ne.text = "副总督"
	ne.custom_minimum_size = Vector2(110, 0)
	row3.add_child(ne)
	name_edit = ne
	join_status = TU.label("", 13, TU.COL_TEXT_DIM)
	jb.add_child(join_status)
	jb.add_child(TU.btn("连接", func() -> void: _do_join(), Vector2(0, 38)))
	join_panel.visible = false
	# 信号
	Net.join_ok.connect(_on_join_ok)
	Net.join_fail.connect(_on_join_fail)

func _make_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = TU.COL_BG
	sb.border_color = TU.COL_ACCENT_DARK
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	return p

func _single_start() -> void:
	if Net.active:
		Net.leave()
	Session.candidates = Session.gen_candidates(8)
	start_intro.emit()

func _toggle_host() -> void:
	join_panel.visible = false
	host_panel.visible = not host_panel.visible
	host_status.text = "本机IP：" + "\n              ".join(_local_ips())

func _toggle_join() -> void:
	host_panel.visible = false
	join_panel.visible = not join_panel.visible
	join_status.text = ""

func _do_host() -> void:
	var p := int(port_edit.text) if port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	var err := Net.host_game(p)
	if err != OK:
		host_status.text = "创建失败（端口被占用？）"
		host_status.add_theme_color_override("font_color", TU.COL_DANGER)
		return
	host_status.text = "房间已创建，等待副总督加入……"
	Session.candidates = Session.gen_candidates(8)
	start_intro.emit()

func _do_join() -> void:
	var ip := ip_edit.text.strip_edges()
	var port := int(join_port_edit.text) if join_port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	join_status.text = "连接中……"
	Net.join_game(ip, port, name_edit.text)

func _on_join_ok() -> void:
	join_status.text = ""

func _on_join_fail(reason: String) -> void:
	join_status.text = reason
	join_status.add_theme_color_override("font_color", TU.COL_DANGER)

func _continue() -> void:
	if Net.active:
		Net.leave()
	if Session.load_game():
		start_load.emit()

func _local_ips() -> Array:
	var out: Array = []
	for addr in IP.get_local_addresses():
		var s := str(addr)
		if s.begins_with("192.168.") or s.begins_with("10.") or s.begins_with("172."):
			out.append(s)
	if out.is_empty():
		out.append("127.0.0.1")
	return out

## 简单丛林剪影装饰背景
class MenuDeco extends Control:
	func _draw() -> void:
		var size := get_size()
		# 渐变夜空
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.09, 0.12, 0.10))
		var rnd := RandomNumberGenerator.new()
		rnd.seed = 7
		# 远山
		var pts := PackedVector2Array()
		pts.append(Vector2(0, size.y))
		var y := size.y * 0.72
		var x := 0.0
		while x < size.x:
			y = clampf(y + rnd.randf_range(-26, 26), size.y * 0.55, size.y * 0.85)
			pts.append(Vector2(x, y))
			x += 60.0
		pts.append(Vector2(size.x, size.y))
		draw_colored_polygon(pts, Color(0.07, 0.09, 0.07))
		# 树剪影
		x = 20.0
		while x < size.x:
			var th := rnd.randf_range(60, 150)
			var ty := size.y * 0.82 + rnd.randf_range(-30, 30)
			draw_rect(Rect2(x - 3, ty - th * 0.3, 6, th * 0.35), Color(0.05, 0.065, 0.05))
			draw_circle(Vector2(x, ty - th * 0.38), th * 0.26, Color(0.05, 0.065, 0.05))
			draw_circle(Vector2(x - th * 0.14, ty - th * 0.28), th * 0.18, Color(0.05, 0.065, 0.05))
			draw_circle(Vector2(x + th * 0.14, ty - th * 0.28), th * 0.18, Color(0.05, 0.065, 0.05))
			x += rnd.randf_range(50, 110)
		# 星星
		for i in 40:
			var sp := Vector2(rnd.randf_range(0, size.x), rnd.randf_range(0, size.y * 0.4))
			draw_rect(Rect2(sp, Vector2(2, 2)), Color(1, 1, 0.9, rnd.randf_range(0.2, 0.6)))
