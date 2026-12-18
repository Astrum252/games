## 背景贴图尺寸验证
##
## 【美术第五轮修正】这个测试原来断言每张背景必须是 320×180。
## 但实现早就改了：backdrop.gd 的 BG_DESIGN_WIDTH = 960，背景按「战场宽度」铺，
## 因为战场是 960×360（3×2 屏），相机一离开左上角，320×180 的图就不够用了。
## 资产也已经全部重导成 960×360。
## 所以旧断言测的是已经废弃的设计，属于测试自己过期 —— 现在按真实规格断言：
##   1) 文件存在且能加载
##   2) 宽度 == backdrop.gd 的 BG_DESIGN_WIDTH（贴图缩放基准）
##   3) 高度/宽度 == 0.375（960×360，与战场 3:2 比例一致）
## 这样以后换图只要保持设计基准宽度与比例，测试就不会假失败。
extends SceneTree

const AREAS := ["suburb", "oldtown", "ferry", "farside", "mountain", "home"]
const LAYERS := ["far", "mid", "near"]

## 与 scripts/backdrop.gd 的 BG_DESIGN_WIDTH 保持一致（改那边必须同步改这里）
const DESIGN_WIDTH := 960.0
## 战场比例：WORLD_W / WORLD_H = 960 / 360
const DESIGN_ASPECT := 0.375

func _initialize() -> void:
	var errors: Array[String] = []
	for a in AREAS:
		for l in LAYERS:
			var path := "res://assets/backgrounds/%s_%s.png" % [a, l]
			if not ResourceLoader.exists(path):
				errors.append("%s 缺失" % path)
				continue
			var tex := load(path) as Texture2D
			if tex == null:
				errors.append("%s 加载失败" % path)
				continue
			var s := tex.get_size()
			if not is_equal_approx(s.x, DESIGN_WIDTH):
				errors.append("%s 宽度 %.0f，应为设计基准宽度 %.0f" % [path, s.x, DESIGN_WIDTH])
			var aspect := s.y / maxf(1.0, s.x)
			if absf(aspect - DESIGN_ASPECT) > 0.01:
				errors.append("%s 比例 %.3f，应为 %.3f（960×360）" % [path, aspect, DESIGN_ASPECT])
		print("%s %s: %d 层已检查" % ["OK  " if errors.is_empty() else "FAIL", a, LAYERS.size()])

	print("")
	if errors.is_empty():
		print("=== 背景贴图全部符合规格（%d 地点 × %d 层 = %d 张）===" % [
			AREAS.size(), LAYERS.size(), AREAS.size() * LAYERS.size()])
		quit(0)
	else:
		for e in errors:
			print("  X ", e)
		quit(1)
