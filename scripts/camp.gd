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

const Challenge := preload("res://scripts/challenge.gd")

const FontUtil := preload("res://scripts/font_util.gd")
const RunGenerator := preload("res://scripts/run_generator.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const BAG_SCENE := preload("res://scenes/bag_panel.tscn")
const PAUSE_MENU_SCENE := preload("res://scenes/pause_menu.tscn")
const ENDING_PANEL_SCRIPT := preload("res://scripts/ending_panel.gd")

# ---- 字号（阶段二 §2.4：320×180 视口下重定，火堆才是主角）----
# 行高必须 ≥ 字号 + 3，否则中文会被上下裁切（踩过：7 号字配 7px 行高，字被切）
const FONT_TITLE := 10
const FONT_STATS := 8
const FONT_SMALL := 8

# ---- 成员（全部集中在此，函数中途不新增成员变量）----
## 挑战变体选择面板（§3.4）
var _challenge_panel: Node = null
var _title: Label = null
var _stats: Label = null      # 合并：最远 + 击杀 + 倒下（R3）
var _legend: Label = null
var _hint: Label = null
var _font: Font = null
var _bag: Control = null
var _art: Node2D = null

func _ready() -> void:
	add_to_group("camp")
	_font = FontUtil.get_font()
	_collect_nodes()
	_apply_fonts()
	_mount_bag()
	_mount_art()
	_mount_pause_menu()       # 美术第六轮：营地也能 ESC 调音量 / 回主菜单 / 退出
	_maybe_show_ending()      # 美术第七轮：整条路线走完 → 弹结局
	Bgm.play("camp")   # 美术第六轮：按场景切 BGM
	_refresh()
	if not GameState.state_changed.is_connected(_refresh):
		GameState.state_changed.connect(_refresh)
	var hud := get_node_or_null("UILayer/HUD")
	if hud != null:
		# 营地本身已有底部文字区（含 [E] 出发 / [Tab] 背包），通用底条这里不再重复画提示与 chips，
		# 否则会与底部文字区叠字。只保留淡入淡出层。
		if hud.has_method("set_info"):
			hud.call("set_info", "")
		if hud.has_method("set_chips"):
			hud.call("set_chips", {})

func _collect_nodes() -> void:
	# R3：面板已移除，文字直接挂在 UILayer 下
	_title = get_node_or_null("UILayer/TitleLabel") as Label
	_stats = get_node_or_null("UILayer/StatsLabel") as Label
	_legend = get_node_or_null("UILayer/LegendLabel") as Label
	_hint = get_node_or_null("UILayer/HintLabel") as Label

## 中文字体统一走 FontUtil（UI 规格 §七：禁止 ThemeDB.fallback_font）
func _apply_fonts() -> void:
	_style(_title, FONT_TITLE)
	_style(_stats, FONT_STATS)
	_style(_legend, FONT_SMALL)
	_style(_hint, FONT_SMALL)

func _style(l: Label, size: int) -> void:
	if l == null:
		return
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)

## 营地也能看背包（同一份 GameState.inventory，与战斗里 Tab 看到的是同一个背包）
## 整条路线走完 → 弹结局面板（设计书 §1.7）。
## 用 GameState 的 meta 标记而不是信号，因为中间隔了一次场景切换
## （battle → camp），信号连不上，meta 是唯一可靠的跨场景传递方式。
func _maybe_show_ending() -> void:
	if not GameState.has_meta("run_completed"):
		return
	GameState.remove_meta("run_completed")
	var ep := ENDING_PANEL_SCRIPT.new()
	ep.name = "EndingPanel"
	var vs := Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 320)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 180)))
	(ep as Control).size = vs
	(ep as Control).position = Vector2.ZERO
	# 必须挂到 CanvasLayer：营地的标题/最远/保留传世都在 UILayer(CanvasLayer) 上，
	# 如果结局面板挂在营地节点下（Node2D 层），会画在 UILayer 底下，文字透上来叠字。
	var layer := CanvasLayer.new()
	layer.name = "EndingLayer"
	layer.layer = 7                       # 高于暂停菜单(5)与选择面板(6)
	layer.add_child(ep)
	add_child(layer)
	ep.call("show_ending", true)
	ep.connect("dismissed", Callable(self, "_on_ending_dismissed"))

func _on_ending_dismissed() -> void:
	# 结局看完 → 回主菜单（这一局结束了，不该把玩家丢回营地继续刷）
	SceneRouter.goto_main()

## 营地里的暂停/设置菜单（同样换成 回主菜单 / 退出游戏）
func _mount_pause_menu() -> void:
	var pm := PAUSE_MENU_SCENE.instantiate() as Control
	if pm == null:
		return
	pm.name = "PauseMenu"
	var layer := get_node_or_null("UILayer")
	if layer == null:
		add_child(pm)
	else:
		layer.add_child(pm)
	if pm.has_method("set_context"):
		pm.call("set_context", "camp")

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

## 美术升级：营地地景（冷色地面、帐篷、睡袋、行囊、倒木、萤火）。纯表现层。
func _mount_art() -> void:
	var wa_script = load("res://scripts/world_art.gd")
	if wa_script == null:
		return
	_art = wa_script.new()
	_art.name = "CampWorldArt"
	_art.set("mode", wa_script.Mode.CAMP)
	_art.set("area_id", "camp")
	# world_art 的营地绘景以原点为画面中心；营地场景没有相机，视口左上角=世界(0,0)。
	# 平移到 (160, 62)：让画面中心 x=160，且篝火(0,58)正好落在 backdrop 火光中心 (160,120.6)。
	_art.position = Vector2(160, 62)
	var decor := get_node_or_null("Decor")
	if decor != null:
		decor.add_child(_art)
	else:
		add_child(_art)

# ==================================================================
# 显示
# ==================================================================
func _refresh() -> void:
	if _title != null:
		_title.text = "营地"
	if _stats != null:
		# R3：统计合并成一行，避免 720 高度不够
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
	if _bag_is_open():
		return    # 背包开着时 E 归背包面板（使用道具），不出发
	if k.keycode == KEY_C:
		# 美术第十二轮：挑战变体（设计书 §3.4）
		_show_challenge_picker()
		return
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
## 美术第十二轮：挑战变体选择（设计书 §3.4）。
## 设计书要求「不是必玩内容」「不做强制」—— 所以这里是一个**可选**面板，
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
	# 选择面板硬上限 4 项，8 个变体要分页。第二页放一个"下一页"入口。
	var page := int(n.get_meta("page", 0)) if n.has_meta("page") else 0
	var opts: Array = Challenge.unlocked_options(GameState, page)
	if opts.is_empty():
		page = 0
		opts = Challenge.unlocked_options(GameState, 0)
		n.set_meta("page", 0)
	var total := Challenge.page_count(GameState)
	# 有下一页时，把最后一项换成"更多"（保证 4 项以内）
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
	# "更多"：翻页，不当作选择
	if cid == "__more__":
		if _challenge_panel != null and is_instance_valid(_challenge_panel):
			var cur := int(_challenge_panel.get_meta("page", 0))
			var total := Challenge.page_count(GameState)
			_challenge_panel.set_meta("page", (cur + 1) % total)
			_challenge_panel.queue_free()
			_challenge_panel = null
			_show_challenge_picker()
		return
	GameState.challenge_id = cid if cid != "none" else ""
	_show_challenge_notice("挑战：%s" % Challenge.display_name(cid))

## 底部提示（复用 HUD 的提示位；没有就走 print，不崩）
func _show_challenge_notice(text: String) -> void:
	var lbl := get_node_or_null("HUD/NoticeLabel")
	if lbl != null and lbl is Label:
		(lbl as Label).text = text
		(lbl as Label).visible = true
		var tw := create_tween()
		tw.tween_interval(1.6)
		tw.tween_callback(func(): (lbl as Label).visible = false)

func _depart() -> void:
	# 【第八轮修正】这里原本自己 new 了一个 RunGenerator，生成完就丢了：
	#   · 没写 GameState.set_run_data → 路线图/小地图只能拿单地点兜底数据，
	#     HUD 永远显示「全程 0/3」，按 M 只看得到一行一格
	#   · 没设 SceneRouter.current_run → battle 里 advance_run() 一调用
	#     就判定整局结束，打完第一段直接被送回营地
	# 正确的入口是 SceneRouter.start_run()：它负责生成、写 GameState、推首个遭遇。
	# 种子取时间微秒，保证每局路线不同（同 seed 同结果由 run_generator 保证）。
	SceneRouter.start_run(int(Time.get_ticks_usec() % 2147483647))
