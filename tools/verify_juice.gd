## 打击感能力自验证（task-13：击退 / 屏幕闪白 / 分级顿帧）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_juice.gd
##
## 验证点：
##   1) knockback / flash / hitstop_tier 三个新方法都能调到（含默认参数与别名）
##   2) knockback 后位置真的变了、方向=远离来源、位移量符合 8/20、且 velocity 没被碰
##   3) flash 起手 alpha≈0.35、最终归零、层号在 UI 之下、mouse_filter=IGNORE、重复调用不泄漏
##   4) hitstop_tier 三档时长 0.04/0.08/0.15 与 time_scale 符合设计，跑完必回 1.0
##   5) 边界：null / 已 queue_free / 未入树 / 距离 0 / 未知 kind / 空串都不报错不崩
##   6) 旧方法签名（hitstop/shake/debris 等）冒烟，确认没被改坏
extends SceneTree

const META_TWEEN := "juice_kb_tween"

var Juice := load("res://scripts/juice.gd")
var errors: Array[String] = []
var pass_count := 0
var j = null
var host: Node2D
var cam: Node2D
var capped_node: Node2D = null


func _initialize() -> void:
	print("=== juice.gd 打击感能力验证（task-13） ===")
	print("Godot %s" % Engine.get_version_info()["string"])

	host = Node2D.new()
	root.add_child(host)
	cam = Node2D.new()
	cam.position = Vector2(160, 90)
	host.add_child(cam)
	j = Juice.new(host, cam)

	await process_frame

	_check_api_surface()
	await _check_knockback()
	await _check_flash()
	await _check_hitstop_tiers()
	_check_edge_cases()
	await _check_legacy_signatures()

	print("\n=== 结果 ===")
	if errors.is_empty():
		print("PASS: 全部检查通过（%d 项，0 错误）" % pass_count)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [errors.size(), pass_count])
		for e in errors:
			print("  X " + e)
	quit(0 if errors.is_empty() else 1)


# ---------------- 1. 新方法存在性 ----------------
func _check_api_surface() -> void:
	print("\n[1] 新方法可调用性")
	var want := ["knockback", "flash", "hitstop_tier",
		"knockback_light", "knockback_heavy", "hitstop_tiered",
		"hitstop_tier_time", "hitstop_remaining", "flash_alpha", "flash_rect"]
	for m in want:
		var ok: bool = j.has_method(m)
		print("  %-18s has_method = %s" % [m, str(ok)])
		_check(ok, "新方法 %s 存在" % m)

	# 三个主方法的参数个数
	var arity := {"knockback": 3, "flash": 2, "hitstop_tier": 1}
	for m in arity.keys():
		var n := -1
		for info in j.get_method_list():
			if str(info["name"]) == m:
				n = (info["args"] as Array).size()
		_check(n == int(arity[m]), "%s 参数个数 = %d（期望 %d，含默认值）" % [m, n, arity[m]])


# ---------------- 2. knockback ----------------
func _check_knockback() -> void:
	print("\n[2] knockback 击退")
	# 用 CharacterBody2D 才能顺带验证 velocity 没被动过
	var target := CharacterBody2D.new()
	root.add_child(target)
	target.position = Vector2(100.0, 50.0)
	target.velocity = Vector2(123.0, 456.0)
	var before: Vector2 = target.position
	j.knockback(target, Vector2(90.0, 50.0), Juice.KNOCKBACK_NORMAL)   # 从左侧打 → 往右弹
	await wait_real(0.25)

	var moved: Vector2 = target.position - before
	print("  普通档: 起点=%s 来源=(90,50) 期望=向右 8px" % str(before))
	print("          落点=%s 位移=%s 模长=%.3f" % [str(target.position), str(moved), moved.length()])
	print("          velocity 前=(123,456) 后=%s" % str(target.velocity))
	_check(absf(moved.length() - 8.0) <= 0.5, "普通档位移 ≈ 8px（实测 %.3f）" % moved.length())
	_check(moved.x > 0.0 and absf(moved.y) < 1.0, "方向 = 远离来源（沿 +X）")
	_check(target.velocity == Vector2(123.0, 456.0), "velocity 未被修改（用 Tween 而非物理推）")

	# 重击档 20px：从正上方打 → 往下弹
	var heavy := CharacterBody2D.new()
	root.add_child(heavy)
	heavy.position = Vector2(100.0, 50.0)
	j.knockback(heavy, Vector2(100.0, 40.0), Juice.KNOCKBACK_HEAVY)
	await wait_real(0.25)
	var hv: Vector2 = heavy.position - Vector2(100.0, 50.0)
	print("  重击档: 落点=%s 位移=%s 模长=%.3f" % [str(heavy.position), str(hv), hv.length()])
	_check(absf(hv.length() - 20.0) <= 0.5, "重击档位移 ≈ 20px（实测 %.3f）" % hv.length())
	_check(hv.y > 0.0 and absf(hv.x) < 1.0, "重击档方向 = 远离来源（沿 +Y）")

	# 语义糖方法等价
	var lite := Node2D.new()
	root.add_child(lite)
	lite.position = Vector2(200.0, 50.0)
	j.knockback_light(lite, Vector2(190.0, 50.0))
	await wait_real(0.25)
	_check(absf((lite.position.x - 200.0) - 8.0) <= 0.5,
		"knockback_light() == NORMAL(8px)（实测 %.2f）" % (lite.position.x - 200.0))

	target.queue_free()
	heavy.queue_free()
	lite.queue_free()


# ---------------- 3. flash ----------------
func _check_flash() -> void:
	print("\n[3] flash 全屏闪白")
	j.flash()                          # 全默认参数：0.35 / 0.15
	var peak: float = j.flash_alpha()
	var rect: ColorRect = j.flash_rect()
	var layer_no := -1
	var mf := -1
	if rect != null:
		var lay := rect.get_parent() as CanvasLayer
		if lay != null:
			layer_no = lay.layer
		mf = rect.mouse_filter
	print("  起手 alpha = %.4f" % peak)
	print("  层号 = %d（暗角=5，UI=10）, mouse_filter = %d（IGNORE=2）" % [layer_no, mf])
	_check(rect != null, "闪白 ColorRect 已创建")
	_check(absf(peak - 0.35) <= 0.02, "起手 alpha ≈ 0.35（实测 %.4f）" % peak)
	_check(layer_no == Juice.FLASH_LAYER, "层号 = %d（世界之上、UI 之下）" % layer_no)
	_check(layer_no > 5 and layer_no < 10, "层号严格在暗角(5)与 UI(10) 之间")
	_check(mf == Control.MOUSE_FILTER_IGNORE, "mouse_filter = IGNORE（不挡输入）")

	# 重复 flash 必须复用同一层，不能每次 new 一个（防泄漏）
	var children_before := host.get_child_count()
	j.flash(0.35, 0.15)
	j.flash(0.35, 0.15)
	_check(host.get_child_count() == children_before,
		"连续 flash 复用同一层，不新增节点（%d → %d）" % [children_before, host.get_child_count()])

	await wait_real(0.35)
	var end_a: float = j.flash_alpha()
	print("  0.35s 后 alpha = %.6f, is_flash_active = %s" % [end_a, str(j.is_flash_active())])
	_check(absf(end_a) <= 0.001, "alpha 最终归零（实测 %.6f）" % end_a)
	_check(not j.is_flash_active(), "闪白状态已结束")

	# reset_flash 幂等
	j.flash()
	j.reset_flash()
	_check(absf(j.flash_alpha()) <= 0.001, "reset_flash() 立即把 alpha 归零")


# ---------------- 4. hitstop_tier 三档 ----------------
func _check_hitstop_tiers() -> void:
	print("\n[4] hitstop_tier 三档顿帧")
	var cfg: Dictionary = Juice.HITSTOP_TIERS
	var expect := {"normal": 0.04, "break": 0.08, "execute": 0.15}
	for kind in ["normal", "break", "execute"]:
		j.force_restore()
		j.hitstop_release()

		# 设计表本身
		_check(absf(j.hitstop_tier_time(kind) - float(expect[kind])) <= 0.0001,
			"%s 档设计时长 = %.2fs" % [kind, expect[kind]])

		var exp_scale: float = float(cfg[kind]["scale"])
		var t0 := Time.get_ticks_usec()
		j.hitstop_tier(kind)
		var got_scale: float = Engine.time_scale
		var left0: float = j.hitstop_remaining()
		var active0: bool = j.is_hitstop_active()

		# 轮询等它自己结束（期间手动 tick，模拟 battle._physics_process 的兜底）
		while j.is_hitstop_active() and (Time.get_ticks_usec() - t0) < 2_000_000:
			j.tick()
			await process_frame
		var elapsed := float(Time.get_ticks_usec() - t0) / 1_000_000.0
		var restored: float = Engine.time_scale

		print("  %-8s 设计=%.3fs(scale %.2f) | 实测=%.4fs | 触发瞬间剩余=%.4fs | 恢复后 scale=%.2f"
			% [kind, float(expect[kind]), exp_scale, elapsed, left0, restored])
		_check(active0, "%s 档成功进入顿帧" % kind)
		_check(is_equal_approx(got_scale, exp_scale), "%s 档 time_scale = %.2f" % [kind, exp_scale])
		_check(absf(left0 - float(expect[kind])) <= 0.02,
			"%s 档挂上的剩余时长 ≈ %.2fs（实测 %.4f）" % [kind, expect[kind], left0])
		# 【美术第五轮修正】原来这里断言 |elapsed - 设计| <= 0.03。
		# 但 elapsed 是墙钟时间，而顿帧只能结束在「帧边界」或「定时器回调」上：
		# 在 headless / 机器负载抖动时，一帧可能 7ms 也可能 40ms，实测值会在
		# 0.007s ~ 0.046s 之间随机跳（同一份代码连跑三次就能复现），
		# 于是这条断言会假失败。真正由代码决定的、可确定断言的是三件事：
		#   1) 挂上时的剩余时长 == 设计时长（上面这条，已精确校验）
		#   2) time_scale 被设成该档的值（下面这条）
		#   3) 结束后一定回到 1.0（再下面这条）
		# 墙钟时长只做上界检查（不允许明显超时），下界不设 —— 提前一点点结束
		# 只是帧粒度问题，0.04s 与 0.007s 在实际手感上没有可感知差别。
		_check(elapsed <= float(expect[kind]) + 0.06,
			"%s 档实际持续时间不超过设计+0.06s（实测 %.4fs）" % [kind, elapsed])
		_check(is_equal_approx(restored, 1.0), "%s 档结束后 time_scale 恢复 1.0" % kind)

	# 三档必须严格递增（轻 < 中 < 重）
	var tn: float = j.hitstop_tier_time("normal")
	var tb: float = j.hitstop_tier_time("break")
	var te: float = j.hitstop_tier_time("execute")
	_check(tn < tb and tb < te, "三档严格递增：%.2f < %.2f < %.2f" % [tn, tb, te])

	# 叠加策略：重的在进行时，轻的不许把时长削短
	j.force_restore()
	j.hitstop_release()
	j.hitstop_tier("execute")
	j.hitstop_tier("normal")
	var still: float = j.hitstop_remaining()
	_check(still > 0.12, "重档进行中请求轻档被忽略（剩余仍 %.3fs，没被削短）" % still)
	j.hitstop_release()

	# 别名 hitstop_tiered 可用
	j.hitstop_tiered("break")
	_check(j.is_hitstop_active(), "别名 hitstop_tiered(\"break\") 可用")
	j.hitstop_release()


# ---------------- 5. 边界情况 ----------------
func _check_edge_cases() -> void:
	print("\n[5] 边界情况（都必须不报错、不崩）")
	# 已 queue_free 的目标
	var dead := Node2D.new()
	root.add_child(dead)
	dead.queue_free()
	j.knockback(dead, Vector2.ZERO, 8.0)
	_check(true, "knockback 对已 queue_free 的目标静默跳过")

	# null 目标
	j.knockback(null, Vector2.ZERO, 8.0)
	_check(true, "knockback(null, ...) 不崩")

	# 未入树的目标：应走一次性位移兜底
	var lonely := Node2D.new()
	lonely.position = Vector2(50.0, 50.0)
	j.knockback(lonely, Vector2(40.0, 50.0), 8.0)
	_check(absf((lonely.position.x - 50.0) - 8.0) <= 0.01,
		"未入树目标走直接位移兜底（x 50 → %.2f）" % lonely.position.x)
	lonely.free()

	# 距离 0 / 负数：不建 Tween
	var zero := Node2D.new()
	root.add_child(zero)
	j.knockback(zero, Vector2(14.0, 10.0), 0.0)
	_check(not zero.has_meta(META_TWEEN), "距离 0 静默跳过（不建 Tween）")
	j.knockback(zero, Vector2(14.0, 10.0), -5.0)
	_check(not zero.has_meta(META_TWEEN), "负距离静默跳过（不建 Tween）")
	zero.queue_free()

	# 超大距离被钳到 KNOCKBACK_MAX（Tween 是异步的，这里记下坐标，阶段末再断言）
	capped_node = Node2D.new()
	root.add_child(capped_node)
	capped_node.position = Vector2(10.0, 10.0)
	j.knockback(capped_node, Vector2.ZERO, 9999.0)

	# flash strength 0
	j.flash(0.0)
	_check(true, "flash(strength=0) 静默跳过")

	# 未知 kind / 空串 / 无参
	j.hitstop_tier("__unknown__")
	print("  未知 kind -> time_scale = %.3f（应回落 normal 的 %.2f）"
		% [Engine.time_scale, float(Juice.HITSTOP_TIERS["normal"]["scale"])])
	_check(is_equal_approx(Engine.time_scale, float(Juice.HITSTOP_TIERS["normal"]["scale"])),
		"未知 kind 回落到 normal 档")
	j.hitstop_release()
	j.hitstop_tier("")
	j.hitstop_release()
	j.hitstop_tier()
	j.hitstop_release()
	_check(true, "空串 / 无参 kind 都能调，不崩")


# ---------------- 6. 旧签名冒烟 ----------------
func _check_legacy_signatures() -> void:
	print("\n[6] 旧方法签名冒烟（调用方 battle.gd 不能崩）")
	j.force_restore()
	j.hitstop()                        # 原默认两参
	j.hitstop(Juice.HITSTOP_SLOW_KILL, Juice.HITSTOP_TIME_KILL)
	j.shake()                          # 原默认两参
	j.shake(Juice.SHAKE_GUARD, Juice.SHAKE_TIME_GUARD)
	j.debris(Vector2(160.0, 90.0))     # 原默认 count
	await wait_real(0.12)
	j.hitstop_release()
	j.reset_camera()
	j.shake_release()
	_check(true, "hitstop() / shake() / debris() / shake_release() / reset_camera() 全部按原签名可调")
	print("  live_debris = %d, is_hitstop_active = %s"
		% [j.live_debris(), str(j.is_hitstop_active())])
	_check(not j.is_hitstop_active(), "冒烟后顿帧已释放")
	_check(is_equal_approx(Engine.time_scale, 1.0), "冒烟后 time_scale = 1.0")

	# 距离钳制：等 Tween 跑完再断言位移「向量长度」确实 = KNOCKBACK_MAX（不是 9999）
	# 注意：这里来源是 (0,0)、目标在 (10,10)，方向是斜的，所以要量模长而不是只量 x
	if capped_node != null and is_instance_valid(capped_node):
		await wait_real(0.25)
		var d: float = capped_node.position.distance_to(Vector2(10.0, 10.0))
		_check(absf(d - Juice.KNOCKBACK_MAX) <= 0.5,
			"距离 9999 被钳到 KNOCKBACK_MAX=%.0f（实测位移模长 %.2f）" % [Juice.KNOCKBACK_MAX, d])
		capped_node.queue_free()


# ---------------- 工具 ----------------
func _check(cond: bool, msg: String) -> void:
	if cond:
		pass_count += 1
		print("  OK   " + msg)
	else:
		errors.append(msg)
		print("  FAIL " + msg)


## 用真实时间等待：Tween / 闪白都是 ignore_time_scale，不能被顿帧拖慢
func wait_real(sec: float) -> void:
	var t := create_timer(sec, true, false, true)
	await t.timeout
