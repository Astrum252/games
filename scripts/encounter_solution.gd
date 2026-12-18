## 一关多解（美术第十轮，设计书 §2.2.1）
##
## 设计书原文的解法表（这是本文件的规格来源，逐行对照实现）：
##
## | 解法类型   | 例                 | 对后续的影响                              |
## |-----------|--------------------|-------------------------------------------|
## | 正面清剿   | 打穿所有敌人        | 荣誉下降；据点名声上升但伤亡大              |
## | 绕后/潜行  | 避开主力直取目标    | 荣誉不变；但可能错过线索                    |
## | 利用机关   | 破坏机关解除威胁    | 省力但可能毁掉证据                          |
## | 说服/谈判  | 对话解决，不流血    | 荣誉上升；需要前置条件（好感/职业/情报）      |
## | 直接离开   | 不介入，办自己的事  | 荣誉微降；该地点的后续事件会因为你的不作为而恶化 |
##
## 设计约束（原文）：
##   「每个地点至少设计 2 条可行解法，差异必须影响后续（荣誉、NPC 态度、地点状态），
##     不能只是'打得快慢不同'」
##
## 第八轮做了职业专属解法（守夜人喝止/拾荒者拆解/医者救治/铭记者看破）——
## 但那是"你恰好是这个职业才能用"的路，不是**任何角色**都该有的选择。
## 本文件补的是三条通用解法，与职业无关。
##
## 关键设计取舍：
##   · 每条解法都要有**代价**，不能是"更好的打法"。设计书原文：
##     「没有'两全'路径：这是设计意图，不是缺陷」
##   · 所以绕后必错过线索、拆机关必毁证据、离开必让地点恶化
##   · 荣誉变化用既有 GameState.change_honor，不另造一套数值
extends RefCounted

## 解法类型（与设计书表格一一对应）
const STEALTH := "stealth"       # 绕后 / 潜行
const MECHANISM := "mechanism"   # 利用机关
const LEAVE := "leave"           # 直接离开
const ASSAULT := "assault"       # 正面清剿（默认，无需选择）
const NEGOTIATE := "negotiate"   # 说服/谈判（设计书 §2.2.1 表格最后一行）

## 每条解法的元数据：给 UI 用的名称、说明、以及**明确的代价文案**。
## 代价必须写在选项上 —— 设计书 §1.7 禁止暗箱，玩家要能权衡。
const SOLUTIONS := {
	"stealth": {
		"name": "绕后潜行",
		"desc": "避开主力，直取目标",
		"cost": "荣誉不变 · 但会错过这里的线索",
		"honor": 0,
	},
	"mechanism": {
		"name": "利用机关",
		"desc": "破坏机关，解除威胁",
		"cost": "省力 · 但可能毁掉证据",
		"honor": 0,
	},
	"leave": {
		"name": "直接离开",
		"desc": "不介入，办自己的事",
		"cost": "这里的事会恶化",
		"honor": -5,
	},
	"assault": {
		"name": "正面清剿",
		"desc": "打穿所有敌人",
		"cost": "但战利品最多",
		"honor": -3,
	},
	"negotiate": {
		"name": "谈一谈",
		"desc": "不流血，把话说开",
		"cost": "荣誉上升 · 但要看人给不给你这个机会",
		"honor": 8,
	},
}

## 该遭遇是否允许选择解法。
## 设计书要求「每个地点至少 2 条可行解法」，所以：
##   · 战斗段：三种通用解法都可用（加上职业解法就是 4 条以上）
##   · 拾取段：没有"打法"可言，不弹选择
static func is_available_for(encounter: Dictionary) -> bool:
	if encounter.is_empty():
		return false
	var seg := str(encounter.get("segment_type", "combat"))
	return seg == "combat"

## 给出这个遭遇可用的解法列表（按 UI 展示顺序）。
## 注意：这里**不**判断职业解法 —— 那由 profession_solution.gd 负责，
## 两条线在 battle.gd 里合并成同一个选择面板。
static func options_for(encounter: Dictionary, gs: Node = null) -> Array:
	if not is_available_for(encounter):
		return []
	var area := str(encounter.get("area_id", ""))
	var out: Array = []
	# 顺序刻意从"最不暴力"到"最暴力"：让玩家先看到不流血的路。
	# 谈判排在最前 —— 它最贵（要前置条件），也最该被看到。
	var order: Array = ["stealth", "mechanism", "leave", "assault"]
	if gs != null and negotiate_available(gs, area):
		order.insert(0, "negotiate")
	for k in order:
		var d: Dictionary = (SOLUTIONS[k] as Dictionary).duplicate(true)
		d["id"] = k
		# choice_panel 只认 text 字段（它会丢掉没有 text 的选项），
		# 而解法数据里叫 name —— 这里必须映射过去，否则面板一个选项都不显示。
		d["text"] = str(d.get("name", ""))
		# 代价文案接在选项后面，让玩家一眼看到每条路的后果（设计书禁止暗箱）
		var cost := str(d.get("cost", ""))
		if cost != "":
			d["text"] = "%s　—　%s" % [str(d.get("name", "")), cost]
		out.append(d)
	return out

## 设计书 §2.2.1 对"说服/谈判"的要求：
##   「对话解决，不流血 | 荣誉上升；需要前置条件（好感/职业/情报）」
##
## 所以谈判不是随便就能选 —— 三个前置条件满足**任意两个**才开放。
## 这是"多解"的关键：其他三条解法谁都能用，谈判是**挣来的**。
##
## 三个条件分别对应：
##   · 好感：你在据点跟人处得怎么样（GameState.affinity 总和）
##   · 职业：铭记者/医者更会说话（这两个职业天生擅长谈）
##   · 情报：你之前在这里拿到过线索（没绕过、没毁证据）
static func negotiate_available(gs: Node, area_id: String) -> bool:
	if gs == null:
		return false
	var score := 0
	# 条件 1：好感 —— 至少有一个人对你好感 ≥ 3
	var aff = gs.get("affinity")
	if aff != null and typeof(aff) == TYPE_DICTIONARY:
		for k in (aff as Dictionary):
			if int((aff as Dictionary)[k]) >= 3:
				score += 1
				break
	# 条件 2：职业 —— 铭记者（看得透）/ 医者（救过人）更会说话
	var pid := str(gs.get("profession_id"))
	if pid == "chronicler" or pid == "medic":
		score += 1
	# 条件 3：情报 —— 这个地点没被绕过、也没被毁掉证据
	var clues_ok := true
	if gs.has_method("record_missed_clue"):
		var mc = gs.get("missed_clues")
		if mc != null and (mc as Array).has(area_id):
			clues_ok = false
	var de = gs.get("destroyed_evidence")
	if de != null and (de as Array).has(area_id):
		clues_ok = false
	if clues_ok:
		score += 1
	return score >= 2

## 谈判失败的原因（给 UI 显示"为什么这条路走不通"）。
## 设计书禁止暗箱 —— 条件不满足时要告诉玩家差什么。
static func negotiate_blocker(gs: Node, area_id: String) -> String:
	if gs == null:
		return ""
	var reasons: Array = []
	var aff = gs.get("affinity")
	var has_aff := false
	if aff != null and typeof(aff) == TYPE_DICTIONARY:
		for k in (aff as Dictionary):
			if int((aff as Dictionary)[k]) >= 3:
				has_aff = true
				break
	if not has_aff:
		reasons.append("没人信你")
	var pid := str(gs.get("profession_id"))
	if pid != "chronicler" and pid != "medic":
		reasons.append("你不擅长说话")
	var clues_ok := true
	var mc = gs.get("missed_clues")
	if mc != null and (mc as Array).has(area_id):
		clues_ok = false
	var de = gs.get("destroyed_evidence")
	if de != null and (de as Array).has(area_id):
		clues_ok = false
	if not clues_ok:
		reasons.append("你手里没东西可说")
	if reasons.is_empty():
		return ""
	return "、".join(PackedStringArray(reasons))

static func get_solution(id: String) -> Dictionary:
	return (SOLUTIONS.get(id, {}) as Dictionary).duplicate(true)

static func display_name(id: String) -> String:
	return str(get_solution(id).get("name", ""))

## 应用解法后果。返回给玩家看的反馈文案。
##
## 这里只改**状态**（荣誉 / 地点 / 记录），不改战斗流程 ——
## 战斗怎么结束由 battle.gd 处理（比如潜行=跳过战斗、离开=直接回营地）。
## 分开的好处：这条规则可以被测试单独验证，不需要跑整个战斗。
static func apply(id: String, gs: Node, area_id: String) -> String:
	if gs == null:
		return ""
	var sol := get_solution(id)
	if sol.is_empty():
		return ""
	var honor_delta := int(sol.get("honor", 0))
	if honor_delta != 0 and gs.has_method("change_honor"):
		gs.call("change_honor", honor_delta)

	match id:
		STEALTH:
			# 设计书：荣誉不变，但可能错过线索
			# → 记一笔"这里有条线索你没拿到"，供后续剧情/结局使用
			if gs.has_method("record_missed_clue"):
				gs.call("record_missed_clue", area_id)
			return "你避开了正面。有些东西没看到。"
		MECHANISM:
			# 设计书：省力但可能毁掉证据
			if gs.has_method("record_destroyed_evidence"):
				gs.call("record_destroyed_evidence", area_id)
			return "机关塌了。痕迹也跟着没了。"
		LEAVE:
			# 设计书：该地点的后续事件会因为你的不作为而恶化
			if gs.has_method("mark_area_worsened"):
				gs.call("mark_area_worsened", area_id)
			return "你转身走了。这里的事会自己烂下去。"
		ASSAULT:
			# 设计书：据点名声上升但伤亡大
			if gs.has_method("record_assault"):
				gs.call("record_assault", area_id)
			return "打穿了。名声会传出去，代价也是。"
		NEGOTIATE:
			# 设计书：对话解决，不流血，荣誉上升。
			# 荣誉上升已经在函数开头用 honor=+8 加了。
			# 额外记一笔"这里被和平解决了"，供后续剧情/结局使用。
			if gs.has_method("record_negotiated"):
				gs.call("record_negotiated", area_id)
			return "话说到位了。他们让开了。"
	return ""
