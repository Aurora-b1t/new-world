extends "res://scripts/sim/entity.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 动物。temper: flee(见人逃跑) / retaliate(受击反击) / predator(主动捕猎) / docile(家畜温顺)
## domestic=true 的家畜待在围栏（pen）附近，可被屠宰；幼崽（age<2.5天）不产出不繁殖。

const DAY_TICKS := 2400

var species := "deer"
var hp := 45.0
var max_hp := 45.0
var temper := "flee"
var path: Array = []          # Array[Vector2i]
var state := "wander"         # wander / flee / chase / leave
var target_id := 0
var attack_cd := 0.0
var wander_cd := 0.0
var flee_from := Vector2i(-9999, -9999)
var order_cell := Vector2i(-1, -1)
# 畜牧：驯化进度（喂食次数）、是否家畜、成年所需tick、下次产出tick、所属围栏格
var tame_prog := 0.0
var domestic := false
var age := 0.0                # 存活tick；野生个体出生即为成年
var prod_at := 0
var pen := Vector2i(-1, -1)

func setup_animal(p_id: int, p_species: String, p_cell: Vector2i) -> void:
	setup(p_id, "animal")
	species = p_species
	max_hp = float(Defs.ANIMALS[p_species].hp)
	hp = max_hp
	temper = Defs.ANIMALS[p_species].temper
	cell = p_cell
	pos = Vector2(p_cell) + Vector2(0.5, 0.5)
	rpos = pos
	age = float(DAY_TICKS) * 3.0

func is_adult() -> bool:
	return float(age) >= float(DAY_TICKS) * 2.5

func net_dict(full := true) -> Dictionary:
	var d := base_dict()
	d["p"] = [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01)]
	d["hp"] = int(ceil(hp))
	d["st"] = state
	d["dm"] = 1 if domestic else 0
	d["ju"] = 0 if is_adult() else 1
	if full:
		d["sp"] = species
		d["mx"] = int(max_hp)
		d["ag"] = int(age)
		d["tm"] = temper
	if tame_prog > 0.0:
		d["tp"] = int(tame_prog)
	return d

func to_dict() -> Dictionary:
	return {"et": "animal", "id": id, "cell": [cell.x, cell.y], "sp": species, "hp": hp,
		"dm": domestic, "ag": age, "pa": prod_at, "tp": tame_prog, "tm": temper,
		"pen": [pen.x, pen.y]}

static func from_dict(d: Dictionary):
	var a = load("res://scripts/sim/animal.gd").new()
	a.setup_animal(int(d.id), str(d.sp), Vector2i(int(d.cell[0]), int(d.cell[1])))
	a.hp = float(d.hp)
	a.domestic = bool(d.get("dm", false))
	a.age = float(d.get("ag", float(DAY_TICKS) * 3.0))
	a.prod_at = int(d.get("pa", 0))
	a.tame_prog = float(d.get("tp", 0.0))
	a.temper = str(d.get("tm", a.temper))
	# 家畜必须恢复温顺性情：否则读档后已驯化家畜又变回野生逻辑/图像错乱
	if a.domestic:
		a.temper = "docile"
	var pc: Array = d.get("pen", [-1, -1])
	a.pen = Vector2i(int(pc[0]), int(pc[1]))
	return a
