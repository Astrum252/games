## 弹丸：沿方向匀速飞行，命中敌人或超时销毁
extends Area2D

var direction: Vector2 = Vector2.RIGHT

func _ready() -> void:
	monitoring = true
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = 2.0
	timer.timeout.connect(queue_free)
	add_child(timer)
	timer.start()

func _physics_process(delta: float) -> void:
	global_position += direction * 360.0 * delta
