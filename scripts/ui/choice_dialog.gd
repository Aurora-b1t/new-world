extends "res://scripts/ui/ui_window.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 分支叙事事件弹窗（Phase 5）：遗迹探索等抉择由玩家点选。
## HUD 每帧检查 Session.world.next_choice()，有新的待决事件就弹出本窗口。

var hud
var text_l: Label
var opt_box: VBoxContainer
var _shown_id := -1

func _ready() -> void:
	super()
	set_title("旅途中的抉择")
	content.custom_minimum_size = Vector2(540, 0)
	text_l = TU.label("", 13, TU.COL_TEXT)
	text_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_l.custom_minimum_size = Vector2(520, 0)
	content.add_child(text_l)
	opt_box = TU.vbox(6)
	content.add_child(opt_box)

## 展示一条待决事件（同一条不重复弹出）
func present(choice: Dictionary) -> void:
	var cid := int(choice.get("id", 0))
	if visible and _shown_id == cid:
		return
	_shown_id = cid
	text_l.text = str(choice.get("text", ""))
	for c in opt_box.get_children():
		opt_box.remove_child(c)
		c.queue_free()
	for opt in choice.get("options", []):
		var key := str(opt.get("key", ""))
		var txt := str(opt.get("text", key))
		opt_box.add_child(TU.btn(txt, func() -> void: _pick(cid, key), Vector2(500, 32)))
	var vp := get_viewport_rect().size
	_default_pos = Vector2(clampf(vp.x * 0.5 - 290.0, 16.0, maxf(16.0, vp.x - 600.0)),
		clampf(vp.y * 0.32, 40.0, maxf(40.0, vp.y - 300.0)))
	open_win()

func _pick(cid: int, key: String) -> void:
	Session.request_command({"op": "choose", "id": int(cid), "option": key})
	_shown_id = -1
	close_win()

func dismiss() -> void:
	_shown_id = -1
	close_win()
