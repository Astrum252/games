## 掩体：方形占位 + 真实碰撞（设计书 §2.7 A 类）
extends "res://scripts/scene_element.gd"

enum Kind { SOLID, LOW, BREAKABLE }

var kind := Kind.SOLID
var hp := 3
var max_hp := 3
var size := Vector2(34, 34)

@onready var _shape_node: CollisionShape2D = get_node_or_null("Body/Collision")

func _ready() -> void:
	add_to_group("cover")
	_apply_kind()
	_sync_shape()
	# 把本节点加进 Body 的组，供子弹 body_entered 判断
	var body := get_node_or_null("Body")
	if body != null:
		body.add_to_group("cover")

func _apply_kind() -> void:
	match kind:
		Kind.BREAKABLE:
			label_text = "破掩"
			hp = 2
			max_hp = 2
			add_to_group("breakables")
		Kind.LOW:
			label_text = "矮掩"
		_:
			label_text = "掩"
	queue_redraw()

## 尺寸变化时同步碰撞体，避免外观与碰撞错位
func _sync_shape() -> void:
	if _shape_node == null:
		_shape_node = get_node_or_null("Body/Collision")
	if _shape_node == null:
		return
	var rect := RectangleShape2D.new()
	rect.size = size
	_shape_node.shape = rect

func setup(k: int, sz: Vector2) -> void:
	kind = k
	size = sz
	if is_inside_tree():
		_apply_kind()
		_sync_shape()

func is_danger() -> bool:
	return false

func _draw() -> void:
	var r := Rect2(-size * 0.5, size)
	var col := COL_SOLID
	match kind:
		Kind.LOW:
			col = COL_LOW
		Kind.BREAKABLE:
			col = COL_CRACK

	draw_rect(r, col, true)
	draw_rect(r, Color(0.10, 0.12, 0.15, 1.0), false, 1.0)

	if kind == Kind.LOW:
		var y := size.y * 0.5
		var x := -size.x * 0.5
		while x < size.x * 0.5:
			draw_line(Vector2(x, y), Vector2(x + 4, y), Color(0.8, 0.85, 0.9, 0.8), 1.0)
			x += 7.0
	elif kind == Kind.BREAKABLE:
		var pts := PackedVector2Array([
			Vector2(-6, -size.y * 0.5), Vector2(2, -4),
			Vector2(-3, 2), Vector2(6, size.y * 0.5)])
		draw_polyline(pts, Color(0.15, 0.12, 0.10, 0.9), 1.0)

	label_offset = Vector2(0, size.y * 0.5 + 12.0)
	_draw_label()

func hit_breakable(amount: int) -> void:
	if kind != Kind.BREAKABLE:
		return
	hp -= amount
	if hp <= 0:
		remove_from_group("breakables")
		remove_from_group("cover")
		var body := get_node_or_null("Body")
		if body != null:
			body.remove_from_group("cover")
		queue_free()
	else:
		queue_redraw()
