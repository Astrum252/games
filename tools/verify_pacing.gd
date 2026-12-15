## 肉鸽节奏验证（2026-12-15）：分波增援 + 精英 + 连杀
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_pacing.gd
##
## 验证点：
##   1) 生成器：每个战斗段都带 batch 标记、≥2 批、恰 1 名精英；场均敌人比单批明显增加
##   2) 波次：battle 开局只放第 1 波；清空第 1 波后自动进第 2 波；全波清完才判胜利
##   3) 连杀：击杀累加、受伤清零（源码接线 + 横幅绘制）
extends SceneTree

var _errors: Array[String] = []
var _pass := 0
var _gs: Node = null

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
	_gs = root.get_node("GameState")
	_test_generator()
	await _test_waves()
	_test_streak_unit()
	_finish()

func _test_generator() -> void:
	print("\n[1] 生成器：分波 + 精英")
	var Gen = load("res://scripts/run_generator.gd")
	var g = Gen.new()
	g.generate_run(4242)
	var combat_segs := 0
	var ok_batches := 0
	var ok_elite := 0
	var min_n := 999
	var max_n := 0
	for a in g.areas:
		for s in a.segments:
			if not s.is_combat():
				continue
			combat_segs += 1
			var batches := {}
			var elites := 0
			for e in s.enemies:
				batches[int(e.get("batch", -1))] = true
				if bool(e.get("elite", false)):
					elites += 1
			if batches.size() >= 2:
				ok_batches += 1
			if elites == 1:
				ok_elite += 1
			min_n = mini(min_n, s.enemies.size())
			max_n = maxi(max_n, s.enemies.size())
	print("  战斗段 %d，场均敌人 %d~%d，多波次 %d 段，含精英 %d 段" % [combat_segs, min_n, max_n, ok_batches, ok_elite])
	_check(combat_segs >= 8, "至少 8 个战斗段（%d）" % combat_segs)
	_check(ok_batches == combat_segs, "所有战斗段都分了 ≥2 批（%d/%d）" % [ok_batches, combat_segs])
	_check(ok_elite == combat_segs, "每个战斗段恰有 1 名精英（%d/%d）" % [ok_elite, combat_segs])
	_check(min_n >= 9, "最小场次敌人 ≥9（%d）" % min_n)
	var g2 = Gen.new()
	g2.generate_run(4242)
	_check(str(g.to_dict()) == str(g2.to_dict()), "同 seed 生成结果一致（确定性保持）")

func _test_waves() -> void:
	print("\n[2] 真实 battle：分波推进 + 胜利条件")
	var saved_rd: Dictionary = (_gs.get("current_run_data") as Dictionary).duplicate(true)
	var Gen = load("res://scripts/run_generator.gd")
	var g = Gen.new()
	g.generate_run(4242)
	_gs.call("clear_run_data")
	# 写路线与位置（仿 SceneRouter.start_run）
	_gs.call("set_run_data", g.to_dict())
	_gs.call("set_run_position", 0, 0)
	var enc: Dictionary = g.push_current_encounter()
	var b: Node = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(b)
	await process_frame
	await process_frame
	var groups: Array = b.get("_wave_groups")
	_check(groups.size() >= 2, "battle 里建出了 %d 个波次组" % groups.size())
	var g0: Array = groups[0]
	_check(int(b.get("_wave_index")) == 0, "开局是第 1 波（_wave_index=0）")
	_check(int(b.get("_pending_enemies").size()) == g0.size() - 1, "队列里只有第 1 波剩下的 %d 个" % (g0.size() - 1))
	# 等第一波全部刷出来
	await create_timer(3.6).timeout
	var on_field := 0
	for c in b.get_node("Enemies").get_children():
		if c.is_in_group("enemies"):
			on_field += 1
	_check(on_field == g0.size(), "3.6s 后场上恰有第 1 波 %d 个（实际 %d）" % [g0.size(), on_field])
	# 击杀第 1 波全部 → 应进入第 2 波
	for c in b.get_node("Enemies").get_children():
		if c.is_in_group("enemies") and c.has_method("_die"):
			c.call("_die")
	await create_timer(1.8).timeout
	_check(int(b.get("_wave_index")) == 1, "清空第 1 波后自动进入第 2 波（index=%d）" % int(b.get("_wave_index")))
	_check(not bool(b.get("_finished")), "第 2 波开始后仍未判胜利")
	await create_timer(3.6).timeout
	var alive := 0
	for c in b.get_node("Enemies").get_children():
		if c.is_in_group("enemies"):
			alive += 1
	_check(alive >= 1, "第 2 波敌人已出场（%d）" % alive)
	# 先记下最后一波清空前的连杀值（_finish 会把连杀重置为 0）
	var streak_before := 0
	var first_kill := true
	for c in b.get_node("Enemies").get_children():
		if c.is_in_group("enemies") and c.has_method("_die"):
			c.call("_die")
			if first_kill:
				streak_before = int(b.get("_streak"))
				first_kill = false
	await create_timer(0.3).timeout
	_check(bool(b.get("_finished")), "最后一波清空 → 判定胜利")
	# 2026-12-15：遭遇战胜利后先弹祝福三选一（肉鸽 build），选完才显示胜利结算
	_check(bool(b.get("_boon_panel").call("is_open")), "胜利后先弹祝福三选一")
	_check(int(streak_before) >= 1, "击杀期间连杀在累计（_streak=%d）" % streak_before)
	b.call("_on_player_hurt_streak")
	_check(int(b.get("_streak")) == 0, "受伤后连杀清零")
	b.queue_free()
	_gs.call("set_run_data", saved_rd)
	_gs.call("set_run_position", 0, 0)
	_gs.remove_meta("current_encounter") if _gs.has_meta("current_encounter") else null
	await process_frame

func _test_streak_unit() -> void:
	print("\n[3] 连杀接线")
	var src := FileAccess.get_file_as_string("res://scripts/battle.gd")
	_check(src.find("func _on_streak_kill") >= 0, "battle 有 _on_streak_kill")
	_check(src.find("_on_player_hurt_streak") >= 0, "battle 有受伤清连杀")
	var bs := FileAccess.get_file_as_string("res://scripts/wave_banner.gd")
	_check(bs.find("连杀 ×%d") >= 0, "横幅会画连杀")

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 肉鸽节奏（分波/精英/连杀）验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
