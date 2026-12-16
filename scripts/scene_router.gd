## 场景路由（Autoload: SceneRouter）
## 负责据点/关卡场景切换，带简单的淡入淡出
extends Node

const TOWN_SCENE := "res://scenes/town.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"
const CAMP_SCENE := "res://scenes/camp.tscn"
const ENDING_SCENE := "res://scenes/ending.tscn"

var _transitioning := false
## 测试钩子：为 true 时不真正切场景，只把目标记进 _spy_scenes（验证脚本用）。
var _spy_scenes := false
var _spy_dispatched: Array[String] = []
## 当前这一局的路线生成器实例（跨片段存活，负责推进与推送遭遇）
var current_run = null

func goto_town() -> void:
	_change_scene(TOWN_SCENE)

func goto_battle() -> void:
	_change_scene(BATTLE_SCENE)

## 死亡后回营地（M1：营地是重新出发的中转）
func goto_camp() -> void:
	_change_scene(CAMP_SCENE)

## 营地/据点出发：按 seed 生成新一局路线，推入首个遭遇，再进战斗。
## 返回推入的「当前遭遇」字典（空字典 = 生成失败）；返回值供调用方记录进度。
func start_run(seed_value: int = 0) -> Dictionary:
	var gen_script = load("res://scripts/run_generator.gd")
	if gen_script == null:
		push_error("run_generator.gd 加载失败，回退直接进战斗")
		_change_scene(BATTLE_SCENE)
		return {}

	current_run = gen_script.new()
	current_run.generate_run(seed_value)
	# 2026-12-16：新旅程开始 → 清零整局累计（击杀/用时/段数）
	GameState.begin_journey()
	# 把整局路线写进 GameState，供小地图 / 路线预览读取。
	# 之前完全没有这一步，小地图只能拿兜底数据（单地点单片段），看起来永远不动。
	GameState.clear_run_boons()   # 新的一局：清空上一局的祝福
	GameState.set_run_data(current_run.to_dict())
	var cfg: Dictionary = current_run.push_current_encounter()
	var _pos: Dictionary = current_run.position()
	GameState.set_run_position(int(_pos.get("area", 0)), int(_pos.get("segment", 0)))
	_change_scene(BATTLE_SCENE)
	return cfg

## 放弃当前这一局（死亡 / 关卡模式退出时调用）：清掉内部生成器和路线数据，
## 避免上一局的 current_run 残留到下一局或让 advance_run 推进到旧局。
func abandon_run() -> void:
	current_run = null
	if GameState.has_meta("current_encounter"):
		GameState.remove_meta("current_encounter")
	GameState.clear_run_data()

## 战斗结束后推进到下一片段：
## 还有片段 → 推下一个遭遇再进战斗；全部走完 → 归家结局（ending），由结局画面按 E 回营地。
func advance_run() -> void:
	if current_run == null:
		GameState.clear_run_data()
		_change_scene(CAMP_SCENE)
		return
	current_run.advance_current_segment()
	if current_run.is_finished():
		current_run = null
		# 走完一整局（6 地点 × 3 段）：记录归家（含本局摘要/次数）→ 清路线 → 进归家结局
		GameState.note_journey_segment()
		GameState.record_journey()
		GameState.clear_run_data()
		if ResourceLoader.exists(ENDING_SCENE):
			_change_scene(ENDING_SCENE)
		else:
			_change_scene(CAMP_SCENE)
		return
	GameState.note_journey_segment()
	current_run.push_current_encounter()
	# 更新小地图上的位置
	GameState.set_run_data(current_run.to_dict())
	var _pos: Dictionary = current_run.position()
	GameState.set_run_position(int(_pos.get("area", 0)), int(_pos.get("segment", 0)))
	_change_scene(BATTLE_SCENE)

## 归家结局按 E 后调用：回营地开始下一段旅程（路线数据已在一局结束时清空）。
func leave_ending_to_camp() -> void:
	if GameState.has_meta("current_encounter"):
		GameState.remove_meta("current_encounter")
	GameState.clear_run_boons()
	_change_scene(CAMP_SCENE)

## 场景切换（带淡入淡出）。
##
## 三个曾经的问题，都在这里修掉：
## 1. `change_scene_to_file` 之后节点树已换，`call_group("hud","fade_in")`
##    可能找不到 HUD → 新场景永远停在黑屏。改为切换前先淡入，
##    或切换后下一帧再喊（用 await process_frame）。
## 2. `_transitioning` 只在函数末尾重置。如果 await 期间发生异常
##    （比如被切换的目标场景加载失败、树被释放），标志永远为 true，
##    之后**所有场景切换都静默失败**，游戏卡死在一个场景里。
##    改为 try 语义：先记录请求，无论如何都解锁。
## 3. 连续点击（比如狂按 E）会叠加多次切换请求。用 pending 队列只保留最后一次。
var _pending_scene: String = ""

func _change_scene(path: String) -> void:
	# 测试钩子：只记录请求，不真正切场景
	if _spy_scenes:
		_spy_dispatched.append(path)
		return
	# 已经在切换中：记下最后一次请求，等当前切换完成后执行
	if _transitioning:
		_pending_scene = path
		return
	_transitioning = true
	_do_change(path)

func _do_change(path: String) -> void:
	var tree := get_tree()
	if tree == null:
		_transitioning = false
		return

	tree.call_group("hud", "fade_out")
	await tree.create_timer(0.25).timeout

	# await 期间树可能已被销毁（退出游戏）
	if not is_inside_tree():
		_transitioning = false
		return
	tree = get_tree()
	if tree == null:
		_transitioning = false
		return

	var err := tree.change_scene_to_file(path)
	if err != OK:
		push_error("场景切换失败: %s (err=%d)" % [path, err])
		_transitioning = false
		return

	# 切换后等一帧，让新场景的 HUD 进树，再淡入
	await tree.process_frame
	if is_inside_tree():
		var t2 := get_tree()
		if t2 != null:
			t2.call_group("hud", "fade_in")

	_transitioning = false

	# 有排队请求就接着切
	if _pending_scene != "":
		var nxt := _pending_scene
		_pending_scene = ""
		_change_scene(nxt)
