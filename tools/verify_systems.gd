## 职业 / 时效地点 / 结局 验证（美术第七轮新增）
##
## 这三套系统在设计书里都是核心（§2.4.1 / §2.2.2 / §1.7），但此前代码里
## 一行都没有。要验的不只是"数据能读"，而是"设计约束真的被遵守"：
##
## 职业：
##   · 首版恰好 4 个（设计书明确要求，不能做成 6 个）
##   · 每个职业四要素齐备（出身/专长/立场/羁绊）
##   · 职业不可中途更换（只是数据约束，这里验存在性）
##
## 时效地点：
##   · 必须提前有征兆（warning 非空）—— 设计书禁止"毫无预告地关掉"
##   · 失效不是删除而是变废墟（ruined_desc 非空，仍可进入）
##   · 错过判定：前置完成 + 没去过 = 失效
##
## 结局：
##   · 最好结局是硬条件，**荣誉不作为门槛**（设计书明确禁止，否则变刷荣誉）
##   · 荣誉只作隐藏结局条件
##   · explain() 必须能用白话说出"还差什么"（禁止暗箱）
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []

func _initialize() -> void:
	_check_profession()
	_check_timed()
	_check_ending()
	await _check_picker()
	await _check_ending_panel()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

# ==================================================================
# 1. 职业
# ==================================================================
func _check_profession() -> void:
	print("=== 职业与出身 ===")
	var P := load("res://scripts/profession.gd")
	if P == null:
		_errors.append("profession.gd 加载失败")
		return
	var pr = P.new()
	var n := int(pr.call("load_data"))
	_check(n == 4, "首版恰好 4 个职业（实际 %d，设计书 §2.4.1 规模控制）" % n)
	var problems: Array = pr.call("validate")
	_check(problems.is_empty(), "每个职业四要素齐备（出身/专长/立场/羁绊）",
		", ".join(problems) if not problems.is_empty() else "")

	var ids := ["nightwatch", "scavenger", "medic", "chronicler"]
	for id in ids:
		_check(bool(pr.call("exists", id)), "职业 %s 存在" % id)
		_check(str(pr.call("display_name", id)) != "", "职业 %s 有中文名" % id)
		var lines: Array = pr.call("opening_lines", id)
		_check(lines.size() >= 2, "职业 %s 有开局文本（%d 行）" % [id, lines.size()])
		var items: Dictionary = pr.call("start_items", id)
		_check(not items.is_empty(), "职业 %s 有初始道具" % id)

	# 专属解法必须唯一（只有对应职业能用）
	_check(bool(pr.call("unique_solution", "nightwatch", "intimidate")),
		"守夜人能用旧身份喝止敌人")
	_check(not bool(pr.call("unique_solution", "medic", "intimidate")),
		"医者不能喝止（专属解法不通用）")
	_check(bool(pr.call("unique_solution", "scavenger", "shortcut")),
		"拾荒者能拆机关走捷径")
	_check(bool(pr.call("unique_solution", "medic", "recruit")),
		"医者能救治倒地者变盟友")
	_check(bool(pr.call("unique_solution", "chronicler", "weakness")),
		"铭记者能看破弱点")

	# 职业专属对话选项过滤
	var opt_medic := {"text": "我是医者", "require_profession": "medic"}
	_check(bool(pr.call("can_take_option", "medic", opt_medic)),
		"医者能看到医者专属选项")
	_check(not bool(pr.call("can_take_option", "scavenger", opt_medic)),
		"拾荒者看不到医者专属选项")
	_check(bool(pr.call("can_take_option", "scavenger", {"text": "普通选项"})),
		"无职业限制的选项对所有人生效")
	print("  4 个职业：%s" % ", ".join(ids.map(func(i): return str(pr.call("display_name", i)))))

# ==================================================================
# 2. 时效地点
# ==================================================================
func _check_timed() -> void:
	print("\n=== 时效地点 ===")
	var T := load("res://scripts/timed_area.gd")
	if T == null:
		_errors.append("timed_area.gd 加载失败")
		return
	var t = T.new()
	var n := int(t.call("load_data"))
	_check(n >= 6, "地点表加载成功（%d 个）" % n)

	var timed_ids: Array = []
	for a in (t.call("all") as Array):
		var id := str((a as Dictionary).get("id", ""))
		if bool(t.call("is_timed", id)):
			timed_ids.append(id)
	_check(timed_ids.size() >= 2,
		"至少有 2 个时效地点（实际 %d，设计书要求 2-3 个）" % timed_ids.size())

	# 设计书硬规则：失效前必须有征兆
	for id in timed_ids:
		var w := str(t.call("warning", id))
		_check(w.strip_edges() != "", "%s 有失效前的征兆文案（不能毫无预告地关掉）" % id)
		var rd := str(t.call("ruined_desc", id))
		_check(rd.strip_edges() != "", "%s 失效后有废墟描述（失效不是删除，仍可进入）" % id)
		var after := str(t.call("expires_after", id))
		_check(after != "", "%s 有明确的失效触发条件" % id)

	# 错过判定
	var mountain := "mountain"
	var after_m := str(t.call("expires_after", mountain))
	# 前置未完成 → 不失效
	_check(not bool(t.call("is_ruined", mountain, [], [])),
		"前置地点没完成时不失效（玩家还有机会）")
	# 前置完成 + 没去过 → 失效
	_check(bool(t.call("is_ruined", mountain, [after_m], [])),
		"前置完成后没去过 → 失效")
	# 前置完成 + 去过 → 不失效
	_check(not bool(t.call("is_ruined", mountain, [after_m], [mountain])),
		"去过的地方不会失效（已经拿到的东西不会失去）")

	# 征兆列表：失效**之前**能提前看到。
	# 【第八轮修正】原来这条断言用的是「前置已完成」的输入，而那时已经失效了，
	# 真正该给征兆的是「前置正在进行中」—— 旧断言等于把这个 bug 固化了。
	var warns_now: Array = t.call("pending_warnings", [after_m], [], after_m)
	_check(warns_now.is_empty(), "前置已完成时不再给「即将失效」征兆（已经来不及了，给废墟）")
	var warns_before: Array = t.call("pending_warnings", [], [], after_m)
	_check(not warns_before.is_empty(), "失效前能拿到征兆提示（玩家有时间权衡）")
	# 两个状态必须互斥，不能同一时刻既预告又已废墟
	var ids_now: Array = []
	for w in warns_now:
		ids_now.append(str((w as Dictionary).get("area_id", "")))
	_check(not (mountain in ids_now), "即将失效与已失效不会同时出现在山道上")

	# 错过数量
	_check(int(t.call("missed_count", [after_m], [])) >= 1, "能统计错过的地方数量")
	print("  时效地点：%s" % ", ".join(timed_ids))

# ==================================================================
# 3. 结局
# ==================================================================
func _check_ending() -> void:
	print("\n=== 结局 ===")
	var E := load("res://scripts/ending.gd")
	if E == null:
		_errors.append("ending.gd 加载失败")
		return
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		_errors.append("GameState 不存在")
		return
	# 保存并恢复现场
	var orig_honor := int(gs.get("honor"))
	var orig_flags: Dictionary = (gs.get("ending_flags") as Dictionary).duplicate(true)
	var orig_cleared: Array = (gs.get("cleared_levels") as Array).duplicate()

	var e = E.new(gs)
	var all_areas := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
	# 注意：cleared_levels 是 Array[String] 强类型，gs.set() 传普通 Array 会被静默拒绝，
	# 所以必须原地 clear + append 操作同一个数组对象。

	# 没走完 → 坏结局
	_set_cleared(gs, [])
	gs.set("ending_flags", {})
	gs.set("honor", 0)
	_check(str(e.call("evaluate", false)) == "bad", "主线没走完 → 坏结局")

	# 走完但没救林 → 普通结局
	_set_cleared(gs, all_areas)
	_check(str(e.call("evaluate", true)) == "normal", "走完全程但没救林 → 普通结局")

	# 走完 + 救林 → 最好结局
	gs.set("ending_flags", {"lin_rescued": true})
	_check(str(e.call("evaluate", true)) == "best", "救下林 + 走完 → 最好结局")

	# 【关键设计约束】荣誉不能影响最好结局（设计书禁止刷荣誉）
	gs.set("honor", -100)
	_check(str(e.call("evaluate", true)) == "best",
		"低荣誉不影响最好结局（设计书 §1.7：荣誉不作为门槛）")
	gs.set("honor", 100)
	_check(str(e.call("evaluate", true)) == "best",
		"高荣誉也不会额外给最好结局（同样不是门槛）")

	# 隐藏结局：高荣誉 + 走完，且没达成最好结局（荣誉只在这里起作用）
	gs.set("ending_flags", {})
	gs.set("honor", 80)
	_check(str(e.call("evaluate", true)) == "hidden",
		"高荣誉 + 走完 + 没救林 → 隐藏结局（荣誉只在这里起作用）")
	# 最好结局优先于隐藏：救下林时即使荣誉很高也是最好结局，
	# 否则会出现"救了她反而拿不到最好结局"的荒谬结果
	gs.set("ending_flags", {"lin_rescued": true})
	gs.set("honor", 100)
	_check(str(e.call("evaluate", true)) == "best",
		"救下林时高荣誉不抢走最好结局（最好结局优先）")
	gs.set("ending_flags", {})
	gs.set("honor", 10)
	_check(str(e.call("evaluate", true)) == "normal",
		"荣誉不够时不给隐藏结局")

	# explain 必须能说出"还差什么"（禁止暗箱）
	gs.set("ending_flags", {})
	_set_cleared(gs, ["suburb", "oldtown"])
	var hints: Array = e.call("explain")
	_check(not hints.is_empty(), "explain() 能列出未达成的最好结局条件")
	var joined := " ".join(hints.map(func(h): return str(h)))
	_check(joined.contains("林"), "explain 提示「还没救下林」", joined)
	_check(joined.contains("地点"), "explain 提示还剩几个地点", joined)
	# 条件满足后 explain 应为空
	gs.set("ending_flags", {"lin_rescued": true})
	_set_cleared(gs, all_areas)
	_check((e.call("explain") as Array).is_empty(), "条件全满足后 explain 为空")

	# 四种结局都有名字和描述
	for id in ["best", "normal", "bad", "hidden"]:
		_check(str(e.call("ending_name", id)) != "未知", "结局 %s 有中文名" % id)
		_check(str(e.call("ending_desc", id)) != "", "结局 %s 有描述" % id)

	# 恢复现场
	gs.set("honor", orig_honor)
	gs.set("ending_flags", orig_flags)
	_set_cleared(gs, orig_cleared)

## 原地改写 cleared_levels（Array[String] 强类型，不能整体 set）
func _set_cleared(gs: Node, ids: Array) -> void:
	var arr: Array = gs.get("cleared_levels")
	arr.clear()
	for i in ids:
		arr.append(str(i))

# ==================================================================
# 4. 职业选择面板（玩家真正能选到）
# ==================================================================
func _check_picker() -> void:
	print("\n=== 职业选择面板 ===")
	var path := "res://scripts/profession_picker.gd"
	if not ResourceLoader.exists(path):
		_errors.append("profession_picker.gd 不存在")
		return
	var Picker := load(path)
	if Picker == null:
		_errors.append("profession_picker.gd 加载失败")
		return
	var pk = Picker.new()
	root.add_child(pk)
	await process_frame
	pk.call("open")
	await process_frame
	_check(bool(pk.call("is_open")), "面板能打开")
	_check(int(pk.call("count")) == 4, "面板列出 4 个职业（实际 %d）" % int(pk.call("count")))
	_check(str(pk.call("selected_id")) == "nightwatch", "初始选中第一个职业")
	pk.set("_sel", 2)
	pk.call("_refresh")
	_check(str(pk.call("selected_id")) == "medic", "能切换选中职业")
	# 右侧档案必须显示四要素（设计书要求每个职业齐备）
	var detail := pk.get_node_or_null("Card/Detail") as Label
	_check(detail != null, "有职业档案区")
	if detail != null:
		var txt := detail.text
		for key in ["出身", "专长", "立场", "羁绊"]:
			_check(txt.contains(key), "档案包含「%s」" % key)
	# 独有解法单独一个标签（它会换行成两行，塞进档案区会顶出卡片 ——
	# 实机截图确认过的 bug，所以第八轮把它拆出来了）
	var uniq := pk.get_node_or_null("Card/Unique") as Label
	_check(uniq != null, "有独立的「独有解法」标签")
	if uniq != null:
		_check(uniq.text.contains("独有解法"), "独有解法标签含标题", uniq.text)
		_check(uniq.text.length() > 6, "独有解法有具体内容（不能只写标题）", uniq.text)
	# 二次确认：第一次按 E 只是进入确认态，不能直接选掉
	pk.set("_confirming", false)
	pk.set("_sel", 0)
	pk.call("_refresh")
	var picked := {"id": ""}
	pk.connect("picked", func(id: String): picked["id"] = id)
	# 模拟第一次按 E
	pk.call("_unhandled_input", _key_event(KEY_E))
	_check(bool(pk.get("_confirming")), "第一次按 E 只进入确认态（防误点）")
	_check(str(picked["id"]) == "", "确认态下还没真正选定")
	# 第二次按 E 才真的选
	pk.call("_unhandled_input", _key_event(KEY_E))
	_check(str(picked["id"]) == "nightwatch", "第二次按 E 才真正选定职业")
	pk.queue_free()
	await process_frame

# ==================================================================
# 5. 结局面板
# ==================================================================
func _check_ending_panel() -> void:
	print("\n=== 结局面板 ===")
	var path := "res://scripts/ending_panel.gd"
	if not ResourceLoader.exists(path):
		_errors.append("ending_panel.gd 不存在")
		return
	var EP := load(path)
	var ep = EP.new()
	root.add_child(ep)
	await process_frame
	_check(not bool(ep.call("is_open")), "初始为关闭")
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		_errors.append("GameState 不存在")
		return
	# 保存现场
	var orig_honor := int(gs.get("honor"))
	var orig_flags: Dictionary = (gs.get("ending_flags") as Dictionary).duplicate(true)
	var orig_cleared: Array = (gs.get("cleared_levels") as Array).duplicate()

	# 普通结局：走完但没救林
	_set_cleared(gs, ["suburb", "oldtown", "mountain", "ferry", "farside", "home"])
	gs.set("ending_flags", {})
	gs.set("honor", 0)
	ep.call("show_ending", true)
	await process_frame
	_check(bool(ep.call("is_open")), "show_ending 后打开")
	_check(str(ep.call("ending_id")) == "normal", "正确判定为普通结局")
	_check(paused, "结局面板暂停游戏")
	var title := ep.get_node_or_null("Panel/Title") as Label
	_check(title != null and title.text != "", "有结局标题")
	# 非最好结局必须显示「还差什么」（设计书禁止暗箱）
	var gap := ep.get_node_or_null("Panel/Gap") as Label
	_check(gap != null and gap.visible and gap.text.contains("林"),
		"非最好结局显示「还差什么」并点明没救下林",
		gap.text if gap != null else "无节点")
	# 荣誉只作注脚，不作门槛
	var body := ep.get_node_or_null("Panel/Body") as Label
	_check(body != null and body.text.contains("世界看你"),
		"面板把荣誉作为「世界怎么看你」的注脚展示")

	# 最好结局：救下林
	gs.set("ending_flags", {"lin_rescued": true})
	ep.call("dismiss")
	ep.call("show_ending", true)
	await process_frame
	_check(str(ep.call("ending_id")) == "best", "救下林后判定为最好结局")
	_check(str((ep.get_node("Panel/Title") as Label).text) == "余烬重燃", "最好结局标题正确")

	# 坏结局：没走完
	ep.call("dismiss")
	ep.call("show_ending", false)
	await process_frame
	_check(str(ep.call("ending_id")) == "bad", "没走完判定为坏结局")

	# dismiss 必须解除暂停
	ep.call("dismiss")
	_check(not bool(ep.call("is_open")), "dismiss 关闭面板")
	_check(not paused, "dismiss 解除暂停（否则玩家卡死）")

	# 恢复现场
	gs.set("honor", orig_honor)
	gs.set("ending_flags", orig_flags)
	_set_cleared(gs, orig_cleared)
	if paused:
		paused = false
	ep.queue_free()
	await process_frame

func _key_event(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 职业/时效/结局验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
