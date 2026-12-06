extends SceneTree
## 静态资源与数据一致性校验（CI 门禁）：
##   - Defs 引用的所有精灵键必须存在于 atlas.json
##   - 配方/建筑/作物/动物引用的物品与科技必须存在
##   - 科技前置无环、配方科技均存在
## 运行：godot --headless --path . -s tests/check_assets.gd

const Defs := preload("res://scripts/data/defs.gd")

var fails: Array = []
var checks := 0

func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails.append(msg)

func _initialize() -> void:
	await process_frame
	var atlas := {}
	var f := FileAccess.open("res://assets/sprites/atlas.json", FileAccess.READ)
	if f == null:
		print("CHECK_ASSETS_FAIL 无法读取 atlas.json")
		quit(1)
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		print("CHECK_ASSETS_FAIL atlas.json 不是字典")
		quit(1)
		return
	for k in parsed:
		atlas[str(k)] = true
	_check(atlas.size() > 0, "atlas 为空")
	# 1) 精灵映射
	for item_id in Defs.SPRITE_OF_ITEM:
		var sp: String = str(Defs.SPRITE_OF_ITEM[item_id])
		_check(atlas.has(sp), "物品 %s 的精灵 %s 不在图集" % [item_id, sp])
		_check(Defs.ITEMS.has(item_id), "SPRITE_OF_ITEM 出现未知物品：%s" % item_id)
	for bld_id in Defs.SPRITE_OF_BUILDING:
		var sp2: String = str(Defs.SPRITE_OF_BUILDING[bld_id])
		_check(atlas.has(sp2), "建筑 %s 的精灵 %s 不在图集" % [bld_id, sp2])
		_check(Defs.BUILDINGS.has(bld_id), "SPRITE_OF_BUILDING 出现未知建筑：%s" % bld_id)
	for animal_id in Defs.ANIMAL_SPRITES:
		var sp3: String = str(Defs.ANIMAL_SPRITES[animal_id])
		_check(atlas.has(sp3), "动物 %s 的精灵 %s 不在图集" % [animal_id, sp3])
		_check(Defs.ANIMALS.has(animal_id), "ANIMAL_SPRITES 出现未知动物：%s" % animal_id)
	# 2) 配方
	for rid in Defs.RECIPES:
		var r: Dictionary = Defs.RECIPES[rid]
		_check(Defs.BUILDINGS.has(str(r.get("bld", ""))), "配方 %s 的工作台不存在：%s" % [rid, r.get("bld", "")])
		for item_id2 in r.get("in", {}):
			_check(Defs.ITEMS.has(str(item_id2)), "配方 %s 的原料不存在：%s" % [rid, item_id2])
		for item_id3 in r.get("out", {}):
			_check(Defs.ITEMS.has(str(item_id3)), "配方 %s 的产物不存在：%s" % [rid, item_id3])
		if Defs.RECIPE_TECH.has(rid):
			_check(Defs.RESEARCH.has(str(Defs.RECIPE_TECH[rid])), "配方 %s 的科技不存在：%s" % [
				rid, Defs.RECIPE_TECH[rid]])
	# 3) 建筑成本与科技
	for bid in Defs.BUILDINGS:
		var b: Dictionary = Defs.BUILDINGS[bid]
		for item_id4 in b.get("cost", {}):
			_check(Defs.ITEMS.has(str(item_id4)), "建筑 %s 的成本物品不存在：%s" % [bid, item_id4])
		if b.has("tech"):
			_check(Defs.RESEARCH.has(str(b.tech)), "建筑 %s 的科技不存在：%s" % [bid, b.tech])
	# 4) 作物与动物产出
	for cid in Defs.CROPS:
		var c: Dictionary = Defs.CROPS[cid]
		_check(Defs.ITEMS.has(str(c.get("yield_item", ""))), "作物 %s 的产物不存在：%s" % [
			cid, c.get("yield_item", "")])
		if c.has("tech"):
			_check(Defs.RESEARCH.has(str(c.tech)), "作物 %s 的科技不存在：%s" % [cid, c.tech])
	for aid in Defs.ANIMALS:
		var a: Dictionary = Defs.ANIMALS[aid]
		for out_id in a.get("drops", {}):
			_check(Defs.ITEMS.has(str(out_id)), "动物 %s 的掉落物不存在：%s" % [aid, out_id])
	# 5) 科技前置与无环
	for tid in Defs.RESEARCH:
		var t: Dictionary = Defs.RESEARCH[tid]
		for req in t.get("req", []):
			_check(Defs.RESEARCH.has(str(req)), "科技 %s 的前置不存在：%s" % [tid, req])
	# DFS 检测环
	var state := {}
	var stack: Array = []
	var cyclic := [false]
	for tid2 in Defs.RESEARCH:
		if cyclic[0]:
			break
		_dfs(str(tid2), Defs.RESEARCH, state, stack, cyclic)
	_check(not cyclic[0], "科技树存在循环前置")
	# 6) JOB_LABELS 引用的配方都存在
	for key in Defs.JOB_LABELS:
		var s: String = str(key)
		if s.begins_with("craft_"):
			_check(Defs.RECIPES.has(s.substr(6)), "任务标签引用了未知配方：%s" % s)
	# 输出
	if fails.is_empty():
		print("CHECK_ASSETS_OK 通过 %d 项检查（图集 %d 键）" % [checks, atlas.size()])
		quit(0)
	else:
		for msg in fails:
			print("CHECK_ASSETS_FAIL ", msg)
		print("CHECK_ASSETS_FAIL 共 %d/%d 项失败" % [fails.size(), checks])
		quit(1)

func _dfs(node: String, table: Dictionary, state: Dictionary, stack: Array, cyclic: Array) -> void:
	if cyclic[0]:
		return
	if state.get(node, 0) == 1:
		cyclic[0] = true
		return
	if state.get(node, 0) == 2:
		return
	state[node] = 1
	stack.append(node)
	for req in table[node].get("req", []):
		_dfs(str(req), table, state, stack, cyclic)
	stack.pop_back()
	state[node] = 2
