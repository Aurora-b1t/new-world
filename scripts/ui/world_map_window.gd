extends "res://scripts/ui/ui_window.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 世界大地图窗口（Phase 5）：把 5 个远征目的地画成节点 + 连线，
## 显示当前远征队的在途位置（▲），点击节点查看详情并跳转详细派遣窗口。

const Caravan := preload("res://scripts/sim/caravan.gd")

const MAP_SIZE := Vector2(780, 380)
const HOME_PX := Vector2(96, 322)
const NODE_UV := {
	"market": Vector2(0.24, 0.60),
	"ruins": Vector2(0.44, 0.26),
	"serpent": Vector2(0.64, 0.14),
	"spanish": Vector2(0.86, 0.52),
	"empire": Vector2(0.66, 0.86),
}

var hud
var map_area: Control
var detail_l: Label
var sel := "market"
var node_btns := {}
var lines := {}
var markers := {}
var terrain_rect: TextureRect
var terrain_tex: ImageTexture
var alert_l: Label
var home_alert_l: Label = null
var _built := false
var anim_t := 0.0                 # v2.10：动态标记动画时钟
var marker_layer: Control = null  # 脉冲环图层（只画不改状态）

## 存粮口径（v2.7 缺粮预警）：能直接吃、或能进灶台做成饭的东西
const FOOD_ITEMS := ["meal", "corn_bread", "fish_soup", "herbal_broth", "smoked_meat", "smoked_fish", "berries",
	"corn", "cassava", "sweet_potato", "roasted_potato", "raw_meat", "fish", "egg"]

func _ready() -> void:
	super()
	set_title("世界大地图 · 远征")
	content.custom_minimum_size = Vector2(MAP_SIZE.x, 0)
	map_area = Control.new()
	map_area.custom_minimum_size = MAP_SIZE
	map_area.size = MAP_SIZE
	map_area.clip_contents = true
	var bg := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.085, 0.065)
	sb.set_corner_radius_all(TU.R_CHIP)
	bg.add_theme_stylebox_override("panel", sb)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_area.add_child(bg)
	# v2.4：地形底图（按真实地图采样成羊皮纸风格色块，远征节点叠在其上）
	terrain_rect = TextureRect.new()
	terrain_rect.position = Vector2.ZERO
	terrain_rect.size = MAP_SIZE
	terrain_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	terrain_rect.stretch_mode = TextureRect.STRETCH_SCALE
	terrain_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	terrain_rect.modulate = Color(1.0, 0.97, 0.86, 0.62)
	terrain_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_area.add_child(terrain_rect)
	alert_l = TU.label("", 12, TU.COL_WARN)
	alert_l.position = Vector2(10, 8)
	alert_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_area.add_child(alert_l)
	content.add_child(map_area)
	_build_map()
	marker_layer = MarkerLayer.new()
	marker_layer.view = self
	marker_layer.dest_order = Caravan.DEST_ORDER
	marker_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	marker_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_area.add_child(marker_layer)
	detail_l = TU.label("", 12, TU.COL_TEXT_DIM)
	detail_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_l.custom_minimum_size = Vector2(MAP_SIZE.x, 44)
	content.add_child(detail_l)
	var row := TU.hbox(8)
	content.add_child(row)
	row.add_child(TU.primary_btn("详细派遣…", func() -> void: _open_expedition(), Vector2(118, 30)))
	row.add_child(TU.btn("刷新", func() -> void: refresh(), Vector2(70, 30)))
	row.add_child(TU.label("点击节点查看目的地；▲ 为在途远征队。", 11, TU.COL_TEXT_DIM))

func _node_px(id: String) -> Vector2:
	var uv: Vector2 = NODE_UV.get(id, Vector2(0.5, 0.5))
	return Vector2(uv.x * MAP_SIZE.x, uv.y * MAP_SIZE.y)

## 建线 + 建节点按钮（只建一次；文字与状态在 refresh 里更新）
func _build_map() -> void:
	if _built:
		return
	_built = true
	for id in Caravan.DEST_ORDER:
		var ln := Line2D.new()
		ln.add_point(HOME_PX)
		ln.add_point(_node_px(str(id)))
		ln.width = 2.0
		ln.default_color = Color(0.55, 0.62, 0.42, 0.55)
		ln.z_index = 0
		map_area.add_child(ln)
		lines[str(id)] = ln
	# 家园营地
	var home_l := TU.label("⛺ 营地", 13, TU.COL_ACCENT)
	home_l.position = HOME_PX + Vector2(-14, 6)
	map_area.add_child(home_l)
	# v2.7：营地级的动态警示（野火/瘟疫/缺粮），贴在营地旁
	home_alert_l = TU.label("", 12, TU.COL_DANGER)
	home_alert_l.position = HOME_PX + Vector2(-14, 24)
	home_alert_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_area.add_child(home_alert_l)
	for id2 in Caravan.DEST_ORDER:
		var d: Dictionary = Caravan.DESTS.get(str(id2), {})
		var b := TU.btn(str(d.get("name", id2)), func() -> void: _select(str(id2)), Vector2(118, 30))
		b.position = _node_px(str(id2)) - Vector2(59, 15)
		b.tooltip_text = str(d.get("desc", ""))
		map_area.add_child(b)
		node_btns[str(id2)] = b

func toggle() -> void:
	if visible:
		close_win()
		return
	var vp := get_viewport_rect().size
	_default_pos = Vector2(clampf(vp.x * 0.5 - 430.0, 16.0, maxf(16.0, vp.x - 860.0)), 70.0)
	open_win()
	refresh()

func _select(id: String) -> void:
	sel = id
	refresh()

## v2.10 动态标记：窗口可见时推进动画时钟，重画脉冲环并让在途 ▲ 上下浮动
func _process(delta: float) -> void:
	if not visible:
		return
	anim_t += delta
	if marker_layer != null:
		marker_layer.queue_redraw()
	for m in markers.values():
		if is_instance_valid(m) and m.has_meta("base"):
			var base: Vector2 = m.get_meta("base")
			m.position = base + Vector2(0, sin(anim_t * 4.0) * 2.5)

## 目的地节点的脉冲色（静态纯函数，便于无头断言）：alpha=0 表示没有动态标记
static func pulse_color(id: String, sit: Dictionary) -> Color:
	if int(sit.get("raiders", 0)) > 0:
		return Color(1.0, 0.35, 0.25, 1.0)
	var spanish_task: bool = bool(sit.get("task", false)) \
		and str(sit.get("task_faction", "")) == "spanish"
	var tribe_task: bool = bool(sit.get("task", false)) and not spanish_task
	match id:
		"empire":
			if bool(sit.get("empire", false)):
				return Color(1.0, 0.85, 0.40, 1.0)
		"ruins":
			if bool(sit.get("ruins", false)):
				return Color(1.0, 0.85, 0.40, 1.0)
		"market":
			if bool(sit.get("famine", false)):
				return Color(1.0, 0.45, 0.30, 1.0)
			if int(sit.get("traders", 0)) > 0:
				return Color(0.95, 0.85, 0.35, 1.0)
		"serpent":
			if tribe_task:
				return Color(1.0, 0.85, 0.40, 1.0)
			if bool(sit.get("tribe_ally", false)):
				return Color(0.45, 0.95, 0.60, 1.0)
			if bool(sit.get("tribe_friendly", false)):
				return Color(0.60, 0.90, 0.60, 0.7)
		"spanish":
			if spanish_task:
				return Color(0.70, 0.90, 1.0, 1.0)
			if bool(sit.get("spanish", false)):
				return Color(0.70, 0.90, 1.0, 0.6)
	return Color(0, 0, 0, 0)

## 脉冲环图层：按当前态势在目的地节点上画扩散环（危险红 / 待抉择金 / 友善绿 / 遇伏红）
class MarkerLayer extends Control:
	var view
	var dest_order: Array = []
	func _draw() -> void:
		if view == null:
			return
		var w = Session.world
		if w == null:
			return
		var sit: Dictionary = view.situation(w)
		var t: float = view.anim_t
		for id in dest_order:
			var sid := str(id)
			var col: Color = view.pulse_color(sid, sit)
			for cv in w.caravans:
				if str(cv.get("dest", "")) == sid and bool(cv.get("ambushed", false)):
					col = Color(1.0, 0.35, 0.25, 1.0)
			if col.a <= 0.0:
				continue
			var c: Vector2 = view._node_px(sid)
			for k in 2:
				var ph: float = fmod(t * 0.8 + float(k) * 0.5, 1.0)
				draw_arc(c, 18.0 + ph * 28.0, 0, TAU, 28,
					Color(col.r, col.g, col.b, (1.0 - ph) * 0.85), 2.0)

func refresh() -> void:
	var w = Session.world
	if w == null:
		close_win()
		return
	_redraw_terrain(w)
	var pack: int = Caravan.pack_animals(w)
	for id in Caravan.DEST_ORDER:
		var d: Dictionary = Caravan.DESTS.get(str(id), {})
		var btn: Button = node_btns.get(str(id))
		if btn == null:
			continue
		var busy := false
		for cv in w.caravans:
			if str(cv.get("dest", "")) == str(id):
				busy = true
		var gate := ""
		if d.has("need_met") and not _Factions_met(w, str(d.need_met)):
			gate = "（未接触）"
		btn.text = "%s%s" % [str(d.get("name", id)), " · 在途" if busy else gate]
		btn.modulate = TU.COL_WARN if busy else (TU.COL_TEXT_DIM if gate != "" else Color.WHITE)
		var ln: Line2D = lines.get(str(id))
		if ln != null:
			ln.default_color = Color(0.95, 0.80, 0.35, 0.9) if str(id) == sel \
				else (Color(0.85, 0.55, 0.30, 0.8) if busy else Color(0.55, 0.62, 0.42, 0.55))
	_update_markers(w)
	_update_alerts(w)
	var dsel: Dictionary = Caravan.DESTS.get(sel, {})
	var faction: String = str(dsel.get("faction", ""))
	var extra := ""
	if faction != "":
		extra = "　派系：%s（关系 %.0f）" % [_Factions_name(faction), _Factions_rel(w, faction)]
	var loot_parts: Array = []
	for item in dsel.get("loot", {}):
		loot_parts.append(str(Defs.ITEMS.get(item, {}).get("name", item)))
	detail_l.text = "【%s】%s\n往返约 %d 天，风险 %d%%；可能带回：%s%s%s" % [
		str(dsel.get("name", sel)), str(dsel.get("desc", "")), int(dsel.get("days", 2)),
		int(float(dsel.get("risk", 0.0)) * 100.0), "、".join(loot_parts), extra,
		"　驮畜随行：%d 头（负重 +%d）" % [pack, pack * 4] if pack > 0 else ""]

## 动态态势（v2.6 起，v2.7 扩展）：袭击 / 野火 / 瘟疫 / 缺粮 / 商队来访 / 远征遇伏 /
## 帝国来信 / 遗迹抉择 / 在途远征，直接标在地图顶部并高亮相关节点。
## 静态快照函数：UI 回归测试可直接断言，不依赖窗口实例。
static func situation(w) -> Dictionary:
	var s := {"raiders": 0, "fires": 0, "plague": 0, "famine": false, "traders": 0,
		"caravans": 0, "ambushed": 0, "empire": false, "ruins": false,
		"task": false, "tribe_friendly": false, "spanish": false, "faction_task": "",
		"task_faction": "", "tribe_ally": false}
	if w == null:
		return s
	s["raiders"] = w.count_faction(1)
	s["fires"] = (w.fires as Dictionary).size()
	for cid in w.colonists:
		var c = w.entities.get(int(cid))
		if c != null and not c.dead and (c.diseases as Dictionary).has("plague"):
			s["plague"] = int(s["plague"]) + 1
	var food := 0
	for it in FOOD_ITEMS:
		food += w.count_item(str(it))
	s["famine"] = food <= 0 and w.colonists.size() > 0
	s["traders"] = w.count_faction(2)
	s["caravans"] = (w.caravans as Array).size()
	for cv in w.caravans:
		if bool(cv.get("ambushed", false)):
			s["ambushed"] = int(s["ambushed"]) + 1
	for ch in w.pending_choices:
		var kind := str(ch.get("kind", ""))
		if kind == "imperial":
			s["empire"] = true
		elif kind == "ruins":
			s["ruins"] = true
		elif kind == "faction_task":
			s["task"] = true
			s["faction_task"] = str(ch.get("title", ""))
			s["task_faction"] = str((ch.get("ctx", {}) as Dictionary).get("fid", "tribe"))
	# v2.9：派系交情态势（友善部落 / 已接触西班牙），高亮对应目的地
	var F = load("res://scripts/sim/factions.gd")
	s["tribe_friendly"] = F.met(w, "tribe") and F.rel(w, "tribe") >= 20.0
	s["spanish"] = F.met(w, "spanish")
	s["tribe_ally"] = F.ally(w, "tribe")
	return s

func _update_alerts(w) -> void:
	if alert_l == null:
		return
	var sit: Dictionary = situation(w)
	var parts: Array = []
	if int(sit.raiders) > 0:
		parts.append("⚠ 袭击中 ×%d" % int(sit.raiders))
	if int(sit.fires) > 0:
		parts.append("🔥 野火 ×%d" % int(sit.fires))
	if int(sit.plague) > 0:
		parts.append("☠ 瘟疫 %d 人" % int(sit.plague))
	if bool(sit.famine):
		parts.append("🍖 存粮告急")
	if int(sit.traders) > 0:
		parts.append("💰 商队来访 ×%d" % int(sit.traders))
	if int(sit.ambushed) > 0:
		parts.append("⚔ 远征遇伏 ×%d" % int(sit.ambushed))
	if bool(sit.task):
		parts.append("%s待抉择" % str(sit.faction_task))
	if bool(sit.tribe_friendly):
		parts.append("部落友善")
	if bool(sit.spanish):
		parts.append("西班牙已接触")
	if bool(sit.empire):
		parts.append("帝国来信待抉择")
	if bool(sit.ruins):
		parts.append("遗迹探索待抉择")
	if int(sit.caravans) > 0:
		parts.append("远征队 ×%d" % int(sit.caravans))
	alert_l.text = " ｜ ".join(parts)
	alert_l.visible = not parts.is_empty()
	# 高亮相关目的地节点（在 refresh 已设置的状态色上叠加强调）
	var emp: Button = node_btns.get("empire")
	if emp != null and bool(sit.empire):
		emp.modulate = Color(1.0, 0.85, 0.40)
	var rui: Button = node_btns.get("ruins")
	if rui != null and bool(sit.ruins):
		rui.modulate = Color(1.0, 0.85, 0.40)
	var mkt: Button = node_btns.get("market")
	if mkt != null and int(sit.traders) > 0:
		mkt.modulate = Color(0.95, 0.85, 0.35)
	# v2.9：部落请托/友善高亮羽蛇节点；已接触西班牙高亮西属节点
	var serp: Button = node_btns.get("serpent")
	if serp != null and (bool(sit.tribe_ally) or (bool(sit.task) and str(sit.task_faction) != "spanish") \
			or bool(sit.tribe_friendly)):
		serp.modulate = Color(1.0, 0.85, 0.40)
	var span: Button = node_btns.get("spanish")
	if span != null and (bool(sit.spanish) or (bool(sit.task) and str(sit.task_faction) == "spanish")):
		span.modulate = Color(0.70, 0.90, 1.0)
	# 远征遇伏：把对应目的地节点标红（与 ▲ 位置呼应）
	for cv in w.caravans:
		if not bool(cv.get("ambushed", false)):
			continue
		var nb: Button = node_btns.get(str(cv.get("dest", "")))
		if nb != null:
			nb.modulate = Color(1.0, 0.45, 0.35)
	# 营地级警示：野火/瘟疫/缺粮贴在 ⛺ 旁
	if home_alert_l != null:
		var home_bits: Array = []
		if int(sit.fires) > 0:
			home_bits.append("🔥")
		if int(sit.plague) > 0:
			home_bits.append("☠")
		if bool(sit.famine):
			home_bits.append("🍖")
		home_alert_l.text = ("⚠ " + " ".join(home_bits)) if not home_bits.is_empty() else ""
		home_alert_l.visible = not home_bits.is_empty()
		home_alert_l.tooltip_text = "营地告急：野火 / 瘟疫 / 缺粮" if not home_bits.is_empty() else ""

## 把殖民地的真实地形采样成小图（羊皮纸色），让世界地图有地理底图
func _redraw_terrain(w) -> void:
	if terrain_rect == null or w == null:
		return
	var mw: int = int(w.size.x)
	var mh: int = int(w.size.y)
	if mw <= 0 or mh <= 0:
		return
	var iw := 130
	var ih := 64
	var img := Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	for y in ih:
		var wy: int = int(float(y) / float(ih) * float(mh))
		wy = clampi(wy, 0, mh - 1)
		for x in iw:
			var wx: int = int(float(x) / float(iw) * float(mw))
			wx = clampi(wx, 0, mw - 1)
			var t: int = int(w.terrain[wy * mw + wx])
			img.set_pixel(x, y, _map_color(t))
	terrain_tex = ImageTexture.create_from_image(img)
	terrain_rect.texture = terrain_tex

func _map_color(t: int) -> Color:
	match t:
		Defs.T_WATER:
			return Color(0.20, 0.31, 0.38)
		Defs.T_ROCK:
			return Color(0.42, 0.40, 0.35)
		Defs.T_DIRT:
			return Color(0.53, 0.44, 0.30)
		Defs.T_JUNGLE:
			return Color(0.24, 0.33, 0.21)
	return Color(0.45, 0.51, 0.33)

## 在途远征：按行程比例把 ▲ 画在连线上（去程 0→1，回程 1→0）
func _update_markers(w) -> void:
	for m in markers.values():
		if is_instance_valid(m):
			m.queue_free()
	markers.clear()
	for cv in w.caravans:
		var id := str(cv.get("dest", ""))
		if not node_btns.has(id):
			continue
		var total := 1
		var prog := 0.0
		var depart: int = int(cv.get("depart_t", 0))
		var arrive: int = int(cv.get("arrive_t", 0))
		var ret: int = int(cv.get("return_t", 0))
		if str(cv.get("phase", "travel")) == "return":
			total = maxi(1, ret - arrive)
			prog = 1.0 - clampf(float(int(w.t) - arrive) / float(total), 0.0, 1.0)
		else:
			total = maxi(1, arrive - depart)
			prog = clampf(float(int(w.t) - depart) / float(total), 0.0, 1.0)
		var pos: Vector2 = HOME_PX.lerp(_node_px(id), prog)
		var amb: bool = bool(cv.get("ambushed", false))
		var mk := TU.label("▲", 14, Color(1.0, 0.45, 0.35) if amb else TU.COL_WARN)
		mk.position = pos - Vector2(6, 10)
		mk.set_meta("base", mk.position)
		mk.tooltip_text = "远征队：%d 人" % (cv.get("members", []) as Array).size()
		if amb:
			mk.tooltip_text += "（遭遇伏击）"
		map_area.add_child(mk)
		markers[int(cv.get("id", 0))] = mk

## 进度百分比（供测试/调试）
func caravan_progress(w, cv) -> float:
	var arrive: int = int(cv.get("arrive_t", 0))
	var ret: int = int(cv.get("return_t", 0))
	if str(cv.get("phase", "travel")) == "return":
		return 1.0 - clampf(float(int(w.t) - arrive) / float(maxi(1, ret - arrive)), 0.0, 1.0)
	return clampf(float(int(w.t) - int(cv.get("depart_t", 0))) / float(maxi(1, arrive - int(cv.get("depart_t", 0)))), 0.0, 1.0)

func _open_expedition() -> void:
	if hud != null and hud.expedition_window != null:
		hud.expedition_window.open_with_dest(sel)

func _Factions_name(id: String) -> String:
	return load("res://scripts/sim/factions.gd").name_of(id)

func _Factions_rel(w, id: String) -> float:
	return load("res://scripts/sim/factions.gd").rel(w, id)

func _Factions_met(w, id: String) -> bool:
	return load("res://scripts/sim/factions.gd").met(w, id)
