# -*- coding: utf-8 -*-
"""
gen_weapon_icons.py — 武器图标（地面掉落 / 背包用）
--------------------------------------------------------------
原来的武器掉落是「旋转菱形 + 若干道竖线表示是第几把武器」——
玩家根本认不出是什么武器，和地上道具的像素图标也完全不统一。

这里给 8 把武器各画一枚 16×16 像素图标，一眼能认出：
  machete 柴刀 / staff 长棍 / iron_ruler 铁尺 / cleaver 砍刀
  twin_blades 双匕 / warhammer 重锤 / spear 长枪 / sling 投石索

规则：整数像素、无抗锯齿、固定内容（重复运行结果一致）。
"""
from PIL import Image, ImageDraw
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sprites", "weapons")
os.makedirs(OUT, exist_ok=True)

OUTLINE = (20, 18, 24, 255)
STEEL = (188, 198, 212, 255)
STEEL_HI = (236, 242, 250, 255)
STEEL_LO = (108, 118, 132, 255)
WOOD = (122, 84, 50, 255)
WOOD_HI = (166, 118, 72, 255)
WOOD_LO = (74, 48, 26, 255)
BRASS = (198, 160, 82, 255)
BRASS_HI = (240, 208, 128, 255)
LEATHER = (96, 68, 46, 255)


def new():
    return Image.new("RGBA", (16, 16), (0, 0, 0, 0))


def save(im, name):
    im.save(os.path.join(OUT, name + ".png"))


def make_machete():
    """柴刀：细长弧刃，刀头明显上钩（弯刀轮廓）+ 深色木柄。
    刻意做成「细长带钩」，与砍刀的「厚背方头」、铁尺的「横放方条」三种轮廓互不混淆。"""
    im = new()
    d = ImageDraw.Draw(im)
    # 刀身：细长、下缘内弧、刀头向右上勾出尖
    d.polygon([
        (4, 12), (5, 13),          # 靠近护手的根部
        (10, 8), (12, 6),          # 刃身下缘往上走
        (14, 3),                   # 上勾的刀尖
        (12, 4), (9, 7), (5, 11),  # 刀背上缘折回
    ], fill=STEEL, outline=OUTLINE)
    # 弧刃口高光（下缘）
    d.line([(5, 13), (10, 8), (12, 6), (14, 3)], fill=STEEL_HI)
    # 刀背暗面（上缘）
    d.line([(5, 11), (9, 7), (12, 4)], fill=STEEL_LO)
    # 木柄（左下，明显比刀身暗且粗）
    d.line([(1, 14), (4, 12)], fill=WOOD, width=2)
    d.line([(1, 14), (3, 13)], fill=WOOD_HI)
    d.point((1, 15), fill=WOOD_LO)
    d.point((4, 12), fill=BRASS)   # 护手
    save(im, "machete")


def make_staff():
    """长棍：竖立木棍 + 两端金属包头 + 中段缠绕（与斜置刀剑明确区分）"""
    im = new()
    d = ImageDraw.Draw(im)
    d.rectangle([7, 2, 9, 14], fill=WOOD, outline=OUTLINE)
    d.rectangle([7, 2, 7, 14], fill=WOOD_HI)
    d.rectangle([9, 3, 9, 13], fill=WOOD_LO)
    # 两端包头
    d.rectangle([6, 1, 10, 3], fill=BRASS, outline=OUTLINE)
    d.rectangle([6, 13, 10, 15], fill=BRASS, outline=OUTLINE)
    d.point((7, 2), fill=BRASS_HI)
    d.point((7, 14), fill=BRASS_HI)
    # 中段皮革缠绕
    d.rectangle([6, 7, 10, 9], fill=LEATHER, outline=OUTLINE)
    d.point((7, 8), fill=(138, 104, 74, 255))
    save(im, "staff")


def make_iron_ruler():
    """铁尺：横放的长方钢条 + 一排刻度（横置是为了和所有刀剑的斜置轮廓区分）"""
    im = new()
    d = ImageDraw.Draw(im)
    # 尺身：横长矩形，上缘受光、下缘暗
    d.rectangle([1, 6, 14, 10], fill=STEEL, outline=OUTLINE)
    d.line([(2, 6), (13, 6)], fill=STEEL_HI)
    d.line([(2, 10), (13, 10)], fill=STEEL_LO)
    # 刻度：从下缘往上，长短交替
    for i in range(6):
        x = 3 + i * 2
        ln = 2 if i % 2 == 0 else 1
        d.line([(x, 9), (x, 9 - ln)], fill=(46, 52, 64, 255))
    # 一端握把（皮革缠）
    d.rectangle([1, 5, 3, 11], fill=LEATHER, outline=OUTLINE)
    d.point((2, 7), fill=(138, 104, 74, 255))
    d.point((2, 9), fill=(138, 104, 74, 255))
    save(im, "iron_ruler")


def make_cleaver():
    """砍刀：厚背方头大刀"""
    im = new()
    d = ImageDraw.Draw(im)
    # 厚刀身（方形，刀背厚）
    d.polygon([(4, 14), (11, 4), (14, 4), (14, 7), (5, 15)], fill=STEEL, outline=OUTLINE)
    d.line([(4, 14), (11, 4)], fill=STEEL_HI)
    d.line([(11, 4), (14, 4)], fill=STEEL_LO)
    # 刃口
    d.line([(5, 15), (14, 7)], fill=STEEL_HI)
    # 柄
    d.line([(2, 15), (5, 13)], fill=WOOD, width=2)
    d.point((2, 15), fill=WOOD_LO)
    save(im, "cleaver")


def make_twin_blades():
    """双匕：两把短刃交叉"""
    im = new()
    d = ImageDraw.Draw(im)
    # 左刃
    d.polygon([(3, 13), (4, 14), (10, 5), (9, 4)], fill=STEEL, outline=OUTLINE)
    d.line([(3, 13), (9, 4)], fill=STEEL_HI)
    # 右刃
    d.polygon([(13, 13), (12, 14), (6, 5), (7, 4)], fill=STEEL, outline=OUTLINE)
    d.line([(13, 13), (7, 4)], fill=STEEL_LO)
    # 交叉护手
    d.point((8, 9), fill=BRASS)
    d.point((8, 10), fill=BRASS_HI)
    # 两个柄
    d.line([(2, 14), (4, 12)], fill=WOOD, width=2)
    d.line([(14, 14), (12, 12)], fill=WOOD, width=2)
    save(im, "twin_blades")


def make_warhammer():
    """重锤：短柄 + 大方形锤头"""
    im = new()
    d = ImageDraw.Draw(im)
    # 锤头（左上大块）
    d.rectangle([2, 2, 9, 8], fill=STEEL, outline=OUTLINE)
    d.rectangle([3, 3, 8, 4], fill=STEEL_HI)
    d.rectangle([3, 6, 8, 7], fill=STEEL_LO)
    # 锤头侧面
    d.rectangle([9, 4, 10, 6], fill=STEEL_LO)
    # 铆钉
    d.point((5, 5), fill=BRASS)
    d.point((7, 5), fill=BRASS)
    # 柄（斜向右下）
    d.line([(8, 8), (14, 14)], fill=WOOD, width=2)
    d.line([(8, 8), (13, 13)], fill=WOOD_HI)
    d.point((14, 14), fill=WOOD_LO)
    save(im, "warhammer")


def make_spear():
    """长枪：细长杆 + 三角枪头"""
    im = new()
    d = ImageDraw.Draw(im)
    # 杆
    d.line([(2, 14), (11, 5)], fill=WOOD, width=2)
    d.line([(2, 14), (10, 6)], fill=WOOD_HI)
    # 枪头（三角）
    d.polygon([(10, 6), (14, 1), (13, 5)], fill=STEEL, outline=OUTLINE)
    d.line([(11, 5), (14, 1)], fill=STEEL_HI)
    # 枪头下的缨/绑带
    d.line([(9, 7), (11, 5)], fill=BRASS, width=2)
    d.point((2, 14), fill=WOOD_LO)
    save(im, "spear")


def make_sling():
    """投石索：皮兜 + 两根绳 + 石子"""
    im = new()
    d = ImageDraw.Draw(im)
    # 皮兜（中间）
    d.polygon([(5, 8), (10, 8), (9, 12), (6, 12)], fill=LEATHER, outline=OUTLINE)
    d.line([(6, 9), (9, 9)], fill=(138, 104, 74, 255))
    # 两根绳（向上分叉）
    d.line([(6, 8), (3, 3)], fill=(198, 178, 140, 255))
    d.line([(9, 8), (12, 3)], fill=(198, 178, 140, 255))
    # 石子（在兜里）
    d.ellipse([7, 9, 9, 11], fill=(150, 148, 142, 255), outline=OUTLINE)
    d.point((7, 9), fill=(196, 194, 188, 255))
    # 绳端小环
    d.point((3, 3), fill=BRASS)
    d.point((12, 3), fill=BRASS)
    save(im, "sling")


if __name__ == "__main__":
    make_machete()
    make_staff()
    make_iron_ruler()
    make_cleaver()
    make_twin_blades()
    make_warhammer()
    make_spear()
    make_sling()
    print("weapon icons ->", OUT)
