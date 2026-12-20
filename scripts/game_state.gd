## 全局游戏状态（Autoload: GameState）
## 设计书 §5.3：据点状态单一状态机管理，按需序列化；存档 user:// JSON
## 分层：据点持久层（persistent）与关卡临时状态（run）分离
##
## M1-D 增量（开发总纲 §5.5 / §5.7，只增不改）：
##   · 传世保留：死亡时粗制/优良全清，只留一把传世（legend_weapon），下局开局自动装备
##   · 传世目标制：本局达到击杀/地点数目标 → 本局结束解锁一把传世（不靠概率）
##   · 存档扩展：传世武器 + 已解锁地点 + 最远到达 + 背包数据（inventory.to_dict()）
##   · 原有字段（materials / character_levels / affinity / unlocked_story /
##     current_level / cleared_levels / quests_done）全部保持原样，只做增量
extends Node

signal state_changed
signal materials_changed(value: int)
signal affinity_changed(character: String, value: int)
signal story_unlocked(id: String)
## M1-D：保留的传世武器发生变化（营地 / HUD / 测试用）
signal legend_changed(weapon: Dictionary)

const SAVE_PATH := "user://save.json"

## 美术第五轮：接入存档安全层。
## save_manager.gd 早就写好了（原子写 + 自校验 + 双备份轮转 + 损坏恢复 + 版本迁移），
## 但 GameState 一直绕过它直接 FileAccess 写 user://save.json —— 那套安全机制形同虚设。
## 现在读写都走 SaveManager：写到 user://save_main.json（+ .bak/.bak2），
## 旧版 user://save.json 仍能被 load_safe 只读接管（自动迁移），玩家存档不会丢。
const SaveManagerScript := preload("res://scripts/save_manager.gd")
const SAVE_SLOT := "main"

## SaveManager 实例（懒建；它不是 autoload，挂在本节点下当子节点用）
var _save_mgr: Node = null

func _ensure_save_mgr() -> Node:
	if _save_mgr != null and is_instance_valid(_save_mgr):
		return _save_mgr
	_save_mgr = SaveManagerScript.new()
	_save_mgr.name = "SaveManager"
	add_child(_save_mgr)
	return _save_mgr

## M1-D：背包（12 格）。GameState 持有唯一一份，bag_panel 通过 bind_inventory() 接管，
## 这样 item_pickup / 背包面板 / 存档看到的是同一个背包（A/B 线留下的集成缺口 2）。
const Inventory := preload("res://scripts/inventory.gd")
## M1-D：传世武器数据（只读使用，不改 weapon_data.gd）
const WeaponData := preload("res://scripts/weapon_data.gd")

## M1-D：传世目标（§5.7「首版约击杀 50 + 走过 4 个地点」；M1 只有 3 个地点、每段敌人更少，
## 因此按 M1 规模等比下调为「击杀 20 或 走完 3 个地点」，目标达成才解锁传世）
const LEGEND_GOAL_KILLS := 20
const LEGEND_GOAL_AREAS := 3
## M1-D：地点序号表（用于「最远到达」，未知地点按 1 处理；不改 data/areas.json）
const AREA_ORDER := {"suburb": 1, "oldtown": 2, "mountain": 3}

# ---- 据点持久层（跨关卡保留） ----
var materials: int = 0                      # 从关卡带回的材料
var character_levels: Dictionary = {}       # 角色 -> 等级
var affinity: Dictionary = {}               # NPC/角色 -> 好感
var unlocked_story: Array[String] = []      # 已解锁剧情 id
var quests_done: Array[String] = []         # 已完成角色任务
var current_level: String = "level_outpost" # 当前选中的关卡 id（设计书 §2.6）
# ---- 骨架改造：自由探索的世界状态（§1.5）----
## 玩家当前所在的地点 id（据点选择后写入，battle 结算时读）
var current_area_id: String = ""
## 世界状态快照（由 WorldState.to_dict() 产生，跨存档持久化）
var world_state: Dictionary = {}
var cleared_levels: Array[String] = []      # 已通关的关卡 id

# ---- M1-D：传世与路线进度（持久层，§5.5 / §5.7） ----
var legend_weapon: Dictionary = {}          # 死亡后保留的唯一一把传世（{} = 没有）
var farthest_area_name: String = ""         # 最远到达的地点名（死亡结算「走到了 X」）
var farthest_area_order: int = 0            # 最远到达的地点序号（1 起，0 = 还没出发）
var unlocked_areas: Array[String] = []      # 已解锁（到达过）的地点 id
var best_kills: int = 0                     # 单局最高击杀（营地记录「这次走得多远」）
## 荣誉（设计书 §1.6）：单轴 -100..100，高=被信任，低=被畏惧。
## 关键设计：荣誉**不决定结局好坏**（§1.7），只改变"世界对待你的方式" ——
## 影响 NPC 对话、敌人是否可谈判、部分支线能否触发。
var honor: int = 0
## 已选职业 id（设计书 §2.4.1，开局选定后不可更改；"" = 还没选）
var profession_id: String = ""
## 已经错过（时效失效）的地点 id —— 错过即永久，不可恢复
var missed_areas: Array[String] = []
## 已达成的最好结局条件（用于结局判定与"还差什么"提示）
var ending_flags: Dictionary = {}
var deaths: int = 0                         # 死亡次数（营地/调试用）

# ---- 关卡临时层（每次进关重置） ----
var run_active: bool = false
var run_kills: int = 0
var run_score: int = 0
var run_weapons_found: int = 0              # 本局拾得的武器把数（死亡结算「拾得 M 把武器」）
var current_area_name: String = ""          # 本局当前地点名

# ---- M1-D：背包（唯一一份，随存档持久化） ----
var inventory: Inventory = Inventory.new()
## 正在读档：读档期间背包 changed 不触发回写，避免读档即写档
var _loading: bool = false

## 招牌机制（尸体）：跨局保留最近 5 具，记录由 Corpse.make_record() 生成。
## 只存数据，不持有节点——尸体节点由场景按 area_id 现生成。
var corpses: Array = []

func _ready() -> void:
	if inventory == null:
		inventory = Inventory.new()
	if not inventory.changed.is_connected(_on_inventory_changed):
		inventory.changed.connect(_on_inventory_changed)
	load_game()

# ==================================================================
# 荣誉系统（设计书 §1.6，美术第七轮）
# ==================================================================
const HONOR_MIN := -100
const HONOR_MAX := 100
## 三档分界：>= 30 高荣誉，<= -30 低荣誉，中间是中立
const HONOR_HIGH := 30
const HONOR_LOW := -30

## 改变荣誉并立刻存档。返回实际变化量（可能被上下限钳掉一部分）。
## 设计书要求荣誉影响「世界对待你的方式」，所以变化必须持久化，
## 否则重开一次游戏玩家的行为就白做了。
func change_honor(delta: int) -> int:
	if delta == 0:
		return 0
	var before := honor
	honor = clampi(honor + delta, HONOR_MIN, HONOR_MAX)
	var applied := honor - before
	if applied != 0:
		save_game()
		emit_signal("state_changed")
	return applied

## 荣誉档位："high" / "mid" / "low"
func honor_tier() -> String:
	if honor >= HONOR_HIGH:
		return "high"
	if honor <= HONOR_LOW:
		return "low"
	return "mid"

## 档位中文名（UI 显示用）
func honor_tier_name() -> String:
	match honor_tier():
		"high": return "受人敬重"
		"low": return "令人畏惧"
		_: return "默默无闻"

## 给 NPC 好感用的加成：高荣誉更容易被信任，低荣誉更难
func honor_affinity_bonus() -> int:
	match honor_tier():
		"high": return 2
		"low": return -2
		_: return 0

## 背包变化 → 回写存档（保证「背包接存档」真的闭合；读档期间跳过）
func _on_inventory_changed() -> void:
	if _loading:
		return
	save_game()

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
	run_weapons_found = 0
	current_area_name = ""

func end_run() -> void:
	run_active = false

func record_kill() -> void:
	run_kills += 1
	run_score += 10

## M1-D：拾得一把武器（player.pickup_weapon() 调用；死亡结算「拾得 M 把武器」）
func record_weapon_found(number: int = 1) -> void:
	run_weapons_found += maxi(0, number)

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

# ==================================================================
# M1-D：路线进度（最远到达 / 已解锁地点）—— §5.7「营地会记录这次走得多远」
# ==================================================================
## 记录本局走到了哪个地点。area_id 为空时（levels.json 旧关卡路径）只用名字记进度。
# ---- 美术第十轮：一关多解的后果记录（设计书 §2.2.1）----
# 三条通用解法各有"对后续的影响"，这里把它们落成可查的状态。
# 设计书要求这些影响必须是**真实差异**（荣誉/态度/地点状态），
# 不能只是"打得快慢不同"，所以每一条都单独记。
var missed_clues: Array[String] = []        # 绕后潜行错过的线索（地点 id）
var destroyed_evidence: Array[String] = []  # 拆机关毁掉的证据（地点 id）
var worsened_areas: Array[String] = []      # 你离开后恶化的地点（地点 id）
var assault_areas: Array[String] = []       # 正面清剿过的地点（据点名声上升，但伤亡大）

# ---- 美术第十二轮：挑战变体（设计书 §3.4）----
# 设计书说变体"成本极低（改规则参数）"，所以这里只存一个 id，
# 具体倍率由 challenge.gd 查表。battle/player 每帧读 effect() 即可。
# 空字符串 = 标准局（不启用任何变体）。
var challenge_id: String = ""
## 美术第十二轮：被和平解决的地点（设计书 §2.2.1「说服/谈判」）
var negotiated_areas: Array[String] = []
## 本局是否启用过变体（结算/成就用）
func challenge_active() -> bool:
	return challenge_id != "" and challenge_id != "none"

## 绕后潜行：错过线索。设计书说"荣誉不变，但可能错过线索"。
func record_missed_clue(area_id: String) -> void:
	if area_id == "":
		return
	missed_clues.append(area_id)
	state_changed.emit()

## 拆机关：毁掉证据。设计书说"省力但可能毁掉证据"。
func record_destroyed_evidence(area_id: String) -> void:
	if area_id == "":
		return
	destroyed_evidence.append(area_id)
	state_changed.emit()

## 直接离开：地点恶化。设计书说"该地点的后续事件会因为你的不作为而恶化"。
func mark_area_worsened(area_id: String) -> void:
	if area_id == "":
		return
	worsened_areas.append(area_id)
	# 记进 missed_areas：这个地点你"等于没去"，结局判定要用
	if not (area_id in missed_areas):
		missed_areas.append(area_id)
	state_changed.emit()

## 正面清剿：据点名声上升（但伤亡大 —— 伤亡由 deaths/撤退数体现）。
func record_assault(area_id: String) -> void:
	if area_id == "":
		return
	assault_areas.append(area_id)
	state_changed.emit()

## 谈判解决：设计书要求"荣誉上升"，荣誉在 apply 里已加，这里只记地点。
func record_negotiated(area_id: String) -> void:
	if area_id == "":
		return
	negotiated_areas.append(area_id)
	state_changed.emit()

## 某地点是否已经恶化（供剧情/据点显示用）
func is_area_worsened(area_id: String) -> bool:
	return area_id in worsened_areas

## 全部"有后果"的地点数量（结局面板/据点摘要用）
func consequence_count() -> int:
	return missed_clues.size() + destroyed_evidence.size() + worsened_areas.size()

## 美术第九轮（设计书 §3.5）：记录"你撤退了"。
## 设计书要求撤退的后果是"剧情继续推进，世界状态改变"，不是单纯回营地，
## 所以这里留一条可查的记录，供后果类剧情与结局使用。
## 与死亡不同：死亡可以原地重试（不推进世界），撤退是"你选择不在场"。
var retreats: Array[String] = []            # 撤退过的地点 id（可重复，按次数算）

func record_retreat(area_id: String) -> void:
	if area_id == "":
		return
	retreats.append(area_id)
	# 撤退也是"没救成"，荣誉微降（设计书 §2.3.1「直接不管 ↓↓」的轻量版）
	change_honor(-3)
	state_changed.emit()

func retreat_count(area_id: String = "") -> int:
	if area_id == "":
		return retreats.size()
	var n := 0
	for r in retreats:
		if r == area_id:
			n += 1
	return n

func record_area_reached(area_id: String, area_name: String) -> void:
	if area_name == "" and area_id == "":
		return
	var n := area_name
	if n == "":
		n = area_id
	current_area_name = n
	var order := 1
	if AREA_ORDER.has(area_id):
		order = int(AREA_ORDER[area_id])
	elif farthest_area_order > 0:
		order = maxi(1, farthest_area_order)
	if order >= farthest_area_order:
		farthest_area_order = order
		farthest_area_name = n
	if area_id != "" and not (area_id in unlocked_areas):
		unlocked_areas.append(area_id)
	state_changed.emit()
	save_game()

# ==================================================================
# 本局路线（供小地图 / 路线预览读取）
# ==================================================================
## 整局路线快照（run_generator.to_dict() 的结构）。
## 由 SceneRouter 在生成/推进时写入，UI 只读。
var current_run_data: Dictionary = {}

## 当前推进到的位置（地点下标、片段下标，均 0 起）
var current_area_index: int = 0
var current_segment_index: int = 0

## SceneRouter 在一局开始时调用
## ---- 骨架改造：世界状态持久化（§1.5 自由探索）----
## 世界状态由 WorldState 管理，GameState 只负责"存起来/读回来"。
## 设计书要求"世界持续推进" —— 所以它必须跨死亡、跨读档活下来。
func set_world_state(d: Dictionary) -> void:
	world_state = d.duplicate(true)
	save_game()

func get_world_state() -> Dictionary:
	return world_state

func set_run_data(data: Dictionary) -> void:
	current_run_data = data.duplicate(true)
	current_area_index = 0
	current_segment_index = 0
	state_changed.emit()

## SceneRouter 每推进一段后调用
func set_run_position(area_index: int, segment_index: int) -> void:
	current_area_index = maxi(0, area_index)
	current_segment_index = maxi(0, segment_index)
	state_changed.emit()

## 取整局路线；没有时返回空字典
func get_run_data() -> Dictionary:
	return current_run_data

## 取当前位置
func get_run_position() -> Dictionary:
	return {"area": current_area_index, "segment": current_segment_index}

## 一局结束时清空
func clear_run_data() -> void:
	current_run_data = {}
	current_area_index = 0
	current_segment_index = 0
	state_changed.emit()

## 已解锁地点（营地显示用，缺 id 时给名字兜底）
func get_unlocked_areas() -> Array[String]:
	var out: Array[String] = []
	for a in unlocked_areas:
		out.append(str(a))
	return out

# ==================================================================
# M1-D：传世保留（开发总纲 §5.5 / §5.7）
# ==================================================================
## 是否为传世品质
func is_legend(weapon: Dictionary) -> bool:
	if weapon.is_empty():
		return false
	return str(weapon.get("quality_id", "")) == "legend"

## 保留的传世武器（拷贝；空字典 = 没有）
func get_legend_weapon() -> Dictionary:
	if legend_weapon.is_empty():
		return {}
	return legend_weapon.duplicate(true)

func has_legend() -> bool:
	return not legend_weapon.is_empty()

## 写入保留的传世（非传世 → 清空，杜绝把粗制当传世存进去）
func set_legend_weapon(weapon: Dictionary) -> void:
	var w: Dictionary = {}
	if is_legend(weapon):
		w = weapon.duplicate(true)
	legend_weapon = w
	legend_changed.emit(get_legend_weapon())
	state_changed.emit()
	save_game()

## §5.5 核心规则：粗制/优良全清，只留一把传世（多把时留最强的一把）
## weapons 为本次死亡时玩家手上的武器（主手 + 备用，可以含空槽）
func keep_exactly_one_legend(weapons: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -1
	for w in weapons:
		if typeof(w) != TYPE_DICTIONARY:
			continue
		var wd: Dictionary = w
		if not is_legend(wd):
			continue    # 粗制 / 优良 → 消失
		var score := int(WeaponData.power_score(wd))
		if score > best_score:
			best_score = score
			best = wd.duplicate(true)
	return best

## 死亡结算（player._die() 调用）：
##   1) 粗制/优良全清，传世保留一把（§5.5）
##   2) 本局达成目标 → 本局结束解锁一把传世（§5.7，不靠概率）
##   3) 清空局内武器 / 记录最远击杀 / 写档
## 返回保留的传世武器（{} = 一把都没留）
func settle_run_death(main_weapon: Dictionary, back_weapon: Dictionary) -> Dictionary:
	var pool: Array = []
	if typeof(main_weapon) == TYPE_DICTIONARY and not main_weapon.is_empty():
		pool.append(main_weapon)
	if typeof(back_weapon) == TYPE_DICTIONARY and not back_weapon.is_empty():
		pool.append(back_weapon)

	var kept := keep_exactly_one_legend(pool)
	if kept.is_empty() and meets_legend_goal():
		kept = grant_legend()

	if not kept.is_empty():
		set_legend_weapon(kept)
	# 局内武器一律清掉（传世已经存在 legend_weapon，下局开局由 player.gd 重新装上）
	_clear_run_weapons()
	best_kills = maxi(best_kills, run_kills)
	deaths += 1
	state_changed.emit()
	save_game()
	return kept

## §5.7 目标判定：击杀数或走到的地点数达标 → 本局结束解锁传世
func meets_legend_goal() -> bool:
	return run_kills >= LEGEND_GOAL_KILLS or farthest_area_order >= LEGEND_GOAL_AREAS

## 造一把传世（4 武器轮换 × 4 机制轮换，避免全同；只读使用 weapon_data.gd）
func grant_legend() -> Dictionary:
	var bases: Array = WeaponData.get_all_base()
	if bases.is_empty():
		return {}
	var mechs: Array = WeaponData.get_all_mechanics()
	var idx := randi() % bases.size()
	var wid := str((bases[idx] as Dictionary).get("id", WeaponData.DEFAULT_WEAPON_ID))
	var mech_id := ""
	if not mechs.is_empty():
		mech_id = str((mechs[idx % mechs.size()] as Dictionary).get("id", ""))
	return WeaponData.make_instance(wid, "legend", [], mech_id)

func _clear_run_weapons() -> void:
	if inventory == null:
		return
	inventory.set_weapon(0, {})
	inventory.set_weapon(1, {})

## 死亡结算面板的数据（death_panel.gd 直接吃这个字典，不碰 battle.gd 逻辑）
func push_death_summary() -> Dictionary:
	return {
		"area": current_area_name if current_area_name != "" else (
			farthest_area_name if farthest_area_name != "" else "未知"),
		"farthest_area": farthest_area_name,
		"kills": run_kills,
		"weapons_found": run_weapons_found,
		"kept_legend": get_legend_weapon(),
	}

# ---------- 存档 ----------
# ---------------- 招牌机制：尸体跨局存档 ----------------
## 由 Corpse.make_record() 造记录后传入；只留最近 MAX_CORPSES 具。
func add_corpse(rec: Dictionary) -> void:
	if rec.is_empty():
		return
	corpses.append(rec.duplicate(true))
	# 裁剪规则与 Corpse.trim_records 一致：只留最近 5 具
	while corpses.size() > 5:
		corpses.pop_front()
	state_changed.emit()
	save_game()

## 按地点取尸体（area_id 为空则返回全部）。返回副本，调用方改不脏存档。
func get_corpses(area_id: String = "") -> Array:
	var out: Array = []
	for c in corpses:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		if area_id != "" and str((c as Dictionary).get("area_id", "")) != area_id:
			continue
		out.append((c as Dictionary).duplicate(true))
	return out

## 尸体被取走后从存档移除（避免重复拾取）。
## 用 corpse_key 或整条记录匹配。
func consume_corpse(rec: Dictionary) -> void:
	if rec.is_empty():
		return
	var key_func = null
	var CorpseScript = load("res://scripts/corpse.gd")
	if CorpseScript != null and CorpseScript.has_method("corpse_key"):
		key_func = CorpseScript
	var target := str(rec.get("key", ""))
	if target == "" and key_func != null:
		target = str(key_func.call("corpse_key", rec))
	for i in range(corpses.size() - 1, -1, -1):
		var c: Dictionary = corpses[i]
		var ck := str(c.get("key", ""))
		if ck == "" and key_func != null:
			ck = str(key_func.call("corpse_key", c))
		if (target != "" and ck == target) or c == rec:
			corpses.remove_at(i)
			break
	save_game()

func save_game() -> void:
	if _loading:
		return
	var inv: Dictionary = {}
	if inventory != null:
		inv = inventory.to_dict()
	var data := {
		# ---- 原有字段（一个都不能丢）----
		"materials": materials,
		"character_levels": character_levels,
		"affinity": affinity,
		"unlocked_story": unlocked_story,
		"quests_done": quests_done,
		"current_level": current_level,
		"cleared_levels": cleared_levels,
		"retreats": retreats,
		"missed_clues": missed_clues,
		"destroyed_evidence": destroyed_evidence,
		"worsened_areas": worsened_areas,
		"assault_areas": assault_areas,
		"challenge_id": challenge_id,
		"negotiated_areas": negotiated_areas,
		# ---- M1-D 增量字段（§5.5 §5.7）----
		"legend_weapon": legend_weapon,
		"farthest_area_name": farthest_area_name,
		"farthest_area_order": farthest_area_order,
		"unlocked_areas": unlocked_areas,
		"best_kills": best_kills,
		"deaths": deaths,
		# ---- 第七轮：荣誉 / 职业 / 时效 / 结局（旧存档没有 → 默认值）----
		"honor": honor,
		"current_area_id": current_area_id,
		"world_state": world_state,
		"profession_id": profession_id,
		"missed_areas": missed_areas,
		"ending_flags": ending_flags,
		"inventory": inv,
		# ---- 招牌机制：尸体存档（v2 迁移会补此字段）----
		"corpses": corpses,
		# ---- 存档版本：save_manager 用它做迁移 ----
		"version": 2,
	}
	# 走 save_manager 的安全写入：原子替换 + 三份轮转备份 + 写后自校验。
	# 原来直接 FileAccess.open(...WRITE) 覆盖原文件——写到一半崩溃就整份存档报废，
	# 且没有任何备份可恢复。
	# 【合并】取 main 的健壮版（失败时回退 _write_raw），槽位仍用 dev 的 SAVE_SLOT。
	var sm := _get_save_manager()
	if sm != null and sm.has_method("save_safe"):
		var ok: bool = sm.call("save_safe", data, SAVE_SLOT)
		_release_save_manager(sm)
		if not ok:
			push_warning("[GameState] 安全存档失败，回退直接写")
			_write_raw(data)
		return
	_release_save_manager(sm)
	_write_raw(data)

## 直接写文件（save_manager 不可用时的兜底）
## 只在安全层整个不可用时才走这里，所以宁可朴素也不要再引入依赖。
func _write_raw(data: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()

## 惰性创建 save_manager 实例。
## save_manager.gd 是 `extends Node`，但我们只需要它的文件读写静态能力，
## 不需要它进场景树。直接 new() 后不 add_child，退出时会报
## "resources still in use at exit"——所以用完必须 free。
## 这里改成：每次用完立即释放，只缓存脚本引用（脚本是静态资源，不会泄漏）。
var _save_manager_script: Script = null

func _get_save_manager() -> Node:
	if _save_manager_script == null:
		_save_manager_script = load("res://scripts/save_manager.gd")
	if _save_manager_script == null:
		return null
	var sm = _save_manager_script.new()
	if sm is Node:
		(sm as Node).name = "SaveManagerTemp"
	return sm

## 用完释放（调用方在操作结束后自己 free，避免 Node 泄漏）
func _release_save_manager(sm: Node) -> void:
	if sm != null and is_instance_valid(sm):
		sm.free()

## 把 {key: 数字} 字典里的值统一转成 int。
## JSON 解析出来的数字都是 float，直接拿去当下标/比较会静默出错。
func _int_dict(src: Variant) -> Dictionary:
	var out: Dictionary = {}
	if typeof(src) != TYPE_DICTIONARY:
		return out
	for k in (src as Dictionary).keys():
		var v = (src as Dictionary)[k]
		if typeof(v) == TYPE_INT:
			out[k] = v
		elif typeof(v) == TYPE_FLOAT:
			out[k] = int(v)
		else:
			out[k] = v
	return out

func load_game() -> void:
	# 优先走 save_manager 的安全读取：主文件坏了会自动回退到 .bak / .bak2，
	# 三份都坏才返回空（不会崩，也不会把玩家的档读成半截）。
	# 【合并】取 main 的健壮版（含旧格式兜底），槽位仍用 dev 的 SAVE_SLOT。
	var d: Dictionary = {}
	var sm := _get_save_manager()
	if sm != null and sm.has_method("load_safe"):
		d = sm.call("load_safe", SAVE_SLOT)
		# 读到的不是主文件（说明走了备份恢复），顺手修好主文件
		if not d.is_empty() and sm.has_method("source_of_last_load"):
			var src := str(sm.call("source_of_last_load"))
			if src != "" and src != SAVE_SLOT and sm.has_method("repair"):
				sm.call("repair", SAVE_SLOT)
				print("[GameState] 存档已从 %s 恢复并修复主文件" % src)
		_release_save_manager(sm)
		sm = null
	if d.is_empty():
		# 回退：直接读旧格式（save_manager 不可用 / 首次迁移）
		if not FileAccess.file_exists(SAVE_PATH):
			return
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if not f:
			return
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) != TYPE_DICTIONARY:
			push_warning("[GameState] 存档解析失败，使用默认状态")
			return
		d = parsed


	_loading = true
	materials = int(d.get("materials", 0))
	# character_levels / affinity 是 {id: 等级/好感} 的字典。
	# JSON 里的数字全被解析成 float，直接赋值会让 `levels[id]` 返回 3.0 而不是 3，
	# 之后拿去做数组下标、比较、显示都会出问题。
	# 这里统一转成 int。
	character_levels = _int_dict(d.get("character_levels", {}))
	affinity = _int_dict(d.get("affinity", {}))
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
	retreats.clear()
	missed_clues.clear()
	destroyed_evidence.clear()
	worsened_areas.clear()
	assault_areas.clear()
	challenge_id = ""
	negotiated_areas.clear()
	for c in cleared:
		cleared_levels.append(str(c))
	# 美术第九轮：撤退记录（旧存档没有这个键时保持空，向后兼容）
	var rt = d.get("retreats", [])
	for r in rt:
		retreats.append(str(r))
	# 美术第十轮：一关多解的后果记录
	for v in d.get("missed_clues", []):
		missed_clues.append(str(v))
	for v in d.get("destroyed_evidence", []):
		destroyed_evidence.append(str(v))
	for v in d.get("worsened_areas", []):
		worsened_areas.append(str(v))
	for v in d.get("assault_areas", []):
		assault_areas.append(str(v))
	challenge_id = str(d.get("challenge_id", ""))
	for v in d.get("negotiated_areas", []):
		negotiated_areas.append(str(v))

	# ---- M1-D 增量字段（旧存档没有这些键时用默认值，向后兼容）----
	var lw = d.get("legend_weapon", {})
	legend_weapon = (lw as Dictionary).duplicate(true) if typeof(lw) == TYPE_DICTIONARY else {}
	if not is_legend(legend_weapon):
		legend_weapon = {}
	farthest_area_name = str(d.get("farthest_area_name", ""))
	farthest_area_order = int(d.get("farthest_area_order", 0))
	var areas = d.get("unlocked_areas", [])
	unlocked_areas.clear()
	if typeof(areas) == TYPE_ARRAY:
		for a in (areas as Array):
			unlocked_areas.append(str(a))
	best_kills = int(d.get("best_kills", 0))
	deaths = int(d.get("deaths", 0))
	# 第七轮：荣誉 / 职业 / 时效 / 结局（旧存档没有这些键 → 走默认值，不报错）
	honor = clampi(int(d.get("honor", 0)), HONOR_MIN, HONOR_MAX)
	profession_id = str(d.get("profession_id", ""))
	missed_areas.clear()
	var saved_missed: Variant = d.get("missed_areas", [])
	if typeof(saved_missed) == TYPE_ARRAY:
		for m in (saved_missed as Array):
			missed_areas.append(str(m))
	var saved_flags: Variant = d.get("ending_flags", {})
	ending_flags = saved_flags if typeof(saved_flags) == TYPE_DICTIONARY else {}
	# 尸体（旧存档没有此键 → 空）
	var saved_corpses = d.get("corpses", [])
	corpses.clear()
	if typeof(saved_corpses) == TYPE_ARRAY:
		for c in (saved_corpses as Array):
			if typeof(c) == TYPE_DICTIONARY:
				corpses.append((c as Dictionary).duplicate(true))
	# 只留最近 5 具（兼容手工改坏的存档）
	while corpses.size() > 5:
		corpses.pop_front()
	if inventory == null:
		inventory = Inventory.new()
	var inv = d.get("inventory", {})
	if typeof(inv) == TYPE_DICTIONARY and not (inv as Dictionary).is_empty():
		inventory.from_dict(inv)
	_loading = false

func reset_save() -> void:
	# 调试用：清空存档
	var mgr := _ensure_save_mgr()
	if mgr != null and mgr.has_method("delete_slot"):
		mgr.call("delete_slot", SAVE_SLOT)
	# 旧版单文件一并清掉（否则下次启动会被 legacy 兜底重新导入，等于没重置）
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	materials = 0
	character_levels.clear()
	affinity.clear()
	unlocked_story.clear()
	quests_done.clear()
	current_level = "level_outpost"
	cleared_levels.clear()
	retreats.clear()
	# M1-D 增量字段一并清空
	legend_weapon = {}
	farthest_area_name = ""
	farthest_area_order = 0
	unlocked_areas.clear()
	best_kills = 0
	deaths = 0
	corpses.clear()
	run_kills = 0
	run_score = 0
	run_weapons_found = 0
	current_area_name = ""
	# 清空背包（期间屏蔽 changed → save_game，否则会立刻重建存档文件）
	_loading = true
	if inventory != null:
		inventory.clear()
	_loading = false
	state_changed.emit()
