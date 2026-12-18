## 敌人：功能键战斗的对手（设计书 §2.5）
## 具备可格挡 / 必须闪避 两类攻击、破防槽、被处决
extends CharacterBody2D
const FontUtil := preload("res://scripts/font_util.gd")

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
var speed := 18.5
var touch_damage := 1
## 合并轮：荣誉对敌人的影响（§1.6）
var _honor_tier := "mid"
var guard_max := 10.0
var guard := 0.0
var broken := false
var broken_t := 0.0
var kind := "melee"            # melee / charger / ranged / shield / bomber / healer
var locked_on := false
## 2026-12-15：精英标记（由 battle.gd 从遭遇数据传入）。只改外观缩放/描边/掉料，不动 AI 数值。
var elite := false
var boss := false

## ---- 新增三种 kind 的专属参数（不改既有三种的任何数值）----
const SHIELD_SPEED := 12.0            # 盾兵移速（硬约束：12）

## 破防僵直时长（秒）。
## 原来在 _break() 里写死 2.6，配合"完美格挡 ×3 破防值"，
## 一次格挡就能让野狗/自爆兵破防并僵直近 3 秒，观感像 AI 卡死。
## 1.6 秒够玩家走到面前按 R 处决，又不至于让人以为敌人不动了。
const BROKEN_TIME := 1.6
const SHIELD_FRONT_HALF_ARC := PI * 0.5  # 正面扇形半角 90°：120° 锥内才算正面
const SHIELD_FRONT_REDUCTION := 0.5   # 正面减伤 50%
const BOMBER_FUSE := 1.5              # 自爆引信 1.5 秒
const BOMBER_BLAST_RADIUS := 30.0     # 范围伤害半径 30（320 逻辑像素尺度）
const BOMBER_BLAST_DAMAGE := 2        # 自爆伤害（不分敌我）
const BOMBER_TRIGGER_RANGE := 16.0    # 靠近到该距离开始引信
const BOMBER_SPEED := 20.0            # 自爆兵移速（兜底值，data 可覆盖）
const HEALER_INTERVAL := 3.0          # 每 3 秒治疗一次
const HEALER_AMOUNT := 1              # 每次回 1 HP
const HEALER_RANGE := 30.0            # 治疗半径（与自爆同尺度，便于围绕队友站位）
const HEALER_SPEED := 14.0            # 治疗兵移速（兜底值，data 可覆盖）
const HEALER_KEEP_DIST := 40.0        # 与玩家保持的中距离

## 新增视觉色（不改 assets，只用 _draw / modulate）
const SHIELD_WARD_COLOR := Color(0.35, 0.75, 1.0, 0.30)  # 半透明防护蓝
const BOMBER_FLASH_COLOR := Color(1.0, 0.12, 0.12, 1.0) # 闪红
const HEALER_GLOW_COLOR := Color(0.25, 1.0, 0.45, 0.45)  # 绿色微光

## 新增运行状态（全部新变量，既有状态机字段不动）
var _face_dir := Vector2.RIGHT        # 盾兵朝向（也用于其它新兵种的朝向显示）
var _fuse_left := -1.0                # bomber 引信剩余；<0 = 未点燃
var _fuse_tick := 0.0                 # 闪红相位累加
var _heal_cd := HEALER_INTERVAL       # healer 下次治疗倒计时
var _glow_t := 0.0                    # healer 微光呼吸相位
var _exploded := false                # bomber 自爆是否已结算（防重入）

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
## 预警动画时钟（所有兵种统一在 _physics_process 顶部累加，用于脉冲呼吸）
var _anim_t := 0.0

## 攻击预警统一半径增量：地面进度环画在敌人脚下，俯视角压扁为椭圆
const TELEGRAPH_RING_EXTRA := 4.2

@onready var _sprite: ColorRect = $Sprite

## 场景架构重构 §四：敌人绘制走 AnimatedSprite2D（碰撞/速度/AI 全不变）
var _anim_sprite: AnimatedSprite2D = null
## 外观类型：用于选贴图（与 kind 行为类型解耦，换图不影响 AI）
var visual_type := "bandit"
## 战斗台词是否已说过（每个敌人只说一次）
var _banter_done := false

## 角色帧表（由 tools/gen_character_sprites.py 从 Kenney tileset 生成）
## 每个角色 8 帧：idle / walk×2 / attack×2 / block / hurt / death
const CHARS_DIR := "res://assets/sprites/chars/%s/%s_frames.tres"

## visual_type → 帧表名。ranged 类按具体类型分流，不再共用一个贴图。
const VISUAL_TO_CHAR := {
	"bandit": "bandit",
	"dog": "dog",
	"thug": "thug",
	"deserter": "deserter",
	"ambusher": "ambusher",
	"bowman": "bowman",
	"ranged": "deserter",     # 兜底：未知远程走逃兵外观
}

## 合并轮：荣誉对敌人的影响（设计书 §1.6「低荣誉时敌人更凶（通缉/围剿）」
## 「高荣誉时部分敌人可谈判跳过」）。
## 由 battle.gd 在生成敌人后调用，不在 _ready 里读 GameState，
## 这样 enemy.gd 仍然可以脱离全局状态单独测试。
func apply_honor_scaling(tier: String) -> void:
	_honor_tier = tier
	if tier == "low":
		# 低荣誉：更凶 —— 移速 +18%，攻击间隔 -22%，伤害 +1
		speed *= 1.18
		_atk_cd *= 0.78
		touch_damage += 1
	elif tier == "high":
		# 高荣誉：世界对你温和一些，攻击间隔 +12%
		_atk_cd *= 1.12
	queue_redraw()

## 该敌人是否可被谈判跳过（高荣誉 + 非自爆/治疗这种极端单位）
## 设计书说"部分敌人可谈判"，所以不是全部。
func is_negotiable() -> bool:
	if _honor_tier != "high":
		return false
	if kind == "bomber" or kind == "healer":
		return false
	return true

func _ready() -> void:
	add_to_group("enemies")
	_atk_cd = randf_range(0.7, 1.6)
	if kind == "charger":
		speed = 24.0
		max_hp = 4
		hp = 4
		guard_max = 14.0
	elif kind == "ranged":
		speed = 14.5
		max_hp = 3
		hp = 3
		guard_max = 8.0
	# ---- 新增三种：只设自己的数值，绝不动上面 melee/charger/ranged 的分支 ----
	# 与既有 charger/ranged 同一套约定：_ready 写兜底值，battle.gd 在入树后再用
	# encounters.json 的 hp 覆盖（见 battle.gd _spawn_enemy_from_encounter 末尾的 set("hp")）。
	elif kind == "shield":
		speed = SHIELD_SPEED
		max_hp = 6
		guard_max = 16.0
	elif kind == "bomber":
		speed = BOMBER_SPEED
		max_hp = 2
		guard_max = 4.0
	elif kind == "healer":
		speed = HEALER_SPEED
		max_hp = 4
		guard_max = 8.0
		_heal_cd = HEALER_INTERVAL
	hp = max_hp
	if _sprite != null:
		_sprite.visible = false
	# 场景架构重构：加载外观贴图（找不到时静默回退到 _draw）
	_anim_sprite = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _anim_sprite != null:
		var char_name: String = VISUAL_TO_CHAR.get(visual_type, "bandit")
		# 合并轮美术升级：优先用重绘版 32×32 帧表（chars2/<角色>），
		# 缺失时回退原 16×16 帧表。向后兼容 —— 老素材仍然能用。
		var hd_path := "res://assets/sprites/chars2/%s/%s_frames.tres" % [char_name, char_name]
		var used_hd := false
		if ResourceLoader.exists(hd_path):
			var hd_sf := load(hd_path) as SpriteFrames
			if hd_sf != null:
				_anim_sprite.sprite_frames = hd_sf
				_anim_sprite.centered = true
				_anim_sprite.scale = Vector2.ONE
				# 新图 32×32，脚底在画布 y≈30（中心 16），角色节点原点在脚附近：
				# 向上偏移 7px 让脚踩在地面
				_anim_sprite.offset = Vector2(0, -7)
				_anim_sprite.play("idle")
				used_hd = true
		if not used_hd:
			var path := CHARS_DIR % [char_name, char_name]
			if ResourceLoader.exists(path):
				var sf := load(path) as SpriteFrames
				if sf != null:
					_anim_sprite.sprite_frames = sf
					_anim_sprite.play("idle")
	_paint()
	if elite:
		_apply_elite_look()
	queue_redraw()

## 精英外观：体型略大（贴图 ×1.18）、脚下金色光环（_draw 里画）、名字条（_draw 里画）。
## 数值（hp/guard/damage）在 battle.gd 生成时已按遭遇数据放大，这里不重复乘。
func _apply_elite_look() -> void:
	if _anim_sprite != null:
		_anim_sprite.scale = Vector2(1.18, 1.18)
		_anim_sprite.position = Vector2(0, 0)
	if _sprite != null:
		_sprite.scale = Vector2(1.18, 1.18)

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
		elif _attacking or _windup > 0.0:
			_anim_sprite.modulate = c.lightened(0.2)
		elif kind == "shield":
			# 盾兵：半透明防护色（贴图染蓝 + 降低不透明度），逼玩家绕后
			_anim_sprite.modulate = Color(0.55, 0.85, 1.0, 0.6)
		elif kind == "bomber" and _fuse_left >= 0.0:
			# 自爆兵：引信期间闪红（用相位切换亮/暗红）
			var bright := fmod(_fuse_tick * 12.0, 2.0) < 1.0
			_anim_sprite.modulate = Color(1.4, 0.15, 0.15, 1.0) if bright else Color(0.6, 0.05, 0.05, 1.0)
		elif kind == "healer":
			# 治疗兵：绿色微光（呼吸式明暗）
			var breathe := 0.85 + 0.25 * sin(_glow_t * 3.0)
			_anim_sprite.modulate = Color(0.5 * breathe, 1.3 * breathe, 0.65 * breathe, 1.0)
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
	if _attacking or _windup > 0.0:
		return BLOCKABLE_COLOR if _attack_blockable else UNBLOCKABLE_COLOR
	match kind:
		"charger":
			return ENEMY_BRIGHT_RED
		"ranged":
			# 精英/远程 = 深紫 + 金边（在 _draw 里画），和陷阱暗绿区分
			return ENEMY_ELITE_PURPLE
		"shield":
			return SHIELD_WARD_COLOR
		"bomber":
			# 引信点燃后闪红；未点燃为非攻击状态，用深红本体
			return BOMBER_FLASH_COLOR if _fuse_left >= 0.0 else ENEMY_BRIGHT_RED
		"healer":
			return HEALER_GLOW_COLOR
		_:
			return ENEMY_BRIGHT_RED

## 状态叠加绘制（场景架构重构 §5.3）：
## 本体已由 AnimatedSprite2D 贴图承担；这里只画"状态"——破防外圈、血条、破防槽。
## 铁律：碰撞/速度/AI/攻击帧全不变，只换绘制方式。
func _draw() -> void:
	# 阶段二 §2.3：状态绘制尺寸 ÷4（碰撞体半径 11 保持不变，只缩视觉）
	var r := 4.0
	# 精英：脚下金色光环 + 头顶小名条（只表现，不改行为）
	if elite:
		var gm := 0.75 + 0.25 * sin(_anim_t * 3.0)
		_draw_ellipse(Vector2(0.0, 2.0), r + 2.6, (r + 2.6) * 0.6, Color(0.98, 0.80, 0.36, 0.55 * gm), 1.2)
		var ft: Font = FontUtil.get_font()
		if ft != null:
			var tag := "头目" if boss else "精英"
			var tw := ft.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
			draw_string(ft, Vector2(-tw * 0.5 + 1.0, -r - 6.0 + 1.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(0.03, 0.02, 0.01, 0.9))
			draw_string(ft, Vector2(-tw * 0.5, -r - 6.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(1.0, 0.86, 0.48, 1.0))

	# 破防时加外圈提示（可处决）
	if broken:
		draw_arc(Vector2.ZERO, r + 1.5, 0.0, TAU, 22, Color(1.0, 0.9, 0.3, 0.95), 1.0)

	# ---- 攻击预警（所有兵种统一）----
	# 可格挡 = 橙 / 必须闪避 = 紫；脚下椭圆环随前摇进度向内收紧，越接近出手越亮。
	if not broken:
		if _windup > 0.0 and _windup_total > 0.0:
			_draw_windup_telegraph()
		elif kind == "bomber" and _fuse_left >= 0.0:
			_draw_bomber_blast_ring()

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

	# ---- 新增三种 kind 的视觉提示（既有三种不进入这些分支，绘制完全不变）----
	match kind:
		"shield":
			# 半透明防护色：正面一道弧形盾墙 + 朝向箭头，明确"要绕后"
			var a := _face_dir.angle()
			draw_arc(Vector2.ZERO, r + 1.2, a - SHIELD_FRONT_HALF_ARC,
				a + SHIELD_FRONT_HALF_ARC, 16, SHIELD_WARD_COLOR, 2.0)
			var tip := _face_dir * (r + 3.0)
			draw_line(Vector2.ZERO, tip, Color(0.6, 0.9, 1.0, 0.8), 1.0)
		"bomber":
			# 引信：点燃后红色脉冲环越收越紧
			if _fuse_left >= 0.0:
				var progress := 1.0 - clampf(_fuse_left / BOMBER_FUSE, 0.0, 1.0)
				var pulse := 0.4 + 0.6 * progress
				draw_arc(Vector2.ZERO, r + 2.0 + 2.0 * (1.0 - progress),
					0.0, TAU * maxf(0.05, pulse), 20, Color(1.0, 0.1, 0.1, 0.9), 1.0)
			else:
				draw_arc(Vector2.ZERO, r + 1.0, 0.0, TAU, 16, Color(0.8, 0.2, 0.2, 0.4), 1.0)
		"healer":
			# 绿色微光：底部柔光圈 + 呼吸点
			draw_arc(Vector2.ZERO, r + 1.5, 0.0, TAU, 16, Color(0.25, 1.0, 0.45, 0.35), 1.0)
			var gp := 0.5 + 0.5 * sin(_glow_t * 3.0)
			draw_circle(Vector2(0, r + 2.0), 1.0 + gp, Color(0.4, 1.0, 0.6, 0.3 + 0.3 * gp))

## 预警颜色口径：盾兵攻击恒可格挡（橙）；自爆兵范围爆炸不可格挡（紫）；
## 其余按本次攻击的 blockable 决定。
func _telegraph_color() -> Color:
	if kind == "shield":
		return BLOCKABLE_COLOR
	if kind == "bomber":
		return UNBLOCKABLE_COLOR
	return BLOCKABLE_COLOR if _attack_blockable else UNBLOCKABLE_COLOR

## 画一个压扁的椭圆（俯视角的地面提示环）
func _draw_ellipse(center: Vector2, rx: float, ry: float, col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	var segs := 20
	for i in range(segs + 1):
		var a := TAU * float(i) / float(segs)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	draw_polyline(pts, col, width, true)

## 出手前摇的可读预警：外圈从大收到小 + 固定内圈 + 朝向短刺
func _draw_windup_telegraph() -> void:
	var progress := clampf(1.0 - _windup / _windup_total, 0.0, 1.0)
	var col := _telegraph_color()
	var pulse := 0.55 + 0.45 * absf(sin(_anim_t * (10.0 + 14.0 * progress)))
	var c := Color(col.r, col.g, col.b, 0.9 * pulse)
	var center := Vector2(0.0, 2.0)
	var rx := lerpf(10.0, 5.5, progress)
	_draw_ellipse(center, rx, rx * 0.6, c, 1.4)
	_draw_ellipse(center, 5.5, 3.3, Color(col.r, col.g, col.b, 0.35), 1.0)
	if _dash_dir.length_squared() > 0.0001:
		var tip := _dash_dir * (rx + 2.0)
		draw_line(center + _dash_dir * 4.0, center + tip, c, 1.4)

## 自爆兵引信期的爆炸范围预警：实际伤害半径 30，紫色 = 不可格挡、必须离开
func _draw_bomber_blast_ring() -> void:
	var progress := clampf(1.0 - _fuse_left / BOMBER_FUSE, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * absf(sin(_fuse_tick * (8.0 + 12.0 * progress)))
	var col := UNBLOCKABLE_COLOR
	var center := Vector2(0.0, 2.0)
	_draw_ellipse(center, BOMBER_BLAST_RADIUS, BOMBER_BLAST_RADIUS * 0.6,
		Color(col.r, col.g, col.b, 0.55 + 0.4 * pulse), 1.4)
	var rx := lerpf(BOMBER_BLAST_RADIUS, 6.0, progress)
	_draw_ellipse(center, rx, rx * 0.6, Color(col.r, col.g, col.b, 0.85), 1.0)

func _physics_process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
	_knock = _knock.move_toward(Vector2.ZERO, 900.0 * delta)
	_anim_t += delta

	# ---- 新增三种 kind：各自独立分支，在既有状态机之前分流，绝不改 melee/charger/ranged ----
	if kind == "shield" or kind == "bomber" or kind == "healer":
		_run_new_kind(delta)
		return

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

	# 前摇（预警期）：此时 _attacking 已经是 true，但还没到出手帧。
	# 【2026-12-15 修】原来 _windup 的倒计时写在下面，而 _attacking 为 true 时会提前 return，
	# 导致前摇永远走不完：敌人起手当帧就判伤，并永久僵在 _attacking 状态（既不出手也不追人）。
	if _windup > 0.0:
		_windup -= delta
		velocity = _knock
		move_and_slide()
		if _windup <= 0.0:
			_release_attack()
		_paint()
		return

	if _attacking:
		# 只有出手帧（_release_attack 之后）才能判伤；前摇阶段绝不造成伤害
		if _dash_t > 0.0:
			velocity = _dash_dir * 210.0
			_dash_t -= delta
			move_and_slide()
			_check_melee_hit()
		else:
			velocity = Vector2.ZERO
			move_and_slide()
		_paint()
		return

	# 逼近但保持攻击距离
	var desired := 6.5 if kind != "ranged" else 37.5
	if kind == "ranged" and dist < 22.5:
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
	if _atk_cd <= 0.0 and not _attacking and _windup <= 0.0 and dist < (11.0 if kind != "ranged" else 80.0):
		_begin_attack(dir)

func _begin_attack(dir: Vector2) -> void:
	_attacking = true
	_dash_dir = dir
	# 30% 概率出"必须闪避"的攻击
	_attack_blockable = randf() > 0.3
	_windup_total = 0.5 if _attack_blockable else 0.72
	_windup = _windup_total
	_anim_t = 0.0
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
	# 新增 shield 分支：正面减伤 50%（攻击者位置 from + 自身朝向）。
	# 其余 kind 原样透传，既有三种的手感/数值完全不变。
	amount = _damage_after_kind(amount, from)
	if broken:
		# 破防中受到伤害提升
		hp -= amount * 2
	else:
		hp -= amount
	_flash = 0.1
	if from != Vector2.ZERO:
		_knock = (global_position - from).normalized() * 120.0
	# 战斗台词：血量首次掉到一半时冒一句（每个敌人只一次）
	_maybe_banter()
	if hp <= 0:
		_die()
	else:
		_paint()

## 战斗台词：血量首次掉到 50% 以下时，冒一句"这个敌人自己的话"。
## 每个敌人实例只说一次（_banter_done 守卫）。
## 不暂停游戏、不抢输入：气泡 1.5 秒自己消失。
func _maybe_banter() -> void:
	if _banter_done:
		return
	if hp > max_hp / 2:
		return
	_banter_done = true
	# 从 battle 注入的 story 组件取词；没有就静默跳过（据点/测试环境）
	var st = get_meta("story_trigger") if has_meta("story_trigger") else null
	if st == null or not is_instance_valid(st):
		st = _find_story_trigger()
	if st == null:
		return
	if not st.has_method("pick_banter_for"):
		return
	var line: String = str(st.call("pick_banter_for", self, visual_type))
	if line == "":
		return
	if st.has_method("show_bubble"):
		st.call("show_bubble", line, global_position + Vector2(0, -16))

## 向上找 battle 场景里的 story 组件（约定挂在根节点的 "StoryTrigger" 子节点）
func _find_story_trigger() -> Node:
	var n := get_parent()
	while n != null:
		var s := n.get_node_or_null("StoryTrigger")
		if s != null:
			return s
		n = n.get_parent()
	return null

## 格挡成功时累积破防
func add_guard(amount: float, from: Vector2) -> void:
	guard += amount
	_knock = (global_position - from).normalized() * 90.0
	if guard >= guard_max:
		_break()

func _break() -> void:
	broken = true
	# 破防僵直时长。原来 2.6 秒太长 —— 玩家格挡一次敌人就站着不动快 3 秒，
	# 看起来像"卡死"而不是"破防"。1.6 秒足够玩家打出处决，又不会让人怀疑 bug。
	broken_t = BROKEN_TIME
	guard = 0.0
	# 破防瞬间的打击感：给一次「break」震屏（弱于击杀/处决，强于普通命中）
	var j = get_meta("juice") if has_meta("juice") else null
	if j == null:
		var root_node := get_tree().current_scene if is_inside_tree() else null
		if root_node != null and root_node.get("_juice") != null:
			j = root_node.get("_juice")
	if j != null and is_instance_valid(j) and j.has_method("shake_tier"):
		j.call("shake_tier", "guard_break")
	# 破防音效（Sfx 是 autoload；缺失时静默）
	var s := get_node_or_null("/root/Sfx")
	if s != null and s.has_method("play"):
		s.call("play", "guard_break")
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

# ==================================================================
# 新增三种 kind（shield / bomber / healer）
# 全部为新增函数 + _physics_process 顶部的分流；既有 melee/charger/ranged
# 的 _ready / _paint / _body_color / _draw / _physics_process / take_damage
# 逻辑分支均未改动，只追加 elif / match 新分支。
# ==================================================================

func _run_new_kind(delta: float) -> void:
	_glow_t += delta
	_fuse_tick += delta
	if broken:
		# 破防仍是全兵种共享的"可处决"状态，沿用原计时/击退/恢复
		broken_t -= delta
		velocity = _knock
		move_and_slide()
		_paint()
		if broken_t <= 0.0:
			_recover()
		return
	if not is_instance_valid(target):
		_paint()
		return
	match kind:
		"shield":
			_tick_shield(delta)
		"bomber":
			_tick_bomber(delta)
		"healer":
			_tick_healer(delta)
	_paint()

func _tick_shield(delta: float) -> void:
	# 慢速逼近，始终面向玩家：正面 120° 减伤，逼玩家绕后
	var to: Vector2 = target.global_position - global_position
	var dist := to.length()
	if dist > 0.001:
		_face_dir = to.normalized()

	# 出手前摇：复用既有 _windup/_attacking 字段，保证「有预警、可格挡」的战斗规则一致
	if _attacking:
		velocity = Vector2.ZERO
		move_and_slide()
		_windup -= delta
		if _windup <= 0.0:
			_attacking = false
			_hit_done = false
			_atk_cd = 1.6
			if dist < 14.0 and target.has_method("receive_hit"):
				target.call("receive_hit", touch_damage, GUARD_PER_HIT, true, self)
		return

	velocity = _face_dir * speed if dist > 6.5 else Vector2.ZERO
	velocity += _knock
	move_and_slide()
	_atk_cd -= delta
	if _atk_cd <= 0.0 and dist < 12.0:
		_attacking = true
		_attack_blockable = true
		_windup_total = 0.5
		_windup = 0.5
		_dash_dir = _face_dir
		_anim_t = 0.0

func _tick_bomber(delta: float) -> void:
	# 靠近目标 → 点燃引信 1.5s → 范围 30 不分敌我自爆
	var to: Vector2 = target.global_position - global_position
	var dist := to.length()
	if dist > 0.001:
		_face_dir = to.normalized()
	if _fuse_left < 0.0:
		velocity = _face_dir * speed if dist > 5.0 else Vector2.ZERO
		velocity += _knock
		move_and_slide()
		if dist <= BOMBER_TRIGGER_RANGE:
			_fuse_left = BOMBER_FUSE
	else:
		# 引信期间不再移动（闪红预警，给玩家 1.5s 逃跑窗口）
		velocity = Vector2.ZERO
		move_and_slide()
		_fuse_left -= delta
		if _fuse_left <= 0.0:
			_explode()

func _explode() -> void:
	# 防重入：引信帧与显式调用都可能触达，只结算一次
	if _exploded:
		return
	if not is_inside_tree():
		return
	_exploded = true
	# 范围伤害：玩家 + 所有敌人（含队友），不分敌我
	var victims: Array = []
	if is_instance_valid(target) and target.has_method("receive_hit"):
		victims.append(target)
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e != self and e.has_method("take_damage"):
			victims.append(e)
	for v in victims:
		if not is_instance_valid(v):
			continue
		if global_position.distance_to(v.global_position) > BOMBER_BLAST_RADIUS:
			continue
		if v.has_method("receive_hit"):
			v.call("receive_hit", BOMBER_BLAST_DAMAGE, 0.0, false, null)
		elif v.has_method("take_damage"):
			v.call("take_damage", BOMBER_BLAST_DAMAGE, global_position)
	# 自爆自身：走既有 _die() 通道（battle.on_enemy_killed → 计击杀/掉落），
	# 不自建 parent 链，避免与 _die 重复计数
	_die()

func _tick_healer(delta: float) -> void:
	# 不攻击：远离玩家、缓慢游走，定期治疗附近敌人（不含自己）
	var to: Vector2 = target.global_position - global_position
	var dist := to.length()
	if dist > 0.001:
		_face_dir = to.normalized()
	# 与玩家保持中距离，避免被顺手清掉
	if dist < HEALER_KEEP_DIST:
		velocity = -_face_dir * speed
	else:
		velocity = Vector2.ZERO
	velocity += _knock
	move_and_slide()
	_heal_cd -= delta
	if _heal_cd <= 0.0:
		_heal_cd = HEALER_INTERVAL
		_do_heal_pulse()

## 治疗脉冲：只治「附近队友」，不含自己。
## 规范是「给附近敌人回 1 HP」，自愈会让治疗兵变成打不死的钉子，偏离"优先击杀"的设计意图。
func _do_heal_pulse() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e == self:
			continue
		if global_position.distance_to(e.global_position) > HEALER_RANGE:
			continue
		# 只回活着的敌人；每种 hp 上限不同
		var cur := int(e.get("hp"))
		var mx := int(e.get("max_hp"))
		if mx <= 0 or cur >= mx:
			continue
		e.set("hp", mini(mx, cur + HEALER_AMOUNT))

## 盾兵正面判定：from 为攻击者位置，_face_dir 为自身朝向。
## 攻击者位于正面 120° 锥内 → 伤害减半；侧面/背后无减伤。
## 供验证脚本与 take_damage 共用，保证角度口径唯一。
func is_front_hit(from: Vector2) -> bool:
	if from == Vector2.ZERO:
		return false
	var to: Vector2 = from - global_position
	if to.length_squared() < 0.0001:
		return false
	return absf(_face_dir.angle_to(to.normalized())) <= SHIELD_FRONT_HALF_ARC

func _damage_after_kind(amount: int, from: Vector2) -> int:
	if kind == "shield" and not broken and is_front_hit(from):
		# 正面减伤 50%：向上取整保底 1 点，伤害不会归零
		return maxi(1, int(ceil(float(amount) * (1.0 - SHIELD_FRONT_REDUCTION))))
	return amount
