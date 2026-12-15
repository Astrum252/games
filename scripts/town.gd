## 据点场景：可走动的 Town/Hideout（设计书 §2.1）
## 功能地点是场景内实体，靠近按 E 交互，而非菜单按钮
extends Node2D

@onready var player: CharacterBody2D = $Player
@onready var prompt: Label = $UILayer/Prompt
@onready var hint_bar: Label = $UILayer/HintBar
@onready var dialog_panel: PanelContainer = $UILayer/DialogPanel
@onready var dialog_text: Label = $UILayer/DialogPanel/VBox/DialogText
@onready var dialog_hint: Label = $UILayer/DialogPanel/VBox/Hint
@onready var _anim: AnimatedSprite2D = $Player/AnimatedSprite2D

var _nearby: Node2D = null
var _dialog_open := false
var _dialog_lines: Array[String] = []
var _dialog_index := 0
var _level_panel: PanelContainer = null
var _level_list: VBoxContainer = null
var _level_open := false
var _bag: Control = null

## 320×180 逻辑分辨率下的移动速度。
## 据点没有战斗压力，走路要轻快：88（约 1.6 倍战斗速 53.75）。
## 历史：40 → 62 → 88，玩家两次反馈"还是慢"。
const SPEED := 88.0
const INTERACT_DIST := 20.0
const FontUtil := preload("res://scripts/font_util.gd")

func _ready() -> void:
	_mount_terrain()          # 阶段 A：据点也铺 8px 地砖，与战斗场连续
	_setup_fonts()
	_mount_bag()              # 据点里也能按 Tab 看背包（与营地/战斗同一份 GameState.inventory）
	$UILayer/HUD.set_info("")  # 据点自己的信息都在画面内，不占右上角（原来长句会压在屋顶上）
	GameState.state_changed.connect(_refresh_info)
	_close_dialog()
	_refresh_info()          # ← 初始就要填一次：原来只有 state_changed 触发才刷新，进场时底部信息栏是空的
	_build_level_panel()
	_mount_settings()
	_mount_ambient()

## 环境音（town_amb）：节点随场景释放自动停
func _mount_ambient() -> void:
	var script := load("res://scripts/ambient.gd")
	if script == null:
		return
	var amb: Node = (script as GDScript).new()
	if amb == null:
		return
	amb.set("_track", "town")
	amb.name = "Ambient"
	add_child(amb)

## 设置面板（Esc 打开）：只在场景里挂一个实例
func _mount_settings() -> void:
	var existing := get_tree().get_first_node_in_group("settings_panel")
	if existing != null and is_instance_valid(existing):
		return
	var script := load("res://scripts/settings_panel.gd")
	if script == null:
		return
	var sp: CanvasLayer = (script as GDScript).new() as CanvasLayer
	if sp == null:
		return
	sp.name = "SettingsPanel"
	add_child(sp)

## 中文字体统一走 FontUtil（禁止 ThemeDB.fallback_font）
func _setup_fonts() -> void:
	var f := FontUtil.get_font()
	if f == null:
		return
	for l in [prompt, hint_bar, dialog_text, dialog_hint]:
		if l is Label:
			(l as Label).add_theme_font_override("font", f)

## 据点也能看背包：Tab / I 开关，Esc 关（bag_panel.gd 自己监听输入）
func _mount_bag() -> void:
	var layer := CanvasLayer.new()
	layer.name = "BagLayer"
	layer.layer = 11
	add_child(layer)
	var scene := load("res://scenes/bag_panel.tscn") as PackedScene
	if scene == null:
		return
	_bag = scene.instantiate() as Control
	if _bag == null:
		return
	layer.add_child(_bag)
	if _bag.has_method("bind_inventory"):
		_bag.call("bind_inventory", GameState.inventory)

func _bag_is_open() -> bool:
	return _bag != null and _bag.has_method("is_open") and bool(_bag.call("is_open"))

## 阶段 A：据点铺地砖（复用战场同一套 terrain.gd，只注入地点色）
## 注意：terrain.gd 从世界原点 (0,0) 向右下铺 41×23 格，
## 而据点相机中心在 (0,0)、视野是 -160..160 × -90..90。
## 不减偏移的话地砖只会出现在右下角一块（已踩过）。
func _mount_terrain() -> void:
	var script = load("res://scripts/terrain.gd")
	if script == null:
		return
	var node = script.new()
	node.name = "TerrainRoot"
	node.position = Vector2(-160, -90)   # 把铺砖原点对齐到视口左上角
	if "area_id" in node:
		node.set("area_id", "home")      # 据点用暖橙色板（与城郊土黄区分）
	add_child(node)
	move_child(node, 0)

func _physics_process(delta: float) -> void:
	if _level_open:
		# 选关界面打开时冻结移动，避免误操作
		player.velocity = Vector2.ZERO
		player.move_and_slide()
		return

	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	player.velocity = input * SPEED
	player.move_and_slide()

	# 走动动画 + 左右朝向（据点里没有鼠标瞄准，用移动方向）
	if _anim != null and _anim.sprite_frames != null:
		if input != Vector2.ZERO and input.x != 0.0:
			_anim.flip_h = input.x < 0.0
		var anim_name := "walk" if input != Vector2.ZERO else "idle"
		if _anim.sprite_frames.has_animation(anim_name) and _anim.animation != anim_name:
			_anim.play(anim_name)

	if not _dialog_open and not _bag_is_open():
		_check_nearby()
	# 注：E 键交互在 _unhandled_input 中处理

func _unhandled_input(event: InputEvent) -> void:
	if _bag_is_open():
		return      # 背包开着时按键归背包面板
	# 键盘连发（按住 E 不放时系统会持续发送 pressed+echo）：不能当成新的交互触发，
	# 否则按住 E 一秒能跟同一个人「交谈」几十次（好感飞涨）。和 camp.gd / bag_panel.gd 一致。
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	if _level_open:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_close_level_panel()
		elif event is InputEventKey and event.pressed and (event.keycode == KEY_E or event.keycode == KEY_ENTER):
			# E 键确认焦点按钮（与据点统一的交互键）
			var focused := get_viewport().gui_get_focus_owner()
			if focused is Button:
				(focused as Button).pressed.emit()
		return
	if _dialog_open:
		if event is InputEventKey and event.pressed and (event.keycode == KEY_E or event.keycode == KEY_SPACE or event.keycode == KEY_ENTER):
			_advance_dialog()
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_E and _nearby:
		_interact()

func _check_nearby() -> void:
	var closest: Node2D = null
	var closest_dist := INTERACT_DIST
	for spot in $Interactables.get_children():
		if spot is Node2D:
			var d := player.global_position.distance_to(spot.global_position)
			if d < closest_dist:
				closest_dist = d
				closest = spot
	if closest != _nearby:
		if _nearby != null and is_instance_valid(_nearby) and "near" in _nearby:
			_nearby.set("near", false)
		_nearby = closest
		if _nearby:
			if "near" in _nearby:
				_nearby.set("near", true)
			prompt.text = "[E] " + str(_nearby.get("label"))
			prompt.show()
		else:
			prompt.hide()

func _interact() -> void:
	if not _nearby:
		return
	var action := str(_nearby.get("action"))
	match action:
		"upgrade":
			_do_upgrade()
		"affinity":
			_do_affinity()
		"archive":
			_show_archive()
		"portal":
			# M1 肉鸽结构：据点 → 营地（在那里出发开始新一局）
			SceneRouter.goto_camp()
		"reset":
			GameState.reset_save()
			_show_dialog(["存档已清空（调试）。"])

func _do_upgrade() -> void:
	# 设计书：每个养成动作带角色信息
	var chars = DataLoader.get_characters()
	if chars.is_empty():
		_show_dialog(["数据异常：角色表为空。"])
		return
	var c: Dictionary = chars[0]
	var id := str(c.get("id", "ash"))
	var name := str(c.get("name", "灰烬"))
	var lvl := GameState.get_level(id)
	var cost := lvl * 2
	if GameState.upgrade_character(id):
		_show_dialog([
			"【锻造台·强化】",
			"%s 的「%s」强化到 Lv.%d" % [name, c.get("weapon", "武器"), lvl + 1],
			"%s 的往事：%s" % [name, c.get("bio", "")],
			"消耗材料 %d，剩余 %d" % [cost, GameState.materials],
		])
	else:
		_show_dialog(["【锻造台】", "材料不足：强化需要 %d，当前 %d" % [cost, GameState.materials], "去关卡战斗可获得材料。"])

func _do_affinity() -> void:
	var chars = DataLoader.get_characters()
	if chars.is_empty():
		return
	var c: Dictionary = chars[1] if chars.size() > 1 else chars[0]
	var id := str(c.get("id", "lin"))
	var name := str(c.get("name", "林"))
	GameState.add_affinity(id, 1)
	var aff := GameState.get_affinity(id)
	var lines := [
		"【与 %s 交谈】" % name,
		str(c.get("bio", "")),
		"好感 +1 → %d" % aff,
	]
	if GameState.is_story_unlocked("story_" + id):
		lines.append("★ 角色线已解锁：可在档案室查看")
	_show_dialog(lines)

func _show_archive() -> void:
	var lines: Array[String] = ["【角色档案室】"]
	for id in GameState.unlocked_story:
		var story := DataLoader.get_story(id)
		if story.is_empty():
			continue
		lines.append("★ " + str(story.get("title", id)))
		for l in story.get("lines", []):
			lines.append("  " + str(l))
	if lines.size() == 1:
		lines.append("暂无解锁的剧情。提升好感与等级来解锁角色线。")
	_show_dialog(lines)

func _show_dialog(lines: Array) -> void:
	_dialog_lines.clear()
	for l in lines:
		_dialog_lines.append(str(l))
	_dialog_index = 0
	_dialog_open = true
	prompt.hide()
	dialog_panel.show()
	_render_dialog()

func _render_dialog() -> void:
	if _dialog_index < _dialog_lines.size():
		dialog_text.text = _dialog_lines[_dialog_index]
		dialog_hint.text = "[E/空格] 下一页 (%d/%d)" % [_dialog_index + 1, _dialog_lines.size()]
	else:
		_close_dialog()

func _advance_dialog() -> void:
	_dialog_index += 1
	_render_dialog()

func _close_dialog() -> void:
	_dialog_open = false
	dialog_panel.hide()
	if _nearby != null:
		prompt.text = "[E] " + str(_nearby.get("label"))
		prompt.show()

func _refresh_info() -> void:
	if hint_bar != null:
		hint_bar.text = "落脚点 · 材料 %d · 灰烬 Lv.%d · 林 %d    [WASD] 移动  [E] 交互  [Tab] 背包" % [
			GameState.materials,
			GameState.get_level("ash"),
			GameState.get_affinity("lin"),
		]

# ---------------- 选关界面（设计书 §2.6 一关一设计） ----------------
## 纯代码构建，避免手写复杂 tscn 破坏中文与引号
func _build_level_panel() -> void:
	if _level_panel != null:
		return
	_level_panel = PanelContainer.new()
	_level_panel.name = "LevelPanel"
	_level_panel.visible = false
	_level_panel.z_index = 10

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.043, 0.047, 0.063, 0.97)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.4, 0.988, 0.945, 0.85)
	sb.content_margin_left = 5.0
	sb.content_margin_top = 4.0
	sb.content_margin_right = 5.0
	sb.content_margin_bottom = 4.0
	_level_panel.add_theme_stylebox_override("panel", sb)

	# 居中放置（锚点）——阶段二 §2.1：320 基准，÷4
	_level_panel.anchor_left = 0.5
	_level_panel.anchor_top = 0.5
	_level_panel.anchor_right = 0.5
	_level_panel.anchor_bottom = 0.5
	_level_panel.offset_left = -68.0
	_level_panel.offset_top = -48.0
	_level_panel.offset_right = 68.0
	_level_panel.offset_bottom = 48.0

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 2)
	_level_panel.add_child(root_vb)

	var font := FontUtil.get_font()

	var title := Label.new()
	title.text = "选择关卡"
	title.add_theme_font_size_override("font_size", 8)
	title.add_theme_color_override("font_color", Color(0.4, 0.988, 0.945, 1))
	if font != null:
		title.add_theme_font_override("font", font)
	root_vb.add_child(title)

	var sep := HSeparator.new()
	root_vb.add_child(sep)

	_level_list = VBoxContainer.new()
	_level_list.add_theme_constant_override("separation", 2)
	_level_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vb.add_child(_level_list)

	var hint := Label.new()
	hint.text = "[E] 进入  ·  [Esc] 关闭"
	hint.add_theme_font_size_override("font_size", 6)
	hint.add_theme_color_override("font_color", Color(0.6, 0.65, 0.7, 1))
	if font != null:
		hint.add_theme_font_override("font", font)
	root_vb.add_child(hint)

	$UILayer.add_child(_level_panel)

## 胜利条件的中文名
func _victory_label(v: String) -> String:
	match v.to_lower():
		"kill": return "击杀计数"
		"time": return "限时抵御"
		"target": return "击破目标"
		_: return v

func _open_level_panel() -> void:
	if _level_panel == null:
		_build_level_panel()
	_refresh_level_list()
	_level_open = true
	_level_panel.show()

func _close_level_panel() -> void:
	_level_open = false
	if _level_panel != null:
		_level_panel.hide()

## 重建关卡按钮列表
func _refresh_level_list() -> void:
	if _level_list == null:
		return
	for c in _level_list.get_children():
		c.queue_free()

	var levels: Array = DataLoader.get_levels()
	if levels.is_empty():
		var l := Label.new()
		l.text = "（关卡数据缺失）"
		_level_list.add_child(l)
		return

	var font := FontUtil.get_font()
	for i in range(levels.size()):
		var lv: Dictionary = levels[i]
		var lid := str(lv.get("id", ""))
		var lname := str(lv.get("name", lid))
		var ldesc := str(lv.get("desc", ""))
		var victory := _victory_label(str(lv.get("victory", "")))
		var cleared := GameState.is_level_cleared(lid)

		var btn := Button.new()
		btn.name = "Level_" + lid
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 14)
		var mark := "★ " if cleared else "  "
		btn.text = "%d. %s%s\n     %s · %s%s" % [
			i + 1, mark, lname, ldesc, victory,
			("  [已通关]" if cleared else "")
		]
		if font != null:
			btn.add_theme_font_override("font", font)
		btn.add_theme_font_size_override("font_size", 6)
		btn.pressed.connect(_on_level_chosen.bind(lid))
		_level_list.add_child(btn)

		# 第一个关卡设为默认焦点，方便纯键盘操作
		if i == 0:
			btn.grab_focus()

## 选中关卡 → 写入 GameState → 进战斗
func _on_level_chosen(level_id: String) -> void:
	GameState.select_level(level_id)
	_close_level_panel()
	SceneRouter.goto_battle()
