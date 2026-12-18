## 第九轮验证：职业视觉区分 / 章节视觉变化 / 有代价的失败
##
## 这一轮补的是设计书里**写了要求但代码里完全没有**的三条：
##   §4.3.1 职业视觉区分 —— 四个职业在画面上长得一模一样
##   §4.3.2 章节视觉变化 —— 据点永远同一张图，打三章回来毫无变化
##   §3.5   有代价的失败 —— 死了只有"重新上路"一条路，等于纯惩罚
##
## 要验的是"玩家真的能感知到"，不是"代码里有个函数"：
##   1. 四套职业帧表都存在且内容不同（不是复制粘贴同一张图）
##   2. 帧表路径解析在没选职业/职业非法时能安全退回通用外观
##   3. 章节随通关地点数推进，且各章视觉参数确实不同
##   4. 章节变化文案与实际绘制的物件数量一致（不能"提示说石碑、画的是帐篷"）
##   5. 死亡面板有两条路，且两条路后果不同
extends SceneTree

var _errors: Array[String] = []
var _pass: Array[String] = []

func _initialize() -> void:
	_check_profession_visual()
	_check_chapter_state()
	_check_costly_failure()
	await _check_death_panel()
	_report()

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass.append(msg)
	else:
		_errors.append(msg + (("（" + detail + "）") if detail != "" else ""))

# ==================================================================
# 1. 职业视觉区分（§4.3.1）
# ==================================================================
func _check_profession_visual() -> void:
	print("=== 职业视觉区分 ===")
	var PV := load("res://scripts/profession_visual.gd")
	if PV == null:
		_errors.append("profession_visual.gd 加载失败")
		return

	var ids := ["nightwatch", "scavenger", "medic", "chronicler"]
	var paths: Array = []
	for pid in ids:
		var p: String = PV.frames_path(pid)
		_check(p != "", "%s 有帧表路径" % pid)
		_check(ResourceLoader.exists(p), "%s 的帧表文件存在" % pid, p)
		paths.append(p)

	# 四套帧表必须是**不同**的文件（不能四个职业共用一个）
	var uniq := {}
	for p in paths:
		uniq[p] = true
	_check(uniq.size() == 4, "四个职业各有独立帧表（实际 %d 套）" % uniq.size())

	# 帧表内容必须真的不同：比较 idle 首帧的图像数据。
	# 只比文件路径不够 —— 生成器参数写错时会产生"路径不同但画面一样"的图。
	var sigs: Array = []
	for pid in ids:
		var sig := _sprite_signature(str(PV.frames_path(pid)))
		_check(sig != "", "%s 帧表能取出 idle 首帧" % pid)
		sigs.append(sig)
	var sig_uniq := {}
	for s in sigs:
		sig_uniq[s] = true
	_check(sig_uniq.size() == 4,
		"四个职业的 idle 首帧画面各不相同（实际 %d 种，说明剪影/配色真的改了）" % sig_uniq.size())

	# 兜底：没选职业 / 职业 id 非法时不能返回空（否则角色隐形）
	var fb: String = PV.frames_path("")
	_check(fb != "" and ResourceLoader.exists(fb), "没选职业时退回通用外观")
	_check(ResourceLoader.exists(PV.frames_path("nonexistent_profession")),
		"职业 id 非法时也能退回通用外观（不会让角色隐形）")

	# 职业标志色必须四色互异（UI 高亮用）
	var cols := {}
	for pid in ids:
		cols[str(PV.accent_color(pid))] = true
	_check(cols.size() == 4, "四个职业标志色互不相同")

## 取帧表里 idle 首帧的像素签名（用图像数据的哈希）
func _sprite_signature(frames_path: String) -> String:
	if not ResourceLoader.exists(frames_path):
		return ""
	var sf := load(frames_path) as SpriteFrames
	if sf == null or not sf.has_animation("idle"):
		return ""
	var tex := sf.get_frame_texture("idle", 0)
	if tex == null:
		return ""
	var img := tex.get_image()
	if img == null:
		return ""
	return str(hash(img.get_data()))

# ==================================================================
# 2. 章节视觉变化（§4.3.2）
# ==================================================================
func _check_chapter_state() -> void:
	print("\n=== 章节视觉变化 ===")
	var CS := load("res://scripts/chapter_state.gd")
	if CS == null:
		_errors.append("chapter_state.gd 加载失败")
		return

	# 章节按通关地点数推进（每 2 个地点 = 1 章）
	_check(int(CS.chapter_of([])) == 1, "零进度是第一章")
	_check(int(CS.chapter_of(["a"])) == 1, "通 1 个地点还是第一章")
	_check(int(CS.chapter_of(["a", "b"])) == 2, "通 2 个地点进第二章")
	_check(int(CS.chapter_of(["a", "b", "c", "d"])) == 3, "通 4 个地点进第三章")
	_check(int(CS.chapter_of(["a", "b", "c", "d", "e", "f"])) == 4, "通 6 个地点进第四章")
	# 不能超过上限（设计书 §1.8 规模红线：只有 4 章）
	var many: Array = []
	for i in 40:
		many.append("x%d" % i)
	_check(int(CS.chapter_of(many)) == 4, "章节有上限，不会无限增长")

	# 各章视觉参数必须不同（否则"变了"是假的）
	var looks := {}
	for ch in [1, 2, 3, 4]:
		var look: Dictionary = CS.look_of(ch)
		looks[str(look.get("tint")) + "/" + str(look.get("night_amount"))] = true
		_check(CS.chapter_name(ch) != "", "第 %d 章有名字" % ch)
	_check(looks.size() == 4, "四章视觉参数互不相同（色调/夜色真的在变）")

	# 变化物件必须逐章累积，不能每章重画一遍
	var m2: Array = CS.all_marks(2)
	var m3: Array = CS.all_marks(3)
	var m4: Array = CS.all_marks(4)
	_check(m2.size() < m3.size(), "第三章的变化物件比第二章多（累积而非替换）")
	_check(m3.size() < m4.size(), "第四章的变化物件比第三章多")
	for m in m2:
		_check(m in m3, "第二章的「%s」到第三章还在（旧物不会凭空消失）" % str(m))

	# 新章提示只报"新增"的那几条
	var nm3: Array = CS.new_marks(3)
	_check(nm3.size() == m3.size() - m2.size(), "第三章只提示新增的 %d 项" % nm3.size())
	_check(CS.new_marks(1).is_empty(), "第一章没有「变化」（本来就是最初的样子）")

	# 到下一章还差几个地点（让章节不是黑箱）
	_check(int(CS.to_next_chapter([])) == 2, "零进度时离第二章还差 2 个地点")
	_check(int(CS.to_next_chapter(["a", "b"])) == 2, "第二章时离第三章还差 2 个地点")
	_check(int(CS.to_next_chapter(many)) == 0, "满章后不再有「还差」")

# ==================================================================
# 3. 有代价的失败（§3.5）
# ==================================================================
func _check_costly_failure() -> void:
	print("\n=== 有代价的失败 ===")
	var gs := root.get_node_or_null("GameState")
	if gs == null:
		_errors.append("GameState 不存在")
		return
	_check(gs.has_method("record_retreat"), "GameState 有撤退记录接口")
	_check(gs.has_method("retreat_count"), "GameState 能查撤退次数")

	var orig_honor := int(gs.get("honor"))
	var arr = gs.get("retreats")
	var orig_retreats: Array = (arr as Array).duplicate()

	# 撤退要记一笔，并且荣誉微降（设计书 §2.3.1「直接不管 ↓↓」的轻量版）
	gs.set("honor", 0)
	(arr as Array).clear()
	gs.call("record_retreat", "mountain")
	_check(int(gs.call("retreat_count", "mountain")) == 1, "撤退记录了地点")
	_check(int(gs.call("retreat_count", "")) == 1, "总数统计正确")
	_check(int(gs.get("honor")) < 0, "撤退让荣誉微降（有代价，不是白跑）")
	gs.call("record_retreat", "mountain")
	_check(int(gs.call("retreat_count", "mountain")) == 2, "同一地点撤退两次计数累加")
	# 空 id 不该被记（防止脏数据）
	gs.call("record_retreat", "")
	_check(int(gs.call("retreat_count", "")) == 2, "空地点 id 不会污染记录")

	# 存档覆盖：检查 save_game 的序列化里确实带上了 retreats 字段。
	# 不调 save_game() —— 它会真的写用户存档，测试不该有这种副作用。
	var src := ""
	var fa := FileAccess.open("res://scripts/game_state.gd", FileAccess.READ)
	if fa != null:
		src = fa.get_as_text()
		fa.close()
	_check(src.contains("\"retreats\": retreats"), "save_game 把撤退记录写进存档")
	_check(src.contains("d.get(\"retreats\""), "load_game 会读回撤退记录（旧存档缺该键时保持空）")

	# 恢复现场
	gs.set("honor", orig_honor)
	(arr as Array).clear()
	for r in orig_retreats:
		(arr as Array).append(r)

# ==================================================================
# 4. 死亡面板两条路
# ==================================================================
func _check_death_panel() -> void:
	print("\n=== 死亡面板两条路 ===")
	var path := "res://scenes/death_panel.tscn"
	if not ResourceLoader.exists(path):
		_errors.append("death_panel.tscn 不存在")
		return
	var ps := load(path) as PackedScene
	if ps == null:
		_errors.append("death_panel.tscn 加载失败")
		return
	var dp := ps.instantiate()
	root.add_child(dp)
	await process_frame
	_check(dp.has_signal("restart_requested"), "有「原地重试」信号")
	_check(dp.has_signal("retreat_requested"), "有「撤退」信号")

	dp.call("show_result", "山道", 5, 1)
	await process_frame
	_check(bool(dp.call("is_showing")), "面板能显示")
	# 提示必须把两条路都写出来，否则玩家不知道能选
	var hint_text := _find_text_containing(dp, "重试")
	_check(hint_text != "", "提示里有「重试」", hint_text)
	var retreat_text := _find_text_containing(dp, "撤退")
	_check(retreat_text != "", "提示里有「撤退」", retreat_text)
	# 两条路都要写明代价
	_check(_find_text_containing(dp, "不损") != "" or _find_text_containing(dp, "养成") != "",
		"重试标注了「不损养成」（设计书：不惩罚养成进度）")
	_check(_find_text_containing(dp, "世界") != "", "撤退标注了「世界会变」（设计书：世界状态改变）")

	dp.queue_free()
	await process_frame

func _find_text_containing(n: Node, needle: String) -> String:
	if n is Label and (n as Label).text.contains(needle):
		return (n as Label).text
	for c in n.get_children():
		var r := _find_text_containing(c, needle)
		if r != "":
			return r
	return ""

func _report() -> void:
	print("")
	print("通过 %d 项" % _pass.size())
	for p in _pass:
		print("  OK  ", p)
	if _errors.is_empty():
		print("=== 第九轮验证全部通过 ===")
		quit(0)
	else:
		for e in _errors:
			print("  X  ", e)
		print("=== 有 %d 项失败 ===" % _errors.size())
		quit(1)
