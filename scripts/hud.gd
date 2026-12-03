## 通用 HUD：淡入淡出 + 右上角地点小字（无背景板，规格 §1.6）
extends CanvasLayer

@onready var _fade: ColorRect = $Fade
@onready var _info: Label = $InfoLabel

func _ready() -> void:
	add_to_group("hud")
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _info != null:
		_info.mouse_filter = Control.MOUSE_FILTER_IGNORE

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
