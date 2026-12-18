## 死亡结算面板（docs/M1-UI实现规格.md §3，1280×720 坐标直接抄）
##
## 节点树（规格 §3.1）：
##   DeathPanel (Control, 全屏, visible=false)
##   ├── Dim (ColorRect, 全屏, 黑 60%)
##   └── VBox (VBoxContainer, offset 240/120/1040/600)
##       ├── TitleLabel ("你倒下了", 字号 64)
##       ├── Spacer
##       ├── AreaLabel   ("走到了  旧城", 字号 44)
##       ├── KillLabel   ("杀死    37 人", 字号 44)
##       ├── WeaponLabel ("拾得   2 把武器", 字号 44)
##       ├── Divider (HSeparator)
##       └── HintLabel   ("[E] 重新上路", 字号 40, 颜色暗)
##
## 动画时序（规格 §3.3）：0.0s Dim 淡入 0.4s / 0.3s 标题 / 0.6s 地点 /
##   0.8s 击杀 / 1.0s 武器 / 1.3s 提示，之后等 E。
##
## 硬规则（规格 §3.4 + M1最小规格 §3.1）：
##   **不显示分数、评级、离传世差多少。**
##
## 对外接口（规格 §3.4）：
##   func show_result(area_name: String, kills: int, weapons_found: int) -> void
##   signal restart_requested / signal retreat_requested
extends Control

## 玩家按 E 请求重新上路（M1-D：回营地，不回战斗）
signal restart_requested          # 原地重试（不惩罚养成进度）
signal retreat_requested          # 撤退（世界状态改变，剧情继续推进）
## 面板显示完成（所有行淡入完毕）
signal shown

const FontUtil := preload("res://scripts/font_util.gd")

# ---- 布局（阶段二 §2.1：320×180 基准，原 1280 坐标 ÷4）----
const BOX_LEFT := 60.0
const BOX_TOP := 30.0
const BOX_RIGHT := 260.0
const BOX_BOTTOM := 150.0
const LINE_GAP := 2             # UI 升级：卡片内行距收紧，给底边留白

# ---- 字号（阶段二 §2.4：原 64/44/40 ÷4）----
const FONT_TITLE := 14
const FONT_BODY := 10
const FONT_HINT := 8

# ---- 颜色 ----
const COL_TITLE := Color(0.878, 0.902, 0.93, 1.0)
const COL_BODY := Color(0.878, 0.902, 0.93, 1.0)
const COL_HINT := Color(0.4, 0.988, 0.945, 0.95)   # UI 升级：E 提示用项目青色，更醒目
const COL_SUBTITLE := Color(0.62, 0.66, 0.74, 0.9)
const COL_DIM := Color(0.0, 0.0, 0.0, 0.6)         # 规格 §3.1「黑 60%」

# ---- 动画时序（规格 §3.3）----
const DIM_FADE := 0.4
const T_TITLE := 0.3
const T_AREA := 0.6
const T_KILL := 0.8
const T_WEAPON := 1.0
const T_HINT := 1.3
const LINE_FADE := 0.25

# ---- 成员（全部集中在此，函数中途不新增成员变量）----
var _title: Label = null
var _area: Label = null
var _kill: Label = null
var _weapon: Label = null
var _hint: Label = null
var _dim: ColorRect = null
var _box: VBoxContainer = null
var _card: Control = null
var _subtitle: Label = null
var _font: Font = null
## 数据（供外部/测试读取，面板自己不加工；不含分数/评级——规格禁止）
var _data: Dictionary = {"area": "", "kills": 0, "weapons_found": 0}
## 已开始显示（E 只在这之后生效）
var _shown: bool = false
## E 已被吃掉（避免同一次按键既触发重开又触发别的）
var _accepted_input: bool = false

func _ready() -> void:
	add_to_group("death_panel")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_collect_nodes()
	_apply_spec()
	visible = false
	_shown = false
	_accepted_input = false

## 按规格 §3.1 节点树取节点（缺失容错，不崩）
func _collect_nodes() -> void:
	_dim = get_node_or_null("Dim") as ColorRect
	_box = get_node_or_null("Card/VBox") as VBoxContainer
	_card = get_node_or_null("Card") as Control
	_title = get_node_or_null("Card/VBox/TitleLabel") as Label
	_subtitle = get_node_or_null("Card/VBox/SubTitle") as Label
	_area = get_node_or_null("Card/VBox/StatsBox/StatsRows/AreaLabel") as Label
	_kill = get_node_or_null("Card/VBox/StatsBox/StatsRows/KillLabel") as Label
	_weapon = get_node_or_null("Card/VBox/StatsBox/StatsRows/WeaponLabel") as Label
	_hint = get_node_or_null("Card/VBox/HintLabel") as Label

## 把规格 §3.2 的坐标/字号/颜色写死到节点上（tscn 只是骨架，这里做最终保证）
func _apply_spec() -> void:
	_font = FontUtil.get_font()
	if _dim != null:
		_dim.color = COL_DIM
	_style_label(_title, FONT_TITLE, COL_TITLE)
	_style_label(_subtitle, 7, COL_SUBTITLE)
	_style_label(_area, FONT_BODY, COL_BODY)
	_style_label(_kill, FONT_BODY, COL_BODY)
	_style_label(_weapon, FONT_BODY, COL_BODY)
	_style_label(_hint, FONT_HINT, COL_HINT)

## 中文字体统一走 FontUtil（规格 §七：禁止 ThemeDB.fallback_font）
func _style_label(l: Label, size: int, color: Color) -> void:
	if l == null:
		return
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
# ==================================================================
# 对外接口（规格 §3.4）
# ==================================================================
## 显示死亡结算。**不显示分数/评级/离传世差多少**（规格 §3.4 注意 + §3.1 关键）
##
## 美术第九轮（设计书 §3.5「有代价的失败，取代死亡重来」）：
## 原来只有一个「重新上路」按钮，等于把死亡做成了纯惩罚。
## 设计书要求两条路：
##   原地重试 —— 不惩罚养成进度（玩家不用反复刷）
##   撤退     —— 剧情继续推进，世界状态改变（失败的重量是真的）
## 两条路都要说清代价，否则玩家没法选。
func show_result(area_name: String, kills: int, weapons_found: int) -> void:
	_data = {
		"area": area_name if area_name != "" else "未知",
		"kills": maxi(0, kills),
		"weapons_found": maxi(0, weapons_found),
	}
	_apply_texts()
	visible = true
	_shown = true
	_accepted_input = false
	_play_fade_in()

## 面板是否正在显示
func is_showing() -> bool:
	return _shown

## 拿数据（测试断言用；面板本身不做任何加工）
func get_data() -> Dictionary:
	return _data.duplicate(true)

## 立即关闭（外部强制收尾用）
func dismiss() -> void:
	_shown = false
	visible = false

func _apply_texts() -> void:
	if _title != null:
		_title.text = "你倒下了"
	if _area != null:
		_area.text = "走到了　%s" % str(_data["area"])
	if _kill != null:
		_kill.text = "杀死　　%d 人" % int(_data["kills"])
	if _weapon != null:
		_weapon.text = "拾得　　%d 把武器" % int(_data["weapons_found"])
	if _hint != null:
		# 两条路都写明代价（设计书 §3.5：失败成为叙事内容，不是打断）
		_hint.text = "[E] 原地重试（不损养成）    [R] 撤退（世界会变）"
	if _subtitle != null:
		_subtitle.text = "——  余烬未熄  ——"

# ==================================================================
# 逐行淡入（规格 §3.3）
# ==================================================================
func _play_fade_in() -> void:
	# 0.0s：Dim 淡入 0.4s（黑幕渐深，不瞬间盖死战场）
	if _dim != null:
		_dim.color = Color(COL_DIM.r, COL_DIM.g, COL_DIM.b, 0.0)
		var td := create_tween()
		td.tween_property(_dim, "color:a", COL_DIM.a, DIM_FADE)
	# 各行先归零，再按 §3.3 的时间点各自淡入
	for l in [_title, _area, _kill, _weapon, _hint]:
		if l != null:
			(l as Label).modulate = Color(1, 1, 1, 0)
	_fade_at(_title, T_TITLE)
	_fade_at(_area, T_AREA)
	_fade_at(_kill, T_KILL)
	_fade_at(_weapon, T_WEAPON)
	_fade_at(_hint, T_HINT)

	# 全部显示完 → shown 信号（场景被释放时 Godot 会自动断开该连接）
	var tree := get_tree()
	if tree != null:
		tree.create_timer(T_HINT + LINE_FADE).timeout.connect(_on_all_shown)

## 单行：延时 delay 后淡入 LINE_FADE 秒
func _fade_at(l: Label, delay: float) -> void:
	if l == null:
		return
	var t := create_tween()
	t.tween_interval(delay)
	t.tween_property(l, "modulate:a", 1.0, LINE_FADE)

func _on_all_shown() -> void:
	if not is_inside_tree():
		return
	shown.emit()

# ==================================================================
# 输入：E → 重新上路（回营地，规格 §3.1「一个按键：E 继续」）
# ==================================================================
func _input(event: InputEvent) -> void:
	if not _shown or _accepted_input:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	# 美术第九轮：两条路（设计书 §3.5）
	if k.keycode == KEY_E or k.keycode == KEY_ENTER:
		_accepted_input = true
		_shown = false
		visible = false
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()   # 避免同一次 E 触发 battle._unhandled_input
		restart_requested.emit()
	elif k.keycode == KEY_R:
		_accepted_input = true
		_shown = false
		visible = false
		var vp2 := get_viewport()
		if vp2 != null:
			vp2.set_input_as_handled()
		retreat_requested.emit()
