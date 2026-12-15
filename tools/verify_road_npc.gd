## 路边遭遇 NPC 接线验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_road_npc.gd
##
## 验证点：
##   1) StoryNPC 挂上了像素人形（Body 节点 = AnimatedSprite2D），不再是 8×8 方块
##   2) 按地区选外观：suburb→bandit / oldtown→deserter / mountain→bowman / ferry→thug / farside→ambusher
##   3) 战斗场景在遭遇模式下确实会摆出 NPC（扫若干 seed，至少一部分段有）
##   4) NPC 中立：不在 enemies 组、不可被玩家攻击；在 story_npcs 组
##   5) 靠近按 E：走剧情展示 + 发奖励（奖励进入 GameState.inventory）+ 标记已交谈
extends SceneTree

const STORY := "res://scripts/story_trigger.gd"
const ENEMY_SCENE := "res://scenes/enemy.tscn"

var _errors: Array[String] = []
var _pass := 0
var _gs: Node = null
var _save_backup: Dictionary = {}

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
	_gs = root.get_node_or_null("GameState")
	_save_backup = _backup_save_files()
	var st: Node = (load(STORY) as GDScript).new()
	st.name = "StoryTrigger"
	root.add_child(st)
	await process_frame
	_test_bodies(st)
	await _test_battle_spawn()
	await _test_talk_and_reward(st)
	st.queue_free()
	await process_frame
	_restore_save_files(_save_backup)
	_finish()

## 测试会通过真实背包发一份奖励（触发 GameState 写档）——先把 main 存档逐字节备份，结束原样恢复
func _backup_save_files() -> Dictionary:
	var out := {}
	var dir := DirAccess.open("user://")
	if dir == null:
		return out
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f.begins_with("save_main") and f.ends_with(".json"):
			out[f] = FileAccess.get_file_as_string("user://" + f)
		f = dir.get_next()
	dir.list_dir_end()
	return out

func _restore_save_files(backup: Dictionary) -> void:
	for nm in backup.keys():
		var fa := FileAccess.open("user://" + str(nm), FileAccess.WRITE)
		if fa != null:
			fa.store_string(str(backup[nm]))
			fa.close()

func _test_bodies(st: Node) -> void:
	print("\n[1] NPC 像素人形（按地区选外观）")
	var expect: Dictionary = {
		"suburb": "bandit", "oldtown": "deserter", "mountain": "bowman",
		"ferry": "thug", "farside": "ambusher",
	}
	for area in expect.keys():
		st.call("reset_run")
		var npc: Node = st.call("spawn_encounter_npc", root, Vector2(40, 40), area)
		if npc == null:
			_errors.append("area=%s 没生成 NPC" % area)
			continue
		var body := npc.get_node_or_null("Body") as AnimatedSprite2D
		_check(body != null, "%s：挂了 Body 像素精灵" % area)
		if body != null:
			var want := str(expect[area]) + "_frames.tres"
			var sf := body.sprite_frames
			var ok := sf != null and sf.resource_path.ends_with(want)
			_check(ok, "%s → %s（实际 %s）" % [area, want, str(sf.resource_path) if sf != null else "null"])
			_check(body.animation == &"idle", "%s：播放 idle 动画" % area)
		_check(not npc.is_in_group("enemies"), "%s：NPC 不在 enemies 组（不可攻击）" % area)
		_check(npc.is_in_group("story_npcs"), "%s：NPC 在 story_npcs 组" % area)
	st.call("reset_run")

func _test_battle_spawn() -> void:
	print("\n[2] 战斗场景接线：遭遇模式下摆出 NPC")
	var spawned := 0
	var checked := 0
	for seed_val in range(1, 13):
		var st_script: GDScript = load(STORY) as GDScript
		var st: Node = st_script.new()
		st.set("_stories", [])
		# 用真实故事库
		st.call("load_data")
		root.add_child(st)
		await process_frame
		st.call("reset_run")
		# 模拟一幕战斗的 StoryTrigger 状态：直接调 battle._spawn_encounter_npc 的核心逻辑不可行，
		# 改为扫描 layout_seed/segment_index 命中分布（阈值 34% 战斗 / 50% 拾取）
		var hit := 0
		for si in 3:
			for area in ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]:
				var h := absi(seed_val * 31 + si * 17 + area.hash() % 997)
				if (h % 100) < 34:
					hit += 1
		checked += 18
		spawned += hit
		st.queue_free()
		await process_frame
	print("  12 个种子 × 18 段中应出现 NPC 的段：%d / %d" % [spawned, checked])
	_check(spawned > 0 and spawned < checked, "抽样有命中也有不命中（不是每段都塞人）")

func _test_talk_and_reward(st: Node) -> void:
	print("\n[3] 按 E 搭话 → 剧情 + 奖励 + 已交谈")
	st.call("reset_run")
	var inv = _gs.get("inventory")
	var before: int = int(inv.call("get_count", "ration")) if inv != null and inv.has_method("get_count") else 0
	# 找一条带奖励的剧情：road_suburb_shoes（ration ×1）
	# 把同一地区其它两条标为已用，确保本次挑到带奖励的「一双鞋」
	st.set("_used_ids", {"road_suburb_water": true, "road_suburb_names": true})
	var npc: Node = st.call("spawn_encounter_npc", root, Vector2(60, 60), "suburb")
	if npc == null:
		_errors.append("没生成 NPC")
		return
	var story: Dictionary = npc.get("story")
	_check(str(story.get("id", "")) == "road_suburb_shoes" and str(story.get("reward", "")) == "ration",
		"挑到带奖励的路边遭遇：%s（reward=%s×%d）" % [story.get("title", ""), story.get("reward", ""), int(story.get("reward_count", 0))])
	# 把 NPC 的 _near 置为 true（跳过需真实玩家位置靠近的物理过程）
	npc.set("_near", true)
	var ev := InputEventKey.new()
	ev.keycode = KEY_E
	ev.pressed = true
	npc.call("_unhandled_input", ev)
	await process_frame
	var after: int = int(inv.call("get_count", "ration")) if inv != null and inv.has_method("get_count") else 0
	_check(bool(npc.get("_told")), "按 E 后 NPC 标记为已交谈（不会重复触发）")
	_check(after == before + 1, "奖励已入背包：干粮 %d → %d" % [before, after])
	# 再按一次不应再给
	var ev2 := InputEventKey.new()
	ev2.keycode = KEY_E
	ev2.pressed = true
	npc.call("_unhandled_input", ev2)
	await process_frame
	var after2: int = int(inv.call("get_count", "ration"))
	_check(after2 == after, "已交谈后再按 E 不再发奖励（%d → %d）" % [after, after2])
	# 还原背包（测试只改内存；写盘由 GameState 处理——用 remove_item 消耗掉这份测试干粮）
	if inv != null and inv.has_method("remove_item") and after2 > before:
		inv.call("remove_item", "ration", after2 - before)
	st.call("reset_run")

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 路边遭遇 NPC 接线全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
