extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## Mod 数据校验工具（Phase 6）：供 tools/mod_cli.gd 与门禁测试复用。
##   * validate_dir(path, base)：校验 <path>/mod.json 与 <path>/data/*.json，
##     并在给出 base（表名 -> 内置数据表）时做跨表引用检查；
##   * list_mods(root)：列出 root（通常是 user://mods）下所有 Mod 的概览；
##   * write_template(dir)：生成一份可直接改名使用的示例 Mod 骨架。
## 校验只读不写，也不会调用 Defs.load_data()，因此可以安全地在测试里跑。

const TABLES := ["items", "weapons", "buildings", "recipes", "crops", "research",
	"animals", "biomes", "difficulties"]

## 必须带非空 name 的表
const NAME_REQUIRED := ["items", "weapons", "buildings", "crops", "research",
	"animals", "biomes", "difficulties"]

## 读一个 JSON 文件；失败时返回 [null, 错误文本]
static func _read_json(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return [null, "文件不存在：%s" % path]
	var txt := FileAccess.get_file_as_string(path)
	# 用 JSON 实例解析：JSON.parse_string 失败时会向 stderr 打印 ERROR，
	# 而「故意写坏 JSON」是 Mod 校验的正当用例，不能污染门禁的 stderr 泄漏检查。
	var j := JSON.new()
	if j.parse(txt) != OK:
		return [null, "JSON 解析失败：%s（第 %d 行：%s）" % [
			path, j.get_error_line(), j.get_error_message()]]
	return [j.data, ""]

static func _deep_merge(base: Dictionary, over: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	for k in over:
		var key := str(k)
		if out.has(key) and typeof(out[key]) == TYPE_DICTIONARY and typeof(over[k]) == TYPE_DICTIONARY:
			out[key] = _deep_merge(out[key], over[k])
		else:
			out[key] = over[k]
	return out

## 校验一个 Mod 目录。
## base：表名 -> 内置数据表（可选；给出时做跨表引用检查与「新增/覆盖」计数）。
## 返回 {ok, errors, warnings, tables, added, modified, meta}
static func validate_dir(path: String, base: Dictionary = {}, game_version: String = "") -> Dictionary:
	var res := {"ok": false, "errors": [], "warnings": [], "tables": {}, "added": 0,
		"modified": 0, "meta": {}}
	if not DirAccess.dir_exists_absolute(path):
		res.errors.append("Mod 目录不存在：%s" % path)
		return res
	var dir_name := path.trim_suffix("/").get_file()
	# ---- mod.json（可选） ----
	var meta_path := "%s/mod.json" % path
	if FileAccess.file_exists(meta_path):
		var pair := _read_json(meta_path)
		if pair[1] != "":
			res.errors.append(str(pair[1]))
		elif typeof(pair[0]) != TYPE_DICTIONARY:
			res.errors.append("mod.json 必须是 JSON 对象")
		else:
			var meta: Dictionary = pair[0]
			res.meta = meta
			var mid := str(meta.get("id", ""))
			if mid == "":
				res.errors.append("mod.json 缺少 id 字段")
			elif mid != dir_name:
				res.warnings.append("mod.json 的 id「%s」与目录名「%s」不一致" % [mid, dir_name])
			if str(meta.get("name", "")) == "":
				res.warnings.append("mod.json 建议填写 name（显示名）")
			var gv := str(meta.get("game_version", ""))
			if gv != "" and game_version != "":
				var want := gv.split(".")[0]
				var have := game_version.split(".")[0]
				if want != have:
					res.warnings.append("Mod 目标版本 %s 与当前版本 %s 的主版本不一致" % [gv, game_version])
	# ---- data/*.json ----
	var data_dir := "%s/data" % path
	var loaded: Dictionary = {}
	if DirAccess.dir_exists_absolute(data_dir):
		var dir := DirAccess.open(data_dir)
		if dir != null:
			dir.list_dir_begin()
			var entry := dir.get_next()
			while entry != "":
				if not dir.current_is_dir() and entry.ends_with(".json"):
					var tname := entry.get_basename()
					# 无论表名是否受支持都先解析：损坏的 JSON 必须报错（不能只给警告）
					var pair2 := _read_json("%s/%s" % [data_dir, entry])
					if pair2[1] != "":
						res.errors.append(str(pair2[1]))
					elif typeof(pair2[0]) != TYPE_DICTIONARY:
						res.errors.append("data/%s 顶层必须是 JSON 对象" % entry)
					elif not TABLES.has(tname):
						res.warnings.append("未知数据表 data/%s（可用：%s）" % [entry, ", ".join(TABLES)])
					else:
						loaded[tname] = pair2[0]
				entry = dir.get_next()
			dir.list_dir_end()
	if loaded.is_empty() and res.errors.is_empty():
		res.warnings.append("Mod 没有任何数据表（data/*.json），安装后不会生效")
	# ---- 单表结构校验 ----
	for tname in loaded:
		var table: Dictionary = loaded[tname]
		res.tables[tname] = table.size()
		var bad := 0
		for key in table:
			var entry2 = table[key]
			if typeof(entry2) != TYPE_DICTIONARY:
				res.errors.append("%s.%s 必须是对象" % [tname, key])
				bad += 1
				continue
			if NAME_REQUIRED.has(tname) and str(entry2.get("name", "")) == "":
				# 覆盖内置条目时可以省略 name（沿用原版文案），只有新增条目必须自带
				var is_override: bool = not base.is_empty() \
						and (base.get(tname, {}) as Dictionary).has(key)
				if is_override:
					pass
				elif base.is_empty():
					res.warnings.append("%s.%s 缺少 name（若为覆盖条目可忽略）" % [tname, key])
				else:
					res.errors.append("%s.%s 缺少 name" % [tname, key])
					bad += 1
			# 分表必填字段
			match tname:
				"recipes":
					for req in ["bld", "in", "out", "work"]:
						if not entry2.has(req):
							res.errors.append("recipes.%s 缺少 %s" % [key, req])
							bad += 1
				"research":
					for req2 in ["branch", "cost"]:
						if not entry2.has(req2):
							res.errors.append("research.%s 缺少 %s" % [key, req2])
							bad += 1
				"crops":
					for req3 in ["days", "yield_item"]:
						if not entry2.has(req3):
							res.errors.append("crops.%s 缺少 %s" % [key, req3])
							bad += 1
				"animals":
					for req4 in ["hp", "speed"]:
						if not entry2.has(req4):
							res.errors.append("animals.%s 缺少 %s" % [key, req4])
							bad += 1
	# ---- 跨表引用（需要 base） ----
	if not base.is_empty():
		var merged: Dictionary = {}
		for t in TABLES:
			merged[t] = (base.get(t, {}) as Dictionary).duplicate(true)
		for t2 in loaded:
			merged[t2] = _deep_merge(merged.get(t2, {}), loaded[t2])
		_cross_refs(res, loaded, merged)
		for t3 in loaded:
			var b: Dictionary = base.get(t3, {})
			for key2 in loaded[t3]:
				if b.has(key2):
					res.modified += 1
				else:
					res.added += 1
	res.ok = res.errors.is_empty()
	return res


static func _cross_refs(res: Dictionary, loaded: Dictionary, merged: Dictionary) -> void:
	var items: Dictionary = merged.get("items", {})
	var blds: Dictionary = merged.get("buildings", {})
	var research: Dictionary = merged.get("research", {})
	# 配方：工作台 / 输入 / 产出 必须存在
	if loaded.has("recipes"):
		for rid in loaded.recipes:
			var r: Dictionary = loaded.recipes[rid]
			if str(r.get("bld", "")) != "" and not blds.has(str(r.bld)):
				res.errors.append("recipes.%s 引用了不存在的建筑 %s" % [rid, r.bld])
			for in_key in (r.get("in", {}) as Dictionary):
				if not items.has(str(in_key)):
					res.errors.append("recipes.%s 的原料 %s 不在 items 表" % [rid, in_key])
			for out_key in (r.get("out", {}) as Dictionary):
				if not items.has(str(out_key)):
					res.errors.append("recipes.%s 的产出 %s 不在 items 表" % [rid, out_key])
	# 作物产出
	if loaded.has("crops"):
		for cid in loaded.crops:
			var c: Dictionary = loaded.crops[cid]
			if str(c.get("yield_item", "")) != "" and not items.has(str(c.yield_item)):
				res.errors.append("crops.%s 的 yield_item %s 不在 items 表" % [cid, c.yield_item])
	# 建筑：科技与材料
	if loaded.has("buildings"):
		for bid in loaded.buildings:
			var b: Dictionary = loaded.buildings[bid]
			var tech := str(b.get("tech", ""))
			if tech != "" and not research.has(tech):
				res.errors.append("buildings.%s 的科技 %s 不在 research 表" % [bid, tech])
			for cost_key in (b.get("cost", {}) as Dictionary):
				if not items.has(str(cost_key)):
					res.errors.append("buildings.%s 的材料 %s 不在 items 表" % [bid, cost_key])
	# 科技前置
	if loaded.has("research"):
		for rid2 in loaded.research:
			var r2: Dictionary = loaded.research[rid2]
			for req in (r2.get("req", []) as Array):
				if not research.has(str(req)):
					res.errors.append("research.%s 的前置 %s 不在 research 表" % [rid2, req])

## 列出 root 下所有 Mod 概览（按 id 排序；与运行期加载顺序一致）
static func list_mods(root: String, base: Dictionary = {}, game_version: String = "") -> Array:
	var out: Array = []
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	var ids: Array = []
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if dir.current_is_dir() and not entry.begins_with("."):
			ids.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	ids.sort()
	for mid in ids:
		var rep := validate_dir("%s/%s" % [root, mid], base, game_version)
		var meta: Dictionary = rep.meta
		out.append({
			"id": str(mid),
			"name": str(meta.get("name", mid)),
			"version": str(meta.get("version", "")),
			"tables": rep.tables,
			"ok": bool(rep.ok),
			"errors": rep.errors,
			"warnings": rep.warnings,
		})
	return out

## 生成示例 Mod 骨架（目录必须不存在或为空）
static func write_template(dir_path: String) -> Array:
	var errors: Array = []
	if DirAccess.dir_exists_absolute(dir_path):
		var existing := DirAccess.open(dir_path)
		if existing != null:
			existing.list_dir_begin()
			var e := existing.get_next()
			while e != "":
				if not e.begins_with("."):
					errors.append("目标目录非空：%s" % dir_path)
					break
				e = existing.get_next()
			existing.list_dir_end()
	if not errors.is_empty():
		return errors
	DirAccess.make_dir_recursive_absolute(dir_path)
	DirAccess.make_dir_recursive_absolute("%s/data" % dir_path)
	var mid := dir_path.trim_suffix("/").get_file()
	var meta := {
		"id": mid, "name": "示例 Mod（%s）" % mid, "version": "1.0.0",
		"game_version": "2.10.0",
		"description": "示例 Mod：新增一件物品并覆盖一件原版物品的说明，可改名后直接使用。",
	}
	_write_text("%s/mod.json" % dir_path, JSON.stringify(meta, "  ", false) + "\n")
	var items := {
		"obsidian_knife": {
			"name": "黑曜石刀", "cat": "weapon", "desc": "用火山黑曜石打制的利刃，轻便而锋利。",
			"weapon": true, "dmg": 9, "range": 1.4, "pref": 2, "dur": 40,
		},
		"wood": {"desc": "木材（示例：覆盖原版说明文案）。"},
	}
	_write_text("%s/data/items.json" % dir_path, JSON.stringify(items, "  ", false) + "\n")
	_write_text("%s/README.md" % dir_path,
		"# 示例 Mod\n\n把本目录整体复制到 `user://mods/<mod_id>/`（Windows 默认在\n"
		+ "`%APPDATA%\\Godot\\app_userdata\\新世界：失落的远征\\mods\\`），重启游戏即可生效。\n\n"
		+ "- `mod.json`：元数据（id 必须与目录名一致，version/game_version 用于展示与兼容提示）。\n"
		+ "- `data/*.json`：按表覆盖/新增数据，深合并进 `res://data/*.json`。\n\n"
		+ "可用表：items / weapons / buildings / recipes / crops / research / animals / biomes / difficulties。\n\n"
		+ "校验：`godot --headless --path . -s tools/mod_cli.gd -- validate user://mods/<mod_id>`\n")
	return errors

static func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.close()

## 递归删除目录（测试清理用）
static func remove_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := "%s/%s" % [path, entry]
			if dir.current_is_dir():
				remove_dir(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)
