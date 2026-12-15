## 拾取物图标实机截图（2026-12-16）
## 用法：Godot --path D:\works\games --script res://tools/capture_pickups.gd
## 在真实 battle 场景里造出「道具掉落 + 武器掉落 + 补给箱 + 周期闸」几样东西在玩家附近，
## 截图为 _shots/pickups_new.png（1280×720，4× 整数放大）。
extends SceneTree

const ShotOut := "D:/works/games/_shots/pickups_new.png"

var _battle: Node = null
var _frames := 0
var _started := false
var _done := false

func _initialize() -> void:
	var enc := {"source": "encounter", "id": "suburb_s0", "name": "城郊 · 第 1 段", "area_id": "suburb",
		"area_name": "城郊", "segment_type": "combat", "template": "E1", "layout": "open",
		"layout_seed": 7, "segment_index": 0, "enemies": [], "elements": {},
		"reward": "material", "reward_count": [1, 1], "victory": "kill"}
	root.get_node("GameState").set_meta("current_encounter", enc)
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)

func _process(_delta: float) -> bool:
	_frames += 1
	if _done:
		return true
	if _battle == null or not is_instance_valid(_battle):
		return false
	if _frames < 10:
		return false
	if not _started:
		_started = true
		_battle.set("_finished", true)
		var player: Node2D = _battle.get_node("Player")
		var els: Node2D = _battle.get_node("Elements")
		var base := player.global_position
		# 武器掉落（柴刀/长棍/重锤）
		for i in 3:
			_battle.call("_spawn_weapon_pickup", base + Vector2(-46.0 + float(i) * 44.0, -24.0))
			var ws: Array = els.get_children()
			var w = ws[ws.size() - 1]
			if i == 0:
				w.set("weapon", load("res://scripts/weapon_data.gd").make_instance("machete", "rough"))
			elif i == 1:
				w.set("weapon", load("res://scripts/weapon_data.gd").make_instance("warhammer", "fine"))
			else:
				w.set("weapon", load("res://scripts/weapon_data.gd").make_instance("spear", "legend"))
			w.global_position = base + Vector2(-46.0 + float(i) * 44.0, -24.0)
		# 道具掉落（伤药 / 绳钩 / 护符）
		for pair in [["medicine", -44.0, 22.0], ["rope_hook", 0.0, 34.0], ["amulet", 44.0, 22.0]]:
			var ps := load("res://scenes/item_pickup.tscn") as PackedScene
			var n := ps.instantiate()
			n.set("item_id", pair[0])
			n.set("count", 1)
			n.global_position = base + Vector2(float(pair[1]), float(pair[2]))
			els.add_child(n)
		# 补给箱与周期闸
		var mps := load("res://scenes/mechanism.tscn") as PackedScene
		var su := mps.instantiate()
		su.set("kind", 1)
		su.global_position = base + Vector2(-88.0, 40.0)
		els.add_child(su)
		var gate := mps.instantiate()
		gate.set("kind", 5)
		gate.global_position = base + Vector2(92.0, 24.0)
		els.add_child(gate)
		return false
	if _frames >= 24:
		_done = true
		var img: Image = root.get_texture().get_image()
		img.save_png(ShotOut)
		print("SAVED ", ShotOut)
	return false
