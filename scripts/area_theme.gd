## 地点色板系统（美术规划书 §3.5 / §6.4）
## 六地点各一套独立色板；地点色板只影响环境，不影响战斗信号。
## 战斗信号颜色绝对固定（见 BATTLE_SIGNALS），不参与任何地点派生。
class_name AreaTheme
extends RefCounted

## 六地点色板（美术规划书 §3.5）
## base=主色（地面基调），accent=辅色（剪影/地标），name=中文名
const THEMES := {
	"suburb": {
		"base": Color("#8a7350"),    # 土黄：荒芜、开阔
		"accent": Color("#6b7c4a"),  # 枯草绿
		"name": "城郊",
	},
	"oldtown": {
		"base": Color("#7a4a3a"),    # 砖红：破败、拥挤
		"accent": Color("#5a5550"),  # 石灰灰
		"name": "旧城",
	},
	"ferry": {
		"base": Color("#3a5f6b"),    # 水青：潮湿、开阔
		"accent": Color("#6b5440"),  # 木褐
		"name": "渡口",
	},
	"farside": {
		"base": Color("#4a4055"),    # 冷紫：敌意、压抑
		"accent": Color("#3a4a3a"),  # 暗绿
		"name": "对岸",
	},
	"mountain": {
		"base": Color("#555550"),    # 岩灰：险峻、高冷
		"accent": Color("#3a4a5a"),  # 冷蓝
		"name": "山道",
	},
	"home": {
		"base": Color("#8a6030"),    # 暖橙：温暖、遥远
		"accent": Color("#a08040"),  # 暖黄
		"name": "家",
	},
}

## 战斗信号颜色（绝对固定，不随地点变化）——美术规划书 §3.5 §6.4
## 橙=可格挡 / 紫=须闪避 / 红=危险 / 青=玩家·高亮（对应 #66fcf1）
const BATTLE_SIGNALS := {
	"blockable": Color("#ff9f40"),
	"unblockable": Color("#d940f2"),
	"danger": Color("#ff5a5f"),
	"player": Color("#66fcf1"),
}

## 取地点主题（未知 id 回退 suburb）
static func get_theme(area_id: String) -> Dictionary:
	return THEMES.get(area_id, THEMES["suburb"])

## 从主色派生各层颜色
## role: "far" | "mid" | "near" | "dark" | "light" | "outline" | "accent" | "horizon"
static func derive(area_id: String, role: String) -> Color:
	var theme: Dictionary = get_theme(area_id)
	var base: Color = theme["base"]
	match role:
		"far":     return base.darkened(0.62)          # 远景天空：最暗
		"mid":     return base.darkened(0.38)          # 中景剪影：中间
		"near":    return base.darkened(0.10)          # 近景地面：最亮
		"dark":    return base.darkened(0.45)          # 暗面
		"light":   return base.lightened(0.22)         # 亮面
		"outline": return base.darkened(0.78)          # 轮廓
		"horizon": return base.lightened(0.18)         # 地平线亮线
		"accent":  return theme["accent"]              # 辅色（剪影/地标）
	return base

## 强调色（用于环境高亮；不用于战斗信号）
static func get_accent(area_id: String) -> Color:
	return get_theme(area_id)["accent"]

## 地点中文名（未知 id 回退主城郊）
static func get_name(area_id: String) -> String:
	return str(get_theme(area_id)["name"])

## 取固定战斗信号色（提供统一入口，强调这些颜色不受地点影响）
static func signal_color(key: String) -> Color:
	return BATTLE_SIGNALS.get(key, BATTLE_SIGNALS["player"])
