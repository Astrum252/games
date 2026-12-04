extends SceneTree
func _initialize():
	var ps = load("res://scenes/town.tscn")
	var n = ps.instantiate()
	root.add_child(n)
	await process_frame
	await process_frame
	var p = n.get_node_or_null("Player")
	print("Player=", p)
	var s = p.get_node_or_null("AnimatedSprite2D") if p else null
	print("Sprite=", s)
	if s:
		print("  frames=", s.sprite_frames)
		print("  texture=", s.sprite_frames.get_frame_texture("idle",0) if s.sprite_frames else "NONE")
		print("  visible=", s.visible, " modulate=", s.modulate)
		var cr = p.get_node_or_null("Sprite")
		print("  ColorRect=", cr, " visible=", cr.visible if cr else "-")
	quit()
