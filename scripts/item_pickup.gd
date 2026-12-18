## 地上道具掉落（设计书 §6：局内收集）
##
## 行为：靠近后按 E 拾取；背包满时提示「背包已满」并保留在地上。
## 接入方式：加入 "interactables" 组，battle.gd 的 _try_interact() 会按距离
##           找到本节点并调用 interact(player) —— 与 mechanism.gd 完全同构，不改 battle.gd。
##
## 背包来源（按优先级）：
##   1) 外部直接赋 inventory
##   2) 场景里的 bag_panel（组 "bag_panel"）所绑定的 inventory
##   3) 本脚本的静态共享 inventory（没有 UI 时的兜底，保证独立测试可用）
##
## 用法：
##   const ITEM_PICKUP := preload("res://scenes/item_pickup.tscn")
##   var p := ITEM_PICKUP.instantiate()
##   p.set("item_id", "medicine")
##   p.set("count", 2)
##   p.position = Vector2(400, 300)
##   add_child(p)
extends Node2D

## 拾取成功（id / 数量）
signal picked(id: String, count: int)
## 拾取失败（背包满）
signal pickup_failed(id: String, reason: String)

const FontUtil := preload("res://scripts/font_util.gd")
const ItemData := preload("res://scripts/item_data.gd")
const Inventory := preload("res://scripts/inventory.gd")

## 交互提示距离（与 battle.gd 的 _try_interact 阈值一致）
const REACH := 56.0
const LABEL_SIZE := 40
const COUNT_SIZE := 32
const BOX_SIZE := 24.0
const TIP_LIFE := 1.2
const TIP_RISE := 26.0
const COL_TEXT := Color(0.878, 0.902, 0.93, 1.0)
const COL_TIP_OK := Color(0.4, 0.988, 0.945, 1.0)
const COL_TIP_FAIL := Color(1.0, 0.42, 0.4, 1.0)

## 静态共享背包：同一局里所有掉落物共用一份（没有 bag_panel 时的兜底）
static var shared_inventory: Inventory = null
## 静态道具表：避免每个掉落物都重新读一次 JSON
static var shared_data: ItemData = null

# ---- 配置 ----
@export var item_id: String = "medicine"
@export var count: int = 1

# ---- 运行时状态（全部集中声明，函数中途不新增成员）----
var inventory: Inventory = null
var _data: ItemData = null
var _player: Node2D = null
var _near := false
var _font: Font = null
var _icon: Texture2D = null
var _tip_text := ""
var _tip_color := COL_TIP_OK
var _tip_life := 0.0
var _left := false

func _ready() -> void:
	add_to_group("item_pickup")
	add_to_group("interactables")
	_data = _resolve_data()
	if item_id == "" or not _data.has_item(item_id):
		push_warning("ItemPickup: 未知道具 id=%s" % item_id)
	inventory = _resolve_inventory()
	_font = FontUtil.get_font()
	_icon = _load_icon()
	queue_redraw()

# ------------------------------------------------------------------
# 依赖解析
# ------------------------------------------------------------------
func _resolve_data() -> ItemData:
	if shared_data == null:
		shared_data = ItemData.new()
	return shared_data

func _resolve_inventory() -> Inventory:
	if inventory != null:
		return inventory
	var panel := get_tree().get_first_node_in_group("bag_panel")
	if panel != null and "inventory" in panel:
		var inv = panel.get("inventory")
		if inv is Inventory:
			return inv
	if shared_inventory == null:
		shared_inventory = Inventory.new()
	return shared_inventory

# ------------------------------------------------------------------
# 拾取
# ------------------------------------------------------------------

## battle.gd 的 _try_interact() 会调用这里（必须有这个签名，返回给玩家的提示文字）
func interact(player: Node = null) -> String:
	if _left:
		return ""
	_player = player as Node2D
	if inventory == null:
		inventory = _resolve_inventory()
	if inventory == null:
		return "没有背包"
	var n := maxi(1, count)
	if inventory.add_item(item_id, n):
		_tip_show("拾取 %s ×%d" % [_data.get_name(item_id), n], COL_TIP_OK)
		picked.emit(item_id, n)
		_left = true
		remove_from_group("interactables")
		_fade_and_free()
		return "拾取 %s" % _data.get_name(item_id)
	# 背包满：不消耗掉落物，明说原因
	_tip_show("背包已满", COL_TIP_FAIL)
	pickup_failed.emit(item_id, "背包已满")
	return "背包已满"

## 供外部直接尝试拾取（不经 battle）——测试脚本用；返回是否真的进了背包
func try_pickup() -> bool:
	interact(null)
	return _left

func is_picked() -> bool:
	return _left

# ------------------------------------------------------------------
# 每帧：靠近检测 + 提示上浮淡出
# ------------------------------------------------------------------
func _process(delta: float) -> void:
	if _left:
		return
	_update_near()
	if _tip_life > 0.0:
		_tip_life = maxf(0.0, _tip_life - delta)
	if _icon != null or _tip_life > 0.0:
		# 图标呼吸/漂浮需要每帧重绘（原先只在状态变化时重绘）
		queue_redraw()

func _update_near() -> void:
	if _player == null:
		_player = get_tree().get_first_node_in_group("player") as Node2D
	if _player == null:
		return
	var d := global_position.distance_to(_player.global_position)
	var now := d <= REACH
	if now != _near:
		_near = now
		queue_redraw()

func _fade_and_free() -> void:
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, 0.18)
	t.tween_callback(queue_free)

func _tip_show(text: String, color: Color) -> void:
	_tip_text = text
	_tip_color = color
	_tip_life = TIP_LIFE
	queue_redraw()

# ------------------------------------------------------------------
# 绘制（M1 简化：色块 + 单字，与背包格一致；文字全部走 FontUtil）
# ------------------------------------------------------------------
## 美术第四轮：地上道具掉落用与背包同一套 8×8 像素图标（放大 2 倍显示），不再画色块+单字。
func _load_icon() -> Texture2D:
	var path := "res://assets/sprites/items/%s.png" % item_id
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D

func _draw() -> void:
	if _left or _data == null:
		return
	var color := _data.get_color(item_id)
	var has_icon := _icon != null
	if has_icon:
		# 贴地阴影 + 呼吸上浮的像素图标（16×16 逻辑像素）
		draw_colored_polygon(PackedVector2Array([
			Vector2(-7, 8), Vector2(7, 8), Vector2(5, 10.5), Vector2(-5, 10.5)]), Color(0, 0, 0, 0.32))
		var bob := sin(Time.get_ticks_msec() * 0.003 + float(item_id.hash() % 17)) * 1.2
		var sz := _icon.get_size() * 2.0
		draw_texture_rect(_icon, Rect2(Vector2(-sz.x * 0.5, -sz.y * 0.5 + bob), sz), false)
		# 品质细光环（按道具色）：让掉落在暗地面上更醒目
		var glow := 0.5 + 0.2 * sin(Time.get_ticks_msec() * 0.004)
		draw_arc(Vector2(0, bob), 12.5, 0.0, TAU, 16, Color(color.r, color.g, color.b, 0.36 * glow), 1.0)
	else:
		var rect := Rect2(Vector2(-BOX_SIZE * 0.5, -BOX_SIZE * 0.5), Vector2(BOX_SIZE, BOX_SIZE))
		draw_rect(rect, Color(color.r, color.g, color.b, 0.85), true)
		draw_rect(rect, Color(0.02, 0.02, 0.03, 0.9), false, 2.0)
		if _font != null:
			var glyph := _data.get_glyph(item_id)
			var gs := _font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE)
			draw_string(_font, Vector2(-gs.x * 0.5, gs.y * 0.34), glyph,
				HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, COL_TEXT)
	if _font == null:
		return
	# 数量角标（>1 才显示；图标模式下带深色描边小底）
	if count > 1:
		var num_pos := Vector2(BOX_SIZE * 0.5 - 12.0, BOX_SIZE * 0.5 + 4.0) if has_icon else Vector2(BOX_SIZE * 0.5 - 10.0, BOX_SIZE * 0.5 + 14.0)
		for off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
			draw_string(_font, num_pos + off, str(count), HORIZONTAL_ALIGNMENT_LEFT, -1, COUNT_SIZE, Color(0.02, 0.02, 0.03, 0.95))
		draw_string(_font, num_pos, str(count), HORIZONTAL_ALIGNMENT_LEFT, -1, COUNT_SIZE, COL_TEXT)
	# 靠近时的 [E] 拾取 提示
	if _near:
		var tip := "[E] 拾取"
		var tw := _font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE)
		draw_string(_font, Vector2(-tw.x * 0.5, -BOX_SIZE * 0.5 - 12.0), tip,
			HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, COL_TIP_OK)
	# 拾取结果提示（上浮 + 淡出）
	if _tip_life > 0.0 and _tip_text != "":
		var e := 1.0 - _tip_life / TIP_LIFE
		var tw2 := _font.get_string_size(_tip_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE)
		var c := Color(_tip_color.r, _tip_color.g, _tip_color.b,
			clampf(_tip_life / (TIP_LIFE * 0.6), 0.0, 1.0))
		draw_string(_font, Vector2(-tw2.x * 0.5, -BOX_SIZE * 0.5 - 12.0 - e * TIP_RISE),
			_tip_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, c)
