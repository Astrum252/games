## 场景元素基类：多边形占位 + 文字标注（设计书 §2.7）
## 形状语义：方=掩体 三角=陷阱 圆=交互 菱=功能 六边=动态 细长=连接
extends Node2D

const FontUtil := preload("res://scripts/font_util.gd")

const COL_SOLID := Color(0.33, 0.40, 0.48, 1.0)
const COL_LOW := Color(0.40, 0.47, 0.55, 1.0)
const COL_CRACK := Color(0.45, 0.42, 0.40, 1.0)
const COL_SPIKE := Color(0.85, 0.22, 0.25, 1.0)
const COL_SPIKE_DIM := Color(0.45, 0.16, 0.20, 1.0)
const COL_CIRCLE := Color(0.95, 0.78, 0.30, 1.0)
const COL_DIAMOND := Color(0.48, 0.35, 0.85, 1.0)
const COL_HEX := Color(0.95, 0.55, 0.20, 1.0)
const COL_SLAB := Color(0.62, 0.66, 0.72, 1.0)

const LABEL_SIZE := 11

## 平顶六边形：外接矩形 高/宽 比 = √3/2（据此把六边形精确贴合到元素尺寸）
const HEX_ASPECT := 0.8660254037844386

var label_text := ""
var label_alpha := 1.0
var in_combat := false
var label_offset := Vector2(0, 22)

## 设计书 §2.7：战斗中标签淡化到 30%，但危险元素（陷阱）常显
func set_combat(active: bool) -> void:
	in_combat = active
	label_alpha = 1.0 if (not active or is_danger()) else 0.3
	queue_redraw()

## 危险元素：标注常显。陷阱覆盖为 true
func is_danger() -> bool:
	return false

func _draw_label(_pos_hint := Vector2.ZERO) -> void:
	if label_text == "":
		return
	var font := FontUtil.get_font()
	if font == null:
		return
	var pos := label_offset if label_offset != Vector2(0, 22) else _pos_hint
	var w := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
	var at := pos - Vector2(w * 0.5, 0.0)
	var outline := Color(0.02, 0.02, 0.03, 0.92 * label_alpha)
	var fill := Color(0.95, 0.97, 1.0, label_alpha)
	# 1px 四向描边，保证任何背景下可读
	for off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(font, at + off, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, outline)
	draw_string(font, at, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, fill)
