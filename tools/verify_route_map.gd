## 路线地图位置同步验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_route_map.gd
##
## 背景：battle._mount_route_panel() 原来只 bind_run(rd)，没有把当前位置告诉地图 →
## 地图永远标题「城郊 第 1 段」、高亮第一格。本脚本验证修复后：
##   1) 战斗挂载路线地图后 set_position 被调用，标题/高亮跟随 GameState 的 run_position
##   2) 中段（旧城 第 2 段）时标题正确、当前格有 2px 琥珀边框、前面格变暗
##   3) _sync_minimap_position() 也会同步路线地图
##   4) 暖色 COL_* 与新视觉体系一致（非青色）
extends SceneTree

var _errors: Array[String] = []
var _pass := 0
var _battle: Node = null
var _gs: Node = null

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _run() -> void:
	_gs = root.get_node("GameState")
	var saved_rd: Dictionary = (_gs.get("current_run_data") as Dictionary).duplicate(true)
	var saved_pos: Dictionary = (_gs.get("run_position") as Dictionary).duplicate(true) if _gs.get("run_position") is Dictionary else {}
	var run_gen = load("res://scripts/run_generator.gd").new()
	run_gen.generate_run(4242)
	_gs.call("set_run_data", run_gen.to_dict())
	_gs.call("set_run_position", 1, 1)     # 旧城 第 2 段
	var enc := {"source": "encounter", "id": "oldtown_s1", "name": "旧城 · 第 2 段", "area_id": "oldtown",
		"area_name": "旧城", "segment_type": "combat", "template": "E2", "layout": "open",
		"layout_seed": 4242, "segment_index": 1, "enemies": [], "elements": {"cover_solid": 1},
		"reward": "material", "reward_count": [1, 1], "victory": "kill"}
	_gs.set_meta("current_encounter", enc)
	_battle = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(_battle)
	await process_frame
	await process_frame

	var rp: CanvasLayer = _battle.get("_route_panel") as CanvasLayer
	_check(rp != null, "battle 挂载了路线地图")
	if rp == null:
		_finish()
		return
	var title := rp.get("_title") as Label
	_check(title != null, "地图标题 Label 存在")
	if title != null:
		_check(title.text.find("旧城") >= 0 and title.text.find("第 2 段") >= 0,
			"标题显示当前位置「旧城 第 2 段」（实际：%s）" % title.text)
	# 当前格：第 2 行第 2 格 → 琥珀 2px 边框；第 1 格已走过 → modulate 变暗
	var cells: Array = rp.get("_cells")
	_check(cells.size() == 6, "6 行地点（%d）" % cells.size())
	if cells.size() == 6:
		var cur_cell := (cells[1] as Array)[1] as Panel
		var done_cell := (cells[1] as Array)[0] as Panel
		var sb_cur := cur_cell.get_theme_stylebox("panel") as StyleBoxFlat
		_check(sb_cur != null and sb_cur.border_width_left == 2, "当前格用 2px 边框")
		_check(sb_cur != null and sb_cur.border_color.is_equal_approx(rp.get("COL_CURRENT")),
			"当前格边框 = COL_CURRENT 琥珀金（%s）" % (str(sb_cur.border_color) if sb_cur != null else "null"))
		_check(done_cell.modulate.a < 0.6, "已走过的格变暗（alpha=%.2f）" % done_cell.modulate.a)
	# 色彩：不再是旧青色 #66fcf1
	var cur_col: Color = rp.get("COL_CURRENT")
	_check(not (cur_col.r < 0.5 and cur_col.g > 0.9 and cur_col.b > 0.9), "COL_CURRENT 不再是旧青色（%s）" % str(cur_col))
	_check(cur_col.r > 0.85 and cur_col.b < 0.6, "COL_CURRENT 为琥珀暖色（%s）" % str(cur_col))
	# _sync_minimap_position() 也同步路线地图
	_gs.call("set_run_position", 3, 2)      # 渡口 第 3 段
	_battle.call("_sync_minimap_position")
	await process_frame
	_check(title.text.find("渡口") >= 0 and title.text.find("第 3 段") >= 0,
		"再同步后标题变「渡口 第 3 段」（实际：%s）" % title.text)
	# 提示文案不再说「青色」
	var hint := rp.get("_root").get_node_or_null("Hint") as Label
	_check(hint != null and hint.text.find("青色") < 0 and hint.text.find("金色") >= 0,
		"底部提示用暖色说法（%s）" % (hint.text if hint != null else "缺"))

	_restore(saved_rd, saved_pos)
	_battle.queue_free()
	await process_frame
	_finish()

func _restore(rd: Dictionary, pos: Dictionary) -> void:
	_gs.call("set_run_data", rd)
	if pos.has("area"):
		_gs.call("set_run_position", int(pos.get("area", 0)), int(pos.get("segment", 0)))
	_gs.remove_meta("current_encounter")

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 路线地图位置同步与暖色视觉全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
