extends SceneTree
## 回归：人物管理窗口每个优先级按钮只影响自己那一格工作，
## 且多人物行互不串值。注意：按钮带 bind(pid, work)。

var world = null
var hud = null

func _initialize() -> void:
	await process_frame
	var W = load("res://scripts/sim/world.gd")
	world = W.new()
	world.generate(777)
	var gen = load("res://scripts/sim/pawn_gen.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 778
	world.spawn_colonist(gen.gen_data(rng, true), world.home)
	root.get_node("/root/Session").world = world
	var HudC = load("res://scripts/ui/hud.gd")
	hud = HudC.new()
	root.add_child(hud)
	await process_frame
	var pid: int = int(world.colonists[0])
	hud.open_priority_for(pid)
	await process_frame
	var win = hud.colonist_window
	var ok_open: bool = win.visible and win.rows.has(pid)
	print("窗口打开: ", ok_open)
	var row = win.rows[pid]
	# 建造 2→3
	(row.pri_btns["construct"] as Button).pressed.emit()
	await process_frame
	# 烹饪 2→3
	row = win.rows[pid]
	(row.pri_btns["cook"] as Button).pressed.emit()
	await process_frame
	var pri: Dictionary = world.entities[pid].priorities
	print("前两次点击后: ", pri)
	var ok1: bool = int(pri["construct"]) == 3 and int(pri["cook"]) == 3
	# 建造再点一次应 3→4，其他工作不受影响
	row = win.rows[pid]
	(row.pri_btns["construct"] as Button).pressed.emit()
	await process_frame
	print("建造二连点后: ", world.entities[pid].priorities)
	var ok2: bool = int(world.entities[pid].priorities["construct"]) == 4 \
			and int(world.entities[pid].priorities["haul"]) == 2
	# 搬运点两次 2→3→4
	row = win.rows[pid]
	(row.pri_btns["haul"] as Button).pressed.emit()
	await process_frame
	row = win.rows[pid]
	(row.pri_btns["haul"] as Button).pressed.emit()
	await process_frame
	print("搬运二连点后: ", world.entities[pid].priorities)
	var ok3: bool = int(world.entities[pid].priorities["haul"]) == 4 \
			and int(world.entities[pid].priorities["plants"]) == 2
	print("结果: 独立生效=%s 轮转=%s 其他格不受影响=%s" % [ok1, ok2, ok3])
	# 退出前释放 UI 与世界，避免误报内存泄漏
	if hud != null:
		hud.queue_free()
		hud = null
	root.get_node("/root/Session").reset_to_menu()
	for i in 4:
		await process_frame
	quit(0 if (ok_open and ok1 and ok2 and ok3) else 1)
