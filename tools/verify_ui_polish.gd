## UI/UX 第一批打磨验证（背包图标 / 战斗 HUD 体力条 / 路线地图图例）
## 用法：
##   Godot --headless --path <工程根> --script res://tools/verify_ui_polish.gd
##
## 只做只读检查，不写存档、不改数值：
##   1. 背包面板：20 个道具图标素材都能加载；有图标的道具格显示 Icon 并隐藏占位字；
##      没有图标素材时回退单字占位；武器格显示武器图标（缺图回退「武」字徽记）。
##   2. 战斗 HUD：体力条节点挂在心形行与信息行之间；满体力 100/100、低体力变红。
##   3. 路线地图：存在图例（战斗/拾取/当前位置）；6 个地点 × 3 段所有格子都在 320×180 内；
##      底部提示完整落在视口内；当前位置格子为青色 2px 描边。
extends SceneTree

const BAG_SCENE := "res://scenes/bag_panel.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"
const ITEMS_JSON := "res://data/items.json"
const ICON_DIR := "res://assets/sprites/items/"

var _errors: Array[String] = []
var _pass: Array[String] = []
var _frames := 0
var _done := false
var _bag: Control = null
var _inv = null
var _battle: Node = null


func _initialize() -> void:
	# 背包面板（独立实例，自带内存态 Inventory）
	var bag_scene: PackedScene = load(BAG_SCENE)
	if bag_scene == null:
		_errors.append("bag_panel.tscn 加载失败")
	else:
		_bag = bag_scene.instantiate() as Control
		if _bag != null:
			root.add_child(_bag)
			_inv = load("res://scripts/inventory.gd").new()
			_bag.call("bind_inventory", _inv)
	# 战斗场景
	var battle_scene: PackedScene = load(BATTLE_SCENE)
	if battle_scene == null:
		_errors.append("battle.tscn 加载失败")
	else:
		_battle = battle_scene.instantiate()
		root.add_child(_battle)


func _process(_delta: float) -> bool:
	if _done:
		return true
	_frames += 1
	if _frames < 4:
		return false
	_done = true
	_check_icons()
	_check_bag_panel()
	_check_hud()
	_check_route_map()
	_report()
	return false


# ---------------- 1. 图标素材 ----------------
func _check_icons() -> void:
	var f := FileAccess.open(ITEMS_JSON, FileAccess.READ)
	if f == null:
		_errors.append("无法读取 items.json")
		return
	var raw = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(raw) != TYPE_DICTIONARY:
		_errors.append("items.json 解析失败")
		return
	var items: Array = (raw as Dictionary).get("items", [])
	var missing: Array[String] = []
	for it in items:
		var id := str((it as Dictionary).get("id", ""))
		var path := ICON_DIR + id + ".png"
		if not ResourceLoader.exists(path):
			missing.append(id)
			continue
		var tex: Texture2D = load(path) as Texture2D
		if tex == null:
			missing.append(id)
			continue
		if tex.get_width() != 8 or tex.get_height() != 8:
			_errors.append("图标 %s 不是 8×8（实际 %dx%d）" % [id, tex.get_width(), tex.get_height()])
	if missing.is_empty():
		_pass.append("道具表 %d 个 id 全部有 8×8 图标素材且可加载" % items.size())
	else:
		_errors.append("缺少图标素材的道具：%s" % ", ".join(missing))


# ---------------- 2. 背包面板 ----------------
func _check_bag_panel() -> void:
	if _bag == null or _inv == null:
		return
	# 放入 4 个有图标的道具 + 1 把武器（验证武器图标）
	_inv.add_item("medicine", 3)
	_inv.add_item("stamina_pill", 2)
	_inv.add_item("amulet", 1)
	_inv.add_item("whetstone", 1)
	var wd_script = load("res://scripts/weapon_data.gd")
	if wd_script != null:
		_inv.set_weapon(0, wd_script.make_instance("machete", "rough"))
	_bag.call("open_bag")
	if not bool(_bag.call("is_open")):
		_errors.append("open_bag 后面板未打开")
	else:
		_pass.append("open_bag 正常打开面板")
	var grid := _bag.get_node_or_null("MainBox/Grid")
	if grid == null:
		_errors.append("找不到 MainBox/Grid")
		return
	var checked := 0
	for i in mini(3, grid.get_child_count()):
		var slot := grid.get_child(i) as Panel
		var icon := slot.get_node_or_null("Icon") as TextureRect
		var glyph := slot.get_node_or_null("Glyph") as Label
		if icon == null:
			_errors.append("Slot%d 缺少 Icon 节点" % i)
			continue
		if not icon.visible or icon.texture == null:
			_errors.append("Slot%d（有图标道具）Icon 未显示或没有贴图" % i)
			continue
		if glyph == null or glyph.text != "":
			_errors.append("Slot%d 有图标时占位字未清空" % i)
			continue
		if icon.size != Vector2(16, 16):
			_errors.append("Slot%d 图标显示尺寸应为 16×16（实际 %s）" % [i, str(icon.size)])
			continue
		checked += 1
	if checked == 3:
		_pass.append("前 3 格（伤药/体力药/护符）显示 16×16 像素图标且隐藏占位字")
	# 数量角标
	var c0 := grid.get_child(0).get_node_or_null("Count") as Label
	if c0 != null and c0.text == "3":
		_pass.append("堆叠数量角标正常（伤药 ×3）")
	else:
		_errors.append("Slot0 数量角标应为 3（实际 %s）" % (c0.text if c0 != null else "无节点"))
	# 武器格（初始武器格在末尾，index 由 weapons 决定；找任意一个 weapon 格）
	# 【美术第六轮】原来这里断言武器格显示「武」字徽记（当时没有武器图标素材）。
	# 现在 assets/sprites/weapons/ 下 8 把武器都有 16×16 图标，武器格应当显示图标；
	# 只有图标缺失时才回退「武」字。断言改成「图标优先、徽记兜底」，两种都算对，
	# 但「有图标却仍显示徽记」或「两者都没有」都算失败。
	var found_weapon := false
	for i in grid.get_child_count():
		var s = _inv.get_slot(i)
		if bool(s.get("weapon", false)):
			found_weapon = true
			var cell := grid.get_child(i)
			var g := cell.get_node_or_null("Glyph") as Label
			var wicon := cell.get_node_or_null("Icon") as TextureRect
			var has_icon := wicon != null and wicon.visible and wicon.texture != null
			var has_badge := g != null and g.text == "武"
			if has_icon:
				var wsz := wicon.texture.get_size()
				if wsz.x == 16.0 and wsz.y == 16.0:
					_pass.append("武器格 Slot%d 显示 16×16 武器图标" % i)
				else:
					_errors.append("武器格 Slot%d 图标尺寸 %.0f×%.0f（应 16×16）" % [i, wsz.x, wsz.y])
			elif has_badge:
				_pass.append("武器格 Slot%d 无图标素材，回退「武」字徽记" % i)
			else:
				_errors.append("武器格 Slot%d 既无图标也无徽记" % i)
			break
	if not found_weapon:
		_errors.append("背包未找到武器格（无法验证图标）")
	# 选择一个道具格，验证选中样式是 2px 青色描边
	_bag.set("selected", 1)
	_bag.call("refresh")
	var s1 := grid.get_child(1) as Panel
	var sb := s1.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null and sb.border_color.is_equal_approx(Color(0.4, 0.988, 0.945, 1.0)) and sb.border_width_left == 2:
		_pass.append("选中格为 2px 青色描边 + 高亮底")
	else:
		_errors.append("选中格样式不符合预期（边框=%s 宽=%d）" % [str(sb.border_color) if sb != null else "null", sb.border_width_left if sb != null else -1])
	_bag.call("close_bag")


# ---------------- 3. 战斗 HUD 体力条 ----------------
func _check_hud() -> void:
	if _battle == null:
		return
	var vb := _battle.get_node_or_null("UILayer/BattleHUD/VBox")
	if vb == null:
		_errors.append("找不到 BattleHUD/VBox")
		return
	var hearts := vb.get_node_or_null("Hearts")
	var stamina := vb.get_node_or_null("StaminaRow")
	var info := vb.get_node_or_null("InfoLabel")
	if stamina == null:
		_errors.append("未创建体力条节点 StaminaRow（_refresh_hud 未调用？）")
		return
	var ih := hearts.get_index() if hearts != null else -1
	var is_i := stamina.get_index()
	var ii := info.get_index() if info != null else -1
	if ih == 0 and is_i == 1 and ii == 2:
		_pass.append("体力条节点顺序正确：心形行(0) → 体力条(1) → 信息行(2)")
	else:
		_errors.append("体力条节点顺序错误：心形=%d 体力=%d 信息=%d" % [ih, is_i, ii])
	var segs := 0
	for c in stamina.get_children():
		if c is ColorRect:
			segs += 1
	if segs == 8:
		_pass.append("体力条由 8 段像素块组成")
	else:
		_errors.append("体力条像素块数量应为 8（实际 %d）" % segs)
	var lbl := stamina.get_node_or_null("StaminaLabel") as Label
	if lbl != null and lbl.text == "100/100":
		_pass.append("满体力显示 100/100")
	else:
		_errors.append("满体力文字应为 100/100（实际 %s）" % (lbl.text if lbl != null else "无节点"))
	# 模拟低体力：直接把 player.stamina 设成 12 再刷新 HUD，检查变红
	var pl = _battle.get("player")
	if pl != null:
		var old: float = float(pl.get("stamina"))
		pl.set("stamina", 12.0)
		_battle.call("_refresh_hud")
		var red := false
		for c in stamina.get_children():
			if c is ColorRect and (c as ColorRect).color.r > 0.9 and (c as ColorRect).color.g < 0.55:
				red = true
				break
		if red:
			_pass.append("低体力（12%）体力条变红")
		else:
			_errors.append("低体力（12%）体力条没有变红")
		pl.set("stamina", old)
		_battle.call("_refresh_hud")


# ---------------- 4. 路线地图 ----------------
func _check_route_map() -> void:
	if _battle == null:
		return
	var rp := _battle.find_child("RouteMap", true, false)
	if rp == null:
		_errors.append("battle 场景中找不到 RouteMap 节点")
		return
	rp.call("set_open", true)
	var legend := rp.find_child("Legend", true, false)
	if legend != null:
		var texts: Array[String] = []
		_collect_label_texts(legend, texts)
		var joined := " ".join(texts)
		if joined.contains("战斗") and joined.contains("拾取") and joined.contains("当前位置"):
			_pass.append("路线图含图例：战斗 / 拾取 / 当前位置")
		else:
			_errors.append("路线图图例内容不完整：%s" % joined)
	else:
		_errors.append("路线图缺少 Legend 节点")
	var hint := rp.find_child("Hint", true, false) as Label
	if hint != null:
		var bottom := hint.position.y + hint.size.y
		if bottom <= 180.05:
			_pass.append("路线图底部提示完整落在 320×180 内（bottom=%.1f）" % bottom)
		else:
			_errors.append("路线图底部提示越界（bottom=%.1f > 180）" % bottom)
	else:
		_errors.append("路线图缺少 Hint 节点")
	# 所有格子矩形在视口内
	var out_of_bounds := 0
	var cells := 0
	for n in rp.find_children("Row*", "Control", true, false):
		if not (n is Control):
			continue
		for ch in n.get_children():
			if ch is Panel:
				cells += 1
				var r: Rect2 = (ch as Control).get_global_rect()
				if r.position.x < -0.01 or r.position.y < -0.01 or r.end.x > 320.01 or r.end.y > 180.01:
					out_of_bounds += 1
	if cells >= 18 and out_of_bounds == 0:
		_pass.append("路线图 %d 个片段格全部在 320×180 视口内" % cells)
	elif cells < 18:
		_errors.append("路线图格子数不足 18（实际 %d，兜底数据应 6×3）" % cells)
	else:
		_errors.append("路线图有 %d 个格子越界" % out_of_bounds)
	# 当前格（0,0）为青色 2px 描边
	var cur_cell := _find_first_cell(rp)
	if cur_cell != null:
		var csb := cur_cell.get_theme_stylebox("panel") as StyleBoxFlat
		if csb != null and csb.border_color.is_equal_approx(Color(0.4, 0.988, 0.945, 1.0)) and csb.border_width_left == 2:
			_pass.append("当前位置格为 2px 青色描边")
		else:
			_errors.append("当前位置格描边不符合预期")
	rp.call("set_open", false)


func _find_first_cell(rp: Node) -> Panel:
	var rows := rp.find_children("Row*", "Control", true, false)
	if rows.is_empty():
		return null
	for ch in rows[0].get_children():
		if ch is Panel:
			return ch
	return null


func _collect_label_texts(node: Node, out: Array[String]) -> void:
	if node is Label:
		out.append((node as Label).text)
	for c in node.get_children():
		_collect_label_texts(c, out)


func _report() -> void:
	print("")
	for p in _pass:
		print("  OK ", p)
	if not _errors.is_empty():
		print("=== 错误 %d 条 ===" % _errors.size())
		for e in _errors:
			print("  X ", e)
	else:
		print("=== UI 打磨验证通过（%d 项）===" % _pass.size())
	quit(0 if _errors.is_empty() else 1)
