## 处决表现（2026-12-15）：R 处决时的一次性挥砍斩击 + 命中爆闪 + 残影。
## 纯表现节点：不参与判定、不改任何状态机，0.24s 后自动 queue_free。
## 用法（player.try_execute 内）：ExecuteFx.spawn(get_parent(), global_position, at)
extends Node2D

const LIFE := 0.24
const ARC_COLOR := Color(0.78, 0.98, 1.0, 1.0)
const EDGE_COLOR := Color(1.0, 0.86, 0.45, 1.0)
const SPARK_COUNT := 7

var _age := 0.0
var _origin := Vector2.ZERO      # 玩家位置（相对本节点 = 目标位置）
var _dir := Vector2.RIGHT
var _sparks: Array = []

## 在世界里生成一次处决表现。from_pos = 玩家出手位置，at = 被处决敌人位置。
static func spawn(parent: Node, from_pos: Vector2, at: Vector2) -> Node2D:
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	var fx := Node2D.new()
	fx.set_script(load("res://scripts/execute_fx.gd"))
	fx.global_position = at
	fx.z_index = 4
	fx.set("_origin", from_pos - at)
	parent.add_child(fx)
	fx.call("_init_fx")
	return fx

func _init_fx() -> void:
	var to := -_origin
	_dir = to.normalized() if to.length_squared() > 0.0001 else Vector2.RIGHT
	_sparks.clear()
	for i in SPARK_COUNT:
		var ang := _dir.angle() + randf_range(-0.9, 0.9)
		_sparks.append({
			"v": Vector2(cos(ang), sin(ang)) * randf_range(18.0, 46.0),
			"len": randf_range(2.5, 5.5),
		})

func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFE:
		queue_free()
		return
	queue_redraw()

func _draw() -> void:
	var k := clampf(_age / LIFE, 0.0, 1.0)
	var fade := 1.0 - k
	# 1) 斩击弧：从玩家一侧挥向目标，随时间沿方向向前推进并变细
	var start := _origin + _dir * 2.0
	var length := maxf(4.0, _origin.length() + 4.0)
	var reach := lerpf(0.35, 1.0, minf(1.0, _age / (LIFE * 0.45)))
	var side := _dir.orthogonal()
	var w := lerpf(5.0, 1.0, k)
	var pts := PackedVector2Array()
	var steps := 10
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var p := start + _dir * (t * length * reach)
		var bend := sin(t * PI) * w * 0.9 * (0.4 + 0.6 * (1.0 - k))
		pts.append(p + side * (w * 0.5 + bend))
	for i in range(steps, -1, -1):
		var t2 := float(i) / float(steps)
		var p2 := start + _dir * (t2 * length * reach)
		pts.append(p2 - side * w * 0.5)
	if pts.size() >= 3:
		draw_colored_polygon(pts, Color(ARC_COLOR.r, ARC_COLOR.g, ARC_COLOR.b, 0.85 * fade))
		draw_polyline(PackedVector2Array([pts[0], pts[1]]), Color(1, 1, 1, fade), 1.0)
	# 2) 命中爆闪：一圈扩张的白金色细环
	var rr := lerpf(3.0, 15.0, minf(1.0, _age / (LIFE * 0.6)))
	draw_arc(Vector2.ZERO, rr, 0.0, TAU, 20, Color(EDGE_COLOR.r, EDGE_COLOR.g, EDGE_COLOR.b, 0.9 * fade), 1.5)
	# 3) 迸出的火星短线
	for s in _sparks:
		var v: Vector2 = s["v"]
		var p0: Vector2 = v * (_age * 2.6)
		var p1: Vector2 = p0 + v.normalized() * float(s["len"]) * fade
		draw_line(p0, p1, Color(EDGE_COLOR.r, EDGE_COLOR.g, EDGE_COLOR.b, 0.9 * fade), 1.0)
	# 4) 敌人位置中心一闪
	var core := 1.0 - minf(1.0, _age / (LIFE * 0.3))
	if core > 0.0:
		draw_circle(Vector2.ZERO, 4.0 + 3.0 * (1.0 - core), Color(1.0, 1.0, 0.95, 0.8 * core))
