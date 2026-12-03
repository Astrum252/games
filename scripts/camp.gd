## 营地（M1-D · M1最小规格 §5「M1 不做完整营地」→ 只做极简一屏）
##
## 显示（任务要求 4）：
##   · 最远到达（GameState.farthest_area_name，§5.7「营地会记录这次走得多远」）
##   · 保留的传世武器（§5.5 死亡后只留一把传世，这里给玩家确认）
##   · [E] 出发 → 生成新一局路线（run_generator）→ 推当前遭遇 → 进战斗
##   · [Tab] 背包（UI 规格 §3.2「按 Tab / I 键，或在空隙/营地中」）
##
## 流程说明（M1 只有一条闭环）：死亡 → 死亡结算面板 → [E] → 营地 → [E] 出发 → 新一局。
## 因此营地每次出发都开一条新路线（死亡 = 一局结束，不续用上一局的片段进度）。
##
## 不碰 A/C 线的 run_generator.gd / area.gd / segment.gd：只调用它们的公开接口。
extends Node2D

const FontUtil := preload("res://scripts/font_util.gd")
const RunGenerator := preload("res://scripts/run_generator.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const BAG_SCENE := preload("res://scenes/bag_panel.tscn")

# ---- 字号（UI 规格 §七：大标题 64 / 正文 44 / 小字 40）----
const FONT_TITLE := 64
const FONT_BODY := 44
const FONT_SMALL := 40

# ---- 成员（全部集中在此，函数中途不新增成员变量）----
var _title: Label = null
var _farthest: Label = null
var _legend: Label = null
var _record: Label = null
var _hint: Label = null
var _font: Font = null
var _bag: Control = null

func _ready() -> void:
	add_to_group("camp")
	_font = FontUtil.get_font()
	_collect_nodes()
	_apply_fonts()
	_mount_bag()
	_refresh()
	if not GameState.state_changed.is_connected(_refresh):
		GameState.state_changed.connect(_refresh)
	var hud := get_node_or_null("UILayer/HUD")
	if hud != null and hud.has_method("set_info"):
		hud.call("set_info", "营地 — [E] 出发，[Tab] 查看背包")

func _collect_nodes() -> void:
	_title = get_node_or_null("UILayer/Panel/VBox/TitleLabel") as Label
	_farthest = get_node_or_null("UILayer/Panel/VBox/FarthestLabel") as Label
	_legend = get_node_or_null("UILayer/Panel/VBox/LegendLabel") as Label
	_record = get_node_or_null("UILayer/Panel/VBox/RecordLabel") as Label
	_hint = get_node_or_null("UILayer/Panel/VBox/HintLabel") as Label

## 中文字体统一走 FontUtil（UI 规格 §七：禁止 ThemeDB.fallback_font）
func _apply_fonts() -> void:
	_style(_title, FONT_TITLE)
	_style(_farthest, FONT_BODY)
	_style(_legend, FONT_BODY)
	_style(_record, FONT_SMALL)
	_style(_hint, FONT_SMALL)

func _style(l: Label, size: int) -> void:
	if l == null:
		return
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)

## 营地也能看背包（同一份 GameState.inventory，与战斗里 Tab 看到的是同一个背包）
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

# ==================================================================
# 显示
# ==================================================================
func _refresh() -> void:
	if _title != null:
		_title.text = "营地"
	if _farthest != null:
		var area := GameState.farthest_area_name
		_farthest.text = "最远到达：%s" % (area if area != "" else "还没出发")
	if _legend != null:
		if GameState.has_legend():
			_legend.text = "保留传世：%s" % WeaponData.display_name(GameState.get_legend_weapon())
		else:
			_legend.text = "保留传世：无"
	if _record != null:
		_record.text = "最高击杀：%d · 倒下 %d 次" % [GameState.best_kills, GameState.deaths]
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
	if _bag_is_open():
		return    # 背包开着时 E 归背包面板（使用道具），不出发
	if k.keycode == KEY_E or k.keycode == KEY_ENTER:
		_depart()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()

func _bag_is_open() -> bool:
	return _bag != null and _bag.has_method("is_open") and bool(_bag.call("is_open"))

# ==================================================================
# 出发：拿到「当前遭遇」再进战斗（battle.gd 的 _load_level_config() 会消费它）
# ==================================================================
func _depart() -> void:
	var run := RunGenerator.new()
	# 种子取时间微秒，保证每局路线不同（同 seed 同结果由 run_generator 自己保证）
	run.generate_run(int(Time.get_ticks_usec() % 2147483647))
	var cfg: Dictionary = run.push_current_encounter()
	# 记录最远到达（死亡结算「走到了 X」与营地「最远到达」都读它）
	GameState.record_area_reached(str(cfg.get("area_id", "")), str(cfg.get("area_name", "")))
	SceneRouter.goto_battle()
