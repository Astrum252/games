## 主入口：启动后先进标题画面（2026-12-16）
## 标题里选「开始旅程」→ SceneRouter.goto_town() 进据点；旧的直接进据点行为改为由标题承担。
## 这样游戏启动时有完整的开场（夜色远山/归乡的路/标题/菜单），不再一打开就站在据点里。
extends Node

func _ready() -> void:
	# 等一帧确保 autoload 完成初始化
	await get_tree().process_frame
	var tree := get_tree()
	if tree != null and ResourceLoader.exists("res://scenes/title.tscn"):
		tree.change_scene_to_file("res://scenes/title.tscn")
	else:
		SceneRouter.goto_town()
