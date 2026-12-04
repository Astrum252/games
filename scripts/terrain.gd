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
## 但战场是可滚动的，所以"地平线以上不铺砖"只对第一屏有用；
## 整个战场都要有地面，否则相机往下走会露黑。
const HORIZON_RATIO := 0.52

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
	# z_index 必须高于背景三层（backdrop 的 far/mid/near 是 -100/-90/-80）。
	# 原来写 -95 正好夹在 far(-100) 和 mid(-90) 之间，把背景的远景和中景全盖住了，
	# 只剩 near(-80) 可见 → 背景图等于白做。改成 -70，稳稳压在三层之上。
	_layer.z_index = -70
	_layer.modulate = _tint_for(area_id)
	add_child(_layer)

	var src := ts.get_source(0) as TileSetAtlasSource
	if src == null:
		return
	var plain := Vector2i(1, 1)
	var accent := Vector2i(4, 4)
	if not src.has_tile(plain):
		plain = Vector2i(0, 0)
	# 只铺「地面部分」，天空留给背景。
	# 关键：地形 z_index(-70) 高于背景三层(-100/-90/-80)，
	# 如果整张地图都铺砖，会把背景的天空和建筑剪影**完全盖住**（已踩过两次）。
	# 地平线取 52%（与背景 near 层的 top 一致），地面从那里往下铺。
	var horizon_row := int(ROWS * HORIZON_RATIO)
	for y in ROWS:
		for x in COLS:
			if y < horizon_row:
				continue      # 天空区域留空，让背景透出来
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
