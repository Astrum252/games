## 招牌机制：遇到前几次「你自己的尸体」（开发总纲 §8）
##
## 规则（§8.1–§8.4，已锁定）：
##   1. 玩家死亡 → 尸体记录写进存档（记录由 GameState 负责，本脚本只提供 make_record()）
##   2. 下一局走到同一地点 → 地上躺着前几次的你自己（spawn_for_area() 一次性摆出来）
##   3. 靠近按 E → 捡回那一次死时带着的武器
##   4. 尸体不攻击、不挡路、不进战斗 → 只是可交互物（Area2D，碰撞层/掩码全 0）
##   5. 只保留最近 5 具（trim_records() 给出唯一一份裁剪规则，供 GameState.add_corpse 复用）
##   6. 传世死亡时已保留（§5.5）→ 尸体不重复给，避免双倍获取
##
## 接入方式（不需要改 battle.gd / player.gd）：
##   · 本节点入组 "interactables" → battle.gd 的 _try_interact() 按距离找到它并调
##     interact(player)，与 mechanism.gd / item_pickup.gd 完全同构。
##   · 本节点同样自己收 E（_unhandled_input），所以在 segment/area 等没有 battle 的场景
##     里也能用；两路并存靠 _picked 去重。
##   · 生成一地的尸体只要一行：
##       Corpse.spawn_for_area(node, area_id)      # node 一般是 Elements 容器
##   · 死亡写记录（GameState 侧）：
##       gs.add_corpse(Corpse.make_record(area_id, player.global_position,
##                                        gs.deaths + 1, player.get_current_weapon(), gs.run_kills))
##
## 硬约束（不许破）：
##   · 碰撞体不缩小（碰撞体按 320×180 逻辑尺度，与 player.tscn 的胶囊完全相同）
##   · 不新增 png，只用现成的 assets/sprites/chars/player/idle_0.png
##   · 中文一律走 FontUtil.get_font()，禁止 ThemeDB.fallback_font
##   · z_index 低于玩家（-1 < 0），不遮挡操作
extends Area2D

## 尸体里的武器被取走（供 UI / 音效 / 统计挂接）
signal collected(weapon: Dictionary)

const WeaponData := preload("res://scripts/weapon_data.gd")
const FontUtil := preload("res://scripts/font_util.gd")

## 尸体场景路径：运行时 load()，避免 corpse.gd ⇄ corpse.tscn 循环预载
const CORPSE_SCENE_PATH := "res://scenes/corpse.tscn"

## 尸体上限（§8.4「只保留最近 5 具，更早的消失」）
const MAX_CORPSES := 5

## 交互距离：与 battle.gd 的 _try_interact() 阈值一致（56），
## 保证「battle 挑最近的交互物」与「自己收 E」判定完全一致。
const REACH := 56.0

## 逻辑分辨率 320×180 的可达范围：尸体位置夹在里面，避免刷到屏幕外/墙里（§8.4「路线变了可能遇不到」）
const WORLD_MIN := Vector2(12.0, 14.0)
const WORLD_MAX := Vector2(308.0, 166.0)

const HINT_SIZE := 8
const META_SIZE := 7
const COL_BODY := Color(0.45, 0.45, 0.55, 1.0)
const COL_META := Color(0.72, 0.74, 0.82, 0.92)
const COL_HINT := Color(0.40, 0.988, 0.945, 1.0)
const COL_LEGEND := Color(1.0, 0.82, 0.29, 1.0)
const COL_DIM := Color(0.62, 0.64, 0.70, 0.85)
const FADE_TIME := 0.18
const TIP_LIFE := 1.6
const TIP_RISE := 12.0
const ROTATE_ON_GROUND := 0.3   # 躺倒：稍微旋转（不做 90°，保持像素图可读）

# ---- 对外数据 ----
## 尸体记录（结构见 make_record()：area_id / x / y / run_index / weapon_id / quality_id / kills）
var corpse_data: Dictionary = {}
## 预览子节点标记（_ready 里用；防止预览模式递归生成自己）
var preview_child := false

# ---- 内部状态（集中声明）----
var _weapon: Dictionary = {}
var _picked := false
var _near := false
var _player: Node2D = null
var _font: Font = null
var _sprite: Sprite2D = null
var _t := 0.0
var _preview := false
var _notice_text := ""
var _notice_color := COL_DIM
var _notice_life := 0.0
var _notice_shown := false

# ---- 静态：本局已取走的尸体（GameState 没有回收钩子时的兜底）----
static var _collected: Dictionary = {}

func _ready() -> void:
	add_to_group("corpses")
	_font = FontUtil.get_font()
	_sprite = get_node_or_null("Sprite") as Sprite2D
	if _sprite != null:
		_sprite.modulate = COL_BODY
	if corpse_data.is_empty():
		if _should_preview():
			_build_preview()
		else:
			# 没有任何数据（被误放进场景）：给一份可读的兜底，不报错、不崩
			corpse_data = {
				"area_id": "", "run_index": 0, "weapon_id": "", "quality_id": "", "kills": 0,
			}
	_apply_data()
	if not _preview and not preview_child:
		add_to_group("interactables")
	queue_redraw()

# ------------------------------------------------------------------
# 数据注入
# ------------------------------------------------------------------
## 由生成方注入一条尸体记录（可在 add_child 之前或之后调用）
func setup(data: Dictionary) -> void:
	corpse_data = (data as Dictionary).duplicate(true) if typeof(data) == TYPE_DICTIONARY else {}
	_weapon = {}
	_apply_data()
	if is_inside_tree():
		queue_redraw()

## 把记录落到外观/位置上（幂等）
func _apply_data() -> void:
	if corpse_data.is_empty():
		return
	# 位置：记录存的是 320×180 逻辑世界坐标；夹进可达范围。
	# 预览子节点的 x/y 是「相对父节点的偏移」，不能走世界坐标夹取，否则会被推到墙角。
	if preview_child:
		position = Vector2(float(corpse_data.get("x", 0.0)), float(corpse_data.get("y", 0.0)))
	else:
		var at := _record_position(corpse_data)
		if at != Vector2.ZERO:
			position = at
	# 躺倒 + 压暗：灰暗的另一个自己
	if _sprite != null:
		_sprite.rotation = float(corpse_data.get("rotation", ROTATE_ON_GROUND))
		_sprite.modulate = COL_BODY

func _record_position(rec: Dictionary) -> Vector2:
	if not rec.has("x") or not rec.has("y"):
		return Vector2.ZERO
	return Vector2(
		clampf(float(rec.get("x", 0.0)), WORLD_MIN.x, WORLD_MAX.x),
		clampf(float(rec.get("y", 0.0)), WORLD_MIN.y, WORLD_MAX.y))

# ------------------------------------------------------------------
# 武器重建
# ------------------------------------------------------------------
## 按记录重建那一次死时带着的武器（同一记录 → 同一把武器，可复现）
func get_weapon_instance() -> Dictionary:
	if not _weapon.is_empty():
		return _weapon
	_weapon = rebuild_weapon(corpse_data)
	return _weapon

static func rebuild_weapon(rec: Dictionary) -> Dictionary:
	var wid := str(rec.get("weapon_id", ""))
	var qid := str(rec.get("quality_id", ""))
	if wid == "":
		return {}
	if qid == "":
		qid = WeaponData.DEFAULT_QUALITY_ID
	var mid := str(rec.get("mechanic_id", ""))
	# 记录里存了词条就用存的（死亡那一刻的真相）；没存就按品质确定性补，
	# 这样读档几次、换几个进程重建，拿到的是同一把（不能刷词条）
	var affixes: Array = []
	var raw = rec.get("affixes", [])
	if typeof(raw) == TYPE_ARRAY and not (raw as Array).is_empty():
		affixes = (raw as Array).duplicate()
	else:
		affixes = _deterministic_affixes(wid, qid, str(rec.get("area_id", "")),
			int(rec.get("run_index", 0)))
	return WeaponData.make_instance(wid, qid, affixes, mid)

## 确定性词条：按「武器 × 品质 × 地点 × 第几局」定种子，同一具尸体永远同一套词条
static func _deterministic_affixes(wid: String, qid: String, area_id: String, run_index: int) -> Array:
	var q: Dictionary = WeaponData.get_quality(qid)
	var lo := int(q.get("affix_min", 0))
	var hi := int(q.get("affix_max", lo))
	if hi <= 0:
		return []
	var pool: Array = []
	for a in WeaponData.get_all_affixes():
		if typeof(a) == TYPE_DICTIONARY:
			pool.append(str((a as Dictionary).get("id", "")))
	pool = pool.filter(func(x): return x != "")
	if pool.is_empty():
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(("%s|%s|%s|%d" % [wid, qid, area_id, run_index]).hash())
	var n := clampi(rng.randi_range(lo, hi), 0, pool.size())
	var out: Array = []
	for i in n:
		var idx := rng.randi_range(0, pool.size() - 1)
		out.append(str(pool[idx]))
		pool.remove_at(idx)
	return out

# ------------------------------------------------------------------
# 每帧：靠近检测 / 提示淡出
# ------------------------------------------------------------------
func _process(delta: float) -> void:
	if _picked:
		return
	_t += delta
	_update_near()
	if _notice_life > 0.0:
		_notice_life = maxf(0.0, _notice_life - delta)
		queue_redraw()

func _update_near() -> void:
	if _preview:
		# 预览模式没有玩家：直接亮出 [E] 提示，方便截图/调试看效果
		if not _near:
			_near = true
			queue_redraw()
		return
	if _player == null or not is_instance_valid(_player):
		_player = _find_player()
	if _player == null:
		if _near:
			_near = false
			queue_redraw()
		return
	var now := global_position.distance_to(_player.global_position) <= REACH
	if now != _near:
		_near = now
		queue_redraw()
	elif _near:
		queue_redraw()   # 靠近时呼吸描边

func _find_player() -> Node2D:
	# 未入树时 get_tree() 为 null（工具脚本/测试里常见），直接返回 null 而不是报错
	if not is_inside_tree():
		return null
	var tree := get_tree()
	if tree == null:
		return null
	var players := tree.get_nodes_in_group("player")
	if players.is_empty():
		return null
	var best: Node2D = null
	var best_d := INF
	for p in players:
		if not is_instance_valid(p) or not (p is Node2D):
			continue
		var d: float = global_position.distance_to((p as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = p as Node2D
	return best

# ------------------------------------------------------------------
# 交互（拾回武器）
# ------------------------------------------------------------------
## battle.gd 的 _try_interact() 走这个入口（与 mechanism.gd / item_pickup.gd 同构）
func interact(player: Node = null) -> String:
	var w := get_weapon_instance()
	var ok := try_collect(player)
	if ok:
		return "拾回 %s" % WeaponData.display_name(w)
	return _notice_text

## 核心：靠近按 E → 取回那一次死时带着的武器
## 返回 true = 真的拿到手了（此时本节点会淡出销毁）
func try_collect(player: Node = null) -> bool:
	if _picked:
		return false
	var p: Node = player
	if p == null or not is_instance_valid(p):
		p = _find_player()
	if p == null or not is_instance_valid(p):
		return false
	# 距离校验：隔着半个屏幕不许隔空取物
	if p is Node2D and global_position.distance_to((p as Node2D).global_position) > REACH + 8.0:
		return false

	var qid := str(corpse_data.get("quality_id", ""))
	# 规则 6：传世死亡时已保留（§5.5），尸体不重复给 —— 否则等于双倍获取
	if qid == "legend":
		_notify("那具尸体身上空了 —— 传世已经跟着你回来", COL_LEGEND)
		return false

	var w := get_weapon_instance()
	if w.is_empty():
		_notify("他身上什么也没留下", COL_DIM)
		return false

	# 交给玩家：优先 weapon_pickup 同款智能装备（有空槽填空槽，满则换弱的一把）
	if p.has_method("pickup_weapon"):
		var res = p.call("pickup_weapon", w)
		if typeof(res) != TYPE_DICTIONARY:
			return false  # 玩家没收下（不应发生）
		var replaced: Dictionary = (res as Dictionary).get("replaced", {})
		if replaced.is_empty():
			if p.has_method("set_toast_text"):
				p.call("set_toast_text", "拾回 %s" % WeaponData.display_name(w))
	elif p.has_method("equip_weapon"):
		p.call("equip_weapon", w)
	else:
		return false

	_picked = true
	remove_from_group("interactables")
	remove_from_group("corpses")
	mark_collected(corpse_data)
	collected.emit(w)
	if is_inside_tree():
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, FADE_TIME)
		tw.tween_callback(queue_free)
	else:
		queue_free()
	return true

## battle.gd 的 E 走 _try_interact()；这里再自己收一份，让没有 battle 的场景也能用
func _unhandled_input(event: InputEvent) -> void:
	if _picked or not _near:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		try_collect(_player)

func _notify(text: String, color: Color) -> void:
	_notice_text = text
	_notice_color = color
	_notice_life = TIP_LIFE
	_notice_shown = true
	queue_redraw()

# ------------------------------------------------------------------
# 绘制：地面阴影 + 呼吸描边 + 文字（名字 / 第几次 / [E] 提示）
# ------------------------------------------------------------------
func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 躺在地上的自己压在土上：软阴影，先画（在 Sprite 子节点之下）
	_draw_ellipse(Vector2(0.0, 3.0), 5.6, 2.2, Color(0.0, 0.0, 0.0, 0.34))

	if _near and not _picked:
		var pulse := 0.55 + 0.45 * sin(_t * 3.4)
		draw_arc(Vector2(0.0, 2.0), 6.5, 0.0, TAU, 18,
			Color(COL_HINT.r, COL_HINT.g, COL_HINT.b, 0.42 * pulse), 1.0)

	var font := _font
	if font == null:
		return

	# 武器名（品质色）：一眼看出这具尸体带着什么
	var w := get_weapon_instance()
	var legend := str(corpse_data.get("quality_id", "")) == "legend"
	var name_text := WeaponData.display_name(w) if not w.is_empty() else "空手"
	var name_col := COL_LEGEND if legend else WeaponData.quality_color(w) if not w.is_empty() else COL_META
	if w.is_empty():
		name_col = COL_META
	_draw_text(font, Vector2(0.0, -13.0), name_text, META_SIZE, name_col)

	# 第几次倒下 + 那一次杀了几人（§8.2 叙事：你看到自己怎么死的）
	var run_index := int(corpse_data.get("run_index", 0))
	var kills := int(corpse_data.get("kills", 0))
	var meta := ""
	if run_index > 0:
		meta = "第 %d 次 · 击杀 %d" % [run_index, kills]
	elif kills > 0:
		meta = "击杀 %d" % kills
	if meta != "":
		_draw_text(font, Vector2(0.0, -21.0), meta, META_SIZE, COL_META)

	# 靠近时的 [E] 提示
	if _near and not _picked:
		if legend:
			_draw_text(font, Vector2(0.0, 11.0), "[E] 传世已随身", HINT_SIZE, COL_LEGEND)
		elif w.is_empty():
			_draw_text(font, Vector2(0.0, 11.0), "[E] 看一眼", HINT_SIZE, COL_DIM)
		else:
			_draw_text(font, Vector2(0.0, 11.0), "[E] 取回武器", HINT_SIZE, COL_HINT)

	# 结果提示（上浮淡出）：传世不给 / 空手
	if _notice_life > 0.0 and _notice_text != "":
		var e := 1.0 - _notice_life / TIP_LIFE
		var c := Color(_notice_color.r, _notice_color.g, _notice_color.b,
			clampf(_notice_life / (TIP_LIFE * 0.55), 0.0, 1.0))
		_draw_text(font, Vector2(0.0, -30.0 - e * TIP_RISE), _notice_text, META_SIZE, c)

func _draw_ellipse(center: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 14:
		var a := TAU * float(i) / 14.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)

## 居中文字 + 1px 四向描边（任何背景可读，和 scene_element.gd 的做法一致）
## 加了一层半透明底板：尸体标签会叠在其他场景元素（掩体/陷阱）上，
## 只靠描边仍然看不清，底板能把它和背景分开。
func _draw_text(font: Font, at: Vector2, text: String, size: int, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := at - Vector2(w * 0.5, 0.0)
	# 底板：贴住文字宽度，高 size+2，alpha 0.55 足够压住背景又不遮住尸体本体
	var pad := 1.0
	draw_rect(Rect2(pos + Vector2(-pad, -size), Vector2(w + pad * 2.0, float(size) + 2.0)),
		Color(0.04, 0.045, 0.06, 0.55), true)
	var outline := Color(0.02, 0.02, 0.03, 0.9 * col.a)
	for off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(font, pos + off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

# ------------------------------------------------------------------
# 静态：记录 / 裁剪 / 过滤 / 取走 / 生成
# ------------------------------------------------------------------
## 造一条尸体记录（死亡时由 GameState 侧调用，写进存档的 "corpses" 键）
## 词条与传世机制一并存下来，保证重建出来的是「那一把」而不是同品质的另一把。
static func make_record(area_id: String, at: Vector2, run_index: int,
		weapon: Dictionary, kills: int) -> Dictionary:
	var rec := {
		"area_id": area_id,
		"x": snappedf(at.x, 0.1),
		"y": snappedf(at.y, 0.1),
		"run_index": run_index,
		"weapon_id": str(weapon.get("weapon_id", "")),
		"quality_id": str(weapon.get("quality_id", "")),
		"kills": kills,
	}
	var raw = weapon.get("affixes", [])
	if typeof(raw) == TYPE_ARRAY and not (raw as Array).is_empty():
		rec["affixes"] = (raw as Array).duplicate()
	var mid := WeaponData.get_mechanic_id(weapon)
	if mid != "":
		rec["mechanic_id"] = mid
	return rec

## §8.4 裁剪规则：按追加顺序，最老的先丢，只留最近 max_n 具
static func trim_records(list: Array, max_n: int = MAX_CORPSES) -> Array:
	var out: Array = []
	if typeof(list) != TYPE_ARRAY:
		return out
	for r in list:
		if typeof(r) == TYPE_DICTIONARY and not (r as Dictionary).is_empty():
			out.append((r as Dictionary).duplicate(true))
	var cap := maxi(0, max_n)
	if out.size() > cap:
		out = out.slice(out.size() - cap, out.size())
	return out

## 按地点过滤（§8.2：只在自己死过的地方遇到自己）
static func filter_by_area(list: Array, area_id: String) -> Array:
	var out: Array = []
	if typeof(list) != TYPE_ARRAY:
		return out
	for r in list:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		if str((r as Dictionary).get("area_id", "")) == area_id:
			out.append((r as Dictionary).duplicate(true))
	return out

## 尸体身份键：同一条记录 → 同一个键（用于「取过就不再刷」）
static func corpse_key(rec: Dictionary) -> String:
	if rec.is_empty():
		return ""
	return "%s|%.1f|%.1f|%d|%s|%s" % [
		str(rec.get("area_id", "")), float(rec.get("x", 0.0)), float(rec.get("y", 0.0)),
		int(rec.get("run_index", 0)), str(rec.get("weapon_id", "")),
		str(rec.get("quality_id", ""))]

static func is_collected(rec: Dictionary) -> bool:
	return _collected.has(corpse_key(rec))

## 标记已取走：优先交给 GameState 回收（若 lead 加了钩子），否则记在本局内存里兜底。
## 只调一个明确吃 Dictionary 的方法名，避免和「remove_corpse(index: int)」这类签名撞车。
static func mark_collected(rec: Dictionary) -> void:
	var key := corpse_key(rec)
	if key == "":
		return
	_collected[key] = true
	var gs := _game_state()
	if gs != null and gs.has_method("consume_corpse"):
		gs.call("consume_corpse", rec)

## 测试用：清空「已取走」登记
static func reset_collected_registry() -> void:
	_collected.clear()

static func _game_state() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var r := (loop as SceneTree).root
		if r != null:
			return r.get_node_or_null("GameState")
	return null

## 把一个地点的尸体一次性摆到 parent 下（battle/segment/area 生成关卡后调一行即可）
static func spawn_for_area(parent: Node, area_id: String) -> Array:
	var out: Array = []
	if parent == null or not is_instance_valid(parent):
		return out
	var gs := _game_state()
	if gs == null or not gs.has_method("get_corpses"):
		return out
	var recs: Array = []
	var raw = gs.call("get_corpses", area_id)
	if typeof(raw) == TYPE_ARRAY:
		recs = raw as Array
	# 双保险：GameState 若返回全量，这里再按地点筛一次
	var mine := filter_by_area(recs, area_id)
	var ps := load(CORPSE_SCENE_PATH) as PackedScene
	if ps == null:
		return out
	for rec in mine:
		if is_collected(rec):
			continue
		var c := ps.instantiate()
		if c == null:
			continue
		c.call("setup", rec)
		parent.add_child(c)
		out.append(c)
	return out

# ------------------------------------------------------------------
# 预览（只在「没有任何玩家/战斗、也没注入数据」时触发，用于截图与调试）
# 游戏内永远不会走到这里：battle 场景一定有 "battle"/"player" 组。
# ------------------------------------------------------------------
func _should_preview() -> bool:
	if preview_child or not is_inside_tree():
		return false
	if get_tree().get_first_node_in_group("player") != null:
		return false
	if get_tree().get_first_node_in_group("battle") != null:
		return false
	return true

func _build_preview() -> void:
	_preview = true
	position = Vector2(160.0, 96.0)
	# 预览专用：铺一层战场背景，截图才看得出「尸体躺在哪里」。
	# 只在预览里加（游戏内由 battle.gd 负责背景），所以不会多出第二层背景。
	_mount_preview_backdrop("oldtown")
	var samples := [
		{"area_id": "oldtown", "x": 160.0, "y": 96.0, "run_index": 7,
			"weapon_id": "staff", "quality_id": "fine", "kills": 23},
		{"area_id": "oldtown", "x": 88.0, "y": 134.0, "run_index": 4,
			"weapon_id": "machete", "quality_id": "rough", "kills": 9},
		{"area_id": "oldtown", "x": 232.0, "y": 134.0, "run_index": 6,
			"weapon_id": "cleaver", "quality_id": "rough", "kills": 17},
		{"area_id": "oldtown", "x": 56.0, "y": 62.0, "run_index": 2,
			"weapon_id": "iron_ruler", "quality_id": "rough", "kills": 5},
		{"area_id": "oldtown", "x": 264.0, "y": 62.0, "run_index": 11,
			"weapon_id": "staff", "quality_id": "legend", "kills": 41},
	]
	corpse_data = samples[0].duplicate(true)
	var ps := load(CORPSE_SCENE_PATH) as PackedScene
	if ps == null:
		return
	for i in range(1, samples.size()):
		var c := ps.instantiate()
		if c == null:
			continue
		c.set("preview_child", true)
		# 子节点位置是相对父节点的：记录里的 x/y 是绝对世界坐标，这里换算成相对偏移
		var rec: Dictionary = (samples[i] as Dictionary).duplicate(true)
		var abs_at := _record_position(rec)
		rec["x"] = abs_at.x - position.x
		rec["y"] = abs_at.y - position.y
		c.call("setup", rec)
		if "preview_child" in c:
			c.set("preview_child", true)
		add_child(c)

## 预览专用背景 + 相机（只在 _build_preview 里调用；缺场景/脚本时静默跳过）
## 两个都必须 top_level：本节点自己也被摆在 (160,96)，不脱钩的话相机和背景会继承
## 这层平移，导致画面整体偏移、尸体被挤出视口。
func _mount_preview_backdrop(area: String) -> void:
	var path := "res://scenes/backdrop.tscn"
	if not ResourceLoader.exists(path):
		return
	var bps := load(path) as PackedScene
	if bps == null:
		return
	var cam := get_node_or_null("PreviewCamera") as Camera2D
	if cam == null:
		cam = Camera2D.new()
		cam.name = "PreviewCamera"
		add_child(cam)
	cam.top_level = true
	cam.position = Vector2(160.0, 90.0)
	cam.make_current()
	var bd := bps.instantiate()
	if bd == null:
		return
	if bd.has_method("set_area"):
		bd.call("set_area", area)
	elif "area_id" in bd:
		bd.set("area_id", area)
	add_child(bd)
	bd.top_level = true
	bd.position = Vector2.ZERO
	move_child(bd, 0)
