# Godot 工程

Godot 4.8，纯 GDScript，节点全部在代码里创建。规则一共八句，见 [../docs/design/current-rules.md](../docs/design/current-rules.md)。上一版（调查 + 经营层）整份在 `../archive/godot-v3-ops-2026-12-27/`。

## 运行

用 Godot 打开本文件夹的 `project.godot`，按 F5。菜单里可以单人开始、建房、输入房间码或 IP 加入；右上角换语言（中文 / English / 日本語）。单人的桌面每 30 秒和返回菜单时自动存档（`user://save.dat`），有存档时菜单第一块是「继续」。

命令行调试参数写在 `--` 后面：

| 参数 | 作用 |
|---|---|
| `--autostart=single` / `host` / `join` / `sling` | 跳过菜单直接进入 |
| `--autostart=room` / `code` | 网上开房 / 用 `--code=房间码` 加入。加 `--eosg-transport=enet` 只在本机走一遍流程，不碰 Epic |
| `--seed=整数` | 固定这一局的世界 |
| `--shot=路径.png` | 2 秒后截图并退出 |
| `--size=宽x高` | 自测和截图用多大的窗口，不写就是设计尺寸 1600×900 |
| `--selftest` | 通过意图移动一张卡并从快照确认（联机时在加入方跑，会打印收到的快照平均多大） |
| `--selftest=input` | 用合成鼠标事件把所有手势做一遍 |
| `--lang=zh` / `en` / `ja` | 这一次用哪种语言（不记住） |
| `--resume` | 配合 `--autostart=single`：接着存档玩 |
| `--play=N` | 机器人只发意图打到第 N 段，画面照常画。段号见 `data/defs.gd` 的 `S_…`：-2 到 0 是开场，7 筹建，8 脱手，9 暗杀，10 绑架，11 是最后一段。可配 `--shot`、`--style=打法`、`--more=再走几步`、`--focus=卡的种类`、`--tip=cash\|orgs\|payday`（展开左栏那个数的说明） |
| `--selftest=net` | 在加入方跑：待 25 秒，一直搬卡，看掉不掉线、画面最久停多久（`tests/test_net.gd` 用） |
| `--port=端口` | 联机不用 7777 |
| `--stay` | 配 `--play`：打到以后不退出，留着给人加入 |
| `--life=秒数` | 到时间自动退出 |
| `--hold=方法` | 配 `--play`、`--shot`：用鼠标拿起一名特工，带着这种方法（如 `kill`）和一件武器；加 `--bare` 不带武器。`--dx`、`--dy` 是拖出去多远。看拿着牌时的提示 |
| `--newname` | 配 `--play`：让一名特工立刻蛰伏完。开场（`--play=0`）看取名的面板；以后几段看改名的特效，`--newname=0.5` 截的是第 0.5 秒 |
| `--act=哪一种` | 配 `--play`、`--shot`：看动手的特效。`kill`、`abduct`、`purge`、`blast`、`raid`、`org`、`found` 是办成的一刻，`doing` 是正在动手，`staff` 是把人手摆开。`--at=0.35` 截的是第 0.35 秒 |
| `--buzz=哪一件` | 配 `--play`、`--shot`：摆出一件热点，投进去一部分。键见 `defs.gd` 的 `BUZZ`（`crypto`、`fight`……）。加 `--done=won` 或 `--done=lost` 截收场的那一下，`--at=0.35` 是第 0.35 秒；`--done=open` 截刚来的那一下 |
| `--cover` | 配 `--play`、`--shot`：摆出暴露的人、被追踪的现金，并打开组织图。加 `--creed` 当作已经建立了主张，树顶上多一项 |
| `--trades` | 配 `--play`：摆出新行业的招牌设施、它们出的东西、每种方法卡 |
| `--film=文件夹` | 配 `--play`：机器人慢慢打，每隔几帧存一张半尺寸的图，拼动图用（`--frames` 存几张，`--speed` 每帧走几秒）。首页的 `docs/shots/play.gif`、`play2.gif` 是这样录的（`--from=第几段` 从那一段才开始存；存下的图用 Python 的 Pillow 拼成 gif） |
| `--journal=文件夹` / `off` | 日志写到这里；`off` 不写。不加时人玩的、自测和机器人的各写到自己的文件夹，纯截图不写，见「日志」 |
| `--sound` | 自测、截图和 `--life` 默认静音，加上这个才出声 |

## 结构

| 文件 | 内容 |
|---|---|
| `data/defs.gd` | 规则数据：卡的种类、四种图标、问号、关系、委托的问法、数值。不出现具体的卡 |
| `core/world_gen.gd` | 每局生成真相图（人、组织、地点、东西和关系），从图里挑委托，体检 |
| `core/table_base.gd` | 卡牌手感：牌摞、拿起、放下、叠、框选、弹球。不含玩法 |
| `core/table_state.gd` | 权威桌面状态，只有主机持有。八句规则、委托、教学的几段、快照、存档都在这里 |
| `core/loc.gd` | 本地化：按键取字、带参数的消息、旧中文句子的整句和分段翻译 |
| `core/save.gd` | 存档读档 |
| `core/wire.gd` | 联机时快照的打包和解包：转成字节再压缩 |
| `core/journal.gd` | 日志：每一把写一份文字，只听 `table_base.gd` 的四个信号，不改状态 |
| `core/journal_errors.gd` | 把脚本报错收进日志（引擎 4.5 起） |
| `data/db.gd` | 读 `data/content/` 里的专名表 |
| `data/names.gd` | 专名：公司、城市、人名怎么取、怎么拼、怎么翻，并能体检 |
| `data/content/*.json` | 公司、城市、人名 |
| `data/loc/zh.json` `en.json` `ja.json` | 三种语言的文字 |
| `game/table_view.gd` | 把快照画出来，把鼠标手势变成意图，不含规则 |
| `game/buzz_art.gd` | 热点那一栏的框和十件各自的画面、收场，只有画法 |
| `game/main.gd` | 菜单、联机（主机权威，端口 7777）、调试参数、手势自测 |
| `game/online.gd` | 网上开房：登录 Epic、开房给房间码、按房间码找房。不管桌子怎么同步 |
| `addons/epic-online-services-godot/` | 别人写的 EOS 插件，EOSG 3.1.0，只留了 Windows 用的。不改它 |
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
| `tests/test_loop.gd` | 无头逻辑测试：200 个世界体检，八句规则逐条走一遍，教学的几段、上限、三种语言、存档。`-- --part=k/n` 只跑其中一份，分几个进程同时跑更快；不带就全跑。看末尾的 OK，也要看有没有 `SCRIPT ERROR`：一段中途出错，后面的就没查 |
| `tests/test_playthrough.gd` | 机器人通关：五种打法各打几个世界，打印用时、来人、带人进去的比例，最后是一份细账。`--style=` 只跑一种，`--seeds=N`，`--first=N`，`--verbose`；`--human=`、`--cap=`、`--data=` 见「像人的机器人和细账」 |
| `tests/bot.gd` | 上面用的机器人（也给 `--play` 用），只发意图 |
| `tests/human.gd` | 像人的手：机器人想好的一步在现实里要花多久（读卡、想、拖卡、走神、忘事、暂停）。只算时间，不改机器人怎么想 |
| `tests/meter.gd` | 量一局：每名特工在干什么、有几名特工时每分钟进出多少、各段、各处设施。只读状态 |
| `tests/test_chaos.gd` | 不走最优解：挂机、单人乱点、双人同时乱点，每几步查一遍状态和画面的规矩（`docs/design/consistency.md`）。`--seeds=N`、`--first=N` 可以分成几份同时跑。应以 `test_chaos: OK` 结束 |
| `tests/test_net.gd` | 差网络下联机撑不撑得住：延迟、丢包、网速窄、断 7 秒，各开一对真的主机和加入方。应以 `test_net: OK` 结束 |
| `tests/test_journal.gd` | 日志记得全不全、会不会改动对局、换局和接着存档时文件对不对。应以 `test_journal: OK` 结束；`--keep` 留下写出来的文件 |
| `tests/test_look.gd` | 卡面不能太像：每种卡有自己的图标、图标不太像、颜色分得开、字看得清、小项不伸到卡外面 |
| `tools/card_sheet.gd` | 把全部卡面排成一张图：`godot --path . -s tools/card_sheet.gd -- --out=总表.png` |

规则只动 `defs.gd`、`world_gen.gd`、`table_state.gd` 和 `table_base.gd`；界面只读快照。导出游戏时要把 `*.json` 加进导出过滤（现在是直接读文件）。

## 网上开房（EOS）

凭证写在 `eos.json`，照 `eos.example.json` 的样子填五项，都在 [Epic 开发者后台](https://dev.epicgames.com/portal)里。这个文件不进 git。它会跟着导出的包走，拿到包的人能翻出来，所以后台里客户端的策略只给联机要用的权限。五项没填全时，菜单照旧用 IP。

- 房间码就是 Epic 上一间公开房的一个标记，不是密码。
- 改了快照或 RPC 的写法，把 `online.gd` 的 `BUCKET` 加一，免得新旧两版连到一起。
- 同一台电脑开两份，Epic 当成同一个人，连不上。平时用 `--eosg-transport=enet` 在本机走流程（`tests/test_net.gd` 里的 `room`）。要在一台电脑上测真的 Epic：主机先开好房，另起一个进程调 `HAuth.delete_device_id_async()`，再开加入方，它就会换一个匿名身份。
- 编辑器开着时导出，会报 `~libeosg…` 复制不了，包照样能用，导完跑一次确认。
- 导出后，`.exe` 旁边的 `.pck` 和三个 `.dll` 都要一起发。

## 测试

三条互不依赖，可以同时跑。逻辑测试和手势自测在一两分钟以内；机器人一种打法 6 个世界要几分钟：

```
godot --headless --path . -s tests/test_loop.gd
godot --headless --path . -s tests/test_playthrough.gd -- --style=plain
godot --path . -- --autostart=single --seed=11 --selftest=input --life=60
```

分别应以 `test_loop: OK`、`RESULT: OK`、`SELFTEST gestures: OK` 结束。调了数值就把五种打法都跑一遍（`plain`、`hasty`、`thorough`、`force`、`hermit`，开五个进程）：`plain` 至少九成通关才算过，其余的用来看哪种打法占便宜。

动了联机，再在本机开两个进程，先开主机，等几秒再开加入方。加入方应以 `SELFTEST table (host=false): OK` 结束：

```
godot --path . -- --autostart=host --seed=11 --journal=off --life=20
godot --path . -- --autostart=join --journal=off --selftest
```

再跑一遍差网络（约一分钟，不占 7777 端口）：

```
godot --headless --path . -s tests/test_net.gd
```

快照的发法：路上最多 3 份没确认，网慢就自动少发；鼠标位置允许丢；对方 15 秒以上没回音才算掉线。

### 像人的机器人和细账

不加参数的机器人每 4 秒走一步，一步里拖几张卡都不花时间，也不用读卡：它等于一个全程暂停着想的熟手，测出来的偏乐观。调数值、看玩家会不会被压垮，要加 `--human=`：

```
godot --headless --path . -s tests/test_playthrough.gd -- --style=plain --seeds=12 --human=steady
```

| `--human=` | 是谁 |
|---|---|
| `expert` | 熟手，会暂停 |
| `steady` | 一般玩家，会暂停。照作者 2026-12-29 那一把的日志调的：平均 5 秒现实时间动一次手，现实时间里一半多停着 |
| `casual` | 手速和 `steady` 一样，从不暂停 |
| `novice` | 新手：慢，常走神，很少暂停 |

每种的数在 `tests/human.gd` 的 `KINDS`。输出里「手」那一行写着这一组实际的手速和暂停比例，拿它和真人日志比。这几种不是过关线（过关线还是不加 `--human` 的 `plain` 九成），是用来看差多少的。

- 加了 `--human` 机器人就会犯错：拖歪、挑的不是最省的一摞、一步里漏掉一类事、来了人过一会儿才发现。`--err=几倍`（默认 1，0 = 不犯错），`--only=slip|wrong|miss|notice` 只留一种。
- `--runs=K`：每个世界跑 K 遍，世界一样，手上的乱数不一样。末尾的「误差」写着每个数的标准差和 95% 区间；两种设定的差别小于区间的，不算数。
- `--cap=N`：最多养 N 名特工。从 1 跑到 6，看多一个人多挣多少、几个人才够。
- `--data=文件夹`：每局存一份一分钟一行的时间线（csv：特工、现金、掩护费、闲着几个、来人……）。
- 每种打法末尾的细账：特工的时间花在哪；有几名特工时每分钟进多少、掩护费多少、闲着几个、没人闲着的时间占多少；各段同样一张表；每处设施有过的局数、在手里几分钟、其中在干活的比例、做成几次。
- 机器人不会搞生产（干活排在最后，要两个人闲着才去），生产这条路上的数只说明机器人。

跑过的结果和读法记在 [../docs/playtests/bot-realism.md](../docs/playtests/bot-realism.md)。

没过的先看日志，别急着重跑：每一局都留了一份，怎么找见「日志」里的「机器人和自测的日志」。

加了卡、改了图标或颜色，再跑这一条，应以 `test_look: OK` 结束：

```
godot --headless --path . -s tests/test_look.gd
```

## 手势（都是左键）

| 交互 | 手势 |
|---|---|
| 搬动和叠放 | 拖一张卡，连同压在它下面的卡一起拿走；放到别的卡上 = 叠在一起 |
| 框选 | 空桌面上拖出一个框 = 选中框里的牌摞；拖其中一摞可整组搬走 |
| 挪栏 | 按住「线索板」「黑市」「收购」的标题拖：栏和上面的卡一起走 |
| 连 | 从你的人右上角的图钉拉线到别人的卡（或卡底的一张小牌）上；点线中间的结 = 叫停 |
| 拿 | 把你的人（和东西、现金）叠到别人的卡上 |
| 用 | 把人和材料叠到自己的地点上 |
| 交答案 | 把黄色的答案卡叠到委托上 |
| 收起组织 | 点一下组织（别人的、你的都行），它名下的卡收进去；再点摆出来 |
| 标记 | 中键点一张卡（再点取消）；它那家组织收起时它留在桌上 |

右键或中键拖动平移（中键点一下是标记），滚轮缩放，空格暂停，M 换音量，H 收起操作说明。

## 调试面板

游戏里按 F1 打开（或启动时加 `--debug`）。只是调试工具，不是玩法。

| 操作 | 效果 |
|---|---|
| ×1 / ×3 / ×10 | 时间倍速 |
| 「调查立刻完成」 | 正在查的全部查完 |

## 日志

每一把自动写一份文字日志，查 bug 用。文件在 `user://journal/`（Windows 上是 `%APPDATA%\Godot\app_userdata\StackAgent Prototype\journal\`），名字是开局时间加世界编号，最多留 100 把。接着存档玩会写回同一份。联机时只有主机有。

- 导出：游戏里按 F3，或 F1 调试面板里的「导出日志」。会在这一刻做个记号、写下整张桌子，再打开文件夹指着这个文件。所以看到 bug 时马上按最有用。菜单右上的「日志」直接打开文件夹。
- 里面有：每一次拿起、放下、拉线（没成的写原因）；说过的每条消息；卡的出现、消失、变化；来人、委托、现金、`tale` 计数；脚本报错和调用栈；每 2 分钟、每进一段、分出胜负时的整张桌子。开头写着世界编号和代码版本。

### 机器人和自测的日志

自测也自动写，格式相同，放在 `user://journal_bot/`（和上面的 `journal` 在同一层），不和人玩的混在一起。每个子文件夹各留最近 100 份。

| 哪项检查 | 子文件夹 | 文件名结尾 | 检查自己写进去的行 |
|---|---|---|---|
| `test_playthrough.gd` | `playthrough` | 打法，如 `_plain` | `机器人`：刚才那几步是在干什么；最后一行 `收` 写着赢、输还是卡住 |
| `test_chaos.gd` | `chaos` | `_idle` 开场挂机、`_idle_late` 乱打后挂机、`_wild1` 单人乱点、`_wild2` 双人乱点 | `破了规矩`：哪一条、哪张卡，后面跟着当时的整张桌子 |
| `--selftest` | `selftest` | 无 | `自测`：每一项过没过；没过的后面跟着整张桌子 |
| `--play=N` | `play` | 无 | 无 |

`test_loop.gd` 和 `test_look.gd` 不写：它们一项一项摆好局面再查，不是玩一局。

**没过的时候这样查：**

1. 看输出里「日志：」后面的路径。通关测试没赢的每一局、乱点测试破了的每一条都会打印；自测开头就打印。通关测试加 `--verbose` 会连赢了的一起打印。
2. 在那份文件里搜 `报错`、`破了规矩`、`没过`，从那一行往上看，就是它之前发生的事。卡住的局看文件最后的整张桌子。
3. 用卡的 `#编号` 往前搜，能看到这张卡的全部经过。
4. 开头写着世界编号，加 `--first=编号 --seeds=1`（通关测试）或 `--seed=编号`（自测、自己玩）再现同一个世界。

写新的机器人或自测时照着接上：

```gdscript
const Journal = preload("res://core/journal.gd")
var to := Journal.bot_dir(args, "检查的名字")      # 认 --journal=
var journal = Journal.new(st, to, "谁在玩") if to != "" else null      # 建好状态以后、第一步之前；变量要一直留着
journal.note("破了规矩", "说清楚是什么", true)      # true = 顺便记整张桌子
journal.close("结果")      # 一局完了一定要关，最后的样子和报错次数在这时写
```

## 界面

- 左边：这一段多了什么、眼下的委托问的是什么、三个数（现金、组织和名额、离清查几秒），鼠标停在数上看说明；最底下是最近发生的三件事。
- 中间是线索板，放别人的卡；右边是你的桌面、委托和黑市。
- 别人的卡上方：还差几点、它认哪几种图标，下面一排点是价。空心的「?」上画着要哪种图标、几点才查得开。
- 右上：工具栏；下面写鼠标停着的那张卡是哪一类、会什么、认什么、怎么用。
- 右下：操作说明，点「操作」或按 H 打开；F1 的调试面板在它上面。
- 卡顶上的色条是种类；卡身：白 = 别人的，黑 = 你的，黄 = 现在要用它；红边 = 用到外面会留线。
