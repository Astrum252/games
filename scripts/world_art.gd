## 世界美术层（WorldArt）：把「世界本身」从纯色块升级为有质感的像素场景。
##
## 为什么新增：原据点由 town_decor.gd 用 draw_rect 画纯色几何块（五间房全是色块 + 暗角），
## 战斗场地面是 8×8 小瓷砖染成单一棕色 + 纯色房子剪影，观感「工地」。
## 本组件用 tools/gen_world_art.py 生成的像素素材（assets/sprites/world/）按地点拼出：
##   · 16px 地形块（草地 / 泥土 / 石板路 / 水面 / 木板 / 耕地）→ 有纹理和细节的错落地表
##   · 斜屋顶小屋（带瓦片、天窗暖光、烟囱、落地投影）
##   · 树 / 松 / 灌木 / 岩石 / 木箱 / 木桶 / 路灯 / 水井
##   · 暖黄灯笼光晕、水井微光、漂浮尘埃
## 纯表现层：不建碰撞体、不改任何玩法逻辑；素材缺失时静默跳过（旧画面仍可用）。
## 两种模式：
##   MODE_TOWN  据点（320×180 一屏）：固定布局，房子沿四周排成院落，十字石板路通中央火堆。
##   MODE_FIELD 战场（960×360 六屏）：按 area_id 铺满地形块，沿边缘与空旷处点缀植被/岩石/水塘，
##              中心留空给战斗；不占用任何碰撞格，不会影响走位判定（地形本身无碰撞）。
extends Node2D

const AreaTheme := preload("res://scripts/area_theme.gd")
const ChapterState := preload("res://scripts/chapter_state.gd")

const ART_DIR := "res://assets/sprites/world/"
const TILE := 16.0

enum Mode { TOWN, FIELD, CAMP }

var mode: Mode = Mode.TOWN
var area_id := "home"

# 地形图集里 16×16 图块的坐标（与 tools/gen_world_art.py 的行列约定一致）
const T_GROUND := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]
const T_GRASS := Vector2i(0, 1)
const T_PEBBLE := Vector2i(1, 1)
const T_CRACK := Vector2i(2, 1)
const T_LEAF := Vector2i(3, 1)
const T_PATH_A := Vector2i(0, 2)
const T_PATH_B := Vector2i(1, 2)
const T_STONE := Vector2i(2, 2)
const T_MUD := Vector2i(3, 2)
const T_MEADOW := Vector2i(0, 3)
const T_WATER := Vector2i(1, 3)
const T_PLANK := Vector2i(2, 3)
const T_FARM := Vector2i(3, 3)

# 纹理缓存（按路径缓存 ImageTexture，避免重复读盘）
static var _tex_cache: Dictionary = {}
var _tiles_tex: Texture2D = null
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _glow_tex: ImageTexture = null
var _use_glow := true   # 调试开关：关掉所有暖光圈只对比底图
## 美术第九轮：章节视觉（设计书 §4.3.2）。1 = 第一章。由 town.gd 在挂载时写入。
## 章节只改"氛围与变化物件"，不改地图布局 —— 设计书要的是"一眼认出变了"，
## 不是"重做一张图"（§1.8 规模红线）。
var chapter := 1

# 战场尺寸（MODE_FIELD 用）
const FIELD_W := 976.0
const FIELD_H := 368.0

func _ready() -> void:
	# 战场放在远景之上、角色之下；据点/营地放在背景之上、交互物之下（用绝对层级避免叠加父节点 z_index）
	z_as_relative = false   # 父节点 TownDecor/Battle 自身也有 z_index；这里用绝对层级避免叠加变到 -140
	match mode:
		Mode.FIELD:
			z_index = -63
		Mode.CAMP:
			z_index = -60
		_:
			z_index = -65
	_rng.seed = hash(area_id) + (7 if mode == Mode.TOWN else 13)
	_load_assets()
	queue_redraw()
	set_process(true)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _load_assets() -> void:
	_tiles_tex = _tex("tiles_%s.png" % area_id)
	# 战场/营地贴图缺失时回退到默认地点图集，避免露黑
	if _tiles_tex == null:
		_tiles_tex = _tex("tiles_camp.png") if area_id == "camp" else _tex("tiles_suburb.png")

static func _tex(fname: String) -> Texture2D:
	var path := ART_DIR + fname
	if _tex_cache.has(path):
		return _tex_cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_tex_cache[path] = tex
	return tex

## 画一个 16×16 图集块（从 tiles_<area>.png 的 4×4 网格取 coord）
func _tile(coord: Vector2i, at: Vector2) -> void:
	if _tiles_tex == null:
		return
	var src := Rect2(coord.x * TILE, coord.y * TILE, TILE, TILE)
	draw_texture_rect_region(_tiles_tex, Rect2(at, Vector2(TILE, TILE)), src)

## 带锚点的精灵：anchor 决定 foot 是图片的底部中心（BOTTOM）、顶部中心（TOP）还是中心（CENTER）。
## 用于让贴图「脚底」精确落在指定的世界 y 上（建筑沿上边缘排时用 TOP 以对齐顶部）。
enum Anchor { CENTER, BOTTOM, TOP }
func _sprite(fname: String, foot: Vector2, scale := 1.0, modulate := Color(1, 1, 1, 1), anchor: int = Anchor.BOTTOM) -> void:
	var tex := _tex(fname)
	if tex == null:
		return
	var sz := Vector2(tex.get_width(), tex.get_height()) * scale
	var pos: Vector2
	match anchor:
		Anchor.TOP:
			pos = Vector2(foot.x - sz.x * 0.5, foot.y)
		Anchor.CENTER:
			pos = foot - sz * 0.5
		_:
			pos = Vector2(foot.x - sz.x * 0.5, foot.y - sz.y)
	draw_texture_rect(tex, Rect2(pos, sz), false, modulate)

func _get_glow_tex() -> ImageTexture:
	if _glow_tex != null:
		return _glow_tex
	const S := 64
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var c := Vector2(S, S) * 0.5
	for py in S:
		for px in S:
			var d := Vector2(px + 0.5, py + 0.5).distance_to(c) / (S * 0.5)
			var a := 0.0 if d >= 1.0 else pow(1.0 - d, 2.0)
			img.set_pixel(px, py, Color(1.0, 0.72, 0.36, a))
	_glow_tex = ImageTexture.create_from_image(img)
	return _glow_tex

## 暖光池：从预生成的径向渐变贴图绘制，一次叠出平滑的「中心亮、边缘透明」光晕。
## （不要用多圈 draw_circle 叠，8bit alpha 阶梯会露出同心环带——见 backdrop.gd 的教训）
func _warm_pool(center: Vector2, radius: float, strength := 0.35, tint := Color(1.0, 0.72, 0.36)) -> void:
	if not _use_glow:
		return
	var tex := _get_glow_tex()
	if tex == null:
		return
	# 贴图只存「亮度→alpha」，颜色由 tint 决定：把 alpha 作为 modulate.a 乘进颜色通道。
	# 用红色通道作为 alpha 便于按色温调 tint。
	var r := radius
	var dst := Rect2(center - Vector2(r, r * 0.82), Vector2(r * 2.0, r * 1.64))
	draw_texture_rect(tex, dst, false, Color(tint.r, tint.g, tint.b, strength))

func _glow(center: Vector2, radius: float, strength := 0.5) -> void:
	if not _use_glow:
		return
	_warm_pool(center, radius, strength)

func _draw() -> void:
	if mode == Mode.TOWN:
		_draw_town()
	elif mode == Mode.CAMP:
		_draw_camp()
	else:
		_draw_field()

# ==================================================================
# 据点模式（320×180，相机中心在原点，视野 -160..160 × -90..90）
# ==================================================================
func _draw_town() -> void:
	_rng.seed = hash(area_id) + 7
	# 美术第九轮：章节变化（设计书 §4.3.2）。放在最前面，让后续所有绘制
	# （地表/建筑/灯光）都落在章节色调之下，形成统一的氛围。
	_draw_chapter_atmosphere()
	# ---- 地表：先铺满基础泥地，再按区域刷草地/石板路 ----
	# 32×23 块覆盖 -160..+160 × -90..+90（多铺到超出视野，避免边缘露黑）
	var gx0 := -10
	var gy0 := -6
	var gx1 := 10
	var gy1 := 6
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var wx := float(gx) * TILE
			var wy := float(gy) * TILE
			# 随机选 ground 变体或细节块
			var r := _rng.randf()
			var coord: Vector2i = T_GROUND[_rng.randi() % T_GROUND.size()]
			if r < 0.085:
				coord = T_GRASS
			elif r < 0.14:
				coord = T_PEBBLE
			elif r < 0.17:
				coord = T_LEAF
			# 四角与边缘：草地更密（院外荒草）
			var far_from_center := maxf(absf(wx + 8.0), absf(wy + 8.0))
			if far_from_center > 118.0 and r < 0.30:
				coord = T_GRASS
			# 左侧水塘区域避开左上功能建筑（锻造台门口）；水塘移到左下角靠近石井的区域
			if wx >= -152.0 and wx <= -120.0 and wy >= 36.0 and wy <= 68.0:
				coord = T_WATER
			_tile(coord, Vector2(wx, wy))

	# ---- 十字石板主路（横向 y=-6..+16；纵向 x=-9..+9，通到火堆）----
	for gx in range(gx0, gx1 + 1):
		for gy in [-1, 0, 1]:
			var wy := float(gy) * TILE
			if wy >= -8.0 and wy <= 16.0:
				_tile(T_STONE, Vector2(gx * TILE, wy))
	# 纵向（从顶边通到火堆 y≈44）
	for gy in range(gy0, 3):
		for gx in [-1, 0, 1]:
			var wx := float(gx) * TILE
			if gy == 2:
				_tile(T_PATH_A, Vector2(wx, gy * TILE))
			else:
				_tile(T_STONE, Vector2(wx, gy * TILE))

	# ---- 篝火本体（贴图：火堆 + 柴 + 像素火焰）+ 暖光圈叠层 ----
	# 先画在底层背景上的一圈暖光（不遮住角色），再画火堆本体
	_sprite("campfire.png", Vector2(0, 56))
	_glow(Vector2(0, 50), 56.0, 0.30)
	var flick2 := 0.16 + 0.06 * sin(_t * 5.0) + 0.03 * sin(_t * 11.3)
	_glow(Vector2(0, 48), 54.0, flick2)
	# 篝火上升火星
	var fire_rng := RandomNumberGenerator.new()
	fire_rng.seed = int(_t * 2.0) % 500
	for i in 8:
		var sx := 7.0 + fire_rng.randf_range(-5.0, 5.0)
		var sy := 46.0 - fire_rng.randf_range(6.0, 34.0) - fposmod(_t * 6.0, 18.0)
		var sa := 0.9 * (1.0 - fposmod(_t * 1.3 + float(i) * 0.17, 1.0))
		draw_rect(Rect2(sx, sy, 1.5, 1.5), Color(1.0, 0.78, 0.38, maxf(0.0, sa)), true)

	# ---- 暖光池：五个功能点门口 + 篝火 ----
	# 光照位置与 town.tscn 里的 Interactables 坐标一一对应（建筑门口）
	_draw_chapter_marks()                     # 美术第九轮：章节变化物件（§4.3.2）
	_glow(Vector2(-112, -48), 44.0, 0.34)   # 锻造台门口
	_glow(Vector2(-40, -54), 40.0, 0.30)    # NPC 林的屋子
	_glow(Vector2(36, -46), 40.0, 0.26)     # 档案室门口
	_glow(Vector2(110, -48), 46.0, 0.32)    # 出发营地·传送门
	_glow(Vector2(0, 50), 56.0, 0.36)       # 篝火

	# ---- 房屋：全部是有功能的建筑，门朝下正对院子，门口放功能图标（不再有无意义的背景房）----
	# 上排四间：锻造台 / 林 / 档案室 / 出发营地（顶部锚点贴着屏幕顶边，像沿街一排屋子）
	_sprite("house_%s_a.png" % area_id, Vector2(-112, -90), 1.0, Color(1, 1, 1, 1), Anchor.TOP)      # 锻造台
	_sprite("house_%s_b.png" % area_id, Vector2(-40, -90), 1.0, Color(0.97, 0.96, 0.94, 1), Anchor.TOP) # 林
	_sprite("house_%s_c.png" % area_id, Vector2(36, -90), 1.0, Color(1, 1, 1, 1), Anchor.TOP)       # 档案室
	_sprite("house_%s_c.png" % area_id, Vector2(110, -90), 1.0, Color(0.93, 0.95, 1.0, 1), Anchor.TOP)  # 出发营地
	# 左下角只留一间修行小屋（装饰+营造村落感，门常闭不提供交互）
	_sprite("house_%s_b.png" % area_id, Vector2(-128, 92), 0.92, Color(0.92, 0.9, 0.88, 1))

	# ---- 水井（路口旁）与木箱堆 ----
	_sprite("well.png", Vector2(-40, 58))
	_sprite("crate_%s.png" % area_id, Vector2(-14, 70))
	_sprite("crate_%s.png" % area_id, Vector2(-2, 68), 0.86)
	_sprite("barrel_%s.png" % area_id, Vector2(20, 68))
	_sprite("barrel_%s.png" % area_id, Vector2(30, 60), 0.9)

	# ---- 植被：沿围栏与院落边缘 ----
	_sprite("tree_%s.png" % area_id, Vector2(-148, -20))
	_sprite("tree_%s.png" % area_id, Vector2(-150, 30))
	_sprite("pine_%s.png" % area_id, Vector2(-88, -86))
	_sprite("pine_%s.png" % area_id, Vector2(92, -86))
	_sprite("tree_%s.png" % area_id, Vector2(150, 30))
	_sprite("pine_%s.png" % area_id, Vector2(148, -22))
	_sprite("tree_%s.png" % area_id, Vector2(-8, -12), 0.82)
	_sprite("bush_%s.png" % area_id, Vector2(-110, 30))
	_sprite("bush_%s.png" % area_id, Vector2(84, 30))
	_sprite("bush_%s.png" % area_id, Vector2(140, 60))
	_sprite("tree_%s.png" % area_id, Vector2(142, 80), 0.9)
	_sprite("pine_%s.png" % area_id, Vector2(-146, 82))
	_sprite("bush_%s.png" % area_id, Vector2(-70, 76))
	_sprite("bush_%s.png" % area_id, Vector2(100, 74))
	# 岩石点点
	_sprite("rock_%s.png" % area_id, Vector2(-136, 18))
	_sprite("rock_%s.png" % area_id, Vector2(98, -8))
	_sprite("rock_%s.png" % area_id, Vector2(-58, 20))
	_sprite("rock_%s.png" % area_id, Vector2(130, 20), 0.85)
	# 额外木箱（路旁散落）
	_sprite("crate_%s.png" % area_id, Vector2(104, 22), 0.86)
	_sprite("crate_%s.png" % area_id, Vector2(-64, -8), 0.8)

	# ---- 灯笼柱（沿主路两侧）----
	for lp in [Vector2(-58, 4), Vector2(58, 4), Vector2(-30, -22), Vector2(30, -22), Vector2(-120, 32), Vector2(120, 32)]:
		_sprite("lantern.png", lp)
		_glow(lp + Vector2(0, -11), 26.0, 0.30)

	# ---- 火堆光晕微闪（在世界底层也能感到篝火呼吸）----
	var flick := 0.10 + 0.05 * sin(_t * 5.0) + 0.02 * sin(_t * 11.0)
	_glow(Vector2(0, 46), 64.0, flick)

	# ---- 漂浮尘埃/萤火：缓慢上升的暖色小点 ----
	for i in 14:
		var seed_i := i * 37
		var bx := -150.0 + float((seed_i * 53) % 300)
		var phase := float((seed_i * 17) % 100) / 100.0
		var by := 70.0 - fposmod(_t * (4.0 + float(i % 3)) + phase * 120.0, 130.0)
		var a := 0.25 + 0.25 * sin(_t * 2.0 + float(i))
		draw_rect(Rect2(bx + sin(_t * 0.8 + float(i)) * 3.0, by, 1.0, 1.0), Color(1.0, 0.86, 0.55, maxf(0.0, a)), true)

# ==================================================================
# 营地模式（320×180 一屏，相机中心在原点，视野 -160..160 × -90..90）
# 夜间：冷蓝土地 + 星空 + 远山 + 帐篷 + 篝火（由 backdrop 的代码绘制火光，本层铺地景）
# ==================================================================
## 章节氛围层：整幅画面的色调 + 夜色浓度（§4.3.2「光照、色调要让玩家认出这里变了」）。
## 用一个半透明全屏色块压在场景最底下，成本极低但变化一眼可见。
func _draw_chapter_atmosphere() -> void:
	if chapter <= 1:
		return                       # 第一章不加任何滤镜，保持原样
	var look: Dictionary = ChapterState.look_of(chapter)
	var night := float(look.get("night_amount", 0.0))
	if night <= 0.001:
		return
	# 夜色：偏冷的深蓝，随章节加重。乘在场景上而不是盖住它，避免整体发灰。
	var col := Color(0.06, 0.10, 0.20, night * 0.55)
	draw_rect(Rect2(Vector2(-200, -120), Vector2(400, 240)), col, true)

## 章节变化物件（§4.3.2「新设施、新居民、旧物移位」）。
## 按章节累积：第二章的帐篷到第四章还在，不是每章重画一遍。
func _draw_chapter_marks() -> void:
	if chapter <= 1:
		return
	var marks: Array = ChapterState.all_marks(chapter)
	# 固定几个"插槽"位置，按顺序占用，保证同一件事物总在同一处出现。
	# 注意：画什么由插槽下标决定，所以 CHAPTER_LOOKS 里的 change_marks 文案
	# 必须按同样的顺序写（0=帐篷 1=柴堆 2=灯 3=石碑），否则会出现
	# "提示说竖起石碑、画面上却是帐篷"这种对不上的情况。
	var slots: Array = [
		Vector2(-96, 34), Vector2(78, 30), Vector2(-24, 52), Vector2(104, -18),
	]
	for i in mini(marks.size(), slots.size()):
		var at: Vector2 = slots[i]
		match i % 4:
			0: _mark_tent(at)
			1: _mark_woodpile(at)
			2: _mark_lantern(at)
			3: _mark_stele(at)

## 帐篷：两片三角 + 门帘
func _mark_tent(at: Vector2) -> void:
	var canvas := Color(0.78, 0.72, 0.56, 1.0)
	var dark := Color(0.5, 0.45, 0.34, 1.0)
	draw_colored_polygon(PackedVector2Array([at + Vector2(-9, 6), at + Vector2(0, -8), at + Vector2(9, 6)]), canvas)
	draw_colored_polygon(PackedVector2Array([at + Vector2(0, -8), at + Vector2(9, 6), at + Vector2(2, 6)]), dark)
	draw_rect(Rect2(at + Vector2(-2, 0), Vector2(4, 6)), Color(0.2, 0.16, 0.12, 1.0), true)
	draw_line(at + Vector2(0, -8), at + Vector2(0, -12), dark, 1.0)

## 柴堆：横叠的几根圆木
func _mark_woodpile(at: Vector2) -> void:
	var wood := Color(0.42, 0.30, 0.18, 1.0)
	var wood_hi := Color(0.56, 0.41, 0.25, 1.0)
	for i in 3:
		var y := at.y + float(i) * 3.0
		draw_rect(Rect2(Vector2(at.x - 8 + float(i), y), Vector2(16, 2)), wood, true)
		draw_rect(Rect2(Vector2(at.x - 8 + float(i), y), Vector2(16, 1)), wood_hi, true)

## 灯：杆 + 暖黄光点（灯本身不发光，靠 _glow 统一加光晕）
func _mark_lantern(at: Vector2) -> void:
	draw_line(at + Vector2(0, 8), at + Vector2(0, -8), Color(0.28, 0.22, 0.16, 1.0), 1.0)
	draw_rect(Rect2(at + Vector2(-2, -12), Vector2(4, 5)), Color(1.0, 0.78, 0.36, 1.0), true)
	if _use_glow:
		_glow(at + Vector2(0, -10), 18.0, 0.22)

## 记名石碑：第四章的"你做过的事被记住了"
func _mark_stele(at: Vector2) -> void:
	var stone := Color(0.46, 0.48, 0.52, 1.0)
	var stone_hi := Color(0.62, 0.64, 0.68, 1.0)
	draw_rect(Rect2(at + Vector2(-5, -6), Vector2(10, 14)), stone, true)
	draw_rect(Rect2(at + Vector2(-5, -6), Vector2(10, 1)), stone_hi, true)
	# 刻字：几道横线，远看像碑文
	for i in 3:
		draw_line(at + Vector2(-3, -2 + float(i) * 3.0), at + Vector2(3, -2 + float(i) * 3.0),
			Color(0.3, 0.32, 0.36, 1.0), 1.0)

func _draw_camp() -> void:
	_rng.seed = hash(area_id) + 21
	# ---- 地面：夜空下的营地空地（冷蓝紫泥地 + 草地/碎石细节）----
	for gy in range(-6, 7):
		for gx in range(-10, 11):
			var wx := float(gx) * TILE
			var wy := float(gy) * TILE
			var r := _rng.randf()
			var coord: Vector2i = T_GROUND[_rng.randi() % T_GROUND.size()]
			if r < 0.16:
				coord = T_GRASS
			elif r < 0.22:
				coord = T_PEBBLE
			elif r < 0.25:
				coord = T_CRACK
			# 边缘草地更密
			if (absf(wx) > 112.0 or absf(wy) > 62.0) and r < 0.42:
				coord = T_GRASS
			_tile(coord, Vector2(wx, wy))
	# 空地中央偏下的土路/踩实的空地（篝火周围一圈暖泥地）
	for gy in range(0, 4):
		for gx in range(-3, 4):
			_tile(T_PATH_A if (gx + gy) % 2 == 0 else T_PATH_B, Vector2(gx * TILE, gy * TILE))
	# ---- 远山剪影（在星空之下、地面之上；用冷色低多边形）----
	# 夜空由 backdrop.gd 的 _draw_camp_style 负责（星空+远山+火光），这里只铺地面和近景营地物件
	# ---- 背景树（冷色松树，沿营地外缘）----
	_sprite("pine_camp.png", Vector2(-140, 8), 1.0, Color(0.82, 0.86, 1.0, 1))
	_sprite("pine_camp.png", Vector2(-72, 2), 1.0, Color(0.82, 0.86, 1.0, 1))
	_sprite("pine_camp.png", Vector2(118, 4), 1.0, Color(0.82, 0.86, 1.0, 1))
	_sprite("pine_camp.png", Vector2(146, 14), 1.0, Color(0.82, 0.86, 1.0, 1))
	_sprite("tree_camp.png", Vector2(74, 6), 1.0, Color(0.84, 0.88, 1.0, 1))
	_sprite("tree_camp.png", Vector2(-116, 22), 0.9, Color(0.84, 0.88, 1.0, 1))
	_sprite("bush_camp.png", Vector2(-84, 30), 1.0, Color(0.84, 0.88, 1.0, 1))
	_sprite("bush_camp.png", Vector2(92, 32), 1.0, Color(0.84, 0.88, 1.0, 1))
	_sprite("bush_camp.png", Vector2(38, 12), 0.9, Color(0.84, 0.88, 1.0, 1))
	_sprite("rock_camp.png", Vector2(-118, 34))
	_sprite("rock_camp.png", Vector2(128, 34), 0.9)
	# ---- 帐篷：左右两顶 + 中间远处一顶，围住篝火 ----
	_sprite("tent_camp_a.png", Vector2(-98, 44))
	_sprite("tent_camp_a.png", Vector2(98, 42), 1.0, Color(0.94, 0.94, 1.0, 1))
	_sprite("tent_camp_a.png", Vector2(-22, 20), 0.82, Color(0.9, 0.9, 1.0, 1))
	# ---- 行囊 / 睡袋 / 木箱 / 倒木 ----
	_sprite("bedroll.png", Vector2(-70, 62), 1.0, Color(0.94, 0.94, 1.0, 1))
	_sprite("bedroll.png", Vector2(72, 60), 0.9, Color(0.94, 0.94, 1.0, 1))
	_sprite("backpack.png", Vector2(-48, 60))
	_sprite("crate_camp.png", Vector2(52, 58))
	_sprite("barrel_camp.png", Vector2(64, 66))
	_sprite("log.png", Vector2(-16, 48))
	_sprite("log.png", Vector2(124, 70), 0.9, Color(0.9, 0.9, 1.0, 1))
	# ---- 篝火底座 ----
	_sprite("campfire.png", Vector2(0, 58))
	# ---- 灯笼柱（营地入口两侧）----
	for lp in [Vector2(-128, 20), Vector2(132, 20)]:
		_sprite("lantern.png", lp)
		_glow(Vector2(lp.x, lp.y - 11.0), 30.0, 0.34)
	# ---- 篝火暖光（叠加在底图上；上层 backdrop 还会绘制火焰与火星）----
	var flick := 0.20 + 0.06 * sin(_t * 5.0) + 0.03 * sin(_t * 11.3)
	_glow(Vector2(0, 52), 62.0, flick)
	# ---- 漂浮萤火：缓慢上下游动的暖黄小点 ----
	for i in 18:
		var bx := -150.0 + float((i * 37) % 300)
		var by := 64.0 - fposmod(_t * (3.0 + float(i % 3)) + float(i * 17 % 100), 120.0)
		var a := 0.22 + 0.22 * sin(_t * 1.8 + float(i))
		draw_rect(Rect2(bx + sin(_t * 0.7 + float(i)) * 4.0, by, 1.0, 1.0), Color(0.95, 0.9, 0.62, maxf(0.0, a)), true)

# ==================================================================
# 战场模式（960×360 世界坐标，铺满 60×23 块；四周与后景点缀，中心留空）
# ==================================================================
func _draw_field() -> void:
	var cols := int(ceil(FIELD_W / TILE))
	var rows := int(ceil(FIELD_H / TILE))
	# 每局用 area 的哈希做种子：同地点同样貌（可复现）
	_rng.seed = hash(area_id) + 13
	# 1) 地表：用「区域场」划分——草地/石板/农田/水塘，避免全图同一种噪点砖。
	#    区域由平滑噪声（几个正弦叠加）+ 地点主题决定，同地点可复现。
	for gy in rows:
		for gx in cols:
			var wx := float(gx) * TILE
			var wy := float(gy) * TILE
			var fx := wx / FIELD_W
			var fy := wy / FIELD_H
			var edge := minf(minf(fx, 1.0 - fx), minf(fy, 1.0 - fy))     # 到最近边距离（0=贴边）
			var r := _rng.randf()
			var coord: Vector2i = T_GROUND[_rng.randi() % T_GROUND.size()]
			# 冷噪声决定「地块类型」：草地斑块 vs 裸地
			var n := sin(wx * 0.013 + float(hash(area_id) % 7)) + sin(wy * 0.021 + 1.7) + sin((wx + wy) * 0.009 + 0.6)
			var n01 := (n + 3.0) / 6.0
			if edge < 0.10:
				# 贴边的外圈：荒草带
				if n01 > 0.32 or r < 0.14:
					coord = T_GRASS
				elif r < 0.08:
					coord = T_PEBBLE
			else:
				# 场地内部：按噪声分「草地」和「踩实的空地」，细节块点缀
				if n01 > 0.66 and r < 0.55:
					coord = T_GRASS
				elif n01 > 0.60 and r < 0.22:
					coord = T_LEAF
				elif r < 0.05:
					coord = T_PEBBLE
				elif r < 0.075:
					coord = T_CRACK
				elif r < 0.09:
					coord = T_LEAF
			# 场地中心 96×96 区域留给战斗：只保留细微地面变体，不放大块草斑
			var dc := Vector2(wx - FIELD_W * 0.5, wy - FIELD_H * 0.5).length()
			if dc < 46.0 and coord in [T_GRASS, T_MEADOW]:
				coord = T_GROUND[_rng.randi() % T_GROUND.size()]
			_tile(coord, Vector2(wx, wy))

	# 2) 地点主题地标：用确定位置放水塘/木栈桥/耕地（不挡中心）
	match area_id:
		"ferry":
			# 水岸：上边缘一条水道 + 右侧水湾，木栈桥
			for gx in range(0, cols):
				for gy in [0, 1]:
					_tile(T_WATER, Vector2(gx * TILE, gy * TILE))
			for gy in range(3, rows):
				for gx in [cols - 4, cols - 3, cols - 2, cols - 1]:
					_tile(T_WATER, Vector2(gx * TILE, gy * TILE))
			for gy in range(2, 8):
				_tile(T_PLANK, Vector2((cols - 6) * TILE, gy * TILE))
				_tile(T_PLANK, Vector2((cols - 7) * TILE, gy * TILE))
		"suburb", "home":
			# 农田块（右下角）与一小片水面
			for gy in range(rows - 4, rows):
				for gx in range(cols - 7, cols - 2):
					_tile(T_FARM, Vector2(gx * TILE, gy * TILE))
			for gy in range(rows - 5, rows - 3):
				for gx in range(2, 5):
					_tile(T_WATER if (gx + gy) % 2 == 0 else T_PATH_A, Vector2(gx * TILE, gy * TILE))
		"oldtown":
			# 石板广场（左下角）
			for gy in range(rows - 5, rows - 1):
				for gx in range(2, 8):
					_tile(T_STONE, Vector2(gx * TILE, gy * TILE))
		"mountain":
			# 山道石板与碎石
			for gy in range(2, rows - 2):
				for gx in range(cols - 5, cols - 2):
					_tile(T_STONE if (gx + gy) % 3 != 0 else T_PEBBLE, Vector2(gx * TILE, gy * TILE))
		_:
			pass

	# 3) 装饰物：房舍、树木、岩石、木箱、灯笼（构图为「让出画面中心」，避开 HUD 与战斗区）
	var cx := FIELD_W * 0.5
	var cy := FIELD_H * 0.5
	# 房屋：放在可见画面（相机中心 484,184，视野 x 324..644, y 94..274）之外的
	# 「下一屏」：更远端的地图边缘。这样第一屏干净（HUD 不压房、不遮），玩家往四周探索才会看到村落。
	var houses := [
		# 上方远处（不在首屏）：y 约 70-90，x 分布在 300~800
		Vector2(404, 86), Vector2(486, 78), Vector2(572, 84), Vector2(700, 90),
		# 下方远处：底部 y 约 350-360
		Vector2(390, 352), Vector2(470, 358), Vector2(560, 352), Vector2(650, 356),
		# 左右远处：窄身靠边
		Vector2(40, 170), Vector2(40, 250), Vector2(FIELD_W - 40, 170), Vector2(FIELD_W - 40, 250),
	]
	var hi := 0
	for hp in houses:
		var fname := "house_%s_%s.png" % [area_id, ["a", "b", "c"][hi % 3]]
		_sprite(fname, hp)
		hi += 1
	# 树 / 松：确定性散布（避开房屋、HUD 区（x<170,y<120 与 x>720,y<90）、中心出生半径 120）
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = hash(area_id) * 31 + 5
	var placed := 0
	var tries := 0
	while placed < 40 and tries < 500:
		tries += 1
		var px := rng2.randf_range(26.0, FIELD_W - 26.0)
		var py := rng2.randf_range(70.0, FIELD_H - 22.0)
		# 避开中心（玩家与战斗区）
		if Vector2(px - cx, py - cy).length() < 118.0:
			continue
		# 避开 HUD：左上（血/体力条）与右上（路线角标）
		if px < 200.0 and py < 150.0:
			continue
		if px > FIELD_W - 210.0 and py < 110.0:
			continue
		var bad := false
		for hp in houses:
			if absf(hp.x - px) < 38.0 and absf(hp.y - py) < 34.0:
				bad = true
				break
		if bad:
			continue
		if placed % 3 == 0:
			_sprite("pine_%s.png" % area_id, Vector2(px, py))
		else:
			_sprite("tree_%s.png" % area_id, Vector2(px, py))
		placed += 1
	# 灌木、岩石、草丛小件（同样避开 HUD 与中心）
	var placed2 := 0
	var tries2 := 0
	while placed2 < 64 and tries2 < 600:
		tries2 += 1
		var fx := rng2.randf_range(14.0, FIELD_W - 14.0)
		var fy := rng2.randf_range(30.0, FIELD_H - 6.0)
		if Vector2(fx - cx, fy - cy).length() < 108.0:
			continue
		if (fx < 200.0 and fy < 130.0) or (fx > FIELD_W - 210.0 and fy < 90.0):
			continue
		var kind := placed2 % 3
		if kind == 0:
			_sprite("rock_%s.png" % area_id, Vector2(fx, fy))
		elif kind == 1:
			_sprite("bush_%s.png" % area_id, Vector2(fx, fy))
		else:
			_sprite("grass_%s.png" % area_id, Vector2(fx, fy))
		placed2 += 1
	# 木箱、木桶：贴边散落
	for i in 12:
		var kx := rng2.randf_range(30.0, FIELD_W - 30.0)
		var ky := rng2.randf_range(44.0, FIELD_H - 16.0)
		if Vector2(kx - cx, ky - cy).length() < 140.0:
			continue
		if kx < 190.0 and ky < 110.0:
			continue
		if i % 2 == 0:
			_sprite("crate_%s.png" % area_id, Vector2(kx, ky))
		else:
			_sprite("barrel_%s.png" % area_id, Vector2(kx, ky))
	# 灯笼柱：放在玩家能看到又不会挡 HUD 的位置（画面内侧四角 + 两侧）
	for lp in [Vector2(250, 110), Vector2(720, 110), Vector2(250, 262), Vector2(720, 262), Vector2(56, 210), Vector2(FIELD_W - 52, 210)]:
		_sprite("lantern.png", lp)
		_glow(Vector2(lp.x, lp.y - 11.0), 34.0, 0.22)

	# 4) 地面微细节（美术第四轮）：让大片空地不再是一整块均匀噪点土。
	#    全部是贴地小件（草簇/野花/碎石/落叶/车辙），不占碰撞、不改走位；
	#    避开 HUD 区、房屋与出生中心 70px，数量按地点固定种子可复现。
	_draw_field_details(rng2, hi)

## 战场地面细节（纯表现层）：草丛、野花、碎石、落叶、浅车辙。
## 颜色取自与 tools/gen_world_art.py 相同的地表色板（PAL 里的 leaf/leaf_hi/flower/rock），
## 所以 6 个地点的植被与地表气质各自延续；未知地点回退城郊。
## 全部在传入的 RNG 序列上取位置，同地点同布局，可复现。
const DETAIL_PAL := {
	"suburb": {"leaf": "#5f7a46", "leaf_hi": "#86a35e", "leaf_lo": "#3c5230", "flower": "#d9c36a", "rock": "#8a877a", "rock_hi": "#b3b0a1", "dirt": "#3f3527"},
	"oldtown": {"leaf": "#586e48", "leaf_hi": "#7c965f", "leaf_lo": "#35452e", "flower": "#c9a06a", "rock": "#858079", "rock_hi": "#aba59c", "dirt": "#332720"},
	"mountain": {"leaf": "#4f735f", "leaf_hi": "#71997f", "leaf_lo": "#2f473a", "flower": "#b7c9a5", "rock": "#8c938d", "rock_hi": "#bcc3ba", "dirt": "#2d342f"},
	"ferry": {"leaf": "#4e7568", "leaf_hi": "#70988a", "leaf_lo": "#2d463d", "flower": "#c9d9a8", "rock": "#7f8a8a", "rock_hi": "#a9b5b4", "dirt": "#243138"},
	"farside": {"leaf": "#5a6e5e", "leaf_hi": "#7d9480", "leaf_lo": "#354239", "flower": "#b8a0c9", "rock": "#807a88", "rock_hi": "#aaa3b3", "dirt": "#2a2335"},
	"home": {"leaf": "#5f7744", "leaf_hi": "#86a05c", "leaf_lo": "#3c4f2d", "flower": "#e0c873", "rock": "#8f8878", "rock_hi": "#b9b29f", "dirt": "#3e2f20"},
}
func _draw_field_details(rng2: RandomNumberGenerator, _house_count: int) -> void:
	var dp: Dictionary = DETAIL_PAL.get(area_id, DETAIL_PAL["suburb"])
	var leaf := Color(dp["leaf"])
	var leaf_hi := Color(dp["leaf_hi"])
	var leaf_lo := Color(dp["leaf_lo"])
	var flower := Color(dp["flower"])
	var stone := Color(dp["rock"])
	var stone_hi := Color(dp["rock_hi"])
	var dirt := Color(dp["dirt"])

	# 草丛：短竖笔触 + 顶光点，散在中心环外，形成「野地」质感
	var tufts := 0
	var tries := 0
	while tufts < 150 and tries < 1400:
		tries += 1
		var tx := rng2.randf_range(8.0, FIELD_W - 8.0)
		var ty := rng2.randf_range(8.0, FIELD_H - 8.0)
		if Vector2(tx - FIELD_W * 0.5, ty - FIELD_H * 0.5).length() < 72.0:
			continue
		if tx < 190.0 and ty < 118.0:
			continue
		if tx > FIELD_W - 205.0 and ty < 86.0:
			continue
		var blades: int = 2 + rng2.randi() % 3
		for b in blades:
			var bx: float = tx + float(b) * 1.6 + rng2.randf_range(-0.6, 0.6)
			var bh: float = rng2.randf_range(2.4, 4.6)
			draw_line(Vector2(bx, ty), Vector2(bx + rng2.randf_range(-1.0, 1.0), ty - bh), leaf_hi if b == 0 else leaf, 1.0)
			if rng2.randf() < 0.5:
				draw_rect(Rect2(bx - 0.5, ty, 1.0, 1.0), leaf_lo, true)
		if rng2.randf() < 0.32:
			# 野花：一朵 2×2 亮色花头
			var fx := tx + rng2.randf_range(-1.0, 2.0)
			draw_rect(Rect2(fx, ty - 4.0, 2.0, 2.0), flower, true)
			draw_rect(Rect2(fx, ty - 3.0, 1.0, 1.0), Color(1.0, 0.97, 0.86, 0.9), true)
		tufts += 1

	# 碎石与泥土小点：让踩实的战场地面也有颗粒层次
	var pebbles := 0
	tries = 0
	while pebbles < 120 and tries < 1000:
		tries += 1
		var px := rng2.randf_range(6.0, FIELD_W - 6.0)
		var py := rng2.randf_range(6.0, FIELD_H - 6.0)
		if Vector2(px - FIELD_W * 0.5, py - FIELD_H * 0.5).length() < 58.0:
			continue
		if px < 190.0 and py < 118.0:
			continue
		if px > FIELD_W - 205.0 and py < 86.0:
			continue
		if rng2.randf() < 0.5:
			draw_rect(Rect2(px, py, 3.0, 2.0), stone, true)
			draw_rect(Rect2(px, py, 2.0, 1.0), stone_hi, true)
			draw_rect(Rect2(px + 1.0, py + 1.0, 2.0, 1.0), Color(0, 0, 0, 0.22), true)
		else:
			draw_rect(Rect2(px, py, 2.0, 1.0), Color(dirt.r, dirt.g, dirt.b, 0.7), true)
		pebbles += 1

	# 落叶/枯草：稀疏的暖色小横点，只在边缘带出现（中心战斗区不添乱）
	var leaves := 0
	tries = 0
	while leaves < 70 and tries < 800:
		tries += 1
		var lx := rng2.randf_range(8.0, FIELD_W - 8.0)
		var ly := rng2.randf_range(8.0, FIELD_H - 8.0)
		var fx2 := lx / FIELD_W
		var fy2 := ly / FIELD_H
		if fx2 > 0.22 and fx2 < 0.78 and fy2 > 0.18 and fy2 < 0.82:
			continue
		var c := flower if rng2.randf() < 0.5 else leaf
		draw_rect(Rect2(lx, ly, 3.0, 1.0), Color(c.r, c.g, c.b, 0.65), true)
		draw_rect(Rect2(lx + 1.0, ly + 1.0, 2.0, 1.0), Color(dirt.r, dirt.g, dirt.b, 0.5), true)
		leaves += 1

	# 场地浅车辙（两条断续的暗线）：穿过场地但画得很淡，像被来往踩出的土路
	for side: float in [-7.0, 7.0]:
		var y0: float = FIELD_H * 0.5 + side
		var x: float = 120.0
		while x < FIELD_W - 120.0:
			var seg: float = rng2.randf_range(10.0, 26.0)
			var wob: float = sin(x * 0.02 + side) * 4.0
			draw_line(Vector2(x, y0 + wob), Vector2(x + seg, y0 + sin((x + seg) * 0.02 + side) * 4.0), Color(dirt.r, dirt.g, dirt.b, 0.42), 1.5)
			x += seg + rng2.randf_range(10.0, 22.0)
## 从 AreaTheme 色板里取 hex 颜色转成 Color；缺色时用兜底色，绝不崩。
func _pal_color(pal: Dictionary, key: String, fallback: Color) -> Color:
	if pal.has(key):
		var raw = pal[key]
		if raw is Color:
			return raw as Color
		var txt := str(raw)
		if txt.begins_with("#"):
			txt = txt.substr(1)
		if txt.length() >= 6:
			return Color.html("#" + txt.substr(0, 6))
	return fallback
