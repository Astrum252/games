## 死亡结算面板（docs/M1-UI实现规格.md §3 / 2026-12-16 视觉重做）
##
## 视觉：暗幕 + 底部余温光晕与缓慢上飘的余烬 + 标题下琥珀细线与菱形 +
##       深色统计卡（左列为暗色小标题、右列为亮色数值）+ 底部金色提示（全部淡入后呼吸闪烁）。
## 规格约束（不变）：不显示分数 / 评级 / 离传世差多少。
## 对外接口（不变）：
##   func show_result(area_name: String, kills: int, weapons_found: int) -> void
##   signal restart_requested      ← E / Enter 触发（回营地）
##   signal shown                  ← 所有行淡入完毕
##   is_showing() / get_data() / dismiss()
extends Control

## 玩家按 E 请求重新上路（回营地，不回战斗）
signal restart_requested
## 面板显示完成（所有行淡入完毕）
signal shown

const FontUtil := preload("res://scripts/font_util.gd")

# ---- 布局（320×180 基准）----
const CARD_LEFT := 58.0
const CARD_TOP := 78.0
const CARD_RIGHT := 262.0
const CARD_BOTTOM := 136.0
const LINE_GAP := 3

# ---- 字号 ----
const FONT_TITLE := 16
const FONT_BODY := 8
const FONT_HINT := 8

# ---- 颜色 ----
const COL_TITLE := Color(0.95, 0.91, 0.84, 1.0)          # 暖白
const COL_KEY := Color(0.62, 0.55, 0.46, 1.0)            # 暗棕灰（列标题）
const COL_VALUE := Color(0.97, 0.94, 0.87, 1.0)          # 米白（数值）
const COL_HINT := Color(0.93, 0.77, 0.47, 1.0)           # 琥珀金（提示）
const COL_BODY_DEFAULT := Color(0.878, 0.902, 0.93, 1.0)
const COL_HINT_DEFAULT := Color(0.55, 0.60, 0.67, 1.0)
const COL_DIM := Color(0.020, 0.017, 0.024, 0.74)        # 近黑暗幕

# ---- 动画时序（规格 §3.3，保持不变）----
const DIM_FADE := 0.4
const T_TITLE := 0.3
const T_AREA := 0.6
const T_KILL := 0.8
const T_WEAPON := 1.0
const T_HINT := 1.3
const LINE_FADE := 0.25

# ---- 成员（全部集中声明，函数中途不新增）----
var _title: Label = null
var _area: Label = null
var _kill: Label = null
var _weapon: Label = null
var _hint: Label = null
var _area_key: Label = null
var _kill_key: Label = null
var _weapon_key: Label = null
var _dim: ColorRect = null
var _card: PanelContainer = null
var _grid: GridContainer = null
var _box: VBoxContainer = null
var _field: Field = null
var _font: Font = null
## 数据（供外部/测试读取；不含分数/评级——规格禁止）
var _data: Dictionary = {"area": "", "kills": 0, "weapons_found": 0}
## 已开始显示（E 只在这之后生效）
var _shown: bool = false
## E 已被吃掉（避免同一次按键既触发重开又触发别的）
var _accepted_input: bool = false
## 全部行淡入完毕（之后提示开始呼吸闪烁）
var _all_faded: bool = false
var _t: float = 0.0
var _tweens: Array = []

func _ready() -> void:
	add_to_group("death_panel")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_collect_nodes()
	_build_field()
	_apply_spec()
	visible = false
	_shown = false
	_accepted_input = false
	_all_faded = false
	set_process(true)

## 取节点（缺失容错，不崩）
func _collect_nodes() -> void:
	_dim = get_node_or_null("Dim") as ColorRect
	_box = get_node_or_null("VBox") as VBoxContainer
	_title = get_node_or_null("TitleLabel") as Label
	_area = get_node_or_null("Card/Grid/AreaLabel") as Label
	_kill = get_node_or_null("Card/Grid/KillLabel") as Label
	_weapon = get_node_or_null("Card/Grid/WeaponLabel") as Label
	_hint = get_node_or_null("HintLabel") as Label
	_area_key = get_node_or_null("Card/Grid/AreaKey") as Label
	_kill_key = get_node_or_null("Card/Grid/KillKey") as Label
	_weapon_key = get_node_or_null("Card/Grid/WeaponKey") as Label
	_card = get_node_or_null("Card") as PanelContainer
	_grid = get_node_or_null("Card/Grid") as GridContainer

## 氛围层（余温光晕 / 余烬 / 装饰线）挂在 Dim 之上、文字之下
func _build_field() -> void:
	if _field != null and is_instance_valid(_field):
		return
	_field = Field.new()
	_field.name = "Field"
	add_child(_field)
	move_child(_field, 1 if get_child_count() > 1 else 0)
	_field.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_field.mouse_filter = Control.MOUSE_FILTER_IGNORE

## 样式写死到节点上（场景只是骨架）
func _apply_spec() -> void:
	_font = FontUtil.get_font()
	if _box != null:
		_box.visible = false          # 旧版整块 VBox 不再使用（保留节点以兼容旧测试/工具）
	if _card != null:
		_card.offset_left = CARD_LEFT
		_card.offset_top = CARD_TOP
		_card.offset_right = CARD_RIGHT
		_card.offset_bottom = CARD_BOTTOM
		_card.add_theme_stylebox_override("panel", _card_style())
	if _grid != null:
		_grid.add_theme_constant_override("h_separation", 10)
		_grid.add_theme_constant_override("v_separation", LINE_GAP)
	if _dim != null:
		_dim.color = COL_DIM
	_style_text(_title, FONT_TITLE, COL_TITLE, HORIZONTAL_ALIGNMENT_CENTER)
	_style_text(_area, FONT_BODY, COL_VALUE, HORIZONTAL_ALIGNMENT_RIGHT)
	_style_text(_kill, FONT_BODY, COL_VALUE, HORIZONTAL_ALIGNMENT_RIGHT)
	_style_text(_weapon, FONT_BODY, COL_VALUE, HORIZONTAL_ALIGNMENT_RIGHT)
	_style_text(_area_key, FONT_BODY, COL_KEY, HORIZONTAL_ALIGNMENT_LEFT)
	_style_text(_kill_key, FONT_BODY, COL_KEY, HORIZONTAL_ALIGNMENT_LEFT)
	_style_text(_weapon_key, FONT_BODY, COL_KEY, HORIZONTAL_ALIGNMENT_LEFT)
	_style_text(_hint, FONT_HINT, COL_HINT, HORIZONTAL_ALIGNMENT_CENTER)
	for l in [_title, _area, _kill, _weapon, _area_key, _kill_key, _weapon_key]:
		if l != null:
			(l as Label).add_theme_color_override("font_shadow_color", Color(0.02, 0.015, 0.01, 0.85))
			(l as Label).add_theme_constant_override("shadow_offset_x", 1)
			(l as Label).add_theme_constant_override("shadow_offset_y", 1)
			(l as Label).add_theme_constant_override("shadow_outline_size", 0)

func _card_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.075, 0.064, 0.054, 0.80)
	sb.border_color = Color(0.84, 0.64, 0.36, 0.30)
	sb.set_border_width_all(1)
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb

## 中文字体统一走 FontUtil（规格 §七：禁止 ThemeDB.fallback_font）
func _style_text(l: Label, size: int, color: Color, align: int) -> void:
	if l == null:
		return
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

# ==================================================================
# 对外接口（规格 §3.4）
# ==================================================================
## 显示死亡结算。**不显示分数/评级/离传世差多少**（规格 §3.4）
func show_result(area_name: String, kills: int, weapons_found: int) -> void:
	_data = {
		"area": area_name if area_name != "" else "未知",
		"kills": maxi(0, kills),
		"weapons_found": maxi(0, weapons_found),
	}
	_apply_texts()
	visible = true
	_shown = true
	_accepted_input = false
	_all_faded = false
	_t = 0.0
	_play_fade_in()

## 面板是否正在显示
func is_showing() -> bool:
	return _shown

## 拿数据（测试断言用；面板本身不做任何加工）
func get_data() -> Dictionary:
	return _data.duplicate(true)

## 立即关闭（外部强制收尾用）
func dismiss() -> void:
	_kill_tweens()
	_shown = false
	_all_faded = false
	visible = false

func _apply_texts() -> void:
	if _title != null:
		_title.text = "你倒下了"
	if _area != null:
		_area.text = str(_data["area"])
	if _kill != null:
		_kill.text = "%d 人" % int(_data["kills"])
	if _weapon != null:
		_weapon.text = "%d 把武器" % int(_data["weapons_found"])
	if _area_key != null:
		_area_key.text = "走到了"
	if _kill_key != null:
		_kill_key.text = "杀死"
	if _weapon_key != null:
		_weapon_key.text = "拾得"
	if _hint != null:
		_hint.text = "[E] 重新上路"

# ==================================================================
# 逐行淡入（规格 §3.3）
# ==================================================================
func _kill_tweens() -> void:
	for tw in _tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_tweens.clear()

func _play_fade_in() -> void:
	_kill_tweens()
	# 0.0s：Dim 淡入 0.4s（黑幕渐深，不瞬间盖死战场）
	if _dim != null:
		_dim.color = Color(COL_DIM.r, COL_DIM.g, COL_DIM.b, 0.0)
		var td := create_tween()
		td.tween_property(_dim, "color:a", COL_DIM.a, DIM_FADE)
		_tweens.append(td)
	# 氛围层随黑幕一起淡入
	if _field != null:
		_field.modulate = Color(1, 1, 1, 0)
		var tf := create_tween()
		tf.tween_property(_field, "modulate:a", 1.0, DIM_FADE + 0.15)
		_tweens.append(tf)
	# 各行先归零，再按 §3.3 的时间点各自淡入
	var all_labels: Array = [_title, _area, _kill, _weapon, _area_key, _kill_key, _weapon_key, _hint, _card]
	for l in all_labels:
		if l != null:
			(l as Control).modulate = Color(1, 1, 1, 0)
	# 标题 0.3s；统计卡在 0.55s 整体浮现，三行按 0.6 / 0.8 / 1.0 依次淡入；提示 1.3s
	_fade_at(_title, T_TITLE, 0.30)
	_fade_at(_card, 0.52, 0.25)
	_fade_at(_area_key, T_AREA, LINE_FADE)
	_fade_at(_area, T_AREA, LINE_FADE)
	_fade_at(_kill_key, T_KILL, LINE_FADE)
	_fade_at(_kill, T_KILL, LINE_FADE)
	_fade_at(_weapon_key, T_WEAPON, LINE_FADE)
	_fade_at(_weapon, T_WEAPON, LINE_FADE)
	_fade_at(_hint, T_HINT, LINE_FADE)

	# 全部显示完 → shown 信号（场景被释放时 Godot 会自动断开该连接）
	var tree := get_tree()
	if tree != null:
		tree.create_timer(T_HINT + LINE_FADE + 0.02).timeout.connect(_on_all_shown)

## 单行：延时 delay 后淡入 dur 秒
func _fade_at(c: Control, delay: float, dur: float = LINE_FADE) -> void:
	if c == null:
		return
	var t := create_tween()
	t.tween_interval(delay)
	t.tween_property(c, "modulate:a", 1.0, dur)
	_tweens.append(t)

func _on_all_shown() -> void:
	if not is_inside_tree() or not _shown:
		return
	_all_faded = true
	shown.emit()

func _process(delta: float) -> void:
	if not _shown:
		return
	_t += delta
	if _field != null:
		_field.t += delta
		_field.queue_redraw()
	# 全部淡入后，底部提示呼吸闪烁（[E] 重新上路）
	if _all_faded and _hint != null:
		_hint.modulate.a = 0.68 + 0.32 * (0.5 + 0.5 * sin(_t * 3.2))

# ==================================================================
# 输入：E / Enter → 重新上路（回营地，规格 §3.1「一个按键：E 继续」）
# ==================================================================
func _input(event: InputEvent) -> void:
	if not _shown or _accepted_input:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode != KEY_E and k.keycode != KEY_ENTER:
		return
	_accepted_input = true
	_shown = false
	_all_faded = false
	_kill_tweens()
	visible = false
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()   # 避免同一次 E 触发 battle._unhandled_input
	restart_requested.emit()


# ==================================================================
# 氛围层：底部余温光晕、缓慢上飘的余烬、标题下的琥珀细线与菱形、四角压暗
# ==================================================================
class Field extends Control:
	const W := 320.0
	const H := 180.0
	var t := 0.0
	var _glow: ImageTexture = null
	var _embers: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_glow = _make_glow()
		var rng := RandomNumberGenerator.new()
		rng.seed = 20261216
		for i in 18:
			_embers.append({
				"x": rng.randf_range(26.0, W - 26.0),
				"ph": rng.randf_range(0.0, 1.0),
				"sp": rng.randf_range(0.030, 0.070),
				"sy": rng.randf_range(22.0, 64.0),
				"sz": 1.0 if rng.randf() < 0.72 else 2.0,
				"sw": rng.randf_range(3.0, 9.0),
			})

	func _make_glow() -> ImageTexture:
		const S := 64
		var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
		var c := Vector2(S * 0.5, S * 0.5)
		for y in S:
			for x in S:
				var d := Vector2(x + 0.5, y + 0.5).distance_to(c) / (S * 0.5)
				if d >= 1.0:
					img.set_pixel(x, y, Color(1, 1, 1, 0))
				else:
					img.set_pixel(x, y, Color(1, 1, 1, pow(1.0 - d, 2.2)))
		return ImageTexture.create_from_image(img)

	func _draw() -> void:
		# 底部余温光晕（径向渐变一次画完，无同心圆条带）
		if _glow != null:
			draw_texture_rect(_glow, Rect2(W * 0.5 - 140.0, H - 92.0, 280.0, 160.0), false,
				Color(1.0, 0.46, 0.15, 0.30))
			draw_texture_rect(_glow, Rect2(W * 0.5 - 80.0, H - 52.0, 160.0, 88.0), false,
				Color(1.0, 0.62, 0.26, 0.16))
		# 缓慢上飘的余烬（真实感来自不规则相位与横向摆动）
		for e in _embers:
			var ph := fmod(t * float(e["sp"]) + float(e["ph"]), 1.0)
			var yy := H - ph * float(e["sy"])
			var xx := float(e["x"]) + sin(ph * 9.0 + float(e["ph"]) * 20.0) * float(e["sw"])
			var a := (1.0 - ph) * 0.45 * minf(1.0, ph * 6.0)
			draw_rect(Rect2(xx, yy, float(e["sz"]), float(e["sz"])), Color(1.0, 0.68, 0.34, a), true)
		# 标题下的装饰线 + 中央菱形
		var cy := 69.5
		var col := Color(0.88, 0.68, 0.40, 0.50)
		draw_rect(Rect2(W * 0.5 - 68.0, cy, 54.0, 1.0), col, true)
		draw_rect(Rect2(W * 0.5 + 14.0, cy, 54.0, 1.0), col, true)
		draw_rect(Rect2(W * 0.5 - 74.0, cy, 2.0, 1.0), Color(0.88, 0.68, 0.40, 0.28), true)
		draw_rect(Rect2(W * 0.5 + 72.0, cy, 2.0, 1.0), Color(0.88, 0.68, 0.40, 0.28), true)
		var d := 3.2
		var cyc := cy + 0.5
		draw_colored_polygon(PackedVector2Array([
			Vector2(W * 0.5, cyc - d), Vector2(W * 0.5 + d, cyc),
			Vector2(W * 0.5, cyc + d), Vector2(W * 0.5 - d, cyc)]),
			Color(0.94, 0.76, 0.46, 0.9))
		# 四角压暗（用小柔光贴图在角上叠一层暗，让视线收到中间）
		if _glow != null:
			for corner in [Vector2(0, 0), Vector2(W, 0), Vector2(0, H), Vector2(W, H)]:
				draw_texture_rect(_glow, Rect2(corner.x - 90.0, corner.y - 90.0, 180.0, 180.0),
					false, Color(0.0, 0.0, 0.005, 0.62))
