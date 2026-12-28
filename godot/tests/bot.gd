extends RefCounted
## 机器人：只发意图，只看桌面上看得见的东西（价、问号、查明的线）。通关测试、--demo 和截图用。
##
## 几种打法用来回答 docs/design/two-verbs.md 第 9 节的问题：
##   plain    查清一些再拿，不碰红边，除非来人了没有别的办法
##   hasty    点数一够就拿，不先查
##   thorough 查到没有「?」才拿
##   force    能动武就动武，来了人就地拿下
##   hermit   不靠“有线相连”（只用图标对得上的人），看这条规则有没有分量

const Defs = preload("res://data/defs.gd")
const STYLES := ["plain", "hasty", "thorough", "force", "hermit"]

var st
var style := "plain"
var me := 1
var moves := 0


func _init(state, style_ := "plain", peer := 1) -> void:
	st = state
	style = style_
	me = peer


# ---------------------------------------------------------------- 手

func _say(kind: String, arg: Variant = null) -> void:
	moves += 1
	st.intent(me, kind, arg)


## 只拿起这一张：先把压在它下面的几张放到一边
func _lift(cid: int) -> void:
	var s: Dictionary = st.stacks[st.cards[cid].stack]
	var i: int = s.cards.find(cid)
	if i + 1 < s.cards.size():
		_say("take", s.cards[i + 1])
		_say("move", st._desk_spot())
		_say("drop")
	_say("take", cid)


func _onto(cid: int, target: int) -> bool:
	_lift(cid)
	_say("move", st.card_pos(target) + Vector2(4, 6))
	_say("drop")
	return st.cards.has(cid) and st.cards.has(target) and st.cards[cid].stack == st.cards[target].stack


# ---------------------------------------------------------------- 眼

func idle() -> Array:
	return st.my_people().filter(func(c): return st.can_go(c))


## 一次清查要付的掩护费：每名特工几点就几张
func payroll() -> int:
	return st.my_people().reduce(func(n, p): return n + st.points(p), 0)


func things() -> Array:
	return st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.mine(c) and st.mine(st.base(c)) and not st.cards[c].has("method"))


## 手里闲着的、对 target 用得上的方法卡（要 g 里有人带得动）。来人用“没了”的那种，别人用“扣着”的那种；没有就是 -1
func _method(target: int, g: Array) -> int:
	var best := -1
	for c in st.cards:
		if not st.cards[c].has("method") or not st.mine(c) or st.stacks[st.cards[c].stack].cards.size() != 1:
			continue
		var d: Dictionary = Defs.METHODS[st.cards[c].method]
		if d.own or not d.on.has(st.cards[target].type) or (st.cards[target].has("foe") and d.result != "gone"):
			continue
		if best == -1 or (d.result == "gone") == (st.hunts.has(target) or st.cards[target].has("foe")):
			best = c
	return best


## 你的组织：自己带点数，叠上去一起用，用完回来
func orgs() -> Array:
	return st.cards.keys().filter(func(c): return st.cards[c].type == "org" and st.mine(c) and st.stacks[st.cards[c].stack].cards.size() == 1)


func visible_targets() -> Array:
	return st.cards.keys().filter(func(c): return st.takeable(c) and not st.cards[c].has("offer") and not st._hidden(c) and st.stacks[st.cards[c].stack].cards.slice(1).all(func(k): return st.cards[k].has("hostage")))


## 手上的现金里，留出发薪的，还能花几张
func spare() -> int:
	var keep: int = payroll() if st.pay_left >= 0.0 else 0
	if st.purse().size() < keep and st.paydays >= 2:      # 反正盖不住所有人：不攒了，钱拿去办事（攒着只会每次清查被吃掉）
		return st.purse().size()
	return maxi(0, st.purse().size() - keep)


## 拿下 target 最省的一摞。cash = 最多花几张现金；没有办法就是 []
func crew_for(target: int, cash: int, red: bool) -> Array:
	var need: int = st.price(target)
	var best: Array = []
	var best_cost := 999.0
	var hands := idle()
	var groups: Array = []
	for a in hands.size():
		groups.append([hands[a]])
		for b in range(a + 1, hands.size()):
			groups.append([hands[a], hands[b]])
	if hands.size() > 2:      # 两个人不够，就能出力的全上（有带路的话谁都能出力）
		var all: Array = hands if style != "hermit" else hands.filter(func(p): return not st.tied(p, target))
		var rows: Array = st.tally(target, all)
		groups.append(all.filter(func(p): return rows.any(func(r): return r[0] == p and r[1] + r[2] > 0)))
	var stuff := things() + orgs()
	for g in groups:
		if g.is_empty():
			continue
		if style == "hermit" and g.any(func(p): return st.tied(p, target)):
			continue
		var arms: Array = stuff.filter(func(i): return st.cards[i].type == "item" and int(st.carries(i).get("force", 0)) > 0)
		var packs: Array = [[]] + stuff.map(func(i): return [i]) + ([stuff] if stuff.size() > 1 else [])
		if style == "force" and red and not arms.is_empty():      # 爱动武的：只带武器去（不带组织），干净的凑不够，就走武力
			packs.append(arms)
			if arms.size() > 2:
				packs.append(arms.slice(0, 2))
		for extra in packs:
			var crew: Array = g + extra
			var m := _method(target, g) if red and st.cards[target].type == "person" else -1
			var rows: Array = st.tally(target, crew + ([m] if m != -1 else []))
			if rows.any(func(r): return st.cards[r[0]].type != "person" and r[1] + r[2] == 0 and r[0] != m):
				continue
			var clean := 0
			var hot := 0
			for r in rows:
				clean += r[1]
				hot += r[2]
			var more := 0
			if clean < need and Defs.CASH_ON.has(st.cards[target].type):
				more = mini(cash, need - clean)
			if style == "force" and red and hot >= need and clean < need:      # 爱动武的：武力够就不掏钱
				more = 0
			var dirty: bool = clean + more < need      # 只认同一种：干净的不够，就整个改走武力（现金两边都能补）
			if dirty:
				more = maxi(0, need - hot)
				if not red or more > (cash if Defs.CASH_ON.has(st.cards[target].type) else 0) or (st.cards[target].type == "person" and m == -1):
					continue
			var cost: float = more * 1.0 + extra.reduce(func(n, i): return n + (1.5 if st.cards[i].type == "item" else 0.2), 0.0) + g.size() * 0.3 + (4.0 if dirty and style != "force" else 0.0) - (6.0 if dirty and style == "force" else 0.0)
			if cost < best_cost:
				best_cost = cost
				best = crew + st.purse().slice(0, more) + ([m] if dirty and m != -1 else [])
	return best


func take_down(target: int, crew: Array) -> void:
	crew.sort_custom(func(a, b): return _rank(a, target) < _rank(b, target))
	for c in crew:
		if not st.cards.has(target) or st.cards[target].own or not st.cards.has(c):
			return
		_onto(c, target)


## 叠的先后：和它相连的人先上，别人才算得上数
func _rank(c: int, target: int) -> int:
	if st.cards[c].type == "person":
		return 0 if st.tied(c, target) else 1
	return 2


# ---------------------------------------------------------------- 走一步。返回做了什么（"" = 没事可做）

func step() -> String:
	if st.result != "":
		return ""
	if not st.picks.is_empty():
		return _pick()
	if not st.job.is_empty():
		var ans: Array = st.answers().keys().filter(func(c): return not st._hidden(c) and st.stacks[st.cards[c].stack].cards.size() == 1)
		if not ans.is_empty() and (not st.job.bring or st.my_people().size() > 2):
			_onto(ans[0], st.job.card)
			return "answer"
	for p in st.my_people():      # 叠在别人的卡上却什么也没在进行（查完了、点数不够）：叫回来
		var b: int = st.base(p)
		if b != p and not st.cards[b].own and st.cards[b].type != "job" and st.stacks[st.cards[b].stack].progress == 0.0 and st.stacks[st.cards[b].stack].holder == 0:
			return _recall(p)
	var did := _cover()
	if did != "":
		return did
	did = _take()
	if did != "":
		return did
	did = _train()
	if did != "":
		return did
	did = _shop()
	if did != "":
		return did
	did = _work()
	if did != "":
		return did
	return _probe()


## 掩护：暴露的人去安全屋躲；没人管的组织拉一根线；被追踪的现金拿去洗
func _cover() -> String:
	var dens: Array = st.cards.keys().filter(func(c): return st.mine(c) and Defs.TRAINS.has(st.cards[c].does) \
		and not st.stacks[st.cards[c].stack].cards.slice(1).any(func(k): return st.cards[k].type == "person"))
	for p in st.my_people():      # 暴露了：手上在查的先放下，去安全屋躲
		if not st.cards[p].has("hot") or st.cards[p].has("train") or dens.is_empty() or (st.mine(st.base(p)) and st.cards[st.base(p)].type == "place"):
			continue
		for lid in st.links.keys():
			if st.links[lid].a == p:
				_say("unlink", lid)
		if st.base(p) != p:
			_recall(p)
		if _onto(p, dens[0]):
			return "hide"
	for oc in st.cards.keys():
		if st.mine(oc) and st.cards[oc].type == "org" and st.cards[oc].obj != st.hub and st.cards[oc].obj != st.world.faction and not st.manage.values().has(oc):
			var free: Array = st.my_people().filter(func(p): return not st.manage.has(p) and not st.cards[p].has("train"))
			if not free.is_empty():
				_say("link", [free[0], oc])
				return "manage"
	if st.stage >= 5:      # 隔断：摆在桌上的人手优先，没有就用一处不是安全屋的地点（地点多于两处才舍得）
		var spare_hands: Array = st.my_staff().filter(func(c): return not st._hidden(c) and not st.cards[c].has("able") and not st.buffer.values().has(c))
		var spots: Array = st.cards.keys().filter(func(c): return st.mine(c) and st.cards[c].type == "place" and not Defs.TRAINS.has(st.cards[c].does) and not st._hidden(c))
		for p in st.my_people():
			if st.buffer.has(p) or st.cards[p].has("train"):
				continue
			if not spare_hands.is_empty():
				_say("link", [p, spare_hands[0]])
				return "buffer"
			if spots.size() > 2:
				_say("link", [p, spots[0]])
				return "buffer"
	# 脱手：有人在查的地点，卖掉（要手里有这种方法，安全屋和钉住的不卖）
	var offs: Array = st.cards.keys().filter(func(c): return st.mine(c) and st.cards[c].get("method", "") == "offload" and st.stacks[st.cards[c].stack].cards.size() == 1)
	if not offs.is_empty():
		var chased: Array = st.hunts.values().map(func(h): return h.tied).filter(func(c): return st.cards.has(c) and st.cards[c].type == "place" and st.mine(c) \
			and not Defs.TRAINS.has(st.cards[c].does) and not st.cards[c].has("pin") and st.stacks[st.cards[c].stack].cards.size() == 1)
		var free: Array = idle().filter(func(p): return st.base(p) == p and st.stacks[st.cards[p].stack].cards.size() == 1)
		if not chased.is_empty() and not free.is_empty():
			_onto(free[0], chased[0])
			_onto(offs[0], chased[0])
			return "offload"
	# 清洗：掩护费差得远、人又多，就舍掉最贵的那个（要手里有这种方法）
	var purges: Array = st.cards.keys().filter(func(c): return st.mine(c) and st.cards[c].get("method", "") == "purge" and st.stacks[st.cards[c].stack].cards.size() == 1)
	if not purges.is_empty() and st.pay_left >= 0.0 and st.pay_left < 40.0 and st.my_people().size() >= 4 and st.purse().size() * 2 < payroll():
		var loose: Array = idle().filter(func(p): return st.base(p) == p and st.stacks[st.cards[p].stack].cards.size() == 1)
		loose.sort_custom(func(x, y): return st.points(x) > st.points(y))
		if loose.size() >= 2:
			_onto(loose[-1], loose[0])
			_onto(purges[0], loose[0])
			return "purge"
	var dirty: Array = st.cards.keys().filter(func(c): return st.cards[c].has("marked") and st.mine(st.base(c)) and st.cards[st.base(c)].type == "cash")
	if not dirty.is_empty():
		var manned: Array = st.cards.keys().filter(func(c): return st.mine(c) and Defs.TRAINS.has(st.cards[c].does) \
			and st.stacks[st.cards[c].stack].cards.slice(1).any(func(k): return st.cards[k].type == "person" and not st.cards[k].has("train")) \
			and not st.stacks[st.cards[c].stack].cards.slice(1).any(func(k): return st.cards[k].has("train")))
		var hands: Array = idle().filter(func(p): return st.base(p) == p)
		if manned.is_empty() and not dens.is_empty() and hands.size() >= 2 and dirty.size() >= 2:
			_onto(hands[-1], dens[0])
			manned = [dens[0]]
		if not manned.is_empty():
			for d in dirty:
				if st.cards.has(d) and st.stacks[st.cards[manned[0]].stack].cards.size() < Defs.STACK_MAX:
					_onto(d, manned[0])
			return "wash"
	return ""


## 劝过来的人要受训：新人、一名带教的特工、学费，一起叠到自己的一处地点上
func _train() -> String:
	for c in st.cards.keys():      # 绑来的普通人：留着，位置才算拿掉（每一家都要拿下）；只有一张现金都没有了才拿去换赎金
		if st.cards.has(c) and st.cards[c].has("captive") and not st.cards[c].has("train") and st.mine(c) and st.purse().is_empty() \
				and st.stacks[st.cards[c].stack].cards.size() == 1 and st.purse().size() < payroll() * 2:
			var market: Array = st.cards.keys().filter(func(m): return st.cards[m].does == "market")
			if not market.is_empty():
				_onto(c, market[0])
				return "ransom"
	for c in st.cards.keys():      # 有底子的职员：再说服一次（特工叠上去，不够用现金补）
		if not st.cards.has(c) or st.recruit_price(c) == 0 or not st.mine(c) or st._hidden(c):
			continue
		var need: int = st.recruit_price(c)
		var on: Array = st.stacks[st.cards[c].stack].cards
		if on[0] != c:
			continue
		if st.power(c, on.slice(1))[0] >= need:
			return ""      # 在谈了，等着
		var loose: Array = st.purse().filter(func(m): return st.base(m) != c)
		if not on.slice(1).any(func(x): return st.cards[x].type == "person"):
			var talkers: Array = idle().filter(func(p): return st.power(c, [p])[0] > 0)
			if talkers.is_empty() or loose.size() < need + payroll() * 2:
				continue
			talkers.sort_custom(func(x, y): return st.power(c, [x])[0] > st.power(c, [y])[0])
			if _onto(talkers[0], c):
				return "recruit"
			continue
		if not loose.is_empty() and _onto(loose[-1], c):
			return "recruit"
	for n in st.cards.keys().filter(func(c): return st.cards[c].has("train") and st.mine(c)):
		if st.training(st.cards[n].stack) != -1:
			continue
		var cost: int = st.points(n)
		var at: int = st.base(n)
		if st.cards[at].does != "house":      # 还没送去：找一处自己的地点，把上面的人先叫回来
			var places: Array = st.cards.keys().filter(func(c): return st.cards[c].does == "house" \
				and not st.stacks[st.cards[c].stack].cards.any(func(x): return st.cards[x].has("train")))
			if places.is_empty() or st.purse().size() < cost + payroll() or idle().is_empty():
				continue
			var hand: Array = st.stacks[st.cards[places[0]].stack].cards.filter(func(c): return st.cards[c].type == "person")
			if not hand.is_empty():
				return _recall(hand[0])
			if _onto(n, places[0]):
				return "train"
			continue
		var s: Array = st.stacks[st.cards[at].stack].cards
		if not s.any(func(c): return st.cards[c].type == "person" and c != n):
			if not idle().is_empty() and _onto(idle()[0], at):
				return "train"
			continue
		var tone: Array = things().filter(func(i): return st.cards[i].has("mood") and st.cards[st.base(i)].type == "item" and st.cards[i].icon != st.best_icon(n))
		if not st.cards[n].has("second") and not s.any(func(c): return st.cards[c].has("mood")) and not tone.is_empty():      # 手里有氛围或名声：放上去，定他的副属性
			tone.sort_custom(func(x, y): return int(st.cards[x].has("left")) > int(st.cards[y].has("left")))
			if _onto(tone[0], at):
				return "train"
		var loose: Array = st.purse().filter(func(c): return st.base(c) != at)
		if s.filter(func(c): return st.cards[c].type == "cash").size() < cost and not loose.is_empty():
			if _onto(loose[-1], at):
				return "train"
	return ""


## 黑市：手里有收购单要的东西就交单；别的违禁品卖掉；余钱够就买货
func _shop() -> String:
	if st.pay_left < 0.0:
		return ""
	var orders: Array = st.cards.keys().filter(func(c): return st.cards[c].has("asks") and st.stacks[st.cards[c].stack].cards.size() == 1)
	var asked: Array = orders.map(func(c): return st.cards[c].asks)
	var loose: Array = things().filter(func(c): return Defs.WORTH.has(st.cards[c].sub) and st.cards[st.base(c)].type != "place" and st.cards[st.base(c)].type != "person")
	for o in orders:
		for c in loose:
			if st.cards[c].sub == st.cards[o].asks and _onto(c, o):
				return "order"
	var market: Array = st.cards.keys().filter(func(m): return st.cards[m].does == "market")
	for c in loose:      # 没有单子收的违禁品：卖给黑市
		if not asked.has(st.cards[c].sub) and not market.is_empty() and _onto(c, market[0]):
			return "fence"
	var free := idle()
	if free.size() < 2:      # 留一个人干正事
		return ""
	var coins: Array = st.purse().filter(func(c): return st.cards[st.base(c)].type == "cash")
	var budget: int = coins.size() - payroll() - 2      # 留够下一次清查的掩护费
	var mine_does: Array = st.cards.values().filter(func(c): return c.own and c.type == "place").map(func(c): return c.does)
	var arms: int = things().filter(func(i): return int(st.carries(i).get("force", 0)) > 0).size()
	for g in st.cards.keys():
		if not st.cards.has(g) or not st.cards[g].has("offer") or st.stacks[st.cards[g].stack].cards.size() > 1:
			continue
		var c: Dictionary = st.cards[g]
		var price: int = st.price(g)
		if price > budget:
			continue
		var fame := -1
		if c.has("fame"):      # 要名声的货：手里得有那一种
			var have: Array = things().filter(func(i): return st.cards[i].get("fame", "") == c.fame and st.cards[st.base(i)].type == "item")
			if have.is_empty():
				continue
			fame = have[0]
		var want := false
		if c.type == "item" and asked.has(c.sub):      # 有单子收它：买来交单
			want = true
		elif c.type == "item" and c.has("method"):
			want = style == "force" or budget >= price + 6
		elif c.type == "item" and int(st.carries(g).get("force", 0)) > 0:
			want = arms < (2 if style == "force" else 1)
		elif c.type == "person":
			want = st.my_people().size() < 5
		elif c.type == "place":
			want = not mine_does.has(c.does)
		if not want:
			continue
		if not _onto(free[-1], g):
			continue
		if fame != -1:
			_onto(fame, g)
		for coin in coins.slice(0, price):
			_onto(coin, g)
		return "buy"
	return ""


func _pick() -> String:
	var want := ["cash", "talk", "tech", "plot", "goods", "force"]
	if style == "force":
		want = ["force", "cash", "talk", "tech", "plot", "goods"]
	var best := -1
	var rank := 99
	for sid in st.picks:
		var c: Dictionary = st.cards[st.stacks[sid].cards[0]]
		var r: int = want.find(c.icon if c.icon != "" else c.type)
		if r == -1 or c.has("marked") or c.type == "person":      # 新花样机器人不认：排最后
			r = 50
		if r < rank:
			rank = r
			best = st.stacks[sid].cards[0]
	_say("take", best)
	_say("move", st._desk_spot())
	_say("drop")
	return "pick"


func _take() -> String:
	var all := visible_targets()
	var last: int = st.world.orgs[-1]
	all.sort_custom(func(a, b): return _worth(a, last) > _worth(b, last))
	for t in all:
		var hunter: bool = st.hunts.has(t) or st.cards[t].has("foe")      # 敌对的人和来人一样对付：动武
		var open: int = st.open_slots(t).filter(func(s): return st.slot_state(st.cards[t].obj, s) == "q").size()
		if st.watched(t) and not st.my_people().any(func(p): return st.tied(p, t)):      # 警戒的卡：不为了翻它的问号去暴露，直接拿
			open = 0
		if not hunter and st.pay_left >= 0.0 and st.cards[t].type == "person" and st.purse().size() < payroll():
			continue      # 养不起
		if not hunter and ((style == "thorough" and open > 0) or (style in ["plain", "hermit"] and open > 1)):
			continue
		var red: bool = (style == "force" and not (hunter and st.tale.get("ropes", 0) > 6)) or hunter and style != "force" or (st.org_of(st.cards[t].obj) == last and open == 0 and st.hunts.is_empty())
		var foe: bool = st.cards[t].has("foe")      # 敌对的人：现金没用，只能动武
		var crew := crew_for(t, 0 if foe else st.purse().size() if hunter else spare(), red or foe)
		if not crew.is_empty():
			take_down(t, crew)
			return "take"
	return ""


func _worth(c: int, last: int) -> float:
	var v := {"person": 3.0, "place": 4.0, "item": 2.0}[st.cards[c].type] as float
	if st.hunts.has(c):
		v += 100.0
	if st.org_of(st.cards[c].obj) == last:
		v += 5.0 if st.stage >= 4 else -1.0
	return v - st.price(c) * 0.5


func _work() -> String:
	if st.pay_left < 0.0:
		return ""
	var need := _lacking()
	var poor: bool = st.purse().size() < payroll() * 1.5
	var rich: bool = need == "" and st.purse().size() >= payroll() * 2 + 2
	var free := idle()
	for p in st.cards.keys():
		if not st.cards.has(p) or st.cards[p].type != "place" or not st.mine(p):
			continue
		var s: Array = st.stacks[st.cards[p].stack].cards
		var hand: Array = s.filter(func(c): return st.cards[c].type == "person")
		if s.any(func(c): return st.cards[c].has("train") or st.cards[c].has("method")):      # 在受训、在对它用方法：别动
			continue
		if rich:      # 钱够了：把人叫回来干正事
			if not hand.is_empty():
				return _recall(hand[0])
			continue
		var goods: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "goods" and st.mine(c) and st.mine(st.base(c)) and st.cards[st.base(c)].type != "place")
		var sell := things().filter(func(c): return st.cards[st.base(c)].type != "place" and (need == "" or st.cards[c].icon != need) and not (style == "force" and st.cards[c].icon == "force") and not st.cards[c].has("mood") and not Defs.WORTH.has(st.cards[c].sub))
		if sell.size() <= 2 and not poor:
			sell = []
		var row: Dictionary = Defs.WORKS.get(st.cards[p].does, {})      # 招牌设施照它出什么来用：出物资的当货场，出东西的当工坊，收东西的当黑市
		match {"goods": "yard", "item": "shop", "cash": "market"}.get(row.get("out", "") if not row.get("needs", {}).has("cash") else "", ""):      # 要现金的设施（暗港、兵营）机器人不会用
			"shop":
				if not hand.is_empty() and st.job_at(st.cards[p].stack) == "" and goods.size() < Defs.CRAFT_GOODS:
					return _recall(hand[0])
				if goods.size() >= Defs.CRAFT_GOODS and s.size() < 6 and (not hand.is_empty() or free.size() > 1):
					for g in goods.slice(0, Defs.CRAFT_GOODS):
						_onto(g, p)
					if hand.is_empty():
						var good := free.filter(func(c): return st.best_icon(c) == need)
						_onto(good[0] if not good.is_empty() else free[0], p)
					return "craft"
			"market":
				if not hand.is_empty() and st.job_at(st.cards[p].stack) == "" and sell.is_empty():
					return _recall(hand[0])
				if not sell.is_empty():      # 黑市不用人
					_onto(sell[0], p)
					return "sell"
			"yard":
				if hand.is_empty() and free.size() > 1 and goods.size() < 6:
					_onto(free[-1], p)
					return "work"
				if not hand.is_empty() and (goods.size() >= 8 or free.is_empty() and st.my_people().size() < 3):
					return _recall(hand[0])
	return ""


## 看得见的都拿不下、也没有可查的了：还缺哪种图标（工坊能做）
func _lacking() -> String:
	if not _next_probe().is_empty():
		return ""
	for t in visible_targets():
		if crew_for(t, 99, true).is_empty():
			for k in Defs.ICONS:
				if Defs.ICONS[k].on.has(st.cards[t].type) and not Defs.ICONS[k].get("red", false):
					return k
	return ""


func _recall(who: int) -> String:
	_lift(who)
	_say("move", st._desk_spot())
	_say("drop")
	return "recall"


func _probe() -> String:
	var free := idle()
	var best := _next_probe()
	if free.is_empty() or best.is_empty():
		return ""
	_say("link", [best[2], best[0], best[1]])
	return "probe"


## 最想查的问号 [卡, 哪一个, 派谁]，没有就是 []
func _next_probe() -> Array:
	var free := idle()
	var best: Array = []
	var top := -1.0
	for c in st.cards:
		if st.cards[c].own or st._hidden(c) or st.cards[c].has("pick"):
			continue
		for s in st.open_slots(c):
			var who: Array = free if st.slot_state(st.cards[c].obj, s) == "q" else free.filter(func(p): return st.can_open(p, c))
			if who.is_empty() or st.links.values().any(func(l): return l.b == c and l.slot == s):
				continue
			var v: float = 2.0 if st.cards[c].type == "org" else 1.0
			if not st.job.is_empty() and st.cards[c].obj == st.job.subject:
				v += 3.0
			if st.stage >= 4 and (st.org_of(st.cards[c].obj) == st.world.orgs[-1] or st.cards[c].obj == st.world.faction):
				v += 2.0
			v -= c * 0.0001
			if st.watched(c):      # 警戒的卡：让认识它的人去；没有这样的人，就留到最后
				var friends: Array = who.filter(func(p): return st.tied(p, c))
				if not friends.is_empty():
					who = friends
				else:
					continue
			if v > top:
				top = v
				best = [c, s, who[0]]
	return best
