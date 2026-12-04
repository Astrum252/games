## 小地图（M1 UI · task-14）：战斗中让玩家知道「自己在哪、还剩什么」
##
## 独立自包含组件：不依赖任何现有脚本、不依赖 autoload（`--script` 工具模式下
## 没有 autoload，这里的代码在那种环境也能跑）。全部节点由本脚本在 _ready() 里
## 构建，场景文件只当挂载点。
##
## 为什么 extends CanvasLayer：规格要求「UI 全放 CanvasLayer」。CanvasLayer 没有
## set_position(Vector2) 的内置签名，所以这里的 set_position(area_index, seg_index)
## 不会与引擎已有的同名方法冲突（Node2D/Control 才会冲突）。
##
## lead 集成方式：
##   var mm := preload("res://scenes/minimap.tscn").instantiate()
##   ui_layer.add_child(mm)
##   mm.bind_run(run_generator.to_dict())   # 可选：不调则用内置 6 地点演示数据
##   mm.set_position(area_index, seg_index)
##
## 规格（task-14）：
##   · 右上角 64×36 逻辑像素
##   · 6 个点表示 6 个地点，横向排列
##   · 当前地点青色 #66fcf1 / 已走过暗灰 #555a66 / 未到灰 #8a9099
##   · 每个地点下方 3 个小点表示片段进度（已完成填实）
##   · alpha 0.7，不挡视线；不放文字（太小看不清）
extends CanvasLayer

# ---- 尺寸 / 位置（320×180 逻辑分辨率；右上角）----
const MAP_W := 64.0
const MAP_H := 36.0
const MAP_X := 252.0                 # 320 - 右边距 4 - 宽 64
const MAP_Y := 4.0
const PAD_X := 8.0                   # 点阵左右内边距
const DOT_ROW_Y := 13.0              # 地点点中心 y（相对 Root 左上）
const SEG_ROW_Y := 26.0              # 片段进度点中心 y
const AREA_DOT := 5.0
const SEG_DOT := 2.0
const SEG_GAP := 3.0                 # 相邻进度点中心距

# ---- 颜色（task-14 指定）----
const COL_CURRENT := Color(0.4, 0.988, 0.945, 1.0)     # #66fcf1 当前地点
const COL_DONE := Color(0.333, 0.353, 0.4, 1.0)        # #555a66 已走过
const COL_FUTURE := Color(0.541, 0.565, 0.604, 1.0)    # #8a9099 未到
const COL_LINE := Color(0.239, 0.263, 0.31, 1.0)
const COL_BG := Color(0.043, 0.047, 0.063, 0.55)
const COL_BORDER := Color(0.298, 0.325, 0.372, 0.8)
const MAP_ALPHA := 0.7               # 整块 alpha 0.7，不挡视线
const SEG_DONE_ALPHA := 0.9
const SEG_FUTURE_ALPHA := 0.3

const AREA_COUNT_DEFAULT := 6
const SEG_COUNT_DEFAULT := 3
## 无 bind_run 时的内置演示数据（与 data/areas.json 的 6 个地点同名）
const DEFAULT_NAMES := ["城郊", "旧城", "山道", "渡口", "对岸", "家"]

# ---- 成员（集中声明）----
var _areas: Array = []               # [{id, name, cursor, segments:[{type,done,template}]}]
var _area_index := 0
var _seg_index := 0
var _root: Control = null
var _line: ColorRect = null
var _area_box: Control = null
var _seg_box: Control = null
var _area_dots: Array = []           # Array[Panel]
var _area_sb: Array = []             # Array[StyleBoxFlat]，与 _area_dots 一一对应
var _seg_dots: Array = []            # Array[Array[Panel]]
var _seg_sb: Array = []              # Array[Array[StyleBoxFlat]]
## _ready() 之前被调用的 bind_run / set_position 先存这里，_ready 里再落地。
## 集成方常见的写法是 instantiate() → add_child() → bind_run()，
## 而 _ready 在下一帧才跑；不缓存就会被默认数据盖掉。
var _pending_run: Dictionary = {}
var _has_pending_run := false
var _pending_pos := Vector2i(-1, -1)
var _ready_done := false


func _ready() -> void:
	add_to_group("minimap")
	layer = 10
	_areas = _default_areas()
	if _has_pending_run:
		_areas = _normalize(_pending_run)
	_sync_from_cursor()
	if _pending_pos.x >= 0:
		_area_index = clampi(_pending_pos.x, 0, maxi(0, _areas.size() - 1))
		_seg_index = clampi(_pending_pos.y, 0, maxi(0, _seg_size(_area_index) - 1))
	_ready_done = true
	_build()
	_refresh()
	# 截图/调试用：--minimap-demo 让初始位置落在中段，便于一次看清三种颜色
	if _has_arg("--minimap-demo"):
		set_position(2, 1)


# ==================================================================
# 对外接口（task-14 要求）
# ==================================================================

## 传入 run_generator.to_dict() 的结构（也容忍只给 {"areas":[...]}）。
## 结构不符/为空时回退内置 6 地点演示数据，绝不报错。
func bind_run(run_data: Dictionary) -> void:
	if not _ready_done:
		# _ready 还没跑：先缓存，_ready 里再落地，避免被默认数据覆盖
		_pending_run = run_data.duplicate(true)
		_has_pending_run = true
		return
	_areas = _normalize(run_data)
	_sync_from_cursor()
	_build()
	_refresh()

## 当前位置：area_index 地点下标（0 起）、seg_index 片段下标（0 起）。越界自动收敛。
func set_position(area_index: int, seg_index: int) -> void:
	if not _ready_done:
		_pending_pos = Vector2i(area_index, seg_index)
		return
	if _areas.is_empty():
		return
	_area_index = clampi(area_index, 0, _areas.size() - 1)
	_seg_index = clampi(seg_index, 0, maxi(0, _seg_size(_area_index) - 1))
	_refresh()

# ---- 供验证/外部读取的只读查询 ----

func area_count() -> int:
	return _areas.size()

func seg_dot_count() -> int:
	var n := 0
	for i in _areas.size():
		n += _seg_size(i)
	return n

func current_area() -> int:
	return _area_index

func current_segment() -> int:
	return _seg_index

## 地点状态："done" = 已走过 / "current" = 当前 / "future" = 未到
func area_state(i: int) -> String:
	if i < _area_index:
		return "done"
	if i == _area_index:
		return "current"
	return "future"

## 某地点的第 k 段是否已完成（数据里标了 done 或按下标推）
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

## 6 个地点标记节点（Panel 数组）——验证「节点数正确」用
func get_area_markers() -> Array:
	return _area_dots.duplicate()

## 3×N 个片段进度点节点
func get_segment_markers() -> Array:
	return _seg_dots.duplicate()

## 一次性快照（验证工具用来断言状态，不参与显示）
func get_state() -> Dictionary:
	var states: Array = []
	var colors: Array = []
	for i in _areas.size():
		states.append(area_state(i))
		colors.append(_area_color(i))
	var segs: Array = []
	for i in _areas.size():
		var row: Array = []
		for k in _seg_size(i):
			row.append(segment_done(i, k))
		segs.append(row)
	return {
		"area_count": _areas.size(),
		"seg_dot_count": seg_dot_count(),
		"area_index": _area_index,
		"seg_index": _seg_index,
		"area_states": states,
		"area_colors": colors,
		"segment_done": segs,
		"marker_count": _area_dots.size(),
		"alpha": MAP_ALPHA,
	}


# ==================================================================
# 构建（全部节点在这里生成）
# ==================================================================

func _build() -> void:
	if _root == null:
		_root = Control.new()
		_root.name = "Root"
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.modulate = Color(1, 1, 1, MAP_ALPHA)
		add_child(_root)
	else:
		for c in _root.get_children():
			_root.remove_child(c)
			c.free()

	_root.position = Vector2(MAP_X, MAP_Y)
	_root.size = Vector2(MAP_W, MAP_H)

	# 底板 + 细边框
	var bg := Panel.new()
	bg.name = "Bg"
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = COL_BG
	bg_sb.set_border_width_all(1)
	bg_sb.border_color = COL_BORDER
	bg_sb.set_corner_radius_all(2)
	bg.add_theme_stylebox_override("panel", bg_sb)
	bg.position = Vector2.ZERO
	bg.size = Vector2(MAP_W, MAP_H)
	_root.add_child(bg)

	# 地点之间的连线
	_line = ColorRect.new()
	_line.name = "RouteLine"
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.color = COL_LINE
	_root.add_child(_line)

	_area_box = Control.new()
	_area_box.name = "AreaDots"
	_area_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_area_box)

	_seg_box = Control.new()
	_seg_box.name = "SegmentDots"
	_seg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_seg_box)

	_area_dots.clear()
	_area_sb.clear()
	_seg_dots.clear()
	_seg_sb.clear()

	var n := maxi(1, _areas.size())
	for i in n:
		var ad := _make_dot(_area_box, "Area%d" % i, AREA_DOT, _area_color(i),
			Vector2(_area_center_x(i, n), DOT_ROW_Y))
		_area_dots.append(ad["panel"])
		_area_sb.append(ad["style"])

		var row_dots: Array = []
		var row_sb: Array = []
		var m := _seg_size(i)
		for k in m:
			var offset := (float(k) - float(m - 1) * 0.5) * SEG_GAP
			var sd := _make_dot(_seg_box, "Seg%d_%d" % [i, k], SEG_DOT,
				Color(COL_FUTURE.r, COL_FUTURE.g, COL_FUTURE.b, SEG_FUTURE_ALPHA),
				Vector2(_area_center_x(i, n) + offset, SEG_ROW_Y))
			row_dots.append(sd["panel"])
			row_sb.append(sd["style"])
		_seg_dots.append(row_dots)
		_seg_sb.append(row_sb)

	_refresh_line(n)


## 一个圆点（Panel + 圆角 StyleBoxFlat；不写 _draw，任何渲染后端都稳）。
## 返回 {"panel": Panel, "style": StyleBoxFlat}，调用方直接持有 StyleBox 改色，
## 不去 get_theme_stylebox() 反查（避免取到默认样式）。
func _make_dot(parent: Control, node_name: String, d: float, col: Color,
		center: Vector2) -> Dictionary:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(ceil(d * 0.5)))
	var p := Panel.new()
	p.name = node_name
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", sb)
	p.size = Vector2(d, d)
	parent.add_child(p)
	p.position = center - Vector2(d, d) * 0.5
	return {"panel": p, "style": sb}


## 地点点中心 x：6 个地点时 9.6px 等距，随地点数自适应
func _area_center_x(i: int, n: int) -> float:
	if n <= 1:
		return MAP_W * 0.5
	return PAD_X + (MAP_W - PAD_X * 2.0) * float(i) / float(n - 1)


func _refresh_line(n: int) -> void:
	if _line == null:
		return
	if n <= 1:
		_line.visible = false
		return
	_line.visible = true
	var x0 := _area_center_x(0, n)
	var x1 := _area_center_x(n - 1, n)
	_line.position = Vector2(x0, DOT_ROW_Y - 0.5)
	_line.size = Vector2(x1 - x0, 1.0)


# ==================================================================
# 上色（三种状态 + 片段进度）
# ==================================================================

func _refresh() -> void:
	if _root == null:
		return
	for i in _area_dots.size():
		var p: Panel = _area_dots[i]
		var sb: StyleBoxFlat = _area_sb[i]
		var col := _area_color(i)
		sb.bg_color = col
		# 当前地点额外扩 1px，视觉上更「亮一点」（不改布局）
		var e := 1.0 if area_state(i) == "current" else 0.0
		sb.expand_margin_left = e
		sb.expand_margin_top = e
		sb.expand_margin_right = e
		sb.expand_margin_bottom = e
		p.modulate = Color(1, 1, 1, 1.0)

	for i in _seg_dots.size():
		var arr: Array = _seg_dots[i]
		var sbs: Array = _seg_sb[i]
		for k in arr.size():
			var sb2: StyleBoxFlat = sbs[k]
			var col2 := COL_FUTURE
			var a := SEG_FUTURE_ALPHA
			if i == _area_index and k == _seg_index:
				col2 = COL_CURRENT        # 你正站在这段
				a = 1.0
			elif segment_done(i, k):
				col2 = COL_DONE           # 走过了：填实
				a = SEG_DONE_ALPHA
			sb2.bg_color = Color(col2.r, col2.g, col2.b, a)
	_refresh_line(maxi(1, _areas.size()))


func _area_color(i: int) -> Color:
	match area_state(i):
		"current":
			return COL_CURRENT
		"done":
			return COL_DONE
		_:
			return COL_FUTURE


# ==================================================================
# 数据规范化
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


## 内置演示数据：6 地点 × 3 段，便于单独打开场景也能看到效果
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


## 由 run_data 的 cursor 推出当前位置：第一个没走完的地点 = 当前地点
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
