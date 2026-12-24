# PokerGame 项目规划入口

项目为 Godot 4 + GDScript 单人德州扑克练习游戏。桌面可离线运行，规则、对手 AI、本地教练和规则文字复盘均在本地完成；联网时，回放会自动请求 Cloudflare 服务补充文字解读。

## 当前状态（2026-12-24）

本次在既有提案上同步日周任务、挑战赛、收藏与手机竖屏方案。规范项目目录为 `/Users/jerryszz/Desktop/Projects/pokerGame`，以远端主干 `394471b` 为游戏基线，在 [PR #37](https://github.com/Jerryszz02/pokerGame/pull/37) 中继续规划。游戏仍为 **v1.4.0**。

| 项目 | 状态与证据 |
| --- | --- |
| 商店和仓库 | 已更新并核实 [itch.io](https://jerryszz02.itch.io/poker-game) 的三手教程、四张实机图、宣传片与安装说明，以及 [GitHub](https://github.com/Jerryszz02/pokerGame) 的简介、网站和主题。见[商店记录](../storefront/README.md)。游戏包和 Devlog 保持原样。 |
| 四条宣传片 | 已发布。YouTube 横版和 Shorts 已公开，小红书和 B 站均已在已发布列表核对。见[平台链接及核验结果](../promo-review/README.md)。观看和游玩效果有待观察。 |
| 下次更新 | [任务与奖励、牌局分享、手机适配](next-update.md)处于计划中。每日和每周任务分开，签到、卡背、桌布、角色皮肤和困难挑战赛先走本地存档。手机优先试 itch.io 竖屏。公开榜与原生 App 后置，未增加游戏功能或网络调用。 |

本次仅更新本索引与综合提案，附[午夜牌室外观概念稿](concepts/midnight-collection.png)和[提示词](concepts/midnight-collection.prompt.txt)。前两行沿用当日早些时候的发布记录。核对[游戏设置](../../scripts/game/match_config.gd)、[牌谱账本](../../scripts/game/practice_store.gd)、[Web 导出](../../export_presets.cfg)、AI 与教练线程，平台文档链接见提案。最小检查为 `python3 /Users/jerryszz/.agents/skills/plan-project-docs/scripts/audit_planning_docs.py --root <项目根目录>`，另核对积分样例与图片路径。

待确认项目包括试玩数值、挑战难度、手机真机启动和存档持久性。未进入实现或发布阶段，保留已有原型需求、测试与首发验收文件，不另建原生发布计划。本轮未更新商店、安装包或线上兼容性说明。

## 历史版本核对（2026-10-18）

| 层次 | 已确认事实 | 证据与边界 |
| --- | --- | --- |
| 源码基线 | 本次同步起点 `origin/main` 为 `27a0b77`（已合入 PR #34/#35 宣传片工程与标题修订），项目版本 **1.4.0**。三手教程、练习、牌谱回放、统计与成就、对手风格、地狱难度、本地教练、离线文字复盘和六维画像均已实现。 | [项目配置](../../project.godot)、[架构](../architecture.md)、[教练与雷达定义](../architecture.md#coach-and-player-style)。此提交是文档同步起点，发行包来源另见发行记录。 |
| 公开版本（2026-10-12 核验） | **itch.io 提供 v1.4.0** 网页版及 Windows/macOS 下载；**GitHub 最新正式 Release 已同步为 v1.4.0**（2026-10-12）。 | [itch.io](https://jerryszz02.itch.io/poker-game)、[GitHub v1.4.0](https://github.com/Jerryszz02/pokerGame/releases/tag/v1.4.0)、[1.4.0 发布记录](../releases/1.4.0.md)。GitHub API 读回确认为 latest、非 draft、非 prerelease；tag 指向 `cb98f0b`，7 个附件的名称、大小和 SHA-256 与原包及 manifests 一致。 |
| 自动检查 | v1.4.0 发行记录保存了规则、AI、教程、保存、语言音频、布局、soak、工具及原生/Web 包检查结果。 | [Release PR CI](https://github.com/Jerryszz02/pokerGame/actions/runs/35846894269)、[1.4.0 验证记录](../releases/1.4.0.md#verification)。这是对应发行提交的历史检查；本次未在本地重跑游戏测试，文档 PR 的 CI 结果另见该 PR。 |
| 人工验收 | 用户于 2026-10-12 反馈已做完整实测，未发现明显问题。 | [用户验收记录](../releases/2026-10-12-owner-acceptance.md)。用户没有提供 OS、架构、浏览器或逐项日志；该反馈不扩写为所有平台矩阵逐项通过。 |
| Devlog（历史发布记录） | v1.4.0 帖子已列于 itch.io 公开页面，图文及媒体保存在仓库。 | [公开 Devlog](https://jerryszz02.itch.io/poker-game/devlog/1675112/pokergame-140-learn-by-playing-your-first-three-hands)、[Devlog 文本](../releases/1.4.0-devlog.md)、[发行记录](../releases/1.4.0.md)。本次同步未发布或编辑该帖子。 |

当前玩法包括：1～5 名 AI、四档难度、四档起始筹码和四组固定盲注、**三手真实牌桌教程（G1–G3）**、自由对战、基础练习（可逐手暂停）、最多 1000 手完整牌谱及回放、本地筛选统计与成就、中英文切换、Lounge 背景音乐、牌桌音效及独立音量。旧七课进度仅保留兼容处理，已不再是教程入口。

AI 已有 169 类翻前范围、当手公开行动推断、加权 Monte Carlo 胜率和有限行动收益评估。它是本地启发式模型，不是 CFR/GTO 求解器，也没有跨场次学习；测试通过不证明职业级强度。见 [AI 设计](../architecture.md#ai-layer)与[回归边界](test-plan.md#算法与教练回归)。

未完成对局续玩、联网对战和跨设备存档未纳入当时范围。四条宣传片于 2026-10-15 完成本地交付。[PR #34](https://github.com/Jerryszz02/pokerGame/pull/34) 的工程与 [PR #35](https://github.com/Jerryszz02/pokerGame/pull/35) 的横版大字和开场修订均已合入主干。最终轮次、文件校验、主观试听边界和后续发布结果见[宣传片交付入口](../promo-review/README.md)。原分镜见[宣传计划](../promo-video-scripts.md)。

## 文档索引

| 文档 | 职责 |
| --- | --- |
| [next-update.md](next-update.md) | 日周任务、外观、积分挑战、牌局分享、竖屏 Web 方案与验收。 |
| [../storefront/README.md](../storefront/README.md) | 已采用的商店文案、实机图来源、仓库简介和本地预览。 |
| [../promo-review/README.md](../promo-review/README.md) | 公开链接、最终轮次、制作审核与试听边界。 |
| [../architecture.md](../architecture.md) | 当前规则、AI、持久化、教练和六维画像机制。 |
| [../runbook.md](../runbook.md) | 本地检查、语言音频、Cloudflare 运维、构建与网络边界。 |
| [../releases/1.4.0.md](../releases/1.4.0.md) | 当前版本的构建来源、公开渠道、Devlog 和验证限制。 |
| [../releases/2026-10-12-owner-acceptance.md](../releases/2026-10-12-owner-acceptance.md) | 本次用户完整实测反馈及证据边界。 |
| [../itchio-release.md](../itchio-release.md) | Web 构建、浏览器存储与 itch.io 发布验收表。 |
| [prd.md](prd.md) | 原型/首发需求基线，保留原始产品约束与决策背景。 |
| [technical-design.md](technical-design.md) | 原型技术约束；规则/AI/UI 分层仍生效。 |
| [test-plan.md](test-plan.md) | 核心、练习、语言、教练及云端服务的回归入口。 |
| [ui-acceptance.md](ui-acceptance.md) | 最小窗口、控件/文字、暂停与实际点击流标准。 |
| [release-plan.md](release-plan.md) | 初始桌面发布的验收门与原始范围。 |

根 [README](../../README.md) 面向玩家快速开始；[架构](../architecture.md) 与 [Runbook](../runbook.md) 说明实际实现、存档和检查命令。规划说明目标，发行记录说明对应版本的证据，不用旧文档状态代替当前代码或发布核验。

## 历史发布核对（2026-09-11）

| 层次 | 已确认事实 | 证据与边界 |
| --- | --- | --- |
| 公开版本 | **itch.io 已公开 v1.2.0**，页面提供 Run game、Windows x64 / macOS Universal ZIP 和校验文件；**GitHub latest 仍为 v1.1.0**。 | [GitHub Release](https://github.com/Jerryszz02/pokerGame/releases/tag/v1.1.0)、[itch.io 页面](https://jerryszz02.itch.io/poker-game)。本次核对页面及附件元数据，未重新下载运行。 |
| 已验证实现基线 | `0466f28`（1.2.0 实现基线，不代表后续最新主线），项目版本 **1.2.0**。AI 增强、练习功能、双语音频、Web 构建和版本准备均已合入。 | [PR #12](https://github.com/Jerryszz02/pokerGame/pull/12)～[PR #17](https://github.com/Jerryszz02/pokerGame/pull/17) 已合并；1.2.0 已在 itch.io 发布，但尚无对应 GitHub Release。 |
| 自动验证 | 该实现基线提交的规则/headless 检查、Windows 包、macOS 包和 Web 包四项 CI 作业均成功。 | [CI 运行 34560282938](https://github.com/Jerryszz02/pokerGame/actions/runs/34560282938)。桌面包自检与 Web ZIP 检查不替代实际图形界面、浏览器及 itch 内嵌验收。 |
| Web 体验 | 已记录用户本地预览未报告问题；浏览器音频和本地存档已实现，公开 itch.io 页面已提供内嵌启动入口。本次未重新执行完整音频/持久化与浏览器兼容矩阵。 | [Web 发布流程](../itchio-release.md)、[1.2.0 发布说明](../releases/1.2.0.md)。 |

## 历史首发证据

2026-09-07 首发工作定义了 R1–R9，并取消 R8 真人试玩门；该取消只描述当次首发范围，不代表体验已获验证。

- [2026-09-07 桌面验收记录](../releases/2026-09-07-desktop-acceptance.md)：当次逐门结果和未通过项，不证明今天的发布状态。
- [可选试玩记录模板](../releases/playtest-template.md)：用于后续自愿收集产品体验反馈。
- [玩家说明](../player-guide.md)、[美术规范](../art-direction.md)：已有操作与视觉参考；具体实现阶段再核对和更新相关内容。

当前发布事实需重新核对 GitHub Release/CI、对应提交和公开下载；运行状态需重新核对实际包与目标设备。不要把 Git 合并、文档计划或旧验收日志互相替代。
