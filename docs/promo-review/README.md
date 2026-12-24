# PokerGame v1.4.0 宣传片交付

## 2026-12-24 发布记录

| 成片 | 公开链接 | 当日核对结果 |
| --- | --- | --- |
| Store | [YouTube 横版](https://www.youtube.com/watch?v=enfJ4t1vgJE) | 已公开。[itch.io 商店](https://jerryszz02.itch.io/poker-game)的视频栏和正文均指向这条成片。 |
| Shorts | [YouTube Shorts](https://www.youtube.com/shorts/3uvTnO36w8E) | 已公开。频道高级功能尚未验证，未附加关联视频。 |
| Xiaohongshu | [我做了一间免费的像素德州牌室](https://www.xiaohongshu.com/explore/6b2c898f000000000b00416b) | 已进入创作中心的已发布列表，在账号主页也能找到。 |
| Bilibili | [我做了一个免费的单机德州扑克练习室，三手入门，打完还能复盘](https://www.bilibili.com/video/BV19NSxzBEm3/) | 已完成 1080P 转码并进入已发布列表。 |

以上记录以各平台的发布状态为准。10 月交付清单中的 `published: false` 记录制作当天的状态。发布时沿用最终成片，简介保留素材署名。宣传效果需另看各平台的访问、游玩和下载数据。

## 2026-10-15 制作记录

制作时游戏源码为 `42e62f83f9b2c439eb636ac86195312e49604af0`。补录九组实机素材，用 Remotion 完成四个平台版本。录制、剪辑、技术检测与独立审核分别留存证据。

当前大字版本与配套资料位于 `export/promo/v1.4.0/production-2026-10-15/delivery-bold-titles/`，打开其中的 `index.html` 可以播放、比较和下载四个版本。大型媒体保存在 canonical 工作区的忽略目录，不进入 Git。原 `delivery/` 及旧 ZIP 保留；相邻的 `raw/`、`revisions/R0/` 至 `revisions/R3/` 保留原片、历轮成片、时间线快照和检测证据。

## 最终采用版本

最终文件身份以 [delivery-manifest.json](delivery-manifest.json) 的 SHA-256 为准；[delivery-manifest-R1.json](delivery-manifest-R1.json) 仅为上一批交付的历史记录。修改次数不包括初版 R0；每支上限三轮。

| 成片 | 画幅 / 时长 | 采用轮次 | 独立审核 | 修改次数 |
| --- | --- | --- | --- | --- |
| Store | 1920×1080 / 60 秒 | R3 | 95/100，Pass | 3 |
| Xiaohongshu | 1920×1080 / 60 秒 | R3 | 95/100，Pass | 3 |
| Bilibili | 1920×1080 / 80 秒 | R2 | 94/100，Pass | 2 |
| Shorts | 1080×1920 / 30 秒 | R0 | 93/100，Pass | 0 |

## 审核与证据边界

- [量化标准](rubric.md)：100 分制，至少 85 分且无硬性失败。八项分值为规格 10、来源 15、连续性 20、可读性 15、叙事 15、平台适配 10、声音 10、CTA 与授权 5。
- [R0 审核](review-R0.md)、[R1 复审](review-R1.md)、[R2 审核](review-R2.md)与 [R3 复审](review-R3.md)由未参与剪辑实现的独立 agent 维护，包括逐项得分、时间码、文件 SHA 和问题关闭证据。
- 三条横版第一轮修订补入可见的开始按钮与实际操作；教程反馈与对应牌面同时展示；英文主线补足摊牌；小红书结果字幕与揭晓同步；音频增加编码后的峰值余量。
- R2 根据用户反馈加入中心弹出的 5° 斜横幅和独立侧入大字；英文章节实际字身由约 54 增至 83 px，中文由约 57–58 增至 87–88 px，主要标题在 640×360 可读。新增[量化门槛](rubric-R2-addendum.md)覆盖动效、尺寸、停留时间、安全区和零遮挡，不能用总分抵消硬性失败。
- R2 的英文设置标题遮挡人数箭头；小红书字幕还遮住盲注数值，后者是本轮发现的 R1 漏检。两项在最后一次 R3 一并修复：标题拆为两行，字幕底板移至 y968 以下。R2 中文版已通过，保持 R2；Shorts 的 R0 文件 SHA 未变。
- 四条最终视频均完成 FFmpeg 全长解码、帧率 / 画幅 / 时长核对、响度 / 真峰值检测及关键帧检查。没有检测到异常黑场或长静音。
- 三条新横版的 AAC 内容哈希均与 R1 相同；源片入出点、时长、真实手牌顺序及字幕时码保持不变。
- **工具无法实际听音。** 主观音乐观感、感知爆音与音画同步仍为未验证软项，已在评分扣分。客观音频数据合格不代表已经试听通过。
- 全部画面来自 Godot 图形 MovieMaker 与真实 UI 操作，未改牌或改结果；教程展示当前三手引导中的 G1。镜头裁切、几何标题、操作圈为后期叠层；没有录制桌面鼠标。未把这些画面称为公网浏览器运行验证。

## 使用与复现

- [原始文案草稿与必要署名](publishing-copy.md)保留音乐作者、来源、许可和修改说明。各平台最终标题和正文以公开链接为准。
- [剪辑工程说明](../../tools/promo-edit/README.md)包含依赖、素材校验、Studio、渲染及检测命令。
- [来源清单](capture-manifest.json)与 [录制说明](capture-notes.md)记录九条素材、18 个 AVI / MP4 哈希、当前版本和独立存档边界。
- [工具比较](tool-choice.md)说明 Remotion、Adobe Quick Cut 和 Descript 的取舍；本次使用本地 Remotion，没有把原片上传给后两者。

运行时游戏、规则、AI、普通存档和发布配置均未修改。剪辑工具通过 `.gdignore` 与既有导出排除规则隔离。
