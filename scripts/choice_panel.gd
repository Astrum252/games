## 选择面板（美术第七轮新增）
##
## 【为什么必须有这个】
## 设计书 §1.6 要求荣誉系统「帮人/滥杀/威胁/出卖」改变荣誉值，§2.2.1 要求
## 每个地点至少 2 条可行解法。但在此之前，**全工程没有任何"选择"机制** ——
## story_trigger 只有单向的多页文本，玩家从头到尾只有一种走法。
## 没有选择，荣誉就无从变动，多解也只是一句空话。所以这是所有系统里最先要补的根基。
##
## 【设计约束】
##   · 不打断操作：这是战斗内的"事件"，弹出来时暂停战斗（get_tree().paused），
##     但用 PROCESS_MODE_ALWAYS 保证自己还能收输入。
##   · 不做长对话树：一次最多 4 个选项，选完立刻结算，不嵌套（成本可控、玩家不烦）。
##   · 每个选项都能看出后果倾向：带 honor_delta 的选项在文案后面标「（+荣誉）」
##     之类的提示，不让玩家盲选 —— 设计书要求"不能是暗箱"。
##
## 【数据格式】stories.json 里一条遭遇可以带 choices：
##   "choices": [
##     {"text": "给他一碗水", "honor": 8, "reward": "medicine", "reward_count": 1,
##      "reply": ["他抬头看你，眼睛红了。"]},
##     {"text": "转身走开", "honor": -4, "reply": ["身后没有声音。"]}
##   ]
## 没有 choices 的遭遇照旧走原来的单向文本流程，完全向后兼容。
extends Control

const FontUtil := preload("res://scripts/font_util.gd")

## 选项上限（设计约束：不做长对话树）
const MAX_CHOICES := 4
const FONT_TITLE := 9
const FONT_BODY := 8
const FONT_SMALL := 7

const COL_CARD_BG := Color(0.035, 0.043, 0.062, 0.97)
const COL_BORDER := Color(1.0, 0.82, 0.42, 0.9)
const COL_TITLE := Color(1.0, 0.86, 0.45, 1.0)
const COL_BODY := Color(0.86, 0.89, 0.94, 1.0)
const COL_ITEM := Color(0.82, 0.85, 0.9, 0.95)
const COL_ITEM_SEL := Color(0.4, 0.988, 0.945, 1.0)
const COL_HINT := Color(0.4, 0.988, 0.945, 0.85)
const COL_GOOD := Color(0.55, 0.92, 0.62, 1.0)     # 荣誉上升提示
const COL_BAD := Color(0.95, 0.55, 0.5, 1.0)       # 荣誉下降提示

## 玩家选完一个选项后发出：index 是选项下标，choice 是原始字典
signal chosen(index: int, choice: Dictionary)
## 面板关闭（无论选没选）都会发
signal closed()

var _open := false
var _sel := 0
var _choices: Array = []
var _title := ""
var _body: Array = []
var _rows: Array[Label] = []
var _font: Font = null

var _card: Panel = null
var _title_label: Label = null
var _body_box: VBoxContainer = null
var _items_box: VBoxContainer = null
var _hint_label: Label = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = FontUtil.get_font()
	_build()

# ------------------------------------------------------------------
# 对外 API
# ------------------------------------------------------------------
## 弹出一个选择。story 是 stories.json 里的一条；返回 false 表示没有可选项。
func ask(story: Dictionary) -> bool:
	var raw: Variant = story.get("choices", [])
	var list: Array = raw if typeof(raw) == TYPE_ARRAY else []
	var clean: Array = []
	for c in list:
		if typeof(c) == TYPE_DICTIONARY and str((c as Dictionary).get("text", "")) != "":
			clean.append(c)
		if clean.size() >= MAX_CHOICES:
			break
	if clean.is_empty():
		return false
	_choices = clean
	_title = str(story.get("title", ""))
	var bl: Array = []
	var raw_lines: Variant = story.get("lines", [])
	if typeof(raw_lines) == TYPE_ARRAY:
		for l in (raw_lines as Array):
			bl.append(str(l))
	_body = bl
	_sel = 0
	_open = true
	visible = true
	_refresh()
	get_tree().paused = true
	return true

func is_open() -> bool:
	return _open

func choice_count() -> int:
	return _choices.size()

func selected_index() -> int:
	return _sel

func current_choices() -> Array:
	return _choices

## 直接选一个（键盘确认与测试共用同一条路径）
func confirm(index: int = -1) -> void:
	if not _open:
		return
	var i := _sel if index < 0 else index
	if i < 0 or i >= _choices.size():
		return
	var c: Dictionary = _choices[i]
	_open = false
	visible = false
	get_tree().paused = false
	emit_signal("chosen", i, c)
	emit_signal("closed")

func cancel() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false
	emit_signal("closed")

# ------------------------------------------------------------------
# 输入
# ------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_UP, KEY_W:
			_sel = wrapi(_sel - 1, 0, _choices.size())
			_refresh()
			_consume()
		KEY_DOWN, KEY_S:
			_sel = wrapi(_sel + 1, 0, _choices.size())
			_refresh()
			_consume()
		KEY_E, KEY_ENTER, KEY_SPACE:
			confirm()
			_consume()
		KEY_ESCAPE:
			cancel()
			_consume()
		KEY_1, KEY_2, KEY_3, KEY_4:
			var idx := int(k.keycode) - int(KEY_1)
			if idx >= 0 and idx < _choices.size():
				_sel = idx
				_refresh()
				confirm(idx)
			_consume()

func _consume() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

# ------------------------------------------------------------------
# 构建 / 刷新
# ------------------------------------------------------------------
func _build() -> void:
	# 半透明压暗层（让玩家注意力集中在选择上，但还看得见场景）
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	_card = Panel.new()
	_card.name = "Card"
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_CARD_BG
	sb.set_border_width_all(2)
	sb.border_color = COL_BORDER
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	_card.add_theme_stylebox_override("panel", sb)
	# 不用 anchors_preset=PRESET_CENTER：本面板挂在 CanvasLayer 下，没有 Control
	# 父级可参照，锚点会退化到左上角。位置在 _layout() 里按视口尺寸显式算。
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)

	var box := VBoxContainer.new()
	box.name = "VBox"
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 3)
	for side in ["left", "right"]:
		box.add_theme_constant_override("margin_" + side, 8)
	for side in ["top", "bottom"]:
		box.add_theme_constant_override("margin_" + side, 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(box)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(_title_label, FONT_TITLE, COL_TITLE)
	box.add_child(_title_label)

	_body_box = VBoxContainer.new()
	_body_box.name = "BodyBox"
	_body_box.add_theme_constant_override("separation", 1)
	_body_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_body_box)

	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.custom_minimum_size = Vector2(0, 3)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(spacer)

	_items_box = VBoxContainer.new()
	_items_box.name = "ItemsBox"
	_items_box.add_theme_constant_override("separation", 2)
	_items_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_items_box)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.text = "[↑↓] 选择   [E] 确认"
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(_hint_label, FONT_SMALL, COL_HINT)
	box.add_child(_hint_label)

func _style(l: Label, size: int, col: Color) -> void:
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)

## 选项文案后缀：把后果倾向明示出来（设计书：条件必须玩家能理解，不能暗箱）
func _suffix_for(c: Dictionary) -> String:
	var h := int(c.get("honor", 0))
	if h == 0:
		return ""
	var word := "荣誉" if h > 0 else "荣誉"
	return "（%s%s%d）" % ["+" if h > 0 else "-", word, absi(h)]

func _refresh() -> void:
	if _title_label != null:
		_title_label.text = _title
		_title_label.visible = _title != ""
	# 正文
	for c in _body_box.get_children():
		c.queue_free()
	for line in _body:
		if str(line).strip_edges() == "":
			continue
		var l := Label.new()
		l.text = str(line)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_style(l, FONT_BODY, COL_BODY)
		_body_box.add_child(l)
	# 选项
	for c in _items_box.get_children():
		c.queue_free()
	_rows.clear()
	for i in _choices.size():
		var c: Dictionary = _choices[i]
		var l := Label.new()
		l.name = "Choice%d" % i
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var txt := str(c.get("text", ""))
		var suf := _suffix_for(c)
		var h := int(c.get("honor", 0))
		var col := COL_ITEM_SEL if i == _sel else COL_ITEM
		if i == _sel and h != 0:
			col = COL_GOOD if h > 0 else COL_BAD
		l.text = ("> %s <" % txt if i == _sel else txt) + suf
		_style(l, FONT_BODY, col)
		_items_box.add_child(l)
		_rows.append(l)
	# 卡片尺寸按内容自适应
	var w := 150.0
	if _font != null:
		w = maxf(w, _font.get_string_size(_title, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TITLE).x + 24.0)
		for line in _body:
			w = maxf(w, _font.get_string_size(str(line), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_BODY).x + 22.0)
		for c in _choices:
			var txt := str(c.get("text", "")) + _suffix_for(c)
			w = maxf(w, _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_BODY).x + 30.0)
	w = minf(w, 290.0)
	# 高度必须和 VBox 里实际排布的行数一致：
	#   标题(1) + 正文(body) + 间隔 + 选项(choices) + 提示(1)
	# 原来只按 body+choices 算，漏了标题、提示和 VBox 的 separation，
	# 结果最后一项被挤出卡片外（截图里能看到）。
	var n_title := 1 if _title != "" else 0
	var rows := n_title + _body.size() + _choices.size() + 1
	# 每行 FONT_BODY(8) 的 Label 实际行高约 11px；VBox separation=3 有 rows-1 个间隔；
	# 上下 content margin 各 6。
	var h := float(rows) * 11.0 + float(maxi(0, rows - 1)) * 3.0 + 12.0 + 3.0
	# 显式按**设计分辨率**居中。
	# 不能用 size：本节点在 .tscn 里设了 anchors_preset=15，Godot 会把它重置成
	# 视口像素尺寸（1280×720 下是 640×360），而 CanvasLayer 的坐标空间是 320×180 ——
	# 用 size 算会让卡片偏到右下角。
	var vs := Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 320)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 180)))
	_card.size = Vector2(w, h)
	_card.position = Vector2((vs.x - w) * 0.5, (vs.y - h) * 0.5)
