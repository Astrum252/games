# 回响地牢（Echo Dungeon）

2D 像素动作 RPG。据点养成 → 出发冒险 → 六地点十八段 → 带回材料 → 剧情推进。

**核心系统**：荣誉（单轴 -100~100，低荣誉敌人更凶且加派围剿、高荣誉部分敌人可谈判；不决定结局好坏）/
职业与出身（守夜人·拾荒者·医者·铭记者，四选一，不可更改；每职业有专属外观与战斗内专属解法）/
一关多解（每场战斗开场可选：绕后潜行 / 利用机关 / 直接离开 / 正面清剿，各有代价）/
九种胜利条件（限时抵御 / 击杀计数 / 击破目标 / 定点防守 / 护送 / 到达撤离 / 生存波次 / 限时击杀 / 资源机制，失败条件各不相同）/
挑战变体（据点按 C 选：限时 / 禁格挡 / 禁技能 / 强敌 / 缺补给 / 不被发现 / 不换武器，通关后解锁）/
后果剧情（你选择"直接离开"的地点会恶化，之后路过会有 NPC 质问你当时在哪）/
时效地点（错过即变废墟，失效前路线图上标「！即将失效」）/
章节推进（每通 2 个地点推进一章，据点色调/灯光/设施随之改变）/ 四种结局（最好结局是硬条件，荣誉只作隐藏结局条件）。

## 运行

- Godot **4.7.2-stable**（Standard 版，无需 .NET）
- 用 Godot 打开本目录（含 `project.godot`），按 F5
- 主入口是 `scenes/main.tscn`（主菜单），不是直接进据点

## 操作

**主菜单**：`↑↓` 选择，`E` 确认，`Esc` 返回。开始新旅程需先选职业（二次确认防误点）。

**据点**
| 键 | 作用 |
|---|---|
| 方向键 | 移动 |
| E | 与发光建筑交互 |
| Esc | 关闭当前面板 |

- 锻造台：花材料强化角色
- 林（NPC）：交谈提升好感，好感 + 等级达标解锁角色线
- 档案室：查看已解锁剧情
- 出发营地：开始一局冒险
- 调试石：清空存档

**战斗**
| 键 | 作用 |
|---|---|
| 方向键 | 移动 |
| J / 鼠标左键 | 攻击（长按蓄力重击，破防更高） |
| K | 格挡（完美窗口内零伤 + 反伤） |
| L | 闪避（消耗体力，有无敌帧） |
| U | 技能（范围斩，可斩落敌方弹丸） |
| O | 处决（敌人破防后） |
| E | 交互（机关 / 补给 / 拾取 / 搭话 / 推进拾取段） |
| Tab / I | 背包 |
| M | 全屏路线图 |
| Esc | 暂停 / 设置（音量、操作说明、重新开局、放弃本局） |

> 据点与营地同样可以按 `Esc` 打开菜单（音量、回主菜单、退出游戏）。

胜利条件由每段遭遇决定：击杀指定数量 / 撑过时间 / 击破精英。倒下回营地，粗制与优良武器全清，只保留一把传世。

## 目录

```
scenes/         场景（main=主菜单入口，town/camp/battle/segment…）
scripts/        全部 GDScript（Autoload: GameState / SceneRouter / DataLoader / Sfx）
data/           JSON 数据（地点/遭遇/道具/武器/剧情/角色/关卡/职业）
assets/
  sprites/
    chars2/     角色帧表（32×32 像素，7+3 个角色 × 12 帧）
    world/      世界美术（6 地点各自的树/灌木/岩石/房屋/图块/草地）
    props/      战斗道具与据点功能图标
    items/      道具图标（8×8）
    weapons/    武器图标（16×16）
    ui/         HUD 图标（心形等）
  backgrounds/  六地点三层背景（960×360）
  audio/        程序化合成 BGM（据点 / 战斗 / 营地）
tools/          美术生成器（Python / GDScript）与验证脚本
_shots/         验收截图（已 gitignore）
```

## 美术资产

贴图全部是**程序化生成的像素图**，不依赖外部素材包。重新生成：

```bash
python tools/gen_hero_sprites.py      # 角色帧表 → assets/sprites/chars2/
python tools/gen_world_art.py         # 世界美术 → assets/sprites/world/
python tools/gen_battle_props.py      # 战斗道具 + 据点图标 → assets/sprites/props/
python tools/gen_weapon_icons.py      # 武器图标 → assets/sprites/weapons/
python tools/gen_bgm.py               # 三首循环 BGM → assets/audio/
python tools/gen_stories.py           # 剧情与选择分支 → data/stories.json
```

生成后需要让 Godot 重新导入：`Godot --headless --path . --import`

## 验证

```bash
Godot --headless --path . --script res://tools/verify_<name>.gd
```

覆盖：UI 打磨 / UI 结构 / 数据 / 道具 / 武器 / 尸体 / 格挡 / 破防 / 剧情 /
全流程 / 拾取 / 存档 / 打击感 / 音效 / BGM / 背景 / 敌人行为 / 帧表 / 菜单 /
选择与荣誉 / 职业时效结局 / 荣誉战斗影响 / 职业解法 / 时效路线图 /
职业视觉区分 / 章节视觉变化 / 有代价的失败 / 一关多解 / 九种胜利条件 / 挑战变体 / 后果剧情 /
相机跟随 / 漫游。

## 技术栈

Godot 4.x + GDScript；JSON 数据驱动；存档走 `save_manager.gd`
（原子写 + 自校验 + 双备份轮转 + 损坏恢复 + 版本迁移）。

## 分支

- `dev`：当前开发分支
- `main`：稳定分支（尚无提交）
