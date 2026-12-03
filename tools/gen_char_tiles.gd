## 阶段四：用 Kenney micro-roguelike tile 替换角色/敌人贴图
## 素材 8×8，角色单帧 + flip_h（规格 §3.5 方案 A）
## 铁律：碰撞体、速度、攻击帧、状态机全部不改。
extends SceneTree

const SRC := "res://assets/_src/Tiles/Colored/"

func _initialize() -> void:
	print("=== 生成角色/敌人贴图 ===")
	# 候选索引（Kenney micro-roguelike 常见布局）
	# player: row7 前几个；enemy: row8 前几个
	_extract(112, "res://assets/sprites/kenney_player.png")
	_extract(113, "res://assets/sprites/kenney_player_alt.png")
	_extract(128, "res://assets/sprites/kenney_enemy.png")
	_extract(129, "res://assets/sprites/kenney_enemy_alt.png")
	_extract(130, "res://assets/sprites/kenney_enemy_ranged.png")
	print("完成")
	quit()

func _extract(idx: int, out: String) -> void:
	var path := SRC + "tile_%04d.png" % idx
	if not ResourceLoader.exists(path):
		print("  跳过（不存在）: ", path)
		return
	var img: Image = Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null:
		return
	img.save_png(out)
	print("  %s ← tile_%04d" % [out.get_file(), idx])
