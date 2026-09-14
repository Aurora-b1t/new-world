extends Control
## 右键上下文菜单：根据点击目标的类型提供针对性操作。

const TU := preload("res://scripts/ui/theme_util.gd")

var hud
var panel: PanelContainer
var box: VBoxContainer

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = TU.COL_BG_SOLID
	sb.border_color = TU.COL_ACCENT
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", sb)
	panel.visible = false
	add_child(panel)
	box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

func is_open() -> bool:
	return panel.visible

func close() -> void:
	panel.visible = false

func _item(txt: String, cb: Callable, enabled := true) -> void:
	var b := TU.btn(txt, func() -> void:
		panel.visible = false
		if enabled:
			cb.call(), Vector2(200, 28))
	if not enabled:
		b.disabled = true
	box.add_child(b)

## target: 实体（可为null=点地面）；screen_pos: 鼠标位置
func open(target, screen_pos: Vector2) -> void:
	for c in box.get_children():
		c.queue_free()
	var w = Session.world
	if w == null:
		return
	var gv = hud._gv()
	if gv == null:
		return
	var sel_cols: Array = gv.selected_colonists(w)
	var has_merchant: bool = target != null and target.etype == "pawn" and int(target.faction) == 2
	# 征召中的殖民者：右键直接下令（除非目标是商人）
	if not sel_cols.is_empty() and not has_merchant:
		return
	if target == null:
		return
	match target.etype:
		"pawn":
			if int(target.faction) == 0:
				_item("选中 " + str(target.pname), func() -> void:
					gv.selection = [target.id]
					gv.hud_refresh_selection())
				if target.downed:
					var lbl := TU.label("倒地中——等待队友救援", 12, TU.COL_DANGER)
					box.add_child(lbl)
				if not target.dead:
					_item("征召/解除 (D)", func() -> void:
						Session.request_command({"op": "draft", "ids": [target.id], "on": not target.drafted}))
				if int(target.id) in gv.selection and gv.selection.size() == 1:
					_item("工作优先级", func() -> void: hud.open_priority_for(int(target.id)))
			elif int(target.faction) == 1:
				_item("选中（敌人）", func() -> void:
					gv.selection = [target.id]
					gv.hud_refresh_selection())
				_item("征召并攻击", func() -> void:
					var ids: Array = []
					for pid in w.colonists:
						ids.append(pid)
					Session.request_command({"op": "draft", "ids": ids, "on": true})
					Session.request_command({"op": "atk", "ids": ids, "target": int(target.id)}))
			elif int(target.faction) == 2:
				_item("选中 " + str(target.pname) + "（部落商人）", func() -> void:
					gv.selection = [target.id]
					gv.hud_refresh_selection())
				_item("交易……", func() -> void: hud.open_trade(int(target.id)))
		"animal":
			_item("选中 " + Defs.ANIMALS[target.species].name, func() -> void:
				gv.selection = [target.id]
				gv.hud_refresh_selection())
			if w.hunt_des.has(target.id):
				_item("取消狩猎标记", func() -> void:
					Session.request_command({"op": "hunt", "id": int(target.id), "on": false}))
			else:
				_item("标记狩猎", func() -> void:
					Session.request_command({"op": "hunt", "id": int(target.id), "on": true}))
			_item("征召并攻击", func() -> void:
				var ids2: Array = []
				for pid2 in w.colonists:
					ids2.append(pid2)
				Session.request_command({"op": "draft", "ids": ids2, "on": true})
				Session.request_command({"op": "atk", "ids": ids2, "target": int(target.id)}))
		"item":
			if not str(target.item_id).begins_with("_"):
				_item("选中 " + Defs.ITEMS.get(target.item_id, {}).get("name", "") + "×%d" % int(target.count), func() -> void:
					gv.selection = [target.id]
					gv.hud_refresh_selection())
				if Defs.WEAPONS.has(target.item_id):
					if sel_cols.is_empty():
						_item("让殖民者装备（先选中殖民者）", func() -> void: pass, false)
					else:
						var wid: int = int(target.id)
						_item("装备给选中的殖民者", func() -> void:
							for cp in sel_cols:
								if cp.job.is_empty():
									Session.request_command({"op": "force_equip", "pawn": int(cp.id), "item": wid}))
		"bld":
			var bname: String = Defs.BUILDINGS[target.def_id].name
			if target.state == "bp":
				_item("取消蓝图 " + bname, func() -> void:
					Session.request_command({"op": "cancel_bp", "ids": [int(target.id)]}))
			else:
				_item("选中 " + bname, func() -> void:
					gv.selection = [int(target.id)]
					gv.hud_refresh_selection())
				if w.decon_des.has(int(target.id)):
					_item("取消拆除", func() -> void:
						Session.request_command({"op": "decon", "ids": [int(target.id)], "on": false}))
				else:
					_item("拆除（返还一半材料）", func() -> void:
						Session.request_command({"op": "decon", "ids": [int(target.id)], "on": true}))
	if box.get_child_count() == 0:
		return
	# 显示在鼠标附近并夹在屏内
	var vp := get_viewport_rect().size
	var size := panel.get_combined_minimum_size()
	var pos := screen_pos + Vector2(12, 10)
	pos.x = clampf(pos.x, 4, vp.x - size.x - 4)
	pos.y = clampf(pos.y, 4, vp.y - size.y - 4)
	panel.position = pos
	panel.visible = true

func _unhandled_input(event: InputEvent) -> void:
	if panel.visible and event is InputEventMouseButton and event.pressed:
		panel.visible = false
