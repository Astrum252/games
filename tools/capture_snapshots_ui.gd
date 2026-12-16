## 设置面板「存档快照」子页面截图（2026-12-16）
## 用法：Godot --path D:\works\games --rendering-driver vulkan --script res://tools/capture_snapshots_ui.gd
## 在真实营地场景里打开设置 → ↓×3 选到「存档快照」→ Enter 进入子页面。截图只读真实快照列表，不会恢复/修改任何存档。
## 输出：_shots/settings_snapshots.png（子页面，真实快照列表）
extends SceneTree

const OUT := "D:/works/games/_shots/settings_snapshots.png"
const OUT_MANY := "D:/works/games/_shots/settings_snapshots_many.png"
var _camp: Node = null
var _sp: CanvasLayer = null
var _frames := 0
var _opened := false
var _entered := false

func _initialize() -> void:
	_camp = load("res://scenes/camp.tscn").instantiate()
	root.add_child(_camp)

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	_sp.call("_input", ev)

func _process(_delta: float) -> bool:
	_frames += 1
	if _sp == null:
		var panels := get_nodes_in_group("settings_panel")
		if panels.size() > 0:
			_sp = panels[0] as CanvasLayer
		return false
	if not _opened and _frames >= 8:
		_opened = true
		_key(KEY_ESCAPE)
		for i in 3:
			_key(KEY_DOWN)     # 选到第 4 行「存档快照」
	if _opened and not _entered and _frames >= 18:
		_entered = true
		_key(KEY_ENTER)        # 进入快照子页面
		# 可选：-- --preview-many 用内存里的假列表检查多行滚动布局（不写盘），另存 *_many.png
		if OS.get_cmdline_user_args().has("--preview-many"):
			var fake: Array = []
			var reasons := ["startup", "before_unlock", "before_death", "before_upgrade", "before_homecoming", "startup", "before_unlock", "before_death", "before_upgrade", "startup", "before_unlock", "before_death", "before_upgrade", "before_homecoming"]
			for i in 14:
				fake.append({"path": "user://save_snapshots/preview_%d.json" % i, "valid": i != 4, "reason": reasons[i],
					"saved_at_text": "2026-12-16 %02d:%02d:00" % [16 - i / 6, 59 - (i * 7) % 60],
					"materials": 230 - i * 7, "farthest_area_name": ["家", "家", "对岸", "渡口", "山道", "旧城", "旧城", "城郊", "城郊", "城郊", "城郊", "城郊", "城郊", "城郊"][i]})
			_sp.set("_snap_items", fake)
			_sp.set("_snap_sel", 6)
	if _entered and _frames == 30 and OS.get_cmdline_user_args().has("--preview-many"):
		var rr = _sp.get("_root")
		if rr != null and rr is CanvasItem:
			(rr as CanvasItem).queue_redraw()
	if _frames >= 40:
		var img: Image = root.get_texture().get_image()
		if img != null:
			var out := OUT_MANY if OS.get_cmdline_user_args().has("--preview-many") else OUT
			img.save_png(out)
			print("SAVED ", out)
		return true
	return false
