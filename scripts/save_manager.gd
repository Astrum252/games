## 存档安全层（独立于 GameState）—— 原子写入 + 三份轮转备份 + 损坏恢复 + 版本迁移
##
## 职责分离：
##   · GameState 决定「存什么」（materials / inventory / legend_weapon / corpses …）
##   · 本模块只决定「怎么安全地存」（写临时文件 → 自校验 → 轮转备份 → 原子替换）
##
## 文件布局（以 slot = "main" 为例）：
##   user://save_main.json          主文件（最新一次成功写入）
##   user://save_main.bak.json      上一版
##   user://save_main.bak2.json     上上一版
##   user://save_main.tmp           写盘中间态（成功后被 rename 掉，正常不该残留）
##   user://save_main.corrupt.json  发现主文件已损坏时的隔离副本（供排查，不参与恢复链）
##
## 安全保证：
##   1. 写盘先落 .tmp，读回自校验（JSON 能解析 + 必需字段齐全 + 内容一致）通过才替换主文件；
##      写到一半崩溃 / 断电，最多留下一个 .tmp，主文件与备份全不受影响。
##   2. 每次成功保存轮转 bak2 ← bak ← 主文件，最多丢 2 次保存。
##   3. 读档按 主 → bak → bak2 依次尝试，全部不可用才返回 {}，并 push_warning 说明原因。
##   4. 若主文件已损坏，保存时把它隔离到 .corrupt.json 而不是塞进备份链，
##      避免「一次坏档把好备份挤掉」。
##
## 硬约束：只用 FileAccess / DirAccess；路径一律 user://；失败必 push_warning，不静默吞。
## 本模块不在 _ready 里读档 —— 何时读档由调用方决定。
extends Node

## 当前存档结构版本。迁移链见 migrate()。
const CURRENT_VERSION := 2

## 必需字段：缺任意一个都视为「不可用存档」（会继续回退到更老的备份）
const REQUIRED_FIELDS := ["version", "inventory"]

## 备份代数：.bak.json + .bak2.json（共 2 份旧版）
const BACKUP_GENERATIONS := 2

## 存档位文件名前缀
const SLOT_PREFIX := "save_"

## 旧版单文件存档（GameState 目前写的就是这个）。仅在「main」存档位的三份文件全都不存在时
## 作为只读兜底，绝不覆盖它；调用方可设 use_legacy_fallback = false 关掉。
const LEGACY_PATH := "user://save.json"
var use_legacy_fallback: bool = true
## 只有这个存档位允许读旧版单文件（user://save.json 本身就是「主存档」的旧形态）
const LEGACY_FALLBACK_SLOT := "main"

## 最近一次 load_safe 的数据来源："main" / "bak" / "bak2" / "legacy" / ""（没读到）
var _last_source: String = ""
## 过程中产生的错误 / 警告（同时 push_warning 到控制台，便于跑测时看到）
var _errors: Array[String] = []

# ==================================================================
# 公开接口
# ==================================================================

## 安全写：写临时文件 → 自校验 → 轮转备份 → 原子替换。
## 返回 true 表示「主文件已确定落盘且自校验通过」，false 表示主文件未被改动。
func save_safe(data: Dictionary, slot: String = "main") -> bool:
	var s := sanitize_slot(slot)
	var p := _paths(s)
	_errors.clear()

	# --- 1. 归一化 + 版本戳：写入前统一迁移到当前版本，保证读回来一定合格 ---
	var payload: Dictionary = migrate(data.duplicate(true))
	# 来自更新版本游戏的数据（version > CURRENT）绝不静默降级写回，宁可拒绝
	if payload.has("version") and _is_number(payload["version"]) \
			and int(payload["version"]) > CURRENT_VERSION:
		_fail("save_safe(%s) 拒绝写入：数据 version=%d 高于本程序支持的 %d（拒绝降级）"
			% [s, int(payload["version"]), CURRENT_VERSION])
		return false
	payload["version"] = CURRENT_VERSION
	var v := validate(payload)
	if not bool(v["ok"]):
		_fail("save_safe(%s) 拒绝写入：数据校验不通过 —— %s" % [s, ", ".join(v["errors"])])
		return false

	var text := JSON.stringify(payload, "\t")

	# --- 2. 落临时文件 ---
	if not _ensure_dir():
		return false
	var f := FileAccess.open(p.tmp, FileAccess.WRITE)
	if f == null:
		_fail("save_safe(%s) 无法打开临时文件 %s（err=%d）" % [s, p.tmp, FileAccess.get_open_error()])
		return false
	f.store_string(text)
	f.flush()
	f.close()

	# --- 3. 自校验：读回来必须能解析、结构合法、内容一致 ---
	var check := _self_check(p.tmp, payload)
	if not bool(check["ok"]):
		_cleanup_file(p.tmp)
		_fail("save_safe(%s) 自校验失败，已放弃本次写入，主文件保持不变 —— %s" % [s, check["reason"]])
		return false

	# --- 4. 轮转备份（主文件若已损坏则隔离，不污染备份链） ---
	if not _rotate(p):
		_cleanup_file(p.tmp)
		_fail("save_safe(%s) 备份轮转失败，已放弃本次写入" % s)
		return false

	# --- 5. 原子替换：.tmp → .json ---
	if not _move(p.tmp, p.main):
		# 极端兜底：rename 失败则直接覆盖写主文件（非原子，但好过丢档）
		_fail("save_safe(%s) rename 失败，退化为直接写主文件" % s)
		var fw := FileAccess.open(p.main, FileAccess.WRITE)
		if fw == null:
			_fail("save_safe(%s) 兜底写主文件也失败，本次保存丢失" % s)
			return false
		fw.store_string(text)
		fw.flush()
		fw.close()
	return true

## 安全读：主 → bak → bak2 依次尝试；主文件不可用时自动从备份恢复。
## 全部不可用返回 {}（并 push_warning 记一条错误），不抛异常、不崩溃。
func load_safe(slot: String = "main") -> Dictionary:
	var s := sanitize_slot(slot)
	var p := _paths(s)
	_errors.clear()
	_last_source = ""

	var candidates: Array = [
		{"role": "main", "path": p.main},
		{"role": "bak", "path": p.bak},
		{"role": "bak2", "path": p.bak2},
	]
	for c in candidates:
		var path := str(c["path"])
		var role := str(c["role"])
		if not FileAccess.file_exists(path):
			continue
		var parsed = _read_json(path)
		if parsed == null:
			_fail("load_safe(%s)：%s 无法解析（JSON 损坏），尝试下一份" % [s, role])
			continue
		var d: Dictionary = parsed
		d = migrate(d)
		var v := validate(d)
		if not bool(v["ok"]):
			_fail("load_safe(%s)：%s 结构不合法（%s），尝试下一份" % [s, role, ", ".join(v["errors"])])
			continue
		_last_source = role
		if role != "main":
			_fail("load_safe(%s)：主存档不可用，已从 %s 恢复（数据完好）" % [s, role])
		return d

	# --- 兜底：main 位的三份文件都「不存在」时，只读地看一眼旧版单文件存档 ---
	if use_legacy_fallback and s == LEGACY_FALLBACK_SLOT \
			and not FileAccess.file_exists(p.main) \
			and not FileAccess.file_exists(p.bak) and not FileAccess.file_exists(p.bak2) \
			and FileAccess.file_exists(LEGACY_PATH):
		var legacy = _read_json(LEGACY_PATH)
		if legacy != null:
			var ld: Dictionary = migrate(legacy)
			if bool(validate(ld)["ok"]):
				_last_source = "legacy"
				_fail("load_safe(%s)：存档位为空，已只读导入旧版 %s" % [s, LEGACY_PATH])
				return ld

	_last_source = ""
	_fail("load_safe(%s)：主文件与两份备份全部不可用，返回空字典" % s)
	return {}

## 列出所有存档位：[{"slot":"main","size":1234,"mtime":"2026-12-04 22:00", ...}]
## 只列「主文件」级别的存档位，不含 .bak/.bak2/.tmp/.corrupt。
func list_slots() -> Array:
	var out: Array = []
	var d := DirAccess.open("user://")
	if d == null:
		_fail("list_slots：无法打开 user://（err=%d）" % DirAccess.get_open_error())
		return out
	var names: Array[String] = []
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if not d.current_is_dir() and _is_slot_file_name(n):
			names.append(n)
		n = d.get_next()
	d.list_dir_end()
	names.sort()

	for name in names:
		var slot := name.substr(SLOT_PREFIX.length(), name.length() - SLOT_PREFIX.length() - 5)
		var path := "user://" + name
		var p := _paths(slot)
		out.append({
			"slot": slot,
			"path": path,
			"size": _file_size(path),
			"mtime": _mtime_string(path),
			"mtime_unix": int(FileAccess.get_modified_time(path)),
			"backups": _count_backups(p),
			"valid": _is_usable(path),
		})
	return out

## 校验：能解析（调用方已完成）且含必需字段、字段类型正确。
## 返回 {"ok": bool, "errors": [String]}
func validate(data: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	if data.is_empty():
		errors.append("数据为空字典")

	for k in REQUIRED_FIELDS:
		if not data.has(k):
			errors.append("缺少必需字段: " + str(k))

	if data.has("version"):
		if not _is_number(data["version"]):
			errors.append("version 不是数字（实际 %s）" % _type_name(data["version"]))
		else:
			var ver := int(data["version"])
			if ver < 1:
				errors.append("version=%d 非法（应 >= 1）" % ver)
			elif ver > CURRENT_VERSION:
				errors.append("version=%d 高于本程序支持的 %d（来自更新版本的游戏）" % [ver, CURRENT_VERSION])

	if data.has("inventory") and typeof(data["inventory"]) != TYPE_DICTIONARY:
		errors.append("inventory 应为对象，实际 %s" % _type_name(data["inventory"]))
	if data.has("corpses") and typeof(data["corpses"]) != TYPE_ARRAY:
		errors.append("corpses 应为数组，实际 %s" % _type_name(data["corpses"]))
	if data.has("unlocked_areas") and typeof(data["unlocked_areas"]) != TYPE_ARRAY:
		errors.append("unlocked_areas 应为数组，实际 %s" % _type_name(data["unlocked_areas"]))
	if data.has("legend_weapon") and typeof(data["legend_weapon"]) != TYPE_DICTIONARY:
		errors.append("legend_weapon 应为对象，实际 %s" % _type_name(data["legend_weapon"]))
	for num_key in ["deaths", "materials", "best_kills", "farthest_area_order"]:
		if data.has(num_key) and not _is_number(data[num_key]):
			errors.append("%s 应为数字，实际 %s" % [num_key, _type_name(data[num_key])])

	return {"ok": errors.is_empty(), "errors": errors}

## 版本迁移：旧版 → 新版（原地补字段并返回同一份字典，两种调用姿势都成立）。
## 迁移链挂点：v1 → v2 补 corpses；以后 v2 → v3 在这里追加一条 if。
func migrate(data: Dictionary) -> Dictionary:
	var ver := 1
	if data.has("version") and _is_number(data["version"]):
		ver = int(data["version"])
	if ver < 1:
		ver = 1

	# ---- v1 → v2：补上「招牌机制」的尸体记录（见 task-10）----
	if ver < 2:
		if typeof(data.get("corpses")) != TYPE_ARRAY:
			data["corpses"] = []
		data["version"] = 2
		ver = 2

	# 未来版本（比本程序新）不动它，留给 validate 报错，绝不"降级写坏"
	if ver > CURRENT_VERSION:
		return data

	data["version"] = CURRENT_VERSION
	return data

## 主动修复：从可用的那份备份重建一份干净的主文件（不轮转、不丢代数）。
## 典型用法：load_safe 报告 _last_source 不是 "main" 之后调一次。
func repair(slot: String = "main") -> bool:
	var s := sanitize_slot(slot)
	var loaded := load_safe(s)
	if loaded.is_empty():
		_fail("repair(%s)：没有可用数据，无法修复" % s)
		return false
	var p := _paths(s)
	var text := JSON.stringify(loaded, "\t")
	var f := FileAccess.open(p.tmp, FileAccess.WRITE)
	if f == null:
		_fail("repair(%s)：无法写临时文件" % s)
		return false
	f.store_string(text)
	f.flush()
	f.close()
	if not bool(_self_check(p.tmp, loaded)["ok"]):
		_cleanup_file(p.tmp)
		_fail("repair(%s)：临时文件自校验失败" % s)
		return false
	# 已损坏的主文件先隔离，再原子替换（备份链保持原样）
	if FileAccess.file_exists(p.main) and not _is_usable(p.main):
		_cleanup_file(p.corrupt)
		_move(p.main, p.corrupt)
	if not _move(p.tmp, p.main):
		_fail("repair(%s)：替换主文件失败" % s)
		return false
	return true

## 删除一个存档位（含三份文件 + 临时/隔离文件）。测试清理与「删档重开」用。
func delete_slot(slot: String = "main") -> bool:
	var s := sanitize_slot(slot)
	var p := _paths(s)
	var removed := 0
	for key in ["main", "bak", "bak2", "tmp", "corrupt"]:
		var path := str(p[key])
		if FileAccess.file_exists(path):
			var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			if err == OK:
				removed += 1
			else:
				_fail("delete_slot(%s)：删除 %s 失败（err=%d）" % [s, path, err])
	return removed > 0

# ---------- 诊断 ----------
## 最近一次 load_safe 的数据来源："main" / "bak" / "bak2" / "legacy" / ""
func source_of_last_load() -> String:
	return _last_source

## 最近一次操作产生的警告 / 错误
func errors() -> Array[String]:
	return _errors.duplicate()

func last_error() -> String:
	return "" if _errors.is_empty() else _errors[_errors.size() - 1]

# ==================================================================
# 路径 / 文件名
# ==================================================================
## slot 只允许 [a-z0-9_-]，避免路径穿越与大小写歧义
func sanitize_slot(slot: String) -> String:
	var src := slot.strip_edges().to_lower()
	var out := ""
	for i in src.length():
		var c := src[i]
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-":
			out += c
	if out == "":
		out = "main"
	return out

func _paths(slot: String) -> Dictionary:
	var base := "user://" + SLOT_PREFIX + slot
	return {
		"main": base + ".json",
		"tmp": base + ".tmp",
		"bak": base + ".bak.json",
		"bak2": base + ".bak2.json",
		"corrupt": base + ".corrupt.json",
	}

## 是否是「存档位主文件」的名字（排除 .bak.json / .bak2.json / .corrupt.json）
func _is_slot_file_name(name: String) -> bool:
	if not name.begins_with(SLOT_PREFIX) or not name.ends_with(".json"):
		return false
	if name.ends_with(".bak.json") or name.ends_with(".bak2.json") or name.ends_with(".corrupt.json"):
		return false
	var slot := name.substr(SLOT_PREFIX.length(), name.length() - SLOT_PREFIX.length() - 5)
	return sanitize_slot(slot) == slot and slot != ""

func _count_backups(p: Dictionary) -> int:
	var n := 0
	if FileAccess.file_exists(p.bak):
		n += 1
	if FileAccess.file_exists(p.bak2):
		n += 1
	return n

# ==================================================================
# 文件操作
# ==================================================================
func _ensure_dir() -> bool:
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://"))
	if err != OK and err != ERR_ALREADY_EXISTS:
		_fail("无法创建 user:// 目录（err=%d）" % err)
		return false
	return true

## 读文件原文；不存在 / 打不开返回 null
func _read_text(path: String):
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var txt := f.get_as_text()
	f.close()
	return txt

## 读 JSON 并确保是字典；失败返回 null
func _read_json(path: String):
	var txt = _read_text(path)
	if txt == null:
		return null
	if str(txt).strip_edges() == "":
		return null
	var j := JSON.new()
	if j.parse(str(txt)) != OK:
		return null
	if typeof(j.data) != TYPE_DICTIONARY:
		return null
	return j.data

## 该文件是否是一份「可用存档」：能解析 + 迁移后结构合法
func _is_usable(path: String) -> bool:
	var parsed = _read_json(path)
	if parsed == null:
		return false
	return bool(validate(migrate(parsed))["ok"])

func _self_check(tmp_path: String, expected: Dictionary) -> Dictionary:
	var parsed = _read_json(tmp_path)
	if parsed == null:
		return {"ok": false, "reason": "临时文件读回后无法解析（写盘不完整）"}
	var d: Dictionary = parsed
	var v := validate(d)
	if not bool(v["ok"]):
		return {"ok": false, "reason": "临时文件读回后结构不合法：%s" % ", ".join(v["errors"])}
	# 内容一致性：JSON 往返会把 int 变成 float（Godot JSON 的固有行为），
	# 因此用「结构深比较 + 数值按值比较」而不是字符串比较。
	if not deep_equal(d, expected):
		return {"ok": false, "reason": "临时文件内容与期望不一致（写入被截断或编码异常）"}
	return {"ok": true, "reason": ""}

## 结构深比较：Dictionary / Array 递归；int 与 float 按数值相等（1 == 1.0）。
## 为什么需要：Godot 的 JSON.parse 把所有数字读成 float，直接 str() 比较会全是假失败。
func deep_equal(a, b) -> bool:
	if _is_number(a) and _is_number(b):
		return float(a) == float(b)
	var ta := typeof(a)
	var tb := typeof(b)
	if ta != tb:
		return false
	match ta:
		TYPE_DICTIONARY:
			var da: Dictionary = a
			var db: Dictionary = b
			if da.size() != db.size():
				return false
			for k in da.keys():
				if not db.has(k):
					return false
				if not deep_equal(da[k], db[k]):
					return false
			return true
		TYPE_ARRAY:
			var aa: Array = a
			var ab: Array = b
			if aa.size() != ab.size():
				return false
			for i in aa.size():
				if not deep_equal(aa[i], ab[i]):
					return false
			return true
		_:
			return a == b

## 轮转：bak2 ← bak ← 主文件。主文件若已损坏则隔离到 .corrupt，备份链保持不动。
func _rotate(p: Dictionary) -> bool:
	var main: String = p.main
	var bak: String = p.bak
	var bak2: String = p.bak2

	if FileAccess.file_exists(main) and not _is_usable(main):
		# 主文件损坏：绝不把它挪进 bak（否则会把好备份挤掉），单独隔离留证
		_fail("检测到主文件损坏，已隔离为 %s；保留现有备份链" % p.corrupt)
		_cleanup_file(p.corrupt)
		if not _move(main, p.corrupt):
			_cleanup_file(main)
		return true

	if FileAccess.file_exists(bak2):
		_cleanup_file(bak2)
	if FileAccess.file_exists(bak):
		if not _move(bak, bak2):
			return false
	if FileAccess.file_exists(main):
		if not _move(main, bak):
			return false
	return true

## rename（同一文件系统内原子）；目标存在时先删再试
func _move(from_path: String, to_path: String) -> bool:
	var a := ProjectSettings.globalize_path(from_path)
	var b := ProjectSettings.globalize_path(to_path)
	var err := DirAccess.rename_absolute(a, b)
	if err == OK:
		return true
	if FileAccess.file_exists(to_path):
		DirAccess.remove_absolute(b)
		err = DirAccess.rename_absolute(a, b)
	if err != OK:
		_fail("rename 失败：%s → %s（err=%d）" % [from_path, to_path, err])
		return false
	return true

func _cleanup_file(path: String) -> void:
	if FileAccess.file_exists(path):
		var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		if err != OK:
			_fail("删除失败：%s（err=%d）" % [path, err])

func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n

# ==================================================================
# 杂项
# ==================================================================
## 本地时区偏移（秒）。用一个此刻的 unix 时间与本地日历反推，避免 bias 正负号踩坑。
func _local_offset_sec() -> int:
	var now_unix := int(Time.get_unix_time_from_system())
	var local_dict := Time.get_datetime_dict_from_system()
	return int(Time.get_unix_time_from_datetime_dict(local_dict)) - now_unix

## unix 时间 → "YYYY-MM-DD HH:MM"（本地时区）
func _mtime_string(path: String) -> String:
	var unix := int(FileAccess.get_modified_time(path))
	if unix <= 0:
		return ""
	var local_unix := unix + _local_offset_sec()
	var s := Time.get_datetime_string_from_unix_time(local_unix, true)
	return s.substr(0, 16)

func _is_number(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT

func _type_name(v) -> String:
	match typeof(v):
		TYPE_NIL: return "null"
		TYPE_BOOL: return "bool"
		TYPE_INT: return "int"
		TYPE_FLOAT: return "float"
		TYPE_STRING: return "String"
		TYPE_ARRAY: return "Array"
		TYPE_DICTIONARY: return "Dictionary"
		_: return "type#%d" % typeof(v)

## 记一条错误：写入本地日志（供跑测断言）并 push_warning 到控制台
func _fail(msg: String) -> void:
	_errors.append(msg)
	push_warning("[SaveManager] " + msg)
