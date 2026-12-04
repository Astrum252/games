## 三种新敌人的视觉验收截图（task-11）
## 用法：Godot --path D:\works\games --script res://tools/capture_enemy_kinds.gd
##
## 直接实例化 enemy.tscn，按 shield / bomber / healer 分行排开，
## 每行同时给出「常态」和「激活态」（盾兵朝向、自爆兵引信、治疗兵微光），
## 一次性出一张对比图，方便确认三种新兵种视觉上能一眼区分。
extends SceneTree

const ENEMY_SCENE := "res://scenes/enemy.tscn"
const OUT := "D:/works/games/_shots/enemy_kinds.png"

const ROWS := [
	{"kind": "shield", "label": "shield", "fuse": false},
	{"kind": "bomber", "label": "bomber", "fuse": true},
	{"kind": "healer", "label": "healer", "fuse": false},
]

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


func _build() -> void:
	# 铺开成 3 行 × 3 列：常态 / 激活态 / 破防态
	var y := 40.0
	for row in ROWS:
		var x := 50.0
		for variant in ["idle", "active", "broken"]:
			var e = _scene.instantiate()
			e.set("kind", str(row["kind"]))
			e.position = Vector2(x, y)
			root.add_child(e)
			_apply_variant(e, row, variant)
			_nodes.append(e)
			x += 70.0
		y += 55.0


func _apply_variant(e: Node, row: Dictionary, variant: String) -> void:
	var k := str(row["kind"])
	# 盾兵朝向：_face_dir 决定护盾弧位置
	if k == "shield":
		e.set("_face_dir", Vector2.RIGHT)
		# 激活态 = 出手前摇：复用既有「橙色 = 可格挡」的战斗信号，证明盾兵攻击可被格挡
		if variant == "active":
			e.set("_attacking", true)
			e.set("_attack_blockable", true)
	# 自爆兵引信：点燃后闪红 + 收缩脉冲环
	if bool(row["fuse"]) and variant != "idle":
		e.set("_fuse_left", 1.5)
		e.set("_fuse_tick", 3.0)
	# 治疗兵微光相位：让不同列的呼吸位置不同，能看出是动态的
	if k == "healer":
		e.set("_glow_t", 0.0 if variant == "idle" else 1.2)
	# 破防态：外圈土黄提示环 + 灰化
	if variant == "broken":
		e.set("broken", true)
		e.set("broken_t", 99.0)
	# 逼一帧重绘，让 _paint 立刻生效
	e.call("_paint")


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 20:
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
