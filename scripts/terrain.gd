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
	for y in ROWS:
		for x in COLS:
			# 交替两格地板 tile 制造纹理；缺 tile 就回退 (0,0)
			var coord := Vector2i(x % 2, 0)
			if not src.has_tile(coord):
				coord = Vector2i(0, 0)
			_layer.set_cell(Vector2i(x, y), 0, coord)
