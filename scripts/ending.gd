## 结局判定（设计书 §1.7，美术第七轮新增）
##
## 【设计原则（设计书明确要求）】
##   · 最好结局不是"数值最高自动获得"，而是"达成特定目标才解锁"
##   · 荣誉**不作为**最好结局门槛（否则变成"刷荣誉"），只作为隐藏结局条件
##   · 金钱**不作为**门槛
##   · 条件必须玩家能理解 —— 游戏内要能看出来"我还差什么"，不能是暗箱
##
## 所以这个脚本的核心不只是判定，还有 explain()：把"还差什么"用人话说出来，
## 让结局面板能直接显示，玩家不用查攻略。
##
## 四种结局：
##   最好（best）    完成核心目标：救下林 + 走完六个地点
##   普通（normal）  走完主线但没救下林
##   坏（bad）       关键人物死亡 / 主线失败（死在半路）
##   隐藏（hidden）  高荣誉 + 走完全程（荣誉只在这里起作用）
extends RefCounted

const GameStateScript := preload("res://scripts/game_state.gd")

const BEST := "best"
const NORMAL := "normal"
const BAD := "bad"
const HIDDEN := "hidden"

## 结局中文名
const NAMES := {
	BEST: "余烬重燃",
	NORMAL: "长夜行尽",
	BAD: "无声的雪",
	HIDDEN: "记名之人",
}

const DESCS := {
	BEST: "你把她带回来了。火还在烧，这一次不是靠运气。",
	NORMAL: "你走到了最后，但那盏灯是你一个人点着的。",
	BAD: "路没有走完。有人会在原地等很久。",
	HIDDEN: "没有人记得你做了什么。你记下了所有人。",
}

## 最好结局的硬条件（玩家能理解、能自查）
## 设计书要求"明确目标"，所以这里只有两条，不含任何数值门槛：
##   1. 救下林（角色线完成）
##   2. 走完全部六个地点
const BEST_QUEST := "lin_rescued"

## 隐藏结局：高荣誉 + 走完全程（荣誉只在这里起作用）
const HIDDEN_HONOR := 60

var _gs: Node = null

func _init(gs: Node = null) -> void:
	_gs = gs

func _state() -> Node:
	if _gs != null and is_instance_valid(_gs):
		return _gs
	return Engine.get_main_loop().root.get_node_or_null("GameState") if Engine.get_main_loop() != null else null

## 判定当前应当得到哪个结局。
## finished = 是否走完了全程（主线是否完成）
func evaluate(finished: bool = true) -> String:
	var gs := _state()
	if gs == null:
		return BAD
	# 主线没走完 → 坏结局（死在半路 / 放弃）
	if not finished:
		return BAD
	var flags: Dictionary = gs.get("ending_flags")
	var honor := int(gs.get("honor"))
	var quests: Array = gs.get("quests_done")
	var areas: Array = gs.get("cleared_levels")
	# 最好结局优先：它是"达成明确目标"换来的，荣誉不能抢走它。
	# 设计书 §1.7 明确「荣誉不作为最好结局的门槛」—— 高荣誉也不该把
	# 最好结局替换成隐藏结局，否则玩家救下了林却因为荣誉太高拿到别的结局，
	# 就是"刷荣誉反而亏"的荒谬结果。
	if bool(flags.get(BEST_QUEST, false)) and _all_areas_cleared(areas):
		return BEST
	# 隐藏结局：走完全程 + 荣誉达标，且**没达成**最好结局（作为替代的彩蛋）
	if honor >= HIDDEN_HONOR and _all_areas_cleared(areas):
		return HIDDEN
	return NORMAL

## 是否走完了全部六个地点
func _all_areas_cleared(cleared: Array) -> bool:
	var need := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
	for a in need:
		if not (a in cleared):
			return false
	return true

## 名字 / 描述
func ending_name(id: String) -> String:
	return str(NAMES.get(id, "未知"))

func ending_desc(id: String) -> String:
	return str(DESCS.get(id, ""))

## 【关键】把"还差什么"用人话讲出来 —— 设计书禁止暗箱
## 返回若干条提示；空数组 = 当前条件已满足最好结局。
func explain() -> Array:
	var gs := _state()
	var out: Array = []
	if gs == null:
		return ["状态不可用"]
	var flags: Dictionary = gs.get("ending_flags")
	var areas: Array = gs.get("cleared_levels")
	if not bool(flags.get(BEST_QUEST, false)):
		out.append("还没救下林")
	var need := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
	var missing: Array = []
	for a in need:
		if not (a in areas):
			missing.append(a)
	if not missing.is_empty():
		out.append("还有 %d 个地点没走完" % missing.size())
	return out

## 距离隐藏结局还差多少荣誉（用于给硬核玩家的暗示，可选显示）
func hidden_honor_gap() -> int:
	var gs := _state()
	if gs == null:
		return HIDDEN_HONOR
	return maxi(0, HIDDEN_HONOR - int(gs.get("honor")))
