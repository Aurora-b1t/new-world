extends Control
## 悬停工具提示：跟随鼠标，展示所指实体/地块的关键信息。

const TU := preload("res://scripts/ui/theme_util.gd")

var hud
var panel: PanelContainer
var title_l: Label
var body_l: Label

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.05, 0.94)
	sb.border_color = Color(0.35, 0.35, 0.28)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)
	title_l = TU.label("", 14, TU.COL_ACCENT)
	v.add_child(title_l)
	body_l = TU.label("", 12, TU.COL_TEXT)
	v.add_child(body_l)
	visible = false

func refresh() -> void:
	var w = Session.world
	var gv = hud._gv()
	if w == null or gv == null:
		visible = false
		return
	if hud.context.is_open() or hud.pri_panel.visible:
		visible = false
		return
	var e = gv.hover_entity
	if e == null or gv.selection.has(e.id):
		visible = false
		return
	var lines: Array = []
	var title := ""
	match e.etype:
		"pawn":
			if int(e.faction) == 0:
				title = ("★总督 " if e.governor else "") + str(e.pname)
				lines.append("%s·%d岁 %s" % ["男" if e.gender == "m" else "女", e.age, "总督" if e.governor else str(e.title)])
				lines.append("生命 %d/%d  心情 %d" % [int(ceil(e.hp)), int(e.max_hp), int(e.mood)])
				lines.append(str(e.job_label) if str(e.job_label) != "" else "空闲")
			elif int(e.faction) == 1:
				title = "部落袭击者"
				lines.append("生命 %d/%d" % [int(ceil(e.hp)), int(e.max_hp)])
				lines.append("敌对！点击可选中")
			else:
				title = str(e.pname) + "（部落商人）"
				lines.append("右键可与其交易")
		"animal":
			title = str(Defs.ANIMALS[e.species].name)
			lines.append("生命 %d/%d" % [int(ceil(e.hp)), int(e.max_hp)])
			if w.hunt_des.has(e.id):
				lines.append("已标记狩猎")
		"item":
			if str(e.item_id).begins_with("_"):
				visible = false
				return
			var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
			title = str(def.get("name", "")) + " ×%d" % int(e.count)
			if def.has("nutrition"):
				lines.append("食物：恢复%d点饥饿" % int(def.nutrition))
			if def.get("cat", "") == "medicine":
				lines.append("医疗物资：治疗伤员所需")
			if def.get("cat", "") == "corpse":
				lines.append("可搬至灶台屠宰" if not def.get("human", false) else "不久后会腐坏")
			if w.stock_zones.has(e.cell):
				lines.append("位于储物区")
		"bld":
			var bd: Dictionary = Defs.BUILDINGS[e.def_id]
			if e.state == "bp":
				title = str(bd.name) + "（蓝图）"
				var need: Array = []
				for k in bd.cost:
					need.append("%s %d/%d" % [Defs.ITEMS[k].name, int(e.delivered.get(k, 0)), int(bd.cost[k])])
				lines.append("还需材料：" + "，".join(need))
				lines.append("右键可取消")
			else:
				title = str(bd.name)
				lines.append("耐久 %d/%d" % [int(e.hp), int(bd.hp)])
				if int(bd.inv.get("meal", 0)) > 0 or int(bd.inv.get("raw_meat", 0)) > 0:
					var inv: Array = []
					for k in e.inv:
						if int(e.inv[k]) > 0:
							inv.append("%s×%d" % [Defs.ITEMS[k].name, int(e.inv[k])])
					lines.append("库存：" + "，".join(inv))
	title_l.text = title
	body_l.text = "\n".join(lines)
	var mouse := panel.get_global_mouse_position()
	var size := panel.get_combined_minimum_size()
	var vp := get_viewport_rect().size
	var pos := mouse + Vector2(18, 20)
	pos.x = clampf(pos.x, 4, vp.x - size.x - 4)
	pos.y = clampf(pos.y, 4, vp.y - size.y - 4)
	panel.position = pos
	visible = true
