extends SceneTree
## 仿真阶段性能剖析（Phase 5 性能收债定位工具）：
##   godot --headless --path . -s tests/perf_profile.gd [tick 数]
## 与 bench_perf.gd 同口径（144×144、3 名殖民者），但按 tick/_slow_tick 阶段拆分耗时。

func _initialize() -> void:
	await process_frame
	var n := 1000
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		n = int(str(args[0]))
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
	w.perf_profile = true
	w.perf_acc.clear()
	var t0 := Time.get_ticks_usec()
	for i in n:
		w.tick()
	var total_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	print("=== 仿真性能剖析：%d tick，总耗时 %.1f ms（实体 %d，动态 %d）==="
		% [n, total_ms, w.entities.size(), w.dynamic_ids.size()])
	var rows: Array = []
	for k in w.perf_acc:
		rows.append([str(k), w.perf_ms(str(k))])
	rows.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	var sum := 0.0
	for r in rows:
		print("  %-12s %8.1f ms  %5.1f%%" % [r[0], float(r[1]), float(r[1]) / total_ms * 100.0])
		if str(r[0]) in ["pawns", "animals", "slow", "history", "fx"]:
			sum += float(r[1])
	print("  顶层合计 %.1f ms（pawns+animals+slow+history+fx）" % sum)
	# 高频查询计数
	if not w.perf_counts.is_empty():
		var cs: Array = []
		for k in w.perf_counts:
			cs.append([str(k), int(w.perf_counts[k])])
		cs.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
		var parts: Array = []
		for c in cs:
			parts.append("%s=%d" % [c[0], int(c[1])])
		print("  调用次数: ", " ".join(parts))
	# 每 tick 均值
	print("  每 tick 均值 %.3f ms；其中 slow tick 每 10 tick 一次" % (total_ms / float(n)))
	quit(0)
