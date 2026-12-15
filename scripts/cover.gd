## 掩体：方形占位 + 真实碰撞（设计书 §2.7 A 类）
extends "res://scripts/scene_element.gd"

enum Kind { SOLID, LOW, BREAKABLE, SLAB_WALL }
# ^ SLAB_WALL 追加在末尾 = 3，前面 0~2 序号不变，现有 _build_level 调用不受影响

## 细长条墙：浅灰主色 + 橙色系裂纹（不靠颜色单独区分，靠"细长"这个形状本身）
const COL_SLAB_EDGE := Color(0.20, 0.23, 0.27, 1.0)
const COL_SLAB_DIM := Color(0.44, 0.48, 0.54, 1.0)

var kind := Kind.SOLID
var hp := 3
var max_hp := 3
var size := Vector2(34, 34)
## 细长条墙是否物理阻挡移动（Body 需要进 layer 1，见 _sync_blocking）
var blocks_movement := true

@onready var _shape_node: CollisionShape2D = get_node_or_null("Body/Collision")

func _ready() -> void:
	add_to_group("cover")
	_apply_kind()
	_sync_shape()
	_sync_blocking()
	# 场景架构重构 §五：加载 Sprite2D 底图（贴图缺失自动回退 _draw）
	# 传 size 让贴图按元素实际尺寸拉伸，避免外观与碰撞错位
	_load_prop_texture(_texture_name(), size)
	# 把本节点加进 Body 的组，供子弹 body_entered 判断
	var body := get_node_or_null("Body")
	if body != null:
		body.add_to_group("cover")

func _texture_name() -> String:
	match kind:
		Kind.LOW:
			return "cover_low"
		Kind.BREAKABLE:
			return "cover_breakable"
		Kind.SLAB_WALL:
			return "slab_h" if size.x >= size.y else "slab_v"
		_:
			# 2026-12-16 新贴图：方形石墩 / 宽石墙 / 竖直路障，按长宽比选图
			if size.x >= size.y * 2.5:
				return "cover_wide"
			if size.y >= size.x * 2.5:
				return "cover_tall"
			return "cover_solid"

func _apply_kind() -> void:
	match kind:
		Kind.BREAKABLE:
			label_text = "破掩"
			hp = 2
			max_hp = 2
			add_to_group("breakables")
		Kind.SLAB_WALL:
			label_text = "破墙"
			hp = 3
			max_hp = 3
			add_to_group("breakables")
			add_to_group("slab_elements")
		Kind.LOW:
			label_text = "矮掩"
		_:
			label_text = "掩"
	queue_redraw()

## 尺寸变化时同步碰撞体，避免外观与碰撞错位
## 坑：节点未入树时 get_node_or_null("Body/Collision") 拿不到，必须每次重新查
func _sync_shape() -> void:
	if _shape_node == null or not is_instance_valid(_shape_node):
		_shape_node = get_node_or_null("Body/Collision")
	if _shape_node == null:
		return
	var rect := RectangleShape2D.new()
	rect.size = size          # 与 _draw() 的 Rect2(-size*0.5, size) 完全同一份尺寸
	_shape_node.shape = rect
	_shape_node.position = Vector2.ZERO

## 细长条墙要真正阻挡移动。
## 本项目 player.gd 在 _ready 里强制 collision_mask = 1（只认 layer 1），
## enemy.tscn 的 mask = 7 也含 layer 1，所以墙的 Body 必须同时占据 layer 1 才能挡人。
## 只对 SLAB_WALL 生效，不影响原有掩体的弹道阻挡行为（layer 32 保留）。
func _sync_blocking() -> void:
	var body := get_node_or_null("Body") as StaticBody2D
	if body == null:
		return
	if kind == Kind.SLAB_WALL and blocks_movement:
		body.collision_layer = body.collision_layer | 1
	else:
		body.collision_layer = body.collision_layer & ~1

func setup(k: int, sz: Vector2) -> void:
	kind = k
	size = sz
	if is_inside_tree():
		_apply_kind()
		_sync_shape()
		_sync_blocking()

func is_danger() -> bool:
	return false

func _draw() -> void:
	var r := Rect2(-size * 0.5, size)

	# 地面投影：让掩体"站在地上"（美术方案 §1.3）
	_draw_ground_shadow(self, Vector2(0, size.y * 0.5), size.x * 0.5, size.y * 0.5)

	# 贴图模式：本体由 Sprite2D 承担，只画状态叠加（裂纹）与文字标注
	if _use_prop_texture:
		if kind == Kind.BREAKABLE and hp < max_hp:
			# 状态叠加：裂纹（规格 §5.3 保留代码绘制）
			var ratio: float = clampf(float(hp) / float(maxf(1, max_hp)), 0.0, 1.0)
			_draw_slab_crack(r, ratio)
		label_offset = Vector2(0, size.y * 0.5 + 4.0)
		_draw_label()
		return

	# 细长条墙走专门的绘制路径（板本体 + 端头 + 贯穿裂纹），不再叠通用矩形
	if kind == Kind.SLAB_WALL:
		var ratio: float = clampf(float(hp) / float(maxf(1, max_hp)), 0.0, 1.0)
		var base := COL_SLAB.lerp(COL_SLAB_DIM, 1.0 - ratio)
		draw_slab(self, r, base, COL_SLAB_EDGE, 1.5)
		_draw_slab_crack(r, ratio)
		label_offset = Vector2(0, size.y * 0.5 + 4.0)
		_draw_label()
		return

	var col := COL_SOLID
	match kind:
		Kind.LOW:
			col = COL_LOW
		Kind.BREAKABLE:
			col = COL_CRACK

	# 地点色调：掩体是中性元素，跟随地点色（美术方案 §1.5）
	col = themed(col)

	# 明暗三层：底暗 → 主体 → 顶部亮边（美术方案 §1.2「加明暗」）
	var dark_col := col.darkened(0.35)
	var light_col := col.lightened(0.22)
	draw_rect(r, dark_col, true)                                   # 暗面
	draw_rect(Rect2(r.position + Vector2(0, 2), r.size - Vector2(0, 2)), col, true)   # 主体
	var top_h := maxf(3.0, size.y * 0.18)
	draw_rect(Rect2(r.position + Vector2(0, 2), Vector2(r.size.x, top_h)), light_col, true)  # 顶亮面

	# 轮廓（美术方案 §1.1：最重要的辨识度来源）
	draw_rect(r, OUTLINE_COLOR, false, 1.5)

	if kind == Kind.LOW:
		var y := size.y * 0.5
		var x := -size.x * 0.5
		while x < size.x * 0.5:
			draw_line(Vector2(x, y), Vector2(x + 4, y), Color(0.8, 0.85, 0.9, 0.8), 1.0)
			x += 7.0
	elif kind == Kind.BREAKABLE:
		var pts := PackedVector2Array([
			Vector2(-6, -size.y * 0.5), Vector2(2, -4),
			Vector2(-3, 2), Vector2(6, size.y * 0.5)])
		draw_polyline(pts, Color(0.15, 0.12, 0.10, 0.9), 1.0)

	label_offset = Vector2(0, size.y * 0.5 + 4.0)
	_draw_label()

## 细长条墙的裂纹：沿长轴贯穿的锯齿。血量越低分段越多（视觉上"快断了"）
## 自动按长轴方向走，横条 / 竖条都成立
func _draw_slab_crack(r: Rect2, ratio: float) -> void:
	var horizontal: bool = size.x >= size.y
	var length: float = maxf(size.x, size.y)
	var segs := 3 + int((1.0 - ratio) * 3.0)
	var step: float = length / float(segs)
	var amp: float = minf(size.x, size.y) * 0.22
	var crack := PackedVector2Array()
	for i in range(segs + 1):
		var t := -length * 0.5 + step * float(i)
		var wob := amp if i % 2 == 1 else -amp
		if horizontal:
			crack.append(Vector2(t, wob))
		else:
			crack.append(Vector2(wob, t))
	if crack.size() >= 2:
		draw_polyline(crack, Color(0.13, 0.11, 0.10, 0.85), 1.0)

func hit_breakable(amount: int) -> void:
	if kind != Kind.BREAKABLE and kind != Kind.SLAB_WALL:
		return
	hp -= amount
	if hp <= 0:
		remove_from_group("breakables")
		remove_from_group("cover")
		remove_from_group("slab_elements")
		var body := get_node_or_null("Body")
		if body != null:
			body.remove_from_group("cover")
			# 墙碎了就别再挡路（layer 1 是玩家/敌人的碰撞层）
			if body is StaticBody2D:
				body.collision_layer = body.collision_layer & ~1
		queue_free()
	else:
		queue_redraw()
