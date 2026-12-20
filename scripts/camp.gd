## 营地（据点）—— 自由探索的决策中心（设计书 §2.1 / §1.5）
##
## 【骨架改造】原来这里是「[E] 出发 → 自动生成一条路线 → 打完三段」。
## 设计书 §1.5 明确要求：
##   「自由进出：玩家可自行决定去哪个地点、什么时候回据点」
##   「你能去任何地方，但不能去所有地方」
## 所以这里改成**地点选择界面**：
##   · 列出全部地点，每个显示状态（完好 / 恶化 / 废墟 / 已清剿）
##   · 正在变坏的地点会标出来（§2.2.2「失效前有征兆」）
##   · 玩家选一个进去，做完回这里
##   · 你没去的地方会继续变坏 —— 这是"错过的代价"
##
## 操作：
##   ↑↓ / WS   选择地点
##   E / Enter 进入
##   C         挑战变体（§3.4）
##   Tab       背包
##   Esc       暂停/设置
extends Node2D

const Challenge := preload("res://scripts/challenge.gd")
const FontUtil := preload("res://scripts/font_util.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const BAG_SCENE := preload("res://scenes/bag_panel.tscn")
const PAUSE_MENU_SCENE := preload("res://scenes/pause_menu.tscn")
const ENDING_PANEL_SCRIPT := preload("res://scripts/ending_panel.gd")

const FONT_TITLE := 10
const FONT_STATS := 8
const FONT_SMALL := 8
const FONT_ITEM := 8

## 列表最多显示几项（视口 180 高，还要留给标题和底部）
const MAX_VISIBLE := 5

var _challenge_panel: Node = null
var _title: Label = null
var _stats: Label = null
var _legend: Label = null
var _hint: Label = null
var _font: Font = null
var _bag: Control = null
var _art: Node2D = null

## 地点列表 UI（骨架改造新增）
var _list_box: VBoxContainer = null
var _places: Array = []
var _selected := 0
var _detail: Label = null

func _ready() -> void:
	add_to_group("camp")
	_font = FontUtil.get_font()
	_collect_nodes()
	_apply_fonts()
	_mount_bag()
	_mount_art()
	_mount_pause_menu()
	_mount_place_list()
	_maybe_show_ending()
	Bgm.play("camp")
	_refresh()
	if not GameState.state_changed.is_connected(_refresh):
		GameState.state_changed.connect(_refresh)
	var hud := get_node_or_null("UILayer/HUD")
	if hud != null:
		if hud.has_method("set_info"):
			hud.call("set_info", "")
		if hud.has_method("set_chips"):
			hud.call("set_chips", {})

func _collect_nodes() -> void:
	_title = get_node_or_null("UILayer/TitleLabel") as Label
	_stats = get_node_or_null("UILayer/StatsLabel") as Label
	_legend = get_node_or_null("UILayer/LegendLabel") as Label
	_hint = get_node_or_null("UILayer/HintLabel") as Label

func _apply_fonts() -> void:
	_style(_title, FONT_TITLE)
	_style(_stats, FONT_STATS)
	_style(_legend, FONT_SMALL)
	_style(_hint, FONT_SMALL)

func _style(l: Label, size: int) -> void:
	if l == null:
		return
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)

func _maybe_show_ending() -> void:
	if not GameState.has_meta("run_completed"):
		return
	GameState.remove_meta("run_completed")
	var ep := ENDING_PANEL_SCRIPT.new()
	ep.name = "EndingPanel"
	var vs := Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 320)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 180)))
	(ep as Control).size = vs
	(ep as Control).position = Vector2.ZERO
	var layer := CanvasLayer.new()
	layer.name = "EndingLayer"
	layer.layer = 7
	layer.add_child(ep)
	add_child(layer)
	ep.call("show_ending", true)
	ep.connect("dismissed", Callable(self, "_on_ending_dismissed"))

func _on_ending_dismissed() -> void:
	SceneRouter.goto_main()

func _mount_pause_menu() -> void:
	var pm := PAUSE_MENU_SCENE.instantiate() as Control
	if pm == null:
		return
	pm.name = "PauseMenu"
	var layer := get_node_or_null("UILayer")
	if layer == null:
		add_child(pm)
	else:
		layer.add_child(pm)
	if pm.has_method("set_context"):
		pm.call("set_context", "camp")

func _mount_bag() -> void:
	var layer := get_node_or_null("BagLayer")
	if layer == null:
		return
	_bag = BAG_SCENE.instantiate() as Control
	if _bag == null:
		return
	layer.add_child(_bag)
	if _bag.has_method("bind_inventory"):
		_bag.call("bind_inventory", GameState.inventory)

func _mount_art() -> void:
	var wa_script = load("res://scripts/world_art.gd")
	if wa_script == null:
		return
	_art = wa_script.new()
	_art.name = "CampWorldArt"
	_art.set("mode", wa_script.Mode.CAMP)
	_art.set("area_id", "camp")
	_art.position = Vector2(160, 62)
	var decor := get_node_or_null("Decor")
	if decor != null:
		decor.add_child(_art)
	else:
		add_child(_art)

# ==================================================================
# 地点列表（骨架改造核心 UI）
# ==================================================================
## 玩家在这里真正做"去哪"的决定。
## 每个条目显示：序号、地名、状态、你去过几次。
## 状态用颜色区分，正在变坏的地点额外标"（将变废墟）"。
func _mount_place_list() -> void:
	var layer := get_node_or_null("UILayer")
	if layer == null:
		return
	var box := VBoxContainer.new()
	box.name = "PlaceList"
	box.position = Vector2(14, 40)
	box.size = Vector2(160, 90)
	box.add_theme_constant_override("separation", 2)
	layer.add_child(box)
	_list_box = box

	_detail = Label.new()
	_detail.name = "PlaceDetail"
	_detail.position = Vector2(14, 132)
	_detail.size = Vector2(200, 24)
	_style(_detail, FONT_SMALL)
	_detail.add_theme_color_override("font_color", Color(0.78, 0.76, 0.70, 1.0))
	layer.add_child(_detail)

## 重建列表（每次状态变化都重建，条目少，开销可忽略）
func _rebuild_place_list() -> void:
	if _list_box == null:
		return
	for c in _list_box.get_children():
		c.queue_free()
	_places = SceneRouter.list_places()
	if _places.is_empty():
		var l := Label.new()
		l.text = "（地点数据缺失）"
		_style(l, FONT_SMALL)
		_list_box.add_child(l)
		return
	if _selected >= _places.size():
		_selected = maxi(0, _places.size() - 1)
	# 正在变坏的地点（预警用）
	var threatened: Dictionary = {}
	for t in SceneRouter.threatened_places():
		threatened[str((t as Dictionary).get("id", ""))] = str((t as Dictionary).get("next", ""))
	for i in range(_places.size()):
		var p: Dictionary = _places[i]
		var pid := str(p.get("id", ""))
		var state := str(p.get("state", "intact"))
		var sel := (i == _selected)
		var lbl := Label.new()
		lbl.name = "Place_" + pid
		var mark := ">" if sel else " "
		var visits := int(p.get("visits", 0))
		var visit_txt := "" if visits <= 0 else " ×%d" % visits
		var warn := ""
		if threatened.has(pid):
			warn = "（将变%s）" % str(threatened[pid])
		lbl.text = "%s %s　%s%s%s" % [
			mark, str(p.get("name", pid)),
			SceneRouter.world.call("state_name", state) if SceneRouter.world != null else state,
			visit_txt, warn,
		]
		_style(lbl, FONT_ITEM)
		var col := Color(0.86, 0.84, 0.78, 1.0)
		if SceneRouter.world != null:
			col = SceneRouter.world.call("state_color", state)
		if sel:
			col = Color(1.0, 0.92, 0.62, 1.0)
		lbl.add_theme_color_override("font_color", col)
		_list_box.add_child(lbl)
	_update_detail()

## 底部说明：选中地点的一句话描述
func _update_detail() -> void:
	if _detail == null or _places.is_empty():
		return
	var p: Dictionary = _places[clampi(_selected, 0, _places.size() - 1)]
	var state := str(p.get("state", "intact"))
	var desc := str(p.get("desc", ""))
	var extra := ""
	match state:
		"worsened":
			extra = "这里比上次更糟了。"
		"ruined":
			extra = "已经没什么人了。"
		"cleared":
			extra = "你把它稳住了。"
		_:
			extra = ""
	_detail.text = "%s　%s" % [desc, extra] if desc != "" else extra

# ==================================================================
# 显示刷新
# ==================================================================
func _refresh() -> void:
	if _title != null:
		_title.text = "营地"
	if _stats != null:
		var area := GameState.farthest_area_name
		_stats.text = "最远：%s · 击杀 %d · 倒下 %d 次" % [
			area if area != "" else "—", GameState.best_kills, GameState.deaths]
	if _legend != null:
		if GameState.has_legend():
			_legend.text = "保留传世：%s" % WeaponData.display_name(GameState.get_legend_weapon())
		else:
			_legend.text = "保留传世：无"
	if _hint != null:
		_hint.text = "[↑↓] 选择　[E] 前往　[Tab] 背包　[C] 挑战"
	_rebuild_place_list()

# ==================================================================
# 输入
# ==================================================================
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if _bag_is_open():
		return
	if _challenge_panel != null and is_instance_valid(_challenge_panel):
		return    # 变体面板开着时，方向键归它
	match k.keycode:
		KEY_UP, KEY_W:
			_move_selection(-1)
		KEY_DOWN, KEY_S:
			_move_selection(1)
		KEY_C:
			_show_challenge_picker()
		KEY_E, KEY_ENTER:
			_enter_selected()
		_:
			return
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

func _move_selection(delta: int) -> void:
	if _places.is_empty():
		return
	_selected = wrapi(_selected + delta, 0, _places.size())
	_rebuild_place_list()

func _bag_is_open() -> bool:
	return _bag != null and _bag.has_method("is_open") and bool(_bag.call("is_open"))

## 进入选中的地点 —— 这是整个自由探索结构的动作入口
func _enter_selected() -> void:
	if _places.is_empty():
		return
	var p: Dictionary = _places[clampi(_selected, 0, _places.size() - 1)]
	var pid := str(p.get("id", ""))
	if pid == "":
		return
	SceneRouter.enter_area(pid)

# ==================================================================
# 挑战变体（§3.4）
# ==================================================================
func _show_challenge_picker() -> void:
	if _challenge_panel != null and is_instance_valid(_challenge_panel):
		return
	var path := "res://scenes/choice_panel.tscn"
	if not ResourceLoader.exists(path):
		return
	var ps := load(path) as PackedScene
	if ps == null:
		return
	var n := ps.instantiate()
	if n == null:
		return
	n.name = "ChallengePanel"
	var layer := CanvasLayer.new()
	layer.name = "ChallengeLayer"
	layer.layer = 7
	add_child(layer)
	layer.add_child(n)
	_challenge_panel = n
	var page := int(n.get_meta("page", 0)) if n.has_meta("page") else 0
	var opts: Array = Challenge.unlocked_options(GameState, page)
	if opts.is_empty():
		page = 0
		opts = Challenge.unlocked_options(GameState, 0)
		n.set_meta("page", 0)
	var total := Challenge.page_count(GameState)
	if total > 1 and opts.size() >= 4:
		opts = opts.slice(0, 3)
		opts.append({
			"id": "__more__",
			"name": "更多",
			"text": "更多　—　看下一页（%d/%d）" % [page + 1, total],
		})
	var payload := {
		"title": "挑战变体",
		"lines": ["可选。不选就是标准局。", "选完进地点时生效。"],
		"choices": opts,
	}
	if n.has_signal("chosen"):
		n.connect("chosen", _on_challenge_chosen, CONNECT_ONE_SHOT)
	n.call("ask", payload)

func _on_challenge_chosen(_index: int, choice: Dictionary) -> void:
	var cid := str(choice.get("id", "none"))
	if cid == "__more__":
		if _challenge_panel != null and is_instance_valid(_challenge_panel):
			var cur := int(_challenge_panel.get_meta("page", 0))
			var total := Challenge.page_count(GameState)
			_challenge_panel.set_meta("page", (cur + 1) % total)
			_challenge_panel.queue_free()
			_challenge_panel = null
			_show_challenge_picker()
		return
	GameState.challenge_id = cid if cid != "none" else ""
	_show_challenge_notice("挑战：%s" % Challenge.display_name(cid))

func _show_challenge_notice(text: String) -> void:
	var lbl := get_node_or_null("HUD/NoticeLabel")
	if lbl != null and lbl is Label:
		(lbl as Label).text = text
		(lbl as Label).visible = true
		var tw := create_tween()
		tw.interval(1.6)
		tw.tween_callback(func(): (lbl as Label).visible = false)
