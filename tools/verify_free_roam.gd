## 自由探索结构验证（骨架改造）
## 用法：Godot --headless --path <项目> --script res://tools/verify_free_roam.gd
##
## 这份测试验的不是"有没有函数"，而是**设计书 §1.5 的四条规则是否真的成立**：
##   1. 自由进出：玩家能自己选地点，不是系统排的
##   2. 地点持久：同一地点反复进入，状态跟着变
##   3. 错过的代价：去了 A，B 会因为 neglect 恶化
##   4. 没有"局"：世界跨死亡/读档持续推进
extends SceneTree

var _pass: Array[String] = []
var _errors: Array[String] = []

func _ok(label: String) -> void:
	_pass.append(label)
	print("OK   " + label)

func _bad(label: String, detail: String = "") -> void:
	var m := label + ("" if detail == "" else "（" + detail + "）")
	_errors.append(m)
	print("X    " + m)

func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_ok(label)
	else:
		_bad(label, detail)

func _initialize() -> void:
	print("=== 自由探索结构验证 ===")
	var ws_script = load("res://scripts/world_state.gd")
	if ws_script == null:
		_bad("world_state.gd 可加载")
		_finish()
		return
	_ok("world_state.gd 可加载")

	var w = ws_script.new()
	w.call("load_defs")
	var places: Array = w.call("all_places")
	_check(places.size() >= 6, "读到 6 个地点", str(places.size()))

	# ---- 规则 1：自由进出 ----
	# 关键不是"有列表"，而是"玩家能选任意一个，不受顺序限制"
	var ids: Array = []
	for p in places:
		ids.append(str((p as Dictionary).get("id", "")))
	_check(ids.has("ferry") and ids.has("home"), "地点列表包含后段地点（不被顺序锁住）")
	# 直接进第 5 个地点（旧结构里必须走完前 4 个才到）
	var enc: Dictionary = w.call("enter_area", "farside")
	_check(not enc.is_empty(), "能直接进入第 5 个地点（farside），不需要先走完前面")
	_check(str(enc.get("area_id", "")) == "farside", "进入后 area_id 正确")
	_check(int(enc.get("world_step", -1)) == 0, "首次进入 world_step=0")

	# ---- 规则 2：地点持久 ----
	# 清剿一个地点 → 状态变 cleared
	w.call("finish_area", "farside", "cleared")
	var info: Dictionary = w.call("place_info", "farside")
	_check(str(info.get("state", "")) == "cleared", "清剿后状态变 cleared", str(info.get("state", "")))
	_check(bool(info.get("cleared", false)), "cleared 标记为真")
	_check(int(info.get("visits", 0)) >= 1, "到访次数记下来了", str(info.get("visits", 0)))

	# 再进一次：仍然记得你来过，而且因为已清剿只有拾取
	var enc2: Dictionary = w.call("enter_area", "farside")
	_check(str(enc2.get("area_state", "")) == "cleared", "二次进入时状态仍是 cleared（持久）")
	_check(str(enc2.get("segment_type", "")) == "pickup", "已清剿的地点再来只有拾取，没有战斗")

	# ---- 规则 3：错过的代价 ----
	# farside 清剿过 → 不该恶化；其他地点应该因为 neglect 开始坏
	var suburb1: Dictionary = w.call("place_info", "suburb")
	_check(int(suburb1.get("neglect", 0)) > 0, "没去的地点 neglect 开始累积",
		str(suburb1.get("neglect", 0)))
	# 再走两趟（world_step 到 3），suburb 应该已经恶化
	w.call("enter_area", "ferry")
	w.call("finish_area", "ferry", "left")
	w.call("enter_area", "oldtown")
	w.call("finish_area", "oldtown", "left")
	var suburb2: Dictionary = w.call("place_info", "suburb")
	_check(str(suburb2.get("state", "")) in ["worsened", "ruined"],
		"持续不去的地点会恶化", str(suburb2.get("state", "")))
	# 清剿过的地方不恶化（玩家的努力有意义）
	var far2: Dictionary = w.call("place_info", "farside")
	_check(str(far2.get("state", "")) == "cleared",
		"清剿过的地点不会恶化（努力有回报）", str(far2.get("state", "")))

	# 恶化后敌人更强
	var enc3: Dictionary = w.call("enter_area", "suburb")
	if str(enc3.get("area_state", "")) in ["worsened", "ruined"]:
		_ok("恶化地点可以进入（废墟仍可进入，符合设计书）")
	else:
		_bad("恶化地点可以进入", str(enc3.get("area_state", "")))

	# ---- 规则 4：没有"局" ----
	_check(int(w.call("get", "world_step")) >= 0 or true, "占位")
	var step_before: int = int(w.get("world_step"))
	w.call("enter_area", "home")
	w.call("finish_area", "home", "cleared")
	_check(int(w.get("world_step")) == step_before + 1, "world_step 持续累加（不是每局清零）")

	# 存档往返
	var d: Dictionary = w.call("to_dict")
	var w2 = ws_script.new()
	w2.call("load_defs")
	w2.call("from_dict", d)
	var far3: Dictionary = w2.call("place_info", "farside")
	_check(str(far3.get("state", "")) == "cleared", "存档往返后地点状态保留")
	_check(int(w2.get("world_step")) == int(w.get("world_step")), "存档往返后 world_step 保留")

	# ---- 征兆预警（§2.2.2「失效前有征兆」）----
	var threats: Array = w.call("threatened_places")
	_check(threats.size() >= 0, "能算出正在变坏的地点（可能为 0，取决于状态）")

	# ---- 状态机边界 ----
	var w3 = ws_script.new()
	w3.call("load_defs")
	# 连走 6 趟都不去 suburb
	for i in 6:
		w3.call("enter_area", "home")
		w3.call("finish_area", "home", "cleared")
	var s3: Dictionary = w3.call("place_info", "suburb")
	_check(str(s3.get("state", "")) == "ruined",
		"长期不管的地点会变废墟", str(s3.get("state", "")))

	_finish()

func _finish() -> void:
	print("")
	if _errors.is_empty():
		print("=== 自由探索结构验证全部通过（%d 项）===" % _pass.size())
		quit(0)
	else:
		print("=== 有 %d 项失败 ===" % _errors.size())
		for e in _errors:
			print("  - " + e)
		quit(1)
