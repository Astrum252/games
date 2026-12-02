## 战斗场景：土豆兄弟式高密度弹幕/割草灰盒（设计书 §2.2）
## 玩家移动 + 自动攻击，敌人波次生成，击杀计分，结算带回材料
extends Node2D

@onready var player: CharacterBody2D = $Player
@onready var enemy_container: Node2D = $Enemies
@onready var bullet_container: Node2D = $Bullets
@onready var hud: CanvasLayer = $UILayer/HUD
@onready var hud_label: Label = $UILayer/BattleHUD/Label
@onready var result_panel: PanelContainer = $UILayer/ResultPanel
@onready var result_text: Label = $UILayer/ResultPanel/VBox/ResultText

const SPEED := 200.0
const BULLET_SPEED := 360.0
const FIRE_INTERVAL := 0.35
const RUN_DURATION := 40.0        # 灰盒单局时长（秒），M0 用短局验证闭环
const ENEMY_SPAWN_INTERVAL := 0.6

var _time_left := RUN_DURATION
var _fire_timer := 0.0
var _spawn_timer := 0.0
var _finished := false
var _player_hp := 5
var _enemy_scene: PackedScene

func _ready() -> void:
	GameState.start_run()
	_enemy_scene = preload("res://scenes/enemy.tscn")
	hud.set_info("战斗 — WASD/方向键移动，自动攻击，撑过 %d 秒" % int(RUN_DURATION))
	result_panel.hide()
	_update_hud()

func _physics_process(delta: float) -> void:
	if _finished:
		return

	# 玩家移动
	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	player.velocity = input * SPEED
	player.move_and_slide()

	# 自动攻击：找最近敌人发射弹丸
	_fire_timer -= delta
	if _fire_timer <= 0:
		_fire_timer = FIRE_INTERVAL
		var target := _find_nearest_enemy()
		if target:
			_fire_bullet(target.global_position)

	# 生成敌人
	_spawn_timer -= delta
	if _spawn_timer <= 0:
		_spawn_timer = ENEMY_SPAWN_INTERVAL
		_spawn_enemy()

	# 敌人接触伤害
	for e in enemy_container.get_children():
		if player.global_position.distance_to(e.global_position) < 20.0:
			_on_player_hit(e)
			break

	# 计时
	_time_left -= delta
	if _time_left <= 0:
		_finish(true)

	_update_hud()

func _find_nearest_enemy() -> Node2D:
	var nearest: Node2D = null
	var best := 1e9
	for e in enemy_container.get_children():
		var d := player.global_position.distance_to(e.global_position)
		if d < best:
			best = d
			nearest = e
	return nearest

func _fire_bullet(target_pos: Vector2) -> void:
	var bullet: Area2D = preload("res://scenes/bullet.tscn").instantiate()
	bullet.global_position = player.global_position
	var dir := (target_pos - player.global_position).normalized()
	bullet.set("direction", dir)
	# 敌人是 Area2D，Area2D 之间用 area_entered（body_entered 只对 PhysicsBody 触发）
	bullet.area_entered.connect(_on_bullet_hit.bind(bullet))
	bullet_container.add_child(bullet)

func _on_bullet_hit(body: Node, bullet: Area2D) -> void:
	if body.is_in_group("enemies"):
		body.queue_free()
		bullet.queue_free()
		GameState.record_kill()
		# 掉落材料：直接入账（灰盒），结算时统一展示
		var mat := randi_range(1, 3)
		GameState.add_materials(mat)
		_spawn_pickup(body.global_position, mat)

func _spawn_pickup(pos: Vector2, amount: int) -> void:
	var p: Node2D = preload("res://scenes/pickup.tscn").instantiate()
	p.global_position = pos
	p.set("amount", amount)
	add_child(p)

func _spawn_enemy() -> void:
	var e = _enemy_scene.instantiate()
	# 在屏幕边缘外生成
	var angle := randf() * TAU
	var radius := 420.0
	e.global_position = player.global_position + Vector2(cos(angle), sin(angle)) * radius
	e.set("target", player)
	enemy_container.add_child(e)

func _on_player_hit(body: Node) -> void:
	if body.is_in_group("enemies"):
		_player_hp -= 1
		body.queue_free()
		if _player_hp <= 0:
			_finish(false)

func _finish(success: bool) -> void:
	if _finished:
		return
	_finished = true
	GameState.end_run()
	result_panel.show()
	if success:
		result_text.text = "关卡完成！\n击杀 %d | 得分 %d\n带回材料：累计 %d\n\n[E] 返回据点" % [
			GameState.run_kills, GameState.run_score, GameState.materials]
	else:
		result_text.text = "你被击倒了……\n击杀 %d | 得分 %d\n材料已保留：%d\n\n[E] 返回据点" % [
			GameState.run_kills, GameState.run_score, GameState.materials]

func _unhandled_input(event: InputEvent) -> void:
	if _finished and event is InputEventKey and event.pressed and event.keycode == KEY_E:
		SceneRouter.goto_town()

func _update_hud() -> void:
	hud_label.text = "时间 %ds | 击杀 %d | HP %d" % [
		max(0, int(_time_left)), GameState.run_kills, _player_hp]
