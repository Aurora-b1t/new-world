# 开发进度总结报告（v2.3.0）

> 生成日期：2026-12-08（v2.3.0 联机与表现力更新） · 分支 `main` · 项目版本 `2.3.0`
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
| Phase 5 | v2.1.0 | ✅ | 架构收债（pawn_ai/world 拆分）、1000 tick < 800ms、外科手术任务化、牢房囚床、世界大地图 + 遗迹分支抉择、驮畜负重；温湿度与衣物已先行落地 |
| Phase 6 | v2.2.0 | ✅ | 外部像素覆盖 + 角色分层拼装、Mod 校验 CLI/模板/文档、帝国剧情三幕、季节灾害、情感羁绊与纪念碑、公网联机调研 |
| v2.3 | v2.3.0 | ✅ | 整张图集覆盖（地形/地板）、牢房与俘虏管理 UI、UPnP 公网联机、装饰建筑与氛围、无头专用服务器、联机地址簿与人数上限 |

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

## 四、Phase 5（v2.1.0）交付明细

### 4.1 架构收债

- `pawn_ai.gd`（2,562 行）拆为 `scripts/sim/ai/` 9 个模块，全部 **< 500 行**：路由/需求/移动/战斗/社交/生产/制作/照料/医疗/敌对；对外 `PawnAI.*` API 与测试调用零改动。
- `world.gd` 拆出 `world_gen.gd`（地图与群系生成）与 `world_combat.gd`（命中/伤害/陷阱/死亡），world.gd 保留同名薄委托。
- `hud.gd`（1,520 行）拆为 `hud_info_card.gd` / `hud_bottom_bar.gd` / `hud_popups.gd` 三个控制器（474 / 407 / 299 行），HUD 本体 502 行只保留入口、字段与同名薄委托。
- `world.gd` 继续按专题拆出 `world_prison.gd`（133 行）、`world_events.gd`（30 行）、`world_medical.gd`（99 行），world.gd 降到 2,959 行。
- 拆分方式：静态函数模块 + 跨模块 `preload`（GDScript 允许循环 preload，已验证），避免把静态 AI 改造成实例对象带来的行为漂移。

### 4.2 性能（1000 tick < 800 ms）

| 优化项 | 手段 | 收益 |
|---|---|---|
| 分区泛洪 | 通行掩码 + 预分配索引队列的整数 BFS | 两次泛洪 638 ms → 约 100 ms |
| A* 建图 | 每格移动权重缓存（地板/门/丛林） | 2 万格建图 44 ms → 个位数 ms |
| 物资查询 | 武器/库存/餐食改扫 `ground_items()` | 单次 4.3 ms → 0.01 ms |
| 工单去重 | `_add()` O(1) 去重索引 | 每条新任务不再遍历任务表 |
| 灌木扫描 | 「成熟且在家园半径内」索引 | 700+ 株 → 十余株 |

实测：**1,522.8 ms → 467.6 ms**（Phase 5 KPI `< 800 ms`），`bench_perf` 门禁已收紧为 `< 800 ms`；新增 `tests/perf_profile.gd` 分阶段剖析工具。

### 4.3 中后期模拟深度

- **外科手术任务化**：`surgery` 只排队；医师到手术台 → 取材料 → 把伤员扶上台 → 施工 6 秒 → 安装义肢；材料优先消耗随身携带，其次仓库支取。
- **真实牢房与囚床**：封闭房间的床可设为囚床（门视为看守入口）；`escort` 工单把倒地俘虏扛进牢房；每日喂食 + 劝降（成功归化）；牢房不封闭会越狱；可随时放走；状态随存档与联机增量同步。
- **世界大地图 + 遗迹分支叙事**：`world_map_window.gd` 渲染 5 个目的地节点、连线、在途 ▲ 与详情；抵达失落遗迹弹出三选一抉择（祭坛/谨慎/撤退），影响战利品、研究点与负伤，一天未选自动按稳妥结算；事件表随快照同步。
- **驮畜负重**：成年驯化家鹿/野猪每头 +4 贸易货物容量、归途 +1 主战利品（最多 4 头）。

## 四·五、Phase 6（v2.2）起步：Mod 生态

- `scripts/data/mod_tools.gd`：Mod 目录校验（JSON 合法性、表名、必填字段、分表字段、跨表引用、新增/覆盖计数）、模板生成、目录清理、已装 Mod 列表；全部为纯函数，可在门禁里直接调用。
- `tools/mod_cli.gd`：`validate`（结构）/`validate --refs`（含配方原料与产出、建筑科技与材料、科技前置、作物产出等跨表检查）/`list`/`template`/`clean` 五个子命令；退出码 0/1 可直接接 CI。
- `docs/MODDING.md`：安装位置（Windows/Linux/macOS 的 `user://` 实际路径）、9 张表字段说明、两个可直接抄用的示例、校验流程、存档与联机注意事项。

### 4.5.4 帝国剧情链与季节灾害

- `scripts/sim/story.gd`：三幕主线（使节到访 / 朝贡要求 / 军团试探），复用 `pending_choices` 分支抉择系统；`w.story` 记录已落幕节拍、朝贡态度与收束标记，随存档与增量同步；超时按稳妥方案自动结算；外交窗口显示剧情摘要。
- 灾害（Director）：风暴季飓风（折树/损建筑/野外负伤/暴雨）、旱季蝗灾（清空农田与地面粮食）、人口≥4 后随机瘟疫；`Health` 新增「瘟疫」疾病（卧床减半恶化）。
- 单测新增 21 项（帝国剧情 15 + 灾害 6）。

### 4.5.5 情感羁绊与纪念碑

- `pawn` 新增 `partner / mentor_id / apprentice_id` 并纳入存档与全量网络包；`pawn_social.tick_daily()` 负责悬空指向清理、伴侣配对（好感 ≥85、心情 ≥55，每日 6%）与收徒（师父技能 ≥7 / 徒弟 ≤2、好感 ≥50，每日 8%）。
- 效果：伴侣在场 +4 心情；师徒在场 +2 心情、徒弟工作效率 +5%、技能成长计数翻倍；伴侣/师父/徒弟离世各有独立情绪反馈并自动断链；信息卡显示「伴侣/师父/徒弟」。
- **纪念碑**：新建筑（石 12 + 金 2），建成全队 +4 心情；已有纪念碑时任何殖民者离世触发全队「在纪念碑前悼念」+6；新增专属图块 `b_monument`（图集 163 → 164 键）。
- 单测新增 11 项（伴侣/师徒/断链/加成/纪念碑/存档往返）。
- `tools/run_tests.sh`：新增 Mod 门禁（生成模板 → 带引用校验 → 清理）。
- 单测新增 9 项：模板生成/结构校验/条目统计/坏 JSON/缺字段/引用断裂/清理。

### 4.5.2 外部像素覆盖（手绘美术替换）

- `scripts/render/sprite_override.gd`：扫描 `user://assets/override/` 与 `res://assets/override/`，同名 PNG 优先于程序化图集；用户目录优先于资源目录；提供 `has/get_tex/keys/count/errors`。
- `game_view.sprite_frame(key)` / `draw_sprite(...)`：统一解析「覆盖 or 图集」并自动把任意分辨率拉伸到 32×32；殖民者/动物/物品/建筑/特效/建造图标全部改走该入口（7 处绘制调用）。
- `docs/ART_OVERRIDE.md` + `assets/override/README.md`：命名规则、三平台路径、尺寸建议、生效范围（地形 TileMap 暂不支持）与校验方式。
- `check_assets`：扫描覆盖目录，损坏 PNG 或不在图集的键直接判失败；单测新增 7 项（扫描/取纹理/优先级/回退/删除失效）。

### 4.5.3 角色分层拼装

- `assets/gen_assets.py`：新增 19 张分层素材（躯干走帧 m/f×2、肤色头 ×4、发型 ×4、着装 ×5、帽饰 ×2），图集 144 → **163 键**；分层素材不做整体描边，避免叠加双层黑边。
- `scripts/render/pawn_look.gd`：把性别/肤色哈希/发型哈希/护甲（铁/皮/布）/头盔（莫里翁）/总督长袍解析为 5 个图层键；`supports_layers()` 在素材齐全时才启用。
- `entity_node.gd`：body→clothes→head→hair→hat 叠放（+ 手持武器），统一处理朝向翻转、倒地旋转、训练摆动与睡眠透明度；素材缺失或非殖民者自动回退旧整身精灵；每层都走 `sprite_frame()`，因此可被外部 PNG 覆盖。
- 门禁：`check_assets` 增加 19 项分层素材检查（659 项）；单测新增 10 项分层映射回归（303 项）。

## 四·六、Phase 6（v2.2.0）交付明细

| 条目 | 交付 | 回归 |
|---|---|---|
| 可替换手绘像素 | `scripts/render/sprite_override.gd` 扫描 `user://assets/override/` 与 `res://assets/override/`；`game_view.sprite_frame/draw_sprite` 统一解析并自动缩放；殖民者/动物/物品/建筑/特效/建造图标全部接入；`docs/ART_OVERRIDE.md` | 7 项 |
| 角色分层拼装 | `gen_assets.py` 新增 19 张分层素材（图集 164 键）；`pawn_look.gd` 解析 body/clothes/head/hair/hat 五层；`entity_node` 叠放并逐层支持外部覆盖，缺素材回退整身 | 10 项 |
| Mod 生态 | `scripts/data/mod_tools.gd` + `tools/mod_cli.gd`（validate/--refs/list/template/clean）+ `docs/MODDING.md`；`run_tests.sh` 增加 Mod 门禁 | 9 项 |
| 帝国剧情链 | `scripts/sim/story.gd` 三幕（使节/朝贡/军团），分支抉择 + 超时兜底 + 存档/增量同步；外交窗口摘要 | 15 项 |
| 季节灾害 | 飓风 / 蝗灾 / 瘟疫（新疾病，卧床减半恶化） | 6 项 |
| 情感羁绊与纪念碑 | 伴侣 / 师徒（心情、效率、成长加成与离世情绪）+ 纪念碑建筑（落成与悼念） | 11 项 |
| 公网联机调研 | `docs/RESEARCH_PUBLIC_NET.md`：四方案对比与「端口转发 → 自建中继 → 平台大厅」路线 | — |

## 四·七、v2.3.0 交付明细（联机与表现力）

| 条目 | 交付 | 回归 |
|---|---|---|
| 整张图集替换 | 覆盖目录 `atlas.png`（512×352）整体替换，地形/地板 TileMap 一并生效；`resolve_atlas()` 统一解析，尺寸不符整体拒绝；`check_assets` 校验并打印生效路径 | 5 项 |
| 牢房与俘虏管理 UI | 人物管理窗口新增牢房区：在押/空闲囚床统计、逐名俘虏劝降/放走、空态引导 | 3 项 |
| 公网联机（UPnP） | `public_net.gd` 后台线程探测网关/添加 UDP 映射/读取公网地址；主机面板勾选项、状态提示、复制公网地址；离开房间自动删映射；失败给出手动转发建议 | 6+2 项 |
| 专用服务器（无头联机） | `tools/dedicated_server.gd`：开房 + 新开局/读专用档 + 自动存档 + 定时退出 + 可选 UPnP；`tests/dedicated_client.gd` 冒烟客户端；`docs/DEDICATED_SERVER.md` 部署指南；CI `--with-net` 增加专用服务器门禁。**本机实测**：客户端加入 `authority=false pop=4 entities=4162`；自动存档 5 次（约 360KB）；重启同槽位 `DEDICATED_OK 读档=true`；两次运行 stderr 均为 0 字节 | 9 项 |
| 联机地址簿与人数上限 | 加入面板「最近加入」：成功加入自动记录、去重置顶、一键填入/清除、支持粘贴 ip:port；`--max-clients 1-3` 调整专用服人数；调研文档补充透明中继的引擎约束结论 | 10 项 |
| 装饰建筑与氛围 | 花坛/图腾柱/石喷泉（1/2/3 点氛围，半径 6、上限 6，心情最多 +3）；建造菜单、专属图块与数据表同步 | 8 项 |

## 五、门禁实测（2026-12-08，本机 Godot 4.7.2 headless）

| 门禁 | 脚本 | 结果 | 关键指标 |
|---|---|---|---|
| 静态与资源校验 | `tests/check_assets.gd` | ✅ **682 项**（含覆盖目录、19 个分层素材、纪念碑与装饰建筑图块） | 图集 144 键；专属图块唯一性；Autotile 16 态；外置 JSON 与 Mod 叠加 |
| 存档兼容 | `tests/save_compat_test.gd` | ✅ 375 项 | v2 无损；真 v1 剥离；裸 v1；RNG/order_cell/远征往返 |
| 仿真单元测试 | `tests/run_unit_tests.gd` | ✅ **354 项** | 14 项 P0 + P1 最小复现 + 手术任务/牢房/大地图抉择/驮畜 |
| 主回归套件 | `tests/run_tests.gd` | ✅ 268 项 | 完整玩法链 + 存档/联机增量 |
| 联机增量同步 | `tests/net_sync_test.gd` | ✅ 31 项 | 删除索引/ending_id/招降/优先级/bed_user/farm/腐坏 |
| UI 回归 | `tests/ui_regress_test.gd` | ✅ **81 项** | 布局/层级/滑杆/右键/科技树/自动存档/ESC/Intro/键位/小地图/多分辨率 + 大地图/抉择弹窗 |
| UI 冒烟 | `tests/smoke_ui_test.gd` | ✅ 退出码 0 | 科技树 18 节点、视觉差异、零 ObjectDB 泄漏 |
| 优先级 HUD | `tests/pri_hud_test.gd` | ✅ PASS | 工作矩阵渲染与交互 |
| 性能基准 | `tests/bench_perf.gd` | ✅ 4/4 | 1000 tick **521.3 ms**（硬门禁 < 800 ms）；增量均值 3.6 KB；全量 420.8 KB |
| 性能剖析 | `tests/perf_profile.gd` | ✅（工具） | tick/慢 tick/AI/查询分阶段耗时，用于回归对比 |
| 双进程联机 | `tests/net_test.gd` | ✅ PASS | 挂真实 HUD；远端标记/光标/删除同步；断线处理 |
| 挂机稳定性 | `tests/stability_test.gd` | ✅ **83（quick）/ 95（full）** | 4 群系 × 3 难度；quick 3 天（含袭击 61.8s）；full 30 天（关闭袭击 + 60 口粮/灶台/第二张床/4×4 木薯田，**12 组合全部跑满 31 天**，终局人口 3–9，v2.3 后复跑 1071.5s）；实体索引一致、无悬空 `carrying_pawn`、任务表与缓存有界、长局存档往返 |

## 六、代码与结构规模

- `scripts/` 51 个文件约 **19,300 行**；`tests/` 11 个文件约 **5,100 行**；`tools/` 新增 `run_tests.sh`、`export_defs.gd`。
- 新增数据目录 `data/`（9 个 JSON，约 22 KB）与 Mod 目录约定 `user://mods/<mod_id>/data/`。
- 程序化图集 **144 个精灵键**（新增 12 专属图块 + 32 个 Autotile 变体）。
- 性能结构优化：动物/敌对者寻路图与分区改为按需懒构建；动物追击重寻路 0.8s 节流；单机脏集合上限裁剪、`path_fail` 过期回收。

## 七、运行、测试与构建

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

## 八、后续路线（v2.4 / 后续）

1. **v2.4 内容与打磨**：新增食谱/科技/随机事件与更多装饰类别；医师手术动画、牢房与俘虏的更多交互；`world.gd`（约 3,000 行）继续按专题收债。
2. **联机运维**：专用服务器远程状态查询与只读面板、Mod 示例包、公网联机长时间稳定性验收。
3. **透明中继**：纯 GDScript 受 NAT/ENet 出站约束（见 `docs/RESEARCH_PUBLIC_NET.md` §三·五），若要做需引入 GDExtension 或第三方中继，单独立项。

## 九、已知限制

- 本机未安装 Godot 导出模板，可执行包由 CI 产出；本地仅验证 headless 门禁与导出预设配置。
- 本机为 Windows 且无 bash，`tools/run_tests.sh` 的一键门禁未在本机整跑（各子门禁已逐套手动复验）；CI 上运行。
- 美术仍为程序化像素图集，人物/地形表现力有上限；已支持整张 `atlas.png` 与逐键/分层覆盖，手绘替换无需改代码。
- 联机为 ENet 主机权威：局域网直连、UPnP 公网映射（约 60–75% 家用路由器）与专用服务器三条路径；CGNAT/双 NAT 需专用服务器或端口转发。
- 透明 UDP 中继受引擎约束（主机无法在 ENet 端口向中继出站），本版不做；结论与替代方案见 `docs/RESEARCH_PUBLIC_NET.md`。
- 挂机稳定性测试（full 30 天）约需 18 分钟，按计划在发版前/每周运行，不进入每次 CI 的默认门禁。
- `world.gd` 约 3,000 行（已拆 io/ops/rooms/net/prison/events/medical 等专题），可继续收债但非阻塞项。
