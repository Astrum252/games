## UI 组件验证（task-14）：小地图 + 路线预览面板
## 用法：
##   Godot --headless --path D:\works\games --script res://tools/verify_ui.gd
##
## 验证项：
##   1. 两个场景都能 load + 实例化 + 进树，_ready 不报错；根节点都是 CanvasLayer
##   2. bind_run(run_data) 后地点标记数 == 6，每地点 3 段（共 18 个片段点）
##   3. set_position 能正确切换高亮（当前青 #66fcf1 / 已过暗灰 #555a66 / 未到灰 #8a9099）
##   4. 所有可见节点的矩形都在 320×180 逻辑分辨率内
##   5. 中文走 font_util.get_font()（Label 确实挂了字体 override，不靠 fallback）；字号 8
##   6. 路线预览的 toggle / M / Esc 开关行为正确
##   7. 小地图不放文字
extends SceneTree

const MAP_W := 320.0
const MAP_H := 180.0
const TOL := 0.51            # 亚像素容差（点阵中心对齐会产生 .5 偏移）

const COL_CURRENT_HINT := Color(0.4, 0.988, 0.945)      # #66fcf1
const COL_DONE_HINT := Color(0.333, 0.353, 0.4)         # #555a66
const COL_FUTURE_HINT := Color(0.541, 0.565, 0.604)     # #8a9099

var _errors: Array[String] = []
var _pass: Array[String] = []
var _map = null
var _route = null
## 帧计数：_initialize 里 add_child 之后 _ready 还没跑（SceneTree 主循环尚未开始），
## 所以真正的断言放到 _process 里第 2 帧再跑，确保组件 _ready 已执行完。
var _frames := 0
var _done := false


func _initialize() -> void:
	var map_scene: PackedScene = load("res://scenes/minimap.tscn")
	if map_scene == null:
		_errors.append("minimap.tscn 加载失败")
	else:
		_map = map_scene.instantiate()
		if _map == null:
			_errors.append("minimap.tscn 实例化失败")
		else:
			root.add_child(_map)

	var route_scene: PackedScene = load("res://scenes/route_panel.tscn")
	if route_scene == null:
		_errors.append("route_panel.tscn 加载失败")
	else:
		_route = route_scene.instantiate()
		if _route == null:
			_errors.append("route_panel.tscn 实例化失败")
		else:
			root.add_child(_route)


## 第 2 帧开始断言（此时两个组件的 _ready 都已执行完，节点树构建完毕）
func _process(_delta: float) -> bool:
	if _done:
		return true
	_frames += 1
	if _frames < 2:
		return false
	_done = true

	if _map != null and _route != null:
		_run()
	_report()

	if _map != null and is_instance_valid(_map):
		_map.queue_free()
	if _route != null and is_instance_valid(_route):
		_route.queue_free()
	quit(0 if _errors.is_empty() else 1)
	return true


func _report() -> void:
	print("")
	if _errors.is_empty():
		print("=== UI 验证通过（%d 项）===" % _pass.size())
		for p in _pass:
			print("  OK ", p)
	else:
		print("=== 失败 %d 项 / 通过 %d 项 ===" % [_errors.size(), _pass.size()])
		for e in _errors:
			print("  X  ", e)
		for p in _pass:
			print("  ok ", p)


func _run() -> void:
	_check_instantiated()
	if _map == null or _route == null:
		return
	_check_bind_run()
	_check_set_position()
	_check_toggle()
	_check_font()
	_check_bounds()


# ------------------------------------------------------------------
# 1. 实例化 / 根节点类型
# ------------------------------------------------------------------
func _check_instantiated() -> void:
	# 两个都必须是 CanvasLayer（规格：UI 全放 CanvasLayer；lead 也明确要求）
	if not (_map is CanvasLayer):
		_errors.append("minimap 根节点不是 CanvasLayer（实为 %s）" % _map.get_class())
	else:
		_pass.append("minimap.tscn 实例化，根节点 CanvasLayer，layer=%d" % (_map as CanvasLayer).layer)
	if not (_route is CanvasLayer):
		_errors.append("route_panel 根节点不是 CanvasLayer（实为 %s）" % _route.get_class())
	else:
		_pass.append("route_panel.tscn 实例化，根节点 CanvasLayer，layer=%d"
			% (_route as CanvasLayer).layer)

	if int((_map as CanvasLayer).layer) != 10:
		_errors.append("minimap layer = %d（lead 要求 10）" % int((_map as CanvasLayer).layer))
	if int((_route as CanvasLayer).layer) != 10:
		_errors.append("route_panel layer = %d（lead 要求 10）" % int((_route as CanvasLayer).layer))

	# 未 bind_run 时的内置兜底数据也要是 6 地点 × 3 段
	var st: Dictionary = _map.get_state()
	if int(st["area_count"]) != 6:
		_errors.append("minimap 内置兜底地点数 = %d（应 6）" % int(st["area_count"]))
	else:
		_pass.append("minimap 无 bind_run 时兜底 6 个地点 × 3 段（标记 %d 个）"
			% int(st["marker_count"]))
	var rst: Dictionary = _route.get_state()
	if int(rst["area_count"]) != 6:
		_errors.append("route_panel 内置兜底地点数 = %d（应 6）" % int(rst["area_count"]))
	else:
		_pass.append("route_panel 无 bind_run 时兜底 6 个地点 × 3 段（行 %d）"
			% int(rst["row_count"]))


# ------------------------------------------------------------------
# 2. bind_run（run_generator.to_dict() 同结构）
# ------------------------------------------------------------------
func _check_bind_run() -> void:
	var run_data := _make_run_data()
	var areas: Array = run_data["areas"]

	_map.bind_run(run_data)
	_route.bind_run(run_data)

	# ---- 小地图：6 个地点标记 + 3×6 个片段进度点 ----
	var markers: Array = _map.get_area_markers()
	if markers.size() != 6:
		_errors.append("minimap bind_run 后地点标记 = %d（应 6）" % markers.size())
	else:
		_pass.append("minimap bind_run 后地点标记 6 个")

	var segs: Array = _map.get_segment_markers()
	var seg_total := 0
	var per_area_ok := true
	for r in segs:
		seg_total += (r as Array).size()
		if (r as Array).size() != 3:
			per_area_ok = false
	if seg_total != 18:
		_errors.append("minimap 片段进度点 = %d（应 18 = 6×3）" % seg_total)
	elif not per_area_ok:
		_errors.append("minimap 有地点不是 3 个片段进度点")
	else:
		_pass.append("minimap 片段进度点 18 个（每地点 3 个）")

	# ---- 路线预览：6 行 + 每行 3 个单元格 ----
	var rmarkers: Array = _route.get_area_markers()
	if rmarkers.size() != 6:
		_errors.append("route_panel 地点行标记 = %d（应 6）" % rmarkers.size())
	else:
		_pass.append("route_panel 6 个地点行标记")

	var cells: Array = _route.get_segment_cells()
	var cell_total := 0
	var cells_ok := true
	for r in cells:
		cell_total += (r as Array).size()
		if (r as Array).size() != 3:
			cells_ok = false
	if cell_total != 18:
		_errors.append("route_panel 片段单元格 = %d（应 18）" % cell_total)
	elif not cells_ok:
		_errors.append("route_panel 有地点不是 3 个片段单元格")
	else:
		_pass.append("route_panel 18 个片段单元格（每地点 3 段）")

	# 数据里的类型要原样进到组件（战斗/拾取分得清，且透传 template）
	var rst: Dictionary = _route.get_state()
	var types: Array = rst["segment_types"]
	var combat_n := 0
	var pickup_n := 0
	var ok_types := true
	for row in types:
		for t in (row as Array):
			var s := str(t)
			if s == "combat":
				combat_n += 1
			elif s == "pickup":
				pickup_n += 1
			else:
				ok_types = false
	if not ok_types:
		_errors.append("route_panel 片段类型出现 combat/pickup 之外的值")
	else:
		_pass.append("route_panel 片段类型只有 combat(%d)/pickup(%d)" % [combat_n, pickup_n])

	# 中文地名要透传（不能是 id 顶替）
	var names: Array = rst["area_names"]
	var names_ok := names.size() == 6
	for nm in names:
		if str(nm) == "" or str(nm).begins_with("demo_"):
			names_ok = false
	if not names_ok:
		_errors.append("route_panel 地名没绑上（%s）" % str(names))
	else:
		_pass.append("route_panel 地名透传：%s" % "、".join(names))

	# 中文文字真的渲染了：标题 + 段类型 + 地名
	if not _contains_label_text(_route, "路线"):
		_errors.append("route_panel 找不到标题 Label（中文未渲染）")
	else:
		_pass.append("route_panel 标题「路线预览」存在")
	if not _contains_label_text(_route, "战斗"):
		_errors.append("route_panel 没有「战斗」字样（段类型中文未渲染）")
	else:
		_pass.append("route_panel 段类型中文字样存在（战斗/拾取）")
	if not _contains_label_text(_route, "城郊"):
		_errors.append("route_panel 没渲染地名「城郊」")
	else:
		_pass.append("route_panel 地名「城郊」已渲染")

	# 提示行要同时写出 M 与 Esc 两种关法
	if not _contains_label_text(_route, "[M]"):
		_errors.append("route_panel 提示行缺少 [M] 关闭说明")
	if not _contains_label_text(_route, "[Esc]"):
		_errors.append("route_panel 提示行缺少 [Esc] 关闭说明")
	if _contains_label_text(_route, "[M]") and _contains_label_text(_route, "[Esc]"):
		_pass.append("route_panel 提示行同时写了 [M] 与 [Esc]")

	# bind_run 传怪数据不能崩（容错）
	_map.bind_run({})
	_route.bind_run({})
	if int((_map.get_state())["area_count"]) != 6:
		_errors.append("minimap bind_run({}) 没回退到内置数据")
	else:
		_pass.append("minimap bind_run({}) 容错回退内置 6 地点")
	# 恢复正常数据，后面的检查要用
	_map.bind_run(run_data)
	_route.bind_run(run_data)


# ------------------------------------------------------------------
# 3. set_position：高亮切换
# ------------------------------------------------------------------
func _check_set_position() -> void:
	var cases := [[0, 0], [2, 1], [5, 2], [3, 0]]
	var all_ok := true
	for c in cases:
		var ai := int(c[0])
		var si := int(c[1])
		_map.set_position(ai, si)
		_route.set_position(ai, si)

		if _map.current_area() != ai or _map.current_segment() != si:
			_errors.append("minimap set_position(%d,%d) 没生效（实为 %d,%d）"
				% [ai, si, _map.current_area(), _map.current_segment()])
			all_ok = false
			continue
		if _route.current_area() != ai or _route.current_segment() != si:
			_errors.append("route_panel set_position(%d,%d) 没生效" % [ai, si])
			all_ok = false
			continue

		var st: Dictionary = _map.get_state()
		var bad := _check_states(ai, st["area_states"], st["area_colors"], "minimap")
		if bad != "":
			_errors.append(bad)
			all_ok = false

		var rstates: Array = (_route.get_state())["area_states"]
		var rbad := _check_states(ai, rstates, [], "route_panel")
		if rbad != "":
			_errors.append(rbad)
			all_ok = false

		# 节点实际的 StyleBox 颜色也必须跟着变（不只是内部状态变量）
		var markers: Array = _map.get_area_markers()
		for i in markers.size():
			var sb := (markers[i] as Panel).get_theme_stylebox("panel") as StyleBoxFlat
			if sb == null:
				_errors.append("minimap 第 %d 个地点标记没有 StyleBox" % i)
				all_ok = false
				break
			var want := COL_FUTURE_HINT
			if i < ai:
				want = COL_DONE_HINT
			elif i == ai:
				want = COL_CURRENT_HINT
			if not _near(sb.bg_color, want):
				_errors.append("minimap 第 %d 个标记色 %s（应 %s）"
					% [i, str(sb.bg_color), str(want)])
				all_ok = false
	if all_ok:
		_pass.append("minimap/route_panel set_position 4 组案例：状态+颜色全部正确切换")

	# 越界收敛：不崩、收敛到合法范围
	_map.set_position(99, 99)
	if _map.current_area() != 5 or _map.current_segment() != 2:
		_errors.append("minimap set_position(99,99) 未收敛到 (5,2)（实为 %d,%d）"
			% [_map.current_area(), _map.current_segment()])
	else:
		_pass.append("minimap set_position 越界收敛（99,99 → 5,2）")
	_map.set_position(-5, -5)
	if _map.current_area() != 0 or _map.current_segment() != 0:
		_errors.append("minimap set_position(-5,-5) 未收敛到 (0,0)")
	else:
		_pass.append("minimap set_position 负值收敛到 (0,0)")

	# 片段已完成判断
	_map.set_position(1, 2)
	if not _map.segment_done(1, 0) or not _map.segment_done(1, 1):
		_errors.append("minimap segment_done：当前地点已走过的段没标记为完成")
	elif _map.segment_done(1, 2):
		_errors.append("minimap segment_done：当前段不应算已完成")
	else:
		_pass.append("minimap segment_done：第 2 地点前 2 段已完成、当前段未完成")
	if not _map.segment_done(0, 0) or not _map.segment_done(0, 2):
		_errors.append("minimap segment_done：已走过地点的段应全部算完成")
	else:
		_pass.append("minimap segment_done：已走过地点整段计为完成")
	if _map.segment_done(4, 0):
		_errors.append("minimap segment_done：未到地点的段不应算完成")
	else:
		_pass.append("minimap segment_done：未到地点的段为未完成")


func _check_states(ai: int, states: Array, colors: Array, who: String) -> String:
	for i in states.size():
		var want := "future"
		if i < ai:
			want = "done"
		elif i == ai:
			want = "current"
		if str(states[i]) != want:
			return "%s：第 %d 个地点状态 = %s（应 %s）" % [who, i, str(states[i]), want]
	for i in colors.size():
		var c: Color = colors[i]
		if i == ai and not _near(c, COL_CURRENT_HINT):
			return "%s：当前地点颜色不是 #66fcf1（实为 %s）" % [who, str(c)]
		if i < ai and not _near(c, COL_DONE_HINT):
			return "%s：已走过地点颜色不是 #555a66（实为 %s）" % [who, str(c)]
		if i > ai and not _near(c, COL_FUTURE_HINT):
			return "%s：未到地点颜色不是 #8a9099（实为 %s）" % [who, str(c)]
	return ""


# ------------------------------------------------------------------
# 4. 开关（toggle / M / Esc）
# ------------------------------------------------------------------
func _check_toggle() -> void:
	if _route.is_open():
		_errors.append("route_panel 初始应为关闭")
	else:
		_pass.append("route_panel 初始关闭")

	_route.toggle()
	if not _route.is_open() or not _route.visible:
		_errors.append("route_panel toggle() 打开无效")
	else:
		_pass.append("route_panel toggle() 打开可见")

	_route.toggle()
	if _route.is_open() or _route.visible:
		_errors.append("route_panel toggle() 关闭无效")
	else:
		_pass.append("route_panel toggle() 关闭隐藏")

	_key(_route, KEY_M)
	if not _route.is_open():
		_errors.append("按 M 没打开 route_panel")
	else:
		_pass.append("按 M 打开 route_panel")

	_key(_route, KEY_ESCAPE)
	if _route.is_open():
		_errors.append("按 Esc 没关闭 route_panel")
	else:
		_pass.append("按 Esc 关闭 route_panel")

	_key(_route, KEY_M)
	if not _route.is_open():
		_errors.append("第二次按 M 没打开 route_panel")
	else:
		_key(_route, KEY_M)
		if _route.is_open():
			_errors.append("再按 M 没关闭 route_panel")
		else:
			_pass.append("再按 M 关闭 route_panel（M 是双向开关）")

	# 关闭状态下按 Esc 不应有副作用
	_key(_route, KEY_ESCAPE)
	if _route.is_open():
		_errors.append("关闭状态下 Esc 把面板打开了")
	else:
		_pass.append("关闭状态下 Esc 无副作用")

	# 非按键事件不能崩
	_route._input(InputEventMouseButton.new())
	_pass.append("route_panel 收到非按键事件不报错")


func _key(node: Node, code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	node._input(ev)


# ------------------------------------------------------------------
# 5. 字体：中文必须来自 font_util.get_font()
# ------------------------------------------------------------------
func _check_font() -> void:
	var FontUtil = load("res://scripts/font_util.gd")
	if FontUtil == null:
		_errors.append("font_util.gd 加载失败")
		return
	var f: Font = FontUtil.get_font()
	if f == null:
		_errors.append("FontUtil.get_font() 返回 null")
		return
	if FontUtil.has_cjk():
		_pass.append("FontUtil 字体含中文字形")
	else:
		_errors.append("FontUtil 字体不含中文字形（中文会显示空白）")

	var labels: Array = _route.find_children("*", "Label", true, false)
	if labels.is_empty():
		_errors.append("route_panel 里一个 Label 都没有")
		return

	var no_override := 0
	var wrong_font := 0
	var wrong_size := 0
	for c in labels:
		var l := c as Label
		if not l.has_theme_font_override("font"):
			no_override += 1
			continue
		if l.get_theme_font("font") != f:
			wrong_font += 1
		if l.get_theme_font_size("font_size") != 8:
			wrong_size += 1
	if no_override > 0:
		_errors.append("route_panel 有 %d 个 Label 没挂 font override（可能在用 fallback）"
			% no_override)
	if wrong_font > 0:
		_errors.append("route_panel 有 %d 个 Label 没用 FontUtil.get_font() 返回的字体" % wrong_font)
	if no_override == 0 and wrong_font == 0:
		_pass.append("route_panel %d 个 Label 全部用 FontUtil.get_font()" % labels.size())
	if wrong_size > 0:
		_errors.append("route_panel 有 %d 个 Label 字号不是 8" % wrong_size)
	else:
		_pass.append("route_panel 所有 Label 字号 = 8")

	# 小地图不放文字（规格：太小看不清）
	var map_labels: Array = _map.find_children("*", "Label", true, false)
	if not map_labels.is_empty():
		_errors.append("minimap 里不应有文字（实际 %d 个 Label）" % map_labels.size())
	else:
		_pass.append("minimap 无文字（只用点阵）")

	# alpha 0.7，不挡视线
	var st: Dictionary = _map.get_state()
	if absf(float(st["alpha"]) - 0.7) > 0.001:
		_errors.append("minimap alpha = %s（规格 0.7）" % str(st["alpha"]))
	else:
		_pass.append("minimap 整块 alpha = 0.7")


# ------------------------------------------------------------------
# 6. 坐标必须在 320×180 内
# ------------------------------------------------------------------
func _check_bounds() -> void:
	var bad_map := _scan_bounds(_map, "minimap")
	if bad_map == "":
		_pass.append("minimap 所有可见节点在 320×180 内")
	else:
		_errors.append(bad_map)

	# 小地图尺寸必须正好 64×36
	var root_node := _map.get_node_or_null("Root") as Control
	if root_node == null:
		_errors.append("minimap 缺 Root 节点")
	elif not _near_vec(root_node.size, Vector2(64, 36)):
		_errors.append("minimap 尺寸 = %s（规格 64×36）" % str(root_node.size))
	else:
		_pass.append("minimap 尺寸 64×36，位置 %s（右上角）" % str(root_node.position))

	# 路线面板打开后再检查几何（关闭时 visible=false）
	_route.open_panel()
	var bad_route := _scan_bounds(_route, "route_panel")
	_route.close_panel()
	if bad_route == "":
		_pass.append("route_panel 所有可见节点在 320×180 内（全屏 Dim 除外）")
	else:
		_errors.append(bad_route)

	# Dim 必须是黑 0.85 全屏
	var dim := _route.get_node_or_null("Dim") as ColorRect
	if dim == null:
		_errors.append("route_panel 缺 Dim")
	elif absf(dim.color.a - 0.85) > 0.001:
		_errors.append("route_panel Dim alpha = %.3f（规格 0.85）" % dim.color.a)
	else:
		_pass.append("route_panel Dim 黑 0.85 全屏")


## 遍历所有 Control，检查全局矩形是否越界。全屏虚化层按视口大小放行。
func _scan_bounds(n: Node, who: String) -> String:
	for c in n.get_children():
		if c is Control:
			var ctl := c as Control
			var r: Rect2 = ctl.get_global_rect()
			var full_screen := r.size.x >= MAP_W - 1.0 and r.size.y >= MAP_H - 1.0
			if not full_screen:
				if r.position.x < -TOL or r.position.y < -TOL \
						or r.end.x > MAP_W + TOL or r.end.y > MAP_H + TOL:
					return "%s 节点 %s 越界：pos=%s size=%s" % [
						who, str(ctl.get_path()), str(r.position), str(r.size)]
		var sub := _scan_bounds(c, who)
		if sub != "":
			return sub
	return ""


# ------------------------------------------------------------------
# 工具
# ------------------------------------------------------------------
## 造一份与 run_generator.to_dict() 完全同结构的数据
## {run_seed, segments_per_area, areas:[{area_id, area_name, order, hp_mult,
##   damage_mult, cursor, segments:[{type, template, done}]}]}
func _make_run_data() -> Dictionary:
	var names := ["城郊", "旧城", "山道", "渡口", "对岸", "家"]
	var ids := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
	var areas: Array = []
	for i in names.size():
		var segs: Array = []
		for k in 3:
			segs.append({
				"type": "combat" if (k % 2 == 0) else "pickup",
				"template": "E%d" % (i + 1) if k % 2 == 0 else "P%d" % (i + 1),
				"done": false,
			})
		areas.append({
			"area_id": ids[i],
			"area_name": names[i],
			"order": i + 1,
			"hp_mult": 1.0 + float(i) * 0.2,
			"damage_mult": 1.0,
			"cursor": 0,
			"segments": segs,
		})
	return {"run_seed": 20241204, "segments_per_area": 3, "areas": areas}


func _near(a: Color, b: Color, eps: float = 0.02) -> bool:
	return absf(a.r - b.r) <= eps and absf(a.g - b.g) <= eps and absf(a.b - b.b) <= eps


func _near_vec(a: Vector2, b: Vector2, eps: float = 0.51) -> bool:
	return absf(a.x - b.x) <= eps and absf(a.y - b.y) <= eps


func _contains_label_text(n: Node, needle: String) -> bool:
	for c in n.find_children("*", "Label", true, false):
		if str((c as Label).text).find(needle) >= 0:
			return true
	return false
