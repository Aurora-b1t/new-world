extends SceneTree
## 维护工具：把 Defs 内置数据表导出为 res://data/*.json（Sprint C 数据外置）。
## 用法：godot --headless --path . -s tools/export_defs.gd
## 说明：只在修改内置数据表后手动运行一次；运行期由 Defs.load_data() 读取这些 JSON。

const TABLES := ["items", "weapons", "buildings", "recipes", "crops", "research",
	"animals", "biomes", "difficulties"]

func _initialize() -> void:
	await process_frame
	var defs = root.get_node_or_null("/root/Defs")
	if defs == null:
		print("EXPORT_FAIL 找不到 Defs 单例")
		quit(1)
		return
	var dir := DirAccess.open("res://")
	if dir != null and not dir.dir_exists("data"):
		dir.make_dir("data")
	var ok := 0
	for name in TABLES:
		var table: Dictionary = {}
		match name:
			"items":
				table = defs.DEF_ITEMS
			"weapons":
				table = defs.DEF_WEAPONS
			"buildings":
				table = defs.DEF_BUILDINGS
			"recipes":
				table = defs.DEF_RECIPES
			"crops":
				table = defs.DEF_CROPS
			"research":
				table = defs.DEF_RESEARCH
			"animals":
				table = defs.DEF_ANIMALS
			"biomes":
				table = defs.DEF_BIOMES
			"difficulties":
				table = defs.DEF_DIFFICULTIES
		var path := "res://data/%s.json" % name
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			print("EXPORT_FAIL 无法写入 ", path)
			continue
		f.store_string(JSON.stringify(table, "  ", false))
		f.close()
		ok += 1
		print("EXPORTED ", path, "（%d 键）" % table.size())
	print("EXPORT_DONE %d/%d" % [ok, TABLES.size()])
	quit(0 if ok == TABLES.size() else 1)
