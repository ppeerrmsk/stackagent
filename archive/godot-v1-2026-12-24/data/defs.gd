extends RefCounted
## 所有内容与可调数值集中在这里。规则说明见 docs/design/current-rules.md。

# ---- 桌面 ----
const TABLE_SIZE := Vector2(2400, 1600)
const CARD_W := 80.0
const CARD_H := 100.0
const STRIP := 24.0            # 牌摞里每张卡露出的标题条高度
const STACK_MAX := 12
const CAM_START := Vector2(1280, 520)
const CAM_ZOOM := 0.8           # 开局缩放：两侧面板之间正好放下开局的卡
const ENEMY_SPAWN := Vector2(1780, 540)
const EVENT_POS := Vector2(1500, 264)

const SELL_RECT := Rect2(900, 120, 170, 130)
const PACK_ZONES := {
	"pack_supply": Rect2(1110, 120, 170, 130),
	"pack_arms": Rect2(1320, 120, 170, 130),
	"pack_recruit": Rect2(1530, 120, 170, 130),
}

## 开场桌上只有这两张：[类型, 位置, 数量]。其余的卡都要在游戏里一步步拿到。
const START := [["agent", Vector2(900, 400), 1], ["stranger", Vector2(1080, 400), 1]]
## 引导里建议拉案情板的位置
const TUT_BOARD := Rect2(880, 700, 720, 260)

# ---- 节奏 ----
const MOON_SECONDS := 90.0
const COMBAT_INTERVAL := 1.5
const ENEMY_JUMP_SECONDS := 10.0
const WAGE := 1                 # 月末每名成员的薪水（现金）
const RAID_SECONDS := 8.0       # 没人拦着时，调查员/破坏者每隔这么久毁掉一张卡
## 欠薪时立刻上门的敌人，按欠薪人数依次轮流出现
const DEBT_ENEMIES := ["investigator", "saboteur"]
## 第 N 月结束时出现的敌人
const ENEMY_SCHEDULE := {3: "thrall", 5: "thrall", 7: "thrall", 9: "thrall", 11: "thrall"}
const VERIFY_SECONDS := 15.0

# ---- 十类卡牌 ----
const KIND_NAMES := {
	"resource": "资源", "equipment": "装备", "facility": "设施", "asset": "资产", "individual": "个体",
	"organization": "组织", "right": "权利", "intel": "情报", "practice": "实践", "event": "事态",
	"enemy": "敌对", "pack": "物资",
}
## 每一类卡是干什么的（界面右上角的说明面板用）
const KIND_HELP := {
	"resource": "会被消耗的东西：付款、当原料、交付给事态。",
	"equipment": "拖到人或设施上配置进去；拖卡底的小方块卸下。",
	"facility": "派一名成员叠上去就开工。",
	"asset": "有余额的东西，派人操作才能取用。",
	"individual": "唯一能干活、核验、战斗的卡。月末每人 1 现金薪水。",
	"organization": "不能派人进去干活，只能打交道：付钱合作、雇人。",
	"right": "配置到对应的卡上，才允许在那里做事。",
	"intel": "线索。放在案情板上当证据，或出示给事态；不会被消耗。",
	"practice": "方法。配置给人或设施之后，才会做某件事。",
	"event": "眼下要解决的事。条件满足后结算，给奖励并引出下一件事。",
	"enemy": "把成员叠上去就开打。敌人不能拖动。",
	"pack": "点一下飞出一张卡，拿完为止。",
}
const KIND_COLORS := {
	"resource": Color(0.80, 0.68, 0.28), "equipment": Color(0.74, 0.48, 0.32),
	"facility": Color(0.36, 0.62, 0.60), "asset": Color(0.30, 0.52, 0.36),
	"individual": Color(0.34, 0.52, 0.80), "organization": Color(0.42, 0.42, 0.58),
	"right": Color(0.70, 0.40, 0.62), "intel": Color(0.62, 0.58, 0.50),
	"practice": Color(0.50, 0.40, 0.72), "event": Color(0.22, 0.24, 0.30),
	"enemy": Color(0.72, 0.26, 0.26), "pack": Color(0.30, 0.30, 0.34),
}

## absorb: 能配置进这张卡的卡及数量上限（装备、实践、权利都走“吸取”）
## sell: 黑市卖价，没有就是不可卖
const CARDS := {
	# 资源
	"cash": {"name": "现金", "kind": "resource"},
	"reagent": {"name": "原料", "kind": "resource"},
	"serum": {"name": "血清", "kind": "resource", "sell": 2},
	# 装备
	"terminal": {"name": "加密终端", "kind": "equipment", "sell": 1},
	"sidearm": {"name": "配枪", "kind": "equipment", "sell": 1},
	"armor": {"name": "战术护具", "kind": "equipment", "sell": 1},
	"analyzer": {"name": "样本分析仪", "kind": "equipment"},
	# 设施
	"safehouse": {"name": "安全屋", "kind": "facility"},
	"plant": {"name": "血清工坊", "kind": "facility", "absorb": {"coop": 1, "stdprod": 1}},
	"lab": {"name": "分析实验室", "kind": "facility", "absorb": {"coop": 1, "analyzer": 1, "assay": 1}},
	# 资产（uses = 账户里的余额）
	"account": {"name": "离岸账户", "kind": "asset", "uses": 8, "absorb": {"auth": 1}},
	# 个体
	"agent": {"name": "特工", "kind": "individual", "hp": 6, "atk": 1,
		"absorb": {"sidearm": 1, "armor": 1, "terminal": 1, "finance": 1, "crossfire": 1}},
	"researcher": {"name": "研究员", "kind": "individual", "hp": 4, "atk": 0,
		"absorb": {"armor": 1, "terminal": 1, "finance": 1}},
	# npc: 不是本方成员，不能雇佣、不干活、不参战；本身是别人叠上来办事的对象
	"stranger": {"name": "神秘男人", "kind": "individual", "npc": true},
	"informant": {"name": "线人", "kind": "individual", "npc": true},
	# 组织
	"agency": {"name": "帷幕事务所", "kind": "organization"},
	"company": {"name": "白鹭生物", "kind": "organization"},
	"tower": {"name": "灰塔基金会", "kind": "organization"},
	# 权利
	"auth": {"name": "账户授权", "kind": "right"},
	"coop": {"name": "合作协议", "kind": "right"},
	# 情报
	"transfer": {"name": "转账记录", "kind": "intel"},
	"waybill": {"name": "货物交接单", "kind": "intel"},
	"sample": {"name": "异常样本", "kind": "intel"},
	"report": {"name": "检测报告", "kind": "intel"},
	# 实践
	"finance": {"name": "财务分析", "kind": "practice"},
	"assay": {"name": "样本检验", "kind": "practice"},
	"stdprod": {"name": "标准化生产", "kind": "practice"},
	"crossfire": {"name": "交叉火力", "kind": "practice"},
	# 事态
	"ev_routine": {"name": "盯梢委托", "kind": "event"},
	"ev_who": {"name": "他是谁", "kind": "event"},
	"ev_base": {"name": "他名下的设施", "kind": "event"},
	"ev_order": {"name": "血清订单", "kind": "event"},
	"ev_order2": {"name": "长期订单", "kind": "event"},
	"ev_sample": {"name": "样本鉴定", "kind": "event"},
	"ev_nest": {"name": "清剿巢穴", "kind": "event"},
	# 敌对
	"thrall": {"name": "眷属", "kind": "enemy", "hp": 4, "atk": 1, "reward": 2},
	# lair: 守在巢穴里不主动出击，等玩家准备好了去打
	"elder": {"name": "夜裔长老", "kind": "enemy", "hp": 30, "atk": 3, "lair": true},
	# raid: 没人拦着时会毁掉的卡牌类型（只碰能再弄到的资源，不碰唯一的关键卡）
	"investigator": {"name": "调查员", "kind": "enemy", "hp": 3, "atk": 1, "raid": ["cash"], "raid_verb": "查封"},
	"saboteur": {"name": "破坏者", "kind": "enemy", "hp": 3, "atk": 1, "raid": ["reagent", "serum"],
		"raid_verb": "砸毁"},
	# 物资箱
	"pack_supply": {"name": "物资箱", "kind": "pack"},
	"pack_arms": {"name": "军火箱", "kind": "pack"},
	"pack_recruit": {"name": "引荐信", "kind": "pack"},
}

# ---- 工作 ----
## 一摞里必须正好有 1 名本方成员 + 1 张 host，其余只能是 inputs 里的卡（数量不少于要求）。
## need: host 体内必须配置的卡；coop: 消耗的合作调用次数；once: 桌上已有这种卡就不再做；
## once_run: 整局只能做一次；first: 第一次完成时额外得到的卡。产出的人都是“未归属”。
const RECIPES := [
	{"id": "meet", "host": "stranger", "inputs": {}, "time": 5.0, "out": ["account", "auth", "ev_who"],
		"consume": {}, "once": "account"},
	{"id": "withdraw", "host": "account", "inputs": {}, "need": ["auth"], "time": 6.0, "out": ["cash"],
		"consume": {}, "first": ["transfer"]},
	{"id": "read", "host": "transfer", "inputs": {}, "time": 8.0, "out": ["company", "tower", "finance"],
		"consume": {}, "once": "company"},
	{"id": "refer", "host": "informant", "inputs": {}, "time": 8.0, "out": ["agent"], "consume": {},
		"once_run": true},
	{"id": "tip", "host": "informant", "inputs": {}, "time": 20.0, "out": ["reagent"], "consume": {}},
	{"id": "produce", "host": "plant", "inputs": {"reagent": 1}, "need": ["coop"], "coop": 1, "time": 12.0,
		"out": ["serum"], "consume": {"reagent": 1}},
	{"id": "assay", "host": "lab", "inputs": {"sample": 1}, "need": ["coop", "analyzer", "assay"], "coop": 1,
		"time": 20.0, "out": ["report"], "consume": {}, "once": "report"},
	{"id": "inspect", "host": "waybill", "inputs": {}, "time": 12.0, "out": ["plant"], "consume": {},
		"once": "plant"},
	{"id": "heal", "host": "safehouse", "inputs": {"serum": 1}, "time": 6.0, "out": [], "consume": {"serum": 1}},
	{"id": "contract", "host": "ev_routine", "inputs": {}, "time": 30.0, "out": ["cash"], "consume": {}},
]
const RECIPE_NAMES := {"meet": "接头", "withdraw": "提款", "read": "研读记录", "refer": "请他引荐人手",
	"tip": "要一份原料", "produce": "生产血清", "assay": "检验样本", "inspect": "追查交接单",
	"heal": "治疗", "contract": "盯梢"}

# ---- 关系（线索板）----
## 能提出假说的对象组合，以及背后的真相。evidence: 验证时同一块板上必须有的情报；
## practice: 验证者必须配置的方法。truth 只在主机上用来判定，不发给界面。
## 成立后的后果：turn [旧类型, 新类型] 那张卡换一个身份；known: 从此可以打交道的组织。
const RELATIONS := [
	{"a": "stranger", "b": "company", "rel": "任职", "truth": true, "evidence": "transfer", "practice": "",
		"why": "转账记录上经办人的签名就是他：白鹭生物的财务主管。", "turn": ["stranger", "informant"]},
	{"a": "stranger", "b": "tower", "rel": "任职", "truth": false, "evidence": "transfer", "practice": "",
		"why": "灰塔基金会那几笔转账的经办人不是他。"},
	{"a": "account", "b": "company", "rel": "往来", "truth": true, "evidence": "transfer", "practice": "finance",
		"why": "转账记录里的收款方就是白鹭生物。"},
	{"a": "account", "b": "tower", "rel": "往来", "truth": false, "evidence": "transfer", "practice": "finance",
		"why": "转账记录里没有任何一笔流向灰塔基金会。"},
	{"a": "company", "b": "plant", "rel": "运营", "truth": true, "evidence": "waybill", "practice": "",
		"why": "交接单上的发货方盖着白鹭生物的章。", "known": ["company"]},
	{"a": "tower", "b": "plant", "rel": "运营", "truth": false, "evidence": "waybill", "practice": "",
		"why": "交接单上没有灰塔基金会的签章。"},
	{"a": "company", "b": "lab", "rel": "运营", "truth": true, "evidence": "", "practice": "",
		"why": "合作协议里写明实验室由白鹭生物运营。"},
]

# ---- 事态 ----
## need: ["fact", a, b] 已证实的关系；["card", 类型, 数量] 交付并消耗；["ref", 类型] 出示后保留；
##       ["kill", 类型] 打败；["config", 宿主, 卡] 把某张卡配置到宿主上
const EVENTS := {
	"ev_who": {"text": "查出神秘男人是谁",
		"steps": ["照左边的引导一步步做", "最后在案情板上证实他和白鹭生物的关系"],
		"need": [["fact", "stranger", "company"]],
		"reward": ["waybill", "agency", "safehouse"], "next": ["ev_base"]},
	"ev_base": {"text": "找到线人名下的设施，拿到使用它的权限",
		"steps": ["派人追查「货物交接单」，找到设施", "在案情板上证实它归白鹭生物运营",
			"拖 2 张现金到白鹭生物上建立合作", "把「合作协议」拖到那处设施上"],
		"need": [["fact", "company", "plant"], ["config", "plant", "coop"]],
		"reward": ["cash", "cash", "cash", "sidearm", "sample"],
		"next": ["ev_routine", "ev_order", "ev_sample"]},
	"ev_order": {"text": "交付 2 份血清",
		"steps": ["弄到原料：拖 2 张现金到桌面上方的「物资箱」购买区，再点箱子；或派人叠到「线人」上要一份",
			"把原料和一名成员叠到血清工坊上生产（协议要配在工坊上）", "把 2 份血清拖到这张事态上"],
		"need": [["card", "serum", 2]],
		"reward": ["cash", "cash", "cash", "cash", "cash", "analyzer", "stdprod", "researcher"],
		"next": ["ev_order2"]},
	"ev_order2": {"text": "交付 2 份血清（可反复接）",
		"steps": ["继续生产并交付血清", "合作次数用完时，再拖 2 张现金到白鹭生物上续期"],
		"need": [["card", "serum", 2]],
		"reward": ["cash", "cash", "cash", "cash", "cash"], "next": ["ev_order2"]},
	"ev_sample": {"text": "出示异常样本的检测报告",
		"steps": ["把合作协议、样本分析仪、样本检验都拖到实验室上（协议只有一份，要从工坊卸下来挪过去；分析仪是血清订单的奖励）",
			"把「异常样本」和一名成员叠到实验室上检验", "把检测报告拖到这张事态上"],
		"need": [["ref", "report"]],
		"reward": ["crossfire", "armor", "sidearm"], "next": ["ev_nest"]},
	"ev_nest": {"text": "打败夜裔长老",
		"steps": ["用订单挣的钱买军火箱和引荐信，把新人拖到帷幕事务所上雇佣", "给每个人配上配枪和护具，至少一人配置「交叉火力」",
			"把人一个个叠到夜裔长老上开打", "伤员带一份血清叠到安全屋上治疗"],
		"need": [["kill", "elder"]], "enemy": "elder", "reward": [], "win": true},
}

# ---- 新手引导（序章）----
## 一步一步按顺序完成；全部做完才开始计月、开放黑市和购买区。
## done: 这一步算完成的条件（table_state._tut_met）；point: 桌面上的指引（table_state._tut_pts）；
## teach: 这一步学到的操作，之后留在左下的操作说明里。
const TUTORIAL := [
	{"id": "meet", "title": "接头",
		"story": "一个不肯报名字的男人约你见面。",
		"text": "把「特工」拖到「神秘男人」上。两张卡叠在一起，就是派他去办这件事，等进度条走完。",
		"done": ["exists", "account"], "point": ["drag", "agent", "stranger", "拖到他身上"],
		"teach": "拖卡 = 连同压在它下面的卡一起拿走；人叠到别的卡上 = 开工"},
	{"id": "auth", "title": "拿到授权",
		"story": "“账户归你，里面的钱随便用。条件只有一个：查出我是谁。”",
		"text": "没有授权取不了钱。把「账户授权」拖到「离岸账户」上，它会被配置进去，变成卡底的小方块。",
		"done": ["inside", "account", "auth"], "point": ["drag", "auth", "account", "拖到账户上"],
		"teach": "权利 / 实践 / 装备 拖到宿主上 = 配置；拖卡底小方块 = 卸下"},
	{"id": "withdraw", "title": "提款",
		"story": "先看看账户里有什么。",
		"text": "把特工叠到「离岸账户」上提款，每 6 秒取出 1 张现金。把人拖走就停。",
		"done": ["exists", "cash"], "point": ["drag", "agent", "account", "叠上去提款"],
		"teach": "开工条件不够时，缺什么会写在牌摞上方"},
	{"id": "read", "title": "研读记录",
		"story": "柜台随现金附了一份转账记录。",
		"text": "把特工叠到「转账记录」上研读，看看钱都流向了谁。",
		"done": ["exists", "company"], "point": ["drag", "agent", "transfer", "叠上去研读"],
		"teach": "鼠标停在卡上 = 右上角看它怎么用，有关的卡亮黄边"},
	{"id": "method", "title": "学会方法",
		"story": "收款方有两个名字：白鹭生物、灰塔基金会。",
		"text": "特工对着流水摸出了门道。把「财务分析」拖到特工上：核验资金往来的人必须会这个。",
		"done": ["inside", "member", "finance"], "point": ["drag", "finance", "agent", "配置给特工"]},
	{"id": "board", "title": "建案情板",
		"story": "要查清谁和谁有关系，先要一块案情板。",
		"text": "在空桌面上按住左键拖出一个框，再点框旁边的「建案情板」。",
		"done": ["boards"], "point": ["region"],
		"teach": "空桌面拖出一个框 = 框选，可一起拖走，或选「建案情板」"},
	{"id": "pin", "title": "摆上证据",
		"story": "",
		"text": "把「离岸账户」「白鹭生物」「转账记录」都拖进案情板。",
		"done": ["sameboard", ["account", "company", "transfer"]],
		"point": ["probe", "account", "company", ["transfer"]]},
	{"id": "link", "title": "提出假说",
		"story": "",
		"text": "案情板上的卡右上角有红图钉。从「离岸账户」的图钉按住拖到「白鹭生物」上：假说它们之间有资金往来。",
		"done": ["link", "account", "company"], "point": ["probe", "account", "company", ["transfer"]],
		"teach": "从图钉拖到另一张卡 = 假说；点线中间的结 = 剪断"},
	{"id": "verify", "title": "核验",
		"story": "假说只是一根线，要派人去核实。",
		"text": "把特工单独拖到线中间的结上，等 15 秒。结果有三种：成立、排除、证据不足。",
		"done": ["fact", "account", "company"], "point": ["probe", "account", "company", ["transfer"]],
		"teach": "人拖到线中间的结上 = 核验"},
	{"id": "who", "title": "他是谁",
		"story": "账户里的钱和白鹭生物有往来。那么，把账户交给你的这个人呢？",
		"text": "照刚才的做法查他：把「神秘男人」也拖上案情板，从他的图钉连到「白鹭生物」，再派特工核验。连错了也不要紧，核验会排除。",
		"done": ["fact", "stranger", "company"], "point": ["probe", "stranger", "company", ["transfer"]]},
	{"id": "refer", "title": "线人",
		"story": "“我在白鹭生物管账。有些事我不方便自己查。”他成了你的线人，替你注册了「帷幕事务所」作掩护，还留下一处安全屋。",
		"text": "把特工叠到「线人」上，请他引荐一个帮手。",
		"done": ["recruit"], "point": ["drag", "agent", "informant", "请他引荐"]},
	{"id": "hire", "title": "招人",
		"story": "",
		"text": "刚认识的人是“未归属”，还不听你调遣。把新来的特工拖到「帷幕事务所」上，才算入伙。",
		"done": ["members", 2], "point": ["hire"],
		"teach": "组织不能派人进去：未归属的人拖到自己的事务所上 = 雇佣"},
	{"id": "trace", "title": "追查交接单",
		"story": "“我名下挂着一处我从没去过的设施。交接单给你。”",
		"text": "把一名特工叠到「货物交接单」上追查。",
		"done": ["exists", "plant"], "point": ["drag", "agent", "waybill", "叠上去追查"]},
	{"id": "owner", "title": "设施归谁",
		"story": "工坊登记在线人名下，实际是谁在用？",
		"text": "把「血清工坊」「白鹭生物」「货物交接单」放上案情板，从工坊的图钉连到白鹭生物，再派人核验。这次不需要财务分析。",
		"done": ["fact", "company", "plant"], "point": ["probe", "plant", "company", ["waybill"]]},
	{"id": "coop", "title": "和组织打交道",
		"story": "摸清了底细，就可以谈条件。",
		"text": "拖 2 张现金到「白鹭生物」上，建立合作。现金不够就再派人去账户提款。",
		"done": ["coop"], "point": ["pay"],
		"teach": "现金拖到摸清底细的组织上 = 合作 / 续期"},
	{"id": "right", "title": "拿到权限",
		"story": "「合作协议」是一种权利：配置到哪处设施，你的人就能在哪里做事。",
		"text": "把「合作协议」拖到「血清工坊」上。协议只有一份，以后要在工坊和实验室之间挪。",
		"done": ["inside", "plant", "coop"], "point": ["drag", "coop", "plant", "配置到工坊上"]},
]
## 引导结束后才出现在操作说明里的几条
const HELP_AFTER := ["现金拖到桌面上方的购买区 = 买箱子；点一下箱子 = 飞出一张卡",
	"血清、多余的装备拖到黑市 = 卖掉", "拖球下方的把手向后拉、松开 = 弹球（只有物理效果）"]
const HELP_ALWAYS := "右键拖 = 平移　滚轮 = 缩放　空格 = 暂停　F1 = 调试"

## 跳过引导时直接摆出的场面：[类型, 位置, 体内配置]。事态和奖励之外的卡都在这里。
const SKIP_START := [
	["agent", Vector2(900, 400), ["finance"]], ["informant", Vector2(1080, 400), []],
	["account", Vector2(1176, 400), ["auth"]], ["agency", Vector2(1580, 400), []],
	["agent", Vector2(1580, 560), []], ["transfer", Vector2(1080, 560), []],
	["company", Vector2(1200, 560), []], ["tower", Vector2(1320, 560), []],
	["waybill", Vector2(1440, 560), []], ["safehouse", Vector2(900, 560), []],
	["plant", Vector2(1440, 720), ["coop"]], ["lab", Vector2(1320, 720), []], ["assay", Vector2(1200, 720), []],
]
const SKIP_FACTS := [["account", "company"], ["stranger", "company"], ["company", "plant"], ["company", "lab"]]

# ---- 组织合作 ----
const COOP := {"org": "company", "cost": 2, "uses": 4, "first": ["coop", "lab", "assay"]}

# ---- 案情板 ----
const BOARD_MIN := Vector2(200, 150)
const BOARD_MAX_COUNT := 3

# ---- 桌面上的弹球 ----
const BALL_START := [Vector2(1560, 900), Vector2(1660, 900)]
const BALL_STEP := 1.0 / 120.0

# ---- 物资箱 ----
const PACKS := {
	"pack_supply": {"cost": 2, "fixed": ["reagent", "reagent"], "rolls": 1,
		"table": [["reagent", 50], ["cash", 30], ["serum", 20]]},
	"pack_arms": {"cost": 4, "fixed": ["sidearm"], "rolls": 1, "table": [["armor", 40], ["sidearm", 40], ["terminal", 20]]},
	# 引荐来的人只是“认识了”，要拖到帷幕事务所上才算入伙
	"pack_recruit": {"cost": 8, "fixed": ["agent"], "rolls": 0, "table": []},
}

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


static func color(type: String) -> Color:
	return KIND_COLORS[CARDS[type].kind]


static func is_enemy(type: String) -> bool:
	return CARDS[type].kind == "enemy"


static func is_pack(type: String) -> bool:
	return CARDS[type].kind == "pack"


## 两种卡之间能不能提出假说；返回 RELATIONS 的下标，没有则 -1
static func relation(ta: String, tb: String) -> int:
	for i in RELATIONS.size():
		var r: Dictionary = RELATIONS[i]
		if (r.a == ta and r.b == tb) or (r.a == tb and r.b == ta):
			return i
	return -1


## 整局只会得到一次、之后再也弄不到的卡
static func unique(type: String) -> bool:
	return not info(type).renew


static func linkable(type: String) -> bool:
	for r in RELATIONS:
		if r.a == type or r.b == type:
			return true
	return false
# ---------------------------------------------------------------- 卡牌说明
# 下面的文字全部从上面的数据推出来，改了数据说明会跟着变。

static func _nm(type: String) -> String:
	return "「%s」" % CARDS[type].name


static func _nms(types: Array) -> String:
	var seen := {}
	var parts: Array = []
	for t in types:
		seen[t] = seen.get(t, 0) + 1
	for t in seen:
		parts.append(_nm(t) + (" ×%d" % seen[t] if seen[t] > 1 else ""))
	return "、".join(parts)


## 一张卡“怎么用、从哪来”的说明，以及和它有关系的其他卡。
## 返回 {use: [怎么用], src: [从哪来], rel: {类型: true}, renew: 能不能反复弄到}
static func info(type: String) -> Dictionary:
	var def: Dictionary = CARDS[type]
	var use: Array = []
	var src: Array = []
	var rel := {}
	var st := {"renew": false}
	var mark := func(types: Array) -> void:
		for t in types:
			if t != type:
				rel[t] = true

	# 配置（吸取）
	if def.has("absorb"):
		use.append("能配置进来：" + _nms(def.absorb.keys()))
		mark.call(def.absorb.keys())
	var hosts: Array = []
	for t in CARDS:
		if CARDS[t].get("absorb", {}).has(type):
			hosts.append(t)
	if not hosts.is_empty():
		use.append("拖到 %s 上 = 配置进去" % _nms(hosts))
		mark.call(hosts)

	# 工作
	for r in RECIPES:
		var rn: String = RECIPE_NAMES[r.id]
		var others: Array = [r.host] + r.inputs.keys() + r.get("need", []) + r.out
		if r.host == type:
			var s: String = "派一名成员叠上来 = %s（%d 秒）" % [rn, int(r.time)]
			if not r.inputs.is_empty():
				s += "，同一摞里要有 " + _nms(r.inputs.keys())
			if not r.get("need", []).is_empty():
				s += "；先要配置 " + _nms(r.need)
			if r.get("coop", 0) > 0:
				s += "；每次用掉 1 次合作调用"
			if not r.out.is_empty():
				s += " → 得到 " + _nms(r.out)
			if r.has("first"):
				s += "；第一次还会附带 " + _nms(r.first)
			if r.has("once") or r.get("once_run", false):
				s += "（只能做一次）"
			use.append(s)
			mark.call(others)
		if r.inputs.has(type):
			use.append("和一名成员一起叠到 %s 上 = %s%s" % [_nm(r.host), rn, "（会消耗）" if r.consume.has(type) else "（不消耗）"])
			mark.call(others)
		if r.get("need", []).has(type):
			use.append("配置进 %s 之后才能%s" % [_nm(r.host), rn])
			mark.call(others)
		if r.out.has(type):
			src.append("派人在 %s 上%s" % [_nm(r.host), rn])
			mark.call(others)
			if not (r.has("once") or r.get("once_run", false)):
				st.renew = true
		if r.get("first", []).has(type):
			src.append("第一次在 %s 上%s时附带" % [_nm(r.host), rn])
			mark.call(others)
	if def.get("npc", false):
		use.append("不是你的人：不能雇佣，不替你干活，也不会被敌人缠上")
	elif def.kind == "individual":
		use.append("叠到工作卡上 = 干活；拖到连线的结上 = 核验；叠到敌人上 = 战斗")
		use.append("刚认识的人是“未归属”，拖到 %s 上 = 雇佣" % _nm("agency"))
		mark.call(["agency"])
	if type == "agency":
		use.append("把未归属的人拖上来 = 雇佣，之后每月要付薪水")

	# 线索板
	var partners: Array = []
	for r in RELATIONS:
		var pair: String = "%s—%s" % [CARDS[r.a].name, CARDS[r.b].name]
		if r.a == type:
			partners.append(r.b)
		elif r.b == type:
			partners.append(r.a)
		if r.evidence == type:
			use.append("核验“%s”的证据：和它们放在同一块案情板上" % pair)
			mark.call([r.a, r.b])
		if r.practice == type:
			use.append("核验“%s”的人必须配置它" % pair)
			mark.call([r.a, r.b])
		if r.has("turn") and r.turn[1] == type:
			src.append("证实 %s 与 %s 的关系后，他亮明身份" % [_nm(r.turn[0]), _nm(r.b if r.a == r.turn[0] else r.a)])
			mark.call([r.a, r.b])
		if r.get("known", []).has(type):
			use.append("证实“%s”之后，才摸清它的底细、可以谈合作" % pair)
	if not partners.is_empty():
		use.append("放上案情板后，从右上角图钉拖到 %s = 提出假说" % _nms(partners))
		mark.call(partners)

	# 事态
	for e in EVENTS:
		var ev: Dictionary = EVENTS[e]
		for n in ev.need:
			if n[0] == "card" and n[1] == type:
				use.append("拖到 %s 上 = 交付（要 %d 张，会消耗）" % [_nm(e), n[2]])
				mark.call([e])
			elif n[0] == "ref" and n[1] == type:
				use.append("拖到 %s 上 = 出示（不消耗）" % _nm(e))
				mark.call([e])
			elif n[0] == "kill" and n[1] == type:
				use.append("打败它就完成 %s" % _nm(e))
				mark.call([e])
			elif n[0] == "config" and (n[1] == type or n[2] == type):
				use.append("%s 要求把 %s 配置到 %s 上" % [_nm(e), _nm(n[2]), _nm(n[1])])
				mark.call([e, n[1], n[2]])
			elif n[0] == "fact" and (n[1] == type or n[2] == type):
				use.append("%s 要求证实 %s 和 %s 的关系" % [_nm(e), _nm(n[1]), _nm(n[2])])
				mark.call([e, n[1], n[2]])
			if e == type:
				mark.call(n.slice(1).filter(func(x): return x is String))
		if ev.reward.has(type):
			src.append("完成 %s 的奖励" % _nm(e))
			mark.call([e])
			if ev.get("next", []).has(e):
				st.renew = true
		if e == type:
			use.append("要求：" + ev.text)
			if not ev.reward.is_empty():
				use.append("奖励：" + _nms(ev.reward))
			if ev.has("enemy"):
				mark.call([ev.enemy])

	# 合作
	if type == COOP.org:
		use.append("摸清底细后，拖 %d 张现金上来 = 合作 / 续期，每次 +%d 次调用" % [COOP.cost, COOP.uses])
		use.append("第一次合作会给：" + _nms(COOP.first))
		mark.call(COOP.first + ["cash"])
	if COOP.first.has(type):
		src.append("第一次与 %s 合作" % _nm(COOP.org))
		mark.call([COOP.org])
	if type == "coop":
		use.append("调用次数用完后，拖现金到 %s 上续期" % _nm(COOP.org))
	if type == "cash":
		use.append("拖 %d 张到 %s 上 = 合作 / 续期" % [COOP.cost, _nm(COOP.org)])
		use.append("拖到桌面上方的购买区 = 买物资箱 / 军火箱 / 引荐信")
		use.append("月末自动付薪水，每名成员 %d 张；付不出会有人上门" % WAGE)
		src.append("把 %s 拖到黑市卖掉" % _nms(CARDS.keys().filter(func(t): return CARDS[t].has("sell"))))
		st.renew = true
		mark.call([COOP.org])

	# 物资
	for p in PACKS:
		var loot: Array = PACKS[p].fixed.duplicate()
		for e in PACKS[p].table:
			loot.append(e[0])
		if p == type:
			use.append("点一下飞出一张，共 %d 张。里面可能有：%s" % [PACKS[p].fixed.size() + PACKS[p].rolls,
				"、".join(_uniq_names(loot))])
			src.append("拖 %d 张现金到“%s”购买区" % [PACKS[p].cost, CARDS[p].name])
			mark.call(loot)
		elif loot.has(type):
			src.append("%s（%d 现金）" % [_nm(p), PACKS[p].cost])
			st.renew = true
	if def.has("sell"):
		use.append("拖到黑市 = 卖 %d 现金" % def.sell)

	# 开局、后续事态、定期出现
	for e in START:
		if e[0] == type:
			src.append("开场就在桌上")
	if PACKS.has(type):
		st.renew = true
	for e in EVENTS:
		if EVENTS[e].get("next", []).has(type):
			if e != type:
				src.append("完成 %s 后出现" % _nm(e))
				mark.call([e])
			else:
				st.renew = true
		if EVENTS[e].get("enemy", "") == type:
			src.append("%s 出现时一起出现" % _nm(e))
			mark.call([e])
	var months: Array = []
	for m in ENEMY_SCHEDULE:
		if ENEMY_SCHEDULE[m] == type:
			months.append(str(m))
	if not months.is_empty():
		src.append("第 %s 月结束时出现" % "、".join(months))
		st.renew = true

	# 敌人
	if def.kind == "enemy":
		if def.has("raid"):
			use.append("没人拦着时，每 %d 秒%s一张 %s" % [int(RAID_SECONDS), def.raid_verb, _nms(def.raid)])
			src.append("月末付不出薪水时上门")
			st.renew = true
			mark.call(def.raid)
		if def.get("lair", false):
			use.append("守在巢穴里不主动出击，准备好了再去打")
		if def.get("reward", 0) > 0:
			use.append("打败后掉 %d 现金" % def.reward)
	return {"use": use, "src": src, "rel": rel, "renew": st.renew}


static func _uniq_names(types: Array) -> Array:
	var out: Array = []
	for t in types:
		if not out.has(CARDS[t].name):
			out.append(CARDS[t].name)
	return out
