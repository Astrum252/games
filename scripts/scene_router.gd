## 场景路由（Autoload: SceneRouter）
## 负责据点/关卡场景切换，带简单的淡入淡出
extends Node

const TOWN_SCENE := "res://scenes/town.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"
const CAMP_SCENE := "res://scenes/camp.tscn"
const MAIN_SCENE := "res://scenes/main.tscn"

var _transitioning := false
## 当前这一局的路线生成器实例（跨片段存活，负责推进与推送遭遇）
var current_run = null

func goto_town() -> void:
	_change_scene(TOWN_SCENE)

func goto_battle() -> void:
	_change_scene(BATTLE_SCENE)

## 回主菜单（美术第六轮：据点/营地的暂停菜单需要「回主菜单」入口）
func goto_main() -> void:
	_change_scene(MAIN_SCENE)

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
	# 把整局路线写进 GameState，供小地图 / 路线预览读取。
	# 之前完全没有这一步，小地图只能拿兜底数据（单地点单片段），看起来永远不动。
	GameState.set_run_data(current_run.to_dict())
	var cfg: Dictionary = current_run.push_current_encounter()
	# 记录最远到达（死亡结算「走到了 X」与营地「最远到达」都读它）。
	# 原来只有 camp.gd 自己那份实现记了这一笔，走 start_run 的路径漏掉了。
	GameState.record_area_reached(str(cfg.get("area_id", "")), str(cfg.get("area_name", "")))
	var _pos: Dictionary = current_run.position()
	GameState.set_run_position(int(_pos.get("area", 0)), int(_pos.get("segment", 0)))
	_change_scene(BATTLE_SCENE)

## 美术第九轮（设计书 §3.5）：原地重试当前片段。
## 不推进路线、不清进度 —— 玩家只是把这一场重打一遍。
## keep 是 battle.gd 保存下来的当前遭遇；写回 GameState 后重新进战斗场景即可。
func restart_current_encounter(keep: Dictionary) -> void:
	if keep.is_empty():
		_change_scene(CAMP_SCENE)
		return
	# battle.gd 用 GameState 的 meta "current_encounter" 取遭遇（没有 push_encounter 方法）
	GameState.set_meta("current_encounter", keep)
	var pos: Dictionary = GameState.get_run_position()
	GameState.set_run_position(int(pos.get("area", 0)), int(pos.get("segment", 0)))
	_change_scene(BATTLE_SCENE)

## 战斗结束后推进到下一片段：
## 还有片段 → 推下一个遭遇再进战斗；全部走完 → 回营地
func advance_run() -> void:
	if current_run == null:
		GameState.clear_run_data()
		_change_scene(CAMP_SCENE)
		return
	current_run.advance_current_segment()
	if current_run.is_finished():
		# 美术第七轮：整条路线走完 = 主线完成，标记后进营地。
		# 结局面板由营地负责弹（营地是"回到安全处"的语义位置，
		# 在战斗场景里弹会显得像"这一场打完就结局了"，语义不对）。
		GameState.set_meta("run_completed", true)
		current_run = null
		GameState.clear_run_data()
		_change_scene(CAMP_SCENE)
		return
	current_run.push_current_encounter()
	# 更新小地图上的位置
	GameState.set_run_data(current_run.to_dict())
	var _pos: Dictionary = current_run.position()
	GameState.set_run_position(int(_pos.get("area", 0)), int(_pos.get("segment", 0)))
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
