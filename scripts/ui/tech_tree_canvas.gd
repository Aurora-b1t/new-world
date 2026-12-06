extends Control
## 图形化科技树（Phase 4）：
##   - 每个分支一行、按依赖深度分列，前置连线清晰
##   - 状态着色：已完成绿 / 可研究黄 / 前置未满足灰；当前目标高亮描边
##   - 悬停显示详情，点击可设为研究目标；画布本身支持横向滚动

const TU := preload("res://scripts/ui/theme_util.gd")

var nodes: Array = []      # [{tech, rect, done, avail, target}]
var hover := ""
var on_pick: Callable
var hover_cb: Callable
var _world = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

func setup(w) -> void:
	_world = w
	nodes.clear()
	hover = ""
	var branches: Array = Defs.RESEARCH_BRANCHES.keys()
	var depth_cache := {}
	var max_x := 0.0
	var max_y := 0.0
	for tech in Defs.RESEARCH:
		var br: String = str(Defs.RESEARCH[tech].branch)
		var bi: int = branches.find(br)
		if bi < 0:
			bi = branches.size()
		var d: int = _depth(str(tech), depth_cache)
		var rect := Rect2(Vector2(18.0 + d * 128.0, 16.0 + bi * 64.0), Vector2(116, 46))
		max_x = maxf(max_x, rect.end.x)
		max_y = maxf(max_y, rect.end.y)
		nodes.append({
			"tech": str(tech), "rect": rect,
			"done": w.research_done.has(tech),
			"avail": w.tech_available(tech),
			"target": str(w.research_target) == str(tech),
		})
	custom_minimum_size = Vector2(max_x + 40.0, max_y + 24.0)
	size = custom_minimum_size
	queue_redraw()

func _depth(tech: String, cache: Dictionary) -> int:
	if cache.has(tech):
		return int(cache[tech])
	var reqs: Array = Defs.RESEARCH[tech].get("req", [])
	if reqs.is_empty():
		cache[tech] = 0
		return 0
	var m := 0
	for r in reqs:
		if Defs.RESEARCH.has(str(r)):
			m = maxi(m, _depth(str(r), cache) + 1)
	cache[tech] = m
	return m

func _node_rect(tech: String) -> Rect2:
	for n in nodes:
		if str(n.tech) == tech:
			return n.rect
	return Rect2()

func _draw() -> void:
	var f := get_theme_default_font()
	if f == null:
		return
	# 前置连线
	for n in nodes:
		var to: Rect2 = n.rect
		for req in Defs.RESEARCH[String(n.tech)].get("req", []):
			var from := _node_rect(str(req))
			if from.size.x <= 0.0:
				continue
			var req_done := false
			for m in nodes:
				if str(m.tech) == str(req):
					req_done = bool(m.done)
					break
			var col := Color(0.45, 0.62, 0.35, 0.85) if req_done else Color(0.32, 0.32, 0.30, 0.8)
			var a := Vector2(from.end.x, from.position.y + from.size.y * 0.5)
			var b := Vector2(to.position.x, to.position.y + to.size.y * 0.5)
			var mid := Vector2((a.x + b.x) * 0.5, a.y)
			draw_line(a, mid, col, 1.4)
			draw_line(mid, Vector2(mid.x, b.y), col, 1.4)
			draw_line(Vector2(mid.x, b.y), b, col, 1.4)
	# 节点
	for n in nodes:
		var r: Rect2 = n.rect
		var fill := Color(0.14, 0.17, 0.12, 0.95)
		var border := Color(0.28, 0.32, 0.24)
		var txt_col := Color(0.72, 0.76, 0.66)
		if bool(n.done):
			fill = Color(0.10, 0.24, 0.13, 0.95)
			border = Color(0.40, 0.72, 0.40)
			txt_col = Color(0.72, 0.95, 0.72)
		elif bool(n.avail):
			fill = Color(0.28, 0.25, 0.12, 0.95)
			border = Color(0.85, 0.72, 0.32)
			txt_col = Color(0.98, 0.90, 0.62)
		if bool(n.target):
			border = TU.COL_ACCENT_HI
		if str(n.tech) == hover:
			border = Color(1, 1, 1)
		draw_rect(r, fill, true)
		draw_rect(r, border, false, 1.6 if (bool(n.target) or str(n.tech) == hover) else 1.0)
		var d: Dictionary = Defs.RESEARCH[String(n.tech)]
		var label := str(d.name)
		var cost := "%d" % int(d.cost)
		draw_string(f, Vector2(r.position.x, r.position.y + 20), label,
			HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 11, txt_col)
		draw_string(f, Vector2(r.position.x, r.position.y + 37), ("✓" if bool(n.done) else cost),
			HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 10,
			Color(0.55, 0.85, 0.55) if bool(n.done) else Color(0.68, 0.62, 0.40))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _hit((event as InputEventMouseMotion).position)
		if h != hover:
			hover = h
			if hover_cb.is_valid():
				hover_cb.call(hover)
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var tech := _hit(mb.position)
			if tech != "":
				for n in nodes:
					if str(n.tech) == tech and not bool(n.done) and bool(n.avail):
						if on_pick.is_valid():
							on_pick.call(tech)
						break
				accept_event()

func _hit(pos: Vector2) -> String:
	for n in nodes:
		if (n.rect as Rect2).has_point(pos):
			return str(n.tech)
	return ""
