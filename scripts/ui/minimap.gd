extends Control

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 小地图（Phase 4）：把地形/建筑/单位/火情缩略成像素图，
## 点击可把镜头移到对应位置；M 键或底栏按钮开合。

var hud
var img: Image = null
var tex: ImageTexture = null
var refresh_cd := 0.0
var show_units := true

func _ready() -> void:
	custom_minimum_size = Vector2(188, 188)
	size = Vector2(188, 188)
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "小地图：左键点击移动镜头（M 开合）"
	_redraw_map()

func _process(delta: float) -> void:
	if not visible:
		return
	refresh_cd -= delta
	if refresh_cd <= 0.0:
		refresh_cd = 0.25
		_redraw_map()
	# v2.10：底图 4Hz 刷新即可，动态事件标记每帧重画（扩散环）
	queue_redraw()

func _terrain_color(t: int) -> Color:
	match t:
		Defs.T_WATER:
			return Color(0.12, 0.30, 0.52)
		Defs.T_ROCK:
			return Color(0.46, 0.46, 0.48)
		Defs.T_DIRT:
			return Color(0.44, 0.36, 0.24)
		Defs.T_JUNGLE:
			return Color(0.16, 0.34, 0.18)
	return Color(0.34, 0.54, 0.30)

func _redraw_map() -> void:
	var w = Session.world
	if w == null:
		return
	var mw: int = int(w.size.x)
	var mh: int = int(w.size.y)
	if mw <= 0 or mh <= 0:
		return
	if img == null or img.get_width() != mw or img.get_height() != mh:
		img = Image.create(mw, mh, false, Image.FORMAT_RGBA8)
		tex = ImageTexture.create_from_image(img)
	for y in mh:
		for x in mw:
			img.set_pixel(x, y, _terrain_color(int(w.terrain[y * mw + x])))
	# 储物区（浅褐）
	for c in w.stock_zones:
		var cc: Vector2i = c
		if cc.x >= 0 and cc.y >= 0 and cc.x < mw and cc.y < mh:
			img.set_pixel(cc.x, cc.y, Color(0.78, 0.64, 0.36))
	# 火灾（亮橙）
	for c in w.fires:
		var fc: Vector2i = c
		if fc.x >= 0 and fc.y >= 0 and fc.x < mw and fc.y < mh:
			img.set_pixel(fc.x, fc.y, Color(1.0, 0.40, 0.08))
	# 队友镜头光标（联机协作）
	for pid in Net.peer_cursors:
		var cur: Dictionary = Net.peer_cursors[pid]
		var cc2: Vector2i = cur.get("cell", Vector2i.ZERO)
		var cidx: int = int(cur.get("color", 0))
		var ccol: Color = Net.COLORS[cidx % Net.COLORS.size()]
		if cc2.x >= 0 and cc2.y >= 0 and cc2.x < mw and cc2.y < mh:
			img.set_pixel(cc2.x, cc2.y, ccol)
	# 地图标记（Ping，亮色闪点）
	for pg in Net.pings:
		var pc: Vector2i = pg.get("cell", Vector2i.ZERO)
		if pc.x >= 0 and pc.y >= 0 and pc.x < mw and pc.y < mh:
			img.set_pixel(pc.x, pc.y, Color(1.0, 1.0, 0.9))
			if pc.x + 1 < mw:
				img.set_pixel(pc.x + 1, pc.y, pg.get("color", Color.WHITE))
			if pc.y + 1 < mh:
				img.set_pixel(pc.x, pc.y + 1, pg.get("color", Color.WHITE))
	# 建筑（橙色）
	for b in w.bld_list:
		if b.state != "ok":
			continue
		if b.cell.x >= 0 and b.cell.y >= 0 and b.cell.x < mw and b.cell.y < mh:
			img.set_pixel(b.cell.x, b.cell.y, Color(0.86, 0.56, 0.20))
	if show_units:
		# 动物（暗黄）
		for a in w.animal_list:
			if a.hp <= 0.0:
				continue
			if a.cell.x >= 0 and a.cell.y >= 0 and a.cell.x < mw and a.cell.y < mh:
				img.set_pixel(a.cell.x, a.cell.y, Color(0.72, 0.66, 0.30))
		# 人物：殖民者白/征召浅蓝，袭击者红，商人金；越狱者在红/白间闪烁（v2.9）
		var now_ms := Time.get_ticks_msec()
		for p in w.pawn_list:
			if p.dead:
				continue
			var col: Color = unit_color(p, now_ms)
			if p.cell.x >= 0 and p.cell.y >= 0 and p.cell.x < mw and p.cell.y < mh:
				img.set_pixel(p.cell.x, p.cell.y, col)
	tex.update(img)
	queue_redraw()

## 小地图上的人物配色（v2.9 抽成静态函数便于无头断言）：
## 殖民者白 / 征召浅蓝 / 袭击者红 / 商人金；越狱逃跑中的袭击者在红白间闪烁。
static func unit_color(p, now_ms: int) -> Color:
	if int(p.faction) == 1:
		if bool(p.leaving):
			return Color(1.0, 0.95, 0.85) if int(now_ms / 300) % 2 == 0 else Color(1.0, 0.25, 0.15)
		return Color(0.95, 0.25, 0.20)
	if int(p.faction) == 2:
		return Color(0.95, 0.85, 0.30)
	if bool(p.drafted):
		return Color(0.55, 0.85, 1.0)
	return Color(0.95, 0.95, 0.95)

## v2.10 动态事件标记（静态纯函数，便于无头断言）：
## 袭击者（红）/ 野火（橙）/ 商队（金）/ 节庆演出（金黄）——返回 [{cell, color, r}]
static func event_markers(w, now_ms: int) -> Array:
	var out: Array = []
	if w == null:
		return out
	var pulse: float = float(now_ms % 1200) / 1200.0
	for p in w.pawn_list:
		if p.dead:
			continue
		var fid: int = int(p.faction)
		if fid == 1:
			out.append({"cell": p.cell, "color": Color(1.0, 0.25, 0.15), "r": 3.0 + pulse * 7.0})
		elif fid == 2:
			out.append({"cell": p.cell, "color": Color(0.95, 0.85, 0.30), "r": 3.0 + pulse * 5.0})
	for c in w.fires:
		out.append({"cell": c, "color": Color(1.0, 0.55, 0.10), "r": 2.5 + pulse * 6.0})
	if w.ceremony_active():
		out.append({"cell": w.ceremony_cell(), "color": Color(1.0, 0.90, 0.45), "r": 4.0 + pulse * 8.0})
	return out

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.05, 0.03, 0.92))
	if tex != null:
		draw_texture_rect(tex, Rect2(Vector2(3, 3), size - Vector2(6, 6)), false)
	# 当前镜头视野框（Sprint C：拖动小地图时随时知道自己在看哪里）
	var w = Session.world
	var gv = hud._gv() if hud != null else null
	if w != null and gv != null and gv.camera != null and gv.get_viewport() != null:
		var vp: Vector2 = gv.get_viewport_rect().size / gv.camera.zoom.x
		var top_left: Vector2 = gv.camera.position - vp * 0.5
		var map_px := size - Vector2(6, 6)
		var p0 := Vector2(3, 3) + Vector2(top_left.x / float(w.size.x * 32), top_left.y / float(w.size.y * 32)) * map_px
		var p1 := p0 + Vector2(vp.x / float(w.size.x * 32), vp.y / float(w.size.y * 32)) * map_px
		draw_rect(Rect2(p0, p1 - p0), Color(0.98, 0.92, 0.62, 0.85), false, 1.0)
	# v2.10：动态事件标记——袭击者/野火/商队/节庆在小地图上以扩散环闪烁
	if w != null:
		var ms := Time.get_ticks_msec()
		var map_px2: Vector2 = size - Vector2(6, 6)
		for mk in event_markers(w, ms):
			var mc: Vector2i = mk.cell
			if mc.x < 0 or mc.y < 0 or mc.x >= w.size.x or mc.y >= w.size.y:
				continue
			var mp := Vector2(3, 3) + Vector2(float(mc.x) / float(w.size.x),
				float(mc.y) / float(w.size.y)) * map_px2
			var col: Color = mk.color
			var rad: float = float(mk.r)
			draw_arc(mp, rad, 0, TAU, 14,
				Color(col.r, col.g, col.b, clampf(1.0 - rad / 14.0, 0.1, 0.9)), 1.2)
	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1, 1)), Color(0.55, 0.48, 0.30, 0.9), false, 1.5)

## 把窗口坐标换算成世界格并移动镜头
func _jump_to(pos: Vector2) -> void:
	var w = Session.world
	if w == null:
		return
	var local: Vector2 = (pos - Vector2(3, 3)) / (size - Vector2(6, 6))
	local = local.clamp(Vector2.ZERO, Vector2.ONE)
	var cell := Vector2i(int(local.x * float(w.size.x)), int(local.y * float(w.size.y)))
	cell = w.clamp_cell(cell)
	var gv = hud._gv() if hud != null else null
	if gv != null:
		gv.center_on(cell)

func _gui_input(event: InputEvent) -> void:
	# Sprint C：左键按住可连续拖动镜头（原先只能单击跳转）
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				_jump_to(mb.position)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_jump_to((event as InputEventMouseMotion).position)
		accept_event()

var _dragging := false
