extends RefCounted
## 规则数据。这里只出现“种类”，不出现任何一张具体的卡：
## 具体的人、组织、地点、物件，以及它们之间的关系，由 core/world_gen.gd 每局生成。
## 卡牌底层（牌摞、拖放、叠放、案情板、毛线）在 core/table_state.gd，和第一版一样。

const TABLE_SIZE := Vector2(3600, 2400)
const CARD_W := 104.0
const CARD_H := 120.0
const STRIP := 28.0            # 牌摞里每张卡露出的标题条高度
const STACK_MAX := 12
## 开局的镜头：画面左上角对着桌上的这一点，事务所正好落在左栏旁边。窗口多大都一样。
const CAM_CORNER := Vector2(686.2, 266.2)
const CAM_ZOOM := 0.9

## 事务所和案卷的上边线对齐；特工排在事务所下面，第一个和线索板的上边线对齐。
const OFFICE_POS := Vector2(1024, 284)
const CASE_OFF := Vector2(0, -136)      # 案卷放在它的线索板左上角外面
## 线索板的位置：一个案子占一块，结案后腾出来给下一个案子。
const BOARD_SLOTS := [Rect2(1150, 420, 940, 664), Rect2(1150, 1236, 940, 664), Rect2(2230, 420, 940, 664)]
const BOARD_STEP := Vector2(150, 150)   # 新卡落在线索板上的格子

## 底层留着的买卖区：这一版没有
const SELL_RECT := Rect2()
const PACK_ZONES := {}

const PROBE_TIME := 6.0        # 查一个问号要多久
const STAKE_TIME := 30.0       # 别人保管的记录，里面没有你的人时只能蹲守，慢得多
const SLOT_CAP := 3            # 一个问号里最多几条线，免得一查冒出一大堆

## 钱：结案的报酬、摸清一家组织的赏金、每家听你的组织在每次结案时的分成。
const CASE_PAY := 1
const MAP_PAY := 1
const OWN_PAY := 1
## 收买一个人要几张现金：基础价，加上他有签字权的每样东西，封顶。
const BRIBE_BASE := 1
const BRIBE_SIGN := 1
const BRIBE_MAX := 3
const OPEN_GUARD_MS := 500     # 双人：别人刚点开或收起的卡，这么久之内另一个人再点不算

# ---- 卡的种类 ----
const KIND_NAMES := {"individual": "个体", "organization": "组织", "place": "地点", "asset": "物件",
	"event": "事态", "unknown": "未知", "fund": "资金"}
## 每一类卡是干什么的（界面右上角的说明面板用）
const KIND_HELP := {
	"individual": "有影响力的人。特工能派出去调查：从他右上角的图钉拉一根线到要查的卡上。别的人可以收买：把够数的现金叠到他身上。",
	"organization": "组织是容器，不能直接查。点一下打开，里面扣着它的关键位置；再点一下收起。",
	"place": "一个地点。卡底的小牌是关于它还不知道的事。",
	"asset": "一样东西，比如一个账户。卡底的小牌是关于它还不知道的事。",
	"event": "眼下要解决的事。点一下收起或展开它的线索板；答案出现后，把答案那张卡叠上来。",
	"unknown": "扣着的牌：组织里的一个位置，还不知道上面是谁。派人去查就会翻开。",
	"fund": "结案的报酬。叠到一个人身上，够数他就成了你的人。",
}
## 卡的类型。只有种类，没有具体的卡：名字由生成器填在每张卡自己身上。
## own = 玩家自己的；solo = 不和别的卡叠在一起；open = 点一下会打开或收起。
const CARDS := {
	"agent": {"name": "特工", "kind": "individual", "own": true},
	"office": {"name": "帷幕事务所", "kind": "organization", "own": true, "open": true},
	"person": {"name": "人", "kind": "individual"},
	"place": {"name": "地点", "kind": "place"},
	"item": {"name": "物件", "kind": "asset", "own": false},
	"org": {"name": "组织", "kind": "organization", "open": true},
	"slot": {"name": "位置", "kind": "unknown"},
	"case": {"name": "案卷", "kind": "event", "solo": true, "open": true},
	"cash": {"name": "现金", "kind": "fund"},
}

## 每个种类身上固定有哪些问号。
const SLOTS := {
	"person": ["id", "ties", "goods"],
	"place": ["owner", "people"],
	"item": ["owner", "from", "to"],
	"org": [],
}
const SLOT_NAMES := {"id": "身份", "ties": "往来", "goods": "经手", "owner": "归属",
	"people": "人员", "from": "来源", "to": "去向"}

## 关系的种类：两头各是什么种类（a -> b），各自落在哪个问号里。
## 落在 "pos" 的那一头是组织：它没有问号，这条关系是组织里的一个位置。
## 落在 "" 的那一头没有问号：从那一头查不到这条关系。
## attrs 是线上带的属性，由生成器挑一个填上（works 的属性是职位）。
## seat = 这条关系是组织里的一个席位；keeper = a 替 b 保管记录；
## kept = 这种关系记在保管方手里，保管方里没有你的人时只能蹲守；extra = 不占问号里的名额。
const RELS := {
	"works": {"name": "任职", "a": "person", "b": "org", "sa": "id", "sb": "pos", "attrs": [], "seat": true},
	"owns_p": {"name": "拥有", "a": "org", "b": "place", "sa": "pos", "sb": "owner", "attrs": ["直接名下", "他人代持"]},
	"owns_i": {"name": "持有", "a": "org", "b": "item", "sa": "pos", "sb": "owner", "attrs": ["直接名下", "他人代持"]},
	"handles": {"name": "经手", "a": "person", "b": "item", "sa": "goods", "sb": "owner", "attrs": ["有签字权", "代为跑腿"]},
	"at": {"name": "出没", "a": "person", "b": "place", "sa": "ties", "sb": "people", "attrs": ["常驻", "偶尔露面"]},
	"contact": {"name": "接触", "a": "person", "b": "person", "sa": "ties", "sb": "ties", "attrs": ["来往频繁", "偶尔碰头"]},
	"pays": {"name": "付款", "a": "item", "b": "item", "sa": "to", "sb": "from", "attrs": ["每月小额", "一次性大额"], "kept": true},
	"keeps": {"name": "保管", "a": "org", "b": "item", "sa": "", "sb": "owner", "attrs": [], "keeper": true, "extra": true},
}
const BIG := "一次性大额"
const SMALL := "每月小额"
const SIGN := "有签字权"
const RUN := "代为跑腿"

## 哪一头会把这条关系掩盖起来（从那一头查不到，只能从另一头查），以及掩盖的概率。
const HIDE := {"works": ["a", 0.4], "at": ["a", 0.4], "owns_p": ["b", 0.4], "handles": ["b", 0.2]}

## 案子的问题模板。path 是从问的那样东西走到答案的路：一段一段的 [关系, 出发的那一头]（"*" = 哪一头都行）。
## 最后一段是答案那条线；前面几段是玩家得先翻出来的。问的是哪一类、答案是哪一类，都由路上的关系决定。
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

## 分阶段：每个阶段只多教一样东西。depth 是从起点到答案最少要查几轮。
## 原型阶段左侧先把做法写出来（作者定）。
const STAGES := [
	{"tpl": "handler", "depth": [1, 1], "title": "第一课　派人去查",
		"text": ["特工不在桌上的话，点一下你的事务所，他们会出来。",
			"案卷下面是它的线索板。板上的卡，卡底扣着带「?」的小牌，是还不知道的事。",
			"按住特工右上角的图钉，拉一根线到那张卡上，松手。",
			"等特工查完，小牌翻开，飞出一张新卡，两张卡之间多一根毛线。",
			"案卷变成黄色以后，把黄色的那张卡叠到案卷上。结案有报酬：现金卡。"]},
	{"tpl": "who", "depth": [2, 5], "title": "第二课　组织",
		"text": ["查出来的新卡底下也扣着自己的「?」小牌，可以接着查。把线直接拉到某一张小牌上，就只查那一件事。",
			"写着「组织」的卡和你的事务所一样，是个容器，不能直接查。",
			"点一下组织卡把它打开：里面扣着的位置牌会摆出来。再点一下收回去。",
			"把线拉到一张扣着的位置牌上，把它翻开。",
			"带「…」的小牌是以前查到过的事：点一下就摆出来，不用再查。"]},
	{"tpl": "where", "depth": [2, 4], "title": "第三课　被掩盖的事",
		"text": ["暗下去的「锁」查不了：这件事他本人不说。",
			"一条线有两头。从另一头的卡上去查，一样能查出来。",
			"每根毛线上写着它的性质。不是每条线都通向答案，看线上的字决定先查哪边。"]},
	{"tpl": "money", "depth": [2, 4], "title": "第四课　别人保管的记录",
		"text": ["账户的「来源」「去向」记在保管它的那家组织手里，小牌是带框的「锁」。先查账户的「归属」，能找到保管它的是谁。",
			"锁着也能把线拉上去蹲守，只是要等很久。",
			"更快的办法：打开那家组织，翻出里面的一个人，把现金叠到他身上。够数，他就成了你的人：卡变成黑色，和特工、事务所一样。",
			"一家组织里有你的人，它保管的记录从此不上锁；你的人自己掩盖的事也不再瞒你，暗下去的「锁」变回「?」。",
			"一家组织的席位上全是你的人，它就听你的：每次结案多一份分成。"]},
]
const FREE := {"depth": [2, 5], "cases": 2, "title": "自由调查",
	"text": ["现在同时有两个案子，人手和现金要自己分配。",
		"点一下案卷，可以收起或展开它的线索板。",
		"第二块线索板在下面：右键拖动桌面，或者滚轮缩小。",
		"摸清一家组织的全部席位有赏金。你的人和查到过的事，换了案子也还在。",
		"每一局的世界都是重新生成的。"]}
const NEW_AGENT_AT := [4, 8]     # 结掉第几个案子时，事务所里多一名特工
const HELP := [      # [手势, 效果]
	["拖一张卡", "搬动，或叠到别的卡上"],
	["从牌摞中间拖", "带走它下面的牌"],
	["空白处拖框", "框选，一起搬动"],
	["点线上的「停」", "叫停这次调查"],
	["现金叠到人身上", "收买"],
	["点「…」小牌", "摆出已知的事"],
	["右键拖", "平移"],
	["滚轮", "缩放"],
	["空格", "暂停"],
	["M", "换音量"],
	["H", "收起或展开这里"],
	["F1", "调试"],
]

## 组织的行业。具体的公司在 data/content/orgs.json：都是现实公司的改版，每家写着行业和三个城市。
## places 是它名下会有的地点，things 是它手里会有的东西（都只是种类，名字是生成的）。
const ORG_TYPES := {
	"pharma": {"label": "药企", "places": ["实验室", "仓库"], "things": ["样本", "配方"]},
	"fund": {"label": "基金", "places": ["办公室", "会所"], "things": ["合同", "账册"]},
	"freight": {"label": "货运", "places": ["码头", "车场"], "things": ["货柜", "提单"]},
	"guard": {"label": "安保", "places": ["训练场", "值班室"], "things": ["武器箱", "名单"]},
	"trade": {"label": "贸易", "places": ["门店", "货栈"], "things": ["藏品", "货样"]},
	"clinic": {"label": "医疗", "places": ["病房楼", "药房"], "things": ["病历", "药品"]},
	"bank": {"label": "替人保管", "places": ["营业部", "金库"], "things": ["保险箱", "凭证"], "keeps": true},
}
## 物件不只是账户：每家组织手里还有一两样自己那一行的东西（things）。cls 标在对象身上，经营层按它给成果。
const THING := "thing"
const ORG_NORMAL := 4          # 每个世界几家普通组织
const ORG_KEEPERS := [1, 2]    # 几家替别人保管记录的组织
const HOME_SHARE := 0.5       # 一家公司里，有影响力的人有多大机会来自公司的老家；其余来自世界各地
## 个体只有有影响力的人：每家组织的负责人、管钱的人，偶尔再加一个关键人物。普通雇员不做成卡。
const SIGNERS := ["负责人", "财务主管"]
const KEY_POSITIONS := ["幕后出资人", "法律顾问", "技术负责人"]
const FREE_ROLES := ["掮客", "中间人", "调查记者", "退休警长", "议员"]
const AGENT_NAMES := ["特工 甲", "特工 乙", "特工 丙"]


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


## 这一版没有敌人和箱子；底层还留着这两个判断。
static func is_enemy(_type: String) -> bool:
	return false


static func is_pack(_type: String) -> bool:
	return false


## 这种问法的答案是哪一类东西：路上最后一段关系的另一头。
static func answer_kind(tpl: String) -> String:
	var path: Array = TEMPLATES[tpl].path
	if path.is_empty():
		return "person"          # money：答案是最后经手的那个人
	var hop: Array = path[path.size() - 1]
	return RELS[hop[0]].a if hop[1] == "b" else RELS[hop[0]].b


static func slot_of(rel: String, side: String) -> String:
	return RELS[rel]["s" + side]


static func edge_label(rel: String, attr: String) -> String:
	return RELS[rel].name if attr == "" else "%s · %s" % [RELS[rel].name, attr]
