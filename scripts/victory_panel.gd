## 战斗胜利结算（2026-12-16 视觉重做）
## 与死亡结算面板同一套视觉语言：暗幕 + 底部余温光晕与上飘余烬 + 标题琥珀细线菱形 +
## 深色统计卡（暗色列标题 / 亮色数值）+ 底部呼吸提示。
## 数据由 battle.gd 传入：结算类型（关卡完成 / 遭遇清除）、目标、击杀、材料、用时、继续键提示。
## 这是纯视觉节点：不处理输入（E 仍由 battle._unhandled_input 推进流程）。
extends Control

const FontUtil := preload("res://scripts/font_util.gd")

const CARD_LEFT := 58.0
const CARD_TOP := 74.0
const CARD_RIGHT := 262.0
const CARD_BOTTOM := 150.0

const FONT_TITLE := 16
const FONT_BODY := 8

const COL_TITLE := Color(0.96, 0.93, 0.82, 1.0)          # 暖金白
const COL_KEY := Color(0.62, 0.55, 0.46, 1.0)
const COL_VALUE := Color(0.97, 0.94, 0.87, 1.0)
const COL_HINT := Color(0.93, 0.77, 0.47, 1.0)
const COL_DIM := Color(0.020, 0.017, 0.024, 0.54)
const COL_GOLD := Color(0.95, 0.78, 0.42, 1.0)

const FADE := 0.35
const T_HINT := 1.25

var _title: Label = null
var _card: PanelContainer = null
var _grid: GridContainer = null
var _dim: ColorRect = null
var _hint: Label = null
var _field: Field = null
var _font: Font = null
var _rows: Array = []            # [{key_label, value_label}]
var _data: Dictionary = {}
var _shown: bool = false
var _all_faded: bool = false
var _t: float = 0.0
var _tweens: Array = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_collect()
	_font = FontUtil.get_font()
	_build_rows()
	_style()
	visible = false
	set_process(true)

func _collect() -> void:
	_dim = get_node_or_null("Dim") as ColorRect
	_title = get_node_or_null("TitleLabel") as Label
	_card = get_node_or_null("Card") as PanelContainer
	_grid = get_node_or_null("Card/Grid") as GridContainer
	_hint = get_node_or_null("HintLabel") as Label

## 固定五行：目标 / 击杀 / 材料 / 用时 / 下一站说明（最后一行由数据决定）
func _build_rows() -> void:
	if _grid == null:
		return
	_rows.clear()
	for i in MAX_ROWS:
		var k := Label.new()
		k.name = "Row%dKey" % i
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_grid.add_child(k)
		var v := Label.new()
		v.name = "Row%dVal" % i
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_grid.add_child(v)
		_rows.append({"key": k, "value": v})

func _style() -> void:
	if _dim != null:
		_dim.color = COL_DIM
	# 卡片高度按实际行数伸缩（4 行或 5 行都紧凑贴合，不留空行）
	if _card != null:
		var row_count := _rows.size()
		var only := 0
		for r in _rows:
			if str((r["key"] as Label).text) != "":
				only += 1
		var n := maxi(1, only)
		_card.offset_left = CARD_LEFT
		_card.offset_top = CARD_TOP
		_card.offset_right = CARD_RIGHT
		_card.offset_bottom = CARD_TOP + 14.0 + float(n) * 10.0 + 4.0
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
		sb.content_margin_top = 4.0
		sb.content_margin_bottom = 4.0
		_card.add_theme_stylebox_override("panel", sb)
	if _grid != null:
		_grid.columns = 2
		_grid.add_theme_constant_override("h_separation", 10)
		_grid.add_theme_constant_override("v_separation", 3)
	_style_text(_title, FONT_TITLE, COL_TITLE, HORIZONTAL_ALIGNMENT_CENTER)
	_style_text(_hint, FONT_BODY, COL_HINT, HORIZONTAL_ALIGNMENT_CENTER)
	for r in _rows:
		_style_text(r["key"], FONT_BODY, COL_KEY, HORIZONTAL_ALIGNMENT_LEFT)
		_style_text(r["value"], FONT_BODY, COL_VALUE, HORIZONTAL_ALIGNMENT_RIGHT)
		(r["key"] as Label).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(r["value"] as Label).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for l in [r["key"], r["value"]]:
			(l as Label).add_theme_color_override("font_shadow_color", Color(0.02, 0.015, 0.01, 0.85))
			(l as Label).add_theme_constant_override("shadow_offset_x", 1)
			(l as Label).add_theme_constant_override("shadow_offset_y", 1)
	if _title != null:
		_title.add_theme_color_override("font_shadow_color", Color(0.02, 0.015, 0.01, 0.85))
		_title.add_theme_constant_override("shadow_offset_x", 1)
		_title.add_theme_constant_override("shadow_offset_y", 1)
	# 氛围层
	if _field == null:
		_field = Field.new()
		_field.name = "Field"
		add_child(_field)
		move_child(_field, 1 if get_child_count() > 1 else 0)
		_field.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_field.mouse_filter = Control.MOUSE_FILTER_IGNORE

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
# 对外接口
# ==================================================================
## title：主标题（"遭遇清除" / "关卡完成"）；rows：[[列标题, 数值], ...]；
## hint：底部提示（"[E] 继续前进" 等）。调用即开始淡入。
func show_result(title: String, rows: Array, hint: String) -> void:
	_data = {"title": title, "rows": rows.duplicate(true), "hint": hint}
	if _title != null:
		_title.text = title
	_ensure_rows(rows.size())
	for i in _rows.size():
		var k: Label = _rows[i]["key"]
		var v: Label = _rows[i]["value"]
		if i < rows.size():
			k.text = str((rows[i] as Array)[0])
			v.text = str((rows[i] as Array)[1])
			k.visible = true
			v.visible = true
		else:
			k.text = ""
			v.text = ""
			# 未使用的行槽必须隐藏：GridContainer 会把空 Label 仍算进行高，
			# 导致 4 行数据也按 7 行高度排版、把提示挤出画面
			k.visible = false
			v.visible = false
	if _hint != null:
		_hint.text = hint
	# 行数定了之后才定卡片高度 → 提示位置也要跟着卡片底部走
	_fit_card_and_hint()
	visible = true
	_shown = true
	_all_faded = false
	_t = 0.0
	_play_fade_in()

## 保证网格里有足够的行槽（固定建 5 个不够放「下一站 + 祝福」时动态补）
var MAX_ROWS := 7
func _ensure_rows(need: int) -> void:
	if _grid == null:
		return
	while _rows.size() < need:
		var i := _rows.size()
		var k := Label.new()
		k.name = "Row%dKey" % i
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_grid.add_child(k)
		var v := Label.new()
		v.name = "Row%dVal" % i
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_grid.add_child(v)
		_rows.append({"key": k, "value": v})
		_style_text(k, FONT_BODY, COL_KEY, HORIZONTAL_ALIGNMENT_LEFT)
		_style_text(v, FONT_BODY, COL_VALUE, HORIZONTAL_ALIGNMENT_RIGHT)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for l in [k, v]:
			(l as Label).add_theme_color_override("font_shadow_color", Color(0.02, 0.015, 0.01, 0.85))
			(l as Label).add_theme_constant_override("shadow_offset_x", 1)
			(l as Label).add_theme_constant_override("shadow_offset_y", 1)

## 按实际填充的行数决定卡片高度，并把提示放到卡片下方 8px
func _fit_card_and_hint() -> void:
	var only := 0
	for r in _rows:
		if str((r["key"] as Label).text) != "":
			only += 1
	var n := maxi(1, only)
	# 行高由 FontUtil 在 8px 下的实际行高决定（不同系统字体行高不同，写死 11 会不够）
	var line_h := 11.0
	if _font != null:
		line_h = maxf(11.0, ceilf(_font.get_height(8)))
	# 6 行以上（含下一站+祝福）收紧行距并把卡片上移一点，保证卡片+提示都在 180 内
	var compact := n >= 6
	var sep := 1 if compact else 3
	var top := CARD_TOP
	if _grid != null:
		_grid.add_theme_constant_override("v_separation", sep)
	var bottom := top + 8.0 + float(n) * (line_h + 1.0) + 2.0
	if _card != null:
		# PanelContainer 的实际高度不会小于内容最小高度（字体行高 + 边距），取二者较大值
		var min_h: float = (_card as Control).get_combined_minimum_size().y
		bottom = maxf(bottom, top + min_h + 1.0)
		bottom = minf(bottom, 160.0)
		_card.offset_top = top
		_card.offset_bottom = bottom
	if _hint != null:
		_hint.offset_top = bottom + 1.0
		_hint.offset_bottom = bottom + 1.0 + 12.0

func is_showing() -> bool:
	return _shown

func get_data() -> Dictionary:
	return _data.duplicate(true)

func dismiss() -> void:
	_kill_tweens()
	_shown = false
	_all_faded = false
	visible = false

# ==================================================================
# 淡入
# ==================================================================
func _kill_tweens() -> void:
	for tw in _tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_tweens.clear()

func _play_fade_in() -> void:
	_kill_tweens()
	if _dim != null:
		_dim.color = Color(COL_DIM.r, COL_DIM.g, COL_DIM.b, 0.0)
		var td := create_tween()
		td.tween_property(_dim, "color:a", COL_DIM.a, FADE + 0.05)
		_tweens.append(td)
	if _field != null:
		_field.modulate = Color(1, 1, 1, 0)
		var tf := create_tween()
		tf.tween_property(_field, "modulate:a", 1.0, FADE + 0.15)
		_tweens.append(tf)
	for c in [_title, _card, _hint]:
		if c != null:
			(c as Control).modulate = Color(1, 1, 1, 0)
	_start_at(_title, 0.05, 0.30)
	_start_at(_card, 0.20, 0.30)
	_start_at(_hint, T_HINT, FADE)
	var tree := get_tree()
	if tree != null:
		tree.create_timer(T_HINT + FADE + 0.02).timeout.connect(_on_all_shown)

func _start_at(c: Control, delay: float, dur: float) -> void:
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

func _process(delta: float) -> void:
	if not _shown:
		return
	_t += delta
	if _field != null:
		_field.t += delta
		_field.queue_redraw()
	if _all_faded and _hint != null:
		_hint.modulate.a = 0.78 + 0.22 * (0.5 + 0.5 * sin(_t * 3.2))


# ==================================================================
# 氛围层（与死亡结算面板同一套：底部余温、余烬、装饰线、四角压暗）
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
		rng.seed = 20261217
		for i in 16:
			_embers.append({
				"x": rng.randf_range(26.0, W - 26.0),
				"ph": rng.randf_range(0.0, 1.0),
				"sp": rng.randf_range(0.030, 0.070),
				"sy": rng.randf_range(20.0, 56.0),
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
		# 胜利用暖金余温（比死亡的红棕更亮一点）
		if _glow != null:
			draw_texture_rect(_glow, Rect2(W * 0.5 - 140.0, H - 92.0, 280.0, 160.0), false,
				Color(1.0, 0.60, 0.20, 0.28))
			draw_texture_rect(_glow, Rect2(W * 0.5 - 80.0, H - 52.0, 160.0, 88.0), false,
				Color(1.0, 0.72, 0.30, 0.16))
		for e in _embers:
			var ph := fmod(t * float(e["sp"]) + float(e["ph"]), 1.0)
			var yy := H - ph * float(e["sy"])
			var xx := float(e["x"]) + sin(ph * 9.0 + float(e["ph"]) * 20.0) * float(e["sw"])
			var a := (1.0 - ph) * 0.42 * minf(1.0, ph * 6.0)
			draw_rect(Rect2(xx, yy, float(e["sz"]), float(e["sz"])), Color(1.0, 0.78, 0.42, a), true)
		# 标题下装饰线 + 菱形（与死亡面板一致）
		var cy := 69.5
		var col := Color(0.92, 0.74, 0.42, 0.55)
		draw_rect(Rect2(W * 0.5 - 68.0, cy, 54.0, 1.0), col, true)
		draw_rect(Rect2(W * 0.5 + 14.0, cy, 54.0, 1.0), col, true)
		draw_rect(Rect2(W * 0.5 - 74.0, cy, 2.0, 1.0), Color(0.92, 0.74, 0.42, 0.28), true)
		draw_rect(Rect2(W * 0.5 + 72.0, cy, 2.0, 1.0), Color(0.92, 0.74, 0.42, 0.28), true)
		var d := 3.2
		var cyc := cy + 0.5
		draw_colored_polygon(PackedVector2Array([
			Vector2(W * 0.5, cyc - d), Vector2(W * 0.5 + d, cyc),
			Vector2(W * 0.5, cyc + d), Vector2(W * 0.5 - d, cyc)]),
			Color(0.97, 0.84, 0.52, 0.95))
		if _glow != null:
			for corner in [Vector2(0, 0), Vector2(W, 0), Vector2(0, H), Vector2(W, H)]:
				draw_texture_rect(_glow, Rect2(corner.x - 90.0, corner.y - 90.0, 180.0, 180.0),
					false, Color(0.0, 0.0, 0.005, 0.62))
