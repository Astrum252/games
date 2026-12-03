## 片段（Segment）：地点内的一段路，是路线生成的最小单位。
## 依据：docs/关卡与遭遇设计规格.md §3（片段规格）、§6.2（数据结构）
##
## 纯数据容器（RefCounted）：不进场景树、不会泄漏，供
##   run_generator.gd 生成 → area.gd 管理 → battle.gd 消费（to_level_config）。
extends RefCounted

## 片段类型（M1 只做这两种，见规格 §9）
const TYPE_COMBAT := "combat"
const TYPE_PICKUP := "pickup"

# ---- 成员变量集中声明 ----
var area_id: String = ""          # 所属地点 id（suburb / oldtown / mountain）
var area_name: String = ""        # 所属地点中文名（HUD 显示用）
var index: int = 0                # 地点内序号，0 起
var segment_type: String = TYPE_COMBAT
var template: String = ""         # 遭遇模板 id：E1-E4（战斗）/ P1-P3（拾取）
var done: bool = false
var enemies: Array = []           # [{type, name, kind, hp, damage, speed, guard_max}]
var elements: Dictionary = {}     # 场地元素数量：cover_solid / cover_low / trap_spike / mech_supply …
var hp_mult: float = 1.0          # 地点 HP 倍率（数值表 §2.3）
var damage_mult: float = 1.0      # 地点伤害倍率
var reward: String = ""           # 拾取奖励类型：weapon / item / material
var reward_count: Array = []      # 奖励数量区间 [min, max]
var layout_seed: int = 0          # 战场布置确定性种子（battle.gd 消费，同 seed 同布置）
var layout: String = "open"       # 战场布局：open（开阔）/ tight（狭窄）

func is_combat() -> bool:
	return segment_type == TYPE_COMBAT

func is_pickup() -> bool:
	return segment_type == TYPE_PICKUP

## 生成 battle.gd 能直接消费的关卡配置字典。
## 战斗片段 → victory=kill 且 kill_target = 敌人数（清完即胜）。
## 拾取片段 → 无敌人，victory=collect（battle 侧映射为「立即完成」的 M1 占位行为）。
func to_level_config() -> Dictionary:
	return {
		"source": "encounter",
		"id": "%s_s%d" % [area_id, index],
		"name": "%s · 第 %d 段" % [area_name, index + 1],
		"area_id": area_id,
		"area_name": area_name,
		"segment_index": index,
		"segment_type": segment_type,
		"template": template,
		"layout": layout,
		"layout_seed": layout_seed,
		"hp_mult": hp_mult,
		"damage_mult": damage_mult,
		"elements": elements.duplicate(true),
		"enemies": enemies.duplicate(true),
		"reward": reward,
		"reward_count": reward_count.duplicate(),
		"victory": "kill" if segment_type == TYPE_COMBAT else "collect",
		"kill_target": enemies.size(),
		"time_target": 0,
	}

## 存档用（字段与规格 §6.2 一致：type / template / done）
func to_dict() -> Dictionary:
	return {
		"area_id": area_id,
		"area_name": area_name,
		"index": index,
		"type": segment_type,
		"template": template,
		"done": done,
		"enemies": enemies.duplicate(true),
		"elements": elements.duplicate(true),
		"hp_mult": hp_mult,
		"damage_mult": damage_mult,
		"reward": reward,
		"reward_count": reward_count.duplicate(),
		"layout_seed": layout_seed,
		"layout": layout,
	}

func from_dict(d: Dictionary) -> void:
	area_id = str(d.get("area_id", ""))
	area_name = str(d.get("area_name", area_id))
	index = int(d.get("index", 0))
	segment_type = str(d.get("type", TYPE_COMBAT))
	template = str(d.get("template", ""))
	done = bool(d.get("done", false))
	hp_mult = float(d.get("hp_mult", 1.0))
	damage_mult = float(d.get("damage_mult", 1.0))
	reward = str(d.get("reward", ""))
	layout_seed = int(d.get("layout_seed", 0))
	layout = str(d.get("layout", "open"))
	enemies = _to_array(d.get("enemies", []))
	elements = _to_dict(d.get("elements", {}))
	reward_count = _to_array(d.get("reward_count", []))

func _to_array(v) -> Array:
	if typeof(v) == TYPE_ARRAY:
		return (v as Array).duplicate(true)
	return []

func _to_dict(v) -> Dictionary:
	if typeof(v) == TYPE_DICTIONARY:
		return (v as Dictionary).duplicate(true)
	return {}
