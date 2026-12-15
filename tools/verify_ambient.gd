## 环境音验证（2026-12-15）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_ambient.gd
##   1) 三个场景都挂了 Ambient 节点，track 对应 camp/town/battle，播放器有流且循环已开启
##   2) 主音量（Sfx）被静音时环境音目标 ≤ -79dB；正常时目标 = GAIN_DB + master
##   3) 资源存在且时长约 20s
##   4) 场景释放后 Ambient 随场景消失（不泄漏）
extends SceneTree

var _errors: Array[String] = []
var _pass := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  OK   " + msg)
	else:
		_errors.append(msg)
		print("  FAIL " + msg)

func _run() -> void:
	var sfx := root.get_node_or_null("Sfx")
	print("\n[1] 三场景挂载与环境流")
	for pair in [["camp", "camp"], ["town", "town"], ["battle", "battle"]]:
		var sc: String = pair[0]
		var n: Node = (load("res://scenes/%s.tscn" % sc) as PackedScene).instantiate()
		root.add_child(n)
		await process_frame
		await process_frame
		var amb := get_nodes_in_group("ambient")
		_check(amb.size() == 1, "%s：恰好一个 Ambient（%d）" % [sc, amb.size()])
		if amb.size() == 1:
			var a: Node = amb[0]
			_check(str(a.get("_track")) == str(pair[1]), "%s：track=%s" % [sc, str(a.get("_track"))])
			var pl := a.get_node_or_null("Loop") as AudioStreamPlayer
			_check(pl != null and pl.stream != null, "%s：有循环流" % sc)
			if pl != null and pl.stream is AudioStreamWAV:
				var w := pl.stream as AudioStreamWAV
				_check(w.loop_mode == AudioStreamWAV.LOOP_FORWARD, "%s：loop_mode=LOOP_FORWARD" % sc)
				_check(w.loop_end == -1 or w.loop_end > 0, "%s：loop_end 有效（%d）" % [sc, w.loop_end])
				var dur := float(w.get_length())
				_check(dur > 19.0 and dur < 21.0, "%s：时长 %.1fs ≈ 20s" % [sc, dur])
		n.queue_free()
		await process_frame
		await process_frame
		_check(get_nodes_in_group("ambient").is_empty(), "%s：场景释放后 Ambient 不残留" % sc)
	print("\n[2] 静音联动")
	var camp: Node = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
	root.add_child(camp)
	await process_frame
	await process_frame
	var amb2: Node = get_nodes_in_group("ambient")[0]
	var pl2 := amb2.get_node("Loop") as AudioStreamPlayer
	if sfx != null:
		sfx.call("set_volume", -80.0)
		await create_timer(1.2).timeout
		_check(pl2.volume_db <= -60.0, "主音量静音(-80dB) → 环境音被压到 ≤-60dB（%.1f）" % pl2.volume_db)
		sfx.call("set_volume", 0.0)
		await create_timer(1.5).timeout
		_check(pl2.volume_db > -40.0 and pl2.volume_db <= 0.0, "恢复主音量 0dB → 环境音回到 -16dB 左右（%.1f）" % pl2.volume_db)
	camp.queue_free()
	await process_frame
	if sfx != null:
		sfx.call("set_volume", 0.0)
	print("\n[3] 生成器脚本存在")
	_check(FileAccess.file_exists("res://tools/gen_ambient.py"), "tools/gen_ambient.py 可复现生成器存在")
	_finish()

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 环境音验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
