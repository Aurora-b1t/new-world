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
var _built := false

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
	content.add_child(map_area)
	_build_map()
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

func refresh() -> void:
	var w = Session.world
	if w == null:
		close_win()
		return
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
		var mk := TU.label("▲", 14, TU.COL_WARN)
		mk.position = pos - Vector2(6, 10)
		mk.tooltip_text = "远征队：%d 人" % (cv.get("members", []) as Array).size()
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
