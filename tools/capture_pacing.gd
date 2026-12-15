## 肉鸽节奏实机截图：波次横幅 + 连杀 + 祝福三选一（2026-12-15）
## 用法：Godot --path D:\works\games --script res://tools/capture_pacing.gd
## 输出：_shots/pacing_wave.png（波次横幅+连杀）、_shots/pacing_boon.png（祝福三选一）
extends SceneTree

const OUT_WAVE := "D:/works/games/_shots/pacing_wave.png"
const OUT_BOON := "D:/works/games/_shots/pacing_boon.png"

var _battle: Node = null
var _frames := 0
var _t := 0.0
var _shot_wave := false
var _pressed_right := false
var _shot_boon := false
var _done_at := -1.0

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
	if _done_at >= 0.0:
		return _t >= _done_at
	if not _shot_wave:
		_battle.set("_streak", 4)
		_battle.set("_streak_t", 2.4)
		_battle.set("_wave_pulse", 1.6)
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT_WAVE)
		print("SAVED ", OUT_WAVE)
		_shot_wave = true
		_battle.set("_kills", 9)
		_battle.set("_elapsed", 41.3)
		_battle.call("_finish", true)
		return false
	if not _pressed_right:
		_t += delta
		if _t >= 0.9:
			var bp: Control = _battle.get("_boon_panel") as Control
			if bp != null and bool(bp.call("is_open")):
				var ev := InputEventKey.new()
				ev.keycode = KEY_RIGHT
				ev.pressed = true
				bp.call("_input", ev)
				_pressed_right = true
				_t = 0.0
		return false
	if not _shot_boon:
		_t += delta
		if _t >= 0.15:
			var img2: Image = root.get_texture().get_image()
			img2.save_png(OUT_BOON)
			print("SAVED ", OUT_BOON)
			_shot_boon = true
			_done_at = _t + 0.2
		return false
	return false
