## 验证相机跟随：让玩家移动，看相机是否跟着走
## 用法：Godot --path D:\works\games --script res://tools/verify_camera_follow.gd
##
## 关键：跟随逻辑在 battle.gd 的 _physics_process 里，所以本脚本也必须按物理帧推进，
## 用 _process 计数会得到一个"相机没动"的假结论（踩过）。
extends SceneTree

var _scene: Node = null
var _player: Node2D = null
var _camera: Camera2D = null
var _step := 0
var _phys := 0
var _outdir := "D:/works/games/_shots/cam/"
var _log: Array[String] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(_outdir)
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)


# 物理帧：驱动 battle.gd 的相机跟随
func _physics_process(_delta: float) -> bool:
	_phys += 1
	return _drive()


# 渲染帧：只负责截图（此时物理已经推进过）
func _process(_delta: float) -> bool:
	return false


func _drive() -> bool:
	if _scene == null:
		return true
	if _player == null:
		_player = _scene.get_node_or_null("Player") as Node2D
		_camera = _scene.get_node_or_null("Camera2D") as Camera2D
		if _player == null or _camera == null:
			printerr("player or camera missing")
			return true
		return false

	match _step:
		0:
			if _phys < 5:
				return false
			_record("0_initial")
			_player.global_position = Vector2(160, 90) + Vector2(70, 0)
			_step = 1
			_phys = 0
		1:
			if _phys < 45:
				return false
			_record("1_right")
			_player.global_position = Vector2(160, 90) + Vector2(70, 45)
			_step = 2
			_phys = 0
		2:
			if _phys < 45:
				return false
			_record("2_settled")
			_report()
			return true
	return false


func _record(tag: String) -> void:
	var p := _player.global_position
	var c := _camera.global_position
	_log.append("%-12s player=(%6.1f,%6.1f)  camera=(%6.1f,%6.1f)  距离=%.2f" % [
		tag, p.x, p.y, c.x, c.y, p.distance_to(c)])
	# headless（dummy 渲染）下 root.get_texture() 无纹理，调用会刷 ERROR: texture_2d_get；只在真实渲染时截图
	if DisplayServer.get_name() == "headless":
		return
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png(_outdir + tag + ".png")


func _report() -> void:
	print("=== 相机跟随验证 ===")
	for l in _log:
		print("  ", l)
	var p := _player.global_position
	var c := _camera.global_position
	var d := p.distance_to(c)
	print("")
	if d < 3.0:
		print("PASS 相机已跟到玩家身上（距离 %.2f < 3）" % d)
	else:
		print("FAIL 相机没跟上（距离 %.2f >= 3）—— 玩家会走出视野" % d)
	quit(0 if d < 3.0 else 1)
