## 机关：开关/补给/传送/核心/门（设计书 §2.7 C 类）
extends "res://scripts/scene_element.gd"

enum Kind { SWITCH, SUPPLY, PORTAL, CORE, DOOR }

var kind := Kind.SWITCH
var radius := 14.0
var uses := 2
var opened := false
var linked_door: Node2D = null

func _ready() -> void:
	add_to_group("mechanisms")
	match kind:
		Kind.SUPPLY:
			label_text = "补"
			add_to_group("interactables")
		Kind.PORTAL:
			label_text = "传"
			add_to_group("interactables")
		Kind.CORE:
			label_text = "核"
			add_to_group("interactables")
			add_to_group("breakables")
		Kind.DOOR:
			label_text = "门"
		_:
			label_text = "闸"
			add_to_group("interactables")

func setup(k: int) -> void:
	kind = k
	if is_inside_tree():
		queue_redraw()

func is_danger() -> bool:
	return false

## 供玩家按 E 交互
func interact(player: Node) -> String:
	match kind:
		Kind.SWITCH:
			opened = not opened
			if linked_door != null and is_instance_valid(linked_door):
				linked_door.call("set_open", opened)
			queue_redraw()
			return "闸门已%s" % ("开启" if opened else "关闭")
		Kind.SUPPLY:
			if uses <= 0:
				return "补给已耗尽"
			uses -= 1
			if player != null and player.has_method("heal"):
				player.call("heal", 2)
			queue_redraw()
			return "补给 +2 HP（剩余 %d 次）" % uses
		Kind.PORTAL:
			return "传送点（未接线）"
		Kind.CORE:
			remove_from_group("interactables")
			queue_free()
			return "机关核心已破坏，周边危险解除"
		Kind.DOOR:
			opened = not opened
			queue_redraw()
			return "门已%s" % ("开" if opened else "关")
	return ""

func _draw() -> void:
	match kind:
		Kind.SWITCH:
			draw_circle(Vector2.ZERO, radius, COL_CIRCLE if not opened else Color(0.4, 0.85, 0.5, 1.0))
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 16, Color(0.1, 0.1, 0.12, 1), 1.0)
			draw_line(Vector2(-5, 0), Vector2(5, 0), Color(0.15, 0.12, 0.05, 1), 2.0)
		Kind.SUPPLY:
			var c := COL_CIRCLE if uses > 0 else Color(0.3, 0.3, 0.32, 1)
			draw_circle(Vector2.ZERO, radius, c)
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 16, Color(0.1, 0.1, 0.12, 1), 1.0)
			draw_line(Vector2(-4, 0), Vector2(4, 0), Color(0.2, 0.15, 0.05, 1), 2.0)
			draw_line(Vector2(0, -4), Vector2(0, 4), Color(0.2, 0.15, 0.05, 1), 2.0)
		Kind.PORTAL:
			# 菱形
			var d := PackedVector2Array([
				Vector2(0, -radius), Vector2(radius, 0),
				Vector2(0, radius), Vector2(-radius, 0)])
			draw_colored_polygon(d, COL_DIAMOND)
			draw_polyline(PackedVector2Array([d[0], d[1], d[2], d[3], d[0]]), Color(0.15, 0.1, 0.25, 1), 1.0)
		Kind.CORE:
			var d2 := PackedVector2Array([
				Vector2(0, -radius), Vector2(radius, 0),
				Vector2(0, radius), Vector2(-radius, 0)])
			draw_colored_polygon(d2, Color(0.75, 0.3, 0.9, 1))
			draw_polyline(PackedVector2Array([d2[0], d2[1], d2[2], d2[3], d2[0]]), Color(0.3, 0.1, 0.4, 1), 1.0)
		Kind.DOOR:
			var r := Rect2(Vector2(-6, -radius), Vector2(12, radius * 2))
			draw_rect(r, Color(0.5, 0.5, 0.55, 0.25) if opened else Color(0.55, 0.45, 0.3, 1), true)
			draw_rect(r, Color(0.15, 0.13, 0.10, 1), false, 1.0)

	label_offset = Vector2(0, radius + 13.0)
	_draw_label()
