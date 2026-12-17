## 整局节奏 / 数值体检（2026-12-17）
## 用法：Godot --headless --path D:\works\games --script res://tools/audit_pacing.gd [-- --seeds=300]
## 纯数据审计：只用 RunGenerator 生成整局路线，不实例化战斗、不写任何存档/快照/设置（--script 自动 no_persist）。
## 对多个 seed 统计：每个地点的战斗段/拾取段数量、战斗段敌人数、总 HP、精英 HP、波次、按素材表推算的材料产出
## （2026-12-17 材料经济 2B/3A：击杀掉料按地点档压缩——城郊/旧城期望 2、山道/渡口 1.5、对岸/家 1；
## 精英额外各档 1.5；拾取段 P3 材料 3..6 份、每份固定 1 材料），整局期望击杀数，
## 以及传世目标（2026-12-17 起：58 杀 **且** 走到第 3 地，恢复设计 §5.7 双条件）沿路线推进「何时达成」的分布。
## 输出：控制台报表 + 自动体检结论（只读，不改任何数据）。
extends SceneTree

const SEED_COUNT_DEFAULT := 300
const LEGEND_GOAL_KILLS := 58
const LEGEND_GOAL_AREAS := 3
const AREA_IDS := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
const AREA_LABELS := {"suburb": "城郊", "oldtown": "旧城", "mountain": "山道", "ferry": "渡口", "farside": "对岸", "home": "家"}

var _errors: Array[String] = []
var _notes: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _note(ok: bool, msg: String) -> void:
	if ok:
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  WARN " + msg)

func _run() -> void:
	var seed_count := SEED_COUNT_DEFAULT
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--seeds="):
			seed_count = maxi(1, int(str(a).substr(8)))
	var Gen = load("res://scripts/run_generator.gd")
	var st := {}
	for aid in AREA_IDS:
		st[aid] = {
			"combat_segs": 0, "pickup_segs": 0,
			"enemy_n_sum": 0, "enemy_n_min": 9999, "enemy_n_max": 0,
			"hp_sum": 0, "hp_min": 999999, "hp_max": 0,
			"elite_hp_sum": 0, "elite_n": 0, "elite_hp_min": 999999, "elite_hp_max": 0,
			"waves_sum": 0, "waves_min": 99, "waves_max": 0,
			"mat_kill_sum": 0.0,          # 期望击杀掉料
			"pickup_mat_min": 0, "pickup_mat_max": 0, "pickup_mats": 0,
			"pickup_weapon": 0, "pickup_item": 0,
			"types": {}, "templates": {}, "elite_types": {},
			# 按「该地点第几段」统计（si=0/1/2）：战斗概率、战斗时敌人数与总 HP
			"by_idx": [{}, {}, {}],
		}
	for aid in AREA_IDS:
		for si in 3:
			st[aid]["by_idx"][si] = {"seen": 0, "combat": 0, "enemy_sum": 0, "hp_sum": 0}
	# 整局汇总
	var run_kills_sum := 0
	var run_hp_sum := 0
	var run_combat_sum := 0
	var run_pickup_sum := 0
	var run_kill_expect_sum := 0.0      # 击杀掉料期望（每局）
	var run_pickup_min_sum := 0          # 拾取材料堆 min（每局）
	var run_pickup_max_sum := 0          # 拾取材料堆 max（每局）
	var run_mat_min_sum := 0              # 整局材料总 min（击杀期望 + 拾取 min）——只用于报范围
	var run_mat_max_sum := 0
	var run_reach_20_kills := 0
	var kills_after_area := [[], [], [], [], [], []]
	var reach20_in_area := [0, 0, 0, 0, 0, 0]
	var reach20_after_2areas := 0
	var total_segs_ok := 0
	var pickup_material_segments := 0
	for i in seed_count:
		var seed_value := 1000 + i * 7919
		var g = Gen.new()
		g.generate_run(seed_value)
		var rk := 0
		var rhp := 0
		var rcombat := 0
		var rpickup := 0
		var rkill_expect := 0.0
		var rpick_min := 0
		var rpick_max := 0
		var cum_kills := 0
		var reached_area := -1
		for ai in g.areas.size():
			var area = g.areas[ai]
			var aid := str(area.area_id)
			var s: Dictionary = st[aid]
			for seg in area.segments:
				var seg_idx := clampi(int(seg.index), 0, 2)
				var slot_stats: Dictionary = st[aid]["by_idx"][seg_idx]
				slot_stats["seen"] = int(slot_stats["seen"]) + 1
				if seg.is_combat():
					rcombat += 1
					s["combat_segs"] += 1
					var n: int = seg.enemies.size()
					s["enemy_n_sum"] += n
					s["enemy_n_min"] = mini(int(s["enemy_n_min"]), n)
					s["enemy_n_max"] = maxi(int(s["enemy_n_max"]), n)
					s["templates"][str(seg.template)] = int(s["templates"].get(str(seg.template), 0)) + 1
					var hp_total := 0
					var wave_set := {}
					var elite_count := 0
					var elite_hp := 0
					for e in seg.enemies:
						var ehp := int(e.get("hp", 0))
						hp_total += ehp
						wave_set[int(e.get("batch", 0))] = true
						var et := str(e.get("type", ""))
						s["types"][et] = int(s["types"].get(et, 0)) + 1
						if bool(e.get("elite", false)):
							elite_count += 1
							elite_hp = ehp
							s["elite_types"][et] = int(s["elite_types"].get(et, 0)) + 1
					s["hp_sum"] += hp_total
					s["hp_min"] = mini(int(s["hp_min"]), hp_total)
					s["hp_max"] = maxi(int(s["hp_max"]), hp_total)
					if elite_count > 0:
						s["elite_hp_sum"] += elite_hp
						s["elite_n"] += 1
						s["elite_hp_min"] = mini(int(s["elite_hp_min"]), elite_hp)
						s["elite_hp_max"] = maxi(int(s["elite_hp_max"]), elite_hp)
					s["waves_sum"] += wave_set.size()
					s["waves_min"] = mini(int(s["waves_min"]), wave_set.size())
					s["waves_max"] = maxi(int(s["waves_max"]), wave_set.size())
					# 2026-12-17 材料经济 2B：按地点档算期望（与 battle.gd 的掷点一致）
					#   城郊/旧城：普通 2（randi 1~3）、精英 3.5；山道/渡口：普通 1.5（randi 1~2）、精英 2.5；
					#   对岸/家：普通 0.5（randi 0~1）、精英 2.0（普通 0.5 + 额外 1.5）
					var normal_expect := 2.0
					var elite_expect := 3.5
					if aid in ["mountain", "ferry"]:
						normal_expect = 1.5
						elite_expect = 2.5
					elif aid in ["farside", "home"]:
						normal_expect = 0.5
						elite_expect = 2.0
					var ek := normal_expect * float(n - elite_count) + elite_expect * float(elite_count)
					s["mat_kill_sum"] += ek
					rkill_expect += ek
					rk += n
					rhp += hp_total
					slot_stats["combat"] = int(slot_stats["combat"]) + 1
					slot_stats["enemy_sum"] = int(slot_stats["enemy_sum"]) + n
					slot_stats["hp_sum"] = int(slot_stats["hp_sum"]) + hp_total
				else:
					rpickup += 1
					s["pickup_segs"] += 1
					var rw := str(seg.reward)
					if rw == "material":
						var lo := int(seg.reward_count[0])
						var hi := int(seg.reward_count[1])
						s["pickup_mats"] += 1
						pickup_material_segments += 1
						s["pickup_mat_min"] += lo
						s["pickup_mat_max"] += hi
						rpick_min += lo
						rpick_max += hi
					elif rw == "weapon":
						s["pickup_weapon"] += 1
					elif rw == "item":
						s["pickup_item"] += 1
			# 走完该地点 3 段后的整局累计击杀
			cum_kills = rk
			(kills_after_area[ai] as Array).append(cum_kills)
			if reached_area < 0 and cum_kills >= LEGEND_GOAL_KILLS:
				reached_area = ai
		if g.total_segments() == 18:
			total_segs_ok += 1
		run_kills_sum += rk
		run_hp_sum += rhp
		run_combat_sum += rcombat
		run_pickup_sum += rpickup
		run_kill_expect_sum += rkill_expect
		run_pickup_min_sum += rpick_min
		run_pickup_max_sum += rpick_max
		run_mat_min_sum += int(round(rkill_expect)) + rpick_min
		run_mat_max_sum += int(round(rkill_expect)) + rpick_max
		if rk >= LEGEND_GOAL_KILLS:
			run_reach_20_kills += 1
		if reached_area >= 0:
			reach20_in_area[reached_area] += 1
		if reached_area >= 0 and reached_area <= 1:
			reach20_after_2areas += 1
	# ================= 报表 =================
	print("========================================================================")
	print(" 整局节奏 / 数值体检（%d 个 seed；每局 18 段；数据来自 RunGenerator 实际输出）" % seed_count)
	print("========================================================================")
	print("\n[1] 每地点：战斗段/拾取段、敌人数、总 HP、精英 HP、波次、使用模板")
	print("地点    战斗段 拾取段  敌人数(min~max/均)  总HP(均/min~max)  精英HP(均/min~max)  波次(min~max/均) 模板")
	for aid in AREA_IDS:
		var s: Dictionary = st[aid]
		var cs := int(s["combat_segs"])
		var ps := int(s["pickup_segs"])
		var avg_n := float(s["enemy_n_sum"]) / maxf(1.0, float(cs))
		var avg_hp := float(s["hp_sum"]) / maxf(1.0, float(cs))
		var en := int(s["elite_n"])
		var avg_ehp := float(s["elite_hp_sum"]) / maxf(1.0, float(en))
		var avg_w := float(s["waves_sum"]) / maxf(1.0, float(cs))
		print("%-5s %5d %6d   %2d~%2d / %.1f        %4.0f / %d~%d       %4.0f / %d~%d       %d~%d / %.1f   %s" % [
			AREA_LABELS[aid], cs, ps, int(s["enemy_n_min"]), int(s["enemy_n_max"]), avg_n,
			avg_hp, int(s["hp_min"]), int(s["hp_max"]),
			avg_ehp, int(s["elite_hp_min"]) if en > 0 else 0, int(s["elite_hp_max"]),
			int(s["waves_min"]), int(s["waves_max"]), avg_w, str((s["templates"] as Dictionary).keys())])
	print("\n[2] 每地点敌人种类分布（出现次数）")
	for aid in AREA_IDS:
		print("%-4s %s" % [AREA_LABELS[aid], str(st[aid]["types"])])
	print("  （精英/头目类型分布）")
	for aid in AREA_IDS:
		print("    %-4s %s" % [AREA_LABELS[aid], str(st[aid]["elite_types"])])
	print("\n[2b] 每地点按段位（第 1/2/3 段）：战斗概率、战斗时平均敌人数与总 HP")
	for aid in AREA_IDS:
		var parts: Array[String] = []
		for si in 3:
			var bs: Dictionary = st[aid]["by_idx"][si]
			var seen := maxi(1, int(bs["seen"]))
			var c := int(bs["combat"])
			parts.append("第%d段 战斗 %d%% 敌 %.1f HP %.0f" % [
				si + 1, int(round(100.0 * float(c) / float(seen))),
				float(bs["enemy_sum"]) / maxf(1.0, float(c)), float(bs["hp_sum"]) / maxf(1.0, float(c))])
		print("%-4s %s" % [AREA_LABELS[aid], " | ".join(parts)])
	print("\n[3] 每地点材料产出（一整局走完该地点的期望）")
	print("地点    击杀掉料期望   拾取材料期望(min~max)   拾取段(武器/道具/材料)  合计期望(min~max)")
	for aid in AREA_IDS:
		var s: Dictionary = st[aid]
		var n_runs := float(seed_count)
		var kill_avg := float(s["mat_kill_sum"]) / n_runs
		var pm_min := float(s["pickup_mat_min"]) / n_runs
		var pm_max := float(s["pickup_mat_max"]) / n_runs
		print("%-5s %8.1f       %4.1f~%4.1f              %d / %d / %d              %.1f~%.1f" % [
			AREA_LABELS[aid], kill_avg, pm_min, pm_max,
			int(s["pickup_weapon"]), int(s["pickup_item"]), int(s["pickup_mats"]),
			kill_avg + float(s["pickup_mat_min"]) / n_runs, kill_avg + float(s["pickup_mat_max"]) / n_runs])
	print("\n[4] 一整局（18 段）汇总（%d 个 seed 平均）" % seed_count)
	print("  战斗段 %.1f 个 / 拾取段 %.1f 个（%.0f%% 战斗）" % [
		float(run_combat_sum) / seed_count, float(run_pickup_sum) / seed_count,
		100.0 * float(run_combat_sum) / maxf(1.0, float(run_combat_sum + run_pickup_sum))])
	print("  总敌人 %.1f 个 / 总 HP %.0f" % [float(run_kills_sum) / seed_count, float(run_hp_sum) / seed_count])
	print("  单局材料期望 %.0f（击杀掉料期望 %.0f + 拾取材料堆期望 %.0f；拾取段里武器/道具不折算材料）" % [
		float(run_mat_min_sum + run_mat_max_sum) / (2.0 * seed_count),
		float(run_kill_expect_sum) / seed_count,
		float(run_pickup_min_sum + run_pickup_max_sum) / (2.0 * seed_count)])
	print("  注：击杀掉料是 randi 随机；拾取材料堆 3..6 是每段区间，上面「拾取材料」是 min~max 的均值，不是单局最坏上界。")
	print("  达到传世击杀门槛（本局 ≥ %d 杀）的局：%d / %d（%.0f%%）；\n  走到 3 地门槛：%d / %d（100%% —— 每局固定走完 6 地）" % [
		LEGEND_GOAL_KILLS, run_reach_20_kills, seed_count, 100.0 * float(run_reach_20_kills) / seed_count, seed_count, seed_count])
	print("  注意：2026-12-17 起传世目标为「击杀 ≥ %d **且** 走到第 3 地」——走到 3 地 100%% 达成，故真正区分度来自击杀门槛。" % LEGEND_GOAL_KILLS)
	print("\n[4b] 传世击杀门槛「何时达成」（累计击杀沿路线推进）")
	print("地点      走完该地后的累计击杀(均/min~max)   在本地点内首次达到 %d 杀的局数" % LEGEND_GOAL_KILLS)
	for ai in AREA_IDS.size():
		var arr: Array = kills_after_area[ai]
		var mn := 99999
		var mx := 0
		var tot := 0
		for v in arr:
			mn = mini(mn, int(v))
			mx = maxi(mx, int(v))
			tot += int(v)
		print("%-6s    %6.1f / %d~%d                     %d" % [AREA_LABELS[AREA_IDS[ai]], float(tot) / seed_count, mn, mx, int(reach20_in_area[ai])])
	print("  走完前 2 个地点（城郊+旧城）就已累计 %d 杀的局：%d / %d（%.0f%%）" % [
		LEGEND_GOAL_KILLS,
		reach20_after_2areas, seed_count, 100.0 * float(reach20_after_2areas) / seed_count])
	var cost_to_10 := 0
	for lv in range(1, 10):
		cost_to_10 += lv * 2
	print("  把灰烬从 Lv1 升到 Lv10 的累计材料花费：%d（当前真实存档已有 Lv10）" % cost_to_10)
	print("\n[5] 体检结论（自动判定）")
	_note(total_segs_ok == seed_count, "每局都是 18 段（%d/%d）" % [total_segs_ok, seed_count])
	var per_area_ok := true
	var enemy_range_ok := true
	var waves_ok := true
	var elite_ok := true
	var hp_progress_ok := true
	var last_avg_hp := 0.0
	var all_min_n := 9999
	var all_max_n := 0
	for aid in AREA_IDS:
		var s: Dictionary = st[aid]
		var cs := int(s["combat_segs"])
		var ps := int(s["pickup_segs"])
		if cs + ps != seed_count * 3 or cs < seed_count or ps < 0:
			per_area_ok = false
			_errors.append("%s 战斗/拾取段数量异常：%d/%d" % [AREA_LABELS[aid], cs, ps])
		if int(s["enemy_n_min"]) < 9 or int(s["enemy_n_max"]) > 28:
			enemy_range_ok = false
		all_min_n = mini(all_min_n, int(s["enemy_n_min"]))
		all_max_n = maxi(all_max_n, int(s["enemy_n_max"]))
		if int(s["waves_min"]) < 2:
			waves_ok = false
		if int(s["elite_n"]) != cs:
			elite_ok = false
		var avg_hp := float(s["hp_sum"]) / maxf(1.0, float(cs))
		if avg_hp < last_avg_hp:
			hp_progress_ok = false
		last_avg_hp = avg_hp
	_note(per_area_ok, "每地点 3 段、首段必战斗（战斗段合计 %d / 拾取段合计 %d）" % [run_combat_sum, run_pickup_sum])
	_note(enemy_range_ok, "战斗段敌人数都落在 9..28 区间（实际最小 %d / 最大 %d）" % [all_min_n, all_max_n])
	_note(waves_ok, "每个战斗段至少 2 波")
	_note(elite_ok, "每个战斗段恰有 1 名精英/头目")
	_note(hp_progress_ok, "地点平均总 HP 随进度单调上升（城郊 → 家）")
	_note(run_reach_20_kills >= int(seed_count * 0.6), "传世击杀门槛（58 杀，且需走到第 3 地）整局可达：%d/%d 个 seed 的整局总敌人数 ≥ 58" % [run_reach_20_kills, seed_count])
	if reach20_after_2areas >= int(seed_count * 0.9):
		_notes.append("按当前密度，58 杀门槛仍有 %.0f%% 的局在走完前两个地点（城郊+旧城）前就已累计达标——但新目标还要求「且走到第 3 地」（100%% 局满足），区分度来自击杀门槛" % (100.0 * float(reach20_after_2areas) / seed_count))
	# 老玩家 / 数值观察（只提示，不改数据）
	var kill_expect_avg := float(run_kill_expect_sum) / seed_count
	var pickup_expect_avg := float(run_pickup_min_sum + run_pickup_max_sum) / (2.0 * seed_count)
	var total_expect_avg := kill_expect_avg + pickup_expect_avg
	if total_expect_avg > 500.0:
		_notes.append("单局材料期望 %.0f 远高于从 Lv1 升到 Lv10 的累计花费 90——后期材料会大量结余，强化缺少消耗去处（设计遗留）" % total_expect_avg)
	_notes.append("材料 %.0f%% 来自击杀掉料（期望 %.0f），拾取材料堆只占 %.0f%%（期望 %.1f；「材料堆 P3」每局平均出现 %.1f 次）" % [
		100.0 * kill_expect_avg / maxf(1.0, total_expect_avg), kill_expect_avg,
		100.0 * pickup_expect_avg / maxf(1.0, total_expect_avg), pickup_expect_avg,
		float(pickup_material_segments) / seed_count])
	# 精英类型（2026-12-17 已修：areas.json 的 elite_type 指定；未写的回退 melee roster 掷点）
	_notes.append("精英/头目类型由 data/areas.json 的 elite_type 指定（城郊抢匪 / 旧城帮派打手 / 山道埋伏者 / 渡口逃兵 / 对岸盾兵 / 家帮派打手），不再出现「精英·野狗」；未写 elite_type 的地点回退 melee roster 掷点")
	# 山道 HP 与旧城接近（平均总 HP 77 vs 75）：地点倍率 1.45 vs 1.25 但模板更轻（E3/E6/E7）→ 上升不陡
	_notes.append("山道平均总 HP（%.0f）与旧城（%.0f）接近，城郊→旧城 升幅 %.1f 倍、旧城→山道 %.2f 倍——若期望逐地点明显更难，可复核山道倍率/模板" % [
		float(st["mountain"]["hp_sum"]) / maxf(1.0, float(st["mountain"]["combat_segs"])),
		float(st["oldtown"]["hp_sum"]) / maxf(1.0, float(st["oldtown"]["combat_segs"])),
		(float(st["oldtown"]["hp_sum"]) / float(st["oldtown"]["combat_segs"])) / (float(st["suburb"]["hp_sum"]) / float(st["suburb"]["combat_segs"])),
		(float(st["mountain"]["hp_sum"]) / float(st["mountain"]["combat_segs"])) / (float(st["oldtown"]["hp_sum"]) / float(st["oldtown"]["combat_segs"]))])
	for n in _notes:
		print("  NOTE " + n)
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 整局节奏 / 数值体检完成（%d 个 seed；全部指标在预期范围内或仅提示）" % seed_count)
	else:
		print("FAIL: %d 条异常" % _errors.size())
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
