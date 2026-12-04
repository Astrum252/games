## 路线预览面板（M1 UI · task-14）：按 M 全屏打开，看完整 6 地点 × 3 段的路线
##
## 独立自包含组件：不依赖任何现有脚本（除 scripts/font_util.gd 取中文字体），
## 不依赖 autoload（`--script` 工具模式下没有 autoload，这里也能跑）。
## 全部节点由本脚本在 _ready() 里构建，场景文件只当挂载点。
##
## 为什么 extends CanvasLayer：规格要求「UI 全放 CanvasLayer」。CanvasLayer 没有
## Node2D/Control 那个 set_position(Vector2) 内置签名，所以公开接口
## set_position(area_index, seg_index) 不会与方法名冲突。
##
## lead 集成方式：
##   var rp := preload("res://scenes/route_panel.tscn").instantiate()
##   ui_layer.add_child(rp)
##   rp.bind_run(run_generator.to_dict())   # 可选：不调则用内置 6 地点演示数据
##   之后 M / Esc 由组件自己监听，不用再接线。
##
## 规格（task-14）：
##   · 全屏半透明面板（黑 0.85）
##   · 6 个地点，每个列出 3 段类型（战斗/拾取）
##   · 当前所在位置有标记
##   · 按 M 或 Esc 关闭；中文走 font_util.get_font()，字号 8
##   · 颜色：当前 = 青 #66fcf1 / 已完成 = 暗灰 #555a66 / 未到 = 灰 #8a9099
extends CanvasLayer

const FontUtil := preload("res://scripts/font_util.gd")

# ---- 布局（320×180 逻辑分辨率）----
# 面板 264×156，居中偏上，留出 180 高里的上下余量。
const BOX_X := 28.0
const BOX_Y := 12.0
const BOX_W := 264.0
const BOX_H := 156.0
const BOX_PAD := 8.0                 # 面板左右内边距
const ROW_LEFT := 8.0                # 相对 Box：标记方块左边缘
const ROW_TOP := 21.0                # 相对 Box：第一行顶
const ROW_H := 15.0                  # 行高（需 ≥ 中文行高，否则文字会溢出框）
const ROW_PITCH := 18.0              # 行间距
const MARKER_SIZE := 6.0
const NAME_X := 18.0                 # 相对 Box：地名左边缘
const NAME_W := 40.0                 # 地名区宽（「1 城郊」够放）
const CELL_X := 62.0                 # 相对 Box：第一段单元格左边缘
const CELL_W := 62.0
const CELL_GAP := 4.0
const CELL_H := 15.0
const TITLE_H := 14.0
## 行底/单元格撑满到面板右内边距处
const ROW_END := BOX_W - BOX_PAD     # 256

# ---- 字号 / 颜色 ----
const FONT_SIZE := 8
const COL_DIM := Color(0.0, 0.0, 0.0, 0.85)            # 规格：黑 0.85
const COL_BOX_BG := Color(0.055, 0.063, 0.078, 0.96)
const COL_BOX_BORDER := Color(0.298, 0.325, 0.372, 1.0)
const COL_CURRENT := Color(0.4, 0.988, 0.945, 1.0)     # #66fcf1
const COL_DONE := Color(0.333, 0.353, 0.4, 1.0)        # #555a66
const COL_FUTURE := Color(0.541, 0.565, 0.604, 1.0)    # #8a9099
const COL_TITLE := Color(0.878, 0.902, 0.93, 1.0)
const COL_HINT := Color(0.55, 0.6, 0.67, 1.0)
const COL_ROW_BG := Color(0.4, 0.988, 0.945, 0.10)     # 当前行的淡底
const COL_CELL_BG := Color(0.102, 0.114, 0.141, 1.0)
const COL_CELL_BORDER := Color(0.243, 0.267, 0.314, 1.0)

const AREA_COUNT_DEFAULT := 6
const SEG_COUNT_DEFAULT := 3
## 无 bind_run 时的内置演示数据（与 data/areas.json 的 6 个地点同名）
const DEFAULT_NAMES := ["城郊", "旧城", "山道", "渡口", "对岸", "家"]
## 片段类型 → 中文（只做 M1 的两种）
const TYPE_TEXT := {"combat": "战斗", "pickup": "拾取"}

# ---- 成员（集中声明）----
var _areas: Array = []               # [{id, name, cursor, segments:[{type,template,done}]}]
var _area_index := 0
var _seg_index := 0
var _open := false

var _dim: ColorRect = null
var _box: Control = null
var _rows_root: Control = null
var _title: Label = null
var _hint: Label = null
var _font: Font = null

var _row_bgs: Array = []             # Array[ColorRect]
var _markers: Array = []             # Array[Panel]
var _marker_sb: Array = []           # Array[StyleBoxFlat]
var _names: Array = []               # Array[Label]
var _cells: Array = []               # Array[Array[Panel]]
var _cell_sb: Array = []             # Array[Array[StyleBoxFlat]]
var _cell_labels: Array = []         # Array[Array[Label]]
## _ready() 之前被调用的 bind_run / set_position 先存这里，_ready 里再落地。
## 集成方常见写法是 instantiate() → add_child() → bind_run()，
## 而 _ready 在下一帧才跑；不缓存就会被默认数据盖掉。
var _pending_run: Dictionary = {}
var _has_pending_run := false
var _pending_pos := Vector2i(-1, -1)
var _pending_open := false
var _ready_done := false


func _ready() -> void:
	add_to_group("route_panel")
	layer = 10
	# 面板打开时不希望被外部暂停影响（battle 若暂停仍能按 Esc 关掉）
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = FontUtil.get_font()
	_areas = _default_areas()
	if _has_pending_run:
		_areas = _normalize(_pending_run)
	_sync_from_cursor()
	if _pending_pos.x >= 0:
		_area_index = clampi(_pending_pos.x, 0, maxi(0, _areas.size() - 1))
		_seg_index = clampi(_pending_pos.y, 0, maxi(0, _seg_size(_area_index) - 1))
	_ready_done = true
	_build_shell()
	_build_rows()
	_refresh()
	# _ready 之前请求过打开（或截图参数）→ 打开；否则默认关闭
	_set_open(_pending_open or _has_arg("--route-demo"))


# ==================================================================
# 对外接口（task-14 要求）
# ==================================================================

## 传入 run_generator.to_dict() 的结构（也容忍只给 {"areas":[...]}）。
## 结构不符/为空时回退内置 6 地点演示数据，绝不报错。
func bind_run(run_data: Dictionary) -> void:
	if not _ready_done:
		_pending_run = run_data.duplicate(true)
		_has_pending_run = true
		return
	_areas = _normalize(run_data)
	_sync_from_cursor()
	_build_rows()
	_refresh()

## 开关切换（M 键走的就是这个）——规格要求的唯一接口
func toggle() -> void:
	if not _ready_done:
		_pending_open = not _pending_open
		return
	_set_open(not _open)

func open_panel() -> void:
	if not _ready_done:
		_pending_open = true
		return
	_set_open(true)

func close_panel() -> void:
	if not _ready_done:
		_pending_open = false
		return
	_set_open(false)

func is_open() -> bool:
	return _open

## 把当前位置对齐（也可由外部主动设定）
func set_position(area_index: int, seg_index: int) -> void:
	if not _ready_done:
		_pending_pos = Vector2i(area_index, seg_index)
		return
	if _areas.is_empty():
		return
	_area_index = clampi(area_index, 0, _areas.size() - 1)
	_seg_index = clampi(seg_index, 0, maxi(0, _seg_size(_area_index) - 1))
	_refresh()

# ---- 供验证 / 外部读取 ----

func area_count() -> int:
	return _areas.size()

func current_area() -> int:
	return _area_index

func current_segment() -> int:
	return _seg_index

func seg_count(i: int) -> int:
	return _seg_size(i)

## 地点状态："done" = 已走过 / "current" = 当前 / "future" = 未到
func area_state(i: int) -> String:
	if i < _area_index:
		return "done"
	if i == _area_index:
		return "current"
	return "future"

func segment_done(i: int, k: int) -> bool:
	if i < 0 or i >= _areas.size():
		return false
	var segs: Array = _areas[i].get("segments", [])
	if k < 0 or k >= segs.size():
		return false
	if bool(segs[k].get("done", false)):
		return true
	if i < _area_index:
		return true
	if i == _area_index:
		return k < _seg_index
	return false

## 6 个地点整行标记：返回每行的 Panel 数组（验证「地点标记数」用）
func get_area_markers() -> Array:
	return _markers.duplicate()

## 每行的 3 个片段单元格（验证「每地点列出 3 段」用）
func get_segment_cells() -> Array:
	return _cells.duplicate()

## 当前行的标记（青色方块）
func get_current_marker() -> Panel:
	if _area_index < 0 or _area_index >= _markers.size():
		return null
	return _markers[_area_index] as Panel

## 一次性快照（验证工具断言用）
func get_state() -> Dictionary:
	var states: Array = []
	var names: Array = []
	for i in _areas.size():
		states.append(area_state(i))
		names.append(str(_areas[i].get("name", "")))
	var types: Array = []
	for i in _areas.size():
		var row: Array = []
		for s in _areas[i].get("segments", []):
			row.append(str(s.get("type", "")))
		types.append(row)
	return {
		"open": _open,
		"area_count": _areas.size(),
		"area_index": _area_index,
		"seg_index": _seg_index,
		"area_states": states,
		"area_names": names,
		"segment_types": types,
		"marker_count": _markers.size(),
		"row_count": _row_bgs.size(),
		"dim_alpha": COL_DIM.a,
		"font_size": FONT_SIZE,
		"font_ok": _font != null,
	}


# ==================================================================
# 构建
# ==================================================================

## 骨架：全屏 Dim + 居中面板 + 标题 + 提示（只建一次）
func _build_shell() -> void:
	if _dim != null:
		return

	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = COL_DIM
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.offset_left = 0.0
	_dim.offset_top = 0.0
	_dim.offset_right = 0.0
	_dim.offset_bottom = 0.0
	add_child(_dim)

	_box = Control.new()
	_box.name = "Box"
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.position = Vector2(BOX_X, BOX_Y)
	_box.size = Vector2(BOX_W, BOX_H)
	add_child(_box)

	var bg := Panel.new()
	bg.name = "Bg"
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_BOX_BG
	sb.set_border_width_all(1)
	sb.border_color = COL_BOX_BORDER
	sb.set_corner_radius_all(2)
	bg.add_theme_stylebox_override("panel", sb)
	bg.position = Vector2.ZERO
	bg.size = Vector2(BOX_W, BOX_H)
	_box.add_child(bg)

	_title = _make_label("Title", "路线预览", COL_TITLE)
	_title.position = Vector2(0.0, 3.0)
	_title.size = Vector2(BOX_W, TITLE_H)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_box.add_child(_title)

	_rows_root = Control.new()
	_rows_root.name = "Rows"
	_rows_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows_root.position = Vector2.ZERO
	_rows_root.size = Vector2(BOX_W, ROW_TOP + ROW_PITCH * float(AREA_COUNT_DEFAULT))
	_box.add_child(_rows_root)

	_hint = _make_label("Hint", "[M] / [Esc] 关闭", COL_HINT)
	_hint.position = Vector2(0.0, BOX_H - 15.0)
	_hint.size = Vector2(BOX_W, TITLE_H)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_box.add_child(_hint)


## 每行：淡底 + 位置标记 + 地点名 + 3 个片段单元格
func _build_rows() -> void:
	if _rows_root == null:
		return
	for c in _rows_root.get_children():
		_rows_root.remove_child(c)
		c.free()
	_row_bgs.clear()
	_markers.clear()
	_marker_sb.clear()
	_names.clear()
	_cells.clear()
	_cell_sb.clear()
	_cell_labels.clear()

	var n := maxi(1, _areas.size())
	# 行距自适应：默认 ROW_PITCH；地点多了就压缩，保证最后一行不压到提示行
	var pitch := ROW_PITCH
	var avail := BOX_H - ROW_TOP - 18.0
	if n > 1 and pitch * float(n - 1) + ROW_H > avail:
		pitch = maxf(ROW_H, (avail - ROW_H) / float(n - 1))

	for i in n:
		var y := ROW_TOP + pitch * float(i)

		# 当前行淡底：从左内边距一路铺到右内边距，不再留缺口
		var row_bg := ColorRect.new()
		row_bg.name = "RowBg%d" % i
		row_bg.color = COL_ROW_BG
		row_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_bg.position = Vector2(BOX_PAD * 0.5, y)
		row_bg.size = Vector2(ROW_END - BOX_PAD * 0.5, ROW_H)
		_row_bgs.append(row_bg)
		_rows_root.add_child(row_bg)

		var mk := _make_square("Marker%d" % i, MARKER_SIZE, COL_FUTURE,
			Vector2(ROW_LEFT, y + (ROW_H - MARKER_SIZE) * 0.5))
		_markers.append(mk["panel"])
		_marker_sb.append(mk["style"])
		_rows_root.add_child(mk["panel"])

		var nm := _make_label("Name%d" % i, "", COL_FUTURE)
		nm.position = Vector2(NAME_X, y)
		nm.size = Vector2(NAME_W, ROW_H)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nm.clip_text = true
		_names.append(nm)
		_rows_root.add_child(nm)

		var row_cells: Array = []
		var row_sb: Array = []
		var row_lbl: Array = []
		var m := _seg_size(i)
		for k in m:
			var cx := CELL_X + float(k) * (CELL_W + CELL_GAP)
			var cell := Panel.new()
			cell.name = "Cell%d_%d" % [i, k]
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var csb := StyleBoxFlat.new()
			csb.bg_color = COL_CELL_BG
			csb.set_border_width_all(1)
			csb.border_color = COL_CELL_BORDER
			csb.set_corner_radius_all(1)
			cell.add_theme_stylebox_override("panel", csb)
			cell.position = Vector2(cx, y)
			cell.size = Vector2(CELL_W, CELL_H)
			row_cells.append(cell)
			row_sb.append(csb)
			_rows_root.add_child(cell)

			var lbl := _make_label("CellText%d_%d" % [i, k], "", COL_FUTURE)
			lbl.position = Vector2.ZERO
			lbl.size = Vector2(CELL_W, CELL_H)
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cell.add_child(lbl)
			row_lbl.append(lbl)
		_cells.append(row_cells)
		_cell_sb.append(row_sb)
		_cell_labels.append(row_lbl)


func _make_label(node_name: String, text: String, col: Color) -> Label:
	var l := Label.new()
	l.name = node_name
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", FONT_SIZE)
	l.add_theme_color_override("font_color", col)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _make_square(node_name: String, d: float, col: Color, pos: Vector2) -> Dictionary:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(1)
	var p := Panel.new()
	p.name = node_name
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", sb)
	p.position = pos
	p.size = Vector2(d, d)
	return {"panel": p, "style": sb}


# ==================================================================
# 上色
# ==================================================================

func _refresh() -> void:
	for i in _row_bgs.size():
		var st := area_state(i)
		var rb := _row_bgs[i] as ColorRect
		if rb != null:
			rb.color = COL_ROW_BG if st == "current" else Color(0, 0, 0, 0)

		var mk_sb: StyleBoxFlat = _marker_sb[i]
		var nm := _names[i] as Label
		var col := _state_color(st)
		if mk_sb != null:
			mk_sb.bg_color = col
		if nm != null:
			nm.add_theme_color_override("font_color", col)
			nm.text = _area_label(i)

	for i in _cells.size():
		var row: Array = _cells[i]
		var sbs: Array = _cell_sb[i]
		var lbls: Array = _cell_labels[i]
		for k in row.size():
			var done := segment_done(i, k)
			var is_here := (i == _area_index and k == _seg_index)
			var col := COL_FUTURE
			if is_here:
				col = COL_CURRENT
			elif done:
				col = COL_DONE
			var sb2: StyleBoxFlat = sbs[k]
			if sb2 != null:
				sb2.border_color = col
				sb2.bg_color = COL_CELL_BG
			var lbl := lbls[k] as Label
			if lbl != null:
				lbl.text = _seg_text(i, k)
				lbl.add_theme_color_override("font_color", col)


func _state_color(st: String) -> Color:
	match st:
		"current":
			return COL_CURRENT
		"done":
			return COL_DONE
		_:
			return COL_FUTURE


## 行首显示「序号+地名」，如「1 城郊」；没名字时退回 id
func _area_label(i: int) -> String:
	var nm := str(_areas[i].get("name", ""))
	if nm == "":
		nm = str(_areas[i].get("id", "?"))
	return "%d %s" % [i + 1, nm]


func _seg_text(i: int, k: int) -> String:
	if i < 0 or i >= _areas.size():
		return ""
	var segs: Array = _areas[i].get("segments", [])
	if k < 0 or k >= segs.size():
		return ""
	var t := str(segs[k].get("type", ""))
	return str(TYPE_TEXT.get(t, "？"))


# ==================================================================
# 开关 / 输入
# ==================================================================

func _set_open(v: bool) -> void:
	_open = v
	visible = v
	if v:
		_refresh()


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_M:
		toggle()
		_consume()
		return
	if _open and k.keycode == KEY_ESCAPE:
		close_panel()
		_consume()


## 吃掉按键，避免同一次 M/Esc 触发战斗/背包里的其它逻辑
func _consume() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


# ==================================================================
# 数据
# ==================================================================

func _normalize(run_data: Dictionary) -> Array:
	var out: Array = []
	var arr = run_data.get("areas", [])
	if typeof(arr) == TYPE_ARRAY:
		for a in arr:
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var ad: Dictionary = a
			var segs: Array = []
			var raw = ad.get("segments", [])
			if typeof(raw) == TYPE_ARRAY:
				for s in raw:
					if typeof(s) != TYPE_DICTIONARY:
						continue
					var sd: Dictionary = s
					segs.append({
						"type": str(sd.get("type", "combat")),
						"template": str(sd.get("template", "")),
						"done": bool(sd.get("done", false)),
					})
			if segs.is_empty():
				segs = _fallback_segments()
			out.append({
				"id": str(ad.get("area_id", "")),
				"name": str(ad.get("area_name", ad.get("area_id", ""))),
				"cursor": int(ad.get("cursor", 0)),
				"segments": segs,
			})
	if out.is_empty():
		return _default_areas()
	return out


func _fallback_segments() -> Array:
	var segs: Array = []
	for k in SEG_COUNT_DEFAULT:
		segs.append({"type": "combat", "template": "", "done": false})
	return segs


func _default_areas() -> Array:
	var out: Array = []
	for i in DEFAULT_NAMES.size():
		var segs: Array = []
		for k in SEG_COUNT_DEFAULT:
			var t := "combat" if (k % 2 == 0) else "pickup"
			segs.append({"type": t, "template": "", "done": false})
		out.append({
			"id": "demo_%d" % i,
			"name": str(DEFAULT_NAMES[i]),
			"cursor": 0,
			"segments": segs,
		})
	return out


func _sync_from_cursor() -> void:
	for i in _areas.size():
		var cur := int(_areas[i].get("cursor", 0))
		var m := _seg_size(i)
		if cur < m:
			_area_index = i
			_seg_index = clampi(cur, 0, maxi(0, m - 1))
			return
	_area_index = maxi(0, _areas.size() - 1)
	_seg_index = maxi(0, _seg_size(_area_index) - 1)


func _seg_size(i: int) -> int:
	if i < 0 or i >= _areas.size():
		return 0
	return (_areas[i].get("segments", []) as Array).size()


func _has_arg(flag: String) -> bool:
	return OS.get_cmdline_user_args().has(flag)
