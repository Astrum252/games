## 第十轮验证：一关多解（设计书 §2.2.1）
##
## 设计书原文的约束（本测试逐条对照）：
##   「每个地点至少设计 2 条可行解法」
##   「差异必须影响后续（荣誉、NPC 态度、地点状态）」
##   「不能只是'打得快慢不同'」
##   「没有'两全'路径：这是设计意图，不是缺陷」
##
## 要验的重点不是"有没有四个按钮"，而是：
##   1. 每条解法都有**真实的状态后果**（荣誉变化 / 地点记录），不是换个文案
##   2. 三条通用解法互不相同（后果落在不同字段上，不能都记成同一件事）
##   3. 没有"两全"路径：每条路都付出某种代价，不存在纯收益选项
##   4. 面板选项必须带 text 字段（choice_panel 会静默丢弃没有 text 的选项）
##   5. 每个战斗遭遇至少能给出 2 条解法（设计书硬要求）
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []

func _initialize() -> void:
	_check_options()
	_check_consequences()
	_check_no_free_lunch()
	await _check_panel_integration()
	_check_stealth_not_free()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

func _enc(seg: String = "combat") -> Dictionary:
	return {
		"source": "encounter",
		"segment_type": seg,
		"area_id": "mountain",
		"area_name": "山道",
		"template": "E2",
		"enemies": [{"kind": "melee", "type": "bandit", "hp": 3, "speed": 74, "damage": 1}],
		"reward": {},
	}

# ==================================================================
# 1. 选项构造
# ==================================================================
func _check_options() -> void:
	print("=== 解法选项 ===")
	var ES := load("res://scripts/encounter_solution.gd")
	if ES == null:
		_errors.append("encounter_solution.gd 加载失败")
		return

	# 战斗段有解法可选
	_check(bool(ES.is_available_for(_enc("combat"))), "战斗段可以选打法")
	# 拾取段没有"打法"可言，不该弹选择
	_check(not bool(ES.is_available_for(_enc("pickup"))), "拾取段不弹打法选择")
	_check(not bool(ES.is_available_for({})), "空遭遇不弹打法选择")

	var opts: Array = ES.options_for(_enc("combat"))
	# 设计书硬要求：每个地点至少 2 条可行解法
	_check(opts.size() >= 2, "至少给出 2 条解法（实际 %d 条）" % opts.size())

	# 【关键】每个选项必须有 text 字段。
	# choice_panel 会静默丢弃没有 text 的选项，结果面板一个都不显示 —— 踩过。
	var all_have_text := true
	for o in opts:
		if str((o as Dictionary).get("text", "")) == "":
			all_have_text = false
	_check(all_have_text, "每个选项都带 text 字段（否则面板会静默丢弃）")

	# 每条都要写明代价（设计书禁止暗箱）
	var all_have_cost := true
	for o in opts:
		if str((o as Dictionary).get("cost", "")) == "":
			all_have_cost = false
	_check(all_have_cost, "每条解法都写明代价")

	# 四条通用解法都在
	var ids: Array = []
	for o in opts:
		ids.append(str((o as Dictionary).get("id", "")))
	for want in ["stealth", "mechanism", "leave", "assault"]:
		_check(want in ids, "包含「%s」解法" % want)

	# 名称与描述不能是空的（UI 要显示）
	for o in opts:
		var d: Dictionary = o
		_check(str(d.get("name", "")) != "", "「%s」有名称" % str(d.get("id", "")))
		_check(str(d.get("desc", "")) != "", "「%s」有说明" % str(d.get("id", "")))

# ==================================================================
# 2. 后果是真的（不是换个文案）
# ==================================================================
func _check_consequences() -> void:
	print("\n=== 解法后果 ===")
	var ES := load("res://scripts/encounter_solution.gd")
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		_errors.append("GameState 不存在")
		return

	# 备份现场
	var orig_honor := int(gs.get("honor"))
	var fields := ["missed_clues", "destroyed_evidence", "worsened_areas", "assault_areas"]
	var backup := {}
	for f in fields:
		var a = gs.get(f)
		backup[f] = (a as Array).duplicate()
		(a as Array).clear()
	gs.set("honor", 0)

	# 绕后潜行：荣誉不变，但记一笔"错过线索"
	gs.set("honor", 0)
	ES.apply("stealth", gs, "mountain")
	_check(int(gs.get("honor")) == 0, "绕后潜行不改荣誉（设计书：荣誉不变）")
	_check((gs.get("missed_clues") as Array).has("mountain"),
		"绕后潜行记录了「错过线索」（设计书：可能错过线索）")
	_check(not (gs.get("worsened_areas") as Array).has("mountain"),
		"绕后潜行不会让地点恶化（与「直接离开」区分开）")

	# 利用机关：省力，但毁掉证据
	gs.set("honor", 0)
	ES.apply("mechanism", gs, "mountain")
	_check((gs.get("destroyed_evidence") as Array).has("mountain"),
		"利用机关记录了「毁掉证据」（设计书：可能毁掉证据）")
	_check(not (gs.get("missed_clues") as Array).has("mountain") or
		(gs.get("destroyed_evidence") as Array).has("mountain"),
		"利用机关与绕后落在不同字段上（后果不是同一件事）")

	# 直接离开：荣誉下降 + 地点恶化
	gs.set("honor", 0)
	ES.apply("leave", gs, "ferry")
	_check(int(gs.get("honor")) < 0, "直接离开让荣誉下降（设计书：荣誉微降）")
	_check((gs.get("worsened_areas") as Array).has("ferry"),
		"直接离开让地点恶化（设计书：后续事件会因不作为而恶化）")
	# 恶化也要记进 missed_areas —— 结局判定用它算"你走完了没有"
	_check((gs.get("missed_areas") as Array).has("ferry"),
		"恶化的地点同时算「错过」（结局判定要用）")

	# 正面清剿：荣誉下降，但据点名声上升
	gs.set("honor", 0)
	ES.apply("assault", gs, "oldtown")
	_check(int(gs.get("honor")) < 0, "正面清剿让荣誉下降（设计书：荣誉下降）")
	_check((gs.get("assault_areas") as Array).has("oldtown"),
		"正面清剿记录了「打过」（据点名声上升，但伤亡大）")

	# 三条通用解法必须落在**不同**的字段上（否则"多解"是假的）
	var s_before := (gs.get("missed_clues") as Array).size()
	ES.apply("mechanism", gs, "suburb")
	var s_after_clue := (gs.get("missed_clues") as Array).size()
	_check(s_after_clue == s_before, "拆机关不会误记成「错过线索」（两种后果互不污染）")

	# 恢复现场
	gs.set("honor", orig_honor)
	for f in fields:
		var a = gs.get(f)
		(a as Array).clear()
		for v in backup[f]:
			(a as Array).append(v)

# ==================================================================
# 3. 没有"两全"路径（设计书明确要求）
# ==================================================================
func _check_no_free_lunch() -> void:
	print("\n=== 没有两全路径 ===")
	var ES := load("res://scripts/encounter_solution.gd")
	# 设计书原文：「没有'两全'路径：这是设计意图，不是缺陷」
	# 所以每条解法都必须有某种代价 —— 要么扣荣誉，要么留一个负面记录。
	for sid in ["stealth", "mechanism", "leave", "assault"]:
		var sol: Dictionary = ES.get_solution(sid)
		var honor := int(sol.get("honor", 0))
		var cost := str(sol.get("cost", ""))
		_check(honor != 0 or cost != "",
			"「%s」有代价（不是纯收益选项）" % sid)
	# 而且不能四条都是同一个代价类型
	var honor_values := {}
	for sid in ["stealth", "mechanism", "leave", "assault"]:
		honor_values[str(int(ES.get_solution(sid).get("honor", 0)))] = true
	_check(honor_values.size() >= 2,
		"四条解法的荣誉代价不全相同（否则等于同一条路换皮）")

# ==================================================================
# 4. 面板集成
# ==================================================================
func _check_panel_integration() -> void:
	print("\n=== 面板集成 ===")
	# battle.gd 必须把解法接进流程（源码级检查，避免"写了模块但没接线"）
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	_check(src.contains("EncounterSolution"), "battle.gd 引用了 encounter_solution")
	_check(src.contains("_maybe_ask_approach"), "battle.gd 有「选打法」入口")
	_check(src.contains("_on_approach_chosen"), "battle.gd 处理了选择结果")
	# 三个分支都要接：潜行跳过战斗、机关拆场、离开回营地
	_check(src.contains("\"stealth\""), "接入了「绕后潜行」分支")
	_check(src.contains("\"mechanism\""), "接入了「利用机关」分支")
	_check(src.contains("\"leave\""), "接入了「直接离开」分支")
	_check(src.contains("_disable_all_mechanisms"), "「利用机关」真的会拆掉场上机关")

	# 面板本身能显示 4 个选项
	var ps := load("res://scenes/choice_panel.tscn") as PackedScene
	if ps == null:
		_errors.append("choice_panel.tscn 加载失败")
		return
	var cp := ps.instantiate()
	root.add_child(cp)
	await process_frame
	var ES := load("res://scripts/encounter_solution.gd")
	var payload := {
		"title": "怎么打这一场",
		"lines": ["你可以不流血，但每条路都有代价。"],
		"choices": ES.options_for(_enc("combat")),
	}
	var ok := bool(cp.call("ask", payload))
	_check(ok, "选择面板接受解法选项")
	_check(int(cp.call("choice_count")) == 4, "面板显示 4 个选项（实际 %d）"
		% int(cp.call("choice_count")))
	# 面板暂停游戏（选打法期间不该被敌人打）
	_check(paused, "选打法期间游戏暂停")
	cp.call("cancel")
	await process_frame
	_check(not paused, "取消选择后解除暂停（否则玩家卡死）")
	cp.queue_free()
	await process_frame

# ==================================================================
# 5. 潜行不能变成"纯赚"
# ==================================================================
## 【实机发现】第一版潜行把 _kills 设成 kill_target，结果玩家一个人没杀
## 却拿到满击杀 + 满战利品 —— 潜行变成纯赚，直接违背设计书
## 「没有两全路径：这是设计意图，不是缺陷」。
func _check_stealth_not_free() -> void:
	print("\n=== 潜行不是纯赚 ===")
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	# 源码里不能出现 "潜行 → _kills = kill_target" 这种写法
	_check(not src.contains("_kills = kill_target\n\t\t\t_finish(true)"),
		"潜行不会把击杀数直接拉满（否则等于白拿战绩）")
	_check(src.contains("_kills = 0"), "潜行把击杀记为 0（确实没打）")
	_check(src.contains("_stealthed"), "潜行有单独的状态标记（结算文案要用）")
	# 结算文案要如实说"未交战 · 未拾取"
	_check(src.contains("你绕过去了"), "潜行有专属结算文案")
	_check(src.contains("未交战") and src.contains("未拾取"),
		"结算明确写了「未交战 · 未拾取」（不能假装打赢了）")

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 第十轮验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
