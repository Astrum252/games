## 局内统计「按整局计算」验证（2026-12-17）
## 用法：Godot --headless --fixed-fps 60 --path D:\works\games --script res://tools/verify_run_stats.gd
## 背景：死亡结算的「杀死 N 人 / 拾得 N 把武器」读的是 run_kills / run_weapons_found，而两者在每段进战斗
##       battle._ready → GameState.start_run() 时被清零 —— 所以只统计了玩家阵亡的那个片段；
##       营地「单局最高击杀」best_kills 也只记了最后一段的 run_kills；归家摘要「N 地」取的是历史累计解锁数。
## 现在：整局累计 journey_kills / journey_weapons_found；settle_run_death 记下 last_death_stats 供面板读取；
##       best_kills 取整局击杀；归家摘要 areas = journey_farthest_area_order（本局走过的最远地点数）。
## 覆盖：
##   1) 单元：跨 3 段（每段 start_run 清零 run_*）后阵亡 → 死亡结算摘要 = 整局累计，而非最后一段
##   2) 单元：旧关卡模式（非旅程）仍用单关 run_kills / run_weapons_found
##   3) 单元：best_kills 取整局击杀、只升不降；begin_journey 清零本局统计；reset_save 清零
##   4) 单元：归家摘要 areas = 本局走过的最远地点数（不是历史 unlocked_areas.size()）
##   5) 源码：save_game 不写本局字段；settle_run_death 在 journey_active 关掉前记 last_death_stats
##   6) 真实场景集成：真实 battle 打完第 1 段（10 杀）→ 选祝福 → advance_run 到第 2 段 → 第二段阵亡
##      → 真实死亡结算面板显示击杀 10（不是第 2 段的 0）、拾得 1 把武器、best_kills = 10
## 全程在内存改（--script 工具态 no_persist），结束还原；不碰真实存档/快照/设置。
extends SceneTree

var _errors: Array[String] = []
var _pass := 0
var _gs: Node = null
var _router: Node = null

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _press(code: int) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)

func _set_move(keycode: int, on: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = on
	Input.parse_input_event(ev)

func _run() -> void:
	_gs = root.get_node("GameState")
	_router = root.get_node("SceneRouter")
	print("[0] 保存现场")
	var saved := {
		"legend": (_gs.get("legend_weapon") as Dictionary).duplicate(true),
		"fo": int(_gs.get("farthest_area_order")), "fa": str(_gs.get("farthest_area_name")),
		"ua": (_gs.get("unlocked_areas") as Array).duplicate(),
		"deaths": int(_gs.get("deaths")), "bk": int(_gs.get("best_kills")),
		"mat": int(_gs.get("materials")), "jw": int(_gs.get("journey_wins")),
		"inv": _gs.get("inventory").to_dict(),
		"cleared": (_gs.get("cleared_levels") as Array).duplicate(),
	}
	_check(bool(_gs.get("no_persist")), "工具态 no_persist=true（不会写真实存档/快照）")
	_gs.call("clear_run_boons")
	_gs.call("clear_run_data")
	# ================= 单元 =================
	print("\n[1] 跨段累计：三段后阵亡，死亡结算显示整局而不是最后一段")
	_gs.set("best_kills", 0)
	_gs.call("begin_journey")
	_check(int(_gs.get("journey_weapons_found")) == 0 and (_gs.get("last_death_stats") as Dictionary).is_empty(), "begin_journey 清零 journey_weapons_found / last_death_stats")
	# 第 1 段：3 杀 1 武器
	_gs.call("start_run")
	for i in 3:
		_gs.call("record_kill")
		_gs.call("add_journey_kill")
	_gs.call("record_weapon_found", 1)
	# 第 2 段：start_run 清零 run_*；4 杀 2 武器
	_gs.call("start_run")
	_check(int(_gs.get("run_kills")) == 0 and int(_gs.get("run_weapons_found")) == 0, "进入第 2 段：run_kills / run_weapons_found 被 start_run 清零")
	_check(int(_gs.get("journey_kills")) == 3 and int(_gs.get("journey_weapons_found")) == 1, "进入第 2 段：整局累计保留（3 杀 / 1 武器）")
	for i in 4:
		_gs.call("record_kill")
		_gs.call("add_journey_kill")
	_gs.call("record_weapon_found", 2)
	# 第 3 段：start_run；只打了 2 杀、没拾武器 → 阵亡
	_gs.call("start_run")
	for i in 2:
		_gs.call("record_kill")
		_gs.call("add_journey_kill")
	_check(int(_gs.get("run_kills")) == 2 and int(_gs.get("run_weapons_found")) == 0, "第 3 段阵亡时单段 run_* 只有 2 杀 / 0 武器（旧口径会显示这个）")
	_check(int(_gs.get("journey_kills")) == 9 and int(_gs.get("journey_weapons_found")) == 3, "整局累计 = 9 杀 / 3 把武器")
	var rough: Dictionary = load("res://scripts/weapon_data.gd").make_instance("machete", "rough", [], "")
	_gs.call("settle_run_death", rough, {})
	_check(not bool(_gs.get("journey_active")), "阵亡结算后 journey_active=false")
	var st: Dictionary = _gs.get("last_death_stats")
	_check(int(st.get("kills", -1)) == 9 and int(st.get("weapons_found", -1)) == 3, "last_death_stats 记下整局 9 杀 / 3 武器（%s）" % str(st))
	var ds: Dictionary = _gs.call("push_death_summary")
	_check(int(ds.get("kills", -1)) == 9 and int(ds.get("weapons_found", -1)) == 3, "死亡结算摘要 kills=9 / weapons_found=3（不是最后一段的 2 / 0）")
	_check(int(_gs.get("best_kills")) == 9, "best_kills 取整局击杀 9，而不是单段最高的 4（实际 %d）" % int(_gs.get("best_kills")))
	_check(int(_gs.get("run_kills")) == 2, "run_kills 本身仍是单段值（2，未被破坏）")
	# 再 push 一次（面板可能多次读取）仍稳定
	var ds2: Dictionary = _gs.call("push_death_summary")
	_check(int(ds2.get("kills", -1)) == 9 and int(ds2.get("weapons_found", -1)) == 3, "journey_active=false 之后再次 push_death_summary 仍是 9 / 3")
	_check(str(ds.get("area", "")) != "", "摘要仍有地点（%s）" % str(ds.get("area", "")))
	print("\n[2] 旧关卡模式（非旅程）仍用单关统计")
	_gs.set("journey_active", false)
	_gs.call("start_run")
	_gs.call("record_kill"); _gs.call("record_kill"); _gs.call("record_kill"); _gs.call("record_kill")
	_gs.call("record_weapon_found", 2)
	_check(int(_gs.get("journey_weapons_found")) == 3, "非旅程时 record_weapon_found 不加 journey_weapons_found（仍 3）")
	_gs.set("best_kills", 0)
	_gs.call("settle_run_death", {}, {})
	_check(int(block_value("kills")) == 4 and int(block_value("weapons_found")) == 2, "旧关卡阵亡：摘要 4 杀 / 2 武器（单关值）")
	_check(int(_gs.get("best_kills")) == 4, "旧关卡阵亡也记 best_kills=4（单关击杀）")
	print("\n[3] best_kills 只升不降；新一局清零本局统计、保留历史最高")
	_gs.call("begin_journey")
	_check(int(_gs.get("journey_kills")) == 0 and int(_gs.get("journey_weapons_found")) == 0 and int(_gs.get("best_kills")) == 4, "begin_journey：本局清零，best_kills 保留 4")
	_gs.call("start_run")
	for i in 6:
		_gs.call("record_kill")
		_gs.call("add_journey_kill")
	_gs.call("settle_run_death", {}, {})
	_check(int(_gs.get("best_kills")) == 6, "本局 6 杀 → best_kills 升到 6")
	_gs.call("begin_journey")
	_gs.call("start_run")
	for i in 2:
		_gs.call("record_kill")
		_gs.call("add_journey_kill")
	_gs.call("settle_run_death", {}, {})
	_check(int(_gs.get("best_kills")) == 6, "下一局只打 2 杀 → best_kills 仍是 6（不降）")
	_gs.call("begin_journey")
	_gs.call("start_run")
	_check((_gs.get("last_death_stats") as Dictionary).is_empty(), "新一局 start_run 清掉上一局的 last_death_stats")
	print("\n[4] 归家摘要「N 地」= 本局走过的最远地点数")
	# 构造：历史累计解锁 3 个地点（含山道），但本局只走到旧城（第 2 站）
	var ua: Array = _gs.get("unlocked_areas")
	ua.clear(); ua.append_array(["suburb", "oldtown", "mountain"])
	_gs.set("farthest_area_order", 3); _gs.set("farthest_area_name", "山道")
	_check(int(ua.size()) == 3, "历史 unlocked_areas = 3 个地点（含山道）")
	_gs.call("begin_journey")
	_gs.call("record_area_reached", "suburb", "城郊")
	_gs.call("record_area_reached", "oldtown", "旧城")
	_check(int(_gs.get("journey_farthest_area_order")) == 2, "本局只走到第 2 站 → journey_farthest_area_order=2")
	_gs.call("add_journey_kill"); _gs.call("add_journey_time", 3.0)
	var sum: Dictionary = _gs.call("record_journey")
	_check(int(sum.get("areas", -1)) == 2, "归家摘要 areas=2（本局走过 2 地，不是历史 3 地）")
	_check(int(sum.get("areas", -1)) == int(_gs.get("journey_farthest_area_order")), "摘要 areas = journey_farthest_area_order")
	_check(int(sum.get("kills", -1)) == 1, "摘要 kills 仍是 1（未受影响）")
	# 之后开新一局、未走到任何地点就归家（模拟极短旅程）：areas=0
	_gs.call("begin_journey")
	var sum2: Dictionary = _gs.call("record_journey")
	_check(int(sum2.get("areas", -1)) == 0, "新一局未走到任何地点 → 摘要 areas=0（不再出现历史累计的 3）")
	_gs.call("begin_journey")
	print("\n[5] 源码 / 持久化边界")
	var src := FileAccess.get_file_as_string("res://scripts/game_state.gd")
	var save_start := src.find("func save_game()")
	var save_end := src.find("func _write_raw(")
	var save_body := src.substr(save_start, save_end - save_start)
	_check(save_body.find("journey_weapons_found") < 0 and save_body.find("last_death_stats") < 0, "save_game 不写 journey_weapons_found / last_death_stats（仅内存）")
	_check(save_body.find("\"best_kills\": best_kills") >= 0, "best_kills 仍持久化")
	_check(src.find("var kills_for_record := journey_kills if journey_active else run_kills") >= 0, "settle_run_death 在旅程中用 journey_kills，否则用 run_kills")
	_check(src.find("last_death_stats = {\"kills\": kills_for_record, \"weapons_found\": weapons_for_record}") >= 0, "settle_run_death 记录 last_death_stats")
	var settle_start := src.find("func settle_run_death(")
	var settle_end := src.find("func meets_legend_goal(")
	var settle_body := src.substr(settle_start, settle_end - settle_start)
	_check(settle_body.find("journey_active = false") > settle_body.find("last_death_stats = {\"kills\": kills_for_record"), "settle_run_death 内先记 last_death_stats，再关 journey_active")
	_check(src.find("\"areas\": journey_farthest_area_order") >= 0 and src.find("\"areas\": unlocked_areas.size()") < 0, "归家摘要 areas 只读本局最远地点数")
	_check(src.find("journey_weapons_found = 0") >= 0, "reset_save 清零 journey_weapons_found")
	_gs.call("reset_save")
	_check(int(_gs.get("journey_weapons_found")) == 0 and (_gs.get("last_death_stats") as Dictionary).is_empty(), "reset_save 后 journey_weapons_found=0 / last_death_stats 为空")
	# 还原单元现场，准备真实场景
	_restore_state(saved)
	# ================= 真实场景集成 =================
	await _integration()
	_restore_state(saved)
	_finish()

func block_value(key: String) -> int:
	var ds: Dictionary = _gs.call("push_death_summary")
	return int(ds.get(key, -1))

func _restore_state(saved: Dictionary) -> void:
	_gs.set("legend_weapon", saved["legend"])
	_gs.set("farthest_area_order", int(saved["fo"]))
	_gs.set("farthest_area_name", str(saved["fa"]))
	var ua: Array = _gs.get("unlocked_areas")
	ua.clear()
	for a in (saved["ua"] as Array):
		ua.append(a)
	_gs.set("deaths", int(saved["deaths"]))
	_gs.set("best_kills", int(saved["bk"]))
	_gs.set("materials", int(saved["mat"]))
	_gs.set("journey_wins", int(saved["jw"]))
	_gs.set("journey_active", false)
	_gs.set("journey_farthest_area_order", 0)
	_gs.set("journey_kills", 0)
	_gs.set("journey_weapons_found", 0)
	_gs.set("journey_time_sec", 0.0)
	_gs.set("journey_segments", 0)
	_gs.set("last_death_stats", {})
	_gs.set("last_run_summary", {})
	_gs.set("current_area_name", "")
	_gs.call("clear_run_boons")
	_gs.call("clear_run_data")
	var inv_now = _gs.get("inventory")
	if inv_now != null and inv_now.has_method("from_dict"):
		inv_now.call("from_dict", (saved["inv"] as Dictionary).duplicate(true))
	var cl: Array = _gs.get("cleared_levels")
	cl.clear()
	for c in (saved["cleared"] as Array):
		cl.append(c)

func _integration() -> void:
	print("\n[6] 真实场景集成：第 1 段 10 杀 → 第 2 段阵亡 → 死亡面板显示整局 10 杀")
	print("   现场已还原（真实存档内存值），重新开始一局")
	var run_script = load("res://scripts/run_generator.gd")
	var gen = run_script.new()
	gen.generate_run(20261217)
	_gs.call("begin_journey")
	_gs.call("clear_run_boons")
	_gs.call("set_run_data", gen.to_dict())
	_router.set("current_run", gen)
	gen.call("push_current_encounter")
	_gs.call("set_run_position", 0, 0)
	# ---- 第 1 段：真实战斗，自动打完（与 verify_segment_flow 同一套走位/攻击）----
	var b1: Node = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(b1)
	await process_frame
	await process_frame
	var p1: Node2D = b1.get("player") as Node2D
	_check(p1 != null, "第 1 段真实 battle + 真实玩家")
	var held: int = 0
	var t0 := Time.get_ticks_msec()
	while not bool(b1.get("_finished")) and Time.get_ticks_msec() - t0 < 90000 and not bool(p1.get("dead")):
		var enemies: Array = []
		for e in get_nodes_in_group("enemies"):
			if is_instance_valid(e) and int(e.get("hp")) > 0:
				enemies.append(e)
		if enemies.is_empty():
			await physics_frame
			continue
		var best: Node2D = null
		var best_d := 1e9
		for e in enemies:
			var d: float = p1.global_position.distance_to((e as Node2D).global_position)
			if d < best_d:
				best_d = d
				best = e as Node2D
		var to: Vector2 = best.global_position - p1.global_position
		p1.set("facing", to.normalized())
		var want_key := 0
		if best_d > 13.0:
			if absf(to.x) >= absf(to.y):
				want_key = KEY_D if to.x > 0 else KEY_A
			else:
				want_key = KEY_S if to.y > 0 else KEY_W
		if want_key != held:
			if held != 0:
				_set_move(held, false)
			if want_key != 0:
				_set_move(want_key, true)
			held = want_key
		if int(p1.get("hp")) <= 3:
			var away_key := 0
			if absf(to.x) >= absf(to.y):
				away_key = KEY_A if to.x > 0 else KEY_D
			else:
				away_key = KEY_W if to.y > 0 else KEY_S
			if away_key != held:
				if held != 0:
					_set_move(held, false)
				_set_move(away_key, true)
				held = away_key
			p1.call("try_dash")
			p1.call("try_skill")
			await physics_frame
			continue
		if best_d <= 22.0:
			p1.call("try_attack")
		elif best_d <= 40.0:
			p1.call("try_dash")
		if enemies.size() >= 3:
			p1.call("try_skill")
		await physics_frame
	if held != 0:
		_set_move(held, false)
	var k1 := int(b1.get("_kills"))
	print("   第 1 段：_finished=%s kills=%d journey_kills=%d hp=%d" % [str(bool(b1.get("_finished"))), k1, int(_gs.get("journey_kills")), int(p1.get("hp"))])
	_check(bool(b1.get("_finished")) and k1 == 10, "第 1 段真实打完 10 杀（实际 %d）" % k1)
	_check(int(_gs.get("journey_kills")) == 10 and int(_gs.get("journey_weapons_found")) == 0, "整局累计：10 杀 / 0 武器")
	# 选祝福
	_press(KEY_1)
	await process_frame
	await process_frame
	var bp: Control = b1.get("_boon_panel") as Control
	_check(bp == null or not bool(bp.call("is_open")), "祝福已选、面板关闭")
	# 推进到第 2 段（真实 advance_run）
	_router.call("advance_run")
	await process_frame
	await process_frame
	var enc2: Dictionary = _gs.get_meta("current_encounter") if _gs.has_meta("current_encounter") else {}
	print("   第 2 段遭遇：%s / %s" % [str(enc2.get("id", "")), str(enc2.get("segment_type", ""))])
	_check(str(enc2.get("id", "")) == "suburb_s1" and str(enc2.get("segment_type", "")) == "pickup", "进入第 2 段 suburb_s1（拾取段，seed 决定）")
	b1.queue_free()
	await process_frame
	# ---- 第 2 段：真实 battle（拾取段，无敌人）；拾 1 把武器，然后被击杀 ----
	var b2: Node = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(b2)
	await process_frame
	await process_frame
	var p2: Node2D = b2.get("player") as Node2D
	_check(p2 != null, "第 2 段真实 battle + 真实玩家")
	_check(int(_gs.get("run_kills")) == 0 and int(_gs.get("journey_kills")) == 10, "第 2 段 start_run：run_kills 清零，journey_kills 仍 10")
	_check((_gs.get("last_death_stats") as Dictionary).is_empty(), "第 2 段 start_run 清掉旧的 last_death_stats")
	var w: Dictionary = load("res://scripts/weapon_data.gd").make_instance("staff", "rough", [], "")
	var pk: Dictionary = p2.call("pickup_weapon", w)
	_check(int(pk.get("slot", -1)) >= 0, "第 2 段拾取 1 把武器（槽 %d）" % int(pk.get("slot", -1)))
	_check(int(_gs.get("journey_weapons_found")) == 1 and int(_gs.get("run_weapons_found")) == 1, "整局拾得武器 1 把（run_weapons_found 也为 1）")
	# 致死伤害：走玩家真实 apply_damage → receive_hit → _die → settle_run_death → died → 面板
	p2.call("apply_damage", 999)
	await process_frame
	await process_frame
	print("   第 2 段阵亡后：_finished=%s journey_active=%s last_death_stats=%s best_kills=%d deaths=%d" % [str(bool(b2.get("_finished"))), str(bool(_gs.get("journey_active"))), str(_gs.get("last_death_stats")), int(_gs.get("best_kills")), int(_gs.get("deaths"))])
	_check(bool(p2.get("dead")) and bool(b2.get("_finished")), "玩家真实死亡，战斗进入结算")
	_check(not bool(_gs.get("journey_active")), "阵亡结算后 journey_active=false")
	var dp: Control = b2.get("_death_panel") as Control
	_check(dp != null and bool(dp.visible), "死亡结算面板已显示")
	var dd: Dictionary = dp.call("get_data") if dp != null else {}
	print("   死亡面板数据：%s" % str(dd))
	_check(int(dd.get("kills", -1)) == 10, "死亡面板「杀死 N 人」= 整局 10（不是第 2 段的 0）")
	_check(int(dd.get("weapons_found", -1)) == 1, "死亡面板「拾得 N 把武器」= 整局 1（不是只在第 1 段拾的 0）")
	_check(str(dd.get("area", "")) == "城郊", "死亡面板地点 = 城郊（%s）" % str(dd.get("area", "")))
	var ds: Dictionary = _gs.call("push_death_summary")
	_check(int(ds.get("kills", -1)) == 10 and int(ds.get("weapons_found", -1)) == 1, "push_death_summary 与面板一致（10 / 1）")
	_check(int(_gs.get("best_kills")) == 10, "best_kills = 10（整局击杀）")
	_check(int(_gs.get("journey_kills")) == 10 and int(_gs.get("run_kills")) == 0, "journey_kills=10 / run_kills=0（两套口径都在且正确）")
	_check(not bool(_gs.call("meets_legend_goal")), "只到城郊、10 杀：传世目标仍未达成（阈值未动）")
	b2.queue_free()
	await process_frame
	_router.call("abandon_run")
	_gs.remove_meta("current_encounter") if _gs.has_meta("current_encounter") else null

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 局内统计按整局计算验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
