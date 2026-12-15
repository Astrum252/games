## 处决表现视觉验收截图（2026-12-15）
## 用法：Godot --path D:\works\games --script res://tools/capture_execute.gd
## 在战斗场景里把一只敌人打成破防态，触发 R 处决，在表现播放中段（约 80ms）截图。
extends SceneTree

const OUT := "D:/works/games/_shots/execute_fx.png"
const ENEMY_SCENE := "res://scenes/enemy.tscn"

var _frames := 0
var _done := false
var _battle: Node = null
var _player: Node = null
var _enemy: Node = null
var _triggered := false
var _post := 0

func _initialize() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)
	call_deferred("_setup")

func _setup() -> void:
	await process_frame
	await process_frame
	_battle.set("_finished", true)   # 停掉刷怪，画面干净
	_player = _battle.get_node_or_null("Player")
	if _player == null:
		printerr("no player")
		return
	var enemies: Node = _battle.get_node("Enemies")
	for c in enemies.get_children():
		c.queue_free()
	await process_frame
	_enemy = load(ENEMY_SCENE).instantiate()
	_enemy.set("kind", "melee")
	_enemy.set("max_hp", 5)
	_enemy.set("hp", 5)
	_enemy.set("target", _player)
	enemies.add_child(_enemy)
	_enemy.global_position = _player.global_position + Vector2(8, 0)
	await process_frame
	_enemy.call("add_guard", 999.0, _player.global_position)

func _process(_delta: float) -> bool:
	_frames += 1
	if _done:
		return true
	if not _triggered and _frames > 10 and _enemy != null and is_instance_valid(_enemy) and bool(_enemy.get("broken")):
		_triggered = true
		_player.call("try_execute")
		_post = 0
		return false
	if _triggered:
		_post += 1
		# 约 5 帧处（80ms / LIFE 0.24s ≈ 1/3）截表现最满的一帧
		if _post >= 5:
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
	return false
