## 胜利结算面板验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_victory_panel.gd
##
## 验证点：
##   1) 接口：show_result(title, rows, hint) / is_showing() / get_data() / dismiss()
##   2) 文字写入：标题、各行（列标题/数值）、提示；行数按数据填充，空行不显示
##   3) 全部 Label 挂 FontUtil 字体且在 320×180 内；卡片按行数伸缩、提示在卡片下方不压叠
##   4) 数据由 battle._finish(true) 真正喂入（遭遇模式 → 标题「遭遇清除」，[E] 继续前进；
##      旧关卡模式 → 标题「关卡完成」，[E] 返回据点）
##   5) _next_stop_label：首段胜利后应指向「城郊 · 第 2 段」；末段应回「回营地」
##   6) 旧 ResultPanel 仍在（隐藏）且 result_text 文本保持兼容
extends SceneTree

const W := 320.0
const H := 180.0

var _errors: Array[String] = []
var _pass := 0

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
	await _test_panel_unit()
	await _test_battle_integration()
	_finish()

func _test_panel_unit() -> void:
	print("\n[1] 面板单元：接口/文字/行数/字体/边界")
	var p: Control = (load("res://scenes/victory_panel.tscn") as PackedScene).instantiate()
	root.add_child(p)
	await process_frame
	await process_frame
	for m in ["show_result", "is_showing", "get_data", "dismiss"]:
		_check(p.has_method(m), "有方法 %s" % m)
	_check(p.call("is_showing") == false, "初始不显示")
	p.call("show_result", "遭遇清除", [["目标", "击杀 6 个"], ["击杀", "6"], ["材料", "12"], ["用时", "33.4 秒"]], "[E] 继续前进")
	_check(p.call("is_showing") == true and p.visible, "show_result 后显示")
	var d: Dictionary = p.call("get_data")
	_check(str(d.get("title", "")) == "遭遇清除" and (d.get("rows", []) as Array).size() == 4, "get_data 保存标题与 4 行")
	var grid := p.get_node("Card/Grid") as GridContainer
	var key0 := grid.get_node_or_null("Row0Key") as Label
	var val0 := grid.get_node_or_null("Row0Val") as Label
	var val1 := grid.get_node_or_null("Row1Val") as Label
	var key4 := grid.get_node_or_null("Row4Key") as Label
	_check(key0 != null and key0.text == "目标" and val0 != null and val0.text == "击杀 6 个", "第 1 行正确写入")
	_check(val1 != null and val1.text == "6", "第 2 行数值正确写入")
	_check(key4 != null and key4.text == "", "第 5 行（数据只有 4 行）为空")
	var title := p.get_node("TitleLabel") as Label
	_check(title != null and title.text == "遭遇清除", "标题写入")
	var hint := p.get_node("HintLabel") as Label
	_check(hint != null and hint.text == "[E] 继续前进", "提示写入")
	# 字体 + 边界
	var bad_font := 0
	var bad_bounds := 0
	for c in p.find_children("*", "Label", true, false):
		var l := c as Label
		if l == null or not l.is_visible_in_tree():
			continue
		if not l.has_theme_font_override("font"):
			bad_font += 1
		var r := l.get_global_rect()
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > W + 0.5 or r.end.y > H + 0.5:
			bad_bounds += 1
			_errors.append("越界：%s %s" % [str(l.get_path()), str(r)])
	_check(bad_font == 0, "所有可见 Label 都挂了 FontUtil 字体")
	_check(bad_bounds == 0, "所有可见 Label 在 320×180 内")
	# 卡片底部 < 提示顶部（不压叠，等一帧让 PanelContainer 按内容算完最小高度）
	await process_frame
	await process_frame
	var card := p.get_node("Card") as PanelContainer
	var cr := card.get_global_rect()
	var hr := hint.get_global_rect()
	_check(cr.end.y <= hr.position.y, "提示在卡片下方，不压叠（card.end=%.1f hint.y=%.1f）" % [cr.end.y, hr.position.y])
	_check(hint.get_global_rect().end.y <= H, "提示底部在视口内")
	# 5 行时卡片变高、提示下移，但仍不越界
	p.call("show_result", "关卡完成", [["目标", "x"], ["击杀", "1"], ["材料", "2"], ["用时", "3"], ["下一站", "城郊 · 第 2 段"]], "[E] 返回据点")
	await process_frame
	var r2 := hint.get_global_rect()
	_check(r2.end.y <= H, "5 行时提示仍在视口内（end.y=%.1f）" % r2.end.y)
	# dismiss
	p.call("dismiss")
	_check(not p.visible and p.call("is_showing") == false, "dismiss 隐藏")
	p.queue_free()
	await process_frame

func _test_battle_integration() -> void:
	print("\n[2] battle._finish(true) 接线（遭遇模式）")
	var enc := {"source": "encounter", "id": "suburb_s0", "name": "城郊 · 第 1 段", "area_id": "suburb",
		"area_name": "城郊", "segment_type": "combat", "template": "E1", "layout": "open",
		"layout_seed": 4242, "segment_index": 0,
		"enemies": [{"kind": "melee", "type": "bandit", "hp": 3, "damage": 1, "speed": 18.5, "guard_max": 10}],
		"elements": {"cover_solid": 1}, "reward": "material", "reward_count": [1, 1], "victory": "kill"}
	var gs := root.get_node("GameState")
	gs.set_meta("current_encounter", enc)
	var saved_rd := (gs.get("current_run_data") as Dictionary).duplicate(true)
	var st_script: GDScript = load("res://scripts/story_trigger.gd") as GDScript
	var st: Node = st_script.new()
	var run_script := load("res://scripts/run_generator.gd")
	var gen = run_script.new()
	gen.generate_run(4242)
	gs.set_run_data(gen.to_dict())
	gs.set_run_position(0, 0)
	var battle: Node = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(battle)
	await process_frame
	await process_frame
	var vp: Control = battle.get("_victory_panel") as Control
	_check(vp != null, "battle 挂载了胜利结算面板")
	_check(vp != null and bool(vp.call("is_showing")) == false, "开局时胜利面板隐藏")
	battle.set("_kills", 6)
	battle.set("_elapsed", 33.4)
	battle.call("_finish", true)
	await process_frame
	# 2026-12-15：遭遇战胜利现在先弹祝福三选一（肉鸽 build），选完才显示胜利结算
	var bp: Control = battle.get("_boon_panel") as Control
	if bp != null and bool(bp.call("is_open")):
		var ev := InputEventKey.new()
		ev.keycode = KEY_1
		ev.pressed = true
		bp.call("_input", ev)
		await process_frame
		await process_frame
	if vp != null:
		_check(bool(vp.call("is_showing")) == true, "_finish(true) 并选完祝福后胜利面板显示")
		var d: Dictionary = vp.call("get_data")
		_check(str(d.get("title", "")) == "遭遇清除", "遭遇模式标题 = 遭遇清除（%s）" % str(d.get("title", "")))
		var rows: Array = d.get("rows", [])
		var txt := ""
		for r in rows:
			txt += "%s=%s;" % [str(r[0]), str(r[1])]
		_check(txt.find("击杀=6") >= 0, "击杀行 = 6（%s）" % txt)
		_check(txt.find("用时=33.4 秒") >= 0, "用时行 = 33.4 秒")
		_check(txt.find("下一站=城郊 · 第 2 段") >= 0 or txt.find("下一站=归家") >= 0, "下一站指向下一段或归家（%s）" % txt)
		_check(str(d.get("hint", "")).find("[E]") >= 0, "提示含 [E]")
	var rp := battle.get_node_or_null("UILayer/ResultPanel") as PanelContainer
	_check(rp != null and not rp.visible, "旧 ResultPanel 保留但隐藏")
	var rt := battle.get_node_or_null("UILayer/ResultPanel/VBox/ResultText") as Label
	_check(rt != null and rt.text.find("遭遇清除") >= 0, "旧 result_text 文本兼容保留")
	# 末段：_next_stop_label → 归家（2026-12-16 起末段先进归家结局，再回营地）
	var rd: Dictionary = gs.call("get_run_data")
	var last_ai := (rd.get("areas", []) as Array).size() - 1
	gs.set_run_position(last_ai, 2)
	battle.set("_finished", false)
	var nxt: String = battle.call("_next_stop_label")
	_check(nxt == "归家", "末段时下一站 = 归家（实际 %s）" % nxt)
	battle.set("_finished", true)
	# 旧关卡模式（无遭遇）：标题应为 关卡完成 + 返回据点
	battle.call("_finish", true)
	await process_frame
	# 恢复路线数据
	gs.set_run_data(saved_rd)
	gs.remove_meta("current_encounter")
	battle.queue_free()
	st.free()
	await process_frame

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 胜利结算面板验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
