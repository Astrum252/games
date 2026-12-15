## 据点内可交互实体（锻造台/NPC/档案室/路牌/清档）
## 自身负责画：地面光斑 + 名牌文字；靠近时由 town.gd 置 near 高亮。
extends Area2D

const FontUtil := preload("res://scripts/font_util.gd")

@export var label: String = "交互"
## 世界里的招牌短名（常显 2~4 字）；为空时回退到 label
@export var title: String = ""
## 交互动作 id（town.gd 里分发）
@export var action: String = ""

var near: bool = false
var _t: float = 0.0
var _font: Font = null


func _ready() -> void:
	monitoring = true
	monitorable = true
	_font = FontUtil.get_font()
	_t = randf() * 3.0     # 各牌子呼吸相位错开
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	# 地面投影（俯视角：压扁的椭圆）
	var shadow_rx := 8.5
	var shadow_ry := 4.2
	_draw_ellipse(Vector2(0, 6), shadow_rx, shadow_ry, Color(0.04, 0.03, 0.02, 0.38))
	# 靠近时：脚下暖金光环（呼吸）
	if near:
		var pulse := 0.65 + 0.35 * sin(_t * 5.0)
		_draw_ellipse(Vector2(0, 6), 12.5 + pulse * 1.2, 6.2 + pulse * 0.6,
			Color(1.0, 0.82, 0.42, 0.55 + 0.25 * pulse), 1.2)
	# 名牌文字：常显（暗色描边，避免压在屋顶上看不清）；靠近时提亮
	var name_text := title if title != "" else label
	if name_text == "" or _font == null:
		return
	var size := 8
	var w := _font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := Vector2(-w * 0.5, -14.0)
	# 底衬：半透明深色小条，保证在任何屋顶/地面上都能读
	draw_rect(Rect2(pos.x - 3.0, pos.y - size + 1.0, w + 6.0, size + 3.0),
		Color(0.05, 0.035, 0.02, 0.62 if near else 0.42), true)
	draw_string(_font, pos + Vector2(1, 1), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
		Color(0.02, 0.015, 0.01, 0.95))
	var col := Color(1.0, 0.90, 0.66, 1.0) if near else Color(0.86, 0.78, 0.62, 0.85)
	draw_string(_font, pos, name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _draw_ellipse(center: Vector2, rx: float, ry: float, col: Color, width: float = -1.0) -> void:
	var pts := PackedVector2Array()
	var segs := 18
	for i in range(segs + 1):
		var a := TAU * float(i) / float(segs)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	if width < 0.0:
		draw_colored_polygon(pts, col)
	else:
		pts.remove_at(pts.size() - 1)
		pts.append(pts[0])
		draw_polyline(pts, col, width, true)
