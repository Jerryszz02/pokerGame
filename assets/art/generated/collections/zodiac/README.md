# 十二生肖

依据已确认的图 A 第一排和[美术方向](../../../../../docs/art-direction.md)制作。寅虎、卯兔、辰龙及正午祥云从样张单独提取。其余图案和角色使用内置 image_gen 生成，在 Godot 中切片、整理色板并对齐原资源。

- `backs/` 按子鼠至亥猪排列，256 × 384，黄铜切角外透明。
- `tables/` 按黎明、正午、黄昏、深夜排列，1619 × 971。沿用[原桌](../../table/poker-table.png)的透明通道、木框、座位框和公共牌区。
- `skins/` 与[原主角](../../characters/player.png)相同，每张 1672 × 941，横排四格，依次为坐姿、思考、推注、弃牌。

## 生成提示摘要

| 素材 | 提示 |
| --- | --- |
| 卡背 | Match the three approved backs. A 3 × 3 sheet of red and gold Chinese papercut animals on dark burgundy lattice, clipped brass corners and curled clouds. Rat with a coin, ox, snake, horse, goat, monkey with a peach, rooster, dog, pig. No text or ranks. |
| 桌布边饰 | Isolated 16-bit gold ruyi cloud embroidery. A coral rising sun at dawn, an ivory crane crossing the setting sun at dusk, and a crescent with three stars at midnight. |
| 角色 | Keep the player’s face and all four poker poses with the same scarf, chip stacks and green ledge. Dress him in an orange tiger cap with cloud sleeves, imperial dragon brocade with a topknot, or a white rabbit cloak with red cords and a crescent clasp. |
