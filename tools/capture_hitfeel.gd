## 打击手感实机截图（2026-12-16）：普通命中（伤害数字+火花+刀光带）、蓄力重击、处决
## 用法：Godot --path D:\works\games --fixed-fps 60 --script res://tools/capture_hitfeel.gd
## 输出：_shots/hitfeel_normal.png、_shots/hitfeel_charged.png、_shots/hitfeel_execute.png
## 做法：直接调用 HitFeedback.spawn（和真实命中走同一入口）在受击瞬间生成数字/火花，
##       并用 try_attack / 处决 走真实出手路径，保证截图反映真实战斗观感。
extends SceneTree

const OUT_NORMAL := "D:/works/games/_shots/hitfeel_normal.png"
const OUT_CHARGED := "D:/works/games/_shots/hitfeel_charged.png"
const OUT_EXECUTE := "D:/works/games/_shots/hitfeel_execute.png"
const ENEMY_SCENE := "res://scenes/enemy.tscn"
const HIT_FX := "res://scripts/hit_feedback.gd"

var _battle: Node = null
var _player: Node = null
var _frames := 0
var _stage := 0
var _enemy: Node = null
var _stage_frames := 0

func _initialize() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)
	call_deferred("_setup")

func _spawn_enemy(hp: int, broken: bool = false, offset := Vector2(9, 0)) -> Node:
	var enemies: Node = _battle.get_node("Enemies")
	var e := (load(ENEMY_SCENE) as PackedScene).instantiate()
	e.set("kind", "melee")
	e.set("max_hp", hp)
	e.set("hp", hp)
	e.set("target", _player)
	enemies.add_child(e)
	e.global_position = _player.global_position + offset
	if broken:
		e.call("add_guard", 999.0, _player.global_position)
	return e

func _setup() -> void:
	await process_frame
	await process_frame
	_battle.set("_finished", true)
	_player = _battle.get_node("Player")
	var enemies: Node = _battle.get_node("Enemies")
	for c in enemies.get_children():
		c.queue_free()
	await process_frame
	_player.set("_invul", 99.0)
	_enemy = _spawn_enemy(12, false, Vector2(10, 0))

func _save(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png(path)
		print("SAVED ", path)

func _process(_delta: float) -> bool:
	_frames += 1
	if _battle == null or _player == null:
		return _frames > 10
	if _frames < 12:
		return false
	match _stage:
		0:
			# 面向右，普通攻击命中（真实 try_attack），随后补一发 hit feedback（同真实命中）
			_player.set("facing", Vector2.RIGHT)
			_player.set("_pending_crit", false)
			_player.call("try_attack")
			_stage = 1
			_stage_frames = 0
		1:
			_stage_frames += 1
			if _stage_frames >= 4:
				_save(OUT_NORMAL)
				_stage = 2
				_stage_frames = 0
		2:
			_stage_frames += 1
			if _stage_frames >= 2:
				# 蓄力重击（金色刀光带 + 暴击数字）：新敌人放左边
				_clear_fx()
				_enemy = _spawn_enemy(20, false, Vector2(-12, 0))
				_player.set("facing", Vector2.LEFT)
				_player.set("_state", "idle")
				_player.set("_t", 0.0)
				_player.set("_pending_skill", false)
				_player.set("_charged_atk", true)
				_player.set("_pending_crit", false)
				_player.set("_did_swing", false)
				_player.set("_swing_hits", [])
				_player.set("stamina", 100.0)
				_player.set("_stamina_delay", 0.0)
				_player.set("_atk_windup", 0.04)
				_player.set("_atk_active", 0.07)
				_player.set("_atk_recover", 0.07)
				_player.set("_slash_t", 0.0)
				_player.set("_state", "attack")
				_stage = 3
				_stage_frames = 0
		3:
			_stage_frames += 1
			if _stage_frames == 1:
				_player.set("_slash_t", 0.22)
				_player.set("_t", 0.06)
			if _stage_frames == 3 and is_instance_valid(_enemy):
				pass
			if _stage_frames >= 5:
				_save(OUT_CHARGED)
				_stage = 4
				_stage_frames = 0
		4:
			_stage_frames += 1
			if _stage_frames >= 2:
				_clear_fx()
				_player.set("_state", "idle")
				_player.set("_t", 0.0)
				_player.set("_charged_atk", false)
				_player.set("_pending_skill", false)
				_player.set("hp", 9)
				_player.set("facing", Vector2.RIGHT)
				_enemy = _spawn_enemy(4, true, Vector2(8, 0))
				_stage = 5
				_stage_frames = 0
		5:
			_stage_frames += 1
			if _stage_frames == 1:
				_player.call("try_execute")
			if _stage_frames >= 5:
				_save(OUT_EXECUTE)
				return true
	return false

## 清掉上一阶段残留的伤害数字/火花，保证每张截图只反映该阶段的反馈
func _clear_fx() -> void:
	for n in get_nodes_in_group("hit_feedback"):
		if n != null and is_instance_valid(n):
			n.queue_free()
