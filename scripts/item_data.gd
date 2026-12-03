## 道具数据表（docs/数值表.md §4、docs/开发总纲.md §6）
##
## 职责：只做「静态数据」——加载 data/items.json、按 id 查表、提供字段读取。
##       不持有任何玩家状态；背包状态在 inventory.gd。
##
## 用法：
##   const ItemData := preload("res://scripts/item_data.gd")
##   var table := ItemData.new()          # 自动加载 JSON
##   var d := table.get_item("medicine")  # 返回 Dictionary（找不到返回 {}）
##   table.get_all()                      # Array[Dictionary]，10 条
##
## 依赖 DataLoader（autoload）读文件；DataLoader 不可用时有 FileAccess 兜底，
## 保证单独 new() 出来也能用（测试脚本 / headless 断言都依赖这一点）。
extends RefCounted

const JSON_FILE := "items.json"
const DEFAULT_SLOTS := 1
const DEFAULT_STACK := 1

## M1 道具总表（10 条），键 = id，值 = 归一化后的 Dictionary
var _items: Dictionary = {}
## 保持 JSON 里的原始顺序，面板按此顺序摆放
var _order: Array[String] = []

func _init() -> void:
	_load()

# ------------------------------------------------------------------
# 加载
# ------------------------------------------------------------------
func _load() -> void:
	var raw: Variant = _read_json()
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		push_error("ItemData: %s 读取或解析失败" % JSON_FILE)
		return
	var d: Dictionary = raw
	var list: Variant = d.get("items", [])
	if typeof(list) != TYPE_ARRAY:
		push_error("ItemData: items 字段不是数组")
		return
	for row in (list as Array):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = _normalize(row)
		if item.is_empty():
			continue
		var id := str(item["id"])
		_items[id] = item
		if not _order.has(id):
			_order.append(id)

func _read_json() -> Variant:
	var path := "res://data/" + JSON_FILE
	# 优先走 DataLoader（工程正常启动时一定存在）
	var dl := _dl()
	if dl != null:
		var v: Variant = dl.call("load_json", JSON_FILE)
		if v != null:
			return v
	# 兜底：直接读文件（测试脚本里 autoload 未必跑过 _ready）
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return JSON.parse_string(text)

## DataLoader 是 autoload；在极端情况下取不到（比如脚本被孤立 new 出来），返回 null
func _dl() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var tree: SceneTree = loop
		var root := tree.root
		if root != null:
			return root.get_node_or_null("DataLoader")
	return null

## 把 JSON 原始行归一化成固定字段，缺字段给默认值（面板/背包不用到处判空）
func _normalize(row: Dictionary) -> Dictionary:
	var id := str(row.get("id", "")).strip_edges()
	if id == "":
		push_warning("ItemData: 跳过一条没有 id 的道具")
		return {}
	var effect: Variant = row.get("effect", {})
	if typeof(effect) != TYPE_DICTIONARY:
		effect = {}
	return {
		"id": id,
		"name": str(row.get("name", id)),
		"desc": str(row.get("desc", "")),
		"type": str(row.get("type", "consumable")),
		"effect": effect,
		"price": int(row.get("price", 0)),
		"slots": maxi(1, int(row.get("slots", DEFAULT_SLOTS))),
		"max_stack": maxi(1, int(row.get("max_stack", DEFAULT_STACK))),
		"glyph": str(row.get("glyph", str(row.get("name", "?"))).substr(0, 1)),
		"color": str(row.get("color", "#8ea9c9")),
	}

# ------------------------------------------------------------------
# 查询接口
# ------------------------------------------------------------------
func get_item(id: String) -> Dictionary:
	return _items.get(id, {})

func has_item(id: String) -> bool:
	return _items.has(id)

func get_all() -> Array:
	var out: Array = []
	for id in _order:
		out.append(_items[id])
	return out

func count() -> int:
	return _items.size()

func get_ids() -> Array[String]:
	return _order.duplicate()

# ---- 字段快捷读取（找不到道具时给安全默认值，绝不崩）----
func get_name(id: String) -> String:
	return str(get_item(id).get("name", id))

func get_desc(id: String) -> String:
	return str(get_item(id).get("desc", ""))

func get_type(id: String) -> String:
	return str(get_item(id).get("type", "consumable"))

func get_effect(id: String) -> Dictionary:
	var e: Variant = get_item(id).get("effect", {})
	return e if typeof(e) == TYPE_DICTIONARY else {}

func get_price(id: String) -> int:
	return int(get_item(id).get("price", 0))

## 占几格（重物 2 格，普通 1 格）——§6.4
func get_slots(id: String) -> int:
	return maxi(1, int(get_item(id).get("slots", DEFAULT_SLOTS)))

func get_max_stack(id: String) -> int:
	return maxi(1, int(get_item(id).get("max_stack", DEFAULT_STACK)))

## 面板色块的底色（M1 不用图标，用色块 + 单字）
func get_color(id: String) -> Color:
	var s := str(get_item(id).get("color", "#8ea9c9"))
	return Color.from_string(s, Color(0.56, 0.66, 0.79, 1.0))

## 色块里的单字（如「药」「绳」）
func get_glyph(id: String) -> String:
	return str(get_item(id).get("glyph", "?")).substr(0, 1)

## 消耗品用完即消失；功能道具用后保留
func is_consumable(id: String) -> bool:
	return get_type(id) == "consumable"

## 材料不占格（§6.1：材料自动计数）——道具表里 type=material 时归入材料
func is_material(id: String) -> bool:
	return get_type(id) == "material"
