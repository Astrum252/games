## 一次性工具：生成一屏 320×180 的地形 TileMapLayer 场景（40×22 tile）。
## 用法：Godot --headless --path . --script res://tools/build_tilemap.gd
extends SceneTree

const TILESET := "res://assets/tiles/roguelike_tileset.tres"
const OUT := "res://scenes/terrain.tscn"
const COLS := 40
const ROWS := 23

func _initialize() -> void:
	var ts: TileSet = load(TILESET)
	if ts == null:
		push_error("TileSet 加载失败")
		quit(1)
		return
	var layer := TileMapLayer.new()
	layer.name = "Terrain"
	layer.tile_set = ts
	# 固定 seed 铺地：0/1 号 tile 交错为地板，边缘一圈为墙（tile 2）
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	for r in ROWS:
		for c in COLS:
			var is_wall := (r == 0 or r == ROWS - 1 or c == 0 or c == COLS - 1)
			var source_id := 0
			var atlas: Vector2i
			if is_wall:
				atlas = Vector2i(2, 0)     # 墙块
			else:
				atlas = Vector2i(rng.randi_range(0, 1), 0)  # 地板两种
			layer.set_cell(Vector2i(c, r), source_id, atlas)
	var packed := PackedScene.new()
	packed.pack(layer)
	var err := ResourceSaver.save(packed, OUT)
	print("TileMap scene saved: %s err=%d cells=%d" % [OUT, err, COLS * ROWS])
	layer.free()
	quit(0)
