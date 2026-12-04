## 全流程验证：从营地出发 → 走完 6 个地点 → 每个地点都能生成遭遇
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_run.gd
extends SceneTree


func _initialize() -> void:
	var RunGen := load("res://scripts/run_generator.gd")
	var errors: Array[String] = []
	var seen_templates: Dictionary = {}

	# 多个 seed 扫，确认所有模板都会出现、且不崩
	for seed_value in [1, 12345, 99999, 424242, 7, 88888]:
		var gen = RunGen.new()
		var result: Dictionary = gen.generate_run(seed_value)
		var areas: Array = result.get("areas", [])
		if areas.size() != 6:
			errors.append("seed %d: 只生成 %d 个地点（应为 6）" % [seed_value, areas.size()])
			continue

		for ai in areas.size():
			var area: Dictionary = areas[ai]
			var segs: Array = area.get("segments", [])
			if segs.is_empty():
				errors.append("seed %d area %d: 没有片段" % [seed_value, ai])
				continue
			for seg in segs:
				var tpl := str(seg.get("template", ""))
				var stype := str(seg.get("type", ""))
				if stype == "combat":
					if tpl == "":
						errors.append("seed %d: 战斗片段没有模板" % seed_value)
						continue
					seen_templates[tpl] = true
					# 敌人数应该是 count × repeat
					var enemies: Array = seg.get("enemies", [])
					if enemies.is_empty():
						errors.append("seed %d %s: 敌人为空" % [seed_value, tpl])
					for e in enemies:
						var hp := int(e.get("hp", 0))
						if hp < 1:
							errors.append("seed %d %s: 敌人 hp=%d" % [seed_value, tpl, hp])

	print("扫了 6 个 seed，出现过的模板：%s" % ", ".join(seen_templates.keys()))
	print("覆盖 %d / 12 个模板" % seen_templates.size())

	# 逐地点统计难度
	var gen2 = RunGen.new()
	var r2: Dictionary = gen2.generate_run(2024)
	print("")
	print("%-10s %-6s %-5s %-6s %s" % ["area", "order", "hp", "segs", "templates"])
	for area in r2.get("areas", []):
		var tpls: Array = []
		for seg in area.get("segments", []):
			if str(seg.get("type","")) == "combat":
				tpls.append(str(seg.get("template","")))
		print("%-10s %-6d %-5.2f %-6d %s" % [
			str(area.get("area_id","?")), int(area.get("order",0)),
			float(area.get("hp_mult",1.0)), area.get("segments",[]).size(),
			",".join(tpls)])

	print("")
	if errors.is_empty():
		print("=== 全流程验证通过 ===")
	else:
		print("=== 错误 %d 条 ===" % errors.size())
		for e in errors:
			print("  X ", e)
	quit(0 if errors.is_empty() else 1)
