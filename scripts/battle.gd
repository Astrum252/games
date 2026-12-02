## 战斗场景：功能键动作战斗 + 多种胜利条件（设计书 §2.5 §2.6 §2.7）
extends Node2D

@onready var player: CharacterBody2D = $Player
@onready var enemy_container: Node2D = $Enemies
@onready var bullet_container: Node2D = $Bullets
@onready var element_container: Node2D = $Elements
@onready var hud_label: Label = $UILayer/BattleHUD/VBox/InfoLabel
@onready var objective_label: Label = $UILayer/BattleHUD/VBox/ObjectiveLabel
@onready var result_panel: PanelContainer = $UILayer/ResultPanel
@onready var result_text: Label = $UILayer/ResultPanel/VBox/ResultText

const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const COVER_SCENE := preload("res://scenes/cover.tscn")
const TRAP_SCENE := preload("res://scenes/trap.tscn")
const MECH_SCENE := preload("res://scenes/mechanism.tscn")

# ---- 胜利条件（§2.6）----
enum Victory { TIME, KILL, TARGET }
@export var victory_mode: Victory = Victory.KILL
@export var time_target := 40.0
@export var kill_target := 12

# ---- 关卡参数 ----
const SPAWN_INTERVAL := 0.85
const MAX_ENEMIES := 9

var _finished := false
var _spawn_timer := 0.0
var _elapsed := 0.0
var _kills := 0
var _target_enemy: Node2D = null
var _in_combat := true

func _ready() -> void:
	add_to_group("battle")
	GameState.start_run()
	_build_level()
	player.stats_changed.connect(_on_stats_changed)
	player.died.connect(_on_player_died)
	result_panel.hide()
	_spawn_enemy()
	_refresh_hud()

# ---------------- 关卡布置（§2.7 最小集） ----------------
func _build_level() -> void:
	# 掩体：实心×3、半高×2、可破坏×2
	_add_cover(Vector2(430, 300), 0, Vector2(38, 38))
	_add_cover(Vector2(850, 300), 0, Vector2(38, 38))
	_add_cover(Vector2(640, 200), 0, Vector2(46, 30))
	_add_cover(Vector2(560, 470), 1, Vector2(52, 26))
	_add_cover(Vector2(760, 470), 1, Vector2(52, 26))
	_add_cover(Vector2(360, 520), 2, Vector2(34, 34))
	_add_cover(Vector2(920, 200), 2, Vector2(34, 34))

	# 陷阱：静态尖刺×4、周期地刺×3
	_add_trap(Vector2(520, 360), 0, Vector2(30, 26))
	_add_trap(Vector2(780, 360), 0, Vector2(30, 26))
	_add_trap(Vector2(640, 560), 0, Vector2(30, 26))
	_add_trap(Vector2(300, 260), 0, Vector2(30, 26))
	_add_trap(Vector2(700, 260), 1, Vector2(34, 28))
	_add_trap(Vector2(980, 420), 1, Vector2(34, 28))
	_add_trap(Vector2(380, 420), 1, Vector2(34, 28))

	# 机关：补给×1、开闸×1、传送×1
	_add_mech(Vector2(200, 520), 1)  # 补给
	_add_mech(Vector2(1080, 520), 0) # 闸
	_add_mech(Vector2(640, 120), 3)  # 核心

func _add_cover(pos: Vector2, kind: int, sz: Vector2) -> void:
	var c := COVER_SCENE.instantiate()
	c.set("kind", kind)
	c.set("size", sz)
	c.position = pos
	element_container.add_child(c)

func _add_trap(pos: Vector2, kind: int, sz: Vector2) -> void:
	var t := TRAP_SCENE.instantiate()
	t.set("kind", kind)
	t.set("size", sz)
	t.position = pos
	element_container.add_child(t)

func _add_mech(pos: Vector2, kind: int) -> void:
	var m := MECH_SCENE.instantiate()
	m.set("kind", kind)
	m.position = pos
	element_container.add_child(m)

# ---------------- 主循环 ----------------
func _physics_process(delta: float) -> void:
	if _finished:
		return
	_elapsed += delta

	_spawn_timer -= delta
	if _spawn_timer <= 0.0 and enemy_container.get_child_count() < MAX_ENEMIES:
		_spawn_timer = SPAWN_INTERVAL
		_spawn_enemy()

	_check_victory()
	_refresh_hud()

func _check_victory() -> void:
	match victory_mode:
		Victory.TIME:
			if _elapsed >= time_target:
				_finish(true)
		Victory.KILL:
			if _kills >= kill_target:
				_finish(true)
		Victory.TARGET:
			if _target_enemy == null or not is_instance_valid(_target_enemy):
				if _kills > 0:
					_finish(true)

func _spawn_enemy() -> void:
	var e := ENEMY_SCENE.instantiate()
	var kinds := ["melee", "melee", "charger", "ranged"]
	e.set("kind", kinds[randi() % kinds.size()])
	e.set("target", player)
	# 屏幕边缘生成
	var ang := randf() * TAU
	e.global_position = player.global_position + Vector2(cos(ang), sin(ang)) * 430.0
	enemy_container.add_child(e)

	# 击破目标模式：标记第一只为目标精英
	if victory_mode == Victory.TARGET and _target_enemy == null:
		e.set("max_hp", 10)
		e.set("hp", 10)
		e.set("guard_max", 20.0)
		e.set("locked_on", true)
		_target_enemy = e

func on_enemy_killed(enemy: Node) -> void:
	_kills += 1
	GameState.record_kill()
	var mat := randi_range(1, 3)
	GameState.add_materials(mat)
	if enemy == _target_enemy:
		_target_enemy = null

## 格挡成功 → 给最近的敌人累积破防（§2.5 防御转进攻）
func on_guard_success(guard_amount: float, at: Vector2) -> void:
	if guard_amount <= 0.0:
		return
	var best: Node2D = null
	var best_d := 90.0
	for e in enemy_container.get_children():
		if not is_instance_valid(e):
			continue
		var d: float = at.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	if best != null:
		best.call("add_guard", guard_amount, at)

func _on_stats_changed() -> void:
	_refresh_hud()

func _on_player_died() -> void:
	_finish(false)

func _finish(success: bool) -> void:
	if _finished:
		return
	_finished = true
	_in_combat = false
	# 设计书 §2.7：战斗结束，元素标签恢复正常
	for el in element_container.get_children():
		if el.has_method("set_combat"):
			el.call("set_combat", false)

	GameState.end_run()
	result_panel.show()
	var mode_name := ""
	match victory_mode:
		Victory.TIME: mode_name = "限时抵御 %.0f 秒" % time_target
		Victory.KILL: mode_name = "击杀 %d 个" % kill_target
		Victory.TARGET: mode_name = "击破目标"

	if success:
		result_text.text = "关卡完成！\n目标：%s\n击杀 %d | 材料 %d\n用时 %.1f 秒\n\n[E] 返回据点" % [
			mode_name, _kills, GameState.materials, _elapsed]
	else:
		result_text.text = "你被击倒了……\n目标：%s\n击杀 %d | 材料保留 %d\n\n[E] 返回据点" % [
			mode_name, _kills, GameState.materials]

func _unhandled_input(event: InputEvent) -> void:
	if _finished:
		if event is InputEventKey and event.pressed and event.keycode == KEY_E:
			SceneRouter.goto_town()
		return
	# 战斗中按 E 与机关交互
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		_try_interact()

func _try_interact() -> void:
	var best: Node2D = null
	var best_d := 56.0
	for m in get_tree().get_nodes_in_group("interactables"):
		if not is_instance_valid(m):
			continue
		var d: float = player.global_position.distance_to(m.global_position)
		if d < best_d:
			best_d = d
			best = m
	if best != null and best.has_method("interact"):
		best.call("interact", player)

func _refresh_hud() -> void:
	var objective := ""
	match victory_mode:
		Victory.TIME:
			objective = "目标：撑过 %.0f 秒（剩余 %.0f）" % [time_target, maxf(0.0, time_target - _elapsed)]
		Victory.KILL:
			objective = "目标：击杀 %d 个（%d/%d）" % [kill_target, _kills, kill_target]
		Victory.TARGET:
			objective = "目标：击破标记的精英（%s）" % ("存活" if _target_enemy != null else "已击破")

	var stamina := 0.0
	if player != null and "stamina" in player:
		stamina = player.stamina
	var hp := 0
	if player != null and "hp" in player:
		hp = player.hp

	if hud_label:
		hud_label.text = "HP %d | 体力 %d | 击杀 %d" % [hp, int(stamina), _kills]
	if objective_label:
		objective_label.text = objective
