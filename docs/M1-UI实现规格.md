# M1 UI 实现规格（给代码）

> 建立：2026-12-03
> 版本：v1.1（**坐标已换算为工程实际的 1280×720**）
> 目的：代码能直接照着做的 UI 规格
> 依赖：`M1最小规格.md`、`UI规划.md`
> 原则：**节点树、锚点、尺寸、信号，全部写死**

---

## 零、重要：坐标系说明

> **本文档所有坐标单位是「像素」，基于工程实际的 1280×720 视口。**
>
> 设计稿原始按 320×180 画，已 **×4** 换算。**代码直接抄数字，不用再算。**
>
> | | 设计稿 | 本文档（直接用） |
> |---|---|---|
> | 视口 | 320×180 | **1280×720** |
> | 字号 | 8/10/11/16 | **32/40/44/64** |
> | 间距 | 2 | **8** |
>
> 如果将来改用 320×180 内部分辨率 + stretch，把本文档所有数字 ÷4 即可。

---

## 一、UI 分层总览

```
CanvasLayer (layer=10)   ← UI 层，永远在场景之上
├── FadeLayer            ← 全屏淡入淡出（最上）
├── OverlayLayer         ← 结算/背包等全屏界面
│   ├── DeathPanel
│   └── BagPanel
├── HUDLayer             ← 常驻 HUD
│   ├── HealthBar
│   ├── StaminaBar
│   ├── SkillIcon
│   └── ObjectiveLabel
└── PromptLayer          ← 交互提示（最下）
    └── InteractPrompt
```

**规则**：
- 所有 UI 放 **1 个 CanvasLayer**（layer=10），避免多层混乱
- 层级顺序靠**节点顺序**控制（后面的在上面）
- **不用 anchors_preset**，全部用 `offset_left/top/right/bottom` 精确控制

---

## 二、HUD 规格

### 2.1 节点树

```
HUDLayer (Control, 全屏)
├── HealthBar (HBoxContainer)
│   ├── Cell0..Cell5 (ColorRect × 6)
├── StaminaBar (Control)
│   ├── Bg (ColorRect)
│   └── Fill (ColorRect)
├── SkillIcon (Control)
│   ├── Circle (ColorRect / 自绘)
│   └── CooldownLabel (Label)
└── ObjectiveLabel (Label)
```

### 2.2 精确尺寸（1280×720，直接抄）

| 元素 | offset_left | offset_top | offset_right | offset_bottom |
|---|---|---|---|---|
| HealthBar | **32** | **32** | **320** | **80** |
| StaminaBar Bg | **32** | **96** | **432** | **120** |
| StaminaBar Fill | **32** | **96** | 32+w | **120** |
| SkillIcon | **32** | **136** | **136** | **240** |
| ObjectiveLabel | **800** | **32** | **1248** | **80** |

**每格 Cell**：
- 宽 **40**，高 **48**，间距 **8**
- 6 格总宽 = 40×6 + 8×5 = **280**（落在 HealthBar 的 288 宽度内）

### 2.3 颜色

| 元素 | 颜色 |
|---|---|
| HP 满格 | `#e0e6ed`（浅灰白） |
| HP 空格 | `#2a2f3a`（深灰） |
| 体力条 | `#66fcf1`（青） |
| 体力条底 | `#1f2833` |
| 技能冷却 | `#3a3f4a`（灰） |
| 目标文字 | `#66fcf1` |

### 2.4 字号（1280×720）

| 用途 | 字号 |
|---|---|
| HUD 数值 | **44** |
| 目标文字 | **40** |
| 交互提示 | **40** |
| 小字 | **32** |

### 2.4 行为

| 事件 | 表现 |
|---|---|
| 失去 1 HP | 对应格子淡出（0.15s） |
| 恢复 HP | 格子淡入 |
| 体力消耗 | Fill 宽度变化（立即） |
| 体力耗尽 | Fill 变红 `#ff5a5f` |
| 技能 CD 中 | 圆形遮罩旋转 / 或简单显示剩余秒数 |
| 受到伤害 | 整个 HUD 轻微震动（2px，0.1s） |

### 2.5 代码接口

```gdscript
# hud.gd
func update_hp(current: int, max_hp: int) -> void
func update_stamina(current: float, max_stamina: float) -> void
func update_skill_cooldown(remaining: float, total: float) -> void
func set_objective(text: String) -> void
func flash_damage() -> void   # 受伤闪红
```

---

## 三、死亡结算面板

### 3.1 节点树

```
OverlayLayer
└── DeathPanel (Control, 全屏, visible=false)
    ├── Dim (ColorRect, 全屏, 黑 60%)
    ├── VBox (VBoxContainer, 居中)
    │   ├── TitleLabel ("你倒下了")
    │   ├── Spacer
    │   ├── AreaLabel ("走到了  旧城")
    │   ├── KillLabel ("杀死    37 人")
    │   ├── WeaponLabel ("拾得   2 把武器")
    │   ├── Divider (HSeparator)
    │   └── HintLabel ("[E] 重新上路")
```

### 3.2 精确尺寸（1280×720，直接抄）

| 元素 | 位置/尺寸 |
|---|---|
| VBox | 居中，宽 **800**，高 **480** |
| VBox 位置 | offset_left=**240**，offset_top=**120**，offset_right=**1040**，offset_bottom=**600** |
| TitleLabel | 字号 **64**，居中 |
| 其余 Label | 字号 **44** |
| HintLabel | 字号 **40**，颜色暗 |
| Label 行距 | **16** |

### 3.3 动画时序

| 时间 | 动作 |
|---|---|
| 0.0s | Dim 淡入（0.4s） |
| 0.3s | TitleLabel 淡入 |
| 0.6s | AreaLabel 淡入 |
| 0.8s | KillLabel 淡入 |
| 1.0s | WeaponLabel 淡入 |
| 1.3s | HintLabel 淡入 |
| 之后 | 等待按 E |

### 3.4 代码接口

```gdscript
# death_panel.gd
func show_result(area_name: String, kills: int, weapons_found: int) -> void
signal restart_requested
```

**注意**：**不显示分数、评级、离传世还差多少。**

---

## 四、背包面板

### 4.1 节点树

```
OverlayLayer
└── BagPanel (Control, 全屏, visible=false)
    ├── Dim (ColorRect, 黑 70%)
    ├── MainBox (HBoxContainer, 居中)
    │   ├── Grid (GridContainer, columns=4)
    │   │   └── Slot0..Slot11 (Panel + Label)
    │   └── SideBox (VBoxContainer)
    │       ├── TitleLabel ("材料 47")
    │       ├── WeaponLabel ("武器")
    │       ├── Weapon0 (Label)
    │       └── Weapon1 (Label)
    └── DetailLabel (Label, 底部)
```

### 4.2 精确尺寸（1280×720，直接抄）

| 元素 | 尺寸 |
|---|---|
| Grid | 4 列 × 3 行，每格 **96×96**，间距 **8** |
| Grid 总尺寸 | **408 × 304**（96×4 + 8×3 = 408；96×3 + 8×2 = 304） |
| Slot | **96×96**，深色底 + 边框（边框 **4**） |
| SideBox | 宽 **360** |
| MainBox | 居中，总宽 **784**（408 + 16 间距 + 360） |
| DetailLabel | 底部居中，字号 **40** |
| SideBox 内 Label | 字号 **44** |

**MainBox 位置**：offset_left=**248**，offset_top=**208**

**Slot 内文字**：字号 **44**，居中
**Slot 右下数量**：字号 **32**

### 4.3 格子状态

| 状态 | 表现 |
|---|---|
| 空 | 深色底 `#1a1d24` |
| 有物品 | 深色底 + 中央文字（如"药"）+ 右下数量 |
| 选中 | 边框高亮 `#66fcf1` |
| 武器占格 | 跨 2 格（用 HBoxContainer 内嵌） |

### 4.4 操作

| 按键 | 动作 |
|---|---|
| Tab / I | 开关 |
| 方向键 | 移动选中格 |
| E | 使用/装备选中物品 |
| Esc | 关闭 |

### 4.5 代码接口

```gdscript
# bag_panel.gd
func open_bag(items: Array, weapons: Array, materials: int) -> void
func close_bag() -> void
signal item_used(index: int)
signal weapon_switched(index: int)
```

---

## 五、交互提示

### 5.1 节点树

```
PromptLayer
└── InteractPrompt (Label, 底部居中, visible=false)
```

### 5.2 规格（1280×720，直接抄）

| 项 | 值 |
|---|---|
| 位置 | 屏幕底部中央，**y=640** |
| 水平居中 | offset_left=**440**，offset_right=**840** |
| 字号 | **40** |
| 文字 | "[E] 查看" / "[E] 拾取" / "[E] 说话" |
| 出现 | 靠近可交互物时淡入（0.15s） |
| 消失 | 离开时淡出 |

### 5.3 代码接口

```gdscript
func show_prompt(text: String) -> void
func hide_prompt() -> void
```

---

## 六、UI 与游戏的通信方式

### 6.1 用信号，不用直接调用

```gdscript
# 在 player.gd
signal hp_changed(current: int, max_hp: int)
signal stamina_changed(current: float, max_stamina: float)

# 在 hud.gd 的 _ready()
func _ready():
    var player = get_tree().get_first_node_in_group("player")
    if player:
        player.hp_changed.connect(update_hp)
        player.stamina_changed.connect(update_stamina)
```

### 6.2 或者用组 + 事件总线

```gdscript
# UI 通过组查找
var hud = get_tree().get_first_node_in_group("hud")
if hud:
    hud.call("update_hp", hp, max_hp)
```

> **M1 建议用第一种（信号）**，更清晰。

---

## 七、字号规范（1280×720，直接抄）

| 用途 | 字号 | 说明 |
|---|---|---|
| 大标题 | **64** | 死亡结算标题 |
| 正文 | **44** | 数值、道具名、武器名 |
| 小字 | **40** | 交互提示、细节 |
| 极小 | **32** | 仅用于不重要的信息（如格内数量） |

**换算关系**：本文档 = 设计稿 × 4。设计稿 16/11/10/8 → 实际 64/44/40/32。

**中文最低 40px**（低于此在 1280×720 下会糊）。

### 字体来源

```gdscript
# 统一用 FontUtil（已实现）
const FontUtil := preload("res://scripts/font_util.gd")
var font = FontUtil.get_font()
```

**禁止**直接用 `ThemeDB.fallback_font`（无中文字形）。

### 字体大小设置方式

```gdscript
# 推荐：用 theme_override_font_sizes
label.add_theme_font_size_override("font_size", 44)

# 或用 FontUtil 返回的 Font 创建 FontVariation 指定 size
var fv := FontVariation.new()
fv.base_font = FontUtil.get_font()
fv.variation_embolden = 0.0
```

---

## 八、M1 实现顺序（给代码的优先级）

| 顺序 | 内容 | 理由 |
|---|---|---|
| 1 | HUD（血/体力/技能） | 战斗必需 |
| 2 | 交互提示 | 探索必需 |
| 3 | 死亡结算 | 循环必需 |
| 4 | 背包 | 可以先做最简（只显示） |

---

## 九、已知的坑（前人踩过）

| 坑 | 避免方法 |
|---|---|
| 中文字体缺失 | 必须走 FontUtil |
| ColorRect 用 anchors 在 Node2D 下不可靠 | UI 全部放 CanvasLayer |
| tscn 的 sub_resource 必须在用之前 | 写在文件上方 |
| PowerShell 正则改 tscn 破坏中文 | 用编辑器或直写 |
| 场景文件末尾缺换行 | 会报伪解析错误 |

---

## 十、一句话

> **HUD 只有三样东西：血、体力、技能。**
> **其余全部靠"死的时候看一眼"。**
