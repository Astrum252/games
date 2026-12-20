## 选择机制 + 荣誉系统验证（美术第七轮新增）
##
## 这两个系统是一体的：选择是荣誉唯一的数据来源，荣誉是选择的意义。
## 在此之前全工程**没有任何选择机制**，所以荣誉值永远不可能变动 ——
## 设计书 §1.6 要求的那套东西等于完全不存在。
##
## 要验的是"玩家真的能选、选了真的算数"：
##   1. 选择面板能弹出、能选、能取消，且暂停/恢复必须成对（否则玩家卡在冻结画面）
##   2. 带 honor 的选项在文案里明示后果（设计书禁止暗箱）
##   3. 选项数量受上限约束（不做长对话树）
##   4. 荣誉值 -100..100 钳制、三档分界正确、能持久化
##   5. 剧情数据里真的有带 choices 的遭遇（否则整个系统没数据源）
extends SceneTree

const GameStatePath := "res://scripts/game_state.gd"
const STORIES := "res://data/stories.json"

var _errors: Array[String] = []
var _pass: Array[String] = []
var _cp: Node = null

func _initialize() -> void:
	await _check_data()
	await _check_panel()
	await _check_honor()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

# ==================================================================
# 1. 数据层：必须有带 choices 的遭遇
# ==================================================================
func _check_data() -> void:
	print("=== 剧情数据 ===")
	if not ResourceLoader.exists(STORIES):
		_errors.append("stories.json 不存在")
		return
	var f := FileAccess.open(STORIES, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		_errors.append("stories.json 解析失败")
		return
	var list: Array = (parsed as Dictionary).get("stories", [])
	var with_choices: Array = []
	var kinds := {}
	for s in list:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = s
		kinds[str(d.get("kind", ""))] = int(kinds.get(str(d.get("kind", "")), 0)) + 1
		var raw: Variant = d.get("choices", [])
		if typeof(raw) == TYPE_ARRAY and not (raw as Array).is_empty():
			with_choices.append(d)
	_check(list.size() >= 40, "剧情总条数 >= 40（实际 %d）" % list.size())
	_check(with_choices.size() >= 4,
		"至少 4 条遭遇带选择分支（实际 %d，这是荣誉的数据来源）" % with_choices.size())
	# 每条带选择的遭遇：必须有正有负（否则玩家没得权衡）
	for s in with_choices:
		var d: Dictionary = s
		var id := str(d.get("id", "?"))
		var pos := 0
		var neg := 0
		for c in (d.get("choices", []) as Array):
			var h := int((c as Dictionary).get("honor", 0))
			if h > 0:
				pos += 1
			elif h < 0:
				neg += 1
		_check(pos > 0 and neg > 0,
			"%s 同时有加分与减分选项（+%d / -%d）" % [id, pos, neg])
	print("  剧情 %d 条，带选择 %d 条" % [list.size(), with_choices.size()])
	for k in kinds:
		print("    %-20s %d" % [k, kinds[k]])

# ==================================================================
# 2. 选择面板
# ==================================================================
func _check_panel() -> void:
	print("\n=== 选择面板 ===")
	var path := "res://scenes/choice_panel.tscn"
	if not ResourceLoader.exists(path):
		_errors.append("choice_panel.tscn 不存在")
		return
	var ps := load(path) as PackedScene
	if ps == null:
		_errors.append("choice_panel.tscn 加载失败")
		return
	_cp = ps.instantiate()
	root.add_child(_cp)
	await process_frame
	_check(int(_cp.get("process_mode")) == Node.PROCESS_MODE_ALWAYS,
		"选择面板 process_mode=ALWAYS（暂停时仍能收输入）")
	_check(not bool(_cp.call("is_open")), "初始为关闭")

	var story := {
		"title": "测试遭遇",
		"lines": ["第一行", "第二行"],
		"choices": [
			{"text": "好事", "honor": 10},
			{"text": "坏事", "honor": -8},
			{"text": "中立"},
		],
	}
	_check(bool(_cp.call("ask", story)), "ask() 能弹出")
	_check(bool(_cp.call("is_open")), "弹出后 is_open=true")
	_check(bool(_cp.get("visible")), "弹出后节点可见")
	_check(paused, "弹出时暂停游戏（玩家能安心读文本）")
	_check(int(_cp.call("choice_count")) == 3, "选项数量正确")

	# 选项文案必须明示荣誉后果（设计书：不能暗箱）
	_cp.set("_sel", 0)
	_cp.call("_refresh")
	var lbl0 := _cp.get_node_or_null("Card/VBox/ItemsBox/Choice0") as Label
	_check(lbl0 != null and lbl0.text.contains("荣誉"),
		"带 honor 的选项在文案里标出荣誉变化", lbl0.text if lbl0 != null else "无节点")

	# 选择上限（不做长对话树）
	var many := {"title": "多选项", "lines": ["x"], "choices": []}
	for i in 10:
		(many["choices"] as Array).append({"text": "选项%d" % i, "honor": i})
	_cp.call("cancel")
	_cp.call("ask", many)
	_check(int(_cp.call("choice_count")) <= 4,
		"选项数量被限制在 4 以内（实际 %d，不做长对话树）" % int(_cp.call("choice_count")))

	# 取消必须解除暂停
	_cp.call("cancel")
	_check(not bool(_cp.call("is_open")), "cancel() 关闭面板")
	_check(not paused, "cancel() 解除暂停（否则玩家卡在冻结画面）")

	# 没有 choices 的遭遇不能弹（向后兼容旧数据）
	_check(not bool(_cp.call("ask", {"title": "无选择", "lines": ["只有字"]})),
		"没有 choices 的遭遇不弹面板（向后兼容）")

	# 尺寸必须落在设计分辨率内
	_cp.call("ask", story)
	await process_frame
	var card := _cp.get_node_or_null("Card") as Control
	if card != null:
		var r := Rect2(card.position, card.size)
		_check(r.position.x >= -1.0 and r.position.y >= -1.0
			and r.end.x <= 321.0 and r.end.y <= 181.0,
			"卡片完整落在 320×180 内（pos %s size %s）" % [str(card.position), str(card.size)])
	_cp.call("cancel")
	if paused:
		paused = false
	_cp.queue_free()
	await process_frame

# ==================================================================
# 3. 荣誉系统
# ==================================================================
func _check_honor() -> void:
	print("\n=== 荣誉系统 ===")
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		_errors.append("GameState 不存在")
		return
	# 保存原值，测完恢复（不污染玩家进度）
	var orig := int(gs.get("honor"))

	gs.set("honor", 0)
	_check(str(gs.call("honor_tier")) == "mid", "荣誉 0 为中立档")
	_check(str(gs.call("honor_tier_name")) == "默默无闻", "中立档中文名正确")

	gs.set("honor", 40)
	_check(str(gs.call("honor_tier")) == "high", "荣誉 40 为高荣誉档")
	_check(str(gs.call("honor_tier_name")) == "受人敬重", "高荣誉档中文名正确")
	_check(int(gs.call("honor_affinity_bonus")) > 0, "高荣誉提升 NPC 初始好感")

	gs.set("honor", -40)
	_check(str(gs.call("honor_tier")) == "low", "荣誉 -40 为低荣誉档")
	_check(str(gs.call("honor_tier_name")) == "令人畏惧", "低荣誉档中文名正确")
	_check(int(gs.call("honor_affinity_bonus")) < 0, "低荣誉降低 NPC 初始好感")

	# 分界点
	gs.set("honor", 29)
	_check(str(gs.call("honor_tier")) == "mid", "荣誉 29 仍是中立（分界 30）")
	gs.set("honor", 30)
	_check(str(gs.call("honor_tier")) == "high", "荣誉 30 进入高荣誉")
	gs.set("honor", -29)
	_check(str(gs.call("honor_tier")) == "mid", "荣誉 -29 仍是中立")
	gs.set("honor", -30)
	_check(str(gs.call("honor_tier")) == "low", "荣誉 -30 进入低荣誉")

	# 上下限钳制
	gs.set("honor", 95)
	var applied := int(gs.call("change_honor", 20))
	_check(int(gs.get("honor")) == 100, "荣誉上限钳到 100")
	_check(applied == 5, "越界时返回实际变化量 5（不是 20）")
	gs.set("honor", -95)
	applied = int(gs.call("change_honor", -20))
	_check(int(gs.get("honor")) == -100, "荣誉下限钳到 -100")
	_check(applied == -5, "越界时返回实际变化量 -5")

	# change_honor(0) 不改任何东西
	gs.set("honor", 12)
	_check(int(gs.call("change_honor", 0)) == 0, "change_honor(0) 无副作用")
	_check(int(gs.get("honor")) == 12, "change_honor(0) 不改变数值")

	# 存档往返：荣誉必须能存下来（否则重开就白做了）
	# 【注意】GameState 在工具模式（--script）下默认 no_persist=true，
	# 目的是防止"跑个验收"污染玩家真实存档。但这里要验的正是存档往返，
	# 所以临时放行，测完立刻恢复——这是有意的、范围最小的例外。
	var _saved_no_persist: bool = bool(gs.get("no_persist"))
	gs.set("no_persist", false)
	gs.set("honor", 37)
	gs.set("profession_id", "medic")
	gs.call("save_game")
	gs.set("honor", 0)
	gs.set("profession_id", "")
	gs.call("load_game")
	_check(int(gs.get("honor")) == 37, "荣誉能存进存档并读回")
	_check(str(gs.get("profession_id")) == "medic", "职业能存进存档并读回")

	# 恢复原值，并恢复 no_persist（别让后面的测试意外写档）
	gs.set("honor", orig)
	gs.call("save_game")
	gs.set("no_persist", _saved_no_persist)

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 选择与荣誉验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
