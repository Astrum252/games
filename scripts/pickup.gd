## 材料掉落物：短暂显示后消失（灰盒，材料已在击杀时入账）
extends Node2D

var amount: int = 1
var _life := 1.0

func _ready() -> void:
	var l := Label.new()
	l.text = "+%d" % amount
	l.position = Vector2(-10, -12)
	add_child(l)

func _process(delta: float) -> void:
	position.y -= 20.0 * delta
	_life -= delta
	if _life <= 0:
		queue_free()
