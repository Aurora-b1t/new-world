extends Node2D

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")
const PawnLook := preload("res://scripts/render/pawn_look.gd")

## 单个动态实体的视觉节点：精灵 + 血条 + 状态标记。
## 性能要点（v1.2.1）：
##   1. 只有人/动物/建筑/地面物资才有节点，静态植被由 FloraTileMapLayer 合批渲染；
##   2. PointLight2D 仅在已建成且 light>0 的建筑上按需创建；
##   3. 自绘内容（血条/选中圈/蓝图框）用视觉签名去重，状态没变就不 queue_redraw。

const TILE := 32
## 同格多堆物资的固定错位（与 world.STOCK_CELL_STACKS 上限 4 对应）
const ITEM_SLOT_OFFS := [Vector2(0, 0), Vector2(9, -5), Vector2(-9, 5), Vector2(9, 7), Vector2(-10, -6)]

var view
var eid := 0
var sprite: Sprite2D
var light: PointLight2D = null
var cur_sprite_name := ""
var dead := false
var last_pos := Vector2.ZERO
var vel := Vector2.ZERO
var name_label: Label = null
var count_label: Label = null
var gear: Sprite2D = null
var bubble_label: Label = null
var _bubble_sig := ""
var layers: Array = []          # 分层外观（Phase 6）：body/clothes/head/hair/hat
var _layer_sig := ""
var _gear_sig := ""
var _vis_sig := ""
var _name_sig := ""
var _count_sig := -9999

func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.texture = view.atlas_tex
	sprite.region_enabled = true
	add_child(sprite)
	for i in PawnLook.LAYER_ORDER.size():
		var ls := Sprite2D.new()
		ls.region_enabled = true
		ls.visible = false
		add_child(ls)
		layers.append(ls)
	gear = Sprite2D.new()
	gear.texture = view.atlas_tex
	gear.region_enabled = true
	gear.visible = false
	gear.scale = Vector2(0.8, 0.8)
	add_child(gear)

## 应用一个精灵键的绘制帧（Phase 6：外部覆盖目录会改变贴图与缩放）
func _apply_frame(key: String) -> void:
	var fr: Dictionary = view.sprite_frame(key)
	sprite.texture = fr.tex
	sprite.region_rect = fr.region
	sprite.scale = fr.scale

## 灯火只在真正需要时创建（原先每个实体都挂一个 PointLight2D，3,700+ 盏灯是帧率杀手）
func _ensure_light() -> void:
	if light != null:
		return
	light = PointLight2D.new()
	light.texture = view.light_tex
	light.enabled = false
	light.energy = 0.55
	light.texture_scale = 2.3
	light.color = Color(1.0, 0.85, 0.55)
	add_child(light)

func update_from(e, w, walk_t: float) -> void:
	var newpos := Vector2(e.rpos.x * TILE, e.rpos.y * TILE)
	# 陷阱是地面贴片：整体上移 0.45 格并压到踩踏者下方（y_sort 里 y 更小 → 画在后面），
	# 旧实现写成 += 会把陷阱画到踩踏者前面并整体向南错位半格（P1-17）。
	if e.etype == "bld" and e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("trap", false)):
		newpos.y -= TILE * 0.45
	vel = (newpos - position)
	position = newpos
	var sname := _sprite_of(e)
	if sname != cur_sprite_name:
		cur_sprite_name = sname
		_apply_frame(sname)
	match e.etype:
		"pawn":
			_update_pawn(e, w, walk_t)
		"animal":
			_update_animal(e, w)
		"item":
			_update_item(e)
		"bld":
			_update_bld(e, w)
	# 视觉签名：血条/选中/征召/蓝图进度/灯火等变化时才重绘
	var sig := _visual_sig(e)
	if sig != _vis_sig:
		_vis_sig = sig
		queue_redraw()

func _visual_sig(e) -> String:
	var sel: bool = view.selection.has(eid)
	match e.etype:
		"pawn":
			return "p%d|%s|%s|%s|%s|%s|%s|%d" % [int(e.hp), str(e.drafted), str(e.downed),
				str(e.breaking), str(e.sleeping), str(sel), str(e.weapon), int(e.hunger)]
		"animal":
			return "a%d|%s" % [int(e.hp), str(sel)]
		"bld":
			var pr: int = int(float(e.build_progress) * 40.0) if e.state == "bp" else 0
			var lv: int = int(Defs.BUILDINGS[e.def_id].get("light", 0)) if e.state == "ok" else 0
			# 墙体邻接掩码也要进签名，否则邻墙建成后这格不会重绘（Autotile 接缝不更新）
			var wm: int = 0
			if e.state == "ok" and str(e.def_id) in ["wall_wood", "wall_stone"]:
				wm = wall_mask(e, view)
			return "b%s|%d|%d|%d|%s|%d" % [str(e.state), int(e.hp), pr, lv, str(sel), wm]
		_:
			return "i|%s" % str(sel)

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
			# Autotile：墙体按四邻同类墙体的位掩码选 16 态变体，消除方形硬接缝
			if e.state == "ok" and str(e.def_id) in ["wall_wood", "wall_stone"]:
				var prefix := "b_wall_wood_auto" if str(e.def_id) == "wall_wood" else "b_wall_stone_auto"
				var name := "%s_%d" % [prefix, wall_mask(e, view)]
				if view.atlas_map.has(name):
					return name
			return Defs.SPRITE_OF_BUILDING.get(e.def_id, "b_wall_wood")
	return "it_wood"

## 四邻同类墙体的位掩码（1=北 2=东 4=南 8=西）
static func wall_mask(e, w_view) -> int:
	var w = Session.world
	if w == null:
		return 0
	var mask := 0
	var defs := ["wall_wood", "wall_stone"]
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	for i in dirs.size():
		var n = w.bld_at(e.cell + dirs[i])
		if n != null and n.state == "ok" and str(n.def_id) in defs:
			mask |= (1 << i)
	return mask

func _update_pawn(e, w, walk_t: float) -> void:
	var moving := vel.length() > 0.4
	var frame := PawnLook.frame_of(moving, walk_t)
	var facing_left: bool = vel.x < -0.3
	var rot := 0.0
	var off := Vector2.ZERO
	if e.downed:
		rot = 90.0
		off = Vector2(4, 0)
	elif str(e.job.get("type", "")) == "train" and not e.sleeping:
		rot = -8.0 if fmod(walk_t, 0.8) < 0.4 else 8.0
	elif _is_dancing(e):
		# v2.10 节庆演出：随节拍左右摇摆并轻轻踮脚
		var beat: float = sin(walk_t * 7.0 + float(e.id))
		rot = beat * 11.0
		off = Vector2(0, -absf(beat) * 3.0)
	var alpha := 0.82 if e.sleeping else 1.0
	# Phase 6：分层外观（殖民者且素材齐全）→ 否则回退旧整身精灵
	if PawnLook.supports_layers(view, e, moving, walk_t):
		if sprite.visible:
			sprite.visible = false
			cur_sprite_name = ""
		_update_layers(e, moving, walk_t, rot, off, facing_left, alpha)
	else:
		if not sprite.visible:
			sprite.visible = true
		for ls in layers:
			ls.visible = false
		var base := "pawn_trader" if int(e.faction) == 2 else ("pawn_raider" if e.faction == 1 else ("pawn_governor" if e.governor else "pawn_colonist"))
		var nm := base + ("_%d" % (frame if moving else 0))
		if nm != cur_sprite_name:
			cur_sprite_name = nm
			_apply_frame(nm)
		sprite.flip_h = facing_left
		sprite.rotation_degrees = rot
		sprite.offset = off
		sprite.modulate.a = alpha
		# 外观差异：按姓名哈希给不同肤色/衣着的整体色调（无美术分层素材时的轻量方案）
		if int(e.faction) == 0:
			var h: int = absi(hash(str(e.pname)))
			var skin: Color = [Color(1.0, 0.96, 0.9), Color(0.98, 0.9, 0.82),
				Color(0.92, 0.86, 0.8), Color(0.88, 0.8, 0.72)][h % 4]
			# 护甲：铁器偏冷灰、皮革偏暖褐
			if str(e.body_item) in ["iron_breastplate", "morion"]:
				skin = skin.lerp(Color(0.82, 0.86, 0.9), 0.35)
			elif str(e.body_item) in ["leather_coat", "leather_armor"]:
				skin = skin.lerp(Color(0.9, 0.74, 0.55), 0.3)
			sprite.modulate = skin
		else:
			sprite.modulate = Color(1, 1, 1)
	# 手持武器：在身侧画出武器小图标
	_update_gear(e, facing_left)
	# 情境气泡（交谈/饥饿/疲惫/战斗/研究等）
	_update_bubble(e, w)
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
			txt += " ◇"
		elif e.sleeping:
			txt += " ᶻ"
		elif e.drafted:
			col = Color(1, 0.9, 0.4, 0.95)
	_set_label(show_name, txt, col)

## 分层外观：按 body→clothes→head→hair→hat 顺序叠放，统一应用朝向/旋转/透明度
func _update_layers(e, moving: bool, walk_t: float, rot: float, off: Vector2,
		facing_left: bool, alpha: float) -> void:
	var keys: Dictionary = PawnLook.layer_keys(e, moving, walk_t)
	var sig := "%s|%s|%s|%s|%s" % [keys.body, keys.clothes, keys.head, keys.hair, keys.hat]
	if sig != _layer_sig:
		_layer_sig = sig
		for i in PawnLook.LAYER_ORDER.size():
			var ls: Sprite2D = layers[i]
			var key := str(keys[PawnLook.LAYER_ORDER[i]])
			if key == "":
				ls.visible = false
				continue
			var fr: Dictionary = view.sprite_frame(key)
			ls.texture = fr.tex
			ls.region_rect = fr.region
			ls.scale = fr.scale
			ls.visible = true
	for i2 in layers.size():
		var l: Sprite2D = layers[i2]
		if not l.visible:
			continue
		l.flip_h = facing_left
		l.rotation_degrees = rot
		l.offset = off
		l.modulate = Color(1, 1, 1, alpha)

## 是否正在参加节庆演出（主机看任务阶段，客户端看同步过来的任务标签）
static func _is_dancing(e) -> bool:
	if int(e.faction) != 0:
		return false
	if str(e.job.get("type", "")) == "ceremony":
		return str(e.job.get("stage", "")) == "dance"
	return str(e.job_label) == "参加节庆"

func _update_gear(e, facing_left: bool = false) -> void:
	var wid: String = str(e.weapon)
	var sp: String = str(Defs.SPRITE_OF_ITEM.get(wid, ""))
	if wid == "" or sp == "" or not view.has_sprite(sp):
		gear.visible = false
		_gear_sig = ""
		return
	if _gear_sig != wid:
		_gear_sig = wid
		var gfr: Dictionary = view.sprite_frame(sp)
		gear.texture = gfr.tex
		gear.region_rect = gfr.region
		gear.scale = Vector2(0.8, 0.8) * (gfr.scale as Vector2)
		gear.visible = true
	# 放在身体侧后方；朝向随精灵翻转
	var right: bool = not facing_left
	gear.position = Vector2(10.0 if right else -10.0, -3.0)
	gear.flip_h = not right
	gear.rotation_degrees = -35.0 if right else 35.0
	gear.modulate = Color(1, 1, 1, 0.9)

func _update_bubble(e, w) -> void:
	var txt := bubble_for(e, w)
	_update_bubble_label(txt)

## 情境气泡（v2.7 抽成静态函数：无需实例化即可在无头门禁里断言）
## 优先级：临时对白 > 崩溃 > 囚禁 > 手术/押送 > 需求 > 战斗/研究 > 征召
static func bubble_for(e, w) -> String:
	var bub := str(e.bubble_txt)
	if bub != "" and int(e.bubble_until) > int(w.t):
		return bub
	if bool(e.breaking):
		return "💢"
	var fid := int(e.faction)
	# 牢里的俘虏：锁链；被扛在肩上的囚犯/伤员：绳结；主刀医师：刀；待手术伤员：十字
	if fid == 1 and w != null and w.captives.has(int(e.id)):
		return "⛓"
	# v2.9：已越狱/正在逃跑的袭击者，头顶显示奔跑标记（小地图上也会闪烁）
	if fid == 1 and bool(e.leaving):
		return "🏃"
	if fid == 0 and str(e.job.get("type", "")) == "surgery" and str(e.job.get("stage", "")) == "operate":
		return "🔪"
	if w != null and w.surgery_orders.has(int(e.id)):
		return "✚"
	if fid == 0 and _is_dancing(e):
		return "🎶"
	if int(e.carrying_pawn) != 0:
		return "🪢"
	if fid == 0 and float(e.hunger) < 25.0:
		return "🍖"
	if fid == 0 and float(e.sleep) < 25.0:
		return "💤"
	if fid == 0 and str(e.job.get("type", "")) == "firefight":
		return "🔥"
	if fid == 0 and str(e.job.get("type", "")) == "research":
		return "💡"
	if bool(e.drafted):
		return "⚔"
	return ""

func _update_bubble_label(txt: String) -> void:
	if txt == _bubble_sig:
		return
	_bubble_sig = txt
	if txt == "":
		if bubble_label != null:
			bubble_label.visible = false
		return
	if bubble_label == null:
		bubble_label = Label.new()
		bubble_label.add_theme_font_size_override("font_size", 15)
		bubble_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		bubble_label.add_theme_constant_override("outline_size", 3)
		bubble_label.position = Vector2(-14, -54)
		bubble_label.size = Vector2(28, 18)
		bubble_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bubble_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bubble_label)
	bubble_label.text = txt
	bubble_label.visible = true

func _update_animal(e, w) -> void:
	if absf(vel.x) > 0.3:
		sprite.flip_h = vel.x < 0
	# 幼崽缩放：0.65 倍，成年恢复
	var want := 0.65 if not e.is_adult() else 1.0
	if not is_equal_approx(sprite.scale.x, want):
		sprite.scale = Vector2(want, want)

func _update_item(e) -> void:
	# 同格多堆物品错开摆放（储物区混放叠放时，每堆都看得见）
	var off := Vector2.ZERO
	var w2 = Session.world
	if w2 != null and w2.item_index.has(e.cell):
		var keys: Array = w2.item_index[e.cell].keys()
		var i: int = keys.find(e.item_id)
		if i > 0 and i < ITEM_SLOT_OFFS.size():
			off = ITEM_SLOT_OFFS[i]
	if sprite.position != off:
		sprite.position = off
	_set_label(false, "")
	# 恢复物资堆数量角标（原先硬编码 _set_count(0) 导致全图数量不可见）
	_set_count(int(e.count))

func _set_label(show: bool, txt: String, col: Color = Color(1, 1, 1, 0.92)) -> void:
	var sig := "%s|%s|%s" % [str(show), txt, col.to_html(false)]
	if sig == _name_sig:
		return
	_name_sig = sig
	if show and name_label == null:
		name_label = Label.new()
		name_label.add_theme_font_size_override("font_size", 11)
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
	if n == _count_sig:
		return
	_count_sig = n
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
	# 火光：light 等级越高光圈越大越亮（火盆 light=2 > 篝火/火把 light=1）
	var lv := int(Defs.BUILDINGS[e.def_id].get("light", 0))
	var has_fire: bool = e.state == "ok" and lv > 0
	if has_fire:
		_ensure_light()
		light.enabled = true
		light.texture_scale = 2.3 + (lv - 1) * 1.7
		light.energy = 0.5 + (lv - 1) * 0.25 + sin(Time.get_ticks_msec() * 0.008 + float(e.id)) * 0.07
	elif light != null:
		light.enabled = false
	# 床铺认领人名牌 + 囚床标记（v2.7：牢房与押送在场景里一眼可辨）
	var show_owner := false
	var owner_txt := ""
	var w2 = Session.world
	var prison_bed: bool = e.state == "ok" and w2 != null and w2.prison_beds.has(int(e.id))
	if e.state == "ok" and bool(Defs.BUILDINGS[e.def_id].get("bed", false)):
		if prison_bed:
			show_owner = true
			owner_txt = "🔒囚床"
		if int(e.bed_owner) != 0 and w2 != null and w2.entities.has(int(e.bed_owner)):
			var op = w2.entities[int(e.bed_owner)]
			if op != null and not op.get("dead"):
				show_owner = true
				owner_txt = "🛏" + str(op.pname)
				if prison_bed:
					owner_txt = "🔒" + str(op.pname)
	_set_label(show_owner, owner_txt,
		Color(0.95, 0.55, 0.45, 0.92) if prison_bed else Color(0.72, 0.85, 1.0, 0.92))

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
	# 火光建筑近景炭火呼吸光点（所有 light>0 建筑）
	if e.etype == "bld" and e.state == "ok" and int(Defs.BUILDINGS[e.def_id].get("light", 0)) > 0:
		draw_circle(Vector2(0, -8), 3.0 + sin(Time.get_ticks_msec() * 0.01 + float(eid)) * 0.6, Color(1.0, 0.75, 0.3, 0.5))
	# 蓝图施工框
	if e.etype == "bld" and e.state == "bp":
		var rc: Rect2 = view.atlas_map.get("frame_overlay", Rect2())
		draw_texture_rect_region(view.atlas_tex, Rect2(Vector2(-16, -16), Vector2(TILE, TILE)), rc)
		# 进度弧
		if e.build_progress > 0.01:
			draw_arc(Vector2(0, 0), 17.0, -PI / 2.0, -PI / 2.0 + TAU * float(e.build_progress), 14, Color(0.5, 0.9, 0.5, 0.9), 2.0)
