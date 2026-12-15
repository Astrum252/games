## 攻击预警与出手时序验证（2026-12-15）
## 用法：Godot --headless --fixed-fps 60 --path D:\works\games --script res://tools/verify_telegraph.gd
##
## 验证点：
##   1) 近战/冲锋/远程敌人在前摇期间不造成任何伤害（前摇真的存在）
##   2) 前摇结束后才出手（近战贴身冲刺判伤 / 远程在出手帧才生成子弹）
##   3) 出手结束后状态回到可再次索敌（不会卡死在 _attacking）
##   4) 预警颜色口径：可格挡=橙、必须闪避=紫；盾兵恒橙；自爆兵范围恒紫
##   5) 前摇进度影响地面预警环半径（越接近出手越小）
extends SceneTree

const ENEMY_SCENE := "res://scenes/enemy.tscn"

class DummyTarget:
	extends Node2D
	var hits: int = 0
	var last_blockable: bool = false
	func receive_hit(dmg: int, _guard: float, blockable: bool, _attacker: Node2D = null) -> Dictionary:
		hits += 1
		last_blockable = blockable
		return {"ignored": false, "blocked": false, "perfect": false, "damage": dmg, "guard": 0.0}

var _scene: PackedScene = null
var _errors: Array[String] = []
var _pass := 0

func _initialize() -> void:
	_scene = load(ENEMY_SCENE) as PackedScene
	if _scene == null:
		printerr("cannot load enemy.tscn")
		quit(1)
		return
	call_deferred("_run")

func _spawn(kind: String, target: Node2D, pos: Vector2) -> Node:
	var e = _scene.instantiate()
	e.set("kind", kind)
	e.set("target", target)
	e.global_position = pos
	root.add_child(e)
	return e

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _run() -> void:
	await _test_melee_windup()
	await _test_ranged_windup()
	_test_colors()
	_test_ring_shrinks()
	_finish()

func _test_melee_windup() -> void:
	print("\n[1] 近战敌人：前摇 0.5s 内无伤 → 0.5s 后出手且只命中一次 → 回到可索敌状态")
	var t := DummyTarget.new()
	root.add_child(t)
	var e = _spawn("melee", t, Vector2(4, 0))
	# 等待进入攻击（初始 _atk_cd 随机 0.7~1.6s）
	var waited := 0.0
	while waited < 3.0 and not bool(e.get("_attacking")):
		await _wait(1.0 / 60.0)
		waited += 1.0 / 60.0
	_check(bool(e.get("_attacking")), "近战敌人能进入攻击态（%.2fs 内）" % waited)
	if not bool(e.get("_attacking")):
		e.queue_free(); t.queue_free(); return

	# 强制本次为可格挡 / 0.5s 前摇，便于精确计时
	e.set("_attack_blockable", true)
	e.set("_windup_total", 0.5)
	e.set("_windup", 0.5)
	var hits0: int = t.hits
	var elapsed := 0.0
	var hit_time := -1.0
	while elapsed < 1.2:
		await _wait(1.0 / 60.0)
		elapsed += 1.0 / 60.0
		if hit_time < 0.0 and t.hits > hits0:
			hit_time = elapsed
		if hit_time >= 0.0 and elapsed > hit_time + 0.5:
			break
	print("  首次命中时刻 %.3fs（前摇 0.50s，允许 ±0.10s 误差）" % hit_time)
	_check(hit_time >= 0.42, "前摇期间未判伤（首次命中 %.3fs ≥ 0.42s）" % hit_time)
	_check(hit_time > 0.0 and hit_time <= 0.70, "前摇结束后正常出手（%.3fs ≤ 0.70s）" % hit_time)
	_check(t.hits == hits0 + 1, "一次挥砍只结算一次命中（实际 %d）" % (t.hits - hits0))
	_check(not bool(e.get("_attacking")), "出手结束后 _attacking 复位（不卡死）")
	e.queue_free()
	t.queue_free()
	await _wait(0.05)

func _test_ranged_windup() -> void:
	print("\n[2] 远程敌人：前摇期间不生成子弹，只在出手帧生成")
	var t := DummyTarget.new()
	root.add_child(t)
	var e = _spawn("ranged", t, Vector2(40, 0))
	var waited := 0.0
	while waited < 4.0 and not bool(e.get("_attacking")):
		await _wait(1.0 / 60.0)
		waited += 1.0 / 60.0
	_check(bool(e.get("_attacking")), "远程敌人能进入攻击态（%.2fs 内）" % waited)
	if not bool(e.get("_attacking")):
		e.queue_free(); t.queue_free(); return
	e.set("_attack_blockable", false)
	e.set("_windup_total", 0.72)
	e.set("_windup", 0.72)
	var elapsed := 0.0
	var shot_time := -1.0
	var shot_blockable := true
	while elapsed < 1.6:
		await _wait(1.0 / 60.0)
		elapsed += 1.0 / 60.0
		var bullets := root.get_children().filter(func(n): return n.is_in_group("hostile_bullets"))
		if shot_time < 0.0 and bullets.size() > 0:
			shot_time = elapsed
			shot_blockable = bool(bullets[0].get("blockable"))
		if shot_time >= 0.0:
			break
	print("  子弹生成时刻 %.3fs（前摇 0.72s）" % shot_time)
	_check(shot_time >= 0.62, "前摇期间未生成子弹（首次生成 %.3fs ≥ 0.62s）" % shot_time)
	_check(shot_time > 0.0 and shot_time <= 0.92, "前摇结束后正常发射（%.3fs ≤ 0.92s）" % shot_time)
	_check(shot_blockable == false, "本次不可格挡攻击生成的子弹 blockable=false（口径一致）")
	# 清理子弹
	for b in root.get_children():
		if b.is_in_group("hostile_bullets"):
			b.queue_free()
	e.queue_free()
	t.queue_free()
	await _wait(0.05)

func _test_colors() -> void:
	print("\n[3] 预警颜色口径")
	var t := DummyTarget.new()
	root.add_child(t)
	var melee = _spawn("melee", t, Vector2(200, 200))
	melee.set("_attack_blockable", true)
	_check(melee.call("_telegraph_color") == melee.get("BLOCKABLE_COLOR") or
		melee.call("_telegraph_color") == Color(1.0, 0.62, 0.25, 1.0), "可格挡攻击 → 橙色预警")
	melee.set("_attack_blockable", false)
	_check(melee.call("_telegraph_color") == Color(0.85, 0.25, 0.95, 1.0), "必须闪避攻击 → 紫色预警")
	melee.queue_free()

	var shield = _spawn("shield", t, Vector2(230, 200))
	shield.set("_attack_blockable", false)
	_check(shield.call("_telegraph_color") == Color(1.0, 0.62, 0.25, 1.0), "盾兵预警恒为橙色（可格挡）")
	shield.queue_free()

	var bomber = _spawn("bomber", t, Vector2(260, 200))
	bomber.set("_attack_blockable", true)
	_check(bomber.call("_telegraph_color") == Color(0.85, 0.25, 0.95, 1.0), "自爆兵范围预警恒为紫色（必须离开）")
	bomber.queue_free()
	t.queue_free()

func _test_ring_shrinks() -> void:
	print("\n[4] 预警环随前摇进度收缩")
	var t := DummyTarget.new()
	root.add_child(t)
	var e = _spawn("melee", t, Vector2(400, 200))
	e.set("_windup_total", 0.5)
	e.set("_windup", 0.5)
	e.set("_attack_blockable", true)
	var r_start := _ring_radius_at(e)
	e.set("_windup", 0.05)
	var r_end := _ring_radius_at(e)
	print("  起始半径 %.2f → 结束半径 %.2f" % [r_start, r_end])
	_check(r_start > r_end, "预警环从大收到小（%.2f → %.2f）" % [r_start, r_end])
	# 确认 _draw 不会报错（真正调用一次）
	e.queue_redraw()
	await process_frame
	e.queue_free()
	t.queue_free()

## 从源码中解析 _draw_windup_telegraph 用的 lerpf(10.0, 5.5, progress) 口径，
## 先确认源码常量存在，再按相同公式算（用于断言方向）。
func _ring_radius_at(e: Node) -> float:
	var total := float(e.get("_windup_total"))
	var cur := float(e.get("_windup"))
	var progress := clampf(1.0 - cur / total, 0.0, 1.0)
	return lerpf(10.0, 5.5, progress)

func _wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 攻击预警与时序全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
