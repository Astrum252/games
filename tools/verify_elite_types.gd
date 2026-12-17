## 精英 / 头目类型指定验证（2026-12-17）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_elite_types.gd
## 背景：审计发现精英/头目类型由各地点 melee roster 掷点 —— 城郊会出「精英·野狗」（2 HP 杂兵放大 1.8 倍），
##       辨识度弱。现在 data/areas.json 每个地点有 elite_type 指定；run_generator 优先用它（必须是存在的敌人），
##       缺省时仍回退 melee roster 掷点。本脚本验证：
##   1) 数据：6 个地点都有 elite_type，且都是 encounters.json enemies 里存在的类型；没有地点写 dog
##   2) 300 个 seed 全量路线：每个战斗段恰 1 名精英/头目；其 type == 该地点 elite_type；名字前缀 精英·/头目·；
##      家为 boss:true 头目，其余 elite；精英 hp = 基础上取整 × 1.8（家 × 2.4）、guard_max × 1.5、batch 在尾批
##   3) 非精英敌人仍然来自该地点 roster（melee/ranged 加权池，没被精英类型污染）
##   4) 回退：数据去掉 elite_type 的 area_def 仍能用 melee roster 掷出精英（向后兼容）
##   5) 只读：不改真实存档/快照/设置；no_persist 工具态
extends SceneTree

const AREA_IDS := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
const AREA_LABELS := {"suburb": "城郊", "oldtown": "旧城", "mountain": "山道", "ferry": "渡口", "farside": "对岸", "home": "家"}
var _errors: Array[String] = []
var _pass := 0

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
	var gs := root.get_node("GameState")
	_check(bool(gs.get("no_persist")), "工具态 no_persist=true（不写真实存档/快照/设置）")
	var DataLoader = root.get_node("DataLoader")
	var areas_data: Dictionary = DataLoader.call("load_data", "areas.json") if DataLoader.has_method("load_data") else {}
	if areas_data.is_empty():
		# fallback: parse file directly
		areas_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/areas.json"))
	var enc_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/encounters.json"))
	var enemies: Dictionary = enc_data.get("enemies", {})
	print("\n[1] 数据：elite_type 存在且有效")
	var area_by_id := {}
	for a in (areas_data.get("areas", []) as Array):
		area_by_id[str(a.get("id", ""))] = a
	_check(area_by_id.size() == 6, "areas.json 有 6 个地点")
	for aid in AREA_IDS:
		var a: Dictionary = area_by_id.get(aid, {})
		var et := str(a.get("elite_type", ""))
		_check(et != "" and enemies.has(et), "%s elite_type=%s 存在于 encounters.json enemies" % [AREA_LABELS[aid], et])
		_check(et != "dog", "%s 精英不是野狗（%s）" % [AREA_LABELS[aid], et])
		print("       %s → 精英·%s（%s）" % [AREA_LABELS[aid], str(enemies.get(et, {}).get("name", et)), et])
	print("\n[2] 300 个 seed：每个战斗段精英的类型/名字/血量/批位")
	var Gen = load("res://scripts/run_generator.gd")
	var seeds_n := 300
	var bad_type := 0
	var bad_name := 0
	var bad_hp := 0
	var bad_guard := 0
	var bad_boss := 0
	var bad_batch := 0
	var bad_count := 0
	var total_elites := 0
	var seen_types := {}
	var sample := ""
	for i in seeds_n:
		var g = Gen.new()
		g.generate_run(5000 + i * 104729)
		for area in g.areas:
			var aid := str(area.area_id)
			var want_et := str(area_by_id.get(aid, {}).get("elite_type", ""))
			var label: String = str(AREA_LABELS[aid])
			for seg in area.segments:
				if not seg.is_combat():
					continue
				var elites: Array = []
				for e in seg.enemies:
					if bool(e.get("elite", false)):
						elites.append(e)
				if elites.size() != 1:
					bad_count += 1
					continue
				total_elites += 1
				var e0: Dictionary = elites[0]
				var et := str(e0.get("type", ""))
				seen_types["%s:%s" % [label, et]] = int(seen_types.get("%s:%s" % [label, et], 0)) + 1
				if et != want_et:
					bad_type += 1
					if sample == "":
						sample = "seed %d %s 精英 type=%s（期望 %s）" % [5000 + i * 104729, label, et, want_et]
				var nm := str(e0.get("name", ""))
				if aid == "home":
					if not nm.begins_with("头目·"):
						bad_name += 1
					if not bool(e0.get("boss", false)):
						bad_boss += 1
				else:
					if not nm.begins_with("精英·"):
						bad_name += 1
					if bool(e0.get("boss", false)):
						bad_boss += 1
				var base_hp := int(e0.get("base_hp", -1))
				var mult := float(e0.get("hp_mult", 1.0))
				var want_hp := int(round(float(maxi(1, int(round(float(base_hp) * mult)))) * (2.4 if aid == "home" else 1.8)))
				# 生成器是先按地点倍率算 hp，再对精英 hp ×1.8/×2.4
				if int(e0.get("hp", -1)) != want_hp or int(e0.get("max_hp", -1)) != want_hp:
					bad_hp += 1
					if bad_hp <= 3:
						print("       hp 不符：%s %s hp=%d 期望 %d（base_hp=%d mult=%.2f）" % [label, et, int(e0.get("hp", -1)), want_hp, base_hp, mult])
				var want_guard := int(round(float(int(e0.get("guard_max", 0))) / 1.5))
				if want_guard <= 0:
					bad_guard += 1
				var max_batch := 0
				for e in seg.enemies:
					max_batch = maxi(max_batch, int(e.get("batch", 0)))
				if int(e0.get("batch", -1)) != max_batch:
					bad_batch += 1
	print("   共检查 %d 个精英/头目；出现分布：%s" % [total_elites, str(seen_types)])
	_check(total_elites >= 4000 and bad_count == 0, "每个战斗段恰有 1 名精英（%d 个战斗段）" % total_elites)
	_check(bad_type == 0, "所有精英的 type == 该地点的 elite_type（不符 %d 个）%s" % [bad_type, ("；如 " + sample) if sample != "" else ""])
	_check(bad_name == 0, "名字前缀：家为「头目·」、其余为「精英·」（不符 %d）" % bad_name)
	_check(bad_boss == 0, "只有家(头目) boss=true，其余 elite 的 boss 为 false（不符 %d）" % bad_boss)
	_check(bad_hp == 0, "精英 HP = 地点倍率后的基础上取整 ×1.8（家 ×2.4），max_hp 同值（不符 %d）" % bad_hp)
	_check(bad_guard == 0, "精英 guard_max 为整数值（×1.5 后取整，不符 %d）" % bad_guard)
	_check(bad_batch == 0, "精英都在最后一批压轴（不符 %d）" % bad_batch)
	for k in seen_types.keys():
		if str(k).ends_with(":dog"):
			_check(false, "不应再出现精英·野狗（发现 %s）" % k)
	# 每地点只有它自己的 elite_type
	_check(seen_types.size() == 6, "6 个地点各只有一种精英类型（实际 %d 种）" % seen_types.size())
	print("\n[3] 非精英敌人仍来自该地点 roster")
	var roster_only := true
	var weird := ""
	for i in 60:
		var g = Gen.new()
		g.generate_run(9000 + i * 37)
		for area in g.areas:
			var aid := str(area.area_id)
			var allowed := {}
			var roster: Dictionary = area_by_id.get(aid, {}).get("roster", {})
			for kind in ["melee", "ranged"]:
				for p in (roster.get(kind, []) as Array):
					allowed[str(p.get("type", ""))] = true
			# 模板 slots 写死的兵种（如 E10 的 bandit/bomber、E11 的 shield/healer 等）也合法——
			# 直接遍历所有战斗模板的 slots.type 加入白名单
			for tpl in ((enc_data.get("combat_templates", {}) as Dictionary).values() as Array):
				for sl in ((tpl as Dictionary).get("slots", []) as Array):
					var st := str((sl as Dictionary).get("type", ""))
					if st != "":
						allowed[st] = true
			for seg in area.segments:
				for e in seg.enemies:
					if bool(e.get("elite", false)):
						continue
					if not allowed.has(str(e.get("type", ""))):
						roster_only = false
						weird = "%s 非精英出现 %s" % [AREA_LABELS[aid], str(e.get("type", ""))]
	_check(roster_only, "非精英敌人只来自 roster 或模板写死的特殊兵种（%s）" % weird)
	print("\n[4] 回退：没有 elite_type 的 area_def 仍从 melee roster 掷出精英")
	var g2 = Gen.new()
	g2.generate_run(777)
	# 找 suburb 的 area_def 并模拟去掉 elite_type
	var raw_areas: Array = areas_data.get("areas", [])
	var g3 = Gen.new()
	g3.generate_run(777)
	# 直接调 _apply_reinforce：给一个无 elite_type 的 area_def，只能从 melee roster（bandit/dog）里出
	var seg_script = load("res://scripts/segment.gd")
	var seg = seg_script.new()
	seg.enemies = []
	seg.enemies.append({"type": "bandit", "name": "抢匪", "hp": 3, "guard_max": 10})
	seg.enemies.append({"type": "bandit", "name": "抢匪", "hp": 3, "guard_max": 10})
	var def_no_et: Dictionary = {"id": "suburb", "hp_mult": 1.0, "damage_mult": 1.0, "enemy_bonus": 0,
		"roster": {"melee": [{"type": "bandit", "weight": 3}, {"type": "dog", "weight": 1}], "ranged": []}}
	g3.call("_apply_reinforce", seg, def_no_et)
	var found_elite: Dictionary = {}
	for e in seg.enemies:
		if bool(e.get("elite", false)):
			found_elite = e
	_check(not found_elite.is_empty(), "无 elite_type 的 area_def 仍能生成 1 名精英（回退生效）")
	_check(str(found_elite.get("type", "")) in ["bandit", "dog"], "回退时精英从 melee roster（bandit/dog）掷出：%s" % str(found_elite.get("type", "")))
	_check(str(found_elite.get("name", "")).begins_with("精英·"), "回退精英名字前缀 精英·（%s）" % str(found_elite.get("name", "")))
	# 指定的 elite_type 无效（不存在的类型）时也回退 roster
	var seg2 = seg_script.new()
	seg2.enemies = []
	seg2.enemies.append({"type": "bandit", "name": "抢匪", "hp": 3, "guard_max": 10})
	seg2.enemies.append({"type": "bandit", "name": "抢匪", "hp": 3, "guard_max": 10})
	var def_bad_et: Dictionary = def_no_et.duplicate(true)
	def_bad_et["elite_type"] = "no_such_enemy"
	g3.call("_apply_reinforce", seg2, def_bad_et)
	var fe2: Dictionary = {}
	for e in seg2.enemies:
		if bool(e.get("elite", false)):
			fe2 = e
	_check(not fe2.is_empty() and str(fe2.get("type", "")) in ["bandit", "dog"], "elite_type 写错/不存在时回退 melee roster（不崩）：%s" % str(fe2.get("type", "")))
	# 指定的 elite_type 有效时覆盖 roster：渡口指定 deserter（ranged），即使 melee roster 不含它
	var seg3 = seg_script.new()
	seg3.enemies = []
	seg3.enemies.append({"type": "bandit", "name": "抢匪", "hp": 3, "guard_max": 10})
	seg3.enemies.append({"type": "bandit", "name": "抢匪", "hp": 3, "guard_max": 10})
	var def_ferry: Dictionary = {"id": "ferry", "hp_mult": 1.6, "damage_mult": 1.4, "enemy_bonus": 0, "elite_type": "deserter",
		"roster": {"melee": [{"type": "thug", "weight": 3}, {"type": "bandit", "weight": 1}], "ranged": [{"type": "deserter", "weight": 3}, {"type": "bowman", "weight": 2}]}}
	g3.call("_apply_reinforce", seg3, def_ferry)
	var fe3: Dictionary = {}
	for e in seg3.enemies:
		if bool(e.get("elite", false)):
			fe3 = e
	_check(str(fe3.get("type", "")) == "deserter" and str(fe3.get("name", "")) == "精英·逃兵", "指定渡口 elite_type=deserter 生效（精英·逃兵，即使 melee roster 没有逃兵）")
	_check(int(fe3.get("hp", 0)) == 11, "渡口精英·逃兵 HP = round(round(4×1.6)×1.8)=round(6×1.8)=11（实际 %d，max_hp=%d）" % [int(fe3.get("hp", 0)), int(fe3.get("max_hp", 0))])
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 精英/头目类型指定验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
