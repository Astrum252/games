## 存档安全验证（save_manager.gd 的验收脚本）
## 用法：Godot --headless --path D:\works\games --script res://tools/verify_save.gd
##
## 重点：**真的把主文件写坏**再读，不看 happy path 脸色。
##   · 截断成半截 JSON（模拟写到一半断电 / 磁盘满）
##   · 写成一串纯垃圾字节
##   · 不存在的文件
## 全部用独立存档位 "vtest"，不碰真实存档；跑完自动清理。
## 额外断言：真实旧版 user://save.json 在整轮测试中逐字节未变（本模块绝不改写它）。
extends SceneTree

const SaveManager := preload("res://scripts/save_manager.gd")

## 测试存档位：每进程唯一，避免与并发的其它验证/Play 会话互相覆盖同一个文件。
## （曾经用固定的 "vtest"，被并行跑的另一个 Godot 实例删掉过文件 → 假失败。）
var SLOT := "vtest"
const LEGACY := "user://save.json"

var _pass := 0
var _fail := 0
var _warns: Array[String] = []


func _initialize() -> void:
	# 每进程唯一的存档位（时间戳 + 随机数），避免并行实例互相踩文件
	SLOT = "vtest_%d_%d" % [Time.get_ticks_msec(), randi() % 100000]

	print("=".repeat(68))
	print("存档安全验证  save_manager.gd")
	print("Godot %s" % Engine.get_version_info().get("string", "?"))
	print("user:// = %s" % ProjectSettings.globalize_path("user://"))
	print("测试存档位 = " + SLOT)
	print("=".repeat(68))

	# 清理历史崩溃残留的 vtest_* 存档位（只删本脚本自己造的前缀，不碰任何真实存档）
	var stale := _cleanup_stale_slots()
	if stale > 0:
		print("已清理历史残留的测试存档位 %d 个" % stale)

	var legacy_before: String = _fingerprint(LEGACY)

	# 干净起跑，避免上一轮的残留影响判断
	_wipe()

	var sm = SaveManager.new()

	print("\n【0】基础接口自检")
	var need := ["save_safe", "load_safe", "list_slots", "validate", "migrate",
		"repair", "delete_slot", "source_of_last_load"]
	var missing: Array[String] = []
	for m in need:
		if not sm.has_method(m):
			missing.append(m)
	check("接口齐全: " + ", ".join(need), missing.is_empty(), "缺少 " + ", ".join(missing))

	# ==============================================================
	# 【1】正常保存 → 读回，数据一致
	# ==============================================================
	print("\n【1】正常保存 → 读回，数据一致")
	var d1 := _mk_data(1, 10, ["suburb"])
	var ok1: bool = sm.save_safe(d1, SLOT)
	check("save_safe 返回 true", ok1, sm.last_error())

	var back1: Dictionary = sm.load_safe(SLOT)
	check("读回非空", not back1.is_empty(), "load_safe 返回空字典")
	check("version 读回正确", int(back1.get("version", -1)) == 2,
		"实际 %s" % str(back1.get("version")))
	check("deaths 读回正确 (期望 1)", int(back1.get("deaths", -1)) == 1,
		"实际 %s" % str(back1.get("deaths")))
	check("materials 读回正确 (期望 10)", int(back1.get("materials", -1)) == 10,
		"实际 %s" % str(back1.get("materials")))
	check("unlocked_areas 读回正确", _jeq(back1.get("unlocked_areas", []), ["suburb"]),
		"实际 %s" % str(back1.get("unlocked_areas")))
	check("corpses 读回正确（嵌套数组）",
		_jeq(back1.get("corpses", []), [{"area_id": "suburb", "run_index": 1}]),
		"实际 %s" % str(back1.get("corpses")))
	check("inventory 读回正确（嵌套对象）",
		_jeq(back1.get("inventory", {}).get("materials", {}), {"wood": 3}),
		"实际 %s" % str(back1.get("inventory", {}).get("materials")))
	check("数据来源标记为 main", sm.source_of_last_load() == "main",
		"实际 " + sm.source_of_last_load())
	check("写入后不残留 .tmp", not FileAccess.file_exists(_p("tmp")),
		"残留 " + _p("tmp"))
	check("磁盘上的主文件是合法 JSON", _raw_json_ok(_p("main")), "解析失败")
	check("两次 load 结果完全一致（确定性）", str(sm.load_safe(SLOT)) == str(back1),
		"两次读回不一致")

	# ==============================================================
	# 【2】连续保存 5 次 → 三份文件都在，内容正确
	# ==============================================================
	print("\n【2】连续保存 5 次 → .json / .bak.json / .bak2.json 三份齐全且内容正确")
	var save_fails: Array[String] = []
	for i in range(1, 6):
		var d := _mk_data(i, i * 11, ["suburb", "oldtown"])
		var ok: bool = sm.save_safe(d, SLOT)
		if not ok:
			save_fails.append("第 %d 次：%s" % [i, sm.last_error()])
	check("5 次保存全部返回 true（无失败）", save_fails.is_empty(),
		", ".join(save_fails))

	var has_main := FileAccess.file_exists(_p("main"))
	var has_bak := FileAccess.file_exists(_p("bak"))
	var has_bak2 := FileAccess.file_exists(_p("bak2"))
	check("主文件存在  " + _p("main"), has_main, "缺失")
	check("备份1存在   " + _p("bak"), has_bak, "缺失")
	check("备份2存在   " + _p("bak2"), has_bak2, "缺失")
	check("三份文件大小都 > 0", _size(_p("main")) > 0 and _size(_p("bak")) > 0
		and _size(_p("bak2")) > 0,
		"main=%d bak=%d bak2=%d" % [_size(_p("main")), _size(_p("bak")), _size(_p("bak2"))])

	# 第 5 次保存后：main = 第5次, bak = 第4次, bak2 = 第3次
	var m_main := _read_raw(_p("main"))
	var m_bak := _read_raw(_p("bak"))
	var m_bak2 := _read_raw(_p("bak2"))
	check("主文件是第 5 次的数据 (deaths=5)", int(m_main.get("deaths", -1)) == 5,
		"实际 %s" % str(m_main.get("deaths")))
	check("bak 是第 4 次的数据 (deaths=4)", int(m_bak.get("deaths", -1)) == 4,
		"实际 %s" % str(m_bak.get("deaths")))
	check("bak2 是第 3 次的数据 (deaths=3)", int(m_bak2.get("deaths", -1)) == 3,
		"实际 %s" % str(m_bak2.get("deaths")))
	check("轮转链方向正确（main 最新 > bak > bak2）",
		int(m_main.get("deaths", 0)) > int(m_bak.get("deaths", 0))
			and int(m_bak.get("deaths", 0)) > int(m_bak2.get("deaths", 0)),
		"main=%s bak=%s bak2=%s" % [m_main.get("deaths"), m_bak.get("deaths"), m_bak2.get("deaths")])
	check("每份都带 version=2 字段",
		int(m_main.get("version", 0)) == 2 and int(m_bak.get("version", 0)) == 2
			and int(m_bak2.get("version", 0)) == 2, "有文件缺 version")

	# ==============================================================
	# 【3】★ 故意写坏主文件 → 自动从 .bak.json 恢复
	# ==============================================================
	print("\n【3】★ 故意写坏主文件（截断半截 JSON）→ 自动从 bak 恢复")
	var good_main_before := int(m_main.get("deaths", -1))
	_corrupt_truncate(_p("main"))
	print("    主文件已被截断为 %d 字节：" % _size(_p("main")))
	print("    ---- 损坏文件末尾 40 字节 ----")
	print("    " + _read_text(_p("main")).substr(maxi(0, _read_text(_p("main")).length() - 40)))
	print("    ------------------------------")
	check("主文件确实已损坏（无法解析）", not _raw_json_ok(_p("main")), "主文件仍可解析，测试无效")

	var rec3: Dictionary = sm.load_safe(SLOT)
	check("load_safe 没崩，返回非空", not rec3.is_empty(), "返回空字典")
	check("从备份恢复了数据（来源 = bak）", sm.source_of_last_load() == "bak",
		"实际来源 " + sm.source_of_last_load())
	check("恢复出的 deaths 是上一版 (=%d)" % (good_main_before - 1),
		int(rec3.get("deaths", -99)) == good_main_before - 1,
		"实际 %s" % str(rec3.get("deaths")))
	check("恢复后数据通过 validate", bool(sm.validate(rec3)["ok"]),
		", ".join(sm.validate(rec3)["errors"]))
	check("有 push_warning 级错误日志", not sm.errors().is_empty(), "错误列表为空")
	print("    恢复日志: " + (sm.last_error() if not sm.errors().is_empty() else "(无)"))

	# 备份恢复后主动修复主文件
	var ok_repair: bool = sm.repair(SLOT)
	check("repair() 能重建主文件", ok_repair, sm.last_error())
	check("修复后主文件重新可解析", _raw_json_ok(_p("main")), "仍不可解析")
	check("修复后主文件内容 == 恢复出来的数据",
		int(_read_raw(_p("main")).get("deaths", -1)) == int(rec3.get("deaths", -2)),
		"main=%s 期望=%s" % [_read_raw(_p("main")).get("deaths"), rec3.get("deaths")])
	check("坏掉的主文件被隔离成 .corrupt.json", FileAccess.file_exists(_p("corrupt")),
		"未找到 " + _p("corrupt"))

	# ---- 3b：另一种损坏形态 —— 合法 JSON，但结构不合法（缺必需字段）----
	# 这种坏法 JSON.parse 是能过的，只有 validate 拦得住；验证恢复链也没漏掉这一类。
	print("\n【3b】主文件是合法 JSON 但缺必需字段 → 仍要回退到备份")
	_raw_write(_p("main"), '{"version": 2, "deaths": 999, "materials": 1}')
	check("主文件确实是合法 JSON（能解析）", _raw_json_ok(_p("main")), "竟然不可解析")
	check("主文件确实缺 inventory", not _read_raw(_p("main")).has("inventory"), "有 inventory")
	var rec3b: Dictionary = sm.load_safe(SLOT)
	check("结构损坏也触发回退（不是只认 JSON 语法错）",
		sm.source_of_last_load() == "bak", "实际来源 " + sm.source_of_last_load())
	check("没把缺字段的主文件当数据返回（deaths 不是 999）",
		int(rec3b.get("deaths", -1)) != 999,
		"返回了主文件里的脏数据 deaths=%s" % str(rec3b.get("deaths")))

	# ==============================================================
	# 【4】主 + bak 都坏 → 退到 bak2
	# ==============================================================
	print("\n【4】主文件 + bak 同时坏掉 → 退到 bak2")
	_corrupt_garbage(_p("main"))
	_corrupt_garbage(_p("bak"))
	check("主文件已坏（垃圾字节）", not _raw_json_ok(_p("main")), "仍可解析")
	check("bak 已坏（垃圾字节）", not _raw_json_ok(_p("bak")), "仍可解析")

	var rec4: Dictionary = sm.load_safe(SLOT)
	check("load_safe 没崩，返回非空", not rec4.is_empty(), "返回空字典")
	check("退到第二备份（来源 = bak2）", sm.source_of_last_load() == "bak2",
		"实际来源 " + sm.source_of_last_load())
	check("bak2 里的数据通过 validate", bool(sm.validate(rec4)["ok"]),
		", ".join(sm.validate(rec4)["errors"]))
	print("    恢复出的 deaths = %s（bak2 那一版）" % str(rec4.get("deaths")))

	# ==============================================================
	# 【5】三份全坏 → 返回空字典，不崩溃
	# ==============================================================
	print("\n【5】三份全部损坏 → 返回空字典且不崩溃")
	_corrupt_garbage(_p("main"))
	_corrupt_garbage(_p("bak"))
	_corrupt_garbage(_p("bak2"))
	check("三份均不可解析", not _raw_json_ok(_p("main")) and not _raw_json_ok(_p("bak"))
		and not _raw_json_ok(_p("bak2")), "仍有可解析的文件")

	var rec5: Dictionary = sm.load_safe(SLOT)
	check("返回空字典", rec5.is_empty(), "返回了 %d 个键" % rec5.size())
	check("来源标记为空（没读到任何一份）", sm.source_of_last_load() == "",
		"实际来源 " + sm.source_of_last_load())
	check("有错误日志记录（不是静默吞掉）", not sm.errors().is_empty(), "错误列表为空")
	print("    失败日志: " + (sm.last_error() if not sm.errors().is_empty() else "(无)"))
	var ok_after_bad: bool = sm.save_safe(_mk_data(9, 9, []), SLOT)
	check("全坏之后仍能正常保存（可自愈）", ok_after_bad, sm.last_error())
	check("全坏之后读回来是刚存的数据",
		int(sm.load_safe(SLOT).get("deaths", -1)) == 9,
		"实际 %s" % str(sm.load_safe(SLOT).get("deaths")))

	# ==============================================================
	# 【6】版本迁移 v1 → v2
	# ==============================================================
	print("\n【6】版本迁移：v1 数据 → migrate → version==2 且含 corpses")
	var v1 := {"version": 1, "inventory": {"items": []}, "materials": 7, "deaths": 3}
	check("迁移前没有 corpses 键", not v1.has("corpses"), "v1 竟已有 corpses")
	var mv: Dictionary = sm.migrate(v1)
	check("迁移后 version == 2", int(mv.get("version", -1)) == 2,
		"实际 %s" % str(mv.get("version")))
	check("迁移后含 corpses 且是数组", mv.has("corpses") and typeof(mv["corpses"]) == TYPE_ARRAY,
		"corpses = " + str(mv.get("corpses")))
	check("迁移保留原字段（materials=7 / deaths=3）",
		int(mv.get("materials", -1)) == 7 and int(mv.get("deaths", -1)) == 3,
		"materials=%s deaths=%s" % [mv.get("materials"), mv.get("deaths")])
	check("迁移后通过 validate", bool(sm.validate(mv)["ok"]),
		", ".join(sm.validate(mv)["errors"]))

	# 已经 v2 的数据迁移是幂等的
	var already := {"version": 2, "inventory": {}, "corpses": [{"a": 1}]}
	var mv2: Dictionary = sm.migrate(already.duplicate(true))
	check("v2 数据迁移幂等（corpses 不被清掉）", _jeq(mv2.get("corpses"), [{"a": 1}]),
		"实际 " + str(mv2.get("corpses")))

	# 写入侧拒绝降级：version 比程序新时不应写回
	var before_downgrade := _read_text(_p("main"))
	var ok_dg: bool = sm.save_safe({"version": 99, "inventory": {}}, SLOT)
	check("save_safe 拒绝 version=99 的降级写入", not bool(ok_dg), "竟然返回 true")
	check("拒绝降级后主文件未变", _read_text(_p("main")) == before_downgrade, "主文件被改动")

	# v1 存档真的能被读进来（写一份 v1 原始 JSON 到磁盘再 load）
	_raw_write(_p("main"), JSON.stringify(v1, "\t"))
	var rec6: Dictionary = sm.load_safe(SLOT)
	check("磁盘上的 v1 存档能被 load_safe 读入并迁移",
		int(rec6.get("version", -1)) == 2 and rec6.has("corpses"),
		"version=%s corpses=%s" % [rec6.get("version"), rec6.has("corpses")])

	# ==============================================================
	# 【7】validate 能识别缺字段
	# ==============================================================
	print("\n【7】validate 能识别缺字段 / 类型错误")
	var bad_no_ver := {"inventory": {}}
	var v7a: Dictionary = sm.validate(bad_no_ver)
	check("缺 version → ok=false", not bool(v7a["ok"]), "竟判定为合法")
	check("缺 version → errors 提到 version",
		" ".join(v7a["errors"]).contains("version"), str(v7a["errors"]))

	var bad_no_inv := {"version": 2}
	var v7b: Dictionary = sm.validate(bad_no_inv)
	check("缺 inventory → ok=false", not bool(v7b["ok"]), "竟判定为合法")
	check("缺 inventory → errors 提到 inventory",
		" ".join(v7b["errors"]).contains("inventory"), str(v7b["errors"]))
	check("两个都缺 → 报 2 条错误",
		sm.validate({})["errors"].size() >= 2,
		"实际 %d 条：%s" % [sm.validate({})["errors"].size(), sm.validate({})["errors"]])

	var v7c: Dictionary = sm.validate({"version": 2, "inventory": "不是对象"})
	check("inventory 类型错 → ok=false", not bool(v7c["ok"]), "竟判定为合法")
	var v7d: Dictionary = sm.validate({"version": 2, "inventory": {}})
	check("完整合法数据 → ok=true", bool(v7d["ok"]), str(v7d["errors"]))
	var v7e: Dictionary = sm.validate({"version": 99, "inventory": {}})
	check("version 高于当前版本 → ok=false（不静默降级）", not bool(v7e["ok"]),
		str(v7e["errors"]))

	# 拒绝写入坏数据：主文件必须原封不动
	var before_bad_save := _read_text(_p("main"))
	var ok_bad: bool = sm.save_safe({"version": 2}, SLOT)
	check("save_safe 拒绝无 inventory 的数据（返回 false）", not bool(ok_bad),
		"竟然返回 true")
	check("拒绝写入后主文件逐字节未变", _read_text(_p("main")) == before_bad_save,
		"主文件被改动了")
	check("拒绝写入后没有残留 .tmp", not FileAccess.file_exists(_p("tmp")),
		"残留 .tmp")

	# ==============================================================
	# 【8】原子性 / 崩溃残留 / 坏主文件不污染备份链
	# ==============================================================
	print("\n【8】原子写入的边界情况")
	_wipe()
	sm.save_safe(_mk_data(1, 1, []), SLOT)   # 只有主文件，无备份
	check("首次保存后没有 .bak（还没有历史）", not FileAccess.file_exists(_p("bak")),
		"意外生成了 .bak")

	# 模拟「上次写到一半崩溃」留下的垃圾 .tmp
	_raw_write(_p("tmp"), '{"version": 2, "invent')
	check("已伪造崩溃残留 .tmp（%d 字节）" % _size(_p("tmp")),
		FileAccess.file_exists(_p("tmp")), "")
	var rec8a: Dictionary = sm.load_safe(SLOT)
	check("垃圾 .tmp 不影响读档（仍读主文件）",
		sm.source_of_last_load() == "main" and int(rec8a.get("deaths", -1)) == 1,
		"来源=%s deaths=%s" % [sm.source_of_last_load(), rec8a.get("deaths")])
	sm.save_safe(_mk_data(2, 2, []), SLOT)
	check("下次保存会覆盖掉崩溃残留的 .tmp（不残留）",
		not FileAccess.file_exists(_p("tmp")), "仍有 .tmp")

	# 主文件坏 → 保存时不该把它塞进 bak，而应隔离
	_wipe()
	sm.save_safe(_mk_data(1, 1, []), SLOT)      # main
	sm.save_safe(_mk_data(2, 2, []), SLOT)      # main=data2, bak=data1
	_corrupt_garbage(_p("main"))
	sm.save_safe(_mk_data(3, 3, []), SLOT)      # 主文件坏 → 隔离，备份链不动
	check("主文件损坏时保存：坏档被隔离成 .corrupt", FileAccess.file_exists(_p("corrupt")),
		"未生成 .corrupt")
	check("主文件损坏时保存：bak 仍保留上一份好档 (deaths=1)",
		int(_read_raw(_p("bak")).get("deaths", -1)) == 1,
		"bak deaths=%s" % str(_read_raw(_p("bak")).get("deaths")))
	check("主文件损坏时保存：新数据成为主文件 (deaths=3)",
		int(_read_raw(_p("main")).get("deaths", -1)) == 3,
		"main deaths=%s" % str(_read_raw(_p("main")).get("deaths")))

	# 存档位名净化（防路径穿越）
	check("slot 名净化：'../evil' → 'evil'", sm.sanitize_slot("../evil") == "evil",
		"实际 " + sm.sanitize_slot("../evil"))
	check("slot 名净化：空串 → 'main'", sm.sanitize_slot("") == "main",
		"实际 " + sm.sanitize_slot(""))

	# ==============================================================
	# 【9】list_slots
	# ==============================================================
	print("\n【9】list_slots 列出存档位")
	var slots: Array = sm.list_slots()
	var found := false
	for s in slots:
		if str(s.get("slot", "")) == SLOT:
			found = true
			print("    -> %s" % str(s))
			check("list_slots 的 size > 0", int(s.get("size", 0)) > 0, "size=" + str(s.get("size")))
			check("list_slots 的 mtime 非空（YYYY-MM-DD HH:MM）",
				str(s.get("mtime", "")).length() == 16, "mtime=" + str(s.get("mtime")))
			check("list_slots 的 backups 计数正确（>=1）", int(s.get("backups", 0)) >= 1,
				"backups=" + str(s.get("backups")))
			check("list_slots 标记该位 valid=true", bool(s.get("valid", false)),
				"valid=false")
	check("list_slots 包含测试存档位 " + SLOT, found, "未列出")
	var bak_listed := false
	for s in slots:
		if str(s.get("slot", "")).ends_with(".bak") or str(s.get("slot", "")).ends_with(".bak2"):
			bak_listed = true
	check("list_slots 不把 .bak/.bak2 当成独立存档位", not bak_listed, "备份被误列为存档位")
	print("    当前 user:// 下的存档位共 %d 个" % slots.size())

	# ==============================================================
	# 【10】清理 + 旧版存档未被触碰
	# ==============================================================
	print("\n【10】清理测试文件 + 确认旧版存档未被改写")
	var ok_del: bool = sm.delete_slot(SLOT)
	check("delete_slot 返回 true", ok_del, "删除失败")
	check("清理后主文件不存在", not FileAccess.file_exists(_p("main")), "仍在")
	check("清理后 bak 不存在", not FileAccess.file_exists(_p("bak")), "仍在")
	check("清理后 bak2 不存在", not FileAccess.file_exists(_p("bak2")), "仍在")
	check("清理后 .tmp / .corrupt 都不存在",
		not FileAccess.file_exists(_p("tmp")) and not FileAccess.file_exists(_p("corrupt")),
		"仍有残留")

	var legacy_after: String = _fingerprint(LEGACY)
	if legacy_before == "":
		warn("旧版存档 %s 不存在，跳过「未被改写」断言" % LEGACY)
	else:
		check("真实旧版存档 %s 逐字节未被改写" % LEGACY, legacy_before == legacy_after,
			"文件被改动了！before=%s after=%s" % [legacy_before, legacy_after])

	_wipe()

	# ==============================================================
	# 【11】真实存档形态端到端：GameState 的真实字段 + 中文 + 嵌套武器 + 损坏恢复
	# ==============================================================
	print("\n【11】真实存档形态端到端（GameState 全字段 + 中文 + 嵌套武器 + 损坏恢复）")
	var real := _mk_real_payload()
	check("真实形态存档写入成功", sm.save_safe(real, SLOT), sm.last_error())
	var back_real: Dictionary = sm.load_safe(SLOT)
	check("真实形态存档读回，全字段一致", _jeq(back_real, real),
		"读回的字段与写入不一致")
	check("中文未被损坏（farthest_area_name）",
		str(back_real.get("farthest_area_name", "")) == "渡口",
		"实际 %s" % str(back_real.get("farthest_area_name")))
	check("中文未被损坏（武器名）",
		str(back_real.get("inventory", {}).get("weapons", [{}])[0].get("name", "")) == "长棍",
		"实际 %s" % str(back_real.get("inventory", {}).get("weapons", [{}])[0].get("name")))
	check("嵌套的浮点数保持精度",
		abs(float(back_real.get("inventory", {}).get("weapons", [{}])[0].get("range", 0)) - 19.5) < 0.0001,
		"range 实际 %s" % str(back_real.get("inventory", {}).get("weapons", [{}])[0].get("range")))
	check("空槽位 {} 原样保留",
		(back_real.get("inventory", {}).get("weapons", [{}, {}])[1] as Dictionary).is_empty(),
		"空槽被破坏")

	# 再存一次，然后真把它写坏，验证真实数据也能从备份回来
	real["deaths"] = 42
	real["materials"] = 777
	sm.save_safe(real, SLOT)
	_corrupt_truncate(_p("main"))
	var rec11: Dictionary = sm.load_safe(SLOT)
	check("真实存档的主文件被写坏后能恢复", not rec11.is_empty() and
		sm.source_of_last_load() == "bak", "来源=" + sm.source_of_last_load())
	check("恢复出的是上一版真实数据（deaths=7 而非 42）",
		int(rec11.get("deaths", -1)) == 7, "实际 %s" % str(rec11.get("deaths")))
	check("恢复出的真实数据中文仍完好",
		str(rec11.get("farthest_area_name", "")) == "渡口",
		"实际 %s" % str(rec11.get("farthest_area_name")))
	_wipe()

	# ==============================================================
	# 【12】旧版单文件存档（无 version / 无 corpses）能否被接管
	# 2026-12-17：以前这一组直接复制本机 user://save.json 当素材，并断言它「确实没有 version / 没有 corpses」。
	# 但本机的 user://save.json 是今年重写过的 v2 形态内容（带 corpses 字段、仍无 version），于是那条断言
	# 永远失败（历史 108 通过 / 1 失败）。测试不应依赖玩家本机文件的当前内容——改为**自包含的旧版 fixture**
	# （demo 老格式：无 version、无 corpses、有背包武器/中文/材料），一次验证「旧版 → v1 形态 → 派生 v2」的完整接管。
	# 真实 user://save.json 仍然只读：只保留「整轮测试前后逐字节未变」的断言，不再拿它当数据源。
	# ==============================================================
	print("\n【12】旧版单文件存档接管（自包含旧版 fixture：无 version / 无 corpses）")
	# 旧版 demo 存档形态：单文件 user://save.json，没有 version、没有 corpses 字段
	var legacy_fixture: Dictionary = _mk_legacy_fixture()
	check("旧版 fixture 确实没有 version 字段", not legacy_fixture.has("version"), "竟然有 version")
	check("旧版 fixture 确实没有 corpses 字段", not legacy_fixture.has("corpses"), "竟然有 corpses")
	var fixture_path := "user://_legacy_fixture_vtest.json"
	_raw_write(fixture_path, JSON.stringify(legacy_fixture, "\t"))
	var fixture_before := _fingerprint(fixture_path)
	check("旧版 fixture 已写入隔离文件 %s" % fixture_path, _raw_json_ok(fixture_path), "写 fixture 失败")
	# 把它放到测试存档位（副本），原件与真实 user://save.json 都不动
	_raw_write(_p("main"), _read_text(fixture_path))
	check("已把旧版 fixture 复制到测试位", _raw_json_ok(_p("main")), "复制失败")
	var legacy_raw := _read_raw(_p("main"))
	check("测试位上的旧版副本确实没有 version 字段", not legacy_raw.has("version"), "竟然有 version")
	check("测试位上的旧版副本确实没有 corpses 字段", not legacy_raw.has("corpses"), "竟然有 corpses")

	var rec12: Dictionary = sm.load_safe(SLOT)
	check("旧版存档能被 load_safe 接管（非空）", not rec12.is_empty(), "返回空字典")
	check("接管后自动补上 version=2", int(rec12.get("version", -1)) == 2,
		"实际 %s" % str(rec12.get("version")))
	check("接管后自动补上 corpses=[]", _jeq(rec12.get("corpses"), []),
		"实际 %s" % str(rec12.get("corpses")))
	check("旧版的真实数据没丢（materials 原值保留）",
		int(rec12.get("materials", -1)) == int(legacy_raw.get("materials", -99)),
		"原 %s → 现 %s" % [legacy_raw.get("materials"), rec12.get("materials")])
	check("旧版的背包数据没丢（inventory 非空，武器/材料原样）",
		not (rec12.get("inventory", {}) as Dictionary).is_empty()
			and str((((rec12.get("inventory", {}) as Dictionary).get("weapons", [{}]) as Array)[0] as Dictionary).get("name", "")) == "长棍",
		"inventory 变空了或武器名丢了")
	check("旧版的中文/最远地点没丢（farthest_area_name 保留）",
		str(rec12.get("farthest_area_name", "")) == "渡口", "实际 %s" % str(rec12.get("farthest_area_name")))
	check("旧版接管后通过 validate", bool(sm.validate(rec12)["ok"]), ", ".join(sm.validate(rec12)["errors"]))

	# 接管后立即存成新版，再读回来必须仍是好的
	check("旧版接管后能以新版写回", sm.save_safe(rec12, SLOT), sm.last_error())
	var rec12b: Dictionary = sm.load_safe(SLOT)
	check("写回新版后读回一致", _jeq(rec12b, rec12), "写回后数据变了")
	check("接管过程中旧版 fixture 源文件逐字节未变", _fingerprint(fixture_path) == fixture_before, "fixture 被改动了！")
	if legacy_before != "":
		check("整个接管过程中真实旧版存档 %s 逐字节未变" % LEGACY,
			_fingerprint(LEGACY) == legacy_before, "原件被改动了！")
	else:
		warn("真实旧版存档 %s 不存在，跳过「真实文件未被改写」断言（fixture 断言仍执行）" % LEGACY)
	# 清理隔离 fixture
	DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture_path))
	check("隔离 fixture 已清理", not FileAccess.file_exists(fixture_path), "残留 " + fixture_path)
	_wipe()

	print("\n" + "=".repeat(68))
	print("结果：通过 %d 项，失败 %d 项，警告 %d 项" % [_pass, _fail, _warns.size()])
	for w in _warns:
		print("  ! " + w)
	print("=".repeat(68))
	print("=== 全部通过 ===" if _fail == 0 else "=== 有 %d 项失败 ===" % _fail)

	# 显式释放实例，避免退出时 ObjectDB / Resource 残留告警污染 STDERR
	if is_instance_valid(sm):
		sm.free()

	quit(0 if _fail == 0 else 1)


# ==================================================================
# 断言 / 输出
# ==================================================================
func check(title: String, cond: bool, detail: String) -> void:
	if cond:
		_pass += 1
		print("  [OK]   %s" % title)
	else:
		_fail += 1
		print("  [FAIL] %s" % title)
		if detail != "":
			print("         └─ %s" % detail)

func warn(msg: String) -> void:
	_warns.append(msg)
	print("  [WARN] " + msg)

# ==================================================================
# 数据构造
# ==================================================================
func _mk_data(deaths: int, materials: int, areas: Array) -> Dictionary:
	return {
		"version": 2,
		"inventory": {"capacity": 12, "items": [], "materials": {"wood": 3}},
		"deaths": deaths,
		"materials": materials,
		"unlocked_areas": areas,
		"corpses": [{"area_id": "suburb", "run_index": 1}],
		"legend_weapon": {},
		"best_kills": deaths * 2,
		"farthest_area_name": "城郊",
		"farthest_area_order": min(deaths, 3),
	}

## 结构相等：Godot 的 JSON 往返把 int 变成 float，不能直接用 str() 或 == 比较。
## 这里做 deep compare，数值按值比（1 == 1.0）。
func _jeq(a, b) -> bool:
	return _dcmp(a, b)


func _dcmp(a, b) -> bool:
	if (typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT) \
			and (typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT):
		return float(a) == float(b)
	if typeof(a) != typeof(b):
		return false
	if typeof(a) == TYPE_DICTIONARY:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for k in (a as Dictionary).keys():
			if not (b as Dictionary).has(k) or not _dcmp(a[k], b[k]):
				return false
		return true
	if typeof(a) == TYPE_ARRAY:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in (a as Array).size():
			if not _dcmp(a[i], b[i]):
				return false
		return true
	return a == b

# ==================================================================
# 文件工具（故意用裸 FileAccess 造损坏，绕开 save_manager）
# ==================================================================
func _p(kind: String) -> String:
	match kind:
		"main": return "user://save_%s.json" % SLOT
		"bak": return "user://save_%s.bak.json" % SLOT
		"bak2": return "user://save_%s.bak2.json" % SLOT
		"tmp": return "user://save_%s.tmp" % SLOT
		"corrupt": return "user://save_%s.corrupt.json" % SLOT
	return ""


func _raw_write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("verify_save: 无法写入 " + path)
		return
	f.store_string(text)
	f.flush()
	f.close()


func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t


func _read_raw(path: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(_read_text(path)) != OK:
		return {}
	return j.data if typeof(j.data) == TYPE_DICTIONARY else {}


func _raw_json_ok(path: String) -> bool:
	var t := _read_text(path)
	if t.strip_edges() == "":
		return false
	var j := JSON.new()
	return j.parse(t) == OK and typeof(j.data) == TYPE_DICTIONARY


func _size(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n := f.get_length()
	f.close()
	return n


## 截断成半截 JSON —— 最像「写到一半断电」的损坏
func _corrupt_truncate(path: String) -> void:
	var t := _read_text(path)
	if t.length() < 20:
		_raw_write(path, '{"version": 2, "inv')
		return
	_raw_write(path, t.substr(0, int(t.length() / 2)))


## 写成一串纯垃圾 —— 最像「文件被别的程序覆盖 / 磁盘坏块」。
## 注意：垃圾里含真正的 NUL 字节，用 PackedByteArray 直接写，
## 不要在字符串字面量里写 \u0000 —— 那会让 GDScript 解析器在 stderr 刷 Unicode 警告。
func _corrupt_garbage(path: String) -> void:
	var buf := PackedByteArray()
	buf.append(0)
	buf.append(1)
	buf.append_array("NOT JSON AT ALL 乱码乱码乱码 %%%@@@".to_utf8_buffer())
	buf.append(10)
	buf.append_array("{\"version\":".to_utf8_buffer())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("verify_save: 无法写入 " + path)
		return
	f.store_buffer(buf)
	f.flush()
	f.close()


func _fingerprint(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var t := _read_text(path)
	return "%d:%s" % [t.length(), t.sha256_text()]


## 一份「长得和 GameState.save_game() 一模一样」的真实存档：
## 含中文、嵌套武器对象、空槽位、浮点数、数组 —— 专门用来压 UTF-8 与嵌套结构。
func _mk_real_payload() -> Dictionary:
	return {
		"version": 2,
		"materials": 36,
		"character_levels": {"lin": 2, "ash": 1},
		"affinity": {"lin": 3},
		"unlocked_story": ["story_lin"],
		"quests_done": [],
		"current_level": "level_outpost",
		"cleared_levels": ["level_outpost"],
		"legend_weapon": {},
		"farthest_area_name": "渡口",
		"farthest_area_order": 3,
		"unlocked_areas": ["suburb", "oldtown", "ferry"],
		"best_kills": 7,
		"deaths": 7,
		"corpses": [
			{"area_id": "oldtown", "x": 123.5, "y": 78.0, "run_index": 7,
			 "weapon_id": "staff", "quality": "fine", "kills": 23},
		],
		"inventory": {
			"capacity": 12,
			"items": [],
			"materials": {"wood": 3},
			"weapons": [
				{"id": "staff_rough", "weapon_id": "staff", "name": "长棍",
				 "desc": "快、短。连击流畅，适合贴身",
				 "quality_id": "rough", "quality_name": "粗制",
				 "damage": 3.0, "final_damage": 3.0, "range": 19.5,
				 "half_arc": 0.9, "execute_mult": 1.0, "guard_mult": 1.0,
				 "block_reduction": 0.15, "attack_speed": 0.75,
				 "damage_mult": 1.0, "affixes": [], "mechanic": {}},
				{},
			],
		},
	}


## 自包含的旧版 demo 存档 fixture（旧版单文件 user://save.json 的形态：无 version、无 corpses 字段）。
## 含中文、嵌套武器、空槽位、材料/背包数据——用来验证「旧版被 load_safe 接管 → 自动迁移 v2」。
func _mk_legacy_fixture() -> Dictionary:
	return {
		"materials": 197,
		"character_levels": {"ash": 21, "lin": 2},
		"affinity": {"lin": 20},
		"unlocked_story": ["story_lin"],
		"quests_done": [],
		"current_level": "level_outpost",
		"cleared_levels": ["suburb_s0"],
		"legend_weapon": {},
		"farthest_area_name": "渡口",
		"farthest_area_order": 3,
		"unlocked_areas": ["suburb", "oldtown", "ferry"],
		"best_kills": 6,
		"deaths": 3,
		"inventory": {
			"capacity": 12,
			"items": [{"id": "bandage", "count": 2}],
			"materials": {"wood": 3},
			"weapons": [
				{"id": "staff_rough", "weapon_id": "staff", "name": "长棍",
				 "quality_id": "rough", "quality_name": "粗制",
				 "damage": 3.0, "final_damage": 3.0, "range": 19.5,
				 "half_arc": 0.9, "execute_mult": 1.0, "guard_mult": 1.0,
				 "block_reduction": 0.15, "attack_speed": 0.75,
				 "damage_mult": 1.0, "affixes": [], "mechanic": {}},
				{},
			],
		},
	}


func _wipe() -> void:
	for k in ["main", "bak", "bak2", "tmp", "corrupt"]:
		var path := _p(k)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## 清理以前崩溃/中断留下的 vtest_* 存档位（严格前缀匹配，绝不碰真实存档）
func _cleanup_stale_slots() -> int:
	var n := 0
	var d := DirAccess.open("user://")
	if d == null:
		return 0
	var victims: Array[String] = []
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and f.begins_with("save_vtest") and f.ends_with(".json") \
				and f != "save_vtest.json":
			victims.append(f)
		elif not d.current_is_dir() and f.begins_with("save_vtest") and f.ends_with(".tmp"):
			victims.append(f)
		f = d.get_next()
	d.list_dir_end()
	for v in victims:
		# 只删属于「别的 vtest_NNN」的，当前这次的在 _wipe 里管
		if v.contains(SLOT):
			continue
		if DirAccess.remove_absolute(ProjectSettings.globalize_path("user://" + v)) == OK:
			n += 1
	return n
