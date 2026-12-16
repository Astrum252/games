## 祝福数据（肉鸽局内 build：战斗胜利后三选一，本局有效，死亡/结束清空）
## 纯静态数据 + 工具函数，不依赖场景树。
extends RefCounted

## 每项：name 名称 / glyph 单字徽记 / desc 效果说明 / color 主色 / max_stacks 最多叠加 / key 效果键
const BOONS := {
	"blade": {
		"name": "刃锋", "glyph": "刃", "desc": "近战伤害 +1", "color": Color(0.93, 0.77, 0.47, 1.0),
		"max_stacks": 3,
	},
	"iron": {
		"name": "铁骨", "glyph": "骨", "desc": "生命上限 +1，并回复 1 点", "color": Color(0.86, 0.55, 0.42, 1.0),
		"max_stacks": 3,
	},
	"wind": {
		"name": "疾风", "glyph": "风", "desc": "攻击速度 +15%", "color": Color(0.62, 0.86, 0.82, 1.0),
		"max_stacks": 3,
	},
	"feather": {
		"name": "轻身", "glyph": "羽", "desc": "移动速度 +10%", "color": Color(0.78, 0.82, 0.70, 1.0),
		"max_stacks": 3,
	},
	"spring": {
		"name": "回春", "glyph": "春", "desc": "连击 ≥3 时持续回血（每层更快）", "color": Color(0.60, 0.84, 0.55, 1.0),
		"max_stacks": 2,
	},
	# ---- 2026-12-16 机制型祝福（借鉴成熟肉鸽：让 build 不只堆数字，而是改打法）----
	"execution": {
		"name": "断头台", "glyph": "断", "desc": "处决回复 1 生命/层，并回体力", "color": Color(0.86, 0.42, 0.36, 1.0),
		"max_stacks": 2, "kind": "mech",
	},
	"riposte": {
		"name": "反刃", "glyph": "反", "desc": "完美格挡反伤 +1/层", "color": Color(0.96, 0.74, 0.36, 1.0),
		"max_stacks": 2, "kind": "mech",
	},
	"charge": {
		"name": "碾石", "glyph": "碾", "desc": "蓄力重击伤害 +25%/层", "color": Color(0.72, 0.62, 0.52, 1.0),
		"max_stacks": 2, "kind": "mech",
	},
	"dash": {
		"name": "掠影", "glyph": "掠", "desc": "冲刺擦过的敌人受 2 伤/层", "color": Color(0.55, 0.82, 0.90, 1.0),
		"max_stacks": 2, "kind": "mech",
	},
	"combo": {
		"name": "叠浪", "glyph": "浪", "desc": "每 5 连击 近战伤害 +1（至多+3）", "color": Color(0.90, 0.66, 0.78, 1.0),
		"max_stacks": 2, "kind": "mech",
	},
}

const ORDER := ["blade", "iron", "wind", "feather", "spring",
	"execution", "riposte", "charge", "dash", "combo"]

## 祝福类别：属性 / 机制（机制型在 UI 上会多一个小标记，抽取时也略少一些）
const KIND_ATTR := ["blade", "iron", "wind", "feather", "spring"]
const KIND_MECH := ["execution", "riposte", "charge", "dash", "combo"]


static func get_boon(id: String) -> Dictionary:
	if BOONS.has(id):
		return (BOONS[id] as Dictionary).duplicate(true)
	return {}

static func max_stacks(id: String) -> int:
	return int((BOONS.get(id, {}) as Dictionary).get("max_stacks", 1))

## 从可选池（未达叠加上限的）随机抽 count 个不重复的祝福；不足时返回较少的数量。
static func roll_choices(owned: Dictionary, count: int = 3, rng: RandomNumberGenerator = null) -> Array:
	var pool: Array = []
	for id in ORDER:
		if int(owned.get(id, 0)) < max_stacks(id):
			pool.append(id)
	var out: Array = []
	var r := rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	while out.size() < count and not pool.is_empty():
		var idx := r.randi_range(0, pool.size() - 1)
		var id := str(pool[idx])
		pool.remove_at(idx)
		var b: Dictionary = (BOONS[id] as Dictionary).duplicate(true)
		b["id"] = id
		b["stacks"] = int(owned.get(id, 0))
		out.append(b)
	return out

## 生成 "刃锋×1 疾风×2" 的摘要（没祝福返回空串）
static func format_summary(owned: Dictionary) -> String:
	var parts: Array = []
	for id in ORDER:
		var n := int(owned.get(id, 0))
		if n > 0:
			parts.append("%s×%d" % [str((BOONS[id] as Dictionary).get("name", id)), n])
	return " ".join(parts)

## 是否机制型祝福
static func is_mech(id: String) -> bool:
	return (BOONS.get(id, {}) as Dictionary).get("kind", "attr") == "mech"
