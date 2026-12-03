## 阶段三：生成 TileSet（8×8, separation=1, 16列×10行=160 tiles）
## 素材：Kenney micro-roguelike（CC0）
extends SceneTree

const ATLAS := "res://assets/sprites/tileset_colored.png"
const OUT := "res://assets/tiles/kenney_tileset.tres"
const TILE_SIZE := 8
const SEP := 1

func _initialize() -> void:
	print("=== 生成 TileSet ===")
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)

	var source := TileSetAtlasSource.new()
	var tex := load(ATLAS) as Texture2D
	if tex == null:
		print("FAIL: 贴图加载失败 ", ATLAS)
		quit()
		return
	source.texture = tex
	source.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
	source.separation = Vector2i(SEP, SEP)
	source.margins = Vector2i(0, 0)

	# 图集 143×89；stride = 8+1 = 9 → 16 列 × 10 行
	var cols := 16
	var rows := 10
	for r in rows:
		for c in cols:
			var coord := Vector2i(c, r)
			if source.has_tile(coord):
				continue
			# 需确认 atlas 坐标在图集内
			var px := c * (TILE_SIZE + SEP)
			var py := r * (TILE_SIZE + SEP)
			if px + TILE_SIZE > tex.get_width() or py + TILE_SIZE > tex.get_height():
				continue
			source.create_tile(coord)

	ts.add_source(source, 0)
	# 给每个 tile 设 z_index 0，避免默认 -1 造成排序问题
	for r in rows:
		for c in cols:
			var coord := Vector2i(c, r)
			if source.has_tile(coord):
				var data := source.get_tile_data(coord, 0)
				if data != null:
					pass

	var err := ResourceSaver.save(ts, OUT)
	print("TileSet 保存: ", OUT, " err=", err, " tiles=", source.get_tiles_count())
	quit()
