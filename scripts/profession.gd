## 职业与出身（设计书 §2.4.1，美术第七轮新增）
##
## 设计核心：「职业不是选个打架方式，而是选一个看世界的立场」。
## 同一段剧情，不同职业看到的东西不一样、能做的事不一样、别人对你的态度不一样。
##
## 首版只做 4 个（设计书 §2.4.1 规模控制明确要求）：
##   守夜人 / 拾荒者 / 医者 / 铭记者
## 职业差异不做成四套独立剧情，而是体现在：
##   开局段（醒来位置 + 开场对话）+ 初始属性/物品 + 初始好感 + 专属解法标记
##
## 这个脚本是纯数据 + 查询层（RefCounted），不碰场景，方便 headless 断言。
extends RefCounted

const DATA_PATH := "res://data/professions.json"

var _list: Array = []
var _by_id: Dictionary = {}
var _loaded := false

## 加载职业表。返回加载到的数量（0 = 文件缺失或格式错）。
func load_data() -> int:
	_list.clear()
	_by_id.clear()
	_loaded = true
	if not ResourceLoader.exists(DATA_PATH):
		return 0
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return 0
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return 0
	var raw: Variant = (parsed as Dictionary).get("professions", [])
	if typeof(raw) != TYPE_ARRAY:
		return 0
	for row in (raw as Array):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = row
		var id := str(d.get("id", ""))
		if id == "":
			continue
		_list.append(d)
		_by_id[id] = d
	return _list.size()

func _ensure() -> void:
	if not _loaded:
		load_data()

func all() -> Array:
	_ensure()
	return _list

func count() -> int:
	_ensure()
	return _list.size()

func get_by_id(id: String) -> Dictionary:
	_ensure()
	return _by_id.get(id, {}) as Dictionary

func exists(id: String) -> bool:
	_ensure()
	return _by_id.has(id)

## 职业显示名（未知 id 返回空串，不瞎编）
func display_name(id: String) -> String:
	return str(get_by_id(id).get("name", ""))

## 开局文本（醒来位置 + 开场对话），主菜单/据点开场用
func opening_lines(id: String) -> Array:
	var d := get_by_id(id)
	var out: Array = []
	var at := str(d.get("awake_at", ""))
	if at != "":
		out.append("（你在%s醒来）" % at)
	var raw: Variant = d.get("opening", [])
	if typeof(raw) == TYPE_ARRAY:
		for l in (raw as Array):
			out.append(str(l))
	return out

## 初始好感：职业决定别人一见面怎么看你（设计书 §2.4.1「NPC 态度」）
func start_affinity(id: String) -> Dictionary:
	var raw: Variant = get_by_id(id).get("start_affinity", {})
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

## 初始道具 {item_id: count}
func start_items(id: String) -> Dictionary:
	var raw: Variant = get_by_id(id).get("start_items", {})
	return raw if typeof(raw) == TYPE_DICTIONARY else {}

## 数值加成（hp_bonus / guard_bonus / dodge_bonus / damage_bonus / heal_bonus）
func bonus(id: String, key: String) -> float:
	return float(get_by_id(id).get(key, 0.0))

## 该职业是否有某条专属解法（用于战斗内条件分支）
## 例：unique_solution("nightwatch", "intimidate") -> true
func unique_solution(id: String, kind: String) -> bool:
	var d := get_by_id(id)
	if d.is_empty():
		return false
	var raw: Variant = d.get("solutions", [])
	if typeof(raw) == TYPE_ARRAY and kind in (raw as Array):
		return true
	# 没显式配 solutions 时，按设计书的"独有解法"描述兜底匹配
	var unique := str(d.get("unique", ""))
	match kind:
		"intimidate": return unique.contains("喝止")
		"shortcut": return unique.contains("捷径") or unique.contains("拆解")
		"recruit": return unique.contains("救治") or unique.contains("盟友")
		"weakness": return unique.contains("弱点")
		_: return false

## 职业专属对话选项的键（供 choice 面板过滤）
## 约定：choices 里带 "require_profession": "medic" 的选项只对该职业可见
func can_take_option(profession_id: String, choice: Dictionary) -> bool:
	var need := str(choice.get("require_profession", ""))
	if need == "":
		return true
	return need == profession_id

## 校验：每个职业四要素必须齐备（设计书 §2.4.1「每个职业必须齐备」）
## 返回缺失项列表，空数组 = 全部合格。
func validate() -> Array:
	_ensure()
	var problems: Array = []
	var required := ["id", "name", "origin", "tendency", "stance", "bond", "unique"]
	for d in _list:
		var row: Dictionary = d
		var id := str(row.get("id", "?"))
		for k in required:
			if str(row.get(k, "")).strip_edges() == "":
				problems.append("%s 缺少 %s" % [id, k])
	return problems
