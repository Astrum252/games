## 玩家：功能键动作战斗（设计书 §2.5）
## 左键攻击 / 右键格挡 / 空格冲刺 / Shift锁定 / Q技能 / R处决
##
## 资源循环（§2.5）：
##   体力槽：攻击/冲刺/技能消耗 → 静止回复；体力见底时无法攻击与格挡
##   破防值：由敌人持有，玩家格挡成功时敌人累积 → 破防后可处决
##
## 对外接口（供 battle.gd / hud.gd / trap.gd 调用）：
##   receive_hit(dmg, guard_dmg, blockable, attacker = null) -> Dictionary  受击结算
##     · 第 4 参可选：完美格挡时对该攻击者反伤；不传则完全保持旧行为（向后兼容）
##   try_attack()/try_charged_attack()/try_dash()/try_skill()/try_execute() -> bool
##   heal(amount) / is_blocking() / is_invulnerable() / is_charging()
##   只读状态：hp / stamina / skill_cd / dash_cd / blocking
##   signal：stats_changed / died / blocked_hit(perfect) / executed(enemy) / perfect_counter(attacker)
##
## §2.5 扩展默认两项：
##   完美格挡反伤：完美窗口内格挡 → 零伤 + 对攻击者反伤 PERFECT_COUNTER_DAMAGE
##   蓄力重击：左键按住蓄力 CHARGED_TIME 秒后松开 → 伤害/破防提升、体力消耗更高；
##             不足阈值松开仍按普通攻击结算（不吞输入）
##
## M1-A 武器系统（开发总纲 §5 / 数值表 §3，增量改造，未改动上面任何既有行为）：
##   · 攻击伤害/射程/扇形/攻速 全部来自当前武器，不再用硬编码常量（ATK_* 常量退化为"柴刀 1.0 基准"）
##   · 攻速是相对倍率：柴刀 1.0 = 基准攻击帧（0.05/0.09/0.09），实际帧时长 = 基准 ÷ 倍率
##   · 双武器（主手/备用）+ switch_weapon()；未装备时自动兜底柴刀粗制，永不空指针
##   · 8 词条接入：流血/连击加攻/破甲/范围扩大/攻速提升/处决回血/冲刺伤害/电击
##   · 传世 4 机制接入：处决重置/暴击窗口/背水/狂怒
##   对外接口：equip_weapon()/equip_weapon_to_slot()/switch_weapon()/get_current_weapon()
##             get_weapon_slot()/has_empty_weapon_slot()/get_weapon_summary()
extends CharacterBody2D

signal stats_changed
signal died
signal blocked_hit(perfect: bool)
signal executed(enemy: Node2D)
## 完美格挡反伤成功时发出（attacker 已校验 is_instance_valid，供表现层接火花/震屏）
signal perfect_counter(attacker: Node2D)
## 武器变更 / 切换时发出（slot 为当前生效槽位，main/back 两把都可能变化，供 HUD 刷新）
signal weapon_changed(slot: int)
## 连击数变化（供 HUD / 表现层）
signal combo_changed(combo: int)

# ---- 移动与生存 ----
const SPEED := 53.75
## 格挡时的移速。
## 原来 19.5 = 正常速(53.75)的 36%，举盾走路像在挪，玩家反馈"没法边移动边格挡"。
## 提到 0.7 倍(37.6)：举着盾能正常走位绕后/拉开距离，但比裸奔慢，
## 保留"防守姿态"的取舍感。
const BLOCK_SPEED := 37.6
const MAX_HP := 6
const MAX_STAMINA := 100.0
const HURT_IFRAMES := 0.7
const HURT_TIME := 0.22

# ---- 体力（§2.5）----
# 关键平衡：攻速 0.18s 一刀时，若消耗过高会让实际输出被体力卡死。
# 目标：连续攻击可持续 —— 恢复要明显高于消耗。
# 实测：8/次 + 46/s 收支比仅 1.04，连击最低体力仍会到 0（开局一波会卡）。
# 取 7/次 + 52/s，收支比 ≈ 1.34，留出余量给冲刺与技能。
const ATK_COST := 7.0
const DASH_COST := 28.0
const SKILL_COST := 34.0
const STAMINA_REGEN := 52.0
const STAMINA_DELAY := 0.20
## 格挡期间体力回复倍率。
##
## 关键：格挡本身**不消耗**体力（挡攻击不掉体力），所以长按举盾不应该有惩罚。
## 原来写的是「举盾期间完全不回体力」，导致玩家长按右键 → 体力永远冻结 →
## 挡过一次后（尤其是用攻击把体力打到门槛以下）就再也挡不了。
##
## 现在给 0.7：举盾时体力恢复慢一点（保留"防守姿态"的轻微代价感），
## 但因为格挡不耗体力，长按也永远不会断供。
const BLOCK_REGEN_MULT := 0.7

const MIN_BLOCK_STAMINA := 1.0
const DODGE_REFUND := 12.0

# ---- 攻击帧：前摇 0.04 → 判定 0.07 → 后摇 0.07（合计 0.18s，快节奏）
#      注：装备武器后实际帧时长由 weapon_data.attack_times() 按攻速倍率换算，
#      这里的常量只在不装备武器时兜底。
const ATK_WINDUP := 0.04
const ATK_ACTIVE := 0.07
const ATK_RECOVER := 0.07
const ATK_DAMAGE := 2
const ATK_RANGE := 13.0
const ATK_HALF_ARC := 1.15

# ---- 蓄力重击（§2.5 扩展：长按左键蓄力破防）----
const CHARGED_TIME := 0.4               # 蓄力阈值：按住满 0.4s 才算满蓄力
const CHARGED_DAMAGE_MULT := 2.5        # 满蓄力伤害 ×2.5
const CHARGED_GUARD_MULT := 2.0         # 满蓄力破防累积 ×2
const CHARGED_STAMINA_MULT := 1.8       # 满蓄力体力消耗 ×1.8
const CHARGED_MOVE_MULT := 0.6          # 蓄力期间移速 60%
const GUARD_HIT_BASE := 3.0             # §2.5.1 单次标准破防累积（与 bullet.gd guard_damage 同值）
const CHARGED_ATK_COST := ATK_COST * CHARGED_STAMINA_MULT

# ---- 冲刺 ----
const DASH_TIME := 0.16
const DASH_SPEED := 165
const DASH_CD := 0.34
const DASH_IFRAMES := 0.24

# ---- 格挡 ----
const BLOCK_MULT := 0.15
const PERFECT_WINDOW := 0.16
const PERFECT_COUNTER_DAMAGE := 1       # 完美格挡反伤（§2.5「零伤并反伤」）

# ---- 技能（范围斩）----
const SKILL_RADIUS := 19.5
const SKILL_DAMAGE := 2
const SKILL_CD := 4.0
const SKILL_CAST := 0.3

# ---- 处决 / 锁定 ----
const EXEC_RANGE := 12.5
const LOCK_RANGE := 130

# ---- 武器（M1-A · 开发总纲 §5）----
const WeaponData := preload("res://scripts/weapon_data.gd")
const ExecuteFx := preload("res://scripts/execute_fx.gd")
const HitFeedback := preload("res://scripts/hit_feedback.gd")
const FontUtil := preload("res://scripts/font_util.gd")
const WEAPON_SLOT_MAIN := 0             # 主手
const WEAPON_SLOT_BACK := 1             # 备用
const WEAPON_SLOT_COUNT := 2
const COMBO_TIMEOUT := 2.5              # 连击断档时间：超过这个秒数没命中就清零
const DASH_HIT_RADIUS := 4.5           # 词条「冲刺伤害」路径判定半径
const EXEC_SPLASH_RANGE := 10.5         # 处决连带伤害半径（砍刀 execute_mult > 1 时生效）
const TOAST_TIME := 1.4                 # 换武器提示文字停留时间

# ---- 对外只读状态 ----
var hp := MAX_HP
var stamina := MAX_STAMINA
## 祝福「铁骨」：额外生命上限（0..3）。上限 = MAX_HP + _max_hp_bonus
var _max_hp_bonus := 0
## 祝福「刃锋 / 铁骨 / 疾风 / 轻身 / 回春」层数（由 apply_run_boons 从 GameState 同步）
var _boons: Dictionary = {}
## 本局击杀连杀计数（跨波次不清零，死亡清空）
var kill_streak := 0
var best_kill_streak := 0
## 祝福「回春」：连击回血计时累计
var _spring_acc := 0.0
## 局外成长（锻造台提升灰烬等级带来的永久加成，_sync_meta_growth 写入）
var _meta_hp_bonus := 0
var _meta_dmg_bonus := 0
## 祝福「断头台/反刃/碾石/掠影/叠浪」层数（apply_run_boons 写入）
var _boon_exec := 0
var _boon_riposte := 0
var _boon_charge := 0
var _boon_dash := 0
var _boon_combo := 0
var facing := Vector2.DOWN
var dead := false
var locked: Node2D = null
var skill_cd := 0.0
var dash_cd := 0.0
var blocking := false

# ---- 内部状态（全部成员变量集中声明，禁止在函数中途 var）----
var _state := "idle"          # idle / attack / dash / hurt / dead
var _t := 0.0
var _did_swing := false
var _pending_skill := false   # 本次挥击是 Q 技能（范围斩）而非普通攻击
var _swing_hits: Array = []   # 本次挥击已命中的实例，避免同一帧重复结算
var _stamina_delay := 0.0
var _block_elapsed := 0.0
var _was_blocking := false
var _invul := 0.0
var _dash_iframes := 0.0
var _refund := 0.0
var _dash_dir := Vector2.ZERO
var _slash_t := 0.0
var _skill_t := 0.0
var _lmb_down := false        # 鼠标左键边沿检测（轮询，避免被 GUI 吞事件）
var _charge_t := 0.0          # 本次左键已按住时长（>=0 表示蓄力中）
var _charge_hold := false     # 左键按下中（蓄力计时有效）
var _charge_level := 0.0      # 0..1 蓄力进度，供 _draw 进度环
var _charged_atk := false     # 本次挥击是蓄力重击
var _charged_guard := 0.0     # 本次蓄力重击的破防累积（命中时由 battle 结算）

# ---- 武器状态（M1-A · 全部集中在类顶部，禁止函数中途 var）----
var _weapon_main: Dictionary = {}     # 主手武器实例（{} = 空槽）
var _weapon_back: Dictionary = {}     # 备用武器实例（{} = 空槽）
var _weapon_slot := WEAPON_SLOT_MAIN  # 当前生效槽位
var _atk_windup := ATK_WINDUP         # 当前武器的前摇（由攻速换算而来）
var _atk_active := ATK_ACTIVE         # 当前武器的判定窗口
var _atk_recover := ATK_RECOVER       # 当前武器的后摇
var _atk_damage := ATK_DAMAGE         # 当前武器单次伤害（已含品质倍率 + 词条/机制加成）
var _atk_range := ATK_RANGE           # 当前武器射程
var _atk_half_arc := ATK_HALF_ARC     # 当前武器扇形半角（已含「范围扩大」）
var _block_reduction := BLOCK_MULT    # 当前武器格挡减伤比例（铁尺 0.05，其余 0.15）
var _guard_mult := 1.0                # 当前武器破防倍率（长棍 ×1.5 + 词条「破甲」×1.5）
var _execute_mult := 1.0              # 当前武器处决伤害倍率（砍刀 ×2）
var _combo := 0                       # 当前连击数
var _combo_timer := 0.0               # 连击断档倒计时
var _crit_window := 0.0               # 传世「暴击窗口」剩余时间（完美格挡后触发）
var _rage_speed_mult := 1.0           # 传世「狂怒」攻速加成（未达标为 1.0）
var _pending_crit := false            # 本次挥击是否必定暴击
var _toast_text := ""                 # 换武器临时提示
var _toast_t := 0.0                   # 提示剩余时间
var _dash_hit := false                # 本次冲刺是否已结算过「冲刺伤害」
var _dash_hits: Array = []            # 本次冲刺已命中的实例，去重

# ---- 道具临时效果（进战斗/死亡即清空，不做永久养成）----
var _haste_mult := 1.0                # 兴奋剂：攻速倍率
var _haste_t := 0.0                   # 兴奋剂剩余时间
var _vuln_mult := 1.0                 # 兴奋剂代价：受伤加重倍率
var _vuln_t := 0.0                    # 代价剩余时间
var _untargetable_t := 0.0            # 烟幕弹：不可锁定剩余时间
var _temp_weapon_dmg := 0             # 磨刀石：本场武器伤害加成
var _shield_charges := 0              # 护心镜：剩余减伤次数
var _shield_reduce := 0               # 护心镜：每次减伤值
var _revive_charm := false            # 护符：是否可复活一次

## 打击感组件（battle.gd 注入；据点等场景为 null，此时跳过所有 juice 调用）
## 注意类型：juice.gd 是 extends RefCounted，**不是 Node**。
## 写成 `var _juice: Node` 会让 set_juice 注入时抛
## "RefCounted is not a subclass of the expected argument class"（已踩过）。
var _juice: RefCounted = null

## 流血刷新表：{ instance_id : Array[SceneTreeTimer] }
## 同一敌人重复命中时先取消旧定时器再挂新的，避免无限叠层
var _bleed_timers: Dictionary = {}

var _sprite: ColorRect = null
## 场景架构重构 §四：角色绘制走 AnimatedSprite2D，碰撞/速度/帧/状态机不变
var _anim_sprite: AnimatedSprite2D = null

func _ready() -> void:
	add_to_group("player")
	collision_layer = 1
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_sprite = get_node_or_null("Sprite") as ColorRect
	# 场景架构重构：动画节点（找不到时保持 null，特效绘制仍工作，不崩）
	_anim_sprite = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _anim_sprite != null and _anim_sprite.sprite_frames != null:
		# 帧表由 tools/gen_character_sprites.py 从 Kenney tileset 生成，
		# 每个动作有独立贴图，直接 play 即可。
		# 注意：这里以前调 _reload_anim_textures_from_files()，它会把所有帧
		# 覆盖成同一张 kenney_player.png（白色方块），导致「所有动作长得一样」。
		# 已删除，勿恢复。
		_anim_sprite.play("idle")

	# M1-D（§5.5）：开局先装「上一局保留下来的传世」，没有才走下面的默认兜底
	_apply_saved_loadout()
	# M1-A：开局若外部（GameState/据点/存档）没给武器，兜底柴刀粗制，保证战斗逻辑永不空指针
	if _weapon_main.is_empty():
		_weapon_main = WeaponData.default_weapon()
	_sync_meta_growth()
	apply_run_boons()
	_apply_weapon()
	hp = get_max_hp()
	stats_changed.emit()

## 2026-12-16：锻造台等级变成真实战力（此前 upgrade_character 只改数字与文案，对战斗无影响）
## 规则：灰烬 Lv.L → 生命上限 +floor((L+1)/3)（封顶 +4）、近战伤害 +floor(L/4)（封顶 +3）
##   Lv2 立刻 +1 HP，Lv4 再 +1 伤害，让第一次强化就有可感知的回报。
const META_HP_CAP := 4
const META_DMG_CAP := 3
func _sync_meta_growth() -> void:
	var lvl := 1
	var gs := get_node_or_null("/root/GameState")
	if gs != null and gs.has_method("get_level"):
		lvl = maxi(1, int(gs.call("get_level", "ash")))
	_meta_hp_bonus = mini(META_HP_CAP, int(floor(float(lvl + 1) / 3.0)))
	_meta_dmg_bonus = mini(META_DMG_CAP, int(floor(float(lvl) / 4.0)))

## 从 GameState 同步本局祝福并应用（战斗场景 _ready 末尾/买祝福后调用）
func apply_run_boons() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method("get_run_boons"):
		return
	var b: Dictionary = gs.call("get_run_boons")
	_boons = b.duplicate(true)
	_boon_exec = int(_boons.get("execution", 0))
	_boon_riposte = int(_boons.get("riposte", 0))
	_boon_charge = int(_boons.get("charge", 0))
	_boon_dash = int(_boons.get("dash", 0))
	_boon_combo = int(_boons.get("combo", 0))
	var new_bonus := mini(3, int(_boons.get("iron", 0)))
	if new_bonus != _max_hp_bonus:
		var diff := new_bonus - _max_hp_bonus
		_max_hp_bonus = new_bonus
		if diff > 0:
			hp = mini(get_max_hp(), hp + diff)   # 新增的上限直接补满那一格
		else:
			hp = mini(get_max_hp(), hp)
	_apply_weapon()

## 当前有效生命上限
func get_max_hp() -> int:
	return MAX_HP + _meta_hp_bonus + _max_hp_bonus

## 受伤后存活时由 battle 调用；死亡回满
func on_battle_victory() -> void:
	pass

func get_boon_stacks(id: String) -> int:
	return int(_boons.get(id, 0))

## 动画切换（场景架构重构 §4.5）。
## 只根据已有状态切动画，不改状态机逻辑；节点/动画缺失时静默跳过。
func _set_anim(name: String) -> void:
	if _anim_sprite == null or _anim_sprite.sprite_frames == null:
		return
	if not _anim_sprite.sprite_frames.has_animation(name):
		return
	if _anim_sprite.animation != name:
		_anim_sprite.play(name)

## M1-D 新增（§5.5「下一局开局，你手里就有这把传世武器」）：
## 从 GameState 取保留的传世，装进主手；同时同步到 GameState.inventory 的武器格，
## 这样战斗里按 Tab 打开背包看到的主手就是这把传世。
## 取不到 GameState / 没有传世时什么都不做（纯 player.tscn 单跑也不崩）。
func _apply_saved_loadout() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method("get_legend_weapon"):
		return
	var legend: Dictionary = gs.call("get_legend_weapon")
	if legend.is_empty():
		return
	var w := _sanitize_weapon(legend)
	if w.is_empty():
		return
	_weapon_main = w
	_weapon_back = {}
	_weapon_slot = WEAPON_SLOT_MAIN
	# 背包同步：主手槽写入同一把传世（set_weapon 已装备时只替换内容，不额外吃格）
	if "inventory" in gs:
		var inv = gs.get("inventory")
		if inv != null and inv.has_method("set_weapon"):
			inv.call("set_weapon", WEAPON_SLOT_MAIN, w)

# ------------------------------------------------------------------
# 主循环
# ------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	if dead:
		return

	_poll_mouse()
	_tick(delta)
	_update_charge(delta)
	if dead:
		return
	_update_blocking()
	_update_movement(delta)
	queue_redraw()

## 鼠标走轮询：即便有 Control 吞掉鼠标事件也依然可靠（右键格挡同理）
## 左键：按下 → 开始蓄力（不立刻出招）；松开 → 按蓄力时长结算普通攻击 / 蓄力重击
## 这样既支持 CHARGED_TIME 长按，又保证低于阈值时松开照样出招（不吞输入）
func _poll_mouse() -> void:
	var lmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if lmb and not _lmb_down:
		_begin_charge()
	elif _lmb_down and not lmb:
		_release_charge()
	_lmb_down = lmb

## 左键按下：进入蓄力（随时可被状态机拒绝，拒绝后本次按下不会补出招）
func _begin_charge() -> void:
	_charge_hold = false
	_charge_t = 0.0
	_charge_level = 0.0
	if dead or blocking or _state != "idle":
		return
	_charge_hold = true
	# 按住左键蓄力时朝向鼠标指针（俯视角动作游戏惯例）
	_face_mouse()

## 让朝向对准鼠标指针的世界位置。
## 鼠标是屏幕坐标，需经 canvas → world 变换；相机移动/缩放后依然准确。
##
## 返回值 = 是否成功朝向鼠标。鼠标在窗口外 / 距离太近时返回 false，
## 调用方据此回退到锁定目标或移动方向。
##
## 这是玩家反馈"攻击方向一直朝一个方向"的核心修复点：
## 之前只在按下左键那一刻调用一次，之后每帧被方向键覆盖。
## 现在每帧都按鼠标更新，鼠标在哪就朝哪。
var _mouse_recent := false

func _face_mouse() -> bool:
	var vp := get_viewport()
	if vp == null:
		_mouse_recent = false
		return false
	# 鼠标不在窗口内时不要朝向（否则会朝屏幕角落挥）。
	# 注意 headless / 工具脚本下 has_focus() 恒为 false，
	# 那种情况下不要一刀切拒绝——让后面的坐标范围检查来把关。
	var win := get_window()
	if win != null and not win.has_focus():
		if DisplayServer.get_name() != "headless":
			_mouse_recent = false
			return false

	var cam := vp.get_camera_2d()
	var screen := vp.get_mouse_position()
	# 鼠标超出视口范围 → 视为无效
	var vs := vp.get_visible_rect().size
	if vs.x > 0.0 and vs.y > 0.0:
		if screen.x < 0.0 or screen.y < 0.0 or screen.x > vs.x or screen.y > vs.y:
			_mouse_recent = false
			return false

	var world: Vector2
	if cam != null:
		# 必须用 get_canvas_transform()，**不是 get_screen_transform()**。
		# 实测（320×180 视口，相机在 484,184）：
		#   canvas_transform * player = (160, 90)  ← 正确，在屏幕中心
		#   screen_transform * player = (644, 274) ← 错误，超出视口
		# 用错这个 API 就是"攻击方向一直朝一个方向"的真正根因：
		# 反推出来的世界坐标永远偏在同一个角，facing 就一直卡在那个方向。
		var inv: Transform2D = cam.get_canvas_transform().affine_inverse()
		world = inv * screen
	else:
		world = screen
	var to := world - global_position
	# 距离太近时方向不稳定（玩家和鼠标重叠），保持原朝向
	if to.length() > 2.0:
		facing = to.normalized()
		_mouse_recent = true
		return true
	_mouse_recent = false
	return false

## 左键松开：蓄力不足阈值 → 普通攻击；达到阈值 → 蓄力重击
func _release_charge() -> void:
	var held := _charge_t
	_charge_hold = false
	_charge_level = 0.0
	_charge_t = 0.0
	if dead:
		return
	if held >= CHARGED_TIME and _state == "idle":
		try_charged_attack()
	else:
		# 不足阈值 / 蓄力被打断（冲刺、受击）时松开，一律按普通攻击，不吞输入
		try_attack()

## 蓄力计时：只在「左键仍按住且仍处于可蓄力状态」时累加
func _update_charge(delta: float) -> void:
	if not _charge_hold:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_charge_hold = false
		_charge_level = 0.0
		return
	if _state != "idle" or blocking:
		# 冲刺/受击/格挡打断蓄力：丢弃本次蓄力（松开时按普通攻击兜底）
		_charge_hold = false
		_charge_level = 0.0
		_charge_t = 0.0
		return
	_charge_t += delta
	_charge_level = clampf(_charge_t / CHARGED_TIME, 0.0, 1.0)

## 键盘走事件：_unhandled_input 在本场景只有 Label/PanelContainer，不会被吞
func _unhandled_input(event: InputEvent) -> void:
	if dead:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				try_dash()
			KEY_R:
				try_execute()
			KEY_Q:
				try_skill()
			KEY_SHIFT:
				_toggle_lock()
	elif event is InputEventMouseButton and event.pressed:
		# 鼠标左键不在这里处理：蓄力重击需要"按下记时、松开结算"，
		# 按键事件按下即出招会把蓄力直接吃掉，因此左键统一交给 _poll_mouse() 轮询
		pass

func _tick(delta: float) -> void:
	_t += delta
	dash_cd = maxf(0.0, dash_cd - delta)
	skill_cd = maxf(0.0, skill_cd - delta)
	_invul = maxf(0.0, _invul - delta)
	_dash_iframes = maxf(0.0, _dash_iframes - delta)
	_slash_t = maxf(0.0, _slash_t - delta)
	_skill_t = maxf(0.0, _skill_t - delta)

	# 道具临时效果计时（兴奋剂/烟幕弹）
	if _haste_t > 0.0:
		_haste_t = maxf(0.0, _haste_t - delta)
		if _haste_t <= 0.0:
			_haste_mult = 1.0
	if _vuln_t > 0.0:
		_vuln_t = maxf(0.0, _vuln_t - delta)
		if _vuln_t <= 0.0:
			_vuln_mult = 1.0
	if _untargetable_t > 0.0:
		_untargetable_t = maxf(0.0, _untargetable_t - delta)

	# M1-A 武器状态计时：连击断档 / 暴击窗口 / 临时提示
	_tick_weapon_timers(delta)

	# 闪避成功返还体力（§2.5 体力循环）
	if _refund > 0.0:
		stamina = minf(MAX_STAMINA, stamina + _refund)
		_refund = 0.0
		stats_changed.emit()

	# 体力回复：延迟结束后持续恢复。
	# 原实现要求 _state == "idle" 才回，但攻速提到 0.18s 后攻击几乎不停，
	# 永远处于 "attack" 状态 → 体力只出不进，连击必然卡死。
	# 改为：延迟结束后「除格挡外」都恢复（攻击后摇期间也回），
	# 只保留延迟作为"打完一波才回"的节奏感。
	#
	# 【2026-12-07 修】原来格挡期间完全不回复，导致玩家"挡了一次之后再也挡不了"：
	# 格挡本身不消耗体力，但也不回复；一旦攻击/冲刺把体力打到 3 以下
	# （MIN_BLOCK_STAMINA），就永久失去格挡能力，只能站着等。
	# 现在：格挡期间按 40% 速度回复——举盾时体力恢复慢，但不会彻底断供。
	if _stamina_delay > 0.0:
		_stamina_delay = maxf(0.0, _stamina_delay - delta)
	elif stamina < MAX_STAMINA:
		var before := int(stamina)
		var rate := STAMINA_REGEN * (BLOCK_REGEN_MULT if blocking else 1.0)
		stamina = minf(MAX_STAMINA, stamina + rate * delta)
		if int(stamina) != before:
			stats_changed.emit()

	match _state:
		"attack":
			# 判定窗口：前摇之后、后摇之前，每帧检测（扇形/范围）
			# M1-A：帧时长改为当前武器的攻速换算值（_atk_windup/_atk_active/_atk_recover）
			if _t >= _atk_windup and _t < _atk_windup + _atk_active:
				_swing_active()
			if _t >= _atk_windup + _atk_active + _atk_recover:
				_state = "idle"
				_t = 0.0
				_pending_skill = false
				_charged_atk = false
				_charged_guard = 0.0
				_pending_crit = false
				_swing_hits.clear()
		"dash":
			# M1-A 词条「冲刺伤害」：冲刺路径每帧检测一次范围伤害（同实例去重）
			_dash_active()
			if _t >= DASH_TIME:
				_state = "idle"
				_t = 0.0
		"hurt":
			if _t >= HURT_TIME:
				_state = "idle"
				_t = 0.0

	# 状态机之后统一同步动画（不改状态机，只反映当前状态）
	_sync_state_anim()

## 按当前状态切动画（场景架构重构 §4.5）
func _sync_state_anim() -> void:
	if dead:
		_set_anim("death")
		return
	match _state:
		"attack": _set_anim("attack")
		"dash":
			# 冲刺没有专门动画，用 walk 表示位移
			_set_anim("walk")
		"hurt": _set_anim("hurt")
		_:
			if blocking:
				_set_anim("block")
			elif velocity.length() > 10.0:
				_set_anim("walk")
			else:
				_set_anim("idle")

func _update_blocking() -> void:
	_was_blocking = blocking
	# 格挡不再要求 state=="idle"。
	# 原来写死 idle，导致"一边走一边格挡"完全失效——玩家一直在移动，
	# 状态是 walk，右键按下去根本没反应（这就是"格挡没了"的原因）。
	# 现在：只要不在攻击/受击/冲刺/死亡，就能格挡（含行走中）。
	var can_block := _state != "attack" and _state != "hurt" \
		and _state != "dash" and _state != "dead" and not dead
	# 滞回：已经在格挡时用更低的门槛，避免"体力临界 + 长按右键"时
	# 格挡/取消每帧来回闪（体力刚回一点就挡上、一挡又不回、掉了又取消）。
	var need := MIN_BLOCK_STAMINA
	if _was_blocking:
		need = MIN_BLOCK_STAMINA * 0.5
	blocking = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) \
		and can_block and stamina > need and not _challenge_block_disabled
	if blocking and not _was_blocking:
		_block_elapsed = 0.0
	if blocking:
		_block_elapsed += get_physics_process_delta_time()

func _update_movement(delta: float) -> void:
	match _state:
		"dash":
			velocity = _dash_dir * DASH_SPEED
		"attack", "hurt":
			velocity = velocity.move_toward(Vector2.ZERO, SPEED * 6.0 * delta)
		_:
			var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
			# 朝向优先级：鼠标 > 锁定目标 > 移动方向
			#
			# 原来这里只要按方向键就把 facing 设成输入方向，
			# 导致"一边走一边打"时攻击永远朝最后按的方向键，根本不对准鼠标
			# ——这是玩家反馈"攻击方向一直朝一个方向"的根因。
			_face_mouse()   # 鼠标在窗口内时以鼠标为准（内部会判断有效性）
			if input != Vector2.ZERO:
				var spd := BLOCK_SPEED if blocking else SPEED
				spd *= 1.0 + 0.10 * float(int(_boons.get("feather", 0)))   # 祝福「轻身」
				if _charge_hold:
					spd *= CHARGED_MOVE_MULT   # 蓄力期间移速 60%（§2.5 蓄力重击）
				# 移动方向与朝向解耦：走的方向可以跟朝向不同（可倒走、侧移）
				velocity = input.normalized() * spd
			else:
				velocity = Vector2.ZERO
				if not _mouse_recent:
					if is_instance_valid(locked):
						var d: Vector2 = locked.global_position - global_position
						if d.length() > 1.0:
							facing = d.normalized()
				elif is_instance_valid(locked):
					# 鼠标无效（比如窗口外）时退回锁定目标
					var d2: Vector2 = locked.global_position - global_position
					if d2.length() > 1.0:
						facing = d2.normalized()
	move_and_slide()

# ------------------------------------------------------------------
# 动作
# ------------------------------------------------------------------
func try_attack() -> bool:
	if dead or _state != "idle" or stamina < ATK_COST:
		return false
	# 出招瞬间朝向鼠标（与蓄力手感一致）
	_face_mouse()
	stamina -= ATK_COST
	# 普通攻击不设恢复延迟：攻速 0.18s 比延迟还短，若每刀都重置延迟，
	# 体力会永远进不了恢复分支（实测连击利用率卡在 73%、必见底）。
	# 冲刺/技能仍保留延迟，保留"大招后要喘一口"的节奏感。
	_state = "attack"
	_t = 0.0
	_did_swing = false
	_pending_skill = false
	_charged_atk = false
	_charged_guard = 0.0
	_pending_crit = _consume_crit_window()   # M1-A：传世「暴击窗口」在出招瞬间结算
	_refresh_attack_times()                  # M1-A：按当前武器攻速换算本次攻击帧
	_swing_hits.clear()
	stats_changed.emit()
	return true

## 满蓄力重击（§2.5 扩展）：伤害 ×2.5、破防累积 ×2、体力 ×1.8
## 体力不足时优雅降级为普通攻击（不吞输入、不会卡住玩家）
func try_charged_attack() -> bool:
	if dead or _state != "idle":
		return false
	if stamina < CHARGED_ATK_COST:
		if stamina < ATK_COST:
			return false
		return try_attack()   # 体力只够普通攻击：降级，避免"按了没反应"
	_face_mouse()             # 蓄力重击同样朝向鼠标
	stamina -= CHARGED_ATK_COST
	_stamina_delay = STAMINA_DELAY
	_state = "attack"
	_t = 0.0
	_did_swing = false
	_pending_skill = false
	_charged_atk = true
	_charged_guard = GUARD_HIT_BASE * CHARGED_GUARD_MULT
	_pending_crit = _consume_crit_window()
	_refresh_attack_times()
	_swing_hits.clear()
	stats_changed.emit()
	return true

func try_dash() -> bool:
	if dead or _state != "idle" or stamina < DASH_COST or dash_cd > 0.0:
		return false
	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	_dash_dir = input.normalized() if input != Vector2.ZERO else facing
	stamina -= DASH_COST
	_stamina_delay = STAMINA_DELAY
	dash_cd = DASH_CD
	_invul = maxf(_invul, DASH_IFRAMES)
	_dash_iframes = DASH_IFRAMES
	_state = "dash"
	_t = 0.0
	_dash_hit = true                        # M1-A 词条「冲刺伤害」：本次冲刺可结算
	_dash_hits.clear()
	stats_changed.emit()
	return true

## 合并轮：挑战变体（设计书 §3.4）。
## 设计书说变体「成本极低（改规则参数）」—— 所以只改几个运行时开关，
## 不碰任何战斗逻辑（攻击判定、受击结算、状态机全部原样）。
var _challenge_block_disabled := false
var _challenge_skill_disabled := false
var _challenge_stamina_mult := 1.0
var _challenge_damage_mult := 1.0
var _challenge_weapon_lock := false

func apply_challenge(cid: String) -> void:
	var C = load("res://scripts/challenge.gd")
	if C == null:
		return
	_challenge_block_disabled = bool(C.flag(cid, "block_disabled"))
	_challenge_skill_disabled = bool(C.flag(cid, "skill_disabled"))
	_challenge_stamina_mult = float(C.effect(cid, "stamina_max_mult", 1.0))
	_challenge_damage_mult = float(C.effect(cid, "damage_mult", 1.0))
	_challenge_weapon_lock = bool(C.flag(cid, "weapon_lock"))
	if _challenge_stamina_mult != 1.0:
		stamina = clampf(stamina * _challenge_stamina_mult, 0.0, MAX_STAMINA)
	stats_changed.emit()

## 变体后的有效体力上限（UI 画条用）
func effective_max_stamina() -> float:
	return MAX_STAMINA * _challenge_stamina_mult

func try_skill() -> bool:
	if _challenge_skill_disabled:
		return false       # 挑战变体「禁技能」：整局封掉
	if dead or _state != "idle" or stamina < SKILL_COST or skill_cd > 0.0:
		return false
	stamina -= SKILL_COST
	_stamina_delay = STAMINA_DELAY
	skill_cd = SKILL_CD
	_skill_t = SKILL_CAST
	_state = "attack"
	_t = 0.0
	_did_swing = false
	_pending_skill = true
	_pending_crit = _consume_crit_window()
	_refresh_attack_times()
	_swing_hits.clear()
	stats_changed.emit()
	return true

## R：对 broken 敌人 50 距离内处决（秒杀）
## M1-A：处决后接词条「处决回血」/ 传世「处决重置」/ 砍刀处决溅射（execute_mult）
func try_execute() -> bool:
	if dead:
		return false
	var best: Node2D = null
	var best_d := EXEC_RANGE
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		if not bool(e.get("broken")):
			continue
		var d: float = global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	if best == null:
		return false
	var at: Vector2 = best.global_position
	_sfx("execute")       # 处决：最重的音
	# 处决动作表现（2026-12-15）：一瞬间的斩击弧 + 命中爆闪 + 火星，纯表现不影响判定。
	ExecuteFx.spawn(get_parent(), global_position, at)
	best.call("execute")
	# 处决闪白 + 最强顿帧（juice 由 battle 注入）
	if _juice != null and is_instance_valid(_juice):
		_juice.call("flash")
		_juice.call("hitstop_tier", "execute")
	executed.emit(best)
	_on_execute_performed(at)
	return true

func _toggle_lock() -> void:
	if is_instance_valid(locked):
		locked = null
		return
	var best: Node2D = null
	var best_d := LOCK_RANGE
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		var d: float = global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	locked = best

# ------------------------------------------------------------------
# 攻击判定（判定窗口内每帧跑，命中实例去重）
# ------------------------------------------------------------------
func _swing_active() -> void:
	if not _did_swing:
		_did_swing = true
		_slash_t = ATK_ACTIVE + 0.06
		_sfx("attack")    # 出刀音效（每次挥击只响一次）

	var is_skill := _pending_skill
	var is_charged := _charged_atk and not is_skill
	# M1-A：半径/伤害/扇形全部来自当前武器（技能斩仍用固定 SKILL_* 常量）
	var radius := SKILL_RADIUS if is_skill else _atk_range
	var dmg := SKILL_DAMAGE if is_skill else _atk_damage
	if is_charged:
		# 伤害 ×2.5，随武器品质放大；祝福「碾石」：蓄力重击再 +25%/层
		dmg = int(round(float(_atk_damage) * (CHARGED_DAMAGE_MULT + 0.25 * float(_boon_charge))))
		radius = _atk_range + 6.0                                   # 重击范围略大，手感更"重"
	dmg = _modify_outgoing_damage(dmg, is_skill)                    # 连击加攻 / 背水 / 暴击窗口

	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e in _swing_hits:
			continue
		var to: Vector2 = e.global_position - global_position
		var dist := to.length()
		var body_r := 8.0
		if e is CollisionObject2D:
			body_r = 10.0
		if dist > radius + body_r:
			continue
		if not is_skill and dist > 0.001:
			if absf(facing.angle_to(to.normalized())) > _atk_half_arc:
				continue
		_swing_hits.append(e)
		var was_killed := false
		var had_hp := 0
		if "hp" in e:
			had_hp = int(e.get("hp"))
		if e.has_method("take_damage"):
			e.call("take_damage", dmg, global_position)
		if "hp" in e and is_instance_valid(e):
			was_killed = int(e.get("hp")) <= 0
		# 打击感：击退 + 分级顿帧（由 battle.gd 注入的 _juice 提供）
		_juice_hit(e, is_charged)
		# 命中反馈（2026-12-16）：伤害数字 + 火花 + 冲击环；沿击打方向偏移
		var kind := "hit"
		if is_skill:
			kind = "skill"
		elif is_charged:
			kind = "charged"
		_spawn_hit_feedback(e, dmg, kind, was_killed)
		# M1-A：命中后词条结算（流血 / 电击 / 连击计数）
		_on_hit_affixes(e, to, is_skill)
		# 蓄力重击的额外破防累积（§2.5「长按左键蓄力破防」）：
		# 走 enemy.add_guard 这条既有通道，不新增 battle.gd 依赖
		# M1-A：破防值再乘武器破防倍率（长棍 ×1.5 × 词条「破甲」×1.5）
		if is_charged and _charged_guard > 0.0 and e.has_method("add_guard"):
			e.call("add_guard", _charged_guard * _guard_mult, global_position)

	# 攻击也能打碎可破坏掩体（§2.7）
	for b in get_tree().get_nodes_in_group("breakables"):
		if not is_instance_valid(b) or b in _swing_hits:
			continue
		var to2: Vector2 = b.global_position - global_position
		if to2.length() > radius + 18.0:
			continue
		if not is_skill and to2.length() > 0.001:
			if absf(facing.angle_to(to2.normalized())) > _atk_half_arc:
				continue
		_swing_hits.append(b)
		if b.has_method("hit_breakable"):
			b.call("hit_breakable", dmg)

	# Q 技能可以斩掉范围内的敌方弹丸（范围斩的战术价值）
	if is_skill:
		for bl in get_tree().get_nodes_in_group("bullets"):
			if not is_instance_valid(bl) or bl in _swing_hits:
				continue
			if not bool(bl.get("hostile")):
				continue
			if global_position.distance_to(bl.global_position) > radius + 6.0:
				continue
			_swing_hits.append(bl)
			bl.queue_free()

## 2026-12-16：在敌人身上生成命中反馈（伤害数字/火花/冲击环），并加方向性震屏。
## 暴击（完美格挡后的必暴窗口）→ kind=crit；击杀 → 更大冲击（数字仍按本次伤害显示）。
func _spawn_hit_feedback(e: Node2D, dmg: int, kind: String, killed: bool) -> void:
	if not is_inside_tree() or not is_instance_valid(e):
		return
	var at: Vector2 = e.global_position + Vector2(0.0, -8.0)
	var dir: Vector2 = at - (global_position + Vector2(0.0, -8.0))
	if dir.length_squared() < 0.0001:
		dir = facing
	var feed_kind := kind
	if _pending_crit and kind == "hit":
		feed_kind = "crit"
	if killed and feed_kind == "hit":
		feed_kind = "crit"
	# 同帧多个命中用小幅随机错开，避免数字叠在一起
	var jitter := Vector2(randf_range(-4.0, 4.0), randf_range(-2.0, 2.0))
	HitFeedback.spawn(get_parent(), at, dmg, feed_kind, dir.normalized(), jitter)
	# 方向性震屏（比随机圆采样更有「被打飞」的手感）：轻击弱、重击强
	if _juice != null and is_instance_valid(_juice):
		if _juice.has_method("hit_direction"):
			var strength := 3.6 if feed_kind in ["charged", "execute", "crit"] else 1.8
			_juice.call("hit_direction", dir.normalized(), strength, 0.10 if strength > 3.0 else 0.07)

# ------------------------------------------------------------------
# 受击结算
# ------------------------------------------------------------------
## 返回 { ignored, blocked, perfect, damage, guard }
## guard 为本次应累加到攻击者破防槽的数值（格挡成功时才有意义，完美格挡 ×3）
## attacker 为可选第 4 参：完美格挡时对它反伤 PERFECT_COUNTER_DAMAGE 并 emit perfect_counter
## 不传 attacker 时行为与旧版完全一致（battle.gd / trap.gd 现有调用零影响）
func receive_hit(dmg: int, guard_dmg: float, blockable: bool, attacker: Node2D = null) -> Dictionary:
	if dead:
		return {"ignored": true, "blocked": false, "perfect": false, "damage": 0, "guard": 0.0}

	if _invul > 0.0:
		# 冲刺无敌帧内被打到 = 闪避成功 → 返还体力（§2.5）
		if _dash_iframes > 0.0:
			_refund = DODGE_REFUND
			_dash_iframes = 0.0
		return {"ignored": true, "blocked": false, "perfect": false, "damage": 0, "guard": 0.0}

	# 格挡：可格挡的攻击被挡住就**完全免伤**（Minecraft 式举盾）。
	#
	# 【2026-12-07 重做】原来是用武器的 block_reduction 打折（柴刀/长棍 15%、
	# 铁尺 5% 减伤）—— 实测意思是"挡了还吃 85% 伤害"，玩家反馈
	# "格挡着还会受到伤害，这格挡不行"。
	# 现在改成：举盾挡住 = 0 伤害。代价放在别处：
	#   · 格挡时移速只有 70%
	#   · 只有"可格挡"的攻击能挡（红色/紫色攻击必须闪避）
	#   · 连续格挡会累积敌人破防，破了之后敌人僵直给处决窗口
	# 完美格挡（窗口 0.16s 内）额外反伤 + 破防值 ×1.5。
	if blockable and blocking:
		var perfect := _block_elapsed <= PERFECT_WINDOW
		var taken := 0          # 举盾 = 全免伤
		_sfx("perfect_block" if perfect else "block")   # 音效：完美格挡 / 普通格挡
		stats_changed.emit()
		blocked_hit.emit(perfect)
		# 完美格挡 → 反伤（§2.5「格挡瞬间命中则零伤并反伤」）
		var countered := 0
		if perfect:
			countered = _counter_attack(attacker)
			_on_perfect_block()   # M1-A：传世「暴击窗口」从这里起算
		if hp <= 0:
			_die()
		return {
			"ignored": false,
			"blocked": true,
			"perfect": perfect,
			"damage": taken,
			# 破防值：完美格挡给 1.5 倍，普通格挡 1 倍。
			#
			# 【2026-12-07 修】原来完美格挡是 ×3.0，配上 enemy 的 GUARD_PER_HIT=3.0
			# 就是一次完美格挡给 9 点破防值 —— 野狗(guard_max 6)、自爆兵(4)
			# 直接被一击破防，僵直 2.6 秒完全不动。玩家反馈"格挡之后敌人直接僵直"。
			# 改成 1.5 倍：一次完美格挡给 4.5，野狗要挡两次才破，普通敌人要挡 3 次。
			"guard": guard_dmg * (1.5 if perfect else 1.0),
			"counter": countered,
		}

	# 道具「兴奋剂」代价：限时内受伤加重
	if _vuln_mult > 1.0:
		dmg = int(ceil(float(dmg) * _vuln_mult))
	# 道具「护心镜」：有限次数减伤（减到 0 为止，不会变成回血）
	if _shield_charges > 0 and _shield_reduce > 0:
		dmg = maxi(0, dmg - _shield_reduce)
		_shield_charges -= 1
	hp -= dmg
	_invul = HURT_IFRAMES
	_state = "hurt"
	_t = 0.0
	blocking = false
	if dmg > 0:
		_sfx("hurt")
	stats_changed.emit()
	if hp <= 0:
		_die()
	return {"ignored": false, "blocked": false, "perfect": false, "damage": dmg, "guard": 0.0}

## 完美格挡反伤：对攻击来源取证并结算（attacker 可能已被释放 → 必须 is_instance_valid）
## 返回实际反伤点数（0 表示没有可反伤的目标）
func _counter_attack(attacker: Node2D) -> int:
	if attacker == null or not is_instance_valid(attacker):
		return 0
	if not attacker.has_method("take_damage"):
		return 0
	attacker.call("take_damage", PERFECT_COUNTER_DAMAGE + _boon_riposte, global_position)
	perfect_counter.emit(attacker)
	return PERFECT_COUNTER_DAMAGE + _boon_riposte

## 便捷接口：陷阱/环境伤害（不可格挡）
func apply_damage(amount: int) -> void:
	receive_hit(amount, 0.0, false)

## 打击感：命中敌人时的击退 + 分级顿帧。
## juice 由 battle.gd 通过 set_juice() 注入；没有 juice（如据点场景）时静默跳过。
## 击退距离：普通 8 / 蓄力重击 20（Juice 里有同名常量，这里为了避免耦合不直接引用）。
func _juice_hit(target: Node2D, heavy: bool) -> void:
	# 音效：命中（无论有没有 juice 都要响）
	_sfx("hit")
	if _juice == null or not is_instance_valid(_juice):
		return
	if target == null or not is_instance_valid(target):
		return
	if heavy:
		_juice.call("knockback_heavy", target, global_position)
		_juice.call("hitstop_tier", "break")
		_juice.call("shake_tier", "heavy")
	else:
		_juice.call("knockback_light", target, global_position)
		_juice.call("hitstop_tier", "normal")
		_juice.call("shake_tier", "hit")

## 播一个音效（Sfx 是 autoload；缺失时静默跳过，不崩）
func _sfx(name: String, vol_db: float = 0.0) -> void:
	# 未进场景树时不能查绝对路径（单元测试/工具脚本直接 instantiate 会报
	# "Can't use get_node() with absolute paths from outside the active scene tree"）
	if not is_inside_tree():
		return
	var s := get_node_or_null("/root/Sfx")
	if s != null and s.has_method("play"):
		s.call("play", name, vol_db)

## battle.gd 在 _ready 里注入打击感组件
func set_juice(j) -> void:
	_juice = j

func heal(amount: int) -> void:
	if dead:
		return
	hp = mini(get_max_hp(), hp + amount)
	stamina = minf(MAX_STAMINA, stamina + 30.0)
	stats_changed.emit()

# ==================================================================
# 道具效果（inventory.gd 的 use_item 会调用这些方法）
# 设计原则：全部是「临时状态」，退出战斗或死亡即清空，不做永久养成。
# ==================================================================

## 止血草：清除流血状态
func clear_bleed() -> void:
	for k in _bleed_timers.keys():
		var tm = _bleed_timers[k]
		if tm is Array:
			for one in tm:
				if is_instance_valid(one) and one is SceneTreeTimer:
					one.time_left = 0.0
	_bleed_timers.clear()

## 兴奋剂：限时攻速加成 + 之后限时受伤加重
func apply_haste(speed_mult: float, duration: float, vuln_mult: float, vuln_duration: float) -> void:
	_haste_mult = maxf(_haste_mult, speed_mult)
	_haste_t = maxf(_haste_t, duration)
	_vuln_mult = vuln_mult
	_vuln_t = duration + vuln_duration

## 烟幕弹：限时内敌人无法锁定
func apply_untargetable(seconds: float) -> void:
	_untargetable_t = maxf(_untargetable_t, seconds)

## 磨刀石：本场战斗武器伤害 +N（累加）
func add_temp_weapon_damage(amount: int) -> void:
	_temp_weapon_dmg += amount
	_apply_weapon()

## 护心镜：接下来 N 次受击减伤
func apply_damage_shield(charges: int, reduction: int) -> void:
	_shield_charges += charges
	_shield_reduce = maxi(_shield_reduce, reduction)

## 护符：死亡时自动复活一次
func apply_revive_charm() -> void:
	_revive_charm = true

func is_blocking() -> bool:
	return blocking

func is_invulnerable() -> bool:
	return _invul > 0.0

## 蓄力中（供 HUD / 表现层查询）
func is_charging() -> bool:
	return _charge_hold

## 蓄力进度 0..1（供 HUD / 表现层查询）
func get_charge_ratio() -> float:
	return _charge_level

# ==================================================================
# M1-A 武器系统（开发总纲 §5 / 数值表 §3）
# 本节全部为新增函数，不改动上方任何既有逻辑；上方的攻击/格挡/受击流程只做了"取值来源"替换。
# ==================================================================

# ---------------- 装备与双武器 ----------------
## 装备武器（默认装到主手并立即生效）
func equip_weapon(weapon: Dictionary) -> void:
	equip_weapon_to_slot(WEAPON_SLOT_MAIN, weapon, true)

## 装到指定槽位；activate=true 时立刻切到该槽
## weapon 传 {} / null 表示清空该槽（清空主手后自动兜底柴刀粗制）
func equip_weapon_to_slot(slot: int, weapon: Dictionary, activate: bool = true) -> void:
	var w := _sanitize_weapon(weapon)
	if slot == WEAPON_SLOT_BACK:
		_weapon_back = w
	else:
		_weapon_main = w
		if _weapon_main.is_empty():
			_weapon_main = WeaponData.default_weapon()   # 主手永不空 → 攻击逻辑永不崩
	if activate and slot == _weapon_slot:
		_apply_weapon()
	elif activate:
		switch_weapon()
	else:
		_apply_weapon()   # 槽位内容变了也要刷新派生数值（当前槽可能就是它）
	weapon_changed.emit(_weapon_slot)
	stats_changed.emit()

## 主手 / 备用互换，切换后立即生效
## 备用槽为空时把当前主手挪到备用、主手回退柴刀粗制（保证永远有一把能用）
func switch_weapon() -> bool:
	if _state != "idle" or blocking or _charge_hold:
		return false   # 出招/格挡/蓄力中不允许换武器，避免判定窗口错乱
	var cur := get_current_weapon()
	if cur.is_empty():
		return false
	if (_weapon_slot == WEAPON_SLOT_MAIN and _weapon_back.is_empty()) \
			or (_weapon_slot == WEAPON_SLOT_BACK and _weapon_main.is_empty()):
		# 另一手是空的：不放任切换到空槽，改为"空手视为柴刀粗制"
		if _weapon_slot == WEAPON_SLOT_MAIN:
			_weapon_back = WeaponData.default_weapon()
		else:
			_weapon_main = WeaponData.default_weapon()
	_weapon_slot = WEAPON_SLOT_BACK if _weapon_slot == WEAPON_SLOT_MAIN else WEAPON_SLOT_MAIN
	_apply_weapon()
	_set_toast("切换到 %s" % WeaponData.display_name(get_current_weapon()))
	weapon_changed.emit(_weapon_slot)
	stats_changed.emit()
	return true

## 当前生效武器（永不为空：无武器时返回柴刀粗制）
func get_current_weapon() -> Dictionary:
	var w := _weapon_back if _weapon_slot == WEAPON_SLOT_BACK else _weapon_main
	if w.is_empty():
		w = WeaponData.default_weapon()
		if _weapon_slot == WEAPON_SLOT_BACK:
			_weapon_back = w
		else:
			_weapon_main = w
	return w

func get_weapon_in_slot(slot: int) -> Dictionary:
	if slot == WEAPON_SLOT_BACK:
		return _weapon_back.duplicate(true) if not _weapon_back.is_empty() else {}
	if _weapon_main.is_empty():
		return WeaponData.default_weapon()
	return _weapon_main.duplicate(true)

func get_weapon_slot() -> int:
	return _weapon_slot

func has_empty_weapon_slot() -> bool:
	return _weapon_main.is_empty() or _weapon_back.is_empty()

## 拾取用的智能装备：有空槽先填空槽；两手都满则替换较弱的一把
## 返回 {"slot": int, "replaced": Dictionary}
func pickup_weapon(weapon: Dictionary) -> Dictionary:
	var w := _sanitize_weapon(weapon)
	if w.is_empty():
		return {"slot": -1, "replaced": {}}
	# M1-D：记一把拾得（死亡结算「拾得 M 把武器」读 GameState.run_weapons_found）
	var gs := get_node_or_null("/root/GameState")
	if gs != null and gs.has_method("record_weapon_found"):
		gs.call("record_weapon_found", 1)
	var replaced: Dictionary = {}
	if _weapon_back.is_empty():
		_weapon_back = w
		_apply_weapon()
		weapon_changed.emit(_weapon_slot)
		stats_changed.emit()
		return {"slot": WEAPON_SLOT_BACK, "replaced": {}}
	# 两手都满：比强弱，弱的那把被换掉
	var cur := get_current_weapon()
	if WeaponData.power_score(w) >= WeaponData.power_score(cur):
		replaced = cur
		if _weapon_slot == WEAPON_SLOT_BACK:
			_weapon_back = w
		else:
			_weapon_main = w
	else:
		replaced = _weapon_back
		_weapon_back = w
	_apply_weapon()
	weapon_changed.emit(_weapon_slot)
	stats_changed.emit()
	return {"slot": _weapon_slot, "replaced": replaced}

## 校验 + 规范化武器数据；非 Dictionary / 空字典 → {}（调用方决定是否兜底）
func _sanitize_weapon(weapon: Variant) -> Dictionary:
	if typeof(weapon) != TYPE_DICTIONARY:
		return {}
	var w: Dictionary = weapon
	if w.is_empty():
		return {}
	# 外部可能只给了 weapon_id/quality_id，这里补全成完整实例
	if not w.has("final_damage") or not w.has("weapon_id"):
		var wid := str(w.get("weapon_id", w.get("id", "")))
		var qid := str(w.get("quality_id", ""))
		if wid != "" and qid != "":
			w = WeaponData.make_instance(wid, qid, w.get("affixes", []),
				WeaponData.get_mechanic_id(w))
		else:
			w = WeaponData.get_weapon(str(w.get("id", "")))
	return w.duplicate(true)

## 把武器数值算进玩家派生变量（伤害/射程/扇形/攻速/格挡/破防/处决）
func _apply_weapon() -> void:
	var w := get_current_weapon()
	if w.is_empty():
		return
	_dash_hit = false
	_dash_hits.clear()
	_atk_range = float(w.get("range", ATK_RANGE))
	# 「范围扩大」：扇形半角 +0.2
	_atk_half_arc = float(w.get("half_arc", ATK_HALF_ARC))
	if WeaponData.has_affix(w, "widen"):
		_atk_half_arc += WeaponData.get_affix_value(w, "widen", "arc_add", 0.2)
	_block_reduction = clampf(float(w.get("block_reduction", BLOCK_MULT)), 0.0, 1.0)
	# 破防倍率：武器自带（长棍 ×1.5）× 词条「破甲」×1.5
	_guard_mult = maxf(0.01, float(w.get("guard_mult", 1.0)))
	if WeaponData.has_affix(w, "armor_break"):
		_guard_mult *= WeaponData.get_affix_value(w, "armor_break", "mult", 1.5)
	_execute_mult = maxf(0.0, float(w.get("execute_mult", 1.0)))
	# 传世「狂怒」：连击达标后攻速 +50%（每次 _apply_weapon 重置，靠 _tick 重算）
	_rage_speed_mult = 1.0
	_refresh_attack_times()
	# M1-D：武器变了就同步到背包（背包进存档 → 主手/备用跟着存档走）
	_sync_weapons_to_inventory()

## M1-D 新增：把玩家手上的两把武器同步给 GameState.inventory（背包/存档看到的武器格）
## 单向同步（player 为真相来源）；没有 GameState / 没有 inventory 时静默跳过。
## 只在内容真的变化时才写，避免每次 _apply_weapon() 都触发两次存档回写。
func _sync_weapons_to_inventory() -> void:
	# 未进场景树时（单元测试/工具脚本直接 instantiate）不能查绝对路径，
	# 否则报 "Can't use get_node() with absolute paths from outside the active scene tree"
	if not is_inside_tree():
		return
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not ("inventory" in gs):
		return
	var inv = gs.get("inventory")
	if inv == null or not inv.has_method("set_weapon") or not inv.has_method("get_weapon"):
		return
	if _same_weapon(inv.call("get_weapon", WEAPON_SLOT_MAIN), _weapon_main):
		return
	inv.call("set_weapon", WEAPON_SLOT_MAIN, _weapon_main.duplicate(true))
	inv.call("set_weapon", WEAPON_SLOT_BACK, _weapon_back.duplicate(true))

## 两把武器是否等价（比较 id 即可：同 id = 同"武器 × 品质"，_compose 是确定性的）
func _same_weapon(a: Variant, b: Dictionary) -> bool:
	if typeof(a) != TYPE_DICTIONARY:
		return false
	var ad: Dictionary = a
	if ad.is_empty() and b.is_empty():
		return true
	if ad.is_empty() != b.is_empty():
		return false
	return str(ad.get("id", "")) == str(b.get("id", ""))

## 重算本次攻击帧时长 + 基础伤害（攻速是相对倍率，柴刀 1.0 为基准）
func _refresh_attack_times() -> void:
	var w := get_current_weapon()
	if w.is_empty():
		_atk_windup = ATK_WINDUP
		_atk_active = ATK_ACTIVE
		_atk_recover = ATK_RECOVER
		_atk_damage = ATK_DAMAGE
		return
	# 传世「狂怒」：连击 ≥ 阈值 → 额外攻速倍率
	_rage_speed_mult = 1.0
	if WeaponData.has_mechanic(w, "rage"):
		var need := int(WeaponData.get_mechanic_value(w, "combo_threshold", 20.0))
		if _combo >= need:
			_rage_speed_mult = WeaponData.get_mechanic_value(w, "speed_mult", 1.5)
	var times := WeaponData.attack_times(w, _rage_speed_mult)
	_atk_windup = float(times.get("windup", ATK_WINDUP))
	_atk_active = float(times.get("active", ATK_ACTIVE))
	_atk_recover = float(times.get("recover", ATK_RECOVER))
	# 祝福「刃锋」近战伤害 +1/层；「疾风」攻速 +15%/层（直接缩攻击帧时长）
	var dmg_bonus := int(_boons.get("blade", 0))
	_atk_damage = maxi(1, int(w.get("final_damage", ATK_DAMAGE)) + _temp_weapon_dmg + dmg_bonus + _meta_dmg_bonus)
	var wind := float(int(_boons.get("wind", 0)))
	if wind > 0.0:
		var k := 1.0 / (1.0 + 0.15 * wind)
		_atk_windup *= k
		_atk_active *= k
		_atk_recover *= k

## 当前武器攻速倍率（含词条「攻速提升」与传世「狂怒」），仅供 HUD / 测试
func get_attack_speed_mult() -> float:
	var w := get_current_weapon()
	if w.is_empty():
		return 1.0
	var base := float(WeaponData.attack_times(w, _rage_speed_mult).get("speed", 1.0))
	# 道具「兴奋剂」的攻速加成（临时，脱战时自动失效）
	return base * _haste_mult * (1.0 + 0.15 * float(int(_boons.get("wind", 0))))

## 当前武器一套攻击的总帧时长（供测试/表现层）
func get_attack_total_time() -> float:
	return _atk_windup + _atk_active + _atk_recover

## 换武器提示（供 _draw / HUD 取用）
func get_toast_text() -> String:
	return _toast_text if _toast_t > 0.0 else ""

func get_combo() -> int:
	return _combo

func get_crit_window_left() -> float:
	return _crit_window

func _set_toast(text: String) -> void:
	_toast_text = text
	_toast_t = TOAST_TIME

## 供外部（掉落物 / HUD）设置提示文字
func set_toast_text(text: String) -> void:
	_set_toast(text)

# ---------------- 词条 / 传世机制的每帧状态 ----------------
func _tick_weapon_timers(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t = maxf(0.0, _toast_t - delta)
		if _toast_t <= 0.0:
			_toast_text = ""
	if _crit_window > 0.0:
		_crit_window = maxf(0.0, _crit_window - delta)
	# 连击断档：超过 COMBO_TIMEOUT 无命中则清零
	if _combo > 0:
		_combo_timer = maxf(0.0, _combo_timer - delta)
		if _combo_timer <= 0.0:
			_set_combo(0)
		# 祝福「回春」：连击/连杀节奏在线时缓慢回血（每 4 秒最多 1 次）
		var spring := int(_boons.get("spring", 0))
		if spring > 0 and _combo >= 3 and hp < get_max_hp():
			_spring_acc += delta
			if _spring_acc >= 4.0 / float(spring):
				_spring_acc = 0.0
				hp = mini(get_max_hp(), hp + 1)
				stats_changed.emit()
	# 传世「狂怒」：连击跨过阈值时刷新攻速
	if WeaponData.has_mechanic(get_current_weapon(), "rage"):
		var need := int(WeaponData.get_mechanic_value(get_current_weapon(), "combo_threshold", 20.0))
		var want := WeaponData.get_mechanic_value(get_current_weapon(), "speed_mult", 1.5) \
			if _combo >= need else 1.0
		if not is_equal_approx(want, _rage_speed_mult):
			_refresh_attack_times()

func _set_combo(v: int) -> void:
	if v == _combo:
		return
	_combo = v
	_combo_timer = COMBO_TIMEOUT
	combo_changed.emit(_combo)
	_refresh_attack_times()

## 连击加攻阈值（没有该词条时返回一个极大值，等价于"永不触发"）
func _weapon_combo_threshold() -> int:
	var w := get_current_weapon()
	if not WeaponData.has_affix(w, "combo_power"):
		return 1 << 30
	return maxi(1, int(WeaponData.get_affix_value(w, "combo_power", "per", 5.0)))

## 出招瞬间消耗「暴击窗口」：返回本次是否必定暴击
func _consume_crit_window() -> bool:
	if _crit_window <= 0.0:
		return false
	if not WeaponData.has_mechanic(get_current_weapon(), "crit_window"):
		return false
	_crit_window = 0.0
	return true

func _on_perfect_block() -> void:
	var w := get_current_weapon()
	if WeaponData.has_mechanic(w, "crit_window"):
		_crit_window = WeaponData.get_mechanic_value(w, "crit_window", 2.0)

## 出招伤害修正：连击加攻 / 背水 / 暴击窗口
func _modify_outgoing_damage(dmg: int, is_skill: bool) -> int:
	var w := get_current_weapon()
	if w.is_empty():
		return maxi(1, dmg)
	var out := float(dmg)
	# 词条「连击加攻」：连击每 5 段 +1 伤害
	if WeaponData.has_affix(w, "combo_power"):
		var per := maxi(1, int(WeaponData.get_affix_value(w, "combo_power", "per", 5.0)))
		var add := int(WeaponData.get_affix_value(w, "combo_power", "damage", 1.0))
		out += float((_combo / per) * add)
	# 祝福「叠浪」：连击每 5 段近战伤害 +1（每层最高 +3）；技能斩不计
	if _boon_combo > 0 and not is_skill and _combo >= 5:
		out += float(mini(3, (_combo / 5) * _boon_combo))
	# 传世「背水」：HP ≤ 2 时伤害 ×3
	if WeaponData.has_mechanic(w, "last_stand"):
		var thr := int(WeaponData.get_mechanic_value(w, "hp_threshold", 2.0))
		if hp <= thr:
			out *= WeaponData.get_mechanic_value(w, "mult", 3.0)
	# 传世「暴击窗口」：完美格挡后 2 秒内必定暴击（本函数内已由 _pending_crit 标记）
	if _pending_crit:
		out *= WeaponData.get_mechanic_value(w, "mult", 2.0)
	# 技能斩不走连击加成（技能是 AOE，避免叠加过强）
	if is_skill:
		out = float(mini(int(out), maxi(SKILL_DAMAGE, _atk_damage)))
	return maxi(1, int(round(out)))

## 命中后的词条结算：连击计数 / 流血 / 电击麻痹
func _on_hit_affixes(enemy: Node, to: Vector2, is_skill: bool) -> void:
	var w := get_current_weapon()
	if w.is_empty():
		return
	_set_combo(_combo + 1)
	# 词条「流血」：命中后 2 秒持续伤害（每秒 1），走敌人既有 take_damage 通道
	# 同一敌人不叠加多层：重复命中只"刷新"持续时间（否则连击快时流血会失控）
	if WeaponData.has_affix(w, "bleed") and not is_skill:
		var ticks := int(WeaponData.get_affix_value(w, "bleed", "ticks", 2.0))
		var interval := maxf(0.05, WeaponData.get_affix_value(w, "bleed", "interval", 1.0))
		var bdmg := maxi(1, int(WeaponData.get_affix_value(w, "bleed", "damage", 1.0)))
		if ticks > 0 and is_instance_valid(enemy):
			_start_bleed(enemy, ticks, interval, bdmg)
	# 词条「电击」：命中 15% 概率麻痹 0.5s（不强依赖敌人接口）
	if WeaponData.has_affix(w, "shock"):
		var chance := WeaponData.get_affix_value(w, "shock", "chance", 0.15)
		if randf() < chance and is_instance_valid(enemy):
			_apply_stun(enemy, WeaponData.get_affix_value(w, "shock", "stun_time", 0.5))
	# 命中方向可用于表现层（保留参数语义）
	if to == Vector2.INF:
		pass

## 流血：定时器逐跳结算（敌人被击杀后自动停）
## 注意：定时器回调只持有 InstanceID（int），不持有对象引用。
## 直接 bind 对象在敌人 queue_free 后会让引擎在信号派发时报
## "Cannot convert argument 1 from Object to Object"，因此这里一律走 instance_from_id。
func _start_bleed(enemy: Node, ticks: int, interval: float, dmg: int) -> void:
	var tree := get_tree()
	if tree == null or not is_instance_valid(enemy):
		return
	var eid := enemy.get_instance_id()

	# 刷新机制：同一敌人已有流血 -> 先取消旧定时器，再挂新的（不叠层）
	if _bleed_timers.has(eid):
		for old in _bleed_timers[eid]:
			if old != null and is_instance_valid(old):
				old.timeout.disconnect()
		_bleed_timers.erase(eid)

	var mine: Array = []
	for i in ticks:
		var t := tree.create_timer(interval * float(i + 1))
		t.timeout.connect(_bleed_tick.bind(eid, dmg, t))
		mine.append(t)
	_bleed_timers[eid] = mine

func _bleed_tick(enemy_id: int, dmg: int, timer: SceneTreeTimer) -> void:
	# 定时器到期后从刷新表里摘掉自己
	if _bleed_timers.has(enemy_id):
		var arr: Array = _bleed_timers[enemy_id]
		arr.erase(timer)
		if arr.is_empty():
			_bleed_timers.erase(enemy_id)

	var enemy: Object = instance_from_id(enemy_id)
	if enemy == null or not is_instance_valid(enemy):
		return
	if enemy.has_method("take_damage"):
		enemy.call("take_damage", dmg, global_position)

## 电击麻痹：优先调用敌人自身的麻痹接口，没有则减速兜底（不改 enemy.gd）
func _apply_stun(enemy: Node, stun_time: float) -> void:
	if enemy.has_method("apply_stun"):
		enemy.call("apply_stun", stun_time)
		return
	if "speed" in enemy:
		var cur := float(enemy.get("speed"))
		if cur > 1.0:
			enemy.set("speed", cur * 0.35)
			var tree := get_tree()
			if tree != null:
				var t := tree.create_timer(maxf(0.05, stun_time))
				t.timeout.connect(_restore_enemy_speed.bind(enemy.get_instance_id(), cur))

func _restore_enemy_speed(enemy_id: int, speed: float) -> void:
	var enemy: Object = instance_from_id(enemy_id)
	if enemy == null or not is_instance_valid(enemy):
		return
	if "speed" in enemy:
		enemy.set("speed", speed)

## 词条「冲刺伤害」：冲刺路径每帧对周围敌人结算 1 伤害（去重）
func _dash_active() -> void:
	if not _dash_hit:
		return
	var w := get_current_weapon()
	if w.is_empty():
		return
	# 祝福「掠影」：冲刺路径对擦过的敌人造成伤害（每层 +2），不依赖武器词条
	var dish := get_tree().get_nodes_in_group("enemies")
	if _boon_dash > 0:
		var br := DASH_HIT_RADIUS + 3.0
		for e in dish:
			if not is_instance_valid(e) or e in _dash_hits:
				continue
			if global_position.distance_to(e.global_position) > br + 10.0:
				continue
			_dash_hits.append(e)
			if e.has_method("take_damage"):
				e.call("take_damage", 2 * _boon_dash, global_position)
			if is_inside_tree():
				HitFeedback.spawn(get_parent(), e.global_position + Vector2(0, -8), 2 * _boon_dash, "hit", _dash_dir if _dash_dir != Vector2.ZERO else facing, Vector2(randf_range(-3, 3), -3))
	if not WeaponData.has_affix(w, "dash_damage"):
		return
	var radius := WeaponData.get_affix_value(w, "dash_damage", "radius", DASH_HIT_RADIUS)
	var dmg := maxi(1, int(WeaponData.get_affix_value(w, "dash_damage", "damage", 1.0)))
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e in _dash_hits:
			continue
		if global_position.distance_to(e.global_position) > radius + 10.0:
			continue
		_dash_hits.append(e)
		if e.has_method("take_damage"):
			e.call("take_damage", dmg, global_position)
		if is_inside_tree():
			HitFeedback.spawn(get_parent(), e.global_position + Vector2(0, -8), dmg, "hit", _dash_dir if _dash_dir != Vector2.ZERO else facing, Vector2(randf_range(-3, 3), -3))

## 处决后的武器结算：处决回血 / 处决重置 / 砍刀处决溅射
func _on_execute_performed(at: Vector2) -> void:
	var w := get_current_weapon()
	if w.is_empty():
		return
	# 词条「处决回血」：回复 2 HP（复用 heal，保持体力回复逻辑一致）
	if WeaponData.has_affix(w, "exec_heal"):
		heal(maxi(1, int(WeaponData.get_affix_value(w, "exec_heal", "heal", 2.0))))
	# 祝福「断头台」：处决回血 +1/层（再额外回一点体力，奖励贴脸风险）
	if _boon_exec > 0:
		heal(_boon_exec)
		stamina = minf(MAX_STAMINA, stamina + 20.0 * float(_boon_exec))
		stats_changed.emit()
	# 传世「处决重置」：重置技能 CD
	if WeaponData.has_mechanic(w, "exec_reset"):
		skill_cd = 0.0
		stats_changed.emit()
	# 砍刀处决加成：execute_mult > 1 时对周围敌人溅射（execute_mult-1 倍的伤害）
	if _execute_mult > 1.0:
		var splash := maxi(1, int(round(float(_atk_damage) * (_execute_mult - 1.0))))
		for e in get_tree().get_nodes_in_group("enemies"):
			if not is_instance_valid(e):
				continue
			if at.distance_to(e.global_position) > EXEC_SPLASH_RANGE:
				continue
			if e.has_method("take_damage"):
				e.call("take_damage", splash, at)

## 武器摘要（供 HUD / 调试）
func get_weapon_summary() -> String:
	var cur := get_current_weapon()
	var main_w := get_weapon_in_slot(WEAPON_SLOT_MAIN)
	var back_w := get_weapon_in_slot(WEAPON_SLOT_BACK)
	var affixes: Array = cur.get("affixes", [])
	var tags: Array = []
	for a in affixes:
		var ad := WeaponData.get_affix(str(a))
		if not ad.is_empty():
			tags.append(str(ad.get("name", a)))
	var mech: Dictionary = cur.get("mechanic", {})
	if not mech.is_empty():
		tags.append("【%s】" % str(mech.get("name", "")))
	var tag_str := ""
	if not tags.is_empty():
		tag_str = " +" + "+".join(tags)
	return "[%s]%s 伤害%d 攻速%.2fx%s | 主:%s 备:%s" % [
		"主" if _weapon_slot == WEAPON_SLOT_MAIN else "备",
		WeaponData.display_name(cur), _atk_damage, get_attack_speed_mult(), tag_str,
		WeaponData.display_name(main_w),
		WeaponData.display_name(back_w) if not back_w.is_empty() else "空",
	]

func _die() -> void:
	if dead:
		return
	# 道具「护符」：死亡时自动复活一次（用完即失效，不会无限复活）
	if _revive_charm:
		_revive_charm = false
		hp = maxi(1, get_max_hp() / 2)
		_invul = 1.5
		_state = "idle"
		_toast_text = "护符碎裂，你活了下来"
		_toast_t = TOAST_TIME
		stats_changed.emit()
		return
	dead = true
	_state = "dead"
	velocity = Vector2.ZERO
	remove_from_group("player")
	if _sprite:
		_sprite.color = Color(0.35, 0.35, 0.4, 1.0)
	# M1-D（§5.5 死亡只保留传世）：先把本局结算写进 GameState，再发 died 信号，
	# 这样 battle.gd 收到 died 时，结算数据（最远到达/击杀/拾得武器/保留传世）已经就绪，
	# battle.gd 只需要转发信号、不必改 _finish() 等既有逻辑。
	_settle_death_to_state()
	died.emit()

## M1-D 新增：把死亡结算交给 GameState（粗制/优良全清、传世保留一把、写档）
## 没有 GameState（纯 player.tscn 单跑）时静默跳过，不崩。
func _settle_death_to_state() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method("settle_run_death"):
		return
	if has_method("get_weapon_in_slot"):
		gs.call("settle_run_death", get_weapon_in_slot(WEAPON_SLOT_MAIN),
			get_weapon_in_slot(WEAPON_SLOT_BACK))
	else:
		gs.call("settle_run_death", _weapon_main.duplicate(true),
			_weapon_back.duplicate(true))

# ------------------------------------------------------------------
# 绘制（占位图形：扇形攻击 / 技能圈 / 格挡弧 / 锁定线）
# ------------------------------------------------------------------
func _draw() -> void:
	if dead:
		return

	# ---- 本体与武器已改为 AnimatedSprite2D + 贴图（场景架构重构 §四）----
	# 这里只保留"动态特效"：挥砍扇形 / 技能圈 / 格挡弧 / 锁定线 / 蓄力环。
	# 铁律：碰撞体、速度、攻击帧、状态机全部不变，只换绘制方式。
	# 无敌帧闪烁：用动画节点的 modulate 实现（不改状态机）
	if _anim_sprite != null:
		if _invul > 0.0:
			_anim_sprite.modulate.a = 0.45 if int(_invul * 20.0) % 2 == 0 else 0.9
		else:
			_anim_sprite.modulate.a = 1.0
		# 朝向：左右翻转（像素游戏惯例）
		_anim_sprite.flip_h = facing.x < -0.1

	# 2026-12-16 刀光重做：弧形斩击带（随时间扫过的弧 + 外缘亮线 + 内缘渐变拖尾）
	# 普通（青白）/ 蓄力重击（琥珀金橙，更宽更亮）/ 技能斩（紫，整圈弧带）
	if _slash_t > 0.0:
		if _pending_skill:
			pass   # 技能由下面整圈弧表现
		elif _charged_atk:
			_draw_slash_band(facing.angle(), _atk_half_arc, _atk_range + 6.0,
				_slash_t / (_atk_active + 0.06), Color(1.0, 0.72, 0.28, 1.0), 1.35, true)
		else:
			_draw_slash_band(facing.angle(), _atk_half_arc, _atk_range,
				_slash_t / (_atk_active + 0.06), Color(0.62, 0.96, 1.0, 1.0), 1.0, false)

	# 技能范围圈（整圈旋转弧带 + 细环）
	if _skill_t > 0.0:
		var k2 := clampf(_skill_t / SKILL_CAST, 0.0, 1.0)
		_draw_slash_band(facing.angle(), PI, SKILL_RADIUS, k2, Color(0.78, 0.58, 1.0, 1.0), 1.2, true)
		draw_arc(Vector2.ZERO, SKILL_RADIUS, 0.0, TAU, 32,
			Color(0.72, 0.5, 1.0, 0.45 * k2), 1.0)

## 弧形斩击带：以 base 为中心、±half 的扇形范围内画一段「从起手边到收刀边」扫过的月牙形刀光。
## progress 0→1 是刀光从出现到消散的阶段（1 = 刚出手，接近 0 = 即将消失）。
## 形状：外弧（半径 R，亮主线）+ 内弧（半径 lerp(R, R*0.55) 的渐变带，越往内越透明）+ 拖尾残影。
## wide=true（蓄力/技能）时带更厚、更亮，外侧再叠一条细亮线。
func _draw_slash_band(base: float, half: float, radius: float, progress: float, col: Color, thick: float = 1.0, wide: bool = false) -> void:
	var p := clampf(progress, 0.0, 1.0)
	var sweep := lerpf(0.35, 1.0, clampf(1.0 - p, 0.0, 1.0))   # 挥出后弧带收窄成残影
	var inner_ratio := 0.56 if not wide else 0.44
	var steps := 22
	var outer: Array = []
	var inner: Array = []
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var a := base - half + 2.0 * half * (t * sweep) - half * (1.0 - sweep) * 0.5
		# 起手端（t=0）较细、收刀端（t=1）最亮最厚：模拟刀锋扫过
		var taper := 0.35 + 0.65 * t
		var r_out := radius
		var r_in := radius * lerpf(1.0, inner_ratio, taper)
		outer.append(Vector2(cos(a), sin(a)) * r_out)
		inner.append(Vector2(cos(a), sin(a)) * r_in)
	var band := PackedVector2Array()
	for o in outer:
		band.append(o)
	for i in range(inner.size() - 1, -1, -1):
		band.append(inner[i])
	if band.size() >= 3:
		# 主体：半透明青（或金色）带
		draw_colored_polygon(band, Color(col.r, col.g, col.b, (0.30 if not wide else 0.42) * (0.35 + 0.65 * p)))
	# 外缘主亮线：沿外弧从起手到收刀由暗到亮
	for i in range(steps):
		var t0 := float(i) / float(steps)
		var a0 := base - half + 2.0 * half * (t0 * sweep) - half * (1.0 - sweep) * 0.5
		var a1 := base - half + 2.0 * half * ((t0 + 1.0 / float(steps)) * sweep) - half * (1.0 - sweep) * 0.5
		var rr := radius
		var lw := (2.0 if wide else 1.5) * thick
		var la := (0.35 + 0.65 * t0) * p * (0.95 if wide else 0.85)
		draw_line(Vector2(cos(a0), sin(a0)) * rr, Vector2(cos(a1), sin(a1)) * rr, Color(1.0, 1.0, 1.0, la), lw)
		if wide:
			# 宽刀光：外缘再加一层彩色辉光
			draw_line(Vector2(cos(a0), sin(a0)) * (rr + 1.0), Vector2(cos(a1), sin(a1)) * (rr + 1.0), Color(col.r, col.g, col.b, 0.5 * la), 1.0)
	# 拖尾残影：上一帧位置的一条更暗的弧（只在刚出手时）
	if p > 0.55:
		var trail_a := (p - 0.55) / 0.45
		var ta := base - half + 2.0 * half * sweep - half * (1.0 - sweep) * 0.5 - 0.10
		draw_arc(Vector2.ZERO, radius * 0.96, ta - 0.18, ta + 0.02, 8, Color(col.r, col.g, col.b, 0.25 * trail_a), 1.0)

	# 格挡姿态：完美窗口内为金色
	if blocking:
		var perfect := _block_elapsed <= PERFECT_WINDOW
		var block_col := Color(1.0, 0.95, 0.5, 0.95) if perfect else Color(0.4, 0.8, 1.0, 0.65)
		draw_arc(Vector2.ZERO, 8.0, facing.angle() - 0.9, facing.angle() + 0.9,
			12, block_col, 1.5)

	# 锁定线
	if is_instance_valid(locked):
		draw_line(Vector2.ZERO, locked.global_position - global_position,
			Color(1.0, 0.4, 0.4, 0.22), 1.0)

	# 蓄力进度环（青色 #66fcf1 系）：未满阈值暗青，满蓄力亮青 + 外圈提示
	if _charge_hold and _charge_level > 0.0:
		var full := _charge_level >= 1.0
		var ring_col := Color(0.4, 0.988, 0.945, 0.95) if full else Color(0.4, 0.988, 0.945, 0.5)
		var rad := 6.5
		# 底环：完整一圈暗青，表示"环形槽"
		draw_arc(Vector2.ZERO, rad, 0.0, TAU, 32, Color(0.4, 0.988, 0.945, 0.16), 1.0)
		# 进度弧：从正上方顺时针填充
		draw_arc(Vector2.ZERO, rad, -PI * 0.5, -PI * 0.5 + TAU * _charge_level, 32, ring_col, 1.5)
		if full:
			# 满蓄力：外圈脉冲 + 扇形方向短刺，明确"松开就是重击"
			var pulse := 0.55 + 0.45 * sin(_t * 18.0)
			draw_arc(Vector2.ZERO, rad + 1.5, 0.0, TAU, 32,
				Color(0.4, 0.988, 0.945, 0.35 * pulse), 1.0)
			draw_line(facing * (rad + 0.5), facing * (rad + 3.0),
				Color(0.75, 1.0, 0.98, 0.9 * pulse), 1.0)

	# M1-A：脚下一道品质色环，玩家一眼看出手上武器好坏（白/蓝/金）
	# 8×8 角色尺度下正圆会像个"白项圈"，改成贴地的扁椭圆（俯视角的地面标记）
	var cw := get_current_weapon()
	if not cw.is_empty():
		var qc := WeaponData.quality_color(cw)
		_draw_ground_ring(Vector2(0, 4.5), 3.2, 1.1, Color(qc.r, qc.g, qc.b, 0.75))
		if WeaponData.has_mechanic(cw, "crit_window") and _crit_window > 0.0:
			_draw_ground_ring(Vector2(0, 4.5), 4.2, 1.5, Color(1.0, 0.85, 0.3, 0.8))
		if _combo > 0:
			_draw_combo_count(_combo)

	# M1-A：换武器 / 拾取提示文字（中文字体走 FontUtil）
	if _toast_t > 0.0 and _toast_text != "":
		_draw_toast(_toast_text, _toast_t / TOAST_TIME)

## 贴地的扁椭圆标记（俯视角地面环）。
## 为什么不用 draw_arc：8×8 角色尺度下正圆会像个套在身上的项圈，
## 而且 draw_arc 的线宽按屏幕像素算，缩小后会糊成一块。
## 用扁椭圆多边形更接近"地面上的光斑"。
func _draw_ground_ring(center: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var segs := 14
	for i in segs:
		var a := TAU * float(i) / float(segs)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	pts.append(pts[0])
	draw_polyline(pts, col, 0.6, true)

## 连击数：手上方显示，随连击数提亮
func _draw_combo_count(combo: int) -> void:
	var font := FontUtil.get_font()
	if font == null:
		return
	var txt := "x%d" % combo
	var size := 12
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := Vector2(-w * 0.5, -26.0)
	var col := Color(1.0, 0.85, 0.35, 0.95) if combo >= 5 else Color(0.85, 0.92, 1.0, 0.8)
	draw_string(font, at + Vector2(1, 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
		Color(0.02, 0.02, 0.03, 0.9))
	draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

## 临时提示（拾取/切换武器）：半透明底衬 + 文字，避免浅色背景看不清
func _draw_toast(text: String, ratio: float) -> void:
	var font := FontUtil.get_font()
	if font == null:
		return
	var size := 11
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := Vector2(-w * 0.5, 34.0 + (1.0 - ratio) * 8.0)
	var bg := Rect2(at + Vector2(-4, -size), Vector2(w + 8, size + 6))
	draw_rect(bg, Color(0.02, 0.03, 0.04, 0.72 * ratio), true)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
		Color(0.95, 0.97, 1.0, clampf(ratio * 1.6, 0.0, 1.0)))
