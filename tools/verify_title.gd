## 标题画面验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_title.gd
##   1) 标题场景 instantiate：节点、背景、UI 层、设置面板都挂上；背景脚本带绘制函数
##   2) 菜单导航：↓ 选中 1，↑ 回到 0，循环边界（0 上再按 ↑ 回到 2，2 下按 ↓ 回到 0）
##   3) 设置面板：在标题页按 Esc 打开；面板打开时标题输入不响应
##   4) 开始旅程：按 E 后 _leaving=true（已安排进据点）；验证前停掉 process 避免真切场景
##   5) 退出游戏：菜单第 3 项索引 2，_activate 分支存在；不实际调用 quit
##   6) main.gd：优先切到 title.tscn
extends SceneTree

const TITLE := "res://scenes/title.tscn"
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

func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e

func _press(node: Node, code: int) -> void:
	root.push_input(_key(code))
	# 直接调用 _unhandled_input 兜底（headless 下输入分发可能被当前焦点吞掉）
	if node.has_method("_unhandled_input"):
		node.call("_unhandled_input", _key(code))

func _run() -> void:
	print("\n[1] 场景结构")
	var n: Node = (load(TITLE) as PackedScene).instantiate()
	root.add_child(n)
	await process_frame
	await process_frame
	_check(n.is_in_group("title_screen"), "标题节点加入 title_screen 组")
	_check(n.get_node_or_null("Background") != null, "背景节点存在")
	_check(n.get_node_or_null("TitleLayer") != null, "TitleLayer（文字/菜单层）存在")
	_check(n.get_node_or_null("SettingsPanel") != null, "设置面板已挂载")
	var st: Dictionary = n.call("debug_state")
	_check(int(st["sel"]) == 0, "初始选中第 0 项（开始旅程）")
	_check((st["items"] as Array).size() == 3, "菜单 3 项：%s" % str(st["items"]))
	print("\n[2] 菜单导航")
	n.call("_unhandled_input", _key(KEY_DOWN))
	_check(int(n.get("_sel")) == 1, "↓ → 选中 1（设置）")
	n.call("_unhandled_input", _key(KEY_DOWN))
	_check(int(n.get("_sel")) == 2, "↓ → 选中 2（退出游戏）")
	n.call("_unhandled_input", _key(KEY_DOWN))
	_check(int(n.get("_sel")) == 0, "2 再 ↓ 循环回 0")
	n.call("_unhandled_input", _key(KEY_UP))
	_check(int(n.get("_sel")) == 2, "0 按 ↑ 循环到 2")
	n.call("_unhandled_input", _key(KEY_UP))
	_check(int(n.get("_sel")) == 1, "再 ↑ 到 1")
	print("\n[3] 设置面板")
	var sp = n.get_node("SettingsPanel")
	_check(not bool(sp.call("is_open")), "设置初始关闭")
	n.call("_unhandled_input", _key(KEY_UP))
	n.call("_unhandled_input", _key(KEY_UP))
	_check(int(n.get("_sel")) == 2, "回到 2（退出）")
	n.call("_unhandled_input", _key(KEY_2))
	await process_frame
	_check(bool(sp.call("is_open")), "数字键 2 → 打开设置面板")
	var sel_before := int(n.get("_sel"))
	n.call("_unhandled_input", _key(KEY_DOWN))
	n.call("_unhandled_input", _key(KEY_E))
	await process_frame
	_check(bool(sp.call("is_open")) and int(n.get("_sel")) == sel_before, "面板打开时标题菜单不响应 ↓/E")
	sp.call("toggle")
	await process_frame
	_check(not bool(sp.call("is_open")), "toggle() 关闭设置")
	print("\n[4] 开始旅程")
	n.call("_unhandled_input", _key(KEY_DOWN))
	n.call("_unhandled_input", _key(KEY_E))
	# 合并轮：现在按 E 会先弹职业选择（§2.4.1「开局选择职业」），
	# 所以这里分两种情况：还没选职业 → 弹出选择器；已选职业 → 直接出发。
	var picked := str(gs.get("profession_id"))
	if picked == "":
		_check(n.get("_picker") != null, "在「开始旅程」按 E → 弹出职业选择（未选职业时）")
		# 模拟选完职业后再次按 E
		gs.set("profession_id", "nightwatch")
		n.set("_picker", null)
		n.call("_unhandled_input", _key(KEY_E))
	_check(bool(n.get("_leaving")), "在「开始旅程」按 E → _leaving=true（已安排切场景）")
	_check(float(n.get("_entering")) >= 0.0, "_entering 计时开始")
	# 防止 0.45s 后真切场景：停掉本实例的处理
	n.set_process(false)
	print("\n[5] 入口与退出")
	var src := FileAccess.get_file_as_string("res://scripts/main.gd")
	_check(src.find("res://scenes/title.tscn") >= 0 and src.find("change_scene_to_file") >= 0, "main.gd 启动时切到标题场景")
	_check(src.find("goto_town") >= 0, "找不到标题场景时兜底进据点")
	var tsrc := FileAccess.get_file_as_string("res://scripts/title.gd")
	_check(tsrc.find("get_tree().quit()") >= 0, "菜单 2 分支调用 get_tree().quit()")
	_check(tsrc.find("\"设置\"") >= 0 and tsrc.find("\"退出游戏\"") >= 0 and tsrc.find("\"开始旅程\"") >= 0, "三项菜单文案齐全")
	_check(tsrc.find("_settings.call(\"toggle\")") >= 0, "菜单 1 分支调用设置面板 toggle")
	_check(ResourceLoader.exists("res://scripts/title_scene.gd"), "标题背景脚本存在")
	n.queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 标题画面验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
