## 挑战变体（设计书 §3.4）
##
## 设计书原文：
##   「通关后解锁**地点的挑战变体**，用规则改动换复玩时长，成本极低」
##
##   | 变体类型 | 例                                        | 成本           |
##   |---------|-------------------------------------------|----------------|
##   | 限制条件 | 限时 / 无伤 / 禁用技能 / 禁用格挡 / 不得拔武器 | 极低（改规则参数）|
##   | 强化敌人 | 敌人 HP/伤害提升、攻击频率加快                | 极低           |
##   | 稀疏资源 | 无补给点、体力上限降低                        | 低             |
##   | 特殊规则 | 只能用某职业、必须不被发现                    | 低             |
##
##   定位：这是给想再玩一遍的玩家准备的，**不是必玩内容**。不做排行榜、不做强制。
##
## 实现原则（这条很重要）：
##   变体**只改参数**，不改战斗逻辑。设计书说"成本极低（改规则参数）"就是这个意思。
##   所以这里全部是"往一个字典里塞倍率"，battle/player 读这个字典。
##   这样加一个变体是加一行数据，不是改一套代码。
##
## 设计约束：
##   · 不做排行榜、不做强制 —— 所以变体是**可选**的，不选就是普通局
##   · 变体必须**有代价也有回报**（比如限时变体敌人更弱但时间紧），
##     否则"挑战"就变成了单纯的自虐
extends RefCounted

## 变体定义。
## effects 字段是给 battle/player 读的参数倍率；缺省 = 1.0 / 不启用。
const VARIANTS := {
	"none": {
		"name": "标准",
		"desc": "不作任何限制",
		"effects": {},
		"unlock": "",
	},
	"timed": {
		"name": "限时",
		"desc": "总时长压缩三成。敌人少一些，但你没时间磨",
		"effects": {
			"time_mult": 0.7,
			"enemy_hp_mult": 0.85,
		},
		"unlock": "any_clear",
	},
	"no_block": {
		"name": "禁格挡",
		"desc": "格挡键失效。只能闪，只能躲",
		"effects": {
			"block_disabled": 1.0,
			"enemy_damage_mult": 0.8,
		},
		"unlock": "any_clear",
	},
	"no_skill": {
		"name": "禁技能",
		"desc": "职业技能封了。你只能靠自己",
		"effects": {
			"skill_disabled": 1.0,
			"stamina_max_mult": 1.3,
		},
		"unlock": "any_clear",
	},
	"elite": {
		"name": "强敌",
		"desc": "敌人更硬更痛，但给的也多",
		"effects": {
			"enemy_hp_mult": 1.5,
			"enemy_damage_mult": 1.3,
			"reward_mult": 2.0,
		},
		"unlock": "any_clear",
	},
	"sparse": {
		"name": "缺补给",
		"desc": "场上没有补给点，体力上限压低",
		"effects": {
			"no_supply": 1.0,
			"stamina_max_mult": 0.7,
			"reward_mult": 1.5,
		},
		"unlock": "any_clear",
	},
	"unseen": {
		"name": "不被发现",
		"desc": "被敌人看见超过三次就算失败",
		"effects": {
			"detect_limit": 3.0,
			"enemy_speed_mult": 0.85,
		},
		"unlock": "any_clear",
	},
	"single_weapon": {
		"name": "不换武器",
		"desc": "整局只用第一把武器。伤害略高",
		"effects": {
			"weapon_lock": 1.0,
			"damage_mult": 1.2,
		},
		"unlock": "any_clear",
	},
}

## 全部变体 id（按 UI 展示顺序）
const ORDER := ["none", "timed", "no_block", "no_skill", "elite", "sparse", "unseen", "single_weapon"]

## 解锁条件说明（给 UI 显示"为什么这个还没解锁"）
const UNLOCK_HINT := {
	"any_clear": "通关任意地点后解锁",
}

static func get_variant(id: String) -> Dictionary:
	return (VARIANTS.get(id, {}) as Dictionary).duplicate(true)

static func display_name(id: String) -> String:
	return str(get_variant(id).get("name", ""))

## 该变体是否已解锁。
## 设计书说"通关后解锁" —— 所以至少清过一个地点才算解锁。
static func is_unlocked(id: String, gs: Node) -> bool:
	if id == "none":
		return true
	var v := get_variant(id)
	if v.is_empty():
		return false
	var need := str(v.get("unlock", ""))
	if need == "":
		return true
	if gs == null:
		return false
	var cleared = gs.get("cleared_levels")
	if cleared == null:
		return false
	return (cleared as Array).size() > 0

## 给 UI 用的可选列表：只有已解锁的
## 给 UI 用的可选列表。
## 【关键】choice_panel 硬上限 4 项（MAX_CHOICES），超出的会被静默丢弃。
## 8 个变体不能一次塞进去，所以要分页。page 从 0 开始。
static func unlocked_options(gs: Node, page: int = 0, per_page: int = 4) -> Array:
	var avail: Array = []
	for id in ORDER:
		if not is_unlocked(str(id), gs):
			continue
		var v := get_variant(str(id))
		v["id"] = str(id)
		v["text"] = "%s　—　%s" % [str(v.get("name", "")), str(v.get("desc", ""))]
		avail.append(v)
	var start := page * per_page
	if start >= avail.size():
		return []
	return avail.slice(start, mini(start + per_page, avail.size()))

## 总页数（UI 显示"1/2"用）
static func page_count(gs: Node, per_page: int = 4) -> int:
	var n := 0
	for id in ORDER:
		if is_unlocked(str(id), gs):
			n += 1
	return maxi(1, int(ceil(float(n) / float(per_page))))

## 取某个效果倍率（缺省 1.0）。battle/player 用这个读参数。
static func effect(id: String, key: String, default_value: float = 1.0) -> float:
	var v := get_variant(id)
	var e: Dictionary = v.get("effects", {})
	if not e.has(key):
		return default_value
	return float(e.get(key, default_value))

## 该变体是否启用了某个开关型效果（如 block_disabled）
static func flag(id: String, key: String) -> bool:
	return effect(id, key, 0.0) > 0.5
