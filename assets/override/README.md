本目录用于**随包发布**的手绘像素覆盖图（Phase 6）。

- 放一个与 `assets/sprites/atlas.json` 键同名的 PNG，运行时就会替换对应图块；
- 例：`pawn_colonist_0.png`、`b_wall_wood.png`、`crop_corn_2.png`；
- 推荐 32×32（或 64×64 等整数倍），透明背景；
- 想连地形/地板一起替换：把整张 `atlas.png`（512×352，排版不变）放到本目录或 `user://assets/override/atlas.png`；
- 玩家/Mod 还可以用 `user://assets/override/<key>.png` 覆盖这里的图（优先级更高）。

完整说明见 [docs/ART_OVERRIDE.md](../../docs/ART_OVERRIDE.md)。
校验：`godot --headless --path . -s tests/check_assets.gd`（未知键与损坏图会直接失败）。
