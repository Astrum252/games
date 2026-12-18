## 定点防守的守护对象（设计书 §2.6）
##
## 设计书要求：「守护对象（NPC/装置）不被破坏」「失败条件同样差异化 ——
## 守的对象被毁应可成为失败条件」。
##
## 设计取舍：
##   · 不做成完整的 CharacterBody2D —— 它不会跑、不攻击，只是个"要守的东西"，
##     给它物理体反而会和玩家/敌人互相推挤，破坏走位手感。
##   · 血量用整数（与玩家/敌人同一套直觉），敌人靠近就持续掉血。
##   · 受击闪红 + 血条，玩家能一眼看出"还剩多少"（设计书 §4.2：资源可视化）。
extends Node2D

signal destroyed()

const FONT_SIZE := 6

var max_hp := 10
var hp := 10
var target: Node2D = null
var world_scale := 1.0

var _flash := 0.0
var _tick := 0.0
var _font: Font = null
var _dead := false

## 敌人靠得越近掉血越快。用"每 1 秒扣 1 点"的节奏，
## 给玩家足够的反应时间，但放着不管一定会丢。
const DAMAGE_INTERVAL := 1.0
const ATTACK_RANGE := 26.0

func _ready() -> void:
	add_to_group("defend_posts")
	add_to_group("interactables")
	z_index = 1
	_font = load("res://scripts/font_util.gd").get_font()

func _process(delta: float) -> void:
	if _dead:
		return
	_flash = maxf(0.0, _flash - delta)
	_tick += delta
	if _tick >= DAMAGE_INTERVAL:
		_tick = 0.0
		_take_hit_from_nearby()
	queue_redraw()

func _take_hit_from_nearby() -> void:
	if _dead:
		return
	var any := false
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		if global_position.distance_to((e as Node2D).global_position) <= ATTACK_RANGE * world_scale:
			any = true
			break
	if not any:
		return
	hp = maxi(0, hp - 1)
	_flash = 0.25
	if hp <= 0:
		_dead = true
		destroyed.emit()
		queue_redraw()

func _draw() -> void:
	# 【关键】不要乘 world_scale。这个节点挂在 Elements 下，父级已经带着
	# 世界缩放；再乘一次会把它缩成 4 像素的一个点，玩家完全看不见。
	# 敌人/玩家/机关的绘制也都是按"世界像素"直接画的，这里保持一致。
	var ws := 1.0
	var base := Color(0.42, 0.36, 0.28, 1.0)
	var lit := Color(1.0, 0.55, 0.45, 1.0) if _flash > 0.0 else Color(0.62, 0.55, 0.42, 1.0)
	if _dead:
		base = Color(0.22, 0.20, 0.18, 1.0)
		lit = Color(0.3, 0.28, 0.26, 1.0)
	# 底座
	draw_rect(Rect2(Vector2(-8, -2) * ws, Vector2(16, 8) * ws), base, true)
	# 主体（一个木箱/装置）
	draw_rect(Rect2(Vector2(-6, -12) * ws, Vector2(12, 11) * ws), lit, true)
	draw_rect(Rect2(Vector2(-6, -12) * ws, Vector2(12, 2) * ws), lit.lightened(0.25), true)
	# 血量条（画在头顶，玩家不用点开面板就能看到还剩多少）
	if not _dead and max_hp > 0:
		var w := 18.0 * ws
		var h := 2.0 * ws
		var at := Vector2(-w * 0.5, -20.0 * ws)
		draw_rect(Rect2(at, Vector2(w, h)), Color(0.15, 0.13, 0.12, 0.9), true)
		var ratio := float(hp) / float(max_hp)
		var col := Color(0.45, 0.95, 0.55, 1.0)
		if ratio <= 0.3:
			col = Color(1.0, 0.35, 0.3, 1.0)
		elif ratio <= 0.6:
			col = Color(1.0, 0.78, 0.35, 1.0)
		draw_rect(Rect2(at, Vector2(w * ratio, h)), col, true)

	# 标签（"守住"）
	if _font != null:
		var txt := "已失守" if _dead else "守住"
		var col2 := Color(0.5, 0.5, 0.5, 0.9) if _dead else Color(0.95, 0.85, 0.6, 0.95)
		draw_string(_font, Vector2(-10 * ws, -24 * ws), txt, HORIZONTAL_ALIGNMENT_CENTER, 20 * ws, FONT_SIZE, col2)
