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
const ICON_DIR := "res://assets/sprites/items/"

## 交互提示距离（与 battle.gd 的 _try_interact 阈值一致）
const REACH := 56.0
# 2026-12-16：原值 40/32 是早期 1280 逻辑坐标的遗留，320×180 逻辑分辨率下字大得盖住全屏；
# 改为与武器掉落物(10)/其他世界标签(8)一致的尺寸
const LABEL_SIZE := 8
const COUNT_SIZE := 7
const BOX_SIZE := 24.0
const TIP_LIFE := 1.2
const TIP_RISE := 26.0
const COL_TEXT := Color(0.878, 0.902, 0.93, 1.0)
const COL_TIP_OK := Color(0.93, 0.77, 0.47, 1.0)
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
	# 2026-12-16：地面上显示道具真实图标（8×8 像素画 ×2 = 16px），不再用色块 + 单字
	var ip := ICON_DIR + item_id + ".png"
	if ResourceLoader.exists(ip):
		_icon = load(ip) as Texture2D
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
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
		if is_inside_tree():
			var sfx := get_node_or_null("/root/Sfx")
			if sfx != null and sfx.has_method("play"):
				sfx.call("play", "pickup", -2.0)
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
func _draw() -> void:
	if _left or _data == null:
		return
	var color := _data.get_color(item_id)
	# 地面投影（图标悬在地面上方，影子固定在脚下）
	draw_colored_polygon(_ellipse(Vector2(0, 8), 7.0, 2.6), Color(0, 0, 0, 0.32))
	# 图标底衬柔光：让 8×8 图标从地面纹理里跳出来
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
	var glow_a := (0.34 if _near else 0.20) + 0.08 * pulse
	draw_circle(Vector2.ZERO, 10.5, Color(color.r, color.g, color.b, glow_a * 0.55))
	var bob := sin(Time.get_ticks_msec() * 0.0032 + global_position.x * 0.05) * 1.4
	if _icon != null:
		var s := 16.0
		draw_texture_rect(_icon, Rect2(-s * 0.5, -s * 0.5 + bob, s, s), false)
	else:
		var rect := Rect2(Vector2(-8, -8 + bob), Vector2(16, 16))
		draw_rect(rect, Color(color.r, color.g, color.b, 0.9), true)
		draw_rect(rect, Color(0.02, 0.02, 0.03, 0.9), false, 1.0)
	# 品质/类别色细边（不挡图标）
	if _near:
		draw_arc(Vector2.ZERO, 11.0, 0.0, TAU, 20, Color(0.93, 0.77, 0.47, 0.9), 1.0)
	# 数量角标（>1 才显示）
	if _font != null and count > 1:
		draw_string(_font, Vector2(4.0, 11.0), "×%d" % count,
			HORIZONTAL_ALIGNMENT_LEFT, -1, COUNT_SIZE, COL_TEXT)
	# 靠近时的 [E] 拾取 提示
	if _font != null and _near:
		var tip := "[E] 拾取 " + _data.get_name(item_id)
		var tw := _font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE)
		draw_string(_font, Vector2(-tw.x * 0.5, -14.0), tip,
			HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, COL_TIP_OK)
	# 拾取结果提示（上浮 + 淡出）
	if _font != null and _tip_life > 0.0 and _tip_text != "":
		var e := 1.0 - _tip_life / TIP_LIFE
		var tw2 := _font.get_string_size(_tip_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE)
		var c := Color(_tip_color.r, _tip_color.g, _tip_color.b,
			clampf(_tip_life / (TIP_LIFE * 0.6), 0.0, 1.0))
		draw_string(_font, Vector2(-tw2.x * 0.5, -14.0 - e * TIP_RISE),
			_tip_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, c)

func _ellipse(center: Vector2, rx: float, ry: float, n := 14) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts
