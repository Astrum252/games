## 设置面板「存档快照」子页面验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_snapshot_ui.gd
## 只读真实快照目录（--script 自动 no_persist，不会写存档/设置/快照）；恢复操作在工具态被 GameState 拒绝。
##   1) 主页面第 4 行是「存档快照」，右侧数量 = GameState.list_save_snapshots().size()
##   2) Enter 进入子页面：列表来自真实快照；↑↓ 循环选择且清除待确认标记；Esc 返回主页面（面板仍开着）
##   3) 第一次 Enter 只进入「确认」态（不恢复）；换项后确认态清空
##   4) 损坏快照：Enter 给出「已损坏」提示且不进入确认态
##   5) 工具态下确认恢复：GameState 拒绝，提示「恢复失败」，不会退出测试/不会改真实存档
##   6) 可视窗口滚动：16 项时窗口位置随选中项变化且不越界
##   7) 空列表：不崩，Enter 无效
##   8) reason 中文映射（startup/before_death/before_homecoming/...）
##   8b) X 删除：第一次只进入待删除态（红色提示），再按才真正删除；工具态下被拒、不改真实快照；
##       换项清掉待删除；与恢复的确认态互斥；损坏快照也可走删除确认；空列表按 X 不崩
extends SceneTree

const SP_SCRIPT := "res://scripts/settings_panel.gd"
var _errors: Array[String] = []
var _pass := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _key(w: Object, code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	w.call("_input", ev)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var gs := root.get_node("GameState")
	var real_snaps: Array = gs.call("list_save_snapshots")
	print("真实快照数量 = %d" % real_snaps.size())
	var camp: Node = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
	root.add_child(camp)
	await process_frame
	await process_frame
	var sp: CanvasLayer = get_first_node_in_group("settings_panel") as CanvasLayer
	_check(sp != null, "拿到设置面板")
	var SPS = load(SP_SCRIPT)
	print("\n[1] 主页面")
	_check(SPS.ROWS.size() == 5 and str(SPS.ROWS[3]) == "存档快照" and str(SPS.ROWS[4]) == "关闭", "ROWS 共 5 行，第 4 行 存档快照，第 5 行 关闭（%s）" % str(SPS.ROWS))
	_key(sp, KEY_ESCAPE)
	_check(bool(sp.call("is_open")) and str(sp.call("debug_state")["view"]) == "main", "Esc 打开，主页面")
	_check(int(sp.call("debug_state")["sel"]) == 0, "初始选中主音量")
	for i in 3:
		_key(sp, KEY_DOWN)
	_check(int(sp.call("debug_state")["sel"]) == 3, "↓×3 选中第 4 行（存档快照）")
	_check(int(sp.call("_refresh_count")) == real_snaps.size(), "主页面数量 = 真实快照数（%d）" % int(sp.call("_refresh_count")))
	print("\n[2] 进入子页面与导航")
	_key(sp, KEY_DOWN)
	_key(sp, KEY_UP)
	_check(int(sp.call("debug_state")["sel"]) == 3, "↓↑ 在主页面内移动正常（仍在第 4 行）")
	_key(sp, KEY_ENTER)
	var st: Dictionary = sp.call("debug_state")
	_check(str(st["view"]) == "snapshots", "Enter 进入存档快照子页面")
	_check(int(st["snap_count"]) == real_snaps.size(), "子页面列出真实快照（%d 份）" % int(st["snap_count"]))
	_check(int(st["snap_sel"]) == 0 and str(st["snap_confirm"]) == "", "初始选中第 0 份，无待确认")
	if real_snaps.size() >= 2:
		_key(sp, KEY_DOWN)
		_check(int(sp.call("debug_state")["snap_sel"]) == 1, "↓ 选中第 2 份")
		_key(sp, KEY_UP)
		_check(int(sp.call("debug_state")["snap_sel"]) == 0, "↑ 回到第 1 份")
		_key(sp, KEY_UP)
		_check(int(sp.call("debug_state")["snap_sel"]) == real_snaps.size() - 1, "第 1 份再 ↑ 循环到最后一份")
	else:
		print("  (真实快照只有 %d 份，跳过多项导航断言)" % real_snaps.size())
		_check(int(sp.call("debug_state")["snap_sel"]) == 0, "单份快照选中项保持 0")
	# 强制两项用于确认/换项测试
	sp.set("_snap_items", [
		{"path": "user://save_snapshots/fake_a.json", "valid": true, "reason": "startup", "saved_at_text": "2026-12-16 16:35:46", "materials": 210, "farthest_area_name": "家", "farthest_area_order": 6},
		{"path": "user://save_snapshots/fake_b.json", "valid": true, "reason": "before_upgrade", "saved_at_text": "2026-12-16 16:20:00", "materials": 199, "farthest_area_name": "家", "farthest_area_order": 6},
	])
	sp.set("_snap_sel", 0)
	sp.set("_snap_confirm", "")
	sp.set("_snap_msg", "")
	print("\n[3] 两段确认")
	_key(sp, KEY_ENTER)
	st = sp.call("debug_state")
	_check(str(st["snap_confirm"]) == "user://save_snapshots/fake_a.json", "第一次 Enter：只记下待确认的快照，不恢复")
	_check(str(st["snap_msg"]).find("再按一次确认") >= 0, "提示再按一次确认（%s）" % str(st["snap_msg"]))
	_key(sp, KEY_DOWN)
	st = sp.call("debug_state")
	_check(int(st["snap_sel"]) == 1 and str(st["snap_confirm"]) == "" and str(st["snap_msg"]) == "", "换到另一项：待确认清空、提示清空")
	_key(sp, KEY_ENTER)
	_check(str(sp.call("debug_state")["snap_confirm"]) == "user://save_snapshots/fake_b.json", "在新项上第一次 Enter → 待确认换为 fake_b")
	_key(sp, KEY_UP)
	_check(str(sp.call("debug_state")["snap_confirm"]) == "", "回到原项需重新确认")
	print("\n[4] 损坏快照")
	sp.set("_snap_items", [
		{"path": "user://save_snapshots/broken.json", "valid": false, "reason": "auto", "saved_at_text": "2026-12-16 10:00:00", "materials": 0, "farthest_area_name": ""},
	])
	sp.set("_snap_sel", 0); sp.set("_snap_confirm", ""); sp.set("_snap_msg", "")
	_key(sp, KEY_ENTER)
	st = sp.call("debug_state")
	_check(str(st["snap_confirm"]) == "" and str(st["snap_msg"]).find("损坏") >= 0, "损坏快照：不进入确认态，提示已损坏（%s）" % str(st["snap_msg"]))
	print("\n[5] 工具态确认恢复被拒")
	sp.set("_snap_items", [
		{"path": "user://save_snapshots/fake_a.json", "valid": true, "reason": "startup", "saved_at_text": "2026-12-16 16:35:46", "materials": 210, "farthest_area_name": "家"},
	])
	sp.set("_snap_sel", 0); sp.set("_snap_confirm", ""); sp.set("_snap_msg", "")
	_key(sp, KEY_ENTER)
	_key(sp, KEY_ENTER)
	st = sp.call("debug_state")
	_check(str(st["snap_msg"]).find("恢复失败") >= 0, "工具态下第二次 Enter：拒绝恢复并提示（%s）" % str(st["snap_msg"]))
	_check(bool(gs.get("no_persist")), "no_persist 仍为 true（没有写真实存档）")
	await process_frame
	_check(root != null and sp != null and is_instance_valid(sp), "测试进程未被退出")
	print("\n[6] 可视窗口滚动")
	var many: Array = []
	for i in 16:
		many.append({"path": "user://save_snapshots/f%d.json" % i, "valid": true, "reason": "auto", "saved_at_text": "2026-12-16 10:00:00", "materials": i, "farthest_area_name": "城郊"})
	sp.set("_snap_items", many)
	sp.set("_snap_sel", 0)
	_check(int(sp.call("_snap_window_start")) == 0, "16 项选 0：窗口从 0 开始")
	sp.set("_snap_sel", 8)
	_check(int(sp.call("_snap_window_start")) == 3, "16 项选 8：窗口从 3 开始（8-5）")
	sp.set("_snap_sel", 15)
	_check(int(sp.call("_snap_window_start")) == 6, "16 项选 15：窗口从 6 开始（不越界，6+10=16）")
	_check(int(sp.call("_get_snap_visible")) == 10, "每屏可见 10 行")
	sp.set("_snap_items", many.slice(0, 3)); sp.set("_snap_sel", 0)
	_check(int(sp.call("_snap_window_start")) == 0, "3 项：窗口 0")
	print("\n[7] 空列表")
	sp.set("_snap_items", []); sp.set("_snap_sel", 0); sp.set("_snap_confirm", ""); sp.set("_snap_msg", "")
	_key(sp, KEY_ENTER)
	_check(str(sp.call("debug_state")["snap_msg"]) == "" and str(sp.call("debug_state")["snap_confirm"]) == "", "空列表按 Enter 不崩、无副作用")
	_key(sp, KEY_DOWN)
	_check(int(sp.call("debug_state")["snap_sel"]) == 0, "空列表按 ↓ 不越界")
	print("\n[8] reason 映射")
	for pair in [["startup", "启动时"], ["before_death", "死亡前"], ["before_homecoming", "归家前"], ["before_unlock", "解锁新地点前"], ["before_upgrade", "强化前"], ["before_reset", "清档前"], ["before_restore", "恢复前"]]:
		_check(str(sp.call("snapshot_reason_label", pair[0])) == pair[1], "%s → %s" % [pair[0], pair[1]])
	_check(str(sp.call("snapshot_reason_label", "weird_reason")) == "weird_reason", "未知 reason 原样显示")
	print("\n[8b] X 两段确认删除（工具态只到确认/拒绝，不动真实快照）")
	var fake_items: Array = [
		{"path": "user://save_snapshots/snap_main_1_a.json", "valid": true, "reason": "startup", "saved_at_text": "2026-12-17 09:00:00", "materials": 10, "farthest_area_name": "城郊", "farthest_area_order": 1},
		{"path": "user://save_snapshots/snap_main_2_b.json", "valid": true, "reason": "before_death", "saved_at_text": "2026-12-17 08:00:00", "materials": 9, "farthest_area_name": "城郊", "farthest_area_order": 1},
		{"path": "user://save_snapshots/snap_main_3_c.json", "valid": false, "reason": "auto", "saved_at_text": "2026-12-17 07:00:00", "materials": 0, "farthest_area_name": ""},
	]
	sp.set("_snap_items", fake_items); sp.set("_snap_sel", 0); sp.set("_snap_confirm", ""); sp.set("_snap_delete_confirm", ""); sp.set("_snap_msg", "")
	_key(sp, KEY_X)
	st = sp.call("debug_state")
	_check(str(st["snap_delete_confirm"]) == "user://save_snapshots/snap_main_1_a.json", "第一次按 X：进入待删除态，记下选中的快照")
	_check(str(st["snap_confirm"]) == "", "按 X 不会同时激活恢复确认")
	_check(str(st["snap_msg"]).find("再按一次 X 确认删除") >= 0, "提示再按一次 X 确认删除（%s）" % str(st["snap_msg"]))
	_check(int(st["snap_count"]) == 3, "只按一次 X：列表数量未变（仍 3 项）")
	_key(sp, KEY_X)
	st = sp.call("debug_state")
	_check(str(st["snap_msg"]).find("删除失败") >= 0, "工具态下第二次 X：拒绝删除并提示（%s）" % str(st["snap_msg"]))
	_check(int(st["snap_count"]) == 3 and str(st["snap_delete_confirm"]) == "", "工具态被拒后列表仍 3 项、待删除态已清")
	# 与恢复确认互斥
	_key(sp, KEY_X)
	_check(str(sp.call("debug_state")["snap_delete_confirm"]) != "", "再次 X 进入待删除态")
	_key(sp, KEY_ENTER)
	st = sp.call("debug_state")
	_check(str(st["snap_confirm"]) != "" and str(st["snap_delete_confirm"]) == "", "待删除态下按 Enter → 转为恢复待确认，待删除态清空")
	_check(str(st["snap_msg"]).find("再按一次确认恢复") >= 0, "提示切换为恢复确认（%s）" % str(st["snap_msg"]))
	_key(sp, KEY_X)
	_check(str(sp.call("debug_state")["snap_delete_confirm"]) != "" and str(sp.call("debug_state")["snap_confirm"]) == "", "待恢复态下按 X → 转为待删除，恢复待确认清空")
	# 换项清除待删除
	_key(sp, KEY_DOWN)
	st = sp.call("debug_state")
	_check(int(st["snap_sel"]) == 1 and str(st["snap_delete_confirm"]) == "" and str(st["snap_msg"]) == "", "↓ 换项：待删除态与提示清空")
	# 损坏快照也能进入删除确认（列表里「已损坏」的需要能清掉）
	_key(sp, KEY_DOWN)
	_check(int(sp.call("debug_state")["snap_sel"]) == 2, "选中第 3 项（已损坏）")
	_key(sp, KEY_X)
	st = sp.call("debug_state")
	_check(str(st["snap_delete_confirm"]) == "user://save_snapshots/snap_main_3_c.json", "损坏快照也可进入待删除态")
	_key(sp, KEY_ENTER)
	st = sp.call("debug_state")
	_check(str(st["snap_delete_confirm"]) == "" and str(st["snap_msg"]).find("损坏") >= 0, "损坏项按 Enter 仍是恢复被拒提示，并清掉待删除态")
	# debug_state 暴露字段
	_check(st.has("snap_delete_confirm"), "debug_state 暴露 snap_delete_confirm")
	# 空列表按 X
	sp.set("_snap_items", []); sp.set("_snap_delete_confirm", ""); sp.set("_snap_msg", "")
	_key(sp, KEY_X)
	_check(str(sp.call("debug_state")["snap_delete_confirm"]) == "" and str(sp.call("debug_state")["snap_msg"]) == "", "空列表按 X 不崩、无副作用")
	print("\n[9] Esc 返回与关闭")
	_key(sp, KEY_ESCAPE)
	st = sp.call("debug_state")
	_check(bool(st["open"]) and str(st["view"]) == "main" and int(st["sel"]) == 3, "子页面 Esc → 回到主页面，仍选中第 4 行，面板仍开着")
	_key(sp, KEY_ESCAPE)
	_check(not bool(sp.call("is_open")), "主页面再 Esc → 关闭面板")
	_key(sp, KEY_ESCAPE)
	st = sp.call("debug_state")
	_check(bool(st["open"]) and str(st["view"]) == "main" and int(st["sel"]) == 0, "重新打开回到主页面第 1 行（不留子页面残留）")
	_key(sp, KEY_ESCAPE)
	camp.queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 设置面板存档快照子页面验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
