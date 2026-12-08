extends RefCounted

## 建筑工单指令（v2.9 从 world_ops.gd 拆出的领域模块）：
## 添加工单、删除工单、修改模式/数量/暂停、上下排序。
## 所有函数以显式 w（SimWorld）参数工作；world_ops.gd 只保留一个分发入口。

static func apply(w, op: String, cmd: Dictionary) -> void:
	match op:
		"bill_add":
			_apply_add(w, cmd)
		"bill_del":
			_apply_del(w, cmd)
		"bill_set":
			_apply_set(w, cmd)
		"bill_move":
			_apply_move(w, cmd)

static func _apply_add(w, cmd: Dictionary) -> void:
	var bld_add = w.entities.get(int(cmd.get("bld", 0)))
	if bld_add == null or bld_add.etype != "bld":
		return
	var rid_add := str(cmd.get("recipe", ""))
	if not w.recipes_for_bld(bld_add.def_id).has(rid_add):
		return
	var qty_add: int = clampi(int(cmd.get("qty", 1)), 1, 99)
	var mode_add := str(cmd.get("mode", "forever"))
	bld_add.bills.append({"recipe": rid_add, "mode": mode_add,
		"qty": qty_add, "done": 0, "paused": false})
	w.mark_dirty(bld_add.id)
	w.push_event("工单已添加：%s（%s）" % [w.bill_name(rid_add),
		w.bill_mode_text(rid_add, mode_add, qty_add)], "info", false)

static func _apply_del(w, cmd: Dictionary) -> void:
	var bld_del = w.entities.get(int(cmd.get("bld", 0)))
	if bld_del == null or bld_del.etype != "bld":
		return
	var i_del := int(cmd.get("idx", -1))
	if i_del < 0 or i_del >= bld_del.bills.size():
		return
	bld_del.bills.remove_at(i_del)
	w.mark_dirty(bld_del.id)

static func _apply_set(w, cmd: Dictionary) -> void:
	var bld_set = w.entities.get(int(cmd.get("bld", 0)))
	if bld_set == null or bld_set.etype != "bld":
		return
	var i_set := int(cmd.get("idx", -1))
	if i_set < 0 or i_set >= bld_set.bills.size():
		return
	var b_set: Dictionary = bld_set.bills[i_set]
	if cmd.has("mode"):
		b_set["mode"] = str(cmd.mode)
		b_set["done"] = 0
	if cmd.has("qty"):
		b_set["qty"] = clampi(int(cmd.qty), 1, 99)
	if cmd.has("paused"):
		b_set["paused"] = bool(cmd.paused)
	w.mark_dirty(bld_set.id)

static func _apply_move(w, cmd: Dictionary) -> void:
	var bld_mv = w.entities.get(int(cmd.get("bld", 0)))
	if bld_mv == null or bld_mv.etype != "bld":
		return
	var i_mv := int(cmd.get("idx", -1))
	var dir_mv: int = 1 if int(cmd.get("dir", 1)) > 0 else -1
	var j_mv: int = i_mv + dir_mv
	if i_mv < 0 or i_mv >= bld_mv.bills.size() or j_mv < 0 or j_mv >= bld_mv.bills.size():
		return
	var tmp = bld_mv.bills[i_mv]
	bld_mv.bills[i_mv] = bld_mv.bills[j_mv]
	bld_mv.bills[j_mv] = tmp
	w.mark_dirty(bld_mv.id)
