extends SceneTree

var f: FileAccess = null

func _log(s: String) -> void:
	if f == null:
		f = FileAccess.open("user://probe2.txt", FileAccess.WRITE)
	if f != null:
		f.store_line(s)
		f.flush()

func _initialize() -> void:
	_log("init")
	var ps = load("res://scenes/enemy.tscn") as PackedScene
	_log("scene ok " + str(ps != null))
	call_deferred("_run_static")

var _bomber = null
var _phase_t := 0.0
var _done := false

func _run_static() -> void:
	_log("_run_static entered")
	var near := Node2D.new()
	root.add_child(near)
	near.global_position = Vector2(5, 0)
	_log("dummy added")
	var ps = load("res://scenes/enemy.tscn") as PackedScene
	_bomber = ps.instantiate()
	_bomber.set("kind", "bomber")
	_bomber.set("target", near)
	_bomber.global_position = Vector2.ZERO
	root.add_child(_bomber)
	_log("bomber added target valid = " + str(is_instance_valid(near)))

func _process(delta: float) -> bool:
	if _done:
		return true
	_phase_t += delta
	if _bomber != null:
		var valid: bool = is_instance_valid(_bomber)
		var queued: bool = _bomber.is_queued_for_deletion() if valid else true
		_log("frame t=%.2f valid=%s queued=%s fuse=%s" % [_phase_t, str(valid), str(queued), str(_bomber.get("_fuse_left")) if valid else "n/a"])
		if queued:
			_log("bomber gone at %.2f" % _phase_t)
			_bomber = null
			_done = true
	else:
		_log("bomber null at t=%.2f" % _phase_t)
		_done = true
	if _phase_t > 6.0:
		_log("timeout")
		_done = true
	return false
