# 示例扩展包：蜂蜜与蜂蜜糕

一个**可直接运行**的最小 Mod 示例，演示 v2.4 的 Mod 生态：

| 文件 | 演示内容 |
|---|---|
| `mod.json` | 清单：id / 名称 / 版本 / 作者 / 目标游戏版本 / 描述 |
| `data/items.json` | 新增「蜂蜜」「蜂蜜糕」两件物品；覆盖内置「熏肉」的营养值 |
| `data/recipes.json` | 新增烤炉配方「烤蜂蜜糕」（蜂蜜 2 + 玉米 1 → 蜂蜜糕 2，出锅全队 +5 心情） |
| `data/research.json` | 新增生存系科技「养蜂」（90 研究点，无前置） |
| `data/buildings.json` | 覆盖内置「花坛」的造价与耐久（木 2 + 浆果 2，40 耐久） |

## 安装

把整个 `mod_sample` 目录复制到游戏的 `user://mods/` 下（Windows 一般是
`%APPDATA%\Godot\app_userdata\新世界：失落的远征\mods\`，macOS/Linux 见
[`docs/MODDING.md`](../../docs/MODDING.md)），重启游戏即可生效。

```bash
# 校验（结构 + 跨表引用 + 与内置表的差异统计）
godot --headless --path . -s tools/mod_cli.gd -- validate samples/mod_sample --refs
# 期望：通过，新增 4 条、覆盖 2 条
```

## 说明

- 新增**建筑/动物**需要配套图块；本示例只覆盖内置建筑，避免美术缺失。
  需要新图块时，把 PNG 放进 `user://assets/override/`（逐键覆盖，见 `docs/ART_OVERRIDE.md`）。
- 物品可以直接被配方、建筑造价、作物产出引用；跨表引用会在安装前被
  `tools/mod_cli.gd validate --refs` 校验。
- 示例包随仓库发布，CI 的 `check_assets` 会对它做一次结构+跨表校验；安装/卸载
  路径由 `tests/run_unit_tests.gd` 的 `示例 Mod` 用例覆盖。
