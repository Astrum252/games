## 机关：开关/补给/传送/核心/门（设计书 §2.7 C 类）
extends "res://scripts/scene_element.gd"

enum Kind { SWITCH, SUPPLY, PORTAL, CORE, DOOR, HEX_SWITCH }
# ^ HEX_SWITCH 追加在末尾 = 5，前面的 0~4 序号不变，现有 _build_level 的调用不受影响

var kind := Kind.SWITCH
## 320×180 逻辑分辨率：机关半径按格取（原 14 是 1280 基准下的数值）
var radius := 5.0
var uses := 2
var opened := false
var linked_door: Node2D = null
## HEX_SWITCH 用：自动周期开合的节拍
var period := 2.4
var auto_open_ratio := 0.5
var _clock := 0.0
var _auto := true

func _ready() -> void:
	add_to_group("mechanisms")
	match kind:
		Kind.SUPPLY:
			label_text = "补给"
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
		Kind.HEX_SWITCH:
			label_text = "周期闸"
			add_to_group("interactables")
			add_to_group("hex_elements")
			_clock = randf() * period
			opened = (_clock / period) < auto_open_ratio
		_:
			label_text = "闸"
			add_to_group("interactables")
	# 2026-12-16：全部改用像素贴图（本体由 Sprite2D 承担）
	if kind == Kind.SUPPLY:
		_load_prop_texture("gear_supply", Vector2(radius * 3.4, radius * 3.4))
	elif kind == Kind.SWITCH:
		_load_prop_texture("gear_gate", Vector2(radius * 3.4, radius * 3.4))
	elif kind == Kind.HEX_SWITCH:
		_load_prop_texture("hex_gate_open" if opened else "hex_gate_closed", Vector2(radius * 3.6, radius * 3.6 * 0.87))
	elif kind == Kind.CORE:
		_load_prop_texture("core", Vector2(radius * 3.4, radius * 3.4))
	elif kind == Kind.PORTAL:
		_load_prop_texture("portal", Vector2(radius * 3.4, radius * 3.4))
	elif kind == Kind.DOOR:
		_load_prop_texture("door", Vector2(radius * 3.6, radius * 3.0))

func setup(k: int) -> void:
	kind = k
	if is_inside_tree():
		queue_redraw()

## 设计书 §2.7：六边形 = 动态/周期机关。HEX_SWITCH 自动按节拍开合，也可手动交互接管。
func _process(delta: float) -> void:
	if kind != Kind.HEX_SWITCH or not _auto:
		return
	_clock = fmod(_clock + delta, period)
	var now := (_clock / period) < auto_open_ratio
	if now != opened:
		opened = now
		if kind == Kind.HEX_SWITCH and _use_prop_texture and _prop_sprite != null:
			var p := "res://assets/sprites/props/%s.png" % ("hex_gate_open" if opened else "hex_gate_closed")
			if ResourceLoader.exists(p):
				_prop_sprite.texture = load(p) as Texture2D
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
		Kind.HEX_SWITCH:
			# 手动交互 = 接管节拍，从此保持手动状态（不再自动翻）
			_auto = false
			opened = not opened
			queue_redraw()
			return "周期闸已锁定%s" % ("开启" if opened else "关闭")
	return ""

func _draw() -> void:
	# A3 投影：机关立在地面上，脚下软阴影（不加轮廓，软的）
	_draw_ground_shadow(self, Vector2(0, radius * 0.9 + 1.0), radius * 0.9, 1.2)

	# 贴图模式：本体由 Sprite2D 承担，只叠动态状态符号
	if _use_prop_texture:
		match kind:
			Kind.SUPPLY:
				if uses <= 0:
					draw_line(Vector2(-6, -6), Vector2(6, 6), Color(0.15, 0.12, 0.12, 0.9), 2.0)
					draw_line(Vector2(6, -6), Vector2(-6, 6), Color(0.15, 0.12, 0.12, 0.9), 2.0)
			Kind.SWITCH:
				draw_line(Vector2(-5, 0), Vector2(5, 0), Color(0.15, 0.12, 0.05, 1), 2.0)
		label_offset = Vector2(0, radius + 4.0)
		_draw_label()
		return

	match kind:
		Kind.SWITCH:
			if not _use_prop_texture:
				draw_circle(Vector2.ZERO, radius, COL_CIRCLE if not opened else Color(0.4, 0.85, 0.5, 1.0))
				draw_arc(Vector2.ZERO, radius, 0.0, TAU, 16, Color(0.1, 0.1, 0.12, 1), 1.0)
			# 状态符号（开/关）始终代码绘制
			draw_line(Vector2(-5, 0), Vector2(5, 0), Color(0.15, 0.12, 0.05, 1), 2.0)
		Kind.SUPPLY:
			if not _use_prop_texture:
				var c := COL_CIRCLE if uses > 0 else Color(0.3, 0.3, 0.32, 1)
				draw_circle(Vector2.ZERO, radius, c)
				draw_arc(Vector2.ZERO, radius, 0.0, TAU, 16, Color(0.1, 0.1, 0.12, 1), 1.0)
			# 用尽时叠一个暗叉（状态）
			if uses <= 0:
				draw_line(Vector2(-6, -6), Vector2(6, 6), Color(0.15, 0.12, 0.12, 0.9), 2.0)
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
		Kind.HEX_SWITCH:
			# 设计书 §2.7：六边形 = 动态/周期机关（橙色描边）
			# opened 时描边亮且粗、填充亮；关闭时描边暗且细、填充暗 —— 明暗+粗细双编码
			var hr := radius * 1.15
			var fill := Color(0.95, 0.62, 0.24, 0.30) if opened else Color(0.28, 0.20, 0.14, 0.90)
			var ring := COL_HEX if opened else Color(COL_HEX.r, COL_HEX.g, COL_HEX.b, 0.45)
			var ring_w := 2.0 if opened else 1.0
			draw_hexagon(self, Vector2.ZERO, hr, fill, ring, ring_w)
			# 内部竖杠：通 = 两根（像闸门打开），断 = 一根横杠
			if opened:
				draw_line(Vector2(-3, -6), Vector2(-3, 6), Color(0.10, 0.07, 0.04, 1), 2.0)
				draw_line(Vector2(3, -6), Vector2(3, 6), Color(0.10, 0.07, 0.04, 1), 2.0)
			else:
				draw_line(Vector2(-6, 0), Vector2(6, 0), Color(0.95, 0.80, 0.55, 0.9), 2.0)

	label_offset = Vector2(0, radius + 4.0)
	_draw_label()
