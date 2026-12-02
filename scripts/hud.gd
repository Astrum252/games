## 通用 HUD：淡入淡出 + 顶部信息条
extends CanvasLayer

@onready var _fade: ColorRect = $Fade
@onready var _info: Label = $InfoBar/Label

func _ready() -> void:
	add_to_group("hud")
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE

func fade_out() -> void:
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var t := create_tween()
	t.tween_property(_fade, "color:a", 1.0, 0.25)

func fade_in() -> void:
	var t := create_tween()
	t.tween_property(_fade, "color:a", 0.0, 0.25)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_info(text: String) -> void:
	_info.text = text
