extends Node2D

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 游戏世界渲染：瓦片地图、实体节点、镜头、选择框、指令、特效、昼夜。

const TILE := 32
const TU := preload("res://scripts/ui/theme_util.gd")
const ENode := preload("res://scripts/render/entity_node.gd")
const SpriteOverride := preload("res://scripts/render/sprite_override.gd")

enum Mode { NONE, BUILD, ZONE_STOCK, ZONE_FARM, CHOP, MINE, HUNT, DECON, CANCEL, FORAGE, PASTURE, FISH, ZONE_AREA }

var atlas_tex: Texture2D
var atlas_map: Dictionary = {}          # name -> Rect2
var atlas_cell: Dictionary = {}         # name -> Vector2i（atlas 图块坐标）
var tile_set_res: TileSet = null
var tile_layer: TileMapLayer
var flora_layer: TileMapLayer = null    # 静态植被合批层（树/灌木/巨石）
var floor_layer: Node2D = null
var zone_layer: Node2D
var entity_layer: Node2D
var fx_layer: Node2D
var cursor_layer: Node2D
var night: CanvasModulate
var camera: Camera2D

var ent_nodes := {}                     # entity_id -> ENode（仅动态实体）
var flora_tiles := {}                   # cell -> sprite name（避免重复 set_cell）
var floor_ids := {}                     # bld_id -> cell（地板建筑缓存，避免每帧全表遍历）
var pick_pawns: Array = []              # 拾取缓存（每帧刷新一次）
var pick_animals: Array = []
var pick_cache_ms := -1
var mode: int = Mode.NONE
var mode_def := ""                      # 建筑def / 作物crop
var paint_cells: Array = []             # 框选拖动中的格子（预览用）
var drag_paint := false                 # 左键拖拽批量绘制中
var paint_start := Vector2i.ZERO
var paint_now := Vector2i.ZERO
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

## 解析基础图集（Phase 6）：若覆盖目录提供尺寸一致的整张 atlas.png，则整体替换，
## 这样地形/地板等 TileMapLayer 图块也能被手绘图集覆盖。
func resolve_atlas() -> Texture2D:
	var base: Texture2D = load("res://assets/sprites/atlas.png")
	var ov: Texture2D = SpriteOverride.full_atlas()
	if ov != null and base != null and ov.get_size() == base.get_size():
		return ov
	return base

## 解析一个精灵键的绘制帧（Phase 6 外部像素覆盖）：
## 优先 user://assets/override/<key>.png，其次 res://assets/override/<key>.png，
## 最后回退程序化图集。返回 {tex, region, scale, override}。
func sprite_frame(key: String) -> Dictionary:
	var ov: Texture2D = SpriteOverride.get_tex(key)
	if ov != null:
		var sz: Vector2 = ov.get_size()
		var sc := Vector2(TILE / maxf(sz.x, 1.0), TILE / maxf(sz.y, 1.0))
		return {"tex": ov, "region": Rect2(Vector2.ZERO, sz), "scale": sc, "override": true}
	return {"tex": atlas_tex, "region": atlas_map.get(key, Rect2(0, 0, TILE, TILE)),
		"scale": Vector2.ONE, "override": false}

## 该精灵键是否存在（外部覆盖或程序化图集）
func has_sprite(key: String) -> bool:
	return SpriteOverride.has(key) or atlas_map.has(key)

## 在 CanvasItem 的 _draw 里画一个精灵键（自动处理外部覆盖与拉伸）
func draw_sprite(ci: CanvasItem, key: String, dest: Rect2, mod := Color.WHITE) -> void:
	var fr := sprite_frame(key)
	ci.draw_texture_rect_region(fr.tex, dest, fr.region, mod)
func _ready() -> void:
	SpriteOverride.reload()
	atlas_tex = resolve_atlas()
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/atlas.json"))
	for k in data:
		atlas_map[k] = Rect2(float(data[k][0]) * TILE, float(data[k][1]) * TILE, TILE, TILE)
		atlas_cell[k] = Vector2i(int(data[k][0]), int(data[k][1]))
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
	flora_tiles.clear()
	floor_ids.clear()
	selection.clear()
	fx_local.clear()
	pick_pawns.clear()
	pick_animals.clear()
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
	# 地形 / 植被 / 地板三层共用同一个 TileSet（图集里所有 32×32 图块都建 tile）
	tile_set_res = TileSet.new()
	tile_set_res.tile_size = Vector2i(TILE, TILE)
	var src := TileSetAtlasSource.new()
	src.texture = atlas_tex
	src.texture_region_size = Vector2i(TILE, TILE)
	for nm in atlas_cell:
		src.create_tile(atlas_cell[nm])
	tile_set_res.add_source(src, 0)
	tile_layer = TileMapLayer.new()
	tile_layer.tile_set = tile_set_res
	add_child(tile_layer)
	# 植被层紧贴地形之上、地板与实体之下：静态植被合批渲染，不再生成 3,700+ 节点
	flora_layer = TileMapLayer.new()
	flora_layer.tile_set = tile_set_res
	add_child(flora_layer)
	for y in w.size.y:
		for x in w.size.x:
			var cell := Vector2i(x, y)
			var terr2: int = w.terrain[w.idx(cell)]
			var names: Array = Defs.TERRAIN_TILES[terr2]
			var vi: int = (x * 7 + y * 13 + terr2) % names.size()
			var nm2: String = names[vi]
			if atlas_cell.has(nm2):
				tile_layer.set_cell(cell, 0, atlas_cell[nm2])
	# 静态植被与地板：重建时一次性全量铺设，之后只按变更队列增量更新
	for e in w.entities.values():
		if e.etype == "item":
			if w._is_static_flora(str(e.item_id)):
				_set_flora_tile(e.cell, e.sprite_name())
		elif e.etype == "bld" and bool(Defs.BUILDINGS[e.def_id].get("floor", false)):
			floor_ids[e.id] = e.cell
	w.flora_changed.clear()
	w.floor_changed.clear()
	if floor_layer != null:
		floor_layer.queue_redraw()
	if OS.get_environment("NW_DEBUG") != "":
		print("[tilemap] terrain=", tile_layer.get_used_cells().size(),
			" flora=", flora_layer.get_used_cells().size(),
			" floors=", floor_ids.size())

## 更新一格植被图块（kind 为空表示清除）
func _set_flora_tile(c: Vector2i, sprite: String) -> void:
	if sprite == "":
		if flora_tiles.has(c):
			flora_tiles.erase(c)
			flora_layer.erase_cell(c)
		return
	if str(flora_tiles.get(c, "")) == sprite:
		return
	if not atlas_cell.has(sprite):
		return
	flora_tiles[c] = sprite
	flora_layer.set_cell(c, 0, atlas_cell[sprite])

## 消费世界侧变更队列：植被增删/结果状态、地板增删
func _consume_world_changes(w) -> void:
	if not w.flora_changed.is_empty():
		for ch in w.flora_changed:
			var cell: Vector2i = ch[0]
			var kind: String = str(ch[1])
			if kind == "":
				_set_flora_tile(cell, "")
			else:
				var e = w.item_index.get(cell, {}).get(kind)
				_set_flora_tile(cell, e.sprite_name() if e != null else kind)
		w.flora_changed.clear()
	if not w.floor_changed.is_empty():
		for ch2 in w.floor_changed:
			var cell2: Vector2i = ch2[0]
			var def: String = str(ch2[1])
			# 清掉该格旧地板缓存，再登记新地板
			for fid in floor_ids.keys():
				if floor_ids[fid] == cell2:
					floor_ids.erase(fid)
			if def != "":
				var bid: int = int(w.floor_cell.get(cell2, 0))
				if bid != 0 and w.entities.has(bid):
					floor_ids[bid] = cell2
		w.floor_changed.clear()
		if floor_layer != null:
			floor_layer.queue_redraw()

# ---------------------------------------------------------------- 每帧
func _process(delta: float) -> void:
	var w = Session.world
	if w == null or camera == null:
		return
	walk_t += delta
	_camera_input(delta)
	_consume_world_changes(w)
	_refresh_pick_cache(w)
	hover_entity = _pick_entity_at(w, mouse_cell())
	_sync_entities(w, delta)
	_apply_fx(delta)
	_update_night(w)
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
			# Alt+左键：地图标记（联机时队友可见）
			if mb.alt_pressed:
				Net.send_ping(mouse_cell())
				Session.alert.emit("已标记地图位置（队友可见）", "info")
				get_viewport().set_input_as_handled()
				return
			if mode != Mode.NONE:
				drag_paint = true
				paint_start = mouse_cell()
				paint_now = paint_start
				paint_cells = _cells_in_rect(paint_start, paint_now)
				get_viewport().set_input_as_handled()
			else:
				lmb_down = true
				lmb_start_screen = mb.position
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			if mode != Mode.NONE:
				if drag_paint:
					drag_paint = false
					_commit_paint(w)
					paint_cells.clear()
				get_viewport().set_input_as_handled()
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
			_right_click(w, mb.position)
			# P0-03：game_view 晚于 ui_layer 入树，若不标记已处理，同一次点击会继续
			# 派发给 context_menu._unhandled_input() 立刻把刚打开的菜单关掉。
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if dragging and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			camera.position -= (mm.position - drag_start) / camera.zoom.x
			drag_start = mm.position
		if mode != Mode.NONE and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and drag_paint:
			paint_now = mouse_cell()
			paint_cells = _cells_in_rect(paint_start, paint_now)
	elif event is InputEventKey and event.pressed:
		var ke := event as InputEventKey
		# 输入框聚焦时不吃快捷键（聊天/筛选里打字不应触发征召与暂停）
		if ke.echo or _text_input_focused():
			return
		var k := ke.keycode
		# 快捷键全部走 AppSettings 的可自定义映射（Sprint C）
		if k == AppSettings.key_of("pause"):
			Session.request_command({"op": "speed", "v": 0 if w.speed > 0 else 1})
			get_viewport().set_input_as_handled()
		elif k == AppSettings.key_of("speed1"):
			Session.request_command({"op": "speed", "v": 1})
		elif k == AppSettings.key_of("speed2"):
			Session.request_command({"op": "speed", "v": 2})
		elif k == AppSettings.key_of("speed3"):
			Session.request_command({"op": "speed", "v": 3})
		elif k == AppSettings.key_of("draft"):
			_toggle_draft()
			get_viewport().set_input_as_handled()
		elif k == AppSettings.key_of("colonists"):
			var hud2 = get_tree().root.get_node_or_null("Main").hud
			if hud2 != null:
				hud2.toggle_priority()
			get_viewport().set_input_as_handled()
		elif k == AppSettings.key_of("ping"):
			Net.send_ping(cell_at_screen(get_viewport().get_mouse_position()))
			Session.alert.emit("已标记地图位置（队友可见）", "info")
			get_viewport().set_input_as_handled()
		elif k == AppSettings.key_of("help"):
			var hud2 = get_tree().root.get_node_or_null("Main").hud
			if hud2 != null:
				hud2.help_overlay.toggle()
			get_viewport().set_input_as_handled()
		elif k == AppSettings.key_of("menu") and mode != Mode.NONE:
			mode = Mode.NONE
			get_viewport().set_input_as_handled()

## 是否有文本输入控件正在接收键盘（快捷键盘事件不应抢占）
func _text_input_focused() -> bool:
	var fo: Control = get_viewport().gui_get_focus_owner()
	return fo is LineEdit or fo is TextEdit

func mouse_cell() -> Vector2i:
	var m := get_global_mouse_position()
	return Vector2i(int(floor(m.x / TILE)), int(floor(m.y / TILE)))

## 屏幕坐标 → 格子（必须用事件自带的 position：合成事件/回放输入不会更新鼠标位置）
func cell_at_screen(pos: Vector2) -> Vector2i:
	var wp: Vector2 = get_canvas_transform().affine_inverse() * pos
	return Vector2i(int(floor(wp.x / TILE)), int(floor(wp.y / TILE)))

# ---------------------------------------------------------------- 放置/绘制模式
func enter_mode(m: int, def := "") -> void:
	mode = m
	mode_def = def

## 计算矩形范围内的全部格子（夹在地图内）
func _cells_in_rect(a: Vector2i, b: Vector2i) -> Array:
	var w = Session.world
	if w == null:
		return []
	var x0: int = mini(a.x, b.x)
	var x1: int = maxi(a.x, b.x)
	var y0: int = mini(a.y, b.y)
	var y1: int = maxi(a.y, b.y)
	x0 = clampi(x0, 0, w.size.x - 1)
	x1 = clampi(x1, 0, w.size.x - 1)
	y0 = clampi(y0, 0, w.size.y - 1)
	y1 = clampi(y1, 0, w.size.y - 1)
	var out: Array = []
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			out.append(Vector2i(x, y))
	return out

## 松手时一次性提交矩形框内的全部操作（原先逐格 RPC，快速拖动会漏格）
func _commit_paint(w) -> void:
	if paint_cells.is_empty():
		return
	var cells: Array = []
	for c in paint_cells:
		cells.append([c.x, c.y])
	var start: Vector2i = paint_cells[0]
	match mode:
		Mode.BUILD:
			Session.request_command({"op": "build", "def": mode_def, "cells": cells})
		Mode.ZONE_STOCK:
			Session.request_command({"op": "zone_stock", "cells": cells, "on": true})
		Mode.ZONE_FARM:
			Session.request_command({"op": "zone_farm", "cells": cells, "on": true, "crop": mode_def})
		Mode.CHOP:
			Session.request_command({"op": "chop", "cells": cells, "on": true})
		Mode.MINE:
			Session.request_command({"op": "mine", "cells": cells, "on": true})
		Mode.FORAGE:
			Session.request_command({"op": "forage", "cells": cells, "on": true})
		Mode.PASTURE:
			Session.request_command({"op": "zone_pasture", "cells": cells, "on": true})
		Mode.ZONE_AREA:
			Session.request_command({"op": "zone_area", "cells": cells, "on": true})
		Mode.FISH:
			# 捕鱼点画在水面格上（水不可通行，pawn 会站到岸边）
			Session.request_command({"op": "fish", "cells": cells, "on": true})
		Mode.DECON:
			var ids: Array = []
			for c in paint_cells:
				if w.bld_cell.has(c):
					ids.append(int(w.bld_cell[c]))
				if w.floor_cell.has(c):
					ids.append(int(w.floor_cell[c]))
			if not ids.is_empty():
				Session.request_command({"op": "decon", "ids": ids, "on": true})
		Mode.CANCEL:
			for op_name in ["chop", "mine", "forage", "clear_bush", "zone_stock",
					"zone_farm", "zone_pasture", "zone_area", "fish"]:
				Session.request_command({"op": op_name, "cells": cells, "on": false, "crop": "corn"})
			var ids2: Array = []
			for c2 in paint_cells:
				if w.bld_cell.has(c2):
					ids2.append(int(w.bld_cell[c2]))
				if w.floor_cell.has(c2):
					ids2.append(int(w.floor_cell[c2]))
			if not ids2.is_empty():
				Session.request_command({"op": "decon", "ids": ids2, "on": false})
		Mode.HUNT:
			var tgt = _pick_entity_at(w, start)
			if tgt != null and tgt.etype == "animal":
				Session.request_command({"op": "hunt", "id": tgt.id, "on": true})
				push_local_fx("order_atk", Vector2(start) * TILE + Vector2(16, 16))

func _right_click(w, screen_pos: Vector2) -> void:
	if mode != Mode.NONE:
		mode = Mode.NONE
		return
	var cell := cell_at_screen(screen_pos)
	var target = _pick_entity_at(w, cell)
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
	var cell := cell_at_screen(screen_pos)
	var e = _pick_entity_at(w, cell)
	selection.clear()
	if e != null:
		selection.append(e.id)
		if e.etype == "pawn" and e.faction == 0:
			pass
	elif Input.is_key_pressed(KEY_SHIFT):
		pass
	hud_refresh_selection()

## 每帧刷新一次拾取缓存：只收集人物/动物（<40），不再遍历全表 3,700+ 实体
func _refresh_pick_cache(w) -> void:
	var now := Time.get_ticks_msec()
	if now == pick_cache_ms:
		return
	pick_cache_ms = now
	pick_pawns.clear()
	pick_animals.clear()
	var src: Array = w.dynamic_ids.keys()
	for id in src:
		var e = w.entities.get(int(id))
		if e == null:
			continue
		if e.etype == "pawn":
			pick_pawns.append(e)
		elif e.etype == "animal":
			pick_animals.append(e)

func _pick_entity_at(w, cell: Vector2i):
	# 人物/动物按视觉位置（可能处于两格之间）判定；建筑/物品按格子 O(1) 查索引。
	# 原先每帧遍历 3,700+ 实体是帧率崩溃的主因之一。
	var best = null
	var best_pri := -1
	var best_d := 1e18
	var click_px: Vector2 = Vector2(cell) * TILE + Vector2(TILE * 0.5, TILE * 0.5)
	var lists: Array = [pick_pawns, pick_animals]
	var pris: Array = [4, 3]
	for li in 2:
		for e in lists[li]:
			if e.etype == "pawn" and (e.dead or bool(e.get("leaving"))):
				continue
			if e.etype == "animal" and float(e.hp) <= 0.0:
				continue
			var c: Vector2 = Vector2(e.rpos.x * TILE, e.rpos.y * TILE)
			var d: float = c.distance_to(click_px)
			if d > TILE * 0.72:
				continue
			if int(pris[li]) > best_pri or (int(pris[li]) == best_pri and d < best_d):
				best_pri = int(pris[li])
				best_d = d
				best = e
	# 建筑：格子索引直查
	var bid: int = int(w.bld_cell.get(cell, 0))
	if bid != 0:
		var b = w.entities.get(bid)
		if b != null and best_pri < 2:
			best_pri = 2
			best = b
	# 地板层：与其他都未命中时可选（便于右键拆除/查看）
	if best_pri < 2 and w.floor_cell.has(cell):
		var fl = w.entities.get(int(w.floor_cell[cell]))
		if fl != null and best_pri < 1:
			best = fl
			best_pri = 0
	# 物品/植被：同格可混放多堆，优先非植被（物资）再植被
	if best_pri < 2:
		var cell_map: Dictionary = w.item_index.get(cell, {})
		var chosen = null
		var chosen_pri := -1
		for iid in cell_map:
			var e2 = cell_map[iid]
			if e2 == null or not is_instance_valid(e2) or not w.entities.has(e2.id):
				continue
			var pri2: int = 0 if str(iid).begins_with("_") else 1
			if pri2 > chosen_pri:
				chosen_pri = pri2
				chosen = e2
		if chosen != null:
			best = chosen
			best_pri = chosen_pri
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
## 只为动态实体维护节点（人/动物/建筑/地面物资，通常 <200 个）；
## 静态植被已由 FloraTileMapLayer 合批渲染，场景树规模从 3,800+ 降到 <200。
func _sync_entities(w, delta: float) -> void:
	for id in w.dynamic_ids.keys():
		var e = w.entities.get(int(id))
		if e == null:
			continue
		# P1-17：地板由 FloorLayer 专门绘制，绝不能再建 ENode——
		# 否则地板会在 entity_layer 上再画一遍，盖住农田/储物区以及站在格上半部的人物。
		if e.etype == "bld" and bool(Defs.BUILDINGS.get(e.def_id, {}).get("floor", false)):
			continue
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
	# v2.8：被扛在肩上的人（救援/押送）跟随搬运者并探出半个身位，画出「背着走」的观感
	var carried: Dictionary = carried_map(w)
	for cid in carried:
		var cn = ent_nodes.get(int(cid))
		var kn = ent_nodes.get(int(carried[cid]))
		if cn == null or kn == null:
			continue
		cn.position = kn.position + carry_offset(float(kn.vel.x))
	# v2.10：囚车押送队列——随车俘虏在看守身后排开
	var chains: Dictionary = chain_map(w)
	for cid2 in chains:
		var info: Array = chains[cid2]
		var cn2 = ent_nodes.get(int(cid2))
		var kn2 = ent_nodes.get(int(info[0]))
		if cn2 == null or kn2 == null:
			continue
		cn2.position = kn2.position + chain_offset(float(kn2.vel.x), int(info[1]))
	for id in ent_nodes.keys():
		if not w.entities.has(id):
			ent_nodes[id].queue_free()
			ent_nodes.erase(id)

## 被搬运者 id -> 搬运者 id（救援与押送共用 carrying_pawn）
static func carried_map(w) -> Dictionary:
	var out := {}
	if w == null:
		return out
	for p in w.pawn_list:
		if p == null or p.dead:
			continue
		if int(p.carrying_pawn) != 0:
			out[int(p.carrying_pawn)] = int(p.id)
	return out

## 被扛者的相对偏移：朝右走时背在左侧，朝左走时背在右侧
static func carry_offset(carrier_vel_x: float) -> Vector2:
	return Vector2(-11.0 if carrier_vel_x >= 0.0 else 11.0, 4.0)

## 囚车押送队列：随车俘虏 id -> [看守 id, 队列序号]（v2.10）
static func chain_map(w) -> Dictionary:
	var out := {}
	if w == null:
		return out
	for gid in w.escort_chains:
		var ids: Array = w.escort_chains[gid]
		for i in ids.size():
			out[int(ids[i])] = [int(gid), i]
	return out

## 随车俘虏的相对偏移：跟在看守身后（与行进方向相反），序号越大越靠后
static func chain_offset(carrier_vel_x: float, index: int) -> Vector2:
	var dir: float = -1.0 if carrier_vel_x >= 0.0 else 1.0
	return Vector2(dir * (20.0 + 13.0 * float(index)), 5.0)

func _apply_fx(delta: float) -> void:
	var w = Session.world
	# 权威端/副本端的新特效进入本地队列（render_fx 与联机 net_fx 分离消费）
	if w != null:
		for f in w.render_fx:
			fx_local.append({"k": f.k, "a": f.a * TILE, "b": f.b * TILE if f.has("b") else Vector2.ZERO,
				"p": float(f.get("p", 0.0)), "born": Time.get_ticks_msec()})
			# 战斗/建造/手术音效：带节流，避免齐射刷爆音轨
			match str(f.k):
				"shot":
					Sfx.play_fx("shot")
				"arrow":
					Sfx.play_fx("arrow")
				"hit":
					Sfx.play_fx("hit")
				"build":
					# P1-21：建造音效此前从未播放（合成好了却没人调用）
					Sfx.play("build", 0.9)
				"surgery", "surgery_start":
					Sfx.play_fx("surgery", 0.65)
				"surgery_done":
					Sfx.play("ok", 0.7)
				"ceremony":
					Sfx.play("ok", 0.8)
		w.render_fx.clear()
	var now := Time.get_ticks_msec()
	while fx_local.size() > 0 and now - int(fx_local[0].born) > 900:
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
## 地板图层：压在瓦片之上、实体之下（地板是贴地装饰）。仅遍历地板缓存，不再每帧全表扫描。
class FloorLayer extends Node2D:
	var view
	func _draw() -> void:
		var w = Session.world
		if w == null:
			return
		for bid in view.floor_ids.keys():
			var e = w.entities.get(int(bid))
			if e == null or e.etype != "bld":
				continue
			var col := Color(1, 1, 1, 0.5) if e.state == "bp" else Color(1, 1, 1, 1)
			view.draw_sprite(self, Defs.SPRITE_OF_BUILDING.get(e.def_id, ""),
					Rect2(Vector2(e.cell) * view.TILE, Vector2(view.TILE, view.TILE)), col)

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
			view.draw_sprite(self, "f_soil", Rect2(pos, Vector2(TILE, TILE)))
			if z.sown and z.crop != "":
				var g: float = float(z.g)
				var stage := 0
				if g > 0.75:
					stage = 2
				elif g > 0.35:
					stage = 1
				var cn: String = "crop_%s_%d" % [str(z.crop), stage]
				view.draw_sprite(self, cn, Rect2(pos, Vector2(TILE, TILE)))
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
		# 安全区：绿色半透明底纹（避难时平民会躲进来）
		for c in w.activity_area:
			var ap := Vector2(c) * TILE
			draw_rect(Rect2(ap, Vector2(TILE, TILE)), Color(0.35, 0.85, 0.5, 0.14), true)
			draw_rect(Rect2(ap, Vector2(TILE, TILE)), Color(0.40, 0.90, 0.55, 0.40), false, 1.0)
		if w.shelter:
			for c in w.activity_area:
				var sp := Vector2(c) * TILE
				draw_rect(Rect2(sp + Vector2(3, 3), Vector2(5, 2)), Color(0.9, 0.95, 0.6, 0.8))
		# 野火：燃烧树覆盖层+橙色警报框
		for c in w.fires:
			var fp := Vector2(c) * TILE
			view.draw_sprite(self, "fx_fire", Rect2(fp, Vector2(TILE, TILE)))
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
		# v2.7 牢房与押送：囚床（暗红底 + 铁栏）与在押俘虏（红色脉冲圈）
		for bid2 in w.prison_beds:
			var pb = w.entities.get(int(bid2))
			if pb == null or pb.etype != "bld":
				continue
			var bp := Vector2(pb.cell) * TILE
			draw_rect(Rect2(bp, Vector2(TILE, TILE)), Color(0.55, 0.12, 0.12, 0.20), true)
			draw_rect(Rect2(bp, Vector2(TILE, TILE)), Color(0.85, 0.35, 0.28, 0.65), false, 1.4)
			for i in 3:
				var bx: float = bp.x + 7.0 + float(i) * 9.0
				draw_line(Vector2(bx, bp.y + 5.0), Vector2(bx, bp.y + 27.0), Color(0.9, 0.85, 0.75, 0.5), 1.5)
		var cpulse := 0.5 + 0.25 * sin(Time.get_ticks_msec() * 0.004)
		for cpid in w.captives:
			var ce = w.entities.get(int(cpid))
			if ce == null or ce.dead:
				continue
			var ccp := Vector2(ce.rpos.x * TILE + TILE * 0.5, ce.rpos.y * TILE + TILE * 0.5)
			draw_arc(ccp, TILE * 0.55, 0, TAU, 20, Color(0.95, 0.35, 0.25, cpulse), 1.8)
		# v2.10 囚车押送队列：看守身后拖着囚车，绳索连到每名随车俘虏
		for gid3 in w.escort_chains:
			var ge2 = w.entities.get(int(gid3))
			if ge2 == null or ge2.dead or (w.escort_chains[gid3] as Array).is_empty():
				continue
			var gn = view.ent_nodes.get(int(gid3))
			if gn == null:
				continue
			var dirx: float = -1.0 if float(gn.vel.x) >= 0.0 else 1.0
			var cart_pos: Vector2 = gn.position + Vector2(dirx * 27.0, 3.0)
			view.draw_sprite(self, "b_prison_cart",
				Rect2(cart_pos - Vector2(TILE, TILE) * 0.5, Vector2(TILE, TILE)), Color(1, 1, 1, 0.92))
			for xid in w.escort_chains[gid3]:
				var xn = view.ent_nodes.get(int(xid))
				if xn != null:
					draw_line(gn.position, xn.position, Color(0.78, 0.64, 0.40, 0.9), 1.6)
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
						var ss: float = 0.5 + age * 4.0
						var sz: float = 22.0 * ss
						view.draw_sprite(self, "fx_flash", Rect2(f.a - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), Color(1, 1, 0.8, 0.9 - age * 5.0))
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
				# v2.7 手术动画：器械就位 → 每秒脉冲（带进度弧）→ 绿色完成十字
				"surgery_start":
					var ss2: float = maxf(0.0, 1.0 - age * 1.6)
					draw_arc(f.a, 8.0 + age * 26.0, 0, TAU, 20, Color(0.85, 0.95, 1.0, ss2), 2.0)
					draw_line(f.a + Vector2(-8, 0), f.a + Vector2(8, 0), Color(1, 1, 1, ss2), 2.2)
					draw_line(f.a + Vector2(0, -8), f.a + Vector2(0, 8), Color(1, 1, 1, ss2), 2.2)
				"surgery":
					var sa: float = maxf(0.0, 1.0 - age * 1.7)
					var spr: float = clampf(float(f.get("p", 0.0)), 0.0, 1.0)
					draw_line(f.a + Vector2(-5, 0), f.a + Vector2(5, 0), Color(0.95, 0.97, 1.0, sa), 2.0)
					draw_line(f.a + Vector2(0, -5), f.a + Vector2(0, 5), Color(0.95, 0.97, 1.0, sa), 2.0)
					draw_arc(f.a, 14.0 + age * 10.0, 0, TAU, 18, Color(0.80, 0.88, 1.0, sa * 0.7), 1.2)
					if spr > 0.0:
						draw_arc(f.a, 17.0, -PI / 2.0, -PI / 2.0 + TAU * spr, 24,
							Color(0.45, 0.90, 0.55, 0.9), 2.4)
				"surgery_done":
					var sd: float = maxf(0.0, 1.0 - age * 1.3)
					draw_arc(f.a, 10.0 + age * 22.0, 0, TAU, 22, Color(0.40, 0.95, 0.50, sd), 2.6)
					draw_line(f.a + Vector2(-7, 0), f.a + Vector2(7, 0), Color(0.6, 1.0, 0.65, sd), 3.0)
					draw_line(f.a + Vector2(0, -7), f.a + Vector2(0, 7), Color(0.6, 1.0, 0.65, sd), 3.0)
				# v2.7 越狱/危险警报：双重红色扩散波
				"alarm":
					var al: float = maxf(0.0, 1.0 - age * 1.15)
					draw_arc(f.a, 10.0 + age * 30.0, 0, TAU, 24, Color(1.0, 0.30, 0.20, al), 2.6)
					draw_arc(f.a, 6.0 + age * 18.0, 0, TAU, 20, Color(1.0, 0.50, 0.25, al * 0.7), 1.6)
				# v2.10 节庆演出：开场金色扩散环 / 飘起的音符 / 落幕的彩色烟花
				"ceremony":
					var ca: float = maxf(0.0, 1.0 - age * 1.1)
					draw_arc(f.a, 14.0 + age * 46.0, 0, TAU, 28, Color(1.0, 0.85, 0.35, ca), 2.6)
					draw_arc(f.a, 8.0 + age * 26.0, 0, TAU, 22, Color(1.0, 0.95, 0.70, ca * 0.7), 1.6)
				"note":
					var na: float = maxf(0.0, 1.0 - age * 1.25)
					var np: Vector2 = f.a + Vector2(sin(age * 6.0 + f.a.x) * 5.0, -age * 26.0)
					draw_circle(np, 3.2, Color(1.0, 0.90, 0.45, na))
					draw_line(np + Vector2(3, 0), np + Vector2(3, -9), Color(1.0, 0.90, 0.45, na), 1.6)
				"firework":
					var fa: float = maxf(0.0, 1.0 - age * 1.4)
					var fcols: Array = [Color(1.0, 0.45, 0.35), Color(0.45, 0.85, 1.0),
						Color(1.0, 0.90, 0.40), Color(0.60, 1.0, 0.60)]
					for i in 8:
						var ang: float = TAU / 8.0 * float(i) + f.a.x * 0.1
						var fd: Vector2 = Vector2(cos(ang), sin(ang)) * (6.0 + age * 30.0)
						var fc: Color = fcols[i % fcols.size()]
						draw_circle(f.a + fd, 2.2, Color(fc.r, fc.g, fc.b, fa))

class CursorLayer extends Node2D:
	var view
	func _draw() -> void:
		var w = Session.world
		if w == null:
			return
		var cell: Vector2i = view.mouse_cell()
		# 拖拽批量绘制：整体虚线框 + 每格蓝图预览 + 格数提示
		if view.drag_paint and not view.paint_cells.is_empty():
			var a: Vector2i = view.paint_start
			var b: Vector2i = view.paint_now
			var r0 := Vector2(mini(a.x, b.x), mini(a.y, b.y)) * TILE
			var r1 := Vector2(maxi(a.x, b.x), maxi(a.y, b.y)) * TILE + Vector2(TILE, TILE)
			var rect := Rect2(r0, r1 - r0)
			draw_rect(rect, Color(0.45, 0.9, 0.45, 0.10), true)
			draw_rect(rect, Color(0.5, 0.95, 0.5, 0.85), false, 1.6)
			var n: int = view.paint_cells.size()
			if view.mode == view.Mode.BUILD and n <= 400:
				var okc := Color(1, 1, 1, 0.5)
				for c in view.paint_cells:
					okc = Color(0.45, 0.95, 0.45, 0.35) if w.can_build_at(c, view.mode_def) else Color(0.95, 0.3, 0.3, 0.35)
					view.draw_sprite(self, Defs.SPRITE_OF_BUILDING.get(view.mode_def, ""), Rect2(Vector2(c) * TILE, Vector2(TILE, TILE)), okc)
			elif view.mode == view.Mode.ZONE_STOCK or view.mode == view.Mode.PASTURE \
					or view.mode == view.Mode.ZONE_FARM or view.mode == view.Mode.ZONE_AREA:
				for c2 in view.paint_cells:
					draw_rect(Rect2(Vector2(c2) * TILE, Vector2(TILE, TILE)), Color(0.45, 0.85, 0.95, 0.18), true)
			if n > 1:
				var f := ThemeDB.fallback_font
				draw_string(f, r0 + Vector2(4, -4), "%d 格" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 1, 0.85, 0.95))
		# Sprint C：世界空间的地图标记脉冲圈（本地与队友都可见）
		var now_ms := Time.get_ticks_msec()
		for pg in Net.pings:
			var pcell: Vector2i = pg.get("cell", Vector2i.ZERO)
			var left: float = float(int(pg.get("until", 0)) - now_ms) / 3000.0
			if left <= 0.0:
				continue
			var pcol: Color = pg.get("color", Color(1, 0.9, 0.4))
			var center := Vector2(pcell) * TILE + Vector2(TILE * 0.5, TILE * 0.5)
			var rad: float = TILE * (0.7 + (1.0 - left) * 1.8)
			draw_arc(center, rad, 0.0, TAU, 28, Color(pcol.r, pcol.g, pcol.b, left), 2.0)
			draw_circle(center, 2.5, Color(pcol.r, pcol.g, pcol.b, left))
		# 队友视角框（联机协作）
		for pid in Net.peer_cursors:
			var cur: Dictionary = Net.peer_cursors[pid]
			var ccell: Vector2i = cur.get("cell", Vector2i.ZERO)
			var ccol: Color = Net.COLORS[int(cur.get("color", 0)) % Net.COLORS.size()]
			draw_rect(Rect2(Vector2(ccell) * TILE, Vector2(TILE * 12, TILE * 7)),
				Color(ccol.r, ccol.g, ccol.b, 0.5), false, 1.4)
		if w.in_bounds(cell):
			var pos := Vector2(cell) * TILE
			var ok := true
			var col := Color(1, 1, 1, 0.55)
			if view.mode == view.Mode.BUILD:
				ok = w.can_build_at(cell, view.mode_def)
				col = Color(0.4, 0.95, 0.4, 0.6) if ok else Color(0.95, 0.3, 0.3, 0.6)
				view.draw_sprite(self, Defs.SPRITE_OF_BUILDING.get(view.mode_def, ""), Rect2(pos, Vector2(TILE, TILE)), Color(1, 1, 1, 0.55))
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
