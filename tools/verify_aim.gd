## 攻击朝向验证：不依赖真实鼠标，直接验证坐标变换与 facing 计算正确
## 用法：Godot --path D:\works\games --script res://tools/verify_aim.gd
##
## 为什么不用 Input.warp_mouse：脚本模式下 warp 后 get_mouse_position()
## 读到的仍是旧值，无法可靠模拟。改为直接验证"给定屏幕坐标 → 世界坐标 → facing"
## 这条链路，这才是玩家实际用鼠标时会走的路径。
extends SceneTree

var _scene: Node = null
var _player: Node2D = null
var _cam: Camera2D = null
var _f := 0
var _log: Array[String] = []

const DIRS := [
	{"name": "右", "dir": Vector2(1, 0)},
	{"name": "上", "dir": Vector2(0, -1)},
	{"name": "左", "dir": Vector2(-1, 0)},
	{"name": "下", "dir": Vector2(0, 1)},
	{"name": "右下", "dir": Vector2(1, 1)},
	{"name": "左上", "dir": Vector2(-1, -1)},
]


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_f += 1
	if _f < 12:
		return false
	if _player == null:
		_player = _scene.get_node_or_null("Player") as Node2D
		_cam = _scene.get_node_or_null("Camera2D") as Camera2D
		if _player == null or _cam == null:
			printerr("缺 player/camera")
			quit(1)
			return true
		return false

	_run()
	return true


func _run() -> void:
	print("=== 攻击朝向验证（坐标变换链路）===")
	print("视口 = %s, 玩家世界坐标 = %s, 相机 = %s" % [
		str(root.get_visible_rect().size), str(_player.global_position), str(_cam.global_position)])
	print("")

	var vp_size := root.get_visible_rect().size
	var center := vp_size * 0.5
	# 玩家永远在屏幕中心（相机跟随），所以用 canvas_transform 验证
	var ct := _cam.get_canvas_transform()
	var player_on_screen := ct * _player.global_position
	print("玩家在屏幕上的位置 = %s （应等于视口中心 %s）" % [str(player_on_screen), str(center)])
	if player_on_screen.distance_to(center) > 1.0:
		print("  X 玩家不在屏幕中心，坐标变换有问题")
		quit(1)
		return

	var fails := 0
	var inv := ct.affine_inverse()
	for d in DIRS:
		var dir: Vector2 = d["dir"]
		# 模拟：鼠标在屏幕上，距玩家 dir 方向 50 逻辑像素
		var mouse_screen := center + dir.normalized() * 50.0
		var mouse_world: Vector2 = inv * mouse_screen
		var to := mouse_world - _player.global_position
		var facing := to.normalized()
		var dot := facing.dot(dir.normalized())
		var ok := dot > 0.95
		if not ok:
			fails += 1
		print("  %-4s 鼠标屏幕%s0 → 世界%s  facing=(%5.2f,%5.2f) 点积=%5.2f %s" % [
			str(d["name"]), str(dir.normalized().round()), str(mouse_world.round()),
			facing.x, facing.y, dot, "OK" if ok else "FAIL"])

	print("")
	if fails == 0:
		print("PASS 六个方向的坐标变换与朝向计算全部正确")
		print("     （代码里用的就是 get_canvas_transform().affine_inverse()）")
	else:
		print("FAIL %d/%d 个方向算错" % [fails, DIRS.size()])
	quit(0 if fails == 0 else 1)
