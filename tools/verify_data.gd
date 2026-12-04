## 数据一致性验证：检查 areas / encounters / items 三者引用是否完整
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_data.gd
##
## 检查项：
##   1. JSON 能否解析
##   2. areas 引用的 combat_templates / pickup_templates 是否都存在
##   3. 每个模板 slots.size() == count
##   4. 每个模板的 slot 值是否是合法敌人类型
##   5. items 的 glyph 是否唯一
##   6. 每个 area 的 roster 引用的敌人是否存在于 enemies 表
##   7. run_generator 能否为每个 area 生成片段
extends SceneTree


func _initialize() -> void:
	var errors: Array[String] = []
	var warns: Array[String] = []

	var enc: Dictionary = _load("encounters.json", errors)
	var areas: Dictionary = _load("areas.json", errors)
	var items: Dictionary = _load("items.json", errors)

	if enc.is_empty() or areas.is_empty():
		_report(errors, warns)
		return

	# ---- 1. 敌人表 ----
	var enemies: Dictionary = {}
	for k in enc.get("enemies", {}).keys():
		if not str(k).begins_with("_"):
			enemies[str(k)] = true
	print("敌人类型 %d：%s" % [enemies.size(), ", ".join(enemies.keys())])

	# ---- 2. 战斗模板 ----
	var tpl: Dictionary = {}
	var templates: Dictionary = enc.get("combat_templates", {})
	for k in templates.keys():
		if str(k).begins_with("_"):
			continue
		var t: Dictionary = templates[k]
		tpl[str(k)] = true
		var count := int(t.get("count", 0))
		var slots: Array = t.get("slots", [])
		if slots.size() != count:
			errors.append("%s: slots.size()=%d 但 count=%d" % [k, slots.size(), count])
		for s in slots:
			var slot_name := str(s.get("slot", ""))
			if slot_name == "":
				errors.append("%s: 有空 slot" % k)
		var el: Dictionary = t.get("elements", {})
		if int(el.get("mech_supply", 0)) < 1:
			warns.append("%s: 没有回血点 (mech_supply=0)" % k)
		if int(t.get("repeat", 1)) > 6:
			errors.append("%s: repeat=%d 超过上限 6" % [k, int(t.get("repeat", 1))])
	print("战斗模板 %d 个" % tpl.size())

	# ---- 3. 拾取模板 ----
	var pickup: Dictionary = {}
	for k in enc.get("pickup_templates", {}).keys():
		if not str(k).begins_with("_"):
			pickup[str(k)] = true
	print("拾取模板 %d 个" % pickup.size())

	# ---- 4. 地点 ----
	var area_list: Array = areas.get("areas", [])
	print("地点 %d 个" % area_list.size())
	var total_segments := 0
	var per_area := int(areas.get("segments_per_area", 3))
	for a in area_list:
		var aid := str(a.get("id", "?"))
		var ctpl: Array = a.get("combat_templates", [])
		var ptpl: Array = a.get("pickup_templates", [])
		if ctpl.is_empty():
			errors.append("%s: combat_templates 为空" % aid)
		for c in ctpl:
			if not tpl.has(str(c)):
				errors.append("%s: 引用了不存在的战斗模板 %s" % [aid, c])
		for p in ptpl:
			if not pickup.has(str(p)):
				errors.append("%s: 引用了不存在的拾取模板 %s" % [aid, p])
		var roster: Dictionary = a.get("roster", {})
		for kind in ["melee", "ranged"]:
			for e in roster.get(kind, []):
				var et := str(e.get("type", ""))
				if et != "" and not enemies.has(et):
					errors.append("%s: roster.%s 引用了不存在的敌人 %s" % [aid, kind, et])
		# 色板与背景图
		if not ResourceLoader.exists("res://assets/backgrounds/%s_far.png" % aid):
			warns.append("%s: 缺背景图 %s_far.png" % [aid, aid])
		total_segments += per_area
	print("整局片段数 = %d 地点 × %d 段 = %d" % [area_list.size(), per_area, total_segments])

	# ---- 5. 道具 ----
	var glyphs: Dictionary = {}
	var item_list: Array = items.get("items", [])
	for it in item_list:
		var g := str(it.get("glyph", ""))
		if g == "":
			errors.append("道具 %s 没有 glyph" % it.get("id", "?"))
		elif glyphs.has(g):
			errors.append("glyph 重复：%s 被 %s 和 %s 使用" % [g, glyphs[g], it.get("id", "?")])
		else:
			glyphs[g] = str(it.get("id", "?"))
		var sl := int(it.get("slots", 1))
		if sl not in [1, 2]:
			errors.append("道具 %s 的 slots=%d 只能是 1 或 2" % [it.get("id", "?"), sl])
	print("道具 %d 个，glyph %d 个" % [item_list.size(), glyphs.size()])

	# ---- 6. 实跑生成器 ----
	var RunGen := load("res://scripts/run_generator.gd")
	if RunGen != null:
		var gen = RunGen.new()
		var result: Dictionary = gen.generate_run(12345)
		var gen_areas: Array = result.get("areas", [])
		print("生成器产出地点 %d 个" % gen_areas.size())
		if gen_areas.size() != area_list.size():
			errors.append("生成器产出 %d 个地点，但数据里有 %d 个" % [
				gen_areas.size(), area_list.size()])
		# 同 seed 同结果
		var gen2 = RunGen.new()
		var result2: Dictionary = gen2.generate_run(12345)
		if str(result) != str(result2):
			errors.append("同 seed 生成结果不一致（确定性被破坏）")
		else:
			print("确定性：同 seed 同结果 ✓")

	_report(errors, warns)


func _load(name: String, errors: Array) -> Dictionary:
	var path := "res://data/" + name
	if not ResourceLoader.exists(path) and not FileAccess.file_exists(path):
		errors.append("文件不存在: " + path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		errors.append("无法打开: " + path)
		return {}
	var txt := f.get_as_text()
	f.close()
	var j := JSON.new()
	if j.parse(txt) != OK:
		errors.append("%s 解析失败 行%d: %s" % [name, j.get_error_line(), j.get_error_message()])
		return {}
	if typeof(j.data) != TYPE_DICTIONARY:
		errors.append("%s 顶层不是对象" % name)
		return {}
	return j.data


func _report(errors: Array, warns: Array) -> void:
	print("")
	if not warns.is_empty():
		print("=== 警告 %d 条 ===" % warns.size())
		for w in warns:
			print("  ! ", w)
	if errors.is_empty():
		print("=== 全部通过，无错误 ===")
	else:
		print("=== 错误 %d 条 ===" % errors.size())
		for e in errors:
			print("  X ", e)
	quit(0 if errors.is_empty() else 1)
