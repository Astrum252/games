## 标题画面逻辑（2026-12-16）
## 启动 → 标题（夜晚远山/归乡的路/孤身旅人 + 标题「长路」+ 副标题 + 三项菜单）
##   ↑↓ 选择，E/Enter 确认，也可数字键 1/2/3
##   开始旅程 → 淡出后进据点（SceneRouter.goto_town）
##   设置 → 复用 settings_panel（Esc 关闭）
##   退出游戏 → get_tree().quit()
## 背景绘制在 title_scene.gd（子节点 Background），文字与菜单由本脚本的 TitleUI 自绘。
## 本脚本不读写存档；音效经 Sfx autoload（缺失时静默）。
extends Node2D

const ProfessionPicker := preload("res://scripts/profession_picker.gd")
var _picker: Node = null
var _pending_depart := false

const FontUtil := preload("res://scripts/font_util.gd")
const SETTINGS_SCRIPT := preload("res://scripts/settings_panel.gd")

const MENU := ["开始旅程", "设置", "退出游戏"]
const TITLE_MAIN := "长 路"
const TAGLINE := "一场仗打完了。你在离家很远的地方，现在要回去。"
const SUBLINE := "— 肉鸽 · 动作 · 战后归乡 —"
const HINTS := "↑↓ 选择　　E / Enter 确认"

var _ui: CanvasItem = null
var _sel := 0
var _t := 0.0
var _font: Font = null
var _title_font: Font = null
var _settings: CanvasLayer = null
var _leaving := false
var _entering := 0.0
var _fading := 0.0
var _intro := 0.0
# 供 UIRoot 自绘读取（常量不能经 Object.get 读取，统一放实例字段）
var _menu_items: Array = MENU
var _title_main: String = TITLE_MAIN
var _tagline: String = TAGLINE
var _subline: String = SUBLINE
var _hints: String = HINTS

func _ready() -> void:
	add_to_group("title_screen")
	_font = FontUtil.get_font()
	_title_font = _make_title_font()
	var canvas := CanvasLayer.new()
	canvas.name = "TitleLayer"
	canvas.layer = 30
	add_child(canvas)
	_ui = UIRoot.new()
	_ui.owner_title = self
	canvas.add_child(_ui)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 设置面板（标题页也能调音量/全屏）
	_settings = SETTINGS_SCRIPT.new() as CanvasLayer
	if _settings != null:
		_settings.name = "SettingsPanel"
		add_child(_settings)
	_intro = 0.0
	_entering = 0.0
	set_process(true)

## 标题字体：优先用带衬线的中文字体（Noto Serif SC / 宋体），更有书卷与归途的意境；
## 取不到时退回 FontUtil 的系统黑体。
func _make_title_font() -> Font:
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Noto Serif SC", "Source Han Serif SC", "SimSun", "STSong", "Microsoft YaHei"])
	sys.allow_system_fallback = true
	sys.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	if sys.has_char("路".unicode_at(0)):
		return sys
	return FontUtil.get_font()

func _unhandled_input(event: InputEvent) -> void:
	if _leaving or not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if _settings != null and bool(_settings.call("is_open")):
		return   # 设置面板打开时按键归它
	match k.keycode:
		KEY_UP, KEY_W:
			_sel = (_sel + MENU.size() - 1) % MENU.size()
			_sfx("pickup", -6.0, 1.35)
		KEY_DOWN, KEY_S:
			_sel = (_sel + 1) % MENU.size()
			_sfx("pickup", -6.0, 1.35)
		KEY_E, KEY_ENTER, KEY_SPACE:
			_activate(_sel)
		KEY_1:
			_activate(0)
		KEY_2:
			_activate(1)
		KEY_3:
			_activate(2)
		_:
			return
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

func _activate(idx: int) -> void:
	match idx:
		0:
			_start_journey()
		1:
			if _settings != null and _settings.has_method("toggle"):
				_settings.call("toggle")
		2:
			get_tree().quit()

func _start_journey() -> void:
	if _leaving:
		return
	# 合并轮：先选职业（设计书 §2.4.1「开局选择职业，职业是出身身份」）。
	# 已经选过就不再问（读档进来的人不该被重选）。
	if str(GameState.profession_id) == "":
		_open_profession_picker()
		return
	_leaving = true
	_entering = 0.0
	_sfx("pickup", -3.0, 0.8)

## 合并轮：职业选择（§2.4.1）
func _open_profession_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		return
	if not ResourceLoader.exists("res://scripts/profession_picker.gd"):
		# 没有选择器就直接走（不让玩家卡住）
		_leaving = true
		_entering = 0.0
		return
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
	var aff: Dictionary = prof.call("start_affinity", profession_id)
	for k in aff:
		GameState.add_affinity(str(k), int(aff[k]))
	var items: Dictionary = prof.call("start_items", profession_id)
	for item_id in items:
		if GameState.inventory != null:
			GameState.inventory.add_item(str(item_id), int(items[item_id]))
	GameState.save_game()
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
		_picker = null
	# 选完直接出发
	_leaving = true
	_entering = 0.0
	_sfx("pickup", -3.0, 0.8)

func _on_profession_cancelled() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
		_picker = null

func _sfx(name: String, vol_db: float = 0.0, pitch: float = 1.0) -> void:
	if not is_inside_tree():
		return
	var s := get_node_or_null("/root/Sfx")
	if s != null and s.has_method("play"):
		s.call("play", name, vol_db, pitch)

func _process(delta: float) -> void:
	_t += delta
	_intro = minf(1.0, _intro + delta / 0.9)
	if _leaving:
		_entering += delta
		if _entering >= 0.45:
			_leaving = false
			_entering = 0.0
			SceneRouter.goto_town()
	if _ui != null:
		_ui.queue_redraw()

## 按钮/菜单是否处于“可交互”状态（测试用）
func get_selected() -> int:
	return _sel

func debug_state() -> Dictionary:
	return {"sel": _sel, "leaving": _leaving, "intro": _intro, "items": MENU}


## 自绘 UI 根：标题、副标题、菜单（选中行琥珀色 + 左右饰线）、底部提示、版本号
class UIRoot extends Control:
	var owner_title: Node2D = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(false)

	func _draw() -> void:
		if owner_title == null:
			return
		var p = owner_title
		var font: Font = p.get("_font")
		var tfont: Font = p.get("_title_font")
		if font == null:
			return
		var intro := float(p.get("_intro"))
		var tt := float(p.get("_t"))
		var sel := int(p.get("_sel"))
		var leaving := bool(p.get("_leaving"))
		var ent := float(p.get("_entering"))
		var vw := 320.0
		var vh := 180.0
		# 淡入（标题页进场 0.9s）与淡出（进入据点 0.45s）
		var master_a := intro
		if leaving:
			master_a *= clampf(1.0 - ent / 0.45, 0.0, 1.0)
		# ---- 主标题：长 路（衬线、大字、暖白；带一点金色渐变感：底部暗金） ----
		var title: String = str(p.get("_title_main"))
		var ts := 42
		var tf: Font = tfont if tfont != null else font
		var tw := tf.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
		var tx := (vw - tw) * 0.5
		var ty := 58.0
		# 标题后的微弱暖光（让字从夜色里浮出来）
		_draw_glow(Vector2(vw * 0.5, ty - 12.0), 190.0, Color(1.0, 0.72, 0.42, 0.10 * master_a))
		# 字影（右下 2px 深色）
		_dtext(tf, title, Vector2(tx + 2.0, ty + 2.0), ts, Color(0.02, 0.015, 0.01, 0.85 * master_a))
		# 主字：暖白
		_dtext(tf, title, Vector2(tx, ty), ts, Color(0.97, 0.93, 0.84, master_a))
		# 标题下细金线与菱形（沿用结算面板的视觉符号）
		var ly := ty + 13.0
		var la := 0.55 * master_a
		_draw_rect(Rect2(vw * 0.5 - 46.0, ly, 38.0, 1.0), Color(0.9, 0.72, 0.42, la))
		_draw_rect(Rect2(vw * 0.5 + 8.0, ly, 38.0, 1.0), Color(0.9, 0.72, 0.42, la))
		_draw_diamond(Vector2(vw * 0.5, ly + 0.5), 2.6, Color(0.96, 0.82, 0.5, 0.9 * master_a))
		# ---- 副标题：一句归途的话 ----
		var tag: String = str(p.get("_tagline"))
		var ss := 8
		var sw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, ss).x
		_dtext(font, tag, Vector2((vw - sw) * 0.5, ly + 16.0), ss, Color(0.82, 0.80, 0.74, 0.88 * master_a))
		var sub: String = str(p.get("_subline"))
		var us := 7
		var uw := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, us).x
		_dtext(font, sub, Vector2((vw - uw) * 0.5, ly + 28.0), us, Color(0.60, 0.60, 0.62, 0.75 * master_a))
		# ---- 菜单：三行，选中项琥珀金 + 左右饰线 + 呼吸 ----
		var items: Array = p.get("_menu_items")
		var base_y := 128.0
		var gap := 14.0
		for i in items.size():
			var y := base_y + float(i) * gap
			var item := str(items[i])
			var selected := i == sel
			var col := Color(0.97, 0.82, 0.48, 1.0) if selected else Color(0.78, 0.76, 0.70, 0.82)
			var a := master_a * (1.0 if selected else 0.85)
			var size := 9 if selected else 8
			var w := font.get_string_size(item, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			var cx := vw * 0.5
			_dtext(font, item, Vector2(cx - w * 0.5, y), size, Color(col.r, col.g, col.b, a))
			if selected:
				var pulse := 0.65 + 0.35 * sin(tt * 3.2)
				# 选中行底衬（柔和的暖色条）
				_draw_rect(Rect2(cx - 44.0, y - 8.5, 88.0, 11.5), Color(0.95, 0.78, 0.45, 0.09 * a))
				# 左右饰线 + 小菱形
				_draw_rect(Rect2(cx - w * 0.5 - 16.0, y - 2.5, 10.0, 1.0), Color(0.95, 0.80, 0.48, 0.75 * pulse * a))
				_draw_rect(Rect2(cx + w * 0.5 + 6.0, y - 2.5, 10.0, 1.0), Color(0.95, 0.80, 0.48, 0.75 * pulse * a))
				_draw_diamond(Vector2(cx - w * 0.5 - 20.0, y - 2.0), 2.0, Color(0.95, 0.80, 0.48, 0.9 * pulse * a))
				_draw_diamond(Vector2(cx + w * 0.5 + 20.0, y - 2.0), 2.0, Color(0.95, 0.80, 0.48, 0.9 * pulse * a))
		# ---- 底部提示 ----
		var hint: String = str(p.get("_hints"))
		var hs := 7
		var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs).x
		_dtext(font, hint, Vector2((vw - hw) * 0.5, vh - 8.0), hs, Color(0.62, 0.58, 0.52, 0.80 * master_a))
		# 版本号（右下）与「Esc 设置」（左下）
		_dtext(font, "v0.1 · 本地构建", Vector2(vw - 62.0, vh - 8.0), 6, Color(0.45, 0.44, 0.42, 0.7 * master_a))
		_dtext(font, "Esc 设置", Vector2(8.0, vh - 8.0), 6, Color(0.45, 0.44, 0.42, 0.7 * master_a))

	func _dtext(font: Font, t: String, at: Vector2, size: int, col: Color) -> void:
		if font == null:
			return
		draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

	func _draw_rect(r: Rect2, col: Color) -> void:
		draw_rect(r, col, true)

	func _draw_diamond(c: Vector2, d: float, col: Color) -> void:
		draw_colored_polygon(PackedVector2Array([
			Vector2(c.x, c.y - d), Vector2(c.x + d, c.y), Vector2(c.x, c.y + d), Vector2(c.x - d, c.y)]), col)

	## 径向柔光（标题后的暖光）
	var _glow_cache: ImageTexture = null
	func _draw_glow(c: Vector2, diameter: float, col: Color) -> void:
		if _glow_cache == null:
			const S := 64
			var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
			var cc := Vector2(S * 0.5, S * 0.5)
			for y in S:
				for x in S:
					var d := Vector2(x + 0.5, y + 0.5).distance_to(cc) / (S * 0.5)
					img.set_pixel(x, y, Color(1, 1, 1, pow(1.0 - clampf(d, 0.0, 1.0), 1.8)))
			_glow_cache = ImageTexture.create_from_image(img)
		draw_texture_rect(_glow_cache, Rect2(c - Vector2(diameter, diameter) * 0.5, Vector2(diameter, diameter)), false, col)
