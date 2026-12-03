## 弹丸：玩家/敌人共用（设计书 §2.5）
## hostile=true 表示敌方子弹，blockable 决定能否被格挡
extends Area2D

var direction: Vector2 = Vector2.RIGHT
var speed := 360.0
var hostile := false
var blockable := true
var damage := 1
var guard_damage := 3.0
## 发射者：完美格挡时用于反伤（设计书 §2.5「格挡瞬间命中则零伤并反伤」）
var shooter: Node2D = null

var _life := 2.0

func _ready() -> void:
	monitoring = true
	# 玩家子弹只撞敌人层(4)，敌方子弹只撞玩家层(2)
	if hostile:
		collision_layer = 8
		collision_mask = 2
		add_to_group("hostile_bullets")
	else:
		collision_layer = 16
		collision_mask = 4 | 32   # 敌人 + 掩体
		add_to_group("player_bullets")

	area_entered.connect(_on_area)
	# 掩体是 StaticBody2D，用 body_entered
	body_entered.connect(_on_body)
	queue_redraw()

func _physics_process(delta: float) -> void:
	global_position += direction * speed * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()

func _on_area(other: Area2D) -> void:
	if other == null or not is_instance_valid(other):
		return
	if hostile:
		return
	if other.is_in_group("enemies"):
		other.call("take_damage", damage, global_position)
		queue_free()

func _on_body(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	if body.is_in_group("cover"):
		# 设计书 §2.7：掩体挡弹道
		if body.has_method("hit_breakable"):
			body.call("hit_breakable", 1)
		queue_free()
		return
	if hostile and body.is_in_group("player"):
		if body.has_method("receive_hit"):
			# 传 shooter 以便完美格挡时反伤来源（旧三参调用仍兼容）
			var res: Dictionary = body.call("receive_hit", damage, guard_damage, blockable, shooter)
			# 格挡成功时把破防值回传给最近的敌人（由 battle 统计）
			if res.get("blocked", false):
				var battle := get_tree().get_first_node_in_group("battle")
				if battle != null and battle.has_method("on_guard_success"):
					battle.call("on_guard_success", res.get("guard", 0.0), global_position)
		queue_free()

func _draw() -> void:
	var col := Color(0.55, 0.95, 1.0, 1.0)
	if hostile:
		# 可格挡=橙，必须闪避=紫（设计书 §2.5）
		col = Color(1.0, 0.62, 0.25, 1.0) if blockable else Color(0.85, 0.25, 0.95, 1.0)
	draw_circle(Vector2.ZERO, 3.5, col)
	if not blockable and hostile:
		# 必须闪避的子弹加个尖刺外圈，形状上也能区分
		draw_arc(Vector2.ZERO, 5.5, 0.0, TAU, 8, col, 1.0)
