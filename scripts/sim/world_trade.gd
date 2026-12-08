extends RefCounted

## 交易结算（v2.9 从 world_ops.gd 拆出的领域模块）：
## 校验商人、动态货单与库存，然后以物易物并提升派系关系。
## 所有函数以显式 w（SimWorld）参数工作；world.gd 与 world_ops.gd 均保留薄委托。

const Defs := preload("res://scripts/data/defs.gd")
const Factions := preload("res://scripts/sim/factions.gd")

static func do_trade(w, cmd: Dictionary) -> void:
	# P1-12：恶意/异常包可能缺字段，全部用 get 并做类型校验，避免主机崩溃
	var m = w.entities.get(int(cmd.get("merchant", 0)))
	if m == null or m.etype != "pawn" or int(m.faction) != 2:
		return
	if not (cmd.has("give") and cmd.has("get") and cmd.has("give_n") and cmd.has("get_n")):
		return
	var give: String = str(cmd.get("give", ""))
	var get_: String = str(cmd.get("get", ""))
	var gn: int = int(cmd.get("give_n", 0))
	var qn: int = int(cmd.get("get_n", 0))
	if not Defs.ITEMS.has(give) or not Defs.ITEMS.has(get_) or gn <= 0 or qn <= 0:
		return
	# 动态货单校验：只接受该商人当前挂出的交易（防止旧 UI/作弊指令凭空造物）
	if not m.trade_offers.is_empty():
		var matched := false
		for off in m.trade_offers:
			if str(off.give) == give and str(off.get) == get_ \
					and int(off.give_n) == gn and int(off.get_n) == qn:
				matched = true
				break
		if not matched:
			w.push_event("商人没有这样的报价。", "warn", false)
			return
	if w.count_item(give) < gn:
		w.push_event("物资不足，交易失败。", "danger", false)
		return
	w.remove_items(give, gn)
	w.add_item(get_, qn, m.cell)
	w.apply_mood_all("以物易物", 3.0, 0.3)
	# 派系关系：交易额越大越增好感
	if str(m.faction_id) != "":
		Factions.on_trade(w, str(m.faction_id), gn + qn)
	w.push_event("与%s完成了交易：%s×%d 换来 %s×%d。" % [
		str(m.title), Defs.ITEMS[give].name, gn, Defs.ITEMS[get_].name, qn], "info")
