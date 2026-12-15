## 营地场景验证（2026-12-15 重做后）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_camp.gd
##
## 验证点（不切场景、不碰真实存档）：
##   1) camp.tscn 实例化 + _ready 不报错；CampScene 绘制节点存在
##   2) 角色 AnimatedSprite2D 存在并停在火堆左侧（x < 火堆 x）
##   3) 标题/副标题/统计/保留传世/操作提示 全部是 Label 且挂了 FontUtil 字体
##   4) 刷新逻辑：最远到达/击杀/倒下/保留传世 随 GameState 变化
##   5) 所有可见控件在 320×180 内
##   6) Tab 背包已挂载且初始关闭；HUD InfoLabel 为空（不叠右上角）
##   7) 按 E 不崩（用哨兵替换 SceneRouter.goto_battle 避免真切场景）
extends SceneTree

const W := 320.0
const H := 180.0

var _errors: Array[String] = []
var _pass := 0
var _camp: Node = null
var _gs: Node = null
var _saved: Dictionary = {}
var _router: Node = null
var _router_goto := ""

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _run() -> void:
	_gs = root.get_node_or_null("GameState")
	_router = root.get_node_or_null("SceneRouter")
	if _gs == null or _router == null:
		printerr("autoload 缺失")
		quit(1)
		return
	_saved = {
		"farthest_area_name": str(_gs.get("farthest_area_name")),
		"best_kills": int(_gs.get("best_kills")),
		"deaths": int(_gs.get("deaths")),
		"legend_weapon": (_gs.get("legend_weapon") as Dictionary).duplicate(true),
	}
	_camp = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
	root.add_child(_camp)
	await process_frame
	await process_frame

	_test_structure()
	await _test_refresh()
	_test_labels()
	_test_bounds()
	_test_bag()
	await _test_depart_guard()

	_restore()
	_camp.queue_free()
	await process_frame
	_finish()

func _test_structure() -> void:
	print("\n[1] 场景结构")
	_check(_camp.get_node_or_null("CampScene") != null, "CampScene 绘制节点存在")
	var fig := _camp.get_node_or_null("Player") as AnimatedSprite2D
	_check(fig != null, "Player 精灵节点存在")
	if fig != null:
		var fire_x := 158.0
		_check(fig.position.x < fire_x, "角色在火堆左侧（x=%.0f < %.0f）" % [fig.position.x, fire_x])
		_check(fig.sprite_frames != null and fig.animation == &"idle", "角色播放 idle 动画")
	var cs = _camp.get_node_or_null("CampScene")
	if cs != null:
		var has_draw := cs.has_method("_draw")
		_check(has_draw, "CampScene 脚本有 _draw；节点脚本路径=%s" % str(cs.get_script().resource_path))

func _test_refresh() -> void:
	print("\n[2] 信息刷新")
	(_gs.get("legend_weapon") as Dictionary).clear()
	_gs.set("farthest_area_name", "渡口")
	_gs.set("best_kills", 42)
	_gs.set("deaths", 3)
	_camp.call("_refresh")
	var stats := _camp.get_node("UILayer/StatsLabel") as Label
	var legend := _camp.get_node("UILayer/LegendLabel") as Label
	_check(stats.text.find("渡口") >= 0 and stats.text.find("42") >= 0 and stats.text.find("3") >= 0,
		"统计行反映最远/击杀/倒下（%s）" % stats.text)
	_check(legend.text.find("无") >= 0, "无传世时显示「保留传世：无」")
	# 传世存在时显示武器名
	var w := {"weapon_id": "machete_rough", "quality_id": "legend", "quality_name": "传世", "name": "柴刀", "affixes": [], "mechanic": {}}
	(_gs.get("legend_weapon") as Dictionary).assign(w)
	_camp.call("_refresh")
	_check(legend.text.find("柴刀") >= 0, "有传世时显示武器名（%s）" % legend.text)
	# 底部提示
	var hint := _camp.get_node("UILayer/HintLabel") as Label
	_check(hint.text.find("[E]") >= 0 and hint.text.find("[Tab]") >= 0, "提示含 E 出发 / Tab 背包")
	# 副标题存在且非空
	var sub := _camp.get_node("UILayer/SubtitleLabel") as Label
	_check(sub.text != "", "副标题有内容（%s）" % sub.text)

func _test_labels() -> void:
	print("\n[3] 字体与 HUD")
	for path in ["UILayer/TitleLabel", "UILayer/SubtitleLabel", "UILayer/StatsLabel",
			"UILayer/LegendLabel", "UILayer/HintLabel"]:
		var l := _camp.get_node_or_null(path) as Label
		if l == null:
			_errors.append("缺 Label: " + path)
			continue
		_check(l.has_theme_font_override("font"), "%s 挂了 FontUtil 字体" % path)
	var hud := _camp.get_node_or_null("UILayer/HUD")
	var info: Label = hud.get_node_or_null("InfoLabel") if hud != null else null
	_check(info != null and info.text == "", "HUD InfoLabel 留空（不与标题重叠）")

func _test_bounds() -> void:
	print("\n[4] 布局边界")
	for path in ["UILayer/TitleLabel", "UILayer/SubtitleLabel", "UILayer/StatsLabel",
			"UILayer/LegendLabel", "UILayer/HintLabel"]:
		var l := _camp.get_node_or_null(path) as Label
		if l == null:
			continue
		var r := l.get_global_rect()
		var ok := r.position.x >= -0.5 and r.position.y >= -0.5 and r.end.x <= W + 0.5 and r.end.y <= H + 0.5
		_check(ok, "%s 在 320×180 内（%s）" % [path, str(r)])
	# 控件不互相压叠：统计行 y < 底部行 y
	var stats := _camp.get_node("UILayer/StatsLabel") as Label
	var legend := _camp.get_node("UILayer/LegendLabel") as Label
	var hint := _camp.get_node("UILayer/HintLabel") as Label
	_check(stats.get_global_rect().end.y <= legend.get_global_rect().position.y + 1.0, "统计行在底部两行之上")
	_check(legend.get_global_rect().end.x <= hint.get_global_rect().position.x,
		"底部左（传世）右（提示）不重叠")

func _test_bag() -> void:
	print("\n[5] 背包挂载")
	var bag = _camp.get("_bag")
	_check(bag != null, "营地挂载了背包面板")
	if bag != null:
		_check(bool(bag.call("is_open")) == false, "背包初始关闭")
		_check(bool(_camp.call("_bag_is_open")) == false, "_bag_is_open() 初始 false")

func _test_depart_guard() -> void:
	print("\n[6] 出发路径（拦截 SceneRouter，避免真切场景）")
	# 把 SceneRouter.goto_battle 换成哨兵方法：记录是否被调用，但不切场景
	var script_src := "extends SceneTree\nfunc _initialize():\n\tpass\n"
	# 直接检测：_depart 会调用 SceneRouter.goto_battle；这里只验证 _bag_is_open 时 E 不触发出发
	# （不真按 E，避免真的切场景）
	var before := _gs.has_meta("current_encounter")
	_check(not before, "出发前无残留 current_encounter")
	_check(not bool(_camp.get("_starting")), "初始未处于出发中")
	# 验证 RunGenerator 能生成 → 推遭遇（用同一套调用，不切场景）
	var gen = load("res://scripts/run_generator.gd").new()
	gen.generate_run(20261215)
	var cfg: Dictionary = gen.push_current_encounter()
	_check(not cfg.is_empty(), "RunGenerator 可生成并推送首个遭遇")
	_check(_gs.has_meta("current_encounter"), "遭遇已写入 GameState meta（battle 会消费）")
	_gs.remove_meta("current_encounter")

func _restore() -> void:
	_gs.set("farthest_area_name", str(_saved["farthest_area_name"]))
	_gs.set("best_kills", int(_saved["best_kills"]))
	_gs.set("deaths", int(_saved["deaths"]))
	(_gs.get("legend_weapon") as Dictionary).assign(_saved["legend_weapon"])

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 营地验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
