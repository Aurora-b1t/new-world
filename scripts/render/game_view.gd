extends Node2D
## 游戏世界渲染：瓦片地图、实体节点、镜头、选择框、指令、特效、昼夜。

const TILE := 32
const TU := preload("res://scripts/ui/theme_util.gd")
const ENode := preload("res://scripts/render/entity_node.gd")

enum Mode { NONE, BUILD, ZONE_STOCK, ZONE_FARM, CHOP, MINE, HUNT, DECON, CANCEL, FORAGE, PASTURE, FISH }

var atlas_tex: Texture2D
var atlas_map: Dictionary = {}          # name -> Rect2
var tile_layer: TileMapLayer
var floor_layer: Node2D = null
var zone_layer: Node2D
var entity_layer: Node2D
var fx_layer: Node2D
var cursor_layer: Node2D
var night: CanvasModulate
var camera: Camera2D

var ent_nodes := {}                     # entity_id -> ENode
var mode: int = Mode.NONE
var mode_def := ""                      # 建筑def / 作物crop
var paint_cells: Array = []             # 框选拖动中的格子
var selection: Array = []               # 选中的实体 id
var drag_start := Vector2.ZERO
var dragging := false
var lmb_down := false
var lmb_start_screen := Vector2.ZERO
var last_frame_time := 0
var walk_t := 0.0
var fx_local: Array = []                # {kind, a, b, born}
var light_tex: GradientTexture2D
var hover_entity = null
var rain: CPUParticles2D = null

func _ready() -> void:
	atlas_tex = load("res://assets/sprites/atlas.png")
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/atlas.json"))
	for k in data:
		atlas_map[k] = Rect2(float(data[k][0]) * TILE, float(data[k][1]) * TILE, TILE, TILE)
	light_tex = GradientTexture2D.new()
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(1.0, 0.85, 0.55, 0.5), Color(1.0, 0.8, 0.4, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 1.0])
	light_tex.gradient = g
	light_tex.fill = GradientTexture2D.FILL_RADIAL
	light_tex.fill_from = Vector2(0.5, 0.5)
	light_tex.fill_to = Vector2(0.5, 0.0)
	light_tex.width = 256
	light_tex.height = 256

func rebuild() -> void:
	for c in get_children():
		c.queue_free()
	ent_nodes.clear()
	selection.clear()
	fx_local.clear()
	mode = Mode.NONE
	var w = Session.world
	if w == null:
		return
	_build_tilemap(w)
	floor_layer = FloorLayer.new()
	floor_layer.view = self
	add_child(floor_layer)
	zone_layer = ZoneLayer.new()
	zone_layer.view = self
	add_child(zone_layer)
	entity_layer = Node2D.new()
	entity_layer.y_sort_enabled = true
	add_child(entity_layer)
	fx_layer = FxLayer.new()
	fx_layer.view = self
	add_child(fx_layer)
	cursor_layer = CursorLayer.new()
	cursor_layer.view = self
	add_child(cursor_layer)
	night = CanvasModulate.new()
	add_child(night)
	rain = CPUParticles2D.new()
	rain.emitting = false
	rain.amount = 340
	rain.lifetime = 0.8
	rain.preprocess = 1.0
	rain.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	rain.emission_rect_extents = Vector2(1200, 620)
	rain.direction = Vector2(0.18, 1)
	rain.spread = 3.0
	rain.gravity = Vector2(30, 900)
	rain.initial_velocity_min = 420.0
	rain.initial_velocity_max = 640.0
	rain.scale_amount_min = 0.5
	rain.scale_amount_max = 1.0
	rain.color = Color(0.65, 0.75, 0.9, 0.5)
	var rtex := GradientTexture2D.new()
	var rg := Gradient.new()
	rg.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)])
	rg.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	rtex.gradient = rg
	rtex.width = 2
	rtex.height = 14
	rain.texture = rtex
	add_child(rain)
	camera = Camera2D.new()
	camera.zoom = Vector2(1.35, 1.35)
	add_child(camera)
	camera.make_current()

func center_on(cell: Vector2i) -> void:
	if camera != null:
		camera.position = Vector2(cell) * TILE + Vector2(TILE / 2.0, TILE / 2.0)

func _build_tilemap(w) -> void:
	tile_layer = TileMapLayer.new()
	add_child(tile_layer)
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	var src := TileSetAtlasSource.new()
	src.texture = atlas_tex
	src.texture_region_size = Vector2i(TILE, TILE)
	for terr in Defs.TERRAIN_TILES:
		for nm in Defs.TERRAIN_TILES[terr]:
			# 每个图块（含水动画两帧）都必须建 tile，否则铺格时引用不到 → 灰块
			if not atlas_map.has(nm):
				continue
			var rc: Rect2 = atlas_map[nm]
			var co := Vector2i(int(rc.position.x / TILE), int(rc.position.y / TILE))
			src.create_tile(co)
	ts.add_source(src, 0)
	tile_layer.tile_set = ts
	for y in w.size.y:
		for x in w.size.x:
			var terr2: int = w.terrain[w.idx(Vector2i(x, y))]
			var names: Array = Defs.TERRAIN_TILES[terr2]
			var vi: int = (x * 7 + y * 13 + terr2) % names.size()
			var nm2: String = names[vi]
			var rc3: Rect2 = atlas_map[nm2]
			tile_layer.set_cell(Vector2i(x, y), 0, Vector2i(int(rc3.position.x / TILE), int(rc3.position.y / TILE)))
	if OS.get_environment("NW_DEBUG") != "":
		print("[tilemap] used=", tile_layer.get_used_cells().size(),
			" visible=", tile_layer.is_visible_in_tree(),
			" sources=", tile_layer.tile_set.get_source_count(),
			" pos=", tile_layer.global_position, " scale=", tile_layer.global_scale)

# ---------------------------------------------------------------- 每帧
func _process(delta: float) -> void:
	var w = Session.world
	if w == null or camera == null:
		return
	walk_t += delta
	_camera_input(delta)
	hover_entity = _pick_entity_at(w, mouse_cell())
	_sync_entities(w, delta)
	_apply_fx(delta)
	_update_night(w)
	if floor_layer != null:
		floor_layer.queue_redraw()
	if zone_layer != null:
		zone_layer.queue_redraw()
	if cursor_layer != null:
		cursor_layer.queue_redraw()
	if fx_layer != null:
		fx_layer.queue_redraw()
	# 雨跟随镜头
	if rain != null:
		rain.visible = w.weather == "rain"
		rain.emitting = w.weather == "rain" and w.speed > 0
		rain.position = camera.position
	# 天气色调
	if night != null:
		var base_col: Color = night.color
		if w.weather == "rain":
			base_col = base_col.lerp(Color(0.72, 0.76, 0.82), 0.45)
			night.color = base_col

func _camera_input(delta: float) -> void:
	var pan := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pan.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pan.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		pan.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		pan.x += 1
	if pan != Vector2.ZERO:
		var spd := 620.0 * clampf(AppSettings.camera_pan_speed, 0.4, 2.5)
		camera.position += pan.normalized() * spd / camera.zoom.x * delta
	var w = Session.world
	camera.position.x = clampf(camera.position.x, -100, w.size.x * TILE + 100)
	camera.position.y = clampf(camera.position.y, -100, w.size.y * TILE + 100)

## 平滑滚轮缩放（可在设置中关闭）
func _zoom_step(factor: float) -> void:
	var target := (camera.zoom * factor).clamp(Vector2(0.6, 0.6), Vector2(3.0, 3.0))
	if not AppSettings.camera_smooth_zoom:
		camera.zoom = target
		return
	if has_meta("zoom_tw"):
		var old = get_meta("zoom_tw")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(camera, "zoom", target, 0.12)
	set_meta("zoom_tw", tw)

func _unhandled_input(event: InputEvent) -> void:
	var w = Session.world
	if w == null or camera == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_step(1.12)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_step(1.0 / 1.12)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = mb.pressed
			if mb.pressed:
				drag_start = mb.position
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if mode != Mode.NONE:
				_paint_at(w, mouse_cell())
				get_viewport().set_input_as_handled()
			else:
				lmb_down = true
				lmb_start_screen = mb.position
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			if mode != Mode.NONE:
				paint_cells.clear()
			elif lmb_down:
				lmb_down = false
				var moved := (mb.position - lmb_start_screen).length()
				if moved < 8.0:
					_click_select(w, mb.position)
				else:
					var inv := get_canvas_transform().affine_inverse()
					var a: Vector2 = inv * lmb_start_screen
					var b: Vector2 = inv * mb.position
					box_select(Rect2(a, b - a).abs())
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_right_click(w)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if dragging and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			camera.position -= (mm.position - drag_start) / camera.zoom.x
			drag_start = mm.position
		if mode != Mode.NONE and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_paint_at(w, mouse_cell())
	elif event is InputEventKey and event.pressed:
		var k := (event as InputEventKey).keycode
		if k == KEY_SPACE:
			Session.request_command({"op": "speed", "v": 0 if w.speed > 0 else 1})
			get_viewport().set_input_as_handled()
		elif k == KEY_1:
			Session.request_command({"op": "speed", "v": 1})
		elif k == KEY_2:
			Session.request_command({"op": "speed", "v": 2})
		elif k == KEY_3:
			Session.request_command({"op": "speed", "v": 3})
		elif k == KEY_D:
			_toggle_draft()
		elif k == KEY_C or k == KEY_P:
			var hud2 = get_tree().root.get_node_or_null("Main").hud
			if hud2 != null:
				hud2.toggle_priority()
			get_viewport().set_input_as_handled()
		elif k == KEY_H:
			var hud2 = get_tree().root.get_node_or_null("Main").hud
			if hud2 != null:
				hud2.help_overlay.toggle()
			get_viewport().set_input_as_handled()
		elif k == KEY_ESCAPE and mode != Mode.NONE:
			mode = Mode.NONE
			get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and mode != Mode.NONE:
		pass

func mouse_cell() -> Vector2i:
	var m := get_global_mouse_position()
	return Vector2i(int(floor(m.x / TILE)), int(floor(m.y / TILE)))

# ---------------------------------------------------------------- 放置/绘制模式
func enter_mode(m: int, def := "") -> void:
	mode = m
	mode_def = def

func _paint_at(w, cell: Vector2i) -> void:
	if not w.in_bounds(cell):
		return
	if paint_cells.has(cell):
		return
	paint_cells.append(cell)
	match mode:
		Mode.BUILD:
			Session.request_command({"op": "build", "def": mode_def, "cells": [[cell.x, cell.y]]})
		Mode.ZONE_STOCK:
			Session.request_command({"op": "zone_stock", "cells": [[cell.x, cell.y]], "on": true})
		Mode.ZONE_FARM:
			Session.request_command({"op": "zone_farm", "cells": [[cell.x, cell.y]], "on": true, "crop": mode_def})
		Mode.CHOP:
			Session.request_command({"op": "chop", "cells": [[cell.x, cell.y]], "on": true})
		Mode.MINE:
			Session.request_command({"op": "mine", "cells": [[cell.x, cell.y]], "on": true})
		Mode.FORAGE:
			Session.request_command({"op": "forage", "cells": [[cell.x, cell.y]], "on": true})
		Mode.PASTURE:
			Session.request_command({"op": "zone_pasture", "cells": [[cell.x, cell.y]], "on": true})
		Mode.FISH:
			# 捕鱼点画在水面格上（水不可通行，pawn 会站到岸边）
			Session.request_command({"op": "fish", "cells": [[cell.x, cell.y]], "on": true})
		Mode.DECON:
			if w.bld_cell.has(cell):
				Session.request_command({"op": "decon", "ids": [w.bld_cell[cell]], "on": true})
		Mode.CANCEL:
			Session.request_command({"op": "chop", "cells": [[cell.x, cell.y]], "on": false})
			Session.request_command({"op": "mine", "cells": [[cell.x, cell.y]], "on": false})
			Session.request_command({"op": "forage", "cells": [[cell.x, cell.y]], "on": false})
			Session.request_command({"op": "clear_bush", "cells": [[cell.x, cell.y]], "on": false})
			Session.request_command({"op": "zone_stock", "cells": [[cell.x, cell.y]], "on": false})
			Session.request_command({"op": "zone_farm", "cells": [[cell.x, cell.y]], "on": false, "crop": "corn"})
			Session.request_command({"op": "zone_pasture", "cells": [[cell.x, cell.y]], "on": false})
			Session.request_command({"op": "fish", "cells": [[cell.x, cell.y]], "on": false})
			if w.bld_cell.has(cell):
				Session.request_command({"op": "decon", "ids": [w.bld_cell[cell]], "on": false})
		Mode.HUNT:
			var tgt = _pick_entity_at(w, cell)
			if tgt != null and tgt.etype == "animal":
				Session.request_command({"op": "hunt", "id": tgt.id, "on": true})
				push_local_fx("order_atk", Vector2(cell) * TILE + Vector2(16, 16))

func _right_click(w) -> void:
	if mode != Mode.NONE:
		mode = Mode.NONE
		return
	var cell := mouse_cell()
	var target = _pick_entity_at(w, cell)
	var screen_pos: Vector2 = get_canvas_transform() * (Vector2(cell) * TILE + Vector2(16, 16))
	var hud = get_tree().root.get_node_or_null("Main").hud
	# 征召中的殖民者：移动/攻击指令（商人是特例——打开交易菜单）
	var drafted: Array = []
	for id in selection:
		var e = w.entities.get(id)
		if e != null and e.etype == "pawn" and e.faction == 0 and e.drafted:
			drafted.append(id)
	var is_merchant: bool = target != null and target.etype == "pawn" and int(target.faction) == 2
	if not drafted.is_empty() and not is_merchant:
		if target != null and (target.etype == "animal" or (target.etype == "pawn" and int(target.faction) == 1)):
			Session.request_command({"op": "atk", "ids": drafted, "target": target.id})
			push_local_fx("order_atk", Vector2(cell) * TILE + Vector2(16, 16))
		else:
			Session.request_command({"op": "move", "ids": drafted, "cell": [cell.x, cell.y]})
			push_local_fx("order_move", Vector2(cell) * TILE + Vector2(16, 16))
		return
	# 其他情况：右键上下文菜单
	if hud != null:
		hud.open_context(target, screen_pos, cell)

func _toggle_draft() -> void:
	var w = Session.world
	if w == null:
		return
	var ids: Array = []
	var on := false
	for id in selection:
		var e = w.entities.get(id)
		if e != null and e.etype == "pawn" and e.faction == 0:
			ids.append(id)
			on = not e.drafted
	if not ids.is_empty():
		Session.request_command({"op": "draft", "ids": ids, "on": on})

# ---------------------------------------------------------------- 选择
func _click_select(w, screen_pos: Vector2) -> void:
	var cell := mouse_cell()
	var e = _pick_entity_at(w, cell)
	selection.clear()
	if e != null:
		selection.append(e.id)
		if e.etype == "pawn" and e.faction == 0:
			pass
	elif Input.is_key_pressed(KEY_SHIFT):
		pass
	hud_refresh_selection()

func _pick_entity_at(w, cell: Vector2i):
	# 人物/动物按视觉位置（可能处于两格之间）判定，建筑/物品按格子判定；
	# 同类候选取离点击点最近者（两个殖民者重叠时点到谁就选谁）
	var best = null
	var best_pri := -1
	var best_d := 1e18
	var click_px: Vector2 = Vector2(cell) * TILE + Vector2(TILE * 0.5, TILE * 0.5)
	for e in w.entities.values():
		var pri := -1
		var radial := false
		if e.etype == "pawn":
			pri = 4
			radial = true
		elif e.etype == "animal":
			pri = 3
			radial = true
		elif e.etype == "bld":
			pri = 2
		elif e.etype == "item":
			pri = 0 if e.item_id.begins_with("_") else 1
		if pri < 0:
			continue
		var hit := false
		var d := 0.0
		if radial:
			var c: Vector2 = Vector2(e.rpos.x * TILE, e.rpos.y * TILE)
			d = c.distance_to(click_px)
			hit = d <= TILE * 0.72
		else:
			hit = e.cell == cell
		if not hit:
			continue
		if pri > best_pri or (pri == best_pri and d < best_d):
			best_pri = pri
			best_d = d
			best = e
	return best

func box_select(rect: Rect2) -> void:
	var w = Session.world
	selection.clear()
	if w == null:
		return
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p != null and rect.has_point(p.rpos * TILE):
			selection.append(pid)
	hud_refresh_selection()

func hud_refresh_selection() -> void:
	var hud = get_tree().root.get_node_or_null("Main")
	if hud != null and hud.hud != null:
		hud.hud.on_selection_changed()

## 找到当前选中的单实体（信息卡用）
func selected_entity():
	var w = Session.world
	if w == null or selection.is_empty():
		return null
	return w.entities.get(selection[0])

func selected_colonists(w) -> Array:
	var out: Array = []
	for id in selection:
		var e = w.entities.get(id)
		if e != null and e.etype == "pawn" and e.faction == 0:
			out.append(e)
	return out

# ---------------------------------------------------------------- 实体节点
func _sync_entities(w, delta: float) -> void:
	var seen := {}
	for e in w.entities.values():
		seen[e.id] = true
		var node = ent_nodes.get(e.id)
		if node == null:
			node = ENode.new()
			node.view = self
			node.eid = e.id
			entity_layer.add_child(node)
			ent_nodes[e.id] = node
		# 插值
		if w.is_authority:
			e.rpos = e.pos
		else:
			e.rpos = e.rpos.lerp(e.pos, minf(1.0, delta * 9.0))
		node.update_from(e, w, walk_t)
	for id in ent_nodes.keys():
		if not seen.has(id):
			ent_nodes[id].queue_free()
			ent_nodes.erase(id)

func _apply_fx(delta: float) -> void:
	var w = Session.world
	# 权威端/副本端的新特效进入本地队列
	if w != null:
		for f in w.fx:
			fx_local.append({"k": f.k, "a": f.a * TILE, "b": f.b * TILE if f.has("b") else Vector2.ZERO, "born": Time.get_ticks_msec()})
		w.fx.clear()
	var now := Time.get_ticks_msec()
	while fx_local.size() > 0 and now - int(fx_local[0].born) > 600:
		fx_local.pop_front()

func push_local_fx(kind: String, at: Vector2, to := Vector2.ZERO) -> void:
	fx_local.append({"k": kind, "a": at, "b": to, "born": Time.get_ticks_msec()})

func _update_night(w) -> void:
	var hour: float = w.day_frac() * 24.0
	var dark := 0.0
	if hour >= 20.0 or hour < 5.0:
		dark = 1.0
	elif hour >= 17.0:
		dark = (hour - 17.0) / 3.0
	elif hour < 7.0:
		dark = 1.0 - (hour - 5.0) / 2.0
	# 夜色更深更蓝：让火光光圈在夜里清晰可读
	var col := Color(1, 1, 1).lerp(Color(0.42, 0.47, 0.68), dark * 0.9)
	night.color = col

# ---------------------------------------------------------------- 自绘层
## 地板图层：压在瓦片之上、实体之下（地板是贴地装饰）
class FloorLayer extends Node2D:
	var view
	var _fl_logged := false
	func _draw() -> void:
		var w = Session.world
		if w == null:
			return
		var _flcount := 0
		for e in w.entities.values():
			if e.etype != "bld" \
					or not bool(Defs.BUILDINGS[e.def_id].get("floor", false)):
				continue
			var rc: Rect2 = view.atlas_map.get(
					Defs.SPRITE_OF_BUILDING.get(e.def_id, ""), Rect2())
			var col := Color(1, 1, 1, 0.5) if e.state == "bp" else Color(1, 1, 1, 1)
			draw_texture_rect_region(view.atlas_tex,
					Rect2(Vector2(e.cell) * view.TILE, Vector2(view.TILE, view.TILE)), rc, col)
			_flcount += 1
		if _flcount > 0 and not _fl_logged:
			_fl_logged = true
			print("DBG FloorLayer drew ", _flcount, " floors")

class ZoneLayer extends Node2D:
	var view
	func _draw() -> void:
		var w = Session.world
		if w == null:
			return
		# 储物区（青蓝色，与农田/标记色区分）
		for c in w.stock_zones:
			var r := Rect2(Vector2(c) * TILE, Vector2(TILE, TILE))
			draw_rect(r, Color(0.30, 0.62, 0.90, 0.14), true)
			draw_rect(r, Color(0.42, 0.68, 0.92, 0.42), false, 1.0)
		# 农田：土壤+作物
		for c in w.farm_zones:
			var z: Dictionary = w.farm_zones[c]
			var pos := Vector2(c) * TILE
			var rc: Rect2 = view.atlas_map.get("f_soil", Rect2())
			draw_texture_rect_region(view.atlas_tex, Rect2(pos, Vector2(TILE, TILE)), rc)
			if z.sown and z.crop != "":
				var g: float = float(z.g)
				var stage := 0
				if g > 0.75:
					stage = 2
				elif g > 0.35:
					stage = 1
				var cn: String = "crop_%s_%d" % [str(z.crop), stage]
				var rc2: Rect2 = view.atlas_map.get(cn, Rect2())
				draw_texture_rect_region(view.atlas_tex, Rect2(pos, Vector2(TILE, TILE)), rc2)
			draw_rect(Rect2(pos, Vector2(TILE, TILE)), Color(0.5, 0.85, 0.4, 0.28), false, 1.0)
		# 围栏区：土黄底纹+四角栅栏桩
		for c in w.pasture_zones:
			var pp := Vector2(c) * TILE
			draw_rect(Rect2(pp + Vector2(1, 1), Vector2(30, 30)), Color(0.55, 0.40, 0.22, 0.13), true)
			draw_rect(Rect2(pp, Vector2(TILE, TILE)), Color(0.55, 0.40, 0.22, 0.45), false, 1.0)
			draw_rect(Rect2(pp + Vector2(3, 3), Vector2(4, 4)), Color(0.78, 0.62, 0.38))
			draw_rect(Rect2(pp + Vector2(25, 3), Vector2(4, 4)), Color(0.78, 0.62, 0.38))
			draw_rect(Rect2(pp + Vector2(3, 25), Vector2(4, 4)), Color(0.78, 0.62, 0.38))
			draw_rect(Rect2(pp + Vector2(25, 25), Vector2(4, 4)), Color(0.78, 0.62, 0.38))
		# 捕鱼点：蓝色角标
		for c in w.fish_des:
			_mark(c, Color(0.35, 0.75, 0.95))
		# 野火：燃烧树覆盖层+橙色警报框
		for c in w.fires:
			var fp := Vector2(c) * TILE
			var rc3: Rect2 = view.atlas_map.get("fx_fire", Rect2())
			draw_texture_rect_region(view.atlas_tex, Rect2(fp, Vector2(TILE, TILE)), rc3)
			draw_rect(Rect2(fp, Vector2(TILE, TILE)), Color(0.95, 0.4, 0.1, 0.55), false, 1.5)
		# 伐木/采石/采集标记
		for c in w.chop_des:
			_mark(c, Color(0.95, 0.62, 0.2))
		for c in w.mine_des:
			_mark(c, Color(0.75, 0.78, 0.85))
		for c in w.forage_des:
			_mark(c, Color(0.45, 0.9, 0.55))
		# 拆除标记
		for id in w.decon_des:
			var b = w.entities.get(id)
			if b != null:
				var pos2 := Vector2(b.cell) * TILE
				draw_line(pos2 + Vector2(5, 5), pos2 + Vector2(27, 27), Color(0.9, 0.3, 0.25, 0.9), 2.0)
				draw_line(pos2 + Vector2(27, 5), pos2 + Vector2(5, 27), Color(0.9, 0.3, 0.25, 0.9), 2.0)
	func _mark(c: Vector2i, col: Color) -> void:
		var pos := Vector2(c) * TILE
		draw_rect(Rect2(pos + Vector2(2, 2), Vector2(10, 3)), col)
		draw_rect(Rect2(pos + Vector2(2, 2), Vector2(3, 10)), col)

class FxLayer extends Node2D:
	var view
	func _draw() -> void:
		var now := Time.get_ticks_msec()
		for f in view.fx_local:
			var age: float = float(now - int(f.born)) / 1000.0
			match f.k:
				"shot":
					draw_line(f.a, f.b, Color(1.0, 0.9, 0.5, maxf(0.0, 0.8 - age * 2.6)), 1.6)
				"arrow":
					var t2: float = clampf(age / 0.22, 0.0, 1.0)
					var ap: Vector2 = f.a.lerp(f.b, t2)
					draw_circle(ap, 2.2, Color(0.85, 0.7, 0.4, 0.95))
				"flash":
					if age < 0.15:
						var rc2: Rect2 = view.atlas_map.get("fx_flash", Rect2())
						var ss: float = 0.5 + age * 4.0
						var sz: float = 22.0 * ss
						draw_texture_rect_region(view.atlas_tex, Rect2(f.a - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), rc2, Color(1, 1, 0.8, 0.9 - age * 5.0))
				"hit":
					draw_arc(f.a, 4.0 + age * 14.0, 0, TAU, 10, Color(1, 0.5, 0.3, maxf(0.0, 0.9 - age * 2.4)), 2.0)
				"miss":
					var mv: Vector2 = f.a.lerp(f.b, 0.5)
					draw_line(mv + Vector2(-5, -5), mv + Vector2(5, 5), Color(0.9, 0.9, 0.9, maxf(0.0, 0.6 - age * 2.0)), 1.2)
				"melee":
					draw_arc(f.a.lerp(f.b, 0.6), 7.0, 0.4, 2.4, 8, Color(1, 1, 1, maxf(0.0, 0.85 - age * 3.0)), 2.0)
				"order_move":
					if age < 0.6:
						draw_circle(f.a, 5.0, Color(0.4, 0.9, 0.4, 0.8 - age))
						draw_arc(f.a, 9.0 + age * 12.0, 0, TAU, 12, Color(0.4, 0.9, 0.4, maxf(0.0, 0.7 - age * 1.2)), 1.5)
				"order_atk":
					if age < 0.6:
						draw_arc(f.a, 9.0 + age * 12.0, 0, TAU, 12, Color(0.95, 0.3, 0.25, maxf(0.0, 0.8 - age * 1.4)), 2.0)

class CursorLayer extends Node2D:
	var view
	func _draw() -> void:
		var w = Session.world
		if w == null:
			return
		var cell: Vector2i = view.mouse_cell()
		if w.in_bounds(cell):
			var pos := Vector2(cell) * TILE
			var ok := true
			var col := Color(1, 1, 1, 0.55)
			if view.mode == view.Mode.BUILD:
				ok = w.can_build_at(cell, view.mode_def)
				col = Color(0.4, 0.95, 0.4, 0.6) if ok else Color(0.95, 0.3, 0.3, 0.6)
				var rc: Rect2 = view.atlas_map.get(Defs.SPRITE_OF_BUILDING.get(view.mode_def, ""), Rect2())
				draw_texture_rect_region(view.atlas_tex, Rect2(pos, Vector2(TILE, TILE)), rc, Color(1, 1, 1, 0.55))
			draw_rect(Rect2(pos, Vector2(TILE, TILE)), col, false, 1.5)
		# 左键框选框
		if view.lmb_down and view.mode == view.Mode.NONE:
			var inv2 := get_canvas_transform().affine_inverse()
			var pa: Vector2 = inv2 * view.lmb_start_screen
			var pb: Vector2 = get_global_mouse_position()
			if (pb - pa).length() > 8.0:
				var r := Rect2(pa, pb - pa).abs()
				draw_rect(r, Color(0.5, 0.9, 0.5, 0.9), false, 1.5)
				draw_rect(r, Color(0.5, 0.9, 0.5, 0.08), true)
