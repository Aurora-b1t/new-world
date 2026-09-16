extends SceneTree
## 一次性冒烟测试：真实启动对局 + HUD，验证 UI 脚本运行时无错误。

func _initialize() -> void:
	await process_frame
	var main_scene = load("res://scenes/main/main.tscn") if ResourceLoader.exists("res://scenes/main/main.tscn") else null
	if main_scene != null:
		var inst = main_scene.instantiate()
		root.add_child(inst)
		await process_frame
	# 直接开一局（含 HUD/世界）
	var s = root.get_node("/root/Session")
	var picked: Array = s.gen_candidates(4)
	picked = picked.slice(0, 3)
	s.start_new(777, picked)
	for i in 300:
		await process_frame
	var w = s.world
	print("SMOKE_OK day=", w.day(), " colonists=", w.colonists.size())
	# 再触发一次建造菜单按钮的生成逻辑（读取 cost 显示）
	var main = root.get_node_or_null("Main")
	if main == null or main.hud == null:
		print("SMOKE_FAIL no HUD")
		quit(1)
		return
	if main != null and main.hud != null:
		main.hud._refresh_info()
		main.hud._refresh_colonists()
		# 建造/区域菜单重建（含科技门控灰显逻辑）
		main.hud._rebuild_build_grid()
		main.hud._rebuild_zone_grid()
		main.hud._rebuild_design_grid()
		# 研究面板打开→刷新→关闭
		main.hud.research_window.toggle()
		main.hud.research_window.refresh(true)
		main.hud.research_window.toggle()
		# 物资窗口打开→刷新→关闭（含过滤输入）
		main.hud.items_window.toggle()
		main.hud.items_window.filter_edit.text = "木"
		main.hud.items_window.refresh()
		main.hud.items_window.filter_edit.text = ""
		main.hud.items_window.refresh()
		main.hud.items_window.toggle()
		# 人物管理窗口：打开→刷新（含社交/娱乐条与交情行）→关闭
		if main.hud.colonist_window == null:
			print("SMOKE_FAIL no colonist_window")
			quit(1)
			return
		main.hud.colonist_window.open_for(0)
		main.hud.colonist_window.refresh()
		var cw = main.hud.colonist_window
		if cw.rows.is_empty():
			print("SMOKE_FAIL colonist rows empty")
			quit(1)
			return
		var any_pid: int = cw.rows.keys()[0]
		var r0 = cw.rows[any_pid]
		if not r0.has("social") or not r0.has("fun") or not r0.has("rel"):
			print("SMOKE_FAIL colonist row missing social/fun/rel widgets")
			quit(1)
			return
		print("SMOKE_COLONIST_OK rows=", cw.rows.size())
		cw.toggle()
		# 季节系统：开局旱季 + HUD 季节标签非空
		if w.season != "dry":
			print("SMOKE_FAIL season=", w.season)
			quit(1)
			return
		var sl: Label = main.hud.season_label
		if sl == null or sl.text.is_empty() or not str(sl.text).contains("旱季"):
			print("SMOKE_FAIL season_label=", sl.text if sl != null else "<null>")
			quit(1)
			return
		print("SMOKE_SEASON_OK ", sl.text)
		# 目标卡：开局显示第一个目标（安身之所·床铺）且目标面板可见
		var gl: Label = main.hud.goal_title
		if gl == null or not str(gl.text).contains("安身之所") or not main.hud.goal_panel.visible:
			print("SMOKE_FAIL goal=", gl.text if gl != null else "<null>")
			quit(1)
			return
		print("SMOKE_GOAL_OK ", gl.text)
		print("SMOKE_HUD_OK")
	quit(0)
