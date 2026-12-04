extends SceneTree

var f: FileAccess = null
var ps_ref: PackedScene = null

func _log(s: String) -> void:
	if f == null:
		f = FileAccess.open("user://probe.txt", FileAccess.WRITE)
	if f != null:
		f.store_line(s)
		f.flush()

func _initialize() -> void:
	_log("init")
	var E = load("res://scripts/enemy.gd")
	_log("loaded script: " + str(E != null))
	ps_ref = load("res://scenes/enemy.tscn")
	_log("loaded scene: " + str(ps_ref != null))
	call_deferred("_step1")

func _step1() -> void:
	_log("step1 begin")
	var e = ps_ref.instantiate()
	_log("instantiated")
	e.set("kind", "shield")
	root.add_child(e)
	_log("shield added: hp=%d speed=%.1f guard=%.1f" % [int(e.get("hp")), float(e.get("speed")), float(e.get("guard_max"))])
	e.queue_free()
	_log("step1 done")
	call_deferred("_step2")

func _step2() -> void:
	_log("step2 bomber begin")
	var near = Node2D.new()
	root.add_child(near)
	near.global_position = Vector2(5, 0)
	var b = ps_ref.instantiate()
	b.set("kind", "bomber")
	b.set("target", near)
	b.global_position = Vector2.ZERO
	root.add_child(b)
	_log("bomber added, fuse=%s" % str(b.get("_fuse_left")))
	call_deferred("_step3")

func _step3() -> void:
	_log("step3 done")
	quit(0)

func _process(_d: float) -> bool:
	return false
