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
	print("测试槽位 = ", _slot)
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
	var bad_path := "user://save_snapshots/snap_%s_broken.json" % _slot
	var bf := FileAccess.open(bad_path, FileAccess.WRITE)
	bf.store_string("{not json")
	bf.close()
	var dir_bak := ProjectSettings.globalize_path("user://save_snapshots")
	# 直接放在固定目录的坏文件不匹配槽位前缀规则（snap_<slot>_ 前缀 + 末尾 .json）→ 会进列表且 valid=false
	all = _sm.call("list_snapshots", _slot)
	var bad_entry: Dictionary = {}
	for it in all:
		if str((it as Dictionary)["file"]).find("broken") >= 0:
			bad_entry = it
	_check(not bad_entry.is_empty() and not bool(bad_entry["valid"]), "损坏文件在列表中标记 valid=false")
	_check((_sm.call("load_snapshot", bad_path) as Dictionary).is_empty(), "load_snapshot(损坏 JSON) 返回 {} 不崩")
	_check((_sm.call("load_snapshot", "user://save_snapshots/__nope__.json") as Dictionary).is_empty(), "不存在路径返回 {}")
	var w_bad := "user://save_snapshots/snap_%s_badshape.json" % _slot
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
	print("\n[6] 与 bak/bak2 轮转互不干扰")
	var n_before := (_sm.call("list_snapshots", _slot) as Array).size()
	_sm.call("save_safe", _mk(77), _slot)
	var n_after := (_sm.call("list_snapshots", _slot) as Array).size()
	_check(n_before == n_after, "普通 save_safe 不新增快照（%d → %d）" % [n_before, n_after])
	var cur: Dictionary = _sm.call("load_safe", _slot)
	_check(int(cur.get("materials", -1)) == 77, "主存档材料 = 77")
	var bak_now: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(bakp))
	_check(int(bak_now.get("materials", -1)) == 37, "bak 随 save_safe 轮转为 37（%d）" % int(bak_now.get("materials", -1)))

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 存档快照验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
