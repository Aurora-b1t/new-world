extends "res://scripts/sim/entity.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 地面上的物品堆（含尸体与植被：_tree/_berry_bush/_boulder 等）。

var item_id := ""
var count := 1
var reserved := 0     # 已被任务预订的数量
var rot := 0.0        # 尸体腐烂计时（tick）
var variant := 0      # 外观变体（树等）
var has_berries := false
var regrow := 0.0
var fresh := -1.0     # 食物新鲜度（剩余天数；-1 = 不会腐烂）

func setup_item(p_id: int, p_item: String, p_count: int, p_cell: Vector2i) -> void:
	setup(p_id, "item")
	item_id = p_item
	count = p_count
	cell = p_cell
	pos = Vector2(p_cell) + Vector2(0.5, 0.5)
	rpos = pos
	fresh = shelf_days()

## 该物品的保鲜天数（无 shelf 定义 = 永不变质）
func shelf_days() -> float:
	var d: Dictionary = Defs.ITEMS.get(item_id, {})
	return float(d.get("shelf", -1.0))

func is_perishable() -> bool:
	return fresh > 0.0 and shelf_days() > 0.0

func sprite_name() -> String:
	if item_id == "_tree":
		return "tree_a" if variant == 0 else "tree_b"
	if item_id == "_berry_bush":
		return "berry_bush" if has_berries else "berry_bush_empty"
	if item_id == "_herb_bush":
		return "herb_bush" if has_berries else "herb_bush_empty"
	if item_id == "_boulder":
		return "boulder"
	if item_id == "_boulder_iron":
		return "boulder_iron"
	if item_id == "_boulder_gold":
		return "boulder_gold"
	return Defs.SPRITE_OF_ITEM.get(item_id, "it_wood")

func net_dict(_full := true) -> Dictionary:
	var d := base_dict()
	d["it"] = item_id
	d["n"] = count
	if item_id == "_berry_bush" or item_id == "_herb_bush":
		d["hb"] = 1 if has_berries else 0
		d["vr"] = variant
	if fresh > 0.0:
		d["fr"] = int(fresh * 10.0)
	return d

func to_dict() -> Dictionary:
	var d := {"et": "item", "id": id, "cell": [cell.x, cell.y], "it": item_id, "n": count}
	if item_id == "_tree" or item_id == "_berry_bush" or item_id == "_herb_bush":
		d["vr"] = variant
		d["hb"] = has_berries
		d["rg"] = regrow
	# 尸体腐烂进度与逝者姓名；否则读档后腐烂计时归零、墓碑无名字
	if Defs.ITEMS.has(item_id) and Defs.ITEMS[item_id].get("cat", "") == "corpse":
		d["rot"] = rot
		if has_meta("who"):
			d["who"] = str(get_meta("who"))
	if fresh > 0.0:
		d["fr"] = fresh
	return d

static func from_dict(d: Dictionary) -> Object:
	var e = load("res://scripts/sim/item_entity.gd").new()
	e.setup_item(int(d.id), d.it, int(d.n), Vector2i(int(d.cell[0]), int(d.cell[1])))
	e.variant = int(d.get("vr", 0))
	e.has_berries = bool(d.get("hb", true))
	e.regrow = float(d.get("rg", 0.0))
	e.rot = float(d.get("rot", 0.0))
	if d.has("fr"):
		e.fresh = float(d.fr)
	if d.has("who"):
		e.set_meta("who", str(d.who))
	return e
