## 设置面板（2026-12-15）：任意场景按 Esc 打开的轻量面板
## 内容：主音量（-30..+3 dB，每次 ±3）、静音开关、全屏开关、存档快照（子页面）、关闭。
## 纯键盘：↑↓ 选择、←→ 调值/切换、M 静音、Esc 关闭。
## 存档快照子页面（2026-12-16 晚）：列出 user://save_snapshots 里的轮转快照（时间/原因/材料/最远地点），
## ↑↓ 选择，Enter/E 两段确认恢复（第二次按下才执行）；恢复成功后磁盘上的主存档已是快照内容，
## 为防止游戏继续用旧内存状态回写覆盖，会立即冻结存档写入并退出游戏，玩家重新打开即可回到该快照。
## 2026-12-17：X 两段确认删除当前选中的快照（只删该快照文件，不动主存档/bak）；换项或按别的键会清掉待确认。
## Esc 在子页面里是返回主设置页，不关整个面板。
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

const ROWS := ["主音量", "静音", "全屏", "存档快照", "关闭"]
## 存档快照子页面里一屏最多显示的行数（快照最多 16 份，超出用滚动窗口）
const SNAP_VISIBLE := 10

## 快照 reason（英文标识）→ 中文说明
const SNAP_REASONS := {
	"startup": "启动时", "before_death": "死亡前", "before_homecoming": "归家前",
	"before_unlock": "解锁新地点前", "before_upgrade": "强化前", "before_reset": "清档前",
	"before_restore": "恢复前",
	"auto": "自动", "first": "首次", "second": "第二次",
}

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
## ---- 存档快照子页面状态 ----
var _view := "main"              # main / snapshots
var _snap_items: Array = []      # GameState.list_save_snapshots() 的结果
var _snap_sel := 0
var _snap_confirm := ""          # 已按过一次 Enter 的快照 path（再按一次才真正恢复）
var _snap_delete_confirm := ""   # 已按过一次 X 的快照 path（再按一次才真正删除）
var _snap_msg := ""              # 子页面底部的反馈文字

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
	_view = "main"
	_snap_confirm = ""
	_snap_delete_confirm = ""
	_snap_msg = ""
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
	if _view == "snapshots":
		_input_snapshots(k)
		get_viewport().set_input_as_handled()
		if _root != null:
			_root.queue_redraw()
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

## 快照子页面键盘处理：↑↓ 选、Enter/E/Space 两段确认恢复、X 两段确认删除、Esc 返回主设置页
func _input_snapshots(k: InputEventKey) -> void:
	match k.keycode:
		KEY_ESCAPE:
			_view = "main"
			_sel = 3
			_snap_confirm = ""
			_snap_delete_confirm = ""
			_snap_msg = ""
		KEY_UP:
			_move_snap_sel(-1)
		KEY_DOWN:
			_move_snap_sel(1)
		KEY_ENTER, KEY_E, KEY_SPACE:
			_activate_snap()
		KEY_X:
			_request_delete_snap()

func _move_snap_sel(dir: int) -> void:
	if _snap_items.is_empty():
		return
	_snap_sel = (_snap_sel + dir + _snap_items.size()) % _snap_items.size()
	_snap_confirm = ""
	_snap_delete_confirm = ""
	_snap_msg = ""

## 第一次按：记下待确认；同一项再按一次：真正恢复
func _activate_snap() -> void:
	if _snap_items.is_empty() or _snap_sel < 0 or _snap_sel >= _snap_items.size():
		return
	var it: Dictionary = _snap_items[_snap_sel]
	var path := str(it.get("path", ""))
	if path == "":
		return
	if not bool(it.get("valid", false)):
		_snap_msg = "该快照已损坏，无法恢复"
		_snap_confirm = ""
		_snap_delete_confirm = ""
		return
	if _snap_confirm != path:
		_snap_confirm = path
		_snap_delete_confirm = ""
		_snap_msg = "再按一次确认恢复（当前进度会先存为「恢复前」快照）"
		return
	_snap_confirm = ""
	_snap_delete_confirm = ""
	_do_restore(path)

## X：第一次记下待删除的快照并提示；同一项再按一次才真正删除（只删该快照文件，不碰主存档与 bak）
func _request_delete_snap() -> void:
	if _snap_items.is_empty() or _snap_sel < 0 or _snap_sel >= _snap_items.size():
		return
	var it: Dictionary = _snap_items[_snap_sel]
	var path := str(it.get("path", ""))
	if path == "":
		return
	if _snap_delete_confirm != path:
		_snap_delete_confirm = path
		_snap_confirm = ""
		_snap_msg = "再按一次 X 确认删除此快照（不可找回）"
		return
	_snap_delete_confirm = ""
	_snap_confirm = ""
	_do_delete(path)

func _do_delete(path: String) -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method("delete_save_snapshot"):
		_snap_msg = "无法删除：存档系统不可用"
		return
	if bool(gs.get("tool_mode")):
		_snap_msg = "删除失败（工具运行中，不碰真实快照）"
		return
	var ok := bool(gs.call("delete_save_snapshot", path))
	if not ok:
		_snap_msg = "删除失败（文件不可写或不是快照文件）"
		return
	_refresh_snapshots()
	_snap_msg = "已删除该快照"

func _do_restore(path: String) -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method("restore_save_snapshot"):
		_snap_msg = "无法恢复：存档系统不可用"
		return
	var ok := bool(gs.call("restore_save_snapshot", path))
	if not ok:
		_snap_msg = "恢复失败（工具运行中或文件不可写）"
		return
	_snap_msg = "已恢复，正在重启游戏…"
	# 第一步：立刻冻结存档写入（不等任何计时器）——防止旧内存状态把刚恢复的存档写回去
	_freeze_save_after_restore(gs)
	if bool(gs.get("tool_mode")):
		return   # 工具/测试态：已经冻结，但不真正退出进程（正常游玩时 tool_mode=false，走下面的重启流程）
	_freeze_and_quit(gs)

## 关键：恢复成功后立刻冻结存档写入，防止游戏用旧的内存状态把刚恢复的主存档覆盖回去；
## 稍等片刻让提示文字显示出来，然后退出游戏（玩家重新打开即回到该快照）。
func _freeze_and_quit(gs: Node) -> void:
	var tree := get_tree()
	if tree != null:
		await tree.create_timer(0.9, true, false, true).timeout
		if is_inside_tree():
			tree.quit()

## 拆出来单独可测：恢复成功后的第一步就是把 GameState.no_persist 置为 true（此后 save_game 全部被拒）
func _freeze_save_after_restore(gs: Node) -> void:
	if gs != null:
		gs.set("no_persist", true)

func _open_snapshots() -> void:
	_view = "snapshots"
	_snap_sel = 0
	_snap_confirm = ""
	_snap_delete_confirm = ""
	_snap_msg = ""
	_refresh_snapshots()

func _refresh_snapshots() -> void:
	_snap_items = []
	var gs := get_node_or_null("/root/GameState")
	if gs != null and gs.has_method("list_save_snapshots"):
		_snap_items = gs.call("list_save_snapshots")
	if _snap_sel >= _snap_items.size():
		_snap_sel = maxi(0, _snap_items.size() - 1)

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
			if dir > 0:
				_open_snapshots()
			return
		4:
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
	return {"open": _open, "sel": _sel, "volume_db": _volume_db, "muted": _muted, "fullscreen": _fullscreen,
		"view": _view, "snap_count": _snap_items.size(), "snap_sel": _snap_sel,
		"snap_confirm": _snap_confirm, "snap_delete_confirm": _snap_delete_confirm, "snap_msg": _snap_msg}

## 快照子页面当前可见窗口的起始下标
func _snap_window_start() -> int:
	var n := _snap_items.size()
	if n <= SNAP_VISIBLE:
		return 0
	var s := _snap_sel - SNAP_VISIBLE / 2
	return clampi(s, 0, n - SNAP_VISIBLE)

static func snapshot_reason_label(reason: String) -> String:
	return str(SNAP_REASONS.get(reason, reason))

## 主页面「存档快照」一行右侧显示的数量
func _refresh_count() -> int:
	var gs := get_node_or_null("/root/GameState")
	if gs != null and gs.has_method("list_save_snapshots"):
		return (gs.call("list_save_snapshots") as Array).size()
	return 0

func _get_snap_visible() -> int:
	return SNAP_VISIBLE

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
		if str(p.get("_view")) == "snapshots":
			_draw_snapshots(p, font, vw, vh)
			return
		var bw := 150.0
		var bh := 106.0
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
			var y := by + 31.0 + float(i) * 12.5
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
					val = "%d 份" % int((p.call("_refresh_count") as int))
				4:
					val = ""
			if i < 4:
				var vw2 := font.get_string_size(val, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
				_dtext(font, val, Vector2(bx + bw - 12.0 - vw2, y), 8, Color(0.93, 0.77, 0.47, 1.0))
		# 提示
		var hint := "↑↓ 选择   ←→ 调整   M 静音   Esc 关闭"
		var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
		_dtext(font, hint, Vector2(bx + (bw - hw) * 0.5, by + bh - 6.0), 6, Color(0.62, 0.57, 0.48, 1.0))

	## 存档快照子页面：标题 + 列表（最多 SNAP_VISIBLE 行，滚动窗口）+ 底部提示
	func _draw_snapshots(p, font: Font, vw: float, vh: float) -> void:
		var bw := 236.0
		var bh := 122.0
		var bx := (vw - bw) * 0.5
		var by := (vh - bh) * 0.5
		draw_rect(Rect2(bx, by, bw, bh), Color(0.085, 0.072, 0.058, 0.985), true)
		draw_rect(Rect2(bx, by, bw, bh), Color(0.84, 0.64, 0.36, 0.62), false, 1.0)
		var title := "存档快照"
		var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		_dtext(font, title, Vector2(bx + (bw - tw) * 0.5, by + 13.0), 11, Color(0.95, 0.91, 0.84, 1.0))
		draw_rect(Rect2(bx + 10.0, by + 17.5, bw - 20.0, 1.0), Color(0.84, 0.64, 0.36, 0.30), true)
		var items: Array = p.get("_snap_items")
		var sel: int = int(p.get("_snap_sel"))
		var conf := str(p.get("_snap_confirm"))
		var del_conf := str(p.get("_snap_delete_confirm"))
		if items.is_empty():
			var empty := "还没有快照（正常游玩时自动留存）"
			var ew := font.get_string_size(empty, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
			_dtext(font, empty, Vector2(bx + (bw - ew) * 0.5, by + 54.0), 7, Color(0.62, 0.57, 0.48, 1.0))
		else:
			var start: int = int(p.call("_snap_window_start"))
			var vis: int = int(p.call("_get_snap_visible"))
			var end: int = mini(items.size(), start + vis)
			for i in range(start, end):
				var y := by + 29.0 + float(i - start) * 8.3
				var it: Dictionary = items[i]
				var is_sel := i == sel
				var valid := bool(it.get("valid", false))
				if is_sel:
					var hot := conf != "" and conf == str(it.get("path", ""))
					var hot_del := del_conf != "" and del_conf == str(it.get("path", ""))
					draw_rect(Rect2(bx + 5.0, y - 7.0, bw - 10.0, 8.4),
					Color(0.95, 0.42, 0.34, 0.34) if hot_del else (Color(0.95, 0.56, 0.36, 0.24) if hot else Color(0.95, 0.80, 0.48, 0.14)), true)
					draw_rect(Rect2(bx + 5.0, y - 7.0, 2.0, 8.4),
					Color(1.0, 0.55, 0.42, 0.95) if hot_del else (Color(1.0, 0.70, 0.46, 0.95) if hot else Color(0.95, 0.80, 0.48, 0.9)), true)
				var col := Color(0.95, 0.80, 0.48, 1.0) if is_sel else (Color(0.86, 0.83, 0.76, 0.95) if valid else Color(0.60, 0.46, 0.42, 0.9))
				# 左：时间（MM-DD HH:MM）
				var ts_text := str(it.get("saved_at_text", ""))
				if ts_text.length() >= 16:
					ts_text = ts_text.substr(5, 11)     # "MM-DD HH:MM"
				_dtext(font, ts_text, Vector2(bx + 12.0, y), 7, col)
				# 中：原因
				var rl := str(p.call("snapshot_reason_label", str(it.get("reason", ""))))
				_dtext(font, rl, Vector2(bx + 66.0, y), 6, Color(col.r, col.g, col.b, 0.86))
				# 右：材料 / 最远地点
				if valid:
					var right := "材料 %d · %s" % [int(it.get("materials", 0)), str(it.get("farthest_area_name", "—"))]
					var rw := font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
					_dtext(font, right, Vector2(bx + bw - 10.0 - rw, y), 6, Color(col.r, col.g, col.b, 0.9))
				else:
					var bad := "已损坏"
					var bw2 := font.get_string_size(bad, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
					_dtext(font, bad, Vector2(bx + bw - 10.0 - bw2, y), 6, Color(0.95, 0.5, 0.42, 0.95))
			# 滚动位置提示（超出可视行数时）
			if items.size() > vis:
				var page := "%d / %d" % [sel + 1, items.size()]
				var pw := font.get_string_size(page, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
				_dtext(font, page, Vector2(bx + bw - 10.0 - pw, by + 13.0), 6, Color(0.72, 0.64, 0.52, 0.95))
		# 反馈 / 确认提示
		var msg := str(p.get("_snap_msg"))
		if msg == "":
			msg = "↑↓ 选择  Enter 恢复  X 删除（两次确认）  Esc 返回"
		var mw := font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
		var mcol := Color(0.98, 0.84, 0.55, 1.0) if str(p.get("_snap_confirm")) != "" or str(p.get("_snap_msg")) != "" else Color(0.62, 0.57, 0.48, 1.0)
		if str(p.get("_snap_delete_confirm")) != "":
			mcol = Color(1.0, 0.62, 0.50, 1.0)
		_dtext(font, msg, Vector2(bx + (bw - mw) * 0.5, by + bh - 6.0), 6, mcol)

	func _dtext(font: Font, t: String, at: Vector2, size: int, col: Color) -> void:
		draw_string(font, at + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.02, 0.015, 0.01, 0.9))
		draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
