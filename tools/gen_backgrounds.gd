## 生成 6 地点 × 3 层的背景图（320×180 原生）
## 用法：Godot --headless --path D:\works\games --script res://tools/gen_backgrounds.gd
##
## 为什么重做：美术交付的版本亮度只有 5-31（0-255），中景层只剩 4 种颜色，
## 在游戏里等于纯黑一片，看不出地点特征。
##
## 设计原则：
##   far  —— 天空/远景，最暗，低对比，冷色
##   mid  —— 地点剪影，中景，形状要能一眼认出地点
##   near —— 地面，最亮，低对比纹理，不能抢主体
## 三个层叠在一起才是完整背景（backdrop.gd 按 z_index -100/-90/-80 叠放）

extends SceneTree

const W := 960
const H := 360
const OUT := "res://assets/backgrounds/%s_%s.png"

## 6 个地点色板（与 scripts/area_theme.gd 保持一致）
const THEMES := {
	"suburb":   {"base": Color("#8a7350"), "accent": Color("#6b7c4a")},
	"oldtown":  {"base": Color("#7a4a3a"), "accent": Color("#5a5550")},
	"ferry":    {"base": Color("#3a5f6b"), "accent": Color("#6b5440")},
	"farside":  {"base": Color("#4a4055"), "accent": Color("#3a4a3a")},
	"mountain": {"base": Color("#555550"), "accent": Color("#3a4a5a")},
	"home":     {"base": Color("#8a6030"), "accent": Color("#a08040")},
}

## 画布从一屏 320x180 放大到战场 960x360，所有写死的像素尺寸要跟着 ×3。
const S := 1.0   # 画布变大但元素保持原像素尺寸，否则在视口里会显得巨大

## 亮度的"提亮"补偿。
## 背景是三层叠加（far -100 / mid -90 / near -80），越叠越亮；
## 但单层必须足够亮，否则在游戏里等于黑屏。
## 实测：地面模型亮度约 52/255，所以 far 提到 45、mid 提到 60、near 提到 70。
const LIFT_FAR := 1.55
const LIFT_MID := 1.85
const LIFT_NEAR := 1.75


## 提亮一个颜色（保持色相，只抬亮度）
func _lift(c: Color, f: float) -> Color:
	return Color(
		clampf(c.r * f, 0.0, 1.0),
		clampf(c.g * f, 0.0, 1.0),
		clampf(c.b * f, 0.0, 1.0),
		c.a)


func _initialize() -> void:
	for id in THEMES.keys():
		var t: Dictionary = THEMES[id]
		var base: Color = t["base"]
		var accent: Color = t["accent"]

		_save(_lift_img(_make_far(base, accent), LIFT_FAR), id, "far")
		_save(_lift_img(_make_mid(id, base, accent), LIFT_MID), id, "mid")
		_save(_lift_img(_make_near(base, accent), LIFT_NEAR), id, "near")
		print("done ", id)

	print("\n完成。接下来必须跑 --import 刷新导入缓存。")
	quit()


## 整图提亮（保留 alpha）
func _lift_img(img: Image, f: float) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 0.0:
				out.set_pixel(x, y, c)
			else:
				out.set_pixel(x, y, _lift(c, f))
	return out


func _save(img: Image, area: String, layer: String) -> void:
	var path := OUT % [area, layer]
	img.save_png(path)


# ------------------------------------------------------------------
# 远景：天空渐变 + 地平线。最暗，低对比，只给色调
# ------------------------------------------------------------------
func _make_far(base: Color, accent: Color) -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var top := base.darkened(0.72)
	var bottom := base.darkened(0.45)
	var horizon := int(H * 0.52)

	for y in H:
		var t := clampf(float(y) / float(horizon), 0.0, 1.0)
		var c := top.lerp(bottom, t)
		for x in W:
			img.set_pixel(x, y, c)

	# 地平线亮线：给远处一点层次
	for x in W:
		img.set_pixel(x, horizon, base.darkened(0.28))
		if horizon + 1 < H:
			img.set_pixel(x, horizon + 1, base.darkened(0.36))

	# 远山/远建筑剪影：只有最上面 3-4 行的起伏，保持"很远"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(base.to_html())
	for x in W:
		var h := 6 + int(absf(sin(float(x) * 0.03)) * 10.0) + rng.randi_range(0, 2)
		for y in range(maxi(0, horizon - h), horizon):
			img.set_pixel(x, y, base.darkened(0.62))

	return img


# ------------------------------------------------------------------
# 中景：地点专属剪影。这是"不看名字也能认出地点"的关键层
# ------------------------------------------------------------------
func _make_mid(area: String, base: Color, accent: Color) -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var horizon := int(H * 0.52)

	match area:
		"suburb":
			_draw_suburb(img, base, accent, horizon)
		"oldtown":
			_draw_oldtown(img, base, accent, horizon)
		"ferry":
			_draw_ferry(img, base, accent, horizon)
		"farside":
			_draw_farside(img, base, accent, horizon)
		"mountain":
			_draw_mountain(img, base, accent, horizon)
		"home":
			_draw_home(img, base, accent, horizon)
		_:
			_draw_suburb(img, base, accent, horizon)

	return img


## 城郊：低矮破屋，屋顶塌了一边，间距大
func _draw_suburb(img: Image, base: Color, accent: Color, horizon: int) -> void:
	var body := base.darkened(0.30)
	var roof := base.darkened(0.48)
	var wall := accent.darkened(0.35)

	for i in 12:
		var x := int((26 + i * 74) * S)
		var w := int(34 * S)
		var h := int((18 + (i % 2) * 5) * S)
		var y := horizon - h
		_fill(img, x, y, w, h, body)
		# 三角屋顶：底边贴墙顶，往上收窄（dy 越大越窄 = 尖朝上）
		var roof_h := int(9 * S)
		for dy in roof_h:
			var frac := 1.0 - float(dy) / float(roof_h)   # 1.0(底) → 0.0(尖)
			var half := int(frac * float(w) * 0.52)
			_fill(img, x + w / 2 - half, y - dy - 1, half * 2 + 1, 1, roof)
		# 门窗：深色小方块
		_fill(img, x + int(6*S), y + h - int(9*S), int(5*S), int(9*S), wall)
		_fill(img, x + w - int(12*S), y + h - int(9*S), int(5*S), int(9*S), wall)


## 旧城：密集高砖房，高低错落，有烟囱
func _draw_oldtown(img: Image, base: Color, accent: Color, horizon: int) -> void:
	var body := base.darkened(0.38)
	var dark := base.darkened(0.55)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242

	var x := 0
	while x < W:
		var w := rng.randi_range(int(20*S), int(34*S))
		var h := rng.randi_range(int(24*S), int(44*S))
		var y := horizon - h
		_fill(img, x, y, w, h, body)
		# 窗：两列
		for wy in range(1, 4):
			for wx in range(1, 3):
				var px := x + wx * (w / 3) - int(1*S)
				var py := y + wy * int(8*S)
				if px + 3 < x + w and py + 4 < horizon:
					_fill(img, px, py, int(3*S), int(4*S), dark)
		# 烟囱
		if rng.randf() > 0.5:
			_fill(img, x + w - int(7*S), y - int(7*S), int(4*S), int(8*S), dark)
		x += w + rng.randi_range(1, 3)


## 渡口：水面 + 木桩 + 栈桥 + 船影
func _draw_ferry(img: Image, base: Color, accent: Color, horizon: int) -> void:
	var water := base.darkened(0.42)
	var wood := accent.darkened(0.30)

	# 水面：地平线以下是水
	_fill(img, 0, horizon, W, H - horizon, water)
	# 水波纹：几条水平亮线
	for i in 6:
		var y := horizon + int((6 + i * 9) * S)
		if y < H:
			for x in range(0, W, 2):
				img.set_pixel(x, y, water.lightened(0.10))
	# 木桩：高低不一
	for i in 10:
		var px := int((14 + i * 30) * S)
		var ph := int((16 + (i % 3) * 10) * S)
		_fill(img, px, horizon - ph, int(5*S), ph + int(10*S), wood)
	# 栈桥：一条横贯木板带
	_fill(img, 0, horizon - int(8*S), W, int(5*S), wood.darkened(0.12))
	# 船影：两条
	for i in 2:
		var bx := int((70 + i * 130) * S)
		for dy in int(6*S):
			var half := int((22 - dy * 3) * S)
			_fill(img, bx - half, horizon + int(4*S) + dy * int(S), half * 2, int(1*S), wood.darkened(0.35))


## 对岸：冷紫废墟，墙体有缺口，铁刺
func _draw_farside(img: Image, base: Color, accent: Color, horizon: int) -> void:
	var body := base.darkened(0.36)
	var dark := base.darkened(0.58)
	var spike := accent.darkened(0.20)

	for i in 12:
		var x := int((16 + i * 62) * S)
		var w := int((32 + (i % 2) * 9) * S)
		var h := int((22 + (i % 3) * 10) * S)
		var y := horizon - h
		_fill(img, x, y, w, h, body)
		# 顶部缺口：用"天空色"盖上（不能用透明挖空，否则整层几乎全空）
		var notch := int((8 + (i % 3) * 5) * S)
		_fill(img, x + w / 2 - notch / 2, y, notch, int(6*S), base.darkened(0.66))
		if i % 2 == 0:
			_fill(img, x + int(4*S), y + int(10*S), int(4*S), int(4*S), dark)

	# 铁刺：一排尖三角
	for i in 16:
		var sx := int((6 + i * 20) * S)
		var sh := int((8 + (i % 3) * 4) * S)
		for dy in sh:
			var half := int(float(sh - dy) / float(sh) * 3.0)
			_fill(img, sx - half, horizon - dy, half * 2 + 1, 1, spike)


## 山道：锯齿山峰，尖锐，高度差异大
func _draw_mountain(img: Image, base: Color, accent: Color, horizon: int) -> void:
	var peaks := []
	var rng_p := RandomNumberGenerator.new()
	rng_p.seed = 777
	for i in 11:
		peaks.append({
			"x": int(30 + i * 88 + rng_p.randi_range(-12, 12)),
			"w": int(52 + rng_p.randi_range(0, 24)),
			"h": int(44 + rng_p.randi_range(0, 26)),
		})
	for i in peaks.size():
		var p: Dictionary = peaks[i]
		var px := int(p["x"])
		var pw := int(p["w"])
		var ph := int(p["h"])
		var fill_c := base.darkened(0.40 + i * 0.03)
		# 三角山体
		for dy in ph:
			var frac := float(dy) / float(ph)
			var half := int(frac * float(pw) * 0.5)
			_fill(img, px - half, horizon - ph + dy, half * 2 + 1, 1, fill_c)
		# 雪线：山顶 1/4 用亮色
		for dy in int(ph * 0.25):
			var frac := float(dy) / float(ph)
			var half := int(frac * float(pw) * 0.5)
			_fill(img, px - half, horizon - ph + dy, half * 2 + 1, 1,
				base.lightened(0.14))


## 家：暖色小屋，屋顶完整，有窗灯
func _draw_home(img: Image, base: Color, accent: Color, horizon: int) -> void:
	var body := base.darkened(0.26)
	var roof := base.darkened(0.44)
	var lamp := accent.lightened(0.32)

	for i in 9:
		var x := int((52 + i * 78) * S)
		var w := int(40 * S)
		var h := int(22 * S)
		var y := horizon - h
		_fill(img, x, y, w, h, body)
		# 完整三角屋顶（底边贴墙顶，往上收窄 = 尖朝上）
		var roof_h := int(11 * S)
		for dy in roof_h:
			var frac := 1.0 - float(dy) / float(roof_h)
			var half := int(frac * float(w) * 0.60)
			_fill(img, x + w / 2 - half, y - dy - 1, half * 2 + 1, 1, roof)
		# 暖黄窗灯（这是"家"的标志）
		_fill(img, x + w / 2 - int(4*S), y + int(6*S), int(8*S), int(9*S), lamp)
		# 窗框
		_fill(img, x + w / 2 - int(4*S), y + int(10*S), int(8*S), int(1*S), body.darkened(0.4))


# ------------------------------------------------------------------
# 近景：地面。最亮但低对比，只给纹理不抢主体
# ------------------------------------------------------------------
func _make_near(base: Color, accent: Color) -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var top := int(H * 0.52)
	var c := base.darkened(0.16)

	# 地面纯色打底（地平线以下）
	for y in range(top, H):
		for x in W:
			img.set_pixel(x, y, c)

	# 稀疏碎石/质感：固定 seed，密度很低（不抢主体）
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(base.to_html()) + 7
	var speck := c.lightened(0.10)
	var dark := c.darkened(0.12)
	for i in 90:
		var x := rng.randi_range(0, W - 1)
		var y := rng.randi_range(top + 2, H - 1)
		img.set_pixel(x, y, speck if rng.randf() > 0.5 else dark)
		# 少量两像素石子
		if rng.randf() > 0.7 and x + 1 < W:
			img.set_pixel(x + 1, y, dark)

	# 地面纵深渐变：越靠近屏幕下方越暗，制造"往远处延伸"
	for y in range(top, H):
		var t := float(y - top) / float(maxi(1, H - top))
		var a := t * 0.20
		for x in W:
			var px := img.get_pixel(x, y)
			img.set_pixel(x, y, Color(
				px.r * (1.0 - a), px.g * (1.0 - a), px.b * (1.0 - a), 1.0))

	# 地平线过渡带：顶部 6 行从"天空色"渐隐到"地面色"。
	# 不加的话，地形铺砖的下边缘和背景地面之间会出现一条硬缝。
	var sky := base.darkened(0.52)
	for dy in int(6*S):
		var tt := float(dy) / 6.0
		for x in W:
			var mixed := sky.lerp(c, tt)
			img.set_pixel(x, top + dy, mixed)

	return img


# ------------------------------------------------------------------
# 工具
# ------------------------------------------------------------------
func _fill(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		if yy < 0 or yy >= H:
			continue
		for xx in range(x, x + w):
			if xx < 0 or xx >= W:
				continue
			img.set_pixel(xx, yy, c)
