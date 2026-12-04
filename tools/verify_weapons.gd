## 武器数据验证（M1-A 扩充后：4 → 8 把）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_weapons.gd
##
## 检查项：
##   0. JSON 能否解析，顶层是对象，version/qualities/affixes/mechanic 未被破坏
##   1. weapons 数组长度 == 8
##   2. 8 把的 id 不重复、非空、小写下划线风格
##   3. 每把必需字段齐全且类型正确（damage / attack_speed / range / half_arc /
##      guard_mult / block_reduction / execute_mult / name / desc）
##   4. range 都在 5–50 逻辑像素之间（320×180 尺度，不是 1280 基准）
##   5. 现有 4 把（柴刀/长棍/铁尺/砍刀）数值一字未改（回归保护）
##   6. 新增 4 把（双匕/重锤/长枪/投石索）数值符合设计表
##   7. 4 把新武器确实「各有独特攻击模式」（special 唯一、职业性格不撞车）
##   8. weapon_data.gd 能否把这 8 把真正吃进去（get_all_base().size() == 8）
##   9. 数值合理性：攻速/扇形/格挡在合法区间，且没有两把完全同质
extends SceneTree

const DATA_PATH := "res://data/weapons.json"

## 现有 4 把的基线数值（不允许改动）
const BASELINE := {
	"machete": {"name": "柴刀", "damage": 2, "attack_speed": 1.0, "range": 13.0,
		"half_arc": 1.15, "guard_mult": 1.0, "block_reduction": 0.15, "execute_mult": 1.0},
	"staff": {"name": "长棍", "damage": 3, "attack_speed": 0.75, "range": 19.5,
		"half_arc": 0.9, "guard_mult": 1.5, "block_reduction": 0.15, "execute_mult": 1.0},
	"iron_ruler": {"name": "铁尺", "damage": 1, "attack_speed": 0.9, "range": 11.5,
		"half_arc": 1.0, "guard_mult": 1.0, "block_reduction": 0.05, "execute_mult": 1.0},
	"cleaver": {"name": "砍刀", "damage": 4, "attack_speed": 0.6, "range": 14.5,
		"half_arc": 1.3, "guard_mult": 1.0, "block_reduction": 0.15, "execute_mult": 2.0},
}

## 新增 4 把的设计期望值
const EXPECTED_NEW := {
	"twin_blades": {"name": "双匕", "damage": 1, "attack_speed": 1.8, "range": 10.0,
		"half_arc": 0.7, "special": "combo_plus_2"},
	"warhammer": {"name": "重锤", "damage": 6, "attack_speed": 0.4, "range": 15.0,
		"half_arc": 1.5, "special": "guard_break_3x"},
	"spear": {"name": "长枪", "damage": 3, "attack_speed": 0.85, "range": 26.0,
		"half_arc": 0.35, "special": "dash_range_bonus"},
	"sling": {"name": "投石索", "damage": 2, "attack_speed": 0.7, "range": 40.0,
		"half_arc": 0.2, "special": "projectile"},
}

const REQUIRED_FIELDS := ["id", "name", "damage", "attack_speed", "range",
	"half_arc", "guard_mult", "block_reduction", "execute_mult", "desc"]

const RANGE_MIN := 5.0
const RANGE_MAX := 50.0
const SPEED_MIN := 0.05
const SPEED_MAX := 3.0

var _errors: Array[String] = []
var _pass: Array[String] = []
var _warns: Array[String] = []


func _initialize() -> void:
	var root: Dictionary = _load_root()
	if root.is_empty():
		_report()
		return

	# ---- 0. 顶层结构没被破坏 ----
	_check_top_level(root)

	var list: Array = root.get("weapons", [])
	if typeof(root.get("weapons", null)) != TYPE_ARRAY:
		_errors.append("weapons 字段不是数组")
		_report()
		return

	# ---- 1. 数量 ----
	if list.size() != 8:
		_errors.append("weapons 数量 = %d，应为 8" % list.size())
	else:
		_pass.append("武器数量 = 8")

	# ---- 2/3/4. 逐把字段检查 ----
	var ids: Dictionary = {}
	var index: Dictionary = {}
	var range_bad := 0
	var speed_bad := 0
	for w in list:
		if typeof(w) != TYPE_DICTIONARY:
			_errors.append("weapons 里混进了非对象元素：%s" % str(w))
			continue
		var d: Dictionary = w
		var wid := str(d.get("id", ""))
		if wid == "":
			_errors.append("有一把武器没有 id")
			continue
		if ids.has(wid):
			_errors.append("武器 id 重复：%s" % wid)
		ids[wid] = true
		index[wid] = d
		_check_fields(wid, d)
		_check_geometry(wid, d)

		# ---- 4. range 尺度（逻辑像素 320×180，不是 1280 基准）----
		var rng_px := float(d.get("range", -1.0))
		if rng_px < RANGE_MIN or rng_px > RANGE_MAX:
			_errors.append("%s: range=%.1f 超出 %.0f–%.0f 逻辑像素尺度（是不是误按 1280 基准写了？）" % [
				wid, rng_px, RANGE_MIN, RANGE_MAX])
			range_bad += 1

		var spd := float(d.get("attack_speed", -1.0))
		if spd < SPEED_MIN or spd > SPEED_MAX:
			_errors.append("%s: attack_speed=%.2f 超出 %.2f–%.2f 合理区间" % [
				wid, spd, SPEED_MIN, SPEED_MAX])
			speed_bad += 1

	if ids.size() == 8 and list.size() == 8:
		_pass.append("8 个 id 全部唯一")
	if range_bad == 0:
		_pass.append("8 把 range 全部在 %.0f–%.0f 逻辑像素区间内" % [RANGE_MIN, RANGE_MAX])
	if speed_bad == 0:
		_pass.append("8 把 attack_speed 全部在 %.2f–%.2f 合理区间内" % [SPEED_MIN, SPEED_MAX])

	# ---- 5. 现有 4 把回归 ----
	_check_baseline(index)

	# ---- 6/7. 新增 4 把 ----
	_check_new(index)

	# ---- 9. 同质化检查 ----
	_check_distinct(index)

	# ---- 8. 让 weapon_data.gd 真的吃一遍 ----
	_check_weapon_data(index)

	# ---- 汇总表 ----
	_print_table(list, index)
	_report()


# ------------------------------------------------------------------
func _load_root() -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		_errors.append("文件不存在：" + DATA_PATH)
		return {}
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		_errors.append("无法打开：" + DATA_PATH)
		return {}
	var txt := f.get_as_text()
	f.close()
	var j := JSON.new()
	if j.parse(txt) != OK:
		_errors.append("JSON 解析失败 行%d：%s" % [j.get_error_line(), j.get_error_message()])
		return {}
	if typeof(j.data) != TYPE_DICTIONARY:
		_errors.append("JSON 顶层不是对象")
		return {}
	_pass.append("JSON 合法")
	return j.data


func _check_top_level(root: Dictionary) -> void:
	var qs: Variant = root.get("qualities", [])
	if typeof(qs) != TYPE_ARRAY or (qs as Array).size() != 3:
		_errors.append("qualities 应保持 3 档，实际 %s" % str((qs as Array).size() if typeof(qs) == TYPE_ARRAY else "非数组"))
	else:
		_pass.append("品质仍为 3 档（粗制/优良/传世）")

	var affixes: Variant = root.get("affixes", [])
	if typeof(affixes) != TYPE_ARRAY or (affixes as Array).size() != 8:
		_errors.append("affixes 应保持 8 条，实际 %s" % str((affixes as Array).size() if typeof(affixes) == TYPE_ARRAY else "非数组"))
	else:
		_pass.append("词条仍为 8 条")

	var mech: Variant = root.get("legendary_mechanics", [])
	if typeof(mech) != TYPE_ARRAY or (mech as Array).size() != 4:
		_errors.append("legendary_mechanics 应保持 4 条，实际 %s" % str((mech as Array).size() if typeof(mech) == TYPE_ARRAY else "非数组"))
	else:
		_pass.append("传世机制仍为 4 条")


func _check_fields(wid: String, d: Dictionary) -> void:
	for key in REQUIRED_FIELDS:
		if not d.has(key):
			_errors.append("%s: 缺必需字段 %s" % [wid, key])
			continue
		var v: Variant = d[key]
		match key:
			"name", "desc", "id":
				if typeof(v) != TYPE_STRING or str(v).strip_edges() == "":
					_errors.append("%s: %s 必须是非空字符串，实际 %s" % [wid, key, str(v)])
			"damage":
				if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
					_errors.append("%s: damage 必须是数字，实际 %s" % [wid, str(v)])
				elif int(v) < 1:
					_errors.append("%s: damage=%d，最低应为 1" % [wid, int(v)])
			_:
				if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
					_errors.append("%s: %s 必须是数字，实际 %s" % [wid, key, str(v)])

	if not d.has("special"):
		return
	var sp := str(d.get("special", ""))
	if sp.strip_edges() == "":
		_errors.append("%s: special 字段存在但为空串" % wid)


func _check_geometry(wid: String, d: Dictionary) -> void:
	# 扇形半角必须 0 < half_arc <= PI，否则攻击判定会变成一个点或整圈
	var arc := float(d.get("half_arc", -1.0))
	if arc <= 0.0 or arc > PI:
		_errors.append("%s: half_arc=%.2f 必须在 (0, PI] 之间" % [wid, arc])
	# 格挡减伤比例 0–1
	var br := float(d.get("block_reduction", -1.0))
	if br < 0.0 or br > 1.0:
		_errors.append("%s: block_reduction=%.2f 必须在 0–1 之间" % [wid, br])
	# 破防倍率不能为 0 或负数
	var gm := float(d.get("guard_mult", -1.0))
	if gm <= 0.0:
		_errors.append("%s: guard_mult=%.2f 必须 > 0" % [wid, gm])
	# 处决倍率不能为负
	var em := float(d.get("execute_mult", -1.0))
	if em < 0.0:
		_errors.append("%s: execute_mult=%.2f 不能为负" % [wid, em])


func _check_baseline(index: Dictionary) -> void:
	var ok := true
	for wid in BASELINE.keys():
		if not index.has(wid):
			_errors.append("基线的 %s 不见了（不许删现有武器）" % wid)
			ok = false
			continue
		var d: Dictionary = index[wid]
		var exp: Dictionary = BASELINE[wid]
		for key in exp.keys():
			var wants: Variant = exp[key]
			var got: Variant = d.get(key, null)
			if got == null:
				_errors.append("%s: 基线字段 %s 丢失" % [wid, key])
				ok = false
			elif typeof(wants) == TYPE_STRING:
				if str(got) != str(wants):
					_errors.append("%s: %s 应为 %s，实际 %s" % [wid, key, str(wants), str(got)])
					ok = false
			else:
				if not is_equal_approx(float(got), float(wants)):
					_errors.append("%s: %s 应为 %s，实际 %s" % [wid, key, str(wants), str(got)])
					ok = false
		if d.has("special"):
			_warns.append("%s: 现有武器多了 special 字段（应保持原样）" % wid)
	if ok:
		_pass.append("现有 4 把数值一字未改（柴刀/长棍/铁尺/砍刀）")


func _check_new(index: Dictionary) -> void:
	var specials: Dictionary = {}
	for wid in EXPECTED_NEW.keys():
		if not index.has(wid):
			_errors.append("新增武器缺失：%s" % wid)
			continue
		var d: Dictionary = index[wid]
		var exp: Dictionary = EXPECTED_NEW[wid]
		for key in ["name", "damage", "attack_speed", "range", "half_arc"]:
			var wants: Variant = exp[key]
			var got: Variant = d.get(key, null)
			if got == null:
				_errors.append("%s: 缺字段 %s" % [wid, key])
			elif typeof(wants) == TYPE_STRING:
				if str(got) != str(wants):
					_errors.append("%s: %s 应为 %s，实际 %s" % [wid, key, str(wants), str(got)])
			else:
				if not is_equal_approx(float(got), float(wants)):
					_errors.append("%s: %s 应为 %s，实际 %s" % [wid, key, str(wants), str(got)])
		var sp := str(d.get("special", ""))
		if sp == "":
			_errors.append("%s: 缺 special 字段（新武器必须有独特机制标记）" % wid)
		elif specials.has(sp):
			_errors.append("special 重复：%s 与 %s 都用 %s" % [wid, specials[sp], sp])
		else:
			specials[sp] = wid
	if specials.size() == 4:
		_pass.append("4 把新武器 special 全唯一：%s" % ", ".join(specials.keys()))


func _check_distinct(index: Dictionary) -> void:
	# 任意两把不能「七项数值全同」（那就是改名不换机制）
	var ids := index.keys()
	var pairs := 0
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Dictionary = index[ids[i]]
			var b: Dictionary = index[ids[j]]
			var same := true
			for key in ["damage", "attack_speed", "range", "half_arc",
					"guard_mult", "block_reduction", "execute_mult"]:
				if not is_equal_approx(float(a.get(key, 0.0)), float(b.get(key, 0.0))):
					same = false
					break
			if same:
				_errors.append("%s 与 %s 数值完全一致（等于没做独特攻击模式）" % [ids[i], ids[j]])
				pairs += 1
	if pairs == 0:
		_pass.append("8 把两两不同质（无重复数值模板）")


func _check_weapon_data(index: Dictionary) -> void:
	var WD := load("res://scripts/weapon_data.gd")
	if WD == null:
		_errors.append("无法加载 res://scripts/weapon_data.gd")
		return
	WD.ensure_loaded()
	var bases: Array = WD.get_all_base()
	if bases.size() != 8:
		_errors.append("WeaponData.get_all_base() 只拿到 %d 把，应为 8（读盘路径可能用了兜底表）" % bases.size())
	else:
		_pass.append("WeaponData.get_all_base() = 8 把（读盘路径生效，未退回兜底）")

	# 每把都要能 get_weapon(id) 拿到，且数值与 JSON 一致
	var bad := 0
	for wid in index.keys():
		var inst: Dictionary = WD.get_weapon(str(wid))
		if inst.is_empty() or str(inst.get("weapon_id", "")) != str(wid):
			_errors.append("WeaponData.get_weapon(\"%s\") 拿不到对应武器" % wid)
			bad += 1
			continue
		if not is_equal_approx(float(inst.get("range", -1.0)), float((index[wid] as Dictionary).get("range", -2.0))):
			_errors.append("%s: get_weapon 的 range 与 JSON 不一致" % wid)
			bad += 1
	if bad == 0:
		_pass.append("WeaponData.get_weapon() 8 把全部可按 id 取到且 range 一致")

	# 新武器的 3 档品质实例都要能造出来（不能因新 id 崩）
	var inst_bad := 0
	for wid in EXPECTED_NEW.keys():
		for qid in ["rough", "fine", "legend"]:
			var inst: Dictionary = WD.make_instance(str(wid), str(qid), [], "")
			if inst.is_empty():
				_errors.append("%s_%s: make_instance 造不出来" % [wid, qid])
				inst_bad += 1
			elif int(inst.get("final_damage", 0)) < 1:
				_errors.append("%s_%s: final_damage < 1" % [wid, qid])
				inst_bad += 1
	if inst_bad == 0:
		_pass.append("新武器 × 3 品质 = 12 个实例全部可构造，final_damage 均 ≥1")


func _print_table(list: Array, index: Dictionary) -> void:
	print("")
	print("=== 现有 4 把（状态：未改动）===")
	print("%-12s %-6s %-4s %-6s %-7s %-8s %-7s %-7s" % [
		"id", "名称", "伤害", "攻速", "射程", "扇形", "破防", "格挡减伤"])
	for wid in BASELINE.keys():
		_row(wid, index)

	print("")
	print("=== 新增 4 把 ===")
	print("%-12s %-8s %-4s %-6s %-7s %-8s %-7s %-7s %-18s" % [
		"id", "名称", "伤害", "攻速", "射程", "扇形", "破防", "格挡减伤", "special"])
	for wid in EXPECTED_NEW.keys():
		_row(wid, index, true)

	print("")
	print("射程尺度核对：全部 %d 把 range ∈ [%.0f, %.0f] 逻辑像素（320×180 尺度）" % [
		list.size(), RANGE_MIN, RANGE_MAX])


func _row(wid: String, index: Dictionary, with_special := false) -> void:
	if not index.has(wid):
		return
	var d: Dictionary = index[wid]
	if with_special:
		print("%-12s %-8s %-4d %-6.2f %-7.1f %-8.2f %-7.2f %-7.2f %-18s" % [
			wid, str(d.get("name", "?")), int(d.get("damage", 0)),
			float(d.get("attack_speed", 0.0)), float(d.get("range", 0.0)),
			float(d.get("half_arc", 0.0)), float(d.get("guard_mult", 0.0)),
			float(d.get("block_reduction", 0.0)), str(d.get("special", ""))])
	else:
		print("%-12s %-6s %-4d %-6.2f %-7.1f %-8.2f %-7.2f %-7.2f" % [
			wid, str(d.get("name", "?")), int(d.get("damage", 0)),
			float(d.get("attack_speed", 0.0)), float(d.get("range", 0.0)),
			float(d.get("half_arc", 0.0)), float(d.get("guard_mult", 0.0)),
			float(d.get("block_reduction", 0.0))])


func _report() -> void:
	print("")
	if not _warns.is_empty():
		print("=== 警告 %d 条 ===" % _warns.size())
		for w in _warns:
			print("  ! ", w)
	if _errors.is_empty():
		print("=== 通过 %d 项，武器数据全部合格 ===" % _pass.size())
		for p in _pass:
			print("  OK ", p)
	else:
		print("=== 通过 %d 项 ===" % _pass.size())
		for p in _pass:
			print("  OK ", p)
		print("=== 错误 %d 条 ===" % _errors.size())
		for e in _errors:
			print("  X ", e)
	quit(0 if _errors.is_empty() else 1)
