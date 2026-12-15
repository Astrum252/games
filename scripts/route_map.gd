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
##
## extends CanvasLayer：UI 必须放 CanvasLayer，且避免和 Control 的
## set_position(Vector2) 冲突。
extends CanvasLayer

const FontUtil := preload("res://scripts/font_util.gd")

# ---- 配色（2026-12-16 统一暖色体系：深棕底 / 琥珀金当前位置 / 暖白字）----
const COL_CURRENT := Color(0.95, 0.80, 0.48, 1.0)      # 琥珀金：当前地点/当前格
const COL_DONE := Color(0.52, 0.48, 0.42, 1.0)         # 已走过：暗棕灰
const COL_FUTURE := Color(0.70, 0.66, 0.58, 1.0)       # 未到：浅棕灰
const COL_BG := Color(0.020, 0.017, 0.024, 1.0)        # 近黑暖底
const COL_BORDER := Color(0.84, 0.64, 0.36, 0.70)      # 琥珀描边
const COL_CELL := Color(0.075, 0.064, 0.054, 0.92)
const COL_CELL_HI := Color(0.14, 0.115, 0.085, 1.0)
const COL_COMBAT := Color(0.86, 0.42, 0.34, 1.0)       # 战斗格：暖红
const COL_PICKUP := Color(0.62, 0.74, 0.50, 1.0)       # 拾取格：橄榄绿
const COL_TEXT := Color(0.95, 0.92, 0.85, 1.0)
const COL_TEXT_DIM := Color(0.62, 0.58, 0.50, 1.0)

# ---- 布局（320×180）----
const PAD := 60.0
const ROW_H := 24.0
const ROW_GAP := 2.0
const CELL_W := 42.0
const CELL_H := 18.0
const LABEL_W := 52.0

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

	# 标题
	_title = Label.new()
	_title.name = "Title"
	_title.position = Vector2(4, 4)
	_title.size = Vector2(300, 12)
	_title.add_theme_font_size_override("font_size", 8)
	_title.add_theme_color_override("font_color", COL_CURRENT)
	if _font != null:
		_title.add_theme_font_override("font", _font)
	_root.add_child(_title)

	# 底部提示
	var hint := Label.new()
	hint.name = "Hint"
	hint.position = Vector2(4, 170)
	hint.size = Vector2(300, 10)
	hint.text = "[M] 关闭　金色 = 当前位置　红 = 战斗　绿 = 拾取"
	hint.add_theme_font_size_override("font_size", 6)
	hint.add_theme_color_override("font_color", COL_TEXT_DIM)
	if _font != null:
		hint.add_theme_font_override("font", _font)
	_root.add_child(hint)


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
			"name": str(d.get("area_name", d.get("area_id", "?"))),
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

	var top := 18.0
	for i in _areas.size():
		var y := top + float(i) * (ROW_H + ROW_GAP)
		var row := Control.new()
		row.name = "Row%d" % i
		row.position = Vector2(PAD, y)
		row.size = Vector2(300, CELL_H)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(row)
		_rows.append(row)

		# 地点名
		var lb := Label.new()
		lb.position = Vector2(0, 2)
		lb.size = Vector2(LABEL_W, 12)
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
			cell.position = Vector2(LABEL_W + float(k) * (CELL_W + 3.0), 0)
			cell.size = Vector2(CELL_W, CELL_H)
			var csb := StyleBoxFlat.new()
			csb.bg_color = COL_CELL
			csb.border_width_left = 1
			csb.border_width_top = 1
			csb.border_width_right = 1
			csb.border_width_bottom = 1
			csb.border_color = Color(0.30, 0.26, 0.20, 1)
			cell.add_theme_stylebox_override("panel", csb)
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(cell)

			var txt := Label.new()
			txt.position = Vector2(3, 2)
			txt.size = Vector2(CELL_W - 6, 10)
			txt.text = str(segs[k].get("label", ""))
			txt.add_theme_font_size_override("font_size", 6)
			txt.add_theme_color_override("font_color", COL_TEXT)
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
				if i == _cur_area:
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
			if is_current:
				csb.bg_color = COL_CELL_HI
				csb.border_color = COL_CURRENT
				csb.border_width_left = 2
				csb.border_width_top = 2
				csb.border_width_right = 2
				csb.border_width_bottom = 2
			else:
				csb.bg_color = COL_CELL if not is_done else COL_CELL.darkened(0.25)
				csb.border_color = base_col.darkened(0.25) if not is_done else Color(0.30, 0.26, 0.20, 1)
				csb.border_width_left = 1
				csb.border_width_top = 1
				csb.border_width_right = 1
				csb.border_width_bottom = 1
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
