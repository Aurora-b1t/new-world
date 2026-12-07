extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 人物随机生成（殖民者与袭击者）。

const PawnC := preload("res://scripts/sim/pawn.gd")
const Health := preload("res://scripts/sim/health.gd")

## 标准作息：22:00-05:59 睡眠，06-07 自由，08-17 工作，18-21 娱乐
static func standard_schedule() -> Array:
	var out: Array = []
	for h in 24:
		if h >= 22 or h < 6:
			out.append(3)
		elif h < 8:
			out.append(0)
		elif h < 18:
			out.append(1)
		else:
			out.append(2)
	return out

## 作息模板：标准 / 全工作 / 夜班 / 自由
static func preset_schedule(name: String) -> Array:
	var out: Array = []
	for h in 24:
		match name:
			"all_work":
				out.append(1)
			"night":
				out.append(3 if (h >= 8 and h < 16) else 1)
			"free":
				out.append(0)
			_:
				if h >= 22 or h < 6:
					out.append(3)
				elif h < 8:
					out.append(0)
				elif h < 18:
					out.append(1)
				else:
					out.append(2)
	return out

static func gen_data(rng: RandomNumberGenerator, governor := false) -> Dictionary:
	var gender := "m" if rng.randf() < 0.6 else "f"
	var given: String
	if gender == "m":
		given = Defs.MALE_NAMES[rng.randi_range(0, Defs.MALE_NAMES.size() - 1)]
	else:
		given = Defs.FEMALE_NAMES[rng.randi_range(0, Defs.FEMALE_NAMES.size() - 1)]
	var surname: String = Defs.SURNAMES[rng.randi_range(0, Defs.SURNAMES.size() - 1)]
	var title := ""
	if not governor:
		if gender == "f":
			title = Defs.FEMALE_TITLES[rng.randi_range(0, Defs.FEMALE_TITLES.size() - 1)]
		else:
			title = Defs.TITLES[rng.randi_range(0, Defs.TITLES.size() - 1)]
	var age := rng.randi_range(35, 55) if governor else rng.randi_range(19, 52)
	var skills := {}
	var buff: String = Defs.SKILLS[rng.randi_range(0, Defs.SKILLS.size() - 1)]
	for s in Defs.SKILLS:
		skills[s] = rng.randi_range(1, 5)
	skills[buff] = rng.randi_range(6, 9)
	if governor:
		skills["melee"] = mini(10, int(skills["melee"]) + 1)
		skills["shooting"] = mini(10, int(skills["shooting"]) + 1)
	# 文职出身的人博学更好（保证研究有人能干）
	if title in ["随军教士", "医师", "译者", "护士", "织工", "侍从"]:
		skills["intellect"] = maxi(int(skills["intellect"]), 5)
	var traits: Array = []
	var tn := 0
	if rng.randf() < 0.62:
		tn = 1
	if rng.randf() < 0.15:
		tn = 2
	var pool: Array = Defs.TRAITS.keys()
	for i in tn:
		var tr: String = pool[rng.randi_range(0, pool.size() - 1)]
		if not traits.has(tr):
			traits.append(tr)
	return {
		"nm": given + "·" + surname, "gd": gender, "ag": age, "ti": title,
		"gv": governor, "sk": skills, "tr": traits,
	}

static func from_data(data: Dictionary, faction: int, w, cell: Vector2i):
	var p = PawnC.new()
	p.setup_pawn(w.new_id(), faction, cell)
	p.pname = data.nm
	p.gender = data.get("gd", "m")
	p.age = int(data.get("ag", 30))
	p.title = data.get("ti", "")
	p.governor = bool(data.get("gv", false))
	p.skills = data.get("sk", {}).duplicate()
	p.traits = data.get("tr", []).duplicate()
	p.max_hp = 125.0 if p.has_trait("tough") else 100.0
	p.hp = p.max_hp
	p.hunger = w.rng.randf_range(55.0, 80.0)
	p.sleep = w.rng.randf_range(55.0, 85.0)
	p.social = w.rng.randf_range(50.0, 85.0)
	p.fun = w.rng.randf_range(50.0, 85.0)
	for work in Defs.WORKS:
		p.priorities[work] = 2
	p.mood = w.rng.randf_range(55.0, 70.0)
	p.schedule = standard_schedule()
	return p

static func gen_trader(rng: RandomNumberGenerator, w, cell: Vector2i):
	var p = PawnC.new()
	p.setup_pawn(w.new_id(), 2, cell)
	p.pname = TRADER_NAME(rng.randi_range(0, 5))
	p.title = "部落商人"
	p.age = rng.randi_range(25, 50)
	for s in Defs.SKILLS:
		p.skills[s] = rng.randi_range(1, 4)
	p.max_hp = 90.0
	p.hp = 90.0
	p.hunger = 100.0
	p.sleep = 100.0
	for work in Defs.WORKS:
		p.priorities[work] = 4
	p.schedule = preset_schedule("free")
	return p

static func TRADER_NAME(idx: int) -> String:
	var names := ["特卡索罗", "伊兹卡尔", "诺奇利", "特佩托尔", "夸乌特莫克", "奇马拉"]
	return names[idx % names.size()]

static func gen_raider(rng: RandomNumberGenerator, w, cell: Vector2i, idx: int, role := ""):
	var p = PawnC.new()
	p.setup_pawn(w.new_id(), 1, cell)
	p.pname = RAIDER_NAME(rng, idx)
	p.title = "部落袭击者"
	p.age = rng.randi_range(18, 45)
	for s in Defs.SKILLS:
		p.skills[s] = rng.randi_range(0, 4)
	p.max_hp = 80.0
	p.hp = 80.0
	p.hunger = 100.0
	p.sleep = 100.0
	p.weapon = "blowpipe" if rng.randf() < 0.3 else "club"
	# 兵种分化：蛮兵（近战耐打）/ 吹箭伏击手（游走远程）/ 纵火工兵（拆墙放火）/ 西班牙逃兵（火枪+护甲）
	var r: String = role
	if r == "":
		var roll := rng.randf()
		if roll < 0.45:
			r = "brute"
		elif roll < 0.75:
			r = "dart"
		else:
			r = "burner"
	p.ai_role = r
	match r:
		"brute":
			p.title = "部落战士"
			p.weapon = "club"
			p.max_hp = 105.0
			p.hp = 105.0
			p.skills["melee"] = rng.randi_range(4, 6)
		"dart":
			p.title = "吹箭伏击手"
			p.weapon = "blowpipe"
			p.max_hp = 75.0
			p.hp = 75.0
			p.skills["shooting"] = rng.randi_range(4, 6)
		"burner":
			p.title = "纵火工兵"
			p.weapon = "club"
			p.max_hp = 90.0
			p.hp = 90.0
		"deserter":
			p.title = "西班牙逃兵"
			p.weapon = "arquebus" if rng.randf() < 0.6 else "sword"
			p.max_hp = 115.0
			p.hp = 115.0
			p.skills["shooting"] = rng.randi_range(4, 6)
			p.skills["melee"] = rng.randi_range(4, 6)
			Health.equip_gear(p, "leather_coat")
			if rng.randf() < 0.4:
				Health.equip_gear(p, "morion")
	for work in Defs.WORKS:
		p.priorities[work] = 4
	p.schedule = preset_schedule("all_work")
	return p

static func RAIDER_NAME(rng: RandomNumberGenerator, idx: int) -> String:
	var names := ["库鲁阿", "塔波卡", "亚雅奇", "莫罗科", "纳伊拉", "特奥亚", "库瓦坎", "奇马尔",
		"奥梅托奇", "赞特尔", "伊策利", "亚瓦特尔"]
	return names[idx % names.size()]

static func from_dict(d: Dictionary):
	var p = PawnC.new()
	p.setup_pawn(int(d.id), int(d.get("fc", 0)), Vector2i(int(d.cell[0]), int(d.cell[1])))
	p.pname = d.get("nm", "")
	p.gender = d.get("gd", "m")
	p.age = int(d.get("ag", 30))
	p.title = d.get("ti", "")
	p.governor = bool(d.get("gv", false))
	p.skills = d.get("sk", {}).duplicate()
	p.traits = d.get("tr", []).duplicate()
	p.max_hp = float(d.get("mx", 100.0))
	p.hp = float(d.get("hp", p.max_hp))
	p.hunger = float(d.get("hu", 100.0))
	p.sleep = float(d.get("sl", 100.0))
	p.social = float(d.get("so", 70.0))
	p.fun = float(d.get("fn", 70.0))
	if d.has("rl"):
		for pid in d.rl:
			p.rels[int(pid)] = float(d.rl[pid])
	p.partner = int(d.get("pt", 0))
	p.mentor_id = int(d.get("mn", 0))
	p.apprentice_id = int(d.get("ap", 0))
	p.weapon = d.get("wp", "")
	if d.has("ca"):
		p.carried = d.ca
	p.drafted = bool(d.get("dr", false))
	p.sleeping = bool(d.get("sg", false))
	p.downed = bool(d.get("dn", false))
	p.bed_id = int(d.get("bd", 0))
	p.table_id = int(d.get("tb", 0))
	p.priorities = d.get("pri", {}).duplicate()
	p.mood = float(d.get("md", 60.0))
	p.breaking = bool(d.get("bk", false))
	p.break_until = int(d.get("bk2", 0))
	p.carrying_pawn = int(d.get("cp", 0))
	p.tended_until = int(d.get("td", 0))
	p.leave_at = int(d.get("la", 0))
	p.leaving = bool(d.get("lv", false))
	if d.has("oc") and (d.oc as Array).size() >= 2:
		p.order_cell = Vector2i(int(d.oc[0]), int(d.oc[1]))
	if d.has("sch"):
		var raw = d.sch
		if typeof(raw) == TYPE_STRING:
			p.schedule = PawnC.SCHED_PARSE(str(raw), standard_schedule())
		elif typeof(raw) == TYPE_ARRAY and (raw as Array).size() == 24:
			p.schedule = (raw as Array).duplicate()
	if p.schedule.size() != 24:
		p.schedule = standard_schedule()
	# 健康系统（旧档无字段时初始化完好部位）
	if d.has("hp2") and typeof(d.hp2) == TYPE_DICTIONARY:
		Health.from_dict(p, d.hp2)
	else:
		Health.init(p)
	# 服装/护甲
	p.body_item = str(d.get("body", ""))
	p.head_item = str(d.get("head", ""))
	if d.has("gdur") and typeof(d.gdur) == TYPE_DICTIONARY:
		p.gear_dur = (d.gdur as Dictionary).duplicate()
	if d.has("pros") and typeof(d.pros) == TYPE_DICTIONARY:
		p.prosthetics = (d.pros as Dictionary).duplicate()
	p.ai_role = str(d.get("role", ""))
	p.faction_id = str(d.get("fid", ""))
	if d.has("offers") and typeof(d.offers) == TYPE_ARRAY:
		p.trade_offers = (d.offers as Array).duplicate(true)
	if d.has("wk"):
		for k in d.wk:
			p.set_meta(str(k), int(d.wk[k]))
	if d.has("mb"):
		p.mood_buffs = d.mb.duplicate(true)
	if d.has("pos"):
		p.pos = Vector2(float(d.pos[0]), float(d.pos[1]))
		p.rpos = p.pos
	return p
