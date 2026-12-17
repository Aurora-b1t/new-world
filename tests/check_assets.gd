extends SceneTree
## 静态资源与数据一致性校验（CI 门禁）：
##   - Defs 引用的所有精灵键必须存在于 atlas.json（物品/建筑/动物/地形/作物/特效）
##   - 配方/建筑/作物/动物引用的物品与科技必须存在
##   - 科技前置无环、配方科技均存在、菜单项可建造
##   - 数据字段自洽：动物产出、狩猎掉落、建筑菜单、地形贴图
## 运行：godot --headless --path . -s tests/check_assets.gd

const Defs := preload("res://scripts/data/defs.gd")
const Health := preload("res://scripts/sim/health.gd")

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
	# 1) 精灵映射：物品 / 建筑 / 动物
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
	# 1b) 反向覆盖：每个物品/建筑都必须有精灵（避免新道具静默无图）
	for item_id2 in Defs.ITEMS:
		_check(Defs.SPRITE_OF_ITEM.has(item_id2), "物品 %s 缺少精灵映射" % item_id2)
	for bld_id2 in Defs.BUILDINGS:
		_check(Defs.SPRITE_OF_BUILDING.has(bld_id2), "建筑 %s 缺少精灵映射" % bld_id2)
	for animal_id2 in Defs.ANIMALS:
		_check(Defs.ANIMAL_SPRITES.has(animal_id2), "动物 %s 缺少精灵映射" % animal_id2)
	# 1c) 地形贴图（原审计漏检：TERRAIN_TILES 完全没校验过）
	for tid in Defs.TERRAIN_TILES:
		var tiles: Array = Defs.TERRAIN_TILES[tid]
		_check(not tiles.is_empty(), "地形 %d 没有贴图" % int(tid))
		for tn in tiles:
			_check(atlas.has(str(tn)), "地形 %d 的贴图 %s 不在图集" % [int(tid), tn])
	# 1d) 建造菜单：每项都必须可建造（原审计漏检 BUILD_MENU）
	for menu_def in Defs.BUILD_MENU:
		_check(Defs.BUILDINGS.has(str(menu_def)), "建造菜单出现未知建筑：%s" % menu_def)
	# 1e) 作物三阶段贴图（原审计漏检作物与特效精灵）
	for cid2 in Defs.CROPS:
		for stage in 3:
			var cn := "crop_%s_%d" % [str(cid2), stage]
			_check(atlas.has(cn), "作物 %s 的阶段 %d 贴图 %s 缺失" % [str(cid2), stage, cn])
	# 1f) 特效与界面必需图块
	for fx_key in ["fx_flash", "fx_fire", "fx_arrow", "frame_overlay", "f_soil"]:
		_check(atlas.has(fx_key), "必需图块 %s 不在图集" % fx_key)
	# 1h) Autotile：木墙/石墙各 16 态变体必须齐备
	for prefix in ["b_wall_wood_auto", "b_wall_stone_auto"]:
		for mask in 16:
			var key := "%s_%d" % [str(prefix), mask]
			_check(atlas.has(key), "Autotile 图块缺失：%s" % key)
	# 1h3) Phase 6：角色分层素材（身体/着装/头部/头发/帽饰）必须齐备
	var PL = load("res://scripts/render/pawn_look.gd")
	for lk in PL.all_keys():
		_check(atlas.has(str(lk)), "角色分层素材缺失：%s" % str(lk))
	# 1h2) Phase 6：外部像素覆盖目录（res://assets/override 与 user://assets/override）
	#      —— 同键会替换图集；不能加载的图与拼错的键必须在门禁里暴露
	var SO = load("res://scripts/render/sprite_override.gd")
	SO.clear_cache()
	SO.reload()
	for ov_err in SO.errors:
		_check(false, "覆盖图加载失败：%s" % str(ov_err))
	for ov_key in SO.keys():
		_check(atlas.has(str(ov_key)), "覆盖图的键 %s 不在图集（拼写错误或旧键）" % str(ov_key))
	# 随包示例 Mod：必须通过结构 + 跨表校验（新增 4 条、覆盖 2 条）
	var MT_SAMPLE = load("res://scripts/data/mod_tools.gd")
	var base_sample: Dictionary = {}
	for tname_s in ["items", "weapons", "buildings", "recipes", "crops", "research",
			"animals", "biomes", "difficulties"]:
		var fs := FileAccess.open("res://data/%s.json" % tname_s, FileAccess.READ)
		if fs != null:
			var parsed_s = JSON.parse_string(fs.get_as_text())
			fs.close()
			if typeof(parsed_s) == TYPE_DICTIONARY:
				base_sample[tname_s] = parsed_s
	var rep_sample: Dictionary = MT_SAMPLE.validate_dir("res://samples/mod_sample", base_sample, "2.10.0")
	_check(bool(rep_sample.ok) and (rep_sample.errors as Array).is_empty(),
		"示例 Mod 校验通过（errors=%s）" % str(rep_sample.errors))
	_check(int(rep_sample.added) == 4 and int(rep_sample.modified) == 2, "示例 Mod 新增/覆盖计数")

	print("CHECK_ASSETS_OVERRIDE 覆盖图 %d 张（res:// 与 user://）" % SO.count())
	# Phase 6：整张图集替换（含地形/地板）——尺寸必须与内置一致，否则会整体拒绝
	if SO.has_full_atlas():
		var base_atlas_tex: Texture2D = load("res://assets/sprites/atlas.png")
		_check(SO.full_atlas().get_size() == base_atlas_tex.get_size(),
			"整张覆盖图集尺寸与内置图集不一致")
		print("CHECK_ASSETS_OVERRIDE 使用整张替换图集：", SO.full_atlas_source())

	# 1g) Sprint C：这 12 个曾复用其它图块的物件必须有专属唯一图块
	var unique_ids := ["work_clothes", "leather_coat", "leather_armor", "iron_breastplate",
		"morion", "surgery_table", "sandbags", "stakes", "arrow_slit", "caltrops",
		"rotten", "relic"]
	var sprite_owner := {}
	for item_id_u in Defs.SPRITE_OF_ITEM:
		var sp_u: String = str(Defs.SPRITE_OF_ITEM[item_id_u])
		if sprite_owner.has(sp_u):
			sprite_owner[sp_u].append(str(item_id_u))
		else:
			sprite_owner[sp_u] = [str(item_id_u)]
	for bld_id_u in Defs.SPRITE_OF_BUILDING:
		var sp_b: String = str(Defs.SPRITE_OF_BUILDING[bld_id_u])
		if sprite_owner.has(sp_b):
			sprite_owner[sp_b].append(str(bld_id_u))
		else:
			sprite_owner[sp_b] = [str(bld_id_u)]
	for uid in unique_ids:
		var sprite := ""
		if Defs.SPRITE_OF_ITEM.has(uid):
			sprite = str(Defs.SPRITE_OF_ITEM[uid])
		elif Defs.SPRITE_OF_BUILDING.has(uid):
			sprite = str(Defs.SPRITE_OF_BUILDING[uid])
		_check(sprite != "", "%s 缺少精灵映射" % uid)
		if sprite != "":
			var owners: Array = sprite_owner.get(sprite, [])
			_check(owners.size() == 1 and str(owners[0]) == uid,
				"%s 仍在复用别人的图块 %s（共享者：%s）" % [uid, sprite, str(owners)])
	# 2) 配方
	for rid in Defs.RECIPES:
		var r: Dictionary = Defs.RECIPES[rid]
		_check(Defs.BUILDINGS.has(str(r.get("bld", ""))), "配方 %s 的工作台不存在：%s" % [rid, r.get("bld", "")])
		_check((r.get("in", {}) as Dictionary).size() > 0, "配方 %s 没有原料" % rid)
		_check((r.get("out", {}) as Dictionary).size() > 0, "配方 %s 没有产物" % rid)
		for item_id3 in r.get("in", {}):
			_check(Defs.ITEMS.has(str(item_id3)), "配方 %s 的原料不存在：%s" % [rid, item_id3])
		for item_id4 in r.get("out", {}):
			_check(Defs.ITEMS.has(str(item_id4)), "配方 %s 的产物不存在：%s" % [rid, item_id4])
		if Defs.RECIPE_TECH.has(rid):
			_check(Defs.RESEARCH.has(str(Defs.RECIPE_TECH[rid])), "配方 %s 的科技不存在：%s" % [
				rid, Defs.RECIPE_TECH[rid]])
	# 3) 建筑成本与科技
	for bid in Defs.BUILDINGS:
		var b: Dictionary = Defs.BUILDINGS[bid]
		for item_id5 in b.get("cost", {}):
			_check(Defs.ITEMS.has(str(item_id5)), "建筑 %s 的成本物品不存在：%s" % [bid, item_id5])
		if b.has("tech"):
			_check(Defs.RESEARCH.has(str(b.tech)), "建筑 %s 的科技不存在：%s" % [bid, b.tech])
		# 可烹饪建筑必须给出烹饪倍率
		if b.has("cook"):
			_check(float(b.cook) > 0.0, "建筑 %s 的烹饪倍率无效" % bid)
	# 4) 作物与动物产出（原审计误查了不存在的 ANIMALS.drops）
	for cid in Defs.CROPS:
		var c: Dictionary = Defs.CROPS[cid]
		_check(Defs.ITEMS.has(str(c.get("yield_item", ""))), "作物 %s 的产物不存在：%s" % [
			cid, c.get("yield_item", "")])
		_check(int(c.get("yield_n", 0)) > 0, "作物 %s 的产量无效" % cid)
		if c.has("tech"):
			_check(Defs.RESEARCH.has(str(c.tech)), "作物 %s 的科技不存在：%s" % [cid, c.tech])
	for aid in Defs.ANIMALS:
		var a: Dictionary = Defs.ANIMALS[aid]
		_check(int(a.get("hp", 0)) > 0, "动物 %s 的生命值无效" % aid)
		# 真实字段：meat / hides / hunt_work / tame_feeds
		_check(int(a.get("meat", -1)) >= 0, "动物 %s 缺少 meat 字段" % aid)
		_check(int(a.get("hides", -1)) >= 0, "动物 %s 缺少 hides 字段" % aid)
		_check(a.has("hunt_work"), "动物 %s 缺少 hunt_work 字段" % aid)
		if a.has("tame_feeds"):
			_check(int(a.tame_feeds) > 0, "动物 %s 的 tame_feeds 无效" % aid)
	for out_sp in Defs.ANIMAL_OUTPUT:
		var o: Dictionary = Defs.ANIMAL_OUTPUT[out_sp]
		_check(Defs.ANIMALS.has(str(out_sp)), "ANIMAL_OUTPUT 出现未知动物：%s" % out_sp)
		_check(Defs.ITEMS.has(str(o.get("item", ""))), "动物 %s 的周期产出物品不存在：%s" % [
			out_sp, o.get("item", "")])
		_check(int(o.get("n", 0)) > 0 and float(o.get("days", 0.0)) > 0.0,
			"动物 %s 的周期产出参数无效" % out_sp)
	for breed_sp in Defs.ANIMAL_BREED_DAYS:
		_check(Defs.ANIMALS.has(str(breed_sp)), "ANIMAL_BREED_DAYS 出现未知动物：%s" % breed_sp)
	# 5) 科技前置与无环
	for tid2 in Defs.RESEARCH:
		var t: Dictionary = Defs.RESEARCH[tid2]
		_check(float(t.get("cost", 0.0)) > 0.0, "科技 %s 没有成本" % tid2)
		_check(Defs.RESEARCH_BRANCHES.has(str(t.get("branch", ""))),
			"科技 %s 的分支不存在：%s" % [tid2, t.get("branch", "")])
		for req in t.get("req", []):
			_check(Defs.RESEARCH.has(str(req)), "科技 %s 的前置不存在：%s" % [tid2, req])
	# DFS 检测环
	var state := {}
	var stack: Array = []
	var cyclic := [false]
	for tid3 in Defs.RESEARCH:
		if cyclic[0]:
			break
		_dfs(str(tid3), Defs.RESEARCH, state, stack, cyclic)
	_check(not cyclic[0], "科技树存在循环前置")
	# 6) JOB_LABELS 引用的配方都存在
	for key in Defs.JOB_LABELS:
		var s: String = str(key)
		if s.begins_with("craft_"):
			_check(Defs.RECIPES.has(s.substr(6)), "任务标签引用了未知配方：%s" % s)
	# 7) 技能/工种/护甲/武器数据自洽（P0-14 与 P1-02 的数据侧保障）
	for sk in Defs.SKILLS:
		_check(Defs.SKILL_NAMES.has(str(sk)), "技能 %s 缺少中文名" % sk)
	for wk in Defs.WORKS:
		_check(Defs.WORK_NAMES.has(str(wk)), "工种 %s 缺少中文名" % wk)
	for wid in Defs.WEAPONS:
		var wd: Dictionary = Defs.WEAPONS[wid]
		_check(int(wd.get("dmg", 0)) > 0, "武器 %s 伤害无效" % wid)
		_check(wd.has("kind"), "武器 %s 缺少伤害类型 kind（护甲减伤依赖它，P1-02）" % wid)
		var wk: String = str(wd.get("kind", ""))
		_check(wk in ["slash", "pierce", "blunt", "bite", "burn", "arrow", "gunshot"],
			"武器 %s 的伤害类型 %s 非法" % [wid, wk])
		# 枪伤/箭伤必须能归一化到护甲表里真实存在的键，否则远程伤害会绕过护甲
		_check(Health.armor_kind(wk) in ["slash", "pierce", "blunt", "bite", "burn"],
			"武器 %s 的伤害类型 %s 无法映射到护甲键" % [wid, wk])
	for gid in Defs.ITEMS:
		var idef: Dictionary = Defs.ITEMS[gid]
		if str(idef.get("cat", "")) == "apparel":
			_check(idef.has("slot") and idef.has("armor") and idef.has("dur"),
				"护甲 %s 缺少 slot/armor/dur" % gid)
			for dmg_key in (idef.get("armor", {}) as Dictionary):
				_check(str(dmg_key) in ["slash", "pierce", "blunt", "bite", "burn"],
					"护甲 %s 出现未知伤害类型 %s" % [gid, dmg_key])
	# 8) 生食白名单必须都是真实食物（P0-14）
	for raw in Defs.RAW_FOODS:
		_check(Defs.ITEMS.has(str(raw)), "RAW_FOODS 出现未知物品：%s" % raw)
		_check(str(Defs.ITEMS[str(raw)].get("cat", "")) == "food",
			"RAW_FOODS 的 %s 不是 cat=food" % raw)
	_check(not Defs.RAW_FOODS.has("smoked_meat"),
		"熏肉是成品，不能算生食（会导致零消耗刷炖菜）")
	# 9) 外置数据（res://data/*.json）与 Mod 叠加样例（Sprint C）
	var data_tables := ["items", "weapons", "buildings", "recipes", "crops",
		"research", "animals", "biomes", "difficulties"]
	for tname in data_tables:
		_check(FileAccess.file_exists("res://data/%s.json" % tname), "缺少外置数据 res://data/%s.json" % tname)
	Defs.load_data()
	_check(Defs.ITEMS.size() == Defs.DEF_ITEMS.size(),
		"外置 items.json 与内置表条目数不一致（%d vs %d）" % [Defs.ITEMS.size(), Defs.DEF_ITEMS.size()])
	_check(int(Defs.ITEMS["wood"].get("stack", -1)) == int(Defs.DEF_ITEMS["wood"].stack),
		"外置 JSON 的数字类型未按模板还原为 int（stack=%s）" % str(Defs.ITEMS["wood"].get("stack")))
	_check(Defs.data_errors.is_empty(), "外置数据加载报错：%s" % str(Defs.data_errors))
	# Mod 叠加：user://mods/<id>/data/items.json 深合并覆盖 + 新增条目
	var mod_dir := "user://mods/_gate_probe/data"
	DirAccess.make_dir_recursive_absolute(mod_dir)
	var mod_f := FileAccess.open("%s/items.json" % mod_dir, FileAccess.WRITE)
	if mod_f != null:
		mod_f.store_string(JSON.stringify({
			"wood": {"name": "木材(MOD)", "stack": 99},
			"_gate_probe_item": {"name": "校验用物品", "stack": 1, "cat": "mat"},
		}))
		mod_f.close()
		Defs.load_data()
		_check(str(Defs.ITEMS.get("wood", {}).get("name", "")).contains("MOD"), "Mod 覆盖未生效")
		_check(int(Defs.ITEMS.get("wood", {}).get("stack", 0)) == 99, "Mod 数值覆盖未生效")
		_check(Defs.ITEMS.has("_gate_probe_item"), "Mod 新增条目未生效")
		_check(Defs.mods_loaded.has("_gate_probe"), "Mod 未被登记：%s" % str(Defs.mods_loaded))
		# 清理：删除 Mod 后必须完全恢复默认
		DirAccess.remove_absolute("%s/items.json" % mod_dir)
		DirAccess.remove_absolute("user://mods/_gate_probe/data")
		DirAccess.remove_absolute("user://mods/_gate_probe")
		Defs.load_data()
		_check(not Defs.ITEMS.has("_gate_probe_item"), "移除 Mod 后仍残留新增条目")
		_check(not str(Defs.ITEMS.get("wood", {}).get("name", "")).contains("MOD"), "移除 Mod 后仍残留覆盖")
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
