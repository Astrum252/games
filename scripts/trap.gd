## 陷阱：三角/区块占位，伤害对玩家与敌人同时生效（设计书 §2.7 B 类）
extends "res://scripts/scene_element.gd"

enum Kind { SPIKE, PERIODIC, POISON }

const HIT_RADIUS := 10.0   # 判伤半径容差，避免边缘接触漏判

var kind := Kind.SPIKE
var damage := 1
var period := 1.8
var active_ratio := 0.55
var size := Vector2(30, 26)

var _clock := 0.0
var _active := true
var _tick_cd := 0.0

func _ready() -> void:
	add_to_group("traps")
	_sync_groups()
	match kind:
		Kind.PERIODIC:
			label_text = "地刺"
			_clock = randf() * period
		Kind.POISON:
			label_text = "毒"
		_:
			label_text = "刺"

## 设计书 §2.7 形状语义：周期地刺 = 六边形（动态/周期），故标记进 hex_elements
func _sync_groups() -> void:
	if kind == Kind.PERIODIC:
		if not is_in_group("hex_elements"):
			add_to_group("hex_elements")
	else:
		remove_from_group("hex_elements")

func setup(k: int, sz: Vector2) -> void:
	kind = k
	size = sz
	if is_inside_tree():
		_sync_groups()
		_ready_labels()
		queue_redraw()

func _ready_labels() -> void:
	match kind:
		Kind.PERIODIC:
			label_text = "地刺"
		Kind.POISON:
			label_text = "毒"
		_:
			label_text = "刺"

## 设计书 §2.7：陷阱标注常显
func is_danger() -> bool:
	return true

func _process(delta: float) -> void:
	_tick_cd = maxf(0.0, _tick_cd - delta)

	if kind == Kind.PERIODIC:
		_clock = fmod(_clock + delta, period)
		var now := (_clock / period) < active_ratio
		if now != _active:
			_active = now
			queue_redraw()

	if not _active or _tick_cd > 0.0:
		return
	_tick_cd = 0.45
	_apply_damage()

func _apply_damage() -> void:
	var r := Rect2(global_position - size * 0.5, size)

	for p in get_tree().get_nodes_in_group("player"):
		if not is_instance_valid(p):
			continue
		# 半径容差：把角色当圆而非点
		if r.grow(HIT_RADIUS).has_point(p.global_position):
			if p.has_method("receive_hit"):
				p.call("receive_hit", damage, 0.0, false)
			break

	# 设计书 §2.7 硬约束：陷阱必须能作用于敌人
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		if r.grow(HIT_RADIUS).has_point(e.global_position):
			e.call("take_damage", damage, Vector2.ZERO)

func _draw() -> void:
	# A3 投影：陷阱贴在地面，脚下压一块软阴影，强化"落在地上"
	_draw_ground_shadow(self, Vector2(0, size.y * 0.5 + 3.0),
		size.x * 0.55, 4.0)

	if kind == Kind.POISON:
		var r := Rect2(-size * 0.5, size)
		draw_rect(r, Color(0.30, 0.55, 0.18, 0.55), true)
		draw_rect(r, Color(0.45, 0.75, 0.25, 0.9), false, 1.0)
		draw_rect(r, OUTLINE_COLOR, false, 1.0)
	elif kind == Kind.PERIODIC:
		# 设计书 §2.7：周期 = 六边形（动态/周期机关），橙色描边
		# 六边形基底 + 内部三角尖刺叠加，既表达"周期机关"又不丢"危险品"读法
		var r := hex_fit_radius(size)
		var half_h := r * HEX_HEIGHT_RATIO
		# 底座：深色填充 + 橙色描边；激活时描边亮且粗，收起时暗且细
		var base_fill := Color(0.18, 0.13, 0.10, 0.92)
		var ring := COL_HEX if _active else Color(COL_HEX.r, COL_HEX.g, COL_HEX.b, 0.42)
		var ring_w := 2.0 if _active else 1.0
		draw_hexagon(self, Vector2.ZERO, r, base_fill, ring, ring_w)
		# 内部三角尖刺：伸出/收起随状态变化
		var h := (half_h * 1.45) if _active else (half_h * 0.42)
		var col := COL_SPIKE if _active else COL_SPIKE_DIM
		var base_y := half_h * 0.62
		var half := r * 0.60
		var teeth := 3
		for i in teeth:
			var x0 := -half + (half * 2.0 / float(teeth)) * float(i)
			var x1 := x0 + (half * 2.0 / float(teeth))
			var xm := (x0 + x1) * 0.5
			var tri := PackedVector2Array([
				Vector2(x0, base_y), Vector2(xm, base_y - h), Vector2(x1, base_y)])
			draw_colored_polygon(tri, col)
		draw_line(Vector2(-half, base_y), Vector2(half, base_y),
			Color(0.2, 0.1, 0.12, 1) if _active else Color(0.16, 0.10, 0.12, 0.8), 1.0)
	else:
		var tri := PackedVector2Array([
			Vector2(-size.x * 0.5, size.y * 0.5),
			Vector2(0, -size.y * 0.5),
			Vector2(size.x * 0.5, size.y * 0.5)])
		draw_colored_polygon(tri, COL_SPIKE)
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2]]), Color(0.25, 0.08, 0.10, 1), 1.0)
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), OUTLINE_COLOR, 1.0)

	label_offset = Vector2(0, size.y * 0.5 + 12.0)
	_draw_label()
