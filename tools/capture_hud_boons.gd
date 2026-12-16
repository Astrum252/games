## HUD 祝福摘要行实机截图（2026-12-16）
## 用法：Godot --path D:\works\games --script res://tools/capture_hud_boons.gd
## 构造一场城郊遭遇并预置 3 项祝福，截图确认 HUD 第三行「祝福 …」显示正常
extends SceneTree

const OUT := "D:/works/games/_shots/hud_boons.png"
var _battle: Node = null
var _frames := 0

func _initialize() -> void:
	var Gen = load("res://scripts/run_generator.gd")
	var g = Gen.new()
	g.generate_run(4242)
	var gs := root.get_node("GameState")
	gs.call("clear_run_data")      # 先清（会同时清空祝福），再写路线与祝福
	gs.call("set_run_data", g.to_dict())
	gs.call("set_run_position", 0, 0)
	gs.call("clear_run_boons")
	gs.call("add_run_boon", "blade")
	gs.call("add_run_boon", "blade")
	gs.call("add_run_boon", "wind")
	g.push_current_encounter()
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames >= 40:
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT)
		print("SAVED ", OUT)
		root.get_node("GameState").call("clear_run_boons")
		return true
	return false
