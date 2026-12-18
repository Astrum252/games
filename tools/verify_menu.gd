## 主菜单 + 暂停菜单验证（美术第五轮新增）
##
## 这两个界面是本轮新增的，之前完全没有测试覆盖。要验的是「玩家真能用」：
##   · 主菜单：四个选项都在、有存档摘要、无进度时「继续」不误导、
##     「新的旅程」需要二次确认（避免误点清档）、操作说明能开关
##   · 暂停菜单：ESC 真能把游戏冻住（get_tree().paused）、四项菜单齐全、
##     上下选择有效、音量滑块能改 Sfx 主音量、关闭后一定解除暂停
##     （这条最重要 —— 解除失败会让玩家回到一个"卡死"的游戏）
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []
var _menu: Node = null
var _pause: Node = null

func _initialize() -> void:
	await _check_main_menu()
	await _check_pause_menu()
	await _check_mat_popup()
	_report()

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 菜单验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

# ==================================================================
# 1. 主菜单
# ==================================================================
func _check_main_menu() -> void:
	print("=== 主菜单 ===")
	var path := "res://scenes/main_menu.tscn"
	if not ResourceLoader.exists(path):
		_errors.append("main_menu.tscn 不存在")
		return
	var ps := load(path) as PackedScene
	if ps == null:
		_errors.append("main_menu.tscn 加载失败")
		return
	_menu = ps.instantiate()
	root.add_child(_menu)
	await process_frame
	await process_frame

	# 四个选项
	var ids: Array = ["continue", "new", "help", "quit"]
	_check(int(_menu.get("_sel")) == 0, "主菜单初始选中第一项")
	for i in ids.size():
		_menu.set("_sel", i)
		_menu.call("_refresh")
		_check(str(_menu.call("_label_for", ids[i])) != "", "菜单项 %s 有文案" % ids[i])

	# 存档摘要：无进度时必须明确说「尚无存档」，不能让玩家以为有存档
	_menu.set("_sel", 0)
	_menu.call("_refresh")
	var has := bool(_menu.call("_has_progress"))
	var summary := str(_menu.call("_save_summary"))
	if has:
		_check(summary.begins_with("存档："), "有进度时摘要以「存档：」开头", summary)
	else:
		_check(summary.contains("尚无存档"), "无进度时摘要提示「尚无存档」", summary)

	# 二次确认：有进度时点「新的旅程」不能立刻清档
	if has:
		_menu.set("_confirming_new", false)
		_menu.call("_activate", "new")
		_check(bool(_menu.get("_confirming_new")), "有进度时「新的旅程」进入二次确认态")
		_menu.set("_confirming_new", false)

	# 操作说明开关
	_menu.call("_activate", "help")
	var help_box := _menu.get_node_or_null("HelpBox") as Panel
	_check(bool(_menu.get("_help")) and help_box != null and help_box.visible,
		"「操作说明」能打开说明面板")
	var lbl := _menu.get_node_or_null("HelpBox/HelpLabel") as Label
	_check(lbl != null and lbl.text.contains("格挡") and lbl.text.contains("暂停"),
		"说明面板包含关键操作（格挡 / 暂停）")

	# 字体：所有 Label 必须挂 FontUtil（项目禁止 fallback_font）
	var bad := 0
	for n in _all_labels(_menu):
		if (n as Label).get_theme_font("font") == null:
			bad += 1
	_check(bad == 0, "主菜单所有 Label 都挂了字体（未用 fallback）", "缺字体 %d 个" % bad)

	_menu.queue_free()
	await process_frame

# ==================================================================
# 2. 暂停菜单
# ==================================================================
func _check_pause_menu() -> void:
	print("\n=== 暂停菜单 ===")
	var path := "res://scenes/pause_menu.tscn"
	if not ResourceLoader.exists(path):
		_errors.append("pause_menu.tscn 不存在")
		return
	var ps := load(path) as PackedScene
	if ps == null:
		_errors.append("pause_menu.tscn 加载失败")
		return
	_pause = ps.instantiate()
	root.add_child(_pause)
	await process_frame
	await process_frame

	_check(int(_pause.get("process_mode")) == Node.PROCESS_MODE_ALWAYS,
		"暂停菜单 process_mode = ALWAYS（暂停时仍能收输入）")
	_check(not bool(_pause.call("is_open")), "初始为关闭状态")

	# 打开 → 游戏必须真的冻结
	_pause.call("open")
	_check(bool(_pause.call("is_open")), "open() 后处于打开态")
	_check(bool(_pause.get("visible")), "open() 后节点可见")
	_check(paused, "open() 后 get_tree().paused = true（敌人/子弹/计时器全部冻结）")
	_check(str(_pause.call("selected_id")) == "continue", "打开时默认选中「继续战斗」")

	# 上下选择
	_pause.set("_sel", 0)
	_pause.call("_refresh_rows")
	_pause.set("_sel", 1)
	_check(str(_pause.call("selected_id")) == "restart", "选中项可切到 restart")
	_pause.set("_sel", 3)
	_check(str(_pause.call("selected_id")) == "help", "选中项可切到 help")

	# 音量：改滑块 → Sfx 主音量必须跟着变
	var sfx := root.get_node_or_null("Sfx")
	if sfx != null:
		_pause.call("_set_volume", 20.0)
		var st: Dictionary = sfx.call("debug_state")
		var db := float(st.get("master_db", 0.0))
		_check(db < -5.0, "音量 20%% 时 Sfx 主音量降到 %.1f dB（< -5）" % db, str(db))
		_pause.call("_set_volume", 0.0)
		st = sfx.call("debug_state")
		_check(float(st.get("master_db", 0.0)) <= -70.0, "音量 0% 时静音（-80dB 下限）")
		_pause.call("_set_volume", 70.0)

	# 操作说明面板
	_pause.call("_open_help")
	_check(bool(_pause.call("is_help_open")), "操作说明能打开")
	var help_lbl := _pause.get_node_or_null("HelpBox/HelpLabel") as Label
	_check(help_lbl != null and help_lbl.text.contains("蓄力") and help_lbl.text.contains("格挡"),
		"操作说明含蓄力与格挡")
	_pause.call("_close_help")
	_check(not bool(_pause.call("is_help_open")), "操作说明能关闭")

	# 关闭 → 必须解除暂停（这条最关键，失败会让玩家卡在冻结的游戏里）
	_pause.call("close")
	_check(not bool(_pause.call("is_open")), "close() 后处于关闭态")
	_check(not paused, "close() 后 get_tree().paused = false（游戏恢复运行）")
	_check(not bool(_pause.get("visible")), "close() 后节点隐藏")

	# 战斗结束后禁用暂停
	_pause.set("enabled", false)
	_pause.call("open")
	_check(not bool(_pause.call("is_open")), "enabled=false 时不再允许打开（结算期间不挡结算面板）")
	_pause.set("enabled", true)
	_pause.call("close")

	# 【美术第六轮】上下文切换：据点/营地里没有"本局"，菜单项必须换掉
	_pause.call("set_context", "town")
	var town_items: Array = _pause.call("items")
	_check(town_items.has("menu") and town_items.has("quit"),
		"据点上下文菜单含「回主菜单 / 退出游戏」", str(town_items))
	_check(not town_items.has("restart") and not town_items.has("town"),
		"据点上下文不含「重新开局 / 放弃本局」（那里没有本局）", str(town_items))
	var town_title := (_pause.get_node("Card/VBox/TitleLabel") as Label).text
	_check(town_title.contains("菜"), "据点上下文标题为「菜单」而非「暂停」", town_title)
	# 战斗上下文要换回来
	_pause.call("set_context", "battle")
	var battle_items: Array = _pause.call("items")
	_check(battle_items.has("restart") and battle_items.has("town"),
		"战斗上下文菜单含「重新开局 / 放弃本局」", str(battle_items))
	var battle_title := (_pause.get_node("Card/VBox/TitleLabel") as Label).text
	_check(battle_title.contains("暂"), "战斗上下文标题为「暂停」", battle_title)

	# 字体
	var bad := 0
	for n in _all_labels(_pause):
		if (n as Label).get_theme_font("font") == null:
			bad += 1
	_check(bad == 0, "暂停菜单所有 Label 都挂了字体", "缺字体 %d 个" % bad)

	# 兜底：无论如何不能把 paused 留成 true 退出测试
	if paused:
		paused = false

	_pause.queue_free()
	await process_frame

# ==================================================================
# 3. 材料掉落飘字（美术第六轮接线）
# ==================================================================
func _check_mat_popup() -> void:
	print("\n=== 材料掉落飘字 ===")
	var path := "res://scenes/pickup.tscn"
	if not ResourceLoader.exists(path):
		_errors.append("pickup.tscn 不存在（材料飘字无法显示）")
		return
	var ps := load(path) as PackedScene
	if ps == null:
		_errors.append("pickup.tscn 加载失败")
		return
	var node := ps.instantiate()
	if node == null:
		_errors.append("pickup.tscn 实例化失败")
		return
	root.add_child(node)
	await process_frame
	# 默认文案是 "+N"
	node.set("amount", 3)
	_check(str(node.get("amount")) == "3", "飘字能设置数量")
	# 必须有自绘（说明用的是 _draw，不是默认 Label 字体）
	_check(node.has_method("_draw"), "飘字用 _draw 自绘（走 FontUtil 字体）")
	# 生命周期：约 1 秒后自行释放，不能永久留在场景里
	_check(float(node.get("_life")) > 0.0, "飘字有存活计时（会自行消失）")
	node.queue_free()
	await process_frame

func _all_labels(n: Node) -> Array:
	var out: Array = []
	if n is Label:
		out.append(n)
	for c in n.get_children():
		out.append_array(_all_labels(c))
	return out
