extends "res://scripts/sim/entity.gd"
## 野生动物。temper: flee(见人逃跑) / retaliate(受击反击) / predator(主动捕猎)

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

func setup_animal(p_id: int, p_species: String, p_cell: Vector2i) -> void:
	setup(p_id, "animal")
	species = p_species
	max_hp = float(Defs.ANIMALS[p_species].hp)
	hp = max_hp
	temper = Defs.ANIMALS[p_species].temper
	cell = p_cell
	pos = Vector2(p_cell) + Vector2(0.5, 0.5)
	rpos = pos

func net_dict() -> Dictionary:
	var d := base_dict()
	d["sp"] = species
	d["hp"] = int(ceil(hp))
	d["mx"] = int(max_hp)
	d["st"] = state
	return d

func to_dict() -> Dictionary:
	return {"et": "animal", "id": id, "cell": [cell.x, cell.y], "sp": species, "hp": hp}
