extends SceneTree
## Mod 校验 CLI（Phase 6）：
##   godot --headless --path . -s tools/mod_cli.gd -- validate <mod_dir> [--refs]
##   godot --headless --path . -s tools/mod_cli.gd -- list [mods_root]
##   godot --headless --path . -s tools/mod_cli.gd -- template <new_dir>
## 说明：
##   * validate 默认做结构校验；带 --refs 时还会加载内置数据表做跨表引用检查
##     （配方原料/产出、建筑科技与材料、科技前置、作物产出）；
##   * list 默认扫描 user://mods；也可传一个自定义目录；
##   * template 生成一份可直接改名使用的示例 Mod 骨架。
## 退出码：0 成功 / 1 校验失败或用法错误。

const ModTools := preload("res://scripts/data/mod_tools.gd")

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		_usage()
		quit(1)
		return
	var cmd := str(args[0])
	match cmd:
		"validate":
			_cmd_validate(args)
		"list":
			_cmd_list(args)
		"template":
			_cmd_template(args)
		"clean":
			_cmd_clean(args)
		_:
			_usage()
			quit(1)

func _usage() -> void:
	print("用法：")
	print("  mod_cli.gd -- validate <mod_dir> [--refs]")
	print("  mod_cli.gd -- list [mods_root]")
	print("  mod_cli.gd -- template <new_dir>")
	print("  mod_cli.gd -- clean <dir>")

func _game_version() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("res://project.godot") == OK:
		return str(cfg.get_value("application", "config/version", ""))
	return ""

## 基准表必须读「未被 Mod 叠加过」的 res://data/*.json：
## 直接用 /root/Defs 会把本机已安装的 Mod（含刚生成的模板）也算进基准，
## 导致新增/覆盖计数与跨表校验失真。
func _base_tables() -> Dictionary:
	var out: Dictionary = {}
	var defs = root.get_node_or_null("/root/Defs")
	var fallback: Dictionary = {}
	if defs != null:
		fallback = {
			"items": defs.ITEMS, "weapons": defs.WEAPONS, "buildings": defs.BUILDINGS,
			"recipes": defs.RECIPES, "crops": defs.CROPS, "research": defs.RESEARCH,
			"animals": defs.ANIMALS, "biomes": defs.BIOMES,
			"difficulties": defs.DIFFICULTIES,
		}
	for t in ModTools.TABLES:
		var path := "res://data/%s.json" % t
		var tbl: Dictionary = {}
		if FileAccess.file_exists(path):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
			if typeof(parsed) == TYPE_DICTIONARY:
				tbl = parsed
		if tbl.is_empty() and fallback.has(t):
			tbl = fallback[t]
		out[t] = tbl
	return out

func _cmd_validate(args: Array) -> void:
	if args.size() < 2:
		_usage()
		quit(1)
		return
	var path := str(args[1])
	var with_refs := args.has("--refs")
	var base: Dictionary = _base_tables() if with_refs else {}
	var rep := ModTools.validate_dir(path, base, _game_version())
	print("MOD_VALIDATE ", path, "  tables=", rep.tables, "  added=", rep.added,
		"  modified=", rep.modified)
	for w in rep.warnings:
		print("MOD_WARN ", w)
	if bool(rep.ok):
		print("MOD_OK ", path)
		quit(0)
	else:
		for e in rep.errors:
			print("MOD_ERROR ", e)
		print("MOD_FAIL %d 个错误" % (rep.errors as Array).size())
		quit(1)

func _cmd_list(args: Array) -> void:
	var root_dir := str(args[1]) if args.size() > 1 else "user://mods"
	var mods := ModTools.list_mods(root_dir, _base_tables(), _game_version())
	if mods.is_empty():
		print("MOD_LIST 空（%s 下没有已安装 Mod）" % root_dir)
		quit(0)
		return
	var bad := 0
	for m in mods:
		print("[%s] %s  v%s  tables=%s" % ["OK" if bool(m.ok) else "FAIL",
			str(m.name), str(m.version), m.tables])
		for w in m.warnings:
			print("  MOD_WARN ", w)
		for e in m.errors:
			print("  MOD_ERROR ", e)
		if not bool(m.ok):
			bad += 1
	print("MOD_LIST %d/%d 通过" % [mods.size() - bad, mods.size()])
	quit(0 if bad == 0 else 1)

func _cmd_clean(args: Array) -> void:
	if args.size() < 2:
		_usage()
		quit(1)
		return
	ModTools.remove_dir(str(args[1]))
	print("MOD_CLEAN_OK ", str(args[1]))
	quit(0)

func _cmd_template(args: Array) -> void:
	if args.size() < 2:
		_usage()
		quit(1)
		return
	var target := str(args[1])
	var errs := ModTools.write_template(target)
	if errs.is_empty():
		print("MOD_TEMPLATE_OK ", target)
		quit(0)
	else:
		for e in errs:
			print("MOD_ERROR ", e)
		print("MOD_TEMPLATE_FAIL")
		quit(1)
