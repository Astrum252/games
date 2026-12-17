# `tools/` 验证与截图脚本使用说明

本目录脚本大多是 Godot `--script` 工具态（脚本顶部「用法」为准）。本文把用法、前置条件和副作用按用途归类，避免误用。

## 通用约定

- Godot 路径统一写作 `$GODOT`，实际为 `C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe`。在 PowerShell 中先设：
  ```powershell
  $GODOT = 'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe'
  $GAME  = 'D:\works\games'
  ```
  下文命令用 `& $GODOT --headless --path $GAME --script res://tools/xxx.gd`。需要窗口渲染的（截图/带 `_flow` 实机流转）去掉 `--headless`。
- **`--script` 工具态默认 `no_persist=true`**：绝大多数脚本只在内存改数据，不写真实存档 `user://save_main*.json`、不写快照目录，结束后还原。少数脚本用独立槽位（`vtest` / `vtest_snap_*`）或隔离目录做读写，也明确不碰玩家 `main`；唯一例外是下面「真实恢复路径」两个脚本，它们必须显式关掉 `no_persist` 且会短暂改写真实存档/快照。
- **`--fixed-fps 60`**：仅脚本「用法」里写明要加的才加；`--script` 下无 vsync、帧率极高，时序敏感的时序/物理验证靠它稳定。其余脚本不要随意加。
- **`-- --allow-live-restore`**：只有 `verify_snapshot_restore_live.gd` / `verify_snapshot_restore_quit.gd` 需要，且必须经外层 `run_live_restore_checks.ps1` 先备份真实存档，禁止单独裸跑。
- 写文件副作用总览：绝大多数脚本不写盘；`verify_settings.gd` 会临时写 `user://settings.cfg` 并还原；`verify_save.gd` / `verify_save_recovery.gd` 用 `vtest` 槽位、`verify_snapshots.gd` / `verify_snapshot_delete.gd` 用隔离快照目录，均不碰真实 `main`；只有「真实恢复路径」两个脚本会短暂改写真实存档与快照（外层备份后还原）。生成器 `gen_*.gd` 会把图片写进 `assets/`。

---

## 1. 核心回归

| 文件 | 用途 | 准确命令行（PowerShell） | 前置条件 / 副作用 |
|---|---|---|---|
| `verify_data.gd` | 校验 areas / encounters / items 引用完整、模板 slots 合法、glyph 唯一 | `& $GODOT --headless --path $GAME --script res://tools/verify_data.gd` | headless；纯只读 |
| `verify_items.gd` | 实际调用 `use_item`，确认道具效果真的生效 | `& $GODOT --headless --path $GAME --script res://tools/verify_items.gd` | headless；内存验证 |
| `verify_run.gd` | 多 seed 扫全流程，确认 6 地点都能生成遭遇 | `& $GODOT --headless --path $GAME --script res://tools/verify_run.gd` | headless；纯数据 |
| `verify_weapons.gd` | 校验 8 把武器的字段、数值范围、品质/词条结构 | `& $GODOT --headless --path $GAME --script res://tools/verify_weapons.gd` | headless |
| `verify_sfx.gd` | 8 个程序化音效的时长/峰值/淡入淡出/池复用 | `& $GODOT --headless --path $GAME --script res://tools/verify_sfx.gd` | headless；无音频设备也能生成采样 |
| `verify_audio_wiring.gd` | 战斗/拾取/破防的音效接线 + 特殊敌人产出 | `& $GODOT --headless --path $GAME --script res://tools/verify_audio_wiring.gd` | headless |
| `verify_ambient.gd` | 三场景环境音挂载、静音、资源时长、释放不泄漏 | `& $GODOT --headless --path $GAME --script res://tools/verify_ambient.gd` | headless |
| `verify_bag_icons.gd` | 20 道具 + 8 武器图标资源与格子绑定 | `& $GODOT --headless --path $GAME --script res://tools/verify_bag_icons.gd` | headless；只读资源与内存 |
| `verify_story.gd` | 剧情数据 ≥12 条、pick_* 过滤与不重复（窗口截图模式另见下） | `& $GODOT --headless --path $GAME --script res://tools/verify_story.gd` | headless；窗口模式：`& $GODOT --path $GAME --script res://tools/verify_story.gd -- --shots` |
| `verify_road_npc.gd` | 路边中立 NPC 外观、中立性与接线 | `& $GODOT --headless --path $GAME --script res://tools/verify_road_npc.gd` | headless |
| `verify_corpse.gd` | 尸体记录裁剪/过滤、外观、拾取、传世不重复给 | `& $GODOT --headless --path $GAME --script res://tools/verify_corpse.gd` | headless；脚本内置真实存档逐字节快照双保险 |

## 2. 存档与快照

| 文件 | 用途 | 准确命令行（PowerShell） | 前置条件 / 副作用 |
|---|---|---|---|
| `verify_save.gd` | 存档安全：故意写坏主文件再从 bak 恢复、轮转、迁移、校验 | `& $GODOT --headless --path $GAME --script res://tools/verify_save.gd` | headless；独立槽位 `vtest`，不碰真实 `main`，跑完清理 |
| `verify_save_recovery.gd` | 损坏恢复：坏 JSON / 缺字段的容错 | `& $GODOT --headless --path $GAME --script res://tools/verify_save_recovery.gd` | headless；独立槽位 `vtest` |
| `verify_save_isolation.gd` | 回归保护：工具态 `_initialize` 早期调用写档也绝不落盘 | `& $GODOT --headless --path $GAME --script res://tools/verify_save_isolation.gd` | headless；只读真实存档对比哈希 |
| `verify_snapshots.gd` | 快照写出/列出/加载/轮转上限/恢复，隔离槽位 | `& $GODOT --headless --path $GAME --script res://tools/verify_snapshots.gd` | headless；`vtest_snap_*` 独立槽位，不碰真实快照 |
| `verify_snapshot_ui.gd` | 设置面板「存档快照」子页面：列表/确认/删除/损坏只读验证 | `& $GODOT --headless --path $GAME --script res://tools/verify_snapshot_ui.gd` | headless；只读真实快照目录，恢复操作工具态被拒 |
| `verify_snapshot_delete.gd` | 快照删除安全性：路径穿越/别槽/目录本身全拒绝 | `& $GODOT --headless --path $GAME --script res://tools/verify_snapshot_delete.gd` | headless；隔离目录，真实快照前后哈希一致 |

## 3. 战斗与节奏

| 文件 | 用途 | 准确命令行（PowerShell） | 前置条件 / 副作用 |
|---|---|---|---|
| `verify_juice.gd` | 击退 / 闪白 / 分级顿帧三个新能力自验证 | `& $GODOT --headless --path $GAME --script res://tools/verify_juice.gd` | **不能加 `--fixed-fps 60`**；headless |
| `verify_hitfeel.gd` | 命中数字/火花/方向震屏/刀光带接线 | `& $GODOT --headless --path $GAME --script res://tools/verify_hitfeel.gd` | **不能加 `--fixed-fps 60`**；headless |
| `verify_enemy_kinds.gd` | 6 种敌人数值与 shield/bomber/healer 行为 | `& $GODOT --headless --fixed-fps 60 --path $GAME --script res://tools/verify_enemy_kinds.gd` | **必须加 `--fixed-fps 60`**；headless |
| `verify_telegraph.gd` | 攻击前摇不判伤、出手时序、预警颜色口径 | `& $GODOT --headless --fixed-fps 60 --path $GAME --script res://tools/verify_telegraph.gd` | **必须加 `--fixed-fps 60`**；headless |
| `verify_guard.gd` | 破防节奏：一次格挡不直接把敌人打进僵直 | `& $GODOT --path $GAME --script res://tools/verify_guard.gd` | 窗口模式（去 headless）；只验数值/逻辑，不模拟真实右键 |
| `verify_aim.gd` | 屏幕坐标→世界坐标→facing 攻击朝向链路 | `& $GODOT --path $GAME --script res://tools/verify_aim.gd` | 窗口模式；不依赖真实鼠标 |
| `verify_block.gd` | 格挡数值验证（非端到端） | `& $GODOT --headless --path $GAME --script res://tools/verify_block.gd` | headless；右键端到端需实机 |
| `verify_execute_fx.gd` | 处决成功、表现节点生成与自毁、震慑档 | `& $GODOT --headless --path $GAME --script res://tools/verify_execute_fx.gd` | headless |
| `verify_elite_types.gd` | 300 seed 全量路线：精英/头目类型、数值、回退 | `& $GODOT --headless --path $GAME --script res://tools/verify_elite_types.gd` | headless；只读 |
| `verify_boons.gd` | 5 种祝福 roll/不重复/确定性，胜利三选一接线 | `& $GODOT --headless --path $GAME --script res://tools/verify_boons.gd` | headless |
| `verify_pacing.gd` | 分波增援 + 精英 + 连杀计数 | `& $GODOT --headless --path $GAME --script res://tools/verify_pacing.gd` | headless |
| `verify_run_stats.gd` | 整局击杀/武器统计、死亡面板、归家摘要 | `& $GODOT --headless --fixed-fps 60 --path $GAME --script res://tools/verify_run_stats.gd` | **脚本要求 `--fixed-fps 60`**；内存改结束还原，不碰真实存档 |
| `verify_segment_flow.gd` | 真实 battle 自动打通第 1 段、祝福三选一、进下一段 | `& $GODOT --headless --fixed-fps 60 --path $GAME --script res://tools/verify_segment_flow.gd` | **必须加 `--fixed-fps 60`**；no_persist，结束还原 |
| `verify_camera_follow.gd` | 玩家移动时相机按物理帧跟随 | `& $GODOT --path $GAME --script res://tools/verify_camera_follow.gd` | 窗口模式；脚本按物理帧推进 |
| `verify_walk.gd` | 实机漫游：相机跟随 + 地图滚动 + 背景连续 | `& $GODOT --path $GAME --script res://tools/verify_walk.gd` | 窗口模式，沿途截图 |

## 4. UI 与截图

### 4.1 UI / 流程验证（verify）

| 文件 | 用途 | 准确命令行（PowerShell） | 前置条件 / 副作用 |
|---|---|---|---|
| `verify_ui.gd` | 小地图 + 路线预览面板节点、坐标、M 键开关 | `& $GODOT --headless --path $GAME --script res://tools/verify_ui.gd` | headless |
| `verify_title.gd` | 标题画面节点、菜单导航、设置面板、开始/退出 | `& $GODOT --headless --path $GAME --script res://tools/verify_title.gd` | headless |
| `verify_camp.gd` | 营地场景节点、字体、刷新逻辑 | `& $GODOT --headless --path $GAME --script res://tools/verify_camp.gd` | headless；不切场景不碰存档 |
| `verify_town.gd` | 据点五个交互点、靠近提示、交互分发 | `& $GODOT --headless --path $GAME --script res://tools/verify_town.gd` | headless；独立槽位 `vtest` |
| `verify_death_panel.gd` | 死亡结算面板数据/布局/字体、不显示分数 | `& $GODOT --headless --path $GAME --script res://tools/verify_death_panel.gd` | headless |
| `verify_victory_panel.gd` | 胜利结算面板接口、文字布局、真实数据喂入 | `& $GODOT --headless --path $GAME --script res://tools/verify_victory_panel.gd` | headless |
| `verify_route_map.gd` | 路线地图位置同步、高亮跟随 run_position | `& $GODOT --headless --path $GAME --script res://tools/verify_route_map.gd` | headless |
| `verify_flow.gd` | 18 段全流程贯通验证 | `& $GODOT --path $GAME --script res://tools/verify_flow.gd` | 窗口模式 |
| `verify_route_flow.gd` | SceneRouter 状态机整局闭环（spy 模式不真切场景） | `& $GODOT --headless --path $GAME --script res://tools/verify_route_flow.gd` | headless |
| `verify_ending_flow.gd` | 真实场景流转：18 段后切 Ending、按 E 回 Camp | `& $GODOT --path $GAME --script res://tools/verify_ending_flow.gd` | 窗口模式；全程 no_persist |
| `verify_ending.gd` | 归家结局结构、统计写读档、路由接线 | `& $GODOT --headless --path $GAME --script res://tools/verify_ending.gd` | headless；不改磁盘存档 |
| `verify_progress.gd` | 地点进度只前进、读档自愈、脏项清理 | `& $GODOT --headless --path $GAME --script res://tools/verify_progress.gd` | headless；只读真实存档后内存还原 |
| `verify_legend_goal.gd` | 传世目标按本局计算、结算发放 | `& $GODOT --headless --path $GAME --script res://tools/verify_legend_goal.gd` | headless；只改内存 |
| `verify_settings.gd` | 设置面板挂载与交互、配置写读 | `& $GODOT --headless --path $GAME --script res://tools/verify_settings.gd` | headless；**会临时写 `user://settings.cfg` 并还原**，但不碰存档 |

### 4.2 截图（capture）

| 文件 | 用途 | 准确命令行（PowerShell） | 前置条件 / 副作用 |
|---|---|---|---|
| `capture.gd` | 通用离屏截图：指定场景/输出/帧数 | `& $GODOT --path $GAME --script res://tools/capture.gd -- --scene=res://scenes/main.tscn --out=D:\works\games\_shots\a.png --frames=90` | 窗口模式；参数 `--scene=`/`--out=`/`--frames=` |
| `capture_title.gd` | 标题 + 标题设置页截图 | `& $GODOT --path $GAME --rendering-driver vulkan --script res://tools/capture_title.gd` | **需 `--rendering-driver vulkan`**；窗口模式 |
| `capture_snapshots_ui.gd` | 存档快照子页面截图 | `& $GODOT --path $GAME --rendering-driver vulkan --script res://tools/capture_snapshots_ui.gd` | **需 `--rendering-driver vulkan`**；工具态不写存档 |
| `capture_hitfeel.gd` | 普通/蓄力/处决打击感三张图 | `& $GODOT --path $GAME --fixed-fps 60 --script res://tools/capture_hitfeel.gd` | **必须加 `--fixed-fps 60`**；窗口模式 |
| `capture_battle_npc.gd` | 路边中立 NPC 实机截图 | `& $GODOT --path $GAME --script res://tools/capture_battle_npc.gd` | 窗口模式 |
| `capture_areas.gd` | 6 地点战斗视觉验收图 | `& $GODOT --path $GAME --script res://tools/capture_areas.gd` | 窗口模式 |
| `capture_enemy_kinds.gd` | shield/bomber/healer 视觉对比图 | `& $GODOT --path $GAME --script res://tools/capture_enemy_kinds.gd` | 窗口模式 |
| `capture_telegraph.gd` | 三种预警形态同屏对比图 | `& $GODOT --path $GAME --script res://tools/capture_telegraph.gd` | 窗口模式 |
| `capture_execute.gd` | 处决表现中段截图 | `& $GODOT --path $GAME --script res://tools/capture_execute.gd` | 窗口模式 |
| `capture_death.gd` | 死亡结算面板截图 | `& $GODOT --path $GAME --script res://tools/capture_death.gd` | 窗口模式 |
| `capture_victory.gd` | 胜利结算面板截图 | `& $GODOT --path $GAME --script res://tools/capture_victory.gd` | 窗口模式 |
| `capture_route_map.gd` | 路线地图（M 键展开）截图 | `& $GODOT --path $GAME --script res://tools/capture_route_map.gd` | 窗口模式 |
| `capture_pacing.gd` | 波次横幅 + 祝福三选一截图 | `& $GODOT --path $GAME --script res://tools/capture_pacing.gd` | 窗口模式 |
| `capture_pickups.gd` | 拾取物截图 | `& $GODOT --path $GAME --script res://tools/capture_pickups.gd` | 窗口模式 |
| `capture_boon_after.gd` | 祝福后 HUD 截图 | `& $GODOT --path $GAME --script res://tools/capture_boon_after.gd` | 窗口模式 |
| `capture_hud_boons.gd` | HUD 祝福摘要行截图 | `& $GODOT --path $GAME --script res://tools/capture_hud_boons.gd` | 窗口模式 |
| `capture_bag.gd` | 背包面板截图 | `& $GODOT --path $GAME --script res://tools/capture_bag.gd` | 窗口模式；只改内存（no_persist） |
| `capture_settings.gd` | 设置面板截图（营地按 Esc） | `& $GODOT --path $GAME --script res://tools/capture_settings.gd` | 窗口模式 |
| `capture_ending.gd` | 归家结局截图 | `& $GODOT --path $GAME --script res://tools/capture_ending.gd` | 窗口模式；不改存档 |

## 5. 工具与审计

| 文件 | 用途 | 准确命令行（PowerShell） | 前置条件 / 副作用 |
|---|---|---|---|
| `audit_pacing.gd` | 整局节奏/数值体检：多 seed 统计战斗/拾取/HP/波次/材料/传世达成 | `& $GODOT --headless --path $GAME --script res://tools/audit_pacing.gd` | headless；可选 `-- --seeds=300`；纯数据只读，不写盘 |
| `diag_display.gd` | 诊断分辨率与相机真实运行状态 | `& $GODOT --headless --path $GAME --script res://tools/diag_display.gd` | headless；只读 |
| `gen_placeholder.gd` | 一次性生成占位 PNG（严格按规格尺寸/文件名） | `& $GODOT --headless --path $GAME --script res://tools/gen_placeholder.gd` | **会写 `assets/` 图片**；改 PNG 后需 `--import` 重导 |
| `gen_spriteframes.gd` | 生成角色 SpriteFrames 资源 | `& $GODOT --headless --path $GAME --script res://tools/gen_spriteframes.gd` | 写资源文件 |
| `gen_item_icons.gd` | 生成 20 个 8×8 道具图标 | `& $GODOT --headless --path $GAME --script res://tools/gen_item_icons.gd` | 写 `assets/sprites/items/`；需 `--import` 重导 |
| `gen_hud_icons.gd` | 生成 HUD 图标 | `& $GODOT --headless --path $GAME --script res://tools/gen_hud_icons.gd` | 写资源文件 |
| `gen_backgrounds.gd` | 生成背景图 | `& $GODOT --headless --path $GAME --script res://tools/gen_backgrounds.gd` | 写资源文件 |
| `gen_char_tiles.gd` | 生成角色 tile 图 | `& $GODOT --headless --path $GAME --script res://tools/gen_char_tiles.gd` | 写资源文件 |
| `build_tileset.gd` | 构建 tileset | `& $GODOT --headless --path $GAME --script res://tools/build_tileset.gd` | 写资源文件 |
| `redraw_chars.gd` | 重绘角色图 | `& $GODOT --headless --path $GAME --script res://tools/redraw_chars.gd` | 写资源文件 |
| `verify_sprites16.gd` | 校验角色 frames 为 16×16 且 idle 帧存在 | `& $GODOT --headless --path $GAME --script res://tools/verify_sprites16.gd` | headless；只读资源 |
| `verify_bg320.gd` | 校验 6 地点背景三层图存在 | `& $GODOT --headless --path $GAME --script res://tools/verify_bg320.gd` | headless；只读资源 |

## 6. 真实恢复路径（会改写真实存档，务必走外层脚本）

这两个脚本**不能单独裸跑**。它们模拟正常游玩（tool_mode=false、no_persist=false），会临时改写 `user://save_main*.json` 与 `user://save_snapshots/`，且必须带 `-- --allow-live-restore`。统一用外层 PowerShell 跑：它先把真实存档三件套 + 快照目录备份到系统临时目录，跑完逐字节还原并比对 SHA256；检测到 Godot 正在运行会直接退出。

| 文件 | 用途 | 准确命令行（PowerShell） | 前置条件 / 副作用 |
|---|---|---|---|
| `verify_snapshot_restore_live.gd` | 快照 A→改主存 B→UI 两段确认→主存恢复为 A、B 进 bak→冻结写档→可再退回 | `pwsh -NoProfile -ExecutionPolicy Bypass -File tools\run_live_restore_checks.ps1` | **必须外层备份**；自带单脚本内备份/还原，但仍经外层跑 |
| `verify_snapshot_restore_quit.gd` | 正常游玩路径恢复后 0.9s 进程自动退出 | `pwsh -NoProfile -ExecutionPolicy Bypass -File tools\run_live_restore_checks.ps1` | **自身不还原**，靠外层脚本还原；不写 settings.cfg |

外层脚本：`run_live_restore_checks.ps1`（参数 `-Godot <exe>`，默认 `C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe`）。
**禁止**直接执行：
```powershell
# 错误示范：缺少外层备份，可能污染真实存档
& $GODOT --headless --path $GAME --script res://tools/verify_snapshot_restore_live.gd -- --allow-live-restore
```

---

## 已知陷阱（必须牢记）

1. **`verify_juice.gd` 与 `verify_hitfeel.gd` 不能加 `--fixed-fps 60`**：脚本用法行只写了 `--headless`，加 `--fixed-fps 60` 会失败。
2. **`verify_enemy_kinds.gd` 与 `verify_telegraph.gd` 必须加 `--fixed-fps 60`**：用法行明确带 `--headless --fixed-fps 60`，漏加会因帧率极高导致时序/物理判定失败。
3. **`verify_snapshot_restore_live.gd` / `verify_snapshot_restore_quit.gd` 必须带 `-- --allow-live-restore`，且外层先备份**：用 `tools\run_live_restore_checks.ps1`，它会临时把 `no_persist` 关掉并改写真实存档/快照。裸跑会污染玩家真实存档。
4. **`--script` 工具态默认 `no_persist=true`，不写真实存档**：绝大多数脚本只改内存、结束还原；例外只有上面第 6 节两个 live 脚本（显式关 `no_persist` 且外层备份）。`verify_settings.gd` 会临时写 `user://settings.cfg` 并还原，不碰存档。
5. **`verify_settings.gd` 曾用 `no_persist=false` 写坏过真实存档**：现在只用自带的 `allow_tool_persistence` 关设置面板的工具态开关，绝不动 `GameState.no_persist`。若回归，用 `verify_save_isolation.gd` 检查。
6. **截图类需窗口渲染**：多数 `capture_*.gd` 与 `*_flow` 脚本不能加 `--headless`（会看不到画面）；`capture_title.gd` / `capture_snapshots_ui.gd` 还需 `--rendering-driver vulkan`。
7. **改 PNG 后必须 Godot `--import` 重导**，否则游戏仍用旧资源（踩过坑）。

---

## `run_all_checks.ps1`（全套回归入口）

脚本已存在：`tools\run_all_checks.ps1`。在 PowerShell 中调用：

```powershell
# 列出计划跑的脚本，不执行
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\run_all_checks.ps1 -ListOnly

# 实际跑全套（按脚本内部清单）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\run_all_checks.ps1
```

- 参数只有 `-ListOnly`（开关）：仅打印计划执行的脚本名 + Godot 命令行，不启动 Godot、不写任何文件，用于先核对覆盖范围。
- 不带参数时自动发现 `tools\verify_*.gd`（按文件名排序）逐个 headless 跑，单脚本超时 150s；只对 `verify_enemy_kinds.gd` / `verify_telegraph.gd` / `verify_run_stats.gd` / `verify_segment_flow.gd` 预置 `--fixed-fps 60`，其余按统一 `--headless --path` 参数跑。
- **跳过** `verify_snapshot_restore_live.gd` / `verify_snapshot_restore_quit.gd`（会改写真实存档，需 `--allow-live-restore` + 外层备份），这两个仍由 `run_live_restore_checks.ps1` 单独跑。
- 跑前/跑后对比真实存档三件套 + 快照目录的 SHA256（仅比内容，不比 mtime）；判定需无 FAIL / SCRIPT ERROR / 非零退出码且有 PASS 标志，UNKNOWN 也计失败；存档哈希有变化即整体 FAIL。
- Godot 路径在脚本内固化（`$GodotExe`），无 `-Godot` 参数；如需更换请改脚本变量。**以脚本实际帮助（`powershell -File tools\run_all_checks.ps1 -?` / 头部注释）为准。**

> 本文档编写时未执行任何全量回归，所有用法均来自脚本头部「用法」注释提炼。新增/修改脚本时请同步更新本表。
