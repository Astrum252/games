## 临时探针：验证 spawn_for_area 接上真实 GameState 后确实能刷出尸体（跑完即删）
extends SceneTree

const Corpse := preload("res://scripts/corpse.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const SAVE := "user://save.json"

func _initialize() -> void:
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		print("NO GAMESTATE"); quit(1); return

	# 备份存档
	var backup := ""
	var existed := FileAccess.file_exists(SAVE)
	if existed:
		var rf := FileAccess.open(SAVE, FileAccess.READ)
		if rf != null:
			backup = rf.get_as_text(); rf.close()

	var area := "suburb"
	var n0: int = (gs.call("get_corpses", area) as Array).size()

	# 造 2 具该地点的尸体 + 1 具别的地点
	gs.call("add_corpse", Corpse.make_record(area, Vector2(80, 60), 1,
		WeaponData.make_instance("machete", "rough", [], ""), 3))
	gs.call("add_corpse", Corpse.make_record(area, Vector2(200, 120), 2,
		WeaponData.make_instance("staff", "fine", [], ""), 11))
	gs.call("add_corpse", Corpse.make_record("oldtown", Vector2(50, 50), 3,
		WeaponData.make_instance("cleaver", "rough", [], ""), 7))

	var holder := Node2D.new()
	root.add_child(holder)
	var spawned: Array = Corpse.spawn_for_area(holder, area)
	print("SPAWNED=", spawned.size(), " (expected 2, baseline was ", n0, ")")
	var ok_pos := true
	for c in spawned:
		var p: Vector2 = (c as Node2D).position
		print("  corpse at ", p, " weapon=", str((c.call("get_weapon_instance") as Dictionary).get("weapon_id", "")))
		if p.x < 12.0 or p.x > 308.0 or p.y < 14.0 or p.y > 166.0:
			ok_pos = false
	print("POSITIONS_IN_BOUNDS=", ok_pos)
	print("INTERACTABLES=", root.get_tree().get_nodes_in_group("interactables").size())

	# 再刷一次：已刷过的（未取走）应该还能出现；取走一具后应该不再出现
	if not spawned.is_empty():
		var first = spawned[0]
		var fake := Node2D.new()
		var scr := GDScript.new()
		scr.source_code = "extends Node2D\nfunc pickup_weapon(w): return {\"slot\":0,\"replaced\":{}}\nfunc set_toast_text(t): pass\n"
		scr.reload()
		fake.set_script(scr)
		fake.position = (first as Node2D).position
		root.add_child(fake)
		var got: bool = bool(first.call("try_collect", fake))
		print("COLLECT_OK=", got)
		fake.queue_free()

	holder.queue_free()

	# 还原存档
	if existed and backup != "":
		var wf := FileAccess.open(SAVE, FileAccess.WRITE)
		if wf != null:
			wf.store_string(backup); wf.close()
		print("SAVE_RESTORED")
	quit(0)
