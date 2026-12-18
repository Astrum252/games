## 职业外观解析（美术第九轮）
##
## 设计书 §4.3.1：「职业要在**一眼可见**的层面区分开，不能只靠数值」，
## 并且约束为「低成本的像素层区分（换轮廓、换色、换武器造型），
## 不做四套完全独立的角色美术」。
##
## 之前的问题：四个职业在画面上**长得一模一样**。
## 战斗场景的 player.gd 虽然读职业，但据点(town)和营地(camp)的玩家节点是
## tscn 里直接写死 player_frames.tres 的 —— 玩家在据点里看不出自己选了谁。
##
## 这个脚本统一回答"当前该用哪套帧表"，供所有场景调用，
## 避免每个场景各写一份、然后漏掉其中一处。
extends RefCounted

const FALLBACK := "res://assets/sprites/chars2/player/player_frames.tres"

## profession_id → 素材目录名。用显式映射而不是字符串拼接，
## 因为素材目录是 prof_<id>，但将来若改了命名规则，这里只有一处要改。
const DIRS := {
	"nightwatch": "prof_nightwatch",
	"scavenger": "prof_scavenger",
	"medic": "prof_medic",
	"chronicler": "prof_chronicler",
}

## 当前职业的帧表路径。没选职业 / 素材缺失时返回通用 player（不返回空，
## 因为调用方拿空路径去 load 会得到 null，然后把角色变成隐形）。
static func frames_path(profession_id: String) -> String:
	if profession_id == "":
		return FALLBACK
	var dir: String = DIRS.get(profession_id, "")
	if dir == "":
		return FALLBACK
	var p := "res://assets/sprites/chars2/%s/%s_frames.tres" % [dir, dir]
	if not ResourceLoader.exists(p):
		return FALLBACK
	return p

## 从 GameState 自动取当前职业。场景里直接调这个，不用自己找节点。
static func frames_path_from_state(tree: SceneTree) -> String:
	if tree == null:
		return FALLBACK
	var gs := tree.root.get_node_or_null("GameState")
	if gs == null:
		return FALLBACK
	return frames_path(str(gs.get("profession_id")))

## 职业标志色（UI 高亮 / 职业专属特效用，设计书 §4.3.1「主色调」一栏）
const COLORS := {
	"nightwatch": Color(0.56, 0.82, 1.0, 1.0),    # 冷蓝
	"scavenger": Color(1.0, 0.82, 0.48, 1.0),     # 土黄
	"medic": Color(0.49, 0.94, 0.69, 1.0),        # 青绿
	"chronicler": Color(0.88, 0.55, 1.0, 1.0),    # 深紫
}

static func accent_color(profession_id: String) -> Color:
	return COLORS.get(profession_id, Color(0.4, 0.988, 0.945, 1.0))

## 职业简称（据点 HUD / 结局面板用）
static func short_name(profession_id: String) -> String:
	match profession_id:
		"nightwatch": return "守夜人"
		"scavenger": return "拾荒者"
		"medic": return "医者"
		"chronicler": return "铭记者"
		_: return ""
