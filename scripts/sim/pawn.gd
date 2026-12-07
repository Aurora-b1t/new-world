extends "res://scripts/sim/entity.gd"

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 殖民者与袭击者共用的人物实体。faction: 0=殖民者 1=部落袭击者

const Health := preload("res://scripts/sim/health.gd")
var faction := 0
var pname := ""
var gender := "m"
var age := 30
var title := "士兵"
var governor := false
var skills := {}            # skill -> int 0..10
var traits: Array = []      # trait ids
var max_hp := 100.0
var hp := 100.0
var hunger := 100.0
var sleep := 100.0
var social := 70.0        # 社交需求 0..100（交谈/共餐/围火恢复）
var fun := 70.0           # 娱乐需求 0..100（消遣活动恢复）
var rels := {}            # 其他殖民者 id -> 好感度 0..100（初始 50）
var partner := 0          # 配偶 pawn id（0=未婚，Phase 6 情感关系）
var mentor_id := 0        # 师父 pawn id（0=无）
var apprentice_id := 0    # 徒弟 pawn id（0=无）
var weapon := ""            # item id，""=徒手
var carried := []           # [] 或 [item_id, count]
var path: Array = []        # Array[Vector2i]
var drafted := false
var sleeping := false
var downed := false
var bed_id := 0
var table_id := 0         # 正在用餐的餐桌实体 id（0=无）
var job := {}               # 当前任务
var attack_cd := 0.0
var think_cd := 0.0
var combat_target := 0      # 敌对目标实体 id
var order_cell := Vector2i(-1, -1)  # 征召移动指令
var order_target := 0               # 征召攻击指令
var idle_cd := 0.0
var dead := false
var leaving := false   # 袭击者撤退中
var priorities := {}   # work -> 1..4（越小越优先）
var job_label := ""    # 客户端显示的当前任务（由增量同步）
var mood := 60.0       # 心情 0..100
var mood_buffs: Array = []  # [{txt, val, until}]
var breaking := false  # 精神崩溃中
var break_until := 0
var carrying_pawn := 0 # 正在搬运的倒地 pawn id
var tended_until := 0  # 治疗冷却（避免重复治疗）
var leave_at := 0      # 商人离开时间
## AI 角色（袭击者兵种）：brute/dart/burner/deserter；殖民者为空
var ai_role := ""
## 派系归属（tribe/serpent/empire/spanish；殖民者为空）
var faction_id := ""
## 商人货单：[{give, give_n, get, get_n}]
var trade_offers: Array = []
## 作息排班表：24 个小时格，0=自由 / 1=工作 / 2=娱乐 / 3=睡眠
var schedule: Array = []
## 健康系统（Phase 2）：部位生命、伤口、疾病、免疫
var health_parts: Dictionary = {}
var injuries: Array = []
var diseases: Dictionary = {}
var immunity := 0.0
## 服装/护甲：槽位 body / head 的装备 id 与耐久
var body_item := ""
var head_item := ""
var gear_dur: Dictionary = {"body": 0.0, "head": 0.0}
## 义肢：部位 -> 义肢类型（wooden_leg / iron_hook / eye_patch）
var prosthetics: Dictionary = {}
## 情境气泡（交谈/拌嘴等短时表情）：文字与到期 tick
var bubble_txt := ""
var bubble_until := 0

func setup_pawn(p_id: int, p_faction: int, p_cell: Vector2i) -> void:
	setup(p_id, "pawn")
	faction = p_faction
	cell = p_cell
	pos = Vector2(p_cell) + Vector2(0.5, 0.5)
	rpos = pos
	Health.init(self)

func display_name() -> String:
	var t := title
	if governor:
		t = "总督"
	return pname + ("" if t == "" else "·" + t)

## 作息数组 → 24 位数字字符串（联机/UI 均用这个紧凑格式）
static func SCHED_STR(sch: Array) -> String:
	var s := ""
	for i in 24:
		s += str(int(sch[i]) if i < sch.size() else 0)
	return s

## 24 位数字字符串 → 作息数组（非法输入回退标准作息）
static func SCHED_PARSE(s: String, fallback: Array) -> Array:
	if s.length() != 24:
		return fallback.duplicate()
	var out: Array = []
	for i in 24:
		out.append(clampi(int(s[i]), 0, 3))
	return out

func has_trait(tr: String) -> bool:
	return traits.has(tr)

func rel_of(pid: int) -> float:
	return float(rels.get(pid, 50.0))

func rel_tier(pid: int) -> String:
	var v := rel_of(pid)
	if v >= Defs.REL_BEST:
		return "best"
	if v <= Defs.REL_RIVAL:
		return "rival"
	return ""

func skill(s: String) -> int:
	return int(skills.get(s, 0))

func work_mult(job_kind: String) -> float:
	var m := 0.7 + skill(_skill_of(job_kind)) * 0.06
	if has_trait("diligent"):
		m *= 1.15
	if has_trait("lazy"):
		m *= 0.9
	m *= Health.work_mult(self)
	return m

func _skill_of(job_kind: String) -> String:
	match job_kind:
		"construct", "deconstruct", "mine":
			return "construct"
		"chop", "sow", "harvest", "harvest_bush", "harvest_herb":
			return "plants"
		"cook", "butcher", "slaughter":
			return "cook"
		"craft":
			return "construct"
		"research":
			return "intellect"
		"hunt", "ranged", "train", "tame", "fish":
			return "shooting"
		"melee":
			return "melee"
		# 医疗与灭火按「博学/种植」的既有技能近似（原先一并回退成 construct，
		# 导致人物管理矩阵里「医疗/灭火」显示成建造星级）
		"medical", "tend", "rescue":
			return "intellect"
		"firefight":
			return "plants"
		"haul", "haul_bp", "haul_inv":
			return ""   # 搬运没有对应技能：矩阵显示为「—」
	return ""

func move_speed() -> float:
	var s := 3.2
	if has_trait("swift"):
		s *= 1.12
	if not carried.is_empty():
		s *= 0.92
	s *= Health.move_mult(self)
	return s

func weapon_stats() -> Dictionary:
	if weapon != "" and Defs.WEAPONS.has(weapon):
		return Defs.WEAPONS[weapon]
	return Defs.UNARMED

## full=true 时携带姓名/技能/特性/优先级等静态字段（快照、全量纠偏与新实体首包）；
## 常规 4Hz 增量只发会变化的状态，显著压缩包体。
func net_dict(full := true) -> Dictionary:
	var d := base_dict()
	d["p"] = [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01)]
	d["fc"] = faction
	d["hp"] = int(ceil(hp))
	d["hu"] = int(hunger)
	d["sl"] = int(sleep)
	if faction == 0:
		d["so"] = int(social)
		d["fn"] = int(fun)
	d["wp"] = weapon
	d["dr"] = 1 if drafted else 0
	d["ds"] = 1 if downed else 0
	d["sg"] = 1 if sleeping else 0
	d["md"] = int(mood)
	if full:
		d["nm"] = pname
		d["ti"] = "总督" if governor else title
		d["gd"] = gender
		d["ag"] = age
		d["mx"] = int(max_hp)
		d["tr"] = traits
		d["sk"] = skills
		d["pr4"] = priorities
		d["sch"] = SCHED_STR(schedule)
		d["fid"] = faction_id
		d["offers"] = trade_offers.duplicate(true)
		d["pt"] = partner
		d["mn"] = mentor_id
		d["ap"] = apprentice_id
	# 健康：部位生命按百分比压缩、伤口与疾病紧凑数组（体积很小）
	d["bparts"] = health_parts_net()
	d["inj"] = injuries_net()
	d["dis"] = diseases_net()
	# 装备：[身体, 头部, 身体耐久, 头部耐久]
	d["ot"] = [body_item, head_item, int(gear_dur.get("body", 0.0)), int(gear_dur.get("head", 0.0))]
	d["prs"] = prosthetics.duplicate()
	if bed_id != 0:
		d["bd"] = bed_id
	if breaking:
		d["bk"] = 1
	if carrying_pawn != 0:
		d["cp"] = carrying_pawn
	if not mood_buffs.is_empty():
		var mb: Array = []
		for b in mood_buffs:
			mb.append([b.txt, int(b.val), int(b.until)])
		d["mb"] = mb
	if faction == 0 and not rels.is_empty():
		var rl := {}
		for pid in rels:
			rl[str(pid)] = int(rels[pid])
		d["rl"] = rl
	if not carried.is_empty():
		d["ca"] = carried
	var jl := ""
	if sleeping:
		jl = "睡觉中"
	elif downed:
		jl = "倒地"
	elif not job.is_empty():
		var jt: String = str(job.get("type", ""))
		if jt == "craft":
			jt = "craft_" + str(job.get("recipe", ""))
		jl = Defs.JOB_LABELS.get(jt, "忙碌")
	d["jb"] = jl
	return d

func to_dict() -> Dictionary:
	# 技能成长计数器（wk_*）与商人离开时刻都要进存档，否则读档会丢失进度/商人立刻离场
	var wk := {}
	for sk in Defs.SKILLS:
		var k := "wk_" + str(sk)
		if has_meta(k):
			wk[k] = int(get_meta(k))
	return {
		"et": "pawn", "id": id, "cell": [cell.x, cell.y],
		"fc": faction, "nm": pname, "gd": gender, "ag": age, "ti": title,
		"gv": governor, "sk": skills, "tr": traits, "pri": priorities,
		"md": mood, "mb": mood_buffs.duplicate(true), "bk": breaking,
		"bk2": break_until, "cp": carrying_pawn, "td": tended_until,
		"hp": hp, "mx": max_hp, "hu": hunger, "sl": sleep,
		"so": social, "fn": fun, "rl": rels.duplicate(true),
		"wp": weapon, "ca": carried, "dr": drafted, "sg": sleeping,
		"dn": downed, "bd": bed_id, "tb": table_id, "pos": [pos.x, pos.y],
		"la": leave_at, "lv": leaving, "wk": wk,
		# 离场商人的行走目标：不存会让读档后的商人原地冻死并永久占住商队名额（P1-11）
		"oc": [order_cell.x, order_cell.y],
		"sch": schedule.duplicate(),
		"hp2": Health.to_dict(self),
		"body": body_item, "head": head_item, "gdur": gear_dur.duplicate(),
		"pros": prosthetics.duplicate(), "role": ai_role,
		"fid": faction_id, "offers": trade_offers.duplicate(true),
		"pt": partner, "mn": mentor_id, "ap": apprentice_id,
	}

## 网络同步：部位生命百分比 [0..100] × 6
func health_parts_net() -> Array:
	var out: Array = []
	for part in Health.PARTS:
		var mhp: float = float(Health.PART_MAX[part])
		out.append(int(roundf(clampf(float(health_parts.get(part, mhp)) / mhp, 0.0, 1.0) * 100.0)))
	return out

## 网络同步：伤口 [[部位, 类型, 严重度×100, 流血×1000, 包扎等级, 感染×100], ...]
func injuries_net() -> Array:
	var out: Array = []
	for inj in injuries:
		out.append([str(inj.get("part", "")), str(inj.get("kind", "")),
			int(float(inj.get("sev", 0.0)) * 100.0),
			int(float(inj.get("bleed", 0.0)) * 1000.0),
			int(inj.get("band", 0)), int(float(inj.get("inf", 0.0)) * 100.0)])
	return out

## 网络同步：疾病 [[名称, 剩余秒数取整], ...]
func diseases_net() -> Array:
	var out: Array = []
	for name in diseases:
		out.append([str(name), int(float(diseases[name].get("left", 0.0)))])
	return out
