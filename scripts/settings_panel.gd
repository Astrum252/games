## 设置面板（2026-12-15）：任意场景按 Esc 打开的轻量面板
## 内容：主音量（-30..+3 dB，每次 ±3）、静音开关、全屏开关、关闭。
## 纯键盘：↑↓ 选择、←→ 调值/切换、M 静音、Esc 关闭。
## 持久化：user://settings.cfg（ConfigFile），与游戏存档分离。
## 挂载：battle/town/camp 的 _ready 里 `preload("res://scripts/settings_panel.gd").new()` 加入自己（组 settings_panel 只允许一个）。
## 注意：当包裹面板/路线地图/结算面板打开时，Esc 让给它们，不抢开设置。
extends CanvasLayer

const FontUtil := preload("res://scripts/font_util.gd")
const CFG_PATH := "user://settings.cfg"
const MIN_DB := -30.0
const MAX_DB := 3.0
const STEP_DB := 3.0

const COL_DIM := Color(0.020, 0.017, 0.024, 0.80)
const COL_BG := Color(0.085, 0.072, 0.058, 0.97)
const COL_BORDER := Color(0.84, 0.64, 0.36, 0.55)
const COL_SELECT := Color(0.95, 0.80, 0.48, 1.0)
const COL_TEXT := Color(0.95, 0.92, 0.85, 1.0)
const COL_DIM_TEXT := Color(0.62, 0.57, 0.48, 1.0)

const ROWS := ["主音量", "静音", "全屏", "关闭"]

## 仅测试用：默认在工具/脚本运行（GameState.tool_mode）时不写 settings.cfg。
## verify_settings 需要验证「设置真的落盘并能读回」时，临时把这个静态开关置 true，
## 结束前还原——不去动 GameState.no_persist（那是游戏存档的保护，不能被测试关掉）。
static var allow_tool_persistence: bool = false

var _root: Root = null
var _open := false
var _sel := 0
var _volume_db := 0.0
var _muted := false
var _fullscreen := false
var _font: Font = null

func _ready() -> void:
	add_to_group("settings_panel")
	layer = 60
	_font = FontUtil.get_font()
	_load_cfg()
	_root = Root.new()
	_root.owner_panel = self
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_apply()

func is_open() -> bool:
	return _open

func toggle() -> void:
	_open = not _open
	if _open:
		_sel = 0
	if _root != null:
		_root.queue_redraw()
	_refresh_process()

func _refresh_process() -> void:
	_root.visible = _open

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if not _open:
		if k.keycode != KEY_ESCAPE:
			return
		# 别的全屏面板开着：Esc 归它们
		if _blocked_by_other():
			return
		toggle()
		get_viewport().set_input_as_handled()
		return
	match k.keycode:
		KEY_ESCAPE:
			toggle()
		KEY_UP:
			_sel = (_sel + ROWS.size() - 1) % ROWS.size()
		KEY_DOWN:
			_sel = (_sel + 1) % ROWS.size()
		KEY_LEFT:
			_adjust(-1)
		KEY_RIGHT:
			_adjust(1)
		KEY_ENTER, KEY_E:
			_adjust(1)
		KEY_M:
			_muted = not _muted
			_apply()
			_save_cfg()
		_:
			return
	get_viewport().set_input_as_handled()
	if _root != null:
		_root.queue_redraw()

func _blocked_by_other() -> bool:
	var bag := get_tree().get_first_node_in_group("bag_panel")
	if bag != null and is_instance_valid(bag) and bag.has_method("is_open") and bool(bag.call("is_open")):
		return true
	# 只查当前场景内可能“占用 Esc”的全屏面板/弹窗
	var scene := get_tree().current_scene
	if scene == null:
		# 测试里通过 root.add_child 挂的场景没有 current_scene：退回直接查根的子节点
		for c in get_parent().get_children() if get_parent() != null else []:
			if c != self:
				scene = c as Node
				break
	if scene == null:
		return false
	# 据点：关卡面板 / 对话框开着时 Esc 应该给它们
	if scene.has_method("_close_level_panel") and bool(scene.get("_level_open") if scene.get("_level_open") != null else false):
		return true
	if scene.get("_dialog_open") != null and bool(scene.get("_dialog_open")):
		return true
	for n in scene.find_children("*", "", true, false):
		if n == self or n == _root:
			continue
		var nm := str(n.name)
		if nm == "RouteMap":
			if n.has_method("is_open") and n.call("is_open") == true:
				return true
		elif nm == "DeathPanel":
			if n is Control and (n as Control).visible:
				return true
		elif nm == "VictoryPanel":
			if n is Control and (n as Control).visible:
				return true
		elif nm == "BoonPanel":
			if n.has_method("is_open") and n.call("is_open") == true:
				return true
	return false

func _adjust(dir: int) -> void:
	match _sel:
		0:
			_volume_db = clampf(_volume_db + STEP_DB * float(dir), MIN_DB, MAX_DB)
			if _muted and dir > 0:
				_muted = false
		1:
			_muted = not _muted
		2:
			_fullscreen = not _fullscreen
			_apply()
		3:
			toggle()
			return
	_apply()
	_save_cfg()

func _apply() -> void:
	# 主音量（Sfx autoload）：静音时用 MIN_MUTE 的下限 -80
	var s := get_node_or_null("/root/Sfx")
	if s != null and s.has_method("set_volume"):
		s.call("set_volume", -80.0 if _muted else _volume_db)
	# 全屏：只在真窗口环境改（headless 下 DisplayServer 为 headless，不碰）
	if DisplayServer.get_name() != "headless":
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if _fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)

func _load_cfg() -> void:
	if not FileAccess.file_exists(CFG_PATH):
		return
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		return
	_volume_db = clampf(float(cf.get_value("audio", "volume_db", 0.0)), MIN_DB, MAX_DB)
	_muted = bool(cf.get_value("audio", "muted", false))
	_fullscreen = bool(cf.get_value("video", "fullscreen", false))

func _save_cfg() -> void:
	# 工具/截图运行（--script、显式场景路径）不写玩家设置文件（与 GameState.no_persist 同一套约定）
	var gs := get_node_or_null("/root/GameState")
	if gs != null and bool(gs.get("tool_mode")) and not allow_tool_persistence:
		return
	var cf := ConfigFile.new()
	cf.set_value("audio", "volume_db", _volume_db)
	cf.set_value("audio", "muted", _muted)
	cf.set_value("video", "fullscreen", _fullscreen)
	cf.save(CFG_PATH)

## 纯输入/状态供测试读取；改 state 后调用 _apply 即可
func debug_state() -> Dictionary:
	return {"open": _open, "sel": _sel, "volume_db": _volume_db, "muted": _muted, "fullscreen": _fullscreen}

func _draw_text(pt: CanvasItem, font: Font, t: String, at: Vector2, size: int, col: Color) -> void:
	pt.draw_string(font, at + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.02, 0.015, 0.01, 0.9))
	pt.draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## 绘制根：自己画整屏暗幕 + 面板（CanvasItem._draw）
class Root extends Control:
	var owner_panel: CanvasLayer = null

	func _draw() -> void:
		if owner_panel == null:
			return
		var p = owner_panel
		if not bool(p.get("_open")):
			return
		var font: Font = p.get("_font")
		if font == null:
			return
		var vw := 320.0
		var vh := 180.0
		draw_rect(Rect2(0, 0, vw, vh), Color(0.020, 0.017, 0.024, 0.80), true)
		var bw := 150.0
		var bh := 92.0
		var bx := (vw - bw) * 0.5
		var by := (vh - bh) * 0.5
		draw_rect(Rect2(bx, by, bw, bh), Color(0.085, 0.072, 0.058, 0.97), true)
		draw_rect(Rect2(bx, by, bw, bh), Color(0.84, 0.64, 0.36, 0.55), false, 1.0)
		# 标题
		var title := "设置"
		var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		_dtext(font, title, Vector2(bx + (bw - tw) * 0.5, by + 14.0), 11, Color(0.95, 0.91, 0.84, 1.0))
		draw_rect(Rect2(bx + 10.0, by + 19.0, bw - 20.0, 1.0), Color(0.84, 0.64, 0.36, 0.30), true)
		var rows: Array = p.get("ROWS")
		var sel: int = int(p.get("_sel"))
		for i in rows.size():
			var y := by + 31.0 + float(i) * 13.0
			var is_sel := i == sel
			if is_sel:
				draw_rect(Rect2(bx + 6.0, y - 8.0, bw - 12.0, 11.0), Color(0.95, 0.80, 0.48, 0.14), true)
				draw_rect(Rect2(bx + 6.0, y - 8.0, 2.0, 11.0), Color(0.95, 0.80, 0.48, 0.9), true)
			var col := Color(0.95, 0.80, 0.48, 1.0) if is_sel else Color(0.95, 0.92, 0.85, 1.0)
			_dtext(font, str(rows[i]), Vector2(bx + 13.0, y), 8, col)
			# 右侧值
			var val := ""
			match i:
				0:
					val = "%d dB" % int(round(float(p.get("_volume_db"))))
				1:
					val = "开" if bool(p.get("_muted")) else "关"
				2:
					val = "开" if bool(p.get("_fullscreen")) else "关"
				3:
					val = ""
			if i < 3:
				var vw2 := font.get_string_size(val, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
				_dtext(font, val, Vector2(bx + bw - 12.0 - vw2, y), 8, Color(0.93, 0.77, 0.47, 1.0))
		# 提示
		var hint := "↑↓ 选择   ←→ 调整   M 静音   Esc 关闭"
		var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
		_dtext(font, hint, Vector2(bx + (bw - hw) * 0.5, by + bh - 6.0), 6, Color(0.62, 0.57, 0.48, 1.0))

	func _dtext(font: Font, t: String, at: Vector2, size: int, col: Color) -> void:
		draw_string(font, at + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.02, 0.015, 0.01, 0.9))
		draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
