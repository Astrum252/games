## 机关核心（设计书 §2.6「资源/机制型：破坏机关、开启通路、拾取关键物」）
##
## 设计书要求「强调环境互动」——玩家要主动去拆东西，而不是站着打怪。
##
## 设计取舍：
##   · 不打它就不会死，敌人也不会打它 —— 它是**可选目标**，
##     玩家可以选择先清怪再拆，或者边打边拆。这是"资源/机制型"的策略空间。
##   · 靠近按 E 拆（复用既有交互键，不新增按键，符合 §2.6 硬约束）。
##   · 拆完发一个信号，battle.gd 计数，全拆完即胜。
extends Node2D

signal destroyed()

const FONT_SIZE := 6
const INTERACT_RANGE := 30.0

var world_scale := 1.0

var _destroyed := false
var _t := 0.0
var _font: Font = null

func _ready() -> void:
	add_to_group("resource_cores")
	add_to_group("interactables")
	z_index = 0
	_font = load("res://scripts/font_util.gd").get_font()

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

## 玩家按 E 交互时被调用（battle._try_interact 遍历 interactables 组）
func interact(_player: Node) -> String:
	if _destroyed:
		return ""
	_destroyed = true
	remove_from_group("interactables")
	destroyed.emit()
	queue_redraw()
	return "机关核心已破坏"

func is_destroyed() -> bool:
	return _destroyed

func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	if _destroyed:
		# 拆掉之后只剩一堆零件
		draw_rect(Rect2(Vector2(-7, 1), Vector2(14, 4)), Color(0.24, 0.22, 0.2, 1.0), true)
		draw_rect(Rect2(Vector2(-4, -2), Vector2(5, 3)), Color(0.3, 0.28, 0.24, 1.0), true)
		draw_rect(Rect2(Vector2(2, -1), Vector2(4, 2)), Color(0.28, 0.26, 0.22, 1.0), true)
		return
	var ws := 1.0   # 不乘 world_scale：父级已带世界缩放，再乘会缩成一个点
	# 底座
	draw_rect(Rect2(Vector2(-8, -3) * ws, Vector2(16, 6) * ws), Color(0.34, 0.3, 0.26, 1.0), true)
	# 核心柱
	draw_rect(Rect2(Vector2(-5, -14) * ws, Vector2(10, 12) * ws), Color(0.42, 0.38, 0.33, 1.0), true)
	# 发光的核心（脉动）
	var glow := Color(1.0, 0.55, 0.3, 0.5 + 0.4 * pulse)
	draw_circle(Vector2(0, -10) * ws, 3.5 * ws, glow)
	draw_circle(Vector2(0, -10) * ws, 1.8 * ws, Color(1.0, 0.85, 0.55, 0.95))
	# 提示：这是可以拆的
	if _font != null:
		draw_string(_font, Vector2(-14, -18 * ws), "[E] 拆", HORIZONTAL_ALIGNMENT_CENTER,
			28, FONT_SIZE, Color(1.0, 0.78, 0.45, 0.9))
