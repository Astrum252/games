## 数据加载器：读取 data/ 下的 JSON（设计书 §5.3：剧情/对话数据与代码解耦）
## Autoload 单例：DataLoader
extends Node

const DATA_DIR := "res://data/"

func load_json(filename: String) -> Variant:
	var path := DATA_DIR + filename
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		push_error("无法读取数据文件: %s" % path)
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed == null:
		push_error("JSON 解析失败: %s" % path)
	return parsed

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

func get_story(id: String) -> Dictionary:
	var stories: Array = get_stories()
	for s in stories:
		if typeof(s) == TYPE_DICTIONARY and s.get("id", "") == id:
			return s
	return {}

## 关卡列表（设计书 §2.6）
func get_levels() -> Array:
	var data = load_json("levels.json")
	if data == null or typeof(data) != TYPE_DICTIONARY:
		return []
	var d: Dictionary = data
	return d.get("levels", [])

func get_level(id: String) -> Dictionary:
	var levels: Array = get_levels()
	for l in levels:
		if typeof(l) == TYPE_DICTIONARY and l.get("id", "") == id:
			return l
	# 找不到时回退第一个关卡，保证不崩溃
	if not levels.is_empty() and typeof(levels[0]) == TYPE_DICTIONARY:
		return levels[0]
	return {}
