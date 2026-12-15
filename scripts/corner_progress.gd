## 右上角进度角标（替代原来的 6 点点阵）
##
## 【为什么换掉】原 minimap 是 64×36 的 6 个灰点 + 3 个进度点，
## 玩家反馈"还是老样子、不会动、看不懂是什么"。
## 问题不在它不动（它确实会随推进变色），而在于**信息量太低**：
## 6 个点看不出地点名、看不出这段是战斗还是拾取、看不出还剩几段。
##
## 现在右上角显示紧凑的文字进度：
##   城郊 1/3   ← 地点名 + 第几段
##   ▮▮▯       ← 三段的完成状态
##   3/18      ← 整局总进度
##
## 详细路线还是按 M 看全屏地图（route_map.gd）。
extends CanvasLayer

const FontUtil := preload("res://scripts/font_util.gd")
## 与战斗 HUD / 结算面板统一：深棕底 + 琥珀金描边 + 暖白文字（不再用青色 HUD 框）
const COL_CURRENT := Color(0.96, 0.90, 0.78, 1.0)
const COL_DIM := Color(0.66, 0.60, 0.50, 1.0)
const COL_BG := Color(0.075, 0.064, 0.054, 0.80)
const COL_BORDER := Color(0.84, 0.64, 0.36, 0.45)
const COL_ACCENT := Color(0.93, 0.77, 0.47, 1.0)

var _panel: PanelContainer = null
var _vbox: VBoxContainer = null
var _area_label: Label = null
var _seg_label: Label = null
var _total_label: Label = null

var _run: Dictionary = {}
var _cur_area := 0
var _cur_seg := 0
var _ready_done := false
var _pending_run: Dictionary = {}
var _pending_pos: Array = []


func _ready() -> void:
	layer = 8
	_ready_done = true
	_build()
	if not _pending_run.is_empty():
		bind_run(_pending_run)
	if _pending_pos.size() == 2:
		set_position(int(_pending_pos[0]), int(_pending_pos[1]))
	_refresh()


func bind_run(run_data: Dictionary) -> void:
	if not _ready_done:
		_pending_run = run_data.duplicate(true)
		return
	_run = run_data.duplicate(true)
	_refresh()


func set_position(area_index: int, seg_index: int) -> void:
	if not _ready_done:
		_pending_pos = [area_index, seg_index]
		return
	_cur_area = maxi(0, area_index)
	_cur_seg = maxi(0, seg_index)
	_refresh()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "CornerPanel"
	# 右上角锚定，距离右边缘 3px、上边缘 3px
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -104.0
	_panel.offset_top = 3.0
	_panel.offset_right = -3.0
	_panel.offset_bottom = 3.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_BG
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = COL_BORDER
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 3.0
	sb.content_margin_top = 1.0
	sb.content_margin_right = 3.0
	sb.content_margin_bottom = 1.0
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	_vbox = VBoxContainer.new()
	_vbox.add_theme_constant_override("separation", 0)
	_panel.add_child(_vbox)

	var font := FontUtil.get_font()

	_area_label = Label.new()
	_area_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_area_label.add_theme_font_size_override("font_size", 8)
	_area_label.add_theme_color_override("font_color", COL_CURRENT)
	_area_label.add_theme_color_override("font_shadow_color", Color(0.02, 0.015, 0.01, 0.85))
	_area_label.add_theme_constant_override("shadow_offset_x", 1)
	_area_label.add_theme_constant_override("shadow_offset_y", 1)
	if font != null:
		_area_label.add_theme_font_override("font", font)
	_vbox.add_child(_area_label)

	_seg_label = Label.new()
	_seg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_seg_label.add_theme_font_size_override("font_size", 7)
	_seg_label.add_theme_color_override("font_color", COL_ACCENT)
	if font != null:
		_seg_label.add_theme_font_override("font", font)
	_vbox.add_child(_seg_label)

	_total_label = Label.new()
	_total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_total_label.add_theme_font_size_override("font_size", 6)
	_total_label.add_theme_color_override("font_color", COL_DIM)
	if font != null:
		_total_label.add_theme_font_override("font", font)
	_vbox.add_child(_total_label)


func _refresh() -> void:
	if _panel == null:
		return
	var areas: Array = _run.get("areas", [])
	if typeof(areas) != TYPE_ARRAY or (areas as Array).is_empty():
		_area_label.text = "路线 —"
		_seg_label.text = ""
		_total_label.text = ""
		return

	var n := areas.size()
	var ai := clampi(_cur_area, 0, n - 1)
	var area: Dictionary = areas[ai]
	var aname := str(area.get("area_name", area.get("area_id", "?")))

	var segs: Array = area.get("segments", [])
	var seg_total := segs.size()
	var si := clampi(_cur_seg, 0, maxi(0, seg_total - 1))

	_area_label.text = "%s  %d/%d" % [aname, si + 1, seg_total]

	# 段进度：已完成 ● / 当前 ◐ / 未到 ○
	var dots := ""
	for k in seg_total:
		if k < si:
			dots += "●"
		elif k == si:
			dots += "◐"
		else:
			dots += "○"
	# 没字形的字符回退成方块
	var f := FontUtil.get_font()
	if f != null and not f.has_char("●".unicode_at(0)):
		dots = ""
		for k in seg_total:
			dots += "■" if k <= si else "□"
	_seg_label.text = dots

	# 整局总进度：已完成段数 / 总段数
	var per := int(_run.get("segments_per_area", 3))
	if per <= 0:
		per = 3
	var done := ai * per + si
	var total := n * per
	_total_label.text = "全程 %d/%d" % [done, total]
