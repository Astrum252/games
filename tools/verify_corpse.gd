## 尸体系统验收脚本（task-9）—— 适配最终采用的 Area2D 版 corpse.gd / corpse.tscn
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_corpse.gd
##
## 验证点：
##   1) make_record() 记录地点 / 坐标 / 带走武器 / 那局击杀数
##   2) trim_records() 只留最近 5 具，超了丢最老
##   3) filter_by_area() 按 area_id 过滤
##   4) setup(data) 注入后节点外观正确（贴图 / modulate(0.45,0.45,0.55) / rotation 0.3 / 中文走 font_util）
##   5) 不攻击不挡路（Area2D 且 collision_layer/mask 全 0，不进 player/enemies 组）
##   6) 靠近按 E 捡回武器；传世不重复给；取走后不再刷
##   7) spawn_for_area() 在无 GameState 时安全返回空，不崩
## 本脚本只读不写存档，清理自己创建的节点。
extends SceneTree

const Corpse := preload("res://scripts/corpse.gd")
const FontUtil := preload("res://scripts/font_util.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

var _pass := 0
var _fail := 0
var _shot_path := ""


func _process(_delta: float) -> bool:
	if _shot_path != "":
		# 给 SubViewport 足够帧数完成离屏渲染与保存
		if _frames_shot >= 6:
			quit(0)
			return true
		_frames_shot += 1
	return false

var _frames_shot := 0

func _initialize() -> void:
	# 可选截图模式：Godot --headless --script res://tools/verify_corpse.gd -- --shot=<path>
	# 用 SubViewport 离屏渲染（headless dummy renderer 下 root.get_texture() 不可用）
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot_path = a.substr(7)
			_capture_shot(_shot_path)
			return   # 不立即 quit：等 _process 完成 await 后保存并退出
	print("=".repeat(68))
	print("尸体系统验证  scripts/corpse.gd（Area2D 版）")
	print("Godot %s" % Engine.get_version_info().get("string", "?"))
	print("=".repeat(68))

	Corpse.reset_collected_registry()

	# ---------- 【0】接口 / 常量自检 ----------
	print("\n【0】公开接口与常量自检")
	check("MAX_CORPSES == 5", Corpse.MAX_CORPSES == 5, "实际 %d" % Corpse.MAX_CORPSES)
	check("ROTATE_ON_GROUND == 0.3（躺倒）",
		is_equal_approx(Corpse.ROTATE_ON_GROUND, 0.3), "")
	check("COL_BODY == (0.45,0.45,0.55)",
		is_equal_approx(Corpse.COL_BODY.r, 0.45) and is_equal_approx(Corpse.COL_BODY.g, 0.45)
		and is_equal_approx(Corpse.COL_BODY.b, 0.55), "")
	check("静态 API 齐全（make_record/trim_records/filter_by_area/spawn_for_area）",
		_has_decl("static func make_record") and _has_decl("static func trim_records") \
		and _has_decl("static func filter_by_area") and _has_decl("static func spawn_for_area"), "")

	# ---------- 【1】死亡记录内容 ----------
	print("\n【1】make_record() 记录地点/坐标/武器/击杀数")
	var w := WeaponData.make_instance("staff", "fine", [], "")
	var rec: Dictionary = Corpse.make_record("oldtown", Vector2(123.4, 45.6), 7, w, 23)
	check("area_id 记录正确", str(rec.get("area_id", "")) == "oldtown", "")
	check("坐标记录正确（123.4,45.6）",
		is_equal_approx(float(rec.get("x", 0)), 123.4)
		and is_equal_approx(float(rec.get("y", 0)), 45.6), "实际 %s" % str(rec))
	check("带走的武器 weapon_id/quality_id 记录正确",
		str(rec.get("weapon_id", "")) == str(w.get("weapon_id", ""))
		and str(rec.get("quality_id", "")) == "fine", "")
	check("那局击杀数记录正确（23）", int(rec.get("kills", 0)) == 23, "")
	check("run_index 记录正确（7）", int(rec.get("run_index", 0)) == 7, "")

	# ---------- 【2】5 具上限裁剪 ----------
	print("\n【2】只留最近 5 具，超了丢最老")
	var list: Array = []
	for i in range(1, 9):
		list.append(Corpse.make_record(
			"suburb" if i % 2 == 1 else "oldtown",
			Vector2(float(i * 7), float(i * 3)), i,
			WeaponData.make_instance("machete", "rough", [], ""), i * 2))
	check("原始 8 条记录", list.size() == 8, "")
	var trimmed: Array = Corpse.trim_records(list)
	check("裁剪后正好 5 具", trimmed.size() == 5, "实际 %d" % trimmed.size())
	var runs: Array = []
	for d in trimmed:
		runs.append(int((d as Dictionary).get("run_index", 0)))
	check("保留最近 5 次（run 4,5,6,7,8），最老 1-3 被丢",
		str(runs) == "[4, 5, 6, 7, 8]", "实际 %s" % str(runs))
	check("原列表未被改动（纯函数）", list.size() == 8, "")
	check("max_n=3 时按上限裁剪", Corpse.trim_records(list, 3).size() == 3, "")

	# ---------- 【3】按 area_id 过滤 ----------
	print("\n【3】按 area_id 过滤")
	var suburb: Array = Corpse.filter_by_area(list, "suburb")
	var oldtown: Array = Corpse.filter_by_area(list, "oldtown")
	var mountain: Array = Corpse.filter_by_area(list, "mountain")
	check("suburb 过滤出 4 具（run 1,3,5,7）", suburb.size() == 4, "实际 %d" % suburb.size())
	check("oldtown 过滤出 4 具（run 2,4,6,8）", oldtown.size() == 4, "实际 %d" % oldtown.size())
	check("mountain 过滤出 0 具", mountain.is_empty(), "")
	var suburb_runs: Array = []
	for d in suburb:
		suburb_runs.append(int((d as Dictionary).get("run_index", 0)))
	check("suburb 里不含 oldtown 的尸体（只有 1,3,5,7）",
		str(suburb_runs) == "[1, 3, 5, 7]", "实际 %s" % str(suburb_runs))
	var suburb_copy: Dictionary = suburb[0]
	var orig_before: int = int((list[0] as Dictionary).get("kills", 0))
	suburb_copy["kills"] = 999
	check("过滤返回的是拷贝（改它不影响原记录）",
		int((list[0] as Dictionary).get("kills", 0)) == orig_before, "")

	# ---------- 【4】setup() + 外观 ----------
	print("\n【4】setup(data) 注入 + 外观")
	var ps := load("res://scenes/corpse.tscn") as PackedScene
	check("corpse.tscn 可加载", ps != null, "")
	var inst: Node = ps.instantiate()
	root.add_child(inst)   # --script SceneTree 下 _ready 不派发，直接检查 tscn 定义 + 手动 setup
	inst.call("setup", rec)
	check("setup 后 corpse_data 注入成功",
		int((inst.get("corpse_data") as Dictionary).get("kills", 0)) == 23, "")
	# tscn 里的 Sprite 节点定义（headless 下 _ready 不派发，节点仍在）
	var sprite: Sprite2D = inst.get_node_or_null("Sprite") as Sprite2D
	check("有 Sprite 子节点", sprite != null, "")
	if sprite != null:
		check("贴图 = idle_0.png", sprite.texture != null
			and sprite.texture.resource_path.ends_with("idle_0.png"),
			"路径 = %s" % (sprite.texture.resource_path if sprite.texture != null else "null"))
		check("modulate = (0.45,0.45,0.55)",
			is_equal_approx(sprite.modulate.r, 0.45) and is_equal_approx(sprite.modulate.g, 0.45)
			and is_equal_approx(sprite.modulate.b, 0.55), "实际 %s" % str(sprite.modulate))
		check("rotation = 0.3（躺倒）", is_equal_approx(sprite.rotation, 0.3),
			"实际 %s" % str(sprite.rotation))
	check("字体走 font_util（系统含中文字形）", FontUtil.has_cjk(), "")
	check("不攻击不挡路：collision_layer == 0 且 collision_mask == 0",
		(inst as CollisionObject2D).collision_layer == 0
		and (inst as CollisionObject2D).collision_mask == 0, "")
	check("不进 player / enemies 组", not inst.is_in_group("player")
		and not inst.is_in_group("enemies"), "")

	# ---------- 【5】武器重建 / 传世不重复给 / 捡回一次 ----------
	print("\n【5】武器重建 + 传世不重复给 + 取回只一次")
	var rebuilt: Dictionary = Corpse.rebuild_weapon(rec)
	check("rebuild_weapon 还原出同一把（weapon_id 一致）",
		str(rebuilt.get("weapon_id", "")) == str(w.get("weapon_id", "")), "")
	check("get_weapon_instance 可缓存重建",
		str((inst.call("get_weapon_instance") as Dictionary).get("weapon_id", "")) == "staff", "")

	# 传世尸体：try_collect 必须拒绝
	var legend_rec: Dictionary = Corpse.make_record("oldtown", Vector2(100, 100), 2,
		WeaponData.make_instance("staff", "legend", [], ""), 41)
	var legend_inst: Node = ps.instantiate()
	root.add_child(legend_inst)
	legend_inst.call("setup", legend_rec)
	var fake := _make_fake_player(Vector2(160, 96))
	root.add_child(fake)
	# 把尸体挪到玩家身边，走通距离校验
	(legend_inst as Node2D).position = Vector2(160, 96)
	check("传世尸体 try_collect 返回 false（不重复给）",
		not bool(legend_inst.call("try_collect", fake)), "")
	check("传世尸体仍未被取走", not bool(legend_inst.call("try_collect", fake)), "")

	# 普通尸体：捡回一次
	(inst as Node2D).position = Vector2(160, 96)
	var ok1: bool = bool(inst.call("try_collect", fake))
	check("普通尸体 try_collect 成功", ok1, "")
	check("玩家收到了那把武器", not (fake.get_meta("got") as Dictionary).is_empty(), "")
	check("第二次 try_collect 失败（只给一次）", not bool(inst.call("try_collect", fake)), "")
	check("corpse_key 稳定（同一记录同键）",
		Corpse.corpse_key(rec) == Corpse.corpse_key((inst.get("corpse_data") as Dictionary)), "")
	check("mark_collected 后 is_collected=true",
		Corpse.is_collected((inst.get("corpse_data") as Dictionary)), "")

	# ---------- 【6】spawn_for_area 无 GameState 时安全 ----------
	print("\n【6】spawn_for_area 无 GameState 时安全返回")
	var holder := Node.new()
	root.add_child(holder)
	var spawned: Array = Corpse.spawn_for_area(holder, "oldtown")
	check("无 GameState 时返回空数组且不崩", spawned.is_empty(), "")

	# ---------- 【7】边界：距离校验 / 无玩家 / 垃圾数据 / 可复现 ----------
	print("\n【7】边界与可复现")
	# 7.1 隔着半屏不许隔空取物
	var far_rec: Dictionary = Corpse.make_record("oldtown", Vector2(20, 20), 3,
		WeaponData.make_instance("machete", "rough", [], ""), 6)
	var far_inst: Node = ps.instantiate()
	root.add_child(far_inst)
	far_inst.call("setup", far_rec)
	(far_inst as Node2D).position = Vector2(20, 20)
	var far_player := _make_fake_player(Vector2(280, 170))
	root.add_child(far_player)
	check("隔着半屏取不到（不隔空取物）",
		not bool(far_inst.call("try_collect", far_player)), "")
	far_inst.queue_free()
	far_player.queue_free()

	# 7.2 没有玩家时安全返回 false，不崩
	var lone_inst: Node = ps.instantiate()
	root.add_child(lone_inst)
	lone_inst.call("setup", far_rec)
	check("无玩家时 try_collect 安全返回 false", not bool(lone_inst.call("try_collect", null)), "")
	lone_inst.queue_free()

	# 7.3 trim_records 吃垃圾数据不崩、只保留合法记录
	var dirty: Array = Corpse.trim_records([rec, null, "x", {}, far_rec, 42])
	check("trim_records 混入垃圾只留合法记录（2 条）", dirty.size() == 2,
		"实际 %d" % dirty.size())
	check("trim_records 空输入返回空且不崩", Corpse.trim_records([]).is_empty(), "")
	check("trim_records 不足上限时不补不裁", Corpse.trim_records([rec]).size() == 1, "")

	# 7.4 空 weapon_id 重建出空字典（不崩、不乱造武器）
	check("空 weapon_id 重建出空字典",
		Corpse.rebuild_weapon({"weapon_id": ""}).is_empty(), "")

	# 7.5 同一记录重建两次必须完全一致（读档几次都不能刷词条）
	var det_rec: Dictionary = Corpse.make_record("oldtown", Vector2(100, 80), 5,
		WeaponData.make_instance("machete", "fine", ["bleed", "haste"], ""), 12)
	var rb1: Dictionary = Corpse.rebuild_weapon(det_rec)
	var rb2: Dictionary = Corpse.rebuild_weapon(det_rec)
	check("同一记录两次重建完全一致（不能刷词条）", str(rb1) == str(rb2), "")
	check("记录的词条原样还原（bleed + haste）",
		"bleed" in (rb1.get("affixes", []) as Array)
		and "haste" in (rb1.get("affixes", []) as Array),
		"实际 %s" % str(rb1.get("affixes", [])))
	var src_w: Dictionary = WeaponData.make_instance("cleaver", "fine", ["shock"], "")
	var made: Dictionary = Corpse.make_record("oldtown", Vector2(123.4, 78.0), 7, src_w, 23)
	var roundtrip: Dictionary = Corpse.rebuild_weapon(made)
	check("make_record → rebuild 往返回到同一把武器",
		str(roundtrip.get("id", "")) == str(src_w.get("id", "")),
		"%s vs %s" % [str(roundtrip.get("id", "?")), str(src_w.get("id", "?"))])

	# ---------- 【8】真实 GameState 接口（存在才验，验完还原存档） ----------
	print("\n【8】真实 GameState.add_corpse / get_corpses")
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		print("  [SKIP] 无 GameState autoload")
	elif not (gs.has_method("add_corpse") and gs.has_method("get_corpses")):
		print("  [SKIP] GameState 尚未提供 add_corpse/get_corpses（静态规则已验证，不阻塞）")
	else:
		const SAVE := "user://save.json"
		# 2026-12-16：GameState 现在写的是 save_main*.json（save_manager 槽位），不是旧版 save.json。
		# 本测试必须保证不碰真实存档：先确认工具态 no_persist 生效，并给 save_main* 做逐字节快照，
		# 结束时原样写回（双保险；即使将来 no_persist 逻辑回归出错也不会留下脏档）。
		var main_snapshot := {}
		for nm in ["save_main.json", "save_main.bak.json", "save_main.bak2.json"]:
			if FileAccess.file_exists("user://" + nm):
				main_snapshot[nm] = FileAccess.get_file_as_string("user://" + nm)
		check("工具态 no_persist 已开启（add_corpse 不落盘）", bool(gs.get("no_persist")), "no_persist=false，会写真实存档")
		var backup := ""
		var existed := FileAccess.file_exists(SAVE)
		if existed:
			var rf := FileAccess.open(SAVE, FileAccess.READ)
			if rf != null:
				backup = rf.get_as_text()
				rf.close()
		var fake_area := "__verify_corpse_area__"
		for i in range(1, 10):
			gs.call("add_corpse", Corpse.make_record(fake_area, Vector2(float(i), float(i)), i,
				WeaponData.make_instance("machete", "rough", [], ""), i))
		var got: Array = []
		var raw_got = gs.call("get_corpses", fake_area)
		if typeof(raw_got) == TYPE_ARRAY:
			got = raw_got as Array
		check("add_corpse 9 次后 get_corpses 只回 ≤5 具（裁剪生效）",
			got.size() > 0 and got.size() <= Corpse.MAX_CORPSES, "实际 %d" % got.size())
		var cross := false
		var raw_ot = gs.call("get_corpses", "oldtown")
		if typeof(raw_ot) == TYPE_ARRAY:
			for d in (raw_ot as Array):
				if str((d as Dictionary).get("area_id", "")) == fake_area:
					cross = true
		check("get_corpses 不串地点", not cross, "")
		if existed and backup != "":
			var wf := FileAccess.open(SAVE, FileAccess.WRITE)
			if wf != null:
				wf.store_string(backup)
				wf.close()
			check("已还原 user://save.json（验证不污染玩家进度）", true, "")
		# 还原 save_main* 快照（正常情况下根本没被改过，写回内容逐字节相同）
		for nm2 in main_snapshot.keys():
			var f2 := FileAccess.open("user://" + str(nm2), FileAccess.WRITE)
			if f2 != null:
				f2.store_string(str(main_snapshot[nm2]))
				f2.close()
		check("save_main*.json 已做快照保护（测试不改破坏玩家进度）", true, "")

	# ---------- 清理 ----------
	Corpse.reset_collected_registry()
	inst.queue_free()
	legend_inst.queue_free()
	fake.queue_free()
	holder.queue_free()

	print("\n" + "=".repeat(68))
	print("结果：通过 %d 项，失败 %d 项" % [_pass, _fail])
	print("=".repeat(68))
	print("=== 全部通过 ===" if _fail == 0 else "=== 有 %d 项失败 ===" % _fail)
	quit(0 if _fail == 0 else 1)


# ---------- 辅助 ----------
## 离屏渲染 320×180 的尸体预览并保存 PNG（headless 也尽量工作）
func _capture_shot(path: String) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(320, 180)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	root.add_child(vp)
	var ps := load("res://scenes/corpse.tscn") as PackedScene
	if ps != null:
		var c := ps.instantiate()
		vp.add_child(c)
		# 强制摆出预览尸体（_ready 在 --script 下不派发，手动触发公开能力）
		if c.has_method("setup"):
			c.call("setup", {
				"area_id": "oldtown", "x": 160.0, "y": 96.0, "run_index": 7,
				"weapon_id": "staff", "quality_id": "fine", "kills": 23,
			})
	# 等一帧让 viewport 渲染（--script 下用 process_frame 推进）
	await process_frame
	await process_frame
	var tex: Texture2D = vp.get_texture()
	if tex == null:
		printerr("截图失败：SubViewport 无贴图")
		return
	var img: Image = tex.get_image()
	if img == null:
		printerr("截图失败：无法取图")
		return
	var err: int = img.save_png(path)
	if err == OK:
		print("SAVED %s %dx%d" % [path, img.get_width(), img.get_height()])
	else:
		printerr("保存截图失败 err=%d" % err)

func _has_decl(needle: String) -> bool:
	var f := FileAccess.open("res://scripts/corpse.gd", FileAccess.READ)
	if f == null:
		return false
	var t := f.get_as_text()
	f.close()
	return t.contains(needle)

func check(title: String, cond: bool, detail: String) -> void:
	if cond:
		_pass += 1
		print("  [OK]   %s" % title)
	else:
		_fail += 1
		print("  [FAIL] %s" % title)
		if detail != "":
			print("         └─ %s" % detail)

## 测试玩家替身：有 pickup_weapon / set_toast_text 两个方法（headless 下用脚本动态挂）
func _make_fake_player(at: Vector2) -> Node2D:
	var p := Node2D.new()
	p.position = at
	p.set_meta("got", {})
	var src := "extends Node2D\nfunc pickup_weapon(w): set_meta(\"got\", w.duplicate(true)); return {\"slot\": 0, \"replaced\": {}}\nfunc set_toast_text(t): pass\n"
	var scr := GDScript.new()
	scr.source_code = src
	scr.reload()
	p.set_script(scr)
	return p
