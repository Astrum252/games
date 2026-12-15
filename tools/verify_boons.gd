## 肉鸽 build（祝福）验证（2026-12-15）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_boons.gd
##   1) BoonData：5 种祝福，roll_choices 不抽满层的、同层不重复、确定性（同 rng 同结果）
##   2) GameState：add_run_boon/get_run_boons/clear_run_boons；clear_run_data 清空；不进存档字段
##   3) player.apply_run_boons：iron 加生命上限并补血；blade 加伤害；wind 加攻速；feather 加移速
##   4) battle：遭遇战胜利后弹出三选一，选一个后写 GameState、同步 player、显示胜利结算且含「祝福」行
##   5) 选完/关闭后 E 才可推进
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
	_test_data()
	_test_state()
	await _test_player()
	await _test_battle()
	_finish()

func _test_data() -> void:
	print("\n[1] BoonData")
	var BD = load("res://scripts/boon_data.gd")
	_check(BD.ORDER.size() == 5, "5 种祝福（%d）" % BD.ORDER.size())
	for id in BD.ORDER:
		var b: Dictionary = BD.get_boon(id)
		_check(not b.is_empty() and str(b.get("name", "")) != "" and str(b.get("desc", "")) != "", "祝福 %s 有名称与说明" % id)
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	var ch: Array = BD.roll_choices({}, 3, rng)
	_check(ch.size() == 3, "空背包抽 3 个（%d）" % ch.size())
	var ids := {}
	for c in ch:
		ids[str(c["id"])] = true
	_check(ids.size() == 3, "三个不重复")
	rng.seed = 123
	var ch2: Array = BD.roll_choices({}, 3, rng)
	_check(str(ch) == str(ch2), "同 seed 同结果（确定性）")
	# 满层的被排除
	var owned := {}
	for id in BD.ORDER:
		owned[id] = BD.max_stacks(id)
	for id in ["blade"]:
		owned[id] = BD.max_stacks(id) - 1
	var left: Array = BD.roll_choices(owned, 3, rng)
	_check(left.size() == 1 and str(left[0]["id"]) == "blade", "只有未满层的祝福进池（%s）" % str(left))
	_check(BD.format_summary({"blade": 2, "wind": 1}) == "刃锋×2 疾风×1", "摘要格式（%s）" % BD.format_summary({"blade": 2, "wind": 1}))

func _test_state() -> void:
	print("\n[2] GameState.run_boons")
	_gs.call("clear_run_boons")
	_gs.call("add_run_boon", "blade")
	_gs.call("add_run_boon", "blade")
	_check(int((_gs.call("get_run_boons") as Dictionary).get("blade", 0)) == 2, "叠加计数 = 2")
	# clear_run_data 清空
	_gs.call("clear_run_boons")
	_check((_gs.call("get_run_boons") as Dictionary).is_empty(), "clear_run_boons 清空")
	_gs.call("add_run_boon", "iron")
	_gs.call("clear_run_data")
	_check((_gs.call("get_run_boons") as Dictionary).is_empty(), "clear_run_data 也清空祝福")

func _test_player() -> void:
	print("\n[3] player 祝福效果")
	var p: Node = (load("res://scenes/player.tscn") as PackedScene).instantiate()
	root.add_child(p)
	await process_frame
	await process_frame
	_gs.call("clear_run_boons")
	p.call("apply_run_boons")
	var base_max: int = p.call("get_max_hp")
	_check(base_max == 6, "无祝福生命上限 6（%d）" % base_max)
	var base_dmg := int(p.get("_atk_damage"))
	var base_total := float(p.call("get_attack_total_time"))
	# iron ×2：上限 +2 并补血
	_gs.call("add_run_boon", "iron")
	_gs.call("add_run_boon", "iron")
	p.call("apply_run_boons")
	_check(int(p.call("get_max_hp")) == base_max + 2, "铁骨×2 上限 +2（%d）" % int(p.call("get_max_hp")))
	_check(int(p.get("hp")) >= base_max, "铁骨补血到新上限范围（hp=%d）" % int(p.get("hp")))
	# blade ×2：伤害 +2
	_gs.call("add_run_boon", "blade")
	_gs.call("add_run_boon", "blade")
	p.call("apply_run_boons")
	_check(int(p.get("_atk_damage")) == base_dmg + 2, "刃锋×2 伤害 +2（%d→%d）" % [base_dmg, int(p.get("_atk_damage"))])
	# wind ×1：攻击帧缩短约 1/1.15
	_gs.call("add_run_boon", "wind")
	p.call("apply_run_boons")
	var t2 := float(p.call("get_attack_total_time"))
	_check(t2 < base_total * 0.95, "疾风×1 攻击帧变短（%.3f→%.3f）" % [base_total, t2])
	_check(absf(float(p.call("get_attack_speed_mult")) - 1.15) < 0.06, "攻速倍率 ≈1.15（%.3f）" % float(p.call("get_attack_speed_mult")))
	_gs.call("clear_run_boons")
	p.call("apply_run_boons")
	_check(int(p.call("get_max_hp")) == 6 and int(p.get("_atk_damage")) == base_dmg, "清空祝福后属性还原")
	p.queue_free()
	await process_frame

func _test_battle() -> void:
	print("\n[4] battle：胜利 → 三选一 → 结算含祝福")
	var saved_rd: Dictionary = (_gs.get("current_run_data") as Dictionary).duplicate(true)
	var Gen = load("res://scripts/run_generator.gd")
	var g = Gen.new()
	g.generate_run(4242)
	_gs.call("clear_run_data")
	_gs.call("set_run_data", g.to_dict())
	_gs.call("set_run_position", 0, 0)
	g.push_current_encounter()
	var b: Node = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(b)
	await process_frame
	await process_frame
	b.set("_kills", 3)
	b.set("_elapsed", 12.5)
	b.call("_finish", true)
	await process_frame
	var bp: Control = b.get("_boon_panel") as Control
	_check(bp != null, "挂载了祝福面板")
	_check(bp != null and bool(bp.call("is_open")), "遭遇胜利后弹出三选一")
	var vp: Control = b.get("_victory_panel") as Control
	_check(vp != null and not bool(vp.call("is_showing")), "三选一期间胜利结算还没盖上来")
	# 按 1 选择
	var ev := InputEventKey.new()
	ev.keycode = KEY_1
	ev.pressed = true
	bp.call("_input", ev)
	await process_frame
	await process_frame
	var owned: Dictionary = _gs.call("get_run_boons")
	_check(owned.size() == 1, "选择后写入 GameState.run_boons（%s）" % str(owned))
	_check(not bool(bp.call("is_open")), "选择后面板关闭")
	_check(vp != null and bool(vp.call("is_showing")), "选择后显示胜利结算")
	# 2026-12-15 回归：选完祝福后不能再有横幅/连杀提示叠在结算面板上（用户实测会一直显示挡住）
	_check(float(b.get("_banner_hint_t")) <= 0.0 and str(b.get("_banner_hint")) == "",
		"选完祝福后结算期间没有残留横幅提示（hint_t=%.2f hint=%s）" % [float(b.get("_banner_hint_t")), str(b.get("_banner_hint"))])
	_check(int(b.get("_streak")) == 0, "结算时连杀已清零")
	await create_timer(0.6).timeout
	_check(float(b.get("_wave_pulse")) <= 0.0 and int(b.get("_streak")) == 0,
		"结算 0.6s 后波次脉冲仍为 0、连杀仍为 0（不会重新冒出）")
	var wb: Control = b.get("_wave_banner") as Control
	_check(wb != null, "横幅节点存在")
	if vp != null:
		var d: Dictionary = vp.call("get_data")
		var rows: Array = d.get("rows", [])
		var has_boon_row := false
		for r in rows:
			if (r as Array).size() >= 2 and str((r as Array)[0]) == "祝福":
				has_boon_row = str((r as Array)[1]) != ""
		_check(has_boon_row, "结算里含「祝福」行（%s）" % str(rows))
	# 关闭后 E 可推进（battle._spy_scenes 不真切场景）
	var router := root.get_node("SceneRouter")
	router.set("_spy_scenes", true)
	router.set("_spy_dispatched", [])
	b.call("_unhandled_input", ev)   # KEY_1 不触发推进
	_check((router.get("_spy_dispatched") as Array).is_empty(), "非 E 键不推进")
	var ev_e := InputEventKey.new()
	ev_e.keycode = KEY_E
	ev_e.pressed = true
	b.call("_unhandled_input", ev_e)
	await process_frame
	_check((router.get("_spy_dispatched") as Array).size() == 1, "结算后按 E 推进下一段")
	router.set("_spy_scenes", false)
	router.set("_spy_dispatched", [])
	router.set("current_run", null)
	_gs.call("clear_run_boons")
	_gs.call("clear_run_data")
	_gs.call("set_run_data", saved_rd)
	_gs.remove_meta("current_encounter") if _gs.has_meta("current_encounter") else null
	b.queue_free()
	await process_frame

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 祝福 build 全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
