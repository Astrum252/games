## 诊断：分辨率与相机的真实运行状态
## 用法：Godot --headless --path D:\works\games --script res://tools/diag_display.gd
extends SceneTree


func _initialize() -> void:
	print("=== 显示配置 ===")
	print("  viewport_width  = ", ProjectSettings.get_setting("display/window/size/viewport_width"))
	print("  viewport_height = ", ProjectSettings.get_setting("display/window/size/viewport_height"))
	print("  window_w_override = ", ProjectSettings.get_setting("display/window/size/window_width_override"))
	print("  window_h_override = ", ProjectSettings.get_setting("display/window/size/window_height_override"))
	print("  stretch_mode = ", ProjectSettings.get_setting("display/window/stretch/mode"))
	print("  stretch_aspect = ", ProjectSettings.get_setting("display/window/stretch/aspect"))
	print("  texture_filter = ", ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter"))

	print("")
	print("=== 运行时实际值 ===")
	var win := root
	print("  root.size = ", win.size)
	print("  root.content_scale_size = ", win.content_scale_size)
	print("  root.get_visible_rect().size = ", win.get_visible_rect().size)
	print("  root.get_texture().get_size() = ", win.get_texture().get_size())
	print("  DisplayServer.window_get_size() = ", DisplayServer.window_get_size())

	# 加载战斗场景，看相机与视口
	var ps: PackedScene = load("res://scenes/battle.tscn")
	var sc := ps.instantiate()
	root.add_child(sc)
	await process_frame
	await process_frame

	var cam := sc.get_node_or_null("Camera2D") as Camera2D
	if cam != null:
		print("")
		print("=== 相机 ===")
		print("  position = ", cam.position)
		print("  global_position = ", cam.global_position)
		print("  enabled = ", cam.enabled)
		print("  anchor_mode = ", cam.anchor_mode, "  (1=DRAG_CENTER)")
		print("  get_screen_center_position() = ", cam.get_screen_center_position())
		print("  zoom = ", cam.zoom)

	# 场景里所有节点的 get_viewport_rect().size（这是代码里到处用的）
	print("")
	print("=== 各节点看到的视口尺寸 ===")
	for n in [sc, cam]:
		if n is CanvasItem:
			var ci := n as CanvasItem
			print("  ", n.name, ".get_viewport_rect().size = ", ci.get_viewport_rect().size)

	# 玩家位置
	var p := sc.get_node_or_null("Player")
	if p != null:
		print("")
		print("=== 玩家 ===")
		print("  global_position = ", (p as Node2D).global_position)

	quit()
