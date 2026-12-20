## 程序化合成 8 音效（任务6 / task-14）
##
## 设计要点：
##   * 纯数学合成，不读任何外部音频文件；工程里不需要 assets/sfx 目录。
##   * 采样生成（render_samples / render_samples_raw）是静态纯函数，headless 无音频
##     设备时也能跑，供 tools/verify_sfx.gd 验证。
##   * 播放走 AudioStreamGenerator + AudioStreamPlayer 对象池：池在 _ready 时一次性
##     建好 8 个槽位，play() 只复用，绝不每次 new AudioStreamPlayer。
##   * 合成结束统一归一化到峰值 <= 0.6；首尾各 5ms 线性淡入淡出（端点严格为 0），
##     播放器增益上限 +3dB（0.6 * 1.41 < 1.0），避免削波爆音。
##
## 用法：
##   var sfx := Sfx.new()
##   add_child(sfx)                 # 需要进树，_process 才会把采样推进生成器
##   sfx.play("hit")
##   sfx.play("pickup", -3.0, 1.2)
##   sfx.set_volume(-6.0)
##   sfx.stop_all()
##
## 可用名字：attack / hit / block / perfect_block / guard_break / execute / hurt / pickup
extends Node

const SAMPLE_RATE := 44100
const PEAK_LIMIT := 0.6
const FADE_SECONDS := 0.005
const MAX_GAIN_DB := 3.0
const MIN_GAIN_DB := -80.0
const POOL_SIZE := 8
const BUFFER_SECONDS := 0.5

const WAVE_SINE := 0
const WAVE_SAW := 1
const WAVE_SQUARE := 2

const DURATIONS := {
	"attack": 0.08,
	"hit": 0.06,
	"block": 0.12,
	"perfect_block": 0.18,
	"guard_break": 0.20,
	"execute": 0.35,
	"hurt": 0.15,
	"pickup": 0.20,
	# 2026-12-15 新增：击杀 / 波次开始 / 精英登场 / 祝福获得 / 死亡 / 阶段完成
	"kill": 0.26,
	"wave": 0.34,
	"elite": 0.42,
	"boon": 0.46,
	"death": 0.60,
	"clear": 0.50,
}

const NAMES := [
	"attack", "hit", "block", "perfect_block",
	"guard_break", "execute", "hurt", "pickup",
	"kill", "wave", "elite", "boon", "death", "clear",
]

## 新增音效（2026-12-15）：只用已有合成原语，风格与前 8 个一致（短促、程序化、单声道双相）。
## 保持独立的 render 逻辑以免动到旧 8 个的验证（verify_sfx 逐点对比时长/包络/波形）。


# ------------------------------------------------------------------
# 采样生成（静态、确定性、无外部依赖）
# ------------------------------------------------------------------

## 返回带 5ms 首尾淡入淡出的立体声采样（左右同相单声道）。
static func render_samples(sfx_name: String, sample_rate: int = SAMPLE_RATE) -> PackedVector2Array:
	var raw := render_samples_raw(sfx_name, sample_rate)
	var n := raw.size()
	if n == 0:
		return PackedVector2Array()
	var fade := _fade_len(n, sample_rate)
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		var env := 1.0
		if i < fade:
			env = float(i) / float(fade)
		elif i >= n - fade:
			env = float(n - 1 - i) / float(fade)
		out[i] = raw[i] * env
	return out


## 合成 + 峰值归一化，但不加淡入淡出。验证脚本用它逐点核对淡入淡出曲线。
static func render_samples_raw(sfx_name: String, sample_rate: int = SAMPLE_RATE) -> PackedVector2Array:
	var dur := float(DURATIONS.get(sfx_name, 0.0))
	if dur <= 0.0 or sample_rate < 1000:
		return PackedVector2Array()
	var n := int(round(dur * float(sample_rate)))
	var mono := PackedFloat32Array()
	mono.resize(n)
	var seed := sfx_name.hash()

	match sfx_name:
		"attack":
			# 短促下扫斩击 + 一记高频咔哒
			_add_tone(mono, sample_rate, 1200.0, 260.0, 0.75, 38.0, WAVE_SAW, 0.0)
			_add_tone(mono, sample_rate, 180.0, 150.0, 0.35, 30.0, WAVE_SINE, 0.25)
			_add_noise(mono, sample_rate, 0.40, 65.0, 6000.0, seed)
		"hit":
			# 闷响：低频体感 + 宽带噪声
			_add_noise(mono, sample_rate, 0.85, 55.0, 3500.0, seed)
			_add_tone(mono, sample_rate, 160.0, 90.0, 0.65, 42.0, WAVE_SINE, 0.0)
		"block":
			# 金属格挡：两枚失谐泛音 + 方波硬度
			_add_tone(mono, sample_rate, 440.0, 420.0, 0.60, 22.0, WAVE_SINE, 0.0)
			_add_tone(mono, sample_rate, 660.0, 640.0, 0.40, 28.0, WAVE_SINE, 0.3)
			_add_tone(mono, sample_rate, 220.0, 210.0, 0.25, 30.0, WAVE_SQUARE, 0.0)
			_add_noise(mono, sample_rate, 0.28, 50.0, 5000.0, seed)
		"perfect_block":
			# 完美格挡：更亮的三级泛音 + 后半段上扬 sparkle
			_add_tone(mono, sample_rate, 880.0, 870.0, 0.50, 16.0, WAVE_SINE, 0.0)
			_add_tone(mono, sample_rate, 1320.0, 1300.0, 0.35, 20.0, WAVE_SINE, 0.2)
			_add_tone(mono, sample_rate, 1760.0, 1720.0, 0.22, 26.0, WAVE_SINE, 0.5)
			_add_tone(mono, sample_rate, 1200.0, 2400.0, 0.20, 18.0, WAVE_SINE, 0.0, 0.06)
			_add_noise(mono, sample_rate, 0.16, 40.0, 7000.0, seed)
		"guard_break":
			# 破防：低沉碎裂 + 下坠锯齿
			_add_noise(mono, sample_rate, 0.75, 14.0, 1800.0, seed)
			_add_tone(mono, sample_rate, 300.0, 70.0, 0.55, 16.0, WAVE_SAW, 0.0)
			_add_tone(mono, sample_rate, 110.0, 70.0, 0.32, 22.0, WAVE_SQUARE, 0.4)
		"execute":
			# 处决：长尾下潜 sub + 第二段钝击（0.16s 后）
			_add_tone(mono, sample_rate, 160.0, 45.0, 0.85, 9.0, WAVE_SINE, 0.0)
			_add_tone(mono, sample_rate, 90.0, 40.0, 0.38, 12.0, WAVE_SAW, 0.1)
			_add_noise(mono, sample_rate, 0.50, 10.0, 2200.0, seed)
			_add_noise(mono, sample_rate, 0.32, 18.0, 3000.0, seed + 7, 0.16)
			_add_tone(mono, sample_rate, 70.0, 55.0, 0.35, 14.0, WAVE_SINE, 0.0, 0.16)
		"hurt":
			# 受伤：下行颤音，带一点失真感
			_add_tone(mono, sample_rate, 340.0, 130.0, 0.68, 22.0, WAVE_SINE, 0.0)
			_add_tone(mono, sample_rate, 170.0, 100.0, 0.28, 26.0, WAVE_SQUARE, 0.3)
			_add_noise(mono, sample_rate, 0.22, 35.0, 2500.0, seed)
		"pickup":
			# 拾取：三音上行小琶音（660 / 990 / 1320）
			_add_tone(mono, sample_rate, 660.0, 660.0, 0.50, 26.0, WAVE_SINE, 0.0, 0.0)
			_add_tone(mono, sample_rate, 990.0, 990.0, 0.50, 24.0, WAVE_SINE, 0.0, 0.07)
			_add_tone(mono, sample_rate, 1320.0, 1320.0, 0.55, 20.0, WAVE_SINE, 0.0, 0.14)
			_add_noise(mono, sample_rate, 0.10, 30.0, 8000.0, seed)
		"kill":
			# 击杀：闷响 + 下行音（比 hit 更实、更短促，不与 execute 抢戏）
			_add_noise(mono, sample_rate, 0.80, 34.0, 1800.0, seed)
			_add_tone(mono, sample_rate, 240.0, 110.0, 0.65, 26.0, WAVE_SINE, 0.0)
			_add_tone(mono, sample_rate, 120.0, 60.0, 0.45, 40.0, WAVE_SQUARE, 0.2)
		"wave":
			# 波次开始：两声沉鼓（低频下扫 + 噪声瞬态），有压迫感但不刺耳
			_add_tone(mono, sample_rate, 110.0, 78.0, 0.75, 14.0, WAVE_SINE, 0.0, 0.0)
			_add_noise(mono, sample_rate, 0.35, 40.0, 1200.0, seed, 0.0)
			_add_tone(mono, sample_rate, 96.0, 64.0, 0.60, 16.0, WAVE_SINE, 0.0, 0.16)
			_add_noise(mono, sample_rate, 0.28, 45.0, 1000.0, seed + 3, 0.16)
		"elite":
			# 精英登场：低铜管感三连下行（140/112/94）+ 金属噪声
			_add_tone(mono, sample_rate, 150.0, 140.0, 0.55, 10.0, WAVE_SAW, 0.0, 0.0)
			_add_tone(mono, sample_rate, 118.0, 112.0, 0.55, 10.0, WAVE_SAW, 0.0, 0.12)
			_add_tone(mono, sample_rate, 96.0, 92.0, 0.62, 8.0, WAVE_SAW, 0.32, 0.24)
			_add_noise(mono, sample_rate, 0.22, 18.0, 2600.0, seed)
		"boon":
			# 祝福获得：明亮上行四音琶音（523/659/784/1047）+ 尾音泛星
			_add_tone(mono, sample_rate, 523.25, 523.25, 0.45, 18.0, WAVE_SINE, 0.0, 0.0)
			_add_tone(mono, sample_rate, 659.25, 659.25, 0.45, 18.0, WAVE_SINE, 0.0, 0.08)
			_add_tone(mono, sample_rate, 783.99, 783.99, 0.50, 16.0, WAVE_SINE, 0.0, 0.16)
			_add_tone(mono, sample_rate, 1046.5, 1046.5, 0.55, 12.0, WAVE_SINE, 0.0, 0.24)
			_add_tone(mono, sample_rate, 1568.0, 1568.0, 0.18, 16.0, WAVE_SINE, 0.0, 0.30)
		"death":
			# 死亡：长下潜 sub + 噪声尾，沉闷收束
			_add_tone(mono, sample_rate, 130.0, 32.0, 0.85, 5.0, WAVE_SINE, 0.0)
			_add_tone(mono, sample_rate, 65.0, 30.0, 0.40, 8.0, WAVE_SAW, 0.1, 0.1)
			_add_noise(mono, sample_rate, 0.45, 7.0, 900.0, seed)
		"clear":
			# 阶段完成：明亮上行三音（392/523/784）+ 轻噪声尾
			_add_tone(mono, sample_rate, 392.0, 392.0, 0.50, 12.0, WAVE_SINE, 0.0, 0.0)
			_add_tone(mono, sample_rate, 523.25, 523.25, 0.55, 12.0, WAVE_SINE, 0.0, 0.12)
			_add_tone(mono, sample_rate, 783.99, 783.99, 0.55, 8.0, WAVE_SINE, 0.0, 0.24)
			_add_noise(mono, sample_rate, 0.10, 12.0, 6000.0, seed, 0.2)

	# 峰值归一化：所有音效统一压到 <= PEAK_LIMIT，留足数字余量
	var peak := 0.0
	for i in n:
		peak = maxf(peak, absf(mono[i]))
	if peak > PEAK_LIMIT:
		var k := PEAK_LIMIT / peak
		for i in n:
			mono[i] *= k

	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		out[i] = Vector2(mono[i], mono[i])
	return out


static func _fade_len(n: int, sample_rate: int) -> int:
	return maxi(1, mini(int(float(sample_rate) * FADE_SECONDS), maxi(1, n / 2)))


## 无状态确定性噪声：同一个 (i, seed) 永远返回同一个值，验证可复现。
static func _noise(i: int, seed: int) -> float:
	var x: int = (i * 374761393 + seed * 668265263) & 0x7fffffff
	x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
	x = x ^ (x >> 16)
	return float(x & 0xffff) / 32767.5 - 1.0


static func _add_tone(mono: PackedFloat32Array, sr: int, f0: float, f1: float,
		amp: float, decay: float, wave: int, phase0: float, start_sec: float = 0.0) -> void:
	var n := mono.size()
	var start_i := clampi(int(start_sec * float(sr)), 0, maxi(0, n - 1))
	var inv_sr := 1.0 / float(sr)
	var span_sec := maxf(0.0001, float(n - start_i) * inv_sr)
	var ph := phase0
	for i in range(start_i, n):
		var t := float(i - start_i) * inv_sr
		var freq := f0 + (f1 - f0) * (t / span_sec)
		ph += freq * inv_sr
		ph = fmod(ph, 1.0)
		if ph < 0.0:
			ph += 1.0
		var v := 0.0
		match wave:
			WAVE_SAW:
				v = 2.0 * ph - 1.0
			WAVE_SQUARE:
				v = 1.0 if ph < 0.5 else -1.0
			_:
				v = sin(TAU * ph)
		mono[i] += amp * v * exp(-decay * t)


static func _add_noise(mono: PackedFloat32Array, sr: int, amp: float, decay: float,
		cutoff_hz: float, seed: int, start_sec: float = 0.0) -> void:
	var n := mono.size()
	var start_i := clampi(int(start_sec * float(sr)), 0, maxi(0, n - 1))
	var inv_sr := 1.0 / float(sr)
	var a := clampf(cutoff_hz * inv_sr, 0.01, 0.99)   # 一阶低通，压掉刺耳高频
	var lp := 0.0
	for i in range(start_i, n):
		var t := float(i - start_i) * inv_sr
		var raw := _noise(i, seed)
		lp += a * (raw - lp)
		mono[i] += amp * lp * exp(-decay * t)


# ------------------------------------------------------------------
# 播放：AudioStreamGenerator + 复用 AudioStreamPlayer 池
# ------------------------------------------------------------------

var _master_db := 0.0
var _pool: Array[Dictionary] = []
var _seq := 0


func _ready() -> void:
	set_process(true)
	_ensure_pool()


func _ensure_pool() -> void:
	if not _pool.is_empty():
		return
	for _i in POOL_SIZE:
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = float(SAMPLE_RATE)
		gen.buffer_length = BUFFER_SECONDS
		var player := AudioStreamPlayer.new()
		player.stream = gen
		player.volume_db = _master_db
		add_child(player)
		_pool.append({
			"player": player,
			"generator": gen,
			"pending": PackedVector2Array(),
			"offset": 0,
			"active": false,
			"seq": 0,
			"misses": 0,
		})


## 播放一个音效。name 必须是 NAMES 里的名字，未知名字静默忽略。
## volume_db 是相对主音量的增量；pitch 通过改生成器 mix_rate 实现变调。
func play(name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not DURATIONS.has(name):
		return
	if _pool.is_empty():
		_ensure_pool()

	# 优先空闲槽；全忙时抢占最老的一次（按 seq），保证池大小恒定
	var idx := -1
	for i in _pool.size():
		if not bool(_pool[i]["active"]):
			idx = i
			break
	if idx < 0:
		idx = 0
		for i in range(1, _pool.size()):
			if int(_pool[i]["seq"]) < int(_pool[idx]["seq"]):
				idx = i

	var slot := _pool[idx]
	var player := slot["player"] as AudioStreamPlayer
	var gen := slot["generator"] as AudioStreamGenerator
	if player.playing:
		player.stop()

	var buf := render_samples(name, SAMPLE_RATE)
	var p := clampf(pitch, 0.25, 4.0)
	gen.mix_rate = clampf(float(SAMPLE_RATE) * p, 8000.0, 192000.0)
	# 合成峰值 0.6，增益上限 +3dB => 输出峰值 < 1.0，不会削波爆音
	player.volume_db = clampf(_master_db + volume_db, MIN_GAIN_DB, MAX_GAIN_DB)
	# 节点不在树里（headless 纯验证 / 尚未 add_child）时不能 AudioStreamPlayer.play()，
	# 否则引擎会打 ERROR。此时仍然把采样装进槽位，由在树后的下一次 play 覆盖。
	if not is_inside_tree():
		slot["pending"] = PackedVector2Array()
		slot["offset"] = 0
		slot["active"] = false
		slot["seq"] = _seq
		slot["misses"] = 0
		_seq += 1
		return
	player.play()

	slot["pending"] = buf
	slot["offset"] = 0
	slot["active"] = true
	slot["seq"] = _seq
	slot["misses"] = 0
	_seq += 1
	_pump_slot(slot)


## 设置主音量（dB）。只立即作用于空闲槽，避免正在播的声音被硬切产生咔哒；
## 新播放会用新的主音量。
func set_volume(db: float) -> void:
	_master_db = clampf(db, MIN_GAIN_DB, MAX_GAIN_DB)
	for slot in _pool:
		if not bool(slot["active"]):
			(slot["player"] as AudioStreamPlayer).volume_db = _master_db


## 立刻停止所有音效并清空待推缓冲区（幂等）。
func stop_all() -> void:
	for slot in _pool:
		(slot["player"] as AudioStreamPlayer).stop()
		slot["pending"] = PackedVector2Array()
		slot["offset"] = 0
		slot["active"] = false
		slot["misses"] = 0


## 退出场景树时彻底释放音频槽位。
##
## 【为什么要写这个】原来没有清理，进程退出时报：
##   Leaked instance: AudioStreamGeneratorPlayback - Reference count: 1
## 因为 AudioStreamPlayer 正在播放时持有 AudioStreamGeneratorPlayback 引用，
## 而引擎退出顺序是先清 ObjectDB 再清场景树，播放中的 playback 就成了孤儿。
## 显式 stop + 断开 stream，让引用计数归零。
func _exit_tree() -> void:
	_teardown()


## AUTOLOAD 在引擎退出时 _exit_tree 未必被调用，所以用 _notification 兜底。
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST \
			or what == NOTIFICATION_PREDELETE \
			or what == NOTIFICATION_EXIT_TREE:
		_teardown()


func _teardown() -> void:
	if _tom_down:
		return
	_tom_down = true
	stop_all()
	for slot in _pool:
		var player := slot["player"] as AudioStreamPlayer
		if player != null and is_instance_valid(player):
			player.stop()
			player.stream = null      # 断开对 AudioStreamGenerator 的引用
			if player.get_parent() == self:
				remove_child(player)
			player.free()             # 直接 free（不用 queue_free，退出时可能不再处理队列）
	_pool.clear()


var _tom_down := false


func _process(_delta: float) -> void:
	for slot in _pool:
		if bool(slot["active"]):
			_pump_slot(slot)


## 把采样分帧推入 AudioStreamGeneratorPlayback；缓冲满就下一帧继续。
## headless 没音频设备时拿不到 playback，做有限次重试后放弃该次播放，不崩、不泄漏。
func _pump_slot(slot: Dictionary) -> void:
	var pending: PackedVector2Array = slot["pending"]
	if pending.is_empty():
		slot["active"] = false
		return
	var player := slot["player"] as AudioStreamPlayer
	if not player.playing:
		slot["active"] = false
		slot["pending"] = PackedVector2Array()
		return
	var pb := player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		var misses := int(slot["misses"]) + 1
		slot["misses"] = misses
		if misses > 120:
			slot["active"] = false
			slot["pending"] = PackedVector2Array()
			player.stop()
		return
	slot["misses"] = 0
	var avail := pb.get_frames_available()
	if avail <= 0:
		return
	var off := int(slot["offset"])
	var count := mini(avail, pending.size() - off)
	if count <= 0:
		slot["active"] = false
		slot["pending"] = PackedVector2Array()
		return
	var chunk := PackedVector2Array()
	chunk.resize(count)
	for i in count:
		chunk[i] = pending[off + i]
	if pb.push_buffer(chunk):
		off += count
		slot["offset"] = off
		if off >= pending.size():
			slot["active"] = false
			slot["pending"] = PackedVector2Array()
	# push_buffer 返回 false 时原样留到下一帧重试


# ------------------------------------------------------------------
# 只读调试快照，给 tools/verify_sfx.gd 用（不改动播放状态）
# ------------------------------------------------------------------
func debug_state() -> Dictionary:
	var slots := []
	for slot in _pool:
		var gen := slot["generator"] as AudioStreamGenerator
		var player := slot["player"] as AudioStreamPlayer
		slots.append({
			"stream_class": gen.get_class(),
			"mix_rate": gen.mix_rate,
			"playing": player.playing,
			"volume_db": player.volume_db,
			"active": bool(slot["active"]),
			"seq": int(slot["seq"]),
		})
	return {
		"pool_size": _pool.size(),
		"master_db": _master_db,
		"slots": slots,
	}
