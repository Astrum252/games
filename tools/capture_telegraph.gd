## 战斗预警视觉验收截图：三种预警形态同屏对比（2026-12-15）
## 用法：Godot --path D:\works\games --script res://tools/capture_telegraph.gd
## 左→右：可格挡预警（橙）/ 必须闪避预警（紫）/ 自爆兵引信范围预警（紫圈）/ 盾兵预警（橙）
extends SceneTree

const ENEMY_SCENE := "res://scenes/enemy.tscn"
const OUT := "D:/works/games/_shots/telegraph.png"

var _scene: PackedScene = null
var _frames := 0
var _done := false
var _nodes: Array = []

func _initialize() -> void:
	_scene = load(ENEMY_SCENE) as PackedScene
	if _scene == null:
		printerr("cannot load enemy.tscn")
		quit(1)
		return
	_build()

func _make(kind: String, pos: Vector2, windup: float, blockable: bool) -> Node:
	var e = _scene.instantiate()
	e.set("kind", kind)
	e.position = pos
	root.add_child(e)
	e.set("_windup_total", windup)
	e.set("_windup", windup * 0.6)
	e.set("_attack_blockable", blockable)
	e.set("_attacking", true)
	e.set("_dash_dir", Vector2.RIGHT)
	e.set("_anim_t", 0.15)
	e.set("_atk_cd", 9.0)
	_nodes.append(e)
	return e

func _build() -> void:
	_make("melee", Vector2(60, 70), 0.5, true)
	_make("melee", Vector2(120, 70), 0.72, false)
	_make("shield", Vector2(180, 70), 0.5, true)
	var bomber = _make("bomber", Vector2(270, 70), 0.0, false)
	bomber.set("_fuse_left", 1.1)
	bomber.set("_fuse_tick", 0.2)
	bomber.set("_windup", 0.0)
	bomber.set("_attacking", false)
	bomber.set("_glow_t", 0.3)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 8:
		return false
	if _done:
		return true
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
