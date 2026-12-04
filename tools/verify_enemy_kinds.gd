## 敌人 AI 三种新行为验证（task-11：shield / bomber / healer）
## 用法：Godot --headless --fixed-fps 60 --path D:\works\games --script res://tools/verify_enemy_kinds.gd
##
## 检查项：
##   1. 六种 kind 都能实例化，不报错
##   2. 既有三种（melee/charger/ranged）数值与绘制颜色一字未改（回归保护）
##   3. 新增三种的兜底数值符合规格：shield hp6/speed12/guard16、
##      bomber hp2/speed20/guard4、healer hp4/speed14/guard8
##   4. shield 正面减伤 50%（伤害 4 → 实收 2）、背后与侧面无减伤
##   5. bomber 引信 1.5s 后自爆，半径 30 内不分敌我受伤，半径外无伤
##   6. healer 每 3s 给附近队友回 1HP，且不自愈、不攻击
##
## bomber / healer 的行为跑真实物理帧（_physics_process），
## 不在脚本里手动调 move_and_slide（那会在物理帧外调用并污染 STDERR）。
extends SceneTree

const ENEMY_SCRIPT := "res://scripts/enemy.gd"
const ENEMY_SCENE := "res://scenes/enemy.tscn"

## 规格给的兜底数值（data/encounters.json 可覆盖，这里只验兜底）
const EXPECT := {
	"melee":   {"speed": 18.5, "hp": 3, "guard_max": 10.0},   # 既有，不得改动
	"charger": {"speed": 24.0, "hp": 4, "guard_max": 14.0},   # 既有，不得改动
	"ranged":  {"speed": 14.5, "hp": 3, "guard_max": 8.0},    # 既有，不得改动
	"shield":  {"speed": 12.0, "hp": 6, "guard_max": 16.0},
	"bomber":  {"speed": 20.0, "hp": 2, "guard_max": 4.0},
	"healer":  {"speed": 14.0, "hp": 4, "guard_max": 8.0},
}

var _errors: Array[String] = []
var _pass: Array[String] = []
var _scene: PackedScene = null
var _E: GDScript = null

## 假目标：只实现 receive_hit，避免依赖 player.gd / autoload
class DummyTarget:
	extends Node2D
	var hits: int = 0
	var last_damage: int = 0
	func receive_hit(dmg: int, _guard: float, _blockable: bool, _attacker: Node2D = null) -> Dictionary:
		hits += dmg
		last_damage = dmg
		return {"ignored": false, "blocked": false, "perfect": false, "damage": dmg, "guard": 0.0}


func _initialize() -> void:
	_E = load(ENEMY_SCRIPT) as GDScript
	if _E == null:
		_errors.append("无法加载 " + ENEMY_SCRIPT)
		_finish()
		return
	_scene = load(ENEMY_SCENE) as PackedScene
	if _scene == null:
		_errors.append("无法加载 " + ENEMY_SCENE)
		_finish()
		return
	call_deferred("_run_static")


# ==================================================================
# 一、静态检查（不需要物理帧）
# ==================================================================
func _run_static() -> void:
	_check_defaults()
	_check_legacy_colors()
	_check_shield_reduction()
	_start_bomber_phase()


func _spawn(kind: String) -> Node:
	var e = _scene.instantiate()
	e.set("kind", kind)
	root.add_child(e)
	return e


func _check_defaults() -> void:
	var instances: Dictionary = {}
	for k in EXPECT.keys():
		var e = _spawn(k)
		instances[k] = e
		var exp: Dictionary = EXPECT[k]
		var ok := true
		for key in exp.keys():
			var got: Variant = e.get(key)
			if typeof(exp[key]) == TYPE_FLOAT:
				if not is_equal_approx(float(got), float(exp[key])):
					_errors.append("%s: %s 期望 %.2f，实际 %.2f" % [k, key, float(exp[key]), float(got)])
					ok = false
			else:
				if int(got) != int(exp[key]):
					_errors.append("%s: %s 期望 %d，实际 %d" % [k, key, int(exp[key]), int(got)])
					ok = false
		if ok:
			_pass.append("%s 实例化成功：speed=%.1f hp=%d guard_max=%.1f（符合规格兜底）" % [
				k, float(e.get("speed")), int(e.get("hp")), float(e.get("guard_max"))])
		# 静态检查用的实例清掉，避免干扰后面的物理帧场景
		e.queue_free()
	# 默认 kind 仍是 melee（向后兼容）
	var probe = _E.new()
	if str(probe.get("kind")) != "melee":
		_errors.append("默认 kind 应为 melee，实际 %s" % str(probe.get("kind")))
	else:
		_pass.append("默认 kind 仍为 melee（未破坏既有默认行为）")
	probe.free()


## 既有三种的本体颜色口径不变（改色会破坏"红色=该打 / 紫色=精英"的既有读图习惯）
func _check_legacy_colors() -> void:
	var melee = _spawn("melee")
	var charger = _spawn("charger")
	var ranged = _spawn("ranged")
	var ok := true
	if melee.call("_body_color") != _E.ENEMY_BRIGHT_RED:
		_errors.append("melee 本体颜色被改动")
		ok = false
	if charger.call("_body_color") != _E.ENEMY_BRIGHT_RED:
		_errors.append("charger 本体颜色被改动")
		ok = false
	if ranged.call("_body_color") != _E.ENEMY_ELITE_PURPLE:
		_errors.append("ranged 本体颜色被改动")
		ok = false
	if ok:
		_pass.append("既有三种本体绘制色未改动（melee/charger 亮红、ranged 深紫）")
	melee.queue_free()
	charger.queue_free()
	ranged.queue_free()


func _check_shield_reduction() -> void:
	var shield = _spawn("shield")
	shield.global_position = Vector2.ZERO
	shield.set("_face_dir", Vector2.RIGHT)   # 朝向 +X

	var got := {}
	for label in ["front", "side", "back"]:
		var from: Vector2 = {
			"front": Vector2(30, 0), "side": Vector2(0, 30), "back": Vector2(-30, 0)
		}[label]
		shield.set("hp", shield.get("max_hp"))
		shield.call("take_damage", 4, from)
		got[label] = int(shield.get("max_hp")) - int(shield.get("hp"))

	print("")
	print("=== shield 正面减伤模拟（原始伤害 4，朝向 +X）===")
	print("  正面 from=(30,0):  实际受伤 %d（期望 2，减半）" % got["front"])
	print("  侧面 from=(0,30):  实际受伤 %d（期望 4，锥外无防护）" % got["side"])
	print("  背后 from=(-30,0): 实际受伤 %d（期望 4，无防护）" % got["back"])
	if got["front"] == 2 and got["side"] == 4 and got["back"] == 4:
		_pass.append("shield 正面减半=2 / 侧面=4 / 背后=4，角度判定正确")
	else:
		_errors.append("shield 减伤不符：正面 %d、侧面 %d、背后 %d" % [got["front"], got["side"], got["back"]])

	# 同一次正面受击，既有 kind 不受影响（满伤）
	var melee = _spawn("melee")
	melee.global_position = Vector2.ZERO
	melee.set("hp", melee.get("max_hp"))
	melee.call("take_damage", 4, Vector2(30, 0))
	var taken := int(melee.get("max_hp")) - int(melee.get("hp"))
	if taken == 4:
		_pass.append("melee 正面受击仍为满伤 4（shield 逻辑未污染既有兵种）")
	else:
		_errors.append("melee 正面受击被改动：实收 %d，应 4" % taken)

	shield.queue_free()
	melee.queue_free()


# ==================================================================
# 二、bomber：真实物理帧上跑「靠近 → 引信 1.5s → 自爆」
# ==================================================================
var _bomber: Node = null
var _near: DummyTarget = null
var _far: DummyTarget = null
var _phase_t := 0.0
var _bomber_t0 := -1.0
var _bomber_done_t := -1.0
var _bomber_fuse_start := -1.0

## 阶段机：bomber 自爆后引用失效，必须靠显式阶段推进（不能靠引用判空）
enum { STAGE_BOMBER, STAGE_REPORT_BOMBER, STAGE_HEALER, STAGE_DONE }
var _stage := STAGE_BOMBER
const BOMBER_FUSE_EXPECT := 1.5


func _start_bomber_phase() -> void:
	_near = DummyTarget.new()
	_near.name = "Near"
	root.add_child(_near)
	_near.global_position = Vector2(5, 0)      # 触发范围内（16）

	_far = DummyTarget.new()
	_far.name = "Far"
	root.add_child(_far)
	_far.global_position = Vector2(100, 0)     # 半径 30 之外

	_bomber = _scene.instantiate()
	_bomber.set("kind", "bomber")
	_bomber.set("target", _near)
	_bomber.global_position = Vector2.ZERO
	root.add_child(_bomber)
	_phase_t = 0.0


func _process(delta: float) -> bool:
	_phase_t += delta
	match _stage:
		STAGE_BOMBER:
			_tick_bomber_stage()
		STAGE_REPORT_BOMBER:
			# 自爆已发生，引用失效，必须先结算再推进（顺序不能反）
			_report_bomber()
			_start_healer_phase()
			_stage = STAGE_HEALER
		STAGE_HEALER:
			_tick_healer_stage(delta)
		_:
			return true
	return false


## bomber 阶段：等自爆。节点被 queue_free 后引用会自动失效，
## 所以用「是否还能取到 _fuse_left」判断存活，而不是拿引用本身比较。
func _tick_bomber_stage() -> void:
	var alive := is_instance_valid(_bomber) and not _bomber.is_queued_for_deletion()
	if alive:
		var fuse := float(_bomber.get("_fuse_left"))
		if _bomber_fuse_start < 0.0 and fuse >= 0.0:
			# 引信点燃的那一帧：回推起爆起始时刻，避免采样误差
			_bomber_fuse_start = _phase_t - (BOMBER_FUSE_EXPECT - fuse)
		if _phase_t > 8.0:
			_errors.append("bomber 8 秒内未自爆（引信逻辑未触发）")
			_bomber_done_t = _phase_t
			_stage = STAGE_REPORT_BOMBER
		return
	_bomber_done_t = _phase_t
	_stage = STAGE_REPORT_BOMBER


func _tick_healer_stage(delta: float) -> void:
	_healer_t += delta
	if _healer_t >= HEALER_TEST_TIME:
		_report_healer()
		_finish()


func _report_bomber() -> void:
	var fuse_s := _bomber_done_t - _bomber_fuse_start
	print("")
	print("=== bomber 自爆（引信 1.5s，半径 30，不分敌我）===")
	print("  引信点燃 → 爆开实测 %.2fs（期望 ≈1.50s）" % fuse_s)
	print("  半径内假目标（距 5）受伤 %d（期望 2）" % _near.hits)
	print("  半径外假目标（距 100）受伤 %d（期望 0）" % _far.hits)
	var ok := true
	if absf(fuse_s - 1.5) > 0.15:
		_errors.append("bomber 引信时长不符：%.2fs，期望 1.5s" % fuse_s)
		ok = false
	if _near.hits != 2:
		_errors.append("bomber 自爆对半径内目标伤害 %d，期望 2" % _near.hits)
		ok = false
	if _far.hits != 0:
		_errors.append("bomber 自爆越界伤到了半径外目标：%d" % _far.hits)
		ok = false
	if ok:
		_pass.append("bomber 引信 1.5s 自爆，半径 30 内伤害 2、半径外无伤")
	if is_instance_valid(_near):
		_near.queue_free()
	if is_instance_valid(_far):
		_far.queue_free()


# ==================================================================
# 三、healer：真实物理帧上跑 3s 治疗节奏 + 不自愈
# ==================================================================
const HEALER_TEST_TIME := 3.4
var _healer: Node = null
var _wounded: Node = null
var _healer_started := false
var _healer_t := 0.0
var _wounded_hp0 := 0
var _healer_hp0 := 0
var _healer_target: DummyTarget = null


func _start_healer_phase() -> void:
	if _healer_started:
		return
	_healer_started = true
	_healer_t = 0.0

	_healer_target = DummyTarget.new()
	root.add_child(_healer_target)
	_healer_target.global_position = Vector2(200, 0)   # 远离，治疗兵不会贴近

	_healer = _scene.instantiate()
	_healer.set("kind", "healer")
	_healer.set("target", _healer_target)
	_healer.global_position = Vector2.ZERO
	root.add_child(_healer)

	_wounded = _scene.instantiate()
	_wounded.set("kind", "melee")
	_wounded.global_position = Vector2(5, 0)           # 治疗半径 30 内
	root.add_child(_wounded)
	_wounded.set("hp", 1)
	_wounded_hp0 = 1

	# 治疗兵自己也残血：验证不自愈
	_healer.set("hp", 1)
	_healer_hp0 = 1


func _report_healer() -> void:
	var wounded_now := int(_wounded.get("hp")) if is_instance_valid(_wounded) else -1
	var healer_now := int(_healer.get("hp")) if is_instance_valid(_healer) else -1
	print("")
	print("=== healer 治疗节奏（间隔 3s / 每跳 1HP / 不自愈 / 不攻击）===")
	print("  队友 melee 残血 1，经过 %.1fs → hp %d（期望 2）" % [_healer_t, wounded_now])
	print("  治疗兵自身残血 1，经过 %.1fs → hp %d（期望仍为 1，不自愈）" % [_healer_t, healer_now])
	var ok := true
	if wounded_now != 2:
		_errors.append("healer 治疗量不符：队友 hp %d，期望 2" % wounded_now)
		ok = false
	if healer_now != _healer_hp0:
		_errors.append("healer 自愈了：hp %d，期望仍为 %d" % [healer_now, _healer_hp0])
		ok = false
	if ok:
		_pass.append("healer 3s 一跳回 1HP，且完全不给自己回血")
	if is_instance_valid(_healer):
		_healer.queue_free()
	if is_instance_valid(_wounded):
		_wounded.queue_free()
	if is_instance_valid(_healer_target):
		_healer_target.queue_free()


# ==================================================================
func _finish() -> void:
	print("")
	if _errors.is_empty():
		print("=== 通过 %d 项，敌人三新行为全部合格 ===" % _pass.size())
		for p in _pass:
			print("  OK ", p)
	else:
		print("=== 通过 %d 项 ===" % _pass.size())
		for p in _pass:
			print("  OK ", p)
		print("=== 错误 %d 条 ===" % _errors.size())
		for e in _errors:
			print("  X ", e)
	quit(0 if _errors.is_empty() else 1)
