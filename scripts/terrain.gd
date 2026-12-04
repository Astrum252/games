## 阶段三：程序化 TileMapLayer 地形（不碰 .tscn）
## 320×180 / 8px = 40×22.5 格，铺 41×23 确保铺满。
## 纯视觉，不设碰撞（铁律：碰撞体不改）。
extends Node2D

const TILESET_PATH := "res://assets/tiles/kenney_tileset.tres"
const AreaTheme := preload("res://scripts/area_theme.gd")
const COLS := 41
const ROWS := 23

var _layer: TileMapLayer = null
var area_id := "suburb"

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
	# 按地点色板给地形染色。
	# modulate 是「乘算」：色板 × 贴图灰度。贴图本身已经是中灰（约 0.25），
	# 再乘一个暗色板会直接变纯黑——所以先把色板拉亮到接近 1.0 再乘。
	var tint := _tint_for(area_id)
	_layer.modulate = tint
	add_child(_layer)

	var src := ts.get_source(0) as TileSetAtlasSource
	if src == null:
		return
	# 纯色/近纯色地板 tile（用 numpy 分析 std 选出，非肉眼猜）：
	#   (1,1) std=0.47 近纯黑   (4,4) std=13.39 中灰带微纹理
	# 之前用 (14,6)/(15,6) 是水面砖，整屏亮蓝 —— 这是踩过的坑。
	var floor_tiles := [Vector2i(4, 4), Vector2i(1, 1)]
	for y in ROWS:
		for x in COLS:
			# 稀疏纹理：大部分用中灰，少量近纯黑，避免规则感
			var idx := 0 if ((x * 7 + y * 13) % 11) > 1 else 1
			var coord: Vector2i = floor_tiles[idx]
			if not src.has_tile(coord):
				coord = Vector2i(0, 0)
			_layer.set_cell(Vector2i(x, y), 0, coord)

## 色板 → 地形乘数。色板偏暗，做归一化后保留色相，只压一点点亮度。
func _tint_for(id: String) -> Color:
	var base: Color = AreaTheme.derive(id, "near")
	# 归一化到最大分量为 1.0：保留色相/相对明度，避免乘算后过暗
	var m := maxf(base.r, maxf(base.g, base.b))
	if m <= 0.01:
		return Color(1, 1, 1, 1)
	var t := base / m
	# 再整体提到 0.92，让地砖保持可见（暗角另有一层压暗）
	return Color(t.r * 0.92, t.g * 0.92, t.b * 0.92, 1.0)

## battle.gd 在 _ready 里先定地点再挂地形，保证染色取到正确色板
func set_area(id: String) -> void:
	area_id = id
	if _layer != null:
		_layer.modulate = _tint_for(area_id)
