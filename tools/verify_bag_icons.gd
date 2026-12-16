## 背包格子图标验证（2026-12-16 晚）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_bag_icons.gd
## 只读资源与内存数据（--script 自动 no_persist），不碰真实存档。
##   1) 资源：20 个道具 × assets/sprites/items/<id>.png 都存在且可加载（8×8）；8 把武器 × weapons/<weapon_id>.png 都存在（16×16）
##   2) 面板：12 个格子都挂了 SlotArt 图标层；空格不画图标、不显示字
##   3) 道具格：显示对应道具图标、不显示单字；数量角标保留（>1 才显示）；重物第二格同样有图标但淡化 0.42
##   4) 武器格：主手/备用都显示武器图标（按 weapon_id 查，16×16），按品质着色（粗制灰白 / 优良蓝 / 传世金）
##   5) 兼容旧存档：武器只有 id="machete_rough" 没有 weapon_id 时也能找到图标
##   6) 缺图回退：图标缓存强制置空 → 同一格退回单字（药/柴）且 alpha 正确；恢复后重新显示图标
##   7) 选中格移动/关闭再打开后图标仍正确；超出容量的格子变淡且不画图标
##   8) get_slot_visual 摘要与实际节点一致
extends SceneTree

var _errors: Array[String] = []
var _pass := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var ItemData := load("res://scripts/item_data.gd")
	var idata = ItemData.new()
	var items: Array = idata.get_all() if idata.has_method("get_all") else []
	print("\n[1] 图标资源齐全")
	var missing_items: Array = []
	for it in items:
		var iid := str((it as Dictionary).get("id", ""))
		var p := "res://assets/sprites/items/%s.png" % iid
		if not (ResourceLoader.exists(p) and load(p) is Texture2D):
			missing_items.append(iid)
	_check(items.size() == 20, "道具表共 20 个（%d）" % items.size())
	_check(missing_items.is_empty(), "20 个道具图标全部存在且可加载（缺 %s）" % str(missing_items))
	var WeaponData := load("res://scripts/weapon_data.gd")
	var wbases: Array = WeaponData.get_all_base()
	var missing_w: Array = []
	for w in wbases:
		var wid := str((w as Dictionary).get("id", ""))
		var p2 := "res://assets/sprites/weapons/%s.png" % wid
		if not (ResourceLoader.exists(p2) and load(p2) is Texture2D):
			missing_w.append(wid)
	_check(wbases.size() == 8, "基础武器 8 把（%d）" % wbases.size())
	_check(missing_w.is_empty(), "8 个武器图标全部存在且可加载（缺 %s）" % str(missing_w))
	var t_it: Texture2D = load("res://assets/sprites/items/medicine.png")
	var t_w: Texture2D = load("res://assets/sprites/weapons/machete.png")
	_check(t_it.get_width() == 8 and t_it.get_height() == 8, "道具图标为 8×8（%dx%d）" % [t_it.get_width(), t_it.get_height()])
	_check(t_w.get_width() == 16 and t_w.get_height() == 16, "武器图标为 16×16（%dx%d）" % [t_w.get_width(), t_w.get_height()])

	print("\n[2] 面板与图标层")
	var bag: Control = (load("res://scenes/bag_panel.tscn") as PackedScene).instantiate()
	root.add_child(bag)
	await process_frame
	var inv: RefCounted = load("res://scripts/inventory.gd").new()
	inv.set_weapon(0, WeaponData.make_instance("machete", "rough", [], ""))
	inv.set_weapon(1, WeaponData.make_instance("staff", "legend", [], ""))
	bag.call("bind_inventory", inv)
	bag.call("open_bag")
	var arts: Array = bag.get("_arts")
	_check(arts.size() == 12, "12 个格子各有一个图标层（%d）" % arts.size())
	var vis0: Dictionary = bag.call("get_slot_visual", 0)
	_check(bool(vis0["has_icon"]) and str(vis0["icon_path"]).ends_with("assets/sprites/weapons/machete.png"), "主手格显示柴刀图标（%s）" % str(vis0["icon_path"]))
	_check(str(vis0["glyph"]) == "", "有图标时不再显示单字「柴」")
	var vis1: Dictionary = bag.call("get_slot_visual", 1)
	_check(bool(vis1["has_icon"]) and str(vis1["icon_path"]).ends_with("assets/sprites/weapons/staff.png"), "备用格显示长棍图标（%s）" % str(vis1["icon_path"]))
	var gold := Color.from_string("#ffd24a", Color(1, 1, 1, 1))
	var rough := Color.from_string("#e8e8e8", Color(1, 1, 1, 1))
	_check((vis1["tint"] as Color).is_equal_approx(gold), "传世长棍按品质着金色（%s）" % str(vis1["tint"]))
	_check((vis0["tint"] as Color).is_equal_approx(rough), "粗制柴刀为灰白品质色（%s）" % str(vis0["tint"]))
	_check(absf(float(vis0["icon_size"]) - 16.0) < 0.01, "武器图标绘制边长 16（%s）" % str(vis0["icon_size"]))
	var vis_empty: Dictionary = bag.call("get_slot_visual", 2)
	_check(not bool(vis_empty["has_icon"]) and str(vis_empty["glyph"]) == "" and str(vis_empty["count_text"]) == "", "空格：不画图标、无单字、无数量")
	var art_rect: Rect2 = (arts[0] as Control).get_global_rect()
	var slot_rect: Rect2 = (bag.get_node("MainBox/Grid/Slot0") as Control).get_global_rect()
	_check(absf(art_rect.size.x - slot_rect.size.x) < 0.01 and absf(art_rect.size.y - slot_rect.size.y) < 0.01, "图标层铺满格子（%s vs %s）" % [str(art_rect.size), str(slot_rect.size)])
	_check((arts[0] as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE, "图标层不拦截鼠标")

	print("\n[3] 道具格")
	inv.add_item("medicine", 2)
	inv.add_item("bandage", 1)
	inv.add_item("rope_hook", 1)      # 占 2 格
	inv.add_item("stimulant", 3)
	inv.add_item("crowbar", 1)        # 占 2 格
	bag.call("refresh")
	# 布局：s0 machete, s1 staff, s2 medicine×2, s3 bandage, s4+s5 rope_hook, s6 stimulant×3, s7+s8 crowbar, 其余空
	var v2: Dictionary = bag.call("get_slot_visual", 2)
	_check(bool(v2["has_icon"]) and str(v2["icon_path"]).ends_with("assets/sprites/items/medicine.png"), "伤药格显示伤药图标")
	_check(str(v2["glyph"]) == "" and str(v2["count_text"]) == "2", "伤药：无单字、数量角标 2（%s）" % str(v2["count_text"]))
	_check(absf(float(v2["icon_size"]) - 16.0) < 0.01, "8×8 道具图标按 16px 原位放大（%s）" % str(v2["icon_size"]))
	_check((v2["tint"] as Color).is_equal_approx(Color(1, 1, 1, 1)), "重物头部不透明（alpha=%s）" % str((v2["tint"] as Color).a))
	var v3: Dictionary = bag.call("get_slot_visual", 3)
	_check(bool(v3["has_icon"]) and str(v3["icon_path"]).ends_with("assets/sprites/items/bandage.png") and str(v3["count_text"]) == "", "止血草图标显示；数量 1 不显角标")
	var v4: Dictionary = bag.call("get_slot_visual", 4)
	var v5: Dictionary = bag.call("get_slot_visual", 5)
	_check(bool(v4["has_icon"]) and str(v4["icon_path"]).ends_with("assets/sprites/items/rope_hook.png"), "绳钩第 1 格 = 绳钩图标")
	_check(bool(v5["has_icon"]) and str(v5["icon_path"]).ends_with("assets/sprites/items/rope_hook.png"), "绳钩第 2 格 = 同一图标（跨格读成一件东西）")
	_check(absf((v4["tint"] as Color).a - 1.0) < 0.01 and absf((v5["tint"] as Color).a - 0.42) < 0.01, "绳钩第 2 格淡化到 0.42（%s / %s）" % [str((v4["tint"] as Color).a), str((v5["tint"] as Color).a)])
	_check(str(v5["count_text"]) == "" and str(v4["count_text"]) == "", "重物数量角标只在头部（有 1 件时不显）")
	var v6: Dictionary = bag.call("get_slot_visual", 6)
	_check(bool(v6["has_icon"]) and str(v6["icon_path"]).ends_with("assets/sprites/items/stimulant.png") and str(v6["count_text"]) == "3", "兴奋剂 ×3：图标 + 角标 3")
	var v8: Dictionary = bag.call("get_slot_visual", 8)
	_check(bool(v8["has_icon"]) and str(v8["icon_path"]).ends_with("assets/sprites/items/crowbar.png") and absf((v8["tint"] as Color).a - 0.42) < 0.01, "撬棍第 2 格：图标淡化 0.42")
	var all_icons_ok := true
	var seen := {}
	for i in 12:
		var v: Dictionary = bag.call("get_slot_visual", i)
		if i >= 9:
			if bool(v["has_icon"]) or str(v["glyph"]) != "":
				all_icons_ok = false
		else:
			if not bool(v["has_icon"]):
				all_icons_ok = false
			seen[str(v["icon_path"])] = true
	_check(all_icons_ok, "占用格全部有图标、空格全部无图标无字")
	_check(seen.size() == 7, "出现 7 种不同图标（柴刀/长棍/伤药/止血草/绳钩/兴奋剂/撬棍）：%d" % seen.size())

	print("\n[4] 品质着色")
	var fine_w: Dictionary = WeaponData.make_instance("spear", "fine", [], "")
	inv.set_weapon(0, fine_w)
	bag.call("refresh")
	var v0b: Dictionary = bag.call("get_slot_visual", 0)
	var blue := Color.from_string("#4a9eff", Color(1, 1, 1, 1))
	_check(bool(v0b["has_icon"]) and str(v0b["icon_path"]).ends_with("assets/sprites/weapons/spear.png") and (v0b["tint"] as Color).is_equal_approx(blue), "换优良长枪：图标变为 spear，着蓝（%s）" % str(v0b["tint"]))
	inv.set_weapon(0, {"weapon_id": "sling", "quality_id": "rough", "color": "#e8e8e8", "name": "投石索"})
	bag.call("refresh")
	var v0c: Dictionary = bag.call("get_slot_visual", 0)
	_check(bool(v0c["has_icon"]) and str(v0c["icon_path"]).ends_with("assets/sprites/weapons/sling.png"), "投石索图标显示")
	inv.set_weapon(0, {"weapon_id": "warhammer", "name": "重锤"})      # 没有 color / quality_id
	bag.call("refresh")
	var v0d: Dictionary = bag.call("get_slot_visual", 0)
	_check(bool(v0d["has_icon"]) and (v0d["tint"] as Color).is_equal_approx(Color(1, 1, 1, 1)), "无品质色字段的武器保持原色（%s）" % str(v0d["tint"]))

	print("\n[5] 旧存档武器只有 id")
	inv.set_weapon(0, {"id": "machete_rough", "name": "柴刀"})
	bag.call("refresh")
	var v0e: Dictionary = bag.call("get_slot_visual", 0)
	_check(bool(v0e["has_icon"]) and str(v0e["icon_path"]).ends_with("assets/sprites/weapons/machete.png"), "只有 id=machete_rough 也能解析到 machete 图标")
	var fake_w = bag.call("weapon_icon_for", {"id": "nonexistent_fine", "name": "无图"})
	_check(fake_w == null, "未知武器返回 null（回退单字）")
	inv.set_weapon(0, {"id": "nonexistent_fine", "name": "无图刀"})
	bag.call("refresh")
	var v0f: Dictionary = bag.call("get_slot_visual", 0)
	_check(not bool(v0f["has_icon"]) and str(v0f["glyph"]) == "无", "未知武器缺图 → 回退单字「无」")

	print("\n[6] 缺图回退单字")
	# 恢复主手为正常武器、再测道具缺图回退：把缓存里伤药图标强制置空（模拟资源被裁剪）
	inv.set_weapon(0, WeaponData.make_instance("machete", "rough", [], ""))
	bag.call("refresh")
	# 只让这几项查找失败（模拟资源被裁剪/加载失败）：负缓存 value=null 表示「缺图」
	bag.set("_icon_cache", {"items:medicine": null, "items:rope_hook": null, "weapons:machete": null})
	bag.call("refresh")
	var v2f: Dictionary = bag.call("get_slot_visual", 2)
	_check(not bool(v2f["has_icon"]) and str(v2f["glyph"]) == "药" and absf(float(v2f["glyph_alpha"]) - 1.0) < 0.01, "伤药缺图 → 回退单字「药」、不透明（%s / %s）" % [str(v2f["glyph"]), str(v2f["glyph_alpha"])])
	_check(str(v2f["count_text"]) == "2", "回退单字时数量角标仍在（%s）" % str(v2f["count_text"]))
	var v5f: Dictionary = bag.call("get_slot_visual", 5)
	_check(not bool(v5f["has_icon"]) and str(v5f["glyph"]) == "绳" and absf(float(v5f["glyph_alpha"]) - 0.42) < 0.01, "重物第二格缺图 → 单字「绳」淡化 0.42（%s / %s）" % [str(v5f["glyph"]), str(v5f["glyph_alpha"])])
	_check(str(v5f["count_text"]) == "", "重物第二格回退单字时仍不显数量（角标只在头部）")
	var v0g: Dictionary = bag.call("get_slot_visual", 0)
	_check(not bool(v0g["has_icon"]) and str(v0g["glyph"]) == "柴" and bool(v0g["tint"].is_equal_approx(Color(1, 1, 1, 1))), "武器缺图 → 回退单字「柴」（%s）" % str(v0g["glyph"]))
	var v1g: Dictionary = bag.call("get_slot_visual", 1)
	_check(bool(v1g["has_icon"]) and str(v1g["icon_path"]).ends_with("staff.png"), "未被置空的备用长棍仍显示图标（回退按格独立）")
	# 清空缓存重新 refresh：资源在，图标应恢复
	bag.set("_icon_cache", {})
	bag.call("refresh")
	var v2r: Dictionary = bag.call("get_slot_visual", 2)
	_check(bool(v2r["has_icon"]) and str(v2r["icon_path"]).ends_with("assets/sprites/items/medicine.png") and str(v2r["glyph"]) == "", "清掉负缓存后刷新：伤药图标恢复、单字清空")
	_check(str(v2r["count_text"]) == "2", "图标恢复后角标仍为 2")
	var v0r: Dictionary = bag.call("get_slot_visual", 0)
	_check(bool(v0r["has_icon"]) and str(v0r["icon_path"]).ends_with("assets/sprites/weapons/machete.png") and str(v0r["glyph"]) == "", "清掉负缓存后主手武器图标也恢复（单字清空）")
	var v5r: Dictionary = bag.call("get_slot_visual", 5)
	_check(bool(v5r["has_icon"]) and absf((v5r["tint"] as Color).a - 0.42) < 0.01, "清掉负缓存后重物第二格图标恢复且仍淡化 0.42")

	print("\n[7] 选择移动 / 关闭重开 / 超容量")
	bag.set("selected", 4)
	bag.call("refresh")
	var v4s: Dictionary = bag.call("get_slot_visual", 4)
	_check(bool(v4s["has_icon"]) and absf((v4s["tint"] as Color).a - 1.0) < 0.01, "选中第 5 格（绳钩头）：图标正常、不变淡")
	bag.call("close_bag")
	_check(not bool(bag.call("is_open")), "close_bag 后关闭")
	bag.call("open_bag")
	var v3r: Dictionary = bag.call("get_slot_visual", 3)
	_check(bool(v3r["has_icon"]) and str(v3r["icon_path"]).ends_with("assets/sprites/items/bandage.png"), "关闭再打开后图标仍在")
	var small: RefCounted = load("res://scripts/inventory.gd").new()
	small.set("capacity", 4)
	bag.call("bind_inventory", small)
	small.call("add_item", "medicine", 1)
	bag.call("refresh")
	var v0h: Dictionary = bag.call("get_slot_visual", 0)
	var v4h: Dictionary = bag.call("get_slot_visual", 4)
	_check(bool(v0h["has_icon"]) and str(v0h["icon_path"]).ends_with("assets/sprites/items/medicine.png"), "缩小容量到 4：第 1 格仍显示伤药图标")
	_check(not bool(v4h["has_icon"]) and str(v4h["glyph"]) == "" and str(v4h["count_text"]) == "", "超出容量的格子不画图标不显字（且面板变淡）")

	print("\n[8] 资源缓存与关闭释放")
	var c2: Dictionary = bag.get("_icon_cache")
	_check(c2.has("items:medicine") and c2["items:medicine"] != null, "图标缓存在首次加载后命中（items:medicine）")
	bag.queue_free()
	await process_frame
	await process_frame
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 背包图标验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
