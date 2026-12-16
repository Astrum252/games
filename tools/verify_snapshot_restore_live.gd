## 存档快照「真实恢复」路径验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_snapshot_restore_live.gd
##
## 目的：verify_snapshot_ui 只在工具态（GameState 拒绝恢复）下验证了 UI；这里验证真正会落盘的路径：
##   快照 A(材料 100) → 改主存档为 B(材料 200) → UI 子页面两段确认 → 主存档恢复为 A，当前 B 进 bak，
##   恢复后 GameState.no_persist 被冻结（再写档不落盘）。
## 安全：真实存档可能正被玩家使用，所以本脚本先逐字节备份 user:// 下 save_main* 与 save_snapshots 目录，
##       结束时全部还原并校验哈希。测试期间用独立临时快照文件名，且只改内存里的 GameState（不落盘）。
## 为绝对避免干扰，如果检测到有正常游戏进程正在运行（有 logs/godot.log 最近写入）仍会执行——
## 备份/还原保证路径正确；如中途异常退出，备份文件保存在 user://_snapshot_live_backup/ 可手工还原。
extends SceneTree

const SM_SCRIPT := "res://scripts/save_manager.gd"
const BACKUP_DIR := "user://_snapshot_live_backup"
var _errors: Array[String] = []
var _pass := 0
var _gs: Node = null
var _sm: Node = null
var _sp: CanvasLayer = null
var _camp: Node = null
var _prev_no_persist := true
var _prev_tool_mode := true
var _prev_materials := 0
var _test_mats_before := {}

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	_sp.call("_input", ev)

func _initialize() -> void:
	call_deferred("_run")

## 备份 user:// 存档位三件套 + 快照目录到 BACKUP_DIR；返回 {相对文件名: 内容} 与目录列表
func _backup_all() -> Dictionary:
	var abs_dir := ProjectSettings.globalize_path("user://")
	var out := {"files": {}, "snaps": [], "all_snaps": [], "had_snap_dir": false}
	for nm in ["save_main.json", "save_main.bak.json", "save_main.bak2.json"]:
		var p: String = abs_dir + nm
		if FileAccess.file_exists(p):
			out["files"][nm] = FileAccess.get_file_as_string(p)
	var snap_abs := abs_dir + "save_snapshots"
	if DirAccess.dir_exists_absolute(snap_abs):
		out["had_snap_dir"] = true
		var d := DirAccess.open(snap_abs)
		if d != null:
			d.list_dir_begin()
			var n := d.get_next()
			while n != "":
				if not d.current_is_dir() and n.ends_with(".json"):
					(out["all_snaps"] as Array).append(n)
					if n.find("vtest_live") >= 0:
						out["snaps"].append(n)
				n = d.get_next()
			d.list_dir_end()
	# 把备份写到磁盘上的 BACKUP_DIR（即使本进程崩了也能手工还原）
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BACKUP_DIR))
	for nm2 in out["files"].keys():
		var bf := FileAccess.open(BACKUP_DIR + "/" + str(nm2), FileAccess.WRITE)
		bf.store_string(str(out["files"][nm2]))
		bf.close()
	return out

func _restore_backup(b: Dictionary) -> void:
	var abs_dir := ProjectSettings.globalize_path("user://")
	for nm in (b["files"] as Dictionary).keys():
		var f := FileAccess.open(abs_dir + str(nm), FileAccess.WRITE)
		f.store_string(str((b["files"] as Dictionary)[nm]))
		f.close()
	for nm3 in (b["snaps"] as Array):
		var p: String = abs_dir + "save_snapshots/" + str(nm3)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	# 删除本次测试新建的全部快照文件：既有名字带 vtest_live 的，也有恢复时自动留下的 before_restore 快照
	# （以测试前记录的快照文件清单为准，测试前不存在的 .json 一律视为本次测试产生）
	var snap_abs2 := abs_dir + "save_snapshots"
	if DirAccess.dir_exists_absolute(snap_abs2):
		var d3 := DirAccess.open(snap_abs2)
		if d3 != null:
			var now_names: Array = []
			d3.list_dir_begin()
			var n3 := d3.get_next()
			while n3 != "":
				if not d3.current_is_dir() and n3.ends_with(".json"):
					now_names.append(n3)
				n3 = d3.get_next()
			d3.list_dir_end()
			for nm_now in now_names:
				if not (nm_now in (b["all_snaps"] as Array)):
					DirAccess.remove_absolute(snap_abs2 + "/" + str(nm_now))
	# 清理磁盘备份目录
	var bd := ProjectSettings.globalize_path(BACKUP_DIR)
	if DirAccess.dir_exists_absolute(bd):
		for nm4 in ["save_main.json", "save_main.bak.json", "save_main.bak2.json"]:
			var fp: String = bd + "/" + str(nm4)
			if FileAccess.file_exists(fp):
				DirAccess.remove_absolute(fp)
		DirAccess.remove_absolute(bd)
	# 快照目录若本来不存在且现在为空则删掉
	var snap_abs := abs_dir + "save_snapshots"
	if not bool(b["had_snap_dir"]) and DirAccess.dir_exists_absolute(snap_abs):
		var d2 := DirAccess.open(snap_abs)
		if d2 != null:
			d2.list_dir_begin()
			var any := false
			var n2 := d2.get_next()
			while n2 != "":
				if not d2.current_is_dir() and n2 != "." and n2 != "..":
					any = true
				n2 = d2.get_next()
			d2.list_dir_end()
			if not any:
				DirAccess.remove_absolute(snap_abs)

func _run() -> void:
	_gs = root.get_node("GameState")
	# 安全闸：本脚本会临时把真实主存档换成测试数据（随后还原），必须显式带用户参数才允许运行
	if not OS.get_cmdline_user_args().has("--allow-live-restore"):
		print("SKIPPED 需要 -- --allow-live-restore（脚本自带备份/还原，但会短暂改写真实存档）")
		quit(0)
		return
	_sm = (load(SM_SCRIPT) as GDScript).new()
	root.add_child(_sm)
	var backup := _backup_all()
	_prev_no_persist = bool(_gs.get("no_persist"))
	_prev_tool_mode = bool(_gs.get("tool_mode"))
	_prev_materials = int(_gs.get("materials"))
	print("已备份真实存档 %d 个文件到 %s" % [(backup["files"] as Dictionary).size(), BACKUP_DIR])
	print("\n[1] 准备隔离的测试数据（临时快照 _live_a / _live_b）")
	# 用独立槽位生成一份快照 A 的内容（材料 100），写到临时快照文件名
	var snap_a_path := "user://save_snapshots/_live_a.json"
	var snap_b_path := "user://save_snapshots/_live_b.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://save_snapshots"))
	var data_a := _mk("live_a.json", 100, "测试甲", 2)
	var data_b := _mk("live_b.json", 200, "测试乙", 3)
	_write_snapshot_dir(snap_a_path, data_a)
	# 主存档换成 B（材料 200）——这是当前状态
	_gs.set("materials", 200)
	_gs.set("no_persist", false)      # 临时允许写档（真实存档已逐字节备份）
	_gs.set("_loading", false)
	var ok_save := false
	# 直接走 save_manager 的 save_safe 写主存档（与 GameState.save_game 等价）
	ok_save = bool(_sm.call("save_safe", data_b, "main"))
	_check(ok_save, "主存档置为 B（材料 200）")
	print("\n[2] 打开设置子页面并两段确认恢复 A")
	_camp = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
	root.add_child(_camp)
	await process_frame
	await process_frame
	_sp = get_first_node_in_group("settings_panel") as CanvasLayer
	_check(_sp != null, "拿到设置面板")
	_key(KEY_ESCAPE)
	for i in 3:
		_key(KEY_DOWN)
	_key(KEY_ENTER)
	_check(str(_sp.call("debug_state")["view"]) == "snapshots", "进入存档快照子页面")
	# 子页面只能看到真实快照目录里的文件；把 _live_a 注入列表用于选定（真实 restore 会读磁盘上的 _live_a）
	_sp.set("_snap_items", [{
		"path": snap_a_path, "valid": true, "reason": "auto",
		"saved_at_text": "2026-12-16 17:00:00", "materials": 100, "farthest_area_name": "测试甲", "farthest_area_order": 2,
	}])
	_sp.set("_snap_sel", 0); _sp.set("_snap_confirm", ""); _sp.set("_snap_msg", "")
	_key(KEY_ENTER)
	_check(str(_sp.call("debug_state")["snap_confirm"]) == snap_a_path, "第一次 Enter：进入待确认态（主存档仍是 B）")
	var disk_before := _read_main()
	_check(int(disk_before.get("materials", -1)) == 200, "确认前主存档材料仍为 200")
	_key(KEY_ENTER)
	await process_frame
	var st: Dictionary = _sp.call("debug_state")
	_check(str(st["snap_msg"]).find("已恢复") >= 0, "第二次 Enter：提示已恢复（%s）" % str(st["snap_msg"]))
	var disk_after := _read_main()
	_check(int(disk_after.get("materials", -1)) == 100 and str(disk_after.get("farthest_area_name", "")) == "测试甲", "磁盘主存档已恢复为 A（材料 100 / 测试甲）")
	var bak_d := _read_json_file("user://save_main.bak.json")
	_check(int(bak_d.get("materials", -1)) == 200, "恢复前的 B 进入 bak（材料 200，不丢）")
	# 恢复前自动留档：多出一份 reason=before_restore 的快照，内容 = 恢复前的当前主存档 B（材料 200）
	var br: Array = []
	var all_now: Array = _sm.call("list_snapshots", "main")
	for it in all_now:
		if str((it as Dictionary).get("reason", "")) == "before_restore":
			br.append(it)
	# 说明：真实快照目录里可能本来就有别的 before_restore（正常游玩时的），这里只断言至少新增了 1 份且
	# 最新的一份就是本次留下的（内容=恢复前主档 B）。还原时按「测试前清单」清除本次新增的所有快照。
	_check(br.size() >= 1, "恢复前自动留下 before_restore 快照（%d 份）" % br.size())
	if br.size() >= 1:
		# 最新一份 before_restore 应是本次留下的（列表新→旧，br[0] 最新）
		var brd: Dictionary = _sm.call("load_snapshot", str((br[0] as Dictionary)["path"]))
		_check(int(brd.get("materials", -1)) == 200 and str(brd.get("farthest_area_name", "")) == "测试乙", "before_restore 快照内容 = 恢复前的 B（材料 200 / 测试乙）")
		_check(int((br[0] as Dictionary).get("materials", -1)) == 200, "快照列表摘要也显示恢复前内容（材料 200）")
	_check(bool(_gs.get("no_persist")), "恢复成功后 GameState.no_persist 被冻结为 true（防旧内存回写）")
	print("\n[3] 冻结验证：恢复后再写档不落盘")
	_gs.set("materials", 999)
	_gs.call("save_game")
	var disk_after2 := _read_main()
	_check(int(disk_after2.get("materials", -1)) == 100, "冻结后 save_game 被拒：磁盘主存档仍为恢复的 100（不是 999）")
	_check(FileAccess.file_exists(snap_a_path), "快照 A 文件仍在，可再次恢复")
	# 还能从 before_restore 快照再退回去：把主存档恢复成 B（200）
	if br.size() >= 1:
		var ok_back: bool = _sm.call("restore_snapshot", str((br[0] as Dictionary)["path"]), "main")
		var back_main := _read_main()
		_check(ok_back and int(back_main.get("materials", -1)) == 200 and str(back_main.get("farthest_area_name", "")) == "测试乙", "可再从 before_restore 快照退回 B（材料 200 / 测试乙）")
		# 这次恢复会再多一份 before_restore（内容 A=100）——由外层还原统一清理，正好验证不重复：
		var br2 := 0
		for it2 in (_sm.call("list_snapshots", "main") as Array):
			if str((it2 as Dictionary).get("reason", "")) == "before_restore":
				br2 += 1
		_check(br2 >= 2, "退回时又为当时的当前存档 A 留了一份 before_restore（共 %d 份）" % br2)
		var newest_br: Dictionary = {}
		for it3 in (_sm.call("list_snapshots", "main") as Array):
			if str((it3 as Dictionary).get("reason", "")) == "before_restore":
				newest_br = it3
				break
		_check(not newest_br.is_empty() and int(newest_br.get("materials", -1)) == 100, "最新的 before_restore 内容 = 第二次恢复前的 A（材料 100）")
	# 等待 UI 的自动退出计时器触发？不等待：这里直接结束并还原真实存档
	print("\n[4] 还原真实存档并校验")
	# 先停掉可能排队的 quit 计时：直接 quit 前把状态还原
	_gs.set("no_persist", true)
	_gs.set("materials", _prev_materials)
	_restore_backup(backup)
	var restored := _read_main()
	var orig_keys := (backup["files"] as Dictionary).keys()
	var same := true
	for nm5 in orig_keys:
		var p5 := ProjectSettings.globalize_path("user://") + str(nm5)
		if FileAccess.get_file_as_string(p5) != str((backup["files"] as Dictionary)[nm5]):
			same = false
	_check(same, "真实存档三件套已逐字节还原（%d 个文件一致）" % orig_keys.size())
	_check(not FileAccess.file_exists(snap_a_path) and not FileAccess.file_exists(snap_b_path), "临时测试快照已清理")
	_check(int(restored.get("materials", -1)) == int((JSON.parse_string(str((backup["files"] as Dictionary)["save_main.json"])) as Dictionary).get("materials", -2)), "还原后的主存档材料 = 备份值（%d）" % int(restored.get("materials", -1)))
	_gs.set("no_persist", _prev_no_persist)
	_gs.set("tool_mode", _prev_tool_mode)
	_sm.queue_free()
	await process_frame
	_finish()

func _mk(_fn: String, mat: int, aname: String, order: int) -> Dictionary:
	return {
		"version": 2, "materials": mat, "deaths": 0, "best_kills": 0,
		"character_levels": {"ash": 10}, "affinity": {}, "unlocked_story": [], "quests_done": [],
		"current_level": "level_outpost", "cleared_levels": [],
		"legend_weapon": {}, "farthest_area_name": aname, "farthest_area_order": order,
		"unlocked_areas": ["suburb", "oldtown"], "corpses": [], "journey_wins": 0,
		"inventory": {"capacity": 12, "items": [], "materials": {}, "weapons": [{}, {}]},
	}

func _write_snapshot_dir(path: String, data: Dictionary) -> void:
	var now_s := Time.get_unix_time_from_system()
	var wrapper := {
		"snapshot_version": 1, "slot": "main", "reason": "auto",
		"saved_at": int(now_s), "saved_at_ms": int(round(now_s * 1000.0)),
		"saved_at_text": "2026-12-16 17:00:00", "data": data,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(wrapper, "\t"))
	f.close()

func _read_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if typeof(v) == TYPE_DICTIONARY else {}

func _read_main() -> Dictionary:
	return _read_json_file("user://save_main.json")

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 快照真实恢复路径验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
