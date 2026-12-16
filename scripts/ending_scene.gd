## 归家结局背景（2026-12-16）：走完 18 段后，黎明时分站在自家门前
## 与标题（夜）、营地（夜火）对照：这里是「天亮」—— 冷青的残夜 → 橘金的朝霞 →
## 地平线上将要升起的太阳光晕；远山剪影退到两侧；一条路从画面下方通向中央的小屋。
## 小屋亮着一扇暖窗，门口站着一个卸下背剑的旅人剪影（就是玩家）。
## 纯程序化绘制，无外部素材；文字/统计由 ending.gd 的 UI 层绘制。
extends Node2D

const W := 320.0
const H := 180.0
const HORIZON := 118.0
const SUN_POS := Vector2(206.0, 114.0)     # 朝阳在小屋右侧露出半轮（不被屋身挡住）
const HOUSE_POS := Vector2(160.0, 104.0)

const C_SKY_TOP := Color("#0b1226")
const C_SKY_MID := Color("#1c2a4c")
const C_SKY_LOW := Color("#6a4a5e")
const C_SKY_GLOW := Color("#e6a35e")
const C_HILL_FAR := Color("#3a3248")
const C_HILL_NEAR := Color("#1d1a28")
const C_GROUND_TOP := Color("#221d24")
const C_GROUND_BOT := Color("#151116")
const C_ROAD_NEAR := Color("#5a4434")
const C_ROAD_EDGE := Color("#8a6644")
const C_HOUSE_WALL := Color("#1e1a24")
const C_HOUSE_ROOF := Color("#14111c")
const C_WINDOW := Color("#ffcf6e")
const C_PINE := Color("#10111c")

var _t := 0.0
var _stars: Array = []
var _motes: Array = []
var _pines: Array = []
var _soft_tex: ImageTexture = null
var _ridge_far: PackedVector2Array = PackedVector2Array()
var _ridge_near: PackedVector2Array = PackedVector2Array()

func _ready() -> void:
	z_index = -5
	_build()
	set_process(true)

func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	_stars.clear()
	for i in 60:
		# 只剩高处还看得见星（天快亮了）
		_stars.append({
			"p": Vector2(rng.randf_range(0.0, W), rng.randf_range(0.0, 56.0)),
			"sz": 1.0 if rng.randf() < 0.86 else 2.0,
			"a": rng.randf_range(0.15, 0.6),
			"ph": rng.randf_range(0.0, TAU),
			"sp": rng.randf_range(0.4, 1.4),
			"warm": rng.randf() < 0.3,
		})
	_ridge_far = _make_ridge(96.0, 12.0, 0.020, 0.8, 33)
	_ridge_near = _make_ridge(106.0, 8.0, 0.032, 2.4, 29)
	_pines.clear()
	for i in 9:
		var left := i < 5
		var x := rng.randf_range(4.0, 86.0) if left else rng.randf_range(236.0, 316.0)
		var edge := absf(x - 160.0) / 160.0
		var h := rng.randf_range(18.0, 34.0) * (0.55 + 0.6 * edge)
		_pines.append({"x": x, "h": h, "skew": rng.randf_range(-0.16, 0.16), "base": HORIZON + rng.randf_range(1.0, 6.0)})
	_motes.clear()
	for i in 14:
		_motes.append({
			"p": Vector2(rng.randf_range(20.0, 300.0), rng.randf_range(60.0, 150.0)),
			"sp": rng.randf_range(0.05, 0.12),
			"ph": rng.randf_range(0.0, 1.0),
			"sw": rng.randf_range(4.0, 12.0),
		})

func _make_ridge(base_y: float, amp: float, freq: float, phase: float, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps + 1):
		var x := W * float(i) / float(steps)
		# 中央压得很低，让朝阳露出来
		var center_dip := (1.0 - clampf(absf(x - 160.0) / 95.0, 0.0, 1.0)) * (amp * 1.35)
		# center_dip 取正 = 山脊在中央向下凹，凹口让朝阳露出来
		var y := base_y + center_dip + sin(x * freq + phase) * amp + sin(x * freq * 2.3 + phase * 1.7) * amp * 0.4
		pts.append(Vector2(x, y))
	return pts

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	_draw_sky()
	_draw_stars()
	_draw_sun_glow()
	_draw_horizon_band()
	_draw_ridges()
	_draw_sun_disc()
	_draw_ground()
	_draw_road()
	_draw_pines()
	_draw_house()
	_draw_traveler()
	_draw_motes()
	_draw_scrim()

func _draw_sky() -> void:
	for y in int(HORIZON + 6.0):
		var t := float(y) / HORIZON
		var col := C_SKY_TOP.lerp(C_SKY_MID, clampf(t / 0.55, 0.0, 1.0))
		if t > 0.55:
			col = col.lerp(C_SKY_LOW, clampf((t - 0.55) / 0.30, 0.0, 1.0))
		if t > 0.85:
			col = col.lerp(C_SKY_GLOW, clampf((t - 0.85) / 0.15, 0.0, 1.0))
		draw_rect(Rect2(0.0, float(y), W, 1.0), col, true)

func _draw_stars() -> void:
	for s in _stars:
		var d: Dictionary = s
		var tw := 0.7 + 0.3 * sin(_t * float(d["sp"]) + float(d["ph"]))
		var a := float(d["a"]) * tw
		var col := Color(1.0, 0.92, 0.78, a) if bool(d["warm"]) else Color(0.82, 0.88, 1.0, a)
		var p: Vector2 = d["p"]
		var sz: float = d["sz"]
		draw_rect(Rect2(p, Vector2(sz, sz)), col, true)

## 地平线上的朝阳：还只露出半轮，光晕缓缓呼吸
func _draw_sun_glow() -> void:
	var c := SUN_POS + Vector2(0.0, 2.0 + sin(_t * 0.5) * 0.4)
	_soft_glow(c, 230.0, Color(1.0, 0.72, 0.42, 0.22 + 0.02 * sin(_t * 0.8)))
	_soft_glow(c, 112.0, Color(1.0, 0.82, 0.52, 0.30))
	_soft_glow(c, 48.0, Color(1.0, 0.92, 0.72, 0.36))

## 半轮太阳本体（画在山脊之后、地面之前：山脊中央的凹口让朝阳露出来，地面盖住下半轮）
func _draw_sun_disc() -> void:
	var c := SUN_POS + Vector2(0.0, 2.0 + sin(_t * 0.5) * 0.4)
	draw_circle(c, 12.0, Color("#ffe7a8"))
	draw_circle(c, 10.0, Color("#fff3c8"))

func _draw_horizon_band() -> void:
	# 朝霞横带：几缕水平亮线，随时间缓慢明暗
	for i in 5:
		var y := HORIZON - 4.0 - float(i) * 2.4
		var a := (0.14 - float(i) * 0.022) * (0.8 + 0.2 * sin(_t * 0.7 + float(i)))
		var half := 96.0 - float(i) * 12.0
		draw_rect(Rect2(160.0 - half, y, half * 2.0, 1.0), Color(1.0, 0.78, 0.52, a), true)

func _draw_ridges() -> void:
	_fill_ridge(_ridge_far, C_HILL_FAR)
	_fill_ridge(_ridge_near, C_HILL_NEAR)

func _fill_ridge(pts: PackedVector2Array, col: Color) -> void:
	var poly := PackedVector2Array()
	for p in pts:
		poly.append(p)
	poly.append(Vector2(W, HORIZON + 8.0))
	poly.append(Vector2(0.0, HORIZON + 8.0))
	draw_colored_polygon(poly, col)

func _draw_ground() -> void:
	for y in range(int(HORIZON), int(H)):
		var t := float(y - int(HORIZON)) / maxf(1.0, H - HORIZON)
		draw_rect(Rect2(0.0, float(y), W, 1.0), C_GROUND_TOP.lerp(C_GROUND_BOT, t), true)
	# 朝霞洒在地面上的暖色反光（近地平线最亮，向下衰减）
	for i in 26:
		var t := float(i) / 26.0
		var half := 26.0 + t * 70.0
		draw_rect(Rect2(160.0 - half, HORIZON + float(i), half * 2.0, 1.0), Color(1.0, 0.72, 0.42, 0.075 * (1.0 - t)), true)

func _draw_road() -> void:
	var steps := 42
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var y0 := HORIZON + (H - HORIZON) * t0
		var y1 := HORIZON + (H - HORIZON) * t1
		var w0 := 2.0 + 112.0 * pow(t0, 1.25)
		var w1 := 2.0 + 112.0 * pow(t1, 1.25)
		var col := C_ROAD_NEAR.lerp(C_ROAD_EDGE, pow(t0, 1.4) * 0.5)
		col.a = 1.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(160.0 - w0 * 0.5, y0), Vector2(160.0 + w0 * 0.5, y0),
			Vector2(160.0 + w1 * 0.5, y1), Vector2(160.0 - w1 * 0.5, y1)]), col)
	for i in 28:
		var t0 := float(i) / 28.0
		var t1 := float(i + 1.0) / 28.0
		var y0 := HORIZON + (H - HORIZON) * t0
		var y1 := HORIZON + (H - HORIZON) * t1
		var w0 := 1.2 + 56.0 * pow(t0, 1.25)
		var w1 := 1.2 + 56.0 * pow(t1, 1.25)
		var a := (0.16 + 0.34 * t0) * (0.8 + 0.2 * sin(float(i) * 1.9))
		var ec := Color(C_ROAD_EDGE.r, C_ROAD_EDGE.g, C_ROAD_EDGE.b, a)
		draw_line(Vector2(160.0 - w0, y0), Vector2(160.0 - w1, y1), ec, 1.0)
		draw_line(Vector2(160.0 + w0, y0), Vector2(160.0 + w1, y1), ec, 1.0)

func _draw_pines() -> void:
	for p in _pines:
		_pine(float(p["x"]), float(p["base"]), float(p["h"]), float(p["skew"]), C_PINE)

func _pine(x: float, base_y: float, h: float, skew: float, col: Color) -> void:
	var layers := 4
	for i in layers:
		var f := float(i) / float(layers)
		var y0 := base_y - h * (0.25 + 0.75 * f)
		var y1 := base_y - h * (0.55 + 0.75 * f * 0.75)
		var half := (h * 0.26) * (1.0 - f * 0.72) + 1.0
		var cx := x + skew * h * f
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - half, y0), Vector2(cx + skew * h * 0.15, y1), Vector2(cx + half, y0)]), col)
	draw_rect(Rect2(x - 1.0, base_y - h * 0.3, 2.0, h * 0.3), col, true)

## 家：一幢压着雪/霜的坡顶小屋，亮着一扇暖窗，烟囱冒着细细的炊烟
func _draw_house() -> void:
	var hx := HOUSE_POS.x
	var hy := HOUSE_POS.y
	# 屋后暖光（窗光透过晨雾）
	_soft_glow(Vector2(hx + 6.0, hy + 2.0), 56.0, Color(1.0, 0.76, 0.4, 0.24))
	# 屋身
	draw_rect(Rect2(hx - 19.0, hy - 9.0, 42.0, 20.0), C_HOUSE_WALL, true)
	# 屋檐下的暗部
	draw_rect(Rect2(hx - 19.0, hy - 9.0, 42.0, 3.0), Color(0.09, 0.08, 0.11, 0.9), true)
	# 坡顶（左右两坡，带一点积雪边）
	draw_colored_polygon(PackedVector2Array([
		Vector2(hx - 25.0, hy - 8.0), Vector2(hx - 2.0, hy - 24.0),
		Vector2(hx + 26.0, hy - 8.0)]), C_HOUSE_ROOF)
	draw_line(Vector2(hx - 25.0, hy - 8.0), Vector2(hx - 2.0, hy - 24.0), Color(0.82, 0.78, 0.74, 0.35), 1.0)
	draw_line(Vector2(hx - 2.0, hy - 24.0), Vector2(hx + 26.0, hy - 8.0), Color(0.82, 0.78, 0.74, 0.28), 1.0)
	# 烟囱 + 炊烟
	draw_rect(Rect2(hx + 12.0, hy - 22.0, 5.0, 10.0), Color(0.12, 0.11, 0.15), true)
	for i in 14:
		var ph := fmod(_t * 0.16 + float(i) * 0.14, 1.0)
		var sy := hy - 24.0 - ph * 26.0
		var sx := hx + 14.5 + sin(ph * 5.0 + float(i)) * 3.0 + ph * 6.0
		var a := sin(ph * PI) * 0.3
		_soft_glow(Vector2(sx, sy), 10.0 + ph * 10.0, Color(0.76, 0.74, 0.8, a))
	# 窗：两格，暖黄；灯光轻微呼吸 + 柔光
	var flick := 0.86 + 0.14 * sin(_t * 5.3) * sin(_t * 2.1 + 0.7)
	draw_rect(Rect2(hx - 4.0, hy - 3.0, 13.0, 10.0), Color(0.08, 0.06, 0.05), true)
	draw_rect(Rect2(hx - 2.5, hy - 1.5, 10.0, 7.0), Color(C_WINDOW.r * flick, C_WINDOW.g * flick, C_WINDOW.b * flick, 1.0), true)
	draw_rect(Rect2(hx + 2.0, hy - 1.5, 1.0, 7.0), Color(0.08, 0.06, 0.05), true)
	draw_rect(Rect2(hx - 2.5, hy + 1.4, 10.0, 1.0), Color(0.08, 0.06, 0.05), true)
	_soft_glow(Vector2(hx + 2.5, hy + 2.0), 28.0, Color(1.0, 0.8, 0.45, 0.28 * flick))
	# 门：半掩，门缝里透出一点光
	draw_rect(Rect2(hx + 18.0, hy - 1.0, 7.0, 12.0), Color(0.10, 0.085, 0.09), true)
	draw_rect(Rect2(hx + 19.4, hy - 0.2, 1.4, 10.4), Color(1.0, 0.82, 0.5, 0.55), true)
	# 门口台阶
	draw_rect(Rect2(hx + 15.0, hy + 11.0, 13.0, 1.6), Color(0.24, 0.20, 0.21), true)

## 归家的人：站在门口，背上的剑已经放下来了 —— 一个放下行囊的剪影
func _draw_traveler() -> void:
	# 站得稍靠里一点（在底层统计带之上），归家人的剪影完整可见
	var bx := 136.0
	var by := HORIZON + 7.5 + sin(_t * 1.4) * 0.35
	var body := Color("#0b0c15")
	var rim := Color(1.0, 0.80, 0.52, 0.62)
	# 落影（朝画面左侧拉长，晨光从右侧来）
	draw_colored_polygon(PackedVector2Array([
		Vector2(bx - 4.0, by + 0.5), Vector2(bx + 5.0, by + 0.5),
		Vector2(bx - 1.0, by + 3.0), Vector2(bx - 12.0, by + 3.0)]), Color(0, 0, 0, 0.34))
	draw_rect(Rect2(bx - 2.2, by - 5.0, 1.8, 5.0), body, true)
	draw_rect(Rect2(bx + 0.5, by - 5.0, 1.8, 5.2), body, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(bx - 3.3, by - 13.0), Vector2(bx + 3.0, by - 13.0),
		Vector2(bx + 4.4, by - 4.0), Vector2(bx - 4.6, by - 4.0)]), body)
	draw_circle(Vector2(bx, by - 15.0), 2.8, body)
	# 手里的行囊（垂在身侧，像终于可以放下）
	draw_circle(Vector2(bx - 5.2, by - 5.5), 2.4, Color("#191621"))
	draw_line(Vector2(bx - 5.0, by - 7.4), Vector2(bx - 3.4, by - 9.2), body, 1.0)
	# 旭日给右侧轮廓镀的一层金边
	draw_line(Vector2(bx + 3.0, by - 12.8), Vector2(bx + 4.4, by - 4.4), rim, 1.0)
	draw_arc(Vector2(bx, by - 15.0), 2.7, -1.4, 0.5, 6, rim, 1.0)

func _draw_motes() -> void:
	for m in _motes:
		var d: Dictionary = m
		var ph := fmod(float(d["ph"]) + _t * float(d["sp"]), 1.0)
		var p: Vector2 = d["p"]
		var y := p.y - ph * 30.0
		var x := p.x + sin(ph * TAU * 1.3 + p.y) * float(d["sw"]) * 0.4
		var a := sin(ph * PI) * 0.42
		draw_rect(Rect2(x, y, 1.0, 1.0), Color(1.0, 0.82, 0.55, a), true)

func _draw_scrim() -> void:
	# 上/下渐变压暗，让文字清晰；中间留给朝阳与家
	for i in 46:
		var t := float(i) / 46.0
		draw_rect(Rect2(0.0, H - 46.0 + t * 46.0, W, 1.0), Color(0.01, 0.012, 0.02, 0.62 * t * t), true)
	for i in 46:
		var t := float(i) / 46.0
		draw_rect(Rect2(0.0, t * 40.0, W, 1.0), Color(0.01, 0.012, 0.02, 0.42 * (1.0 - t)), true)
	_soft_glow(Vector2(0, 0), 130.0, Color(0, 0, 0, 0.42))
	_soft_glow(Vector2(W, 0), 130.0, Color(0, 0, 0, 0.42))

func _soft_glow(center: Vector2, diameter: float, col: Color) -> void:
	if _soft_tex == null:
		_soft_tex = _get_soft_tex()
	if _soft_tex != null:
		draw_texture_rect(_soft_tex, Rect2(center - Vector2(diameter, diameter) * 0.5, Vector2(diameter, diameter)), false, col)

func _get_soft_tex() -> ImageTexture:
	const S := 64
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var c := Vector2(S * 0.5, S * 0.5)
	for y in S:
		for x in S:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c) / (S * 0.5)
			img.set_pixel(x, y, Color(1, 1, 1, pow(1.0 - clampf(d, 0.0, 1.0), 2.2)))
	return ImageTexture.create_from_image(img)
