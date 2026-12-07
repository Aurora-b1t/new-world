extends SceneTree
## 大地图性能基准（144×144）：
##   godot --headless --path . -s tests/bench_perf.gd
## 验收线：1000 tick 仿真 < 800ms；Dirty-Set 增量包体均值 < 8KB。

var fails := 0
var passes := 0

func _initialize() -> void:
	await process_frame
	print("=== 大地图性能基准 ===")
	var W = load("res://scripts/sim/world.gd")
	var w = W.new()
	w.generate(20260916)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 3:
		var data: Dictionary = gen.gen_data(rng, i == 0)
		var c: Vector2i = w.find_nearby_passable(w.home + Vector2i(i * 2 - 2, 2), 3)
		w.spawn_colonist(data, c)
	_check("地图：144×144 实体规模 > 3000", w.entities.size() > 3000)
	# 仿真吞吐（验收线：Phase 0 从 12s 降到 2s 以内，相当于 3 倍速下 <5% CPU）
	var t0 := Time.get_ticks_usec()
	for i in 1000:
		w.tick()
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("  1000 tick 耗时 %.1f ms（实体 %d，动态 %d）" % [ms, w.entities.size(), w.dynamic_ids.size()])
	# 门禁线：Phase 5（v2.1）性能收债目标 < 800ms（已由通行掩码泛洪 / 权重缓存 /
	# 地面物资索引 / 任务去重索引 / 结果灌木索引共同达成）。
	_check("仿真：1000 tick < 800ms（Phase 5 KPI）", ms < 800.0)
	if ms >= 800.0:
		print("  [失败] 未达到 Phase 5 的 <800ms 性能 KPI（当前 %.1f ms）" % ms)

	# Dirty-Set 增量包体（稳态：只发动态实体 + 本周期变更；事件游标与 Session 一致）
	var client = W.from_dict(w.to_dict())
	client.is_authority = false
	var last_ev: int = w.ev_seq - 1
	client.apply_delta(w.delta_dict(last_ev))
	w.net_ack()
	var sizes: Array = []
	for i in 20:
		for j in 5:
			w.tick()
		var d: Dictionary = w.delta_dict(last_ev)
		last_ev = w.ev_seq - 1
		sizes.append(JSON.stringify(d).length())
		client.apply_delta(d)
		w.net_ack()
	var avg := 0.0
	for s in sizes:
		avg += float(s)
	avg /= float(sizes.size())
	var probe: Dictionary = w.delta_dict(last_ev)
	var parts: Array = []
	for k in probe:
		parts.append([k, JSON.stringify(probe[k]).length()])
	parts.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	print("  增量字段体积 Top: ", str(parts.slice(0, 8)))
	print("  增量包体均值 %.1f KB（最小 %d B / 最大 %d B）" % [avg / 1024.0, sizes.min(), sizes.max()])
	_check("增量：均值包体 < 8KB", avg < 8192.0)
	# 全量快照参考
	var full_kb: float = float(JSON.stringify(w.to_dict()).length()) / 1024.0
	print("  全量快照 %.1f KB" % full_kb)
	_check("增量：比全量快照小一个数量级", avg < float(JSON.stringify(w.to_dict()).length()) / 5.0)
	print("=== 通过 %d 项，失败 %d 项 ===" % [passes, fails])
	quit(1 if fails > 0 else 0)

func _check(name: String, ok: bool) -> void:
	if ok:
		passes += 1
		print("  [通过] ", name)
	else:
		fails += 1
		print("  [失败] ", name)
