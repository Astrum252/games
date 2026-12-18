## 主菜单背景氛围（美术第六轮新增）
##
## 原来主菜单是纯深色 ColorRect + 一张卡片，作为游戏第一屏显得很空、很"占位"。
## 这里用纯 _draw 画一层不喧宾夺主的氛围，全部程序化，不依赖外部素材：
##   · 远景：三层山脊剪影（由远及近逐层变暗、变高）
##   · 中景：废墟塔楼/断墙剪影，呼应"回响地牢"的世界
##   · 地面：一条地平线 + 稀疏枯草
##   · 动态：缓慢上升的余烬火星（金色，呼吸式明灭）+ 极慢的雾带漂移
##
## 性能：全部用 draw_ 原语，无纹理、无粒子系统，320×180 下开销可忽略。
## 火星数量固定 26 个，用确定性种子，避免每次进菜单看起来都不一样。
extends Control

const W := 320.0
const H := 180.0

## 余烬火星数量
const EMBER_COUNT := 26
## 雾带层数
const FOG_LAYERS := 3

const COL_SKY_TOP := Color(0.05, 0.055, 0.085, 1.0)
const COL_SKY_BOT := Color(0.11, 0.10, 0.14, 1.0)
const COL_FAR := Color(0.13, 0.135, 0.175, 1.0)
const COL_MID := Color(0.095, 0.10, 0.135, 1.0)
const COL_NEAR := Color(0.055, 0.06, 0.085, 1.0)
const COL_GROUND := Color(0.045, 0.045, 0.06, 1.0)
const COL_EMBER := Color(1.0, 0.72, 0.32, 1.0)

var _t := 0.0
var _embers: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	set_process(true)
	# 确定性种子：同一版本每次进菜单看到的星空/火星分布一致
	_rng.seed = 20240617
	_build_embers()

func _build_embers() -> void:
	_embers.clear()
	for i in EMBER_COUNT:
		_embers.append({
			"x": _rng.randf_range(0.0, W),
			"y": _rng.randf_range(0.0, H),
			"spd": _rng.randf_range(5.0, 15.0),        # 上升速度 px/s
			"sway": _rng.randf_range(0.4, 1.4),        # 左右摆动幅度
			"phase": _rng.randf_range(0.0, TAU),
			"size": _rng.randi_range(1, 2),            # 1×1 或 2×2 像素点
			"life": _rng.randf_range(0.35, 0.95),      # 明灭基准亮度
		})

func _process(delta: float) -> void:
	_t += delta
	for e in _embers:
		var d: Dictionary = e
		d["y"] = float(d["y"]) - float(d["spd"]) * delta
		# 飘出顶部后从底部重新进入，形成无缝循环
		if float(d["y"]) < -4.0:
			d["y"] = H + 4.0
			d["x"] = _rng.randf_range(0.0, W)
	queue_redraw()

func _draw() -> void:
	_draw_sky()
	_draw_ridges()
	_draw_ruins()
	_draw_ground()
	_draw_fog()
	_draw_embers()

## 天空：竖向渐变（分层矩形近似，避免 shader）
func _draw_sky() -> void:
	var steps := 24
	var band := H / float(steps)
	for i in steps:
		var k := float(i) / float(steps - 1)
		var c := COL_SKY_TOP.lerp(COL_SKY_BOT, k)
		draw_rect(Rect2(0.0, i * band, W, band + 1.0), c)

## 三层山脊：用正弦叠加生成起伏，越近越暗越高
func _draw_ridges() -> void:
	var layers := [
		{"base": 96.0, "amp": 9.0, "freq": 1.7, "col": COL_FAR, "ph": 0.0},
		{"base": 108.0, "amp": 7.0, "freq": 2.6, "col": COL_MID, "ph": 1.7},
		{"base": 120.0, "amp": 5.0, "freq": 3.9, "col": COL_NEAR, "ph": 3.1},
	]
	for L in layers:
		var d: Dictionary = L
		var pts := PackedVector2Array()
		pts.append(Vector2(0.0, H))
		var x := 0.0
		while x <= W:
			var y := float(d["base"])
			y -= sin(x / W * TAU * float(d["freq"]) + float(d["ph"])) * float(d["amp"])
			y -= sin(x / W * TAU * float(d["freq"]) * 2.3 + float(d["ph"]) * 1.9) * float(d["amp"]) * 0.35
			pts.append(Vector2(x, y))
			x += 4.0
		pts.append(Vector2(W, H))
		draw_colored_polygon(pts, d["col"] as Color)

## 中景废墟：断塔 + 断墙剪影（固定位置，呼应"地牢/废墟"）
func _draw_ruins() -> void:
	var c := COL_NEAR.darkened(0.25)
	# 左侧断塔（上宽下窄的残破塔身 + 缺角）
	draw_rect(Rect2(38.0, 74.0, 16.0, 48.0), c)
	draw_rect(Rect2(36.0, 70.0, 20.0, 6.0), c)
	draw_rect(Rect2(41.0, 64.0, 4.0, 7.0), c)      # 塔尖残柱
	# 塔上的窗（更暗的方块）
	draw_rect(Rect2(43.0, 84.0, 3.0, 5.0), c.darkened(0.55))
	draw_rect(Rect2(43.0, 98.0, 3.0, 5.0), c.darkened(0.55))
	# 右侧断墙（高低错落的城垛）
	var wx := 246.0
	var heights := [12.0, 22.0, 16.0, 26.0, 14.0]
	var x := wx
	for h in heights:
		draw_rect(Rect2(x, 122.0 - float(h), 9.0, float(h) + 4.0), c)
		x += 9.0
	# 远处一根斜倒的梁
	draw_line(Vector2(196.0, 124.0), Vector2(214.0, 112.0), c, 2.0)

## 地面：地平线 + 稀疏枯草
func _draw_ground() -> void:
	draw_rect(Rect2(0.0, 126.0, W, H - 126.0), COL_GROUND)
	# 地平线一道微亮，把地和山分开
	draw_line(Vector2(0.0, 126.0), Vector2(W, 126.0), Color(0.14, 0.13, 0.17, 1.0), 1.0)
	# 枯草：确定性位置的短竖线
	_rng.seed = 991
	for i in 46:
		var gx := _rng.randf_range(0.0, W)
		var gy := _rng.randf_range(128.0, H - 4.0)
		var gh := _rng.randf_range(2.0, 5.0)
		var gc := Color(0.12, 0.115, 0.13, _rng.randf_range(0.4, 0.8))
		draw_line(Vector2(gx, gy), Vector2(gx + _rng.randf_range(-1.0, 1.0), gy - gh), gc, 1.0)

## 雾带：三条极慢横向漂移的半透明横带
func _draw_fog() -> void:
	for i in FOG_LAYERS:
		var k := float(i) / float(FOG_LAYERS)
		var y := 100.0 + k * 22.0
		var h := 5.0 + k * 4.0
		# 缓慢左右漂移
		var off := sin(_t * (0.06 + k * 0.035) + k * 2.0) * 26.0
		var a := 0.030 + k * 0.016
		draw_rect(Rect2(off - 40.0, y, W + 80.0, h), Color(0.55, 0.58, 0.68, a))

## 余烬火星：缓慢上升 + 左右摆动 + 呼吸式明灭
func _draw_embers() -> void:
	for e in _embers:
		var d: Dictionary = e
		var sway := sin(_t * float(d["sway"]) + float(d["phase"])) * 2.2
		var x := float(d["x"]) + sway
		var y := float(d["y"])
		# 明灭：用正弦做呼吸，最低保留 25% 亮度
		var pulse := 0.25 + 0.75 * (0.5 + 0.5 * sin(_t * 2.2 + float(d["phase"]) * 2.0))
		var a := float(d["life"]) * pulse
		var sz := float(d["size"])
		draw_rect(Rect2(x, y, sz, sz), Color(COL_EMBER.r, COL_EMBER.g, COL_EMBER.b, a))
		# 2px 的火星加一点外发光（半透明大方块）
		if sz >= 2.0:
			draw_rect(Rect2(x - 1.0, y - 1.0, sz + 2.0, sz + 2.0),
				Color(COL_EMBER.r, COL_EMBER.g, COL_EMBER.b, a * 0.12))
