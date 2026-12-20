## 陷阱：三角/区块占位，伤害对玩家与敌人同时生效（设计书 §2.7 B 类）
extends "res://scripts/scene_element.gd"

enum Kind { SPIKE, PERIODIC, POISON }

const HIT_RADIUS := 10.0   # 判伤半径容差，避免边缘接触漏判

## R6：色相+形状双重区分——红色只给敌人，陷阱用暗红/暗绿。
## 静态刺=暗红+黑斜纹；周期地刺=暗红底、激活时橙黄高亮；毒=暗绿+气泡。
const TRAP_DARK_RED := Color(0.541, 0.122, 0.122, 1.0)    # #8a1f1f
const TRAP_ORANGE := Color(1.0, 0.667, 0.2, 1.0)          # #ffaa33 预警
const TRAP_POISON_GREEN := Color(0.227, 0.353, 0.125, 1.0)# #3a5a20
const TRAP_HATCH := Color(0.06, 0.04, 0.04, 0.85)         # 黑色斜纹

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
	# 场景架构重构 §五：静态尖刺用 Sprite2D 底图；
	# 2026-12-16：周期地刺也改用像素贴图（六边形石座 + 激活/收起两帧），
	# 毒保持代码绘制（气泡是动态状态）
	if kind == Kind.SPIKE:
		_load_prop_texture("spike", size)
	elif kind == Kind.PERIODIC:
		_active = (_clock / period) < active_ratio
		_load_prop_texture("trap_periodic_on" if _active else "trap_periodic_off", size)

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
			if _use_prop_texture and _prop_sprite != null:
				var p := "res://assets/sprites/props/%s.png" % ("trap_periodic_on" if _active else "trap_periodic_off")
				if ResourceLoader.exists(p):
					_prop_sprite.texture = load(p) as Texture2D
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
	# 4.0 是 1280 基准下的写死值，÷4 后应为 1.0（阴影太大会像一坨黑斑）
	_draw_ground_shadow(self, Vector2(0, size.y * 0.5 + 1.0),
		size.x * 0.55, 1.0)

	# 贴图模式（静态刺 / 周期地刺）：本体由 Sprite2D 承担，只留标签
	if _use_prop_texture and kind != Kind.POISON:
		label_offset = Vector2(0, size.y * 0.5 + 4.0)
		_draw_label()
		return

	if kind == Kind.POISON:
		# R6：毒 = 暗绿 + 气泡点（绿色只给毒）
		var r := Rect2(-size * 0.5, size)
		draw_rect(r, Color(TRAP_POISON_GREEN.r, TRAP_POISON_GREEN.g, TRAP_POISON_GREEN.b, 0.65), true)
		draw_rect(r, TRAP_POISON_GREEN, false, 1.0)
		draw_rect(r, OUTLINE_COLOR, false, 1.0)
		# 气泡：固定 5 个点，暗示毒
		for i in 5:
			var bx := -size.x * 0.35 + float(i % 3) * size.x * 0.32
			var by := -size.y * 0.28 + float(i / 3) * size.y * 0.42
			draw_circle(Vector2(bx, by), 2.0,
				Color(0.55, 0.85, 0.35, 0.8))
	elif kind == Kind.PERIODIC:
		# R6：周期地刺 = 暗红六边底座；激活时尖刺变橙黄（预警色，不是敌人红）
		var r := hex_fit_radius(size)
		var half_h := r * HEX_HEIGHT_RATIO
		var base_fill := Color(TRAP_DARK_RED.r, TRAP_DARK_RED.g, TRAP_DARK_RED.b, 0.55)
		var ring := TRAP_DARK_RED if not _active else TRAP_ORANGE
		var ring_w := 2.0 if _active else 1.0
		draw_hexagon(self, Vector2.ZERO, r, base_fill, ring, ring_w)
		var h := (half_h * 1.45) if _active else (half_h * 0.42)
		var col := TRAP_ORANGE if _active else TRAP_DARK_RED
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
			TRAP_HATCH, 1.0)
	else:
		# R6：静态刺 = 暗红三角 + 黑色斜纹（低明度=危险地形，不是敌人）
		var tri := PackedVector2Array([
			Vector2(-size.x * 0.5, size.y * 0.5),
			Vector2(0, -size.y * 0.5),
			Vector2(size.x * 0.5, size.y * 0.5)])
		draw_colored_polygon(tri, TRAP_DARK_RED)
		# 斜纹：两条黑线，和敌人的"纯色+实线轮廓"区分
		draw_line(Vector2(-size.x * 0.28, size.y * 0.2),
			Vector2(size.x * 0.05, -size.y * 0.18), TRAP_HATCH, 1.5)
		draw_line(Vector2(0.0, size.y * 0.35),
			Vector2(size.x * 0.32, -size.y * 0.05), TRAP_HATCH, 1.5)
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), OUTLINE_COLOR, 1.0)

	label_offset = Vector2(0, size.y * 0.5 + 4.0)
	_draw_label()

## 战斗态：陷阱的像素贴图本身就能读出危险（锈刺 / 琥珀发光地刺），
## 不再叠「地刺」「刺」文字（6 号字放大 4 倍比陷阱本体还抢眼）。
func set_combat(active: bool) -> void:
	in_combat = active
	label_alpha = 0.0
	queue_redraw()
