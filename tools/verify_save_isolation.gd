## 存档隔离回归验证（2026-12-16 事故后新增）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_save_isolation.gd
## 事故：测试曾在 GameState._ready() 之前、或临时把 no_persist=false 时调用写档接口，
##      把玩家真实存档 save_main*.json 覆盖成空档。
## 本测试验证：工具运行时，即使在 _initialize 阶段（autoload 的 _ready 尚未执行）
## 直接调用写档接口，也绝不会改动磁盘上的 save_main*.json / save.json。
extends SceneTree

var _errors: Array[String] = []

func _initialize() -> void:
	# 注意：这里同步执行，GameState._ready 可能还没跑过——正是事故发生的窗口
	var dir := ProjectSettings.globalize_path("user://")
	var snap := {}
	for nm in ["save_main.json", "save_main.bak.json", "save_main.bak2.json", "save.json"]:
		var p: String = dir + str(nm)
		if FileAccess.file_exists(p):
			snap[nm] = FileAccess.get_file_as_string(p)
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		_errors.append("无 GameState autoload")
		_finish(snap, dir)
		return
	var early_np = gs.get("no_persist")
	if not bool(early_np):
		_errors.append("autoload 尚未 _ready 时 no_persist 应为 true（默认拒绝落盘），实际 %s" % str(early_np))
	else:
		print("  OK   启动早期（_ready 之前）no_persist 默认 = true")
	# 事故路径 1：早期直接写档
	gs.call("add_materials", 1)
	gs.call("add_corpse", {"area_id": "__isolation_probe__", "x": 1.0, "y": 1.0, "weapon_id": "machete", "quality_id": "rough", "kills": 1, "run_index": 1})
	call_deferred("_after_ready", snap, dir)

func _after_ready(snap: Dictionary, dir: String) -> void:
	await process_frame
	await process_frame
	var gs = root.get_node("GameState")
	if not bool(gs.get("no_persist")):
		_errors.append("--script 工具态 _ready 后 no_persist 应为 true")
	else:
		print("  OK   _ready 之后工具态 no_persist 仍为 true")
	if not bool(gs.get("tool_mode")):
		_errors.append("_ready 之后 tool_mode 应为 true")
	else:
		print("  OK   tool_mode = true（设置面板据此不写 settings.cfg）")
	# 事故路径 2：工具态下继续写档（模拟 add_materials / upgrade / record_journey 等真实写档接口）
	gs.call("record_journey")
	gs.call("add_materials", 1)
	# 对比磁盘文件
	var changed := []
	for nm in snap.keys():
		var p: String = dir + str(nm)
		if not FileAccess.file_exists(p):
			changed.append(str(nm) + "(被删除)")
		elif FileAccess.get_file_as_string(p) != str(snap[nm]):
			changed.append(str(nm))
	if changed.is_empty():
		print("  OK   工具运行期间真实存档 4 个文件逐字节未变")
	else:
		_errors.append("工具运行改动了真实存档：%s" % ", ".join(changed))
	# 源码防线：save_game 必须同时检查 _persist_ready
	var src := FileAccess.get_file_as_string("res://scripts/game_state.gd")
	if src.find("if _loading or no_persist or not _persist_ready:") >= 0 and src.find("var no_persist: bool = true") >= 0:
		print("  OK   save_game 三重闸就位（默认 true / tool_mode / _persist_ready）")
	else:
		_errors.append("save_game 的保护闸不完整")
	# verify_settings 不得再改 no_persist
	var st := FileAccess.get_file_as_string("res://tools/verify_settings.gd")
	if st.find('_gs.set("no_persist", false)') < 0 and st.find("allow_tool_persistence") >= 0:
		print("  OK   verify_settings 只用自带的 allow_tool_persistence，不碰 no_persist")
	else:
		_errors.append("verify_settings 还在关 no_persist")
	_finish(snap, dir, true)

func _finish(snap: Dictionary, dir: String, skip_check: bool = false) -> void:
	if not skip_check:
		var changed := []
		for nm in snap.keys():
			var p: String = dir + str(nm)
			if not FileAccess.file_exists(p) or FileAccess.get_file_as_string(p) != str(snap[nm]):
				changed.append(str(nm))
		if changed.is_empty():
			print("  OK   早期写档未改动真实存档：%s" % ", ".join(snap.keys()))
		else:
			_errors.append("早期写档改动了：%s" % ", ".join(changed))
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 存档隔离验证全部通过")
	else:
		print("FAIL: %s" % str(_errors))
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
