extends "res://scripts/ui/ui_window.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 外交窗口（Phase 3）：查看四大派系关系、赠礼提升好感、派信使请商队。

const Factions := preload("res://scripts/sim/factions.gd")
const Story := preload("res://scripts/sim/story.gd")

var hud
var rows_box: VBoxContainer

func _ready() -> void:
	super()
	set_title("外交")
	content.custom_minimum_size = Vector2(560, 0)
	rows_box = TU.vbox(8)
	content.add_child(rows_box)

func toggle() -> void:
	if visible:
		close_win()
		return
	var vp := get_viewport_rect().size
	_default_pos = Vector2(clampf(vp.x * 0.5 + 90.0, 20.0, maxf(20.0, vp.x - 620.0)), 70.0)
	open_win()
	refresh()

func refresh(force := false) -> void:
	if not visible:
		return
	var w = Session.world
	if w == null:
		close_win()
		return
	# 关系变化不频繁：每次打开/手动刷新时重建即可
	_rebuild(w)

func _rebuild(w) -> void:
	for c in rows_box.get_children():
		rows_box.remove_child(c)
		c.queue_free()
	for id in Factions.IDS:
		rows_box.add_child(_faction_row(w, str(id)))
	# Phase 6：帝国剧情链摘要（使节/朝贡/军团三幕）
	if Factions.met(w, "empire"):
		var sp := PanelContainer.new()
		sp.add_theme_stylebox_override("panel",
			TU._panel_style(TU.COL_PANEL, TU.COL_BORDER, TU.R_BTN, 8))
		var sv := TU.vbox(3)
		sp.add_child(sv)
		sv.add_child(TU.label("帝国剧情", 13, TU.COL_ACCENT))
		for line in Story.summary(w):
			sv.add_child(TU.label(str(line), 11, TU.COL_TEXT_DIM))
		rows_box.add_child(sp)

func _faction_row(w, id: String) -> Control:
	var panel := PanelContainer.new()
	var sb := TU._panel_style(TU.COL_PANEL, TU.COL_BORDER, TU.R_BTN, 8)
	panel.add_theme_stylebox_override("panel", sb)
	var v := TU.vbox(4)
	panel.add_child(v)
	var head := TU.hbox(8)
	v.add_child(head)
	var nm := TU.title(Factions.name_of(id), 15)
	nm.add_theme_color_override("font_color", Factions.color_of(id))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(nm)
	var known: bool = Factions.met(w, id)
	var rv: float = Factions.rel(w, id)
	var st_txt := "%s %+.0f" % [Factions.status(rv), rv] if known else "尚未接触"
	# v2.10：已缔结盟约的派系在状态旁标出
	if Factions.ally(w, id):
		st_txt += " · 盟约"
	var st := TU.label(st_txt,
		13, Factions.status_color(rv) if known else TU.COL_TEXT_DIM)
	head.add_child(st)
	var desc := TU.label(str(Factions.DEFS[id].desc), 11, TU.COL_TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(520, 0)
	v.add_child(desc)
	if known:
		var bar := TU.bar(Factions.status_color(rv), 300.0, 7.0, Factions.rel01(rv))
		v.add_child(bar)
		var actions := TU.hbox(5)
		v.add_child(actions)
		# 赠礼
		var gifts := [["wood", 10], ["meal", 5], ["hide", 5], ["tobacco", 5], ["gold", 2]]
		for gift in gifts:
			var iid: String = str(gift[0])
			var n: int = int(gift[1])
			var label := "送%s×%d" % [Defs.ITEMS[iid].name, n]
			var btn := TU.btn(label, func() -> void:
				Session.request_command({"op": "gift", "faction": id, "item": iid, "n": n}), Vector2(0, 26))
			btn.disabled = w.count_item(iid) < n
			actions.add_child(btn)
		# 请商队
		var call_btn := TU.btn("派信使请商队（金3）", func() -> void:
			Session.request_command({"op": "call_trader", "faction": id}), Vector2(0, 26))
		call_btn.disabled = not Factions.can_call_trader(w, id) or w.count_item("gold") < 3
		if call_btn.disabled:
			call_btn.tooltip_text = "需要研究「部落外交」且关系达到友善（≥25），并备好黄金 3"
		actions.add_child(call_btn)
	return panel
