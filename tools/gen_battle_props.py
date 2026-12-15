# -*- coding: utf-8 -*-
"""
战斗场景物件贴图重绘（替代 8×8 占位色块）
================================================
输出到 assets/sprites/props/ 下（RGBA，透明底，nearest 放大）：
  cover_solid(20×20) / cover_wide(24×16) / cover_tall(14×64) / cover_low(26×13) / cover_breakable(18×18)
  slab_h(80×9) / slab_v(9×80)
  spike(18×16) / trap_periodic_off(17×14) / trap_periodic_on(17×14)
  gear_supply(20×20) / gear_gate(20×20)
  hex_gate_open(23×20) / hex_gate_closed(23×20) / core(20×20) / portal(20×20) / door(24×20)

原 8×8 占位图（gen_placeholder.gd 画的）仅 4~5 种颜色、被拉伸到 38~200 屏幕像素，
在重绘后的背景/角色旁明显是占位感。这里按像素密度约 2 屏幕像素 / 纹素绘制，
配色与战斗 HUD（暖棕 / 琥珀 / 暖白）和六地点中景层统一。

用法：
    python tools/gen_battle_props.py
    godot --headless --path D:\\works\\games --import
"""
from PIL import Image, ImageDraw
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sprites", "props")
SHOTS = os.path.join(ROOT, "_shots")

# ---------- 调色板 ----------
OUTLINE = (26, 20, 15, 255)
# 石材
ST_TOP = (176, 157, 128, 255)
ST_TOP_HI = (208, 190, 158, 255)
ST_TOP_LO = (150, 133, 108, 255)
ST_FRONT = (122, 106, 86, 255)
ST_FRONT_DK = (98, 84, 68, 255)
ST_SHADOW = (70, 58, 46, 255)
ST_SEAM = (58, 48, 38, 255)
MOSS = (106, 118, 74, 255)
MOSS_DK = (78, 88, 56, 255)
# 木材
WD_LIGHT = (186, 152, 108, 255)
WD_TOP = (160, 124, 84, 255)
WD_MID = (126, 94, 64, 255)
WD_DK = (92, 67, 45, 255)
WD_SHADE = (66, 47, 32, 255)
WD_SEAM = (52, 37, 25, 255)
# 金属
MT = (110, 110, 120, 255)
MT_HI = (168, 170, 182, 255)
MT_DK = (70, 70, 80, 255)
MT_OUT = (36, 34, 38, 255)
RIVET = (214, 198, 158, 255)
BRASS = (178, 132, 70, 255)
BRASS_HI = (232, 196, 122, 255)
# 沙袋
SB_LIGHT = (158, 146, 104, 255)
SB_MID = (132, 122, 86, 255)
SB_DK = (98, 90, 62, 255)
SB_SHADE = (72, 66, 46, 255)


def new(w, h):
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def chamfer_rect(d, x0, y0, x1, y1, fill, cut=1):
    """切角矩形（像素风圆角）。坐标含端点。"""
    pts = [(x0 + cut, y0), (x1 - cut, y0), (x1, y0 + cut), (x1, y1 - cut),
           (x1 - cut, y1), (x0 + cut, y1), (x0, y1 - cut), (x0, y0 + cut)]
    d.polygon(pts, fill=fill)


def poke(im, x, y, c):
    if 0 <= x < im.width and 0 <= y < im.height:
        im.putpixel((x, y), c)


def save(im, name):
    p = os.path.join(OUT, name + ".png")
    im.save(p)
    return im


# =====================================================================
# 掩体
# =====================================================================
def make_cover_solid():
    """20×20：方形大石块（城墙残块 / 路边石墩）顶面受光、正面背光、砖缝、青苔。"""
    w, h = 20, 20
    im, d = new(w, h)
    chamfer_rect(d, 1, 1, 18, 18, OUTLINE, 2)
    chamfer_rect(d, 2, 2, 17, 17, ST_FRONT, 1)
    # 顶面（受光）
    d.rectangle([2, 2, 17, 7], fill=ST_TOP)
    d.line([3, 2, 15, 2], fill=ST_TOP_HI)
    d.line([3, 3, 14, 3], fill=ST_TOP_LO)
    # 顶面裂痕 / 缺口
    for x, y in [(11, 4), (12, 5), (12, 6), (13, 6)]:
        poke(im, x, y, ST_SEAM)
    poke(im, 13, 5, ST_TOP_LO)
    poke(im, 6, 4, ST_TOP_HI)
    # 顶面与前立面交界
    d.line([2, 8, 17, 8], fill=ST_SHADOW)
    d.line([2, 7, 17, 7], fill=ST_TOP_LO)
    # 前立面砖缝
    d.line([2, 12, 17, 12], fill=ST_SEAM)
    d.line([8, 9, 8, 12], fill=ST_SEAM)
    d.line([13, 13, 13, 17], fill=ST_SEAM)
    d.line([4, 13, 4, 17], fill=ST_FRONT_DK)
    # 底部阴影
    d.line([3, 17, 16, 17], fill=ST_SHADOW)
    d.line([17, 4, 17, 16], fill=ST_FRONT_DK)
    # 高光：左上角石棱
    poke(im, 2, 3, ST_TOP_HI)
    poke(im, 3, 4, ST_TOP_HI)
    # 青苔
    for x, y, c in [(3, 9, MOSS), (4, 10, MOSS), (3, 10, MOSS_DK), (15, 15, MOSS),
                    (16, 15, MOSS_DK), (15, 16, MOSS), (9, 16, MOSS_DK)]:
        poke(im, x, y, c)
    return save(im, "cover_solid")


def make_cover_wide():
    """24×16：宽石墙段（两层砖）。"""
    w, h = 24, 16
    im, d = new(w, h)
    chamfer_rect(d, 0, 1, 23, 14, OUTLINE, 1)
    chamfer_rect(d, 1, 2, 22, 13, ST_FRONT, 1)
    # 顶面
    d.rectangle([1, 2, 22, 5], fill=ST_TOP)
    d.line([2, 2, 20, 2], fill=ST_TOP_HI)
    d.line([2, 5, 21, 5], fill=ST_TOP_LO)
    # 顶面缺口
    for x, y in [(9, 3), (10, 3), (10, 4), (16, 4)]:
        poke(im, x, y, ST_SEAM)
    # 立面
    d.line([1, 6, 22, 6], fill=ST_SHADOW)
    d.rectangle([1, 7, 22, 13], fill=ST_FRONT)
    d.line([2, 10, 21, 10], fill=ST_SEAM)
    # 错缝竖纹
    for x in [7, 15]:
        d.line([x, 7, x, 9], fill=ST_SEAM)
    for x in [4, 12, 19]:
        d.line([x, 11, x, 13], fill=ST_SEAM)
    d.line([2, 13, 21, 13], fill=ST_SHADOW)
    # 右缘背光
    d.line([22, 3, 22, 12], fill=ST_FRONT_DK)
    # 苔
    for x, y, c in [(2, 11, MOSS), (3, 12, MOSS_DK), (19, 7, MOSS_DK), (20, 7, MOSS)]:
        poke(im, x, y, c)
    return save(im, "cover_wide")


def make_cover_tall():
    """14×64：竖立木石路障（竖板 + 两道铁箍），用于两侧夹墙。"""
    w, h = 14, 64
    im, d = new(w, h)
    chamfer_rect(d, 0, 2, 13, 62, OUTLINE, 1)
    # 竖板底色（每块板略微不同明度）
    planks = [(1, 3, WD_MID), (4, 3, WD_TOP), (7, 3, WD_MID), (10, 3, WD_DK)]
    # 4 块板：x=1..3, 4..6, 7..9, 10..12
    cols = [WD_TOP, WD_MID, WD_TOP, WD_MID]
    for i, x0 in enumerate([1, 4, 7, 10]):
        d.rectangle([x0, 3, x0 + 2, 62], fill=cols[i])
        # 板缝
        if i > 0:
            d.line([x0 - 1, 3, x0 - 1, 62], fill=WD_SEAM)
        # 顶部斜切高光
        poke(im, x0, 3, WD_LIGHT)
        poke(im, x0 + 1, 3, WD_LIGHT)
        # 木纹：纵向不规则浅/深点
        for yy in range(7, 60, 5):
            cx = x0 + (yy * 7 + i * 3) % 3
            poke(im, cx, yy, WD_DK if i % 2 == 0 else WD_LIGHT)
    # 顶部切角（模拟削尖木桩的斜肩）
    for x0 in [1, 4, 7, 10]:
        poke(im, x0, 2, OUTLINE)
        poke(im, x0 + 2, 2, OUTLINE)
    d.line([1, 3, 12, 3], fill=WD_LIGHT)
    # 铁箍两道
    for y0 in (16, 46):
        d.rectangle([0, y0, 13, y0 + 3], fill=MT_DK)
        d.line([1, y0, 12, y0], fill=MT_HI)
        d.line([1, y0 + 3, 12, y0 + 3], fill=MT_OUT)
        d.line([0, y0, 0, y0 + 3], fill=MT_OUT)
        d.line([13, y0, 13, y0 + 3], fill=MT_OUT)
        for x in (2, 6, 11):
            poke(im, x, y0 + 1, RIVET)
            poke(im, x, y0 + 2, MT_DK)
    # 底部压暗
    d.line([1, 61, 12, 61], fill=WD_SHADE)
    d.line([1, 62, 12, 62], fill=OUTLINE)
    return save(im, "cover_tall")


def make_cover_low():
    """26×13：沙袋矮掩体（下排 3 只、上排 2 只叠压）。"""
    w, h = 26, 13
    im, d = new(w, h)

    def bag(x0, y0, x1, y1, mid, light, dark):
        d.rounded_rectangle([x0, y0, x1, y1], radius=2, fill=OUTLINE)
        d.rounded_rectangle([x0 + 1, y0 + 1, x1 - 1, y1 - 1], radius=1, fill=mid)
        d.line([x0 + 2, y0 + 1, x1 - 2, y0 + 1], fill=light)
        d.line([x0 + 1, y0 + 2, x0 + 3, y0 + 1], fill=light)
        d.line([x0 + 2, y1 - 1, x1 - 2, y1 - 1], fill=dark)
        # 缝线
        xm = (x0 + x1) // 2
        poke(im, xm, y0 + 2, dark)
        poke(im, xm, y1 - 2, dark)
        poke(im, xm - 2, (y0 + y1) // 2, dark)

    # 下排三只（彼此叠压）
    bag(0, 5, 9, 12, SB_MID, SB_LIGHT, SB_SHADE)
    bag(8, 5, 17, 12, SB_MID, SB_LIGHT, SB_SHADE)
    bag(16, 5, 25, 12, SB_DK, SB_MID, SB_SHADE)
    # 上排两只
    bag(3, 0, 12, 7, SB_LIGHT, (196, 184, 138, 255), SB_DK)
    bag(12, 0, 21, 7, SB_MID, SB_LIGHT, SB_DK)
    # 上排压在下排之上的一点阴影
    d.line([4, 8, 11, 8], fill=SB_SHADE)
    d.line([13, 8, 20, 8], fill=SB_SHADE)
    return save(im, "cover_low")


def make_cover_breakable():
    """18×18：开裂的旧木箱（可破坏，颜色偏灰黄、裂纹明显）。"""
    w, h = 18, 18
    im, d = new(w, h)
    bark = (150, 128, 98, 255)
    bark_dk = (114, 94, 68, 255)
    bark_sh = (82, 66, 48, 255)
    chamfer_rect(d, 1, 1, 16, 16, OUTLINE, 1)
    chamfer_rect(d, 2, 2, 15, 15, bark_dk, 1)
    # 顶面受光
    d.rectangle([2, 2, 15, 6], fill=bark)
    d.line([3, 2, 14, 2], fill=(182, 160, 126, 255))
    d.line([2, 7, 15, 7], fill=bark_sh)
    # 铁角钉
    for x, y in [(3, 3), (14, 3), (3, 14), (14, 14)]:
        poke(im, x, y, MT_HI)
        poke(im, x + (1 if x < 9 else -1), y, MT_DK)
    # 主裂纹：从顶面贯穿到底部
    crack = [(6, 2), (6, 3), (7, 4), (7, 5), (6, 6), (6, 7), (8, 8), (8, 9), (7, 10),
             (8, 11), (9, 12), (9, 13), (10, 14)]
    for i, (x, y) in enumerate(crack):
        poke(im, x, y, (40, 30, 22, 255))
        if i < len(crack) - 1 and i % 2 == 0:
            nx, ny = crack[i + 1]
            if nx == x:
                poke(im, x + 1, y, (200, 178, 142, 255))   # 受光断口
    # 支裂纹
    for x, y in [(9, 9), (10, 8), (11, 7), (11, 6), (12, 5), (12, 10), (13, 11), (14, 11)]:
        poke(im, x, y, (58, 44, 32, 255))
    # 底边
    d.line([3, 15, 14, 15], fill=bark_sh)
    return save(im, "cover_breakable")


def _slab_horizontal():
    w, h = 80, 9
    im, d = new(w, h)
    chamfer_rect(d, 0, 0, 79, 8, OUTLINE, 1)
    d.rectangle([1, 1, 78, 7], fill=WD_MID)
    d.line([2, 1, 77, 1], fill=WD_LIGHT)     # 顶部受光
    d.line([2, 2, 77, 2], fill=WD_TOP)
    d.line([2, 6, 77, 6], fill=WD_DK)
    d.line([2, 7, 77, 7], fill=WD_SEAM)
    # 木纹
    for x in range(4, 76, 3):
        y = 3 + (x * 5) % 3
        poke(im, x, y, WD_DK)
    # 铁箍（两端 + 中间）
    for x0 in (2, 15, 36, 40, 61, 68):
        pass
    for x0, bw in ((1, 5), (37, 6), (72, 5)):
        d.rectangle([x0, 0, x0 + bw, 8], fill=MT_DK)
        d.line([x0, 1, x0 + bw - 1, 1], fill=MT_HI)
        d.line([x0, 2, x0 + bw - 1, 2], fill=MT)
        d.line([x0, 7, x0 + bw - 1, 7], fill=MT_OUT)
        cx = x0 + bw // 2
        poke(im, cx, 4, RIVET)
        poke(im, cx, 5, MT_DK)
    # 铁箍包边轮廓还原
    d.rectangle([1, 0, 78, 0], fill=OUTLINE)
    d.rectangle([1, 8, 78, 8], fill=OUTLINE)
    return im


def make_slabs():
    h = _slab_horizontal()
    save(h, "slab_h")
    v = h.rotate(90, expand=True)
    save(v, "slab_v")


# =====================================================================
# 陷阱
# =====================================================================
def make_spike():
    """18×16：静态锈刺（暗红系危险地形，但带金属高光）。"""
    w, h = 18, 16
    im, d = new(w, h)
    # 地面危险区（深土色圆角块 + 暗红斜纹边）
    d.rounded_rectangle([0, 1, 17, 14], radius=2, fill=(46, 34, 27, 255), outline=OUTLINE)
    d.line([2, 1, 15, 1], fill=(138, 62, 44, 255))
    for x in range(2, 16, 4):
        poke(im, x, 2, (104, 40, 32, 255))
        poke(im, x + 1, 3, (104, 40, 32, 255))
    d.line([2, 14, 15, 14], fill=(24, 16, 12, 255))
    # 三簇锈刺
    for cx, top in ((4, 3), (9, 1), (14, 3)):
        d.polygon([(cx - 3, 12), (cx, top), (cx + 3, 12)], fill=(74, 28, 20, 255))
        d.polygon([(cx - 2, 12), (cx, top + 1), (cx + 1, 12)], fill=(160, 70, 40, 255))
        # 左侧受光边
        d.line([cx - 2, 11, cx, top + 1], fill=(224, 132, 80, 255))
        poke(im, cx, top, (255, 222, 160, 255))
        poke(im, cx, top + 1, (255, 186, 110, 255))
        # 底部阴影
        d.line([cx - 3, 12, cx + 3, 12], fill=(30, 18, 14, 255))
        # 锈斑
        poke(im, cx + 1, 9, (104, 40, 28, 255))
        poke(im, cx - 1, 7, (196, 100, 58, 255))
    return save(im, "spike")


def _hex_pts(cx, cy, r):
    """平顶六边形（宽 = 2r，高 = r*√3）。"""
    import math
    return [(cx + r * math.cos(math.radians(60 * i)), cy + r * math.sin(math.radians(60 * i)))
            for i in range(6)]


def _trap_plate():
    """周期地刺的六边形石座（六边形 = 动/周期机关的形状语义）。"""
    w, h = 18, 16
    im, d = new(w, h)
    cx, cy = 9.0, 8.0
    d.polygon(_hex_pts(cx, cy, 8.6), fill=OUTLINE)
    d.polygon(_hex_pts(cx, cy, 7.6), fill=(66, 58, 48, 255))
    # 上缘受光
    pts = _hex_pts(cx, cy, 7.6)
    d.line([pts[3], pts[4], pts[5], pts[0]], fill=(136, 120, 98, 255))
    d.line([pts[4], pts[5]], fill=(170, 150, 122, 255))
    # 下缘暗
    d.line([pts[0], pts[1], pts[2]], fill=(38, 32, 26, 255))
    # 铆钉
    for p in (pts[0], pts[2], pts[3], pts[5]):
        poke(im, int(round(p[0])), int(round(p[1])), RIVET if p[1] <= cy else (120, 102, 76, 255))
    return im, d


def make_trap_periodic():
    # off：三孔闭合、孔底余温暗橙
    im, d = _trap_plate()
    for cx in (5, 9, 13):
        d.rectangle([cx - 1, 4, cx + 1, 11], fill=(14, 10, 8, 255))
        poke(im, cx, 11, (150, 80, 30, 255))
        poke(im, cx - 1, 10, (108, 58, 26, 255))
        poke(im, cx + 1, 10, (108, 58, 26, 255))
        poke(im, cx, 9, (74, 40, 22, 255))
    # 上方小警示暖点
    poke(im, 9, 2, (206, 134, 54, 255))
    save(im, "trap_periodic_off")

    # on：三根琥珀色尖刺弹出 + 暖光晕
    im, d = _trap_plate()
    for cx in (5, 9, 13):
        # 孔口暖光
        poke(im, cx - 2, 4, (150, 92, 44, 255))
        poke(im, cx + 2, 4, (150, 92, 44, 255))
        poke(im, cx, 2, (255, 214, 130, 255))
        # 尖刺：深橙轮廓 + 亮橙主体 + 米白高光
        d.polygon([(cx - 2, 11), (cx, 1), (cx + 2, 11)], fill=(126, 62, 20, 255))
        d.polygon([(cx - 1, 11), (cx, 3), (cx + 1, 11)], fill=(232, 142, 44, 255))
        d.line([(cx - 1, 10), (cx, 3)], fill=(255, 216, 128, 255))
        poke(im, cx, 2, (255, 240, 180, 255))
        d.line([(cx - 2, 11), (cx + 2, 11)], fill=(255, 184, 84, 255))
    save(im, "trap_periodic_on")


# =====================================================================
# 机关
# =====================================================================
def make_gear_supply():
    """20×20：野战医疗补给箱（木箱 + 皮扣带 + 米白底红十字）。"""
    w, h = 20, 20
    im, d = new(w, h)
    chamfer_rect(d, 1, 1, 18, 18, OUTLINE, 1)
    chamfer_rect(d, 2, 2, 17, 17, WD_DK, 1)
    # 顶面
    d.rectangle([2, 2, 17, 8], fill=WD_TOP)
    d.line([3, 2, 16, 2], fill=WD_LIGHT)
    d.line([2, 8, 17, 8], fill=WD_SHADE)
    # 顶面木板缝
    d.line([6, 2, 6, 7], fill=WD_DK)
    d.line([13, 2, 13, 7], fill=WD_DK)
    # 前立面
    d.rectangle([2, 9, 17, 17], fill=WD_MID)
    d.line([2, 17, 17, 17], fill=WD_SHADE)
    # 皮扣带
    for x0 in (4, 15):
        d.rectangle([x0, 2, x0 + 1, 17], fill=(78, 54, 36, 255))
        d.line([x0, 2, x0, 17], fill=(112, 80, 54, 255))
        poke(im, x0, 5, RIVET)
        poke(im, x0 + 1, 5, BRASS)
        poke(im, x0, 14, RIVET)
        poke(im, x0 + 1, 14, BRASS)
    # 米白标签 + 红十字
    d.rectangle([8, 10, 13, 15], fill=(232, 220, 194, 255), outline=(112, 96, 72, 255))
    d.rectangle([10, 11, 11, 14], fill=(196, 70, 58, 255))
    d.rectangle([9, 12, 12, 13], fill=(196, 70, 58, 255))
    poke(im, 10, 11, (228, 110, 92, 255))
    # 角落高光
    poke(im, 2, 3, (216, 180, 128, 255))
    return save(im, "gear_supply")


def make_gear_gate():
    """20×20：石座铁拉杆（开/关灯由代码叠画）。"""
    w, h = 20, 20
    im, d = new(w, h)
    # 石座
    d.ellipse([1, 5, 18, 19], fill=OUTLINE)
    d.ellipse([2, 6, 17, 18], fill=(70, 64, 56, 255))
    d.ellipse([2, 6, 17, 15], fill=(92, 84, 74, 255))
    d.arc([2, 6, 17, 17], 195, 290, fill=(146, 136, 120, 255), width=1)
    # 金属底盘
    d.ellipse([6, 10, 13, 17], fill=MT_OUT)
    d.ellipse([7, 11, 12, 16], fill=MT_DK)
    # 拉杆（从中心斜向右上）
    d.line([9, 12, 13, 5], fill=MT_OUT, width=4)
    d.line([9, 12, 13, 5], fill=BRASS, width=2)
    d.line([10, 11, 13, 6], fill=BRASS_HI, width=1)
    # 顶部球头
    d.ellipse([11, 1, 16, 6], fill=OUTLINE)
    d.ellipse([12, 2, 15, 5], fill=BRASS)
    poke(im, 13, 3, BRASS_HI)
    poke(im, 12, 3, BRASS_HI)
    # 轴心
    d.ellipse([8, 11, 11, 14], fill=MT_OUT)
    poke(im, 9, 12, RIVET)
    return save(im, "gear_gate")


def _hex_points(cx, cy, r):
    import math
    return [(cx + r * math.cos(math.radians(60 * i)), cy + r * math.sin(math.radians(60 * i)))
            for i in range(6)]


def _hex_plate():
    w, h = 23, 20
    im, d = new(w, h)
    cx, cy = 11.0, 10.0
    d.polygon(_hex_points(cx, cy, 11.0), fill=OUTLINE)
    d.polygon(_hex_points(cx, cy, 10.0), fill=(82, 66, 46, 255))
    d.polygon(_hex_points(cx, cy, 9.0), fill=(38, 32, 26, 255))
    # 上缘受光（六边形上半边）
    pts = _hex_points(cx, cy, 10.0)
    d.line([pts[3], pts[4], pts[5], pts[0]], fill=(186, 142, 84, 255))
    d.line([pts[4], pts[5]], fill=BRASS_HI)
    # 六角铆钉
    for i in (1, 2, 3, 4, 5, 0):
        px = int(round(cx + 8.2 * (pts[i][0] - cx) / 10.0))
        py = int(round(cy + 8.2 * (pts[i][1] - cy) / 10.0))
        poke(im, px, py, RIVET if i in (3, 4, 5) else (130, 108, 76, 255))
    return im, d


def make_hex_gate():
    # closed：三道铁栅落下
    im, d = _hex_plate()
    for x in (8, 11, 14):
        d.rectangle([x, 5, x + 1, 15], fill=MT)
        d.line([x, 5, x, 15], fill=MT_HI)
        d.line([x + 1, 6, x + 1, 15], fill=MT_DK)
    d.rectangle([6, 9, 16, 10], fill=MT_DK)
    d.line([6, 9, 16, 9], fill=MT_HI)
    d.ellipse([9, 8, 13, 12], fill=BRASS, outline=MT_OUT)
    poke(im, 11, 10, (88, 60, 30, 255))
    save(im, "hex_gate_closed")

    # open：栅栏收起，炉心透出琥珀光
    im, d = _hex_plate()
    # 内芯发光（同心）
    d.ellipse([6, 6, 16, 14], fill=(92, 54, 24, 255))
    d.ellipse([7, 7, 15, 13], fill=(154, 92, 38, 255))
    d.ellipse([8, 8, 14, 12], fill=(222, 146, 56, 255))
    d.ellipse([10, 9, 12, 11], fill=(255, 222, 138, 255))
    poke(im, 10, 9, (255, 248, 200, 255))
    # 收起的栅栏短桩
    for x in (8, 11, 14):
        poke(im, x, 5, MT)
        poke(im, x, 6, MT_HI)
        poke(im, x, 14, MT)
        poke(im, x, 15, MT_HI)
    save(im, "hex_gate_open")


def make_core():
    """20×20：紫色晶体核心（可破坏机关，菱形晶体 + 切面 + 微光）。"""
    im, d = new(20, 20)
    # 微光
    for x, y in [(4, 9), (15, 9), (10, 1), (10, 18), (3, 6), (16, 6)]:
        poke(im, x, y, (120, 70, 150, 110))
    gem = [(10, 1), (16, 8), (13, 18), (7, 18), (4, 8)]
    d.polygon(gem, fill=(58, 28, 78, 255))
    d.polygon([(10, 2), (12, 8), (9, 15), (6, 8)], fill=(168, 96, 208, 255))
    d.polygon([(11, 2), (15, 8), (12, 17), (13, 8)], fill=(104, 50, 140, 255))
    d.polygon([(8, 8), (12, 8), (9, 15), (6, 8)], fill=(208, 138, 238, 255))
    # 高光
    poke(im, 9, 6, (250, 224, 255, 255))
    poke(im, 10, 5, (230, 190, 250, 255))
    poke(im, 8, 9, (230, 180, 250, 255))
    # 中轴亮线
    d.line([10, 3, 10, 16], fill=(232, 180, 252, 255))
    save(im, "core")


def make_portal():
    im, d = new(20, 20)
    cols = [(34, 34, 70), (48, 58, 112), (76, 100, 168), (118, 152, 220), (170, 200, 250)]
    radii = [9, 8, 6, 4, 2]
    for r, c in zip(radii, cols):
        d.ellipse([10 - r, 10 - r, 9 + r, 9 + r], fill=c + (255,))
    # 旋涡亮片
    for x, y in [(5, 8), (13, 6), (15, 12), (8, 14), (11, 10), (7, 11)]:
        poke(im, x, y, (200, 226, 255, 255))
    # 菱形外框
    d.line([(10, 0), (19, 10), (10, 19), (0, 10), (10, 0)], fill=(18, 16, 34, 255))
    save(im, "portal")


def make_door():
    """24×20：铁箍木门。"""
    w, h = 24, 20
    im, d = new(w, h)
    chamfer_rect(d, 1, 1, 22, 18, OUTLINE, 1)
    d.rectangle([2, 2, 21, 17], fill=WD_MID)
    for x in (7, 12, 17):
        d.line([x, 2, x, 17], fill=WD_SEAM)
    d.line([2, 2, 21, 2], fill=WD_LIGHT)
    # 铁箍
    for y0 in (4, 13):
        d.rectangle([1, y0, 22, y0 + 2], fill=MT_DK)
        d.line([2, y0, 21, y0], fill=MT_HI)
        for x in (4, 8, 12, 16, 20):
            poke(im, x, y0 + 1, RIVET)
    # 门环
    d.ellipse([9, 8, 14, 12], outline=BRASS_HI)
    save(im, "door")


def contact_sheet():
    """把新贴图按 ×6 放在深色背景上做一张总览（只用于人工验收，不进游戏）。"""
    names = ["cover_solid", "cover_wide", "cover_tall", "cover_low", "cover_breakable",
             "slab_h", "slab_v", "spike", "trap_periodic_off", "trap_periodic_on",
             "gear_supply", "gear_gate", "hex_gate_closed", "hex_gate_open",
             "core", "portal", "door"]
    scale = 6
    pad = 12
    max_w = 1400
    sheet = Image.new("RGBA", (max_w, 760), (48, 42, 34, 255))
    x = pad
    y = pad
    row_h = 0
    for n in names:
        p = os.path.join(OUT, n + ".png")
        if not os.path.exists(p):
            continue
        im = Image.open(p).convert("RGBA")
        big = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
        if x + big.width + pad > max_w:
            x = pad
            y += row_h + pad
            row_h = 0
        if y + big.height > 760:
            break
        sheet.alpha_composite(big, (x, y))
        x += big.width + pad
        row_h = max(row_h, big.height)
    os.makedirs(SHOTS, exist_ok=True)
    sheet.save(os.path.join(SHOTS, "props_contact_new.png"))


def main():
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(SHOTS, exist_ok=True)
    make_cover_solid()
    make_cover_wide()
    make_cover_tall()
    make_cover_low()
    make_cover_breakable()
    make_slabs()
    make_spike()
    make_trap_periodic()
    make_gear_supply()
    make_gear_gate()
    make_hex_gate()
    make_core()
    make_portal()
    make_door()
    contact_sheet()
    print("props generated into", OUT)


if __name__ == "__main__":
    main()
