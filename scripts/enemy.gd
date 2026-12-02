## 敌人：追踪玩家（土豆兄弟式割草对象）
extends Area2D

var target: Node2D = null
var speed: float = 70.0

func _ready() -> void:
	add_to_group("enemies")

func _physics_process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	var dir := (target.global_position - global_position).normalized()
	global_position += dir * speed * delta
