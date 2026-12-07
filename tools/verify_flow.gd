## 全流程贯通验证：从营地出发，走完 18 段，看是否真的能推进
## 用法：Godot --path D:\works\games --script res://tools/verify_flow.gd
##
## 这是最关键的一条验证：之前只验过"数据能生成"，没验过"真能一段段走完"。
extends SceneTree

var _log: Array[String] = []


func _initialize() -> void:
	var RunGen := load("res://scripts/run_generator.gd")
	if RunGen == null:
		printerr("run_generator 加载失败")
		quit(1)
		return

	# 模拟 SceneRouter 的真实流程（不切场景，只走生成器）
	var run = RunGen.new()
	var seed_value := 20241207
	run.generate_run(seed_val(seed_value))

	var total := 0
	var combat := 0
	var pickup := 0
	var areas_seen: Array = []

	while true:
		var cfg: Dictionary = run.push_current_encounter()
		if cfg.is_empty():
			break
		total += 1
		var aid := str(cfg.get("area_id", "?"))
		var tpl := str(cfg.get("template", ""))
		var enemies: Array = cfg.get("enemies", [])
		var stype := str(cfg.get("segment_type", "combat"))
		if stype == "combat":
			combat += 1
		else:
			pickup += 1
		if areas_seen.is_empty() or areas_seen[-1] != aid:
			areas_seen.append(aid)
		_log.append("%2d. %-9s %-6s %-4s 敌人%d" % [total, aid, tpl, stype, enemies.size()])

		run.advance_current_segment()
		if run.is_finished():
			break

	print("=== 全流程贯通 ===")
	for l in _log:
		print("  ", l)
	print("")
	print("总片段 %d（战斗 %d / 拾取 %d）" % [total, combat, pickup])
	print("地点序列: ", " -> ".join(areas_seen))

	var errors: Array[String] = []
	if total != 18:
		errors.append("片段数 %d，应为 18（6 地点 × 3 段）" % total)
	if areas_seen.size() != 6:
		errors.append("地点数 %d，应为 6" % areas_seen.size())
	if combat == 0:
		errors.append("没有战斗段")
	# 难度必须单调递增
	var hp_seq: Array = []
	for a in run.areas:
		hp_seq.append(float(a.hp_mult))
	for i in range(1, hp_seq.size()):
		if hp_seq[i] < hp_seq[i - 1]:
			errors.append("难度倒挂：第 %d 地点 hp_mult %s < 前一个 %s" % [
				i + 1, str(hp_seq[i]), str(hp_seq[i - 1])])

	print("")
	if errors.is_empty():
		print("=== 全流程贯通，可玩 ===")
	else:
		for e in errors:
			print("  X ", e)
	quit(0 if errors.is_empty() else 1)


func seed_val(v: int) -> int:
	return v
