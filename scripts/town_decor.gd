## 据点装饰（2026-12-15 重做）
## 俯视角的落脚点：屋顶民居 + 土路 + 围栏 + 营火 + 灯柱 + 木箱水缸 + 炊烟。
## 纯程序化绘制，不依赖额外素材；地面交给 terrain.gd 的 8px 地砖，
## 本节点只画地面之上的东西（z_index = -60，在背景/地形之上、交互物之下）。
extends Node2D

## 320×180 的据点视野（相机在原点，视野 ±160 × ±90）
const VIEW_W := 320.0
const VIEW_H := 180.0

# ---- 色板：暖棕"家"的基调（与 area_theme 的 home 一致） ----
const C_ROAD := Color("#6b4e2e")
const C_ROAD_EDGE := Color("#4b351d")
const C_ROAD_LIGHT := Color("#7a5b38")
const C_FENCE := Color("#6b4a28")
const C_FENCE_LIGHT := Color("#8c6640")
const C_FENCE_DARK := Color("#3a2614")
const C_OUTLINE := Color(0.10, 0.065, 0.035, 0.92)
const C_SHADOW := Color(0.05, 0.035, 0.02, 0.42)

var _t := 0.0
var _glow_tex: ImageTexture = null
## 每帧由 _draw_houses 收集的烟囱位置
var _smoke: Array = []


func _ready() -> void:
	z_index = -60        # 在背景/地形之上、交互物之下
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	_smoke.clear()
	_draw_roads()
	_draw_houses()
	_draw_fences()
	_draw_campfire(Vector2(0, 62))
	_draw_lantern(Vector2(-30, 24))
	_draw_lantern(Vector2(30, 24))
	_draw_details()
	_draw_smoke()


# ---------------- 道路 ----------------
## 十字土路：横向贯穿 + 纵向通到营火广场，中间加碎石颗粒
func _draw_roads() -> void:
	# 横向主路 y -4..18
	draw_rect(Rect2(-VIEW_W * 0.5, -4, VIEW_W, 22), C_ROAD, true)
	draw_rect(Rect2(-VIEW_W * 0.5, -4, VIEW_W, 1), C_ROAD_EDGE, true)
	draw_rect(Rect2(-VIEW_W * 0.5, 17, VIEW_W, 1), C_ROAD_EDGE, true)
	# 纵向路 x -10..10，从屏幕顶通到营火广场
	draw_rect(Rect2(-10, -VIEW_H * 0.5, 20, VIEW_H * 0.5 + 34), C_ROAD, true)
	draw_rect(Rect2(-10, -VIEW_H * 0.5, 1, VIEW_H * 0.5 + 34), C_ROAD_EDGE, true)
	draw_rect(Rect2(9, -VIEW_H * 0.5, 1, VIEW_H * 0.5 + 34), C_ROAD_EDGE, true)
	# 营火小广场（圆形土台）：中心与营火一致（0,62）
	draw_circle(Vector2(0, 62), 22.0, C_ROAD)
	draw_arc(Vector2(0, 62), 22.0, 0.0, TAU, 28, C_ROAD_EDGE, 1.0)
	# 碎石颗粒（确定性，不闪）
	for i in 110:
		var x := -156.0 + float((i * 53) % 312)
		var y := -3.0 + float((i * 31) % 20)
		if (i % 3) == 0:
			draw_rect(Rect2(x, y, 2, 1), C_ROAD_LIGHT, true)
		else:
			draw_rect(Rect2(x, y, 1, 1), C_ROAD_EDGE, true)
	for i in 50:
		var y2 := -86.0 + float((i * 67) % 116)
		var x2 := -9.0 + float((i * 17) % 18)
		draw_rect(Rect2(x2, y2, 1, 1), C_ROAD_LIGHT if i % 2 == 0 else C_ROAD_EDGE, true)


# ---------------- 民居 ----------------
## 四间沿街屋 + 两间角落小屋；交互点就站在各自屋门口
func _draw_houses() -> void:
	# (rect, roof 底色, 受光面, 暗面, 门中心比例, 天窗相对位置, 烟囱横向比例)
	_house(Rect2(-146, -88, 50, 30), Color("#6b4630"), Color("#82583a"), Color("#472d1b"),
		0.72, [Vector2(14, 7), Vector2(33, 7)], 0.80)
	_house(Rect2(-74, -88, 48, 28), Color("#5f4a35"), Color("#745b43"), Color("#3f2f20"),
		0.50, [Vector2(13, 7), Vector2(31, 7)], 0.24)
	_house(Rect2(6, -88, 46, 28), Color("#584a3d"), Color("#705e4e"), Color("#392e25"),
		0.55, [Vector2(12, 6), Vector2(29, 6)], 0.78)
	_house(Rect2(84, -88, 50, 30), Color("#6d5332"), Color("#836743"), Color("#49351f"),
		0.46, [Vector2(12, 7), Vector2(32, 7)], 0.76)
	_house(Rect2(-152, 32, 44, 26), Color("#64462f"), Color("#7b5a3d"), Color("#432b1a"),
		0.56, [Vector2(14, 6)], 0.78)
	_house(Rect2(106, 32, 44, 26), Color("#5d4a36"), Color("#755f46"), Color("#3d2f21"),
		0.44, [Vector2(13, 6)], 0.24)


func _house(r: Rect2, roof: Color, light: Color, dark: Color,
		door_ratio: float, skylights: Array, chimney_ratio: float = 0.78) -> void:
	# 地面投影（右下）
	draw_rect(Rect2(r.position + Vector2(4, 4), r.size), C_SHADOW, true)
	# 烟囱（先画，再被屋顶盖住底部）
	var cx := r.position.x + r.size.x * chimney_ratio
	draw_rect(Rect2(cx - 3, r.position.y - 4, 7, 12), dark, true)
	draw_rect(Rect2(cx - 2, r.position.y - 3, 5, 9), Color(dark.r * 1.5, dark.g * 1.5, dark.b * 1.5), true)
	draw_rect(Rect2(cx - 4, r.position.y - 5, 9, 2), Color(0.20, 0.14, 0.09), true)
	_smoke.append(Vector2(cx + 0.5, r.position.y - 5.0))
	# 屋顶底色
	draw_rect(r, roof, true)
	# 上半受光面
	var top_h := r.size.y * 0.46
	draw_rect(Rect2(r.position, Vector2(r.size.x, top_h)), light, true)
	# 瓦片横纹
	var y := r.position.y + 3.0
	while y < r.end.y - 1.0:
		draw_rect(Rect2(r.position.x + 1, y, r.size.x - 2, 1), Color(dark.r, dark.g, dark.b, 0.42), true)
		y += 3.0
	# 竖向瓦缝（交错排布）
	for row in range(int(r.size.y / 3.0)):
		var yy := r.position.y + 3.0 + float(row) * 3.0
		if yy >= r.end.y - 2.0:
			break
		var off := 4.0 if row % 2 == 0 else 8.0
		var xx := r.position.x + off
		while xx < r.end.x - 2.0:
			draw_rect(Rect2(xx, yy - 2.0, 1, 2), Color(dark.r, dark.g, dark.b, 0.28), true)
			xx += 8.0
	# 屋脊：一条暗线 + 上缘高光
	draw_rect(Rect2(r.position.x, r.position.y + top_h, r.size.x, 1.5), dark, true)
	draw_rect(Rect2(r.position.x + 1, r.position.y + top_h - 1.0, r.size.x - 2, 1), Color(1.0, 0.9, 0.7, 0.14), true)
	# 底边屋檐
	draw_rect(Rect2(r.position.x - 1, r.end.y - 1, r.size.x + 2, 3), dark, true)
	# 外轮廓
	draw_rect(r, C_OUTLINE, false, 1.0)
	# 天窗：深色木框 + 暖光
	for sk in skylights:
		var p: Vector2 = r.position + (sk as Vector2)
		draw_rect(Rect2(p.x - 1, p.y - 1, 8, 6), Color(0.18, 0.12, 0.07), true)
		draw_rect(Rect2(p.x, p.y, 6, 4), Color(1.0, 0.76, 0.42, 0.92), true)
		draw_rect(Rect2(p.x + 1, p.y + 1, 4, 2), Color(1.0, 0.92, 0.68, 0.95), true)
	# 门口：底部中间内凹 + 透出暖光
	var door_w := 8.0
	var dx := r.position.x + r.size.x * door_ratio - door_w * 0.5
	draw_rect(Rect2(dx - 1, r.end.y - 2, door_w + 2, 5), Color(0.14, 0.09, 0.05), true)
	draw_rect(Rect2(dx, r.end.y - 1, door_w, 3), Color(1.0, 0.70, 0.36, 0.88), true)
	draw_rect(Rect2(dx + 1, r.end.y, door_w - 2, 2), Color(1.0, 0.90, 0.66, 0.9), true)


# ---------------- 围栏 ----------------
func _draw_fences() -> void:
	var y_bot := 86.0
	var x_l := -156.0
	var x_r := 156.0
	var seg := 16.0
	# 底边围栏（中间留 24px 路口）
	var x := x_l
	while x < x_r:
		if absf(x + seg * 0.5) > 16.0:
			_fence(x, y_bot, seg, true)
		x += seg
	# 左右两侧围栏（从广场边缘往下到水缸附近）
	var y := 28.0
	while y < y_bot - 4.0:
		_fence(x_l, y, seg, false)
		_fence(x_r, y, seg, false)
		y += seg


## 一段围栏：两根立柱 + 横杆 + 底部投影
func _fence(x: float, y: float, length: float, horizontal: bool) -> void:
	if horizontal:
		draw_rect(Rect2(x + 1, y + 3, length, 1), C_FENCE_DARK, true)
		draw_rect(Rect2(x, y + 1, length, 2), C_FENCE_LIGHT, true)
		draw_rect(Rect2(x, y - 3, 2, 8), C_FENCE, true)
		draw_rect(Rect2(x + length - 2, y - 3, 2, 8), C_FENCE, true)
	else:
		draw_rect(Rect2(x + 3, y + 1, 1, length), C_FENCE_DARK, true)
		draw_rect(Rect2(x + 1, y, 2, length), C_FENCE_LIGHT, true)
		draw_rect(Rect2(x - 3, y, 8, 2), C_FENCE, true)
		draw_rect(Rect2(x - 3, y + length - 2, 8, 2), C_FENCE, true)


# ---------------- 营火（据点视觉焦点） ----------------
func _get_glow_texture() -> ImageTexture:
	if _glow_tex != null:
		return _glow_tex
	const SIZE := 96
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var center := Vector2(SIZE * 0.5, SIZE * 0.5)
	var maxd := SIZE * 0.5
	for py in SIZE:
		for px in SIZE:
			var d := Vector2(px + 0.5, py + 0.5).distance_to(center) / maxd
			if d >= 1.0:
				img.set_pixel(px, py, Color(1, 1, 1, 0))
				continue
			# 径向渐变一次画完，避免多层 draw_circle 的同心圆台阶
			var fall := pow(1.0 - d, 2.3)
			img.set_pixel(px, py, Color(1.0, lerpf(0.50, 0.84, 1.0 - d), lerpf(0.16, 0.46, 1.0 - d), fall * 0.62))
	_glow_tex = ImageTexture.create_from_image(img)
	return _glow_tex


func _draw_campfire(c: Vector2) -> void:
	var flicker := 1.0 + sin(_t * 4.2) * 0.07 + sin(_t * 9.7) * 0.04
	# 柔光（径向渐变贴图）
	var glow := _get_glow_texture()
	if glow != null:
		var gs := 94.0 * flicker
		draw_texture_rect(glow, Rect2(c - Vector2(gs * 0.5, gs * 0.5), Vector2(gs, gs)), false)
	# 石圈
	for i in 10:
		var a := TAU * float(i) / 10.0 + 0.22
		var p := c + Vector2(cos(a) * 15.0, sin(a) * 8.5 + 3.0)
		draw_circle(p + Vector2(0.5, 1.2), 2.7, Color(0.14, 0.11, 0.08))
		draw_circle(p, 2.3, Color(0.38, 0.35, 0.31))
		draw_rect(Rect2(p.x - 1.5, p.y - 1.7, 2.8, 1.0), Color(0.58, 0.55, 0.5, 0.75), true)
	# 柴堆（交叉木条 + 高光）
	draw_line(c + Vector2(-10, 4), c + Vector2(9, 7), Color(0.16, 0.10, 0.06), 3.0)
	draw_line(c + Vector2(-8, 7), c + Vector2(9, 3), Color(0.20, 0.12, 0.07), 3.0)
	draw_line(c + Vector2(-8, 3), c + Vector2(8, 6), Color(0.32, 0.20, 0.11), 1.0)
	# 三层火焰（外焰橙 → 中焰金 → 内焰亮黄），加左右两条小火舌
	var h := 16.0 * flicker
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-6, 4), c + Vector2(-3, -h * 0.55), c + Vector2(0, -h),
		c + Vector2(3, -h * 0.62), c + Vector2(6, 4)]), Color(1.0, 0.50, 0.14, 0.95))
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-9, 3), c + Vector2(-7, -h * 0.34), c + Vector2(-4, -h * 0.05),
		c + Vector2(-2, 4)]), Color(1.0, 0.44, 0.12, 0.8))
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(8, 3), c + Vector2(6, -h * 0.3), c + Vector2(3, 4)]), Color(1.0, 0.44, 0.12, 0.8))
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-4, 4), c + Vector2(0, -h * 0.68), c + Vector2(4, 4)]), Color(1.0, 0.72, 0.28, 0.98))
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-2, 4), c + Vector2(0, -h * 0.38), c + Vector2(2, 4)]), Color(1.0, 0.95, 0.70, 1.0))
	# 火星：按相位循环向上飘
	for i in 8:
		var phase := fmod(_t * (0.42 + float(i % 3) * 0.07) + float(i) * 0.137, 1.0)
		var px := c.x + sin(float(i) * 2.3 + phase * 5.0) * (4.5 + float(i % 4) * 1.8)
		var py := c.y - 4.0 - phase * (24.0 + float(i % 3) * 6.0)
		var a := (1.0 - phase) * 0.95
		draw_rect(Rect2(px, py, 1.5, 1.5), Color(1.0, 0.80, 0.42, a), true)


# ---------------- 灯柱 ----------------
func _draw_lantern(p: Vector2) -> void:
	# 地面投影 + 灯柱
	draw_rect(Rect2(p.x + 2, p.y + 1, 9, 2), C_SHADOW, true)
	draw_rect(Rect2(p.x - 1, p.y - 13, 3, 14), Color(0.25, 0.17, 0.10), true)
	draw_rect(Rect2(p.x, p.y - 13, 1, 13), Color(0.42, 0.30, 0.17), true)
	# 灯箱
	draw_rect(Rect2(p.x - 3, p.y - 20, 7, 8), Color(0.18, 0.12, 0.07), true)
	draw_rect(Rect2(p.x - 2, p.y - 19, 5, 6), Color(1.0, 0.78, 0.42, 0.95), true)
	draw_rect(Rect2(p.x - 1, p.y - 18, 3, 3), Color(1.0, 0.95, 0.75, 1.0), true)
	draw_rect(Rect2(p.x - 4, p.y - 22, 9, 2), Color(0.25, 0.17, 0.10), true)
	# 光晕
	var glow := _get_glow_texture()
	if glow != null:
		var gs := 34.0 + sin(_t * 3.0 + p.x) * 2.0
		draw_texture_rect(glow, Rect2(Vector2(p.x, p.y - 16) - Vector2(gs * 0.5, gs * 0.5), Vector2(gs, gs)), false)


# ---------------- 小物件 ----------------
func _draw_details() -> void:
	_crate(Vector2(-98, -22))
	_crate(Vector2(-90, -28))
	_barrel(Vector2(52, -26))
	_barrel(Vector2(-126, 62))
	_hay(Vector2(132, 24))
	_hay(Vector2(-70, 64))
	# 草簇与小石子
	for i in 18:
		var gx := -150.0 + float((i * 71) % 300)
		var gy := 26.0 + float((i * 43) % 56)
		if absf(gx) < 30.0 and absf(gy - 62.0) < 30.0:
			continue
		_grass(Vector2(gx, gy))
	for i in 14:
		var px := -148.0 + float((i * 59) % 296)
		var py := 24.0 + float((i * 41) % 60)
		if absf(px) < 26.0 and absf(py - 62.0) < 24.0:
			continue
		draw_rect(Rect2(px, py, 2, 1), Color(0.30, 0.23, 0.14, 0.8), true)


func _crate(p: Vector2) -> void:
	draw_rect(Rect2(p.x + 2, p.y + 2, 12, 12), C_SHADOW, true)
	draw_rect(Rect2(p.x, p.y, 12, 12), Color(0.50, 0.35, 0.19), true)
	draw_rect(Rect2(p.x, p.y, 12, 3), Color(0.64, 0.47, 0.27), true)
	draw_rect(Rect2(p.x, p.y, 1, 12), Color(0.34, 0.22, 0.11), true)
	draw_line(p + Vector2(2, 2), p + Vector2(5, 5), Color(0.32, 0.21, 0.10), 1.0)
	draw_rect(Rect2(p.x, p.y, 12, 12), C_OUTLINE, false, 1.0)


func _barrel(p: Vector2) -> void:
	draw_circle(p + Vector2(1.5, 1.8), 6.5, C_SHADOW)
	draw_circle(p, 6.5, Color(0.44, 0.30, 0.17))
	draw_circle(p, 5.0, Color(0.36, 0.24, 0.13))
	draw_circle(p + Vector2(0.3, -0.3), 4.4, Color(0.26, 0.17, 0.09))
	draw_arc(p, 6.3, 0.0, TAU, 16, Color(0.62, 0.48, 0.30, 0.9), 1.0)
	draw_rect(Rect2(p.x - 5.0, p.y - 4.5, 10.0, 1.2), Color(0.30, 0.20, 0.11, 0.8), true)


func _hay(p: Vector2) -> void:
	draw_circle(p + Vector2(1.5, 1.8), 7.8, C_SHADOW)
	draw_circle(p, 7.6, Color(0.66, 0.53, 0.25))
	draw_circle(p + Vector2(-0.6, -0.8), 6.4, Color(0.76, 0.63, 0.32))
	for i in 5:
		var a := TAU * float(i) / 5.0 + 0.3
		draw_line(p, p + Vector2(cos(a), sin(a)) * 6.0, Color(0.58, 0.46, 0.22), 1.0)
	draw_arc(p, 7.6, 0.0, TAU, 16, Color(0.40, 0.31, 0.15, 0.9), 1.0)


func _grass(p: Vector2) -> void:
	var col := Color(0.44, 0.42, 0.22, 0.8)
	draw_line(p, p + Vector2(-1.5, -3.0), col, 1.0)
	draw_line(p, p + Vector2(0.0, -3.5), col, 1.0)
	draw_line(p, p + Vector2(1.5, -2.6), col, 1.0)


func _draw_smoke() -> void:
	for s in _smoke:
		var base: Vector2 = s
		for i in 5:
			var phase := fmod(_t * 0.22 + float(i) / 5.0, 1.0)
			var p := base + Vector2(sin(phase * 5.0 + base.x) * 3.5 + phase * 7.0, -phase * 24.0)
			var a := (1.0 - phase) * 0.26
			var rad := 1.6 + phase * 3.2
			draw_circle(p, rad, Color(0.80, 0.78, 0.74, a))
