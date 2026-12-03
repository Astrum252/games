## 全局游戏状态（Autoload: GameState）
## 设计书 §5.3：据点状态单一状态机管理，按需序列化；存档 user:// JSON
## 分层：据点持久层（persistent）与关卡临时状态（run）分离
extends Node

signal state_changed
signal materials_changed(value: int)
signal affinity_changed(character: String, value: int)
signal story_unlocked(id: String)

const SAVE_PATH := "user://save.json"

# ---- 据点持久层（跨关卡保留） ----
var materials: int = 0                      # 从关卡带回的材料
var character_levels: Dictionary = {}       # 角色 -> 等级
var affinity: Dictionary = {}               # NPC/角色 -> 好感
var unlocked_story: Array[String] = []      # 已解锁剧情 id
var quests_done: Array[String] = []         # 已完成角色任务
var current_level: String = "level_outpost" # 当前选中的关卡 id（设计书 §2.6）
var cleared_levels: Array[String] = []      # 已通关的关卡 id

# ---- 关卡临时层（每次进关重置） ----
var run_active: bool = false
var run_kills: int = 0
var run_score: int = 0

func _ready() -> void:
	load_game()

# ---------- 据点操作 ----------
func add_materials(amount: int) -> void:
	materials += amount
	materials_changed.emit(materials)
	state_changed.emit()
	save_game()

func spend_materials(amount: int) -> bool:
	if materials < amount:
		return false
	materials -= amount
	materials_changed.emit(materials)
	state_changed.emit()
	save_game()
	return true

func get_level(character: String) -> int:
	return int(character_levels.get(character, 1))

func upgrade_character(character: String) -> bool:
	# 设计书：每个养成动作带角色信息（非纯数值按钮）
	var cost := get_level(character) * 2
	if not spend_materials(cost):
		return false
	character_levels[character] = get_level(character) + 1
	state_changed.emit()
	save_game()
	return true

func add_affinity(character: String, amount: int) -> void:
	affinity[character] = int(affinity.get(character, 0)) + amount
	affinity_changed.emit(character, affinity[character])
	state_changed.emit()
	_check_story_unlock(character)
	save_game()

func get_affinity(character: String) -> int:
	return int(affinity.get(character, 0))

func unlock_story(id: String) -> void:
	if id in unlocked_story:
		return
	unlocked_story.append(id)
	story_unlocked.emit(id)
	state_changed.emit()
	save_game()

func is_story_unlocked(id: String) -> bool:
	return id in unlocked_story

func _check_story_unlock(character: String) -> void:
	# 设计书 §2.3：养到节点解锁角色专属剧情，剧情揭示 Boss 弱点
	if get_affinity(character) >= 3 and get_level(character) >= 2:
		unlock_story("story_" + character)

# ---------- 关卡操作 ----------
func start_run() -> void:
	run_active = true
	run_kills = 0
	run_score = 0

func end_run() -> void:
	run_active = false

func record_kill() -> void:
	run_kills += 1
	run_score += 10

## 选择关卡（设计书 §2.6）
func select_level(id: String) -> void:
	current_level = id
	state_changed.emit()
	save_game()

## 标记关卡通关
func mark_level_cleared(id: String) -> void:
	if id in cleared_levels:
		return
	cleared_levels.append(id)
	state_changed.emit()
	save_game()

func is_level_cleared(id: String) -> bool:
	return id in cleared_levels

# ---------- 存档 ----------
func save_game() -> void:
	var data := {
		"materials": materials,
		"character_levels": character_levels,
		"affinity": affinity,
		"unlocked_story": unlocked_story,
		"quests_done": quests_done,
		"current_level": current_level,
		"cleared_levels": cleared_levels,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()

func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	materials = int(d.get("materials", 0))
	character_levels = d.get("character_levels", {})
	affinity = d.get("affinity", {})
	var stories = d.get("unlocked_story", [])
	unlocked_story.clear()
	for s in stories:
		unlocked_story.append(str(s))
	var quests = d.get("quests_done", [])
	quests_done.clear()
	for q in quests:
		quests_done.append(str(q))
	current_level = str(d.get("current_level", "level_outpost"))
	var cleared = d.get("cleared_levels", [])
	cleared_levels.clear()
	for c in cleared:
		cleared_levels.append(str(c))

func reset_save() -> void:
	# 调试用：清空存档
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	materials = 0
	character_levels.clear()
	affinity.clear()
	unlocked_story.clear()
	quests_done.clear()
	current_level = "level_outpost"
	cleared_levels.clear()
	state_changed.emit()
