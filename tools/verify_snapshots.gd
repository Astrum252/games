## 存档带时间戳轮转快照验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_snapshots.gd
## 全部在独立槽位（slot="vtest_snap_..."）上做，绝不碰玩家真实存档 main 与真实快照目录里的 main 文件。
##   1) snapshot：首次写出一份合法快照；内容未变时不重复写；内容变了才再写
##   2) 快照文件命名 snap_<slot>_<时间戳>_<reason>.json；包裹段有 snapshot_version/slot/reason/saved_at(_ms/_text)/data
##   3) list_snapshots 按时间从新到旧；reason/材料/最远地点等摘要正确
##   4) load_snapshot 对损坏 JSON、缺字段、坏 data 返回 {}，不崩
##   5) max_keep：超过上限只留最新 N 份（最旧的被删）
##   6) restore_snapshot：主存档恢复成快照内容，恢复前的主存档仍保留在 bak 里（可再读回）；快照文件不被删除/改动
##   7) 与 bak/bak2 轮转互不干扰：save_safe 照常轮转，快照数不变
##   8) 测试结束清理所有测试槽位与测试快照，不残留、不影响真实 main
extends SceneTree

const SM_SCRIPT := "res://scripts/save_manager.gd"
var _errors: Array[String] = []
var _pass := 0
var _sm: Node = null
var _slot := ""
var _snap_dir := ""

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _mk(mat: int, order: int = 1, name: String = "城郊") -> Dictionary:
	return {
		"version": 2, "materials": mat, "deaths": 0, "best_kills": 0,
		"character_levels": {"ash": 1}, "affinity": {}, "unlocked_story": [], "quests_done": [],
		"current_level": "level_outpost", "cleared_levels": [],
		"legend_weapon": {}, "farthest_area_name": name, "farthest_area_order": order,
		"unlocked_areas": ["suburb"], "corpses": [], "journey_wins": 0,
		"inventory": {"capacity": 12, "items": [], "materials": {}, "weapons": [{}, {}]},
	}

func _run() -> void:
	_sm = (load(SM_SCRIPT) as GDScript).new()
	root.add_child(_sm)
	_slot = "vtest_snap_%d_%d" % [Time.get_ticks_msec(), randi() % 100000]
	# 完全隔离：快照目录也改用本次测试专属的临时目录 user://_snaptest_<slot>（不碰真实 save_snapshots/）
	_snap_dir = "user://_snaptest_%s" % _slot
	_sm.set("snapshot_dir", _snap_dir)
	print("测试槽位 = ", _slot, "  快照目录 = ", _snap_dir)
	await _test_all()
	_cleanup()
	_sm.queue_free()
	await process_frame
	_finish()

func _cleanup() -> void:
	if _sm == null:
		return
	_sm.call("delete_slot", _slot)
	_sm.call("delete_snapshots", _slot)
	# 删掉隔离快照目录本身（空目录）
	var absd := ProjectSettings.globalize_path(_snap_dir)
	if DirAccess.dir_exists_absolute(absd):
		DirAccess.remove_absolute(absd)

func _test_all() -> void:
	print("\n[1] 生成快照")
	var ok1: bool = _sm.call("save_safe", _mk(10), _slot)
	_check(ok1, "save_safe 写入测试槽位主存档")
	var p1: String = _sm.call("snapshot", _slot, "first")
	_check(p1 != "", "首次 snapshot 返回路径（%s）" % p1)
	_check(FileAccess.file_exists(p1), "快照文件已落盘")
	_check(FileAccess.get_file_as_string(p1).find("\"snapshot_version\"") >= 0, "含 snapshot_version")
	_check(p1.get_file().begins_with("snap_%s_" % _slot) and p1.get_file().ends_with("_first.json"), "命名 snap_<slot>_<时间戳>_<reason>.json（%s）" % p1.get_file())
	# 内容未变：不重复写
	var p_dup: String = _sm.call("snapshot", _slot, "again")
	_check(p_dup == "", "内容未变时不重复写（返回空串）")
	var all: Array = _sm.call("list_snapshots", _slot)
	_check(all.size() == 1, "快照数仍为 1（%d）" % all.size())
	var e: Dictionary = all[0]
	_check(bool(e["valid"]) and int(e["materials"]) == 10 and str(e["farthest_area_name"]) == "城郊" and int(e["farthest_area_order"]) == 1, "列表摘要正确（材料 %d / 最远 %s）" % [int(e["materials"]), str(e["farthest_area_name"])])
	_check(str(e["reason"]) == "first" and int(e["saved_at"]) > 0 and int(e["saved_at_ms"]) > 0 and str(e["saved_at_text"]) != "", "列表含 reason/时间戳（%s, %s）" % [str(e["reason"]), str(e["saved_at_text"])])
	var d1: Dictionary = _sm.call("load_snapshot", p1)
	_check(int(d1.get("materials", -1)) == 10 and str(d1.get("farthest_area_name", "")) == "城郊", "load_snapshot 读回迁移后的数据")
	print("\n[2] 内容变化 → 新快照 + 顺序")
	_sm.call("save_safe", _mk(22, 2, "旧城"), _slot)
	var p2: String = _sm.call("snapshot", _slot, "second")
	_check(p2 != "" and p2 != p1, "内容变化后写出第 2 份（%s）" % p2.get_file())
	all = _sm.call("list_snapshots", _slot)
	_check(all.size() == 2, "快照数 = 2（%d）" % all.size())
	_check(str((all[0] as Dictionary)["path"]) == p2 and str((all[1] as Dictionary)["path"]) == p1, "列表按时间从新到旧（第 1 项为第 2 份）")
	_check(int((all[0] as Dictionary)["saved_at_ms"]) >= int((all[1] as Dictionary)["saved_at_ms"]), "saved_at_ms 非递增（新 ≥ 旧）")
	_check(int((all[0] as Dictionary)["materials"]) == 22 and str((all[0] as Dictionary)["farthest_area_name"]) == "旧城", "最新快照摘要 = 旧城 / 22")
	print("\n[3] 损坏与非法快照")
	var bad_path := _snap_dir + "/snap_%s_broken.json" % _slot
	var bf := FileAccess.open(bad_path, FileAccess.WRITE)
	bf.store_string("{not json")
	bf.close()
	var dir_bak := ProjectSettings.globalize_path(_snap_dir)
	# 直接放在固定目录的坏文件不匹配槽位前缀规则（snap_<slot>_ 前缀 + 末尾 .json）→ 会进列表且 valid=false
	all = _sm.call("list_snapshots", _slot)
	var bad_entry: Dictionary = {}
	for it in all:
		if str((it as Dictionary)["file"]).find("broken") >= 0:
			bad_entry = it
	_check(not bad_entry.is_empty() and not bool(bad_entry["valid"]), "损坏文件在列表中标记 valid=false")
	_check((_sm.call("load_snapshot", bad_path) as Dictionary).is_empty(), "load_snapshot(损坏 JSON) 返回 {} 不崩")
	_check((_sm.call("load_snapshot", _snap_dir + "/__nope__.json") as Dictionary).is_empty(), "不存在路径返回 {}")
	var w_bad := _snap_dir + "/snap_%s_badshape.json" % _slot
	var wf := FileAccess.open(w_bad, FileAccess.WRITE)
	wf.store_string(JSON.stringify({"snapshot_version": 1, "slot": _slot, "data": {"materials": 5}}))
	wf.close()
	_check((_sm.call("load_snapshot", w_bad) as Dictionary).is_empty(), "data 缺必需字段（version/inventory）返回 {}")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(w_bad))
	# 用清单里删除干净后数量回到 2
	var cnt_after := (_sm.call("list_snapshots", _slot) as Array).size()
	_check(cnt_after == 2, "清理坏文件后列表回到 2（%d）" % cnt_after)
	print("\n[4] max_keep 保留上限")
	# 连续写 9 个不同内容，max_keep=3 → 只剩最新 3 份
	for i in range(30, 39):
		_sm.call("save_safe", _mk(i, 1 + (i - 30) % 6, "测"), _slot)
		_sm.call("snapshot", _slot, "k%d" % i, 3)
	all = _sm.call("list_snapshots", _slot)
	_check(all.size() == 3, "max_keep=3：只剩 3 份（%d）" % all.size())
	_check(int((all[0] as Dictionary)["materials"]) == 38 and int((all[2] as Dictionary)["materials"]) == 36, "保留的是最新 3 份（%d..%d）" % [int((all[2] as Dictionary)["materials"]), int((all[0] as Dictionary)["materials"])])
	_check(str((all[0] as Dictionary)["reason"]) == "k38" and str((all[2] as Dictionary)["reason"]) == "k36", "最新 reason=k38 / 最旧保留 k36")
	print("\n[5] 恢复快照")
	# 当前主存档是 38；恢复到「k37」那份（材料 37）
	var target_path := ""
	for it in all:
		if str((it as Dictionary)["reason"]) == "k37":
			target_path = str((it as Dictionary)["path"])
		# restore 会对它做一次 save_safe：当前主文件进 bak（内容 38）
	var before_main_ms := int((_sm.call("load_safe", _slot) as Dictionary).get("materials", -1))
	_check(before_main_ms == 38, "恢复前主存档材料 = 38（%d）" % before_main_ms)
	var okr: bool = _sm.call("restore_snapshot", target_path, _slot)
	_check(okr, "restore_snapshot 返回 true")
	var after_main: Dictionary = _sm.call("load_safe", _slot)
	_check(int(after_main.get("materials", -1)) == 37, "恢复后主存档材料 = 37（%d）" % int(after_main.get("materials", -1)))
	var bak: Dictionary = _sm.call("load_snapshot" if false else "load_safe", _slot)
	# 用只读方式确认 bak 文件内容 = 恢复前的 38
	var bakp := "user://save_%s.bak.json" % _slot
	var bakd: Dictionary = {}
	if FileAccess.file_exists(bakp):
		bakd = JSON.parse_string(FileAccess.get_file_as_string(bakp))
	_check(int(bakd.get("materials", -1)) == 38, "恢复前的当前存档留在 bak 里（%d）" % int(bakd.get("materials", -1)))
	var p37_after: Dictionary = _sm.call("load_snapshot", target_path)
	_check(int(p37_after.get("materials", -1)) == 37, "快照文件本身未被改动（仍为 37）")
	_check(_sm.call("restore_snapshot", "user://save_snapshots/__nope__.json", _slot) == false, "恢复不存在的快照返回 false，不崩")
	_check(int((_sm.call("load_safe", _slot) as Dictionary).get("materials", -1)) == 37, "恢复失败后主存档未被破坏（仍 37）")
	# 恢复前自动留档：上一步恢复时当前主存档(38)与最新快照 k38(38) 内容相同 → 不重复写 before_restore
	all = _sm.call("list_snapshots", _slot)
	var n_br_same := 0
	for it_s in all:
		if str((it_s as Dictionary)["reason"]) == "before_restore":
			n_br_same += 1
	_check(n_br_same == 0 and all.size() == 3, "当前内容已是最新快照时不重复写 before_restore（%d 份，总数 %d）" % [n_br_same, all.size()])
	print("\n[5b] 恢复前自动留档（当前内容与最新快照不同时）")
	# 找 k36 的路径（此时列表：k38 / k37 / k36）
	var k36_path := ""
	var k38_path := ""
	for it_k in all:
		if str((it_k as Dictionary)["reason"]) == "k36":
			k36_path = str((it_k as Dictionary)["path"])
		if str((it_k as Dictionary)["reason"]) == "k38":
			k38_path = str((it_k as Dictionary)["path"])
	_check(k36_path != "" and k38_path != "", "拿到 k36 / k38 快照路径")
	# 当前主存档改成 55（与最新快照 k38=38 不同），再恢复到 k36(36)
	_sm.call("save_safe", _mk(55, 2, "测五"), _slot)
	var okr2: bool = _sm.call("restore_snapshot", k36_path, _slot)
	_check(okr2 and int((_sm.call("load_safe", _slot) as Dictionary).get("materials", -1)) == 36, "恢复到 k36 成功，主存档材料 = 36")
	all = _sm.call("list_snapshots", _slot)
	var br_items: Array = []
	for it_b in all:
		if str((it_b as Dictionary)["reason"]) == "before_restore":
			br_items.append(it_b)
	_check(br_items.size() == 1, "自动多出一份 before_restore 快照（%d 份）" % br_items.size())
	if br_items.size() >= 1:
		var brp := str((br_items[0] as Dictionary)["path"])
		var brd: Dictionary = _sm.call("load_snapshot", brp)
		_check(int(brd.get("materials", -1)) == 55 and str(brd.get("farthest_area_name", "")) == "测五", "before_restore 内容 = 恢复前的当前主存档（材料 55 / 测五）")
		_check(int((br_items[0] as Dictionary)["materials"]) == 55, "before_restore 列表摘要显示材料 55")
		# 注意：before_restore 由 restore_snapshot 以默认上限（生产值 16）写入，不受本测试对 k 系列用的 max_keep=3 影响
		_check(all.size() == 4, "新增 1 份 before_restore 后共 4 份（%d）" % all.size())
		_check(not (_sm.call("load_snapshot", k36_path) as Dictionary).is_empty(), "原 k36 快照未被误删")
		var bak_mid: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://save_%s.bak.json" % _slot))
		_check(int(bak_mid.get("materials", -1)) == 55, "恢复前的 55 同时进了 bak（%d）" % int(bak_mid.get("materials", -1)))
		# 再从 before_restore 退回 55：恢复前当前 36 又会留一份 before_restore
		var ok_back: bool = _sm.call("restore_snapshot", brp, _slot)
		_check(ok_back and int((_sm.call("load_safe", _slot) as Dictionary).get("materials", -1)) == 55, "从 before_restore 快照退回 55 成功")
		all = _sm.call("list_snapshots", _slot)
		var n_br2 := 0
		var br36 := false
		for it_c in all:
			if str((it_c as Dictionary)["reason"]) == "before_restore":
				n_br2 += 1
				var dd_c: Dictionary = _sm.call("load_snapshot", str((it_c as Dictionary)["path"]))
				if int(dd_c.get("materials", -1)) == 36:
					br36 = true
		_check(n_br2 == 2 and all.size() == 5, "第二次恢复又留了一份（共 2 份 before_restore，总数 5，实际 before_restore=%d / 总数=%d）" % [n_br2, all.size()])
		_check(br36, "新留的 before_restore 内容为第二次恢复前的当前主存档（材料 36）")
	var cnt_before_bad := (_sm.call("list_snapshots", _slot) as Array).size()
	_check(_sm.call("restore_snapshot", _snap_dir + "/__nope__.json", _slot) == false, "恢复不存在的快照返回 false")
	_check((_sm.call("list_snapshots", _slot) as Array).size() == cnt_before_bad, "恢复失败时不会新增 before_restore 快照")
	print("\n[6] 与 bak/bak2 轮转互不干扰")
	var n_before := (_sm.call("list_snapshots", _slot) as Array).size()
	_sm.call("save_safe", _mk(77), _slot)
	var n_after := (_sm.call("list_snapshots", _slot) as Array).size()
	_check(n_before == n_after, "普通 save_safe 不新增快照（%d → %d）" % [n_before, n_after])
	var cur: Dictionary = _sm.call("load_safe", _slot)
	_check(int(cur.get("materials", -1)) == 77, "主存档材料 = 77")
	var bak_now: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(bakp))
	_check(int(bak_now.get("materials", -1)) == 55, "bak 随 save_safe 轮转为 55（%d）" % int(bak_now.get("materials", -1)))

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 存档快照验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
