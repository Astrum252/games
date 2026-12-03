## 一次性工具：从 colored_tilemap.png（143×89，8×8 tile + 1px 间隔）生成 TileSet 资源。
## 用法：Godot --headless --path . --script res://tools/build_tileset.gd
extends SceneTree

const ATLAS := "res://assets/sprites/tileset_colored.png"
const OUT := "res://assets/tiles/roguelike_tileset.tres"
const TILE := 8
const SEP := 1
const COLS := 16
const ROWS := 10

func _initialize() -> void:
	var tex: Texture2D = load(ATLAS)
	if tex == null:
		push_error("无法加载图集: %s" % ATLAS)
		quit(1)
		return
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(TILE, TILE)
	src.margins = Vector2i(0, 0)
	src.separation = Vector2i(SEP, SEP)
	for r in ROWS:
		for c in COLS:
			src.create_tile(Vector2i(c, r))
	ts.add_source(src, 0)
	var err := ResourceSaver.save(ts, OUT)
	print("TileSet saved: %s err=%d tiles=%d" % [OUT, err, src.get_tiles_count()])
	quit(0)
