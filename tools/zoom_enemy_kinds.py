"""把 enemy_kinds.png 的三行放大拼成对比图（便于肉眼确认三种新敌人的视觉区分）
用法：<bundled python> tools/zoom_enemy_kinds.py
"""
import os
from PIL import Image

SRC = r"D:\works\games\_shots\enemy_kinds.png"
DST = r"D:\works\games\_shots\enemy_kinds_zoom.png"

# 视口 320x180 → 1280x720（4 倍）。enemy 摆放在 x=50/120/190, y=40/95/150（逻辑像素）
SCALE = 4
CELL = 60          # 逻辑像素，每格
ROWS = [("shield 盾兵", 40), ("bomber 自爆兵", 95), ("healer 治疗兵", 150)]
COLS = ["常态 idle", "激活 active", "破防 broken"]
XS = [50, 120, 190]

src = Image.open(SRC).convert("RGBA")
UP = 6
pad = 8

cells = []
for label, y in ROWS:
    for x in XS:
        cx, cy = x * SCALE, y * SCALE
        half = CELL * SCALE // 2
        box = (cx - half, cy - half, cx + half, cy + half)
        crop = src.crop(box).resize((CELL * UP, CELL * UP), Image.NEAREST)
        cells.append(crop)

cw = CELL * UP
ch = CELL * UP
sheet = Image.new("RGBA", (cw * 3 + pad * 4, ch * 3 + pad * 4), (24, 26, 33, 255))
for r in range(3):
    for c in range(3):
        sheet.paste(cells[r * 3 + c], (pad + c * (cw + pad), pad + r * (ch + pad)))

sheet.convert("RGB").save(DST)
print("SAVED", DST, sheet.size, "| grid rows:", [r[0] for r in ROWS], "| cols:", COLS)
