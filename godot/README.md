# Godot 工程

Godot 4.8，纯 GDScript，节点全部在代码里创建。规则一共八句，见 [../docs/design/current-rules.md](../docs/design/current-rules.md)。上一版（调查 + 经营层）整份在 `../archive/godot-v3-ops-2026-12-27/`。

## 运行

用 Godot 打开本文件夹的 `project.godot`，按 F5。菜单里可以单人开始、建房、输入 IP 加入；右上角换语言（中文 / English / 日本語）。单人的桌面每 30 秒和返回菜单时自动存档（`user://save.dat`），有存档时菜单第一块是「继续」。

命令行调试参数写在 `--` 后面：

| 参数 | 作用 |
|---|---|
| `--autostart=single` / `host` / `join` / `sling` | 跳过菜单直接进入 |
| `--seed=整数` | 固定这一局的世界 |
| `--shot=路径.png` | 2 秒后截图并退出 |
| `--size=宽x高` | 自测和截图用多大的窗口，不写就是设计尺寸 1600×900 |
| `--selftest` | 通过意图移动一张卡并从快照确认（联机时在加入方跑） |
| `--selftest=input` | 用合成鼠标事件把所有手势做一遍 |
| `--lang=zh` / `en` / `ja` | 这一次用哪种语言（不记住） |
| `--resume` | 配合 `--autostart=single`：接着存档玩 |
| `--play=N` | 机器人只发意图打到第 N 段，画面照常画。可配 `--shot`、`--style=打法`、`--more=再走几步`、`--focus=卡的种类` |
| `--life=秒数` | 到时间自动退出 |
| `--trades` | 配 `--play`：摆出新行业的招牌设施、它们出的东西、每种方法卡 |
| `--film=文件夹` | 配 `--play`：机器人慢慢打，每隔几帧存一张半尺寸的图，拼动图用（`--frames` 存几张，`--speed` 每帧走几秒）。首页的 `docs/shots/play.gif`、`play2.gif` 是这样录的（`--from=第几段` 从那一段才开始存；存下的图用 Python 的 Pillow 拼成 gif） |
| `--sound` | 自测、截图和 `--life` 默认静音，加上这个才出声 |

## 结构

| 文件 | 内容 |
|---|---|
| `data/defs.gd` | 规则数据：卡的种类、四种图标、问号、关系、委托的问法、数值。不出现具体的卡 |
| `core/world_gen.gd` | 每局生成真相图（人、组织、地点、东西和关系），从图里挑委托，体检 |
| `core/table_base.gd` | 卡牌手感：牌摞、拿起、放下、叠、框选、弹球。不含玩法 |
| `core/table_state.gd` | 权威桌面状态，只有主机持有。八句规则、委托、四段教学、快照、存档都在这里 |
| `core/loc.gd` | 本地化：按键取字、带参数的消息、旧中文句子的整句和分段翻译 |
| `core/save.gd` | 存档读档 |
| `data/db.gd` | 读 `data/content/` 里的专名表 |
| `data/names.gd` | 专名：公司、城市、人名怎么取、怎么拼、怎么翻，并能体检 |
| `data/content/*.json` | 公司、城市、人名 |
| `data/loc/zh.json` `en.json` `ja.json` | 三种语言的文字 |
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
| `tests/test_loop.gd` | 无头逻辑测试：200 个世界体检，八句规则逐条走一遍，四段教学、上限、三种语言、存档 |
| `tests/test_playthrough.gd` | 机器人通关：五种打法各打几个世界，打印用时、来人、带人进去的比例。`--style=` 只跑一种，`--seeds=N`，`--first=N`，`--verbose` |
| `tests/bot.gd` | 上面用的机器人（也给 `--play` 用），只发意图 |
| `tests/test_look.gd` | 卡面不能太像：每种卡有自己的图标、图标不太像、颜色分得开、字看得清、小项不伸到卡外面 |
| `tools/card_sheet.gd` | 把全部卡面排成一张图：`godot --path . -s tools/card_sheet.gd -- --out=总表.png` |

规则只动 `defs.gd`、`world_gen.gd`、`table_state.gd` 和 `table_base.gd`；界面只读快照。导出游戏时要把 `*.json` 加进导出过滤（现在是直接读文件）。

## 测试

三条互不依赖，可以同时跑。逻辑测试和手势自测在一两分钟以内；机器人一种打法 6 个世界要几分钟：

```
godot --headless --path . -s tests/test_loop.gd
godot --headless --path . -s tests/test_playthrough.gd -- --style=plain
godot --path . -- --autostart=single --seed=11 --selftest=input --life=60
```

分别应以 `test_loop: OK`、`RESULT: OK`、`SELFTEST gestures: OK` 结束。调了数值就把五种打法都跑一遍（`plain`、`hasty`、`thorough`、`force`、`hermit`，开五个进程）：`plain` 至少九成通关才算过，其余的用来看哪种打法占便宜。

加了卡、改了图标或颜色，再跑这一条，应以 `test_look: OK` 结束：

```
godot --headless --path . -s tests/test_look.gd
```

## 手势（都是左键）

| 交互 | 手势 |
|---|---|
| 搬动和叠放 | 拖一张卡，连同压在它下面的卡一起拿走；放到别的卡上 = 叠在一起 |
| 框选 | 空桌面上拖出一个框 = 选中框里的牌摞；拖其中一摞可整组搬走 |
| 连 | 从你的人右上角的图钉拉线到别人的卡（或卡底的一张小牌）上；点线中间的结 = 叫停 |
| 拿 | 把你的人（和东西、现金）叠到别人的卡上 |
| 用 | 把人和材料叠到自己的地点上 |
| 交答案 | 把黄色的答案卡叠到委托上 |
| 收起组织 | 点一下组织（别人的、你的都行），它名下的卡收进去；再点摆出来 |
| 钉住地点 | 把专线（事务所造的）叠到你的一处地点上；收起组织时它留在桌上 |

右键或中键拖动平移，滚轮缩放，空格暂停，M 换音量，H 收起操作说明。

## 调试面板

游戏里按 F1 打开（或启动时加 `--debug`）。只是调试工具，不是玩法。

| 操作 | 效果 |
|---|---|
| ×1 / ×3 / ×10 | 时间倍速 |
| 「调查立刻完成」 | 正在查的全部查完 |

## 界面

- 左边：这一段多了什么、眼下的委托问的是什么、两个数（现金、离发薪几秒）；最底下是最近发生的三件事。
- 中间是线索板，放别人的卡；右边是你的桌面、委托和黑市。
- 别人的卡上方：还差几点、它认哪几种图标，下面一排点是价。空心的「?」上画着要哪种图标、几点才查得开。
- 右上：工具栏；下面写鼠标停着的那张卡是哪一类、会什么、认什么、怎么用。
- 右下：操作说明，点「操作」或按 H 打开；F1 的调试面板在它上面。
- 卡顶上的色条是种类；卡身：白 = 别人的，黑 = 你的，黄 = 现在要用它；红边 = 用到外面会留线。
