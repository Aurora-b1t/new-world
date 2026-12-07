extends Control

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 右键上下文菜单：根据点击目标的类型提供针对性操作。
## 顶部有拖动手柄，可把菜单挪开避免遮挡；打开带滑入动画。

const TU := preload("res://scripts/ui/theme_util.gd")

var hud
var panel: PanelContainer
var box: VBoxContainer
var _drag := false
var _drag_off := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT_DARK, TU.R_PANEL, 16)
	sb.border_color = Color(TU.COL_ACCENT.r, TU.COL_ACCENT.g, TU.COL_ACCENT.b, 0.75)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 5
	sb.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", sb)
	panel.visible = false
	add_child(panel)
	var v := TU.vbox(3)
	panel.add_child(v)
	# 拖动手柄
	var grip := PanelContainer.new()
	var gsb := StyleBoxFlat.new()
	gsb.bg_color = Color(0.155, 0.175, 0.122)
	gsb.set_corner_radius_all(TU.R_CHIP)
	gsb.content_margin_top = 2
	gsb.content_margin_bottom = 2
	grip.add_theme_stylebox_override("panel", gsb)
	grip.mouse_default_cursor_shape = Control.CURSOR_MOVE
	grip.gui_input.connect(_on_grip_input)
	var gl := TU.label("≡ 拖动", 11, Color(TU.COL_TEXT_DIM.r, TU.COL_TEXT_DIM.g, TU.COL_TEXT_DIM.b, 0.8))
	gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grip.add_child(gl)
	v.add_child(grip)
	box = TU.vbox(2)
	v.add_child(box)

func _on_grip_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_drag = ev.pressed
		if _drag:
			_drag_off = panel.position - get_global_mouse_position()
	elif ev is InputEventMouseMotion and _drag:
		var vp := get_viewport_rect().size
		var sz := panel.size
		var lim := Vector2(maxf(0.0, vp.x - sz.x), maxf(0.0, vp.y - sz.y))
		panel.position = (get_global_mouse_position() + _drag_off).clamp(Vector2.ZERO, lim)

func is_open() -> bool:
	return panel.visible

func close() -> void:
	panel.visible = false
	_drag = false

func _item(txt: String, cb: Callable, enabled := true) -> void:
	var b := TU.btn(txt, func() -> void:
		panel.visible = false
		if enabled:
			cb.call(), Vector2(210, 28))
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if not enabled:
		b.disabled = true
	box.add_child(b)

## 小节标题
func _section(txt: String) -> void:
	box.add_child(TU.label(txt, 11, TU.COL_ACCENT))

## 列出一格里的全部物资（储物区混放时右键可查看整格）
func _add_cell_items(w, gv, cell: Vector2i, exclude_item := "") -> void:
	if not w.item_index.has(cell):
		return
	var entries: Array = []
	for iid in w.item_index[cell]:
		if str(iid).begins_with("_"):
			continue
		var e = w.item_index[cell][iid]
		if e == null or not is_instance_valid(e) or not w.entities.has(e.id):
			continue
		if str(iid) == exclude_item:
			continue
		entries.append([str(iid), e])
	if entries.is_empty():
		return
	_section("—— 格内物资 ——")
	var shown := 0
	for pair in entries:
		var iid: String = pair[0]
		var e = pair[1]
		var nm: String = str(Defs.ITEMS.get(iid, {}).get("name", iid))
		_item("%s ×%d（选中查看）" % [nm, int(e.count)], func() -> void:
			gv.selection = [int(e.id)]
			gv.hud_refresh_selection())
		shown += 1
		if shown >= 8:
			box.add_child(TU.label("……同格还有更多", 11, TU.COL_TEXT_DIM))
			break

## 储物区过滤与优先级（作用于与点击格连通的一整片储物区）
const STOCK_CATS := [["mat", "材料"], ["food", "生食"], ["meal", "熟食"],
	["medicine", "药品"], ["weapon", "武器"], ["luxury", "贵重"],
	["corpse", "尸体"], ["waste", "废弃物"], ["apparel", "服饰"]]
const STOCK_PRI_NAMES := {1: "低", 2: "普通", 3: "重要", 4: "紧急"}

func _stock_items(w, cell: Vector2i) -> void:
	_section("—— 储物区设置 ——")
	var cfg: Dictionary = w.stock_cfg.get(cell, {})
	var cats: Array = (cfg.get("cats", []) as Array).duplicate()
	var pri: int = int(cfg.get("pri", 2))
	box.add_child(TU.label("全部分类都接受" if cats.is_empty()
		else "只存放勾选分类（空地清单只列当前格）", 11, TU.COL_TEXT_DIM))
	for pair in STOCK_CATS:
		var cat: String = str(pair[0])
		var on: bool = cats.is_empty() or cats.has(cat)
		_item(("✔ " if on else "✘ ") + str(pair[1]), func() -> void:
			var next: Array = cats.duplicate()
			if cats.is_empty():
				next = [cat]  # 从「全收」切换为白名单：先只留这一项
			elif next.has(cat):
				next.erase(cat)
			else:
				next.append(cat)
			Session.request_command({"op": "stock_cfg", "cell": [cell.x, cell.y],
				"cats": next, "pri": pri}))
	_item("优先级：%s（点击提高）" % str(STOCK_PRI_NAMES.get(pri, "普通")), func() -> void:
		Session.request_command({"op": "stock_cfg", "cell": [cell.x, cell.y],
			"cats": cats, "pri": (pri % 4) + 1}))
	_item("恢复全收（清除过滤）", func() -> void:
		Session.request_command({"op": "stock_cfg", "cell": [cell.x, cell.y],
			"cats": [], "pri": 2}))

## target: 实体（可为null=点地面）；screen_pos: 鼠标位置；cell: 点击的格子（格内物资列表用）
func open(target, screen_pos: Vector2, cell := Vector2i(-1, -1)) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	var w = Session.world
	if w == null:
		return
	var gv = hud._gv()
	if gv == null:
		return
	var sel_cols: Array = gv.selected_colonists(w)
	var has_merchant: bool = target != null and target.etype == "pawn" and int(target.faction) == 2
	# 选中的是床：允许在有人被选中的状态下指派床位
	var bed_target: bool = target != null and target.etype == "bld" and target.state == "ok" \
			and bool(Defs.BUILDINGS[target.def_id].get("bed", false))
	# 只有「已征召」的殖民者才走右键直接下令分支，普通选中不能拦截菜单：
	# 否则未征召殖民者被选中时永远弹不出「装备给选中的殖民者」等菜单项。
	var drafted_cols: Array = []
	for cp0 in sel_cols:
		if bool(cp0.drafted):
			drafted_cols.append(cp0)
	if not drafted_cols.is_empty() and not has_merchant and not bed_target:
		return
	if target == null:
		# 点空地：列出该格全部物资（储物区混放时一眼看全）
		if cell.x >= 0:
			_add_cell_items(w, gv, cell)
			if w.stock_zones.has(cell):
				_stock_items(w, cell)
		if box.get_child_count() == 0:
			return
	else:
		match target.etype:
			"pawn":
				if int(target.faction) == 0:
					_item("选中 " + str(target.pname), func() -> void:
						gv.selection = [target.id]
						gv.hud_refresh_selection())
					if target.downed:
						box.add_child(TU.label("倒地中——等待队友救援", 12, TU.COL_DANGER))
					if not target.dead:
						_item("征召/解除 (R)", func() -> void:
							Session.request_command({"op": "draft", "ids": [target.id], "on": not target.drafted}))
						_item("人物管理（属性/优先级/床位）", func() -> void:
							hud.open_priority_for(int(target.id)))
				elif int(target.faction) == 1:
					_item("选中（敌人）", func() -> void:
						gv.selection = [target.id]
						gv.hud_refresh_selection())
					if bool(target.downed):
						_item("尝试招降（转为殖民者）", func() -> void:
							Session.request_command({"op": "recruit", "id": int(target.id)}))
						_item("放走俘虏（宽厚待人）", func() -> void:
							Session.request_command({"op": "release", "id": int(target.id)}))
						# Phase 5：真实牢房——押进封闭房间里的囚床
						_item("押入牢房（需要囚床）", func() -> void:
							Session.request_command({"op": "escort", "id": int(target.id)}))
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
				if bool(target.domestic):
					if w.slaughter_des.has(target.id):
						_item("取消屠宰", func() -> void:
							Session.request_command({"op": "slaughter", "id": int(target.id), "on": false}))
					else:
						_item("屠宰（稳定获得肉与皮）", func() -> void:
							Session.request_command({"op": "slaughter", "id": int(target.id), "on": true}))
				elif Defs.ANIMALS[target.species].has("tame_feeds"):
					# 可驯化物种：鹿/野猪/火鸡（美洲豹不可驯化）
					if w.tame_des.has(target.id):
						_item("取消驯化", func() -> void:
							Session.request_command({"op": "tame", "id": int(target.id), "on": false}))
					else:
						_item("派人驯化（需要饲料）", func() -> void:
							Session.request_command({"op": "tame", "id": int(target.id), "on": true}))
				if w.hunt_des.has(target.id):
					_item("取消狩猎标记", func() -> void:
						Session.request_command({"op": "hunt", "id": int(target.id), "on": false}))
				elif not bool(target.domestic) and not w.tame_des.has(target.id):
					_item("标记狩猎", func() -> void:
						Session.request_command({"op": "hunt", "id": int(target.id), "on": true}))
				_item("征召并攻击", func() -> void:
					var ids2: Array = []
					for pid2 in w.colonists:
						ids2.append(pid2)
					Session.request_command({"op": "draft", "ids": ids2, "on": true})
					Session.request_command({"op": "atk", "ids": ids2, "target": int(target.id)}))
			"item":
				var is_flora: bool = str(target.item_id).begins_with("_")
				var iname: String = Defs.FLORA.get(str(target.item_id), {}).get("name", str(target.item_id)) if is_flora \
						else str(Defs.ITEMS.get(target.item_id, {}).get("name", ""))
				_item("选中 " + iname + ("" if is_flora else "×%d" % int(target.count)), func() -> void:
					gv.selection = [target.id]
					gv.hud_refresh_selection())
				if str(target.item_id) in ["_berry_bush", "_herb_bush"]:
					var fcell: Vector2i = target.cell
					if w.clear_bush_des.has(fcell):
						_item("取消清除标记", func() -> void:
							Session.request_command({"op": "clear_bush", "cells": [[fcell.x, fcell.y]], "on": false}))
					else:
						_item("派人采集（自动循环）", func() -> void:
							Session.request_command({"op": "forage", "cells": [[fcell.x, fcell.y]], "on": true}))
						_item("清除灌木（彻底移除）", func() -> void:
							Session.request_command({"op": "clear_bush", "cells": [[fcell.x, fcell.y]], "on": true}))
				if not is_flora:
					if Defs.WEAPONS.has(target.item_id):
						if sel_cols.is_empty():
							_item("让殖民者装备（先选中殖民者）", func() -> void: pass, false)
						else:
							var wid: int = int(target.id)
							_item("装备给选中的殖民者", func() -> void:
								for cp in sel_cols:
									if cp.job.is_empty():
										Session.request_command({"op": "force_equip", "pawn": int(cp.id), "item": wid}))
					if str(target.item_id) == "corpse_human":
						var g = w.nearest_free_grave(target.cell)
						if g != null:
							_item("安葬于此（殖民者会来处理）", func() -> void:
								Session.request_command({"op": "bury_here", "corpse": int(target.id), "grave": int(g.id)}))
						else:
							_item("需要先建一座坟墓", func() -> void: pass, false)
					# 储物区混放：同一格还有别的物资，一并列出
					if cell.x >= 0:
						_add_cell_items(w, gv, cell, str(target.item_id))
			"bld":
				var bname: String = Defs.BUILDINGS[target.def_id].name
				if target.state == "bp":
					_item("取消蓝图 " + bname, func() -> void:
						Session.request_command({"op": "cancel_bp", "ids": [int(target.id)]}))
				else:
					_item("选中 " + bname, func() -> void:
						gv.selection = [int(target.id)]
						gv.hud_refresh_selection())
					# 床位指派：把这张床划给选中的殖民者（归属明确，睡觉必回这里）
					if bed_target and not sel_cols.is_empty():
						for cp in sel_cols:
							_item("把这张床指派给 " + str(cp.pname), func() -> void:
								Session.request_command({"op": "assign_bed", "pawn": int(cp.id), "bed": int(target.id)}))
					# Phase 5：囚床（牢房）标记
					if bed_target:
						if w.is_prison_bed(int(target.id)):
							_item("取消囚床", func() -> void:
								Session.request_command({"op": "prison_bed", "bed": int(target.id), "on": false}))
						else:
							_item("设为囚床（关押俘虏）", func() -> void:
								Session.request_command({"op": "prison_bed", "bed": int(target.id), "on": true}))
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
	TU.appear(panel, 0.13, Vector2(0, 6))

func _unhandled_input(event: InputEvent) -> void:
	if not panel.visible:
		return
	# 只有点在面板之外才关闭；点面板本身（含拖动条）不应让菜单消失（P0-03）
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var inside: bool = panel.get_global_rect().has_point(mb.position)
		if not inside:
			panel.visible = false
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		panel.visible = false
		get_viewport().set_input_as_handled()
