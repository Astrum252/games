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
	# 地板 tile 选择（用 numpy 分析 std 选出，非肉眼猜）：
	#   之前用 (14,6)/(15,6) 是水面砖 → 整屏亮蓝（踩过的坑）
	#   (4,4) 是"碎石草地"花纹，铺满后噪点过密，抢主体；
	#   改用 (1,1) 纯色 + 少量 (4,4) 点缀，让元素成为视觉主体。
	var plain := Vector2i(1, 1)
	var accent := Vector2i(4, 4)
	if not src.has_tile(plain):
		plain = Vector2i(0, 0)
	for y in ROWS:
		for x in COLS:
			# 约 6% 的格子撒碎石，其余纯色 → 有质感但不抢戏
			var coord: Vector2i = plain
			if src.has_tile(accent) and ((x * 7 + y * 13) % 17) == 0:
				coord = accent
			_layer.set_cell(Vector2i(x, y), 0, coord)

## 色板 → 地形乘数。
## 关键：Kenney 的地板砖实测只有 ~15% 亮度（RGB≈39/255），
## modulate 直接乘色板只会得到一片黑。必须用「增益」把暗贴图拉到目标亮度：
##   tile(0.157) × gain × 归一化色 → 期望的地面亮度
## Godot 的 modulate 允许分量 >1.0（放大），这里正是靠它提亮。
const TILE_BASE_LUMA := 0.157    # 地板砖实测平均亮度
const GROUND_TARGET := 0.52      # 想要的地面亮度（与 backdrop 地面同档）

func _tint_for(id: String) -> Color:
	var base: Color = AreaTheme.derive(id, "near")
	# 归一化到最大分量为 1.0：只保留色相与相对明度
	var m := maxf(base.r, maxf(base.g, base.b))
	if m <= 0.01:
		return Color(1, 1, 1, 1)
	var hue := base / m
	var gain := GROUND_TARGET / TILE_BASE_LUMA
	return Color(hue.r * gain, hue.g * gain, hue.b * gain, 1.0)

## battle.gd 在 _ready 里先定地点再挂地形，保证染色取到正确色板
func set_area(id: String) -> void:
	area_id = id
	if _layer != null:
		_layer.modulate = _tint_for(area_id)
