## 快照恢复「正常游玩路径」端到端验证（2026-12-16）
## 用法见 _shots/_run_quit_verify.ps1：外层先备份真实存档，跑完由外层还原并比对哈希。
## 本脚本模拟正常启动（tool_mode=false、no_persist=false）：经设置面板「存档快照」子页面两段确认，
## 恢复磁盘上一份测试快照（_live_quit.json，材料 111 / 测试甲），之后应看到：
##   1) 磁盘主存档立刻变为 快照内容，原主存档（材料 230）进入 bak
##   2) 0.9 秒后进程自行退出（由 settings_panel._freeze_and_quit 调 tree.quit()）
## 脚本不负责还原真实存档（进程会自行退出）；还原由外层 PowerShell 完成。
extends SceneTree

const SNAP_PATH := "user://save_snapshots/_live_quit.json"
var _gs: Node = null
var _sp: CanvasLayer = null
var _camp: Node = null
var _phase := 0
var _frames := 0
var _t_confirm := 0

func _initialize() -> void:
	_camp = null

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	_sp.call("_input", ev)

func _process(_delta: float) -> bool:
	_frames += 1
	if _phase == 0 and _frames == 2:
		# 安全闸：本脚本会临时打开真实存档写入（模拟正常游玩），必须显式带用户参数才允许运行；
		# 且外层必须先备份真实存档三件套与快照目录，跑完还原（见 docs/项目状态摘要.md）。
		if not OS.get_cmdline_user_args().has("--allow-live-restore"):
			print("QUITVERIFY_SKIPPED 需要 -- --allow-live-restore（并先备份真实存档）")
			quit(0)
			return true
		_gs = root.get_node_or_null("GameState")
		if _gs == null:
			print("QUITVERIFY_FAIL no GameState"); quit(2); return true
		# 写一份测试快照（材料 111）
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://save_snapshots"))
		var now_s := Time.get_unix_time_from_system()
		var data := {
			"version": 2, "materials": 111, "deaths": 0, "best_kills": 0,
			"character_levels": {"ash": 10}, "affinity": {}, "unlocked_story": [], "quests_done": [],
			"current_level": "level_outpost", "cleared_levels": [],
			"legend_weapon": {}, "farthest_area_name": "测试甲", "farthest_area_order": 2,
			"unlocked_areas": ["suburb", "oldtown"], "corpses": [], "journey_wins": 0,
			"inventory": {"capacity": 12, "items": [], "materials": {}, "weapons": [{}, {}]},
		}
		var wrapper := {"snapshot_version": 1, "slot": "main", "reason": "auto",
			"saved_at": int(now_s), "saved_at_ms": int(round(now_s * 1000.0)),
			"saved_at_text": "2026-12-16 17:00:00", "data": data}
		var f := FileAccess.open(SNAP_PATH, FileAccess.WRITE)
		f.store_string(JSON.stringify(wrapper, "\t")); f.close()
		print("QUITVERIFY snapshot written, main before = ", int(JSON.parse_string(FileAccess.get_file_as_string("user://save_main.json")).get("materials", -1)))
		# 模拟正常启动：允许写档、非工具模式
		_gs.set("tool_mode", false)
		_gs.set("no_persist", false)
		_camp = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
		root.add_child(_camp)
		_phase = 1
		return false
	if _phase == 1 and _frames == 12:
		var panels := get_nodes_in_group("settings_panel")
		if panels.size() == 0:
			print("QUITVERIFY_FAIL no settings panel"); quit(3); return true
		_sp = panels[0] as CanvasLayer
		_key(KEY_ESCAPE)
		for i in 3:
			_key(KEY_DOWN)
		_key(KEY_ENTER)
		print("QUITVERIFY view=", str(_sp.call("debug_state")["view"]), " real snaps=", int(_sp.call("debug_state")["snap_count"]))
		_sp.set("_snap_items", [{"path": SNAP_PATH, "valid": true, "reason": "auto",
			"saved_at_text": "2026-12-16 17:00:00", "materials": 111, "farthest_area_name": "测试甲", "farthest_area_order": 2}])
		_sp.set("_snap_sel", 0); _sp.set("_snap_confirm", ""); _sp.set("_snap_msg", "")
		_phase = 2
		return false
	if _phase == 2 and _frames == 16:
		_key(KEY_ENTER)
		print("QUITVERIFY first enter confirm=", str(_sp.call("debug_state")["snap_confirm"]) != "")
		_phase = 3
		return false
	if _phase == 3 and _frames == 20:
		_key(KEY_ENTER)
		_t_confirm = Time.get_ticks_msec()
		_phase = 4
		return false
	if _phase == 4:
		if _frames == 22:
			var st: Dictionary = _sp.call("debug_state")
			var main_now = JSON.parse_string(FileAccess.get_file_as_string("user://save_main.json"))
			print("QUITVERIFY msg=", str(st["snap_msg"]), " | disk main materials=", int(main_now.get("materials", -1)), " no_persist=", bool(_gs.get("no_persist")))
			# 恢复前自动留档：当前进度（材料 230）在恢复后必须能从某份快照完整取回——
			# 要么新写了一份 reason=before_restore 的快照，要么已有快照（内容相同不重复写，如启动时快照）就是它
			var d := DirAccess.open("user://save_snapshots")
			var recover := ""
			var rec_mats := -1
			var rec_far := ""
			var rec_reason := ""
			if d != null:
				d.list_dir_begin()
				var n := d.get_next()
				while n != "":
					if not d.current_is_dir() and n.begins_with("snap_main_") and n.ends_with(".json"):
						var w = JSON.parse_string(FileAccess.get_file_as_string("user://save_snapshots/" + n))
						if typeof(w) == TYPE_DICTIONARY:
							var wd: Dictionary = (w as Dictionary).get("data", {})
							# 只要「恢复前那一刻」的完整内容（材料 230 + 最远 家/6 + 灰烬 10）能从快照取回即可
							if int(wd.get("materials", -1)) == 230 and str(wd.get("farthest_area_name", "")) == "家" and int((wd.get("character_levels", {}) as Dictionary).get("ash", 0)) == 10:
								recover = n
								rec_mats = int(wd.get("materials", -1))
								rec_far = str(wd.get("farthest_area_name", ""))
								rec_reason = str((w as Dictionary).get("reason", ""))
								if rec_reason == "before_restore":
									break     # 优先报告新写的 before_restore
					n = d.get_next()
				d.list_dir_end()
			print("QUITVERIFY before-content recoverable snapshot=", recover, " reason=", rec_reason, " mats=", rec_mats, " farthest=", rec_far)
		if Time.get_ticks_msec() - _t_confirm > 4000:
			print("QUITVERIFY_FAIL game did not quit within 4s"); quit(4); return true
	return false
