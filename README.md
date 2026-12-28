# 帷幕事务所（stackagent）

一款在桌面上拖卡牌的特工经营游戏原型，单人或双人联机。你经营一家见不得光的事务所：查线索，把别人的人、地点和东西变成自己的，暗中掌控一家又一家组织，同时不让人顺着线查到你头上。

玩法参考 Stacklands 和密教模拟器。Godot 4.8，纯 GDScript。

*A two-player (or solo) card game prototype about running a covert agency. Pull threads to investigate, stack cards to take people, places and things, quietly take over organisations, and keep anyone from tracing it back to you. Godot 4.8, playable in Chinese, English and Japanese.*

![机器人打开局的一段：从陌生男人的死查起，到拿下第一批人和地点](docs/shots/play.gif)

上面是机器人打的开局，加速过。

## 怎么玩

整个游戏只有两个动作，规则一共八句。

- **连**：从你的人身上拉一根线到别人的卡上，远远地查。查出来的每一条关系，都会引出一张新卡。
- **叠**：把你的人叠到别人的卡上，点数够了它就归你；叠到你自己的地点上，地点就干活。

卡只有六种：人、地点、东西、现金、组织、委托。每个人只有一种本事（声望、权谋、技术、武力），一张卡要什么本事，直接画在卡上。

开场永远从一个陌生男人的死开始。之后每一局的世界都是生成的：五家组织，各有自己的人、地点、账户和彼此的关系，都在同一种“主张”下面。把每一家都变成你的，就赢了。

## 里面有什么

![第四段的桌面：线索板在左，你的卡在右；下面一排是四处设施，品红的是方法卡](docs/shots/trades-1.png)

- **十一种行业。** 药企、基金、货运、安保、贸易、医疗、银行、交易所，还有三种不法组织：贩毒集团、军火商、地下钱庄。每种有一处自己才有的招牌设施，拿到那一处就能用，不用拿下整家。
- **方法卡。** 绑架、暗杀、狙击、清洗、脱手。一摞 = 你的人 + 方法 + 目标，带哪张方法，结果就是哪一种。方法用不完，还能合并升级。
- **掩护与暴露。** 每名特工要付掩护费。动武、付不起掩护费都可能暴露；暴露了，对方派人顺着线往上查，查到事务所就输。可以蛰伏、设隔断、清洗掉自己人来断线。
- **钱也分干净和不干净。** 有的现金被追踪，花不出去，要先洗。

![组织图：你的特工、人手和管着的组织，暴露的人带警告条纹](docs/shots/cover-1.png)

## 运行

1. 装 [Godot 4.8](https://godotengine.org/)。
2. 用它打开 `godot/project.godot`，按 F5。
3. 菜单里选单人开始，或者建房、输入 IP 加入。右上角换语言（中文 / English / 日本語）。

测试和调试参数见 [godot/README.md](godot/README.md)。

## 现在的状态

这是原型，还在改。

- 规则、世界生成、联机、三种语言都能跑；自动测试和五种打法的机器人都能通关。
- **还没有真人完整试玩过最近几批改动**，平衡只有机器人的数据。
- 英文和日文没有校对过。

## 文档

| 路径 | 内容 |
|---|---|
| [docs/INDEX.md](docs/INDEX.md) | 所有文档的索引，先看这里 |
| [docs/vision.md](docs/vision.md) | 方向与核心体验 |
| [docs/design/current-rules.md](docs/design/current-rules.md) | 现在的规则 |
| [docs/design/journey.md](docs/design/journey.md) | 一路怎么做过来的，还没做的事 |
| [docs/decisions.md](docs/decisions.md) | 决策记录，按日期追加 |
| [docs/user-stories/](docs/user-stories/) | 用户故事 |
| [godot/](godot/) | Godot 工程 |
| `archive/` | 前三版的代码 |
