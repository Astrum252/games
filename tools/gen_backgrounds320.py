# -*- coding: utf-8 -*-
"""
320x180 原生背景生成器（6 地点 × 远/中/近三层）
===============================================
不用 1280×720 缩小——直接按逻辑分辨率画，每个像素都落在最终画面上。

色彩规则（来自 area_theme.gd）：
  suburb #8a7350  oldtown #7a4a3a  ferry #3a5f6b
  farside #4a4055 mountain #555550 home #8a6030

亮度规则（验收：「色相能区分、亮度不忽明忽暗」）：
  far  ≈ 0.30×base   mid ≈ 0.50×base   near ≈ 0.72×base
  三层都乘同一个 base 色相，亮度固定，切地点时亮度曲线一致。

铁律：
  红色只给敌人，青色只给玩家 —— 背景不出现 #ff4a4a / #66fcf1。
  所有图 320×180，整数倍放大不模糊。
"""
from PIL import Image, ImageDraw
import math, random, os

ROOT = r"D:\works\games"
OUT = os.path.join(ROOT, "assets", "backgrounds")
W, H = 320, 180

BASE = {
    "suburb":   "#8a7350",
    "oldtown":  "#7a4a3a",
    "ferry":    "#3a5f6b",
    "farside":  "#4a4055",
    "mountain": "#555550",
    "home":     "#8a6030",
}
# 层亮度系数（统一，保证不忽明忽暗）
LUMA = {"far": 0.30, "mid": 0.50, "near": 0.72}


def hx(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i+2],16) for i in (0,2,4))


def scale_col(c, k):
    return tuple(max(0,min(255,int(v*k))) for v in c)


def new(color):
    im = Image.new("RGBA", (W,H), (0,0,0,0))
    ImageDraw.Draw(im).rectangle([0,0,W-1,H-1], fill=tuple(color)+(255,))
    return im


# ---------- 各地点三层绘制 ----------
def draw_far(area):
    base = hx(BASE[area]); c = scale_col(base, LUMA["far"])
    im = Image.new("RGBA", (W,H), tuple(c)+(255,))
    d = ImageDraw.Draw(im)
    if area == "suburb":
        # 天空 + 远山低矮剪影
        for y in range(H):
            t = y/H
            cc = scale_col(base, 0.24 + t*0.10)
            d.line([(0,y),(W,y)], fill=cc+(255,))
        rng = random.Random(11)
        pts = [(0,H)]
        for x in range(0,W+1,20):
            pts.append((x, 92 + rng.randint(-8,8)))
        pts.append((W,H))
        d.polygon(pts, fill=scale_col(base,0.27)+(255,))
    elif area == "oldtown":
        # 烟尘天空，顶部略暗
        for y in range(H):
            t = y/H
            cc = scale_col(base, 0.22 + t*0.12)
            d.line([(0,y),(W,y)], fill=cc+(255,))
        for x in range(0,W,26):
            d.rectangle([x,70+ (x//26%3)*6, x+18, H], fill=scale_col(base,0.26)+(255,))
    elif area == "mountain":
        for y in range(H):
            cc = scale_col(base, 0.20 + (y/H)*0.14)
            d.line([(0,y),(W,y)], fill=cc+(255,))
        # 锯齿山峰
        peaks=[(0,110),(40,52),(80,96),(120,38),(175,88),(220,46),(265,94),(320,58),(320,180),(0,180)]
        d.polygon(peaks, fill=scale_col(base,0.25)+(255,))
    elif area == "ferry":
        for y in range(H):
            cc = scale_col(base, 0.22 + (y/H)*0.12)
            d.line([(0,y),(W,y)], fill=cc+(255,))
        # 远处水天线
        d.rectangle([0,100,W,104], fill=scale_col(base,0.27)+(255,))
    elif area == "farside":
        for y in range(H):
            cc = scale_col(base, 0.20 + (y/H)*0.13)
            d.line([(0,y),(W,y)], fill=cc+(255,))
        # 冷紫废墟剪影
        for x in range(0,W,30):
            h = 40 + (x//30%4)*9
            d.rectangle([x,H-h,x+24,H], fill=scale_col(base,0.26)+(255,))
    elif area == "home":
        # 暖色黄昏渐变
        for y in range(H):
            t = y/H
            cc = scale_col(base, 0.26 + t*0.14)
            d.line([(0,y),(W,y)], fill=cc+(255,))
        d.ellipse([240,26,280,66], fill=scale_col(base,0.42)+(255,))  # 落日
    return im


def draw_mid(area):
    base = hx(BASE[area]); c = scale_col(base, LUMA["mid"])
    im = Image.new("RGBA", (W,H), (0,0,0,0))
    d = ImageDraw.Draw(im)
    if area == "suburb":
        # 低矮破屋（3 间）+ 枯草
        for x,w,h in [(18,54,30),(104,62,38),(218,50,26)]:
            y = 112-h
            d.rectangle([x,y,x+w,112], fill=c+(255,))
            d.polygon([(x-3,y),(x+w//2,y-16),(x+w+3,y)], fill=scale_col(base,0.60)+(255,))
            d.rectangle([x+w//2-4,y+10,x+w//2+4,y+22], fill=scale_col(base,0.28)+(255,))  # 窗
        for gx in range(4,W-4,7):
            d.line([(gx,112),(gx+1,112-(gx%5))], fill=scale_col(base,0.58)+(255,))
    elif area == "oldtown":
        # 密集砖房 + 烟囱
        rng = random.Random(7)
        x=0
        while x<W:
            w = rng.randint(22,44); h = rng.randint(40,86)
            d.rectangle([x,112-h,x+w,112], fill=c+(255,))
            # 砖缝
            for yy in range(112-h+6,112,8):
                d.line([(x,yy),(x+w,yy)], fill=scale_col(base,0.40)+(255,))
            if x%3==0:
                d.rectangle([x+w-8,112-h-14,x+w-2,112-h], fill=scale_col(base,0.44)+(255,))
            x += w+2
    elif area == "mountain":
        # 中景岩壁剪影
        rng=random.Random(13)
        for x in range(0,W,40):
            h=rng.randint(34,68)
            d.polygon([(x,120),(x+20,120-h),(x+40,120)], fill=c+(255,))
    elif area == "ferry":
        # 水面 + 木桩 + 栈桥 + 船影
        d.rectangle([0,104,W,132], fill=scale_col(base,0.44)+(255,))
        for px in range(14,W,34):
            d.rectangle([px,84,px+5,124], fill=scale_col(base,0.62)+(255,))
        d.rectangle([0,118,W,124], fill=scale_col(base,0.58)+(255,))
        for bx in (70,205):
            d.polygon([(bx-22,110),(bx+22,110),(bx+15,122),(bx-15,122)], fill=scale_col(base,0.38)+(255,))
        for wy in range(108,132,6):
            d.line([(8+(wy%3)*20,wy),(60+(wy%3)*20,wy)], fill=scale_col(base,0.55)+(255,))
    elif area == "farside":
        # 废墟 + 铁刺
        for x in range(0,W,40):
            h=30+(x//40%3)*14
            d.rectangle([x,120-h,x+34,120], fill=c+(255,))
            d.polygon([(x+8,120-h),(x+17,120-h-10),(x+26,120-h)], fill=scale_col(base,0.34)+(255,))
        for sx in range(6,W,18):
            d.polygon([(sx-3,128),(sx,116),(sx+3,128)], fill=scale_col(base,0.62)+(255,))
    elif area == "home":
        # 小屋 + 灯火 + 院墙
        for x in (36,150,244):
            d.rectangle([x,78,x+46,120], fill=c+(255,))
            d.polygon([(x-4,78),(x+23,58),(x+50,78)], fill=scale_col(base,0.62)+(255,))
            d.rectangle([x+18,90,x+28,104], fill=scale_col(base,0.78)+(255,))  # 暖黄窗
        d.rectangle([0,120,W,126], fill=scale_col(base,0.40)+(255,))
    return im


TARGET_GROUND_LUMA = 62.0   # 统一地面亮度（验收：不忽明忽暗）

def draw_near(area):
    base = hx(BASE[area])
    # 按地点色相归一化亮度：保留 hue/sat，只把平均亮度拉到统一目标。
    # 否则 suburb(#8a7350 亮) 与 farside(#4a4055 暗) 的地面亮度会差 30+。
    base_luma = (base[0]*299 + base[1]*587 + base[2]*114)/1000.0
    k = TARGET_GROUND_LUMA / max(1.0, base_luma)
    c = scale_col(base, k)
    im = Image.new("RGBA", (W,H), (0,0,0,0))
    d = ImageDraw.Draw(im)
    # 统一地面：y=120 到底，带轻微纵深带（统一亮度，不忽明忽暗）
    d.rectangle([0,120,W,H], fill=c+(255,))
    for y in range(120,H,10):
        d.line([(0,y),(W,y)], fill=scale_col(base,k*0.93)+(255,))
    if area == "suburb":
        # 土路 + 枯草点
        for x in range(6,W,11):
            d.line([(x,150),(x+2,144)], fill=scale_col(base,0.80)+(255,))
    elif area == "oldtown":
        # 石板路格
        for x in range(0,W,20):
            d.line([(x,120),(x,H)], fill=scale_col(base,0.58)+(255,))
        for y in range(132,H,14):
            d.line([(0,y),(W,y)], fill=scale_col(base,0.58)+(255,))
    elif area == "mountain":
        # 岩石碎点
        rng=random.Random(3)
        for i in range(60):
            x=rng.randint(0,W); y=rng.randint(124,H)
            d.rectangle([x,y,x+2,y+1], fill=scale_col(base,0.82)+(255,))
    elif area == "ferry":
        # 近处水面波纹（仍在地面高度，保持亮度统一）
        for y in range(130,H,8):
            d.line([(10+(y%4)*14,y),(80+(y%4)*14,y)], fill=scale_col(base,0.80)+(255,))
            d.line([(180+(y%3)*14,y+3),(250+(y%3)*14,y+3)], fill=scale_col(base,0.80)+(255,))
    elif area == "farside":
        # 碎石 + 暗绿杂草
        rng=random.Random(5)
        for i in range(50):
            x=rng.randint(0,W); y=rng.randint(124,H)
            d.rectangle([x,y,x+2,y+2], fill=scale_col(base,0.82)+(255,))
    elif area == "home":
        # 温暖地面 + 石板
        for x in range(0,W,26):
            d.line([(x,132),(x,H)], fill=scale_col(base,0.58)+(255,))
    return im


def main():
    os.makedirs(OUT, exist_ok=True)
    n=0
    for area in BASE:
        for layer, fn in [("far",draw_far),("mid",draw_mid),("near",draw_near)]:
            im = fn(area)
            assert im.size == (W,H), (area,layer,im.size)
            # 必须保留 RGBA：mid/near 的空白区是透明的，
            # 若转 RGB 会变不透明黑，把 far 层整片盖掉。
            im.convert("RGBA").save(os.path.join(OUT, "%s_%s.png" % (area,layer)))
            n+=1
        print("generated %-9s far/mid/near 320x180" % area)
    print("TOTAL %d PNG -> %s" % (n, OUT))

if __name__ == "__main__":
    main()
