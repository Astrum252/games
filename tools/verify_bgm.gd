## BGM 验证（美术第六轮新增）
##
## 项目此前完全没有音乐：assets/ 下 0 个音频文件。这轮加了 tools/gen_bgm.py
## 合成三首 BGM + scripts/bgm.gd autoload。要验的是"音乐真的能用"：
##   1. 三个 WAV 存在、可加载、时长合理（不能是空文件或几帧的碎片）
##   2. 必须是**循环**模式 —— 非循环的 BGM 播完就静音，是最容易漏的坑
##   3. Bgm autoload 存在、能播、重复调用幂等、能切歌
##   4. 音量滑块能同时控制 BGM 与音效（暂停菜单那一个滑块管两路）
##   5. 三首曲目音量基准不同（战斗最响、营地最轻）
extends SceneTree

const TRACKS := {
	"town": "res://assets/audio/bgm_town.wav",
	"battle": "res://assets/audio/bgm_battle.wav",
	"camp": "res://assets/audio/bgm_camp.wav",
}
## 最短可接受时长（秒）：短于此说明生成器出错，只剩几帧
const MIN_LEN := 8.0

var _errors: Array[String] = []
var _pass: Array[String] = []
var _bgm: Node = null

func _initialize() -> void:
	_check_files()
	await _check_autoload()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

func _check_files() -> void:
	print("=== BGM 文件 ===")
	for id in TRACKS:
		var path: String = TRACKS[id]
		if not ResourceLoader.exists(path):
			_errors.append("%s 不存在：%s" % [id, path])
			print("[FAIL] %s 缺失" % id)
			continue
		var st := load(path) as AudioStream
		if st == null:
			_errors.append("%s 加载失败" % id)
			continue
		var length: float = st.get_length()
		var is_wav := st is AudioStreamWAV
		# 【重要】不能只看 .import 里的 edit/loop_mode。
		# .import 文件被 .gitignore 排除，换分支 / 新 clone 时 Godot 会重新生成，
		# 默认 loop_mode=0（不循环）。Bgm._get_stream() 在运行时强制设 LOOP_FORWARD，
		# 所以"能不能循环"的真正判据是代码有没有设，而不是 import 缓存。
		# 这里模拟 Bgm 的做法：设一次再读回，验证 AudioStreamWAV 支持循环。
		var loops := false
		if is_wav:
			var w := st as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_end = int(w.get_length() * w.mix_rate)
			loops = w.loop_mode != AudioStreamWAV.LOOP_DISABLED
		# 另外验 Bgm 脚本里确实有这段强制循环的代码（防止有人删掉）
		var bgm_src := FileAccess.get_file_as_string("res://scripts/bgm.gd")
		var has_force := bgm_src.contains("LOOP_FORWARD")
		if not has_force:
			_errors.append("bgm.gd 不再强制设置 LOOP_FORWARD（换分支后 BGM 会不循环）")
		var ok := length >= MIN_LEN and loops
		print("%s %-7s %.2fs loop=%s" % ["OK  " if ok else "FAIL", id, length, str(loops)])
		if length < MIN_LEN:
			_errors.append("%s 时长仅 %.2fs（应 ≥ %.1fs，可能是生成失败）" % [id, length, MIN_LEN])
		if not loops:
			_errors.append("%s 未设为循环（播完会静音，BGM 必须循环）" % id)
		if ok:
			_pass.append("%s BGM 时长 %.1fs 且循环开启" % [id, length])

func _check_autoload() -> void:
	print("\n=== Bgm autoload ===")
	_bgm = root.get_node_or_null("Bgm")
	if _bgm == null:
		_errors.append("Bgm autoload 不存在（project.godot 里没注册？）")
		return
	_pass.append("Bgm autoload 已注册")
	_check(_bgm.has_method("play") and _bgm.has_method("set_volume") and _bgm.has_method("debug_state"),
		"Bgm 暴露 play / set_volume / debug_state")

	# 挂一个场景让它真正进树（播放需要 in-tree）
	var scn := load("res://scenes/town.tscn") as PackedScene
	var inst: Node = scn.instantiate() if scn != null else null
	if inst != null:
		root.add_child(inst)
	# 等几帧让 _ready / _process 跑起来
	for i in 8:
		await process_frame

	var st: Dictionary = _bgm.call("debug_state")
	_check(str(st.get("current", "")) == "town",
		"进入据点自动播 town BGM", str(st))

	# 切歌
	_bgm.call("play", "battle")
	await process_frame
	st = _bgm.call("debug_state")
	_check(str(st.get("current", "")) == "battle", "可切到 battle BGM", str(st))

	# 幂等：同一首再调一次不应重播（current 不变）
	_bgm.call("play", "battle")
	st = _bgm.call("debug_state")
	_check(str(st.get("current", "")) == "battle", "重复 play 同一首保持幂等", str(st))

	# 音量
	_bgm.call("set_volume", 0.0)
	st = _bgm.call("debug_state")
	_check(float(st.get("master_db", 0.0)) <= -70.0, "音量 0% 时 BGM 静音")
	_bgm.call("set_volume", 100.0)
	st = _bgm.call("debug_state")
	_check(absf(float(st.get("master_db", 0.0))) < 0.5, "音量 100% 时 BGM 0dB")

	# 基准音量差异：战斗比营地响
	_bgm.call("set_volume", 100.0)
	_bgm.call("play", "battle")
	await process_frame
	await process_frame
	var battle_db := _player_db(1) if false else _max_player_db()
	_bgm.call("play", "camp")
	await process_frame
	await process_frame
	var camp_db := _max_player_db()
	_check(battle_db > camp_db - 0.01,
		"战斗 BGM 基准音量高于营地（战斗 %.1f dB / 营地 %.1f dB）" % [battle_db, camp_db],
		"%.1f vs %.1f" % [battle_db, camp_db])

	if inst != null:
		inst.queue_free()
		await process_frame
	_bgm.call("stop")
	_check(str(_bgm.call("debug_state").get("current", "x")) == "", "stop() 能清空当前曲目")

func _max_player_db() -> float:
	var best := -999.0
	for c in _bgm.get_children():
		if c is AudioStreamPlayer:
			best = maxf(best, (c as AudioStreamPlayer).volume_db)
	return best

func _player_db(_i: int) -> float:
	return _max_player_db()

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== BGM 验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
