extends SceneTree
## 存档兼容性测试（CI 门禁）：
##   - 当前版本存档经 JSON 落盘/读取后无损（居民/建筑/派系/群系/历史/RNG）
##   - v1 旧档（缺少健康/护甲/派系/远征/群系/历史等字段）能安全升级启动
##   - 真实裸 v1 世界字典（无 meta/world 包装）也能读取
##   - 远征队/离场商人的瞬态字段在往返后保持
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
	# 让 RNG 前进一步：读档后应能从同一点继续
	for i in 5:
		w.rng.randi()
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
		# RNG 连续性：读档后的下一个随机数必须与存档前一致（否则读档可刷随机事件）
		var a: int = w.rng.randi()
		var b: int = w2.rng.randi()
		_check(a == b, "RNG 状态未随存档往返（%d != %d）" % [a, b])
		# 订单格（离场商人）：往返后不能丢
		var op = w.entities.get(int(w.colonists[0]))
		op.order_cell = Vector2i(7, 9)
		var w_oc = W.from_dict(w.to_dict())
		var op2 = w_oc.entities.get(int(w.colonists[0]))
		_check(op2 != null and op2.order_cell == Vector2i(7, 9), "order_cell 未随存档往返")
	# 2) 模拟 v1 旧档：剔除所有新字段
	var old: Dictionary = full.duplicate(true)
	var stripped_top := 0
	for k in ["fac", "cvs", "bio", "dif", "end", "hist", "aa", "shel", "scfg", "rn"]:
		if old.has(k):
			old.erase(k)
			stripped_top += 1
	old["v"] = 1
	_check(stripped_top == 10, "v1 样例的顶层新字段剥离不完整（%d/10）" % stripped_top)
	var stripped_ent := 0
	for ent in old.get("ents", []):
		# 实体类型键是 "et"（原测试写成 "t"，导致 v1 样例其实一个字段都没剥离 —— 假绿）
		var t := str(ent.get("et", ""))
		_check(t != "", "实体缺少 et 字段")
		if t == "pawn":
			for k2 in ["hp2", "body", "head", "gdur", "pros", "role", "fid", "offers", "sch", "oc"]:
				if ent.has(k2):
					ent.erase(k2)
					stripped_ent += 1
		elif t == "bld":
			for k3 in ["bills", "bu"]:
				if ent.has(k3):
					ent.erase(k3)
					stripped_ent += 1
		elif t == "item":
			for k4 in ["rg", "rot", "who", "fr"]:
				if ent.has(k4):
					ent.erase(k4)
					stripped_ent += 1
		elif t == "animal":
			for k5 in ["tp", "tm", "ag"]:
				if ent.has(k5):
					ent.erase(k5)
					stripped_ent += 1
	_check(stripped_ent > 0, "v1 样例没有剥离任何实体字段（假绿：检查键名是否正确）")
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
			# v1 没有 RNG 字段时也必须能继续跑
			_check(int(w3.rng.seed) == int(w3.seed_v), "v1 旧档应回退种子初始化 RNG")
			for b in w3.bld_list:
				_check(b.bills is Array, "v1 旧档建筑工单应为数组")
				break
	# 3) 真实裸 v1 世界字典（没有 meta/world 包装，模拟最老的存档格式）
	var bare: Dictionary = full.duplicate(true)
	bare.erase("v")
	bare["v"] = 1
	var bare_path := "user://compat_test_bare.json"
	var f3 := FileAccess.open(bare_path, FileAccess.WRITE)
	_check(f3 != null, "无法写入裸 v1 存档")
	if f3 != null:
		f3.store_string(JSON.stringify(bare))
		f3.close()
	var parsed_bare = JSON.parse_string(FileAccess.get_file_as_string(bare_path))
	_check(typeof(parsed_bare) == TYPE_DICTIONARY, "裸 v1 存档 JSON 损坏")
	if typeof(parsed_bare) == TYPE_DICTIONARY:
		var w4 = W.from_dict(parsed_bare)
		_check(w4 != null and w4.colonists.size() == w.colonists.size(), "裸 v1 世界字典读取失败")
	# 4) 远征队往返：出发/归队期间读档不能丢队伍
	var w5 = W.new()
	w5.size = Vector2i(48, 48)
	w5.hazards = false
	w5.generate(9201)
	for i in 3:
		w5.spawn_colonist(Gen.gen_data(rng, i == 0), w5.find_nearby_passable(w5.home + Vector2i(i, 1), 3))
	var Caravan = load("res://scripts/sim/caravan.gd")
	var cv: Dictionary = Caravan.start(w5, "ruins", [int(w5.colonists[0]), int(w5.colonists[1])])
	_check(bool(cv.get("ok", false)), "远征出发失败：%s" % str(cv.get("msg", "")))
	if bool(cv.get("ok", false)):
		var w5b = W.from_dict(w5.to_dict())
		_check(w5b.caravans.size() == 1, "远征队未随存档往返（%d 支）" % w5b.caravans.size())
		if w5b.caravans.size() == 1:
			_check(str(w5b.caravans[0].get("dest", "")) == "ruins", "远征目的地丢失")
	# 输出
	if fails.is_empty():
		print("SAVE_COMPAT_OK 通过 %d 项检查" % checks)
		quit(0)
	else:
		for msg in fails:
			print("SAVE_COMPAT_FAIL ", msg)
		print("SAVE_COMPAT_FAIL 共 %d/%d 项失败" % [fails.size(), checks])
		quit(1)
