## 背包面板实机截图（2026-12-16；当晚重拍：格子里接上 20 张道具图标 + 8 张武器图标，武器按品质着色）
## 用法：Godot --path D:\works\games --script res://tools/capture_bag.gd
## 在真实战斗场景上打开背包（往包里塞几样道具 + 主手粗制 / 备用传世，让格子有内容），截图为 _shots/bag_panel.png。
extends SceneTree

const OUT := "D:/works/_shots/bag_panel.png"
const ShotOut := "D:/works/games/_shots/bag_panel.png"

var _battle: Node = null
var _frames := 0
var _started := false
var _wait := 0.0
var _done := false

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
		_battle.set("_finished", true)
		var gs := root.get_node("GameState")
		var inv = gs.get("inventory")
		# 往背包里塞几样有代表性的东西（只改内存；--script 模式下 GameState.no_persist 已屏蔽写档）
		# 8 种道具（含两种占 2 格的重物：绳钩 / 干粮袋）+ 主手粗制柴刀 + 备用传世长棍（金色）
		inv.call("add_item", "medicine", 2)
		inv.call("add_item", "bandage", 1)
		inv.call("add_item", "rope_hook", 1)
		inv.call("add_item", "whetstone", 1)
		inv.call("add_item", "oil_lamp", 1)
		inv.call("add_item", "ration_sack", 1)
		inv.call("add_item", "stimulant", 3)
		inv.call("add_item", "torch", 1)
		var WeaponData := load("res://scripts/weapon_data.gd")
		# 主手槽保持原来那格；备用槽装一把传世长棍用来展示「传世金」着色
		var staff: Dictionary = WeaponData.make_instance("staff", "legend", [], "")
		if not staff.is_empty():
			inv.call("set_weapon", 1, staff)
		var bag := _battle.get_node_or_null("UILayer/BagPanel")
		if bag == null:
			printerr("battle 没挂 BagPanel")
			return true
		bag.call("open_bag")
		# 选中第 2 格（伤药）：让选中框落在带图标的道具上，同时展示底部详情
		bag.set("selected", 2)
		bag.call("refresh")
		_wait = 0.0
		return false
	_wait += delta
	if _wait >= 0.4:
		_done = true
		var img: Image = root.get_texture().get_image()
		if img == null:
			printerr("no image")
			return true
		var err: int = img.save_png(ShotOut)
		if err != OK:
			printerr("save failed err=%d" % err)
		else:
			print("SAVED %s %dx%d" % [ShotOut, img.get_width(), img.get_height()])
		return true
	return false
