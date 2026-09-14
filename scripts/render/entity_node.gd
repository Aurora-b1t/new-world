extends Node2D
## 单个实体的视觉节点：精灵 + 血条 + 状态标记。

const TILE := 32

var view
var eid := 0
var sprite: Sprite2D
var light: PointLight2D
var cur_sprite_name := ""
var dead := false
var last_pos := Vector2.ZERO
var vel := Vector2.ZERO
var name_label: Label = null
var count_label: Label = null

func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.texture = view.atlas_tex
	sprite.region_enabled = true
	add_child(sprite)
	light = PointLight2D.new()
	light.texture = view.light_tex
	light.enabled = false
	light.energy = 1.1
	light.texture_scale = 2.6
	light.color = Color(1.0, 0.82, 0.5)
	add_child(light)

func update_from(e, w, walk_t: float) -> void:
	var newpos := Vector2(e.rpos.x * TILE, e.rpos.y * TILE)
	vel = (newpos - position)
	position = newpos
	var sname := _sprite_of(e)
	if sname != cur_sprite_name:
		cur_sprite_name = sname
		var rc: Rect2 = view.atlas_map.get(sname, Rect2(0, 0, TILE, TILE))
		sprite.region_rect = rc
	match e.etype:
		"pawn":
			_update_pawn(e, w, walk_t)
		"animal":
			_update_animal(e, w)
		"item":
			_update_item(e)
		"bld":
			_update_bld(e, w)
	queue_redraw()

func _sprite_of(e) -> String:
	match e.etype:
		"pawn":
			if e.faction == 1:
				return "pawn_raider_0"
			return "pawn_governor_0" if e.governor else "pawn_colonist_0"
		"animal":
			return Defs.ANIMAL_SPRITES.get(e.species, "deer")
		"item":
			return e.sprite_name()
		"bld":
			return Defs.SPRITE_OF_BUILDING.get(e.def_id, "b_wall_wood")
	return "it_wood"

func _update_pawn(e, w, walk_t: float) -> void:
	var moving := vel.length() > 0.4
	var frame := 0 if fmod(walk_t, 0.5) < 0.25 else 1
	var base := "pawn_trader" if int(e.faction) == 2 else ("pawn_raider" if e.faction == 1 else ("pawn_governor" if e.governor else "pawn_colonist"))
	var nm := base + ("_%d" % (frame if moving else 0))
	if nm != cur_sprite_name:
		cur_sprite_name = nm
		sprite.region_rect = view.atlas_map.get(nm, sprite.region_rect)
	# 朝向
	if absf(vel.x) > 0.3:
		sprite.flip_h = vel.x < 0
	# 倒地：旋转躺下
	if e.downed:
		sprite.rotation_degrees = 90.0
		sprite.offset = Vector2(4, 0)
	else:
		sprite.rotation_degrees = 0.0
		sprite.offset = Vector2.ZERO
	# 睡觉微透明
	sprite.modulate.a = 0.82 if e.sleeping else 1.0
	# 名牌：殖民者常显，袭击者受伤显血量
	var show_name := int(e.faction) == 0
	var txt := ""
	var col := Color(1, 1, 1, 0.92)
	if show_name:
		txt = ("★" if e.governor else "") + str(e.pname)
		if e.downed:
			col = Color(1, 0.5, 0.4, 0.95)
			txt += " ✚"
		elif e.breaking:
			col = Color(1, 0.75, 0.3, 0.95)
			txt += " ？!"
		elif e.sleeping:
			txt += " ᶻ"
		elif e.drafted:
			col = Color(1, 0.9, 0.4, 0.95)
	_set_label(show_name, txt, col)

func _update_animal(e, w) -> void:
	if absf(vel.x) > 0.3:
		sprite.flip_h = vel.x < 0

func _update_item(e) -> void:
	sprite.position = Vector2.ZERO
	if e.item_id == "_tree":
		sprite.offset = Vector2(0, -3)
	_set_label(false, "")
	_set_count(0)

func _set_label(show: bool, txt: String, col: Color = Color(1, 1, 1, 0.92)) -> void:
	if show and name_label == null:
		name_label = Label.new()
		name_label.add_theme_font_size_override("font_size", 11)
		name_label.add_theme_color_override("font_color", col)
		name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		name_label.add_theme_constant_override("outline_size", 3)
		name_label.position = Vector2(-40, -34)
		name_label.size = Vector2(80, 14)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(name_label)
	if name_label != null:
		name_label.visible = show
		name_label.text = txt
		name_label.add_theme_color_override("font_color", col)

func _set_count(n: int) -> void:
	if n > 1 and count_label == null:
		count_label = Label.new()
		count_label.add_theme_font_size_override("font_size", 10)
		count_label.add_theme_color_override("font_color", Color(1, 1, 0.85, 0.95))
		count_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		count_label.add_theme_constant_override("outline_size", 3)
		count_label.position = Vector2(6, 4)
		count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(count_label)
	if count_label != null:
		count_label.visible = n > 1
		count_label.text = str(n)

func _update_bld(e, w) -> void:
	if e.state == "bp":
		sprite.modulate = Color(1, 1, 1, 0.45)
	else:
		sprite.modulate = Color(1, 1, 1, 1)
	# 火光
	var has_fire: bool = e.state == "ok" and float(Defs.BUILDINGS[e.def_id].get("cook", 0)) > 0
	light.enabled = has_fire
	if has_fire:
		light.energy = 1.0 + sin(Time.get_ticks_msec() * 0.008 + float(e.id)) * 0.15

func _draw() -> void:
	var w = Session.world
	if w == null:
		return
	var e = w.entities.get(eid)
	if e == null:
		return
	# 血条
	var show_hp := false
	var hpr := 0.0
	if e.etype == "pawn" or e.etype == "animal":
		hpr = clampf(float(e.hp) / float(e.max_hp), 0.0, 1.0)
		show_hp = e.hp < e.max_hp - 0.5
	elif e.etype == "bld":
		if e.state == "bp":
			pass
		else:
			hpr = clampf(float(e.hp) / float(Defs.BUILDINGS[e.def_id].hp), 0.0, 1.0)
			show_hp = e.hp < float(Defs.BUILDINGS[e.def_id].hp) - 0.5
	if show_hp:
		var bw := 26.0
		var y := -20.0 if e.etype != "bld" else -12.0
		draw_rect(Rect2(-bw / 2.0, y, bw, 3.4), Color(0.1, 0.1, 0.1, 0.75))
		var col := Color(0.4, 0.85, 0.35) if hpr > 0.5 else (Color(0.95, 0.75, 0.2) if hpr > 0.25 else Color(0.9, 0.25, 0.2))
		draw_rect(Rect2(-bw / 2.0, y, bw * hpr, 3.4), col)
	# 征召圈
	if e.etype == "pawn" and e.faction == 0 and e.drafted:
		draw_arc(Vector2(0, 6), 12.0, 0, TAU, 20, Color(0.95, 0.85, 0.25, 0.9), 1.6)
	# 选中框
	if view.selection.has(eid):
		var col := Color(1, 1, 1, 0.9)
		if e.etype == "pawn" and e.faction == 1:
			col = Color(0.95, 0.35, 0.3, 0.9)
		draw_arc(Vector2(0, 6), 13.5, 0, TAU, 20, col, 1.4)
	# 蓝图施工框
	if e.etype == "bld" and e.state == "bp":
		var rc: Rect2 = view.atlas_map.get("frame_overlay", Rect2())
		draw_texture_rect_region(view.atlas_tex, Rect2(Vector2(-16, -16), Vector2(TILE, TILE)), rc)
		# 进度弧
		if e.build_progress > 0.01:
			draw_arc(Vector2(0, 0), 17.0, -PI / 2.0, -PI / 2.0 + TAU * float(e.build_progress), 14, Color(0.5, 0.9, 0.5, 0.9), 2.0)
