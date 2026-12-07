## 破防节奏验证：确认一次格挡不会直接把敌人打进僵直
## 用法：Godot --path D:\works\games --script res://tools/verify_guard.gd
##
## 玩家反馈："格挡之后敌人直接僵直了，完全不会动"。
## 根因：完美格挡给 guard_dmg × 3.0 = 9 点破防值，而野狗 guard_max=6、
## 自爆兵 guard_max=4 —— 一次格挡就打穿，敌人僵直 2.6 秒像卡死。
extends SceneTree

var _log: Array[String] = []


func _initialize() -> void:
	var enc := _load("encounters.json")
	var enemies: Dictionary = enc.get("enemies", {})

	# 模拟一次完美格挡给敌人加多少破防值
	# enemy 侧：GUARD_PER_HIT = 3.0
	# player 侧：完美格挡返回 guard = guard_dmg * 1.5
	const GUARD_PER_HIT := 3.0
	const PERFECT_MULT := 1.5
	var per_block := GUARD_PER_HIT * PERFECT_MULT

	print("=== 破防节奏 ===")
	print("一次完美格挡给 %.1f 点破防值" % per_block)
	print("")
	print("%-12s %-10s %-8s %s" % ["敌人", "guard_max", "需挡次数", "判定"])

	var bad := 0
	for k in enemies.keys():
		if str(k).begins_with("_"):
			continue
		var e: Dictionary = enemies[k]
		var gm := float(e.get("guard_max", 10))
		var times := int(ceil(gm / per_block))
		var ok := times >= 2
		if not ok:
			bad += 1
		print("%-12s %-10.1f %-8d %s" % [
			str(e.get("name", k)), gm, times,
			"OK" if ok else "X 一次就破防"])

	print("")
	if bad == 0:
		print("PASS 所有敌人都需要至少 2 次格挡才破防")
	else:
		print("FAIL %d 种敌人一次格挡就破防" % bad)

	# 顺带确认破防时长
	var EnemyScript = load("res://scripts/enemy.gd")
	if EnemyScript != null:
		print("破防僵直时长 = %.1f 秒" % float(EnemyScript.BROKEN_TIME))
	quit(0 if bad == 0 else 1)


func _load(name: String) -> Dictionary:
	var path := "res://data/" + name
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var j := JSON.new()
	j.parse(f.get_as_text())
	f.close()
	return j.data if typeof(j.data) == TYPE_DICTIONARY else {}
