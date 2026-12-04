## 背包（设计书 §6、数值表 §4）
##
## 规则（§6.1 / §6.4）：
##   * 12 格上限（可配置到 16）
##   * 每格 1 件道具；重物（绳钩/撬棍）占 2 格
##   * 武器占 2 格：主手 1 格 + 备用 1 格（与道具共用同一格池，不会互相抢格）
##   * 材料不占格，单独计数
##   * 背包满了 add_item 返回 false（调用方负责提示「背包已满」）
##
## 格池设计（关键）：_cells 是唯一的格子真相来源，道具与武器都只是「占用若干格」。
##   * 道具条目（entry）占 slots 格，首格 head=true 负责画文字与数量
##   * 武器占 1 格/把，格子内容标记 weapon=true
##   这样 used_slots() = 非空格数，重物 2 格 / 武器 2 格自然成立，不需要预留格尾。
##
## 用法：
##   const Inventory := preload("res://scripts/inventory.gd")
##   var inv := Inventory.new()               # 默认 12 格
##   inv.add_item("medicine", 2)              # -> true
##   inv.use_item("medicine", player)         # -> {"ok":true, ...}
##
## 说明：本类不依赖 autoload，也不引用 player.gd（使用效果通过 target 参数注入），
##       因此可以在 headless 测试脚本里独立 new() 出来断言。
extends RefCounted

## 背包内容变化（增删/使用/武器切换）后发出，UI 据此刷新
signal changed
## 成功加入一件道具
signal item_added(id: String, count: int)
## 成功使用一件道具（effect 是道具的 effect 字典副本）
signal item_used(id: String, effect: Dictionary)
## 加入失败（背包满 / 未知道具 / 超堆叠上限）
signal add_failed(id: String, reason: String)
## 武器栏变化（主手/备用）
signal weapons_changed

const ItemData := preload("res://scripts/item_data.gd")

const CAPACITY_DEFAULT := 12
const CAPACITY_MAX := 16
const WEAPON_SLOTS := 2                  # 主手 + 备用

## 格子总数（12 可配置到 16）
var capacity: int = CAPACITY_DEFAULT
## 道具静态表
var data: ItemData = null

## 每格内容：null = 空；道具格 = {"id","count","head","entry"}；武器格 = {"weapon":true}
var _cells: Array = []
## 道具堆叠条目：[{"id","count","slots","cells":Array[int],"uid":int}]
var _entries: Array = []
## 武器：[主手, 备用]，值为武器字典或 null
var _weapons: Array = [null, null]
## 武器占用的格子下标（-1 = 未装备）
var _weapon_cells: Array = [-1, -1]
## 材料单独计数（不占格）：名字 -> 数量
var _materials: Dictionary = {}
## 堆叠条目唯一编号（删除时按 uid 精确定位，避免按内容比较误删另一条堆叠）
var _next_uid: int = 0

func _init(cap: int = CAPACITY_DEFAULT, item_table: ItemData = null) -> void:
	data = item_table if item_table != null else ItemData.new()
	capacity = clampi(cap, 1, CAPACITY_MAX)
	_clear_cells()
	_weapons[0] = null
	_weapons[1] = null
	_weapon_cells[0] = -1
	_weapon_cells[1] = -1

func _clear_cells() -> void:
	_cells.clear()
	for i in capacity:
		_cells.append(null)

# ==================================================================
# 容量
# ==================================================================

## 已占格数 = 非空格数（道具格 + 重物多占的格 + 武器格）
func used_slots() -> int:
	var n := 0
	for c in _cells:
		if c != null:
			n += 1
	return n

func free_slots() -> int:
	return maxi(0, capacity - used_slots())

func is_full() -> bool:
	return free_slots() <= 0

## 道具占的格数（不含武器）
func item_slots_used() -> int:
	var n := 0
	for e in _entries:
		n += int(e["slots"])
	return n

func _weapon_slot_count() -> int:
	var n := 0
	for c in _weapon_cells:
		if int(c) >= 0:
			n += 1
	return n

## 12 → 16 的扩容（只增不减，避免丢东西）
func set_capacity(cap: int) -> bool:
	var new_cap := clampi(cap, 1, CAPACITY_MAX)
	if new_cap < capacity:
		return false
	if new_cap == capacity:
		return true
	capacity = new_cap
	while _cells.size() < capacity:
		_cells.append(null)
	changed.emit()
	return true

# ==================================================================
# 增删
# ==================================================================

## 加入道具。返回是否成功（背包满 / 未知 id → false，并 emit add_failed）
func add_item(id: String, count: int = 1) -> bool:
	if count <= 0:
		return false
	if not data.has_item(id):
		add_failed.emit(id, "未知道具：%s" % id)
		return false
	# 材料不占格，直接计数
	if data.is_material(id):
		add_material(id, count)
		item_added.emit(id, count)
		return true

	var max_stack := data.get_max_stack(id)
	var need := count

	# 1) 先往已有堆叠里补（同一 id 可能有多条堆叠）
	for e in _entries:
		if need <= 0:
			break
		if str(e["id"]) != id:
			continue
		var room: int = max_stack - int(e["count"])
		if room <= 0:
			continue
		var put: int = mini(room, need)
		_apply_stack(e, put)
		need -= put

	# 2) 剩下的开新堆叠，每个占 slots 格
	var slots_per := data.get_slots(id)
	while need > 0:
		if free_slots() < slots_per:
			# 一个都放不进 → 整体失败；已放进去的部分保留（「能装多少装多少」）
			if need == count:
				add_failed.emit(id, "背包已满")
				return false
			add_failed.emit(id, "背包已满（部分加入）")
			break
		var take: int = mini(max_stack, need)
		if not _alloc_entry(id, take, slots_per):
			add_failed.emit(id, "背包已满")
			return false
		need -= take

	changed.emit()
	item_added.emit(id, count - need)
	return true

## 堆叠数量变化，同步刷新格子里的 count
func _apply_stack(e: Dictionary, put: int) -> void:
	e["count"] = int(e["count"]) + put
	for ci in (e["cells"] as Array):
		var cell = _cells[ci]
		if cell != null and bool(cell.get("head", false)):
			cell["count"] = int(e["count"])

## 占用 slots_per 个空格，登记一条堆叠
func _alloc_entry(id: String, count: int, slots_per: int) -> bool:
	var idxs := _find_free_slots(slots_per)
	if idxs.size() < slots_per:
		return false
	var e := {"id": id, "count": count, "slots": slots_per,
		"cells": idxs.duplicate(), "uid": _next_uid}
	_next_uid += 1
	var entry_index := _entries.size()
	_entries.append(e)
	for k in idxs.size():
		var ci: int = idxs[k]
		_cells[ci] = {
			"id": id,
			"count": count if k == 0 else 0,
			"head": k == 0,
			"entry": entry_index,
		}
	return true

## 找 n 个空格：优先连续段（重物占相邻两格更像「占 2 格」），
## 没有连续段时退回任意空格，保证「有 2 个空位就一定能放下」。
func _find_free_slots(n: int) -> Array:
	var out: Array = []
	var run_start := -1
	var run_len := 0
	for i in capacity:
		if _cells[i] == null:
			if run_len == 0:
				run_start = i
			run_len += 1
			if run_len >= n:
				for k in n:
					out.append(run_start + k)
				return out
		else:
			run_start = -1
			run_len = 0
	out.clear()
	for i in capacity:
		if _cells[i] == null:
			out.append(i)
			if out.size() >= n:
				break
	return out

## 移除道具。数量不足返回 false（不部分扣减：先校验总量，再跨堆叠扣）
func remove_item(id: String, count: int = 1) -> bool:
	if count <= 0:
		return false
	if data.is_material(id):
		var have := int(_materials.get(id, 0))
		if have < count:
			return false
		_materials[id] = have - count
		if int(_materials[id]) <= 0:
			_materials.erase(id)
		changed.emit()
		return true

	if get_count(id) < count:
		return false
	var need := count
	var i := 0
	while need > 0 and i < _entries.size():
		var e: Dictionary = _entries[i]
		if str(e["id"]) != id:
			i += 1
			continue
		var take: int = mini(int(e["count"]), need)
		var left := int(e["count"]) - take
		need -= take
		if left <= 0:
			_free_entry(e)
			# _free_entry 会重排，i 保持原位看新的 _entries[i]
		else:
			e["count"] = left
			for ci in (e["cells"] as Array):
				var cell = _cells[ci]
				if cell != null and bool(cell.get("head", false)):
					cell["count"] = left
			i += 1
	_compact(id)
	changed.emit()
	return true

func _free_entry(e: Dictionary) -> void:
	for ci in (e["cells"] as Array):
		if ci >= 0 and ci < _cells.size():
			_cells[ci] = null
	# 按 uid 删（Dictionary 用 == 比内容，同内容的另一条堆叠会被误删）
	var uid := int(e.get("uid", -1))
	for i in _entries.size():
		if int((_entries[i] as Dictionary).get("uid", -2)) == uid:
			_entries.remove_at(i)
			break
	_reindex_entries()

## 删除条目后，格子里记的 entry 下标要跟着重排
func _reindex_entries() -> void:
	for i in _entries.size():
		var e: Dictionary = _entries[i]
		for ci in (e["cells"] as Array):
			if ci >= 0 and ci < _cells.size() and _cells[ci] != null:
				_cells[ci]["entry"] = i

## 收拢碎片堆叠：总量能塞进一个堆叠时合并，避免「3+2」这种碎片格
func _compact(id: String) -> void:
	var total := get_count(id)
	if total <= 0 or total > data.get_max_stack(id):
		return
	var group: Array = []
	for e in _entries:
		if str(e["id"]) == id:
			group.append(e)
	if group.size() <= 1:
		return
	var keep: Dictionary = group[0]
	for k in range(1, group.size()):
		_free_entry(group[k])
	keep["count"] = total
	for ci in (keep["cells"] as Array):
		var cell = _cells[ci]
		if cell != null and bool(cell.get("head", false)):
			cell["count"] = total

# ==================================================================
# 查询
# ==================================================================

func has_item(id: String) -> bool:
	if data.is_material(id):
		return int(_materials.get(id, 0)) > 0
	for e in _entries:
		if str(e["id"]) == id:
			return true
	return false

## 持有数量（同一道具可能分多条堆叠，必须累加）
func get_count(id: String) -> int:
	if data.is_material(id):
		return int(_materials.get(id, 0))
	var n := 0
	for e in _entries:
		if str(e["id"]) == id:
			n += int(e["count"])
	return n

## 全部道具摘要：[{"id","count","slots"}]，按格子顺序
func get_items() -> Array:
	var out: Array = []
	for e in _entries:
		out.append({
			"id": str(e["id"]),
			"count": int(e["count"]),
			"slots": int(e["slots"]),
		})
	return out

## 单个格子内容，供 UI 逐格绘制。
## 返回 {"empty","id","count","head","weapon","weapon_name","weapon_slot"}
func get_slot(index: int) -> Dictionary:
	var blank := {"empty": true, "id": "", "count": 0, "head": false,
		"weapon": false, "weapon_name": "", "weapon_slot": -1}
	if index < 0 or index >= _cells.size():
		return blank
	var cell = _cells[index]
	if cell == null:
		return blank
	if bool(cell.get("weapon", false)):
		var k := weapon_slot_at(index)
		var wname := ""
		if k >= 0 and _weapons[k] != null:
			wname = str((_weapons[k] as Dictionary).get("name", "武器"))
		return {
			"empty": false, "id": "", "count": 0, "head": true,
			"weapon": true, "weapon_name": wname, "weapon_slot": k,
		}
	return {
		"empty": false,
		"id": str(cell["id"]),
		"count": int(cell["count"]),
		"head": bool(cell["head"]),
		"weapon": false, "weapon_name": "", "weapon_slot": -1,
	}

## 该格放的是哪把武器（0 主手 / 1 备用），否则 -1
func weapon_slot_at(index: int) -> int:
	for k in WEAPON_SLOTS:
		if int(_weapon_cells[k]) == index:
			return k
	return -1

## 材料总数（UI 右上角「材料 47」）
func material_total() -> int:
	var n := 0
	for k in _materials:
		n += int(_materials[k])
	return n

func get_materials() -> Dictionary:
	return _materials.duplicate()

func add_material(id: String, count: int) -> void:
	if count <= 0:
		return
	_materials[id] = int(_materials.get(id, 0)) + count
	changed.emit()

## 清空（换一局 / 测试用）
func clear() -> void:
	_entries.clear()
	_clear_cells()
	_materials.clear()
	_weapons[0] = null
	_weapons[1] = null
	_weapon_cells[0] = -1
	_weapon_cells[1] = -1
	changed.emit()

# ==================================================================
# 使用
# ==================================================================

## 使用道具。target 是可选的「效果接收者」（通常是 player）。
## 返回 {"ok","consumed","message","effect"}
func use_item(id: String, target: Node = null) -> Dictionary:
	var res := {"ok": false, "consumed": false, "message": "", "effect": {}}
	if not data.has_item(id):
		res["message"] = "没有这个道具"
		return res
	if not has_item(id):
		res["message"] = "背包里没有%s" % data.get_name(id)
		return res

	var effect := data.get_effect(id)
	var msg := ""
	var applied := true
	match str(effect.get("kind", "")):
		"heal":
			var amount := int(effect.get("value", 0))
			if target != null and target.has_method("heal"):
				target.call("heal", amount)
				msg = "使用%s，回复 %d HP" % [data.get_name(id), amount]
			else:
				# 没有接收者时仍算使用成功（便于无 player 的测试）
				applied = target == null
				msg = "%s：回复 %d HP" % [data.get_name(id), amount]
		"stamina_full":
			if target != null and "stamina" in target:
				target.set("stamina", _target_max_stamina(target))
				msg = "使用%s，体力回满" % data.get_name(id)
			else:
				applied = target == null
				msg = "%s：体力回满" % data.get_name(id)
		"light":
			msg = "使用%s，照明 %d 秒" % [data.get_name(id), int(effect.get("seconds", 0))]
		"heal_cleanse":
			# 止血草：回血 + 清流血
			var hp_amount := int(effect.get("value", 1))
			if target != null and target.has_method("heal"):
				target.call("heal", hp_amount)
				if target.has_method("clear_bleed"):
					target.call("clear_bleed")
				elif "_bleed_timers" in target:
					var bt: Dictionary = target.get("_bleed_timers")
					for k in bt.keys():
						var tm = bt[k]
						if tm is Array:
							for one in tm:
								if is_instance_valid(one) and one is SceneTreeTimer:
									one.time_left = 0.0
					bt.clear()
				msg = "使用%s，回复 %d HP 并止血" % [data.get_name(id), hp_amount]
			else:
				applied = target == null
				msg = "%s：回复并止血" % data.get_name(id)
		"haste_rush":
			# 兴奋剂：限时攻速加成 + 之后受伤加重（代价）
			var speed_mult := float(effect.get("speed_mult", 1.3))
			var dur := float(effect.get("duration", 10.0))
			var vuln := float(effect.get("vulnerable_mult", 1.5))
			var vuln_dur := float(effect.get("vulnerable_duration", 5.0))
			if target != null and target.has_method("apply_haste"):
				target.call("apply_haste", speed_mult, dur, vuln, vuln_dur)
				msg = "使用%s，攻速 +%d%% 持续 %ds" % [
					data.get_name(id), int((speed_mult - 1.0) * 100.0), int(dur)]
			else:
				applied = target == null
				msg = "%s：攻速提升" % data.get_name(id)
		"untargetable":
			# 烟幕弹：限时内敌人无法锁定
			var secs := float(effect.get("seconds", 3.0))
			if target != null and target.has_method("apply_untargetable"):
				target.call("apply_untargetable", secs)
				msg = "使用%s，%d 秒内不会被锁定" % [data.get_name(id), int(secs)]
			else:
				applied = target == null
				msg = "%s：进入隐匿" % data.get_name(id)
		"weapon_damage_up":
			# 磨刀石：本场战斗武器伤害 +N
			var add := int(effect.get("value", 1))
			if target != null and target.has_method("add_temp_weapon_damage"):
				target.call("add_temp_weapon_damage", add)
				msg = "使用%s，武器伤害 +%d" % [data.get_name(id), add]
			else:
				applied = target == null
				msg = "%s：武器变利" % data.get_name(id)
		"damage_shield":
			# 护心镜：接下来 N 次受击减伤
			var charges := int(effect.get("charges", 3))
			var reduce := int(effect.get("value", 1))
			if target != null and target.has_method("apply_damage_shield"):
				target.call("apply_damage_shield", charges, reduce)
				msg = "使用%s，%d 次受击减 %d" % [data.get_name(id), charges, reduce]
			else:
				applied = target == null
				msg = "%s：获得护盾" % data.get_name(id)
		"revive_once":
			# 护符：死亡时自动复活一次
			if target != null and target.has_method("apply_revive_charm"):
				target.call("apply_revive_charm")
				msg = "使用%s，死亡时可复活一次" % data.get_name(id)
			else:
				applied = target == null
				msg = "%s：获得复活庇护" % data.get_name(id)
		_:
			# 功能道具（tool）：M1 只回报结果，不消耗
			msg = "使用%s（%s）" % [data.get_name(id), data.get_desc(id)]

	res["ok"] = applied
	res["message"] = msg
	res["effect"] = effect.duplicate(true)

	# 消耗品用完即消失；功能道具保留
	if applied and data.is_consumable(id):
		remove_item(id, 1)
		res["consumed"] = true
	item_used.emit(id, effect)
	changed.emit()
	return res

func _target_max_stamina(target: Node) -> float:
	if "MAX_STAMINA" in target:
		return float(target.get("MAX_STAMINA"))
	if "max_stamina" in target:
		return float(target.get("max_stamina"))
	return 100.0

## 按格子下标使用（UI 里 E 键用）
func use_slot(index: int, target: Node = null) -> Dictionary:
	var s := get_slot(index)
	if bool(s["empty"]):
		return {"ok": false, "consumed": false, "message": "格子是空的", "effect": {}}
	if bool(s["weapon"]):
		return {"ok": false, "consumed": false, "message": "这是武器，不能使用", "effect": {}}
	if not bool(s["head"]):
		return {"ok": false, "consumed": false, "message": "这是重物的第二格", "effect": {}}
	return use_item(str(s["id"]), target)

# ==================================================================
# 武器（占 2 格：主手 + 备用）
# ==================================================================

## 装备武器。slot: 0 主手 / 1 备用。背包满则 false。
func set_weapon(slot: int, weapon: Dictionary) -> bool:
	if slot < 0 or slot >= WEAPON_SLOTS:
		return false
	# 卸下
	if weapon.is_empty():
		var old := int(_weapon_cells[slot])
		if old >= 0 and old < _cells.size():
			_cells[old] = null
		_weapon_cells[slot] = -1
		_weapons[slot] = null
		weapons_changed.emit()
		changed.emit()
		return true
	# 换武器（原本就装着）→ 不额外吃格
	if int(_weapon_cells[slot]) >= 0:
		_weapons[slot] = weapon.duplicate(true)
		weapons_changed.emit()
		changed.emit()
		return true
	# 新装 → 占一格
	var idxs := _find_free_slots(1)
	if idxs.is_empty():
		add_failed.emit(str(weapon.get("id", "")), "背包已满，无法装备")
		return false
	var ci: int = idxs[0]
	_cells[ci] = {"weapon": true, "weapon_slot": slot}
	_weapon_cells[slot] = ci
	_weapons[slot] = weapon.duplicate(true)
	weapons_changed.emit()
	changed.emit()
	return true

func get_weapon(slot: int) -> Dictionary:
	if slot < 0 or slot >= WEAPON_SLOTS:
		return {}
	var w = _weapons[slot]
	return (w as Dictionary).duplicate(true) if w != null else {}

## 武器名列表（UI 右栏用），空位给空串
func get_weapon_names() -> Array[String]:
	var out: Array[String] = []
	for w in _weapons:
		out.append("" if w == null else str((w as Dictionary).get("name", "武器")))
	return out

## 武器所在格下标（-1 = 未装备）；UI 画「武」字用
func get_weapon_cell(slot: int) -> int:
	if slot < 0 or slot >= WEAPON_SLOTS:
		return -1
	return int(_weapon_cells[slot])

## 切换主手/备用（格子标记也要跟着换，否则 UI 会指错）
func switch_weapon() -> Dictionary:
	if _weapons[0] == null and _weapons[1] == null:
		return {}
	var tmp_w = _weapons[0]
	_weapons[0] = _weapons[1]
	_weapons[1] = tmp_w
	var tmp_c = int(_weapon_cells[0])
	_weapon_cells[0] = int(_weapon_cells[1])
	_weapon_cells[1] = tmp_c
	for k in WEAPON_SLOTS:
		var ci := int(_weapon_cells[k])
		if ci >= 0 and ci < _cells.size() and _cells[ci] != null:
			_cells[ci]["weapon_slot"] = k
	weapons_changed.emit()
	changed.emit()
	return get_weapon(0)

# ==================================================================
# 存档
# ==================================================================

func to_dict() -> Dictionary:
	return {
		"capacity": capacity,
		"items": get_items(),
		"materials": _materials.duplicate(),
		"weapons": [
			_weapons[0].duplicate(true) if _weapons[0] != null else {},
			_weapons[1].duplicate(true) if _weapons[1] != null else {},
		],
	}

func from_dict(d: Dictionary) -> void:
	clear()
	capacity = clampi(int(d.get("capacity", CAPACITY_DEFAULT)), 1, CAPACITY_MAX)
	_clear_cells()
	_weapons[0] = null
	_weapons[1] = null
	_weapon_cells[0] = -1
	_weapon_cells[1] = -1
	var items: Variant = d.get("items", [])
	if typeof(items) == TYPE_ARRAY:
		for row in (items as Array):
			if typeof(row) != TYPE_DICTIONARY:
				continue
			add_item(str(row.get("id", "")), int(row.get("count", 1)))
	var mats: Variant = d.get("materials", {})
	if typeof(mats) == TYPE_DICTIONARY:
		for k in (mats as Dictionary):
			_materials[str(k)] = int(mats[k])
	var ws: Variant = d.get("weapons", [])
	if typeof(ws) == TYPE_ARRAY:
		for i in mini(WEAPON_SLOTS, (ws as Array).size()):
			var w = ws[i]
			if typeof(w) == TYPE_DICTIONARY and not (w as Dictionary).is_empty():
				set_weapon(i, w)
	changed.emit()
