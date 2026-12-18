## 主菜单（美术第五轮）
##
## 原来 main.gd 只有一句 SceneRouter.goto_town()：启动直接进据点，
## 没有标题、没有「继续/新游戏」、没有操作说明 —— 玩家第一次打开不知道这是什么游戏。
##
## 设计取舍：
##   · 不引入新状态：继续 = goto_town()（存档在 GameState 里已经加载好了）；
##     新游戏 = 清档后 goto_town()，并在确认时二次确认，避免误点抹掉进度。
##   · 背景不用贴图：直接复用 AreaTheme 的深色底 + 一层极淡的地平线光晕，
##     保持和战斗/据点同一套色系，不做另一套视觉语言。
##   · 字体统一 FontUtil（项目里禁止用 ThemeDB.fallback_font）。
extends Control

const FontUtil := preload("res://scripts/font_util.gd")
const ProfessionPicker := preload("res://scripts/profession_picker.gd")

const ITEMS := ["continue", "new", "help", "quit"]

const COL_TITLE := Color(1.0, 0.86, 0.45, 1.0)
const COL_SUB := Color(0.62, 0.66, 0.74, 0.9)
const COL_ITEM := Color(0.82, 0.85, 0.9, 0.95)
const COL_ITEM_SEL := Color(0.4, 0.988, 0.945, 1.0)
const COL_ITEM_DIM := Color(0.42, 0.45, 0.5, 0.8)
const COL_HINT := Color(0.4, 0.988, 0.945, 0.9)
const COL_SAVE := Color(0.72, 0.76, 0.82, 0.92)
const COL_WARN := Color(1.0, 0.6, 0.45, 0.95)

const FONT_TITLE := 17
const FONT_SUB := 7
const FONT_BODY := 8
const FONT_SMALL := 6

const HELP_TEXT := "据点：方向键移动，靠近发光建筑按 [E] 交互\n" \
	+ "　　　锻造台强化 · 林 提升好感 · 档案室看剧情 · 出发营地开始一局\n\n" \
	+ "战斗：方向键移动，J / 鼠标左键攻击（长按蓄力）\n" \
	+ "　　　K 格挡（窗口内完美格挡反伤）　L 闪避　U 技能　O 处决\n" \
	+ "　　　Tab 背包　M 路线图　Esc 暂停\n\n" \
	+ "目标由每段遭遇决定：击杀、撑过时间或击破精英。\n" \
	+ "倒下会回到营地，只保留一把传世武器 —— 但走过的路会记下来。"

var _title: Label = null
var _subtitle: Label = null
var _hint: Label = null
var _save_label: Label = null
var _help_box: Panel = null
var _help_label: Label = null
var _rows: Array[Label] = []

var _sel := 0
var _help := false
var _confirming_new := false
var _font: Font = null

func _ready() -> void:
	_font = FontUtil.get_font()
	_collect()
	_apply_style()
	_refresh()

func _collect() -> void:
	_title = get_node_or_null("Card/VBox/TitleLabel") as Label
	_subtitle = get_node_or_null("Card/VBox/SubTitle") as Label
	_hint = get_node_or_null("Card/VBox/HintLabel") as Label
	_save_label = get_node_or_null("Card/VBox/SaveBox/SaveLabel") as Label
	_help_box = get_node_or_null("HelpBox") as Panel
	_help_label = get_node_or_null("HelpBox/HelpLabel") as Label
	_rows.clear()
	for n in ["BtnContinue", "BtnNew", "BtnHelp", "BtnQuit"]:
		var l := get_node_or_null("Card/VBox/ItemsBox/%s" % n) as Label
		if l != null:
			_rows.append(l)

func _apply_style() -> void:
	if _font != null:
		if _title != null:
			_title.add_theme_font_override("font", _font)
			_title.add_theme_font_size_override("font_size", FONT_TITLE)
		if _subtitle != null:
			_subtitle.add_theme_font_override("font", _font)
			_subtitle.add_theme_font_size_override("font_size", FONT_SUB)
		for l in _rows:
			l.add_theme_font_override("font", _font)
			l.add_theme_font_size_override("font_size", FONT_BODY)
		if _hint != null:
			_hint.add_theme_font_override("font", _font)
			_hint.add_theme_font_size_override("font_size", FONT_SMALL)
		if _save_label != null:
			_save_label.add_theme_font_override("font", _font)
			_save_label.add_theme_font_size_override("font_size", FONT_SMALL)
		if _help_label != null:
			_help_label.add_theme_font_override("font", _font)
			_help_label.add_theme_font_size_override("font_size", FONT_SMALL)
	if _title != null:
		_title.add_theme_color_override("font_color", COL_TITLE)
	if _subtitle != null:
		_subtitle.add_theme_color_override("font_color", COL_SUB)
	if _hint != null:
		_hint.add_theme_color_override("font_color", COL_HINT)
	if _save_label != null:
		_save_label.add_theme_color_override("font_color", COL_SAVE)
	if _help_label != null:
		_help_label.add_theme_color_override("font_color", COL_ITEM)
		_help_label.text = HELP_TEXT

# ==================================================================
# 状态刷新
# ==================================================================
## 是否有可继续的进度：材料/等级/好感/解锁地点/死亡次数任意一项非零就算玩过
func _has_progress() -> bool:
	if GameState.materials > 0:
		return true
	if not GameState.character_levels.is_empty():
		return true
	if not GameState.affinity.is_empty():
		return true
	if not GameState.unlocked_story.is_empty():
		return true
	if GameState.deaths > 0:
		return true
	if not GameState.unlocked_areas.is_empty():
		return true
	if GameState.has_legend():
		return true
	return false

func _save_summary() -> String:
	if not _has_progress():
		return "尚无存档  ·  从据点开始"
	var bits: Array[String] = []
	bits.append("材料 %d" % GameState.materials)
	bits.append("灰烬 Lv.%d" % GameState.get_level("player"))
	if GameState.deaths > 0:
		bits.append("倒下 %d 次" % GameState.deaths)
	if GameState.farthest_area_name != "":
		bits.append("最远 %s" % GameState.farthest_area_name)
	return "存档：" + "  ·  ".join(bits)

func _refresh() -> void:
	var has := _has_progress()
	for i in _rows.size():
		var l := _rows[i]
		var id: String = ITEMS[clampi(i, 0, ITEMS.size() - 1)]
		var on := (i == _sel) and not _help
		var text := _label_for(id)
		var col := COL_ITEM
		if on:
			col = COL_ITEM_SEL
		elif id == "continue" and not has:
			col = COL_ITEM_DIM     # 没有进度时「继续」是灰的（仍可点，等同新游戏）
		l.add_theme_color_override("font_color", col)
		l.text = ("> %s <" % text) if on else text
	if _save_label != null:
		if _confirming_new:
			_save_label.text = "再按一次 [E] 确认清空进度"
			_save_label.add_theme_color_override("font_color", COL_WARN)
		else:
			_save_label.text = _save_summary()
			_save_label.add_theme_color_override("font_color", COL_SAVE)
	if _hint != null:
		_hint.text = "[↑↓] 选择   [E] 确认   [Esc] 返回" if _help else "[↑↓] 选择   [E] 确认"

func _label_for(id: String) -> String:
	match id:
		"continue": return "继续旅程"
		"new": return "新的旅程"
		"help": return "操作说明"
		_: return "退出游戏"

# ==================================================================
# 输入
# ==================================================================
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return

	if k.keycode == KEY_ESCAPE:
		if _help:
			_help = false
			if _help_box != null:
				_help_box.visible = false
			_refresh()
			_consume()
		elif _confirming_new:
			_confirming_new = false
			_refresh()
			_consume()
		return

	if _help:
		if k.keycode in [KEY_E, KEY_ENTER, KEY_SPACE]:
			_help = false
			if _help_box != null:
				_help_box.visible = false
			_refresh()
			_consume()
		return

	match k.keycode:
		KEY_UP, KEY_W:
			_sel = wrapi(_sel - 1, 0, ITEMS.size())
			_confirming_new = false
			_refresh()
			_consume()
		KEY_DOWN, KEY_S:
			_sel = wrapi(_sel + 1, 0, ITEMS.size())
			_confirming_new = false
			_refresh()
			_consume()
		KEY_E, KEY_ENTER, KEY_SPACE:
			_activate(ITEMS[_sel])
			_consume()

func _consume() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

func _activate(id: String) -> void:
	match id:
		"continue":
			# 没有进度时等同开始新旅程（不让玩家卡在一个"点了没反应"的按钮上）
			if not _has_progress():
				_start_new()
				return
			SceneRouter.goto_town()
		"new":
			if _has_progress() and not _confirming_new:
				_confirming_new = true
				_refresh()
				return
			_start_new()
		"help":
			_help = true
			if _help_box != null:
				_help_box.visible = true
			_refresh()
		"quit":
			get_tree().quit()

func _start_new() -> void:
	GameState.reset_save()
	_confirming_new = false
	# 美术第七轮：新游戏必须先选职业（设计书 §2.4.1「开局选择职业」）。
	# 职业不可中途更换，所以选完才进据点，且面板里有二次确认防误点。
	_open_profession_picker()

## 职业选择面板：选完写入 GameState 再进据点
func _open_profession_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	_picker = ProfessionPicker.new()
	_picker.name = "ProfessionPicker"
	var vs := Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 320)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 180)))
	(_picker as Control).size = vs
	(_picker as Control).position = Vector2.ZERO
	add_child(_picker)
	_picker.connect("picked", Callable(self, "_on_profession_picked"))
	_picker.connect("cancelled", Callable(self, "_on_profession_cancelled"))
	_picker.call("open")

func _on_profession_picked(profession_id: String) -> void:
	GameState.profession_id = profession_id
	# 应用职业的初始好感与初始道具（设计书 §2.4.1「NPC 态度」「装备倾向」）
	var prof = load("res://scripts/profession.gd").new()
	prof.call("load_data")
	for k in (prof.call("start_affinity", profession_id) as Dictionary):
		GameState.add_affinity(str(k), int((prof.call("start_affinity", profession_id) as Dictionary)[k]))
	for item_id in (prof.call("start_items", profession_id) as Dictionary):
		var n := int((prof.call("start_items", profession_id) as Dictionary)[item_id])
		if GameState.inventory != null:
			GameState.inventory.add_item(str(item_id), n)
	GameState.save_game()
	SceneRouter.goto_town()

func _on_profession_cancelled() -> void:
	# 取消 = 回到主菜单（不能留在"已清档但没选职业"的半吊子状态）
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
		_picker = null
	_refresh()

var _picker: Control = null
