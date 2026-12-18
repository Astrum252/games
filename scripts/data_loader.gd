## 数据加载器：读取 data/ 下的 JSON（设计书 §5.3：剧情/对话数据与代码解耦）
## Autoload 单例：DataLoader
extends Node

const DATA_DIR := "res://data/"

## 文件级缓存：同一份 JSON 只从磁盘读一次。
##
## 【为什么必须加】原来每次 load_json 都 FileAccess.open + parse_string，
## 而调用点很密：
##   · town.gd 的 get_story() 在遍历剧情列表时逐个调用 → O(n²) 次磁盘读
##   · 每次生成道具掉落都 ItemData.new() → 又读一次 items.json
##   · run_generator 每次开局读 areas.json + encounters.json
## 数据都是只读的静态资源，缓存后行为完全不变，但省掉大量 IO 和 JSON 解析。
## 站内数据量小（每个文件 1-4KB），常驻内存代价可忽略。
var _cache: Dictionary = {}

func load_json(filename: String) -> Variant:
	if _cache.has(filename):
		return _cache[filename]
	var path := DATA_DIR + filename
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		push_error("无法读取数据文件: %s" % path)
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed == null:
		push_error("JSON 解析失败: %s" % path)
		return null
	_cache[filename] = parsed
	return parsed

## 清缓存（改数据后热重载用；正常游戏流程不需要）
func clear_cache() -> void:
	_cache.clear()
	_story_index.clear()
	_level_index.clear()

func get_characters() -> Array:
	var data = load_json("characters.json")
	if data == null or typeof(data) != TYPE_DICTIONARY:
		return []
	var d: Dictionary = data
	return d.get("characters", [])

func get_stories() -> Array:
	var data = load_json("stories.json")
	if data == null or typeof(data) != TYPE_DICTIONARY:
		return []
	var d: Dictionary = data
	return d.get("stories", [])

## 按 id 建索引，避免 get_story / get_level 每次都线性扫全表。
## town.gd 的档案室在循环里逐个取剧情，n 条剧情就是 n² 次比较。
var _story_index: Dictionary = {}
var _level_index: Dictionary = {}

func get_story(id: String) -> Dictionary:
	if _story_index.is_empty():
		for s in get_stories():
			if typeof(s) == TYPE_DICTIONARY:
				_story_index[str(s.get("id", ""))] = s
	return _story_index.get(id, {})

## 关卡列表（设计书 §2.6）
func get_levels() -> Array:
	var data = load_json("levels.json")
	if data == null or typeof(data) != TYPE_DICTIONARY:
		return []
	var d: Dictionary = data
	return d.get("levels", [])

func get_level(id: String) -> Dictionary:
	if _level_index.is_empty():
		for l in get_levels():
			if typeof(l) == TYPE_DICTIONARY:
				_level_index[str(l.get("id", ""))] = l
	var hit: Dictionary = _level_index.get(id, {})
	if not hit.is_empty():
		return hit
	# 找不到时回退第一个关卡，保证不崩溃
	var levels: Array = get_levels()
	if not levels.is_empty() and typeof(levels[0]) == TYPE_DICTIONARY:
		return levels[0]
	return {}
