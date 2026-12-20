## 场景环境音（2026-12-15）
## 三个场景各一段 20 秒无缝循环：camp_amb（夜风/虫鸣/篝火）、town_amb（暖风/鸟鸣）、battle_amb（低频脉动/风）。
## 资源由 tools/gen_ambient.py 程序化生成，assets/audio/*.wav（导入为 AudioStreamWAV）。
## 用法：battle/town/camp 的 _ready 里 `AmbientScript.new()` add_child；
##       场景退出后节点随场景释放（AudioStreamPlayer 随父节点销毁），不需要手动停。
## 音量：相对 Sfx 主音量 -?dB（环境音 12 dB 左右，不抢音效）；尊重 Sfx 的静音/主音量（读 Sfx.debug_state().master_db）。
extends Node

const TRACKS := {
	"camp": "res://assets/audio/camp_amb.wav",
	"town": "res://assets/audio/town_amb.wav",
	"battle": "res://assets/audio/battle_amb.wav",
}
## 环境音相对主音量的衰减（dB）：越低越不抢戏
const GAIN_DB := -16.0
const FADE_IN := 0.6
const FADE_OUT := 0.25

var _player: AudioStreamPlayer = null
var _track := ""
var _t := 0.0
var _stopping := false

## 在 host 场景上挂一个环境音节点。track: camp / town / battle
static func create(track: String) -> Node:
	var s := load("res://scripts/ambient.gd")
	if s == null:
		return null
	var n: Node = (s as GDScript).new()
	n.set("_track", track)
	n.name = "Ambient"
	return n

func _ready() -> void:
	add_to_group("ambient")
	_player = AudioStreamPlayer.new()
	_player.name = "Loop"
	_player.bus = "Master"
	_player.volume_db = -60.0
	add_child(_player)
	var path := str(TRACKS.get(_track, ""))
	if path == "" or not ResourceLoader.exists(path):
		set_process(false)
		return
	var stream := load(path) as AudioStream
	if stream == null:
		set_process(false)
		return
	# 循环：对 AudioStreamWAV 直接设 loop_mode（导入的默认是 Disabled）
	if stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(stream as AudioStreamWAV).loop_begin = 0
		(stream as AudioStreamWAV).loop_end = -1
	_player.stream = stream
	_player.play()
	set_process(true)

func _master_db() -> float:
	var s := get_node_or_null("/root/Sfx")
	if s != null and s.has_method("debug_state"):
		var st: Dictionary = s.call("debug_state")
		if st.has("master_db"):
			return float(st["master_db"])
	return 0.0

func _process(delta: float) -> void:
	if _player == null:
		return
	_t += delta
	var master := _master_db()
	# 主音量静音时（<= -79）环境音也静音；否则跟随主音量（限幅到 [-40, 0]）
	var target := (GAIN_DB + clampf(master, -40.0, 0.0))
	if master <= -79.0 or _stopping:
		target = -80.0
	var cur := _player.volume_db
	var k := 1.0 - exp(-4.5 * delta)
	if _t < FADE_IN and not _stopping:
		cur = lerpf(-60.0, target, _t / FADE_IN)
	_player.volume_db = lerpf(cur, target, clampf(k * 2.0, 0.0, 1.0))
	if _player.playing and _player.get_playback_position() <= 0.001 and _t > 1.0:
		# 某些平台循环播放到底后不会自动重启：兜底重播
		_player.play()

func stop(fade: bool = true) -> void:
	_stopping = true
	if _player != null and not fade:
		_player.stop()
