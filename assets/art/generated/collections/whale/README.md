# 鲸背牌室 · Whale's Back

根据已确认的概念图 B 第一排，用内置 image_gen 生成卡背、边饰和角色图集。下列为提示词摘要。

- **卡背**　Three upright pixel-art card backs on midnight blue with seafoam bubbles. A whale carrying a lit cabin, an anglerfish with a gold chip lure, and a scallop with a pearl and coral. Stepped brass borders, no lettering.
- **桌布**　Riveted brass portholes with fish and rising bubbles, branching salmon coral, transparent embroidery sprites.
- **装扮**　Keep the four poses and chip stacks of player.png. Give the same player a riveted copper diving helmet with an open face, teal suit, leather straps and brass buckles. Transparent gutters.

在 Godot 中按透明轮廓切片、分色，卡背沿用[午夜怀表](../../midnight/backs/watch.png)的黄铜外边和切角，在 128 × 192 网格上整理后用最近邻放大两倍。[原桌](../../table/poker-table.png)仅替换毡面与边饰。[主角](../../characters/player.png)每帧占 418 × 941，前三帧头顶位于 y=142，弃牌帧位于 y=182，桌沿底部均为 y=731。
