## 拾取段验证：把某个地点推到拾取段，确认场景里真的生成了可拾取物
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_pickup.gd
extends SceneTree


func _initialize() -> void:
	var RunGen := load("res://scripts/run_generator.gd")
	var gen = RunGen.new()
	gen.generate_run(20241207)

	# 找到第一个拾取段
	var found := false
	var seg_data: Dictionary = {}
	var area_idx := 0
	var seg_idx := 0
	var areas: Array = gen.areas
	for ai in areas.size():
		var a = areas[ai]
		for si in a.segments.size():
			var s = a.segments[si]
			if not s.is_combat():
				seg_data = s.to_level_config()
				area_idx = ai
				seg_idx = si
				found = true
				break
		if found:
			break

	if not found:
		printerr("没找到拾取段")
		quit(1)
		return

	print("拾取段: %s 第 %d 段, reward=%s" % [
		seg_data.get("area_id", "?"), seg_idx + 1, str(seg_data.get("reward", "?"))])

	var gs := root.get_node_or_null("GameState")
	if gs == null:
		printerr("GameState 缺失")
		quit(1)
		return
	gs.set_meta("current_encounter", seg_data)

	var ps: PackedScene = load("res://scenes/battle.tscn")
	var sc := ps.instantiate()
	root.add_child(sc)
	await process_frame
	await process_frame
	await process_frame

	# 统计生成的拾取物：数场景树里的节点（group 是 _ready 才注册的，
	# 而且这里是 SceneTree 脚本，用 root 下的 group 查询不可靠）。
	var el := sc.get_node_or_null("Elements")
	var weapons: int = 0
	var items: int = 0
	if el != null:
		for c in el.get_children():
			var n: String = str(c.name).to_lower()
			var cls: Variant = c.get_script()
			if cls != null:
				var path: String = str(cls.resource_path)
				if path.contains("weapon_pickup"):
					weapons += 1
				elif path.contains("item_pickup"):
					items += 1
	print("生成：武器掉落 %d 个，道具掉落 %d 个" % [weapons, items])

	# 检查胜利判定没被误触发
	var finished_raw = sc.get("_finished")
	var finished: bool = (finished_raw == true)
	print("是否误判胜利: %s" % ("是（BUG）" if finished else "否"))

	var ok: bool = (weapons + items > 0) and not finished
	if ok:
		print("=== 拾取段正常 ===")
	else:
		print("=== 拾取段有问题 ===")

	# 截图（headless dummy 渲染下 get_texture 会刷 ERROR: texture_2d_get，跳过）
	if DisplayServer.get_name() == "headless":
		quit(0 if ok else 1)
		return
	var img: Image = root.get_texture().get_image()
	if img != null:
		DirAccess.make_dir_recursive_absolute("D:/works/games/_shots")
		img.save_png("D:/works/games/_shots/pickup_segment.png")

	quit(0 if ok else 1)
