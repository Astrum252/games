## 据点场景装饰：用代码画出营地（房子/道路/围栏/营火），让据点像个"地方"而不是空地。
##
## 挂到 Town 根节点下，在 Interactables 之前绘制（z_index 更低）。
## 全部程序化绘制，不依赖额外素材。
extends Node2D

## 320×180 的据点视野（相机在原点，视野 ±160 × ±90）
const VIEW_W := 320.0
const VIEW_H := 180.0

## 配色（暖橙"家"的基调，与 area_theme 的 home 一致）
const C_GROUND := Color("#5e4220")
const C_GROUND_EDGE := Color("#4a3418")
const C_ROAD := Color("#755530")
const C_ROAD_EDGE := Color("#4a3418")
const C_WALL := Color("#7a5a30")
const C_WALL_DARK := Color("#5a4020")
const C_ROOF := Color("#6e4526")
const C_ROOF_LIGHT := Color("#875733")
const C_FENCE := Color("#6b4a28")
const C_FENCE_LIGHT := Color("#84603a")
const C_CAMP_FIRE := Color("#ff8a2a")
const C_CAMP_GLOW := Color(1.0, 0.55, 0.15, 0.12)

var _t := 0.0


func _ready() -> void:
	z_index = -60        # 在背景之上、交互物之下
	# 营火要闪，所以每帧重绘
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	_draw_ground()
	_draw_roads()
	_draw_houses()
	_draw_fences()
	_draw_campfire(Vector2(0, 44))
	_draw_details()


## 地面：暖色土 + 边缘压暗，形成"这块地被打理过"的感觉
func _draw_ground() -> void:
	var r := Rect2(-VIEW_W * 0.5, -VIEW_H * 0.5, VIEW_W, VIEW_H)
	draw_rect(r, C_GROUND, true)
	# 四周压暗（营地边界）
	var edge := 14.0
	draw_rect(Rect2(r.position, Vector2(r.size.x, edge)), C_GROUND_EDGE, true)
	draw_rect(Rect2(r.position.x, r.end.y - edge, r.size.x, edge), C_GROUND_EDGE, true)
	draw_rect(Rect2(r.position, Vector2(edge, r.size.y)), C_GROUND_EDGE, true)
	draw_rect(Rect2(r.end.x - edge, r.position.y, edge, r.size.y), C_GROUND_EDGE, true)


## 道路：十字主路 + 通往各功能点的支路（让玩家知道"去哪"）
func _draw_roads() -> void:
	# 主路：横向贯穿
	draw_rect(Rect2(-VIEW_W * 0.5, -6, VIEW_W, 22), C_ROAD, true)
	draw_rect(Rect2(-VIEW_W * 0.5, -6, VIEW_W, 1), C_ROAD_EDGE, true)
	draw_rect(Rect2(-VIEW_W * 0.5, 15, VIEW_W, 1), C_ROAD_EDGE, true)
	# 主路：纵向（从上方通到营火）
	draw_rect(Rect2(-9, -VIEW_H * 0.5, 18, VIEW_H * 0.5 + 20), C_ROAD, true)
	draw_rect(Rect2(-9, -VIEW_H * 0.5, 1, VIEW_H * 0.5 + 20), C_ROAD_EDGE, true)
	draw_rect(Rect2(8, -VIEW_H * 0.5, 1, VIEW_H * 0.5 + 20), C_ROAD_EDGE, true)


## 房子：俯视屋顶 + 投影，围成一个院子
func _draw_houses() -> void:
	# 房子要避开交互物位置，否则会把可交互的图标盖住。
	# 交互物在：(-96,-34)锻造 / (-32,-52)NPC / (56,-40)档案 / (112,-46)传送 / (-136,60)重置 / (0,40)玩家
	# 布局：房子排在视野四角 + 顶部，中间留出十字道路和所有交互点
	_house(Vector2(-148, -86), Vector2(46, 32))    # 左上角仓库
	_house(Vector2(-148, 30), Vector2(40, 30))     # 左下角
	_house(Vector2(96, -86), Vector2(50, 32))      # 右上角
	_house(Vector2(96, 30), Vector2(44, 30))       # 右下角
	_house(Vector2(-16, -88), Vector2(56, 26))     # 顶部主屋


## 一间房：投影 + 屋顶 + 屋脊 + 天窗
func _house(pos: Vector2, sz: Vector2) -> void:
	# 投影
	draw_rect(Rect2(pos + Vector2(3, 3), sz), C_WALL_DARK, true)
	# 屋顶
	draw_rect(Rect2(pos, sz), C_ROOF, true)
	# 屋顶受光面（上侧）
	draw_rect(Rect2(pos, Vector2(sz.x, sz.y * 0.42)), C_ROOF_LIGHT, true)
	# 屋脊线
	draw_rect(Rect2(pos.x, pos.y + sz.y * 0.42, sz.x, 2), C_WALL_DARK, true)
	# 轮廓
	draw_rect(Rect2(pos, sz), Color(0.15, 0.09, 0.05, 0.9), false, 1.0)
	# 天窗/烟囱口
	var cx := pos.x + sz.x * 0.5
	draw_rect(Rect2(cx - 5, pos.y + 6, 10, 8), C_WALL_DARK, true)


## 围栏：院落边界，留出路口
func _draw_fences() -> void:
	var y_top := -96.0
	var y_bot := 84.0
	var x_l := -152.0
	var x_r := 152.0
	var seg := 16.0
	# 上下围栏（中间留 24px 路口给纵向主路）
	var x := x_l
	while x < x_r:
		if absf(x) > 14.0:
			_fence(x, y_top, seg, true)
			_fence(x, y_bot, seg, true)
		x += seg
	# 左右围栏（中间留路口给横向主路）
	var y := y_top + seg
	while y < y_bot:
		if absf(y) > 14.0:
			_fence(x_l, y, seg, false)
			_fence(x_r, y, seg, false)
		y += seg


## 一段围栏：两根立柱 + 横杆
func _fence(x: float, y: float, length: float, horizontal: bool) -> void:
	if horizontal:
		draw_rect(Rect2(x, y, length, 2), C_FENCE_LIGHT, true)   # 横杆
		draw_rect(Rect2(x, y - 3, 2, 8), C_FENCE, true)         # 立柱
	else:
		draw_rect(Rect2(x, y, 2, length), C_FENCE_LIGHT, true)
		draw_rect(Rect2(x - 3, y, 8, 2), C_FENCE, true)


## 营火：光晕 + 火焰 + 柴堆 + 火星（据点的视觉焦点）
func _draw_campfire(c: Vector2) -> void:
	var flicker := 1.0 + sin(_t * 4.2) * 0.09 + sin(_t * 9.1) * 0.05
	# 三层光晕
	for i in 6:
		var k := float(i) / 6.0
		draw_circle(c, (26.0 - k * 20.0) * flicker,
			Color(1.0, 0.55, 0.18, 0.06 + k * 0.05))
	# 柴堆（交叉木条）
	draw_line(c + Vector2(-11, 5), c + Vector2(11, 8), Color(0.22, 0.13, 0.07), 3.0)
	draw_line(c + Vector2(-10, 8), c + Vector2(10, 4), Color(0.26, 0.16, 0.09), 3.0)
	# 三层火焰
	var h := 15.0 * flicker
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-6, 4), c + Vector2(0, -h), c + Vector2(6, 4)]),
		Color(1.0, 0.5, 0.12, 0.95))
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-4, 4), c + Vector2(0, -h * 0.66), c + Vector2(4, 4)]),
		Color(1.0, 0.72, 0.28, 0.98))
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-2, 4), c + Vector2(0, -h * 0.36), c + Vector2(2, 4)]),
		Color(1.0, 0.94, 0.66, 1.0))
	# 火星
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_t * 3.0) % 800
	for i in 5:
		var px := c.x + rng.randf_range(-7, 7)
		var py := c.y - rng.randf_range(10, 34)
		draw_rect(Rect2(px, py, 1.5, 1.5),
			Color(1.0, 0.82, 0.42, rng.randf_range(0.3, 0.9)), true)


## 零碎细节：木箱/水缸/草堆，让空地有生活感
func _draw_details() -> void:
	# 木箱（俯视：方块 + 顶面对角线）
	_crate(Vector2(-72, 52))
	_crate(Vector2(66, 52))
	_crate(Vector2(-104, -18))
	# 水缸（圆）
	_barrel(Vector2(96, -18))
	_barrel(Vector2(30, 62))
	# 草堆
	_hay(Vector2(-140, -12))
	_hay(Vector2(140, 20))


func _crate(p: Vector2) -> void:
	draw_rect(Rect2(p + Vector2(1.5, 1.5), Vector2(11, 11)), Color(0.2, 0.12, 0.06), true)
	draw_rect(Rect2(p, Vector2(11, 11)), Color(0.46, 0.31, 0.16), true)
	draw_line(p + Vector2(1, 1), p + Vector2(10, 10), Color(0.3, 0.19, 0.1), 1.0)
	draw_line(p + Vector2(10, 1), p + Vector2(1, 10), Color(0.3, 0.19, 0.1), 1.0)
	draw_rect(Rect2(p, Vector2(11, 11)), Color(0.16, 0.1, 0.05, 0.9), false, 1.0)


func _barrel(p: Vector2) -> void:
	draw_circle(p + Vector2(1, 1.5), 6.0, Color(0.2, 0.12, 0.06))
	draw_circle(p, 6.0, Color(0.42, 0.28, 0.15))
	draw_circle(p, 3.5, Color(0.32, 0.21, 0.11))
	draw_arc(p, 6.0, 0.0, TAU, 14, Color(0.16, 0.1, 0.05, 0.9), 1.0)


func _hay(p: Vector2) -> void:
	draw_circle(p + Vector2(1, 1.5), 7.0, Color(0.2, 0.14, 0.06))
	draw_circle(p, 7.0, Color(0.62, 0.5, 0.24))
	for i in 5:
		var a := TAU * float(i) / 5.0
		draw_line(p, p + Vector2(cos(a), sin(a)) * 5.5,
			Color(0.5, 0.4, 0.18), 1.0)
