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
@onready var camera: Camera2D = $Camera2D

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

# ---- 关卡配置（设计书 §2.6：一关一设计）----
## 由据点选关写入 GameState.current_level，这里读出来覆盖上面的默认值
var level_config: Dictionary = {}
var _enemy_mix: Array = ["melee", "melee", "charger", "ranged"]

var _finished := false
var _spawn_timer := 0.0
var _elapsed := 0.0
var _kills := 0
var _target_enemy: Node2D = null
var _in_combat := true

# ---- 打击感（设计书 §4.2）----
const Juice := preload("res://scripts/juice.gd")
var _juice: Juice = null

func _ready() -> void:
	add_to_group("battle")
	_load_level_config()
	GameState.start_run()
	_build_level()
	_juice = Juice.new(self, camera)
	player.stats_changed.connect(_on_stats_changed)
	player.died.connect(_on_player_died)
	result_panel.hide()
	_spawn_enemy()
	_refresh_hud()

# ---------------- 关卡配置（§2.6） ----------------
## 读 GameState.current_level 对应的配置；读不到时保持 @export 默认值（直接跑 battle.tscn 调试也不会崩）
func _load_level_config() -> void:
	var level_id: String = GameState.current_level
	level_config = DataLoader.get_level(level_id)
	if level_config.is_empty():
		# 回退：无配置（比如直接运行本场景调试）→ 用 @export 默认值
		level_config = {}
		return

	# 胜利条件
	match str(level_config.get("victory", "")).to_lower():
		"time":
			victory_mode = Victory.TIME
		"target":
			victory_mode = Victory.TARGET
		"kill":
			victory_mode = Victory.KILL

	if int(level_config.get("time_target", 0)) > 0:
		time_target = float(level_config.get("time_target", time_target))
	if int(level_config.get("kill_target", 0)) > 0:
		kill_target = int(level_config.get("kill_target", kill_target))

	# 敌人组合
	var mix = level_config.get("enemy_mix", [])
	if typeof(mix) == TYPE_ARRAY and not mix.is_empty():
		_enemy_mix.clear()
		for m in mix:
			_enemy_mix.append(str(m))

# ---------------- 关卡布置（§2.7 最小集） ----------------
func _build_level() -> void:
	var layout := str(level_config.get("layout", "open"))
	if layout == "tight":
		_build_layout_tight()
	else:
		_build_layout_open()

## 开阔布局：元素分散，留出走位空间
func _build_layout_open() -> void:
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

	# 机关：补给×1、开闸×1、核心×1
	_add_mech(Vector2(200, 520), 1)  # 补给
	_add_mech(Vector2(1080, 520), 0) # 闸
	_add_mech(Vector2(640, 120), 3)  # 核心

	# 设计书 §2.7：六边形(动态/周期) + 细长条(连接/可破坏) 从"待用"变"已用"
	_add_mech(Vector2(470, 150), 5)  # 周期闸（六边形机关，自动开合）
	_add_mech(Vector2(1010, 300), 5) # 周期闸（六边形机关，自动开合）
	_add_cover(Vector2(640, 430), 3, Vector2(160, 18)) # 细长条可破坏墙（横向，真阻挡）

## 狭窄布局：掩体密集、通道压缩，逼玩家贴墙走位（守住阵地类关卡）
func _build_layout_tight() -> void:
	# 两侧夹墙形成通道，中间留一条窄路
	_add_cover(Vector2(420, 360), 0, Vector2(40, 200))
	_add_cover(Vector2(860, 360), 0, Vector2(40, 200))
	_add_cover(Vector2(640, 480), 0, Vector2(180, 36))
	_add_cover(Vector2(640, 240), 0, Vector2(180, 36))

	# 通道内的矮掩体（可借掩体躲弹）
	_add_cover(Vector2(560, 400), 1, Vector2(48, 24))
	_add_cover(Vector2(720, 400), 1, Vector2(48, 24))
	_add_cover(Vector2(560, 320), 1, Vector2(48, 24))
	_add_cover(Vector2(720, 320), 1, Vector2(48, 24))

	# 可破坏掩体（制造临时通路）
	_add_cover(Vector2(640, 360), 2, Vector2(36, 36))

	# 陷阱密布于通道两端，压缩安全区
	_add_trap(Vector2(640, 560), 0, Vector2(30, 26))
	_add_trap(Vector2(480, 200), 0, Vector2(30, 26))
	_add_trap(Vector2(800, 200), 0, Vector2(30, 26))
	_add_trap(Vector2(640, 150), 1, Vector2(34, 28))
	_add_trap(Vector2(400, 520), 1, Vector2(34, 28))
	_add_trap(Vector2(880, 520), 1, Vector2(34, 28))

	# 补给放在通道中央（战斗中可冒险回血）
	_add_mech(Vector2(640, 300), 1)  # 补给
	_add_mech(Vector2(240, 360), 5)  # 周期闸（六边形）
	_add_mech(Vector2(1040, 360), 5) # 周期闸（六边形）

	# 细长条墙封住通道一侧（打碎才能绕后）
	_add_cover(Vector2(640, 420), 3, Vector2(140, 18))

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
	# 打击感：震屏衰减 + 顿帧兜底（放在 _finished 早退之前，结算后也要收尾）
	if _juice != null:
		_juice.tick()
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
	# 敌人组合按关卡配置（§2.6），无配置时用默认混合
	var kinds: Array = _enemy_mix if not _enemy_mix.is_empty() else ["melee", "melee", "charger", "ranged"]
	e.set("kind", str(kinds[randi() % kinds.size()]))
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
	# 击杀打击感：顿帧（最强档）+ 重震屏 + 碎片。enemy 可能正在 queue_free，
	# 只在有效时取位置，无效则用玩家前方兜底，绝不持有引用。
	if _juice != null:
		_juice.hitstop(Juice.HITSTOP_SLOW_KILL, Juice.HITSTOP_TIME_KILL)
		_juice.shake(Juice.SHAKE_KILL, Juice.SHAKE_TIME_KILL)
		var at := player.global_position + Vector2(0, -12)
		if enemy != null and is_instance_valid(enemy):
			at = (enemy as Node2D).global_position
		_juice.debris(at)

## 格挡成功 → 给最近的敌人累积破防（§2.5 防御转进攻）
func on_guard_success(guard_amount: float, at: Vector2) -> void:
	if guard_amount <= 0.0:
		return
	# 格挡打击感：只给轻震屏，不顿帧（顿帧留给击杀，保持克制）
	if _juice != null:
		_juice.shake(Juice.SHAKE_GUARD, Juice.SHAKE_TIME_GUARD)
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
	if success and not level_config.is_empty():
		# 记录通关（供据点显示进度）
		GameState.mark_level_cleared(str(level_config.get("id", "")))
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
		var lv_name := str(level_config.get("name", ""))
		var prefix := ("【%s】" % lv_name) if lv_name != "" else ""
		hud_label.text = "%sHP %d | 体力 %d | 击杀 %d" % [prefix, hp, int(stamina), _kills]
	if objective_label:
		objective_label.text = objective

# ---------------- 打击感辅助（§4.2，新增于文件末尾，未触碰上方既有函数） ----------------
## 清掉一切残留打击感状态：time_scale 回 1.0、相机回基准位。
## 幂等，可在任何时机调用；_juice 为空时直接兜底 Engine.time_scale。
func reset_juice() -> void:
	if _juice != null:
		_juice.hitstop_release()
		_juice.reset_camera()
	else:
		Juice.force_restore()

## 供其它战斗逻辑（如处决/重击）复用的一处轻量打击感调用
func punch(shake_px: float = Juice.SHAKE_NORMAL, stop: float = -1.0) -> void:
	if _juice == null:
		return
	_juice.shake(shake_px)
	if stop > 0.0:
		_juice.hitstop(stop, Juice.HITSTOP_TIME_KILL)
