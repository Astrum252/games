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
## M1 简化（M1最小规格 §3.2）：最初不用图标，色块 + 单字（如「药」）。
## 美术接入：道具格改为显示 assets/sprites/items/<id>.png（8×8 像素图标，按 2× 整数放大到 16×16）。
## 找不到图标的道具仍回退到单字占位；武器格用品质色描边的「武」字徽记（无武器图标素材）。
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

# ---- 美术（道具图标）----
## 道具图标目录：<id>.png，8×8 原生像素，按 2× 整数倍放大显示（16×16）。
const ICON_DIR := "res://assets/sprites/items/"
const WEAPON_ICON_DIR := "res://assets/sprites/weapons/"
const ICON_SIZE := 16.0          # 图标在 24×24 格子里的显示边长（8×8 原生像素 ×2 整数放大）
const ICON_INSET := 4.0          # 图标居中偏移（(24-16)/2）
const ICON_SIZE_HEAVY := 16.0    # 重物第 2 格用同一尺寸，仅降低透明度表示「同一件东西」
const WEAPON_BADGE := "武"        # 武器格徽记字（暂无武器图标素材）
const ICON_CACHE_MAX := 48       # 图标纹理缓存上限（20 个道具足够）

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

# ---- 颜色（规格 §4.3）----
const COL_DIM := Color(0.0, 0.0, 0.0, 0.7)
const COL_SLOT_BG := Color(0.102, 0.114, 0.141, 1.0)   # #1a1d24
const COL_SLOT_SELECT_BG := Color(0.149, 0.196, 0.22, 1.0)  # 选中格微亮底，与青色描边呼应
const COL_SLOT_BORDER := Color(0.25, 0.28, 0.33, 1.0)
const COL_SELECT := Color(0.4, 0.988, 0.945, 1.0)      # #66fcf1
const COL_TEXT := Color(0.878, 0.902, 0.93, 1.0)
const COL_TEXT_DIM := Color(0.55, 0.60, 0.67, 1.0)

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
var _glyphs: Array = []         # Array[Label]（无图标时的回退 / 武器徽记）
var _counts: Array = []         # Array[Label]
var _icons: Array = []          # Array[TextureRect] 道具图标（与格子一一对应）
var _icon_cache: Dictionary = {}  # 道具 id -> Texture2D / null（缓存，避免每次刷新读盘）
var _sb_normal: StyleBoxFlat = null
var _sb_selected: StyleBoxFlat = null
var _detail: Label = null
var _hint: Label = null
var _title: Label = null
var _weapon_title: Label = null
var _weapon_labels: Array = []  # Array[Label]
var _font: Font = null
var _used_label: Label = null

func _ready() -> void:
	add_to_group("bag_panel")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_collect_nodes()
	_font = FontUtil.get_font()
	_apply_fonts()
	_sb_normal = _build_style(false)
	_sb_selected = _build_style(true)
	_build_card_backdrop()
	if inventory == null:
		inventory = Inventory.new()
		inventory.changed.connect(refresh)
	visible = false
	_open = false
	refresh()

## UI 升级：给背包加一张居中的深色卡片（深色底 + 金色描边 + 圆角 + 投影）与标题栏，
## 让整个面板从「裸格子和文字」变成有外壳的完整界面。置于所有原有节点之下，不改动其位置。
func _build_card_backdrop() -> void:
	if get_node_or_null("CardBack") != null:
		return
	var card := Panel.new()
	card.name = "CardBack"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.z_index = -1
	card.position = Vector2(MAINBOX_LEFT - 8.0, 16.0)
	card.size = Vector2(MAINBOX_WIDTH + 16.0, 156.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.043, 0.062, 0.95)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(1.0, 0.82, 0.42, 0.88)
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0, 3)
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)
	move_child(card, 1)
	# 标题：背包 · 行囊（居中顶部）
	var title := Label.new()
	title.name = "BagTitle"
	title.text = "行囊  ·  背包"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_override("font", _font)
	title.add_theme_font_size_override("font_size", 9)
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(0.0, 3.0)
	title.size = Vector2(MAINBOX_WIDTH + 16.0, 12.0)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	card.add_child(title)
	# 统计行：已用/12 格（刷新时更新）
	var used := Label.new()
	used.name = "UsedSlots"
	used.mouse_filter = Control.MOUSE_FILTER_IGNORE
	used.add_theme_font_override("font", _font)
	used.add_theme_font_size_override("font_size", 6)
	used.add_theme_color_override("font_color", Color(0.62, 0.68, 0.78, 1.0))
	used.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	used.position = Vector2(MAINBOX_LEFT - 8.0, MAINBOX_TOP - 16.0)
	used.size = Vector2(MAINBOX_WIDTH + 16.0 - 4.0, 10.0)
	used.visible = false
	card.add_child(used)
	_used_label = used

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
	_icons.clear()
	var grid := get_node_or_null("MainBox/Grid")
	if grid != null:
		for i in grid.get_child_count():
			var p := grid.get_child(i) as Panel
			if p == null:
				continue
			_slots.append(p)
			_glyphs.append(p.get_node_or_null("Glyph") as Label)
			_counts.append(p.get_node_or_null("Count") as Label)
			_icons.append(_ensure_icon_node(p))
	_detail = get_node_or_null("DetailLabel") as Label
	_hint = get_node_or_null("HintLabel") as Label
	_title = get_node_or_null("MainBox/SideBox/TitleLabel") as Label
	_weapon_title = get_node_or_null("MainBox/SideBox/WeaponLabel") as Label
	_weapon_labels.clear()
	for i in Inventory.WEAPON_SLOTS:
		_weapon_labels.append(get_node_or_null("MainBox/SideBox/Weapon%d" % i) as Label)

## 取得（没有就创建）格子里的图标节点。
## 图标不写死在 .tscn 里（12 个格子重复声明太啰嗦），运行时统一建，参数集中在此。
func _ensure_icon_node(slot: Panel) -> TextureRect:
	var existing := slot.get_node_or_null("Icon") as TextureRect
	if existing != null:
		return existing
	var t := TextureRect.new()
	t.name = "Icon"
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.position = Vector2(ICON_INSET, ICON_INSET)
	t.size = Vector2(ICON_SIZE, ICON_SIZE)
	t.visible = false
	slot.add_child(t)
	return t

## 取道具图标纹理（不存在返回 null → 调用方回退到单字）。结果缓存。
## 武器图标（美术第六轮新增）：16×16 像素图，按 weapon_id 取；缺图返回 null 由调用方回退徽记
func _get_weapon_icon(weapon_id: String) -> Texture2D:
	if weapon_id == "":
		return null
	var key := "w:" + weapon_id
	if _icon_cache.has(key):
		return _icon_cache[key] as Texture2D
	var tex: Texture2D = null
	var path := WEAPON_ICON_DIR + weapon_id + ".png"
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_icon_cache[key] = tex
	return tex

func _get_item_icon(id: String) -> Texture2D:
	if _icon_cache.has(id):
		return _icon_cache[id] as Texture2D
	var tex: Texture2D = null
	var path := ICON_DIR + id + ".png"
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_icon_cache[id] = tex
	return tex

## 规格 §4.3：空/有物品 = #1a1d24 底；选中 = 边框 #66fcf1（加粗到 2px + 微亮底，更醒目）
func _build_style(sel: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_SLOT_SELECT_BG if sel else COL_SLOT_BG
	sb.set_corner_radius_all(2)
	if sel:
		sb.set_border_width_all(2)
		sb.border_color = COL_SELECT
	else:
		sb.set_border_width_all(BORDER_W)
		sb.border_color = COL_SLOT_BORDER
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
		var icon := _icons[i] as TextureRect if i < _icons.size() else null
		if p == null:
			continue
		p.add_theme_stylebox_override("panel", _sb_selected if i == selected else _sb_normal)
		# 图标默认隐藏；只有「有图标素材的道具格」才显示
		if icon != null:
			icon.visible = false
			icon.texture = null
			icon.modulate = Color(1, 1, 1, 1)
		if i >= total:
			p.modulate = Color(1, 1, 1, 0.25)
			if g != null:
				g.text = ""
			if c != null:
				c.text = ""
			continue
		p.modulate = Color(1, 1, 1, 1)
		var slot := inventory.get_slot(i)
		if bool(slot["empty"]):
			if g != null:
				g.text = ""
				g.modulate = Color(1, 1, 1, 1)
			if c != null:
				c.text = ""
		elif bool(slot["weapon"]):
			# 美术第六轮：武器格接入真实像素图标（assets/sprites/weapons/<weapon_id>.png）。
			# 原来一律画一个「武」字 —— 主手和备用长得一模一样，玩家分不清拿的是什么。
			# 现在：有图标就画图标（品质色描边 + 品质色光晕），缺图才回退「武」字徽记。
			var wslot := int(slot["weapon_slot"])
			var wname := _str_at(inventory.get_weapon_names(), wslot)
			var wcolor := COL_SELECT
			var wdict: Dictionary = inventory.get_weapon(wslot)
			if not wdict.is_empty():
				wcolor = Color.from_string(str(wdict.get("color", "#66fcf1")), COL_SELECT)
			var wtex := _get_weapon_icon(str(wdict.get("weapon_id", "")))
			if wtex != null and icon != null:
				icon.texture = wtex
				icon.visible = true
				icon.modulate = wcolor.lightened(0.25)
				if g != null:
					g.text = ""
					g.modulate = Color(1, 1, 1, 1)
			else:
				if g != null:
					g.text = WEAPON_BADGE
					g.add_theme_color_override("font_color", wcolor)
					g.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
					g.modulate = Color(1, 1, 1, 1)
			if c != null:
				c.text = ""
				c.add_theme_color_override("font_color", COL_TEXT_DIM)
		else:
			var id := str(slot["id"])
			var is_head := bool(slot["head"])
			var tex := _get_item_icon(id)
			if tex != null and icon != null:
				# 有图标：显示像素图标，隐藏占位文字
				icon.texture = tex
				icon.visible = true
				icon.modulate = Color(1, 1, 1, 1.0 if is_head else 0.45)
				if g != null:
					g.text = ""
			elif g != null:
				# 回退：无图标素材的道具仍用单字占位
				g.text = inventory.data.get_glyph(id)
				g.add_theme_color_override("font_color", inventory.data.get_color(id))
				g.modulate = Color(1, 1, 1, 1.0 if is_head else 0.42)
			if c != null:
				var n := int(slot["count"])
				c.text = str(n) if (is_head and n > 1) else ""
				c.add_theme_color_override("font_color", COL_TEXT)
	_refresh_side()
	_refresh_detail()
	if _used_label != null and inventory != null:
		_used_label.text = "%d / %d 格" % [inventory.used_slots(), inventory.capacity]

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
		var col := COL_TEXT if name != "" else COL_TEXT_DIM
		# 有武器时用品质色显示名字，一眼看出白/蓝/金
		var wdict: Dictionary = inventory.get_weapon(i)
		if not wdict.is_empty():
			col = Color.from_string(str(wdict.get("color", "#e8e8e8")), COL_TEXT)
		l.add_theme_color_override("font_color", col)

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
