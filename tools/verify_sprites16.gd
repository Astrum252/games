## 角色帧表验证：旧版 16×16 帧表 + 新版 32×32 帧表（chars2）都要完整
##
## 【美术第五轮扩充】原来只检查 assets/sprites/chars/ 下 7 个旧角色。
## 现在实际战斗用的是 chars2/ 下的 32×32 帧表，而且新增了
## shield / bomber / healer 三个专属外观 —— 这些原来没有任何测试覆盖，
## 少一张图就只会在运行时静默回退成别的敌人，玩家看不出但美术白做了。
## 这里把两套帧表都纳入检查：缺图、尺寸不对、动画不全都直接 FAIL。
extends SceneTree

## 旧版 16×16 帧表（enemy.gd / player.gd 的回退路径）
const LEGACY_ROLES := ["player", "bandit", "dog", "thug", "deserter", "ambusher", "bowman"]
## 新版 32×32 帧表（实际使用）
const HD_ROLES := ["player", "bandit", "dog", "thug", "deserter", "ambusher", "bowman",
	"shield", "bomber", "healer"]
## 每套帧表必须有的动画（缺任何一个，enemy.gd 的 _paint 就会拿不到对应动作）
const NEEDED_ANIMS := ["idle", "walk", "attack", "block", "hurt", "death"]

var _errors: Array[String] = []

func _initialize() -> void:
	print("=== 旧版 16×16 帧表（回退路径）===")
	for ch in LEGACY_ROLES:
		_check_set("res://assets/sprites/chars/%s/%s_frames.tres" % [ch, ch], ch, 16)

	print("\n=== 新版 32×32 帧表（实际使用）===")
	for ch in HD_ROLES:
		_check_set("res://assets/sprites/chars2/%s/%s_frames.tres" % [ch, ch], ch, 32)

	print("")
	if _errors.is_empty():
		print("=== 帧表验证通过：%d 个旧角色 + %d 个新角色，动画齐全 ===" % [
			LEGACY_ROLES.size(), HD_ROLES.size()])
		quit(0)
	else:
		for e in _errors:
			print("  X ", e)
		quit(1)

func _check_set(path: String, ch: String, expect: int) -> void:
	if not ResourceLoader.exists(path):
		_errors.append("%s 帧表缺失：%s" % [ch, path])
		print("[FAIL] %s 帧表缺失" % ch)
		return
	var sf := load(path) as SpriteFrames
	if sf == null:
		_errors.append("%s 帧表无法加载为 SpriteFrames" % ch)
		print("[FAIL] %s 无法加载" % ch)
		return
	var tex := sf.get_frame_texture("idle", 0) as Texture2D
	if tex == null:
		_errors.append("%s 缺少 idle 第 0 帧贴图" % ch)
		print("[FAIL] %s idle 贴图缺失" % ch)
		return
	var sz := tex.get_size()
	var size_ok := is_equal_approx(sz.x, float(expect)) and is_equal_approx(sz.y, float(expect))
	if not size_ok:
		_errors.append("%s 贴图尺寸 %.0f×%.0f，应为 %d×%d" % [ch, sz.x, sz.y, expect, expect])
	var missing: Array[String] = []
	for a in NEEDED_ANIMS:
		if not sf.has_animation(a):
			missing.append(a)
	if not missing.is_empty():
		_errors.append("%s 缺少动画：%s" % [ch, ", ".join(missing)])
	var ok := size_ok and missing.is_empty()
	print("%s %-9s %2.0f×%2.0f anims=%s" % [
		"OK  " if ok else "FAIL", ch, sz.x, sz.y, ",".join(sf.get_animation_names())])
