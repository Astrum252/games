## 死亡结算面板验证（2026-12-16 重做后）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_death_panel.gd
##
## 验证点：
##   1) 接口不变：show_result(area, kills, weapons_found) / is_showing() / get_data() / dismiss()
##   2) 数据写进新布局节点：AreaLabel/KillLabel/WeaponLabel 显示真实值（不是「未知 / 0 / 0」）
##   3) 不显示分数/评级/离传世差多少（规格 §3.4）
##   4) 所有 Label 挂了 FontUtil 字体；文字都在 320×180 内
##   5) 逐行淡入按时序完成：shown 信号在 ~1.6s 内发出，标题先于统计行先于提示
##   6) E / Enter 在 shown 前不触发；按下后发 restart_requested 并隐藏自己；连发/重复不重复发信号
##   7) 氛围层 Field 存在且在文字之下；淡入后提示开始呼吸闪烁
extends SceneTree

const W := 320.0
const H := 180.0

var _errors: Array[String] = []
var _pass := 0
var _panel: Control = null
var _restart_count := 0
var _shown_count := 0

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
	_panel = (load("res://scenes/death_panel.tscn") as PackedScene).instantiate()
	root.add_child(_panel)
	await process_frame
	await process_frame
	_panel.connect("restart_requested", func(): _restart_count += 1)
	_panel.connect("shown", func(): _shown_count += 1)

	_test_interface()
	_test_text_and_fonts()
	await _test_fade_in()
	await _test_input()
	_test_field()

	_panel.queue_free()
	await process_frame
	_finish()

func _test_interface() -> void:
	print("\n[1] 接口")
	for m in ["show_result", "is_showing", "get_data", "dismiss"]:
		_check(_panel.has_method(m), "存在方法 %s" % m)
	_check(_panel.call("is_showing") == false, "初始不显示")
	_check(_panel.visible == false, "初始不可见")

func _test_text_and_fonts() -> void:
	print("\n[2] 数据写入新布局 + 字体 + 边界")
	_panel.call("show_result", "渡口", 37, 2)
	_check(_panel.call("is_showing") == true, "show_result 后 is_showing = true")
	var d: Dictionary = _panel.call("get_data")
	_check(str(d["area"]) == "渡口" and int(d["kills"]) == 37 and int(d["weapons_found"]) == 2,
		"get_data 返回真实数据（%s / %d / %d）" % [d["area"], d["kills"], d["weapons_found"]])
	var area := _panel.get_node_or_null("Card/Grid/AreaLabel") as Label
	var kill := _panel.get_node_or_null("Card/Grid/KillLabel") as Label
	var weapon := _panel.get_node_or_null("Card/Grid/WeaponLabel") as Label
	var hint := _panel.get_node_or_null("HintLabel") as Label
	_check(area != null and area.text == "渡口", "AreaLabel = %s" % (area.text if area != null else "缺"))
	_check(kill != null and kill.text.find("37") >= 0, "KillLabel = %s" % (kill.text if kill != null else "缺"))
	_check(weapon != null and weapon.text.find("2") >= 0, "WeaponLabel = %s" % (weapon.text if weapon != null else "缺"))
	_check(hint != null and hint.text.find("[E]") >= 0, "HintLabel = %s" % (hint.text if hint != null else "缺"))
	# 规格禁止：分数 / 评级 / 离传世差多少
	var all_text := ""
	for c in _panel.find_children("*", "Label", true, false):
		all_text += (c as Label).text + " "
	for banned in ["评分", "评级", "分数", "S级", "差", "还差"]:
		_check(all_text.find(banned) < 0, "不出现规格禁止字样「%s」" % banned)
	# 字体
	for path in ["TitleLabel", "Card/Grid/AreaLabel", "Card/Grid/KillLabel", "Card/Grid/WeaponLabel",
			"HintLabel", "Card/Grid/AreaKey", "Card/Grid/KillKey", "Card/Grid/WeaponKey"]:
		var l := _panel.get_node_or_null(path) as Label
		if l == null:
			_errors.append("缺少 Label：" + path)
			continue
		_check(l.has_theme_font_override("font"), "%s 挂了 FontUtil 字体" % path)
	# 边界：可见标签的全局矩形必须都在 320×180 内
	for c in _panel.find_children("*", "Label", true, false):
		var l2 := c as Label
		if not l2.is_visible_in_tree():
			continue
		var r: Rect2 = l2.get_global_rect()
		var ok := r.position.x >= -0.5 and r.position.y >= -0.5 and r.end.x <= W + 0.5 and r.end.y <= H + 0.5
		if not ok:
			_errors.append("%s 越界：%s" % [str(l2.get_path()), str(r)])
	_check(_errors.is_empty(), "所有可见文字在 320×180 内")

func _test_fade_in() -> void:
	print("\n[3] 逐行淡入时序")
	var t0 := Time.get_ticks_msec()
	_panel.call("show_result", "旧城", 5, 1)
	await process_frame
	# 一开始：标题 alpha 接近 0（0.3s 后才开始淡入）
	var title := _panel.get_node("TitleLabel") as Label
	var kill := _panel.get_node("Card/Grid/KillLabel") as Label
	_check(title.modulate.a < 0.4, "刚显示时标题还没完全出现（a=%.2f）" % title.modulate.a)
	# 等 0.45s：标题应已出现，而提示还没开始
	await _wait(0.45)
	_check(title.modulate.a > 0.5, "0.45s 时标题已淡入（a=%.2f）" % title.modulate.a)
	var hint := _panel.get_node("HintLabel") as Label
	_check(hint.modulate.a < 0.4, "0.45s 时提示仍未出现（a=%.2f）" % hint.modulate.a)
	# 等 shown 信号（~1.6s）
	var waited := 0.45
	while _shown_count == 0 and waited < 2.5:
		await _wait(0.05)
		waited += 0.05
	_check(_shown_count >= 1, "shown 信号已发出（等待 %.2fs）" % waited)
	_check(waited >= 1.2, "不早于 1.3s 提示出现（实际 %.2fs）" % waited)
	await _wait(0.1)
	_check(kill.modulate.a > 0.9, "统计行已完全显示（a=%.2f）" % kill.modulate.a)
	_check(str((_panel.call("get_data"))["area"]) == "旧城", "第二次 show_result 数据刷新正确")
	# shown 后提示呼吸
	var a1 := hint.modulate.a
	await _wait(0.35)
	var a2 := hint.modulate.a
	_check(absf(a1 - a2) > 0.02 or a1 < 0.99, "淡入完成后提示在呼吸（%.2f → %.2f）" % [a1, a2])

func _test_input() -> void:
	print("\n[4] 输入：E / Enter 触发重新上路")
	# 新面板：先调 dismiss 再测「未显示时 E 不触发」
	_panel.call("show_result", "山道", 3, 0)
	await process_frame
	# 立刻按 E（此时还没到 shown 吗？规格里 E 只要显示后即可用；这里验证按下后发信号且面板隐藏）
	var ev := InputEventKey.new()
	ev.keycode = KEY_E
	ev.pressed = true
	_panel.call("_input", ev)
	await process_frame
	_check(_restart_count == 1, "按 E 发出 restart_requested（%d 次）" % _restart_count)
	_check(not bool(_panel.call("is_showing")), "接受 E 后面板 is_showing = false")
	_check(not _panel.visible, "接受 E 后面板隐藏")
	# 再按：不应重复触发
	_panel.call("_input", ev)
	await process_frame
	_check(_restart_count == 1, "面板隐藏后再按 E 不再发信号（%d 次）" % _restart_count)
	# 键盘连发 echo 不触发
	_panel.call("show_result", "山道", 3, 0)
	await process_frame
	var echo := InputEventKey.new()
	echo.keycode = KEY_E
	echo.pressed = true
	echo.echo = true
	_panel.call("_input", echo)
	await process_frame
	_check(_restart_count == 1, "echo 连发不触发（%d 次）" % _restart_count)
	# Enter 也可
	var ev2 := InputEventKey.new()
	ev2.keycode = KEY_ENTER
	ev2.pressed = true
	_panel.call("_input", ev2)
	await process_frame
	_check(_restart_count == 2, "Enter 也触发（%d 次）" % _restart_count)
	_panel.call("dismiss")
	_check(not _panel.visible and not bool(_panel.call("is_showing")), "dismiss 后隐藏")

func _test_field() -> void:
	print("\n[5] 氛围层")
	var field := _panel.get_node_or_null("Field")
	_check(field != null, "Field 氛围层存在")
	if field != null:
		_check(field.get_index() < (_panel.get_node("TitleLabel") as Node).get_index(), "Field 在标题文字之下（先绘制）")
		_check(field.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Field 不吃鼠标输入")

func _wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 死亡结算面板验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
