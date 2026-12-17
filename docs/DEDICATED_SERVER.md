# 专用服务器（无头联机）· v2.10

> 适用版本：v2.3 及以后（Web/日志镜像自 v2.7 起，历史曲线/口令自 v2.8 起，四曲线与环境变量口令自 v2.9 起，事件时间线/查询参数/访问日志自 v2.10 起） · 工具：`tools/dedicated_server.gd` · 冒烟客户端：`tests/dedicated_client.gd`

局域网联机由一名玩家当主机即可；但**公网长期开服**更适合用一台常开的机器（VPS、家里的旧电脑、NAS）跑无头专用服务器：
它自己生成/读档世界、按 10 TPS 推进、广播快照与增量，玩家随时加入，不依赖房主的机器和网络。

## 一、启动

```bash
# 一台有公网 IP 的 Linux VPS（需先在安全组/防火墙放行 UDP 7777）
godot4 --headless --path . -s tools/dedicated_server.gd -- \
    --port 7777 --room "朋友的殖民地" --password "s3cret" \
    --slot dedicated --autosave 120 --speed 1
```

Windows 下把 `godot4` 换成 `Godot_v4.7.2-stable_win64_console.exe`，其余参数相同。

启动成功会打印：

```
DEDICATED_OK 端口=7777 房间=「朋友的殖民地」 存档槽=dedicated 读档=false 群系=rainforest 难度=1
DEDICATED_READY 客户端在主菜单输入 <本机IP> 与端口 7777 即可加入
```

失败时打印 `DEDICATED_FAIL <原因>` 并以退出码 1 结束（常见原因：端口被占用、缺 `--path`、参数非法）。

## 二、参数

| 参数 | 默认 | 说明 |
|---|---|---|
| `--port <n>` | 7777 | UDP 监听端口（客户端在主菜单填「主机 IP : 端口」） |
| `--room <name>` | 专用服务器 | 房间名（聊天/房间信息显示） |
| `--password <p>` | 空 | 房间密码；客户端填错会被拒绝 |
| `--slot <id>` | dedicated | 专用存档槽，文件位于 `user://saves/colony_<id>.json` |
| `--fresh` | 关 | 忽略已有存档，强制新开局 |
| `--seed <n>` | 20261207 | 新开局种子 |
| `--biome <id>` | rainforest | rainforest / highlands / coast / volcanic |
| `--difficulty <0-2>` | 1 | 平稳发展 / 荒野求生 / 铁血远征 |
| `--speed <0-3>` | 1 | 服务器初始速度（0=暂停） |
| `--autosave <秒>` | 120 | 自动存档间隔（0=关闭）；进程被杀最多丢这么久进度 |
| `--upnp` | 关 | 有公网路由器时尝试 UPnP 自动映射端口 |
| `--max-clients <1-3>` | 3 | 允许加入的副总督数量（4 人共治设计；调低可做双人服） |
| `--query-port <n>` | 游戏端口+10 | 状态查询 UDP 端口（0=自动；`--no-query` 关闭） |
| `--web-port <n>` | 0（关） | 只读 Web 面板 TCP 端口；不能与游戏/查询端口相同 |
| `--web-bind <addr>` | 0.0.0.0 | Web 面板绑定地址；本机自用可填 127.0.0.1 |
| `--web-token <s>` | 空 | 只读 Web 访问口令（v2.8）；配置后需 `?token=...`，否则 401。也可用环境变量 `NW_WEB_TOKEN`（v2.9，CLI 优先） |
| `--log-file <path>` | 空 | 运行日志镜像文件（如 `user://logs/dedicated.log`） |
| `--exit-after <秒>` | 0 | 运行指定秒数后存档退出（0=常驻；CI/自检用） |

## 三、客户端加入

1. 主菜单 →「加入房间」；
2. 「主机IP」填服务器公网地址（或局域网 IP），端口填 `--port`；
3. 有密码则填密码 →「连接」。中途加入会自动收到全量快照。

## 三·五、状态查询（v2.4）

服务器默认在 **游戏端口 + 10** 上开一个独立的 UDP 状态查询端口（`--query-port` 可改，`--no-query` 关闭）。
不占用 ENet 联机端口，也不需要加入对局：

```bash
# 命令行查询（成功退出码 0，输出 QUERY_OK / QUERY_JSON）
godot4 --headless --path . -s tools/query_server.gd -- --ip 1.2.3.4 --port 7777
```

输出示例：

```
QUERY_OK 房间「朋友的殖民地」· 第 12 天 · 人口 9 · 玩家 2/3
QUERY_JSON {"day":12,"room":"朋友的殖民地","pop":9,"players":2,"max":3,"password":false,"version":"2.3.0",...}
```

主菜单「加入房间」面板也有「查询服务器」按钮：填好 IP/端口后点一下，即可看到房间名、天数、人口与在线人数，
用于确认服务器是否在线、是否需要密码。

> 查询端口需要在防火墙/安全组放行 UDP（例如 7777 游戏 + 7787 查询）。查询只返回公开信息（无存档/玩家名）。

### 只读监控面板

`tools/server_panel.gd` 在查询的基础上打印一份可读面板（`--once` 只打印一次，便于 cron/CI）：

```bash
# 每秒刷新一次
godot4 --headless --path . -s tools/server_panel.gd -- --ip 1.2.3.4 --port 7777 --interval 2
# 单次输出（CI/脚本）
godot4 --headless --path . -s tools/server_panel.gd -- --ip 1.2.3.4 --port 7777 --once
```

输出示例：

```
SERVER_PANEL_OK
房间「朋友的殖民地」· 第 12 天 · 人口 9 · 玩家 2/3
食物 3.4 天 ｜ 平均心情 61 ｜ 已研究 6 项 ｜ 敌对单位 0
最近事件：
  · 袭击被击退了！
  · 殖民者「迭戈」的砍伐提升到 8 级。
```

只读、无需密码、不加入对局；服务器未开或查询端口未放行时打印 `SERVER_PANEL_FAIL` 并以退出码 1 结束。


### 只读 Web 面板与日志镜像（v2.7）

除 UDP 查询与 CLI 面板外，专用服务器可再开一个**只读 HTTP 面板**，用浏览器即可远程查看：

```bash
godot4 --headless --path . -s tools/dedicated_server.gd -- \
    --port 7777 --slot dedicated \
    --web-port 7931 --web-bind 0.0.0.0 --web-token "change-me" \
    --log-file user://logs/dedicated.log
```

启动成功会多打印一行 `DEDICATED_WEB 只读面板 http://<本机IP>:7931/ （/status.json、/history.json、/events.json、/access.json、/log）`。

| 端点 | 内容 |
|---|---|
| `GET /` | HTML 状态页（房间/版本/天数/速度/人口/玩家/食物/心情/科技/敌对/结局 + 四条 SVG 趋势图 + **事件时间线** + **访问摘要**），每 5 秒自动刷新 |
| `GET /status.json` | 与 UDP 状态查询同构的 JSON（额外带 `"web": true`、`"auth"`）；`NWQ1` 协议字段不变 |
| `GET /history.json` | 最近 60 个每日快照（`d/pop/food/mood/wealth`），供外部监控/绘图；`?days=N`（1..60）只取最近 N 天 |
| `GET /events.json` | 世界事件时间线（v2.10）；支持 `?since=` / `?kind=` / `?limit=` |
| `GET /access.json` | 访问日志摘要（v2.10）：总数 / 按状态码 / 按路径 / 唯一 IP / 字节数 + 最近 ≤20 条 |
| `GET /log` | 运行日志镜像：启动信息、世界事件（每秒同步）、自动存档、正常退出等，最多保留 200 行；支持 `?tail=N`、`?contains=<子串>` |
| 其他路径 | `404` |
| 非 GET | `405`（只读，无任何写接口） |
| 未带/错误 token（启用口令时） | `401` |

- **日志镜像**：内存环形缓冲与 `--log-file` 同源；配置文件后每行同时写入文件，适合交给 logrotate / 采集器。
- **历史曲线（v2.8 起，v2.9 扩展）**：首页内联 SVG 显示最近 30 天的**存粮/心情/人口/财富**四条趋势（无脚本、无外链）；`/history.json` 提供最多 60 个每日快照（含 pop/wealth）。
- **访问口令（v2.8 起，v2.9 扩展）**：`--web-token <口令>` 或环境变量 `NW_WEB_TOKEN` 后所有端点都需 `?token=`；服务端不打印口令明文，只在启动行提示「已启用访问口令」；环境变量方式可避免口令出现在 `ps` 进程参数里。
- **安全**：面板只读、无鉴权；暴露到公网时请用防火墙或反向代理限制来源，或 `--web-bind 127.0.0.1` 仅本机访问。
- **探针**：CI 用 `tools/web_probe.gd -- --port 7931 --token <口令>` 校验 `/status.json` 字段、`/history.json` 快照（含 pop/wealth）、`/log` 启动行、首页 HTML 与四条 SVG 趋势图、404、只读 405 与口令 401，以及 v2.10 的事件时间线、查询参数与访问日志（63 项断言）。
- **端口**：TCP 端口可与 UDP 同号，但建议分开（示例用「游戏端口 + 若干」）；面板端口不能与游戏/查询端口相同。

#### 事件时间线 `/events.json`（v2.10）

数据来自世界事件日志（`world.events_log`，每条形如 `{"seq", "t", "txt", "kind"}`），服务端最多取最近 200 条：

| 参数 | 说明 |
|---|---|
| `since=<int>` | 只返回 `seq > since` 的事件（**不含**边界）；非法值忽略 |
| `kind=<a,b>` | 按事件 kind 过滤，逗号分隔、不区分大小写（`info` / `warn` / `danger` / `ok`）；空串或非法片段忽略，全部非法等于不过滤 |
| `limit=<1..200>` | 返回条数，默认 50；越界夹紧（`0`/负数 → 1，`>200` → 200），非法值回退 50 |

返回（按 `seq` 升序）：

```json
{"n": 2, "total": 2, "events": [
  {"seq": 0, "t": 700, "day": 1, "clock": "07:00", "kind": "info", "text": "远征队走出密林……"},
  {"seq": 1, "t": 1500, "day": 1, "clock": "15:00", "kind": "danger", "text": "一头美洲豹在营地附近出没！"}
]}
```

- `n` 为本次返回条数，`total` 为**过滤后**的总条数；`n < total` 说明被 `limit` 截断；
- `day = t / 2400 + 1`，`clock` 由 `t % 2400` 换算成 `HH:MM`（与游戏内时钟同口径）；
- `limit` 取**最新**的 N 条（与 `/log?tail=` 一致）；用 `since` 做增量轮询时若 `n < total`，可调大 `limit` 或缩小 `since` 补齐；
- 任何参数都不会让服务器崩溃：非整数、超长字符串、未知 kind 一律忽略或按空结果处理。

#### 既有端点的查询参数（v2.10）

| 端点 | 参数 | 行为 |
|---|---|---|
| `/log` | `tail=N` | 取最后 N 行（1..200，越界夹紧；非法忽略） |
| `/log` | `contains=<子串>` | 不区分大小写过滤；与 `tail` 组合时**先过滤再取最后 N 行**；空串/纯空白不过滤 |
| `/history.json` | `days=N` | 只取最近 N 天（1..60，越界夹紧；非法忽略） |

`/status.json` 不接受查询参数，`NWQ1` 协议字段保持不变（其它工具依赖它）。

#### 访问日志 `/access.json`（v2.10）

面板对**每个已响应请求**（含 401 / 404 / 405）记录一条：启动后毫秒、unix 时间、客户端 IP（`StreamPeerTCP.get_connected_host()`）、method、**不含查询串的 path**、状态码、响应字节数。环形缓冲最多 200 条，并维护聚合计数：

```json
{"total": 24, "codes": {"200": 21, "404": 1, "405": 2},
 "paths": {"/status.json": 6, "/log": 5, "/events.json": 8},
 "unique_ips": 1, "bytes": 48213,
 "recent": [{"ms": 1203, "at": 1766000000, "ip": "127.0.0.1", "method": "GET",
             "path": "/status.json", "code": 200, "bytes": 412}]}
```

- `recent` 最多 20 条、按时间升序（最后一条即最近一次请求）；环形缓冲之外的旧记录只保留聚合计数；
- **隐私**：只记录 path，**不记录查询串**，因此 `?token=<口令>` 永远不会出现在访问日志或 `/access.json` 里；也不记录请求体与任何请求头；
- 唯一 IP 统计上限 1024（防止扫描把内存撑爆）。

#### 首页（v2.10）

- **事件时间线**：最近 ≤10 条事件，带「第 N 天 HH:MM」并按 kind 上色（danger 红 / warn 黄 / ok 绿 / info 灰）；
- **访问摘要**：一行「总请求数 · 唯一 IP · 最近状态码」；
- 仍然无脚本、无外链、5 秒自动刷新；所有动态文本都过 HTML 转义。
## 四、存档与恢复

- 服务器每 `--autosave` 秒写一次 `user://saves/colony_<slot>.json`（与单机存档同一目录，但不在主菜单存档列表里）；
- 重启服务器**默认自动读档**（同一 `--slot`）；要重开新局加 `--fresh`；
- 服务器退出（`--exit-after` 到期）前会再存一次；
- 存档槽名不要含 `/`、`\`。

## 五、权限与总督

- 服务器没有本地玩家：总督仍是开局第一名殖民者（队长），所有加入的玩家都是「副总督」；
- 服务器默认**不锁**暂停/变速，任何客户端都能暂停与变速（4 人共治）；
- 房主踢人：普通主机房的「房主」是 peer 1（服务器），暂停菜单里的踢人列表逻辑对专用服务器不适用，需要踢人请重启服务器或使用密码。

## 六、部署建议

| 场景 | 做法 |
|---|---|
| 云服务器（推荐） | 放行 UDP 端口；用 systemd/nssm 守护进程；`--autosave 120` |
| 家里旧电脑 | 路由器端口转发 UDP 7777；或加 `--upnp` 让游戏尝试自动映射 |
| 仅局域网 | 不需要任何配置，直接 `--port 7777`，客户端填本机 IP |
| 首次开荒 | `--biome highlands --difficulty 2 --fresh`，想稳一点用 `--difficulty 0` |

systemd 示例：

```ini
[Unit]
Description=New World dedicated server
After=network.target

[Service]
WorkingDirectory=/srv/new-world
ExecStart=/usr/bin/godot4 --headless --path /srv/new-world -s tools/dedicated_server.gd -- --port 7777 --room "朋友的殖民地" --slot dedicated
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

## 七、限制与排查

| 现象 | 原因与处理 |
|---|---|
| 客户端 15 秒收不到快照 | 服务器未启动/端口不符/密码错误/防火墙未放行 UDP |
| `DEDICATED_FAIL 无法监听 UDP` | 端口被占用或权限不足，换 `--port` |
| 服务器日志里没 `DEDICATED_AUTOSAVE` | `--autosave 0` 或存档目录不可写 |
| 公网加入失败但局域网可以 | 未做端口转发/UPnP 失败/CGNAT；见 `docs/RESEARCH_PUBLIC_NET.md` |
| 想换世界 | 停服后删除 `user://saves/colony_<slot>.json`，或用 `--fresh` |

> 备注：专用服务器与「玩家当主机」共用同一套权威模拟与增量协议；区别只是没有本地 HUD，
> 且读档/存档由进程定时完成。
