## 标题画面背景（2026-12-16）：夜色远山 + 通往家的路 + 孤身旅人剪影
## 纯程序化绘制（320×180 逻辑分辨率），无外部素材；与营地 camp_scene.gd 同一套夜空色系。
## 构图：上 2/3 是渐变夜空 / 星 / 月晕 / 层叠山脊，地平线中央有一线将熄未熄的暖光（家的方向）；
##       下 1/3 是暗土路，从地平线收束点向画面下方展开；路脊上站着一个背剑的旅人剪影。
## 标题文字由 title.gd 的 UI 层绘制，本节点只负责画景。
extends Node2D

const W := 320.0
const H := 180.0
const HORIZON := 116.0
const ROAD_VP := Vector2(160.0, HORIZON)

const C_SKY_TOP := Color("#04060e")
const C_SKY_MID := Color("#0a1222")
const C_SKY_LOW := Color("#1a2338")
const C_HILL_FAR := Color("#131c30")
const C_HILL_NEAR := Color("#0b1220")
const C_HILL_RIM := Color("#27344e")
const C_GROUND_TOP := Color("#0c0e15")
const C_GROUND_BOT := Color("#07080d")
const C_ROAD_FAR := Color("#2a2018")
const C_ROAD_NEAR := Color("#3a2a1d")
const C_ROAD_EDGE := Color("#4a3422")
const C_PINE := Color("#050a12")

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
	for i in 130:
		_stars.append({
			"p": Vector2(rng.randf_range(0.0, W), rng.randf_range(0.0, 100.0)),
			"sz": 1.0 if rng.randf() < 0.84 else 2.0,
			"a": rng.randf_range(0.2, 0.85),
			"ph": rng.randf_range(0.0, TAU),
			"sp": rng.randf_range(0.4, 1.8),
			"warm": rng.randf() < 0.2,
		})
	# 远山两层：用几组不同频率的正弦叠出起伏（确定性）
	_ridge_far = _make_ridge(92.0, 14.0, 0.021, 0.6, 33)
	_ridge_near = _make_ridge(104.0, 9.5, 0.034, 2.1, 29)
	# 地平线两侧的松树剪影（左右框构图，中间留给路）
	_pines.clear()
	for i in 11:
		var left := i < 6
		var x := rng.randf_range(2.0, 92.0) if left else rng.randf_range(228.0, 318.0)
		# 越靠外越高大，中间低矮，形成朝向远方的引导
		var edge := absf(x - 160.0) / 160.0
		var h := rng.randf_range(20.0, 38.0) * (0.55 + 0.6 * edge)
		_pines.append({"x": x, "h": h, "skew": rng.randf_range(-0.18, 0.18), "base": HORIZON + rng.randf_range(1.0, 7.0)})
	# 飘浮的余烬/萤火（很稀疏，慢慢上浮）
	_motes.clear()
	for i in 12:
		_motes.append({
			"p": Vector2(rng.randf_range(40.0, 280.0), rng.randf_range(100.0, 168.0)),
			"sp": rng.randf_range(0.05, 0.13),
			"ph": rng.randf_range(0.0, 1.0),
			"sw": rng.randf_range(4.0, 14.0),
		})

func _make_ridge(base_y: float, amp: float, freq: float, phase: float, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps + 1):
		var x := W * float(i) / float(steps)
		# 中间压低（让地平线中央的暖光露出来），两侧抬高
		var edge_lift := pow(absf(x - 160.0) / 160.0, 1.5) * (amp * 1.2)
		var y := base_y - edge_lift + sin(x * freq + phase) * amp + sin(x * freq * 2.3 + phase * 1.7) * amp * 0.4
		pts.append(Vector2(x, y))
	return pts

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	_draw_sky()
	_draw_stars()
	_draw_moon()
	_draw_horizon_glow()
	_draw_ridges()
	_draw_ground()
	_draw_pines()
	_draw_traveler()
	_draw_motes()
	_draw_scrim()

func _draw_sky() -> void:
	for y in int(HORIZON + 6.0):
		var t := float(y) / HORIZON
		var col := C_SKY_TOP.lerp(C_SKY_MID, clampf(t / 0.6, 0.0, 1.0))
		if t > 0.6:
			col = col.lerp(C_SKY_LOW, clampf((t - 0.6) / 0.4, 0.0, 1.0))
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
		if sz > 1.5:
			draw_rect(Rect2(p.x - 1.0, p.y + 0.5, 1.0, 1.0), Color(col.r, col.g, col.b, a * 0.5), true)
			draw_rect(Rect2(p.x + sz, p.y + 0.5, 1.0, 1.0), Color(col.r, col.g, col.b, a * 0.5), true)

func _draw_moon() -> void:
	var mp := Vector2(262.0, 34.0)
	_soft_glow(mp, 64.0, Color(0.50, 0.62, 0.92, 0.14))
	_soft_glow(mp, 30.0, Color(0.80, 0.84, 0.95, 0.2))
	draw_circle(mp, 10.0, Color("#d9d4bd"))
	draw_circle(mp - Vector2(1.0, 1.0), 8.8, Color("#e8e2cb"))
	draw_circle(mp + Vector2(-2.6, 2.2), 2.0, Color("#c9c3aa"))
	draw_circle(mp + Vector2(3.0, -1.6), 1.5, Color("#cdc7ae"))
	draw_circle(mp + Vector2(2.4, 3.6), 1.2, Color("#c4bea6"))
	draw_circle(mp + Vector2(-4.0, -3.0), 1.0, Color("#cfc9b0"))
	# 月亮前方的薄云：缓慢横移
	var shift := fmod(_t * 0.5, 60.0) - 30.0
	_cloud(Vector2(mp.x - 44.0 + shift, mp.y + 4.0), 40.0, 3.0, Color(0.09, 0.13, 0.20, 0.7))
	_cloud(Vector2(mp.x - 12.0 - shift * 0.6, mp.y - 6.0), 28.0, 2.0, Color(0.08, 0.12, 0.19, 0.55))

func _cloud(at: Vector2, width: float, thick: float, col: Color) -> void:
	draw_rect(Rect2(at.x, at.y, width, thick), col, true)
	draw_rect(Rect2(at.x + width * 0.15, at.y - 1.0, width * 0.55, 1.0), col, true)
	draw_rect(Rect2(at.x + width * 0.72, at.y + thick, width * 0.2, 1.0), col, true)

## 地平线中央：路的尽头一线暖光，像远处还没熄的灯火
func _draw_horizon_glow() -> void:
	var c := ROAD_VP + Vector2(0.0, 2.0)
	_soft_glow(c, 120.0, Color(0.95, 0.55, 0.28, 0.16 + 0.02 * sin(_t * 1.3)))
	_soft_glow(c, 48.0, Color(1.0, 0.72, 0.4, 0.2))
	draw_rect(Rect2(ROAD_VP.x - 7.0, HORIZON - 0.5, 14.0, 1.0), Color(1.0, 0.86, 0.62, 0.55), true)

func _draw_ridges() -> void:
	_fill_ridge(_ridge_far, C_HILL_FAR, 0.0)
	_fill_ridge(_ridge_near, C_HILL_NEAR, 0.0)
	# 近层山脊的受光边（月光从右上方来）
	if _ridge_near.size() >= 2:
		draw_polyline(_ridge_near, Color(C_HILL_RIM.r, C_HILL_RIM.g, C_HILL_RIM.b, 0.35), 1.0, true)

func _fill_ridge(pts: PackedVector2Array, col: Color, _unused: float) -> void:
	var poly := PackedVector2Array()
	for p in pts:
		poly.append(p)
	poly.append(Vector2(W, HORIZON + 8.0))
	poly.append(Vector2(0.0, HORIZON + 8.0))
	draw_colored_polygon(poly, col)

func _draw_ground() -> void:
	# 远地平线到画面底部的暗土
	for y in range(int(HORIZON), int(H)):
		var t := float(y - int(HORIZON)) / maxf(1.0, H - HORIZON)
		draw_rect(Rect2(0.0, float(y), W, 1.0), C_GROUND_TOP.lerp(C_GROUND_BOT, t), true)
	# 路：从收束点向下的梯形（略带土色，越近越宽越亮）
	var steps := 42
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var y0 := HORIZON + (H - HORIZON) * t0
		var y1 := HORIZON + (H - HORIZON) * t1
		# 透视：宽度随距离线性放大，再加一点缓入
		var w0 := 2.0 + 118.0 * pow(t0, 1.25)
		var w1 := 2.0 + 118.0 * pow(t1, 1.25)
		var col := C_ROAD_FAR.lerp(C_ROAD_NEAR, pow(t0, 0.8))
		draw_colored_polygon(PackedVector2Array([
			Vector2(ROAD_VP.x - w0 * 0.5, y0), Vector2(ROAD_VP.x + w0 * 0.5, y0),
			Vector2(ROAD_VP.x + w1 * 0.5, y1), Vector2(ROAD_VP.x - w1 * 0.5, y1)]), col)
	# 路沿：两条略微不规则的亮边
	for i in 28:
		var t0 := float(i) / 28.0
		var t1 := float(i + 1.0) / 28.0
		var y0 := HORIZON + (H - HORIZON) * t0
		var y1 := HORIZON + (H - HORIZON) * t1
		var w0 := 1.2 + 59.0 * pow(t0, 1.25)
		var w1 := 1.2 + 59.0 * pow(t1, 1.25)
		var a := (0.14 + 0.3 * t0) * (0.8 + 0.2 * sin(float(i) * 1.9))
		var ec := Color(C_ROAD_EDGE.r, C_ROAD_EDGE.g, C_ROAD_EDGE.b, a)
		draw_line(Vector2(ROAD_VP.x - w0, y0), Vector2(ROAD_VP.x - w1, y1), ec, 1.0)
		draw_line(Vector2(ROAD_VP.x + w0, y0), Vector2(ROAD_VP.x + w1, y1), ec, 1.0)

func _draw_pines() -> void:
	for p in _pines:
		_pine(float(p["x"]), float(p["base"]), float(p["h"]), float(p["skew"]), C_PINE)

func _pine(x: float, base_y: float, h: float, skew: float, col: Color) -> void:
	# 三角形叠层松树剪影，带一点倾斜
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

## 孤身旅人剪影：站在路的远端，背对着画面朝家的方向走
func _draw_traveler() -> void:
	var bx := 153.0
	var by := HORIZON + 15.0
	var bob := sin(_t * 1.6) * 0.5
	by += bob
	var body := Color("#0a0f1a")
	var rim := Color(0.62, 0.70, 0.86, 0.55)   # 月光从右上打来的轮廓光
	# 影子（落在地上，朝画面左下略拉长）
	draw_colored_polygon(PackedVector2Array([
		Vector2(bx - 4.0, by + 0.5), Vector2(bx + 5.0, by + 0.5),
		Vector2(bx + 8.0, by + 3.0), Vector2(bx - 7.0, by + 3.0)]), Color(0, 0, 0, 0.35))
	# 双腿（一前一后迈步）
	draw_rect(Rect2(bx - 2.0, by - 5.0, 1.8, 5.0), body, true)
	draw_rect(Rect2(bx + 0.6, by - 5.0, 1.8, 5.4), body, true)
	# 披风身体（上窄下宽）
	draw_colored_polygon(PackedVector2Array([
		Vector2(bx - 3.4, by - 13.0), Vector2(bx + 3.4, by - 13.0),
		Vector2(bx + 4.8, by - 4.0), Vector2(bx - 4.6, by - 4.0)]), body)
	# 兜帽/头
	draw_circle(Vector2(bx, by - 15.0), 2.8, body)
	# 背后的剑（斜背，剑柄露在右肩上方）
	draw_line(Vector2(bx + 3.2, by - 14.4), Vector2(bx - 2.0, by - 4.0), Color("#1c2638"), 1.4)
	draw_line(Vector2(bx + 3.6, by - 16.4), Vector2(bx + 2.8, by - 13.6), Color(0.55, 0.5, 0.4, 0.9), 1.2)
	draw_line(Vector2(bx + 2.2, by - 12.8), Vector2(bx + 4.0, by - 12.6), Color(0.5, 0.44, 0.34, 0.85), 1.2)
	# 轮廓光：右侧一条细亮边
	draw_line(Vector2(bx + 3.3, by - 12.6), Vector2(bx + 4.6, by - 4.4), rim, 1.0)
	draw_arc(Vector2(bx, by - 15.0), 2.7, -1.1, 0.6, 6, rim, 1.0)

func _draw_motes() -> void:
	for m in _motes:
		var d: Dictionary = m
		var ph := fmod(float(d["ph"]) + _t * float(d["sp"]), 1.0)
		var p: Vector2 = d["p"]
		var y := p.y - ph * 46.0
		var x := p.x + sin(ph * TAU * 1.3 + p.y) * float(d["sw"]) * 0.4
		var a := sin(ph * PI) * 0.5
		draw_rect(Rect2(x, y, 1.0, 1.0), Color(1.0, 0.72, 0.42, a), true)

## 底部压暗 + 四角压暗，给标题与菜单让出清晰度
func _draw_scrim() -> void:
	for i in 60:
		var t := float(i) / 60.0
		draw_rect(Rect2(0.0, 122.0 + t * 58.0, W, 1.0), Color(0.01, 0.012, 0.02, 0.55 * t * t), true)
	# 上半部轻微压暗让标题更清楚
	for i in 60:
		var t := float(i) / 60.0
		draw_rect(Rect2(0.0, t * 64.0, W, 1.0), Color(0.01, 0.012, 0.02, 0.32 * (1.0 - t)), true)
	_soft_glow(Vector2(0, 0), 150.0, Color(0, 0, 0, 0.42))
	_soft_glow(Vector2(W, 0), 150.0, Color(0, 0, 0, 0.42))
	_soft_glow(Vector2(0, H), 130.0, Color(0, 0, 0, 0.4))
	_soft_glow(Vector2(W, H), 130.0, Color(0, 0, 0, 0.4))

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
