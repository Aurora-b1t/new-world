extends RefCounted

## 联机增量 · 区域与指令状态（v2.10 从 world_net.gd 拆出的专题模块）：
##   客户端把增量包里的野火/储物/农田/围栏/安全区/采集标记/牢房/手术/分支事件
##   等整表覆盖到本地世界。全部是字典/数组搬运，不含业务判断。
## 所有函数以显式 w（SimWorld）参数工作。

## 区域、标记与待办状态的整表覆盖（旧协议没有的键 → 清空，保持与主机一致）
static func apply_zones(w, d: Dictionary) -> void:
	# 野火状态（仅集合变化时携带；客户端只用于渲染火层）
	if d.has("fr"):
		w.fires.clear()
		for fc in d.fr:
			w.fires[Vector2i(int(fc[0]), int(fc[1]))] = 1
		w.fires_dirty = false
	w.stock_zones.clear()
	for c in d.stock:
		w.stock_zones[Vector2i(int(c[0]), int(c[1]))] = true
	w.stock_cfg.clear()
	for c in d.get("scfg", []):
		w.stock_cfg[Vector2i(int(c[0]), int(c[1]))] = {
			"cats": (c[2] as Array).duplicate(), "pri": int(c[3])}
	w.pasture_zones.clear()
	for c in d.get("pz", []):
		w.pasture_zones[Vector2i(int(c[0]), int(c[1]))] = true
	w.activity_area.clear()
	for c in d.get("aa", []):
		w.activity_area[Vector2i(int(c[0]), int(c[1]))] = true
	w.shelter = int(d.get("shel", 0)) == 1
	w.fish_des.clear()
	for c in d.get("fs", []):
		w.fish_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.tame_des.clear()
	for id in d.get("td", []):
		w.tame_des[int(id)] = true
	w.slaughter_des.clear()
	for id in d.get("sd", []):
		w.slaughter_des[int(id)] = true
	# Phase 5：牢房与术后任务（旧协议没有这些键 → 保持空，不影响兼容）
	w.prison_beds.clear()
	for id2 in d.get("pb", []):
		w.prison_beds[int(id2)] = true
	w.captives.clear()
	for id3 in d.get("cap", []):
		w.captives[int(id3)] = true
	w.escort_orders.clear()
	for pair in d.get("esc", []):
		w.escort_orders[int(pair[0])] = int(pair[1])
	# v2.10：囚车押送队列（看守 id → 随车俘虏 id 列表）
	w.escort_chains.clear()
	for ch in d.get("ec", []):
		if (ch as Array).size() < 2:
			continue
		var ids: Array = []
		for pid in ch[1]:
			ids.append(int(pid))
		w.escort_chains[int(ch[0])] = ids
	w.surgery_orders.clear()
	for pair2 in d.get("surg", []):
		w.surgery_orders[int(pair2[0])] = {"part": str(pair2[1])}
	# 分支叙事事件：客户端也能看到同一个抉择弹窗（选择仍由主机裁决）
	if d.has("ch") and typeof(d.ch) == TYPE_ARRAY:
		w.pending_choices = (d.ch as Array).duplicate(true)
	if d.has("sty") and typeof(d.sty) == TYPE_DICTIONARY:
		w.story = (d.sty as Dictionary).duplicate(true)
	# v2.10：仪式/节庆演出状态（客户端据此播放同样的演出）
	if d.has("cer") and typeof(d.cer) == TYPE_DICTIONARY:
		w.ceremony = (d.cer as Dictionary).duplicate(true)
	w.farm_zones.clear()
	for key in d.farm:
		var parts: PackedStringArray = key.split(",")
		var arr: Array = d.farm[key]
		w.farm_zones[Vector2i(int(parts[0]), int(parts[1]))] = {
			"crop": arr[0], "g": float(arr[1]) / 100.0, "sown": bool(arr[2]),
		}
	w.chop_des.clear()
	for c in d.chop:
		w.chop_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.mine_des.clear()
	for c in d.mine:
		w.mine_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.forage_des.clear()
	for c in d.get("forage", []):
		w.forage_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.clear_bush_des.clear()
	for c in d.get("cbush", []):
		w.clear_bush_des[Vector2i(int(c[0]), int(c[1]))] = true
	w.hunt_des.clear()
	for id in d.hunt:
		w.hunt_des[int(id)] = true
	w.decon_des.clear()
	for id in d.decon:
		w.decon_des[int(id)] = true
