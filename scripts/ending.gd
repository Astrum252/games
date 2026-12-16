## 归家结局（2026-12-16）
## 触发：走完一整局（6 个地点 × 3 段 = 18 段）后由 SceneRouter.advance_run() 切到这里。
## 画面：ending_scene.gd 画黎明的家（半轮朝阳、朝霞、小屋暖窗炊烟、归家旅人剪影）。
## 本脚本：标题「归 家」+ 一句收束的话 + 本局统计卡（旅途/击杀/用时/祝福）+ 累计归家次数 +
## 底部提示「[E] 回营地 · 开始下一段旅程」，另有「[Esc] 设置」。
## 按 E / Enter / Space → SceneRouter.goto_camp()，并清掉本局路线数据。
## 只读 GameState 的统计字段，不写档（计数在 SceneRouter 里记，见 record_journey）。
extends Node2D

const FontUtil := preload("res://scripts/font_util.gd")
const SETTINGS_SCRIPT := preload("res://scripts/settings_panel.gd")
const BoonData := preload("res://scripts/boon_data.gd")

const TITLE_MAIN := "归 家"
const TAGLINE := "路走完了。门还开着，灯还亮着。"
const HINTS := "[E] 回营地，再上路"
const COUNT_AREAS := 6

var _font: Font = null
var _title_font: Font = null
var _ui: Control = null
var _settings: CanvasLayer = null
var _t := 0.0
var _intro := 0.0
var _leaving := false
var _enter_t := 0.0

func _ready() -> void:
	add_to_group("ending_screen")
	_font = FontUtil.get_font()
	_title_font = _make_title_font()
	var canvas := CanvasLayer.new()
	canvas.name = "EndingLayer"
	canvas.layer = 30
	add_child(canvas)
	_ui = EIRoot.new()
	_ui.owner_ending = self
	canvas.add_child(_ui)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings = SETTINGS_SCRIPT.new() as CanvasLayer
	if _settings != null:
		_settings.name = "SettingsPanel"
		add_child(_settings)
	_intro = 0.0
	_enter_t = 0.0
	set_process(true)

func _make_title_font() -> Font:
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Noto Serif SC", "Source Han Serif SC", "SimSun", "STSong", "Microsoft YaHei"])
	sys.allow_system_fallback = true
	sys.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	if sys.has_char("家".unicode_at(0)):
		return sys
	return FontUtil.get_font()

func _unhandled_input(event: InputEvent) -> void:
	if _leaving or not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if _settings != null and bool(_settings.call("is_open")):
		return
	if k.keycode == KEY_E or k.keycode == KEY_ENTER or k.keycode == KEY_SPACE:
		_leave()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()

func _leave() -> void:
	if _leaving:
		return
	_leaving = true
	_enter_t = 0.0

func _sfx(name: String, vol_db: float = 0.0) -> void:
	if not is_inside_tree():
		return
	var s := get_node_or_null("/root/Sfx")
	if s != null and s.has_method("play"):
		s.call("play", name, vol_db)

func _process(delta: float) -> void:
	_t += delta
	_intro = minf(1.0, _intro + delta / 1.1)
	if _leaving:
		if _enter_t == 0.0:
			_sfx("boon", -3.0)
		_enter_t += delta
		if _enter_t >= 0.5:
			_leaving = false
			_enter_t = 0.0
			SceneRouter.leave_ending_to_camp()
	if _ui != null:
		_ui.queue_redraw()

## 供测试读取的统计快照（不写档）
func get_summary() -> Dictionary:
	var gs := get_node_or_null("/root/GameState")
	if gs == null:
		return {}
	var d: Dictionary = gs.call("get_last_run_summary") if gs.has_method("get_last_run_summary") else {}
	return d

func debug_state() -> Dictionary:
	return {"intro": _intro, "leaving": _leaving, "t": _t}


## 自绘 UI 根：标题、副标题、统计卡、累计归家、提示
class EIRoot extends Control:
	var owner_ending: Node2D = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(false)

	func _draw() -> void:
		if owner_ending == null:
			return
		var p = owner_ending
		var font: Font = p.get("_font")
		var tfont: Font = p.get("_title_font")
		if font == null:
			return
		var intro := float(p.get("_intro"))
		var tt := float(p.get("_t"))
		var leaving := bool(p.get("_leaving"))
		var et := float(p.get("_enter_t"))
		var vw := 320.0
		var vh := 180.0
		var a := intro
		if leaving:
			a *= clampf(1.0 - et / 0.5, 0.0, 1.0)
		# ---- 标题「归 家」：衬线大字，暖金白，光从后面来 ----
		var title := str(p.get("TITLE_MAIN"))
		var ts := 30
		var tf: Font = tfont if tfont != null else font
		var tw := tf.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
		var tx := (vw - tw) * 0.5
		var ty := 40.0
		_dtext(tf, title, Vector2(tx + 2.0, ty + 2.0), ts, Color(0.02, 0.015, 0.01, 0.85 * a))
		_dtext(tf, title, Vector2(tx, ty), ts, Color(1.0, 0.95, 0.84, a))
		# 标题下细金线 + 菱形（与死亡/胜利/标题同一视觉符号）
		var ly := ty + 10.0
		_drect(Rect2(vw * 0.5 - 42.0, ly, 34.0, 1.0), Color(1.0, 0.82, 0.5, 0.62 * a))
		_drect(Rect2(vw * 0.5 + 8.0, ly, 34.0, 1.0), Color(1.0, 0.82, 0.5, 0.62 * a))
		_ddiamond(Vector2(vw * 0.5, ly + 0.5), 2.6, Color(1.0, 0.9, 0.6, 0.92 * a))
		# ---- 副标题 ----
		var tag := str(p.get("TAGLINE"))
		var ss := 8
		var sw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, ss).x
		_dtext(font, tag, Vector2((vw - sw) * 0.5, ly + 15.0), ss, Color(0.95, 0.88, 0.76, 0.95 * a))
		# ---- 底部统计区：三段数据一行（无边框无底带，让中间的家、窗灯与旅人完整露出来）----
		var summary: Dictionary = p.call("get_summary")
		var sx0 := 30.0
		var sy0 := 146.0
		var sw2 := 260.0
		# 一行三段数据，居中横排：击杀 / 用时 / 旅途（段·地点）
		var cols: Array = [
			["击杀", "%d" % int(summary.get("kills", 0))],
			["用时", _fmt_time(float(summary.get("time_sec", 0.0)))],
			["旅途", "%d 段 · %d 地" % [int(summary.get("segments", 0)), int(summary.get("areas", COUNT_AREAS))]],
		]
		var col_w := sw2 / 3.0
		for i in cols.size():
			var c0: float = sx0 + col_w * float(i) + col_w * 0.5
			var key: String = str(cols[i][0])
			var val: String = str(cols[i][1])
			# 键与值同排：「击杀 156」——键暗值亮
			var kw := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
			var vw2 := font.get_string_size(val, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
			var tot := kw + 4.0 + vw2
			_dtext(font, key, Vector2(c0 - tot * 0.5, sy0 + 4.0), 6, Color(0.75, 0.67, 0.56, 0.95 * a))
			_dtext(font, val, Vector2(c0 - tot * 0.5 + kw + 4.0, sy0 + 4.0), 8, Color(0.98, 0.95, 0.86, a))
			if i > 0:
				_drect(Rect2(sx0 + col_w * float(i) - 10.0, sy0 - 6.0, 1.0, 11.0), Color(0.95, 0.78, 0.46, 0.30 * a))
		# ---- 底部提示 ----
		var hint := str(p.get("HINTS"))
		var hs := 6
		var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs).x
		var pul := 0.78 + 0.22 * sin(tt * 3.0)
		_dtext(font, hint, Vector2((vw - hw) * 0.5, vh - 8.0), hs, Color(0.98, 0.84, 0.55, pul * a))
		var wins := int(summary.get("journeys", 1))
		var wl := "第 %d 次归家" % wins
		var ww := font.get_string_size(wl, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		# 归家次数放底部提示的右上方一侧（左对齐小字，与提示分两行不重叠）
		_ddiamond(Vector2(20.0, vh - 18.0), 1.7, Color(1.0, 0.84, 0.52, 0.8 * a))
		_dtext(font, wl, Vector2(25.0, vh - 15.5), 7, Color(1.0, 0.86, 0.56, 0.95 * a))
		_dtext(font, "Esc 设置", Vector2(8.0, vh - 5.0), 6, Color(0.48, 0.44, 0.40, 0.7 * a))

	func _fmt_time(sec: float) -> String:
		var s := int(round(sec))
		if s >= 60:
			return "%d 分 %02d 秒" % [s / 60, s % 60]
		return "%d 秒" % s

	func _dtext(font: Font, t: String, at: Vector2, size: int, col: Color) -> void:
		if font == null:
			return
		draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

	func _drect(r: Rect2, col: Color) -> void:
		draw_rect(r, col, true)

	func _ddiamond(c: Vector2, d: float, col: Color) -> void:
		draw_colored_polygon(PackedVector2Array([
			Vector2(c.x, c.y - d), Vector2(c.x + d, c.y), Vector2(c.x, c.y + d), Vector2(c.x - d, c.y)]), col)
