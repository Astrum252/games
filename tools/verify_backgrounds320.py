# -*- coding: utf-8 -*-
"""背景校验：按游戏实际叠加方式（far+mid+near）合成后测尺寸/色相/亮度/铁律色"""
from PIL import Image
import os, colorsys

ROOT = r"D:\works\games\assets\backgrounds"
AREAS = ["suburb","oldtown","ferry","farside","mountain","home"]
LAYERS = ["far","mid","near"]
fails=0

def lum_of(rgb):
    r,g,b=rgb
    return (r*299+g*587+b*114)/1000

def composite(area):
    ims=[Image.open(os.path.join(ROOT,"%s_%s.png"%(area,l))).convert("RGBA") for l in LAYERS]
    for im in ims:
        assert im.size==(320,180), (area, im.size)
    out=ims[0].copy()
    for im in ims[1:]:
        out=Image.alpha_composite(out,im)
    return out

def region_stats(im, y0,y1):
    px=[im.getpixel((x,y)) for y in range(y0,y1) for x in range(0,320,2)]
    n=len(px)
    r=sum(p[0] for p in px)/n; g=sum(p[1] for p in px)/n; b=sum(p[2] for p in px)/n
    h,s,v=colorsys.rgb_to_hsv(r/255,g/255,b/255)
    return h*360, lum_of((r,g,b)), (r,g,b)

print("%-9s %-6s %7s %7s  %s" % ("area","region","hue","luma","avgRGB"))
results={}
for a in AREAS:
    comp=composite(a)
    sky=region_stats(comp,0,120)
    ground=region_stats(comp,120,180)
    results[a]=(sky,ground)
    print("%-9s %-6s %7.1f %7.1f  (%3.0f,%3.0f,%3.0f)"%(a,"sky",sky[0],sky[1],*sky[2]))
    print("%-9s %-6s %7.1f %7.1f  (%3.0f,%3.0f,%3.0f)"%(a,"ground",ground[0],ground[1],*ground[2]))
    # 地面亮度统一：所有地点 ground luma 应在同一区间
    if not (18 <= ground[1] <= 70):
        print("  [FAIL] ground luma out of range"); fails+=1
    # 色相区分：相邻地点色相差 > 8 度（除了 suburb/home 都是暖色，允许接近）
    # 铁律色
    ncyan=sum(1 for p in comp.getdata() if p[:3]==(102,252,241))
    nred=sum(1 for p in comp.getdata() if p[:3]==(255,74,74))
    if ncyan>50 or nred>50:
        print("  [FAIL] forbidden color cyan=%d red=%d"%(ncyan,nred)); fails+=1

# 亮度一致性：地面 luma 的最大最小值差必须 < 25（不忽明忽暗）
gl=[results[a][1][1] for a in AREAS]
sl=[results[a][0][1] for a in AREAS]
print("---- consistency ----")
print("ground luma min=%.1f max=%.1f spread=%.1f"%(min(gl),max(gl),max(gl)-min(gl)))
print("sky    luma min=%.1f max=%.1f spread=%.1f"%(min(sl),max(sl),max(sl)-min(sl)))
if max(gl)-min(gl) > 25:
    print("  [FAIL] ground brightness too uneven"); fails+=1

print("RESULT:", "PASS" if fails==0 else "%d FAIL"%fails)
