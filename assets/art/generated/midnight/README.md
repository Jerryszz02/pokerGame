# 午夜牌室美术资源

依据 [美术方向](../../../../docs/art-direction.md) 和 [PR #37 的概念稿](https://github.com/Jerryszz02/pokerGame/blob/a15731fff93a3e011dc82167fe970747364c56b8/docs/planning/concepts/midnight-collection.png)，用内置 image_gen 分别生成七张卡背与三套边饰。概念稿仅作参考。以下 PNG 均附同名 Godot `.import` 文件。

- `backs/` 为 256 × 384 的独立卡背。按透明轮廓裁切，统一色板、黄铜细边和切角，在 128 × 192 网格上整理后用最近邻放大两倍。等比居中显示，自定义卡背无需叠加默认的「◆」。
- `tables/` 为 1619 × 971 的完整牌桌。沿用[原桌面](../table/poker-table.png)的木框、透明通道、座位框和公共牌框，在 Godot 中对毡面分色，将新生成的边饰左右镜像排入四角。沿用原有灯光层与桌面缩放方式。
- [黑金守夜人](skins/watchman.png) 参照[原主角](../characters/player.png)和黑金斗篷设计，用内置 image_gen 生成透明角色，再在 Godot 中按原角色的基线排入 1672 × 941 图集。四格依次为坐姿、思考、推注、弃牌。

## 黑金守夜人生成提示词

> Use case: identity-preserve. Edit image 1, the original PokerGame four-pose horizontal player sprite sheet, dressing the identical player in the black and antique gold embroidered Night Watch outfit designed at bottom RIGHT of image 2. Return only ONE horizontal WIDE landscape transparent game sprite atlas with FOUR equally sized separate waist-up figures facing the camera, on a single line. Image 1 is the layout and human face reference, image 2 is the exact costume reference. Same short black hair swept aside, attentive dark eyes and gently oval face, adult, slim. Match image 2's black pointed hood with ornate gold embroidery, burgundy silk inside, warm ivory scarf, small brass pocket watch chain and clasp, and black cloak with gold embroidery. This is all ONE skin. Same seated figure in four distinct actions. From left to right: 1) sitting calm, neutral looking forward, hands out of sight. 2) contemplative with hand touching chin. 3) reaching forward pushing ONE single gold poker chip onto the table, natural anatomy. 4) lowered hood, head bowed, eyes looking down and shadowed, folded. In front of each, three short stacks of green, golden and burgundy chips resting on a very thin horizontal forest-green felt edge with brass trim, just like image 1. Keep centered at the 1/8, 3/8, 5/8 and 7/8 x positions, every character at the same scale and baseline. Separate each character from adjacent character by a narrow CLEARLY transparent gap, including separate felt segments, all fully visible with margin, no cropped heads / arms. Crisp retro 16 bit game pixel art with obvious LARGE pixel clusters, flat limited colors, confident stepped edges and black outlines just as the first sprite sheet. NO background other than true alpha. NO words, letters, cards, art board, price, ui, numerals, captions, contact shadow, scenery, rimlight, glow, soft shading or gradients. Exactly four poses featuring the identical outfit and face.

## 卡背生成提示词

按下表顺序将 `@` 替换为 1 到 7，将 `%` 替换为对应描述。

> Use case: style-transfer. Game asset, one standalone, perfectly flat, upright playing-card BACK sprite in portrait 2:3 ratio. Use the reference sheet for the design of ONLY card number @ in the top row, counted from the left. Redraw at high fidelity as a single production-ready pixel-art sprite. % Match the reference silhouette, mood, palette and corner ornaments. Large high-contrast simple center symbol, easily readable even at 32 px wide. Crisp retro low-resolution pixel clusters on a 64 by 96 logical pixel grid enlarged with nearest neighbor, limited colors, dark ink outlines, clean stepped shading, very quiet flat background. Outer perimeter is a thin continuous antique brass #CBA14D pixel border with tiny clipped corners and inset dark keyline, flush to the edge of the card. Center the single complete 2:3 card occupying almost the entire portrait canvas with only a small transparent safety margin on all four sides, no crop. Opaque inside the card. True transparent alpha outside the card. No drop shadow, no halo, no glows, no soft gradients, no type, numerals, lettering, ranks, poker suits, UI, watermarks, other cards, people, tables or environment. No perspective or tilt.

| 文件 | 名称 | 描述 |
| --- | --- | --- |
| `lantern.png` | 窗边灯火 | A warm brass hanging oil lamp, dark green shade, bright ivory flame behind yellow glass, with gold ivy climbing the corners on deep bottle green. |
| `moon.png` | 月落长河 | A luminous ivory crescent moon open to the left above a horizontal broken reflection on midnight navy water, four small stars, muted blue-grey curling waves in the corners. |
| `rose.png` | 酒红玫瑰 | One large bold blooming wine-red rose with scarlet highlights, angular ochre leaves on a curved golden stem, a falling petal, small gold thorn flourishes in the corners, deep dark burgundy background. |
| `crane.png` | 青纸鹤 | Ivory folded origami paper crane in side profile facing left, long angular neck, wings and tail and sharp contrasting folds. Thin brass Art Deco sun rays above and below, geometric stepped corners on dark teal. |
| `fox.png` | 狐面 | Front-facing pointed cream kitsune fox mask, vermilion face markings and two dangling red tassels against pine green with restrained brass bamboo leaf corners. |
| `raven.png` | 蚀日渡鸦 | A black raven in profile with beak pointed upward to the right, soaring with both wings spread wide, edged with slate feather highlights, silhouetted against a blazing vermilion ring of a solar eclipse. Smoky gray cloud curls in the corners of a charcoal field. Keep the raven legible. |
| `watch.png` | 午夜怀表 | Ornate brass pocket watch, ring and crown above a large ivory clock face, simple black hour tick marks only, two black hands at 10:10. Small gold scrollwork in corners on near black. No numbers. |

## 桌布边饰生成提示词

将 `@` 和 `%` 分别替换为参考位置与描述。

> Use case: style-transfer. Asset type: an isolated single horizontal ornamental embroidered motif sprite for use on a poker table felt corner in a pixel art game. Reference image is a style guide. Use ONLY the ornament on the left end of the @ felt in the bottom left of the guide. Redraw this single decorative motif as an original high quality isolated sprite on a genuinely transparent background. % No other elements, no frame, no felt, no background fill. Only the embroidery, full silhouette in frame with safety margin. Landscape, wide 2.2:1 ornament. Crisp 16-bit pixel art with large clean stepped clusters, limited flat colors, 1-pixel detailing on a logical 96 x 44 pixel grid enlarged with nearest neighbor. No soft shadows, antialiasing, drop shadows, gradients or glows. No table, no person, cards, text, poker suits, lettering or UI.

| 文件 | 名称 | 参考位置 | 描述 |
| --- | --- | --- | --- |
| `ivy.png` | 常春藤绿 | first green | One graceful trailing ivy vine in a flowing shallow S curve, curving up at the left and tapering horizontally toward the right, with five beautiful clearly separated golden-green five-pointed ivy leaves in different sizes with angular gold veins, delicate twining tendrils. Antique brass, old gold and muted olive only. |
| `tide.png` | 深海潮汐 | second blue | A single horizontal ocean wave frieze, one big breaking wave cresting at left toward the right, with two successively smaller curls along the base stretching away to right. Scattered little flecks of foam, elegant woodblock style. Muted slate blue, blue gray and ivory foam. |
| `fan.png` | 绯红折扇 | third red | A single beautiful fully open Japanese folding fan viewed straight on, centered, with a small gold pivot at bottom, gold rim and radiating brass ribs, rich dark red and vermilion pleats, flanked on both sides by little stylized low red seigaiha wave arcs with a few tiny golden four-pointed sparks. |
