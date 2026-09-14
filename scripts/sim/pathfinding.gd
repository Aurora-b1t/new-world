extends RefCounted
## A* 寻路：8方向、禁止斜穿角落。

const DIRS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

static func heur(a: Vector2i, b: Vector2i) -> float:
	var dx: float = absf(float(a.x - b.x))
	var dy: float = absf(float(a.y - b.y))
	return minf(dx, dy) * 0.4142 + absf(dx - dy)

static func _hpush(heap: Array, f: float, node: Vector2i) -> void:
	heap.append([f, node])
	var i: int = heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if heap[p][0] <= heap[i][0]:
			break
		var tmp = heap[p]
		heap[p] = heap[i]
		heap[i] = tmp
		i = p

static func _hpop(heap: Array) -> Vector2i:
	var top: Vector2i = heap[0][1]
	var last = heap.pop_back()
	if heap.size() > 0:
		heap[0] = last
		var i := 0
		while true:
			var l := i * 2 + 1
			var r := i * 2 + 2
			var m := i
			if l < heap.size() and heap[l][0] < heap[m][0]:
				m = l
			if r < heap.size() and heap[r][0] < heap[m][0]:
				m = r
			if m == i:
				break
			var tmp = heap[m]
			heap[m] = heap[i]
			heap[i] = tmp
			i = m
	return top

## pass_fn: Callable(cell: Vector2i) -> bool
static func find_path(w, from: Vector2i, to: Vector2i, pass_fn: Callable, max_iter := 6000) -> Array:
	if from == to:
		return []
	if not w.in_bounds(from) or not w.in_bounds(to):
		return []
	if not pass_fn.call(to):
		var best := Vector2i(-1, -1)
		var bd := 1 << 30
		for d in DIRS:
			var n: Vector2i = to + d
			if w.in_bounds(n) and pass_fn.call(n):
				var dd: int = absi(n.x - from.x) + absi(n.y - from.y)
				if dd < bd:
					bd = dd
					best = n
		if best == Vector2i(-1, -1):
			return []
		to = best
		if from == to:
			return []
	var g := {from: 0.0}
	var came := {}
	var heap: Array = []
	_hpush(heap, heur(from, to), from)
	var found := false
	var iter := 0
	while heap.size() > 0:
		iter += 1
		if iter > max_iter:
			break
		var cur: Vector2i = _hpop(heap)
		if cur == to:
			found = true
			break
		var cg: float = g[cur]
		for d in DIRS:
			var n: Vector2i = cur + d
			if not w.in_bounds(n) or not pass_fn.call(n):
				continue
			if d.x != 0 and d.y != 0:
				if not pass_fn.call(Vector2i(cur.x + d.x, cur.y)) \
						or not pass_fn.call(Vector2i(cur.x, cur.y + d.y)):
					continue
			var ng: float = cg + (1.4142 if (d.x != 0 and d.y != 0) else 1.0)
			if not g.has(n) or ng < g[n] - 0.0001:
				g[n] = ng
				came[n] = cur
				_hpush(heap, ng + heur(n, to), n)
	if not found:
		return []
	var path: Array = []
	var c: Vector2i = to
	while c != from:
		path.append(c)
		c = came[c]
	path.reverse()
	return path
