## 重画角色动作帧：让 attack 有可见的挥击武器，walk 有腿部交替
## 用法：Godot --headless --path D:\works\games --script res://tools/redraw_chars.gd
##
## 问题：原来的 attack 帧只是整体平移 1px，与 idle 差异仅 6%，玩家看不出在攻击。
## 做法：在 16×16 画布上，attack 帧额外画一条武器（斜向的刀/棍），
##       并且身体前倾，这样放大 4 倍后在游戏里一眼能看出"在挥"。
extends SceneTree

const TILE := 16
const CHARS := ["player", "bandit", "thug", "ambusher", "deserter", "bowman", "dog"]
const BASE := "res://assets/sprites/chars/%s/idle_0.png"
const OUT := "res://assets/sprites/chars/%s/%s.png"


func _initialize() -> void:
	for c in CHARS:
		var base := _load_base(c)
		if base == null:
			continue
		_write(c, "attack_0", _make_attack(base, 1, c))
		_write(c, "attack_1", _make_attack(base, 2, c))
		_write(c, "walk_0", _make_walk(base, 0))
		_write(c, "walk_1", _make_walk(base, 1))
		print("redone ", c)
	print("\n完成。记得跑 --import。")
	quit()


func _load_base(c: String) -> Image:
	var path := BASE % c
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	return tex.get_image()


func _write(c: String, frame: String, img: Image) -> void:
	img.save_png(OUT % [c, frame])


## 攻击帧：身体前倾 + 伸出一条武器（画在角色朝向一侧，斜向上）
## 这是让"挥击"可辨认的关键：必须有超出身体轮廓的额外像素
func _make_attack(base: Image, phase: int, c: String) -> Image:
	var out := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	var body := _shift(base, -1 if phase == 1 else 1, 0)
	out.blend_rect(body, Rect2i(0, 0, TILE, TILE), Vector2i.ZERO)

	# 武器：从身体右侧伸出的斜线（2~3 像素粗）
	# 取角色主色里最亮的作为武器色（刀是浅色/金属感）
	var blade := _blade_color(base)
	var sx := 10 if phase == 1 else 11
	var sy := 6 if phase == 1 else 5
	_draw_thick_line(out, Vector2i(sx, sy), Vector2i(TILE - 4, 2), 1, blade)
	if phase == 2:
		# 第二帧：武器下压扫过（挥击弧线感）——只画一条，避免糊成白棍
		_draw_thick_line(out, Vector2i(11, 8), Vector2i(TILE - 5, 4), 1, blade)
	# 少量拖尾粒子，暗示"刚挥过"
	if phase == 2:
		out.set_pixel(14, 11, Color(blade.r, blade.g, blade.b, 0.5))
		out.set_pixel(13, 12, Color(blade.r, blade.g, blade.b, 0.35))
	return out


## 行走帧：腿部左右交替（下两行做位移）
func _make_walk(base: Image, phase: int) -> Image:
	var out := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	# 上半身不动，下半身（第 11 行以下）左右挪 1px
	var upper := base.get_region(Rect2i(0, 0, TILE, 11))
	out.blend_rect(upper, Rect2i(0, 0, TILE, 11), Vector2i.ZERO)
	var lower := base.get_region(Rect2i(0, 11, TILE, TILE - 11))
	var dx := -1 if phase == 0 else 1
	out.blend_rect(lower, Rect2i(0, 0, TILE, TILE - 11), Vector2i(dx, 11))
	return out


func _shift(img: Image, dx: int, dy: int) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var nx := x + dx
			var ny := y + dy
			if nx >= 0 and nx < img.get_width() and ny >= 0 and ny < img.get_height():
				out.set_pixel(nx, ny, c)
	return out


## 武器色：取角色身上最亮的非透明像素，再提亮一点（金属感）
func _blade_color(base: Image) -> Color:
	var best := Color(0.8, 0.8, 0.85, 1.0)
	var best_l := -1.0
	for y in base.get_height():
		for x in base.get_width():
			var c := base.get_pixel(x, y)
			if c.a < 0.5:
				continue
			var l := c.get_luminance()
			if l > best_l:
				best_l = l
				best = c
	# 提亮成金属色，保证在深色背景上看得见
	return Color(
		clampf(best.r * 1.25 + 0.15, 0.0, 1.0),
		clampf(best.g * 1.25 + 0.15, 0.0, 1.0),
		clampf(best.b * 1.25 + 0.18, 0.0, 1.0), 1.0)


## 画粗线（w 像素见方）
func _draw_thick_line(img: Image, a: Vector2i, b: Vector2i, w: int, col: Color) -> void:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	if steps <= 0:
		return
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var px := int(round(lerpf(float(a.x), float(b.x), t)))
		var py := int(round(lerpf(float(a.y), float(b.y), t)))
		for oy in w:
			for ox in w:
				var nx := px + ox
				var ny := py + oy
				if nx >= 0 and nx < TILE and ny >= 0 and ny < TILE:
					img.set_pixel(nx, ny, col)
