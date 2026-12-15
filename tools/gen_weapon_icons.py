# -*- coding: utf-8 -*-
"""
武器掉落物像素图标（16×16 RGBA，透明底）
================================================
战斗里地上的武器掉落物原来是旋转菱形 + 竖线数量表示武器（根本认不出是什么）。
这里为 data/weapons.json 的 8 把武器各画一枚 16×16 像素图标，
weapon_pickup.gd 直接贴到掉落物上；品质仍用外圈光晕颜色表示（粗制白/优良蓝/传世金）。

用法：
    python tools/gen_weapon_icons.py
    godot --headless --path D:\\works\\games --import
"""
from PIL import Image, ImageDraw
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sprites", "weapons")
SHOTS = os.path.join(ROOT, "_shots")

OUTLINE = (24, 20, 18, 255)
STEEL = (196, 202, 212, 255)
STEEL_HI = (238, 240, 246, 255)
STEEL_DK = (128, 136, 148, 255)
IRON = (104, 108, 118, 255)
IRON_DK = (64, 66, 74, 255)
WOOD = (150, 112, 74, 255)
WOOD_LT = (192, 152, 104, 255)
WOOD_DK = (100, 72, 46, 255)
GOLD = (214, 170, 88, 255)
GOLD_LT = (250, 220, 148, 255)
LEATHER = (122, 82, 54, 255)
RED = (172, 62, 50, 255)


def new(size=16):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def outline(im, color=OUTLINE):
    """给所有不透明像素外侧加 1px 描边。"""
    src = im.copy()
    w, h = im.size
    px = im.load()
    spx = src.load()
    for y in range(h):
        for x in range(w):
            if spx[x, y][3] != 0:
                continue
            near = False
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and spx[nx, ny][3] > 128:
                    near = True
                    break
            if near:
                px[x, y] = color
    return im


def save(im, name):
    os.makedirs(OUT, exist_ok=True)
    im.save(os.path.join(OUT, name + ".png"))


def bladed(name, blade_w, tip_len, handle_cols, guard=True):
    """斜置刀（左下握柄 → 右上刀尖）。"""
    im, d = new()
    # 握柄：左下 45° 粗线
    d.line([(2, 13), (5, 10)], fill=LEATHER, width=2)
    d.line([(2, 13), (3, 12)], fill=WOOD_DK)
    # 护手
    if guard:
        d.line([(4, 9), (7, 12)], fill=GOLD, width=1)
        d.point((5, 9), fill=GOLD_LT)
    # 刀身：从 (6,9) 到 (13,2)
    for i in range(7):
        x = 6 + i
        y = 9 - i
        d.point((x, y), fill=STEEL)
        d.point((x, y - 1), fill=STEEL_HI)
        d.point((x + 1, y), fill=STEEL_DK)
    # 刀尖
    d.point((14, 1), fill=STEEL_HI)
    # 刀背高光
    for i in range(1, 6):
        d.point((6 + i, 9 - i - 1), fill=STEEL_HI)
    return im


def make_machete():
    """柴刀：宽刃、弧背、木柄。"""
    im, d = new()
    d.line([(2, 13), (4, 11)], fill=WOOD, width=2)
    d.point((2, 13), fill=LEATHER)
    d.point((3, 12), fill=WOOD_DK)
    # 宽刀身：左上斜切
    d.polygon([(4, 10), (6, 11), (13, 4), (12, 2), (9, 3), (4, 8)], fill=STEEL)
    d.line([(5, 9), (11, 3)], fill=STEEL_HI)
    d.line([(7, 10), (13, 4)], fill=STEEL_DK)
    d.point((12, 2), fill=STEEL_HI)
    d.point((4, 10), fill=IRON)
    return outline(im)


def make_staff():
    """长棍：竖着的木棍 + 铜包头。"""
    im, d = new()
    d.line([(5, 14), (10, 1)], fill=WOOD, width=2)
    d.line([(5, 13), (10, 2)], fill=WOOD_LT, width=1)
    for i in range(3):
        d.point((4 + i, 14 - i - 1), fill=WOOD_DK)
    # 铜包头
    d.rectangle([8, 0, 11, 2], fill=GOLD)
    d.point((9, 1), fill=GOLD_LT)
    d.point((10, 0), fill=GOLD_LT)
    # 布条
    d.point((8, 4), fill=RED)
    d.point((7, 5), fill=RED)
    return outline(im)


def make_iron_ruler():
    """铁尺：暗铁直尺，刻度和红点标记。"""
    im, d = new()
    d.polygon([(3, 13), (12, 1), (14, 3), (5, 14)], fill=IRON)
    d.line([(4, 12), (12, 2)], fill=STEEL_HI)
    d.line([(5, 13), (13, 3)], fill=IRON_DK)
    # 刻度
    for i in range(1, 6):
        x = 3 + i * 1 + 0
        y = 13 - i
        d.point((x + 1, y + 1), fill=STEEL_DK)
    # 红点标记
    d.point((8, 8), fill=RED)
    d.point((9, 7), fill=RED)
    return outline(im)


def make_cleaver():
    """砍刀：方头厚背。"""
    im, d = new()
    d.line([(3, 13), (5, 11)], fill=WOOD_DK, width=2)
    d.rectangle([4, 9, 6, 11], fill=IRON_DK)
    # 方形刀身
    d.polygon([(5, 10), (9, 1), (14, 3), (12, 8), (7, 12)], fill=STEEL)
    d.line([(6, 9), (10, 2)], fill=STEEL_HI)
    d.line([(8, 11), (13, 3)], fill=STEEL_DK)
    d.rectangle([10, 1, 13, 3], fill=STEEL_HI)
    # 挂孔
    d.point((12, 5), fill=OUTLINE)
    return outline(im)


def make_twin_blades():
    """双匕：两把交叉短刃。"""
    im, d = new()
    # 左刃
    d.line([(2, 13), (4, 11)], fill=LEATHER, width=1)
    d.line([(4, 10), (11, 4)], fill=STEEL, width=2)
    d.line([(5, 9), (10, 5)], fill=STEEL_HI, width=1)
    d.point((12, 3), fill=STEEL_HI)
    d.line([(3, 10), (6, 12)], fill=GOLD, width=1)
    # 右刃
    d.line([(13, 13), (11, 11)], fill=LEATHER, width=1)
    d.line([(11, 10), (4, 4)], fill=IRON, width=2)
    d.line([(10, 9), (5, 5)], fill=STEEL_DK, width=1)
    d.point((3, 3), fill=STEEL)
    d.line([(12, 10), (9, 12)], fill=GOLD, width=1)
    return outline(im)


def make_warhammer():
    """重锤：大锤头 + 木柄。"""
    im, d = new()
    d.line([(3, 14), (9, 6)], fill=WOOD, width=2)
    d.line([(3, 13), (8, 6)], fill=WOOD_LT, width=1)
    d.point((3, 14), fill=LEATHER)
    # 锤头（横置）
    d.polygon([(6, 5), (10, 1), (14, 3), (12, 7), (9, 8)], fill=IRON)
    d.line([(8, 4), (12, 2)], fill=STEEL_HI)
    d.line([(10, 7), (13, 4)], fill=IRON_DK)
    # 铜箍
    d.point((7, 7), fill=GOLD)
    d.point((8, 8), fill=GOLD_LT)
    return outline(im)


def make_spear():
    """长枪：超长木杆 + 三角枪尖 + 红缨。"""
    im, d = new()
    d.line([(1, 14), (11, 4)], fill=WOOD, width=1)
    d.line([(2, 14), (12, 5)], fill=WOOD_LT, width=1)
    # 枪尖
    d.polygon([(10, 3), (15, 0), (13, 6), (11, 5)], fill=STEEL)
    d.line([(11, 3), (14, 1)], fill=STEEL_HI)
    d.point((10, 4), fill=STEEL_DK)
    # 红缨
    d.point((11, 6), fill=RED)
    d.point((10, 7), fill=RED)
    d.point((12, 7), fill=RED)
    d.point((11, 7), fill=(220, 90, 70, 255))
    return outline(im)


def make_sling():
    """投石索：皮兜 + 两条绳。"""
    im, d = new()
    # 两条绳
    d.line([(2, 2), (8, 8)], fill=(156, 124, 84, 255), width=1)
    d.line([(13, 2), (8, 8)], fill=(156, 124, 84, 255), width=1)
    # 皮兜
    d.polygon([(5, 8), (11, 8), (12, 12), (8, 14), (4, 12)], fill=LEATHER)
    d.line([(6, 9), (10, 9)], fill=WOOD_LT)
    d.line([(5, 12), (11, 12)], fill=WOOD_DK)
    # 石子
    d.ellipse([6, 9, 10, 13], fill=STEEL_DK)
    d.point((7, 10), fill=STEEL_HI)
    d.point((8, 10), fill=STEEL)
    return outline(im)


def make_contact():
    names = ["machete", "staff", "iron_ruler", "cleaver", "twin_blades", "warhammer", "spear", "sling"]
    s = 8
    sheet = Image.new("RGBA", (len(names) * (16 * s + 10) + 10, 16 * s + 20), (46, 38, 30, 255))
    for i, n in enumerate(names):
        p = os.path.join(OUT, n + ".png")
        if os.path.exists(p):
            im = Image.open(p).convert("RGBA").resize((16 * s, 16 * s), Image.NEAREST)
            sheet.alpha_composite(im, (10 + i * (16 * s + 10), 10))
    sheet.save(os.path.join(SHOTS, "weapon_icons_contact.png"))


def main():
    save(make_machete(), "machete")
    save(make_staff(), "staff")
    save(make_iron_ruler(), "iron_ruler")
    save(make_cleaver(), "cleaver")
    save(make_twin_blades(), "twin_blades")
    save(make_warhammer(), "warhammer")
    save(make_spear(), "spear")
    save(make_sling(), "sling")
    make_contact()
    print("weapon icons generated into", OUT)


if __name__ == "__main__":
    main()
