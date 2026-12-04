# -*- coding: utf-8 -*-
"""6 地点背景合成对比图（far+mid+near 叠加），4 倍放大"""
from PIL import Image, ImageDraw
import os

ROOT = r"D:\works\games"
AREAS = ["suburb","oldtown","ferry","farside","mountain","home"]
S = 4
W, H = 320*S, 180*S
HEAD = 16
out = Image.new("RGBA", (W*2, (H+HEAD)*3), (20,22,28,255))
d = ImageDraw.Draw(out)
for i,a in enumerate(AREAS):
    col, row = i%2, i//2
    x0, y0 = col*W, row*(H+HEAD)
    ims=[Image.open(os.path.join(ROOT,"assets","backgrounds","%s_%s.png"%(a,l))).convert("RGBA")
         for l in ("far","mid","near")]
    comp=ims[0]
    for im in ims[1:]: comp=Image.alpha_composite(comp,im)
    comp=comp.resize((W,H), Image.NEAREST)
    out.alpha_composite(comp,(x0,y0+HEAD))
    d.text((x0+4,y0+2), a, fill=(230,235,240,255))

p=os.path.join(ROOT,"_bg320_contact.png")
out.convert("RGB").save(p)
print("saved",p,out.size)
