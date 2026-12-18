## 到达/撤离的判定圈（设计书 §2.6「到达/撤离：抵达指定点」）
##
## 设计书要求「强调冲刺与路径选择」——所以这个圈要**看得见**，
## 玩家才会为了它去冒险穿过敌群。
##
## 纯视觉 + 判定半径数据，判定本身在 battle.gd 的 _check_victory 里
## （那里拿得到 player 的位置，也能统一处理结算）。
extends Node2D

const FONT_SIZE := 6

var radius := 26.0

var _t := 0.0
var _font: Font = null

func _ready() -> void:
	# z_index 用 0（与地形同层）而不是 -1：负值会被地形整层盖住，玩家根本看不见。
	_font = load("res://scripts/font_util.gd").get_font()

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	# 呼吸式脉冲：吸引注意力，但不刺眼
	var pulse := 0.5 + 0.5 * sin(_t * 3.0)
	var col := Color(0.4, 0.988, 0.945, 0.22 + 0.18 * pulse)
	draw_circle(Vector2.ZERO, radius, col)
	# 外环
	var ring := Color(0.4, 0.988, 0.945, 0.55 + 0.3 * pulse)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, ring, 1.5, true)
	# 中心箭头（指向这里）
	var s := 5.0 + 2.0 * pulse
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, s), Vector2(-s * 0.7, -s * 0.4), Vector2(s * 0.7, -s * 0.4)
	]), Color(0.4, 0.988, 0.945, 0.8))
	if _font != null:
		draw_string(_font, Vector2(-20, -radius - 4), "撤离点", HORIZONTAL_ALIGNMENT_CENTER,
			40, FONT_SIZE, Color(0.4, 0.988, 0.945, 0.95))
