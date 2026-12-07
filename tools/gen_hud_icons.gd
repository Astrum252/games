## 生成 HUD 用的心形图标（满心 / 空心）
## 用法：Godot --headless --path D:\works\games --script res://tools/gen_hud_icons.gd
##
## 为什么不用 ♥ 字符：font_util 的微软雅黑 has_char("♥") == false，
## 画出来是空的。所以自己画 8×7 像素心，与整个项目的像素风一致。
extends SceneTree

const W := 8
const H := 8

## 填充图案（1=实心）
const HEART := [
	"01100110",
	"11111111",
	"11111111",
	"11111111",
	"01111110",
	"00111100",
	"00011000",
	"00000000",
]

const OUT := "res://assets/sprites/ui/%s.png"


func _initialize() -> void:
	# 满心：亮红 + 深色描边
	_make(Color("#ff4a5a"), Color("#2a0a0e"), "heart_full")
	# 空心：只有描边，内部透明
	_make(Color(0, 0, 0, 0), Color("#5a3a40"), "heart_empty")
	print("完成。记得 --import")
	quit()


func _make(fill: Color, edge: Color, name: String) -> void:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	for y in H:
		var row: String = HEART[y]
		for x in W:
			if row[x] != "1":
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# 判断是否为边缘像素：四周有任何一个是空的 → 边缘
			var is_edge := false
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx < 0 or nx >= W or ny < 0 or ny >= H:
					is_edge = true
				elif (HEART[ny] as String)[nx] != "1":
					is_edge = true
			img.set_pixel(x, y, edge if is_edge else fill)
	img.save_png(OUT % name)
	print("  ", name, " -> ", OUT % name)
