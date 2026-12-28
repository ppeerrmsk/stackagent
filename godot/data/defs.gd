extends RefCounted
## 规则数据。这里只出现“种类”，不出现任何一张具体的卡：
## 具体的人、组织、地点、物件，以及它们之间的关系，由 core/world_gen.gd 每局生成。
## 规则一共八句（docs/design/current-rules.md），都在 core/table_state.gd；卡牌手感在 core/table_base.gd。
## 文字在 data/loc/，这里写的是键。
##
## 上限（tests/test_loop.gd 会查）：图标最多 4 个，左栏最多 2 个数，规则最多 8 句。

const TABLE_SIZE := Vector2(3600, 2400)
const CARD_W := 104.0
const CARD_H := 120.0
const STRIP := 28.0            # 牌摞里每张卡露出的标题条高度
const STACK_MAX := 12
const CAM_CORNER := Vector2(686.2, 266.2)      # 开局的镜头：画面左上角对着桌上的这一点
const CAM_ZOOM := 0.9

# ---- 桌子：左边是别人的，右边是你的 ----
const BOARD := Rect2(1024, 300, 616, 936)      # 唯一的一块线索板；卡多了往下长
const BOARD_STEP := Vector2(148, 156)          # 板上的格子（卡上方要留一条，画它的价）
const BOARD_PAD := Vector2(20, 64)
const DESK := Vector2(1664, 480)               # 你这边第一个空位
const DESK_STEP := Vector2(120, 156)
const DESK_COLS := 4
const JOB_POS := Vector2(1664, 300)            # 委托
const MARKET_POS := Vector2(2024, 300)         # 黑市
const PICK_POS := Vector2(1664, 1104)          # 三选一摆在哪

# ---- 时间（秒）----
const PROBE_TIME := 6.0        # 查一个问号
const PERSON_EXTRA := 1        # 人比地点和东西难搞到：价多这么多个实心点（作者 2026-12-27：人员不应该更难搞到吗）
const KNOWS_SPEED := 3.0       # 你的人去查他认识的卡（之间有查明的线）：快这么多倍，而且一根线翻到底，不看他带几点
const TAKE_TIME := 8.0         # 点数够了以后，多久拿下来
const WORK_TIME := 10.0        # 地点干完一次活
const PAYDAY := 180.0          # 多久发一次薪
const FIRST_PAYDAY := 60.0     # 第一次来得早一点：第三段就是教它的
const HUNT_TIME := 60.0        # 对方的人查你查多久，查完就动手
const RANSOM_TIME := 90.0      # 人被扣着，多久撕票
const JOB_GAP := 6.0           # 上一件委托结了，多久来下一件
const JOB_GAP_LATE := 45.0     # 做过 JOBS_FRESH 件以后，来得慢一些
const JOBS_FRESH := 6

# ---- 数 ----
const THING_PTS := 2           # 一件东西几点
const LOOT_EXTRA := 1          # 一件有来历的东西顶几点、一个账户里几张现金 = 它那家的级别 + 这个数（1 级 2，2 级 3，4 级 5）
const START_CASH := 2
const CRAFT_GOODS := 2         # 工坊做一件东西要几份物资
## 对手随级别升级：那家是几级，一次派几个人来、查多久就动手。多出来的人去找你从那家弄来的别的卡
const HUNT := {1: [1, 60.0], 2: [1, 60.0], 3: [2, 60.0], 4: [2, 45.0], 5: [3, 45.0]}
# ---- 掩护与暴露（docs/design/cover.md）----
const LOUD := {"weapon": 0.5, "bare": 0.3}      # 动武以后出手的人暴露的机会：带普通武器、空手。强夺地方，地方必定暴露
const QUIET := ["药剂", "消音武器", "狙击枪"]    # 用这几样动武不暴露
const LAY_TIME := 30.0         # 暴露的特工在安全屋躲多久，出来换个名字
const WASH_TIME := 10.0        # 安全屋里一个人洗一张被追踪的现金要多久
const CLEAN_INCOME := ["bank", "fund", "crypto", "cartel", "arms", "hawala"]      # 管着的组织每次清查出 1 张现金：这几行出普通的，其余出被追踪的
const WATCH := {1: 0.0, 2: 0.25, 3: 0.35, 4: 0.45, 5: 0.55}      # 一家组织的账户有多大机会是警戒的（按级别）；地点和东西减半；人没有
# ---- 方法卡（docs/design/methods.md）：一摞 = 人 + 方法 + 目标。方法留在手里不消耗；加一种方法就是加一行 ----
## icon 摞里要有这一样（会的人、带着的东西都算；"" = 不要）；on 认哪种卡；own 对自己的卡用还是对别人的；result 办成以后目标怎么样（hold 扣着 / gone 没了）；loud 带的人暴露的机会
const METHODS := {
	"abduct": {"icon": "force", "on": ["person"], "own": false, "result": "hold", "loud": 0.3},
	"kill": {"icon": "force", "on": ["person"], "own": false, "result": "gone", "loud": 0.5},
	"snipe": {"icon": "force", "on": ["person"], "own": false, "result": "gone", "loud": 0.0},
	"purge": {"icon": "", "on": ["person", "place"], "own": true, "result": "gone", "loud": 0.0},
	"offload": {"icon": "", "on": ["place"], "own": true, "result": "sold", "loud": 0.0},      # 脱手：你的一处地点卖掉，换现金；追它的人扑空
}
const METHOD_SUB := "方法"
const METHOD_LOOK := {"kind": "practice"}      # 只是画法：方法卡是东西，色条用「实践」的品红，不和别的东西混；不是新的种类
const METHOD_MAX := 3          # 方法最高几级。每高一级暴露的机会降一档，到顶不暴露
const METHOD_GROW := 3         # 用它办成一件价不低于 级别 × 这个数 的事，它长一级
const STAGE_METHODS := {3: ["offload"], 4: ["abduct", "kill"]}      # 到了哪一段，哪几种方法出现在你手里
const OFFLOAD_CASH := 2        # 脱手一处地点：它的级别 + 这么多张现金
const DEATH_METHOD := "purge"                  # 查出陌生男人是怎么死的，得到这一种
const LEARN := {"camp": {"method": "snipe", "cash": 8, "time": 60.0}}      # 在哪处设施能学哪一种：一名会这一样的特工 + 学费
const METHOD_HELD := 0.5       # 3 级以上的组织，多大机会手里有一张方法卡
# ---- 值钱的东西：卖的时候多出几张现金（按东西的种类，不按哪一张）。没写的都是 1 ----
const WORTH := {"虚拟货币": 3, "冷钱包": 4, "毒品": 3, "货包": 4}
const WASHERS := ["exchange"]       # 这种设施自己洗钱：被追踪的现金叠上去，不用人，每 WASH_TIME 洗一张
const REGROW_EVERY := 2        # 别人的组织每隔几次清查长回一个位置（被拿走的账户、没了的人）
const REGROW_MAX := 2          # 一家最多长回几个
const HUNT_EXTRA := 2          # 来找你的人比他那家的级别多几个实心点
const LEVELS := [1, 2, 3, 4, 5]      # 每家组织的级别；最后一家就是要拿下的那家
const SLOT_CAP := 3            # 一个问号里最多几条线

# ---- 图标：四个，规则第 3 句 ----
## on = 哪种卡认它；red = 红边：用到外面就留一根线
const ICONS := {
	"talk": {"pic": "social", "on": ["person", "item"]},
	"plot": {"pic": "scheme", "on": ["place", "person"]},
	"tech": {"pic": "terminal", "on": ["item", "place"]},
	"force": {"pic": "blade", "on": ["person", "place", "item"], "red": true},
}

const CASH_ON := ["person", "place"]    # 现金是资源不是属性：买得通人，买得下地方，用掉就没

# ---- 卡的种类 ----
## solo = 不和别的卡叠在一起；open = 点一下会打开或收起。
const CARDS := {
	"person": {"kind": "individual"},
	"place": {"kind": "place"},
	"item": {"kind": "asset"},
	"cash": {"kind": "fund"},
	"goods": {"kind": "resource"},
	"org": {"kind": "organization", "solo": true, "open": true},
	"job": {"kind": "chance", "solo": true},
}

## 工坊做出来的东西（酬劳里也有）：图标 -> 它叫什么。名字也是挑图标用的（ui/icons.gd 的 OF_SUB）
const MADE := {"talk": "礼物", "plot": "把柄", "tech": "设备", "force": "武器"}

## 地点只做一件事。does -> 要什么、出什么
const WORKS := {
	"yard": {"time": WORK_TIME, "needs": {"person": 1}, "out": "goods"},                          # 一个人 -> 1 物资，一直出
	"shop": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item"},      # 一个人 + 2 物资 -> 一件他那一行的东西
	"market": {"time": 5.0, "needs": {"item": 1}, "out": "cash"},
	# 招牌设施。n = 一次出几个；icon = 不管谁来做，出的都是这一样；made = 那件东西叫什么
	"dock": {"time": WORK_TIME, "needs": {"person": 1}, "out": "goods", "n": 2},                                      # 码头：一个人 -> 2 物资
	"depot": {"time": 5.0, "needs": {"item": 1}, "out": "cash", "n": 2},                                              # 货栈：东西卖 2 张现金
	"lab": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "tech"},          # 实验室：出设备
	"club": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "talk"},         # 会所：出礼物
	"vault": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "plot"},        # 金库：出把柄
	"pharmacy": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "force", "made": "药剂"},   # 药房：出药剂（红边，和武器一样用）
	"rig": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "tech", "made": "虚拟货币"},   # 机房：出虚拟货币（卖得贵，见 WORTH）
	"cook": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "talk", "made": "毒品"},          # 制毒间：出毒品（卖得贵）
	"armory": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "force", "made": "消音武器"},   # 军械铺：出消音武器（带着动武不暴露，见 QUIET）
	"exchange": {"time": 5.0, "needs": {"item": 1}, "out": "cash", "n": 2},                                                            # 兑换点：东西卖 2 张现金；还自己洗钱（见 WASHERS）
	"office": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "line"},   # 事务所：一名特工 + 2 物资 -> 一条专线。专线叠到你的一处地点上用掉，那处地点从此钉住（收起组织时留在桌上）                    # 一个人 + 东西 -> 每件 1 现金
}

## 每个种类身上固定有哪些问号。组织只有一个：还没翻出来的位置，一次翻一个。
const SLOTS := {
	"person": ["id", "ties", "goods"],
	"place": ["owner", "people"],
	"item": ["owner", "from", "to"],
	"org": ["pos"],
}
const SLOT_NAMES := {"id": "身份", "ties": "往来", "goods": "经手", "owner": "归属",
	"people": "人员", "from": "来源", "to": "去向", "pos": "位置"}

## 关系的种类：两头各是什么种类（a -> b），各自落在哪个问号里。
## attrs 是线上带的属性，由生成器挑一个填上（works 的属性是职位）。
const RELS := {
	"works": {"name": "任职", "a": "person", "b": "org", "sa": "id", "sb": "pos", "attrs": []},
	"owns_p": {"name": "拥有", "a": "org", "b": "place", "sa": "pos", "sb": "owner", "attrs": ["直接名下", "他人代持"]},
	"owns_i": {"name": "持有", "a": "org", "b": "item", "sa": "pos", "sb": "owner", "attrs": ["直接名下", "他人代持"]},
	"handles": {"name": "经手", "a": "person", "b": "item", "sa": "goods", "sb": "owner", "attrs": ["有签字权", "代为跑腿"]},
	"at": {"name": "出没", "a": "person", "b": "place", "sa": "ties", "sb": "people", "attrs": ["常驻", "偶尔露面"]},
	"contact": {"name": "接触", "a": "person", "b": "person", "sa": "ties", "sb": "ties", "attrs": ["来往频繁", "偶尔碰头"]},
	"part": {"name": "隶属", "a": "org", "b": "org", "sa": "up", "sb": "pos", "attrs": []},      # 一家组织在一种主张下面：主张是大量组织的集合体，它的位置就是这些组织
	"pays": {"name": "付款", "a": "item", "b": "item", "sa": "to", "sb": "from", "attrs": ["每月小额", "一次性大额"]},
}
const BIG := "一次性大额"
const SMALL := "每月小额"
const SIGN := "有签字权"
const RUN := "代为跑腿"

## 哪一头会把这条关系掩盖起来（从那一头查不到，只能从另一头查，或者拿下他），以及掩盖的概率。
const HIDE := {"works": ["a", 0.4], "at": ["a", 0.4], "owns_p": ["b", 0.4], "handles": ["b", 0.2]}

## 委托的问法。path 是从问的那样东西走到答案的路：一段一段的 [关系, 出发的那一头]（"*" = 哪一头都行）。
## 最后一段是答案那条线。问的是哪一类、答案是哪一类，都由路上的关系决定。
## money 特殊：从一个账户出发，顺着大额付款追到最后一个账户，答案是经手它的人。
const TEMPLATES := {
	"handler": {"path": [["handles", "b"]], "q": "谁在经手「%s」？", "short": "谁在经手"},
	"money": {"path": [], "q": "从「%s」流出的那笔大钱，最后落到谁手里？", "short": "大钱去了哪"},
	"where": {"path": [["at", "a"]], "q": "「%s」平时在哪里出没？", "short": "他在哪出没"},
	"who": {"path": [["works", "a"]], "q": "「%s」在为谁做事？", "short": "他为谁做事"},
	"owner": {"path": [["owns_p", "b"]], "q": "「%s」背后是哪家组织？", "short": "背后是谁"},
	"staff": {"path": [["at", "b"]], "q": "谁常在「%s」露面？", "short": "谁在那露面"},
	"meets": {"path": [["contact", "*"]], "q": "「%s」在和谁来往？", "short": "他和谁来往"},
	"carries": {"path": [["handles", "a"]], "q": "「%s」手上经着什么东西？", "short": "他经手什么"},
	"mate": {"path": [["works", "a"], ["works", "b"]], "q": "「%s」的同伙是谁？", "short": "同伙是谁"},
	"lair": {"path": [["works", "a"], ["owns_p", "a"]], "q": "「%s」那一伙的据点在哪？", "short": "据点在哪"},
	"hoard": {"path": [["works", "a"], ["owns_i", "a"]], "q": "「%s」那一伙手里攥着什么？", "short": "他们攥着什么"},
	"stash": {"path": [["owns_p", "b"], ["owns_i", "a"]], "q": "「%s」的主人手里有什么东西？", "short": "那里藏着什么"},
	"keyman": {"path": [["owns_p", "b"], ["works", "b"]], "q": "「%s」是谁在管？", "short": "谁在管那里"},
	"hideout": {"path": [["handles", "b"], ["at", "a"]], "q": "经手「%s」的人在哪里落脚？", "short": "经手人在哪"},
	"depot": {"path": [["owns_i", "b"], ["owns_p", "a"]], "q": "「%s」放在谁的地盘上？", "short": "东西放在哪"},
	"backer": {"path": [["handles", "b"], ["works", "a"]], "q": "经手「%s」的人在为哪家做事？", "short": "东西是谁家的"},
	"meetup": {"path": [["contact", "*"], ["at", "a"]], "q": "「%s」的接头人在哪里露面？", "short": "接头地点"},
	"patron": {"path": [["contact", "*"], ["works", "a"]], "q": "「%s」来往的人背后是哪家？", "short": "他通着哪家"},
}

const FIRST_JOB := "handler"     # 第一件委托：陌生男人留下的那个账户，谁在经手
const BRING_EVERY := 3           # 每几件委托里有一件是「带来」：答案要归你，交出去就没了
const BRING_CREW := 4            # 你至少有几个人，才会有人来要人
## 酬劳三选一从这里抽，第一样每次都有。n = 几张；「带来」的翻倍
const PAY := [["cash", 2], ["goods", 3], ["talk", 1], ["plot", 1], ["tech", 1], ["force", 1]]
const JOB_DEPTH := 4             # 委托的答案最多离桌上已有的卡几轮

## 四段教学。每段只多一样；left 栏的文字是 stage.N.title / stage.N.text.K
const STAGES := 4

## 组织的行业。具体的公司在 data/content/orgs.json：都是现实公司的改版，每家写着行业和三个城市。
## places 的第一个是货场、第二个是工坊；things 是它手里会有的东西（名字是生成的）；icon 是它的人多半会什么。
const ORG_TYPES := {
	"pharma": {"label": "药企", "places": ["仓库", "车间"], "sign": ["实验室", "lab"], "things": ["样本", "配方"], "icon": "tech"},
	"fund": {"label": "基金", "places": ["档案室", "办公室"], "sign": ["会所", "club"], "things": ["合同", "账册"], "icon": "talk"},
	"freight": {"label": "货运", "places": ["车场", "修理间"], "sign": ["码头", "dock"], "things": ["货柜", "提单"], "icon": "plot"},
	"guard": {"label": "安保", "places": ["值班室", "器械库"], "sign": ["训练场", "camp"], "things": ["武器箱", "名单"], "icon": "force"},
	"trade": {"label": "贸易", "places": ["库房", "门店"], "sign": ["货栈", "depot"], "things": ["藏品", "货样"], "icon": "talk"},
	"clinic": {"label": "医疗", "places": ["病房楼", "化验室"], "sign": ["药房", "pharmacy"], "things": ["病历", "药品"], "icon": "tech"},
	"crypto": {"label": "交易所", "places": ["配电房", "机柜间"], "sign": ["机房", "rig"], "things": ["冷钱包", "矿机"], "icon": "tech"},
	# 不法组织：和别的行业完全一样的写法，只是招牌设施出的是违法的东西
	"cartel": {"label": "贩毒集团", "places": ["晾晒场", "分装间"], "sign": ["制毒间", "cook"], "things": ["货包", "暗账"], "icon": "force"},
	"arms": {"label": "军火商", "places": ["集装箱场", "改装间"], "sign": ["军械铺", "armory"], "things": ["枪箱", "订货单"], "icon": "force"},
	"hawala": {"label": "地下钱庄", "places": ["柜台", "账房"], "sign": ["兑换点", "exchange"], "things": ["汇票", "密码本"], "icon": "plot"},
	"bank": {"label": "银行", "places": ["票据间", "营业部"], "sign": ["金库", "vault"], "things": ["保险箱", "凭证"], "icon": "plot"},
}
## sign = 这一行的招牌设施（名字、它干什么）：每家组织都有一处。拿到那处设施就能用，不用拿下整家（作者 2026-12-28）。
## 它们都是 WORKS 里的一行，还是那一句“把要的东西叠到你的地点上，它出东西”，只是数不一样。
const TRAINS := ["house", "camp"]      # 能带新人受训的地点：事务所的安全屋，和安保的训练场
const DOES := ["yard", "shop"]
## 东西带什么图标。账户没有图标：拿下来是一摞现金
const THING_ICON := {"冷钱包": "tech", "矿机": "tech", "货包": "talk", "暗账": "plot", "枪箱": "force", "订货单": "talk", "汇票": "plot", "密码本": "tech",
	"样本": "tech", "配方": "tech", "合同": "talk", "账册": "plot", "货柜": "plot", "提单": "plot",
	"武器箱": "force", "名单": "plot", "藏品": "talk", "货样": "talk", "病历": "talk", "药品": "tech", "保险箱": "plot", "凭证": "plot"}
const ACCOUNTS := ["账户", "私人账户"]
const HOME_SHARE := 0.5       # 一家公司里，有影响力的人有多大机会来自公司的老家；其余来自世界各地
## 个体只有有影响力的人：每家组织的负责人、管钱的人，偶尔再加一个关键人物。普通雇员不做成卡。
const SIGNERS := ["负责人", "财务主管"]
const KEY_POSITIONS := ["幕后出资人", "法律顾问", "技术负责人"]
const FREE_ROLES := ["掮客", "中间人", "调查记者", "退休警长"]
const HUNTER := "打手"
const FACTION := {"label": "主张"}
const CREEDS := 8              # 每种主张的名字（文字里的 creed.0 到 creed.7），每个世界挑一个    # 终点：一种主张，下面套着世界里的每一家组织。它的每一家都归你，才算赢
const CLERK := "职员"          # 事务所里留守的那个人
const CASE_CASH := 3           # 第一个案子（他在为谁做事）办成：他留下的定金，这么多张现金。拿下事务所以后再给 START_CASH
const OFFICE := {"label": "事务所", "icon": "plot", "base": 2}    # 你的第一家组织：陌生男人留下的。不在真相图里
const ORG_PTS := {1: [3, 5], 2: [6, 9], 3: [10, 13], 4: [14, 17], 5: [18, 20]}    # 一家组织自己带几点：按级别落在一段里（3 到 20 都有），每家不一样；属性看它是哪一行
const TALENT := 0.3            # 多少人有当特工的底子。这是单独的一个标记，不看点数；要把他摸透（「?」全翻开）或者他归你了才看得出来
const STRONG := 0.3            # 多少人本事有 2 点（有底子的另算：2 到 3 点）。点数多不等于有底子
const RECRUIT_EXTRA := 2       # 第二次说服（招他当特工）的价：他的点数 + 这个数
const RANSOM_EXTRA := 1         # 把绑来的人拿到黑市换赎金：他的点数 + 这个数，几张现金
const TRAIN_TIME := 20.0       # 受训：他每一点本事要这么久。新人、一名带教的特工、学费（他几点就几张现金）一起叠在事务所的安全屋上，才开始算
const STRANGER := "陌生男人"    # 开场那张卡：不在真相图里，接上头他就死了
const SNATCH := 0.5            # 来找人的，多大可能是来绑的（带权谋）；不然就是来杀的（带武力）。来找地方的都带武力
const ROLE_ICON := {"负责人": "plot", "财务主管": "tech", "幕后出资人": "talk", "法律顾问": "talk", "技术负责人": "tech",
	"掮客": "talk", "中间人": "plot", "调查记者": "talk", "退休警长": "force", "打手": "force"}
const TRADE_ICON := 0.4       # 每个人只有一种本事（作者 2026-12-27：人人有专精，不要万能的人）：多半是职位那一样，有这么大机会是他那一行的
const AGENT := "特工"
const AGENTS := [["特工 甲", "talk"], ["特工 乙", "plot"]]      # 每位玩家一名，固定的（作者 2026-12-27：开局不要随机特工）

const HELP := ["take", "part", "box", "cut", "org", "pan", "zoom", "pause", "sound", "hide"]      # 操作说明：help.X.k / help.X.v


# ---- 桌面上的弹球（只有物理效果；这一版开局不放球）----
const BALL_START := []
const BALL_STEP := 1.0 / 120.0

# ---- 弹射 ----
const SLING_TABLE := Vector2(1000, 700)
const SLING_RADIUS := 18.0
const SLING_DEADZONE := 12.0
const SLING_DRAG_RANGE := 228.0
const SLING_SPEED_MIN := 160.0
const SLING_SPEED_RANGE := 740.0
const SLING_SPEED_CAP := 1300.0
const SLING_DECEL := 180.0
const SLING_STOP_SPEED := 15.0
const SLING_STOP_TICKS := 6
const SLING_BOUNCE := 0.9
const SLING_CIRCLES := [Vector2(160, 290), Vector2(160, 410)]
const SLING_RECTS := [Rect2(600, 230, 100, 240), Rect2(360, 540, 160, 60)]


static func kind(type: String) -> String:
	return CARDS[type].kind


## 这种卡认什么：四种图标里写着它的，加上现金。全游戏只有这一张“认什么”的表。
static func accepts(type: String, sub := "") -> Array:
	if type == "org":      # 组织不能拿，只能查：谁去问都行
		return ICONS.keys()
	var out: Array = ICONS.keys().filter(func(k): return ICONS[k].on.has(type) and not (ICONS[k].get("red", false) and ACCOUNTS.has(sub)))      # 账户不认武力：枪抢不走账上的钱
	if CASH_ON.has(type):
		out.append("cash")
	return out


## 这种卡认的那个干净的图标：锁着的「?」也要它才查得开
static func opener(type: String) -> String:
	for k in ICONS:
		if ICONS[k].on[0] == type and not ICONS[k].get("red", false):      # on 的第一个是它的本行
			return k
	return ""


static func is_enemy(_type: String) -> bool:
	return false


static func is_pack(_type: String) -> bool:
	return false


static func slot_of(rel: String, side: String) -> String:
	return RELS[rel]["s" + side]


static func edge_label(rel: String, attr: String) -> String:
	return RELS[rel].name if attr == "" else "%s · %s" % [RELS[rel].name, attr]
