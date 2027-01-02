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
const PILE_ROOM := [6, 4, 2]     # 新出的卡另起一摞时，先找摆得下几张的空位
const CAM_CORNER := Vector2(686.2, 266.2)      # 开局的镜头：画面左上角对着桌上的这一点
const CAM_ZOOM := 0.9

# ---- 桌子：左边是别人的，右边是你的 ----
const BOARD := Rect2(1024, 300, 616, 936)      # 唯一的一块线索板；卡多了往下长
const BOARD_STEP := Vector2(148, 156)          # 板上的格子（卡上方要留一条，画它的价）
const BOARD_PAD := Vector2(20, 64)
const BOARD_GROW := 8                          # 找空格时，板子最多往左、往下再长几格
const BOARD_GROW_COST := 3.0                   # 往外长一格，当作远这么多格
const FOLD_KEEP := 1.5                         # 组织摆开时，离它几格以内的卡回原位；再远的收到它身边
const DESK := Vector2(1664, 480)               # 你这边第一个空位
const DESK_STEP := Vector2(120, 156)
const DESK_COLS := 3
const DESK_SEEN := 3                         # 你这边头几排：不挪镜头就整张看得见。筹建卡摆在这几排里
const JOB_POS := Vector2(1664, 300)            # 委托
const MARKET_POS := Vector2(2024, 300)         # 黑市
const SHOP := Rect2(2008, 236, 256, 672)       # 黑市这一栏：黑市和它的货都摆在里面
const ORDER_POS := Vector2(2024, 988)          # 收购单这一栏的第一格
const ORDER_BOARD := Rect2(2008, 924, 256, 204)
const BUZZ_POS := Vector2(2024, 1208)          # 热点那张卡在它那一栏里的位置
const BUZZ_ZONE := Rect2(2008, 1144, 256, 504) # 热点这一栏：在黑市和收购下面，有热点时才打开。高到放得下最高的一摞
const ZONE_GAP := 16.0                         # 栏和栏之间至少隔这么远
const PICK_POS := Vector2(1664, 1104)          # 三选一摆在哪

# ---- 时间（秒）----
const PROBE_TIME := 6.0        # 查一个问号
const PERSON_EXTRA := 1        # 人比地点和东西难搞到：价多这么多个实心点（作者 2026-12-27：人员不应该更难搞到吗）
const KNOWS_SPEED := 3.0       # 你的人去查他认识的卡（之间有查明的线）：快这么多倍，而且一根线翻到底，不看他带几点
const TAKE_TIME := 8.0         # 点数够了以后，多久拿下来
const WORK_UNIT := 5.0         # 地点干活的一档是多久；每一行是几档写在 WORKS 里
const WORK_TIME := 10.0        # 基础产出（2 档）要多久。别处拿它当“干一次活”的尺子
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
const CRAFT_GOODS := 2         # 造一件基础的东西，要几份素材
const GOODS_SALE := 4          # 黑市收素材：这么多份（哪种都行，能混）换 1 张现金。比造成东西再卖亏一半：没有加工设施时的出路（作者 2026-12-30）
## 对手随级别升级：那家是几级，一次派几个人来、查多久就动手。多出来的人去找你从那家弄来的别的卡
const HUNT_CALM := 2          # 指挥所建成以前，大组织不把你当对手：来的人按这一级算（一次一个）
const HUNT := {1: [1, 60.0], 2: [1, 60.0], 3: [2, 60.0], 4: [2, 45.0], 5: [3, 45.0]}
# ---- 掩护与暴露（docs/design/cover.md）----
const LOUD := {"weapon": 0.5, "bare": 0.3}      # 动武以后出手的人暴露的机会：带普通武器、空手。强夺地方，地方必定暴露
const QUIET := ["麻醉药", "消音武器", "狙击枪"]    # 用这几样动武不暴露
const DOSE := "麻醉药"             # 麻醉用的：只在扣人（结果是 hold 的方法）时算点、才不暴露
const LAY_TIME := 30.0         # 暴露的特工在安全屋躲多久，出来换个名字
const WASH_TIME := 5.0         # 洗一张被追踪的现金要多久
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
	"offload": {"icon": "", "on": ["place", "org"], "own": true, "result": "sold", "loud": 0.0},      # 脱手：你的一处地点或一家组织卖掉，换现金；追它的人扑空。组织腾出名额，由别人接手
	"scout": {"icon": "", "on": [], "own": true, "result": "scout", "loud": 0.0},            # 排查：不对哪张卡用，和一名特工叠在一起。他闲着就自己到线索板上去查还有「?」的卡，一张接一张（作者 2026-12-31）
	"trade": {"icon": "", "on": [], "own": true, "result": "trade", "loud": 0.0},            # 炒币：不对哪张卡用，和一名特工、几枚虚拟货币叠在一起。每过一阵，币多一枚或者少一枚（作者 2026-12-31）
	"feynman": {"icon": "", "on": [], "own": true, "result": "teach", "loud": 0.0},          # 费曼学习法：不对哪张卡用，受训时一起叠上。带教的人得经验，训练慢一倍
}
const DRILL_MAX := 4           # 花钱练，最多练到几点；再往上只能靠办成比自己强的事
const RARE_ORG := 5            # 组织到了这个级别算稀有（只影响画法）：大的
const MID_ORG := 3             # 到了这个级别是中等的（只影响画法）：图标垫一块颜色。正好是没有指挥所就拿不动的那一档（WALL 从这一级起）
const RARE_THING := 4          # 一件东西顶到这么多点算稀有（工坊做的基础款是 THING_PTS）
const SCOUT_STEP := 1.5        # 排查：查完一张，隔这么久动身去下一张
const TRADE := {"sub": "虚拟货币", "time": 20.0, "odds": 0.4, "skill": "tech", "more": 0.05, "top": 0.7}      # 炒币：炒哪一种东西、多久一回、多一枚的机会（不然就少一枚）；炒的人每有 1 点 skill 机会多 more，最多到 top（作者 2026-12-31：“技术高的人赚的概率高可以”）
const LODGE := {"does": "lodge", "force": 2, "time": 4.0}      # 猎手小屋：里面的人多几点武力；武力够除掉来人，就自己动手，瞄这么久。不暴露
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
## 特工的经验：带头拿下一张卡，得它的价那么多经验；攒够 点数 ×（点数 + 1）× XP_STEP 就升一级，越往上越贵。
## 一点很要紧（作者 2026-12-29：“特工的升级现在有点太容易了，一点属性应该是很关键的”）：升到 LEVEL_CAP 就停，要更强先把指挥所建起来。
## 擅长的那一样不到 SECOND_AT 点，长它；到了，下一级一定长出另一样（随机）；之后在这两样里随机长。最多 SKILLS_MAX 样。
const XP_STEP := 2
const LEVEL_CAP := [3, 6]       # 特工一共最多练到几点：[事务所, 指挥所]。招来的人本来就更强的，不往下压
## ---- 素材和做出来的东西（docs/design/materials.md）----
const MATS := {"parts": "零件", "chem": "化学品", "info": "情报"}      # 三种素材。各由一批行业的普通地点出（ORG_TYPES 的 mat）
const CHEM_OF := {"血浆": 2, "器官": 2}      # 这几样东西一张当几份化学品用
const CRAFT_CAP := 4           # 加工最多加到几点
const BASIC_PTS := [2, 3]      # 几点的东西能拿去加工、装配：基础的，和偷来的低级货
## 有名字的东西。icon、pts = 带几点哪种属性；没写的不出点数。用法各在 table_state.gd 里，文字在 note.<键>
const THINGS := {
	"burner": {"sub": "一次性手机"}, "line": {"sub": "专线"}, "molotov": {"sub": "燃烧瓶", "icon": "force", "pts": 1}, "keycard": {"sub": "门禁卡", "icon": "plot", "pts": 1},
	"ticker": {"sub": "行情终端"}, "stim": {"sub": "提神药"}, "booster": {"sub": "神经增强剂"}, "report": {"sub": "调查报告", "icon": "plot", "pts": 4},
	"camera": {"sub": "针孔相机"}, "smoke": {"sub": "烟幕弹", "icon": "force", "pts": 1}, "mask": {"sub": "仿真面具", "icon": "talk", "pts": 3}, "idkit": {"sub": "假护照"}, "deed": {"sub": "假产权证"},
	"ransom": {"sub": "勒索软件"}, "jammer": {"sub": "信号干扰器"}, "chip": {"sub": "加密芯片"}, "drone": {"sub": "无人机"},
	"armor": {"sub": "护甲"}, "bomb": {"sub": "炸药", "icon": "force", "pts": 3}, "gas": {"sub": "催泪瓦斯"}, "sniper": {"sub": "狙击枪", "icon": "force", "pts": 3},
	"modular": {"sub": "模块化武器", "icon": "force", "pts": 3}, "breaker": {"sub": "账户破解器", "icon": "tech", "pts": 3},
	"fake": {"sub": "假钞"},
	"account": {"sub": "安全账户"}, "wallet": {"sub": "加密钱包"},
}
## 车间出什么，看放了什么素材、是哪种车间；谁来做都一样（作者 2026-12-30）。一份出便宜的，两份一样的出基础的（MADE），两份不一样的出装备，三种齐了出好东西
const CHEAP := {"parts": "burner", "chem": "molotov", "info": "keycard"}
const GEAR := {
	"talk": {"parts+info": "ticker", "parts+chem": "stim", "chem+info": "booster", "parts+chem+info": "report"},
	"plot": {"parts+info": "idkit", "parts+chem": "smoke", "chem+info": "camera", "parts+chem+info": "mask"},
	"tech": {"parts+info": "ransom", "parts+chem": "jammer", "chem+info": "chip", "parts+chem+info": "drone"},
	"force": {"parts+info": "armor", "parts+chem": "bomb", "chem+info": "gas", "parts+chem+info": "sniper"},
}
## 放上去管一阵的东西 -> 放在哪：agent 你的特工，own 你的特工或地点，place 你的地点，market 黑市，office 你的事务所，org 别人的组织
const BOOSTS := {"stim": "agent", "booster": "agent", "camera": "agent", "jammer": "hunted", "gas": "place", "ticker": "market", "chip": "office", "ransom": "org"}
const BOOST_TIME := 300.0      # 管多久。加密芯片不看时间，管到下次清查
const STIM_SPEED := 1.2        # 提神药：干活快到几倍
## 信号干扰器（作者 2027-01-01）：叠到一张正被追查的卡上就用掉，在桌上那个位置留一个圈，管 JAM_TIME 秒；卡的中心落在圈里的，追查它的倒计时都按 JAM_SPEED 走。圈不跟着卡走
const JAM_SPEED := 0.5
const JAM_TIME := 300.0
const JAM_RADIUS := 180.0      # 大概摆得下四张卡（两列两行）
const GAS_LESS := 2            # 催泪瓦斯：来动手的人少几点武力
const CHIP_LESS := 5           # 加密芯片：下次清查的掩护费一共少付几张
const RANSOM_LESS := 1         # 勒索软件：那家名下每张卡少要几点
const SMOKE := "烟幕弹"         # 带 1 点武力。带着强夺地点：那处地点不暴露，警戒的也不算
const BOMB := "炸药"           # 带着去动一处地点：炸掉，不归你
const BLAST_KILL := {1: 0.4, 2: 0.3, 3: 0.2, 4: 0.1, 5: 0.1}      # 炸掉一处地点，在那儿出没的人各有多大机会一起死（按那家的级别）
const MODULAR := "模块化武器"    # 带着它被突袭，替他挡一次
const BREAKER := "账户破解器"    # 带着查警戒的账户，不暴露；点数只对账户算
const FAKE := "假钞"           # 花不出去：卖给不法组织，一张换一张；收购单高价收
const FAKE_TIME := 5.0         # 不法组织收一张要多久
const FAKE_ORDER := [4, 8]     # 收购单收假钞：几张换几张现金
const BURNER := "一次性手机"      # 带在身上去查警戒的卡：多半不暴露（BURNER_SAFE），查这一次就用掉
const BURNER_SAFE := 0.7
const LINE := "专线"            # 一件特殊的东西：带 LINE_PTS 点，哪一种属性都顶得上（作者 2026-12-30）。和别的东西分开算，每名特工一条
const LINE_PTS := 1
const LINE_DROP := "src_info"   # 出情报的地点归你的时候，里面留着一条专线；每处一次
const AID_EACH := 1            # 凑点数的时候，每名特工带得动几张帮手：东西、氛围和名声、组织、专线，各算各的。特工不限，现金不限（作者 2026-12-30）
const ID_KIT := "假护照"          # 暴露的特工带着它到安全屋蛰伏，出来换了身份，用掉。没有它蛰伏不了（作者 2026-12-31）
const MASK := "仿真面具"         # 稀有。带 3 点声望（talk），出了力照常用掉；带在特工身上，挡下一次暴露，用掉（作者 2026-12-31）
const DEED := "假产权证"         # 叠到你一处暴露的地点上：换掉产权，不再暴露，用掉
const DRONE := "无人机"          # 稀有。叠到别人的一张卡上：「?」全翻开，锁着的也翻得开，不暴露，用掉
const PRIMER := "速成手册"       # 稀有。叠到你的特工身上：他升一级，用掉
const RARE_SUBS := ["安全账户", "加密钱包", "核心技术", "调查报告","模块化武器", "账户破解器", "无人机", "速成手册", "仿真面具", "道上人脉", "官面人脉", "媒体人脉", "学界人脉", "军方人脉"]     # 这几样东西不靠点数、不靠卖价，也算稀有
const TIES := {"道上人脉": "force", "官面人脉": "plot", "媒体人脉": "talk", "学界人脉": "tech", "军方人脉": "force"}      # 人脉：叠到你的特工身上，引见一个会这一样的人，用掉
const TIE_PTS := 3
const TIE_TIME := 4 * WORK_UNIT      # 人脉放到你的一家组织上，等这么久，人才上门（4 档）
## 收纳的东西（作者 2026-12-31）：稀有，黑市买。keeps = 收哪一样（carries 的键），cap = 最多几张，row = 取出来的是哪种卡（写法和 PAY 的一行一样）。
## 收在里面的不在桌上：黑客盯不上；点一下弹出一张；拖到要付钱的卡上，自己飞出够数的叠上去。收纳的卡用不掉、卖不掉
const WALLETS := {
	"安全账户": {"keeps": "cash", "cap": 50, "row": {"what": "cash"}},
	"加密钱包": {"keeps": "coin", "cap": 10, "row": {"what": "made", "does": "rig"}},
}
const ARMOR := "护甲"            # 带在身上：替他挡一次来杀他的人，用掉
const OUTLAW := ["cartel", "arms", "hawala", "forgery", "smuggle", "merc"]      # 不法的行业：它们的人，不带着冷酷说不动（声望不算）
const OUTLAW_FAME := "cold"
const OUTLAW_STAGE := S_HOLD
const OUTLAW_ICON := "talk"
const FEYNMAN_AT := 2          # 训出第几名特工时，送费曼学习法
const FEYNMAN_SLOW := 2.0      # 带着它训练，时间是几倍
const SECOND_AT := 3
const SKILLS_MAX := 2
const TITLE_AT := 3             # 你的特工一共到几点得称号。称号不换，换身份只换名字
## 什么事算哪条路线：[氛围, 算几分]。每做一件，按这条路线攒着的分掷一次（mood_odds）；出了一张氛围，分清零。
const MOOD_ODDS := 0.25        # 每攒 1 分，多这么大的机会
const MOOD_STAGE := S_HOLD     # 从这一段起才记分、才来氛围：前面几段不插进别的东西
const WATCH_STAGE := S_SWEEP   # 从这一段起，警戒的卡才画条纹、才算数：拿走它的人暴露，调查它没事（作者 2026-12-30：“警戒改成拿走才会，调查不会”）
const DEATH_STAGE := S_BUILD   # 从这一段起，才来问死因的那件案子：引导的最后一件（作者 2026-12-30：玩了很久才查到凶手，不对）
const DEEDS := {
	"vice": ["cold", 2],        # 在黑市买卖一件违禁品（WORTH 里有的）
	"purge": ["cold", 3],       # 除掉自己的人、毁掉自己的地点
	"make": ["calm", 2],        # 设施头一回做出一种东西（DEED_ONCE：同一种再做不算）
	"lab": ["calm", 1],         # 血浆、器官在实验室里用掉
	"learn": ["calm", 3],       # 学会一种方法
	"refine": ["calm", 3],      # 一种方法升了一级
	"heal": ["charm", 1],       # 血浆、器官在药房里用掉
	"spare": ["charm", 1],      # 来查你的人，被你说服走了（花钱、设局不算）。来人多，一次只算 1 分
	"rescue": ["charm", 3],     # 把被扣走的自己人带回来
}
## 三条路线要走得差不多（作者 2027-01-01：“达观目前给的太多了，通过产线生产就几乎无穷无尽，总体上需要手段平衡这三种声望的获得”）：
## 只算头一回的事：同一种东西做第二件不再算分，产线转得再久也不来氛围。
const DEED_ONCE := ["make"]
## 哪一条走在前面，它就来得慢：比得到最少的那一种每多得一张，掷骰子的机会除以（1 + 多的张数）。只管做事攒分来的，送的（热点、扩建黑市、脱手组织）不管
const MOOD_LEAD := 1.0
const CAUSE_LOOK := {"kind": "cause", "solo": true, "open": true}      # 只是画法：主张不是一家组织，色条不和组织同色（作者 2026-12-28）
const CAPTIVE_LOOK := {"kind": "captive"}      # 只是画法：扣在你手里的人，色条用「扣着」的品红，图标是铁栏；不是新的种类
const DEAD_LOOK := {"kind": "equipment"}      # 只是画法：死了的人，色条发灰，图标是墓碑
const METHOD_LOOK := {"kind": "practice"}      # 只是画法：方法卡是东西，色条用「实践」的品红，不和别的东西混；不是新的种类
const METHOD_MAX := 3          # 方法最高几级。每高一级暴露的机会降一档，到顶不暴露
const METHOD_GROW := 3         # 用它办成一件价不低于 级别 × 这个数 的事，它长一级
const STAGE_METHODS := {S_SELL: ["offload"], S_ARMS: ["kill"], S_HOLD: ["abduct"]}      # 到了哪一段，哪几种方法出现在你手里
const OFFLOAD_CASH := 2        # 脱手一处地点：它那家的级别 + 这么多张现金。没有来历的（买来的）当 1 级
const ORG_SALE := [[7, 8], [4, 5], [0, 3]]      # 脱手一家组织：那家的东西还留在你手里几件以上 -> 几张现金（作者 2026-12-30：“根据组织里的东西数量做几个档次”）。另给一张 ORG_SALE_MOOD
const ORG_SALE_MOOD := "charm"
const RESOLD := 2              # 卖掉的组织由新来的人守着：每卖过一次，他多这么多个实心点。反复卖同一家越来越不划算
const DEATH_METHOD := "purge"                  # 查出陌生男人是怎么死的，得到这一种
const LEARN := {"camp": {"method": "snipe", "cash": 8, "time": 60.0}, "den": {"method": "lure", "cash": 8, "time": 60.0}}      # 在哪处设施能学哪一种：一名会这一样的特工 + 学费
# ---- 值钱的东西：卖的时候多出几张现金（按东西的种类，不按哪一张）。没写的都是 1 ----
const WORTH := {"金条": 8, "血浆": 4, "器官": 6, "藏品": 3, "虚拟货币": 6, "冷钱包": 4, "毒品": 6, "货包": 4}
const SWING := {"虚拟货币": [1, 8]}      # 行情不定的东西：只在场外交易点卖（OTC），要一名特工守着；每卖一件，价在这两个数之间重掷一次，不用 WORTH。黑市、货栈、兑换点、收购单不收（作者 2026-12-31：“让出售比特币多消耗一个人力资源”）（作者 2026-12-31：“贩卖价格会波动，每次都得到不一样的价格”）。收购单和热点是讲定的价，不掷
const WASHERS := ["exchange"]      # 这种设施自己洗钱：被追踪的现金叠上去，不用人，每 WASH_TIME 洗一张
const REGROW_EVERY := 2        # 别人的组织每隔几次清查长回一个位置（被拿走的账户、没了的人）
const REGROW_MAX := 2          # 一家最多长回几个
const RIVAL_MORE := 1         # 从你手里活着走掉的来人，那一家下回还派他：每走掉一回多这么多点
const HUNT_EXTRA := 2          # 来找你的人比他那家的级别多几个实心点
const WALL := {3: 4, 4: 6, 5: 9}      # 大组织守得更严：3 级起，名下每张卡多这么多个实心点。单凭几名特工啃不动，要靠指挥所调动别的组织
const LEVELS := [1, 2, 3, 4, 5, 1, 2, 2, 3, 4]      # 每家组织的级别，一个世界 10 家（作者 2026-12-30）：前五家从小到大各一家，后五家再补小的和中等的。3 级起的五家在主张下面
const SLOT_CAP := 3            # 一个问号里最多几条线

# ---- 图标：四个，规则第 3 句 ----
## on = 哪种卡认它；red = 红边：用到外面就留一根线
const ICONS := {
	"talk": {"pic": "social", "on": ["person", "item"]},
	"plot": {"pic": "scheme", "on": ["place", "person"]},
	"tech": {"pic": "terminal", "on": ["item", "place"]},
	"force": {"pic": "blade", "on": ["person", "place", "item"], "red": true},
}

## 对照表：这种身份的人、这种地点认哪两样（武力另算，都认）。表里没有的用 TAKES_DEFAULT。
## 人：管事的认声望和权谋；管钱、跑腿、动手的收现金，再认本行那一样。地点：存东西的认权谋和现金，有设备的认技术和现金，坐人办事的认权谋和技术。
const TAKES_DEFAULT := {"person": ["talk", "cash"], "place": ["plot", "cash"]}
const TAKES := {
	# 人
	"负责人": ["talk", "plot"], "退休警长": ["talk", "plot"], "调查记者": ["talk", "tech"],
	"幕后出资人": ["talk", "cash"], "掮客": ["talk", "cash"], "说客": ["talk", "cash"], "打手": ["talk", "cash"], "保安": ["talk", "cash"], "人才": ["talk", "cash"],
	"财务主管": ["plot", "cash"], "法律顾问": ["plot", "cash"], "中间人": ["plot", "cash"], "绑匪": ["plot", "cash"], "爆破手": ["plot", "cash"], "狙击手": ["plot", "cash"],
	"技术负责人": ["tech", "cash"], "查账人": ["tech", "cash"],
	# 地点：存东西的
	"原料库": ["plot", "cash"], "零件库": ["plot", "cash"], "化工仓": ["plot", "cash"], "车场": ["plot", "cash"], "集装箱场": ["plot", "cash"], "样票室": ["plot", "cash"], "泊位": ["plot", "cash"],
	"晾晒场": ["plot", "cash"], "装具库": ["plot", "cash"], "器械库": ["plot", "cash"],
	"会所": ["plot", "cash"], "码头": ["plot", "cash"], "训练场": ["plot", "cash"], "货栈": ["plot", "cash"], "暗港": ["plot", "cash"], "兵营": ["plot", "cash"],
	# 地点：有设备的
	"@house.sub": ["tech", "plot"],
	"车间": ["tech", "cash"], "修理间": ["tech", "cash"], "化验室": ["tech", "cash"], "备件库": ["tech", "cash"], "机柜间": ["tech", "cash"], "改装间": ["tech", "cash"],
	"制版间": ["tech", "cash"], "兵工坊": ["tech", "cash"], "修械间": ["tech", "cash"],
	"实验室": ["tech", "cash"], "药房": ["tech", "cash"], "制毒间": ["tech", "cash"], "装配间": ["tech", "cash"], "总装车间": ["tech", "cash"], "试产线": ["tech", "cash"], "燃料库": ["plot", "cash"], "元件库": ["plot", "cash"], "军械铺": ["tech", "cash"], "印刷间": ["tech", "cash"],
	# 地点：坐人办事的
	"档案室": ["plot", "tech"], "孵化器": ["plot", "tech"], "装备库": ["plot", "tech"], "代工厂": ["plot", "tech"], "药品库": ["plot", "tech"], "柜台": ["plot", "tech"],
	"通讯室": ["plot", "tech"], "接待室": ["plot", "tech"], "器材室": ["plot", "tech"], "票据间": ["plot", "tech"], "信息中心": ["plot", "tech"], "暗舱": ["plot", "tech"],
	"机房": ["plot", "tech"], "场外交易点": ["plot", "tech"], "兑换点": ["plot", "tech"], "暗室": ["plot", "tech"], "保管库": ["plot", "tech"],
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
const MADE := {"talk": "礼物", "plot": "假证件", "tech": "设备", "force": "武器"}

## 地点干什么活：does -> 要什么、出什么。要的东西写带什么（table_state.gd 的 carries）：
## person 一个人，goods 任意素材，parts / chem / info 哪一种素材，item 一件东西，a.tech 一件技术的基础东西（别的属性同理），cash 现金，money 现金或被追踪的现金。
## out：goods 素材（mat = 哪一种；没写就和放进去的一样），item 基础的东西（icon 哪种属性，made 叫什么），thing 有名字的东西（key），better 原来那件加 add 点，cash / point / line。
## n = 一次出几个。shop = 车间：配方照 CHEAP、MADE、GEAR 排。any = 有几种做法，从上往下挑头一种齐了的。
## **用时按收益定**（作者 2026-12-29：“收益越高的行为用时越久，规范一下”）：time = 档 × WORK_UNIT。
## 1 档 买卖、便宜的小东西；2 档 基础产出、加工、装配；3 档 码头；4 档 值钱的、三种素材的好东西、练 1 点。新加一行先定它是哪一档。
const WORKS := {
	"src_parts": {"time": 2 * WORK_UNIT, "needs": {"person": 1}, "out": "goods", "mat": "parts"},      # 普通地点：一个人 -> 1 份素材，一直出
	"src_chem": {"time": 2 * WORK_UNIT, "needs": {"person": 1}, "out": "goods", "mat": "chem"},
	"src_info": {"time": 2 * WORK_UNIT, "needs": {"person": 1}, "out": "goods", "mat": "info"},
	"shop_talk": {"shop": "talk"}, "shop_plot": {"shop": "plot"}, "shop_tech": {"shop": "tech"}, "shop_force": {"shop": "force"},      # 四种车间：民用、精工、电子、军工
	"market": {"time": 1 * WORK_UNIT, "any": [      # 黑市：一件东西换现金；没有东西可卖，GOODS_SALE 份素材也换 1 张
		{"time": 1 * WORK_UNIT, "needs": {"item": 1}, "out": "cash"},
		{"time": 1 * WORK_UNIT, "needs": {"goods": GOODS_SALE}, "out": "cash", "from": S_SWEEP}]},      # 引导里不收素材：那时能拿到的东西是定数（作者 2026-12-30）
	"order": {"time": 1 * WORK_UNIT, "needs": {"item": 1}, "out": "cash"},      # 收购单：只收它写着的那一样，价比黑市高 ORDER_MORE 张；收到就撤
	# 招牌设施
	"dock": {"time": 3 * WORK_UNIT, "needs": {"person": 1, "goods": 1}, "out": "goods", "n": 3},              # 码头：1 份素材 -> 3 份同样的
	"port": {"time": 1 * WORK_UNIT, "needs": {"money": 3, "goods": 1}, "out": "goods", "n": 3},               # 暗港：不用人，花钱；被追踪的也收
	"depot": {"time": 1 * WORK_UNIT, "needs": {"item": 1}, "out": "cash", "n": 2},                            # 货栈：东西卖 2 张现金
	"exchange": {"time": 1 * WORK_UNIT, "needs": {"item": 1}, "out": "cash", "n": 2},                         # 兑换点：东西卖 2 张现金；还自己洗钱（见 WASHERS）
	"lab": {"time": 2 * WORK_UNIT, "needs": {"person": 1, "a.tech": 1, "chem": 1}, "out": "better", "icon": "tech", "add": 2},      # 实验室、会所：加工，同一件多 2 点
	"club": {"time": 2 * WORK_UNIT, "needs": {"person": 1, "a.talk": 1, "info": 1}, "out": "better", "icon": "talk", "add": 2},
	"armory": {"time": 2 * WORK_UNIT, "needs": {"person": 1, "a.force": 1, "parts": 1}, "out": "item", "icon": "force", "made": "消音武器", "add": 1},      # 军械铺、药房、保管库：加工成另有用处的，只多 1 点
	"pharmacy": {"time": 2 * WORK_UNIT, "needs": {"person": 1, "a.force": 1, "chem": 1}, "out": "item", "icon": "force", "made": "麻醉药", "add": 1},
	"vault": {"time": 2 * WORK_UNIT, "needs": {"person": 1, "a.plot": 1, "info": 1}, "out": "item", "icon": "plot", "made": "假账户", "add": 1},
	"assembly": {"any": [      # 装配间：两件一样的合成一件更强的
		{"time": 2 * WORK_UNIT, "needs": {"person": 1, "a.force": 2}, "out": "thing", "key": "modular"},
		{"time": 2 * WORK_UNIT, "needs": {"person": 1, "a.tech": 2}, "out": "thing", "key": "breaker"}]},
	"rig": {"time": 4 * WORK_UNIT, "needs": {"person": 1, "parts": 2}, "out": "item", "icon": "tech", "made": "虚拟货币"},      # 换钱的三处
	"cook": {"time": 4 * WORK_UNIT, "needs": {"person": 1, "chem": 2}, "out": "item", "icon": "talk", "made": "毒品"},
	"press": {"any": [
		{"time": 4 * WORK_UNIT, "needs": {"person": 1, "info": 2}, "out": "thing", "key": "fake", "n": 6},
		{"time": 2 * WORK_UNIT, "needs": {"person": 1, "chem": 1, "cash": 1}, "out": "thing", "key": "fake", "n": 4}]},
	"otc": {"time": 2 * WORK_UNIT, "needs": {"person": 1, "coin": 1}, "out": "cash"},      # 场外交易点：一名特工 + 一件行情不定的东西（SWING）-> 现金，卖的时候才知道几张。带着炒币就不卖，在这儿炒
	"relay": {"time": 2 * WORK_UNIT, "needs": {"person": 1, "info": 2}, "out": "thing", "key": "line"},      # 联络站：一名特工 + 2 份情报 -> 一条专线（作者 2026-12-30）
	"barracks": {"time": 4 * WORK_UNIT, "needs": {"person": 1, "cash": 3}, "out": "point"},                   # 兵营：他加 1 点（到 DRILL_MAX 为止）
}
const MADE_PTS := 3            # 酬劳和货架上的消音武器、麻醉药、假账户带几点：和自己加工的一样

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
const OFFER_STAGE := S_SWEEP         # 从第几段起有货
const OFFER_MAX := 7           # 货架最多几格（黑市扩建到头）
## 扩建黑市（作者 2026-12-31：“做一个逐渐升级的过程。一些高级货后面升级了才能解锁。最大有四个订单和七个商品”“需要的素材减缓需要的属性，但是后面还需要比特币。三级开始需要冷酷”）：
## 第几级摆几件货、挂几张收购单；need = 升到这一级要投什么：cash 现金，goods 素材（哪种都行），四种属性是点数，cold 是名声“冷酷”，coin 是虚拟货币。OFFERS 里的 lv = 黑市到了几级才卖
const SHOP_TIERS := [
	{"offers": 2, "orders": 1},
	{"offers": 3, "orders": 2, "need": {"cash": 8, "goods": 4, "talk": 2}},
	{"offers": 4, "orders": 2, "need": {"cash": 12, "goods": 6, "talk": 2, "plot": 2, "cold": 1}},
	{"offers": 5, "orders": 3, "need": {"cash": 16, "goods": 8, "talk": 4, "tech": 2, "cold": 1}},
	{"offers": 6, "orders": 3, "need": {"cash": 22, "goods": 10, "plot": 4, "tech": 4, "cold": 1, "coin": 1}},
	{"offers": 7, "orders": 4, "need": {"cash": 30, "goods": 12, "talk": 4, "plot": 4, "tech": 4, "cold": 2, "coin": 1}},
]
const SHOP_MOOD := "cold"      # 每扩建一次黑市，来一张这种氛围（恶名）。点数一律双数，币每次一枚（作者 2026-12-31）
const NEED_PICS := {"cash": "cash", "goods": "supplies", "cold": "fame.cold", "coin": "虚拟货币"}      # 只是画法：筹建卡上这几样画什么
const OFFER_REACH := 3         # 货架只摆够得着的价：不高于你手上的现金加这么多
const OFFER_FLOOR := 4         # 再穷，这个价以内的货也摆
const OFFER_SLOTS := [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(0, 2), Vector2(1, 2), Vector2(0, 3), Vector2(1, 3)]      # 货摆在黑市这一栏的第几格
const ORDER_SLOTS := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]
const OFFERS := [
	{"what": "force", "n": 1, "price": 3, "from": S_SWEEP},
	{"what": "thing", "key": "plasma", "sub": "血浆", "price": 4, "from": S_SWEEP},
	{"what": "made", "does": "cook", "price": 7, "from": S_SWEEP},      # 比卖价（WORTH）高 1：买来就卖是亏的
	{"what": "talent", "price": 6, "from": S_SWEEP},
	{"what": "place", "does": "src_parts", "sub": "零件库", "price": 6, "from": S_SWEEP},
	{"what": "place", "does": "src_chem", "sub": "原料库", "price": 6, "from": S_SWEEP},
	{"what": "place", "does": "src_info", "sub": "档案室", "price": 6, "from": S_SWEEP},
	{"what": "place", "does": "shop_talk", "sub": "民用车间", "price": 8, "lv": 2, "from": S_SWEEP},
	{"what": "place", "does": "shop_plot", "sub": "精工车间", "price": 8, "lv": 2, "from": S_SWEEP},
	{"what": "place", "does": "shop_tech", "sub": "电子车间", "price": 8, "lv": 2, "from": S_SWEEP},
	{"what": "place", "does": "shop_force", "sub": "军工车间", "price": 8, "lv": 2, "from": S_HOLD},
	{"what": "place", "does": "assembly", "sub": "装配间", "price": 10, "lv": 3, "from": S_HOLD},
	{"what": "place", "does": "relay", "sub": "联络站", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "made", "does": "pharmacy", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "made", "does": "armory", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "made", "does": "vault", "price": 7, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "organ", "sub": "器官", "price": 6, "lv": 2, "from": S_HOLD},
	{"what": "place", "does": "depot", "sub": "货栈", "price": 10, "lv": 3, "from": S_HOLD},
	{"what": "place", "does": "camp", "sub": "训练场", "price": 12, "lv": 4, "from": S_HOLD},
	{"what": "place", "does": "rig", "sub": "机房", "price": 12, "lv": 3, "from": S_DONE},      # 虚拟货币到流程中段才露面（作者 2026-12-31）；5 级太靠后，往回挪一半到 3 级（作者 2027-01-01：“虚拟币不要放那么后面”）
	{"what": "method", "method": "snipe", "price": 10, "lv": 3, "from": S_HOLD},
	{"what": "method", "method": "lure", "price": 10, "lv": 3, "from": S_HOLD},
	{"what": "method", "method": "trade", "price": 8, "lv": 4, "from": S_DONE, "must": "calm"},      # must = 不带着这一种名声（进步）不卖
	{"what": "place", "does": "cook", "sub": "制毒间", "price": 8, "lv": 4, "from": S_HOLD, "fame": "cold"},      # fame = 带着这一种名声（冷酷）来买，多算 FAME_LESS 点
	{"what": "place", "does": "press", "sub": "印刷间", "price": 8, "lv": 4, "from": S_HOLD, "fame": "cold"},
	{"what": "thing", "key": "burner", "sub": "一次性手机", "price": 3, "lv": 2, "from": S_HOLD},
	{"what": "thing", "key": "line", "sub": "专线", "price": 4, "lv": 2, "from": S_HOLD},
	{"what": "thing", "key": "idkit", "sub": "假护照", "price": 4, "from": S_SWEEP},
	{"what": "thing", "key": "deed", "sub": "假产权证", "price": 7, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "amr", "sub": "反器材步枪", "icon": "force", "pts": 6, "price": 12, "lv": 5, "from": S_HOLD},
	{"what": "thing", "key": "exosuit", "sub": "外骨骼", "icon": "force", "pts": 5, "price": 10, "lv": 4, "from": S_HOLD},
	{"what": "thing", "key": "drone", "sub": "无人机", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "primer", "sub": "速成手册", "price": 8, "from": S_SWEEP},
	{"what": "thing", "key": "tie_gang", "sub": "道上人脉", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "tie_law", "sub": "官面人脉", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "tie_press", "sub": "媒体人脉", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "tie_academy", "sub": "学界人脉", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "tie_army", "sub": "军方人脉", "price": 8, "lv": 3, "from": S_HOLD},
	{"what": "thing", "key": "armor", "sub": "护甲", "price": 5, "lv": 2, "from": S_HOLD},
	{"what": "thing", "key": "account", "sub": "安全账户", "price": 5, "from": S_SWEEP},
	{"what": "thing", "key": "wallet", "sub": "加密钱包", "price": 5, "lv": 3, "from": S_DONE},      # 和虚拟货币一起露面
	{"what": "place", "does": "lab", "sub": "实验室", "price": 10, "lv": 4, "from": S_HOLD, "fame": "calm"},      # 带着进步少付
	{"what": "talent", "pts": 3, "price": 8, "lv": 4, "from": S_HOLD, "fame": "charm"},                         # 3 点的人才：带着威望少付
]
const MARKET_GIFT := {"what": "thing", "key": "antique", "sub": "藏品", "icon": "talk"}      # 黑市开张时手里多的一件，拿来试着卖。原来是虚拟货币，作者 2026-12-31 改：“那就换成藏品，初始不展示那个比特币”
const TALENT_SUB := "人才"
const ORDER_MORE := 3          # 收购单比黑市多给几张
const PAY_LATE := [
	{"what": "made", "does": "cook", "n": 1, "from": S_SWEEP},           # 毒品：卖得贵
	{"what": "thing", "key": "plasma", "sub": "血浆", "n": 1, "from": S_SWEEP},
	{"what": "talent", "n": 1, "one": true, "from": S_SWEEP},            # 一个有特工资质的人
	{"what": "place", "does": "src_info", "sub": "档案室", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "organ", "sub": "器官", "n": 1, "from": S_HOLD},
	{"what": "thing", "key": "burner", "sub": "一次性手机", "n": 1, "from": S_HOLD},
	{"what": "thing", "key": "line", "sub": "专线", "n": 1, "from": S_HOLD},
	{"what": "thing", "key": "mask", "sub": "仿真面具", "n": 1, "one": true, "from": S_DONE},
	{"what": "thing", "key": "deed", "sub": "假产权证", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "amr", "sub": "反器材步枪", "icon": "force", "pts": 6, "n": 1, "one": true, "from": S_DONE},
	{"what": "thing", "key": "exosuit", "sub": "外骨骼", "icon": "force", "pts": 5, "n": 1, "one": true, "from": S_DONE},
	{"what": "thing", "key": "drone", "sub": "无人机", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "primer", "sub": "速成手册", "n": 1, "one": true, "from": S_SWEEP},
	{"what": "thing", "key": "bullion", "sub": "金条", "n": 1, "one": true, "from": S_SWEEP},
	{"what": "thing", "key": "tie_gang", "sub": "道上人脉", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "tie_law", "sub": "官面人脉", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "tie_press", "sub": "媒体人脉", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "tie_academy", "sub": "学界人脉", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "tie_army", "sub": "军方人脉", "n": 1, "one": true, "from": S_HOLD},
	{"what": "thing", "key": "armor", "sub": "护甲", "n": 1, "one": true, "from": S_HOLD},
	{"what": "method", "method": "lure", "n": 1, "one": true, "from": S_DONE},
	{"what": "method", "method": "snipe", "n": 1, "one": true, "from": S_DONE},
	{"what": "marked", "n": 5, "from": S_SWEEP},                         # 多，但要洗
	{"what": "made", "does": "rig", "n": 1, "from": S_DONE},            # 虚拟货币：卖得贵
	{"what": "made", "does": "vault", "n": 1, "from": S_HOLD},          # 假账户：挡查账的
	{"what": "made", "does": "pharmacy", "n": 1, "from": S_HOLD},       # 麻醉药：动武不暴露
	{"what": "made", "does": "armory", "n": 1, "from": S_HOLD},         # 消音武器：动武不暴露
	{"what": "double", "n": 1, "one": true, "from": S_HOLD},            # 替身：叠到你的一名特工身上，从此连着他
]
const PAY_GROW := S_ARMS
const JOB_DEPTH := 4             # 委托的答案最多离桌上已有的卡几轮

## 教学的几段。每段只多一样；左栏的文字是 stage.N.title / stage.N.text.K，眼下该看哪几句由 table_state.gd 的 _says 定。
## 0 和以下是开场，1 起是正式的游戏。各处的 from、…_STAGE 写的都是这里的段号。
const HINT_TIME := 45.0     # 指挥所建成以后（S_SELL 起），新来的那一样最多闪这么久：不一直催
const S_MEET := -2       # 接头：叠
const S_CASE := -1       # 他的死：连、交委托、用设备凑点数拿安全屋、用现金说服保安
const S_TAIL := 0        # 被追查：到安全屋蛰伏，换一个名字
const S_JOB := 1         # 委托
const S_TAKE := 2        # 控制别人的卡
const S_HIRE := 3        # 招募和受训
const S_PLACE := 4       # 地点干活
const S_MARKET := 5      # 黑市开张
## **到指挥所建成为止是引导**（作者 2026-12-30：“做一串收束好的主线”“把这一串新人引导做完后，才开始引出更多公司和调查”）：
## 板上只有第一家（world.rest 里的都不露面），委托只问它的事，酬劳是定好的，不收掩护费。S_SWEEP 起才是自由的游戏。
const S_BUILD := 6       # 筹建指挥所：把多余的东西存进去。建不成就不往下走。死因的案子也在这一段
const S_SWEEP := 7       # 指挥所建成：清查开始计时、收掩护费；黑市上货；别的组织开始露面
const S_SELL := 8        # 指挥所建成：脱手
const S_ARMS := 9        # 开战：武器和暗杀
const S_HOLD := 10       # 绑架
const S_DONE := 11       # 没有新规则了
const STAGE_HOLD := 30.0      # 一段至少待这么久；清查刚过的这么久里也不进下一段。两样新东西不会一起来
const MARKET_WAIT := 120.0    # 黑市开张以后一直没卖东西，过这么久也往下走
const SELL_WAIT := 60.0      # 一直没卖掉什么，过这么久也往下走
const HIRE_TAKEN := 4         # 没训出特工，但控制了这么多张卡，也往下走
const TAIL_WAIT := 4.0        # 事务所到手以后，过多久有人来追查
const LAY_FIRST := 10.0       # 开场那一次蛰伏要多久：那时桌上没有别的事可做

## 组织的行业。具体的公司在 data/content/orgs.json：都是现实公司的改版，每家写着行业和三个城市。
## places 的第一个出素材（mat = 哪一种）、第二个是车间（shop = 哪一种）；things 是它手里会有的东西（名字是生成的）；icon 是它的人多半会什么。
const ORG_TYPES := {
	"pharma": {"label": "药企", "mat": "chem", "shop": "talk", "places": ["原料库", "车间"], "sign": ["实验室", "lab"], "things": ["样本", "配方"], "icon": "tech"},
	"fund": {"label": "基金", "mat": "info", "shop": "talk", "places": ["档案室", "孵化器"], "sign": ["会所", "club"], "things": ["合同", "账册"], "icon": "talk"},
	"freight": {"label": "货运", "mat": "parts", "shop": "plot", "places": ["车场", "修理间"], "sign": ["码头", "dock"], "things": ["货柜", "提单"], "icon": "plot"},
	"guard": {"label": "安保", "mat": "parts", "shop": "force", "places": ["装备库", "器械库"], "sign": ["训练场", "camp"], "things": ["武器箱", "名单"], "icon": "force"},
	"trade": {"label": "贸易", "mat": "chem", "shop": "talk", "places": ["化工仓", "代工厂"], "sign": ["货栈", "depot"], "things": ["藏品", "货样"], "icon": "talk"},
	"clinic": {"label": "医疗", "mat": "chem", "shop": "talk", "places": ["药品库", "化验室"], "sign": ["药房", "pharmacy"], "things": ["病历", "药品"], "icon": "tech"},
	"crypto": {"label": "交易所", "mat": "parts", "shop": "tech", "places": ["备件库", "机柜间"], "sign": ["机房", "rig"], "things": ["冷钱包", "矿机"], "icon": "tech"},
	# 不法组织：和别的行业完全一样的写法，只是招牌设施出的是违法的东西
	"cartel": {"label": "贩毒集团", "mat": "chem", "shop": "force", "places": ["晾晒场", "兵工坊"], "sign": ["制毒间", "cook"], "things": ["货包", "暗账"], "icon": "force"},
	"arms": {"label": "军火商", "mat": "parts", "shop": "force", "places": ["集装箱场", "改装间"], "sign": ["军械铺", "armory"], "things": ["枪箱", "订货单"], "icon": "force"},
	"hawala": {"label": "地下钱庄", "mat": "info", "shop": "tech", "places": ["柜台", "通讯室"], "sign": ["兑换点", "exchange"], "things": ["汇票", "密码本"], "icon": "plot"},
	"forgery": {"label": "造假团伙", "mat": "info", "shop": "plot", "places": ["样票室", "制版间"], "sign": ["印刷间", "press"], "things": ["假证件", "印版"], "icon": "plot"},
	"smuggle": {"label": "走私团伙", "mat": "chem", "shop": "plot", "places": ["泊位", "暗舱"], "sign": ["暗港", "port"], "things": ["私货", "航线图"], "icon": "talk"},
	"merc": {"label": "佣兵团", "mat": "parts", "shop": "force", "places": ["装具库", "修械间"], "sign": ["兵营", "barracks"], "things": ["军牌", "雇佣合同"], "icon": "force"},
	"detect": {"label": "侦探社", "mat": "info", "shop": "plot", "places": ["接待室", "器材室"], "sign": ["暗室", "den"], "things": ["卷宗", "窃听器"], "icon": "plot"},
	# 招牌设施是装配间的两行：每个世界有且只有一家，排在第 2 或第 3 家（作者 2026-12-30：“以及会刷的新组织”）
	"defense": {"label": "军工企业", "mat": "chem", "shop": "force", "places": ["燃料库", "总装车间"], "sign": ["装配间", "assembly"], "things": ["弹头", "图纸"], "icon": "force"},
	"chips": {"label": "电子厂", "mat": "parts", "shop": "tech", "places": ["元件库", "试产线"], "sign": ["装配间", "assembly"], "things": ["晶圆", "固件"], "icon": "tech"},
	"bank": {"label": "银行", "mat": "info", "shop": "tech", "places": ["票据间", "信息中心"], "sign": ["保管库", "vault"], "things": ["保险箱", "凭证"], "icon": "plot", "keeps": "金库"},
}
## sign = 这一行的招牌设施（名字、它干什么）：每家组织都有一处。拿到那处设施就能用，不用拿下整家（作者 2026-12-28）。
## 它们都是 WORKS 里的一行，还是那一句“把要的东西叠到你的地点上，它出东西”，只是数不一样。
const TRAINS := ["house", "camp", "den"]      # 能带新人受训的地点：事务所的安全屋，和安保的训练场
const ASSEMBLERS := ["defense", "chips"]
const DOES := ["src_parts", "src_chem", "src_info", "shop_talk", "shop_plot", "shop_tech", "shop_force"]
## 普通地点每一样，一个世界里最多几处：出同一种素材的两处，同一种车间一处（作者 2026-12-29：“功能一模一样的设施会刷出很多”）
const SRC_MAX := 2
const SHOP_MAX := 1
const SHOP_LOT := 0.5          # 世界里哪家都没有的那种车间，每次换货有多大机会先摆它
const SHOPS_MIN := 3          # 一个世界的五行里至少凑得出几种车间
## 东西带什么图标。账户没有图标：拿下来是一摞现金
const THING_ICON := {"弹头": "force", "图纸": "plot", "晶圆": "tech", "固件": "tech", "军牌": "force", "雇佣合同": "talk", "假证件": "plot", "印版": "tech", "私货": "talk", "航线图": "plot", "卷宗": "plot", "窃听器": "tech",
	"冷钱包": "tech", "矿机": "tech", "货包": "talk", "暗账": "plot", "枪箱": "force", "订货单": "talk", "汇票": "plot", "密码本": "tech",
	"样本": "tech", "配方": "tech", "合同": "talk", "账册": "plot", "货柜": "plot", "提单": "plot",
	"武器箱": "force", "名单": "plot", "藏品": "talk", "货样": "talk", "病历": "talk", "药品": "tech", "保险箱": "plot", "凭证": "plot"}
const ACCOUNTS := ["账户", "私人账户", "离岸账户"]
const OFFSHORE := "离岸账户"      # 级别到了 OFFSHORE_AT 的组织各多一个，一定是警戒的：拿下出被追踪的现金，张数是普通账户的 OFFSHORE_TIMES 倍
const OFFSHORE_AT := 4
const OFFSHORE_TIMES := 2
const ILLICIT := ["毒品", "血浆", "器官"]      # 违禁品：在黑市买卖它留恶名。别的值钱货不留
const VAULTS := {"金库": "金条"}      # 和账户是一类：拿下，里面的东西到手。写在行业的 keeps 里，那一行每家一个
const VAULT_BY := ["force", "tech"]   # 金库只认这两样：撬开，或者抢
const BAR := {"what": "thing", "key": "bullion", "sub": "金条"}
const HOME_SHARE := 0.5       # 一家公司里，有影响力的人有多大机会来自公司的老家；其余来自世界各地
## 个体只有有影响力的人：每家组织的负责人、管钱的人，偶尔再加一个关键人物。普通雇员不做成卡。
const SIGNERS := ["负责人", "财务主管"]
const KEY_POSITIONS := ["幕后出资人", "法律顾问", "技术负责人"]
const FREE_ROLES := ["掮客", "中间人", "调查记者", "退休警长"]
const AUDIT := "tech"         # 带这一样的行业派来的是查账人：只来一次，得手以后那一家再派人，来的是打手（作者 2026-12-31）
const HUNTER := "打手"
## 来找你的人按他那家的行业带一样本事，查完做的事跟着本事走：武力杀人，权谋绑人，声望策反（人回到他们那边），技术冻结现金（变成被追踪的）。来找地方的都带武力
const HUNTERS := {"force": "打手", "plot": "绑匪", "talk": "说客", "tech": "查账人"}
const BOMBER := "爆破手"        # 带武力的行业派来找地方的：查完，地方炸掉（别的行业是把地方夺回去）
const SNIPER := "狙击手"        # 带武力的行业到了 SNIPER_LEVEL 级派来找你的特工的（人手、没受训的不找）：什么点数都不认（遣不走、除不掉、守不住、查不出是谁派的）；他查完时目标在安全屋这一类地点里（TRAINS），他扑空
const SNIPER_LEVEL := 4
## 黑客（作者 2026-12-31）：手里行情不定的东西多了，有机会招来一个。他不找人、不找地方，盯着你的一枚币；每过 time 秒吸走一样，先 takes[0]，没有了再 takes[1]，都没有就走。
## 他在的时候，你散在桌上的这几样都锁着：拿不动、用不掉、不算数（作者 2026-12-31：“被盯住的现金和比特币锁住不能动”）。收在安全账户、加密钱包里的不受影响。
## 钱和话对他没用，只认技术（凑够他的价，他撤走）；查明他以后才动得了武。武力守不住他
const HACKER := "黑客"
const HACK := {"icon": "tech", "at": 5, "try": 30.0, "odds": 0.3, "time": 30.0, "takes": ["coin", "info", "cash"]}      # at = 手里有这么多枚才可能来；每 try 秒看一次，来的机会 odds
## 反制的卡：来人动手时，你手里有这一样，他拿走（或者杀掉）的是它；派他来的人也就查明了。按来人带的本事认
const DECOYS := {"tech": "假账户", "force": "替身"}
const SPECIAL_LESS := 1      # 有别的用处的东西（不暴露的、挡追查的、卖得贵的），点数比同样来历的少这么多，最少 1 点


## 有自己一种用法的东西（不是拿去凑点数或者卖的）：卡面画成特殊的样子
static func gadget(sub: String) -> bool:
	return sub == PRIMER or TIES.has(sub) or DECOYS.values().has(sub) or thing_of(sub) != ""


## 这件东西是 THINGS 里的哪一个；不是就是 ""
static func thing_of(sub: String) -> String:
	for k in THINGS:
		if THINGS[k].sub == sub:
			return k
	return ""


static var _rows := {}      # does -> 它的全部做法

## 这种地点有哪几种做法，按先后挑
static func recipes(does: String) -> Array:
	if not WORKS.has(does):
		return []
	if not _rows.has(does):
		var w: Dictionary = WORKS[does]
		var out: Array = w.get("any", []) if not w.has("shop") else []
		if w.has("shop"):
			out = []
			var gear: Dictionary = GEAR[w.shop]
			for size in [3, 2]:      # 三种齐的在前，再是两种不一样的
				for mix in gear:
					var mats: Array = mix.split("+")
					if mats.size() == size:
						var needs := {"person": 1}
						for m in mats:
							needs[m] = 1
						out.append({"time": (4 if size == 3 else 2) * WORK_UNIT, "needs": needs, "out": "thing", "key": gear[mix]})
			for m in MATS:
				out.append({"time": 2 * WORK_UNIT, "needs": {"person": 1, m: CRAFT_GOODS}, "out": "item", "icon": w.shop})
			for m in MATS:
				out.append({"time": 1 * WORK_UNIT, "needs": {"person": 1, m: 1}, "out": "thing", "key": CHEAP[m], "small": true})
		elif not w.has("any"):
			out = [w]
		_rows[does] = out
	return _rows[does]


static func special(sub: String) -> bool:
	return QUIET.has(sub) or DECOYS.values().has(sub) or WORTH.has(sub)
## 替身：三选一里给的。叠到你的一名特工身上，从此连着他。是你的人，不付掩护费，没有本事；来杀他的人杀的是替身。一人一个
const FOE_STAGE := S_DONE           # 到了这一段（你动过武以后），哪家派人来找你，那家就有一个人认得你了：敌对。敌对的人拉拢不了，只能除掉
const FACTION := {"label": "主张"}
const CREEDS := 8              # 主张的名字（文字里的 creed.0 到 creed.7）
## 终点：一种主张，背后是一个经济帝国。它的每一家都归你，才算赢。眼下只有一个原型（作者 2026-12-30）：每个世界都是 creed.CREED
const CREED := 0
const CAUSE_FROM := 3          # 级别到了这个数的组织在主张下面；低于它的自己过日子，谁的也不是
const CAUSE_OWNED := 2         # 整家拿下这么多家（不论哪家）……
const CAUSE_SEEN := 2          # ……并且主张名下查出了这么多家，它才从背后露面
const CAUSE_WAR := 90.0        # 露面以后每隔多久，它名下还没归你的一家派人来找你从主张手里拿走的东西
const CAUSE_WARN := 60.0       # 动手前这么久，那一家里有一个人开始筹划：他的卡在板上你就看得见，把他控制住、扣住、除掉，这一次就不来了
const CAUSE_TECH := "核心技术"  # 主张的特色：一件东西，在它最大的那一家手里，警戒。拿到手是一件很强的技术
const CAUSE_EDGE := 2          # 核心技术还在主张手里时，开战以后它名下派来的人多几点
const NAME_MAX := 12            # 你给自己的特工、组织起的名字最长几个字
const CLERK := "保安"          # 事务所里留守的那个人
const CASE_GEAR := "tech"      # 和定金一起留下的一件东西：设备。安全屋要靠它凑够点数
const SEAT_EXTRA := 1          # 事务所的两个位置各多一个实心点：安全屋单凭特工不够，保安单凭特工也不够
const CASE_CASH := 3           # 第一个案子（他在为谁做事）办成：他留下的定金，这么多张现金。拿下事务所以后再给 START_CASH
const OFFICE := {"label": "事务所", "icon": "plot", "base": 2}    # 你的第一家组织：陌生男人留下的。不在真相图里
const ORG_PTS := {1: [3, 5], 2: [6, 9], 3: [10, 13], 4: [14, 17], 5: [18, 20]}    # 一家组织自己带几点：按级别落在一段里（3 到 20 都有），每家不一样；属性看它是哪一行
## 筹建和扩建：一张单独的卡，画着要哪几种属性、各几点，把带这些属性的物品喂进去（作者 2026-12-30：“能吞并多少组织，取决于自己的指挥部能升级到多少级”“凑够这些点数的物品喂在里面才行”）。
## 第一次喂满，事务所成了指挥所（1 级）：特工的上限提高；名下别的组织从此调得动；从此开战（S_ARMS）。之后桌上接着出现扩建，没有最高一级。
## 喂进去几点，指挥所自己就带几点。time = 喂进去一张要多久。
const PROJECT := {"sub": "筹建", "time": 1.0}
const HQ := {"label": "指挥所"}
const HQ_FIRST := ["plot", "tech"]      # 第一级要的两种是定好的：引导里的酬劳和第一家的车间正好供得上
const FIRST_SRC := {"sub": "零件库", "does": "src_parts"}      # 第一家没有招牌设施，换成第二处出素材的地点：它的车间从一开始就做得出假护照（作者 2026-12-31）
const FIRST_TYPE := "detect"   # 第一家永远是这一行，一处出素材的地点、一处车间、一处招牌设施、两个人、一个账户、一件东西：引导用的板是定好的，名字照样每局生成
const JOB_LEVELS := 2          # 引导以后，委托只问级别不高于 指挥所级别 + 这个数 的组织：小的先露面，大的后露面
const CREED_AT := 3            # 指挥所升到第几级，你自己的主张就建立（作者 2027-01-01：“指挥所三级才建立，这个作为主线的一部分被介绍”）
const HQ_KINDS := 1            # 升到第几级，就要几加这么多种属性，最多四种全要。第一级不要武力：那时候还没教动武
const HQ_PTS := 4              # 第一级每种要几点
const HQ_PTS_MORE := 1         # 每高一级，每种多要几点
const HQ_CASH := 10            # 第二级起，扩建还要投入现金：（级别 - 1）× 这么多张。第一级不要：引导里的现金是定数（作者 2026-12-31：“扩建指挥所的每个步骤都要投入一些现金”）
## 花钱筹建的东西（作者 2026-12-31：“大额投入现金的建造设施，比如 20 左右”“可以自动调查的 QOL 级别设施，把它们的筹建项目都弄成需要花钱做的”）：
## 指挥所到了 tier 级，桌上多一张筹建卡，只收现金，cash 张投满就给 row 那一样（写法和 PAY 的一行一样）。黑市不再卖这几样
const PLANS := [
	{"tier": 1, "cash": 20, "row": {"what": "method", "method": "scout"}},
	{"tier": 2, "cash": 20, "row": {"what": "place", "does": "lodge", "sub": "猎手小屋"}},
	{"tier": 1, "has": "coin", "cash": 12, "row": {"what": "place", "does": "otc", "sub": "场外交易点"}},      # has = 手里有了带这一样的卡才出：第一枚虚拟货币到手的时候
]
const LATE_TYPES := ["crypto"]      # 不在一开头碰到的行业：只排在 LATE_FROM 级起的组织里
const LATE_FROM := 2            # 原来是 3 级起（主张名下），往回挪一半（作者 2027-01-01：“虚拟币不要放那么后面”）
const EARLY_TYPES := ["cartel"]      # 前中期就碰得到的行业：每个世界一定有，排在 EARLY_LEVELS 这几级里。它的招牌设施（制毒间）靠夺取到手（作者 2027-01-01：“制毒间可以通过前中期的夺取设施得到。不一定要黑市买”）
const EARLY_LEVELS := [2, 3]
const ORG_CAP := 2             # 事务所时期名下最多几家组织（作者 2026-12-30：“初始的组织名额有一个 2”）
const ORG_CAP_HQ := 4          # 指挥所 1 级时几家
const ORG_CAP_MORE := 3        # 指挥所每一级多容得下几家。满了以后，整家拿下的先不归你，扩建了才归入

# ---- 热点 ----
## 热点是干什么的（作者 2026-12-31：“奖励要平衡，热点事件起到的作用”）：把闲着的人和多余的东西换成平时难得的东西，不是一条来钱的路。
## 定数的尺子：只出人出点数的，投满约值 8 张现金；押现金的，投满净赚约等于押的那么多；收素材、收币的，比平时卖贵，但不到两倍
## 热点（作者 2026-12-30：“小的持续时间三分钟左右的事件，玩家可以无视或者塞东西给他凑点数得到奖励的，或者落空”）：
## 一张自己冒出来、过一阵自己收场的卡。手上先有它要的东西，它才可能来（作者：“得玩家有前置的东西才有概率出”）。
## 投得越多越可能中，投满必中；收场时人回来，别的用掉。桌上最多一件，一局里不重样。
const BUZZ_STAGE := S_DONE      # 教学的几段全讲完才有热点（作者 2026-12-30：“热点事件没有做完教程引导不要出”）
const BUZZ_TIME := 180.0       # 一件摆多久
const BUZZ_FIRST := 75.0       # 进了那一段以后，过多久才开始有
const BUZZ_GAP := 60.0         # 收场以后至少隔这么久
const BUZZ_TRY := 30.0         # 每隔这么久看一次来不来
const BUZZ_ODDS := 0.5         # 看一次，来的机会
const BUZZ_PART := 6           # 没投满时，给不了半件的那种奖励（一件东西、一个人、一份氛围）换成现金：投到几成，就是这个数的几成
const BUZZ_LOOK := {"kind": "chance"}      # 只是画法：送上门的好事，和委托同一种颜色
## has = 前置，几组里满足任何一组就行：属性看你的特工里最高的那个有几点，cash、goods 和东西看有几张，site.X = 有一处这种设施
## mood = 投满了另给一份这种氛围（作者 2027-01-01：“产出也要带氛围”）；帮派火并和灾区募捐的氛围本来就写在 wins 里
## puts = 收什么：of 里的几样只算凑得最多的那一种（mix = 可以混着凑）；n = 要几份 [指挥所建成以前, 以后]
## wins = 中了给什么：times = 第 by 样投进去的，一份换 x 张现金；one = 里面随机一行；odds = 有这么大机会才给；其余照酬劳的写法，n = [以前, 以后]
const BUZZ := {
	"crypto": {"mood": "calm", "has": [{"虚拟货币": 1}, {"site.rig": 1}], "puts": [{"of": ["虚拟货币"], "n": [2, 2]}], "wins": [{"what": "times", "by": 0, "x": 8}]},
	"fight": {"mood": "cold", "has": [{"force": 1, "cash": 3}], "puts": [{"of": ["force"], "n": [3, 6]}, {"of": ["cash"], "n": [4, 7]}], "wins": [{"what": "times", "by": 1, "x": 2}]},
	"wreck": {"mood": "calm", "has": [{"goods": 2}], "puts": [{"of": ["person"], "n": [1, 1]}, {"of": ["goods"], "n": [4, 5]}],
		"wins": [{"what": "one", "of": [{"what": "thing", "key": "bullion", "sub": "金条", "n": [1, 1]}, {"what": "thing", "key": "antique", "sub": "藏品", "icon": "talk", "n": [2, 3]}]}]},
	"hoard": {"mood": "cold", "has": [{"goods": 3}], "puts": [{"of": ["goods"], "n": [5, 8]}], "wins": [{"what": "cash", "n": [5, 8]}]},
	"safe": {"mood": "calm", "has": [{"tech": 1}], "puts": [{"of": ["tech"], "n": [3, 6]}],
		"wins": [{"what": "one", "of": [{"what": "thing", "key": "drone"}, {"what": "thing", "key": "mask"}, {"what": "thing", "key": "primer", "sub": "速成手册"}, {"what": "thing", "key": "booster"}, {"what": "thing", "key": "camera"}]}]},
	"scandal": {"mood": "charm", "has": [{"talk": 2}, {"plot": 2}], "puts": [{"of": ["talk", "plot"], "n": [3, 6]}], "wins": [{"what": "thing", "key": "tie_press", "sub": "媒体人脉"}]},
	"bounty": {"mood": "calm", "has": [{"tech": 1, "设备": 1}, {"tech": 1, "site.shop_tech": 1}], "puts": [{"of": ["tech"], "n": [4, 8]}],
		"wins": [{"what": "cash", "n": [5, 8]}, {"what": "thing", "key": "primer", "sub": "速成手册", "odds": 0.3}]},
	"insider": {"mood": "cold", "has": [{"plot": 1, "cash": 3}], "puts": [{"of": ["plot"], "n": [3, 6]}, {"of": ["cash"], "n": [4, 7]}], "wins": [{"what": "times", "by": 1, "x": 2}]},
	"debris": {"mood": "calm", "has": [{"force": 2}, {"tech": 2}], "puts": [{"of": ["force", "tech"], "n": [4, 7]}], "wins": [{"what": "thing", "key": "drone"}]},
	# 只认武力的三件（作者 2026-12-31：增加暴力冲突）：前置都是一名武力 2 点的特工
	"convoy": {"mood": "cold", "has": [{"force": 2}], "puts": [{"of": ["force"], "n": [4, 7]}], "wins": [{"what": "thing", "key": "bullion", "sub": "金条", "n": [1, 1]}]},
	"turf": {"has": [{"force": 2}], "puts": [{"of": ["force"], "n": [5, 8]}], "wins": [{"what": "force", "n": [1, 2]}, {"what": "mood", "key": "cold"}]},
	"break": {"mood": "cold", "has": [{"force": 2}], "puts": [{"of": ["force"], "n": [4, 7]}], "wins": [{"what": "talent", "icon": "force", "pts": 3}]},
	"relief": {"has": [{"血浆": 1}, {"cash": 6}, {"goods": 4}], "from": MOOD_STAGE, "puts": [{"of": ["cash", "goods", "血浆"], "n": [3, 3], "mix": true}], "wins": [{"what": "mood", "key": "charm"}]},
}
const TALENT := 0.3            # 多少人有当特工的底子。这是单独的一个标记，不看点数；要把他摸透（「?」全翻开）或者他归你了才看得出来
const STRONG := 0.3            # 多少人本事有 2 点（有底子的另算：2 到 3 点）。点数多不等于有底子
const RECRUIT_TWICE := 0.5     # 有底子的人归你时，有这么大机会还要再说服一次；其余的当场答应
const FAME_LESS := 2           # 带着对得上的名声去说服、去买：多算这么多点
const RECRUIT_EXTRA := 2       # 第二次说服（招他当特工）的价：他的点数 + 这个数
const QUIZ_TIME := 12.0         # 审问：扣着的人和你的一名特工叠在一起，每过这么久说出他那家的一个「?」
const RANSOM_EXTRA := 1         # 把绑来的人拿到黑市换赎金：他的点数 + 这个数，几张现金
const RANSOM_WAIT := 4 * WORK_UNIT      # 换赎金要等多久：4 档（一次好几张现金）
const RECRUIT_START := 1       # 招来的人受训时从这么多点起步，只留他擅长的那一样
const TRAIN_TIME := 20.0       # 受训：他每一点本事要这么久。新人、一名带教的特工、学费（他几点就几张现金）一起叠在事务所的安全屋上，才开始算
const STRANGER := "陌生男人"    # 开场那张卡：不在真相图里，接上头他就死了
const ROLE_ICON := {"负责人": "plot", "财务主管": "tech", "幕后出资人": "talk", "法律顾问": "talk", "技术负责人": "tech",
	"掮客": "talk", "中间人": "plot", "调查记者": "talk", "退休警长": "force", "人才": "talk", "打手": "force", "爆破手": "force", "狙击手": "force", "替身": "talk", "绑匪": "plot", "说客": "talk", "黑客": "tech", "查账人": "tech"}
const TRADE_ICON := 0.4       # 每个人只有一种本事（作者 2026-12-27：人人有专精，不要万能的人）：多半是职位那一样，有这么大机会是他那一行的
const AGENT := "特工"
const TRAINEE := "待训"         # 答应为你效力、还没受训的人。人的称呼跟着他眼下的身份走，不写在卡上
const AGENTS := [["林渡", "talk"], ["苏棠", "plot"]]      # 每位玩家一名，固定的（作者 2026-12-27：开局不要随机特工）

const HELP := ["take", "part", "box", "cut", "org", "mark", "sift", "zone", "pan", "zoom", "pause", "sound", "log", "hide"]      # 操作说明：help.X.k / help.X.v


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


## 人和地点按身份分工（作者 2026-12-29：“要尽量专门有分工一点，一般不超过 3 个”）：每种身份、每种地点各认 TAKES 里的两样，再加武力（武力泛用，但招报复）。
## 东西不分：声望、技术、武力；账户不认武力；金库只认 VAULT_BY。
static func accepts(type: String, sub := "") -> Array:
	if type == "org":      # 组织不能拿，只能查：谁去问都行
		return ICONS.keys()
	if type == "item" and VAULTS.has(sub):
		return VAULT_BY.duplicate()
	if TAKES_DEFAULT.has(type):
		var pair: Array = TAKES.get(sub, TAKES_DEFAULT[type])
		return pair.filter(func(k): return k != "cash") + ["force"] + pair.filter(func(k): return k == "cash")
	return ICONS.keys().filter(func(k): return ICONS[k].on.has(type) and not (ICONS[k].get("red", false) and ACCOUNTS.has(sub)))      # 账户不认武力：枪抢不走账上的钱


## 这种卡认的那个干净的图标：锁着的「?」也要它才查得开
static func opener(type: String, sub := "") -> String:
	if TAKES_DEFAULT.has(type):      # 人和地点：它认的第一样本事
		for k in accepts(type, sub):
			if ICONS.has(k) and not ICONS[k].get("red", false):
				return k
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
