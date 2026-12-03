## 生成 SpriteFrames 资源（场景架构重构 §7.3 C2）
## 一次性工具：把占位 PNG 打包成 .tres，以后换帧只在编辑器里改，不改代码。
##
## 用法：
##   & 'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe' --headless --path 'D:\works\games' --script 'res://tools/gen_spriteframes.gd'
extends SceneTree

func _init() -> void:
	print("=== 生成 SpriteFrames ===")
	_gen_player()
	_gen_enemies()
	print("=== 完成 ===")
	quit()

func _gen_player() -> void:
	var frames := SpriteFrames.new()
	# 默认动画 default 必须移除（Godot 会自动建）
	if frames.has_animation("default"):
		frames.remove_animation("default")

	var dir := "res://assets/sprites/player/"
	_add_anim(frames, "idle", [dir + "idle_0.png"], 8.0)
	_add_anim(frames, "walk", [dir + "walk_0.png", dir + "walk_1.png"], 10.0)
	_add_anim(frames, "attack", [dir + "attack_0.png"], 12.0)
	_add_anim(frames, "block", [dir + "block_0.png"], 8.0)
	_add_anim(frames, "hurt", [dir + "hurt_0.png"], 8.0)
	_add_anim(frames, "death", [dir + "death_0.png"], 6.0)

	ResourceSaver.save(frames, "res://assets/sprites/player/player_frames.tres")
	print("  玩家 6 个动画")

func _gen_enemies() -> void:
	for kind in ["bandit", "dog", "thug", "ranged"]:
		var frames := SpriteFrames.new()
		if frames.has_animation("default"):
			frames.remove_animation("default")
		var dir := "res://assets/sprites/enemies/"
		_add_anim(frames, "idle", [dir + kind + "_idle.png"], 8.0)
		_add_anim(frames, "walk", [dir + kind + "_walk_0.png"], 10.0)
		_add_anim(frames, "attack", [dir + kind + "_idle.png"], 12.0)
		_add_anim(frames, "hurt", [dir + kind + "_idle.png"], 8.0)
		_add_anim(frames, "death", [dir + kind + "_idle.png"], 8.0)
		ResourceSaver.save(frames, "res://assets/sprites/enemies/%s_frames.tres" % kind)
	print("  敌人 4 套 × 5 动画")

func _add_anim(frames: SpriteFrames, name: String, paths: Array, speed: float) -> void:
	frames.add_animation(name)
	frames.set_animation_speed(name, speed)
	frames.set_animation_loop(name, name == "idle" or name == "walk")
	for p in paths:
		if ResourceLoader.exists(p):
			var tex := load(p) as Texture2D
			if tex != null:
				frames.add_frame(name, tex)
