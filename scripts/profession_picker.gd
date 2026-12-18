## 职业选择面板（美术第七轮新增）
##
## 设计书 §2.4.1：「职业不是选个打架方式，而是选一个看世界的立场」。
## 所以这个面板不能只列名字 —— 必须把四要素（出身/专长/立场/羁绊）
## 和独有解法都摆出来，让玩家在选之前就知道"我要用哪种方式看这个世界"。
##
## 交互：↑↓ 选择职业，右侧显示该职业完整档案，E 确认（不可反悔，设计书明确
## 「职业不可中途更换」），Esc 返回主菜单。
##
## 复用 choice_panel 的视觉语言（深底金边卡片 + 青选中色），不另造一套。
extends Control

const FontUtil := preload("res://scripts/font_util.gd")
const ProfessionScript := preload("res://scripts/profession.gd")

const FONT_TITLE := 12
const FONT_NAME := 9
const FONT_BODY := 7
const FONT_SMALL := 6

const COL_CARD := Color(0.035, 0.043, 0.062, 0.97)
const COL_BORDER := Color(1.0, 0.82, 0.42, 0.9)
const COL_TITLE := Color(1.0, 0.86, 0.45, 1.0)
const COL_NAME := Color(0.88, 0.91, 0.95, 1.0)
const COL_SEL := Color(0.4, 0.988, 0.945, 1.0)
const COL_BODY := Color(0.78, 0.82, 0.88, 0.95)
const COL_DIM := Color(0.55, 0.58, 0.64, 0.9)
const COL_HINT := Color(0.4, 0.988, 0.945, 0.85)

signal picked(profession_id: String)
signal cancelled()

var _prof: RefCounted = null
var _list: Array = []
var _sel := 0
var _font: Font = null
var _name_labels: Array[Label] = []
var _detail: Label = null
var _confirming := false
var _confirm_label: Label = null
## 独有解法独立标签（会换行成两行，不能塞进档案区）
var _unique_label: Label = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = FontUtil.get_font()
	_prof = ProfessionScript.new()
	_prof.call("load_data")
	_list = _prof.call("all")
	_build()
	_refresh()

func open() -> void:
	visible = true
	_sel = 0
	_confirming = false
	_refresh()

func is_open() -> bool:
	return visible

func selected_id() -> String:
	if _sel < 0 or _sel >= _list.size():
		return ""
	return str((_list[_sel] as Dictionary).get("id", ""))

func count() -> int:
	return _list.size()

# ------------------------------------------------------------------
# 构建
# ------------------------------------------------------------------
func _build() -> void:
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var card := Panel.new()
	card.name = "Card"
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_CARD
	sb.set_border_width_all(2)
	sb.border_color = COL_BORDER
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	card.add_theme_stylebox_override("panel", sb)
	# 高度 152 → 176：档案区 6 行 + 独有解法单独一行（会换行成 2 行），
	# 原 152 会让「独有解法」顶出卡片、压在底部提示上（实机确认过的 bug）。
	card.size = Vector2(268, 180)
	card.position = Vector2((320.0 - 268.0) * 0.5, 0.0)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)

	var title := Label.new()
	title.name = "Title"
	title.text = "你要从哪儿来"
	title.position = Vector2(0, 6)
	title.size = Vector2(268, 14)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(title, FONT_TITLE, COL_TITLE)
	card.add_child(title)

	var sub := Label.new()
	sub.name = "Sub"
	sub.text = "—— 出身既定，不可更改 ——"
	sub.position = Vector2(0, 21)
	sub.size = Vector2(268, 10)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(sub, FONT_SMALL, COL_DIM)
	card.add_child(sub)

	# 左侧职业列表
	var list_box := VBoxContainer.new()
	list_box.name = "ListBox"
	list_box.position = Vector2(14, 38)
	list_box.size = Vector2(78, 88)
	list_box.add_theme_constant_override("separation", 5)
	list_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(list_box)
	_name_labels.clear()
	for d in _list:
		var row: Dictionary = d
		var l := Label.new()
		l.name = "Prof_" + str(row.get("id", ""))
		l.text = str(row.get("name", ""))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_style(l, FONT_NAME, COL_NAME)
		list_box.add_child(l)
		_name_labels.append(l)

	# 右侧档案
	_detail = Label.new()
	_detail.name = "Detail"
	_detail.position = Vector2(100, 38)
	_detail.size = Vector2(154, 92)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(_detail, FONT_BODY, COL_BODY)
	card.add_child(_detail)

	# 独有解法：独立一行（可能换行成两行），放在档案区与确认条之间
	_unique_label = Label.new()
	_unique_label.name = "Unique"
	_unique_label.position = Vector2(100, 128)
	_unique_label.size = Vector2(154, 24)
	_unique_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_unique_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_unique_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(_unique_label, FONT_SMALL, COL_SEL)
	card.add_child(_unique_label)

	# 二次确认条
	_confirm_label = Label.new()
	_confirm_label.name = "Confirm"
	_confirm_label.position = Vector2(0, 158)
	_confirm_label.size = Vector2(268, 10)
	_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(_confirm_label, FONT_SMALL, COL_TITLE)
	_confirm_label.visible = false
	card.add_child(_confirm_label)

	var hint := Label.new()
	hint.name = "Hint"
	hint.text = "[↑↓] 选择   [E] 确认   [Esc] 返回"
	hint.position = Vector2(0, 169)
	hint.size = Vector2(268, 10)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(hint, FONT_SMALL, COL_HINT)
	card.add_child(hint)

func _style(l: Label, size: int, col: Color) -> void:
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)

func _refresh() -> void:
	for i in _name_labels.size():
		var l: Label = _name_labels[i]
		var d: Dictionary = _list[i] if i < _list.size() else {}
		if i == _sel:
			l.text = "> %s" % str(d.get("name", ""))
			_style(l, FONT_NAME, COL_SEL)
		else:
			l.text = "   %s" % str(d.get("name", ""))
			_style(l, FONT_NAME, COL_NAME)
	# 右侧档案：四要素 + 独有解法（设计书要求每个职业必须齐备）
	if _detail != null and _sel >= 0 and _sel < _list.size():
		var d: Dictionary = _list[_sel]
		var lines: Array = []
		lines.append(str(d.get("desc", "")))
		lines.append("")
		lines.append("出身：%s" % str(d.get("origin", "")))
		lines.append("专长：%s" % str(d.get("tendency", "")))
		lines.append("立场：%s" % str(d.get("stance", "")))
		lines.append("羁绊：%s" % str(d.get("bond", "")))
		_detail.text = "\n".join(lines)
		# 独有解法单独一行：它会换行成两行，塞进 _detail 会顶出去
		if _unique_label != null:
			_unique_label.text = "独有解法：%s" % str(d.get("unique", ""))
	if _confirm_label != null:
		_confirm_label.visible = _confirming
		if _confirming:
			var nm := str((_list[_sel] as Dictionary).get("name", "")) if _sel < _list.size() else ""
			_confirm_label.text = "再按一次 [E] 确认选择「%s」（不可更改）" % nm

# ------------------------------------------------------------------
# 输入
# ------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_UP, KEY_W:
			_sel = wrapi(_sel - 1, 0, maxi(1, _list.size()))
			_confirming = false
			_refresh()
			_consume()
		KEY_DOWN, KEY_S:
			_sel = wrapi(_sel + 1, 0, maxi(1, _list.size()))
			_confirming = false
			_refresh()
			_consume()
		KEY_E, KEY_ENTER, KEY_SPACE:
			if not _confirming:
				_confirming = true
				_refresh()
			else:
				var id := selected_id()
				if id != "":
					visible = false
					emit_signal("picked", id)
			_consume()
		KEY_ESCAPE:
			visible = false
			emit_signal("cancelled")
			_consume()

func _consume() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
