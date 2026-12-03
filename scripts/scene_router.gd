## 场景路由（Autoload: SceneRouter）
## 负责据点/关卡场景切换，带简单的淡入淡出
extends Node

const TOWN_SCENE := "res://scenes/town.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"
const CAMP_SCENE := "res://scenes/camp.tscn"

var _transitioning := false
## 当前这一局的路线生成器实例（跨片段存活，负责推进与推送遭遇）
var current_run = null

func goto_town() -> void:
	_change_scene(TOWN_SCENE)

func goto_battle() -> void:
	_change_scene(BATTLE_SCENE)

## 死亡后回营地（M1：营地是重新出发的中转）
func goto_camp() -> void:
	_change_scene(CAMP_SCENE)

## 营地/据点出发：按 seed 生成新一局路线，推入首个遭遇，再进战斗
func start_run(seed_value: int = 0) -> void:
	var gen_script = load("res://scripts/run_generator.gd")
	if gen_script == null:
		push_error("run_generator.gd 加载失败，回退直接进战斗")
		_change_scene(BATTLE_SCENE)
		return

	current_run = gen_script.new()
	current_run.generate_run(seed_value)
	current_run.push_current_encounter()
	_change_scene(BATTLE_SCENE)

## 战斗结束后推进到下一片段：
## 还有片段 → 推下一个遭遇再进战斗；全部走完 → 回营地
func advance_run() -> void:
	if current_run == null:
		_change_scene(CAMP_SCENE)
		return
	current_run.advance_current_segment()
	if current_run.is_finished():
		current_run = null
		_change_scene(CAMP_SCENE)
		return
	current_run.push_current_encounter()
	_change_scene(BATTLE_SCENE)

func _change_scene(path: String) -> void:
	if _transitioning:
		return
	_transitioning = true
	get_tree().call_group("hud", "fade_out")
	await get_tree().create_timer(0.25).timeout
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("场景切换失败: %s (err=%d)" % [path, err])
	get_tree().call_group("hud", "fade_in")
	_transitioning = false
