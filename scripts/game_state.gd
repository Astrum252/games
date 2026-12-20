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

# ---- 骨架改造 + 第七轮：荣誉 / 后果记录 / 世界状态（设计书 §1.5 §1.6 §3.5）----
var honor: int = 0                          # 荣誉单轴（§1.6）
var challenge_id: String = ""               # 挑战变体 id（空 = 标准局）
var profession_id: String = ""              # 职业 id（空 = 未选）
var current_area_id: String = ""            # 当前所在地点（自由探索）
var world_state: Dictionary = {}            # 世界状态快照（WorldState.to_dict）
var retreats: Array[String] = []            # 撤退过的地点 id（可重复）
var missed_clues: Array[String] = []        # 错过线索的地点
var destroyed_evidence: Array[String] = []  # 毁掉证据的地点
var worsened_areas: Array[String] = []      # 恶化过的地点
var missed_areas: Array[String] = []        # 你"等于没去"的地点（结局判定用）
var assault_areas: Array[String] = []       # 强攻过的地点
var negotiated_areas: Array[String] = []    # 谈判成功的地点

# ---- 荣誉分档 ----
const HONOR_MIN := -100
const HONOR_MAX := 100
const HONOR_HIGH := 30
const HONOR_LOW := -30


## M1-D：背包（12 格）。GameState 持有唯一一份，bag_panel 通过 bind_inventory() 接管，
## 这样 item_pickup / 背包面板 / 存档看到的是同一个背包（A/B 线留下的集成缺口 2）。
const Inventory := preload("res://scripts/inventory.gd")
## M1-D：传世武器数据（只读使用，不改 weapon_data.gd）
const WeaponData := preload("res://scripts/weapon_data.gd")

## M1-D：传世目标（§5.7「首版约击杀 50 + 走过 4 个地点」——原本是两个条件**同时**满足）
## 2026-12-17 修：M1 下调时误写成「击杀 20 **或** 走完 3 个地点」，而每局固定走完 6 地，
## 「走到 3 地」恒真 → 传世 100% 必然达成、目标毫无区分度。恢复设计原意的「且」：
## 本局击杀达标 **且** 本局走到过第 3 个地点，才算达成。阈值按 300 seed 审计的「前两地击杀均值 58.2」
## 由 20 校准到 58（占整局总敌 ~240 的 24%，不再开局前 1/3 白送）。
## 2026-12-16 夜修：目标必须按**本局**（一局 18 段旅程，begin_journey → 阵亡/归家）计算——
## 以前读的是跨局持久化的历史「最远到达」farthest_area_order，玩家只要曾到过山道，之后每一局
## 哪怕 0 击杀阵亡也会被判定达标、白送一把传世。现在改看 journey_kills / journey_farthest_area_order。
const LEGEND_GOAL_KILLS := 58
const LEGEND_GOAL_AREAS := 3
## M1-D：地点序号表（用于「最远到达」，未知地点按已有最远值处理；不改 data/areas.json）
## 2026-12-16 修：原来只映射了前 3 个地点，走到 ferry/farside/home 时 order 永远停在 2，
## 导致「最远到达」显示错误、meets_legend_goal 的 AREAS 判定也不准。现按 areas.json 全 6 地点补齐。
const AREA_ORDER := {"suburb": 1, "oldtown": 2, "mountain": 3, "ferry": 4, "farside": 5, "home": 6}
## 六个旅程地点的中文名（与 data/areas.json 的 name 一致；读档自愈/record_area_reached 缺名时用）
const AREA_NAMES := {"suburb": "城郊", "oldtown": "旧城", "mountain": "山道", "ferry": "渡口", "farside": "对岸", "home": "家"}
## 序号 → 地点 id（兼容只有最远序号、没有 unlocked_areas 的旧存档）
const AREA_BY_ORDER := {1: "suburb", 2: "oldtown", 3: "mountain", 4: "ferry", 5: "farside", 6: "home"}

# ---- 据点持久层（跨关卡保留） ----
var materials: int = 0                      # 从关卡带回的材料
var character_levels: Dictionary = {}       # 角色 -> 等级
var affinity: Dictionary = {}               # NPC/角色 -> 好感
var unlocked_story: Array[String] = []      # 已解锁剧情 id
var quests_done: Array[String] = []         # 已完成角色任务
var current_level: String = "level_outpost" # 当前选中的关卡 id（设计书 §2.6）
var cleared_levels: Array[String] = []      # 已通关的关卡 id

# ---- M1-D：传世与路线进度（持久层，§5.5 / §5.7） ----
var legend_weapon: Dictionary = {}          # 死亡后保留的唯一一把传世（{} = 没有）
var farthest_area_name: String = ""         # 最远到达的地点名（死亡结算「走到了 X」）
var farthest_area_order: int = 0            # 最远到达的地点序号（1 起，0 = 还没出发）
var unlocked_areas: Array[String] = []      # 已解锁（到达过）的地点 id
var best_kills: int = 0                     # 单局（一整局旅程）最高击杀（营地记录「这次走得多远」）
var deaths: int = 0                         # 死亡次数（营地/调试用）
## 2026-12-16：归家结局 —— 完整走完一局的次数（持久化），以及最近一次归家的统计快照（只读展示，不存档）
var journey_wins: int = 0
var last_run_summary: Dictionary = {}

## 整局（一局 18 段的完整旅程）累计：跨段不清零，只在 SceneRouter.start_run 开新一局时清零
var journey_kills: int = 0
var journey_time_sec: float = 0.0
var journey_segments: int = 0
var journey_weapons_found: int = 0           # 整局拾得的武器把数（死亡结算「拾得 M 把武器」按整局算）
## 本局最后一次阵亡结算时记下的统计（仅内存），供死亡结算面板读取：
## settle_run_death 先结算并关掉 journey_active，之后 _pop_death_panel 再取数据，不能只靠 journey_active 判断。
var last_death_stats: Dictionary = {}       # {"kills": int, "weapons_found": int}
## 本局进行中标记 + 本局走到过的最远地点序号（仅内存、不存档）。传世目标只看这两个本局字段，
## 与上面用于「营地：最远到达」展示的历史记录 farthest_area_order 彻底分开。
var journey_active: bool = false
var journey_farthest_area_order: int = 0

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

## 测试/截图工具用：为 true 时 save_game() 直接返回，不写任何存档文件。
## 验收脚本（--script）会实例化 battle/town 等真实场景，其 _ready 会调用
## record_area_reached / add_materials 等写档接口；若不在工具里关掉持久化，
## 跑一遍截图就能把玩家真实进度（最远地点/材料/等级）改乱——实际发生过。
##
## 2026-12-16 事故修复：以前默认 false，等 _ready() 才按命令行改成 true。
## 但有的测试（verify_corpse）在 _initialize() 里同步调用 GameState.add_corpse()，
## 那时 autoload 的 _ready() 还没跑，no_persist 仍是 false → 直接把玩家真实存档
## 写成了空档（材料 139 → 0）。现在改成「默认不落盘」：只有真正的正常启动
## 在 _ready() 里确认不是工具运行后，才把 no_persist 置 false 并允许写档。
## 任何在 _ready() 之前发生的写档都会被拒绝，测试再也伤不到真实存档。
var no_persist: bool = true
## 是否工具运行（--script / 显式场景路径 / --no-save）。供设置面板等旁路文件判断：
## 设置面板测持久化时可单独放开 tool_mode，而 no_persist 仍保持阻断游戏存档。
var tool_mode: bool = true
## _ready() 完成命令行判定后才为 true；之前一律不允许写档
var _persist_ready: bool = false

func _ready() -> void:
	if inventory == null:
		inventory = Inventory.new()
	if not inventory.changed.is_connected(_on_inventory_changed):
		inventory.changed.connect(_on_inventory_changed)
	# 工具模式（--script 跑验证/截图脚本）、健康检查（--quit-after 跑完就退）或显式 -- --no-save：
	# 一律不落盘。验证/健康检查会实例化真实 battle/town 场景，它们的 _ready 会写进度；
	# 不隔离的话「跑个验收」就能把玩家的最远地点/材料/等级改掉——实际发生过。
	var cli: PackedStringArray = OS.get_cmdline_args()
	# 注意：引擎不会把 --quit-after 放进 get_cmdline_args()（实测只含场景路径），
	# 所以「显式传入场景路径」本身就是健康检查/截图工具的标志；正常启动 cli 为空。
	var explicit_scene: bool = cli.size() > 0 and cli[0].begins_with("res://")
	tool_mode = cli.has("--script") or explicit_scene or OS.get_cmdline_user_args().has("--no-save")
	no_persist = tool_mode
	_persist_ready = true
	load_game()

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
	# 2026-12-16：强化前留一份带时间戳的快照（怀疑加错点时能回退到上一次状态）
	_take_snapshot("before_upgrade")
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
	last_death_stats = {}

## SceneRouter.start_run 开一局新旅程时调用：清零整局累计（不影响持久化字段）
func begin_journey() -> void:
	journey_kills = 0
	journey_time_sec = 0.0
	journey_segments = 0
	journey_weapons_found = 0
	journey_active = true
	journey_farthest_area_order = 0
	last_run_summary = {}
	last_death_stats = {}

func add_journey_kill() -> void:
	journey_kills += 1

func add_journey_time(delta: float) -> void:
	journey_time_sec += maxf(0.0, delta)

func note_journey_segment() -> void:
	journey_segments += 1

## 归家结局：走完全部 18 段时由 SceneRouter 调用。
## 把本局摘要存进 last_run_summary 供结局面板读取，归家次数 +1 并写档。
func record_journey() -> Dictionary:
	_take_snapshot("before_homecoming")
	journey_segments = maxi(journey_segments, 1)
	journey_wins += 1
	var boons_text := ""
	if has_method("get_run_boons"):
		# BoonData 是纯静态工具，与 game_state 无循环依赖（它只 extends RefCounted）
		var bd = load("res://scripts/boon_data.gd")
		if bd != null:
			boons_text = str(bd.format_summary(run_boons))
	# 2026-12-16 夜：走完全程回到「家」也是本局结束 —— 与阵亡结算同一套传世目标：
	# 达成目标时，优先保留随身携带的传世（主手/备用里最强的一把），没有则奖励一把新的；
	# 未达成（只有测试模拟的极短旅程会出现）不动原有 legend_weapon。
	var goal_met := meets_legend_goal()
	var granted_name := ""
	if goal_met:
		var carried: Array = []
		if inventory != null:
			for i in range(Inventory.WEAPON_SLOTS):
				var w = inventory.get_weapon(i)
				if typeof(w) == TYPE_DICTIONARY and not (w as Dictionary).is_empty():
					carried.append(w)
		var kept := keep_exactly_one_legend(carried)
		if kept.is_empty():
			kept = grant_legend()
		if not kept.is_empty():
			legend_weapon = kept.duplicate(true)
			legend_changed.emit(get_legend_weapon())
			granted_name = str(kept.get("name", ""))
	# 本局到此结束：之后（例如回营地后去打旧关卡）阵亡不再复用这一局的目标进度
	journey_active = false
	last_run_summary = {
		"kills": journey_kills,
		"time_sec": journey_time_sec,
		"segments": journey_segments,
		"areas": journey_farthest_area_order,
		"boons": boons_text,
		"journeys": journey_wins,
		"legend": granted_name,
	}
	state_changed.emit()
	save_game()
	return last_run_summary

func get_last_run_summary() -> Dictionary:
	return last_run_summary.duplicate(true)

func end_run() -> void:
	run_active = false

func record_kill() -> void:
	run_kills += 1
	run_score += 10

## M1-D：拾得一把武器（player.pickup_weapon() 调用；死亡结算「拾得 M 把武器」）
func record_weapon_found(number: int = 1) -> void:
	run_weapons_found += maxi(0, number)
	if journey_active:
		journey_weapons_found += maxi(0, number)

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
## 记录本局走到了哪个地点。只有 area_id 属于六个旅程地点（AREA_ORDER）才参与「已解锁地点 / 最远到达」。
## 2026-12-16 修：关卡模式（前哨清除/守住阵地/斩首，没有 area_id）以前会把「最远到达」的地名覆盖成关卡名，
## 出现「序号 6、名字却是前哨清除」这种不一致；现在关卡模式只更新 current_area_name（仅内存展示），
## 不改最远到达、不写档。旅程模式里只有走到更远的地点才刷新最远到达；首次到达会先留一份快照。
##
## 当晚二次修（连续前缀）：旅程按 城郊→旧城→山道→渡口→对岸→家 顺序推进，到达序号 N 的地点意味着
## 1..N 都已走过。因此记录一个更远地点时，把 1..N 中缺的地点一并补进 unlocked_areas（只补前缀，绝不
## 凭序号添加断点之后的孤立地点）；farthest_area_order = 前缀长度、farthest_area_name 取规范名。
## 重复/较近地点只更新 current_area_name。这样 unlocked_areas 始终是连续前缀，meets_legend_goal 的
## 「最远 ≥ 3 个地点」只在真的走到山道及以后才为真（修正孤立 home 导致 0 击杀也白送传世）。
func record_area_reached(area_id: String, area_name: String) -> void:
	if area_name == "" and area_id == "":
		return
	current_area_name = area_name if area_name != "" else area_id
	if not AREA_ORDER.has(area_id):
		state_changed.emit()
		return
	var order := int(AREA_ORDER[area_id])
	# 本局走到过的最远地点（传世目标只看本局；历史 farthest_area_order 仅用于营地展示/解锁）
	if journey_active:
		journey_farthest_area_order = maxi(journey_farthest_area_order, order)
	if order > unlocked_areas.size():
		_take_snapshot("before_unlock")
		for o in range(1, order + 1):
			var aid := str(AREA_BY_ORDER.get(o, ""))
			if aid != "" and not (aid in unlocked_areas):
				unlocked_areas.append(aid)
		farthest_area_order = order
		farthest_area_name = str(AREA_NAMES.get(area_id, area_id))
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

## 肉鸽局内祝福（build）：{boon_id: stacks}。只在本局有效，死亡/整局结束清空，不进存档。
var run_boons: Dictionary = {}

## 获得/叠加一项祝福
func add_run_boon(id: String) -> void:
	run_boons[id] = int(run_boons.get(id, 0)) + 1
	state_changed.emit()

## 取本局祝福副本
func get_run_boons() -> Dictionary:
	return run_boons.duplicate(true)

## 清空本局祝福
func clear_run_boons() -> void:
	run_boons = {}
	state_changed.emit()

## SceneRouter 在一局开始时调用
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
	run_boons = {}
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
	_take_snapshot("before_death")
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
	# 2026-12-17：死亡结算的「杀死 N 人 / 拾得 N 把武器」与营地「单局最高击杀」都按**整局**算。
	# 原来读 run_kills / run_weapons_found，这两个在每段进战斗 start_run() 时清零，所以只统计了最后一个片段
	# （例：三段的局在一段打过 5 个、二段打过 6 个、第三段死时只显示「杀死 N 人」= 第三段的击杀）。
	# 非旅程（旧关卡模式，journey_active=false）仍用单关的 run_kills / run_weapons_found。
	var kills_for_record := journey_kills if journey_active else run_kills
	var weapons_for_record := journey_weapons_found if journey_active else run_weapons_found
	last_death_stats = {"kills": kills_for_record, "weapons_found": weapons_for_record}
	best_kills = maxi(best_kills, kills_for_record)
	deaths += 1
	# 本局结束：结算完就把「本局进行中」关掉，保证这次目标进度只兑现一次、也不会漏到之后别的玩法里
	journey_active = false
	state_changed.emit()
	save_game()
	return kept

## §5.7 目标判定（2026-12-17 起）：本局累计击杀 ≥ 58 **且** 本局走到过第 3 个地点（山道）及以上
## → 本局结束时解锁一把传世。恢复设计「击杀 + 走过地点」的双条件语义（M1 下调时误写成「或」导致恒真）。
## 只看本局：历史 farthest_area_order 不参与；不在旅程中（journey_active=false）一律不达标。
func meets_legend_goal() -> bool:
	if not journey_active:
		return false
	return journey_kills >= LEGEND_GOAL_KILLS and journey_farthest_area_order >= LEGEND_GOAL_AREAS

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
	# 优先用本局阵亡结算时记下的整局统计（settle_run_death 已置 journey_active=false）；缺失时回退
	var kills := run_kills
	var weapons_found := run_weapons_found
	if not last_death_stats.is_empty():
		kills = int(last_death_stats.get("kills", kills))
		weapons_found = int(last_death_stats.get("weapons_found", weapons_found))
	elif journey_active:
		kills = journey_kills
		weapons_found = journey_weapons_found
	return {
		"area": current_area_name if current_area_name != "" else (
			farthest_area_name if farthest_area_name != "" else "未知"),
		"farthest_area": farthest_area_name,
		"kills": kills,
		"weapons_found": weapons_found,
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
	# 三重闸：读档中不写；工具态不写；_ready() 判定命令行之前一律不写（防测试在启动早期写档）
	if _loading or no_persist or not _persist_ready:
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
		# ---- M1-D 增量字段（§5.5 §5.7）----
		"legend_weapon": legend_weapon,
		"farthest_area_name": farthest_area_name,
		"farthest_area_order": farthest_area_order,
		"unlocked_areas": unlocked_areas,
		"best_kills": best_kills,
		"deaths": deaths,
		"journey_wins": journey_wins,   # 2026-12-16：完整走完一局的次数（归家结局）
		# ---- 第七轮 + 骨架改造：荣誉 / 后果 / 世界状态 ----
		"honor": honor,
		"challenge_id": challenge_id,
		"profession_id": profession_id,
		"current_area_id": current_area_id,
		"world_state": world_state,
		"retreats": retreats,
		"missed_clues": missed_clues,
		"destroyed_evidence": destroyed_evidence,
		"worsened_areas": worsened_areas,
		"assault_areas": assault_areas,
		"negotiated_areas": negotiated_areas,
		"missed_areas": missed_areas,
		"inventory": inv,
		# ---- 招牌机制：尸体存档（v2 迁移会补此字段）----
		"corpses": corpses,
		# ---- 存档版本：save_manager 用它做迁移 ----
		"version": 2,
	}
	# 走 save_manager 的安全写入：原子替换 + 三份轮转备份 + 写后自校验。
	# 原来直接 FileAccess.open(...WRITE) 覆盖原文件——写到一半崩溃就整份存档报废，
	# 且没有任何备份可恢复。
	var sm := _get_save_manager()
	if sm != null and sm.has_method("save_safe"):
		var ok: bool = sm.call("save_safe", data, "main")
		_release_save_manager(sm)
		if not ok:
			push_warning("[GameState] 安全存档失败，回退直接写")
			_write_raw(data)
		return
	_release_save_manager(sm)
	_write_raw(data)

## 直接写文件（save_manager 不可用时的兜底）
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

## 给当前主存档留一份带时间戳的快照（user://save_snapshots/，最多保留 save_manager.SNAPSHOT_MAX 份）。
## 只在正常游玩（可写档）时生效；工具运行（no_persist）不碰真实快照目录。失败不打断游戏。
func _take_snapshot(reason: String) -> String:
	if _loading or no_persist or not _persist_ready:
		return ""
	var sm := _get_save_manager()
	var out := ""
	if sm != null and sm.has_method("snapshot"):
		out = str(sm.call("snapshot", "main", reason))
	_release_save_manager(sm)
	return out

## 列出当前主存档的历史快照（按时间从新到旧）。每项：path/file/reason/saved_at_text/materials/farthest_area_name… 
func list_save_snapshots() -> Array:
	var sm := _get_save_manager()
	var out: Array = []
	if sm != null and sm.has_method("list_snapshots"):
		out = sm.call("list_snapshots", "main")
	_release_save_manager(sm)
	return out

## 把某份快照恢复成当前主存档（之后重读读档/重启游戏即可看到恢复后的进度）。
## 只在正常游玩态可用；工具运行直接拒绝（不碰真实存档）。返回 true 表示主存档已替换。
func restore_save_snapshot(path: String) -> bool:
	if no_persist or not _persist_ready or _loading:
		return false
	var sm := _get_save_manager()
	var ok := false
	if sm != null and sm.has_method("restore_snapshot"):
		ok = bool(sm.call("restore_snapshot", path, "main"))
	_release_save_manager(sm)
	return ok

## 删除单份快照（设置面板「存档快照」子页面 X 键两段确认后调用）。只删快照文件，不碰当前主存档与 bak。
## 与恢复相同：只在正常游玩态可用；工具运行直接拒绝（不碰真实快照目录）。
func delete_save_snapshot(path: String) -> bool:
	if no_persist or not _persist_ready or _loading:
		return false
	var sm := _get_save_manager()
	var ok := false
	if sm != null and sm.has_method("delete_snapshot"):
		ok = bool(sm.call("delete_snapshot", path, "main"))
	_release_save_manager(sm)
	return ok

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
	var d: Dictionary = {}
	var sm := _get_save_manager()
	if sm != null and sm.has_method("load_safe"):
		d = sm.call("load_safe", "main")
		# 读到的不是主文件（说明走了备份恢复），顺手修好主文件
		if not d.is_empty() and sm.has_method("source_of_last_load"):
			var src := str(sm.call("source_of_last_load"))
			if src != "" and src != "main" and sm.has_method("repair"):
				sm.call("repair", "main")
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
	for c in cleared:
		cleared_levels.append(str(c))

	# ---- 第七轮 + 骨架改造：荣誉 / 后果 / 世界状态 ----
	honor = int(d.get("honor", 0))
	challenge_id = str(d.get("challenge_id", ""))
	profession_id = str(d.get("profession_id", ""))
	current_area_id = str(d.get("current_area_id", ""))
	var ws = d.get("world_state", {})
	if typeof(ws) == TYPE_DICTIONARY:
		world_state = (ws as Dictionary).duplicate(true)
	retreats.clear()
	for v in d.get("retreats", []):
		retreats.append(str(v))
	missed_clues.clear()
	for v in d.get("missed_clues", []):
		missed_clues.append(str(v))
	destroyed_evidence.clear()
	for v in d.get("destroyed_evidence", []):
		destroyed_evidence.append(str(v))
	worsened_areas.clear()
	for v in d.get("worsened_areas", []):
		worsened_areas.append(str(v))
	assault_areas.clear()
	for v in d.get("assault_areas", []):
		assault_areas.append(str(v))
	negotiated_areas.clear()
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
			var aid := str(a)
			# 只接受六个旅程地点；重复项去掉（旧数据里可能混进非地点 id）
			if AREA_ORDER.has(aid) and not (aid in unlocked_areas):
				unlocked_areas.append(aid)
	var healed: bool = _heal_area_progress()
	best_kills = int(d.get("best_kills", 0))
	deaths = int(d.get("deaths", 0))
	journey_wins = int(d.get("journey_wins", 0))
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
	# 读档完成：留下本次启动的快照（旧档被自愈后的结果也一并留档，之后能对比）
	if not no_persist:
		_take_snapshot("startup")
		# 自愈结果回写磁盘（旧档的原始内容已在上面的启动快照与 bak 里保留）
		if healed:
			save_game()

## 读档后自愈「最远到达 / 已解锁地点」（2026-12-16 首版；当晚升级为「连续前缀」规则）：
##   · 先清洗：unlocked_areas 里非六地点、重复项剔除
##   · 旅程按 城郊→旧城→山道→渡口→对岸→家 顺序推进，所以合法进度必是「从城郊开始的连续前缀」。
##     只承认连续前缀；中间缺了某地点，后面的地点（例如孤零零的 home）不可能是真实到达，剔除。
##     作用：真实存档曾出现 [suburb, oldtown, home] + 最远 家/6，使 meets_legend_goal() 的
##     「最远 ≥ 3 个地点」恒真，0 击杀阵亡也白给一把传世；按前缀自愈成 旧城/2 + [suburb,oldtown]。
##   · 旧档兼容：unlocked_areas 里没有任何合法地点（缺失/为空）而 farthest_area_order 在 1..6 时，
##     按该序号补出 1..N 的完整前缀；但只要列表里已有合法地点，就绝不拿 farthest_area_order
##     去越过列表里的断点（那正是会把孤立的 home 合法化的路径）。
##   · 最远序号 = 前缀长度，最远地名 = 该序号地点的规范名（如 2 → 旧城）。
## 返回 true 表示内存里的进度被修正（load_game 据此在正常态回写磁盘）。
func _heal_area_progress() -> bool:
	var orig_areas: Array = unlocked_areas.duplicate()
	var orig_order := farthest_area_order
	var orig_name := farthest_area_name
	# 1) 清洗：只留六地点、去重
	var clean: Array[String] = []
	for aid3 in unlocked_areas:
		if AREA_ORDER.has(aid3) and not (aid3 in clean):
			clean.append(aid3)
	var prefix: Array[String] = []
	if clean.is_empty():
		# 2a) 旧档兼容：列表里没有任何合法地点 → 只有最远序号可信，补出 1..N 完整前缀
		if farthest_area_order >= 1 and farthest_area_order <= AREA_ORDER.size():
			for o in range(1, farthest_area_order + 1):
				var legacy_id := str(AREA_BY_ORDER.get(o, ""))
				if legacy_id != "":
					prefix.append(legacy_id)
	else:
		# 2b) 只承认从序号 1（城郊）开始、一个不缺的连续前缀
		for o2 in range(1, AREA_ORDER.size() + 1):
			var pid := str(AREA_BY_ORDER.get(o2, ""))
			if pid != "" and (pid in clean):
				prefix.append(pid)
			else:
				break
	unlocked_areas.clear()
	for aid5 in prefix:
		unlocked_areas.append(aid5)
	if prefix.is_empty():
		farthest_area_order = 0
		farthest_area_name = ""
	else:
		farthest_area_order = prefix.size()
		farthest_area_name = str(AREA_NAMES.get(prefix[prefix.size() - 1], ""))
	return unlocked_areas != orig_areas or orig_order != farthest_area_order or orig_name != farthest_area_name

func reset_save() -> void:
	# 调试用：清空存档（测试/截图工具 no_persist 时只清内存，不动磁盘文件）
	# 2026-12-16：清档前先留一份快照（玩家误点清档也能找回）
	_take_snapshot("before_reset")
	if not no_persist and FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	materials = 0
	character_levels.clear()
	affinity.clear()
	unlocked_story.clear()
	quests_done.clear()
	current_level = "level_outpost"
	cleared_levels.clear()
	# M1-D 增量字段一并清空
	legend_weapon = {}
	farthest_area_name = ""
	farthest_area_order = 0
	unlocked_areas.clear()
	best_kills = 0
	deaths = 0
	journey_wins = 0
	last_run_summary = {}
	journey_kills = 0
	journey_time_sec = 0.0
	journey_segments = 0
	journey_weapons_found = 0
	last_death_stats = {}
	journey_active = false
	journey_farthest_area_order = 0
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


func challenge_active() -> bool:
	return challenge_id != "" and challenge_id != "none"

## 绕后潜行：错过线索。设计书说"荣誉不变，但可能错过线索"。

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

func consequence_count() -> int:
	return missed_clues.size() + destroyed_evidence.size() + worsened_areas.size()

## 美术第九轮（设计书 §3.5）：记录"你撤退了"。
## 设计书要求撤退的后果是"剧情继续推进，世界状态改变"，不是单纯回营地，
## 所以这里留一条可查的记录，供后果类剧情与结局使用。
## 与死亡不同：死亡可以原地重试（不推进世界），撤退是"你选择不在场"。

func get_world_state() -> Dictionary:
	return world_state


func honor_affinity_bonus() -> int:
	match honor_tier():
		"high": return 2
		"low": return -2
		_: return 0

## 背包变化 → 回写存档（保证「背包接存档」真的闭合；读档期间跳过）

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

func is_area_worsened(area_id: String) -> bool:
	return area_id in worsened_areas

## 全部"有后果"的地点数量（结局面板/据点摘要用）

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

func record_destroyed_evidence(area_id: String) -> void:
	if area_id == "":
		return
	destroyed_evidence.append(area_id)
	state_changed.emit()

## 直接离开：地点恶化。设计书说"该地点的后续事件会因为你的不作为而恶化"。

func record_missed_clue(area_id: String) -> void:
	if area_id == "":
		return
	missed_clues.append(area_id)
	state_changed.emit()

## 拆机关：毁掉证据。设计书说"省力但可能毁掉证据"。

func record_negotiated(area_id: String) -> void:
	if area_id == "":
		return
	negotiated_areas.append(area_id)
	state_changed.emit()

## 某地点是否已经恶化（供剧情/据点显示用）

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


func set_world_state(d: Dictionary) -> void:
	world_state = d.duplicate(true)
	save_game()

