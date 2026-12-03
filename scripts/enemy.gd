## 敌人：功能键战斗的对手（设计书 §2.5）
## 具备可格挡 / 必须闪避 两类攻击、破防槽、被处决
extends CharacterBody2D

const BLOCKABLE_COLOR := Color(1.0, 0.62, 0.25, 1.0)   # 橙：可格挡（战斗信号，固定）
const UNBLOCKABLE_COLOR := Color(0.85, 0.25, 0.95, 1.0) # 紫：必须闪避（战斗信号，固定）

## R5/R6：红色只给敌人，陷阱用暗红/暗绿（见 trap.gd 的 COL_*）。
## 敌人在明度/饱和度上必须高于陷阱——亮红 = 该打，暗红 = 该躲。
const ENEMY_BRIGHT_RED := Color(1.0, 0.29, 0.29, 1.0)   # #ff4a4a 亮红
const ENEMY_ELITE_PURPLE := Color(0.54, 0.16, 0.54, 1.0) # #8a2a8a 深紫

## 单次近战命中给玩家格挡槽的贡献（与子弹 guard_damage 同量级）
const GUARD_PER_HIT := 3.0

var target: Node2D = null
var max_hp := 3
var hp := 3
var speed := 74.0
var touch_damage := 1
var guard_max := 10.0
var guard := 0.0
var broken := false
var broken_t := 0.0
var kind := "melee"            # melee / charger / ranged
var locked_on := false

var _atk_cd := 1.4
var _windup := 0.0
var _windup_total := 0.0
var _attack_blockable := true
var _attacking := false
var _dash_dir := Vector2.ZERO
var _dash_t := 0.0
var _flash := 0.0
var _knock := Vector2.ZERO
var _hit_done := false

@onready var _sprite: ColorRect = $Sprite

## 场景架构重构 §四：敌人绘制走 AnimatedSprite2D（碰撞/速度/AI 全不变）
var _anim_sprite: AnimatedSprite2D = null
## 外观类型：用于选贴图（与 kind 行为类型解耦，换图不影响 AI）
var visual_type := "bandit"

const FRAME_PATHS := {
	"bandit": "res://assets/sprites/enemies/bandit_frames.tres",
	"dog": "res://assets/sprites/enemies/dog_frames.tres",
	"thug": "res://assets/sprites/enemies/thug_frames.tres",
	"ranged": "res://assets/sprites/enemies/ranged_frames.tres",
}

func _ready() -> void:
	add_to_group("enemies")
	_atk_cd = randf_range(0.7, 1.6)
	if kind == "charger":
		speed = 96.0
		max_hp = 4
		hp = 4
		guard_max = 14.0
	elif kind == "ranged":
		speed = 58.0
		max_hp = 3
		hp = 3
		guard_max = 8.0
	hp = max_hp
	if _sprite != null:
		_sprite.visible = false
	# 场景架构重构：加载外观贴图（找不到时静默回退到 _draw）
	_anim_sprite = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _anim_sprite != null:
		var path: String = FRAME_PATHS.get(visual_type, FRAME_PATHS["bandit"])
		if ResourceLoader.exists(path):
			var sf := load(path) as SpriteFrames
			if sf != null:
				_anim_sprite.sprite_frames = sf
				_reload_kenney_texture()
				_anim_sprite.play("idle")
	_paint()
	queue_redraw()

## 阶段四：优先用 Kenney 8×8 怪物图（换 PNG 即生效），没有就保持占位图
func _reload_kenney_texture() -> void:
	if _anim_sprite == null or _anim_sprite.sprite_frames == null:
		return
	var path := "res://assets/sprites/kenney_enemy.png"
	if visual_type == "ranged":
		path = "res://assets/sprites/kenney_enemy_ranged.png"
	elif visual_type == "dog":
		path = "res://assets/sprites/kenney_enemy_alt.png"
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var buf: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	var img := Image.new()
	if img.load_png_from_buffer(buf) != OK:
		return
	var tex := ImageTexture.create_from_image(img)
	for anim in ["idle", "walk", "attack", "hurt", "death"]:
		if _anim_sprite.sprite_frames.has_animation(anim):
			for i in range(_anim_sprite.sprite_frames.get_frame_count(anim)):
				_anim_sprite.sprite_frames.set_frame(anim, i, tex)

func _paint() -> void:
	if _sprite != null:
		_sprite.color = _body_color()
	# 贴图模式：用 modulate 表达状态（破防灰 / 受击白闪 / 攻击预警染色）
	if _anim_sprite != null and _anim_sprite.sprite_frames != null:
		var c := _body_color()
		# 常态贴图不改色；只有特殊状态才染色
		if broken:
			_anim_sprite.modulate = Color(0.55, 0.55, 0.62, 1.0)
		elif _flash > 0.0:
			_anim_sprite.modulate = Color(1.5, 1.5, 1.5, 1.0)
		elif _attacking:
			_anim_sprite.modulate = c.lightened(0.2)
		else:
			_anim_sprite.modulate = Color(1, 1, 1, 1)
		var anim := "attack" if _attacking else ("hurt" if broken else "walk" if velocity.length() > 5.0 else "idle")
		if _anim_sprite.sprite_frames.has_animation(anim) and _anim_sprite.animation != anim:
			_anim_sprite.play(anim)
	queue_redraw()

## 本体颜色：破防灰 / 受击白闪 / 攻击预警橙紫 / 常态按类型
func _body_color() -> Color:
	if broken:
		return Color(0.45, 0.45, 0.5, 1.0)
	if _flash > 0.0:
		return Color(1, 1, 1, 1)
	if _attacking:
		return BLOCKABLE_COLOR if _attack_blockable else UNBLOCKABLE_COLOR
	match kind:
		"charger":
			return ENEMY_BRIGHT_RED
		"ranged":
			# 精英/远程 = 深紫 + 金边（在 _draw 里画），和陷阱暗绿区分
			return ENEMY_ELITE_PURPLE
		_:
			return ENEMY_BRIGHT_RED

## 状态叠加绘制（场景架构重构 §5.3）：
## 本体已由 AnimatedSprite2D 贴图承担；这里只画"状态"——破防外圈、血条、破防槽。
## 铁律：碰撞/速度/AI/攻击帧全不变，只换绘制方式。
func _draw() -> void:
	# 阶段二 §2.3：状态绘制尺寸 ÷4（碰撞体半径 11 保持不变，只缩视觉）
	var r := 4.0

	# 破防时加外圈提示（可处决）
	if broken:
		draw_arc(Vector2.ZERO, r + 1.5, 0.0, TAU, 22, Color(1.0, 0.9, 0.3, 0.95), 1.0)

	# 血条：只在未满血时显示，避免满屏血条
	if hp < max_hp and max_hp > 0:
		var w := 6.0
		var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
		draw_rect(Rect2(-w * 0.5, -r - 3.0, w, 1.0), Color(0.08, 0.07, 0.10, 0.9), true)
		draw_rect(Rect2(-w * 0.5, -r - 3.0, w * ratio, 1.0), Color(0.95, 0.35, 0.35, 1.0), true)

	# 破防槽：格挡累积进度可见
	if guard_max > 0.0 and guard > 0.0 and not broken:
		var gw := 6.0
		var gr := clampf(guard / guard_max, 0.0, 1.0)
		draw_rect(Rect2(-gw * 0.5, -r - 1.5, gw, 1.0), Color(0.08, 0.07, 0.10, 0.8), true)
		draw_rect(Rect2(-gw * 0.5, -r - 1.5, gw * gr, 1.0), Color(0.4, 0.9, 1.0, 1.0), true)

func _physics_process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
	_knock = _knock.move_toward(Vector2.ZERO, 900.0 * delta)

	if broken:
		broken_t -= delta
		velocity = _knock
		move_and_slide()
		_paint()
		if broken_t <= 0.0:
			_recover()
		return

	if not is_instance_valid(target):
		return

	var to: Vector2 = target.global_position - global_position
	var dist := to.length()
	var dir := to.normalized() if dist > 0.001 else Vector2.ZERO

	if _attacking:
		velocity = _dash_dir * 210.0 if _dash_t > 0.0 else Vector2.ZERO
		if _dash_t > 0.0:
			_dash_t -= delta
		move_and_slide()
		_check_melee_hit()
		_paint()
		return

	# 逼近但保持攻击距离
	var desired := 26.0 if kind != "ranged" else 150.0
	if kind == "ranged" and dist < 90.0:
		velocity = -dir * speed
	elif dist > desired:
		velocity = dir * speed
	else:
		velocity = Vector2.ZERO
	if _windup > 0.0:
		velocity = Vector2.ZERO
	velocity += _knock
	move_and_slide()
	_paint()

	_atk_cd -= delta
	if _windup > 0.0:
		_windup -= delta
		if _windup <= 0.0:
			_release_attack()
	elif _atk_cd <= 0.0 and dist < (44.0 if kind != "ranged" else 320.0):
		_begin_attack(dir)

func _begin_attack(dir: Vector2) -> void:
	_attacking = true
	_dash_dir = dir
	# 30% 概率出"必须闪避"的攻击
	_attack_blockable = randf() > 0.3
	_windup_total = 0.5 if _attack_blockable else 0.72
	_windup = _windup_total
	_atk_cd = randf_range(1.3, 2.2)
	_paint()

func _release_attack() -> void:
	if kind == "ranged":
		_spawn_shot(_dash_dir)
		_attacking = false
		return
	_dash_t = 0.18
	_hit_done = false
	var tree := get_tree()
	tree.create_timer(0.18).timeout.connect(_end_attack)
	# 冲锋位移由 _physics_process 驱动；接触判伤见 _check_melee_hit()

## 冲锋接触判伤：本次攻击只结算一次，避免连续帧重复扣血
func _check_melee_hit() -> void:
	if _hit_done or not is_instance_valid(target):
		return
	var reach := 26.0
	if global_position.distance_to(target.global_position) > reach:
		return
	if not target.has_method("receive_hit"):
		return
	_hit_done = true
	# 传 self 作为 attacker，完美格挡可反伤（设计书 §2.5）
	target.call("receive_hit", touch_damage, GUARD_PER_HIT, _attack_blockable, self)

func _end_attack() -> void:
	_attacking = false
	_dash_t = 0.0
	_hit_done = false
	_paint()

func _spawn_shot(dir: Vector2) -> void:
	var scene := preload("res://scenes/bullet.tscn")
	var b: Area2D = scene.instantiate()
	b.global_position = global_position
	b.set("direction", dir)
	b.set("hostile", true)
	b.set("blockable", _attack_blockable)
	b.set("shooter", self)   # 完美格挡反伤来源
	get_parent().add_child(b)

func take_damage(amount: int, from: Vector2 = Vector2.ZERO) -> void:
	if broken:
		# 破防中受到伤害提升
		hp -= amount * 2
	else:
		hp -= amount
	_flash = 0.1
	if from != Vector2.ZERO:
		_knock = (global_position - from).normalized() * 120.0
	if hp <= 0:
		_die()
	else:
		_paint()

## 格挡成功时累积破防
func add_guard(amount: float, from: Vector2) -> void:
	guard += amount
	_knock = (global_position - from).normalized() * 90.0
	if guard >= guard_max:
		_break()

func _break() -> void:
	broken = true
	broken_t = 2.6
	guard = 0.0
	_paint()

func _recover() -> void:
	broken = false
	guard = 0.0
	_atk_cd = randf_range(0.6, 1.2)
	_paint()

func execute() -> void:
	if not broken:
		return
	hp = 0
	_die()

func _die() -> void:
	remove_from_group("enemies")
	var battle := get_parent().get_parent()
	if battle != null and battle.has_method("on_enemy_killed"):
		battle.call("on_enemy_killed", self)
	queue_free()

func is_blockable_attack() -> bool:
	return _attack_blockable
