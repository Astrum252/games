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
const FontUtil := preload("res://scripts/font_util.gd")
const WaveBanner := preload("res://scripts/wave_banner.gd")
const BoonData := preload("res://scripts/boon_data.gd")
const SettingsPanelScript := preload("res://scripts/settings_panel.gd")
const BOON_PANEL_SCRIPT := preload("res://scripts/boon_panel.gd")
const Challenge := preload("res://scripts/challenge.gd")
const EncounterSolution := preload("res://scripts/encounter_solution.gd")
const ProfessionSolution := preload("res://scripts/profession_solution.gd")
const CHOICE_PANEL_SCENE := preload("res://scenes/choice_panel.tscn")

# ---- M1-D：背包面板 / 死亡结算面板（只被 _ready() 里的挂载助手使用）----
const BAG_PANEL_SCENE := preload("res://scenes/bag_panel.tscn")
const DEATH_PANEL_SCENE := preload("res://scenes/death_panel.tscn")
const VICTORY_PANEL_SCENE := preload("res://scenes/victory_panel.tscn")
const CAMP_SCENE := "res://scenes/camp.tscn"

# ---- 胜利条件（§2.6）----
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
# ---- 合并轮：§2.6 六种新胜利条件所需字段 ----
@export var reach_radius := 26.0             # REACH：判定半径（世界坐标）
@export var waves_total := 3                 # WAVES：波次总数
var _defend_target: Node = null              # DEFEND：守护对象
var _escort_target: Node = null              # ESCORT：护送对象
var _escort_done := false                    # ESCORT：是否已抵达
var _reach_point := Vector2.ZERO             # REACH：目标点
var _waves_spawned := 0                      # WAVES：已刷波数
var _cores_total := 0                        # RESOURCE：机关核心总数
var _cores_destroyed := 0                    # RESOURCE：已破坏数
var _escort_goal := Vector2.ZERO             # ESCORT：终点
@export var defend_hp := 12                  # DEFEND：守护对象血量
@export var time_target := 40.0
@export var kill_target := 12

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
var _in_combat := true

# ---- 打击感（设计书 §4.2）----
const Juice := preload("res://scripts/juice.gd")
## 武器数据（RefCounted，全部是 static 方法）。battle.gd 里原来没有引用它，
## 拾取段要随机掷武器才需要，用 preload 拿静态接口（weapon_data.gd 没有 class_name）。
const WeaponData := preload("res://scripts/weapon_data.gd")
var _juice: Juice = null

# ---- 遭遇模式（M1-C：地点片段生成的遭遇；为空时走 levels.json 旧逻辑）----
var _encounter: Dictionary = {}          # 非空 = 本次战斗由遭遇模板驱动
var _pending_enemies: Array = []         # 待生成敌人队列（按遭遇模板，生成完不再刷）
var _spawned_encounter := 0              # 已生成数量（决定出场角度，保证可复现）
var _layout_rng := RandomNumberGenerator.new()  # 场地布置专用 RNG（由 layout_seed 决定）

# ---- M1-D：UI 挂载（成员集中声明）----
@onready var ui_layer: CanvasLayer = $UILayer
var _death_panel: Control = null         # 死亡结算面板（_ready 里挂）
var _victory_panel: Control = null       # 胜利结算面板（与死亡面板同一套视觉）
var _boon_panel: Control = null          # 祝福三选一面板（遭遇胜利后）
var _minimap: CanvasLayer = null         # 右上角小地图
var _route_panel: CanvasLayer = null     # 按 M 打开的路线预览
var _encounter_npc: Node2D = null        # 本段路边的中立遭遇 NPC（有就摆一个）
# ---- 合并轮：一关多解（§2.2.1）与职业解法（§2.4.1）----
var _approach_panel: Node = null         # 打法选择面板
var _approach_chosen := ""               # 玩家选了什么（结算文案用）
var _stealthed := false                  # 本场是否潜行通过
var _solutions: RefCounted = null        # 职业专属解法管理器
var _left_by_choice := false             # 玩家选了"离开/谈判"，需要跳过战斗直接结算
var _wave_groups: Array = []             # 分波敌人：Array[Array[Dictionary]]（按 batch 分组）
var _wave_index := 0                     # 当前波次（0 起）
var _wave_banner: Control = null         # 屏幕上方波次/连杀横幅（_mount_wave_banner 挂）
var _streak := 0                         # 本场连续击杀（受伤清零）
var _streak_t := 0.0                     # 连杀提示剩余时间
var _elite_kills := 0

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
	# 震屏分级：格挡/完美格挡/受伤/处决 的表现都由 player 的信号驱动
	if player.has_signal("blocked_hit"):
		player.connect("blocked_hit", Callable(self, "_on_player_blocked"))
	if player.has_signal("executed"):
		player.connect("executed", Callable(self, "_on_player_executed"))
	if player.has_signal("perfect_counter"):
		player.connect("perfect_counter", Callable(self, "_on_player_perfect_counter"))
	player.stats_changed.connect(_on_player_hurt_shake)
	result_panel.hide()
	if _victory_panel != null:
		_victory_panel.call("dismiss")
	_style_hud_fonts()
	_mount_wave_banner()
	_spawn_enemy()
	_kickoff_waves()
	_refresh_hud()
	# ---- M1-D：闭合 A/B 线留下的两个集成缺口（只动 _ready，其它函数不碰逻辑）----
	_record_area_progress() # 记录本局地点（死亡结算「走到了 X」/ 营地「最远到达」）
	_mount_bag_panel()      # 缺口 1：背包面板挂到战斗场景（它自己监听 Tab/I/Esc）
	_mount_death_panel()    # 缺口 2：死亡结算面板 + 死亡时弹面板（回营地）
	_mount_victory_panel()  # 胜利结算面板（与死亡面板同一套视觉语言）
	_mount_boon_panel()     # 祝福三选一（肉鸽局内 build）
	_mount_minimap()        # 右上角小地图：玩家知道自己走到哪
	_mount_route_panel()    # 按 M 全屏路线预览
	_mount_story()          # 剧情：战斗台词 / 扎营回忆 / 路边遭遇
	_spawn_encounter_npc()  # 路边遭遇 NPC 必须在 _mount_story 之后摆（它依赖 _story 已存在）
	_apply_challenge()      # 合并轮：挑战变体（§3.4）
	_apply_honor_to_enemies()  # 合并轮：荣誉影响敌人（§1.6）
	_mount_profession_solutions()  # 合并轮：职业专属解法（§2.4.1）
	_spawn_victory_objects()   # 合并轮：§2.6 新胜利条件的场景对象
	_maybe_ask_approach()   # 合并轮：一关多解（§2.2.1）
	_enter_combat_mode()    # 进场即战斗态：隐藏非危险元素的文字标签（画面才干净）
	_mount_settings_panel() # 设置面板（Esc）：音量/静音/全屏
	_mount_ambient()        # 环境音（低频脉动/风）

## 环境音（battle_amb）：节点随场景释放自动停
# ==================================================================
# 合并轮：一关多解（设计书 §2.2.1）
# 设计书原文：「战斗不是进入地点的必然结果，玩家可以进去探索、对话、交易，
# 只在需要时开打；是否战斗由玩家决定（可选择绕开、谈判、或动手），但代价不同」。
#
# 所以战斗一开始先停下来问一句"怎么打这一场"，五条路各有代价：
#   绕后潜行（荣誉不变，但错过线索）/ 利用机关（省力，但毁证据）/
#   直接离开（地点恶化，后续要付更大代价）/ 说服谈判（荣誉+8，需前置条件）/
#   正面清剿（默认，得到战利品，NPC 畏惧）
# ==================================================================
## 自动化测试开关：headless 跑测试时没有人能点面板，
## 弹出来会暂停场景树导致敌人永远不刷（verify_pacing 就是这么挂的）。
## 所以无头模式下直接按"正面清剿"走，不弹面板。
func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"

func _maybe_ask_approach() -> void:
	if _encounter.is_empty():
		return                     # 老关卡路径（levels.json）不做选择，保持向后兼容
	if _is_headless():
		_approach_chosen = "assault"
		return                     # 测试环境：不弹面板，直接开打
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
	# 职业解法作为附加选项并入（§2.4.1 四种解法）。
	# 选择面板最多 4 项（硬约束），所以职业解法优先占一个位，
	# 去掉"正面清剿"—— 它是默认路径（不打字直接开打），
	# 不需要玩家主动选，留着会把"直接离开"这种更重要的选项挤掉。
	var prof_extra := _profession_approach_option()
	if not prof_extra.is_empty():
		opts.insert(0, prof_extra)
		for i in range(opts.size() - 1, -1, -1):
			if str((opts[i] as Dictionary).get("id", "")) == "assault":
				opts.remove_at(i)
				break
	if opts.size() > 4:
		opts = opts.slice(0, 4)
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
	# 【坑】unique_solution 返回的是 bool（"这个职业有没有这类解法"），
	# 不是解法名。原来当字符串用，导致每个职业都拿到空串、选项永远不出现。
	var kinds: Array = ["intimidate", "shortcut", "recruit", "weakness", "heal"]
	var hit: String = ""
	for k in kinds:
		if bool(prof.call("unique_solution", pid, str(k))):
			hit = str(k)
			break
	if hit == "":
		return {}
	var label: Dictionary = {
		"intimidate": "亮出旧身份，喝止他们",
		"shortcut": "认出这里的路，绕过去",
		"recruit": "救下他们的人，换一条路",
		"weakness": "看出他们的弱点",
		"heal": "先治伤，再说话",
	}.get(hit, "用你的本事")
	return {
		"id": "profession",
		"name": "你的本事",
		"text": "你的本事　—　%s" % str(label),
		"solution_id": "profession",
	}

func _ensure_approach_panel() -> Node:
	if _approach_panel != null and is_instance_valid(_approach_panel):
		return _approach_panel
	if not ResourceLoader.exists("res://scenes/choice_panel.tscn"):
		return null
	var ps := load("res://scenes/choice_panel.tscn") as PackedScene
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

func _on_approach_chosen(_index: int, choice: Dictionary) -> void:
	var sid := str(choice.get("solution_id", choice.get("id", "assault")))
	_approach_chosen = sid
	var area := _current_area_id()
	var feedback := ""
	if sid == "profession":
		# profession_solution 没有 use_for_current；用 mark_used + hint_for。
		if _solutions != null and is_instance_valid(_solutions):
			var kind: String = ""
			for k in ["intimidate", "shortcut", "recruit", "weakness", "heal"]:
				if bool(_solutions.call("can_use", str(k))):
					kind = str(k)
					break
			if kind != "":
				_solutions.call("mark_used", kind)
				feedback = str(_solutions.call("hint_for", kind))
		sid = "profession"
	else:
		feedback = EncounterSolution.apply(sid, GameState, area)
	# 按选择改变本场的实际走向
	match sid:
		"stealth":
			# 绕后潜行：敌人减半，但错过线索
			_stealthed = true
			_thin_enemies(0.5)
		"mechanism":
			# 利用机关：直接摧毁一部分敌人
			_thin_enemies(0.6)
		"leave":
			# 直接离开：不打，立刻结束这一段
			_finish_leave()
			return
		"negotiate":
			# 谈判：敌人变成中立，不打
			_neutralize_all()
			_finish_leave()
			return
		_:
			pass
	if feedback != "":
		_show_approach_feedback(feedback)

## 减少场上敌人（潜行/机关用）。ratio 是保留比例。
func _thin_enemies(ratio: float) -> void:
	var list: Array = []
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e):
			list.append(e)
	var keep := maxi(1, int(ceil(float(list.size()) * ratio)))
	for i in range(keep, list.size()):
		if is_instance_valid(list[i]):
			list[i].queue_free()
	# 胜利目标跟着调整，否则"杀光"永远达不成
	kill_target = maxi(1, mini(kill_target, keep))

## 谈判成功：敌人全部变中立（不再攻击、不可被攻击）
func _neutralize_all() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		e.remove_from_group("enemies")
		e.add_to_group("neutralized")
		if e.has_method("set_neutral"):
			e.call("set_neutral")
		else:
			e.set_process(false)
			e.set_physics_process(false)

func _finish_leave() -> void:
	_left_by_choice = true
	# 让场上敌人停下来，别在结算动画期间继续打玩家
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e):
			e.set_physics_process(false)
			e.set_process(false)
	_show_approach_feedback("你转身走了。没人拦你。" if _approach_chosen == "leave" else "你说服了他们。刀没出鞘。")
	await get_tree().create_timer(1.6).timeout
	if is_inside_tree() and not _finished:
		_finish(true)

func _show_approach_feedback(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70, 1.0))
	lbl.position = Vector2(20, 28)
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	layer.add_child(lbl)
	var t := create_tween()
	t.tween_interval(2.2)
	t.tween_property(lbl, "modulate:a", 0.0, 0.5)
	t.tween_callback(layer.queue_free)

func _mount_profession_solutions() -> void:
	_solutions = ProfessionSolution.new()
	if _solutions == null:
		return
	_solutions.call("reset_run", str(GameState.profession_id))

## 合并轮：挑战变体（设计书 §3.4）。
## 设计书说变体「成本极低（改规则参数）」，所以这里只读一次倍率，
## 应用到场上的敌人与玩家身上。不改任何战斗逻辑。
## 变体是**可选**的（设计书：不做强制），GameState.challenge_id 为空时什么都不做。
func _apply_challenge() -> void:
	var cid := str(GameState.challenge_id)
	if cid == "" or cid == "none":
		return
	var tmult := float(Challenge.effect(cid, "time_mult", 1.0))
	if tmult != 1.0:
		time_target = maxf(5.0, time_target * tmult)
	var hp_mult := float(Challenge.effect(cid, "enemy_hp_mult", 1.0))
	var dmg_mult := float(Challenge.effect(cid, "enemy_damage_mult", 1.0))
	var spd_mult := float(Challenge.effect(cid, "enemy_speed_mult", 1.0))
	if hp_mult != 1.0 or dmg_mult != 1.0 or spd_mult != 1.0:
		for e in get_tree().get_nodes_in_group("enemies"):
			if not is_instance_valid(e):
				continue
			var mhp := maxi(1, int(float(e.get("max_hp")) * hp_mult))
			e.set("max_hp", mhp)
			e.set("hp", mhp)
			e.set("touch_damage", maxi(1, int(round(float(e.get("touch_damage")) * dmg_mult))))
			e.set("speed", float(e.get("speed")) * spd_mult)
	if Challenge.flag(cid, "no_supply"):
		for m in get_tree().get_nodes_in_group("interactables"):
			if is_instance_valid(m) and str(m.name).begins_with("Supply"):
				m.queue_free()
	if player != null and player.has_method("apply_challenge"):
		player.call("apply_challenge", cid)

## 合并轮：荣誉影响敌人（§1.6）。和挑战变体分开：变体是玩家自选，
## 荣誉是行为累积的结果。两者叠加（低荣誉 + 强敌变体 = 最难）。
func _apply_honor_to_enemies() -> void:
	var gs := GameState
	if gs == null or not gs.has_method("honor_tier"):
		return
	var tier := str(gs.call("honor_tier"))
	if tier == "mid":
		return
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e.has_method("apply_honor_scaling"):
			e.call("apply_honor_scaling", tier)

func _mount_ambient() -> void:
	var script := load("res://scripts/ambient.gd")
	if script == null:
		return
	var amb: Node = (script as GDScript).new()
	if amb == null:
		return
	amb.set("_track", "battle")
	amb.name = "Ambient"
	add_child(amb)

## 设置面板（2026-12-15）：Esc 打开；只在场景里挂一个实例
func _mount_settings_panel() -> void:
	var existing := get_tree().get_first_node_in_group("settings_panel")
	if existing != null and is_instance_valid(existing):
		return
	var sp: CanvasLayer = SettingsPanelScript.new() as CanvasLayer
	if sp == null:
		return
	sp.name = "SettingsPanel"
	add_child(sp)

## 进入战斗态：把场景元素的标签关掉（陷阱等危险元素除外）。
## 原来只写了 set_combat(false)（战斗结束时恢复），从没调用过 true，
## 导致所有元素标签全程显示，在 320×180 下比元素本体还醒目。
func _enter_combat_mode() -> void:
	_in_combat = true
	for el in element_container.get_children():
		if el.has_method("set_combat"):
			el.call("set_combat", true)

## 波次/连杀横幅（纯展示的 CanvasLayer 子节点，自绘）。伤害数字/连杀/波次全用 FontUtil。
## 它自己每帧重绘并读取 battle 的 _wave_index/_streak/_streak_t 等状态（不反向调用）。
func _mount_wave_banner() -> void:
	if _wave_banner != null and is_instance_valid(_wave_banner):
		return
	var layer := CanvasLayer.new()
	layer.name = "WaveBannerLayer"
	layer.layer = 9
	add_child(layer)
	var b: Control = (WaveBanner as GDScript).new() as Control
	b.name = "WaveBanner"
	b.host = self
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(b)
	_wave_banner = b

## 把敌人按 batch 分组（没有 batch 字段的旧遭遇全部归为第 1 组）
func _build_wave_groups() -> void:
	_wave_groups.clear()
	_wave_index = 0
	var last_batch := -1
	for e in _pending_enemies:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = e
		var b := int(d.get("batch", 0))
		if b != last_batch:
			_wave_groups.append([])
			last_batch = b
		(_wave_groups[_wave_groups.size() - 1] as Array).append(d)

## 当前波次是否已经清空（所有已生成的本波敌人都死了）
func _wave_cleared() -> bool:
	if _wave_index >= _wave_groups.size():
		return true
	for c in enemy_container.get_children():
		if c != null and is_instance_valid(c) and c.is_in_group("enemies"):
			return false
	return true

## 放下一波：把该组敌人放进 _pending_enemies（由 _spawn_enemy 按 SPAWN_INTERVAL 逐个吐出）
func _start_wave(idx: int) -> void:
	if idx < 0 or idx >= _wave_groups.size():
		return
	_wave_index = idx
	_pending_enemies.clear()
	for e in (_wave_groups[idx] as Array):
		_pending_enemies.append(e)
	_spawn_timer = 0.0
	# 给横幅一个触发脉冲
	_wave_pulse = 2.2

## 开场：如果有多波，开局只放第 0 波；否则保持旧行为（全部敌人进队列一次刷出）。
## 注意 _ready 里已调用过 _spawn_enemy() 一次，所以这里把 _pending_enemies 换成「第 0 组去掉已出场那个」。
func _kickoff_waves() -> void:
	if _wave_groups.size() <= 1:
		return
	var g0: Array = _wave_groups[0]
	var remaining: Array = []
	for i in range(1, g0.size()):
		remaining.append(g0[i])
	_pending_enemies = remaining
	_spawn_timer = SPAWN_INTERVAL
	var elites := 0
	for e in g0:
		if bool((e as Dictionary).get("elite", false)):
			elites += 1
	_banner_hint = "第 1 波 · %d 人%s" % [g0.size(), " · 精英 1" if elites > 0 else ""]
	_banner_hint_t = 2.4

var _wave_pulse := 0.0
var _banner_hint := ""
var _banner_hint_t := 0.0
func _show_banner(text: String, secs: float = 1.8) -> void:
	_banner_hint = text
	_banner_hint_t = secs

func _on_streak_kill(elite: bool) -> void:
	_streak += 1
	_streak_t = 2.4
	if "kill_streak" in player:
		player.set("kill_streak", _streak)
	if "best_kill_streak" in player and _streak > int(player.get("best_kill_streak")):
		player.set("best_kill_streak", _streak)
	if elite:
		_elite_kills += 1

func _on_player_hurt_streak() -> void:
	if _streak > 0:
		_streak = 0
		if "kill_streak" in player:
			player.set("kill_streak", 0)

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

## 路边遭遇 NPC（task-16 预留的 spawn_encounter_npc 现在真正接线）：
## 只在「遭遇模式」里摆，且只给部分片段（约三分之一，按 layout_seed 确定性决定，
## 同 seed 同布置）。中立：不攻击、不可攻击、不进 enemies 组；玩家靠近按 E 搭话。
## 配额由 StoryTrigger 自己管（每局最多 2 次），所以不会满地图都是人。
func _spawn_encounter_npc() -> void:
	if _story == null or _encounter.is_empty():
		return
	if not _story.has_method("spawn_encounter_npc"):
		return
	var stype := str(_encounter.get("segment_type", "combat"))
	var area := _current_area_id()
	if area == "":
		return
	# 确定性抽样：用 layout_seed（没有就用 run_seed）决定这一段有没有人
	var seed_val := int(_encounter.get("layout_seed", 0))
	if seed_val == 0:
		var rd := GameState.get_run_data()
		if not rd.is_empty():
			seed_val = int(rd.get("run_seed", 0))
	var h := absi(seed_val * 31 + int(_encounter.get("segment_index", 0)) * 17 + area.hash() % 997)
	# 战斗段：约 1/3 概率；拾取段：约 1/2（安静的路上更容易遇到人）
	var threshold := 34 if stype == "combat" else 50
	if (h % 100) >= threshold:
		return
	# 位置：围绕玩家出生点 (WORLD/2) 找一块不压掩体/陷阱的空地
	var at := _pick_npc_spot(stype)
	# 合并轮（设计书 §3.5）：地点恶化过 → 优先刷"质问你"的人。
	# 设计书原文：「该地点状态永久改变，解锁"后果"类剧情，NPC 会质问你当时在哪」。
	# 所以先试后果剧情，取不到才回退到普通路边遭遇。
	var npc: Node = null
	if _story.has_method("is_area_worsened") and bool(_story.call("is_area_worsened", area)):
		npc = _story.call("spawn_encounter_npc", element_container, at, area, "consequence")
	if npc == null:
		npc = _story.call("spawn_encounter_npc", element_container, at, area)
	if npc != null and npc is Node2D:
		_encounter_npc = npc as Node2D
		# [E] 交给 NPC 自己处理（它按距离判断 _near，同样 56px）；防止同一次 E 又被
		# battle._try_interact 再消费一遍。NPC 的提示文字在它自己头顶，不占底部 HUD。

## 给 NPC 找一个不压场地元素的落点：按顺序试几个候选位置，
## 取第一个与所有掩体/陷阱/机关都保持 ≥ 18px 距离的点；都挤就退回默认点。
func _pick_npc_spot(stype: String) -> Vector2:
	var cx := WORLD_W * 0.5
	var cy := WORLD_H * 0.5
	var cands: Array = [
		Vector2(cx + 46.0, cy - 34.0), Vector2(cx - 50.0, cy + 30.0),
		Vector2(cx + 60.0, cy + 36.0), Vector2(cx - 56.0, cy - 30.0),
		Vector2(cx + 24.0, cy - 52.0), Vector2(cx - 30.0, cy - 46.0),
	]
	if stype == "pickup":
		# 拾取段把前两个候选反过来优先
		cands = [cands[1], cands[0], cands[2], cands[3], cands[4], cands[5]]
	for c in cands:
		var p: Vector2 = c
		if p.x < 24.0 or p.y < 24.0 or p.x > WORLD_W - 24.0 or p.y > WORLD_H - 24.0:
			continue
		var clear := true
		for el in element_container.get_children():
			if el is Node2D and (el as Node2D).global_position.distance_to(p) < 20.0:
				clear = false
				break
		if clear:
			return p
	return Vector2(cx + 46.0, cy - 34.0)

## 战斗台词组件（供 enemy 用；enemy 会自己向上查找）
var _story: Node = null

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
	# 把当前位置也告诉路线地图（原来只喂了路线数据，地图永远高亮第一格/标题永远第 1 段）
	var pos: Dictionary = GameState.get_run_position()
	var pai := maxi(0, int(pos.get("area", 0)))
	var psi := maxi(0, int(pos.get("segment", 0)))
	if rp.has_method("set_position"):
		rp.call("set_position", pai, psi)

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
	# 用 SceneRouter 记下的真实位置
	var pos: Dictionary = GameState.get_run_position()
	var ai := int(pos.get("area", 0))
	var si := int(pos.get("segment", 0))
	if ai < 0:
		ai = 0
	if si < 0:
		si = 0
	if _minimap != null and is_instance_valid(_minimap) and _minimap.has_method("set_position"):
		_minimap.call("set_position", ai, si)
	# 路线地图也同步当前位置（按 M 打开时标题/高亮才是对的）
	if _route_panel != null and is_instance_valid(_route_panel) and _route_panel.has_method("set_position"):
		_route_panel.call("set_position", ai, si)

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
	# 材料不走独立场景，直接给（营地/存档只记总数）。
	# 2026-12-17 材料经济 3A：每次拾取按 reward_count 生成 N 个材料堆，每堆固定 1 份——
	# 与 encounters.json P3.reward_count 及 tools/audit_pacing.gd 的期望口径一致
	# （原来每堆 randi_range(2,4)，实机产出是模板区间的 2~4 倍，审计与实际不符）。
	GameState.add_materials(1)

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
	if _victory_panel != null:
		_victory_panel.call("dismiss")
	var s: Dictionary = GameState.push_death_summary()
	_death_panel.call("show_result", str(s.get("area", "")), int(s.get("kills", 0)),
		int(s.get("weapons_found", 0)))

## 胜利结算面板（与死亡面板同一套视觉语言）：纯展示，不处理输入。
func _mount_victory_panel() -> void:
	_victory_panel = VICTORY_PANEL_SCENE.instantiate() as Control
	if _victory_panel == null:
		return
	_victory_panel.name = "VictoryPanel"
	ui_layer.add_child(_victory_panel)
	_victory_panel.call("dismiss")

## 祝福三选一面板（纯 UI，选择后发 boon_chosen → battle 写入 GameState + 同步 player）
func _mount_boon_panel() -> void:
	var b: Control = (BOON_PANEL_SCRIPT as GDScript).new() as Control
	if b == null:
		return
	b.name = "BoonPanel"
	ui_layer.add_child(b)
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	if b.has_signal("boon_chosen"):
		b.connect("boon_chosen", _on_boon_chosen)
	_boon_panel = b

## M1-D：死亡结算面板的「[E] 重新上路」→ 回营地
## lead 集成：改走 SceneRouter，与其它场景切换保持统一淡入淡出
func _on_death_restart_requested() -> void:
	GameState.end_run()
	SceneRouter.abandon_run()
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
	_build_wave_groups()

	victory_mode = Victory.KILL
	kill_target = maxi(1, _pending_enemies.size())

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
	# 合并轮：玩家选了"直接离开/谈判"，本段不再进行战斗逻辑（只等结算）
	if _left_by_choice:
		return
	# 打击感：震屏衰减 + 顿帧兜底（放在 _finished 早退之前，结算后也要收尾）
	if _juice != null:
		_juice.tick()
	# 相机跟随必须在 juice.tick() 之后：tick 里会把震屏偏移写进 camera.position，
	# 我们先把"基准点"更新到玩家身上，震屏叠加在这个基准之上。
	_update_camera_follow(delta)
	# 2026-12-15 修：横幅/连杀计时必须在 _finished 早退之前走，否则结算后「获得祝福」等提示
	# 永远不衰减、叠在结算面板上挡住画面（用户实测：选完祝福一直显示）。
	if _wave_pulse > 0.0:
		_wave_pulse = maxf(0.0, _wave_pulse - delta)
	if _banner_hint_t > 0.0:
		_banner_hint_t = maxf(0.0, _banner_hint_t - delta)
		if _banner_hint_t <= 0.0:
			_banner_hint = ""
	if _streak_t > 0.0:
		_streak_t = maxf(0.0, _streak_t - delta)
		if _streak_t <= 0.0 and _streak > 0:
			_streak = 0
			if "kill_streak" in player:
				player.set("kill_streak", 0)
	if _finished:
		return
	_elapsed += delta
	# 2026-12-16：整局（多段）累计用时 → 归家结局统计用
	if GameState.has_method("add_journey_time"):
		GameState.add_journey_time(delta)

	_spawn_timer -= delta
	# 波间间隔：上一波清空后 0.9s 再放下一波（先给一次呼吸 + 连杀提示停留）
	if _next_wave_in >= 0.0:
		_next_wave_in -= delta
		if _next_wave_in <= 0.0:
			_next_wave_in = -1.0
			_advance_wave()
	if _spawn_timer <= 0.0 and enemy_container.get_child_count() < MAX_ENEMIES:
		_spawn_timer = SPAWN_INTERVAL
		_spawn_enemy()

	_check_victory()
	_refresh_hud()

## 清完当前波 → 下一波
func _advance_wave() -> void:
	if _finished or _wave_index >= _wave_groups.size() - 1:
		return
	_start_wave(_wave_index + 1)
	_banner_hint = ""
	var g: Array = _wave_groups[_wave_index]
	var elites := 0
	for e in g:
		if bool((e as Dictionary).get("elite", false)):
			elites += 1
	_show_banner("增援抵达 · %d 人%s" % [g.size(), " · 精英 1" if elites > 0 else ""], 2.4)
	_sfx("wave" if elites == 0 else "elite", -1.0)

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

# ==================================================================
# 合并轮：§2.6 六种新胜利条件的场景对象
# ==================================================================
func _spawn_victory_objects() -> void:
	var center := Vector2(WORLD_W, WORLD_H) * 0.5
	var ws := _world_scale()
	match victory_mode:
		Victory.DEFEND:
			# 守护对象：放在战场中央偏上。
			# 不能正好放在玩家出生点 —— 会和玩家重合，玩家看不见它，
			# 也不知道自己在守什么（实机截图确认过）。
			_defend_target = _make_defend_post(center + Vector2(0, -160) * ws)
		Victory.ESCORT:
			# 护送对象：从玩家身边出发，走向战场另一端。
			# 【关键】起点必须在**视野内**（视口 320 宽，玩家在中心，能看到约 ±160）。
			_escort_target = _make_escort_npc(center + Vector2(-60, 0) * ws)
			_escort_goal = center + Vector2(300, 0) * ws
		Victory.REACH:
			# 到达撤离：判定点放在**视野内但偏一侧**，玩家得主动跑过去。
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

## 守护对象：一个会被敌人攻击的"据点"。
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
			# 分波遭遇：必须所有波次都已放出且全灭才算胜利（不能只看击杀数）
			if _wave_groups.size() > 1 and not _encounter.is_empty():
				if _all_waves_released() and _pending_enemies.is_empty() and _kills >= kill_target and _wave_on_field() == 0:
					_finish(true)
			elif _kills >= kill_target:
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
			if _reach_point != Vector2.ZERO and player != null:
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

## 所有波次都已放出？（_wave_index 已到最后且队列空了）
func _all_waves_released() -> bool:
	if _wave_index >= _wave_groups.size() - 1 and _pending_enemies.is_empty():
		return true
	return false

## 场上活着的敌人数量
func _wave_on_field() -> int:
	var n := 0
	for c in enemy_container.get_children():
		if c != null and is_instance_valid(c) and c.is_in_group("enemies"):
			n += 1
	return n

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
	match type_id:
		"dog", "ambusher_dog", "bomber":
			return "dog"          # 自爆兵用四足外观：跑得快、体型小
		"deserter", "bowman", "archer":
			return "ranged"
		"thug", "bandit_heavy", "shield":
			return "thug"         # 盾兵用打手外观：体型大、有护甲感
		"healer":
			return "ambusher"     # 治疗兵用伏击者外观：紫色，与近战区分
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
	# 2026-12-15：精英（每个战斗段尾波 1 名）——体积/色调/血量已由生成器放大，这里只传标记与显示名
	if bool(d.get("elite", false)):
		e.set("elite", true)
		e.set("boss", bool(d.get("boss", false)))

	# 出场：按黄金角螺旋铺开，避免同角度叠在一起（仍不依赖全局 randf，保持可复现）
	var ang := float(_spawned_encounter) * 2.39996323 + PI   # 黄金角 ≈ 137.5°
	var ring := 1.0 + float(_spawned_encounter % 3) * 0.18   # 半径分三档，避免同心圆重叠
	_spawned_encounter += 1
	e.global_position = player.global_position + Vector2(cos(ang), sin(ang)) * (400.0 * _world_scale()) * ring
	enemy_container.add_child(e)
	e.set("hp", maxi(1, int(d.get("hp", 3))))

## 播一个音效（Sfx 是 autoload；缺失/headless 时静默跳过，不崩）
func _sfx(name: String, volume_db: float = 0.0) -> void:
	if not is_inside_tree():
		return
	var s := get_node_or_null("/root/Sfx")
	if s != null and s.has_method("play"):
		s.call("play", name, volume_db)

func on_enemy_killed(enemy: Node) -> void:
	_kills += 1
	GameState.record_kill()
	if GameState.has_method("add_journey_kill"):
		GameState.add_journey_kill()
	var was_elite := false
	if enemy != null and is_instance_valid(enemy) and "elite" in enemy:
		was_elite = bool(enemy.get("elite"))
	# 2026-12-17 材料经济 2B：击杀掉料按地点压缩（后期地点更少），避免后期「打一场富一场」。
	# 档位与 tools/audit_pacing.gd 的期望公式保持一致：
	#   城郊/旧城 1~3（期望 2）；山道/渡口 1~2（期望 1.5）；对岸/家 0~1（期望 0.5）
	#   精英额外：前两档 +1~2（期望 1.5）；后两档 +1~2（期望 1.5）
	var aid := _current_area_id()
	var early := aid == "suburb" or aid == "oldtown"
	var late := aid == "farside" or aid == "home"
	var mat := 0
	if early:
		mat = randi_range(1, 3)
	elif not late:
		mat = randi_range(1, 2)
	else:
		mat = randi_range(0, 1)
	if was_elite:
		mat += randi_range(1, 2)
	GameState.add_materials(mat)
	_on_streak_kill(was_elite)
	_sfx("kill", -1.0 if not was_elite else 0.0)
	if was_elite:
		_sfx("elite", -1.0)
	if enemy == _target_enemy:
		_target_enemy = null
	# 击杀打击感：顿帧（最强档）+ 重震屏 + 碎片。enemy 可能正在 queue_free，
	# 只在有效时取位置，无效则用玩家前方兜底，绝不持有引用。
	if _juice != null:
		_juice.hitstop(Juice.HITSTOP_SLOW_KILL, Juice.HITSTOP_TIME_KILL)
		_juice.shake_tier("kill")
		var at := player.global_position + Vector2(0, -12)
		if enemy != null and is_instance_valid(enemy):
			at = (enemy as Node2D).global_position
		_juice.debris(at)
	# 波次推进：本波已全部出场且场上清空 → 放下一波（间隔 0.9s 让连杀提示/拾取来得及看到）
	if not _finished and _wave_groups.size() > 1 and _pending_enemies.is_empty():
		if _wave_cleared() and _wave_index < _wave_groups.size() - 1:
			_next_wave_in = 0.9
		elif _wave_cleared() and _wave_index >= _wave_groups.size() - 1:
			pass

var _next_wave_in := -1.0

## 玩家格挡成功（含完美格挡）→ 分级震屏 + 给最近的敌人累积破防
func _on_player_blocked(perfect: bool) -> void:
	if _juice == null:
		return
	_juice.shake_tier("perfect_block" if perfect else "block")

## 玩家完美格挡反伤命中 → 略微加重反馈
func _on_player_perfect_counter(attacker: Node2D) -> void:
	if _juice == null:
		return
	_juice.shake_tier("guard_break")

## 玩家处决 → 最强档震屏
func _on_player_executed(enemy: Node2D) -> void:
	if _juice == null:
		return
	_juice.shake_tier("execute")

## 玩家受伤 → 震动。stats_changed 在扣血时会发一次；用 hp 变动判断，避免满血时也震
var _last_shown_hp := -1
func _on_player_hurt_shake() -> void:
	if not is_instance_valid(player):
		return
	var cur := int(player.get("hp"))
	if _last_shown_hp < 0:
		_last_shown_hp = cur
		return
	if cur < _last_shown_hp and _juice != null:
		_juice.shake_tier("hurt")
		_on_player_hurt_streak()
	_last_shown_hp = cur

## 格挡成功 → 给最近的敌人累积破防（§2.5 防御转进攻）
func on_guard_success(guard_amount: float, at: Vector2) -> void:
	if guard_amount <= 0.0:
		return
	# 震屏已由 player 的 blocked_hit 信号按「普通/完美格挡」分级驱动（见 _on_player_blocked），
	# 这里只负责把破防值记到最近的敌人身上，避免同一事件两次震屏互相覆盖。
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
	_in_combat = false
	# 结算音效：胜利（阶段完成） / 死亡
	_sfx("clear" if success else "death")
	# 结算/祝福面板期间清掉波次横幅与连杀提示（避免叠在面板上）
	_wave_pulse = 0.0
	_streak = 0
	_streak_t = 0.0
	_banner_hint = ""
	_banner_hint_t = 0.0
	# 设计书 §2.7：战斗结束，元素标签恢复正常
	for el in element_container.get_children():
		if el.has_method("set_combat"):
			el.call("set_combat", false)

	GameState.end_run()
	if success and not level_config.is_empty():
		# 记录通关（供据点显示进度）
		GameState.mark_level_cleared(str(level_config.get("id", "")))
	var mode_name := ""
	match victory_mode:
		Victory.TIME: mode_name = "限时抵御 %.0f 秒" % time_target
		Victory.KILL: mode_name = "击杀 %d 个" % kill_target
		Victory.TARGET: mode_name = "击破目标"

	if success:
		# 胜利：走新的结算面板（与死亡面板同一套视觉）；旧 ResultPanel 保留文本兼容但隐藏
		result_panel.hide()
		var rows: Array = [
			["目标", mode_name],
			["击杀", "%d" % _kills],
			["材料", "%d" % GameState.materials],
			["用时", "%.1f 秒" % _elapsed],
		]
		var title := "遭遇清除"
		var hint := "[E] 继续前进"
		if _encounter.is_empty():
			title = "关卡完成"
			hint = "[E] 返回据点"
			result_text.text = "关卡完成！\n目标：%s\n击杀 %d | 材料 %d\n用时 %.1f 秒\n\n[E] 返回据点" % [
				mode_name, _kills, GameState.materials, _elapsed]
		else:
			# 遭遇模式：胜利后继续走下一片段
			result_text.text = "遭遇清除！\n目标：%s\n击杀 %d | 材料 %d\n用时 %.1f 秒\n\n[E] 继续前进" % [
				mode_name, _kills, GameState.materials, _elapsed]
		# 最后一站：告诉玩家前方是什么（全走完 → 回营地）
		var next_text := _next_stop_label()
		if next_text != "":
			rows.append(["下一站", next_text])
		# 肉鸽局内 build：遭遇战胜利后先给三选一祝福，选完/跳过再显示结算
		if not _encounter.is_empty() and str(_encounter.get("segment_type", "combat")) == "combat" \
				and _victory_panel != null and _victory_panel.has_method("show_result"):
			_pending_victory = {"title": title, "rows": rows, "hint": hint}
			_show_boon_choice()
			return
		if _victory_panel != null and _victory_panel.has_method("show_result"):
			_victory_panel.call("show_result", title, rows, hint)
		else:
			result_panel.show()
	else:
		result_panel.hide()
		result_text.text = "你被击倒了……\n目标：%s\n击杀 %d | 材料保留 %d\n\n[E] 返回据点" % [
			mode_name, _kills, GameState.materials]

## 肉鸽祝福三选一（遭遇战胜利后）：挂面板 → 抽 3 个 → 等选择
var _pending_victory: Dictionary = {}
func _show_boon_choice() -> void:
	if _boon_panel == null or not _boon_panel.has_method("open_choices"):
		_after_boon_choice("")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(int(_encounter.get("layout_seed", 0)) * 31 + int(_encounter.get("segment_index", 0)) * 7 + _kills * 13)
	var owned: Dictionary = GameState.get_run_boons()
	var choices: Array = BoonData.roll_choices(owned, 3, rng)
	if choices.is_empty():
		_after_boon_choice("")
		return
	_boon_panel.call("open_choices", choices)

func _on_boon_chosen(id: String) -> void:
	if id != "":
		GameState.add_run_boon(id)
		_sfx("boon")
		if player != null and player.has_method("apply_run_boons"):
			player.call("apply_run_boons")
		# 立即回复该祝福给的那一格血（铁骨：上限 +1 且回复 1）
		if id == "iron" and player != null and player.has_method("heal"):
			player.call("heal", 1)
		var b: Dictionary = BoonData.get_boon(id)
		if b != null and not b.is_empty():
			# 结算面板马上就盖上来，这条提示不放横幅（放了会压在结算卡片上）
			pass
	_after_boon_choice(id)

func _after_boon_choice(id: String) -> void:
	var pv := _pending_victory
	_pending_victory = {}
	if pv.is_empty():
		return
	var rows: Array = pv.get("rows", [])
	# 把已获得的祝福摘要加到结算面板最后一行（如果还没有「祝福」行）
	var owned: Dictionary = GameState.get_run_boons()
	var summary := BoonData.format_summary(owned)
	if summary != "":
		var has := false
		for r in rows:
			if (r as Array).size() > 0 and str((r as Array)[0]) == "祝福":
				has = true
				break
		if not has:
			rows.append(["祝福", summary])
	if _victory_panel != null and _victory_panel.has_method("show_result"):
		_victory_panel.call("show_result", str(pv.get("title", "")), rows, str(pv.get("hint", "")))
	elif not _encounter.is_empty():
		result_panel.show()

## 胜利结算的「下一站」说明：从本局路线数据推出下一个还没走完的地点/段；
## 走完就回营地。没有路线数据（旧关卡模式 / 单场景调试）时返回空串（不显示该行）。
func _next_stop_label() -> String:
	var rd := GameState.get_run_data()
	var areas: Array = rd.get("areas", []) if typeof(rd) == TYPE_DICTIONARY else []
	if areas.is_empty():
		return ""
	var cur_pos: Dictionary = GameState.get_run_position()
	var cur_ai := int(cur_pos.get("area", 0))
	var cur_si := int(cur_pos.get("segment", 0))
	# 找到当前段之后的下一个未完成段
	var started := false
	for i in areas.size():
		var a: Dictionary = areas[i]
		var segs: Array = a.get("segments", [])
		for k in segs.size():
			if i == cur_ai and k == cur_si:
				started = true
				continue
			if not started:
				continue
			var seg: Dictionary = segs[k]
			if bool(seg.get("done", false)):
				continue
			var aname := str(a.get("area_name", a.get("area_id", "")))
			var stype := str(seg.get("type", "combat"))
			var kind_name := "战斗" if stype == "combat" else "拾取"
			return "%s · 第 %d 段（%s）" % [aname, k + 1, kind_name]
	return "归家"

func _unhandled_input(event: InputEvent) -> void:
	if _finished:
		# 祝福三选一开着时：E 不应推进流程（选择由面板自己处理）
		if _boon_panel != null and bool(_boon_panel.call("is_open")):
			return
		if event is InputEventKey and event.pressed and event.keycode == KEY_E:
			# 死亡时：死亡面板已显示则交给它处理（它的 E 会回营地）
			if _death_panel != null and _death_panel.visible:
				return
			if not _encounter.is_empty():
				# 遭遇模式胜利 → 推进到下一个片段（全走完会自动回营地）
				SceneRouter.advance_run()
			else:
				SceneRouter.goto_town()
		return
	# 战斗中按 E 与机关交互
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		# 拾取段：按 E 直接推进到下一段（不用打完什么，捡完就走）
		if not _encounter.is_empty() and str(_encounter.get("segment_type", "combat")) == "pickup":
			SceneRouter.advance_run()
			return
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

	var stamina := 0.0
	if player != null and "stamina" in player:
		stamina = player.stamina
	var hp := 0
	if player != null and "hp" in player:
		hp = player.hp

	if hud_label:
		var lv_name := str(level_config.get("name", ""))
		var prefix := ("%s  " % lv_name) if lv_name != "" else ""
		# 血量用上方心形图标表示；文字只给 体力 / 击杀，全用可正常显示的中文与数字
		# （原来依赖 ⚡ / ✕ 字形，不同系统字体可能缺字或显示成方块）
		hud_label.text = "%s体力 %d   击杀 %d" % [prefix, int(stamina), _kills]
		# 体力见底时数字变红警示（与心形变暗红同一逻辑）
		hud_label.add_theme_color_override("font_color",
			Color(1.0, 0.55, 0.45, 1.0) if stamina < 10.0 else Color(0.95, 0.91, 0.84, 1.0))
		_update_hearts(hp)
	if objective_label:
		objective_label.text = objective
	_refresh_boons_hud()

## 祝福摘要行（HUD 第三行）：显示本局已获得的 build；没有祝福时不显示
var _boons_label: Label = null
func _refresh_boons_hud() -> void:
	if _boons_label == null or not is_instance_valid(_boons_label):
		var vb := get_node_or_null("UILayer/BattleHUD/VBox")
		if vb == null:
			return
		_boons_label = Label.new()
		_boons_label.name = "BoonsLabel"
		vb.add_child(_boons_label)
		_style_text_label(_boons_label, 7, Color(0.72, 0.86, 0.78, 1.0))
	# 只在祝福有变化时重设文本（避免每帧拼字符串）
	var owned: Dictionary = GameState.get_run_boons()
	var summary := BoonData.format_summary(owned)
	var txt := ("祝福  " + summary) if summary != "" else ""
	if _boons_label.text != txt:
		_boons_label.text = txt

## 给动态创建的小标签套上 FontUtil + 阴影（与 HUD 其余文字一致）
func _style_text_label(l: Label, size: int, color: Color) -> void:
	var font := FontUtil.get_font()
	if font != null:
		l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.02, 0.015, 0.01, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)

## 战斗 HUD 文字统一走 FontUtil（禁止依赖引擎 fallback 字体）+ 柔和暖色描边阴影
func _style_hud_fonts() -> void:
	var font := FontUtil.get_font()
	if font == null:
		return
	for l in [hud_label, objective_label, result_text]:
		if l is Label:
			(l as Label).add_theme_font_override("font", font)
			(l as Label).add_theme_color_override("font_shadow_color", Color(0.02, 0.015, 0.01, 0.85))
			(l as Label).add_theme_constant_override("shadow_offset_x", 1)
			(l as Label).add_theme_constant_override("shadow_offset_y", 1)

## 心形血条（用 PNG 图标，不依赖字体字形）。
## font_util 的微软雅黑不支持 ♥/❤，所以自己画 8×7 像素心。
## 满心 heart_full.png、空心 heart_empty.png，放在 HUD 面板里横向排列。
const MAX_HP_DISPLAY := 12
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
		t.custom_minimum_size = Vector2(16, 16)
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
		# 超过 MAX_HP_DISPLAY 的部分不画多余空心（按当前上限显示）
		if i >= maxi(hp, 6):
			t.visible = false
			continue
		t.visible = true
		var is_full := i < hp
		t.texture = full_tex if is_full else empty_tex
		t.modulate = Color(1, 1, 1, 1) if not crit or not is_full else Color(1.0, 0.45, 0.45, 1.0)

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
