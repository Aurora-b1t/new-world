extends RefCounted
## 所有模拟实体的基类。纯数据（非节点），渲染层按 id 映射节点。

var id := 0
var etype := ""          # "pawn" / "animal" / "item" / "bld"
var cell := Vector2i.ZERO
var pos := Vector2.ZERO  # 浮点瓦片坐标（服务端=真实位置；客户端=插值目标）
var rpos := Vector2.ZERO # 渲染位置（客户端插值用）

func setup(p_id: int, p_etype: String) -> void:
	id = p_id
	etype = p_etype

func base_dict() -> Dictionary:
	return {"i": id, "et": etype, "c": [cell.x, cell.y]}

func load_base(d: Dictionary) -> void:
	id = int(d.i)
	etype = d.et
	cell = Vector2i(int(d.c[0]), int(d.c[1]))
	if d.has("p"):
		pos = Vector2(float(d.p[0]), float(d.p[1]))
		rpos = pos
	else:
		pos = Vector2(cell)
		rpos = pos
