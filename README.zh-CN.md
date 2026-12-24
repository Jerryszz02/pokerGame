[English](README.md) · **简体中文**

![PokerGame 离线德州扑克](docs/media/pokergame-banner.png)

# 来一手？

**三手入门，慢慢打。哪一步拿不准，打完就回头看看。**

**深夜德州扑克（PokerGame）**是一款免费的单人德州扑克游戏。用电脑浏览器就能玩，Windows 和 macOS 版下载后可以离线玩。无需注册，没有充值，也不涉及真钱。

和 1 至 5 名 AI 对手打几手。刚才那次全下是在诈唬吗？从自己的座位回看那一刻，再切到全知视角看看对手到底拿了什么。

**[去 itch.io 游玩或下载](https://jerryszz02.itch.io/poker-game)** · [看 B 站实机演示](https://www.bilibili.com/video/BV19NSxzBEm3/) · **[GitHub 下载](https://github.com/Jerryszz02/pokerGame/releases/latest)**

**单人离线 · 1 至 5 名 AI 对手 · 四档难度 · 中英文界面**

itch.io 已公开 **v1.4.0** 网页版和 Windows/macOS 下载版，GitHub Releases 也提供同批发布包。本次新增三手引导教程：从跟着教练操作，到练习弃牌，再到自己做决定，支持中英文。v1.3.0 的对手风格、地狱难度、本地教练、回放复盘和六维画像继续保留。详见[发布记录与验证](docs/releases/1.4.0.md)。

![河牌圈轮到你行动，可以弃牌、跟注或全下](docs/media/v1.0.0/river-decision.png)

*河牌已经发完。对面又下了一注，这手还跟吗？*

## 这桌怎么玩

开局可选每人 1,000、2,000、5,000 或 10,000 筹码，以及 5/10、10/20、25/50 或 50/100 盲注；一场内盲注固定。一手接一手地打，直到你赢下整桌，或者筹码归零。没有真钱下注，也不用注册账号。下载版可离线运行，网页版需联网加载。

- **想单挑，还是坐满一桌？** 对手数量自己选，难度有简单、普通、困难和地狱四档。
- **别指望每个对手都一样。** 困难模式里，有的谨慎，有的爱加注，也有的喜欢跟。留意他们怎么下注，再决定这一手怎么打。
- **从入门到复盘。** 教练陪你打三手牌，逐步学会流程并自己做决定；练习模式可逐手暂停，结束后回放牌谱，查看本地统计和成就。
- **节奏由你定。** 动作速度可以选普通或快速，需要离开一会儿就暂停。没看清刚才谁下了多少，打开牌局记录就能查。
- **算账交给游戏。** 全下之后的边池、摊牌比大小、平局分池，都会自动处理。你只管决定下一步。

![打开牌局记录，查看这一手的行动经过](docs/media/v1.0.0/action-log.png)

*这一手谁先下了注，记录里都能找到。*

![摊牌后亮出手牌，显示底池归属](docs/media/v1.0.0/showdown.png)

*亮牌，收筹码。没赢也没关系，下一手还在等你。*

![主菜单中的对手数量和难度选项](docs/media/v1.0.0/choose-your-table.png)

*选好人数和难度，点「开始牌局」就能入座。*

## 下载后就能开桌

在 [itch.io](https://jerryszz02.itch.io/poker-game) 直接游玩网页版，或从 itch.io / [GitHub Releases](https://github.com/Jerryszz02/pokerGame/releases/tag/v1.4.0) 下载对应系统的 v1.4.0 ZIP 压缩包。GitHub 文件名包含版本号（`PokerGame-1.4.0-<target>.zip`），下表为 itch.io 的固定频道文件名。玩游戏不需要安装 Godot、.NET，也不用下载源码。

| 系统 | 下载文件 | 怎么打开 |
| --- | --- | --- |
| Windows x64 | `poker-game-windows-x64.zip`（版本 1.4.0） | 完整解压后，双击 `PokerGame.exe`。 |
| macOS | `poker-game-macos-universal.zip`（版本 1.4.0） | 解压后，打开 `PokerGame.app`。 |

用鼠标操作，显示区域至少需要 **1280 × 720**。macOS 安装包包含 Apple Silicon 和 Intel 两个版本，其中 Intel Mac 尚未单独验证。

Windows 版本未签名，macOS 版本未经 Apple 公证，第一次打开时可能遇到系统安全提示。请先阅读[发布说明与验证记录](docs/releases/1.4.0.md)，再决定是否运行。

**打到一半要走？先暂停。** 设置和打完的手牌统计会保存在本机，但当前这场对局不能存档续玩。返回主菜单或退出游戏，就要重新开桌。

## 有一手没看懂，或者发现了问题？

欢迎在 [itch.io](https://jerryszz02.itch.io/poker-game) 留言，也可以[到 GitHub 提 issue](https://github.com/Jerryszz02/pokerGame/issues)。告诉我们游戏版本、系统、对手人数和难度；如果是规则或结算问题，附一张截图或操作经过，会更容易查清楚。

游戏及宣传页面使用了部分 AI 生成的美术素材。上面的实机截图来自游戏，标题横幅是宣传图。素材来源见[第三方声明](THIRD_PARTY_NOTICES.md)和[页面素材说明](docs/storefront/README.md)。

<details>
<summary><strong>想改点东西？从源码运行</strong></summary>

v1.1.0 已包含教程、可配置筹码/盲注、牌谱回放和本地统计/成就。v1.3.0 新增本地练习提示、回放决策分析、地狱难度与六维打法画像；打开回放后先根据数值生成本地规则解读，Cloudflare AI 服务可用时自动补充云端文字，否则保留可离线使用的本地复盘。玩家无需填写密钥或点击生成按钮。开发配置见[运行手册](docs/runbook.md)，口径和验收见[教练与雷达图定义](docs/architecture.md#coach-and-player-style)。当前 v1.4.0 发布包包含上述功能及三手引导教程。当前源码与公开发布的区别见[状态与文档索引](docs/planning/README.md)。

使用 Godot 4 和 GDScript 构建。发布版本使用 **Godot 4.7.2 standard**，无需 .NET。在 macOS/Linux 上运行以下命令。

```sh
GODOT_BIN="$(python3 tools/bootstrap_godot.py)"
"$GODOT_BIN" --path .
```

或者，在 Godot 4.7.2 中导入 `project.godot` 并运行 `scenes/main.tscn`。

```sh
python3 tools/verify.py --godot "$GODOT_BIN"
```

[玩家指南](docs/player-guide.md) · [Runbook](docs/runbook.md) · [架构](docs/architecture.md) · [规划与验收](docs/planning/README.md)

</details>
