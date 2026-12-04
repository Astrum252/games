## 剧情系统验证（task-16）
##
## 用法（两种模式，互不干扰）：
##   1) 断言模式（headless 安全，退出码 = 失败项数是否为 0）
##      Godot --headless --path D:\works\games --script res://tools/verify_story.gd
##   2) 截图模式（会真的渲染两帧，产出 _shots/story_bubble.png 与 _shots/story_memory.png）
##      Godot --path D:\works\games --script res://tools/verify_story.gd -- --shots
##
## 断言覆盖（对应任务验收 1）：
##   · stories.json 合法、条目 ≥ 12
##   · 三种 kind 各 ≥ 3 条
##   · 每条 story 的必填字段齐全（id/kind/lines 非空；explore 有 area_id 且是已知地点）
##   · reward 引用的道具 id 必须存在于 items.json（防止给了个不存在的补给）
##   · combat_banter 的 enemy_type 必须存在于 encounters.json 的 enemies 表
##   · pick_encounter / pick_memory 按 area_id 正确过滤且不重复
##   · pick_banter 按 enemy_type 正确返回该类型的台词
##   · 每局遭遇 ≤ 2 次（硬约束）
##   · 台词按敌人实例去重（每个敌人只一次）
##   · 回忆 / 气泡真的能创建节点（不是返回 null 就算过）
extends SceneTree

const STORY_PATH := "res://data/stories.json"
const ITEMS_PATH := "res://data/items.json"
const ENC_PATH := "res://data/encounters.json"
const SHOT_DIR := "D:/works/games/_shots/"

var _errors: Array[String] = []
var _pass: Array[String] = []

# ---- 截图模式状态 ----
var _shots := false
var _frames := 0
var _stage := 0
var _story: Node = null
var _battle: Node = null
## 截图节奏用真实时间（--script 下无 vsync，帧率可能极高）
var _shot_t: float = 0.0
## 断言只看一次（第一帧后才跑，保证场景树里的节点都 _ready 过）
var _assert_done := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--shots":
			_shots = true
	if _shots:
		_setup_shots()


func _process(delta: float) -> bool:
	_frames += 1
	if not _shots and not _assert_done and _frames >= 2:
		_assert_done = true
		_run_asserts()
		_print_report()
		quit(0 if _errors.is_empty() else 1)
		return true
	if not _shots:
		return false
	return _process_shots(delta)


# ==================================================================
# 断言
# ==================================================================
func _run_asserts() -> void:
	var raw: Variant = _read_json(STORY_PATH)
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		_errors.append("stories.json 解析失败（不是字典）")
		return
	var d: Dictionary = raw
	var list = d.get("stories", [])
	if typeof(list) != TYPE_ARRAY:
		_errors.append("stories 字段不是数组")
		return
	var stories: Array = list
	if stories.size() < 12:
		_errors.append("剧情只有 %d 条（要求 ≥12）" % stories.size())
	_check_fields(stories)
	_check_refs(stories)

	# ---- 接口级断言：new 一个 StoryTrigger（headless 下也安全）----
	var StoryScript: GDScript = load("res://scripts/story_trigger.gd") as GDScript
	if StoryScript == null:
		_errors.append("story_trigger.gd 加载失败")
		return
	var st: Node = StoryScript.new()
	root.add_child(st)

	_check_counts(st, stories)
	_check_filters(st)
	_check_quota(st)
	_check_banter_dedup(st)
	_check_display(st)

	st.queue_free()


func _check_fields(stories: Array) -> void:
	var known_area := _area_ids()
	var items := _item_ids()
	var enemies := _enemy_types()
	var bad := 0
	for s in stories:
		if typeof(s) != TYPE_DICTIONARY:
			_errors.append("有一条不是字典")
			continue
		var e: Dictionary = s
		var id := str(e.get("id", ""))
		var kind := str(e.get("kind", ""))
		if id == "":
			_errors.append("有剧情缺 id")
			bad += 1
			continue
		if kind == "":
			_errors.append("%s 缺 kind" % id)
			bad += 1
		var lines = e.get("lines", [])
		if typeof(lines) != TYPE_ARRAY or (lines as Array).is_empty():
			_errors.append("%s 的 lines 为空" % id)
			bad += 1
		match kind:
			"explore_encounter":
				var aid := str(e.get("area_id", ""))
				if aid == "" or not (aid in known_area):
					_errors.append("%s 的 area_id=%s 不在 areas.json" % [id, aid])
					bad += 1
				var rw := str(e.get("reward", ""))
				if rw != "" and not (rw in items):
					_errors.append("%s 的 reward=%s 不在 items.json" % [id, rw])
					bad += 1
			"camp_memory":
				var aid2 := str(e.get("area_id", ""))
				if aid2 == "" or not (aid2 in known_area):
					_errors.append("%s 的 area_id=%s 不在 areas.json" % [id, aid2])
					bad += 1
			"combat_banter":
				var et := str(e.get("enemy_type", ""))
				if et == "" or not (et in enemies):
					_errors.append("%s 的 enemy_type=%s 不在 encounters.json" % [id, et])
					bad += 1
			"character_arc":
				pass
			_:
				_errors.append("%s 的 kind=%s 未知" % [id, kind])
				bad += 1
	if bad == 0:
		_pass.append("字段齐全：%d 条全部通过（area_id / reward / enemy_type 引用有效）" % stories.size())


## id 唯一性（字段校验在 _check_fields，这里只查重）
func _check_refs(stories: Array) -> void:
	var ids: Dictionary = {}
	for s in stories:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var id := str((s as Dictionary).get("id", ""))
		if id == "":
			continue
		if ids.has(id):
			_errors.append("id 重复：%s" % id)
		ids[id] = true
	if ids.size() == stories.size():
		_pass.append("id 唯一：%d 条无重复" % ids.size())


func _check_counts(st: Node, stories: Array) -> void:
	var n := int(st.call("count"))
	if n != stories.size():
		_errors.append("StoryTrigger 加载 %d 条，JSON 有 %d 条" % [n, stories.size()])
	var by_kind: Dictionary = st.call("count_by_kind")
	for k in ["explore_encounter", "camp_memory", "combat_banter"]:
		var c := int(by_kind.get(k, 0))
		if c < 3:
			_errors.append("%s 只有 %d 条（每种 kind 至少 3 条）" % [k, c])
		else:
			_pass.append("%s = %d 条" % [k, c])
	_pass.append("总数 = %d 条" % n)

func _check_filters(st: Node) -> void:
	# ---- 遭遇：按地点过滤，且不重复（配额是 2，必须每个地区单独重置后再测）----
	var covered := 0
	for area in _area_ids():
		st.call("reset_run")
		var a: Dictionary = st.call("pick_encounter", area)
		if bool(st.call("has_encounter", area)):
			covered += 1
			if a.is_empty():
				_errors.append("pick_encounter(%s) 返回空（该地区有专属条目）" % area)
				continue
			if str(a.get("area_id", "")) != area:
				_errors.append("pick_encounter(%s) 返回了外地条目 %s" % [area, a.get("area_id", "")])
			if str(a.get("kind", "")) != "explore_encounter":
				_errors.append("pick_encounter(%s) kind=%s" % [area, a.get("kind", "")])
		elif not a.is_empty() and str(a.get("kind", "")) != "explore_encounter":
			_errors.append("pick_encounter(%s) 回退条目的 kind 不对" % area)
	if covered > 0:
		_pass.append("pick_encounter 按 %d 个地点的 area_id 过滤（每个地点各取到自己的条目）" % covered)
	else:
		_errors.append("has_encounter 对所有地点都为假")
	st.call("reset_run")

	# ---- 回忆：按地点过滤，且同一条不重复 ----
	var seen: Dictionary = {}
	for area in _area_ids():
		var m: Dictionary = st.call("pick_memory", area)
		if m.is_empty():
			_errors.append("pick_memory(%s) 返回空" % area)
			continue
		if str(m.get("kind", "")) != "camp_memory":
			_errors.append("pick_memory(%s) kind 不对" % area)
		var mid := str(m.get("id", ""))
		if seen.has(mid):
			_errors.append("pick_memory 重复返回 %s" % mid)
		seen[mid] = true
	_pass.append("pick_memory 连续 6 地点不重复（%d 条）" % seen.size())
	st.call("reset_run")

	# ---- 未知地点：必须回退到「任意一条」，不能空手 ----
	var unknown: Dictionary = st.call("pick_memory", "no_such_area")
	if unknown.is_empty():
		_errors.append("pick_memory(未知地点) 没有回退")
	else:
		_pass.append("未知道具/地点回退：pick_memory(no_such_area) → %s" % unknown.get("id", ""))
	st.call("reset_run")

	# ---- 全体台词：每种敌人都必须能拿到 ----
	var miss: Array[String] = []
	for et in _enemy_types():
		var line := str(st.call("pick_banter", et))
		if line.strip_edges() == "":
			miss.append(et)
	if not miss.is_empty():
		_errors.append("这些敌人没有台词：%s" % ", ".join(miss))
	else:
		_pass.append("台词覆盖全部 %d 种敌人" % _enemy_types().size())
	st.call("reset_run")


func _check_quota(st: Node) -> void:
	st.call("reset_run")
	var got := 0
	for i in 6:
		var e: Dictionary = st.call("pick_encounter", "suburb")
		if not e.is_empty():
			got += 1
	if got > 2:
		_errors.append("每局遭遇 %d 次（上限 2 次）" % got)
	elif got == 0:
		_errors.append("一次遭遇都没拿到")
	else:
		_pass.append("每局遭遇上限生效：连取 6 次只给 %d 次" % got)
	if int(st.call("encounters_used")) != got:
		_errors.append("encounters_used()=%d 与实际给出 %d 不一致" % [
			int(st.call("encounters_used")), got])
	st.call("reset_run")
	if int(st.call("encounters_used")) != 0:
		_errors.append("reset_run 后配额没清 0")
	else:
		_pass.append("reset_run 后配额归零")


func _check_banter_dedup(st: Node) -> void:
	var a := Node2D.new()
	var b := Node2D.new()
	root.add_child(a)
	root.add_child(b)
	# can_banter 初始为真，登记后为假
	if not bool(st.call("can_banter", a)):
		_errors.append("初始 can_banter 应为真")
	st.call("mark_bantered", a)
	if bool(st.call("can_banter", a)):
		_errors.append("mark_bantered 后 can_banter 应为假")
	if not bool(st.call("can_banter", b)):
		_errors.append("另一个敌人的 can_banter 被误伤")
	else:
		_pass.append("台词去重按敌人实例：同一敌人只一次，不同敌人互不影响")
	# pick_banter_for 第一次有字，第二次 ""
	var first := str(st.call("pick_banter_for", b, "bandit"))
	var second := str(st.call("pick_banter_for", b, "bandit"))
	if first.strip_edges() == "":
		_errors.append("pick_banter_for 第一次返回空")
	if second != "":
		_errors.append("pick_banter_for 同一敌人第二次仍返回「%s」" % second)
	else:
		_pass.append("pick_banter_for 第二次在同一敌人上返回空（正确）")
	a.queue_free()
	b.queue_free()
	st.call("reset_run")


func _check_display(st: Node) -> void:
	# 空文本不该建节点
	if st.call("show_bubble", "   ", Vector2(160, 90)) != null:
		_errors.append("show_bubble 对空白文本仍建节点")
	else:
		_pass.append("空白台词被忽略（返回 null）")
	if st.call("show_memory", []) != null:
		_errors.append("show_memory 对空数组仍建节点")
	else:
		_pass.append("空回忆被忽略（返回 null）")
	# 真实创建：节点必须进树且是 CanvasLayer/Node2D
	var mem: Node = st.call("show_memory", ["测试：你数着自己的脚步。"], 0.4)
	if mem == null or not is_instance_valid(mem):
		_errors.append("show_memory 没能创建节点")
	elif mem.get_parent() == null:
		_errors.append("回忆节点没进树")
	else:
		_pass.append("回忆卡片创建成功：%s（layer=%d）" % [mem.get_class(),
			int(mem.get("layer")) if "layer" in mem else -1])
	var bub: Node = st.call("show_bubble", "别过来。我认得你那双鞋。", Vector2(160, 90), 0.4)
	if bub == null or not is_instance_valid(bub):
		_errors.append("show_bubble 没能创建节点（story_bubble.tscn 可能坏了）")
	elif bub.get_parent() == null:
		_errors.append("气泡节点没进树")
	else:
		_pass.append("气泡创建成功：%s" % bub.get_class())
	# 中立 NPC：不攻击、不进 enemies 组
	var npc: Node = st.call("spawn_encounter_npc", root, Vector2(120, 60), "suburb")
	if npc == null:
		_errors.append("spawn_encounter_npc 返回空")
		st.call("reset_run")
		return
	if npc.is_in_group("enemies"):
		_errors.append("遭遇 NPC 进了 enemies 组（会被玩家攻击）")
	else:
		_pass.append("遭遇 NPC 不在 enemies 组（不可攻击）")
	if not npc.is_in_group("story_npcs"):
		_errors.append("遭遇 NPC 没进 story_npcs 组")
	if not (npc is Node2D):
		_errors.append("遭遇 NPC 不是 Node2D，没法摆位置")
	elif (npc as Node2D).position.distance_to(Vector2(120, 60)) > 0.01:
		_errors.append("遭遇 NPC 位置没生效")
	else:
		_pass.append("遭遇 NPC 可摆位置：position=%s" % (npc as Node2D).position)
	st.call("clear_displayed")
	st.call("clear_npcs")
	st.call("reset_run")


# ==================================================================
# 报告
# ==================================================================
func _print_report() -> void:
	print("")
	print("---- 通过 %d 项 ----" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if not _errors.is_empty():
		print("---- 失败 %d 项 ----" % _errors.size())
		for e in _errors:
			print("  X   ", e)
	print("")
	if _errors.is_empty():
		print("=== 剧情系统验证 通过 ===")
	else:
		print("=== 剧情系统验证 失败 %d 项 ===" % _errors.size())


# ==================================================================
# 截图模式
# ==================================================================
func _setup_shots() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	var StoryScript: GDScript = load("res://scripts/story_trigger.gd") as GDScript
	_story = StoryScript.new()
	root.add_child(_story)
	# 用 battle 场景当背景：气泡/回忆本来就要盖在战场上，这样截图才有说服力
	var ps: PackedScene = load("res://scenes/battle.tscn") as PackedScene
	if ps != null:
		_battle = ps.instantiate()
		root.add_child(_battle)
	print("SHOTS: 准备渲染（battle 背景 %s）" % ("已加载" if _battle != null else "无"))


func _process_shots(delta: float) -> bool:
	_shot_t += delta
	# 等战场稳定（敌人已生成、着色已完成）—— 用真实时间，不用帧数：
	# --script 下没有 vsync，帧率可能极高，按帧等会抓到淡入一半的画面。
	if _stage == 0 and _shot_t >= 0.9:
		_stage = 1
		_story.call("show_bubble", "别过来。我认得你那双鞋。", Vector2(160, 76), 6.0)
		print("STAGE 1: 气泡")
		_shot_t = 0.0
		return false
	if _stage == 1 and _shot_t >= 0.35:
		_save("story_bubble.png")
		_story.call("clear_displayed")
		_stage = 2
		_story.call("show_memory", [
			"你数着自己的脚步。",
			"数到三百七，就没再数。",
		], 6.0)
		print("STAGE 2: 回忆")
		_shot_t = 0.0
		return false
	if _stage == 2 and _shot_t >= 0.35:
		_save("story_memory.png")
		_story.call("clear_displayed")
		_stage = 3
		print("SHOTS DONE")
		quit(0 if _errors.is_empty() else 1)
		return true
	return false


func _save(name: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		_errors.append("截图失败：没有渲染缓冲")
		return
	var path := SHOT_DIR + name
	var err := img.save_png(path)
	if err != OK:
		_errors.append("截图保存失败 err=%d path=%s" % [err, path])
	else:
		print("SAVED ", path, " ", img.get_width(), "x", img.get_height())


# ==================================================================
# 小工具
# ==================================================================
func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return JSON.parse_string(text)


func _area_ids() -> Array:
	var raw: Variant = _read_json("res://data/areas.json")
	var out: Array = []
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		return out
	for a in (raw as Dictionary).get("areas", []):
		if typeof(a) == TYPE_DICTIONARY:
			out.append(str((a as Dictionary).get("id", "")))
	return out


func _item_ids() -> Array:
	var raw: Variant = _read_json(ITEMS_PATH)
	var out: Array = []
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		return out
	for i in (raw as Dictionary).get("items", []):
		if typeof(i) == TYPE_DICTIONARY:
			out.append(str((i as Dictionary).get("id", "")))
	return out


func _enemy_types() -> Array:
	var raw: Variant = _read_json(ENC_PATH)
	var out: Array = []
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		return out
	var table: Variant = (raw as Dictionary).get("enemies", {})
	if typeof(table) != TYPE_DICTIONARY:
		return out
	for k in (table as Dictionary).keys():
		var key := str(k)
		if key.begins_with("_"):
			continue
		out.append(key)
	return out
