# 河牌渡口

依据已确认的图 A 第三排和[美术方向](../../../../../docs/art-direction.md)制作。三张卡背及牌桌上角的芦苇灯影提取自样张，下角灯影和摆渡人使用内置 image_gen 生成。用 Godot 切片、整理色板和透明轮廓。

- `backs/` 包含孤舟夜渡、翠鸟衔筹、锦鲤跃月，256 × 384，黄铜切角外透明。
- `tables/` 沿用[原桌](../../table/poker-table.png)的 1619 × 971 画布、木框、座位框和公共牌区，水面倒影置于两侧。
- `skins/` 按[原主角](../../characters/player.png)的 1672 × 941 画布横排坐姿、思考、推注、弃牌四帧。第三帧在伸出的手上方弹起一枚方孔船钱。

## 生成提示摘要

| 素材 | 提示 |
| --- | --- |
| 桌布边饰 | Isolate a golden reed arching over a warm amber hanging lantern with a broken gold reflection on water. Flat 16-bit pixel art on transparent alpha. |
| 角色 | Keep all four poker poses, chip stacks, black bangs and cream scarf. Match the boatman’s straw conical hat, straw rain cape, deep teal tunic and diagonal strap. Only in the betting pose, flick one gold square-hole fare coin into the air beside his face. |
