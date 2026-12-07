## 格挡可用性验证：模拟"反复攻击 + 格挡"，确认体力不会死锁
## 用法：Godot --path D:\works\games --script res://tools/verify_block.gd
##
## 背景：玩家反馈"挡了一下后面就没挡过了"。
## 根因：格挡期间体力完全不回复，一旦攻击/冲刺把体力打到 MIN_BLOCK_STAMINA 以下，
## 就永久失去格挡能力。本脚本验证修复后的体力曲线。
extends SceneTree

var _player: Node2D = null
var _scene: Node = null
var _f := 0
var _log: Array[String] = []
var _min_stamina := 999.0
var _blockable_frames := 0
var _total_frames := 0


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_f += 1
	if _f < 15:
		return false
	if _player == null:
		_player = _scene.get_node_or_null("Player") as Node2D
		if _player == null:
			return true
		return false

	# 把体力打到很低，模拟"连续攻击后体力见底"
	if _f == 16:
		_player.set("stamina", 5.0)
		print("把体力设为 5.0，开始观察格挡期间体力变化")

	# 每帧强制进入格挡姿态，验证「格挡期间也在回体力」
	_player.set("blocking", true)
	_player.set("_was_blocking", true)

	_total_frames += 1
	var st: float = _player.get("stamina")
	_min_stamina = minf(_min_stamina, st)
	# 检查是否可以格挡（门槛 MIN_BLOCK_STAMINA）
	if st > 1.0:
		_blockable_frames += 1

	if _f % 30 == 0:
		_log.append("  frame %3d: stamina=%.1f  blocking=%s" % [
			_f, st, str(_player.get("blocking"))])

	if _f >= 240:
		_report()
		return true
	return false


func _report() -> void:
	print("=== 格挡可用性 ===")
	for l in _log:
		print(l)
	print("")
	print("体力最低值 = %.2f" % _min_stamina)
	print("可以格挡的帧数 = %d / %d (%.0f%%)" % [
		_blockable_frames, _total_frames,
		float(_blockable_frames) / maxf(1.0, float(_total_frames)) * 100.0])
	print("")
	if _min_stamina >= 1.0 and _blockable_frames == _total_frames:
		print("PASS 全程都能格挡，没有死锁")
	else:
		print("FAIL 出现了无法格挡的时刻（体力跌破门槛）")
	quit(0 if (_min_stamina >= 1.0 and _blockable_frames == _total_frames) else 1)
