# -*- coding: utf-8 -*-
"""生成角色动作对比图：7 角色 × 8 动作，8 倍整数放大，NEAREST"""
from PIL import Image, ImageDraw
import os

ROOT = r"D:\works\games"
CHARS = ["player","bandit","dog","thug","deserter","ambusher","bowman"]
POSES = ["idle_0","walk_0","walk_1","attack_0","attack_1","block_0","hurt_0","death_0"]
S = 8           # 放大倍数
CELL = 16*S
PAD = 8
HEAD = 18

W = PAD + len(POSES)*(CELL+PAD)
H = HEAD + len(CHARS)*(CELL+PAD)
out = Image.new("RGBA", (W,H), (24,26,32,255))
d = ImageDraw.Draw(out)
for j,pose in enumerate(POSES):
    d.text((PAD+j*(CELL+PAD), 4), pose, fill=(220,230,240,255))
for i,ch in enumerate(CHARS):
    y0 = HEAD + i*(CELL+PAD)
    d.text((2, y0+4), ch[:4], fill=(180,190,200,255))
    for j,pose in enumerate(POSES):
        im = Image.open(os.path.join(ROOT,"assets","sprites","chars",ch,pose+".png")).convert("RGBA")
        im = im.resize((CELL,CELL), Image.NEAREST)
        x0 = PAD + j*(CELL+PAD)
        # 深色格底，便于看透明区域
        d.rectangle([x0,y0,x0+CELL,y0+CELL], fill=(36,38,44,255))
        out.alpha_composite(im, (x0,y0))

path = os.path.join(ROOT, "_chars16_contact.png")
out.convert("RGB").save(path)
print("saved", path, out.size)
