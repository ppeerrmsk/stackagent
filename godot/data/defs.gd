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
const CLEAN_INCOME := ["bank", "fund", "crypto", "cartel", "arms", "hawala", "smuggle", "merc"]      # 管着的组织每次清查出 1 张现金：这几行出普通的，其余出被追踪的
const WATCH := {1: 0.0, 2: 0.25, 3: 0.35, 4: 0.45, 5: 0.55}      # 一家组织的账户有多大机会是警戒的（按级别）；地点和东西减半；人没有
# ---- 方法卡（docs/design/methods.md）：一摞 = 人 + 方法 + 目标。方法留在手里不消耗；加一种方法就是加一行 ----
## icon 摞里要有这一样（会的人、带着的东西都算；"" = 不要）；on 认哪种卡；own 对自己的卡用还是对别人的；result 办成以后目标怎么样（hold 扣着 / gone 没了）；loud 带的人暴露的机会
const METHODS := {
	"abduct": {"icon": "force", "on": ["person"], "own": false, "result": "hold", "loud": 0.3},
	"kill": {"icon": "force", "on": ["person"], "own": false, "result": "gone", "loud": 0.5},
	"snipe": {"icon": "force", "on": ["person"], "own": false, "result": "gone", "loud": 0.0},
	"purge": {"icon": "", "on": ["person", "place"], "own": true, "result": "gone", "loud": 0.0},
	"lure": {"icon": "force", "on": ["person"], "own": false, "result": "hold", "loud": 0.0},      # 诱捕：扣着，不暴露。只能学
	"offload": {"icon": "", "on": ["place"], "own": true, "result": "sold", "loud": 0.0},      # 脱手：你的一处地点卖掉，换现金；追它的人扑空
	"feynman": {"icon": "", "on": [], "own": true, "result": "teach", "loud": 0.0},          # 费曼学习法：不对哪张卡用，受训时一起叠上。带教的人得经验，训练慢一倍
}
const DRILL_MAX := 4           # 花钱练，最多练到几点；再往上只能靠办成比自己强的事
const RARE_ORG := 5            # 组织到了这个级别算稀有（只影响画法）
const RARE_THING := 4          # 一件东西顶到这么多点算稀有（工坊做的基础款是 THING_PTS）
const METHOD_SUB := "方法"
## 氛围和名声（作者 2026-12-28，参考密教模拟器的影响卡）：是东西，带 1 点那一样。三条路线。
## 氛围：用了就没，过一阵自己消退；同一种凑够 MOOD_MERGE 张自己并成名声（into）。名声：不消退，带着用不消耗，带 1 点 fame 那一样。
const MOODS := {
	"cold": {"icon": "force", "into": "infamy", "fame": "talk"},        # 恶名（1 武力）-> 冷酷（1 声望）。键名是旧的：cold 是氛围“恶名”，infamy 是名声“冷酷”（作者把两个名字对调了）
	"calm": {"icon": "plot", "into": "progress", "fame": "tech"},       # 达观（1 权谋）-> 进步（1 技术）
	"charm": {"icon": "talk", "into": "prestige", "fame": "talk"},      # 感召（1 声望）-> 威望（1 声望）
}
const MOOD_SUB := "氛围"
const FAME_SUB := "名声"
const MOOD_LOOK := {"kind": "intel"}      # 只是画法：氛围和名声是东西，色条用粉，不和别的东西混
const MOOD_LIFE := 180.0       # 氛围多久消退
const MOOD_MERGE := 3
## 特工的经验：带头拿下一张卡，得它的价那么多经验；攒够 点数 × XP_STEP 就升一级。
## 擅长的那一样不到 SECOND_AT 点，长它；到了，下一级一定长出另一样（随机）；之后在这两样里随机长。最多 SKILLS_MAX 样。
const XP_STEP := 2
const OUTLAW := ["cartel", "arms", "hawala", "forgery", "smuggle", "merc"]      # 不法的行业：它们的人，不带着冷酷说不动（声望不算）
const OUTLAW_FAME := "cold"
const OUTLAW_STAGE := 4
const OUTLAW_ICON := "talk"
const FEYNMAN_AT := 2          # 训出第几名特工时，送费曼学习法
const FEYNMAN_SLOW := 2.0      # 带着它训练，时间是几倍
const SECOND_AT := 3
const SKILLS_MAX := 2
## 什么事算哪条路线：[氛围, 算几分]。每做一件，按这条路线攒着的分掷一次（mood_odds）；出了一张氛围，分清零。
const MOOD_ODDS := 0.25        # 每攒 1 分，多这么大的机会
const DEEDS := {
	"vice": ["cold", 1],        # 在黑市买卖一件违禁品（WORTH 里有的）
	"purge": ["cold", 3],       # 除掉自己的人、毁掉自己的地点
	"make": ["calm", 1],        # 设施做出一件东西
	"lab": ["calm", 1],         # 血浆、器官交给实验室
	"learn": ["calm", 3],       # 学会一种方法
	"refine": ["calm", 3],      # 一种方法升了一级
	"heal": ["charm", 1],       # 血浆、器官交给药房
	"spare": ["charm", 3],      # 来查你的人，没动武、没用方法就收服了
	"rescue": ["charm", 3],     # 把被扣走的自己人带回来
}
const CLINICS := ["pharmacy", "lab"]      # 这几种你的设施也收血浆、器官：不用人，钱比黑市少 CLINIC_LESS 张，不算黑市买卖
const CLINIC_TAKES := ["血浆", "器官"]
const CLINIC_LESS := 2
const CAUSE_LOOK := {"kind": "cause", "solo": true, "open": true}      # 只是画法：主张不是一家组织，色条不和组织同色（作者 2026-12-28）
const METHOD_LOOK := {"kind": "practice"}      # 只是画法：方法卡是东西，色条用「实践」的品红，不和别的东西混；不是新的种类
const METHOD_MAX := 3          # 方法最高几级。每高一级暴露的机会降一档，到顶不暴露
const METHOD_GROW := 3         # 用它办成一件价不低于 级别 × 这个数 的事，它长一级
const STAGE_METHODS := {3: ["offload"], 4: ["abduct", "kill"]}      # 到了哪一段，哪几种方法出现在你手里
const OFFLOAD_CASH := 2        # 脱手一处地点：它的级别 + 这么多张现金
const DEATH_METHOD := "purge"                  # 查出陌生男人是怎么死的，得到这一种
const LEARN := {"camp": {"method": "snipe", "cash": 8, "time": 60.0}, "den": {"method": "lure", "cash": 8, "time": 60.0}}      # 在哪处设施能学哪一种：一名会这一样的特工 + 学费
const METHOD_HELD := 0.5       # 3 级以上的组织，多大机会手里有一张方法卡
# ---- 值钱的东西：卖的时候多出几张现金（按东西的种类，不按哪一张）。没写的都是 1 ----
const WORTH := {"血浆": 4, "器官": 6, "藏品": 3, "虚拟货币": 3, "冷钱包": 4, "毒品": 3, "货包": 4}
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
	"order": {"time": 5.0, "needs": {"item": 1}, "out": "cash"},      # 收购单：只收它写着的那一样，价比黑市高 ORDER_MORE 张；收到就撤
	# 招牌设施。n = 一次出几个；icon = 不管谁来做，出的都是这一样；made = 那件东西叫什么
	"dock": {"time": WORK_TIME, "needs": {"person": 1}, "out": "goods", "n": 2},                                      # 码头：一个人 -> 2 物资
	"depot": {"time": 5.0, "needs": {"item": 1}, "out": "cash", "n": 2},                                              # 货栈：东西卖 2 张现金
	"lab": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "tech"},          # 实验室：出设备
	"club": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "talk"},         # 会所：出礼物
	"vault": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "plot", "made": "假账户"},        # 金库：出假账户（查账的先拿它，见 DECOYS）
	"pharmacy": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "force", "made": "药剂"},   # 药房：出药剂（红边，和武器一样用）
	"rig": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "tech", "made": "虚拟货币"},   # 机房：出虚拟货币（卖得贵，见 WORTH）
	"cook": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "talk", "made": "毒品"},          # 制毒间：出毒品（卖得贵）
	"armory": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "item", "icon": "force", "made": "消音武器"},   # 军械铺：出消音武器（带着动武不暴露，见 QUIET）
	"press": {"time": WORK_TIME, "needs": {"person": 1, "goods": CRAFT_GOODS}, "out": "marked", "n": 3},      # 印刷间：出 3 张被追踪的现金，洗过才能花
	"barracks": {"time": 20.0, "needs": {"person": 1, "cash": 3}, "out": "point"},                           # 兵营：一个人 + 3 张现金 -> 他的本事加 1 点（到 DRILL_MAX 为止）
	"port": {"time": 5.0, "needs": {"cash": 2}, "out": "item", "icon": "force"},                              # 暗港：2 张现金买一件武器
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
## 酬劳三选一。第一样每次都有（现金：再穷也有路走）；另外两样，一样从 PAY_BASE 抽，一样从到了段数的 PAY_LATE 抽（还没有就都从 PAY_BASE 抽）。
## n = 几张（「带来」的翻倍；one = 不翻倍）；grow = 到了 PAY_GROW 段多 1 张；from = 从第几段起；
## what：cash 现金 / goods 物资 / 四种本事 = 一件那样的东西 / marked 被追踪的现金 / made = 某处招牌设施出的那样东西（does）/ double 替身
const PAY := [{"what": "cash", "n": 2, "grow": true}]
const PAY_BASE := [{"what": "goods", "n": 3, "grow": true}, {"what": "talk", "n": 1}, {"what": "plot", "n": 1}, {"what": "tech", "n": 1}, {"what": "force", "n": 1}]
## 黑市的货：别人的卡，只认现金，价写在卡上（第 3 句：点数够了就归你）。每次清查换一批。
## 一行和 PAY 一样的写法，多一个 price。place = 一处设施（does 干什么、sub 叫什么）；method = 一张方法卡；talent = 一个有特工资质的人；thing = 一件有名字的东西：没有图标，不出点数，只拿来卖（值多少见 WORTH）
const OFFER_STAGE := 3         # 从第几段起有货
const OFFER_BASE := 2          # 一次摆几件
const OFFER_MAX := 6
const OFFER_MORE := ["depot", "port", "exchange"]      # 你每有一处这样的设施，货多摆一件
const OFFER_SLOTS := [Vector2(-1, 0), Vector2(0, 1), Vector2(-1, 1), Vector2(-2, 0), Vector2(-2, 1), Vector2(1, 1), Vector2(0, 2), Vector2(-1, 2), Vector2(-3, 0), Vector2(-2, 2), Vector2(1, 2), Vector2(-3, 1)]      # 货摆在黑市周围第几格（由近到远），占着的跳过
const OFFERS := [
	{"what": "force", "n": 1, "price": 3, "from": 3},
	{"what": "thing", "key": "plasma", "sub": "血浆", "price": 4, "from": 3},
	{"what": "made", "does": "cook", "price": 4, "from": 3},
	{"what": "talent", "price": 6, "from": 3},
	{"what": "place", "does": "yard", "sub": "仓库", "price": 6, "from": 3},
	{"what": "place", "does": "shop", "sub": "车间", "price": 8, "from": 3},
	{"what": "made", "does": "pharmacy", "price": 5, "from": 4},
	{"what": "made", "does": "armory", "price": 5, "from": 4},
	{"what": "made", "does": "vault", "price": 4, "from": 4},
	{"what": "thing", "key": "organ", "sub": "器官", "price": 6, "from": 4},
	{"what": "place", "does": "depot", "sub": "货栈", "price": 10, "from": 4},
	{"what": "place", "does": "camp", "sub": "训练场", "price": 12, "from": 4},
	{"what": "place", "does": "rig", "sub": "机房", "price": 12, "from": 4},
	{"what": "method", "method": "snipe", "price": 10, "from": 4},
	{"what": "method", "method": "lure", "price": 10, "from": 4},
	{"what": "place", "does": "cook", "sub": "制毒间", "price": 8, "from": 4, "fame": "cold"},      # fame = 要带着这一种名声（冷酷）才买得下
	{"what": "place", "does": "press", "sub": "印刷间", "price": 8, "from": 4, "fame": "cold"},
	{"what": "place", "does": "lab", "sub": "实验室", "price": 10, "from": 4, "fame": "calm"},      # 要带着进步
	{"what": "talent", "pts": 3, "price": 8, "from": 4, "fame": "charm"},                         # 3 点的人才：要带着威望
]
const TALENT_SUB := "人才"
const ORDERS := 1              # 每次清查，黑市旁边挂几张收购单
const ORDER_MORE := 3          # 收购单比黑市多给几张
const PAY_LATE := [
	{"what": "made", "does": "cook", "n": 1, "from": 3},           # 毒品：卖得贵
	{"what": "thing", "key": "plasma", "sub": "血浆", "n": 1, "from": 3},
	{"what": "talent", "n": 1, "one": true, "from": 3},            # 一个有特工资质的人
	{"what": "place", "does": "yard", "sub": "仓库", "n": 1, "one": true, "from": 4},
	{"what": "thing", "key": "organ", "sub": "器官", "n": 1, "from": 4},
	{"what": "method", "method": "lure", "n": 1, "one": true, "from": 5},
	{"what": "method", "method": "snipe", "n": 1, "one": true, "from": 5},
	{"what": "marked", "n": 5, "from": 3},                         # 多，但要洗
	{"what": "made", "does": "rig", "n": 1, "from": 3},            # 虚拟货币：卖得贵
	{"what": "made", "does": "vault", "n": 1, "from": 4},          # 假账户：挡查账的
	{"what": "made", "does": "pharmacy", "n": 1, "from": 4},       # 药剂：动武不暴露
	{"what": "made", "does": "armory", "n": 1, "from": 4},         # 消音武器：动武不暴露
	{"what": "double", "n": 1, "one": true, "from": 4},            # 替身：叠到你的一名特工身上，从此连着他
]
const PAY_GROW := 4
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
	"forgery": {"label": "造假团伙", "places": ["纸库", "制版间"], "sign": ["印刷间", "press"], "things": ["假证件", "印版"], "icon": "plot"},
	"smuggle": {"label": "走私团伙", "places": ["泊位", "暗舱"], "sign": ["暗港", "port"], "things": ["私货", "航线图"], "icon": "talk"},
	"merc": {"label": "佣兵团", "places": ["营房", "靶场"], "sign": ["兵营", "barracks"], "things": ["军牌", "雇佣合同"], "icon": "force"},
	"detect": {"label": "侦探社", "places": ["接待室", "资料室"], "sign": ["暗室", "den"], "things": ["卷宗", "窃听器"], "icon": "plot"},
	"bank": {"label": "银行", "places": ["票据间", "营业部"], "sign": ["金库", "vault"], "things": ["保险箱", "凭证"], "icon": "plot"},
}
## sign = 这一行的招牌设施（名字、它干什么）：每家组织都有一处。拿到那处设施就能用，不用拿下整家（作者 2026-12-28）。
## 它们都是 WORKS 里的一行，还是那一句“把要的东西叠到你的地点上，它出东西”，只是数不一样。
const TRAINS := ["house", "camp", "den"]      # 能带新人受训的地点：事务所的安全屋，和安保的训练场
const DOES := ["yard", "shop"]
## 东西带什么图标。账户没有图标：拿下来是一摞现金
const THING_ICON := {"军牌": "force", "雇佣合同": "talk", "假证件": "plot", "印版": "tech", "私货": "talk", "航线图": "plot", "卷宗": "plot", "窃听器": "tech",
	"冷钱包": "tech", "矿机": "tech", "货包": "talk", "暗账": "plot", "枪箱": "force", "订货单": "talk", "汇票": "plot", "密码本": "tech",
	"样本": "tech", "配方": "tech", "合同": "talk", "账册": "plot", "货柜": "plot", "提单": "plot",
	"武器箱": "force", "名单": "plot", "藏品": "talk", "货样": "talk", "病历": "talk", "药品": "tech", "保险箱": "plot", "凭证": "plot"}
const ACCOUNTS := ["账户", "私人账户"]
const HOME_SHARE := 0.5       # 一家公司里，有影响力的人有多大机会来自公司的老家；其余来自世界各地
## 个体只有有影响力的人：每家组织的负责人、管钱的人，偶尔再加一个关键人物。普通雇员不做成卡。
const SIGNERS := ["负责人", "财务主管"]
const KEY_POSITIONS := ["幕后出资人", "法律顾问", "技术负责人"]
const FREE_ROLES := ["掮客", "中间人", "调查记者", "退休警长"]
const HUNTER := "打手"
## 来找你的人按他那家的行业带一样本事，查完做的事跟着本事走：武力杀人，权谋绑人，声望策反（人回到他们那边），技术冻结现金（变成被追踪的）。来找地方的都带武力
const HUNTERS := {"force": "打手", "plot": "绑匪", "talk": "说客", "tech": "查账人"}
const BOMBER := "爆破手"        # 带武力的行业派来找地方的：没守住，地方炸掉（别的行业是把地方夺回去）
const SNIPER := "狙击手"        # 带武力的行业到了 SNIPER_LEVEL 级派来找人的：武力守不住他；目标躲进你的地点，他查得慢
const SNIPER_LEVEL := 4
const SNIPER_HIDE := 0.25      # 目标躲在你的地点里，狙击手的倒计时走多快
## 反制的卡：来人没守住时，你手里有这一样，他拿走（或者杀掉）的是它；派他来的人也就查明了。按来人带的本事认
const DECOYS := {"tech": "假账户", "force": "替身"}
## 替身：三选一里给的。叠到你的一名特工身上，从此连着他。是你的人，不付掩护费，没有本事；来杀他的人杀的是替身。一人一个
const FOE_STAGE := 5           # 到了这一段（你动过武以后），哪家派人来找你，那家就有一个人认得你了：敌对。敌对的人拉拢不了，只能除掉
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
const ROLE_ICON := {"负责人": "plot", "财务主管": "tech", "幕后出资人": "talk", "法律顾问": "talk", "技术负责人": "tech",
	"掮客": "talk", "中间人": "plot", "调查记者": "talk", "退休警长": "force", "人才": "talk", "打手": "force", "爆破手": "force", "狙击手": "force", "替身": "talk", "绑匪": "plot", "说客": "talk", "查账人": "tech"}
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
static func mood_odds(pts: int) -> float:
	return clampf(pts * MOOD_ODDS, 0.0, 1.0)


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
