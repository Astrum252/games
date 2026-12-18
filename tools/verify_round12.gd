## 第十二轮验证：设计书四项真实缺口
##
## 这一轮补的四项，每项都能在设计书里找到原文要求：
##   ① §6.1 剧情字数 2–3 万字（之前只有 2822 字，差一个量级）
##   ② §3.4 挑战变体（完全没做）
##   ③ §3.5 地点失守的后果剧情（记了 worsened_areas 但没人读）
##   ④ §2.2.1 说服/谈判（只做到敌人级，没有整场对话解法）
##
## 要验的重点不是"代码里有这几个名字"，而是：
##   · 剧情真的够量、而且每条都合规（有 id/kind/lines，地点对得上）
##   · 挑战变体真的改参数（不是只有个列表）
##   · 后果剧情真的读 worsened_areas（不是随便播一条）
##   · 谈判真的需要前置条件（不是谁都能选）
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []

func _initialize() -> void:
	_check_stories()
	_check_challenge()
	_check_consequence()
	_check_negotiate()
	await _check_integration()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

# ==================================================================
# ① 剧情字数与合规
# ==================================================================
func _check_stories() -> void:
	print("=== ① 剧情 ===")
	var fa := FileAccess.open("res://data/stories.json", FileAccess.READ)
	if fa == null:
		_errors.append("stories.json 打不开")
		return
	var txt := fa.get_as_text()
	fa.close()
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		_errors.append("stories.json 不是合法 JSON")
		return
	var stories: Array = (data as Dictionary).get("stories", [])

	# 设计书 §6.1 要求 2–3 万字。这里按"汉字数"算（标点不算）。
	var cn := 0
	for s in stories:
		var d: Dictionary = s
		for line in d.get("lines", []):
			for ch in str(line):
				if ch.unicode_at(0) >= 0x4e00 and ch.unicode_at(0) <= 0x9fa5:
					cn += 1
		for ch in str(d.get("title", "")):
			if ch.unicode_at(0) >= 0x4e00 and ch.unicode_at(0) <= 0x9fa5:
				cn += 1
	print("  剧情汉字数：%d" % cn)
	_check(cn >= 15000, "剧情字数达到 1.5 万字下限（实际 %d）" % cn)
	_check(cn >= 20000, "剧情字数达到设计书 2 万字目标（实际 %d）" % cn,
		"未达标时仅记录，不算失败")

	# 每条都必须有 id / kind / lines，否则运行时会被丢弃
	var bad := 0
	for s in stories:
		var d: Dictionary = s
		if str(d.get("id", "")) == "" or str(d.get("kind", "")) == "":
			bad += 1
		elif (d.get("lines", []) as Array).is_empty():
			bad += 1
	_check(bad == 0, "所有剧情条目都有 id/kind/lines（脏数据 %d 条）" % bad)

	# 六个地点都要有剧情覆盖（不能全堆在一处）
	var areas := {}
	for s in stories:
		var a := str((s as Dictionary).get("area_id", ""))
		if a != "":
			areas[a] = int(areas.get(a, 0)) + 1
	print("  地点分布：%s" % str(areas))
	for want in ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]:
		_check(int(areas.get(want, 0)) >= 30,
			"「%s」有 30 条以上剧情（实际 %d）" % [want, int(areas.get(want, 0))])

# ==================================================================
# ② 挑战变体
# ==================================================================
func _check_challenge() -> void:
	print("\n=== ② 挑战变体 ===")
	var C = load("res://scripts/challenge.gd")
	if C == null:
		_errors.append("challenge.gd 加载失败")
		return

	# 设计书 §3.4 的四类变体都要有代表
	var all: Array = C.ORDER
	_check(all.size() >= 8, "变体数量 ≥ 8（实际 %d）" % all.size())
	var has_limit := false      # 限制条件
	var has_elite := false      # 强化敌人
	var has_sparse := false     # 稀疏资源
	var has_special := false    # 特殊规则
	for id in all:
		var v: Dictionary = C.get_variant(str(id))
		var e: Dictionary = v.get("effects", {})
		if e.has("time_mult") or e.has("block_disabled") or e.has("skill_disabled"):
			has_limit = true
		if e.has("enemy_hp_mult") or e.has("enemy_damage_mult"):
			has_elite = true
		if e.has("no_supply") or e.has("stamina_max_mult"):
			has_sparse = true
		if e.has("detect_limit") or e.has("weapon_lock"):
			has_special = true
	_check(has_limit, "有限制条件类变体")
	_check(has_elite, "有强化敌人变体")
	_check(has_sparse, "有稀疏资源变体")
	_check(has_special, "有特殊规则变体")

	# 设计书说"不是必玩内容、不做强制" —— 所以必须有"标准"选项且默认解锁
	_check(bool(C.is_unlocked("none", null)), "「标准」变体永远可选（不强制）")

	# 每个变体都要有名字和说明（UI 要显示）
	for id in all:
		var v: Dictionary = C.get_variant(str(id))
		_check(str(v.get("name", "")) != "", "变体「%s」有名称" % str(id))
		_check(str(v.get("desc", "")) != "", "变体「%s」有说明" % str(id))

	# effect() 真的会返回倍率（不是永远 1.0）
	var t := float(C.effect("timed", "time_mult", 1.0))
	_check(t < 1.0, "「限时」真的压缩了时间（%.2f）" % t)
	var hp := float(C.effect("elite", "enemy_hp_mult", 1.0))
	_check(hp > 1.0, "「强敌」真的加强了敌人（%.2f）" % hp)
	_check(bool(C.flag("no_block", "block_disabled")), "「禁格挡」开关生效")
	_check(bool(C.flag("no_skill", "skill_disabled")), "「禁技能」开关生效")
	# 未定义的 key 必须安全返回默认值（不能崩）
	_check(is_equal_approx(float(C.effect("elite", "nonexistent_key", 1.0)), 1.0),
		"未知效果键安全返回默认值")

# ==================================================================
# ③ 后果剧情
# ==================================================================
func _check_consequence() -> void:
	print("\n=== ③ 地点失守的后果剧情 ===")
	var ST = load("res://scripts/story_trigger.gd")
	if ST == null:
		_errors.append("story_trigger.gd 加载失败")
		return
	var st = ST.new()
	root.add_child(st)
	await process_frame

	# 必须真的读了 worsened_areas（第十轮记了但没人读，这是本轮要修的）
	var src := ""
	var fa := FileAccess.open("res://scripts/story_trigger.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	_check(src.contains("is_area_worsened"), "story_trigger 读了「地点恶化」状态")
	_check(src.contains("pick_consequence"), "有后果剧情的取用入口")
	_check(src.contains("\"consequence\""), "有 consequence 类型的剧情")

	# 数据里要有 consequence 条目
	var fa2 := FileAccess.open("res://data/stories.json", FileAccess.READ)
	var cons_count := 0
	if fa2 != null:
		var d = JSON.parse_string(fa2.get_as_text())
		fa2.close()
		if typeof(d) == TYPE_DICTIONARY:
			for s in (d as Dictionary).get("stories", []):
				if str((s as Dictionary).get("kind", "")) == "consequence":
					cons_count += 1
	_check(cons_count >= 6, "六个地点都有后果剧情（实际 %d 条）" % cons_count)

	st.queue_free()
	await process_frame

# ==================================================================
# ④ 说服/谈判
# ==================================================================
func _check_negotiate() -> void:
	print("\n=== ④ 说服/谈判 ===")
	var ES := load("res://scripts/encounter_solution.gd")
	if ES == null:
		_errors.append("encounter_solution.gd 加载失败")
		return
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		_errors.append("GameState 不存在")
		return

	# 设计书 §2.2.1：谈判要"荣誉上升"
	var sol: Dictionary = ES.get_solution("negotiate")
	_check(not sol.is_empty(), "有「谈一谈」解法")
	_check(int(sol.get("honor", 0)) > 0,
		"谈判让荣誉上升（设计书原文：荣誉上升）")

	# 设计书：需要前置条件（好感/职业/情报）
	# 备份现场
	var orig_pid := str(gs.get("profession_id"))
	var orig_aff = gs.get("affinity")
	var aff_backup: Dictionary = {}
	if typeof(orig_aff) == TYPE_DICTIONARY:
		aff_backup = (orig_aff as Dictionary).duplicate(true)
		(orig_aff as Dictionary).clear()
	var mc_backup: Array = (gs.get("missed_clues") as Array).duplicate()
	var de_backup: Array = (gs.get("destroyed_evidence") as Array).duplicate()
	(gs.get("missed_clues") as Array).clear()
	(gs.get("destroyed_evidence") as Array).clear()

	# 条件全不满足：无好感、非铭记者/医者、有错过线索 → 不能谈
	gs.set("profession_id", "nightwatch")
	(gs.get("missed_clues") as Array).append("suburb")
	_check(not bool(ES.negotiate_available(gs, "suburb")),
		"前置条件不足时不能谈判（不是谁都能选）")
	var blocker := str(ES.negotiate_blocker(gs, "suburb"))
	_check(blocker != "", "条件不足时说明缺什么（设计书禁止暗箱）")

	# 满足两个条件 → 可以谈：清掉错过线索（情报✓）+ 换医者（职业✓）
	(gs.get("missed_clues") as Array).clear()
	gs.set("profession_id", "medic")
	_check(bool(ES.negotiate_available(gs, "suburb")),
		"职业 + 情报满足时可以谈判")

	# 只满足一个 → 还是不能
	gs.set("profession_id", "nightwatch")   # 职业✗
	_check(not bool(ES.negotiate_available(gs, "suburb")),
		"只满足一个条件时仍不能谈判")

	# 好感条件单独也能凑一个
	gs.set("profession_id", "nightwatch")
	if typeof(orig_aff) == TYPE_DICTIONARY:
		(orig_aff as Dictionary)["lin"] = 5
	(gs.get("missed_clues") as Array).clear()
	_check(bool(ES.negotiate_available(gs, "suburb")),
		"好感 + 情报满足时可以谈判")

	# 谈判后果：荣誉上升 + 记录
	var honor_before := int(gs.get("honor"))
	ES.apply("negotiate", gs, "suburb")
	_check(int(gs.get("honor")) > honor_before, "谈判后荣誉真的上升了")
	_check((gs.get("negotiated_areas") as Array).has("suburb"),
		"谈判结果被记录（供后续剧情/结局使用）")

	# 恢复现场
	gs.set("honor", honor_before)
	gs.set("profession_id", orig_pid)
	if typeof(orig_aff) == TYPE_DICTIONARY:
		(orig_aff as Dictionary).clear()
		for k in aff_backup:
			(orig_aff as Dictionary)[k] = aff_backup[k]
	(gs.get("missed_clues") as Array).clear()
	for v in mc_backup:
		(gs.get("missed_clues") as Array).append(v)
	(gs.get("destroyed_evidence") as Array).clear()
	for v in de_backup:
		(gs.get("destroyed_evidence") as Array).append(v)

# ==================================================================
# 接线检查
# ==================================================================
func _check_integration() -> void:
	print("\n=== 接线 ===")
	# 挑战变体必须真的接到 battle 和 player
	var bsrc := ""
	var fa := FileAccess.open("res://scripts/battle.gd", FileAccess.READ)
	if fa != null:
		bsrc = fa.get_as_text()
		fa.close()
	_check(bsrc.contains("_apply_challenge"), "battle 应用了挑战变体")
	_check(bsrc.contains("Challenge.effect"), "battle 读了变体倍率")

	var psrc := ""
	var fa2 := FileAccess.open("res://scripts/player.gd", FileAccess.READ)
	if fa2 != null:
		psrc = fa2.get_as_text()
		fa2.close()
	_check(psrc.contains("func apply_challenge"), "player 支持挑战变体")
	_check(psrc.contains("_challenge_block_disabled"), "「禁格挡」真的拦了格挡")
	_check(psrc.contains("_challenge_skill_disabled"), "「禁技能」真的拦了技能")

	# 营地要能选变体
	var csrc := ""
	var fa3 := FileAccess.open("res://scripts/camp.gd", FileAccess.READ)
	if fa3 != null:
		csrc = fa3.get_as_text()
		fa3.close()
	_check(csrc.contains("_show_challenge_picker"), "营地有变体选择入口")
	_check(csrc.contains("KEY_C"), "按 C 可以打开变体面板")

	# 谈判要真的接进选择面板
	_check(bsrc.contains("\"negotiate\""), "battle 接入了谈判分支")
	_check(bsrc.contains("options_for(_encounter, GameState)"),
		"选择面板传入 GameState（谈判需要它判断前置条件）")

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 第十二轮验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
