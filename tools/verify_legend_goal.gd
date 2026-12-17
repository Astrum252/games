## 传世目标「按本局计算」验证（2026-12-16 夜）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_legend_goal.gd
## 背景：原来 meets_legend_goal() 读跨局持久化的 farthest_area_order，玩家只要曾到过山道，之后每局
##       0 击杀阵亡也会白送一把传世。现在只看本局：journey_kills ≥ 58 **且** journey_farthest_area_order ≥ 3
##       （2026-12-17 恢复设计 §5.7 的「击杀 + 走过地点」双条件语义；旧「或」导致固定 6 地路线下恒真白送）。
## 只改内存（--script 自动 no_persist），不碰真实存档 / 快照目录。
##   1) 不在旅程中 → 不达标（哪怕历史最远=6、run_kills=20）
##   2) begin_journey 清零本局进度 → 只到城郊/旧城无击杀：不达标
##   3) 2026-12-17：目标恢复设计 §5.7 的「且」语义（击杀 58 **且** 走到第 3 地），阈值 20→58
##      ——单看击杀（哪怕 58）不够、单看地点（走到家）不够，必须两者同时满足
##   4) 单条件都不达标：击杀够但只到旧城 → 不达标；走到山道但击杀不够 → 不达标
##   5) settle_run_death：未达标不送新传世（且不保留粗制武器）；达标才送；已有传世时保留最强的那把
##   6) 一局只兑现一次：阵亡结算后 journey_active=false，再阵亡不重复送
##   7) record_journey（归家）：达标时保留随身传世或奖励一把、摘要记 legend；未达标不动
##   8) reset_save 清零本局字段；这些字段不写进存档（save_game 的字典里没有）
extends SceneTree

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

func _legend(weapon_id: String = "machete") -> Dictionary:
	var W := load("res://scripts/weapon_data.gd")
	return W.make_instance(weapon_id, "legend", [], "")

func _rough(weapon_id: String = "machete") -> Dictionary:
	var W := load("res://scripts/weapon_data.gd")
	return W.make_instance(weapon_id, "rough", [], "")

func _run() -> void:
	var gs := root.get_node("GameState")
	var saved := {
		"legend": (gs.get("legend_weapon") as Dictionary).duplicate(true),
		"fo": int(gs.get("farthest_area_order")),
		"fa": str(gs.get("farthest_area_name")),
		"ua": (gs.get("unlocked_areas") as Array).duplicate(true),
		"deaths": int(gs.get("deaths")),
		"bk": int(gs.get("best_kills")),
		"win": int(gs.get("journey_wins")),
		"jc": int(gs.get("run_kills")),
		"inv": gs.get("inventory").to_dict(),
	}
	print("\n[1] 不在旅程中：历史进度不算数")
	gs.set("journey_active", false)
	gs.set("farthest_area_order", 6)
	gs.set("farthest_area_name", "家")
	(gs.get("unlocked_areas") as Array).clear()
	(gs.get("unlocked_areas") as Array).append_array(["suburb", "oldtown", "mountain", "ferry", "farside", "home"])
	gs.set("run_kills", 20)
	gs.set("journey_kills", 20)
	gs.set("journey_farthest_area_order", 6)
	_check(not bool(gs.call("meets_legend_goal")), "journey_active=false：run_kills=20、本局/历史最远=6 都不达标")
	gs.set("journey_active", true)
	_check(not bool(gs.call("meets_legend_goal")), "journey_active=true、走到第 6 地但 journey_kills=20 < 58 → 不达标（需击杀与地点同时满足）")
	gs.set("journey_kills", 58)
	_check(bool(gs.call("meets_legend_goal")), "走到第 6 地且 journey_kills=58 → 达标（「且」语义：击杀 58 且 ≥3 地）")
	print("\n[2] begin_journey 清零本局进度")
	gs.set("journey_active", true)
	gs.set("journey_kills", 33)
	gs.set("journey_farthest_area_order", 5)
	gs.set("journey_time_sec", 99.0)
	gs.set("journey_segments", 7)
	gs.call("begin_journey")
	_check(bool(gs.get("journey_active")), "begin_journey：journey_active=true")
	_check(int(gs.get("journey_kills")) == 0 and int(gs.get("journey_farthest_area_order")) == 0, "begin_journey 清零本局击杀与最远序号")
	_check(float(gs.get("journey_time_sec")) == 0.0 and int(gs.get("journey_segments")) == 0, "begin_journey 清零用时/段数（原有行为不变）")
	_check(int(gs.get("farthest_area_order")) == 6 and int(gs.get("unlocked_areas").size()) == 6, "持久化历史最远/解锁列表不受影响（仍 6 / 6 站）")
	_check(not bool(gs.call("meets_legend_goal")), "刚开一局：历史最远 6、但本局 0 击杀/0 地 → 不达标")
	print("\n[3] 本局击杀阈值")
	for i in 57:
		gs.call("add_journey_kill")
	_check(int(gs.get("journey_kills")) == 57 and not bool(gs.call("meets_legend_goal")), "本局 57 击杀、未走到第 3 地 → 还不达标")
	gs.call("add_journey_kill")
	_check(int(gs.get("journey_kills")) == 58 and not bool(gs.call("meets_legend_goal")), "本局 58 杀但仍未走到第 3 地 → 不达标（击杀单条件不够）")
	gs.call("begin_journey")
	print("\n[4] 本局地点阈值：走到第 3 地但击杀不够 → 仍不达标")
	gs.call("record_area_reached", "suburb", "城郊")
	gs.call("record_area_reached", "oldtown", "旧城")
	_check(int(gs.get("journey_farthest_area_order")) == 2 and not bool(gs.call("meets_legend_goal")), "本局走到旧城（2 地）→ 不达标")
	gs.call("record_area_reached", "mountain", "山道")
	_check(int(gs.get("journey_farthest_area_order")) == 3 and not bool(gs.call("meets_legend_goal")), "本局走到山道（第 3 地）但 0 杀 → 不达标（地点单条件不够）")
	for i in 58:
		gs.call("add_journey_kill")
	_check(int(gs.get("journey_kills")) == 58 and bool(gs.call("meets_legend_goal")), "本局走到山道且累计 58 杀 → 达标（两个条件同时满足）")
	gs.call("record_area_reached", "oldtown", "旧城")
	_check(int(gs.get("journey_farthest_area_order")) == 3 and bool(gs.call("meets_legend_goal")), "回到较近地点：本局最远不回退（仍 3）")
	# 历史最远为 1 但本局走到山道：仍按本局达标
	gs.set("farthest_area_order", 1)
	_check(bool(gs.call("meets_legend_goal")), "历史最远=1 不影响：本局走到山道就达标")
	gs.set("farthest_area_order", 6)
	print("\n[5] settle_run_death：未达标不送，达标才送")
	gs.call("begin_journey")
	gs.set("legend_weapon", {})
	gs.call("record_area_reached", "suburb", "城郊")
	# 本局只到城郊、0 击杀，主手是一把粗制柴刀 → 不达标：粗制消失、不保留、不送新传世
	var r1: Dictionary = gs.call("settle_run_death", _rough("machete"), {})
	_check(r1.is_empty() and (gs.get("legend_weapon") as Dictionary).is_empty(), "未达标阵亡：不送传世，legend_weapon 仍为空")
	_check(not bool(gs.get("journey_active")), "阵亡结算后 journey_active=false（本局结束）")
	# 关键：即便历史解锁列表是 6 站、farthest_area_order=6，这一局只到城郊也绝不送
	_check(int(gs.get("farthest_area_order")) == 6 and int(gs.get("unlocked_areas").size()) == 6, "此时历史最远仍是 6 / 6 站（复现旧 bug 的条件）")
	_check(not bool(gs.call("meets_legend_goal")), "此时 meets_legend_goal 为假（旧逻辑会恒真白送）")
	# 再次阵亡（不在旅程中）也不送
	var r2: Dictionary = gs.call("settle_run_death", {}, {})
	_check(r2.is_empty() and (gs.get("legend_weapon") as Dictionary).is_empty(), "非旅程中再阵亡：仍不送传世")
	print("\n[6] 达标阵亡：送传世；已有传世保留最强")
	gs.call("begin_journey")
	gs.set("legend_weapon", {})
	gs.call("record_area_reached", "suburb", "城郊")
	gs.call("record_area_reached", "oldtown", "旧城")
	gs.call("record_area_reached", "mountain", "山道")
	for i in 58:
		gs.call("add_journey_kill")
	var r3: Dictionary = gs.call("settle_run_death", _rough("machete"), {})
	_check(not r3.is_empty() and str(r3.get("quality_id", "")) == "legend", "本局走到山道且 58 杀后阵亡：奖励一把传世（%s）" % str(r3.get("name", "")))
	_check(str((gs.get("legend_weapon") as Dictionary).get("quality_id", "")) == "legend", "legend_weapon 已写入该传世")
	# 第二局：本局只到城郊就阵亡，但手上带着这把传世 → 传世保留（§5.5），不再额外发新传世
	gs.call("begin_journey")
	gs.call("record_area_reached", "suburb", "城郊")
	var carried := (gs.get("legend_weapon") as Dictionary).duplicate(true)
	var r4: Dictionary = gs.call("settle_run_death", carried, {})
	_check(not r4.is_empty() and str(r4.get("name", "")) == str(carried.get("name", "")) and str(r4.get("quality_id", "")) == "legend", "未达标但手上有传世：保留手上的那把（§5.5），不另发")
	# 记录类字段分开：add_journey_kill 只加 journey_kills，不动 run_kills；record_kill 只加 run_kills
	gs.call("begin_journey")
	gs.set("run_kills", 7)
	gs.call("add_journey_kill")
	_check(int(gs.get("journey_kills")) == 1 and int(gs.get("run_kills")) == 7, "add_journey_kill 只加本局累计击杀，不动 run_kills（%d / %d）" % [int(gs.get("journey_kills")), int(gs.get("run_kills"))])
	gs.call("record_kill")
	_check(int(gs.get("run_kills")) == 8 and int(gs.get("journey_kills")) == 1, "record_kill 只加 run_kills，不动 journey_kills（%d / %d）" % [int(gs.get("run_kills")), int(gs.get("journey_kills"))])
	gs.set("run_kills", 0)
	print("\n[7] 击杀达标但没走到第 3 地 → 不送（「且」语义）")
	gs.call("begin_journey")
	gs.set("legend_weapon", {})
	for i in 58:
		gs.call("add_journey_kill")
	var r5: Dictionary = gs.call("settle_run_death", _rough("staff"), {})
	_check(r5.is_empty() and (gs.get("legend_weapon") as Dictionary).is_empty(), "本局 58 杀但 0 地点进度阵亡：不送传世（需同时走到第 3 地）")
	print("\n[8] record_journey（归家）：达标时保留随身传世或奖励一把")
	gs.call("begin_journey")
	gs.set("legend_weapon", {})
	if gs.get("inventory") != null:
		gs.get("inventory").call("set_weapon", 0, {})
		gs.get("inventory").call("set_weapon", 1, {})
	gs.call("record_area_reached", "home", "家")
	for i in 58:
		gs.call("add_journey_kill")
	var wins_before := int(gs.get("journey_wins"))
	var sum: Dictionary = gs.call("record_journey")
	_check(int(gs.get("journey_wins")) == wins_before + 1, "归家次数 +1")
	_check(str((gs.get("legend_weapon") as Dictionary).get("quality_id", "")) == "legend", "走完全程归家：获得一把传世奖励（%s）" % str((gs.get("legend_weapon") as Dictionary).get("name", "")))
	_check(str(sum.get("legend", "")) != "" and str(sum.get("legend", "")) == str((gs.get("legend_weapon") as Dictionary).get("name", "")), "归家摘要记录传世名（%s）" % str(sum.get("legend", "")))
	_check(not bool(gs.get("journey_active")), "归家后 journey_active=false（本局结束）")
	# 带着传世归家：保留随身最强的那把，不换发
	gs.call("begin_journey")
	var my_legend := _legend("warhammer")
	my_legend["name"] = "我的传世重锤"
	gs.set("legend_weapon", {})
	if gs.get("inventory") != null:
		gs.get("inventory").call("set_weapon", 0, my_legend)
		gs.get("inventory").call("set_weapon", 1, _legend("machete"))
	gs.call("record_area_reached", "home", "家")
	for i in 58:
		gs.call("add_journey_kill")
	var sum2: Dictionary = gs.call("record_journey")
	_check(str((gs.get("legend_weapon") as Dictionary).get("name", "")) == "我的传世重锤", "带着两把传世归家：保留随身最强的那把（%s）" % str((gs.get("legend_weapon") as Dictionary).get("name", "")))
	_check(str(sum2.get("legend", "")) == "我的传世重锤", "摘要 legend = 保留的传世名")
	# 未达标的归家（模拟/测试里的极短旅程）：不改动已有 legend_weapon
	gs.call("begin_journey")
	gs.set("legend_weapon", {})
	if gs.get("inventory") != null:
		gs.get("inventory").call("set_weapon", 0, {})
		gs.get("inventory").call("set_weapon", 1, {})
	var sum3: Dictionary = gs.call("record_journey")
	_check((gs.get("legend_weapon") as Dictionary).is_empty() and str(sum3.get("legend", "")) == "", "未达标归家（0 杀 0 地）：不奖励传世，摘要 legend 为空")
	print("\n[9] 字段边界：不持久化 + reset_save")
	var src := FileAccess.get_file_as_string("res://scripts/game_state.gd")
	var save_start := src.find("func save_game()")
	var save_end := src.find("func _write_raw(")
	var save_body := src.substr(save_start, save_end - save_start)
	_check(save_body.find("journey_farthest_area_order") < 0 and save_body.find("journey_active") < 0, "save_game 不写本局字段（journey_farthest_area_order / journey_active 不持久化）")
	_check(save_body.find("\"farthest_area_order\": farthest_area_order") >= 0, "历史 farthest_area_order 仍照常持久化（营地展示/解锁用）")
	_check(src.find("func meets_legend_goal() -> bool:\n\tif not journey_active:") >= 0, "meets_legend_goal 先判断 journey_active")
	_check(src.find("journey_farthest_area_order = maxi(journey_farthest_area_order, order)") >= 0, "record_area_reached 更新本局最远")
	_check(src.find("journey_farthest_area_order >= LEGEND_GOAL_AREAS") >= 0 and src.find("or farthest_area_order >= LEGEND_GOAL_AREAS") < 0, "地点条件只读本局字段，不再读历史字段")
	gs.call("reset_save")
	_check(not bool(gs.get("journey_active")) and int(gs.get("journey_farthest_area_order")) == 0 and int(gs.get("journey_kills")) == 0, "reset_save 清零 journey_active / 本局最远 / 本局击杀")
	_check(not bool(gs.call("meets_legend_goal")), "reset_save 后不达标")
	# 还原内存
	gs.set("legend_weapon", saved["legend"])
	gs.set("farthest_area_order", int(saved["fo"]))
	gs.set("farthest_area_name", str(saved["fa"]))
	var ua: Array = gs.get("unlocked_areas")
	ua.clear()
	for a in (saved["ua"] as Array):
		ua.append(str(a))
	gs.set("deaths", int(saved["deaths"]))
	gs.set("best_kills", int(saved["bk"]))
	gs.set("journey_wins", int(saved["win"]))
	gs.set("run_kills", int(saved["jc"]))
	gs.set("journey_active", false)
	gs.set("journey_farthest_area_order", 0)
	gs.set("journey_kills", 0)
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 传世目标按本局计算验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
