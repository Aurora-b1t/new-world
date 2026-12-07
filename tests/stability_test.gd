extends SceneTree

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖（静态成员），
## 这里显式给脚本类起常量别名，保证脚本单独运行/被 preload 时也能解析。
const Defs := preload("res://scripts/data/defs.gd")

## Sprint B 验收：多群系 × 多难度 30 游戏日无头挂机稳定性测试。
##   目标：零崩溃、零卡死、零永久失踪/绑架实体、内存与任务表有界。
## 用法：
##   godot --headless --path . -s tests/stability_test.gd -- quick   # CI：12 组合 × 3 天（默认）
##   godot --headless --path . -s tests/stability_test.gd -- full    # 发版前：12 组合 × 30 天
##
## 注意：这是慢速验收（full 约 10 分钟），默认 profile 供发版前与每周回归使用。

const W := preload("res://scripts/sim/world.gd")
const Gen := preload("res://scripts/sim/pawn_gen.gd")
const PA := preload("res://scripts/sim/pawn_ai.gd")

var fails: Array = []
var checks := 0

func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails.append(msg)

func _initialize() -> void:
	await process_frame
	_watchdog()
	var args := OS.get_cmdline_user_args()
	var profile := "quick"
	if args.size() > 0:
		profile = str(args[0])
	var days := 30 if profile == "full" else 3
	var map_size := Vector2i(96, 96) if profile == "full" else Vector2i(64, 64)
	print("=== 稳定性挂机：profile=", profile, " 天数=", days, " 地图=", map_size, " ===")
	var biomes: Array = Defs.BIOME_ORDER
	var t_all := Time.get_ticks_msec()
	for biome in biomes:
		for diff in [0, 1, 2]:
			_run_case(str(biome), int(diff), days, map_size)
	var secs: float = float(Time.get_ticks_msec() - t_all) / 1000.0
	if fails.is_empty():
		print("STABILITY_OK 通过 %d 项检查（%.1fs）" % [checks, secs])
		quit(0)
	else:
		for msg in fails:
			print("STABILITY_FAIL ", msg)
		print("STABILITY_FAIL 共 %d/%d 项失败（%.1fs）" % [fails.size(), checks, secs])
		quit(1)

func _run_case(biome: String, diff: int, days: int, map_size: Vector2i) -> void:
	var w = W.new()
	w.size = map_size
	w.hazards = true  # 真实灾害（野火/倒树/疾病）全部打开
	w.biome = biome
	w.difficulty = diff
	w.generate(7000 + diff * 17 + hash(biome) % 97)
	var rng := RandomNumberGenerator.new()
	rng.seed = 90000 + diff
	var picked: Array = []
	for i in 4:
		picked.append(Gen.gen_data(rng, i == 0))
	for i in picked.size():
		var ang := TAU / float(picked.size()) * float(i)
		var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(int(cos(ang) * 2.5), int(sin(ang) * 2.5)), 3)
		if c == Vector2i(-1, -1):
			c = w.home
		w.spawn_colonist(picked[i], c)
	# 给殖民地一点基础设施，让 30 天里真的有活干、有火要灭、有袭击要打
	var base_cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(2, 1), 3)
	if base_cell != Vector2i(-1, -1):
		w.spawn_building("campfire", w.home, true)
		w.spawn_building("bed", base_cell, true)
	# full（30 日 soak）关闭袭击：无人操作的殖民地无法补充兵员，而袭击规模随天数成长，
	# 会在 5–12 天把人口清零并提前结束，反而测不到季节轮转/繁殖/腐败/历史/内存等长局系统。
	# 战斗与袭击路径由 run_tests / net_test 的专项用例覆盖；quick profile 仍保留袭击。
	if days >= 30:
		load("res://scripts/sim/director.gd").disable_raids(w)
		# full soak 的目标是长局系统性稳定，而不是「无人操作也能打赢饥荒」：
		# 补一份口粮 + 灶台/第二张床 + 一小片木薯田，让殖民地在前 30 天有真实的
		# 生产-消耗-腐败循环，而不是开局第 3 天就饿死。
		w.add_item("meal", 60, w.find_nearby_passable(w.home + Vector2i(1, 1), 3))
		var stove_cell: Vector2i = w.find_nearby_passable(w.home + Vector2i(-3, 1), 3)
		if stove_cell != Vector2i(-1, -1):
			w.spawn_building("stove", stove_cell, true)
		var bed2: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 2), 3)
		if bed2 != Vector2i(-1, -1):
			w.spawn_building("bed", bed2, true)
		for dx in 4:
			for dy in 4:
				var fc: Vector2i = w.home + Vector2i(5 + dx, 3 + dy)
				if w.farm_zones.has(fc) or not w.terrain_passable(fc) or w.block_cell.has(fc):
					continue
				if w.bld_at(fc) != null:
					continue
				w.farm_zones[fc] = {"crop": "cassava", "g": 0.0, "sown": false}
	w.record_history()

	var tag := "%s/d%d" % [biome, diff]
	var total_ticks: int = days * w.DAY_TICKS
	var max_entities: int = w.entities.size()
	var max_jobs: int = 0
	var max_path_fail: int = 0
	var deadlock_reported := false
	var orphan_reported := false
	for i in total_ticks:
		w.tick()
		if i % 600 == 0:
			max_entities = maxi(max_entities, w.entities.size())
			max_jobs = maxi(max_jobs, w.board.jobs.size())
			max_path_fail = maxi(max_path_fail, w.path_fail.size())
			# 索引一致性：实体表与分类索引必须同步（否则渲染/寻路会出现幽灵）
			if not orphan_reported and w.indexed_count != w.entities.size():
				orphan_reported = true
				_check(false, "%s 实体索引不一致（indexed=%d entities=%d，t=%d）" % [
					tag, w.indexed_count, w.entities.size(), w.t])
		# 搬运中的倒地者必须真实存在且仍倒地（P0-13）
		if not deadlock_reported and i % 300 == 0:
			for pid in w.colonists:
				var p = w.entities.get(int(pid))
				if p == null or p.dead:
					continue
				if int(p.carrying_pawn) != 0:
					var tp = w.entities.get(int(p.carrying_pawn))
					if tp == null or bool(tp.dead):
						deadlock_reported = true
						_check(false, "%s 出现悬空 carrying_pawn（%d，t=%d）" % [tag, int(p.carrying_pawn), w.t])
						break
		if w.over and days < 30:
			break
	var days_survived: int = w.day()
	_check(w.entities.size() < 20000, "%s 实体数量失控（%d）" % [tag, w.entities.size()])
	_check(max_jobs < 400, "%s 任务表失控（峰值 %d）" % [tag, max_jobs])
	_check(max_path_fail < 8000, "%s 寻路失败缓存失控（峰值 %d）" % [tag, max_path_fail])
	_check(w.events_log.size() <= 200, "%s 事件日志无界（%d）" % [tag, w.events_log.size()])
	_check(w.indexed_count == w.entities.size(), "%s 结束时索引仍不一致（indexed=%d entities=%d）" % [
		tag, w.indexed_count, w.entities.size()])
	# 30 日 soak 必须真的跑满 30 天（即使中途殖民地陷落也继续推进世界，验证长局系统不炸）
	if days >= 30:
		_check(w.t >= total_ticks, "%s 30 日 soak 未跑满（t=%d，期望 %d）" % [tag, w.t, total_ticks])
	# 存档往返后仍可继续跑（长局存档兼容）
	var w2 = W.from_dict(w.to_dict())
	_check(w2 != null and w2.entities.size() == w.entities.size(), "%s 长局存档往返失败" % tag)
	if w2 != null and not w2.over:
		var t0: int = int(w2.t)
		for i in 300:
			w2.tick()
		_check(int(w2.t) == t0 + 300, "%s 读档后无法继续推进" % tag)
	print("  [%s] 存活 %d 天 ｜ 峰值实体 %d ｜ 峰值任务 %d ｜ 终局人口 %d" % [
		tag, days_survived, max_entities, max_jobs, w.colonists.size()])

func _watchdog() -> void:
	await create_timer(1800.0).timeout
	print("STABILITY_FAIL 超时（1800s）")
	quit(1)
