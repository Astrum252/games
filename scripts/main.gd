## 主入口：启动后进入据点
extends Node

func _ready() -> void:
	# 等一帧确保 autoload 完成初始化
	await get_tree().process_frame
	SceneRouter.goto_town()
