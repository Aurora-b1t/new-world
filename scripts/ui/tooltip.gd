extends Control

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 悬停工具提示：跟随鼠标，展示所指实体/地块的关键信息。
## 现代重制版：深色卡片 + 金标题 + 出现动画（只在新目标时触发）。

const TU := preload("res://scripts/ui/theme_util.gd")
const Health := preload("res://scripts/sim/health.gd")

var hud
var panel: PanelContainer
var title_l: Label
var body_l: Label
var _last_key := ""

const TERRAIN_NAMES := ["草地", "丛林", "泥地", "水面", "岩壁"]
const CAT_NAMES := {
	"mat": "材料", "food": "生食", "meal": "熟食", "medicine": "药品",
	"weapon": "武器", "luxury": "贵重", "corpse": "尸体", "waste": "废弃物",
	"apparel": "服饰",
}
const PRI_NAMES := {1: "低", 2: "普通", 3: "重要", 4: "紧急"}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	var sb := TU._flat(Color(0.05, 0.06, 0.046, 0.95), TU.COL_BORDER, TU.R_BTN, 1)
	sb.shadow_size = 10
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 7
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var v := TU.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)
	title_l = TU.title("", 14)
	v.add_child(title_l)
	body_l = TU.label("", 12)
	v.add_child(body_l)
	visible = false

func refresh() -> void:
	var w = Session.world
	var gv = hud._gv()
	if w == null or gv == null:
		visible = false
		return
	if hud.context.is_open() or hud.colonist_window.visible or hud.trade_win.visible:
		visible = false
		return
	var e = gv.hover_entity
	if e != null and gv.selection.has(e.id):
		visible = false
		return
	var lines: Array = []
	var title := ""
	if e != null:
		match e.etype:
			"pawn":
				if int(e.faction) == 0:
					title = ("★总督 " if e.governor else "") + str(e.pname)
					lines.append("%s·%d岁 %s" % ["男" if e.gender == "m" else "女", e.age, "总督" if e.governor else str(e.title)])
					lines.append("生命 %d/%d  心情 %d" % [int(ceil(e.hp)), int(e.max_hp), int(e.mood)])
					lines.append("饥饿 %d  精力 %d" % [int(e.hunger), int(e.sleep)])
					if not e.traits.is_empty():
						var parts: Array = []
						for t in e.traits:
							parts.append(Defs.TRAITS[t].name)
						lines.append("特性：" + "、".join(parts))
					lines.append(str(e.job_label) if str(e.job_label) != "" else "空闲")
					lines.append("装备：" + Health.outfit_text(e))
					if Health.injured(e) or not e.diseases.is_empty():
						lines.append("健康：" + Health.parts_summary(e))
						if Health.injured(e):
							lines.append(Health.injuries_text(e))
						if not e.diseases.is_empty():
							lines.append("疾病：" + Health.diseases_text(e))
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
				var temper: String = {"flee": "温顺", "retaliate": "易怒",
						"predator": "猛兽（危险！）", "docile": "家畜（温顺）"}.get(str(e.temper), "未知")
				lines.append("性情：" + temper)
				if bool(e.domestic):
					lines.append("状态：家畜 · %s" % ("成年" if e.is_adult() else "幼崽"))
					var pen: Vector2i = e.pen
					if pen.x >= 0:
						lines.append("围栏：(%d, %d)" % [pen.x, pen.y])
					else:
						lines.append("围栏：营地周边")
					var out_d: Dictionary = Defs.ANIMAL_OUTPUT.get(str(e.species), {})
					if not out_d.is_empty():
						var out_name: String = str(Defs.ITEMS.get(str(out_d.item), {}).get("name", str(out_d.item)))
						lines.append("产出：每 %.1f 天 %s×%d" % [float(out_d.days), out_name, int(out_d.n)])
					lines.append("右键可屠宰 / 取消屠宰")
				elif w.hunt_des.has(e.id):
					lines.append("已标记狩猎")
				else:
					lines.append("右键可标记狩猎")
			"item":
				if str(e.item_id).begins_with("_"):
					var fd: Dictionary = Defs.FLORA.get(str(e.item_id), {})
					title = str(fd.get("name", str(e.item_id)))
					if str(e.item_id) in ["_berry_bush", "_herb_bush"]:
						if w.forage_des.has(e.cell):
							lines.append("已指派采集，成熟自动采收" if e.has_berries else "已指派采集（再生后自动采收）")
						else:
							lines.append("右键可派人采集" if e.has_berries else "果实再生中……（右键可提前指派）")
					if fd.has("desc"):
						lines.append(str(fd.desc))
				else:
					var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
					title = str(def.get("name", "")) + " ×%d" % int(e.count)
					if def.has("nutrition"):
						lines.append("食物：恢复%d点饥饿" % int(def.nutrition))
					if def.has("shelf") and e.fresh > 0.0:
						lines.append("新鲜度：还剩 %.1f 天%s" % [e.fresh,
							"（旱季腐败更快／阴凉储藏室可保鲜）" if w.season == "dry" else ""])
					elif str(e.item_id) == "rotten":
						lines.append("已经腐坏，不能食用")
					if def.get("cat", "") == "medicine":
						lines.append("医疗物资：治疗伤员所需")
					if def.get("cat", "") == "corpse":
						lines.append("可搬至灶台屠宰" if not def.get("human", false) else "右键可安葬；不久后会腐坏")
					if Defs.WEAPONS.has(e.item_id):
						var wd: Dictionary = Defs.WEAPONS[e.item_id]
						lines.append("伤害 %d · 射程 %s · %s" % [int(wd.dmg), "近战" if not wd.ranged else str(wd.range) + "格", "命中率%d%%" % int(wd.acc * 100)])
					if def.get("cat", "") == "apparel":
						var arm: Dictionary = def.get("armor", {})
						lines.append("护甲：近战减伤 %d%% · 远程减伤 %d%% · 耐久 %d" % [
							int((float(arm.get("slash", 0.0)) + float(arm.get("pierce", 0.0))) * 50.0),
							int(float(arm.get("pierce", 0.0)) * 100.0),
							int(def.get("dur", 0))])
						if str(def.get("slot", "")) == "head":
							lines.append("头部护具（自动装备）")
						else:
							lines.append("身体护具（自动装备）")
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
					if int(bd.get("light", 0)) > 0:
						lines.append("夜间照明")
					if bool(bd.get("dine", false)):
						var seats: int = int(bd.get("seats", 1))
						lines.append("餐位 %d/%d —— 在此用餐心情大好" % [mini(e.users.size(), seats), seats])
					if bool(bd.get("bed", false)):
						if int(e.bed_owner) != 0 and w.entities.has(int(e.bed_owner)):
							lines.append("认领人：" + str(w.entities[int(e.bed_owner)].pname))
						else:
							lines.append("无人的床（谁先睡归谁）")
					if bool(bd.get("train", false)):
						lines.append("征召的殖民者可在此训练技能")
					if str(bd.get("entertain", "")) != "":
						lines.append("娱乐设施：闲时的殖民者会来此消遣，恢复娱乐与社交")
					if not e.inv.is_empty():
						var inv: Array = []
						for k in e.inv:
							if int(e.inv[k]) > 0:
								inv.append("%s×%d" % [Defs.ITEMS[k].name, int(e.inv[k])])
						if not inv.is_empty():
							lines.append("库存：" + "，".join(inv))
	else:
		# 空地块：显示地形与区域标记
		var cell: Vector2i = gv.mouse_cell()
		if not w.in_bounds(cell):
			visible = false
			_last_key = ""
			return
		title = TERRAIN_NAMES[w.terrain[w.idx(cell)]]
		if w.stock_zones.has(cell):
			var cfg: Dictionary = w.stock_cfg.get(cell, {})
			var cats: Array = cfg.get("cats", [])
			var line := "储物区（搬运工会把物资存到这里）"
			if not cats.is_empty():
				var names: Array = []
				for cat in cats:
					names.append(str(CAT_NAMES.get(str(cat), str(cat))))
				line += "·只收：" + "、".join(names)
			var pri: int = int(cfg.get("pri", 2))
			if pri != 2:
				line += "·优先级：" + str(PRI_NAMES.get(pri, "普通"))
			lines.append(line)
		if w.activity_area.has(cell):
			lines.append("安全区（避难时平民会撤入这里）" if w.shelter else "安全区（避难按钮可让平民撤入）")
		if w.farm_zones.has(cell):
			var z: Dictionary = w.farm_zones[cell]
			if z.sown:
				lines.append("农田·%s（生长 %d%%）" % [Defs.CROPS[z.crop].name, int(float(z.g) * 100)])
			else:
				lines.append("农田·%s（待播种）" % Defs.CROPS[z.crop].name)
		if w.chop_des.has(cell):
			lines.append("已标记伐木")
		if w.mine_des.has(cell):
			lines.append("已标记采石")
		if w.forage_des.has(cell):
			lines.append("已标记采集果蔬")
	if lines.is_empty():
		visible = false
		_last_key = ""
		return
	title_l.text = title
	body_l.text = "\n".join(lines)
	panel.reset_size()
	var mouse := panel.get_global_mouse_position()
	var size := panel.get_combined_minimum_size()
	var vp := get_viewport_rect().size
	var pos := mouse + Vector2(18, 20)
	pos.x = clampf(pos.x, 4, vp.x - size.x - 4)
	pos.y = clampf(pos.y, 4, vp.y - size.y - 4)
	panel.position = pos
	# 目标变化时才播放淡入，避免每帧打断
	var key := title + "|" + str(lines.size())
	if key != _last_key:
		_last_key = key
		TU.appear(panel, 0.1, Vector2(0, 3))
		visible = true
	else:
		visible = true
