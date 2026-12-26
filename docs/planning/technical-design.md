# PokerGame 技术设计

> 范围说明：本文保留原型/首发架构基线。教程、配置、牌谱回放、统计/成就、AI 策略、教练与画像的现行机制以[架构说明](../architecture.md)为准。本文对旧 profile 的描述不限制已实现的独立牌谱存储；保存已结束手牌不等于保存进行中的权威牌局。

## 多人策略规划（2026-12-26）

[大师优先开发计划](master-strategy.md)定义下一代离线训练和实战求解的边界，详细方案待确认。第一批只交付一个大师候选，第二批再从同一实现派生五档。现有 [`AiDecision.decide_offline()` 契约](../ai/strategy-contract.md)隔离实验与正式对局。下文的规则入口、可见信息、困难档组成与个性约束继续适用。

## 文档目的

本文保留原型/首发决策及后续实现必须遵守的技术边界；下列原型证据表描述历史设计，当前实现见[架构](../architecture.md)。目标是让开发者在修改规则、AI 或 UI 前，先理解状态归属、控制流和不可破坏的约束。

本文仅根据当前仓库可见内容整理；没有证据的 API、数据库、发布流程和外部依赖不做假设。

## 适用范围

适用：

- `scripts/game/` 内的牌、牌组、手牌评估、下注、边池和牌局生命周期。
- `scripts/ai/` 内的起手范围、公开行动推断、Monte Carlo、有限行动收益评估、个性配置和行动选择；现行算法边界与验收见[架构](../architecture.md#ai-layer)和[测试计划](test-plan.md#算法与教练回归)。
- `scripts/ui/main.gd` 内的菜单、设置弹窗、生成式美术组合、牌桌渲染、事件日志、玩家输入和结果面板。
- `scripts/game/local_profile.gd` 内的本地偏好与聚合统计持久化。
- `tests/test_runner.gd`、`tests/ui_layout_probe.gd` 和 `tests/ui_playthrough_probe.gd` 内的原型自动化回归方式；完整现行入口为 `tools/verify.py`。

不适用：

- Godot 导出 preset、Steamworks、iOS 签名、账号系统、数据库、联网协议或服务端架构。

## 原型/首发证据（历史基线）

| 来源 | 技术结论 |
| --- | --- |
| `AGENTS.md` | 规则、AI、UI 分层是项目约束；行动必须通过 `PokerRound.apply_action()`；摊牌必须通过 `HandEvaluator.evaluate()`。 |
| `docs/architecture.md` | 现有运行流程已明确从 UI 到规则引擎再到 AI/结算的控制流。 |
| `project.godot` | 主场景是 `res://scenes/main.tscn`，项目目标 Godot 4.7，窗口为 1280x720。 |
| `scripts/game/poker_round.gd` | `PokerRound` 是权威状态机，拥有玩家、公共牌、底池、阶段、当前行动者、赢家和边池。 |
| `scripts/ai/ai_decision.gd` | AI 只生成行动字典，依赖 `game.get_legal_actions()`、权益估计和底池赔率。 |
| `scripts/game/local_profile.gd` | `LocalProfile` 使用 Godot `ConfigFile` 规范化并保存本地偏好与聚合统计。 |
| `scripts/ui/main.gd` | UI 程序化创建节点、组合生成式 PNG 和动态文字，玩家按钮调用 `_on_action()` 后重新渲染牌桌。 |
| `docs/art-direction.md`、`assets/art/generated/README.md` | 定义视觉约束、运行时/来源文件边界和仍需生产清理的资源。 |
| `tests/test_runner.gd`、`tests/ui_layout_probe.gd`、`tests/ui_playthrough_probe.gd` | 当前验证方式包括规则/AI/配置脚本测试、菜单/桌面布局探针和窗口模式完整点击流。 |

## 关键决策

| 决策 | 理由 | 后果 |
| --- | --- | --- |
| 使用 Godot 4 + GDScript | 当前项目文件和脚本均为 Godot/GDScript；仓库规则明确不引入 C#。 | 后续逻辑应继续用 GDScript，避免增加 Mono/C# 项目复杂度。 |
| 本地规则与 AI | 原型 v1 无 API、LLM、联网、账号、Steamworks；现行版本已有获授权的云端文字复盘。 | 本地玩法可离线；复盘服务边界与凭据只由[架构](../architecture.md)及 [Runbook](../runbook.md)定义，新增外部调用仍须明确需求。 |
| `PokerRound` 作为唯一规则入口 | 下注合法性、阶段推进、筹码和底池必须集中校验。 | UI 和 AI 不能直接改写扑克状态。 |
| `HandEvaluator` 作为摊牌入口 | 手牌比较需要统一排序和 kicker 逻辑。 | 不允许在 UI 或 AI 中重新实现摊牌比较。 |
| Hard AI 保持“确定形态 + 随机选择” | AGENTS 规定 preflop 用 `StartingHandTable`，postflop 用 `MonteCarlo`，个性来自 `PersonalityProfiles`。 | 可以调参，但不应绕开这些组成部分。 |
| 本地配置与牌局状态分离 | 设置和聚合统计需要跨启动保留，但不应让 UI 成为扑克规则源。 | `LocalProfile` 只保存偏好和结果汇总，不保存进行中的权威牌局。 |
| 视觉资源与动态数据分离 | 生成图片中的文字和牌值不可靠，且动态状态需要实时变化。 | PNG 负责背景、框架、角色和装饰；中文、牌值、金额、事件和结果由运行时绘制。 |
| AI 推进服从可见 UI 生命周期 | 日志、设置和暂停期间不能让延迟回调偷偷改变牌局。 | `_ai_can_advance()` 同时检查牌桌存在、暂停、日志和弹窗状态，延迟结束后执行前再次检查；回到菜单时旧回调因牌桌不存在而终止。 |

## 子系统边界

| 子系统 | 目录或文件 | 拥有内容 | 不应拥有 |
| --- | --- | --- | --- |
| 游戏规则 | `scripts/game/` | 牌、牌组、手牌评估、桌面常量、玩家状态、下注轮、事件、边池、摊牌、手牌生命周期。 | UI 节点、按钮文字、AI 风格选择。 |
| 本地配置 | `scripts/game/local_profile.gd` | 默认值、输入规范化、本地偏好和聚合统计的 `ConfigFile` 读写。 | 扑克牌局进程、玩家行动或云同步。 |
| AI | `scripts/ai/` | 起手牌评分、Monte Carlo 权益、个性参数、行动选择。 | 直接扣筹码、推进街道、结算底池。 |
| UI | `scripts/ui/main.gd` | 菜单、设置、PNG/动态文字组合、牌桌布局、音效、事件展示、输入和结果面板。 | 手牌比较、行动合法性、筹码结算。 |
| 测试 | `tests/test_runner.gd`、`tests/ui_layout_probe.gd`、`tests/ui_playthrough_probe.gd` | 规则/AI/配置回归、响应式 UI 断言和窗口模式完整点击流。 | 产品运行时逻辑。 |

## 状态和控制流

1. `main.gd` 在 `_ready()` 加载本地 profile、初始化本地音效并显示菜单。
2. 玩家可在设置弹窗查看或更新本地开关和聚合统计；开始游戏时保存 AI 数量与难度。
3. UI 调用 `PokerRound.start_new_match(ai_count, difficulty)`。
4. `PokerRound.start_next_hand()` 重置手牌状态、洗牌、发牌、收盲注、设置当前行动者并写入事件。
5. 人类回合时，UI 读取 `get_legal_actions(0)` 并只展示合法行动；点击后调用 `PokerRound.apply_action()`。
6. AI 回合在独立快照上后台计算，同时累计行动延迟；日志、可见弹窗和暂停状态阻止应用结果并冻结剩余等待时间。
7. 延迟结束且结果就绪后，核对对局代际、手牌、行动者和街道，合法结果经 `PokerRound.apply_action()` 应用；旧结果丢弃。
8. `PokerRound` 在每次行动后记录事件并推进下注轮、公共牌、无人争夺结算或摊牌。
9. `HandEvaluator` 在摊牌时评估每名仍有资格玩家的最佳五张牌。
10. UI 重新渲染纹理、动态文字、事件日志和结果面板；手牌完成后只更新一次聚合统计。

## 错误处理和 fallback

- 非当前行动者、已结束手牌、非 active 玩家或非法行动必须返回 `false`，不应部分修改状态。
- `get_legal_actions()` 对无效玩家索引或非 active 玩家返回空行动。
- AI 如果拿到空行动列表，当前实现返回 check 形状；后续如调整，仍必须让规则引擎最终校验。
- profile 缺失或字段无效时回退到 `LocalProfile.default_profile()` 和规范化值；统计重置必须经过 UI 两步确认。
- 暂停和日志状态属于 UI 生命周期，不修改规则引擎；从暂停覆盖层返回菜单后，待执行 AI 回调会因牌桌不存在而直接终止。
- 运行时资源依赖以 `main.gd` 的 `preload()` 为准；生成目录中未 preload 的图集只是候选资源。
- .NET 只属于本机 Mono Godot 运行条件；项目代码不应因此引入 C#。

## 兼容性约束

- 保持 `project.godot` 的 `run/main_scene="res://scenes/main.tscn"`，除非同步更新 README、runbook 和验证方式。
- 保持 `tests/test_runner.gd` 可由 Godot headless 直接运行。
- 保持 `assets/icon.svg` 或同步更新 `project.godot` 图标引用；新增运行时 PNG 时同步资源清单、布局探针和启动检查。
- 像素纹理保持 nearest-neighbor filtering；按钮和字段使用无抗锯齿的运行时 `StyleBoxFlat`；动态中文、牌值和金额不得固化进位图。
- 如移动端或 Steam 成为目标，需要先补 release plan 和可能的 UI/输入设计；当前文档不假设这些目标已确认。

## 任务拆分指引

| 改动类型 | 推荐入口 | 必要检查 |
| --- | --- | --- |
| 修牌型或 kicker bug | `scripts/game/hand_evaluator.gd` | 增加或更新手牌比较测试。 |
| 修下注、all-in、边池或阶段推进 | `scripts/game/poker_round.gd` | 增加行动流、边池或分池测试。 |
| 调 AI 风格或难度 | `scripts/ai/` | 确认返回行动总是合法，并补充边界测试或人工牌局烟测。 |
| 改 UI 布局或按钮 | `scripts/ui/main.gd` | 确认 UI 仍只调用规则入口，不直接改扑克状态。 |
| 改设置或统计 | `scripts/game/local_profile.gd`、`scripts/ui/main.gd` | 覆盖 profile round-trip、默认值、两步重置和每手只记一次。 |
| 改美术或 atlas | `docs/art-direction.md`、`assets/art/generated/`、`scripts/ui/main.gd` | 复核色板、切片、动态内容边界、nearest filtering、布局探针和启动检查。 |
| 改运行入口或项目配置 | `project.godot`、`scenes/main.tscn` | 同步 README、runbook 和测试命令。 |

## 非目标

- 不设计服务端、数据库、API、账号、支付或遥测。
- 不重写现有架构文档。
- 不在技术设计中重复完整美术规范；视觉约束统一维护在 `docs/art-direction.md`。
- 不定义发布路线图或导出签名步骤。

## 实现指引

- 小改动优先局部修改，不做跨目录重构。
- 新规则先在 `scripts/game/` 完成权威状态和测试，再让 UI 展示。
- 新 AI 行为只应读取公开规则状态或规则层提供的方法，避免依赖 UI 节点。
- 新 UI 控件只展示状态或提交行动，不直接维护第二份牌局状态。
- 任何新增随机性都应可通过边界测试验证输出形状和合法性。
- 本地 profile 只保存偏好和聚合结果；若未来保存当前牌局，必须先补充明确的数据设计与兼容策略。

## 验收标准

- Godot headless 测试通过。
- UI 布局探针、窗口模式完整点击流和主场景资源启动检查通过。
- 主要流程可从菜单开始完成一手牌，并验证日志、暂停/继续及返回菜单。
- 规则、AI、UI 的职责边界没有被打破。
- README、runbook 或 planning 文档在入口、命令或行为改变时同步更新。

## 当前实施与后续决策（2026-10-12）

- 完结手牌存储已实现，独立牌谱、版本兼容、幂等与保存重试机制见[架构](../architecture.md#local-persistence-and-audio)。当前牌局续玩仍未纳入已确定范围。
- 随机源可独立注入并固定种子，已用于教程、规则 soak、AI 和教练回归；生产牌局仍随机化，不能把旧“是否需要 seed”列为当前实现缺口。
- Monte Carlo、收益评估与有限搜索已有有界样本数、时间预算及取消机制；具体数值与当前性能检查见[架构](../architecture.md#ai-layer)、[测试计划](test-plan.md#性能和稳定性)。新硬件或新平台的预算需另行验证。
- 标准构建使用 Godot 4.7.2 与匹配官方模板；本机 Mono app 仅作为开发入口，项目不使用 C#。导出及工具链见 [Runbook](../runbook.md)。
- `.tscn` 子场景重构、高 DPI/无障碍新增要求、Steam 或移动平台适配均需后续明确需求，不属于既定功能未实现项。

## 首发补充契约（2026-09-07）

首发完成定义见 [release-plan.md](release-plan.md)。线程计算仅拥有快照；主线程统一提交玩家与 AI 行动。所有长期动画绑定可见节点生命周期，不依赖仍存在的主场景来间接清理。存档字段先按类型校验，临时文件写入成功后才替换旧文件；保存失败必须提示。原首发“不增加外部服务”的约束属于历史范围；现行获授权的云端文字复盘服务见[架构](../architecture.md)，不改变规则与 AI 在本地执行的边界。

测试脚本可固定 shuffle RNG，并使用独立 profile 路径；UI 脚本探针不再清空玩家战绩。标准构建固定 Godot 4.7.2 与对应官方模板；独立包自检不得依赖编辑器、外部脚本注入或源码路径。现行代码机制以 [architecture.md](../architecture.md) 为准。
