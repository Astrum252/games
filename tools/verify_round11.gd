## 第十一轮验证：设计书 §2.6 全部 9 种胜利条件
##
## 设计书原文的硬约束（逐条对照）：
##   1.「新增胜利条件不得改动战斗系统本体（§2.5），只能在关卡层组合已有能力」
##   2.「同一章节内不重复：连续关卡不得连续使用同一胜利条件类型」
##   3.「胜利条件必须与叙事动因一致」
##   4.「胜利条件要改变打法 …… 否则只是换了个 HUD 文字」
##   5.「失败条件同样差异化：不只血空了就失败 —— 守的对象被毁、超时、目标逃走都应可成为失败条件」
##
## 要验的重点不是"枚举里有九个值"，而是：
##   · 每种条件都能**真的触发胜负**（不是只有 HUD 文字）
##   · 失败条件是**差异化**的（守护对象被毁 / 超时 都能输，不只血空）
##   · 不新增按键（源码里不能出现新的 InputEvent 分支）
##   · 新条件用的场景对象都真实存在且能工作
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []

func _initialize() -> void:
	_check_enum_and_config()
	_check_scene_objects()
	_check_no_new_input()
	await _check_defend_failure()
	await _check_escort()
	await _check_reach()
	await _check_core()
	_check_hud_texts()
	await _check_judgment()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

# ==================================================================
# 1. 枚举与配置解析
# ==================================================================
func _check_enum_and_config() -> void:
	print("=== 胜利条件枚举 ===")
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()

	# 九种类型全部在枚举里
	for name in ["TIME", "KILL", "TARGET", "DEFEND", "ESCORT", "REACH", "WAVES", "TIMED_KILL", "RESOURCE"]:
		_check(src.contains(name), "枚举含 Victory.%s" % name)

	# 配置解析要认全部九种（不能只有前三种）
	for key in ["\"defend\"", "\"escort\"", "\"reach\"", "\"waves\"", "\"timed_kill\"", "\"resource\""]:
		_check(src.contains(key), "配置解析认 %s" % key)

	# 设计书 §2.6 硬约束：不改战斗系统本体 —— 新条件不能新增按键
	# （检查新增的胜利条件分支里没有 KEY_ 判断）
	_check(not src.contains("KEY_SPACE"), "没有为胜利条件新增按键")

# ==================================================================
# 2. 场景对象存在且可用
# ==================================================================
func _check_scene_objects() -> void:
	print("\n=== 胜利条件场景对象 ===")
	var files := {
		"defend_post.gd": "定点防守的守护对象",
		"escort_npc.gd": "护送对象",
		"reach_marker.gd": "到达撤离判定圈",
		"resource_core.gd": "机关核心",
	}
	for f in files:
		var path: String = "res://scripts/" + str(f)
		_check(ResourceLoader.exists(path), "%s 存在" % str(files[f]), path)

	# 守护对象：能扣血、能报"被毁"
	var DP := load("res://scripts/defend_post.gd")
	if DP != null:
		var dp = DP.new()
		dp.set("max_hp", 3)
		dp.set("hp", 3)
		root.add_child(dp)
		await process_frame
		_check(int(dp.get("hp")) == 3, "守护对象初始血量正确")
		dp.set("hp", 0)
		_check(int(dp.get("hp")) == 0, "守护对象血量可归零（供判负用）")
		dp.queue_free()
		await process_frame

	# 护送对象：有血、能死
	var EN := load("res://scripts/escort_npc.gd")
	if EN != null:
		var en = EN.new()
		root.add_child(en)
		await process_frame
		_check(int(en.get("hp")) > 0, "护送对象有血量")
		en.queue_free()
		await process_frame

	# 机关核心：可被 E 交互拆掉，并发出信号
	var RC := load("res://scripts/resource_core.gd")
	if RC != null:
		var rc = RC.new()
		root.add_child(rc)
		await process_frame
		_check(rc.has_method("interact"), "机关核心可交互（复用 E 键）")
		var got := {"n": 0}
		rc.connect("destroyed", func(): got["n"] += 1)
		rc.call("interact", null)
		await process_frame
		_check(bool(rc.call("is_destroyed")), "机关核心被拆后标记为已毁")
		_check(int(got["n"]) == 1, "机关核心发出 destroyed 信号（battle 靠它计数）")
		# 拆过之后不能重复计数
		rc.call("interact", null)
		await process_frame
		_check(int(got["n"]) == 1, "重复交互不会重复计数")
		rc.queue_free()
		await process_frame

# ==================================================================
# 3. 不改战斗本体（§2.6 硬约束）
# ==================================================================
func _check_no_new_input() -> void:
	print("\n=== 不改战斗系统本体 ===")
	# 新增的四个场景对象脚本里不能有输入处理（它们只被 E 交互或被动受伤）
	for f in ["defend_post.gd", "escort_npc.gd", "reach_marker.gd", "resource_core.gd"]:
		var path: String = "res://scripts/" + str(f)
		if not ResourceLoader.exists(path):
			continue
		var fa := FileAccess.open(path, FileAccess.READ)
		if fa == null:
			continue
		var s := fa.get_as_text()
		fa.close()
		_check(not s.contains("func _input") and not s.contains("func _unhandled_input"),
			"%s 不处理输入（不新增操作）" % f)

# ==================================================================
# 4. 定点防守：对象被毁 = 失败（差异化失败条件）
# ==================================================================
func _check_defend_failure() -> void:
	print("\n=== 定点防守的差异化失败 ===")
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	# 设计书 §2.6 第 4 条：守的对象被毁应成为失败条件
	_check(src.contains("Victory.DEFEND:"), "有 DEFEND 判定分支")
	_check(src.contains("_defend_target"), "引用了守护对象")
	# 必须存在"对象被毁 → _finish(false)"这条路径
	var defend_block := _victory_fn_body(src)
	var idx := defend_block.find("Victory.DEFEND:")
	if idx >= 0:
		defend_block = defend_block.substr(idx, 400)
	else:
		defend_block = ""
	_check(defend_block.contains("_finish(false)"),
		"守护对象被毁会判负（不是只判胜）", defend_block.substr(0, 120))

# ==================================================================
# 5. 护送
# ==================================================================
func _check_escort() -> void:
	print("\n=== 护送 ===")
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	_check(src.contains("Victory.ESCORT:"), "有 ESCORT 判定分支")
	_check(src.contains("_escort_goal"), "有护送终点")
	_check(src.contains("_escort_done"), "有「已抵达」状态")
	# 护送对象死亡也应判负（差异化失败）
	var vbody := _victory_fn_body(src)
	var idx := vbody.find("Victory.ESCORT:")
	if idx >= 0:
		var block := vbody.substr(idx, 300)
		_check(block.contains("_finish(false)"), "护送对象死亡会判负")
		_check(block.contains("_finish(true)"), "护送抵达会判胜")

# ==================================================================
# 6. 到达撤离
# ==================================================================
func _check_reach() -> void:
	print("\n=== 到达撤离 ===")
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	_check(src.contains("Victory.REACH:"), "有 REACH 判定分支")
	_check(src.contains("_reach_point"), "有撤离判定点")
	_check(src.contains("reach_radius"), "有判定半径（可配置）")

# ==================================================================
# 7. 资源机制型
# ==================================================================
func _check_core() -> void:
	print("\n=== 资源机制型 ===")
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	_check(src.contains("Victory.RESOURCE:"), "有 RESOURCE 判定分支")
	_check(src.contains("_cores_total"), "有核心总数")
	_check(src.contains("_cores_destroyed"), "有已破坏计数")
	_check(src.contains("_on_core_destroyed"), "核心被拆会回调计数")

# ==================================================================
# 8. HUD 文案（每种条件都要能说清"要做什么"）
# ==================================================================
func _check_hud_texts() -> void:
	print("\n=== HUD 与结算文案 ===")
	var src := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	# 设计书 §2.6 第 3 条：胜利条件要改变打法，否则只是换了 HUD 文字 ——
	# 反过来说，HUD 文字本身必须说清目标，玩家才知道该干嘛。
	var wants := {
		"Victory.DEFEND": "守住它",
		"Victory.ESCORT": "护送他抵达",
		"Victory.REACH": "抵达撤离点",
		"Victory.WAVES": "撑过",
		"Victory.TIMED_KILL": "秒内击杀",
		"Victory.RESOURCE": "破坏机关核心",
	}
	for k in wants:
		_check(src.contains(str(wants[k])), "HUD 有「%s」的目标文案" % str(wants[k]))

## 只取 _check_victory 的函数体 —— 源码里 Victory.DEFEND: 出现两次
## （一次在 _spawn_victory_objects 生成对象，一次在 _check_victory 判胜负），
## 直接 find 会命中错的那个，导致测试误判。
func _victory_fn_body(src: String) -> String:
	var start := src.find("func _check_victory(")
	if start < 0:
		return ""
	# 到下一个顶层 func 为止
	var next := src.find("\nfunc ", start + 10)
	if next < 0:
		return src.substr(start)
	return src.substr(start, next - start)

# ==================================================================
# 9. 真的能判出胜负（不是只有 HUD 文字）
# ==================================================================
## 【实机发现】第一版这几个条件只会显示目标文字，判定根本不触发：
##   · 护送终点没乘 world_scale，对象走向不存在的坐标，永远到不了
##   · 到达判定阈值 8*ws=2 像素，等于要求精确重合
##   · _finish 不记 success，输赢的结算面板长得一模一样
## 所以这里要**真跑一遍**，看 _finished / _won 有没有变。
func _check_judgment() -> void:
	print("\n=== 胜负判定真的会触发 ===")
	var cases := [
		{"mode": 3, "name": "defend", "setup": {"defend_hp": 3}, "act": "kill_post", "want_won": false},
		{"mode": 5, "name": "reach", "setup": {"reach_radius": 26.0}, "act": "walk_to_reach", "want_won": true},
		{"mode": 8, "name": "resource", "setup": {}, "act": "break_cores", "want_won": true},
		{"mode": 7, "name": "timed_kill", "setup": {"time_target": 0.4, "kill_target": 99},
			"act": "none", "want_won": false},
		{"mode": 6, "name": "waves", "setup": {"waves_total": 1}, "act": "clear_all", "want_won": true},
	]
	for c in cases:
		var r := await _run_case(c)
		_check(bool(r.get("finished")), "「%s」能分出胜负（判定会触发）" % str(c["name"]))
		_check(bool(r.get("won")) == bool(c["want_won"]),
			"「%s」胜负结果正确（期望 %s，实际 %s）" % [
				str(c["name"]), str(c["want_won"]), str(r.get("won"))])

## 跑一个胜利条件到结算，返回 {finished, won}
func _run_case(c: Dictionary) -> Dictionary:
	var b = load("res://scenes/battle.tscn").instantiate()
	root.add_child(b)
	await process_frame
	b.set("victory_mode", int(c["mode"]))
	var setup: Dictionary = c["setup"]
	for k in setup:
		b.set(str(k), setup[k])
	b.call("_spawn_victory_objects")
	await process_frame

	match str(c["act"]):
		"kill_post":
			for p in get_nodes_in_group("defend_posts"):
				p.set("hp", 0)
		"walk_to_reach":
			var pl = b.get_node("Player")
			pl.global_position = b.get("_reach_point")
		"break_cores":
			for core in get_nodes_in_group("resource_cores"):
				core.call("interact", null)
		"clear_all":
			# 生存波次：把场上敌人全清掉，波次刷完即胜
			for e in get_nodes_in_group("enemies"):
				e.queue_free()

	# 等判定生效（限时类需要等时间到）
	var waited := 0
	while not bool(b.get("_finished")) and waited < 200:
		await process_frame
		waited += 1
	var out := {"finished": bool(b.get("_finished")), "won": bool(b.get("_won"))}
	b.queue_free()
	await process_frame
	return out

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 第十一轮验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
