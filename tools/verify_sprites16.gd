extends SceneTree
func _initialize() -> void:
	for ch in ["player","bandit","dog","thug","deserter","ambusher","bowman"]:
		var path := "res://assets/sprites/chars/%s/%s_frames.tres" % [ch, ch]
		var sf := load(path) as SpriteFrames
		if sf == null:
			print("[FAIL] %s frames missing" % ch); continue
		var tex := sf.get_frame_texture("idle", 0) as Texture2D
		if tex == null:
			print("[FAIL] %s idle tex missing" % ch); continue
		var sz := tex.get_size()
		var ok := sz == Vector2(16, 16)
		print("%s: %s %dx%d anims=%s" % ["OK" if ok else "FAIL", ch, sz.x, sz.y,
			",".join(sf.get_animation_names())])
	quit()
