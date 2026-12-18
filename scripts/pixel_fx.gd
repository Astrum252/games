## 像素风战斗特效（纯表现层，不改任何判定/数值）
## 用法（在 _draw 内调用）：
##   PixelFx.draw_slash(self, center, facing, radius, half_arc, progress, charged)
##   PixelFx.draw_hit_star(self, at, t, big)
##   PixelFx.draw_block_spark(self, at, t, perfect)
##   PixelFx.draw_death_puff(self, at, t)
## 设计：用一格格像素方块拼出弧线光刃、星形命中闪光、格挡火花、死亡烟尘，
## 与 32×32 像素角色统一风格；全部用 draw_rect，位置随传入的 CharacterBody2D 局部坐标。
## 颜色语义沿用项目铁律：青 #66fcf1 只属于玩家，橙 #ff9f40 可格挡，紫 #d940f2 须闪避，
## 暖金 #ffd88a 用于命中星闪，白 #ffffff 用于格挡火花。
extends RefCounted

const COL_PLAYER := Color(0.4, 0.988, 0.945, 1.0)
const COL_PLAYER_HI := Color(0.86, 1.0, 0.99, 1.0)
const COL_HIT_GOLD := Color(1.0, 0.86, 0.5, 1.0)
const COL_HIT_WHITE := Color(1.0, 1.0, 0.97, 1.0)
const COL_SPARK_WHITE := Color(0.95, 0.98, 1.0, 1.0)
const COL_SPARK_PERFECT := Color(1.0, 0.88, 0.45, 1.0)
const COL_DUST := Color(0.72, 0.68, 0.62, 1.0)

## 像素化弧形光刃：沿 facing 方向铺一段圆弧，由断续的亮色像素段组成。
## progress 0→1 表示特效从蓄势到消散；charged 为真时更粗更亮（蓄力重击）。
static func draw_slash(ci: CanvasItem, center: Vector2, facing: Vector2, radius: float,
		half_arc: float, progress: float, charged: bool = false):
	if ci == null or radius <= 0.0:
		return
	var p := clampf(progress, 0.0, 1.0)
	var base := facing.angle() if facing.length_squared() > 0.0001 else 0.0
	# 随进度：弧线从起始角扫到终点（扫过约 2×half_arc），宽半径略向外扩
	var sweep := clampf(1.0 - p * 0.4, 0.0, 1.0)
	var start_a := base - half_arc * sweep
	var span := half_arc * 2.0 * sweep
	var steps := 15 if charged else 11
	var alpha := (1.0 - p) * (0.95 if charged else 0.85)
	var thick := 3.0 if charged else 2.0
	for i in steps:
		var t := float(i) / float(steps - 1)
		var a := start_a + span * t
		# 中段更亮、两端渐隐
		var edge := 1.0 - absf(t - 0.5) * 1.5
		var sz := (3.0 if charged else 2.0) * (0.65 + 0.35 * edge)
		var rr := radius * (0.78 + 0.22 * edge * (1.0 - p * 0.3))
		var at := center + Vector2(cos(a), sin(a)) * rr
		# 主光带（像素方块，中心对齐：-sz/2 取整）
		var col := COL_PLAYER_HI if (charged or edge > 0.72) else COL_PLAYER
		col.a = alpha * (0.55 + 0.45 * edge)
		ci.draw_rect(Rect2(Vector2(round(at.x - sz * 0.5), round(at.y - sz * 0.5)), Vector2(sz, sz)), col, true)
		# 拖尾：稍小的偏白像素，落后 0.06rad
		if i % 2 == 0:
			var a2 := a - 0.07
			var at2 := center + Vector2(cos(a2), sin(a2)) * (rr - thick * 1.3)
			ci.draw_rect(Rect2(Vector2(round(at2.x), round(at2.y)), Vector2(1.0, 1.0)),
				Color(0.9, 1.0, 0.98, alpha * 0.55), true)
	# 起手位置的短促十字星（亮帧）
	if charged and p < 0.35:
		var tip := center + facing.normalized() * (radius * 1.05)
		_hit_star(ci, tip, p / 0.35, 6.0, COL_PLAYER_HI)

## 命中星闪：在受击位置叠一颗像素十字星，随 t 0→1 扩散淡出
static func draw_hit_star(ci: CanvasItem, at: Vector2, t: float, big: bool = false):
	if ci == null:
		return
	_hit_star(ci, at, t, 9.0 if big else 6.0, COL_HIT_GOLD)

static func _hit_star(ci: CanvasItem, at: Vector2, t: float, max_r: float, col: Color):
	var p := clampf(t, 0.0, 1.0)
	var a := 1.0 - p
	var r := max_r * (0.35 + 0.65 * p)
	var cx: float = roundf(at.x)
	var cy: float = roundf(at.y)
	# 横向与纵向的像素臂（中心亮白 → 外端金黄）
	for i in int(r) + 1:
		var k := float(i) / maxf(1.0, r)
		var c := COL_HIT_WHITE.lerp(col, k)
		c.a = a * (1.0 - k * 0.55)
		var sz := 2.0 if i <= 1 else 1.0
		ci.draw_rect(Rect2(cx - sz * 0.5, cy - i, sz, sz), c, true)
		ci.draw_rect(Rect2(cx - sz * 0.5, cy + i, sz, sz), c, true)
		ci.draw_rect(Rect2(cx - i, cy - sz * 0.5, sz, sz), c, true)
		ci.draw_rect(Rect2(cx + i, cy - sz * 0.5, sz, sz), c, true)
	# 四个斜角小像素点（星芒）
	var d := int(r * 0.6)
	if d > 0:
		var c2 := col
		c2.a = a * 0.75
		for off in [Vector2(d, d), Vector2(-d, d), Vector2(d, -d), Vector2(-d, -d)]:
			ci.draw_rect(Rect2(cx + off.x, cy + off.y, 1.0, 1.0), c2, true)

## 格挡火花：在防御接触点向四周迸出短像素线 + 中心亮斑
static func draw_block_spark(ci: CanvasItem, at: Vector2, t: float, perfect: bool = false, facing: Vector2 = Vector2.RIGHT):
	if ci == null:
		return
	var p := clampf(t, 0.0, 1.0)
	var a := 1.0 - p
	var col := COL_SPARK_PERFECT if perfect else COL_SPARK_WHITE
	# 中心十字亮斑（前 40% 时间最亮）
	if p < 0.55:
		var r := 4.0 * (1.0 - p * 1.4)
		for i in range(-int(r), int(r) + 1):
			ci.draw_rect(Rect2(round(at.x) + i, round(at.y) - 1, 1.0, 3.0), Color(1, 1, 1, a), true)
			ci.draw_rect(Rect2(round(at.x) - 1, round(at.y) + i, 3.0, 1.0), Color(1, 1, 1, a), true)
	# 迸射的像素火花：沿 facing 反向半圆散开
	var base := (facing.angle() if facing.length_squared() > 0.001 else PI)
	var rays := 9 if perfect else 6
	for i in rays:
		var ang := base + (-0.9 + 1.8 * float(i) / float(max(1, rays - 1)))
		var dist := 4.0 + 12.0 * p * (0.7 + 0.3 * float(i % 2))
		var pt := at + Vector2(cos(ang), sin(ang)) * dist
		var c := col
		c.a = a
		ci.draw_rect(Rect2(round(pt.x), round(pt.y), 2.0, 2.0), c, true)
		# 拖尾短线（沿径向向后 2px）
		var tail := pt - Vector2(cos(ang), sin(ang)) * 2.0
		var c2 := col
		c2.a = a * 0.55
		ci.draw_rect(Rect2(round(tail.x), round(tail.y), 1.0, 1.0), c2, true)

## 死亡烟尘：被击倒的敌人处冒出一团向上飘散的像素尘 + 几片碎块
static func draw_death_puff(ci: CanvasItem, at: Vector2, t: float):
	if ci == null:
		return
	var p := clampf(t, 0.0, 1.0)
	var a := 1.0 - p
	# 尘团：5 个由小到大的像素块向外上方扩散
	for i in 7:
		var ang := -PI * 0.5 + (float(i) - 3.0) * 0.38
		var dist := (6.0 + float((i * 5) % 4) * 2.0) * (0.3 + 0.7 * p)
		var pt := at + Vector2(cos(ang) * dist * 0.8, sin(ang) * dist * 0.55 - p * 7.0)
		var sz := 2.0 + float(i % 2)
		var c := COL_DUST
		c.a = a * 0.75
		ci.draw_rect(Rect2(round(pt.x), round(pt.y), sz, sz), c, true)
	# 碎块：暖红/橙小方点（敌人死亡颜色）
	for i in 5:
		var ang2 := TAU * float(i) / 5.0 + 0.5
		var pt2 := at + Vector2(cos(ang2), sin(ang2) * 0.6 - 0.3) * (8.0 + 14.0 * p)
		var c2 := Color(1.0, 0.55 + 0.25 * float(i % 2), 0.3, a)
		ci.draw_rect(Rect2(round(pt2.x), round(pt2.y), 2.0, 2.0), c2, true)
