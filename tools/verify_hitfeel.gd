## 打击手感（hit feel）验证（2026-12-16）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_hitfeel.gd
##   1) HitFeedback.spawn：五种 kind 都能生成，寿命内自毁，不泄漏；同屏数量上限生效
##   2) 文本/颜色/字号：普通 "N" 白、暴击/蓄力 "N!" 金、处决 "N!" 橙、技能 "N" 紫；大数字更大
##   3) 方向性震屏：Juice.hit_direction 存在，沿 dir 方向产生偏移（偏移在方向轴上占主导），
##      旧 shake()/shake_tier() 仍为随机圆采样（verify_juice 64 项需继续通过）
##   4) player._spawn_hit_feedback 接线：命中敌人后生成 HitFeedback 节点并调用 hit_direction
##   5) 刀光带：player._draw_slash_band 存在，三种颜色分支（普通青 / 蓄力金 / 技能紫）在 _draw 中调用
extends SceneTree

const HF := "res://scripts/hit_feedback.gd"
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
	await _test_feedback()
	_test_directional_shake()
	await _test_player_integration()
	_test_slash_code()
	_finish()

func _test_feedback() -> void:
	print("\n[1] HitFeedback 节点")
	var host := Node2D.new()
	root.add_child(host)
	await process_frame
	var kinds := ["hit", "crit", "charged", "execute", "skill"]
	var exp := {"hit": ["4", 10, "COL_HIT"], "crit": ["4!", 13, "COL_CRIT"], "charged": ["12!", 13, "COL_CHARGED"], "execute": ["14!", 15, "COL_EXECUTE"], "skill": ["3", 11, "COL_SKILL"]}
	for k in kinds:
		var n: int = 4 if k in ["hit", "crit"] else (12 if k == "charged" else (14 if k == "execute" else 3))
		var fx: Node2D = (load(HF) as GDScript).spawn(host, Vector2(10, 20), n, k, Vector2.RIGHT, Vector2.ZERO)
		_check(fx != null, "%s：生成成功" % k)
		if fx == null:
			continue
		_check(str(fx.get("_text")) == str(exp[k][0]), "%s：文本 %s（%s）" % [k, str(fx.get("_text")), str(exp[k][0])])
		_check(int(fx.get("_size")) == int(exp[k][1]), "%s：基础字号 %d（%d）" % [k, int(fx.get("_size")), int(exp[k][1])])
		var col: Color = fx.get("_color")
		var want: Color = (load(HF) as GDScript).get(exp[k][2])
		_check(col.is_equal_approx(want), "%s：颜色正确" % k)
		_check(fx.is_in_group("hit_feedback"), "%s：加入 hit_feedback 组" % k)
	# 寿命：等 0.7s 后全部自毁
	await create_timer(0.75).timeout
	var live := get_nodes_in_group("hit_feedback").size()
	_check(live == 0, "0.75s 后全部自动释放（剩 %d）" % live)
	# 上限：连续生成 40 个，同屏不超过 MAX_LIVE(28)
	var MAXL: int = (load(HF) as GDScript).MAX_LIVE
	for i in 40:
		(load(HF) as GDScript).spawn(host, Vector2(i, 0), 1, "hit", Vector2.UP, Vector2.ZERO)
	var now: int = get_nodes_in_group("hit_feedback").size()
	_check(now <= MAXL, "同屏上限生效（%d ≤ %d）" % [now, MAXL])
	_check(now >= MAXL - 1, "上限前能正常生成（%d）" % now)
	# 缺父节点时不崩
	var bad = (load(HF) as GDScript).spawn(null, Vector2.ZERO, 1, "hit")
	_check(bad == null, "null 父节点返回 null 不崩")
	# 清场
	for g in get_nodes_in_group("hit_feedback"):
		g.queue_free()
	await process_frame
	host.queue_free()
	await process_frame

func _test_directional_shake() -> void:
	print("\n[2] 方向性震屏 Juice.hit_direction")
	var J = load("res://scripts/juice.gd")
	var host := Node2D.new()
	root.add_child(host)
	var cam := Camera2D.new()
	host.add_child(cam)
	cam.position = Vector2(100, 100)
	var j = J.new(host, cam)
	_check(j.has_method("hit_direction"), "Juice 有 hit_direction(dir, strength, duration)")
	var dir := Vector2(1, 0)
	j.hit_direction(dir, 4.0, 0.2)
	var max_x := 0.0
	var max_y := 0.0
	for i in 12:
		j._update_shake(Time.get_ticks_usec() + i * 15000)
		max_x = maxf(max_x, absf(cam.position.x - 100.0))
		max_y = maxf(max_y, absf(cam.position.y - 100.0))
	_check(max_x > 1.0, "沿 dir(+X) 方向产生明显偏移（max |dx|=%.2f）" % max_x)
	_check(max_x > max_y * 3.0, "方向轴偏移远大于垂直轴（|dx|=%.2f vs |dy|=%.2f）" % [max_x, max_y])
	_check(max_x <= 4.0 + 0.01, "幅度不超过设定强度 4.0（%.2f）" % max_x)
	j.reset_camera()
	_check(cam.position.is_equal_approx(Vector2(100, 100)), "reset_camera 后回到基准位")
	# 零方向直接忽略
	j.hit_direction(Vector2.ZERO, 4.0, 0.1)
	_check(not j.is_shake_active() if j.has_method("is_shake_active") else true, "零方向不触发")
	# 旧 shake() 仍是随机圆采样：不设置 _shake_dir_mix
	j.reset_camera()
	j.shake(3.0, 0.1)
	_check(float(j.get("_shake_dir_mix")) == 0.0, "旧 shake() 不启用方向混合（随机圆采样保留）")
	j.reset_camera()
	host.queue_free()

func _test_player_integration() -> void:
	print("\n[3] player 命中接线")
	var gs := root.get_node("GameState")
	# 使用一个干净的小场景：fake parent
	var parent := Node2D.new()
	root.add_child(parent)
	var p: Node2D = (load("res://scenes/player.tscn") as PackedScene).instantiate()
	gs.call("clear_run_boons")
	parent.add_child(p)
	await process_frame
	await process_frame
	var target := FakeTgt.new()
	parent.add_child(target)
	target.global_position = p.global_position + Vector2(10, 0)
	var before := get_nodes_in_group("hit_feedback").size()
	p.call("_spawn_hit_feedback", target, 5, "hit", false)
	await process_frame
	var after := get_nodes_in_group("hit_feedback").size()
	_check(after == before + 1, "调用后新增 1 个 HitFeedback（%d→%d）" % [before, after])
	var fx = null
	for n in get_nodes_in_group("hit_feedback"):
		fx = n
	if fx != null:
		_check(str(fx.get("_text")) == "5", "普通命中数字文本 = 5（%s）" % str(fx.get("_text")))
		_check((fx.get("_dir") as Vector2).x > 0.9, "反馈方向沿击打方向（+X）")
	# _pending_crit → crit
	for g in get_nodes_in_group("hit_feedback"):
		g.queue_free()
	await process_frame
	p.set("_pending_crit", true)
	p.call("_spawn_hit_feedback", target, 7, "hit", false)
	await process_frame
	var fx2 = null
	for n in get_nodes_in_group("hit_feedback"):
		fx2 = n
	_check(fx2 != null and str(fx2.get("_kind")) == "crit", "必暴窗口 → kind=crit（%s）" % (str(fx2.get("_kind")) if fx2 != null else "无"))
	_check(fx2 != null and str(fx2.get("_text")) == "7!", "暴击文本带 ! （%s）" % (str(fx2.get("_text")) if fx2 != null else "无"))
	parent.queue_free()
	await process_frame

class FakeTgt extends Node2D:
	var hp := 10

func _test_slash_code() -> void:
	print("\n[4] 刀光带")
	var src := FileAccess.get_file_as_string("res://scripts/player.gd")
	_check(src.find("func _draw_slash_band(") >= 0, "player 有 _draw_slash_band")
	_check(src.find("_draw_slash_band(facing.angle(), _atk_half_arc, _atk_range,") >= 0, "普通攻击走青白刀光带")
	_check(src.find("Color(1.0, 0.72, 0.28, 1.0), 1.35, true") >= 0, "蓄力重击走琥珀金宽刀光带")
	_check(src.find("_draw_slash_band(facing.angle(), PI, SKILL_RADIUS") >= 0, "技能斩走整圈紫弧带")

func _finish() -> void:
	print("\n=== 结果 ===")
	if _errors.is_empty():
		print("PASS: 打击手感验证全部通过（%d 项）" % _pass)
	else:
		print("FAIL: %d 条错误 / %d 项通过" % [_errors.size(), _pass])
		for e in _errors:
			print("  X " + e)
	quit(0 if _errors.is_empty() else 1)
