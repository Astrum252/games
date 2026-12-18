## 职业专属解法（美术第八轮）
##
## 设计书 §2.4.1 要求「每个职业有 1–2 条专属解法，别的职业走不通」。
## 第七轮把数据和方法（profession.unique_solution）备好了，但**战斗里从没消费过** ——
## 也就是说四个职业在玩法上完全一样，只是名字不同。
##
## 这里把四条解法真正接进战斗：
##   守夜人（nightwatch）  intimidate —— 对低阶杂兵按 E 喝止，直接吓退（跳过战斗）
##   拾荒者（scavenger）   shortcut   —— 拆解场景机关，立刻开门（不用等开关轮转）
##   医者（medic）         recruit    —— 救治倒地敌人，把他变成盟友（少一个敌人，多一个帮手）
##   铭记者（chronicler）  weakness   —— 精英战看破弱点，显示提示并降低其格挡
##
## 设计取舍：
##   · 全部复用既有 E 交互入口，不新增按键（玩家不用学新操作）
##   · 每条解法都有次数限制或条件限制，否则"跳过战斗"会让游戏失去意义
##   · 用不了的时候要明确告诉玩家"你不是这行的人"，而不是默默没反应
extends RefCounted

const ProfessionScript := preload("res://scripts/profession.gd")

## 每局每职业的解法次数上限（硬约束：解法是"多一条路"，不是"万能钥匙"）
const MAX_USES := {
	"intimidate": 1,
	"shortcut": 2,
	"recruit": 2,
	"weakness": 1,
}

var _used: Dictionary = {}          # solution_kind -> 已用次数
var _prof: RefCounted = null
var _profession_id := ""

func _init() -> void:
	_prof = ProfessionScript.new()
	_prof.call("load_data")

## 每局开始时重置次数（由 battle.gd 调）
func reset_run(profession_id: String = "") -> void:
	_used.clear()
	_profession_id = profession_id

func set_profession(id: String) -> void:
	_profession_id = id

func profession_id() -> String:
	return _profession_id

## 当前职业能否用某条解法（数量 + 次数都够）
func can_use(kind: String) -> bool:
	if _profession_id == "":
		return false
	if not bool(_prof.call("unique_solution", _profession_id, kind)):
		return false
	var limit := int(MAX_USES.get(kind, 1))
	return int(_used.get(kind, 0)) < limit

## 记录一次使用
func mark_used(kind: String) -> void:
	_used[kind] = int(_used.get(kind, 0)) + 1

func remaining(kind: String) -> int:
	return maxi(0, int(MAX_USES.get(kind, 1)) - int(_used.get(kind, 0)))

## 给玩家看的提示文案：能用时说明怎么用，不能用时说清为什么
func hint_for(kind: String) -> String:
	var ok := bool(_prof.call("unique_solution", _profession_id, kind))
	if not ok:
		return ""
	if remaining(kind) <= 0:
		return "（这招已经用过了）"
	match kind:
		"intimidate": return "[E] 喝止他"
		"shortcut": return "[E] 拆开它"
		"recruit": return "[E] 救治他"
		"weakness": return "[E] 看破弱点"
		_: return "[E] 用你的老本行"

## 解法名（结算/提示用）
func name_of(kind: String) -> String:
	match kind:
		"intimidate": return "喝止"
		"shortcut": return "拆解"
		"recruit": return "救治"
		"weakness": return "看破"
		_: return "解法"

# ------------------------------------------------------------------
# 各解法的具体效果（由 battle.gd 调用，本模块只管状态与文案）
# ------------------------------------------------------------------

## 守夜人喝止：该敌人是否可被喝止（低阶杂兵，精英/自爆/治疗不可）
func can_intimidate(enemy: Node) -> bool:
	if not can_use("intimidate"):
		return false
	if enemy == null or not is_instance_valid(enemy):
		return false
	# 只对低阶杂兵有效：血少的、非精英
	var hp := int(enemy.get("max_hp"))
	if hp >= 10:
		return false
	var kind := str(enemy.get("kind"))
	if kind == "bomber" or kind == "healer":
		return false
	return true

## 铭记者看破：精英才有弱点可看
func can_break_weakness(enemy: Node) -> bool:
	if not can_use("weakness"):
		return false
	if enemy == null or not is_instance_valid(enemy):
		return false
	return int(enemy.get("max_hp")) >= 10

## 医者救治：必须是"倒地"状态的敌人（破防且血量低），不能救满血的
func can_recruit(enemy: Node) -> bool:
	if not can_use("recruit"):
		return false
	if enemy == null or not is_instance_valid(enemy):
		return false
	var hp := int(enemy.get("hp"))
	if hp <= 0 or hp > 2:
		return false
	var kind := str(enemy.get("kind"))
	return kind != "bomber"          # 引信点着了没法救

## 拾荒者拆解：场景里必须有可拆的机关
func can_disassemble(mechanism: Node) -> bool:
	if not can_use("shortcut"):
		return false
	return mechanism != null and is_instance_valid(mechanism)
