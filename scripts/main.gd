## 主入口：启动后进主菜单
##
## 美术第五轮：原来是直接 goto_town()，玩家打开游戏没有任何标题/菜单，
## 分不清这是成品还是调试场景。现在先挂主菜单（main_menu.tscn），
## 由玩家选「继续 / 新的旅程 / 操作说明 / 退出」。
##
## 保留兜底：菜单场景缺失或实例化失败时，仍然直接进据点（不至于卡在黑屏）。
extends Node

const MENU_SCENE := "res://scenes/main_menu.tscn"

func _ready() -> void:
	# 等一帧确保 autoload 完成初始化（GameState 的存档在这里读好）
	await get_tree().process_frame
	_mount_menu()

func _mount_menu() -> void:
	if not ResourceLoader.exists(MENU_SCENE):
		SceneRouter.goto_town()
		return
	var ps := load(MENU_SCENE) as PackedScene
	if ps == null:
		SceneRouter.goto_town()
		return
	var menu := ps.instantiate()
	if menu == null:
		SceneRouter.goto_town()
		return
	add_child(menu)
