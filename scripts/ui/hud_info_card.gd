extends RefCounted

## 信息卡与选中对象详情（殖民者/动物/建筑/工单/物品）。
## 持有 HUD 引用 hud_ref；hud.gd 保留同名薄委托，调用点无需改动。

const Defs := preload("res://scripts/data/defs.gd")
const TU := preload("res://scripts/ui/theme_util.gd")
const Health := preload("res://scripts/sim/health.gd")
const Social := preload("res://scripts/sim/ai/pawn_social.gd")

var hud_ref = null

func _init(hud) -> void:
	hud_ref = hud

func _build_info(root: Control) -> void:
	hud_ref.info_panel = PanelContainer.new()
	hud_ref.info_panel.position = Vector2(12, 12)
	hud_ref.info_panel.visible = false
	var sb := TU._panel_style(TU.COL_BG, TU.COL_BORDER, TU.R_PANEL, 14)
	hud_ref.info_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(hud_ref.info_panel)
	hud_ref.info_box = TU.vbox(4)
	hud_ref.info_panel.add_child(hud_ref.info_box)

func _refresh_info() -> void:
	var gv = _gv()
	if gv == null:
		return
	var w = Session.world
	if w == null:
		return
	var cols: Array = gv.selected_colonists(w)
	if cols.size() > 1:
		hud_ref.info_panel.visible = true
		_info_multi(cols)
		_info_anim_check()
		return
	var e = gv.selected_entity()
	if e == null:
		hud_ref.info_panel.visible = false
		hud_ref._info_was_visible = false
		return
	hud_ref.info_panel.visible = true
	for c in hud_ref.info_box.get_children():
		hud_ref.info_box.remove_child(c)
		c.queue_free()
	match e.etype:
		"pawn":
			_info_pawn(e)
		"animal":
			_info_animal(e)
		"bld":
			_info_bld(e)
		"item":
			_info_item(e)
	_info_anim_check()

func _info_anim_check() -> void:
	if hud_ref.info_panel.visible and not hud_ref._info_was_visible:
		TU.appear(hud_ref.info_panel, 0.16, Vector2(-14, 0))
	hud_ref._info_was_visible = hud_ref.info_panel.visible

func _info_multi(cols: Array) -> void:
	for c in hud_ref.info_box.get_children():
		hud_ref.info_box.remove_child(c)
		c.queue_free()
	hud_ref.info_box.add_child(TU.title("已选中 %d 人" % cols.size(), 18))
	for i in mini(4, cols.size()):
		var p = cols[i]
		var st := str(p.job_label) if str(p.job_label) != "" else "空闲"
		if p.downed:
			st = "倒地！"
		elif p.breaking:
			st = "精神崩溃！"
		hud_ref.info_box.add_child(TU.label("· %s（%s）" % [str(p.pname), st], 13))
	if cols.size() > 4:
		hud_ref.info_box.add_child(TU.label("……等共 %d 人" % cols.size(), 12, TU.COL_TEXT_DIM))
	var row := TU.hbox(6)
	hud_ref.info_box.add_child(row)
	var any_und := false
	var any_dft := false
	for p in cols:
		if p.drafted:
			any_dft = true
		else:
			any_und = true
	if any_und:
		row.add_child(TU.btn("全体征召", func() -> void: _multi_draft(cols, true), Vector2(96, 28)))
	if any_dft:
		row.add_child(TU.btn("全体解除", func() -> void: _multi_draft(cols, false), Vector2(96, 28)))
	row.add_child(TU.btn("停止行动", func() -> void:
		var ids: Array = []
		for p in cols:
			ids.append(int(p.id))
		Session.request_command({"op": "stop", "ids": ids}), Vector2(96, 28)))

func _multi_draft(cols: Array, on: bool) -> void:
	var ids: Array = []
	for p in cols:
		ids.append(int(p.id))
	Session.request_command({"op": "draft", "ids": ids, "on": on})

func _bar(pct: float, col: Color) -> Control:
	var b := TU.bar(col, 180.0, 9.0, pct)
	return b

func _info_row(lb: String, col: Color) -> Array:
	## [Label, SmoothBar]——供 _info_pawn 的需求区使用
	var l := TU.label(lb, 12, TU.COL_TEXT_DIM)
	return [l, _bar(0.0, col)]

func _info_pawn(p) -> void:
	var is_col: bool = int(p.faction) == 0
	var title: String = ("★ 总督 " if p.governor else "") + str(p.pname)
	hud_ref.info_box.add_child(TU.title(title, 19))
	# Phase 5：牢房里的俘虏状态与狱政操作（v2.7：越狱风险 / 押送中即时可见）
	if not is_col and Session.world != null and Session.world.captives.has(int(p.id)):
		var sw = Session.world
		var room_ok: bool = sw.prison_room_ok(p.cell)
		if room_ok:
			hud_ref.info_box.add_child(TU.label("囚犯：关在牢房里，每日接受劝降（也可直接放走）", 12, TU.COL_WARN))
		else:
			hud_ref.info_box.add_child(TU.label(
				"囚犯：牢房不封闭——随时可能越狱！请补上围墙与门。", 12, TU.COL_DANGER))
		var prow := TU.hbox(6)
		var cpid := int(p.id)
		prow.add_child(TU.btn("劝降", func() -> void:
			Session.request_command({"op": "recruit", "id": cpid}), Vector2(84, 26)))
		prow.add_child(TU.btn("放走", func() -> void:
			Session.request_command({"op": "release", "id": cpid}), Vector2(84, 26)))
		hud_ref.info_box.add_child(prow)
	elif not is_col and Session.world != null and Session.world.escort_orders.has(int(p.id)):
		var carrier: int = Session.world.carried_by(int(p.id))
		hud_ref.info_box.add_child(TU.label(
			"押送令已下达：看守会把这名俘虏押进牢房的囚床。" if carrier == 0
			else "正在囚车押送队列里（看守押送中）。", 12, TU.COL_WARN))
	hud_ref.info_box.add_child(TU.label("%s · %d岁 · %s · 生命 %d/%d" % [
		"男" if p.gender == "m" else "女", p.age,
		"总督" if p.governor else str(p.title), int(ceil(p.hp)), int(p.max_hp)], 13))
	var needs := [
		["饥饿", p.hunger / 100.0, Color(0.85, 0.65, 0.25)],
		["精力", p.sleep / 100.0, Color(0.35, 0.6, 0.85)],
		["社交", p.social / 100.0, TU.COL_PURPLE],
		["娱乐", p.fun / 100.0, Color(0.35, 0.75, 0.65)],
	]
	for nd in needs:
		var hr := HBoxContainer.new()
		hr.add_theme_constant_override("separation", 8)
		hud_ref.info_box.add_child(hr)
		var hl: Label = TU.label(str(nd[0]), 12, TU.COL_TEXT_DIM)
		hl.custom_minimum_size = Vector2(34, 0)
		hr.add_child(hl)
		hr.add_child(TU.bar(Color(nd[2]), 176.0, 9.0, float(nd[1])))
	var mood_col := TU.COL_OK if p.mood >= 55 else (TU.COL_WARN if p.mood >= 30 else TU.COL_DANGER)
	var mh := HBoxContainer.new()
	mh.add_theme_constant_override("separation", 8)
	hud_ref.info_box.add_child(mh)
	var ml := TU.label("心情", 12, TU.COL_TEXT_DIM)
	ml.custom_minimum_size = Vector2(34, 0)
	mh.add_child(ml)
	mh.add_child(TU.bar(mood_col, 176.0, 9.0, p.mood / 100.0))
	mh.add_child(TU.label("%d%s" % [int(p.mood), " 崩溃中!" if p.breaking else ""], 11, mood_col))
	var buffs_txt: Array = []
	for b in p.mood_buffs:
		buffs_txt.append("%s%+d" % [str(b.txt), int(b.val)])
	if not buffs_txt.is_empty():
		hud_ref.info_box.add_child(TU.label(" ".join(buffs_txt.slice(0, 4)), 11, TU.COL_TEXT_DIM))
	# 健康：部位 / 伤口 / 疾病（Phase 2）
	var h_parts: String = Health.parts_summary(p)
	var h_col: Color = TU.COL_OK if h_parts == "完好" else TU.COL_WARN
	hud_ref.info_box.add_child(TU.label("健康：" + h_parts, 12, h_col))
	if Health.injured(p):
		hud_ref.info_box.add_child(TU.label("伤口：" + Health.injuries_text(p), 12,
			TU.COL_DANGER if Health.bleeding(p) > 0.0 else TU.COL_WARN))
	if Health.bleeding(p) > 0.0:
		hud_ref.info_box.add_child(TU.label("⚠ 流血中——需要队友包扎（草药/药剂更好）", 12, TU.COL_DANGER))
	if not p.diseases.is_empty():
		hud_ref.info_box.add_child(TU.label("疾病：" + Health.diseases_text(p), 12, TU.COL_DANGER))
	hud_ref.info_box.add_child(TU.label("装备：" + Health.outfit_text(p), 12, TU.COL_TEXT_DIM))
	var missing_limbs: Array = Health.missing_limbs(p) if is_col else []
	if not missing_limbs.is_empty():
		hud_ref.info_box.add_child(TU.label("残肢：可在外科手术台安装义肢", 12, TU.COL_DANGER))
		var srow := TU.hbox(6)
		for ml_part in missing_limbs:
			var pname: String = str(Health.PART_NAMES.get(str(ml_part), str(ml_part)))
			var pid_s := int(p.id)
			var part_s := str(ml_part)
			var queued_part: String = ""
			var sstate: Dictionary = {}
			if Session.world != null:
				queued_part = str(Session.world.surgery_order_part(int(p.id)))
				sstate = Session.world.surgery_state(int(p.id))
			if queued_part == part_s:
				# Phase 5：手术已改为「医师到手术台施工」，这里显示排队/施工进度（v2.7）
				if str(sstate.get("stage", "")) == "operate":
					srow.add_child(TU.label("手术中…… %d%%（医师正在主刀）"
						% int(float(sstate.get("prog", 0.0)) * 100.0), 12, TU.COL_OK))
				else:
					srow.add_child(TU.label("已排定手术，等待医师…", 12, TU.COL_WARN))
			else:
				srow.add_child(TU.btn("安装" + pname + "义肢", func() -> void:
					Session.request_command({"op": "surgery", "pawn": pid_s, "part": part_s}),
					Vector2(124, 26)))
		hud_ref.info_box.add_child(srow)
	# 房间氛围（v2.6）：装饰 + 地板 + 夜间照明
	if is_col and Session.world != null:
		var rq: int = Session.world.room_quality(p.cell)
		if rq > 0:
			hud_ref.info_box.add_child(TU.label("房间氛围 +%d（装饰/地板/照明）" % rq, 12, TU.COL_PURPLE))
	# 情感羁绊（Phase 6）：伴侣 / 师父 / 徒弟
	if is_col and Session.world != null:
		var bonds: Array = Social.bonds_text(Session.world, p)
		if not bonds.is_empty():
			hud_ref.info_box.add_child(TU.label("、".join(bonds), 12, TU.COL_OK))	# 交情：挚友与不和（仅殖民者）
	var best_f: Array = []
	var rivals: Array = []
	for rpid in p.rels:
		var qp = Session.world.entities.get(int(rpid))
		if qp == null or qp.dead:
			continue
		var tier: String = p.rel_tier(int(rpid))
		if tier == "best":
			best_f.append(str(qp.pname))
		elif tier == "rival":
			rivals.append(str(qp.pname))
	if is_col and (not best_f.is_empty() or not rivals.is_empty()):
		var rel_txt := "交情："
		if not best_f.is_empty():
			rel_txt += "挚友 " + "、".join(best_f)
		if not rivals.is_empty():
			rel_txt += ("；" if not best_f.is_empty() else "") + "不和 " + "、".join(rivals)
		hud_ref.info_box.add_child(TU.label(rel_txt, 12, TU.COL_TEXT_DIM))
	# 需求预警
	var warns: Array = []
	if p.hunger < 25.0:
		warns.append("快饿晕了！")
	elif p.hunger < 52.0:
		warns.append("饥肠辘辘")
	if p.sleep < 20.0:
		warns.append("困得睁不开眼")
	if p.social < 20.0:
		warns.append("形单影只（找人聊聊吧）")
	if p.fun < 20.0:
		warns.append("百无聊赖（建些娱乐设施吧）")
	if w_unburied():
		warns.append("营地里还有未安葬的尸体")
	if not warns.is_empty():
		hud_ref.info_box.add_child(TU.label("⚠ " + "；".join(warns), 12, TU.COL_DANGER))
	var status := str(p.job_label) if str(p.job_label) != "" else "空闲"
	if p.downed:
		status = "倒地！（等待救援）"
	elif p.breaking:
		status = "精神崩溃中"
	elif p.sleeping:
		status = "睡觉中"
	hud_ref.info_box.add_child(TU.label("状态：" + status + ("（征召中）" if p.drafted else ""), 13))
	# 作息档位（睡眠/工作/娱乐/自由）：仅殖民者
	if is_col:
		var hour_now: int = clampi(int(Session.world.day_frac() * 24.0), 0, 23)
		var sch: Array = p.schedule
		var sched_v: int = int(sch[hour_now]) if sch.size() == 24 else 0
		var sched_names: Array = ["自由", "工作", "娱乐", "睡眠"]
		hud_ref.info_box.add_child(TU.label("作息：%s（%02d:00）" % [str(sched_names[clampi(sched_v, 0, 3)]), hour_now],
			12, TU.COL_TEXT_DIM))
	if p.weapon != "":
		var wd: Dictionary = Defs.WEAPONS[p.weapon]
		hud_ref.info_box.add_child(TU.label("武器：%s（伤害%d · %s）" % [
			wd.name, int(wd.dmg), "远程" if bool(wd.ranged) else "近战"], 13))
	else:
		hud_ref.info_box.add_child(TU.label("武器：徒手（快给他找件武器！）", 13, TU.COL_DANGER))
	if not p.carried.is_empty():
		hud_ref.info_box.add_child(TU.label("搬运：%s×%d" % [Defs.ITEMS[p.carried[0]].name, int(p.carried[1])], 13, TU.COL_TEXT_DIM))
	var tr_txt := "特性：无"
	if not p.traits.is_empty():
		var parts: Array = []
		for t in p.traits:
			parts.append("%s（%s）" % [Defs.TRAITS[t].name, Defs.TRAITS[t].desc])
		tr_txt = "特性：" + "；".join(parts)
	if is_col:
		hud_ref.info_box.add_child(TU.label(tr_txt, 12, TU.COL_OK))
		var sk: Array = []
		for s in Defs.SKILLS:
			sk.append("%s%d" % [Defs.SKILL_NAMES[s], p.skill(s)])
		hud_ref.info_box.add_child(TU.label(" ".join(sk), 12, TU.COL_TEXT_DIM))
		var row := TU.hbox(6)
		hud_ref.info_box.add_child(row)
		row.add_child(TU.btn("征召" if not p.drafted else "解除", func() -> void:
			Session.request_command({"op": "draft", "ids": [int(p.id)], "on": not p.drafted}), Vector2(58, 28)))
		row.add_child(TU.btn("停止", func() -> void:
			Session.request_command({"op": "stop", "ids": [int(p.id)]}), Vector2(52, 28)))
		row.add_child(TU.btn("人物管理", func() -> void:
			hud_ref.open_priority_for(int(p.id)), Vector2(84, 28)))
	if int(p.faction) == 1 and bool(p.downed) and not p.dead:
		var prow := TU.hbox(6)
		hud_ref.info_box.add_child(prow)
		var rid_s := int(p.id)
		prow.add_child(TU.btn("尝试招降", func() -> void:
			Session.request_command({"op": "recruit", "id": rid_s}), Vector2(96, 28)))
		prow.add_child(TU.btn("放走俘虏", func() -> void:
			Session.request_command({"op": "release", "id": rid_s}), Vector2(96, 28)))

func w_unburied() -> bool:
	var w = Session.world
	return w != null and w.unburied_corpse_near_home()

func _info_animal(a) -> void:
	hud_ref.info_box.add_child(TU.title(str(Defs.ANIMALS[a.species].name), 19))
	hud_ref.info_box.add_child(TU.label("生命 %d/%d" % [int(ceil(a.hp)), int(a.max_hp)], 13))
	hud_ref.info_box.add_child(TU.bar(Color(0.75, 0.4, 0.3), 180.0, 9.0, a.hp / a.max_hp))
	var temper: String = {"flee": "温顺", "retaliate": "易怒",
			"predator": "猛兽", "docile": "家畜（温顺）"}.get(str(a.temper), "未知")
	if bool(a.domestic):
		# 家畜：展示成年/幼崽、围栏归属与产出周期（原先硬编码字典键会崩溃）
		hud_ref.info_box.add_child(TU.label("性情：%s · %s" % [temper, "成年" if a.is_adult() else "幼崽"], 13))
		var pen_txt := "营地周边"
		if (a.pen as Vector2i).x >= 0:
			pen_txt = "(%d, %d)" % [a.pen.x, a.pen.y]
		hud_ref.info_box.add_child(TU.label("归属围栏：" + pen_txt, 12, TU.COL_TEXT_DIM))
		var out_d: Dictionary = Defs.ANIMAL_OUTPUT.get(str(a.species), {})
		if not out_d.is_empty():
			var out_name: String = str(Defs.ITEMS.get(str(out_d.item), {}).get("name", str(out_d.item)))
			hud_ref.info_box.add_child(TU.label("产出：每 %.1f 天 %s×%d（右键可屠宰）" % [
				float(out_d.days), out_name, int(out_d.n)], 12, TU.COL_OK))
		else:
			hud_ref.info_box.add_child(TU.label("右键可标记屠宰", 12, TU.COL_TEXT_DIM))
	else:
		hud_ref.info_box.add_child(TU.label("性情：" + temper + "（右键可标记狩猎）", 13))

func _info_bld(b) -> void:
	var def: Dictionary = Defs.BUILDINGS[b.def_id]
	if b.state == "bp":
		hud_ref.info_box.add_child(TU.title(str(def.name) + "（蓝图）", 19))
		var need: Array = []
		for k in def.cost:
			var have: int = int(b.delivered.get(k, 0))
			need.append("%s %d/%d" % [Defs.ITEMS[k].name, have, int(def.cost[k])])
		hud_ref.info_box.add_child(TU.label("材料：" + "，".join(need), 13))
		hud_ref.info_box.add_child(TU.label("等待材料与施工（右键可取消）", 12, TU.COL_TEXT_DIM))
	else:
		hud_ref.info_box.add_child(TU.title(str(def.name), 19))
		hud_ref.info_box.add_child(TU.label("耐久 %d/%d" % [int(b.hp), int(def.hp)], 13))
		hud_ref.info_box.add_child(TU.bar(Color(0.6, 0.7, 0.5), 180.0, 9.0, b.hp / float(def.hp)))
		if bool(def.get("bed", false)):
			var owner_txt := "未被认领（谁先睡归谁）"
			if int(b.bed_owner) != 0 and Session.world.entities.has(int(b.bed_owner)):
				owner_txt = "认领人：%s" % str(Session.world.entities[int(b.bed_owner)].pname)
			var sleeper_txt := ""
			if int(b.bed_user) != 0 and Session.world.entities.has(int(b.bed_user)):
				sleeper_txt = "，%s 正在睡" % str(Session.world.entities[int(b.bed_user)].pname)
			hud_ref.info_box.add_child(TU.label("床位：" + owner_txt + sleeper_txt, 12, TU.COL_TEXT_DIM))
			# 卧室环境：围进房间+夜里灯火 → 睡眠质量与心情
			var room: Dictionary = Session.world.room_at(b.cell)
			var lit: bool = Session.world.has_light_near(b.cell, 2)
			if room.enclosed and lit:
				hud_ref.info_box.add_child(TU.label("卧室：围在屋里，夜里灯火通明（睡得安稳）", 12, TU.COL_OK))
			elif room.enclosed:
				hud_ref.info_box.add_child(TU.label("卧室：围在屋里，但夜里摸黑——附近放盏火把吧", 12, TU.COL_TEXT_DIM))
			else:
				hud_ref.info_box.add_child(TU.label("露天床位：用墙围进房间、点盏灯，睡得更好", 12, TU.COL_TEXT_DIM))
		if bool(def.get("train", false)):
			hud_ref.info_box.add_child(TU.label("征召的殖民者白天会在这里操练武艺", 12, TU.COL_TEXT_DIM))
		if bool(def.get("tower", false)):
			hud_ref.info_box.add_child(TU.label("征召的殖民者站上塔顶，远程射程大幅延伸", 12, TU.COL_OK))
		if bool(def.get("beacon", false)):
			hud_ref.info_box.add_child(TU.label("狼烟冲天——帝国远征军正在赶来（通关！）" if Session.world.win_at > 0 else "点燃后帝国将循着狼烟找到这里（通关目标）", 12, TU.COL_OK))
		if bool(def.get("dine", false)):
			var seats: int = int(def.get("seats", 1))
			hud_ref.info_box.add_child(TU.label("餐位 %d/%d（饿了的人会来这里坐下吃饭）" % [mini(b.users.size(), seats), seats], 12, TU.COL_TEXT_DIM))
		if bool(def.get("grave", false)):
			hud_ref.info_box.add_child(TU.label("已安葬" if b.used else "等待安葬（附近有人类尸体时殖民者会自动安葬）", 12, TU.COL_TEXT_DIM))
		if b.inv.size() > 0:
			var parts: Array = []
			for k in b.inv:
				if int(b.inv[k]) > 0:
					parts.append("%s×%d" % [Defs.ITEMS[k].name, int(b.inv[k])])
			if not parts.is_empty():
				hud_ref.info_box.add_child(TU.label("内存：" + "，".join(parts), 12, TU.COL_TEXT_DIM))
		# 工单（工作台生产队列）：自由配置配方、模式（持续/维持/次数）、暂停与删除
		_info_bills(b)

func _info_bills(b) -> void:
	var w = Session.world
	if w == null or b.state != "ok":
		return
	var rids: Array = w.recipes_for_bld(b.def_id)
	if rids.is_empty():
		return
	hud_ref.info_box.add_child(TU.label("—— 工单 ——", 12, TU.COL_ACCENT))
	if b.bills.is_empty():
		hud_ref.info_box.add_child(TU.label("未配置工单：按默认规则自动生产", 11, TU.COL_TEXT_DIM))
	for bi in b.bills.size():
		var bill: Dictionary = b.bills[bi]
		var paused: bool = bool(bill.get("paused", false))
		var mode := str(bill.get("mode", "forever"))
		var txt := "%s · %s" % [w.bill_name(str(bill.recipe)),
			w.bill_mode_text(str(bill.recipe), mode, int(bill.get("qty", 1)))]
		if mode == "times":
			txt += "（%d/%d）" % [int(bill.get("done", 0)), int(bill.get("qty", 1))]
		if paused:
			txt += " · 已暂停"
		var row := TU.hbox(4)
		var bl := TU.label(txt, 11, TU.COL_TEXT_DIM if paused else TU.COL_TEXT)
		bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bl)
		var bid := int(b.id)
		var idx: int = int(bi)
		# P1-05：工单支持上下排序、模式切换（持续/维持/次数）与随时删除
		row.add_child(TU.btn("▲", func() -> void:
			Session.request_command({"op": "bill_move", "bld": bid, "idx": idx, "dir": -1}), Vector2(26, 24)))
		row.add_child(TU.btn("▼", func() -> void:
			Session.request_command({"op": "bill_move", "bld": bid, "idx": idx, "dir": 1}), Vector2(26, 24)))
		var next_mode := "maintain" if mode == "forever" else ("times" if mode == "maintain" else "forever")
		row.add_child(TU.btn("模式", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx, "mode": next_mode}),
			Vector2(44, 24)))
		row.add_child(TU.btn("－", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx,
				"qty": maxi(1, int(bill.get("qty", 1)) - 1)}), Vector2(26, 24)))
		row.add_child(TU.btn("＋", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx,
				"qty": int(bill.get("qty", 1)) + 1}), Vector2(26, 24)))
		row.add_child(TU.btn("▶" if paused else "⏸", func() -> void:
			Session.request_command({"op": "bill_set", "bld": bid, "idx": idx,
				"paused": not paused}), Vector2(30, 24)))
		row.add_child(TU.btn("✕", func() -> void:
			Session.request_command({"op": "bill_del", "bld": bid, "idx": idx}), Vector2(30, 24)))
		hud_ref.info_box.add_child(row)
	var addrow := TU.hbox(4)
	for rid in rids:
		var rr: String = str(rid)
		var bid2 := int(b.id)
		addrow.add_child(TU.btn("＋" + w.bill_name(rr), func() -> void:
			Session.request_command({"op": "bill_add", "bld": bid2, "recipe": rr,
				"mode": "forever", "qty": 1}), Vector2(92, 24)))
	hud_ref.info_box.add_child(addrow)

func _info_item(e) -> void:
	# 植被（树木/巨石/灌木等）
	if str(e.item_id).begins_with("_"):
		var fd: Dictionary = Defs.FLORA.get(str(e.item_id), {})
		hud_ref.info_box.add_child(TU.title(str(fd.get("name", e.item_id)), 19))
		if str(e.item_id) in ["_berry_bush", "_herb_bush"]:
			var marked: bool = Session.world != null and Session.world.forage_des.has(e.cell)
			hud_ref.info_box.add_child(TU.label(
				("已指派采集，果实成熟后自动采收" if marked else
				("结果实，可派人采集" if e.has_berries else "果实再生中……（指令菜单可指派采集）")), 13))
		if fd.has("desc"):
			hud_ref.info_box.add_child(TU.label(str(fd.desc), 12, TU.COL_TEXT_DIM))
		return
	var def: Dictionary = Defs.ITEMS.get(e.item_id, {})
	hud_ref.info_box.add_child(TU.title(str(def.get("name", e.item_id)), 19))
	hud_ref.info_box.add_child(TU.label("数量 %d" % int(e.count), 13))
	if def.has("shelf") and e.fresh > 0.0:
		var fresh_col: Color = TU.COL_OK if e.fresh > float(def.shelf) * 0.4 else TU.COL_WARN
		if e.fresh < float(def.shelf) * 0.2:
			fresh_col = TU.COL_DANGER
		hud_ref.info_box.add_child(TU.label("新鲜度：还剩 %.1f 天 / 共 %.1f 天" % [e.fresh, float(def.shelf)], 13, fresh_col))
	elif str(e.item_id) == "rotten":
		hud_ref.info_box.add_child(TU.label("已腐坏：不能食用，堆在倾倒区或任其消失", 12, TU.COL_DANGER))
	if def.get("cat", "") == "apparel":
		var arm2: Dictionary = def.get("armor", {})
		hud_ref.info_box.add_child(TU.label("护甲：砍伤 -%d%% · 穿刺 -%d%% · 钝击 -%d%% · 咬伤 -%d%%" % [
			int(float(arm2.get("slash", 0.0)) * 100.0), int(float(arm2.get("pierce", 0.0)) * 100.0),
			int(float(arm2.get("blunt", 0.0)) * 100.0), int(float(arm2.get("bite", 0.0)) * 100.0)],
			12, TU.COL_OK))
		hud_ref.info_box.add_child(TU.label("耐久 %d · 闲置的殖民者会自动装备更好的护甲" % int(def.get("dur", 0)),
			12, TU.COL_TEXT_DIM))
	if w_stock_has(e.cell):
		hud_ref.info_box.add_child(TU.label("位于储物区", 12, TU.COL_TEXT_DIM))
		# 同格混放的其他物资一览（储物区允许叠放）
		var w2 = Session.world
		if w2 != null and w2.item_index.has(e.cell) and w2.item_index[e.cell].size() > 1:
			var others: Array = []
			for iid in w2.item_index[e.cell]:
				if str(iid) == str(e.item_id) or str(iid).begins_with("_"):
					continue
				var oe = w2.item_index[e.cell][iid]
				if oe != null and is_instance_valid(oe) and w2.entities.has(oe.id):
					others.append("%s×%d" % [Defs.ITEMS.get(iid, {}).get("name", iid), int(oe.count)])
			if not others.is_empty():
				hud_ref.info_box.add_child(TU.label("同格还有：" + "、".join(others), 12, TU.COL_TEXT_DIM))
	if def.has("desc"):
		hud_ref.info_box.add_child(TU.label(str(def.desc), 12, TU.COL_TEXT_DIM))
	if def.has("nutrition"):
		hud_ref.info_box.add_child(TU.label("食用可恢复 %d 点饥饿" % int(def.nutrition), 12, TU.COL_TEXT_DIM))
	if Defs.WEAPONS.has(str(e.item_id)):
		var wd: Dictionary = Defs.WEAPONS[str(e.item_id)]
		hud_ref.info_box.add_child(TU.label("伤害 %d · %s · 命中率 %d%%" % [
			int(wd.dmg), "远程" if bool(wd.ranged) else "近战", int(float(wd.acc) * 100)], 12, TU.COL_TEXT_DIM))
	if str(def.get("cat", "")) == "corpse":
		hud_ref.info_box.add_child(TU.label("搬至灶台可屠宰" if not bool(def.get("human", false)) else "右键可安葬；不久后会腐坏", 12, TU.COL_TEXT_DIM))

func w_stock_has(c: Vector2i) -> bool:
	var w = Session.world
	return w != null and w.stock_zones.has(c)

func _gv():
	if hud_ref.main != null and is_instance_valid(hud_ref.main.game_view):
		return hud_ref.main.game_view
	return null
