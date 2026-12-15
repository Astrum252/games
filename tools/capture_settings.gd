## 设置面板截图（2026-12-15）
## 用法：Godot --path D:\works\games --script res://tools/capture_settings.gd
## 在真实营地场景上按 Esc 打开设置面板，截图为 _shots/settings_panel.png
extends SceneTree

const OUT := "D:/works/games/_shots/settings_panel.png"
var _camp: Node = null
var _frames := 0

func _initialize() -> void:
	_camp = load("res://scenes/camp.tscn").instantiate()
	root.add_child(_camp)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 6:
		var panels := get_nodes_in_group("settings_panel")
		if panels.size() > 0:
			var ev := InputEventKey.new()
			ev.keycode = KEY_ESCAPE
			ev.pressed = true
			panels[0].call("_input", ev)
			# 选到全屏一行让两种值都展示出来
			var ev2 := InputEventKey.new()
			ev2.keycode = KEY_DOWN
			ev2.pressed = true
			panels[0].call("_input", ev2)
	if _frames >= 24:
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT)
		print("SAVED ", OUT)
		return true
	return false
