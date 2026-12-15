# -*- coding: utf-8 -*-
"""
战斗场景中景层重绘（6 地点 × 960×360 RGBA，俯视角像素风）
========================================================
只重画 *_mid.png（地面上的大件：屋顶/岩石/水面/废墟/树丛）。
far / near 两层保持原样；方向、尺寸、色板与 area_theme.gd 一致。

用法：
    python tools/gen_battle_bgs.py
    godot --headless --path D:\\works\\games --import
"""
from PIL import Image, ImageDraw
import math, random, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "backgrounds")
W, H = 960, 360

PAL = {
    "suburb":   {"base": "#8a7350", "accent": "#6b7c4a"},
    "oldtown":  {"base": "#7a4a3a", "accent": "#5a5550"},
    "ferry":    {"base": "#3a5f6b", "accent": "#6b5440"},
    "farside":  {"base": "#4a4055", "accent": "#3a4a3a"},
    "mountain": {"base": "#555550", "accent": "#3a4a5a"},
    "home":     {"base": "#8a6030", "accent": "#a08040"},
}


def hx(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c)


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


class Layer:
    def __init__(self):
        self.im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)

    def rect(self, x, y, w, h, c, a=255):
        if w <= 0 or h <= 0:
            return
        self.d.rectangle([x, y, x + w - 1, y + h - 1], fill=c + (a,))

    def poly(self, pts, c, a=255):
        self.d.polygon([(int(p[0]), int(p[1])) for p in pts], fill=c + (a,))

    def line(self, pts, c, width=1, a=255):
        self.d.line([(int(p[0]), int(p[1])) for p in pts], fill=c + (a,), width=width)

    def ell(self, cx, cy, rx, ry, c, a=255):
        self.d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=c + (a,))

    # ---------- 通用：屋顶 ----------
    def roof(self, x, y, w, h, base, ridge_h=0.42, shingles=True, lit=1.22, dark=0.52, hole=False, window=True):
        """俯视双坡屋顶：上半受光、下半背光、中间屋脊线、瓦片横纹、投影、烟囱、天窗。"""
        top, bot = shade(base, lit), shade(base, dark)
        # 投影
        self.rect(x + 5, y + 6, w, h, shade(base, 0.30), 120)
        # 两个坡面
        ridge_y = y + int(h * ridge_h)
        self.rect(x, y, w, max(1, ridge_y - y), top)
        self.rect(x, ridge_y, w, max(1, y + h - ridge_y), bot)
        # 瓦片横纹
        if shingles:
            for yy in range(y + 4, y + h - 2, 5):
                col = shade(top, 0.82) if yy < ridge_y else shade(bot, 0.72)
                self.rect(x + 2, yy, w - 4, 1, col, 170)
            # 竖缝（错缝）
            for row, yy in enumerate(range(y + 4, y + h - 3, 5)):
                off = 6 if row % 2 == 0 else 12
                for xx in range(x + off, x + w - 3, 12):
                    col = shade(top, 0.76) if yy < ridge_y else shade(bot, 0.66)
                    self.rect(xx, yy - 2, 1, 2, col, 140)
        # 屋脊：亮线 + 暗线
        self.rect(x, ridge_y - 1, w, 2, shade(base, 0.36))
        self.rect(x + 1, ridge_y - 2, w - 2, 1, shade(top, 1.12), 170)
        # 屋檐底边
        self.rect(x - 1, y + h - 1, w + 2, 3, shade(base, 0.32))
        # 轮廓
        self.d.rectangle([x, y, x + w - 1, y + h - 1], outline=shade(base, 0.16) + (255,), width=1)
        # 四角小挑檐
        self.rect(x - 1, y, 1, 2, shade(base, 0.2))
        self.rect(x + w, y, 1, 2, shade(base, 0.2))
        # 烟囱
        cx = x + int(w * 0.78)
        self.rect(cx - 3, y - 6, 8, 12, shade(base, 0.42))
        self.rect(cx - 2, y - 5, 6, 9, shade(base, 0.58))
        self.rect(cx - 4, y - 7, 10, 2, shade(base, 0.30))
        # 天窗 / 窗（暖光）
        if window:
            for wx_ratio, wy in ((0.14, y + int(h * 0.10)), (0.52, y + int(h * 0.64))):
                if w < 34:
                    continue
                wx = x + int(w * wx_ratio)
                self.rect(wx - 1, wy - 1, 9, 7, shade(base, 0.26))
                self.rect(wx, wy, 7, 5, (255, 196, 110))
                self.rect(wx + 1, wy + 1, 5, 3, (255, 232, 176))
        # 破洞（破败屋顶）
        if hole:
            hx0, hy0 = x + w // 2 - 4, ridge_y + 2
            self.poly([(hx0, hy0), (hx0 + 8, hy0 - 2), (hx0 + 12, hy0 + 4), (hx0 + 3, hy0 + 7)], shade(base, 0.2))

    # ---------- 通用：树 ----------
    def tree(self, x, y, r, base, accent):
        # 俯视树冠：暗影 + 主团 + 受光高光 + 枝干
        self.ell(x + 4, y + 5, r, r * 0.86, shade(base, 0.24), 130)
        g = mix(base, accent, 0.55)
        self.ell(x, y, r, r * 0.86, shade(g, 0.62))
        self.ell(x - 2, y - 2, r - 3, r * 0.86 - 3, shade(g, 0.82))
        self.ell(x - 3, y - 4, int(r * 0.42), int(r * 0.34), shade(g, 1.02), 200)
        # 树冠边上的叶簇缺口（让轮廓不圆）
        for k in range(5):
            a = k * 1.31 + x * 0.07
            fx = int(x + math.cos(a) * (r - 1))
            fy = int(y + math.sin(a) * (r * 0.86 - 1))
            self.ell(fx, fy, 2, 2, shade(base, 0.38), 160)

    def pine(self, x, y, r, base):
        g = shade(base, 0.7)
        self.ell(x + 2, y + 3, r, r * 0.8, shade(base, 0.24), 120)
        for k in range(3):
            rr = r - k * 2
            self.ell(x + (k - 1) * 2, y - k * 2, rr, rr * 0.7, shade(g, 0.62 + k * 0.16))
        self.d.ellipse([x - 2, y - 6, x + 2, y - 2], fill=shade(g, 1.15) + (255,))

    def rock(self, x, y, rx, ry, base):
        # 岩石：投影 + 主体 + 顶面高光 + 裂缝
        self.ell(x + 3, y + 3, rx, ry, shade(base, 0.26), 140)
        self.ell(x, y, rx, ry, shade(base, 0.62))
        self.ell(x - 1, y - 1, rx - 2, ry - 2, shade(base, 0.82))
        self.ell(x - rx // 3, y - ry // 3, max(1, rx // 3), max(1, ry // 3), shade(base, 1.12), 170)
        self.d.arc([x - rx, y - ry, x + rx, y + ry], 200, 330, fill=shade(base, 0.3) + (255,), width=1)
        # 裂纹
        self.line([(x - rx // 3, y), (x, y + 1), (x + 2, y + ry // 2)], shade(base, 0.34), 1, 160)

    def grass_tuft(self, x, y, c):
        self.line([(x, y), (x - 2, y - 4)], c)
        self.line([(x, y), (x, y - 5)], shade(c, 1.15))
        self.line([(x, y), (x + 2, y - 3)], c)

    def save(self, area):
        p = os.path.join(OUT, "%s_mid.png" % area)
        self.im.save(p)
        print("saved", p)


# ============================================================
def make_suburb():
    L = Layer()
    b, a = hx(PAL["suburb"]["base"]), hx(PAL["suburb"]["accent"])
    rng = random.Random(4242)
    # 枯草地
    for _ in range(200):
        x, y = rng.randint(4, W - 6), rng.randint(6, H - 6)
        L.grass_tuft(x, y, shade(a, 0.55))
    # 零散矮屋（俯视）
    houses = [(60, 66, 78, 46, True), (252, 40, 88, 50, False), (520, 84, 74, 44, True),
              (742, 54, 92, 52, False), (150, 226, 86, 48, False), (452, 246, 70, 42, True),
              (660, 222, 88, 50, False), (862, 250, 68, 44, True), (330, 150, 58, 34, False)]
    for (x, y, w, h, hole) in houses:
        L.roof(x, y, w, h, b, hole=hole)
    # 废墟残墙
    for _ in range(8):
        x, y = rng.randint(20, W - 80), rng.randint(20, H - 40)
        w = rng.randint(24, 52)
        L.rect(x + 2, y + 2, w, 6, shade(b, 0.24), 110)
        L.rect(x, y, w, 6, shade(b, 0.52))
        L.rect(x, y, w, 1, shade(b, 0.66))
    # 枯树 / 树丛
    for _ in range(22):
        x, y = rng.randint(10, W - 10), rng.randint(10, H - 10)
        L.tree(x, y, rng.randint(11, 17), b, a)
    # 干草堆 / 石头
    for _ in range(14):
        x, y = rng.randint(14, W - 14), rng.randint(14, H - 14)
        L.rock(x, y, rng.randint(5, 9), rng.randint(4, 6), b)
    L.save("suburb")


def make_oldtown():
    L = Layer()
    b, a = hx(PAL["oldtown"]["base"]), hx(PAL["oldtown"]["accent"])
    rng = random.Random(999)
    # 密集街区：成排屋顶，中间留小巷
    blocks = [
        (34, 34, 92, 58, True), (148, 30, 84, 52, False), (262, 38, 96, 56, True), (392, 28, 78, 48, False),
        (520, 34, 88, 54, False), (650, 30, 92, 56, True), (782, 36, 74, 50, False), (880, 30, 62, 52, False),
        (64, 136, 84, 52, False), (176, 140, 92, 54, True), (296, 132, 76, 46, False), (432, 138, 88, 52, True),
        (548, 132, 80, 48, False), (664, 140, 92, 54, True), (786, 134, 76, 50, False), (884, 138, 60, 46, True),
        (40, 240, 88, 52, False), (156, 246, 80, 48, True), (300, 238, 86, 52, False), (420, 246, 72, 46, False),
        (552, 238, 92, 54, True), (686, 244, 82, 48, False), (790, 240, 86, 52, False), (888, 244, 56, 44, True),
    ]
    for (x, y, w, h, hole) in blocks:
        L.roof(x, y, w, h, mix(b, a, 0.15), hole=hole)
    # 街面：木箱 / 水井 / 破车
    for _ in range(26):
        x, y = rng.randint(12, W - 20), rng.randint(12, H - 20)
        L.rect(x + 1, y + 2, 9, 8, shade(b, 0.25), 130)
        L.rect(x, y, 9, 8, shade(a, 0.7))
        L.rect(x, y, 9, 2, shade(a, 0.95))
        L.d.rectangle([x, y, x + 8, y + 7], outline=shade(b, 0.22) + (255,))
    for (wx, wy) in [(206, 208), (610, 200), (822, 206)]:
        L.ell(wx + 2, wy + 3, 11, 8, shade(b, 0.22), 150)
        L.ell(wx, wy, 11, 8, shade(a, 0.85))
        L.ell(wx, wy, 8, 6, shade(a, 0.55))
        L.d.ellipse([wx - 11, wy - 8, wx + 11, wy + 8], outline=shade(b, 0.22) + (255,))
        L.ell(wx, wy, 4, 3, shade(b, 0.2))
    # 破损残瓦碎屑
    for _ in range(220):
        x, y = rng.randint(4, W - 6), rng.randint(4, H - 6)
        L.rect(x, y, rng.choice([1, 2, 2, 3]), 1, shade(b, rng.choice([0.36, 0.62, 0.76])), 150)
    L.save("oldtown")


def make_mountain():
    L = Layer()
    b, a = hx(PAL["mountain"]["base"]), hx(PAL["mountain"]["accent"])
    rng = random.Random(808)
    # 岩地：大块岩石群（有高光/裂纹/投影，不再是纯圆斑）
    for _ in range(52):
        x, y = rng.randint(18, W - 18), rng.randint(18, H - 18)
        rx, ry = rng.randint(8, 17), rng.randint(6, 11)
        L.rock(x, y, rx, ry, mix(b, a, 0.35))
    # 碎石坡
    for _ in range(260):
        x, y = rng.randint(4, W - 6), rng.randint(4, H - 6)
        r = rng.choice([1, 2, 2, 3])
        L.ell(x, y, r, max(1, r - 1), shade(b, rng.choice([0.42, 0.68, 0.86])), 200)
    # 窄石台 / 断崖边（横向暗带 + 亮缘）
    for _ in range(7):
        x, y = rng.randint(20, W - 160), rng.randint(30, H - 30)
        w = rng.randint(70, 150)
        L.poly([(x, y), (x + w, y - 6), (x + w + 8, y + 8), (x + 8, y + 12)], shade(b, 0.32))
        L.line([(x, y), (x + w, y - 6)], shade(b, 0.92), 2)
        L.line([(x + 8, y + 12), (x + w + 8, y + 8)], shade(b, 0.2), 2)
    # 稀疏针叶树
    for _ in range(18):
        x, y = rng.randint(14, W - 14), rng.randint(14, H - 14)
        L.pine(x, y, rng.randint(8, 13), a)
    L.save("mountain")


def make_ferry():
    L = Layer()
    b, a = hx(PAL["ferry"]["base"]), hx(PAL["ferry"]["accent"])
    rng = random.Random(77)
    # 水面在画面右侧 46%（俯视河岸），左岸是泥地/木栈道
    shore_x = 470
    # 岸线：暗岸 + 湿沙边
    L.poly([(shore_x, 0), (shore_x + 26, 0), (shore_x + 34, H), (shore_x, H)], shade(b, 0.22))
    L.poly([(shore_x - 12, 0), (shore_x + 2, 0), (shore_x + 4, H), (shore_x - 12, H)], shade(a, 0.72), 220)
    # 水面：大尺度渐变（远亮近暗）+ 亮暗波纹，避免整片纯色
    pxw = L.im.load()
    for yy in range(H):
        for xx in range(shore_x + 20, W):
            t = (xx - shore_x - 20) / max(1.0, W - shore_x - 20.0)
            k = 0.74 - 0.20 * t + 0.03 * math.sin(yy * 0.07 + t * 5.0)
            pxw[xx, yy] = shade(b, k) + (255,)
    water = shade(b, 0.62)
    for i in range(70):
        y = 8 + i * 5 + rng.randint(-1, 1)
        x0 = shore_x + 22 + rng.randint(0, 60)
        ln = rng.randint(18, 70)
        L.line([(x0, y), (x0 + ln, y)], shade(water, 1.22), 1, 150)
        L.line([(x0 + 10, y + 2), (x0 + ln + 14, y + 2)], shade(water, 0.82), 1, 130)
    # 浮标 / 睡莲叶
    for _ in range(26):
        x, y = rng.randint(shore_x + 40, W - 12), rng.randint(12, H - 12)
        L.ell(x, y, 5, 3, shade(a, 0.55), 220)
        L.line([(x - 4, y), (x + 3, y)], shade(a, 0.9), 1, 200)
    # 木栈道：两条伸向水面（横木板 + 木桩）
    for (px, py, pw, ph) in [(shore_x - 40, 92, 300, 34), (shore_x - 30, 236, 250, 30)]:
        L.rect(px + 4, py + 6, pw, ph, shade(b, 0.22), 150)
        for row in range(ph // 5):
            L.rect(px, py + row * 5, pw, 4, shade(a, 0.75 + (0.12 if row % 2 == 0 else 0.0)))
            L.rect(px, py + row * 5, pw, 1, shade(a, 1.15), 200)
        for sx in range(px, px + pw, 46):
            L.rect(sx, py - 3, 5, ph + 6, shade(a, 0.35))
            L.rect(sx, py - 3, 5, 2, shade(a, 0.6))
        L.d.rectangle([px, py, px + pw, py + ph], outline=shade(a, 0.22) + (255,))
    # 小木船（两条）
    for (bx, by, flip) in [(600, 170, False), (700, 310, True)]:
        hull = [(bx, by), (bx + 54, by + 4), (bx + 64, by + 16), (bx + 52, by + 28), (bx + 2, by + 22), (bx - 8, by + 10)]
        if flip:
            hull = [(2 * bx + 56 - x, y) for (x, y) in hull]
        L.poly(hull, shade(a, 0.55))
        L.poly([(hull[0][0] + 6, hull[0][1] + 5), (hull[1][0] - 6, hull[1][1] + 6),
                (hull[2][0] - 8, hull[2][1] - 2), (hull[5][0] + 2, hull[5][1] - 1)], shade(a, 0.82))
        L.line(hull + [hull[0]], shade(a, 0.24), 2)
    # 岸边木桩与芦苇
    for _ in range(30):
        y = rng.randint(6, H - 6)
        x = shore_x - rng.randint(2, 14)
        L.line([(x, y), (x + rng.randint(-2, 2), y - rng.randint(5, 11))], shade(a, 0.68), 1)
    for _ in range(10):
        x, y = rng.randint(14, shore_x - 24), rng.randint(14, H - 14)
        L.rock(x, y, rng.randint(5, 10), rng.randint(4, 7), mix(b, a, 0.5))
    # 左侧岸上的小屋/货栈
    for (x, y, w, h) in [(70, 46, 84, 52), (190, 180, 76, 46), (310, 44, 64, 40)]:
        L.roof(x, y, w, h, mix(b, a, 0.35))
    L.save("ferry")


def make_farside():
    L = Layer()
    b, a = hx(PAL["farside"]["base"]), hx(PAL["farside"]["accent"])
    rng = random.Random(313)
    # 倒塌的墙基：长条 + 断口 + 投影
    for _ in range(16):
        x = rng.randint(10, W - 150)
        y = rng.randint(14, H - 20)
        w = rng.randint(70, 150)
        L.rect(x + 3, y + 3, w, 6, shade(b, 0.22), 150)
        L.rect(x, y, w, 6, shade(b, 0.56))
        L.rect(x, y, w, 1, shade(b, 0.82))
        if rng.random() < 0.6:
            gx = x + rng.randint(14, max(15, w - 30))
            L.rect(gx, y - 1, rng.randint(10, 24), 8, (0, 0, 0), 0)  # 透明断口
            # 重建透明断口：直接用像素擦除
            px = L.im.load()
            for yy in range(y, y + 6):
                for xx in range(gx, gx + 12):
                    if 0 <= xx < W and 0 <= yy < H:
                        px[xx, yy] = (0, 0, 0, 0)
    # 倒塌屋顶的残骸（半埋的瓦片斜纹）
    for _ in range(10):
        x, y = rng.randint(20, W - 80), rng.randint(20, H - 40)
        L.poly([(x, y), (x + 46, y - 8), (x + 64, y + 14), (x + 18, y + 22)], shade(b, 0.42))
        L.poly([(x + 6, y + 2), (x + 44, y - 4), (x + 54, y + 10), (x + 20, y + 15)], shade(b, 0.58))
        for k in range(4):
            L.line([(x + 10 + k * 12, y + 2 - k), (x + 24 + k * 9, y + 16)], shade(b, 0.34), 1)
    # 铁刺（小三角簇）
    for _ in range(70):
        sx, sy = rng.randint(6, W - 6), rng.randint(6, H - 6)
        for row in range(3):
            hw = 4 - row
            L.rect(sx - hw, sy + row * 2, hw * 2 + 1, 1, shade(a, 0.55 + row * 0.12))
            L.rect(sx, sy + row * 2, 1, 2, shade(a, 1.1), 220)
    # 断墙间的冷光水洼（对岸特色，打破大面积纯色）
    for (px, py, pr) in [(120, 92, 22), (330, 196, 18), (520, 70, 16), (700, 250, 24), (880, 120, 18), (210, 308, 15), (600, 160, 13)]:
        L.ell(px, py, pr, int(pr * 0.62), shade(b, 0.36), 235)
        L.ell(px, py, pr - 4, int(pr * 0.62) - 2, shade(b, 0.52), 150)
        L.ell(px - 3, py - 2, max(2, pr // 4), max(1, pr // 7), shade(a, 0.9), 110)
    # 暗绿枯草 + 乱石
    for _ in range(130):
        x, y = rng.randint(4, W - 6), rng.randint(4, H - 6)
        L.grass_tuft(x, y, shade(a, 0.62))
    for _ in range(24):
        x, y = rng.randint(14, W - 14), rng.randint(14, H - 14)
        L.rock(x, y, rng.randint(6, 13), rng.randint(4, 8), b)
    L.save("farside")


def make_home():
    L = Layer()
    b, a = hx(PAL["home"]["base"]), hx(PAL["home"]["accent"])
    rng = random.Random(1203)
    # 整齐的村舍（两排）+ 暖窗 + 烟囱
    houses = [(70, 48, 96, 56), (226, 38, 86, 54), (384, 52, 92, 56), (560, 42, 88, 54), (736, 48, 94, 56), (862, 44, 62, 50),
              (110, 218, 88, 54), (286, 228, 96, 56), (470, 222, 80, 52), (632, 228, 92, 56), (800, 222, 86, 54)]
    for (x, y, w, h) in houses:
        L.roof(x, y, w, h, mix(b, a, 0.25))
    # 菜地 / 田垄（成排短横线）
    for (fx, fy, fw, fh) in [(60, 150, 130, 40), (250, 146, 110, 44), (600, 148, 150, 42), (800, 150, 120, 40)]:
        L.rect(fx, fy, fw, fh, shade(a, 0.5), 220)
        for row in range(0, fh - 4, 7):
            L.rect(fx + 4, fy + 3 + row, fw - 8, 2, shade(a, 0.72), 220)
            for k in range(fx + 8, fx + fw - 6, 14):
                L.rect(k, fy + 2 + row, 2, 3, shade(a, 0.95), 200)
    # 石路 / 木栅
    for (px, py, pw, ph) in [(0, 120, W, 14), (0, 196, W, 10), (444, 0, 10, H)]:
        L.rect(px, py, pw, ph, shade(b, 0.48))
        for k in range(px, px + pw, 16):
            L.rect(k, py, 1, ph, shade(b, 0.34), 220)
        L.rect(px, py, pw, 1, shade(b, 0.72), 200)
    # 井 / 水缸 / 草垛
    for (wx, wy) in [(430, 172), (170, 188), (700, 190)]:
        L.ell(wx + 2, wy + 3, 10, 7, shade(b, 0.24), 150)
        L.ell(wx, wy, 10, 7, shade(a, 0.82))
        L.ell(wx, wy, 7, 4, shade(b, 0.28))
        L.d.ellipse([wx - 10, wy - 7, wx + 10, wy + 7], outline=shade(b, 0.22) + (255,))
    for _ in range(14):
        x, y = rng.randint(20, W - 20), rng.randint(20, H - 20)
        L.ell(x + 2, y + 2, 8, 7, shade(b, 0.28), 110)
        L.ell(x, y, 8, 7, shade(a, 0.86))
        L.ell(x - 1, y - 1, 5, 4, shade(a, 1.06), 200)
    # 树
    for _ in range(18):
        x, y = rng.randint(16, W - 16), rng.randint(16, H - 16)
        L.tree(x, y, rng.randint(9, 15), b, a)
    L.save("home")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    make_suburb()
    make_oldtown()
    make_mountain()
    make_ferry()
    make_farside()
    make_home()
    print("done. run: godot --headless --path <project> --import")
