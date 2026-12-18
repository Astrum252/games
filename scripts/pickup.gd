## 材料掉落飘字（美术第六轮接线）
##
## 这个场景 + 脚本早就写好了，但**全工程没有任何地方实例化它** ——
## 击杀敌人时 battle.gd 直接 GameState.add_materials() 入账，屏幕上什么都不显示，
## 玩家完全不知道自己掉了材料，击杀反馈是断的。
##
## 现在由 battle.gd::on_enemy_killed 在敌人死亡处生成一个，向上飘 + 淡出。
##
## 设计取舍：
##   · 不用 Label 节点（会带默认字体，中文可能缺字且和像素风不符），改用 _draw 直接画，
##     字体走 FontUtil，与其它 UI 同一套。
##   · 四向 1px 黑描边，保证在亮的土黄地面上也看得清。
##   · 上浮 + 末段淡出，不做弹跳（战斗里弹跳太吵）。
extends Node2D

const FontUtil := preload("res://scripts/font_util.gd")

const SIZE := 7
const LIFE := 1.1
const RISE := 22.0
const COL_TEXT := Color(1.0, 0.88, 0.52, 1.0)   # 金色，与材料 chip 一致
const COL_OUTLINE := Color(0.04, 0.04, 0.06, 0.9)

var amount: int = 1
var label_text: String = ""      # 空则用 "+N"
var _life := LIFE
var _font: Font = null

func _ready() -> void:
	z_index = 5
	_font = FontUtil.get_font()
	set_process(true)

func _process(delta: float) -> void:
	_life -= delta
	position.y -= RISE * delta
	if _life <= 0.0:
		queue_free()
		return
	queue_redraw()

func _draw() -> void:
	if _font == null:
		return
	var txt := label_text if label_text != "" else "+%d" % amount
	# 末 0.35s 淡出
	var a := clampf(_life / 0.35, 0.0, 1.0)
	var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
	var at := Vector2(-w * 0.5, 0)
	# 四向描边
	for off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(_font, at + off, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE,
			Color(COL_OUTLINE.r, COL_OUTLINE.g, COL_OUTLINE.b, COL_OUTLINE.a * a))
	draw_string(_font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE,
		Color(COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, a))
