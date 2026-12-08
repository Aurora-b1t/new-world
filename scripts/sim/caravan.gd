extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 世界大地图与武装远征商队（Phase 3）：
##   - 殖民地之外的地图节点（河畔集市/羽蛇圣地/海岸营地/失落遗迹/帝国边境）
##   - 派遣 2-4 名殖民者携带口粮与货物出发，往返需要数日
##   - 抵达结算：贸易战利品、遗迹探索、外交会谈、伏击与伤亡
##   - 远征期间人员离开殖民地（实体暂存于商队字典），归队时带回复物资
## 所有函数以显式 w（SimWorld）参数工作。

const Health := preload("res://scripts/sim/health.gd")
const PawnGen := preload("res://scripts/sim/pawn_gen.gd")
const Factions := preload("res://scripts/sim/factions.gd")

## 地图节点：days = 单程与往返总天数；risk = 基础伏击/事故概率
const DESTS := {
	"market": {
		"name": "河畔集市", "faction": "tribe", "days": 2, "risk": 0.05,
		"desc": "和平部落的季节集市，可用毛皮与食物换草药和陶器。",
		"loot": {"herbs": [4, 8], "meal": [4, 8], "hide": [3, 6], "cloth": [2, 4]},
		"rel": 3.0,
	},
	"serpent": {
		"name": "羽蛇圣地", "faction": "serpent", "days": 3, "risk": 0.25,
		"desc": "羽蛇部族的祭坛山谷，气氛肃杀——关系敌对时极可能遭伏击。",
		"loot": {"blowpipe": [1, 2], "gold": [3, 6], "hide": [4, 8]},
		"rel": 2.0, "hostile_risk": 0.35,
	},
	"spanish": {
		"name": "海岸营地", "faction": "spanish", "days": 4, "risk": 0.15,
		"desc": "失事船队残部的营地，用黄金和烟草能换到欧洲火器与药品。",
		"loot": {"arquebus": [1, 1], "iron": [6, 10], "medicine": [1, 3], "cloth": [3, 6]},
		"rel": 4.0, "meet": true,
	},
	"ruins": {
		"name": "失落遗迹", "faction": "", "days": 5, "risk": 0.35,
		"desc": "密林深处的石城废墟，遍地黄金也遍布陷阱与毒虫。",
		"loot": {"gold": [6, 12], "relic": [1, 2], "herbs": [3, 6]},
		"rel": 0.0, "research": 40.0,
	},
	"empire": {
		"name": "帝国边境", "faction": "empire", "days": 6, "risk": 0.20,
		"desc": "内陆黄金帝国的边境集市，只有与帝国有过接触才能前往。",
		"loot": {"gold": [8, 16], "cloth": [4, 8], "medicine": [2, 4]},
		"rel": 5.0, "need_met": "empire",
	},
}
const DEST_ORDER := ["market", "serpent", "spanish", "ruins", "empire"]
## 每次远征最低口粮（按人数另加）
const FOOD_BASE := 6
const FOOD_PER_MEMBER := 4
const MIN_MEMBERS := 2
const MAX_MEMBERS := 4
## 可自动打包的贸易货物（用于换更多战利品）
const TRADE_GOODS := ["hide", "tobacco", "gold", "cloth", "leather"]

## 驮畜（Phase 5）：已驯化的成年家鹿/野猪随队驮货，每头 +4 件贸易货物容量（最多 4 头）。
static func pack_animals(w) -> int:
	var n := 0
	for a in w.animal_list:
		if bool(a.domestic) and str(a.species) in ["deer", "boar"] \
				and float(a.age) >= float(w.DAY_TICKS) * 2.5:
			n += 1
	return mini(n, 4)

static func ensure(w) -> void:
	if w.caravans == null:
		w.caravans = []
	if w.next_caravan_id == 0:
		w.next_caravan_id = 1

static func dest_of(dest_id: String) -> Dictionary:
	return DESTS.get(dest_id, {})

## 出发：校验人数/口粮/条件，把殖民者从殖民地取下存进商队字典
static func start(w, dest_id: String, member_ids: Array) -> Dictionary:
	ensure(w)
	if not DESTS.has(dest_id):
		return {"ok": false, "msg": "未知的目的地"}
	var d: Dictionary = DESTS[dest_id]
	if d.has("need_met") and not Factions.met(w, str(d.need_met)):
		return {"ok": false, "msg": "尚未与帝国有过接触，无法前往边境集市"}
	var ids: Array = []
	for mid in member_ids:
		var p = w.entities.get(int(mid))
		if p != null and p.etype == "pawn" and int(p.faction) == 0 and not p.dead and not p.downed \
				and not ids.has(int(mid)):
			ids.append(int(mid))
	if ids.size() < MIN_MEMBERS:
		return {"ok": false, "msg": "至少需要 %d 名殖民者" % MIN_MEMBERS}
	if ids.size() > MAX_MEMBERS:
		ids = ids.slice(0, MAX_MEMBERS)
	if w.colonists.size() - ids.size() < 1:
		return {"ok": false, "msg": "殖民地至少要留 1 人看守"}
	# 口粮：优先炖菜/熏肉，其次浆果/玉米等
	# P1-07：口粮必须按「天数」缩放。旧实现只备 6+4n 份，而抵达时按 2*n*days 消耗，
	# 4–6 天的远征（尤其 4 人羽蛇圣地）必然缺粮掉血。
	var days: int = maxi(1, int(d.get("days", 2)))
	var need: int = ids.size() * 2 * days
	var cargo := {}
	for fid in ["meal", "smoked_meat", "smoked_fish", "berries", "corn", "cassava", "fish", "egg"]:
		var take: int = mini(need, w.count_item(fid))
		if take > 0:
			w.remove_items(fid, take)
			cargo[fid] = int(cargo.get(fid, 0)) + take
			need -= take
		if need <= 0:
			break
	if need > 0:
		# 口粮不足：把已取出的还回去并拒绝出发
		for fid in cargo:
			w.add_item(fid, int(cargo[fid]), w.home)
		return {"ok": false, "msg": "口粮不足（%d 人 × %d 天需要 %d 份）" % [
			ids.size(), days, ids.size() * 2 * days]}
	# 自动打包贸易货物（每种最多 4 件，总值不超过 12 + 驮畜容量）
	var pack: int = pack_animals(w)
	var cargo_cap: int = 12 + pack * 4
	var goods_value := 0
	for gid in TRADE_GOODS:
		if goods_value >= cargo_cap:
			break
		var take_g: int = mini(4, w.count_item(gid))
		if take_g <= 0:
			continue
		w.remove_items(gid, take_g)
		cargo[gid] = int(cargo.get(gid, 0)) + take_g
		goods_value += take_g
	# 取下殖民者
	var member_dicts: Array = []
	var governor_left := false
	for mid in ids:
		var p = w.entities.get(int(mid))
		if p == null:
			continue
		if w.governor == p:
			governor_left = true
		w.release_bed(p)
		w.release_table_seat(p)
		w.release_job(p)
		p.job = {}
		var pd: Dictionary = p.to_dict()
		member_dicts.append(pd)
		w.remove_entity(p)
		w.colonists.erase(int(mid))
	# P1-07：总督随队出征后 w.governor 不能悬空指向已移除实体
	if governor_left:
		var new_gov = null
		var gbd := 1 << 30
		for cid in w.colonists:
			var q = w.entities.get(int(cid))
			if q == null or q.dead or q.downed:
				continue
			var dd: int = absi(q.cell.x - w.home.x) + absi(q.cell.y - w.home.y)
			if dd < gbd:
				gbd = dd
				new_gov = q
		w.governor = new_gov
		if new_gov != null:
			new_gov.governor = true
			w.push_event("%s 被临时委任为代理总督。" % new_gov.display_name(), "info", false)
	var cv := {
		"id": int(w.next_caravan_id),
		"dest": dest_id,
		"members": member_dicts,
		"cargo": cargo,
		"depart_t": int(w.t),
		"arrive_t": int(w.t) + int(w.DAY_TICKS * days * 0.5),
		"return_t": int(w.t) + int(w.DAY_TICKS * days),
		"phase": "travel",
		"log": [],
		"pack": pack,
	}
	w.next_caravan_id += 1
	w.caravans.append(cv)
	w.push_event("远征队出发了——%d 人前往「%s」，预计 %d 天后归来。%s" % [
		member_dicts.size(), str(d.name), days,
		"（%d 头驮畜随行，负重 +%d）" % [pack, pack * 4] if pack > 0 else ""], "info")
	return {"ok": true, "msg": "远征队已出发"}

## 慢 tick：抵达结算与归队
static func tick(w) -> void:
	ensure(w)
	if w.caravans.is_empty():
		return
	var done: Array = []
	for cv in w.caravans:
		var ph: String = str(cv.get("phase", "travel"))
		if ph == "travel" and int(w.t) >= int(cv.get("arrive_t", 0)):
			_resolve_arrival(w, cv)
		elif ph == "explore":
			# 遗迹抉择：玩家迟迟未选 → 一天后自动按「谨慎搜刮」结算
			if int(w.t) >= int(cv.get("choice_deadline", 0)):
				resolve_ruins_choice(w, cv, "cautious")
		elif ph == "return" and int(w.t) >= int(cv.get("return_t", 0)):
			_return_home(w, cv)
			done.append(cv)
	for cv in done:
		w.caravans.erase(cv)

## 遗迹分支抉择（Phase 5）：玩家选择后应用结果，再继续常规抵达结算。
##   altar    登上祭坛：55% 古物+黄金+研究点，否则中机关负伤只捡到零星金饰；
##   cautious 谨慎搜刮外围：稳妥的黄金与草药；
##   retreat  立刻撤退：不冒险，也不受伤。
static func resolve_ruins_choice(w, cv, key: String) -> void:
	var cid := int(cv.get("choice_id", 0))
	if cid != 0:
		w.drop_choice(cid)
		cv["choice_id"] = 0
	if bool(cv.get("explored", false)):
		return
	cv["explored"] = true
	var bonus := {}
	var inj := 0.0
	var outcome := ""
	match key:
		"altar":
			if w.rng.randf() < 0.55:
				bonus = {"relic": [1, 2], "gold": [8, 14]}
				w.add_research_points(60.0)
				outcome = "祭坛的暗格里找到了古物与黄金（研究 +60）"
			else:
				bonus = {"gold": [2, 5]}
				inj = w.rng.randf_range(14.0, 26.0)
				outcome = "机关骤然发动，队伍狼狈逃出，只捡到零星金饰"
		"cautious":
			bonus = {"gold": [4, 8], "herbs": [2, 4]}
			outcome = "队伍谨慎搜刮外围，收获稳妥"
		_:
			outcome = "队伍选择不冒险，原路撤出遗迹"
	cv["ruins_outcome"] = outcome
	cv["ruins_bonus"] = bonus
	cv["ruins_injury"] = inj
	if inj > 0.0 and not (cv.members as Array).is_empty():
		var idx: int = w.rng.randi_range(0, (cv.members as Array).size() - 1)
		var md: Dictionary = cv.members[idx]
		md["hp"] = maxf(8.0, float(md.get("hp", 100.0)) - inj)
		cv["ruins_injured"] = str(md.get("nm", ""))
	w.push_event("遗迹探索：" + outcome, "info")
	cv["phase"] = "travel"
	_resolve_arrival(w, cv)

## 抵达结算：贸易/探索/伏击/外交
static func _resolve_arrival(w, cv) -> void:
	# 失落遗迹：先让玩家做一次分支抉择（Phase 5），选完再走常规结算
	if str(cv.get("dest", "")) == "ruins" and not bool(cv.get("explored", false)):
		cv["phase"] = "explore"
		if not bool(cv.get("choice_pushed", false)):
			cv["choice_pushed"] = true
			cv["choice_deadline"] = int(w.t) + int(w.DAY_TICKS)
			cv["choice_id"] = w.push_choice("ruins", "失落遗迹",
				"远征队在石城废墟前停下：祭坛深处隐约有金光，石阶上却留着新鲜血迹。",
				[{"key": "altar", "text": "登上祭坛（高风险，可能带回古物）"},
				 {"key": "cautious", "text": "谨慎搜刮外围（稳妥的黄金与草药）"},
				 {"key": "retreat", "text": "立刻撤退（不冒险）"}],
				{"caravan": int(cv.id)})
		return
	cv["phase"] = "return"
	var d: Dictionary = DESTS.get(str(cv.dest), {})
	var dest_name: String = str(d.get("name", "远方"))
	var members: Array = cv.members
	var n: int = members.size()
	# 口粮消耗：按人数与天数扣减
	var need_food: int = n * 2 * maxi(1, int(d.get("days", 2)))
	var cargo: Dictionary = cv.cargo
	var shortage := false
	for fid in ["meal", "smoked_meat", "smoked_fish", "berries", "corn", "cassava", "fish", "egg"]:
		if need_food <= 0:
			break
		var take: int = mini(need_food, int(cargo.get(fid, 0)))
		cargo[fid] = int(cargo.get(fid, 0)) - take
		if int(cargo[fid]) <= 0:
			cargo.erase(fid)
		need_food -= take
	if need_food > 0:
		shortage = true
	# 风险判定
	var risk: float = float(d.get("risk", 0.1))
	var fid2: String = str(d.get("faction", ""))
	if fid2 != "" and d.has("hostile_risk") and Factions.rel(w, fid2) < -20.0:
		risk += float(d.hostile_risk)
	if shortage:
		risk += 0.15
	var ambushed: bool = w.rng.randf() < risk
	var loot := {}
	var lost := {}
	if ambushed:
		# 伏击：部分货物被抢，随机成员伤亡
		for item in cargo.keys():
			if w.rng.randf() < 0.5:
				lost[item] = int(cargo[item])
				cargo.erase(item)
		var survivors: Array = []
		var casualty := ""
		# P1-07：原判据 `survivors.is_empty()` 让「第一个幸存者出现后其余成员无敌」，
		# 改成一次性标记：整支队伍最多折损一人。
		var lost_one := false
		for pd in members:
			if not lost_one and w.rng.randf() < 0.18:
				casualty = str(pd.get("nm", "一名殖民者"))
				lost_one = true
				continue
			survivors.append(pd)
		if survivors.is_empty() and not members.is_empty():
			survivors.append(members[0])
		members = survivors
		cv["members"] = members
		cv["log"].append("遭遇伏击，%s 罹难" % casualty if casualty != "" else "遭遇伏击，货物被抢走一部分")
		w.push_event("远征队前往「%s」途中遭遇伏击%s！" % [dest_name,
			"：" + casualty + " 罹难" if casualty != "" else "，货物被抢"], "danger")
	else:
		# 正常结算战利品
		var loot_def: Dictionary = d.get("loot", {})
		for item in loot_def:
			if not Defs.ITEMS.has(item):
				continue
			var range_n: Array = loot_def[item]
			var qty: int = w.rng.randi_range(int(range_n[0]), int(range_n[1]))
			loot[item] = int(loot.get(item, 0)) + qty
		# 贸易货物提高收益
		var value_units := 0
		for gid in TRADE_GOODS:
			value_units += int(cargo.get(gid, 0))
		if value_units > 0 and not loot.is_empty():
			var extra_item: String = str(loot.keys()[0])
			loot[extra_item] = int(loot[extra_item]) + int(value_units / 4) + 1
		# 驮畜扩充负重（Phase 5）：每头驮畜额外带回 1 件主战利品
		var pack_n: int = int(cv.get("pack", 0))
		if pack_n > 0 and not loot.is_empty():
			var pk: String = str(loot.keys()[0])
			loot[pk] = int(loot[pk]) + pack_n
		# 遗迹：研究点
		if d.has("research"):
			w.add_research_points(float(d.research))
		# 外交：关系提升并可能首次接触
		if fid2 != "":
			if d.has("meet") and not Factions.met(w, fid2):
				Factions.meet(w, fid2)
				w.push_event("远征队带回了海岸残部的消息——「%s」正式进入外交视野。" % Factions.name_of(fid2), "info")
			Factions.add_rel(w, fid2, float(d.get("rel", 0.0)), "远征队来访")
		cv["log"].append("抵达%s，收获 %d 种物资" % [dest_name, loot.size()])
		w.push_event("远征队抵达「%s」，满载而归。" % dest_name, "info")
	cv["loot"] = loot
	cv["lost"] = lost
	cv["ambushed"] = ambushed
	cv["shortage"] = shortage

## 归队：重建殖民者实体、发放战利品、结算伤病
static func _return_home(w, cv) -> void:
	var d: Dictionary = DESTS.get(str(cv.dest), {})
	var dest_name: String = str(d.get("name", "远方"))
	var members: Array = cv.get("members", [])
	var ambushed: bool = bool(cv.get("ambushed", false))
	var shortage: bool = bool(cv.get("shortage", false))
	var spawn_cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, 2), 4)
	if spawn_cell == Vector2i(-1, -1):
		spawn_cell = w.home
	for pd in members:
		var p = PawnGen.from_dict(pd)
		p.cell = spawn_cell
		p.pos = Vector2(spawn_cell) + Vector2(0.5, 0.5)
		p.rpos = p.pos
		p.path.clear()
		p.job = {}
		p.hp = float(pd.get("hp", p.max_hp))
		w.adopt_entity(p)
		if not w.colonists.has(int(p.id)):
			w.colonists.append(int(p.id))
		# P1-07：总督从远征归来要恢复总督身份
		if bool(pd.get("gv", false)) and w.governor == null:
			w.governor = p
			p.governor = true
		# 伏击/缺粮造成的伤病
		if ambushed:
			Health.apply_hit(w, p, w.rng.randf_range(12.0, 26.0), "slash", w.rng)
		if shortage:
			p.hp = maxf(1.0, float(p.hp) - 15.0)
			w.apply_mood_buff(p, "远征挨饿", -5.0, 1.0)
		if ambushed:
			w.apply_mood_buff(p, "远征遇袭", -6.0, 1.0)
		else:
			w.apply_mood_buff(p, "远征归来", 8.0, 1.0)
	# 战利品入库（含遗迹分支抉择的额外收获）
	var loot: Dictionary = cv.get("loot", {})
	var rb: Dictionary = cv.get("ruins_bonus", {})
	for item in rb:
		var rn: Array = rb[item]
		loot[item] = int(loot.get(item, 0)) + w.rng.randi_range(int(rn[0]), int(rn[1]))
	for item in loot:
		w.add_item(str(item), int(loot[item]), w.home)
	# P1-07：剩余货物（含没吃完的口粮与没换出去的贸易品）必须带回殖民地，
	# 旧实现直接丢弃，玩家会看到「远征一趟物资凭空消失」。
	var cargo_back: Dictionary = cv.get("cargo", {})
	var returned_kinds := 0
	for item in cargo_back:
		if int(cargo_back[item]) <= 0:
			continue
		w.add_item(str(item), int(cargo_back[item]), w.home)
		returned_kinds += 1
	var lost: Dictionary = cv.get("lost", {})
	var ruins_txt: String = ""
	if str(cv.get("ruins_outcome", "")) != "":
		ruins_txt = "（遗迹：" + str(cv.ruins_outcome) + "）"
	w.push_event("远征队从「%s」归来了：带回 %d 种物资%s%s。" % [dest_name, loot.size(),
		"，但遭遇伏击损失部分货物" if bool(cv.get("ambushed", false)) else "", ruins_txt], "info")
	if not lost.is_empty():
		w.apply_mood_all("远征损失", -3.0, 0.5)

## UI：进行中的远征摘要
static func summary(w) -> Array:
	ensure(w)
	var out: Array = []
	for cv in w.caravans:
		var d: Dictionary = DESTS.get(str(cv.dest), {})
		var phase: String = str(cv.get("phase", "travel"))
		var eta: int = int(cv.get("arrive_t", 0)) if phase == "travel" else int(cv.get("return_t", 0))
		out.append({
			"dest": str(d.get("name", "远方")),
			"phase": "前往中" if phase == "travel" else "返程中",
			"members": int(cv.get("members_n", (cv.get("members", []) as Array).size())),
			"days_left": maxi(0, int(ceil(float(eta - int(w.t)) / float(w.DAY_TICKS)))),
		})
	return out

static func to_dict(w) -> Array:
	ensure(w)
	return w.caravans.duplicate(true)

static func from_dict(w, arr: Array) -> void:
	w.caravans = arr.duplicate(true)
	w.next_caravan_id = 1
	for cv in w.caravans:
		w.next_caravan_id = maxi(w.next_caravan_id, int(cv.get("id", 0)) + 1)
