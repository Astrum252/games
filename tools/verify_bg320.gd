extends SceneTree
func _initialize() -> void:
	var areas := ["suburb","oldtown","ferry","farside","mountain","home"]
	var layers := ["far","mid","near"]
	for a in areas:
		var ok := true
		var sizes := []
		for l in layers:
			var path := "res://assets/backgrounds/%s_%s.png" % [a, l]
			var tex := load(path) as Texture2D
			if tex == null:
				ok = false
				sizes.append("MISSING")
			else:
				var s := tex.get_size()
				sizes.append("%dx%d" % [s.x, s.y])
				if s != Vector2(960, 360):
					ok = false
		print("%s: %s -> %s" % ["OK" if ok else "FAIL", a, ", ".join(sizes)])
	quit()
