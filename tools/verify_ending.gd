## 归家结局验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_ending.gd
##   1) ending.tscn 结构：ending_screen 组 / Background / EndingLayer / SettingsPanel
##   2) 归家统计：begin_journey 清零 → add_journey_kill/time/note_journey_segment → record_journey
##      写入 last_run_summary（击杀/用时/段数/地点数/祝福/次数），journey_wins +1；get_last_run_summary 返回副本
##   3) 归家次数写档/读档：save_game 包含 journey_wins，旧档缺字段时读为 0（源码断言 + 内存行为）
##   4) AREA_ORDER：6 个地点齐全；record_area_reached(home) → order=6；ferry=4 / farside=5（原来会停在 2）
##   5) ending 交互：E/Enter/Space → _leaving=true；设置面板开着时不吃 E；debug_state / get_summary
##   6) 路由与接线：SceneRouter.advance_run 结束切 ending.tscn；leave_ending_to_camp 回营地；
##      battle 记录 journey 击杀/用时；battle._next_stop_label 末段返回「归家」
## 全程不改磁盘存档（no_persist 由 --script 自动开启）。
extends SceneTree

const ENDING := "res://scenes/ending.tscn"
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

func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e

func _run() -> void:
	var gs := root.get_node("GameState")
	# 本测试会在内存里改地点进度/旅程字段，顶部先保存原值，结尾统一还原（工具态不落盘）
	var saved := {"fa": str(gs.get("farthest_area_name")), "fo": int(gs.get("farthest_area_order")), "ua": (gs.get("unlocked_areas") as Array).duplicate(true), "ca": str(gs.get("current_area_name")), "rk": int(gs.get("run_kills"))}
	print("\n[1] 结局场景结构")
	var n: Node = (load(ENDING) as PackedScene).instantiate()
	# 预置一份摘要给画面读取
	gs.set("last_run_summary", {"kills": 156, "time_sec": 754.0, "segments": 18, "areas": 6, "boons": "刃锋×2 疾风×1", "journeys": 3})
	root.add_child(n)
	await process_frame
	await process_frame
	_check(n.is_in_group("ending_screen"), "加入 ending_screen 组")
	_check(n.get_node_or_null("Background") != null, "背景节点存在")
	_check(n.get_node_or_null("EndingLayer") != null, "文字/统计层存在")
	_check(n.get_node_or_null("SettingsPanel") != null, "设置面板已挂载")
	var summ: Dictionary = n.call("get_summary")
	_check(int(summ.get("kills", -1)) == 156 and int(summ.get("journeys", -1)) == 3, "get_summary 读到预置摘要（%s）" % str(summ))
	var st: Dictionary = n.call("debug_state")
	_check(bool(st.has("intro")) and float(st["intro"]) >= 0.0, "debug_state 有 intro")
	print("\n[2] 结局交互")
	n.call("_unhandled_input", _key(KEY_SPACE))
	_check(bool(n.get("_leaving")), "Space → _leaving=true（准备回营地）")
	n.set_process(false)
	n.call("_unhandled_input", _key(KEY_E))
	_check(bool(n.get("_leaving")), "重复按键仍幂等")
	n.queue_free()
	await process_frame
	# 设置面板打开时 E 无效
	var n2: Node = (load(ENDING) as PackedScene).instantiate()
	root.add_child(n2)
	await process_frame
	var sp = n2.get_node("SettingsPanel")
	sp.call("toggle")
	await process_frame
	n2.call("_unhandled_input", _key(KEY_E))
	_check(not bool(n2.get("_leaving")), "设置面板开着时 E 不触发离开")
	sp.call("toggle")
	n2.set_process(false)
	n2.queue_free()
	await process_frame
	print("\n[3] GameState 归家统计")
	gs.call("begin_journey")
	_check(int(gs.get("journey_kills")) == 0 and float(gs.get("journey_time_sec")) == 0.0 and int(gs.get("journey_segments")) == 0, "begin_journey 清零累计")
	# 本局真正走过的地点（第 1、2 站）——归家摘要的「N 地」应为本局走过的最远地点数，不是历史累计解锁数
	gs.call("record_area_reached", "suburb", "城郊")
	gs.call("record_area_reached", "oldtown", "旧城")
	_check(int(gs.get("journey_farthest_area_order")) == 2, "本局走过城郊、旧城 → journey_farthest_area_order=2")
	gs.call("add_journey_kill"); gs.call("add_journey_kill"); gs.call("add_journey_kill")
	gs.call("add_journey_time", 12.5); gs.call("add_journey_time", 7.5)
	for i in 18:
		gs.call("note_journey_segment")
	gs.call("clear_run_boons")
	gs.call("add_run_boon", "blade"); gs.call("add_run_boon", "blade"); gs.call("add_run_boon", "dash")
	var wins0 := int(gs.get("journey_wins"))
	var r: Dictionary = gs.call("record_journey")
	_check(int(gs.get("journey_wins")) == wins0 + 1, "record_journey：归家次数 +1（%d→%d）" % [wins0, int(gs.get("journey_wins"))])
	_check(int(r.get("kills", 0)) == 3 and int(r.get("segments", 0)) == 18, "摘要含击杀 3 / 段数 18（%s）" % str(r))
	_check(absf(float(r.get("time_sec", 0.0)) - 20.0) < 0.001, "摘要含用时 20.0 秒")
	_check(str(r.get("boons", "")) == "刃锋×2 掠影×1", "摘要含祝福（%s）" % str(r.get("boons", "")))
	_check(int(r.get("areas", 0)) == 2 and int(r.get("areas", 0)) == int(gs.get("journey_farthest_area_order")), "摘要地点数 = 本局走到的最远地点数（%d，不是历史累计 %d）" % [int(r.get("areas", 0)), int(gs.get("unlocked_areas").size())])
	_check(int(r.get("journeys", 0)) == int(gs.get("journey_wins")), "摘要次数 = journey_wins")
	var c: Dictionary = gs.call("get_last_run_summary")
	c["kills"] = 999
	_check(int((gs.get("last_run_summary") as Dictionary).get("kills", 0)) == 3, "get_last_run_summary 返回副本，改它不影响内部")
	gs.call("clear_run_boons")
	print("\n[4] 归家次数持久化（源码/行为断言）")
	var src := FileAccess.get_file_as_string("res://scripts/game_state.gd")
	_check(src.find("\"journey_wins\": journey_wins") >= 0, "save_game 写出 journey_wins")
	_check(src.find("journey_wins = int(d.get(\"journey_wins\", 0))") >= 0, "load_game 读回 journey_wins（旧档缺字段为 0）")
	_check(src.find("journey_wins = 0") >= 0, "reset_save 清零 journey_wins")
	_check(bool(gs.get("no_persist")), "本次测试处于 no_persist（不会写真实存档）")
	print("\n[5] AREA_ORDER 修复")
	var order: Dictionary = load("res://scripts/game_state.gd").AREA_ORDER
	_check(order.size() == 6 and int(order.get("ferry", 0)) == 4 and int(order.get("farside", 0)) == 5 and int(order.get("home", 0)) == 6, "AREA_ORDER 含全部 6 个地点（%s）" % str(order))
	gs.set("farthest_area_order", 0); gs.set("farthest_area_name", "")
	gs.call("record_area_reached", "home", "家")
	_check(int(gs.get("farthest_area_order")) == 6 and str(gs.get("farthest_area_name")) == "家", "到达 home → 最远序号 6 / 家（原来会停在 2）")
	# 传世目标（2026-12-17 起恢复 §5.7 双条件语义）：走到 home 但 0 杀 → 不达标；
	# 补满 58 杀才达标；只到第 1 个地点即便 58 杀也不达标
	gs.call("begin_journey")
	gs.set("run_kills", 0)
	gs.call("record_area_reached", "home", "")
	_check(int(gs.get("journey_farthest_area_order")) == 6, "begin_journey 后走到 home → 本局最远序号 6")
	_check(not bool(gs.call("meets_legend_goal")), "本局走到第 6 地但 0 杀 → 不达标（「且」语义）")
	for i in 58:
		gs.call("add_journey_kill")
	_check(bool(gs.call("meets_legend_goal")), "本局走到第 6 地且累计 58 杀 → 传世目标为真")
	gs.set("journey_farthest_area_order", 1)
	_check(not bool(gs.call("meets_legend_goal")), "本局最远=1 且击杀=0 时目标为假（阈值没被放松）")
	# 不在旅程中：即便历史最远=6 也不算数
	gs.set("journey_active", false)
	gs.set("farthest_area_order", 6)
	gs.set("run_kills", 20)
	_check(not bool(gs.call("meets_legend_goal")), "journey_active=false 时历史最远/击杀都不满足目标")
	gs.set("journey_wins", wins0)
	gs.set("last_run_summary", {})
	gs.set("farthest_area_order", int(saved["fo"]))
	gs.set("farthest_area_name", str(saved["fa"]))
	gs.set("run_kills", int(saved["rk"]))
	gs.set("journey_active", false)
	gs.set("journey_farthest_area_order", 0)
	gs.set("journey_kills", 0)
	var ua: Array = gs.get("unlocked_areas")
	ua.clear()
	for a in (saved["ua"] as Array):
		ua.append(a)
	gs.set("current_area_name", str(saved["ca"]))
	print("\n[6] 路由与战斗接线")
	var rsrc := FileAccess.get_file_as_string("res://scripts/scene_router.gd")
	_check(rsrc.find("const ENDING_SCENE := \"res://scenes/ending.tscn\"") >= 0, "SceneRouter 定义 ENDING_SCENE")
	_check(rsrc.find("_change_scene(ENDING_SCENE)") >= 0 and rsrc.find("_change_scene(CAMP_SCENE)\n\t\t\treturn") < 0, "走完全程切到 ending（不再直接回 camp）")
	_check(rsrc.find("GameState.record_journey()") >= 0 and rsrc.find("GameState.note_journey_segment()") >= 0, "结束前记录归家与段数")
	_check(rsrc.find("func leave_ending_to_camp()") >= 0 and rsrc.find("func begin_journey()") < 0, "结局按 E 回营地：leave_ending_to_camp")
	_check(rsrc.find("GameState.begin_journey()") >= 0, "start_run 清零整局累计")
	var bsrc := FileAccess.get_file_as_string("res://scripts/battle.gd")
	_check(bsrc.find("GameState.add_journey_kill()") >= 0 and bsrc.find("GameState.add_journey_time(delta)") >= 0, "battle 记录整局击杀与用时")
	_check(bsrc.find("return \"归家\"") >= 0, "末段胜利结算「下一站」= 归家")
	var esrc := FileAccess.get_file_as_string("res://scripts/ending.gd")
	_check(esrc.find("SceneRouter.leave_ending_to_camp()") >= 0, "ending 确认后调用 leave_ending_to_camp")
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 归家结局验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
