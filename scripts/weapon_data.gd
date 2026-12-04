## 武器数据（M1-A · 开发总纲 §5 · 数值表 §3）
##
## 职责：加载 data/weapons.json，提供
##   查询：get_weapon(id) / get_all() / get_quality(...) / get_affix(...) / get_mechanic(...)
##   抽奖：roll_random()（按品质概率 60/38/2 抽）
##   数值：calc_damage()（基础 × 品质倍率，向下取整、最低 1）/ attack_times()（攻速 → 攻击帧时长）
##   词条：has_affix() / get_affix_value() / get_affix_params() / has_mechanic() / get_mechanic_params()
##
## 设计说明：
##   · 全局无状态，静态缓存。任何脚本可直接 `WeaponData.get_weapon("machete")`，无需 autoload。
##   · 读盘失败/JSON 损坏时退回内置兜底表（4 武器 × 3 品质仍可用），保证游戏永不因武器数据崩溃。
##   · 武器实例（instance）是"武器 × 品质 × 词条 × 传世机制"的一份完整快照，Dictionary，可 duplicate()。
extends RefCounted

const DATA_PATH := "res://data/weapons.json"

## 兜底：没装备武器时用柴刀粗制（数值表 §3.1 / §3.2）
const DEFAULT_WEAPON_ID := "machete"
const DEFAULT_QUALITY_ID := "rough"

## 攻速基准：柴刀 attack_speed = 1.0 对应这三段攻击帧（合计 0.23s，当前快节奏基线，不许改回慢速）。
## 实际帧时长 = 基准帧 ÷ (武器攻速 × 词条/机制加成)。
const BASE_WINDUP := 0.04
const BASE_ACTIVE := 0.07
const BASE_RECOVER := 0.07
const BASE_TOTAL := BASE_WINDUP + BASE_ACTIVE + BASE_RECOVER

## 品质颜色（首版 3 档：白/蓝/金）
const COLOR_ROUGH := Color(0.91, 0.91, 0.91, 1.0)
const COLOR_FINE := Color(0.29, 0.62, 1.0, 1.0)
const COLOR_LEGEND := Color(1.0, 0.82, 0.29, 1.0)

# ---- 静态缓存（一次性加载）----
static var _loaded := false
static var _weapons: Dictionary = {}        # weapon_id -> 基础武器 dict
static var _weapon_order: Array = []        # ["machete", "staff", ...]
static var _qualities: Dictionary = {}      # quality_id -> 品质 dict
static var _quality_order: Array = []
static var _affixes: Dictionary = {}        # affix_id -> 词条 dict
static var _affix_order: Array = []
static var _mechanics: Dictionary = {}      # mechanic_id -> 传世机制 dict
static var _mechanic_order: Array = []
static var _instances: Dictionary = {}      # instance_id -> 武器实例 dict（4 × 3 = 12）
static var _instance_order: Array = []

# ------------------------------------------------------------------
# 加载
# ------------------------------------------------------------------
## 幂等加载；失败自动退回兜底表（不抛错、不崩）
static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_weapons.clear()
	_weapon_order.clear()
	_qualities.clear()
	_quality_order.clear()
	_affixes.clear()
	_affix_order.clear()
	_mechanics.clear()
	_mechanic_order.clear()
	_instances.clear()
	_instance_order.clear()

	var parsed: Variant = _read_json(DATA_PATH)
	if typeof(parsed) != TYPE_DICTIONARY or (parsed as Dictionary).is_empty():
		_build_fallback()
		_rebuild_instances()
		return

	var root: Dictionary = parsed
	_ingest_qualities(root.get("qualities", []))
	_ingest_weapons(root.get("weapons", []))
	_ingest_affixes(root.get("affixes", []))
	_ingest_mechanics(root.get("legendary_mechanics", []))

	# 数据不完整（比如只写了武器没写品质）→ 用兜底补齐，绝不让上层拿到空表
	if _weapons.is_empty() or _qualities.is_empty() or _affixes.is_empty():
		_build_fallback()
	_rebuild_instances()

static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return JSON.parse_string(text)

static func _ingest_qualities(raw: Variant) -> void:
	if typeof(raw) != TYPE_ARRAY:
		return
	for q in raw:
		if typeof(q) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = q
		var id := str(d.get("id", ""))
		if id == "":
			continue
		_qualities[id] = {
			"id": id,
			"name": str(d.get("name", id)),
			"color": str(d.get("color", "#e8e8e8")),
			"damage_mult": float(d.get("damage_mult", 1.0)),
			"affix_min": int(d.get("affix_min", 0)),
			"affix_max": int(d.get("affix_max", 0)),
			"allow_affix": bool(d.get("allow_affix", true)),
			"weight": float(d.get("weight", 1.0)),
			"desc": str(d.get("desc", "")),
		}
		_quality_order.append(id)

static func _ingest_weapons(raw: Variant) -> void:
	if typeof(raw) != TYPE_ARRAY:
		return
	for w in raw:
		if typeof(w) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = w
		var id := str(d.get("id", ""))
		if id == "":
			continue
		_weapons[id] = {
			"id": id,
			"name": str(d.get("name", id)),
			"damage": maxi(1, int(d.get("damage", 1))),
			"attack_speed": maxf(0.05, float(d.get("attack_speed", 1.0))),
			"range": float(d.get("range", 52.0)),
			"half_arc": float(d.get("half_arc", 1.0)),
			"guard_mult": float(d.get("guard_mult", 1.0)),
			"block_reduction": clampf(float(d.get("block_reduction", 0.15)), 0.0, 1.0),
			"execute_mult": float(d.get("execute_mult", 1.0)),
			"desc": str(d.get("desc", "")),
			# special：可选字段，标记独特机制（双匕连击+2 / 长枪冲刺加成 / 投石索发弹丸）
			# 没有这个字段的武器（前 4 把）为空串，行为不变。
			"special": str(d.get("special", "")),
		}
		_weapon_order.append(id)

static func _ingest_affixes(raw: Variant) -> void:
	if typeof(raw) != TYPE_ARRAY:
		return
	for a in raw:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = a
		var id := str(d.get("id", ""))
		if id == "":
			continue
		_affixes[id] = {
			"id": id,
			"name": str(d.get("name", id)),
			"desc": str(d.get("desc", "")),
			"params": d.get("params", {}),
		}
		_affix_order.append(id)

static func _ingest_mechanics(raw: Variant) -> void:
	if typeof(raw) != TYPE_ARRAY:
		return
	for m in raw:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = m
		var id := str(d.get("id", ""))
		if id == "":
			continue
		_mechanics[id] = {
			"id": id,
			"name": str(d.get("name", id)),
			"desc": str(d.get("desc", "")),
			"params": d.get("params", {}),
		}
		_mechanic_order.append(id)

## 读盘失败时的内置兜底（与 data/weapons.json 保持一致）
static func _build_fallback() -> void:
	if not _qualities.is_empty() and not _weapons.is_empty():
		return
	_qualities.clear()
	_quality_order.clear()
	_weapons.clear()
	_weapon_order.clear()
	_affixes.clear()
	_affix_order.clear()
	_mechanics.clear()
	_mechanic_order.clear()

	var qs := [
		{"id": "rough", "name": "粗制", "color": "#e8e8e8", "damage_mult": 1.0,
			"affix_min": 0, "affix_max": 0, "allow_affix": true, "weight": 60.0},
		{"id": "fine", "name": "优良", "color": "#4a9eff", "damage_mult": 1.35,
			"affix_min": 1, "affix_max": 2, "allow_affix": true, "weight": 38.0},
		{"id": "legend", "name": "传世", "color": "#ffd24a", "damage_mult": 1.9,
			"affix_min": 0, "affix_max": 0, "allow_affix": false, "weight": 2.0},
	]
	for q in qs:
		var d: Dictionary = q
		_qualities[str(d["id"])] = {
			"id": str(d["id"]), "name": str(d["name"]), "color": str(d["color"]),
			"damage_mult": float(d["damage_mult"]), "affix_min": int(d["affix_min"]),
			"affix_max": int(d["affix_max"]), "allow_affix": bool(d["allow_affix"]),
			"weight": float(d["weight"]), "desc": "",
		}
		_quality_order.append(str(d["id"]))

	var ws := [
		{"id": "machete", "name": "柴刀", "damage": 2, "attack_speed": 1.0, "range": 52.0,
			"half_arc": 1.15, "guard_mult": 1.0, "block_reduction": 0.15, "execute_mult": 1.0},
		{"id": "staff", "name": "长棍", "damage": 3, "attack_speed": 0.75, "range": 78.0,
			"half_arc": 0.9, "guard_mult": 1.5, "block_reduction": 0.15, "execute_mult": 1.0},
		{"id": "iron_ruler", "name": "铁尺", "damage": 1, "attack_speed": 0.9, "range": 46.0,
			"half_arc": 1.0, "guard_mult": 1.0, "block_reduction": 0.05, "execute_mult": 1.0},
		{"id": "cleaver", "name": "砍刀", "damage": 4, "attack_speed": 0.6, "range": 58.0,
			"half_arc": 1.3, "guard_mult": 1.0, "block_reduction": 0.15, "execute_mult": 2.0},
	]
	for w in ws:
		var d2: Dictionary = w
		_weapons[str(d2["id"])] = {
			"id": str(d2["id"]), "name": str(d2["name"]), "damage": int(d2["damage"]),
			"attack_speed": float(d2["attack_speed"]), "range": float(d2["range"]),
			"half_arc": float(d2["half_arc"]), "guard_mult": float(d2["guard_mult"]),
			"block_reduction": float(d2["block_reduction"]),
			"execute_mult": float(d2["execute_mult"]), "desc": "",
		}
		_weapon_order.append(str(d2["id"]))

	var as_ := [
		{"id": "bleed", "name": "流血", "desc": "命中后 2 秒持续伤害（每秒 1）",
			"params": {"ticks": 2, "interval": 1.0, "damage": 1}},
		{"id": "combo_power", "name": "连击加攻", "desc": "连击每 5 段 +1 伤害",
			"params": {"per": 5, "damage": 1}},
		{"id": "armor_break", "name": "破甲", "desc": "破防值累积 ×1.5",
			"params": {"mult": 1.5}},
		{"id": "widen", "name": "范围扩大", "desc": "扇形 +0.2 rad",
			"params": {"arc_add": 0.2}},
		{"id": "haste", "name": "攻速提升", "desc": "攻速 +15%",
			"params": {"speed_mult": 1.15}},
		{"id": "exec_heal", "name": "处决回血", "desc": "处决回复 2 HP",
			"params": {"heal": 2}},
		{"id": "dash_damage", "name": "冲刺伤害", "desc": "冲刺路径造成 1 伤害",
			"params": {"damage": 1, "radius": 18.0}},
		{"id": "shock", "name": "电击", "desc": "命中 15% 概率麻痹 0.5s",
			"params": {"chance": 0.15, "stun_time": 0.5}},
	]
	for a in as_:
		var d3: Dictionary = a
		_affixes[str(d3["id"])] = {
			"id": str(d3["id"]), "name": str(d3["name"]), "desc": str(d3["desc"]),
			"params": d3["params"],
		}
		_affix_order.append(str(d3["id"]))

	var ms := [
		{"id": "exec_reset", "name": "处决重置", "desc": "每次处决重置技能 CD", "params": {}},
		{"id": "crit_window", "name": "暴击窗口", "desc": "完美格挡后 2 秒内攻击必定暴击（×2）",
			"params": {"window": 2.0, "mult": 2.0}},
		{"id": "last_stand", "name": "背水", "desc": "HP ≤ 2 时伤害 ×3",
			"params": {"hp_threshold": 2, "mult": 3.0}},
		{"id": "rage", "name": "狂怒", "desc": "连击 20 段后攻速 +50%",
			"params": {"combo_threshold": 20, "speed_mult": 1.5}},
	]
	for m in ms:
		var d4: Dictionary = m
		_mechanics[str(d4["id"])] = {
			"id": str(d4["id"]), "name": str(d4["name"]), "desc": str(d4["desc"]),
			"params": d4["params"],
		}
		_mechanic_order.append(str(d4["id"]))

## 生成 4 武器 × 3 品质 = 12 个目录实例（传世各自固定一种机制，优良各配示例词条）
static func _rebuild_instances() -> void:
	_instances.clear()
	_instance_order.clear()
	if _weapons.is_empty() or _qualities.is_empty():
		return
	# 传世机制按武器顺序循环分配：柴刀=处决重置 / 长棍=暴击窗口 / 铁尺=背水 / 砍刀=狂怒
	var legend_pick := ["exec_reset", "crit_window", "last_stand", "rage"]
	# 优良示例词条（只用于目录展示；roll_random() 走真随机）
	var fine_sample := {
		"machete": ["bleed", "haste"],
		"staff": ["armor_break"],
		"iron_ruler": ["widen", "exec_heal"],
		"cleaver": ["shock", "combo_power"],
	}
	for i in _weapon_order.size():
		var wid := str(_weapon_order[i])
		for qid in _quality_order:
			var q: Dictionary = _qualities[qid]
			var affixes: Array = []
			var mech_id := ""
			if bool(q.get("allow_affix", true)):
				if int(q.get("affix_min", 0)) > 0:
					var sample: Array = fine_sample.get(wid, [])
					affixes = sample.duplicate()
			elif not _mechanic_order.is_empty():
				mech_id = str(legend_pick[i % legend_pick.size()])
				if not _mechanics.has(mech_id):
					mech_id = str(_mechanic_order[0])
			var inst := _compose(wid, str(qid), affixes, mech_id)
			_instances[str(inst["id"])] = inst
			_instance_order.append(str(inst["id"]))

# ------------------------------------------------------------------
# 组合 / 实例
# ------------------------------------------------------------------
## 把「基础武器 + 品质 + 词条 + 机制」拼成一个武器实例
static func _compose(weapon_id: String, quality_id: String, affix_ids: Array, mechanic_id: String) -> Dictionary:
	var base: Dictionary = _weapons.get(weapon_id, {})
	if base.is_empty():
		base = _weapons.get(DEFAULT_WEAPON_ID, {})
	if base.is_empty():
		return {}
	var qid := quality_id if _qualities.has(quality_id) else DEFAULT_QUALITY_ID
	var q: Dictionary = _qualities.get(qid, {})
	var wid := str(base.get("id", DEFAULT_WEAPON_ID))

	var picked: Array = []
	for a in affix_ids:
		var aid := str(a)
		if _affixes.has(aid) and not (aid in picked):
			picked.append(aid)

	var mech: Dictionary = {}
	if _mechanics.has(mechanic_id):
		mech = (_mechanics[mechanic_id] as Dictionary).duplicate(true)

	var dmg := int(base.get("damage", 1))
	var inst := {
		"id": "%s_%s" % [wid, qid],
		"weapon_id": wid,
		"quality_id": qid,
		"name": str(base.get("name", wid)),
		"quality_name": str(q.get("name", qid)),
		"color": str(q.get("color", "#e8e8e8")),
		"damage": dmg,
		"damage_mult": float(q.get("damage_mult", 1.0)),
		"final_damage": calc_damage(dmg, qid),
		"attack_speed": float(base.get("attack_speed", 1.0)),
		"range": float(base.get("range", 52.0)),
		"half_arc": float(base.get("half_arc", 1.0)),
		"guard_mult": float(base.get("guard_mult", 1.0)),
		"block_reduction": float(base.get("block_reduction", 0.15)),
		"execute_mult": float(base.get("execute_mult", 1.0)),
		"desc": str(base.get("desc", "")),
		"special": str(base.get("special", "")),   # "" 或 combo_plus_2 / dash_range_bonus / projectile
		"affixes": picked,          # [affix_id...]
		"mechanic": mech,           # {} 或 {id,name,desc,params}
	}
	return inst

## 手工造一把武器（测试/宝箱指定掉落用）
static func make_instance(weapon_id: String, quality_id: String,
		affix_ids: Array = [], mechanic_id: String = "") -> Dictionary:
	ensure_loaded()
	return _compose(weapon_id, quality_id, affix_ids, mechanic_id)

# ------------------------------------------------------------------
# 查询接口
# ------------------------------------------------------------------
## 全部 12 个目录实例（4 武器 × 3 品质）
static func get_all() -> Array:
	ensure_loaded()
	var out: Array = []
	for iid in _instance_order:
		out.append((_instances[iid] as Dictionary).duplicate(true))
	return out

## 全部 4 把基础武器（粗制基准数值）
static func get_all_base() -> Array:
	ensure_loaded()
	var out: Array = []
	for wid in _weapon_order:
		out.append((_weapons[wid] as Dictionary).duplicate(true))
	return out

static func get_all_qualities() -> Array:
	ensure_loaded()
	var out: Array = []
	for qid in _quality_order:
		out.append((_qualities[qid] as Dictionary).duplicate(true))
	return out

## 武器在目录里的序号（0 起）。找不到返回 -1。
## 供掉落物绘制"竖线数量"这类视觉区分使用——不要在外面临时写死武器列表，
## 否则新增武器时 find() 返回 -1，视觉上全部退化成同一个样子。
static func get_weapon_index(weapon_id: String) -> int:
	ensure_loaded()
	return _weapon_order.find(weapon_id)

static func get_all_affixes() -> Array:
	ensure_loaded()
	var out: Array = []
	for aid in _affix_order:
		out.append((_affixes[aid] as Dictionary).duplicate(true))
	return out

static func get_all_mechanics() -> Array:
	ensure_loaded()
	var out: Array = []
	for mid in _mechanic_order:
		out.append((_mechanics[mid] as Dictionary).duplicate(true))
	return out

## 按 id 取武器实例：
##   "machete_fine" → 优良柴刀实例；"machete" → 柴刀粗制实例；未知 id → 柴刀粗制（兜底不崩）
static func get_weapon(id: String) -> Dictionary:
	ensure_loaded()
	if _instances.has(id):
		return (_instances[id] as Dictionary).duplicate(true)
	# 也接受 "品质id:武器id" 或裸武器 id
	if _weapons.has(id):
		return _compose(id, DEFAULT_QUALITY_ID, [], "")
	if id.contains("_"):
		var parts := id.split("_")
		var qid := str(parts[parts.size() - 1])
		var wid := id.substr(0, id.length() - qid.length() - 1)
		if _weapons.has(wid) and _qualities.has(qid):
			return _compose(wid, qid, [], "")
	return default_weapon()

## 柴刀粗制（兜底武器）
static func default_weapon() -> Dictionary:
	ensure_loaded()
	var did := "%s_%s" % [DEFAULT_WEAPON_ID, DEFAULT_QUALITY_ID]
	if _instances.has(did):
		return (_instances[did] as Dictionary).duplicate(true)
	return _compose(DEFAULT_WEAPON_ID, DEFAULT_QUALITY_ID, [], "")

static func get_quality(id: String) -> Dictionary:
	ensure_loaded()
	if _qualities.has(id):
		return (_qualities[id] as Dictionary).duplicate(true)
	return {}

static func get_affix(id: String) -> Dictionary:
	ensure_loaded()
	if _affixes.has(id):
		return (_affixes[id] as Dictionary).duplicate(true)
	return {}

static func get_mechanic(id: String) -> Dictionary:
	ensure_loaded()
	if _mechanics.has(id):
		return (_mechanics[id] as Dictionary).duplicate(true)
	return {}

# ------------------------------------------------------------------
# 数值计算
# ------------------------------------------------------------------
## 实际伤害 = 基础伤害 × 品质倍率，向下取整，最低 1（数值表 §3.2）
static func calc_damage(base_damage: int, quality_id: String) -> int:
	ensure_loaded()
	var mult := 1.0
	if _qualities.has(quality_id):
		mult = float((_qualities[quality_id] as Dictionary).get("damage_mult", 1.0))
	var v := int(floor(float(maxi(1, base_damage)) * mult))
	return maxi(1, v)

## 攻速换算：返回 {speed, windup, active, recover, total}
## extra_speed_mult 供传世·狂怒这类临时攻速加成使用（1.0 = 无加成）
static func attack_times(weapon: Dictionary, extra_speed_mult: float = 1.0) -> Dictionary:
	var speed := maxf(0.05, float(weapon.get("attack_speed", 1.0)))
	# 词条「攻速提升」：攻速 +15%
	if has_affix(weapon, "haste"):
		speed *= float(get_affix_value(weapon, "haste", "speed_mult", 1.15))
	speed *= maxf(0.05, extra_speed_mult)
	var k := 1.0 / speed
	return {
		"speed": speed,
		"windup": BASE_WINDUP * k,
		"active": BASE_ACTIVE * k,
		"recover": BASE_RECOVER * k,
		"total": BASE_TOTAL * k,
	}

static func total_attack_time(weapon: Dictionary, extra_speed_mult: float = 1.0) -> float:
	return float(attack_times(weapon, extra_speed_mult).get("total", BASE_TOTAL))

## 品质颜色
static func quality_color(weapon: Dictionary) -> Color:
	var hex := str(weapon.get("color", ""))
	if hex.is_valid_html_color():
		return Color.html(hex)
	var qid := str(weapon.get("quality_id", DEFAULT_QUALITY_ID))
	match qid:
		"fine": return COLOR_FINE
		"legend": return COLOR_LEGEND
		_: return COLOR_ROUGH

## 展示名："优良·柴刀"
static func display_name(weapon: Dictionary) -> String:
	if weapon.is_empty():
		return "空手"
	return "%s·%s" % [str(weapon.get("quality_name", "")), str(weapon.get("name", ""))]

## 品质档位（0 粗制 / 1 优良 / 2 传世），用于比较
static func quality_rank(weapon: Dictionary) -> int:
	var order := ["rough", "fine", "legend"]
	return order.find(str(weapon.get("quality_id", DEFAULT_QUALITY_ID)))

## 粗略强弱分（双武器替换时比大小用）
static func power_score(weapon: Dictionary) -> int:
	if weapon.is_empty():
		return -1
	var s := int(weapon.get("final_damage", 1)) * 10
	var affixes: Array = weapon.get("affixes", [])
	s += affixes.size() * 2
	var mech: Variant = weapon.get("mechanic", {})
	if typeof(mech) == TYPE_DICTIONARY and not (mech as Dictionary).is_empty():
		s += 30
	return s

# ------------------------------------------------------------------
# 词条 / 机制查询
# ------------------------------------------------------------------
static func has_affix(weapon: Dictionary, affix_id: String) -> bool:
	var arr: Variant = weapon.get("affixes", [])
	if typeof(arr) != TYPE_ARRAY:
		return false
	return affix_id in (arr as Array)

## 词条参数查询：get_affix_value(w, "bleed", "damage", 1) → 1.0
static func get_affix_value(weapon: Dictionary, affix_id: String, key: String,
		default_value: float = 0.0) -> float:
	var params := get_affix_params(weapon, affix_id)
	if params.has(key):
		return float(params[key])
	return default_value

static func get_affix_params(weapon: Dictionary, affix_id: String) -> Dictionary:
	if not has_affix(weapon, affix_id):
		return {}
	ensure_loaded()
	var d: Dictionary = _affixes.get(affix_id, {})
	var p: Variant = d.get("params", {})
	if typeof(p) != TYPE_DICTIONARY:
		return {}
	return p

static func has_mechanic(weapon: Dictionary, mechanic_id: String) -> bool:
	var m: Variant = weapon.get("mechanic", {})
	if typeof(m) != TYPE_DICTIONARY:
		return false
	var md: Dictionary = m
	return str(md.get("id", "")) == mechanic_id

static func get_mechanic_id(weapon: Dictionary) -> String:
	var m: Variant = weapon.get("mechanic", {})
	if typeof(m) != TYPE_DICTIONARY:
		return ""
	return str((m as Dictionary).get("id", ""))

static func get_mechanic_params(weapon: Dictionary) -> Dictionary:
	var m: Variant = weapon.get("mechanic", {})
	if typeof(m) != TYPE_DICTIONARY:
		return {}
	var p: Variant = (m as Dictionary).get("params", {})
	if typeof(p) != TYPE_DICTIONARY:
		return {}
	return p

static func get_mechanic_value(weapon: Dictionary, key: String, default_value: float = 0.0) -> float:
	var p := get_mechanic_params(weapon)
	if p.has(key):
		return float(p[key])
	return default_value

# ------------------------------------------------------------------
# 随机抽取（品质概率 60/38/2）
# ------------------------------------------------------------------
## 随机一把武器实例：先按权重抽品质，再抽武器类型，再按品质抽 0 / 1–2 词条 / 传世机制
static func roll_random(weapon_id: String = "") -> Dictionary:
	ensure_loaded()
	var qid := roll_quality()
	var wid := weapon_id
	if wid == "" or not _weapons.has(wid):
		wid = str(_weapon_order[randi() % _weapon_order.size()]) if not _weapon_order.is_empty() else DEFAULT_WEAPON_ID
	var q: Dictionary = _qualities.get(qid, {})
	var affixes: Array = []
	var mech_id := ""
	if bool(q.get("allow_affix", true)):
		var lo := int(q.get("affix_min", 0))
		var hi := int(q.get("affix_max", 0))
		if hi > 0:
			var n := randi_range(lo, hi)
			affixes = roll_affixes(n)
	elif not _mechanic_order.is_empty():
		mech_id = str(_mechanic_order[randi() % _mechanic_order.size()])
	return _compose(wid, qid, affixes, mech_id)

## 按 weight 抽品质 id
static func roll_quality() -> String:
	ensure_loaded()
	var total := 0.0
	for qid in _quality_order:
		total += maxf(0.0, float((_qualities[qid] as Dictionary).get("weight", 1.0)))
	if total <= 0.0:
		return DEFAULT_QUALITY_ID
	var r := randf() * total
	for qid in _quality_order:
		r -= maxf(0.0, float((_qualities[qid] as Dictionary).get("weight", 1.0)))
		if r <= 0.0:
			return str(qid)
	return str(_quality_order[_quality_order.size() - 1])

## 不重复抽 n 个词条
static func roll_affixes(n: int) -> Array:
	ensure_loaded()
	var pool: Array = _affix_order.duplicate()
	var out: Array = []
	n = clampi(n, 0, pool.size())
	for _i in n:
		var idx := randi() % pool.size()
		out.append(str(pool[idx]))
		pool.remove_at(idx)
	return out
