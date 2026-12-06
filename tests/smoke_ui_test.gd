extends SceneTree

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖（静态成员），
## 这里显式给脚本类起常量别名，保证脚本单独运行/被 preload 时也能解析。
const Defs := preload("res://scripts/data/defs.gd")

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
	# Phase 3 自定义开局：选人界面的群系/难度控件
	var CharSelect = load("res://scripts/ui/char_select.gd")
	var cs = CharSelect.new()
	root.add_child(cs)
	cs.populate()
	await process_frame
	var opts_ok: bool = cs.biome_opt != null and cs.biome_opt.item_count == 4 \
		and cs.diff_opt != null and cs.diff_opt.item_count == 3
	print("SMOKE_START_OPTS_OK ", opts_ok)
	cs.queue_free()
	await process_frame
	if not opts_ok:
		print("SMOKE_FAIL start options")
		quit(1)
		return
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
		# 工作总览矩阵：每个殖民者一行、每个工种一格
		var matrix_ok: bool = cw.matrix_rows.size() == cw.rows.size()
		if matrix_ok:
			for mpid in cw.matrix_rows:
				if (cw.matrix_rows[mpid].btns as Dictionary).size() != Defs.WORKS.size():
					matrix_ok = false
		print("SMOKE_MATRIX_OK rows=", cw.matrix_rows.size())
		if not matrix_ok:
			print("SMOKE_FAIL work matrix")
			quit(1)
			return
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
		# ── P0-02 已驯化家畜：悬停提示与信息卡都不能崩溃 ──
		var tame_c: Vector2i = w.find_nearby_passable(w.home + Vector2i(3, 2), 3)
		var tamed = w.spawn_animal("turkey", tame_c)
		tamed.domestic = true
		tamed.temper = "docile"
		tamed.tame_prog = 2.0
		tamed.pen = w.home
		var gv2 = main.game_view
		gv2.selection = [int(tamed.id)]
		main.hud.on_selection_changed()
		main.hud._refresh_info()
		gv2.hover_entity = tamed
		main.hud.tooltip.refresh()
		print("SMOKE_TAMED_OK visible=", main.hud.info_panel.visible)
		if not main.hud.info_panel.visible:
			print("SMOKE_FAIL tamed info panel hidden")
			quit(1)
			return
		# ── P0-03 关闭交易窗：遮罩必须一起消失，屏幕恢复可点 ──
		var merchant = load("res://scripts/sim/pawn_gen.gd").gen_trader(w.rng, w, tame_c)
		w.entities[merchant.id] = merchant
		main.hud.open_trade(int(merchant.id))
		await process_frame
		if not main.hud.trade_win.visible:
			print("SMOKE_FAIL trade window not opened")
			quit(1)
			return
		main.hud.trade_win.close()
		for i in 20:
			await process_frame
		if main.hud.trade_win.visible:
			print("SMOKE_FAIL trade window still visible after close")
			quit(1)
			return
		print("SMOKE_TRADE_OK")
		# ── Phase 4 图形化科技树 ──
		main.hud.research_window.toggle()
		await process_frame
		main.hud.research_window.refresh()
		var tree_ok: bool = main.hud.research_window.tree_canvas != null \
			and main.hud.research_window.tree_canvas.nodes.size() > 0
		main.hud.research_window.close_win()
		print("SMOKE_TECHTREE_OK nodes=",
			main.hud.research_window.tree_canvas.nodes.size() if main.hud.research_window.tree_canvas != null else 0)
		if not tree_ok:
			print("SMOKE_FAIL tech tree")
			quit(1)
			return
		# ── Phase 4 殖民者外观：武器/护甲色调/情境气泡 ──
		var visual_p = w.entities[w.colonists[0]]
		visual_p.weapon = "sword"
		visual_p.hunger = 10.0
		visual_p.bubble_txt = "💬"
		visual_p.bubble_until = int(w.t) + 2000
		await process_frame
		await process_frame
		var enode = main.game_view.ent_nodes.get(int(visual_p.id))
		var visual_ok: bool = enode != null and enode.gear != null and enode.gear.visible \
			and enode.bubble_label != null and enode.bubble_label.visible
		print("SMOKE_VISUAL_OK gear=", enode.gear.visible if enode != null and enode.gear != null else false,
			" bubble=", enode.bubble_label.text if enode != null and enode.bubble_label != null else "?")
		if not visual_ok:
			print("SMOKE_FAIL colonist visuals")
			quit(1)
			return
		# ── Phase 3 外交窗口：四大派系、赠礼与商队按钮 ──
		main.hud.faction_window.toggle()
		await process_frame
		var faction_ok: bool = main.hud.faction_window.visible
		main.hud.faction_window.refresh()
		main.hud.faction_window.close_win()
		print("SMOKE_FACTION_OK visible=", faction_ok)
		if not faction_ok:
			print("SMOKE_FAIL faction window")
			quit(1)
			return
		# ── Phase 3 远征窗口：目的地/成员/派遣 ──
		main.hud.expedition_window.toggle()
		await process_frame
		main.hud.expedition_window.refresh()
		var exp_ok: bool = main.hud.expedition_window.visible \
			and not main.hud.expedition_window.member_checks.is_empty()
		main.hud.expedition_window.close_win()
		print("SMOKE_EXPEDITION_OK visible=", exp_ok)
		if not exp_ok:
			print("SMOKE_FAIL expedition window")
			quit(1)
			return
		# ── Phase 4 小地图与统计窗口 ──
		var net_s = root.get_node_or_null("Net")
		if net_s != null:
			net_s.pings.append({"name": "副总督", "color": Color(0.4, 0.8, 1.0),
				"cell": Vector2i(10, 12), "until": Time.get_ticks_msec() + 3000})
			net_s.peer_cursors[2] = {"cell": Vector2i(20, 22),
				"at": Time.get_ticks_msec(), "color": 1}
		main.hud.minimap._redraw_map()
		var mm_ok: bool = main.hud.minimap != null and main.hud.minimap.tex != null
		main.hud.minimap.visible = true
		var mm_ev := InputEventMouseButton.new()
		mm_ev.pressed = true
		mm_ev.button_index = MOUSE_BUTTON_LEFT
		mm_ev.position = Vector2(94, 94)
		main.hud.minimap._gui_input(mm_ev)
		w.record_history()
		main.hud.stats_window.toggle()
		await process_frame
		main.hud.stats_window.refresh()
		var stats_ok: bool = main.hud.stats_window.visible \
			and main.hud.stats_window.charts.size() == 4
		main.hud.stats_window.close_win()
		print("SMOKE_MINIMAP_STATS_OK mm=", mm_ok, " stats=", stats_ok)
		if not (mm_ok and stats_ok):
			print("SMOKE_FAIL minimap/stats")
			quit(1)
			return
		# ── P0-07 渲染管线：静态植被合批 + 动态实体节点数受控 ──
		var gv3 = main.game_view
		var flora_n: int = gv3.flora_layer.get_used_cells().size() if gv3.flora_layer != null else 0
		var node_n: int = gv3.ent_nodes.size()
		print("SMOKE_PERF_OK flora=", flora_n, " entity_nodes=", node_n,
			" dynamic=", w.dynamic_ids.size())
		if flora_n < 500:
			print("SMOKE_FAIL flora tilemap too small")
			quit(1)
			return
		if node_n > 300:
			print("SMOKE_FAIL too many entity nodes")
			quit(1)
			return
		# ── P0-04 联机客户端信息卡：mood_buffs 必须是字典 ──
		var client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
		client.is_authority = false
		var dd: Dictionary = w.delta_dict(-1)
		client.apply_delta(dd)
		w.net_ack()
		var cp = client.entities.get(int(w.colonists[0]))
		var mb_ok := true
		for b in cp.mood_buffs:
			if typeof(b) != TYPE_DICTIONARY or not b.has("txt"):
				mb_ok = false
		print("SMOKE_NET_OK mood_buffs_ok=", mb_ok)
		if not mb_ok:
			print("SMOKE_FAIL client mood_buffs format")
			quit(1)
			return
		# ── Phase 1 储物区过滤：右键储物格能弹出设置菜单 ──
		var stock_cell := Vector2i(-1, -1)
		for sc in w.stock_zones:
			stock_cell = sc
			break
		if stock_cell.x >= 0:
			main.hud.context.close()
			main.hud.open_context(null, Vector2(400, 300), stock_cell)
			await process_frame
			var open_ok: bool = main.hud.context.is_open()
			main.hud.context.close()
			print("SMOKE_STOCK_OK open=", open_ok)
			if not open_ok:
				print("SMOKE_FAIL stock context menu")
				quit(1)
				return
		# ── Phase 2 健康系统：受伤殖民者的信息卡与客户端同步 ──
		var victim = w.entities[w.colonists[0]]
		w.apply_damage(victim, 18.0, w.entities[w.colonists[1]])
		main.game_view.selection = [int(victim.id)]
		main.hud.on_selection_changed()
		main.hud._refresh_info()
		print("SMOKE_HEALTH_OK injuries=", victim.injuries.size())
		if victim.injuries.is_empty():
			print("SMOKE_FAIL health injury missing")
			quit(1)
			return
		# 客户端信息卡：健康字段必须同步
		var health_client = load("res://scripts/sim/world.gd").from_dict(w.to_dict())
		health_client.is_authority = false
		health_client.apply_delta(w.delta_dict(-1))
		w.net_ack()
		var hv = health_client.entities.get(int(victim.id))
		if hv == null or hv.injuries.size() != victim.injuries.size():
			print("SMOKE_FAIL health net sync")
			quit(1)
			return
		print("SMOKE_PHASE0_OK")
	# 退出前释放世界/渲染/UI，保证 ObjectDB 零泄漏（KPI：leaked == 0）
	var gv = main.game_view if main != null else null
	if gv != null:
		gv.queue_free()
		main.game_view = null
	if main != null and main.hud != null:
		main.hud.queue_free()
		main.hud = null
	if main != null:
		main.queue_free()
	main = null
	gv = null
	w = null
	s.reset_to_menu()
	# 停掉音频池，避免正在播放的合成音在退出时被 AudioServer 持有（ObjectDB 泄漏）
	var sfx = root.get_node_or_null("Sfx")
	if sfx != null:
		sfx.shutdown()
	for i in 8:
		await process_frame
	quit(0)
