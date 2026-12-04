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
	# z_index 必须高于背景三层（backdrop 的 far/mid/near 是 -100/-90/-80）。
	# 原来写 -95 正好夹在 far(-100) 和 mid(-90) 之间，把背景的远景和中景全盖住了，
	# 只剩 near(-80) 可见 → 背景图等于白做。改成 -70，稳稳压在三层之上。
	_layer.z_index = -70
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
	# 只铺「地面部分」，不铺天空。
	# 背景是三层叠加（far 天空 / mid 建筑剪影 / near 地面），
	# 地形如果从第 0 行铺满，会把天空和建筑全盖住 → 背景等于白做。
	# 地平线取 52%（与 backdrop/near 层的 top 一致），地面从那里开始。
	var horizon_row := int(ROWS * 0.52)
	for y in ROWS:
		for x in COLS:
			if y < horizon_row:
				continue      # 天空区域留空，让背景透出来
			# 约 6% 的格子撒碎石，其余纯色 → 有质感但不抢戏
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
	# 增益 = 目标亮度 / 贴图亮度，再乘色板本身的相对色度（色板亮度归一化）
	# 这样：亮度统一 → 不会忽明忽暗；色相保留 → 地点仍可区分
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
