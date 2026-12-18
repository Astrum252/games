## 据点场景装饰：用代码画出营地（房子/道路/围栏/营火），让据点像个"地方"而不是空地。
##
## 【美术升级 2026-12】旧版本全是纯色矩形（五间无纹理的棕色方块 + 平地面），观感很"灰盒"。
## 现在整个绘制委托给 world_art.gd（像素素材拼装：石板路、草地、瓦片屋顶暖窗小屋、树、水井、灯笼、尘埃）。
## 本文件保留类名/挂载方式不变，仅作为入口；素材缺失时 world_art 内部自动跳过，不会崩。
## 挂到 Town 根节点下，在 Interactables 之前绘制（z_index 更低）。
extends Node2D

const WorldArt := preload("res://scripts/world_art.gd")

var _art: Node2D = null

func _ready() -> void:
	z_index = -70        # 在背景之上、交互物之下
	_art = WorldArt.new()
	_art.name = "WorldArt"
	_art.set("mode", WorldArt.Mode.TOWN)
	_art.set("area_id", "home")
	add_child(_art)

func _draw() -> void:
	# 全部实际绘制由 WorldArt 子节点承担（带纹理的像素素材）。
	pass

