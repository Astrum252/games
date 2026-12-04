# -*- coding: utf-8 -*-
"""
16x16 手绘式像素角色生成器
=========================
与旧版 gen_character_sprites.py 的本质区别：
  旧版 = 对同一张 8x8 图做位移/倾斜/着色 -> 动作看不出来
  本版 = 每个动作每个帧都用像素级几何"真画"出来，轮廓/武器/姿态逐帧不同

每个角色 8 帧：idle / walk0 / walk1 / attack0(蓄) / attack1(挥) / block / hurt / death
角色朝向默认向右（代码里 flip_h 处理向左）。

铁律：
  - 红色系只给敌人；青色 #66fcf1 只给玩家
  - 所有颜色为不透明（alpha=255），背景透明
  - 尺寸严格 16x16，NEAREST 放大不模糊

用法：python tools/gen_chars16.py
"""
from PIL import Image
import os

ROOT = r"D:\works\games"
OUT = os.path.join(ROOT, "assets", "sprites", "chars")
SIZE = 16

# ---------------- 调色板 ----------------
# 每个角色: hair/头饰, skin, body, body_dark, accent(标识色), weapon(武器)
# 玩家: 绿发 + 青色高光（青只给玩家）
# 敌人: 各自标识色；红系 (#ff4a4a) 仅敌人可用
PAL = {
    "player":   dict(hair="#4c9a3a", skin="#e8c39a", body="#37566e", dark="#23394a",
                     accent="#66fcf1", weapon="#c9d4dc"),          # 绿发 + 青
    "bandit":   dict(hair="#5a3a24", skin="#d9a878", body="#8a5a32", dark="#5c3a20",
                     accent="#a8332a", weapon="#c8c8cc"),          # 棕 + 红头巾
    "dog":      dict(hair="#7a5230", skin="#8a5f38", body="#9a7048", dark="#5f4128",
                     accent="#ff4a4a", weapon="#d8c8a8"),          # 四足低矮
    "thug":     dict(hair="#3a3038", skin="#c99a72", body="#6a3030", dark="#3e1c1c",
                     accent="#ff4a4a", weapon="#b8a48c"),          # 体型最大 + 角/重甲
    "deserter": dict(hair="#4a4f5a", skin="#d0a884", body="#5c6672", dark="#363d46",
                     accent="#9aa7b5", weapon="#bfc8d0"),          # 铠甲 + 远程
    "ambusher": dict(hair="#5d3a7a", skin="#b99a86", body="#4a2c5e", dark="#2e1a3a",
                     accent="#b06ad4", weapon="#d0b8e0"),          # 紫 + 兜帽
    "bowman":   dict(hair="#b8a878", skin="#e8cc9a", body="#9a8f6a", dark="#6a6144",
                     accent="#e8dfa0", weapon="#c8a860"),          # 浅色 + 弓
}
CHAR_ORDER = ["player", "bandit", "dog", "thug", "deserter", "ambusher", "bowman"]


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))


def blank():
    return Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))


class Canvas:
    def __init__(self):
        self.img = blank()
        self.px = self.img.load()

    def dot(self, x, y, c):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            r, g, b = rgb(c) if isinstance(c, str) else c
            self.px[x, y] = (r, g, b, 255)

    def rect(self, x, y, w, h, c):
        for j in range(y, y+h):
            for i in range(x, x+w):
                self.dot(i, j, c)

    def line(self, x0, y0, x1, y1, c):
        # Bresenham，保证像素连续
        dx, dy = abs(x1-x0), abs(y1-y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx - dy
        while True:
            self.dot(x0, y0, c)
            if x0 == x1 and y0 == y1:
                break
            e2 = 2*err
            if e2 > -dy:
                err -= dy; x0 += sx
            if e2 < dx:
                err += dx; y0 += sy

    def poly(self, pts, c):
        # 简单扫描线填充多边形
        ys = [p[1] for p in pts]
        for y in range(int(min(ys)), int(max(ys))+1):
            xs = []
            for i in range(len(pts)):
                x0,y0 = pts[i]; x1,y1 = pts[(i+1)%len(pts)]
                if y0 == y1:
                    continue
                if min(y0,y1) <= y < max(y0,y1):
                    xs.append(x0 + (y-y0)*(x1-x0)/(y1-y0))
            xs.sort()
            for k in range(0, len(xs)-1, 2):
                for x in range(int(round(xs[k])), int(round(xs[k+1]))+1):
                    self.dot(x, y, c)

    def arc(self, cx, cy, r, a0, a1, c, thick=1):
        import math
        steps = max(8, int((a1-a0)*r*2))
        for i in range(steps+1):
            a = a0 + (a1-a0)*i/steps
            x = int(round(cx + math.cos(a)*r))
            y = int(round(cy + math.sin(a)*r))
            for t in range(thick):
                self.dot(x, y-t, c)

    def result(self):
        return self.img


# ---------------- 人形基础绘制 ----------------
# 坐标约定（默认朝右）:
#   头 y=2..6, 躯干 y=7..11, 腿 y=12..14
#   角色居中 x≈7，武器向右延伸
def humanoid(cv, p, pose, big=False):
    """画人形本体，返回是否 drew（dog 用四足专用函数）"""
    hair, skin, body, dark, accent = p["hair"], p["skin"], p["body"], p["dark"], p["accent"]
    if pose == "death":
        # 倒地：横躺，头在左
        cv.rect(3, 10, 4, 3, hair)       # 头（侧躺）
        cv.rect(4, 11, 2, 1, skin)
        cv.rect(7, 10, 6, 3, body)       # 躯干横躺
        cv.rect(7, 11, 6, 1, dark)
        cv.dot(13, 9, accent)            # 武器掉落
        cv.dot(14, 10, accent)
        return
    if pose == "hurt":
        # 后仰：整体左倾，头偏左
        cv.rect(4, 3, 4, 4, hair)
        cv.rect(5, 5, 2, 1, skin)
        cv.rect(6, 7, 4, 4, body)
        cv.rect(6, 9, 4, 1, dark)
        cv.rect(5, 12, 2, 2, dark)
        cv.rect(8, 12, 2, 2, dark)
        cv.dot(3, 4, "#ff4a4a")          # 受击红点（仅敌人；player 版会被覆盖为青）
        return
    if pose == "block":
        # 收身防御：下蹲 + 身前盾
        cv.rect(5, 4, 4, 3, hair)
        cv.rect(6, 6, 2, 1, skin)
        cv.rect(5, 7, 4, 4, body)        # 缩起来的躯干
        cv.rect(5, 11, 2, 2, dark)
        cv.rect(7, 11, 2, 2, dark)
        cv.rect(10, 6, 2, 6, accent)     # 竖盾
        cv.rect(10, 6, 2, 1, "#e8eef2")
        cv.rect(11, 7, 1, 4, dark)
        return
    if pose == "walk0" or pose == "walk1":
        # 头固定，腿交替
        cv.rect(6, 2, 4, 4, hair)
        cv.rect(7, 4, 2, 1, skin)
        cv.dot(10, 4, "#202428")         # 眼（朝右）
        cv.rect(6, 6, 4, 5, body)
        cv.rect(6, 8, 4, 1, dark)
        cv.rect(5, 7, 1, 3, p["weapon"]) # 后臂
        cv.rect(10, 7, 1, 3, skin)       # 前臂
        if pose == "walk0":
            cv.rect(6, 11, 2, 3, dark); cv.rect(5, 14, 2, 1, hair)
            cv.rect(9, 11, 2, 2, dark); cv.rect(9, 13, 2, 1, hair)
        else:
            cv.rect(6, 11, 2, 2, dark); cv.rect(6, 13, 2, 1, hair)
            cv.rect(9, 11, 2, 3, dark); cv.rect(10, 14, 2, 1, hair)
        return
    if pose == "attack0":
        # 蓄力：武器举到身后上方（明显不同轮廓）
        cv.rect(6, 2, 4, 4, hair)
        cv.rect(7, 4, 2, 1, skin)
        cv.dot(10, 4, "#202428")
        cv.rect(6, 6, 4, 5, body)
        cv.rect(6, 8, 4, 1, dark)
        cv.rect(6, 11, 2, 3, dark)
        cv.rect(9, 11, 2, 3, dark)
        cv.line(7, 7, 4, 3, p["weapon"])       # 手臂向后上
        cv.line(4, 3, 2, 1, p["weapon"])       # 武器后举
        cv.dot(2, 1, accent)
        return
    if pose == "attack1":
        # 挥击：武器向右前方伸出 + 弧形挥砍轨迹（最关键帧）
        cv.rect(6, 2, 4, 4, hair)
        cv.rect(7, 4, 2, 1, skin)
        cv.dot(10, 4, "#202428")
        cv.rect(6, 6, 4, 5, body)
        cv.rect(6, 8, 4, 1, dark)
        cv.rect(6, 11, 2, 3, dark)
        cv.rect(9, 11, 2, 3, dark)
        # 伸出的手臂 + 武器（水平指向右）
        cv.line(9, 7, 13, 7, skin)
        cv.line(13, 7, 15, 7, p["weapon"])
        cv.dot(15, 6, "#ffffff")
        # 挥砍弧线：从右上到右下，亮色轨迹
        cv.arc(10, 8, 6, -1.0, 0.9, accent, thick=1)
        cv.arc(10, 8, 5, -0.8, 0.7, "#ffffff", thick=1)
        return
    # idle（含微呼吸：由外层控制 y 偏移）
    x0 = 6
    cv.rect(x0, 2, 4, 4, hair)
    cv.rect(x0+1, 4, 2, 1, skin)
    cv.dot(x0+4, 4, "#202428")
    cv.rect(x0, 6, 4, 5, body)
    cv.rect(x0, 8, 4, 1, dark)
    cv.rect(x0-1, 7, 1, 3, p["weapon"])  # 后臂/武器
    cv.rect(x0+4, 7, 1, 3, skin)         # 前臂
    cv.rect(x0, 11, 2, 3, dark)
    cv.rect(x0+3, 11, 2, 3, dark)
    cv.dot(x0, 14, hair); cv.dot(x0+3, 14, hair)


def thug_extras(cv, pose):
    """打手：体型最大 + 头两侧角 + 肩甲"""
    if pose == "death":
        cv.dot(4, 9, "#ff4a4a"); cv.dot(5, 9, "#ff4a4a")
        return
    cv.dot(5, 1, "#ff4a4a"); cv.dot(10, 1, "#ff4a4a")     # 双角
    cv.rect(4, 6, 1, 3, "#8a6a5a"); cv.rect(11, 6, 1, 3, "#8a6a5a")  # 肩甲


def deserter_extras(cv, pose):
    """逃兵：铠甲纹理 + 背后箭袋"""
    if pose == "death":
        return
    cv.rect(6, 7, 4, 1, "#8894a0")   # 胸甲横纹
    cv.rect(6, 9, 4, 1, "#8894a0")
    cv.rect(4, 5, 1, 4, "#7a6248")   # 箭袋
    cv.dot(4, 4, "#e8dfa0"); cv.dot(4, 3, "#e8dfa0")


def ambusher_extras(cv, pose):
    """伏击者：兜帽（覆盖头部上沿，只露眼）"""
    if pose == "death":
        return
    cv.rect(5, 2, 6, 2, "#5d3a7a")
    cv.rect(5, 4, 1, 2, "#5d3a7a")
    cv.rect(11, 3, 1, 3, "#5d3a7a")
    cv.dot(10, 4, "#d0a0ff")   # 兜帽下发光眼


def bowman_extras(cv, pose):
    """弓手：持弓（左侧弧线 + 弦）"""
    if pose == "death":
        cv.line(12, 10, 15, 13, "#c8a860")
        return
    cv.arc(4, 8, 5, -1.1, 1.1, "#c8a860", thick=1)
    cv.line(8, 3, 8, 13, "#e8dfa0")   # 弓弦
    if pose == "attack1":
        cv.line(8, 8, 15, 8, "#e8dfa0")  # 射出的箭
        cv.dot(15, 8, "#ffffff")


def dog_sprite(cv, pose, p):
    """野狗：四足低矮，身体水平，头在右"""
    body, dark, hair, accent = p["body"], p["dark"], p["hair"], p["accent"]
    if pose == "death":
        cv.rect(4, 11, 8, 2, body)
        cv.rect(11, 10, 3, 2, hair)
        cv.dot(3, 12, accent)
        return
    if pose == "hurt":
        cv.rect(4, 9, 7, 3, body)
        cv.rect(11, 8, 3, 3, hair)
        cv.dot(12, 8, "#ff4a4a")
        cv.rect(5, 12, 2, 2, dark); cv.rect(9, 12, 2, 2, dark)
        return
    if pose == "block":
        cv.rect(4, 9, 7, 3, body)
        cv.rect(11, 9, 3, 3, hair)
        cv.rect(5, 12, 2, 2, dark); cv.rect(9, 12, 2, 2, dark)
        cv.rect(3, 8, 1, 5, accent)  # 低伏
        return
    if pose == "attack1":
        cv.rect(3, 8, 8, 4, body)
        cv.rect(11, 7, 4, 4, hair)
        cv.rect(14, 8, 2, 1, "#ffffff")  # 咬击的牙
        cv.line(5, 12, 4, 14, dark); cv.line(9, 12, 10, 14, dark)
        cv.arc(12, 9, 3, -0.9, 0.8, accent, thick=1)
        return
    if pose == "attack0":
        cv.rect(4, 9, 7, 3, body)
        cv.rect(11, 8, 3, 3, hair)
        cv.rect(12, 7, 1, 1, "#ffffff")
        cv.line(5, 12, 4, 14, dark); cv.line(9, 12, 10, 14, dark)
        return
    # idle / walk
    cv.rect(4, 9, 7, 3, body)
    cv.rect(11, 8, 3, 3, hair)
    cv.dot(13, 9, "#202428")
    cv.dot(14, 10, "#3a2a22")  # 鼻
    cv.rect(4, 7, 1, 2, hair)  # 耳
    cv.line(3, 9, 1, 8, hair)  # 尾
    if pose == "walk0":
        # 前躯抬起：整体前移 + 前腿伸出，明显区别于站立
        cv.rect(5, 9, 7, 3, body)
        cv.dot(12, 8, hair); cv.dot(13, 8, hair)
        cv.line(5, 12, 4, 14, dark); cv.line(10, 12, 12, 13, dark)
        cv.line(3, 9, 1, 7, hair)   # 尾巴上扬
    elif pose == "walk1":
        cv.line(5, 12, 6, 13, dark); cv.line(9, 12, 8, 14, dark)
    else:
        cv.rect(5, 12, 1, 2, dark); cv.rect(9, 12, 1, 2, dark)


# 文件名必须与现有 SpriteFrames (.tres) / 代码约定一致：动作_序号.png
POSES = ["idle", "walk0", "walk1", "attack0", "attack1", "block", "hurt", "death"]

def frame_filename(pose):
    # idle/block/hurt/death 只有 1 帧，后缀 _0；walk/attack 本身带数字，需转成 walk_0 形式
    if pose in ("walk0", "walk1"):
        return "walk_" + pose[-1]
    if pose in ("attack0", "attack1"):
        return "attack_" + pose[-1]
    return pose + "_0"


def draw_frame(char, pose):
    p = PAL[char]
    cv = Canvas()
    if char == "dog":
        dog_sprite(cv, pose, p)
    else:
        humanoid(cv, p, pose, big=(char == "thug"))
        if char == "thug":
            thug_extras(cv, pose)
        elif char == "deserter":
            deserter_extras(cv, pose)
        elif char == "ambusher":
            ambusher_extras(cv, pose)
        elif char == "bowman":
            bowman_extras(cv, pose)
        # 铁律修正：玩家受击点必须是青色（红只给敌人）
        if char == "player" and pose == "hurt":
            for y in range(SIZE):
                for x in range(SIZE):
                    r, g, b, a = cv.px[x, y]
                    if a and r > 200 and g < 120:
                        cv.px[x, y] = (102, 252, 241, 255)
    return cv.result()


def main():
    total = 0
    for char in CHAR_ORDER:
        d = os.path.join(OUT, char)
        os.makedirs(d, exist_ok=True)
        for pose in POSES:
            img = draw_frame(char, pose)
            img.save(os.path.join(d, frame_filename(pose) + ".png"))
            total += 1
        print("generated %-9s %d frames" % (char, len(POSES)))
    print("TOTAL %d PNG -> %s" % (total, OUT))


if __name__ == "__main__":
    main()
