extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 事件导演：季节轮转、天气、袭击节奏与小事件（幸存者/补给/美洲豹）。
## 两层状态：季节（w.season，旱季/雨季/风暴季）之上叠加天气（w.weather，晴/雨）。

const Factions := preload("res://scripts/sim/factions.gd")
const Health := preload("res://scripts/sim/health.gd")

const RAIDER_NAMES := ["库鲁阿", "塔波卡", "亚雅奇", "莫罗科", "纳伊拉", "特奥亚", "库瓦坎", "奇马尔",
	"奥梅托奇", "赞特尔", "伊策利", "亚瓦特尔"]

static func tick(w) -> void:
	var d: Dictionary = w.director
	if d.is_empty():
		d["raid_at"] = int(w.DAY_TICKS * 1.6)
		d["event_at"] = int(w.DAY_TICKS * 1.0)
		d["last_raid"] = 0
	# 季节推进（旱季→雨季→风暴季→循环）
	if w.t >= int(w.season_until):
		_advance_season(w)
	if w.t >= int(d.get("raid_at", int(w.DAY_TICKS * 1.6))):
		spawn_raid(w)
		var day_f: float = float(w.day())
		var gap := clampf(2.8 - day_f * 0.14, 1.3, 2.8) * float(Defs.SEASONS[w.season].raid_gap)
		var diff2: Dictionary = Defs.DIFFICULTIES.get(w.difficulty, Defs.DIFFICULTIES[1])
		gap *= float(diff2.get("raid_gap", 1.0))
		d.raid_at = w.t + int(w.DAY_TICKS * gap + w.rng.randf_range(-0.3, 0.4) * w.DAY_TICKS)
	# 天气（降雨概率与时长随季节变化）
	if w.weather == "rain" and w.t >= w.weather_until:
		w.weather = "clear"
		w.push_event("雨停了。", "info", false)
	elif w.weather == "clear" and w.rng.randf() < float(Defs.SEASONS[w.season].rain):
		w.weather = "rain"
		var rmin := 0.5
		var rmax := 1.0
		match w.season:
			"dry":
				rmin = 0.3
				rmax = 0.6
			"wet":
				rmin = 0.6
				rmax = 1.2
		w.weather_until = w.t + int(w.DAY_TICKS * w.rng.randf_range(rmin, rmax))
		w.push_event("下起了雨。作物生长加速，但人心有些沉闷。", "info")
	# 旱季野火（晴天才有火情）与风暴季倒树
	if w.hazards:
		var fire_mul: float = float(Defs.BIOMES.get(w.biome, {}).get("fire", 1.0))
		if w.season == "dry" and w.weather == "clear" and w.rng.randf() < 0.008 * fire_mul:
			_wildfire(w)
		if w.season == "storm" and w.rng.randf() < 0.012:
			_storm_fall(w)
		# Phase 6：季节灾害（低概率、可重复，但不会连续刷屏）
		if w.season == "storm" and w.rng.randf() < 0.0035:
			_hurricane(w)
		if w.season == "dry" and w.rng.randf() < 0.0035:
			_locust(w)
		if w.day() >= 5 and w.colonists.size() >= 4 and w.rng.randf() < 0.0012:
			_plague(w)
	if w.t >= int(d.get("event_at", int(w.DAY_TICKS * 1.0))):
		minor_event(w)
		d.event_at = w.t + int(w.DAY_TICKS * w.rng.randf_range(1.4, 2.6))
	var alive: int = w.count_faction(1)
	if int(d.last_raid) > 0 and alive == 0:
		w.push_event("袭击被击退了！", "info")
		w.apply_mood_all("击退了袭击", 8.0, 1.0)
	d.last_raid = alive

## 压力测试 / 长局 soak：关闭袭击但保留其余事件与季节（导演状态初始化完整，避免缺键访问）
static func disable_raids(w) -> void:
	if typeof(w.director) != TYPE_DICTIONARY:
		w.director = {}
	var d: Dictionary = w.director
	d["raid_at"] = 1 << 30
	if not d.has("last_raid"):
		d["last_raid"] = 0
	if not d.has("event_at"):
		d["event_at"] = int(w.t) + int(w.DAY_TICKS)

static func _advance_season(w) -> void:
	var i: int = Defs.SEASON_ORDER.find(w.season)
	if i < 0:
		i = -1
	var next: String = Defs.SEASON_ORDER[(i + 1) % Defs.SEASON_ORDER.size()]
	w.season = next
	w.season_until = w.t + int(w.DAY_TICKS * float(Defs.SEASONS[next].days))
	match next:
		"wet":
			w.push_event("雨季来了。作物生长加速，袭击者也被雨水困在林中。", "info")
		"storm":
			w.push_event("风暴季来了。狂风折木、雷雨交加，袭击者愈发凶猛！", "danger")
		"dry":
			w.push_event("旱季来了。作物生长放缓，注意野外火情，临水灌溉的农田不受影响。", "info")

## 旱季野火：点燃一株距营地 8~25 格的树（火势在 world._tick_fires 中蔓延）
static func _wildfire(w) -> void:
	var trees: Array = []
	for cell_map in w.item_index.values():
		if cell_map.has("_tree"):
			var e = cell_map["_tree"]
			var dist: float = Vector2(e.cell).distance_to(Vector2(w.home))
			if dist > 8.0 and dist < 25.0:
				trees.append(e)
	if trees.is_empty():
		return
	var tr = trees[w.rng.randi_range(0, trees.size() - 1)]
	if w.fires.has(tr.cell):
		return
	w.fires[tr.cell] = int(w.DAY_TICKS * 0.8)
	w.push_event("远处有树木起火，野火正在蔓延！", "danger", false)

## 风暴季倒树：随机一株树被狂风折断，掉落木材
static func _storm_fall(w) -> void:
	var trees: Array = []
	for cell_map in w.item_index.values():
		if cell_map.has("_tree"):
			trees.append(cell_map["_tree"])
	if trees.is_empty():
		return
	var tr = trees[w.rng.randi_range(0, trees.size() - 1)]
	w.push_fx({"k": "hit", "a": tr.pos})
	w.add_item("wood", 6, tr.cell)
	w.remove_entity(tr)
	w.push_event("狂风折断了一株大树。", "info", false)

static func _random_edge(w) -> Vector2i:
	var probe := Vector2i(w.rng.randi_range(4, w.size.x - 5), w.rng.randi_range(4, w.size.y - 5))
	var c: Vector2i = w.nearest_edge_cell(probe)
	if c == Vector2i(-1, -1):
		c = w.find_nearby_passable(Vector2i(2, 2), 8)
	return c

static func _dir_text(w, c: Vector2i) -> String:
	var dx: int = c.x - w.home.x
	var dy: int = c.y - w.home.y
	var xs := "东" if dx > 0 else "西"
	var ys := "南" if dy > 0 else "北"
	if absi(dx) > absi(dy) * 2:
		return xs
	if absi(dy) > absi(dx) * 2:
		return ys
	return ys + xs

## 袭击规模：随天数与殖民地财富增长；风暴季在风暴掩护下更猛
static func _raid_size(w) -> int:
	var day: int = w.day()
	var n: int = clampi(1 + int(day * 0.55) + w.wealth() / 280, 1, 8)
	if w.season == "storm":
		n += int(Defs.SEASONS["storm"].raid_bonus)
	var diff: Dictionary = Defs.DIFFICULTIES.get(w.difficulty, Defs.DIFFICULTIES[1])
	n += int(diff.get("raid_bonus", 0))
	return clampi(n, 1, 12)

static func spawn_raid(w) -> void:
	var n: int = _raid_size(w)
	var base: Vector2i = _random_edge(w)
	if base == Vector2i(-1, -1):
		return
	var fid := Factions.pick_raider_faction(w)
	# P1-08：没有敌对派系时（全部中立/友善），来袭者是无主匪帮，不挂任何派系名
	var raider_name: String = "无主匪帮" if fid == "" else Factions.name_of(fid)
	for i in n:
		var c: Vector2i = w.find_nearby_passable(base + Vector2i(w.rng.randi_range(-2, 2), w.rng.randi_range(-2, 2)), 3)
		if c == Vector2i(-1, -1):
			continue
		# 兵种随殖民地天数升级：早期蛮兵/吹箭手，中期纵火工兵，后期西班牙逃兵
		var day: int = w.day()
		var roll: float = w.rng.randf()
		var role := "brute"
		if day >= 8 and roll < 0.28:
			role = "deserter"
		elif day >= 4 and roll < 0.48:
			role = "burner"
		elif roll < 0.78:
			role = "dart"
		var p = load("res://scripts/sim/pawn_gen.gd").gen_raider(w.rng, w, c, i, role)
		p.faction_id = fid
		if fid == "tribe":
			p.title = "部落劫掠者"
		elif fid == "spanish":
			p.title = "西班牙劫掠者"
		w.adopt_entity(p)
	var suffix: String = "（风暴掩护下，来势汹汹！）" if w.season == "storm" else ""
	# v2.10：与林间部落结盟后，部落斥候会提前来报，全队有所准备
	if Factions.ally(w, "tribe"):
		w.push_event("部落斥候提前来报：袭击者正从%s方逼近！" % _dir_text(w, base), "warn")
		w.apply_mood_all("有备无患", 3.0, 0.5)
	w.push_event("第%d天 %s — %d名%s的袭击者从%s方袭来%s" % [w.day(), w.clock_text(), n,
		raider_name, _dir_text(w, base), suffix], "danger")
	w.apply_mood_all("袭击的恐惧", -8.0, 0.5)

## 海岸残部：失事船队登陆，开启西班牙派系外交
static func _shipwreck(w) -> void:
	Factions.on_shipwreck_contact(w)
	w.push_event("海岸方向漂来一艘破船——是失事船队的西班牙残部。他们带来了火器与旧大陆的消息。", "info")
	var c: Vector2i = w.find_nearby_passable(Vector2i(w.home.x - 5, w.home.y - 5), 4)
	if c != Vector2i(-1, -1):
		w.add_item("iron", 4, c)
		w.add_item("cloth", 2, c)

static func minor_event(w) -> void:
	# v2.9：关系足够好时部落会请托（待决期间不再生成其它小事件）
	if w.pending_choices.is_empty() and Factions.maybe_task(w):
		return
	# v2.9：请托后续回礼（到期后优先于普通小事件）
	if Factions.maybe_followup(w):
		return
	var r: float = w.rng.randf()
	var contact_p: float = float(Defs.BIOMES.get(w.biome, {}).get("contact", 0.18))
	if not Factions.met(w, "spanish") and r < contact_p:
		_shipwreck(w)
		return
	# 部落外交：商人更常到访（挤占遗落补给的份额）
	# P1-08：旧判据 `elif r < 0.54 and not x_diplo` 把 trader_cut=0.54 整段吞掉，
	# 未研究外交前自然商人的概率恒为 0%。改为显式区间：补给 0.34–0.40，商人 0.40–0.50。
	var trader_cut := 0.62 if w.tech_done("x_diplo") else 0.50
	var supply_cut := 0.34 if w.tech_done("x_diplo") else 0.40
	if r < 0.34 and w.colonists.size() < 9:
		_survivor(w)
	elif r < supply_cut:
		_supply(w)
	elif r < trader_cut:
		_trader(w)
	elif r < 0.78:
		_imperial_scout(w)
	elif r < 0.82:
		_herd(w)
	elif r < 0.85:
		_hot_spring(w)
	elif r < 0.88:
		_meteor(w)
	elif r < 0.91:
		_deserter(w)
	elif r < 0.94:
		_jaguar(w)
	elif r < 0.955:
		# v2.8：派系专属事件（有交情的部落/西班牙人优先，否则仍是野兽骚扰）
		_faction_event(w)
	elif r < 0.985:
		_clay_cache(w)
	else:
		_fishing_run(w)

## 派系专属事件（v2.8）：按已接触派系与关系挑选；都不满足时退回豹袭。
## 只在这里掷一次骰子，避免打乱其它事件的区间分布。
static func _faction_event(w) -> void:
	if Factions.met(w, "tribe") and Factions.rel(w, "tribe") >= 20.0:
		_tribe_festival(w)
		return
	if Factions.met(w, "spanish") and Factions.rel(w, "spanish") >= 0.0:
		_spanish_patrol(w)
		return
	_jaguar(w)

## 部落节庆：友好的部落带着食物来访，全队心情与关系提升
static func _tribe_festival(w) -> void:
	Factions.add_rel(w, "tribe", 6.0, "参加部落节庆")
	w.apply_mood_all("部落节庆", 5.0, 0.6)
	var c: Vector2i = w.find_nearby_passable(
		w.home + Vector2i(w.rng.randi_range(-5, 5), w.rng.randi_range(-5, 5)), 4)
	if c != Vector2i(-1, -1):
		w.add_item("berries", w.rng.randi_range(6, 10), c)
		w.add_item("smoked_fish", w.rng.randi_range(2, 4), c)
	w.push_event("部落带着熏鱼与浆果来赴节庆，围着篝火跳了一夜——关系更近了。", "ok")
	# v2.10：节庆不再只是一条日志——殖民者会围到营地旁参加演出
	w.start_ceremony("festival")

## 西班牙巡逻队：旧大陆的军士带来火药与消息，换取地图情报（研究点）
static func _spanish_patrol(w) -> void:
	Factions.add_rel(w, "spanish", 3.0, "接待巡逻队")
	var pts: float = w.rng.randf_range(10.0, 18.0)
	w.add_research_points(pts)
	var c: Vector2i = w.find_nearby_passable(
		w.home + Vector2i(w.rng.randi_range(-6, 6), w.rng.randi_range(-6, 6)), 4)
	if c != Vector2i(-1, -1):
		w.add_item("iron", w.rng.randi_range(2, 4), c)
	w.push_event("西班牙巡逻队路过营地，用铁矿与旧大陆的消息换走了地图抄本（研究点 +%d）。"
		% int(pts), "info")

## 陶罐窖藏（v2.7）：挖出前人埋下的陶罐，附赠一批物资
static func _clay_cache(w) -> void:
	var c: Vector2i = w.find_nearby_passable(
		w.home + Vector2i(w.rng.randi_range(-7, 7), w.rng.randi_range(-7, 7)), 4)
	if c == Vector2i(-1, -1):
		return
	var pool := ["cloth", "iron", "herbs", "gold", "stone"]
	var got: Array = []
	for i in 2:
		var it: String = str(pool[w.rng.randi_range(0, pool.size() - 1)])
		var n: int = w.rng.randi_range(1, 3)
		w.add_item(it, n, c)
		got.append("%s×%d" % [str(Defs.ITEMS[it].name), n])
	w.push_event("挖出一只前人的陶罐，里面有 %s。" % "、".join(got), "info")

## 渔汛（v2.7）：近岸鱼群聚集，顺手捞回一批鲜鱼
static func _fishing_run(w) -> void:
	var c: Vector2i = w.find_nearby_passable(
		w.home + Vector2i(w.rng.randi_range(-6, 6), w.rng.randi_range(-6, 6)), 4)
	if c == Vector2i(-1, -1):
		return
	var n: int = w.rng.randi_range(6, 12)
	w.add_item("fish", n, c)
	w.push_event("近岸鱼群聚集（渔汛），顺手捞回 %d 条鲜鱼。" % n, "info")

## 温泉（v2.4）：众人泡温泉，伤病缓解、心情变好
static func _hot_spring(w) -> void:
	var healed := 0
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p == null or p.dead:
			continue
		if float(p.hp) < float(p.max_hp):
			p.hp = minf(float(p.max_hp), float(p.hp) + 12.0)
			healed += 1
		w.apply_mood_buff(p, "温泉沐浴", 6.0, 1.0)
	w.push_event("营地附近发现了一眼温泉——众人轮流泡了泡，%d 人的伤病轻了些。" % healed, "info")

## 陨石（v2.4）：坠落的石料，省去一趟采石
static func _meteor(w) -> void:
	var c: Vector2i = w.find_nearby_passable(
		w.home + Vector2i(w.rng.randi_range(-8, 8), w.rng.randi_range(-8, 8)), 4)
	if c == Vector2i(-1, -1):
		return
	var n: int = w.rng.randi_range(8, 16)
	w.add_item("stone", n, c)
	w.push_event("一颗陨石砸在林间，留下了 %d 块可用的石料。" % n, "info")

## 逃兵投诚（v2.4）：西班牙逃兵愿意加入；人口已满则留下补给
static func _deserter(w) -> void:
	if w.colonists.size() >= 9:
		_supply(w)
		w.push_event("一名西班牙逃兵在营地外徘徊，见这里人满为患，留下一些口粮便离开了。", "info", false)
		return
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var c: Vector2i = w.find_nearby_passable(Vector2i(w.home.x + 5, w.home.y + 2), 4)
	if c == Vector2i(-1, -1):
		_supply(w)
		return
	var data: Dictionary = gen.gen_data(w.rng)
	w.spawn_colonist(data, c)
	w.apply_mood_all("新人加入", 3.0, 0.5)
	w.push_event("一名西班牙逃兵逃进了营地，愿意留下一起开垦新大陆。", "info")

## 兽群迁徙：补充野外动物（狩猎/驯化的野源）
static func _herd(w) -> void:
	var sp: String = ["deer", "boar", "turkey"][w.rng.randi_range(0, 2)]
	var base: Vector2i = _random_edge(w)
	if base == Vector2i(-1, -1):
		return
	var n: int = 1 + w.rng.randi_range(0, 1)
	var spawned := 0
	for i in n + 1:
		var c: Vector2i = w.find_nearby_passable(base + Vector2i(w.rng.randi_range(-2, 2), w.rng.randi_range(-2, 2)), 3)
		if c == Vector2i(-1, -1):
			continue
		w.spawn_animal(sp, c)
		spawned += 1
	if spawned > 0:
		w.push_event("一群%s从%s方迁徙而来。" % [Defs.ANIMALS[sp].name, _dir_text(w, base)], "info", false)

## 选择来访商队的派系：默认和平部落；与西班牙残部/内陆帝国有交情时也会来访
static func _pick_trader_faction(w) -> String:
	if Factions.met(w, "spanish") and Factions.rel(w, "spanish") >= 10.0 and w.rng.randf() < 0.35:
		return "spanish"
	if Factions.met(w, "empire") and Factions.rel(w, "empire") >= 30.0 and w.rng.randf() < 0.20:
		return "empire"
	return "tribe"

static func _trader(w) -> void:
	call_trader(w, _pick_trader_faction(w))

## 生成一支商队（外交界面「派信使请商队」也走这里）
static func call_trader(w, faction_id := "tribe") -> void:
	var gen = load("res://scripts/sim/pawn_gen.gd")
	for e in w.pawn_list:
		if int(e.faction) == 2:
			return
	var c: Vector2i = w.find_nearby_passable(Vector2i(w.home.x + 6, w.home.y), 5)
	if c == Vector2i(-1, -1):
		return
	var p = gen.gen_trader(w.rng, w, c)
	p.faction_id = faction_id
	p.title = Factions.name_of(faction_id) + "商人"
	p.trade_offers = Factions.trade_offers(w, faction_id, w.rng)
	# 部落外交：盟约之后商人停留两天（默认一天）
	p.leave_at = w.t + w.DAY_TICKS * (2 if w.tech_done("x_diplo") else 1)
	p.order_cell = w.find_nearby_passable(w.home + Vector2i(3, 0), 3)
	if p.order_cell == Vector2i(-1, -1):
		p.order_cell = w.home
	w.adopt_entity(p)
	w.push_event("%s的商队带着货物来到了营地（右键他可进行交易，停留%s）。" % [
		Factions.name_of(faction_id), "两天" if w.tech_done("x_diplo") else "一天"], "info")

static func _imperial_scout(w) -> void:
	Factions.on_imperial_scout(w)
	w.push_event("远处的山脊上掠过一面鹰旗——那是内陆帝国的斥候。传说中的黄金之城，或许真的存在……", "info")
	var c2: Vector2i = w.find_nearby_passable(Vector2i(w.home.x - 7, w.home.y + 4), 5)
	if c2 != Vector2i(-1, -1):
		w.add_item("gold", 3, c2)
	# 研究过制图学：斥候留下更多情报（研究点）
	if w.tech_done("x_map"):
		w.add_research_points(30.0)
		w.push_event("斥候留下了内陆的情报，研究进度 +30。", "info")

static func _survivor(w) -> void:
	var base: Vector2i = _random_edge(w)
	if base == Vector2i(-1, -1):
		return
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var data: Dictionary = gen.gen_data(w.rng)
	var p = gen.from_data(data, 0, w, base)
	w.adopt_entity(p)
	w.colonists.append(p.id)
	w.push_event("幸存者「%s」从密林中走出，加入了殖民地！" % p.display_name(), "info")

static func _supply(w) -> void:
	var ang: float = w.rng.randf() * TAU
	var dist: float = w.rng.randf_range(5.0, 9.0)
	var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(int(cos(ang) * dist), int(sin(ang) * dist)), 4)
	if c == Vector2i(-1, -1):
		return
	w.add_item("meal", 4, c)
	w.add_item("wood", 10, c)
	w.add_item("berries", 8, c)
	if w.rng.randf() < 0.25:
		w.add_item("arquebus", 1, c)
	w.push_event("在营地附近发现了前人遗落的补给。", "info")

static func _jaguar(w) -> void:
	var base: Vector2i = _random_edge(w)
	if base == Vector2i(-1, -1):
		return
	var c: Vector2i = w.find_nearby_passable(base, 4)
	if c == Vector2i(-1, -1):
		return
	w.spawn_animal("jaguar", c)
	w.push_event("一头美洲豹在营地附近出没！", "danger")

# ---------------------------------------------------------------- Phase 6：季节灾害
## 飓风（风暴季）：连根拔起树木、掀翻屋顶、野外的人被飞木砸伤，并伴随暴雨
static func _hurricane(w) -> void:
	var trees: Array = []
	for c in w.block_cell:
		var e = w.entities.get(int(w.block_cell[c]))
		if e != null and str(e.item_id) == "_tree":
			trees.append(e)
	var fallen := 0
	for i in mini(18, trees.size()):
		var idx: int = w.rng.randi_range(0, trees.size() - 1)
		var tr = trees[idx]
		if tr != null and w.entities.has(int(tr.id)):
			w.remove_entity(tr)
			fallen += 1
	# 屋顶与工事受损
	var damaged := 0
	for b in w.bld_list:
		if b.state == "ok" and w.rng.randf() < 0.18:
			b.hp = maxf(1.0, float(b.hp) - w.rng.randf_range(10.0, 30.0))
			w.mark_dirty(int(b.id))
			damaged += 1
	# 野外的人被飞木砸伤（躲在屋里就安全）
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p == null or p.dead:
			continue
		if Health.is_sheltered(w, p):
			continue
		if w.rng.randf() < 0.5:
			Health.apply_hit(w, p, w.rng.randf_range(6.0, 18.0), "blunt", w.rng)
			w.apply_mood_buff(p, "被飓风砸伤", -4.0, 0.5)
	w.weather = "rain"
	w.weather_until = int(w.t) + int(w.DAY_TICKS * 0.8)
	w.push_event("飓风过境：%d 棵树被连根拔起，%d 处建筑受损，野外的人被飞木砸伤！"
		% [fallen, damaged], "danger")

## 蝗灾（旱季）：啃食农田，糟蹋地上的浆果/玉米/木薯
static func _locust(w) -> void:
	var farm_cells: Array = w.farm_zones.keys()
	var eaten := 0
	for i in mini(24, farm_cells.size()):
		if farm_cells.is_empty():
			break
		var c = farm_cells[w.rng.randi_range(0, farm_cells.size() - 1)]
		var z: Dictionary = w.farm_zones.get(c, {})
		if bool(z.get("sown", false)):
			z["g"] = 0.0
			z["sown"] = false
			eaten += 1
	var lost := 0
	for gid in w.ground_item_ids.keys():
		var e = w.entities.get(int(gid))
		if e == null:
			continue
		if str(e.item_id) in ["berries", "corn", "cassava"] and w.rng.randf() < 0.5:
			lost += int(e.count)
			w.remove_entity(e)
	w.push_event("蝗灾肆虐：%d 块农田被啃食，地上 %d 份粮食被糟蹋！" % [eaten, lost], "danger")

## 瘟疫（人口 ≥4、第 5 天起）：随机 1-2 名殖民者染病；卧床休息可减半恶化
static func _plague(w) -> void:
	var cand: Array = []
	for pid in w.colonists:
		var p = w.entities.get(int(pid))
		if p != null and not p.dead and not p.diseases.has("plague"):
			cand.append(p)
	if cand.is_empty():
		return
	var n: int = mini(cand.size(), w.rng.randi_range(1, 2))
	var infected: Array = []
	for i in n:
		var p2 = cand[w.rng.randi_range(0, cand.size() - 1)]
		if p2 == null or infected.has(int(p2.id)):
			continue
		infected.append(int(p2.id))
		Health.add_disease(p2, "plague", 3.0)
		w.apply_mood_buff(p2, "染上瘟疫", -6.0, 1.0)
	w.push_event("瘟疫在营地里蔓延——%d 人高烧不退（药剂与卧床休息可缓解）。"
		% infected.size(), "danger")
