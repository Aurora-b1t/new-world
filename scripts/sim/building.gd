extends "res://scripts/sim/entity.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 建筑：蓝图/建成两态，含材料送达、库存（灶台）、拆除标记。

var def_id := ""
var state := "bp"              # "bp" 蓝图 | "ok" 建成
var delivered := {}            # item_id -> 已送达数量
var hp := 1.0
var deconstruct := false       # 拆除标记
var inv := {}                  # 灶台库存 item_id -> count
var build_progress := 0.0      # 0..1 施工进度
var bed_user := 0              # 睡在这张床上的 pawn id
var bed_owner := 0             # 认领这张床的 pawn id（每床一人）
var used := false              # 坟墓是否已占用
var users: Array = []          # 餐桌餐位：正在此用餐的 pawn id 列表
## 工单（Bill）队列：玩家为工作台配置的生产任务
## [{recipe, mode: "times"|"maintain"|"forever", qty, done, paused}]
var bills: Array = []

func setup_bld(p_id: int, p_def: String, p_cell: Vector2i) -> void:
	setup(p_id, "bld")
	def_id = p_def
	cell = p_cell
	pos = Vector2(p_cell) + Vector2(0.5, 0.5)
	rpos = pos
	hp = 1.0

func cost() -> Dictionary:
	return Defs.BUILDINGS[def_id].cost

func is_blueprint() -> bool:
	return state == "bp"

func net_dict(_full := true) -> Dictionary:
	var d := base_dict()
	d["df"] = def_id
	d["bp"] = 1 if state == "bp" else 0
	d["hp"] = int(hp)
	d["pr"] = int(build_progress * 100)
	if deconstruct:
		d["dc"] = 1
	if not inv.is_empty():
		var inv_a := []
		for k in inv:
			inv_a.append([k, inv[k]])
		d["iv"] = inv_a
	if state == "bp":
		var dl := []
		for k in delivered:
			dl.append([k, delivered[k]])
		d["dl"] = dl
	if bool(used):
		d["us"] = 1
	# P1-14：漏发 bed_user 会让客户端每 0.25 秒把这张床的占用清零（有人睡看起来没人睡）
	if int(bed_user) != 0:
		d["bu"] = bed_user
	if bool(bed_owner):
		d["ow"] = bed_owner
	if not users.is_empty():
		d["tu"] = users.duplicate()
	if not bills.is_empty():
		var bl := []
		for b in bills:
			bl.append([str(b.recipe), str(b.get("mode", "forever")), int(b.get("qty", 1)),
				int(b.get("done", 0)), 1 if bool(b.get("paused", false)) else 0])
		d["bl"] = bl
	return d

func to_dict() -> Dictionary:
	return {
		"et": "bld", "id": id, "cell": [cell.x, cell.y], "df": def_id,
		"state": state, "hp": hp, "pr": build_progress,
		"dc": deconstruct, "inv": inv, "dl": delivered,
		"bu": bed_user, "ow": bed_owner, "us": 1 if bool(used) else 0,
		"users": users.duplicate(), "bills": bills.duplicate(true),
	}

static func from_dict(d: Dictionary) -> Object:
	var e: Object = load("res://scripts/sim/building.gd").new()
	e.setup_bld(int(d.id), d.df, Vector2i(int(d.cell[0]), int(d.cell[1])))
	e.state = d.state
	e.hp = float(d.hp)
	e.build_progress = float(d.get("pr", 0.0))
	e.deconstruct = bool(d.get("dc", false))
	e.inv = d.get("inv", {}).duplicate()
	e.delivered = d.get("dl", {}).duplicate()
	e.bed_user = int(d.get("bu", 0))
	e.bed_owner = int(d.get("ow", 0))
	e.used = int(d.get("us", 0)) == 1
	e.users = d.get("users", []).duplicate()
	e.bills = d.get("bills", []).duplicate(true)
	return e
