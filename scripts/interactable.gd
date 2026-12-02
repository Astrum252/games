## 据点内可交互实体（锻造台/NPC/传送门等）
extends Area2D

@export var label: String = "交互"
@export var action: String = ""

func _ready() -> void:
	monitoring = true
	monitorable = true
