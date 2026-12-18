## 路线地图（全屏，按 M 打开）
##
## 【为什么重写】原来的 minimap 是右上角 64×36 的点阵，信息量太小：
## 只显示"6 个点 + 3 个进度点"，玩家看不出这一段是什么、有没有道具、
## 打的是什么敌人。玩家反馈"不会动"——因为 SceneRouter 从来没把整局路线
## 写进 GameState，它只能拿到兜底的单地点数据。
##
## 现在：
##   · 全屏面板，一行一个地点，每地点三个片段格
##   · 每个片段格显示类型（战斗/拾取）+ 敌人数量 / 道具名
##   · 当前位置高亮（青色边框 + 呼吸）
##   · 已走过打勾，未到变暗
##   · 顶部显示"第 X 局 · 走到 Y"
##   · 标题下方一行图例（红=战斗 / 绿=拾取物资 / 青框=当前位置），底部按键提示完整显示
##
## extends CanvasLayer：UI 必须放 CanvasLayer，且避免和 Control 的
## set_position(Vector2) 冲突。
extends CanvasLayer

const FontUtil := preload("res://scripts/font_util.gd")

# ---- 配色（与项目 UI 一致）----
const COL_CURRENT := Color(0.4, 0.988, 0.945, 1.0)     # #66fcf1
const COL_DONE := Color(0.42, 0.45, 0.5, 1.0)
const COL_FUTURE := Color(0.6, 0.62, 0.66, 1.0)
const COL_BG := Color(0.035, 0.04, 0.055, 1.0)
const COL_BORDER := Color(0.4, 0.988, 0.945, 0.75)
const COL_CELL := Color(0.055, 0.065, 0.085, 0.9)
const COL_CELL_HI := Color(0.09, 0.13, 0.16, 1.0)
const COL_COMBAT := Color(0.85, 0.45, 0.42, 1.0)       # 战斗格：暖红
const COL_PICKUP := Color(0.55, 0.82, 0.55, 1.0)       # 拾取格：绿
const COL_DIVIDER := Color(0.18, 0.22, 0.26, 1.0)
const COL_HINT := Color(0.5, 0.55, 0.6, 1.0)
# ---- 美术第八轮：时效地点（设计书 §2.2.2）----
const COL_TIMED_WARN := Color(1.0, 0.72, 0.35, 1.0)     # 即将失效：橙
const COL_TIMED_RUIN := Color(0.42, 0.36, 0.36, 1.0)    # 已失效：暗褐
const COL_TIMED_TEXT := Color(1.0, 0.78, 0.45, 0.95)

# ---- 布局（320×180）----
# 整体水平居中：标签 52 + 3 格 × 42 + 2 间隙 × 4 = 186；PAD = (320-186)/2 = 67
const PAD := 67.0
const TITLE_H := 14.0             # 标题区高度
const LEGEND_H := 12.0            # 图例行高度
const TOP := 28.0                 # 第一行 y（标题 + 图例之下）
const ROW_H := 21.0
const ROW_GAP := 1.0
const CELL_W := 42.0
const CELL_H := 18.0
const CELL_GAP := 4.0
const LABEL_W := 52.0
const MAX_BORDER := 2.0            # 当前格 2px 描边，文字统一按 2px 内缩对齐不跳动
const HINT_Y := 168.0             # 底部按键提示（留 2px 底边，完整可见）

var _root: Control = null
var _title: Label = null
var _rows: Array = []          # Array[Control] 每行容器
var _cells: Array = []         # Array[Array[Control]] 每行三格
var _area_labels: Array = []   # Array[Label]
var _open := false
var _font: Font = null

# ---- 数据 ----
var _areas: Array = []         # 归一化后：[{name, area_id, segments:[{type, template, done, label}]}]
var _cur_area := 0
## 美术第八轮：时效地点状态（area_id -> "warn" / "ruin"），由 bind_timed_state 写入
var _timed_state: Dictionary = {}
var _cur_seg := 0
var _pending_run: Dictionary = {}
var _pending_pos: Array = []
var _ready_done := false


func _ready() -> void:
	layer = 20
	_font = FontUtil.get_font()
	_ready_done = true
	_build()
	# 先跑一遍数据（缓存或已有），再定位置，最后刷新。
	# 顺序很重要：_build() 只建骨架，_apply_run() 才建行，
	# 漏掉任何一步都会出现"面板打开了但空白"。
	var rd: Dictionary = _pending_run if not _pending_run.is_empty() else {}
	if not rd.is_empty():
		_apply_run(rd)
	else:
		_areas = _default_areas()
		_rebuild_rows()
	if _pending_pos.size() == 2:
		_apply_pos(int(_pending_pos[0]), int(_pending_pos[1]))
	_refresh()
	set_open(false)


## 外部接口：喂整局路线（run_generator.to_dict()）
func bind_run(run_data: Dictionary) -> void:
	if not _ready_done:
		_pending_run = run_data.duplicate(true)
		return
	_apply_run(run_data)


## 美术第八轮：绑定时效地点状态（设计书 §2.2.2）。
## state 形如 {"mountain": "warn", "ferry": "ruin"}：
##   warn = 即将失效（前置已完成，玩家还没去）—— 必须提前告知，不能毫无预告
##   ruin = 已失效（变成废墟，仍可进入但内容不同）
func bind_timed_state(state: Dictionary) -> void:
	_timed_state = state.duplicate(true)
	if _ready_done:
		_refresh()

## 从 GameState 自动算出当前时效状态（调用方不用自己算）
func bind_timed_from_state() -> void:
	var gs := get_tree().root.get_node_or_null("GameState") if get_tree() != null else null
	if gs == null:
		return
	var T := load("res://scripts/timed_area.gd")
	if T == null:
		return
	var t = T.new()
	t.call("load_data")
	var cleared: Array = gs.get("cleared_levels")
	var visited: Array = gs.get("unlocked_areas")
	# 当前所在地点（用于判断"我正在它的前置地点里" → 即将失效）
	var current := str(gs.get("current_area_name"))
	var state: Dictionary = {}
	# 先标失效，再标即将失效：同一个地点不可能两者都是，
	# 但顺序上以"已失效"为准（更严重的信息优先）
	for r in (t.call("expired_list", cleared, visited) as Array):
		state[str(r)] = "ruin"
	for w in (t.call("pending_warnings", cleared, visited, current) as Array):
		var aid := str((w as Dictionary).get("area_id", ""))
		if not state.has(aid):
			state[aid] = "warn"
	bind_timed_state(state)

## 外部接口：告诉当前位置
func set_position(area_index: int, seg_index: int) -> void:
	if not _ready_done:
		_pending_pos = [area_index, seg_index]
		return
	_apply_pos(area_index, seg_index)


func toggle() -> void:
	set_open(not _open)


func is_open() -> bool:
	return _open


func set_open(v: bool) -> void:
	_open = v
	if _root != null:
		_root.visible = v
	# 打开时把同场景的其它 UI（角标/战斗 HUD）藏起来，
	# 否则它们会浮在地图上面。地图是全屏独占的界面。
	_hide_siblings(v)

## 地图是全屏独占：打开时隐藏同一父节点下的其它 CanvasLayer 兄弟
func _hide_siblings(hide: bool) -> void:
	if _root == null:
		return
	var p := get_parent()
	if p == null:
		return
	for c in p.get_children():
		if c == self:
			continue
		if c is CanvasLayer:
			# 记住原始可见性，关闭时恢复
			if hide:
				if not _hidden.has(c):
					_hidden[c] = c.visible
				c.visible = false
			elif _hidden.has(c):
				c.visible = _hidden.get(c, true)
				_hidden.erase(c)

var _hidden: Dictionary = {}


func open_map() -> void:
	# 美术第八轮：每次打开都重新算时效状态（玩家的位置/进度一直在变，
	# 只在挂载时算一次会让"即将失效"永远不出现）
	bind_timed_from_state()
	set_open(true)


func close_map() -> void:
	set_open(false)


## M 键开关；打开时 Esc 关闭
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_M:
		toggle()
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_ESCAPE and _open:
		set_open(false)
		get_viewport().set_input_as_handled()


# ==================================================================
# 构建
# ==================================================================
func _build() -> void:
	if _root != null:
		return
	_root = Control.new()
	_root.name = "MapRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# 全屏暗底
	var dim := ColorRect.new()
	dim.color = COL_BG
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	# 边框
	var frame := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = COL_BORDER
	frame.add_theme_stylebox_override("panel", sb)
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 2
	frame.offset_top = 2
	frame.offset_right = -2
	frame.offset_bottom = -2
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(frame)

	# 标题（先设字体再设 size：先设 size 会被默认 16px 字体的最小行高撑大）
	_title = Label.new()
	_title.name = "Title"
	_title.position = Vector2(6, 3)
	_title.add_theme_font_size_override("font_size", 8)
	_title.add_theme_color_override("font_color", COL_CURRENT)
	if _font != null:
		_title.add_theme_font_override("font", _font)
	_root.add_child(_title)
	_title.size = Vector2(308, 11)

	# 标题与图例之间的细分隔线
	var sep := ColorRect.new()
	sep.name = "TitleSep"
	sep.color = COL_DIVIDER
	sep.position = Vector2(6, TITLE_H - 2.0)
	sep.size = Vector2(308, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(sep)

	# 图例：把格子的颜色含义直接写在画面上（不用玩家猜）
	_build_legend()

	# 底部提示（完整显示：y=168，高度 10 → 178，留 2px 底边）
	var hint := Label.new()
	hint.name = "Hint"
	hint.position = Vector2(6, HINT_Y)
	hint.text = "[M] / [Esc] 关闭"
	hint.add_theme_font_size_override("font_size", 6)
	hint.add_theme_color_override("font_color", COL_HINT)
	if _font != null:
		hint.add_theme_font_override("font", _font)
	hint.text = "[M] / [Esc] 关闭"
	_root.add_child(hint)
	# 入树后再定稿尺寸（Label 在入树瞬间会按默认字体行高撑大自身，之后必须重置）
	hint.position = Vector2(6, HINT_Y)
	hint.size = Vector2(308, 10)

## 一行图例：色块 + 短标签，颜色与 _refresh 里的格子描边完全一致。
func _build_legend() -> void:
	var legend := HBoxContainer.new()
	legend.name = "Legend"
	legend.position = Vector2(6, TITLE_H)
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.add_theme_constant_override("separation", 2)
	_root.add_child(legend)
	# 等子节点加完再定稿尺寸（HBoxContainer 会按最小尺寸重排）
	legend.position = Vector2(6, TITLE_H)
	legend.size = Vector2(308, LEGEND_H)
	# 战斗
	_legend_swatch(legend, COL_COMBAT, "战斗")
	_legend_spacer(legend, 4.0)
	# 拾取
	_legend_swatch(legend, COL_PICKUP, "拾取")
	_legend_spacer(legend, 4.0)
	# 当前位置
	_legend_box(legend, COL_CURRENT, "当前位置")
	# 美术第八轮：时效地点（设计书 §2.2.2 要求失效前必须有征兆）
	_legend_spacer(legend, 4.0)
	_legend_swatch(legend, COL_TIMED_WARN, "即将失效")
	_legend_spacer(legend, 4.0)
	_legend_swatch(legend, COL_TIMED_RUIN, "已失效")
	# 右侧提示：按 M 看全屏
	var hint := Label.new()
	hint.name = "LegendHint"
	hint.text = "按 [M] 开关路线图"
	hint.add_theme_font_size_override("font_size", 6)
	hint.add_theme_color_override("font_color", COL_HINT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font != null:
		hint.add_theme_font_override("font", _font)
	legend.add_child(hint)

func _legend_swatch(parent: Control, col: Color, text: String) -> void:
	var sw := ColorRect.new()
	sw.color = col
	sw.custom_minimum_size = Vector2(6, 6)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sw)
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", 6)
	lb.add_theme_color_override("font_color", Color(0.72, 0.75, 0.79, 1))
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font != null:
		lb.add_theme_font_override("font", _font)
	parent.add_child(lb)

func _legend_box(parent: Control, col: Color, text: String) -> void:
	# 空心青框 + 标签，对应「当前位置」格子的 2px 青色描边
	var box := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_CELL_HI
	sb.set_border_width_all(1)
	sb.border_color = col
	box.add_theme_stylebox_override("panel", sb)
	box.custom_minimum_size = Vector2(8, 6)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", 6)
	lb.add_theme_color_override("font_color", col)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font != null:
		lb.add_theme_font_override("font", _font)
	parent.add_child(lb)

func _legend_spacer(parent: Control, w: float) -> void:
	var s := Control.new()
	s.custom_minimum_size = Vector2(w, 0)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(s)


# ==================================================================
# 数据 → 画面
# ==================================================================
func _apply_run(run_data: Dictionary) -> void:
	_areas = _normalize(run_data)
	_rebuild_rows()
	_refresh()


func _apply_pos(ai: int, si: int) -> void:
	_cur_area = maxi(0, ai)
	_cur_seg = maxi(0, si)
	_refresh()


## run_generator.to_dict() → 本组件内部结构
func _normalize(rd: Dictionary) -> Array:
	var out: Array = []
	var raw = rd.get("areas", [])
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return _default_areas()
	for a in raw:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = a
		var segs_in = d.get("segments", [])
		var segs: Array = []
		if typeof(segs_in) == TYPE_ARRAY:
			for s in segs_in:
				if typeof(s) != TYPE_DICTIONARY:
					continue
				var sd: Dictionary = s
				var stype := str(sd.get("type", "combat"))
				var done := bool(sd.get("done", false))
				var label := ""
				if stype == "combat":
					var enemies: Array = sd.get("enemies", [])
					label = "战 %d" % enemies.size()
				else:
					var reward := str(sd.get("reward", ""))
					label = _reward_label(reward)
				segs.append({
					"type": stype,
					"template": str(sd.get("template", "")),
					"done": done,
					"label": label,
				})
		out.append({
			"area_id": str(d.get("area_id", "")),
			# area_name 是 run_generator 的正规字段；name 是手写数据/旧版的写法，一并兼容
			"name": str(d.get("area_name", d.get("name", d.get("area_id", "?")))),
			"segments": segs,
		})
	return out if not out.is_empty() else _default_areas()


func _reward_label(reward: String) -> String:
	match reward:
		"weapon": return "武器"
		"item":   return "道具"
		"material": return "材料"
		_: return "拾取"


func _rebuild_rows() -> void:
	# 清掉旧行
	for r in _rows:
		if r != null and is_instance_valid(r):
			r.queue_free()
	_rows.clear()
	_cells.clear()
	_area_labels.clear()
	if _root == null or _areas.is_empty():
		return

	var top := TOP
	for i in _areas.size():
		var y := top + float(i) * (ROW_H + ROW_GAP)
		var row := Control.new()
		row.name = "Row%d" % i
		row.position = Vector2(PAD, y)
		row.size = Vector2(LABEL_W + 3.0 * CELL_W + 2.0 * CELL_GAP, CELL_H)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(row)
		_rows.append(row)

		# 地点名
		var lb := Label.new()
		lb.position = Vector2(0, (CELL_H - 10.0) * 0.5)
		lb.size = Vector2(LABEL_W, 10)
		lb.text = str(_areas[i].get("name", "?"))
		lb.add_theme_font_size_override("font_size", 7)
		if _font != null:
			lb.add_theme_font_override("font", _font)
		row.add_child(lb)
		_area_labels.append(lb)

		# 三个片段格
		var cells_row: Array = []
		var segs: Array = _areas[i].get("segments", [])
		for k in segs.size():
			var cell := Panel.new()
			cell.position = Vector2(LABEL_W + float(k) * (CELL_W + CELL_GAP), 0)
			cell.size = Vector2(CELL_W, CELL_H)
			var csb := StyleBoxFlat.new()
			csb.bg_color = COL_CELL
			csb.set_corner_radius_all(1)
			csb.border_width_left = 1
			csb.border_width_top = 1
			csb.border_width_right = 1
			csb.border_width_bottom = 1
			csb.border_color = Color(0.2, 0.24, 0.28, 1)
			cell.add_theme_stylebox_override("panel", csb)
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(cell)

			var txt := Label.new()
			txt.position = Vector2(MAX_BORDER + 3.0, (CELL_H - 10.0) * 0.5)
			txt.size = Vector2(CELL_W - MAX_BORDER * 2.0 - 6.0, 10)
			txt.text = str(segs[k].get("label", ""))
			txt.add_theme_font_size_override("font_size", 6)
			if _font != null:
				txt.add_theme_font_override("font", _font)
			cell.add_child(txt)
			cells_row.append(cell)
		_cells.append(cells_row)


## 刷新所有格子的状态（当前 / 已走过 / 未到）
func _refresh() -> void:
	if _root == null:
		return
	if _title != null:
		var where := "?"
		if _cur_area >= 0 and _cur_area < _areas.size():
			where = str(_areas[_cur_area].get("name", "?"))
			where += " 第 %d 段" % (_cur_seg + 1)
		_title.text = "路线 · 当前：%s" % where

	for i in _areas.size():
		# 地点名颜色
		if i < _area_labels.size():
			var lb := _area_labels[i] as Label
			if lb != null:
				# _normalize 产出的键是 area_id（不是 id），取错会永远拿不到时效状态
				var aid := str(_areas[i].get("area_id", _areas[i].get("id", "")))
				var tstate := str(_timed_state.get(aid, ""))
				if tstate == "ruin":
					# 已失效：名字压暗 + 后缀「（废墟）」，玩家一眼看出错过了
					lb.add_theme_color_override("font_color", COL_TIMED_RUIN)
					lb.text = "%s（废墟）" % str(_areas[i].get("name", "?"))
				elif tstate == "warn":
					# 即将失效：橙色 + 「！」前缀（设计书要求必须提前告知）
					lb.add_theme_color_override("font_color", COL_TIMED_WARN)
					lb.text = "！%s" % str(_areas[i].get("name", "?"))
				elif i == _cur_area:
					lb.add_theme_color_override("font_color", COL_CURRENT)
				elif i < _cur_area:
					lb.add_theme_color_override("font_color", COL_DONE)
				else:
					lb.add_theme_color_override("font_color", COL_FUTURE)
		# 格子
		if i >= _cells.size():
			continue
		var row_cells: Array = _cells[i]
		var segs: Array = _areas[i].get("segments", [])
		for k in row_cells.size():
			var cell := row_cells[k] as Panel
			if cell == null:
				continue
			var is_current := (i == _cur_area and k == _cur_seg)
			var is_done := (i < _cur_area) or (i == _cur_area and k < _cur_seg)
			if k < segs.size() and bool(segs[k].get("done", false)):
				is_done = true
			var stype := str(segs[k].get("type", "combat")) if k < segs.size() else "combat"
			var base_col: Color = COL_COMBAT if stype == "combat" else COL_PICKUP
			var csb := StyleBoxFlat.new()
			csb.set_corner_radius_all(1)
			if is_current:
				csb.bg_color = COL_CELL_HI
				csb.border_color = COL_CURRENT
				csb.border_width_left = 2
				csb.border_width_top = 2
				csb.border_width_right = 2
				csb.border_width_bottom = 2
			else:
				csb.bg_color = COL_CELL if not is_done else COL_CELL.darkened(0.25)
				# 未做过但属于后面地点的：描边用类型色；已走过：暗灰
				csb.border_color = base_col.darkened(0.3) if not is_done else Color(0.25, 0.28, 0.3, 1)
				csb.border_width_left = 1
				csb.border_width_top = 1
				csb.border_width_right = 1
				csb.border_width_bottom = 1
			# 美术第八轮：失效地点的格子改成废墟色（暗褐描边 + 更暗）
			var cell_aid := str(_areas[i].get("area_id", _areas[i].get("id", "")))
			var cell_tstate := str(_timed_state.get(cell_aid, ""))
			if cell_tstate == "ruin":
				csb.border_color = COL_TIMED_RUIN
				csb.bg_color = COL_CELL.darkened(0.45)
			elif cell_tstate == "warn":
				csb.border_color = COL_TIMED_WARN
			cell.add_theme_stylebox_override("panel", csb)
			cell.modulate = Color(1, 1, 1, 1.0 if not is_done else 0.45)


# ==================================================================
# 兜底数据（没有 run_data 时也显示点什么，方便直接跑场景调试）
# ==================================================================
func _default_areas() -> Array:
	var names := ["城郊", "旧城", "山道", "渡口", "对岸", "家"]
	var out: Array = []
	for n in names:
		out.append({
			"area_id": "",
			"name": n,
			"segments": [
				{"type": "combat", "template": "", "done": false, "label": "战 ?"},
				{"type": "pickup", "template": "", "done": false, "label": "拾取"},
				{"type": "combat", "template": "", "done": false, "label": "战 ?"},
			],
		})
	return out
