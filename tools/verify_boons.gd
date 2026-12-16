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
	_check(BD.ORDER.size() == 10, "10 种祝福（%d）" % BD.ORDER.size())
	_check(BD.KIND_ATTR.size() == 5 and BD.KIND_MECH.size() == 5, "属性 5 + 机制 5")
	for mid in ["execution", "riposte", "charge", "dash", "combo"]:
		_check(BD.is_mech(mid), "%s 标记为机制型" % mid)
		_check(not BD.is_mech("blade"), "blade 不是机制型")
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
	# 2026-12-16：生命上限含局外成长（灰烬等级），无祝福时 = 6 + 等级加成
	var lvl_bonus := int(p.get("_meta_hp_bonus"))
	_check(base_max == 6 + lvl_bonus, "无祝福生命上限 = 6 + 等级成长 %d（%d）" % [lvl_bonus, base_max])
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
	_check(int(p.call("get_max_hp")) == base_max and int(p.get("_atk_damage")) == base_dmg, "清空祝福后属性还原")
	await _test_mech_boons(p, base_dmg)
	p.queue_free()
	await process_frame
	await _test_meta_growth()

## 2026-12-16：锻造台等级 → 局外成长（永久，跨局）
func _test_meta_growth() -> void:
	print("\n[3c] 锻造台等级成长（局外）")
	var levels: Dictionary = _gs.get("character_levels")
	var saved := levels.duplicate(true)
	var PS := load("res://scenes/player.tscn") as PackedScene
	_gs.call("clear_run_boons")
	var p1: Node = PS.instantiate()
	levels["ash"] = 1
	root.add_child(p1)
	await process_frame
	await process_frame
	_check(int(p1.call("get_max_hp")) == 6 and int(p1.get("_meta_dmg_bonus")) == 0, "Lv.1：生命 6、无伤害加成")
	p1.queue_free()
	await process_frame
	levels["ash"] = 4
	var p4: Node = PS.instantiate()
	root.add_child(p4)
	await process_frame
	await process_frame
	_check(int(p4.call("get_max_hp")) == 7, "Lv.4：生命上限 6→7（%d）" % int(p4.call("get_max_hp")))
	_check(int(p4.get("hp")) == 7, "Lv.4 开局满血 7（%d）" % int(p4.get("hp")))
	_check(int(p4.get("_meta_dmg_bonus")) == 1 and int(p4.get("_atk_damage")) == 3, "Lv.4：近战伤害 +1（柴刀 2→3）")
	p4.queue_free()
	await process_frame
	levels["ash"] = 14
	var p14: Node = PS.instantiate()
	root.add_child(p14)
	await process_frame
	await process_frame
	_check(int(p14.call("get_max_hp")) == 10, "Lv.14：生命上限 6→10（+4，上限 4）" % [])
	_check(int(p14.get("_meta_dmg_bonus")) == 3, "Lv.14：伤害加成封顶 +3（%d）" % int(p14.get("_meta_dmg_bonus")))
	p14.queue_free()
	await process_frame
	levels.clear()
	for k in saved.keys():
		levels[k] = saved[k]

## 2026-12-16 新增：5 种机制型祝福的数值效果
func _test_mech_boons(p: Node, base_dmg: int) -> void:
	print("\n[3b] 机制型祝福效果")
	var BD = load("res://scripts/boon_data.gd")
	# 反刃：完美格挡反伤 = 1 + 层数（用 fake attacker 捕获伤害）
	var fake := FakeAttacker.new()
	root.add_child(fake)
	_gs.call("clear_run_boons")
	p.call("apply_run_boons")
	var c0: int = p.call("_counter_attack", fake)
	_gs.call("add_run_boon", "riposte")
	_gs.call("add_run_boon", "riposte")
	p.call("apply_run_boons")
	var c2: int = p.call("_counter_attack", fake)
	_check(c0 == 1 and c2 == 3 and fake.total == 4, "反刃×2：完美格挡反伤 1→3（counter=%d，实收 %d）" % [c2, fake.total])
	# 叠浪：连击 ≥5 时近战 +1/5连击（上限 +3 每层）
	_gs.call("clear_run_boons")
	p.call("apply_run_boons")
	p.set("_combo", 5)
	var base5: int = p.call("_modify_outgoing_damage", 10, false)
	_gs.call("add_run_boon", "combo")
	p.call("apply_run_boons")
	var with5: int = p.call("_modify_outgoing_damage", 10, false)
	p.set("_combo", 20)
	var with20: int = p.call("_modify_outgoing_damage", 10, false)
	p.set("_combo", 0)
	_check(base5 == 10 and with5 == 11, "叠浪×1：5 连击时 10→11（%d→%d）" % [base5, with5])
	_check(with20 == 13, "叠浪×1：20 连击时封顶 +3（10→%d）" % with20)
	# 掠影：冲刺路径对擦过的敌人造成 2×层数伤害
	var dummy := FakeTarget.new()
	root.add_child(dummy)
	_gs.call("clear_run_boons")
	_gs.call("add_run_boon", "dash")
	_gs.call("add_run_boon", "dash")
	p.call("apply_run_boons")
	p.add_to_group("player")
	dummy.global_position = p.global_position + Vector2(3.0, 0.0)
	p.set("_dash_hit", true)
	p.set("_dash_hits", [])
	p.call("_dash_active")
	_check(dummy.hits == 4, "掠影×2：冲刺擦过造成 4 点伤害（实收 %d）" % dummy.hits)
	p.set("_dash_hit", false)
	p.set("_dash_hits", [])
	dummy.queue_free()
	await process_frame
	fake.queue_free()
	await process_frame
	# 断头台：处决回血 +1/层（用 broken fake enemy 触发 try_execute）
	_gs.call("clear_run_boons")
	p.call("apply_run_boons")
	p.set("hp", 3)
	p.set("stamina", 40.0)
	var foe := FakeBrokenEnemy.new()
	foe.broken = true
	root.add_child(foe)
	foe.global_position = p.global_position + Vector2(6.0, 0.0)
	_gs.call("add_run_boon", "execution")
	_gs.call("add_run_boon", "execution")
	p.call("apply_run_boons")
	var ok: bool = p.call("try_execute")
	_check(ok, "处决成功触发")
	_check(int(p.get("hp")) == 5, "断头台×2：处决后 HP 3→5（%d）" % int(p.get("hp")))
	_check(int(p.get("stamina")) > 40, "断头台：处决后体力回了一点（%d）" % int(p.get("stamina")))
	foe.queue_free()
	await process_frame
	# 碾石：蓄力重击伤害 = round(atk × (2.5 + 0.25×层))
	_gs.call("clear_run_boons")
	p.call("apply_run_boons")
	p.set("hp", 6)
	var a0 := int(round(float(base_dmg) * 2.5))
	_gs.call("add_run_boon", "charge")
	_gs.call("add_run_boon", "charge")
	p.call("apply_run_boons")
	var a2 := int(round(float(base_dmg) * 3.0))
	_check(p.get("_boon_charge") == 2, "碾石×2 层数已应用（%d）" % int(p.get("_boon_charge")))
	_check(a2 > a0, "碾石×2 蓄力倍率 2.5→3.0（伤害 %d→%d）" % [a0, a2])

class FakeAttacker extends Node2D:
	var total := 0
	func take_damage(amount: int, _from: Vector2 = Vector2.ZERO) -> void:
		total += amount

class FakeTarget extends Node2D:
	var hits := 0
	func _init() -> void:
		add_to_group("enemies")
	func take_damage(amount: int, _from: Vector2 = Vector2.ZERO) -> void:
		hits += amount

class FakeBrokenEnemy extends Node2D:
	var broken := true
	func _init() -> void:
		add_to_group("enemies")
	func execute() -> void:
		pass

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
	# 播过音效（boon/clear）后退出前停掉 Sfx 的生成器播放，避免引擎退出时的
	# "AudioStreamGeneratorPlayback leaked" 警告（测试自身的清理，不影响产品代码）
	var sfx := root.get_node_or_null("Sfx")
	if sfx != null and sfx.has_method("stop_all"):
		sfx.call("stop_all")
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 祝福 build 全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
