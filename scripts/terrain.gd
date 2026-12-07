## 阶段三：程序化 TileMapLayer 地形（不碰 .tscn）
## 纯视觉，不设碰撞（铁律：碰撞体不改）。
##
## 尺寸：逻辑分辨率 320×180 = 40×22.5 格。
## 原来只铺 41×23 格（328×184），比视口仅大 8px —— 世界没有可滚动空间，
## 相机跟随在物理上不成立（玩家一走就出界）。现在铺成 3×2 屏的战场。
extends Node2D

const TILESET_PATH := "res://assets/tiles/kenney_tileset.tres"
const AreaTheme := preload("res://scripts/area_theme.gd")

## 战场尺寸（格）。3 屏宽 × 2 屏高 = 120×45 格 = 960×360 逻辑像素。
## 必须 ≥ 视口的 2 倍，相机跟随才有意义。
const COLS := 121
const ROWS := 46
const TILE_SIZE := 8

## 地面部分从地平线开始（52%），上面留给背景的天空+剪影。
##
## 【注意】这条规则只适用于「2.5D 侧视」背景。
## 现在背景已改为纯俯视角（没有天空、整张都是地面），
## 地形必须铺满全屏，否则上 52% 是背景、下 48% 是地砖，会出现一条硬缝。
const HORIZON_RATIO := 0.0

var _layer: TileMapLayer = null
var area_id := "suburb"

func _ready() -> void:
	_build()

## 战场像素尺寸（供 battle.gd 算相机边界）
func world_size() -> Vector2:
	return Vector2(COLS * TILE_SIZE, ROWS * TILE_SIZE)

func _build() -> void:
	var ts := load(TILESET_PATH) as TileSet
	if ts == null:
		push_warning("TileSet 缺失，跳过地形: " + TILESET_PATH)
		return
	_layer = TileMapLayer.new()
	_layer.name = "TileTerrain"
	_layer.tile_set = ts
	# 俯视角的层级顺序（从下到上）：
	#   far(-100)   地面底色（纯色）
	#   地形(-95)   地砖纹理  ← 本层
	#   mid(-90)    地面上的大件（屋顶 / 石头 / 水面）
	#   near(-80)   地面碎石细节
	#   元素        玩家 / 敌人 / 掩体 / 陷阱
	#
	# 原来这里是 -70（压在背景三层之上），那是「2.5D 侧视 + 地平线」时代的做法：
	# 地砖只铺下半屏当"近景地面"，盖住背景没关系。
	# 现在背景是纯俯视、地形铺满全屏，必须夹在 far 和 mid 之间。
	_layer.z_index = -95
	# 地砖要半透明：mid 层的屋顶/石头/水面才是"一眼认出地点"的主体，
	# 地砖只是地面质感。完全不透明会把 mid 层盖死，画面只剩一片纯色（踩过）。
	var tc := _tint_for(area_id)
	tc.a = 0.42
	_layer.modulate = tc
	add_child(_layer)

	var src := ts.get_source(0) as TileSetAtlasSource
	if src == null:
		return
	var plain := Vector2i(1, 1)
	var accent := Vector2i(4, 4)
	if not src.has_tile(plain):
		plain = Vector2i(0, 0)
	# 铺满整个战场。HORIZON_RATIO 现在为 0（纯俯视，没有天空）。
	# 历史：曾经只从地平线往下铺，是因为背景是「2.5D 侧视」、上半屏是天空；
	# 背景改成俯视后必须全铺，否则上下两截颜色不一样，出现硬缝。
	var horizon_row := int(ROWS * HORIZON_RATIO)
	for y in ROWS:
		for x in COLS:
			if y < horizon_row:
				continue
			var coord: Vector2i = plain
			if src.has_tile(accent) and ((x * 7 + y * 13) % 17) == 0:
				coord = accent
			_layer.set_cell(Vector2i(x, y), 0, coord)

## 色板 → 地形乘数。
## 关键：Kenney 地板砖实测只有 ~15% 亮度（RGB≈39/255），
## modulate 直接乘色板只会得到一片黑。必须用「增益」把暗贴图拉到目标亮度。
##
## 踩过的坑：早先写法是「把色板按最大分量归一化到 1.0，再乘增益」。
## 这会把低饱和色板（山道 #555550、渡口 #3a5f6b）拉成灰白/亮青，
## 6 个地点亮度差到像 6 个不同的游戏。
## 现在的做法：保留色板的原始 RGB 比例（即色相+饱和度），
## 只按亮度做统一增益，让所有地点的地面亮度落在一个窄区间里。
const TILE_BASE_LUMA := 0.157    # 地板砖实测平均亮度
const GROUND_TARGET := 0.52      # 目标地面亮度（所有地点统一）

func _tint_for(id: String) -> Color:
	var base: Color = AreaTheme.derive(id, "near")
	var luma := base.get_luminance()
	if luma <= 0.01:
		return Color(1, 1, 1, 1)
	var gain := GROUND_TARGET / TILE_BASE_LUMA
	return Color(
		(base.r / luma) * gain * 0.55,
		(base.g / luma) * gain * 0.55,
		(base.b / luma) * gain * 0.55,
		1.0)

## battle.gd 在 _ready 里先定地点再挂地形，保证染色取到正确色板
func set_area(id: String) -> void:
	area_id = id
	if _layer != null:
		_layer.modulate = _tint_for(area_id)
