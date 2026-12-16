## 背包面板（docs/M1-UI实现规格.md §4，1280×720 坐标直接抄）
##
## 节点树（规格 §4.1）：
##   BagPanel (Control, 全屏, visible=false)
##   ├── Dim (ColorRect, 黑 70%)
##   ├── MainBox (HBoxContainer, offset 248/208, 总宽 784)
##   │   ├── Grid (GridContainer, columns=4, 每格 96×96, 间距 8 → 408×304)
##   │   │   └── Slot0..Slot11 (Panel + Glyph Label + Count Label)
##   │   └── SideBox (VBoxContainer, 宽 360)  TitleLabel / WeaponLabel / Weapon0 / Weapon1
##   ├── DetailLabel (底部居中, 字号 40)
##   └── HintLabel   (底部居中, 字号 40，草图 §3.2 的「[Tab] 关闭」)
##
## 操作（规格 §4.4）：Tab / I 开关，方向键移动选中，E 使用/装备，Esc 关闭。
##
## 2026-12-16 晚：格子里改画真实像素图标（道具 8×8 画 16×16 原位放大；武器 16×16 按品质着色），
## 图标资源缺失时退回旧方案（单字如「药」），因此 headless/裁剪资源缺失也不会破版。
## 武器占 2 格：主手一格 + 备用一格（格尾倒着占），格内写字，右栏显示全名。
extends Control

## 使用了第 index 格的道具（指数组下标，0..capacity-1）
signal item_used(index: int)
## 在武器格上按 E（index 是武器栏下标 0 主手 / 1 备用）
signal weapon_switched(index: int)
## 面板关闭
signal closed

const FontUtil := preload("res://scripts/font_util.gd")
const Inventory := preload("res://scripts/inventory.gd")

# ---- 图标资源（已存在，之前只有地面拾取物用了；背包格子里一直是单字）----
const ITEM_ICON_DIR := "res://assets/sprites/items/"
const WEAPON_ICON_DIR := "res://assets/sprites/weapons/"
## 图标在 24×24 逻辑格内的绘制边长：8×8 道具图标按 2× 整数放大到 16×16；16×16 武器图标 1×。
const ITEM_ICON_SIZE := 16.0
const WEAPON_ICON_SIZE := 16.0
## 重物第二格的淡化透明度（与旧单字方案一致：读成「一件东西横跨两格」）
const TAIL_ALPHA := 0.42
## 品质 id → 着色（数据里的品质颜色缺失时的兜底；与 data/weapons.json 的 qualities 一致）
const QUALITY_TINTS := {"rough": "#e8e8e8", "fine": "#4a9eff", "legend": "#ffd24a"}

# ---- 布局（320×180 内部渲染基准；原 1280 数值 ÷4）----
const GRID_COLS := 4
const SLOT_SIZE := 24
const GRID_GAP := 2
const GRID_W := 102                 # 24×4 + 2×3
const GRID_H := 76                  # 24×3 + 2×2
const SIDE_WIDTH := 90
const MAINBOX_LEFT := 62
const MAINBOX_TOP := 52
const MAINBOX_WIDTH := 196          # 102 + 4 + 90
const MAINBOX_GAP := 4
const MAINBOX_HEIGHT := GRID_H
const BORDER_W := 1

# ---- 字号（320×180 基准；8px 经 4× 放大 = 等效 32px）----
# 规格建议 HUD 用英文/数字避免中文糊，但背包/死亡是全屏面板，
# 8px 中文经整数放大后仍可读，先这样跑通。
const FONT_SLOT := 8
const FONT_COUNT := 6
const FONT_SIDE := 8
const FONT_DETAIL := 8
const FONT_HINT := 8

# ---- 颜色（2026-12-16 统一到暖色视觉语言：深棕底 / 琥珀金选中 / 暖白字）----
const COL_DIM := Color(0.020, 0.017, 0.024, 0.74)
const COL_SLOT_BG := Color(0.075, 0.064, 0.054, 0.92)
const COL_SLOT_BORDER := Color(0.40, 0.33, 0.24, 1.0)
const COL_SELECT := Color(0.95, 0.80, 0.48, 1.0)       # 琥珀金（选中框 / 武器字）
const COL_TEXT := Color(0.95, 0.92, 0.85, 1.0)         # 暖白
const COL_TEXT_DIM := Color(0.60, 0.55, 0.46, 1.0)     # 暗棕灰

# ---- 成员（全部集中在此，函数中途不新增成员变量）----
## 背包数据源；面板只读它，不清空它
var inventory: Inventory = null
## 当前选中格下标
var selected: int = 0
## 是否已打开
var _open: bool = false
## 玩家引用（使用道具时作为效果接收者），可为 null
var _player: Node = null

var _slots: Array = []          # Array[Panel]
var _glyphs: Array = []         # Array[Label]
var _counts: Array = []         # Array[Label]
var _sb_normal: StyleBoxFlat = null
var _sb_selected: StyleBoxFlat = null
var _detail: Label = null
var _hint: Label = null
var _title: Label = null
var _weapon_title: Label = null
var _weapon_labels: Array = []  # Array[Label]
var _font: Font = null
## 每格一个自绘图标控件（SlotArt），与 _slots 同下标
var _arts: Array = []
## 图标缓存：key = "items:<id>" / "weapons:<weapon_id>"，value = Texture2D 或 null（缺图也记住，避免反复查盘）
var _icon_cache: Dictionary = {}

## 单个格子的图标绘制层：放在 Panel 里、字号标签下面；没有图标时什么都不画（交给 Glyph 单字）。
class SlotArt extends Control:
	var texture: Texture2D = null
	var tint: Color = Color(1, 1, 1, 1)
	var icon_size: float = 16.0

	func _draw() -> void:
		if texture == null:
			return
		var s := minf(icon_size, minf(size.x, size.y))
		var c := size * 0.5
		draw_texture_rect(texture, Rect2(c - Vector2(s, s) * 0.5, Vector2(s, s)), false, tint)

func _ready() -> void:
	add_to_group("bag_panel")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_collect_nodes()
	_font = FontUtil.get_font()
	_apply_fonts()
	_sb_normal = _build_style(false)
	_sb_selected = _build_style(true)
	if inventory == null:
		inventory = Inventory.new()
		inventory.changed.connect(refresh)
	visible = false
	_open = false
	refresh()

## 绑定外部背包（例如以后由 GameState 持有）——会接管 changed 信号
func bind_inventory(inv: Inventory) -> void:
	if inv == null:
		return
	if inventory != null and inventory.changed.is_connected(refresh):
		inventory.changed.disconnect(refresh)
	inventory = inv
	if not inventory.changed.is_connected(refresh):
		inventory.changed.connect(refresh)
	refresh()

## 指定效果接收者（用伤药时给谁回血）
func set_player(p: Node) -> void:
	_player = p

# ==================================================================
# 节点收集 / 样式 / 字体
# ==================================================================

## 按规格 §4.1 的节点树取节点；缺失时容错（不崩）
func _collect_nodes() -> void:
	_slots.clear()
	_glyphs.clear()
	_counts.clear()
	_arts.clear()
	var grid := get_node_or_null("MainBox/Grid")
	if grid != null:
		for i in grid.get_child_count():
			var p := grid.get_child(i) as Panel
			if p == null:
				continue
			_slots.append(p)
			_glyphs.append(p.get_node_or_null("Glyph") as Label)
			_counts.append(p.get_node_or_null("Count") as Label)
			# 图标层：全铺满格子、不接鼠标、放在最下面（Glyph/Count 标签仍在它上面）
			var art := SlotArt.new()
			art.name = "Icon"
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			art.icon_size = ITEM_ICON_SIZE
			p.add_child(art)
			p.move_child(art, 0)
			_arts.append(art)
	_detail = get_node_or_null("DetailLabel") as Label
	_hint = get_node_or_null("HintLabel") as Label
	_title = get_node_or_null("MainBox/SideBox/TitleLabel") as Label
	_weapon_title = get_node_or_null("MainBox/SideBox/WeaponLabel") as Label
	_weapon_labels.clear()
	for i in Inventory.WEAPON_SLOTS:
		_weapon_labels.append(get_node_or_null("MainBox/SideBox/Weapon%d" % i) as Label)

## 规格 §4.3：空/有物品 = #1a1d24 底 + 4px 边框；选中 = 边框 #66fcf1
func _build_style(sel: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_SLOT_BG
	sb.set_border_width_all(BORDER_W)
	sb.border_color = COL_SELECT if sel else COL_SLOT_BORDER
	sb.content_margin_left = 4.0
	sb.content_margin_top = 2.0
	sb.content_margin_right = 4.0
	sb.content_margin_bottom = 2.0
	return sb

## 中文字体统一走 FontUtil（规格 §七：禁止 ThemeDB.fallback_font）
func _apply_fonts() -> void:
	if _font == null:
		return
	_override(_detail, FONT_DETAIL)
	_override(_hint, FONT_HINT)
	_override(_title, FONT_SIDE)
	_override(_weapon_title, FONT_SIDE)
	for wl in _weapon_labels:
		_override(wl as Label, FONT_SIDE)
	for l in _glyphs:
		_override(l as Label, FONT_SLOT)
	for l in _counts:
		_override(l as Label, FONT_COUNT)
		# 数量角标可能压在图标右下角上：加一圈深色描边保证读得清
		(l as Label).add_theme_color_override("font_outline_color", Color(0.035, 0.030, 0.026, 0.95))
		(l as Label).add_theme_constant_override("outline_size", 2)
	if _detail != null:
		_detail.add_theme_color_override("font_color", COL_TEXT)
	if _hint != null:
		_hint.add_theme_color_override("font_color", COL_TEXT_DIM)
	if _title != null:
		_title.add_theme_color_override("font_color", COL_SELECT)
	if _weapon_title != null:
		_weapon_title.add_theme_color_override("font_color", COL_SELECT)
	for wl in _weapon_labels:
		(wl as Label).add_theme_color_override("font_color", COL_TEXT)

func _override(l: Label, size: int) -> void:
	if l == null:
		return
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)

# ==================================================================
# 开关（规格 §4.5 接口 + §4.4 按键）
# ==================================================================

## 规格 §4.5：open_bag(items, weapons, materials)
## items/weapons/materials 传了就刷新显示（外部快照），不传则直接用绑定的 inventory。
func open_bag(items: Array = [], weapons: Array = [], materials: int = 0) -> void:
	if not items.is_empty() or not weapons.is_empty():
		_apply_snapshot(items, weapons, materials)
	visible = true
	_open = true
	if selected < 0 or selected >= _slot_total():
		selected = 0
	refresh()

func close_bag() -> void:
	visible = false
	_open = false
	closed.emit()

func is_open() -> bool:
	return _open

func toggle_bag() -> void:
	if _open:
		close_bag()
	else:
		open_bag()

## 外部快照：把数组灌进一个临时 Inventory（不破坏外部数据）
func _apply_snapshot(items: Array, weapons: Array, materials: int) -> void:
	if inventory == null:
		inventory = Inventory.new()
	else:
		inventory.clear()
	for it in items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		inventory.add_item(str(it.get("id", "")), int(it.get("count", 1)))
	for i in mini(Inventory.WEAPON_SLOTS, weapons.size()):
		var w = weapons[i]
		if typeof(w) == TYPE_DICTIONARY:
			inventory.set_weapon(i, w)
	if materials > 0:
		inventory.add_material("materials", materials)

# ==================================================================
# 输入（规格 §4.4）
# ==================================================================

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if _open:
		match k.keycode:
			KEY_TAB, KEY_I:
				close_bag()
				_consume()
			KEY_ESCAPE:
				close_bag()
				_consume()
			KEY_LEFT:
				_move_sel(-1, 0)
				_consume()
			KEY_RIGHT:
				_move_sel(1, 0)
				_consume()
			KEY_UP:
				_move_sel(0, -1)
				_consume()
			KEY_DOWN:
				_move_sel(0, 1)
				_consume()
			KEY_E:
				_use_selected()
				_consume()
	else:
		if k.keycode == KEY_TAB or k.keycode == KEY_I:
			open_bag()
			_consume()

## 把本次按键标记为已处理，避免同时触发 battle.gd 的 E 交互
func _consume() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

## 方向键移动选中格（4 列网格，行内回绕不跨行）
func _move_sel(dx: int, dy: int) -> void:
	var total := _slot_total()
	if total <= 0:
		return
	var col := selected % GRID_COLS
	var row := selected / GRID_COLS
	col = clampi(col + dx, 0, GRID_COLS - 1)
	row = clampi(row + dy, 0, (total - 1) / GRID_COLS)
	var idx := row * GRID_COLS + col
	if idx > total - 1:
		idx = total - 1
	selected = idx
	refresh()

## E：道具格 → 使用；武器格 → 切换主手/备用；空格 → 提示
func _use_selected() -> void:
	if inventory == null:
		return
	var slot := inventory.get_slot(selected)
	if bool(slot["weapon"]):
		var ws := int(slot["weapon_slot"])
		inventory.switch_weapon()
		weapon_switched.emit(ws)
		_set_detail("已切换武器：%s ↔ %s" % [
			_str_at(inventory.get_weapon_names(), 0), _str_at(inventory.get_weapon_names(), 1)])
		refresh()
		return
	if bool(slot["empty"]):
		_set_detail("空格子（方向键选择，Tab 关闭）")
		return
	# 效果接收者：优先用外部指定；否则从 "player" 组取（不在 battle.gd 里接线也能生效）
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player")
	var res := inventory.use_slot(selected, _player)
	_set_detail(str(res.get("message", "")))
	if bool(res["ok"]):
		item_used.emit(selected)
	refresh()

func _str_at(arr: Array, i: int) -> String:
	if i < 0 or i >= arr.size():
		return ""
	var s := str(arr[i])
	return s if s != "" else "无"

# ==================================================================
# 刷新（规格 §4.3 三种状态）
# ==================================================================

func _slot_total() -> int:
	if inventory != null:
		return inventory.capacity
	return _slots.size()

func refresh() -> void:
	if inventory == null:
		return
	var total := mini(_slot_total(), _slots.size())
	for i in _slots.size():
		var p := _slots[i] as Panel
		var g := _glyphs[i] as Label
		var c := _counts[i] as Label
		if p == null:
			continue
		p.add_theme_stylebox_override("panel", _sb_selected if i == selected else _sb_normal)
		if i >= total:
			p.modulate = Color(1, 1, 1, 0.25)
			_set_art(i, null, Color(1, 1, 1, 1), ITEM_ICON_SIZE)
			if g != null:
				g.text = ""
			if c != null:
				c.text = ""
			continue
		p.modulate = Color(1, 1, 1, 1)
		var slot := inventory.get_slot(i)
		if bool(slot["empty"]):
			_set_art(i, null, Color(1, 1, 1, 1), ITEM_ICON_SIZE)
			if g != null:
				g.text = ""
				g.modulate = Color(1, 1, 1, 1)
			if c != null:
				c.text = ""
		elif bool(slot["weapon"]):
			# 武器占 1 格（主手 + 备用共 2 格）：格内画 16×16 武器图标（按品质着色），缺图回退单字
			var wname := _str_at(inventory.get_weapon_names(), int(slot["weapon_slot"]))
			var wd := inventory.get_weapon(int(slot["weapon_slot"]))
			var wtex := weapon_icon_for(wd)
			if wtex != null:
				_set_art(i, wtex, weapon_tint(wd), WEAPON_ICON_SIZE)
				if g != null:
					g.text = ""
					g.add_theme_color_override("font_color", COL_SELECT)
					g.modulate = Color(1, 1, 1, 1)
			else:
				_set_art(i, null, Color(1, 1, 1, 1), ITEM_ICON_SIZE)
				if g != null:
					g.text = wname.substr(0, 1) if wname != "" and wname != "无" else "武"
					g.add_theme_color_override("font_color", COL_SELECT)
					g.modulate = Color(1, 1, 1, 1)
			if c != null:
				c.text = ""
				c.add_theme_color_override("font_color", COL_TEXT_DIM)
		else:
			var id := str(slot["id"])
			var alpha := 1.0 if bool(slot["head"]) else TAIL_ALPHA
			var itex := item_icon_for(id)
			if itex != null:
				_set_art(i, itex, Color(1, 1, 1, alpha), ITEM_ICON_SIZE)
				if g != null:
					g.text = ""
					g.modulate = Color(1, 1, 1, alpha)
			elif g != null:
				_set_art(i, null, Color(1, 1, 1, 1), ITEM_ICON_SIZE)
				if bool(slot["head"]):
					g.text = inventory.data.get_glyph(id)
					g.add_theme_color_override("font_color", inventory.data.get_color(id))
					g.modulate = Color(1, 1, 1, 1)
				else:
					# 重物的第 2 格：同字但淡一半，视觉上读成「一件东西横跨两格」
					# 而不是「一格有东西 + 一格空的」（规格 §4.3「跨 2 格」）
					g.text = inventory.data.get_glyph(id)
					g.add_theme_color_override("font_color", inventory.data.get_color(id))
					g.modulate = Color(1, 1, 1, alpha)
			if c != null:
				var n := int(slot["count"])
				c.text = str(n) if (bool(slot["head"]) and n > 1) else ""
				c.add_theme_color_override("font_color", COL_TEXT)
	_refresh_side()
	_refresh_detail()

## 设置某格的图标层：texture=null 表示清除图标（由 Glyph 单字接管）
func _set_art(index: int, texture: Texture2D, tint: Color, icon_size: float) -> void:
	if index < 0 or index >= _arts.size():
		return
	var art := _arts[index] as SlotArt
	if art == null:
		return
	var changed := art.texture != texture or art.tint != tint or art.icon_size != icon_size
	art.texture = texture
	art.tint = tint
	art.icon_size = icon_size
	if changed:
		art.queue_redraw()

## 道具图标：assets/sprites/items/<id>.png（8×8 放大到 16×16 画）。缺图返回 null → 调用方回退单字。
func item_icon_for(id: String) -> Texture2D:
	return _load_icon("items", id)

## 武器图标：优先用实例里的 weapon_id（如 "machete"），旧存档只有 id "machete_rough" 时取 "_" 前缀。
## 缺图返回 null → 回退单字。
func weapon_icon_for(weapon: Dictionary) -> Texture2D:
	if weapon.is_empty():
		return null
	var wid := str(weapon.get("weapon_id", ""))
	if wid == "":
		var inst_id := str(weapon.get("id", ""))
		var cut := inst_id.rfind("_")
		if cut > 0:
			wid = inst_id.substr(0, cut)
	return _load_icon("weapons", wid)

## 武器着色：取实例的 color 字段（品质色）；没有就用 quality_id 查表；再没有保持原色。
func weapon_tint(weapon: Dictionary) -> Color:
	var c := str(weapon.get("color", ""))
	if c == "":
		c = str(QUALITY_TINTS.get(str(weapon.get("quality_id", "")), ""))
	if c == "":
		return Color(1, 1, 1, 1)
	return Color.from_string(c, Color(1, 1, 1, 1))

func _load_icon(kind: String, id: String) -> Texture2D:
	if id == "":
		return null
	var key := kind + ":" + id
	if _icon_cache.has(key):
		return _icon_cache[key] as Texture2D
	var dir := ITEM_ICON_DIR if kind == "items" else WEAPON_ICON_DIR
	var path := dir + id + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_icon_cache[key] = tex
	return tex

## 供验证脚本/调试读取某格当前的可视状态：
## {"has_icon": bool, "icon_path": String, "tint": Color, "icon_size": float, "glyph": String, "glyph_alpha": float, "count_text": String}
func get_slot_visual(index: int) -> Dictionary:
	var out := {"has_icon": false, "icon_path": "", "tint": Color(1, 1, 1, 1), "icon_size": 0.0, "glyph": "", "glyph_alpha": 1.0, "count_text": ""}
	if index < 0 or index >= _arts.size():
		return out
	var art := _arts[index] as SlotArt
	if art != null and art.texture != null:
		out["has_icon"] = true
		out["icon_path"] = art.texture.resource_path
		out["tint"] = art.tint
		out["icon_size"] = art.icon_size
	if index < _glyphs.size():
		var g := _glyphs[index] as Label
		if g != null:
			out["glyph"] = g.text
			out["glyph_alpha"] = g.modulate.a
	if index < _counts.size():
		var c := _counts[index] as Label
		if c != null:
			out["count_text"] = c.text
	return out

func _refresh_side() -> void:
	if _title != null:
		_title.text = "材料 %d" % inventory.material_total()
	if _weapon_title != null:
		_weapon_title.text = "武器"
	for i in _weapon_labels.size():
		var l := _weapon_labels[i] as Label
		if l == null:
			continue
		var name := _str_at(inventory.get_weapon_names(), i)
		var mark := "主手" if i == 0 else "备用"
		l.text = "%s：%s" % [mark, name if name != "" else "无"]
		l.add_theme_color_override("font_color", COL_TEXT if name != "" else COL_TEXT_DIM)

func _refresh_detail() -> void:
	if _detail == null:
		return
	var slot := inventory.get_slot(selected)
	if bool(slot["empty"]):
		_set_detail("空格子")
	elif bool(slot["weapon"]):
		var wname := _str_at(inventory.get_weapon_names(), int(slot["weapon_slot"]))
		_set_detail("武器：%s　[E] 切换" % wname)
	else:
		var id := str(slot["id"])
		var n := int(slot["count"])
		_set_detail("%s ×%d　%s" % [inventory.data.get_name(id), n, inventory.data.get_desc(id)])

func _set_detail(text: String) -> void:
	if _detail != null:
		_detail.text = text
