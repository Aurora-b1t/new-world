# 交付总结（v2.10.0）

> 项目：**新世界：失落的远征**（Godot 4.7.2，GDScript，GL Compatibility）
> 当前版本：**v2.10.0**（2026-12-18） · 分支 `main` · 标签 `v2.10.0` · 发布提交 `0135ede`
> 对照规划：[DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md) · 过程记录：[PROGRESS_REPORT.md](PROGRESS_REPORT.md) · 变更历史：[../CHANGELOG.md](../CHANGELOG.md)

## 一、结论

`DEVELOPMENT_PLAN.md` 中列出的 **Sprint A/B/C、Phase 4、Phase 5、Phase 6 与 v2.7–v2.10 展望条目** 已完成或按计划给出结论；
当前工程处于**可运行、可联机、可运维、可扩展、门禁齐全**的交付状态。

- 版本：`2.10.0`（`project.godot` / 主菜单 / Mod 模板一致）
- 门禁：**9 套自动化门禁 + 双进程联机 + 专用服务器（含只读 Web 63 项探针）+ 挂机稳定性**，本机全部通过
- 代码：`scripts/` 83 文件 / 25,863 行；`tests/` 13 文件 / 8,374 行；`tools/` 6 文件 / 1,085 行
- 素材：程序化图集 **184 键**（512×384，支持逐键 / 分层 / 整张 `atlas.png` 外部覆盖）
- 文档：本目录 8 篇（本总结 + 7 篇专题，含公网验收清单）

## 二、版本时间线

| 版本 | Tag | 主题 | 关键交付 |
|---|---|---|---|
| v2.0.0 | `v2.0.0` | 可发布状态 | P0 清零、P1 闭环、Phase 4（小地图/音频/联机/科技树/视觉）、30 日挂机 |
| v2.1.0 | `v2.1.0` | 架构与性能 | `pawn_ai`/`world`/`hud` 拆分、1000 tick 1522→**521 ms**、手术任务化、牢房囚床、世界大地图、驮畜 |
| v2.2.0 | `v2.2.0` | 表现力与叙事 | 外部像素覆盖、角色分层拼装、Mod CLI/模板/文档、帝国剧情三幕、季节灾害、情感羁绊与纪念碑 |
| v2.3.0 | `v2.3.0` | 联机与表现力 | 整张图集覆盖（地形/地板）、牢房 UI、UPnP 公网联机、装饰建筑、无头专用服务器、地址簿 |
| v2.4.0 | `v2.4.0` | 内容与联机运维 | 随机事件扩展、烤炉+两种主食+烘烤科技、俘虏审讯/赎金、地图地形底图、顾问引导、服务器状态查询 |
| v2.5.0 | `v2.5.0` | Mod 示例与运维 | 随包示例 Mod、服务器只读监控面板、新作物红薯 |
| v2.6.0 | `v2.6.0` | 氛围与态势 | 房间氛围 0–3 级、地图动态态势条与节点高亮、编织地毯/部落旗帜 |
| v2.7.0 | `v2.7.0` | 表现·内容·运维 | 医师手术动画、押送/越狱交互、地图态势扩展（9 类）、药膳+药膳学+香炉+2 随机事件、专用服务器只读 Web/日志镜像 |
| v2.8.0 | `v2.8.0` | 动画·追捕·内容·Web 历史 | 押送/救援动画、越狱追捕、装饰组合与边界装饰、熏鱼、派系专属事件、Web 历史曲线+访问口令、`world.gd` 收债、公网验收清单 |
| v2.9.0 | `v2.9.0` | 追捕可视化·派系任务链·Web 四曲线 | 小地图追捕标记、部落请托+回礼、地图派系态势、Web 人口/财富曲线与 NW_WEB_TOKEN、`world_ops.gd` 拆债 |
| v2.10.0 | `v2.10.0` | 押送队列·节庆演出·盟约与军需官·Web 时间线 | 囚车押送队列、仪式/节庆演出、动态标记动画、部落盟约、西班牙军需官、烤红薯/玉米酒/酿造术/鼓/吊床、Web 事件时间线与访问日志、`world_net/io` 拆债 |

## 三、规划条目完成情况

| 规划阶段 | 状态 | 说明 |
|---|---|---|
| Sprint A（P0 14 项） | ✅ | 寻路/穿墙/空转、增量同步、内存泄漏、UI 层级、模态与输入等 |
| Sprint B（P1 22 组） | ✅ | 战斗/健康/囚禁/联机/存档/温度/工作板等闭环 + 30 日挂机 |
| Sprint C（Phase 4 剩余 8 项） | ✅ | 小地图、统计、四总线音频、联机协作、CI、科技树、视觉差异、房间系统 |
| Phase 5（架构/性能） | ✅ | 模块拆分、性能 KPI <800 ms、外科手术任务化、牢房/囚床、世界大地图、遗迹抉择、驮畜 |
| Phase 6（表现/叙事/生态） | ✅ | 外部像素覆盖、分层角色、Mod 生态、帝国剧情、季节灾害、情感羁绊与纪念碑、公网联机调研 |
| v2.7 收尾条目 | ✅ | 手术动画、押送交互、内容扩展、只读 Web/日志镜像 |
| v2.8 展望条目 | ✅ | 押送动画、越狱追捕、装饰组合、熏鱼、派系事件、Web 历史/口令、`world.gd` 收债 |
| v2.9 展望条目 | ✅ | 越狱追捕可视化、部落请托事件链/回礼、地图派系态势、Web 四曲线与环境变量口令、`world_ops.gd` 收债 |
| v2.10 展望条目 | ✅ | 押送队列/囚车、仪式与节庆演出、动态事件标记动画、派系任务第二阶段与西班牙专属任务、更多食谱/科技/装饰、Web 事件时间线/查询参数/访问日志、`world_net.gd`/`world_io.gd` 收债 |
| 公网长局验收 | 🟡 清单化 | [ACCEPTANCE_CHECKLIST.md](ACCEPTANCE_CHECKLIST.md) 已给出可执行步骤，真实公网执行留待发版前 |

## 四、系统一览

**模拟**：地形/群系（雨林/高地/海岸/火山）× 难度（3 档）、季节（旱/雨/风暴）与天气、火灾/倒树、动物与驯化、作物（玉米/木薯/烟草/棉花/红薯）、腐败与温度、房间/地板/储物/农田/渔场。

**殖民者**：需求（饥饿/睡眠/社交/娱乐）、心情与崩溃、技能 10 项、特性、作息排班、优先级矩阵、健康（6 部位/7 类伤口/出血/感染/疾病）、护甲与耐久、义肢、外科手术（含手术动画）、情感羁绊（伴侣/师徒）、纪念碑。

**战斗与秩序**：袭击者 4 兵种、城防（墙/门/沙袋/拒马/箭孔/陷阱/瞭望塔）、征召与自动迎敌、俘虏押送（**囚车押送队列**）/劝降/审讯/赎金/越狱（囚床可视化、越狱警报、看守追捕）、尸体与安葬（纪念碑悼念仪式）。

**经济与科技**：建筑与加工配方（熏制/制皮/熬药/锻造/烤炉/药膳/熏鱼/**烤红薯/酿玉米酒**）、21 项科技（含**酿造术**）、贸易与商队、远征（5 目的地 + 遗迹分支抉择 + 驮畜）、派系外交（4 派系 + 帝国三幕主线 + 季节灾害 + 部落节庆/西班牙巡逻队 + **请托→回礼→盟约** + **西班牙军需官任务**）。

**表现**：程序化图集 184 键、角色五层拼装、押送/救援「背着走」与**囚车队列**、**仪式/节庆演出**（舞蹈/气泡/音符/烟花）、天气/光照/粒子、世界地图（地形底图 + 9 类态势 + 远征节点 + 营地告警 + **节点脉冲环**）、小地图（**动态事件扩散环**）、统计与结局。

**联机**：ENet 主机权威 4 人共治、局域网发现、房间密码/踢人/变速锁定、断线重连、UPnP 公网映射、无头专用服务器（自动存档/读档/状态查询/只读监控面板/**只读 Web：四曲线 + 事件时间线 + 查询参数 + 访问日志摘要 + 访问口令（CLI/环境变量）+ 日志镜像**）。

**扩展**：`res://data/*.json` 外置数据 + `user://mods/` 深合并、Mod 校验 CLI/模板/`samples/mod_sample` 示例包、逐键/分层/整张图集外部覆盖。

## 五、质量证据（2026-12-18 本机 Godot 4.7.2 headless）

| 门禁 | 结果 |
|---|---|
| `tests/check_assets.gd` | ✅ **804 项**（图集 184 键 / 512×384、图块唯一性、配方/科技/建筑引用、外置数据、Mod 叠加、随包示例） |
| `tests/save_compat_test.gd` | ✅ 375 项（v2 无损、真 v1 剥离、裸 v1、RNG/远征/删除索引） |
| `tests/run_unit_tests.gd` | ✅ **705 项**（P0/P1 复现 + v2.2–v2.10 全部新回归） |
| `tests/run_tests.gd` | ✅ 271 项（完整玩法链 + 顾问提示 + 存档/联机增量） |
| `tests/net_sync_test.gd` | ✅ 31 项（删除索引/回收/优先级/腐坏等增量边界） |
| `tests/ui_regress_test.gd` | ✅ **110 项**（布局/层级/滑杆/右键/科技树/自动存档/ESC/Intro/键位/小地图/多分辨率/大地图/态势/危险警报/牢房状态/请托弹窗/押送队列/办节庆/动态标记） |
| `tests/smoke_ui_test.gd` / `tests/pri_hud_test.gd` | ✅ 退出码 0（零 ObjectDB 泄漏 / 优先级交互） |
| `tests/bench_perf.gd` | ✅ 4/4（1000 tick **524.5 ms** < 800 ms；增量均值 3.6 KB；全量 420.8 KB） |
| `tests/stability_test.gd` | ✅ quick **83 项 / 54.8s**；full **96 项 / 1203.9s**（12 组合跑满 31 天，终局人口 3–9） |
| `tests/net_test.gd`（双进程） | ✅ 真实 HUD 联机、快照/增量、光标/标记、删除同步、断线处理 |
| 专用服务器冒烟 | ✅ 客户端加入 `authority=false pop=4`；`QUERY_OK`；`SERVER_PANEL_OK`；**`WEB_OK` 63 项**（/status.json、/history.json、/events.json、/access.json、四曲线、查询参数、/log、404、405、401）；stderr **0 B** |

## 六、运行、测试与构建

```bash
# 运行（编辑器内或命令行）
godot --path .                      # 图形客户端
godot --headless --path . -s tools/dedicated_server.gd -- --port 7777 --slot dedicated

# 专用服务器 + 只读 Web（浏览器打开 http://<主机IP>:7931/?token=change-me）
godot --headless --path . -s tools/dedicated_server.gd -- \
  --port 7777 --slot dedicated --web-port 7931 --web-token "change-me" \
  --log-file user://logs/dedicated.log
# 或用环境变量提供口令（不出现在进程参数里）：NW_WEB_TOKEN="change-me" godot ... --web-port 7931

# 单套门禁
godot --headless --path . -s tests/run_unit_tests.gd
# 一键全部门禁（Linux/macOS/WSL；CI 使用）
bash tools/run_tests.sh --with-net
bash tools/run_tests.sh --with-net --with-stability

# 只读 Web 面板探针（需服务器已用 --web-port/--web-token 启动）
godot --headless --path . -s tools/web_probe.gd -- --port 7931 --token change-me

# 数据表维护：修改 scripts/data/defs.gd 的 DEF_* 后重新导出
godot --headless --path . -s tools/export_defs.gd
```

## 七、已知限制

1. 本机未安装 Godot 导出模板，可执行包由 CI 产出；本地验证以 headless 门禁与导出预设为主。
2. 本机为 Windows 且无 bash，`tools/run_tests.sh` 未在本机整跑（各子门禁已逐套复验；CI 上运行）。
3. 联机为 ENet 主机权威：局域网直连、UPnP 公网映射（约 60–75% 家用路由器）、专用服务器三条路径；CGNAT 需专用服务器或端口转发。
4. 透明 UDP 中继受引擎约束（主机无法在 ENet 端口向中继出站），本版不做，结论见 [RESEARCH_PUBLIC_NET.md](RESEARCH_PUBLIC_NET.md)。
5. 美术为程序化像素图集；已支持逐键/分层/整张覆盖，手绘替换无需改代码（整张图集尺寸须为 512×384）。
6. 只读 Web 面板可用 `--web-token` 或 `NW_WEB_TOKEN` 环境变量启用口令；未启用时无鉴权，公网暴露请用防火墙/反代限制来源，或 `--web-bind 127.0.0.1` 仅本机访问。
7. 公网长局与真实断线重连需按 [ACCEPTANCE_CHECKLIST.md](ACCEPTANCE_CHECKLIST.md) 在真实公网执行一次（本机已复验双进程联机与专用服务器全链路）。
8. v2.10 新增的囚车、节庆演出与动态标记动画属于渲染层（`_draw`）：无头门禁只验证了状态层，画面效果需按
   [ACCEPTANCE_CHECKLIST.md](ACCEPTANCE_CHECKLIST.md) 第五节在带显示器的实机上人工确认一次。

## 八、交接提示

- **存档**：`user://saves/colony_<slot>.json`；v1 旧档可被 v2 读取（自动剥离未知字段），跨版本尽量向前兼容。
- **Mod**：`user://mods/<id>/data/*.json`，安装前用 `tools/mod_cli.gd validate <dir> --refs` 校验；示例见 `samples/mod_sample/`。
- **美术**：逐键 PNG 放 `user://assets/override/`；整张图集替换放 `atlas.png`（512×384，排版不变），详见 [ART_OVERRIDE.md](ART_OVERRIDE.md)。
- **专用服务器**：参数、存档、状态查询、监控面板、只读 Web（历史/口令）/日志镜像与 systemd 示例见 [DEDICATED_SERVER.md](DEDICATED_SERVER.md)。
- **公网验收**：按 [ACCEPTANCE_CHECKLIST.md](ACCEPTANCE_CHECKLIST.md) 执行并留档。

## 九、后续（可选，不在 v2.10 收口范围）

1. **验收**：按 [ACCEPTANCE_CHECKLIST.md](ACCEPTANCE_CHECKLIST.md) 在真实公网执行一次长局与断线重连验收。
2. **表现**：囚车作为可被推着走的独立载具、节庆演出扩展（乐器合奏/巡游）、大地图事件标记的更多形态。
3. **内容**：派系任务第三阶段与帝国专属任务、更多食谱/科技/装饰与中后期事件链。
4. **运维**：Web 面板的告警阈值与通知、访问日志的导出；专用服务器只读面板的更多指标。
5. **工程**：`world.gd`（约 2,980 行）继续按专题收债；若需透明中继，评估 GDExtension 或第三方中继。

## 十、收尾结论与文档索引

**收尾结论**：`DEVELOPMENT_PLAN.md` 规划内的 Sprint A/B/C、Phase 4/5/6 与 v2.7–v2.10 展望条目已全部完成；
14 项 P0、22 组 P1、8 项 Phase 4 遗留及后续四轮迭代均配有最小回归与门禁覆盖。工程处于
**可运行、可联机、可运维、可扩展、门禁齐全**的交付状态。

**质量基线（本机 Godot 4.7.2 headless）**：资源 **804** · 单测 **705** · UI **110** · 主回归 **271** ·
存档 **375** · 联机增量 **31** · 性能 **4/4（524.5 ms）** · 稳定性 **quick 83 / full 96** ·
Web 探针 **63** · 双进程联机与专用服务器链路 **PASS**，stderr 零错误。

**文档索引**：

| 文档 | 内容 |
|---|---|
| [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md) | 审计、路线图、v2.7–v2.10 迭代记录与 §33 版本收口 |
| [PROGRESS_REPORT.md](PROGRESS_REPORT.md) | 完整过程记录与各版本门禁实测 |
| [../CHANGELOG.md](../CHANGELOG.md) | 逐版本变更历史（v2.0.0 → v2.10.0） |
| [DEDICATED_SERVER.md](DEDICATED_SERVER.md) | 无头专用服务器、状态查询、只读 Web/日志镜像、systemd |
| [ACCEPTANCE_CHECKLIST.md](ACCEPTANCE_CHECKLIST.md) | 公网长局与断线重连人工验收清单 |
| [ART_OVERRIDE.md](ART_OVERRIDE.md) | 逐键/分层/整张图集的外部美术替换 |
| [MODDING.md](MODDING.md) | 外置 JSON、Mod 结构、校验 CLI 与示例包 |
| [RESEARCH_PUBLIC_NET.md](RESEARCH_PUBLIC_NET.md) | 公网联机（UPnP/中继/NAT）调研结论 |
