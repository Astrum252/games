# -*- coding: utf-8 -*-
"""
gen_hero_sprites.py — 《长路/回响地牢》角色像素重绘 v2（32×32 画布，输出到 assets/sprites/chars2/）
--------------------------------------------------------------------------------
背景：原角色是 Kenney micro-roguelike 的 16×16 小图，在 320×180 视口里人物只占 8.9% 屏高，
五官与动作几乎不可辨。本脚本纯手工像素编排，重绘统一 Q 版俯视角色（32×32）：

    player    主角：绿兜帽 / 蓝短袍 / 白刃长刀
    bandit    抢匪：棕皮帽 / 砖红披风 / 匕首
    thug      打手：铁盔 / 暗红衣 / 战斧
    deserter  逃兵：旧军帽 / 灰蓝军服 / 长弓
    ambusher  伏击者：紫兜帽 / 紫披风 / 短匕
    bowman    弓手：棕毡帽 / 橄榄绿猎装 / 猎弓
    dog       野狗：四足，棕色带亮背毛与红项圈

每个角色 8 张帧：idle_0 / walk_0 / walk_1 / attack_0 / attack_1 / block_0 / hurt_0 / death_0
规格：整数像素、固定调色板、无抗锯齿；脚底对齐在画布 y=30，水平中心 x=16；
默认面向右侧（游戏里用 flip_h 镜像朝左）。青色只给主角刃光，红色只用于野狗眼睛与受击闪红。
"""
from PIL import Image
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sprites", "chars2")
os.makedirs(OUT, exist_ok=True)
SIZE = 32


def rgba(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def shade(c, k, a=255):
    return (max(0, min(255, int(c[0] * k))), max(0, min(255, int(c[1] * k))),
            max(0, min(255, int(c[2] * k))), a)


OUTLINE = rgba("#120d14")
OUTLINE_SOFT = rgba("#1d1620")


def new_canvas():
    return Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))


def px(im, x, y, c):
    if 0 <= x < SIZE and 0 <= y < SIZE:
        im.putpixel((int(x), int(y)), c)


def rect(im, x0, y0, x1, y1, c):
    for y in range(int(y0), int(y1) + 1):
        for x in range(int(x0), int(x1) + 1):
            px(im, x, y, c)


def rrect(im, x0, y0, x1, y1, c, cut=1):
    """圆角矩形：切掉 4 个角。"""
    rect(im, x0, y0, x1, y1, c)
    for i in range(cut):
        for dx, dy in ((i, i), (x1 - x0 - i, i), (i, y1 - y0 - i), (x1 - x0 - i, y1 - y0 - i)):
            px(im, x0 + dx, y0 + dy, (0, 0, 0, 0))
    # 重新补回被上面循环漏掉的像素：只在 1px cut 的简单情形下正确


def ellipse(im, cx, cy, rx, ry, c):
    for dy in range(-ry, ry + 1):
        for dx in range(-rx, rx + 1):
            if (dx * dx) / float(max(1, rx * rx)) + (dy * dy) / float(max(1, ry * ry)) <= 1.0:
                px(im, cx + dx, cy + dy, c)


def rect_outline(im, x0, y0, x1, y1, c=OUTLINE):
    for x in range(x0, x1 + 1):
        px(im, x, y0, c)
        px(im, x, y1, c)
    for y in range(y0, y1 + 1):
        px(im, x0, y, c)
        px(im, x1, y, c)


# ---------------------------------------------------------------------------
# 角色调色板：4 级明暗（hi 高光 / light 亮面 / base 主色 / dark 暗面 / deep 深暗）
# ---------------------------------------------------------------------------
ROLES = {
    "player": {
        "hat_hi": "#9af06e", "hat_light": "#6fd455", "hat": "#46a844", "hat_dark": "#2c7233",
        "skin_hi": "#ffe1bf", "skin": "#f0c193", "skin_dark": "#c48f62",
        "body_hi": "#7cb6ef", "body_light": "#5a95d8", "body": "#3d73b8", "body_dark": "#28508a",
        "leg_light": "#314f80", "leg": "#223a5f", "leg_dark": "#15233b",
        "boot": "#5e3d24", "boot_hi": "#7d5534", "belt": "#9a6a3a", "metal": "#eef3f8",
        "metal_dark": "#9fb2c4", "accent": "#66fcf1", "weapon": "sword",
        "cape": None, "hat_style": "hood", "bw": 0,
    },
    # ---- 美术第九轮：四套职业主角（设计书 §4.3.1 职业视觉区分）----
    # 设计书约束是"低成本像素层区分（换轮廓/换色/换武器造型），不做四套完全独立的角色美术"，
    # 所以这里只改四件事：剪影宽度(bw)、帽子造型、武器、主色调。
    # 目标：玩家一眼能认出"我是谁"，而不需要看数值。
    #
    # 守夜人：厚重 —— bw=2 宽肩、greathelm 全盔、sword 直剑、冷灰蓝
    "prof_nightwatch": {
        "hat_hi": "#c8d2de", "hat_light": "#9aa7b6", "hat": "#6b7887", "hat_dark": "#3e4854",
        "skin_hi": "#ffe1bf", "skin": "#f0c193", "skin_dark": "#c48f62",
        "body_hi": "#7d93ad", "body_light": "#5b7186", "body": "#3f5670", "body_dark": "#28394d",
        "leg_light": "#3a4a5c", "leg": "#27333f", "leg_dark": "#161d25",
        "boot": "#3a2c1e", "boot_hi": "#54402c", "belt": "#7a5a32", "metal": "#e8eef5",
        "metal_dark": "#9aa7b6", "accent": "#8fd0ff", "weapon": "sword",
        # 用 helm 不用 greathelm：greathelm 是给盾兵的"整张脸封死"造型，
        # 主角用会像机器人、认不出人味。helm 有护鼻条但仍露眼睛。
        "cape": "#2f3d4d", "hat_style": "helm", "bw": 2,
    },
    # 拾荒者：轻捷 —— bw=-1 瘦削、goggles 护目镜、dagger 短刃、土黄褐
    "prof_scavenger": {
        "hat_hi": "#b9a882", "hat_light": "#9a8965", "hat": "#6f6146", "hat_dark": "#453c2a",
        "skin_hi": "#f2c79c", "skin": "#d9a678", "skin_dark": "#a06c44",
        "body_hi": "#a89a6e", "body_light": "#8a7d55", "body": "#635a3c", "body_dark": "#3d3724",
        "leg_light": "#5a5240", "leg": "#3d372b", "leg_dark": "#221f18",
        "boot": "#2e2418", "boot_hi": "#463722", "belt": "#8a6a3a", "metal": "#c8cdd4",
        "metal_dark": "#7d838c", "accent": "#ffd27a", "weapon": "dagger",
        "cape": None, "hat_style": "goggles", "bw": -1,
    },
    # 医者：长袍 —— bw=-1、coif 布帽、kit 药箱、暗青绿
    "prof_medic": {
        "hat_hi": "#e6f2e8", "hat_light": "#c4d8c8", "hat": "#96ac9c", "hat_dark": "#5e6f64",
        "skin_hi": "#ffe1bf", "skin": "#f0c193", "skin_dark": "#c48f62",
        "body_hi": "#8fb8a4", "body_light": "#6d9482", "body": "#4d6f60", "body_dark": "#2f473c",
        "leg_light": "#3e544a", "leg": "#2a3a33", "leg_dark": "#18221e",
        "boot": "#3a2c1e", "boot_hi": "#54402c", "belt": "#7a5a32", "metal": "#eef3f8",
        "metal_dark": "#9fb2c4", "accent": "#7ef0b0", "weapon": "kit",
        "cape": "#d8ecd8", "hat_style": "coif", "bw": -1,
    },
    # 铭记者：兜帽 —— bw=0、hood_mask 兜帽、bow 长弓、深紫
    "prof_chronicler": {
        "hat_hi": "#b9a8d4", "hat_light": "#9484b0", "hat": "#6a5c86", "hat_dark": "#413757",
        "skin_hi": "#f2c79c", "skin": "#d9a678", "skin_dark": "#a06c44",
        "body_hi": "#7a6a9c", "body_light": "#5f5280", "body": "#443a5e", "body_dark": "#2a2439",
        "leg_light": "#453d55", "leg": "#2f2a3b", "leg_dark": "#1b1824",
        "boot": "#2e2418", "boot_hi": "#463722", "belt": "#6a4830", "metal": "#d6dae0",
        "metal_dark": "#878d96", "accent": "#e08cff", "weapon": "bow",
        "cape": "#43277a", "hat_style": "hood_mask", "bw": 0,
    },    "bandit": {
        "hat_hi": "#d3a56e", "hat_light": "#b58652", "hat": "#8d6038", "hat_dark": "#5c3b20",
        "skin_hi": "#f2c79c", "skin": "#d9a678", "skin_dark": "#a06c44",
        "body_hi": "#d27461", "body_light": "#b35647", "body": "#8d3a30", "body_dark": "#5c211b",
        "leg_light": "#6a5440", "leg": "#4a3726", "leg_dark": "#2b1e13",
        "boot": "#2e1f14", "boot_hi": "#46301c", "belt": "#7a5632", "metal": "#d6dae0",
        "metal_dark": "#878d96", "accent": "#ffb060", "weapon": "knife",
        "cape": "#6a2e26", "hat_style": "flatcap", "bw": 1,
    },
    "thug": {
        "hat_hi": "#d2d6dc", "hat_light": "#aaaeb5", "hat": "#7e828a", "hat_dark": "#4b4d54",
        "skin_hi": "#f0c49a", "skin": "#d6a074", "skin_dark": "#986d48",
        "body_hi": "#c95a5c", "body_light": "#a8434a", "body": "#7c2c35", "body_dark": "#4d191f",
        "leg_light": "#5a464c", "leg": "#3d2e33", "leg_dark": "#22181b",
        "boot": "#221714", "boot_hi": "#3a2820", "belt": "#6a4830", "metal": "#e2e6ec",
        "metal_dark": "#8f959e", "accent": "#ff7a5a", "weapon": "axe",
        "cape": None, "hat_style": "helm", "bw": 2,
    },
    "deserter": {
        "hat_hi": "#b0bccb", "hat_light": "#8a97a8", "hat": "#5f6c7e", "hat_dark": "#3c4656",
        "skin_hi": "#f2cca6", "skin": "#d6a780", "skin_dark": "#9a7450",
        "body_hi": "#9dabc2", "body_light": "#7d8ca4", "body": "#57647c", "body_dark": "#353f54",
        "leg_light": "#4f5868", "leg": "#363d4b", "leg_dark": "#1d212c",
        "boot": "#2a2118", "boot_hi": "#463828", "belt": "#7a5f3e", "metal": "#e0e6ee",
        "metal_dark": "#8a96a4", "accent": "#9fd4ff", "weapon": "musket",
        "cape": "#48536a", "hat_style": "kepi", "bw": 0,
    },
    "ambusher": {
        "hat_hi": "#c79bf2", "hat_light": "#a070dd", "hat": "#7a4cc0", "hat_dark": "#4c2a86",
        "skin_hi": "#eec6a6", "skin": "#d0a382", "skin_dark": "#946f50",
        "body_hi": "#a575e0", "body_light": "#8557c4", "body": "#5f3b98", "body_dark": "#3a2166",
        "leg_light": "#5a3a86", "leg": "#3e2862", "leg_dark": "#241440",
        "boot": "#1e1628", "boot_hi": "#332544", "belt": "#8a62b0", "metal": "#e6e0f4",
        "metal_dark": "#9a92b0", "accent": "#e08cff", "weapon": "dagger",
        "cape": "#43277a", "hat_style": "hood_mask", "bw": -1,
    },
    "bowman": {
        "hat_hi": "#dcc093", "hat_light": "#bf9f6c", "hat": "#96784c", "hat_dark": "#644c2c",
        "skin_hi": "#f2cfa8", "skin": "#d9ae84", "skin_dark": "#a07a54",
        "body_hi": "#a3b06e", "body_light": "#7f8c56", "body": "#5c6840", "body_dark": "#3a4428",
        "leg_light": "#6a583a", "leg": "#4a3b24", "leg_dark": "#2b2114",
        "boot": "#2a1f14", "boot_hi": "#44321e", "belt": "#8a6a42", "metal": "#efe9d6",
        "metal_dark": "#9a9078", "accent": "#ffd27a", "weapon": "bow",
        "cape": "#4a5534", "hat_style": "floppy", "bw": 0,
    },
    # ---- 美术第五轮：三种行为敌人各自的专属外观 ----
    # 之前盾兵借用 thug（打手）、治疗兵借用 ambusher（伏击者），
    # 外观和 AI 完全对不上：玩家看不出「这个要绕后」「这个要先杀」。
    "shield": {
        # 盾兵：钢蓝重甲 + 大盾，体型最壮（bw 2），视觉上"打不动"
        "hat_hi": "#d8e4f2", "hat_light": "#a9b8cc", "hat": "#7b8ba3", "hat_dark": "#4a566c",
        "skin_hi": "#f0c8a0", "skin": "#d4a276", "skin_dark": "#966c46",
        "body_hi": "#7f9dc4", "body_light": "#5f7da6", "body": "#41597e", "body_dark": "#26374f",
        "leg_light": "#4a5b74", "leg": "#324154", "leg_dark": "#1c2531",
        "boot": "#1e2430", "boot_hi": "#333c4c", "belt": "#8a6a42", "metal": "#dfe8f4",
        "metal_dark": "#8b99ac", "accent": "#8fd0ff", "weapon": "shield",
        "cape": None, "hat_style": "greathelm", "bw": 2,
    },
    "bomber": {
        # 自爆兵：土黄工装 + 火药桶 + 引信（不是狗——原来是四足，误导"跑得快"）
        "hat_hi": "#e0c078", "hat_light": "#c0a058", "hat": "#94783c", "hat_dark": "#5e4a20",
        "skin_hi": "#f2c9a0", "skin": "#d6a276", "skin_dark": "#9a7048",
        "body_hi": "#c8a052", "body_light": "#a88438", "body": "#7c6024", "body_dark": "#4e3c14",
        "leg_light": "#6a5a3a", "leg": "#4a3e26", "leg_dark": "#2a2214",
        "boot": "#241a10", "boot_hi": "#3c2c1a", "belt": "#8a2a1a", "metal": "#d6d2c8",
        "metal_dark": "#8a867c", "accent": "#ff8a3a", "weapon": "bomb",
        "cape": None, "hat_style": "goggles", "bw": -1,
    },
    "healer": {
        # 治疗兵：白绿长袍 + 药箱 + 十字，一眼看出是支援单位
        "hat_hi": "#f2f8f2", "hat_light": "#d6e6d8", "hat": "#b0c8b4", "hat_dark": "#7a9280",
        "skin_hi": "#f4d0ac", "skin": "#d8a87c", "skin_dark": "#9e7650",
        "body_hi": "#cfe8d4", "body_light": "#a8ceb2", "body": "#7aa88a", "body_dark": "#4c7058",
        "leg_light": "#6a8a72", "leg": "#4c6854", "leg_dark": "#2c4034",
        "boot": "#22302a", "boot_hi": "#384a40", "belt": "#c8a050", "metal": "#eef4f0",
        "metal_dark": "#96a89c", "accent": "#7ef0b0", "weapon": "kit",
        "cape": "#d8ecd8", "hat_style": "coif", "bw": -1,
    },
}


def pal(role):
    return {k: rgba(v) for k, v in ROLES[role].items() if isinstance(v, str) and v.startswith("#")}


# ---------------------------------------------------------------------------
# 人形角色绘制
# ---------------------------------------------------------------------------
def draw_humanoid(role, pose):
    r = ROLES[role]
    c = pal(role)
    im = new_canvas()
    cx, fy = 16, 30
    bw = int(r.get("bw", 0))     # 体型：每个角色肩宽/头宽不同（-1 瘦、0 标准、+1 壮、+2 魁梧）

    # ---- 姿势参数 ----
    lean = 0
    bob = 0            # 身体上下浮（负为上）
    leg_f = 0          # 迈步：正 = 右腿在后抬脚；负 = 左腿在后
    arm_raise = 0      # 武器手举起格数
    wp = "rest"
    head_dx = 0
    head_dy = 0
    hurt = False
    if pose == "idle_1":
        bob = -1
    elif pose == "idle_2":
        bob = 0
    elif pose == "walk_0":
        leg_f, bob = 1, -1
    elif pose == "walk_1":
        leg_f, bob = 0, 0
    elif pose == "walk_2":
        leg_f, bob = -1, -1
    elif pose == "walk_3":
        leg_f, bob = 0, 0
    elif pose == "attack_0":
        wp, arm_raise, lean = "windup", 3, -1
    elif pose == "attack_1":
        wp, arm_raise, lean = "swing", 0, 1
    elif pose == "block_0":
        wp, arm_raise, bob = "block", 1, 1
    elif pose == "hurt_0":
        lean, head_dx, head_dy, hurt = -1, -1, -1, True
    elif pose == "death_0":
        return draw_dead_humanoid(c, r)

    # ---- 地面投影 ----
    ellipse(im, cx, fy + 1, 8 + bw, 3, (0, 0, 0, 84))

    top = fy - 21 + bob          # 头顶基准（-16 → 画布 y=5）

    # ---- 披风（在身后，位于左后侧）----
    if r["cape"] is not None:
        cape = c["cape"]
        rect(im, cx - 8 - bw + lean, top + 12, cx - 4 + lean, top + 19, cape)
        rect(im, cx - 8 - bw + lean, top + 12, cx - 7 - bw + lean, top + 18, shade(cape, 1.25))
        rect(im, cx - 5 + lean, top + 15, cx - 4 + lean, top + 19, shade(cape, 0.75))
        px(im, cx - 5 + lean, top + 20, shade(cape, 0.8))
        px(im, cx - 8 - bw + lean, top + 19, shade(cape, 0.8))

    # ---- 腿（从胯部 top+16 到脚底 fy）----
    leg_top = top + 16
    lx0, lx1 = cx - 5 - bw, cx - 1 - bw        # 左腿
    rx0, rx1 = cx + 1 + bw, cx + 5 + bw        # 右腿
    l_gap, r_gap = 0, 0
    if leg_f > 0:
        l_gap, r_gap = -1, 0
    elif leg_f < 0:
        l_gap, r_gap = 0, -1
    for (x0, x1, gap, is_left) in ((lx0, lx1, l_gap, True), (rx0, rx1, r_gap, False)):
        ly0 = leg_top + gap
        ly1 = fy - 1 + gap
        # 裤腿主体
        rect(im, x0, ly0, x1, ly1, c["leg"])
        import_light = c["leg_light"]
        rect(im, x0, ly0, x0 + 1, ly1 - 1, import_light)
        rect(im, x1 - 1, ly0 + 1, x1, ly1, c["leg_dark"])
        # 靴子（底部 2 行，略宽 1px 向两侧）
        rect(im, x0 - (1 if (is_left or leg_f != 0) else 0), ly1 - 1, x1 + 1, ly1, c["boot"])
        rect(im, x0 - (1 if (is_left or leg_f != 0) else 0), ly1 - 1, x0, ly1 - 1, c["boot_hi"])
    # 胯部间隙暗线
    rect(im, cx, leg_top, cx, fy - 2, c["leg_dark"])
    # 裤腰
    rect(im, cx - 5, leg_top - 1, cx + 5, leg_top, c["leg_dark"])

    # ---- 躯干（短袍 + 腰带）----
    bx0, bx1 = cx - 6 - bw + lean, cx + 6 + bw + lean
    by0, by1 = top + 7, leg_top - 1
    # 躯干外轮廓：圆角
    rect(im, bx0 + 1, by0, bx1 - 1, by0, c["body"])
    rect(im, bx0, by0 + 1, bx1, by0 + 1, c["body"])
    rect(im, bx0, by0 + 1, bx1, by1, c["body"])
    # 受光（左上）
    rect(im, bx0 + 1, by0, bx1 - 2, by0 + 1, c["body_light"])
    rect(im, bx0 + 1, by0 + 1, bx0 + 2, by1 - 2, c["body_light"])
    px(im, bx0 + 1, by0, c["body_hi"])
    px(im, bx0 + 2, by0, c["body_hi"])
    # 暗部（右侧）
    rect(im, bx1 - 1, by0 + 2, bx1, by1, c["body_dark"])
    # 衣褶
    rect(im, cx + lean, by0 + 4, cx + lean, by1 - 2, c["body_dark"])
    # 腰带
    rect(im, bx0, by1 - 2, bx1, by1 - 1, c["belt"])
    rect(im, bx0, by1 - 2, bx1, by1 - 2, c["metal_dark"] if role == "thug" else c["belt"])
    px(im, cx + lean, by1 - 2, c["metal"])       # 带扣
    px(im, cx + lean, by1 - 1, c["metal_dark"])
    # 袍角（下摆略宽）
    rect(im, bx0 - 1, by1 + 1, bx1 + 1, by1 + 1, c["body_dark"])
    rect(im, bx0 - 1, by1 + 1, bx0, by1 + 1, c["body"])
    # 领口
    rect(im, cx - 3 + lean, by0, cx + 3 + lean, by0, c["body_dark"])
    rect(im, cx - 2 + lean, by0 + 1, cx + 2 + lean, by0 + 1, c["body_light"])
    if role == "thug":
        # 铁胸甲片
        rect(im, cx - 3 + lean, by0 + 2, cx + 3 + lean, by0 + 4, c["metal_dark"])
        rect(im, cx - 2 + lean, by0 + 2, cx + 2 + lean, by0 + 3, c["metal"])
    if role in ("deserter", "bowman"):
        # 斜挎带
        for i in range(5):
            px(im, bx0 + 2 + i + lean, by0 + 1 + i, c["belt"])
            px(im, bx0 + 2 + i + lean, by0 + 2 + i, c["belt"])

    # ---- 手臂 ----
    # 左臂（空手侧）
    la_x0, la_x1 = bx0 - 3, bx0 - 1
    la_y0 = by0 + 2
    rect(im, la_x0, la_y0, la_x1, la_y0 + 5, c["body"])
    rect(im, la_x0, la_y0, la_x0, la_y0 + 5, c["body_light"])
    rect(im, la_x1, la_y0 + 2, la_x1, la_y0 + 5, c["body_dark"])
    rect(im, la_x0, la_y0 + 6, la_x1, la_y0 + 7, c["skin"])       # 手
    px(im, la_x0, la_y0 + 7, c["skin_dark"])
    # 右臂（武器手）
    ra_x0 = bx1 + 1
    ra_y0 = by0 + 2 - arm_raise
    r_arm_len = 6
    rect(im, ra_x0, ra_y0, ra_x0 + 2, ra_y0 + r_arm_len, c["body"])
    rect(im, ra_x0 + 2, ra_y0 + 1, ra_x0 + 2, ra_y0 + r_arm_len, c["body_dark"])
    rect(im, ra_x0, ra_y0, ra_x0, ra_y0 + r_arm_len, c["body_light"])
    # 护腕
    rect(im, ra_x0, ra_y0 + r_arm_len - 1, ra_x0 + 2, ra_y0 + r_arm_len, c["boot"])
    # 手
    hy = ra_y0 + r_arm_len + 1
    hx = ra_x0 + 1
    rect(im, hx - 1, hy, hx + 1, hy + 1, c["skin"])
    px(im, hx - 1, hy + 1, c["skin_dark"])

    # ---- 头（大 chibi 头：脸 + 帽/兜帽）----
    hxc = cx + lean + head_dx
    hyc = top + 4 + head_dy     # 头部中心
    # 脸：圆角矩形 x [hxc-5, hxc+5], y [hyc-4, hyc+4]
    hw = max(3, 5 + bw)          # 头半宽
    fx0, fx1, fy0, fy1 = hxc - hw, hxc + hw, hyc - 3, hyc + 4
    rect(im, fx0 + 1, fy0, fx1 - 1, fy1, c["skin"])
    rect(im, fx0, fy0 + 1, fx1, fy1 - 1, c["skin"])
    # 面部明暗：左上受光
    rect(im, fx0 + 1, fy0, fx0 + 3, fy0 + 2, c["skin_hi"])
    rect(im, fx0, fy0 + 1, fx0 + 1, fy1 - 2, c["skin_hi"])
    # 右侧阴影
    rect(im, fx1 - 1, fy0 + 2, fx1, fy1 - 1, c["skin_dark"])
    # 耳朵
    px(im, fx0 - 1, hyc + 1, c["skin_dark"])
    px(im, fx1 + 1, hyc + 1, c["skin_dark"])
    # 眼睛（2px 高，间距）
    eye_y = hyc + 0
    rect(im, hxc - 3, eye_y, hxc - 2, eye_y + 1, OUTLINE)
    rect(im, hxc + 2, eye_y, hxc + 3, eye_y + 1, OUTLINE)
    # 眼神光
    px(im, hxc - 3, eye_y, rgba("#ffffff"))
    px(im, hxc + 2, eye_y, rgba("#ffffff"))
    # 腮红（浅色 warmer）
    px(im, hxc - 4, eye_y + 2, c["skin_dark"])
    px(im, hxc + 4, eye_y + 2, c["skin_dark"])
    # 嘴
    px(im, hxc, hyc + 3, c["skin_dark"])
    # 头轮廓暗边（下巴）
    rect(im, fx0 + 2, fy1 + 1, fx1 - 2, fy1 + 1, c["skin_dark"])

    # ---- 帽子 / 兜帽 ----
    # 宽度：按角色体型 bw 适配帽宽（hxc±hw 为脸宽）
    top_y = hyc - 4
    rid = ROLES[role]
    if r["hat_style"] in ("hood", "floppy"):
        # 兜帽/软帽：覆盖头顶与两侧，中间露脸
        if r["hat_style"] == "hood":
            # 主角兜帽：尖顶向后（左上）翘起
            rect(im, hxc - 6, top_y - 4, hxc + 4, top_y - 3, c["hat"])
            rect(im, hxc - 7, top_y - 3, hxc + 5, top_y - 2, c["hat"])
            px(im, hxc - 8, top_y - 2, c["hat_dark"])
            px(im, hxc - 9, top_y - 1, c["hat_dark"])
        else:
            rect(im, hxc - 6, top_y - 3, hxc + 5, top_y - 1, c["hat"])
        rect(im, hxc - 7, top_y - 1, hxc + 6, top_y, c["hat"])
        rect(im, hxc - 7, top_y, hxc - 5, hyc + 3, c["hat"])       # 左侧垂下
        rect(im, hxc + 5, top_y, hxc + 7, hyc + 3, c["hat"])       # 右侧垂下
        # 高光
        rect(im, hxc - 4, top_y - 3, hxc + 1, top_y - 3, c["hat_hi"])
        rect(im, hxc - 5, top_y - 2, hxc + 2, top_y - 2, c["hat_light"])
        rect(im, hxc - 7, top_y, hxc - 6, hyc, c["hat_light"])
        # 阴影
        rect(im, hxc + 3, top_y - 2, hxc + 5, top_y - 1, c["hat_dark"])
        rect(im, hxc + 5, top_y + 1, hxc + 7, hyc + 2, c["hat_dark"])
        rect(im, hxc - 4, top_y - 1, hxc + 4, top_y - 1, c["hat_dark"])   # 帽檐投影
        rect(im, hxc - 6, hyc + 3, hxc - 5, hyc + 4, c["hat_dark"])
        rect(im, hxc + 4, hyc + 3, hxc + 6, hyc + 4, c["hat_dark"])
        if r["hat_style"] == "floppy":
            # 软帽帽檐（向右伸出）
            rect(im, hxc + 4, top_y, hxc + 9, top_y, c["hat_dark"])
            rect(im, hxc + 5, top_y + 1, hxc + 8, top_y + 1, c["hat"])
    elif r["hat_style"] == "flatcap":
        # 扁皮帽 + 向前（右）帽檐
        rect(im, hxc - 6 - bw, top_y - 2, hxc + 5, top_y, c["hat"])
        rect(im, hxc - 5 - bw, top_y - 3, hxc + 3, top_y - 3, c["hat"])
        rect(im, hxc - 4 - bw, top_y - 3, hxc + 1, top_y - 3, c["hat_hi"])
        rect(im, hxc - 6 - bw, top_y - 1, hxc - 4 - bw, top_y, c["hat_light"])
        rect(im, hxc + 5, top_y, hxc + 7, top_y + 1, c["hat_dark"])     # 帽檐
        rect(im, hxc + 4, top_y + 1, hxc + 7, top_y + 1, c["hat_dark"])
        rect(im, hxc - 1, top_y - 4, hxc + 1, top_y - 4, c["hat_light"])
        # 围巾/面巾（抢匪辨识）
        rect(im, hxc - 5, hyc + 4, hxc + 5, hyc + 5, c["body_dark"])
        rect(im, hxc - 5, hyc + 4, hxc + 2, hyc + 4, c["body"])
    elif r["hat_style"] == "helm":
        # 铁盔：圆顶 + 护鼻 + 护颊 + 铆钉
        hw2 = hw
        rect(im, hxc - hw2, top_y - 4, hxc + hw2, top_y - 4, c["hat"])
        rect(im, hxc - hw2 - 1, top_y - 3, hxc + hw2, top_y + 1, c["hat"])
        rect(im, hxc - hw2 - 1, top_y + 2, hxc + hw2 + 1, top_y + 4, c["hat_dark"])
        # 顶脊（高光）
        rect(im, hxc - 2, top_y - 4, hxc + 2, top_y - 4, c["hat_hi"])
        rect(im, hxc - 4, top_y - 3, hxc - 1, top_y - 3, c["hat_light"])
        rect(im, hxc + 3, top_y - 3, hxc + 5, top_y - 3, c["hat_light"])
        # 右侧阴影
        rect(im, hxc + hw2 - 1, top_y - 2, hxc + hw2, top_y + 3, c["hat_dark"])
        # 护鼻条（脸中央）
        rect(im, hxc, top_y + 1, hxc, hyc + 1, c["hat_light"])
        px(im, hxc, top_y + 1, c["hat_hi"])
        # 两侧护颊下垂
        rect(im, hxc - hw2 - 1, top_y - 1, hxc - hw2 - 1, hyc + 1, c["hat"])
        rect(im, hxc + hw2 + 1, top_y - 1, hxc + hw2 + 1, hyc + 1, c["hat_dark"])
        # 铆钉
        px(im, hxc - 4, top_y, c["hat_light"]); px(im, hxc + 4, top_y, c["hat_dark"])
        # 角饰（双角小凸起，让打手更凶）
        px(im, hxc - hw2 - 1, top_y - 4, c["hat_light"])
        px(im, hxc + hw2, top_y - 4, c["hat_dark"])
    elif r["hat_style"] == "kepi":
        # 旧军帽：平顶 + 帽带 + 帽徽 + 前帽檐
        rect(im, hxc - 5, top_y - 4, hxc + 5, top_y - 2, c["hat"])
        rect(im, hxc - 5, top_y - 4, hxc + 4, top_y - 4, c["hat_light"])
        rect(im, hxc - 5, top_y - 1, hxc + 5, top_y - 1, c["hat_dark"])   # 帽带
        rect(im, hxc - 4, top_y, hxc + 5, top_y, c["hat"])                 # 帽身
        rect(im, hxc - 2, top_y - 2, hxc + 2, top_y - 1, c["metal"])       # 帽徽
        px(im, hxc, top_y - 2, c["accent"])
        rect(im, hxc + 3, top_y + 1, hxc + 7, top_y + 1, c["metal_dark"])  # 帽檐
        rect(im, hxc + 4, top_y + 2, hxc + 6, top_y + 2, c["hat_dark"])
        # 帽徽羽饰（左下小羽）
        px(im, hxc - 5, top_y - 3, c["accent"])
        px(im, hxc - 6, top_y - 2, c["accent"])
    elif r["hat_style"] == "hood_mask":
        # 紫兜帽 + 面罩
        rect(im, hxc - 4, top_y - 4, hxc + 4, top_y - 3, c["hat"])
        px(im, hxc - 6, top_y - 3, c["hat"]); px(im, hxc - 7, top_y - 2, c["hat_dark"])
        rect(im, hxc - 6, top_y - 2, hxc + 5, top_y, c["hat"])
        rect(im, hxc - 6, top_y, hxc - 5, hyc + 4, c["hat"])
        rect(im, hxc + 5, top_y, hxc + 6, hyc + 4, c["hat"])
        rect(im, hxc - 4, top_y - 4, hxc + 1, top_y - 4, c["hat_hi"])
        rect(im, hxc - 5, top_y - 3, hxc + 2, top_y - 3, c["hat_light"])
        rect(im, hxc + 3, top_y - 2, hxc + 5, top_y - 1, c["hat_dark"])
        rect(im, hxc - 4, top_y - 1, hxc + 4, top_y - 1, c["hat_dark"])
        # 面罩：遮住下半脸
        rect(im, hxc - hw, hyc + 2, hxc + hw, hyc + 3, c["hat"])
        rect(im, hxc - hw + 1, hyc + 2, hxc + 1, hyc + 2, c["hat_light"])
        rect(im, hxc + 2, hyc + 3, hxc + hw, hyc + 3, c["hat_dark"])
        # 肩上的紫色披肩
        rect(im, bx0 - 1, by0 - 1, bx1 + 1, by0, c["hat_dark"])
        rect(im, bx0 - 1, by0 - 1, bx0 + 4, by0 - 1, c["hat"])
    elif r["hat_style"] == "greathelm":
        # 盾兵：全覆式大盔（只剩一道观察缝），视觉上"铁桶一块"
        rect(im, hxc - hw - 1, top_y - 5, hxc + hw + 1, hyc + 2, c["hat"])
        rect(im, hxc - hw - 1, top_y - 5, hxc + hw + 1, top_y - 4, c["hat_hi"])
        rect(im, hxc - hw - 1, top_y - 3, hxc + hw, top_y - 3, c["hat_light"])
        # 观察缝（一条深色横缝 + 两点眼白）
        rect(im, hxc - hw, hyc - 1, hxc + hw, hyc, c["hat_dark"])
        px(im, hxc - 3, hyc - 1, c["accent"]); px(im, hxc + 3, hyc - 1, c["accent"])
        # 中脊
        rect(im, hxc, top_y - 5, hxc, hyc + 1, c["hat_light"])
        # 通气孔
        px(im, hxc - 4, top_y - 1, c["hat_dark"]); px(im, hxc + 4, top_y - 1, c["hat_dark"])
        # 颈部护甲
        rect(im, hxc - hw - 1, hyc + 2, hxc + hw + 1, hyc + 3, c["hat_dark"])
    elif r["hat_style"] == "goggles":
        # 自爆兵：旧布帽 + 护目镜（两只铜圈镜片）+ 引信
        rect(im, hxc - 5, top_y - 3, hxc + 5, top_y - 1, c["hat"])
        rect(im, hxc - 5, top_y - 3, hxc + 4, top_y - 3, c["hat_light"])
        rect(im, hxc - 5, top_y, hxc + 5, top_y, c["hat_dark"])
        # 护目镜：两只铜圈 + 深色镜片 + 中间连接带
        for gx in (hxc - 3, hxc + 3):
            rect(im, gx - 2, hyc - 2, gx + 1, hyc, c["belt"])
            px(im, gx - 1, hyc - 1, (30, 34, 40, 255))
            px(im, gx, hyc - 1, (60, 70, 84, 255))
            px(im, gx - 1, hyc - 2, c["accent"])
        rect(im, hxc - 1, hyc - 2, hxc + 1, hyc - 2, c["belt"])
        # 头顶引信（向右上翘，末端火星）
        px(im, hxc + 4, top_y - 4, c["metal_dark"])
        px(im, hxc + 5, top_y - 5, c["metal_dark"])
        px(im, hxc + 6, top_y - 6, c["accent"])
        px(im, hxc + 6, top_y - 7, (255, 226, 150, 255))
    elif r["hat_style"] == "coif":
        # 治疗兵：白色头巾 + 药草束（不是头盔，突出"非战斗人员"）
        rect(im, hxc - 6, top_y - 4, hxc + 6, top_y + 1, c["hat_light"])
        rect(im, hxc - 6, top_y - 4, hxc + 5, top_y - 4, c["hat_hi"])
        rect(im, hxc - 6, top_y, hxc + 6, top_y + 1, c["hat"])
        # 头巾垂尾（右后侧）
        rect(im, hxc + 5, top_y + 1, hxc + 6, hyc + 2, c["hat"])
        px(im, hxc + 6, hyc + 3, c["hat_dark"])
        # 额头白十字标（辨识支援单位）
        rect(im, hxc - 1, top_y - 3, hxc, top_y - 2, c["metal"])
        rect(im, hxc - 2, top_y - 3, hxc + 1, top_y - 3, c["metal"])
        # 侧边药草束
        px(im, hxc - 7, top_y - 2, c["body_hi"]); px(im, hxc - 7, top_y - 1, c["body"])
        px(im, hxc - 6, top_y - 3, c["body_light"])
    # 小背饰：弓手背上的箭筒 / 逃兵的弹带
    if role == "bowman":
        rect(im, bx0 - 3, by0 - 4, bx0 - 1, by0 + 3, c["wood"] if "wood" in c else c["boot"])
        for ti, cy in enumerate((by0 - 5, by0 - 6)):
            px(im, bx0 - 3, cy, c["accent"]); px(im, bx0 - 2, cy, c["metal"])
        rect(im, bx0 - 3, by0 - 1, bx0 - 1, by0, c["belt"])
    if role == "deserter":
        # 斜挎弹带（从左肩到右腰）
        for i in range(9):
            px(im, bx0 + 1 + i, by0 + i, c["metal_dark"])
            px(im, bx0 + 1 + i, by0 + 1 + i, c["metal"])
    if role == "healer":
        # 治疗兵：左腰挂药箱（白底绿十字），背后浅色长袍下摆
        kx, ky = bx0 - 1, by0 + 3
        rect(im, kx, ky, kx + 4, ky + 3, c["metal"])
        rect_outline(im, kx, ky, kx + 4, ky + 3, OUTLINE)
        rect(im, kx + 2, ky + 1, kx + 2, ky + 2, c["body"])     # 十字竖
        rect(im, kx + 1, ky + 1, kx + 3, ky + 1, c["body"])     # 十字横
        rect(im, kx, ky, kx + 4, ky, c["metal_dark"])
        # 长袍下摆（浅色，垂到小腿）
        rect(im, bx0 + 2, by0 + 4, bx1, by0 + 6, c["cape"])
        px(im, bx0 + 3, by0 + 7, shade(c["cape"], 0.8))
        px(im, bx1 - 1, by0 + 7, shade(c["cape"], 0.8))

    # ---- 武器 ----
    wpn = r["weapon"]
    draw_weapon(im, wpn, c, hx, hy, wp, role)

    # ---- 受击闪红 ----
    if hurt:
        base = im.copy()
        for y in range(SIZE):
            for x in range(SIZE):
                p = base.getpixel((x, y))
                if p[3] > 0 and p != OUTLINE:
                    im.putpixel((x, y), (min(255, int(p[0] * 1.15 + 45)), int(p[1] * 0.62), int(p[2] * 0.6), p[3]))
    return im


def draw_weapon(im, wpn, c, hx, hy, wp, role):
    """以右手 (hx, hy) 为握持点绘制武器。"""
    M = c["metal"]; MD = c["metal_dark"]; A = c["accent"]; G = c["belt"]
    if wpn == "sword":
        if wp == "rest":
            # 竖举：刀身向上
            rect(im, hx, hy - 13, hx + 1, hy - 3, M)
            rect(im, hx + 1, hy - 13, hx + 1, hy - 3, MD)
            px(im, hx, hy - 14, M); px(im, hx + 1, hy - 14, A)
            rect(im, hx - 2, hy - 2, hx + 3, hy - 1, G)       # 护手
            rect(im, hx, hy, hx + 1, hy + 2, c["boot"])       # 刀柄
        elif wp == "windup":
            # 后举过头：斜向左上
            for i in range(11):
                px(im, hx - i, hy - 2 - i, M)
                px(im, hx - i, hy - 1 - i, MD)
            px(im, hx - 11, hy - 13, A)
            rect(im, hx - 2, hy - 3, hx + 1, hy - 2, G)
            rect(im, hx, hy, hx + 1, hy + 1, c["boot"])
        elif wp == "swing":
            # 向前下劈：刀身向右下延伸
            for i in range(12):
                px(im, hx + 1 + i, hy - 2 + i * 0.7, M)
                px(im, hx + 1 + i, hy - 1 + i * 0.7, MD)
            px(im, hx + 12, hy + 6, A)
            # 挥砍弧光（青色属于主角）
            for i in range(10):
                px(im, hx - 1 + i, hy - 9 + int(i * 0.2), A)
                px(im, hx - 3 + i, hy - 11 + int(i * 0.15), A)
                px(im, hx - 4 + i, hy - 7 + int(i * 0.2), A)
            rect(im, hx - 2, hy - 1, hx + 2, hy, G)
        elif wp == "block":
            # 横举格挡：刀身竖直挡在身前
            rect(im, hx + 1, hy - 13, hx + 3, hy - 2, M)
            rect(im, hx + 3, hy - 13, hx + 3, hy - 2, MD)
            px(im, hx + 1, hy - 14, A); px(im, hx + 2, hy - 14, A)
            rect(im, hx - 1, hy - 1, hx + 4, hy, G)
            rect(im, hx + 1, hy + 1, hx + 2, hy + 2, c["boot"])
    elif wpn in ("knife", "dagger"):
        length = 8 if wpn == "knife" else 6
        if wp == "rest":
            rect(im, hx, hy - length, hx + 1, hy - 1, M)
            rect(im, hx + 1, hy - length, hx + 1, hy - 1, MD)
            px(im, hx, hy - length - 1, M)
            rect(im, hx - 1, hy, hx + 2, hy, G)
        elif wp == "windup":
            rect(im, hx + 1, hy - length - 3, hx + 2, hy - 2, M)
            rect(im, hx + 2, hy - length - 3, hx + 2, hy - 2, MD)
            px(im, hx + 1, hy - length - 4, A)
            rect(im, hx - 1, hy - 1, hx + 3, hy, G)
        elif wp == "swing":
            rect(im, hx + 2, hy - 1, hx + 2 + length, hy, M)
            rect(im, hx + 2, hy, hx + 2 + length, hy, MD)
            px(im, hx + 3 + length, hy - 1, A)
            px(im, hx + 4 + length, hy - 2, A); px(im, hx + 4 + length, hy + 1, A)
            rect(im, hx - 1, hy - 1, hx + 1, hy, G)
        elif wp == "block":
            rect(im, hx + 1, hy - length - 1, hx + 3, hy - 1, M)
            px(im, hx + 2, hy - length - 2, A)
            rect(im, hx, hy, hx + 3, hy, G)
    elif wpn == "axe":
        if wp == "swing":
            # 斧柄斜向右下 + 斧刃
            for i in range(12):
                px(im, hx + 1 + i * 0.8, hy - 3 + i * 0.5, G)
            rect(im, hx + 9, hy - 4, hx + 14, hy + 2, M)
            rect(im, hx + 13, hy - 5, hx + 15, hy + 3, MD)
            rect(im, hx + 12, hy - 4, hx + 15, hy - 3, M)
            px(im, hx + 16, hy - 1, A); px(im, hx + 16, hy + 1, A)
            for i in range(8):
                px(im, hx - 2 + i, hy - 12 + i, A)
                px(im, hx + i, hy - 14 + i * 0.9, A)
        elif wp == "block":
            rect(im, hx + 2, hy - 13, hx + 3, hy - 1, G)
            rect(im, hx + 2, hy - 15, hx + 7, hy - 10, M)
            rect(im, hx + 6, hy - 15, hx + 8, hy - 10, MD)
            px(im, hx + 8, hy - 13, MD); px(im, hx + 8, hy - 12, MD)
        elif wp == "windup":
            rect(im, hx + 1, hy - 17, hx + 2, hy - 1, G)
            rect(im, hx + 1, hy - 19, hx + 7, hy - 15, M)
            rect(im, hx + 6, hy - 19, hx + 8, hy - 14, MD)
        else:
            # 竖持：柄在手中，斧头在上
            rect(im, hx, hy - 15, hx + 1, hy + 1, G)
            rect(im, hx - 1, hy - 18, hx + 5, hy - 14, M)
            rect(im, hx + 4, hy - 18, hx + 6, hy - 13, MD)
            px(im, hx + 5, hy - 19, MD); px(im, hx + 6, hy - 17, MD)
            px(im, hx - 1, hy - 17, M)
    elif wpn == "musket":
        # 逃兵：旧式火铳（细长枪管 + 木托 + 刺刀）
        if wp == "rest":
            # 竖持：枪托在右手，枪管向上
            rect(im, hx, hy - 16, hx + 1, hy - 2, MD)
            rect(im, hx + 1, hy - 16, hx + 1, hy - 2, OUTLINE_SOFT)
            px(im, hx, hy - 17, M)
            rect(im, hx + 1, hy - 18, hx + 1, hy - 16, M)   # 刺刀
            px(im, hx + 1, hy - 19, M)
            rect(im, hx - 1, hy - 1, hx + 2, hy + 2, c["boot_hi"])
            rect(im, hx - 1, hy - 3, hx + 2, hy - 2, c["belt"])
            px(im, hx - 1, hy - 1, c["metal"])
        elif wp == "windup":
            # 举枪朝上准备射击：枪口指向右上
            for i in range(14):
                px(im, hx + i * 0.6, hy - 1 - i * 0.9, MD)
                px(im, hx + i * 0.6, hy - 2 - i * 0.9, M)
            px(im, hx + 9, hy - 14, A)
            px(im, hx + 8, hy - 15, A)
            rect(im, hx - 1, hy - 1, hx + 1, hy + 1, G)
        elif wp == "swing":
            # 平端开火：枪管水平向右 + 枪口焰（暖黄闪光）
            rect(im, hx - 3, hy - 1, hx + 10, hy, G)
            rect(im, hx + 2, hy - 2, hx + 12, hy - 1, MD)
            px(im, hx + 13, hy - 1, M)
            # 枪口焰（像素十字星）
            fx = hx + 15; fy2 = hy - 2
            for d in range(-3, 4):
                px(im, fx + d, fy2, (255, 224, 130, 230))
                px(im, fx, fy2 + d, (255, 224, 130, 230))
            for d in (-2, 2):
                px(im, fx + d, fy2 + d, (255, 170, 80, 200))
                px(im, fx + d, fy2 - d, (255, 170, 80, 200))
            px(im, fx, fy2, (255, 250, 220, 255))
            # 轻烟
            px(im, fx + 5, fy2 - 2, rgba("#cfcfcf", 130))
            px(im, fx + 6, fy2 - 4, rgba("#cfcfcf", 100))
        elif wp == "block":
            # 竖枪格挡
            rect(im, hx + 2, hy - 19, hx + 3, hy - 1, MD)
            px(im, hx + 2, hy - 20, M)
            rect(im, hx, hy - 1, hx + 4, hy + 1, G)
            rect(im, hx + 1, hy - 3, hx + 4, hy - 2, c["belt"])
    elif wpn == "bow":
        # 弓：像素弧线，弦为淡色
        pts = [(hx + 1, hy - 10), (hx + 2, hy - 9), (hx + 3, hy - 7), (hx + 4, hy - 4),
               (hx + 5, hy), (hx + 4, hy + 4), (hx + 3, hy + 7), (hx + 2, hy + 9), (hx + 1, hy + 10)]
        if wp == "block":
            pts = [(x + 2, y) for (x, y) in pts]
        for (x, y) in pts:
            px(im, x, y, G)
            px(im, x - 1, y, c["boot"])
        # 握把
        rect(im, hx + 2, hy - 1, hx + 4, hy + 1, c["boot_hi"])
        # 弓弦
        for y in range(hy - 9, hy + 10):
            px(im, hx - 1, y, rgba("#e8e2d0", 150))
        if wp == "swing":
            # 搭箭：横向箭头
            rect(im, hx - 1, hy, hx + 15, hy, M)
            px(im, hx + 16, hy, A); px(im, hx + 15, hy - 1, A); px(im, hx + 15, hy + 1, A)
            px(im, hx - 2, hy - 1, MD); px(im, hx - 2, hy + 1, MD)
        elif wp == "windup":
            rect(im, hx - 1, hy - 1, hx + 10, hy - 1, MD)
            px(im, hx + 11, hy - 1, A)
    elif wpn == "shield":
        # 盾兵：左手（画面右侧）举一面大塔盾，盖住半个身子
        sx = hx + 2
        top_sh = hy - 12
        bot_sh = hy + 6
        if wp == "block":
            sx = hx + 4          # 格挡时盾牌前推
        # 盾面（上窄下尖的塔盾轮廓）
        rect(im, sx, top_sh, sx + 6, bot_sh - 2, M)
        rect(im, sx, top_sh, sx + 6, top_sh, c["metal_dark"])
        rect(im, sx, top_sh, sx, bot_sh - 2, c["metal_dark"])
        px(im, sx + 3, bot_sh - 1, M); px(im, sx + 4, bot_sh - 1, MD)
        px(im, sx + 1, bot_sh, MD); px(im, sx + 2, bot_sh, MD)
        px(im, sx + 5, bot_sh, MD)
        rect_outline(im, sx, top_sh, sx + 6, bot_sh - 2, OUTLINE)
        # 盾徽（蓝色十字 + 中央铆钉）
        rect(im, sx + 3, top_sh + 2, sx + 3, bot_sh - 4, c["body_light"])
        rect(im, sx + 1, top_sh + 4, sx + 5, top_sh + 4, c["body_light"])
        px(im, sx + 3, top_sh + 4, A)
        # 内衬暗边
        px(im, sx + 6, top_sh + 1, c["metal_dark"])
        px(im, sx + 6, bot_sh - 3, c["metal_dark"])
    elif wpn == "bomb":
        # 自爆兵：右手举着火药罐（圆桶 + 引信 + 火星）
        bx, by = hx + 1, hy - 5
        if wp == "windup":
            bx, by = hx + 1, hy - 8       # 引信阶段高举
        rect(im, bx, by, bx + 4, by + 5, c["metal_dark"])
        rect(im, bx, by, bx + 4, by, c["metal"])
        rect(im, bx, by, bx, by + 5, c["metal"])
        rect_outline(im, bx, by, bx + 4, by + 5, OUTLINE)
        # 桶箍
        rect(im, bx, by + 2, bx + 4, by + 2, c["body_dark"])
        px(im, bx + 2, by + 3, c["accent"])
        # 引信
        px(im, bx + 2, by - 1, c["body_dark"])
        px(im, bx + 3, by - 2, c["body_dark"])
        if wp in ("windup", "swing"):
            px(im, bx + 4, by - 3, c["accent"])
            px(im, bx + 4, by - 4, rgba("#fff0b0"))
    elif wpn == "kit":
        # 治疗兵：手提药箱（白箱 + 绿十字），不做挥砍动作
        kx, ky = hx + 1, hy - 3
        if wp == "windup":
            kx, ky = hx + 1, hy - 7       # 施法时抬起
        rect(im, kx, ky, kx + 5, ky + 4, c["metal"])
        rect(im, kx, ky, kx + 5, ky, c["metal_dark"])
        rect_outline(im, kx, ky, kx + 5, ky + 4, OUTLINE)
        # 提手
        px(im, kx + 1, ky - 1, c["belt"]); px(im, kx + 2, ky - 1, c["belt"])
        px(im, kx + 3, ky - 1, c["belt"])
        # 绿十字
        rect(im, kx + 2, ky + 1, kx + 3, ky + 3, c["body"])
        rect(im, kx + 1, ky + 2, kx + 4, ky + 2, c["body"])
        if wp in ("windup", "swing"):
            # 治疗光点
            px(im, kx + 6, ky, A); px(im, kx + 7, ky + 1, A); px(im, kx + 6, ky + 2, A)


def draw_dead_humanoid(c, r):
    im = new_canvas()
    y = 27
    # 影子
    ellipse(im, 16, y + 3, 12, 3, (0, 0, 0, 84))
    # 横躺：头在左，脚在右
    rect(im, 4, y - 3, 27, y + 2, c["body_dark"])
    rect(im, 5, y - 2, 20, y, c["body"])
    rect(im, 5, y - 2, 17, y - 1, c["body_light"])
    # 腿
    rect(im, 20, y - 2, 27, y, c["leg"])
    rect(im, 20, y - 2, 26, y - 2, c["leg_light"])
    rect(im, 26, y - 2, 28, y + 1, c["boot"])
    # 头
    rect(im, 3, y - 4, 9, y + 1, c["skin"])
    rect(im, 4, y - 4, 7, y - 3, c["skin_hi"])
    rect(im, 8, y - 2, 9, y + 1, c["skin_dark"])
    px(im, 6, y - 1, OUTLINE); px(im, 5, y - 1, OUTLINE)   # 闭眼横线
    # 帽
    rect(im, 2, y - 7, 9, y - 5, c["hat"])
    rect(im, 3, y - 7, 8, y - 7, c["hat_hi"])
    # 掉落的武器
    rect(im, 12, y + 5, 20, y + 5, c["metal"])
    rect(im, 12, y + 6, 18, y + 6, c["metal_dark"])
    rect(im, 19, y + 4, 21, y + 6, c["belt"])
    return im


# ---------------------------------------------------------------------------
# 野狗：四足侧面，朝右（32×32，脚底 y=30）
# ---------------------------------------------------------------------------
def draw_dog(pose):
    im = new_canvas()
    b_hi, b_light, b, b_dark, dark = rgba("#e0b07a"), rgba("#c48a54"), rgba("#9a663c"), rgba("#6c4324"), rgba("#3a2412")
    fy = 30
    ellipse(im, 15, fy + 2, 11, 2, (0, 0, 0, 84))
    if pose == "death_0":
        y = 27
        ellipse(im, 15, y + 3, 12, 3, (0, 0, 0, 84))
        rect(im, 3, y - 2, 28, y + 2, b_dark)
        rect(im, 4, y - 2, 20, y, b)
        rect(im, 4, y - 2, 16, y - 1, b_light)
        rect(im, 22, y - 3, 29, y + 1, b_dark)
        px(im, 26, y - 2, rgba("#e85a4a"))
        rect(im, 12, y + 5, 22, y + 5, rgba("#c0392b"))
        return im

    step_r = {"idle_0": 0, "idle_1": 0, "idle_2": 0, "walk_0": 2, "walk_1": 0, "walk_2": -2, "walk_3": 0, "attack_0": 3, "attack_1": -3, "block_0": 0, "hurt_0": -1}[pose]
    bob = {"idle_0": 0, "idle_1": -1, "idle_2": 0, "walk_0": -1, "walk_1": 0, "walk_2": -1, "walk_3": 0, "attack_0": -1, "attack_1": 0, "block_0": 0, "hurt_0": 0}[pose]
    head_dx, head_dy, jaw = 0, 0, 0
    if pose == "attack_0":
        head_dy, jaw = -1, 2
    elif pose == "attack_1":
        head_dx, head_dy, jaw = 1, 1, 3
    elif pose == "block_0":
        head_dy, jaw = -2, 1
    elif pose == "hurt_0":
        head_dx, head_dy = -1, -1

    by = fy - 13 + bob          # 身体顶部基准
    # 尾巴（翘起）
    tx, ty = 4, by + 1 + (-2 if pose in ("attack_0", "walk_0", "walk_2") else 0)
    for i, (x, y) in enumerate([(tx + 2, ty + 2), (tx + 1, ty + 1), (tx, ty), (tx - 1, ty - 1), (tx - 1, ty - 2), (tx, ty - 3)]):
        rect(im, x, y, x + 1, y + 1, b if i < 3 else b_light)
    # 身体（圆润：上下两段）
    rect(im, 6, by + 2, 22, by + 8, b_dark)
    rect(im, 7, by + 1, 21, by + 8, b)
    rect(im, 8, by, 20, by + 1, b)
    # 背毛受光
    rect(im, 9, by + 1, 19, by + 2, b_light)
    rect(im, 10, by, 17, by, b_hi)
    rect(im, 8, by + 4, 15, by + 7, b_dark)     # 腹部暗
    # 四条腿
    for (lx, off, far) in ((9, step_r, True), (12, -step_r, False), (17, -step_r, False), (20, step_r, True)):
        col = b_dark if far else b
        rect(im, lx + off, by + 7, lx + off + 2, fy - 1, col)
        rect(im, lx + off, by + 7, lx + off, fy - 2, b_light if not far else b_dark)
        rect(im, lx + off - 1, fy - 1, lx + off + 3, fy, dark if far else b_dark)
    # 脖子（连头）
    hx = 22 + head_dx
    hy = by - 3 + head_dy
    rect(im, 20, by + 1, hx + 2, by + 5, b)
    rect(im, 20, by + 1, hx, by + 2, b_light)
    # 项圈
    rect(im, hx - 2, by + 3, hx + 2, by + 4, rgba("#c0392b"))
    rect(im, hx - 2, by + 3, hx + 1, by + 3, rgba("#e85a4a"))
    px(im, hx, by + 5, rgba("#e8c84a"))
    # 头
    rect(im, hx, hy, hx + 7, hy + 6, b_dark)
    rect(im, hx + 1, hy, hx + 7, hy + 5, b)
    rect(im, hx + 1, hy, hx + 5, hy + 1, b_hi)
    rect(im, hx + 1, hy + 1, hx + 3, hy + 2, b_light)
    # 耳朵
    rect(im, hx + 1, hy - 2, hx + 2, hy - 1, b_dark)
    px(im, hx + 1, hy - 2, b_light)
    rect(im, hx + 4, hy - 2, hx + 5, hy - 1, b_dark)
    # 吻部（向右突出）
    rect(im, hx + 7, hy + 3, hx + 11, hy + 5, b)
    rect(im, hx + 7, hy + 3, hx + 11, hy + 3, b_light)
    rect(im, hx + 7, hy + 5, hx + 11, hy + 5, b_dark)
    px(im, hx + 11, hy + 3, dark)
    px(im, hx + 11, hy + 4, dark)
    # 嘴 / 牙
    if jaw > 0:
        rect(im, hx + 7, hy + 6, hx + 11, hy + 5 + jaw, b_dark)
        px(im, hx + 9, hy + 6, rgba("#ffffff"))
        px(im, hx + 11, hy + 6, rgba("#f5f0e0"))
        rect(im, hx + 11, hy + 6 + jaw, hx + 12, hy + 6 + jaw, dark)
    # 眼睛
    eye = rgba("#ff8a3c") if pose in ("attack_0", "attack_1") else rgba("#20140a")
    rect(im, hx + 4, hy + 2, hx + 5, hy + 3, OUTLINE)
    px(im, hx + 4, hy + 2, eye)
    # 眉毛（怒）
    px(im, hx + 5, hy + 1, dark)
    if pose == "hurt_0":
        base = im.copy()
        for y in range(SIZE):
            for x in range(SIZE):
                p = base.getpixel((x, y))
                if p[3] > 0 and p != OUTLINE:
                    im.putpixel((x, y), (min(255, int(p[0] * 1.15 + 45)), int(p[1] * 0.62), int(p[2] * 0.6), p[3]))
    return im


def write_frames(poses):
    anims = {
        "idle": (["idle_0", "idle_1", "idle_2"], 5.0, 1),
        "walk": (["walk_0", "walk_1", "walk_2", "walk_3"], 11.0, 1),
        "attack": (["attack_0", "attack_1"], 14.0, 0),
        "block": (["block_0"], 8.0, 0),
        "hurt": (["hurt_0"], 10.0, 0),
        "death": (["death_0"], 6.0, 0),
    }
    roles = list(ROLES.keys()) + ["dog"]
    for role in roles:
        ids = {}
        lines = ['[gd_resource type="SpriteFrames" format=3]', '']
        idx = 1
        for pose in poses:
            rid = "%d_%s" % (idx, pose); ids[pose] = rid; idx += 1
            lines.append('[ext_resource type="Texture2D" path="res://assets/sprites/chars2/%s/%s.png" id="%s"]' % (role, pose, rid))
        lines += ['', '[resource]', 'animations = [{']
        first = True
        for name in ("idle", "walk", "attack", "block", "hurt", "death"):
            frames, speed, loop = anims[name]
            if not first: lines.append('}, {')
            first = False
            lines.append('"frames": [')
            fl = []
            for pose in frames:
                fl.append('{\n"duration": 1.0,\n"texture": ExtResource("%s")\n}' % ids[pose])
            lines.append(', '.join(fl))
            lines.append('],')
            lines.append('"loop": %d,' % loop)
            lines.append('"name": &"%s",' % name)
            lines.append('"speed": %.1f' % speed)
        lines.append('}]')
        out = os.path.join(OUT, role, role + "_frames.tres")
        open(out, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")


if __name__ == "__main__":
    POSES = ["idle_0", "idle_1", "idle_2", "walk_0", "walk_1", "walk_2", "walk_3", "attack_0", "attack_1", "block_0", "hurt_0", "death_0"]
    for role in ROLES:
        d = os.path.join(OUT, role)
        os.makedirs(d, exist_ok=True)
        for pose in POSES:
            draw_humanoid(role, pose).save(os.path.join(d, pose + ".png"))
    d = os.path.join(OUT, "dog")
    os.makedirs(d, exist_ok=True)
    for pose in POSES:
        draw_dog(pose).save(os.path.join(d, pose + ".png"))
    write_frames(POSES)
    total = sum(len(files) for _, _, files in os.walk(OUT))
    print("generated", total, "sprites in", OUT)
