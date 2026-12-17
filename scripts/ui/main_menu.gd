extends Control
## 主菜单：单人开局 / 继续 / 读取存档 / 创建联机 / 加入联机 / 设置 / 退出。
## 全屏动态丛林夜色背景 + 居中主卡布局，所有弹窗带开合动画。

signal start_intro
signal start_load
signal quit_game

const TU := preload("res://scripts/ui/theme_util.gd")
const SettingsWindow := preload("res://scripts/ui/settings_window.gd")
const SavesWindow := preload("res://scripts/ui/saves_window.gd")

const VERSION := "2.10.0"
const PublicNet := preload("res://scripts/net/public_net.gd")
const JoinHistory := preload("res://scripts/net/join_history.gd")
const ServerQuery := preload("res://scripts/net/server_query.gd")

var host_panel: PanelContainer
var join_panel: PanelContainer
var join_status: Label
var host_status: Label
var upnp_check: CheckButton
var upnp_status: Label
var upnp_copy: Button
var recent_box: HBoxContainer
var query_btn: Button
var _query_pending := false
var ip_edit: LineEdit
var port_edit: LineEdit
var join_port_edit: LineEdit
var room_name_edit: LineEdit
var room_pass_edit: LineEdit
var join_pass_edit: LineEdit
var lan_list: VBoxContainer
var lan_hint: Label
var name_edit: LineEdit
var settings_win = null
var saves_win = null
var continue_btn: Button
var load_btn: Button
var _menu_btns: Array = []

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.075, 0.055)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var deco := MenuDeco.new()
	deco.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(deco)
	# 标题区
	var head := VBoxContainer.new()
	head.set_anchors_preset(Control.PRESET_CENTER_TOP)
	head.offset_top = 64
	head.add_theme_constant_override("separation", 4)
	add_child(head)
	var title := TU.label("新 世 界", 58, TU.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(title)
	var sub := TU.label("失落的远征 · 殖民地模拟", 17, TU.COL_TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_constant_override("shadow_offset_y", 1)
	head.add_child(sub)
	# 菜单卡（在标题下方区域居中：联机面板展开变高时上缘也不会盖住副标题）
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 180
	add_child(center)
	var card := PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG, TU.COL_BORDER, TU.R_PANEL, 22)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 20
	sb.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var box := TU.vbox(8)
	box.custom_minimum_size = Vector2(360, 0)
	card.add_child(box)
	var b_start := _menu_btn("单人新开局", func() -> void: _single_start())
	box.add_child(b_start)
	_menu_btns.append(b_start)
	continue_btn = _menu_btn("继续上次游戏", func() -> void: _continue())
	box.add_child(continue_btn)
	_menu_btns.append(continue_btn)
	load_btn = _menu_btn("读取存档……", func() -> void: _open_saves())
	box.add_child(load_btn)
	_menu_btns.append(load_btn)
	var b_host := _menu_btn("创建联机房间（总督）", func() -> void: _toggle_host())
	box.add_child(b_host)
	_menu_btns.append(b_host)
	var b_join := _menu_btn("加入联机（副总督）", func() -> void: _toggle_join())
	box.add_child(b_join)
	_menu_btns.append(b_join)
	var b_set := _menu_btn("设  置", func() -> void: _open_settings())
	box.add_child(b_set)
	_menu_btns.append(b_set)
	var b_quit := _menu_btn("退出游戏", func() -> void: quit_game.emit())
	box.add_child(b_quit)
	_menu_btns.append(b_quit)
	var tip := TU.label("与朋友共治同一殖民地：一人创建房间，其余人输入IP加入。\n最多支持1名总督与3名副总督同时在线。", 12, TU.COL_TEXT_DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tip)
	# 建房面板
	host_panel = _make_panel()
	box.add_child(host_panel)
	var hb := TU.vbox(6)
	host_panel.add_child(hb)
	hb.add_child(TU.label("—— 创建房间 ——", 15, TU.COL_ACCENT))
	var row1 := TU.hbox(8)
	hb.add_child(row1)
	row1.add_child(TU.label("端口："))
	var port := LineEdit.new()
	port.text = str(Net.DEFAULT_PORT)
	port.custom_minimum_size = Vector2(110, 0)
	row1.add_child(port)
	port_edit = port
	# 房间名与密码（Sprint C）
	var row1b := TU.hbox(8)
	hb.add_child(row1b)
	row1b.add_child(TU.label("房间名："))
	var rn := LineEdit.new()
	rn.text = "总督的房间"
	rn.custom_minimum_size = Vector2(150, 0)
	row1b.add_child(rn)
	room_name_edit = rn
	row1b.add_child(TU.label("密码（可空）："))
	var rp := LineEdit.new()
	rp.placeholder_text = "留空 = 不设密码"
	rp.custom_minimum_size = Vector2(130, 0)
	row1b.add_child(rp)
	room_pass_edit = rp
	# v2.3：公网直连——自动 UPnP 端口映射
	var row1c := TU.hbox(8)
	hb.add_child(row1c)
	upnp_check = CheckButton.new()
	upnp_check.text = "自动公网映射（UPnP，朋友用公网 IP 直连）"
	upnp_check.button_pressed = false
	row1c.add_child(upnp_check)
	upnp_copy = TU.btn("复制公网地址", func() -> void: _copy_public_addr(), Vector2(120, 26))
	upnp_copy.disabled = true
	row1c.add_child(upnp_copy)
	host_status = TU.label("", 12, TU.COL_TEXT_DIM)
	hb.add_child(host_status)
	upnp_status = TU.label("", 11, TU.COL_TEXT_DIM)
	upnp_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	upnp_status.custom_minimum_size = Vector2(520, 0)
	hb.add_child(upnp_status)
	hb.add_child(TU.primary_btn("创建房间并开始新开局", func() -> void: _do_host(), Vector2(0, 38)))
	host_panel.visible = false
	# 加入面板
	join_panel = _make_panel()
	box.add_child(join_panel)
	var jb := TU.vbox(6)
	join_panel.add_child(jb)
	jb.add_child(TU.label("—— 加入房间 ——", 15, TU.COL_ACCENT))
	var row2 := TU.hbox(8)
	jb.add_child(row2)
	row2.add_child(TU.label("主机IP："))
	var ip := LineEdit.new()
	ip.text = "192.168.1.100"
	ip.custom_minimum_size = Vector2(180, 0)
	row2.add_child(ip)
	ip_edit = ip
	var row3 := TU.hbox(8)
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
	var row3b := TU.hbox(8)
	jb.add_child(row3b)
	row3b.add_child(TU.label("密码："))
	var jpw := LineEdit.new()
	jpw.placeholder_text = "无密码可留空"
	jpw.custom_minimum_size = Vector2(130, 0)
	row3b.add_child(jpw)
	join_pass_edit = jpw
	row3b.add_child(TU.primary_btn("刷新局域网房间", func() -> void: _refresh_lan_rooms(), Vector2(150, 26)))
	query_btn = TU.btn("查询服务器", func() -> void: _do_query(), Vector2(104, 26))
	query_btn.tooltip_text = "向专用服务器查询房间名/天数/人口（查询端口默认 = 游戏端口 + 10）"
	row3b.add_child(query_btn)
	# 局域网房间列表（UDP 广播发现）
	lan_list = TU.vbox(3)
	jb.add_child(lan_list)
	lan_hint = TU.label("", 11, TU.COL_TEXT_DIM)
	jb.add_child(lan_hint)
	join_status = TU.label("", 12, TU.COL_TEXT_DIM)
	jb.add_child(join_status)
	# v2.3：最近加入的服务器（地址簿）
	var row_recent := TU.hbox(6)
	jb.add_child(row_recent)
	row_recent.add_child(TU.label("最近加入：", 12, TU.COL_TEXT_DIM))
	recent_box = TU.hbox(6)
	row_recent.add_child(recent_box)
	jb.add_child(TU.primary_btn("连  接", func() -> void: _do_join(), Vector2(0, 38)))
	join_panel.visible = false
	# 弹窗（延迟实例化，均铺满在本层之上）
	settings_win = SettingsWindow.new()
	settings_win.visible = false
	add_child(settings_win)
	saves_win = SavesWindow.new()
	saves_win.visible = false
	add_child(saves_win)
	# 版本与信号
	var ver := TU.label("v" + VERSION, 12, Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.7))
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -52
	ver.offset_top = -26
	add_child(ver)
	Net.join_ok.connect(_on_join_ok)
	Net.join_fail.connect(_on_join_fail)
	visibility_changed.connect(_refresh_state)
	TU.appear(card, 0.25, Vector2(0, 14))
	_refresh_state()

## 主菜单按钮：更高更宽，带悬停高亮
func _menu_btn(text: String, cb: Callable) -> Button:
	return TU.btn(text, cb, Vector2(0, 42))

# ---------------------------------------------------------------- 显示/隐藏刷新
func _refresh_state() -> void:
	var latest: String = Session.latest_slot()
	continue_btn.disabled = latest == ""
	continue_btn.tooltip_text = "" if latest == "" else _latest_summary()
	load_btn.disabled = latest == ""

func _latest_summary() -> String:
	var meta: Dictionary = Session.read_meta(Session.latest_slot())
	if meta.is_empty():
		return ""
	var txt := ""
	if meta.has("day"):
		txt = "第%d天 %s" % [int(meta.day), str(meta.get("clock", ""))]
		if meta.has("colonists"):
			txt += " ｜ %d 名殖民者" % int(meta.colonists)
	if meta.has("saved_at") and str(meta.saved_at) != "":
		txt += "（" + str(meta.saved_at).replace("T", " ") + "）"
	return txt

## 联机信息小面板
func _make_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = TU.COL_BG
	sb.border_color = TU.COL_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(TU.R_BTN)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	return p

# ---------------------------------------------------------------- 入口
func _single_start() -> void:
	if Net.active:
		Net.leave()
	Session.candidates = Session.gen_candidates(8)
	start_intro.emit()

func _toggle_host() -> void:
	join_panel.visible = false
	host_panel.visible = not host_panel.visible
	host_status.text = "本机IP：" + "、".join(_local_ips())

func _toggle_join() -> void:
	host_panel.visible = false
	join_panel.visible = not join_panel.visible
	join_status.text = ""
	if join_panel.visible:
		# 打开加入面板即开始监听局域网广播（Sprint C）
		Net.start_scanning()
		_refresh_lan_rooms()
		_refresh_recent_servers()
	else:
		Net.stop_scanning()

## 刷新「最近加入」地址簿（最多 5 个，点击填入 IP/端口）
func _refresh_recent_servers() -> void:
	if recent_box == null:
		return
	for c in recent_box.get_children():
		recent_box.remove_child(c)
		c.queue_free()
	var list: Array = AppSettings.recent_server_list()
	if list.is_empty():
		recent_box.add_child(TU.label("（暂无，成功加入一次后自动记录）", 11, TU.COL_TEXT_DIM))
		return
	for i in mini(5, list.size()):
		var entry := str(list[i])
		var btn := TU.btn(JoinHistory.display(entry), func() -> void:
			var p: Dictionary = JoinHistory.split_entry(entry)
			if ip_edit != null:
				ip_edit.text = str(p.ip)
			if join_port_edit != null:
				join_port_edit.text = str(int(p.port))
			join_status.text = "已填入 %s，点「连接」加入。" % entry,
			Vector2(150, 24))
		recent_box.add_child(btn)
	recent_box.add_child(TU.btn("清除", func() -> void:
		AppSettings.recent_servers = []
		AppSettings.save_settings()
		_refresh_recent_servers(), Vector2(52, 24)))

## 刷新局域网房间列表：点击即填入 IP/端口
func _refresh_lan_rooms() -> void:
	if lan_list == null:
		return
	for c in lan_list.get_children():
		lan_list.remove_child(c)
		c.queue_free()
	var rooms: Array = Net.rooms_fresh()
	if rooms.is_empty():
		lan_hint.text = "（尚未发现局域网房间。可手动输入主机 IP，或让房主开始游戏后等待 1–2 秒）"
		return
	lan_hint.text = "发现 %d 个局域网房间（点击加入）：" % rooms.size()
	for r in rooms:
		var rec: Dictionary = r
		var label := "%s ｜ %s:%d ｜ %d 人 ｜ 第%d天%s" % [
			str(rec.get("name", "房间")), str(rec.get("ip", "?")), int(rec.get("port", Net.DEFAULT_PORT)),
			int(rec.get("players", 1)), int(rec.get("day", 0)),
			" ｜ 🔒" if int(rec.get("pw", 0)) == 1 else ""]
		var btn_text := label
		var ipv := str(rec.get("ip", ""))
		var portv := int(rec.get("port", Net.DEFAULT_PORT))
		lan_list.add_child(TU.btn(btn_text, func() -> void:
			ip_edit.text = ipv
			join_port_edit.text = str(portv)
			_do_join(), Vector2(0, 26)))

func _process(_delta: float) -> void:
	# v2.4：服务器状态查询结果回填
	ServerQuery.poll()
	if _query_pending and ServerQuery.state != "querying":
		_query_pending = false
		if ServerQuery.state == "ok":
			join_status.text = "✓ " + ServerQuery.format_status(ServerQuery.result)
			join_status.add_theme_color_override("font_color", TU.COL_OK)
		else:
			join_status.text = ServerQuery.message
			join_status.add_theme_color_override("font_color", TU.COL_DANGER)
	# v2.3：推进 UPnP 探测状态机并刷新提示
	PublicNet.poll()
	if upnp_status != null:
		var st := PublicNet.status_text()
		if upnp_status.text != st:
			upnp_status.text = st
			var col: Color = TU.COL_OK if PublicNet.state == "mapped" else (
				TU.COL_DANGER if PublicNet.state == "failed" else TU.COL_TEXT_DIM)
			upnp_status.add_theme_color_override("font_color", col)
	if upnp_copy != null:
		upnp_copy.disabled = PublicNet.public_address() == ""
	# 加入面板打开时每 1.5 秒刷新一次局域网列表
	if join_panel != null and join_panel.visible:
		_lan_poll = float(_lan_poll) - _delta
		if _lan_poll <= 0.0:
			_lan_poll = 1.5
			_refresh_lan_rooms()

var _lan_poll := 0.0

## 复制公网地址到剪贴板（q 键/按钮）
func _copy_public_addr() -> void:
	var addr := PublicNet.public_address()
	if addr == "":
		return
	DisplayServer.clipboard_set(addr)
	upnp_status.text = "已复制公网地址：%s（发给朋友即可加入）" % addr

func _do_host() -> void:
	var p := int(port_edit.text) if port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	var rname := room_name_edit.text if room_name_edit != null else ""
	var rpass := room_pass_edit.text if room_pass_edit != null else ""
	var want_upnp: bool = upnp_check != null and upnp_check.button_pressed
	var err := Net.host_game(p, rname, rpass, want_upnp)
	if err != OK:
		host_status.text = "创建失败（端口被占用？）"
		host_status.add_theme_color_override("font_color", TU.COL_DANGER)
		return
	host_status.text = "房间「%s」已创建%s（UDP 端口 %d），等待副总督加入……" % [
		Net.room_name, "（已设密码）" if Net.room_password != "" else "", p]
	if want_upnp:
		upnp_status.text = "正在尝试 UPnP 自动端口映射……"
		upnp_status.add_theme_color_override("font_color", TU.COL_WARN)
	Session.candidates = Session.gen_candidates(8)
	start_intro.emit()

## 查询服务器状态（v2.4）：向专用服务器发 UDP 探测包
func _do_query() -> void:
	var raw_ip := ip_edit.text.strip_edges()
	if raw_ip == "":
		join_status.text = "请先填写要查询的服务器 IP。"
		join_status.add_theme_color_override("font_color", TU.COL_DANGER)
		return
	var port := int(join_port_edit.text) if join_port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	var norm: String = JoinHistory.normalize(raw_ip, port)
	var p := JoinHistory.split_entry(norm)
	join_status.text = "正在查询 %s:%d ……" % [str(p.ip), int(p.port)]
	join_status.add_theme_color_override("font_color", TU.COL_TEXT_DIM)
	_query_pending = true
	ServerQuery.query(str(p.ip), int(p.port))

func _do_join() -> void:
	var raw_ip := ip_edit.text.strip_edges()
	if raw_ip == "":
		join_status.text = "请填写主机 IP（或从「最近加入」里选一个）。"
		join_status.add_theme_color_override("font_color", TU.COL_DANGER)
		return
	var port := int(join_port_edit.text) if join_port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	var norm: String = JoinHistory.normalize(raw_ip, port)
	var p := JoinHistory.split_entry(norm)
	join_status.text = "连接中…… %s:%d" % [str(p.ip), int(p.port)]
	Net.join_game(str(p.ip), int(p.port), name_edit.text,
		join_pass_edit.text if join_pass_edit != null else "")

func _on_join_ok() -> void:
	join_status.text = ""
	# v2.3：成功加入一次即记入地址簿，下次一键填入
	if str(Net.last_ip) != "":
		AppSettings.add_recent_server(str(Net.last_ip), int(Net.last_port))

func _on_join_fail(reason: String) -> void:
	join_status.text = reason
	join_status.add_theme_color_override("font_color", TU.COL_DANGER)

func _continue() -> void:
	if Net.active:
		Net.leave()
	var slot: String = Session.latest_slot()
	if slot == "":
		return
	# 读档成功会触发 Session.game_started → Main._enter_game()，此处不再重复发信号
	Session.load_game(slot)

func _open_settings() -> void:
	settings_win.open_centered()

func _open_saves() -> void:
	saves_win.open_menu_mode()

func _local_ips() -> Array:
	var out: Array = []
	for addr in IP.get_local_addresses():
		var s := str(addr)
		if s.begins_with("192.168.") or s.begins_with("10.") or s.begins_with("172."):
			out.append(s)
	if out.is_empty():
		out.append("127.0.0.1")
	return out

# ---------------------------------------------------------------- 动态背景
## 丛林夜色：渐变天幕 + 闪烁群星 + 流云 + 山影树影 + 萤火 + 营火光晕
class MenuDeco extends Control:
	var _t := 0.0
	var _acc := 0.0
	var _stars: Array = []
	var _fireflies: Array = []
	var _clouds: Array = []

	func _init() -> void:
		var rnd := RandomNumberGenerator.new()
		rnd.seed = 1527
		for i in 90:
			_stars.append({
				"p": Vector2(rnd.randf_range(0, 1), rnd.randf_range(0, 0.62)),
				"ph": rnd.randf_range(0, TAU),
				"sp": rnd.randf_range(0.6, 2.2),
				"s": rnd.randf_range(1.0, 2.4),
			})
		for i in 14:
			_clouds_add(rnd)
		for i in 26:
			_fireflies.append({
				"p": Vector2(rnd.randf_range(0, 1), rnd.randf_range(0.55, 0.95)),
				"ph": rnd.randf_range(0, TAU),
				"sp": rnd.randf_range(0.5, 1.4),
				"r": rnd.randf_range(1.2, 2.6),
				"dx": rnd.randf_range(-18, 18),
				"dy": rnd.randf_range(-10, 10),
			})

	func _clouds_add(rnd: RandomNumberGenerator) -> void:
		_clouds.append({
			"y": rnd.randf_range(0.08, 0.5),
			"sp": rnd.randf_range(0.006, 0.02),
			"w": rnd.randf_range(0.16, 0.42),
			"a": rnd.randf_range(0.04, 0.10),
			"x": rnd.randf_range(0, 1),
		})

	func _process(delta: float) -> void:
		_t += delta
		_acc += delta
		if _acc >= 1.0 / 24.0:
			queue_redraw()
			_acc = 0.0

	func _draw() -> void:
		var size := get_size()
		var h := size.y
		# ── 天幕渐变（顶深蓝夜 → 地平线暗绿）
		var grad := Gradient.new()
		grad.colors = PackedColorArray([
			Color(0.045, 0.058, 0.09), Color(0.075, 0.095, 0.075), Color(0.10, 0.115, 0.08)])
		grad.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
		_gv_rect(Rect2(Vector2.ZERO, size), grad)
		# ── 星星（闪烁）
		for s in _stars:
			var tw: float = 0.45 + 0.55 * absf(sin(_t * float(s.sp) + float(s.ph)))
			var sp: Vector2 = Vector2(float(s.p.x) * size.x, float(s.p.y) * h)
			draw_rect(Rect2(sp, Vector2(float(s.s), float(s.s))), Color(1, 1, 0.92, tw * 0.75))
		# ── 月亮
		var moon := Vector2(size.x * 0.80, h * 0.16)
		draw_circle(moon, 26, Color(0.93, 0.92, 0.80, 0.95))
		draw_circle(moon + Vector2(9, -6), 22, Color(0.045, 0.058, 0.09, 1.0))
		draw_circle(moon, 46, Color(1, 1, 0.9, 0.05))
		# ── 流云
		for c in _clouds:
			var cx: float = fposmod(float(c.x) + _t * float(c.sp), 1.3) - 0.15
			var cy := float(c.y) * h
			var cw := float(c.w) * size.x
			draw_rect(Rect2(Vector2(cx * size.x - cw * 0.5, cy), Vector2(cw, 10)),
					Color(0.85, 0.88, 0.9, float(c.a)))
			draw_rect(Rect2(Vector2(cx * size.x - cw * 0.28, cy - 8), Vector2(cw * 0.6, 10)),
					Color(0.85, 0.88, 0.9, float(c.a) * 0.7))
		# ── 远山
		_layer_hills(h * 0.70, 46.0, Color(0.062, 0.078, 0.06), 97)
		_layer_hills(h * 0.76, 30.0, Color(0.052, 0.066, 0.05), 131)
		# ── 地面
		draw_rect(Rect2(0, h * 0.80, size.x, h * 0.2), Color(0.045, 0.058, 0.044))
		# ── 树影两层
		_layer_trees(h * 0.80, 150.0, 90.0, Color(0.035, 0.048, 0.036), 7)
		_layer_trees(h * 0.86, 220.0, 130.0, Color(0.028, 0.038, 0.030), 19)
		# ── 营火光晕（底部中央，呼吸感）
		var fire := Vector2(size.x * 0.5, h * 0.865)
		var glow := 0.16 + 0.05 * sin(_t * 2.2)
		draw_circle(fire, 90, Color(0.95, 0.62, 0.25, glow * 0.5))
		draw_circle(fire, 46, Color(0.98, 0.72, 0.3, glow))
		draw_circle(fire, 14, Color(1.0, 0.85, 0.45, 0.85))
		# 火堆柴（两根近似平行的木柴，避免交叉形似 ✕ 关闭符号）
		draw_line(fire + Vector2(-18, 7), fire + Vector2(18, 3), Color(0.16, 0.10, 0.05), 3.0)
		draw_line(fire + Vector2(-16, 12), fire + Vector2(20, 9), Color(0.13, 0.085, 0.045), 3.0)
		# ── 萤火虫
		for f in _fireflies:
			var ph: float = _t * float(f.sp) + float(f.ph)
			var fp := Vector2(
				(float(f.p.x) + sin(ph * 0.7) * float(f.dx) / size.x * 8.0) * size.x,
				float(f.p.y) * h + cos(ph) * float(f.dy))
			var fa: float = maxf(0.0, sin(ph * 1.7)) * 0.8
			draw_circle(fp, float(f.r), Color(0.95, 0.9, 0.45, fa))
			draw_circle(fp, float(f.r) * 3.0, Color(0.9, 0.85, 0.4, fa * 0.16))
		# ── 暗角
		_vignette(size)

	func _layer_hills(y: float, amp: float, col: Color, seedv: int) -> void:
		var pts := PackedVector2Array()
		var rnd := RandomNumberGenerator.new()
		rnd.seed = seedv
		pts.append(Vector2(0, get_size().y))
		var x := 0.0
		var yy := y
		while x < get_size().x + 60:
			yy = y + sin(x * 0.008 + float(seedv)) * amp * 0.4 + rnd.randf_range(-amp, amp) * 0.28
			pts.append(Vector2(x, yy))
			x += 56.0
		pts.append(Vector2(get_size().x, get_size().y))
		draw_colored_polygon(pts, col)

	func _layer_trees(base: float, th: float, step: float, col: Color, seedv: int) -> void:
		var rnd := RandomNumberGenerator.new()
		rnd.seed = seedv
		var x := rnd.randf_range(0, 30)
		while x < get_size().x:
			var hh := th * rnd.randf_range(0.5, 1.0)
			var cy := base + rnd.randf_range(-6, 10)
			draw_rect(Rect2(x - 2.5, cy - hh * 0.34, 5, hh * 0.36), col)
			draw_circle(Vector2(x, cy - hh * 0.42), hh * 0.26, col)
			draw_circle(Vector2(x - hh * 0.15, cy - hh * 0.30), hh * 0.19, col)
			draw_circle(Vector2(x + hh * 0.15, cy - hh * 0.30), hh * 0.19, col)
			x += step * rnd.randf_range(0.55, 1.35)

	func _vignette(size: Vector2) -> void:
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		pts.append(Vector2(0, 0)); cols.append(Color(0, 0, 0, 0.5))
		pts.append(Vector2(size.x, 0)); cols.append(Color(0, 0, 0, 0.5))
		pts.append(Vector2(size.x, size.y * 0.55)); cols.append(Color(0, 0, 0, 0.05))
		pts.append(Vector2(0, size.y * 0.55)); cols.append(Color(0, 0, 0, 0.05))
		draw_polygon(pts, cols)

	func _gv_rect(r: Rect2, grad: Gradient) -> void:
		var n := 24
		for i in n:
			var t0 := float(i) / float(n)
			var t1 := float(i + 1) / float(n)
			var c0 := grad.sample(t0)
			var c1 := grad.sample(t1)
			var pts := PackedVector2Array([
				Vector2(r.position.x, r.position.y + r.size.y * t0),
				Vector2(r.position.x + r.size.x, r.position.y + r.size.y * t0),
				Vector2(r.position.x + r.size.x, r.position.y + r.size.y * t1),
				Vector2(r.position.x, r.position.y + r.size.y * t1)])
			draw_colored_polygon(pts, c0.lerp(c1, 0.5))
