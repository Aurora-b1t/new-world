extends RefCounted

## 外科手术任务（排队/材料/完工结算）与战地包扎（finish_tend）。
## 全部函数以显式 w（SimWorld）参数工作；world.gd 保留同名薄委托。

const Defs := preload("res://scripts/data/defs.gd")
const Health := preload("res://scripts/sim/health.gd")

static func surgery_cost(w, part: String) -> Dictionary:
	if str(part).contains("leg"):
		return {"wood": 2}
	if str(part).contains("arm"):
		return {"iron": 2}
	return {"cloth": 1}

static func find_surgery_table(w):
	for b in w.bld_list:
		if b.state == "ok" and bool(Defs.BUILDINGS.get(b.def_id, {}).get("surgery", false)):
			return b
	return null

static func has_surgery_table(w) -> bool:
	return w.find_surgery_table() != null

static func queue_surgery(w, patient_id: int, part: String) -> void:
	w.surgery_orders[int(patient_id)] = {"part": str(part)}
	w.push_event("已排定外科手术：医师会携带材料到手术台执行。", "info", false)

static func surgery_order_part(w, patient_id: int) -> String:
	if not w.surgery_orders.has(int(patient_id)):
		return ""
	return str(w.surgery_orders[int(patient_id)].get("part", ""))

static func consume_surgery_cost(w, doctor, part: String) -> bool:
	var cost: Dictionary = w.surgery_cost(part)
	for k in cost:
		var need: int = int(cost[k])
		if doctor != null and not doctor.carried.is_empty() \
				and str(doctor.carried[0]) == str(k):
			if int(doctor.carried[1]) < need:
				return false
			doctor.carried[1] = int(doctor.carried[1]) - need
			if int(doctor.carried[1]) <= 0:
				doctor.carried = []
			continue
		if w.count_item(str(k)) < need:
			return false
		w.remove_items(str(k), need)
	return true

static func finish_surgery(w, doctor, patient, part: String) -> bool:
	if patient == null or patient.dead or patient.prosthetics.has(part):
		return false
	if not w.consume_surgery_cost(doctor, part):
		return false
	if not Health.install_prosthetic(patient, part):
		return false
	w.apply_mood_buff(patient, "装上义肢", 4.0, 0.6)
	w.apply_mood_buff(doctor, "妙手回春", 3.0, 0.4)
	w.push_event("%s 的%s装上了%s。" % [patient.display_name(),
		Health.PART_NAMES[part], Health.prosthetic_name(str(patient.prosthetics[part]))], "info")
	w.surgery_orders.erase(int(patient.id))
	# v2.7 手术动画：完成时在伤员身上打一发绿色十字（主机推送、客户端经 net_fx 收到）
	w.push_fx({"k": "surgery_done", "a": Vector2(patient.cell) + Vector2(0.5, 0.5)})
	if patient.has_meta("surgery_table"):
		patient.remove_meta("surgery_table")
	# 术后短暂休息：避免刚装好义肢就冲去干活
	if doctor != null and not doctor.dead:
		doctor.set_meta("surgery_done_at", int(w.t))
	return true

## 进行中的手术（渲染 / UI 共用）：table_id -> {patient, part, prog, stage, doctor}
## prog 是「operate」阶段的 0..1 进度；goto_table / fetch 阶段为 0。
static func active_surgery(w) -> Dictionary:
	var out := {}
	if w == null:
		return out
	for p in w.pawn_list:
		if p == null or p.dead or p.etype != "pawn":
			continue
		if str(p.job.get("type", "")) != "surgery":
			continue
		var tid := int(p.job.get("table", 0))
		if tid == 0:
			continue
		var need := maxf(0.1, float(p.job.get("need", 6.0)))
		out[tid] = {
			"patient": int(p.job.get("target", 0)),
			"part": str(p.job.get("part", "")),
			"prog": clampf(float(p.job.get("wt", 0.0)) / need, 0.0, 1.0),
			"stage": str(p.job.get("stage", "")),
			"doctor": int(p.id),
		}
	return out

## 某名伤员的当前手术状态：{stage: "operate"/"queued", prog, part, doctor, table}；无则空字典。
## HUD 信息卡用它显示「已排定 / 手术中 xx%」。
static func surgery_state(w, patient_id: int) -> Dictionary:
	var pid := int(patient_id)
	if w == null:
		return {}
	var act: Dictionary = active_surgery(w)
	for tid in act:
		if int(act[tid].get("patient", 0)) == pid:
			var d: Dictionary = act[tid].duplicate()
			d["table"] = int(tid)
			return d
	if w.surgery_orders.has(pid):
		return {"stage": "queued", "prog": 0.0,
			"part": str(w.surgery_orders[pid].get("part", "")), "doctor": 0, "table": 0}
	return {}

# ---------------------------------------------------------------- 监狱与俘虏（Phase 5）
## 真实牢房：玩家把封闭房间里的床标记为囚床，殖民者把倒地俘虏押进去，
## 之后每日喂食与劝降（成功即归化），也可随时放走。

static func finish_tend(w, doctor, target, kind: String) -> void:
	var heal: float = {"none": 13.0, "herbs": 28.0, "medicine": 44.0}.get(kind, 13.0)
	if kind == "medicine" and w.tech_done("m_surgery"):
		heal *= 1.3
	if kind == "medicine" and not w.tech_done("m_apoth"):
		# 未研究药剂学：没有熬制手段，药剂的疗效不可能兑现
		heal = 28.0
		kind = "herbs"
	target.hp = minf(target.max_hp, float(target.hp) + heal)
	target.tended_until = w.t + int(w.DAY_TICKS * 0.4)
	w.apply_mood_buff(target, "得到救治", 6.0, 0.4)
	w.apply_mood_buff(doctor, "救死扶伤", 4.0, 0.3)
	# 健康系统：包扎最严重的未包扎伤口 + 处理感染（医疗水平=博学技能）
	var quality: int = {"none": 1, "herbs": 2, "medicine": 3}.get(kind, 1)
	var med_skill: int = int(doctor.skill("intellect"))
	var band_res: Dictionary = Health.bandage(target, quality, med_skill)
	if bool(band_res.get("ok", false)):
		w.push_event("%s 为 %s %s。" % [doctor.display_name(), target.display_name(),
			str(band_res.get("txt", ""))], "info", false)
	Health.treat_infection(target, quality)
	if kind == "medicine":
		w.push_event("%s 用熬制的药剂精心医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)
	elif kind == "herbs":
		w.push_event("%s 用草药精心医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)
	else:
		w.push_event("%s 医治了 %s。" % [doctor.display_name(), target.display_name()], "info", false)

# ---------------------------------------------------------------- 外科手术（Phase 5 任务化）
## 术后任务队列：patient_id -> {"part": String}。
## 旧版 exec_op("surgery") 是「点一下就装好」的瞬时结算；现在只登记排队，
## 由医师在「外科手术台」上带材料施工（工单类型 surgery，见 job_board.gd）。
