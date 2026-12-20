## 世界状态机（WorldState）—— 自由探索结构的核心
##
## 【为什么要有这个文件】
## 原来用 run_generator.gd：每次出发 generate_run(seed) 生成一条**一次性**路线，
## 打完就丢。这直接违背设计书 §1.5：
##   「自由进出：玩家可自行决定去哪个地点、什么时候回据点」
##   「没有『局』的概念。世界持续推进，玩家的每个选择都会改变世界」
##   「每个地点是手工设计的固定地图，玩家可反复进入」
##
## 这个文件把「局」换成「世界」：
##   · 六个地点常驻，随时可去，可反复进入
##   · 每个地点有自己的状态（完好 / 恶化 / 废墟 / 已清剿）
##   · 你去了 A，B 会因为你没去而恶化 —— 这才是"错过的代价"
##   · 状态跨死亡、跨读档持久化
##
## 与 run_generator 的关系：不是替代它的数据能力，而是替代它的**驱动方式**。
## 地点的敌人组合、模板池仍从 areas.json / encounters.json 读，
## 但"什么时候去哪、里面还剩什么"由这里决定，不再由种子一次性排定。
extends RefCounted

const AreaData := preload("res://scripts/area.gd")
const SegmentData := preload("res://scripts/segment.gd")

const AREAS_FILE := "areas.json"
const ENCOUNTERS_FILE := "encounters.json"

## 地点状态。设计书 §2.2.2 只提到"失效/废墟"，这里细化成四档，
## 因为"恶化"和"已经完了"对玩家的意义完全不同。
const STATE_INTACT := "intact"        # 完好：第一次来，或者还没出事
const STATE_WORSENED := "worsened"    # 恶化：你没管，事情变坏了（敌人更强、NPC 质问你）
const STATE_RUINED := "ruined"        # 废墟：彻底完了（只能来搜刮，没有活人）
const STATE_CLEARED := "cleared"      # 已清剿：你打赢了，暂时安全（可再来，但没东西了）

## 恶化阈值：一个地点被"放着不管"多少次后恶化 / 废墟化。
## 设计书要求「失效前有征兆」，所以恶化是可见的中间态，不是突然变废墟。
const WORSEN_AFTER_NEGLECT := 2
const RUIN_AFTER_NEGLECT := 4

## 地点定义（从 areas.json 读，这里只是缓存）
var area_defs: Array = []
var encounters: Dictionary = {}

## 地点运行时状态：{area_id: {"state": "...", "visits": int, "cleared": bool, "neglect": int}}
var places: Dictionary = {}

## 玩家当前所在 / 上次所在的地点
var current_area_id: String = ""

## 世界已经推进了多少步（每完成一次地点探索 +1）。
## 用来算"你没去的那些地方"该怎么恶化。
var world_step: int = 0

## 探索过的地点顺序（叙事用：「你走过 A、B、C」）
var visited_order: Array = []

# ==================================================================
# 初始化
# ==================================================================

func load_defs() -> void:
	area_defs = []
	encounters = {}
	var ad = DataLoader.load_json(AREAS_FILE)
	if typeof(ad) == TYPE_DICTIONARY:
		var arr = (ad as Dictionary).get("areas", [])
		if typeof(arr) == TYPE_ARRAY:
			area_defs = (arr as Array).duplicate(true)
	var ed = DataLoader.load_json(ENCOUNTERS_FILE)
	if typeof(ed) == TYPE_DICTIONARY:
		encounters = ed
	_ensure_places()

## 保证每个地点都有一条状态记录（新地点补 intact）
func _ensure_places() -> void:
	for d in area_defs:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var id := str((d as Dictionary).get("id", ""))
		if id == "":
			continue
		if not places.has(id):
			places[id] = {
				"state": STATE_INTACT,
				"visits": 0,
				"cleared": false,
				"neglect": 0,
			}

# ==================================================================
# 查询
# ==================================================================

## 所有地点（按 order 排），供据点选择界面用
func all_places() -> Array:
	var out: Array = []
	for d in area_defs:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var id := str((d as Dictionary).get("id", ""))
		if id == "":
			continue
		out.append(place_info(id))
	out.sort_custom(func(a, b): return int(a.get("order", 0)) < int(b.get("order", 0)))
	return out

## 单个地点的完整信息（定义 + 运行时状态）
func place_info(area_id: String) -> Dictionary:
	var def := _def_of(area_id)
	if def.is_empty():
		return {}
	var st: Dictionary = places.get(area_id, {})
	return {
		"id": area_id,
		"name": str(def.get("name", area_id)),
		"order": int(def.get("order", 0)),
		"desc": str(def.get("desc", "")),
		"state": str(st.get("state", STATE_INTACT)),
		"visits": int(st.get("visits", 0)),
		"cleared": bool(st.get("cleared", false)),
		"neglect": int(st.get("neglect", 0)),
		"hp_mult": float(def.get("hp_mult", 1.0)),
		"damage_mult": float(def.get("damage_mult", 1.0)),
	}

func state_of(area_id: String) -> String:
	var st: Dictionary = places.get(area_id, {})
	return str(st.get("state", STATE_INTACT))

func is_ruined(area_id: String) -> bool:
	return state_of(area_id) == STATE_RUINED

func is_cleared(area_id: String) -> bool:
	var st: Dictionary = places.get(area_id, {})
	return bool(st.get("cleared", false))

## 该地点还能不能"进去做点事"。
## 废墟也能进（设计书：废墟仍可进入，只是人没了），所以只有"不存在"才不可进。
func can_enter(area_id: String) -> bool:
	return not _def_of(area_id).is_empty()

## 状态的中文名（据点列表显示用）
func state_name(state: String) -> String:
	match state:
		STATE_INTACT: return "完好"
		STATE_WORSENED: return "恶化"
		STATE_RUINED: return "废墟"
		STATE_CLEARED: return "已清剿"
		_: return "未知"

## 状态的提示色（UI 用）
func state_color(state: String) -> Color:
	match state:
		STATE_INTACT: return Color(0.72, 0.86, 0.72, 1.0)
		STATE_WORSENED: return Color(0.96, 0.78, 0.42, 1.0)
		STATE_RUINED: return Color(0.86, 0.44, 0.40, 1.0)
		STATE_CLEARED: return Color(0.62, 0.78, 0.94, 1.0)
		_: return Color(0.7, 0.7, 0.7, 1.0)

# ==================================================================
# 进入 / 离开 / 推进
# ==================================================================

## 玩家选了要去哪个地点。返回该地点的遭遇配置（直接喂给 battle）。
##
## 这里生成"这一次进去会遇到什么"，但**不改地点的持久状态** ——
## 状态只在 explore 完成后变（赢了/离开了/没去别的地方）。
func enter_area(area_id: String) -> Dictionary:
	var info := place_info(area_id)
	if info.is_empty():
		return {}
	current_area_id = area_id
	# 记一次到访（持久化）
	var st: Dictionary = places.get(area_id, {})
	st["visits"] = int(st.get("visits", 0)) + 1
	places[area_id] = st
	if not visited_order.has(area_id):
		visited_order.append(area_id)
	return _build_encounter(area_id)

## 玩家完成了一次地点探索（打赢 / 谈判 / 离开都算"走完了这一趟"）。
## outcome: "cleared"（清剿/谈判成功）/ "left"（直接离开）/ "died"（死了）
##
## 【关键】这是"错过的代价"落地的地方：
## 你去了一趟 A，世界前进一步，**其他所有你没去的地方 neglect +1**。
## neglect 到阈值就恶化，再到处就成废墟。
func finish_area(area_id: String, outcome: String) -> void:
	world_step += 1
	var st: Dictionary = places.get(area_id, {})
	match outcome:
		"cleared":
			st["cleared"] = true
			# 清剿过的地方不再恶化（你把它稳住了）
			st["neglect"] = 0
			if state_of(area_id) != STATE_RUINED:
				st["state"] = STATE_CLEARED
		"left":
			# 你走了，这里会继续坏下去
			st["cleared"] = false
			st["neglect"] = int(st.get("neglect", 0)) + 1
			_apply_state_by_neglect(area_id, st)
		"died":
			# 死了不算清剿，但也不额外惩罚（已经掉了传世）
			pass
	places[area_id] = st
	_tick_neglect(area_id)

## 世界前进：除当前地点外，其余地点 neglect +1
func _tick_neglect(current: String) -> void:
	for d in area_defs:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var id := str((d as Dictionary).get("id", ""))
		if id == "" or id == current:
			continue
		var st: Dictionary = places.get(id, {})
		# 已经清剿的地方不恶化 —— 这是玩家努力的意义
		if bool(st.get("cleared", false)):
			continue
		st["neglect"] = int(st.get("neglect", 0)) + 1
		_apply_state_by_neglect(id, st)
		places[id] = st

## 按 neglect 次数推进状态机
func _apply_state_by_neglect(area_id: String, st: Dictionary) -> void:
	var n := int(st.get("neglect", 0))
	var cur := str(st.get("state", STATE_INTACT))
	if cur == STATE_RUINED:
		return
	if n >= RUIN_AFTER_NEGLECT:
		st["state"] = STATE_RUINED
	elif n >= WORSEN_AFTER_NEGLECT:
		st["state"] = STATE_WORSENED

## 那些"因为你不去而正在变坏"的地点（征兆预警用，设计书 §2.2.2）
## 返回 [{id, name, state, next}]，next 是再放着不管会变成什么
func threatened_places() -> Array:
	var out: Array = []
	for info in all_places():
		var st := str(info.get("state", STATE_INTACT))
		if st == STATE_RUINED or bool(info.get("cleared", false)):
			continue
		var n := int(info.get("neglect", 0))
		if n <= 0:
			continue
		var next := ""
		if n + 1 >= RUIN_AFTER_NEGLECT:
			next = "废墟"
		elif n + 1 >= WORSEN_AFTER_NEGLECT:
			next = "恶化"
		if next != "":
			out.append({
				"id": str(info.get("id", "")),
				"name": str(info.get("name", "")),
				"state": st,
				"next": next,
			})
	return out

# ==================================================================
# 生成遭遇（替代 run_generator 的一次性路线）
# ==================================================================

## 为某地点造一次"这次的遭遇"。
## 和 run_generator 的区别：只造**这一段**，不预生成整条路线。
## 所以玩家每次进去内容略有不同，但地点本身是同一个、状态是持久的。
func _build_encounter(area_id: String) -> Dictionary:
	var def := _def_of(area_id)
	if def.is_empty():
		return {}
	var info := place_info(area_id)
	var state := str(info.get("state", STATE_INTACT))

	# 地点状态直接影响难度（恶化 = 敌人更强，废墟 = 没活人只剩搜刮）
	var hp_mult := float(info.get("hp_mult", 1.0))
	var dmg_mult := float(info.get("damage_mult", 1.0))
	match state:
		STATE_WORSENED:
			hp_mult *= 1.25
			dmg_mult *= 1.2
		STATE_RUINED:
			hp_mult *= 1.4
			dmg_mult *= 1.35

	var seg := SegmentData.new()
	seg.area_id = area_id
	seg.area_name = str(info.get("name", area_id))
	seg.index = int(info.get("visits", 0))
	seg.hp_mult = hp_mult
	seg.damage_mult = dmg_mult
	seg.layout = str(def.get("layout", "open"))
	# 种子用 world_step + 地点 hash：同一步同地点结果一致，但不同趟不同
	seg.layout_seed = int(world_step * 7919 + area_id.hash())

	# 废墟只有拾取段（人没了，只剩东西）
	if state == STATE_RUINED:
		seg.segment_type = SegmentData.TYPE_PICKUP
		_fill_pickup(seg, def)
	elif state == STATE_CLEARED:
		# 已清剿：再来只有零星补给，没有战斗
		seg.segment_type = SegmentData.TYPE_PICKUP
		_fill_pickup(seg, def)
	else:
		seg.segment_type = SegmentData.TYPE_COMBAT
		_fill_combat(seg, def, state)

	var d := seg.to_dict()
	# segment.to_dict() 的键是 "type"（不是 segment_type），battle 读的也是它。
	# 补上"这一次探索"的元信息，battle 用来决定战后怎么结算。
	d["segment_type"] = seg.segment_type
	d["world_step"] = world_step
	d["area_state"] = state
	d["segment_index"] = 0
	return d

func _fill_combat(seg: SegmentData, area_def: Dictionary, state: String) -> void:
	var pool := _templates_of(area_def, "combat_templates", ["E1"])
	seg.template = str(pool[absi(seg.layout_seed) % pool.size()])
	var tpl := _combat_template(seg.template)
	var e = tpl.get("elements", {})
	if typeof(e) == TYPE_DICTIONARY:
		seg.elements = (e as Dictionary).duplicate(true)
	seg.enemies = _roll_enemies(area_def, tpl, state)

func _fill_pickup(seg: SegmentData, area_def: Dictionary) -> void:
	var pool := _templates_of(area_def, "pickup_templates", ["P1", "P2", "P3"])
	seg.template = str(pool[absi(seg.layout_seed) % pool.size()])
	var tpl := _pickup_template(seg.template)
	var e = tpl.get("elements", {})
	if typeof(e) == TYPE_DICTIONARY:
		seg.elements = (e as Dictionary).duplicate(true)
	seg.enemies = []
	seg.reward = str(tpl.get("reward", "material"))
	var rc = tpl.get("reward_count", [1, 1])
	if typeof(rc) == TYPE_ARRAY and (rc as Array).size() >= 2:
		seg.reward_count = [int(rc[0]), int(rc[1])]
	else:
		seg.reward_count = [1, 1]

func _roll_enemies(area_def: Dictionary, tpl: Dictionary, state: String) -> Array:
	var out: Array = []
	var slots = tpl.get("slots", [])
	var repeat := maxi(1, int(tpl.get("repeat", 1)))
	# 恶化/废墟的地方敌人更多（事情烂掉了，涌进来的人也多）
	if state == STATE_WORSENED:
		repeat += 1
	if typeof(slots) == TYPE_ARRAY:
		for _batch in repeat:
			for slot in slots:
				var slot_name := "melee"
				if typeof(slot) == TYPE_DICTIONARY:
					slot_name = str((slot as Dictionary).get("slot", "melee"))
				out.append(_stat_enemy(area_def, _pick_enemy_type(area_def, slot_name)))
	var bonus := int(area_def.get("enemy_bonus", 0))
	for _i in bonus:
		out.append(_stat_enemy(area_def, _pick_enemy_type(area_def, "melee")))
	return out

func _pick_enemy_type(area_def: Dictionary, slot: String) -> String:
	var roster = area_def.get("roster", {})
	var pool: Array = []
	if typeof(roster) == TYPE_DICTIONARY:
		var r: Dictionary = roster
		var arr = r.get(slot, null)
		if typeof(arr) == TYPE_ARRAY and not (arr as Array).is_empty():
			pool = arr as Array
		else:
			var melee = r.get("melee", [])
			if typeof(melee) == TYPE_ARRAY:
				pool = melee as Array
	if pool.is_empty():
		return "bandit"
	var total := 0
	for p in pool:
		if typeof(p) == TYPE_DICTIONARY:
			total += maxi(1, int((p as Dictionary).get("weight", 1)))
	if total <= 0:
		return "bandit"
	var roll := int(absi(world_step * 31 + area_def.hash()) % total) + 1
	var acc := 0
	for p in pool:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var pd: Dictionary = p
		acc += maxi(1, int(pd.get("weight", 1)))
		if roll <= acc:
			return str(pd.get("type", "bandit"))
	return "bandit"

func _stat_enemy(area_def: Dictionary, type_id: String) -> Dictionary:
	var base := _enemy_base(type_id)
	var hp_mult := float(area_def.get("hp_mult", 1.0))
	var dmg_mult := float(area_def.get("damage_mult", 1.0))
	var base_hp := int(base.get("hp", 3))
	var base_dmg := int(base.get("damage", 1))
	return {
		"type": type_id,
		"name": str(base.get("name", type_id)),
		"kind": str(base.get("kind", "melee")),
		"hp": maxi(1, int(round(float(base_hp) * hp_mult))),
		"damage": maxi(1, int(round(float(base_dmg) * dmg_mult))),
		"speed": int(base.get("speed", 74)),
		"guard_max": int(base.get("guard_max", 10)),
		"base_hp": base_hp,
		"hp_mult": hp_mult,
		"damage_mult": dmg_mult,
	}

# ==================================================================
# 数据读取小工具
# ==================================================================

func _def_of(area_id: String) -> Dictionary:
	for d in area_defs:
		if typeof(d) == TYPE_DICTIONARY and str((d as Dictionary).get("id", "")) == area_id:
			return d
	return {}

func _templates_of(area_def: Dictionary, key: String, fallback: Array) -> Array:
	var arr = area_def.get(key, null)
	if typeof(arr) == TYPE_ARRAY and not (arr as Array).is_empty():
		return arr as Array
	return fallback

func _combat_template(id: String) -> Dictionary:
	var tpls = encounters.get("combat_templates", {})
	if typeof(tpls) == TYPE_DICTIONARY:
		var t = (tpls as Dictionary).get(id, {})
		if typeof(t) == TYPE_DICTIONARY:
			return t
	return {}

func _pickup_template(id: String) -> Dictionary:
	var tpls = encounters.get("pickup_templates", {})
	if typeof(tpls) == TYPE_DICTIONARY:
		var t = (tpls as Dictionary).get(id, {})
		if typeof(t) == TYPE_DICTIONARY:
			return t
	return {}

func _enemy_base(type_id: String) -> Dictionary:
	var all = encounters.get("enemies", {})
	if typeof(all) == TYPE_DICTIONARY:
		var e = (all as Dictionary).get(type_id, {})
		if typeof(e) == TYPE_DICTIONARY:
			return e
	return {}

# ==================================================================
# 存档
# ==================================================================

func to_dict() -> Dictionary:
	return {
		"current_area_id": current_area_id,
		"world_step": world_step,
		"visited_order": visited_order.duplicate(),
		"places": places.duplicate(true),
	}

func from_dict(d: Dictionary) -> void:
	if d.is_empty():
		return
	current_area_id = str(d.get("current_area_id", ""))
	world_step = int(d.get("world_step", 0))
	visited_order.clear()
	for v in d.get("visited_order", []):
		visited_order.append(str(v))
	var p = d.get("places", {})
	if typeof(p) == TYPE_DICTIONARY:
		# 【坑】不要整体替换 —— 新版本可能加了新地点，
		# 整体替换会让新地点没有状态记录。逐个合并。
		for k in (p as Dictionary).keys():
			var v = (p as Dictionary)[k]
			if typeof(v) == TYPE_DICTIONARY:
				places[str(k)] = (v as Dictionary).duplicate(true)
	_ensure_places()
