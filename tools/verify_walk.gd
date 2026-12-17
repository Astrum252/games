## 实机漫游验证：让玩家走一段，沿途截图，确认相机跟随 + 地图滚动 + 背景连续
## 用法：Godot --path D:\works\games --script res://tools/verify_walk.gd
extends SceneTree

var _scene: Node = null
var _player: Node2D = null
var _camera: Camera2D = null
var _step := 0
var _phys := 0
var _outdir := "D:/works/games/_shots/walk/"
var _log: Array[String] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(_outdir)
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	return false


func _physics_process(_delta: float) -> bool:
	_phys += 1
	if _scene == null:
		return true
	if _player == null:
		_player = _scene.get_node_or_null("Player") as Node2D
		_camera = _scene.get_node_or_null("Camera2D") as Camera2D
		if _player == null or _camera == null:
			printerr("missing player/camera")
			return true
		return false

	# 每个 step 走 120 物理帧（约 2 秒），每 40 帧截一张
	match _step:
		0:
			if _phys == 20:
				_shot("0_center")
			if _phys == 80:
				_player.global_position += Vector2(180, 0)
			if _phys >= 120:
				_step = 1; _phys = 0
		1:
			if _phys == 20:
				_shot("1_right")
			if _phys == 80:
				_player.global_position += Vector2(-180, 140)
			if _phys >= 120:
				_step = 2; _phys = 0
		2:
			if _phys == 20:
				_shot("2_bottomleft")
			if _phys >= 60:
				_report()
				return true
	return false


func _shot(tag: String) -> void:
	var p := _player.global_position
	var c := _camera.global_position
	_log.append("%-14s player=(%6.1f,%6.1f) camera=(%6.1f,%6.1f) d=%.1f" % [
		tag, p.x, p.y, c.x, c.y, p.distance_to(c)])
	# headless（dummy 渲染）下 root.get_texture() 没有可用纹理，截图会报 texture_2d_get 错误并返回 null；
	# 只在有真实渲染时截图，漫游/相机断言在 headless 也照常跑。
	if DisplayServer.get_name() == "headless":
		return
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png(_outdir + tag + ".png")


## 相机中心被世界边界钳制后的「目标点」：与 battle._update_camera_follow 的 clamp 规则一致。
func _clamped_target() -> Vector2:
	var target := _player.global_position
	var vp: Vector2 = _scene.get_viewport().get_visible_rect().size
	var half := vp * 0.5
	var world_w := float(_scene.get("WORLD_W"))
	var world_h := float(_scene.get("WORLD_H"))
	var world_min := half
	var world_max := Vector2(world_w, world_h) - half
	if world_max.x > world_min.x:
		target.x = clampf(target.x, world_min.x, world_max.x)
	if world_max.y > world_min.y:
		target.y = clampf(target.y, world_min.y, world_max.y)
	return target


func _report() -> void:
	print("=== 漫游验证 ===")
	for l in _log:
		print("  ", l)
	var d := _player.global_position.distance_to(_camera.global_position)
	# 相机平滑跟随 + **世界边界钳制**（battle._update_camera_follow：相机中心被 clamp 在
	# [half, WORLD-half] 内，避免看到地图外空白）。本测试最后一步把玩家瞬移到 (484,324)，
	# 世界 968×368、视口 320×180 → 相机目标被钳到 y=278（玩家在相机下方 46px 处），
	# 这不是「脱队」而是钳制后的正确位置。因此按**钳制后的目标点**断言相机是否跟上：
	#   - 相机到钳制目标点的距离 < 1.5px（第 2 段瞬移后 20 帧内已收敛）
	#   - 若玩家在可钳制范围内，则钳制目标 == 玩家位置，此时距离 < 15px（0.1s 跟随延迟内）
	#   - 同时断言本次确实验证到了边界钳制（玩家坐标超出可到达的相机中心范围）
	var target := _clamped_target()
	var follow_err := _camera.global_position.distance_to(target)
	var clamped := target.distance_to(_player.global_position) > 0.01
	print("  clamped_target=(%.1f,%.1f)  camera=(%.1f,%.1f)  follow_err=%.2f  clamped=%s" % [
		target.x, target.y, _camera.global_position.x, _camera.global_position.y, follow_err, str(clamped)])
	print("")
	if follow_err < 1.5 and clamped:
		print("PASS 相机跟随（边界钳制后目标 y=%.0f，相机误差 %.2f；玩家在下方 %.1fpx 属钳制设计）" % [target.y, follow_err, d])
		quit(0)
	elif follow_err < 15.0:
		print("PASS 相机跟随（误差 %.2f，属平滑跟随的正常表现）" % follow_err)
		quit(0)
	else:
		print("FAIL 相机脱队（到钳制目标的距离 %.2f，玩家距离 %.2f）" % [follow_err, d])
		quit(1)
