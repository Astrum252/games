## 剧情系统（task-16）：路边遭遇 / 扎营回忆 / 战斗台词
##
## 设计原则（已锁定）：玩家要的是自由，剧情只是引导玩家怎么玩和走向。
##   · 不做强制对话 —— 路边遭遇必须玩家自己靠近按 E 才开口，站着不动它永远不出声
##   · 不打断操作 —— 回忆与台词都只是屏幕上的字，不暂停、不抢输入焦点
##   · 不做线性章节 —— 每个地点、每种敌人各说各的，随机取，不排顺序
##
## 三种呈现方式（对应 data/stories.json 的 kind 字段）：
##   1. explore_encounter 路边遭遇
##        pick_encounter(area) 取一条 → spawn_encounter_npc(parent, at, area) 放一个
##        不攻击、不可攻击、不进 "enemies" 组的 NPC；玩家靠近按 E 才开口；
##        看完给一份补给（reward 字段）或什么都不给。每局 ≤ MAX_ENCOUNTERS_PER_RUN(2) 次。
##   2. camp_memory 扎营回忆
##        pick_memory(area) 取一条 → show_memory(lines) 黑底白字，1.5s 自动淡出。
##   3. combat_banter 战斗台词
##        pick_banter_for(enemy) 一次到位（判断+取词+登记去重），
##        show_bubble(text, at) 在敌人头顶冒一句，1.5s 消失，每个敌人只一次。
##
## 调用方（lead）只需两行，不用改 battle.gd / player.gd / enemy.gd：
##   var story := preload("res://scripts/story_trigger.gd").new()
##   add_child(story)                                   # 也可以挂到 UILayer 下
##   story.show_memory(story.pick_memory("oldtown").get("lines", []))
##
## 兼容取舍：所有显示节点都由本脚本现场创建/配置（story_bubble.tscn 是纯声明场景），
## 因此本脚本可以被自由 new() 出来做 headless 断言，不依赖场景里预先摆好的节点。
## 本脚本不 preload 任何现有脚本以外的资源，场景文件的加载全部走 ResourceLoader.exists 保护。
extends Node

const FontUtil := preload("res://scripts/font_util.gd")
const BUBBLE_SCENE_PATH := "res://scenes/story_bubble.tscn"

## 每局路边遭遇上限（硬约束：剧情不能变成满地的提示）
const MAX_ENCOUNTERS_PER_RUN := 2
## 气泡 / 回忆的停留时长（秒，规格 1.5s）
const MEMORY_HOLD := 1.5
const BANTER_HOLD := 1.5
## 淡入淡出
const FADE_IN := 0.14
const FADE_OUT := 0.24
## 字号（320×180 基准）
const FONT_SIZE := 8
## 回忆卡最大宽度（逻辑像素，两边留白）
const CARD_MAX_W := 240.0
## 气泡最大宽度（逻辑像素）
const BUBBLE_MAX_W := 170.0
## 玩家按 E 的交互距离（世界坐标，与 battle.gd 的 56 一致）
const NEAR_RANGE := 56.0

# ---- 数据 ----
var _stories: Array = []
## 选择面板（美术第七轮，懒创建）
var _choice_panel: Node = null
var _loaded: bool = false
var _font: Font = null

# ---- 状态（成员集中声明，函数中途不新增）----
## 本局已用掉的遭遇次数
var _encounters_used: int = 0
## 已返回过的剧情 id（同一条不重复给）
var _used_ids: Dictionary = {}
## 敌人 instance_id → 已冒过台词
var _bantered: Dictionary = {}
## 本脚本创建出来的显示节点（清场用）
var _spawned: Array = []
## 本脚本创建出来的中立 NPC（清场用）
var _npcs: Array = []

func _ready() -> void:
	add_to_group("story_trigger")
	_font = FontUtil.get_font()
	load_data()

# ==================================================================
# 数据
# ==================================================================
## 加载 / 重载 stories.json。返回条数（失败返回 0，从不崩）
func load_data() -> int:
	_stories = []
	_loaded = true
	var raw: Variant = _read_json()
	if raw == null or typeof(raw) != TYPE_DICTIONARY:
		push_warning("StoryTrigger: stories.json 读取或解析失败")
		return 0
	var list: Variant = (raw as Dictionary).get("stories", [])
	if typeof(list) != TYPE_ARRAY:
		push_warning("StoryTrigger: stories 字段不是数组")
		return 0
	for row in (list as Array):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = _normalize(row)
		if not item.is_empty():
			_stories.append(item)
	return _stories.size()

## 直接注入（测试 / 热重载用，不读盘）
func set_stories(list: Array) -> void:
	_stories = []
	for row in list:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = _normalize(row)
		if not item.is_empty():
			_stories.append(item)
	_loaded = true

func is_loaded() -> bool:
	return _loaded

func count() -> int:
	_ensure_loaded()
	return _stories.size()

## 按 kind 统计（验收 / 报告用）
func count_by_kind() -> Dictionary:
	_ensure_loaded()
	var out: Dictionary = {}
	for s in _stories:
		var k := str((s as Dictionary).get("kind", ""))
		out[k] = int(out.get(k, 0)) + 1
	return out

## 全部条目副本（验证脚本断言用）
func get_all() -> Array:
	_ensure_loaded()
	return _stories.duplicate(true)

# 惰性兜底：_ready 还没跑（或从 _initialize 里刚 add_child）时也能直接查
func _ensure_loaded() -> void:
	if _stories.is_empty():
		load_data()

func _read_json() -> Variant:
	# 优先 DataLoader（工程正常启动时一定存在），失败再直读
	var dl := _dl()
	if dl != null and dl.has_method("load_json"):
		var v: Variant = dl.call("load_json", "stories.json")
		if v != null:
			return v
	var path := "res://data/stories.json"
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return JSON.parse_string(text)

func _dl() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var root := (loop as SceneTree).root
		if root != null:
			return root.get_node_or_null("DataLoader")
	return null

## 归一化一条剧情；缺 id / kind / lines 的行当场丢弃（不让脏数据进运行时）
func _normalize(row: Dictionary) -> Dictionary:
	var id := str(row.get("id", "")).strip_edges()
	var kind := str(row.get("kind", "")).strip_edges()
	if id == "" or kind == "":
		return {}
	var lines: Array = []
	var raw_lines: Variant = row.get("lines", [])
	if typeof(raw_lines) == TYPE_ARRAY:
		for l in (raw_lines as Array):
			var t := str(l)
			if t.strip_edges() != "":
				lines.append(t)
	if lines.is_empty():
		return {}
	return {
		"id": id,
		"kind": kind,
		"area_id": str(row.get("area_id", "")),
		"enemy_type": str(row.get("enemy_type", "")),
		"title": str(row.get("title", "")),
		"lines": lines,
		"reward": str(row.get("reward", "")),
		"reward_count": maxi(0, int(row.get("reward_count", 0))),
		# 旧版角色专属剧情的字段原样保留（town.gd 仍按原样读）
		"character": str(row.get("character", "")),
		"condition": str(row.get("condition", "")),
		"gameplay_effect": str(row.get("gameplay_effect", "")),
		# 美术第七轮：选择分支必须原样保留，否则带 choices 的遭遇会被归一化吃掉，
		# 荣誉系统永远没有数据来源。npc_sprite 同理（决定路边 NPC 长什么样）。
		"choices": _normalize_choices(row.get("choices", [])),
		"npc_sprite": str(row.get("npc_sprite", "")),
	}

## 归一化选项列表：丢掉没有 text 的项，保留 honor/reward/reply/require_profession
func _normalize_choices(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for c in (raw as Array):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = c
		var txt := str(d.get("text", "")).strip_edges()
		if txt == "":
			continue
		var reply: Array = []
		var raw_r: Variant = d.get("reply", [])
		if typeof(raw_r) == TYPE_ARRAY:
			for l in (raw_r as Array):
				var t := str(l)
				if t.strip_edges() != "":
					reply.append(t)
		out.append({
			"text": txt,
			"honor": int(d.get("honor", 0)),
			"reward": str(d.get("reward", "")),
			"reward_count": maxi(0, int(d.get("reward_count", 0))),
			"reply": reply,
			"require_profession": str(d.get("require_profession", "")),
		})
	return out

# ==================================================================
# 取条目（三个 pick_*，按 kind + 过滤键 + 不重复）
# ==================================================================
## 取本地点的一条路边遭遇（不重复）。地区没有专属条目时回退到任意地区的遭遇。
## 本局配额用完 / 库里没有 → 返回 {}。
func pick_encounter(area_id: String = "") -> Dictionary:
	if _encounters_used >= MAX_ENCOUNTERS_PER_RUN:
		return {}
	var got := _pick("explore_encounter", "area_id", area_id)
	if got.is_empty():
		return {}
	_encounters_used += 1
	return got

## 美术第十二轮：后果剧情（设计书 §3.5）。
## 设计书原文：「地点失守（你不在场）：该地点状态永久改变，解锁"后果"类剧情，
## NPC 会质问你当时在哪」。
##
## 【为什么需要这个】第十轮已经记录了 worsened_areas（你选择"直接离开"的地点），
## 但一直没人读它 —— 记了等于没记。玩家做了选择，世界却没反应，
## 那"有代价的失败"就只是结算面板上的一行字。
##
## 返回该地点的后果剧情；地点没恶化 / 已经播过 → 返回 {}。
func pick_consequence(area_id: String) -> Dictionary:
	if area_id == "":
		return {}
	var gs := get_node_or_null("/root/GameState")
	if gs == null:
		return {}
	# 只有真的恶化过才播 —— 这是"你没去"的后果，不是随便一条剧情
	if not bool(gs.call("is_area_worsened", area_id)):
		return {}
	return _pick("consequence", "area_id", area_id)

## 该地点是否已经恶化（供 UI 显示"这里出过事"）
func is_area_worsened(area_id: String) -> bool:
	var gs := get_node_or_null("/root/GameState")
	if gs == null:
		return false
	return bool(gs.call("is_area_worsened", area_id))

## 取一条扎营回忆（不重复）。地区没有专属条目时回退到任意地区的回忆。
func pick_memory(area_id: String = "") -> Dictionary:
	return _pick("camp_memory", "area_id", area_id)

## 取某敌人类型的一句台词（已经是选好的那一句）。
## 该类型没有任何记录 → 返回 ""（调用方据此决定不显示，不会崩）。
func pick_banter(enemy_type: String) -> String:
	var got := _pick("combat_banter", "enemy_type", enemy_type)
	if got.is_empty():
		return ""
	var lines: Array = got.get("lines", [])
	if lines.is_empty():
		return ""
	return str(lines[randi() % lines.size()])

## 取整条台词剧情（要 id / title 时用；不重复规则同 pick_banter）
func pick_banter_story(enemy_type: String) -> Dictionary:
	return _pick("combat_banter", "enemy_type", enemy_type)

## 核心过滤器：
##   1) 先找「过滤键精确匹配」且没用过的
##   2) 再找「任意地区/任意敌人」里没用过的（保证区域新增剧情时不会空手）
##   3) 都没了 → 先挑精确匹配（允许重复），再挑任意同类；仍为空 → {}
func _pick(kind: String, filter_key: String, filter_value: String) -> Dictionary:
	if _stories.is_empty():
		load_data()
	var exact: Array = []
	var fallback: Array = []
	for s in _stories:
		var d: Dictionary = s
		if str(d.get("kind", "")) != kind:
			continue
		fallback.append(d)
		if filter_value != "" and str(d.get(filter_key, "")) == filter_value:
			exact.append(d)
	var hit := _first_unused(exact)
	if hit.is_empty():
		hit = _first_unused(fallback)
	if hit.is_empty():
		# 全部用过：允许重复，但仍然优先「同类地区」
		if not exact.is_empty():
			hit = exact[randi() % exact.size()]
		elif not fallback.is_empty():
			hit = fallback[randi() % fallback.size()]
	if hit.is_empty():
		return {}
	_used_ids[str(hit.get("id", ""))] = true
	return (hit as Dictionary).duplicate(true)

func _first_unused(list: Array) -> Dictionary:
	for d in list:
		var id := str((d as Dictionary).get("id", ""))
		if not _used_ids.has(id):
			return d
	return {}

# ==================================================================
# 配额与去重状态（换一局时由调用方清）
# ==================================================================
## 新一局：清空配额 + 去重 + 残留显示
func reset_run() -> void:
	_encounters_used = 0
	_used_ids.clear()
	_bantered.clear()
	clear_displayed()
	clear_npcs()

## 只清「不重复」记录，保留遭遇配额
func reset_pool() -> void:
	_used_ids.clear()

func encounters_used() -> int:
	return _encounters_used

func can_encounter() -> bool:
	return _encounters_used < MAX_ENCOUNTERS_PER_RUN

## 直接 +1（外部自己判定要不要给遭遇时用，比如 battle 按 seed 判）
func consume_encounter() -> bool:
	if not can_encounter():
		return false
	_encounters_used += 1
	return true

# ---- 战斗台词：按敌人实例去重（每个敌人只冒一次）----
func can_banter(enemy: Node) -> bool:
	if enemy == null or not is_instance_valid(enemy):
		return false
	return not _bantered.has(enemy.get_instance_id())

func mark_bantered(enemy: Node) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	_bantered[enemy.get_instance_id()] = true

## 便捷组合（推荐调用方用这一个）：判定 + 取词 + 登记，一次到位。
## 返回 "" = 这个敌人这次不该冒（已冒过 / 没有对应台词）。
##
## 调用方在敌人血量降到一半时：
##   var line := story.pick_banter_for(self)
##   if line != "":
##       story.show_bubble(line, global_position + Vector2(0, -16))
func pick_banter_for(enemy: Node, enemy_type: String = "") -> String:
	if enemy == null or not is_instance_valid(enemy):
		return ""
	if not can_banter(enemy):
		return ""
	var t := enemy_type
	if t == "" and "visual_type" in enemy:
		t = str(enemy.get("visual_type"))
	if t == "" and "kind" in enemy:
		t = "banter_" + str(enemy.get("kind"))
	if t == "":
		t = "bandit"
	mark_bantered(enemy)
	return pick_banter(t)

# ==================================================================
# 路边遭遇 NPC
# ==================================================================
## 放一个中立 NPC（不攻击、不可攻击、不进 "enemies" 组）。
## 玩家靠近按 E 才说话；说完可拿一份补给（reward 字段，空 = 什么都不给）。
## parent 传 null 时挂到当前场景。返回 NPC 节点（失败 null）。
func spawn_encounter_npc(parent: Node, at: Vector2,
		area_id: String = "", kind: String = "explore_encounter") -> Node:
	# kind 参数是美术第十二轮加的：后果剧情（§3.5）走同一条 NPC 呈现路径，
	# 只是取的条目类型不同。默认值保持原行为，老调用方不受影响。
	if kind == "explore_encounter" and not can_encounter():
		return null
	var story := pick_encounter(area_id) if kind == "explore_encounter" else pick_consequence(area_id)
	if story.is_empty():
		return null
	var host := parent
	if host == null:
		host = get_tree().current_scene if is_inside_tree() else null
	if host == null:
		return null
	var npc: Node = StoryNPC.new()
	npc.name = "StoryNPC_%s" % str(story.get("id", "x"))
	npc.set("story", story)
	npc.set("trig", self)
	if npc is Node2D:
		(npc as Node2D).position = at
	host.add_child(npc)
	_npcs.append(npc)
	return npc

## 清掉本脚本放的所有 NPC（换场景/重开时防止残留）
func clear_npcs() -> void:
	for n in _npcs:
		if is_instance_valid(n):
			(n as Node).queue_free()
	_npcs.clear()

# ==================================================================
# 显示：气泡（story_bubble.tscn）/ 回忆（现场建的卡片）
# ==================================================================
## 在 at（当前宿主坐标系，一般就是世界坐标）上方显示一句台词气泡。
## 不暂停、不抢输入焦点。返回节点（失败返回 null），仅供测试断言。
func show_bubble(text: String, at: Vector2, hold: float = BANTER_HOLD) -> Node:
	var body := text.strip_edges()
	if body == "":
		return null
	_ensure_font()
	var bubble := _new_node(BUBBLE_SCENE_PATH)
	if bubble == null:
		# 场景坏了也不能把台词吞掉：退回黑底白字卡片
		return show_memory([body], hold)
	var panel := bubble.get_node_or_null("Panel") as Control
	var label := bubble.get_node_or_null("Panel/Margin/Text") as Label
	if label == null:
		bubble.queue_free()
		return show_memory([body], hold)
	_style_label(label, body)
	var w := _text_width(body) + 8.0
	var h := float(FONT_SIZE) + 6.0
	_attach(bubble)
	if bubble is Node2D:
		(bubble as Node2D).global_position = at
	if panel != null:
		# 美术第四轮：台词气泡夹在 320×180 视口内，避免靠边敌人的台词被屏幕裁掉半句
		var off_x: float = -w * 0.5
		var off_y: float = -h
		if bubble is Node2D:
			var gp: Vector2 = (bubble as Node2D).global_position
			var left: float = gp.x + off_x
			var top: float = gp.y + off_y
			left = clampf(left, 3.0, maxf(3.0, 320.0 - 3.0 - w))
			top = clampf(top, 3.0, maxf(3.0, 180.0 - 3.0 - h))
			off_x = left - gp.x
			off_y = top - gp.y
		panel.position = Vector2(off_x, off_y)
		panel.size = Vector2(w, h)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.modulate = Color(1, 1, 1, 0)
	# 淡入 → 停留 → 上浮淡出
	if panel != null:
		var tw := panel.create_tween()
		tw.tween_property(panel, "modulate:a", 1.0, FADE_IN)
		tw.tween_interval(maxf(0.05, hold))
		tw.tween_property(panel, "modulate:a", 0.0, FADE_OUT)
		tw.tween_callback(bubble.queue_free)
	return bubble

## 显示回忆：居中黑底白字卡片，自动淡出，不拦输入。
## 返回卡片节点（失败 null），仅供测试断言。
func show_memory(lines: Array, hold: float = MEMORY_HOLD) -> Node:
	var clean: Array = []
	for l in lines:
		var t := str(l)
		if t.strip_edges() != "":
			clean.append(t)
	if clean.is_empty():
		return null
	_ensure_font()

	var layer := CanvasLayer.new()
	layer.name = "StoryMemory"
	layer.layer = 4
	layer.follow_viewport_enabled = false

	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _card_style())
	layer.add_child(panel)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 5)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 3)
	panel.add_child(margin)

	var label := Label.new()
	label.name = "Text"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(label, _join_lines(clean))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	margin.add_child(label)

	# 宽度按最长一行，居中；高度按行数
	var lines_n := maxi(1, clean.size())
	var w := 60.0
	for l in clean:
		w = maxf(w, _text_width(str(l)) + 14.0)
	w = minf(w, CARD_MAX_W)
	var h := float(lines_n) * float(FONT_SIZE + 2) + 8.0
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -w * 0.5
	panel.offset_right = w * 0.5
	panel.offset_top = -h * 0.5
	panel.offset_bottom = h * 0.5
	panel.modulate = Color(1, 1, 1, 0)

	_attach(layer)
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, FADE_IN)
	tw.tween_interval(maxf(0.05, hold))
	tw.tween_property(panel, "modulate:a", 0.0, FADE_OUT)
	tw.tween_callback(layer.queue_free)
	return layer

# ------------------------------------------------------------------
# 选择（美术第七轮）：带 choices 的遭遇走这里，选完结算荣誉 + 奖励 + 回复
# ------------------------------------------------------------------
## 弹出选择面板。返回 true = 已接管（玩家会看到选项）；false = 没有可选项。
## npc 传入时，选完后由本函数负责给奖励与显示回复。
func ask_choice(story: Dictionary, npc: Node = null) -> bool:
	_ensure_loaded()
	var raw: Variant = story.get("choices", [])
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return false
	var cp := _ensure_choice_panel()
	if cp == null:
		return false
	if cp.has_method("is_open") and bool(cp.call("is_open")):
		return false
	# 按职业过滤：带 require_profession 的选项只对对应职业可见
	var gs := get_tree().root.get_node_or_null("GameState")
	var prof := str(gs.get("profession_id")) if gs != null else ""
	var filtered: Array = []
	for c in (raw as Array):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var need := str((c as Dictionary).get("require_profession", ""))
		if need != "" and need != prof:
			continue
		filtered.append(c)
	if filtered.is_empty():
		return false
	var payload := story.duplicate(true)
	payload["choices"] = filtered
	# 断开旧连接，避免多次弹出时重复结算
	if cp.is_connected("chosen", Callable(self, "_on_choice_made")):
		cp.disconnect("chosen", Callable(self, "_on_choice_made"))
	cp.connect("chosen", Callable(self, "_on_choice_made").bind(npc))
	var ok := bool(cp.call("ask", payload))
	return ok

## 选项结算：荣誉变化 + 奖励 + 显示回复文本
func _on_choice_made(index: int, choice: Dictionary, npc: Node) -> void:
	var honor := int(choice.get("honor", 0))
	var gs := get_tree().root.get_node_or_null("GameState")
	if gs != null and honor != 0 and gs.has_method("change_honor"):
		gs.call("change_honor", honor)
	# 奖励
	var rid := str(choice.get("reward", ""))
	if rid != "" and npc != null and is_instance_valid(npc) and npc.has_method("give_item"):
		npc.call("give_item", rid, maxi(1, int(choice.get("reward_count", 1))))
	# 回复文本（没有就退回原遭遇的正文）
	var reply: Array = []
	var raw_r: Variant = choice.get("reply", [])
	if typeof(raw_r) == TYPE_ARRAY:
		for l in (raw_r as Array):
			reply.append(str(l))
	if reply.is_empty():
		var raw_l: Variant = choice.get("lines", [])
		if typeof(raw_l) == TYPE_ARRAY:
			for l in (raw_l as Array):
				reply.append(str(l))
	if not reply.is_empty():
		show_memory(reply, 2.0)
	# 荣誉变化的即时反馈（玩家要能立刻知道自己的行为被记下了）
	if honor != 0 and gs != null:
		var sign := "+" if honor > 0 else ""
		var tier := str(gs.call("honor_tier_name")) if gs.has_method("honor_tier_name") else ""
		show_bubble("%s%d 荣誉（%s）" % [sign, honor, tier], _player_pos_or_zero(), 2.2)

func _player_pos_or_zero() -> Vector2:
	var ps := get_tree().get_nodes_in_group("player")
	if not ps.is_empty() and ps[0] is Node2D:
		return (ps[0] as Node2D).global_position + Vector2(0, -22)
	return Vector2(160, 90)

## 懒创建选择面板（挂在 UILayer 或本节点下）
func _ensure_choice_panel() -> Node:
	if _choice_panel != null and is_instance_valid(_choice_panel):
		return _choice_panel
	var path := "res://scenes/choice_panel.tscn"
	if not ResourceLoader.exists(path):
		return null
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var n := ps.instantiate()
	if n == null:
		return null
	n.name = "ChoicePanel"
	# 关键两点，缺一个面板就看不见：
	#   1) 必须挂在 CanvasLayer 下。Control 直接挂在 Node2D 下会被 Camera2D 变换，
	#      面板会跑到世界原点(0,0)，而相机跟着玩家在 (484,184) —— 整个面板在屏幕外。
	#   2) 挂到 CanvasLayer 后没有 Control 父级可参照，anchors_preset=15 会退化成
	#      0 尺寸，所以要显式按视口尺寸设置。
	# 尺寸必须用**设计分辨率**（project.godot 的 viewport_width/height = 320×180），
	# 不能用 get_viewport().get_visible_rect().size —— 后者返回的是窗口像素尺寸
	# （1280×720 下是 640×360），而 CanvasLayer(follow_viewport_enabled=false) 的
	# 坐标空间是 320×180，用窗口尺寸会把面板放大 2 倍、偏到右下角。
	var vs := Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 320)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 180)))
	(n as Control).position = Vector2.ZERO
	(n as Control).size = vs
	var layer := CanvasLayer.new()
	layer.name = "ChoiceLayer"
	layer.layer = 6                      # 高于暂停菜单(5)，低于无
	layer.follow_viewport_enabled = false
	layer.add_child(n)
	_attach(layer)
	_choice_panel = n
	return n

## 显示一条遭遇（标题 + 正文），玩家已经按 E 决定了才调
func show_encounter(story: Dictionary, hold: float = MEMORY_HOLD) -> Node:
	if story.is_empty():
		return null
	var lines: Array = []
	var title := str(story.get("title", ""))
	if title != "":
		lines.append("「%s」" % title)
	var raw: Variant = story.get("lines", [])
	if typeof(raw) == TYPE_ARRAY:
		for l in (raw as Array):
			lines.append(str(l))
	return show_memory(lines, hold)

## 关掉本脚本创建出来的所有显示节点
func clear_displayed() -> void:
	for n in _spawned:
		if is_instance_valid(n):
			(n as Node).queue_free()
	_spawned.clear()

# ------------------------------------------------------------------
# 显示内部
# ------------------------------------------------------------------
func _ensure_font() -> void:
	if _font == null:
		_font = FontUtil.get_font()

func _style_label(l: Label, body: String) -> void:
	l.text = body
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if _font != null:
		l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", FONT_SIZE)
	l.add_theme_color_override("font_color", Color(0.94, 0.94, 0.92, 1.0))

func _text_width(s: String) -> float:
	_ensure_font()
	if _font == null:
		return float(s.length()) * float(FONT_SIZE) * 0.5
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x

func _join_lines(lines: Array) -> String:
	var s := ""
	for i in lines.size():
		if i > 0:
			s += "\n"
		s += str(lines[i])
	return s

func _card_style() -> StyleBoxFlat:
	# UI 升级：回忆卡/台词卡统一为深色底 + 金色描边 + 圆角 + 投影（与死亡面板、对话框同一套语言）
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.043, 0.062, 0.94)
	sb.border_color = Color(1.0, 0.82, 0.42, 0.85)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 4.0
	sb.content_margin_top = 3.0
	sb.content_margin_right = 4.0
	sb.content_margin_bottom = 3.0
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(0, 2)
	return sb

func _new_node(path: String) -> Node:
	if not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return null
	return ps.instantiate()

## 挂到当前场景里坐标稳定的宿主（CanvasLayer 优先）
func _attach(n: Node) -> void:
	if n == null:
		return
	_spawned.append(n)
	var host := _display_host()
	if host == null:
		host = self
	host.add_child(n)

func _display_host() -> Node:
	if not is_inside_tree():
		return null
	var tree := get_tree()
	var scene := tree.current_scene
	if scene != null:
		for child in scene.get_children():
			if child is CanvasLayer and (child as CanvasLayer).name == "UILayer":
				return child
		for child in scene.get_children():
			if child is CanvasLayer:
				return child
	if is_instance_valid(self) and is_inside_tree():
		# 本节点自己就挂在某处（比如 UILayer）→ 用它的父节点，坐标语义一致
		var p := get_parent()
		if p != null:
			return p
	return tree.root

# ==================================================================
# 中立 NPC（内联类，不用另建脚本文件）
# ==================================================================
## 路边的活人：不攻击、不可攻击、不进任何战斗分组。
## 玩家靠近显示 [E] 搭话；按 E 逐行显示剧情，可选项：拿补给（story.reward 非空）。
## 说完 / 拒绝后 NPC 留在原地（不消失），但不会再说第二遍 —— 剧情是看到过的，不是任务。
class StoryNPC extends Node2D:
	const FontUtil := preload("res://scripts/font_util.gd")
	const NEAR := 56.0
	const SIZE := 8
	const COL_HINT := Color(1.0, 0.96, 0.80, 0.95)
	const COL_DONE := Color(0.55, 0.6, 0.67, 0.9)

	var story: Dictionary = {}
	var trig: Node = null
	var _near: bool = false
	var _told: bool = false
	var _want_leave: bool = false
	var _t: float = 0.0
	var _font: Font = null
	var _player: Node = null

	func _ready() -> void:
		add_to_group("story_npcs")
		z_index = 1
		_font = FontUtil.get_font()
		_ensure_player()
		set_process(true)

	func _ensure_player() -> void:
		if _player != null and is_instance_valid(_player):
			return
		var ps := get_tree().get_nodes_in_group("player")
		_player = ps[0] if not ps.is_empty() else null

	func _process(delta: float) -> void:
		_t += delta
		_ensure_player()
		var was := _near
		if _player is Node2D:
			_near = global_position.distance_to((_player as Node2D).global_position) <= NEAR
		else:
			_near = false
		if was != _near:
			queue_redraw()
		queue_redraw()

	func _unhandled_input(event: InputEvent) -> void:
		if not _near or _told or _want_leave:
			return
		if not (event is InputEventKey):
			return
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		if k.keycode != KEY_E:
			return
		_told = true
		# 美术第七轮：带 choices 的遭遇走选择面板（荣誉的来源），
		# 没有 choices 的照旧走单向文本 —— 完全向后兼容。
		var has_choice := false
		var raw: Variant = story.get("choices", [])
		if typeof(raw) == TYPE_ARRAY and not (raw as Array).is_empty():
			if trig != null and trig.has_method("ask_choice"):
				has_choice = bool(trig.call("ask_choice", story, self))
		if not has_choice:
			if trig != null and trig.has_method("show_encounter"):
				trig.call("show_encounter", story, 1.8)
			_give_reward()
		queue_redraw()

	## 给一份道具（供选择结算调用；背包满会明说，不吞奖励）
	func give_item(id: String, n: int = 1) -> void:
		var inv: Variant = null
		if trig != null and "inventory" in trig:
			inv = trig.get("inventory")
		if inv == null and _player != null and "inventory" in _player:
			inv = _player.get("inventory")
		if inv == null:
			var gs := get_tree().root.get_node_or_null("GameState")
			if gs != null and "inventory" in gs:
				inv = gs.get("inventory")
		if inv == null or not (inv is Object) or not (inv as Object).has_method("add_item"):
			return
		var ok: bool = bool((inv as Object).call("add_item", id, n))
		if not ok and trig != null and trig.has_method("show_memory"):
			trig.call("show_memory", ["背包已满，东西留在地上。"], 1.2)

	## 给一份补给（背包满就明说，不吞奖励也不重试）
	func _give_reward() -> void:
		var id := str(story.get("reward", ""))
		if id == "":
			return
		var n := maxi(1, int(story.get("reward_count", 1)))
		var inv: Variant = null
		if trig != null and "inventory" in trig:
			inv = trig.get("inventory")
		if inv == null and _player != null and "inventory" in _player:
			inv = _player.get("inventory")
		if inv == null:
			var gs := get_tree().root.get_node_or_null("GameState")
			if gs != null and "inventory" in gs:
				inv = gs.get("inventory")
		if inv == null or not (inv is Object) or not (inv as Object).has_method("add_item"):
			return
		var ok: bool = bool((inv as Object).call("add_item", id, n))
		if not ok and trig != null and trig.has_method("show_memory"):
			trig.call("show_memory", ["背包已满，东西留在地上。"], 1.2)

	## 美术第五轮：路边 NPC 原来画成 8×8 灰方块（在一片精细像素场景里像 bug）。
	## 改成用 chars2 的人形帧表：有贴图就用贴图（带 idle 呼吸），缺图才回退旧方块。
	var _tex: Texture2D = null
	var _tex_tried := false

	func _ensure_tex() -> void:
		if _tex_tried:
			return
		_tex_tried = true
		# 按 story 的 id 选一个外观：有 npc_sprite 字段就用它，否则按地区轮换几种
		var want := str(story.get("npc_sprite", ""))
		if want == "":
			var pool := ["bandit", "bowman", "deserter", "thug", "healer"]
			var key := str(story.get("id", "npc"))
			want = pool[absi(key.hash()) % pool.size()]
		var path := "res://assets/sprites/chars2/%s/idle_0.png" % want
		if not ResourceLoader.exists(path):
			path = "res://assets/sprites/chars2/bandit/idle_0.png"
		if ResourceLoader.exists(path):
			_tex = load(path) as Texture2D

	func _draw() -> void:
		var bob := sin(_t * 2.2) * 0.6
		_ensure_tex()
		if _tex != null:
			# 贴地阴影 + 32×32 人形（与敌人同尺度），已说过话则压暗表示"没什么可聊了"
			draw_colored_polygon(PackedVector2Array([
				Vector2(-7, 1), Vector2(7, 1), Vector2(5, 3.5), Vector2(-5, 3.5)]),
				Color(0, 0, 0, 0.32))
			var mod := Color(0.62, 0.64, 0.68, 1.0) if _told else Color(1, 1, 1, 1)
			draw_texture_rect(_tex, Rect2(Vector2(-16, -31 + bob), Vector2(32, 32)), false, mod)
			# 头顶问号/感叹提示（未搭话时轻轻上下浮动）
			if not _told:
				var tip_y := -34.0 + sin(_t * 3.0) * 1.0
				draw_rect(Rect2(-1.5, tip_y, 3, 4), Color(1.0, 0.92, 0.55, 0.95), true)
				draw_rect(Rect2(-1.5, tip_y + 5.5, 3, 2), Color(1.0, 0.92, 0.55, 0.95), true)
		else:
			var col := Color(0.52, 0.58, 0.62, 1.0) if not _told else Color(0.42, 0.46, 0.50, 0.9)
			# 回退：8×8 的低调方块（与 8×8 角色素材同尺度）
			draw_rect(Rect2(-SIZE * 0.5, -SIZE * 0.5 + bob, SIZE, SIZE), col, true)
			draw_rect(Rect2(-SIZE * 0.5, -SIZE * 0.5 + bob, SIZE, SIZE),
				Color(0.08, 0.09, 0.11, 0.9), false, 1.0)
			# 头：比身体亮一点，让人一眼看出是个站着的活人
			draw_rect(Rect2(-2, -SIZE * 0.5 + bob - 3, 4, 3),
				Color(0.72, 0.70, 0.64, 1.0), true)
		if _font == null:
			return
		var hint := ""
		var hc := COL_HINT
		if _told:
			hint = "已说过"
			hc = COL_DONE
		elif _near:
			hint = "[E] 搭话"
		if hint != "":
			var w := _font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
			draw_string(_font, Vector2(-w * 0.5, -SIZE - 5.0), hint,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 8, hc)


# ==================================================================
# 查询辅助（验收脚本断言用；也方便 lead 在 battle 里做条件判断）
# ==================================================================
## 该地点是否有专属的路边遭遇（不会消耗配额、不登记去重）
func has_encounter(area_id: String) -> bool:
	_ensure_loaded()
	for s in _stories:
		var d: Dictionary = s
		if str(d.get("kind", "")) != "explore_encounter":
			continue
		if str(d.get("area_id", "")) == area_id:
			return true
	return false

## 该地点是否有专属的扎营回忆
func has_memory(area_id: String) -> bool:
	_ensure_loaded()
	for s in _stories:
		var d: Dictionary = s
		if str(d.get("kind", "")) != "camp_memory":
			continue
		if str(d.get("area_id", "")) == area_id:
			return true
	return false

## 该敌人类型是否配了台词
func has_banter(enemy_type: String) -> bool:
	_ensure_loaded()
	for s in _stories:
		var d: Dictionary = s
		if str(d.get("kind", "")) != "combat_banter":
			continue
		if str(d.get("enemy_type", "")) == enemy_type:
			return true
	return false

## 某 kind 还有多少条没用过（任意地区）
func unused_count(kind: String) -> int:
	_ensure_loaded()
	var n := 0
	for s in _stories:
		var d: Dictionary = s
		if str(d.get("kind", "")) != kind:
			continue
		if not _used_ids.has(str(d.get("id", ""))):
			n += 1
	return n

## 按 id 直接取一条（不登记去重，查表用）
func get_story(id: String) -> Dictionary:
	_ensure_loaded()
	for s in _stories:
		var d: Dictionary = s
		if str(d.get("id", "")) == id:
			return d.duplicate(true)
	return {}
