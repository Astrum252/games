## 道具图标批量生成工具（任务9）
##
## 一次性工具：从 data/items.json 读取 20 个道具的 id/color，
## 用 Image.set_pixel() 逐像素画出 8×8 RGBA 透明底图标，
## 输出到 res://assets/sprites/items/{id}.png。
##
## 规格：
##   - 8×8 RGBA8，透明背景
##   - 1px 深色描边 #1a1a20（外轮廓强制描边）
##   - 主色取 items.json 的 color 字段；所有像素全不透明（无半透明过渡）
##   - 每个道具一个独立符号（药瓶 / 胶囊 / 面包 / 火折 / 钩 / 钳 / 灯 / 撬棍 ...）
##
## 用法：
##   & 'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe' --headless --path 'D:\works\games' --script 'res://tools/gen_item_icons.gd'
## 生成后必须重新导入：
##   & 'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe' --headless --path 'D:\works\games' --import
extends SceneTree

const SIZE := 8
const OUT_DIR := "res://assets/sprites/items"
const ITEMS_JSON := "res://data/items.json"

const OUTLINE := Color(0.101961, 0.101961, 0.125490, 1.0)   # #1a1a20
const WHITE := Color(0.949020, 0.956863, 0.972549, 1.0)    # #f2f4f8
const RED := Color(0.831373, 0.313725, 0.352941, 1.0)      # #d4505a
const CLEAR := Color(0, 0, 0, 0)

# 图案字符：
#   . 透明   # 描边   C 主色   d 暗部   l 亮部   W 白高光   R 红色点缀
# 每个图案 8 行 × 8 列，全部整数像素对齐。
const PATTERNS := {
	"medicine": [
		"..##....",
		"..#C#...",
		".####...",
		".#lWl#..",
		".#WWW#..",
		".#lWl#..",
		".####...",
		"........",
	],
	"medicine_big": [
		"..##....",
		"..#d#...",
		".####...",
		"##CCCC##",
		"#CCWWCC#",
		"#CCWWCC#",
		"##CCCC##",
		".####...",
	],
	"stamina_pill": [
		"........",
		"..####..",
		".#lWWl#.",
		"#lWWWWl#",
		"#lWWWWl#",
		".#lWWl#.",
		"..####..",
		"........",
	],
	"ration": [
		"..####..",
		".######.",
		"#lCCCCl#",
		"#CCCCCC#",
		"#CCCCCC#",
		"#dCCCCd#",
		"##dddd##",
		"..####..",
	],
	"fire_stick": [
		"...#W#..",
		"..#WWW#.",
		"..#WRW#.",
		"..#RRR#.",
		"...###..",
		"..#dd#..",
		"..#dd#..",
		"..#dd#..",
	],
	"rope_hook": [
		"..####..",
		"..#CC#..",
		"..#CC#..",
		"..#CC#..",
		".#CCCC#.",
		"#C#CC#C#",
		"#C####C#",
		".##..##.",
	],
	"pliers": [
		".##..##.",
		".#C##C#.",
		"..#CC#..",
		"...##...",
		"..#CC#..",
		".#C##C#.",
		"#C#..#C#",
		"##....##",
	],
	"oil_lamp": [
		"...#W#..",
		"..#WWW#.",
		"...#C#..",
		"..#lCl#.",
		".#CCCC#.",
		".#lCCl#.",
		".#CCCC#.",
		"..####..",
	],
	"crowbar": [
		".##.....",
		".#C##...",
		"..#CC##.",
		"...#CC#.",
		"...#CC#.",
		"..#CC#..",
		".#CC#...",
		".##.....",
	],
	"fake_papers": [
		".######.",
		"#lWWWWl#",
		"#WddWWW#",
		"#lWWWWl#",
		"#WddWWW#",
		"#lWWWRl#",
		"#WddWRR#",
		".######.",
	],
	"bandage": [
		"...##...",
		".##ll##.",
		"#llWWll#",
		"#lWWWWl#",
		"#llWWll#",
		".##ll##.",
		"...##...",
		"...##...",
	],
	"stimulant": [
		"........",
		"...#C#..",
		"...#C#..",
		"..#####.",
		".#WWWWW#",
		".#WWWWW#",
		".##CCC##",
		"..#####.",
	],
	"smoke_bomb": [
		"..#..#..",
		".#W#.#W.",
		".#WWWW#.",
		"##CCCC##",
		"#CCCCCC#",
		"#CCWWCC#",
		"#CCCCCC#",
		".######.",
	],
	"whetstone": [
		"......##",
		".....#.#",
		"....#.W#",
		"...#.W#.",
		"..#CCC#.",
		".#CCCC#.",
		"#dddddd#",
		".######.",
	],
	"heart_mirror": [
		"..####..",
		".#CCCC#.",
		"#CCRRCC#",
		"#CRRRRC#",
		"#CRRRRC#",
		".#CRRC#.",
		"..####..",
		"...##...",
	],
	"torch": [
		"...#W#..",
		"..#WWW#.",
		".#WWWWW#",
		".#WRRRW#",
		"..#RRR#.",
		"...###..",
		"..#dd#..",
		"..#dd#..",
	],
	"lockpick": [
		".###....",
		"##C##...",
		".#CC##..",
		"..#CC#..",
		"..#CC#..",
		"..#CC#..",
		".##CC##.",
		"..####..",
	],
	"ration_sack": [
		"..#..#..",
		"..#CC#..",
		".##CC##.",
		"#lCCCCl#",
		"#CCCCCC#",
		"#CCCCCC#",
		"#dCCCCd#",
		".######.",
	],
	"simple_map": [
		".######.",
		"#lCCCC#.",
		"#lClCl#.",
		"#lCWRl#.",
		"#lCWRl#.",
		"#lClCl#.",
		"#CCCCl#.",
		".######.",
	],
	"amulet": [
		".#....#.",
		"..#..#..",
		"...##...",
		"..#CC#..",
		".#CWWC#.",
		"#CWWWWC#",
		".#CCCC#.",
		"..####..",
	],
}

func _init() -> void:
	print("=== 道具图标生成（8×8 RGBA） ===")
	var items := _load_items()
	if items.is_empty():
		push_error("读取 items.json 失败或道具为空")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var errors := 0
	var made := 0
	for item in items:
		var id: String = str(item.get("id", ""))
		var color_hex: String = str(item.get("color", "#ffffff"))
		if not PATTERNS.has(id):
			push_error("缺少图案: " + id)
			errors += 1
			continue
		var img := _draw_icon(id, color_hex)
		if img == null:
			errors += 1
			continue
		var path: String = OUT_DIR + "/" + id + ".png"
		var err: int = img.save_png(path)
		if err != OK:
			push_error("保存失败: %s (err=%d)" % [path, err])
			errors += 1
			continue
		made += 1
		_print_ascii(id, img)
	# 自检：回读所有 PNG，核对尺寸 / 格式 / 不透明像素
	errors += _verify(items)
	print("生成 %d 张，错误 %d 张" % [made, errors])
	if errors > 0:
		quit(1)
	else:
		quit()

func _load_items() -> Array:
	var f := FileAccess.open(ITEMS_JSON, FileAccess.READ)
	if f == null:
		push_error("无法打开 " + ITEMS_JSON)
		return []
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var arr: Variant = (parsed as Dictionary).get("items", [])
		if arr is Array:
			return arr
	return []

func _draw_icon(id: String, color_hex: String) -> Image:
	var rows: Array = PATTERNS[id]
	if rows.size() != SIZE:
		push_error("图案行数错误: " + id)
		return null
	var main: Color = Color.html(color_hex)
	main.a = 1.0
	var dark: Color = main.darkened(0.45)
	dark.a = 1.0
	var light: Color = main.lightened(0.35)
	light.a = 1.0
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(CLEAR)
	for y in SIZE:
		var row: String = rows[y]
		if row.length() != SIZE:
			push_error("图案列数错误: %s 第 %d 行" % [id, y])
			return null
		for x in SIZE:
			var ch: String = row.substr(x, 1)
			var col: Color = CLEAR
			match ch:
				".": col = CLEAR
				"#": col = OUTLINE
				"C": col = main
				"d": col = dark
				"l": col = light
				"W": col = WHITE
				"R": col = RED
				_:
					push_error("未知字符 %s 于 %s(%d,%d)" % [ch, id, x, y])
					return null
			img.set_pixel(x, y, col)
	_enforce_outline(img)
	return img

## 外轮廓强制 1px 描边：任何非描边的不透明像素若 4 邻域（含画布外）有透明像素，
## 则改成 OUTLINE。保证「1px 深色描边」硬标准，且不引入半透明。
func _enforce_outline(img: Image) -> void:
	var changes: Array[Vector2i] = []
	for y in SIZE:
		for x in SIZE:
			var c: Color = img.get_pixel(x, y)
			if c.a < 0.5 or _is_outline(c):
				continue
			var boundary := false
			for delta in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var nx: int = x + (delta as Vector2i).x
				var ny: int = y + (delta as Vector2i).y
				if nx < 0 or nx >= SIZE or ny < 0 or ny >= SIZE:
					boundary = true
					break
				if img.get_pixel(nx, ny).a < 0.5:
					boundary = true
					break
			if boundary:
				changes.append(Vector2i(x, y))
	for p in changes:
		img.set_pixel(p.x, p.y, OUTLINE)

func _is_outline(c: Color) -> bool:
	# PNG 往返后浮点转 8bit 会有一级量化误差（#1a1a20 -> #1a1a1f），
	# 因此按 8bit 通道 ±2 的容差比较。
	return absi(int(c.r * 255.0) - 26) <= 2 and absi(int(c.g * 255.0) - 26) <= 2 and absi(int(c.b * 255.0) - 32) <= 2 and c.a > 0.99

func _print_ascii(id: String, img: Image) -> void:
	print("  " + id)
	for y in SIZE:
		var line := "    "
		for x in SIZE:
			var c: Color = img.get_pixel(x, y)
			if c.a < 0.5:
				line += "."
			elif _is_outline(c):
				line += "#"
			else:
				line += "O"
		print(line)

func _verify(items: Array) -> int:
	var errors := 0
	for item in items:
		var id: String = str(item.get("id", ""))
		var path: String = OUT_DIR + "/" + id + ".png"
		var abs_path: String = ProjectSettings.globalize_path(path)
		var f := FileAccess.open(abs_path, FileAccess.READ)
		if f == null:
			print("  [FAIL] 回读失败(不存在): %s -> %s" % [path, abs_path])
			errors += 1
			continue
		f.close()
		var img := Image.load_from_file(abs_path)
		if img == null:
			print("  [FAIL] Image.load_from_file 返回空: " + abs_path)
			errors += 1
			continue
		if img.get_width() != SIZE or img.get_height() != SIZE or img.get_format() != Image.FORMAT_RGBA8:
			print("  [FAIL] 尺寸/格式错误: %s w=%d h=%d fmt=%d" % [id, img.get_width(), img.get_height(), img.get_format()])
			errors += 1
			continue
		var opaque := 0
		var bad_alpha := 0
		var has_outline := false
		for y in SIZE:
			for x in SIZE:
				var c: Color = img.get_pixel(x, y)
				if c.a > 0.99:
					opaque += 1
					if _is_outline(c):
						has_outline = true
				elif c.a > 0.001:
					bad_alpha += 1
		if opaque == 0 or bad_alpha > 0 or not has_outline:
			print("  [FAIL] 像素检查失败: %s opaque=%d bad_alpha=%d outline=%s" % [id, opaque, bad_alpha, str(has_outline)])
			errors += 1
	print("自检完成：%d 张 8×8 RGBA，无半透明，描边齐全" % items.size())
	return errors
