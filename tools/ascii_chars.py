# -*- coding: utf-8 -*-
"""把 16x16 角色帧打印成 ASCII，用于无图像能力时审查轮廓/动作"""
from PIL import Image
import os, sys

ROOT = r"D:\works\games\assets\sprites\chars"

def ch_of(px):
    r,g,b,a = px
    if a < 40: return '.'
    # 亮/暗用字符区分
    lum = (r*299+g*587+b*114)//1000
    if lum > 200: return '#'
    if lum > 130: return 'O'
    if lum > 70:  return 'o'
    return '+'

def show(char, poses):
    for pose in poses:
        p = os.path.join(ROOT, char, pose+".png")
        im = Image.open(p).convert("RGBA")
        print("--- %s / %s ---" % (char,pose))
        for y in range(16):
            print(''.join(ch_of(im.getpixel((x,y))) for x in range(16)))

if __name__ == "__main__":
    char = sys.argv[1] if len(sys.argv)>1 else "player"
    poses = sys.argv[2:] if len(sys.argv)>2 else ["idle_0","attack_0","attack_1","block_0"]
    show(char, poses)
