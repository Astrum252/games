## 真实 battle 场景「通关第一段」流程验证（2026-12-17）
## 用法：Godot --headless --fixed-fps 60 --path D:\works\games --script res://tools/verify_segment_flow.gd
## 目的：此前 verify_pacing / verify_victory_panel 都是直接 `_die()` 或直接 `_finish(true)`，从未让玩家角色真的
##       靠自己的攻击把一波波敌人打完、走向祝福/结算/下一段。本脚本实例化**真实 battle 场景**（真实玩家、真实敌人、
##       真实波次/击杀/奖励/SceneRouter），用玩家自己的公开输入接口（try_attack / try_skill / try_dash / move 输入）
##       驱动一个极简「自动战斗」循环，把「城郊·第 1 段」从第 1 波打到最后一波，然后检查：
##   1) 场景里各项真实：_encounter 是遭遇模式、第 1 段战斗、目标击杀数 = 总敌人数（8..28）、至少 2 波
##   2) 自动战斗真的发起攻击并把敌人打死（不是脚本直接 _die）
##   3) 打完全部波次后：_finished=true、玩家存活、GameState 死亡数未增、材料增加、journey_kills 累计 ≥目标
##   4) 胜利后**先弹祝福三选一**（_boon_panel.is_open()），胜利面板此时还没显示
##   5) 真实按键选第 1 个祝福 → 写入 run_boons、面板关闭
##   6) 选完祝福后胜利结算面板显示，数据为「遭遇清除」、击杀≥目标、有「下一站」和「祝福」行
##   7) 真实调用 SceneRouter.advance_run()（等同玩家按 E）→ 进入下一段
##   8) 全程只在内存：--script 工具态 no_persist，结束还原 GameState 的快照数据；不碰真实存档/快照/设置
##   注：headless 下没有鼠标/相机聚焦，玩家朝向由本脚本直接写 facing（等同玩家把鼠标指向最近敌人）；
##       攻击走玩家自己的 try_attack()（真实前摇/判定帧/体力消耗/冷却），不调用敌人 _die、不修改敌人血量。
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
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	var ev2 := InputEventKey.new()
	ev2.keycode = code
	ev2.pressed = false
	Input.parse_input_event(ev2)

func _set_move(dir: String, on: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_A if dir == "A" else (KEY_D if dir == "D" else (KEY_W if dir == "W" else KEY_S))
	ev.physical_keycode = ev.keycode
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
		"mods": _gs.get("unlocked_story").duplicate() if _gs.get("unlocked_story") is Array else [],
	}
	_check(bool(_gs.get("no_persist")), "工具态 no_persist=true（不会写真实存档/快照）")
	print("[1] 用真实 SceneRouter.start_run 开一局")
	var run_script = load("res://scripts/run_generator.gd")
	var gen = run_script.new()
	var seed_value := 20261217
	gen.generate_run(seed_value)
	# 直接走 router.start_run：会 new RunGenerator 自己生成（用它的 seed），并设好 route data / encounter / 切到 battle
	# 不走 start_run 的切场景（会 change_scene_to_file 到真实 battle.tscn，headless 也能用，但我们要挂自己的引用）；
	# 所以按 router.start_run 的同样步骤手动装配（与既有 verify_pacing 同法），并把 current_run 挂上。
	_gs.call("begin_journey")
	_gs.call("clear_run_boons")
	_gs.call("set_run_data", gen.to_dict())
	_router.set("current_run", gen)
	gen.call("push_current_encounter")
	_gs.call("set_run_position", 0, 0)
	var enc: Dictionary = _gs.get_meta("current_encounter") if _gs.has_meta("current_encounter") else {}
	print("   encounter: ", str(enc.get("id", "")), " type=", str(enc.get("segment_type", "")), " victory=", str(enc.get("victory", "")), " 敌人数=", (enc.get("enemies", []) as Array).size())
	_check(str(enc.get("segment_type", "")) == "combat", "第 1 段是战斗段")
	var battle: Node = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(battle)
	await process_frame
	await process_frame
	var player: Node2D = battle.get("player") as Node2D
	_check(player != null, "真实 battle 挂载了真实玩家")
	var kill_target := int(battle.get("kill_target"))
	var groups: Array = battle.get("_wave_groups")
	var total_enemies := 0
	for g in groups:
		total_enemies += (g as Array).size()
	print("   目标击杀=%d，波次=%d，总敌人数=%d" % [kill_target, groups.size(), total_enemies])
	# 每局 seed 决定第 1 段目标数（实机随机 seed 时是 14；本固定 seed 是 10）
	_check(kill_target == total_enemies and kill_target >= 8 and kill_target <= 28, "第 1 段击杀目标 = 总敌人数且落在 8..28（实际 %d）" % kill_target)
	_check(groups.size() >= 2, "第 1 段至少 2 波（实际 %d）" % groups.size())
	_check(int(_gs.get("deaths")) == int(saved["deaths"]), "开局未增加死亡数")
	var mat_before := int(_gs.get("materials"))
	var jk_before := int(_gs.get("journey_kills"))
	print("[2] 自动战斗：用玩家自己的攻击/技能/冲刺/走位接口打完所有波次（不直接杀敌）")
	var first_hit_at := -1
	var held := ""
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var lows := 0
	while not bool(battle.get("_finished")) and Time.get_ticks_msec() - t0 < 90000 and not bool(player.get("dead")):
		frames += 1
		var enemies: Array = []
		for e in get_nodes_in_group("enemies"):
			if is_instance_valid(e) and int(e.get("hp")) > 0:
				enemies.append(e)
		if enemies.is_empty():
			await physics_frame
			continue
		# 找最近的敌人
		var best: Node2D = null
		var best_d := 1e9
		for e in enemies:
			var d: float = player.global_position.distance_to((e as Node2D).global_position)
			if d < best_d:
				best_d = d
				best = e as Node2D
		# 面向最近敌人（player 自己的朝向由鼠标/锁定决定；无鼠标时用 locked 或 facing 直接设）
		var to: Vector2 = best.global_position - player.global_position
		player.set("facing", to.normalized())
		# 走位：距离远就靠近，太近就后撤（用真实方向键输入）
		var want := ""
		if best_d > 13.0:
			if absf(to.x) >= absf(to.y):
				want = "D" if to.x > 0 else "A"
			else:
				want = "S" if to.y > 0 else "W"
		if want != held:
			if held != "":
				_set_move(held, false)
			if want != "":
				_set_move(want, true)
			held = want
		# 攻击：距离够就普通攻击；技能好了且附近敌人多就放；血量低就冲刺拉开
		var hp_now := int(player.get("hp"))
		if hp_now <= 3:
			lows += 1
			# 残血战术：先冲刺拉开（真实方向键反向），再用 Q 清一圈
			var away := ""
			if absf(to.x) >= absf(to.y):
				away = "A" if to.x > 0 else "D"
			else:
				away = "W" if to.y > 0 else "S"
			if away != held:
				if held != "":
					_set_move(held, false)
				_set_move(away, true)
				held = away
			player.call("try_dash")
			player.call("try_skill")
			await physics_frame
			continue
		if best_d <= 22.0 and player.has_method("try_attack"):
			var ok: bool = player.call("try_attack")
			if ok:
				first_hit_at = frames if first_hit_at < 0 else first_hit_at
		elif best_d <= 40.0 and player.has_method("try_dash"):
			# 冲刺接近（真实方向键已按住）
			player.call("try_dash")
		if enemies.size() >= 3 and player.has_method("try_skill"):
			player.call("try_skill")
		await physics_frame
	if held != "":
		_set_move(held, false)
	var secs := float(Time.get_ticks_msec() - t0) / 1000.0
	print("   自动战斗结束：%s，用时 %.1fs，帧 %d，battle._kills=%d，journey_kills=%d，hp=%d，残血帧=%d" % [
		"FINISHED" if bool(battle.get("_finished")) else ("DEAD" if bool(player.get("dead")) else "TIMEOUT"), secs, frames, int(battle.get("_kills")), int(_gs.get("journey_kills")), int(player.get("hp")), lows])
	_check(first_hit_at >= 0, "自动战斗真的由玩家自己发起了攻击（首个攻击帧 %d）" % first_hit_at)
	print("[3] 战斗结果检查")
	_check(bool(battle.get("_finished")), "自动战斗在 90s 内打完（用时 %.1fs）" % secs)
	_check(int(battle.get("_kills")) >= kill_target, "battle._kills ≥ %d（实际 %d）" % [kill_target, int(battle.get("_kills"))])
	_check(not bool(player.get("dead")), "玩家存活（hp=%d）" % int(player.get("hp")))
	_check(int(_gs.get("deaths")) == int(saved["deaths"]), "胜利没有增加死亡数")
	_check(int(_gs.get("materials")) > mat_before, "击杀奖励材料入账（%d → %d）" % [mat_before, int(_gs.get("materials"))])
	_check(int(_gs.get("journey_kills")) >= kill_target, "整局累计击杀 journey_kills ≥ %d（实际 %d）" % [kill_target, int(_gs.get("journey_kills"))])
	print("[4] 胜利后先弹祝福三选一，胜利面板尚未显示")
	var bp: Control = battle.get("_boon_panel") as Control
	var vp: Control = battle.get("_victory_panel") as Control
	var boon_open := bp != null and bool(bp.call("is_open"))
	_check(boon_open, "胜利后祝福三选一打开（_boon_panel.is_open()）")
	_check(vp != null and not bool(vp.call("is_showing")), "选祝福前胜利结算面板还没显示")
	var before_boon: Dictionary = _gs.call("get_run_boons")
	var owned_before := before_boon.size()
	print("   选择前已拥有祝福：%s" % str(before_boon))
	print("[5] 真实按键选第 1 个祝福")
	_press(KEY_1)
	await process_frame
	await process_frame
	var after_boon: Dictionary = _gs.call("get_run_boons")
	print("   选择后祝福：%s" % str(after_boon))
	_check(after_boon.size() == owned_before + 1, "选第 1 个祝福后 run_boons 多了一条（%d → %d）" % [owned_before, after_boon.size()])
	_check(not bool(bp.call("is_open")), "选完后面板关闭")
	print("[6] 选完祝福后胜利结算面板显示且数据正确")
	await process_frame
	await process_frame
	_check(vp != null and bool(vp.call("is_showing")), "选完祝福后胜利面板显示")
	if vp != null:
		var d: Dictionary = vp.call("get_data")
		var txt := ""
		for r in (d.get("rows", []) as Array):
			txt += "%s=%s;" % [str(r[0]), str(r[1])]
		print("   胜利面板数据：title=%s hint=%s rows=%s" % [str(d.get("title", "")), str(d.get("hint", "")), txt])
		_check(str(d.get("title", "")) == "遭遇清除", "标题为「遭遇清除」")
		_check(txt.find("击杀=") >= 0 and txt.find("下一站=城郊 · 第 2 段") >= 0, "数据含击杀行、下一站指向 城郊 · 第 2 段")
		_check(txt.find("祝福=") >= 0, "数据含「祝福」行（选完的祝福摘要）")
	print("[7] 按 E（真实 SceneRouter.advance_run）进入下一段")
	var segs_before := int(_gs.get("journey_segments"))
	_router.call("advance_run")
	await process_frame
	await process_frame
	var pos: Dictionary = _gs.call("get_run_position")
	var rd: Dictionary = _gs.call("get_run_data")
	var next_seg := ""
	if not rd.is_empty():
		var areas: Array = rd.get("areas", [])
		var ai := int(pos.get("area", 0))
		var si := int(pos.get("segment", 0))
		if ai < areas.size() and si < ((areas[ai] as Dictionary).get("segments", []) as Array).size():
			next_seg = str(((areas[ai] as Dictionary).get("segments", []) as Array)[si].get("type", ""))
	_check(int(pos.get("area", -1)) == 0 and int(pos.get("segment", -1)) == 1 or int(pos.get("area", -1)) == 1, "推进后位置到第 2 段或更后（%s）" % str(pos))
	_check(int(_gs.get("journey_segments")) >= segs_before + 1, "journey_segments 递增（%d → %d）" % [segs_before, int(_gs.get("journey_segments"))])
	var enc2: Dictionary = _gs.get_meta("current_encounter") if _gs.has_meta("current_encounter") else {}
	print("   当前遭遇：%s / %s / %s" % [str(enc2.get("id", "")), str(enc2.get("area_name", "")), str(enc2.get("segment_type", ""))])
	_check(not enc2.is_empty(), "新遭遇数据已压入 meta（%s）" % str(enc2.get("id", "")))
	_check(int(enc2.get("segment_index", -1)) == 1, "新遭遇是第 2 段（segment_index=1）")
	print("[8] 还原内存现场")
	# 结束：清掉 current_run / encounter / boons 等，还原被改动的持久字段（no_persist 下不落盘）
	# current_run 由 SceneRouter 持有，不在 GameState：把它清掉
	_router.call("abandon_run")
	# abandon_run 里 remove_meta 的是 battle 的 meta 还是 router 的？现有代码给的是 router.remove_meta("current_encounter")；
	# 遭遇数据实际在 GameState.set_meta("current_encounter")（见 push_current_encounter）。两处都清。
	_router.remove_meta("current_encounter") if _router.has_meta("current_encounter") else null
	_gs.remove_meta("current_encounter") if _gs.has_meta("current_encounter") else null
	battle.queue_free()
	await process_frame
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
	_gs.call("clear_run_boons")
	var inv_now = _gs.get("inventory")
	if inv_now != null and inv_now.has_method("from_dict"):
		inv_now.call("from_dict", saved["inv"])
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 真实战斗场景打穿第 1 段全流程验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
