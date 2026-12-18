## 营地（2026-12-15 重做 · 夜色围火营地）
##
## 画面：camp_scene.gd 程序化绘制（夜空/月亮/山脊/松林/被火光照亮的空地/帐篷/背包/插在地上的剑/石圈营火/烟/萤火）。
##       主角以 AnimatedSprite2D 坐在火边（轻微呼吸与火光染色，由本脚本驱动）。
## 信息：左上标题 + 一句小字；底部统计条（最远/击杀/倒下/留存的传世）+ 右下操作提示。
## 交互：E/Enter 出发 → 生成本局路线并进战斗；Tab/I 背包；E 在背包打开时不触发出发。
## 只调用 GameState / RunGenerator / SceneRouter 的公开接口，不碰它们的内部实现。
extends Node2D

const Challenge := preload("res://scripts/challenge.gd")

const FontUtil := preload("res://scripts/font_util.gd")
const RunGenerator := preload("res://scripts/run_generator.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const BAG_SCENE := preload("res://scenes/bag_panel.tscn")

const FONT_TITLE := 10
const FONT_STATS := 8
const FONT_SMALL := 8

## 角色位置（火堆左侧；camp_scene.gd 的光晕中心在 (158,141)）
const CHAR_POS := Vector2(122.0, 134.0)
## 一句随机的夜话（按刷新轮换，不重复堆屏）
const NIGHT_LINES := [
	"夜里，火还亮着。",
	"风从垭口下来，火苗歪了歪。",
	"有人在远处翻了个身，说了句梦话。",
	"明天还要走很远的路。",
	"添一根柴，再坐一会儿。",
]

## 挑战变体选择面板（§3.4）
var _challenge_panel: Node = null
var _title: Label = null
var _subtitle: Label = null
var _stats: Label = null
var _legend: Label = null
var _hint: Label = null
var _hud: CanvasLayer = null
var _font: Font = null
var _bag: Control = null
var _figure: AnimatedSprite2D = null
var _t := 0.0
var _line_idx := 0
var _starting := false

func _ready() -> void:
	add_to_group("camp")
	_font = FontUtil.get_font()
	_collect_nodes()
	_apply_fonts()
	_mount_bag()
	_refresh()
	_line_idx = randi() % NIGHT_LINES.size()
	if not GameState.state_changed.is_connected(_refresh):
		GameState.state_changed.connect(_refresh)
	if _hud != null and _hud.has_method("set_info"):
		_hud.call("set_info", "")     # 营地自己的文字都在画面内，右上角不叠长句
	_figure = get_node_or_null("Player") as AnimatedSprite2D
	_mount_settings()
	_mount_ambient()

## 环境音（camp_amb：夜风/虫鸣/篝火）
func _mount_ambient() -> void:
	var script := load("res://scripts/ambient.gd")
	if script == null:
		return
	var amb: Node = (script as GDScript).new()
	if amb == null:
		return
	amb.set("_track", "camp")
	amb.name = "Ambient"
	add_child(amb)

## 设置面板（Esc 打开）：只在场景里挂一个实例
func _mount_settings() -> void:
	var existing := get_tree().get_first_node_in_group("settings_panel")
	if existing != null and is_instance_valid(existing):
		return
	var script := load("res://scripts/settings_panel.gd")
	if script == null:
		return
	var sp: CanvasLayer = (script as GDScript).new() as CanvasLayer
	if sp == null:
		return
	sp.name = "SettingsPanel"
	add_child(sp)

func _collect_nodes() -> void:
	_title = get_node_or_null("UILayer/TitleLabel") as Label
	_subtitle = get_node_or_null("UILayer/SubtitleLabel") as Label
	_stats = get_node_or_null("UILayer/StatsLabel") as Label
	_legend = get_node_or_null("UILayer/LegendLabel") as Label
	_hint = get_node_or_null("UILayer/HintLabel") as Label
	_hud = get_node_or_null("UILayer/HUD") as CanvasLayer

## 中文字体统一走 FontUtil（禁止 ThemeDB.fallback_font）
func _apply_fonts() -> void:
	_style(_title, FONT_TITLE)
	_style(_subtitle, FONT_SMALL)
	_style(_stats, FONT_STATS)
	_style(_legend, FONT_SMALL)
	_style(_hint, FONT_SMALL)

func _style(l: Label, size: int) -> void:
	if l == null:
		return
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)

## 营地也能看背包（同一份 GameState.inventory，与战斗/据点里看到的同一个背包）
func _mount_bag() -> void:
	var layer := get_node_or_null("BagLayer")
	if layer == null:
		return
	_bag = BAG_SCENE.instantiate() as Control
	if _bag == null:
		return
	layer.add_child(_bag)
	if _bag.has_method("bind_inventory"):
		_bag.call("bind_inventory", GameState.inventory)

func _process(delta: float) -> void:
	_t += delta
	if _figure != null:
		# 火光染色：轻微呼吸式明暗（暖色乘在精灵上，不改变贴图）
		var breath := 0.5 + 0.5 * sin(_t * 4.6)
		var warm := 0.82 + 0.14 * breath + 0.04 * sin(_t * 9.3 + 1.2)
		_figure.modulate = Color(1.0, warm * 0.94, warm * 0.82, 1.0)

# ==================================================================
# 显示
# ==================================================================
func _refresh() -> void:
	if _title != null:
		_title.text = "营地"
	if _subtitle != null:
		_subtitle.text = NIGHT_LINES[_line_idx % NIGHT_LINES.size()]
	if _stats != null:
		var area := GameState.farthest_area_name
		_stats.text = "最远：%s · 击杀 %d · 倒下 %d 次" % [
			area if area != "" else "—", GameState.best_kills, GameState.deaths]
	if _legend != null:
		if GameState.has_legend():
			_legend.text = "保留传世：%s" % WeaponData.display_name(GameState.get_legend_weapon())
		else:
			_legend.text = "保留传世：无"
	if _hint != null:
		_hint.text = "[E] 出发　　[Tab] 背包"

# ==================================================================
# 输入：E 出发
# ==================================================================
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if _bag_is_open() or _starting:
		return    # 背包开着时 E 归背包面板（使用道具），不出发
	if k.keycode == KEY_C:
		# 合并轮：挑战变体（设计书 §3.4）
		_show_challenge_picker()
		var vp2 := get_viewport()
		if vp2 != null:
			vp2.set_input_as_handled()
		return
	if k.keycode == KEY_E or k.keycode == KEY_ENTER:
		_depart()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()

func _bag_is_open() -> bool:
	return _bag != null and _bag.has_method("is_open") and bool(_bag.call("is_open"))

## 合并轮：挑战变体选择（设计书 §3.4）。
## 设计书要求「不是必玩内容」「不做强制」—— 所以这是**可选**面板，
## 按 C 打开，选完记住，下次出发生效。不选就是标准局。
func _show_challenge_picker() -> void:
	if _challenge_panel != null and is_instance_valid(_challenge_panel):
		return
	var path := "res://scenes/choice_panel.tscn"
	if not ResourceLoader.exists(path):
		return
	var ps := load(path) as PackedScene
	if ps == null:
		return
	var n := ps.instantiate()
	if n == null:
		return
	n.name = "ChallengePanel"
	# 必须挂 CanvasLayer：Control 直接挂 Node2D 下会被 Camera2D 变换到世界原点
	var layer := CanvasLayer.new()
	layer.name = "ChallengeLayer"
	layer.layer = 7
	add_child(layer)
	layer.add_child(n)
	_challenge_panel = n
	# 选择面板硬上限 4 项，8 个变体要分页
	var page := int(n.get_meta("page", 0)) if n.has_meta("page") else 0
	var opts: Array = Challenge.unlocked_options(GameState, page)
	if opts.is_empty():
		page = 0
		opts = Challenge.unlocked_options(GameState, 0)
		n.set_meta("page", 0)
	var total := Challenge.page_count(GameState)
	if total > 1 and opts.size() >= 4:
		opts = opts.slice(0, 3)
		opts.append({
			"id": "__more__",
			"name": "更多",
			"text": "更多　—　看下一页（%d/%d）" % [page + 1, total],
		})
	var payload := {
		"title": "挑战变体",
		"lines": ["可选。不选就是标准局。", "选完按 [E] 出发时生效。"],
		"choices": opts,
	}
	if n.has_signal("chosen"):
		n.connect("chosen", _on_challenge_chosen, CONNECT_ONE_SHOT)
	n.call("ask", payload)

func _on_challenge_chosen(_index: int, choice: Dictionary) -> void:
	var cid := str(choice.get("id", "none"))
	if cid == "__more__":
		if _challenge_panel != null and is_instance_valid(_challenge_panel):
			var cur := int(_challenge_panel.get_meta("page", 0))
			var tot := Challenge.page_count(GameState)
			_challenge_panel.set_meta("page", (cur + 1) % tot)
			_challenge_panel.queue_free()
			_challenge_panel = null
			_show_challenge_picker()
		return
	GameState.challenge_id = cid if cid != "none" else ""

# ==================================================================
# 出发：拿到「当前遭遇」再进战斗（battle.gd 的 _load_level_config() 会消费它）
# ==================================================================
func _depart() -> void:
	_starting = true
	# 种子取时间微秒，保证每局路线不同（同 seed 同结果由 run_generator 自己保证）
	# 【关键】必须走 SceneRouter.start_run：它会把生成器挂到 current_run 并把路线写进
	# GameState —— 否则下一场战斗胜利后 advance_run() 看到 current_run==null，
	# 会直接把这一局判为“已结束”送回营地，18 段永远走不到第 2 段。
	var cfg: Dictionary = SceneRouter.start_run(int(Time.get_ticks_usec() % 2147483647))
	# 记录最远到达（死亡结算「走到了 X」与营地「最远到达」都读它）
	GameState.record_area_reached(str(cfg.get("area_id", "")), str(cfg.get("area_name", "")))
