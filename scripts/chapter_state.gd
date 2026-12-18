## 章节与视觉状态（美术第九轮，设计书 §4.3.2）
##
## 设计书原文：
##   「章节推进要有可见的世界变化：同一据点在后期章节应有新设施、新居民、旧物移位」
##   「场景复用时的状态差异必须明显 —— 光照、破损度、占据者、色调都要让玩家
##     立刻认出"这里变了"」
##   「这是手工章节制相对随机生成的最大视觉优势，要充分利用」
##
## 现状问题：据点永远是同一张图、同一个色调。玩家打了三章回来，
## 视觉上毫无变化 —— 等于把章节制最大的优势浪费掉了。
##
## 这里的做法（刻意保守，符合设计书 §1.8 规模红线）：
##   · 章节**不是**新关卡，只是"据点当前处于哪一段"的编号 1~4
##   · 每章只改三样低成本的东西：整体色调（黄昏→深夜→黎明）、
##     火堆亮度、以及几处"世界变化"标记（新设施/旧物移位）
##   · 不做新地图，不换布局 —— 设计书要求的是"一眼认出变了"，不是"重做一张图"
extends RefCounted

## 章节推进依据：通关的关卡数（每通 2 个地点 = 推进一章）。
## 用 cleared_levels 而不是"玩了多久"，因为章节必须是玩家的**进度**，
## 不是时钟 —— 玩家挂在据点不动不该自动进下一章。
const AREAS_PER_CHAPTER := 2
const MAX_CHAPTER := 4

const CHAPTER_NAMES := {
	1: "第一章 · 余烬",
	2: "第二章 · 长夜",
	3: "第三章 · 霜降",
	4: "第四章 · 破晓",
}

## 每章的视觉参数。色调是"整体氛围"，灯光是"火堆还旺不旺"，
## change_marks 是"据点里多了/少了什么东西"的文案（配合 world_art 画具体物件）。
const CHAPTER_LOOKS := {
	1: {
		"tint": Color(1.0, 1.0, 1.0, 1.0),          # 中性，不染色
		"fire_strength": 1.0,
		"fire_radius": 1.0,
		"night_amount": 0.0,
		"change_marks": [],
	},
	2: {
		"tint": Color(0.94, 0.95, 1.0, 1.0),        # 略冷
		"fire_strength": 0.88,
		"fire_radius": 0.94,
		"night_amount": 0.18,
		# 顺序必须与 world_art._draw_chapter_marks 的插槽一致：
		# 0=帐篷 1=柴堆 2=灯 3=石碑
		"change_marks": ["新搭了一顶帐篷", "墙边多了几捆柴"],
	},
	3: {
		"tint": Color(0.82, 0.87, 1.0, 1.0),        # 明显偏冷
		"fire_strength": 0.72,
		"fire_radius": 0.86,
		"night_amount": 0.38,
		"change_marks": ["新搭了一顶帐篷", "墙边多了几捆柴", "门口挂起了一盏灯"],
	},
	4: {
		"tint": Color(1.06, 1.0, 0.9, 1.0),         # 回暖偏金（黎明）
		"fire_strength": 1.15,
		"fire_radius": 1.1,
		"night_amount": 0.06,
		"change_marks": ["新搭了一顶帐篷", "墙边多了几捆柴", "门口挂起了一盏灯",
			"广场中央竖起一块记名的石碑"],
	},
}

## 当前章节（1~MAX_CHAPTER）。cleared: GameState.cleared_levels
static func chapter_of(cleared: Array) -> int:
	var n := 1 + int(cleared.size() / AREAS_PER_CHAPTER)
	return clampi(n, 1, MAX_CHAPTER)

static func chapter_name(ch: int) -> String:
	return str(CHAPTER_NAMES.get(clampi(ch, 1, MAX_CHAPTER), "第一章 · 余烬"))

## 当前章节的视觉参数
static func look_of(ch: int) -> Dictionary:
	return (CHAPTER_LOOKS.get(clampi(ch, 1, MAX_CHAPTER), CHAPTER_LOOKS[1]) as Dictionary).duplicate(true)

## 到下一章还差几个地点（给玩家"进度感"，也让章节不是黑箱）
static func to_next_chapter(cleared: Array) -> int:
	var ch := chapter_of(cleared)
	if ch >= MAX_CHAPTER:
		return 0
	var need := ch * AREAS_PER_CHAPTER
	return maxi(0, need - cleared.size())

## 本章新出现的变化标记（相对上一章"新增"的那几条）。
## 用途：刚进新章时弹一句"这里变了"，比一直显示所有标记更有冲击力。
static func new_marks(ch: int) -> Array:
	var cur: Array = look_of(ch).get("change_marks", [])
	var prev: Array = look_of(ch - 1).get("change_marks", []) if ch > 1 else []
	var out: Array = []
	for m in cur:
		if not (m in prev):
			out.append(m)
	return out

## 所有累计的标记（世界里"到现在为止发生过什么"）
static func all_marks(ch: int) -> Array:
	return look_of(ch).get("change_marks", [])
