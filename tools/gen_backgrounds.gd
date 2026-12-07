## 生成 6 地点的俯视角背景（320×180 × 3×2 屏 = 960×360）
## 用法：Godot --headless --path D:\works\games --script res://tools/gen_backgrounds.gd
##
## 【为什么重做】原版是「2.5D 侧视」：有地平线、有天空、房子是正面可见的。
## 但玩法是俯视角（玩家/敌人/地刺/掩体全是从上往下看），
## 两种视角混在一起怎么调都违和。
##
## 【现在的做法】纯俯视：
##   - 没有地平线、没有天空，整个画面都是地面
##   - 建筑画成「屋顶」（从上往下看到的屋顶形状），不是正面墙
##   - 用散布的物件（石头/草丛/木桩/水洼）表达地点特征
##
## 三层含义随之改变：
##   far  —— 最底层地面（整体色调，几乎无细节）
##   mid  —— 地面上的大件：屋顶/树丛/岩石/水面
##   near —— 地面上打碎的小细节：碎石/草点/木屑

extends SceneTree

const W := 960
const H := 360
const OUT := "res://assets/backgrounds/%s_%s.png"

const THEMES := {
	"suburb":   {"base": Color("#8a7350"), "accent": Color("#6b7c4a")},
	"oldtown":  {"base": Color("#7a4a3a"), "accent": Color("#5a5550")},
	"ferry":    {"base": Color("#3a5f6b"), "accent": Color("#6b5440")},
	"farside":  {"base": Color("#4a4055"), "accent": Color("#3a4a3a")},
	"mountain": {"base": Color("#555550"), "accent": Color("#3a4a5a")},
	"home":     {"base": Color("#8a6030"), "accent": Color("#a08040")},
}

const LIFT_FAR := 1.35
const LIFT_MID := 1.30
const LIFT_NEAR := 1.45


func _initialize() -> void:
	for id in THEMES.keys():
		var t: Dictionary = THEMES[id]
		var base: Color = t["base"]
		var accent: Color = t["accent"]
		_save(_lift_img(_make_far(base, accent), LIFT_FAR), id, "far")
		_save(_lift_img(_make_mid(id, base, accent), LIFT_MID), id, "mid")
		_save(_lift_img(_make_near(base, accent), LIFT_NEAR), id, "near")
		print("done ", id)
	print("\n完成。必须跑 --import。")
	quit()


func _save(img: Image, area: String, layer: String) -> void:
	img.save_png(OUT % [area, layer])


func _lift(c: Color, f: float) -> Color:
	return Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1), c.a)


func _lift_img(img: Image, f: float) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			out.set_pixel(x, y, c if c.a <= 0.0 else _lift(c, f))
	return out


# ------------------------------------------------------------------
# far：整张地面底色。俯视角没有天空，所以这是"远看的一片地"
# ------------------------------------------------------------------
func _make_far(base: Color, accent: Color) -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var ground := base.darkened(0.30)
	# 底色铺满
	_fill(img, 0, 0, W, H, ground)
	# 极轻的明暗起伏：模拟地形不平（大尺度噪声，不影响细节层）
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(base.to_html()) + 11
	# 大尺度的明暗起伏，克制：数量少、对比低，只做"地面不平"的底噪
	for i in 26:
		var cx := rng.randi_range(0, W - 1)
		var cy := rng.randi_range(0, H - 1)
		var r := rng.randi_range(40, 90)
		var tone := ground.lightened(0.012) if rng.randf() > 0.5 else ground.darkened(0.015)
		_disc(img, cx, cy, r, tone)
	return img


# ------------------------------------------------------------------
# mid：地面上的大件 —— 俯视的屋顶 / 树丛 / 岩石 / 水面
# ------------------------------------------------------------------
func _make_mid(area: String, base: Color, accent: Color) -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	match area:
		"suburb":
			_draw_suburb(img, base, accent)
		"oldtown":
			_draw_oldtown(img, base, accent)
		"ferry":
			_draw_ferry(img, base, accent)
		"farside":
			_draw_farside(img, base, accent)
		"mountain":
			_draw_mountain(img, base, accent)
		"home":
			_draw_home(img, base, accent)
		_:
			_draw_suburb(img, base, accent)
	return img


## 城郊：零散的矮房（俯视屋顶 = 矩形 + 屋脊线），间距大
func _draw_suburb(img: Image, base: Color, accent: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var roof := base.darkened(0.55)
	var ridge := base.darkened(0.72)
	var shadow := base.darkened(0.62)
	for i in 30:
		var x := rng.randi_range(20, W - 90)
		var y := rng.randi_range(20, H - 70)
		var w := rng.randi_range(40, 72)
		var h := rng.randi_range(30, 54)
		# 屋顶投影（稍微偏右下，暗示有高度）
		_fill(img, x + 4, y + 4, w, h, shadow)
		_fill(img, x, y, w, h, roof)
		# 屋脊线：横贯屋顶中央偏上，俯视看房子的关键标识
		_fill(img, x, y + h / 3, w, 2, ridge)
		# 屋脊两侧的坡面明暗
		_fill(img, x, y, w, maxi(1, h / 3), roof.lightened(0.07))


## 旧城：密集房屋（俯视屋顶网格），有院子间隔
func _draw_oldtown(img: Image, base: Color, accent: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 999
	var roof := base.darkened(0.58)
	var ridge := base.darkened(0.75)
	var shadow := base.darkened(0.66)
	for i in 70:
		var x := rng.randi_range(0, W - 50)
		var y := rng.randi_range(0, H - 44)
		var w := rng.randi_range(32, 50)
		var h := rng.randi_range(26, 40)
		_fill(img, x + 3, y + 3, w, h, shadow)
		_fill(img, x, y, w, h, roof)
		_fill(img, x, y + h / 3, w, 2, ridge)


## 渡口：水面 + 木栈道（俯视：水是大片，栈桥是横条木板）
func _draw_ferry(img: Image, base: Color, accent: Color) -> void:
	var water := base.darkened(0.38)
	var wood := accent.darkened(0.28)
	# 水面铺满下半部分
	_fill(img, 0, H / 3, W, H - H / 3, water)
	# 水波：横向细线
	for i in 22:
		var y := H / 3 + 8 + i * 12
		if y < H:
			for x in range(0, W, 4):
				img.set_pixel(x, y, water.lightened(0.09))
	# 木栈道：两条纵向（俯视看是从岸边伸进水里的桥）
	for i in 2:
		var bx := 180 + i * 420
		for y in range(0, H - 20, 5):
			_fill(img, bx, y, 22, 4, wood)
			_fill(img, bx, y, 22, 1, wood.lightened(0.10))
	# 岸边木桩（俯视是小圆点）
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 18:
		_disc(img, rng.randi_range(0, W - 1), rng.randi_range(0, H / 2), rng.randi_range(4, 7), wood)


## 对岸：冷色废墟（俯视：倒塌的墙基 = 断续的长条）+ 铁刺
func _draw_farside(img: Image, base: Color, accent: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 313
	var wall := base.darkened(0.42)
	var dark := base.darkened(0.58)
	var spike := accent.darkened(0.22)
	# 断裂的墙基：横向长条，中间断开
	for i in 10:
		var y := rng.randi_range(20, H - 30)
		var x := rng.randi_range(0, W / 2)
		var w := rng.randi_range(60, 150)
		_fill(img, x, y, w, 7, wall)
		_fill(img, x, y, w, 2, wall.lightened(0.08))
		# 断开处
		var gap := rng.randi_range(x + 10, x + w - 10)
		_fill(img, gap, y, rng.randi_range(8, 18), 7, Color(0, 0, 0, 0))
	# 铁刺（俯视：小三角）
	for i in 40:
		var sx := rng.randi_range(0, W - 1)
		var sy := rng.randi_range(0, H - 1)
		for dy in 4:
			var hw := 3 - dy
			_fill(img, sx - hw, sy + dy, hw * 2 + 1, 1, spike)


## 山道：岩地（俯视：大块岩石 + 碎石坡）
func _draw_mountain(img: Image, base: Color, accent: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 808
	var rock := base.darkened(0.36)
	var rock_hi := base.lightened(0.02)
	var rock_sh := base.darkened(0.56)
	for i in 45:
		var x := rng.randi_range(0, W - 1)
		var y := rng.randi_range(0, H - 1)
		var r := rng.randi_range(9, 20)
		# 投影
		_disc(img, x + 5, y + 5, r, rock_sh)
		_disc(img, x, y, r, rock)
		# 顶面高光（俯视看石头顶部受光）
		_disc(img, x - r / 4, y - r / 4, maxi(3, r / 2), rock_hi)


## 家：几间完整小屋（俯视屋顶，整齐排列）+ 炊烟痕迹
func _draw_home(img: Image, base: Color, accent: Color) -> void:
	var roof := base.darkened(0.52)
	var ridge := base.darkened(0.68)
	var lamp := accent.lightened(0.30)
	var shadow := base.darkened(0.60)
	for i in 12:
		var col := i % 4
		var row := i / 3
		var x := 90 + col * 220
		var y := 70 + row * 130
		var w := 90
		var h := 74
		_fill(img, x + 6, y + 6, w, h, shadow)
		_fill(img, x, y, w, h, roof)
		_fill(img, x, y + h / 2 - 1, w, 3, ridge)
		# 屋顶中央的烟囱口（俯视是小方块）
		_fill(img, x + w / 2 - 6, y + 8, 12, 10, roof.darkened(0.20))
		# 灯火：小亮点（暗示有人住）
		_disc(img, x + w - 16, y + h - 16, 5, lamp)


# ------------------------------------------------------------------
# near：地面上的细碎质感（碎石 / 草点 / 木屑）
# ------------------------------------------------------------------
func _make_near(base: Color, accent: Color) -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(base.to_html()) + 5
	var light := base.lightened(0.10)
	var dark := base.darkened(0.14)
	var grass := accent.lightened(0.06)
	# 碎石 + 草点，密度很低（不抢主体）
	for i in 420:
		var x := rng.randi_range(0, W - 1)
		var y := rng.randi_range(0, H - 1)
		if rng.randf() > 0.7:
			_fill(img, x, y, 2, 1, grass)      # 草
		elif rng.randf() > 0.45:
			img.set_pixel(x, y, light)          # 亮石
		else:
			img.set_pixel(x, y, dark)           # 暗石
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


## 实心圆（俯视的地面圆斑：水洼/石头/灯光）
func _disc(img: Image, cx: int, cy: int, r: int, c: Color) -> void:
	if r <= 0:
		return
	var r2 := r * r
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if x * x + y * y > r2:
				continue
			var px := cx + x
			var py := cy + y
			if px >= 0 and px < W and py >= 0 and py < H:
				img.set_pixel(px, py, c)
