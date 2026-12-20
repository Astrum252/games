## 场景路由（Autoload: SceneRouter）
## 负责据点/关卡场景切换，带简单的淡入淡出
##
## 【骨架改造】原来这里是 start_run()：每次出发 generate_run(seed) 生成一条
## 一次性路线，打完就丢。设计书 §1.5 要的是「自由进出、没有『局』的概念」，
## 所以改成 enter_area(area_id)：玩家在据点**自己选**去哪，进去只做一件事，
## 做完回据点，地点状态持久化。
##
## run_generator.gd 保留着（它的敌人掷点/模板池逻辑仍被 world_state 复用），
## 但不再作为驱动方式。
extends Node

const TOWN_SCENE := "res://scenes/town.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"
const CAMP_SCENE := "res://scenes/camp.tscn"
const MAIN_SCENE := "res://scenes/main.tscn"

const WorldStateScript := preload("res://scripts/world_state.gd")

var _transitioning := false
## 测试钩子：打开后把每次切换请求记进 _spy_dispatched（headless 下 change_scene 不真正执行，
## 测试用它断言"该切到哪个场景"。平时关闭，不影响运行时行为。）
var _spy_scenes := false
var _spy_dispatched: Array[String] = []
var _pending_scene: String = ""

## 世界状态机（跨场景存活）。这是整个自由探索结构的核心。
var world = null

## 兼容旧接口：一些测试和脚本还在读 current_run。
## 新结构下没有"整局路线"了，恒为 null。
var current_run = null

func _ready() -> void:
	_ensure_world()

func _ensure_world() -> void:
	if world != null:
		return
	world = WorldStateScript.new()
	world.call("load_defs")
	# 从 GameState 读回持久化的世界状态（读档后世界还在）
	var saved: Dictionary = GameState.get_world_state()
	if not saved.is_empty():
		world.call("from_dict", saved)

## 世界状态有变化 → 写进 GameState（它负责落盘）
func _persist_world() -> void:
	if world == null:
		return
	GameState.set_world_state(world.call("to_dict"))

# ==================================================================
# 场景切换
# ==================================================================

func goto_town() -> void:
	_change_scene(TOWN_SCENE)

func goto_battle() -> void:
	_change_scene(BATTLE_SCENE)

func goto_main() -> void:
	_change_scene(MAIN_SCENE)

func goto_camp() -> void:
	_change_scene(CAMP_SCENE)

# ==================================================================
# 自由探索主接口
# ==================================================================

## 放弃当前这一趟（不结算世界状态，直接回营地）
func abandon_run() -> void:
	current_run = null
	if GameState.has_meta("current_encounter"):
		GameState.remove_meta("current_encounter")
	GameState.clear_run_data()

## 玩家在据点选了一个地点 → 进那个地点。
## 这是替代 start_run() 的入口：不再"开一局"，而是"去一个地方"。
func enter_area(area_id: String) -> void:
	_ensure_world()
	if world == null:
		push_error("[SceneRouter] 世界状态不可用")
		return
	if not bool(world.call("can_enter", area_id)):
		push_warning("[SceneRouter] 地点不存在：%s" % area_id)
		return
	var enc: Dictionary = world.call("enter_area", area_id)
	if enc.is_empty():
		push_warning("[SceneRouter] 生成遭遇失败：%s" % area_id)
		return
	# 遭遇交给 battle（它读 GameState 的 meta "current_encounter"）
	GameState.set_meta("current_encounter", enc)
	GameState.record_area_reached(area_id, str(enc.get("area_name", area_id)))
	GameState.current_area_id = area_id
	_persist_world()
	_change_scene(BATTLE_SCENE)

## 这一趟做完了 → 结算世界状态 → 回据点。
## outcome: "cleared" / "left" / "died"
func finish_area(area_id: String, outcome: String) -> void:
	_ensure_world()
	if world != null:
		world.call("finish_area", area_id, outcome)
		_persist_world()
	GameState.remove_meta("current_encounter")
	goto_camp()

## 地点列表（据点选择界面用）
func list_places() -> Array:
	_ensure_world()
	if world == null:
		return []
	return world.call("all_places")

## 正在变坏的地点（据点预警用，设计书 §2.2.2「失效前有征兆」）
func threatened_places() -> Array:
	_ensure_world()
	if world == null:
		return []
	return world.call("threatened_places")

# ==================================================================
# 兼容旧接口（测试与老代码还在调）
# ==================================================================

## 【已废弃】旧的一次性路线入口。现在等价于"进第一个地点"。
## 保留是为了不让老测试直接崩，内部已经不走 run_generator 了。
func start_run(seed_value: int = 0) -> void:
	_ensure_world()
	var places: Array = list_places()
	if places.is_empty():
		_change_scene(BATTLE_SCENE)
		return
	# 选第一个没清剿的地点（最接近旧行为：从路线开头开始）
	var target := str((places[0] as Dictionary).get("id", ""))
	for p in places:
		if not bool((p as Dictionary).get("cleared", false)):
			target = str((p as Dictionary).get("id", ""))
			break
	enter_area(target)

## 【已废弃】旧接口：推进到下一片段。现在等价于"这一趟做完了，回据点"。
func advance_run() -> void:
	var area := str(GameState.current_area_id)
	if area == "":
		goto_camp()
		return
	finish_area(area, "cleared")

## 美术第九轮（设计书 §3.5）：原地重试当前片段。
## 自由探索结构下仍然有意义：你死了，这一场可以重打，不用回据点重走。
func restart_current_encounter(keep: Dictionary) -> void:
	if keep.is_empty():
		goto_camp()
		return
	GameState.set_meta("current_encounter", keep)
	_change_scene(BATTLE_SCENE)

# ==================================================================
# 场景切换实现
# ==================================================================

func _change_scene(path: String) -> void:
	if _spy_scenes:
		_spy_dispatched.append(path)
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
