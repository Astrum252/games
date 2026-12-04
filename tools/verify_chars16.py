# -*- coding: utf-8 -*-
"""16x16 角色帧校验：尺寸/帧间差异/透明度/铁律色/动作可读性"""
from PIL import Image, ImageChops
import os

ROOT = r"D:\works\games\assets\sprites\chars"
CHARS = ["player","bandit","dog","thug","deserter","ambusher","bowman"]
POSES = ["idle_0","walk_0","walk_1","attack_0","attack_1","block_0","hurt_0","death_0"]
fails = 0

def diff_px(a, b):
    d = ImageChops.difference(a.convert("RGBA"), b.convert("RGBA"))
    n = 0
    for r,g,bl,al in d.getdata():
        if r or g or bl or al:
            n += 1
    return n

def bbox_nonempty(img):
    a = img.split()[3]
    return a.getbbox()

for ch in CHARS:
    print("=== %s ===" % ch)
    imgs = {}
    for pose in POSES:
        path = os.path.join(ROOT, ch, pose + ".png")
        if not os.path.exists(path):
            print("  [FAIL] missing", path); fails += 1; continue
        im = Image.open(path).convert("RGBA")
        if im.size != (16,16):
            print("  [FAIL] %s size %s" % (pose, im.size)); fails += 1
        npx = sum(1 for p in im.getdata() if p[3] > 0)
        if npx < 20:
            print("  [FAIL] %s too few pixels: %d" % (pose, npx)); fails += 1
        imgs[pose] = im
    # 关键帧差异：attack0 vs attack1 必须显著不同（>=12 像素）
    for a,b,need in [("idle_0","walk_0",4),("walk_0","walk_1",4),
                     ("attack_0","attack_1",12),("idle_0","attack_1",12),
                     ("idle_0","block_0",6),("idle_0","hurt_0",6),("idle_0","death_0",12)]:
        if a in imgs and b in imgs:
            d = diff_px(imgs[a], imgs[b])
            tag = "OK" if d >= need else "FAIL"
            if tag == "FAIL": fails += 1
            print("  [%s] %-8s vs %-8s diff=%d (need>=%d)" % (tag,a,b,d,need))
    # 铁律：敌人不得大量使用青 #66fcf1；玩家不得使用红 #ff4a4a
    cyan = (102,252,241)
    red = (255,74,74)
    for imname, im in imgs.items():
        ncyan = sum(1 for p in im.getdata() if p[:3]==cyan and p[3]>0)
        nred = sum(1 for p in im.getdata() if p[:3]==red and p[3]>0)
        if ch != "player" and ncyan > 2:
            print("  [FAIL] %s uses cyan %d px" % (imname,ncyan)); fails += 1
        if ch == "player" and nred > 0:
            print("  [FAIL] player %s uses red %d px" % (imname,nred)); fails += 1

print("----")
print("RESULT:", "PASS" if fails==0 else "%d FAIL" % fails)
