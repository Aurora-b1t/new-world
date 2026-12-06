extends "res://scripts/ui/ui_window.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 殖民地统计（Phase 4）：人口/食物/心情/财富趋势图 + 当日概览。

var hud
var summary_l: Label
var charts: Array = []

class MiniChart extends Control:
	var values: Array = []
	var line_color := Color(0.72, 0.92, 0.60)
	var chart_title := ""

	func setup(p_title: String, p_color: Color) -> void:
		chart_title = p_title
		line_color = p_color
		custom_minimum_size = Vector2(260, 118)

	func set_values(vals: Array) -> void:
		values = vals
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.08, 0.05, 0.85))
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1, 1)), Color(0.22, 0.28, 0.20, 0.9), false, 1.0)
		var f := get_theme_default_font()
		if f == null:
			return
		draw_string(f, Vector2(6, 14), chart_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			Color(0.72, 0.78, 0.66))
		if values.size() < 2:
			draw_string(f, Vector2(6, size.y * 0.55), "数据不足（第 2 天起记录）",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.48, 0.54, 0.46))
			return
		var mn := INF
		var mx := -INF
		for v in values:
			mn = minf(mn, float(v))
			mx = maxf(mx, float(v))
		if mx - mn < 0.001:
			mx = mn + 1.0
		var pts := PackedVector2Array()
		var inner := Rect2(Vector2(8, 22), Vector2(size.x - 16, size.y - 30))
		for i in values.size():
			var x: float = inner.position.x + inner.size.x * float(i) / float(values.size() - 1)
			var y: float = inner.position.y + inner.size.y * (1.0 - (float(values[i]) - mn) / (mx - mn))
			pts.append(Vector2(x, y))
		draw_polyline(pts, line_color, 1.6)
		draw_circle(pts[pts.size() - 1], 2.2, line_color)
		draw_string(f, Vector2(6, size.y - 5), "最低 %d · 最高 %d · 当前 %d" % [
			int(mn), int(mx), int(values[values.size() - 1])],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.55, 0.62, 0.52))

func _ready() -> void:
	super()
	set_title("殖民地统计")
	content.custom_minimum_size = Vector2(600, 0)
	summary_l = TU.label("", 13, TU.COL_TEXT)
	summary_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_l.custom_minimum_size = Vector2(560, 0)
	content.add_child(summary_l)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	content.add_child(grid)
	var defs := [
		["pop", "人口", Color(0.65, 0.88, 1.0)],
		["food", "食物储备", Color(0.85, 0.80, 0.35)],
		["mood", "平均心情", Color(0.55, 0.95, 0.65)],
		["wealth", "殖民地财富", Color(0.95, 0.72, 0.35)],
	]
	for d in defs:
		var chart := MiniChart.new()
		chart.setup(str(d[1]), d[2] as Color)
		grid.add_child(chart)
		charts.append({"key": str(d[0]), "chart": chart})

func toggle() -> void:
	if visible:
		close_win()
		return
	open_win()
	refresh()

func refresh() -> void:
	var w = Session.world
	if w == null:
		close_win()
		return
	if not visible:
		return
	var hist: Array = w.history
	# 概览
	var pop: int = w.colonists.size()
	var mood_sum := 0.0
	var hungry := 0
	var tired := 0
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p == null:
			continue
		mood_sum += float(p.mood)
		if float(p.hunger) < 30.0:
			hungry += 1
		if float(p.sleep) < 30.0:
			tired += 1
	var avg_mood: int = int(roundf(mood_sum / float(maxi(1, pop))))
	summary_l.text = "第 %d 天 · %s · %s · 人口 %d · 平均心情 %d · 饥饿 %d · 疲惫 %d · 财富 %d · 击毙袭击者 %d\n历史记录 %d 天（每日自动快照）" % [
		w.day(), w.clock_text(), str(Defs.SEASONS[w.season].name), pop, avg_mood, hungry, tired,
		int(w.wealth()), int(w.stats.get("raiders_slain", 0)), hist.size()]
	for entry in charts:
		var vals: Array = []
		for h in hist:
			vals.append(float(h.get(str(entry.key), 0.0)))
		(entry.chart as MiniChart).set_values(vals)
