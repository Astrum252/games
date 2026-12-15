## 祝福选择后截图验收（2026-12-15）：确认结算面板上没有被横幅/「获得祝福」残留压住
## 用法：Godot --path D:\works\games --script res://tools/capture_boon_after.gd
## 输出：_shots/pacing_after_choice.png
extends SceneTree

const OUT := "D:/works/games/_shots/pacing_after_choice.png"

var _battle: Node = null
var _frames := 0
var _t := 0.0
var _stage := 0

func _initialize() -> void:
	var Gen = load("res://scripts/run_generator.gd")
	var g = Gen.new()
	g.generate_run(4242)
	var gs := root.get_node("GameState")
	gs.call("clear_run_data")
	gs.call("set_run_data", g.to_dict())
	gs.call("set_run_position", 0, 0)
	g.push_current_encounter()
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)

func _process(delta: float) -> bool:
	_frames += 1
	if _battle == null or not is_instance_valid(_battle):
		return _frames > 10
	if _frames < 12:
		return false
	match _stage:
		0:
			_battle.set("_kills", 9)
			_battle.set("_elapsed", 41.3)
			_battle.call("_finish", true)
			_t = 0.0
			_stage = 1
		1:
			_t += delta
			if _t >= 0.8:
				var bp: Control = _battle.get("_boon_panel") as Control
				if bp != null and bool(bp.call("is_open")):
					var ev := InputEventKey.new()
					ev.keycode = KEY_1
					ev.pressed = true
					bp.call("_input", ev)
					_t = 0.0
					_stage = 2
		2:
			_t += delta
			if _t >= 2.0:
				var img: Image = root.get_texture().get_image()
				img.save_png(OUT)
				print("SAVED ", OUT)
				return true
	return false
