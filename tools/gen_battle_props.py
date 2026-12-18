# -*- coding: utf-8 -*-
"""
gen_battle_props.py — 战斗场地道具 + 据点功能图标的像素美术重绘（离线生成 PNG）
------------------------------------------------------------------------------
替换掉原来 8×8 的灰色占位图（被拉伸 4 倍后糊成一团）：
  assets/sprites/props/cover_32.png      实心掩体（木石路障）
  assets/sprites/props/cover_48.png      大实心掩体（加固石墩）
  assets/sprites/props/cover_slab.png    细长可破坏墙（横条木板，80×9 → 2 倍显示）
  assets/sprites/props/cover_low.png     矮掩体（沙袋矮墙）
  assets/sprites/props/cover_crack.png   可破坏掩体（带裂缝木箱）
  assets/sprites/props/spike.png         静态尖刺（暗红底座 + 钢刺）
  assets/sprites/props/gear_supply.png   补给机关（黄铜齿轮 + 十字）
  assets/sprites/props/gear_gate.png     闸门机关（黄铜齿轮 + 拉杆）
  assets/sprites/props/town/town_forge.png    锻造台图标（铁砧 + 炉火）
  assets/sprites/props/town/town_npc.png      林（角色半身）
  assets/sprites/props/town/town_archive.png  档案室（书架/卷轴）
  assets/sprites/props/town/town_portal.png   出发营地（传送漩涡）
  assets/sprites/props/town/town_reset.png    调试石（符文石碑）

规则：整数像素、无抗锯齿、固定内容（重复运行结果一致）。
"""
from PIL import Image, ImageDraw
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROPS = os.path.join(ROOT, "assets", "sprites", "props")
TOWN = os.path.join(PROPS, "town")
os.makedirs(TOWN, exist_ok=True)

OUTLINE = (20, 18, 24, 255)


def new(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def rect(d, x0, y0, x1, y1, fill, outline=None):
    d.rectangle([x0, y0, x1, y1], fill=fill, outline=outline)


def px(d, x, y, fill):
    d.point((x, y), fill=fill)


def save(im, path):
    im.save(path)


# ---------------------------------------------------------------------------
# 战斗道具
# ---------------------------------------------------------------------------
def make_cover_32():
    """实心掩体：木石混合路障（16×16，顶上受光，底部暗）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    # 底部投影（画在贴图下沿内，Sprite 无额外阴影）
    d.rectangle([1, 14, 14, 15], fill=(0, 0, 0, 70))
    # 主体：石头基座 + 木板面
    stone = (108, 112, 122, 255)
    stone_hi = (156, 162, 174, 255)
    stone_lo = (68, 72, 84, 255)
    rect(d, 1, 2, 14, 13, stone, OUTLINE)
    rect(d, 2, 3, 13, 4, stone_hi)
    rect(d, 2, 11, 13, 12, stone_lo)
    # 木板横条（中段）
    wood = (132, 88, 48, 255)
    wood_hi = (176, 126, 74, 255)
    wood_lo = (86, 54, 28, 255)
    rect(d, 2, 6, 13, 9, wood, OUTLINE)
    rect(d, 3, 6, 12, 6, wood_hi)
    rect(d, 3, 9, 12, 9, wood_lo)
    # 铆钉
    for x in (3, 12):
        px(d, x, 7, (226, 214, 168, 255))
        px(d, x, 9, (60, 44, 28, 255))
    # 顶部缺口与高光
    px(d, 2, 2, (186, 192, 204, 255))
    px(d, 13, 2, (186, 192, 204, 255))
    # 侧面暗部
    rect(d, 13, 3, 14, 13, (62, 66, 76, 255))
    save(im, os.path.join(PROPS, "cover_32.png"))


def make_cover_48():
    """大实心掩体：加固石墩 + 铁箍（16×16）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    d.rectangle([1, 14, 14, 15], fill=(0, 0, 0, 70))
    base = (96, 100, 112, 255)
    hi = (150, 156, 170, 255)
    lo = (58, 62, 74, 255)
    rect(d, 1, 1, 14, 13, base, OUTLINE)
    rect(d, 2, 2, 13, 3, hi)
    rect(d, 2, 11, 13, 12, lo)
    # 顶面光斑（左上）
    rect(d, 2, 2, 5, 3, (186, 192, 206, 255))
    # 铁箍（竖向两条）
    iron = (70, 82, 96, 255)
    iron_hi = (128, 142, 158, 255)
    rect(d, 4, 2, 5, 13, iron)
    rect(d, 4, 3, 4, 11, iron_hi)
    rect(d, 10, 2, 11, 13, iron)
    rect(d, 10, 3, 10, 11, iron_hi)
    # 石缝
    px(d, 7, 5, lo)
    px(d, 8, 6, lo)
    px(d, 8, 9, lo)
    px(d, 13, 5, lo)
    px(d, 13, 9, lo)
    # 顶部铆钉
    px(d, 4, 2, (226, 214, 168, 255))
    px(d, 11, 2, (226, 214, 168, 255))
    save(im, os.path.join(PROPS, "cover_48.png"))


def make_cover_slab():
    """细长可破坏墙：横向木板工事（80×9，显示时 2 倍放大到 160×18 逻辑像素）"""
    w, h = 80, 9
    im = new(w, h)
    d = ImageDraw.Draw(im)
    wood = (122, 86, 52, 255)
    hi = (168, 124, 78, 255)
    lo = (76, 50, 28, 255)
    dark = (46, 32, 22, 255)
    # 主梁
    d.rectangle([1, 0, w - 2, h - 2], fill=wood, outline=OUTLINE)
    # 上沿受光 / 下沿暗面
    d.rectangle([2, 1, w - 3, 2], fill=hi)
    d.rectangle([2, h - 4, w - 3, h - 3], fill=lo)
    # 竖向木桩（每 16px 一根）+ 铁箍
    for x in range(6, w - 4, 16):
        d.rectangle([x, 0, x + 3, h - 2], fill=lo, outline=dark)
        d.rectangle([x + 1, 1, x + 1, h - 4], fill=hi)
        px(d, x + 1, 1, (236, 222, 176, 255))
        px(d, x + 1, h - 3, (236, 222, 176, 255))
    # 板缝
    for x in (16, 46):
        d.line([(x, 4), (x + 12, 4)], fill=lo)
    # 已有的裂纹/缺口（可破坏的读感）
    d.line([(26, 0), (30, 3), (27, 5)], fill=dark)
    d.line([(56, 6), (60, 3), (64, 5)], fill=dark)
    d.point((31, 2), fill=hi)
    d.point((65, 2), fill=hi)
    save(im, os.path.join(PROPS, "cover_slab.png"))


def make_cover_low():
    """矮掩体：一排沙袋/矮木栏（16×8，显示 13×6.5 逻辑）"""
    im = new(16, 8)
    d = ImageDraw.Draw(im)
    d.rectangle([1, 6, 14, 7], fill=(0, 0, 0, 60))
    bag = (122, 128, 140, 255)
    hi = (176, 182, 194, 255)
    lo = (78, 84, 98, 255)
    # 两个沙袋叠起
    for i, (x0, x1) in enumerate(((1, 8), (7, 14))):
        d.rectangle([x0, 2, x1, 6], fill=bag, outline=OUTLINE)
        d.rectangle([x0 + 1, 2, x1 - 1, 3], fill=hi)
        d.rectangle([x0 + 1, 5, x1 - 1, 6], fill=lo)
        d.point((x0 + 3, 4), fill=OUTLINE)
        d.point((x1 - 3, 4), fill=OUTLINE)
        d.point(((x0 + x1) // 2, 4), fill=hi)
    save(im, os.path.join(PROPS, "cover_low.png"))


def make_cover_crack():
    """可破坏掩体：带裂缝的木箱（16×16）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    d.rectangle([1, 14, 14, 15], fill=(0, 0, 0, 70))
    wood = (136, 92, 50, 255)
    hi = (184, 134, 80, 255)
    lo = (88, 56, 30, 255)
    dark = (42, 28, 18, 255)
    rect(d, 1, 2, 14, 13, wood, OUTLINE)
    # 木框
    rect(d, 2, 3, 13, 4, hi)
    rect(d, 2, 11, 13, 12, lo)
    # 斜撑板
    d.line([(3, 10), (12, 4)], fill=hi)
    d.line([(3, 11), (12, 5)], fill=lo)
    # 裂缝（从上贯穿到下）
    d.line([(8, 2), (7, 5), (9, 7), (6, 10), (8, 13)], fill=dark)
    d.point((9, 6), fill=dark)
    d.point((10, 8), fill=lo)
    d.point((5, 9), fill=dark)
    # 缺角碎片
    d.point((4, 3), fill=OUTLINE)
    d.point((12, 10), fill=OUTLINE)
    # 钉
    for p in ((3, 3), (12, 3), (3, 12), (12, 12)):
        px(d, p[0], p[1], (226, 214, 168, 255))
    save(im, os.path.join(PROPS, "cover_crack.png"))


def make_spike():
    """静态尖刺：暗红三角底座 + 三道钢刺（16×14）"""
    im = new(16, 14)
    d = ImageDraw.Draw(im)
    # 阴影
    d.rectangle([1, 12, 14, 13], fill=(0, 0, 0, 70))
    # 三角底座（暗红）
    base = (138, 36, 40, 255)
    base_hi = (188, 62, 66, 255)
    base_lo = (78, 20, 26, 255)
    d.polygon([(1, 12), (8, 2), (15, 12)], fill=base, outline=OUTLINE)
    d.line([(3, 11), (8, 4)], fill=base_hi)
    d.line([(8, 4), (13, 11)], fill=base_lo)
    # 钢刺（三根亮灰）
    steel = (196, 204, 216, 255)
    steel_lo = (104, 112, 128, 255)
    for i, cx in enumerate((4, 8, 12)):
        top = 1 if i == 1 else (3 if i == 0 else 3)
        d.polygon([(cx - 1, 10), (cx, top), (cx + 1, 10)], fill=steel)
        d.line([(cx + 1, 10), (cx, top + 1)], fill=steel_lo)
        d.point((cx, top), fill=(244, 248, 255, 255))
    # 底部斜纹（警示）
    for x in range(3, 13, 2):
        d.point((x, 11), fill=(58, 14, 18, 255))
    save(im, os.path.join(PROPS, "spike.png"))


def _gear_base(im, hub, hub_hi, teeth_hi=(204, 170, 96, 255)):
    d = ImageDraw.Draw(im)
    brass = (150, 118, 62, 255)
    brass_lo = (96, 70, 34, 255)
    # 8 齿
    for (x0, y0, x1, y1) in ((7, 0, 7, 15), (0, 7, 15, 7)):
        d.rectangle([x0, y0, x1, y1], fill=brass)
    for (cx, cy) in ((3, 3), (11, 3), (3, 11), (11, 11)):
        d.rectangle([cx - 1, cy - 1, cx + 1, cy + 1], fill=brass_lo)
    # 齿轮环
    d.ellipse([1, 1, 14, 14], fill=brass, outline=OUTLINE)
    d.arc([2, 2, 13, 13], 200, 340, fill=teeth_hi)
    d.arc([2, 2, 13, 13], 20, 160, fill=brass_lo)
    # 中心轮毂
    d.ellipse([4, 4, 11, 11], fill=hub, outline=OUTLINE)
    d.arc([5, 5, 10, 10], 200, 330, fill=hub_hi)
    return d


def make_gear_supply():
    """补给机关：黄铜齿轮 + 红心白十字（16×16）"""
    im = new(16, 16)
    d = _gear_base(im, (202, 70, 70, 255), (244, 128, 122, 255))
    # 白色医疗十字
    white = (246, 246, 250, 255)
    d.rectangle([7, 6, 8, 10], fill=white)
    d.rectangle([6, 7, 9, 8], fill=white)
    d.point((7, 6), fill=(255, 255, 255, 255))
    save(im, os.path.join(PROPS, "gear_supply.png"))


def make_gear_gate():
    """闸门机关：黄铜齿轮 + 橙色拉杆（16×16）"""
    im = new(16, 16)
    d = _gear_base(im, (230, 150, 56, 255), (255, 206, 110, 255))
    # 拉杆（斜杠 + 圆球）
    lever = (42, 30, 20, 255)
    d.line([(6, 10), (10, 5)], fill=lever, width=2)
    d.ellipse([9, 2, 12, 5], fill=(250, 190, 84, 255), outline=OUTLINE)
    d.point((10, 3), fill=(255, 240, 190, 255))
    save(im, os.path.join(PROPS, "gear_gate.png"))


# ---------------------------------------------------------------------------
# 据点功能图标（16×16，替换原 8×8 被 2 倍拉伸糊掉的图）
# ---------------------------------------------------------------------------
def make_town_forge():
    """锻造台：铁砧 + 炉火（铁砧深灰，台面亮，底部炉火橙红）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    # 底座石台
    rect(d, 1, 12, 14, 15, (86, 82, 92, 255), OUTLINE)
    rect(d, 2, 12, 13, 12, (132, 128, 140, 255))
    # 炉火（橙黄）
    for x, col in ((3, (226, 98, 38, 255)), (4, (250, 156, 54, 255)), (5, (255, 206, 96, 255)), (6, (250, 156, 54, 255))):
        d.line([(x, 12), (x, 9 + (x % 2))], fill=col)
    # 铁砧
    iron = (78, 88, 104, 255)
    iron_hi = (150, 164, 184, 255)
    iron_lo = (42, 48, 60, 255)
    # 砧面（宽，带尖角）
    d.polygon([(1, 5), (14, 5), (13, 8), (4, 8)], fill=iron, outline=OUTLINE)
    d.line([(2, 6), (13, 6)], fill=iron_hi)
    # 砧颈
    rect(d, 5, 8, 9, 10, iron, OUTLINE)
    # 砧座
    d.polygon([(3, 11), (11, 11), (12, 12), (2, 12)], fill=iron_lo, outline=OUTLINE)
    # 锤子（右上角，斜放）
    d.line([(11, 1), (13, 4)], fill=(122, 84, 48, 255))
    rect(d, 10, 0, 13, 2, (164, 172, 188, 255), OUTLINE)
    save(im, os.path.join(TOWN, "town_forge.png"))


def make_town_npc():
    """林：绿衣棕发的角色半身（目标可辨认的人形图标）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    skin = (232, 190, 150, 255)
    skin_lo = (186, 140, 106, 255)
    hair = (110, 68, 40, 255)
    hair_hi = (152, 100, 62, 255)
    green = (62, 168, 118, 255)
    green_hi = (96, 210, 158, 255)
    green_lo = (36, 112, 78, 255)
    # 披肩/肩部（底部）
    d.polygon([(1, 15), (2, 11), (5, 9), (10, 9), (13, 11), (14, 15)], fill=green, outline=OUTLINE)
    d.line([(3, 11), (5, 10)], fill=green_hi)
    d.line([(2, 14), (3, 12)], fill=green_lo)
    # 脖子
    rect(d, 6, 8, 9, 10, skin_lo)
    # 脸
    d.ellipse([3, 3, 12, 10], fill=skin, outline=OUTLINE)
    # 头发（顶部+刘海）
    d.pieslice([2, 1, 13, 10], 180, 360, fill=hair, outline=OUTLINE)
    d.line([(4, 3), (8, 3)], fill=hair_hi)
    rect(d, 3, 4, 4, 6, hair)
    rect(d, 11, 4, 12, 6, hair)
    # 眼睛
    px(d, 6, 6, (36, 28, 24, 255))
    px(d, 9, 6, (36, 28, 24, 255))
    px(d, 6, 5, (255, 255, 255, 255))
    px(d, 9, 5, (255, 255, 255, 255))
    # 腮红 / 嘴
    px(d, 5, 8, (232, 150, 140, 255))
    px(d, 10, 8, (232, 150, 140, 255))
    d.line([(7, 8), (8, 8)], fill=(150, 70, 60, 255))
    # 披肩领口金色扣
    px(d, 7, 11, (246, 208, 110, 255))
    px(d, 8, 11, (246, 208, 110, 255))
    save(im, os.path.join(TOWN, "town_npc.png"))


def make_town_archive():
    """档案室：书架 + 卷轴 + 羽毛笔（木质棕 + 羊皮纸金）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    wood = (112, 72, 44, 255)
    wood_hi = (158, 108, 68, 255)
    wood_lo = (66, 42, 26, 255)
    rect(d, 1, 1, 14, 15, wood, OUTLINE)
    rect(d, 2, 2, 13, 2, wood_hi)
    # 三层书架
    for i, y in enumerate((5, 9, 13)):
        rect(d, 2, y, 13, y, wood_lo)
    # 书（竖排小色块）
    books = [
        (2, 3, 3, 4, (196, 92, 72, 255)),
        (4, 2, 5, 4, (224, 190, 110, 255)),
        (6, 3, 7, 4, (92, 150, 184, 255)),
        (9, 2, 10, 4, (224, 190, 110, 255)),
        (11, 3, 12, 4, (148, 114, 186, 255)),
        (2, 6, 4, 8, (92, 150, 184, 255)),
        (5, 7, 6, 8, (196, 92, 72, 255)),
        (8, 6, 9, 8, (224, 190, 110, 255)),
        (10, 6, 12, 8, (96, 168, 112, 255)),
        (3, 10, 4, 12, (224, 190, 110, 255)),
        (6, 11, 7, 12, (148, 114, 186, 255)),
        (9, 10, 10, 12, (196, 92, 72, 255)),
        (11, 10, 12, 12, (92, 150, 184, 255)),
    ]
    for (x0, y0, x1, y1, col) in books:
        rect(d, x0, y0, x1, y1, col)
        d.point((x0, y0), fill=(255, 240, 210, 255))
    # 底部摊开的卷轴 + 羽毛笔
    rect(d, 3, 14, 11, 15, (236, 222, 186, 255), OUTLINE)
    d.line([(11, 12), (13, 9)], fill=(236, 232, 240, 255))
    d.point((13, 8), fill=(250, 250, 255, 255))
    save(im, os.path.join(TOWN, "town_archive.png"))


def make_town_portal():
    """出发营地：传送漩涡（紫蓝环 + 暖金核心 + 旋转臂）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    # 外圈石环
    stone = (96, 88, 120, 255)
    stone_hi = (150, 142, 186, 255)
    d.ellipse([0, 0, 15, 15], fill=stone, outline=OUTLINE)
    d.arc([1, 1, 14, 14], 200, 330, fill=stone_hi)
    # 漩涡底
    purple = (88, 58, 156, 255)
    purple_hi = (150, 110, 230, 255)
    d.ellipse([2, 2, 13, 13], fill=purple, outline=OUTLINE)
    # 漩涡臂
    d.arc([3, 3, 12, 12], 0, 200, fill=purple_hi)
    d.arc([4, 4, 11, 11], 190, 20, fill=purple_hi)
    # 核心（暖金）
    d.ellipse([6, 6, 9, 9], fill=(255, 210, 110, 255))
    px(d, 7, 7, (255, 250, 220, 255))
    px(d, 8, 8, (236, 160, 70, 255))
    # 外溢光点
    px(d, 1, 4, (190, 160, 250, 255))
    px(d, 14, 11, (190, 160, 250, 255))
    px(d, 11, 1, (190, 160, 250, 255))
    save(im, os.path.join(TOWN, "town_portal.png"))


def make_town_reset():
    """调试石：符文石碑（青灰石板 + 青色符文 + 苔）"""
    im = new(16, 16)
    d = ImageDraw.Draw(im)
    stone = (92, 100, 112, 255)
    stone_hi = (148, 158, 172, 255)
    stone_lo = (58, 64, 76, 255)
    # 石碑（上窄下宽）
    d.polygon([(4, 1), (12, 1), (14, 14), (2, 14)], fill=stone, outline=OUTLINE)
    d.line([(5, 2), (10, 2)], fill=stone_hi)
    d.line([(3, 10), (4, 13)], fill=stone_lo)
    # 底座
    rect(d, 1, 14, 14, 15, stone_lo, OUTLINE)
    # 青色符文（圆环 + 竖线）
    cyan = (102, 246, 236, 255)
    d.ellipse([6, 4, 10, 8], outline=cyan)
    d.line([(8, 8), (8, 12)], fill=cyan)
    d.line([(6, 10), (10, 10)], fill=cyan)
    d.point((7, 5), fill=(200, 255, 250, 255))
    # 苔藓
    px(d, 2, 14, (96, 140, 82, 255))
    px(d, 3, 13, (96, 140, 82, 255))
    px(d, 13, 14, (96, 140, 82, 255))
    save(im, os.path.join(TOWN, "town_reset.png"))


if __name__ == "__main__":
    make_cover_32()
    make_cover_48()
    make_cover_slab()
    make_cover_low()
    make_cover_crack()
    make_spike()
    make_gear_supply()
    make_gear_gate()
    make_town_forge()
    make_town_npc()
    make_town_archive()
    make_town_portal()
    make_town_reset()
    n = 0
    for d in (PROPS, TOWN):
        for f in os.listdir(d):
            if f.endswith(".png"):
                n += 1
    print("generated battle props + town icons in", PROPS)
