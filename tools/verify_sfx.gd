## 程序化音效验证（task-14 / 任务6）
## 用法：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path D:\works\games \
##       --script res://tools/verify_sfx.gd
##
## 检查项：
##   0. 8 个音效都能生成（非空、采样数 = round(duration * 44100)）
##   1. 实际时长符合设计表（±1 采样）
##   2. 所有采样无 NaN / Inf，峰值 <= 0.6
##   3. 首尾各 5ms 淡入淡出（端点为 0，单调收敛，与线性包络一致）
##   4. 8 种音效波形两两不同（不是同一个音换名字）
##   5. AudioStreamGenerator + AudioStreamPlayer 池：大小恒定 8，复用不每次 new
##   6. stop_all / set_volume 生效；连播 10 次不崩
##   7. headless 下 play() 不抛异常（没音频设备也能生成采样数据）
##
## 不写任何文件，不改 git，不碰现有文件。
extends SceneTree

const SFX := preload("res://scripts/sfx.gd")

const EXPECTED := {
	"attack": 0.08,
	"hit": 0.06,
	"block": 0.12,
	"perfect_block": 0.18,
	"guard_break": 0.20,
	"execute": 0.35,
	"hurt": 0.15,
	"pickup": 0.20,
}
const ORDER := [
	"attack", "hit", "block", "perfect_block",
	"guard_break", "execute", "hurt", "pickup",
]
const SR := 44100
const PEAK_LIMIT := 0.6
const FADE_SEC := 0.005

var _errors: Array[String] = []
var _pass: Array[String] = []
var _warns: Array[String] = []
var _samples: Dictionary = {}


func _initialize() -> void:

	print("=== SFX 程序化合成验证 (Godot %s) ===" % Engine.get_version_info()["string"])
	print("说明：headless 下音频设备可能不存在，本验证直接检查生成的采样数据与播放器池状态。")

	var raws: Dictionary = {}
	for name in ORDER:
		var raw := SFX.render_samples_raw(name, SR)
		var faded := SFX.render_samples(name, SR)
		_samples[name] = faded
		raws[name] = raw
		_check_samples(name, raw, faded)

	_check_distinct()
	_check_pool()

	_report()


func _check_samples(name: String, raw: PackedVector2Array, faded: PackedVector2Array) -> void:
	var want := int(round(float(EXPECTED[name]) * float(SR)))
	var got := faded.size()
	if got != want:
		_errors.append("%s: 采样数 %d，应为 %d（时长 %.2fs）" % [name, got, want, float(EXPECTED[name])])
		return
	if raw.size() != got:
		_errors.append("%s: raw 采样数 %d != faded %d" % [name, raw.size(), got])
		return
	_pass.append("%s: 生成成功，%d 采样 = %.2fs" % [name, got, float(EXPECTED[name])])

	# NaN / Inf / 峰值
	var peak := 0.0
	var bad := 0
	for i in got:
		var v := faded[i]
		if is_nan(v.x) or is_nan(v.y) or is_inf(v.x) or is_inf(v.y):
			bad += 1
		peak = maxf(peak, absf(v.x))
		peak = maxf(peak, absf(v.y))
	if bad > 0:
		_errors.append("%s: 有 %d 个 NaN/Inf 采样" % [name, bad])
	else:
		_pass.append("%s: %d 个采样全部有限（无 NaN/Inf）" % [name, got])
	if peak > PEAK_LIMIT + 0.0001:
		_errors.append("%s: 峰值 %.4f > %.2f" % [name, peak, PEAK_LIMIT])
	else:
		_pass.append("%s: 峰值 %.4f <= %.2f" % [name, peak, PEAK_LIMIT])

	# 首尾 5ms 淡入淡出：raw 与 faded 的逐点比值应等于线性包络
	var fade := maxi(1, mini(int(float(SR) * FADE_SEC), got / 2))
	var in_bad := 0
	var out_bad := 0
	for i in fade:
		var e := float(i) / float(fade)
		if not _env_ok(raw[i], faded[i], e):
			in_bad += 1
	for i in range(got - fade, got):
		var e := float(got - 1 - i) / float(fade)
		if not _env_ok(raw[i], faded[i], e):
			out_bad += 1
	if absf(faded[0].x) > 0.000001 or absf(faded[got - 1].x) > 0.000001:
		_errors.append("%s: 端点不为 0（起止会爆音）" % name)
	elif in_bad > 0 or out_bad > 0:
		_errors.append("%s: 淡入淡出曲线不符（head %d / tail %d 点）" % [name, in_bad, out_bad])
	else:
		_pass.append("%s: 首尾 %dms 淡入淡出正确（端点为 0，线性包络）" % [
			name, int(FADE_SEC * 1000.0)])


func _env_ok(r: Vector2, f: Vector2, e: float) -> bool:
	for v in [r.x, f.x]:
		if is_nan(v) or is_inf(v):
			return false
	var want := r.x * e
	return absf(f.x - want) <= 0.00005


func _check_distinct() -> void:
	if _errors.size() > 0:
		return
	var identical := 0
	for i in ORDER.size():
		for j in range(i + 1, ORDER.size()):
			var a: PackedVector2Array = _samples[ORDER[i]]
			var b: PackedVector2Array = _samples[ORDER[j]]
			if a.size() != b.size():
				continue
			var diff := 0.0
			for k in a.size():
				diff += absf(a[k].x - b[k].x)
			if diff < 0.001:
				identical += 1
				_errors.append("%s 与 %s 波形完全相同" % [ORDER[i], ORDER[j]])
	if identical == 0:
		_pass.append("8 种音效波形两两不同（无换名复用）")


func _check_pool() -> void:
	var sfx := SFX.new()
	root.add_child(sfx)
	# 触发 _ready / 池初始化（root.add_child 会调用 _ready）；
	# 必须 process_frame 让节点真正进入场景树，否则 AudioStreamPlayer.play() 会被引擎拒绝。
	await process_frame
	sfx.play("hit")
	var st: Dictionary = sfx.debug_state()
	if int(st["pool_size"]) != 8:
		_errors.append("播放器池大小 = %d，应为 8" % st["pool_size"])
	else:
		_pass.append("播放器池大小 = 8（AudioStreamGenerator + AudioStreamPlayer 预建）")

	var slots: Array = st["slots"]
	var classes_ok := true
	for slot in slots:
		if str(slot["stream_class"]) != "AudioStreamGenerator":
			classes_ok = false
	if classes_ok:
		_pass.append("8 个槽位全部使用 AudioStreamGenerator 流（无外部音频文件）")
	else:
		_errors.append("有槽位不是 AudioStreamGenerator 流")

	# 连播 10 次：池大小恒定，seq 递增，无异常
	var before_pool := int(st["pool_size"])
	for i in 10:
		sfx.play(ORDER[i % ORDER.size()], float(i % 3) - 1.0, 0.9 + 0.02 * float(i))
	st = sfx.debug_state()
	if int(st["pool_size"]) != before_pool:
		_errors.append("连播 10 次后池大小变成 %d（应恒为 %d，禁止每次 new）" % [
			st["pool_size"], before_pool])
	else:
		_pass.append("连播 10 次后池大小仍为 8（复用玩家，未新建节点）")
	var seqs: Array = []
	for slot in st["slots"]:
		seqs.append(int(slot["seq"]))
	seqs.sort()
	if int(seqs.back()) < 10:
		_errors.append("连播 10 次后 seq 最大值 = %d，播放未生效" % int(seqs.back()))
	else:
		_pass.append("连播 10 次 seq 递增到 %d（无崩溃、无异常）" % int(seqs.back()))

	# set_volume / stop_all
	sfx.set_volume(-6.0)
	st = sfx.debug_state()
	if not is_equal_approx(float(st["master_db"]), -6.0):
		_errors.append("set_volume(-6) 后 master_db = %f" % float(st["master_db"]))
	else:
		_pass.append("set_volume(-6.0) 生效，主音量 = -6dB")
	sfx.stop_all()
	st = sfx.debug_state()
	var still_active := 0
	for slot in st["slots"]:
		if bool(slot["active"]):
			still_active += 1
	if still_active != 0:
		_errors.append("stop_all() 后仍有 %d 个槽位 active" % still_active)
	else:
		_pass.append("stop_all() 后所有槽位停止（幂等、无残留）")

	sfx.queue_free()
	await process_frame


func _report() -> void:
	print("")
	print("=== 采样摘要（8 个音效）===")
	print("%-15s %-8s %-8s %-8s %-8s" % ["name", "samples", "duration", "peak", "fade(ms)"])
	for name in ORDER:
		var buf: PackedVector2Array = _samples.get(name, PackedVector2Array())
		if buf.is_empty():
			print("%-15s %-8s %-8s %-8s %-8s" % [name, "FAIL", "-", "-", "-"])
			continue
		var peak := 0.0
		for v in buf:
			peak = maxf(peak, absf(v.x))
		print("%-15s %-8d %-8.2f %-8.4f %-8d" % [
			name, buf.size(), float(buf.size()) / float(SR), peak, int(FADE_SEC * 1000.0)])

	print("")
	if not _warns.is_empty():
		print("=== 警告 %d 条 ===" % _warns.size())
		for w in _warns:
			print("  ! ", w)
	if _errors.is_empty():
		print("=== 通过 %d 项，8 个程序化音效全部合格 ===" % _pass.size())
		for p in _pass:
			print("  OK  ", p)
	else:
		print("=== 通过 %d 项 ===" % _pass.size())
		for p in _pass:
			print("  OK  ", p)
		print("=== 错误 %d 条 ===" % _errors.size())
		for e in _errors:
			print("  X  ", e)
	quit(0 if _errors.is_empty() else 1)
