# 外部像素覆盖目录（手绘美术替换）

> 适用版本：v2.2 及以后 · 对应代码：`scripts/render/sprite_override.gd`

游戏里的像素图默认由 `assets/gen_assets.py` 程序化生成到 `assets/sprites/atlas.png`。
**你不需要改这个生成器**：把同名 PNG 放进覆盖目录，运行时会优先使用它。

## 查找顺序

1. `user://assets/override/<key>.png` —— 玩家 / Mod 覆盖（优先级最高）
2. `res://assets/override/<key>.png` —— 随包发布的手绘美术
3. 程序化图集 `assets/sprites/atlas.png`

`user://` 的实际路径：

| 平台 | 路径 |
|---|---|
| Windows | `%APPDATA%\Godot\app_userdata\新世界：失落的远征\assets\override\` |
| Linux | `~/.local/share/godot/app_userdata/新世界：失落的远征/assets/override/` |
| macOS | `~/Library/Application Support/Godot/app_userdata/新世界：失落的远征/assets/override/` |

## 命名规则

文件名（去掉 `.png`）= `assets/sprites/atlas.json` 里的键。常用键：

| 类别 | 键示例 |
|---|---|
| 殖民者 | `pawn_colonist_0`、`pawn_colonist_1`、`pawn_governor_0`、`pawn_governor_1` |
| 袭击者 / 商人 | `pawn_raider_0`、`pawn_raider_1`、`pawn_trader_0` |
| 动物 | `deer`、`boar`、`turkey`、`jaguar` |
| 物品 | `it_wood`、`it_meal`、`it_arquebus`…（见 `Defs.SPRITE_OF_ITEM`） |
| 建筑 | `b_wall_wood`、`b_bed`、`b_stove`…（见 `Defs.SPRITE_OF_BUILDING`） |
| 墙体 Autotile | `b_wall_wood_auto_0` ～ `b_wall_wood_auto_15`（四位邻接掩码） |
| 作物阶段 | `crop_corn_0` ～ `crop_corn_3` |
| 特效 | `fx_fire`、`fx_flash`、`fx_arrow`、`f_soil`、`frame_overlay` |

完整键列表：`assets/sprites/atlas.json`（144 个键）。

## 尺寸

覆盖图会**拉伸绘制到 32×32 的图块目标矩形**，所以：

* 推荐 32×32 或 64×64 / 96×96 等整数倍；
* 非等比图片会被拉伸变形（例如把 64×32 放进 32×32 槽位）；
* 透明背景用 PNG alpha 通道，引擎会自动叠加。

## 生效范围

| 位置 | 是否支持覆盖 |
|---|---|
| 地图上的殖民者/动物/物品/建筑 | ✅ |
| 建造/区域/指令弹层里的建筑图标 | ✅ |
| 地面区域（农田/储物区底色）、特效 | ✅ |
| 地形/地板 TileMap 图块 | ❌（当前仍来自程序化图集，后续版本接入） |
| HUD 其它图标（资源条/按钮） | ❌（代码绘制的矢量图标） |

## 校验

```bash
# 资源门禁会扫描两个覆盖目录：
#   - 加载失败的 PNG 判失败
#   - 键不在 atlas.json（拼写错误/旧键）判失败
godot --headless --path . -s tests/check_assets.gd
```

游戏启动时也会输出覆盖数量：`CHECK_ASSETS_OVERRIDE 覆盖图 N 张`（仅门禁脚本打印）。

## 与 Mod 的关系

美术覆盖与数据 Mod 互不影响：

* 只想换画风 → 只放 PNG，不必写 `mod.json`；
* 新增物品/建筑 → 先在 `data/*.json` 里加键与精灵名，再把对应 `<key>.png` 放进覆盖目录；
* 联机时美术覆盖**不需要**两端一致（只影响显示），但数据 Mod 必须一致。
## 整张图集替换（v2.3 起，含地形/地板）

逐键覆盖只作用于**实体/建筑/作物/特效**；地形与地板走的是 `TileMapLayer` 图块，
单个键的 PNG 无法替换。要连地形一起换，就用**整张图集**：

1. 复制 `assets/sprites/atlas.png` 作为画布（512×352，16 列 × 11 行，每格 32×32）；
2. 按 `assets/sprites/atlas.json` 的坐标重绘任意格子（保持排版不变）；
3. 保存为：
   * `user://assets/override/atlas.png`（玩家/Mod，优先）
   * 或 `res://assets/override/atlas.png`（随包发布）
4. 重启游戏：基础图集、地形/地板、实体与 HUD 建造图标都会用你的图集。

规则与排查：

| 情况 | 行为 |
|---|---|
| 尺寸与内置一致（512×352） | 整体替换，`resolve_atlas()` 返回覆盖图集 |
| 尺寸不一致 | **整体拒绝**并记录错误（TileMap 图块坐标会错位），回退内置图集 |
| 同时存在逐键覆盖 | 逐键覆盖优先于整张图集（用于微调个别图块） |
| 排版与原图不同 | 能显示，但 `atlas.json` 的坐标映射仍是原排版，会错位——必须保持排版 |

校验：`godot --headless --path . -s tests/check_assets.gd` 会打印
`CHECK_ASSETS_OVERRIDE 使用整张替换图集：<路径>`，尺寸不符会直接判失败。

## 角色分层素材（v2.2 起）

殖民者不再是单张整身图，而是 5 个图层叠放（body → clothes → head → hair → hat），
手持武器仍是独立图层。因此可以只替换「帽子」或「衣服」，不必重画整个人。

| 图层 | 键 | 说明 |
|---|---|---|
| 身体 | `pawn_layer_body_m_0/1`、`pawn_layer_body_f_0/1` | 走帧 0/1；m/f 为体型 |
| 着装 | `pawn_layer_clothes_work/leather/iron/coat/raider` | 布衣 / 皮革 / 铁甲 / 总督长袍 / 袭击者 |
| 头部 | `pawn_layer_head_0..3` | 4 种肤色 |
| 头发 | `pawn_layer_hair_0..3` | 4 种发型/发色 |
| 帽饰 | `pawn_layer_hat_morion`、`pawn_layer_hat_wide` | 莫里翁钢盔 / 总督宽檐帽 |

* 分层素材必须保持与程序化版本相同的 32×32 画布与坐标，否则叠放会错位；
* 只替换某一层时，其余层仍用程序化素材，可直接混搭；
* 想完全换成手绘整体角色：替换 `pawn_colonist_0/1` 等整身键，并把分层键**留空**（不提供 PNG），引擎会自动回退整身图；
* 分层素材同样支持 `user://assets/override/` 覆盖。
