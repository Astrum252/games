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

const BG_COLOR := Color(0.043, 0.047, 0.063, 1.0)   # 未知地点回退色（保持旧战场基调）
const GRID_COLOR := Color(0.065, 0.085, 0.11, 0.75)
const GRID_MAJOR := Color(0.085, 0.11, 0.14, 0.9)
const GRID_SIZE := 64.0
const MAJOR_EVERY := 4

## 战场范围（略大于视口，相机移动时也不会露底）
@export var area_size := Vector2(1600, 1000)

## 当前地点 id（由 battle.gd 在 _ready 里注入；未知 id 回退 suburb 色板）
var area_id: String = "suburb"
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
	_mount_vignette()
	queue_redraw()

## 供 battle.gd / 外部在入树前后设置地点（入树前 set 也能生效）
func set_area(id: String) -> void:
	area_id = id
	_apply_theme()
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
	var half := area_size * 0.5
	var origin := Vector2(640, 360) - half
	# 地平线略高于画面中线（美术规划书 §3.4 示例 0.55）
	var horizon_y := origin.y + area_size.y * 0.45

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
	const EDGE := 170.0
	const STRENGTH := 0.62

	func _ready() -> void:
		# 显式铺满视口：anchors_preset 在部分环境下不生效，直接给尺寸更可靠
		var vs := get_viewport_rect().size
		if vs.x <= 0.0 or vs.y <= 0.0:
			vs = Vector2(1280, 720)
		position = Vector2.ZERO
		size = vs
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_redraw()

	func _draw() -> void:
		var vs := get_viewport_rect().size
		if vs.x <= 0.0 or vs.y <= 0.0:
			vs = Vector2(1280, 720)
		var steps := 12
		# 上
		_v_grad(Rect2(0, 0, vs.x, EDGE), 1.0, 0.0, steps)
		# 下
		_v_grad(Rect2(0, vs.y - EDGE, vs.x, EDGE), 0.0, 1.0, steps)
		# 左
		_h_grad(Rect2(0, 0, EDGE, vs.y), 1.0, 0.0, steps)
		# 右
		_h_grad(Rect2(vs.x - EDGE, 0, EDGE, vs.y), 0.0, 1.0, steps)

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
