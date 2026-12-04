## 阶段三：程序化 TileMapLayer 地形（不碰 .tscn，避免与设计侧冲突）
## 320×180 / 8px = 40×22.5 格，铺 41×23 确保铺满。
## 纯视觉，不设碰撞（铁律：碰撞体不改）。
extends Node2D

const TILESET_PATH := "res://assets/tiles/kenney_tileset.tres"
const COLS := 41
const ROWS := 23

var _layer: TileMapLayer = null

func _ready() -> void:
	_build()

func _build() -> void:
	var ts := load(TILESET_PATH) as TileSet
	if ts == null:
		push_warning("TileSet 缺失，跳过地形: " + TILESET_PATH)
		return
	_layer = TileMapLayer.new()
	_layer.name = "TileTerrain"
	_layer.tile_set = ts
	_layer.z_index = -95      # backdrop(-100) 之上、场景元素之下
	add_child(_layer)

	var src := ts.get_source(0) as TileSetAtlasSource
	if src == null:
		return
	# 明亮均匀的地板 tile（Kenney micro-roguelike）：
	# tile_0110/0111/0126/0127 → atlas (14,6)/(15,6)/(14,7)/(15,7)
	# 之前用 tile 0/1 是深色墙块，铺满后整屏发黑，看起来"挤在一起"。
	var floor_tiles := [Vector2i(14, 6), Vector2i(15, 6), Vector2i(14, 7), Vector2i(15, 7)]
	for y in ROWS:
		for x in COLS:
			var coord: Vector2i = floor_tiles[(x + y * 2) % floor_tiles.size()]
			if not src.has_tile(coord):
				coord = floor_tiles[0]
			_layer.set_cell(Vector2i(x, y), 0, coord)
