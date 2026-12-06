# 开发进度总结报告（v2.0.0 收尾）

> 生成日期：2026-12-06（深度审计复核更新） · 分支 `fix/v1.2.1-p0-hotfix`（领先 `main` 17 提交未合并） · 审计基准 `2b83d0c` · 项目版本 `2.0.0`
> 对应规划文档：[DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md)（已更新至 v2.0）

## 一、总体结论

按 `DEVELOPMENT_PLAN.md` 的 v1.2.1 → v2.0 路线，**Phase 0 ～ Phase 4 的主体功能骨架已落地**，但经 2026-12-06 全量 56 个 GDScript 源码逐行审计与测试门禁复核，当前真实状态修正为 **「Feature-Complete / Beta- 稳定化阻塞期」**，尚未达到可直接发布的 RC 标准：

- 稳定性与实机缺陷：虽已清零 v1.2.1 旧 P0 并实现退出零 ObjectDB 泄漏，但密集迭代引入了 **14 项新 P0 阻断缺陷**（含联机首帧 `Net.latency_ms()` 必崩、设置 6 滑杆参数错误失效、地图右键菜单点击即自关、顶部栏左偏出屏、HUD 压在 ESC/结算层之上、科技树 7 节点重叠、读自动存档前自毁覆盖、重连永不退菜单、纵火袭击者崩溃、完工未刷 A*、袭击者撞门卡死、睡醒死循环、救援绑架、熏肉无限刷菜与捕鱼满 96 次崩溃）及 **22 组 P1 重大缺陷**。
- 性能：144×144 大地图（4,981 实体 / 30 动态）1000 tick 仿真耗时 **1,339.3 ms**（通过放宽后的 `< 2000ms` 断言，尚未达原定 `< 800ms` 目标），Dirty-Set 增量包均值 **3.4 KB**（全量快照 419.2 KB）。
- 内容：Phase 1–4 玩法广度已达约 85%，但护甲防枪箭、感染竞赛、灶台与跨台工单、储物重搬运、4–6 天远征口粮、羽蛇同盟停袭、自然商人概率、联机客户端删改同步等环节存在核心断链，需在 `v2.0.0-RC1/RC2` 集中修复。
- 工程与门禁：CI 与构建脚本已配齐，但审计发现 `save_compat_test.gd`（`"t"` vs `"et"`）、`check_assets.gd`（`drops`）、`net_test.gd`（本地 Ping 自写 + 无 HUD）、CI 漏跑 `pri_hud_test.gd` 与未硬拦 stderr 泄漏等 **「假绿」盲区**，需同步加固。

此外，Phase 4 尚有 **8 项增强型条目**未动工（见第五节）：地形/墙体自动拼接、多分辨率自适应、键位自定义、小地图拖动、主机房管理（踢人/密码/暂停锁定）、局域网 UDP 发现、丢包指示图标、数据外置与 Mod 叠加（以及 12 种复用占位精灵待补齐）。

## 二、阶段完成情况

| 阶段 | 版本 | 状态 | 主要交付 | 提交 |
|---|---|---|---|---|
| Phase 0 | v1.2.1 | ✅ 完成 | P0 缺陷清零、TileMapLayer 合批渲染、AStarGrid2D 带权寻路、双层网格、Dirty-Set 增量、弱引用断环、60 FPS | `1597deb` |
| Phase 1 | v1.3 | ✅ 完成 | 工单 Bill、储物过滤/优先级、作息排班、安全区避难、工作优先级矩阵、灭火工种、食物保鲜；`world.gd` 拆分出 io/ops/rooms/net 四模块 | `7998007` `25f3c48` `f679787` `0da8877` |
| Phase 2 | v1.4 | ✅ 完成 | 6 部位健康/7 类伤口/流血/感染/热带病、5 种护甲与耐久、外科义肢、沙袋/拒马/射箭孔/尖桩、命中公式升级、可燃烧建筑、4 种袭击者兵种、俘虏劝降/放归 | `a09c6a4` `07e9c4d` |
| Phase 3 | v1.5 | ✅ 完成 | 4 派系关系与动态贸易、外交窗口、5 目的地武装远征商队、4 群系与 3 难度自定义开局、4 种结局 | `64c8aee` `3fb90d0` `55a29ac` |
| Phase 4 | v2.0 | 🟡 主体完成 | 小地图、统计图表、四总线音频与动态 BGM、联机协作（主题色/队友光标/标记/重连）、导出预设与 CI、质量门禁、图形化科技树、殖民者视觉差异与情境气泡 | `2fd2d12` `cc8e124` `8255223` `9f0ce09` `d928fa7` `c5c55e0` |

## 三、收尾阶段实测结果（2026-12-06）

| 门禁 | 脚本 | 结果 | 关键指标 |
|---|---|---|---|
| 静态与资源校验 | `tests/check_assets.gd` | ✅ 264 项通过 | 图集 100 键全部被正确引用，科技树无环 |
| 存档兼容 | `tests/save_compat_test.gd` | ✅ 21 项通过 | v2 无损读写；v1 旧档自动升级 |
| 仿真单元测试 | `tests/run_unit_tests.gd` | ✅ 202 项通过 | 48×48 轻地图，覆盖工作/生产/战斗/存档边界 |
| 主回归套件 | `tests/run_tests.gd` | ✅ 268 项通过 | 含 AI、派系、远征、防御、结局等集成用例 |
| UI 冒烟 | `tests/smoke_ui_test.gd` | ✅ 退出码 0 | `SMOKE_TECHTREE_OK nodes=18`、`SMOKE_VISUAL_OK gear=true bubble=💬`、零泄漏 |
| 性能基准 | `tests/bench_perf.gd` | ✅ 4/4 通过 | 1000 tick < 2000ms、增量均值 < 8KB、实体 > 3000 |
| 联机双进程 | `tests/net_test.gd` | ✅ PASS | 快照/增量一致、光标/颜色/延迟同步、断线重连 |
| 优先级 HUD | `tests/pri_hud_test.gd` | ✅ PASS | 工作矩阵渲染与交互 |

## 四、代码与结构规模

- GDScript 总计 **22,626 行**（56 个文件，821.0 KB）：`scripts/` 48 个文件 **18,232 行**，`tests/` 8 个文件 **4,394 行**。
- `world.gd` 拆出 `world_io.gd` / `world_ops.gd` / `world_rooms.gd` / `world_net.gd` 后当前仍为 **2,709 行**；`pawn_ai.gd`（**2,497 行**）与 `hud.gd`（**1,382 行**）仍需后续拆分。
- 程序化图集 100 个精灵键，`assets/gen_assets.py` 可完整重建（另有 12 种 Phase 2/3 新增物品/建筑暂复用旧图块）。
- 渲染：3,664+ 静态植被合批进 `TileMapLayer`，场景树动态实体约 30 个节点（但地板当前仍被双绘为 `ENode` 需修正）。

## 五、未完成清单（Phase 4 剩余）

| # | 条目 | 现状 | 影响 | 预估 |
|---|---|---|---|---|
| 1 | 地形/墙体 Autotile 自动过渡 | 当前为方形拼接 | 观感；硬接缝明显 | 中 |
| 2 | 1280×720–4K/超宽屏自适应 | 已有基础锚点，未系统验证 | 低分辨率/超宽屏排版可能溢出 | 小 |
| 3 | 键位自定义 | 全部为硬编码快捷键 | 可用性 | 小 |
| 4 | 小地图拖动跳转 | 已支持点击跳转，未支持拖动 | 操作手感 | 小 |
| 5 | 主机房管理 | 无踢人/密码/暂停锁定；需手输 IP | 联机开房体验 | 中 |
| 6 | 局域网 UDP 广播发现房间列表 | 未实现 | 免手输 IP | 中 |
| 7 | 延迟/丢包指示图标 | 延迟数值已进玩家列表，无丢包图标 | 网络可观测性 | 小 |
| 8 | `res://data/*.json` 数据外置 + `user://mods/` 叠加 | `defs.gd` 仍为硬编码 | Mod 扩展与数值调参 | 中 |

## 六、运行、测试与构建

```bash
# 运行（编辑器导入 project.godot 后 F5，或用 Godot 可执行文件 --path .）
# 全套 headless 门禁
godot --headless --path . -s tests/check_assets.gd
godot --headless --path . -s tests/save_compat_test.gd
godot --headless --path . -s tests/run_unit_tests.gd
godot --headless --path . -s tests/run_tests.gd
godot --headless --path . -s tests/bench_perf.gd
godot --headless --path . -s tests/smoke_ui_test.gd

# 联机双进程：先起服务器，4 秒后起客户端
godot --headless --path . -s tests/net_test.gd -- server
godot --headless --path . -s tests/net_test.gd -- client

# 发布构建（需安装对应导出模板；CI 中自动下载）
pwsh tools/build_release.ps1        # Windows
bash tools/build_release.sh         # Linux
```

导出预设与 GitHub Actions 已配置：PR 自动跑全套测例，打 tag 自动构建 Windows/Linux 包并发布。

## 七、建议的下一步顺序（对齐 `DEVELOPMENT_PLAN.md` v2.0）

1. **Sprint A（v2.0.0-RC1，1 周）**：清零 14 项 P0 阻断缺陷 + 修复 4 处假绿测试与 CI/构建脚本 + 将 `fix/v1.2.1-p0-hotfix` 合入 `main`。
2. **Sprint B（v2.0.0-RC2，1–2 周）**：清零 22 组 P1 玩法/联机/渲染/UI/音频缺陷，通过 30 游戏日无头压测与实机双人联机验收。
3. **Sprint C（v2.0.0 正式版，2–3 周）**：完成第五节 8 项 Phase 4 剩余增强项与 12 个专属精灵，打 `v2.0.0` 标签由 CI 产出正式包。
4. **Phase 5（v2.1，3–4 周）**：拆解 `pawn_ai.gd` / `world.gd` / `hud.gd`，1000 tick 仿真压回 `< 800 ms`，补齐牢房/医师手术/古物/保暖/大地图节点事件。

## 八、已知限制

- 本机未安装 Godot 导出模板，无法在本地产出可执行包；CI 流水线可正常构建。
- 美术仍为程序化像素图集（PIL 生成），人物/地形表现力存在上限，后续可接入手绘资源（图层已按可替换方式组织）。
- 联机为局域网 ENet 主机权威模式，暂无公网穿透/NAT 打洞。
