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
extends CharacterBody2D

signal stats_changed
signal died
signal blocked_hit(perfect: bool)
signal executed(enemy: Node2D)
## 完美格挡反伤成功时发出（attacker 已校验 is_instance_valid，供表现层接火花/震屏）
signal perfect_counter(attacker: Node2D)

# ---- 移动与生存 ----
const SPEED := 215.0
const BLOCK_SPEED := 78.0
const MAX_HP := 6
const MAX_STAMINA := 100.0
const HURT_IFRAMES := 0.7
const HURT_TIME := 0.22

# ---- 体力（§2.5）----
const ATK_COST := 11.0
const DASH_COST := 26.0
const SKILL_COST := 32.0
const STAMINA_REGEN := 38.0
const STAMINA_DELAY := 0.26
const MIN_BLOCK_STAMINA := 3.0
const DODGE_REFUND := 12.0

# ---- 攻击帧：前摇 0.05 → 判定 0.09 → 后摇 0.09（合计 0.23s，快节奏）----
const ATK_WINDUP := 0.05
const ATK_ACTIVE := 0.09
const ATK_RECOVER := 0.09
const ATK_DAMAGE := 2
const ATK_RANGE := 52.0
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
const DASH_SPEED := 660.0
const DASH_CD := 0.34
const DASH_IFRAMES := 0.24

# ---- 格挡 ----
const BLOCK_MULT := 0.15
const PERFECT_WINDOW := 0.16
const PERFECT_COUNTER_DAMAGE := 1       # 完美格挡反伤（§2.5「零伤并反伤」）

# ---- 技能（范围斩）----
const SKILL_RADIUS := 78.0
const SKILL_DAMAGE := 2
const SKILL_CD := 4.0
const SKILL_CAST := 0.3

# ---- 处决 / 锁定 ----
const EXEC_RANGE := 50.0
const LOCK_RANGE := 520.0

# ---- 对外只读状态 ----
var hp := MAX_HP
var stamina := MAX_STAMINA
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

var _sprite: ColorRect = null

func _ready() -> void:
	add_to_group("player")
	collision_layer = 1
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_sprite = get_node_or_null("Sprite") as ColorRect
	stats_changed.emit()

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

	# 闪避成功返还体力（§2.5 体力循环）
	if _refund > 0.0:
		stamina = minf(MAX_STAMINA, stamina + _refund)
		_refund = 0.0
		stats_changed.emit()

	# 体力回复：静止 0.38s 后以 30/s 回复
	if _stamina_delay > 0.0:
		_stamina_delay = maxf(0.0, _stamina_delay - delta)
	elif _state == "idle" and not blocking and stamina < MAX_STAMINA:
		var before := int(stamina)
		stamina = minf(MAX_STAMINA, stamina + STAMINA_REGEN * delta)
		if int(stamina) != before:
			stats_changed.emit()

	match _state:
		"attack":
			# 判定窗口：前摇之后、后摇之前，每帧检测（扇形/范围）
			if _t >= ATK_WINDUP and _t < ATK_WINDUP + ATK_ACTIVE:
				_swing_active()
			if _t >= ATK_WINDUP + ATK_ACTIVE + ATK_RECOVER:
				_state = "idle"
				_t = 0.0
				_pending_skill = false
				_charged_atk = false
				_charged_guard = 0.0
				_swing_hits.clear()
		"dash":
			if _t >= DASH_TIME:
				_state = "idle"
				_t = 0.0
		"hurt":
			if _t >= HURT_TIME:
				_state = "idle"
				_t = 0.0

func _update_blocking() -> void:
	_was_blocking = blocking
	blocking = (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		and _state == "idle"
		and stamina > MIN_BLOCK_STAMINA)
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
			if input != Vector2.ZERO:
				facing = input.normalized()
				var spd := BLOCK_SPEED if blocking else SPEED
				if _charge_hold:
					spd *= CHARGED_MOVE_MULT   # 蓄力期间移速 60%（§2.5 蓄力重击）
				velocity = facing * spd
			else:
				velocity = Vector2.ZERO
				if is_instance_valid(locked):
					var d: Vector2 = locked.global_position - global_position
					if d.length() > 1.0:
						facing = d.normalized()
	move_and_slide()

# ------------------------------------------------------------------
# 动作
# ------------------------------------------------------------------
func try_attack() -> bool:
	if dead or _state != "idle" or stamina < ATK_COST:
		return false
	stamina -= ATK_COST
	_stamina_delay = STAMINA_DELAY
	_state = "attack"
	_t = 0.0
	_did_swing = false
	_pending_skill = false
	_charged_atk = false
	_charged_guard = 0.0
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
	stamina -= CHARGED_ATK_COST
	_stamina_delay = STAMINA_DELAY
	_state = "attack"
	_t = 0.0
	_did_swing = false
	_pending_skill = false
	_charged_atk = true
	_charged_guard = GUARD_HIT_BASE * CHARGED_GUARD_MULT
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
	stats_changed.emit()
	return true

func try_skill() -> bool:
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
	_swing_hits.clear()
	stats_changed.emit()
	return true

## R：对 broken 敌人 50 距离内处决（秒杀）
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
	best.call("execute")
	executed.emit(best)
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

	var is_skill := _pending_skill
	var is_charged := _charged_atk and not is_skill
	var radius := SKILL_RADIUS if is_skill else ATK_RANGE
	var dmg := SKILL_DAMAGE if is_skill else ATK_DAMAGE
	if is_charged:
		dmg = int(round(float(ATK_DAMAGE) * CHARGED_DAMAGE_MULT))   # 2 → 5
		radius = ATK_RANGE + 6.0                                    # 重击范围略大，手感更"重"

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
			if absf(facing.angle_to(to.normalized())) > ATK_HALF_ARC:
				continue
		_swing_hits.append(e)
		if e.has_method("take_damage"):
			e.call("take_damage", dmg, global_position)
		# 蓄力重击的额外破防累积（§2.5「长按左键蓄力破防」）：
		# 走 enemy.add_guard 这条既有通道，不新增 battle.gd 依赖
		if is_charged and _charged_guard > 0.0 and e.has_method("add_guard"):
			e.call("add_guard", _charged_guard, global_position)

	# 攻击也能打碎可破坏掩体（§2.7）
	for b in get_tree().get_nodes_in_group("breakables"):
		if not is_instance_valid(b) or b in _swing_hits:
			continue
		var to2: Vector2 = b.global_position - global_position
		if to2.length() > radius + 18.0:
			continue
		if not is_skill and to2.length() > 0.001:
			if absf(facing.angle_to(to2.normalized())) > ATK_HALF_ARC:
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

	# 格挡：只有「可格挡」攻击能被挡；完美格挡窗口 0.16s 内零伤
	if blockable and blocking:
		var perfect := _block_elapsed <= PERFECT_WINDOW
		var taken := 0 if perfect else int(ceil(float(dmg) * BLOCK_MULT))
		hp -= taken
		stats_changed.emit()
		blocked_hit.emit(perfect)
		# 完美格挡 → 反伤（§2.5「格挡瞬间命中则零伤并反伤」）
		var countered := 0
		if perfect:
			countered = _counter_attack(attacker)
		if hp <= 0:
			_die()
		return {
			"ignored": false,
			"blocked": true,
			"perfect": perfect,
			"damage": taken,
			"guard": guard_dmg * (3.0 if perfect else 1.0),
			"counter": countered,
		}

	hp -= dmg
	_invul = HURT_IFRAMES
	_state = "hurt"
	_t = 0.0
	blocking = false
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
	attacker.call("take_damage", PERFECT_COUNTER_DAMAGE, global_position)
	perfect_counter.emit(attacker)
	return PERFECT_COUNTER_DAMAGE

## 便捷接口：陷阱/环境伤害（不可格挡）
func apply_damage(amount: int) -> void:
	receive_hit(amount, 0.0, false)

func heal(amount: int) -> void:
	if dead:
		return
	hp = mini(MAX_HP, hp + amount)
	stamina = minf(MAX_STAMINA, stamina + 30.0)
	stats_changed.emit()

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

func _die() -> void:
	if dead:
		return
	dead = true
	_state = "dead"
	velocity = Vector2.ZERO
	remove_from_group("player")
	if _sprite:
		_sprite.color = Color(0.35, 0.35, 0.4, 1.0)
	died.emit()

# ------------------------------------------------------------------
# 绘制（占位图形：扇形攻击 / 技能圈 / 格挡弧 / 锁定线）
# ------------------------------------------------------------------
func _draw() -> void:
	if dead:
		return

	# 绘制普通攻击扇形（蓄力重击在下面单独画）
	if _slash_t > 0.0 and not _pending_skill and not _charged_atk:
		var pts := PackedVector2Array([Vector2.ZERO])
		var base := facing.angle()
		var n := 10
		for i in range(n + 1):
			var a := base - ATK_HALF_ARC + (2.0 * ATK_HALF_ARC) * float(i) / float(n)
			pts.append(Vector2(cos(a), sin(a)) * ATK_RANGE)
		var k := _slash_t / (ATK_ACTIVE + 0.06)
		draw_colored_polygon(pts, Color(0.55, 0.95, 1.0, 0.45 * k))

	# 蓄力重击扇形：更亮更宽（青色，区分普通攻击）
	if _slash_t > 0.0 and _charged_atk and not _pending_skill:
		var cpts := PackedVector2Array([Vector2.ZERO])
		var cbase := facing.angle()
		var cn := 12
		for i in range(cn + 1):
			var ca := cbase - ATK_HALF_ARC + (2.0 * ATK_HALF_ARC) * float(i) / float(cn)
			cpts.append(Vector2(cos(ca), sin(ca)) * (ATK_RANGE + 6.0))
		var ck := _slash_t / (ATK_ACTIVE + 0.06)
		draw_colored_polygon(cpts, Color(0.4, 0.988, 0.945, 0.55 * ck))

	# 技能范围圈
	if _skill_t > 0.0:
		var k2 := clampf(_skill_t / SKILL_CAST, 0.0, 1.0)
		draw_arc(Vector2.ZERO, SKILL_RADIUS, 0.0, TAU, 32,
			Color(0.72, 0.5, 1.0, 0.75 * k2), 3.0)

	# 格挡姿态：完美窗口内为金色
	if blocking:
		var perfect := _block_elapsed <= PERFECT_WINDOW
		var col := Color(1.0, 0.95, 0.5, 0.95) if perfect else Color(0.4, 0.8, 1.0, 0.65)
		draw_arc(Vector2.ZERO, 22.0, facing.angle() - 0.9, facing.angle() + 0.9,
			12, col, 3.0)

	# 锁定线
	if is_instance_valid(locked):
		draw_line(Vector2.ZERO, locked.global_position - global_position,
			Color(1.0, 0.4, 0.4, 0.22), 1.0)

	# 蓄力进度环（青色 #66fcf1 系）：未满阈值暗青，满蓄力亮青 + 外圈提示
	if _charge_hold and _charge_level > 0.0:
		var full := _charge_level >= 1.0
		var ring_col := Color(0.4, 0.988, 0.945, 0.95) if full else Color(0.4, 0.988, 0.945, 0.5)
		var rad := 26.0
		# 底环：完整一圈暗青，表示"环形槽"
		draw_arc(Vector2.ZERO, rad, 0.0, TAU, 32, Color(0.4, 0.988, 0.945, 0.16), 2.0)
		# 进度弧：从正上方顺时针填充
		draw_arc(Vector2.ZERO, rad, -PI * 0.5, -PI * 0.5 + TAU * _charge_level, 32, ring_col, 3.0)
		if full:
			# 满蓄力：外圈脉冲 + 扇形方向短刺，明确"松开就是重击"
			var pulse := 0.55 + 0.45 * sin(_t * 18.0)
			draw_arc(Vector2.ZERO, rad + 5.0, 0.0, TAU, 32,
				Color(0.4, 0.988, 0.945, 0.35 * pulse), 1.5)
			draw_line(facing * (rad + 2.0), facing * (rad + 11.0),
				Color(0.75, 1.0, 0.98, 0.9 * pulse), 2.0)
