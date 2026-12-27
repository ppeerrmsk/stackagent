extends RefCounted
## 规则数据。这里只出现“种类”，不出现任何一张具体的卡：
## 具体的人、组织、地点、物件，以及它们之间的关系，由 core/world_gen.gd 每局生成。

const TABLE_SIZE := Vector2(6400, 9000)
const CAM_START := Vector2(1330, 560)
const CAM_ZOOM := 0.9

const CARD := Vector2(150, 186)      # 线索板上的对象卡（竖卡）
const CHIP := Vector2(44, 44)        # 卡底下扣着的小牌：一个还不知道的问号
const MINI := Vector2(124, 48)       # 组织打开后，里面的一个位置
const CELL := Vector2(236, 262)      # 新卡落在线索板上时用的格子
const BOARD_COLS := 5
const BOARD_OFF := Vector2(0, 240)   # 线索板相对案子卡的位置
const AGENT_SIZE := Vector2(118, 150)
const CASE_SIZE := Vector2(300, 130)
const OFFICE_SIZE := Vector2(130, 150)

const AGENT_START := Vector2(1010, 250)
const OFFICE_POS := Vector2(1004, 470)
const CASE_START := Vector2(1220, 200)
const CASE_STEP := Vector2(1800, 1100)

const PROBE_TIME := 6.0        # 查一个问号要多久
const RECALL_TIME := 1.0       # 已经知道的事，调到这块线索板上只要一会儿
const SLOT_CAP := 3            # 一个问号里最多几条线，免得一查冒出一大堆

## 对象的四个种类。组织是容器：不能直接查，打开后逐个查它的位置。
const KINDS := {
	"person": {"name": "人", "color": Color(0.36, 0.45, 0.62)},
	"place": {"name": "地点", "color": Color(0.42, 0.52, 0.36)},
	"item": {"name": "物件", "color": Color(0.58, 0.48, 0.30)},
	"org": {"name": "组织", "color": Color(0.52, 0.36, 0.52)},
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
## attrs 是线上带的属性，由生成器挑一个填上（works 的属性是职位）。
const RELS := {
	"works": {"name": "任职", "a": "person", "b": "org", "sa": "id", "sb": "pos", "attrs": []},
	"owns_p": {"name": "拥有", "a": "org", "b": "place", "sa": "pos", "sb": "owner", "attrs": ["直接名下", "他人代持"]},
	"owns_i": {"name": "持有", "a": "org", "b": "item", "sa": "pos", "sb": "owner", "attrs": ["直接名下", "他人代持"]},
	"handles": {"name": "经手", "a": "person", "b": "item", "sa": "goods", "sb": "owner", "attrs": ["有签字权", "代为跑腿"]},
	"at": {"name": "出没", "a": "person", "b": "place", "sa": "ties", "sb": "people", "attrs": ["常驻", "偶尔露面"]},
	"contact": {"name": "接触", "a": "person", "b": "person", "sa": "ties", "sb": "ties", "attrs": ["来往频繁", "偶尔碰头"]},
	"pays": {"name": "付款", "a": "item", "b": "item", "sa": "to", "sb": "from", "attrs": ["每月小额", "一次性大额"]},
}
const BIG := "一次性大额"
const SMALL := "每月小额"
const SIGN := "有签字权"
const RUN := "代为跑腿"

## 哪一头会把这条关系掩盖起来（从那一头查不到，只能从另一头查），以及掩盖的概率。
const HIDE := {"works": ["a", 0.4], "at": ["a", 0.4], "owns_p": ["b", 0.4], "handles": ["b", 0.2]}

## 案子的问题模板。rel 是答案那条线的种类，subject 是问题问的是哪一头。
## money 特殊：从一个账户出发，顺着大额付款追到最后一个账户，答案是经手它的人。
const TEMPLATES := {
	"handler": {"rel": "handles", "subject": "b", "q": "谁在经手「%s」？"},
	"money": {"rel": "handles", "subject": "", "q": "从「%s」流出的那笔大钱，最后落到谁手里？"},
	"where": {"rel": "at", "subject": "a", "q": "「%s」平时在哪里出没？"},
	"who": {"rel": "works", "subject": "a", "q": "「%s」在为谁做事？"},
	"owner": {"rel": "owns_p", "subject": "b", "q": "「%s」背后是哪家组织？"},
}

## 分阶段：每个阶段只多教一样东西。depth 是从起点到答案最少要查几轮。
## 原型阶段左侧先把做法写出来（作者定）。
const STAGES := [
	{"tpl": "handler", "depth": [1, 1], "title": "第一课　派人去查",
		"text": ["卡底下扣着的带「?」的小牌，是还不知道的事。",
			"按住特工右边的圆形线头，拖一条线到一张「?」小牌上，松手。",
			"等特工查完，小牌翻开：一根毛线连到一张新卡。",
			"案卷的答案槽亮起来以后，把金边的那张卡拖到案卷上。",
			"线索板上的卡可以随手拿起来挪。"]},
	{"tpl": "money", "depth": [2, 4], "title": "第二课　顺着线往下查",
		"text": ["查出来的新卡底下也扣着自己的「?」小牌，可以接着查。",
			"每根线上写着它的性质，比如「每月小额」「一次性大额」。",
			"不是每条线都通向答案。看线上的字，决定先查哪边。"]},
	{"tpl": "where", "depth": [2, 4], "title": "第三课　被掩盖的事",
		"text": ["带锁的灰色小牌连不上线：这件事从他本人这里查不到。",
			"一条线有两头。从另一头的卡上去查，一样能查出来。",
			"绿色的卡是地点，它有自己的「?」。"]},
	{"tpl": "who", "depth": [2, 5], "title": "第四课　组织",
		"text": ["紫色的卡是组织。组织不能直接查。",
			"点一下组织卡把它打开，里面扣着它的关键位置：人、地点、账户。",
			"把线拖到一张扣着的位置牌上，把它翻开。",
			"你的事务所也是一个组织，点一下可以打开。"]},
]
const FREE := {"depth": [2, 5], "cases": 2, "title": "自由调查",
	"text": ["现在同时有两个案子，人手要自己分配。",
		"点案卷可以收起或展开它的线索板。",
		"每一局的世界都是重新生成的。"]}
const NEW_AGENT_AT := [4, 8]     # 结掉第几个案子时，总部再派来一名特工

const ORG_TYPES := {
	"pharma": {"suffix": ["生物", "制药"], "places": ["实验室", "仓库"]},
	"fund": {"suffix": ["基金会", "资本"], "places": ["办公室", "会所"]},
	"freight": {"suffix": ["运输", "货运"], "places": ["码头仓库", "车场"]},
	"guard": {"suffix": ["安保", "护卫"], "places": ["训练场", "值班室"]},
	"trade": {"suffix": ["贸易行", "商行"], "places": ["门店", "货栈"]},
	"clinic": {"suffix": ["诊所", "疗养院"], "places": ["病房楼", "药房"]},
}
const ORG_PREFIX := ["白鹭", "灰塔", "青禾", "北辰", "赤岸", "南屏", "乌栖", "长汀", "玄圃", "松雪", "临渊", "栖霞"]
## 个体只有有影响力的人：每家组织的负责人、管钱的人，偶尔再加一个关键人物。普通雇员不做成卡。
const SIGNERS := ["负责人", "财务主管"]
const KEY_POSITIONS := ["幕后出资人", "法律顾问", "技术负责人"]
const SURNAMES := ["周", "沈", "陆", "贺", "秦", "顾", "方", "岑", "祁", "阮", "柏", "卓", "骆", "滕", "向", "段", "聂", "易"]
const GIVEN := ["启明", "若川", "听澜", "砚", "怀瑾", "述", "临", "予安", "知微", "叙", "迟", "溯", "言蹊", "牧", "行舟", "未", "澈", "衡"]
const FREE_ROLES := ["掮客", "中间人", "调查记者", "退休警长", "议员"]
const AGENT_NAMES := ["特工 甲", "特工 乙", "特工 丙"]


## 独立的弹射物理测试场景用的数值（和调查无关）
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

static func slot_of(rel: String, side: String) -> String:
	return RELS[rel]["s" + side]


static func edge_label(rel: String, attr: String) -> String:
	return RELS[rel].name if attr == "" else "%s · %s" % [RELS[rel].name, attr]
