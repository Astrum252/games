## 路线推进闭环验证（2026-12-15）：SceneRouter.start_run / advance_run / abandon_run 状态机
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_route_flow.gd
##
## 背景：营地出发若自己 new 一个 RunGenerator 而不挂到 SceneRouter.current_run，
## 第一场胜利后 advance_run() 会看到 current_run==null → 直接把整局判为结束回营地。
## 本脚本在真实 autoload 上走完整一局（SceneRouter._spy_scenes = true：只记录目标场景，不真切场景）。
extends SceneTree

var _errors: Array[String] = []
var _pass := 0
var _gs: Node = null
var _router: Node = null
var _saved: Dictionary = {}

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
		"run_data": (_gs.get("current_run_data") as Dictionary).duplicate(true),
		"farthest_area_name": str(_gs.get("farthest_area_name")),
		"farthest_area_order": int(_gs.get("farthest_area_order")),
		"unlocked_areas": (_gs.get("unlocked_areas") as Array).duplicate(true),
		"current_area_name": str(_gs.get("current_area_name")),
		"journey_wins": int(_gs.get("journey_wins")),
	}
	_router.set("_spy_scenes", true)
	_router.set("_spy_dispatched", [])

	# ---------- 1. 从营地出发 ----------
	print("\n[1] 营地出发：SceneRouter.start_run")
	var cfg: Dictionary = _router.call("start_run", 20261215)
	_check(not cfg.is_empty(), "start_run 返回首个遭遇")
	_check(_router.get("current_run") != null, "current_run 已挂上生成器（不是局部变量）")
	var dispatched: Array = _router.get("_spy_dispatched")
	_check(dispatched.size() >= 1 and str(dispatched[-1]).ends_with("battle.tscn"), "已请求切到 battle（%s）" % str(dispatched))
	var rd: Dictionary = _gs.call("get_run_data")
	var areas: Array = rd.get("areas", [])
	_check(areas.size() == 6, "整局路线有 6 个地点（%d）" % areas.size())
	var pos0: Dictionary = _gs.call("get_run_position")
	_check(int(pos0.get("area", -1)) == 0 and int(pos0.get("segment", -1)) == 0, "起点 (area=0, seg=0)")
	_check(_gs.has_meta("current_encounter"), "首个遭遇已写入 meta 供 battle 消费")

	# ---------- 2. 走完全部 18 段 ----------
	print("\n[2] 走完全部 18 段：每段消费遭遇 + advance_run")
	var total := 0
	var combat := 0
	var pickup := 0
	var area_names: Array = []
	while total < 40:
		var meta = _gs.get_meta("current_encounter") if _gs.has_meta("current_encounter") else {}
		if typeof(meta) != TYPE_DICTIONARY or (meta as Dictionary).is_empty():
			_errors.append("第 %d 段没有 current_encounter" % (total + 1))
			break
		var e: Dictionary = meta
		var aid := str(e.get("area_id", "?"))
		if area_names.is_empty() or area_names[-1] != aid:
			area_names.append(aid)
		if str(e.get("segment_type", "combat")) == "combat":
			combat += 1
		else:
			pickup += 1
		total += 1
		_gs.remove_meta("current_encounter")   # 模拟 battle 消费掉当前遭遇
		_router.call("advance_run")
		if _router.get("current_run") == null:
			break
	print("  总片段 %d（战斗 %d / 拾取 %d），地点序列：%s" % [total, combat, pickup, " → ".join(area_names)])
	_check(total == 18, "一局共走了 18 段（实际 %d）" % total)
	_check(area_names.size() == 6, "经过 6 个地点（实际 %d）" % area_names.size())
	_check(combat > 0 and pickup > 0, "战斗段 %d / 拾取段 %d 混合" % [combat, pickup])
	_check(_router.get("current_run") == null, "走完最后一段后生成器被清空")
	dispatched = _router.get("_spy_dispatched")
	# 2026-12-16 起：走完全部 18 段先进「归家结局」画面，结局按 E 再回营地
	_check(dispatched.size() >= 1 and str(dispatched[-1]).ends_with("ending.tscn"), "整局结束进归家结局（%s）" % str(dispatched[-1]))
	_check((_gs.call("get_run_data") as Dictionary).is_empty(), "整局结束后路线数据清空")
	_check(int(_gs.get("journey_wins")) >= 1, "归家次数 +1（%d）" % int(_gs.get("journey_wins")))
	var summ: Dictionary = _gs.call("get_last_run_summary")
	_check(int(summ.get("segments", 0)) >= 18, "归家摘要记录了 18 段（%s）" % str(summ))

	# ---------- 3. abandon_run ----------
	print("\n[3] 死亡/中途退出：abandon_run 清掉残留")
	_router.call("start_run", 777)
	_check(_router.get("current_run") != null, "重开一局：生成器已挂上")
	_router.call("abandon_run")
	_check(_router.get("current_run") == null, "abandon_run 后 current_run = null")
	_check(not _gs.has_meta("current_encounter"), "残留遭遇已清除")
	_check((_gs.call("get_run_data") as Dictionary).is_empty(), "路线数据已清除")

	# ---------- 4. camp._depart 真的走 start_run ----------
	print("\n[4] camp._depart 走 SceneRouter.start_run")
	var src := FileAccess.get_file_as_string("res://scripts/camp.gd")
	_check(src.find("SceneRouter.start_run") >= 0, "camp.gd 的 _depart 调用了 SceneRouter.start_run（不再自己 new RunGenerator）")

	_restore()
	_finish()

func _restore() -> void:
	_router.set("_spy_scenes", false)
	_router.set("_spy_dispatched", [])
	_router.set("current_run", null)
	_gs.remove_meta("current_encounter")
	_gs.set("current_run_data", _saved["run_data"])
	_gs.set("farthest_area_name", str(_saved["farthest_area_name"]))
	_gs.set("farthest_area_order", int(_saved["farthest_area_order"]))
	var ua: Array = _gs.get("unlocked_areas")
	ua.clear()
	for a in (_saved["unlocked_areas"] as Array):
		ua.append(a)
	_gs.set("current_area_name", str(_saved["current_area_name"]))
	_gs.set("journey_wins", int(_saved["journey_wins"]))
	_gs.set("last_run_summary", {})

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 路线推进闭环全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
