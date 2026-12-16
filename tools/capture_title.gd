## 标题画面截图（2026-12-16）
## 用法：Godot --path D:\works\games --rendering-driver vulkan --script res://tools/capture_title.gd
## 输出：_shots/title_screen.png（主菜单）与 _shots/title_settings.png（在标题页打开设置）
extends SceneTree

const OUT1 := "D:/works/games/_shots/title_screen.png"
const OUT2 := "D:/works/games/_shots/title_settings.png"
var _node: Node = null
var _frames := 0
var _shot1 := false
var _pressed := false

func _initialize() -> void:
	_node = (load("res://scenes/title.tscn") as PackedScene).instantiate()
	root.add_child(_node)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 80 and not _shot1:
		_shot1 = true
		var img: Image = root.get_texture().get_image()
		if img != null:
			img.save_png(OUT1)
			print("SAVED ", OUT1)
		# 打开设置面板
		root.push_input(_key(KEY_ESCAPE))
		_pressed = true
	if _frames == 110 and _pressed:
		_pressed = false
		var img2: Image = root.get_texture().get_image()
		if img2 != null:
			img2.save_png(OUT2)
			print("SAVED ", OUT2)
		return true
	return false

func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e
