# -*- coding: utf-8 -*-
"""
gen_world_art.py — 《长路/回响地牢》世界美术素材生成器（纯离线生成 PNG，不改游戏逻辑）
------------------------------------------------------------------------------
运行：
    python tools/gen_world_art.py

输出：
    assets/sprites/world/tiles_<area>.png   6 地点地形图集（4×4 格，每格 16×16 像素）
    assets/sprites/world/house_<area>_<a|b|c>.png   3 种屋顶小屋
    assets/sprites/world/tree_<area>.png / pine_<area>.png / bush_<area>.png
    assets/sprites/world/rock_<area>.png / crate_<area>.png / barrel_<area>.png
    assets/sprites/world/lantern.png       暖色灯笼柱（通用）
    assets/sprites/world/well.png          石井（通用）

设计规格：
  · 每像素 = 1 个内部像素（320×180 视口下放大 4 倍显示），全部整数像素、无抗锯齿。
  · 6 个地点共用同一套绘制模板，只换色板：白天色相各不相同，冷色阴影 + 暖色光点。
  · 固定随机种子：重复运行得到逐字节相同的 PNG。
  · PNG 走仓库既有 Git LFS 规则（*.png filter=lfs），生成脚本本身是普通文本。
"""
from PIL import Image, ImageDraw
import random
import math
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sprites", "world")
os.makedirs(OUT, exist_ok=True)

TILE = 16
COLS, ROWS = 4, 4

# ---------------------------------------------------------------------------
# 色板（冷调克制，避免整屏高饱和土黄；强调色只用于灯光/植物）
# ---------------------------------------------------------------------------
PAL = {
    "suburb": {
        "ground": "#6f6047", "ground_hi": "#847254", "ground_lo": "#554835",
        "tuft": "#78824e", "flower": "#d9c36a", "path": "#8b7a5c", "path_lo": "#5b4d38",
        "stone": "#7c7a70", "rock": "#8a877a", "rock_hi": "#b3b0a1", "rock_lo": "#4e4c44",
        "wood": "#6b4a2f", "wood_hi": "#8f6740", "wood_lo": "#3f2a18",
        "wall": "#a58f6b", "wall_lo": "#7a6748",
        "roof": "#7f4a37", "roof_hi": "#a3644c", "roof_lo": "#523024",
        "roof2": "#6d5a4c", "roof2_hi": "#8f7864", "roof2_lo": "#453931",
        "leaf": "#5f7a46", "leaf_hi": "#86a35e", "leaf_lo": "#3c5230",
        "pine": "#41604a", "pine_hi": "#5f8366", "pine_lo": "#2a402f",
        "water": "#3d6273", "water_hi": "#5a8799",
        "window": "#ffd27a", "window_dim": "#c98b3f",
    },
    "oldtown": {
        "ground": "#5f4c43", "ground_hi": "#735c51", "ground_lo": "#46362f",
        "tuft": "#6f7a52", "flower": "#c9a06a", "path": "#7d6c62", "path_lo": "#4c403a",
        "stone": "#77706b", "rock": "#858079", "rock_hi": "#aba59c", "rock_lo": "#4a463f",
        "wood": "#5c3b29", "wood_hi": "#80553a", "wood_lo": "#362116",
        "wall": "#917a66", "wall_lo": "#695646",
        "roof": "#7a3f37", "roof_hi": "#9c564b", "roof_lo": "#4d2721",
        "roof2": "#5a4a44", "roof2_hi": "#7a665c", "roof2_lo": "#382d29",
        "leaf": "#586e48", "leaf_hi": "#7c965f", "leaf_lo": "#35452e",
        "pine": "#3f5748", "pine_hi": "#5b7965", "pine_lo": "#283a30",
        "water": "#34525e", "water_hi": "#4d7685",
        "window": "#ffcf72", "window_dim": "#c1863e",
    },
    "mountain": {
        "ground": "#566058", "ground_hi": "#6b756b", "ground_lo": "#3f4841",
        "tuft": "#6f8a6c", "flower": "#b7c9a5", "path": "#7a827a", "path_lo": "#454d47",
        "stone": "#7d8580", "rock": "#8c938d", "rock_hi": "#bcc3ba", "rock_lo": "#4f5651",
        "wood": "#5a4332", "wood_hi": "#7b5d45", "wood_lo": "#33241a",
        "wall": "#8a8a80", "wall_lo": "#62625a",
        "roof": "#4c5560", "roof_hi": "#667382", "roof_lo": "#2f3640",
        "roof2": "#5f5a52", "roof2_hi": "#80796e", "roof2_lo": "#3a3732",
        "leaf": "#4f735f", "leaf_hi": "#71997f", "leaf_lo": "#2f473a",
        "pine": "#355744", "pine_hi": "#4d7660", "pine_lo": "#223a2d",
        "water": "#3b6170", "water_hi": "#598695",
        "window": "#ffd98a", "window_dim": "#c79346",
    },
    "ferry": {
        "ground": "#465a61", "ground_hi": "#566e76", "ground_lo": "#31424a",
        "tuft": "#5f8272", "flower": "#c9d9a8", "path": "#6a7a7c", "path_lo": "#3d4a4e",
        "stone": "#727c7e", "rock": "#7f8a8a", "rock_hi": "#a9b5b4", "rock_lo": "#465052",
        "wood": "#57453a", "wood_hi": "#7a5f4c", "wood_lo": "#2e251f",
        "wall": "#8a8678", "wall_lo": "#626054",
        "roof": "#5a463e", "roof_hi": "#7b6053", "roof_lo": "#362a25",
        "roof2": "#3f5a60", "roof2_hi": "#5a7c84", "roof2_lo": "#26373b",
        "leaf": "#4e7568", "leaf_hi": "#70988a", "leaf_lo": "#2d463d",
        "pine": "#355a52", "pine_hi": "#4d7a70", "pine_lo": "#213a34",
        "water": "#2f5a6c", "water_hi": "#4f8298",
        "window": "#ffd27a", "window_dim": "#c98b3f",
    },
    "farside": {
        "ground": "#4c4457", "ground_hi": "#5e556a", "ground_lo": "#373041",
        "tuft": "#6a7a5e", "flower": "#b8a0c9", "path": "#6a6172", "path_lo": "#3d3645",
        "stone": "#716b7a", "rock": "#807a88", "rock_hi": "#aaa3b3", "rock_lo": "#45404d",
        "wood": "#4f3b3b", "wood_hi": "#6e5353", "wood_lo": "#2b2020",
        "wall": "#7a6f80", "wall_lo": "#584f5e",
        "roof": "#42384c", "roof_hi": "#5a4e66", "roof_lo": "#29222f",
        "roof2": "#4a3a4a", "roof2_hi": "#665270", "roof2_lo": "#2b202c",
        "leaf": "#5a6e5e", "leaf_hi": "#7d9480", "leaf_lo": "#354239",
        "pine": "#3d5250", "pine_hi": "#566f6c", "pine_lo": "#253434",
        "water": "#33495e", "water_hi": "#4e6c86",
        "window": "#f5c86a", "window_dim": "#b3853e",
    },
    "home": {
        "ground": "#6f5a40", "ground_hi": "#826c4d", "ground_lo": "#56432f",
        "tuft": "#7c8752", "flower": "#e0c873", "path": "#8e7a59", "path_lo": "#5e4e37",
        "stone": "#817a6c", "rock": "#8f8878", "rock_hi": "#b9b29f", "rock_lo": "#514b41",
        "wood": "#6b4a2f", "wood_hi": "#906840", "wood_lo": "#3e2917",
        "wall": "#a48c66", "wall_lo": "#786447",
        "roof": "#7e452f", "roof_hi": "#a35d40", "roof_lo": "#522b1d",
        "roof2": "#6a5544", "roof2_hi": "#8f745c", "roof2_lo": "#44352a",
        "leaf": "#5f7744", "leaf_hi": "#86a05c", "leaf_lo": "#3c4f2d",
        "pine": "#42604a", "pine_hi": "#60846a", "pine_lo": "#2b3f31",
        "water": "#3e6070", "water_hi": "#5c8797",
        "window": "#ffd27a", "window_dim": "#d1903f",
    },
    # 夜间营地：冷蓝紫的月光地表，暖色只留给篝火与帐篷灯（与 AreaTheme 的 camp 对应）
    "camp": {
        "ground": "#3c3f52", "ground_hi": "#4a4e64", "ground_lo": "#2b2d3c",
        "tuft": "#5a6a7a", "flower": "#b8c8e0", "path": "#4e4c58", "path_lo": "#2e2c36",
        "stone": "#5c6072", "rock": "#666a7c", "rock_hi": "#8e94aa", "rock_lo": "#383b4a",
        "wood": "#4a3a2e", "wood_hi": "#6b5340", "wood_lo": "#2a1f18",
        "wall": "#6a6070", "wall_lo": "#463e50",
        "roof": "#4a3f5c", "roof_hi": "#64557a", "roof_lo": "#2b2238",
        "roof2": "#3e4a5c", "roof2_hi": "#56647a", "roof2_lo": "#252d3a",
        "leaf": "#3e5660", "leaf_hi": "#587a82", "leaf_lo": "#25343c",
        "pine": "#2f4650", "pine_hi": "#436068", "pine_lo": "#1d2c34",
        "water": "#2a3a50", "water_hi": "#405a72",
        "window": "#ffcf72", "window_dim": "#c1863e",
    },
}


def rgba(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def shade(c, k, a=None):
    r, g, b = c[:3]
    r, g, b = max(0, min(255, int(r * k))), max(0, min(255, int(g * k))), max(0, min(255, int(b * k)))
    return (r, g, b, c[3] if a is None else a)


def mix(a, b, t):
    return (int(a[0] + (b[0] - a[0]) * t), int(a[1] + (b[1] - a[1]) * t),
            int(a[2] + (b[2] - a[2]) * t), 255)


def jitter(rng, c, amt=4):
    d = rng.randint(-amt, amt)
    return (max(0, min(255, c[0] + d)), max(0, min(255, c[1] + d)), max(0, min(255, c[2] + d)), 255)


# ---------------------------------------------------------------------------
# 地形图集：4×4 个 16×16 图块
#   行0: ground 平铺 ×4（微差异）
#   行1: 细节：0 草丛 1 碎石 2 裂纹 3 落叶/苔
#   行2: 0/1 土路（两种） 2 石板路 3 深色泥地
#   行3: 0 草地 1 水面 2 木板栈道 3 耕地
# ---------------------------------------------------------------------------
def _draw_ground_cell(p, base, hi, lo, rng, kind=0):
    px = p.load()
    for y in range(TILE):
        for x in range(TILE):
            c = jitter(rng, base, 5)
            # 轻微大块明暗（左上略亮）
            if (x + y) % 9 == 0:
                c = mix(c, hi, 0.25)
            if (x * 3 + y * 5) % 23 == 0:
                c = mix(c, lo, 0.35)
            px[x, y] = c
    if kind == 1:  # 草丛
        for _ in range(3):
            gx = rng.randint(2, 12)
            gy = rng.randint(4, 11)
            for k, dy in enumerate((0, -1, -2, -3)):
                px[gx + (k // 2) * (1 if k % 2 else -1), gy + dy] = mix(hi, (120, 150, 80, 255), 0.55) if kind == 1 else hi
            px[gx, gy + 1] = lo
    elif kind == 2:  # 碎石
        for _ in range(3):
            cx, cy = rng.randint(2, 12), rng.randint(2, 12)
            px[cx, cy] = hi
            px[cx + 1, cy] = mix(hi, base, 0.4)
            px[cx, cy + 1] = lo
            px[cx + 1, cy + 1] = mix(lo, base, 0.4)
    elif kind == 3:  # 裂纹
        cx, cy = rng.randint(3, 6), rng.randint(2, 5)
        for i in range(rng.randint(6, 9)):
            px[max(0, min(15, cx)), max(0, min(15, cy))] = mix(base, lo, 0.75)
            cx += rng.choice((0, 1, 1))
            cy += rng.choice((0, 1))
    elif kind == 4:  # 落叶/苔
        for _ in range(4):
            cx, cy = rng.randint(2, 12), rng.randint(2, 12)
            col = hi if rng.random() < 0.5 else lo
            px[cx, cy] = col
            px[cx + 1, cy] = mix(col, base, 0.4)


def _draw_path_cell(p, base, hi, lo, rng, stone=False):
    px = p.load()
    for y in range(TILE):
        for x in range(TILE):
            px[x, y] = jitter(rng, base, 4)
    if stone:
        # 石板：横向错缝砖块
        for row in range(2):
            y0 = row * 8
            px_line = [lo] * TILE
            for x in range(TILE):
                px[x, y0] = lo
                px[x, y0 + 1] = hi
                px[x, y0 + 7] = lo
            off = 0 if row == 0 else 8
            for x in (off + 7, off + 15):
                for y in range(y0, y0 + 8):
                    px[x % TILE, y] = lo
        for _ in range(4):
            px[rng.randint(1, 14), rng.randint(1, 14)] = hi
    else:
        for _ in range(6):
            x, y = rng.randint(0, 15), rng.randint(0, 15)
            px[x, y] = mix(base, hi, 0.6)


def _draw_grass_cell(p, base, hi, lo, rng):
    px = p.load()
    for y in range(TILE):
        for x in range(TILE):
            px[x, y] = mix(base, jitter(rng, lo, 6), 0.55)
    for _ in range(10):
        gx, gy = rng.randint(1, 14), rng.randint(3, 14)
        for k in range(3):
            px[gx, max(0, gy - k)] = mix(base, hi, 0.6 - k * 0.12)
        px[gx - 1, gy] = lo
        px[gx + 1, gy] = lo


def _draw_water_cell(p, base, hi, lo, rng):
    px = p.load()
    for y in range(TILE):
        for x in range(TILE):
            px[x, y] = jitter(rng, base, 3)
    for _ in range(3):
        sx, sy = rng.randint(1, 12), rng.randint(2, 13)
        for k in range(4):
            px[sx + k, sy] = mix(base, hi, 0.7)


def _draw_plank_cell(p, wood, wood_hi, wood_lo, rng):
    px = p.load()
    for y in range(TILE):
        for x in range(TILE):
            px[x, y] = jitter(rng, wood, 4)
    for row in range(2):
        y0 = row * 8
        for x in range(TILE):
            px[x, y0] = wood_lo
            px[x, y0 + 1] = wood_hi
    for x in (3, 11):
        px[x, 1] = wood_lo
        px[x, 9] = wood_lo


def _draw_farm_cell(p, base, hi, lo, rng):
    px = p.load()
    for y in range(TILE):
        for x in range(TILE):
            px[x, y] = jitter(rng, base, 4)
    for y in (2, 3, 7, 8, 12, 13):
        for x in range(TILE):
            px[x, y] = lo
    for y in (1, 6, 11):
        for x in range(1, TILE, 4):
            px[x, y] = hi
            px[x + 1, y] = mix(hi, base, 0.4)


def make_tiles(area):
    pal = PAL[area]
    g, hi, lo = rgba(pal["ground"]), rgba(pal["ground_hi"]), rgba(pal["ground_lo"])
    sheet = Image.new("RGBA", (COLS * TILE, ROWS * TILE), (0, 0, 0, 255))
    rng = random.Random(1000 + sum(ord(ch) for ch in area))
    # row 0: 4 个 ground 变体
    for i in range(4):
        cell = Image.new("RGBA", (TILE, TILE))
        _draw_ground_cell(cell, g, hi, lo, rng, 0)
        sheet.paste(cell, (i * TILE, 0))
    # row 1: 细节 4 种
    details = [1, 2, 3, 4]
    for i, k in enumerate(details):
        cell = Image.new("RGBA", (TILE, TILE))
        _draw_ground_cell(cell, g, mix(hi, rgba(pal["tuft"]), 0.3), lo, rng, k)
        sheet.paste(cell, (i * TILE, TILE))
    # row 2: 土路a, 土路b, 石板路, 深泥地
    for i in range(2):
        cell = Image.new("RGBA", (TILE, TILE))
        _draw_path_cell(cell, rgba(pal["path"]), mix(rgba(pal["path"]), hi, 0.35), rgba(pal["path_lo"]), rng, False)
        sheet.paste(cell, (i * TILE, 2 * TILE))
    cell = Image.new("RGBA", (TILE, TILE))
    _draw_path_cell(cell, mix(rgba(pal["stone"]), rgba(pal["path"]), 0.35), rgba(pal["stone"]), rgba(pal["path_lo"]), rng, True)
    sheet.paste(cell, (2 * TILE, 2 * TILE))
    cell = Image.new("RGBA", (TILE, TILE))
    _draw_ground_cell(cell, shade(g, 0.74), shade(hi, 0.8), shade(lo, 0.7), rng, 0)
    sheet.paste(cell, (3 * TILE, 2 * TILE))
    # row 3: 草地, 水, 木板, 耕地
    cell = Image.new("RGBA", (TILE, TILE)); _draw_grass_cell(cell, mix(g, rgba(pal["leaf"]), 0.55), rgba(pal["leaf_hi"]), rgba(pal["leaf_lo"]), rng); sheet.paste(cell, (0, 3 * TILE))
    cell = Image.new("RGBA", (TILE, TILE)); _draw_water_cell(cell, rgba(pal["water"]), rgba(pal["water_hi"]), shade(rgba(pal["water"]), 0.7), rng); sheet.paste(cell, (TILE, 3 * TILE))
    cell = Image.new("RGBA", (TILE, TILE)); _draw_plank_cell(cell, rgba(pal["wood"]), rgba(pal["wood_hi"]), rgba(pal["wood_lo"]), rng); sheet.paste(cell, (2 * TILE, 3 * TILE))
    cell = Image.new("RGBA", (TILE, TILE)); _draw_farm_cell(cell, shade(g, 0.85), mix(rgba(pal["tuft"]), g, 0.4), shade(lo, 0.8), rng); sheet.paste(cell, (3 * TILE, 3 * TILE))
    sheet.save(os.path.join(OUT, "tiles_%s.png" % area))


# ---------------------------------------------------------------------------
# 道具：树 / 松树 / 灌木 / 岩石 / 木箱 / 木桶 / 灯笼 / 水井
# ---------------------------------------------------------------------------
def _drop_shadow(im, cx, cy, rx, ry, alpha=64):
    ov = Image.new("RGBA", im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(0, 0, 0, alpha))
    im.alpha_composite(ov)


def make_tree(area):
    pal = PAL[area]
    leaf, lh, ll = rgba(pal["leaf"]), rgba(pal["leaf_hi"]), rgba(pal["leaf_lo"])
    im = Image.new("RGBA", (20, 26), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 10, 23, 8, 3, 70)
    d.rectangle([9, 15, 11, 23], fill=rgba(pal["wood_lo"]))
    d.rectangle([9, 15, 10, 23], fill=rgba(pal["wood"]))
    # 树冠：三层椭圆团
    d.ellipse([2, 10, 15, 20], fill=ll)
    d.ellipse([1, 5, 17, 17], fill=leaf)
    d.ellipse([4, 1, 15, 12], fill=leaf)
    d.ellipse([3, 3, 11, 10], fill=lh)
    d.ellipse([11, 5, 16, 12], fill=mix(leaf, lh, 0.35))
    # 高光点
    for (x, y) in [(6, 4), (8, 3), (5, 7), (9, 6), (13, 7), (3, 8)]:
        d.point((x, y), fill=mix(lh, (255, 255, 255, 255), 0.25))
    # 暗部
    for (x, y) in [(8, 16), (10, 17), (12, 14), (14, 11), (6, 18), (11, 18)]:
        d.point((x, y), fill=ll)
    im.save(os.path.join(OUT, "tree_%s.png" % area))


def make_pine(area):
    pal = PAL[area]
    p, ph, pl = rgba(pal["pine"]), rgba(pal["pine_hi"]), rgba(pal["pine_lo"])
    im = Image.new("RGBA", (16, 28), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 8, 25, 6, 2.5, 70)
    d.rectangle([7, 21, 8, 26], fill=rgba(pal["wood_lo"]))
    d.rectangle([7, 21, 7, 26], fill=rgba(pal["wood"]))
    # 三层三角形
    for i, (top, half, base) in enumerate([(1, 5, 12), (6, 6, 18), (11, 7, 24)]):
        d.polygon([(8, top), (8 - half, base), (8 + half, base)], fill=p)
        d.polygon([(8, top), (8 - half, base), (8 - 1, base)], fill=pl)
        d.line([(8, top + 1), (8 - half + 2, base - 1)], fill=ph)
        # 底边暗
        d.line([(8 + half, base), (8 - half, base)], fill=pl)
        for x in range(8 - half + 1, 8 + half, 2):
            d.point((x, base - 1), fill=ph)
    im.save(os.path.join(OUT, "pine_%s.png" % area))


def make_bush(area):
    pal = PAL[area]
    leaf, lh, ll = rgba(pal["leaf"]), rgba(pal["leaf_hi"]), rgba(pal["leaf_lo"])
    im = Image.new("RGBA", (14, 10), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 7, 8, 5.5, 2, 60)
    d.ellipse([1, 3, 12, 9], fill=ll)
    d.ellipse([1, 2, 12, 8], fill=leaf)
    d.ellipse([3, 1, 9, 6], fill=leaf)
    d.ellipse([4, 1, 7, 4], fill=lh)
    im.save(os.path.join(OUT, "bush_%s.png" % area))


def make_grass(area):
    """草丛 12×8（美术第五轮补）：world_art._draw_field 一直在引用 grass_<area>.png，
    但这个文件从来没被生成过 —— 每三件小型植被就有一件被静默跳过，首屏看起来空。"""
    pal = PAL[area]
    leaf, lh, ll = rgba(pal["leaf"]), rgba(pal["leaf_hi"]), rgba(pal["leaf_lo"])
    im = Image.new("RGBA", (12, 9), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 6, 7, 4.5, 1.8, 55)
    # 一丛 5~6 根草叶：中间高、两边矮，尖端更亮
    blades = [(2, 3), (4, 1), (6, 0), (8, 2), (9, 4), (3, 5)]
    for (x, top) in blades:
        d.line([(x, 7), (x, top)], fill=leaf)
        d.point((x, top), fill=lh)
    d.line([(5, 7), (5, 2)], fill=ll)
    # 底部深色根丛（让草"长在地上"而不是浮着）
    d.line([(2, 7), (9, 7)], fill=ll)
    im.save(os.path.join(OUT, "grass_%s.png" % area))


def make_rock(area):
    pal = PAL[area]
    r, rh, rl = rgba(pal["rock"]), rgba(pal["rock_hi"]), rgba(pal["rock_lo"])
    im = Image.new("RGBA", (14, 11), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 7, 9, 6, 2.2, 70)
    d.polygon([(2, 8), (1, 5), (3, 2), (7, 1), (11, 3), (12, 6), (11, 8)], fill=r)
    d.polygon([(3, 5), (4, 2), (7, 2), (7, 5)], fill=rh)
    d.line([(2, 8), (11, 8)], fill=rl)
    d.line([(7, 5), (8, 8)], fill=rl)
    im.save(os.path.join(OUT, "rock_%s.png" % area))


def make_crate(area):
    pal = PAL[area]
    w, wh, wl = rgba(pal["wood"]), rgba(pal["wood_hi"]), rgba(pal["wood_lo"])
    im = Image.new("RGBA", (13, 13), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 7, 10, 6, 2.2, 70)
    d.rectangle([1, 1, 11, 11], fill=w, outline=wl)
    d.rectangle([1, 1, 11, 3], fill=wh)
    d.rectangle([1, 9, 11, 11], fill=shade(w, 0.75))
    d.line([(2, 4), (10, 10)], fill=wl)
    d.line([(10, 4), (2, 10)], fill=wl)
    d.point([(3, 2), (8, 2)], fill=mix(wh, (255, 255, 255, 255), 0.25))
    # 钉子亮点
    for pos in [(2, 2), (10, 2), (2, 10), (10, 10)]:
        d.point(pos, fill=mix(wh, (255, 220, 150, 255), 0.4))
    im.save(os.path.join(OUT, "crate_%s.png" % area))


def make_barrel(area):
    pal = PAL[area]
    w, wh, wl = rgba(pal["wood"]), rgba(pal["wood_hi"]), rgba(pal["wood_lo"])
    im = Image.new("RGBA", (11, 14), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 6, 12, 4.5, 1.8, 70)
    d.rounded_rectangle([1, 1, 10, 13], radius=2, fill=w, outline=wl)
    d.rectangle([1, 4, 10, 5], fill=shade(w, 0.62))
    d.rectangle([1, 9, 10, 10], fill=shade(w, 0.62))
    d.rectangle([2, 2, 3, 12], fill=wh)
    d.rectangle([6, 2, 7, 12], fill=shade(w, 0.82))
    d.ellipse([2, 1, 9, 4], fill=shade(w, 0.7), outline=wh)
    im.save(os.path.join(OUT, "barrel_%s.png" % area))


def make_lantern():
    im = Image.new("RGBA", (12, 22), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 6, 21, 4, 1.4, 70)
    metal = (70, 66, 74, 255); metal_hi = (132, 128, 140, 255)
    d.rectangle([5, 12, 6, 21], fill=metal)
    d.rectangle([3, 20, 8, 21], fill=metal_hi)
    d.rectangle([3, 7, 8, 12], fill=metal, outline=(30, 28, 34, 255))
    d.rectangle([4, 8, 7, 11], fill=(255, 214, 120, 255))
    d.point([(5, 9)], fill=(255, 250, 220, 255))
    d.rectangle([2, 6, 9, 7], fill=metal_hi)
    d.point([(6, 5)], fill=metal_hi)
    im.save(os.path.join(OUT, "lantern.png"))


def make_well():
    pal = PAL["home"]
    stone, sh, sl = rgba(pal["stone"]), rgba(pal["rock_hi"]), shade(rgba(pal["stone"]), 0.65)
    wood, wh, wl = rgba(pal["wood"]), rgba(pal["wood_hi"]), rgba(pal["wood_lo"])
    im = Image.new("RGBA", (24, 26), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    _drop_shadow(im, 12, 22, 10, 3.4, 70)
    # 井口（石圈）
    d.ellipse([2, 12, 21, 23], fill=sl)
    d.ellipse([3, 11, 20, 21], fill=stone, outline=shade(stone, 0.55))
    d.ellipse([6, 13, 17, 19], fill=(22, 26, 36, 255))
    d.ellipse([8, 15, 15, 18], fill=rgba(pal["water"]))
    # 井架
    d.rectangle([4, 3, 5, 17], fill=wood); d.rectangle([18, 3, 19, 17], fill=wood)
    d.rectangle([4, 3, 5, 17], fill=wh)
    d.rectangle([3, 2, 20, 4], fill=wh)
    d.rectangle([3, 6, 20, 7], fill=wl)
    d.rectangle([11, 7, 12, 12], fill=rgba(pal["wall"]))
    # 顶棚
    d.polygon([(2, 2), (12, 0), (22, 2)], fill=rgba(pal["roof"]))
    d.line([(4, 1), (12, 0)], fill=rgba(pal["roof_hi"]))
    im.save(os.path.join(OUT, "well.png"))


# ---------------------------------------------------------------------------
# 小屋：俯视斜屋顶（上部大屋顶面 + 下部一面墙 + 门窗）
#   house_<area>_a/b/c.png 三种尺寸与配色
# ---------------------------------------------------------------------------
def make_house(area, variant):
    pal = PAL[area]
    spec = {
        "a": (48, 42, "roof"),
        "b": (40, 34, "roof2"),
        "c": (56, 46, "roof"),
    }[variant]
    W, H, roofkey = spec
    roof, rh, rl = rgba(pal[roofkey]), rgba(pal[roofkey + "_hi"]), rgba(pal[roofkey + "_lo"])
    wall, wl = rgba(pal["wall"]), rgba(pal["wall_lo"])
    wood, wh, wd = rgba(pal["wood"]), rgba(pal["wood_hi"]), rgba(pal["wood_lo"])
    win, wdim = rgba(pal["window"]), rgba(pal["window_dim"])
    rng = random.Random(500 + sum(ord(c) for c in area) + ord(variant))
    im = Image.new("RGBA", (W + 6, H + 6), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    ox, oy = 3, 2
    # 地面投影（右下偏移）
    d.rounded_rectangle([ox + 3, oy + 4, ox + W + 2, oy + H + 3], radius=3, fill=(0, 0, 0, 86))
    # 墙体：只露底部一条
    wall_h = 9
    d.rectangle([ox + 2, oy + H - wall_h - 4, ox + W - 3, oy + H - 2], fill=wall)
    d.rectangle([ox + 2, oy + H - wall_h - 4, ox + W - 3, oy + H - wall_h - 2], fill=shade(wall, 1.18))
    d.rectangle([ox + 2, oy + H - 4, ox + W - 3, oy + H - 2], fill=wl)
    # 墙体木梁
    for x in range(ox + 8, ox + W - 4, 12):
        d.rectangle([x, oy + H - wall_h - 4, x + 1, oy + H - 2], fill=wd)
    # 屋顶：上宽下窄的梯形（俯视收纳感）
    ridge = H * 0.42
    top = oy + 2
    bot = oy + H - wall_h - 5
    pts = [(ox + 4, top), (ox + W - 5, top), (ox + W - 1, bot), (ox, bot)]
    d.polygon(pts, fill=roof)
    # 屋脊高光带（顶部 20%）
    d.polygon([(ox + 4, top), (ox + W - 5, top), (ox + W - 4, top + 4), (ox + 3, top + 4)], fill=rh)
    # 瓦片横纹
    y = top + 6
    row = 0
    while y < bot - 2:
        inset = int((y - top) / max(1.0, (bot - top)) * 2)
        d.line([(ox + 3 - inset, y), (ox + W - 6 + inset, y)], fill=rl)
        # 隔行错缝
        step = 5
        start = ox + 3 - inset + (0 if row % 2 == 0 else 3)
        for x in range(start, ox + W - 5 + inset, step):
            d.line([(x, y), (x, min(y + 3, bot - 2))], fill=shade(roof, 0.82))
        y += 4
        row += 1
    # 屋顶右侧暗部与左侧亮边
    d.polygon([(ox + W - 12, top + 4), (ox + W - 5, top), (ox + W - 1, bot), (ox + W - 10, bot)], fill=(0, 0, 0, 34))
    d.line([(ox + 4, top), (ox, bot)], fill=shade(rh, 1.08))
    # 轮廓
    d.line(pts + [pts[0]], fill=rl, width=1)
    # ---- 窗（屋顶面上：天窗 / 阁楼窗，暖黄发光）----
    wx = ox + W // 2 - 5
    wy = top + int((bot - top) * 0.38)
    d.rectangle([wx - 1, wy - 1, wx + 11, wy + 8], fill=wd)
    d.rectangle([wx, wy, wx + 10, wy + 7], fill=wdim)
    d.rectangle([wx + 1, wy + 1, wx + 9, wy + 6], fill=win)
    d.line([(wx + 5, wy), (wx + 5, wy + 7)], fill=wd)
    d.line([(wx, wy + 3), (wx + 10, wy + 3)], fill=wd)
    d.line([(wx + 1, wy + 1), (wx + 3, wy + 1)], fill=(255, 250, 220, 255))
    # ---- 底部墙面：门 + 窗 ----
    door_w = 8
    dx = ox + W // 2 - door_w // 2
    dy = oy + H - wall_h - 2
    d.rectangle([dx - 1, dy - 1, dx + door_w, oy + H - 2], fill=wd)
    d.rectangle([dx, dy, dx + door_w - 1, oy + H - 3], fill=wood)
    d.rectangle([dx, dy, dx + door_w - 1, dy + 1], fill=wh)
    d.point([(dx + door_w - 3, dy + 4)], fill=(255, 215, 120, 255))
    # 两侧墙窗
    for side in (-1, 1):
        cx = ox + W // 2 + side * (W // 2 - 11)
        if cx - 4 > ox + 2 and cx + 4 < ox + W - 3:
            d.rectangle([cx - 4, dy - 1, cx + 4, dy + 5], fill=wd)
            d.rectangle([cx - 3, dy, cx + 3, dy + 4], fill=win)
            d.line([(cx, dy), (cx, dy + 4)], fill=wd)
            d.line([(cx - 3, dy + 2), (cx + 3, dy + 2)], fill=wd)
    # ---- 烟囱 ----
    chx = ox + W - 14 if variant != "b" else ox + 9
    chy = top + 3
    d.rectangle([chx - 1, chy - 3, chx + 5, chy + 6], fill=wd)
    d.rectangle([chx, chy - 2, chx + 4, chy + 5], fill=pal and rgba(pal["stone"]) or (130, 130, 130, 255))
    d.rectangle([chx, chy - 2, chx + 4, chy - 1], fill=shade(rgba(pal["stone"]), 1.35))
    d.rectangle([chx + 1, chy - 1, chx + 3, chy + 1], fill=(25, 22, 25, 255))
    # 屋顶边缘散点苔/磨损
    for _ in range(6):
        x = rng.randint(ox + 4, ox + W - 6)
        yy = rng.randint(top + 5, bot - 3)
        d.point((x, yy), fill=mix(roof, rh, 0.35))
    im.save(os.path.join(OUT, "house_%s_%s.png" % (area, variant)))


def make_campfire():
    """篝火底座：石圈 + 交叉柴火 + 余烬（火焰与火星由 world_art.gd 逐帧绘制）。"""
    im = Image.new("RGBA", (28, 20), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    # 地面焦黑
    d.ellipse([2, 12, 26, 19], fill=(20, 16, 14, 150))
    # 石圈（下沿 7 块石头）
    stone, sh, sl = (118, 112, 104, 255), (166, 158, 146, 255), (66, 62, 58, 255)
    for i, (cx, cy, rx, ry) in enumerate([(4, 12, 4, 3), (9, 15, 4, 3), (18, 15, 4, 3), (23, 12, 4, 3), (6, 17, 3, 2), (14, 18, 5, 2), (22, 17, 3, 2)]):
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=sl)
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry - 1], fill=stone)
        d.arc([cx - rx, cy - ry, cx + rx, cy + ry], 190, 320, fill=sh)
    # 交叉柴火
    wood, wh, wl = (78, 50, 30, 255), (116, 78, 46, 255), (40, 24, 13, 255)
    for (x0, y0, x1, y1) in [(7, 11, 21, 15), (21, 11, 7, 15), (5, 14, 15, 16), (13, 16, 23, 14)]:
        d.line([(x0, y0 + 1), (x1, y1 + 1)], fill=wl, width=3)
        d.line([(x0, y0), (x1, y1)], fill=wood, width=3)
        d.line([(x0, y0 - 1), (x1, y1 - 1)], fill=wh, width=1)
    # 余烬（柴火缝隙里的红橙亮点）
    for (x, y, c) in [(12, 12, (255, 120, 40, 255)), (15, 13, (255, 190, 70, 255)), (10, 14, (230, 80, 30, 255)), (17, 12, (255, 150, 50, 255)), (13, 15, (255, 210, 110, 255))]:
        d.point((x, y), fill=c)
    im.save(os.path.join(OUT, "campfire.png"))


def make_fence(area):
    """木栅栏横段 16×12（可横向拼接）。"""
    pal = PAL[area]
    w, wh, wl = rgba(pal["wood"]), rgba(pal["wood_hi"]), rgba(pal["wood_lo"])
    im = Image.new("RGBA", (16, 13), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    for x in (2, 12):
        d.rectangle([x, 2, x + 2, 12], fill=w)
        d.rectangle([x, 2, x, 12], fill=wh)
        d.rectangle([x, 11, x + 2, 12], fill=wl)
    d.rectangle([0, 5, 15, 6], fill=w)
    d.rectangle([0, 9, 15, 10], fill=w)
    d.line([(0, 5), (15, 5)], fill=wh)
    d.line([(0, 9), (15, 9)], fill=wh)
    d.line([(0, 10), (15, 10)], fill=wl)
    im.save(os.path.join(OUT, "fence_%s.png" % area))


def make_signpost(area):
    """路牌：一根木杆 + 指路木板。"""
    pal = PAL[area]
    w, wh, wl = rgba(pal["wood"]), rgba(pal["wood_hi"]), rgba(pal["wood_lo"])
    im = Image.new("RGBA", (14, 18), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    d.rectangle([6, 5, 7, 17], fill=w)
    d.rectangle([6, 5, 6, 17], fill=wh)
    d.rectangle([1, 2, 12, 7], fill=w, outline=wl)
    d.rectangle([1, 2, 12, 3], fill=wh)
    d.rectangle([13, 4, 13, 5], fill=w)
    d.point((4, 4), fill=wl); d.point((6, 4), fill=wl); d.point((8, 4), fill=wl); d.point((10, 4), fill=wl)
    im.save(os.path.join(OUT, "signpost_%s.png" % area))


def make_tent(area="camp", variant="a"):
    """营地帐篷：斜脊帆布帐篷，42×36，底部开口透出暖光（火光照亮内部）。"""
    pal = PAL[area]
    canvas, warm, warm_lo = rgba("#b8a88c"), rgba("#8f7f66"), rgba("#5e5444")
    accent = rgba("#7a3b32")
    rope = rgba("#cfc3a8")
    pole = rgba("#6e5638")
    W, H = 42, 36
    im = Image.new("RGBA", (W + 4, H + 6), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    ox, oy = 2, 2
    # 地面投影
    d.ellipse([ox + 2, oy + H - 8, ox + W + 2, oy + H + 2], fill=(0, 0, 0, 100))
    # 帐篷主体：三角（左面背光、右面受光）
    apex = (ox + W // 2, oy + 2)
    bl = (ox + 2, oy + H - 8)
    br = (ox + W - 2, oy + H - 8)
    d.polygon([apex, bl, (ox + W // 2, oy + H - 8)], fill=warm_lo)
    d.polygon([apex, (ox + W // 2, oy + H - 8), br], fill=canvas)
    # 布面折痕与阴影
    for i in range(1, 6):
        t = i / 6.0
        x0 = int(apex[0] + (bl[0] - apex[0]) * t)
        y0 = int(apex[1] + (bl[1] - apex[1]) * t)
        x1 = int(apex[0] + (br[0] - apex[0]) * t)
        y1 = int(apex[1] + (br[1] - apex[1]) * t)
        d.line([(x0, y0), (ox + W // 2, y1)], fill=warm_lo)
        d.line([(ox + W // 2, y1), (x1, y1)], fill=shade(canvas, 0.86))
    # 受光右缘亮边
    d.line([apex, br], fill=shade(canvas, 1.25), width=2)
    # 缝线（中线）
    d.line([apex, (ox + W // 2, oy + H - 8)], fill=shade(canvas, 0.7))
    # 檐口深色镶边
    d.polygon([bl, (ox + W // 2, oy + H - 8), (ox + W // 2, oy + H - 4), (ox + 2, oy + H - 4)], fill=accent)
    d.polygon([(ox + W // 2, oy + H - 8), br, (ox + W - 2, oy + H - 4), (ox + W // 2, oy + H - 4)], fill=shade(accent, 1.2))
    # 入口：三角形暖光门帘（内里透火光）
    door = [(ox + W // 2, oy + H - 17), (ox + W // 2 - 7, oy + H - 5), (ox + W // 2 + 7, oy + H - 5)]
    d.polygon(door, fill=(34, 24, 22, 255))
    d.polygon([(ox + W // 2, oy + H - 15), (ox + W // 2 - 4, oy + H - 6), (ox + W // 2 + 4, oy + H - 6)], fill=rgba(pal["window"]))
    d.polygon([(ox + W // 2, oy + H - 12), (ox + W // 2 - 2, oy + H - 6), (ox + W // 2 + 2, oy + H - 6)], fill=(255, 246, 214, 255))
    # 门帘掀开的一角
    d.polygon([(ox + W // 2, oy + H - 17), (ox + W // 2 + 7, oy + H - 5), (ox + W // 2 + 3, oy + H - 5)], fill=warm)
    d.line([(ox + W // 2, oy + H - 17), (ox + W // 2 + 7, oy + H - 5)], fill=warm_lo)
    # 顶部旗杆 + 小旗
    d.line([(apex[0], apex[1]), (apex[0], oy - 2)], fill=pole)
    d.polygon([(apex[0], oy - 2), (apex[0] + 7, oy), (apex[0], oy + 3)], fill=accent)
    # 地钉与拉绳
    d.line([(ox + 3, oy + H - 10), (ox - 2, oy + H - 2)], fill=rope)
    d.line([(ox + W - 4, oy + H - 10), (ox + W + 2, oy + H - 2)], fill=rope)
    d.point([(ox - 2, oy + H - 2)], fill=(150, 150, 150, 255))
    d.point([(ox + W + 2, oy + H - 2)], fill=(150, 150, 150, 255))
    im.save(os.path.join(OUT, "tent_%s_%s.png" % (area, variant)))


def make_bedroll(area="camp"):
    """铺在地上的睡袋卷（俯视斜放），42×14。"""
    canvas, canvas_lo, canvas_hi = rgba("#8f7f66"), rgba("#5e5444"), rgba("#b8a88c")
    accent = rgba("#7a3b32")
    im = Image.new("RGBA", (40, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([2, 11, 37, 15], fill=(0, 0, 0, 90))
    d.rounded_rectangle([3, 4, 35, 12], radius=4, fill=canvas_lo)
    d.rounded_rectangle([3, 2, 34, 10], radius=4, fill=canvas)
    d.rounded_rectangle([4, 3, 32, 5], radius=2, fill=canvas_hi)
    # 卷起的一端
    d.ellipse([30, 2, 39, 12], fill=canvas_lo, outline=accent)
    d.ellipse([32, 4, 37, 10], fill=canvas)
    d.ellipse([34, 6, 36, 8], fill=canvas_lo)
    # 绑带
    for bx in (12, 22):
        d.rectangle([bx, 2, bx + 2, 11], fill=accent)
    im.save(os.path.join(OUT, "bedroll.png"))


def make_backpack(area="camp"):
    """行囊背包：22×20，帆布包身 + 皮革扣带 + 卷起的毯子。"""
    canvas, canvas_lo, canvas_hi = rgba("#8a7a5c"), rgba("#5a4e38"), rgba("#b3a17a")
    leather, leather_hi = rgba("#6a4528"), rgba("#8d6038")
    im = Image.new("RGBA", (24, 22), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([2, 16, 21, 21], fill=(0, 0, 0, 95))
    d.rounded_rectangle([3, 6, 20, 19], radius=3, fill=canvas_lo)
    d.rounded_rectangle([3, 5, 19, 18], radius=3, fill=canvas)
    d.rounded_rectangle([4, 5, 17, 8], radius=2, fill=canvas_hi)
    # 翻盖
    d.rounded_rectangle([4, 8, 18, 12], radius=2, fill=leather)
    d.line([(4, 8), (18, 8)], fill=leather_hi)
    # 皮带扣
    d.rectangle([10, 11, 12, 13], fill=(214, 190, 120, 255))
    d.point((11, 12), fill=leather)
    # 侧袋
    d.rounded_rectangle([1, 10, 4, 16], radius=1, fill=leather)
    d.rounded_rectangle([19, 11, 22, 17], radius=1, fill=shade(leather, 0.8))
    # 顶上的毯子卷
    d.rounded_rectangle([4, 2, 18, 6], radius=2, fill=rgba("#9a5a48"))
    d.line([(5, 3), (17, 3)], fill=rgba("#c07a62"))
    im.save(os.path.join(OUT, "backpack.png"))


def make_log(area="camp"):
    """倒木：横放在地，32×14。"""
    wood, wood_hi, wood_lo = rgba(PAL[area]["wood"]), rgba(PAL[area]["wood_hi"]), rgba(PAL[area]["wood_lo"])
    im = Image.new("RGBA", (36, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([3, 10, 33, 15], fill=(0, 0, 0, 95))
    d.rounded_rectangle([3, 4, 31, 12], radius=4, fill=wood)
    d.rounded_rectangle([4, 4, 30, 6], radius=2, fill=wood_hi)
    d.line([(5, 10), (30, 10)], fill=wood_lo)
    d.ellipse([28, 3, 35, 12], fill=wood_lo, outline=wood_hi)
    d.ellipse([30, 5, 33, 10], fill=wood)
    # 树皮纹
    for x in (9, 15, 21):
        d.line([(x, 6), (x + 2, 9)], fill=wood_lo)
    # 小枝
    d.line([(10, 4), (7, 1)], fill=wood)
    d.line([(22, 4), (25, 1)], fill=wood)
    # 菌菇
    d.point((8, 11), fill=(210, 200, 170, 255)); d.point((9, 11), fill=(210, 200, 170, 255))
    im.save(os.path.join(OUT, "log.png"))


def make_moon():
    """弯月 14×14 像素图标（冷色）。"""
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([2, 2, 13, 13], fill=(226, 232, 244, 255))
    d.ellipse([5, 1, 16, 12], fill=(0, 0, 0, 0))
    d.point((5, 6), fill=(190, 200, 220, 255)); d.point((6, 9), fill=(190, 200, 220, 255))
    im.save(os.path.join(OUT, "moon.png"))


def make_stars():
    """3 种星星像素（4×4 / 6×6 / 8×8）供营地闪烁。"""
    for i, s in enumerate((4, 6, 8)):
        im = Image.new("RGBA", (s, s), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
        c = s // 2
        d.line([(c, 0), (c, s - 1)], fill=(230, 236, 250, 255))
        d.line([(0, c), (s - 1, c)], fill=(230, 236, 250, 255))
        for k in range(1, c):
            a = int(200 - k * 45)
            d.point((c - k, c), fill=(230, 236, 250, a)); d.point((c + k, c), fill=(230, 236, 250, a))
            d.point((c, c - k), fill=(230, 236, 250, a)); d.point((c, c + k), fill=(230, 236, 250, a))
        im.save(os.path.join(OUT, "star_%d.png" % i))


if __name__ == "__main__":
    for area in PAL:
        make_tiles(area)
        make_tree(area); make_pine(area); make_bush(area); make_rock(area); make_grass(area)
        make_crate(area); make_barrel(area)
        make_fence(area); make_signpost(area)
        for v in ("a", "b", "c"):
            make_house(area, v)
    make_lantern()
    make_well()
    make_campfire()
    make_tent()
    make_bedroll()
    make_backpack()
    make_log("camp")
    make_moon()
    make_stars()
    print("generated", len(os.listdir(OUT)), "files in", OUT)
