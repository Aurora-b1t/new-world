extends Node
## AppSettings — 自动加载单例：游戏设置（画面/镜头/音效/自动存档/界面）。
## 持久化到 user://settings.json；运行时通过 changed 信号通知各处应用。

signal changed(key: String)

const PATH := "user://settings.json"

var display_fullscreen := false
var display_vsync := true
var camera_pan_speed := 1.0        # 0.6 ~ 2.0
var camera_smooth_zoom := true
var audio_master := 0.8            # 0.0 ~ 1.0
var audio_ui := true               # 界面音效开关
var audio_music := true            # 背景音乐
var audio_music_volume := 0.55     # 0.0 ~ 1.0
var audio_ambient := true          # 环境音（雨/风/海潮/虫鸣）
var audio_ambient_volume := 0.65
var audio_sfx_volume := 0.85       # 战斗/建造音效
var audio_ui_volume := 0.75        # 界面点击/悬停音效
var autosave_enabled := true
var autosave_days := 1             # 每 N 天自动存档
var ui_no_anim := false            # 减少界面动效
var ui_show_fps := false
var recent_servers: Array = []   # 最近加入的联机地址（"ip:port"，v2.3）

# ---------------------------------------------------------------- 键位（Sprint C）
## 可自定义快捷键：action -> Key
const DEFAULT_KEYS := {
	"pause": KEY_SPACE,
	"speed1": KEY_1,
	"speed2": KEY_2,
	"speed3": KEY_3,
	"draft": KEY_R,
	"colonists": KEY_C,
	"ping": KEY_G,
	"minimap": KEY_M,
	"help": KEY_H,
	"menu": KEY_ESCAPE,
}
const KEY_ACTIONS := ["pause", "speed1", "speed2", "speed3", "draft", "colonists",
	"ping", "minimap", "help", "menu"]
const KEY_NAMES := {
	"pause": "暂停/继续", "speed1": "1 倍速", "speed2": "2 倍速", "speed3": "3 倍速",
	"draft": "征召/解除", "colonists": "人物管理", "ping": "地图标记",
	"minimap": "小地图", "help": "帮助", "menu": "菜单/ESC",
}
var keys := {}

## 仅补齐默认值（不写盘）：供查询接口使用
func _ensure_keys() -> void:
	if keys.is_empty():
		keys = DEFAULT_KEYS.duplicate()

func key_of(action: String) -> int:
	_ensure_keys()
	return int(keys.get(action, DEFAULT_KEYS.get(action, 0)))

## 该键当前被哪个动作占用（无冲突返回空串）
func key_owner(keycode: int, except_action := "") -> String:
	_ensure_keys()
	for a in keys:
		if str(a) == except_action:
			continue
		if int(keys[a]) == keycode:
			return str(a)
	return ""

## 设置键位；与其它动作冲突时返回 false 且不写入
func set_key(action: String, keycode: int) -> bool:
	if not DEFAULT_KEYS.has(action):
		return false
	_ensure_keys()
	if key_owner(keycode, action) != "":
		return false
	keys[action] = keycode
	save_settings()
	changed.emit("keys")
	return true

func reset_keys() -> void:
	keys = DEFAULT_KEYS.duplicate()
	save_settings()
	changed.emit("keys")

func key_text(action: String) -> String:
	return OS.get_keycode_string(key_of(action) as Key)

func _ready() -> void:
	_ensure_keys()
	load_settings()
	apply_display()
	apply_audio()

func _exit_tree() -> void:
	# 释放 UI 主题静态缓存（否则退出时 Theme/字体/StyleBox 会被判定为泄漏）
	var TU := load("res://scripts/ui/theme_util.gd")
	if TU != null:
		TU.clear_cache()

# ---------------------------------------------------------------- 读取/保存
func load_settings() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	display_fullscreen = bool(d.get("fullscreen", display_fullscreen))
	display_vsync = bool(d.get("vsync", display_vsync))
	camera_pan_speed = clampf(float(d.get("pan_speed", camera_pan_speed)), 0.4, 2.5)
	camera_smooth_zoom = bool(d.get("smooth_zoom", camera_smooth_zoom))
	audio_master = clampf(float(d.get("master_volume", audio_master)), 0.0, 1.0)
	audio_ui = bool(d.get("ui_sfx", audio_ui))
	audio_music = bool(d.get("music", audio_music))
	audio_music_volume = clampf(float(d.get("music_volume", audio_music_volume)), 0.0, 1.0)
	audio_ambient = bool(d.get("ambient", audio_ambient))
	audio_ambient_volume = clampf(float(d.get("ambient_volume", audio_ambient_volume)), 0.0, 1.0)
	audio_sfx_volume = clampf(float(d.get("sfx_volume", audio_sfx_volume)), 0.0, 1.0)
	audio_ui_volume = clampf(float(d.get("ui_volume", audio_ui_volume)), 0.0, 1.0)
	autosave_enabled = bool(d.get("autosave", autosave_enabled))
	autosave_days = clampi(int(d.get("autosave_days", autosave_days)), 1, 5)
	ui_no_anim = bool(d.get("ui_no_anim", ui_no_anim))
	ui_show_fps = bool(d.get("show_fps", ui_show_fps))
	# 最近加入的服务器（字符串数组，最多 6 条；旧档没有该字段则为空）
	recent_servers = []
	if typeof(d.get("recent_servers", null)) == TYPE_ARRAY:
		for it in d.recent_servers:
			var s := str(it).strip_edges()
			if s != "" and not recent_servers.has(s):
				recent_servers.append(s)
	recent_servers = recent_servers.slice(0, 6)
	# 键位（缺字段时保持默认）
	if typeof(d.get("keys", null)) == TYPE_DICTIONARY:
		for a in KEY_ACTIONS:
			if (d.keys as Dictionary).has(a):
				var kc: int = int(d.keys[a])
				if kc > 0 and key_owner(kc, a) == "":
					keys[a] = kc

func save_settings() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"fullscreen": display_fullscreen, "vsync": display_vsync,
		"pan_speed": camera_pan_speed, "smooth_zoom": camera_smooth_zoom,
		"master_volume": audio_master, "ui_sfx": audio_ui,
		"music": audio_music, "music_volume": audio_music_volume,
		"ambient": audio_ambient, "ambient_volume": audio_ambient_volume,
		"sfx_volume": audio_sfx_volume, "ui_volume": audio_ui_volume,
		"autosave": autosave_enabled, "autosave_days": autosave_days,
		"ui_no_anim": ui_no_anim, "show_fps": ui_show_fps,
		"keys": keys.duplicate(),
		"recent_servers": recent_servers.duplicate(),
	}, "  "))
	f.close()

# ---------------------------------------------------------------- 联机地址簿（v2.3）
func add_recent_server(ip: String, port: int) -> void:
	var JH := load("res://scripts/net/join_history.gd")
	var entry: String = JH.normalize(ip, port)
	recent_servers = JH.push(recent_servers, entry)
	save_settings()
	changed.emit("recent_servers")

func remove_recent_server(entry: String) -> void:
	var JH := load("res://scripts/net/join_history.gd")
	recent_servers = JH.remove(recent_servers, entry)
	save_settings()
	changed.emit("recent_servers")

func recent_server_list() -> Array:
	return recent_servers.duplicate()

# ---------------------------------------------------------------- 应用
func set_fullscreen(on: bool) -> void:
	display_fullscreen = on
	apply_display()
	save_settings()
	changed.emit("fullscreen")

func set_vsync(on: bool) -> void:
	display_vsync = on
	apply_display()
	save_settings()
	changed.emit("vsync")

func set_master_volume(v: float) -> void:
	audio_master = clampf(v, 0.0, 1.0)
	apply_audio()
	save_settings()
	changed.emit("master_volume")

func set_ui_sfx(on: bool) -> void:
	audio_ui = on
	# P1-21：原先只改字段不应用，关闭后再打开界面音效永远无声
	apply_audio()
	save_settings()
	changed.emit("ui_sfx")

func set_music(on: bool) -> void:
	audio_music = on
	apply_audio()
	save_settings()
	changed.emit("music")

func set_music_volume(v: float) -> void:
	audio_music_volume = clampf(v, 0.0, 1.0)
	apply_audio()
	save_settings()
	changed.emit("music_volume")

func set_ui_volume(v: float) -> void:
	audio_ui_volume = clampf(v, 0.0, 1.0)
	apply_audio()
	save_settings()
	changed.emit("ui_volume")

func set_ambient(on: bool) -> void:
	audio_ambient = on
	apply_audio()
	save_settings()
	changed.emit("ambient")

func set_ambient_volume(v: float) -> void:
	audio_ambient_volume = clampf(v, 0.0, 1.0)
	apply_audio()
	save_settings()
	changed.emit("ambient_volume")

func set_sfx_volume(v: float) -> void:
	audio_sfx_volume = clampf(v, 0.0, 1.0)
	apply_audio()
	save_settings()
	changed.emit("sfx_volume")

func set_pan_speed(v: float) -> void:
	camera_pan_speed = clampf(v, 0.4, 2.5)
	save_settings()
	changed.emit("pan_speed")

func set_smooth_zoom(on: bool) -> void:
	camera_smooth_zoom = on
	save_settings()
	changed.emit("smooth_zoom")

func set_autosave(on: bool) -> void:
	autosave_enabled = on
	save_settings()
	changed.emit("autosave")

func set_autosave_days(n: int) -> void:
	autosave_days = clampi(n, 1, 5)
	save_settings()
	changed.emit("autosave_days")

func set_ui_no_anim(on: bool) -> void:
	ui_no_anim = on
	save_settings()
	changed.emit("ui_no_anim")

func set_show_fps(on: bool) -> void:
	ui_show_fps = on
	save_settings()
	changed.emit("show_fps")

func apply_display() -> void:
	var win := get_window()
	if win != null:
		if display_fullscreen:
			win.mode = Window.MODE_FULLSCREEN
		else:
			win.mode = Window.MODE_WINDOWED
	DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if display_vsync else DisplayServer.VSYNC_DISABLED)

func apply_audio() -> void:
	var idx := AudioServer.get_bus_index("Master")
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, audio_master)))
		AudioServer.set_bus_mute(idx, audio_master <= 0.001)
	var sfx = get_node_or_null("/root/Sfx")
	if sfx != null:
		sfx.apply_audio()
