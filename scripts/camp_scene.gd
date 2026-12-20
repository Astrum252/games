## 营地场景（2026-12-15 重做）：夜色里的林间空地，一堆火，一个人。
## 纯程序化像素绘制（320×180 逻辑分辨率，无外部贴图依赖）：
##   夜空渐变 / 月亮与薄云 / 远近两层山脊 / 松林剪影 / 被火光照亮的空地 /
##   帐篷 / 背包与插在地上的剑 / 石圈营火 / 飘起的烟与火星 / 萤火 / 暗角与底部压暗。
## 只负责"画"：不处理输入、不改 GameState / 出发流程（那些在 camp.gd）。
extends Node2D

const W := 320.0
const H := 180.0
const HORIZON := 118.0
## 火堆位置（脚下柴堆中心；火焰从 FIRE_POS 往上长）
const FIRE_POS := Vector2(158.0, 141.0)
## 营地主角（角色精灵）站的位置，给光晕与影子留口子
const CHAR_POS := Vector2(122.0, 134.0)

# ---- 天空/远景色板（冷） ----
const C_SKY_TOP := Color("#060a13")
const C_SKY_MID := Color("#0d1524")
const C_SKY_LOW := Color("#1a2438")
const C_HILL_FAR := Color("#141d2e")
const C_HILL_NEAR := Color("#0e1521")
const C_HILL_RIM := Color("#25334c")

# ---- 地面/近景色板（冷处 + 火的暖） ----
const C_GROUND_FAR := Color("#0f1117")
const C_GROUND_LIT := Color("#6b4527")
const C_GROUND_MID := Color("#2c1f18")
const C_PINE_FAR := Color("#0c1420")
const C_PINE_MID := Color("#070d15")
const C_PINE_NEAR := Color("#04080e")

# ---- 帐篷/道具 ----
const C_CANVAS_LIT := Color("#6d5236")
const C_CANVAS_MID := Color("#3b342a")
const C_CANVAS_DARK := Color("#1d2130")

# ---- 火 ----
const C_FIRE_OUT := Color("#ff5a1a")
const C_FIRE_MID := Color("#ff9a2c")
const C_FIRE_IN := Color("#ffd35a")
const C_FIRE_CORE := Color("#fff6c8")

var _t := 0.0
var _soft_tex: ImageTexture = null
var _stars: Array = []
var _pebbles: Array = []
var _tufts: Array = []
var _flies: Array = []
var _smoke: Array = []


func _ready() -> void:
	z_index = -5
	_build_lists()
	set_process(true)


func _build_lists() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261215
	# 星星：固定种子，随机亮度与闪烁相位
	_stars.clear()
	for i in 90:
		_stars.append({
			"p": Vector2(rng.randf_range(0.0, W), rng.randf_range(0.0, 104.0)),
			"sz": 1.0 if rng.randf() < 0.82 else 2.0,
			"a": rng.randf_range(0.25, 0.85),
			"ph": rng.randf_range(0.0, TAU),
			"sp": rng.randf_range(0.5, 2.0),
			"warm": rng.randf() < 0.18,
		})
	# 地面碎石/亮点（受火光影响，近亮远暗；位置固定）
	_pebbles.clear()
	for i in 170:
		var x := rng.randf_range(4.0, W - 4.0)
		var y := rng.randf_range(HORIZON + 2.0, H - 6.0)
		if absf(x - FIRE_POS.x) < 10.0 and absf(y - FIRE_POS.y) < 5.0:
			continue
		_pebbles.append({
			"p": Vector2(x, y),
			"w": rng.randf_range(1.0, 2.2),
			"h": 1.0 if rng.randf() < 0.75 else 1.5,
			"a": rng.randf_range(0.25, 0.8),
		})
	# 草丛：主要分布在空地边缘与左右下角
	_tufts.clear()
	for i in 42:
		var x2 := rng.randf_range(8.0, W - 8.0)
		var y2 := rng.randf_range(HORIZON + 18.0, H - 6.0)
		if absf(x2 - FIRE_POS.x) < 26.0 and absf(y2 - FIRE_POS.y) < 12.0:
			continue
		_tufts.append({"p": Vector2(x2, y2), "h": rng.randf_range(2.4, 4.6), "s": rng.randf_range(0.7, 1.2)})
	# 萤火虫
	_flies.clear()
	for i in 8:
		_flies.append({
			"c": Vector2(rng.randf_range(30.0, 290.0), rng.randf_range(92.0, 152.0)),
			"r": Vector2(rng.randf_range(6.0, 16.0), rng.randf_range(3.0, 8.0)),
			"sp": rng.randf_range(0.25, 0.7),
			"ph": rng.randf_range(0.0, TAU),
			"blink": rng.randf_range(0.8, 2.2),
		})
	# 烟雾：每缕烟的相位/速度/漂移
	_smoke.clear()
	for i in 10:
		_smoke.append({"ph": float(i) / 10.0, "sp": rng.randf_range(0.16, 0.24), "drift": rng.randf_range(-16.0, -6.0)})


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


# ==================================================================
# 主绘制
# ==================================================================
func _draw() -> void:
	_draw_sky()
	_draw_moon()
	_draw_hills()
	_draw_pines_far()
	_draw_ground()
	_draw_pines_mid()
	_draw_tent()
	_draw_props()
	_draw_fire_glow()
	_draw_character_shadow()
	_draw_campfire()
	_draw_smoke()
	_draw_fireflies()
	_draw_bottom_scrim()
	_draw_vignette()


func _draw_sky() -> void:
	# 逐行垂直渐变（1px 一行，避免大色带）
	for y in int(HORIZON + 10.0):
		var t := float(y) / HORIZON
		var col := C_SKY_TOP.lerp(C_SKY_MID, clampf(t / 0.55, 0.0, 1.0))
		if t > 0.55:
			col = col.lerp(C_SKY_LOW, clampf((t - 0.55) / 0.45, 0.0, 1.0))
		draw_rect(Rect2(0.0, float(y), W, 1.0), col, true)
	# 星星（闪烁）
	for s in _stars:
		var d: Dictionary = s
		var tw := 0.72 + 0.28 * sin(_t * float(d["sp"]) + float(d["ph"]))
		var a := float(d["a"]) * tw
		var col2 := Color(1.0, 0.92, 0.78, a) if bool(d["warm"]) else Color(0.82, 0.88, 1.0, a)
		var p: Vector2 = d["p"]
		var sz: float = d["sz"]
		draw_rect(Rect2(p, Vector2(sz, sz)), col2, true)
		if sz > 1.5:
			draw_rect(Rect2(p.x - 1.0, p.y + 0.5, 1.0, 1.0), Color(col2.r, col2.g, col2.b, a * 0.5), true)
			draw_rect(Rect2(p.x + sz, p.y + 0.5, 1.0, 1.0), Color(col2.r, col2.g, col2.b, a * 0.5), true)


func _draw_moon() -> void:
	var mp := Vector2(258.0, 34.0)
	# 月晕（两次叠加柔光）
	_soft_glow(mp, 58.0, Color(0.50, 0.62, 0.92, 0.16))
	_soft_glow(mp, 26.0, Color(0.80, 0.84, 0.95, 0.22))
	# 月面
	draw_circle(mp, 7.5, Color("#d9d4bd"))
	draw_circle(mp - Vector2(0.8, 0.8), 6.6, Color("#e8e2cb"))
	# 月海暗斑
	draw_circle(mp + Vector2(-2.0, 1.6), 1.6, Color("#c9c3aa"))
	draw_circle(mp + Vector2(2.2, -1.2), 1.2, Color("#cdc7ae"))
	draw_circle(mp + Vector2(1.8, 2.8), 1.0, Color("#c4bea6"))
	# 横向薄云（从月亮前面掠过，轻微漂移）
	var shift := fmod(_t * 0.6, 40.0) - 20.0
	_cloud_strip(Vector2(mp.x - 34.0 + shift, mp.y + 2.0), 34.0, 3.0, Color(0.09, 0.13, 0.20, 0.72))
	_cloud_strip(Vector2(mp.x - 10.0 - shift * 0.5, mp.y - 4.0), 24.0, 2.0, Color(0.08, 0.12, 0.19, 0.6))


func _cloud_strip(at: Vector2, width: float, thick: float, col: Color) -> void:
	draw_rect(Rect2(at.x, at.y, width, thick), col, true)
	draw_rect(Rect2(at.x + width * 0.15, at.y - 1.0, width * 0.55, 1.0), col, true)
	draw_rect(Rect2(at.x + width * 0.72, at.y + thick, width * 0.2, 1.0), col, true)


func _draw_hills() -> void:
	# 远山（带一点月光边）
	var far := PackedVector2Array([
		Vector2(0, 126), Vector2(16, 117), Vector2(34, 121), Vector2(52, 110),
		Vector2(70, 117), Vector2(86, 105), Vector2(104, 114), Vector2(122, 103),
		Vector2(140, 112), Vector2(162, 107), Vector2(182, 115), Vector2(200, 104),
		Vector2(220, 113), Vector2(240, 105), Vector2(258, 112), Vector2(276, 101),
		Vector2(294, 109), Vector2(310, 105), Vector2(320, 110), Vector2(320, 150), Vector2(0, 150)])
	draw_colored_polygon(far, C_HILL_FAR)
	var rim := PackedVector2Array([
		Vector2(0, 126), Vector2(16, 117), Vector2(34, 121), Vector2(52, 110),
		Vector2(70, 117), Vector2(86, 105), Vector2(104, 114), Vector2(122, 103),
		Vector2(140, 112), Vector2(162, 107), Vector2(182, 115), Vector2(200, 104),
		Vector2(220, 113), Vector2(240, 105), Vector2(258, 112), Vector2(276, 101),
		Vector2(294, 109), Vector2(310, 105), Vector2(320, 110)])
	draw_polyline(rim, Color(C_HILL_RIM.r, C_HILL_RIM.g, C_HILL_RIM.b, 0.4), 1.0, true)
	# 近山
	var near := PackedVector2Array([
		Vector2(0, 131), Vector2(26, 124), Vector2(58, 128), Vector2(92, 120),
		Vector2(126, 127), Vector2(160, 121), Vector2(196, 128), Vector2(232, 122),
		Vector2(266, 127), Vector2(300, 121), Vector2(320, 124),
		Vector2(320, 150), Vector2(0, 150)])
	draw_colored_polygon(near, C_HILL_NEAR)


func _draw_pines_far() -> void:
	# 远处的一整排小松树（在地平线上，剪影）
	var rng := RandomNumberGenerator.new()
	rng.seed = 771
	var x := -6.0
	while x < W + 8.0:
		var h := rng.randf_range(15.0, 26.0)
		_pine(x, HORIZON + 4.0, h, rng.randf_range(-1.0, 1.0), C_PINE_FAR)
		x += rng.randf_range(7.0, 13.0)


func _draw_pines_mid() -> void:
	# 中景松树：只长在左右两侧，把中间留给空地和火（构图框）
	var rng := RandomNumberGenerator.new()
	rng.seed = 88
	# 左侧：从边到 104
	var xs_l := [4.0, 26.0, 47.0, 70.0, 92.0]
	for i in xs_l.size():
		var h := 58.0 + float(i % 2) * 12.0 + rng.randf_range(-4.0, 4.0)
		if i == 4:
			h = 42.0
		_pine(float(xs_l[i]) + rng.randf_range(-2.0, 2.0), 133.0 + float(i % 2) * 4.0, h, rng.randf_range(-0.6, 0.6), C_PINE_MID if i < 3 else C_PINE_NEAR)
	# 右侧：从 214 到边
	var xs_r := [316.0, 294.0, 274.0, 252.0, 232.0]
	for j in xs_r.size():
		var h2 := 60.0 + float(j % 2) * 10.0 + rng.randf_range(-4.0, 4.0)
		if j == 4:
			h2 = 38.0
		_pine(float(xs_r[j]) + rng.randf_range(-2.0, 2.0), 133.0 + float(j % 2) * 4.0, h2, rng.randf_range(-0.6, 0.6), C_PINE_MID if j < 3 else C_PINE_NEAR)


## 一棵松树剪影：分层三角，略带歪斜
func _pine(x: float, base_y: float, h: float, skew: float, col: Color) -> void:
	# 树干
	draw_rect(Rect2(x - 1.0, base_y - h * 0.14, 2.0, h * 0.14), col.darkened(0.12), true)
	var tiers := 4
	for i in tiers:
		var k := float(i) / float(tiers - 1)
		var top_y := base_y - h + h * 0.10 + k * h * 0.52
		var bot_y := top_y + h * 0.34
		var half := h * (0.10 + 0.22 * k)
		var cx := x + skew * k * h * 0.06
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx, top_y), Vector2(cx - half, bot_y), Vector2(cx + half, bot_y)]), col)
		# 左侧少量受光边（面向火的一侧更亮一点）
		if absf(x - FIRE_POS.x) < 120.0:
			draw_line(Vector2(cx, top_y + 1.0), Vector2(cx - half + 2.0, bot_y - 1.0),
				Color(0.42, 0.30, 0.22, 0.18), 1.0)


func _draw_ground() -> void:
	# 地面基底
	draw_rect(Rect2(0.0, HORIZON, W, H - HORIZON), C_GROUND_FAR, true)
	# 火光染色的同心椭圆渐变（由外到内，不透明叠色，避免 alpha 台阶）
	var layers := 34
	for i in layers:
		var k := float(i) / float(layers - 1)          # 0 外 → 1 内
		var rx := lerpf(215.0, 14.0, k)
		var ry := lerpf(74.0, 8.0, k)
		var col := C_GROUND_FAR.lerp(C_GROUND_MID, clampf(k * 1.6, 0.0, 1.0))
		col = col.lerp(C_GROUND_LIT, pow(clampf((k - 0.35) / 0.65, 0.0, 1.0), 1.6))
		_fill_ellipse(FIRE_POS + Vector2(0.0, 1.0), rx, ry, col)
	# 受光地面上的碎石点
	for i in _pebbles.size():
		var d: Dictionary = _pebbles[i]
		var p: Vector2 = d["p"]
		var dist := p.distance_to(FIRE_POS)
		var lit := clampf(1.0 - dist / 130.0, 0.0, 1.0)
		var base := Color("#111318").lerp(Color("#9a6c40"), lit * 0.9)
		draw_rect(Rect2(p, Vector2(float(d["w"]), float(d["h"]))),
			Color(base.r, base.g, base.b, float(d["a"]) * (0.35 + 0.5 * lit)), true)
	# 草丛
	for j in _tufts.size():
		var tf: Dictionary = _tufts[j]
		var tp: Vector2 = tf["p"]
		var tdist := tp.distance_to(FIRE_POS)
		var tlit := clampf(1.0 - tdist / 120.0, 0.0, 1.0)
		var gcol := Color("#1a2118").lerp(Color("#6a5a2e"), tlit * 0.8)
		var gh: float = tf["h"]
		var gs: float = tf["s"]
		draw_line(tp, tp + Vector2(-1.4 * gs, -gh), gcol, 1.0)
		draw_line(tp, tp + Vector2(0.2 * gs, -gh * 1.15), gcol.lightened(0.1), 1.0)
		draw_line(tp, tp + Vector2(1.5 * gs, -gh * 0.85), gcol, 1.0)


func _draw_tent() -> void:
	# 简易三角帐篷：在火堆右后方，被火光照亮左坡
	var ridge := Vector2(268.0, 112.0)
	var left_base := Vector2(238.0, 148.0)
	var right_base := Vector2(300.0, 148.0)
	# 地面阴影
	_fill_ellipse(Vector2(270.0, 149.0), 42.0, 6.0, Color(0.02, 0.02, 0.035, 0.55))
	# 右坡（背光，冷暗）
	draw_colored_polygon(PackedVector2Array([ridge, right_base, Vector2(268.0, 148.0)]), C_CANVAS_DARK)
	# 左坡（受火光，暖）
	draw_colored_polygon(PackedVector2Array([ridge, Vector2(268.0, 148.0), left_base]), C_CANVAS_MID)
	draw_colored_polygon(PackedVector2Array([ridge, Vector2(272.0, 146.0), Vector2(254.0, 146.0)]), C_CANVAS_LIT)
	# 门帘：一个黑洞 + 卷起的帘布
	draw_colored_polygon(PackedVector2Array([
		ridge + Vector2(0.0, 5.0), Vector2(256.0, 148.0), Vector2(282.0, 148.0)]), Color("#080b12"))
	draw_colored_polygon(PackedVector2Array([
		ridge + Vector2(0.0, 5.0), Vector2(256.0, 148.0), Vector2(264.0, 148.0)]), Color(0.62, 0.46, 0.30, 0.75))
	# 帆布接缝与折痕
	draw_line(ridge + Vector2(0.0, 2.0), Vector2(268.0, 146.0), Color(0.08, 0.09, 0.12, 0.55), 1.0)
	draw_line(Vector2(253.0, 128.0), Vector2(245.0, 146.0), Color(0.10, 0.08, 0.06, 0.35), 1.0)
	draw_line(Vector2(284.0, 128.0), Vector2(293.0, 146.0), Color(0.04, 0.05, 0.08, 0.5), 1.0)
	# 脊杆与地钉
	draw_line(ridge, ridge + Vector2(0.0, -4.0), Color("#5b4226"), 1.5)
	draw_line(right_base, right_base + Vector2(5.0, 2.0), Color("#3c2c1a"), 1.5)
	draw_line(left_base, left_base + Vector2(-5.0, 2.0), Color("#8a6236"), 1.5)
	# 拉绳与地钉
	draw_line(ridge, Vector2(228.0, 150.0), Color(0.65, 0.56, 0.42, 0.45), 1.0)
	draw_rect(Rect2(226.0, 149.0, 2.0, 3.0), Color("#6e5636"), true)
	# 帆布下沿蕾丝状的短穗
	for i in 6:
		var sx := 242.0 + float(i) * 3.2
		draw_line(Vector2(sx, 147.0), Vector2(sx - 1.0, 149.5), Color("#4a3828"), 1.0)


func _draw_props() -> void:
	# ---- 背包（左侧） ----
	var bp := Vector2(66.0, 143.0)
	_fill_ellipse(bp + Vector2(6.0, 8.0), 12.0, 3.0, Color(0.02, 0.02, 0.03, 0.5))
	draw_rect(Rect2(bp.x, bp.y - 7.0, 14.0, 13.0), Color("#4c3a27"), true)
	draw_rect(Rect2(bp.x, bp.y - 7.0, 14.0, 6.0), Color("#63492f"), true)
	draw_rect(Rect2(bp.x + 1.0, bp.y - 8.0, 12.0, 3.0), Color("#7a5a37"), true)
	draw_rect(Rect2(bp.x + 5.0, bp.y - 3.0, 4.0, 4.0), Color("#c8a05a"), true)
	draw_rect(Rect2(bp.x + 6.0, bp.y - 2.0, 2.0, 2.0), Color("#3a2a18"), true)
	draw_rect(Rect2(bp.x, bp.y - 7.0, 14.0, 13.0), Color(0.08, 0.05, 0.03, 0.8), false, 1.0)
	# 背带
	draw_line(bp + Vector2(1.0, -7.0), bp + Vector2(4.0, -10.0), Color("#3a2a18"), 1.0)
	draw_line(bp + Vector2(11.0, -7.0), bp + Vector2(8.0, -10.0), Color("#3a2a18"), 1.0)
	draw_line(bp + Vector2(4.0, -10.0), bp + Vector2(8.0, -10.0), Color("#3a2a18"), 1.5)

	# ---- 插在土里的武器（背包与角色之间，受火光照射）----
	var sx := 92.0
	var top := Vector2(sx - 3.0, 116.0)
	var tip := Vector2(sx + 2.0, 147.0)
	# 入土处的阴影与小堆土
	_fill_ellipse(tip + Vector2(0.0, 1.0), 5.0, 1.6, Color(0.02, 0.02, 0.03, 0.6))
	draw_rect(Rect2(tip.x - 3.0, tip.y - 1.0, 8.0, 1.5), Color(0.42, 0.31, 0.2, 0.8), true)
	# 剑身（双色调：暗背 + 亮面）
	draw_line(top + Vector2(1.7, 0.0), tip, Color("#5a6777"), 2.0)
	draw_line(top + Vector2(0.6, 0.0), tip + Vector2(-1.2, -1.0), Color("#e2ecf7"), 1.0)
	draw_line(top + Vector2(0.6, 0.0), tip + Vector2(-1.2, -1.0), Color(1.0, 0.95, 0.85, 0.65), 1.0)
	# 护手（斜向）
	draw_line(top + Vector2(-7.0, 2.0), top + Vector2(7.0, -2.0), Color("#b08a4a"), 2.0)
	draw_line(top + Vector2(-6.0, 1.5), top + Vector2(6.0, -2.2), Color("#e0be7a"), 1.0)
	# 剑柄（深色皮革缠纹）+ 柄头
	var pommel := top + Vector2(-3.5, -10.0)
	draw_line(top + Vector2(0.0, -1.0), pommel, Color("#3d2c1a"), 2.2)
	for k in 3:
		var t0 := float(k) / 3.0 + 0.1
		var q := (top + Vector2(0.0, -1.0)).lerp(pommel, t0)
		draw_line(q + Vector2(-1.5, 0.0), q + Vector2(1.5, 0.4), Color("#6b5231"), 1.0)
	draw_circle(pommel, 2.0, Color("#c59b55"))
	draw_circle(pommel + Vector2(-0.6, -0.6), 1.0, Color("#f0d391"))
	# 火光在剑身上的高光点
	draw_rect(Rect2(tip.x - 0.8, tip.y - 6.0, 1.0, 1.0), Color(1.0, 0.9, 0.7, 0.8), true)

	# ---- 火堆旁的小锅（三脚架就算了，放一块石头上的搪瓷杯） ----
	var cup := FIRE_POS + Vector2(22.0, -4.0)
	draw_rect(Rect2(cup.x - 3.0, cup.y - 4.0, 6.0, 5.0), Color("#6e7680"), true)
	draw_rect(Rect2(cup.x - 3.0, cup.y - 4.0, 6.0, 1.0), Color("#b9c2cc"), true)
	draw_line(cup + Vector2(3.0, -3.0), cup + Vector2(6.0, -2.0), Color("#6e7680"), 1.0)
	draw_line(cup + Vector2(6.0, -2.0), cup + Vector2(3.0, 0.0), Color("#6e7680"), 1.0)


## 角色脚下的地面影子与一小圈暖光（让角色"站在地上"而不是浮着）
func _draw_character_shadow() -> void:
	_fill_ellipse(CHAR_POS + Vector2(0.0, 7.0), 9.0, 2.8, Color(0.02, 0.02, 0.03, 0.55))
	_soft_glow(CHAR_POS + Vector2(2.0, 2.0), 46.0, Color(1.0, 0.62, 0.3, 0.10))


func _draw_fire_glow() -> void:
	# 暖色大光晕（染亮帐篷、树、地面）
	for i in 2:
		var rad := 235.0 if i == 0 else 140.0
		var a := 0.16 if i == 0 else 0.2
		_soft_glow(FIRE_POS + Vector2(0.0, -10.0), rad, Color(1.0, 0.55, 0.2, a))
	# 脚下的亮池
	_soft_glow(FIRE_POS + Vector2(0.0, 0.0), 90.0, Color(1.0, 0.66, 0.3, 0.2))


func _draw_campfire() -> void:
	var c := FIRE_POS
	var flick := 1.0 + sin(_t * 4.6) * 0.06 + sin(_t * 9.3 + 1.2) * 0.04
	# ---- 石圈（俯视椭圆）----
	var stone_n := 11
	for i in stone_n:
		var a := TAU * float(i) / float(stone_n) + 0.18
		var p := c + Vector2(cos(a) * 15.0, sin(a) * 5.6 + 1.2)
		var lit := maxf(0.0, cos(a - PI)) * 0.5 + 0.5
		var stone := Color("#3a352f").lerp(Color("#8d7d69"), lit * 0.75)
		_fill_ellipse(p + Vector2(0.0, 1.6), 3.4, 2.0, Color(0.02, 0.02, 0.02, 0.6))
		_fill_ellipse(p, 3.1, 2.0, stone)
		draw_rect(Rect2(p.x - 1.8, p.y - 1.7, 3.0, 1.0), Color(1.0, 0.9, 0.75, 0.3 * lit), true)
	# ---- 柴堆 ----
	draw_line(c + Vector2(-11.0, 1.0), c + Vector2(9.0, 4.0), Color("#2a180d"), 3.0)
	draw_line(c + Vector2(-8.0, 4.0), c + Vector2(10.0, 0.0), Color("#3a2212"), 3.0)
	draw_line(c + Vector2(-9.0, 2.0), c + Vector2(7.0, 3.0), Color("#7a4a24"), 1.0)
	# 余烬亮缝
	draw_rect(Rect2(c.x - 6.0, c.y + 1.5, 8.0, 1.5), Color(1.0, 0.45, 0.12, 0.85), true)
	draw_rect(Rect2(c.x - 1.0, c.y + 2.0, 4.0, 1.0), Color(1.0, 0.82, 0.35, 0.95), true)

	# ---- 火焰（多层，随风轻微摇摆）----
	var sway := sin(_t * 3.4) * 1.6 + sin(_t * 7.7) * 0.7
	var h := 22.0 * flick
	# 外焰（红橙）
	var outer := PackedVector2Array([
		c + Vector2(-7.5, 1.0), c + Vector2(-8.5, -6.0), c + Vector2(-4.0, -11.0),
		c + Vector2(-2.0 + sway * 0.5, -h * 0.72), c + Vector2(0.0 + sway, -h),
		c + Vector2(2.5 + sway * 0.4, -h * 0.62), c + Vector2(5.5, -10.0),
		c + Vector2(8.0, -4.5), c + Vector2(7.0, 1.0)])
	draw_colored_polygon(outer, C_FIRE_OUT)
	# 左外侧小火舌（错开相位）
	var side := sin(_t * 5.1 + 0.8)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-11.0, 0.5), c + Vector2(-9.5 + side * 0.8, -h * 0.44),
		c + Vector2(-6.5, -h * 0.1), c + Vector2(-5.0, 1.0)]), Color(1.0, 0.42, 0.12, 0.92))
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(10.0, 0.0), c + Vector2(8.5 - side * 0.7, -h * 0.38),
		c + Vector2(5.5, -h * 0.06), c + Vector2(5.0, 1.0)]), Color(1.0, 0.42, 0.12, 0.92))
	# 中焰（金橙）
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-5.5, 1.0), c + Vector2(-5.0, -6.5), c + Vector2(-2.0, -h * 0.42),
		c + Vector2(0.0 + sway * 0.8, -h * 0.76), c + Vector2(2.4, -h * 0.44),
		c + Vector2(4.6, -6.0), c + Vector2(5.0, 1.0)]), C_FIRE_MID)
	# 内焰（亮黄）
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-3.2, 1.0), c + Vector2(-2.6, -4.2), c + Vector2(0.0 + sway * 0.5, -h * 0.5),
		c + Vector2(2.4, -3.8), c + Vector2(3.0, 1.0)]), C_FIRE_IN)
	# 焰心（近白）
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-1.8, 1.0), c + Vector2(0.0 + sway * 0.3, -h * 0.28), c + Vector2(1.8, 1.0)]), C_FIRE_CORE)

	# ---- 飘起的火星（从焰尖里随机窜出，沿曲折路径上升后熄灭）----
	for i in 12:
		var ph := fmod(_t * (0.32 + float(i % 4) * 0.07) + float(i) * 0.231, 1.0)
		var life := ph * ph
		var ex := c.x + sin(float(i) * 2.7 + ph * 7.0) * (2.0 + life * 12.0) + life * -14.0
		var ey := c.y - h * 0.55 - life * (30.0 + float(i % 3) * 8.0)
		var ea := (1.0 - ph) * (1.0 - ph) * 0.9
		if ea > 0.02:
			draw_rect(Rect2(ex, ey, 1.2, 1.2), Color(1.0, 0.86, 0.5, ea), true)

	# ---- 火星（持续上升的亮点）----
	for i in 16:
		var phase := fmod(_t * (0.5 + float(i % 4) * 0.11) + float(i) * 0.173, 1.0)
		var px := c.x + sin(float(i) * 1.9 + phase * 5.5) * (4.0 + float(i % 5) * 2.2) + phase * -8.0
		var py := c.y - 6.0 - phase * (44.0 + float(i % 3) * 10.0) * (0.85 + 0.15 * flick)
		var alpha := (1.0 - phase) * (1.0 - phase) * 0.95
		var col := Color(1.0, 0.78, 0.36, alpha) if phase < 0.6 else Color(1.0, 0.42, 0.16, alpha)
		var sz := 1.5 if phase < 0.7 else 1.0
		draw_rect(Rect2(px, py, sz, sz), col, true)


func _draw_smoke() -> void:
	# 一缕向左上方飘的薄烟（风从右往左吹）
	for i in _smoke.size():
		var d: Dictionary = _smoke[i]
		var phase := fmod(_t * float(d["sp"]) + float(d["ph"]), 1.0)
		var y := FIRE_POS.y - 20.0 - phase * 78.0
		var x := FIRE_POS.x - 2.0 + phase * float(d["drift"]) + sin(phase * 4.0 + float(d["ph"]) * 6.0) * 3.0
		var rad := 5.0 + phase * 14.0
		var alpha := (1.0 - phase) * 0.14 * minf(1.0, phase * 5.0)
		var col := Color(0.62, 0.64, 0.70, alpha)
		# 用径向柔光贴图（硬边椭圆会露出一个个圆盖）
		_soft_glow(Vector2(x, y), rad * 2.4, col)


func _draw_fireflies() -> void:
	for i in _flies.size():
		var f: Dictionary = _flies[i]
		var c: Vector2 = f["c"]
		var r: Vector2 = f["r"]
		var sp: float = f["sp"]
		var ph: float = f["ph"]
		var p := c + Vector2(sin(_t * sp + ph) * r.x, cos(_t * sp * 0.8 + ph * 1.3) * r.y)
		var blink := 0.35 + 0.65 * absf(sin(_t * float(f["blink"]) + ph))
		_soft_glow(p, 10.0, Color(0.85, 0.95, 0.45, 0.22 * blink))
		draw_rect(Rect2(p.x - 0.5, p.y - 0.5, 1.5, 1.5), Color(0.92, 1.0, 0.6, blink), true)


func _draw_bottom_scrim() -> void:
	# 底部压暗渐变，保证信息文字可读（逐行 1px）
	var top := 146.0
	for y in range(int(top), int(H)):
		var k := float(y - int(top)) / (H - top)
		draw_rect(Rect2(0.0, float(y), W, 1.0), Color(0.02, 0.025, 0.04, 0.80 * k), true)
	# 左上角标题区轻压暗
	for i in 22:
		var a := 0.30 * (1.0 - float(i) / 22.0)
		draw_rect(Rect2(0.0, float(i), W * 0.45, 1.0), Color(0.02, 0.02, 0.035, a), true)


func _draw_vignette() -> void:
	# 四角暗角（用柔光贴图反色叠边，避免大范围纯黑）
	var corners := [Vector2(0.0, 0.0), Vector2(W, 0.0), Vector2(0.0, H), Vector2(W, H)]
	for cn in corners:
		_soft_glow(cn, 150.0, Color(0.0, 0.0, 0.01, 0.5))


# ==================================================================
# 绘制辅助
# ==================================================================
func _fill_ellipse(center: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var segs := 26
	for i in segs:
		var a := TAU * float(i) / float(segs)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)


## 径向柔光（贴图只生成一次，之后用 modulate 染色）
func _soft_glow(center: Vector2, diameter: float, col: Color) -> void:
	var tex := _get_soft_tex()
	if tex == null:
		return
	draw_texture_rect(tex, Rect2(center - Vector2(diameter * 0.5, diameter * 0.5), Vector2(diameter, diameter)), false, col)


func _get_soft_tex() -> ImageTexture:
	if _soft_tex != null:
		return _soft_tex
	const SIZE := 64
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var c := Vector2(SIZE * 0.5, SIZE * 0.5)
	var maxd := SIZE * 0.5
	for y in SIZE:
		for x in SIZE:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c) / maxd
			if d >= 1.0:
				img.set_pixel(x, y, Color(1, 1, 1, 0))
			else:
				var fall := pow(1.0 - d, 2.0)
				img.set_pixel(x, y, Color(1, 1, 1, fall))
	_soft_tex = ImageTexture.create_from_image(img)
	return _soft_tex
