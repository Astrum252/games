## 场景路由（Autoload: SceneRouter）
## 负责据点/关卡场景切换，带简单的淡入淡出
extends Node

const TOWN_SCENE := "res://scenes/town.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"

var _transitioning := false

func goto_town() -> void:
	_change_scene(TOWN_SCENE)

func goto_battle() -> void:
	_change_scene(BATTLE_SCENE)

func _change_scene(path: String) -> void:
	if _transitioning:
		return
	_transitioning = true
	get_tree().call_group("hud", "fade_out")
	await get_tree().create_timer(0.25).timeout
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("场景切换失败: %s (err=%d)" % [path, err])
	get_tree().call_group("hud", "fade_in")
	_transitioning = false
