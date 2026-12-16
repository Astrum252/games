## 打击感工具（设计书 §4.2：克制的顿帧 / 震屏 / 击杀碎片，不堆特效）
##
## 用法（battle.gd 侧，只动允许的区块）：
##   _ready()            : var j = JUICE.new(self, $Camera2D)
##   _physics_process()  : j.tick()          ← 震屏衰减 + 顿帧兜底
##   on_enemy_killed()   : j.hitstop() + j.shake(强) + j.debris()
##   on_guard_success()  : j.shake(轻)
##
## M1 打击感加强（task-13）：新增 3 个方法，现有方法签名一个都没动。
##   on_hit(target, from)      : j.knockback(target, from, Juice.KNOCKBACK_NORMAL)   # 8 逻辑像素
##   on_heavy_hit(...)         : j.knockback(target, from, Juice.KNOCKBACK_HEAVY)    # 20 逻辑像素
##   on_execute_hit(...)       : j.flash() + j.hitstop_tier("execute")
##   on_guard_break(...)       : j.hitstop_tier("break")
##   普通命中                  : j.hitstop_tier("normal")
##
## 设计要点：
##   * 顿帧恢复走 SceneTree.create_timer(..., ignore_time_scale=true)，
##     另有 real-time 看门狗 + 宿主 tree_exiting 兜底，保证最终一定回到 1.0
##   * 顿帧叠加取「最强」（time_scale 最小）的一次，时长不累加
##   * 震屏结束精确复位到基准坐标，无累积漂移
##   * 碎片是单节点纯 _draw，0.3s 后 queue_free，且有同屏数量上限，不泄漏
extends RefCounted

const CAMERA_BASE := Vector2(160, 90)

# ---- 顿帧（§4.2：time_scale 0.05~0.15，持续 0.04~0.08s）----
const HITSTOP_SLOW_KILL := 0.08
const HITSTOP_TIME_KILL := 0.06
const HITSTOP_SLOW_MIN := 0.05
const HITSTOP_SLOW_MAX := 0.15
const HITSTOP_TIME_MIN := 0.04
const HITSTOP_TIME_MAX := 0.08
const HITSTOP_SLACK_US := 250_000          # 看门狗宽限：定时器失效时最迟 0.25s 内强制回 1.0

# ---- 震屏（§4.2：普通 2~3px / 击杀 5~6px，0.1~0.15s 衰减）----
const SHAKE_NORMAL := 2.8
const SHAKE_GUARD := 2.8
const SHAKE_KILL := 5.5
const SHAKE_TIME_GUARD := 0.11
const SHAKE_TIME_KILL := 0.13

# ---- 震屏分级（2026-12-15）----
# 越重的事件震得越狠、持续越久；所有档位仍在 shake() 的 0~8px 上限内。
# 调用方用 shake_tier("hit"/"heavy"/"block"/"perfect_block"/"guard_break"/"hurt"/"kill"/"execute")
const SHAKE_TIERS := {
	"hit": {"strength": 1.6, "time": 0.07},          # 普通命中：轻点一下
	"heavy": {"strength": 3.4, "time": 0.11},        # 蓄力重击
	"block": {"strength": 2.2, "time": 0.08},        # 普通格挡
	"perfect_block": {"strength": 3.0, "time": 0.11},# 完美格挡
	"guard_break": {"strength": 3.8, "time": 0.13},  # 敌人破防
	"hurt": {"strength": 4.2, "time": 0.14},         # 玩家受伤
	"kill": {"strength": 5.5, "time": 0.13},         # 击杀
	"execute": {"strength": 6.2, "time": 0.18},      # 处决：最重
}
const SHAKE_TIER_KEYS := ["hit", "heavy", "block", "perfect_block", "guard_break", "hurt", "kill", "execute"]

# ---- 击杀碎片 ----
const DEBRIS_COUNT := 8
const DEBRIS_LIFE := 0.3
const DEBRIS_MAX_LIVE := 24                # 同屏碎片节点上限，硬性防泄漏
const DEBRIS_GROUP := "juice_debris"
const DEBRIS_SIZE_MIN := 2.0
const DEBRIS_SIZE_MAX := 4.0
const DEBRIS_SPEED_MIN := 70.0
const DEBRIS_SPEED_MAX := 180.0
const DEBRIS_COLORS := [
	Color(0.92, 0.38, 0.34),
	Color(0.99, 0.62, 0.30),
	Color(0.88, 0.90, 0.93),
	Color(0.40, 0.99, 0.95),
]

# ---- 受击击退（task-13：普通 8 逻辑像素 / 重击 20 逻辑像素，0.12s 位置插值）----
const KNOCKBACK_NORMAL := 8.0               # 普通命中（逻辑像素 = 世界单位，视图 320×180）
const KNOCKBACK_HEAVY := 20.0               # 重击 / 处决
const KNOCKBACK_TIME := 0.12                # 「被弹飞」动画时长
const KNOCKBACK_MAX := 64.0                 # 单次击退距离上限，防调用方传疯值把人弹到屏幕外
const KNOCKBACK_META := "juice_kb_tween"    # 每个目标身上记着自己正在跑的击退 Tween

# ---- 屏幕闪白（task-13：仅处决用，alpha 0.35 → 0，0.15s）----
const FLASH_STRENGTH := 0.35
const FLASH_TIME := 0.15
const FLASH_LAYER := 6                      # 世界之上(0)、暗角(5) 之上、UI(10) 之下
const FLASH_LAYER_NAME := "JuiceFlashLayer"

# ---- 分级顿帧（task-13：普通 0.04 / 破防 0.08 / 处决 0.15）----
## 注意：这里刻意不走 hitstop() 的 clamp（它把时长钳在 0.04~0.08），
## 因为处决档 0.15s 超了旧上限；两套共用同一组 _hit_* 状态，叠加策略一致。
const HITSTOP_TIERS := {
	"normal": {"scale": 0.12, "time": 0.04},    # 普通命中：轻点一下
	"break": {"scale": 0.07, "time": 0.08},     # 破防瞬间
	"execute": {"scale": 0.05, "time": 0.15},   # 处决：最重
}
const HITSTOP_TIER_KEYS := ["normal", "break", "execute"]

# ---- 碎片表现节点：只负责画，速度/颜色由外部生成后传入 ----
class Debris extends Node2D:
	var pieces: Array = []
	var life := 0.3
	var _born_usec := 0

	func setup(at: Vector2, frag: Array, lifetime: float) -> void:
		position = at
		pieces = frag
		life = maxf(0.05, lifetime)
		_born_usec = Time.get_ticks_usec()
		z_index = 5

	func age() -> float:
		return float(Time.get_ticks_usec() - _born_usec) / 1_000_000.0

	func _process(_delta: float) -> void:
		# 用真实时间判定寿命，不受 time_scale 影响
		if age() >= life:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		var el := age()
		var a := clampf(1.0 - el / life, 0.0, 1.0)
		for p in pieces:
			var v: Vector2 = p["v"]
			var s: float = p["s"]
			var c: Color = p["col"]
			c.a = a
			draw_set_transform(v * el, float(p["rot"]) + float(p["spin"]) * el, Vector2.ONE)
			draw_rect(Rect2(-s * 0.5, -s * 0.5, s, s), c)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# ---- 内部状态 ----
var _host: Node = null
var _tree: SceneTree = null
var _camera: Node2D = null
var _cam_base := CAMERA_BASE

var _hit_active := false
var _hit_scale := 1.0
var _hit_end_usec := 0
var _hit_gen := 0

var _shake_active := false
var _shake_strength := 0.0
var _shake_start_usec := 0
var _shake_end_usec := 0
## 2026-12-16：方向性震屏（命中沿击打方向偏移）。_shake_dir 为零时退回旧的随机圆采样。
var _shake_dir := Vector2.ZERO
var _shake_dir_mix := 0.0
var _shake_phase := 0.0

# ---- 闪白层（懒创建，宿主不在树里时为 null，调用时静默跳过）----
var _flash_layer: CanvasLayer = null
var _flash_rect: ColorRect = null
var _flash_tween: Tween = null
var _flash_peak := 0.0
var _flash_time := FLASH_TIME
var _flash_start_usec := 0
var _flash_active := false


func _init(host: Node, camera: Node2D = null) -> void:
	_host = host
	_camera = camera
	if camera != null and is_instance_valid(camera):
		_cam_base = camera.position
	else:
		_cam_base = CAMERA_BASE
	if host != null and host.is_inside_tree():
		_tree = host.get_tree()
	else:
		_tree = Engine.get_main_loop() as SceneTree
	if host != null:
		# 宿主销毁（换场景 / 退出战斗）时兜底把 time_scale 拉回 1.0
		host.tree_exiting.connect(_on_host_exiting)


## 全局兜底：任何时候都能把时间倍率拉回正常
static func force_restore() -> void:
	Engine.time_scale = 1.0


## 每物理帧调用一次（battle._physics_process 顶部，先于 _finished 早退）
func tick() -> void:
	var now := Time.get_ticks_usec()
	# 兜底一：顿帧定时器万一失效，这里保证最终回到 1.0
	if _hit_active and now >= _hit_end_usec + HITSTOP_SLACK_US:
		hitstop_release()
	# 兜底二：没有顿帧在跑，但 time_scale 还停在我们上次设的值上（恢复流程被打断）
	if not _hit_active and _hit_gen > 0 and is_equal_approx(Engine.time_scale, _hit_scale):
		Engine.time_scale = 1.0
	_update_shake(now)
	_update_flash(now)              # 闪白看门狗（Tween 被打断时兜底归零）


# ---------------- 顿帧 ----------------
## 请求一次顿帧：叠加时取最强（time_scale 最小）的一次，不累加时长
## 【签名保持原样，供 battle.gd 现有调用点使用，不得改动】
func hitstop(time_scale: float = HITSTOP_SLOW_KILL, duration: float = HITSTOP_TIME_KILL) -> void:
	var s := clampf(time_scale, HITSTOP_SLOW_MIN, HITSTOP_SLOW_MAX)
	var d := clampf(duration, HITSTOP_TIME_MIN, HITSTOP_TIME_MAX)
	_apply_hitstop(s, d)


## 分级顿帧（task-13）：按命中轻重给不同的 time_scale / 时长。
##   kind = "normal"  普通命中  0.04s（time_scale 0.12）
##   kind = "break"   破防瞬间  0.08s（time_scale 0.07）
##   kind = "execute" 处决      0.15s（time_scale 0.05）
## 未知 kind 一律按 "normal" 处理（不报错、不打 STDERR，避免调用方拼错就刷屏）。
## 与 hitstop() 共用同一组状态，叠加规则一致：已有更重的顿帧在进行时本次被忽略。
func hitstop_tier(kind: String = "normal") -> void:
	var cfg: Dictionary = HITSTOP_TIERS.get(kind, HITSTOP_TIERS["normal"])
	# 注意：这里刻意不做 hitstop() 的 0.04~0.08 钳制（处决档 0.15s 会超上限）
	_apply_hitstop(float(cfg["scale"]), float(cfg["time"]))


## hitstop_tier 的别名：文档标题里写的是 hitstop_tiered，两个名字都能调
func hitstop_tiered(kind: String = "normal") -> void:
	hitstop_tier(kind)


## 某一档顿帧的设计时长（秒）；未知 kind 返回普通档
func hitstop_tier_time(kind: String) -> float:
	var cfg: Dictionary = HITSTOP_TIERS.get(kind, HITSTOP_TIERS["normal"])
	return float(cfg["time"])


## 当前顿帧还剩多少秒（走真实时间，不受 time_scale 影响）；没有顿帧时为 0
func hitstop_remaining() -> float:
	if not _hit_active:
		return 0.0
	var left := float(_hit_end_usec - Time.get_ticks_usec()) / 1_000_000.0
	return maxf(0.0, left)


## 顿帧状态机（hitstop / hitstop_tier 共用）；调用方传已校验过的值，这里不再钳制
func _apply_hitstop(s: float, d: float) -> void:
	var now := Time.get_ticks_usec()
	if _hit_active:
		# 已有更强或同级顿帧在进行 → 直接忽略，避免越打越卡
		if s >= _hit_scale - 0.0001:
			return
	Engine.time_scale = s
	_hit_scale = s
	_hit_active = true
	_hit_end_usec = now + int(d * 1_000_000.0)
	_hit_gen += 1
	var gen := _hit_gen
	if _tree != null:
		# 关键：第 4 参 ignore_time_scale=true → 恢复计时不受 time_scale 影响
		var t := _tree.create_timer(d, true, false, true)
		if t != null:
			t.timeout.connect(_on_hitstop_timeout.bind(gen))


func _on_hitstop_timeout(gen: int) -> void:
	if gen != _hit_gen:
		return                      # 已被更新的顿帧接管，别把新的一起取消
	hitstop_release()


## 立即结束顿帧并恢复 1.0（幂等，可随时安全调用）
func hitstop_release() -> void:
	_hit_active = false
	_hit_gen += 1
	Engine.time_scale = 1.0


func is_hitstop_active() -> bool:
	return _hit_active


# ---------------- 震屏 ----------------
## 强的一次优先；结束时精确复位到基准坐标
func shake(strength: float = SHAKE_NORMAL, duration: float = SHAKE_TIME_GUARD) -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	var now := Time.get_ticks_usec()
	var s := clampf(strength, 0.0, 8.0)
	var d := clampf(duration, 0.05, 0.25)
	if _shake_active and now < _shake_end_usec and s <= _shake_strength:
		return                      # 已有更强的震屏在进行，不叠加
	_shake_strength = s
	_shake_start_usec = now
	_shake_end_usec = now + int(d * 1_000_000.0)
	_shake_active = true
	# 旧的随机圆采样档：清掉方向混合，避免沿用上一次 hit_direction 的残留方向
	_shake_dir = Vector2.ZERO
	_shake_dir_mix = 0.0
	_camera.position = _cam_base


## 分级震屏：按事件取预设的强度/时长，未知 kind 回落到普通命中档（不报错）。
func shake_tier(kind: String = "hit") -> void:
	var cfg: Dictionary = SHAKE_TIERS.get(kind, SHAKE_TIERS["hit"])
	shake(float(cfg["strength"]), float(cfg["time"]))

## 2026-12-16 方向性冲击震屏：沿 dir 方向优先偏移（余弦衰减 + 回弹），叠加随机小抖动。
## 只影响偏移方向感，强度仍在 0~8px 内；不与旧 shake()/shake_tier() 冲突。
func hit_direction(dir: Vector2, strength: float = 2.0, duration: float = 0.08) -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	if dir.length_squared() < 0.0001:
		return
	var now := Time.get_ticks_usec()
	var s := clampf(strength, 0.0, 8.0)
	var d := clampf(duration, 0.05, 0.25)
	if _shake_active and now < _shake_end_usec and s <= _shake_strength:
		return
	_shake_strength = s
	_shake_start_usec = now
	_shake_end_usec = now + int(d * 1_000_000.0)
	_shake_active = true
	_shake_dir = dir.normalized()
	_shake_dir_mix = 0.75
	_shake_phase = 0.0
	_camera.position = _cam_base

## 某档震屏的设计强度（供验证脚本与 HUD/调试使用）；未知 kind 返回 hit 档。
func shake_tier_strength(kind: String) -> float:
	var cfg: Dictionary = SHAKE_TIERS.get(kind, SHAKE_TIERS["hit"])
	return float(cfg["strength"])


## 相机基准点变化时由 battle.gd 的跟随逻辑调用。
## 震屏是「基准点 + 偏移」，所以相机移动时必须同步基准，
## 否则震屏一结束就会把相机拽回构造时的旧位置（屏幕瞬移）。
## 正在震屏时不要改，否则会让正在跑的偏移叠加到新基准上产生跳变。
func set_camera_base(pos: Vector2) -> void:
	if _shake_active:
		return
	_cam_base = pos


func _update_shake(now: int) -> void:
	if not _shake_active:
		return
	if _camera == null or not is_instance_valid(_camera):
		_shake_active = false
		return
	var span := float(_shake_end_usec - _shake_start_usec)
	var el := float(now - _shake_start_usec)
	if span <= 0.0 or el >= span:
		_camera.position = _cam_base    # 精确复位，无漂移
		_shake_active = false
		_shake_strength = 0.0
		_shake_dir = Vector2.ZERO
		_shake_dir_mix = 0.0
		return
	var k := 1.0 - el / span
	# 衰减曲线 pow(k,0.6)：起手即接近满幅（首个物理帧就能吃到 90% 以上），
	# 之后单调收干净；偏移幅度恒定不超过 _shake_strength，所以击杀档位稳定落在 5~6px。
	var amp := _shake_strength * pow(k, 0.6)
	if _shake_dir_mix > 0.0 and _shake_dir != Vector2.ZERO:
		# 方向性偏移：先沿冲量方向甩出去，再以衰减震荡回弹（像被弹飞）
		# 注意：先算 swing 再推进相位，第一帧 cos(0)=1 → 沿击打方向正向外甩
		var swing := cos(_shake_phase) * pow(k, 0.9)
		_shake_phase += 0.9
		# 抖动幅度随 (1 - mix) 缩放，再乘 1/√2 让合成向量长度不超过 1（保证不超过设定强度）
		var jitter := Vector2(randf_range(-0.5, 0.5), randf_range(-0.5, 0.5)) * (1.0 - _shake_dir_mix) * 1.4142
		var off := _shake_dir * swing + jitter
		if off.length() > 1.0:
			off = off.normalized()
		_camera.position = _cam_base + off * amp
		return
	# 只在方向上取随机（单位圆），避免方形采样把对角线放大到 √2 倍而超出设计幅度。
	var ang := randf() * TAU
	_camera.position = _cam_base + Vector2(cos(ang), sin(ang)) * amp


func shake_release() -> void:
	reset_camera()


func reset_camera() -> void:
	_shake_active = false
	_shake_strength = 0.0
	_shake_dir = Vector2.ZERO
	_shake_dir_mix = 0.0
	if _camera != null and is_instance_valid(_camera):
		_camera.position = _cam_base


# ---------------- 受击击退（task-13）----------------
## 把 target 朝「远离 from_pos」的方向弹开 distance 个逻辑像素，0.12s 内插值完成。
##
##   target    被打的节点，需要是 Node2D（通常就是 enemy 节点本身）
##   from_pos  攻击来源的世界坐标；方向 = target.global_position - from_pos
##   distance  弹开距离（逻辑像素 = 世界单位）。普通命中传 KNOCKBACK_NORMAL(8)，
##             重击 / 处决传 KNOCKBACK_HEAVY(20)。有效范围 0 ~ KNOCKBACK_MAX(64)。
##
## 实现要点（对应任务书「不能用物理速度推，会被碰撞体卡住；要用 Tween 做位置插值」）：
##   * 只做 position 增量，不碰 velocity / move_and_slide，所以不会被碰撞体卡住
##   * 用增量式插值（每帧只推进差量），敌人自己同时在走也不会被拽回原位
##   * Tween 绑在 target 上：target 中途 queue_free() 时 Tween 自动销毁，不会野指针
##   * 顿帧（time_scale 0.05~0.12）期间也要在 0.12s「真实时间」内弹完，
##     否则处决档 0.15s 的顿帧会把击退拖成 2 秒，所以忽略 time_scale
func knockback(target: Node2D, from_pos: Vector2, distance: float = KNOCKBACK_NORMAL) -> void:
	if target == null or not is_instance_valid(target):
		return                      # 目标已经死了 / 被 queue_free 了，静默跳过
	var d := clampf(distance, 0.0, KNOCKBACK_MAX)
	if d <= 0.0001:
		return
	var dir := Vector2.RIGHT
	if target.is_inside_tree():
		var away: Vector2 = target.global_position - from_pos
		if away.length() > 0.001:
			dir = away.normalized()
	else:
		var away2: Vector2 = target.position - from_pos
		if away2.length() > 0.001:
			dir = away2.normalized()

	# 同一个目标上若还有没跑完的旧击退，先掐掉，避免连续命中叠成一路漂移
	var prev: Variant = target.get_meta(KNOCKBACK_META) if target.has_meta(KNOCKBACK_META) else null
	if prev is Tween and (prev as Tween).is_valid():
		(prev as Tween).kill()

	# 不在树里（纯单元测试 / 还没 add_child）就没法建 Tween，直接一次性位移兜底
	if not target.is_inside_tree():
		target.position += dir * d
		return

	var tw: Tween = target.create_tween()
	if tw == null:
		target.position += dir * d
		return
	tw.set_ignore_time_scale(true)      # 顿帧期间也按真实时间弹完
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)   # 起手快、收尾慢 = 被弹飞
	# 增量式：每步只补上「目标进度 - 已补位移」的差，敌人自身位移不会被覆盖
	var state := {"applied": 0.0}
	var step := func(p: float) -> void:
		if not is_instance_valid(target):
			return
		var want: float = p * d
		var inc: float = want - float(state["applied"])
		state["applied"] = want
		if absf(inc) > 0.000001:
			target.position += dir * inc
	tw.tween_method(step, 0.0, 1.0, KNOCKBACK_TIME)
	target.set_meta(KNOCKBACK_META, tw)


## 普通命中用的击退（8 逻辑像素）：只是语义糖，等价 knockback(t, from, KNOCKBACK_NORMAL)
func knockback_light(target: Node2D, from_pos: Vector2) -> void:
	knockback(target, from_pos, KNOCKBACK_NORMAL)


## 重击 / 处决用的击退（20 逻辑像素）
func knockback_heavy(target: Node2D, from_pos: Vector2) -> void:
	knockback(target, from_pos, KNOCKBACK_HEAVY)


# ---------------- 屏幕闪白（task-13）----------------
## 全屏闪一下白：alpha 从 strength 线性降到 0，耗时 duration 秒。
##   strength  初始不透明度，默认 0.35；clamp 到 0~1
##   duration  淡出时长，默认 0.15s；clamp 到 0.02~1.0
## 本来只给处决用（普通攻击不闪，否则太花），但方法本身不限场景。
##
## 层：CanvasLayer.layer = FLASH_LAYER(6) —— 高于世界(0)与暗角(5)，低于 UI(10)。
## ColorRect 设 mouse_filter = IGNORE，绝不抢输入 / 不挡点击。
## 宿主不在树里（未 add_child）时静默跳过，不报错、不打 STDERR。
func flash(strength: float = FLASH_STRENGTH, duration: float = FLASH_TIME) -> void:
	var a := clampf(strength, 0.0, 1.0)
	var d := clampf(duration, 0.02, 1.0)
	if a <= 0.0001:
		return                      # 强度 0 = 不闪
	if not _ensure_flash_layer():
		return

	var tw_prev: Tween = _flash_tween
	if tw_prev != null and tw_prev.is_valid():
		tw_prev.kill()
	_flash_peak = a
	_flash_time = d
	_flash_active = true
	_flash_start_usec = Time.get_ticks_usec()
	_set_flash_alpha(a)
	var tw: Tween = _flash_rect.create_tween()
	if tw == null:
		_set_flash_alpha(0.0)       # 极端兜底：建不了 Tween 就别留一块白屏
		_flash_active = false
		return
	tw.set_ignore_time_scale(true)  # 顿帧期间也按真实时间淡出
	_flash_tween = tw
	# 用 tween_method 直接写 alpha（不依赖 "color:a" 子属性绑定的可用性）
	var fade := func(p: float) -> void:
		if _flash_rect == null or not is_instance_valid(_flash_rect):
			return
		_set_flash_alpha(a * (1.0 - p))
	tw.tween_method(fade, 0.0, 1.0, d)
	tw.finished.connect(_on_flash_finished.bind(tw))


func _on_flash_finished(tw: Tween) -> void:
	if tw != _flash_tween:
		return                      # 已被更新的一次闪白接管
	_flash_active = false
	_set_flash_alpha(0.0)


## 当前闪白的 alpha（0 = 没有闪白 / 已淡完）；验证脚本用它确认「最终归零」
func flash_alpha() -> float:
	if _flash_rect == null or not is_instance_valid(_flash_rect):
		return 0.0
	return (_flash_rect as ColorRect).color.a


func is_flash_active() -> bool:
	return _flash_active


## 立刻结束闪白并把 alpha 归零（幂等）
func reset_flash() -> void:
	_flash_active = false
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = null
	_set_flash_alpha(0.0)


## 闪白用的 ColorRect（验证脚本用它检查 layer / mouse_filter；未创建时为 null）
func flash_rect() -> ColorRect:
	if _flash_rect != null and is_instance_valid(_flash_rect):
		return _flash_rect
	return null


## 懒创建闪白层：只建一次，之后复用（不每次 flash 都 new，避免节点泄漏）
func _ensure_flash_layer() -> bool:
	if _flash_rect != null and is_instance_valid(_flash_rect) and _flash_rect.is_inside_tree():
		return true
	if _flash_rect != null and is_instance_valid(_flash_rect):
		# 曾经建过但宿主已把节点摘出树外（换场景中）→ 不再重建，静默跳过
		return false
	if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
		return false
	var layer := CanvasLayer.new()
	layer.name = FLASH_LAYER_NAME
	layer.layer = FLASH_LAYER
	_host.add_child(layer)
	var rect := ColorRect.new()
	rect.name = "FlashRect"
	rect.color = Color(1.0, 1.0, 1.0, 0.0)
	# 关键：不吃鼠标输入，闪一下不能把玩家的点击 / 按键吞掉
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 锚点由 Godot 在 _ready() 后的第一次布局时应用；这里不再手设 size，
	# 否则「锚点拉伸 vs 固定尺寸」冲突会刷 WARNING（全屏拉伸本身已足够铺满视口）
	_flash_layer = layer
	_flash_rect = rect
	return true


func _set_flash_alpha(a: float) -> void:
	if _flash_rect == null or not is_instance_valid(_flash_rect):
		return
	var c := (_flash_rect as ColorRect).color
	c.a = clampf(a, 0.0, 1.0)
	(_flash_rect as ColorRect).color = c


## 闪白看门狗：Tween 万一被打断，这里按真实时间把 alpha 收干净
func _update_flash(now: int) -> void:
	if not _flash_active:
		return
	if _flash_rect == null or not is_instance_valid(_flash_rect):
		_flash_active = false
		return
	var el := float(now - _flash_start_usec) / 1_000_000.0
	if el >= _flash_time + 0.25:
		reset_flash()


# ---------------- 击杀碎片 ----------------
## 在 at 处生成 count 个小方块碎片，向外飞散 + 淡出，0.3s 后自动 queue_free
func debris(at: Vector2, count: int = DEBRIS_COUNT) -> void:
	if _host == null or not is_instance_valid(_host):
		return
	var n := clampi(count, 6, 10)
	if _live_debris() >= DEBRIS_MAX_LIVE:
		return                      # 同屏上限，硬性防泄漏
	var frag: Array = []
	for i in n:
		var ang := TAU * float(i) / float(n) + randf_range(-0.4, 0.4)
		var spd := randf_range(DEBRIS_SPEED_MIN, DEBRIS_SPEED_MAX)
		frag.append({
			"v": Vector2(cos(ang), sin(ang)) * spd,
			"s": randf_range(DEBRIS_SIZE_MIN, DEBRIS_SIZE_MAX),
			"rot": randf() * TAU,
			"spin": randf_range(-9.0, 9.0),
			"col": DEBRIS_COLORS[randi() % DEBRIS_COLORS.size()],
		})
	var node := Debris.new()
	node.setup(at, frag, DEBRIS_LIFE)
	_host.add_child(node)
	node.add_to_group(DEBRIS_GROUP)


func _live_debris() -> int:
	if _tree == null:
		return 0
	return _tree.get_nodes_in_group(DEBRIS_GROUP).size()


func live_debris() -> int:
	return _live_debris()


# ---------------- 生命周期 ----------------
func _on_host_exiting() -> void:
	if _hit_active:
		_hit_active = false
		Engine.time_scale = 1.0
