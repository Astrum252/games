## 路线地图实机截图（2026-12-16）
## 用法：Godot --path D:\works\games --script res://tools/capture_route_map.gd
## 在真实战斗场景里绑定一局生成的路线，按 M 打开路线地图，截图为 _shots/route_map_new.png。
extends SceneTree

const ShotOut := "D:/works/games/_shots/route_map_new.png"
const AREAS := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
const NAMES := ["城郊", "旧城", "山道", "渡口", "对岸", "家"]

var _battle: Node = null
var _frames := 0
var _started := false
var _wait := 0.0
var _done := false

func _initialize() -> void:
	var gs := root.get_node("GameState")
	var run_gen = load("res://scripts/run_generator.gd").new()
	run_gen.generate_run(4242)
	var rd: Dictionary = run_gen.to_dict()
	gs.call("set_run_data", rd)
	gs.call("set_run_position", 1, 1)
	# 手造一个遭遇避免 battle._ready 消费不到数据走默认关卡
	var enc := {"source": "encounter", "id": "oldtown_s1", "name": "旧城 · 第 2 段", "area_id": "oldtown",
		"area_name": "旧城", "segment_type": "combat", "template": "E2", "layout": "open",
		"layout_seed": 4242, "segment_index": 1, "enemies": [], "elements": {"cover_solid": 1},
		"reward": "material", "reward_count": [1, 1], "victory": "kill"}
	gs.set_meta("current_encounter", enc)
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
		_battle.set("_finished", true)
		var rp: CanvasLayer = _battle.get("_route_panel") as CanvasLayer
		if rp == null:
			printerr("battle 没有挂载 route_map")
			return true
		rp.call("set_open", true)
		_wait = 0.0
		return false
	_wait += delta
	if _wait >= 0.4:
		_done = true
		var img: Image = root.get_texture().get_image()
		if img == null:
			printerr("no image")
			return true
		var err: int = img.save_png(ShotOut)
		if err != OK:
			printerr("save failed err=%d" % err)
		else:
			print("SAVED %s %dx%d" % [ShotOut, img.get_width(), img.get_height()])
		return true
	return false
