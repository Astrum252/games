## 占位图批量生成工具（场景架构重构规格 §1.2 / §7.1）
##
## 一次性工具：跑一次生成所有占位 PNG，之后可删。
## 关键：尺寸/文件名/目录严格按规格，以后换成真图时「代码一行不改」。
##
## 用法：
##   & 'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe' --headless --path 'D:\works\games' --script 'res://tools/gen_placeholder.gd'
extends SceneTree

# ---- 规格尺寸（场景架构重构规格 §2.1 / §6.3）----
const PLAYER_W := 40
const PLAYER_H := 52
const ENEMY_BANDIT_W := 28
const ENEMY_BANDIT_H := 40
const ENEMY_DOG_W := 36
const ENEMY_DOG_H := 22
const ENEMY_THUG_W := 34
const ENEMY_THUG_H := 46
const PROP_SMALL := 32
const PROP_LARGE := 48
const SPIKE_W := 32
const SPIKE_H := 26
const GEAR := 28
const DOOR_W := 12
const DOOR_H := 64
const SLASH := 52
const IMPACT := 16
const SLOT := 96
const BG_W := 1280
const BG_H := 720
const TILE := 64

const OUTLINE := Color(0.08, 0.08, 0.10, 1.0)

func _init() -> void:
	print("=== 生成占位图 ===")
	_ensure_dirs()
	_gen_player()
	_gen_enemies()
	_gen_props()
	_gen_fx()
	_gen_ui()
	_gen_backgrounds()
	_gen_tiles()
	print("=== 完成 ===")
	quit()

func _ensure_dirs() -> void:
	for d in [
		"res://assets/sprites/player",
		"res://assets/sprites/enemies",
		"res://assets/sprites/props",
		"res://assets/sprites/fx",
		"res://assets/sprites/ui",
		"res://assets/tiles",
		"res://assets/backgrounds",
	]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))

# ---------------------------------------------------------------
# 玩家：idle / walk_0 / walk_1 / attack_0 / block_0 / hurt_0 / death_0
# 占位风格：浅灰身体 + 青色眼睛 + 深色描边（一眼能看出是玩家）
# ---------------------------------------------------------------
func _gen_player() -> void:
	var anims := {
		"idle_0": Color(0.90, 0.92, 0.95),
		"walk_0": Color(0.86, 0.88, 0.92),
		"walk_1": Color(0.82, 0.84, 0.88),
		"attack_0": Color(0.95, 0.95, 0.98),
		"block_0": Color(0.70, 0.78, 0.88),
		"hurt_0": Color(0.95, 0.65, 0.65),
		"death_0": Color(0.45, 0.45, 0.50),
	}
	for name in anims.keys():
		var img := Image.create(PLAYER_W, PLAYER_H, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))   # 透明底
		var col: Color = anims[name]
		# 身体：中间 20×32
		_fill_rect(img, 10, 14, 30, 46, col)
		_fill_rect(img, 10, 14, 30, 46, OUTLINE, false)   # 描边
		# 头部：20×10
		_fill_rect(img, 12, 4, 28, 14, col.lightened(0.08))
		_fill_rect(img, 12, 4, 28, 14, OUTLINE, false)
		# 眼睛：青色两点
		_fill_rect(img, 16, 8, 20, 11, Color(0.4, 0.988, 0.945))
		# 脚下投影
		_fill_rect(img, 8, 48, 32, 51, Color(0, 0, 0, 0.35))
		img.save_png("res://assets/sprites/player/%s.png" % name)
	print("  玩家 %d 张" % anims.size())

# ---------------------------------------------------------------
# 敌人：三种，形状区分（抢匪方 / 野狗扁长 / 打手大）
# ---------------------------------------------------------------
func _gen_enemies() -> void:
	# 抢匪 28×40（方，红橙）
	_gen_actor("enemies/bandit_idle", ENEMY_BANDIT_W, ENEMY_BANDIT_H, Color(1.0, 0.42, 0.38), true)
	_gen_actor("enemies/bandit_walk_0", ENEMY_BANDIT_W, ENEMY_BANDIT_H, Color(0.92, 0.38, 0.34), true)
	# 野狗 36×22（扁长，深红）
	_gen_actor("enemies/dog_idle", ENEMY_DOG_W, ENEMY_DOG_H, Color(0.95, 0.30, 0.30), false)
	_gen_actor("enemies/dog_walk_0", ENEMY_DOG_W, ENEMY_DOG_H, Color(0.88, 0.26, 0.26), false)
	# 帮派打手 34×46（大，橙红）
	_gen_actor("enemies/thug_idle", ENEMY_THUG_W, ENEMY_THUG_H, Color(0.85, 0.35, 0.45), true)
	_gen_actor("enemies/thug_walk_0", ENEMY_THUG_W, ENEMY_THUG_H, Color(0.78, 0.30, 0.40), true)
	# 远程（逃兵/弓手）用紫色区分
	_gen_actor("enemies/ranged_idle", ENEMY_BANDIT_W, ENEMY_BANDIT_H, Color(0.75, 0.35, 0.85), true)
	_gen_actor("enemies/ranged_walk_0", ENEMY_BANDIT_W, ENEMY_BANDIT_H, Color(0.68, 0.30, 0.78), true)
	print("  敌人 8 张")

## 通用角色占位：方体 + 眼睛 + 描边；长条型画扁的
func _gen_actor(path: String, w: int, h: int, col: Color, eyes: bool) -> void:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var pad := 2
	_fill_rect(img, pad, pad, w - pad, h - pad, col)
	_fill_rect(img, pad, pad, w - pad, h - pad, OUTLINE, false)
	if eyes:
		var ey := int(h * 0.28)
		_fill_rect(img, int(w * 0.3), ey, int(w * 0.42), ey + 3, Color(0.15, 0.05, 0.08))
		_fill_rect(img, int(w * 0.58), ey, int(w * 0.7), ey + 3, Color(0.15, 0.05, 0.08))
	# 脚下投影
	_fill_rect(img, 2, h - 4, w - 2, h - 1, Color(0, 0, 0, 0.3))
	img.save_png("res://assets/sprites/%s.png" % path)

# ---------------------------------------------------------------
# 场景元素：掩体 / 尖刺 / 机关 / 门
# ---------------------------------------------------------------
func _gen_props() -> void:
	# 掩体：灰蓝实体
	_gen_prop("props/cover_32", PROP_SMALL, PROP_SMALL, Color(0.40, 0.47, 0.55), 0)
	_gen_prop("props/cover_48", PROP_LARGE, PROP_LARGE, Color(0.36, 0.43, 0.51), 0)
	# 矮掩体：带顶亮条
	_gen_prop("props/cover_low", 52, 26, Color(0.47, 0.54, 0.62), 1)
	# 可破坏掩体：带裂纹
	_gen_prop("props/cover_crack", PROP_SMALL, PROP_SMALL, Color(0.48, 0.44, 0.42), 2)
	# 尖刺：红色三角
	_gen_spike("props/spike", SPIKE_W, SPIKE_H, Color(0.85, 0.22, 0.25))
	# 周期地刺：橙色（激活态）
	_gen_spike("props/spike_active", SPIKE_W, SPIKE_H, Color(0.95, 0.55, 0.20))
	# 机关：圆形（补给/闸门）
	_gen_gear("props/gear_supply", GEAR, Color(0.95, 0.78, 0.30))
	_gen_gear("props/gear_gate", GEAR, Color(0.95, 0.55, 0.20))
	# 门：细长
	_gen_prop("props/door", DOOR_W, DOOR_H, Color(0.55, 0.45, 0.30), 0)
	print("  场景元素 9 张")

func _gen_prop(path: String, w: int, h: int, col: Color, variant: int) -> void:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(col)
	# 三层明暗：暗底 / 主体 / 顶亮
	var dark := col.darkened(0.35)
	var light := col.lightened(0.22)
	_fill_rect(img, 0, 0, w, h, dark)
	_fill_rect(img, 0, 2, w, h, col)
	_fill_rect(img, 0, 2, w, maxi(3, int(h * 0.2)), light)
	_fill_rect(img, 0, 0, w, h, OUTLINE, false)
	if variant == 1:
		# 矮掩体：底部条纹
		var y := h - 6
		while y < h - 2:
			var x := 2
			while x < w - 2:
				_fill_rect(img, x, y, mini(x + 4, w - 2), y + 1, Color(0.8, 0.85, 0.9, 0.8))
				x += 7
			y += 4
	elif variant == 2:
		# 可破坏：斜裂纹
		var i := 0
		while i < h:
			var px := int(w * 0.5 + sin(i * 0.5) * w * 0.18)
			_fill_rect(img, px, i, mini(px + 2, w - 1), mini(i + 2, h - 1), Color(0.15, 0.12, 0.10, 0.9))
			i += 3
	img.save_png("res://assets/sprites/%s.png" % path)

func _gen_spike(path: String, w: int, h: int, col: Color) -> void:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# 三个三角
	var tw := w / 3
	for i in 3:
		var x0 := i * tw + 1
		var x1 := x0 + tw - 2
		var cx := (x0 + x1) / 2
		for y in h:
			var t := float(y) / float(h)
			var half := int(float(tw - 2) * 0.5 * t)
			var l := maxi(x0, cx - half)
			var r := mini(x1, cx + half)
			if l < r:
				_fill_rect(img, l, y, r, y + 1, col)
	# 底边线
	_fill_rect(img, 0, h - 2, w, h, col.darkened(0.45))
	img.save_png("res://assets/sprites/%s.png" % path)

func _gen_gear(path: String, d: int, col: Color) -> void:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(d * 0.5, d * 0.5)
	var r := d * 0.46
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if dist <= r:
				if dist > r - 2.0:
					img.set_pixel(x, y, OUTLINE)
				else:
					img.set_pixel(x, y, col)
	# 中心十字（表示机关）
	_fill_rect(img, int(c.x) - 1, int(c.y) - 4, int(c.x) + 1, int(c.y) + 4, col.darkened(0.55))
	_fill_rect(img, int(c.x) - 4, int(c.y) - 1, int(c.x) + 4, int(c.y) + 1, col.darkened(0.55))
	img.save_png("res://assets/sprites/%s.png" % path)

# ---------------------------------------------------------------
# 特效：挥砍 / 命中
# ---------------------------------------------------------------
func _gen_fx() -> void:
	# 挥砍：扇形（白色半透明）
	var img := Image.create(SLASH, SLASH, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(0, SLASH * 0.5)
	for y in SLASH:
		for x in SLASH:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(c)
			if d <= SLASH and d > 8.0:
				var ang := absf((p - c).angle())
				if ang < 1.15:
					var a := 0.55 * (1.0 - d / float(SLASH))
					img.set_pixel(x, y, Color(0.55, 0.95, 1.0, a))
	img.save_png("res://assets/sprites/fx/slash.png")

	# 命中：小十字
	var imp := Image.create(IMPACT, IMPACT, false, Image.FORMAT_RGBA8)
	imp.fill(Color(0, 0, 0, 0))
	var mid := IMPACT / 2
	_fill_rect(imp, mid - 1, 0, mid + 1, IMPACT, Color(1, 0.95, 0.8, 0.9))
	_fill_rect(imp, 0, mid - 1, IMPACT, mid + 1, Color(1, 0.95, 0.8, 0.9))
	imp.save_png("res://assets/sprites/fx/impact.png")
	print("  特效 2 张")

# ---------------------------------------------------------------
# UI：面板 / 格子
# ---------------------------------------------------------------
func _gen_ui() -> void:
	# 面板：深色 + 青边
	var panel := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	panel.fill(Color(0.043, 0.047, 0.063, 0.95))
	_fill_rect(panel, 0, 0, 64, 64, Color(0.4, 0.988, 0.945, 0.85), false)
	_fill_rect(panel, 1, 1, 63, 63, Color(0.4, 0.988, 0.945, 0.35), false)
	panel.save_png("res://assets/sprites/ui/panel.png")

	# 格子：96×96 深底 + 边框
	var slot := Image.create(SLOT, SLOT, false, Image.FORMAT_RGBA8)
	slot.fill(Color(0.10, 0.11, 0.14, 1.0))
	_fill_rect(slot, 0, 0, SLOT, SLOT, Color(0.22, 0.25, 0.30, 1.0), false)
	_fill_rect(slot, 4, 4, SLOT - 4, SLOT - 4, Color(0.16, 0.18, 0.22, 1.0), false)
	slot.save_png("res://assets/sprites/ui/slot.png")
	print("  UI 2 张")

# ---------------------------------------------------------------
# 背景：6 地点 × 3 层（far/mid/near）
# ---------------------------------------------------------------
func _gen_backgrounds() -> void:
	var Theme := load("res://scripts/area_theme.gd")
	var areas := ["suburb", "oldtown", "ferry", "farside", "mountain", "home"]
	for aid in areas:
		for layer in ["far", "mid", "near"]:
			var col: Color = Theme.derive(aid, layer)
			var img := Image.create(BG_W, BG_H, false, Image.FORMAT_RGBA8)
			img.fill(col)
			# 加一点噪点纹理，避免纯色太假（固定伪随机，可复现）
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(aid + layer)
			for i in 4000:
				var px := rng.randi_range(0, BG_W - 1)
				var py := rng.randi_range(0, BG_H - 1)
				var c2 := col
				c2 = c2.darkened(0.08) if rng.randf() < 0.5 else c2.lightened(0.06)
				img.set_pixel(px, py, c2)
			img.save_png("res://assets/backgrounds/%s_%s.png" % [aid, layer])
	print("  背景 %d 张（6 地点 × 3 层）" % (6 * 3))

# ---------------------------------------------------------------
# 地形：每地点 4×1 图集，每格 64×64（地面/墙/斜面/装饰）
# ---------------------------------------------------------------
func _gen_tiles() -> void:
	var Theme := load("res://scripts/area_theme.gd")
	var areas := ["suburb", "oldtown", "ferry", "farside", "mountain", "home"]
	for aid in areas:
		var base: Color = Theme.derive(aid, "near")
		var img := Image.create(TILE * 4, TILE, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		# tile0 地面（浅 + 细格）
		_fill_rect(img, 0, 0, TILE, TILE, base)
		_fill_rect(img, 0, 0, TILE, 1, base.darkened(0.2))
		_fill_rect(img, 0, 0, 1, TILE, base.darkened(0.2))
		# tile1 墙（深）
		_fill_rect(img, TILE, 0, TILE * 2, TILE, base.darkened(0.45))
		_fill_rect(img, TILE, 0, TILE * 2, 2, base.darkened(0.65))
		# tile2 斜面（中）
		_fill_rect(img, TILE * 2, 0, TILE * 3, TILE, base.darkened(0.2))
		for y in TILE:
			var w := int(float(y) / float(TILE) * TILE)
			_fill_rect(img, TILE * 2, y, TILE * 2 + w, y + 1, base.darkened(0.45))
		# tile3 装饰（点）
		_fill_rect(img, TILE * 3, 0, TILE * 4, TILE, base)
		var rng2 := RandomNumberGenerator.new()
		rng2.seed = hash(aid)
		for i in 30:
			var px: int = TILE * 3 + rng2.randi_range(2, TILE - 3)
			var py: int = rng2.randi_range(2, TILE - 3)
			_fill_rect(img, px, py, px + 2, py + 2, base.darkened(0.3))
		img.save_png("res://assets/tiles/%s.png" % aid)
	print("  地形图集 %d 张" % areas.size())

# ---------------------------------------------------------------
# 工具函数
# ---------------------------------------------------------------
## 填充矩形；outline=true 时只画边框
func _fill_rect(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color, filled := true) -> void:
	x0 = clampi(x0, 0, img.get_width() - 1)
	x1 = clampi(x1, 0, img.get_width())
	y0 = clampi(y0, 0, img.get_height() - 1)
	y1 = clampi(y1, 0, img.get_height())
	if filled:
		for y in range(y0, y1):
			for x in range(x0, x1):
				img.set_pixel(x, y, col)
	else:
		for x in range(x0, x1):
			img.set_pixel(x, y0, col)
			img.set_pixel(x, maxi(y0, y1 - 1), col)
		for y in range(y0, y1):
			img.set_pixel(x0, y, col)
			img.set_pixel(maxi(x0, x1 - 1), y, col)
