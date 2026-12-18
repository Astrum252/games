## 结局面板（美术第七轮新增）
##
## 设计书 §1.7 的四条硬要求，逐条落到这个面板上：
##   1. 最好结局是"达成明确目标"，不是数值最高 —— 所以面板要说明达成的是哪个目标
##   2. 条件必须玩家能理解，不能暗箱 —— 所以有「还差什么」区域，逐条列出
##   3. 荣誉不作为最好结局门槛 —— 面板只把荣誉当"世界怎么看你"的注脚，不当门槛
##   4. 隐藏结局给硬核玩家 —— 达标时单独高亮
##
## 呈现顺序刻意和死亡面板一致（标题 → 分行淡入 → 提示），让玩家不会觉得
## "走完全程"和"死在半路"是两套完全不同的东西 —— 它们都是这一局的收尾。
extends Control

const FontUtil := preload("res://scripts/font_util.gd")
const EndingScript := preload("res://scripts/ending.gd")

const BOX_LEFT := 44.0
const BOX_TOP := 26.0
const BOX_RIGHT := 276.0
const BOX_BOTTOM := 154.0

const FONT_TITLE := 15
const FONT_SUB := 8
const FONT_BODY := 8
const FONT_HINT := 7

const COL_TITLE := Color(1.0, 0.86, 0.45, 1.0)
const COL_SUB := Color(0.62, 0.66, 0.74, 0.9)
const COL_BODY := Color(0.88, 0.90, 0.94, 1.0)
const COL_DIM := Color(0.62, 0.66, 0.72, 0.9)
const COL_HINT := Color(0.4, 0.988, 0.945, 0.95)
const COL_WARN := Color(1.0, 0.72, 0.45, 0.95)

const DIM_FADE := 0.4
const T_TITLE := 0.3
const T_SUB := 0.6
const T_BODY := 0.9
const T_HINT := 1.3

var _font: Font = null
var _ending_id := ""
var _panel: Panel = null
var _title: Label = null
var _sub: Label = null
var _body: Label = null
var _gap: Label = null
var _hint: Label = null
var _dim: ColorRect = null
var _open := false

signal dismissed()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = FontUtil.get_font()
	visible = false
	_build()

func is_open() -> bool:
	return _open

func ending_id() -> String:
	return _ending_id

## 显示结局。finished 传 false 表示死在半路（坏结局）。
func show_ending(finished: bool = true) -> void:
	var gs: Node = null
	var tr := get_tree()
	if tr != null:
		gs = tr.root.get_node_or_null("GameState")
	var e = EndingScript.new(gs)
	_ending_id = str(e.call("evaluate", finished))
	_open = true
	visible = true
	if _dim != null:
		_dim.modulate.a = 0.0
		var tw := _dim.create_tween()
		tw.tween_property(_dim, "modulate:a", 1.0, DIM_FADE)
	if _title != null:
		_title.text = str(e.call("ending_name", _ending_id))
		_title.modulate.a = 0.0
		_title.create_tween().tween_property(_title, "modulate:a", 1.0, T_TITLE)
	if _sub != null:
		_sub.text = "——  旅程结束  ——"
		_sub.modulate.a = 0.0
		_sub.create_tween().tween_property(_sub, "modulate:a", 1.0, T_SUB)
	if _body != null:
		var lines: Array = [str(e.call("ending_desc", _ending_id))]
		# 荣誉只是"世界怎么看你"的注脚，不是结局门槛（设计书 §1.7）
		if gs != null:
			lines.append("")
			lines.append("世界看你：%s（%d）" % [str(gs.call("honor_tier_name")), int(gs.get("honor"))])
			var prof := str(gs.get("profession_id"))
			if prof != "":
				var P = load("res://scripts/profession.gd").new()
				P.call("load_data")
				lines.append("你从哪儿来：%s" % str(P.call("display_name", prof)))
		_body.text = "\n".join(lines)
		_body.modulate.a = 0.0
		_body.create_tween().tween_property(_body, "modulate:a", 1.0, T_BODY)
	# 「还差什么」——设计书禁止暗箱，所以非最好结局要明说
	if _gap != null:
		var hints: Array = e.call("explain")
		if _ending_id == EndingScript.BEST or _ending_id == EndingScript.HIDDEN:
			var gap := int(e.call("hidden_honor_gap"))
			if gap > 0 and _ending_id == EndingScript.BEST:
				_gap.text = "（离某个隐藏结局还差 %d 荣誉）" % gap
				_gap.visible = true
			else:
				_gap.visible = false
		elif hints.is_empty():
			_gap.visible = false
		else:
			var txt := "还差：\n"
			for h in hints:
				txt += "· %s\n" % str(h)
			_gap.text = txt.strip_edges()
			_gap.visible = true
	if _hint != null:
		_hint.modulate.a = 0.0
		_hint.create_tween().tween_property(_hint, "modulate:a", 1.0, T_HINT)
	get_tree().paused = true

func dismiss() -> void:
	_open = false
	visible = false
	get_tree().paused = false
	emit_signal("dismissed")

func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_E or k.keycode == KEY_ENTER or k.keycode == KEY_SPACE or k.keycode == KEY_ESCAPE:
		dismiss()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()

func _build() -> void:
	_dim = ColorRect.new()
	_dim.name = "Dim"
	# 压暗层要够黑：营地底部有自己的文字区（"营地/最远/保留传世"），
	# 0.72 会让那些字透上来和结局面板叠字，看起来像 UI 错乱。
	_dim.color = Color(0.02, 0.025, 0.035, 0.94)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)

	_panel = Panel.new()
	_panel.name = "Panel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.043, 0.062, 0.97)
	sb.set_border_width_all(2)
	sb.border_color = Color(1.0, 0.82, 0.42, 0.9)
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.position = Vector2(BOX_LEFT, BOX_TOP)
	_panel.size = Vector2(BOX_RIGHT - BOX_LEFT, BOX_BOTTOM - BOX_TOP)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)

	var inner_w := BOX_RIGHT - BOX_LEFT
	_title = _mk_label("Title", FONT_TITLE, COL_TITLE, Vector2(0, 8), Vector2(inner_w, 18))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub = _mk_label("Sub", FONT_SUB, COL_SUB, Vector2(0, 27), Vector2(inner_w, 10))
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body = _mk_label("Body", FONT_BODY, COL_BODY, Vector2(10, 43), Vector2(inner_w - 20, 46))
	_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gap = _mk_label("Gap", FONT_HINT, COL_WARN, Vector2(12, 88), Vector2(inner_w - 24, 22))
	_gap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint = _mk_label("Hint", FONT_HINT, COL_HINT, Vector2(0, 112), Vector2(inner_w, 10))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.text = "[E] 结束这一局"

func _mk_label(nm: String, size: int, col: Color, pos: Vector2, sz: Vector2) -> Label:
	var l := Label.new()
	l.name = nm
	l.position = pos
	l.size = sz
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	_panel.add_child(l)
	return l
