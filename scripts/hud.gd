## 通用 HUD：淡入淡出 + 底部半透明信息条（左侧资源状态 chips + 右侧操作提示）。
## 美术/UI 升级：原来是一行贴右上的纯文字、无底板；现在改成底部横条：
##   左侧：材料 x / 灰烬 Lv / 林 好感 —— 金色小标签（Chip）
##   右侧：操作提示（如「方向键移动，靠近发光点按 E 交互」）
## 接口不变：set_info(text) 仍可传整句提示；额外提供 set_chips(dict) 设置左侧状态。
## 空文本时底条自动隐藏，避免在不需要的场景留一条空黑块。
extends CanvasLayer

const FontUtil := preload("res://scripts/font_util.gd")

@onready var _fade: ColorRect = $Fade
@onready var _bar: PanelContainer = $BottomBar
@onready var _chips_box: HBoxContainer = $BottomBar/Row/Chips
@onready var _info: Label = $BottomBar/Row/InfoLabel

const CHIP_DEFS := [
	{"key": "materials", "icon": "◆", "color": Color(1.0, 0.82, 0.36, 1.0)},
	{"key": "level", "icon": "▲", "color": Color(0.62, 0.86, 1.0, 1.0)},
	{"key": "affinity", "icon": "♥", "color": Color(1.0, 0.62, 0.68, 1.0)},
	# 美术第七轮：荣誉（设计书 §1.6）。用 ◇ 与材料的 ◆ 区分，颜色随档位变。
	{"key": "honor", "icon": "◇", "color": Color(0.85, 0.78, 1.0, 1.0)},
]
const CHIP_COLORS := {
	"materials": Color(1.0, 0.82, 0.36, 1.0),
	"level": Color(0.62, 0.86, 1.0, 1.0),
	"affinity": Color(1.0, 0.62, 0.68, 1.0),
	"honor": Color(0.85, 0.78, 1.0, 1.0),
}
const CHIP_ICONS := {"materials": "◆", "level": "▲", "affinity": "♥", "honor": "◇"}

var _chip_values: Dictionary = {}   # key -> 文本

func _ready() -> void:
	add_to_group("hud")
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _info != null:
		_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_info.add_theme_font_override("font", FontUtil.get_font())
	if _bar != null:
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_refresh()

func fade_out() -> void:
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var t := create_tween()
	t.tween_property(_fade, "color:a", 1.0, 0.25)

func fade_in() -> void:
	var t := create_tween()
	t.tween_property(_fade, "color:a", 0.0, 0.25)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_info(text: String) -> void:
	if _info != null:
		_info.text = text
	_refresh()

## 设置左侧资源状态 chips（key: materials / level / affinity）
## 传空字典清空；值会显示为「图标 值」的小标签。
func set_chips(chips: Dictionary) -> void:
	_chip_values = chips.duplicate(true)
	_refresh()

func _refresh() -> void:
	if _bar == null:
		return
	var has_info := _info != null and _info.text != ""
	# 清空旧 chips
	if _chips_box != null:
		for c in _chips_box.get_children():
			c.queue_free()
		for c in _chips_box.get_children():
			_chips_box.remove_child(c)
		# 顺序固定：materials → level → affinity
		for def in CHIP_DEFS:
			var key := str(def["key"])
			if not _chip_values.has(key):
				continue
			var chip := PanelContainer.new()
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.09, 0.11, 0.15, 0.95)
			sb.border_width_left = 1
			sb.border_width_top = 1
			sb.border_width_right = 1
			sb.border_width_bottom = 1
			sb.border_color = Color(CHIP_COLORS[key].r, CHIP_COLORS[key].g, CHIP_COLORS[key].b, 0.55)
			sb.set_corner_radius_all(2)
			sb.content_margin_left = 3.0
			sb.content_margin_right = 4.0
			sb.content_margin_top = 0.0
			sb.content_margin_bottom = 0.0
			chip.add_theme_stylebox_override("panel", sb)
			var lbl := Label.new()
			lbl.text = "%s %s" % [CHIP_ICONS[key], str(_chip_values[key])]
			lbl.add_theme_font_override("font", FontUtil.get_font())
			lbl.add_theme_font_size_override("font_size", 7)
			lbl.add_theme_color_override("font_color", CHIP_COLORS[key])
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chip.add_child(lbl)
			_chips_box.add_child(chip)
	var show_bar := has_info or (_chips_box != null and _chips_box.get_child_count() > 0)
	_bar.visible = show_bar
