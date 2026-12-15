## 战斗场景路边遭遇 NPC 实机截图（2026-12-16）
## 用法：Godot --path D:\works\games --script res://tools/capture_battle_npc.gd
## 构造一场「城郊、段首、命中 NPC 抽样」的遭遇，实例化 battle.tscn，
## 把镜头对准中立 NPC（让玩家站在它旁边显示 [E] 搭话），截一张成品画面。
extends SceneTree

const OUT := "D:/works/games/_shots/road_npc.png"

var _battle: Node = null
var _frames := 0
var _done := false
var _npc: Node2D = null

func _initialize() -> void:
	# 找一个让 suburb / segment 0 命中 NPC 抽样的 layout_seed
	var seed_val := 1
	while seed_val < 500:
		var h := absi(seed_val * 31 + 0 * 17 + "suburb".hash() % 997)
		if (h % 100) < 34:
			break
		seed_val += 1
	var enc := {
		"source": "encounter",
		"id": "suburb_s0",
		"name": "城郊 · 第 1 段",
		"area_id": "suburb",
		"area_name": "城郊",
		"segment_type": "combat",
		"template": "E1",
		"layout": "open",
		"layout_seed": seed_val,
		"segment_index": 0,
		"enemies": [],
		"elements": {"cover_solid": 1},
		"reward": "material",
		"reward_count": [1, 1],
		"victory": "kill",
	}
	root.get_node("GameState").set_meta("current_encounter", enc)
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)
	call_deferred("_setup")

func _setup() -> void:
	await process_frame
	await process_frame
	_battle.set("_finished", true)      # 停掉胜利判定与刷怪，画面干净
	_npc = _battle.get("_encounter_npc")
	if _npc == null:
		printerr("battle 没有摆出遭遇 NPC")
		return
	var player: Node2D = _battle.get_node_or_null("Player")
	if player != null:
		# 站到 NPC 旁边 24px：触发 [E] 搭话
		player.global_position = _npc.global_position + Vector2(-24.0, 6.0)
	var cam: Camera2D = _battle.get_node_or_null("Camera2D")
	if cam != null:
		cam.global_position = _npc.global_position + Vector2(-6.0, 0.0)

func _process(_delta: float) -> bool:
	_frames += 1
	if _done:
		return true
	if _frames < 30 or _npc == null:
		return false
	_done = true
	var img: Image = root.get_texture().get_image()
	if img == null:
		printerr("no image")
		return true
	var err: int = img.save_png(OUT)
	if err != OK:
		printerr("save failed err=%d" % err)
	else:
		print("SAVED %s %dx%d" % [OUT, img.get_width(), img.get_height()])
	return true
