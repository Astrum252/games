## 设置面板「存档快照」子页面截图（2026-12-16；2026-12-17 更新：底部提示含 X 删除）
## 用法：Godot --path D:\works\games --rendering-driver vulkan --script res://tools/capture_snapshots_ui.gd
## 在真实营地场景里打开设置 → ↓×3 选到「存档快照」→ Enter 进入子页面。截图只读真实快照列表，不会恢复/修改/删除任何存档。
## 可选参数 -- --preview-delete：用内存假列表进入「待删除」状态，展示红色确认提示（不写盘），另存 *_delete.png
## 可选参数 -- --preview-many：用内存假列表（14 项、含一项损坏）检查滚动布局，不写盘，另存 *_many.png
## 输出：_shots/settings_snapshots.png（子页面，真实快照列表）
extends SceneTree

const OUT := "D:/works/games/_shots/settings_snapshots.png"
const OUT_MANY := "D:/works/games/_shots/settings_snapshots_many.png"
const OUT_DELETE := "D:/works/games/_shots/settings_snapshots_delete.png"
var _camp: Node = null
var _sp: CanvasLayer = null
var _frames := 0
var _opened := false
var _entered := false

func _initialize() -> void:
	# 截图脚本在带参数（-- --preview-*）或 --script 工具态下由 GameState 判为 tool_mode，不写存档/快照；
	# 挂到真实营地场景上，与玩家看到的界面一致。
	_camp = load("res://scenes/camp.tscn").instantiate()
	root.add_child(_camp)

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	_sp.call("_input", ev)

func _redraw_root() -> void:
	var rr = _sp.get("_root")
	if rr != null and rr is CanvasItem:
		(rr as CanvasItem).queue_redraw()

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
		if OS.get_cmdline_user_args().has("--preview-many"):
			var fake: Array = []
			var reasons := ["startup", "before_unlock", "before_death", "before_upgrade", "before_homecoming", "startup", "before_unlock", "before_death", "before_upgrade", "startup", "before_unlock", "before_death", "before_upgrade", "before_homecoming"]
			for i in 14:
				fake.append({"path": "user://save_snapshots/preview_%d.json" % i, "valid": i != 4, "reason": reasons[i],
					"saved_at_text": "2026-12-16 %02d:%02d:00" % [16 - i / 6, 59 - (i * 7) % 60],
					"materials": 230 - i * 7, "farthest_area_name": ["家", "家", "对岸", "渡口", "山道", "旧城", "旧城", "城郊", "城郊", "城郊", "城郊", "城郊", "城郊", "城郊"][i]})
			_sp.set("_snap_items", fake)
			_sp.set("_snap_sel", 6)
		elif OS.get_cmdline_user_args().has("--preview-delete"):
			var dlist: Array = []
			for it in (_sp.get("_snap_items") as Array):
				dlist.append(it)
			if dlist.is_empty():
				dlist = [{"path": "user://save_snapshots/preview_0.json", "valid": true, "reason": "startup", "saved_at_text": "2026-12-16 16:35:46", "materials": 210, "farthest_area_name": "前哨清除", "farthest_area_order": 6}]
			_sp.set("_snap_items", dlist)
			_sp.set("_snap_sel", 1 if dlist.size() > 1 else 0)
	if _entered and _frames == 30:
		if OS.get_cmdline_user_args().has("--preview-many"):
			_redraw_root()
		# 注：--preview-delete 的 X 键不在工具态触发实际删除（_do_delete 对 tool_mode 直接拒绝），只展示确认提示
		if OS.get_cmdline_user_args().has("--preview-delete"):
			# 直接设置待删除态（与 _request_delete_snap 第一次按键后的状态相同）
			var items: Array = _sp.get("_snap_items")
			if items.size() > 0:
				_sp.set("_snap_delete_confirm", str((items[int(_sp.get("_snap_sel"))] as Dictionary).get("path", "")))
				_sp.set("_snap_msg", "再按一次 X 确认删除此快照（不可找回）")
				_sp.set("_snap_confirm", "")
			_redraw_root()
	if _frames >= 40:
		var img: Image = root.get_texture().get_image()
		if img != null:
			var out := OUT
			if OS.get_cmdline_user_args().has("--preview-many"):
				out = OUT_MANY
			elif OS.get_cmdline_user_args().has("--preview-delete"):
				out = OUT_DELETE
			img.save_png(out)
			print("SAVED ", out)
		return true
	return false
