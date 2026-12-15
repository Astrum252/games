## 死亡结算面板实机截图（2026-12-16）
## 用法：Godot --path D:\works\games --script res://tools/capture_death.gd
## 在真实战斗场景上触发死亡结算面板（用 show_result 喂数据，避免真把玩家打死），
## 等逐行淡入全部完成后截图。
extends SceneTree

const OUT := "D:/works/games/_shots/death_panel.png"

var _battle: Node = null
var _panel: Node = null
var _frames := 0
var _done := false
var _started := false
var _wait := 0.0

func _initialize() -> void:
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)

func _process(delta: float) -> bool:
	_frames += 1
	if _done:
		return true
	if _battle == null or not is_instance_valid(_battle):
		return false
	if _frames < 20:
		return false
	if not _started:
		_started = true
		# 冻结战斗，让画面停在某个状态（背景是真实战场）
		_battle.set("_finished", true)
		_panel = _battle.get("_death_panel")
		if _panel == null:
			printerr("battle 没有挂载 death_panel")
			return true
		_panel.call("show_result", "渡口", 37, 2)
		_wait = 0.0
		return false
	_wait += delta
	if _wait >= 2.1:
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
