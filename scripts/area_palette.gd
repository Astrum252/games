## 地点色板兼容层（保留旧接口，内部统一转发到美术规划书 §3.5 的 AreaTheme）
## 旧代码里用 Palette.get_palette / bg_color / grid_color / cover_color 的调用无需改动。
##
## 注意：常量不能命名为 Theme —— Godot 有同名内置类，会报
##       "The member 'Theme' shadows a native class"。故用 AreaThemeRef。
extends RefCounted

const AreaThemeRef := preload("res://scripts/area_theme.gd")

const DEFAULT_BASE := Color(0.043, 0.047, 0.063, 1.0)
const DEFAULT_ACCENT := Color(0.122, 0.157, 0.200, 1.0)

static func get_palette(area_id: String) -> Dictionary:
	var t: Dictionary = AreaThemeRef.get_theme(area_id)
	return {
		"name": str(t.get("name", "未知")),
		"base": t.get("base", DEFAULT_BASE),
		"accent": t.get("accent", DEFAULT_ACCENT),
	}

static func bg_color(area_id: String) -> Color:
	return AreaThemeRef.derive(area_id, "far")

static func grid_color(area_id: String) -> Color:
	var t: Dictionary = AreaThemeRef.get_theme(area_id)
	var base: Color = t.get("base", DEFAULT_BASE)
	return base.darkened(0.55)

static func cover_color(area_id: String) -> Color:
	return AreaThemeRef.get_accent(area_id).lightened(0.12)
