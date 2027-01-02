# 文档索引

状态含义：**现行** = 开发以它为准；**旧版** = 写的是以前几版的玩法，留着查作者当时的要求；**参考** = 可以借鉴，不必照做；**归档** = 已被取代，只留作记录。

## 先看这几份（现行）

| 文档 | 状态 | 说明 |
|---|---|---|
| [vision.md](vision.md) | 现行 | 题材方向、三条核心体验、不要什么 |
| [design/author-brief.md](design/author-brief.md) | 现行，**每次动手前先对照** | **作者要求备忘**：要保留的（开场、固定特工、堆叠是接触连线是远距离）、不要的（否掉的方案）、诉求、风格；都带原话 |
| [design/current-rules.md](design/current-rules.md) | 现行 | **工程里实际实现的规则**：八句话、每句的细处、教学的几段、筹建指挥所 |
| [design/journey.md](design/journey.md) | 现行，随做随记 | **设计历程**：现在的底子、走过的弯路、作者提过的每个设计问题和处理、还没做的 |
| [decisions.md](decisions.md) | 现行 | 每次定下来的事，按日期追加 |
| [design/two-verbs.md](design/two-verbs.md) | 现行，四段原型等作者试玩 | **减法方案**：规则收成八句话，只剩「连」和「叠」；砍掉什么、怎么防止再长回来；第 11 节是做原型时改了什么、机器人量到什么 |
| [design/consistency.md](design/consistency.md) | 现行 | **一致性规范**：同一件事只留一条路（脱手、放下、读条、剩余时间、说明、货架），每条由哪项检查盯着 |
| [design/ui-guidelines.md](design/ui-guidelines.md) | 现行 | **所有界面都要遵循的 UI 规范**：字体、对齐、颜色、动效、音效 |
| [../godot/README.md](../godot/README.md) | 现行 | 怎么运行、怎么测试、代码怎么分块 |

读的顺序：方向（vision）→ 作者要求备忘（author-brief，**每次动手前先对照**）→ 现行规则（current-rules）→ 设计历程（journey）。

## 需求（用户故事）

多数是给前几版写的。现在的玩法以 current-rules 为准；这些留着查作者当时要什么。

| 文档 | 状态 | 说明 |
|---|---|---|
| [user-stories/README.md](user-stories/README.md) | 现行 | 用户故事列表与写法 |
| [user-stories/US-001-onboarding.md](user-stories/US-001-onboarding.md) | 旧版 | 第一版新手引导（手把手的序章），试玩后决定重新设计 |
| [user-stories/US-002-investigation.md](user-stories/US-002-investigation.md) | 旧版 | 按新规则重做调查：卡牌底层不动，生成的世界、拉线调查、案子的线索板、组织是容器 |
| [user-stories/US-003-custody-bribe.md](user-stories/US-003-custody-bribe.md) | 旧版 | 保管的记录要过保管方、现金收买、查过的不用再查、奖励循环、双人 |
| [user-stories/US-004-long-run.md](user-stories/US-004-long-run.md) | 旧版 | 能玩很久的整体框架：经营、特工、来袭与战斗、十一章战役、档案库、三种语言 |
| [user-stories/US-005-global-cast.md](user-stories/US-005-global-cast.md) | 旧版 | 包装：公司是现实公司的改版，人物来自世界各地、各有背景 |
| [user-stories/US-006-opening.md](user-stories/US-006-opening.md) | 现行（开场已按它和 author-brief 重做） | 开场：陌生男人雇了你、交出账户、死了；查他留下的账户得到安全屋 |
| [user-stories/US-007-growth-loop.md](user-stories/US-007-growth-loop.md) | 待做（部分想法已用别的办法做了） | 长线成长：案子按类型和级别给不同的东西，查到的东西能拿下来用，经营的产出是调查的钥匙 |
| [user-stories/US-008-macro-conflict.md](user-stories/US-008-macro-conflict.md) | 作废（2026-12-28） | 作者写的三段故事原文（被破坏、清扫、生产和人才）和分解出来的需求 |
| [user-stories/US-009-survival-opening.md](user-stories/US-009-survival-opening.md) | 旧版 | 开局重做：生存压力在前、本事从事件里学、六七分钟招到人、调查有边界并接上别的玩法 |
| [user-stories/US-010-boons-and-breadth.md](user-stories/US-010-boons-and-breadth.md) | 旧版 | 三选一常驻并在序幕教会、失去所有特工即结束、生产链和买卖加深、卡和配方和事件堆量 |
| [user-stories/US-011-spy-not-foreman.md](user-stories/US-011-spy-not-foreman.md) | 旧版 | 作者试玩后的十一条：调查死者回到序幕、授权是消耗品、没有白来的钱、安全屋自己建、查到的东西派人去拿、三选一要挣来、事态和机会分色、订单数跟设施成长 |
| [user-stories/US-012-cases-have-reasons.md](user-stories/US-012-cases-have-reasons.md) | 旧版 | 案子只来自委托、事端、追查；事端查到了才有别的了结办法；会反调查的对手 |
| [user-stories/US-013-missions.md](user-stories/US-013-missions.md) | 旧版 | 委托变成任务：先查出目标，再派人动手；128 种任务、31 种办法、18 种问法、账户以外的物件 |
| [user-stories/US-014-gentler-onboarding.md](user-stories/US-014-gentler-onboarding.md) | 现行 | 引导拆成一段一样；开场教用设备凑点、用钱说服保安、蛰伏和取名 |
| [user-stories/US-015-command-post.md](user-stories/US-015-command-post.md) | 现行 | 大目标：筹建指挥所，一级接一级扩建，级别决定组织名额；特工升级变慢、有上限 |
| [user-stories/US-016-hot-topics.md](user-stories/US-016-hot-topics.md) | 现行 | 热点：十件三分钟的小事件，手上有前置才可能来，投得越多越可能中 |

## 设计稿、对账和草案

| 文档 | 状态 | 说明 |
|---|---|---|
| [design/author-asks-audit.md](design/author-asks-audit.md) | 2026-12-27 的一次对账，之后的要求看 author-brief | **对账**：作者在各处说过的要求，逐条对着现在的实现标了做到、部分、没做、做反了 |
| [design/cover.md](design/cover.md) | 2026-12-28 作者逐条定过，四步都已做进游戏 | **掩护与暴露**：你的卡用线连到事务所，暴露的卡被一站一站查过来，查到事务所就输；特工拉线管组织，组织慢慢出钱（有的是被追踪的钱）；红框的警戒卡；躲进安全屋换名字；后期的缓冲 |
| [design/economy.md](design/economy.md) | 2026-12-28 的模型和当时的实测；现在的流量看 bot-realism.md 第 12 节 | **循环和数学模型**：钱和资源从哪来到哪去，实测流量，从账上读出的需求，旧原型里能回收的点子 |
| [design/materials.md](design/materials.md) | 2026-12-30，已实现，现行规则以 current-rules.md 为准 | **素材和产线**：物资分成零件、化学品、情报三种；设施五种活；加工只有一层；每处设施的配方和纸面的账 |
| [design/production.md](design/production.md) | 2026-12-28，构思，没有实现；合成部分被 materials.md 取代 | **生产与合成**：全设施归成采、造、销、养四种活；招牌设施加一件赃物出稀有款；稀有度一张表；上限放在哪；要作者定的五件事 |
| [design/methods.md](design/methods.md) | 2026-12-28，已做进游戏 | **方法卡**：绑架、暗杀、狙击、清洗做成留在手里的卡；不消耗靠什么平衡；从哪来 |
| [design/scale-up.md](design/scale-up.md) | 草案，作者没确认，代码没动 | **规模升级**：不加规则，三套系统——卡里面有卡（组织、阵营）、方法卡当动词（绑架、暗杀、狙击、收购）、钱从账户来且对方照同样的规则办事 |
| [design/living-world.md](design/living-world.md) | 草案，2027-01-01，作者没确认；只做了第 1 步（性能） | **会自己长的世界**：组织自己开张、吞并、投靠主张；主张自己长大露面；组织数量固定所以不变慢（有实测）；分四步做，有三个问题等作者定 |
| [design/growth-loop.md](design/growth-loop.md) | 设计稿，未实现 | 长线成长循环：不知道 → 知道 → 你的；成果表、级别、锁和钥匙、线索选线、里程碑；分五步做，有六个问题等作者定 |
| [design/macro-conflict.md](design/macro-conflict.md) | 旧版的构思稿 | 宏观的冲突：废除卡组构筑，战斗自动结算；属性、方法（钥匙）、对方看得见的行动、违法行为和证据、人脉、席位争夺、舆论、敌意。取代 growth-loop 第 7 节 |
| [design/card-system-v0.1.md](design/card-system-v0.1.md) | 参考 | 十类卡牌、通用交互、线索板的功能设计（作者原稿，不必严格照做） |
| [交互与流程全盘梳理（Notion）](https://app.notion.com/p/43fcb899efcd816c8a53f1edc144ebda) | 讨论中 | 第一版的问题、设计哲学、调查机制的设计过程和还没定的问题。现在的原型按其中已定的部分实现 |

## 调研和早期参考

| 文档 | 状态 | 说明 |
|---|---|---|
| [research/power-and-conspiracy.md](research/power-and-conspiracy.md) | 参考，2026-12-27，约一半出处没逐条核对 | 现实里的隐蔽对抗、组织学和社会学、作品与阴谋论里的结社、有据可查的隐蔽历史；第 5 节把它们翻成线的种类、方法卡的行和生成的局面 |
| [research/combat-autobattle-research.md](research/combat-autobattle-research.md) | 参考 | 怪物火车式自动战斗的可行性，三个方案 |
| [research/onboarding-research-2026-12-26.md](research/onboarding-research-2026-12-26.md) | 参考 | 同类游戏的引入阶段和机制联动：堆叠生存类、推理类、特工经营和传承类桌游，带出处 |
| [research/loop-enrichment-research.md](research/loop-enrichment-research.md) | 参考 | Stacklands / 密教模拟器的机制与丰富循环的建议（针对旧循环写的） |
| [reference/agency-dream-stack-research.md](reference/agency-dream-stack-research.md) | 参考 | 事务所题材调研 |
| [reference/agency-turn-economy-design.md](reference/agency-turn-economy-design.md) | 参考 | 回合经济设计 |
| [reference/agency-turn-economy-model.xlsx](reference/agency-turn-economy-model.xlsx) | 参考 | 上一份的数值模型 |

## 归档

| 文档 | 说明 |
|---|---|
| [archive/ops-layer.md](archive/ops-layer.md) | 归档（被 two-verbs 取代）。经营层的设计：循环、十一章、特工的属性、战斗、代码怎么分块、怎么加内容、时长怎么估 |
| [archive/revamp.md](archive/revamp.md) | 归档（被 two-verbs 取代）。**改版总纲**：方针、改动清单、分期和进度、三分钟一个刺激、对方的调查、由浅入深（每章开什么） |
| [archive/opening-rebuild.md](archive/opening-rebuild.md) | 归档（被 two-verbs 取代）。**开局重做**：作者 2026-12-26 的几条指示、四条原则、前 12 分钟的时间表、五个乐趣指标、六轮迭代每轮改了什么和量到的数 |
| [archive/card-audit.md](archive/card-audit.md) | 归档，2026-12-26 的一次测量。每条配方机器人实际用了几次、哪些卡没人需要、特工活和车间活各占多少；按数据改了哪些，还有哪些量不出来 |
| [archive/bot-styles.md](archive/bot-styles.md) | 归档，2026-12-26 的一次测量。让机器人用十四种极端打法各打两个世界：哪些套路活不下去、哪些反而占便宜，据此改了什么 |
| [archive/current-rules-v1-2026-12-24.md](archive/current-rules-v1-2026-12-24.md) | 第一版原型（十类卡牌、堆叠、序章 16 步）的规则，已被取代。代码在仓库根目录的 `archive/godot-v1-2026-12-24/`；节点图式的第二版在 `archive/godot-v2-nodes-2026-12-24/` |
| [archive/current-rules-v3-ops-2026-12-27.md](archive/current-rules-v3-ops-2026-12-27.md) | 第三版（调查 + 经营层）的规则，被八句话的新版取代。代码在仓库根目录的 `archive/godot-v3-ops-2026-12-27/` |
| [archive/prototype-min-design.md](archive/prototype-min-design.md) | 第一版最小原型设计（便利店、街区、补给那套循环），已被十类卡牌循环取代 |
| [archive/shared-table-mvp-v0.2.1/](archive/shared-table-mvp-v0.2.1/) | 最早的共享桌面 MVP 规格、配置和交接说明 |

旧版的代码在仓库根目录的 `archive/`（三版 Godot 工程）。

## 试玩记录和截图

- [playtests/online-steps.md](playtests/online-steps.md)：和朋友联机试一局的步骤（虚拟局域网），连不上怎么查，玩完要记什么。
- [playtests/bot-realism.md](playtests/bot-realism.md)：机器人像不像人（加了手速、读卡、走神、暂停的四种玩家各跑 12 局），和一局里的细账：特工的时间花在哪、几名特工才够、每名特工带来多少进账、各处设施用了多少。**最新一次是 2027-01-02（第 12 节）**：五种玩家、五种打法、产线。原始输出在 `playtests/bot-realism-data/`。
- [playtests/2027-01-02-auto-orgs.md](playtests/2027-01-02-auto-orgs.md)：试做组织自己干活、并成大卡、大卡出征，和对应的生存挑战怎么配（16 组对比）。只在拷贝里试，正式代码没动，等作者定。
- [playtests/2026-12-31-seed-1068601660.md](playtests/2026-12-31-seed-1068601660.md)：作者认可流程的一把（世界 1068601660）：各段到的时间、钱的进出、为什么两小时没见到对手的主张、怎么再现。
- [playtests/2026-12-26-author.md](playtests/2026-12-26-author.md)：作者第一次打到第 4 章的反馈（没过关）和对照查到的事实。
- `shots/`：每批改动时截的图，文件名是当时改的东西。

## 约定

- 新文档放进对应文件夹，并在本页加一行。
- 文件名用小写英文加连字符；用户故事用 `US-编号-简述.md`。
- 一份文档被取代时移到 `archive/`，并在本页写明被什么取代。
- 规则改了代码，就同步改 `design/current-rules.md`；定了方向性的事，就在 `decisions.md` 追加一条；作者说的话记进 `design/author-brief.md`。
