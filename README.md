# 帷幕事务所（stackagent）

一款在共享桌面上拖卡牌的双人特工经营原型。玩法参考 Stacklands 和密教模拟器：调查线索、经营组织、逐渐变强，对抗藏在表面社会之下的势力。

## 目录

| 路径 | 内容 |
|---|---|
| [docs/INDEX.md](docs/INDEX.md) | **所有文档的索引**，先看这里 |
| [docs/vision.md](docs/vision.md) | 方向与核心体验 |
| [docs/design/](docs/design/) | 现行设计：作者要求备忘、当前已实现的规则、设计历程、界面规范 |
| [docs/user-stories/](docs/user-stories/) | 用户故事，后续开发按它推进 |
| [docs/decisions.md](docs/decisions.md) | 决策记录，按日期追加 |
| [docs/research/](docs/research/) | 调研与可行性分析 |
| [docs/reference/](docs/reference/) | 早期参考资料，不作为现行依据 |
| [docs/archive/](docs/archive/) | 已被取代的旧文档 |
| [godot/](godot/) | Godot 工程，运行与测试方法见 [godot/README.md](godot/README.md) |

## 现在的状态

第四版原型（2026-12-28）：规则八句话，只有「连」（远远地查）和「叠」（当面接触、使用）。

- 开场从一个陌生男人的死开始，查出并拿到你的第一家组织（事务所和安全屋）。
- 一个世界 5 家组织，都在一种“主张”下面；每一家都归你就赢。
- 每种组织有一处招牌设施，单拿那一处就能用；常用的地点能用专线钉住。
- 动武省事但招报复，对手级别越高来的人越多、动手越快。
- 机器人五种打法都能通关；**作者还没试玩这几批改动**。

规则见 [docs/design/current-rules.md](docs/design/current-rules.md)，一路怎么做过来的见 [docs/design/journey.md](docs/design/journey.md)，还没做的事也在那里。前三版的代码在 `archive/`。
