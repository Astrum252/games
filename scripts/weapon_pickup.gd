## 地面武器掉落物（M1-A · 开发总纲 §5.1「武器靠捡」）
##
## 行为：
##   · 玩家进入 PICKUP_RANGE 且按 E → 拾取（拾取逻辑走 player.pickup_weapon()，
##     有空槽先填空槽，双手都满则替换较弱的一把）
##   · 拾取后自动销毁；玩家提示文字由 player 自己的 toast 显示
##   · 视觉按品质配色：粗制白 / 优良蓝 / 传世金（§5.4 首版 3 档）
##   · 支持悬浮旋转 + 品质光晕，远远就能看出"有东西可以捡"
##
## 使用方式（不依赖 battle.gd，可由关卡/宝箱/敌人掉落自由生成）：
##   var wp := WEAPON_PICKUP_SCENE.instantiate()
##   wp.weapon = WeaponData.roll_random()
##   wp.position = 某个位置
##   add_child(wp)
extends Node2D

const WeaponData := preload("res://scripts/weapon_data.gd")
const FontUtil := preload("res://scripts/font_util.gd")
const ICON_DIR := "res://assets/sprites/weapons/"

## 玩家按 E 的拾取距离（略大于 battle.gd 机关的 56，掉落物不该难捡）
const PICKUP_RANGE := 42.0
const BOB_AMP := 3.0            # 上下浮动幅度
const BOB_SPEED := 3.2          # 浮动速度
const SPIN_SPEED := 1.6         # 中心菱形旋转速度
const LABEL_SIZE := 8

# ---- 对外：本掉落物携带的武器实例（由生成方 set / 直接赋值）----
var weapon: Dictionary = {}
## 无武器数据时用的随机种子武器 id（空 = 随机）
var weapon_id := ""
var quality_id := ""

# ---- 内部状态（成员变量集中在类顶部）----
var _t := 0.0
var _picked := false
var _near := false
var _player_near: Node = null
var _color := Color(0.91, 0.91, 0.91, 1.0)
var _glow_t := 0.0
var _icon: Texture2D = null
var _icon_id := ""

func _ready() -> void:
	add_to_group("weapon_pickups")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()

## 按武器 id 取 16×16 像素图标（缺图返回 null，回退到旧的菱形绘制）
func _icon_for(wid: String) -> Texture2D:
	if wid == _icon_id and _icon != null:
		return _icon
	_icon_id = wid
	_icon = null
	var p := ICON_DIR + wid + ".png"
	if wid != "" and ResourceLoader.exists(p):
		_icon = load(p) as Texture2D
	return _icon

func _process(delta: float) -> void:
	_t += delta
	_glow_t += delta
	# 视觉浮动：用绘制偏移，不改 position（避免影响拾取距离判定）
	queue_redraw()
	_update_near()

## 惰性补全武器数据：生成方只给 weapon_id / quality_id 也能工作
func _ensure_weapon() -> Dictionary:
	if not weapon.is_empty():
		return weapon
	if quality_id != "":
		weapon = WeaponData.make_instance(
			weapon_id if weapon_id != "" else WeaponData.DEFAULT_WEAPON_ID, quality_id)
	elif weapon_id != "":
		weapon = WeaponData.get_weapon(weapon_id)
	else:
		weapon = WeaponData.roll_random()
	_color = WeaponData.quality_color(weapon)
	return weapon

func _update_near() -> void:
	_ensure_weapon()
	var p := _find_player()
	if p == null:
		_near = false
		_player_near = null
		return
	_player_near = p
	var was := _near
	_near = global_position.distance_to((p as Node2D).global_position) <= PICKUP_RANGE
	if _near != was:
		queue_redraw()

func _find_player() -> Node:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return null
	var best: Node = null
	var best_d := INF
	for p in players:
		if not is_instance_valid(p) or not (p is Node2D):
			continue
		var d: float = global_position.distance_to((p as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = p
	return best

# ------------------------------------------------------------------
# 拾取
# ------------------------------------------------------------------
## 供玩家 / 外部调用：尝试拾取。成功返回 true
func try_pickup(player: Node) -> bool:
	if _picked:
		return false
	var w := _ensure_weapon()
	if w.is_empty():
		return false
	if player == null or not is_instance_valid(player):
		player = _find_player()
	if player == null or not is_instance_valid(player):
		return false
	# 距离校验：防止隔着半个屏幕被拾取
	if player is Node2D and global_position.distance_to((player as Node2D).global_position) > PICKUP_RANGE + 8.0:
		return false

	var slot := -1
	if player.has_method("pickup_weapon"):
		var res: Dictionary = player.call("pickup_weapon", w)
		slot = int(res.get("slot", -1))
		var replaced: Dictionary = res.get("replaced", {})
		if not replaced.is_empty() and player.has_method("set_toast_text"):
			player.call("set_toast_text", "换下 %s" % WeaponData.display_name(replaced))
	elif player.has_method("equip_weapon"):
		player.call("equip_weapon", w)
		slot = 0
	else:
		return false

	_picked = true
	remove_from_group("weapon_pickups")
	# 拾取音效（Sfx 是 autoload；缺失时静默）
	if is_inside_tree():
		var s := get_node_or_null("/root/Sfx")
		if s != null and s.has_method("play"):
			s.call("play", "pickup", -1.0, 0.9)
	queue_free()
	return true

## 供 Input 事件驱动的拾取（battle 场景里由 player 的 E 处理，或本节点自己收 E）
## 注意：不调用 set_input_as_handled —— battle.gd 的 E 交互（机关/补给）必须继续生效，
## 两者在同一帧内并存互不干扰（拾取只处理 weapon_pickups 自己）。
func _unhandled_input(event: InputEvent) -> void:
	if _picked or not _near:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		if _player_near != null:
			try_pickup(_player_near)

# ------------------------------------------------------------------
# 绘制
# ------------------------------------------------------------------
func _draw() -> void:
	_ensure_weapon()
	if _color.a <= 0.0:
		_color = WeaponData.quality_color(weapon)

	var bob := sin(_t * BOB_SPEED) * BOB_AMP
	var center := Vector2(0, bob)

	# 地面阴影（固定，不随浮动）→ 强化"悬空"读感
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_colored_polygon(_ellipse_points(Vector2(0, 6), 9.0, 3.2), Color(0, 0, 0, 0.35))

	# 品质光晕：外圈脉冲（传世最强，优良中等，粗制很弱）
	var glow := _glow_strength()
	var pulse := 0.65 + 0.35 * sin(_glow_t * 3.0)
	draw_circle(center, 13.0, Color(_color.r, _color.g, _color.b, 0.16 * glow * pulse))
	draw_arc(center, 12.0, 0.0, TAU, 20, Color(_color.r, _color.g, _color.b, 0.55 * glow), 1.5)

	# 2026-12-16：中心画武器本体的 16×16 像素图标（柴刀/长棍/铁尺/砍刀/双匕/重锤/长枪/投石索），
	# 品质由外圈光晕颜色表示；缺图时回退到原来的旋转菱形
	var wid := str(weapon.get("weapon_id", ""))
	var icon := _icon_for(wid)
	if icon != null:
		# 掉落物站在地上：武器图标稍大（18px）便于辨认
		var s := 18.0
		draw_texture_rect(icon, Rect2(center.x - s * 0.5, center.y - s * 0.5, s, s), false)
	else:
		var rot := _t * SPIN_SPEED
		var d := PackedVector2Array([
			center + Vector2(0, -7).rotated(rot),
			center + Vector2(5, 0).rotated(rot),
			center + Vector2(0, 7).rotated(rot),
			center + Vector2(-5, 0).rotated(rot),
		])
		draw_colored_polygon(d, Color(_color.r, _color.g, _color.b, 0.9))
		var loop := d.duplicate()
		loop.append(d[0])
		draw_polyline(loop, Color(0.05, 0.06, 0.08, 0.9), 1.0)

	# 名称标签
	_draw_label_above(center, WeaponData.display_name(weapon), bob)

	# 靠近时：底部 [E] 提示 + 词条列表
	if _near:
		_draw_hint(center)

func _glow_strength() -> float:
	match str(weapon.get("quality_id", "rough")):
		"legend": return 1.0
		"fine": return 0.7
		_: return 0.3

func _ellipse_points(center: Vector2, rx: float, ry: float, n := 14) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_label_above(center: Vector2, text: String, bob: float) -> void:
	var font := FontUtil.get_font()
	if font == null or text == "":
		return
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
	var at := center + Vector2(-w * 0.5, -16.0)
	# 1px 四向描边，任何背景可读
	for off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(font, at + off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE,
			Color(0.02, 0.02, 0.03, 0.92))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE,
		Color(_color.r, _color.g, _color.b, 1.0))

## 靠近提示：[E] 拾取 + 词条/机制名
func _draw_hint(center: Vector2) -> void:
	var font := FontUtil.get_font()
	if font == null:
		return
	var size := 8
	var lines: Array = ["[E] 拾取"]
	var affixes: Array = weapon.get("affixes", [])
	for a in affixes:
		var ad := WeaponData.get_affix(str(a))
		if not ad.is_empty():
			lines.append(str(ad.get("name", a)))
	var mech: Dictionary = weapon.get("mechanic", {})
	if not mech.is_empty():
		lines.append(str(mech.get("name", "")))
	for i in lines.size():
		var txt := str(lines[i])
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var at := center + Vector2(-w * 0.5, 20.0 + float(i) * 11.0)
		var col := Color(1.0, 0.96, 0.80, 0.95) if i == 0 else Color(0.80, 0.90, 1.0, 0.88)
		var bg := Rect2(at + Vector2(-3, -size + 1), Vector2(w + 6, size + 3))
		draw_rect(bg, Color(0.02, 0.03, 0.04, 0.62), true)
		draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

## 供测试 / 外部读取（不触发拾取）
func get_weapon() -> Dictionary:
	return _ensure_weapon()
