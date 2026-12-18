## 战斗暂停与设置菜单（美术第五轮）
##
## 为什么需要它：原来 battle.gd 里完全没有 ESC 处理，打起来既不能暂停，
## 也不能调音量、看操作说明或中途放弃——玩家只能硬打到死。
##
## 设计取舍：
##   · 暂停用 get_tree().paused，而不是自己停 _process：这样敌人、子弹、计时器
##     全部原地冻结，不会出现「暂停时敌人还在飘」的漏帧。
##   · 本节点 process_mode = ALWAYS（场景里已设），暂停时仍能接收输入。
##   · 用 _unhandled_input 而不是 _input：背包 / 路线图已经用 _input 抢走 ESC，
##     它们打开时这里收不到，不会出现两个面板互相打架。
##   · 音效是程序化生成的（Sfx autoload），BGM 走 Bgm autoload，音量统一由这里调。
##     设置写进 user://settings.cfg，跨启动保留。
##   · 第六轮：不再只挂在战斗里。据点/营地也会挂一份，但菜单项随场景变化：
##     战斗里才有「重新开局 / 放弃本局」，据点里换成「回主菜单 / 退出游戏」。
##     由 mount_for() 传入上下文（"battle" / "town" / "camp"）决定显示哪些项。
extends Control

const FontUtil := preload("res://scripts/font_util.gd")

const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "audio"
const KEY_MASTER := "master_percent"

## 默认音量百分比（70% 对应 Sfx 的 0dB 附近，够响又不炸）
const DEFAULT_VOLUME := 70.0

## 菜单项顺序：id 只用于逻辑判断，文案在 _refresh_rows 里统一刷新
## 战斗：继续 / 重新开局 / 放弃回据点 / 操作说明
const ITEMS_BATTLE := ["continue", "restart", "town", "help"]
## 据点、营地：继续 / 回主菜单 / 操作说明 / 退出游戏（那里没有"本局"可放弃）
const ITEMS_PEACE := ["continue", "menu", "help", "quit"]

const COL_TITLE := Color(1.0, 0.86, 0.45, 1.0)
const COL_SUB := Color(0.62, 0.66, 0.74, 0.95)
const COL_ITEM := Color(0.82, 0.85, 0.9, 0.95)
const COL_ITEM_SEL := Color(0.4, 0.988, 0.945, 1.0)
const COL_HINT := Color(0.4, 0.988, 0.945, 0.92)
const COL_VOL := Color(0.82, 0.85, 0.9, 0.95)

const FONT_TITLE := 12
const FONT_BODY := 8
const FONT_SMALL := 6

const HELP_TEXT := "移动  方向键\n攻击  J / 鼠标左键（长按蓄力）\n格挡  K（窗口内完美格挡反伤）\n闪避  L（消耗体力，有无敌帧）\n技能  U    处决  O\n交互  E    背包  Tab\n路线图 M    暂停  Esc\n\n目标由每段遭遇决定：击杀、撑时间或击破精英。"

var _card: Panel = null
var _title: Label = null
var _subtitle: Label = null
var _hint: Label = null
var _help_box: Panel = null
var _help_label: Label = null
var _slider: HSlider = null
var _vol_label: Label = null
var _rows: Array[Label] = []

## 场景上下文："battle" / "town" / "camp"，决定菜单项与文案
var context := "battle"
var _sel := 0
var _open := false
var _help := false
var _volume := DEFAULT_VOLUME
var _font: Font = null

## 战斗结束后（胜利/死亡结算）不再允许暂停，避免暂停菜单压住结算面板。
## 由 battle.gd 在 _finish / 死亡时置 false。
var enabled := true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_font = FontUtil.get_font()
	_collect()
	_style()
	_apply_fonts()
	_apply_context_texts()
	_load_settings()
	_apply_volume()
	_refresh_rows()

func _collect() -> void:
	_card = get_node_or_null("Card") as Panel
	_title = get_node_or_null("Card/VBox/TitleLabel") as Label
	_subtitle = get_node_or_null("Card/VBox/SubTitle") as Label
	_hint = get_node_or_null("Card/VBox/HintLabel") as Label
	_help_box = get_node_or_null("HelpBox") as Panel
	_help_label = get_node_or_null("HelpBox/HelpLabel") as Label
	_slider = get_node_or_null("Card/VBox/VolBox/VolRow/VolSlider") as HSlider
	_vol_label = get_node_or_null("Card/VBox/VolBox/VolRow/VolValue") as Label
	_rows.clear()
	for id in items():
		var name := _row_node_name(id)
		var l := get_node_or_null("Card/VBox/ItemsBox/%s" % name) as Label
		if l != null and not (l in _rows):
			_rows.append(l)

## 当前上下文下的菜单项 id 列表
func items() -> Array:
	return ITEMS_BATTLE if context == "battle" else ITEMS_PEACE

func _row_node_name(id: String) -> String:
	match id:
		"continue": return "BtnContinue"
		"restart": return "BtnRestart"
		"town": return "BtnTown"
		"menu": return "BtnRestart"     # 复用第 2 行节点（据点里它就是"回主菜单"）
		"quit": return "BtnTown"        # 复用第 3 行节点（据点里它就是"退出游戏"）
		_: return "BtnHelp"

func _style() -> void:
	if _title != null:
		_title.add_theme_color_override("font_color", COL_TITLE)
	if _subtitle != null:
		_subtitle.add_theme_color_override("font_color", COL_SUB)
	if _hint != null:
		_hint.add_theme_color_override("font_color", COL_HINT)
	if _help_label != null:
		_help_label.add_theme_color_override("font_color", COL_ITEM)
		_help_label.text = HELP_TEXT

func _apply_fonts() -> void:
	if _font == null:
		return
	if _title != null:
		_title.add_theme_font_override("font", _font)
		_title.add_theme_font_size_override("font_size", FONT_TITLE)
	if _subtitle != null:
		_subtitle.add_theme_font_override("font", _font)
		_subtitle.add_theme_font_size_override("font_size", FONT_SMALL)
	for l in _rows:
		l.add_theme_font_override("font", _font)
		l.add_theme_font_size_override("font_size", FONT_BODY)
	if _hint != null:
		_hint.add_theme_font_override("font", _font)
		_hint.add_theme_font_size_override("font_size", FONT_SMALL)
	if _help_label != null:
		_help_label.add_theme_font_override("font", _font)
		_help_label.add_theme_font_size_override("font_size", FONT_SMALL)
	for path in ["Card/VBox/VolBox/VolRow/VolLabel", "Card/VBox/VolBox/VolRow/VolValue"]:
		var l := get_node_or_null(path) as Label
		if l != null:
			l.add_theme_font_override("font", _font)
			l.add_theme_font_size_override("font_size", FONT_SMALL)
			l.add_theme_color_override("font_color", COL_VOL)

# ==================================================================
# 公开接口（battle.gd / 测试用）
# ==================================================================
func open() -> void:
	# enabled=false（战斗已结算 / 死亡面板显示中）时不允许打开，
	# 否则暂停菜单会盖住结算卡片。这条必须在 open() 里也拦一次：
	# _unhandled_input 里的拦截只挡按键，挡不住外部直接调 open()。
	if _open or not enabled:
		return
	_open = true
	_help = false
	_sel = 0
	visible = true
	if _help_box != null:
		_help_box.visible = false
	if _card != null:
		_card.visible = true
	get_tree().paused = true
	_refresh_rows()

func close() -> void:
	if not _open:
		return
	_open = false
	_help = false
	visible = false
	get_tree().paused = false

func toggle() -> void:
	if _open:
		close()
	else:
		open()

func is_open() -> bool:
	return _open

## 由挂载方设置上下文（"battle" / "town" / "camp"），决定菜单项
func set_context(ctx: String) -> void:
	if ctx == context:
		return
	context = ctx
	_sel = 0
	_collect()
	_apply_context_texts()
	_refresh_rows()

## 标题随场景变化：战斗里是「暂停 / 战局已冻结」，据点营地是「菜单 / 余烬暂熄」
## 否则在据点里显示"战局已冻结"会让玩家以为出了 bug（那里根本没有战局）。
func _apply_context_texts() -> void:
	if _title != null:
		_title.text = "暂 停" if context == "battle" else "菜 单"
	if _subtitle != null:
		_subtitle.text = "——  战局已冻结  ——" if context == "battle" else "——  余烬暂熄  ——"

func is_help_open() -> bool:
	return _help

## 当前选中项 id（"continue" / "restart" / "town" / "help"）
func selected_id() -> String:
	var it := items()
	return str(it[clampi(_sel, 0, it.size() - 1)])

## 菜单项文案：数字键提示写在前面，方便键盘玩家
func _refresh_rows() -> void:
	for i in _rows.size():
		var l := _rows[i]
		var on := (i == _sel) and not _help
		l.add_theme_color_override("font_color", COL_ITEM_SEL if on else COL_ITEM)
		var base := _label_for(i)
		l.text = ("> %s <" % base) if on else base
	_refresh_volume_label()

func _label_for(i: int) -> String:
	var it := items()
	match str(it[clampi(i, 0, it.size() - 1)]):
		"continue": return "继续战斗" if context == "battle" else "继续"
		"restart": return "重新开局（新路线）"
		"town": return "放弃本局，返回据点"
		"menu": return "回到主菜单"
		"quit": return "退出游戏"
		_: return "操作说明"

func _refresh_volume_label() -> void:
	if _vol_label != null:
		_vol_label.text = "%d%%" % int(round(_volume))

# ==================================================================
# 输入
# ==================================================================
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return

	if k.keycode == KEY_ESCAPE:
		if not enabled and not _open:
			return
		if _help:
			_close_help()
		elif _open:
			close()
		else:
			open()
		_consume()
		return

	if not _open:
		return

	if _help:
		# 说明面板里任意确认键返回
		if k.keycode in [KEY_E, KEY_ENTER, KEY_SPACE, KEY_BACKSPACE]:
			_close_help()
			_consume()
		return

	match k.keycode:
		KEY_UP, KEY_W:
			_sel = wrapi(_sel - 1, 0, items().size())
			_refresh_rows()
			_consume()
		KEY_DOWN, KEY_S:
			_sel = wrapi(_sel + 1, 0, items().size())
			_refresh_rows()
			_consume()
		KEY_LEFT, KEY_A:
			_set_volume(_volume - 5.0)
			_consume()
		KEY_RIGHT, KEY_D:
			_set_volume(_volume + 5.0)
			_consume()
		KEY_E, KEY_ENTER, KEY_SPACE:
			_activate(selected_id())
			_consume()

## 数字键直选（1-4），给不想按方向键的玩家
func _input(event: InputEvent) -> void:
	if not _open or _help:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var idx := -1
	match k.keycode:
		KEY_1: idx = 0
		KEY_2: idx = 1
		KEY_3: idx = 2
		KEY_4: idx = 3
	if idx >= 0 and idx < items().size():
		_sel = idx
		_refresh_rows()
		_activate(str(items()[idx]))
		_consume()

func _consume() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

func _activate(id: String) -> void:
	match id:
		"continue":
			close()
		"restart":
			# 重新生成整局路线（新种子），从第一个遭遇重新打
			_leave()
			SceneRouter.start_run(randi() % 100000)
		"town":
			_leave()
			GameState.end_run()
			SceneRouter.goto_town()
		"menu":
			# 据点/营地：回主菜单（进度已即时存档，不会丢）
			_leave()
			GameState.end_run()
			SceneRouter.goto_main()
		"quit":
			_leave()
			get_tree().quit()
		"help":
			_open_help()

func _open_help() -> void:
	_help = true
	if _card != null:
		_card.visible = false
	if _help_box != null:
		_help_box.visible = true
	_refresh_rows()

func _close_help() -> void:
	_help = false
	if _help_box != null:
		_help_box.visible = false
	if _card != null:
		_card.visible = true
	_refresh_rows()

## 离开前必须解除暂停，否则新场景一进去就是冻结的
func _leave() -> void:
	_open = false
	_help = false
	visible = false
	get_tree().paused = false

# ==================================================================
# 音量（写 user://settings.cfg，跨启动保留）
# ==================================================================
func _set_volume(v: float) -> void:
	_volume = clampf(v, 0.0, 100.0)
	if _slider != null and not is_equal_approx(_slider.value, _volume):
		_slider.set_value_no_signal(_volume)
	_apply_volume()
	_refresh_volume_label()
	_save_settings()

func _apply_volume() -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("set_volume"):
		# 百分比 → dB：100% = 0dB，0% = 静音下限；用线性换算更符合听感
		var db := -80.0
		if _volume > 0.5:
			db = linear_to_db(_volume / 100.0)
		sfx.set_volume(db)
	# 美术第六轮：BGM 与音效共用同一个音量滑块
	var bgm := get_node_or_null("/root/Bgm")
	if bgm != null and bgm.has_method("set_volume"):
		bgm.set_volume(_volume)

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		_volume = DEFAULT_VOLUME
	else:
		_volume = clampf(float(cfg.get_value(SECTION, KEY_MASTER, DEFAULT_VOLUME)), 0.0, 100.0)
	if _slider != null:
		_slider.set_value_no_signal(_volume)
		if not _slider.value_changed.is_connected(_on_slider_changed):
			_slider.value_changed.connect(_on_slider_changed)

func _on_slider_changed(v: float) -> void:
	_set_volume(v)

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)    # 保留其它键
	cfg.set_value(SECTION, KEY_MASTER, _volume)
	cfg.save(SETTINGS_PATH)
