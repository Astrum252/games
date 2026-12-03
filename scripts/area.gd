## 地点（Area）：管一组片段，负责推进与完成判定。
## 依据：docs/关卡与遭遇设计规格.md §4（地点规格）、§6（路线生成）
##
## 纯数据容器（RefCounted）：不进场景树、不会泄漏。
## 典型用法：
##   var run := RunGenerator.new()
##   run.generate_run(12345)
##   var area = run.areas[0]
##   var cfg := area.push_current_encounter()   # 写入 GameState → battle.gd 读
extends RefCounted

const SegmentData := preload("res://scripts/segment.gd")

# ---- 成员变量集中声明 ----
var area_id: String = ""
var area_name: String = ""
var order: int = 0                # 路线中的顺序，1 起
var hp_mult: float = 1.0
var damage_mult: float = 1.0
var segments: Array = []          # Array[SegmentData]
var cursor: int = 0               # 当前推进到第几个片段

func add_segment(seg: SegmentData) -> void:
	segments.append(seg)

## 当前片段；已走完返回 null
func current_segment() -> SegmentData:
	if cursor < 0 or cursor >= segments.size():
		return null
	return segments[cursor]

func current_index() -> int:
	return cursor

func remaining() -> int:
	return maxi(0, segments.size() - cursor)

func is_finished() -> bool:
	return cursor >= segments.size()

## 标记当前片段完成并前进到下一段。
## 返回 true = 本地点还有下一段；false = 本地点已走完。
func advance_segment() -> bool:
	var seg := current_segment()
	if seg != null:
		seg.done = true
	cursor += 1
	return not is_finished()

## 把当前片段推成 battle.gd 的「当前遭遇」（写 GameState 的 meta，不动 game_state.gd）
func push_current_encounter() -> Dictionary:
	var seg := current_segment()
	if seg == null:
		return {}
	var cfg: Dictionary = seg.to_level_config()
	GameState.set_meta("current_encounter", cfg)
	return cfg

func clear_current_encounter() -> void:
	if GameState != null and GameState.has_meta("current_encounter"):
		GameState.remove_meta("current_encounter")

func combat_count() -> int:
	var n := 0
	for s in segments:
		if s != null and s.is_combat():
			n += 1
	return n

func pickup_count() -> int:
	return segments.size() - combat_count()

func to_dict() -> Dictionary:
	var arr: Array = []
	for s in segments:
		if s != null:
			arr.append(s.to_dict())
	return {
		"area_id": area_id,
		"area_name": area_name,
		"order": order,
		"hp_mult": hp_mult,
		"damage_mult": damage_mult,
		"cursor": cursor,
		"segments": arr,
	}

func from_dict(d: Dictionary) -> void:
	area_id = str(d.get("area_id", ""))
	area_name = str(d.get("area_name", area_id))
	order = int(d.get("order", 0))
	hp_mult = float(d.get("hp_mult", 1.0))
	damage_mult = float(d.get("damage_mult", 1.0))
	cursor = int(d.get("cursor", 0))
	segments.clear()
	var arr = d.get("segments", [])
	if typeof(arr) != TYPE_ARRAY:
		return
	for sd in arr:
		if typeof(sd) != TYPE_DICTIONARY:
			continue
		var seg := SegmentData.new()
		seg.from_dict(sd)
		segments.append(seg)
