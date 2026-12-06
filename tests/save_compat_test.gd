extends SceneTree
## 存档兼容性测试（CI 门禁）：
##   - 当前版本存档经 JSON 落盘/读取后无损（居民/建筑/派系/群系/历史）
##   - v1 旧档（缺少健康/护甲/派系/远征/群系/历史等字段）能安全升级启动
## 运行：godot --headless --path . -s tests/save_compat_test.gd

const W := preload("res://scripts/sim/world.gd")
const Gen := preload("res://scripts/sim/pawn_gen.gd")

var fails: Array = []
var checks := 0

func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails.append(msg)

func _initialize() -> void:
	await process_frame
	var w = W.new()
	w.size = Vector2i(48, 48)
	w.hazards = false
	w.biome = "coast"
	w.difficulty = 2
	w.generate(9101)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9102
	for i in 3:
		var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(i * 2 - 2, 2), 3)
		w.spawn_colonist(Gen.gen_data(rng, i == 0), c)
	w.record_history()
	var full: Dictionary = w.to_dict()
	_check(int(full.get("v", 0)) == 2, "存档版本应为 2")
	# 1) 当前版本 JSON 落盘/读取无损
	var path := "user://compat_test_full.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	_check(f != null, "无法写入存档测试文件")
	if f != null:
		f.store_string(JSON.stringify({"meta": {"ver": 2}, "world": full}))
		f.close()
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(typeof(parsed) == TYPE_DICTIONARY and parsed.has("world"), "存档 JSON 结构损坏")
	if typeof(parsed) == TYPE_DICTIONARY and parsed.has("world"):
		var w2 = W.from_dict(parsed.world)
		_check(w2.colonists.size() == w.colonists.size(), "JSON 往返居民数量不一致")
		_check(str(w2.biome) == "coast" and int(w2.difficulty) == 2, "JSON 往返群系/难度丢失")
		_check(w2.faction_rel.size() == 4, "JSON 往返派系关系丢失")
		_check(w2.history.size() == w.history.size(), "JSON 往返历史快照丢失")
	# 2) 模拟 v1 旧档：剔除所有新字段
	var old: Dictionary = full.duplicate(true)
	for k in ["fac", "cvs", "bio", "dif", "end", "hist", "aa", "shel", "scfg"]:
		old.erase(k)
	old["v"] = 1
	for ent in old.get("ents", []):
		var t := str(ent.get("t", ""))
		if t == "pawn":
			for k2 in ["hp2", "body", "head", "gdur", "pros", "role", "fid", "offers", "sch"]:
				ent.erase(k2)
		elif t == "bld":
			ent.erase("bills")
		elif t == "item":
			for k3 in ["rg", "rot", "who", "fr"]:
				ent.erase(k3)
		elif t == "animal":
			for k4 in ["tp", "tm", "ag"]:
				ent.erase(k4)
	var old_path := "user://compat_test_v1.json"
	var f2 := FileAccess.open(old_path, FileAccess.WRITE)
	_check(f2 != null, "无法写入 v1 测试存档")
	if f2 != null:
		f2.store_string(JSON.stringify({"meta": {"ver": 1}, "world": old}))
		f2.close()
	var parsed_old = JSON.parse_string(FileAccess.get_file_as_string(old_path))
	_check(typeof(parsed_old) == TYPE_DICTIONARY and parsed_old.has("world"), "v1 存档 JSON 损坏")
	if typeof(parsed_old) == TYPE_DICTIONARY and parsed_old.has("world"):
		var w3 = W.from_dict(parsed_old.world)
		_check(w3 != null and w3.colonists.size() == w.colonists.size(), "v1 旧档居民读取失败")
		if w3 != null:
			_check(str(w3.biome) == "rainforest", "v1 旧档群系应回退雨林")
			_check(int(w3.difficulty) == 1, "v1 旧档难度应回退标准")
			_check(str(w3.ending_id) == "", "v1 旧档结局应为空")
			_check(w3.faction_rel.size() == 4, "v1 旧档应补齐四大派系")
			_check(w3.history.is_empty(), "v1 旧档历史应为空")
			_check(w3.stock_cfg is Dictionary, "v1 旧档储物配置应为字典")
			var p3 = w3.entities.get(int(w3.colonists[0]))
			_check(p3 != null and p3.health_parts.size() == 6, "v1 旧档部位应初始化")
			_check(p3 != null and p3.schedule.size() == 24, "v1 旧档作息应回退标准 24 格")
			_check(p3 != null and p3.injuries.is_empty(), "v1 旧档伤口应为空")
			_check(p3 != null and p3.prosthetics.is_empty(), "v1 旧档义肢应为空")
			for b in w3.bld_list:
				_check(b.bills is Array, "v1 旧档建筑工单应为数组")
				break
	# 输出
	if fails.is_empty():
		print("SAVE_COMPAT_OK 通过 %d 项检查" % checks)
		quit(0)
	else:
		for msg in fails:
			print("SAVE_COMPAT_FAIL ", msg)
		print("SAVE_COMPAT_FAIL 共 %d/%d 项失败" % [fails.size(), checks])
		quit(1)
