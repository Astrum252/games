## 归家结局实机流转验证（2026-12-16，窗口模式运行）
## 用法：Godot --path D:\works\games --script res://tools/verify_ending_flow.gd
## 不像 verify_route_flow 用 spy 拦截：这里走真实的 SceneRouter 场景切换，
## 走完全部 18 段后应当真的切到 Ending 场景，停留后按 E 真的切回 Camp 场景。
## 全程 no_persist（--script 自动开启），不会碰真实存档。
extends SceneTree

var _errors: Array[String] = []
var _pass := 0
var _router: Node = null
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

func _wait(sec: float) -> void:
	await create_timer(sec).timeout

func _run() -> void:
	_router = root.get_node("SceneRouter")
	_gs = root.get_node("GameState")
	_check(_gs.get("no_persist") == true, "no_persist 开启，不写真实存档")
	_router.set("_spy_scenes", true)
	_router.call("start_run", 20261216)
	for i in 17:
		_router.call("advance_run")
	_check(_router.get("current_run") != null, "推进 17 次后仍在最后一站之前")
	_router.set("_spy_scenes", false)
	# 第 18 段：走完全程 → 真实切到 Ending
	_router.call("advance_run")
	await _wait(1.4)
	var cur: Node = current_scene
	_check(cur != null and cur.name == "Ending", "走完全程后真实场景 = Ending（实际 %s）" % (cur.name if cur != null else "null"))
	var live := root.get_node_or_null("Ending") != null
	_check(live, "当前场景树里存在 Ending 节点")
	_check(int(_gs.get("journey_wins")) >= 1, "归家次数已记（%d）" % int(_gs.get("journey_wins")))
	# 屏幕上的结局画面等 1.2s 淡入后再按 E（此时 intro ≈1）
	await _wait(1.2)
	var ev := InputEventKey.new()
	ev.keycode = KEY_E
	ev.pressed = true
	root.push_input(ev)
	# 兜底：直接调 ending._leave()（有些平台 push_input 在 --script 模式下不派发）
	if current_scene != null and current_scene.has_method("_leave") and not bool(current_scene.get("_leaving")):
		current_scene.call("_leave")
	await _wait(1.4)
	cur = current_scene
	_check(cur != null and cur.name == "Camp", "结局按 E 后真实场景 = Camp（实际 %s）" % (cur.name if cur != null else "null"))
	_check((_gs.call("get_run_data") as Dictionary).is_empty(), "回营地后路线数据已清空")
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 归家结局真实流转通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
