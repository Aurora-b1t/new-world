# 《新世界：失落的远征》项目开发现状审计与未来开发计划（v2.0）

> **文档版本**：v2.0（全面更新，取代 v1.0 / `ae5ccb2` 基线）  
> **审计基准**：提交 `2b83d0c` · 当前分支 `fix/v1.2.1-p0-hotfix`（领先 `main` 17 次提交，尚未合并）· 项目版本 `2.0.0`  
> **审计日期**：2026-12-06  
> **引擎与技术栈**：Godot 4.7.2（GL Compatibility / GDScript）+ ENet UDP 局域网联机 + Python/Pillow 程序化像素资产管线  
> **适用对象**：主程、游戏策划、美术/音频及测试负责人

---

## 目录

1. [执行摘要](#1-执行摘要)
2. [项目开发现状与进度全景评估](#2-项目开发现状与进度全景评估)
   - [2.1 代码库与资产量化盘点](#21-代码库与资产量化盘点)
   - [2.2 v1.2 → v2.0 阶段交付复盘](#22-v12--v20-阶段交付复盘)
   - [2.3 十二大核心系统成熟度评估矩阵](#23-十二大核心系统成熟度评估矩阵)
   - [2.4 自动化测试实测与质量门禁盲区剖析](#24-自动化测试实测与质量门禁盲区剖析)
3. [v2.0.0 全量缺陷分级审计清单](#3-v200-全量缺陷分级审计清单)
   - [3.1 P0 级阻断缺陷（14 项：崩溃 / 核心界面不可用 / 永久卡死 / 存档破坏）](#31-p0-级阻断缺陷14-项崩溃--核心界面不可用--永久卡死--存档破坏)
   - [3.2 P1 级重大缺陷（22 组：核心玩法失效 / 联机不同步 / 渲染输入错乱 / 假绿测试）](#32-p1-级重大缺陷22-组核心玩法失效--联机不同步--渲染输入错乱--假绿测试)
   - [3.3 P2 级缺陷（逻辑瑕疵 / 局部同步与 UI 布局问题）](#33-p2-级缺陷逻辑瑕疵--局部同步与-ui-布局问题)
   - [3.4 P3 级问题、架构债与数据/资产一致性缺口](#34-p3-级问题架构债与数据资产一致性缺口)
4. [更新后的未来版本演进路线图（v2.0.0-RC → v2.2）](#4-更新后的未来版本演进路线图v200-rc--v22)
   - [4.1 路线图总览](#41-路线图总览)
   - [4.2 Sprint A（v2.0.0-RC1 · 1 周）：P0 清零、真门禁补齐与合入 main](#42-sprint-av200-rc1--1-周p0-清零真门禁补齐与合入-main)
   - [4.3 Sprint B（v2.0.0-RC2 · 1–2 周）：P1 玩法闭环、联机同步与体验稳固](#43-sprint-bv200-rc2--12-周p1-玩法闭环联机同步与体验稳固)
   - [4.4 Sprint C（v2.0.0 正式版 · 2–3 周）：Phase 4 遗留增强项收尾与正式发版](#44-sprint-cv200-正式版--23-周phase-4-遗留增强项收尾与正式发版)
   - [4.5 Phase 5（v2.1 · 3–4 周）：架构收债、性能达标与玩法深化](#45-phase-5v21--34-周架构收债性能达标与玩法深化)
   - [4.6 Phase 6（v2.2 · 长期演进）：美术升级、Mod 生态与联机拓展](#46-phase-6v22--长期演进美术升级mod-生态与联机拓展)
5. [升级版质量保障体系与工程规范](#5-升级版质量保障体系与工程规范)
   - [5.1 防「假绿」自动化测试金字塔](#51-防假绿自动化测试金字塔)
   - [5.2 分支治理、发版流程与风险预案](#52-分支治理发版流程与风险预案)

---

## 1. 执行摘要

自 v1.0 规划文档（基准提交 `ae5ccb2`，游戏版本 `v1.2`）发布以来，项目在分支 `fix/v1.2.1-p0-hotfix` 上完成了 17 次密集提交，代码规模从 ~12,281 行扩展至 **18,232 行核心脚本（含测试共 22,626 行）**，一口气落下了原规划 Phase 0 ～ Phase 4 的绝大部分功能骨架：TileMapLayer 静态植被合批渲染、AStarGrid2D 寻路、双层地板网格、Dirty-Set 增量同步、工单/储物过滤/作息排班/安全区/灭火/保鲜、6 部位健康与义肢护甲、城防与袭击者兵种/俘虏、4 派系外交与动态商队、5 节点远征队、4 生物群系/3 难度/4 结局、四总线合成音频、小地图与统计图表、图形化科技树、联机主题色/光标/标记/重连，以及 CI 导出流水线。

但本次对 **全部 56 个 GDScript 文件（100% 源码逐行审查）+ 全套无头测试实跑 + CI/构建配置** 的深度复核揭示了一个必须正视的现实：**项目当前处于「Feature-Complete / Beta- 稳定化阻塞期」，尚未达到可公开发布的 `v2.0.0` 正式版或 RC 标准**。核心矛盾有三：

1. **高密迭代引入了 14 项 P0 阻断缺陷与 22 组 P1 重大缺陷**：
   - **实机 UI/交互硬伤**：设置窗口全部 6 个滑杆因信号参数签名错误彻底失效；地图右键菜单因事件顺序点击即自关；顶部资源条与目标卡被推至屏幕左边缘外截断；HUD（`layer 12`）压在 ESC 暂停菜单与结算画面（`layer 10`）之上；科技树 7/18 项节点坐标完全重叠；游戏内读「自动存档」前先覆盖自毁；底栏在 4–6 人或联机时横向溢出推出变速按钮。
   - **实机联机必崩与严重不同步**：`Net.latency_ms()` 在 `SceneMultiplayer` 上调用不存在的 `get_peer()` 方法导致带 HUD 联机首帧必崩；断线自动重连永不触发 `server_gone` 致客户端永久卡死；客户端删除实体漏清索引与图块层（永久战鼓 BGM + 砍树不消失 + 小地图鬼影）；招降/结局/床占用/优先级同步缺失或延迟 60 秒。
   - **核心仿真崩溃、卡死与数值失效**：纵火工兵袭击者瞄准殖民者时访问 `.state`/`.def_id` 必崩；新建墙体完工未刷 A* 与袭击者共用穿门 A* 导致撞墙/撞门每 tick 空转 40 次寻路；夜间袭击/饥饿唤醒陷入睡↔醒死循环；救援中途伤员自愈导致永久「绑架」队友；拾取武器/护甲整堆删除（开局火绳枪×2 一捡毁一把）；火绳枪/弩/吹箭绕过全部护甲 `"pierce"` 属性；熏肉无限白嫖炖菜；捕鱼/驯化满 96 次触发 `SKILL_NAMES["hunt"]` 崩溃；灶台工单死锁、自然商人概率为 0%、羽蛇同盟照样袭击、远征 4–6 天必饿死、感染竞赛为空壳。
2. **自动化门禁存在多处「假绿」盲区**：尽管 7 项本地无头测试全部显示通过，但 `save_compat_test.gd` 写错字段名（`"t"` 而非 `"et"`）导致实际零旧档字段被剥离，`check_assets.gd` 校验不存在的 `ANIMALS.drops`，`net_test.gd` 不挂 HUD 且用本地同步写入误判远程 Ping 成功，`smoke_ui_test.gd` 绕过真实输入流直接调方法且 CI 未强制拦截 stderr 泄漏。
3. **工程治理与架构债未收口**：17 次功能迭代全部堆在 `fix/v1.2.1-p0-hotfix` 分支未合入 `main`；`world.gd`（2,709 行）、`pawn_ai.gd`（2,497 行）、`hud.gd`（1,382 行）仍为超长巨石文件；144×144 地图 1000 tick 仿真耗时 `1,339 ms` 仍高于原定 `< 800 ms` KPI；Phase 4 尚有 8 项增强条目与 12 个复用占位精灵待收尾。

**核心策略调整**：**立即暂停新增大型玩法，优先用 2–3 周完成 `v2.0.0-RC1（P0 清零 + 真门禁）→ v2.0.0-RC2（P1 清零与联机稳固）`**，随后用 2–3 周补齐 Phase 4 剩余增强项发布真正可交付的 **`v2.0.0` 正式版**，再于 **`v2.1` / `v2.2`** 推进架构拆解、性能压回 800ms 与高阶内容拓展。

---

## 2. 项目开发现状与进度全景评估

### 2.1 代码库与资产量化盘点

截至提交 `2b83d0c`（2026-12-06），仓库精确代码量与资产构成如下：

| 目录 / 模块 | 文件数 | 代码行数 | 体积 (KB) | 核心职责与超长文件提示 |
|---|---:|---:|---:|---|
| `scripts/data/` | 1 | 396 | 27.2 | `defs.gd`（33 物品、6 武器、5 护甲、29 建筑、11 配方、4 作物、18 科技、4 动物、4 群系、3 难度、3 季节、9 特质） |
| `scripts/sim/` | 19 | 9,427 | 320.0 | 纯逻辑仿真层（**`world.gd` 2,709 行**、**`pawn_ai.gd` 2,497 行**、`world_ops.gd` 555、`job_board.gd` 503、`health.gd` 490、`world_net.gd` 431、`caravan.gd` 306、`director.gd` 288、`pawn.gd` 272、`pawn_gen.gd` 257、`world_io.gd` 251、`factions.gd` 223 等） |
| `scripts/ui/` | 21 | 5,374 | 203.5 | 全代码驱动中文 UI（**`hud.gd` 1,382 行**、`colonist_window.gd` 480、`theme_util.gd` 443、`main_menu.gd` 417、`context_menu.gd` 307、`tooltip.gd` 239、`char_select.gd` 230、`research_window.gd` 201 及 13 个窗口/浮层） |
| `scripts/render/` | 2 | 1,198 | 42.8 | `game_view.gd`（842 行）、`entity_node.gd`（356 行） |
| `scripts/game/` + `scripts/main/` | 4 | 1,492 | 48.8 | `main.gd`（485）、`audio.gd`（479）、`session.gd`（343）、`settings.gd`（185） |
| `scripts/net/` | 1 | 345 | 10.4 | `net_manager.gd`（ENet 主机/客户端、RPC、聊天、光标/标记、重连） |
| **业务代码小计** | **48** | **18,232** | **652.7** | **纯 GDScript，零第三方插件依赖** |
| `tests/` | 8 | 4,394 | 168.3 | `run_tests.gd`（2,332）、`run_unit_tests.gd`（1,260）、`smoke_ui_test.gd`（312）、`net_test.gd`（137）、`check_assets.gd`（118）、`save_compat_test.gd`（101）、`bench_perf.gd`（70）、`pri_hud_test.gd`（64） |
| **GDScript 总计** | **56** | **22,626** | **821.0** | 较 v1.2（12,281 业务行）增长 **+48.5%**；前三巨石文件仍占业务代码 **36.1%** |
| `assets/` + `tools/` + CI | 8 | — | ~16.6 MB | `gen_assets.py`（100 枚 32×32 精灵）、`atlas.png/json`、`NotoSansSC-Regular.otf`（16.4 MB）、`export_presets.cfg`、`build_release.{ps1,sh}`、`.github/workflows/ci.yml` |

> **工程状态告警**：
> - `git` 全部 17 次 v1.2.1 → v2.0.0 提交滞留在 `fix/v1.2.1-p0-hotfix` 分支，`main` 与 `origin/main` 仍停留在 `ae5ccb2`（v1.2）。
> - `scripts/ui/main_menu.gd:13` 版本号仍硬编码 `"1.2"`（与 `project.godot` 的 `"2.0.0"` 不一致）。
> - 工作区外层父目录 `d:\new-world\` 仍留有旧调试文件 `_shots/`、`_shots2/`、`_save_backup/`、`_world_dump.txt` 等（仓库内已由 `.gitignore` 清理干净）。

### 2.2 v1.2 → v2.0 阶段交付复盘

| 原规划阶段 | 宣称状态 | 本次深度审计真实评估 | 已扎实落地的成果 | 暴露的关键缺口 / 回归 |
|---|---|---|---|---|
| **Phase 0（v1.2.1）** | ✅ 完成 | 🟡 **基本达标，但引入新寻路与渲染回归** | 旧 P0 10 项全修；`FloraTileMapLayer` 合批（场景树节点 3,800+ → 30）；`JobBoard` 弱引用零泄漏；Dirty-Set 增量 422KB → 3.4KB | 建筑完工未刷 A*、袭击者共用穿门 A*、地板双绘、陷阱 Y-Sort 反向、右键菜单点击即关、顶部栏左偏出屏、HUD 压住 ESC |
| **Phase 1（v1.3）** | ✅ 完成 | 🟡 **骨架全在，多个核心子系统半失效** | 双层地板、灭火工种、保鲜腐坏、储物过滤数据结构、24h 作息表、安全区、工作矩阵、拆出 `world_{io,ops,rooms,net}.gd` | 灶台工单死锁、工单 UI 缺模式/排序、储物重搬运缺失、铺路寻路权重为死代码、避难不退外活、`pawn_ai.gd`（2,497 行）未拆 |
| **Phase 2（v1.4）** | ✅ 完成 | 🟠 **表现丰富，核心数值与 AI 有阻断级漏洞** | 6 部位模型、7 类伤口、5 种护甲、义肢安装、沙袋/拒马/射击孔/尖桩阵、4 种袭击者兵种、俘虏招降/放归 | 纵火工兵崩溃、枪箭绕过护甲 `pierce`、感染只降不升、回血压过流血/疾病、吹箭手卡墙外、野兽永不踩陷阱、躯干装眼罩 |
| **Phase 3（v1.5）** | ✅ 完成 | 🟠 **玩法全覆盖，关键数值与流程断链** | 4 派系与外交窗、动态贸易货单、5 目的地远征队、4 生物群系、3 难度开局、4 种结局 | 羽蛇同盟照样袭击、研究外交前自然商人 0%、4–6 天远征必缺粮、远征丢货且失总督、自由城邦横幅关后无入口、古物 `relic` 无法卖 |
| **Phase 4（v2.0）** | 🟡 主体完成 | 🔴 **高危缺陷集中，8 项规划未动工** | 四总线合成音频与动态 BGM、小地图与 4 趋势图表、科技树画布、肤色/手持武器/气泡、玩家四色/光标/标记/重连、导出预设与 CI | 联机每帧 `latency_ms()` 崩溃、设置 6 滑杆全坏、科技树 7 节点重叠、重连永不退菜单、主音量双重衰减、`P`/`D` 快捷键冲突、8 项增强待开发 |

### 2.3 十二大核心系统成熟度评估矩阵

| # | 子系统 | 特性覆盖度 | 实机可用度 | 综合评级 | 核心阻塞缺陷 |
|---:|---|---:|---:|---|---|
| 1 | **世界生成与生物群系** | 90% | 75% | Beta | 野生动物刷在树/石上瘫痪；`find_nearby_passable` 忽略阻挡；缺 Autotile；无种子/地图尺寸自定义 |
| 2 | **殖民者需求、作息与社交** | 90% | 60% | Alpha+ | 睡眠/惊醒死循环（P0）；`_do_recreate` 跨图秒结；作息唤醒 88–92 误扣分；熏肉判生食扣心情 |
| 3 | **工作调度、寻路与 AI** | 85% | 50% | Alpha | 完工未刷 A*（P0）；袭击者撞门 40×A*（P0）；拾取武器整堆删除；`nav_fails["t0"]` 连坐；13 个扫描器漏去重；鹿逃跑一次即冻僵 |
| 4 | **建筑、工单与仓储生产** | 85% | 55% | Alpha | 熏肉无限刷炖菜（P0）；灶台工单死锁；跨台取料死锁；储物区不重搬运；工单 UI 缺模式/排序；地窖只查紧邻 4 格 |
| 5 | **科技研究与终局多结局** | 90% | 65% | Beta- | 科技树 7 节点重叠（P0）；不自动选初始研究目标；暂停时结局不弹结算；自由城邦无二次入口；客户端不同步 `ending_id` |
| 6 | **四季、天气、野火与畜牧** | 85% | 70% | Beta- | 野火造成钝击伤且遍历删人；`Director._wildfire` 漏设 `fires_dirty`；仅剩 1 饲料驯化死循环；`finish_work("hunt")` 96 次必崩 |
| 7 | **健康部位、医疗与城防战斗** | 85% | 45% | Alpha | 纵火工兵崩溃（P0）；救援永久绑架（P0）；护甲不防枪箭；感染竞赛死代码；征召远程无视线定身；倒地逃兵不可点选 |
| 8 | **派系外交、贸易与远征商队** | 85% | 50% | Alpha | 自然商人前中期 0%；羽蛇同盟仍袭击；4–6 天远征必缺粮且丢货/丢总督；读档冻死离场商人；古物 `relic` 无用 |
| 9 | **多人联机（4 人共治）** | 80% | 25% | Prototype+ | `latency_ms()` 首帧必崩（P0）；断线重连永不退菜单（P0）；客户端删除漏清索引与图块层；多项状态延迟 60s 或漏同步；客户端可私自读档 |
| 10 | **渲染表现与运行性能** | 80% | 65% | Beta- | 地板双绘覆盖区域/人物；陷阱 Y-Sort 反向；10 TPS 走路闪烁；12 物品复用旧精灵；1000 tick 仿真 1,339ms（超 800ms 线） |
| 11 | **UI/UX、输入与存档设置** | 85% | 35% | Alpha | 设置 6 滑杆失效（P0）；右键菜单点击即关（P0）；顶部栏左偏出屏（P0）；HUD 压 ESC（P0）；读自动档自毁（P0）；底栏溢出；`P`/`D` 冲突；Intro 跳过失效 |
| 12 | **音频、测试门禁与发布工程** | 80% | 60% | Beta- | 主音量双重衰减 `m²`；UI 音效无法解静音；BGM 切歌竞态；4 处测试「假绿」；CI 漏 `pri_hud_test` 与泄漏硬检查；构建脚本先测后导入 |

### 2.4 自动化测试实测与质量门禁盲区剖析

2026-12-06 在本机 Godot 4.7.2 控制台无头环境下实跑全部测试套件结果如下：

| 门禁脚本 | 实测结果 | 耗时 | 暴露的真实指标与「假绿」盲区 |
|---|---|---:|---|
| `tests/check_assets.gd` | ✅ 264/264 通过 | 0.66s | **假绿盲区**：校验了不存在的 `ANIMALS.drops`；未校验 `ANIMAL_OUTPUT`、`TERRAIN_TILES`、`BUILD_MENU`、作物/特效精灵 |
| `tests/save_compat_test.gd` | ✅ 21/21 通过 | 1.5s | **严重假绿**：第 55 行查 `ent.get("t")` 而非 `"et"`，v1 兼容测试**实际零字段被剥离**，且未测裸世界字典 v1 格式 |
| `tests/run_unit_tests.gd` | ✅ 202/202 通过 | 7.76s | 覆盖面好（48×48 轻地图），但未测纵火袭击者瞄人、多堆武器拾取、灶台工单从空备料、4–6 天远征口粮、护甲防枪箭 |
| `tests/run_tests.gd` | ✅ 268/268 通过 | 83.8s | 主回归稳定；单套耗时仍偏长（近 1.5 分钟），且大量断言直接注入初始条件绕过边界流程 |
| `tests/bench_perf.gd` | ✅ 4/4 通过 | 3.29s | 144×144（4,981 实体 / 30 动态）1000 tick = **1,339.3 ms**（原定 KPI `< 800 ms`，断言被放宽至 `< 2000 ms`）；增量均值 **3.4 KB**；全量快照 **419.2 KB** |
| `tests/smoke_ui_test.gd` | ✅ 退出码 0（0 泄漏） | 7.37s | **盲区**：直接调 `hud.open_context()` 绕过真实鼠标 `_unhandled_input`；未测 `SettingsWindow`/`SavesWindow`/`Intro`/`HelpOverlay`；未断言节点不重叠、不出屏、不遮挡；CI 未把 stderr 泄漏判失败 |
| `tests/pri_hud_test.gd` | ✅ 通过（0 泄漏） | 3.33s | **CI 漏跑**：未写入 `.github/workflows/ci.yml` 及 `tools/build_release.{ps1,sh}` |
| `tests/net_test.gd` | ⚠️ 沙盒禁止绑定本地 UDP 端口（未联通） | — | **严重盲区**：不实例化 `HUD`，完全漏检 `Net.latency_ms()` 首帧崩溃；且 `Net.send_ping()` 本地同步写入 `Net.pings` 导致 Ping 断言假绿；未校验客户端删除后图块/索引一致性与断线退菜单 |

---

## 3. v2.0.0 全量缺陷分级审计清单

以下全部条目均经逐行源码核验，可直接作为 Issue Tracker 工单执行修复。

### 3.1 P0 级阻断缺陷（14 项：崩溃 / 核心界面不可用 / 永久卡死 / 存档破坏）

| ID | 模块与精确位置 | 现象与根因 | 修复方案 |
|---|---|---|---|
| **P0-01** | `scripts/net/net_manager.gd:43-56`<br>`scripts/ui/hud.gd:754-757` | **联机带 HUD 首帧必崩**。`multiplayer` 为 `SceneMultiplayer`，无 `get_peer()` 方法（仅 `ENetMultiplayerPeer` 有）；且 `multiplayer.get_peers()` 返回 `PackedInt32Array` 赋给 `Array` 报类型错误。 | 通过 `var mp_peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer` 判空后调 `mp_peer.get_peer(id)`；将 `ids` 类型改为 `PackedInt32Array`；`hud.gd` 将延迟查询降频至 0.5–1s。 |
| **P0-02** | `scripts/ui/settings_window.gd:76-80` | **设置窗口全部 6 个滑杆彻底失效**。`_sync := func() -> void:` 绑定到传 1 个 `float` 参数的 `HSlider.value_changed`，Godot 4 报参数数量错误拒绝调用。 | 改为 `var _sync := func(v: float) -> void:` 并在回调中更新 `vl.text` 与调用 `cb.call(v)`；补充滑杆信号单元测试。 |
| **P0-03** | `scripts/render/game_view.gd:328-329`<br>`scripts/main/main.gd:32,249`<br>`scripts/ui/context_menu.gd:305-307` | **地图右键上下文菜单点击即自关，实机无法打开**。`game_view` 晚于 `ui_layer` 入树，`_unhandled_input` 先到 `game_view` 打开菜单但未 `set_input_as_handled()`，同次点击立刻穿透到 `context._unhandled_input()` 关闭菜单。 | 在 `game_view.gd:329` 右键处理后调用 `get_viewport().set_input_as_handled()`；在 `context_menu._unhandled_input()` 中检查点击位置不在 `panel.get_global_rect()` 内再关闭。 |
| **P0-04** | `scripts/ui/hud.gd:195-196, 245, 251-252, 261-266, 292` | **顶部资源条与目标卡被 `_center_top()` 推至屏幕左侧外截断**。对 `PRESET_CENTER_TOP` 节点写 `c.position = Vector2(-c.size.x * 0.5, yy)`（相对父容器 `(0,0)` 而非锚点 0.5），导致半个面板出屏且压住左上信息卡。 | 改为设置 `offset_left = -w * 0.5`、`offset_right = w * 0.5`（或使用全宽居中 `HBoxContainer` 包裹，与 `mode_banner` 一致）。 |
| **P0-05** | `scripts/ui/hud.gd:82`<br>`scripts/main/main.gd:30-31, 251-284, 426-427` | **HUD（`layer=12`）压在 ESC 暂停菜单、设置、存档、通关/失败结算（`ui_layer=10`）之上**。HUD 浮窗与底栏挡住并拦截暂停菜单和结算画面。 | 调整层级顺序：将 `HUD.layer` 设为 `10`、`Main.ui_layer.layer` 设为 `20`（或把模态菜单/结算/设置/存档独立放入 `modal_layer.layer = 20`）。 |
| **P0-06** | `scripts/ui/tech_tree_canvas.gd:26-34, 137-141` | **图形化科技树 7/18 项节点坐标完全重叠**。`survival`/`build`/`farm` 分支同深度多个根科技共享同一矩形，导致 4 项科技完全不可见、点击「陷阱」实际研究「火盆」。 | 按 `(branch, depth)` 分桶计算子行偏移（为同深度多节点动态扩展该分支行高），并倒序 `_hit()` 匹配视觉绘制顺序；在测试中硬断言全部 18 节点矩形两两不相交。 |
| **P0-07** | `scripts/ui/saves_window.gd:147-151` | **游戏内读取「自动存档」前先覆盖自身，永久销毁自动存档**。`_do_load(slot)` 无条件先 `save_game(SLOT_AUTO, true)` 再 `load_game(slot)`。 | 加判断 `if slot != Session.SLOT_AUTO and Session.world != null and Session.world.is_authority:` 再写自动备份。 |
| **P0-08** | `scripts/net/net_manager.gd:150-187` | **联机主机掉线后客户端永久卡死在冻结世界**。重连失败走 `connection_failed` 而非 `server_disconnected`，3 次失败后只发出隐藏主菜单监听的 `join_fail`，`server_gone` 永不可达。 | 增加 `var was_in_game := false` 标记；在 `_on_connect_failed()` 重试用尽时，若 `was_in_game` 为真则发射 `server_gone`（否则发射 `join_fail`），并统一走 `Session.client_drop(reason)`。 |
| **P0-09** | `scripts/sim/pawn_ai.gd:2408-2435, 2446-2458` | **纵火工兵袭击者瞄准殖民者时必崩**。45 格内无可燃建筑时回退锁殖民者 `Pawn`，下 tick `_burner_ai()` 保留该目标并在近身时访问 `tb.state` / `tb.def_id` 崩溃。 | 在 `_burner_ai()` 中严格校验 `t.etype == "bld" and t.state == "ok" and w.is_flammable(str(t.def_id))`；攻击后先检 `w.entities.has(tb.id) and tb.state == "ok"` 再点火；放宽可燃目标扫描范围或无目标时安全回退普通袭击者 AI。 |
| **P0-10** | `scripts/sim/world.gd:558-561, 1939-1946` | **新建墙体/灶台/工作台完工后未刷新 `AStarGrid2D` 与连通区**。完工建筑在寻路图中仍保持蓝图时的「可通行」，导致全员穿墙寻路、撞墙死循环且每 tick 空转高达 40 次 A*。 | 在 `finish_construct(b)` 中对所有非地板且非可通行建筑调用 `_regions_mark_dirty()`（同时刷新 `region_p/a` 与 `_astar_p/a`）。 |
| **P0-11** | `scripts/sim/world.gd:403-404, 561, 668, 704`<br>`scripts/sim/pawn_ai.gd:2391-2397` | **袭击者共用殖民者 `_astar_p`（门可通行），撞门冻结且每 tick 烧 40 次 A***。`find_path` 永不返回空，破墙分支无法触发。 | 为非殖民者（`faction != 0`）维护独立 `_astar_hostile`（门设为 `solid`）或在 `find_path()` 对 `faction != 0` 使用门不可通行的寻路图，确保封闭营地正确触发袭击者拆门/拆墙。 |
| **P0-12** | `scripts/sim/pawn_ai.gd:17-26, 94-102, 216-222, 227-237` | **睡眠/惊醒每 tick 死循环致殖民者饿死或夜袭丧命**。`_sleeping()` 惊醒后 `return`，下 tick `_needs()` 先于战斗/任务运行，在床格上立即重新入睡。 | 在 `_wake()` 时设置短暂唤醒冷却（如 `wake_guard_until = w.t + 60`）或当存在饥饿（`hunger < 25`）/附近敌人时禁止 `_needs()` 触发 `_start_sleep()`，并仅在真正到达床格后才入睡。 |
| **P0-13** | `scripts/sim/pawn_ai.gd:161-166, 354-359, 645-651, 1865-1874, 1909-1915` | **救援中途伤员自愈脱困导致 `carrying_pawn` 永不清空，永久「绑架」队友**。`job_valid` 在 `_do_rescue` 前中止任务跳过清理；崩溃/征召/停止/倒地同样漏清。 | 将 `carrying_pawn = 0`（及安全放置伤员到 `p.cell`）统一收口到 `_abort()`、`release_job()`、崩溃/征召/停止/倒地入口；并在 `_move()` 中校验被扛者仍为 `downed` 否则自动放下。 |
| **P0-14** | `scripts/data/defs.gd:54` + `world.gd:1305, 2036-2045`<br>`world.gd:1655-1668` + `pawn_ai.gd:1414, 1548` | **两项硬漏洞：① 熏肉无限刷炖菜**（`smoked_meat` 算 `cat=="food"` 进灶台但 `finish_cook` 不扣减）；**② `finish_work(p, "hunt")` 第 96 次必崩**（`SKILL_NAMES` 无 `"hunt"` 键）。 | ① 将 `smoked_meat` 归为 `"meal"` 或在 `find_raw_food`/`_stove_raw_count`/`_scan_stove_inv` 显式使用统一生食白名单 `RAW_FOODS`；② 驯化/捕鱼传 `"shooting"` 或 `"plants"`，并在 `finish_work()` 入口校验 `Defs.SKILL_NAMES.has(sk)`。 |

---

### 3.2 P1 级重大缺陷（22 组：核心玩法失效 / 联机不同步 / 渲染输入错乱 / 假绿测试）

#### A. 仿真、AI、战斗与运营闭环（12 组）

| ID | 精确位置 | 问题描述与影响 |
|---|---|---|
| **P1-01** | `scripts/sim/pawn_ai.gd:802-835` | **武器/护甲拾取整堆删除**：`_do_equip` 与 `_do_equip_gear` 调 `w.remove_entity(it)` 而非 `w.take_from_item(it, 1)`，开局 `火绳枪×2` / `铁剑×2` 拾一把即删整堆；先扔旧武器再删 `it` 致同类换装两把全灭。 |
| **P1-02** | `scripts/sim/health.gd:64-76, 407-415`<br>`scripts/data/defs.gd:66-80` | **护甲对火绳枪/弩/吹箭几乎失效**：`weapon_kind` 返回 `"gunshot"`/`"arrow"`，而 `Defs.ITEMS` 只有 `"pierce"`，导致全部远程命中回退 `blunt * 0.5`（西班牙铁胸甲防枪伤从 52% 暴跌至 14%）。 |
| **P1-03** | `scripts/sim/health.gd:107, 145-189`<br>`scripts/sim/pawn_ai.gd:77-88` | **感染-免疫竞赛为空壳 + 被动回血压死伤病系统**：感染值从 `0.12` 起无论是否包扎只降不升，`p.immunity` 从未使用，`inf > 0.9` 致死分支不可达；日常回血 `+0.02~0.07/tick` 大于疾病/单伤口流血，倒地袭击者也会回满血永不失血死亡。 |
| **P1-04** | `scripts/sim/job_board.gd:169-180` | **灶台工单永久死锁 + 拖死全场无工单灶台**：工单分支只查 `_stove_raw_count >= 5` 漏检地上生食，无备料永不派厨师搬料；全局 `any_bill` 导致给 1 台灶设工单后其余无工单灶/篝火全部停产。 |
| **P1-05** | `scripts/sim/job_board.gd:246, 265, 280, 450-452`<br>`scripts/ui/hud.gd:1127-1173` | **跨工作台原料死锁 + 双倍计数 + 工单 UI 残缺**：`count_item()` 已含 `e.inv`，再加 `e.inv` 致 `maintain` 提前停产与缺料误派；制皮架 `leather` / 灶台 `raw_meat` 不被搬出致锻炉制弩与熏制台每秒中止；工单 UI 写死 `"forever"`，缺失模式切换/排序/非暂停删除。 |
| **P1-06** | `scripts/sim/job_board.gd:314-328`<br>`scripts/ui/context_menu.gd:113-139, 164-171` | **储物区过滤与优先级对库内已有物资（含腐坏物）无效**：`_scan_haul()` 跳过所有已在 `stock_zones` 内的物品，调整过滤/优先级或食物变质成 `rotten` 永不搬走；且放有物品的储物格右键无法弹出过滤菜单。 |
| **P1-07** | `scripts/sim/caravan.gd:85-125, 165-178, 242-280`<br>`scripts/sim/world.gd:1920` | **远征商队必饿死 + 货物白丢 + 总督丢失 + 提前判负**：出发装粮 `6+4n` 未乘天数，抵达耗 `2*n*days`，所有 4–6 天远征及 4 人羽蛇圣地必缺粮掉血；归队未返还 `cargo`；总督远征后 `w.governor` 悬空不恢复；留守阵亡直接判负无视在外远征队。 |
| **P1-08** | `scripts/sim/factions.gd:117-133`<br>`scripts/sim/director.gd:181-187` | **外交与商人事件双断链**：`pick_raider_faction()` 无条件加入 `["serpent", 6]`，羽蛇部族升至同盟（+100）仍持续来袭；`director.gd:184` `elif r < 0.54` 吞掉 `trader_cut = 0.54`，研究 `x_diplo` 前自然商人概率为 0%。 |
| **P1-09** | `scripts/sim/animal_ai.gd:44-68`<br>`scripts/sim/world.gd:361-367, 449-451, 1961-1968` | **野生动物冻僵与选址/挤人失效**：鹿/火鸡逃跑一次后 `wander_cd = 1.0` 永不递减且从不游荡；动物可刷在 `block_cell` 树石上永久瘫痪；`find_nearby_passable()` 忽略 `block_cell`/`bld_cell`，建墙完工把人挤出格的逻辑永远返回原格成空操作。 |
| **P1-10** | `scripts/sim/pawn_ai.gd:376, 554-572, 1201-1236, 1420-1446, 2348-2356, 2461-2492`<br>`scripts/sim/job_board.gd:27-50, 330-342, 467` | **AI 阻塞与循环集群**：① `nav_fails["t0"]` 把全部灭火/播种/收割/捕鱼（`target==0`）连坐封禁 24s；② 吹箭伏击手卡死在围墙外、撤退袭击者卡在有树边格；③ 征召远程兵被墙遮挡视线与 `_melee_chase` 冲突定身；④ `_do_recreate`/`_do_chat` `goto` 缺 `return` 跨图 2 tick 结算；⑤ 剩 1 饲料驯化死循环；⑥ `_downed()` 远程占床阻救援 / 无床时救援原地抱放阻治疗；⑦ 13 个任务扫描器漏去重已认领任务。 |
| **P1-11** | `scripts/sim/world_ops.gd:31-36, 198-217, 406-431`<br>`scripts/sim/pawn_ai.gd:86, 98, 216-222, 2271-2282`<br>`scripts/sim/pawn.gd:224-247` | **床铺/征召/俘虏/商人持久化破坏**：① 重指派有人睡的床永久锁死 `bed_user`；② 不可达床穿墙瞬移，2 天商人/袭击者睡空床并永久锁死 `bed_owner`；③ 征召不释放 `goto_bed`/任务致士兵阵地睡倒；④ 逃跑中倒地袭击者与招降殖民者保留 `leaving=true` 永久不可点选；⑤ 读档丢 `order_cell` 冻死离场商人并永锁后续商队；⑥ 重铺地板直接删旧地板零返料。 |
| **P1-12** | `scripts/sim/world.gd:2629-2663`<br>`scripts/sim/world_ops.gd:22-42, 505-554` | **选优武器与指令校验缺陷**：`find_best_weapon_item()` 近处木棒压过远处火绳枪；`build`/`bury_here`/`_do_trade` 缺少键存在与类型校验，恶意或异常包可致主机崩溃或将尸体埋进床铺/篝火。 |

#### B. 多人联机同步与生命周期（4 组）

| ID | 精确位置 | 问题描述与影响 |
|---|---|---|
| **P1-13** | `scripts/sim/world_net.gd:118-145` | **客户端删除实体漏清索引与渲染层**：未调 `_untrack_entity`、未清 `dynamic_ids`、未推 `flora_changed`/`floor_changed` → 袭击结束后客户端永久循环战鼓 BGM、小地图鬼影永留、砍树/挖矿/拆地板客户端图块不消失、每帧遍历持续劣化。 |
| **P1-14** | `scripts/sim/world_net.gd:41, 51, 70, 156, 198-203, 368-395`<br>`scripts/sim/pawn.gd:174-185`<br>`scripts/sim/building.gd:33-63`<br>`scripts/sim/director.gd:88` | **客户端多项核心状态漏同步或延迟 60 秒**：① 招降俘虏不加入客户端 `w.colonists`；② 优先级 `pr4`/作息 `sch`/技能 `sk`/头衔 `ti` 仅 60s `full` 同步一次（暂停时永不同步）；③ `ending_id` 未同步致客户端恒显「归途已开」；④ `building.net_dict()` 漏发 `bu` 致 `bed_user` 每 0.25s 被清零；⑤ `farm_zones` 未清空、腐坏改 `item_id` 破坏 `item_index` 键、灌木结果/地板完工未推渲染队列、`Director._wildfire()` 漏设 `fires_dirty`。 |
| **P1-15** | `scripts/net/net_manager.gd:95-106, 318-325`<br>`scripts/main/main.gd:55-57` | **`Net.leave()` 不取消重连计时器 + `server_gone` 泄漏世界**：退回主菜单或开单人局 2 秒后被后台 `try_reconnect_now()` 劫持甚至摧毁新开主机房；`server_gone` 未调 `Session.client_drop()` 导致 `Session.world` 泄漏、主菜单按 ESC 弹局内暂停菜单、断线警报被吞。 |
| **P1-16** | `scripts/game/session.gd:41-58, 122-130, 283-312`<br>`scripts/ui/saves_window.gd:123-125` | **暂停结局卡住 + 客户端快照泄漏 + 副总督私自读档**：暂停下点「启程回国/自由城邦」不弹结算；主机读档重发快照时客户端未 `_drop_world()` 且不重置 `over_emitted`/`win_emitted`；副总督在存档窗可点「读取」在本地变成 `is_authority=true` 同时仍连着服务器。 |

#### C. 渲染、输入、UI、音频与质量门禁（6 组）

| ID | 精确位置 | 问题描述与影响 |
|---|---|---|
| **P1-17** | `scripts/render/game_view.gd:610-627`<br>`scripts/render/entity_node.gd:58-59` | **地板双绘覆盖区域与人物 + 陷阱 Y-Sort 偏移反向**：地板既画在 `FloorLayer` 又以 `ENode` 画在 `entity_layer`，盖住农田/储物区与格上半部人物/建筑；陷阱 `newpos.y += TILE * 0.45` 符号写反，使陷阱盖住踩踏者且向南错位半格。 |
| **P1-18** | `scripts/render/game_view.gd:245-257, 338-360`<br>`scripts/ui/hud.gd:160-165`<br>`scripts/main/main.gd:310-315, 411-419, 463-466` | **快捷键冲突、缺 `echo`/输入焦点保护与结局/ESC 流断链**：`P` 键被 `game_view` 截走导致地图标记死代码；`D` 键同时平移镜头和征召且缺 `not event.echo` 狂刷征召；聊天/筛选输入同步移镜头；关闭帝国抵达横幅后「自由城邦」结局永久无入口；ESC 不关子窗口且可在结算画面上弹暂停菜单。 |
| **P1-19** | `scripts/ui/intro.gd:39-95` | **开场剧情 `Intro` 跳过按钮失效、后台偷跑与裁切**：`_process()` 不检查 `visible` 与 `_done`，点「跳过」仅闪 1 帧即被重置回透明，且在主菜单停留 >10s 后剧情已播完；标题右偏、末段与按钮裁切出屏底。 |
| **P1-20** | `scripts/ui/hud.gd:138-140, 355-425`<br>`scripts/main/main.gd:245-264` | **底栏溢出 + 读档复用旧 HUD 残留 + 匿名闭包悬空**：底栏 4–6 名殖民者或联机即超 1600px 将变速按钮推出屏外；局内读档复用 `hud` 不关闭旧子窗口也不清缓存签名；`AppSettings.changed` 连接匿名 lambda 无 `_exit_tree()` 断连。 |
| **P1-21** | `scripts/game/audio.gd:35, 67, 71-135`<br>`scripts/game/settings.gd:97-100, 178-185` | **音频总线双重衰减、UI 静音死锁、切歌竞态与主菜单不静音**：子总线路由至 `Master` 又乘一次 `audio_master`，主音量按 `m²` 衰减（50% 仅剩 -12 dB）；关闭启动后无法重新开启 `audio_ui`；切歌未停旧 Tween 竞态回滚；退回主菜单雨声/战鼓不停止；`"build"` 音效从未播放。 |
| **P1-22** | `tests/save_compat_test.gd:55`<br>`tests/check_assets.gd:72-75`<br>`tests/net_test.gd:65-67,101-103`<br>`.github/workflows/ci.yml:49-66,114-129`<br>`tools/build_release.{ps1,sh}` | **测试「假绿」与 CI/构建配置缺陷**：v1 兼容测试误用 `"t"` 零剥离；资源检查误用不存在的 `drops`；联机测试假绿 Ping 且无 HUD；CI 漏跑 `pri_hud_test.gd`、未强制拦 stderr 泄漏、`release` 缺 `permissions: contents: write`；构建脚本先测后 `--import` 且漏 4 套测试、`build_release.sh` 在 macOS 因 `find -printf` 报错。 |

---

### 3.3 P2 级缺陷（逻辑瑕疵 / 局部同步与 UI 布局问题）

| 分类 | 精选核验清单（位置 + 核心问题） |
|---|---|
| **寻路与战斗** | ① `world.gd:648` `_path_weight(c)` 查 `bld_at` 而非 `floor_at`，铺路 0.72/0.85 权重为死代码；② `world.gd:411,1686` 野兽不可进 `bld_cell` 永不踩陷阱，而友好商人反踩陷阱；③ `world.gd:421,510` 未建成墙蓝图挡射击视线，站门口无法向外开火；④ `pawn_ai.gd:533,554` 征召兵受 18 格家园牵绳限制，徒手斜角（1.414 > 1.4）卡死无法出拳；⑤ `pawn_ai.gd:1854` 狩猎退回相邻格为死代码；⑥ `world.gd:1828,2494` 野火造成 `"blunt"` 伤而非 `"burn"` 且遍历 `colonists` 时删元素。 |
| **运营与医疗** | ① `world_rooms.gd:66-74` `is_cellar` 只查紧邻 4 格，3×3+ 石屋中心不算地窖；② `world.gd:100,1629` 不自动选初始研究目标，斥候/遗迹研究点直接丢弃；③ `world.gd:2082` `_bill_progress` 命中暂停/已满工单致后续同配方 `times` 工单无限运行；④ `job_board.gd:473` 避难模式不取消区外已有任务也不限制吃睡取料；⑤ `job_board.gd:341` 医疗忽略 `hp>=75%` 的流血/感染/疾病；⑥ `health.gd:278` 躯干残废安装「护眼罩」，包扎二次乘 `0.06` 过度减流血，义肢自愈到 100%；⑦ `world_ops.gd:517` `bury_here` 1 秒内被 `board.rescan()` 删除；⑧ `world.gd:1895` 死亡用 `release_for(target)` 误删全图 `target==0` 任务；⑨ `world_ops.gd:65,92,265,342,354` 储物/围栏可重叠、`stock_cfg` 泄漏、可驯化美洲豹、可狩猎家畜、`sched` 缺 `hour` 误改 0 点；⑩ `world.gd:885,2207` 邻格堆叠丢保鲜加权、已腐坏 `rotten` 仍可被吃掉。 |
| **联机与数据** | ① `net_manager.gd:207,220` `rpc_players` 先发信号后填表、同名「副总督」键碰撞、`color_of()` 客户端失效；② `net_manager.gd:239,338` `send_chat` 缺 `active` 守卫、`rpc_chat` 可伪造发言人；③ `world_net.gd:222` 中途加入重复最近事件、客户端日志无限增长；④ `world_io.gd:107` 读档未保存/恢复 RNG 状态；⑤ `caravan.gd:198` 伏击死亡循环判 `survivors.is_empty()` 导致首人存活后其余成员无敌。 |
| **UI 与渲染** | ① `main.gd:440` / `help_overlay.gd:103` / `trade_window.gd:27` 遮罩上 `CenterContainer` 默认 `MOUSE_FILTER_PASS` 致点空白无法关窗；② `colonist_window.gd:27,124,284` + `pawn.gd:125` 矩阵「种植/医疗」显示建造星级、收起按钮文字不变、24h 排班撑宽到 960px、预设无法重选「标准作息」；③ `faction_window`/`expedition_window`/`trade_window` 操作后不刷新；④ `game_view.gd:432` 取消工具未研究捕鱼狂报红字且不取消蓝图，区域清除键误清空安全区；⑤ `context_menu.gd:262` 右键装备武器忽略忙碌殖民者；⑥ `hud.gd:903` 选中袭击者/商人显示殖民者按钮与手术按钮；⑦ `hud.gd:127,295,693` 小地图盖住聊天窗、展开日志盖底栏、主菜单标题右偏、两份设置窗不同步、`ItemsWindow` 筛选污染食物天数、`TU.label()` 屏蔽 `tooltip_text`；⑧ `game_view.gd:294,451,593` 右键/ESC 退绘制遗留绿框预览、选集残留死 ID 隐藏存活者信息卡；⑨ `entity_node.gd:55,134,141` 睡眠透明度被覆盖、钢盔查错槽位、10 TPS 走路闪烁、每帧重设纹理区域。 |

### 3.4 P3 级问题、架构债与数据/资产一致性缺口

1. **巨石文件与拆分未尽**：`world.gd`（2,709 行）仍含生成、寻路、战斗、目标链、繁殖等混杂职责；原计划拆分的 `pawn_ai.gd`（2,497 行）至今未拆；`hud.gd`（1,382 行）集所有 HUD 逻辑于一身。
2. **数据与说明脱节**：
   - `ITEMS["relic"]`（古物）说明「商人愿意出高价」，却不在任何交易池、赠礼表、商队货表与 `wealth()` 中，实际零价值无法出售；
   - `work_clothes` / `leather_coat` 的 `rain` 字段、`ANIMALS[sp].meat/hides/hunt_work`、`campfire/stove.cook` 倍率、`CROPS[*].work` 均定义而未生效；
   - `main_menu.gd:13` 版本号仍为 `"1.2"`；`Session.play_secs` 新开局未归零；第 1 天统计快照因在生成殖民者前调用记录为 `pop: 0`；新生家畜 `temper` 未设为 `"docile"`；`pathfinding.gd:heur()` 对角启发公式系数少加 1；`Mode.HUNT` 框选只检左上角一格；`entity_node.gd` 炭火呼吸冻结、叠放物品数量角标重叠。
3. **美术资产占位**：12 种 Phase 2/3 新增物品与建筑仍复用旧精灵（如 `surgery_table` 借用炖菜餐桌、`sandbags` 借用木墙、`arrow_slit` 借用石墙、`stakes`/`caltrops` 借用陷阱、5 种护甲借用布/皮/铁块、`rotten` 借用兽皮、`relic` 借用黄金），易造成玩家视觉混淆。
4. **文档卫生**：`README.md` 目录树存在 `minimap.gd` 误列在 `scripts/sim/` 下与 `audio.gd` 重复两行的错误；`docs/PROGRESS_REPORT.md` 与现状审计结论需保持同步。

---

## 4. 更新后的未来版本演进路线图（v2.0.0-RC → v2.2）

### 4.1 路线图总览

```mermaid
flowchart LR
    A["Sprint A: v2.0.0-RC1 (1周) P0清零 + 真门禁 + 合入main"] --> B["Sprint B: v2.0.0-RC2 (1-2周) P1闭环 + 联机稳固"]
    B --> C["Sprint C: v2.0.0 正式版 (2-3周) Phase 4剩余8项 + 正式发版"]
    C --> D["Phase 5: v2.1 (3-4周) 架构收债 + 800ms性能 + 玩法深化"]
    D --> E["Phase 6: v2.2 (长期) 美术升级 + Mod生态 + 联机拓展"]
```

| 阶段 | 目标版本 | 预计周期 | 战略定位 | 核心交付与退出门槛 |
|---|---|---:|---|---|
| **Sprint A** | **v2.0.0-RC1** | 1 周 | 阻断止血与质量防线重建 | 清零全部 14 项 P0、修复 4 处假绿测试与 CI/构建脚本、合入 `main`，恢复单人/联机实机基本可玩 |
| **Sprint B** | **v2.0.0-RC2** | 1–2 周 | 核心体验闭环与联机稳固 | 清零全部 22 组 P1（战斗/护甲/医疗/工单/仓储/远征/外交/AI/联机增量/渲染输入音频），通过 30 日挂机与实机双人联机验收 |
| **Sprint C** | **v2.0.0 正式版** | 2–3 周 | Phase 4 完整收官与公开发布 | 完成 8 项剩余增强（Autotile、12 专属精灵、多分辨率与键位自定义、小地图拖动、主机房管理与 UDP 发现、丢包图标、JSON 数据外置 + Mod 叠加），打 `v2.0.0` Tag 发版 |
| **Phase 5** | **v2.1** | 3–4 周 | 架构收债、性能达标与深度补齐 | 拆解 `pawn_ai.gd`/`world.gd`/`hud.gd`；1000 tick 压回 `< 800 ms`；补齐牢房/囚床、医师执行手术、古物生态、温湿度保暖与世界地图节点事件 |
| **Phase 6** | **v2.2** | 长期 | 表现力跃迁与社区生态 | 可替换手绘像素与分层装备外观、深度帝国剧情线、公网联机中继/NAT 探索、官方 Mod 校验工具与文档 |

---

### 4.2 Sprint A（v2.0.0-RC1 · 1 周）：P0 清零、真门禁补齐与合入 `main`

**目标**：先解决一切「启动即崩 / 点了没用 / 玩几分钟卡死或毁档」的硬阻断，同时修好测试门禁的假绿漏洞，再把代码从 `fix/v1.2.1-p0-hotfix` 规范合入 `main`。

**核心任务清单**：
1. **UI 与输入 P0 清零（5 项）**：
   - 修复 `settings_window.gd` 滑杆 0 参回调（`P0-02`）；
   - 修复 `game_view.gd` 右键 `set_input_as_handled()` + `context_menu.gd` 点击区外再关闭（`P0-03`）；
   - 修复 `hud.gd` `_center_top()` 改为 offset/居中容器（`P0-04`）；
   - 调整 `HUD`（`layer 10`）与 `Main` 模态层（`layer 20`）渲染顺序（`P0-05`）；
   - 重写 `tech_tree_canvas.gd` 同深度多节点分行布局与倒序命中（`P0-06`）；
   - 修复 `saves_window.gd` 读 `SLOT_AUTO` 前不自毁覆盖（`P0-07`）。
2. **联机 P0 清零（2 项）**：
   - 修复 `net_manager.gd` `latency_ms()` 使用 `ENetMultiplayerPeer.get_peer()` 与 `PackedInt32Array`（`P0-01`）；
   - 修复重连失败触发 `server_gone` 并走 `Session.client_drop()` 干净退回主菜单（`P0-08`）。
3. **仿真核心 P0 清零（6 项）**：
   - 修复 `_burner_ai()` 严格校验目标为可燃建筑（`P0-09`）；
   - `finish_construct()` 完工后刷新 `_regions_mark_dirty()`（`P0-10`）；
   - 为 `faction != 0` 建立门不可通行寻路图 `_astar_hostile`（`P0-11`）；
   - 修复睡眠惊醒死循环（`P0-12`）；
   - 统一 `carrying_pawn` 安全释放与防绑架兜底（`P0-13`）；
   - 修复 `smoked_meat` 生食白名单防刷炖菜，修复 `finish_work(p, "hunt")` 技能键（`P0-14`）。
4. **门禁修真与分支收口**：
   - 修复 `save_compat_test.gd`（`"et"` + 真裸 v1 样例）、`check_assets.gd`（真实字段全检）、`net_test.gd`（真实远程 Ping/光标校验 + 挂 HUD 冒烟校验 `latency_ms()`）；
   - 修复 `.github/workflows/ci.yml`（加入 `pri_hud_test.gd`、强制解析 stderr 零泄漏/零 `SCRIPT ERROR`、补 `release` `permissions: contents: write`）与 `tools/build_release.{ps1,sh}`（先 `--import` 再跑全套测试，消除 macOS `find -printf`）；
   - 将 `fix/v1.2.1-p0-hotfix` 经 PR 审核合入 `main`，统一 `main_menu.gd` 版本号为 `"2.0.0-rc1"`。

**量化验收标准（KPI）**：
- 14 项 P0 缺陷全部配备最小复现自动化回归用例且 100% 通过；
- CI 全部 8 个测试脚本 + stderr 零错误零泄漏检查绿灯；
- 带 HUD 双进程实机联机连续运行 5 分钟零崩溃、右键菜单与 6 个设置滑杆实机操作全部生效。

---

### 4.3 Sprint B（v2.0.0-RC2 · 1–2 周）：P1 玩法闭环、联机同步与体验稳固

**目标**：彻底解决 22 组 P1 及高影响 P2 缺陷，让 Phase 1–4 已承诺的每一条玩法链条从头到尾真正打通、无数值失效、无联机幽灵状态。

**核心任务清单**：
1. **战斗、健康与城防闭环（`P1-01` ~ `P1-03`, `P1-09` ~ `P1-12`）**：
   - 武器/护甲拾取改为 `take_from_item(it, 1)`，修好 `find_best_weapon_item()`；
   - 护甲映射 `"gunshot"`/`"arrow"` → `"pierce"`，重做 `Health` 感染生长与 `p.immunity` 竞赛曲线、平衡流血/疾病掉血与日常回血（倒地袭击者不自动满血）、医疗扫描纳入流血/感染/疾病、躯干不装眼罩；
   - 修复野兽踩陷阱（`animal_can_enter` 放行陷阱/尖桩阵，陷阱豁免商人）、蓝图不挡视线、站门口可射击、吹箭手遇墙改破门、征召远程绕墙与解除 18 格牵绳、鹿/火鸡逃跑恢复与动物刷点避开 `block_cell`、`find_nearby_passable` 避开阻挡。
2. **工单、仓储、外交、远征与 AI 稳固（`P1-04` ~ `P1-08`, `P1-10` ~ `P1-11`）**：
   - 灶台工单按单台独立判定并补地上生食检测；修复跨工作台原料（搬运/取料支持读建筑库存或允许搬出中间原料）与双倍计数；工单 UI 补齐模式切换（持续/维持/次数）、上下排序与直接删除；
   - 储物扫描支持按过滤与优先级重搬运（腐坏物自动迁出食物库），有物品储物格右键同样展示储物区设置；修复 `is_cellar` 检查整间封闭石屋；
   - 远征出发口粮按 `days` 缩放、归队退还剩余 `cargo`、恢复 `w.governor`、有在外远征队不判负、修正伏击伤亡循环；
   - 羽蛇部族关系 ≥ -30（中立/友善/同盟）退出袭击池；修复 `director.gd` 自然商人概率；恢复 `relic` 交易/赠礼/财富价值；
   - 修复 `nav_fails` 键区分格子坐标（不再全塞 `"t0"`）、补全任务扫描去重、修复 `_do_recreate` / `_do_chat` / `_do_tame` / 床位重指派 / 征召清 `goto_bed` / 逃兵招降清 `leaving` / 商人读档保存 `order_cell` / `world.gd:_path_weight` 查 `floor_at` / 自动选初始研究目标。
3. **联机同步与渲染/UI/音频全面打磨（`P1-13` ~ `P1-21`）**：
   - `world_net.gd` 删除分支补 `_untrack_entity` + `dynamic_ids.erase` + `flora_changed`/`floor_changed`；增量同步补 `ending_id`、`bed_user`、招降入 `colonists`、改优先级/作息即时 `new_net_ids`、清空 `farm_zones`、腐坏重建 `item_index` 键、`Director._wildfire` 标 `fires_dirty`；
   - `Net.leave()` 清重连计时器；暂停下允许结算结局；`start_client_from_snapshot()` 先 `_drop_world()` 并重置状态；禁止副总督本地读档；
   - 地板不再建 `ENode`（彻底消除双绘）；修正陷阱 Y-Sort 方向；解绑快捷键冲突（`C` 人物管理 / `G` 或 `Alt+左键` 地图标记 / `R` 征召或独立键，补 `not event.echo` 与 `LineEdit` 焦点屏蔽）；
   - 修复底栏（殖民者列表加横向滚动或紧凑模式）、小地图与聊天窗防重叠、日志向上生长、ESC 关闭顶层窗口且在结算画面禁用、ESC 补「自由城邦」入口、`Intro` 修复跳过与可见判断、点遮罩关闭浮窗、`faction/expedition/trade` 刷新、矩阵技能映射修正；
   - 修复音频主音量单次衰减、`set_ui_sfx` 同步总线、BGM 切歌 Kill 旧 Tween、退菜单停环境音并回和平曲、接入 `"build"` 建造音效。

**量化验收标准（KPI）**：
- 全套无头 30 游戏日压力挂机测试（4 群系 × 3 难度）零崩溃、零卡死、零永久失踪/绑架实体；
- 实机 2–3 人联机完整跑通 3 游戏日（含建造/砍树/铺地板/改优先级/袭击/招降/断线重连/主机读档/通关结局）两端状态 100% 一致；
- 1600×900 与 1280×720 下主菜单、Intro、选人、HUD、全部 10 个子窗口零截断零遮挡。

---

### 4.4 Sprint C（v2.0.0 正式版 · 2–3 周）：Phase 4 遗留增强项收尾与正式发版

**目标**：交付原 Phase 4 清单尚未动工的 **8 项正式版体验增强**，达成可对外公开发布的 `v2.0.0` 正式版标准。

**核心功能交付**：
1. **视觉与美术收尾（条目 1 + 占位精灵清理）**：
   - **地形/墙体 Autotile 自动过渡**：在 `gen_assets.py` 扩展边缘过渡与 16 态墙体拼接图块，接入 `TileMapLayer` 消除方形硬接缝；
   - **补齐 12 种专属像素精灵**：为 5 种护甲、`surgery_table`、`sandbags`、`stakes`、`arrow_slit`、`caltrops`、`rotten`、`relic` 绘制独立辨识度图块，修复 `entity_node.gd` 睡眠透明度/钢盔色调/平滑走路与叠放数量角标。
2. **多分辨率、键位与地图交互（条目 2、3、4）**：
   - **1280×720 ～ 4K / 超宽屏自适应**：系统审计全部浮窗、顶/底栏、小地图、聊天窗锚点与缩放边界，加入自动化分辨率布局断言；
   - **键位自定义**：在 `AppSettings` 持久化快捷键映射表，设置窗口新增「键位」分组并支持冲突检测与一键恢复默认；
   - **小地图拖动跳转 & 世界空间标记**：支持小地图左键按住拖移镜头，同时在 `game_view` 世界空间绘制 3 秒脉冲标记圈与队友视角框。
3. **局域网联机开房闭环（条目 5、6、7）**：
   - **主机房管理**：支持设置房间密码（握手校验）、房主踢人、暂停/变速权限锁定（仅总督或全员共治）；
   - **局域网 UDP 广播房间发现**：主机定时广播房名/版本/人数/天数，加入页自动列出局域网房间免手输 IP；
   - **网络健康可观测性**：修复并完善 RTT 延迟与丢包率（`PEER_PACKET_LOSS`）颜色分级图标（绿/黄/红）。
4. **数据外置与轻量 Mod 叠加（条目 8）**：
   - 将 `defs.gd` 核心定义导出至 `res://data/*.json`（物品/武器/护甲/建筑/配方/作物/科技/动物/群系/难度），启动时加载并扫描 `user://mods/<mod_id>/data/*.json` 做深合并覆盖与前置 schema 校验；
   - `tests/check_assets.gd` 升级为校验外置 JSON 与 Mod 叠加样例。
5. **正式发版**：更新 `README.md` / `CHANGELOG.md` / `docs/PROGRESS_REPORT.md`，在 `main` 打 `v2.0.0` 标签由 GitHub Actions CI 自动产出 Windows / Linux 发布包。

---

### 4.5 Phase 5（v2.1 · 3–4 周）：架构收债、性能达标与玩法深化

**目标**：消化快速迭代留下的架构债与性能缺口，把已搭出雏形的医疗/外交/远征推进到更耐玩的中后期深度。

1. **巨石模块收债拆解**：
   - `scripts/sim/pawn_ai.gd`（2,497 行）→ 拆为 `scripts/sim/ai/`（`pawn_ai.gd` 路由、`pawn_needs.gd`、`pawn_combat.gd`、`pawn_social.gd`、`pawn_jobs_prod.gd`、`pawn_jobs_care.gd`、`hostile_ai.gd`），单文件控在 `< 500 行`；
   - `scripts/sim/world.gd`（2,709 行）→ 拆出 `world_gen.gd`（地图与群系生成）、`world_combat.gd`（命中/伤害/陷阱/死亡）；
   - `scripts/ui/hud.gd`（1,382 行）→ 拆出 `hud_info_card.gd`、`hud_bottom_bar.gd`、`hud_popups.gd`。
2. **仿真性能压回 `< 800 ms` KPI**：
   - `bench_perf.gd` 144×144 地图 1000 tick 从当前 `1,339 ms` 优化至 `< 800 ms`（局部增量更新 `AStarGrid2D` 替代整图 20,736 格重建、房间泛洪缓存、按需扫描替代每秒全图重扫）。
3. **中后期模拟深度补齐**：
   - **真实牢房与囚床**：指定囚床与封闭牢房，由殖民者把倒地俘虏押入牢房并按日劝降/喂食/释放；
   - **医师执行外科手术**：将瞬时手术按钮升级为真实任务（伤员上手术台 + 医师携带材料/药剂施工）；
   - **温湿度与衣物防雨/保暖**：实装 `work_clothes`/`leather_coat` 的 `rain` 防雨与云雾高地保暖/防寒需求；
   - **世界大地图可视化与分支叙事事件**：为远征系统增加可视化大地图节点连线视图、驮畜挂载（驯化家鹿/野猪扩充负重）及遗迹多选分支事件。

---

### 4.6 Phase 6（v2.2 · 长期演进）：美术升级、Mod 生态与联机拓展

1. **视觉与美术规范化升级**：在保留 `gen_assets.py` 程序化兜底的基础上，引入外部 PNG 覆盖目录与角色分层拼装（身体/肤色/头发/服饰/头盔/手持武器独立图层），支持手绘像素美术无缝替换。
2. **内容与叙事扩展**：扩充内陆黄金帝国交互任务链（朝贡/使节/军团试探）、季节特殊灾害（飓风/蝗灾/疫病）、更多殖民者情感关系（师徒/配偶/纪念碑）。
3. **Mod 与联机生态**：提供 Mod 校验 CLI、示例 Mod 模板与文档；调研公网联机体验（UPnP / 中继服务器 / 联机大厅邀请码）。

---

## 5. 升级版质量保障体系与工程规范

### 5.1 防「假绿」自动化测试金字塔

为防止 v2.0.0 阶段「全部测试绿灯但实机多个核心功能崩溃/不可用」的问题再次发生，门禁必须升级为 **8 层真验收**：

| 测试层级 | 脚本路径 | 耗时上限 | 新增强制约束 |
|---|---|---:|---|
| **1. 静态与资源校验** | `tests/check_assets.gd` | < 3s | 修复 `ANIMALS` 校验，补全 `ANIMAL_OUTPUT`/`TERRAIN_TILES`/`BUILD_MENU`/作物与特效精灵/JSON schema 校验 |
| **2. 存档兼容（真剥离）** | `tests/save_compat_test.gd` | < 5s | 修复 `"et"` 键名确保真正剥离全部 v2 实体字段；新增真实裸 v1 样例与运行中远征/离场商人/读档 RNG 连续性回归 |
| **3. 仿真核心单测** | `tests/run_unit_tests.gd` | < 15s | 补齐本次 14 项 P0 + 12 组仿真 P1 最小回归用例（含纵火瞄人、完工 A*、撞门破墙、护甲防枪箭、灶台/跨台工单、远征口粮等） |
| **4. 主集成回归** | `tests/run_tests.gd` | < 90s | 覆盖完整玩法链；补 30 游戏日多群系无头挂机稳定性测试（每周/发版前跑） |
| **5. UI 交互与布局冒烟** | `tests/smoke_ui_test.gd` + `tests/pri_hud_test.gd` | < 15s | 改为通过真实 `InputEvent` 测试右键菜单、设置滑杆拖动、`Intro` 跳过、`ESC` 层级；硬断言科技树 18 节点互不重叠、顶/底栏在 1280×720 与 1600×900 下不越界不重叠；**CI 脚本解析 stderr 含 `leaked`/`SCRIPT ERROR`/`Parse Error` 直接退出码 1** |
| **6. 带 HUD 双进程联机测试** | `tests/net_test.gd` | < 30s | 客户端/主机挂载轻量 HUD 调用 `Net.latency_ms()`；验证远程 Ping 投递（剔除本地自写）、客户端砍树/拆地板/招降/改优先级/断线退菜单全链路 |
| **7. 性能基准** | `tests/bench_perf.gd` | < 15s | Sprint C 维持 `< 1500 ms`、Phase 5 收紧至 `< 800 ms`；增量均值 `< 8 KB` |
| **8. 导出构建验证** | `.github/workflows/ci.yml` + `tools/build_release.{ps1,sh}` | < 5m | 统一先 `--import` 再跑全部 8 项测试，再导出 Windows/Linux；补 `release` `contents: write` 权限；兼容 macOS BSD `find` |

### 5.2 分支治理、发版流程与风险预案

1. **分支与合并规范**：
   - `main` 始终保持可编译、全门禁通过、随时可演示状态；严禁在 `fix/*` 单一分支上长期累积跨版本特性；
   - Sprint A 首要工程动作：将 `fix/v1.2.1-p0-hotfix` 清零 P0 后合并回 `main`，后续按 `fix/v2.0-rc2-*`、`feat/v2.0-autotile`、`feat/v2.0-mods` 等短周期分支小步合并。
2. **核心风险与缓解**：
   - **风险 1：修 P0/P1 寻路与 AI 时引发旧测试行为漂移** → 为每项修复先写最小失败复现单测，改动后即刻跑 `run_unit_tests.gd` + `run_tests.gd` 双验；
   - **风险 2：联机全字段同步导致增量包体反弹超 8 KB** → 优先级/作息/技能/招降仅在变更时设 `w.new_net_ids[p.id] = true` 单包触发全量字段，稳态维持 3–5 KB；`history` 改为仅跨日增量同步而非每 0.25s 全量重发；
   - **风险 3：健康感染/流血重平衡后前期暴毙** → 将感染增速、出血倍率与难度剧本 `DIFFICULTIES.disease` 绑定，通过 30 日无头挂机统计不同难度下的殖民者存活率校准曲线。

---

> **建议的立刻行动项（Next 48 Hours — Sprint A 启动）**：
> 1. **优先止血 6 项实机秒现 P0**：`Net.latency_ms()`（`P0-01`）、设置滑杆签名（`P0-02`）、右键菜单事件吞噬（`P0-03`）、`_center_top()` 居中（`P0-04`）、`HUD` 与 `ui_layer` 层级倒置（`P0-05`）、自动存档读取自毁（`P0-07`）——改动极小、半天即可全部落盘并立竿见影恢复实机可用性；
> 2. **紧接着攻克 6 项仿真与画布 P0**：科技树布局防重叠（`P0-06`）、重连退菜单（`P0-08`）、纵火工兵防崩（`P0-09`）、完工刷 A* + 袭击者独立门寻路（`P0-10`/`P0-11`）、睡眠惊醒死循环 + 救援防绑架 + 熏肉/捕鱼漏洞（`P0-12`~`P0-14`）；
> 3. **同步补真测试与合入 `main`**：修好 4 处假绿测试与 CI/构建脚本，全套门禁绿灯后合并 `fix/v1.2.1-p0-hotfix` → `main` 并打 `v2.0.0-rc1` 里程碑标签。
---

## 6. Phase 5 执行记录（2026-12-07，v2.1.0）

> 本节记录第 4.5 节 Phase 5 的实施结果。第 1–5 节保留审计当时的判断与 Sprint A–C 计划，作为历史基线。

| Phase 5 条目 | 状态 | 落地内容与证据 |
|---|---|---|
| 巨石模块收债拆解 | 🟡 部分完成 | `pawn_ai.gd`（2,562 行）→ `scripts/sim/ai/` 9 个模块（全部 < 500 行，最大 436：路由/需求/移动/战斗/社交/生产/制作/照料/医疗/敌对）；`world.gd` 拆出 `world_gen.gd`（地图与群系生成）、`world_combat.gd`（命中/伤害/陷阱/死亡）、`world_prison.gd`/`world_events.gd`/`world_medical.gd`（牢房/分支事件/外科手术），3,159 → 2,959 行；`hud.gd`（1,520 行）拆为 `hud_info_card.gd` / `hud_bottom_bar.gd` / `hud_popups.gd`（474/407/299 行），本体 502 行仅保留入口与薄委托 |
| 仿真性能压回 < 800 ms | ✅ 达成 | 144×144 / 1000 tick：**1,522.8 ms → 467.6 ms**；`tests/bench_perf.gd` 门禁由 < 2000 ms 收紧为硬性 < 800 ms；新增 `tests/perf_profile.gd` 分阶段剖析（通行掩码泛洪 / A* 权重缓存 / 地面物资索引 / 工单去重索引 / 成熟灌木索引） |
| 真实牢房与囚床 | ✅ | 封闭房间（墙/门围合，门视为看守入口）里的床可设为囚床；`escort` 工单由殖民者把倒地俘虏押入牢房；每日喂食（炖菜）与劝降（成功归化）；牢房不封闭则越狱；随时可放走；囚床/俘虏/押送令随存档与联机增量同步；9 项回归 |
| 医师执行外科手术 | ✅ | `surgery` 指令改为排队；医师到手术台 → 取材料（随身携带优先，其次仓库）→ 把伤员扶上手术台 → 施工 6 秒 → 安装义肢；HUD 显示「已排定手术，等待医师…」；6 项回归 |
| 温湿度与衣物防雨/保暖 | ✅（先行） | v2.0.x 收尾已落地：`warmth`/`rain_protection`/`is_sheltered`、雨天心情按防雨系数衰减且室内豁免、寒冷可被保暖衣物抵消；7 项回归 |
| 世界大地图可视化与分支叙事 | ✅ | `world_map_window.gd`：5 个目的地节点 + 连线 + 在途远征队 ▲ 位置 + 详情（跳转详细派遣）；失落遗迹三选一分支抉择（祭坛/谨慎/撤退，影响战利品/研究点/负伤，一天未选自动稳妥结算，事件表随快照同步）；驮畜负重（成年驯化家鹿/野猪每头 +4 货物容量与归途 +1 主战利品）；12 项回归 |

**门禁实测（2026-12-07，Godot 4.7.2 headless）**：单测 277、UI 回归 75、主回归 268、存档兼容 375、资源校验 640、联机增量 31、稳定性 82、性能基准 4/4（**467.6 ms**），全部通过。

**Phase 5 剩余（转入 v2.1.x）**：发版前跑一次 full 30 日挂机（`stability_test.gd -- full`）；随后进入 Phase 6（v2.2）美术覆盖与 Mod 生态。

---

## 7. Phase 6 执行记录（v2.2.0，已完成可落地部分）

| Phase 6 条目 | 状态 | 说明 |
|---|---|---|
| Mod 校验 CLI + 示例模板 + 文档 | ✅ | `scripts/data/mod_tools.gd` + `tools/mod_cli.gd`（validate/--refs/list/template/clean）+ `docs/MODDING.md`；`tools/run_tests.sh` 增加 Mod 门禁，单测 9 项 |
| 可替换手绘像素与分层装备外观 | ✅ | 外部 PNG 覆盖目录（`sprite_override.gd`，殖民者/动物/物品/建筑/特效/建造图标全部可替换）+ 角色分层拼装（`gen_assets.py` 新增 19 张分层素材、`pawn_look.gd` 图层解析、`entity_node.gd` body→clothes→head→hair→hat 叠放并支持逐层覆盖）；`docs/ART_OVERRIDE.md` 说明；门禁 659 项资源检查 + 10 项分层回归 |
| 情感羁绊（师徒/配偶/纪念碑） | ✅ | 伴侣（好感≥85 + 心情≥55 每日概率）、师徒（技能差 + 好感 + 工作/成长加成）、纪念碑建筑（落成与悼念心情）；字段随存档与全量同步，死亡自动断链；单测 11 项 |
| 帝国剧情线与季节灾害 | ✅ | `story.gd` 三幕帝国主线（使节/朝贡/军团，复用分支抉择，含超时兜底与存档同步）+ 季节灾害（飓风/蝗灾/瘟疫，新疾病「瘟疫」）；单测新增 21 项 |
| 公网联机（中继/NAT） | ✅ 调研完成 | `docs/RESEARCH_PUBLIC_NET.md` 对比 UPnP / UDP 打洞 / 自建中继 / 平台大厅，给出渐进路线与五项工程待办；本版不引入公网代码，v2.3 落地中继原型 |

---

## 8. 版本收口（v2.2.0）

- 版本号：`project.godot` 与主菜单统一为 `2.2.0`。
- 门禁：资源 665、存档 375、单测 335、联机增量 31、UI 回归 75、主回归 268、冒烟 / 优先级 HUD、性能 4/4（1000 tick **521.3 ms**）、挂机稳定性（quick 83 项 / 61.8s；full **95 项 / 1230.9s**，12 组合全部跑满 30 天、终局人口 3–9、stderr 零脚本错误）。
- 挂机验收口径：full 30 日 soak **关闭袭击**（并给 60 份口粮、灶台、第二张床与 4×4 木薯田，保证有真实的生产-消耗-腐败循环；必须跑满 30 天）；v2.3 功能（装饰/羁绊/灾害/图集覆盖/联机）后复跑：95 项 / 1071.5s / 12 组合全部跑满 31 天（无人操作的殖民地无法补充兵员，袭击规模随天数成长会提前清空人口，测不到季节/繁殖/腐败/历史等长局系统）；quick 3 日仍保留袭击，战斗与袭击路径由 `run_tests` / `net_test` 专项覆盖。
- 发布材料：`CHANGELOG.md`（v2.2.0 段）、`docs/PROGRESS_REPORT.md`（Phase 6 交付明细与门禁实测）、`docs/MODDING.md`、`docs/ART_OVERRIDE.md`、`docs/RESEARCH_PUBLIC_NET.md`。

---

## 9. v2.3 迭代记录（进行中）

| 条目 | 状态 | 说明 |
|---|---|---|
| 整张图集替换（地形/地板） | ✅ | `sprite_override` 支持 `atlas.png` 整体替换（尺寸校验），`game_view.resolve_atlas()` 统一供 TileMap 与实体使用；文档与门禁同步 |
| 牢房与俘虏管理 UI | ✅ | 人物管理窗口新增牢房区（在押/空床统计、劝降/放走、空态引导）；UI 回归 3 项 |
| 公网联机（UPnP 自动端口映射） | ✅ | `public_net.gd`：后台线程发现网关、添加 UDP 映射、读取公网地址；主机面板勾选/进度/复制地址；离开自动删映射；失败给出手动转发指引 |
| 装饰建筑与氛围 | ✅ | 花坛/图腾柱/石喷泉（1/2/3 点 decor），半径 6 内累计上限 6，心情目标最多 +3 |
| 专用服务器（无头联机） | ✅ | `tools/dedicated_server.gd`（开房/新局或读档/自动存档/定时退出/可选 UPnP）+ 冒烟客户端 + `docs/DEDICATED_SERVER.md` + CI 门禁 |
| 联机地址簿与人数上限 | ✅ | 最近加入（去重置顶/一键填入/清除/粘贴 ip:port）；专用服 `--max-clients 1-3` |
| 公网联机自建中继 | ⛔ 结论：需引擎级 UDP 转发 | 纯 GDScript 无法让主机在 ENet 端口上向中继出站；以「UPnP + 专用服务器」覆盖公网场景（见 RESEARCH_PUBLIC_NET §三·五） |

---

## 10. 版本收口（v2.3.0）

- 版本号：`project.godot` 与主菜单统一为 `2.3.0`；Mod 模板 `game_version` 同步 `2.3.0`。
- 交付：整张图集覆盖（地形/地板）、牢房与俘虏管理 UI、UPnP 公网联机与公网地址展示、装饰建筑与氛围、
  无头专用服务器（自动存档/读档）、联机地址簿与 `--max-clients`、透明中继的引擎约束结论。
- 门禁：资源 682、单测 379、UI 81、主回归 268、存档 375、联机 31、性能 4/4（1000 tick 521.3 ms）、
  full 30 日挂机 95 项 / 1071.5s（12 组合全部跑满，终局人口 3–9）。
- 发布材料：`CHANGELOG.md`（v2.3.0 段）、`docs/PROGRESS_REPORT.md`、`docs/DEDICATED_SERVER.md`、
  `docs/ART_OVERRIDE.md`、`docs/RESEARCH_PUBLIC_NET.md`。

## 11. v2.4 展望

1. 内容：新食谱/科技/随机事件、更多装饰类别与房间氛围组合。
2. 表现：医师手术动画、俘虏押送/越狱的更多交互、世界地图地形化。
3. 联机运维：专用服务器远程状态查询/只读面板、Mod 示例包、公网长局验收。

## 12. v2.4 迭代记录（已完成）

| 条目 | 状态 | 说明 |
|---|---|---|
| 随机事件扩展（温泉/陨石/逃兵） | ✅ | 小事件池 6 → 9 类，权重重新分配；单测 5 项 |
| 烤炉与主食（食谱扩展） | ✅ | 科技「烘烤技艺」解锁建筑「烤炉」+ 配方「烤玉米饼」「鲜鱼汤」（营养/耐放/出锅心情），图集 170 键，外置数据同步；单测 10 项 |
| 俘虏交互（审讯/赎金/喂食） | ✅ | 审讯换研究点（每日冷却、博学影响成功率）、赎金按战力收金放人、新主食可用于喂食；UI 两按钮；单测 8 项 |
| 更多科技扩展 | ⏳ 下一步 | 评估新科技与效果接线 |
| 世界地图地形化 | ✅ | `world_map_window` 按真实地形采样羊皮纸色块底图（130×64 → 780×380），UI 回归 1 项 |
| 表现细节（手术动画/俘虏交互） | 🟡 俘虏交互已完成，手术动画待做 | 见第 11 节展望 |
| 新系统顾问引导 | ✅ | 烤炉/审讯/装饰三条提示，主回归 3 项 |
| 服务器状态查询 | ✅ | 查询端口（游戏端口 +10）+ CLI + 主菜单按钮；CI 查询断言；单测 8 项 |

---

## 13. 版本收口（v2.4.0）

- 版本号：`project.godot` 与主菜单统一为 `2.4.0`；Mod 模板 `game_version` 同步 `2.4.0`。
- 交付：随机事件扩展（温泉/陨石/逃兵）、烘烤技艺 + 烤炉 + 两种主食、俘虏审讯/赎金/新主食喂食、
  世界大地图地形底图、新系统顾问引导、专用服务器状态查询（UDP + CLI + 主菜单按钮）。
- 门禁：资源 711、单测 410、UI 83、主回归 271、存档 375、联机 31、性能 4/4；
  full 30 日挂机 **96 项 / 1012.9s**（v2.4 后复跑，12 组合全部跑满 31 天、终局人口 3–9）。
- 发布材料：`CHANGELOG.md`（v2.4.0 段）、`docs/PROGRESS_REPORT.md`、`docs/DEDICATED_SERVER.md`（含状态查询）、
  `docs/ART_OVERRIDE.md`、`docs/RESEARCH_PUBLIC_NET.md`、`docs/MODDING.md`。

## 14. v2.5 展望

1. 内容：更多食谱/科技/随机事件、装饰类别与房间氛围组合。
2. 表现：医师手术动画、俘虏押送/越狱交互、世界地图动态事件标记。
3. 运维：专用服务器只读管理面板、Mod 示例包、公网长局稳定性验收。

## 15. v2.5 迭代记录（已完成）

| 条目 | 状态 | 说明 |
|---|---|---|
| 随包示例 Mod | ✅ | `samples/mod_sample/`（清单 + 2 物品 + 1 配方 + 1 科技 + 2 处覆盖），自带 README；`check_assets` + 单测覆盖安装/卸载 |
| 专用服务器只读监控面板 | ✅ | 查询回复 + 食物/心情/科技/敌对/最近事件；`server_panel.gd` 定时打印或 `--once`；CI 断言；单测 3 项 |
| 新作物红薯 | ✅ | 2.2 天成熟/7 个/45 营养/耐放 18 天；阶段与物品图块，单测 4 项 |
| 手术动画与押送交互 | ⏳ 下一步 | 表现层 |

---

## 16. 版本收口（v2.5.0）

- 版本号：`project.godot` 与主菜单统一为 `2.5.0`；Mod 模板 `game_version` 同步 `2.5.0`。
- 交付：随包示例 Mod（`samples/mod_sample`，新增 4 条/覆盖 2 条）、专用服务器只读监控面板
  （查询字段 + `server_panel.gd`）、新作物红薯（含阶段与物品图块）。
- 门禁：资源 721（图集 174 键）、单测 426、UI 83、主回归 271、存档 375、联机 31、性能 4/4；
  full 30 日挂机 96 项 / 1012.9s（v2.4 后复跑，12 组合全部跑满）。
- 发布材料：`CHANGELOG.md`（v2.5.0 段）、`docs/PROGRESS_REPORT.md`、`samples/mod_sample/README.md`、
  `docs/MODDING.md`、`docs/DEDICATED_SERVER.md`。

## 17. v2.6 展望

1. 内容：更多食谱/科技/随机事件、装饰类别与房间氛围组合。
2. 表现：医师手术动画、俘虏押送/越狱交互、动态事件标记。
3. 运维：专用服务器只读 Web/日志镜像、公网长局与断线重连验收。

## 18. v2.6 迭代记录（已完成）

| 条目 | 状态 | 说明 |
|---|---|---|
| 房间氛围 | ✅ | 装饰 + 地板 + 夜间照明 → 0–3 级；心情加成（缓存 4 秒）；信息卡显示；单测 7 项 |
| 世界地图动态态势 | ✅ | 顶部态势条（袭击/帝国来信/遗迹抉择/远征队）+ 节点高亮；UI 回归 4 项 |
| 编织地毯/部落旗帜 | ✅ | 两件装饰建筑（装饰 1/2），图集 176 键，单测 4 项 |
| 手术动画/押送交互 | ⏳ 下一步 | 表现层，视时间安排 |

---

## 19. 版本收口（v2.6.0）

- 版本号：`project.godot` 与主菜单统一为 `2.6.0`；Mod 模板 `game_version` 同步 `2.6.0`。
- 交付：房间氛围（装饰/地板/照明 → 0–3 级心情加成 + 信息卡显示）、世界地图动态态势条与节点高亮、
  新装饰「编织地毯」「部落旗帜」。
- 门禁：资源 732（图集 176 键）、单测 437、UI 87、主回归 271、存档 375、联机 31、性能 4/4；
  full 30 日挂机沿用 v2.5 口径（96 项 / 1012.9s），v2.6 未改 tick 主循环。
- 发布材料：`CHANGELOG.md`（v2.6.0 段）、`docs/PROGRESS_REPORT.md`。

## 20. v2.7 展望

1. 表现：医师手术动画、俘虏押送/越狱交互、动态事件标记扩展。
2. 内容：更多食谱/科技/随机事件与装饰组合。
3. 运维：专用服务器只读 Web/日志镜像、公网长局与断线重连验收。

---

## 21. 收尾（v2.6.0，2026-12-08）

本规划内的 Sprint A/B/C、Phase 4、Phase 5、Phase 6 条目已全部完成或给出明确结论（公网透明中继受引擎约束，已用
UPnP + 专用服务器覆盖）。最终交付清单、质量证据、运行方式、已知限制与交接提示汇总在
[DELIVERY_SUMMARY.md](DELIVERY_SUMMARY.md)；过程数据见 [PROGRESS_REPORT.md](PROGRESS_REPORT.md)。

- 最新版本 / Tag：`v2.6.0`
- 门禁：资源 732、单测 437、UI 87、主回归 271、存档 375、联机 31、性能 4/4、挂机 quick 83 / full 96
- 后续迭代（非本次收尾范围）：手术动画、俘虏押送表现、更多内容/装饰、服务器只读 Web 面板、透明中继立项。

---

## 22. v2.7 迭代记录（已完成，2026-12-08）

> 对应第 21 节列出的「后续迭代」清单：除透明中继（需 GDExtension/第三方中继，维持
> `docs/RESEARCH_PUBLIC_NET.md` 的结论）外，其余条目本轮全部落地。

| 条目 | 状态 | 说明 |
|---|---|---|
| 医师手术动画 | ✅ | 器械就位闪光 + 每秒手术脉冲（带 0–1 进度弧）+ 完成绿色十字；气泡「🔪 / ✚」；`surgery` 器械音效；`active_surgery()` / `surgery_state()` 供渲染与 UI 共用；特效随机主推送、客户端可见 |
| 俘虏押送/越狱交互 | ✅ | 囚床暗红铁栏标记 + 在押俘虏红色脉冲圈与「⛓」；扛人「🪢」；牢房不封闭每日预警 + 越狱红色警报波；HUD 自动弹出 `danger` 事件警报；人物管理窗口/信息卡显示押送中、牢房不封闭 |
| 世界地图动态事件标记扩展 | ✅ | 态势条 4 → 9 类（野火/瘟疫/缺粮/商队来访/远征遇伏新增）；⛺ 营地告警标记；商队高亮市场、遇伏标红目的地与 ▲；静态 `situation(w)` 快照 |
| 更多食谱/科技/随机事件/装饰 | ✅ | 药膳肉汤（烤炉配方）+ 药膳学科技（医道/前置药剂学）+ 香炉装饰（装饰 2/火盆科技）+ 陶罐窖藏、渔汛两条随机事件 + 药膳顾问提示；新增 2 张专属图块（图集 178 键） |
| 专用服务器只读 Web/日志镜像 | ✅ | `ServerWeb`（TCPServer 只读 HTTP：`/`、`/status.json`、`/log`；405/404/转义防护）；`--web-port/--web-bind/--log-file`；200 行环形日志与文件镜像同源；`tools/web_probe.gd` 12 项端到端断言并接入 `run_tests.sh --with-net` |
| 公网长局与断线重连验收 | 🟡 部分 | 本轮复跑双进程联机（快照/增量/删除/光标/Ping/HUD）与专用服务器全链路（加入/查询/面板/Web/自动存档）均通过；长局公网验收仍需真实公网环境，保留为发版前人工验收项 |

### 22.1 关键实现点

- **状态与表现分层**：手术/押送的状态全部落在模拟层（`world_medical` / `world_prison`），渲染层只读
  `active_surgery()`、`captives`、`prison_beds` 与 `render_fx`，不在 `_draw` 里做业务判断。
- **联机一致性**：新增特效走既有 `push_fx()` → `net_fx` 广播，客户端与主机看到同一套手术/越狱动画；
  新增内容（物品/配方/科技/建筑）走 `res://data/*.json` 外置表，Mod 可继续深合并覆盖。
- **只读运维面**：Web 面板与 UDP 状态查询共用 `_status_reply()`，避免两套口径；只读设计（非 GET 405、
  无写接口、HTML 转义）降低误操作与注入风险。

### 22.2 量化验收

- 资源校验 752 项（图集 178 键、配方/科技/建筑/动物/外置数据/示例 Mod 全检）；
- 单测 497 项（新增 v2.7 手术/押送越狱/态势/内容/Web 面板共 60 项）；
- UI 回归 100 项（新增危险事件警报、牢房状态、地图态势与营地告警 13 项）；
- 主回归 271、存档 375、联机增量 31、性能 4/4（1000 tick 532.0 ms）；
- 双进程联机 PASS；专用服务器 + 专用客户端 + UDP 查询 + 只读面板 + Web 探针全绿、stderr 零错误。

## 23. 版本收口（v2.7.0）

- 版本号：`project.godot` 与主菜单统一为 `2.7.0`；Mod 模板与随包示例 `game_version` 同步 `2.7.0`。
- 交付：医师手术动画、俘虏押送/越狱交互、世界地图动态事件标记扩展、药膳肉汤 + 药膳学 + 香炉 +
  两条随机事件、专用服务器只读 Web 面板与日志镜像。
- 门禁：资源 752（图集 178 键）、单测 497、UI 100、主回归 271、存档 375、联机 31、性能 4/4、
  Web 探针 12、挂机稳定性（quick **83 项 / 51.3s**、full **96 项 / 1031.3s**，12 组合跑满 31 天）。
- 发布材料：`CHANGELOG.md`（v2.7.0 段）、`docs/PROGRESS_REPORT.md`、`docs/DELIVERY_SUMMARY.md`、
  `docs/DEDICATED_SERVER.md`（Web/日志镜像章节）、`docs/ART_OVERRIDE.md` 与 `README.md`（图集尺寸 512×384）。

## 24. v2.8 展望（已在 v2.8 落地，见第 25 节）

1. **表现**：押送绳索/囚车动画、越狱追捕小事件、更多动态事件标记（灾害/商队路线）。
2. **内容**：更多食谱/科技/装饰组合，中后期随机事件链与派系专属事件。
3. **联机运维**：专用服务器只读 Web 的图表化历史（食物/心情曲线）与访问口令；公网长局与断线重连人工验收清单。
4. **工程**：`world.gd` 继续按专题收债；若确需透明中继，评估 GDExtension 或第三方中继（见 `docs/RESEARCH_PUBLIC_NET.md`）。

---

## 25. v2.8 迭代记录（已完成，2026-12-08）

> 第 24 节四条展望中，表现、内容、运维（Web 图表与口令）与工程（`world.gd` 收债）全部落地；
> 透明中继维持引擎约束结论，公网长局验收以人工清单形式给出（见 `docs/ACCEPTANCE_CHECKLIST.md`）。

| 条目 | 状态 | 说明 |
|---|---|---|
| 押送/救援动画 | ✅ | 被扛者按搬运者朝向探出半个身位（`carried_map()` / `carry_offset()`），救援与押送共用；新增 `07b_carry.png` 视觉回归 |
| 越狱追捕小事件 | ✅ | 越狱判定前找 8 格内征召看守，45% 当场按回（告警事件 + 红色警报波）；无看守照常越狱；单测覆盖两类种子 |
| 装饰组合 | ✅ | 房间内 3 种以上不同装饰再 +1 氛围（上限 3）；不可通行装饰（图腾/旗帜/喷泉）落在边界也计入，按格去重 |
| 熏鱼（内容） | ✅ | 熏制台配方「熏鱼」（鱼 3 + 木 1 → 熏鱼 2，55 营养/耐放 20 天），接入自动工单、口粮、牢房喂食与食物统计；图集 179 键 |
| 派系专属事件 | ✅ | 友好部落触发**部落节庆**（关系 +6、心情 +5、送浆果与熏鱼），已接触西班牙触发**西班牙巡逻队**（关系 +3、研究点 10–18、铁矿），否则退回豹袭 |
| Web 历史曲线与口令 | ✅ | `GET /history.json`（最近 60 个每日快照）、首页内联 SVG 存粮/心情趋势；`--web-token` 访问口令（401 校验）；探针 19 项 |
| `world.gd` 收债 | ✅ | 拆出 `world_milestones.gd`（目标链）与 `world_advisors.gd`（顾问警报），`world.gd` 由 3,032 → 2,925 行，仅余薄委托 |
| 公网长局验收 | 🟡 清单化 | 新增 `docs/ACCEPTANCE_CHECKLIST.md`（公网长局/断线重连/专用服 + Web 面板逐步验收），真实公网执行仍留待发版前 |

### 25.1 量化验收

- 资源校验 **762** 项（图集 **179** 键，512×384；熏鱼图块与配方/科技/建筑全检）；
- 单测 **547** 项（新增 v2.8 押送/追捕/装饰组合/熏鱼/派系事件/Web 口令历史/模块化 50 项）；
- UI 回归 100 项；主回归 271；存档 375；联机增量 31；性能 4/4；
- 双进程联机 PASS；专用服务器 + Web 探针 **19 项**（含 `/history.json`、SVG 趋势图、401）全绿、stderr 零错误；
- 挂机稳定性 quick **83 项 / 51.4s**、full **95 项 / 1042.4s**（12 组合跑满 31 天）。

## 26. 版本收口（v2.8.0）

- 版本号：`project.godot` 与主菜单统一为 `2.8.0`；Mod 模板与随包示例 `game_version` 同步 `2.8.0`。
- 交付：押送/救援动画、越狱追捕、装饰组合与边界装饰、熏鱼、派系专属事件、Web 历史曲线与访问口令、
  `world.gd` 收债、公网长局验收清单。
- 发布材料：`CHANGELOG.md`（v2.8.0 段）、`docs/PROGRESS_REPORT.md`、`docs/DELIVERY_SUMMARY.md`、
  `docs/DEDICATED_SERVER.md`（历史/口令）、`docs/ACCEPTANCE_CHECKLIST.md`。

## 27. v2.9 展望（已在 v2.9 落地，见第 28 节）

1. **表现**：囚车/押送队列、越狱追捕的小地图追踪、更多动态事件标记。
2. **内容**：更多食谱/科技/装饰组合，中后期事件链与派系任务。
3. **运维**：Web 面板扩展人口/财富曲线与口令轮换说明；按验收清单执行一次真实公网长局。
4. **工程**：`world_ops.gd` / `world_net.gd` 继续按专题收债；透明中继若必须，评估 GDExtension。

---

## 28. v2.9 迭代记录（已完成，2026-12-08）

> 第 27 节四条展望已落地：追捕可视化、派系任务链、Web 四曲线与环境变量口令、`world_ops.gd` 收债。

| 条目 | 状态 | 说明 |
|---|---|---|
| 越狱追捕可视化 | ✅ | 小地图越狱者红/白闪烁（`minimap.unit_color()`）+ 场景气泡「🏃」；配合看守按回与红色警报波 |
| 派系任务链 | ✅ | 部落请托三选一（送粮/护送/拒绝），两天后回礼（草药+兽皮+关系 +3）；关系 ≥35、8 天冷却、待决期间不刷其它小事件 |
| 世界地图派系态势 | ✅ | 态势条新增请托/友善部落/西班牙已接触，羽蛇与西属节点高亮；`situation()` 扩展字段 |
| Web 四曲线与环境变量口令 | ✅ | 首页 SVG 扩展为存粮/心情/人口/财富；`NW_WEB_TOKEN` 环境变量（CLI 优先）；探针 21 项 |
| `world_ops.gd` 收债 | ✅ | 拆出 `world_bills.gd`（工单）与 `world_trade.gd`（交易），620 → 551 行，对外接口不变 |
| 公网长局验收 | 🟡 清单化 | 继续按 `docs/ACCEPTANCE_CHECKLIST.md` 执行，环境限制未变 |

### 28.1 量化验收

- 资源校验 762 项；单测 **582** 项（新增 v2.9 追捕/请托/态势/Web/工单 35 项）；UI **106** 项（新增请托弹窗、派系态势 6 项）；
- 主回归 271、存档 375、联机增量 31、性能 4/4（1000 tick 500.6 ms）；
- 挂机稳定性 quick **83 项 / 57.9s**、full **96 项 / 1092.9s**（12 组合跑满 31 天）；
- 双进程联机 PASS；专用服务器 + Web 探针 **21 项**（含人口/财富字段、四条曲线、环境变量口令）全绿、stderr 零错误。

## 29. 版本收口（v2.9.0）

- 版本号：`project.godot` 与主菜单统一为 `2.9.0`；Mod 模板与随包示例 `game_version` 同步 `2.9.0`。
- 交付：越狱追捕可视化、部落请托事件链与回礼、世界地图派系态势、Web 四曲线与环境变量口令、
  `world_ops.gd` 拆债。
- 发布材料：`CHANGELOG.md`（v2.9.0 段）、`docs/PROGRESS_REPORT.md`、`docs/DELIVERY_SUMMARY.md`、
  `docs/DEDICATED_SERVER.md`（四曲线/环境变量口令）。

## 30. v2.10 展望

1. **表现**：押送队列/囚车、更多仪式与节庆演出、动态事件标记动画。
2. **内容**：派系任务第二阶段与西班牙专属任务、更多食谱/科技/装饰。
3. **运维**：Web 面板增加事件时间线/查询参数与访问日志摘要；按验收清单执行真实公网长局。
4. **工程**：`world_net.gd` / `world_io.gd` 继续按专题收债；透明中继若必须，评估 GDExtension。
---

## 32. v2.10 迭代记录（已完成，2026-12-18）

> 第 30 节「v2.10 展望」四条全部落地：表现（押送队列/囚车、仪式与节庆演出、动态事件标记动画）、
> 内容（派系任务第二阶段与西班牙专属任务、更多食谱/科技/装饰）、运维（Web 事件时间线/查询参数/
> 访问日志摘要）、工程（`world_net.gd` / `world_io.gd` 专题收债）。透明中继维持
> `docs/RESEARCH_PUBLIC_NET.md` 的引擎约束结论；公网长局仍以人工验收清单为准。

| 条目 | 状态 | 说明 |
|---|---|---|
| 押送队列 / 囚车 | ✅ | 新建筑「囚车」（木 10 + 铁 2）：每辆可多带 2 名随车俘虏（上限 4）。看守扛起第一名俘虏时，把 4 格内已下押送令且仍倒地的俘虏一并押走（`w.escort_chains`）；押送令一人一床（不再重复领同一张囚床）；随车俘虏各送进自己的囚床；场景里看守身后拖着囚车并用绳索连到每名随车俘虏；人物管理窗口列出「押送队列」，信息卡显示「正在囚车押送队列里」；队列随存档与联机增量同步，中止/征召/阵亡统一收口 |
| 仪式与节庆演出 | ✅ | 新模块 `world_ceremony.gd`：部落节庆 / 丰收节 / 悼念仪式三类演出（30 秒），空闲殖民者放下手里的活围到篝火旁跳舞（摇摆 + 「🎶」气泡 + 音符/烟花特效），落幕按参与结算心情（玉米酒 +4、部落鼓 +2）、娱乐 +25、社交 +20 与两两交情 +1；袭击会打断演出。触发：部落节庆事件、指令面板「🎉 办节庆」（炖菜×8，可选玉米酒×2）、丰收节（第 5 天起、炖菜 ≥12、每 10 天）、有纪念碑时的安葬悼念；状态随存档与联机同步 |
| 动态事件标记动画 | ✅ | 世界大地图新增脉冲环图层（袭击红 / 待抉择金 / 盟约绿 / 遇伏红，`pulse_color()` 静态纯函数），在途 ▲ 上下浮动；小地图每帧绘制袭击者/商队/野火/节庆的扩散环（`event_markers()`） |
| 派系任务第二阶段（部落盟约） | ✅ | 完成两次请托且关系 ≥60 后，部族长老登门谈盟约：盟约宴（炖菜×8，有玉米酒再添 2 份 → 关系 +15/+18、全队心情 +6/+10）或派两人协防（关系 +10）后正式结盟；结盟后袭击来临前有部落斥候预警与「有备无患」心情，两天后收到盟约厚礼（黄金 3、药剂 2、兽皮 3）；外交窗口与地图态势显示盟约 |
| 西班牙专属任务 | ✅ | 已接触且关系 ≥15 时每 10 天最多一次「西班牙军需官」：交付 6 份铁矿石（关系 +10，回赠火绳枪 1 支）或誊绘海图（需「制图学」，关系 +8、研究点 +30），两天后回礼（莫里翁钢盔 + 布匹 2）；任务与回礼均写入 `w.stats`，随存档/增量同步 |
| 更多食谱 / 科技 / 装饰 | ✅ | 烤红薯（红薯 2 → 烤红薯 2，60 营养/耐放 6 天）、酿玉米酒（玉米 4 + 木 1 → 玉米酒 1）与新科技「酿造术」（生存分支，前置烘烤技艺）；玉米酒进入赠礼表与部落/西班牙贸易池；新装饰「部落鼓」（装饰 2，可消遣）与「吊床」（装饰 1）；新增 5 张专属图块（图集 179 → **184** 键） |
| Web 事件时间线 / 查询参数 / 访问日志 | ✅ | `GET /events.json`（`since` / `kind` / `limit`，返回 seq/day/clock/kind/text）、`/log?tail=&contains=`、`/history.json?days=`、`GET /access.json`（环形 200 条 + 状态码/路径/唯一 IP/字节聚合，**只记路径不记查询串与口令**）；首页新增事件时间线与访问摘要；探针 21 → **63** 项 |
| `world_net.gd` / `world_io.gd` 收债 | ✅ | `world_net.gd`（496 → **237** 行）拆出 `world_net_fields.gd`（实体字段编解码）与 `world_net_zones.gd`（区域/标记/待办覆盖）；`world_io.gd`（约 300 → **139** 行）拆出 `world_io_load.gd`（反序列化与旧档迁移）；`world.gd` 薄委托与对外 API 不变 |
| 公网长局验收 | 🟡 清单化 | 继续按 `docs/ACCEPTANCE_CHECKLIST.md` 执行；本轮复跑双进程联机与专用服务器全链路均通过，真实公网执行仍留待发版前 |

### 32.1 关键实现点

- **状态与表现分层**：押送队列（`w.escort_chains`）与仪式（`w.ceremony`）全部落在模拟层，渲染层只读
  `chain_map()` / `ceremony_active()` 与特效队列；`_draw` 里不做业务判断。
- **押送不再「一人一床」打架**：`find_free_prison_bed(for_prisoner)` 跳过已被其它押送令预定的床；
  已在别人囚车队列里的俘虏不再重复派工（`_scan_escort` / `job_valid` / `validate_chains` 三处兜底）。
- **收口点唯一**：被扛者与随车俘虏的释放统一走 `drop_carried()`（`release_job` / 征召 / 中止都经过它），
  人物离场时 `remove_entity()` 直接解散其队列。
- **联机一致性**：新增状态走既有增量通道（`ec` / `cer`）与存档字段，客户端看到同一套押送队列与演出；
  客户端按同步过来的任务标签判断「参加节庆」并播放同样的舞蹈与气泡。
- **只读运维面**：事件时间线、查询参数与访问日志摘要沿用同一套口令校验与非 GET 405 约束；
  访问日志只记录路径，查询串（含 token）一律不入日志。

### 32.2 量化验收（本机 Godot 4.7.2 headless，2026-12-18）

- 资源校验 **804** 项（图集 **184** 键 / 512×384）；
- 单测 **705** 项（新增 v2.10 盟约/军需官/内容/囚车/节庆/表现/收债 73 项 + Web 运维 50 项）；
- UI 回归 **110** 项（新增押送队列、办节庆按钮、动态标记图层 4 项）；
- 主回归 271、存档兼容 375、联机增量 31、性能 4/4（144×144 地图 1000 tick **524.5 ms**，KPI < 800 ms；增量均值 3.6 KB）；
- 双进程联机 **PASS**；专用服务器 + 专用客户端 + UDP 查询 + 只读面板 + Web 探针 **63 项** 全绿、stderr 零错误；
- 挂机稳定性 quick **83 项 / 54.8s**、full **96 项 / 1203.9s**（12 组合全部跑满 31 天、终局人口 3–9，stderr 零脚本错误）。

## 33. 版本收口（v2.10.0）

- 版本号：`project.godot` 与主菜单统一为 `2.10.0`；Mod 模板与随包示例 `game_version` 同步 `2.10.0`。
- 交付：押送队列/囚车、仪式与节庆演出、动态事件标记动画、部落盟约（派系任务第二阶段）、
  西班牙军需官专属任务、烤红薯/玉米酒/酿造术/部落鼓/吊床、Web 事件时间线与访问日志、`world_net/io` 拆债。
- 发布材料：`CHANGELOG.md`（v2.10.0 段）、`docs/PROGRESS_REPORT.md`、`docs/DELIVERY_SUMMARY.md`、
  `docs/DEDICATED_SERVER.md`（事件时间线/查询参数/访问日志）、`docs/MODDING.md` 与 `docs/ACCEPTANCE_CHECKLIST.md`（版本行）。
- 门禁：资源 804（图集 184 键）、单测 705、UI 110、主回归 271、存档 375、联机 31、性能 4/4（524.5 ms）、
  Web 探针 63、挂机稳定性（quick 83 项 / 54.8s；full 96 项 / 1203.9s，12 组合全部跑满）。
- 发布：提交 `0135ede`（`release(v2.10.0)`）与附注标签 `v2.10.0`；本节之后的文档修订另见后续 `docs:` 提交。
- 发版前人工验收项：公网长局与断线重连（`docs/ACCEPTANCE_CHECKLIST.md` 第一～四节），以及 v2.10 渲染层动画的
  实机表现（同清单第五节）——无头门禁只验证了这些动画的状态层。

## 31. 项目收尾（v2.9.0，2026-12-08）

> 本规划文档自 v2.0 审计基线起，历经 Sprint A/B/C、Phase 4/5/6 与 v2.3–v2.9 七个迭代版本，
> 规划内条目已全部完成或给出明确结论。本节为收尾总览，后续只在必要时按 v2.10 展望单独立项。

### 31.1 交付总览

| 阶段 | 状态 | 结果 |
|---|---|---|
| Sprint A（14 项 P0） | ✅ 清零 | 联机首帧崩溃、设置滑杆、右键菜单、HUD 层级、科技树重叠、自动存档自毁、重连退菜单、纵火 AI、完工 A*、袭击者寻路、睡眠死循环、救援绑架、熏肉刷菜/技能键；每项含最小回归 |
| Sprint B（22 组 P1） | ✅ 闭环 | 战斗/护甲/医疗、工单/仓储、远征/外交、AI/床位、联机增量、渲染输入、音频、假绿测试与 CI 全部修复 |
| Sprint C（Phase 4 剩余 8 项） | ✅ 完成 | Autotile、12 专属图块、多分辨率、键位自定义、小地图拖动/标记、开房管理/UDP 发现、丢包图标、数据外置+Mod 叠加 |
| Phase 5（架构/性能/深度） | ✅ 完成 | `pawn_ai`/`world`/`hud` 拆分、1000 tick <800 ms、手术任务化、牢房/囚床、世界大地图、遗迹抉择、驮畜 |
| Phase 6（表现/叙事/生态） | ✅ 完成 | 外部像素覆盖、角色分层、Mod CLI/模板、帝国三幕、季节灾害、情感羁绊与纪念碑、公网调研 |
| v2.7 迭代 | ✅ | 手术动画、押送/越狱交互、地图 9 类态势、药膳/药膳学/香炉/2 事件、只读 Web/日志镜像 |
| v2.8 迭代 | ✅ | 押送动画、越狱追捕、装饰组合、熏鱼、派系事件、Web 历史/口令、`world.gd` 收债、验收清单 |
| v2.9 迭代 | ✅ | 追捕可视化、部落请托→回礼任务链、地图派系态势、Web 四曲线/环境变量口令、`world_ops.gd` 拆债 |
| 公网长局人工验收 | 🟡 清单化 | `docs/ACCEPTANCE_CHECKLIST.md` 已可执行，真实公网执行受环境限制留待发布前 |

### 31.2 质量基线（本机 Godot 4.7.2 headless，2026-12-08）

- 资源校验 **762** 项（图集 **179** 键 / 512×384）；
- 单测 **582**、UI 回归 **106**、主回归 **271**、存档兼容 **375**、联机增量 **31**；
- 性能基准 **4/4**：144×144 地图 1000 tick **500.6 ms**（KPI <800 ms），增量均值 3.6 KB；
- 挂机稳定性 quick **83 项 / 57.9s**、full **96 项 / 1092.9s**（12 组合跑满 31 天）；
- 双进程联机 **PASS**；专用服务器 + 查询 + 面板 + Web 探针 **21 项** 全绿，stderr 零错误；
- 版本一致性：`project.godot` / 主菜单 / Mod 模板 / 示例 Mod 均为 `2.9.0`。

### 31.3 文档与交接

| 文档 | 用途 |
|---|---|
| [DELIVERY_SUMMARY.md](DELIVERY_SUMMARY.md) | 最终交付清单、质量证据、运行方式、已知限制与交接 |
| [PROGRESS_REPORT.md](PROGRESS_REPORT.md) | 全过程记录与各版本门禁实测 |
| [../CHANGELOG.md](../CHANGELOG.md) | 逐版本变更历史 |
| [DEDICATED_SERVER.md](DEDICATED_SERVER.md) | 专用服务器部署、查询、只读 Web/日志镜像 |
| [ACCEPTANCE_CHECKLIST.md](ACCEPTANCE_CHECKLIST.md) | 公网长局与断线重连验收清单 |
| [ART_OVERRIDE.md](ART_OVERRIDE.md) | 美术替换（逐键/分层/整图集） |
| [MODDING.md](MODDING.md) | Mod 开发与校验 |
| [RESEARCH_PUBLIC_NET.md](RESEARCH_PUBLIC_NET.md) | 公网联机调研结论 |

### 31.4 收尾结论

- 规划目标全部达成；工程质量门禁、30 日挂机与双进程/专用服务器联机均有实测证据。
- 透明 UDP 中继受引擎约束（见 `RESEARCH_PUBLIC_NET.md`），以 UPnP + 专用服务器覆盖公网场景，不阻塞交付。
- v2.10 展望（押送队列/仪式演出、派系任务第二阶段、Web 时间线、`world_net/io` 收债）为可选增强，
  需要时按短周期分支继续推进，不影响当前 `v2.9.0` 交付基线。
