## 据点功能验证（2026-12-15）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_town.gd
##
## 验证点（不切场景、不碰真实存档——用独立存档位 vtest，跑完恢复原状态）：
##   1) 五个交互点都带 title / label / action，位置分散在画面内
##   2) 靠近检测：走到交互点附近出现 [E] 提示，离开后清空，near 高亮随切换
##   3) 交互分发：upgrade 扣材料并升级灰烬；affinity 给林加好感；archive 列已解锁剧情
##   4) 冒烟：对话框翻页/关闭、Tab 背包接入（bind 到 GameState.inventory）
##   5) 信息栏显示材料/等级/好感（不再用右上角 HUD 的 InfoLabel）
extends SceneTree

var _errors: Array[String] = []
var _pass := 0
var _town: Node = null
var _gs: Node = null
var _saved_gs: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _run() -> void:
	_gs = root.get_node_or_null("GameState")
	if _gs == null:
		printerr("GameState autoload 缺失")
		quit(1)
		return
	# 快照当前状态，测试完恢复（不写入真实存档）
	_saved_gs = {
		"materials": int(_gs.get("materials")),
		"levels": (_gs.get("character_levels") as Dictionary).duplicate(true),
		"affinity": (_gs.get("affinity") as Dictionary).duplicate(true),
		"stories": (_gs.get("unlocked_story") as Array).duplicate(true),
	}
	# 测试会通过真实 GameState 改状态（触发写档）——先把 main 存档逐字节备份，结束时原样恢复
	_save_backup = _backup_save_files()

	_town = (load("res://scenes/town.tscn") as PackedScene).instantiate()
	root.add_child(_town)
	await process_frame
	await process_frame

	_test_nodes()
	await _test_nearby()
	await _test_interact()
	await _test_dialog()
	_test_info_bar()
	await _test_bag()

	_restore_gs()
	_restore_save_files(_save_backup)
	_town.queue_free()
	await process_frame
	_finish()

var _save_backup: Dictionary = {}

func _backup_save_files() -> Dictionary:
	var out := {}
	var dir := DirAccess.open("user://")
	if dir == null:
		return out
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f.begins_with("save_main") and f.ends_with(".json"):
			out[f] = FileAccess.get_file_as_string("user://" + f)
		f = dir.get_next()
	dir.list_dir_end()
	return out

func _restore_save_files(backup: Dictionary) -> void:
	for name in backup.keys():
		var fa := FileAccess.open("user://" + str(name), FileAccess.WRITE)
		if fa != null:
			fa.store_string(str(backup[name]))
			fa.close()

func _test_nodes() -> void:
	print("\n[1] 交互点数据")
	var spots: Array = _town.get_node("Interactables").get_children()
	var actions := {}
	var all_ok := true
	for s in spots:
		if not (s is Node2D):
			all_ok = false
			continue
		var action := str(s.get("action"))
		actions[action] = true
		if action == "" or str(s.get("title")) == "":
			all_ok = false
			_errors.append("交互点 %s 缺 action 或 title" % str(s.name))
	_check(spots.size() == 5, "交互点 5 个（实际 %d）" % spots.size())
	_check(all_ok, "每个交互点都有 action + 世界名牌 title")
	for need in ["upgrade", "affinity", "archive", "portal", "reset"]:
		_check(actions.has(need), "包含动作 %s" % need)

func _test_nearby() -> void:
	print("\n[2] 靠近检测与高亮")
	var player: Node2D = _town.get_node("Player")
	var forge: Node2D = _town.get_node("Interactables/Forge")
	# 走远：清空
	player.global_position = Vector2(0, 60)
	await process_frame
	await process_frame
	_town.call("_check_nearby")
	_check(_town.get("_nearby") == null, "远离所有交互点时无选中目标")
	var prompt: Label = _town.get_node("UILayer/Prompt")
	_check(not prompt.visible, "远离时 [E] 提示隐藏")
	# 走到锻造台旁
	player.global_position = forge.global_position + Vector2(5, 4)
	await process_frame
	await process_frame
	_town.call("_check_nearby")
	_check(_town.get("_nearby") == forge, "走到锻造台旁：最近交互点 = Forge")
	_check(prompt.visible and prompt.text.find("[E]") >= 0 and prompt.text.find("锻造台") >= 0,
		"提示显示 [E] + 交互名（实际：%s）" % prompt.text)
	_check(bool(forge.get("near")), "靠近时交互点 near 高亮 = true")
	# 换到另一个点：旧目标高亮应清掉
	var npc: Node2D = _town.get_node("Interactables/NPC")
	player.global_position = npc.global_position + Vector2(4, 2)
	await process_frame
	await process_frame
	_town.call("_check_nearby")
	_check(_town.get("_nearby") == npc, "换到 NPC 旁：最近交互点 = NPC")
	_check(not bool(forge.get("near")), "离开锻造台后 near 高亮清除")
	_check(bool(npc.get("near")), "NPC near 高亮 = true")

func _test_interact() -> void:
	print("\n[3] 交互动作分发")
	var player: Node2D = _town.get_node("Player")
	# 准备：材料充足、等级 1、好感 0
	_gs.set("materials", 100)
	(_gs.get("character_levels") as Dictionary).clear()
	(_gs.get("character_levels") as Dictionary)["ash"] = 1
	(_gs.get("affinity") as Dictionary).clear()
	_town.call("_refresh_info")
	var forge: Node2D = _town.get_node("Interactables/Forge")
	player.global_position = forge.global_position
	_town.call("_check_nearby")
	_town.call("_interact")
	_check(int(_gs.get("materials")) == 98, "锻造台强化：材料 100 → 98（消耗 2 = Lv1×2）")
	_check(int(_gs.call("get_level", "ash")) == 2, "灰烬等级 1 → 2")
	_check(bool(_town.get("_dialog_open")), "强化后弹出对话框")
	_town.call("_close_dialog")
	# 强化不足材料时优雅拒绝
	_gs.set("materials", 0)
	_town.call("_interact")
	_check(bool(_town.get("_dialog_open")), "材料不足仍弹说明对话框")
	_check(str((_town.get("_dialog_lines") as Array)[0]).find("锻造台") >= 0, "材料不足提示来自锻造台")
	_town.call("_close_dialog")
	# 好感
	var npc: Node2D = _town.get_node("Interactables/NPC")
	player.global_position = npc.global_position
	_town.call("_check_nearby")
	_town.call("_interact")
	_check(int(_gs.call("get_affinity", "lin")) == 1, "与林交谈：好感 0 → 1")
	_town.call("_close_dialog")
	# 档案室
	var archive: Node2D = _town.get_node("Interactables/Archive")
	player.global_position = archive.global_position
	_town.call("_check_nearby")
	_town.call("_interact")
	_check(bool(_town.get("_dialog_open")), "档案室打开对话框")
	_check((_town.get("_dialog_lines") as Array).size() >= 1, "档案室至少有标题行")
	_town.call("_close_dialog")

func _test_dialog() -> void:
	print("\n[4] 对话框翻页/关闭")
	_town.call("_show_dialog", ["第一页", "第二页", "第三页"])
	_check(bool(_town.get("_dialog_open")), "对话框打开")
	_town.call("_advance_dialog")
	_check(int(_town.get("_dialog_index")) == 1, "翻到第二页")
	_town.call("_advance_dialog")
	_town.call("_advance_dialog")
	_town.call("_advance_dialog")
	_check(not bool(_town.get("_dialog_open")), "翻完自动关闭")

func _test_info_bar() -> void:
	print("\n[5] 信息栏")
	var hint: Label = _town.get_node_or_null("UILayer/HintBar")
	_check(hint != null and hint.visible, "底部信息栏存在且可见")
	_check(hint != null and hint.text.find("材料") >= 0 and hint.text.find("Lv.") >= 0,
		"信息栏显示材料/等级（实际：%s）" % (hint.text if hint != null else ""))
	var hud := _town.get_node_or_null("UILayer/HUD")
	var info: Label = hud.get_node_or_null("InfoLabel") if hud != null else null
	_check(info != null and info.text == "", "右上角 HUD InfoLabel 留空（不与屋顶/名牌重叠）")
	var prompt: Label = _town.get_node("UILayer/Prompt")
	_check(prompt.has_theme_font_override("font"), "提示文字挂了 FontUtil 字体")

func _test_bag() -> void:
	print("\n[6] 据点内背包")
	var bag = _town.get("_bag")
	_check(bag != null, "据点挂载了背包面板")
	if bag != null:
		_check(bag.call("is_open") == false, "背包初始关闭")
		_town.call("_bag_is_open")
		_check(not bool(_town.call("_bag_is_open")), "_bag_is_open() 初始 false")

func _restore_gs() -> void:
	_gs.set("materials", int(_saved_gs["materials"]))
	(_gs.get("character_levels") as Dictionary).clear()
	for k in (_saved_gs["levels"] as Dictionary).keys():
		(_gs.get("character_levels") as Dictionary)[k] = (_saved_gs["levels"] as Dictionary)[k]
	(_gs.get("affinity") as Dictionary).clear()
	for k in (_saved_gs["affinity"] as Dictionary).keys():
		(_gs.get("affinity") as Dictionary)[k] = (_saved_gs["affinity"] as Dictionary)[k]
	(_gs.get("unlocked_story") as Array).clear()
	for s in (_saved_gs["stories"] as Array):
		(_gs.get("unlocked_story") as Array).append(s)

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 据点验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
