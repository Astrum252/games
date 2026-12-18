## BGM 自动播放（美术第六轮新增）
##
## 项目此前完全没有音乐 —— assets/ 下 0 个音频文件，只有 Sfx 的程序化音效，
## 据点/战斗/营地全程静音。现在三首 BGM 由 tools/gen_bgm.py 离线合成到
## assets/audio/，这个 autoload 负责按场景切换、交叉淡入淡出、并把音量
## 接到暂停菜单的音量滑块上。
##
## 设计：
##   · 两个 AudioStreamPlayer 做交叉淡变（A 淡出时 B 淡入），避免切歌时的硬切
##   · 场景切换由各场景在 _ready 里调 Bgm.play("town" / "battle" / "camp")
##   · 同一首歌重复调用是幂等的，不会重头播
##   · 音量与 Sfx 共用同一个 master（暂停菜单的滑块同时改两者）
##   · 主菜单不播 BGM（保持安静，让"进入游戏"有落差感）
extends Node

## 曲目 id → 资源路径
const TRACKS := {
	"town": "res://assets/audio/bgm_town.wav",
	"battle": "res://assets/audio/bgm_battle.wav",
	"camp": "res://assets/audio/bgm_camp.wav",
}

## 各曲目的基准音量（dB）——战斗最响，营地最轻
const BASE_DB := {
	"town": -13.0,
	"battle": -9.0,
	"camp": -16.0,
}

const FADE_SECONDS := 1.1      # 交叉淡变时长
const SILENT_DB := -60.0       # 视为静音的下限

var _players: Array[AudioStreamPlayer] = []
var _active := 0               # 当前在播的 player 下标
var _current := ""             # 当前曲目 id（"" = 无）
var _master_db := 0.0          # 由 set_volume 设置的总音量偏移
var _fade_t := 0.0
var _fading := false
var _from_db := 0.0
var _to_db := 0.0
var _streams: Dictionary = {}  # id -> AudioStream（懒加载 + 缓存）


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # 暂停时音乐继续（否则暂停菜单里一片死寂）
	_ensure_players()

## 懒创建播放器。_ready 在 --script 测试模式下可能晚于首次调用，
## 所以 play() 里也会兜底调一次，避免 "Out of bounds get index" 崩溃。
func _ensure_players() -> void:
	if _players.size() >= 2:
		return
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		p.volume_db = SILENT_DB
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_players.append(p)

func _process(delta: float) -> void:
	if not _fading:
		return
	_fade_t += delta
	var k := clampf(_fade_t / FADE_SECONDS, 0.0, 1.0)
	# 平滑曲线，避免线性淡变听感上"前快后慢"
	var e := k * k * (3.0 - 2.0 * k)
	var other := 1 - _active
	if is_instance_valid(_players[_active]):
		_players[_active].volume_db = lerpf(_from_db, _to_db, e) + _master_db
	if is_instance_valid(_players[other]):
		_players[other].volume_db = lerpf(_to_db, SILENT_DB, e) + _master_db
	if k >= 1.0:
		_fading = false
		if is_instance_valid(_players[other]):
			_players[other].stop()
			_players[other].volume_db = SILENT_DB


## 切歌（幂等：同一首重复调用不会重播）
func play(id: String) -> void:
	if id == _current:
		return
	if not TRACKS.has(id):
		stop()
		return
	_ensure_players()
	var stream := _get_stream(id)
	if stream == null:
		return
	var next := 1 - _active
	var pl := _players[next]
	if pl == null or not is_instance_valid(pl):
		return
	pl.stream = stream
	pl.volume_db = SILENT_DB + _master_db
	pl.play()
	# 从当前曲目音量淡到新曲目基准音量
	_from_db = SILENT_DB
	_to_db = float(BASE_DB.get(id, -12.0))
	_fade_t = 0.0
	_fading = true
	_active = next
	_current = id

func stop() -> void:
	_current = ""
	_fading = false
	for p in _players:
		if p != null and is_instance_valid(p):
			p.stop()
			p.volume_db = SILENT_DB

## 暂停菜单的音量滑块调用这里；Sfx 也由它调用，两者保持同步
func set_volume(percent: float) -> void:
	var p := clampf(percent, 0.0, 100.0) / 100.0
	_master_db = linear_to_db(maxf(p, 0.0001))
	if _master_db < -70.0:
		_master_db = -80.0
	# 立刻应用到正在播的那一路（淡变中则交给 _process 平滑）
	if not _fading and _current != "" and is_instance_valid(_players[_active]):
		_players[_active].volume_db = float(BASE_DB.get(_current, -12.0)) + _master_db

func current_track() -> String:
	return _current

func is_playing() -> bool:
	return _current != "" and is_instance_valid(_players[_active]) and _players[_active].playing

## 测试用：暴露内部状态
func debug_state() -> Dictionary:
	return {
		"current": _current,
		"master_db": _master_db,
		"fading": _fading,
		"playing": is_playing(),
	}

func _get_stream(id: String) -> AudioStream:
	if _streams.has(id):
		return _streams[id] as AudioStream
	var path := str(TRACKS.get(id, ""))
	if path == "" or not ResourceLoader.exists(path):
		_streams[id] = null
		return null
	var st := load(path) as AudioStream
	# WAV 默认不循环，这里强制打开循环（BGM 必须无缝循环）
	if st is AudioStreamWAV:
		(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(st as AudioStreamWAV).loop_end = int((st as AudioStreamWAV).get_length() * (st as AudioStreamWAV).mix_rate)
	_streams[id] = st
	return st
