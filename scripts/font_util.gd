## 字体工具：解决 Godot 内置 fallback 字体不含 CJK 的问题（设计书 §2.7）
## 优先用系统字体（Windows 下 Microsoft YaHei / SimHei），回退到 fallback
extends RefCounted

static var _cached: Font = null

const CANDIDATES := [
	"Microsoft YaHei",
	"Microsoft YaHei UI",
	"SimHei",
	"SimSun",
	"Noto Sans CJK SC",
	"Source Han Sans SC",
]

static func get_font() -> Font:
	if _cached != null:
		return _cached

	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(CANDIDATES)
	sys.allow_system_fallback = true
	sys.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED

	# 验证是否真的含中文字形，否则回退
	if sys.has_char("掩".unicode_at(0)):
		_cached = sys
		return _cached

	push_warning("系统字体缺中文字形，场景元素标注可能显示为空白")
	_cached = ThemeDB.fallback_font
	return _cached

static func has_cjk() -> bool:
	var f := get_font()
	return f != null and f.has_char("掩".unicode_at(0))
