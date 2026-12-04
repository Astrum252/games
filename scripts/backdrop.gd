## 战场背景装饰：三层背景（远景天空 / 中景剪影 / 近景地面）+ 暗角
## 美术规划书 §3.4 A4 + §3.5 A5：完全按地点色板绘制，不用任何贴图。
## 实现要点：
##   · 三层背景走 Node2D 世界坐标（跟随战场范围）
##   · 中景剪影按地点 id 画不同轮廓（城郊/旧城/渡口 ... 一眼可辨）
##   · 暗角走 CanvasLayer 屏幕坐标（固定不随相机移动，否则会跟着跑）
##   · 网格地板改成"近景纹理"，低对比、不抢主体；战斗信号颜色不在本文件出现
## 全部纯 _draw，无贴图，开销极低。
extends Node2D

const AreaTheme := preload("res://scripts/area_theme.gd")

## 场景架构重构 §三：背景贴图走 Sprite2D 三层。
## 有贴图 → 用贴图；无贴图 → 回退到下方现有 _draw 代码（永远不会崩）。
## 关键价值：以后换成真图只替换 PNG，不用改任何 .gd 文件。
const BG_PATH := "res://assets/backgrounds/%s_%s.png"
const BG_DESIGN_WIDTH := 320.0     # 逻辑分辨率宽度；贴图按此宽度铺满视口
var _sprite_layers: Array = []          # [FarLayer, MidLayer, NearLayer]
var _use_texture := false               # 三层贴图是否都可用

const BG_COLOR := Color(0.043, 0.047, 0.063, 1.0)   # 未知地点回退色（保持旧战场基调）
const GRID_COLOR := Color(0.065, 0.085, 0.11, 0.75)
const GRID_MAJOR := Color(0.085, 0.11, 0.14, 0.9)
const GRID_SIZE := 64.0
const MAJOR_EVERY := 4

## 战场范围（略大于视口，相机移动时也不会露底）
@export var area_size := Vector2(1600, 1000)

## 风格（美术覆盖补齐规格 §2.3）：
## 0=战斗(battle/segment) 1=营地(camp) 2=UI背景(death/bag) 3=据点(town)
enum Style { COMBAT, CAMP, UI, TOWN }
@export var style: Style = Style.COMBAT

## 当前地点 id（由 battle.gd 在 _ready 里注入；未知 id 回退 suburb 色板）
@export var area_id: String = "suburb"
var _far: Color = BG_COLOR
var _mid: Color = BG_COLOR
var _near: Color = BG_COLOR
var _accent: Color = BG_COLOR
var _horizon: Color = BG_COLOR
var _outline: Color = BG_COLOR

func _ready() -> void:
	z_index = -100          # 永远在最后面
	add_to_group("backdrop")
	_apply_theme()
	_mount_sprite_layers()
	# style=1 营地火光需要每帧闪烁；其余风格静态，不跑 _process
	if style == Style.CAMP:
		set_process(true)
	_mount_vignette()
	queue_redraw()

## 建三层 Sprite2D 并加载当前地点贴图（场景架构重构 §3.2/§3.3）
func _mount_sprite_layers() -> void:
	# 三层：远/中/近，z_index 依次 -100/-90/-80；都在代码绘制之下，由 visible 控制
	for i in 3:
		var s := Sprite2D.new()
		s.name = ["FarLayer", "MidLayer", "NearLayer"][i]
		s.z_index = -100 + i * 10
		s.centered = false
		s.position = Vector2(0, 0)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(s)
		_sprite_layers.append(s)
	_load_background_textures()

func _load_background_textures() -> void:
	_use_texture = false
	if style != Style.COMBAT or _sprite_layers.size() < 3:
		_show_sprite_layers(false)
		return
	var names := ["far", "mid", "near"]
	var loaded := 0
	for i in 3:
		var path := BG_PATH % [area_id, names[i]]
		var s: Sprite2D = _sprite_layers[i]
		if ResourceLoader.exists(path):
			var tex := load(path) as Texture2D
			if tex != null:
				s.texture = tex
				# 贴图按「设计基准宽度 1280」导出；逻辑分辨率是 320×180，
				# 所以统一缩到 target/1280。换任意尺寸的图也不会再只露左上角。
				var ts := tex.get_size()
				if ts.x > 0.0:
					s.scale = Vector2.ONE * (BG_DESIGN_WIDTH / ts.x)
				else:
					s.scale = Vector2.ONE
				loaded += 1
	if loaded == 3:
		_use_texture = true
		set_process(true)   # 贴图模式需要每帧同步层位置到相机
	else:
		_use_texture = false
	_show_sprite_layers(true)
	if _use_texture:
		_sync_sprite_layers()

func _show_sprite_layers(v: bool) -> void:
	for s in _sprite_layers:
		if s is Sprite2D:
			(s as Sprite2D).visible = v and _use_texture

func _process(_delta: float) -> void:
	# 贴图模式：三层 Sprite2D 跟随相机，始终铺满当前视口
	if _use_texture:
		_sync_sprite_layers()
	# 营地火光闪烁（规格 §五：可选但效果好）
	if style == Style.CAMP:
		queue_redraw()

func _sync_sprite_layers() -> void:
	var cam := get_viewport().get_camera_2d()
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(320, 180)
	var center_world := vp * 0.5
	if cam != null:
		center_world = cam.global_position
	var target := to_local(center_world - vp * 0.5)
	for s in _sprite_layers:
		if s is Sprite2D:
			(s as Sprite2D).position = target

## 供 battle.gd / 外部在入树前后设置地点（入树前 set 也能生效）
func set_area(id: String) -> void:
	area_id = id
	_apply_theme()
	if _sprite_layers.size() > 0:
		_load_background_textures()
	if is_inside_tree():
		queue_redraw()

func _apply_theme() -> void:
	_far = AreaTheme.derive(area_id, "far")
	_mid = AreaTheme.derive(area_id, "mid")
	_near = AreaTheme.derive(area_id, "near")
	_accent = AreaTheme.get_accent(area_id)
	_horizon = AreaTheme.derive(area_id, "horizon")
	_outline = AreaTheme.derive(area_id, "outline")

func _draw() -> void:
	# R1：把绘制原点平移到「当前视口在节点局部坐标里的左上角」。
	# 之前写死 (640,360)，town 摄像机在 (0,0) 时背景右下偏移 → 左上露黑。
	# 现在无论摄像机在哪，下面所有基于 (0,0)-(1280,720) 的构图都正好铺满视口。
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(320, 180)
	var center_world := vp * 0.5
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		center_world = cam.global_position
	var view_origin := to_local(center_world - vp * 0.5)
	draw_set_transform(view_origin, 0.0, Vector2.ONE)

	# M1：风格分派——所有场景共用本节点，只是构图不同
	match style:
		Style.CAMP:
			_draw_camp_style()
			return
		Style.UI:
			_draw_ui_style()
			return
		Style.TOWN:
			_draw_town_style()
			return
		_:
			_draw_combat_style()

func _draw_combat_style() -> void:
	# 三层贴图可用时，背景由 Sprite2D 负责，跳过代码绘制。
	# 验收点：换一张 PNG 游戏立刻变样，且不用改任何 .gd。
	if _use_texture:
		return
	# 关键：下面所有剪影尺寸都是按 1280 基准写死的（150、70、110…）。
	# 逻辑分辨率是 320×180，所以这里整个坐标系缩到 1/4 再画——
	# 比逐个改 91 处字面量安全得多（改字面量会漏、会改错比例值）。
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(320, 180)
	var s := vp.x / 1280.0
	var half := area_size * 0.5
	# 构图中心 = 视口中心（换算回 1280 基准坐标系）
	var origin := (vp * 0.5 / s) - half
	# 地平线略高于画面中线（美术规划书 §3.4 示例 0.45）
	var horizon_y := origin.y + area_size.y * 0.45

	# 从这里开始，所有绘制都在 1280 基准坐标系里进行
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(s, s))

	# 1. 远景：天空（最暗、低对比、冷色）
	draw_rect(Rect2(origin, Vector2(area_size.x, horizon_y - origin.y)), _far, true)

	# 2. 中景：地点专属剪影（形状 + 辅色，不看 UI 也能分辨地点）
	_draw_silhouette(origin, horizon_y)

	# 3. 近景：地面（比远景亮，但不能太亮——否则角色色块淹没在地面里）
	draw_rect(Rect2(Vector2(origin.x, horizon_y), Vector2(area_size.x,
		origin.y + area_size.y - horizon_y)), _near.darkened(0.28), true)

	# 3.5 地面纵深渐变：越靠近屏幕下方越暗，制造"往远处延伸"的感觉
	var ground_h := origin.y + area_size.y - horizon_y
	var bands := 8
	for i in bands:
		var t := float(i) / float(bands)
		var band_h := ground_h / float(bands)
		draw_rect(Rect2(origin.x, horizon_y + band_h * i, area_size.x, band_h + 1.0),
			Color(0, 0, 0, 0.05 + t * 0.16), true)

	# 4. 地平线亮线：强化层次（§3.4）
	draw_rect(Rect2(origin.x, horizon_y - 1.0, area_size.x, 2.0), _horizon, true)

	# 5. 近景网格：地面质感（低对比，只提供空间感，不抢主体）
	_draw_grid(origin, horizon_y)

## 网格只画在近景地面区域；主网格比细网格更亮一点。
func _draw_grid(origin: Vector2, horizon_y: float) -> void:
	var x := 0.0
	while x <= area_size.x:
		var p := origin + Vector2(x, horizon_y)
		var is_major := int(x / GRID_SIZE) % MAJOR_EVERY == 0
		draw_line(p, p + Vector2(0, origin.y + area_size.y - horizon_y),
			GRID_MAJOR if is_major else GRID_COLOR, 1.0)
		x += GRID_SIZE

	var y := horizon_y
	while y <= origin.y + area_size.y:
		var p2 := Vector2(origin.x, y)
		var is_major2 := int((y - origin.y) / GRID_SIZE) % MAJOR_EVERY == 0
		draw_line(p2, p2 + Vector2(area_size.x, 0),
			GRID_MAJOR if is_major2 else GRID_COLOR, 1.0)
		y += GRID_SIZE

## 中景剪影：不同地点用不同建筑语汇 + 辅色，轮廓是地点辨识的第一依据（§2.1 铁律一）。
## 每个地点都有固定 seed 的重复图案，避免每次进战斗随机变样。
func _draw_silhouette(origin: Vector2, horizon_y: float) -> void:
	match area_id:
		"suburb":
			_draw_suburb(origin, horizon_y)
		"oldtown":
			_draw_oldtown(origin, horizon_y)
		"ferry":
			_draw_ferry(origin, horizon_y)
		"farside":
			_draw_farside(origin, horizon_y)
		"mountain":
			_draw_mountain(origin, horizon_y)
		"home":
			_draw_home(origin, horizon_y)
		_:
			_draw_suburb(origin, horizon_y)

## 城郊：低矮破屋 + 枯草/栅栏剪影，开阔荒芜
func _draw_suburb(origin: Vector2, horizon_y: float) -> void:
	var huts := [0.08, 0.30, 0.62, 0.86]
	for i in huts.size():
		var x := origin.x + area_size.x * float(huts[i])
		var w := 150.0 + float(i % 3) * 40.0
		var h := 70.0 + float(i % 2) * 30.0
		draw_rect(Rect2(x, horizon_y - h, w, h), _mid, true)
		draw_rect(Rect2(x, horizon_y - h, w, h), _outline, false, 1.0)
		# 屋顶：单边斜顶
		var roof := PackedVector2Array([
			Vector2(x - 8, horizon_y - h),
			Vector2(x + w * 0.5, horizon_y - h - 34),
			Vector2(x + w + 8, horizon_y - h)])
		draw_colored_polygon(roof, _accent.darkened(0.18))
	# 枯草/栅栏：细竖线
	for i in 16:
		var gx := origin.x + 40.0 + float(i) * (area_size.x - 80.0) / 15.0
		var gh := 12.0 + float(i % 4) * 5.0
		draw_line(Vector2(gx, horizon_y), Vector2(gx + 3.0, horizon_y - gh),
			_accent, 1.0)

## 旧城：密集高低砖房 + 烟囱，拥挤破败
func _draw_oldtown(origin: Vector2, horizon_y: float) -> void:
	var widths: Array = [110.0, 170.0, 130.0, 190.0, 150.0, 120.0, 180.0]
	var heights: Array = [120.0, 180.0, 140.0, 210.0, 160.0, 130.0, 190.0]
	var x := origin.x
	for i in widths.size():
		var w: float = widths[i]
		var h: float = heights[i]
		draw_rect(Rect2(x, horizon_y - h, w, h), _mid, true)
		draw_rect(Rect2(x, horizon_y - h, w, h), _outline, false, 1.0)
		# 窗：辅色小方块
		for wy in range(3):
			for wx in range(3):
				var wpx: float = x + 14.0 + float(wx) * 40.0
				var wpy: float = horizon_y - h + 20.0 + float(wy) * 42.0
				if wpx + 12.0 < x + w:
					draw_rect(Rect2(wpx, wpy, 12.0, 16.0), _accent.darkened(0.25), true)
		# 烟囱
		if i % 2 == 0:
			draw_rect(Rect2(x + w * 0.7, horizon_y - h - 30.0, 16.0, 30.0),
				_mid.darkened(0.15), true)
		x += w + 14.0

## 渡口：水面 + 木桩/栈桥 + 船影，潮湿开阔
func _draw_ferry(origin: Vector2, horizon_y: float) -> void:
	# 水面：辅色偏暗的横带（渡口主色已是水青，这里用中景暗色铺）
	draw_rect(Rect2(origin.x, horizon_y - 70.0, area_size.x, 70.0),
		_mid.lerp(_accent, 0.3), true)
	# 木桩：高低不一的竖线
	for i in 12:
		var px := origin.x + 70.0 + float(i) * (area_size.x - 140.0) / 11.0
		var ph := 40.0 + float(i % 3) * 22.0
		draw_rect(Rect2(px, horizon_y - ph, 14.0, ph + 16.0), _accent, true)
		draw_rect(Rect2(px, horizon_y - ph, 14.0, ph + 16.0), _outline, false, 1.0)
	# 栈桥：一条横贯的木板带
	draw_rect(Rect2(origin.x, horizon_y - 34.0, area_size.x, 14.0),
		_accent.darkened(0.22), true)
	# 船影：两艘尖头小船
	for i in 2:
		var bx := origin.x + area_size.x * (0.32 + float(i) * 0.44)
		var boat := PackedVector2Array([
			Vector2(bx - 55, horizon_y - 8), Vector2(bx + 55, horizon_y - 8),
			Vector2(bx + 38, horizon_y + 12), Vector2(bx - 38, horizon_y + 12)])
		draw_colored_polygon(boat, _outline.lerp(_accent, 0.35))
	# 水波：几条亮线
	for i in 6:
		var wy := horizon_y - 55.0 + float(i) * 10.0
		draw_line(Vector2(origin.x + 30.0, wy), Vector2(origin.x + 180.0, wy),
			_horizon.darkened(0.25), 1.0)

## 对岸：冷紫废墟 + 铁皮棚 + 尖刺，敌意压抑
func _draw_farside(origin: Vector2, horizon_y: float) -> void:
	var ruins := [0.06, 0.22, 0.44, 0.68, 0.88]
	for i in ruins.size():
		var x := origin.x + area_size.x * float(ruins[i])
		var w := 130.0 + float(i % 3) * 50.0
		var h := 90.0 + float(i % 2) * 60.0
		# 残缺墙体（顶部缺口）
		draw_rect(Rect2(x, horizon_y - h, w, h), _mid, true)
		draw_rect(Rect2(x, horizon_y - h, w, h), _outline, false, 1.0)
		var notch := PackedVector2Array([
			Vector2(x + w * 0.3, horizon_y - h),
			Vector2(x + w * 0.55, horizon_y - h - 22.0),
			Vector2(x + w * 0.8, horizon_y - h)])
		draw_colored_polygon(notch, _far)
	# 尖刺/铁刺：三角
	for i in 20:
		var sx := origin.x + 30.0 + float(i) * (area_size.x - 60.0) / 19.0
		var sh := 18.0 + float(i % 4) * 7.0
		var spike := PackedVector2Array([
			Vector2(sx - 6.0, horizon_y), Vector2(sx, horizon_y - sh),
			Vector2(sx + 6.0, horizon_y)])
		draw_colored_polygon(spike, _accent.darkened(0.1))

## 山道：锯齿山峰 + 冷蓝阴影，险峻高冷
func _draw_mountain(origin: Vector2, horizon_y: float) -> void:
	var peaks := [0.05, 0.20, 0.38, 0.55, 0.72, 0.92]
	for i in peaks.size():
		var px := origin.x + area_size.x * float(peaks[i])
		var pw := 220.0 + float(i % 3) * 60.0
		var ph := 160.0 + float(i % 4) * 50.0
		var peak := PackedVector2Array([
			Vector2(px - pw * 0.5, horizon_y),
			Vector2(px, horizon_y - ph),
			Vector2(px + pw * 0.5, horizon_y)])
		draw_colored_polygon(peak, _mid)
		draw_polyline(PackedVector2Array([peak[0], peak[1], peak[2]]), _outline, 1.0)
		# 冷蓝雪线/阴影
		var shadow := PackedVector2Array([
			Vector2(px, horizon_y - ph),
			Vector2(px + pw * 0.5, horizon_y),
			Vector2(px + pw * 0.18, horizon_y)])
		draw_colored_polygon(shadow, _accent.darkened(0.2))

## 家：暖色小屋 + 灯火 + 院墙，温暖遥远
func _draw_home(origin: Vector2, horizon_y: float) -> void:
	for i in 3:
		var x := origin.x + area_size.x * (0.18 + float(i) * 0.3)
		var w := 170.0
		var h := 100.0
		draw_rect(Rect2(x, horizon_y - h, w, h), _mid, true)
		draw_rect(Rect2(x, horizon_y - h, w, h), _outline, false, 1.0)
		var roof := PackedVector2Array([
			Vector2(x - 12, horizon_y - h),
			Vector2(x + w * 0.5, horizon_y - h - 46.0),
			Vector2(x + w + 12, horizon_y - h)])
		draw_colored_polygon(roof, _accent.darkened(0.1))
		# 暖黄窗（灯火）
		draw_rect(Rect2(x + w * 0.5 - 12.0, horizon_y - h + 30.0, 24.0, 30.0),
			_accent.lightened(0.25), true)
	# 院墙
	draw_rect(Rect2(origin.x, horizon_y - 28.0, area_size.x, 28.0),
		_mid.darkened(0.12), true)

# ------------------------------------------------------------------
# M1 通用组件：其余三种风格（营地 / UI 背景 / 据点）
# ------------------------------------------------------------------

## 当前视口尺寸（320×180）。所有 style 的构图都按这个尺寸，不再写死 1280×720。
## 分辨率变更后这是唯一取值入口——新增绘制代码必须用它，禁止硬编码像素坐标。
func _vp() -> Vector2:
	var v := get_viewport_rect().size
	if v.x <= 0.0 or v.y <= 0.0:
		v = Vector2(320, 180)
	return v

## 火光渐晕贴图（生成一次后缓存）。
## 用真实径向渐变替代「叠 circle」：circle 方案无论叠多少层都会留下同心圆台阶。
var _glow_tex: ImageTexture = null

func _get_glow_texture() -> ImageTexture:
	if _glow_tex != null:
		return _glow_tex
	const SIZE := 128
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var center := Vector2(SIZE * 0.5, SIZE * 0.5)
	var maxd := SIZE * 0.5
	for py in SIZE:
		for px in SIZE:
			var d := Vector2(px + 0.5, py + 0.5).distance_to(center) / maxd
			if d >= 1.0:
				img.set_pixel(px, py, Color(1, 1, 1, 0))
				continue
			# 平滑衰减：中心暖白，外圈透明。gamma 让边缘更快消失，像真实火光的散射
			var fall := pow(1.0 - d, 2.2)
			var warmth := clampf(1.0 - d * 0.55, 0.0, 1.0)
			img.set_pixel(px, py, Color(
				1.0,
				lerpf(0.52, 0.86, warmth),
				lerpf(0.18, 0.52, warmth),
				fall * 0.55))
	_glow_tex = ImageTexture.create_from_image(img)
	return _glow_tex

## style=1 营地：夜空渐变 + 远山剪影 + 星点 + 火堆光晕（M2 的核心）
func _draw_camp_style() -> void:
	var vs := _vp()
	# 夜空：垂直渐变 #0a0c14 → #1a2030（16 条带模拟渐变，像素风更合适）
	var top := Color("#0a0c14")
	var bottom := Color("#1a2030")
	var bands := 16
	for i in bands:
		var t := float(i) / float(bands - 1)
		draw_rect(Rect2(0, vs.y * float(i) / float(bands), vs.x, vs.y / float(bands) + 1.0),
			top.lerp(bottom, t), true)
	# 星点：固定 seed，避免闪烁
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	for i in 24:
		var p := Vector2(rng.randf_range(0, vs.x), rng.randf_range(0, vs.y * 0.44))
		var a := rng.randf_range(0.25, 0.7)
		var sz := rng.randf_range(1.0, 1.5)
		draw_rect(Rect2(p, Vector2(sz, sz)), Color(0.85, 0.88, 0.95, a), true)
	# 远山剪影：一条低矮折线（像素三角连贯）
	var ridge_y := vs.y * 0.53
	var peak_y := vs.y * 0.42
	var ridge := PackedVector2Array([Vector2(0, ridge_y)])
	for i in 9:
		var x := float(i) * (vs.x / 8.0)
		var y := peak_y + sin(float(i) * 1.7) * (vs.y * 0.062)
		ridge.append(Vector2(x, y))
	ridge.append(Vector2(vs.x, ridge_y))
	draw_colored_polygon(ridge, Color("#12161f"))
	# 地面
	draw_rect(Rect2(0, ridge_y, vs.x, vs.y - ridge_y), Color("#1c1a1c"), true)
	# R4：火堆是主角——大光晕 + 三层火焰 + 柴火 + 上飘火星
	var c := Vector2(vs.x * 0.5, vs.y * 0.67)
	var t := Time.get_ticks_msec() * 0.001
	var flicker := 1.0 + sin(t * 3.0) * 0.08 + sin(t * 7.3) * 0.04
	# 光晕：用「生成的径向渐变贴图」一次性画完。
	# 之前用多层 draw_circle 叠，无论多少层都会露出同心圆条带（alpha 台阶无法消除）。
	var glow_tex := _get_glow_texture()
	if glow_tex != null:
		var gr := vs.y * 0.90 * flicker       # 贴图直径 = 视口高 ×0.9
		draw_texture_rect(glow_tex,
			Rect2(c - Vector2(gr * 0.5, gr * 0.5), Vector2(gr, gr)), false)
	# 三层火焰：外焰橙 → 中焰金 → 内焰亮黄
	var h := vs.y * 0.056 * flicker
	var w1 := vs.y * 0.019
	var w2 := vs.y * 0.0125
	var w3 := vs.y * 0.007
	var f1 := PackedVector2Array([
		c + Vector2(-w1, h * 0.1), c + Vector2(0, -h), c + Vector2(w1, h * 0.1)])
	draw_colored_polygon(f1, Color(1.0, 0.55, 0.15, 0.9))
	var f2 := PackedVector2Array([
		c + Vector2(-w2, h * 0.1), c + Vector2(0, -h * 0.7), c + Vector2(w2, h * 0.1)])
	draw_colored_polygon(f2, Color(1.0, 0.72, 0.3, 0.95))
	var f3 := PackedVector2Array([
		c + Vector2(-w3, h * 0.1), c + Vector2(0, -h * 0.42), c + Vector2(w3, h * 0.1)])
	draw_colored_polygon(f3, Color(1.0, 0.93, 0.65, 1.0))
	# 柴火
	var wood := vs.y * 0.0111
	draw_line(c + Vector2(-wood, wood * 0.27), c + Vector2(wood, wood * 0.45),
		Color(0.22, 0.15, 0.09), maxf(1.0, vs.y * 0.007))
	draw_line(c + Vector2(-wood * 0.9, wood * 0.55), c + Vector2(wood * 0.9, wood * 0.18),
		Color(0.20, 0.13, 0.08), maxf(1.0, vs.y * 0.007))
	# 火星：固定 seed 随时间抖动，向上飘的 6 个小亮点
	var spark_rng := RandomNumberGenerator.new()
	spark_rng.seed = int(t * 2.0) % 1000
	var spark_sz := maxf(1.0, vs.y * 0.0083)
	for i in 6:
		var px := c.x + spark_rng.randf_range(-wood * 0.8, wood * 0.8)
		var py := c.y - spark_rng.randf_range(h * 0.5, h * 2.25)
		draw_rect(Rect2(px, py, spark_sz, spark_sz),
			Color(1.0, 0.8, 0.4, spark_rng.randf_range(0.3, 0.9)), true)

## style=2 UI 背景：半透明暗色 + 轻微尘埃粒子（给 death/bag 面板垫底）
func _draw_ui_style() -> void:
	var vs := _vp()
	draw_rect(Rect2(0, 0, vs.x, vs.y), Color(0.043, 0.047, 0.063, 0.55), true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77123
	for i in 30:
		var p := Vector2(rng.randf_range(0, vs.x), rng.randf_range(0, vs.y))
		var sz := rng.randf_range(1.0, 1.4)
		draw_rect(Rect2(p, Vector2(sz, sz)), Color(0.7, 0.75, 0.8, rng.randf_range(0.08, 0.22)), true)

## style=3 据点：地面 + 远景建筑 + 灯光点（town）
func _draw_town_style() -> void:
	var vs := _vp()
	var base: Color = AreaTheme.derive(area_id, "near")
	var far: Color = AreaTheme.derive(area_id, "far")
	var accent: Color = AreaTheme.get_accent(area_id)
	# 水平线：原 720p 是 260/720 = 0.361
	var sky_y := vs.y * 0.361
	# 天空
	draw_rect(Rect2(0, 0, vs.x, sky_y), far, true)
	# 远景建筑剪影（固定 seed，高低错落）
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var x := 0.0
	while x < vs.x:
		var w := rng.randf_range(vs.x * 0.055, vs.x * 0.117)
		var h := rng.randf_range(vs.y * 0.111, vs.y * 0.264)
		draw_rect(Rect2(x, sky_y - h, w, h), far.darkened(0.1), true)
		# 窗灯
		if rng.randf() > 0.45:
			draw_rect(Rect2(x + w * 0.4, sky_y - h + vs.y * 0.035,
				vs.x * 0.0063, vs.y * 0.014),
				accent.lightened(0.25), true)
		x += w + vs.x * 0.0031
	# 地面
	draw_rect(Rect2(0, sky_y, vs.x, vs.y - sky_y), base.darkened(0.35), true)
	for i in 10:
		var gy := sky_y + float(i) * vs.y * 0.064
		draw_line(Vector2(0, gy), Vector2(vs.x, gy), Color(0, 0, 0, 0.12), 1.0)

## 暗角：屏幕固定层，把注意力收到中央战场
func _mount_vignette() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5      # UI(10) 之下、世界之上
	layer.name = "VignetteLayer"
	var vg := VignetteDraw.new()
	layer.add_child(vg)
	add_child(layer)

## 专门画暗角的节点（屏幕坐标，不随相机移动）
class VignetteDraw extends Control:
	# 逻辑分辨率 320×180：暗角必须按视口比例取，原 170px 会把整个画面盖黑
	const EDGE_RATIO := 0.133    # 170/1280 ≈ 0.133
	const STRENGTH := 0.62

	func _ready() -> void:
		# 显式铺满视口：anchors_preset 在部分环境下不生效，直接给尺寸更可靠
		var vs := get_viewport_rect().size
		if vs.x <= 0.0 or vs.y <= 0.0:
			vs = Vector2(320, 180)
		position = Vector2.ZERO
		size = vs
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_redraw()

	func _draw() -> void:
		var vs := get_viewport_rect().size
		if vs.x <= 0.0 or vs.y <= 0.0:
			vs = Vector2(320, 180)
		var edge := minf(vs.x, vs.y) * EDGE_RATIO
		if edge < 2.0:
			return      # 视口极小就干脆不画暗角，避免全黑
		var steps := 8
		# 上
		_v_grad(Rect2(0, 0, vs.x, edge), 1.0, 0.0, steps)
		# 下
		_v_grad(Rect2(0, vs.y - edge, vs.x, edge), 0.0, 1.0, steps)
		# 左
		_h_grad(Rect2(0, 0, edge, vs.y), 1.0, 0.0, steps)
		# 右
		_h_grad(Rect2(vs.x - edge, 0, edge, vs.y), 0.0, 1.0, steps)

	func _v_grad(rect: Rect2, a_top: float, a_bottom: float, steps: int) -> void:
		var h := rect.size.y / float(steps)
		for i in steps:
			var t := float(i) / float(steps - 1)
			var a := lerpf(a_top, a_bottom, t) * STRENGTH
			draw_rect(Rect2(rect.position + Vector2(0, h * i), Vector2(rect.size.x, h + 1.0)),
				Color(0, 0, 0, a), true)

	func _h_grad(rect: Rect2, a_left: float, a_right: float, steps: int) -> void:
		var w := rect.size.x / float(steps)
		for i in steps:
			var t := float(i) / float(steps - 1)
			var a := lerpf(a_left, a_right, t) * STRENGTH
			draw_rect(Rect2(rect.position + Vector2(w * i, 0), Vector2(w + 1.0, rect.size.y)),
				Color(0, 0, 0, a), true)
