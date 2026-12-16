## 命中反馈特效（2026-12-16）：伤害数字 + 命中火花 + 冲击环
## 打击感优化的核心补件：此前命中只有震屏/顿帧/碎片，看不到具体伤害值，
## 也没有刀砍在敌人身上的「受力点」提示。这里做一个轻量节点：
##   · 在命中点生成：白色冲击小环（迅速扩散淡出）+ 3~5 条沿击退方向的火花短线
##   · 同一时刻上飘一枚伤害数字（普通=暖白、暴击/蓄力=琥珀金、处决=深红金、技能=紫）
##   · 大数字（蓄力/处决/暴击）字号更大且有轻微回弹（先放大再回落）
##   · 真实时间计时（不受顿帧 time_scale 影响），寿命结束自动 queue_free
##   · 同屏数量上限（HIT_FEEDBACK_MAX）防止弹幕/群怪刷屏与泄漏
## 用法：HitFeedback.spawn(parent, at, dmg, kind, dir)   kind: "hit" / "crit" / "charged" / "execute" / "skill"
extends Node2D

const FontUtil := preload("res://scripts/font_util.gd")

const LIFE_NUMBER := 0.55
const LIFE_RING := 0.18
const LIFE_SPARK := 0.22
const POP_TIME := 0.10
const RISE := 14.0

const COL_HIT := Color(0.98, 0.95, 0.88, 1.0)
const COL_CRIT := Color(1.0, 0.82, 0.38, 1.0)
const COL_CHARGED := Color(1.0, 0.70, 0.30, 1.0)
const COL_EXECUTE := Color(1.0, 0.50, 0.28, 1.0)
const COL_SKILL := Color(0.82, 0.62, 1.0, 1.0)
const COL_SHADOW := Color(0.04, 0.025, 0.02, 0.92)

const MAX_LIVE := 28
const GROUP_NAME := "hit_feedback"

# ---- 状态 ----
var _text := ""
var _kind := "hit"
var _color := COL_HIT
var _size := 10
var _age := 0.0
var _born_usec := 0
var _dir := Vector2.RIGHT          # 击退方向（火花/冲量环的偏向）
var _jitter := Vector2.ZERO        # 同帧多个命中的数字错开，避免重叠
var _sparks: Array = []
var _ring_seed := 0
var _font: Font = null

## 在世界坐标 at 处生成一次命中反馈。dir = 从攻击者指向目标的方向（可为零向量）。
static func spawn(parent: Node, at: Vector2, dmg: int, kind: String = "hit", dir: Vector2 = Vector2.ZERO, jitter: Vector2 = Vector2.ZERO) -> Node2D:
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	# 同屏上限：超了就跳过最轻的（视觉防刷屏，也防泄漏）
	if parent.get_tree().get_nodes_in_group(GROUP_NAME).size() >= MAX_LIVE:
		return null
	var fx := Node2D.new()
	fx.set_script(load("res://scripts/hit_feedback.gd"))
	fx.global_position = at
	fx.z_index = 6
	fx.add_to_group(GROUP_NAME)
	fx.set("_kind", kind)
	fx.set("_dir", dir.normalized() if dir.length_squared() > 0.0001 else Vector2.UP)
	fx.set("_jitter", jitter)
	fx.set("_text", _format_dmg(dmg, kind))
	fx.call("_init_fx")
	parent.add_child(fx)
	return fx

static func _format_dmg(dmg: int, kind: String) -> String:
	var n := maxi(1, dmg)
	if kind == "execute":
		return "%d!" % n
	if kind == "crit" or kind == "charged":
		return "%d!" % n
	return str(n)

func _init_fx() -> void:
	_font = FontUtil.get_font()
	_born_usec = Time.get_ticks_usec()
	match _kind:
		"crit", "charged":
			_color = COL_CRIT if _kind == "crit" else COL_CHARGED
			_size = 13
		"execute":
			_color = COL_EXECUTE
			_size = 15
		"skill":
			_color = COL_SKILL
			_size = 11
		_:
			_color = COL_HIT
			_size = 10
	# 火花：沿击退方向扇开 3~5 条
	var sp_count := 3 + (2 if _kind in ["crit", "charged", "execute"] else 0)
	var base_ang := _dir.angle()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(absi(int(global_position.x * 131.0 + global_position.y * 977.0 + Time.get_ticks_usec() % 100000)))
	for i in sp_count:
		var ang := base_ang + rng.randf_range(-0.85, 0.85)
		_sparks.append({
			"v": Vector2(cos(ang), sin(ang)) * rng.randf_range(46.0, 120.0),
			"len": rng.randf_range(2.0, 4.5),
		})
	_ring_seed = rng.randi()
	queue_redraw()

func _age_s() -> float:
	return float(Time.get_ticks_usec() - _born_usec) / 1_000_000.0

func _process(_delta: float) -> void:
	if _age_s() >= LIFE_NUMBER:
		queue_free()
		return
	queue_redraw()

func _draw() -> void:
	var age := _age_s()
	# ---- 1) 冲击环（最早消失，贴着命中点向外扩）----
	if age < LIFE_RING:
		var k := age / LIFE_RING
		var rr := lerpf(2.0, 9.5, 1.0 - pow(1.0 - k, 2.0))
		var a := (1.0 - k) * 0.85
		draw_arc(Vector2.ZERO, rr, 0.0, TAU, 20, Color(_color.r, _color.g, _color.b, a), 1.5)
	# ---- 2) 火花短线（沿击退方向飞散）----
	if age < LIFE_SPARK:
		var sk := age / LIFE_SPARK
		var sfade := 1.0 - sk
		for s in _sparks:
			var v: Vector2 = s["v"]
			var p0: Vector2 = v * (age * 1.15)
			var p1: Vector2 = p0 - v.normalized() * float(s["len"]) * (0.4 + 0.6 * sfade)
			draw_line(p0, p1, Color(1.0, 0.93, 0.78, 0.95 * sfade), 1.0)
	# ---- 3) 伤害数字：上飘 + 先回弹后回落 + 末段淡出 ----
	if _font == null or _text == "":
		return
	var nk := clampf(age / LIFE_NUMBER, 0.0, 1.0)
	# 位置：前段快速上飘，后段减速
	var rise := RISE * (1.0 - pow(1.0 - nk, 2.2))
	var base := Vector2(-_font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _size).x * 0.5, 0.0) + _jitter
	var pos := base + Vector2(0.0, -rise - 6.0)
	# 字号回弹：0→POP_TIME 内从 1.5 倍回落到 1.0（大数字才有明显回弹）
	var pop := 1.0
	if _kind in ["crit", "charged", "execute"] and age < POP_TIME:
		var pk := age / POP_TIME
		pop = lerpf(1.55, 1.0, 1.0 - pow(1.0 - pk, 2.0))
	var fade := 1.0
	if nk > 0.55:
		fade = clampf((1.0 - nk) / 0.45, 0.0, 1.0)
	var draw_size := int(round(float(_size) * pop))
	# 阴影 + 本体（像素字：四向 1px 描边保证任何底色可读）
	var col := Color(_color.r, _color.g, _color.b, fade)
	for off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(_font, pos + off, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, draw_size, Color(COL_SHADOW.r, COL_SHADOW.g, COL_SHADOW.b, 0.9 * fade))
	draw_string(_font, pos, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, draw_size, col)
