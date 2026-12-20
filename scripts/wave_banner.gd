## 波次 / 连杀横幅（battle.gd::_mount_wave_banner 挂载的纯展示 Control）
## 自绘在屏幕上方 1/4 处：大字「第 N / M 波」+ 副标题（敌人数 / 精英警告），
## 连杀 ≥2 时在右侧显示「连杀 ×N」并在 ≥5 时变色加亮。
## 所有文字走 FontUtil（与全局 UI 一致）；数据直接读 host（battle）的公开字段，不反向修改。
extends Control

const FontUtil := preload("res://scripts/font_util.gd")
const COL_TITLE := Color(0.97, 0.93, 0.82, 1.0)
const COL_SUB := Color(0.93, 0.77, 0.47, 1.0)
const COL_STREAK := Color(1.0, 0.85, 0.42, 1.0)
const COL_STREAK_HOT := Color(1.0, 0.55, 0.30, 1.0)
const COL_SHADOW := Color(0.04, 0.03, 0.02, 0.92)

var host: Node = null
var _font: Font = null
var _t := 0.0

func _ready() -> void:
	_font = FontUtil.get_font()
	set_process(true)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	if host == null or not is_instance_valid(host) or _font == null:
		return
	var vw := get_viewport_rect().size
	var cx := vw.x * 0.5
	# 结算态：横幅/连杀一律不画（结算/祝福面板是独立图层，不能被世界层提示压住）
	if bool(host.get("_finished")):
		return
	# ---- 波次横幅 ----
	var pulse := float(host.get("_wave_pulse"))
	var groups: Array = host.get("_wave_groups")
	var n := groups.size() if groups != null else 0
	if pulse > 0.0 and n > 1:
		var idx := int(host.get("_wave_index"))
		var alpha := clampf(pulse / 0.6, 0.0, 1.0) * clampf((2.2 - pulse) / 0.35, 0.0, 1.0)
		var slide := (1.0 - clampf(pulse / 2.2, 0.0, 1.0)) * 6.0
		var title := "第 %d / %d 波" % [idx + 1, n]
		var size := 15
		var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var ty := 60.0 - slide
		# 顶部/底部细线衬底，克制不抢画面
		var line_col := Color(COL_SUB.r, COL_SUB.g, COL_SUB.b, 0.35 * alpha)
		draw_rect(Rect2(cx - 62.0, ty - 12.0, 124.0, 1.0), line_col, true)
		draw_rect(Rect2(cx - 62.0, ty + 5.0, 124.0, 1.0), line_col, true)
		_text(title, Vector2(cx - tw * 0.5, ty), size, Color(COL_TITLE.r, COL_TITLE.g, COL_TITLE.b, alpha))
		# 副标题
		var sub := str(host.get("_banner_hint"))
		if sub != "":
			var ss := 8
			var sw := _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ss).x
			_text(sub, Vector2(cx - sw * 0.5, ty + 14.0), ss, Color(COL_SUB.r, COL_SUB.g, COL_SUB.b, alpha))
	# ---- 波次清空提示（独立的小提示）----
	var hint := str(host.get("_banner_hint"))
	var hint_t := float(host.get("_banner_hint_t"))
	if hint_t > 0.0 and (pulse <= 0.0 or n <= 1) and hint != "":
		var alpha2 := clampf(hint_t / 0.4, 0.0, 1.0)
		var sz := 10
		var hw := _font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		draw_rect(Rect2(cx - hw * 0.5 - 6.0, 56.0, hw + 12.0, sz + 7.0), Color(0.045, 0.038, 0.03, 0.72 * alpha2), true)
		_text(hint, Vector2(cx - hw * 0.5, 66.0), sz, Color(COL_SUB.r, COL_SUB.g, COL_SUB.b, alpha2))
	# ---- 连杀 ----
	var streak := int(host.get("_streak"))
	var st := float(host.get("_streak_t"))
	if streak >= 2 and st > 0.0:
		var sa := clampf(st / 0.5, 0.0, 1.0)
		var txt := "连杀 ×%d" % streak
		var ss2 := 11 if streak < 5 else 13
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, ss2).x
		var pos := Vector2(cx + 82.0 - w * 0.5, 100.0)
		var col := COL_STREAK if streak < 5 else COL_STREAK_HOT
		_text(txt, pos, ss2, Color(col.r, col.g, col.b, sa))
		if streak >= 5:
			# 热色小下划线
			draw_rect(Rect2(pos.x, pos.y + 4.0, w, 1.0), Color(col.r, col.g, col.b, 0.6 * sa), true)

func _text(t: String, at: Vector2, size: int, col: Color) -> void:
	draw_string(_font, at + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, COL_SHADOW)
	draw_string(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
