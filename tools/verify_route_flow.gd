## 自由探索闭环验证（骨架改造后重写，2026-12-20）
## 用法：Godot --headless --path <项目> --script res://tools/verify_route_flow.gd
##
## 【本文件的历史】
## 原来这份测试验的是「整局路线」：start_run 生成 6 地点 × 3 段 = 18 段，
## 一路 advance_run 走完，最后进归家结局。
##
## 设计书 §1.5 要求「自由进出、没有『局』的概念」，所以那套结构已被
## 自由探索取代（见 world_state.gd / scene_router.enter_area）。
## 本文件随之改写：不再验"一条路线走完"，而是验"玩家能自由进出地点"。
extends SceneTree

var _router: Node = null
var _gs: Node = null
var _pass := 0
var _fail := 0
var _fails: Array[String] = []

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_fail += 1
		_fails.append(msg)
		print("  X    " + msg)

func _initialize() -> void:
	print("=== 自由探索闭环验证 ===")
	_router = root.get_node_or_null("SceneRouter")
	_gs = root.get_node_or_null("GameState")
	if _router == null or _gs == null:
		print("X  缺少 SceneRouter / GameState autoload")
		quit(1)
		return

	# ---- [1] 玩家能选地点进入 ----
	print("\n[1] 据点选地点 → enter_area")
	# 清空世界状态，从干净开始
	_gs.call("set_world_state", {})
	_router.set("world", null)
	_router.set("_spy_scenes", true)
	(_router.get("_spy_dispatched") as Array).clear()

	var places: Array = _router.call("list_places")
	_check(places.size() == 6, "据点列出 6 个地点（%d）" % places.size())
	_check(not places.is_empty(), "地点列表非空")

	# 关键：能直接进第 5 个地点（旧结构必须走完前 4 个）
	_router.call("enter_area", "farside")
	var dispatched: Array = _router.get("_spy_dispatched")
	_check(dispatched.size() >= 1 and str(dispatched[-1]).ends_with("battle.tscn"),
		"已请求切到 battle（%s）" % str(dispatched))
	_check(_gs.has_meta("current_encounter"), "遭遇已写入 meta 供 battle 消费")
	_check(str(_gs.get("current_area_id")) == "farside", "current_area_id 记录为 farside")
	var enc: Dictionary = _gs.get_meta("current_encounter")
	_check(str(enc.get("area_id", "")) == "farside", "遭遇的 area_id 正确")
	_check(not str(enc.get("segment_type", "")).is_empty(), "遭遇带 segment_type")

	# ---- [2] 完成一趟 → 状态变化 ----
	print("\n[2] 完成一趟 → finish_area 结算世界状态")
	_router.call("finish_area", "farside", "cleared")
	var w = _router.get("world")
	var info: Dictionary = w.call("place_info", "farside") if w != null else {}
	_check(str(info.get("state", "")) == "cleared", "清剿后状态 = cleared（%s）" % str(info.get("state", "")))
	_check(not _gs.has_meta("current_encounter"), "遭遇 meta 已清理")
	var dispatched2: Array = _router.get("_spy_dispatched")
	_check(str(dispatched2[-1]).ends_with("camp.tscn"), "完成一趟回据点（%s）" % str(dispatched2[-1]))

	# ---- [3] 反复进出同一地点 ----
	print("\n[3] 同一地点可反复进入")
	_router.call("enter_area", "farside")
	var enc2: Dictionary = _gs.get_meta("current_encounter")
	_check(str(enc2.get("area_state", "")) == "cleared", "二次进入时状态仍是 cleared（持久）")
	_check(str(enc2.get("segment_type", "")) == "pickup", "已清剿地点再来只有拾取")
	_router.call("finish_area", "farside", "cleared")

	# ---- [4] 错过的代价 ----
	print("\n[4] 没去的地点会恶化（设计书 §2.2.2）")
	# 连走几趟都不去 suburb
	for i in 4:
		_router.call("enter_area", "home")
		_router.call("finish_area", "home", "cleared")
	var w2 = _router.get("world")
	var suburb: Dictionary = w2.call("place_info", "suburb")
	var st := str(suburb.get("state", ""))
	_check(st in ["worsened", "ruined"], "持续不去的 suburb 已恶化（%s）" % st)
	_check(int(suburb.get("neglect", 0)) > 0, "neglect 累积（%d）" % int(suburb.get("neglect", 0)))

	# 清剿过的地方不恶化
	var far: Dictionary = w2.call("place_info", "farside")
	_check(str(far.get("state", "")) == "cleared", "清剿过的 farside 不恶化（%s）" % str(far.get("state", "")))

	# ---- [5] 世界持续推进（没有"局"）----
	print("\n[5] 世界持续推进，不是每局清零")
	var w3 = _router.get("world")
	var step1: int = int(w3.get("world_step"))
	_router.call("enter_area", "oldtown")
	_router.call("finish_area", "oldtown", "left")
	var step2: int = int(w3.get("world_step"))
	_check(step2 == step1 + 1, "world_step 持续累加（%d → %d）" % [step1, step2])

	# 世界状态进了 GameState（跨读档持久）
	var ws: Dictionary = _gs.call("get_world_state")
	_check(not ws.is_empty(), "世界状态已写入 GameState")
	_check(int(ws.get("world_step", -1)) == step2, "GameState 里的 world_step 同步")

	# ---- [6] 兼容接口不崩 ----
	print("\n[6] 旧接口兼容（不崩即可）")
	_router.call("abandon_run")
	_check(true, "abandon_run 可调用")

	# ---- [7] 营地入口检查 ----
	print("\n[7] 营地代码走新入口")
	var fa := FileAccess.open("res://scripts/camp.gd", FileAccess.READ)
	if fa != null:
		var src := fa.get_as_text()
		fa.close()
		_check(src.find("SceneRouter.enter_area") >= 0,
			"camp.gd 用 SceneRouter.enter_area（自由探索入口）")
		_check(src.find("list_places") >= 0, "camp.gd 列出地点供玩家自选")
		_check(src.find("RunGenerator.new()") < 0, "camp.gd 不再自己 new RunGenerator")
	else:
		_check(false, "读不到 camp.gd")

	# 收尾
	_router.set("_spy_scenes", false)
	print("")
	if _fail == 0:
		print("=== 自由探索闭环全部通过（%d 项）===" % _pass)
		quit(0)
	else:
		print("=== 有 %d 项失败 / %d 项通过 ===" % [_fail, _pass])
		for f in _fails:
			print("  - " + f)
		quit(1)
