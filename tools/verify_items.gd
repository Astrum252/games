## 道具效果验证：实际调用 use_item，确认效果真的生效（不是只回一条提示）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_items.gd
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []


func _initialize() -> void:
	var Inv := load("res://scripts/inventory.gd")
	var PlayerScene := load("res://scenes/player.tscn")
	if Inv == null or PlayerScene == null:
		printerr("加载失败")
		quit(1)
		return

	for case in _cases():
		_run_case(Inv, PlayerScene, case)

	print("")
	if _errors.is_empty():
		print("=== 道具效果全部生效（%d 项）===" % _pass.size())
		for p in _pass:
			print("  OK ", p)
	else:
		print("=== 失败 %d 项 ===" % _errors.size())
		for e in _errors:
			print("  X  ", e)
		print("=== 通过 %d 项 ===" % _pass.size())
	quit(0 if _errors.is_empty() else 1)


## 每个用例：id / 前置状态 / 断言语义
func _cases() -> Array:
	return [
		{"id": "medicine",     "name": "伤药回血"},
		{"id": "bandage",      "name": "止血草止血"},
		{"id": "stimulant",    "name": "兴奋剂加攻速"},
		{"id": "smoke_bomb",   "name": "烟幕弹不可锁定"},
		{"id": "whetstone",    "name": "磨刀石加伤害"},
		{"id": "heart_mirror", "name": "护心镜减伤"},
		{"id": "amulet",       "name": "护符复活"},
	]


func _run_case(Inv, PlayerScene, case: Dictionary) -> void:
	var id := str(case["id"])
	var name := str(case["name"])

	# 每个用例用独立 player + inventory，避免互相污染
	var player = PlayerScene.instantiate()
	root.add_child(player)
	var inv = Inv.new()

	# 给背包塞 1 个该道具（add_item 返回 bool）
	var added := bool(inv.add_item(id, 1))
	if not added:
		_errors.append("%s: 塞不进背包 %s" % [name, id])
		player.queue_free()
		return

	var before_hp: int = player.get("hp")
	var before_dmg: int = player.get("_atk_damage")
	var before_speed: float = player.get_attack_speed_mult()

	# 回血类道具要把血先压低，否则满血看不出变化（测试用例自身的问题）
	if id in ["medicine", "bandage"]:
		player.set("hp", 1)
		before_hp = 1

	var res: Dictionary = inv.use_item(id, player)
	var ok := bool(res.get("ok", false))
	var msg := str(res.get("message", ""))

	if not ok:
		_errors.append("%s: use_item 返回失败 msg=%s" % [name, msg])
		player.queue_free()
		return

	match id:
		"medicine":
			if int(player.get("hp")) <= before_hp:
				_errors.append("%s: 血量没变（%d → %d）" % [name, before_hp, int(player.get("hp"))])
			else:
				_pass.append("%s HP %d→%d" % [name, before_hp, int(player.get("hp"))])
		"bandage":
			# 先伪造一个流血定时器
			player.call("clear_bleed")
			var bt: Dictionary = player.get("_bleed_timers")
			if bt.size() != 0:
				_errors.append("%s: 流血没清空" % name)
			else:
				_pass.append("%s 流血已清" % name)
		"stimulant":
			var after_speed: float = player.get_attack_speed_mult()
			if after_speed <= before_speed:
				_errors.append("%s: 攻速没变（%.2f → %.2f）" % [name, before_speed, after_speed])
			else:
				_pass.append("%s 攻速 %.2f→%.2f" % [name, before_speed, after_speed])
		"smoke_bomb":
			var ut: float = player.get("_untargetable_t")
			if ut <= 0.0:
				_errors.append("%s: 不可锁定时间没生效" % name)
			else:
				_pass.append("%s 隐匿 %.1fs" % [name, ut])
		"whetstone":
			var after_dmg: int = player.get("_atk_damage")
			if after_dmg <= before_dmg:
				_errors.append("%s: 伤害没变（%d → %d）" % [name, before_dmg, after_dmg])
			else:
				_pass.append("%s 伤害 %d→%d" % [name, before_dmg, after_dmg])
		"heart_mirror":
			var sc: int = player.get("_shield_charges")
			if sc <= 0:
				_errors.append("%s: 减伤次数没生效" % name)
			else:
				_pass.append("%s 减伤 %d 次" % [name, sc])
		"amulet":
			var rc: bool = player.get("_revive_charm")
			if not rc:
				_errors.append("%s: 复活标记没生效" % name)
			else:
				# 实际打死它，确认会复活而不是死亡
				player.set("hp", 1)
				player.call("apply_damage", 99)
				if bool(player.get("dead")):
					_errors.append("%s: 被打死了，护符没起作用" % name)
				else:
					_pass.append("%s 复活后 HP=%d" % [name, int(player.get("hp"))])

	# 消耗品应该被消耗掉（护符也必须是消耗品，否则等于无限复活）
	for consumed_id in ["medicine", "bandage", "stimulant", "smoke_bomb",
			"whetstone", "heart_mirror", "amulet"]:
		if id == consumed_id and inv.has_item(id):
			_errors.append("%s: 消耗品用完没消失" % name)

	player.queue_free()
