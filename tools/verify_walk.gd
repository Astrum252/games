## 实机漫游验证：让玩家走一段，沿途截图，确认相机跟随 + 地图滚动 + 背景连续
## 用法：Godot --path <项目根> --script res://tools/verify_walk.gd
##
## 【美术第五轮修正】原来的断言是「玩家与相机的距离 < 15px」。
## 但战场 960×360、视口 320×180，相机中心被钳在 [160,800]×[90,270] 内，
## 而本测试最后一步把玩家瞬移到 y=320 —— 那已经超出相机能到达的中心范围，
## 相机永远差 50px，断言必然失败。这不是相机 bug，是断言写错了。
##
## 现在改成断言「相机收敛到它*应该*在的位置」：
##   expected = clamp(player, world_min, world_max)
## 即：玩家在相机可达范围内时，相机应当贴着玩家；
##     玩家跑到地图边缘外时，相机应当贴在地图边缘 —— 两者都正确。
extends SceneTree

var _scene: Node = null
var _player: Node2D = null
var _camera: Camera2D = null
var _step := 0
var _phys := 0
var _outdir := "res://_shots/walk/"
var _log: Array[String] = []
var _worst := 0.0          # 全程最差「相机与应有位置的偏差」
var _shots: Array[String] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_outdir))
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
				_step = 1
				_phys = 0
		1:
			if _phys == 20:
				_shot("1_right")
			if _phys == 80:
				_player.global_position += Vector2(-180, 140)
			if _phys >= 120:
				_step = 2
				_phys = 0
		2:
			if _phys == 20:
				_shot("2_bottomleft")
			if _phys >= 60:
				_report()
				return true
	return false


## 相机此刻「应该」在的位置：玩家坐标按战场边界钳制后的结果。
## 与 battle.gd::_update_camera_follow 的钳制算法保持一致。
func _expected_camera() -> Vector2:
	var vp := Vector2(320, 180)
	var half := vp * 0.5
	var world_w := float(_scene.get("WORLD_W"))
	var world_h := float(_scene.get("WORLD_H"))
	var world_min := half
	var world_max := Vector2(world_w, world_h) - half
	var t := _player.global_position
	if world_max.x > world_min.x:
		t.x = clampf(t.x, world_min.x, world_max.x)
	if world_max.y > world_min.y:
		t.y = clampf(t.y, world_min.y, world_max.y)
	return t


func _shot(tag: String) -> void:
	var p := _player.global_position
	var c := _camera.global_position
	var want := _expected_camera()
	var err := c.distance_to(want)
	_worst = maxf(_worst, err)
	_log.append("%-13s player=(%6.1f,%6.1f) camera=(%6.1f,%6.1f) 应到=(%6.1f,%6.1f) 偏差=%.1f"
		% [tag, p.x, p.y, c.x, c.y, want.x, want.y, err])
	var img: Image = root.get_texture().get_image()
	if img != null:
		var path := _outdir + tag + ".png"
		img.save_png(ProjectSettings.globalize_path(path))
		_shots.append(path)


func _report() -> void:
	print("=== 漫游验证 ===")
	for l in _log:
		print("  ", l)
	print("  截图：%s" % "、".join(_shots))
	print("")
	# 相机是平滑跟随（lerp，约 0.12s 追上），瞬移后需要几帧收敛。
	# 这里检查的是「最终停在正确位置」，容差 6px 足以吸收 lerp 残差，
	# 又能抓住真正的脱队（比如钳制失效、跟随目标写错）。
	if _worst <= 6.0:
		print("PASS 相机跟随正确（全程最大偏差 %.2f，含边界钳制场景）" % _worst)
		quit(0)
	else:
		print("FAIL 相机没有停在应有位置（最大偏差 %.2f）" % _worst)
		quit(1)
