extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 多派系与外交（Phase 3，从虚构的美洲殖民背景出发）：
##   - 林间和平部落（初始中立 +10，擅长草药/食物/毛皮贸易）
##   - 好战羽蛇部族（初始敌对 -60，主力袭击者，可通过放归俘虏/赠礼改善）
##   - 内陆黄金帝国（神秘，初始 0；斥候接触后才可外交）
##   - 海岸西班牙残部（初始 0，提供欧洲火器与金属）
## 关系值范围 -100..100；所有函数以显式 w（SimWorld）参数工作。

const IDS := ["tribe", "serpent", "empire", "spanish"]
const DEFS := {
	"tribe": {
		"name": "林间和平部落", "color": Color(0.45, 0.80, 0.45),
		"desc": "林间的泰诺部族，性情平和，用草药、食物与毛皮做生意。",
		"init": 10.0, "met": true,
	},
	"serpent": {
		"name": "好战羽蛇部族", "color": Color(0.90, 0.42, 0.32),
		"desc": "崇拜羽蛇的战士部族，把外来者视作入侵者，但也敬重勇者与信义。",
		"init": -60.0, "met": true,
	},
	"empire": {
		"name": "内陆黄金帝国", "color": Color(0.92, 0.78, 0.30),
		"desc": "群山之后的黄金帝国，只派出斥候远远观望。传说他们的城市遍地黄金。",
		"init": 0.0, "met": false,
	},
	"spanish": {
		"name": "海岸西班牙残部", "color": Color(0.60, 0.68, 0.85),
		"desc": "失事船队流落海岸的西班牙残部，手里还有火绳枪、铁器与旧大陆的消息。",
		"init": 0.0, "met": false,
	},
}
## 送礼物品 → 每件提升的好感度
const GIFT_VALUE := {
	"wood": 0.10, "stone": 0.10, "meal": 0.45, "smoked_meat": 1.0,
	"hide": 0.30, "tobacco": 0.55, "gold": 1.20, "herbs": 0.35, "medicine": 1.5,
	"chicha": 1.6,
}
const GIFT_ITEMS := ["wood", "meal", "hide", "tobacco", "gold", "chicha"]

# ---------------------------------------------------------------- 初始化与查询
static func init(w) -> void:
	if w.faction_rel == null or w.faction_rel.is_empty():
		w.faction_rel = {}
		for id in IDS:
			w.faction_rel[id] = float(DEFS[id].init)
	if w.factions_met == null or w.factions_met.is_empty():
		w.factions_met = {}
		for id in IDS:
			w.factions_met[id] = bool(DEFS[id].met)

static func ensure(w) -> void:
	if w.faction_rel.is_empty():
		init(w)

static func rel(w, id: String) -> float:
	ensure(w)
	return float(w.faction_rel.get(id, 0.0))

static func name_of(id: String) -> String:
	return str(DEFS.get(id, {}).get("name", id))

static func color_of(id: String) -> Color:
	return DEFS.get(id, {}).get("color", Color(0.8, 0.8, 0.8))

static func met(w, id: String) -> bool:
	ensure(w)
	return bool(w.factions_met.get(id, false))

static func meet(w, id: String) -> void:
	ensure(w)
	w.factions_met[id] = true

static func add_rel(w, id: String, delta: float, reason := "") -> void:
	ensure(w)
	if not w.faction_rel.has(id):
		return
	var old: float = rel(w, id)
	var nv: float = clampf(old + delta, -100.0, 100.0)
	w.faction_rel[id] = nv
	# 跨过关键门槛时播报（避免每笔交易刷屏）
	for thr in [-30.0, 0.0, 30.0, 60.0]:
		if (old < thr and nv >= thr) or (old > thr and nv <= thr):
			var msg := "%s 对殖民地的态度变为「%s」" % [name_of(id), status(nv)]
			if reason != "":
				msg += "（%s）" % reason
			w.push_event(msg, "info")
			break

## 关系 → 文案
static func status(v: float) -> String:
	if v <= -30.0:
		return "敌对"
	if v < 0.0:
		return "冷淡"
	if v < 30.0:
		return "中立"
	if v < 60.0:
		return "友善"
	return "同盟"

static func status_color(v: float) -> Color:
	if v <= -30.0:
		return Color(0.90, 0.38, 0.30)
	if v < 0.0:
		return Color(0.85, 0.62, 0.35)
	if v < 30.0:
		return Color(0.85, 0.82, 0.62)
	if v < 60.0:
		return Color(0.55, 0.85, 0.55)
	return Color(0.45, 0.95, 0.70)

## 0..1 的关系条（-100..100 映射）
static func rel01(v: float) -> float:
	return clampf((v + 100.0) / 200.0, 0.0, 1.0)

# ---------------------------------------------------------------- 袭击与商队
## 挑选本次袭击的派系：羽蛇部族为默认；关系跌破 -30/-40 时其他派系也会加入
static func pick_raider_faction(w) -> String:
	ensure(w)
	var pool: Array = []
	# P1-08：关系升到中立/友善/同盟（≥ -30）的部族必须退出袭击池，
	# 否则玩家花资源把羽蛇部族经营到 +100，照样天天被他们打。
	if rel(w, "serpent") < -30.0:
		pool.append(["serpent", 6])
	if rel(w, "tribe") < -30.0:
		pool.append(["tribe", 3])
	if met(w, "spanish") and rel(w, "spanish") < -40.0:
		pool.append(["spanish", 2])
	if pool.is_empty():
		# 没有敌对派系：返回空串，由调用方按「无主匪帮」处理
		return ""
	var total := 0
	for p in pool:
		total += int(p[1])
	var roll: int = w.rng.randi_range(1, total)
	for p in pool:
		roll -= int(p[1])
		if roll <= 0:
			return str(p[0])
	return str(pool[0][0])

## 商品池：派系专长
const TRADE_POOLS := {
	"tribe": {
		"sell": ["hide", "corn", "cassava", "berries", "herbs", "tobacco", "meal"],
		"want": ["meal", "smoked_meat", "gold", "cloth", "leather", "chicha"],
	},
	"spanish": {
		"sell": ["arquebus", "sword", "iron", "medicine", "cloth", "morion"],
		"want": ["gold", "tobacco", "hide", "meal", "chicha"],
	},
	"empire": {
		"sell": ["gold", "cloth", "medicine", "morion"],
		"want": ["tobacco", "meal", "herbs"],
	},
	"serpent": {
		"sell": ["blowpipe", "hide", "herbs", "gold"],
		"want": ["sword", "arquebus", "tobacco"],
	},
}

## 生成动态货单：4–6 条，按派系专长与关系浮动价格
static func trade_offers(w, faction_id: String, rng: RandomNumberGenerator) -> Array:
	var pool: Dictionary = TRADE_POOLS.get(faction_id, TRADE_POOLS["tribe"])
	var sells: Array = (pool["sell"] as Array).duplicate()
	var wants: Array = (pool["want"] as Array).duplicate()
	sells.shuffle()
	wants.shuffle()
	# 关系越好，卖得越便宜（要价更少）；关系差则抬价
	var friendliness: float = clampf((rel(w, faction_id) + 100.0) / 200.0, 0.0, 1.0)
	var price_mult: float = lerpf(1.6, 0.75, friendliness)
	var out: Array = []
	var n: int = rng.randi_range(4, 6)
	for i in mini(n, sells.size()):
		var sell_id: String = str(sells[i % sells.size()])
		var want_id: String = str(wants[i % wants.size()])
		if sell_id == want_id or not Defs.ITEMS.has(sell_id) or not Defs.ITEMS.has(want_id):
			continue
		var give_n: int = maxi(1, int(roundf(6.0 * price_mult)))
		var get_n: int = rng.randi_range(2, 6)
		# 高价货（武器/药品/黄金）减少数量、提高要价
		if str(Defs.ITEMS[sell_id].get("cat", "")) == "weapon" or sell_id in ["gold", "medicine", "morion"]:
			give_n = maxi(2, int(roundf(give_n * 1.5)))
			get_n = 1
		out.append({"give": want_id, "give_n": give_n, "get": sell_id, "get_n": get_n})
	return out

## 是否可以派信使请商队（关系 ≥25，且研究「部落外交」）
static func can_call_trader(w, id: String) -> bool:
	ensure(w)
	return rel(w, id) >= 25.0 and w.tech_done("x_diplo")

# ---------------------------------------------------------------- 派系任务（v2.9）
## 派系任务（v2.9 部落请托；v2.10 追加第二阶段「部落盟约」与「西班牙军需官」专属任务）。
## 入口：西班牙专属任务优先，其次部落（满足条件时发盟约，否则仍是请托）。
## 返回 true 表示本次已推送待决事件（调用方应跳过其它小事件）。
static func maybe_task(w) -> bool:
	ensure(w)
	if not w.pending_choices.is_empty():
		return false
	if _maybe_spanish_task(w):
		return true
	if not met(w, "tribe") or rel(w, "tribe") < 35.0:
		return false
	var cd: int = int(w.DAY_TICKS) * 8
	if w.t - int(w.stats.get("faction_task_at", -cd)) < cd:
		return false
	w.stats["faction_task_at"] = int(w.t)
	if pact_ready(w):
		# v2.10 第二阶段：两次请托之后，部族长老登门谈盟约
		w.push_choice("faction_task", "部落盟约",
			"部族长老亲自登门：两次援手让他们把殖民地当成了自己人——是时候谈一纸盟约了。",
			[
				{"key": "feast", "text": "设盟约宴（炖菜×8，有玉米酒再添 2 份；关系 +15，全队心情 +6）"},
				{"key": "defense", "text": "派两人协防（关系 +10，护送者擦伤）"},
				{"key": "refuse", "text": "婉言谢绝（关系 -4）"},
			], {"fid": "tribe", "task": "pact"})
	else:
		w.push_choice("faction_task", "部落请托",
			"友好的部落派人来求助：他们愿意用交情换一次援手。",
			[
				{"key": "grain", "text": "送 5 份口粮（关系 +8，全队心情 +2）"},
				{"key": "escort", "text": "派两人护送（关系 +12，护送者擦伤）"},
				{"key": "refuse", "text": "婉言拒绝（关系 -4）"},
			], {"fid": "tribe", "task": "help"})
	return true

## 西班牙专属任务（v2.10）：已接触且关系 ≥15 时每 10 天最多一次，三选一（铁矿/海图/谢绝）。
static func _maybe_spanish_task(w) -> bool:
	if not met(w, "spanish") or rel(w, "spanish") < 15.0:
		return false
	var cd: int = int(w.DAY_TICKS) * 10
	if w.t - int(w.stats.get("spanish_task_at", -cd)) < cd:
		return false
	w.stats["spanish_task_at"] = int(w.t)
	w.push_choice("faction_task", "西班牙军需官",
		"海岸残部的军需官登门：他们想用军火换殖民地的铁矿与海图。",
		[
			{"key": "iron", "text": "交付 6 份铁矿石（关系 +10，回赠火绳枪 1 支）"},
			{"key": "charts", "text": "誊绘海图（需研究「制图学」；关系 +8，研究点 +30）"},
			{"key": "refuse", "text": "婉言谢绝（关系 -4）"},
		], {"fid": "spanish", "task": "spanish"})
	return true

## 是否已与某派系结盟（v2.10 部落盟约；状态写在 w.stats，随存档与增量同步）
static func ally(w, id: String) -> bool:
	return bool(w.stats.get("%s_ally" % id, false))

## 部落任务阶段：0=尚未完成请托；1=已完成请托；2=已缔结盟约
static func tribe_stage(w) -> int:
	if ally(w, "tribe"):
		return 2
	return 1 if int(w.stats.get("tribe_task_done", 0)) >= 1 else 0

## 第二阶段「盟约」是否可发起：至少完成两次请托、关系 ≥60 且尚未结盟
static func pact_ready(w) -> bool:
	return not ally(w, "tribe") and int(w.stats.get("tribe_task_done", 0)) >= 2 \
		and rel(w, "tribe") >= 60.0

## 结算派系任务（world_ops 的 choose 分支调用）：按 ctx.task 分派
static func resolve_task(w, ctx: Dictionary, key: String) -> void:
	ensure(w)
	var fid := str(ctx.get("fid", "tribe"))
	match str(ctx.get("task", "help")):
		"pact":
			_resolve_pact(w, fid, key)
		"spanish":
			_resolve_spanish(w, fid, key)
		_:
			_resolve_help(w, fid, key)

## 部落请托（第一阶段）：送粮/护送成功后计入完成次数，为盟约铺路
static func _resolve_help(w, fid: String, key: String) -> void:
	match key:
		"grain":
			if w.count_item("meal") >= 5:
				w.remove_items("meal", 5)
				add_rel(w, fid, 8.0, "援助部落")
				w.apply_mood_all("援助部落", 2.0, 0.5)
				w.stats["tribe_gift_at"] = int(w.t) + int(w.DAY_TICKS) * 2
				w.stats["tribe_task_done"] = int(w.stats.get("tribe_task_done", 0)) + 1
				w.push_event("送出的 5 份口粮让部落度过荒月，交情更深了。", "ok")
			else:
				add_rel(w, fid, -2.0, "援助落空")
				w.push_event("仓里凑不出 5 份炖菜，部落失望而归。", "warn")
		"escort":
			var guards: Array = _able_colonists(w)
			if guards.size() >= 2:
				for i in 2:
					var g = guards[i]
					g.hp = maxf(10.0, float(g.hp) - 8.0)
					w.mark_dirty(int(g.id))
				add_rel(w, fid, 12.0, "护送部落")
				w.apply_mood_all("护送部落", 3.0, 0.5)
				w.stats["tribe_gift_at"] = int(w.t) + int(w.DAY_TICKS) * 2
				w.stats["tribe_task_done"] = int(w.stats.get("tribe_task_done", 0)) + 1
				w.push_event("两名殖民者护送部落使者穿过雨林，虽有几处擦伤，但结下了过命的交情。", "ok")
			else:
				add_rel(w, fid, -2.0, "人手不足")
				w.push_event("殖民地抽不出两人护送，只能向部落致歉。", "warn")
		"refuse":
			add_rel(w, fid, -4.0, "拒绝请托")
			w.push_event("婉拒了部落的请托，对方虽然理解，交情还是淡了些。", "warn")
		_:
			add_rel(w, fid, -1.0, "敷衍请托")

## 部落盟约（第二阶段）：盟约宴或协防成功后正式结盟，并排定两天后的厚礼
static func _resolve_pact(w, fid: String, key: String) -> void:
	match key:
		"feast":
			if w.count_item("meal") >= 8:
				w.remove_items("meal", 8)
				var rel_gain := 15.0
				var mood_gain := 6.0
				# v2.10 酿造术的玉米酒：盟约宴上有酒，关系与心情更高
				if w.count_item("chicha") >= 2:
					w.remove_items("chicha", 2)
					rel_gain = 18.0
					mood_gain = 10.0
				add_rel(w, fid, rel_gain, "缔结盟约")
				w.apply_mood_all("部落盟约", mood_gain, 1.0)
				_seal_pact(w, fid)
				w.push_event("盟约宴上双方交换信物：殖民地与林间部落正式结盟！", "ok")
			else:
				add_rel(w, fid, -2.0, "盟约宴落空")
				w.push_event("仓里凑不出 8 份炖菜，盟约宴只能作罢。", "warn")
		"defense":
			var guards: Array = _able_colonists(w)
			if guards.size() >= 2:
				for i in 2:
					var g = guards[i]
					g.hp = maxf(10.0, float(g.hp) - 8.0)
					w.mark_dirty(int(g.id))
				add_rel(w, fid, 10.0, "协防部落")
				w.apply_mood_all("协防部落", 3.0, 0.5)
				_seal_pact(w, fid)
				w.push_event("两名殖民者与部落猎手并肩守了两夜，部族长老郑重立下盟约。", "ok")
			else:
				add_rel(w, fid, -2.0, "人手不足")
				w.push_event("殖民地抽不出两人协防，盟约暂时搁置。", "warn")
		"refuse":
			add_rel(w, fid, -4.0, "谢绝盟约")
			w.push_event("婉拒了部落的盟约，长老们有些失望。", "warn")
		_:
			add_rel(w, fid, -1.0, "敷衍盟约")

## 西班牙军需官（专属任务）：铁矿换火绳枪，或用海图换研究点
static func _resolve_spanish(w, fid: String, key: String) -> void:
	match key:
		"iron":
			if w.count_item("iron") >= 6:
				w.remove_items("iron", 6)
				add_rel(w, fid, 10.0, "交付铁矿")
				var c: Vector2i = _gift_cell(w)
				if c != Vector2i(-1, -1):
					w.add_item("arquebus", 1, c)
				w.stats["spanish_gift_at"] = int(w.t) + int(w.DAY_TICKS) * 2
				w.push_event("军需官收下铁矿，回赠了一支火绳枪，并约定日后再来。", "ok")
			else:
				add_rel(w, fid, -2.0, "铁矿不足")
				w.push_event("仓里凑不出 6 份铁矿石，军需官扫兴而归。", "warn")
		"charts":
			if w.tech_done("x_map"):
				add_rel(w, fid, 8.0, "誊绘海图")
				w.add_research_points(30.0)
				w.stats["spanish_gift_at"] = int(w.t) + int(w.DAY_TICKS) * 2
				w.push_event("我们把海岸与内陆的测绘誊给了军需官（研究点 +30）。", "ok")
			else:
				add_rel(w, fid, -2.0, "没有海图")
				w.push_event("我们还没研究「制图学」，拿不出像样的海图。", "warn")
		"refuse":
			add_rel(w, fid, -4.0, "谢绝军需官")
			w.push_event("婉拒了军需官的委托，对方耸耸肩离开了。", "warn")
		_:
			add_rel(w, fid, -1.0, "敷衍军需官")

static func _seal_pact(w, fid: String) -> void:
	w.stats["%s_ally" % fid] = true
	w.stats["%s_pact_at" % fid] = int(w.t) + int(w.DAY_TICKS) * 2

## 还能出力的殖民者（活着且未倒地）
static func _able_colonists(w) -> Array:
	var out: Array = []
	for cid in w.colonists:
		var c = w.entities.get(int(cid))
		if c != null and not c.dead and not c.downed:
			out.append(c)
	return out

## 回礼落点：营地附近的可通行格
static func _gift_cell(w) -> Vector2i:
	return w.find_nearby_passable(
		w.home + Vector2i(w.rng.randi_range(-4, 4), w.rng.randi_range(-4, 4)), 4)

## 排期是否到期（key 不存在或为 0 视为未排期）
static func _due(w, key: String) -> bool:
	var at: int = int(w.stats.get(key, 0))
	return at > 0 and w.t >= at

## 任务后续：送粮/护送成功后两天部落回礼（v2.9）；盟约厚礼与军需官回礼（v2.10）。
## 每次最多消费一个排期；返回 true 表示本轮消费了一个小事件位。
static func maybe_followup(w) -> bool:
	ensure(w)
	if _due(w, "tribe_gift_at"):
		w.stats.erase("tribe_gift_at")
		add_rel(w, "tribe", 3.0, "部落回礼")
		var c: Vector2i = _gift_cell(w)
		if c != Vector2i(-1, -1):
			w.add_item("herbs", w.rng.randi_range(2, 4), c)
			w.add_item("hide", 1, c)
		w.apply_mood_all("部落回礼", 3.0, 0.5)
		w.push_event("部落派人送回礼：草药与兽皮，还有一句「以后有事尽管开口」。", "ok")
		return true
	if _due(w, "tribe_pact_at"):
		w.stats.erase("tribe_pact_at")
		add_rel(w, "tribe", 3.0, "盟约厚礼")
		var c2: Vector2i = _gift_cell(w)
		if c2 != Vector2i(-1, -1):
			w.add_item("gold", 3, c2)
			w.add_item("medicine", 2, c2)
			w.add_item("hide", 3, c2)
		w.apply_mood_all("盟约厚礼", 3.0, 0.5)
		w.push_event("部落按盟约送来厚礼：黄金、药剂与兽皮。", "ok")
		return true
	if _due(w, "spanish_gift_at"):
		w.stats.erase("spanish_gift_at")
		add_rel(w, "spanish", 2.0, "军需官回礼")
		var c3: Vector2i = _gift_cell(w)
		if c3 != Vector2i(-1, -1):
			w.add_item("morion", 1, c3)
			w.add_item("cloth", 2, c3)
		w.push_event("西班牙巡逻队带来军需官的回礼：一顶莫里翁钢盔与两匹布。", "ok")
		return true
	return false

# ---------------------------------------------------------------- 事件联动
static func on_raider_killed(w, faction_id: String) -> void:
	add_rel(w, faction_id, -2.0)

static func on_prisoner_released(w, faction_id: String) -> void:
	add_rel(w, faction_id, 5.0, "放归俘虏")

static func on_prisoner_recruited(w, faction_id: String) -> void:
	add_rel(w, faction_id, -4.0)

static func on_trade(w, faction_id: String, value_units: int) -> void:
	add_rel(w, faction_id, clampf(0.5 + float(value_units) * 0.05, 0.5, 4.0))

static func on_imperial_scout(w) -> void:
	meet(w, "empire")
	add_rel(w, "empire", 3.0, "帝国斥候现身")

static func on_shipwreck_contact(w) -> void:
	meet(w, "spanish")
	add_rel(w, "spanish", 5.0, "与海岸残部接触")

## 存档序列化
static func to_dict(w) -> Dictionary:
	ensure(w)
	return {"rel": w.faction_rel.duplicate(), "met": w.factions_met.duplicate()}

static func from_dict(w, d: Dictionary) -> void:
	if d.has("rel") and typeof(d.rel) == TYPE_DICTIONARY:
		w.faction_rel = (d.rel as Dictionary).duplicate()
	if d.has("met") and typeof(d.met) == TYPE_DICTIONARY:
		w.factions_met = (d.met as Dictionary).duplicate()
	init(w)
	# 补齐旧档缺失派系
	for id in IDS:
		if not w.faction_rel.has(id):
			w.faction_rel[id] = float(DEFS[id].init)
		if not w.factions_met.has(id):
			w.factions_met[id] = bool(DEFS[id].met)
