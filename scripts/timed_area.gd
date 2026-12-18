## 时效地点（设计书 §2.2.2，美术第七轮新增）
##
## 【这是"自由"真正的重量所在】你能去任何地方，但不能去所有地方。
##
## 设计书的四条硬规则，逐条落到代码：
##   1. 触发失效 —— 完成某个节点后，某些地点永久关闭（expires_after_area）
##   2. 失效前有征兆 —— 必须提前告知（warning 文案，在失效前就能看到）
##   3. 失效不是惩罚，是代价 —— 错过的地点里的东西永远失去
##   4. 失效有回报 —— 错过的地点产生新剧情（ruined_desc，废墟仍可进入）
##
## 关键取舍：**失效地点不是消失，是变成废墟**。设计书的例子明确说
## 「废墟仍可进入，但村里的人已经不在了」—— 所以这里不把地点从列表删掉，
## 而是标记为 ruined，仍可进入但内容和收益不同。这样"错过"有后果但没死路。
extends RefCounted

const AREAS_PATH := "res://data/areas.json"

var _areas: Array = []
var _by_id: Dictionary = {}
var _loaded := false

func load_data() -> int:
	_areas.clear()
	_by_id.clear()
	_loaded = true
	if not ResourceLoader.exists(AREAS_PATH):
		return 0
	var f := FileAccess.open(AREAS_PATH, FileAccess.READ)
	if f == null:
		return 0
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return 0
	var raw: Variant = (parsed as Dictionary).get("areas", [])
	if typeof(raw) != TYPE_ARRAY:
		return 0
	for row in (raw as Array):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = row
		_areas.append(d)
		_by_id[str(d.get("id", ""))] = d
	return _areas.size()

func _ensure() -> void:
	if not _loaded:
		load_data()

func all() -> Array:
	_ensure()
	return _areas

## 该地点是否有时效
func is_timed(area_id: String) -> bool:
	var d := _timed(area_id)
	return not d.is_empty()

func _timed(area_id: String) -> Dictionary:
	_ensure()
	var d: Dictionary = _by_id.get(area_id, {}) as Dictionary
	var t: Variant = d.get("timed", {})
	return t if typeof(t) == TYPE_DICTIONARY else {}

## 该地点何时失效（返回前置地点 id；"" = 不会失效）
func expires_after(area_id: String) -> String:
	return str(_timed(area_id).get("expires_after_area", ""))

## 失效前的征兆文案（设计书要求"不能毫无预告地关掉"）
func warning(area_id: String) -> String:
	return str(_timed(area_id).get("warning", ""))

## 失效后的描述（废墟）
func ruined_desc(area_id: String) -> String:
	return str(_timed(area_id).get("ruined_desc", ""))

## 已经失效的地点 id 列表（有时效 + 前置已完成 + 玩家没去过）
## cleared: 已通关的地点 id 数组；visited: 玩家真正进去过的地点 id
func expired_list(cleared: Array, visited: Array) -> Array:
	_ensure()
	var out: Array = []
	for d in _areas:
		var row: Dictionary = d
		var id := str(row.get("id", ""))
		var after := expires_after(id)
		if after == "":
			continue
		# 前置地点已完成，且玩家没进去过这个时效地点 → 它失效了
		if (after in cleared) and not (id in visited):
			out.append(id)
	return out

## 该地点当前是否处于失效（废墟）状态
func is_ruined(area_id: String, cleared: Array, visited: Array) -> bool:
	return area_id in expired_list(cleared, visited)

## 在失效**之前**能看到的征兆（给玩家权衡的时间）。
##
## 【修正】原来这里的判定和 expired_list 完全一样（前置已完成 + 没去过），
## 于是同一批地点既算"即将失效"又算"已失效"，UI 上永远只显示废墟，
## 玩家根本没有"提前知道、还来得及"的窗口 —— 违背设计书「失效前必须有征兆」。
##
## 正确的语义是：
##   前置地点**正在进行中**（已到达但没走完）→ 即将失效（还有机会，但时间不多了）
##   前置地点**已完成** 且没去过          → 已失效（变成废墟）
##
## current: 玩家当前所在地点 id（"" = 还没出发）
func pending_warnings(cleared: Array, visited: Array, current: String = "") -> Array:
	_ensure()
	var out: Array = []
	for d in _areas:
		var row: Dictionary = d
		var id := str(row.get("id", ""))
		var after := expires_after(id)
		if after == "":
			continue
		if id in visited:
			continue                       # 已经去过的不会失效
		if after in cleared:
			continue                       # 前置已完成 → 已失效，不算"即将"
		# 玩家正处在前置地点，或者正处在该地点本身还没进去 → 给出征兆
		if current != "" and (current == after or current == id):
			out.append({"area_id": id, "warning": warning(id)})
	return out

## 已失效地点的数量（给"错过了 N 个地方"的结算用）
func missed_count(cleared: Array, visited: Array) -> int:
	return expired_list(cleared, visited).size()
