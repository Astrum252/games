## 据点场景：可走动的 Town/Hideout（设计书 §2.1）
## 功能地点是场景内实体，靠近按 E 交互，而非菜单按钮
extends Node2D

@onready var player: CharacterBody2D = $Player
@onready var prompt: Label = $UILayer/Prompt
@onready var dialog_panel: PanelContainer = $UILayer/DialogPanel
@onready var dialog_text: Label = $UILayer/DialogPanel/VBox/DialogText
@onready var dialog_hint: Label = $UILayer/DialogPanel/VBox/Hint

## 美术第九轮：章节相关的 UI（章节名 + 变化提示条）
var _chapter_label: Label = null
var _chapter_toast: Label = null

## 据点里五处功能建筑的「门口坐标」——与 town_decor / world_art 的房屋布局一一对应。
## 每个建筑上方常驻一枚金色中文招牌，靠近时招牌高亮 + 底部弹出交互提示，让玩家一眼知道
## 「哪间屋子是干什么的」（原来房子只是背景装饰，玩家完全不知道去哪、做什么）。
const BUILDING_LABELS := {
	"Forge": {"text": "锻造台", "hint": "强化角色"},
	"NPC": {"text": "林", "hint": "交谈 · 好感"},
	"Archive": {"text": "档案室", "hint": "查看剧情"},
	"Portal": {"text": "出发营地", "hint": "开始新一局"},
	"Reset": {"text": "调试石", "hint": "重置存档"},
}
var _sign_nodes: Dictionary = {}     # action/node name -> Array[Node]（Label 节点集合）
var _sign_bg: Dictionary = {}       # 节点名 -> PanelContainer 背景（用于靠近高亮）

var _nearby: Node2D = null
var _dialog_open := false
var _dialog_lines: Array[String] = []
var _dialog_index := 0
var _level_panel: PanelContainer = null
var _level_list: VBoxContainer = null
var _level_open := false

## 320×180 逻辑分辨率下的移动速度。
## 据点没有战斗压力，走路要轻快：88（约 1.6 倍战斗速 53.75）。
## 历史：40 → 62 → 88，玩家两次反馈"还是慢"。
const SPEED := 88.0
const INTERACT_DIST := 22.0
const FontUtil := preload("res://scripts/font_util.gd")
const PAUSE_MENU_SCENE := preload("res://scenes/pause_menu.tscn")
const ProfessionVisual := preload("res://scripts/profession_visual.gd")
const ChapterState := preload("res://scripts/chapter_state.gd")

func _ready() -> void:
	_mount_terrain()          # 阶段 A：据点也铺 8px 地砖，与战斗场连续
	_build_building_signs()   # 功能建筑常驻中文招牌（靠近高亮）
	_style_prompt()           # 交互提示做成居中胶囊条
	_refresh_info()
	GameState.state_changed.connect(_refresh_info)
	_close_dialog()
	_build_level_panel()
	_mount_pause_menu()       # 美术第六轮：据点也能 ESC 调音量 / 回主菜单 / 退出
	_apply_profession_look()  # 美术第九轮：职业外观（设计书 §4.3.1）
	_apply_chapter_look()     # 美术第九轮：章节视觉变化（设计书 §4.3.2）
	Bgm.play("town")   # 美术第六轮：按场景切 BGM

## 美术第九轮：按当前章节调整据点外观（设计书 §4.3.2「章节推进要有可见的世界变化」）。
## 设计书要求"同一据点在后期章节应有新设施、新居民、旧物移位"，
## 且"场景复用时的状态差异必须明显"。这里只改色调与变化物件，不换地图（§1.8 规模红线）。
func _apply_chapter_look() -> void:
	var ch := ChapterState.chapter_of(GameState.cleared_levels)
	# world_art 不是 town 的直接子节点（挂在 TownDecor 下），所以必须递归找。
	# 直接遍历 get_children() 会静默找不到，章节永远停在 1 —— 踩过一次。
	for n in _find_world_art(self):
		n.set("chapter", ch)
		n.queue_redraw()
	# 章节名常驻在画面右上角（玩家随时知道自己打到哪了）
	_ensure_chapter_label()
	if _chapter_label != null:
		_chapter_label.text = ChapterState.chapter_name(ch)
	# 刚进新章：把"这里变了什么"说给玩家听（否则变化容易被忽略）
	var marks: Array = ChapterState.new_marks(ch)
	if not marks.is_empty():
		_show_chapter_change(marks)

## 递归找所有 world_art 节点（据点里挂在 TownDecor 下，不是直接子节点）
func _find_world_art(n: Node) -> Array:
	var out: Array = []
	if n.get_script() != null and str(n.get_script().resource_path).ends_with("world_art.gd"):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find_world_art(c))
	return out

## 章节名标签：右上角常驻，玩家随时知道自己打到哪一章了。
func _ensure_chapter_label() -> void:
	if _chapter_label != null and is_instance_valid(_chapter_label):
		return
	_chapter_label = Label.new()
	_chapter_label.name = "ChapterLabel"
	_chapter_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chapter_label.add_theme_font_size_override("font_size", 7)
	_chapter_label.add_theme_color_override("font_color", Color(0.72, 0.76, 0.84, 0.85))
	_chapter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var fnt := FontUtil.get_font()
	if fnt != null:
		_chapter_label.add_theme_font_override("font", fnt)
	# 必须单独挂到一个更高的 CanvasLayer：UILayer 的 layer=1，
	# 而据点的房屋/屋顶在世界层之上，直接加进 UILayer 会被屋顶压住（实测被切）。
	var top := CanvasLayer.new()
	top.name = "TopUI"
	top.layer = 6                      # 高于 HUD(1) 与暂停菜单(5)
	add_child(top)
	top.add_child(_chapter_label)
	# CanvasLayer 下的 Control 锚点会退化，必须显式给位置与尺寸（踩过的坑）
	# UILayer 用 320×180 屏幕坐标。
	# 放左上角而不是右上角：右上角被房屋屋顶和 HUD 压住，7 号字会被切顶（实测两次）。
	# 左上角是天空/远景区域，干净。
	_chapter_label.position = Vector2(6, 4)
	_chapter_label.size = Vector2(120, 12)
	_chapter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

## 章节变化提示：底部居中一条，几秒后淡出。
## 不做成弹窗 —— 玩家刚进据点只想走动，不该被强制读文字。
func _show_chapter_change(marks: Array) -> void:
	var text := "据点变了：" + "、".join(marks)
	if _chapter_toast == null:
		_chapter_toast = Label.new()
		_chapter_toast.name = "ChapterToast"
		_chapter_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chapter_toast.add_theme_font_size_override("font_size", 7)
		_chapter_toast.add_theme_color_override("font_color", Color(1.0, 0.86, 0.5, 1.0))
		_chapter_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var fnt := FontUtil.get_font()
		if fnt != null:
			_chapter_toast.add_theme_font_override("font", fnt)
		$UILayer.add_child(_chapter_toast)
	_chapter_toast.text = text
	_chapter_toast.position = Vector2(0, 150)
	_chapter_toast.size = Vector2(320, 10)
	_chapter_toast.modulate.a = 0.0
	var tw := _chapter_toast.create_tween()
	tw.tween_property(_chapter_toast, "modulate:a", 1.0, 0.5)
	tw.tween_interval(3.0)
	tw.tween_property(_chapter_toast, "modulate:a", 0.0, 0.8)

## 美术第九轮：按职业换主角外观（设计书 §4.3.1「职业要在一眼可见的层面区分开」）。
## 据点场景的玩家节点是 tscn 里直接写死 player_frames.tres 的，
## 所以光改 player.gd 对据点无效 —— 玩家在据点里看不出自己选了谁。
func _apply_profession_look() -> void:
	var pn := get_node_or_null("Player")
	if pn == null:
		return
	var spr := pn.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if spr == null:
		return
	var path := ProfessionVisual.frames_path_from_state(get_tree())
	if not ResourceLoader.exists(path):
		return
	var sf := load(path) as SpriteFrames
	if sf != null:
		spr.sprite_frames = sf
		if sf.has_animation("idle"):
			spr.play("idle")

## 据点里的暂停/设置菜单（没有"本局"概念，菜单项换成 回主菜单 / 退出游戏）
func _mount_pause_menu() -> void:
	var pm := PAUSE_MENU_SCENE.instantiate() as Control
	if pm == null:
		return
	pm.name = "PauseMenu"
	$UILayer.add_child(pm)
	if pm.has_method("set_context"):
		pm.call("set_context", "town")

var _prompt_bg: Panel = null

## 交互提示胶囊：底部居中的深色圆角条 + 青色边 + 中文字体。靠近建筑时才显示。
func _style_prompt() -> void:
	if prompt == null:
		return
	var font := FontUtil.get_font()
	if font != null:
		prompt.add_theme_font_override("font", font)
	prompt.add_theme_font_size_override("font_size", 8)
	prompt.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0, 1.0))
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 用独立 Panel 作底衬，跟随提示文字显示/隐藏
	_prompt_bg = Panel.new()
	_prompt_bg.name = "PromptBg"
	_prompt_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_bg.z_index = -1
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, 0.92)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.4, 0.988, 0.945, 0.9)
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 2
	_prompt_bg.add_theme_stylebox_override("panel", sb)
	_prompt_bg.visible = false
	prompt.get_parent().add_child(_prompt_bg)

## 显示交互提示（自动测量文本宽度并把胶囊居中放在屏幕底部）
func _show_prompt(text: String) -> void:
	prompt.text = text
	prompt.show()
	if _prompt_bg != null:
		var w: float = minf(210.0, 46.0 + float(text.length()) * 8.2)
		_prompt_bg.position = Vector2(160.0 - w * 0.5, 136.0)
		_prompt_bg.size = Vector2(w, 17.0)
		_prompt_bg.show()
	prompt.position = Vector2(60.0, 136.0)
	prompt.size = Vector2(200.0, 17.0)

func _hide_prompt() -> void:
	prompt.hide()
	if _prompt_bg != null:
		_prompt_bg.hide()

## 在每间功能建筑门口上方添加一枚常驻像素招牌：
##   深色底 + 金色描边 + 中文名 + 副标题（干什么用），靠近时边框变青、底色变亮、轻微上浮。
## 这样玩家一眼就能知道「那几间房子分别是干什么的」，而不是无意义的背景。
func _build_building_signs() -> void:
	var ui := get_node_or_null("UILayer")
	if ui == null:
		return
	var font := FontUtil.get_font()
	for child in $Interactables.get_children():
		if not (child is Node2D):
			continue
		var key := str(child.name)
		if not BUILDING_LABELS.has(key):
			continue
		var cfg: Dictionary = BUILDING_LABELS[key]
		# 招牌放在门口图标正下方（y 偏移 +14），不遮住建筑立面和功能图标
		var sign_y: float = child.position.y + 14.0
		var panel := PanelContainer.new()
		panel.name = "Sign_" + key
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_theme_stylebox_override("panel", _sign_style(false))
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 0)
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(vb)

		var title := Label.new()
		title.name = "Title"
		title.text = str(cfg["text"])
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 7)
		title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45, 1.0))
		if font != null:
			title.add_theme_font_override("font", font)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(title)

		ui.add_child(panel)
		# CanvasLayer 用的是屏幕坐标（0..320, 0..180），Interactables 是相机中心为原点的世界坐标
		# （相机在 (0,0)，所以 屏幕坐标 = 世界坐标 + (160, 90)）。
		var screen_pos := Vector2(160.0 + child.position.x - 22.0, 90.0 + sign_y)
		panel.position = screen_pos
		panel.custom_minimum_size = Vector2(44, 0)
		panel.size = Vector2(44, 12)
		_sign_nodes[key] = [title]
		_sign_bg[key] = panel

func _sign_style(active: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.075, 0.92 if active else 0.68)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.4, 0.988, 0.945, 0.95) if active else Color(0.85, 0.68, 0.32, 0.55)
	sb.set_corner_radius_all(1)
	sb.content_margin_left = 1.0
	sb.content_margin_right = 1.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	return sb

## 每帧轻微浮动招牌（选中的更明显）：纯表现，不影响任何逻辑
func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for key in _sign_bg.keys():
		var panel := _sign_bg[key] as PanelContainer
		if panel == null:
			continue
		var active: bool = _nearby != null and str(_nearby.name) == key
		var base_y: float = float(_sign_base_y(key))
		panel.position.y = base_y + sin(t * 2.2 + float(key.hash() % 10)) * (1.6 if active else 0.7)
		panel.modulate = Color(1, 1, 1, 1.0 if active else 0.86)

func _sign_base_y(key: String) -> float:
	for child in $Interactables.get_children():
		if str(child.name) == key:
			return 90.0 + (child as Node2D).position.y + 15.0
	return 0.0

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
	# 美术升级：驱动玩家精灵动画（原来据点里从来没人切动画，永远定格 idle_0 第一帧 = 看起来像死人）
	_update_player_anim(input)

	if not _dialog_open:
		_check_nearby()
	# 注：E 键交互在 _unhandled_input 中处理

## 据点玩家的动画与朝向：移动时播 walk 循环，停下播 idle 呼吸循环，按横向输入翻转。
func _update_player_anim(input: Vector2) -> void:
	var spr := player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if spr == null or spr.sprite_frames == null:
		return
	var target := "walk" if input.length() > 0.01 else "idle"
	if spr.sprite_frames.has_animation(target) and spr.animation != target:
		spr.play(target)
	elif not spr.is_playing():
		spr.play(target)
	if absf(input.x) > 0.1:
		spr.flip_h = input.x < 0.0

func _unhandled_input(event: InputEvent) -> void:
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
		if _nearby != null and _sign_bg.has(str(_nearby.name)):
			(_sign_bg[str(_nearby.name)] as PanelContainer).add_theme_stylebox_override("panel", _sign_style(false))
		_nearby = closest
		if _nearby:
			var key := str(_nearby.name)
			if _sign_bg.has(key):
				(_sign_bg[key] as PanelContainer).add_theme_stylebox_override("panel", _sign_style(true))
			_show_prompt("[E] " + str(_nearby.get("label")))
		else:
			_hide_prompt()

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
	# UI 升级：对话框做成底部字幕条（像素风：深色底 + 金色描边 + 淡入），
	# 并保证字体走 FontUtil（原 tscn 里没挂中文字体，靠系统 fallback）。
	dialog_panel.show()
	dialog_panel.modulate = Color(0, 0, 0, 0)
	_style_dialog()
	var tw := create_tween()
	tw.tween_property(dialog_panel, "modulate", Color(1, 1, 1, 1), 0.16)
	_render_dialog()

## 对话框统一样式：底部字幕条，圆角 + 金色边框 + 像素阴影。
func _style_dialog() -> void:
	if dialog_panel == null:
		return
	var font := FontUtil.get_font()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.043, 0.062, 0.95)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(1.0, 0.82, 0.42, 0.85)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8.0
	sb.content_margin_top = 5.0
	sb.content_margin_right = 8.0
	sb.content_margin_bottom = 4.0
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(0, 2)
	dialog_panel.add_theme_stylebox_override("panel", sb)
	# 定位：底部居中，宽 296
	dialog_panel.anchor_left = 0.5
	dialog_panel.anchor_right = 0.5
	dialog_panel.anchor_top = 1.0
	dialog_panel.anchor_bottom = 1.0
	dialog_panel.offset_left = -148.0
	dialog_panel.offset_right = 148.0
	dialog_panel.offset_top = -58.0
	dialog_panel.offset_bottom = -22.0
	dialog_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dialog_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if dialog_text != null:
		if font != null:
			dialog_text.add_theme_font_override("font", font)
		dialog_text.add_theme_font_size_override("font_size", 8)
		dialog_text.add_theme_color_override("font_color", Color(0.93, 0.95, 0.98, 1.0))
		dialog_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dialog_text.custom_minimum_size = Vector2(280, 0)
		dialog_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if dialog_hint != null:
		if font != null:
			dialog_hint.add_theme_font_override("font", font)
		dialog_hint.add_theme_font_size_override("font_size", 6)
		dialog_hint.add_theme_color_override("font_color", Color(0.4, 0.988, 0.945, 0.9))
		dialog_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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

func _refresh_info() -> void:
	# UI 升级：资源状态用底部 HUD 左侧 chips 展示（◆材料 / ▲灰烬Lv / ♥林好感），右侧只放操作提示
	var hud := get_node_or_null("UILayer/HUD")
	if hud == null:
		return
	if hud.has_method("set_chips"):
		hud.call("set_chips", {
			"materials": "材料 %d" % GameState.materials,
			"level": "灰烬 Lv.%d" % GameState.get_level("ash"),
			"affinity": "林 好感 %d" % GameState.get_affinity("lin"),
			# 美术第七轮：荣誉档位（设计书 §1.6「影响你被世界对待的方式」）
			"honor": "%s %d" % [GameState.honor_tier_name(), GameState.honor],
		})
	hud.call("set_info", "方向键移动 · 靠近建筑按 [E] 交互")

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
