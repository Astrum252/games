# -*- coding: utf-8 -*-
"""把背景合成图降采样成 ASCII 便于无图像能力时检查构图"""
from PIL import Image
import os, sys

ROOT = r"D:\works\games\assets\backgrounds"

def ch_of(px):
    r,g,b=px
    lum=(r*299+g*587+b*114)/1000
    if lum<12: return ' '
    if lum<24: return '.'
    if lum<38: return ':'
    if lum<52: return '*'
    if lum<68: return 'O'
    return '#'

def show(area):
    ims=[Image.open(os.path.join(ROOT,"%s_%s.png"%(area,l))).convert("RGBA")
         for l in ("far","mid","near")]
    comp=ims[0]
    for im in ims[1:]: comp=Image.alpha_composite(comp,im)
    # 降采样到 80x30
    small=comp.convert("RGB").resize((80,30), Image.BILINEAR)
    print("--- background: %s ---"%area)
    for y in range(30):
        print(''.join(ch_of(small.getpixel((x,y))) for x in range(80)))

if __name__=="__main__":
    for a in sys.argv[1:] or ["suburb","oldtown","ferry"]:
        show(a)
