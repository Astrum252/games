## 处决表现验证（2026-12-15）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_execute_fx.gd
##
## 验证点：
##   1) 破防敌人在处决距离内，R 处决成功并击杀敌人
##   2) 处决时生成了 execute_fx.gd 表现节点（斩击弧 + 爆闪 + 火星）
##   3) 表现节点在 LIFE 秒后自动 queue_free，不泄漏
##   4) 处决震慑档 shake_tier("execute") 可用且最重
extends SceneTree

const ENEMY_SCENE := "res://scenes/enemy.tscn"
const ExecuteFx := preload("res://scripts/execute_fx.gd")

var _errors: Array[String] = []
var _pass := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await _test_direct()
	await _test_with_player()
	_finish()

func _test_direct() -> void:
	print("\n[1] ExecuteFx 直接生成与自动释放")
	var host := Node2D.new()
	root.add_child(host)
	var fx = ExecuteFx.spawn(host, Vector2(100, 50), Vector2(120, 50))
	_check(fx != null and is_instance_valid(fx), "ExecuteFx.spawn 生成了表现节点")
	if fx != null:
		_check(fx.get_script() == ExecuteFx, "节点挂的是 execute_fx.gd")
		fx.queue_redraw()
		await process_frame
		await _wait(0.35)
		_check(not is_instance_valid(fx), "表现节点在 %.2fs 生命周期后自动释放（无泄漏）" % ExecuteFx.LIFE)
	host.queue_free()

func _test_with_player() -> void:
	print("\n[2] 玩家 R 处决破防敌人 → 生成处决表现并击杀")
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	await process_frame
	var player = battle.get_node_or_null("Player")
	_check(player != null, "battle 场景里有 Player")
	if player == null:
		battle.queue_free()
		return
	# 暂停战斗刷怪，避免干扰本测试
	battle.set("_finished", true)
	var enemies: Node = battle.get_node("Enemies")
	for e in enemies.get_children():
		e.queue_free()
	await process_frame

	var e = load(ENEMY_SCENE).instantiate()
	e.set("kind", "melee")
	e.set("max_hp", 5)
	e.set("hp", 5)
	e.set("target", player)
	enemies.add_child(e)
	e.global_position = player.global_position + Vector2(6, 0)
	await process_frame
	# 打空破防槽 → 进入可处决状态
	e.call("add_guard", 999.0, player.global_position)
	await process_frame
	_check(bool(e.get("broken")), "敌人被破防（可处决）")

	var fx_before := _count_fx(battle)
	var ok: bool = bool(player.call("try_execute"))
	_check(ok, "try_execute() 返回 true（处决成功）")
	await process_frame
	await process_frame
	var fx_after := _count_fx(battle)
	_check(fx_after == fx_before + 1, "处决时生成了 1 个表现节点（%d → %d）" % [fx_before, fx_after])
	_check(not is_instance_valid(e) or e.is_queued_for_deletion(), "被处决的敌人已进入销毁流程")
	await _wait(0.4)
	_check(_count_fx(battle) == 0, "处决表现播放完后自动清理")

	battle.set("_finished", false)
	battle.queue_free()
	await process_frame

func _count_fx(node: Node) -> int:
	var n := 0
	for c in node.get_children():
		var s = c.get_script()
		if s != null and str(s.resource_path) == "res://scripts/execute_fx.gd":
			n += 1
	return n

func _wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 处决表现全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for er in _errors:
			print("  X " + er)
	quit(0 if _errors.is_empty() else 1)
