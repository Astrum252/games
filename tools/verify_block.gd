## 格挡相关数值验证
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_block.gd
##
## 说明：无法在脚本里模拟真实鼠标右键（Input 在 --script 模式下收不到
## 真实的 MOUSE_BUTTON_RIGHT 状态），所以这里验证**数值与逻辑**而非端到端。
## 端到端由玩家实机验收。
extends SceneTree


func _initialize() -> void:
	var P = load("res://scripts/player.gd")
	if P == null:
		printerr("player.gd 加载失败")
		quit(1)
		return

	var errs: Array[String] = []

	# 1. 格挡移速必须够用（能边走边挡）
	var normal := float(P.SPEED)
	var block := float(P.BLOCK_SPEED)
	var ratio := block / normal
	print("=== 格挡移速 ===")
	print("  正常 %.1f / 格挡 %.1f → %.0f%%" % [normal, block, ratio * 100.0])
	if ratio < 0.6:
		errs.append("格挡移速只有 %.0f%%，太慢，无法边移动边格挡" % (ratio * 100.0))
	elif ratio > 0.95:
		errs.append("格挡移速 %.0f%%，几乎没减速，格挡没有代价" % (ratio * 100.0))
	else:
		print("  OK 在 60%~95% 之间，能走位且保留代价")

	# 2. 格挡期间体力要能回（否则长按会死锁）
	var regen := float(P.STAMINA_REGEN)
	var bmult := float(P.BLOCK_REGEN_MULT)
	print("")
	print("=== 格挡期间体力回复 ===")
	print("  裸奔 %.1f/s / 格挡 %.1f/s" % [regen, regen * bmult])
	if bmult <= 0.0:
		errs.append("格挡期间体力完全不回 → 长按格挡会死锁")
	else:
		print("  OK 格挡时按 %.0f%% 速度回复" % (bmult * 100.0))

	# 3. 格挡不要求 idle（否则走着就挡不了）
	var src := FileAccess.get_file_as_string("res://scripts/player.gd")
	if src.contains('blocking = (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)\n\t\tand _state == "idle"'):
		errs.append("格挡仍然要求 state==idle → 移动时无法格挡")
	else:
		print("")
		print("=== 格挡状态条件 ===")
		print("  OK 不要求 idle，行走中可格挡")

	print("")
	if errs.is_empty():
		print("=== 全部通过 ===")
	else:
		for e in errs:
			print("  X ", e)
	quit(0 if errs.is_empty() else 1)
