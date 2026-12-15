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
}

const ORDER := ["blade", "iron", "wind", "feather", "spring"]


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
