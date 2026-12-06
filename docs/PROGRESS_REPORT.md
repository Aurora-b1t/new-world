# 开发进度总结报告（v2.0.0 正式版）

> 生成日期：2026-12-06（v2.0.0 发布收尾更新） · 分支 `fix/v1.2.1-p0-hotfix` → 已按 Sprint 顺序收敛 · 项目版本 `2.0.0`
> 对应规划文档：[DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md)（v2.0 审计版）

## 一、总体结论

按 `DEVELOPMENT_PLAN.md` 的 Sprint A → B → C 路线，审计报告列出的 **14 项 P0、22 组 P1 与 8 项 Phase 4 遗留增强** 已全部处理完毕，项目从「Beta- 稳定化阻塞期」推进到 **v2.0.0 可发布状态**：

- **P0（阻断级）**：14/14 清零，且每一项都补了最小复现回归（单元/UI/联机/门禁四类）。
- **P1（重大级）**：22/22 组修复（玩法闭环、联机同步、渲染输入、音频、假绿测试与 CI）。
- **Phase 4 遗留 8 项**：全部落地（Autotile、12 专属图块、多分辨率断言、键位自定义、小地图拖动与世界标记、主机房管理、局域网 UDP 发现、数据外置 + Mod 叠加），另补并校验延迟/丢包分级图标。
- **门禁**：从 8 个脚本、约 890 项断言扩展到 11 个门禁脚本、约 1,700 项断言，并强制把 stderr 中的 `SCRIPT ERROR` / `leaked instance` 判为失败。

## 二、阶段完成情况

| 阶段 | 版本 | 状态 | 主要交付 |
|---|---|---|---|
| Phase 0 | v1.2.1 | ✅ | TileMapLayer 合批、AStarGrid2D 带权寻路、双层网格、Dirty-Set 增量、弱引用断环 |
| Phase 1 | v1.3 | ✅ | 工单 Bill、储物过滤/优先级、作息排班、安全区避难、优先级矩阵、灭火、保鲜；world 拆出 io/ops/rooms/net |
| Phase 2 | v1.4 | ✅ | 6 部位健康/7 类伤口、护甲与耐久、外科义肢、城防工事、4 种袭击者兵种、俘虏劝降 |
| Phase 3 | v1.5 | ✅ | 4 派系外交、动态贸易、5 目的地远征、4 群系 × 3 难度、4 种结局 |
| Phase 4 | v2.0 | ✅ | 小地图/统计、四总线音频与动态 BGM、联机协作、CI、图形科技树、视觉差异 |
| Sprint A | v2.0.0-rc1 | ✅ | P0 清零 + 真门禁（详见第三节） |
| Sprint B | v2.0.0-rc2 | ✅ | P1 闭环 + 30 日挂机稳定性 |
| Sprint C | v2.0.0 | ✅ | Phase 4 剩余 8 项 + 正式发版材料 |

## 三、Sprint A/B/C 交付明细

### Sprint A：P0 清零与真门禁

| 类别 | 修复内容 |
|---|---|
| UI/输入 | 设置滑杆回调签名（6 个滑杆复活）、右键菜单事件吞噬、顶中面板 offset 居中、HUD 与模态层倒置、科技树按 (分支,深度) 分桶布局、读自动存档不再自毁 |
| 联机 | `Net.latency_ms()` 改用 `ENetMultiplayerPeer.get_peer()` + `PackedInt32Array`；重连失败统一走 `server_gone` → `Session.client_drop()` |
| 仿真 | 纵火工兵严格校验可燃建筑、完工刷新连通区与 A*、新增敌对者寻路图（门不可通行）、唤醒冷却消除睡↔醒死循环、`carrying_pawn` 统一收口、生食白名单 + 技能键校验 |
| 门禁 | `check_assets` 640 项、`save_compat_test` 375 项（真 `et` 剥离 + 裸 v1 + RNG/order_cell/远征往返）、`net_test` 挂真实 HUD 并校验远端标记/光标/删除、新增 `net_sync_test`（31 项）、新增 `ui_regress_test`（67 项）、`tools/run_tests.sh` 统一门禁与泄漏硬检查、CI 补 `pri_hud` 与 `release` 权限、构建脚本先 import 再测试 |

### Sprint B：P1 玩法/联机/体验闭环

- **战斗与医疗**：拾取只取一件、枪/箭归一化为 `pierce` 让护甲真正生效、感染-免疫竞赛实装（未包扎持续恶化、>0.9 致死可达）、自然回血改为受伤/感染/患病/挨饿时不生效、倒地袭击者会流血而亡、医疗判据扩展为「生命/流血/感染/疾病/未包扎伤口」。
- **生产与仓储**：灶台工单按台判定并允许从地面备料、跨工作台原料不再锁死、去除 `count_item` 双倍计数、工单 UI 支持排序/模式切换/随时删除、储物区过滤与优先级变更后重新搬运（腐坏物迁出食物库）、地窖检查整间石屋。
- **远征与外交**：口粮按人数×天数装包、归队返还剩余货物、总督随队后自动委任代理并归来恢复、有在外远征队不判负、伏击伤亡判据修正、关系≥-30 的部族退出袭击池、自然商人概率恢复、`relic` 进入交易/财富。
- **AI 与寻路**：`nav_fails` 不再用 `t0` 连坐、任务扫描去重、聊天/娱乐赶路缺 `return`、剩 1 饲料驯化死循环、倒地者不再远程占床、不可达床不再瞬移、逃兵/招降清理 `leaving`、动物游荡冷却统一递减、刷怪避开阻挡格、野兽可踩陷阱且商人豁免。
- **联机**：客户端删除走 `remove_entity` 全清索引与图块队列、`ending_id`/`bed_user`/招降入名单/优先级作息即时全量/农田清空/腐坏重建索引/地板与灌木渲染推送、暂停也能结算、换快照先释放旧世界、副总督禁止本地读档、`Net.leave()` 取消重连计时器。
- **渲染/UI/音频**：地板不再建 ENode、陷阱 Y-Sort 修正、快捷键重排（C 人物/R 征召/G 标记）与 ESC 层级退出、自由城邦结局入口、Intro 跳过与布局、底栏横向滚动、读档重建 HUD 并断开 AppSettings 连接、音频子总线不再二次乘主音量、UI 静音可恢复、切歌杀旧 Tween、退菜单停环境音、建造音效接入。

### Sprint C：Phase 4 收尾

1. **视觉**：12 种专属图块（5 护甲 + 手术台 + 沙袋 + 拒马 + 射箭孔 + 尖桩阵 + 腐坏 + 古物）；木墙/石墙 16 态 Autotile（按四邻掩码选图并纳入视觉签名）。
2. **多分辨率**：以 SubViewport 在 1280×720 / 1920×1080 / 2560×1080 下断言顶栏、目标卡、底栏、小地图、日志均居中且不越界不遮挡。
3. **键位自定义**：`AppSettings` 持久化 10 个动作映射、冲突检测、一键恢复默认、设置窗口「键位」分组。
4. **小地图与世界标记**：左键按住连续拖动 + 视野框；世界空间 3 秒脉冲标记圈与队友视角框。
5. **主机房管理**：房间名/密码（注册校验，错密码直接拒绝）、房主踢人、暂停/变速权限锁定（客户端 speed 指令被拒）。
6. **局域网发现**：主机每秒 UDP 广播房名/人数/天数/加密标记，加入页自动列出并可点击加入。
7. **网络健康**：RTT + 丢包率（`PEER_PACKET_LOSS`）绿/黄/红分级。
8. **数据外置与 Mod**：9 张数据表外置为 `res://data/*.json`，运行期叠加 `user://mods/<id>/data/*.json` 深合并，数字按模板还原类型，schema 校验与错误上报；`check_assets` 覆盖外置一致性与 Mod 叠加/移除样例。

## 四、门禁实测（2026-12-06，本机 Godot 4.7.2 headless）

| 门禁 | 脚本 | 结果 | 关键指标 |
|---|---|---|---|
| 静态与资源校验 | `tests/check_assets.gd` | ✅ 640 项 | 图集 144 键；专属图块唯一性；Autotile 16 态；外置 JSON 与 Mod 叠加 |
| 存档兼容 | `tests/save_compat_test.gd` | ✅ 375 项 | v2 无损；真 v1 剥离；裸 v1；RNG/order_cell/远征往返 |
| 仿真单元测试 | `tests/run_unit_tests.gd` | ✅ 245 项 | 含 14 项 P0 与 P1-01/02/12 最小复现 |
| 主回归套件 | `tests/run_tests.gd` | ✅ 268 项 | 完整玩法链 + 存档/联机增量 |
| 联机增量同步 | `tests/net_sync_test.gd` | ✅ 31 项 | 删除索引/ending_id/招降/优先级/bed_user/farm/腐坏 |
| UI 回归 | `tests/ui_regress_test.gd` | ✅ 67 项 | 布局/层级/滑杆/右键/科技树/自动存档/ESC/Intro/键位/小地图/多分辨率 |
| UI 冒烟 | `tests/smoke_ui_test.gd` | ✅ 退出码 0 | 科技树 18 节点、视觉差异、零 ObjectDB 泄漏 |
| 优先级 HUD | `tests/pri_hud_test.gd` | ✅ PASS | 工作矩阵渲染与交互 |
| 性能基准 | `tests/bench_perf.gd` | ✅ 4/4 | 1000 tick **1795 ms**（< 2000ms）；增量均值 3.4 KB；全量 419 KB |
| 双进程联机 | `tests/net_test.gd` | ✅ PASS | 挂真实 HUD；远端标记/光标/删除同步；断线处理 |
| 挂机稳定性 | `tests/stability_test.gd` | ✅ PASS | 4 群系 × 3 难度；quick 3 天 / full 30 天；实体索引一致、无悬空 `carrying_pawn`、任务表与缓存有界、长局存档往返 |

## 五、代码与结构规模

- `scripts/` 51 个文件约 **19,300 行**；`tests/` 11 个文件约 **5,100 行**；`tools/` 新增 `run_tests.sh`、`export_defs.gd`。
- 新增数据目录 `data/`（9 个 JSON，约 22 KB）与 Mod 目录约定 `user://mods/<mod_id>/data/`。
- 程序化图集 **144 个精灵键**（新增 12 专属图块 + 32 个 Autotile 变体）。
- 性能结构优化：动物/敌对者寻路图与分区改为按需懒构建；动物追击重寻路 0.8s 节流；单机脏集合上限裁剪、`path_fail` 过期回收。

## 六、运行、测试与构建

```bash
# 一键全部门禁（含 stderr 泄漏硬检查）
GODOT=./Godot_v4.7.2-stable_linux.x86_64 bash tools/run_tests.sh --with-net --with-stability

# 单独运行
godot --headless --path . -s tests/run_unit_tests.gd
godot --headless --path . -s tests/ui_regress_test.gd
godot --headless --path . -s tests/stability_test.gd -- full

# 发布构建（需导出模板；CI 自动下载）
pwsh tools/build_release.ps1
bash tools/build_release.sh

# 数据表维护：修改 DEF_* 后重新导出 res://data/*.json
godot --headless --path . -s tools/export_defs.gd
```

## 七、后续路线（v2.1 / v2.2）

> 说明：v2.0.0 打 tag 后，main 上已追加 P2 打磨与 **Phase 5 的「温湿度与衣物」**（衣物 warmth、防雨/保暖系数、雨天与寒冷的室内豁免，7 项回归）。其余 Phase 5 条目仍在计划中。

1. **Phase 5（v2.1）架构收债**：拆解 `pawn_ai.gd` / `world.gd` / `hud.gd`（巨石文件仍占业务代码约 33%）；1000 tick 仿真从 1795 ms 压回 `< 800 ms`（增量更新 A*、房间泛洪缓存、按需扫描）；补齐牢房/囚床、医师执行手术、温湿度保暖、大地图节点事件。
2. **Phase 6（v2.2）生态与表现**：可替换手绘像素与分层装备外观、帝国剧情线扩充、公网联机中继/NAT 探索、Mod 校验 CLI 与模板。

## 八、已知限制

- 本机未安装 Godot 导出模板，可执行包由 CI 产出；本地仅验证 headless 门禁与导出预设配置。
- 美术仍为程序化像素图集，人物/地形表现力有上限（图层已按可替换方式组织）。
- 联机为局域网 ENet 主机权威模式，暂无公网穿透；UDP 广播发现仅限同一网段。
- 挂机稳定性测试（full 30 天）约需 10 分钟，按计划在发版前/每周运行，不进入每次 CI 的默认门禁。
