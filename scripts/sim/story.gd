extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 内陆黄金帝国剧情链（Phase 6）：三幕主线，全部走「分支抉择」系统推进。
##   envoy   使节到访  —— 接触帝国后第 3 天起
##   tribute 朝贡要求  —— 使节落幕且关系 ≥20，第 6 天起
##   legion  军团试探  —— 关系 ≤-20 或拒绝朝贡后
## 每幕只触发一次；结果写入 w.story.done，随存档与增量同步。
## 玩家一天内没有选择时按「稳妥方案」自动结算，避免剧情卡死。

const Factions := preload("res://scripts/sim/factions.gd")
const Director := preload("res://scripts/sim/director.gd")

const BEATS := ["envoy", "tribute", "legion"]

static func ensure(w) -> void:
	if typeof(w.story) != TYPE_DICTIONARY:
		w.story = {}
	if typeof(w.story.get("done", null)) != TYPE_DICTIONARY:
		w.story["done"] = {}
	if not w.story.has("choice_beat"):
		w.story["choice_beat"] = ""
	if not w.story.has("choice_id"):
		w.story["choice_id"] = 0
	if not w.story.has("choice_deadline"):
		w.story["choice_deadline"] = 0
	if not w.story.has("ended"):
		w.story["ended"] = false

static func done(w, beat: String) -> bool:
	ensure(w)
	return bool((w.story.done as Dictionary).get(beat, false))

static func rel(w) -> float:
	return Factions.rel(w, "empire")

## 每日剧情检查（世界慢 tick 每游戏日调用一次）
static func tick(w) -> void:
	ensure(w)
	# ① 有待决的剧情抉择：超过一天按稳妥方案自动结算
	if str(w.story.get("choice_beat", "")) != "":
		if int(w.t) < int(w.story.get("choice_deadline", 0)):
			return
		var beat := str(w.story.choice_beat)
		var cid := int(w.story.get("choice_id", 0))
		if cid != 0:
			w.drop_choice(cid)
		w.push_event("帝国使节久候无果，自行按惯例处理了这一轮交涉。", "warn", false)
		resolve_choice(w, beat, _default_key(w, beat))
		return
	if bool(w.story.get("ended", false)) or not w.pending_choices.is_empty():
		return
	if not Factions.met(w, "empire"):
		return
	var day_v: int = int(w.day())
	if not done(w, "envoy") and day_v >= 3:
		_push_envoy(w)
		return
	if not done(w, "tribute") and done(w, "envoy") and rel(w) >= 20.0 and day_v >= 6:
		_push_tribute(w)
		return
	if not done(w, "legion") and done(w, "envoy") \
			and (rel(w) <= -20.0 or bool(w.story.get("tribute_refused", false))):
		_push_legion(w)

static func _begin(w, beat: String, cid: int) -> void:
	w.story["choice_beat"] = beat
	w.story["choice_id"] = cid
	w.story["choice_deadline"] = int(w.t) + int(w.DAY_TICKS)

static func _push_envoy(w) -> void:
	var cid = w.push_choice("imperial", "帝国使节",
		"一队内陆帝国的使节带着金饰与羽扇来到营地，要求面见殖民地首领。",
		[{"key": "gift", "text": "以礼相待（赠礼 5 金，关系 +8）"},
		 {"key": "decline", "text": "婉言推辞（不卑不亢，关系 -3）"},
		 {"key": "trade", "text": "主动要求通商（约一半机会谈成）"}],
		{"beat": "envoy"})
	_begin(w, "envoy", cid)

static func _push_tribute(w) -> void:
	var cid = w.push_choice("imperial", "朝贡要求",
		"帝国使者再次登门：黄金帝国的宗主希望殖民地按年纳贡，以示臣服与善意。",
		[{"key": "pay", "text": "纳贡（交出 10 金，关系 +12 并开通帝国商路）"},
		 {"key": "refuse", "text": "拒绝纳贡（关系 -15，帝国可能派军团试探）"}],
		{"beat": "tribute"})
	_begin(w, "tribute", cid)

static func _push_legion(w) -> void:
	var cid = w.push_choice("imperial", "军团的试探",
		"帝国边境军团在密林边缘列阵——他们还没有进攻，只是在试探殖民地的胆量。",
		[{"key": "defend", "text": "据险防守（关系 -5，全队进入戒备）"},
		 {"key": "apologize", "text": "派使节赔礼（交 8 金，关系 +10）"},
		 {"key": "ignore", "text": "置之不理（关系 -8，帝国军团发动袭击）"}],
		{"beat": "legion"})
	_begin(w, "legion", cid)

static func _default_key(w, beat: String) -> String:
	match beat:
		"tribute":
			return "pay" if w.count_item("gold") >= 10 else "refuse"
		"legion":
			return "apologize" if w.count_item("gold") >= 8 else "defend"
		_:
			return "decline"

## 玩家（或超时兜底）做出选择后结算
static func resolve_choice(w, beat: String, key: String) -> void:
	ensure(w)
	if beat == "" or done(w, beat):
		return
	w.story.done[beat] = true
	match beat:
		"envoy":
			_envoy_outcome(w, key)
		"tribute":
			_tribute_outcome(w, key)
		"legion":
			_legion_outcome(w, key)
	w.story["choice_beat"] = ""
	w.story["choice_id"] = 0
	w.story["choice_deadline"] = 0
	if done(w, "envoy") and done(w, "tribute") and done(w, "legion"):
		w.story["ended"] = true
		w.apply_mood_all("帝国的橄榄枝", 3.0, 0.6)
		w.push_event("与黄金帝国的往来暂告一段落——殖民地在旧大陆的史册上留下了名字。", "info")

static func _envoy_outcome(w, key: String) -> void:
	match key:
		"gift":
			if w.count_item("gold") >= 5:
				w.remove_items("gold", 5)
				Factions.add_rel(w, "empire", 8.0, "赠礼使节")
				w.apply_mood_all("使节到访", 4.0, 0.6)
				w.push_event("殖民地以 5 金相赠，帝国使节满意而归（关系 +8）。", "info")
			else:
				Factions.add_rel(w, "empire", 1.0, "使节到访")
				w.push_event("殖民地拿不出像样的礼物，使节略显失望（关系 +1）。", "info", false)
		"trade":
			if w.rng.randf() < 0.5:
				Factions.add_rel(w, "empire", 6.0, "通商使节")
				Director.call_trader(w, "empire")
				w.push_event("通商请求获准——帝国商队循着密林小道赶来了（关系 +6）。", "info")
			else:
				Factions.add_rel(w, "empire", -4.0, "通商被拒")
				w.push_event("帝国使节拒绝了通商请求（关系 -4）。", "warn", false)
		_:
			Factions.add_rel(w, "empire", -3.0, "推辞使节")
			w.push_event("殖民地婉拒了使节的示好（关系 -3）。", "info", false)

static func _tribute_outcome(w, key: String) -> void:
	if key == "pay":
		if w.count_item("gold") >= 10:
			w.remove_items("gold", 10)
			Factions.add_rel(w, "empire", 12.0, "纳贡")
			w.story["tribute_paid"] = true
			w.apply_mood_all("纳贡称臣", -2.0, 0.4)
			w.push_event("殖民地按约纳贡 10 金，帝国开放了边境商路（关系 +12）。", "info")
		else:
			w.story["tribute_refused"] = true
			Factions.add_rel(w, "empire", -15.0, "无贡可纳")
			w.push_event("殖民地拿不出贡金，帝国使者拂袖而去（关系 -15）。", "danger")
	else:
		w.story["tribute_refused"] = true
		Factions.add_rel(w, "empire", -15.0, "拒绝纳贡")
		w.push_event("殖民地拒绝纳贡——帝国边境的军团开始集结（关系 -15）。", "danger")

static func _legion_outcome(w, key: String) -> void:
	match key:
		"defend":
			Factions.add_rel(w, "empire", -5.0, "据险防守")
			w.apply_mood_all("严阵以待", 4.0, 0.6)
			w.push_event("殖民地据险列阵，帝国军团未敢轻动（关系 -5，全队士气高涨）。", "info")
		"apologize":
			if w.count_item("gold") >= 8:
				w.remove_items("gold", 8)
				Factions.add_rel(w, "empire", 10.0, "赔礼使节")
				w.push_event("殖民地派使节赔礼并奉上 8 金，军团撤回边境（关系 +10）。", "info")
			else:
				Factions.add_rel(w, "empire", 2.0, "赔礼使节")
				w.push_event("殖民地只能空手赔礼，军团悻悻撤走（关系 +2）。", "info", false)
		_:
			Factions.add_rel(w, "empire", -8.0, "置之不理")
			Director.spawn_raid(w)
			w.push_event("殖民地无视了军团的警告——帝国的袭击者从密林里涌了出来！", "danger")

## 剧情摘要（UI/调试用）
static func summary(w) -> Array:
	ensure(w)
	var out: Array = []
	var names := {"envoy": "使节到访", "tribute": "朝贡要求", "legion": "军团试探"}
	for b in BEATS:
		if done(w, b):
			out.append("%s：已落幕" % str(names[b]))
		elif str(w.story.get("choice_beat", "")) == b:
			out.append("%s：等待抉择" % str(names[b]))
		else:
			out.append("%s：未发生" % str(names[b]))
	return out
