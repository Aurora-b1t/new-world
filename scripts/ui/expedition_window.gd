extends "res://scripts/ui/ui_window.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 远征窗口（Phase 3）：世界地图目的地、成员选择、派遣与进行中远征摘要。

const Caravan := preload("res://scripts/sim/caravan.gd")

var hud
var dest_opt: OptionButton
var desc_l: Label
var member_box: VBoxContainer
var active_l: Label
var send_btn: Button
var member_checks := {}

func _ready() -> void:
	super()
	set_title("远征队 · 世界地图")
	content.custom_minimum_size = Vector2(560, 0)
	var top := TU.hbox(8)
	content.add_child(top)
	top.add_child(TU.label("目的地", 13, TU.COL_TEXT_DIM))
	dest_opt = OptionButton.new()
	dest_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in Caravan.DEST_ORDER:
		var d: Dictionary = Caravan.DESTS[id]
		dest_opt.add_item("%s（%d 天）" % [str(d.name), int(d.days)])
	dest_opt.item_selected.connect(func(_i: int) -> void: _update_desc())
	top.add_child(dest_opt)
	desc_l = TU.label("", 12, TU.COL_TEXT_DIM)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_l.custom_minimum_size = Vector2(520, 0)
	content.add_child(desc_l)
	content.add_child(TU.label("选择 2-4 名殖民者（至少留 1 人看守殖民地）：", 12, TU.COL_TEXT_DIM))
	member_box = TU.vbox(3)
	content.add_child(member_box)
	var btn_row := TU.hbox(8)
	content.add_child(btn_row)
	send_btn = TU.primary_btn("派遣远征队", func() -> void: _send(), Vector2(130, 32))
	btn_row.add_child(send_btn)
	btn_row.add_child(TU.btn("刷新", func() -> void: refresh(), Vector2(70, 32)))
	content.add_child(TU.label("进行中的远征：", 12, TU.COL_TEXT_DIM))
	active_l = TU.label("", 12, TU.COL_TEXT)
	active_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	active_l.custom_minimum_size = Vector2(520, 0)
	content.add_child(active_l)

## 从世界大地图点开某个目的地：选中对应下拉项并打开窗口
func open_with_dest(dest_id: String) -> void:
	var idx: int = Caravan.DEST_ORDER.find(dest_id)
	if idx >= 0 and dest_opt != null:
		dest_opt.selected = idx
	if not visible:
		toggle()
	refresh()

func toggle() -> void:
	if visible:
		close_win()
		return
	var vp := get_viewport_rect().size
	_default_pos = Vector2(clampf(vp.x * 0.5 + 120.0, 20.0, maxf(20.0, vp.x - 620.0)), 90.0)
	open_win()
	refresh()

func refresh() -> void:
	var w = Session.world
	if w == null:
		close_win()
		return
	_rebuild_members(w)
	_update_desc()
	var lines: Array = []
	for s in Caravan.summary(w):
		lines.append("%s：%s，%d 人，约 %d 天后%s" % [str(s.dest), str(s.phase),
			int(s.members), int(s.days_left), "抵达" if str(s.phase) == "前往中" else "归来"])
	active_l.text = "\n".join(lines) if not lines.is_empty() else "暂无（殖民者都在营地里）"

func _rebuild_members(w) -> void:
	for c in member_box.get_children():
		member_box.remove_child(c)
		c.queue_free()
	member_checks.clear()
	for pid in w.colonists:
		var p = w.entities.get(pid)
		if p == null or p.dead or p.downed:
			continue
		var cb := CheckButton.new()
		cb.text = "%s（生命 %d / 士气 %d）" % [str(p.pname), int(ceil(p.hp)), int(p.mood)]
		cb.button_pressed = false
		member_box.add_child(cb)
		member_checks[int(pid)] = cb

func _selected_dest() -> String:
	var i: int = dest_opt.selected
	if i < 0 or i >= Caravan.DEST_ORDER.size():
		return "market"
	return str(Caravan.DEST_ORDER[i])

func _update_desc() -> void:
	var w = Session.world
	if w == null:
		return
	var d: Dictionary = Caravan.DESTS.get(_selected_dest(), {})
	var faction: String = str(d.get("faction", ""))
	var extra := ""
	if faction != "":
		extra = "　派系：%s（关系 %.0f）" % [_Factions_name(faction), _Factions_rel(w, faction)]
	var loot_parts: Array = []
	for item in d.get("loot", {}):
		loot_parts.append(str(Defs.ITEMS.get(item, {}).get("name", item)))
	desc_l.text = "%s\n往返约 %d 天，风险 %d%%。可能带回：%s%s" % [
		str(d.get("desc", "")), int(d.get("days", 2)),
		int(float(d.get("risk", 0.0)) * 100.0), "、".join(loot_parts), extra]

func _Factions_name(id: String) -> String:
	var F = load("res://scripts/sim/factions.gd")
	return F.name_of(id)

func _Factions_rel(w, id: String) -> float:
	var F = load("res://scripts/sim/factions.gd")
	return F.rel(w, id)

func _send() -> void:
	var members: Array = []
	for pid in member_checks:
		if (member_checks[pid] as CheckButton).button_pressed:
			members.append(int(pid))
	if members.size() < Caravan.MIN_MEMBERS:
		active_l.text = "至少选择 %d 名殖民者。" % Caravan.MIN_MEMBERS
		return
	Session.request_command({"op": "caravan_start", "dest": _selected_dest(), "members": members})
	# 稍等一帧让主机处理后刷新
	await get_tree().process_frame
	refresh()
