# 午夜快车 · Midnight Express

根据已确认的概念图 B 第二排，用内置 image_gen 生成卡背、边饰和角色图集。下列为提示词摘要。

- **卡背**　Three upright pixel-art card backs on deep merlot with stepped brass borders and Art Deco corners. A steam locomotive on curving tracks, a leather suitcase full of gold poker chips, and a station clock on a brass bracket. No lettering or numerals.
- **桌布**　A pleated red velvet drape tied with a gold tassel and a curved section of gold railway tracks in perspective. Transparent embroidery sprites.
- **装扮**　Keep the four poses and chip stacks of player.png. Give the same player a burgundy conductor’s cap with a winged badge, gold-edged lapels, red tie and white gloves. Transparent gutters.

在 Godot 中按透明轮廓切片、分色，卡背沿用[午夜怀表](../../midnight/backs/watch.png)的黄铜外边和切角，在 128 × 192 网格上整理后用最近邻放大两倍。[原桌](../../table/poker-table.png)仅替换毡面与边饰。[主角](../../characters/player.png)每帧占 418 × 941，前三帧头顶位于 y=142，弃牌帧位于 y=182，桌沿底部均为 y=731。
