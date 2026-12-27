# Godot 工程

Godot 4（作者用 4.8；经营层只在 4.8 上跑过），纯 GDScript，节点全部在代码里创建。规则说明见 [../docs/design/current-rules.md](../docs/design/current-rules.md)，经营层的设计见 [../docs/design/ops-layer.md](../docs/design/ops-layer.md)。

## 运行

用 Godot 打开本文件夹的 `project.godot`，按 F5。菜单里可以单人开始、建房、输入 IP 加入；右上角换语言（中文 / English / 日本語）。单人的桌面每 30 秒和返回菜单时自动存档（`user://save.dat`），有存档时菜单第一块是「继续」。

命令行调试参数写在 `--` 后面：

| 参数 | 作用 |
|---|---|
| `--autostart=single` / `host` / `join` / `sling` | 跳过菜单直接进入 |
| `--seed=整数` | 固定这一局的世界 |
| `--demo=N` | 自动结掉 N 个案子再往下查两步（截图用） |
| `--shot=路径.png` | 2 秒后截图并退出 |
| `--size=宽x高` | 自测和截图用多大的窗口，不写就是设计尺寸 1600×900 |
| `--selftest` | 通过意图移动一张卡并从快照确认（联机时在加入方跑） |
| `--selftest=input` | 用合成鼠标事件把所有手势做一遍（只开调查那一层） |
| `--selftest=ops` | 用合成鼠标事件把经营层的界面点一遍：简报、叠人出击、战斗、档案库 |
| `--ops=off` | 只留调查那一层，不开经营层 |
| `--lang=zh` / `en` / `ja` | 这一次用哪种语言（不记住） |
| `--resume` | 配合 `--autostart=single`：接着存档玩 |
| `--play=N` | 机器人只发意图打到第 N 章，画面照常画。可配 `--shot`、`--open=archive`/`combat`/`brief`、`--focus=卡的种类` |
| `--life=秒数` | 到时间自动退出 |
| `--sound` | 自测、截图和 `--life` 默认静音，加上这个才出声 |

## 结构

| 文件 | 内容 |
|---|---|
| `data/defs.gd` | 规则数据：卡的种类、问号、关系、案子模板、分阶段的做法文字和数值。不出现具体的卡 |
| `core/world_gen.gd` | 每局生成真相图（人、组织、地点、物件和关系），从图里挑案子，验证可解 |
| `core/table_state.gd` | 权威桌面状态，不依赖节点，只有主机持有。上半是卡牌底层，下半是调查 |
| `core/game_state.gd` | 完整的一局 = `table_state.gd`（原样继承）+ 经营层的各个系统。只做接线，不写规则 |
| `core/ops/module.gd` | 一个系统长什么样（钩子：tick、意图、事件、能不能叠、叠上之后、点开、卡上的字、快照、存档） |
| `core/ops/campaign.gd` | 战役：章节、每章解锁什么、目标、新机制的教学排队 |
| `core/ops/agents.gd` | 特工：出身、特质、等级、七项属性、方法和训练、装备位 / 背包位、人才的接触和考核、挂名、薪水、负伤 |
| `core/ops/economy.gd` | 配方引擎（场所 + 投入 + 人 → 时间 → 产出）、筹建、联络人的报价和订单、周期结算、借来的设施 |
| `core/ops/threat.gd` | 冲突：敌意、官方注意、敌方行动的各级、对方的调查、敌对特工、违法行为和证据、行动目标和现场 |
| `core/ops/intrigue.gd` | 案子的来由：委托和任务（先查出目标，再派人动手；`missions.json` 128 种、`deeds.json` 31 种办法；三档难度 `tuning.tiers`；查清的对象变成板外的「目标」卡，可以直接对它动手）、事端（每周期害你、查到了才有别的了结办法）、会反调查的对手（警觉） |
| `core/ops/combat.gd` | 自动战斗的结算：双方武力比大小，落三档 |
| `core/ops/growth.gd` | 结案的成果、三选一（假说、入会考核共用）、人情债 |
| `core/ops/director.gd` | 节奏（安静太久就补一件事）和行情（加密货币的卖价） |
| `core/ops/archive.gd` | 档案库：见过的条目，跨局保留（`user://archive.json`） |
| `core/loc.gd` | 本地化：按键取字、带参数的消息、旧中文句子的整句和分段翻译 |
| `core/save.gd` | 存档读档 |
| `data/db.gd` | 内容数据库：读 `data/content/*.json`，并能体检（引用是否存在、文字是否齐、投入叠不叠得下） |
| `data/catalog.gd` | 卡的种类的唯一查询口（`defs.gd` 里的和内容表里的都从这里查） |
| `data/names.gd` | 专名：公司、城市、人名怎么取、怎么拼、怎么翻，并能体检 |
| `data/content/*.json` | 内容表：公司、城市、人名、卡、配方、出身、特质、方法、假说、节奏、敌人、势力、敌方行动的各级、章节、功能、报价、文件、数值。**加内容 = 加一行** |
| `data/loc/zh.json` `en.json` `ja.json` | 三种语言的文字 |
| `game/ui/archive_view.gd` | 档案库画面 |
| `game/table_view.gd` | 把快照画出来，把鼠标手势变成意图，不含规则 |
| `game/main.gd` | 菜单、联机（主机权威，端口 7777）、调试参数、手势自测 |
| `ui/ui.gd` | 界面的公共规则：字体、字号、颜色、间距、动效时长。规范见 [../docs/design/ui-guidelines.md](../docs/design/ui-guidelines.md) |
| `ui/icons.gd` | 卡面上的图标，一种卡一个；数量和状态用的小图标也在这里 |
| `ui/widgets.gd` | 界面控件：一段字、一块面板、一个按钮 |
| `ui/snd.gd` | 音效的公共规则：每个声音多大声、多久能响一次、音量三档 |
| `ui/sounds/` | 合成出来的音效。不要手改，改 `tools/make_sounds.gd` 再重跑 |
| `tools/make_sounds.gd` | 合成全部音效：`godot --headless --path . -s tools/make_sounds.gd` |
| `game/table_sound.gd` | 比较前后两帧，桌面上动了什么就响什么 |
| `game/ball_sound.gd` | 弹球拐弯就是撞上了东西（桌面和弹射场景共用） |
| `ui/fonts/` | 思源黑体和 Inter |
| `sling/sling_scene.gd` | 独立的弹射物理测试场景 |
| `tests/test_loop.gd` | 无头逻辑测试：200 个世界体检，再把规则逐条走一遍 |
| `tests/test_playthrough.gd` | 机器人在 20 个世界里各查 8 个案子：三种打法的乱点机器人、看得见真相的玩家、双人。打印每案用时和操作次数 |
| `tests/test_ops.gd` | 经营层的逻辑测试：内容和名字体检、三种语言、配方、装备位、周期、来袭、战斗进出、换章、存档 |
| `tests/test_campaign.gd` | 战役通关：机器人只发意图从序幕打到结局，打印每章用时。`--seeds=N` 跑几个种子，`--first=N` 从哪个种子起（默认 101，每个加 17），`--style=名字` 让机器人用一种极端打法（`tests/ops_bot.gd` 的 `STYLES`；多种打法的输出用 `python tests/tools/style_report.py <目录>` 并成一张表） |
| `tests/test_look.gd` | 卡面不能太像：每种卡有自己的图标、任意两个图标不太像、类和类的颜色分得开、稀有卡的渐变看得出来又不碰荧光黄、白卡黄卡和色条上的字看得清、小项不伸到卡外面、不和卡底的装备和小牌叠在一起 |
| `tools/card_sheet.gd` | 把全部卡面排成一张图：`godot --path . -s tools/card_sheet.gd -- --out=总表.png` |
| `tests/ops_bot.gd` | 上面用的机器人（也给 `--play` 用） |

调查的规则只动 `defs.gd`、`world_gen.gd` 和 `table_state.gd`；经营层的规则在 `core/ops/` 的各个系统里，内容和数值在 `data/content/`；界面只读快照。导出游戏时要把 `*.json` 加进导出过滤（现在是直接读文件）。

## 测试

```
godot --headless --path . -s tests/test_loop.gd
godot --headless --path . -s tests/test_playthrough.gd
godot --path . -- --autostart=single --selftest=input --life=60
```

三条分别应以 `RESULT: OK (0 failed)`、`RESULT: 20 / 20 通关`、`SELFTEST gestures: OK` 结束。手势自测建议加 `--seed=11 --life=120`。

加了卡、改了图标或颜色，再跑这一条，应以 `test_look: OK` 结束：

```
godot --headless --path . -s tests/test_look.gd
```

经营层另有三条（改了 `core/ops/`、`data/content/`、`data/loc/` 或经营层的界面就跑）：

```
godot --headless --path . -s tests/test_ops.gd
godot --headless --path . -s tests/test_campaign.gd -- --seeds=1 --verbose
godot --path . -- --autostart=single --seed=11 --selftest=ops --life=90
```

分别应以 `RESULT: OK (0 failed)`、`RESULT: 1 / 1 通关`、`SELFTEST ops: OK` 结束。战役那条一个种子要跑五分钟左右（`--verbose` 会打印每章用时和进度）；`--from=N` 可以跳过前 N 章，`--until=秒` 只跑到游戏内这么多秒。`--verbose` 每章多打一行体验数字（得手间隔、新事间隔、挨打、空转），含义和目标见 `docs/design/revamp.md` 第 11 节。

## 手势（都是左键）

| 交互 | 手势 |
|---|---|
| 搬动和叠放 | 拖一张卡，连同压在它下面的卡一起拿走；放到别的卡上 = 叠在一起 |
| 框选 | 空桌面上拖出一个框 = 选中框里的牌摞；拖其中一摞可整组搬走 |
| 调查 | 从特工右上角的图钉拉线到一张卡（或卡底的一张「?」小牌）上；点线中间的结 = 叫停 |
| 打开 | 点一下事务所 = 特工出来；点一下组织 = 扣着的位置牌摆出来，再点收回；点一下案卷 = 收起或展开线索板 |
| 结案 | 把黄色的答案卡叠到案卷上 |
| 收买 | 把现金叠到一个人身上（从一摞现金中间拖，只带走它下面的几张） |
| 摆出已知的事 | 点一下卡底的「…」小牌 |

右键或中键拖动平移，滚轮缩放，空格暂停，M 换音量，H 收起操作说明。

## 调试面板

游戏里按 F1 打开（或启动时加 `--debug`）。只是调试工具，不是玩法。

| 操作 | 效果 |
|---|---|
| ×1 / ×3 / ×10 | 时间倍速 |
| 「调查立刻完成」 | 正在查的全部查完 |

## 界面

- 左边：这一课的做法（原型阶段先写出来）、现金和你的人的数目（解锁后多一排：周期、应付、暴露、挂名）、本章目标和档案库的入口、手上的案子。
- 桌面：事务所、特工、案卷、线索板和板上的卡。没有告诉你该点哪的箭头；敌方行动、事端有一条白线连到它冲着的那张卡。
- 右上：工具栏（暂停、操作、切换场景、返回菜单）；下面写鼠标停着的那张卡是哪一类、每个问号的状态。特工写档案（出身、特质、等级、三种栏位、擅长、带的战术），设施写它能做的事，来袭写对手和得手的后果。固定分段：状态、属性、怎么用、能做的事，风味文本单独在最底下（见 [../docs/design/ui-guidelines.md](../docs/design/ui-guidelines.md) 7.1）。
- 盖住桌面的三样：章节简报（点「继续」收起）、战斗、档案库。
- 右下：操作说明，第一课结束后自动收起，点「操作」或按 H 打开；F1 的调试面板在它上面。
- 底部：最近发生的三件事，最新的一条最大。
- 卡顶上的色条是种类（十类各一个颜色）；卡身的底色：白 = 外面的人和东西，黑（和面板同色）= 你的，黄 = 现在要用它。用法和状态画成图标，文字在右上的说明里。
