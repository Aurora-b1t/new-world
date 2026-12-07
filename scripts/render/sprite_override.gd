extends RefCounted

## 外部像素覆盖目录（Phase 6）。
##
## 只要放一个与 `assets/sprites/atlas.json` 键同名的 PNG，就能替换对应像素图，
## 无需重新运行程序化生成器或重打包图集：
##   user://assets/override/<key>.png   —— 玩家 / Mod 覆盖（优先级最高）
##   res://assets/override/<key>.png    —— 随包发布的手绘美术
## 覆盖图会按目标图块矩形拉伸绘制，因此可以画任意分辨率（推荐 32×32 或整数倍）。
##
## 示例键：pawn_colonist_0 / pawn_raider_1 / b_wall_wood / it_wood / deer / crop_corn_2
## 覆盖不生效的键（例如已改名的旧键）可以通过 errors 与 check_assets 门禁发现。

const USER_DIR := "user://assets/override"
const RES_DIR := "res://assets/override"

static var _user: Dictionary = {}
static var _res: Dictionary = {}
static var _scanned := false
static var errors: Array = []
## 整张图集替换（user://assets/override/atlas.png 或 res://assets/override/atlas.png）：
## 用于一次性替换全部图块（含地形/地板 TileMap 图块），要求与原图集尺寸、排版一致。
static var _full_atlas: Texture2D = null
static var _full_atlas_src := ""
const ATLAS_KEY := "atlas"

## 重新扫描两个覆盖目录（启动时调用一次；Mod 热加载/测试里可再调）
static func reload() -> void:
	_scanned = true
	errors.clear()
	_user = {}
	_res = {}
	_full_atlas = null
	_full_atlas_src = ""
	_scan_dir(USER_DIR, _user, false)
	_scan_dir(RES_DIR, _res, true)
	_load_full_atlas()

static func ensure() -> void:
	if not _scanned:
		reload()

static func _scan_dir(dir_path: String, out: Dictionary, is_res: bool) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.to_lower().ends_with(".png"):
			var key := entry.get_basename()
			# 整张图集（atlas.png）由 _load_full_atlas 单独处理，不作为单键覆盖
			if key != ATLAS_KEY:
				var tex := _load_tex("%s/%s" % [dir_path, entry], is_res)
				if tex == null:
					errors.append("覆盖图加载失败：%s/%s" % [dir_path, entry])
				else:
					out[key] = tex
		entry = dir.get_next()
	dir.list_dir_end()

## 整张图集：用户目录优先，其次资源目录；尺寸必须与内置图集一致才采用
static func _load_full_atlas() -> void:
	var base: Texture2D = load("res://assets/sprites/atlas.png")
	var base_sz: Vector2 = base.get_size() if base != null else Vector2.ZERO
	for pair in [[USER_DIR, false], [RES_DIR, true]]:
		var path := "%s/%s.png" % [pair[0], ATLAS_KEY]
		if not FileAccess.file_exists(path):
			continue
		var tex := _load_tex(path, bool(pair[1]))
		if tex == null:
			errors.append("整张图集加载失败：%s" % path)
			return
		if tex.get_size() != base_sz:
			errors.append("整张图集尺寸不符：%s 为 %s，内置为 %s" % [path, str(tex.get_size()), str(base_sz)])
			return
		_full_atlas = tex
		_full_atlas_src = path
		return

## 整张替换图集（没有则 null）
static func full_atlas() -> Texture2D:
	ensure()
	return _full_atlas

static func full_atlas_source() -> String:
	ensure()
	return _full_atlas_src

static func has_full_atlas() -> bool:
	ensure()
	return _full_atlas != null

static func _load_tex(path: String, is_res: bool) -> Texture2D:
	# res:// 下的 PNG 通常已被导入，直接 load 最省事；导入缓存缺失时回退到原图读取
	if is_res and ResourceLoader.exists(path):
		var t = load(path)
		if t is Texture2D:
			return t
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null:
		return null
	return ImageTexture.create_from_image(img)

static func has(key: String) -> bool:
	ensure()
	return _user.has(key) or _res.has(key)

## 取覆盖纹理（没有覆盖返回 null）
static func get_tex(key: String) -> Texture2D:
	ensure()
	if _user.has(key):
		return _user[key]
	if _res.has(key):
		return _res[key]
	return null

## 当前所有覆盖键（去重排序）
static func keys() -> Array:
	ensure()
	var out: Array = _res.keys()
	for k in _user:
		if not out.has(k):
			out.append(k)
	out.sort()
	return out

## 覆盖总数（用户目录优先，同名只算一次）
static func count() -> int:
	return keys().size()

## 是否来自用户目录（测试/调试用）
static func is_user_override(key: String) -> bool:
	ensure()
	return _user.has(key)

## 测试用：清空缓存与错误（不删文件）
static func clear_cache() -> void:
	_scanned = false
	_user = {}
	_res = {}
	_full_atlas = null
	_full_atlas_src = ""
	errors.clear()
