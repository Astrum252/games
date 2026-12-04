## 新地点视觉验收：给 6 个地点各截一张战斗图，确认色板/背景正确
## 用法：Godot --path D:\works\games --script res://tools/capture_areas.gd
extends SceneTree

const AREAS := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
var _idx := 0
var _frames := 0
var _scene: Node = null
var _outdir := "D:/works/games/_shots/areas/"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(_outdir)
	_spawn(0)


func _spawn(i: int) -> void:
	if _scene != null and is_instance_valid(_scene):
		_scene.queue_free()
	_frames = 0

	var RunGen := load("res://scripts/run_generator.gd")
	var gen = RunGen.new()
	gen.generate_run(4242)
	var areas: Array = gen.areas
	if i >= areas.size():
		print("DONE")
		quit()
		return

	# 把目标地点的第一个战斗段推成「当前遭遇」
	var area = areas[i]
	var cfg: Dictionary = {}
	for seg in area.segments:
		if seg.is_combat():
			cfg = seg.to_level_config()
			break
	if cfg.is_empty():
		print("area %d has no combat segment, skip" % i)
		_spawn(i + 1)
		return

	# GameState 是 autoload，在 SceneTree 脚本里要通过 /root 取
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		printerr("GameState autoload not found")
		quit(1)
		return
	gs.set_meta("current_encounter", cfg)
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 60:
		return false
	var area_id: String = AREAS[_idx] if _idx < AREAS.size() else "?"
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png(_outdir + "%d_%s.png" % [_idx, area_id])
		print("CAPTURED ", area_id)
	_idx += 1
	if _idx >= AREAS.size():
		print("DONE")
		return true
	_spawn(_idx)
	return false
