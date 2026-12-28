extends SceneTree
## 逻辑测试：世界体检、八句规则逐条、四段教学、上限、文字、存档。
## 运行：godot --headless --path . -s tests/test_loop.gd

const Defs = preload("res://data/defs.gd")
const Gen = preload("res://core/world_gen.gd")
const State = preload("res://core/table_state.gd")
const Loc = preload("res://core/loc.gd")
const WORLDS := 200

var fails := 0
var st


func check(name: String, ok: bool) -> void:
	print(("  ok    " if ok else "  FAIL  ") + name)
	if not ok:
		fails += 1


func _init() -> void:
	_worlds()
	_link()
	_locks()
	_take()
	_inside()
	_use()
	_tells()
	_board()
	_intro()
	_red()
	_org()
	_talent()
	_grow()
	_sign()
	_pin()
	_hands()
	_dig()
	_pay()
	_methods()
	_jobs()
	_ends()
	_stages()
	_limits()
	_save()
	print("test_loop: ", "OK" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------------------------------------------------------- 手

func fresh(seed_value := 7) -> void:
	st = State.new(seed_value)
	st.skip_intro()      # 接头另有一段测试（_intro）
	st.luck = 0.0      # 掷骰子固定：动武只要不是静的办法就暴露
	st.cards[st.my_people()[0]].icons = {"talk": 1}      # 开局特工会哪一样跟着世界走；测试里固定成声望


func agent() -> int:
	return st.my_people()[0]


var trail := false      # 平时不让追查走到事务所（不然每段测试都以输收场）；专门测它的那一段打开

func run(sec: float) -> void:
	for i in int(sec / 0.25):
		if not trail:
			for k in st.hunts.keys():
				if st.cards[st.hunts[k].tied].type == "org":
					st._call_off(k)
		st.tick(0.25)


func onto(cid: int, target: int) -> bool:
	st.intent(1, "take", cid)
	st.intent(1, "move", st.card_pos(target) + Vector2(4, 6))
	st.intent(1, "drop", null)
	return st.cards.has(cid) and st.cards.has(target) and st.cards[cid].stack == st.cards[target].stack


## 给我一个只会一样的人
func hire(icon: String, n := 1) -> int:
	var obj: int = Gen._obj(st.world, "person", "帮手 %d" % st.next_id, "掮客")
	st.world.objs[obj].icons = {icon: n}
	st.got[obj] = true
	var cid: int = st._new_card("person", st.world.objs[obj].name, obj)
	st.cards[cid].own = true
	st._add_to_stack(cid, st._new_stack(st._desk_spot()))
	return cid


## 你手里的一张方法卡：有就用现成的，没有就给一张
func method(key: String) -> int:
	for c in st.cards:
		if st.cards[c].own and st.cards[c].get("method", "") == key and st.stacks[st.cards[c].stack].cards.size() == 1:
			return c
	return st._give_method(key, Vector2.ZERO)


func _methods() -> void:
	fresh()
	var a := agent()
	st.cards[a].icons = {"force": 9}
	# 级别：每高一级暴露的机会降一档；合并；办成比它强的事会长
	var k1: int = st._give_method("kill", Vector2.ZERO)
	var k2: int = st._give_method("kill", Vector2.ZERO)
	check("method: the odds of exposure are written on it", is_equal_approx(st.loud(k1), Defs.METHODS.kill.loud) and st.snapshot().ex[k1].get("method", "") == "kill")
	onto(k2, k1)
	check("method: two of a kind merge into one, a level higher, and quieter", not st.cards.has(k2) and st.cards[k1].rank == 2 and st.loud(k1) < Defs.METHODS.kill.loud)
	st.cards[k1].rank = Defs.METHOD_MAX
	check("method: at the top level it never exposes", is_zero_approx(st.loud(k1)))
	st.cards[k1].rank = 1
	var t := outside("person", 1)
	st.cards[t].level = 5
	onto(a, t)
	onto(k1, t)
	run(Defs.TAKE_TIME + 0.5)
	check("method: used on something stronger than itself, it grows", not st.cards.has(t) and st.cards[k1].rank == 2)
	# 清洗：对自己的人和自己的地点；不暴露；查到它的线断在这儿
	for k in st.hunts.keys():
		st._call_off(k)
	st.cards[a].erase("hot")
	var p: int = st._give_method("purge", Vector2.ZERO)
	var hand := hire("talk", 1)
	st.cards[hand].staff = true
	st._send(st.world.orgs[1], hand)
	check("purge: it does nothing to someone else's card", st.method_for(outside("person", 1), [a, p]) == -1)
	onto(a, hand)
	onto(p, hand)
	run(Defs.TAKE_TIME + 0.5)
	check("purge: one of your own is gone, whoever was after them is called off, nobody is exposed", not st.cards.has(hand) and st.hunts.is_empty() and not st.cards[a].has("hot")
		and st.cards.has(p) and st.base(a) == a and st.tale.get("purged", 0) == 1)
	var b := hire("talk", 3)
	var bill: int = st.my_people().reduce(func(n, x): return n + st.points(x), 0)
	onto(a, b)
	onto(p, b)
	run(Defs.TAKE_TIME + 0.5)
	check("purge: an operative too, and the cover bill is smaller", not st.cards.has(b) and st.my_people().reduce(func(n, x): return n + st.points(x), 0) == bill - 3)
	var place := outside("place", 1)
	st.cards[place].own = true
	st.got[st.cards[place].obj] = true
	st._to(st.cards[place].stack, st._desk_spot())
	onto(a, place)
	onto(p, place)
	run(Defs.TAKE_TIME + 0.5)
	check("purge: a place of yours too", not st.cards.has(place) and st.cards.has(p) and st.cards.has(a))
	# 在训练场学狙击
	var camp := outside("place", 1)
	st.cards[camp].own = true
	st.cards[camp].does = "camp"
	st._to(st.cards[camp].stack, st._desk_spot())
	onto(a, camp)
	for i in int(Defs.LEARN.camp.cash):
		onto(coin(), camp)
	run(float(Defs.LEARN.camp.time) + 0.5)
	var snipes: Array = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].get("method", "") == "snipe")
	check("learn: an operative, force, and the fee on the training ground: a Snipe comes out", snipes.size() == 1 and st.base(a) == a and is_zero_approx(st.loud(snipes[0])))
	# 第四段送两张；死因的案子给清洗
	fresh()
	st.stage = 3
	st.tale.taken_place = 1
	st.paydays = 1
	run(0.5)
	var mine: Array = st.cards.values().filter(func(c): return c.own and c.has("method")).map(func(c): return c.method)
	check("stage 4: two methods arrive with the gun", st.stage == 4 and mine.has("abduct") and mine.has("kill") and mine.size() == 2)
	if not st.job.is_empty():
		st._remove_card(st.job.card)
		st.job = {}
	st._next_job()
	check("death: after stage 4 the next case asks who did it to the stranger", st.death == 1 and st.job.get("death", false) and st.cards.has(st.stranger) and st.cards[st.job.card].type == "job")
	for i in 20:
		coin()
	st.intent(1, "link", [agent(), st.stranger])
	run(Defs.PROBE_TIME * 4 + 1.0)
	mine = st.cards.values().filter(func(c): return c.own and c.has("method")).map(func(c): return c.method)
	check("death: found out, the case closes by itself and Purge is yours", st.death == 2 and mine.has("purge") and not st.job.get("death", false))
	# 值钱的东西、自己洗钱的设施、脱手
	fresh()
	var own_place := func(does: String) -> int:
		var pl := outside("place", 1)
		st.cards[pl].own = true
		st.cards[pl].does = does
		st.got[st.cards[pl].obj] = true
		st._to(st.cards[pl].stack, st._desk_spot())
		return pl
	var rig: int = own_place.call("rig")
	onto(agent(), rig)
	for i in Defs.CRAFT_GOODS:
		st._give("goods", 1, Defs.DESK)
		onto(st.cards.keys().filter(func(c): return st.cards[c].type == "goods" and st.base(c) != rig)[0], rig)
	run(Defs.WORK_TIME + 0.5)
	var coins: Array = st.cards.keys().filter(func(c): return st.cards[c].sub == Defs.WORKS.rig.made and st.cards[c].own)
	check("crypto: a person and supplies on a server farm make one lot of crypto", coins.size() == 1)
	var market2: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var purse0: int = st.purse().size()
	if not coins.is_empty():
		onto(coins[0], market2)
		run(6.0)
	check("worth: it sells for what its sort is worth, not for one", st.purse().size() == purse0 + int(Defs.WORTH[Defs.WORKS.rig.made]))
	var ex: int = own_place.call("exchange")
	st._give_marked(2, Defs.DESK)
	var dirty: Array = st.cards.keys().filter(func(c): return st.cards[c].has("marked"))
	purse0 = st.purse().size()
	for c in dirty:
		onto(c, ex)
	run(Defs.WASH_TIME * 2 + 1.0)
	check("wash: an exchange point washes traced cash by itself, nobody needed", st.cards.values().filter(func(c): return c.has("marked")).is_empty() and st.purse().size() == purse0 + 2)
	var off: int = st._give_method("offload", Vector2.ZERO)
	var spare_place: int = rig
	st.cards[spare_place].level = 2
	st.cards[spare_place].hot = true
	st._send(st.world.orgs[1], spare_place)
	purse0 = st.purse().size()
	onto(agent(), spare_place)
	onto(off, spare_place)
	run(Defs.TAKE_TIME + 0.5)
	check("offload: a place of yours is sold for cash, whoever was after it is called off, the method stays", not st.cards.has(spare_place) and st.hunts.is_empty()
		and st.purse().size() == purse0 + 2 + Defs.OFFLOAD_CASH and st.cards.has(off) and st.tale.get("offloaded", 0) == 1)
	check("offload: it does nothing to a person", st.method_for(hire("talk", 1), [agent(), off]) == -1)
	# 印刷间、暗港、暗室
	for c in st.cards.keys().filter(func(c): return st.cards[c].has("marked")):
		st._remove_card(c)
	var press: int = ex
	st.cards[press].does = "press"
	onto(agent(), press)
	for i in Defs.CRAFT_GOODS:
		st._give("goods", 1, Defs.DESK)
		onto(st.cards.keys().filter(func(c): return st.cards[c].type == "goods" and st.base(c) != press)[0], press)
	purse0 = st.purse().size()
	run(Defs.WORK_TIME + 0.5)
	var printed: Array = st.cards.keys().filter(func(c): return st.cards[c].has("marked"))
	check("press: a person and supplies print traced cash, which is not money yet", printed.size() == int(Defs.WORKS.press.n) and st.purse().size() == purse0)
	var port: int = ex
	st._home(st.stacks[st.cards[ex].stack].cards.slice(1))
	st.cards[port].does = "port"
	check("port: traced cash buys nothing there", not printed.is_empty() and not st.fits([printed[0]], st.cards[port].stack))
	var arms0: int = st.cards.values().filter(func(c): return c.own and c.type == "item" and c.icon == "force" and not c.has("method")).size()
	for i in int(Defs.WORKS.port.needs.cash):
		onto(coin(), port)
	run(6.0)
	check("port: cash on a back harbour buys a weapon, nobody needed",
		st.cards.values().filter(func(c): return c.own and c.type == "item" and c.icon == "force" and not c.has("method")).size() == arms0 + 1)
	st.cards[ex].does = "barracks"
	var rookie: int = agent()
	st.cards[rookie].icons = {"force": Defs.DRILL_MAX - 1}
	onto(rookie, ex)
	for i in int(Defs.WORKS.barracks.needs.cash) * 2:
		onto(coin(), ex)
	purse0 = st.purse().size()
	run(float(Defs.WORKS.barracks.time) * 2.0 + 1.0)
	check("drill: cash on a barracks buys a point, once, then it stops at the cap",
		st.points(rookie) == Defs.DRILL_MAX and st.purse().size() == purse0 - int(Defs.WORKS.barracks.needs.cash))
	st._home(st.stacks[st.cards[ex].stack].cards.slice(1))
	var den: int = ex
	st.cards[den].does = "den"
	var teacher: int = agent()
	st.cards[teacher].icons = {"force": 2}
	onto(teacher, den)
	for i in int(Defs.LEARN.den.cash):
		onto(coin(), den)
	run(float(Defs.LEARN.den.time) + 0.5)
	var lures: Array = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].get("method", "") == "lure")
	check("learn: a back room teaches Lure: holds a person, exposes nobody", lures.size() == 1 and is_zero_approx(st.loud(lures[0])) and Defs.METHODS.lure.result == "hold")
	fresh()
	st.stage = 2
	st.tale.taken = 2
	run(0.5)
	check("stage 3: Offload arrives when you start holding places", st.stage == 3 and st.cards.values().any(func(c): return c.own and c.get("method", "") == "offload"))
	# 高级别的组织手里有时有方法卡
	var held := 0
	for sd in range(1, 21):
		var w: Dictionary = Gen.generate(sd)
		held += w.objs.values().filter(func(o): return o.has("method")).size()
	check("world: some higher organisations hold a method card", held > 0)


func thing(icon: String) -> int:
	st._give("item", 1, Vector2.ZERO, icon)
	return st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.cards[c].own)[-1]


func coin() -> int:
	st._give("cash", 1, Vector2.ZERO)
	return st.purse()[-1]


## 桌上一张别人的卡：type 种类，org 第几家的（-1 = 哪家都行）；问号全翻开，价只剩级别
func outside(type: String, org := 0, account := false) -> int:
	for obj in st.seats(st.world.orgs[org]):
		var o: Dictionary = st.world.objs[obj]
		if o.kind == type and not st.got.has(obj) and not st.gone.has(obj) and (type != "item" or Defs.ACCOUNTS.has(o.sub) == account):
			var cid: int = st._put(obj, Defs.BOARD.get_center())
			st.cards[cid].erase("able")      # 测试里要的是普通人；有底子的另有一段（_talent）
			for eid in st.world.adj[obj]:
				st.seen[eid] = true
			return cid
	return -1


# ---------------------------------------------------------------- 世界

func _worlds() -> void:
	var bad := []
	var many := 0
	for s in range(1, WORLDS + 1):
		var w := Gen.generate(s)
		for p in Gen.check(w):
			bad.append("%d: %s" % [s, p])
		for o in w.objs.values():
			if o.kind == "person" and o.icons.size() != 1:
				many += 1
	print("  出问题的世界：", bad.slice(0, 5))
	check("world: %d worlds pass their checkup" % WORLDS, bad.is_empty())
	check("world: every person is good at exactly one thing", many == 0)


# ---------------------------------------------------------------- 1 连

func _link() -> void:
	fresh()
	var subject: int = st.card_of[st.job.subject]
	var slot: String = st.open_slots(subject)[0]
	var before: int = st.price(subject)
	st.intent(1, "link", [agent(), subject, slot])
	check("1 link: a busy person cannot be sent twice", not st.can_go(agent()))
	st.intent(1, "link", [agent(), subject, ""])
	check("1 link: one thread per person", st.links.size() == 1)
	run(Defs.PROBE_TIME + 0.5)
	check("1 link: the “?” turns, the price drops by one", st.links.is_empty() and st.price(subject) == before - 1)
	check("1 link: every known relation has both cards on the table", st.seen.keys().all(func(e): return st.card_of.has(st.world.edges[e].a) and st.card_of.has(st.world.edges[e].b)))
	var stuck := 0
	for s in range(1, 25):      # 每一格都是翻一次就没有了，不会翻开以后又变成锁
		fresh(s)
		for o in st.world.objs.keys():
			if st.world.objs[o].kind == "org" or st.got.has(o):
				continue
			for x in Defs.SLOTS[st.world.objs[o].kind]:
				if st.slot_state(o, x) == "q":
					st.links[1] = {"a": agent(), "b": st._put(o, Vector2.ZERO), "slot": x, "left": 0.0}
					st._finish(1)
					stuck += int(st.slot_state(o, x) != "")
	check("1 link: every “?” turns once and is done", stuck == 0)
	fresh()
	var org: int = st.world.orgs[0]
	var cid: int = st._put(org, Vector2.ZERO)
	var n: int = st.seen.size()
	st.intent(1, "link", [agent(), cid, "pos"])
	run(Defs.PROBE_TIME + 0.5)
	check("1 link: an organization gives up one seat at a time", st.seen.size() == n + 1)
	var oc_: int = st.cards.keys().filter(func(c): return st.cards[c].type == "org" and not st.cards[c].own and not st.open_slots(c).is_empty())[0]
	check("1 link: an organisation with positions not yet turned shows a ? of its own", st.snapshot().ex[oc_].get("dots", [0, 0])[1] >= 1)
	var hid: int = st.seats(st.cards[oc_].obj).filter(func(o): return not st.card_of.has(o) and not st.got.has(o)).size()
	check("1 link: and says how many positions are still out of sight", hid > 0 and str(st._face(oc_)).contains("unseen"))
	var stray := -1
	for o in st.seats(st.cards[oc_].obj):      # 一张它名下的卡从别处冒出来，那条线没查明：也和它连着
		if not st.card_of.has(o) and not st.gone.has(o):
			stray = st._put(o, Defs.BOARD.get_center())
			break
	check("1 link: a card of theirs on the table is joined to the organisation even when that thread is not found yet", stray != -1
		and st.snapshot().links.any(func(l): return l[0] >= State.OF_ID and l[1] == oc_ and l[2] == stray and l[4] == "tie"))


# ---------------------------------------------------------------- 1 + 3 锁：要对得上的人

func _locks() -> void:
	var tried := {}
	for s in range(1, 40):
		fresh(s)
		for o in st.world.orgs.size():
			for obj in st.seats(st.world.orgs[o]):
				var type: String = st.world.objs[obj].kind
				if tried.has(type):
					continue
				for eid in st.world.adj[obj]:      # 查得到的先查完，剩下的才是锁着的
					if Gen.can_see(st.world.edges[eid], obj):
						st.seen[eid] = true
				var slots: Array = Defs.SLOTS[type].filter(func(x): return st.slot_state(obj, x) == "lock")
				if slots.is_empty():
					continue
				var cid: int = st._put(obj, Defs.BOARD.get_center())
				var need: int = st.solid(cid)
				var right := hire(Defs.opener(type), need)
				var weak := hire(Defs.opener(type), need - 1) if need > 1 else -1
				var wrong := hire(Defs.ICONS.keys().filter(func(k): return not Defs.accepts(type).has(k))[0], 9)
				var gun := hire("force", 9)
				var ok := true
				st.links.clear()      # 同一个世界里上一种卡的线可能还在查
				for w in [wrong, gun, weak]:
					if w != -1:
						st.intent(1, "link", [w, cid, slots[0]])
						ok = ok and st.links.is_empty()
				var ex: Dictionary = st.snapshot().ex[cid]
				ok = ok and ex.opens.has(right) and not ex.opens.has(wrong) and not ex.opens.has(gun) and not ex.opens.has(weak)
				st.intent(1, "link", [right, cid, slots[0]])
				ok = ok and st.links.size() == 1
				run(Defs.PROBE_TIME + 0.5)
				ok = ok and st.slot_state(obj, slots[0]) == ""
				tried[type] = ok
	print("  试过的锁：", tried)
	check("1 lock: people, places and items all hide something", tried.size() == 3)
	check("1 lock: only the right specialist with enough points opens it; force never does", tried.values().all(func(v): return v))


# ---------------------------------------------------------------- 2–5 拿

func _take() -> void:
	fresh()
	var t := outside("person")
	var a := agent()
	st.cards[t].level = 1      # 价 2
	var c := coin()
	check("2 take: cash or things alone do not stack on someone", not onto(c, t) and not onto(thing("talk"), t))
	check("2 take: a person does", onto(a, t))
	run(Defs.TAKE_TIME + 1.0)
	check("2 take: not enough points, nothing happens", not st.cards[t].own)
	check("3 icons: tech is no use on a person", not onto(thing("tech"), t))
	check("3 icons: cash is", onto(c, t))
	run(Defs.TAKE_TIME * 0.5)
	check("2 take: it takes a while", not st.cards[t].own)
	run(Defs.TAKE_TIME * 0.5 + 0.5)
	check("4 back: the card is yours, the cash is spent, your person is home", st.cards[t].own and not st.cards.has(c) and st.cards[a].own and st.cards[st.base(a)].own)
	check("5 grow: the leader grew, in the one thing they do", st.cards[a].icons == {"talk": 2})
	st.cards[a].icons = {"talk": 5}
	var t2 := outside("person")
	onto(a, t2)
	run(Defs.TAKE_TIME + 0.5)
	check("5 grow: nothing is learned from someone weaker", st.cards[t2].own and st.points(a) == 5)
	var cash: int = st.purse().size()
	var acc := outside("item", 0, true)
	st._learn(st.world.adj[st.cards[acc].obj][0])
	onto(hire("tech", 9), acc)
	run(Defs.TAKE_TIME + 0.5)
	check("4 back: an account turns into cash", not st.cards.has(acc) and st.purse().size() > cash)
	var place := outside("place")
	st.cards[place].level = 0
	check("3 icons: a place answers to plotting, and to cash", onto(hire("plot"), place) and onto(coin(), place))


# ---------------------------------------------------------------- 3 有线相连的人

func _inside() -> void:
	fresh()
	var place := -1
	var who := -1
	for s in range(1, 30):      # 找一个有人出没的地点
		fresh(s)
		for e in st.world.edges.values():
			if e.rel == "at" and st.org_of(e.b) == st.world.orgs[0]:
				place = st._put(e.b, Defs.BOARD.get_center())
				who = st._put(e.a, Defs.BOARD.get_center())
				break
		if place != -1:
			break
	var obj: int = st.cards[place].obj
	for eid in st.world.adj[obj]:
		st.seen[eid] = true
	st.cards[who].own = true
	st.got[st.cards[who].obj] = true
	st._to(st.cards[who].stack, st._desk_spot())
	st.cards[who].icons = {"talk": 1}
	st.cards[who].erase("staff")
	st.cards[who].erase("able")
	var a := agent()
	st.cards[place].level = 1      # 价 2，两个人都只会谈
	check("3 inside: without a known thread, standing does nothing to a place", st.tally(place, [a])[0][1] == 0)
	check("3 inside: someone joined to it makes the whole stack count", st.tally(place, [who, a]).all(func(r): return r[1] == 1))
	check("3 inside: things count too", st.tally(place, [who, thing("tech")])[1][1] == Defs.THING_PTS)
	onto(who, place)
	onto(a, place)
	run(Defs.TAKE_TIME + 0.5)
	check("3 inside: and the place is taken", st.cards[place].own)
	for eid in st.world.adj[obj]:
		st.seen.erase(eid)
	check("3 inside: a thread nobody has found yet does not count", not st.tied(who, place))


# ---------------------------------------------------------------- 2 用

func _use() -> void:
	fresh()
	var shop := -1
	var yard := -1
	for obj in st.world.objs.keys():
		var does: String = st.world.objs[obj].get("does", "")
		if Defs.DOES.has(does):
			var cid: int = st._put(obj, Vector2.ZERO)
			st.cards[cid].own = true
			st._to(st.cards[cid].stack, st._desk_spot())
			if does == "shop":
				shop = cid
			else:
				yard = cid
	var of := func(type: String) -> Array:
		return st.cards.keys().filter(func(c): return st.cards[c].type == type and st.cards[c].own)
	var hand := hire("plot")
	check("2 use: one person per place", onto(hand, yard) and not onto(agent(), yard))
	run(Defs.WORK_TIME * 2 + 0.5)
	check("2 use: a yard keeps making supplies", of.call("goods").size() == 2)
	st.intent(1, "take", hand)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	onto(of.call("goods")[-1], shop)
	onto(hand, shop)
	run(Defs.WORK_TIME + 0.5)
	check("2 use: a shop waits until it has all it needs", of.call("item").is_empty())
	onto(of.call("goods").filter(func(c): return st.base(c) != shop)[0], shop)
	run(Defs.WORK_TIME + 0.5)
	check("2 use: and makes what its worker is good at", of.call("item").size() == 1 and st.cards[of.call("item")[0]].icon == "plot" and of.call("goods").is_empty())
	var market: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var cash: int = st.purse().size()
	onto(of.call("item")[0], market)
	run(6.0)
	check("2 use: the market turns a thing into cash, with nobody there", of.call("item").is_empty() and st.purse().size() == cash + 1)
	check("2 use: nobody is needed at the market, so nobody can be stacked on it", not onto(agent(), market))


# ---------------------------------------------------------------- 卡里面有卡：你的组织

func _org() -> void:
	fresh()
	var a := agent()
	st.cards[a].icons = {"talk": 1}
	var oc: int = st.card_of[st.hub]
	check("org: the office is yours from the start and carries points of its own", st.cards[oc].own and st.carries(oc).get(Defs.OFFICE.icon, 0) == Defs.OFFICE.base + 1 and st.inside(oc).size() == 1)      # 自带的，加上留守的职员
	# 普通职员：归你以后进事务所，点数加给它；不能派出去，不能去碰别人的卡
	var clerk := -1
	for obj in st.seats(st.world.orgs[0]):
		if st.world.objs[obj].kind == "person" and not st.gone.has(obj) and not st.card_of.has(obj) and st.world.objs[obj].icons.values()[0] == 1:
			clerk = st._put(obj, Defs.BOARD.get_center())
			break
	if clerk == -1:      # 这个世界的第一家里碰巧没有 1 点的人：拿一个来当
		for obj in st.seats(st.world.orgs[0]):
			if clerk == -1 and st.world.objs[obj].kind == "person" and not st.gone.has(obj) and not st.card_of.has(obj):
				st.world.objs[obj].icons = {st.world.objs[obj].icons.keys()[0]: 1}
				clerk = st._put(obj, Defs.BOARD.get_center())
				st.cards[clerk].erase("able")
	check("staff: someone with one point is ordinary staff", clerk != -1 and st.cards[clerk].has("staff"))
	var icon: String = st.cards[clerk].icons.keys()[0]
	var before: int = int(st.carries(oc).get(icon, 0))
	var paid: int = st.my_people().size()
	onto(hire("talk", 50), clerk)
	run(Defs.TAKE_TIME + 0.5)
	check("staff: once yours they go inside the office and add their point to it", st.cards[clerk].own and st.boxed.get(clerk, -1) == st.hub and st._hidden(clerk)
		and int(st.carries(oc).get(icon, 0)) == before + 1)
	check("staff: they are not operatives: not on your payroll, cannot be sent out", st.my_people().size() == paid + 1 and not st.my_people().has(clerk) and not st.can_go(clerk))
	st.intent(1, "open", oc)
	check("staff: click the office and they are laid out", not st._hidden(clerk) and not st.boxed.has(clerk))
	var t := outside("item", 1)
	check("staff: they cannot be stacked on someone else's card", not onto(clerk, t))
	st.intent(1, "open", oc)
	check("staff: click again and the idle ones go back in", st.boxed.get(clerk, -1) == st.hub)
	# 组织让特工带着一起叠上去，用完回来
	var kind: String = Defs.ICONS[Defs.OFFICE.icon].on[0]
	var t2 := outside(kind, 0)
	st.cards[t2].level = 1
	var need: int = st.price(t2)
	check("org: an operative carries it onto a stack and it counts", st.power(t2, [a, oc])[0] >= Defs.OFFICE.base and st.power(t2, [oc])[0] == 0)
	if st.power(t2, [a, oc])[0] >= need:
		onto(a, t2)
		onto(oc, t2)
		run(Defs.TAKE_TIME + 0.5)
		check("org: it takes what one person could not, and comes back", st.cards[t2].own and st.cards[oc].own and st.card_pos(oc).x > Defs.BOARD.end.x)
	# 拿下一整家：那家组织的卡归你，自己带 3 到 20 点，级别高的多
	var org: int = st.world.orgs[0]
	for obj in st.seats(org):
		st.got[obj] = true
		if st.card_of.has(obj):
			st.cards[st.card_of[obj]].own = true
	var card: int = st._put(org, Defs.BOARD.get_center())
	st.cards[card].own = true
	var seen_pts := {}
	for sd in range(1, 40):
		for o in Gen.generate(sd).objs.values():
			if o.kind == "org" and o.has("level"):
				seen_pts[Gen.might(o)] = true
				if Gen.might(o) < Defs.ORG_PTS[int(o.level)][0] or Gen.might(o) > Defs.ORG_PTS[int(o.level)][1]:
					seen_pts[-1] = true
	print("  组织自带的点数出现过：", seen_pts.keys())
	check("org: organisations carry anything from 3 to 20, by level", not seen_pts.has(-1) and seen_pts.size() >= 12 and seen_pts.keys().min() == 3 and seen_pts.keys().max() == 20)
	check("org: an organisation you hold carries its own points in its own trade", int(st.carries(card).get(Defs.ORG_TYPES[st.cards[card].sub].icon, 0)) >= Gen.might(st.world.objs[org]) + 0 * int(st.world.objs[org].level))


# ---------------------------------------------------------------- 你自己的绑和杀

func _hands() -> void:
	fresh()
	var gun := hire("force", 50)
	var acct := outside("item", 0, true)
	onto(gun, acct)
	onto(thing("force"), acct)
	run(Defs.TAKE_TIME + 0.5)
	check("hands: an account does not give in to force", st.power(acct, [gun])[1] == 0 and not st.cards[acct].own and not Defs.accepts("item", st.cards[acct].sub).has("force"))
	st.intent(1, "take", gun)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	# 空手：绑
	var t := outside("person")
	var obj: int = st.cards[t].obj
	st.cards[t].icons = {st.cards[t].icons.keys()[0]: 1}
	var crew: int = st.my_people().size()
	onto(gun, t)
	onto(method("abduct"), t)
	run(Defs.TAKE_TIME + 0.5)
	check("hands: force with Abduct: held by you, not one of yours", st.cards.has(t) and st.cards[t].own and st.cards[t].has("captive")
		and st.my_people().size() == crew and not st.can_go(t) and st.got.has(obj) and st.tale.get("abducted", 0) == 1)
	check("hands: someone you hold cannot be sent at anything", not onto(t, outside("item", 1)))
	var market: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var cash: int = st.purse().size()
	onto(t, market)
	check("hands: at the black market they are ransomed and let go", st.purse().size() == cash + 1 + Defs.RANSOM_EXTRA and not st.cards[t].own and not st.cards[t].has("captive")
		and not st.got.has(obj) and st.card_pos(t).x < Defs.BOARD.end.x)
	# 有底子的：绑来以后能在安全屋策反
	var star := outside("person")
	st.cards[star].able = true
	onto(gun, star)
	onto(method("abduct"), star)
	run(Defs.TAKE_TIME + 0.5)
	check("hands: an able captive can be turned", st.cards[star].has("captive") and st.cards[star].has("train"))
	var house: int = st.cards.keys().filter(func(c): return st.cards[c].does == "house")[0]
	onto(star, house)
	onto(agent(), house)
	for i in 2:
		st._give("cash", 1, Defs.DESK)
		onto(st.purse().filter(func(c): return st.base(c) != house)[-1], house)
	run(Defs.TRAIN_TIME * 2 + 1.0)
	check("hands: turned at the safehouse they are an operative", not st.cards[star].has("captive") and st.my_people().has(star) and st.can_go(star))
	# 带武器：杀
	var v := outside("person")
	var vobj: int = st.cards[v].obj
	onto(gun, v)
	onto(method("kill"), v)
	run(Defs.TAKE_TIME + 0.5)
	check("hands: force with Kill: the card is gone, the position empty", not st.cards.has(v) and st.gone.has(vobj) and st.got.has(vobj)
		and st.cards[gun].own)
	check("hands: either way a thread is left", st.tale.get("ropes", 0) >= 1)


func _pin() -> void:
	fresh()
	var org: int = st.world.orgs[0]
	for o in st.seats(org):      # 整家归你（不走流程，直接给）
		var cid: int = st._put(o, Defs.BOARD.get_center())
		st.cards[cid].own = true
		st.got[o] = true
		st._to(st.cards[cid].stack, st._desk_spot())
	var oc: int = st._put(org, Defs.BOARD.get_center())
	st.cards[oc].own = true
	st._to(st.cards[oc].stack, st._desk_spot())
	var places: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "place" and st.cards[c].own and st.cards[c].obj != -1 and st.org_of(st.cards[c].obj) == org)
	var hubc: int = st.card_of[st.hub]
	check("pin: clicking a place does nothing; a place is not pinned on its own", places.size() >= 2 and not st.cards[places[0]].has("pin"))
	st.intent(1, "open", places[0])
	check("pin: still not pinned after a click", not st.cards[places[0]].has("pin"))
	var a := agent()
	st._give("goods", Defs.CRAFT_GOODS, Defs.DESK)
	check("line: the office takes an operative and supplies", onto(a, hubc))
	for g in st.cards.keys().filter(func(c): return st.cards[c].type == "goods" and st.cards[c].own):
		onto(g, hubc)
	run(Defs.WORK_TIME + 0.5)
	var lines: Array = st.cards.keys().filter(func(c): return st.cards[c].has("line"))
	check("line: and makes a direct line, spending the supplies", lines.size() == 1 and not st.cards.values().any(func(c): return c.type == "goods"))
	st.intent(1, "take", a)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	check("line: a direct line is no use on someone else's card", not onto(lines[0], outside("person", 1)))
	onto(lines[0], places[0])
	check("pin: a direct line on a place of yours is spent and pins it", not st.cards.has(lines[0]) and st.cards[places[0]].has("pin") and st.snapshot().ex[places[0]].get("pinned", false))
	st.intent(1, "open", oc)
	check("pin: clicking an organisation of yours puts its idle places and things away", st._hidden(places[1]) and st.inside(oc).has(places[1]))
	check("pin: the pinned place stays on the table", not st._hidden(places[0]) and not st.boxed.has(places[0]))
	st.intent(1, "open", oc)
	check("pin: clicking again lays them out", not st._hidden(places[1]) and st.inside(oc).is_empty())
	var den: int = st.cards.keys().filter(func(c): return st.cards[c].does == "house")[0]
	st.intent(1, "open", st.card_of[st.hub])
	st.intent(1, "open", st.card_of[st.hub])
	check("pin: the safehouse starts pinned and stays out when the office is put away", st.cards[den].has("pin") and not st._hidden(den))
	var names := {}
	for sd in range(1, 30):
		var w: Dictionary = Gen.generate(sd)
		names[Loc.tx(str(w.objs[w.faction].name))] = true
	print("  阵营的名字出现过：", names.keys())
	check("bloc: its name is a creed, and differs between worlds", names.size() >= 6 and not names.keys().any(func(n): return str(n).begins_with("@") or str(n).begins_with("creed")))


func _sign() -> void:
	var seen_does := {}
	for sd in range(1, 40):
		var w: Dictionary = Gen.generate(sd)
		for org in w.orgs:
			var kindred: Dictionary = Defs.ORG_TYPES[w.objs[org].sub]
			var mine: Array = w.objs.keys().filter(func(o): return w.objs[o].kind == "place" and w.objs[o].does == kindred.sign[1] and Gen.slot_edges(w, o, "owner").any(func(e): return Gen.other(w.edges[e], o) == org))
			if mine.size() != 1:
				check("sign: every organisation has exactly one place only its trade has", false)
				return
			seen_does[kindred.sign[1]] = true
	check("sign: every organisation has exactly one place only its trade has; all of them turn up", seen_does.size() == Defs.ORG_TYPES.size())
	fresh()
	var make := func(does: String) -> int:
		var cid: int = st._new_card("place", does)
		st.cards[cid].own = true
		st.cards[cid].does = does
		st._add_to_stack(cid, st._new_stack(st._desk_spot()))
		return cid
	var a := agent()
	var dock: int = make.call("dock")
	onto(a, dock)
	run(Defs.WORK_TIME + 0.5)
	var goods: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "goods")
	check("sign: a dock turns out two supplies at a time", goods.size() == 2)
	st.intent(1, "take", a)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	var ph: int = make.call("pharmacy")
	onto(a, ph)
	for g in goods:
		onto(g, ph)
	run(Defs.WORK_TIME + 0.5)
	var dose: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.cards[c].sub == "药剂")
	check("sign: a pharmacy makes a dose that carries force, whoever does the work", dose.size() == 1 and st.cards[dose[0]].icon == "force" and int(st.carries(dose[0]).get("force", 0)) > 0)
	var depot: int = make.call("depot")
	var cash0: int = st.purse().size()
	if dose.size() == 1:
		onto(dose[0], depot)
		run(Defs.WORKS.depot.time + 0.5)
	check("sign: a depot sells a thing for two cash, no one needed", st.purse().size() == cash0 + 2)
	var camp: int = make.call("camp")
	var rookie: int = outside("person", 1)
	st.cards[rookie].own = true
	st.cards[rookie].train = 2.0
	st._to(st.cards[rookie].stack, st._desk_spot())
	st._give("cash", 3, Defs.DESK)
	st.intent(1, "take", a)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	onto(rookie, camp)
	onto(a, camp)
	for c in st.purse().slice(0, st.points(rookie)):
		onto(c, camp)
	run(3.0)
	check("sign: a training ground trains a recruit like the safehouse", not st.cards[rookie].has("train"))
	for d in ["dock", "depot", "lab", "club", "vault", "pharmacy", "camp"]:
		if not Loc.has("does." + d):
			check("sign: every signature place says what it does", false)


func _grow() -> void:
	fresh()
	check("grow: five organisations under the creed, levels one to five", st.world.orgs.size() == 5 and st.world.orgs.map(func(o): return int(st.world.objs[o].level)) == [1, 2, 3, 4, 5] and st.seats(st.world.faction).size() == 5)
	var a := agent()
	st._send(st.world.orgs[2], a)
	check("grow: a level-three organisation sends two at once", st.hunts.size() == Defs.HUNT[3][0] and st.hunts.values().all(func(h): return h.tied == a and h.left == Defs.HUNT[3][1]))
	for h in st.hunts.keys():
		st._call_off(h)
	var place: int = st._put(st.seats(st.world.orgs[4]).filter(func(o): return st.world.objs[o].kind == "place")[0], Defs.BOARD.get_center())
	st.cards[place].own = true
	st.got[st.cards[place].obj] = true
	st._send(st.world.orgs[4], a)
	var tied: Array = st.hunts.values().map(func(h): return h.tied)
	check("grow: a level-five organisation sends three, quicker, and the extra ones go for what else you took from them", st.hunts.size() == 3 and tied.has(a) and tied.has(place) and st.hunts.values().all(func(h): return h.left == Defs.HUNT[5][1] and h.left < Defs.HUNT_TIME))
	var crew0: int = st.my_people().size()
	var h0: int = st.hunts.keys()[0]
	st.cards[a].icons = {"talk": 50}
	onto(a, h0)
	run(Defs.TAKE_TIME + 0.5)
	check("grow: someone sent after you, once yours, is staff like anyone else: no wage, not an operative", st.cards.has(h0) and st.cards[h0].own and st.cards[h0].has("staff") and st.my_people().size() == crew0)
	var h1: int = st.hunts.keys()[0]      # 对来人动武，和对别人一样：空手是绑，带武器是杀
	st.cards[a].icons = {"force": 50}
	onto(a, h1)
	onto(method("abduct"), h1)
	run(Defs.TAKE_TIME + 0.5)
	check("grow: force on someone sent after you, with Abduct, holds them like anyone else", st.cards.has(h1) and st.cards[h1].has("captive") and not st.hunts.has(h1))
	var market: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var cash1: int = st.purse().size()
	if st.cards.has(h1):
		onto(h1, market)
	check("grow: ransomed, he is gone: he has no seat to go back to", not st.cards.has(h1) and st.purse().size() > cash1)
	for h in st.hunts.keys():
		st._call_off(h)
	st._send(st.world.orgs[0], a)
	var h2: int = st.hunts.keys()[0]
	st._give("item", 1, Defs.DESK, "force")
	var gun2: int = st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.cards[c].icon == "force" and st.cards[c].own)[0]
	onto(a, h2)
	onto(method("kill"), h2)
	run(Defs.TAKE_TIME + 0.5)
	check("grow: with Kill, he is gone; a weapon that was not needed stays", not st.cards.has(h2) and st.cards.has(gun2))
	for sd in range(1, 25):
		var w: Dictionary = Gen.generate(sd)
		if w.orgs.size() != 5 or not Gen.check(w).is_empty():
			check("grow: every world is sound with five organisations", false)
			return


func _talent() -> void:
	for sd in [1, 2, 3, 4, 5, 6]:      # 第一件委托结了：线索板上放出第一个有底子的人
		fresh(sd)
		st.stage = 1
		st.jobs_done = 1
		st._next_stage()
		check("talent: after the first job someone with the makings is on the board (world %d)" % sd, st.stage == 2
			and st.cards.keys().any(func(c): return st.cards[c].type == "person" and not st.cards[c].own and st.cards[c].has("able") and not st._hidden(c)))
	fresh()
	var star := -1
	var plain_two := false
	for obj in st.world.objs:
		var o: Dictionary = st.world.objs[obj]
		if o.kind == "person" and not o.get("able", false) and not o.icons.is_empty() and o.icons.values()[0] >= 2:
			plain_two = true
		if star == -1 and o.kind == "person" and not st.gone.has(obj) and not st.card_of.has(obj) and st.org_of(obj) != -1 and o.get("able", false):
			star = st._put(obj, Defs.BOARD.get_center())
	var rounds: int = st.points(star)
	var mark := func() -> bool: return str(st._face(star)).contains("candidate")
	check("able: having the makings is its own mark, not a matter of points", star != -1 and plain_two and st.cards[star].has("able"))
	check("vet: until every ? on them is turned the mark does not show", not st.open_slots(star).is_empty() and not st.vetted(star) and not mark.call() and st._lines(star).contains("note.unvetted"))
	for eid in st.world.adj[st.cards[star].obj]:
		st.seen[eid] = true
	check("vet: looked into fully, the mark shows", st.vetted(star) and mark.call() and st._lines(star).contains("note.able"))
	var crew: int = st.my_people().size()
	onto(hire("talk", 50), star)
	run(Defs.TAKE_TIME + 0.5)
	check("able: the first persuasion is the ordinary one: they are yours as staff, not an operative", st.cards[star].own and st.cards[star].has("staff")
		and st.my_people().size() == crew + 1 and not st.my_people().has(star) and not st.can_go(star))
	check("able: they stay out of the office, with the price of the second persuasion on them", not st.boxed.has(star) and st.recruit_price(star) == rounds + Defs.RECRUIT_EXTRA
		and str(st._face(star)).contains(str(st.recruit_price(star))))
	var house0: int = st.cards.keys().filter(func(c): return st.cards[c].does == "house")[0]
	check("able: not yet persuaded a second time, the safehouse will not take them", not onto(star, house0))
	var weak := hire("talk", 1)
	onto(weak, star)
	run(Defs.TAKE_TIME + 0.5)
	check("able: too few points, nothing happens", st.cards[star].has("staff"))
	var paid: int = st.purse().size()
	while st.purse().size() < rounds + Defs.RECRUIT_EXTRA:
		st._give("cash", 1, Defs.DESK)
	paid = st.purse().size()
	for i in rounds + Defs.RECRUIT_EXTRA - 1:
		onto(st.purse().filter(func(c): return st.base(c) != star)[-1], star)
	run(Defs.TAKE_TIME + 0.5)
	check("able: the second persuasion is a check like any other; cash can top it up and is spent", not st.cards[star].has("staff") and st.cards[star].has("train")
		and st.purse().size() == paid - (rounds + Defs.RECRUIT_EXTRA - 1) and st.base(weak) != star and st.tale.get("recruited", 0) == 1 and st.my_people().has(star))
	check("talent: in training they cannot be stacked on someone else's card", not onto(star, outside("item", 1)))
	var all_: float = st.cards[star].train
	run(all_ + 5.0)
	check("train: left alone, nothing happens", is_equal_approx(st.cards[star].train, all_))
	var house: int = st.cards.keys().filter(func(c): return st.cards[c].does == "house")[0]
	check("train: the safehouse came with the office", st.cards[house].own)
	var mentor := agent()
	var clerk2: Array = st.my_staff()
	check("train: the recruit goes onto a place of yours", onto(star, house))
	run(5.0)
	check("train: a recruit alone on it does not train, and the place makes nothing", is_equal_approx(st.cards[star].train, all_) and st.job_at(st.cards[house].stack) == "")
	check("train: an operative goes on with them as the trainer", onto(mentor, house))
	run(5.0)
	check("train: without the fee it still does not start", is_equal_approx(st.cards[star].train, all_))
	var had: int = st.purse().size()
	while st.purse().size() < rounds + 1:
		st._give("cash", 1, Defs.DESK)
		had = st.purse().size()
	for i in rounds:
		onto(st.purse().filter(func(c): return st.base(c) != house)[-1], house)
	run(all_ * 0.5)
	check("train: with all three it runs, and takes a while", st.cards[star].has("train") and st.cards[star].train < all_ and not st.can_go(mentor))
	run(all_ * 0.5 + 0.5)
	check("train: done: the fee is spent, both come off the place, the recruit can be sent out", not st.cards[star].has("train") and st.can_go(star) and st.can_go(mentor)
		and st.base(star) != house and st.base(mentor) != house and st.tale.get("trained", 0) == 1)
	# 费曼学习法和名声定副属性
	st.tale["trained"] = Defs.FEYNMAN_AT - 1
	var star2 := hire("talk", 1)
	st.cards[star2].train = Defs.TRAIN_TIME
	var fam: int = st._make("item", "tech")
	st.cards[fam].merge({"name": "@fame.progress", "sub": Defs.FAME_SUB, "mood": "calm", "fame": "calm", "worth": 1}, true)
	st._add_to_stack(fam, st._new_stack(st._own_spot("item")))
	var fey: int = st._give_method("feynman", Defs.DESK)
	st.cards[mentor].xp = 0
	var lvl: int = st.points(mentor)
	onto(star2, house)
	onto(mentor, house)
	st._give("cash", 2, Defs.DESK)
	onto(st.purse().filter(func(c): return st.base(c) != house)[-1], house)
	check("feynman: the method and a repute go onto the training", onto(fey, house) and onto(fam, house))
	run(Defs.TRAIN_TIME + 1.0)
	check("feynman: with it, training takes twice as long", st.cards[star2].has("train"))
	run(Defs.TRAIN_TIME + 1.0)
	check("feynman: the trainer gains experience", not st.cards[star2].has("train") and (int(st.cards[mentor].get("xp", 0)) > 0 or st.points(mentor) > lvl))
	check("feynman: the method and the repute are kept", st.cards.has(fey) and st.cards.has(fam))
	check("repute: trained beside one, the recruit's second skill is set", st.cards[star2].get("second", "") == "tech")
	st.cards[star2].icons = {"talk": Defs.SECOND_AT}
	st._level(star2)
	check("repute: and that is what grows at three", st.cards[star2].icons.get("tech", 0) == 1)
	var all_four := {}
	for key in Defs.MOODS:
		all_four[Defs.MOODS[key].icon] = true
		all_four[Defs.MOODS[key].fame] = true
	check("second: between moods and reputes, all four skills can be chosen", Defs.ICONS.keys().all(func(k): return all_four.has(k)))
	st._home(st.stacks[st.cards[house].stack].cards.slice(1))
	var star3 := hire("talk", 1)
	st.cards[star3].train = 0.01
	var md: int = st._give_mood("cold", Defs.DESK)
	onto(star3, house)
	onto(mentor, house)
	st._give("cash", 2, Defs.DESK)
	onto(st.purse().filter(func(c): return st.base(c) != house)[-1], house)
	check("second: a mood goes onto the training too", onto(md, house))
	run(1.0)
	check("second: it sets the second skill to what it carries, and is spent", st.cards[star3].get("second", "") == "force" and not st.cards.has(md))
	st._home(st.stacks[st.cards[house].stack].cards.slice(1))
	st.tale["trained"] = Defs.FEYNMAN_AT - 1
	st._remove_card(fey)
	st.cards[star2].train = 0.01
	onto(star2, house)
	onto(mentor, house)
	st._give("cash", 6, Defs.DESK)
	for cz2 in st.purse().filter(func(c): return st.base(c) != house).slice(0, 5):
		onto(cz2, house)
	run(1.0)
	check("feynman: it is given when the second operative is trained", st.cards.values().any(func(c): return c.get("method", "") == "feynman"))
	st._home(st.stacks[st.cards[house].stack].cards.slice(1))


func _dig() -> void:
	fresh()
	var a := agent()
	var t := -1
	for obj in st.seats(st.world.orgs[0]):
		if st.world.objs[obj].kind == "person" and not st.got.has(obj):
			var c: int = st._put(obj, Defs.BOARD.get_center())
			if st.open_slots(c).size() >= 2:
				t = c
				break
	var hollow: int = st.open_slots(t).size()
	var on_table: int = st.cards.size()
	var at: Vector2 = st.card_pos(a)
	st.cards[a].icons = {"talk": 1}
	st.cards[t].level = 5
	check("stack is contact: before he is stacked, the card says how far his points would reach", st.reach(t, [a]) == 1)
	onto(a, t)
	run(Defs.PROBE_TIME * 2.0)
	check("stack is contact: stacked without enough points, nothing happens, nothing is turned up", st.open_slots(t).size() == hollow and st.links.is_empty())
	st.intent(1, "take", a)
	st.intent(1, "move", at)
	st.intent(1, "drop", null)
	st.cards[t].level = 0
	st.intent(1, "link", [a, t, ""])
	check("link is from afar: a line starts and he stays where he is", st.links.size() == 1 and st.cards[a].stack != st.cards[t].stack)
	run(Defs.PROBE_TIME + 0.5)
	check("link: one point turns one “?” and brings out what is behind it", st.open_slots(t).size() == hollow - 1 and st.tale.get("dug", 0) == 1 and st.cards.size() >= on_table)
	check("link: his points spent, the line comes back", st.links.is_empty() and not st.cards[t].own)
	st.cards[a].icons = {"talk": 9}
	st.intent(1, "link", [a, t, ""])
	run(Defs.PROBE_TIME * hollow + 0.5)
	check("link: with points to spare, one line turns them all", st.open_slots(t).is_empty() and st.links.is_empty() and not st.cards[t].own)
	var friend := -1      # 一张和 a 之间有查明的线的卡：他认识的
	for obj in st.seats(st.world.orgs[0]):
		if st.world.objs[obj].kind == "person" and not st.got.has(obj) and not st.card_of.has(obj):
			friend = st._put(obj, Defs.BOARD.get_center())
			break
	check("price: a person costs one more than their organisation's level", friend != -1 and st.solid(friend) == int(st.world.objs[st.org_of(st.cards[friend].obj)].level) + Defs.PERSON_EXTRA)
	if friend != -1 and st.open_slots(friend).size() >= 2:
		var eid: int = st.world.next      # 直接记一条来往（不管他那一格满没满）
		st.world.next += 1
		st.world.edges[eid] = {"id": eid, "rel": "contact", "a": st.cards[a].obj, "b": st.cards[friend].obj, "attr": "", "hide": ""}
		st.world.adj[st.cards[a].obj].append(eid)
		st.world.adj[st.cards[friend].obj].append(eid)
		st.seen[eid] = true
		st.cards[a].icons = {"talk": 1}
		var many: int = st.open_slots(friend).size()
		st.intent(1, "link", [a, friend, ""])
		run(Defs.PROBE_TIME / Defs.KNOWS_SPEED * many + 1.0)
		check("knows: someone you run looks into a card they are tied to three times as fast, and one line turns it all", st.open_slots(friend).is_empty() and st.links.is_empty())
	var oc: int = st._put(st.world.orgs[1], Defs.BOARD.get_center())
	var seats_known: int = st.cards.size()
	st.cards[a].icons = {"talk": 1}
	check("link: an organisation cannot be stacked on", not onto(a, oc))
	st.intent(1, "link", [a, oc, ""])
	run(Defs.PROBE_TIME + 0.5)
	check("link: but a line to it turns up one of its seats", st.cards.size() > seats_known and not st.cards[oc].own)


# ---------------------------------------------------------------- 6、7 红边、来人

func _tells() -> void:
	fresh()
	for e in st.world.edges.values():      # 找一条接触：一头是第一家的人，另一头的人有任职
		if e.rel == "contact" and st.org_of(e.a) != -1 and not st.gone.has(e.a) and not st.gone.has(e.b) and not st.got.has(e.a):
			var job_edge := -1
			for e2 in st.world.adj[e.b]:
				if st.world.edges[e2].rel == "works":
					job_edge = e2
			if job_edge == -1:
				continue
			var who: int = st._put(e.a, Defs.BOARD.get_center())
			onto(hire("talk", 50), who)
			run(Defs.TAKE_TIME + 0.5)
			check("tells: someone you turned says which organisation the people they deal with belong to", st.cards[who].own and st.seen.has(job_edge)
				and st.card_of.has(st.org_of(e.b)))
			return


func _board() -> void:
	fresh()
	var acc: int = st.card_of[st.job.subject]
	var org: int = st.org_of(st.job.subject)
	check("board: every card sits under its organisation, which is on the board with it", st.card_of.has(org) and not st.cards[st.card_of[org]].own)
	st.intent(1, "open", st.card_of[org])
	check("board: click the organisation and its cards fold away", st._hidden(acc))
	st.intent(1, "open", st.card_of[org])
	check("board: click again and they come back", not st._hidden(acc))
	var was: Rect2 = st.board_rect()
	st.intent(1, "take", acc)
	st.intent(1, "move", Vector2(Defs.BOARD.position.x - 400.0, Defs.BOARD.position.y + 80.0))
	st.intent(1, "drop", null)
	check("board: put a card left of the board and the board grows to hold it", st.card_pos(acc).x < Defs.BOARD.position.x and st.board_rect().position.x < was.position.x
		and st.board_rect().end.x == was.end.x and st.board_rect().encloses(Rect2(st.card_pos(acc), Vector2(Defs.CARD_W, Defs.CARD_H))))
	st.intent(1, "take", acc)
	st.intent(1, "move", Defs.DESK + Vector2(40, 400))
	st.intent(1, "drop", null)
	check("board: their cards still cannot be put on your side", st.card_pos(acc).x + Defs.CARD_W * 0.5 < Defs.BOARD.end.x)
	var n := 0      # 板子满了自己长
	for obj in st.world.objs:
		if st.world.objs[obj].kind != "org" and not st.card_of.has(obj) and not st.gone.has(obj) and n < 40:
			st._put(obj, Defs.BOARD.get_center())
			n += 1
	var all: Array = st.cards.keys().filter(func(c): return not st.cards[c].own and st.cards[c].obj != -1 and st.cards[c].type != "job")
	check("board: it grows when it fills up, and nothing overlaps or leaves it", st.board_rect().get_area() > Defs.BOARD.get_area()
		and all.all(func(c): return st.board_rect().grow(1.0).encloses(Rect2(st.card_pos(c), Vector2(Defs.CARD_W, Defs.CARD_H))))
		and all.all(func(c): return all.all(func(d): return c == d or st.card_pos(c).distance_to(st.card_pos(d)) > 10.0)))
	# 你这边新来的卡挨着你自己摆的同一种
	fresh()
	var pile: int = st.purse()[0]
	st.intent(1, "take", st.base(pile))
	st.intent(1, "move", Defs.DESK + Vector2(700, 900))
	st.intent(1, "drop", null)
	var spot: Vector2 = st.card_pos(st.base(pile))
	st._give("item", 1, Vector2.ZERO, "tech")
	var first: int = st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.cards[c].own)[-1]
	st.intent(1, "take", first)
	st.intent(1, "move", Defs.DESK + Vector2(300, 1100))
	st.intent(1, "drop", null)
	st._give("item", 1, Vector2.ZERO, "talk")
	var second: int = st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.cards[c].own)[-1]
	check("desk: new cash joins the pile where you put it", st._give("cash", 1, Vector2.ZERO) == null and st.purse().all(func(c): return st.card_pos(st.base(c)) == spot))
	check("desk: a new thing lands next to the things you placed", st.card_pos(second).distance_to(st.card_pos(first)) < Defs.DESK_STEP.length() * 1.5)


func _intro() -> void:
	st = State.new(7)
	var man: int = st.stranger
	var a: int = st.my_people()[0]
	check("opening: it starts with a stranger, no commission, no cash, no office", st.stage == -1 and st.cards.has(man) and st.job.is_empty() and st.purse().is_empty()
		and st.takeable(man) and st.price(man) == 1 and st.hub == -1 and st.cards.size() == 3)
	run(3.0)
	check("opening: nothing arrives until they have met", st.job.is_empty() and not st.cards.values().any(func(c): return c.type == "job"))
	onto(a, man)
	run(Defs.TAKE_TIME + 0.5)
	check("opening: meet him and he dies; nothing is handed over", st.stage == 0 and st.cards.has(man) and st.cards[man].has("dead") and not st.cards[man].own and not st.takeable(man)
		and st.purse().is_empty() and st.my_people().size() == 1 and st.tale.get("taken", 0) == 0 and not st.card_of.has(st.hub))
	check("opening: his death is the first case, and his card can be looked into", not st.job.is_empty() and st.job.subject == st.cards[man].obj and st.open_slots(man).size() == 1
		and st.card_pos(man).x < Defs.BOARD.end.x)
	st.intent(1, "link", [a, man, st.open_slots(man)[0]])
	run(Defs.PROBE_TIME + 0.5)
	var oc: int = st.card_of.get(st.hub, -1)
	check("opening: a thread to him brings out the office he worked for", oc != -1 and not st.cards[oc].own and st.answers().has(oc))
	onto(oc, st.job.card)
	check("opening: the office closes the case and turns up the retainer; it is not counted as a commission", st.job.is_empty() and st.purse().size() == Defs.CASE_CASH and st.jobs_done == 0 and st.picks.is_empty())
	run(Defs.JOB_GAP + 3.0)
	check("opening: no outside commission until the office is yours", st.job.is_empty() and st.stage == 0)
	for i in 2:
		st.intent(1, "link", [a, oc, st.open_slots(oc)[0]])
		run(Defs.PROBE_TIME + 0.5)
	var den: int = st.cards.keys().filter(func(c): return st.cards[c].does == "house")[0] if st.cards.values().any(func(c): return c.does == "house") else -1
	var clerk: int = st.cards.keys().filter(func(c): return st.cards[c].sub == Defs.CLERK)[0] if st.cards.values().any(func(c): return c.sub == Defs.CLERK) else -1
	check("opening: threads to the office turn up its two positions, one at a time", den != -1 and clerk != -1 and not st.cards[den].own and not st.cards[clerk].own and st.open_slots(oc).is_empty())
	check("opening: one operative and the retainer are enough for both", st.price(den) + st.price(clerk) - 1 <= Defs.CASE_CASH)
	onto(a, clerk)
	for i in st.price(clerk) - 1:
		onto(st.purse()[-1], clerk)
	run(Defs.TAKE_TIME + 0.5)
	check("opening: the clerk is won over and the office is not yet yours", st.cards[clerk].own and not st.cards[oc].own and st.stage == 0)
	onto(a, den)
	for i in st.price(den):
		onto(st.purse().filter(func(c): return st.base(c) != den)[-1], den)
	run(Defs.TAKE_TIME + 0.5)
	check("opening: with the safehouse too, every position is yours and so is the office", st.cards[den].own and st.cards[oc].own and st.stage == 1 and st.card_pos(oc).x > Defs.BOARD.end.x)
	check("opening: only now the first outside commission arrives, with the starting cash", not st.job.is_empty() and Defs.ACCOUNTS.has(st.world.objs[st.job.subject].sub)
		and st.purse().size() >= Defs.START_CASH and st.my_people().size() == 1 and st.boxed.get(clerk, -1) == st.hub)


func _red() -> void:
	fresh()
	var t := outside("person", 1)
	var a := agent()
	st.cards[a].icons = {"talk": 9}
	onto(a, t)
	onto(thing("force"), t)
	run(Defs.TAKE_TIME + 0.5)
	check("6 red: not needed, not used, no thread", st.cards[t].own and st.hunts.is_empty() and st.cards.values().any(func(c): return c.icon == "force" and c.own and c.obj == -1))
	# 只认同一种属性：声望 1 + 一件技术的东西，不相加；武力另算一列，现金哪一列都能补
	st.cards[a].icons = {"talk": 1}
	var t2 := outside("person", 1)
	var gun: int = st.cards.keys().filter(func(c): return st.cards[c].icon == "force" and st.cards[c].own)[0]
	var boxer := hire("force", 1)
	var mk := method("kill")
	check("method: without one, force does nothing to a person", st.power(t2, [a, gun]) == [1, 0])
	check("method: the stack needs force in it, a person who has it or a weapon", st.method_for(t2, [a, mk]) == -1 and st.method_for(t2, [a, gun, mk]) == mk and st.method_for(t2, [boxer, mk]) == mk
		and st.method_for(t2, [gun, mk]) == -1)
	check("3 one kind: standing and a weapon do not add up", st.power(t2, [a, gun, mk]) == [1, Defs.THING_PTS])
	check("3 one kind: cash tops up either column", st.power(t2, [a, gun, mk, coin()]) == [2, Defs.THING_PTS + 1])
	st._drop_card(boxer)
	st.cards[a].icons = {"force": 9}
	onto(a, t2)
	onto(method("abduct"), t2)
	run(Defs.TAKE_TIME + 0.5)
	check("method: it is not used up, and goes back where it was", st.cards.has(method("abduct")) and st.stacks[st.cards[method("abduct")].stack].cards.size() == 1)
	check("6 red: used outside, someone comes for whoever used it", st.cards[t2].own and st.hunts.size() == 1 and st.hunts.values()[0].tied == a)
	var org1: int = st.world.orgs[1]
	var h: int = st.hunts.keys()[0]
	check("7 hunt: he has a price like anyone else, and carries as much as his organisation's level", st.takeable(h) and st.solid(h) == int(st.world.objs[org1].level) + Defs.HUNT_EXTRA
		and st.points(h) == int(st.world.objs[org1].level))
	st._rope(org1, a)
	check("6 red: a second time makes the same man stronger", st.hunts.size() == 1 and st.solid(h) == int(st.world.objs[org1].level) + Defs.HUNT_EXTRA + 1 and st.points(h) == int(st.world.objs[org1].level) + 1)
	run(Defs.HUNT_TIME + 0.5)
	check("7 strike: as much force as he has, and he leaves with nothing", st.cards[a].own and st.tale.get("repelled", 0) == 1 and not st.cards.has(h))
	for k in st.hunts.keys():
		st._call_off(k)
	# 来杀的
	var b := hire("talk", 1)
	st._send(org1, b)
	h = st.hunts.keys()[0]
	st.cards[h].icons = {"force": 2}
	onto(gun, b)
	run(Defs.HUNT_TIME + 0.5)
	check("7 strike: a weapon stacked on them is defence", st.cards.has(b) and st.cards[b].own and st.tale.get("repelled", 0) == 2)
	for k in st.hunts.keys():
		st._call_off(k)
	st._send(org1, b)
	h = st.hunts.keys()[0]
	st.cards[h].icons = {"force": 5}
	run(Defs.HUNT_TIME + 0.5)
	check("7 strike: one who carries force kills", not st.cards.has(b) and st.tale.get("killed", 0) == 1)
	for k in st.hunts.keys():
		st._call_off(k)
	# 来策反的、来查账的
	var tz1 := hire("talk", 1)
	var oz1: int = st.world.orgs[1]
	if st.cards[tz1].obj != -1:
		st._send(oz1, tz1)
		var hz1: int = st.hunts.keys()[0]
		st.cards[hz1].icons = {"talk": 2}
		run(float(Defs.HUNT[int(st.world.objs[oz1].level)][1]) + 0.5)
		check("7 turn: one who carries standing turns them: yours no more, back on the board, still there", st.cards.has(tz1) and not st.cards[tz1].own and not st.cards[tz1].has("hostage") and st.tale.get("turned", 0) == 1)
		for k in st.hunts.keys():
			st._call_off(k)
	var tz2 := hire("plot", 1)
	for i in 3:
		coin()
	var cleanz: int = st.purse().size()
	st._send(oz1, tz2)
	var hz2: int = st.hunts.keys()[0]
	st.cards[hz2].icons = {"tech": 2}
	run(float(Defs.HUNT[int(st.world.objs[oz1].level)][1]) + 0.5)
	check("7 freeze: one who carries tech touches nobody; your cash turns traced", st.cards.has(tz2) and st.cards[tz2].own and st.purse().size() == cleanz - 2
		and st.cards.values().filter(func(x): return x.has("marked")).size() >= 2)
	for k in st.hunts.keys():
		st._call_off(k)
	for x in st.cards.keys().filter(func(x): return st.cards[x].has("marked")):
		st._remove_card(x)
	# 反制的卡、爆破、狙击、敌对
	var tz3 := hire("plot", 1)
	var fake: int = st._make("item", "plot")
	st.cards[fake].sub = Defs.DECOYS.tech
	st._add_to_stack(fake, st._new_stack(Defs.DESK))
	var cleanz3: int = st.purse().size()
	st._send(oz1, tz3)
	var hz3: int = st.hunts.keys()[0]
	st.cards[hz3].icons = {"tech": 2}
	run(float(Defs.HUNT[int(st.world.objs[oz1].level)][1]) + 0.5)
	check("decoy: an auditor takes the decoy account and leaves your cash alone", not st.cards.has(fake) and st.purse().size() == cleanz3 and st.tale.get("decoyed", 0) == 1)
	st.cards[tz3].erase("staff")
	var other := hire("tech", 1)
	st.cards[other].erase("staff")
	var dbl: int = st._pay_card({"what": "double", "n": 1})
	st.cards[dbl].own = true
	st._add_to_stack(dbl, st._new_stack(Defs.DESK))
	check("double: fresh from the reward it is tied to nobody", st.double_of(tz3) == -1 and not st.my_people().has(dbl))
	onto(dbl, tz3)
	check("double: stacked onto an operative of yours it is tied to them; it draws no cover fee", st.double_of(tz3) == dbl and not st.my_people().has(dbl) and st.cards[dbl].stack != st.cards[tz3].stack)
	var dbl2: int = st._pay_card({"what": "double", "n": 1})
	st.cards[dbl2].own = true
	st._add_to_stack(dbl2, st._new_stack(Defs.DESK))
	onto(dbl2, tz3)
	check("double: one each", int(st.cards[dbl2].double) == -1)
	st._remove_card(dbl2)
	st.stage = 4
	var seen_pay := {}
	for i in 40:
		for k in Defs.PAY_LATE:
			if st.stage >= int(k.from):
				var pc: int = st._pay_card(k)
				seen_pay[str(k.what) + str(k.get("does", k.get("key", k.get("method", ""))))] = st.cards.has(pc)
				if st.cards[pc].stack == 0 and st.cards[pc].sub == "假账户":
					st._add_to_stack(pc, st._new_stack(st._desk_spot()))
					st._remove_card(pc)
	check("pay: the later rewards are a traced pile, dear goods, quiet arms, a decoy account and a double", seen_pay.size() >= 8)
	for x in st.cards.keys().filter(func(x): return not st.cards[x].own and st.cards[x].stack == 0 if st.cards[x].has("stack") else false):
		st._remove_card(x)
	st._send(oz1, other)
	var hz7: int = st.hunts.keys()[0]
	st.cards[hz7].icons = {"force": 9}
	run(float(Defs.HUNT[int(st.world.objs[oz1].level)][1]) + 0.5)
	check("double: it stands in only for its own principal", not st.cards.has(other) and st.cards.has(dbl))
	for k in st.hunts.keys():
		st._call_off(k)
	st._send(oz1, tz3)
	var hz4: int = st.hunts.keys()[0]
	st.cards[hz4].icons = {"force": 9}
	run(float(Defs.HUNT[int(st.world.objs[oz1].level)][1]) + 0.5)
	check("double: a killer kills the double, not the one he came for", st.cards.has(tz3) and not st.cards.has(dbl))
	for k in st.hunts.keys():
		st._call_off(k)
	var bombed := outside("place", 1)
	if bombed != -1:
		st.cards[bombed].own = true
		st.cards[bombed].does = "yard"
		st.got[st.cards[bombed].obj] = true
		st._to(st.cards[bombed].stack, st._desk_spot())
		var wk := hire("tech", 1)
		st.cards[wk].erase("staff")
		onto(wk, bombed)
		check("idle: a place works while nobody is after it", st.job_at(st.cards[bombed].stack) == "yard")
		st._send(oz1, bombed)
		var hz5: int = st.hunts.keys().filter(func(k): return st.hunts[k].tied == bombed)[0]
		check("idle: a place somebody is after stops working", st.job_at(st.cards[bombed].stack) == "")
		st.cards[hz5].sub = Defs.BOMBER
		st.cards[hz5].icons = {"force": 9}
		run(float(Defs.HUNT[int(st.world.objs[oz1].level)][1]) + 0.5)
		check("bomb: a bomber does not take the place back, it is gone; the person in it lives", not st.cards.has(bombed) and st.cards.has(wk))
		for k in st.hunts.keys():
			st._call_off(k)
	var hideout := outside("place", 1)
	var tz6 := hire("plot", 1)
	st.cards[tz6].icons = {"force": 50}
	st._send(oz1, tz6)
	var hz6: int = st.hunts.keys()[0]
	st.cards[hz6].sub = Defs.SNIPER
	st.cards[hz6].icons = {"force": 1}
	var t0: float = st.hunts[hz6].left
	run(4.0)
	var open_air: float = t0 - st.hunts[hz6].left
	if hideout != -1:
		st.cards[hideout].own = true
		st.cards[hideout].does = "yard"
		st.got[st.cards[hideout].obj] = true
		st._to(st.cards[hideout].stack, st._desk_spot())
		st.cards[tz6].erase("staff")
		onto(tz6, hideout)
		t0 = st.hunts[hz6].left
		run(4.0)
		check("sniper: hidden in a place of yours, his clock runs slow", st.base(tz6) == hideout and t0 - st.hunts[hz6].left < open_air * 0.5)
		st._home([tz6])
	run(st.hunts[hz6].left + 0.5)
	check("sniper: force does not hold him off", not st.cards.has(tz6))
	for k in st.hunts.keys():
		st._call_off(k)
	var foe := hire("plot", 1)
	st.cards[foe].own = false
	st.cards[foe].foe = true
	var fa := hire("talk", 1)
	st.cards[fa].erase("staff")
	st.cards[fa].icons = {"talk": 50}
	check("foe: nothing you say reaches a hostile person", st.power(foe, [fa])[0] == 0 and st.power(foe, [fa, coin()])[0] == 0)
	var ab: int = st._give_method("abduct", Vector2.ZERO)
	var kl: int = st._give_method("kill", Vector2.ZERO)
	st.cards[fa].icons = {"force": 50}
	check("foe: they cannot be held, only removed", st.method_for(foe, [fa, ab]) == -1 and st.method_for(foe, [fa, kl]) == kl and st.power(foe, [fa, kl])[1] >= 50)
	st._remove_card(ab)
	st._remove_card(kl)
	# 黑市的货
	st.stage = 4
	st._stock()
	var shelf := func() -> Array: return st.cards.keys().filter(func(x): return st.cards[x].has("offer"))
	check("shop: the black market lays out goods for cash", shelf.call().size() == Defs.OFFER_BASE and shelf.call().all(func(x): return not st.cards[x].own and st.wants(x).any == ["cash"]))
	var good: int = shelf.call()[0]
	var buyer := hire("talk", 1)
	st.cards[buyer].erase("staff")
	st.cards[buyer].icons = {"talk": 50}
	onto(buyer, good)
	run(Defs.TAKE_TIME + 0.5)
	check("shop: skill buys nothing there", not st.cards[good].own)
	st._home([buyer])
	var cost: int = st.price(good)
	var before: int = st.purse().size() + cost
	onto(buyer, good)
	for i in cost:
		onto(coin(), good)
	run(Defs.TAKE_TIME + 0.5)
	check("shop: an operative with the price in cash buys it; it is yours", st.cards.has(good) and st.cards[good].own and not st.cards[good].has("offer") and st.tale.get("shopped", 0) == 1 and st.base(buyer) != good)
	var wing := outside("place", -1)
	if wing != -1:
		st.cards[wing].own = true
		st.cards[wing].does = Defs.OFFER_MORE[0]
	st._stock()
	check("shop: a new lot every sweep; a place that brings goods in makes the shelf longer", shelf.call().size() == Defs.OFFER_BASE + (1 if wing != -1 else 0) and not shelf.call().has(good))
	var kinds := {}
	for r in Defs.OFFERS:
		var oc: int = st._pay_card(r)
		kinds[r.what] = true
		if r.what != "place":
			st._add_to_stack(oc, st._new_stack(st._desk_spot()))
			st._remove_card(oc)
		if r.what == "place":
			st.cards[oc].own = true
			st._add_to_stack(oc, st._new_stack(st._own_spot("place")))
			var w2 := hire("tech", 1)
			st.cards[w2].erase("staff")
			if r.does == "yard":
				onto(w2, oc)
				check("shop: a place bought there works like any other", st.job_at(st.cards[oc].stack) == "yard")
				st._home([w2])
	check("shop: places, methods, prospects, arms and contraband are all on the list", ["place", "method", "talent", "thing", "made", "force"].all(func(k): return kinds.has(k)))
	var blood: int = st._pay_card({"what": "thing", "key": "plasma", "sub": "血浆"})
	st._add_to_stack(blood, st._new_stack(st._own_spot("item")))
	var mkz: int = st.cards.keys().filter(func(x): return st.cards[x].does == "market")[0]
	var purse_b: int = st.purse().size()
	check("plasma: it carries no skill at all", not Defs.ICONS.keys().any(func(k): return st.carries(blood).has(k)))
	onto(blood, mkz)
	run(6.0)
	check("plasma: it is there to be sold, for what it is worth", not st.cards.has(blood) and st.purse().size() == purse_b + int(Defs.WORTH["血浆"]))
	for row2 in [{"what": "thing", "key": "organ", "sub": "器官", "price": 2}, {"what": "force", "n": 1, "price": 2}]:
		var g2: int = st._pay_card(row2)
		st.cards[g2].own = false
		st.cards[g2].offer = true
		st.cards[g2].level = 1
		st._add_to_stack(g2, st._new_stack(st._desk_spot()))
		var b2 := hire("talk", 1)
		st.cards[b2].erase("staff")
		var red2: bool = st.watched(g2)
		var had_hunts: Array = st.hunts.keys()
		onto(b2, g2)
		onto(coin(), g2)
		onto(coin(), g2)
		run(Defs.TAKE_TIME + 0.5)
		check("illicit: buying %s off the shelf exposes nobody" % row2.what, st.cards[g2].own and not red2 and not st.cards[b2].has("hot"))
		st.cards[b2].erase("hot")
		for hz in st.hunts.keys():
			if not had_hunts.has(hz):
				st._call_off(hz)
				st.hunts.erase(hz)
	# 经验和升级
	var ag := hire("talk", 1)
	st.cards[ag].erase("staff")
	st.cards[ag].icons = {"talk": 2}
	st.cards[ag].xp = 0
	st._xp(ag, 3)
	check("xp: experience piles up; not enough, no level", st.cards[ag].icons == {"talk": 2} and int(st.cards[ag].xp) == 3 and st.xp_need(ag) == 2 * Defs.XP_STEP)
	st._xp(ag, 1)
	check("xp: enough, and the one thing they do goes up", st.cards[ag].icons == {"talk": 3} and int(st.cards[ag].xp) == 0)
	st._xp(ag, st.xp_need(ag))
	check("xp: at three, the next level is a second skill", st.cards[ag].icons.size() == 2 and int(st.cards[ag].icons.talk) == 3 and st.points(ag) == 4)
	for i in 6:
		st._xp(ag, st.xp_need(ag))
	check("xp: never more than two skills", st.cards[ag].icons.size() == Defs.SKILLS_MAX and st.points(ag) == 10)
	check("xp: it is written on the card's detail", str(st._lines(ag)).contains("note.xp"))
	st._drop_card(ag)
	# 氛围和名声
	for x in st.cards.keys().filter(func(k): return st.cards[k].has("mood")):
		st._remove_card(x)
	for pk in ["path_cold", "path_calm", "path_charm"]:
		st.tale[pk] = 0
	var moods := func(key: String) -> Array: return st.cards.keys().filter(func(k): return st.cards[k].get("mood", "") == key and st.cards[k].has("left"))
	var fames := func(key: String) -> Array: return st.cards.keys().filter(func(k): return st.cards[k].get("fame", "") == key and st.cards[k].own)
	st.tale["path_cold"] = 3
	st._vice(Vector2.ZERO)
	check("mood: enough contraband through the black market leaves one Coldness, worth one force", moods.call("cold").size() == 1 and int(st.carries(moods.call("cold")[0]).get("force", 0)) == 1 and not st.stays(moods.call("cold")[0]))
	run(Defs.MOOD_LIFE + 1.0)
	check("mood: it fades with time", moods.call("cold").is_empty())
	var mate := hire("talk", 1)
	st.tale["path_cold"] = 1
	st._purge(mate)
	check("mood: doing away with one of your own leaves Coldness too", moods.call("cold").size() == 1)
	st._give_mood("cold", Vector2.ZERO)
	st._give_mood("cold", Vector2.ZERO)
	run(0.5)
	check("mood: three of a kind fuse into Infamy: one point of talk, never spent", moods.call("cold").is_empty() and fames.call("cold").size() == 1 and int(st.carries(fames.call("cold")[0]).get("talk", 0)) == 1 and st.stays(fames.call("cold")[0]))
	run(Defs.MOOD_LIFE + 1.0)
	check("mood: Infamy does not fade", fames.call("cold").size() == 1)
	for key in Defs.MOODS:
		var mc2: int = st._give_mood(key, Vector2.ZERO)
		check("mood: %s carries one %s" % [key, Defs.MOODS[key].icon], int(st.carries(mc2).get(Defs.MOODS[key].icon, 0)) == 1)
		st._give_mood(key, Vector2.ZERO)
		st._give_mood(key, Vector2.ZERO)
		run(0.5)
		var fz: Array = st.cards.keys().filter(func(k): return st.cards[k].get("fame", "") == key and st.cards[k].name == "@fame." + str(Defs.MOODS[key].into))
		check("mood: three %s make %s, one %s" % [key, Defs.MOODS[key].into, Defs.MOODS[key].fame], fz.size() >= 1 and int(st.carries(fz[0]).get(Defs.MOODS[key].fame, 0)) == 1)
		if key != "cold":
			st._remove_card(fz[0])
	for x in st.cards.keys().filter(func(k): return st.cards[k].has("mood")):
		st._remove_card(x)
	for pk in ["path_cold", "path_calm", "path_charm"]:
		st.tale[pk] = 0
	st.tale["path_calm"] = 1
	st._deed("learn", Vector2.ZERO)
	check("path: learning a method leaves Detachment", moods.call("calm").size() == 1 and moods.call("charm").is_empty())
	check("path: it is a chance that grows with what has piled up, never a fixed count", Defs.mood_odds(0) == 0.0 and Defs.mood_odds(1) < Defs.mood_odds(3) and Defs.mood_odds(3) < 1.0 and Defs.mood_odds(4) == 1.0)
	st.tale["path_charm"] = 1
	st._deed("rescue", Vector2.ZERO)
	check("path: bringing back one of your own leaves Allure", moods.call("charm").size() == 1)
	for x in st.cards.keys().filter(func(k): return st.cards[k].has("left")):
		st._remove_card(x)
	st._give_mood("cold", Vector2.ZERO)
	st._give_mood("cold", Vector2.ZERO)
	st._give_mood("cold", Vector2.ZERO)
	run(0.5)
	var den2: int = st._pay_card({"what": "place", "does": "cook", "sub": "制毒间"})
	st.cards[den2].own = false
	st.cards[den2].offer = true
	st.cards[den2].fame = "cold"
	st.cards[den2].level = 1
	st._add_to_stack(den2, st._new_stack(st._desk_spot()))
	var b3 := hire("talk", 1)
	st.cards[b3].erase("staff")
	onto(b3, den2)
	onto(coin(), den2)
	onto(coin(), den2)
	run(Defs.TAKE_TIME + 0.5)
	check("mood: an outlaw place cannot be bought without Infamy", not st.cards[den2].own)
	check("mood: Infamy goes onto the deal", onto(fames.call("cold")[0], den2))
	run(Defs.TAKE_TIME + 0.5)
	check("mood: with Infamy it is bought, and Infamy is kept", st.cards[den2].own and fames.call("cold").size() >= 1)
	# 不法的人：说服要带冷酷
	var crook := outside("person")
	var crook_org: int = st.org_of(st.cards[crook].obj)
	var was_sub: String = st.world.objs[crook_org].sub
	st.world.objs[crook_org].sub = Defs.OUTLAW[0]
	var talker := hire("talk", 1)
	st.cards[talker].erase("staff")
	st.cards[talker].icons = {"talk": 30}
	check("outlaw: persuasion alone does not count on an outlaw", st.outlaw(crook) and not st.accepts(crook, [talker]).has("talk") and st.power(crook, [talker])[0] == 0)
	check("outlaw: with Coldness carried, it does", st.accepts(crook, [talker, fames.call("cold")[0]]).has("talk") and st.power(crook, [talker, fames.call("cold")[0]])[0] >= 30 and st.helps(crook, fames.call("cold")[0], [talker]))
	st.world.objs[crook_org].sub = "bank"
	check("outlaw: anyone else is persuaded as before", not st.outlaw(crook) and st.accepts(crook, [talker]).has("talk"))
	st.world.objs[crook_org].sub = was_sub
	check("repute: Progress and Prestige each open a kind of goods", Defs.OFFERS.any(func(r): return r.get("fame", "") == "calm") and Defs.OFFERS.any(func(r): return r.get("fame", "") == "charm"))
	st._drop_card(talker)
	# 医院收货
	st.cards[den2].does = "pharmacy"
	var blood3: int = st._pay_card({"what": "thing", "key": "plasma", "sub": "血浆"})
	st.cards[blood3].own = true
	st._add_to_stack(blood3, st._new_stack(st._own_spot("item")))
	var purse_c: int = st.purse().size()
	var vice_c: int = int(st.tale.get("deed_vice", 0))
	onto(blood3, den2)
	run(6.0)
	check("clinic: your pharmacy takes plasma for less than the market, and it is no black-market deal", not st.cards.has(blood3) and st.purse().size() == purse_c + int(Defs.WORTH["血浆"]) - Defs.CLINIC_LESS and int(st.tale.get("deed_vice", 0)) == vice_c and int(st.tale.get("deed_heal", 0)) >= 1)
	for fq in fames.call("cold"):
		st._remove_card(fq)
	var blood2: int = st._pay_card({"what": "thing", "key": "plasma", "sub": "血浆"})
	st._add_to_stack(blood2, st._new_stack(st._own_spot("item")))
	st.cards[blood2].own = true
	for x in st.cards.keys().filter(func(k): return st.cards[k].has("asks")):
		st._remove_card(x)
	for x in st.cards.keys().filter(func(k): return st.cards[k].type == "item" and Defs.WORTH.has(st.cards[k].sub) and k != blood2):
		st._remove_card(x)
	st._orders([])
	var slips: Array = st.cards.keys().filter(func(k): return st.cards[k].has("asks"))
	check("order: a buy order hangs by the black market, for a thing on the table", slips.size() == Defs.ORDERS and st.cards[slips[0]].asks == "血浆")
	var gunx: int = st._pay_card({"what": "force", "n": 1})
	st.cards[gunx].own = true
	st._add_to_stack(gunx, st._new_stack(st._own_spot("item")))
	check("order: it takes only what it names", not st.fits([gunx], st.cards[slips[0]].stack) and st.fits([blood2], st.cards[slips[0]].stack))
	var purse_o: int = st.purse().size()
	onto(blood2, slips[0])
	run(6.0)
	check("order: it pays more than the market, then it is gone", not st.cards.has(blood2) and not st.cards.has(slips[0]) and st.purse().size() == purse_o + int(Defs.WORTH["血浆"]) + Defs.ORDER_MORE)
	st._remove_card(gunx)
	for x in shelf.call():
		st._remove_card(x)
	for hq9 in st.hunts.keys():
		st._call_off(hq9)
		st.hunts.erase(hq9)
	for cq9 in st.cards.keys():
		st.cards[cq9].erase("hot")
	# 来绑的
	var c := hire("talk", 1)
	st._send(org1, c)
	h = st.hunts.keys()[0]
	st.cards[h].icons = {"plot": 2}
	run(Defs.HUNT_TIME + 0.5)
	check("7 abduct: one who carries intrigue takes them away, stacked on his card", st.cards.has(c) and not st.cards[c].own and st.cards[c].stack == st.cards[h].stack and st.hunts[h].hold)
	st.intent(1, "take", c)
	check("7 abduct: they cannot be dragged off", st.stacks[st.cards[c].stack].holder == 0 and st.cards[c].stack == st.cards[h].stack)
	check("7 abduct: cash alone cannot be stacked on", not onto(coin(), h))
	var need: int = st.price(h)
	var payer := hire("tech", 1)
	onto(payer, h)
	for i in need:
		onto(coin(), h)
	run(Defs.TAKE_TIME + 0.5)
	check("7 abduct: cash carried by someone is the ransom", st.cards[c].own and st.tale.get("freed", 0) == 1 and st.card_pos(c).x > Defs.BOARD.end.x)
	for k in st.hunts.keys():
		st._call_off(k)
	st._send(org1, c)
	h = st.hunts.keys()[0]
	st.cards[h].icons = {"plot": 2}
	run(Defs.HUNT_TIME + 0.5)
	onto(hire("force", 20), h)
	onto(method("abduct"), h)
	run(Defs.TAKE_TIME + 0.5)
	check("7 abduct: force, with a method, takes them back", st.cards[c].own and st.tale.get("freed", 0) == 2)
	for k in st.hunts.keys():
		st._call_off(k)
	st._send(org1, c)
	h = st.hunts.keys()[0]
	st.cards[h].icons = {"plot": 2}
	run(Defs.HUNT_TIME + Defs.RANSOM_TIME + 1.0)
	check("7 abduct: nobody comes, and they die", not st.cards.has(c) and not st.cards.has(h))
	for k in st.hunts.keys():
		st._call_off(k)
	# 派他来的人归你了，他收手
	var d := hire("talk", 1)
	st._send(org1, d)
	h = st.hunts.keys()[0]
	var boss: int = st.hunts[h].boss
	if boss != -1:
		var bc: int = st.card_of[boss] if st.card_of.has(boss) else st._put(boss, Defs.BOARD.get_center())
		onto(hire("talk", 50), bc)
		run(Defs.TAKE_TIME + 0.5)
		check("7 call off: bring whoever sent him under control and he stands down", st.cards[bc].own and not st.cards.has(h) and st.tale.get("stood_down", 0) == 1 and st.cards[d].own)
	for k in st.hunts.keys():
		st._call_off(k)
	# 强夺来的地方，他们来夺回去
	var p := outside("place", 1)
	onto(hire("force", 50), p)
	run(Defs.TAKE_TIME + 0.5)
	check("6 red: a place taken by force is what they come for", st.cards[p].own and st.hunts.size() == 1 and st.hunts.values()[0].tied == p)
	run(Defs.HUNT_TIME + 0.5)
	check("7 strike: an unguarded place goes back to them", not st.cards[p].own and st.takeable(p) and st.card_pos(p).x < Defs.BOARD.end.x)
	check("7 chase: then they look into something else you took from them", st.hunts.size() == 1 and st.mine(st.hunts.values()[0].tied) and st.org_of(st.cards[st.hunts.values()[0].tied].obj) == org1)


# ---------------------------------------------------------------- 8 发薪

func _pay() -> void:
	fresh()
	var a := agent()
	st.cards[a].icons = {"talk": 2}
	var b := hire("talk", 3)
	st._use(st.purse(), Vector2.ZERO)
	for i in 3:
		coin()
	st.pay_left = 0.2
	run(0.5)
	var hot: Array = st.my_people().filter(func(p): return st.cards[p].has("hot"))
	check("8 sweep: cover costs as many cash as the operative has points; whoever cannot be covered is exposed", hot.size() == 1 and st.purse().size() == (1 if hot[0] == b else 0))
	check("8 sweep: someone comes for the exposed one", st.hunts.size() >= 1 and st.hunts.values().all(func(h): return h.tied == hot[0]))
	check("8 sweep: exposed, they still act", st.can_go(hot[0]) and st.snapshot().ex[hot[0]].get("watch", false))
	# 蛰伏：叠到安全屋上，过一阵换个名字出来，来的人扑空
	var den: int = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].does == "house")[0]
	var old: String = st.cards[hot[0]].name
	check("lie low: an exposed operative goes on the safehouse", onto(hot[0], den))
	run(Defs.LAY_TIME + 0.5)
	check("lie low: out under a new name, no longer exposed, nobody after them", not st.cards[hot[0]].has("hot") and st.cards[hot[0]].name != old and st.hunts.is_empty() and st.base(hot[0]) == hot[0])
	# 没付掩护费不是唯一的来源：还暴露着、没人在查的，下次清查再派人来
	st.cards[b].hot = true
	for i in 9:
		coin()
	st.pay_left = 0.2
	run(0.5)
	check("8 sweep: still exposed and nobody looking: they send someone again", st.hunts.values().any(func(h): return h.tied == b))
	for k in st.hunts.keys():
		st._call_off(k)
	# 追查顺着线走：特工 → 事务所；查到事务所就输
	fresh()
	trail = true
	a = agent()
	var org1: int = st.world.orgs[1]
	var office: int = st.card_of[st.hub]
	check("trail: above an operative is the office; above the office, nothing", st.upline(a) == office and st.upline(office) == -1)
	var c := hire("talk", 1)
	st._send(org1, c)
	st.cards[st.hunts.keys()[0]].icons = {"force": 5}
	run(float(Defs.HUNT[int(st.world.objs[org1].level)][1]) + 0.5)
	check("trail: they got the operative, and now look into the office", not st.cards.has(c) and st.hunts.values().any(func(h): return h.tied == office) and st.cards[office].has("hot") and st.result == "")
	var guard := hire("force", 9)
	st.cards[guard].staff = true
	st.boxed[guard] = st.hub
	run(float(Defs.HUNT[int(st.world.objs[org1].level)][1]) + 0.5)
	check("trail: hands with force inside the office hold it, and the trail goes cold", st.result == "" and not st.cards[office].has("hot") and st.hunts.is_empty())
	st.boxed.erase(guard)
	st._send(org1, office)
	run(float(Defs.HUNT[int(st.world.objs[org1].level)][1]) + 0.5)
	check("trail: they reach an unguarded office and you lose", st.result == "lose")
	trail = false
	# 拉线管组织：线留着，清查时出钱；有的出被追踪的现金
	fresh()
	a = agent()
	var o: int = st.world.orgs[0]
	for m in st.seats(o):
		st.got[m] = true
	var oc: int = st._put(o, Defs.DESK)
	st.cards[oc].own = true
	check("manage: an organisation nobody runs says so", st._lines(oc).contains("@note.unmanaged"))
	st.intent(1, "link", [a, oc])
	check("manage: pull a thread from an operative to your organisation and they run it; the thread stays", st.manage.get(a, -1) == oc and st.snapshot().links.any(func(l): return l[1] == a and l[2] == oc))
	check("trail: above your organisation is whoever runs it", st.upline(oc) == a)
	st.cards[oc].sub = "freight"
	for i in 9:
		coin()
	var had: int = st.purse().size()
	st.pay_left = 0.2
	run(0.5)
	var dirty: Array = st.cards.keys().filter(func(x): return st.cards[x].has("marked"))
	check("manage: at each sweep it pays one cash; most kinds pay traced cash", dirty.size() == 1 and st.purse().size() == had - st.points(a))
	var t := outside("person", 1)
	check("traced cash: cannot be spent on anyone, and does not count as cover", st.power(t, [a, dirty[0]]) == st.power(t, [a]) and not st.purse().has(dirty[0]))
	den = st.cards.keys().filter(func(x): return st.cards[x].own and st.cards[x].does == "house")[0]
	onto(a, den)
	onto(dirty[0], den)
	had = st.purse().size()
	run(Defs.WASH_TIME + 0.5)
	check("traced cash: a person at the safehouse washes it into ordinary cash", not st.cards.has(dirty[0]) and st.purse().size() == had + 1)
	st.cards[oc].sub = "bank"
	had = st.purse().size()
	st.pay_left = 0.2
	run(0.5)
	check("manage: a bank pays ordinary cash", st.purse().size() == had + 1 - st.points(a) and not st.cards.values().any(func(x): return x.has("marked")))
	# 隔断：特工 → 隔断 → 事务所。守住隔断，线索断在那儿
	fresh()
	trail = true
	a = agent()
	org1 = st.world.orgs[1]
	office = st.card_of[st.hub]
	var mid := hire("force", 1)
	st.cards[mid].staff = true
	check("buffer: a hand or a place of yours takes a thread from an operative", st.snapshot().ex[mid].get("wire", false) and st.can_buffer(mid) and not st.can_buffer(a))
	st.intent(1, "link", [a, mid])
	check("buffer: the trail goes operative, buffer, office", st.buffer.get(a, -1) == mid and st.upline(a) == mid and st.upline(mid) == office
		and st.snapshot().links.any(func(l): return l[1] == a and l[2] == mid))
	var lone := hire("talk", 1)
	st._kill(a)
	a = lone
	st.buffer[a] = mid
	var other := hire("talk", 1)
	st._send(org1, a)
	for k in st.hunts:
		st.cards[k].icons = {"force": 5}
	run(float(Defs.HUNT[int(st.world.objs[org1].level)][1]) + 0.5)
	check("buffer: they get the operative and come for the buffer, not the office", not st.cards.has(a) and st.cards[mid].has("hot") and not st.cards[office].has("hot")
		and st.hunts.values().all(func(h): return h.tied == mid) and not st.hunts.is_empty())
	st.cards[mid].icons = {"force": 50}
	run(float(Defs.HUNT[int(st.world.objs[org1].level)][1]) + 0.5)
	check("buffer: held, the trail ends there", st.cards.has(mid) and not st.cards[mid].has("hot") and st.hunts.is_empty() and st.result == "" and st.cards.has(other))
	trail = false
	# 别人的组织长回来；归你的不长
	fresh()
	var o2: int = st.world.orgs[1]
	var o3: int = st.world.orgs[2]
	var before: int = st.seats(o2).size()
	var acc: int = st.seats(o2).filter(func(x): return Defs.ACCOUNTS.has(st.world.objs[x].sub))[0]
	st.got[acc] = true
	for m in st.seats(o3):
		st.got[m] = true
	st.got[o3] = true
	var mine3: int = st.seats(o3).size()
	for i in 30:
		coin()
	st.paydays = Defs.REGROW_EVERY - 1
	st.pay_left = 0.2
	run(0.5)
	check("regrow: an organisation that lost an account opens a new one", st.seats(o2).size() == before + 1 and Defs.ACCOUNTS.has(st.world.objs[st.seats(o2)[-1]].sub) and not st.got.has(st.seats(o2)[-1]))
	check("regrow: yours does not, and one that lost nothing does not", st.seats(o3).size() == mine3 and st.world.orgs.slice(3).all(func(x): return not st.world.objs[x].has("regrown")))
	for i in Defs.REGROW_EVERY * 4:
		st._payday()
	check("regrow: slowly, and only so many", st.seats(o2).size() == before + Defs.REGROW_MAX)
	# 动武暴不暴露看办法；警戒的卡
	fresh()
	a = agent()
	st.cards[a].icons = {"force": 9}
	st.luck = 0.99
	var v := outside("person", 1)
	onto(a, v)
	onto(method("abduct"), v)
	run(Defs.TAKE_TIME + 0.5)
	check("loud: a method may go unseen", st.cards[v].own and st.hunts.is_empty() and not st.cards[a].has("hot"))
	st.luck = 0.0
	var dose := thing("force")
	st.cards[dose].sub = Defs.QUIET[0]
	v = outside("person", 1)
	onto(a, v)
	onto(method("kill"), v)
	onto(dose, v)
	run(Defs.TAKE_TIME + 0.5)
	check("loud: a quiet means never exposes", not st.cards.has(v) and st.hunts.is_empty() and not st.cards[a].has("hot"))
	var w := outside("item", 1, true)
	st.world.objs[st.cards[w].obj].watch = true
	check("guarded: not before the stage that teaches being looked for", not st.watched(w))
	st.stage = 4
	for eid in st.world.adj[st.cards[w].obj]:
		st.seen.erase(eid)
	check("guarded: the card shows it", st.snapshot().ex[w].get("watch", false))
	st.cards[a].icons = {"talk": 9}
	st.intent(1, "link", [a, w])
	check("guarded: pull a thread straight to it and whoever pulled is exposed", st.cards[a].has("hot") and st.hunts.values().any(func(h): return h.tied == a))


# ---------------------------------------------------------------- 委托

func _jobs() -> void:
	fresh()
	var ans: int = st.job.all.keys()[0]
	var subject: int = st.card_of[st.job.subject]
	onto(subject, st.job.card)
	check("job: a wrong card does not count", st.jobs_done == 0)
	st._learn(st.job.all[ans])
	onto(st.card_of[ans], st.job.card)
	check("job: the answer does, and stays on the board", st.jobs_done == 1 and st.card_of.has(ans) and st.picks.size() == 3)
	check("job: one of the three is always cash", st.picks.any(func(s): return st.cards[st.stacks[s].cards[0]].type == "cash"))
	st.intent(1, "take", st.stacks[st.picks[0]].cards[0])
	st.intent(1, "drop", null)
	check("job: keep one, the others go", st.picks.is_empty() and not st.cards.values().any(func(c): return c.has("pick")))


# ---------------------------------------------------------------- 输赢

func _ends() -> void:
	fresh()
	st._rope(st.world.orgs[0], agent())
	run(Defs.HUNT_TIME + 0.5)
	check("end: with none of your people left, you lose", st.result == "lose")
	fresh()
	var last: int = st.world.orgs[-1]
	st._put(last, Vector2.ZERO)
	var a := agent()
	st.cards[a].icons = {"talk": 50}
	var seats: Array = st.seats(last)
	var final: int = seats.filter(func(o): return st.world.objs[o].kind == "person")[0]
	for o in seats:
		if o != final:
			st.got[o] = true
	check("end: the goal is a bloc with every organisation under it", st.seats(st.world.faction).size() == st.world.orgs.size() and st.seats(st.world.faction).has(last))
	var other_org: int = st.world.orgs[0]
	var other_final: int = st.seats(other_org).filter(func(o): return st.world.objs[o].kind == "person")[0]
	for org in st.world.orgs:      # 别的几家：除了第一家差一个人，都归你了
		if org == last:
			continue
		for o in st.seats(org):
			if o != other_final:
				st.got[o] = true
		if org != other_org:
			st.got[org] = true
	onto(a, st._put(final, Defs.BOARD.get_center()))
	run(Defs.TAKE_TIME + 0.5)
	check("end: the biggest organisation alone is not a win", st.result == "" and st.got.has(last) and st.cards[st.card_of[last]].own)
	st.cards[a].icons = {"talk": 50}
	onto(a, st._put(other_final, Defs.BOARD.get_center()))
	run(Defs.TAKE_TIME + 0.5)
	check("end: every organisation under the bloc is yours, and you win", st.result == "win")


# ---------------------------------------------------------------- 四段教学

func _stages() -> void:
	fresh()
	check("stage 1: no payday, no gun, the goal is out of sight", st.stage == 1 and st.pay_left < 0.0 and not st.card_of.has(st.world.orgs[-1]))
	st.jobs_done = 1
	run(0.5)
	check("stage 2: after the first commission", st.stage == 2 and st.pay_left < 0.0)
	st.tale.taken = 2
	run(0.5)
	check("stage 3: after two people; now there are paydays", st.stage == 3 and st.pay_left > 0.0)
	st.tale.taken_place = 1
	st.paydays = 1
	run(0.5)
	check("stage 4: a gun at the door and the bloc in sight, with a ? to turn up what is under it", st.stage == 4 and st.card_of.has(st.world.faction) and not st.open_slots(st.card_of[st.world.faction]).is_empty()
		and st.cards.values().any(func(c): return c.own and c.icon == "force"))
	st.tale.red = 1
	run(0.5)
	check("stage 5: nothing new", st.stage == 5)


# ---------------------------------------------------------------- 上限：防止又长回去（docs/design/two-verbs.md 第 8 节）

func _limits() -> void:
	check("limit: at most four icons", Defs.ICONS.size() <= 4)
	check("limit: at most two numbers in the left column", load("res://game/table_view.gd").STAT_NAMES.size() <= 2)
	var rules := FileAccess.get_file_as_string("res://../docs/design/current-rules.md")
	var n := 0
	for line in rules.get_slice("## 八句", 1).get_slice("\n## ", 0).split("\n"):
		n += int(line.length() > 2 and line[0].is_valid_int() and line[1] == ".")
	check("limit: the whole game is at most eight sentences (%d)" % n, n > 0 and n <= 8)
	check("limit: four stages", Defs.STAGES == 4 and Loc.has("stage.4.title") and not Loc.has("stage.6.title"))
	check("limit: a card belongs to one of at most seven kinds, organizations and commissions included", Defs.CARDS.size() <= 7)
	var miss := Loc.missing()
	print("  缺的文字：", miss)
	check("text: nothing missing in any language", miss.values().all(func(v): return v.is_empty()))


func _save() -> void:
	fresh(3)
	var bot = load("res://tests/bot.gd").new(st)
	for i in 60:
		bot.step()
		run(4.0)
	var d: Dictionary = bytes_to_var(var_to_bytes(st.dump()))
	var two = State.new(99)
	check("save: loads", two.restore(d))
	var one: Dictionary = st.snapshot()
	var other: Dictionary = two.snapshot()
	for k in ["fx", "cur", "players"]:      # 不存的：正在播的动效、谁的鼠标在哪、几个人在线
		one.erase(k)
		other.erase(k)
	print("  存档前后不同的：", one.keys().filter(func(k): return str(one[k]) != str(other[k])))
	check("save: the table is the same", str(one) == str(other))
	for i in 200:
		st.tick(0.25)
		two.tick(0.25)
	check("save: and goes on the same way", str(two.snapshot().stacks) == str(st.snapshot().stacks) and two.rng.state == st.rng.state)
	check("save: an old save is refused, not half loaded", not State.new(1).restore({"v": 4}))
