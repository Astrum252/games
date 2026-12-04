extends SceneTree
# 离屏截图工具：从渲染缓冲直接取图，不受窗口遮挡影响
# 用法：
#   Godot --path D:\works\games --script res://tools/capture.gd -- --scene=res://scenes/main.tscn --out=D:\works\games\_shots\a.png --frames=90

var _target: String = "res://scenes/main.tscn"
var _out: String = "user://shot.png"
var _wait: int = 90
var _frames: int = 0
var _done: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			_target = a.substr(8)
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--frames="):
			_wait = int(a.substr(9))
	var ps: PackedScene = load(_target)
	if ps == null:
		printerr("cannot load scene: " + _target)
		quit(1)
		return
	root.add_child(ps.instantiate())


func _process(_delta: float) -> bool:
	_frames += 1
	if _done:
		return true
	if _frames >= _wait:
		_done = true
		var img: Image = root.get_texture().get_image()
		if img == null:
			printerr("no image")
			return true
		var err: int = img.save_png(_out)
		if err != OK:
			printerr("save failed err=" + str(err) + " path=" + _out)
		else:
			print("SAVED " + _out + " " + str(img.get_width()) + "x" + str(img.get_height()))
	return false
