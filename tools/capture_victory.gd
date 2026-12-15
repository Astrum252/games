extends SceneTree

const OUT := "D:/works/games/_shots/victory_panel.png"

var _battle: Node = null
var _frames := 0
var _started := false
var _wait := 0.0
var _done := false

func _initialize() -> void:
	var enc := {"source": "encounter", "id": "suburb_s0", "name": "城郊 · 第 1 段", "area_id": "suburb",
		"area_name": "城郊", "segment_type": "combat", "template": "E1", "layout": "open",
		"layout_seed": 4242, "segment_index": 0, "enemies": [{"kind": "melee", "type": "bandit", "hp": 3, "damage": 1, "speed": 18.5, "guard_max": 10}],
		"elements": {"cover_solid": 1}, "reward": "material", "reward_count": [1, 1], "victory": "kill"}
	root.get_node("GameState").set_meta("current_encounter", enc)
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)

func _process(delta: float) -> bool:
	_frames += 1
	if _done:
		return true
	if _battle == null or not is_instance_valid(_battle):
		return false
	if _frames < 20:
		return false
	if not _started:
		_started = true
		# 伪造一次胜利：直接设击杀数并调用 _finish(true)
		_battle.set("_kills", 7)
		_battle.set("_elapsed", 42.5)
		_battle.call("_finish", true)
		_wait = 0.0
		return false
	_wait += delta
	if _wait >= 2.0:
		_done = true
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT)
		print("SAVED ", OUT)
		return true
	return false
