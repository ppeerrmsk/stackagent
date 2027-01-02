extends SceneTree
## 产线台架：每条产线单独摆好设施和特工，照最顺的做法连着做，量每分钟出几张现金。不靠机器人的打法。
## 运行：godot --headless --path . -s tests/test_lines.gd -- [--mins=10] [--drag=1.2] [--journal=文件夹|off]
## 每条产线量两遍：手不花时间（配方的上限），和每拖一次卡花 --drag 秒（默认 1.2，一般玩家的手）。
## 只量产线自己：没有清查、没有来人、没有热点。先空跑一分钟再开始数，开头攒料的那一下不算。
## 以 `test_lines: OK` 结束；每条产线都得真的出了东西才算过。

const State = preload("res://core/table_state.gd")
const Defs = preload("res://data/defs.gd")
const Journal = preload("res://core/journal.gd")

const WARM := 60.0      # 先跑这么久不数
const STEP := 0.25

## 一条产线：mat 用哪种素材；make 在哪种设施做；sell 拿去哪卖（market 黑市、depot 货栈、otc 场外交易点：要做东西的那个人过去守着、"" 不卖，数件数）；
## port = 素材不靠人采，花现金在暗港买；hands 几名特工（1 = 一个人又采又做，2 = 一个采一个做）
const LINES := [
	{"name": "采料 → 车间做基础货 → 黑市", "mat": "parts", "make": "shop_tech", "sell": "market"},
	{"name": "采料 → 车间做基础货 → 货栈", "mat": "parts", "make": "shop_tech", "sell": "depot"},
	{"name": "采零件 → 机房 → 场外交易点", "mat": "parts", "make": "rig", "sell": "otc"},      # 虚拟货币只在这儿卖，价每件 1 到 8 张重掷，量出来的数会晃
	{"name": "采化学品 → 制毒间 → 黑市", "mat": "chem", "make": "cook", "sell": "market"},
	{"name": "采化学品 → 制毒间 → 货栈", "mat": "chem", "make": "cook", "sell": "depot"},
	{"name": "暗港买零件 → 机房 → 场外交易点", "mat": "parts", "make": "rig", "sell": "otc", "port": true},
	{"name": "采情报 → 印钞间（数假钞）", "mat": "info", "make": "press", "sell": ""},
]

var args := {}
var st
var drag := 0.0
var wait := 0.0       # 手还要忙几秒
var drags := 0
var fails := 0


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var mins := float(args.get("mins", "10"))
	var hand := float(args.get("drag", "1.2"))
	var cover: float = 2.0 * 60.0 / Defs.PAYDAY      # 一名 2 点的特工每分钟的掩护费
	print("每条产线连做 %.0f 分钟。一名 2 点的特工每分钟掩护费 %.2f 张。" % [mins, cover])
	print("产线 | 特工 | 手 | 每分钟出 | 每名特工每分钟 | 扣掉掩护费 | 做成几件 | 拖卡几次")
	for line in LINES:
		for hands in [1, 2]:
			if line.get("port", false) and hands == 2:
				continue      # 暗港不用人采：只量一个人
			for d in [0.0, hand]:
				var r := _run(line, hands, d, mins * 60.0)
				var per: float = r.cash / mins
				print("%s | %d | %s | %.2f%s | %.2f | %.2f | %d | %d" % [line.name, hands, "不花时间" if d == 0.0 else "每次 %.1f 秒" % d, per, " 张假钞" if line.sell == "" else "",
					per / hands, per / hands - cover, r.made, r.drags])
				if r.made == 0:
					fails += 1
					print("  没过：这条产线一件也没做出来。日志：", r.log)
	print("test_lines: ", "OK" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails > 0 else 0)


func _run(line: Dictionary, hands: int, drag_: float, secs: float) -> Dictionary:
	st = State.new(7)
	st.skip_intro()
	st._open_market()
	st.buzz_t = 99999.0      # 不来热点
	st.stage = Defs.S_SWEEP
	st.pay_left = 999999.0   # 不清查
	drag = drag_
	wait = 0.0
	drags = 0
	var to := Journal.bot_dir(args, "lines")
	var journal = Journal.new(st, to, "%s %d人 %.1f秒" % [line.make, hands, drag_]) if to != "" else null
	var people: Array = [st.my_people()[0]]
	while people.size() < hands:
		people.append(_hire())
	var src := -1 if line.get("port", false) else _place("src_" + str(line.mat))
	var port := _place("port") if line.get("port", false) else -1
	var maker := _place(str(line.make))
	var shop: int = _place(str(line.sell)) if ["depot", "otc"].has(line.sell) else st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0] if line.sell == "market" else -1
	if port != -1:      # 暗港要现金和一份种子素材
		st._give("cash", 12, Defs.DESK)
		st._give("goods", 3, Defs.DESK, str(line.mat))
	var need := 0      # 做一件要几份素材
	for row in Defs.recipes(str(line.make)):
		if row.needs.has(line.mat) and int(row.needs[line.mat]) > need and row.needs.size() == 2:
			need = int(row.needs[line.mat])
	var cash0 := 0
	var fake0 := 0
	var made0 := 0
	var t := 0.0
	while t < WARM + secs:
		if t >= WARM and t - STEP < WARM:
			cash0 = st.purse().size()
			fake0 = _fakes()
			made0 = int(st.tale.get(str(line.make), 0))
		if wait <= 0.0:
			_operate(line, people, src, port, maker, shop, need)
		wait = maxf(0.0, wait - STEP)
		st.tick(STEP)
		t += STEP
	var out := {"cash": float(_fakes() - fake0 if line.sell == "" else st.purse().size() - cash0), "made": int(st.tale.get(str(line.make), 0)) - made0, "drags": drags, "log": journal.where() if journal != null else ""}
	if journal != null:
		journal.note("产线", "%s，%d 名特工，手 %.1f 秒：%.0f 分钟出 %.0f，做成 %d 件" % [line.name, hands, drag_, secs / 60.0, out.cash, out.made], out.made == 0)
		journal.close("产线台架")
	return out


## 手空下来了：做最该做的一件事
func _operate(line: Dictionary, people: Array, src: int, port: int, maker: int, shop: int, need: int) -> void:
	# 场外交易点：要人守着。机房空下来、手里有币，做东西的那个人就过去卖；正在卖就别动他
	if line.sell == "otc":
		if st.job_at(st.cards[shop].stack) != "":
			if st.job_at(st.cards[maker].stack) == "" and people.size() > 1 and st.base(people[1]) != src:
				_onto(people[1], src)
			return
		var coins: Array = st.cards.keys().filter(func(c): return Defs.SWING.has(st.cards[c].sub) and st.cards[c].own and st.base(c) != shop)
		if not coins.is_empty() and st.job_at(st.cards[maker].stack) == "":
			_onto(coins[0], shop)
			if st.base(people[0]) != shop:
				_onto(people[0], shop)
			return
	# 做出来的东西：拿去卖
	elif shop != -1:
		for c in st.cards.keys():
			if st.cards.has(c) and st.cards[c].type == "item" and st.cards[c].own and st.cards[st.base(c)].type == "item" and st.fits([c], st.cards[shop].stack):
				_onto(c, shop)
				return
	var mats: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "goods" and st.cards[c].own and st.cards[c].mat == line.mat and st.cards[st.base(c)].type == "goods")
	var running: bool = st.job_at(st.cards[maker].stack) != ""
	var worker: int = people[0]      # 做东西的那一个
	# 暗港：素材不够两趟就买（留一份当种子）
	if port != -1 and mats.size() < need + 1 and not mats.is_empty() and st.stacks[st.cards[port].stack].cards.size() == 1 and st.purse().size() >= int(Defs.WORKS.port.needs.money):
		_onto(mats[0], port)
		for coin in st.purse().slice(0, int(Defs.WORKS.port.needs.money)):
			_onto(coin, port)
		return
	# 设施空着、料够：料放上去，人上去
	if not running and mats.size() >= need + (1 if port != -1 else 0):
		for i in need:
			_onto(mats[i], maker)
		if st.base(worker) != maker:
			_onto(worker, maker)
		return
	# 采料的人：没在采就去采。只有一个人时，设施空着他才去
	if src != -1:
		for p in people:
			if p == worker and (people.size() > 1 or running):
				continue
			if st.base(p) != src and not st.stacks[st.cards[src].stack].cards.any(func(c): return st.cards[c].type == "person"):
				_onto(p, src)
				return


func _fakes() -> int:
	return st.cards.values().filter(func(c): return c.sub == Defs.FAKE and c.own).size()


## 你的一处设施
func _place(does: String) -> int:
	var c: int = st._pay_card({"what": "place", "does": does, "sub": does})
	st.cards[c].own = true
	st._add_to_stack(c, st._new_stack(st._desk_spot()))
	return c


func _hire() -> int:
	var obj: int = State.Gen._obj(st.world, "person", "帮手 %d" % st.next_id, "掮客")
	st.world.objs[obj].icons = {"talk": 2}
	st.got[obj] = true
	var cid: int = st._new_card("person", st.world.objs[obj].name, obj)
	st.cards[cid].own = true
	st._add_to_stack(cid, st._new_stack(st._desk_spot()))
	return cid


## 只拿起这一张（压在它下面的先放到一边），放到 target 上。每拖一次，手忙 drag 秒
func _onto(cid: int, target: int) -> void:
	var s: Dictionary = st.stacks[st.cards[cid].stack]
	var i: int = s.cards.find(cid)
	if i + 1 < s.cards.size():
		st.intent(1, "take", s.cards[i + 1])
		st.intent(1, "move", st._desk_spot())
		st.intent(1, "drop", null)
		_dragged()
	st.intent(1, "take", cid)
	st.intent(1, "move", st.card_pos(target) + Vector2(4, 6))
	st.intent(1, "drop", null)
	_dragged()


func _dragged() -> void:
	drags += 1
	wait += drag
