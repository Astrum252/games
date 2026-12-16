## 归家结局截图（2026-12-16）
## 用法：Godot --path D:\works\games --script res://tools/capture_ending.gd
## 输出：_shots/ending_screen.png
## 用一份预置的本局摘要（不改存档）渲染结局画面并截图
extends SceneTree

const OUT := "D:/works/games/_shots/ending_screen.png"
var _node: Node = null
var _frames := 0

func _initialize() -> void:
	var gs := root.get_node("GameState")
	gs.set("last_run_summary", {
		"kills": 156, "time_sec": 754.0, "segments": 18, "areas": 6,
		"boons": "刃锋×2 铁骨×1 疾风×1 断头台×1 掠影×2", "journeys": 1,
	})
	gs.set("journey_wins", 1)
	_node = (load("res://scenes/ending.tscn") as PackedScene).instantiate()
	root.add_child(_node)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames >= 95:
		var img: Image = root.get_texture().get_image()
		if img != null:
			img.save_png(OUT)
			print("SAVED ", OUT)
		return true
	return false
