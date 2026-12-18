## 护送对象（设计书 §2.6「护送：护送对象移动期间保护」）
##
## 设计书要求「强调空间控制」——玩家要清路、挡刀、别让人围着它。
##
## 设计取舍：
##   · 移动由 battle.gd 的 _update_new_victory_objects 驱动（它知道终点在哪），
##     这里只负责"被打了会掉血、会闪红、会死"。职责分开，方便单独测。
##   · 不做寻路：战场是开阔地，直线走过去就够，寻路反而会有"卡在掩体后面"的问题。
extends Node2D

signal died()

const FONT_SIZE := 6
const MAX_HP := 5

var hp := MAX_HP
var target: Node2D = null

var _flash := 0.0
var _tick := 0.0
var _font: Font = null
var _dead := false

const DAMAGE_INTERVAL := 1.2
const ATTACK_RANGE := 24.0

func _ready() -> void:
	add_to_group("escort_npcs")
	z_index = 2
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
	var any := false
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		if global_position.distance_to((e as Node2D).global_position) <= ATTACK_RANGE:
			any = true
			break
	if not any:
		return
	hp = maxi(0, hp - 1)
	_flash = 0.3
	if hp <= 0:
		_dead = true
		died.emit()

func _draw() -> void:
	var body := Color(1.0, 0.45, 0.4, 1.0) if _flash > 0.0 else Color(0.72, 0.62, 0.48, 1.0)
	if _dead:
		body = Color(0.3, 0.28, 0.26, 1.0)
	# 简化人形：身体 + 头 + 一点行李
	draw_rect(Rect2(Vector2(-3, -4), Vector2(6, 9)), body, true)
	draw_circle(Vector2(0, -7), 3.0, body.lightened(0.2))
	draw_rect(Rect2(Vector2(3, -1), Vector2(4, 5)), Color(0.5, 0.42, 0.3, 1.0), true)
	# 血条
	if not _dead:
		var w := 14.0
		var at := Vector2(-w * 0.5, -16)
		draw_rect(Rect2(at, Vector2(w, 2)), Color(0.15, 0.13, 0.12, 0.9), true)
		draw_rect(Rect2(at, Vector2(w * (float(hp) / float(MAX_HP)), 2)),
			Color(0.45, 0.95, 0.55, 1.0) if hp > 2 else Color(1.0, 0.4, 0.35, 1.0), true)
	if _font != null:
		draw_string(_font, Vector2(-12, -19), "护送", HORIZONTAL_ALIGNMENT_CENTER, 24, FONT_SIZE,
			Color(0.9, 0.85, 0.6, 0.95))
