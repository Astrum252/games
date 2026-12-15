## 场景元素基类：多边形占位 + 文字标注（设计书 §2.7）
## 形状语义：方=掩体 三角=陷阱 圆=交互 菱=功能 六边=动态 细长=连接
extends Node2D

const FontUtil := preload("res://scripts/font_util.gd")
const Palette := preload("res://scripts/area_palette.gd")

const COL_SOLID := Color(0.33, 0.40, 0.48, 1.0)
const COL_LOW := Color(0.40, 0.47, 0.55, 1.0)
const COL_CRACK := Color(0.45, 0.42, 0.40, 1.0)
const COL_SPIKE := Color(0.85, 0.22, 0.25, 1.0)
const COL_SPIKE_DIM := Color(0.45, 0.16, 0.20, 1.0)
const COL_CIRCLE := Color(0.95, 0.78, 0.30, 1.0)
const COL_DIAMOND := Color(0.48, 0.35, 0.85, 1.0)
const COL_HEX := Color(0.95, 0.55, 0.20, 1.0)
const COL_SLAB := Color(0.62, 0.66, 0.72, 1.0)

## 平顶六边形：高 / 宽 = √3/2 ≈ 0.866（被下方 hexagon_points / hex_fit_radius 使用）
const HEX_HEIGHT_RATIO := 0.8660254037844386

## 标签字号：逻辑分辨率 320×180 下 11px 会糊成一团。
## 但也不能太小——元素本体只有 8~13px，标签必须比它小一号才不像主角。
const LABEL_SIZE := 6

## 统一描边色（美术方案 §1.1：轮廓是像素辨识度的 80% 来源）
const OUTLINE_COLOR := Color(0.06, 0.06, 0.08, 0.92)

var label_text := ""
var label_alpha := 1.0
var in_combat := false
var label_offset := Vector2(0, 9)
## 地点 id：由 battle.gd 布置时注入，用于取地点色板（美术方案 §1.5）
var area_id := ""
## 地面投影（美术方案 §1.3：让物体"站在地上"而不是浮着）
var draw_shadow := true
## 场景架构重构 §五：Sprite2D 底图（有图用图，无图回退 _draw）
var _prop_sprite: Sprite2D = null
var _use_prop_texture := false

## 给元素加载底图（贴图缺失时静默回退到子类 _draw，不会崩）
## 贴图按 size 拉伸：素材是通用占位图，尺寸按逻辑分辨率重新导出过，
## 但不同 kind 的 size 仍不同，靠 scale 对齐才不会出现"外观与碰撞错位"。
func _load_prop_texture(rel_path: String, target: Vector2 = Vector2.ZERO) -> void:
	_prop_sprite = get_node_or_null("Sprite") as Sprite2D
	if _prop_sprite == null:
		return
	var path := "res://assets/sprites/props/" + rel_path + ".png"
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			_prop_sprite.texture = tex
			# 像素画：保持硬边采样，不做双线性模糊
			_prop_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			# 按目标尺寸拉伸（target 为 0 表示用贴图原生尺寸）
			var ts := tex.get_size()
			if target.x > 0.0 and target.y > 0.0 and ts.x > 0.0 and ts.y > 0.0:
				_prop_sprite.scale = Vector2(target.x / ts.x, target.y / ts.y)
			else:
				_prop_sprite.scale = Vector2.ONE
			_prop_sprite.visible = true
			_use_prop_texture = true
			return
	_prop_sprite.visible = false
	_use_prop_texture = false

## 战斗中标签完全隐藏（原为淡到 30%，但在 320×180 下即使 30% 也很吵：
## 6 号字放大 4 倍 = 屏幕上 24px，比元素本体还醒目，喧宾夺主）。
## 陷阱等危险元素保留显示——玩家需要知道哪里会受伤。
func set_combat(active: bool) -> void:
	in_combat = active
	label_alpha = 0.0 if (active and not is_danger()) else 1.0
	queue_redraw()

## 危险元素：标注常显。陷阱覆盖为 true
func is_danger() -> bool:
	return false

## 地点色板派生：仅用于"中性元素"（掩体/墙体/桥板）。
## 战斗信号色（红=危险 / 橙=可格挡 / 紫=须闪避 / 青=玩家）绝对不参与派生，
## 见 area_theme.gd 的 BATTLE_SIGNALS 注释（美术规划书 §3.5 §6.4）。
func themed(neutral: Color) -> Color:
	if area_id == "":
		return neutral
	var accent: Color = Palette.get_palette(area_id).get("accent", neutral)
	return neutral.lerp(accent, 0.35)

## 地面投影（美术规划书 §3.3 A3）：脚下画软椭圆，让物体"站在地上"。
## 投影不加轮廓、不用地点色，始终是半透明黑。
func _draw_ground_shadow(ci: CanvasItem, center: Vector2, half_w: float, half_h: float) -> void:
	if not draw_shadow or ci == null:
		return
	var pts := PackedVector2Array()
	for i in 12:
		var a := TAU * float(i) / 12.0
		pts.append(center + Vector2(cos(a) * half_w, sin(a) * half_h))
	ci.draw_colored_polygon(pts, Color(0, 0, 0, 0.28))

## 明暗三阶辅助（美术规划书 §3.2 A2）：给矩形加顶部亮线 + 底部暗线 + 1px 轮廓（A1）。
## 只用于环境/掩体，角色用各自的本体绘制。
func _draw_shaded_rect(ci: CanvasItem, r: Rect2, base: Color, outline: Color) -> void:
	if ci == null:
		return
	ci.draw_rect(r, base, true)
	var band_h := maxf(2.0, minf(4.0, r.size.y * 0.18))
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x, band_h)), base.lightened(0.22), true)
	ci.draw_rect(Rect2(r.position + Vector2(0, r.size.y - band_h),
		Vector2(r.size.x, band_h)), base.darkened(0.35), true)
	ci.draw_rect(r, outline, false, 1.0)

# ------------------------------------------------------------------
# 形状绘制辅助（设计书 §2.7：六边=动态/周期，细长条=连接/可破坏）
#
# 注意 Godot 的限制：draw_* 只能在 _draw() 内调用，因此这里都是"普通函数"，
# 且统一接受一个 CanvasItem 参数，由子类在自己的 _draw() 里调用，例如：
#     draw_hexagon(self, Vector2.ZERO, 16.0, fill, COL_HEX, 2.0)
# 这样绘图指令仍然落在子类 _draw() 的绘制周期内，不会报 "Can't draw during ..."。
# ------------------------------------------------------------------

## 平顶正六边形顶点（角度从 0 起 → 上下两边水平）
## 半径 r 时：宽 = 2r，高 = 2r × √3/2 ≈ 1.732r
static func hexagon_points(center: Vector2, radius: float, rot := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var a: float = rot + TAU * float(i) / 6.0
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts

## 反算半径：给一个盒子，求能完整塞进去的正六边形半径（保持 √3/2 高宽比）
static func hex_fit_radius(box: Vector2) -> float:
	return minf(box.x * 0.5, box.y * 0.5 / HEX_HEIGHT_RATIO)

## 正六边形外接盒尺寸 (宽, 高)，供碰撞体 / 测试比对用
static func hex_bounds(radius: float) -> Vector2:
	return Vector2(radius * 2.0, radius * 2.0 * HEX_HEIGHT_RATIO)

## 填充 + 描边一个正六边形。fill.a == 0 不填，outline_width <= 0 不描边。
static func draw_hexagon(ci: CanvasItem, center: Vector2, radius: float,
		fill: Color, outline: Color, outline_width := 1.0, rot := 0.0) -> void:
	if ci == null or radius <= 0.0:
		return
	var pts := hexagon_points(center, radius, rot)
	if fill.a > 0.0:
		ci.draw_colored_polygon(pts, fill)
	if outline_width > 0.0 and outline.a > 0.0:
		var loop := pts.duplicate()
		loop.append(pts[0])
		ci.draw_polyline(loop, outline, outline_width, true)

## 细长条（板 / 桥 / 墙）：矩形主体 + 两端端头线，视觉上像"一块板"而非普通方块
## 端头宽度按短边自适应，竖条和横条都成立（由 rect 长宽比自动判定朝向）
static func draw_slab(ci: CanvasItem, rect: Rect2, fill: Color, outline: Color,
		outline_width := 1.5) -> void:
	if ci == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var horizontal: bool = rect.size.x >= rect.size.y
	var cap: float = minf(minf(rect.size.x, rect.size.y) * 0.5, 7.0)
	if fill.a > 0.0:
		ci.draw_rect(rect, fill, true)
	if outline_width > 0.0 and outline.a > 0.0:
		ci.draw_rect(rect, outline, false, outline_width)
	# 端头：两端各一道短线，强化"板"的读法（不依赖颜色）
	var inner := Color(outline.r, outline.g, outline.b, 0.55)
	if horizontal:
		ci.draw_line(Vector2(rect.position.x + cap, rect.position.y),
			Vector2(rect.position.x + cap, rect.end.y), inner, 1.0)
		ci.draw_line(Vector2(rect.end.x - cap, rect.position.y),
			Vector2(rect.end.x - cap, rect.end.y), inner, 1.0)
	else:
		ci.draw_line(Vector2(rect.position.x, rect.position.y + cap),
			Vector2(rect.end.x, rect.position.y + cap), inner, 1.0)
		ci.draw_line(Vector2(rect.position.x, rect.end.y - cap),
			Vector2(rect.end.x, rect.end.y - cap), inner, 1.0)
	# 中间一道细缝：细长条本身就是"连接件"，有接缝更像构件
	if horizontal:
		ci.draw_line(Vector2(rect.position.x + cap + 2.0, rect.get_center().y),
			Vector2(rect.end.x - cap - 2.0, rect.get_center().y), inner, 1.0)
	else:
		ci.draw_line(Vector2(rect.get_center().x, rect.position.y + cap + 2.0),
			Vector2(rect.get_center().x, rect.end.y - cap - 2.0), inner, 1.0)

func _draw_label(_pos_hint := Vector2.ZERO) -> void:
	if label_text == "":
		return
	var font := FontUtil.get_font()
	if font == null:
		return
	var pos := label_offset if label_offset != Vector2(0, 9) else _pos_hint
	var w := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
	var at := pos - Vector2(w * 0.5, 0.0)
	var outline := Color(0.02, 0.02, 0.03, 0.92 * label_alpha)
	var fill := Color(0.95, 0.97, 1.0, label_alpha)
	# 1px 四向描边，保证任何背景下可读
	for off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(font, at + off, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, outline)
	draw_string(font, at, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, fill)
