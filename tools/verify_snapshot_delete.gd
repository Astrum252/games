## 快照删除安全校验验证（2026-12-17）
## 用法：Godot --headless --path D:\works\games --script res://tools\verify_snapshot_delete.gd
## 全部在隔离目录 user://_snaptest_del_* 里做（SaveManager.snapshot_dir 注入），真实 save_snapshots/ 与真实主存档都不碰。
##   1) SaveManager.delete_snapshot：存在→删掉；重复删→false；不存在→false
##   2) 安全性：别的 slot 前缀、目录本身、带 ../ 的路径、目录外合法文件名、空路径 → 全部拒绝且文件仍在
##   3) 损坏的同槽位 snap_<slot>_*.json 可以删除
##   4) 隔离目录里写入真实快照文件，验证删除只删那一份、其它快照与隔离主存档不受影响
##   5) GameState.delete_save_snapshot 在工具态下拒绝（不碰真实快照目录）
##   6) 真实快照目录在测试前后完全一致（逐文件哈希）
extends SceneTree

const SM_SCRIPT := "res://scripts/save_manager.gd"
var _errors: Array[String] = []
var _pass := 0
var _sm: Node = null

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _initialize() -> void:
	call_deferred("_run")

func _mk(mat: int) -> Dictionary:
	return {
		"version": 2, "materials": mat, "deaths": 0, "best_kills": 0,
		"character_levels": {"ash": 1}, "affinity": {}, "unlocked_story": [], "quests_done": [],
		"current_level": "level_outpost", "cleared_levels": [],
		"legend_weapon": {}, "farthest_area_name": "城郊", "farthest_area_order": 1,
		"unlocked_areas": ["suburb"], "corpses": [], "journey_wins": 0,
		"inventory": {"capacity": 12, "items": [], "materials": {}, "weapons": [{}, {}]},
	}

func _write_raw_snap(path: String, label: String) -> void:
	# 直接写一个包裹合法的快照（内容随意，仅用于删除测试）
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"snapshot_version": 1, "slot": "vtest_del", "reason": label, "saved_at": 1, "saved_at_ms": 1000, "saved_at_text": "2026-12-17 09:00:00", "data": _mk(5)}))
	f.close()

func _real_snap_hash() -> String:
	var out := ""
	var d := DirAccess.open("user://save_snapshots")
	if d == null:
		return "<no dir>"
	d.list_dir_begin()
	var names: Array[String] = []
	var n := d.get_next()
	while n != "":
		if not d.current_is_dir():
			names.append(n)
		n = d.get_next()
	d.list_dir_end()
	names.sort()
	for nm in names:
		out += nm + "=" + FileAccess.get_sha256("user://save_snapshots/" + nm) + ";"
	return out

func _run() -> void:
	_sm = (load(SM_SCRIPT) as GDScript).new()
	root.add_child(_sm)
	var slot := "vtest_del_%d_%d" % [Time.get_ticks_msec(), randi() % 100000]
	var dir := "user://_snaptest_%s" % slot
	_sm.set("snapshot_dir", dir)
	var real_before := _real_snap_hash()
	print("\n[1] 隔离目录准备")
	var abs_dir := ProjectSettings.globalize_path(dir)
	var mk := DirAccess.make_dir_recursive_absolute(abs_dir)
	_check(mk == OK or mk == ERR_ALREADY_EXISTS, "创建隔离快照目录 %s" % dir)
	_write_raw_snap(dir + "/snap_%s_a.json" % slot, "a")
	_write_raw_snap(dir + "/snap_%s_b.json" % slot, "b")
	_write_raw_snap(dir + "/snap_%s_broken.json" % slot, "broken")
	# 让 broken 真坏
	var bf := FileAccess.open(dir + "/snap_%s_broken.json" % slot, FileAccess.WRITE)
	bf.store_string("{broken json")
	bf.close()
	# 另一个槽位的快照 & 非快照文件（都必须在删除时被拒绝）
	_write_raw_snap(dir + "/snap_other_zz.json", "other")
	var nf := FileAccess.open(dir + "/not_a_snapshot.json", FileAccess.WRITE)
	nf.store_string("{}"); nf.close()
	_check(FileAccess.file_exists(dir + "/snap_%s_a.json" % slot), "测试快照 A 已写入")
	print("\n[2] 正常删除")
	var pa := dir + "/snap_%s_a.json" % slot
	var ok1: bool = _sm.call("delete_snapshot", pa, slot)
	_check(ok1 and not FileAccess.file_exists(pa), "delete_snapshot(A) 返回 true，文件已删")
	_check(_sm.call("delete_snapshot", pa, slot) == false, "重复删除返回 false")
	_check(_sm.call("delete_snapshot", dir + "/snap_%s_missing.json" % slot, slot) == false, "不存在的文件返回 false")
	print("\n[3] 安全性：拒绝删除非本槽位快照")
	var other := dir + "/snap_other_zz.json"
	_check(_sm.call("delete_snapshot", other, slot) == false and FileAccess.file_exists(other), "别的 slot（snap_other_）被拒且文件仍在")
	var noise := dir + "/not_a_snapshot.json"
	_check(_sm.call("delete_snapshot", noise, slot) == false and FileAccess.file_exists(noise), "不符合 snap_<slot>_*.json 命名的文件被拒")
	_check(_sm.call("delete_snapshot", dir, slot) == false and DirAccess.dir_exists_absolute(abs_dir), "传目录路径被拒、目录仍在")
	_check(_sm.call("delete_snapshot", "", slot) == false, "空路径返回 false")
	_check(_sm.call("delete_snapshot", "/etc/passwd.json", slot) == false, "绝对路径外部文件被拒（不会去删）")
	# 目录穿越：用户存档目录下的 save_main.json 不在快照目录里，绝不能删
	_check(_sm.call("delete_snapshot", "user://save_main.json", slot) == false and FileAccess.file_exists("user://save_main.json"), "user://save_main.json 被拒且真实主存档仍在")
	# 形状相同但在不同目录：user://save_snapshots/snap_<slot>_x.json（而本实例 snapshot_dir 是隔离目录）→ 不属于本实例目录，拒绝
	var real_shape := "user://save_snapshots/snap_%s_evil.json" % slot
	_check(_sm.call("delete_snapshot", real_shape, slot) == false and not FileAccess.file_exists(real_shape), "不在本实例快照目录内的同形文件名被拒")
	print("\n[4] 同槽位损坏快照可删；只删选中的那一份")
	var pb := dir + "/snap_%s_b.json" % slot
	var pc := dir + "/snap_%s_broken.json" % slot
	var before_count := (_sm.call("list_snapshots", slot) as Array).size()
	_check(_sm.call("delete_snapshot", pc, slot) == true and not FileAccess.file_exists(pc), "损坏的本槽位快照可被删除")
	_check(FileAccess.file_exists(pb), "删除损坏快照不影响同槽位的正常快照 B")
	_check((_sm.call("list_snapshots", slot) as Array).size() == before_count - 1, "delete_snapshot 后 list_snapshots 数量减 1（%d → %d）" % [before_count, before_count - 1])
	_check(not FileAccess.file_exists(pc) and FileAccess.file_exists(other) and FileAccess.file_exists(noise), "其它文件均未被误删")
	# 主存档（隔离目录用 save_safe 写入真实槽位文件）不受影响
	var main_slot := "vtest_delm_%d" % (randi() % 100000)
	_check(bool(_sm.call("save_safe", _mk(41), main_slot)), "隔离槽位主存档写入第 1 次（建立 bak）")
	var ok_main: bool = _sm.call("save_safe", _mk(42), main_slot)
	_check(ok_main, "隔离槽位主存档写入第 2 次（save_%s.json）" % main_slot)
	_check(_sm.call("delete_snapshot", pb, slot) == true and not FileAccess.file_exists(pb), "删除最后的快照 B")
	_check((_sm.call("list_snapshots", slot) as Array).is_empty(), "本槽位列表为空")
	var back_main: Dictionary = _sm.call("load_safe", main_slot)
	_check(int(back_main.get("materials", -1)) == 42, "删除快照不影响主存档（仍 42）")
	_check(FileAccess.file_exists("user://save_%s.bak.json" % main_slot), "主存档备份链仍在（bak 未受影响）")
	var bakd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://save_%s.bak.json" % main_slot))
	_check(int(bakd.get("materials", -1)) == 41, "bak 内容仍是删除快照前的上一版（材料 41）")
	print("\n[5] GameState.delete_save_snapshot 工具态拒绝")
	var gs := root.get_node("GameState")
	_check(bool(gs.get("no_persist")) and bool(gs.get("tool_mode")), "当前处于工具态")
	_check(gs.call("delete_save_snapshot", other) == false, "工具态 GameState.delete_save_snapshot 返回 false")
	_check(FileAccess.file_exists(other), "工具态调用后隔离目录里的快照文件仍在（未写盘）")
	print("\n[6] 真实快照目录未被触碰")
	_check(_real_snap_hash() == real_before, "真实 save_snapshots 目录逐文件 SHA256 与测试前一致")
	# 清理隔离产物
	_sm.call("delete_slot", main_slot)
	for f in ["snap_other_zz.json", "not_a_snapshot.json"]:
		var fp: String = dir + "/" + str(f)
		if FileAccess.file_exists(fp):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(fp))
	if DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.remove_absolute(abs_dir)
	_check(not DirAccess.dir_exists_absolute(abs_dir), "隔离快照目录已清理")
	_sm.queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 快照删除与安全校验验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
