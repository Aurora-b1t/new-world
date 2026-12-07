extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 健康与伤病系统（Phase 2）：
##   - 部位模型：头/躯干/左臂/右臂/左腿/右腿
##   - 伤口类型：钝击/砍伤/穿刺/箭伤/枪伤/咬伤/烧伤，附带流血速度
##   - 包扎：徒手 < 草药 < 药剂，包扎后止血并降低感染风险
##   - 伤口感染与免疫竞赛；热带病（食物中毒/疟疾/热带热病）
##   - 部位残废影响工作速度/移动速度（外科手术与义肢在后续接入）
## 纯静态逻辑，不依赖节点树，可 headless 单测。

const PARTS := ["head", "torso", "l_arm", "r_arm", "l_leg", "r_leg"]
const PART_NAMES := {
	"head": "头部", "torso": "躯干", "l_arm": "左臂", "r_arm": "右臂",
	"l_leg": "左腿", "r_leg": "右腿",
}
const PART_MAX := {
	"head": 12.0, "torso": 45.0, "l_arm": 18.0, "r_arm": 18.0,
	"l_leg": 20.0, "r_leg": 20.0,
}
## 命中权重：躯干最大、四肢次之、头部最少
const HIT_WEIGHT := {
	"head": 8, "torso": 46, "l_arm": 12, "r_arm": 12, "l_leg": 11, "r_leg": 11,
}
## 伤口类型 → 每秒流血量（hp/s，10 tick/s 时每 tick × 0.1）
const KIND_BLEED := {
	"blunt": 0.030, "slash": 0.090, "pierce": 0.120, "arrow": 0.110,
	"gunshot": 0.200, "bite": 0.100, "burn": 0.070,
}
const KIND_NAMES := {
	"blunt": "钝击伤", "slash": "砍伤", "pierce": "穿刺伤", "arrow": "箭伤",
	"gunshot": "枪伤", "bite": "咬伤", "burn": "烧伤",
}
## 初始感染概率
const KIND_INFECT := {
	"blunt": 0.08, "slash": 0.14, "pierce": 0.18, "arrow": 0.16,
	"gunshot": 0.30, "bite": 0.42, "burn": 0.22,
}
## 热带病：名称 → 说明
const DISEASE_NAMES := {
	"food_poison": "食物中毒",
	"malaria": "疟疾",
	"fever": "热带热病",
	"plague": "瘟疫",
}

# ---------------------------------------------------------------- 初始化
static func init(p) -> void:
	if p.health_parts.size() == PARTS.size():
		return
	p.health_parts = {}
	for part in PARTS:
		p.health_parts[part] = float(PART_MAX[part])
	if p.injuries == null:
		p.injuries = []
	if p.diseases == null:
		p.diseases = {}
	if p.immunity == null:
		p.immunity = 0.0

static func ensure(p) -> void:
	if p.health_parts.size() != PARTS.size() or p.injuries == null or p.diseases == null:
		init(p)

# ---------------------------------------------------------------- 受伤
## 由武器 id 推导伤口类型（优先读 Defs.WEAPONS.kind，保持单一数据源）
static func weapon_kind(weapon_id: String) -> String:
	var wdef: Dictionary = Defs.WEAPONS.get(str(weapon_id), {})
	if wdef.has("kind"):
		return str(wdef.kind)
	match str(weapon_id):
		"arquebus":
			return "gunshot"
		"crossbow", "blowpipe":
			return "arrow"
		"sword":
			return "slash"
		"spear":
			return "pierce"
		"club":
			return "blunt"
	return "blunt"

static func _pick_part(rng: RandomNumberGenerator) -> String:
	var total := 0
	for part in PARTS:
		total += int(HIT_WEIGHT[part])
	var roll := rng.randi_range(1, total)
	for part in PARTS:
		roll -= int(HIT_WEIGHT[part])
		if roll <= 0:
			return part
	return "torso"

## 造成一次部位伤害并生成伤口。kind 为空时按钝击处理。
static func apply_hit(w, p, dmg: float, kind := "", rng = null) -> Dictionary:
	ensure(p)
	var r: RandomNumberGenerator = rng if rng != null else w.rng
	var part: String = _pick_part(r)
	var max_hp: float = float(PART_MAX[part])
	p.health_parts[part] = maxf(-max_hp * 0.5, float(p.health_parts[part]) - dmg)
	# 部位被打穿（残废）
	var disabled: bool = float(p.health_parts[part]) <= 0.0
	var k: String = kind if KIND_BLEED.has(kind) else "blunt"
	var sev: float = clampf(dmg / 22.0, 0.15, 2.5)
	var bleed: float = float(KIND_BLEED[k]) * clampf(dmg / 18.0, 0.5, 2.6)
	var inj := {
		"part": part, "kind": k, "sev": sev, "bleed": bleed,
		"band": 0, "inf": 0.0,
	}
	# 感染判定：伤口越重越容易感染
	if r.randf() < float(KIND_INFECT[k]) * clampf(0.5 + sev * 0.35, 0.4, 1.6):
		inj["inf"] = 0.12
	p.injuries.append(inj)
	if disabled:
		w.push_event("%s 的%s受到重创，恐怕难以复原……" % [p.display_name(), PART_NAMES[part]],
			"danger", false)
	return {"part": part, "kind": k, "disabled": disabled, "injury": inj}

# ---------------------------------------------------------------- 每 tick
## 返回 true 表示该 pawn 已死亡（调用方应停止后续处理）
static func tick(w, p) -> bool:
	if p.dead:
		return true
	ensure(p)
	var dt: float = 0.1
	# 1) 流血（包扎已在 bandage() 里把残余流血乘过系数，这里不再二次衰减）
	var bleed_total := 0.0
	for inj in p.injuries:
		bleed_total += float(inj.get("bleed", 0.0))
	if bleed_total > 0.0:
		p.hp = float(p.hp) - bleed_total * dt
		if p.hp <= 0.0:
			w.push_event("%s 因失血过多而亡。" % p.display_name(), "danger")
			w.on_pawn_death(p, null)
			return true
	# 2) 伤口愈合 / 感染 / 免疫
	var keep: Array = []
	var resting: bool = bool(p.sleeping) or bool(p.downed)
	_tick_immunity(w, p, dt, resting)
	var imm: float = clampf(float(p.immunity), 0.0, 1.0)
	for inj in p.injuries:
		var heal_rate: float = 0.0022
		if int(inj.get("band", 0)) > 0:
			heal_rate *= 1.5
		if resting:
			heal_rate *= 1.4
		inj["sev"] = float(inj.get("sev", 0.0)) - heal_rate * dt
		# 感染-免疫竞赛（P1-03）：
		#   未包扎伤口会持续恶化，包扎后靠免疫系统压制；
		#   高感染会持续掉血，>0.9 时致死分支才真正可达。
		var inf: float = float(inj.get("inf", 0.0))
		if inf > 0.0:
			var band: int = int(inj.get("band", 0))
			var grow := 0.0
			var cure := 0.0
			match band:
				0:
					grow = 0.012 * (1.0 - imm)
				1:
					grow = 0.005 * (1.0 - imm)
				2:
					grow = 0.0005 * (1.0 - imm)
					cure = 0.006 * (0.35 + imm)
				_:
					grow = 0.0
					cure = 0.012 * (0.40 + imm)
			inf = clampf(inf + (grow - cure) * dt, 0.0, 1.2)
			if inf > 0.9:
				p.hp = float(p.hp) - 0.08 * dt
				if p.hp <= 0.0:
					w.push_event("%s 因伤口感染而亡。" % p.display_name(), "danger")
					w.on_pawn_death(p, null)
					return true
			elif inf > 0.6:
				# 高热：持续消耗体力
				p.hp = float(p.hp) - 0.02 * dt
			if inf <= 0.0:
				inf = 0.0
			inj["inf"] = inf
		if float(inj.get("sev", 0.0)) > 0.02:
			keep.append(inj)
	p.injuries = keep
	# 3) 部位缓慢恢复（残废部位不会自愈；装了义肢的部位也不会自己长回 100%）
	for part in PARTS:
		if p.prosthetics.has(part):
			continue
		var cur: float = float(p.health_parts.get(part, 0.0))
		var mhp: float = float(PART_MAX[part])
		if cur > 0.0 and cur < mhp:
			var rr: float = 0.0006 * (1.6 if resting else 1.0)
			p.health_parts[part] = minf(mhp, cur + rr * dt)
	# 4) 疾病
	if not p.diseases.is_empty():
		for name in p.diseases.keys():
			var d: Dictionary = p.diseases[name]
			d["left"] = float(d.get("left", 0.0)) - dt
			if float(d.left) <= 0.0:
				p.diseases.erase(name)
				w.push_event("%s 的热带病痊愈了。" % p.display_name(), "info", false)
			else:
				if str(name) == "food_poison":
					p.hp = float(p.hp) - 0.06 * dt
				elif str(name) == "plague":
					# 瘟疫更凶：持续掉血更狠，但完全卧床时减半（便于隔离救治）
					var sev: float = 0.06 if p.sleeping else 0.11
					p.hp = float(p.hp) - sev * dt
				else:
					p.hp = float(p.hp) - 0.03 * dt
				if p.hp <= 0.0:
					w.push_event("%s 因%s而亡。" % [p.display_name(), str(DISEASE_NAMES.get(name, name))],
						"danger")
					w.on_pawn_death(p, null)
					return true
	return false

# ---------------------------------------------------------------- 治疗
## 免疫值演进（感染竞赛的另一半）：休息/吃饱时上升，饥饿时下降
static func _tick_immunity(_w, p, dt: float, resting: bool) -> void:
	if p.immunity == null:
		p.immunity = 0.0
	var gain := 0.0
	if float(p.hunger) < 30.0:
		gain = -0.0006
	elif resting or (float(p.hunger) > 55.0 and float(p.hp) > float(p.max_hp) * 0.5):
		gain = 0.0012
	else:
		gain = 0.0004
	p.immunity = clampf(float(p.immunity) + gain * dt, 0.0, 1.0)

## 是否允许「自然回血」：有出血/感染/疾病/挨饿时一律不回血。
## 旧实现里日常回血 +0.02/tick > 单伤口失血，导致伤病与流血系统形同虚设（P1-03）。
static func can_heal_naturally(p) -> bool:
	if p == null:
		return false
	# 只有「未包扎的流血」才阻止自然回血；包扎过的伤口允许慢慢长好
	if unbanded_bleeding(p) > 0.0:
		return false
	if infected(p):
		return false
	if p.diseases != null and not p.diseases.is_empty():
		return false
	if float(p.hunger) < 25.0:
		return false
	return true

## 包扎：优先处理流血最严重的未包扎伤口。quality: 1 徒手 / 2 草药 / 3 药剂
static func bandage(p, quality := 2, medical_skill := 0) -> Dictionary:
	ensure(p)
	var best = null
	var best_score := -1.0
	for inj in p.injuries:
		if int(inj.get("band", 0)) > 0:
			continue
		var score: float = float(inj.get("bleed", 0.0)) * float(inj.get("sev", 0.0))
		if score > best_score:
			best_score = score
			best = inj
	if best == null:
		return {"ok": false, "txt": "没有需要包扎的伤口"}
	var q: int = clampi(quality, 1, 3)
	best["band"] = q
	# 包扎质量影响残余流血与感染控制
	var band_mult: float = {1: 0.35, 2: 0.18, 3: 0.08}.get(q, 0.2)
	best["bleed"] = float(best.get("bleed", 0.0)) * band_mult
	best["inf"] = float(best.get("inf", 0.0)) * (0.55 if q >= 3 else (0.75 if q == 2 else 0.9))
	var skill_bonus: float = clampf(float(medical_skill) * 0.04, 0.0, 0.3)
	best["inf"] = maxf(0.0, float(best.get("inf", 0.0)) - skill_bonus)
	return {"ok": true, "txt": "为%s的%s包扎（%s）" % [
		p.pname, PART_NAMES[str(best.part)],
		{1: "徒手", 2: "草药", 3: "药剂"}.get(q, "草药")]}

## 治疗感染：quality 越高效果越好
static func treat_infection(p, quality := 2) -> bool:
	ensure(p)
	var treated := false
	for inj in p.injuries:
		if float(inj.get("inf", 0.0)) <= 0.0:
			continue
		inj["inf"] = maxf(0.0, float(inj.get("inf", 0.0)) - 0.25 * float(clampi(quality, 1, 3)))
		treated = true
	return treated

## 染病（days 为游戏日）
static func add_disease(p, name: String, days: float) -> void:
	ensure(p)
	if not DISEASE_NAMES.has(name):
		return
	var left: float = float(days) * 240.0
	if p.diseases.has(name):
		p.diseases[name]["left"] = maxf(float(p.diseases[name].get("left", 0.0)), left)
	else:
		p.diseases[name] = {"left": left, "sev": 1.0}

# ---------------------------------------------------------------- 状态查询
static func bleeding(p) -> float:
	var total := 0.0
	for inj in p.injuries:
		total += float(inj.get("bleed", 0.0))
	return total

## 未包扎伤口的流血量（用于「是否允许自然回血」判定：包扎后即可缓慢自愈）
static func unbanded_bleeding(p) -> float:
	var total := 0.0
	for inj in p.injuries:
		if int(inj.get("band", 0)) == 0:
			total += float(inj.get("bleed", 0.0))
	return total

static func injured(p) -> bool:
	return p.injuries != null and not p.injuries.is_empty()

static func infected(p) -> bool:
	for inj in p.injuries:
		if float(inj.get("inf", 0.0)) > 0.0:
			return true
	return false

## 部位残废数量（臂/腿）：影响工作与移动
static func disabled_parts(p, limb_prefix := "") -> int:
	var n := 0
	for part in PARTS:
		if limb_prefix != "" and not str(part).begins_with(limb_prefix):
			continue
		if float(p.health_parts.get(part, 0.0)) <= 0.0:
			n += 1
	return n

## 尚未安装义肢的残废部位（外科手术可处理）
## P2：只有四肢能装义肢；躯干/头部残废不能用「护眼罩」搪塞过去。
static func missing_limbs(p) -> Array:
	var out: Array = []
	for part in PARTS:
		if not (str(part).begins_with("l_arm") or str(part).begins_with("r_arm")
				or str(part).begins_with("l_leg") or str(part).begins_with("r_leg")):
			continue
		if float(p.health_parts.get(part, 0.0)) <= 0.0 and not p.prosthetics.has(part):
			out.append(part)
	return out

## 部位对应的义肢类型（非四肢返回空串 = 不可装义肢）
static func prosthetic_for(part: String) -> String:
	if str(part).begins_with("l_leg") or str(part).begins_with("r_leg"):
		return "wooden_leg"
	if str(part).begins_with("l_arm") or str(part).begins_with("r_arm"):
		return "iron_hook"
	return ""

static func prosthetic_name(kind: String) -> String:
	match str(kind):
		"wooden_leg":
			return "木腿"
		"iron_hook":
			return "铁钩手"
		"eye_patch":
			return "护眼罩"
	return "义肢"

## 为残废部位安装义肢（外科手术台结算后调用）：恢复部分功能
static func install_prosthetic(p, part: String) -> bool:
	if not (part in PARTS):
		return false
	var kind: String = prosthetic_for(part)
	if kind == "":
		return false  # 躯干/头部不可装义肢
	if float(p.health_parts.get(part, 0.0)) > 0.0 or p.prosthetics.has(part):
		return false
	p.prosthetics[part] = kind
	# 义肢让部位恢复到 35% 生命（不再算全残）
	p.health_parts[part] = float(PART_MAX[part]) * 0.35
	return true

## 某类肢体（arm/leg）的能力系数：残废 0.55、装义肢 0.8、正常 1.0
static func limb_factor(p, prefix: String) -> float:
	var m := 1.0
	for part in PARTS:
		if not str(part).begins_with(prefix):
			continue
		if p.prosthetics.has(part):
			m *= 0.80
		elif float(p.health_parts.get(part, 0.0)) <= 0.0:
			m *= 0.55
	return m

## 疼痛：未愈合伤口严重度总和
static func pain(p) -> float:
	var total := 0.0
	for inj in p.injuries:
		total += float(inj.get("sev", 0.0))
	return total

## 工作速度系数（残臂/疼痛/疾病/感染）
static func work_mult(p) -> float:
	var m := 1.0
	m *= limb_factor(p, "l_arm")
	m *= limb_factor(p, "r_arm")
	m *= clampf(1.0 - pain(p) * 0.05, 0.5, 1.0)
	if infected(p):
		m *= 0.85
	if not p.diseases.is_empty():
		m *= 0.72
	return m

## 移动速度系数（残腿/疾病）
static func move_mult(p) -> float:
	var m := 1.0
	m *= limb_factor(p, "l_leg")
	m *= limb_factor(p, "r_leg")
	if not p.diseases.is_empty():
		m *= 0.85
	if bleeding(p) > 0.02:
		m *= 0.9
	return m

## 心情影响：疼痛与疾病让人烦躁
static func mood_delta(p) -> float:
	var d := 0.0
	d -= clampf(pain(p) * 2.0, 0.0, 12.0)
	if infected(p):
		d -= 4.0
	if not p.diseases.is_empty():
		d -= 5.0
	return d

## UI：部位状态一行摘要
static func parts_summary(p) -> String:
	var parts: Array = []
	for part in PARTS:
		var cur: float = float(p.health_parts.get(part, 0.0))
		var mhp: float = float(PART_MAX[part])
		var pct: int = int(roundf(clampf(cur / mhp, 0.0, 1.0) * 100.0))
		if pct < 100:
			parts.append("%s%d%%" % [PART_NAMES[part], pct])
	return "、".join(parts) if not parts.is_empty() else "完好"

## UI：伤口条目文本
static func injuries_text(p) -> String:
	var lines: Array = []
	for inj in p.injuries:
		var line := "%s%s" % [PART_NAMES.get(str(inj.part), str(inj.part)),
			KIND_NAMES.get(str(inj.kind), "外伤")]
		if int(inj.get("band", 0)) > 0:
			line += "(已包扎)"
		elif float(inj.get("bleed", 0.0)) > 0.0:
			line += "(流血中)"
		if float(inj.get("inf", 0.0)) > 0.0:
			line += "·感染%d%%" % int(float(inj.inf) * 100.0)
		lines.append(line)
	return "；".join(lines)

## UI：疾病文本
static func diseases_text(p) -> String:
	var names: Array = []
	for name in p.diseases:
		names.append(str(DISEASE_NAMES.get(str(name), str(name))))
	return "、".join(names)

# ---------------------------------------------------------------- 服装与护甲
## 槽位当前装备的物品 id（"" = 未装备）
static func slot_item(p, slot: String) -> String:
	if slot == "head":
		return str(p.head_item)
	return str(p.body_item)

## 防雨系数（0..1）：身体装备的 rain 字段（亚麻工装 0.5 / 熟皮外衣 0.7）
static func rain_protection(p) -> float:
	var iid: String = slot_item(p, "body")
	if iid == "" or not Defs.ITEMS.has(iid):
		return 0.0
	return clampf(float(Defs.ITEMS[iid].get("rain", 0.0)), 0.0, 1.0)

## 保暖系数（0..1）：身体与头部装备的 warmth 之和（皮衣/铁甲更暖，布料次之）
static func warmth(p) -> float:
	var total := 0.0
	for slot in ["body", "head"]:
		var iid: String = slot_item(p, slot)
		if iid == "" or not Defs.ITEMS.has(iid):
			continue
		total += clampf(float(Defs.ITEMS[iid].get("warmth", 0.0)), 0.0, 1.0)
	return clampf(total, 0.0, 1.0)

## 某格是否是「室内」（封闭房间）：用于判断雨天/寒冷是否需要防护
static func is_sheltered(w, p) -> bool:
	if w == null or p == null:
		return false
	var room: Dictionary = w.room_at(p.cell, 48)
	return bool(room.get("enclosed", false))

## 装备评分（各类伤害减免之和，用于比较优劣）
static func armor_score(item_id: String) -> float:
	var d: Dictionary = Defs.ITEMS.get(str(item_id), {})
	var total := 0.0
	for k in d.get("armor", {}):
		total += float(d.armor[k])
	return total

## 护甲表只有 slash/pierce/blunt/bite/burn 五类；
## 枪伤与箭伤在物理上都属于穿刺，必须先归一化再查表（P1-02）。
static func armor_kind(kind: String) -> String:
	match str(kind):
		"gunshot", "arrow", "pierce":
			return "pierce"
		"slash":
			return "slash"
		"bite":
			return "bite"
		"burn":
			return "burn"
	return "blunt"

## 某类伤害的护甲减免比例（身体+头部叠加，封顶 75%）
static func armor_value(p, kind: String) -> float:
	var total := 0.0
	var key: String = armor_kind(kind)
	for slot in ["body", "head"]:
		var iid: String = slot_item(p, slot)
		if iid == "" or not Defs.ITEMS.has(iid):
			continue
		var armor: Dictionary = Defs.ITEMS[iid].get("armor", {})
		total += float(armor.get(key, armor.get("blunt", 0.0) * 0.5))
	return clampf(total, 0.0, 0.75)

## 应用护甲减伤后的实际伤害
static func reduce_damage(p, dmg: float, kind: String) -> float:
	return maxf(1.0, dmg * (1.0 - armor_value(p, kind)))

## 受击磨损装备：返回本击损坏的装备 [{slot, item}]
static func wear_gear(p, dmg: float) -> Array:
	var broken: Array = []
	for slot in ["body", "head"]:
		var iid: String = slot_item(p, slot)
		if iid == "" or not Defs.ITEMS.has(iid):
			continue
		var dur: float = float(p.gear_dur.get(slot, 0.0)) - dmg * 0.5
		if dur <= 0.0:
			broken.append({"slot": slot, "item": iid})
			if slot == "body":
				p.body_item = ""
			else:
				p.head_item = ""
			p.gear_dur[slot] = 0.0
		else:
			p.gear_dur[slot] = dur
	return broken

## UI：装备摘要
static func outfit_text(p) -> String:
	var parts: Array = []
	for slot in ["body", "head"]:
		var iid: String = slot_item(p, slot)
		if iid == "" or not Defs.ITEMS.has(iid):
			continue
		var d: Dictionary = Defs.ITEMS[iid]
		var max_dur: float = float(d.get("dur", 1.0))
		var cur: float = float(p.gear_dur.get(slot, max_dur))
		parts.append("%s（%d/%d）" % [str(d.get("name", iid)), int(cur), int(max_dur)])
	for part in p.prosthetics:
		parts.append("%s：%s" % [PART_NAMES.get(str(part), str(part)),
			prosthetic_name(str(p.prosthetics[part]))])
	return "、".join(parts) if not parts.is_empty() else "无（赤膊上阵）"

## 装备一件护甲（槽位由物品定义决定），返回实际装备的槽位（失败返回 ""）
static func equip_gear(p, item_id: String) -> String:
	if not Defs.ITEMS.has(item_id):
		return ""
	var slot: String = str(Defs.ITEMS[item_id].get("slot", ""))
	if slot != "body" and slot != "head":
		return ""
	if slot == "body":
		p.body_item = item_id
	else:
		p.head_item = item_id
	p.gear_dur[slot] = float(Defs.ITEMS[item_id].get("dur", 1.0))
	return slot

## 存档序列化（数组/字典，JSON 安全）
static func to_dict(p) -> Dictionary:
	ensure(p)
	return {
		"parts": p.health_parts.duplicate(),
		"inj": p.injuries.duplicate(true),
		"dis": p.diseases.duplicate(true),
		"imm": float(p.immunity),
	}

static func from_dict(p, d: Dictionary) -> void:
	init(p)
	if d.has("parts") and typeof(d.parts) == TYPE_DICTIONARY:
		for part in PARTS:
			if d.parts.has(part):
				p.health_parts[part] = float(d.parts[part])
	if d.has("inj") and typeof(d.inj) == TYPE_ARRAY:
		p.injuries = (d.inj as Array).duplicate(true)
	if d.has("dis") and typeof(d.dis) == TYPE_DICTIONARY:
		p.diseases = (d.dis as Dictionary).duplicate(true)
	p.immunity = float(d.get("imm", 0.0))
