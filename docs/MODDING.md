# 《新世界：失落的远征》Mod 制作与校验指南

> 适用版本：v2.10.0 及以后 · 对应工具：`tools/mod_cli.gd` · 数据目录：`res://data/*.json`

游戏把 9 张核心数据表外置为 JSON，并在启动时读取：

1. `res://data/*.json`（随游戏发布的内置表）；
2. `user://mods/<mod_id>/data/*.json`（按目录名排序依次**深合并**覆盖）。

因此 Mod 不需要改游戏文件，也不需要重编译：把 JSON 放进用户目录即可。

---

## 一、安装位置与目录结构

`user://` 在本机的实际位置：

| 平台 | 路径 |
|---|---|
| Windows | `%APPDATA%\Godot\app_userdata\新世界：失落的远征\mods\` |
| Linux | `~/.local/share/godot/app_userdata/新世界：失落的远征/mods/` |
| macOS | `~/Library/Application Support/Godot/app_userdata/新世界：失落的远征/mods/` |

一个 Mod 的目录结构：

```
mods/
└── my_first_mod/
    ├── mod.json           # 元数据（可选，但强烈建议）
    ├── README.md
    └── data/
        ├── items.json     # 覆盖/新增物品
        └── recipes.json   # 覆盖/新增配方
```

* 目录名即 `mod_id`，运行期按**目录名字典序**依次叠加（后加载的覆盖先加载的）。
* `mod.json` 里没有 `enabled` 字段：放进目录即启用，删除目录即停用。
* 同名条目是**覆盖**，新键是**新增**；嵌套字典递归合并，数组整体替换。

### mod.json 字段

```json
{
  "id": "my_first_mod",
  "name": "我的第一个 Mod",
  "version": "1.0.0",
  "game_version": "2.10.0",
  "description": "新增黑曜石刀，并改写木材说明。"
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 建议 | 应与目录名一致，否则 CLI 给出警告 |
| `name` | 建议 | 界面显示名 |
| `version` | 建议 | Mod 自身版本 |
| `game_version` | 可选 | 目标游戏版本；主版本不一致时给出兼容性警告 |
| `description` | 可选 | 一句话说明 |

---

## 二、可用数据表

| 表 | 文件 | 主要字段 |
|---|---|---|
| 物品 | `data/items.json` | `name`、`cat`（food/meal/material/apparel/weapon/medicine/valuable/corpse/waste）、`desc`，可选 `nutrition`、`shelf`、`slot`、`armor`、`weapon`、`dmg`、`range`、`pref`、`dur`、`warmth`、`rain` |
| 武器 | `data/weapons.json` | `name`、`dmg`、`range`、`dur`、`pref`、`ranged` |
| 建筑 | `data/buildings.json` | `name`、`cost`（材料→数量）、`hp`，可选 `tech`、`bed`、`door`、`passable`、`cook`、`surgery`、`trap`、`spike` 等行为开关 |
| 配方 | `data/recipes.json` | `bld`（工作台）、`name`、`in`、`out`、`work` |
| 作物 | `data/crops.json` | `name`、`days`、`yield_item`、`yield_n`、`work` |
| 科技 | `data/research.json` | `name`、`branch`（survival/build/farm/med/mil/diplo/x）、`cost`、`req`、`desc` |
| 动物 | `data/animals.json` | `name`、`hp`、`speed`、`temper`、`meat`、`hides` |
| 群系 | `data/biomes.json` | `name`、`water`、`ridge`、`tree`、`berry`… |
| 难度 | `data/difficulties.json` | `name`、`start_mult`、`raid_scale`、`disease`、`spoilage` |

> 数值会按内置表的类型还原（整数仍是整数，浮点仍是浮点），不必担心 `60` 被读成 `60.0`。

### 例 1：新增一件武器物品 + 一个配方

`data/items.json`

```json
{
  "obsidian_knife": {
    "name": "黑曜石刀",
    "cat": "weapon",
    "desc": "用火山黑曜石打制的利刃。",
    "weapon": true, "dmg": 9, "range": 1.4, "pref": 2, "dur": 40
  }
}
```

`data/buildings.json`（示例工作台，如果已有同名则直接覆盖字段）

```json
{ "obsidian_forge": { "name": "黑曜石工坊", "hp": 140, "cost": { "wood": 20, "stone": 12 } } }
```

`data/recipes.json`

```json
{
  "obsidian_knife": {
    "bld": "obsidian_forge", "name": "黑曜石刀",
    "in": { "stone": 2, "wood": 1 }, "out": { "obsidian_knife": 1 }, "work": 4.0
  }
}
```

### 例 2：只改说明文案（最小 Mod）

`data/items.json`

```json
{ "wood": { "desc": "木材：建造与取暖的基础材料。" } }
```

---

## 二·五、随包示例（照抄就能跑）

仓库自带 [`samples/mod_sample/`](../samples/mod_sample/README.md)：一个可运行的最小扩展包，
包含 `mod.json`、物品/配方/科技新增与两处内置条目覆盖（新增 4 条、覆盖 2 条）。复制到
`user://mods/` 即可生效：

```bash
# 校验（结构 + 跨表引用 + 差异统计）
godot --headless --path . -s tools/mod_cli.gd -- validate samples/mod_sample --refs
```

它在 CI 中由 `check_assets` 做结构/跨表校验，`tests/run_unit_tests.gd` 还会执行
「安装 → 生效 → 卸载 → 恢复默认」的完整链路，可与自己的 Mod 对照排查。
## 三、校验与发布

### 1. 生成模板

```bash
godot --headless --path . -s tools/mod_cli.gd -- template user://mods/my_first_mod
```

生成 `mod.json` + `data/items.json` + `README.md`，改名即可用。

### 2. 校验目录（结构）

```bash
godot --headless --path . -s tools/mod_cli.gd -- validate user://mods/my_first_mod
```

检查：JSON 是否合法、表名是否受支持、条目是否为对象、`name` 等必填字段、配方的 `bld/in/out/work`、科技 `branch/cost`、作物 `days/yield_item`、动物 `hp/speed`。

### 3. 带跨表引用的校验

```bash
godot --headless --path . -s tools/mod_cli.gd -- validate user://mods/my_first_mod --refs
```

额外检查：配方的原料/产出是否都在物品表、配方工作台是否存在、建筑引用的科技与材料是否存在、科技前置是否存在、作物产出是否存在。发布前建议一定跑这一条。

### 4. 列出所有已安装 Mod

```bash
godot --headless --path . -s tools/mod_cli.gd -- list
```

输出每个 Mod 的通过状态、数据表条目数与警告/错误。退出码可直接用于 CI。

### 5. 游戏内错误上报

即使不跑 CLI，游戏启动时也会把加载失败写入 `Defs.data_errors`：

* 设置窗口底部会显示「数据/Mod 加载警告」；
* 损坏的 JSON 会被跳过并保留内置默认值，游戏仍可启动；
* 已叠加的 Mod 列表见 `Defs.mods_loaded`。

---

## 四、兼容性与注意事项

1. **数值范围**：越界的数值不会崩溃，但可能让平衡崩坏（例如 `cost` 为 0 会让建筑“免费”）。
2. **前置科技**：给新建筑加 `tech` 时，确保该科技 ID 存在，否则建筑会永远灰显。
3. **存档兼容**：Mod 新增物品/建筑会写进存档；卸载 Mod 后，存档里的相关条目会被当作未知数据忽略，不会崩档。
4. **联机**：Mod 只影响数据表，不做同步；**所有玩家必须安装同一组 Mod**，否则两端数据不一致会表现为“看到不存在的物品”。
5. **重载**：运行中修改 JSON 不会热生效，重启游戏后 `Defs.load_data()` 会重新读取。

---

## 五、进阶：用 Mod 调试平衡

- 临时把 `data/difficulties.json` 的 `start_mult` 调高，快速验证后期内容；
- 用 `data/research.json` 降低科技 `cost` 验证科技门控链路；
- 改动后用 `validate --refs` 确认没有引用断裂，再交给测试同学跑 `tests/check_assets.gd`（内置表）与 `tests/run_unit_tests.gd`（玩法回归）。
