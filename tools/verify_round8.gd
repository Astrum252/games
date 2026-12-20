## 荣誉影响战斗 / 职业解法 / 时效地点路线图 验证（美术第八轮新增）
##
## 第七轮把这三套系统的**数据层**建好了，但战斗里从没消费过：
##   · 荣誉只是存了个数字，敌人行为和它无关
##   · profession.unique_solution() 能查，但战斗流程不调用 —— 四个职业玩法完全一样
##   · 时效地点有 warning 文案，但路线图上根本不显示
##
## 这一轮把三者接进玩法。要验的是"真的生效"，不是"接口存在"：
##   1. 低荣誉敌人的移速/攻速/伤害确实被放大，高荣誉确实被削弱
##   2. 高荣誉时非精英敌人可谈判，精英/自爆兵不可
##   3. 四条职业解法各自有正确的适用条件，且次数上限真的会耗尽
##   4. 时效地点：即将失效 与 已失效 是两个不同的状态（不能混成一个）
##   5. 路线图能正确把这两种状态映射到不同颜色
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []

func _initialize() -> void:
	_check_honor_combat()
	await _check_profession_solutions()
	_check_timed_states()
	await _check_route_map()
	_check_run_wiring()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

# ==================================================================
# 1. 荣誉影响敌人
# ==================================================================
func _check_honor_combat() -> void:
	print("=== 荣誉影响敌人 ===")
	var path := "res://scenes/enemy.tscn"
	if not ResourceLoader.exists(path):
		_errors.append("enemy.tscn 不存在")
		return
	var ps := load(path) as PackedScene
	if ps == null:
		_errors.append("enemy.tscn 加载失败")
		return
	# 同一个敌人在三种荣誉档下的数值
	var base := _make_enemy(ps, "melee")
	if base == null:
		_errors.append("enemy 实例化失败")
		return
	var base_speed := float(base.get("speed"))
	var base_cd := float(base.get("_atk_cd"))
	var base_dmg := int(base.get("touch_damage"))
	_check(base.has_method("apply_honor_scaling"), "enemy 暴露 apply_honor_scaling")

	# 低荣誉：更凶
	base.call("apply_honor_scaling", "low")
	_check(float(base.get("speed")) > base_speed, "低荣誉敌人移速提高（%.1f → %.1f）"
		% [base_speed, float(base.get("speed"))])
	_check(float(base.get("_atk_cd")) < base_cd, "低荣誉敌人攻击间隔缩短（%.2f → %.2f）"
		% [base_cd, float(base.get("_atk_cd"))])
	_check(int(base.get("touch_damage")) > base_dmg, "低荣誉敌人伤害提高（%d → %d）"
		% [base_dmg, int(base.get("touch_damage"))])
	_check(bool(base.call("is_aggressive")), "低荣誉敌人处于围剿状态")

	# 高荣誉：攻击性降低
	var hi := _make_enemy(ps, "melee")
	hi.call("apply_honor_scaling", "high")
	_check(float(hi.get("_atk_cd")) > float(_fresh_cd(ps)), "高荣誉敌人攻击间隔变长（世界对你温和些）")
	_check(not bool(hi.call("is_aggressive")), "高荣誉敌人不处于围剿状态")

	# 谈判：高荣誉时杂兵可谈，精英与自爆兵不可
	_check(bool(hi.call("is_negotiable")), "高荣誉时普通杂兵可谈判")
	var elite := _make_enemy(ps, "melee")
	elite.set("max_hp", 12)
	elite.call("apply_honor_scaling", "high")
	_check(not bool(elite.call("is_negotiable")), "高荣誉时精英不可谈判（max_hp>=10）")
	var bomber := _make_enemy(ps, "bomber")
	bomber.call("apply_honor_scaling", "high")
	_check(not bool(bomber.call("is_negotiable")), "高荣誉时自爆兵不可谈判（引信已点着）")
	# 低荣誉不可谈
	var low := _make_enemy(ps, "melee")
	low.call("apply_honor_scaling", "low")
	_check(not bool(low.call("is_negotiable")), "低荣誉时没有谈判选项")

	base.queue_free()
	hi.queue_free()
	elite.queue_free()
	bomber.queue_free()
	low.queue_free()

func _fresh_cd(ps: PackedScene) -> float:
	var e := _make_enemy(ps, "melee")
	var cd := float(e.get("_atk_cd"))
	e.queue_free()
	return cd

## 造一个入树前的敌人（_ready 会按 kind 写兜底值，所以必须入树后再读）
func _make_enemy(ps: PackedScene, kind: String) -> Node:
	var e := ps.instantiate()
	if e == null:
		return null
	e.set("kind", kind)
	root.add_child(e)
	return e

# ==================================================================
# 2. 职业专属解法
# ==================================================================
func _check_profession_solutions() -> void:
	print("\n=== 职业专属解法 ===")
	var path := "res://scripts/profession_solution.gd"
	if not ResourceLoader.exists(path):
		_errors.append("profession_solution.gd 不存在")
		return
	var S := load(path)
	if S == null:
		_errors.append("profession_solution.gd 加载失败")
		return
	var s = S.new()
	_check(s != null, "解法模块可实例化")

	# 没选职业时什么都不能用
	s.call("reset_run", "")
	_check(not bool(s.call("can_use", "intimidate")), "没选职业时不能用任何解法")

	# 每个职业只有自己那条能用（设计书：别的职业走不通）
	var cases := [
		["nightwatch", "intimidate"],
		["scavenger", "shortcut"],
		["medic", "recruit"],
		["chronicler", "weakness"],
	]
	for c in cases:
		var pid: String = c[0]
		var own: String = c[1]
		s.call("reset_run", pid)
		_check(bool(s.call("can_use", own)), "%s 能用「%s」" % [pid, str(s.call("name_of", own))])
		for other in cases:
			var o: String = other[1]
			if o == own:
				continue
			_check(not bool(s.call("can_use", o)),
				"%s 不能用别人的「%s」（专属解法不通用）" % [pid, str(s.call("name_of", o))])

	# 次数上限：用完之后不能再��
	s.call("reset_run", "nightwatch")
	var limit := int(s.call("remaining", "intimidate"))
	_check(limit >= 1, "喝止有可用次数（%d）" % limit)
	for i in limit:
		s.call("mark_used", "intimidate")
	_check(int(s.call("remaining", "intimidate")) == 0, "次数用完后剩余为 0")
	_check(not bool(s.call("can_use", "intimidate")), "次数用完后不能再喝止（解法不是万能钥匙）")
	_check(str(s.call("hint_for", "intimidate")).contains("用过"), "用完后提示「已经用过了」")

	# 适用条件
	var ps := load("res://scenes/enemy.tscn") as PackedScene
	if ps != null:
		var weak := _make_enemy(ps, "melee")
		s.call("reset_run", "nightwatch")
		_check(bool(s.call("can_intimidate", weak)), "守夜人能喝止低阶杂兵")
		s.call("reset_run", "medic")
		_check(not bool(s.call("can_intimidate", weak)), "医者不能喝止（不是这行的人）")
		# 医者救治：只对低血敌人
		s.call("reset_run", "medic")
		weak.set("hp", 1)
		_check(bool(s.call("can_recruit", weak)), "医者能救治低血敌人")
		weak.set("hp", 6)
		_check(not bool(s.call("can_recruit", weak)), "医者不能救治满血敌人（不是投诚是资敌）")
		weak.queue_free()
		# 铭记者：只对精英
		s.call("reset_run", "chronicler")
		var elite := _make_enemy(ps, "melee")
		elite.set("max_hp", 12)
		_check(bool(s.call("can_break_weakness", elite)), "铭记者能看破精英弱点")
		var mob := _make_enemy(ps, "melee")
		mob.set("max_hp", 3)
		_check(not bool(s.call("can_break_weakness", mob)), "铭记者不对杂兵浪费看破")
		elite.queue_free()
		mob.queue_free()

# ==================================================================
# 3. 时效地点状态
# ==================================================================
func _check_timed_states() -> void:
	print("\n=== 时效地点状态 ===")
	var T := load("res://scripts/timed_area.gd")
	if T == null:
		_errors.append("timed_area.gd 加载失败")
		return
	var t = T.new()
	t.call("load_data")
	var after := str(t.call("expires_after", "mountain"))
	_check(after != "", "山道有失效前置（%s）" % after)

	# 【关键】即将失效 与 已失效 必须是两个不同状态
	# 前置未完成 + 玩家正在前置地点里 → 即将失效
	var warn_list: Array = t.call("pending_warnings", ["suburb"], [], after)
	_check(not warn_list.is_empty(), "前置地点进行中 → 山道处于「即将失效」")
	# 前置已完成 + 没去过 → 已失效
	var ruin_list: Array = t.call("expired_list", [after], [])
	_check("mountain" in ruin_list, "前置已完成且没去过 → 山道「已失效」")
	# 【关键】同一个地点不能同时是两种状态 —— 原来 pending_warnings 和
	# expired_list 判定条件完全一样，导致"即将失效"永远不出现、只剩废墟。
	# 用**同一组输入**验互斥（上面两次调用用的是不同假设，不能直接比）。
	var same_cleared := [after]
	var same_warn: Array = t.call("pending_warnings", same_cleared, [], after)
	var same_ruin: Array = t.call("expired_list", same_cleared, [])
	_check(not ("mountain" in _ids(same_warn) and "mountain" in _ids(same_ruin)),
		"同一状态下不会既报「即将失效」又报「已失效」")
	_check(not same_warn.any(func(w): return str((w as Dictionary).get("area_id")) == "mountain"),
		"前置已完成时不再报「即将失效」")
	_check("mountain" in _ids(same_ruin), "前置已完成时确实报「已失效」")

	# 去过的地点不会失效
	_check(not bool(t.call("is_ruined", "mountain", [after], ["mountain"])),
		"去过的地方不会变成废墟")
	# 征兆文案必须存在（设计书禁止毫无预告地关掉）
	_check(str(t.call("warning", "mountain")).strip_edges() != "", "即将失效有征兆文案")
	_check(str(t.call("ruined_desc", "mountain")).strip_edges() != "", "已失效有废墟描述")

# ==================================================================
# 5. 营地出发必须真的开一局完整路线
# ==================================================================
## 【回归】camp.gd::_depart 原来自己 new 了一个 RunGenerator，生成完就丢：
## 没写 GameState.set_run_data、没设 SceneRouter.current_run。
## 后果：路线图只剩单地点兜底数据（HUD 永远「全程 0/3」），
## 而且 advance_run() 一调就判定整局结束 —— 打完第一段直接被送回营地。
func _check_run_wiring() -> void:
	print("\n=== 出发接线 ===")
	var camp_src := ""
	var fa := FileAccess.open("res://scripts/camp.gd", FileAccess.READ)
	if fa != null:
		camp_src = fa.get_as_text()
		fa.close()
	# 骨架改造：营地不再"开一局"（start_run），而是"选一个地点去"（enter_area）。
	# 设计书 §1.5 要求自由进出，所以这个断言跟着改成检查新入口。
	_check(camp_src.contains("SceneRouter.enter_area"),
		"营地选地点走 SceneRouter.enter_area（自由探索入口，§1.5）")
	_check(camp_src.contains("list_places"),
		"营地列出全部地点供玩家自选（不再自动排路线）")
	_check(not camp_src.contains("RunGenerator.new()"),
		"营地不再自己 new RunGenerator（那样生成的路线会被丢掉）")

	var router_src := ""
	var fb := FileAccess.open("res://scripts/scene_router.gd", FileAccess.READ)
	if fb != null:
		router_src = fb.get_as_text()
		fb.close()
	# 骨架改造：没有"整局路线"了，改成检查世界状态被持久化。
	# 设计书要求"世界持续推进" —— 所以世界状态必须跨场景/跨读档活着。
	_check(router_src.contains("GameState.set_world_state"),
		"enter_area 把世界状态写进 GameState（跨读档持久，§1.5）")
	_check(router_src.contains("GameState.record_area_reached"),
		"start_run 记录最远到达（营地「最远」与死亡结算都读它）")

	# 生成的路线必须是 6 地点 × 3 段
	var gen = load("res://scripts/run_generator.gd").new()
	if gen != null:
		gen.call("generate_run", 20260808)
		var d: Dictionary = gen.call("to_dict")
		var areas: Array = d.get("areas", [])
		_check(areas.size() == 6, "一局生成 6 个地点（实际 %d）" % areas.size())
		var all_three := true
		for a in areas:
			if (a as Dictionary).get("segments", []).size() != 3:
				all_three = false
		_check(all_three, "每个地点 3 段（共 18 段）")
		# 同一 seed 必须可复现（run_generator 的契约）
		var gen2 = load("res://scripts/run_generator.gd").new()
		gen2.call("generate_run", 20260808)
		_check(str(gen2.call("to_dict")) == str(d), "同 seed 路线可复现")

func _ids(list: Array) -> Array:
	var out: Array = []
	for w in list:
		if typeof(w) == TYPE_DICTIONARY:
			out.append(str((w as Dictionary).get("area_id", "")))
		else:
			out.append(str(w))
	return out

# ==================================================================
# 4. 路线图映射
# ==================================================================
func _check_route_map() -> void:
	print("\n=== 路线图时效显示 ===")
	var path := "res://scenes/route_map.tscn"
	if not ResourceLoader.exists(path):
		_errors.append("route_map.tscn 不存在")
		return
	var ps := load(path) as PackedScene
	var rp := ps.instantiate()
	root.add_child(rp)
	await process_frame
	_check(rp.has_method("bind_timed_state"), "路线图暴露 bind_timed_state")
	_check(rp.has_method("bind_timed_from_state"), "路线图暴露 bind_timed_from_state（自动从存档算）")

	# 喂一份 6 地点路线
	var areas: Array = []
	for a in [["suburb", "城郊"], ["oldtown", "旧城"], ["mountain", "山道"],
			["ferry", "渡口"], ["farside", "对岸"], ["home", "家"]]:
		var segs: Array = []
		for k in 3:
			segs.append({"type": "combat" if k != 1 else "pickup", "done": false})
		areas.append({"area_id": a[0], "area_name": a[1], "segments": segs})
	rp.call("bind_run", {"segments_per_area": 3, "areas": areas})
	await process_frame

	# warn 状态：地点名加「！」且变橙
	rp.call("bind_timed_state", {"mountain": "warn"})
	await process_frame
	var labels: Array = rp.get("_area_labels")
	var mountain_label: Label = null
	for lb in labels:
		if lb is Label and (lb as Label).text.contains("山道"):
			mountain_label = lb as Label
	_check(mountain_label != null, "路线图里能找到山道这一行")
	if mountain_label != null:
		_check(mountain_label.text.contains("！"), "即将失效的地点名带「！」标记",
			mountain_label.text)
		var c := mountain_label.get_theme_color("font_color")
		_check(c.r > 0.8 and c.g > 0.5 and c.b < 0.5,
			"即将失效的地点名是橙色（实际 %s）" % str(c))

	# ruin 状态：地点名加「（废墟）」且压暗
	rp.call("bind_timed_state", {"mountain": "ruin"})
	await process_frame
	labels = rp.get("_area_labels")
	mountain_label = null
	for lb in labels:
		if lb is Label and (lb as Label).text.contains("山道"):
			mountain_label = lb as Label
	if mountain_label != null:
		_check(mountain_label.text.contains("废墟"), "已失效的地点名标注「（废墟）」",
			mountain_label.text)

	# 图例必须有这两项（玩家不用猜颜色含义）
	var legend := _find_legend_text(rp)
	_check(legend.contains("即将失效"), "图例包含「即将失效」")
	_check(legend.contains("已失效"), "图例包含「已失效」")

	rp.queue_free()
	await process_frame

func _find_legend_text(n: Node) -> String:
	if n is Label:
		return (n as Label).text
	var out := ""
	for c in n.get_children():
		out += _find_legend_text(c) + " "
	return out

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 第八轮验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
