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

const BACKDROP_SCENE := preload("res://scenes/backdrop.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const COVER_SCENE := preload("res://scenes/cover.tscn")
const TRAP_SCENE := preload("res://scenes/trap.tscn")
const MECH_SCENE := preload("res://scenes/mechanism.tscn")

# ---- M1-D：背包面板 / 死亡结算面板（只被 _ready() 里的挂载助手使用）----
const BAG_PANEL_SCENE := preload("res://scenes/bag_panel.tscn")
const DEATH_PANEL_SCENE := preload("res://scenes/death_panel.tscn")
const CAMP_SCENE := "res://scenes/camp.tscn"
const PAUSE_MENU_SCENE := preload("res://scenes/pause_menu.tscn")
const PICKUP_SCENE := preload("res://scenes/pickup.tscn")
const ProfessionSolution := preload("res://scripts/profession_solution.gd")
const EncounterSolution := preload("res://scripts/encounter_solution.gd")
const Challenge := preload("res://scripts/challenge.gd")

# ---- 胜利条件（§2.6）----
## 胜利条件类型（设计书 §2.6）。
## 设计书硬约束：「新增胜利条件不得改动战斗系统本体（§2.5），
## 只能在关卡层组合已有能力（移动/攻击/格挡/闪避/交互）来定义胜负」。
## 所以下面每一种都只是"换个判定条件 + 换个 HUD 文案"，
## 不新增按键、不改 player.gd / enemy.gd 的任何逻辑。
enum Victory {
	TIME,        # 限时抵御：撑过 N 秒
	KILL,        # 击杀计数：击杀 N 个
	TARGET,      # 击破目标：杀掉被标记的精英
	DEFEND,      # 定点防守：守护对象不被破坏（§2.6 新增）
	ESCORT,      # 护送：护送对象抵达终点（§2.6 新增）
	REACH,       # 到达/撤离：玩家抵达指定点（§2.6 新增）
	WAVES,       # 生存波次：撑过全部波次（§2.6 新增）
	TIMED_KILL,  # 限时击杀：时间内杀够数量（§2.6 新增）
	RESOURCE,    # 资源/机制型：破坏全部机关核心（§2.6 新增）
}
@export var victory_mode: Victory = Victory.KILL
@export var time_target := 40.0
@export var kill_target := 12
## 设计书 §2.6「失败条件同样差异化：不只血空了就失败」。
## 下面两个是新增的失败途径，默认为 0/空 = 不启用。
@export var defend_hp := 10          # 定点防守：守护对象血量
@export var escort_speed := 16.0     # 护送：对象移动速度
@export var waves_total := 3         # 生存波次：总波次
@export var reach_radius := 26.0     # 到达撤离：判定半径

# ---- 关卡参数 ----
const SPAWN_INTERVAL := 0.45
const MAX_ENEMIES := 14

# ---- 关卡配置（设计书 §2.6：一关一设计）----
## 由据点选关写入 GameState.current_level，这里读出来覆盖上面的默认值
var level_config: Dictionary = {}
var _enemy_mix: Array = ["melee", "melee", "charger", "ranged"]

var _finished := false
var _spawn_timer := 0.0
var _elapsed := 0.0
var _kills := 0
var _target_enemy: Node2D = null
# ---- 美术第十一轮：§2.6 六种新增胜利条件的运行时状态 ----
var _defend_target: Node = null       # 定点防守：被守护的对象
var _escort_target: Node = null       # 护送：被护送的对象
var _escort_done := false             # 护送：对象是否已抵达终点
var _escort_goal := Vector2.ZERO      # 护送：终点
var _reach_point := Vector2.ZERO      # 到达撤离：判定点
var _waves_spawned := 0               # 生存波次：已刷出的波次数
var _cores_total := 0                 # 资源机制型：机关核心总数
var _cores_destroyed := 0             # 资源机制型：已破坏数
var _won := false                     # 本场是否获胜（结算面板要用）
var _in_combat := true

# ---- 打击感（设计书 §4.2）----
const Juice := preload("res://scripts/juice.gd")
## 武器数据（RefCounted，全部是 static 方法）。battle.gd 里原来没有引用它，
## 拾取段要随机掷武器才需要，用 preload 拿静态接口（weapon_data.gd 没有 class_name）。
const WeaponData := preload("res://scripts/weapon_data.gd")
const FontUtil := preload("res://scripts/font_util.gd")   # UI/UX：体力条数字用中文字体兜底
var _juice: Juice = null

# ---- 遭遇模式（M1-C：地点片段生成的遭遇；为空时走 levels.json 旧逻辑）----
var _encounter: Dictionary = {}          # 非空 = 本次战斗由遭遇模板驱动
var _pending_enemies: Array = []         # 待生成敌人队列（按遭遇模板，生成完不再刷）
var _spawned_encounter := 0              # 已生成数量（决定出场角度，保证可复现）
var _layout_rng := RandomNumberGenerator.new()  # 场地布置专用 RNG（由 layout_seed 决定）

# ---- M1-D：UI 挂载（成员集中声明）----
@onready var ui_layer: CanvasLayer = $UILayer
var _death_panel: Control = null         # 死亡结算面板（_ready 里挂）
var _minimap: CanvasLayer = null         # 右上角小地图
var _route_panel: CanvasLayer = null     # 按 M 打开的路线预览
var _pause_menu: Control = null          # ESC 暂停 / 设置（美术第五轮）

func _ready() -> void:
	add_to_group("battle")
	_load_level_config()    # 先读遭遇（地形与背景都要用 area_id 取色板）
	_mount_terrain()        # 阶段三：程序化 TileMap 地形（Kenney 8×8）
	_mount_backdrop()       # 战场背景（网格地板 + 暗角 + 地点色调）
	GameState.start_run()
	_build_level()
	_juice = Juice.new(self, camera)
	# 把打击感组件注入玩家：命中敌人时由 player 调 juice 做击退 + 分级顿帧
	if player.has_method("set_juice"):
		player.call("set_juice", _juice)
	# 世界比一屏大，玩家与相机都要放到战场中心（必须在 juice 之后，才能同步震屏基准）
	_place_player_at_center()
	_spawn_corpses()       # 招牌机制：刷出前几次自己的尸体
	_spawn_pickup_rewards() # 拾取段：按模板 reward 生成武器/道具/材料
	player.stats_changed.connect(_on_stats_changed)
	player.died.connect(_on_player_died)
	result_panel.hide()
	_spawn_enemy()
	_refresh_hud()
	# ---- M1-D：闭合 A/B 线留下的两个集成缺口（只动 _ready，其它函数不碰逻辑）----
	_record_area_progress() # 记录本局地点（死亡结算「走到了 X」/ 营地「最远到达」）
	_mount_bag_panel()      # 缺口 1：背包面板挂到战斗场景（它自己监听 Tab/I/Esc）
	_mount_death_panel()    # 缺口 2：死亡结算面板 + 死亡时弹面板（回营地）
	_mount_minimap()        # 右上角小地图：玩家知道自己走到哪
	_mount_route_panel()    # 按 M 全屏路线预览
	_mount_story()          # 剧情：战斗台词 / 扎营回忆 / 路边遭遇
	_mount_pause_menu()     # ESC 暂停 / 设置（音量、操作说明、放弃本局）
	Bgm.play("battle")   # 美术第六轮：按场景切 BGM
	_spawn_roadside_npc()   # 路边遭遇 NPC（story_trigger 里写好但一直没接线）
	_mount_profession_solutions()  # 美术第八轮：职业专属解法
	_maybe_ask_approach()          # 美术第十轮：一关多解（§2.2.1）
	_spawn_victory_objects()       # 美术第十一轮：§2.6 各胜利条件的场景对象
	_apply_challenge()             # 美术第十二轮：§3.4 挑战变体
	_enter_combat_mode()    # 进场即战斗态：隐藏非危险元素的文字标签（画面才干净）

## 美术第十二轮：挑战变体（设计书 §3.4）。
## 设计书说变体「成本极低（改规则参数）」，所以这里只做一件事：
## 进战斗时读一次倍率，应用到场上的敌人与玩家身上。不改任何战斗逻辑。
##
## 变体是**可选**的（设计书：不做强制），所以 GameState.challenge_id 为空时
## 这里什么都不做 —— 标准局的行为必须和之前一模一样。
func _apply_challenge() -> void:
	var cid := str(GameState.challenge_id)
	if cid == "" or cid == "none":
		return
	# 1) 时间类：限时变体压缩可用时间
	var tmult := Challenge.effect(cid, "time_mult", 1.0)
	if tmult != 1.0:
		time_target = maxf(5.0, time_target * tmult)
	# 2) 敌人强化/削弱：已生成的敌人按倍率调整
	var hp_mult := Challenge.effect(cid, "enemy_hp_mult", 1.0)
	var dmg_mult := Challenge.effect(cid, "enemy_damage_mult", 1.0)
	var spd_mult := Challenge.effect(cid, "enemy_speed_mult", 1.0)
	if hp_mult != 1.0 or dmg_mult != 1.0 or spd_mult != 1.0:
		for e in get_tree().get_nodes_in_group("enemies"):
			if not is_instance_valid(e):
				continue
			var mhp := maxi(1, int(float(e.get("max_hp")) * hp_mult))
			e.set("max_hp", mhp)
			e.set("hp", mhp)
			e.set("touch_damage", maxi(1, int(round(float(e.get("touch_damage")) * dmg_mult))))
			e.set("speed", float(e.get("speed")) * spd_mult)
	# 3) 缺补给：拆掉场上的补给机关
	if Challenge.flag(cid, "no_supply"):
		for m in get_tree().get_nodes_in_group("interactables"):
			if is_instance_valid(m) and str(m.name).begins_with("Supply"):
				m.queue_free()
	# 4) 玩家侧：禁格挡 / 禁技能 / 体力上限 / 伤害倍率
	if player != null:
		if player.has_method("apply_challenge"):
			player.call("apply_challenge", cid)
	_show_honor_notice("挑战：%s" % Challenge.display_name(cid))

## 美术第十轮：一关多解（设计书 §2.2.1）。
## 设计书要求「每个地点至少设计 2 条可行解法，差异必须影响后续」，
## 且「不能只是打得快慢不同」。所以在战斗**开始前**让玩家选打法，
## 每条路都写明代价（设计书禁止暗箱）。
##
## 与职业解法的关系：职业解法是"你恰好是这行的人才能用"，是**额外**的路；
## 这里的三条是任何角色都有的选择。两者在同一个面板里合并呈现。
var _approach_panel: Node = null
var _approach_chosen := ""
var _stealthed := false            # 本场是否走了潜行（结算文案与战利品要用）

func _maybe_ask_approach() -> void:
	if _encounter.is_empty():
		return                     # 老关卡路径（levels.json）不做选择，保持向后兼容
	if not EncounterSolution.is_available_for(_encounter):
		return                     # 拾取段没有"打法"可言
	# 战斗一开始就暂停，让玩家先做选择再开打。
	# 用 call_deferred 是为了等场景树完全就绪（否则 paused 会被后续初始化覆盖）。
	call_deferred("_show_approach_choices")

func _show_approach_choices() -> void:
	if _finished:
		return
	var opts: Array = EncounterSolution.options_for(_encounter, GameState)
	if opts.is_empty():
		return
	# 职业解法作为附加选项并入（第八轮的四种解法）。
	# 选择面板最多 4 项（硬约束），所以职业解法优先占一个位，
	# 剩下的通用解法按"最不暴力优先"顺序补足 —— 先删最后一项（正面清剿），
	# 因为它是默认路径、不需要玩家主动选。
	# 选择面板最多 4 项。有职业解法时，去掉"正面清剿"——
	# 它是默认路径（不打字直接开打），不需要玩家主动选，
	# 留着会把"直接离开"这种更重要的选项挤掉。
	var prof_extra := _profession_approach_option()
	if not prof_extra.is_empty():
		opts.insert(0, prof_extra)
		# 从末尾移除 assault（它在 options_for 里排最后）
		for i in range(opts.size() - 1, -1, -1):
			if str((opts[i] as Dictionary).get("id", "")) == "assault":
				opts.remove_at(i)
				break
	var payload := {
		"title": "怎么打这一场",
		"lines": ["你可以不流血，但每条路都有代价。"],
		"choices": opts,
	}
	_approach_panel = _ensure_approach_panel()
	if _approach_panel == null:
		return
	if _approach_panel.has_signal("chosen"):
		_approach_panel.connect("chosen", _on_approach_chosen, CONNECT_ONE_SHOT)
	_approach_panel.call("ask", payload)

## 把当前职业的专属解法包装成一个选项（没有可用解法时返回空字典）
func _profession_approach_option() -> Dictionary:
	if _solutions == null or not is_instance_valid(_solutions):
		return {}
	var pid := str(GameState.profession_id)
	if pid == "":
		return {}
	var prof = load("res://scripts/profession.gd").new()
	prof.call("load_data")
	var uniq := str(prof.call("unique_solution", pid, "intimidate"))
	if uniq == "":
		# 不同职业的解法键不同，挨个试
		for k in ["shortcut", "recruit", "weakness"]:
			uniq = str(prof.call("unique_solution", pid, k))
			if uniq != "":
				break
	if uniq == "":
		return {}
	return {
		"text": "用你的老本行",
		"desc": uniq,
		"cost": "只有你能走的路",
		"honor": 0,
		"solution_id": "profession",
	}

func _on_approach_chosen(_index: int, choice: Dictionary) -> void:
	var sid := str(choice.get("solution_id", choice.get("id", "")))
	_approach_chosen = sid
	var area := str(_encounter.get("area_id", ""))
	if sid == "profession":
		# 职业解法：不结束战斗，只是给玩家额外的手段（第八轮已接进 E 交互）
		_show_honor_notice("你有别人没有的办法。按 [E] 用出来。")
		get_tree().paused = false
		return
	var feedback := EncounterSolution.apply(sid, GameState, area)
	if feedback != "":
		_show_honor_notice(feedback)
	match sid:
		"stealth":
			# 绕后：直接算这一场过了。
			# 【关键】击杀数不能记成 kill_target —— 玩家一个人都没杀，
			# 那样既拿了满击杀又拿满战利品，潜行就变成纯赚，违背设计书
			# 「没有两全路径」。这里保留 _kills=0（确实没打），
			# 战利品也不发（没清场就拿不到战场上的东西）。
			get_tree().paused = false
			_kills = 0
			_stealthed = true
			_finish(true)
		"mechanism":
			# 利用机关：场地里的危险机关全拆掉，然后正常打（省力但没了证据）
			get_tree().paused = false
			_disable_all_mechanisms()
		"negotiate":
			# 说服/谈判：不流血解决（设计书 §2.2.1）。荣誉上升，记一笔和平解决。
			get_tree().paused = false
			_kills = 0
			_finish(true)
		"leave":
			# 直接离开：不打，回营地。地点已记恶化。
			get_tree().paused = false
			GameState.end_run()
			SceneRouter.goto_camp()
		"assault":
			# 正面清剿：正常开打，但荣誉要扣（设计书 §2.2.1「荣誉下降」）
			get_tree().paused = false
		_:
			# 面板被取消/关闭（Esc）也算正面开打 —— 设计书要求"没有两全路径"，
			# 不能因为玩家不选就免掉代价。
			EncounterSolution.apply("assault", GameState, area)
			get_tree().paused = false

## 拆掉场上所有危险机关（"利用机关"解法的具体效果）
func _disable_all_mechanisms() -> void:
	for m in get_tree().get_nodes_in_group("interactables"):
		if not is_instance_valid(m):
			continue
		if m.has_method("is_danger") and bool(m.call("is_danger")):
			m.queue_free()
	for t in get_tree().get_nodes_in_group("traps"):
		if is_instance_valid(t):
			t.queue_free()
	_show_honor_notice("机关都停了。这地方也不会再说话。")

func _ensure_approach_panel() -> Node:
	if _approach_panel != null and is_instance_valid(_approach_panel):
		return _approach_panel
	var path := "res://scenes/choice_panel.tscn"
	if not ResourceLoader.exists(path):
		return null
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var n := ps.instantiate()
	if n == null:
		return null
	n.name = "ApproachPanel"
	# 必须挂 CanvasLayer：Control 直接挂 Node2D 下会被 Camera2D 变换到世界原点
	var layer := CanvasLayer.new()
	layer.name = "ApproachLayer"
	layer.layer = 6
	add_child(layer)
	layer.add_child(n)
	_approach_panel = n
	return n

## 美术第八轮：职业专属解法（设计书 §2.4.1「每个职业有 1–2 条专属解法」）。
## 第七轮只备好了数据和方法，战斗里从没消费过 —— 四个职业在玩法上完全一样。
var _solutions: RefCounted = null

func _mount_profession_solutions() -> void:
	_solutions = ProfessionSolution.new()
	if _solutions == null:
		return
	_solutions.call("reset_run", str(GameState.profession_id))
	# 铭记者：开局就能看破精英弱点（不需要玩家自己发现）
	if _solutions.call("can_use", "weakness"):
		call_deferred("_try_chronicler_insight")

## 铭记者看破弱点：精英战开场给提示（设计书「Boss 战获得提示」）
func _try_chronicler_insight() -> void:
	if _solutions == null or not is_instance_valid(_solutions):
		return
	for e in get_tree().get_nodes_in_group("enemies"):
		if _solutions.call("can_break_weakness", e):
			_solutions.call("mark_used", "weakness")
			# 降低其格挡，让"看破弱点"在数值上真的有效果
			e.set("guard_max", maxf(4.0, float(e.get("guard_max")) * 0.6))
			_show_honor_notice("你认得这种站架——他的破绽在左肋。")
			return

## 进入战斗态：把场景元素的标签关掉（陷阱等危险元素除外）。
## 原来只写了 set_combat(false)（战斗结束时恢复），从没调用过 true，
## 导致所有元素标签全程显示，在 320×180 下比元素本体还醒目。
func _enter_combat_mode() -> void:
	_in_combat = true
	for el in element_container.get_children():
		if el.has_method("set_combat"):
			el.call("set_combat", true)

## ESC 暂停 / 设置菜单（美术第五轮）。
## 挂在 UILayer 下（屏幕坐标），process_mode=ALWAYS，暂停时自己仍能收输入。
## 菜单打开时 get_tree().paused = true，敌人/子弹/计时器全部原地冻结。
func _mount_pause_menu() -> void:
	var ps := PAUSE_MENU_SCENE.instantiate() as Control
	if ps == null:
		return
	ps.name = "PauseMenu"
	ui_layer.add_child(ps)
	if ps.has_method("set_context"):
		ps.call("set_context", "battle")
	_pause_menu = ps

## 战斗结束时禁用暂停：结算面板/死亡卡片显示期间按 ESC 不该弹出暂停菜单。
func _set_pause_enabled(on: bool) -> void:
	if _pause_menu == null or not is_instance_valid(_pause_menu):
		return
	_pause_menu.set("enabled", on)
	if not on and _pause_menu.has_method("is_open") and bool(_pause_menu.call("is_open")):
		_pause_menu.call("close")

## 剧情组件：敌人半血冒台词、地点过渡出回忆。
## 挂成根节点的 "StoryTrigger" 子节点，enemy.gd 会自己向上找到它。
func _mount_story() -> void:
	var s = load("res://scripts/story_trigger.gd")
	if s == null:
		return
	var node = s.new()
	node.name = "StoryTrigger"
	add_child(node)
	if node.has_method("reset_run"):
		node.call("reset_run")
	_story = node

## 战斗台词组件（供 enemy 用；enemy 会自己向上查找）
var _story: Node = null

## 路边遭遇 NPC（美术第五轮接线）。
## story_trigger.gd 早就写好了 spawn_encounter_npc()，但全工程没有任何调用方 ——
## 文档里的「路边活人」永远不会出现。这里在战斗/拾取段生成时放一个，
## 位置取场地边缘（避开 HUD、出生中心与战斗热点），玩家自己走过去搭话。
func _spawn_roadside_npc() -> void:
	if _story == null or not is_instance_valid(_story):
		return
	if not _story.has_method("spawn_encounter_npc"):
		return
	# 拾取段与战斗段都给：拾取段更安静，正好适合碰到人
	var area := str(_encounter.get("area_id", ""))
	if area == "":
		area = "suburb"
	# 位置：以玩家出生点（场地中心）为基准偏出约一屏内，玩家走两步就能碰到，
	# 同时避开正中心（那里是出生点与战斗热点）和左上 HUD 覆盖区。
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_encounter.get("layout_seed", 0)) + 7717
	var cx := WORLD_W * 0.5
	var cy := WORLD_H * 0.5
	var spots: Array = [
		Vector2(cx + 108.0, cy - 46.0),   # 右上
		Vector2(cx - 112.0, cy - 42.0),   # 左上（远离 HUD 下方）
		Vector2(cx + 96.0, cy + 52.0),    # 右下
		Vector2(cx - 100.0, cy + 48.0),   # 左下
	]
	var at: Vector2 = spots[rng.randi() % spots.size()]
	# 再抖一点，避免每局都在同一点
	at += Vector2(rng.randf_range(-8.0, 8.0), rng.randf_range(-5.0, 5.0))
	at.x = clampf(at.x, 24.0, WORLD_W - 24.0)
	at.y = clampf(at.y, 24.0, WORLD_H - 24.0)
	# 美术第十二轮（设计书 §3.5）：地点恶化过 → 优先刷"质问你"的人。
	# 设计书原文：「该地点状态永久改变，解锁"后果"类剧情，NPC 会质问你当时在哪」。
	# 所以这里先试后果剧情，取不到才回退到普通路边遭遇。
	var npc: Node = null
	if _story.has_method("is_area_worsened") and bool(_story.call("is_area_worsened", area)):
		npc = _story.call("spawn_encounter_npc", element_container, at, area, "consequence")
	if npc == null:
		npc = _story.call("spawn_encounter_npc", element_container, at, area)
	if npc == null:
		return
	if npc is Node2D:
		(npc as Node2D).z_index = 1


## 小地图：把当前局的路线喂给它。
## 它自己负责画，battle 只负责挂载 + 喂数据 + 告诉它现在到哪了。
## 右上角进度角标：地点名 + 第几段 + 全程度。
## 替换原来 64×36 的 6 点点阵——那个信息量太低，玩家看不懂也不会动。
func _mount_minimap() -> void:
	var ps := load("res://scenes/corner_progress.tscn") as PackedScene
	if ps == null:
		return
	var mm := ps.instantiate()
	if mm == null:
		return
	ui_layer.add_child(mm)
	_minimap = mm
	var rd := _current_run_data()
	if not rd.is_empty() and mm.has_method("bind_run"):
		mm.call("bind_run", rd)
	_sync_minimap_position()

## 路线地图（按 M 打开全屏）：一行一个地点，每地点三格显示类型/敌人/道具。
## 用新的 route_map.gd，替换原来只能显示点阵的 route_panel。
func _mount_route_panel() -> void:
	var ps := load("res://scenes/route_map.tscn") as PackedScene
	if ps == null:
		return
	var rp := ps.instantiate()
	if rp == null:
		return
	ui_layer.add_child(rp)
	_route_panel = rp
	var rd := _current_run_data()
	if rd.is_empty():
		return
	if rp.has_method("bind_run"):
		rp.call("bind_run", rd)
	# 美术第八轮：把时效地点状态喂给路线图（即将失效 / 已失效废墟）
	if rp.has_method("bind_timed_from_state"):
		rp.call("bind_timed_from_state")

## 当前局的路线数据（run_generator 生成的）。没有时返回空字典。
func _current_run_data() -> Dictionary:
	# 优先用 SceneRouter 写进 GameState 的整局路线（6 地点 × 3 段）
	var rd: Dictionary = GameState.get_run_data()
	if not rd.is_empty():
		return rd
	# 兜底：从当前遭遇反推一个最小结构，保证 UI 至少有东西显示
	if not _encounter.is_empty():
		return {
			"segments_per_area": 3,
			"areas": [{
				"area_id": str(_encounter.get("area_id", "suburb")),
				"area_name": str(_encounter.get("area_name", "")),
				"order": 1,
				"segments": [{"type": "combat", "template": "", "done": false}],
			}],
		}
	return {}

## 告诉小地图当前推进到哪个地点/片段
func _sync_minimap_position() -> void:
	if _minimap == null or not is_instance_valid(_minimap):
		return
	if not _minimap.has_method("set_position"):
		return
	# 用 SceneRouter 记下的真实位置
	var pos: Dictionary = GameState.get_run_position()
	var ai := int(pos.get("area", 0))
	var si := int(pos.get("segment", 0))
	if ai < 0:
		ai = 0
	if si < 0:
		si = 0
	_minimap.call("set_position", ai, si)

## 把玩家和相机放到战场中心。
## battle.tscn 里写死的是 (160,90)（旧的一屏世界坐标），
## 现在战场 960×360，继续放 (160,90) 会让玩家贴着左上角、相机边界也夹不住。
func _place_player_at_center() -> void:
	var center := Vector2(WORLD_W, WORLD_H) * 0.5
	if player != null:
		player.global_position = center
	if camera != null:
		camera.position = center
	# 让 juice 的震屏基准也跟上（否则第一次震屏会把相机拉回旧位置）
	if _juice != null and _juice.has_method("set_camera_base"):
		_juice.call("set_camera_base", center)

## 拾取段：按模板 reward 在场景里生成奖励物。
## 之前完全没实现——拾取段进去是个空场，玩家什么都拿不到（全流程验证才暴露）。
## reward 三种：weapon（随机武器）/ item（道具）/ material（材料）
func _spawn_pickup_rewards() -> void:
	if _encounter.is_empty():
		return
	var stype := str(_encounter.get("segment_type", "combat"))
	if stype != "pickup":
		return
	var reward := str(_encounter.get("reward", "material"))
	var cnt := 1
	var rc = _encounter.get("reward_count", [1, 1])
	if typeof(rc) == TYPE_ARRAY and (rc as Array).size() >= 2:
		cnt = randi_range(int(rc[0]), int(rc[1]))
	cnt = maxi(1, cnt)

	# 在玩家周围撒开，避免叠在一起
	for i in cnt:
		var ang := float(i) * 2.39996323 + 0.7
		var at := player.global_position + Vector2(cos(ang), sin(ang)) * 22.0
		match reward:
			"weapon":
				_spawn_weapon_pickup(at)
			"item":
				_spawn_item_pickup(at)
			_:
				_spawn_material_pickup(at)

## 生成一把随机武器掉落
func _spawn_weapon_pickup(at: Vector2) -> void:
	var ps := load("res://scenes/weapon_pickup.tscn") as PackedScene
	if ps == null:
		return
	var node := ps.instantiate()
	# WeaponData 没有"随机掷一把"的接口，用 get_all() 取全部实例再随机挑一个。
	# get_all() 返回的是「武器 × 品质」的组合实例（8 把 × 3 品质），
	# 直接整份塞给掉落物，它会自己读 weapon_id / quality_id。
	var all: Array = []
	if WeaponData != null:
		all = WeaponData.get_all()
	if all.is_empty():
		node.queue_free()
		return
	var inst: Dictionary = all[randi() % all.size()]
	if "weapon" in node:
		node.set("weapon", inst)
	if "weapon_id" in node:
		node.set("weapon_id", str(inst.get("weapon_id", "")))
	if "quality_id" in node:
		node.set("quality_id", str(inst.get("quality_id", "")))
	node.global_position = at
	element_container.add_child(node)

## 生成一个随机道具掉落
func _spawn_item_pickup(at: Vector2) -> void:
	var ps := load("res://scenes/item_pickup.tscn") as PackedScene
	if ps == null:
		return
	# ItemData 是实例类（持有自己解析好的道具表），缓存一份复用。
	# 原来每次掉落都 new() 一个 —— 虽然现在 DataLoader 有缓存了，
	# 但 new() 本身仍要跑一遍 _normalize 遍历全部道具。
	var idata = _item_data_cache
	if idata == null:
		var ItemDataScript = load("res://scripts/item_data.gd")
		if ItemDataScript == null:
			return
		idata = ItemDataScript.new()
		_item_data_cache = idata
	var ids: Array = idata.call("get_ids") if idata.has_method("get_ids") else []
	if ids.is_empty():
		return
	var node := ps.instantiate()
	if "item_id" in node:
		node.set("item_id", str(ids[randi() % ids.size()]))
	if "count" in node:
		node.set("count", 1)
	node.global_position = at
	element_container.add_child(node)

## ItemData 复用实例（道具表在整局里不会变，没必要每次掉落重解析）
var _item_data_cache = null

## 材料堆：不需要单独的拾取物，靠近直接结算
func _spawn_material_pickup(at: Vector2) -> void:
	# 材料不走独立场景，直接给（营地/存档只记总数）
	GameState.add_materials(randi_range(2, 4))

## 招牌机制：把前几次死在本地点留下的尸体刷进场景。
## 尸体组件自己处理"靠近按 E 捡回武器"，battle 只负责摆放。
func _spawn_corpses() -> void:
	var CorpseScript = load("res://scripts/corpse.gd")
	if CorpseScript == null:
		return
	var aid := _current_area_id()
	if aid == "":
		aid = "suburb"
	# 用 Elements 容器：尸体是场景元素，跟着关卡一起清
	var spawned: Array = CorpseScript.spawn_for_area(element_container, aid)
	if spawned.size() > 0:
		print("[corpse] 本地点刷出 %d 具尸体" % spawned.size())

## 玩家死亡时，把这一局的自己记成尸体，下一局就能遇到。
func _record_corpse_on_death() -> void:
	var CorpseScript = load("res://scripts/corpse.gd")
	if CorpseScript == null or player == null:
		return
	var aid := _current_area_id()
	if aid == "":
		aid = "suburb"
	var w: Dictionary = {}
	if player.has_method("get_current_weapon"):
		w = player.call("get_current_weapon")
	var rec: Dictionary = CorpseScript.make_record(
		aid, player.global_position, GameState.deaths + 1, w, GameState.run_kills)
	GameState.add_corpse(rec)

## 素材接入阶段三：程序化挂 TileMap 地形（纯视觉，不设碰撞）
## 必须在 _load_level_config() 之后调用，地形才知道该染什么地点的色
func _mount_terrain() -> void:
	var script = load("res://scripts/terrain.gd")
	if script == null:
		return
	var node = script.new()
	node.name = "TerrainRoot"
	# 先注入地点再入树，保证 _ready 里染色取到正确色板
	var aid := _current_area_id()
	if aid == "":
		aid = "suburb"
	if "area_id" in node:
		node.set("area_id", aid)
	add_child(node)
	move_child(node, 0)
	# 从地形读出战场实际尺寸，供 _world() 映射与相机边界使用。
	# 地形是唯一知道世界多大的人，battle 不该自己猜。
	if node.has_method("world_size"):
		var ws: Vector2 = node.call("world_size")
		if ws.x > 0.0 and ws.y > 0.0:
			WORLD_W = ws.x
			WORLD_H = ws.y
	# 美术升级：旧地形（8×8 小砖染色）太素，隐藏它，改用 world_art 的 16px 像素地形块。
	# 旧节点保留（world_size 仍由它提供）只是不可见，零风险。
	if node is CanvasItem:
		(node as CanvasItem).visible = false
	_mount_world_art(aid)

## 世界美术层：16px 像素地形块 + 瓦片小屋 + 树石灯等，铺满整个 960×360 战场。
## 纯表现：不建碰撞、不改走位；素材缺失时内部自动跳过。
func _mount_world_art(aid: String) -> void:
	var wa_script = load("res://scripts/world_art.gd")
	if wa_script == null:
		return
	var wa = wa_script.new()
	wa.name = "WorldArt"
	wa.set("mode", wa_script.Mode.FIELD)
	wa.set("area_id", aid)
	add_child(wa)
	# 放在地形/背景之上、角色与掩体之下（z=-75）
	if wa is CanvasItem:
		(wa as CanvasItem).z_index = -75

## 战场背景：网格地板 + 地点剪影 + 暗角（纯 _draw，无贴图）。
## 必须在其它节点之前加入，靠 z_index=-100 保证在最底层。
## 地点 id 用于取色板（美术规划书 §3.5）。
func _mount_backdrop() -> void:
	# M1：统一用通用 Backdrop 组件（scenes/backdrop.tscn），style=0 战斗
	var bd := BACKDROP_SCENE.instantiate() as Node2D
	if bd == null:
		return
	# 先定地点再入树，保证 _ready 里能取到正确色板
	var aid := _current_area_id()
	if aid == "":
		aid = "suburb"
	if bd.has_method("set_area"):
		bd.call("set_area", aid)
	elif "area_id" in bd:
		bd.set("area_id", aid)
	add_child(bd)
	move_child(bd, 0)

## M1-D：把本局地点写进 GameState（遭遇模式有 area_name；levels.json 旧路径用关卡名）
func _record_area_progress() -> void:
	var aid := str(_encounter.get("area_id", "")) if not _encounter.is_empty() \
		else str(level_config.get("area_id", ""))
	var aname := str(_encounter.get("area_name", "")) if not _encounter.is_empty() \
		else str(level_config.get("name", ""))
	GameState.record_area_reached(aid, aname)

## M1-D 缺口 1：把背包面板挂到战斗场景（bag_panel.gd 自己监听 Tab/I/Esc，无需再接线）
## 面板绑到 GameState.inventory，保证「战斗里 Tab 看到的背包」＝「存档里的背包」。
func _mount_bag_panel() -> void:
	var bag := BAG_PANEL_SCENE.instantiate() as Control
	if bag == null:
		return
	bag.name = "BagPanel"
	ui_layer.add_child(bag)
	if bag.has_method("bind_inventory"):
		bag.call("bind_inventory", GameState.inventory)

## M1-D 缺口 2：死亡结算面板（UI 规格 §3）。死亡时由 battle.gd 弹面板，
## E → 回营地（M1 死亡不直接重开，先回营地看最远到达与保留的传世）。
## 接的是既有 player.died 信号（只加转发，不改 _on_player_died / _finish 的逻辑）。
func _mount_death_panel() -> void:
	_death_panel = DEATH_PANEL_SCENE.instantiate() as Control
	if _death_panel == null:
		return
	_death_panel.name = "DeathPanel"
	ui_layer.add_child(_death_panel)
	if _death_panel.has_signal("restart_requested"):
		_death_panel.connect("restart_requested", _on_death_restart_requested)
	# 美术第九轮（设计书 §3.5）：撤退是另一条路，后果不同
	if _death_panel.has_signal("retreat_requested"):
		_death_panel.connect("retreat_requested", _on_death_retreat_requested)
	# 信号转发：player.died 已在上面连到 _on_player_died（先跑），这里追加一个后跑的
	# 处理器，把死亡统一显示成 UI 规格 §3 的结算面板（而不是旧的简短结果框）。
	if not player.died.is_connected(_pop_death_panel):
		player.died.connect(_pop_death_panel)

## M1-D：死亡后弹结算面板（数据全部来自 GameState，battle 不自己算）
## 面板不显示分数/评级/离传世差多少（规格 §3.4）。
func _pop_death_panel() -> void:
	if _death_panel == null:
		return
	result_panel.hide()   # 死亡统一走结算面板；result_panel 只留给胜利结算
	var s: Dictionary = GameState.push_death_summary()
	_death_panel.call("show_result", str(s.get("area", "")), int(s.get("kills", 0)),
		int(s.get("weapons_found", 0)))

## M1-D：死亡结算面板的「[E] 重新上路」→ 回营地
## lead 集成：改走 SceneRouter，与其它场景切换保持统一淡入淡出
func _on_death_restart_requested() -> void:
	# 设计书 §3.5「战斗中死亡 → 可原地重试（不惩罚养成进度）」
	# 这里重开当前遭遇，养成（材料/等级/武器/好感）全部保留。
	GameState.end_run()
	if _encounter.is_empty():
		SceneRouter.goto_camp()
		return
	# 保留当前遭遇，重新进同一个片段（不推进路线）
	var keep := _encounter.duplicate(true)
	SceneRouter.restart_current_encounter(keep)

## 设计书 §3.5「撤退/放弃任务 → 剧情继续推进，世界状态改变」。
## 代价要具体，不能只是"回营地"：撤退会推进路线（这一段算你放弃了），
## 并且记一笔"你当时不在"，供后果类剧情使用。
func _on_death_retreat_requested() -> void:
	GameState.end_run()
	var raid := str(_encounter.get("area_id", "")) if not _encounter.is_empty() else ""
	GameState.record_retreat(raid)
	# 骨架改造：撤退 = 你走了，这里会继续坏下去（"错过的代价"）
	if raid != "":
		SceneRouter.finish_area(raid, "left")
	else:
		SceneRouter.goto_camp()

# ---------------- 关卡配置（§2.6） ----------------
## 读 GameState.current_level 对应的配置；读不到时保持 @export 默认值（直接跑 battle.tscn 调试也不会崩）
## M1-C：优先用「当前遭遇」（地点片段生成），否则回退 levels.json 旧逻辑（向后兼容）
func _load_level_config() -> void:
	_encounter = _take_current_encounter()
	if not _encounter.is_empty():
		_apply_encounter_config()
		return

	var level_id: String = GameState.current_level
	level_config = DataLoader.get_level(level_id)
	if level_config.is_empty():
		# 回退：无配置（比如直接运行本场景调试）→ 用 @export 默认值
		level_config = {}
		return

	# 胜利条件（设计书 §2.6 的 9 种类型）
	match str(level_config.get("victory", "")).to_lower():
		"time": victory_mode = Victory.TIME
		"target": victory_mode = Victory.TARGET
		"kill": victory_mode = Victory.KILL
		"defend": victory_mode = Victory.DEFEND
		"escort": victory_mode = Victory.ESCORT
		"reach": victory_mode = Victory.REACH
		"waves": victory_mode = Victory.WAVES
		"timed_kill": victory_mode = Victory.TIMED_KILL
		"resource": victory_mode = Victory.RESOURCE

	if int(level_config.get("time_target", 0)) > 0:
		time_target = float(level_config.get("time_target", time_target))
	if int(level_config.get("kill_target", 0)) > 0:
		kill_target = int(level_config.get("kill_target", kill_target))
	if int(level_config.get("defend_hp", 0)) > 0:
		defend_hp = int(level_config.get("defend_hp", defend_hp))
	if float(level_config.get("escort_speed", 0.0)) > 0.0:
		escort_speed = float(level_config.get("escort_speed", escort_speed))
	if int(level_config.get("waves_total", 0)) > 0:
		waves_total = int(level_config.get("waves_total", waves_total))
	if float(level_config.get("reach_radius", 0.0)) > 0.0:
		reach_radius = float(level_config.get("reach_radius", reach_radius))

	# 敌人组合
	var mix = level_config.get("enemy_mix", [])
	if typeof(mix) == TYPE_ARRAY and not mix.is_empty():
		_enemy_mix.clear()
		for m in mix:
			_enemy_mix.append(str(m))

# ---------------- 遭遇模式辅助（M1-C 新增；只被 _load_level_config / _build_level / _spawn_enemy 调用） ----------------
## 从 GameState 取「当前遭遇」：优先 meta（Area 推进写入），其次 current_encounter 属性。
## 取到后即清除 meta，避免同一遭遇被下一次进战斗重复消费。取不到返回空字典（→ 回退旧逻辑）。
func _take_current_encounter() -> Dictionary:
	var cfg: Dictionary = {}
	if GameState.has_meta("current_encounter"):
		var m = GameState.get_meta("current_encounter")
		if typeof(m) == TYPE_DICTIONARY:
			cfg = (m as Dictionary).duplicate(true)
		GameState.remove_meta("current_encounter")
	elif "current_encounter" in GameState:
		var p = GameState.get("current_encounter")
		if typeof(p) == TYPE_DICTIONARY:
			cfg = (p as Dictionary).duplicate(true)

	# 没有 source 标记的不当遭遇用（防止误吃别的字典）
	if cfg.is_empty() or str(cfg.get("source", "")) != "encounter":
		return {}

	var seg_type := str(cfg.get("segment_type", "combat"))
	# 战斗段与拾取段都进 battle：
	# 拾取段原来被这里直接拒掉（返回空 → 回退旧逻辑 → 环节全乱），
	# 导致拾取段根本没有奖励生成。现在两种类型都接受，
	# 拾取段的胜利条件/输入由 _check_victory 与 _unhandled_input 单独处理。
	if seg_type != "combat" and seg_type != "pickup":
		return {}
	return cfg

## 把遭遇配置翻译成 battle 现有字段（level_config / victory_mode / kill_target / _enemy_mix）
func _apply_encounter_config() -> void:
	level_config = _encounter
	_pending_enemies = []
	var arr = _encounter.get("enemies", [])
	if typeof(arr) == TYPE_ARRAY:
		_pending_enemies = (arr as Array).duplicate(true)
	_spawned_encounter = 0

	# 设计书 §2.6：胜利条件由遭遇模板决定，不再一律是"杀光"。
	# 不填 victory 的旧模板仍然回退到 KILL，保持向后兼容。
	victory_mode = Victory.KILL
	kill_target = maxi(1, _pending_enemies.size())
	var vmode := str(_encounter.get("victory", "")).to_lower()
	match vmode:
		"time": victory_mode = Victory.TIME
		"target": victory_mode = Victory.TARGET
		"kill": victory_mode = Victory.KILL
		"defend": victory_mode = Victory.DEFEND
		"escort": victory_mode = Victory.ESCORT
		"reach": victory_mode = Victory.REACH
		"waves": victory_mode = Victory.WAVES
		"timed_kill": victory_mode = Victory.TIMED_KILL
		"resource": victory_mode = Victory.RESOURCE
	# 各条件自己的参数（缺省就用脚本里的默认值）
	if int(_encounter.get("defend_hp", 0)) > 0:
		defend_hp = int(_encounter.get("defend_hp", defend_hp))
	if float(_encounter.get("escort_speed", 0.0)) > 0.0:
		escort_speed = float(_encounter.get("escort_speed", escort_speed))
	if int(_encounter.get("waves_total", 0)) > 0:
		waves_total = int(_encounter.get("waves_total", waves_total))
	if float(_encounter.get("reach_radius", 0.0)) > 0.0:
		reach_radius = float(_encounter.get("reach_radius", reach_radius))
	if float(_encounter.get("time_target", 0.0)) > 0.0:
		time_target = float(_encounter.get("time_target", time_target))
	if int(_encounter.get("kill_target", 0)) > 0:
		kill_target = int(_encounter.get("kill_target", kill_target))

	# 场地布置 RNG：同 layout_seed 同布置
	_layout_rng.seed = int(_encounter.get("layout_seed", 0))

	# 敌人种类表回填（拾取/兼容路径仍可能需要）
	_enemy_mix.clear()
	for e in _pending_enemies:
		if typeof(e) == TYPE_DICTIONARY:
			_enemy_mix.append(str((e as Dictionary).get("kind", "melee")))
	if _enemy_mix.is_empty():
		_enemy_mix = ["melee", "melee", "charger", "ranged"]

# ---------------- 关卡布置（§2.7 最小集） ----------------
func _build_level() -> void:
	# 遭遇模式：按模板的场地元素配置生成（掩体/陷阱/机关数量可变）
	if not _encounter.is_empty():
		_build_layout_encounter()
		return

	var layout := str(level_config.get("layout", "open"))
	if layout == "tight":
		_build_layout_tight()
	else:
		_build_layout_open()

## 遭遇布局：元素数量来自遭遇模板（encounters.json 的 elements），
## 位置由 layout_seed 决定 → 同 seed 同布置。数量为 0 的类型不生成。
func _build_layout_encounter() -> void:
	var el: Dictionary = {}
	var raw = _encounter.get("elements", {})
	if typeof(raw) == TYPE_DICTIONARY:
		el = raw as Dictionary
	var layout := str(_encounter.get("layout", "open"))
	var tight := layout == "tight"

	# 掩体：实心 / 半高 / 可破坏
	var solid := int(el.get("cover_solid", 2))
	var low := int(el.get("cover_low", 1))
	var brk := int(el.get("cover_breakable", 0))
	for i in solid:
		_add_cover(_pick_element_pos(tight, 0, i), 0, Vector2(38, 38))
	for i in low:
		_add_cover(_pick_element_pos(tight, 1, i), 1, Vector2(52, 26))
	for i in brk:
		_add_cover(_pick_element_pos(tight, 2, i), 2, Vector2(34, 34))

	# 陷阱：静态尖刺 / 周期地刺
	var spike := int(el.get("trap_spike", 1))
	var periodic := int(el.get("trap_periodic", 0))
	for i in spike:
		_add_trap(_pick_element_pos(tight, 3, i), 0, Vector2(30, 26))
	for i in periodic:
		_add_trap(_pick_element_pos(tight, 4, i), 1, Vector2(34, 28))

	# 机关：补给 / 周期闸
	var supply := int(el.get("mech_supply", 0))
	var gate := int(el.get("mech_gate", 0))
	for i in supply:
		_add_mech(_pick_element_pos(tight, 5, i), 1)
	for i in gate:
		_add_mech(_pick_element_pos(tight, 6, i), 5)

## 从预设候选点里按 layout_seed 取位置，避免元素重叠（每类元素用互不相同的散列）
func _pick_element_pos(tight: bool, kind_slot: int, idx: int) -> Vector2:
	var safe := _safe_points(tight)
	if safe.is_empty():
		return Vector2(640, 360)
	var key := kind_slot * 97 + idx * 13 + int(_encounter.get("segment_index", 0)) * 7
	var at := absi(key + _layout_rng.randi_range(0, safe.size() - 1)) % safe.size()
	return safe[at]

## 战场安全散点（远离玩家出生点 640,360，也不贴屏幕边）
func _safe_points(tight: bool) -> Array:
	if tight:
		return [
			Vector2(420, 300), Vector2(860, 300), Vector2(430, 480),
			Vector2(850, 480), Vector2(640, 200), Vector2(560, 520),
			Vector2(720, 520), Vector2(640, 560),
		]
	return [
		Vector2(430, 300), Vector2(850, 300), Vector2(640, 200),
		Vector2(560, 470), Vector2(760, 470), Vector2(360, 520),
		Vector2(920, 200), Vector2(520, 360), Vector2(780, 360),
		Vector2(300, 260), Vector2(700, 260), Vector2(980, 420),
	]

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

## 世界坐标映射：
## 场地元素/出生点/安全散点全按 1280×720 的原始空间写的（旧坐标体系）。
## 现在战场是 WORLD_W × WORLD_H（≈960×360），要把 1280 空间等比映射进去。
##
## 原来的 _world_scale()=0.25 是「÷4 缩到 320 视口」，世界只有一屏时成立。
## 世界扩大到 3×2 屏后继续用 0.25 会让所有元素挤在左上角一小块，
## 所以改成按世界尺寸动态算。
const ORIGIN_W := 1280.0
const ORIGIN_H := 720.0

var WORLD_W := 960.0     # 战场实际宽度（由 terrain 决定）
var WORLD_H := 360.0

func _world(pos: Vector2) -> Vector2:
	return Vector2(
		pos.x / ORIGIN_W * WORLD_W,
		pos.y / ORIGIN_H * WORLD_H)

## 元素尺寸缩放比。
## 位置要按战场比例映射，但**尺寸不能跟着缩** —— 元素本体只有 8~13 逻辑像素，
## 再乘 0.75 会糊成点。所以尺寸固定 0.25（= 1280 空间里的 38px 掩体 → 9.5px），
## 与「碰撞体不缩」这条铁律一致。
func _world_scale() -> float:
	return 0.25

func _add_cover(pos: Vector2, kind: int, sz: Vector2) -> void:
	var c := COVER_SCENE.instantiate()
	c.set("kind", kind)
	c.set("size", sz * _world_scale())
	c.set("area_id", _current_area_id())   # 地点色板（美术方案 §1.5）
	c.position = _world(pos)
	element_container.add_child(c)

func _add_trap(pos: Vector2, kind: int, sz: Vector2) -> void:
	var t := TRAP_SCENE.instantiate()
	t.set("kind", kind)
	t.set("size", sz * _world_scale())
	t.set("area_id", _current_area_id())
	t.position = _world(pos)
	element_container.add_child(t)

func _add_mech(pos: Vector2, kind: int) -> void:
	var m := MECH_SCENE.instantiate()
	m.set("kind", kind)
	m.set("area_id", _current_area_id())
	m.position = _world(pos)
	element_container.add_child(m)

## 当前地点 id（遭遇模式取 area_id；旧关卡路径取 level_config）
func _current_area_id() -> String:
	if not _encounter.is_empty():
		return str(_encounter.get("area_id", ""))
	return str(level_config.get("area_id", ""))

# ---------------- 主循环 ----------------
func _physics_process(delta: float) -> void:
	# 打击感：震屏衰减 + 顿帧兜底（放在 _finished 早退之前，结算后也要收尾）
	if _juice != null:
		_juice.tick()
	# 相机跟随必须在 juice.tick() 之后：tick 里会把震屏偏移写进 camera.position，
	# 我们先把"基准点"更新到玩家身上，震屏叠加在这个基准之上。
	_update_camera_follow(delta)
	if _finished:
		return
	_elapsed += delta

	_spawn_timer -= delta
	if _spawn_timer <= 0.0 and enemy_container.get_child_count() < MAX_ENEMIES:
		_spawn_timer = SPAWN_INTERVAL
		_spawn_enemy()

	_update_new_victory_objects(delta)   # §2.6 新增胜利条件的每帧推进
	_check_victory()
	_refresh_hud()

## 相机跟随玩家（屏幕中心 = 角色位置）。
## 之前相机写死在 (160, 90) 从不移动 —— 玩家一走出初始视野就看不见自己了。
## 做法：平滑插值到玩家位置，并夹在世界边界内（避免画面移出地图露黑边）。
const CAMERA_LERP := 8.0        # 越大跟得越紧；8 约等于 0.12s 追上

func _update_camera_follow(delta: float) -> void:
	if camera == null or player == null:
		return
	if not is_instance_valid(player):
		return
	var target: Vector2 = player.global_position
	# 世界边界：相机中心不能越界，否则会看到地图外的空白。
	# 用 terrain 报上来的真实世界尺寸（不是写死的格数）。
	var vp := get_viewport_rect().size
	var half := vp * 0.5
	var world_min := half
	var world_max := Vector2(WORLD_W, WORLD_H) - half
	if world_max.x > world_min.x:
		target.x = clampf(target.x, world_min.x, world_max.x)
	if world_max.y > world_min.y:
		target.y = clampf(target.y, world_min.y, world_max.y)
	# 平滑跟随（帧率无关）
	var k := 1.0 - exp(-CAMERA_LERP * delta)
	camera.position = camera.position.lerp(target, k)
	# 把新基准告诉 juice，否则震屏复位时会把相机拽回旧的 (160,90)
	if _juice != null and _juice.has_method("set_camera_base"):
		_juice.call("set_camera_base", camera.position)

## 美术第十一轮：§2.6 六种新增胜利条件的每帧推进。
## 全部只做"位置/血量/计数"的推进，不改战斗系统本体（§2.6 硬约束）。
func _update_new_victory_objects(delta: float) -> void:
	# ---- 护送：对象朝终点匀速走，到达即标记完成 ----
	if victory_mode == Victory.ESCORT:
		if _escort_target != null and is_instance_valid(_escort_target) and not _escort_done:
			var t := _escort_target as Node2D
			var to := _escort_goal - t.global_position
			# 阈值不能太小：8*ws=2 像素，等于要求精确重合，实测永远到不了。
			if to.length() <= 14.0:
				_escort_done = true
			else:
				t.global_position += to.normalized() * escort_speed * _world_scale() * delta
	# ---- 生存波次：清空当前波后刷下一波 ----
	if victory_mode == Victory.WAVES:
		if get_tree().get_nodes_in_group("enemies").is_empty() and _waves_spawned < waves_total:
			_waves_spawned += 1
			_spawn_wave()
	# ---- 定点防守：守护对象每帧检查血量（掉光由 _check_victory 判负） ----
	# 不需要额外推进，_check_victory 里读 hp 即可。

## 刷一波敌人（生存波次用）。复用既有生成路径，只是多刷几次。
func _spawn_wave() -> void:
	var n := 3 + _waves_spawned
	for i in n:
		_spawn_enemy()

## 美术第十一轮：按胜利条件生成对应的场景对象（§2.6）。
## 在 _build_level 之后调用，只建对象，不改战斗逻辑。
func _spawn_victory_objects() -> void:
	var center := Vector2(WORLD_W, WORLD_H) * 0.5
	var ws := _world_scale()
	match victory_mode:
		Victory.DEFEND:
			# 守护对象：放在战场中央偏上。
			# 不能正好放在玩家出生点 —— 会和玩家重合，玩家看不见它，
			# 也不知道自己在守什么（实机截图确认过）。
			# 战场是 960×360 的世界坐标，70 太小会被玩家整个挡住（实测差 17px）。
			# 拉到 160 才在屏幕上真正分开。
			_defend_target = _make_defend_post(center + Vector2(0, -160) * ws)
		Victory.ESCORT:
			# 护送对象：从玩家身边出发，走向战场另一端。
			# 【关键】起点必须在**视野内**（视口 320 宽，玩家在中心，能看到约 ±160）。
			# 一开始按 WORLD_W*0.28=269 放，直接落在屏幕外 —— 玩家看不到要护送谁。
			# 所以起点贴玩家左侧 60，终点放在战场右端，路上要穿过敌人。
			_escort_target = _make_escort_npc(center + Vector2(-60, 0) * ws)
			# 终点也要乘 ws —— 起点乘了、终点没乘，两者坐标系不一致。
			# 距离设成"要走一段但不用走满全图"：太近没有护送感，
			# 太远（走满 960）玩家会在路上被磨死。
			_escort_goal = center + Vector2(300, 0) * ws
		Victory.REACH:
			# 到达撤离：判定点放在**视野内但偏一侧**，玩家得主动跑过去。
			# 视口只有 320 宽，WORLD_W*0.3=288 直接出屏（实测看不见）。
			# 放到右侧 130 处：进画面、但离出生点有距离，逼玩家穿过敌群。
			_reach_point = center + Vector2(130, 0) * ws
			_make_reach_marker(_reach_point)
		Victory.RESOURCE:
			# 资源机制型：场上放几个机关核心，全打掉即胜
			_cores_total = 3
			for i in _cores_total:
				var ang := float(i) * TAU / float(_cores_total) + 0.4
				var at := center + Vector2(cos(ang), sin(ang)) * 120.0 * ws
				_make_core(at)
		Victory.WAVES:
			_waves_spawned = 1   # 第一波由正常刷怪流程负责，这里只记数

## 守护对象：一个会被敌人攻击的"据点"。用既有 mechanism 的补给造型做视觉，
## 但独立成轻量节点，避免把机关逻辑搅进来。
func _make_defend_post(at: Vector2) -> Node:
	var post := Node2D.new()
	post.name = "DefendPost"
	post.set_script(load("res://scripts/defend_post.gd"))
	post.set("max_hp", defend_hp)
	post.set("hp", defend_hp)
	post.set("target", player)
	post.set("world_scale", _world_scale())
	element_container.add_child(post)
	post.global_position = at
	return post

## 护送对象：一个朝终点移动的 NPC
func _make_escort_npc(at: Vector2) -> Node:
	var npc := Node2D.new()
	npc.name = "EscortNPC"
	npc.set_script(load("res://scripts/escort_npc.gd"))
	npc.set("target", player)
	element_container.add_child(npc)
	npc.global_position = at
	return npc

## 到达撤离：地面上的判定圈
func _make_reach_marker(at: Vector2) -> void:
	var mk := Node2D.new()
	mk.name = "ReachMarker"
	mk.set_script(load("res://scripts/reach_marker.gd"))
	mk.set("radius", reach_radius * _world_scale())
	element_container.add_child(mk)
	mk.global_position = at

## 机关核心：打掉才算赢的物件
func _make_core(at: Vector2) -> void:
	var core := Node2D.new()
	core.name = "Core"
	core.set_script(load("res://scripts/resource_core.gd"))
	core.set("world_scale", _world_scale())
	core.connect("destroyed", _on_core_destroyed)
	element_container.add_child(core)
	core.global_position = at

func _on_core_destroyed() -> void:
	_cores_destroyed += 1

func _check_victory() -> void:
	# 拾取段没有敌人、没有击杀目标：
	# 原来 kill_target=0 会让 "kills >= 0" 立刻成立 → 一进场就判定胜利，
	# 玩家连东西都没碰到。拾取段改成"拿走所有可拾取物后手动推进"，
	# 这里只负责在场上没有可拾取物时给个撤离提示，不做自动结算。
	if not _encounter.is_empty() and str(_encounter.get("segment_type", "combat")) == "pickup":
		return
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
		Victory.DEFEND:
			# 定点防守：守护对象活着就算守住了。
			# 设计书 §2.6「失败条件同样差异化」：守护对象被毁 = 直接失败。
			if _defend_target != null and is_instance_valid(_defend_target):
				if int(_defend_target.get("hp")) <= 0:
					_finish(false)      # 对象被毁 → 输
			else:
				_finish(false)          # 对象消失（被摧毁）也算输
		Victory.ESCORT:
			# 护送：对象走到终点即胜；对象死了则失败（§2.6 差异化失败条件）
			if _escort_target == null or not is_instance_valid(_escort_target):
				_finish(false)
			elif _escort_done:
				_finish(true)
		Victory.REACH:
			# 到达/撤离：玩家走进判定半径即胜
			if _reach_point != Vector2.ZERO:
				if player.global_position.distance_to(_reach_point) <= reach_radius * _world_scale():
					_finish(true)
		Victory.WAVES:
			# 生存波次：全部波次刷完 + 场上清空 = 撑过去了
			if _waves_spawned >= waves_total and get_tree().get_nodes_in_group("enemies").is_empty():
				_finish(true)
		Victory.TIMED_KILL:
			# 限时击杀：时间到还没杀够 = 失败；先杀够 = 胜
			if _kills >= kill_target:
				_finish(true)
			elif _elapsed >= time_target:
				_finish(false)
		Victory.RESOURCE:
			# 资源/机制型：破坏全部机关核心即胜
			if _cores_total > 0 and _cores_destroyed >= _cores_total:
				_finish(true)

func _spawn_enemy() -> void:
	# 遭遇模式：按遭遇模板的敌人类型与数量生成（M1-C）
	if not _encounter.is_empty():
		_spawn_enemy_from_encounter()
		return

	var e := ENEMY_SCENE.instantiate()
	# 敌人组合按关卡配置（§2.6），无配置时用默认混合
	var kinds: Array = _enemy_mix if not _enemy_mix.is_empty() else ["melee", "melee", "charger", "ranged"]
	e.set("kind", str(kinds[randi() % kinds.size()]))
	e.set("target", player)
	# 屏幕边缘生成
	var ang := randf() * TAU
	e.global_position = player.global_position + Vector2(cos(ang), sin(ang)) * (430.0 * _world_scale())
	enemy_container.add_child(e)
	_apply_honor_to_enemy(e)   # 美术第八轮：荣誉影响敌人

	# 击破目标模式：标记第一只为目标精英
	if victory_mode == Victory.TARGET and _target_enemy == null:
		e.set("max_hp", 10)
		e.set("hp", 10)
		e.set("guard_max", 20.0)
		e.set("locked_on", true)
		_target_enemy = e

## 遭遇模式生成：敌人类型/数量/数值全部来自遭遇模板（不再无限刷）。
## 队列空 → 不生成（胜利条件靠 kill_target 与敌人数相等，全灭即胜）。
## 敌人类型 id → 外观贴图类型（场景架构重构 §四）
## 占位图只有 4 套；以后加真图时扩展这里即可，不改 AI/战斗逻辑。
func _visual_type_for(type_id: String) -> String:
	# 美术第五轮：三种行为敌人有了自己的专属贴图（chars2/shield、bomber、healer），
	# 不再借用 thug / dog / ambusher —— 外观必须能读出 AI（盾兵要绕后、自爆兵要拉开、
	# 治疗兵要先杀），借用别人的贴图会直接误导玩家。
	match type_id:
		"dog", "ambusher_dog":
			return "dog"
		"bomber":
			return "bomber"       # 自爆兵：布帽护目镜 + 火药罐 + 引信
		"deserter", "bowman", "archer":
			return "ranged"
		"shield":
			return "shield"       # 盾兵：全覆式大盔 + 塔盾
		"thug", "bandit_heavy":
			return "thug"
		"healer":
			return "healer"       # 治疗兵：白头巾 + 药箱 + 绿十字
		_:
			return "bandit"

func _spawn_enemy_from_encounter() -> void:
	if _pending_enemies.is_empty():
		return
	var data = _pending_enemies.pop_front()
	if typeof(data) != TYPE_DICTIONARY:
		return
	var d: Dictionary = data

	var e := ENEMY_SCENE.instantiate()
	# 先 set 再 add_child：enemy.gd 的 _ready() 会按 kind 覆盖 hp/speed，故必须在入树前写数值
	e.set("kind", str(d.get("kind", "melee")))
	# 场景架构重构：外观类型由 encounters.json 的 type 决定，与行为 kind 解耦
	e.set("visual_type", _visual_type_for(str(d.get("type", "bandit"))))
	e.set("max_hp", maxi(1, int(d.get("hp", 3))))
	e.set("hp", maxi(1, int(d.get("hp", 3))))
	e.set("speed", float(d.get("speed", 74)))
	e.set("touch_damage", maxi(1, int(d.get("damage", 1))))
	e.set("guard_max", float(d.get("guard_max", 10)))
	e.set("target", player)

	# 出场：按黄金角螺旋铺开，避免同角度叠在一起（仍不依赖全局 randf，保持可复现）
	var ang := float(_spawned_encounter) * 2.39996323 + PI   # 黄金角 ≈ 137.5°
	var ring := 1.0 + float(_spawned_encounter % 3) * 0.18   # 半径分三档，避免同心圆重叠
	_spawned_encounter += 1
	e.global_position = player.global_position + Vector2(cos(ang), sin(ang)) * (400.0 * _world_scale()) * ring
	enemy_container.add_child(e)
	e.set("hp", maxi(1, int(d.get("hp", 3))))
	# 美术第八轮：荣誉影响敌人（设计书 §1.6）。必须在 add_child 之后调，
	# 因为 enemy._ready() 会先按 kind 写兜底数值，之后再乘系数才不会互相覆盖。
	_apply_honor_to_enemy(e)

## 美术第八轮：把当前荣誉档位应用到敌人（设计书 §1.6）。
## 低荣誉 → 更凶（移速/攻速/伤害），高荣誉 → 攻击性降低且部分可谈判。
func _apply_honor_to_enemy(e: Node) -> void:
	if e == null or not is_instance_valid(e):
		return
	if not e.has_method("apply_honor_scaling"):
		return
	var tier := "mid"
	if GameState.has_method("honor_tier"):
		tier = str(GameState.call("honor_tier"))
	e.call("apply_honor_scaling", tier)
	# 低荣誉额外加派：设计书说"通缉/围剿"，所以每波多来一个
	if tier == "low" and _pending_enemies.is_empty() and _honor_reinforced == false:
		_honor_reinforced = true
		_show_honor_notice("你的名声惊动了这一带——他们派了更多的人。")

## 荣誉相关的开场提示（玩家要能感知"世界怎么对待我"）
func _show_honor_notice(text: String) -> void:
	if _story != null and is_instance_valid(_story) and _story.has_method("show_memory"):
		_story.call("show_memory", [text], 2.4)

var _honor_reinforced := false

## 材料飘字：在敌人位置上方生成一个上浮淡出的 "+N"（pickup.gd）。
## 敌人可能正在 queue_free，所以位置要先取、取不到就退回玩家前方。
func _spawn_mat_popup(amount: int, enemy: Node) -> void:
	var ps := PICKUP_SCENE
	if ps == null:
		return
	var node := ps.instantiate()
	if node == null:
		return
	var at := player.global_position + Vector2(0, -14)
	if enemy != null and is_instance_valid(enemy) and enemy is Node2D:
		at = (enemy as Node2D).global_position + Vector2(0, -12)
	node.set("amount", amount)
	element_container.add_child(node)
	if node is Node2D:
		(node as Node2D).global_position = at

func on_enemy_killed(enemy: Node) -> void:
	_kills += 1
	GameState.record_kill()
	var mat := randi_range(1, 3)
	GameState.add_materials(mat)
	# 美术第六轮：材料入账的同时在敌人死亡处飘一个 "+N"。
	# 原来只加数字、屏幕上毫无反馈，玩家根本不知道自己掉了材料。
	_spawn_mat_popup(mat, enemy)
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
	# 招牌机制：先把"这一局的自己"记成尸体，再结算。
	# 必须在 _finish 之前 —— _finish 会写死亡结算、清空 run 状态。
	_record_corpse_on_death()
	_finish(false)

func _finish(success: bool) -> void:
	if _finished:
		return
	_finished = true
	# 设计书 §2.6「失败条件同样差异化」——但差异化前提是玩家能分辨输赢。
	# 原来这里不记 success，失败和胜利的结算面板长得一模一样。
	_won = success
	_in_combat = false
	_set_pause_enabled(false)   # 结算期间禁用 ESC 暂停，避免压住结算面板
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
		Victory.DEFEND: mode_name = "守住据点"
		Victory.ESCORT: mode_name = "护送抵达"
		Victory.REACH: mode_name = "撤离"
		Victory.WAVES: mode_name = "撑过 %d 波" % waves_total
		Victory.TIMED_KILL: mode_name = "%.0f 秒内击杀 %d 个" % [time_target, kill_target]
		Victory.RESOURCE: mode_name = "破坏全部机关核心"

	if success:
		if _encounter.is_empty():
			result_text.text = "关卡完成！\n目标：%s\n击杀 %d | 材料 %d\n用时 %.1f 秒\n\n[E] 返回据点" % [
				mode_name, _kills, GameState.materials, _elapsed]
		elif _stealthed:
			# 潜行：没有击杀，也没有战场战利品 —— 结算要如实反映
			# （设计书：荣誉不变，但错过线索。既然没清场，东西自然也没拿到）
			result_text.text = "你绕过去了。\n未交战 · 未拾取\n击杀 0 | 材料 %d\n\n[E] 继续前进" % [
				GameState.materials]
		else:
			# 遭遇模式：胜利后继续走下一片段
			result_text.text = "遭遇清除！\n目标：%s\n击杀 %d | 材料 %d\n用时 %.1f 秒\n\n[E] 继续前进" % [
				mode_name, _kills, GameState.materials, _elapsed]
	else:
		# 设计书 §2.6 第 4 条：「失败条件同样差异化 —— 不只血空了就失败」。
		# 既然失败原因不同，文案也必须不同，否则玩家不知道自己做错了什么。
		result_text.text = "%s\n目标：%s\n击杀 %d | 材料保留 %d\n\n[E] 返回据点" % [
			_failure_reason(), mode_name, _kills, GameState.materials]

## 按胜利条件给出对应的失败原因（§2.6 差异化失败条件）
func _failure_reason() -> String:
	match victory_mode:
		Victory.DEFEND:
			return "据点失守了。"
		Victory.ESCORT:
			return "没能把他送到。"
		Victory.TIMED_KILL:
			return "时间到了，人还没清完。"
		Victory.REACH:
			return "没能走到撤离点。"
		Victory.WAVES:
			return "没撑过这一波。"
		Victory.RESOURCE:
			return "机关还在运转。"
	return "你被击倒了……"

func _unhandled_input(event: InputEvent) -> void:
	if _finished:
		if event is InputEventKey and event.pressed and event.keycode == KEY_E:
			# 死亡时：死亡面板已显示则交给它处理（它的 E 会回营地）
			if _death_panel != null and _death_panel.visible:
				return
			if not _encounter.is_empty():
				# 骨架改造：自由探索结构下，一场就是"去一个地方做一件事"。
				# 打赢 → 结算世界状态（这地方清剿了，其他没去的地方继续变坏）→ 回据点。
				var aid := str(_encounter.get("area_id", ""))
				SceneRouter.finish_area(aid, "cleared" if _won else "left")
			else:
				SceneRouter.goto_town()
		return
	# 战斗中按 E 与机关交互
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		# 拾取段：按 E 直接推进到下一段（不用打完什么，捡完就走）
		if not _encounter.is_empty() and str(_encounter.get("segment_type", "combat")) == "pickup":
			# 拾取段走完 = 这一趟做完了（废墟/已清剿的地方只有拾取）
			var aid2 := str(_encounter.get("area_id", ""))
			SceneRouter.finish_area(aid2, "cleared")
			return
		_try_interact()

func _try_interact() -> void:
	# 美术第八轮：先看有没有职业解法可用（优先级高于普通交互）。
	# 设计书要求每个职业有专属解法，所以按 E 时先问"你的老本行能不能用"。
	if _try_profession_solution():
		return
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

## 职业专属解法的统一入口。返回 true = 已处理（不再走普通交互）。
func _try_profession_solution() -> bool:
	if _solutions == null or not is_instance_valid(_solutions):
		return false
	# ---- 守夜人：喝止最近的低阶敌人 ----
	var near_enemy := _nearest_enemy(64.0)
	if near_enemy != null and bool(_solutions.call("can_intimidate", near_enemy)):
		_solutions.call("mark_used", "intimidate")
		var e := near_enemy
		# 敌人被吓退：直接移除并计入击杀（玩家省了一场缠斗）
		_kills += 1
		GameState.record_kill()
		if _juice != null:
			_juice.debris(e.global_position)
		e.queue_free()
		_show_honor_notice("你把旧徽章亮了一下。他退了。")
		return true
	# ---- 医者：救治低血敌人变盟友 ----
	if near_enemy != null and bool(_solutions.call("can_recruit", near_enemy)):
		_solutions.call("mark_used", "recruit")
		var e2 := near_enemy
		# 变盟友：不再攻击玩家，改为跟随玩家（简化：直接离场，等于少一个敌人）
		_kills += 1
		GameState.record_kill()
		_show_honor_notice("你替他止了血。他点点头，走了。")
		e2.queue_free()
		return true
	# ---- 拾荒者：拆解最近的机关 ----
	for m in get_tree().get_nodes_in_group("interactables"):
		if not is_instance_valid(m):
			continue
		if player.global_position.distance_to((m as Node2D).global_position) > 56.0:
			continue
		if m.get("kind") == null:
			continue
		if bool(_solutions.call("can_disassemble", m)):
			_solutions.call("mark_used", "shortcut")
			# 直接调用机关自己的 interact 开门（复用既有逻辑，不另造一套状态）
			var kind := int(m.get("kind"))
			if m.has_method("interact"):
				m.call("interact", player)
			# 周期闸：顺手锁成常开，等于"抄了近路"
			if kind == 5:      # mechanism.gd Kind.HEX_SWITCH
				m.set("_auto", false)
				m.set("opened", true)
			_show_honor_notice("你摸了摸接缝。这种锁你小时候拆过一百个。")
			return true
	return false

## 找最近的敌人（用于喝止/救治这类需要目标距离的解法）
func _nearest_enemy(max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_d := max_dist
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		var d: float = player.global_position.distance_to((e as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = e
	return best

func _refresh_hud() -> void:
	var objective := ""
	# 拾取段：显示可离开提示（没有击杀目标）
	if not _encounter.is_empty() and str(_encounter.get("segment_type", "combat")) == "pickup":
		objective = "拾取物资 — 按 [E] 继续前进"
	else:
		match victory_mode:
			Victory.TIME:
				objective = "目标：撑过 %.0f 秒（剩余 %.0f）" % [time_target, maxf(0.0, time_target - _elapsed)]
			Victory.KILL:
				objective = "目标：击杀 %d 个（%d/%d）" % [kill_target, _kills, kill_target]
			Victory.TARGET:
				objective = "目标：击破标记的精英（%s）" % ("存活" if _target_enemy != null else "已击破")
			Victory.DEFEND:
				# 设计书 §4.2「资源可视化」：守护对象的血量必须随时可见
				var dhp := 0
				if _defend_target != null and is_instance_valid(_defend_target):
					dhp = int(_defend_target.get("hp"))
				objective = "目标：守住它（%d/%d）" % [dhp, defend_hp]
			Victory.ESCORT:
				objective = "目标：护送他抵达（%s）" % ("已抵达" if _escort_done else "路上")
			Victory.REACH:
				objective = "目标：抵达撤离点"
			Victory.WAVES:
				objective = "目标：撑过 %d 波（第 %d 波）" % [waves_total, mini(_waves_spawned, waves_total)]
			Victory.TIMED_KILL:
				objective = "目标：%.0f 秒内击杀 %d 个（%d/%d，剩余 %.0f 秒）" % [
					time_target, kill_target, _kills, kill_target,
					maxf(0.0, time_target - _elapsed)]
			Victory.RESOURCE:
				objective = "目标：破坏机关核心（%d/%d）" % [_cores_destroyed, _cores_total]

	var stamina := 0.0
	if player != null and "stamina" in player:
		stamina = player.stamina
	var hp := 0
	if player != null and "hp" in player:
		hp = player.hp

	if hud_label:
		var lv_name := str(level_config.get("name", ""))
		var prefix := ("%s  " % lv_name) if lv_name != "" else ""
		# 文字部分只留击杀；血量用上方心形图标，体力用下方体力条（新增）。
		# 文案收短（原「击杀 0  剩余敌人 8」在 7px 字号下要占 ~90px，是 HUD 过宽的主因）
		hud_label.text = "%s击杀 %d · 剩 %d" % [prefix, _kills, maxi(0, kill_target - _kills)]
		_update_hearts(hp)
		_update_stamina_bar(stamina, hp)
	if objective_label:
		objective_label.text = objective

## 心形血条（用 PNG 图标，不依赖字体字形）。
## font_util 的微软雅黑不支持 ♥/❤，所以自己画 8×7 像素心。
## 满心 heart_full.png、空心 heart_empty.png，放在 HUD 面板里横向排列。
const MAX_HP_DISPLAY := 6
var _hearts: Array = []          # Array[TextureRect]
var _hearts_root: HBoxContainer = null

func _ensure_hearts() -> void:
	if _hearts_root != null and is_instance_valid(_hearts_root):
		return
	var vb := get_node_or_null("UILayer/BattleHUD/VBox")
	if vb == null:
		return
	_hearts_root = HBoxContainer.new()
	_hearts_root.name = "Hearts"
	_hearts_root.add_theme_constant_override("separation", 1)
	# 插到 VBox 最前面（血量在信息行上面）
	vb.add_child(_hearts_root)
	vb.move_child(_hearts_root, 0)
	for i in MAX_HP_DISPLAY:
		var t := TextureRect.new()
		t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# 心是 8×7，放大 2 倍 = 16×14。宽高比必须写对，
		# 否则 HBox 的纵向拉伸会把它压扁/拉长。
		# 美术第五轮：16→12。6 颗心×16px + 5px 间隙 = 101px，把左上 HUD 撑到 126 逻辑像素，
		# 压住了左上角的敌人和地图元素。12px 仍然清晰可辨，整行降到 77px。
		t.custom_minimum_size = Vector2(12, 12)
		t.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_hearts_root.add_child(t)
		_hearts.append(t)

## 按当前血量刷新心形：前 hp 个满心，其余空心
func _update_hearts(hp: int) -> void:
	_ensure_hearts()
	if _hearts.is_empty():
		return
	var full_tex := load("res://assets/sprites/ui/heart_full.png") as Texture2D
	var empty_tex := load("res://assets/sprites/ui/heart_empty.png") as Texture2D
	var crit := hp <= 2           # 血量危险时心变暗红
	for i in _hearts.size():
		var t := _hearts[i] as TextureRect
		if t == null:
			continue
		var is_full := i < hp
		t.texture = full_tex if is_full else empty_tex
		t.modulate = Color(1, 1, 1, 1) if not crit or not is_full else Color(1.0, 0.45, 0.45, 1.0)

# ---------------- 体力条（UI/UX 新增，纯表现，不改任何体力数值） ----------------
## 在 BattleHUD/VBox 里「心形行」和「信息行」之间插一条像素风体力条：
##   ████████░░░░  100/100
## 低体力（≤25%）变红并轻微呼吸闪烁，提醒玩家别硬拼/退开回体力。
const STAMINA_BAR_W := 48.0
const STAMINA_BAR_H := 5
const STAMINA_LOW_RATIO := 0.25
const COL_STAMINA_FILL := Color(0.4, 0.988, 0.945, 1.0)   # #66fcf1 与项目青色高亮一致
const COL_STAMINA_LOW := Color(1.0, 0.35, 0.37, 1.0)      # 低体力红
const COL_STAMINA_BG := Color(0.08, 0.10, 0.13, 0.92)
const COL_STAMINA_BORDER := Color(0.30, 0.35, 0.42, 1.0)

var _stamina_root: HBoxContainer = null
var _stamina_pixels: Array = []   # Array[ColorRect]：8 段像素块
var _stamina_label: Label = null
var _stamina_shown := 100.0       # 显示用的平滑值（只影响观感，不回写玩家体力）

func _ensure_stamina_bar() -> void:
	if _stamina_root != null and is_instance_valid(_stamina_root):
		return
	var vb := get_node_or_null("UILayer/BattleHUD/VBox")
	if vb == null:
		return
	_stamina_root = HBoxContainer.new()
	_stamina_root.name = "StaminaRow"
	_stamina_root.add_theme_constant_override("separation", 1)
	_stamina_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_stamina_root)
	# 顺序：心形行(0) → 体力条(1) → 信息行(2)...（保证插在心形下面）
	vb.move_child(_stamina_root, mini(1, vb.get_child_count() - 1))
	# 8 段像素块，每段 8×5，间隙 0（用 segment 内部 padding 模拟格缝）
	for i in 8:
		var seg := ColorRect.new()
		seg.name = "Seg%d" % i
		seg.custom_minimum_size = Vector2(STAMINA_BAR_W / 8.0, STAMINA_BAR_H)
		seg.color = COL_STAMINA_FILL
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stamina_root.add_child(seg)
		_stamina_pixels.append(seg)
	_stamina_label = Label.new()
	_stamina_label.name = "StaminaLabel"
	_stamina_label.text = "100/100"
	_stamina_label.add_theme_font_override("font", FontUtil.get_font())
	_stamina_label.add_theme_font_size_override("font_size", 7)
	_stamina_label.add_theme_color_override("font_color", COL_STAMINA_FILL)
	_stamina_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamina_root.add_child(_stamina_label)

## 每帧由 _refresh_hud 调用：平滑跟随玩家真实体力（仅显示层平滑）。
func _update_stamina_bar(stamina: float, hp: int) -> void:
	_ensure_stamina_bar()
	if _stamina_root == null:
		return
	var max_s := 100.0
	if player != null and "MAX_STAMINA" in player:
		max_s = float(player.MAX_STAMINA)
	var ratio := clampf(stamina / maxf(1.0, max_s), 0.0, 1.0)
	# 显示平滑：下降快（立刻反应消耗），回升缓（不跳变）
	if ratio < _stamina_shown / maxf(1.0, max_s):
		_stamina_shown = stamina
	else:
		_stamina_shown = lerpf(_stamina_shown, stamina, 0.25)
	var shown_ratio := clampf(_stamina_shown / maxf(1.0, max_s), 0.0, 1.0)
	var low := ratio <= STAMINA_LOW_RATIO
	# 低体力呼吸闪烁：基于时间，不依赖帧率
	var pulse := 0.72 + 0.28 * absf(sin(Time.get_ticks_msec() * 0.006))
	for i in _stamina_pixels.size():
		var seg := _stamina_pixels[i] as ColorRect
		if seg == null:
			continue
		# 每段覆盖显示值的 1/8；半格亮起表示「差一点满」
		var fill := clampf(shown_ratio * float(_stamina_pixels.size()) - float(i), 0.0, 1.0)
		seg.color = COL_STAMINA_LOW if low else COL_STAMINA_FILL
		seg.color.a = 1.0 if fill > 0.5 else (0.35 if fill > 0.0 else 0.16)
		if low:
			seg.color.a *= pulse
	if _stamina_label != null:
		_stamina_label.text = "%d/%d" % [int(round(_stamina_shown)), int(round(max_s))]
		_stamina_label.add_theme_color_override("font_color", COL_STAMINA_LOW if low else COL_STAMINA_FILL)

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
