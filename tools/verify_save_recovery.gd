## 存档损坏恢复验证
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_save_recovery.gd
##
## 重要：使用独立槽位 "vtest"，绝不碰玩家的真实存档 "main"。
## （第一次写这个测试时用了 main，把自己的存档写坏了——必须隔离。）
extends SceneTree

const SLOT := "vtest"
const REQUIRED := {"version": 2, "inventory": {}}


func _initialize() -> void:
	var dir := "user://"
	var main := dir + "save_" + SLOT + ".json"
	var bak := dir + "save_" + SLOT + ".bak.json"
	var bak2 := dir + "save_" + SLOT + ".bak2.json"
	var errs: Array[String] = []

	# 先清掉上次测试残留
	for p in [main, bak, bak2]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))

	print("=== 存档损坏恢复（槽位 %s）===" % SLOT)

	var sm_script := load("res://scripts/save_manager.gd")
	if sm_script == null:
		printerr("save_manager.gd 加载失败")
		quit(1)
		return
	var sm = sm_script.new()

	# ---- 1. 连续保存两次，制造备份 ----
	var d1 := {"version": 2, "inventory": {}, "materials": 111, "tag": "第一次"}
	var d2 := {"version": 2, "inventory": {}, "materials": 222, "tag": "第二次"}
	var ok1: bool = sm.call("save_safe", d1, SLOT)
	var ok2: bool = sm.call("save_safe", d2, SLOT)
	print("  保存两次: %s / %s" % [str(ok1), str(ok2)])
	if not ok1 or not ok2:
		errs.append("save_safe 返回 false（校验未通过）")
	print("  主文件: %s   备份: %s" % [
		str(FileAccess.file_exists(main)), str(FileAccess.file_exists(bak))])
	if not FileAccess.file_exists(main):
		errs.append("主文件未生成")
	if not FileAccess.file_exists(bak):
		errs.append("备份未生成（连续保存两次应当产生 .bak）")

	# ---- 2. 读回来确认是第二次的数据 ----
	var r1: Dictionary = sm.call("load_safe", SLOT)
	print("  当前: materials=%d tag=%s" % [
		int(r1.get("materials", -1)), str(r1.get("tag", ""))])
	if int(r1.get("materials", -1)) != 222:
		errs.append("读回的不是最后一次保存的数据（materials=%d，应为 222）" % int(r1.get("materials", -1)))

	# ---- 3. 故意写坏主文件 ----
	var f := FileAccess.open(main, FileAccess.WRITE)
	if f == null:
		printerr("无法写主文件")
		sm.free()
		quit(1)
		return
	f.store_string('{"version": 2, "materials": 999, "trunc')
	f.close()
	print("  已把主文件截断成非法 JSON")

	# ---- 4. 应从备份恢复（拿到 111，不是 999，也不为空）----
	var r2: Dictionary = sm.call("load_safe", SLOT)
	var src := ""
	if sm.has_method("source_of_last_load"):
		src = str(sm.call("source_of_last_load"))
	print("  恢复后: materials=%d tag=%s 来源=%s" % [
		int(r2.get("materials", -1)), str(r2.get("tag", "")), src])

	if r2.is_empty():
		errs.append("主文件损坏时返回空字典（应从备份恢复）")
	elif int(r2.get("materials", -1)) == 999:
		errs.append("读到了损坏文件里的假数据 999（没走备份）")
	elif int(r2.get("materials", -1)) != 111:
		errs.append("恢复的数据不对（materials=%d，应为 111）" % int(r2.get("materials", -1)))
	else:
		print("  OK 成功从备份恢复")

	# ---- 5. 三份全坏 → 空字典且不崩 ----
	for p in [main, bak, bak2]:
		if FileAccess.file_exists(p):
			var w := FileAccess.open(p, FileAccess.WRITE)
			if w != null:
				w.store_string("GARBAGE")
				w.close()
	var r3: Dictionary = sm.call("load_safe", SLOT)
	print("")
	print("  三份全坏后读取: %s" % ("空 OK（不崩溃）" if r3.is_empty() else "非空 FAIL"))
	if not r3.is_empty():
		errs.append("三份全坏时仍返回了数据")

	# ---- 6. 清理测试残留 ----
	for p in [main, bak, bak2, dir + "save_" + SLOT + ".corrupt.json"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("  测试文件已清理")

	sm.free()

	print("")
	if errs.is_empty():
		print("=== 全部通过 ===")
		for i in 6:
			pass
		quit(0)
	else:
		print("=== 失败 %d 项 ===" % errs.size())
		for e in errs:
			print("  X ", e)
		quit(1)
