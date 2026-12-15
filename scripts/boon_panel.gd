## 祝福三选一面板（肉鸽局内 build，2026-12-15）
## 战斗胜利（遭遇战）后弹出：三张卡片（刃锋/铁骨/疾风/轻身/回春），按 1/2/3 或 ←→ 选 + E 确认。
## 选完发 boon_chosen(id)；battle 收到后写入 GameState.run_boons、同步 player、再显示胜利结算。
## 纯展示 + 选择：不改 GameState 逻辑（battle 负责调用 add_run_boon）。
extends Control

signal boon_chosen(id: String)

const FontUtil := preload("res://scripts/font_util.gd")
const BoonData := preload("res://scripts/boon_data.gd")

const COL_DIM := Color(0.020, 0.017, 0.024, 0.72)
const COL_CARD_BG := Color(0.095, 0.080, 0.064, 0.94)
const COL_CARD_SEL := Color(0.16, 0.13, 0.095, 1.0)
const COL_BORDER := Color(0.84, 0.64, 0.36, 0.40)
const COL_SELECT := Color(0.95, 0.80, 0.48, 1.0)
const COL_TEXT := Color(0.96, 0.93, 0.86, 1.0)
const COL_DESC := Color(0.72, 0.67, 0.56, 1.0)
const COL_TITLE := Color(0.95, 0.91, 0.84, 1.0)

const CARD_W := 84.0
const CARD_H := 74.0
const CARD_GAP := 8.0
const TOP := 52.0

var _choices: Array = []
var _sel := 0
var _open := false
var _chosen := false
var _font: Font = null
var _t := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = FontUtil.get_font()
	visible = false
	set_process(true)

## 打开三选一；choices 来自 BoonData.roll_choices()
func open_choices(choices: Array) -> void:
	_choices = choices.duplicate(true)
	_sel = 0
	_chosen = false
	_open = not _choices.is_empty()
	visible = _open
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.22)
	queue_redraw()

func is_open() -> bool:
	return _open

func dismiss() -> void:
	_open = false
	_chosen = false
	visible = false

func _process(delta: float) -> void:
	if not _open:
		return
	_t += delta
	queue_redraw()

func _input(event: InputEvent) -> void:
	if not _open or _chosen:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var n := _choices.size()
	match k.keycode:
		KEY_1:
			_pick(0)
		KEY_2:
			_pick(1)
		KEY_3:
			_pick(2)
		KEY_LEFT:
			_sel = (n + _sel - 1) % n
			queue_redraw()
		KEY_RIGHT, KEY_TAB:
			_sel = (_sel + 1) % n
			queue_redraw()
		KEY_E, KEY_ENTER:
			_pick(_sel)
		_:
			return
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

func _pick(i: int) -> void:
	if _chosen or i < 0 or i >= _choices.size():
		return
	_chosen = true
	_open = false
	visible = false
	boon_chosen.emit(str((_choices[i] as Dictionary).get("id", "")))

func _draw() -> void:
	if not _open or _font == null:
		return
	var vw := 320.0
	var vh := 180.0
	draw_rect(Rect2(0, 0, vw, vh), COL_DIM, true)
	# 标题
	var title := "选择一项祝福"
	var ts := 12
	var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
	_text(title, Vector2((vw - tw) * 0.5, 40.0), ts, COL_TITLE)
	var sub := "本局有效 · 按 1 / 2 / 3 或 方向键 + E 选择"
	var ss := 7
	var sw := _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ss).x
	_text(sub, Vector2((vw - sw) * 0.5, 170.0), ss, COL_DESC)
	var n := _choices.size()
	var total_w := float(n) * CARD_W + float(n - 1) * CARD_GAP
	var x0 := (vw - total_w) * 0.5
	for i in n:
		var b: Dictionary = _choices[i]
		var col: Color = b.get("color", COL_SELECT)
		var x := x0 + float(i) * (CARD_W + CARD_GAP)
		var sel := i == _sel
		var rect := Rect2(x, TOP, CARD_W, CARD_H)
		# 卡底
		draw_rect(rect, COL_CARD_SEL if sel else COL_CARD_BG, true)
		# 顶边彩色条（祝福主色）
		draw_rect(Rect2(x, TOP, CARD_W, 2.0), Color(col.r, col.g, col.b, 1.0 if sel else 0.7), true)
		# 边框
		draw_rect(rect, COL_SELECT if sel else COL_BORDER, false, 2.0 if sel else 1.0)
		# 快捷键角标
		_text(str(i + 1), Vector2(x + 5.0, TOP + 13.0), 7, COL_DESC)
		# 大字徽记
		var g: String = str(b.get("glyph", "?"))
		var gs := 22
		var gw := _font.get_string_size(g, HORIZONTAL_ALIGNMENT_LEFT, -1, gs).x
		_text(g, Vector2(x + (CARD_W - gw) * 0.5, TOP + 39.0), gs, col)
		# 名称
		var name: String = str(b.get("name", ""))
		var ns := 9
		var nw := _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, ns).x
		_text(name, Vector2(x + (CARD_W - nw) * 0.5, TOP + 50.0), ns, COL_TEXT)
		# 说明（一行，字号 6，居中）
		var desc: String = str(b.get("desc", ""))
		var ds := 6
		var dw := _font.get_string_size(desc, HORIZONTAL_ALIGNMENT_LEFT, -1, ds).x
		_text(desc, Vector2(x + (CARD_W - dw) * 0.5, TOP + 62.0), ds, COL_DESC)
		if sel:
			# 选中呼吸光
			var pulse := 0.5 + 0.5 * sin(_t * 4.0)
			draw_rect(Rect2(x - 1.0, TOP - 1.0, CARD_W + 2.0, CARD_H + 2.0), Color(col.r, col.g, col.b, 0.18 + 0.16 * pulse), false, 1.0)

func _text(t: String, at: Vector2, size: int, col: Color) -> void:
	draw_string(_font, at + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.02, 0.015, 0.01, 0.9))
	draw_string(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
