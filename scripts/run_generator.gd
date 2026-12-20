## 路线生成器（RunGenerator）：整局路线 = 地点序列 × 每地点片段序列
## 依据：docs/关卡与遭遇设计规格.md §6（生成算法）、§9（M1 最小实现）
##
## M1 范围（规格 §9）：
##   - 地点：3 个（城郊 → 旧城 → 山道），线性，不做分支
##   - 片段：每地点 3 个，共 9 个
##   - 片段类型：只做「战斗」「拾取」
##   - 敌人组合：E1–E4（数据里另含 P1–P3 拾取模板）
##
## 确定性（规格 §6.3）：同 seed 同结果。全部随机走一个显式 set seed 的
## RandomNumberGenerator，且生成顺序固定（地点按 order、片段按下标），
## 不依赖任何全局 randf()/randi()，因此不受外部调用干扰。
##
## 纯数据层（RefCounted）：不进场景树。消费方是 battle.gd（读 GameState meta）。
extends RefCounted

const AreaData := preload("res://scripts/area.gd")
const SegmentData := preload("res://scripts/segment.gd")

const AREAS_FILE := "areas.json"
const ENCOUNTERS_FILE := "encounters.json"
const DEFAULT_SEGMENTS_PER_AREA := 3
const DEFAULT_WEIGHTS := {"combat": 50, "pickup": 15}

# ---- 成员变量集中声明 ----
var run_seed: int = 0
var areas: Array = []                        # Array[AreaData]，按线索顺序
var segments_per_area: int = DEFAULT_SEGMENTS_PER_AREA
var segment_weights: Dictionary = {}         # {type: weight}
var areas_def: Array = []                    # areas.json 原始定义
var encounters: Dictionary = {}              # encounters.json 全文
var _rng: RandomNumberGenerator = null
var _recent_combat_templates: Array = []     # 最近用过的战斗模板（§6.3 不重复最近 2 次）
var _reinforce_defs: Dictionary = {}         # area_id -> {"enemies":[基础敌人], "elite":{...}, "waves":N}

## 2026-12-15 波次补强：每个地点战斗段在模板基础敌人之外再加若干波增援，
## 让一场战斗从十几秒拉长到 1–2 分钟、并出现精英。数据表见 data/areas.json 的 reinforce 字段。
const DEFAULT_REINFORCE := {
	"suburb": {"waves": 1, "elite": true},
	"oldtown": {"waves": 1, "elite": true},
	"mountain": {"waves": 1, "elite": true},
	"ferry": {"waves": 1, "elite": true},
	"farside": {"waves": 1, "elite": true},
	"home": {"waves": 2, "elite": true},
}

# ---------------- 对外主接口 ----------------

## 生成整局路线。同 seed → 完全相同的结构（含敌人、元素、layout_seed）。
## 返回 to_dict() 的结构，便于直接存档或断言。
func generate_run(seed_value: int = 0) -> Dictionary:
	run_seed = seed_value
	_rng = RandomNumberGenerator.new()
	_rng.seed = seed_value
	_load_defs()

	areas.clear()
	_recent_combat_templates.clear()
	_reinforce_defs.clear()
	for area_def in areas_def:
		if typeof(area_def) == TYPE_DICTIONARY:
			_reinforce_defs[str((area_def as Dictionary).get("id", ""))] = (area_def as Dictionary).get("reinforce", null)

	for area_def in areas_def:
		if typeof(area_def) != TYPE_DICTIONARY:
			continue
		areas.append(_build_area(area_def))

	return to_dict()

## 规格 §6.2 的存档结构
func to_dict() -> Dictionary:
	var arr: Array = []
	for a in areas:
		if a != null:
			arr.append(a.to_dict())
	return {
		"run_seed": run_seed,
		"segments_per_area": segments_per_area,
		"areas": arr,
	}

func from_dict(d: Dictionary) -> void:
	run_seed = int(d.get("run_seed", 0))
	segments_per_area = int(d.get("segments_per_area", DEFAULT_SEGMENTS_PER_AREA))
	areas.clear()
	var arr = d.get("areas", [])
	if typeof(arr) != TYPE_ARRAY:
		return
	for ad in arr:
		if typeof(ad) != TYPE_DICTIONARY:
			continue
		var a := AreaData.new()
		a.from_dict(ad)
		areas.append(a)

# ---------------- 便捷查询 / 推进 ----------------

func total_segments() -> int:
	var n := 0
	for a in areas:
		n += a.segments.size()
	return n

func all_segments() -> Array:
	var out: Array = []
	for a in areas:
		for s in a.segments:
			out.append(s)
	return out

func area_by_id(id: String) -> AreaData:
	for a in areas:
		if a.area_id == id:
			return a
	return null

## 第一个未走完的地点下标；全部走完返回 -1
func current_area_index() -> int:
	for i in areas.size():
		if not areas[i].is_finished():
			return i
	return -1

func current_segment() -> SegmentData:
	var i := current_area_index()
	if i < 0:
		return null
	return areas[i].current_segment()

func is_finished() -> bool:
	return current_area_index() < 0

## 当前推进到的位置（供小地图高亮）。都从 0 起。
## 已经走完时返回 -1，调用方据此判断"这一局结束了"。
func position() -> Dictionary:
	var ai := current_area_index()
	if ai < 0:
		return {"area": -1, "segment": -1}
	var si := 0
	if ai < areas.size():
		var a = areas[ai]
		if a != null:
			si = a.current_index()
	return {"area": ai, "segment": si}

## 把当前片段写成「当前遭遇」塞进 GameState（用 meta，不改 game_state.gd），
## 随后 battle.gd 的 _load_level_config() 就会走遭遇分支。
func push_current_encounter() -> Dictionary:
	var i := current_area_index()
	if i < 0:
		return {}
	return areas[i].push_current_encounter()

## 当前片段完成 → 该地点前进一步
func advance_current_segment() -> void:
	var i := current_area_index()
	if i < 0:
		return
	areas[i].advance_segment()

# ---------------- 数据装载 ----------------

func _load_defs() -> void:
	areas_def = []
	encounters = {}
	segment_weights = DEFAULT_WEIGHTS.duplicate()
	segments_per_area = DEFAULT_SEGMENTS_PER_AREA

	var ad = DataLoader.load_json(AREAS_FILE)
	if typeof(ad) == TYPE_DICTIONARY:
		var adict: Dictionary = ad
		var arr = adict.get("areas", [])
		if typeof(arr) == TYPE_ARRAY:
			areas_def = (arr as Array).duplicate(true)
		segments_per_area = int(adict.get("segments_per_area", DEFAULT_SEGMENTS_PER_AREA))
		var w = adict.get("segment_weights", null)
		if typeof(w) == TYPE_DICTIONARY and not (w as Dictionary).is_empty():
			segment_weights = (w as Dictionary).duplicate(true)

	var ed = DataLoader.load_json(ENCOUNTERS_FILE)
	if typeof(ed) == TYPE_DICTIONARY:
		encounters = ed

# ---------------- 地点 / 片段生成 ----------------

func _build_area(area_def: Dictionary) -> AreaData:
	var area := AreaData.new()
	area.area_id = str(area_def.get("id", ""))
	area.area_name = str(area_def.get("name", area.area_id))
	area.order = int(area_def.get("order", 0))
	area.hp_mult = float(area_def.get("hp_mult", 1.0))
	area.damage_mult = float(area_def.get("damage_mult", 1.0))

	var prev_type := ""
	for i in segments_per_area:
		var seg := _build_segment(area_def, area, i, prev_type)
		area.add_segment(seg)
		prev_type = seg.segment_type
	return area

func _build_segment(area_def: Dictionary, area: AreaData, index: int, prev_type: String) -> SegmentData:
	var seg := SegmentData.new()
	seg.area_id = area.area_id
	seg.area_name = area.area_name
	seg.index = index
	seg.hp_mult = area.hp_mult
	seg.damage_mult = area.damage_mult
	seg.layout = str(area_def.get("layout", "open"))
	seg.layout_seed = _rng.randi()

	# 首片段必为战斗（热闹的入场，规格 §3.3）
	if index == 0:
		seg.segment_type = SegmentData.TYPE_COMBAT
	else:
		seg.segment_type = _pick_segment_type(prev_type)

	if seg.segment_type == SegmentData.TYPE_COMBAT:
		_fill_combat(seg, area_def)
	else:
		_fill_pickup(seg, area_def)
	return seg

## 中段按权重随机；约束：不能连续 2 个拾取（规格 §3.3「不会闷」）
func _pick_segment_type(prev_type: String) -> String:
	if prev_type == SegmentData.TYPE_PICKUP:
		return SegmentData.TYPE_COMBAT
	var total := 0
	for k in segment_weights.keys():
		total += int(segment_weights[k])
	if total <= 0:
		return SegmentData.TYPE_COMBAT
	var roll := _rng.randi_range(1, total)
	var acc := 0
	for k in segment_weights.keys():
		acc += int(segment_weights[k])
		if roll <= acc:
			return str(k)
	return SegmentData.TYPE_COMBAT

## 战斗片段：按地点模板池选 E1–E4，再按地点敌人表掷出具体敌人
func _fill_combat(seg: SegmentData, area_def: Dictionary) -> void:
	seg.template = _pick_combat_template(area_def)
	var tpl := _combat_template(seg.template)
	seg.elements = _elements_of(tpl)
	seg.enemies = _roll_enemies(area_def, tpl)
	# 2026-12-15：按地点补强 —— 追加增援批次 + 每个战斗段 1 名精英（数据表 reinforce 开启时）
	_apply_reinforce(seg, area_def)
	_recent_combat_templates.append(seg.template)
	if _recent_combat_templates.size() > 2:
		_recent_combat_templates.pop_front()

func _pick_combat_template(area_def: Dictionary) -> String:
	var pool := _templates_of(area_def, "combat_templates", ["E1"])
	var candidates: Array = []
	for t in pool:
		var id := str(t)
		if not _recent_combat_templates.has(id):
			candidates.append(id)
	if candidates.is_empty():
		candidates = pool
	return str(candidates[_rng.randi_range(0, candidates.size() - 1)])

## 波次补强：增援敌人是同一地点 roster 掷出来的（按槽位），不会出现越级怪。
## 布局规则（确定性）：
##   设基础敌人 N 个（模板 slots×repeat+enemy_bonus）。把整场敌人切成 waves+1 批：
##   第 1 批 = 前 N-(waves) 个（开局压力），之后每批 = 从 roster 新掷的增援（每批 3~5 个，随地点段位增加）。
##   精英 = 每个地点在每个"非 Boss 战斗段"放 1 名（hp ×1.8、体积 ×1.18、紫名），标 elite:true；
##   地点为 home 时改为每段一名「头目」elite:true, boss:true（更强）。
##   2026-12-17：精英类型改为读地点数据里的 elite_type（每个地点指定一种，保证辨识度——原来从 melee roster 掷点，
##   城郊会掷出「精英·野狗」）；数据没写 elite_type 时仍回退到 melee roster 掷点（向后兼容旧数据/旧测试）。
##   最终敌人数组顺序即出场顺序；battle.gd 会按 batch 分组一批批放出来。
func _apply_reinforce(seg: SegmentData, area_def: Dictionary) -> void:
	var aid := str(area_def.get("id", ""))
	var cfg: Dictionary = DEFAULT_REINFORCE.get(aid, {"waves": 1, "elite_every": 2})
	var custom = _reinforce_defs.get(aid, null)
	if typeof(custom) == TYPE_DICTIONARY:
		cfg = custom
	var waves := maxi(0, int(cfg.get("waves", 1)))
	if seg.enemies.is_empty():
		return
	# 第 1 批：基础敌人里留到后面的一部分挪进增援批次，保证第 1 批不至于一次全出来
	var base_count := seg.enemies.size()
	var first_batch_size := maxi(1, base_count - waves)
	var batch_sizes: Array = []
	var remaining := base_count - first_batch_size
	for w in waves:
		# 每批 3~5 个新掷的增援；后段地点多一点（home 双波次）
		var n := 3 + (1 if aid in ["ferry", "farside"] else 0)
		batch_sizes.append(n)
	# 把敌人按批次切开，标记 batch / elite
	var out: Array = []
	for i in base_count:
		var e: Dictionary = seg.enemies[i]
		e["batch"] = 0 if i < first_batch_size else 1 + ((i - first_batch_size) % maxi(1, waves))
		e["elite"] = false
		out.append(e)
	# 增援：按 roster 掷，放在后面批次
	var elite_wave := maxi(0, waves - 1)
	for w in waves:
		var batch_no := w + 1
		var n: int = batch_sizes[w]
		for j in n:
			var slot_name := "melee"
			if w % 2 == 1 and j == 0:
				slot_name = "ranged"
			var etype := _pick_enemy_type(area_def, slot_name)
			var st := _stat_enemy(area_def, etype)
			st["batch"] = batch_no
			st["elite"] = false
			out.append(st)
	# 精英：插在尾批最后压轴，每地点战斗段 1 名（数据表 elite:true 时）
	if base_count >= 2 and bool(cfg.get("elite", true)):
		# 2026-12-17：优先用地点数据指定的 elite_type（必须是存在的敌人类型）；没有则回退 melee roster 掷点。
		# 注意：无论是否指定 elite_type 都先掷一次（结果只在缺省时使用）——保持随机数消耗序列与旧版一致，
		# 这样同 seed 生成的整局路线（段类型/模板/敌人）除精英类型外完全不变（既有固定 seed 的测试/回放不受影响）。
		var rolled_elite := _pick_enemy_type(area_def, "melee")
		var elite_type_id := ""
		var want_elite := str(area_def.get("elite_type", ""))
		if want_elite != "" and not _enemy_base(want_elite).is_empty():
			elite_type_id = want_elite
		else:
			elite_type_id = rolled_elite
		var elite := _stat_enemy(area_def, elite_type_id)
		elite["elite"] = true
		elite["batch"] = maxi(1, elite_wave + 1)
		elite["boss"] = (aid == "home")
		elite["name"] = "头目·" + str(elite.get("name", elite_type_id)) if aid == "home" else "精英·" + str(elite.get("name", elite_type_id))
		elite["hp"] = int(round(float(elite.get("hp", 3)) * (2.4 if aid == "home" else 1.8)))
		elite["max_hp"] = elite["hp"]
		elite["guard_max"] = int(round(float(elite.get("guard_max", 10)) * 1.5))
		out.append(elite)
	seg.enemies = out

## 拾取片段：P1 宝箱武器 / P2 宝箱道具 / P3 材料堆
func _fill_pickup(seg: SegmentData, area_def: Dictionary) -> void:
	var pool := _templates_of(area_def, "pickup_templates", ["P1", "P2", "P3"])
	seg.template = str(pool[_rng.randi_range(0, pool.size() - 1)])
	var tpl := _pickup_template(seg.template)
	seg.elements = _elements_of(tpl)
	seg.enemies = []
	seg.reward = str(tpl.get("reward", "material"))
	var rc = tpl.get("reward_count", [1, 1])
	if typeof(rc) == TYPE_ARRAY and (rc as Array).size() >= 2:
		seg.reward_count = [int(rc[0]), int(rc[1])]
	else:
		seg.reward_count = [1, 1]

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

func _elements_of(tpl: Dictionary) -> Dictionary:
	var e = tpl.get("elements", {})
	if typeof(e) == TYPE_DICTIONARY:
		return (e as Dictionary).duplicate(true)
	return {}

# ---------------- 敌人掷点 ----------------

## 按模板 slots 逐个掷敌人；locations 的 enemy_bonus 追加近战（规格 §7.1 山道 3–4 人）
## M1 调优：模板的 repeat 表示同组合重复几批，用于提升敌人密度（割草感）。
##   实际敌人数 = slots.size() × repeat + enemy_bonus
##   分批只影响数量，种类仍按 roster 加权掷，因此同一模板每批可能不同。
func _roll_enemies(area_def: Dictionary, tpl: Dictionary) -> Array:
	var out: Array = []
	var slots = tpl.get("slots", [])
	var repeat := maxi(1, int(tpl.get("repeat", 1)))
	if typeof(slots) == TYPE_ARRAY:
		for _batch in repeat:
			for slot in slots:
				var slot_name := "melee"
				var fixed_type := ""
				if typeof(slot) == TYPE_DICTIONARY:
					slot_name = str((slot as Dictionary).get("slot", "melee"))
					fixed_type = str((slot as Dictionary).get("type", ""))
				# 2026-12-15：模板里写死的 type（shield/bomber/healer 等特殊兵种）优先于 roster 抽签。
				# 原来这里只读 slot、忽略了 type，导致 E8/E10/E11/E12 指定的盾兵/自爆兵/治疗兵
				# 永远不会出现在实战里（六种行为只存在于单测中）。
				var picked := fixed_type if fixed_type != "" else _pick_enemy_type(area_def, slot_name)
				out.append(_stat_enemy(area_def, picked))

	var bonus := int(area_def.get("enemy_bonus", 0))
	for _i in bonus:
		out.append(_stat_enemy(area_def, _pick_enemy_type(area_def, "melee")))
	return out

## 按地点 roster 加权掷一个敌人类型 id；该 slot 为空时退回 melee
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

	var roll := _rng.randi_range(1, total)
	var acc := 0
	for p in pool:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var pd: Dictionary = p
		acc += maxi(1, int(pd.get("weight", 1)))
		if roll <= acc:
			return str(pd.get("type", "bandit"))
	return "bandit"

## 基础数值 × 地点倍率（数值表 §2.3：实际 HP = 基础 HP × 倍率，四舍五入取整）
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

func _enemy_base(type_id: String) -> Dictionary:
	var all = encounters.get("enemies", {})
	if typeof(all) == TYPE_DICTIONARY:
		var d: Dictionary = all
		var e = d.get(type_id, {})
		if typeof(e) == TYPE_DICTIONARY:
			return e
	return {}
