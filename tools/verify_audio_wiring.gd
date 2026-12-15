## 声音接线与特殊敌人种类验证（2026-12-15）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_audio_wiring.gd
##   1) sfx.gd 新增 6 个音效（kill/wave/elite/boon/death/clear）都能生成、有合理时长与峰值，波形互不相同
##   2) 接线存在：battle 击杀/精英/波次/结算/祝福、item_pickup/weapon_pickup 的 pickup、enemy 的 guard_break
##   3) 生成器：模板里写死 type 的槽位（E8 shield / E10 bomber / E11 healer / E12 shield+healer）
##      现在真的产出对应 kind；多 seed 下三种特殊兵种都能出现
extends SceneTree

var _errors: Array[String] = []
var _pass := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _run() -> void:
	_test_sfx()
	_test_wiring()
	_test_special_enemies()
	_finish()

func _test_sfx() -> void:
	print("\n[1] 新增音效可合成")
	var S = load("res://scripts/sfx.gd")
	var want := {"kill": 0.26, "wave": 0.34, "elite": 0.42, "boon": 0.46, "death": 0.60, "clear": 0.50}
	var sigs := {}
	for n in want.keys():
		var raw: PackedVector2Array = S.render_samples(n, 44100)
		var exp_n := int(round(float(want[n]) * 44100.0))
		_check(raw.size() == exp_n, "%s：采样数 %d = %d（%.2fs）" % [n, raw.size(), exp_n, float(want[n])])
		var pk := 0.0
		var bad := 0
		for v in raw:
			if is_nan(v.x) or is_inf(v.x):
				bad += 1
			pk = maxf(pk, absf(v.x))
		_check(bad == 0 and pk > 0.05 and pk <= 0.601, "%s：峰值 %.3f，无 NaN/Inf" % [n, pk])
		var sig := ""
		for i in range(0, raw.size(), maxi(1, raw.size() / 24)):
			sig += "%d," % int(round(raw[i].x * 100.0))
		sigs[sig] = true
	_check(sigs.size() == 6, "6 个新音效波形互不相同（%d 个不同）" % sigs.size())

func _test_wiring() -> void:
	print("\n[2] 接线")
	var bsrc := FileAccess.get_file_as_string("res://scripts/battle.gd")
	for k in ["_sfx(\"kill\"", "_sfx(\"elite\"", "_sfx(\"wave\"", "_sfx(\"clear\" if success else \"death\")", "_sfx(\"boon\")"]:
		_check(bsrc.find(k) >= 0, "battle.gd 有 %s" % k)
	_check(FileAccess.get_file_as_string("res://scripts/item_pickup.gd").find("\"pickup\"") >= 0, "item_pickup 播 pickup")
	_check(FileAccess.get_file_as_string("res://scripts/weapon_pickup.gd").find("\"pickup\"") >= 0, "weapon_pickup 播 pickup")
	_check(FileAccess.get_file_as_string("res://scripts/enemy.gd").find("\"guard_break\"") >= 0, "enemy 破防播 guard_break")

func _test_special_enemies() -> void:
	print("\n[3] 特殊兵种真的进战斗")
	var G = load("res://scripts/run_generator.gd")
	var g = G.new()
	g.generate_run(4242)
	var by_helpers := {}
	for a in g.areas:
		for s in a.segments:
			if not s.is_combat():
				continue
			for e in s.enemies:
				by_helpers[str(e.get("kind", "?"))] = true
	_check(by_helpers.has("shield"), "盾兵出现在生成结果里（E8/E11/E12 指定 type）")
	_check(by_helpers.has("bomber"), "自爆兵出现在生成结果里（E10）")
	_check(by_helpers.has("healer"), "治疗兵出现在生成结果里（E11/E12）")
	# 多 seed 统计：三种都稳定出现且数量占比不高（不是满屏）
	var counts := {"shield": 0, "bomber": 0, "healer": 0, "total": 0}
	for sd in [1, 7, 12345, 99999, 20241207]:
		var gg = G.new()
		gg.generate_run(sd)
		for a in gg.areas:
			for s in a.segments:
				if s.is_combat():
					for e in s.enemies:
						counts["total"] = int(counts["total"]) + 1
						var k := str(e.get("kind", ""))
						if counts.has(k):
							counts[k] = int(counts[k]) + 1
	var tot := maxi(1, int(counts["total"]))
	print("  5 seeds 统计：盾兵 %d / 自爆兵 %d / 治疗兵 %d / 总敌 %d" % [counts["shield"], counts["bomber"], counts["healer"], tot])
	_check(int(counts["shield"]) > 0 and int(counts["bomber"]) > 0 and int(counts["healer"]) > 0, "多 seed 下三种都出现")
	_check(float(counts["shield"]) / float(tot) < 0.25, "盾兵占比 <25%%（%.1f%%）" % (100.0 * float(counts["shield"]) / float(tot)))
	# 映射：生成的 shield/bomber/healer 数据带正确 kind 且 hp>0
	var g2 = G.new()
	g2.generate_run(4242)
	var found_shield := false
	for a in g2.areas:
		if a.area_id == "farside":
			for s in a.segments:
				if s.is_combat() and s.template == "E8":
					for e in s.enemies:
						if str(e.get("kind", "")) == "shield":
							found_shield = true
							_check(str(e.get("type", "")) == "shield" and int(e.get("hp", 0)) > 0, "E8 生成的盾兵数据完整（hp=%d）" % int(e.get("hp", 0)))
	_check(found_shield, "对岸 E8 至少有一个盾兵")
	# 同 seed 仍确定
	var ga = G.new(); ga.generate_run(777)
	var gb = G.new(); gb.generate_run(777)
	_check(str(ga.to_dict()) == str(gb.to_dict()), "确定性保持（同 seed 同结果）")

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 声音接线与特殊兵种验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
