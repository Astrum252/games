## 临时截图骨架（task-14 用，截完即删，不进交付）
## 320×180 逻辑分辨率下铺一层假装战场的底，再把两个 UI 组件挂上去截屏。
## 用法：
##   Godot --path D:\works\games --script res://tools/_ui_shot.gd -- --out=D:/works/games/_shots/x.png --mode=both --frames=12
extends SceneTree

var _out := "user://ui_shot.png"
var _mode := "both"
var _frames := 0
var _wait := 12

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--mode="):
			_mode = a.substr(7)
		elif a.begins_with("--frames="):
			_wait = int(a.substr(9))

	var stage := Node2D.new()
	root.add_child(stage)

	# ---- 假战场底：暗地板 + 网格 + 几个色块，让 UI 有对比参照 ----
	var floor_rect := ColorRect.new()
	floor_rect.color = Color(0.086, 0.094, 0.117, 1.0)
	floor_rect.size = Vector2(320, 180)
	floor_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(floor_rect)

	for gx in range(0, 320, 16):
		var v := ColorRect.new()
		v.color = Color(0.13, 0.14, 0.17, 1.0)
		v.position = Vector2(gx, 0)
		v.size = Vector2(1, 180)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(v)
	for gy in range(0, 180, 16):
		var h := ColorRect.new()
		h.color = Color(0.13, 0.14, 0.17, 1.0)
		h.position = Vector2(0, gy)
		h.size = Vector2(320, 1)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(h)

	var run_data := _make_run_data()

	if _mode == "both" or _mode == "minimap":
		var mm = load("res://scenes/minimap.tscn").instantiate()
		stage.add_child(mm)
		mm.bind_run(run_data)
		mm.set_position(2, 1)      # 第 3 地点第 2 段：前 2 地点暗灰、当前青、后面灰

	if _mode == "both" or _mode == "route":
		var rp = load("res://scenes/route_panel.tscn").instantiate()
		stage.add_child(rp)
		rp.bind_run(run_data)
		rp.set_position(2, 1)
		if _mode == "route":
			rp.open_panel()


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < _wait:
		return false
	var img: Image = root.get_texture().get_image()
	if img == null:
		printerr("no image")
		quit(1)
		return true
	var err: int = img.save_png(_out)
	if err != OK:
		printerr("save failed err=" + str(err) + " path=" + _out)
		quit(1)
	else:
		print("SAVED " + _out + " " + str(img.get_width()) + "x" + str(img.get_height()))
	quit(0)
	return true


func _make_run_data() -> Dictionary:
	var names := ["城郊", "旧城", "山道", "渡口", "对岸", "家"]
	var ids := ["suburb", "oldtown", "mountain", "ferry", "farside", "home"]
	var areas: Array = []
	for i in names.size():
		var segs: Array = []
		for k in 3:
			segs.append({
				"type": "combat" if (k % 2 == 0) else "pickup",
				"template": "E%d" % (i + 1) if k % 2 == 0 else "P%d" % (i + 1),
				"done": false,
			})
		areas.append({
			"area_id": ids[i],
			"area_name": names[i],
			"order": i + 1,
			"cursor": 0,
			"segments": segs,
		})
	return {"run_seed": 20241204, "segments_per_area": 3, "areas": areas}
