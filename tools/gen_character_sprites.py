## 从 Kenney tileset 裁角色砖 → 生成带动画帧的精灵
## 角色砖本身是静态 8×8。用程序化生成"位移/倾斜/着色"变体，
## 得到可辨识的动作帧（行走、攻击、受击、死亡），不再是一堆同款色块。
##
## 用法：python tools/gen_character_sprites.py
from PIL import Image, ImageDraw
import os

ROOT = r"D:\works\games"
TILESET = os.path.join(ROOT, "assets", "sprites", "tileset_colored.png")
OUT = os.path.join(ROOT, "assets", "sprites", "chars")
TILE = 8
SEP = 1
SHEET_STRIDE = TILE + SEP

# 角色分配（列, 行）——选型依据：颜色互相区分 + 剪影不同
# 红色留给敌人，玩家用绿发
MANIFEST = {
    "player":   (7, 0),    # 绿发：玩家
    "bandit":   (4, 0),    # 棕：普通强盗
    "dog":      (5, 1),    # 四足：野狗（冲刺型）
    "thug":     (9, 0),    # 带角：打手（体型大）
    "deserter": (6, 0),    # 铠甲：逃兵（远程）
    "ambusher": (15, 0),   # 紫：伏击者
    "bowman":   (14, 0),   # 浅色：弓手（远程）
}

# 动画定义：名字 → (帧名列表, 循环?, 速度)
ANIMS = {
    "idle":   (["idle_0"], 1, 6.0),
    "walk":   (["walk_0", "walk_1"], 1, 8.0),
    "attack": (["attack_0", "attack_1"], 0, 14.0),
    "block":  (["block_0"], 0, 8.0),
    "hurt":   (["hurt_0"], 0, 10.0),
    "death":  (["death_0"], 0, 6.0),
}


def cut(src, tx, ty):
    x0, y0 = tx * SHEET_STRIDE, ty * SHEET_STRIDE
    return src.crop((x0, y0, x0 + TILE, y0 + TILE)).convert("RGBA")


def shift(img, dx, dy):
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (dx, dy))
    return out


def squash(img, keep_top=5):
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    top = img.crop((0, 0, TILE, keep_top))
    out.paste(top, (0, TILE - keep_top))
    return out


def tint(img, rgb, amount=0.30):
    """混合比例必须低，否则整块糊成一个色块，轮廓全丢。"""
    src = img.convert("RGBA")
    ov = Image.new("RGBA", src.size, rgb + (255,))
    mask = src.split()[3].point(lambda a: int(a * amount))
    out = src.copy()
    out.paste(ov, (0, 0), mask)
    return out


def stretch(img, y_off=-1):
    """攻击帧：右上角补一条"手臂"，做出抬手轮廓差异。"""
    out = img.copy()
    px = img.load()
    arm = None
    for y in range(3):
        for x in range(TILE):
            r, g, b, a = px[x, y]
            if a > 128:
                arm = (r, g, b)
                break
        if arm:
            break
    if arm:
        d = ImageDraw.Draw(out)
        d.point((TILE - 1, 0), fill=arm + (255,))
        d.point((TILE - 1, 1), fill=arm + (255,))
    return shift(out, 0, y_off)


def make_frames(base):
    return {
        "idle_0": base,
        "walk_0": shift(base, 0, 0),
        "walk_1": shift(base, 0, -1),
        "attack_0": stretch(base, -1),
        "attack_1": shift(base, 1, 0),
        "block_0": tint(shift(base, 0, 1), (120, 170, 255), 0.22),
        "hurt_0": tint(base, (255, 90, 90), 0.30),
        "death_0": squash(base, 4),
    }


def write_frames_resource(name, outdir):
    """生成 SpriteFrames .tres，让 Godot 直接能 load。"""
    lines = ['[gd_resource type="SpriteFrames" format=3]', '']

    # 收集所有用到的帧文件（按 ANIMS 出现顺序去重）
    used = []
    for anim, (fr, _loop, _spd) in ANIMS.items():
        for f in fr:
            if f not in used:
                used.append(f)

    for i, f in enumerate(used):
        lines.append(
            f'[ext_resource type="Texture2D" '
            f'path="res://assets/sprites/chars/{name}/{f}.png" id="{i+1}_{f}"]'
        )
    lines.append('')
    lines.append('[resource]')

    anim_blocks = []
    for anim, (fr, loop, spd) in ANIMS.items():
        frame_lines = []
        for f in fr:
            idx = used.index(f) + 1
            frame_lines.append(
                '{\n"duration": 1.0,\n'
                f'"texture": ExtResource("{idx}_{f}")\n}}'
            )
        anim_blocks.append(
            '{\n"frames": [' + ", ".join(frame_lines) + '],\n'
            f'"loop": {loop},\n"name": &"{anim}",\n"speed": {spd}\n}}'
        )

    lines.append('animations = [' + ", ".join(anim_blocks) + ']')
    lines.append('')
    res_path = os.path.join(outdir, f"{name}_frames.tres")
    with open(res_path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))


def main():
    src = Image.open(TILESET).convert("RGBA")
    for name, (tx, ty) in MANIFEST.items():
        base = cut(src, tx, ty)
        frames = make_frames(base)
        outdir = os.path.join(OUT, name)
        os.makedirs(outdir, exist_ok=True)
        for key, img in frames.items():
            img.save(os.path.join(outdir, f"{key}.png"))
        write_frames_resource(name, outdir)
        print(f"{name:10s} <- ({tx:2d},{ty})  {len(frames)} png + frames.tres")

    print("\n完成。接下来必须跑 --headless --import 刷新导入缓存。")


if __name__ == "__main__":
    main()
