## 地点进度修复验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_progress.gd
##   1) 关卡模式（area_id 为空 / 非旅程地点）调用 record_area_reached 不再覆盖「最远到达」、不写进 unlocked_areas
##   2) 旅程地点：只前进不后退；首次到达才入 unlocked_areas；重复到达不重复
##   3) 读档自愈 _heal_area_progress：
##        · 序号 6 名称却是「前哨清除」→ 名称修为「家」
##        · 列表 suburb,ferry + 最远序号 2 → 序号 4 / 名称 渡口
##        · 只有最远序号 3、没有列表的旧档 → 补出 mountain / 山道
##        · 列表里混入非地点脏项（如 __probe__）被清掉、重复项去重
##        · 空记录 → 序号 0 / 名称空
##   4) 当前真实存档加载后：若最远序号为 6，则名称为「家」且 unlocked_areas 只含六地点
##   5) 工具态下 record_area_reached / record_journey / upgrade 只改内存，不写真实存档、不建快照目录
## 只读真实存档，所有修改在内存里进行并在结束时还原（no_persist 由 --script 自动开启）。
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

func _set_areas(gs: Node, list: Array, order: int, aname: String) -> void:
	var ua: Array = gs.get("unlocked_areas")
	ua.clear()
	for a in list:
		ua.append(str(a))
	gs.set("farthest_area_order", order)
	gs.set("farthest_area_name", aname)

func _run() -> void:
	var gs := root.get_node("GameState")
	var saved := {
		"ua": (gs.get("unlocked_areas") as Array).duplicate(true),
		"fo": int(gs.get("farthest_area_order")),
		"fa": str(gs.get("farthest_area_name")),
		"ca": str(gs.get("current_area_name")),
		"mat": int(gs.get("materials")),
		"lvl": (gs.get("character_levels") as Dictionary).duplicate(true),
		"jw": int(gs.get("journey_wins")),
		"rk": int(gs.get("run_kills")),
	}
	_check(bool(gs.get("no_persist")), "工具态 no_persist=true（不会写真实存档/快照）")
	print("\n[1] 真实存档加载后的自愈结果")
	var real_fo := int(gs.get("farthest_area_order"))
	var real_fa := str(gs.get("farthest_area_name"))
	var real_ua: Array = gs.get("unlocked_areas")
	print("  加载后：最远 %s / %d，已解锁 %s" % [real_fa, real_fo, str(real_ua)])
	var all_valid := true
	for a in real_ua:
		if not (a in ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]):
			all_valid = false
	_check(all_valid, "unlocked_areas 只含六个旅程地点")
	if real_fo == 6:
		_check(real_fa == "家", "最远序号 6 → 名称已修为「家」（实际 %s）" % real_fa)
	elif real_fo >= 1 and real_fo <= 6:
		var names := {1: "城郊", 2: "旧城", 3: "山道", 4: "渡口", 5: "对岸", 6: "家"}
		_check(real_fa == names[real_fo], "最远序号 %d → 名称与序号一致（%s）" % [real_fo, real_fa])
	else:
		_check(real_fo == 0 and real_fa == "", "无进度时为 0 / 空")
	print("\n[2] 关卡模式不覆盖最远到达")
	_set_areas(gs, ["suburb", "oldtown"], 2, "旧城")
	gs.set("current_area_name", "")
	# 关卡模式下 battle._record_area_progress 实际传入（area_id="", area_name="前哨清除"）
	gs.call("record_area_reached", "", "前哨清除")
	_check(int(gs.get("farthest_area_order")) == 2 and str(gs.get("farthest_area_name")) == "旧城", "卡关模式（area_id=''）：最远仍是 旧城/2（%s/%d）" % [str(gs.get("farthest_area_name")), int(gs.get("farthest_area_order"))])
	_check(str(gs.get("current_area_name")) == "前哨清除", "关卡模式仍记录当前地点名（前哨清除）")
	var ua: Array = gs.get("unlocked_areas")
	_check(ua.size() == 2 and ua == ["suburb", "oldtown"], "unlocked_areas 未变（%s）" % str(ua))
	# 非六地点的任意 id 同样忽略
	gs.call("record_area_reached", "probe_area", "测试")
	_check(int(gs.get("farthest_area_order")) == 2 and not ("probe_area" in ua), "未知 area_id 不参与最远/解锁")
	# 同 sheet：从空开始 -> 关卡模式不应产生任何进度
	_set_areas(gs, [], 0, "")
	gs.call("record_area_reached", "", "前哨清除")
	_check(int(gs.get("farthest_area_order")) == 0 and str(gs.get("farthest_area_name")) == "" and ua.is_empty(), "空进度 + 关卡模式：仍为 0/空（不会被冒名顶替成序号 1）")
	print("\n[3] 旅程地点：只前进不后退 + 只补连续前缀")
	_set_areas(gs, [], 0, "")
	gs.call("record_area_reached", "suburb", "城郊")
	_check(int(gs.get("farthest_area_order")) == 1 and str(gs.get("farthest_area_name")) == "城郊" and ua == ["suburb"], "首次到城郊 → 1 / 城郊 / [suburb]")
	gs.call("record_area_reached", "suburb", "城郊")
	_check(ua.size() == 1, "重复到达不重复加入 unlocked_areas")
	gs.call("record_area_reached", "ferry", "渡口")
	_check(int(gs.get("farthest_area_order")) == 4 and str(gs.get("farthest_area_name")) == "渡口", "到渡口 → 4 / 渡口")
	_check(ua == ["suburb", "oldtown", "mountain", "ferry"], "到达第 4 个地点时补齐 1..4 连续前缀（%s）" % str(ua))
	gs.call("record_area_reached", "oldtown", "旧城")
	_check(int(gs.get("farthest_area_order")) == 4 and str(gs.get("farthest_area_name")) == "渡口", "回到较近的旧城不倒退最远（仍 4 / 渡口）")
	_check(ua.size() == 4, "较近地点不改变列表（仍 4 个）")
	gs.call("record_area_reached", "home", "")
	_check(int(gs.get("farthest_area_order")) == 6 and str(gs.get("farthest_area_name")) == "家" and ua.size() == 6, "缺名时按表补规范名：home → 6 / 家 / 6 个地点")
	gs.call("record_area_reached", "farside", "对岸")
	_check(int(gs.get("farthest_area_order")) == 6 and str(gs.get("farthest_area_name")) == "家", "后到对岸（5）不覆盖家（6）")
	# 传世目标（2026-12-17 起）：本局旅程中，走到第 3 个地点（山道）**且** 累计击杀 ≥ 58 才达标；
	# 只有持久化的历史最远不算数，单条件（只到山道 / 只够击杀）也不算
	_set_areas(gs, ["suburb", "oldtown"], 2, "旧城")
	gs.set("run_kills", 0)
	_check(not bool(gs.call("meets_legend_goal")), "只到旧城（2 地）+ 0 击杀：传世目标为假（不再被孤立 home 白送）")
	gs.call("begin_journey")
	gs.call("record_area_reached", "suburb", "城郊")
	gs.call("record_area_reached", "oldtown", "旧城")
	_check(not bool(gs.call("meets_legend_goal")), "本局只到旧城（2 地）+ 0 击杀：传世目标仍为假")
	gs.call("record_area_reached", "mountain", "山道")
	_check(not bool(gs.call("meets_legend_goal")), "本局走到山道但 0 杀 → 传世目标为假（需同时 58 杀）")
	for i in 58:
		gs.call("add_journey_kill")
	_check(bool(gs.call("meets_legend_goal")), "本局走到山道且累计 58 杀 → 传世目标为真")
	gs.set("journey_active", false)
	gs.set("journey_farthest_area_order", 0)
	print("\n[4] 读档自愈 _heal_area_progress（连续前缀）")
	# 原真实存档坏形态：序号 6 名称却是 前哨清除，列表 suburb,oldtown,home → 只承认前缀 suburb,oldtown
	_set_areas(gs, ["suburb", "oldtown", "home"], 6, "前哨清除")
	gs.call("_heal_area_progress")
	_check(ua == ["suburb", "oldtown"], "孤立 home（缺 山道/渡口/对岸）被剔除，只留连续前缀（%s）" % str(ua))
	_check(int(gs.get("farthest_area_order")) == 2 and str(gs.get("farthest_area_name")) == "旧城", "序号 6 + 名 前哨清除 → 自愈为 2 / 旧城（%s/%d）" % [str(gs.get("farthest_area_name")), int(gs.get("farthest_area_order"))])
	gs.set("run_kills", 0)
	_check(not bool(gs.call("meets_legend_goal")), "自愈后 0 击杀阵亡不再满足传世目标（旧 6/家 曾恒真白送）")
	# 列表中间断开：suburb + ferry（缺 oldtown/mountain）→ 只承认到 suburb
	_set_areas(gs, ["suburb", "ferry"], 2, "旧城")
	gs.call("_heal_area_progress")
	_check(ua == ["suburb"] and int(gs.get("farthest_area_order")) == 1 and str(gs.get("farthest_area_name")) == "城郊", "suburb+ferry 中间缺两站 → 只承认到 1 / 城郊（%s, %s/%d）" % [str(ua), str(gs.get("farthest_area_name")), int(gs.get("farthest_area_order"))])
	# 最远序号记录比列表推出来的小：以实际到达的连续前缀为准
	_set_areas(gs, ["suburb", "oldtown", "mountain"], 2, "旧城")
	gs.call("_heal_area_progress")
	_check(ua == ["suburb", "oldtown", "mountain"] and int(gs.get("farthest_area_order")) == 3 and str(gs.get("farthest_area_name")) == "山道", "列表已连续到山道但序号记成 2 → 修正为 3 / 山道")
	# 列表有断点但更远处也在：suburb,oldtown,home,farside → 前缀 suburb,oldtown
	_set_areas(gs, ["suburb", "home", "oldtown", "farside"], 4, "渡口")
	gs.call("_heal_area_progress")
	_check(ua == ["suburb", "oldtown"] and int(gs.get("farthest_area_order")) == 2 and str(gs.get("farthest_area_name")) == "旧城", "乱序 + 断点：只看连续前缀 → [suburb, oldtown] / 2 / 旧城")
	# 列表里只有孤立 home → 前缀为空
	_set_areas(gs, ["home"], 6, "家")
	gs.call("_heal_area_progress")
	_check(ua.is_empty() and int(gs.get("farthest_area_order")) == 0 and str(gs.get("farthest_area_name")) == "", "只有孤立 home → 清空为 0 / 空")
	# 只有最远序号、没有列表的旧档：补出 1..N 完整前缀
	_set_areas(gs, [], 3, "前哨清除")
	gs.call("_heal_area_progress")
	_check(ua == ["suburb", "oldtown", "mountain"] and int(gs.get("farthest_area_order")) == 3 and str(gs.get("farthest_area_name")) == "山道", "旧档只有序号 3 → 补完整前缀 [suburb, oldtown, mountain] / 3 / 山道（%s）" % str(ua))
	_set_areas(gs, [], 9, "乱码")
	gs.call("_heal_area_progress")
	_check(ua.is_empty() and int(gs.get("farthest_area_order")) == 0 and str(gs.get("farthest_area_name")) == "", "旧档序号越界（9）→ 0 / 空")
	# 脏项与重复项
	_set_areas(gs, ["suburb", "__dirty__", "suburb", "oldtown", "probe"], 1, "城郊")
	gs.call("_heal_area_progress")
	_check(ua == ["suburb", "oldtown"], "脏项/重复项清掉（%s）" % str(ua))
	_check(int(gs.get("farthest_area_order")) == 2 and str(gs.get("farthest_area_name")) == "旧城", "按清洗后的列表重算最远：2 / 旧城")
	# 合法连续 6 站保持不变（幂等）
	_set_areas(gs, ["suburb", "oldtown", "mountain", "ferry", "farside", "home"], 6, "家")
	gs.call("_heal_area_progress")
	_check(ua == ["suburb", "oldtown", "mountain", "ferry", "farside", "home"] and int(gs.get("farthest_area_order")) == 6 and str(gs.get("farthest_area_name")) == "家", "真正走完全程的合法档保持原样（6 站 / 家）")
	# 空
	_set_areas(gs, [], 0, "前哨清除")
	gs.call("_heal_area_progress")
	_check(int(gs.get("farthest_area_order")) == 0 and str(gs.get("farthest_area_name")) == "", "空记录 → 0 / 空")
	print("\n[5] 工具态写档被拒（不会写真实存档/快照）")
	_set_areas(gs, ["suburb"], 1, "城郊")
	gs.call("record_area_reached", "oldtown", "旧城")
	_check(int(gs.get("farthest_area_order")) == 2, "内存里 record_area_reached 正常生效")
	var r: String = gs.call("_take_snapshot", "probe")
	_check(r == "", "工具态 _take_snapshot 返回空（不写快照）")
	_check(gs.call("restore_save_snapshot", "user://save_snapshots/__x__.json") == false, "工具态 restore_save_snapshot 直接拒绝")
	# 还原内存
	_set_areas(gs, saved["ua"], int(saved["fo"]), str(saved["fa"]))
	gs.set("run_kills", int(saved["rk"]))
	gs.set("current_area_name", str(saved["ca"]))
	gs.set("materials", int(saved["mat"]))
	var lv: Dictionary = gs.get("character_levels")
	lv.clear()
	for k in (saved["lvl"] as Dictionary).keys():
		lv[k] = saved["lvl"][k]
	gs.set("journey_wins", int(saved["jw"]))
	_finish()

func _finish() -> void:
	var sm: Node = null
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 地点进度与自愈验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
