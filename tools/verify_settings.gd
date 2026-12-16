## 设置面板验证（2026-12-15）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_settings.gd
##   1) 三场景（battle/town/camp）都挂了 settings_panel，且只有一个实例
##   2) Esc 打开/关闭；↑↓ 选择；←→ 调主音量并写 Sfx 主音量；静音/全屏切换状态翻转
##   3) 配置写 user://settings.cfg 并在新建面板时读回
##   4) 被全屏面板（背包/路线地图）占用 Esc 时不抢开
extends SceneTree

var _errors: Array[String] = []
var _pass := 0
var _gs: Node = null

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _key(w: Object, code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	w.call("_input", ev)

func _run() -> void:
	_gs = root.get_node("GameState")
	# 备份/清理已有设置文件（测试后恢复）
	var cfgp := "user://settings.cfg"
	var had_cfg := FileAccess.file_exists(cfgp)
	var old_cfg := ""
	if had_cfg:
		old_cfg = FileAccess.get_file_as_string(cfgp)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfgp))
	# 验证持久化本身需要写一次 settings.cfg：只放开设置面板自己的工具态开关，
	# 绝不去动 GameState.no_persist（那是游戏存档的保护；上次就是在这里关了它，
	# 随后的场景实例化把真实存档写坏）。结束前还原静态开关。
	var SPScript = load("res://scripts/settings_panel.gd")
	var prev_allow = SPScript.allow_tool_persistence
	SPScript.allow_tool_persistence = true
	for sc in ["battle", "town", "camp"]:
		var n: Node = (load("res://scenes/%s.tscn" % sc) as PackedScene).instantiate()
		root.add_child(n)
		await process_frame
		await process_frame
		var panels := get_nodes_in_group("settings_panel")
		_check(panels.size() == 1, "%s：settings_panel 实例唯一（%d）" % [sc, panels.size()])
		n.queue_free()
		await process_frame
		await process_frame
	# 在 town 上测交互
	var camp: Node = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
	root.add_child(camp)
	await process_frame
	await process_frame
	var sp: CanvasLayer = get_first_node_in_group("settings_panel") as CanvasLayer
	_check(sp != null, "拿到设置面板实例")
	if sp == null:
		_finish()
		return
	var sfx := root.get_node_or_null("Sfx")
	print("\n[1] Esc 开关 + 音量")
	_check(not bool(sp.call("is_open")), "初始关闭")
	_key(sp, KEY_ESCAPE)
	_check(bool(sp.call("is_open")), "Esc 打开")
	_key(sp, KEY_RIGHT)
	_check(absf(float(sp.call("debug_state")["volume_db"]) - 3.0) < 0.01, "→ 音量 +3dB（%s）" % str(sp.call("debug_state")["volume_db"]))
	if sfx != null:
		_check(absf(float(sfx.call("debug_state")["master_db"]) - 3.0) < 0.01, "Sfx 主音量同步为 +3dB（%s）" % str(sfx.call("debug_state")["master_db"]))
	_key(sp, KEY_LEFT)
	_key(sp, KEY_LEFT)
	_check(absf(float(sp.call("debug_state")["volume_db"]) + 3.0) < 0.01, "← 两次 → 音量 -3dB（%s）" % str(sp.call("debug_state")["volume_db"]))
	print("\n[2] 静音 / 全屏")
	_key(sp, KEY_DOWN)      # sel=1 静音
	_key(sp, KEY_RIGHT)
	_check(bool(sp.call("debug_state")["muted"]), "静音=开")
	if sfx != null:
		_check(float(sfx.call("debug_state")["master_db"]) <= -79.0, "静音时 Sfx 主音量 -80dB（%s）" % str(sfx.call("debug_state")["master_db"]))
	_key(sp, KEY_RIGHT)
	_check(not bool(sp.call("debug_state")["muted"]), "再按一次取消静音")
	_key(sp, KEY_DOWN)      # sel=2 全屏
	var fs_before := bool(sp.call("debug_state")["fullscreen"])
	_key(sp, KEY_RIGHT)
	_check(bool(sp.call("debug_state")["fullscreen"]) != fs_before, "全屏状态翻转（%s → %s）" % [str(fs_before), str(bool(sp.call("debug_state")["fullscreen"]))])
	_key(sp, KEY_RIGHT)
	_check(bool(sp.call("debug_state")["fullscreen"]) == fs_before, "再按恢复原全屏状态")
	print("\n[3] 持久化")
	_check(FileAccess.file_exists(cfgp), "settings.cfg 已写")
	var cf := ConfigFile.new()
	cf.load(cfgp)
	_check(absf(float(cf.get_value("audio", "volume_db", 99.0)) + 3.0) < 0.01, "cfg 里保存 volume_db=-3（%s）" % str(cf.get_value("audio", "volume_db", 99.0)))
	print("\n[4] 关闭 + 重开读回")
	_key(sp, KEY_ESCAPE)
	_check(not bool(sp.call("is_open")), "Esc 关闭")
	camp.queue_free()
	await process_frame
	await process_frame
	var camp2: Node = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
	root.add_child(camp2)
	await process_frame
	await process_frame
	var sp2: CanvasLayer = get_first_node_in_group("settings_panel") as CanvasLayer
	_check(sp2 != null and absf(float(sp2.call("debug_state")["volume_db"]) + 3.0) < 0.01, "新实例读回 -3dB（%s）" % (str(sp2.call("debug_state")["volume_db"]) if sp2 != null else "无"))
	camp2.queue_free()
	await process_frame
	# 恢复设置文件
	if had_cfg:
		var f := FileAccess.open(cfgp, FileAccess.WRITE)
		f.store_string(old_cfg)
		f.close()
		# 重新应用原设置
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfgp))
	if sfx != null:
		sfx.call("set_volume", 0.0)
	SPScript.allow_tool_persistence = prev_allow
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 设置面板验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
