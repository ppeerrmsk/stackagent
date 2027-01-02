extends SceneTree
## 逻辑测试：世界体检、八句规则逐条、教学的几段、上限、文字、存档。
## 运行：godot --headless --path . -s tests/test_loop.gd

const Defs = preload("res://data/defs.gd")
const Gen = preload("res://core/world_gen.gd")
const State = preload("res://core/table_state.gd")
const Loc = preload("res://core/loc.gd")
const Names = preload("res://data/names.gd")
const Wire = preload("res://core/wire.gd")
const WORLDS := 200

var fails := 0
var st


func check(name: String, ok: bool) -> void:
	print(("  ok    " if ok else "  FAIL  ") + name)
	if not ok:
		fails += 1


## 分几份同时跑：-- --part=1/4（每一段互不相干）。不写就全跑
func _init() -> void:
	var all: Array = [_worlds, _link, _locks, _take, _inside, _use, _tells, _board, _zones, _upkeep, _intro, _red, _trade_lodge, _hacker, _wallets, _bazaar, _org, _talent, _grow, _sign, _pin, _hands, _dig, _pay, _methods, _bars, _keeps, _drops, _jobs, _ends, _stages, _guide, _project, _sell_house, _buzz, _signals, _crafts, _limits, _save, _wire, _solo]
	var part := [1, 1]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			part = Array(a.trim_prefix("--part=").split("/")).map(func(x): return int(x))
	for i in all.size():
		if i % int(part[1]) == int(part[0]) - 1:
			all[i].call()
	print("test_loop: ", "OK" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------------------------------------------------------- 手

func fresh(seed_value := 7) -> void:
	st = State.new(seed_value)
	st.skip_intro()      # 开场另有一段测试（_intro）
	st._open_market()      # 黑市要到第五段才开张；开张另有测试（_stages）
	st.buzz_t = 99999.0      # 热点不自己冒出来；专门测它的那一段打开（_buzz）
	st.luck = 0.0      # 掷骰子固定：动武只要不是静的办法就暴露
	st.world.rest = {}      # 引导里别家不露面（_guide 专门测）；别的测试查的是规则本身，整个世界都摆得出来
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


## 读条跟着正在做的事走（规范第 4 条）：挪地方、添减用不上的卡、停着时拆开再放回去，都不从头读；人走了、改做别的才从头
func _keeps() -> void:
	fresh()
	st.stage = Defs.S_SWEEP
	st.pay_left = 9999.0
	var away := func(cid: int) -> void:
		st.intent(1, "take", cid)
		st.intent(1, "move", st._desk_spot())
		st.intent(1, "drop", null)
	var sh := site("shop_plot")
	var bar := func() -> float: return st.stacks[st.cards[sh].stack].progress
	var who := hire("talk", 1)
	onto(who, sh)
	onto(need("info"), sh)
	onto(need("info"), sh)
	run(3.0)
	var was: float = bar.call()
	check("keeps: it is running", was > 0.0 and was < 1.0)
	st.intent(1, "take", sh)
	run(1.0)
	st.intent(1, "move", Vector2(st.card_pos(sh)) + Vector2(40, 0))
	st.intent(1, "drop", null)
	check("keeps: moving the whole pile", bar.call() == was)
	st.intent(1, "gdrop", [[st.cards[sh].stack], Vector2(20, 0)])
	check("keeps: moving it with a selection", bar.call() == was)
	var spare := need("info")
	onto(spare, sh)
	run(0.25)
	check("keeps: one more that is not needed", bar.call() > was)
	was = bar.call()
	away.call(spare)
	run(0.25)
	check("keeps: and taking that one away", bar.call() > was)
	was = bar.call()
	st.intent(1, "pause", null)
	away.call(who)
	run(1.0)
	onto(who, sh)
	st.intent(1, "pause", null)
	run(0.25)
	check("keeps: taken apart and put back while paused", st.cards[who].stack == st.cards[sh].stack and bar.call() > was)
	# 缺了素材、人还在：停着等
	var one := site("shop_plot")
	var bar1 := func() -> float: return st.stacks[st.cards[one].stack].progress
	onto(hire("talk", 1), one)
	var bit := need("info")
	onto(bit, one)
	run(3.0)
	was = bar1.call()
	away.call(bit)
	run(1.0)
	check("keeps: short of a material it waits", was > 0.0 and bar1.call() == was)
	onto(bit, one)
	run(0.25)
	check("keeps: and goes on once it is back", bar1.call() > was)
	st._home(st.stacks[st.cards[one].stack].cards.slice(1))
	run(0.25)
	check("keeps: nobody there, nothing left of it", bar1.call() == 0.0)
	# 换身份：护照拿走再放回来
	var house: int = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].does == "house")[0]
	var a := agent()
	st.cards[a].hot = true
	var pass_ := kit()
	onto(a, house)
	onto(pass_, house)
	run(3.0)
	was = st.stacks[st.cards[house].stack].lay
	away.call(pass_)
	run(1.0)
	check("keeps: lying low waits for the passport", was > 0.0 and st.stacks[st.cards[house].stack].get("lay", 0.0) == was)
	onto(pass_, house)
	run(0.25)
	check("keeps: and goes on from there", st.stacks[st.cards[house].stack].lay > was)
	# 黑市：卖着一样，再添什么都接着卖完这一笔，后添的排在后面
	var stall: int = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].does == "market")[0]
	var bar2 := func() -> float: return st.stacks[st.cards[stall].stack].progress
	for i in Defs.GOODS_SALE:
		onto(need("info"), stall)
	run(2.0)
	was = bar2.call()
	var late := gizmo("idkit")
	onto(late, stall)
	run(0.25)
	check("keeps: the market goes on selling materials when a thing is added", was > 0.0 and bar2.call() > was)
	run(Defs.WORKS.market.time - 2.0)
	check("keeps: the materials went first, the thing is still there", st.cards.has(late) and st.stacks[st.cards[stall].stack].cards.size() == 2)
	run(2.0)
	was = bar2.call()
	onto(need("info"), stall)
	onto(gizmo("idkit"), stall)
	run(0.25)
	check("keeps: and selling a thing, when more of anything is added", was > 0.0 and bar2.call() > was)
	st._home(st.stacks[st.cards[stall].stack].cards.slice(1))
	# 换一种对付法：从头
	var t := outside("person", 1)
	st.cards[t].level = 1
	st.cards[a].erase("hot")
	st.cards[a].icons = {"talk": 9, "tech": 9, "plot": 9, "force": 9}
	st._home([a])
	onto(a, t)
	run(3.0)
	was = st.stacks[st.cards[t].stack].progress
	onto(method("kill"), t)
	run(0.25)
	check("keeps: another way of dealing with them starts over", was > 0.0 and st.stacks[st.cards[t].stack].progress < was)


## 要等一会儿的事都画读条，一样一样做过去（规范第 6 条）。加了新的要等的事，在这里补一行
func _bars() -> void:
	fresh()
	st.stage = Defs.S_SWEEP
	st.pay_left = 9999.0
	var a := agent()
	st.cards[a].icons = {"talk": 9, "tech": 9, "plot": 9, "force": 1}
	var bars := func(cid: int) -> Array:
		if not st.cards.has(cid):
			return []
		for x in st.snapshot().stacks:
			if x.i == st.cards[cid].stack:
				return x.p
		return []
	# 做了 n 件同时走的事：一秒以后有 n 条，都走起来了
	var reads := func(name: String, base_: int, n := 1) -> void:
		run(1.0)
		var p: Array = bars.call(base_)
		check("bar: " + name, p.size() == n and p.all(func(v): return v > 0.0 and v < 1.0))
	var clear := func(base_: int) -> void:
		st._home(st.stacks[st.cards[base_].stack].cards.slice(1))
		run(0.25)
		check("bar: nothing left on it once they leave", bars.call(base_).is_empty())
	var ware := func(sub: String) -> int:
		var c: int = st._pay_card({"what": "thing", "key": "x", "sub": sub})
		st.cards[c].own = true
		st._add_to_stack(c, st._new_stack(st._own_spot("item")))
		return c
	var t := outside("person", 1)
	st.cards[t].level = 1
	onto(a, t)
	reads.call("taking someone else's card", t)
	st._home([a])
	var goods_: int = ware.call("血浆")
	st.cards[goods_].own = false
	st.cards[goods_].offer = true
	st.cards[goods_].level = 0
	st._to(st.cards[goods_].stack, st._desk_spot())
	onto(a, goods_)
	for i in st.price(goods_):
		onto(coin(), goods_)
	reads.call("buying on the black market", goods_)
	st._home([a])
	var pl := outside("place", 1)
	st.cards[pl].own = true
	st.got[st.cards[pl].obj] = true
	st._to(st.cards[pl].stack, st._desk_spot())
	for does in Defs.WORKS:      # 每一种设施干活，每一种做法
		if does == "order":
			continue
		st.cards[pl].does = does
		for row in Defs.recipes(does):
			feed(row, pl)
			reads.call("work at " + does, pl)
			clear.call(pl)
	var stall: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market" and c != pl)[0]
	var caught := hire("talk", 1)
	st.cards[caught].captive = true
	onto(caught, stall)
	reads.call("a ransom at the black market", stall)
	onto(thing("talk"), stall)
	reads.call("the black market selling meanwhile, one bar each", stall, 2)
	st.intent(1, "take", caught)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	clear.call(stall)
	check("ransom: taken back in time, he is still held and nothing was paid", st.cards[caught].has("captive") and st.cards[caught].own and st.tale.get("ransomed", 0) == 0)
	st._remove_card(caught)
	st.cards[pl].does = "order"
	st.cards[pl].merge({"asks": "血浆", "pays": 5}, true)
	onto(ware.call("血浆"), pl)
	reads.call("filling a buy order", pl)
	clear.call(pl)
	for k in ["asks", "pays"]:
		st.cards[pl].erase(k)
	st.cards[pl].does = "den"
	for i in int(Defs.LEARN.den.cash):
		onto(coin(), pl)
	onto(a, pl)
	reads.call("learning a method", pl)
	clear.call(pl)
	st.cards[pl].does = "exchange"
	st._give_marked(2, Defs.DESK)
	var dirty: Array = st.cards.keys().filter(func(c): return st.cards[c].has("marked"))
	onto(dirty[0], pl)
	reads.call("an exchange point washing", pl)
	onto(thing("talk"), pl)
	reads.call("an exchange point selling and washing, one bar each", pl, 2)
	clear.call(pl)
	var house: int = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].does == "house")[0]
	onto(a, house)
	onto(dirty[0], house)
	reads.call("washing at the safehouse", house)
	st.cards[a].hot = true
	onto(kit(), house)
	reads.call("lying low and washing, one bar each", house, 2)
	var kept: Array = bars.call(house)
	st.intent(1, "take", house)
	run(2.0)
	check("bar: in the hand it stands still, and still shows", bars.call(house) == kept)
	st.intent(1, "drop", null)
	run(0.25)
	check("bar: put down, it goes on from there", bars.call(house).size() == 2 and bars.call(house)[0] > kept[0] and bars.call(house)[1] > kept[1])
	st._home(dirty)      # 两张是一起拿来的，叠着：都拿走
	reads.call("lying low", house)
	clear.call(house)
	st.cards[a].erase("hot")
	var rookie := hire("talk", 1)
	st.cards[rookie].train = Defs.TRAIN_TIME
	onto(rookie, house)
	onto(a, house)
	onto(coin(), house)
	reads.call("training", house)
	clear.call(house)
	var pro := hire("talk", 1)
	st.cards[pro].staff = true
	st.cards[pro].able = true
	onto(a, pro)
	reads.call("a second persuasion", pro)
	st._home([a])
	var oc: int = st._put(st.world.orgs[0], Defs.DESK)
	st.cards[oc].own = true
	var tie: int = ware.call(Defs.TIES.keys()[0])
	onto(tie, oc)
	reads.call("a contact left on your organisation", oc)
	var gone_ := hire("talk", 1)
	onto(method("purge"), gone_)
	onto(a, gone_)
	reads.call("purging one of your own", gone_)
	st._home([a])
	onto(method("offload"), pl)
	onto(a, pl)
	reads.call("offloading a place", pl)


## 来人的说明里写他查完做什么；没有“守住”。接着上面那一局，做完把自己加的收走
func _guard_shown() -> void:
	var keep: int = st.stage
	var org: int = st.world.orgs[1]
	var who := hire("talk", 1)
	st._send(org, who)
	var h: int = st.hunts.keys().filter(func(x): return st.hunts[x].tied == who)[0]
	st.cards[h].icons = {"plot": 3}
	st.cards[h].sub = "绑匪"
	st.hunts[h].known = true      # 身份不明那一套另有一段查
	st.stage = Defs.S_DONE
	var arm := thing("force")
	st.cards[arm].worth = 3
	check("guard: nothing on him says force would hold him off", not st.snapshot().ex[h].has("guard") and st._lines(h).contains("note.hunt.grab") and not st._lines(h).contains("note.guard"))
	st.cards[h].icons = {"force": 3}
	st.cards[h].sub = Defs.SNIPER
	check("guard: a sniper's note says what he will do", st._lines(h).contains("note.hunt.snipe"))
	for row in [["force", "打手", "kill"], ["tech", "查账人", "freeze"], ["talk", "说客", "turn" if st.cards[who].obj != -1 else "grab"]]:
		st.cards[h].icons = {row[0]: 3}
		st.cards[h].sub = row[1]
		check("guard: the note says what he will do: " + row[2], st._lines(h).contains("note.hunt." + row[2]))
	for k in ["kill", "snipe", "grab", "turn", "freeze", "raid", "blast", "org", "found"]:
		check("guard: every ending is worded: " + k, Loc.t("note.hunt." + k) != "note.hunt." + k)
	# 来人的说明和日志不写是哪一家派来的（作者 2027-01-01）：玩家可能还没见过那一家
	var lang_was: String = Loc.lang
	for l in ["zh", "en", "ja"]:
		Loc.lang = l
		for k in ["note.hunt.kill", "note.hunt.snipe", "note.hunt.grab", "note.hunt.turn", "note.hunt.freeze", "note.hunt.hack", "note.hunt.raid", "note.hunt.blast", "note.hunt.org", "note.hunt.found",
				"note.tied", "note.hold", "log.rope", "log.rope_many", "log.rope_more", "log.hacker", "log.foiled", "log.retaken", "log.killed", "log.snatched", "log.decoy", "log.blasted", "log.frozen", "log.turned"]:
			check("hunt: the sender is not named: %s %s" % [l, k], not Loc.t(k, ["ORG", "X", "2"]).contains("ORG"))
		check("hunt: the sender is not named: %s log.sheltered" % l, not Loc.t("log.sheltered", ["X", "Y", "ORG"]).contains("ORG"))
	Loc.lang = lang_was
	# 没有守住这回事：摞里武力再多，他查完照样动手
	st.cards[h].icons = {"force": 3}
	st.cards[h].sub = Defs.HUNTER
	var ward := hire("talk", 1)
	var h2: int = -1
	st._send_one(org, ward, 60.0)
	h2 = st.hunts.keys().filter(func(x): return st.hunts[x].tied == ward)[0]
	st.cards[h2].icons = {"force": 1}
	st.cards[h2].sub = Defs.HUNTER
	var armed0: bool = onto(arm, ward)
	var killed0: int = st.tale.get("killed", 0)
	st._strike_(h2)
	check("guard: force in the stack does not hold him off: he does what he came for", armed0 and not st.cards.has(ward) and st.tale.get("killed", 0) == killed0 + 1 and st.tale.get("repelled", 0) == 0)
	st.tale["killed"] = killed0
	for x in st.hunts.keys().filter(func(x): return st.hunts[x].tied != who):
		st._call_off(x)
	if st.cards.has(arm):
		st._drop_card(arm)
	# 查账人只来一次：账查过了，那一家再派人，来的是打手
	var named := func(o: int, icon: String) -> bool: return Defs.ORG_TYPES.has(st.world.objs[o].sub) and Defs.ORG_TYPES[st.world.objs[o].sub].icon == icon and not st.owned(o)
	var techs: Array = st.world.orgs.filter(func(o): return named.call(o, Defs.AUDIT))
	var newest := func() -> int: return st.hunts.keys().filter(func(x): return st.hunts[x].tied == who).max()
	if not techs.is_empty():
		st._send_one(techs[0], who, 60.0)
		var first: int = newest.call()
		check("audit: the first one a technical house sends looks into your money", st.cards[first].sub == Defs.HUNTERS[Defs.AUDIT] and st.cards[first].icons.has(Defs.AUDIT))
		st._strike_(first)
		check("audit: once he has done it he is gone, and that house is marked", not st.hunts.has(first) and st.world.objs[techs[0]].get("audited", false))
		for x in st.hunts.keys().filter(func(x): return st.hunts[x].tied == who):
			st._call_off(x)
		st._send_one(techs[0], who, 60.0)
		var second: int = newest.call()
		st.hunts[second].known = true
		check("audit: whoever it sends after that comes to kill", st.cards[second].sub == Defs.HUNTER and st.cards[second].icons.has("force") and st._lines(second).contains("note.hunt.kill"))
		st._call_off(second)
		st.world.objs[techs[0]].erase("audited")
	# 开了战的主张派来找人的，都是动手的
	var soft: Array = st.world.orgs.filter(func(o): return named.call(o, "talk") or named.call(o, "plot"))
	if not soft.is_empty():
		st._send_one(soft[0], who, 60.0, -1, true)
		var raider: int = newest.call()
		check("war: those a bloc at war sends after a person come armed, whatever its trade", st.cards[raider].icons.has("force") and st._lines(raider).contains("note.hunt."))
		st._call_off(raider)
	# 没死在你手里的来人：那一家下回派的还是他，多一点，带称号
	for o in st.world.orgs:
		st.world.objs[o].erase("rival")
	var house: int = st.world.orgs.filter(func(o): return not st.owned(o) and not st.world.objs[o].get("audited", false))[0]
	st._send_one(house, who, 60.0)
	var once: int = newest.call()
	var once_obj: int = st.cards[once].obj
	var once_pts: int = st.points(once)
	var once_name: String = st.cards[once].name
	st._call_off(once)
	check("rival: one who leaves alive is remembered by those who sent him", st.world.objs[house].get("rival", -1) == once_obj)
	st._send_one(house, who, 60.0)
	var again: int = newest.call()
	check("rival: the next one that house sends is him again, stronger, with a title", st.cards[again].obj == once_obj and st.cards[again].name == once_name and st.points(again) == once_pts + Defs.RIVAL_MORE
		and st.cards[again].has("title") and st.tale.get("rivals", 0) >= 1 and st.log.any(func(m): return m.contains("log.rival")))
	st.world.objs[once_obj].slain = true
	st._call_off(again)
	check("rival: dead at your hands, he does not come back", not st.world.objs[house].has("rival"))
	for x in st.hunts.keys().filter(func(x): return st.hunts[x].tied == who):
		st._call_off(x)
	for o in st.world.orgs:
		st.world.objs[o].erase("rival")
	# 排查：带着这张方法的特工自己到板上去查，一张接一张，查完回来
	var board_q := func() -> Array: return st.cards.keys().filter(func(c): return not st.cards[c].own and st.cards[c].obj != -1 and not st._hidden(c) and st.probes_left(c) > 0)
	if not board_q.call().is_empty():
		var sm: int = st._give_method("scout", Defs.DESK)
		check("scout: lying by itself it sends nobody", st.scouting(sm) == -1)
		st.scout_t = 0.0
		st.tick(0.25)
		check("scout: and nothing is looked into", st.links.is_empty())
		var was_at: Vector2 = st.card_pos(who)
		var probes0: int = st.tale.get("probes", 0)
		onto(sm, who)
		check("scout: stacked with an operative, it is his", st.scouting(sm) == who and st.snapshot().ex[sm].get("scout", -1) == who)
		st.scout_t = 0.0
		st.tick(0.25)
		var mine_: Array = st.links.values().filter(func(l): return l.a == who)
		check("scout: he walks onto the board and starts on a card that still has a ?", mine_.size() == 1 and not st.cards[mine_[0].b].own and st.board_rect().grow(4.0).has_point(st.card_pos(who)) and st.card_pos(who) != was_at
			and st.fx.any(func(f): return f[1] == "scout"))
		var first_goal: int = mine_[0].b if not mine_.is_empty() else -1
		run(Defs.PROBE_TIME * 3.0 + Defs.SCOUT_STEP * 2.0)
		check("scout: it is ordinary looking-into: the ? opens, and he goes on to the next", st.tale.get("probes", 0) > probes0 and st.tale.get("scouted", 0) >= 2)
		st.stage = Defs.S_DONE
		for c in board_q.call():      # 板上没有可查的了
			st._drop_card(c)
		for l in st.links.keys():
			st._end_link(l)
		st.scout_t = 0.0
		st.tick(0.25)
		check("scout: with nothing left to look into, he goes back to his side", not st.cards[sm].has("out") and st._yours(st.card_pos(who)) and first_goal != -1)
		st._drop_card(sm)
	st._drop_card(who)
	st.stage = keep


## 炒币（方法）、要名声才卖的货、猎手小屋
## 黑客：币多了才可能来；盯着币，隔一阵吸走一枚，币没了吸情报；钱和话没用，只认技术，查明以后才动得了武
func _hacker() -> void:
	fresh()
	st.stage = Defs.S_DONE
	st.pay_left = 9999.0
	st.world.objs[st.hub].hq = {}
	st.world.objs[st.hub].tier = 1
	for c in st.cards.keys():
		if st.cards[c].own and (st.carries(c).has("coin") or st.cards[c].type == "cash"):
			st._drop_card(c)
	var c1 := coin()
	var c2 := coin()
	for i in int(Defs.HACK.at) - 1:
		need("coin")
	for i in 100:
		st.hack_t = 0.0
		st._hackers(0.1)
	check("hacker: with few coins nobody comes", st.hunts.is_empty() and st.coins() == int(Defs.HACK.at) - 1)
	need("coin")
	var info: int = need("info")
	for i in 400:
		if not st.hunts.is_empty():
			break
		st.hack_t = 0.0
		st._hackers(0.1)
	check("hacker: with enough of them, sooner or later one does", st.hunts.size() == 1)
	if st.hunts.is_empty():
		return
	var h: int = st.hunts.keys()[0]
	check("hacker: he too comes unidentified", st.unknown(h))
	st.hunts[h].known = true
	check("lines: once identified, a hacker's line is his own kind; before that it is a plain one", st._aim_of(h) == "hack" and st.snapshot().links.any(func(l): return l[4] == "aim" and l[1] == h and l[6] == "hack"))
	st.hunts[h].known = false
	check("lines: unidentified, the line does not give him away", st._aim_of(h) == "")
	st.hunts[h].known = true
	check("hacker: he is locked onto a coin, and force does not hold him off", st.cards[h].sub == Defs.HACKER and st._raw(st.hunts[h].tied).has("coin") and str(st._lines(h)).contains("note.hunt.hack"))
	check("hacker: neither talk nor cash moves him, skill does", st.power(h, [hire("talk", 9), c1, c2]) == [0, 0] and st.power(h, [hire("tech", 4)])[0] == 4)
	var aim: int = st.hunts[h].tied
	var where: int = st.cards[aim].stack
	st.take(1, aim)
	check("hacker: what he takes is locked: loose coins, intelligence and cash cannot be picked up, and count for nothing", st.locked(aim) and st.locked(info) and st.locked(c1) \
		and st.held_by(1) == -1 and st.cards[aim].stack == where and st.carries(c1).is_empty() and st.purse().is_empty() and st.snapshot().ex[c1].idle and str(st._lines(c1)).contains("note.locked"))
	var mule := hire("talk", 1)
	var old: int = st.cards[c2].stack
	st.stacks[old].cards.erase(c2)
	if st.stacks[old].cards.is_empty():
		st.stacks.erase(old)
	st._add_to_stack(c2, st.cards[mule].stack)
	st.take(1, mule)
	check("hacker: a locked card stacked on one of yours stays behind when you pick that one up", st.held_by(1) == st.cards[mule].stack and st.cards[c2].stack != st.cards[mule].stack)
	st.drop(1)
	var gun := thing("force")
	var killer := hire("force", 9)
	var mk := method("kill")
	check("hacker: until you know who he is, force cannot reach him", not st.veiled(h) or st.power(h, [killer, gun, mk])[1] == 0)
	for sl in st.open_slots(h):
		for eid in st._unseen(st.cards[h].obj, sl):
			st._learn(eid)
	check("hacker: found out, he can be removed by force", not st.veiled(h) and st.power(h, [killer, gun, mk])[1] >= 9)
	var n0: int = st.coins()
	run(float(Defs.HACK.time) + 0.5)
	check("hacker: every so often he takes one coin and locks onto the next", st.coins() == n0 - 1 and st.hunts.has(h) and st._raw(st.hunts[h].tied).has("coin") and st.cards.has(info))
	for c in st.cards.keys():
		if st.cards[c].own and st._raw(c).has("coin"):
			st._drop_card(c)
	st._hunt(0.0)
	run(1.0)
	check("hacker: no coins left, he turns to intelligence", st.hunts.has(h) and st.hunts[h].tied == info)
	run(float(Defs.HACK.time) + 0.5)
	check("hacker: then to cash", not st.cards.has(info) and st.hunts.has(h) and st.cards[st.hunts[h].tied].type == "cash")
	run(float(Defs.HACK.time) * 2.0 + 1.0)
	check("hacker: and with nothing left to take he is gone", not st.cards.has(c1) and not st.cards.has(c2) and st.hunts.is_empty())
	var c3 := coin()
	check("hacker: once he is gone nothing is locked", not st.locked(c3) and st.purse() == [c3])


## 收纳的卡：安全账户收现金，加密钱包收币。叠上去存，点一下取一张，拖到要付钱的卡上自己付够；里面的黑客拿不到，清查照付
func _wallets() -> void:
	fresh()
	st.stage = Defs.S_DONE
	st.pay_left = 9999.0
	st.world.objs[st.hub].hq = {}
	st.world.objs[st.hub].tier = 1
	for c in st.cards.keys():
		if st.cards[c].own and st.cards[c].type == "cash":
			st._drop_card(c)
	var rows: Array = Defs.OFFERS.filter(func(r): return Defs.WALLETS.has(str(r.get("sub", ""))))
	check("wallets: both are sold on the shelf for 5, and both are rare", rows.size() == 2 and rows.all(func(r): return int(r.price) == 5) and Defs.WALLETS.keys().all(func(k): return Defs.RARE_SUBS.has(k)))
	var acct: int = st._pay_card(rows.filter(func(r): return r.sub == "安全账户")[0])
	var purse_: int = st._pay_card(rows.filter(func(r): return r.sub == "加密钱包")[0])
	for w in [acct, purse_]:
		st.cards[w].own = true
		st._add_to_stack(w, st._new_stack(st._desk_spot()))
	check("wallets: an empty one says 0 of its room, is rare, and cannot be sold or fed to a project", st._face(acct)[2][0][0] == ["cash", "0/50"] and str(st._face(purse_)[2][0][0][1]) == "0/10" and st.rare(acct) and st.carries(acct).is_empty() and st.snapshot().ex[acct].tap)
	var bills: Array = []
	for i in 7:
		bills.append(coin())
	st.take(1, st.stacks[st.cards[bills[0]].stack].cards[0])
	var lot: int = st.held_by(1)
	check("wallets: cash in hand would go in", st.stacks[lot].cards.size() == 7 and st.lands(st.stacks[lot].cards, st.cards[acct].stack))
	st.move(1, st.card_pos(acct))
	st.drop(1)
	check("wallets: cash stacked on the account goes inside", int(st.cards[acct].holds) == 7 and st.purse().is_empty() and st.funds() == 7 and st.snapshot().cash == 7 and st.stacks[st.cards[acct].stack].cards == [acct])
	var k1 := need("coin")
	check("wallets: a coin does not go into the account, it goes into the wallet", st._bank_at(st.cards[acct].stack, k1) == -1 and st._bank_at(st.cards[purse_].stack, k1) == purse_)
	onto(k1, purse_)
	check("wallets: and it is counted there, not on the table", int(st.cards[purse_].holds) == 1 and st.coins() == 0)
	st.intent(1, "open", acct)
	check("wallets: a click takes one out", int(st.cards[acct].holds) == 6 and st.purse().size() == 1)
	onto(st.purse()[0], acct)
	# 付钱：筹建
	var plan: int = st.cards.keys().filter(func(c): return st.cards[c].does == "project" and st.cards[c].has("plan"))[0] if st.cards.values().any(func(c): return c.does == "project" and c.has("plan")) else -1
	if plan == -1:
		st._open_plans()
		plan = st.cards.keys().filter(func(c): return st.cards[c].does == "project" and st.cards[c].has("plan"))[0]
	st.cards[plan].need = {"cash": 3}
	st.cards[plan].put = {}
	var at0: Vector2 = st.card_pos(acct)
	st.take(1, acct)
	check("wallets: the account in hand lights up a card that wants cash", st.lands([acct], st.cards[plan].stack))
	st.move(1, st.card_pos(plan))
	st.drop(1)
	check("wallets: dropped on a project it pays exactly what is missing and goes back", int(st.cards[acct].holds) == 4 and st.stacks[st.cards[plan].stack].cards.size() == 4 and st.card_pos(acct).distance_to(at0) < 200.0 and st.cards[acct].stack != st.cards[plan].stack)
	run(5.0)
	check("wallets: and the project is paid for", not st.cards.has(plan))
	# 付钱：黑市的货，要人带着
	var shelf: int = st._pay_card({"what": "force", "n": 1})
	st.cards[shelf].own = false
	st.cards[shelf].offer = true
	st.cards[shelf].level = 2
	st._add_to_stack(shelf, st._new_stack(Defs.MARKET_POS + Vector2(0, 400)))
	st.take(1, acct)
	check("wallets: with nobody there the account does not pay for goods on the shelf", not st.lands([acct], st.cards[shelf].stack))
	st.drop(1)
	var buyer := hire("talk", 1)
	onto(buyer, shelf)
	onto(acct, shelf)
	check("wallets: with one of yours there it pays the price", st.stacks[st.cards[shelf].stack].cards.size() == 2 + st.price(shelf) and int(st.cards[acct].holds) == 4 - st.price(shelf))
	run(Defs.TAKE_TIME + 1.0)
	check("wallets: and the goods are bought", st.cards[shelf].own)
	# 场外交易点：钱包把币放上去
	for i in 3:
		onto(need("coin"), purse_)
	var desk: int = st._pay_card({"what": "place", "does": "otc", "sub": "场外交易点"})
	st.cards[desk].own = true
	st._add_to_stack(desk, st._new_stack(st._desk_spot()))
	onto(hire("tech", 1), desk)
	onto(purse_, desk)
	check("wallets: the wallet puts its coins on the desk that sells them", int(st.cards[purse_].holds) == 0 and st.carried(st.stacks[st.cards[desk].stack].cards, "coin") == 4)
	# 黑客拿不到里面的；清查从账户里付
	for c in st.cards.keys():
		if st.cards[c].own and st._raw(c).has("coin"):
			st._drop_card(c)
	st.cards[purse_].holds = 9
	st.cards[acct].holds = 20
	for i in 200:
		st.hack_t = 0.0
		st._hackers(0.1)
	check("wallets: coins kept inside do not draw a hacker", st.hunts.is_empty() and st.coins() == 0 and st.banked("coin") == 9)
	for c in st.purse():
		st._drop_card(c)
	st.pay_left = 0.1
	var hot0: int = st.my_people().filter(func(p): return st.cards[p].has("hot")).size()
	var due: int = st.upkeep()
	run(1.0)
	check("wallets: with no cash on the table the sweep is paid out of the account", due > 0 and int(st.cards[acct].holds) == 20 - due and st.my_people().filter(func(p): return st.cards[p].has("hot")).size() == hot0 and int(st.tale.get("unpaid", 0)) == 0)
	var d: Dictionary = st.dump()
	var st2 = State.new(1)
	check("wallets: what is inside survives a save", st2.restore(d) and st2.banked("cash") == 20 - due and st2.banked("coin") == 9)
	var two: int = st._pay_card(rows.filter(func(r): return r.sub == "安全账户")[0])
	st.cards[two].own = true
	st._add_to_stack(two, st._new_stack(st._desk_spot()))
	onto(two, acct)
	check("wallets: wallets stack on each other", st.cards[two].stack == st.cards[acct].stack)
	st.cards[acct].holds = 50
	onto(coin(), acct)
	check("wallets: a full one passes cash on to the next in the pile", int(st.cards[acct].holds) == 50 and int(st.cards[two].get("holds", 0)) == 1)


func _trade_lodge() -> void:
	fresh()
	st.stage = Defs.S_DONE
	var a := agent()
	var coins := func() -> Array: return st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].sub == Defs.TRADE.sub)
	for c in coins.call():
		st._drop_card(c)
	var tm: int = st._give_method("trade", Defs.DESK)
	onto(tm, a)
	check("trade: with no coin on him nothing happens", st.trading(tm) == -1)
	var coin: int = st._pay_card({"what": "made", "does": "rig"})
	st.cards[coin].own = true
	st._add_to_stack(coin, st._new_stack(st._desk_spot()))
	onto(coin, a)
	check("trade: an operative, the method and a coin: he is at it", st.trading(tm) == a and st.snapshot().ex[tm].get("scout", -1) == a)
	run(float(Defs.TRADE.time) + 0.5)
	check("trade: after a while there is one coin more or one coin less", coins.call().size() in [0, 2] and int(st.tale.get("trade_up", 0)) + int(st.tale.get("trade_down", 0)) == 1)
	check("trade: a coin that came of it lies on him with the rest", coins.call().all(func(c): return st.base(c) == a))
	var odds0: float = st.trade_odds(a)
	st.cards[a].icons[Defs.TRADE.skill] = int(st.cards[a].icons.get(Defs.TRADE.skill, 0)) + 2
	check("trade: the better he is at it, the likelier a coin more", st.trade_odds(a) > odds0 and st.trade_odds(a) <= float(Defs.TRADE.top))
	for c in coins.call() + [tm]:
		st._drop_card(c)
	# 货架上要名声才卖的货
	var rows: Array = Defs.OFFERS.filter(func(r): return r.get("method", "") == "trade")
	check("trade: the market sells it, and only to those who carry progress", rows.size() == 1 and rows[0].get("must", "") == "calm")
	var g: int = st._pay_card(rows[0])
	st.cards[g].merge({"own": false, "offer": true, "must": rows[0].must, "level": int(rows[0].price) - 1}, true)
	st._add_to_stack(g, st._new_stack(st._desk_spot()))
	var id0: int = st.next_id
	st._give("cash", int(rows[0].price), Defs.DESK)
	var cash: Array = range(id0, st.next_id).filter(func(c): return st.cards.has(c))
	check("must: cash alone does not buy it", st.power(g, cash).max() == 0 and st._lines(g).contains("note.must"))
	var f: int = st._make("item", str(Defs.MOODS.calm.fame))
	st.cards[f].merge({"sub": Defs.FAME_SUB, "mood": "calm", "fame": "calm", "worth": 1}, true)
	st._add_to_stack(f, st._new_stack(st._desk_spot()))
	check("must: with that renown along, the same cash does", st.power(g, cash + [f]).max() >= st.price(g))
	for c in cash + [f, g]:
		st._drop_card(c)
	# 猎手小屋
	var lodge := site(Defs.LODGE.does)
	st.cards[a].icons = {"talk": 2}
	check("lodge: someone with no force of his own can go in, and has the lodge's", onto(a, lodge) and int(st.skills(a).get("force", 0)) == int(Defs.LODGE.force))
	st._home([a])
	st.cards[a].icons = {"force": 1}
	check("lodge: outside it he has what he has", int(st.skills(a).get("force", 0)) == 1)
	onto(a, lodge)
	check("lodge: inside, he has that much more force", st.lodged(a) and int(st.skills(a).force) == 1 + int(Defs.LODGE.force))
	var other := hire("talk", 1)
	var house: int = st.world.orgs.filter(func(o): return not st.owned(o))[0]
	st._send_one(house, other, 600.0, -1, true)
	var h: int = st.hunts.keys().filter(func(x): return st.hunts[x].tied == other).max()
	st.cards[h].icons = {"force": 5}
	run(float(Defs.LODGE.time) + 1.0)
	check("lodge: not enough force inside, and nobody is aimed at", st.hunts.has(h) and not st.cards[lodge].has("aim"))
	id0 = st.next_id
	st._give("item", 1, Defs.DESK, "force")
	var gun: int = range(id0, st.next_id).filter(func(c): return st.cards.has(c))[0]
	onto(gun, lodge)
	var need_gun: bool = st.might(a) < st.foe_pts(h) and st.might(a) + st.might(gun) >= st.foe_pts(h)
	st.tick(0.25)
	check("lodge: with enough, it takes aim by itself and the line shows", need_gun and int(st.cards[lodge].get("aim", -1)) == h and st.snapshot().ex[lodge].get("aim", -1) == h)
	var spoils0: int = st.tale.get("spoils", 0)
	run(float(Defs.LODGE.time) + 0.5)
	check("lodge: the one sent after you is gone", not st.hunts.has(h) and not st.cards.has(h) and st.tale.get("lodge_kills", 0) == 1 and st.fx.any(func(x): return x[1] == "shot"))
	check("lodge: the thing that made up the points is spent, as always", not st.cards.has(gun))
	check("lodge: he leaves what he carried, and nobody is exposed", st.tale.get("spoils", 0) == spoils0 + 1 and not st.cards[a].has("hot") and st.lodged(a))
	check("lodge: built with cash, not sold at the market", Defs.PLANS.any(func(r): return r.row.get("does", "") == Defs.LODGE.does) and not Defs.OFFERS.any(func(r): return r.get("does", "") == Defs.LODGE.does))


## 拿起一摞的时候：上面写各样加起来几点，放下去会有事的地方圈出来，办不成的方法压暗
func _drops() -> void:
	fresh()
	var a := agent()
	st.cards[a].icons = {"tech": 4, "plot": 2}
	var t := outside("person", 1)
	st.cards[t].level = 4      # 价 4，和作者那一局一样
	for h in st.hunts.keys():
		st._call_off(h)
	var need: int = st.price(t)
	var k := method("kill")
	onto(k, a)
	st.intent(1, "take", a)
	var snap: Dictionary = st.snapshot()
	check("held: the points of the stack are added up", snap.sums.get(1, {}) == {"tech": 4, "plot": 2})
	check("held: a method with no force in the stack is dimmed and rings nobody", snap.ex[k].get("idle", false) and not snap.drops[1].has(st.cards[t].stack))
	st.intent(1, "drop", null)
	var gun := thing("force")
	st.cards[gun].worth = need
	onto(gun, a)
	st.intent(1, "take", a)
	snap = st.snapshot()
	check("held: with enough force it is lit, and the one it can be used on is ringed", not snap.ex[k].get("idle", false) and snap.drops[1].has(st.cards[t].stack) and int(snap.sums[1].force) == need)
	check("held: force counts on them now", snap.ex[t].use[1] == ["force"])
	st.intent(1, "drop", null)
	onto(a, t)
	st.tick(0.1)
	snap = st.snapshot()
	check("held: put down there, it runs", st.stacks[st.cards[t].stack].progress > 0.0 and not snap.ex[k].get("idle", false))
	check("held: nothing in hand, nothing ringed", snap.drops.is_empty() and snap.sums.is_empty())
	st.cards[gun].worth = 1
	st.tick(0.1)
	check("method: stacked on someone it is too weak for, it is dimmed and does not run", st.snapshot().ex[k].get("idle", false) and st.stacks[st.cards[t].stack].progress == 0.0)
	# 没带方法：武力在人身上不算点，图标也不亮
	fresh()
	a = agent()
	t = outside("person", 1)
	var gun2 := thing("force")
	st.cards[a].icons = {"tech": 1}
	onto(gun2, a)
	st.intent(1, "take", a)
	check("held: force without a method does not light up on a person", st.snapshot().ex[t].use[1].is_empty() and not st.snapshot().drops[1].has(st.cards[t].stack))
	st.intent(1, "drop", null)
	# 自己的地点：补得上它正缺的才圈
	var yard: int = st._new_card("place", "货场")
	st.cards[yard].own = true
	st.cards[yard].does = "src_parts"
	st._add_to_stack(yard, st._new_stack(st._desk_spot()))
	var b := hire("talk", 1)
	st.intent(1, "take", b)
	check("held: an agent rings the yard that wants a pair of hands", st.snapshot().drops[1].has(st.cards[yard].stack))
	st.intent(1, "drop", null)
	onto(b, yard)
	var c := hire("force", 1)
	st.intent(1, "take", c)
	check("held: a yard that has its hands is not ringed", not st.snapshot().drops[1].has(st.cards[yard].stack))
	st.intent(1, "drop", null)
	# 只是放在一起的方法不压暗
	var k1 := method("kill")
	var k2: int = st._give_method("abduct", Vector2.ZERO)
	onto(k1, k2)
	check("method: methods kept in a pile are not dimmed", not st.snapshot().ex[k1].get("idle", false) and not st.snapshot().ex[k2].get("idle", false))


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
	# 死因的案子给清洗
	fresh()
	st.stage = Defs.DEATH_STAGE
	st.paydays = 1
	st.jobs_done = 1
	if not st.job.is_empty():
		st._remove_card(st.job.card)
		st.job = {}
	st._next_job()
	check("death: later on, the next case asks who did it to the stranger", st.death == 1 and st.job.get("death", false) and st.cards.has(st.stranger) and st.cards[st.job.card].type == "job")
	for i in 20:
		coin()
	st.intent(1, "link", [agent(), st.stranger])
	run(Defs.PROBE_TIME * 4 + 1.0)
	var mine: Array = st.cards.values().filter(func(c): return c.own and c.has("method")).map(func(c): return c.method)
	check("death: found out is not yet closed: the answer goes onto the case like any other", st.death == 1 and st.job.get("death", false) and not st.answers().is_empty())
	var killer: int = st.answers().keys()[0] if not st.answers().is_empty() else -1
	var was_name: String = str(st.cards[killer].name) if killer != -1 else ""
	check("death: before the hand-in the one who did it is still plain staff", killer != -1 and st.my_staff().has(killer) and st._face(killer)[1] == Defs.CLERK)
	if killer != -1:
		onto(killer, st.job.card)
	mine = st.cards.values().filter(func(c): return c.own and c.has("method")).map(func(c): return c.method)
	check("death: handed in, the case closes and Purge is yours", st.death == 2 and mine.has("purge") and not st.job.get("death", false))
	check("death: the one who did it is staff, and goes back into the office", killer != -1 and st.cards.has(killer) and st.my_staff().has(killer) and st.boxed.has(killer) and str(st.cards[killer].name) == was_name)
	if killer != -1 and st.cards.has(killer):
		st.boxed.erase(killer)
		var depot: int = st._pay_card({"what": "place", "does": "depot", "sub": "货栈"})
		st.cards[depot].own = true
		st._add_to_stack(depot, st._new_stack(st._desk_spot()))
		check("role: staff do not man a place", not st.fits([killer], st.cards[depot].stack))
		check("role: staff keep their own title", st._face(killer)[1] == Defs.CLERK)
		st.cards[killer].erase("staff")
		st.cards[killer].train = 5.0
		check("role: someone who agreed but is not trained yet is labelled a trainee", st._face(killer)[1] == Defs.TRAINEE)
		st.cards[killer].erase("train")
		st.cards[killer].sub = Defs.TALENT_SUB
		check("role: a bought prospect, once trained, reads agent and not prospect", st._face(killer)[1] == Defs.AGENT)
		st._drop_card(depot)
	# 有底子的人归你：有的当场答应，有的还要再说服一次
	var was_stage: int = st.stage
	for dice in [0.0, 0.99, -1.0]:      # -1：引导里，骰子再坏也当场答应（作者 2026-12-30：“教程里这个人只要说服一次就可以了”）
		st.stage = Defs.S_HIRE if dice < 0.0 else Defs.S_DONE
		var pro: int = st._new_card("person", "P%d" % int(dice * 100), -1)
		st.cards[pro].merge({"own": true, "icons": {"talk": 2}, "staff": true, "able": true}, true)
		st._add_to_stack(pro, st._new_stack(st._desk_spot()))
		st.luck = maxf(dice, 0.0)
		st._agree(pro)
		st.luck = 0.0
		if dice < 0.0:
			check("recruit: in the guide the one with the makings agrees at once", st.recruit_price(pro) == 0 and st.cards[pro].has("train"))
		elif dice < Defs.RECRUIT_TWICE:
			var office: int = st.cards[st.card_of[st.hub]].stack
			check("recruit: one still to be won over is not taken in by the office, and it is not ringed for them", st._quick([pro], office) == "" and not st.lands([pro], office))
			check("recruit: some must be won over a second time", st.recruit_price(pro) > 0 and not st.cards[pro].has("train"))
		else:
			check("recruit: some agree at once and go straight to training", st.recruit_price(pro) == 0 and st.cards[pro].has("train") and st.my_people().has(pro))
		st._drop_card(pro)
	st.stage = was_stage
	check("dead: everything about him known and the case closed, his card leaves the table", not st.cards.has(st.stranger))
	# 按身份分工：每种身份、每种地点各认两样，再加武力；一张卡头上不超过三样
	var roles: Array = Defs.ROLE_ICON.keys().filter(func(r): return r != "替身" and r != Defs.HACKER) + [Defs.CLERK]      # 黑客只认技术，不在对照表里
	var spots: Array = ["@house.sub"]
	for ot in Defs.ORG_TYPES.values():
		spots.append_array(ot.places)
		spots.append(ot.sign[0])
	check("split: every role and every kind of place is in the table", roles.all(func(r): return Defs.TAKES.has(r)) and spots.all(func(p): return Defs.TAKES.has(p)))
	check("split: each takes two things, plus force: never more than three", (roles.map(func(r): return ["person", r]) + spots.map(func(p): return ["place", p])).all(func(x): return Defs.TAKES[x[1]].size() == 2 and Defs.accepts(x[0], x[1]).size() == 3 and Defs.accepts(x[0], x[1]).has("force")))
	check("split: the roles do not all take the same things", roles.map(func(r): return str(Defs.TAKES[r])).reduce(func(acc, x): return acc if acc.has(x) else acc + [x], []).size() >= 4)
	fresh()
	var boss_: int = outside("person")
	st.cards[boss_].sub = "负责人"
	st.cards[boss_].level = 0
	var rich := hire("talk", 0)
	check("split: a head of house is not bought", st.power(boss_, [rich, coin(), coin(), coin()])[0] == 0 and st.power(boss_, [hire("plot", 3)])[0] == 3)
	st.cards[boss_].sub = "财务主管"
	check("split: a finance chief is, and standing means nothing to them", st.power(boss_, [rich, coin(), coin()])[0] == 2 and st.power(boss_, [hire("talk", 9)])[0] == 0)
	check("split: the lock on a card asks for the first thing it takes", Defs.opener("person", "技术负责人") == "tech" and Defs.opener("place", "车间") == "tech" and Defs.opener("place", "仓库") == "plot")
	# 预告和放下是同一个判断；正在远程查的特工可以亲自去
	fresh()
	var foe_: int = outside("person")
	st.links[77] = {"a": agent(), "b": foe_, "slot": 0, "left": 99.0}
	check("go: an agent with a line out is busy", st.busy(agent()))
	check("go: a busy agent can still go in person", st.fits([agent()], st.cards[foe_].stack))
	check("go: he goes, and his line comes back", onto(agent(), foe_) and not st.busy(agent()))
	st.intent(1, "take", agent())
	st.intent(1, "move", Defs.DESK)
	st.intent(1, "drop", null)
	var raw: int = st._new_card("person", "T", -1)
	st.cards[raw].merge({"own": true, "icons": {"talk": 9}, "train": 30.0}, true)
	st._add_to_stack(raw, st._new_stack(Defs.DESK + Vector2(300, 300)))
	check("go: an untrained recruit does not stack on their cards", not st.fits([raw], st.cards[foe_].stack))
	st.intent(1, "take", raw)
	var lit: int = int(st.snapshot().ex[foe_].get("can", {}).get(1, -1))
	check("go: and holding him lights no dot on their card", lit == 0)
	st.intent(1, "drop", null)
	st.intent(1, "take", agent())
	lit = int(st.snapshot().ex[foe_].get("can", {}).get(1, -1))
	check("go: holding a real agent lights what he brings", lit >= 1)
	st.intent(1, "drop", null)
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
		onto(need("parts"), rig)
	run(Defs.WORKS.rig.time + 0.5)
	var coins: Array = st.cards.keys().filter(func(c): return st.cards[c].sub == Defs.WORKS.rig.made and st.cards[c].own)
	check("crypto: a person and supplies on a server farm make one lot of crypto", coins.size() == 1)
	var market2: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var purse0: int = st.purse().size()
	check("otc: the market does not take crypto, nor does it stand for a thing anywhere", not coins.is_empty() and not onto(coins[0], market2) and not st.carries(coins[0]).has("item"))
	var otc: int = own_place.call("otc")
	if not coins.is_empty():
		onto(coins[0], otc)
		run(Defs.WORKS.otc.time + 1.0)
		check("otc: with nobody at the desk the coin is not sold", st.cards.has(coins[0]) and st.purse().size() == purse0)
		onto(agent(), otc)
		run(Defs.WORKS.otc.time + 1.0)
	var swing: Array = Defs.SWING[Defs.WORKS.rig.made]
	check("worth: crypto sells for a price inside its swing", st.purse().size() >= purse0 + int(swing[0]) and st.purse().size() <= purse0 + int(swing[1]))
	var paid := {}      # 卖 40 件：每次的价不一样，都在两个数之间，平均比讲定的价低
	var sum_paid := 0
	for i in 40:
		var coin: int = st._pay_card({"what": "thing", "key": "x", "sub": Defs.WORKS.rig.made})
		st.cards[coin].own = true
		st._add_to_stack(coin, st._new_stack(st._own_spot("item")))
		var purse_s: int = st.purse().size()
		onto(coin, otc)
		run(Defs.WORKS.otc.time + 1.0)
		paid[st.purse().size() - purse_s] = true
		sum_paid += st.purse().size() - purse_s
	check("swing: crypto pays a different price from one sale to the next, never outside its range", paid.size() >= 4 and paid.keys().min() >= int(swing[0]) and paid.keys().max() <= int(swing[1]))
	check("swing: on average it pays less than an order or a craze does", float(sum_paid) / 40.0 < float(Defs.WORTH[Defs.WORKS.rig.made]) and int(swing[1]) < int(Defs.WORTH[Defs.WORKS.rig.made]) + Defs.ORDER_MORE)
	var tm2: int = st._give_method("trade", Defs.DESK)      # 带着炒币守在交易点：不卖，在那儿炒
	var coin2: int = st._pay_card({"what": "made", "does": "rig"})
	st.cards[coin2].own = true
	st._add_to_stack(coin2, st._new_stack(st._own_spot("item")))
	onto(tm2, otc)
	onto(coin2, otc)
	var man2: int = st.stacks[st.cards[otc].stack].cards.filter(func(c): return st.cards[c].type == "person")[0]
	purse0 = st.purse().size()
	run(Defs.WORKS.otc.time + 1.0)
	check("otc: with the trading method on the desk the coin is not sold, the man there trades it", st.cards.has(coin2) and st.purse().size() == purse0 and st.trading(tm2) == man2)
	st._drop_card(tm2)
	st._drop_card(coin2)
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
	st.cards[spare_place].hot = true
	var far_org: int = st.org_of(st.cards[spare_place].obj)
	check("offload: its note says what it brings, once you hold the method", st._lines(spare_place).contains("note.resale"))
	st._send(st.world.orgs[1], spare_place)
	purse0 = st.purse().size()
	onto(agent(), spare_place)
	onto(off, spare_place)
	run(Defs.TAKE_TIME + 0.5)
	check("offload: a place of yours is sold for cash, whoever was after it is called off, the method stays", not st.cards.has(spare_place) and st.hunts.is_empty()
		and st.purse().size() == purse0 + (int(st.world.objs[far_org].level) if far_org != -1 else 1) + Defs.OFFLOAD_CASH and st.cards.has(off) and st.tale.get("offloaded", 0) == 1)
	check("offload: it does nothing to a person", st.method_for(hire("talk", 1), [agent(), off]) == -1)
	# 印刷间、暗港、暗室
	for c in st.cards.keys().filter(func(c): return st.cards[c].has("marked")):
		st._remove_card(c)
	var press: int = ex
	st.cards[press].does = "press"
	onto(agent(), press)
	for i in Defs.CRAFT_GOODS:
		onto(need("info"), press)
	purse0 = st.purse().size()
	run(Defs.recipes("press")[0].time + 0.5)
	var printed: Array = st.cards.keys().filter(func(c): return st.cards[c].sub == Defs.FAKE)
	check("press: a person and intel print counterfeit, which is no money", printed.size() == int(Defs.recipes("press")[0].n) and st.purse().size() == purse0)
	var port: int = ex
	st._home(st.stacks[st.cards[ex].stack].cards.slice(1))
	st.cards[port].does = "port"
	check("port: counterfeit buys nothing there", not printed.is_empty() and not st.fits([printed[0]], st.cards[port].stack))
	st._give_marked(int(Defs.WORKS.port.needs.money), Defs.DESK)
	var bin: int = need("chem")
	var piles := func() -> int: return st.cards.values().filter(func(c): return c.own and c.type == "goods" and c.mat == "chem").size()
	var chem0: int = piles.call()
	onto(bin, port)
	for c in st.cards.keys().filter(func(c): return st.cards[c].has("marked")):
		onto(c, port)
	run(Defs.WORKS.port.time + 0.5)
	check("port: traced cash buys three of the material you put in, nobody needed", piles.call() == chem0 + 2 and not st.cards.values().any(func(c): return c.has("marked")))
	for c in st.cards.keys().filter(func(c): return st.cards[c].type == "goods" or st.cards[c].sub == Defs.FAKE):
		st._remove_card(c)
	st.cards[ex].does = "barracks"
	var rookie: int = agent()
	hq()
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
	# 方法不在别人手里：线索板上查不出方法卡，它也当不了委托的答案
	var held := 0
	for sd in range(1, 21):
		var w: Dictionary = Gen.generate(sd)
		held += w.objs.values().filter(func(o): return o.has("method") or o.sub == Defs.METHOD_SUB).size()
	check("world: nobody else holds a method card", held == 0)


## 给出一样配方要的东西（Defs.WORKS 的 needs）
func need(k: String) -> int:
	if k == "person":
		return hire("talk", 1)
	if k.begins_with("a."):
		return thing(k.trim_prefix("a."))
	if k == "item":
		return thing("talk")
	if k in ["cash", "money"]:
		return coin()
	if k == "coin":      # 行情不定的东西：场外交易点收的那一样
		var cc: int = st._pay_card({"what": "made", "does": "rig"})
		st.cards[cc].own = true
		st._add_to_stack(cc, st._new_stack(st._desk_spot()))
		return cc
	var c: int = st._make("goods", "" if k == "goods" else k)
	st._add_to_stack(c, st._new_stack(st._desk_spot()))
	return c


## 把一种做法要的全放上去
func feed(row: Dictionary, base: int) -> void:
	for k in row.needs:
		for i in int(row.needs[k]):
			onto(need(k), base)


func thing(icon: String) -> int:
	st._give("item", 1, Vector2.ZERO, icon)
	return st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.cards[c].own)[-1]


func coin() -> int:
	st._give("cash", 1, Vector2.ZERO)
	return st.purse()[-1]


## 桌上一张别人的卡：type 种类，org 第几家的（-1 = 哪家都行）；问号全翻开，价只剩级别
const PLAIN := {"person": "掮客", "place": "仓库"}      # 人：声望、现金；地点：权谋、现金

## 把这张卡换成认法固定的那一种身份
func plain(cid: int) -> void:
	if cid != -1 and st.cards.has(cid) and PLAIN.has(st.cards[cid].type):
		st.cards[cid].sub = PLAIN[st.cards[cid].type]
		if st.cards[cid].obj != -1:
			st.world.objs[st.cards[cid].obj].sub = PLAIN[st.cards[cid].type]


func outside(type: String, org := 0, account := false) -> int:
	for obj in st.seats(st.world.orgs[org]):
		var o: Dictionary = st.world.objs[obj]
		if o.kind == type and not st.got.has(obj) and not st.gone.has(obj) and (type != "item" or (Defs.ACCOUNTS.has(o.sub) == account and not Defs.VAULTS.has(o.sub))):
			var cid: int = st._put(obj, Defs.BOARD.get_center())
			st.cards[cid].erase("able")      # 测试里要的是普通人；有底子的另有一段（_talent）
			if PLAIN.has(type):      # 认哪两样按身份分工（Defs.TAKES）；别的测试要的是一张认法固定的卡，分工另有一段查
				st.cards[cid].sub = PLAIN[type]
				o.sub = PLAIN[type]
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
				var need: int = (st.solid(cid) - st.wall(cid))
				var sub_: String = str(st.cards[cid].sub)
				var right := hire(Defs.opener(type, sub_), need)
				var weak := hire(Defs.opener(type, sub_), need - 1) if need > 1 else -1
				var wrong := hire(Defs.ICONS.keys().filter(func(k): return not Defs.accepts(type, sub_).has(k))[0], 9)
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
	var dud := thing("tech")
	var lit0: int = st.power(t, st.stacks[st.cards[t].stack].cards.slice(1))[0]
	check("3 icons: tech rides along on a person but adds nothing", onto(dud, t) and st.power(t, st.stacks[st.cards[t].stack].cards.slice(1))[0] == lit0)
	st.intent(1, "take", dud)
	st.intent(1, "move", Defs.DESK + Vector2(400, 400))
	st.intent(1, "drop", null)
	check("3 icons: and it is still yours afterwards", st.cards.has(dud) and st.cards[dud].own)
	check("3 icons: cash is", onto(c, t))
	run(Defs.TAKE_TIME * 0.5)
	check("2 take: it takes a while", not st.cards[t].own)
	st.cards[a].xp = st.xp_need(a) - 1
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
			if does.begins_with("shop_"):
				shop = cid
			else:
				yard = cid
	var of := func(type: String) -> Array:
		return st.cards.keys().filter(func(c): return st.cards[c].type == type and st.cards[c].own)
	var hand := hire("plot")
	check("2 use: one person per place", onto(hand, yard) and not onto(agent(), yard))
	run(Defs.WORK_TIME * 2 + 0.5)
	check("2 use: a yard keeps making its own sort of material", of.call("goods").size() == 2 and of.call("goods").all(func(g): return "src_" + st.cards[g].mat == st.cards[yard].does))
	st.intent(1, "take", hand)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	onto(of.call("goods")[-1], shop)
	run(Defs.WORK_TIME + 0.5)
	check("2 use: a shop waits until it has all it needs", of.call("item").is_empty())
	onto(of.call("goods").filter(func(c): return st.base(c) != shop)[0], shop)
	onto(hand, shop)
	run(Defs.WORK_TIME + 0.5)
	check("2 use: and makes what the shop is for, whoever works there", of.call("item").size() == 1 and "shop_" + st.cards[of.call("item")[0]].icon == st.cards[shop].does and of.call("goods").is_empty())
	var market: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var cash: int = st.purse().size()
	onto(of.call("item")[0], market)
	run(6.0)
	check("2 use: the market turns a thing into cash, with nobody there", of.call("item").is_empty() and st.purse().size() == cash + 1)
	check("2 use: nobody is needed at the market, so nobody can be stacked on it", not onto(agent(), market))
	# 没有加工设施时素材的出路：GOODS_SALE 份（哪种都行）在黑市换 1 张现金；不够数就留着
	for g in of.call("goods"):
		st._use([g], Defs.DESK)
	var at_: int = st.stage
	st.stage = Defs.S_SWEEP      # 指挥所建成以后黑市才收素材
	st._give("goods", Defs.GOODS_SALE - 2, st._desk_spot(), "parts")
	st._give("goods", 1, st._desk_spot(), "info")
	cash = st.purse().size()
	for g in of.call("goods"):
		onto(g, market)
	run(Defs.WORKS.market.time * 2 + 0.5)
	check("2 use: too few materials do not sell at the market", of.call("goods").size() == Defs.GOODS_SALE - 1 and st.purse().size() == cash)
	st._give("goods", 2, st._desk_spot(), "chem")
	for g in of.call("goods").filter(func(c): return st.base(c) != market):
		onto(g, market)
	run(Defs.WORKS.market.time + 0.5)
	check("2 use: GOODS_SALE materials of any sort sell for one cash, the odd one stays", of.call("goods").size() == 1 and st.purse().size() == cash + 1)
	# 引导里（指挥所建成以前）黑市不收素材，卡上也不写这一行
	st.stage = Defs.S_BUILD
	st._give("goods", Defs.GOODS_SALE, st._desk_spot(), "info")
	cash = st.purse().size()
	for g in of.call("goods").filter(func(c): return st.base(c) != market):
		onto(g, market)
	run(Defs.WORKS.market.time * 2 + 0.5)
	check("2 use: the market takes no materials until the command post stands", of.call("goods").size() == Defs.GOODS_SALE + 1 and st.purse().size() == cash and st.rows_of(market).size() == 1)
	st.stage = at_


# ---------------------------------------------------------------- 组织不叠在别的卡上

## 两家组织跟着一个人出去；从那一摞中间把它们连着拿起来，放到空处：各摆各的，不叠在一起
func _solo() -> void:
	fresh()
	hq()
	var a := agent()
	var oc: int = st.card_of[st.hub]
	st._claim(st.world.orgs[0], Defs.DESK)
	var oc2: int = st.card_of[st.world.orgs[0]]
	var mark := outside("person", 1)
	check("solo: both organisations go out with the agent", onto(a, mark) and onto(oc, mark) and onto(oc2, mark))
	st.intent(1, "take", oc)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	check("solo: lifted out together and put down, they lie apart", st.cards[oc].stack != st.cards[oc2].stack and st.stacks[st.cards[oc].stack].cards == [oc] and st.stacks[st.cards[oc2].stack].cards == [oc2])
	check("solo: and not on top of each other", not st._stack_rect(st.stacks[st.cards[oc].stack]).intersects(st._stack_rect(st.stacks[st.cards[oc2].stack])))


# ---------------------------------------------------------------- 卡里面有卡：你的组织

func _org() -> void:
	fresh()
	var a := agent()
	st.cards[a].icons = {"talk": 1}
	var oc: int = st.card_of[st.hub]
	check("org: the office is yours from the start and carries points of its own", st.cards[oc].own and st.carries(oc).get(Defs.OFFICE.icon, 0) == Defs.OFFICE.base and st.carries(oc).get("force", 0) == 1 and st.inside(oc).size() == 1)      # 自带的，加上留守的保安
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
	plain(clerk)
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
	check("hands: someone held is drawn as held", st.snapshot().ex[t].get("captive", false))
	# 审问：扣着的人加一名特工，说出他那家的一个「?」
	var asks0: int = st.to_ask(t).size()
	if asks0 > 0:
		var seen0: int = st.seen.size()
		st.tick(0.25)
		check("quiz: held but alone, he says nothing", st.tale.get("quizzed", 0) == 0 and not st.stacks[st.cards[t].stack].has("quiz"))
		var asker := agent()
		onto(asker, t)
		st.tick(0.25)
		check("quiz: with an operative on him it starts, and shows", st.stacks[st.cards[t].stack].progress > 0.0)
		run(Defs.QUIZ_TIME + 0.5)
		check("quiz: after a while he gives up one ? of his house", st.tale.get("quizzed", 0) == 1 and st.seen.size() > seen0 and st.to_ask(t).size() < asks0 and st.cards[t].has("captive"))
		st._home([asker])
		st.stacks[st.cards[t].stack].erase("quiz")
		st.stacks[st.cards[t].stack].progress = 0.0
	var market: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var cash: int = st.purse().size()
	onto(t, market)
	check("hands: ransom takes a while", st.cards[t].has("captive") and st.base(t) == market and st.purse().size() == cash)
	run(Defs.RANSOM_WAIT + 0.5)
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
	for k in st.hunts.keys():      # 前面动过武招来的人：这里查的不是他
		st._call_off(k)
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
	st.intent(1, "mark", places[0])
	check("mark: a middle click marks a card of yours", st.cards[places[0]].has("pin") and st.snapshot().ex[places[0]].get("pinned", false))
	st.intent(1, "mark", oc)
	check("mark: an organisation is not marked", not st.cards[oc].has("pin"))
	check("mark: the office makes nothing any more", not Defs.WORKS.has("office"))
	st.intent(1, "open", oc)
	check("pin: clicking an organisation of yours puts its idle places and things away", st._hidden(places[1]) and st.inside(oc).has(places[1]))
	check("pin: the pinned place stays on the table", not st._hidden(places[0]) and not st.boxed.has(places[0]))
	st.intent(1, "open", oc)
	check("pin: clicking again lays them out", not st._hidden(places[1]) and st.inside(oc).is_empty())
	var den: int = st.cards.keys().filter(func(c): return st.cards[c].does == "house")[0]
	st.intent(1, "open", st.card_of[st.hub])
	st.intent(1, "open", st.card_of[st.hub])
	check("pin: the safehouse starts pinned and stays out when the office is put away", st.cards[den].has("pin") and not st._hidden(den))
	st.intent(1, "mark", places[0])
	check("mark: a second click clears it", not st.cards[places[0]].has("pin"))
	# 线索板上别人的卡也能标记：那家收起的时候它留着
	var theirs: int = st.world.orgs[1]
	var m1: int = outside("person", 1)
	var m2: int = outside("place", 1)
	st.intent(1, "mark", m1)
	st.intent(1, "open", st.card_of[theirs])
	check("mark: on the clue board a marked card stays out when its organisation is folded; the rest go in", st.folded.has(theirs) and not st._hidden(m1) and st._hidden(m2))
	st.intent(1, "open", st.card_of[theirs])
	check("mark: unfolded, all of it is back", not st.folded.has(theirs) and not st._hidden(m2))
	st.intent(1, "mark", m1)
	# 主张名下的几家藏得深：从外面通进去的每一条线，外面那一头都是带锁的
	var deep := true
	var ways := 0
	for sd in range(1, 13):
		var w2: Dictionary = Gen.generate(sd)
		var inner := {}
		for o2 in w2.orgs:
			if int(w2.objs[o2].level) >= Defs.CAUSE_FROM:
				inner[o2] = true
				for eid in Gen.slot_edges(w2, o2, "pos"):
					inner[Gen.other(w2.edges[eid], o2)] = true
		for eid in w2.edges:
			var e2: Dictionary = w2.edges[eid]
			if e2.rel != "part" and inner.has(e2.a) != inner.has(e2.b):
				ways += 1
				deep = deep and not Gen.can_see(e2, e2.b if inner.has(e2.a) else e2.a) and Gen.can_see(e2, e2.a if inner.has(e2.a) else e2.b)
	check("deep: every way from outside into an organisation under the creed is kept from the outside end (%d ways in 12 worlds)" % ways, deep and ways >= 12)
	var names := {}
	for sd in range(1, 30):
		var w: Dictionary = Gen.generate(sd)
		names[Loc.tx(str(w.objs[w.faction].name))] = true
	print("  阵营的名字出现过：", names.keys())
	check("bloc: its name is a creed; for now every world has the one prototype", names.size() == 1 and not names.keys().any(func(n): return str(n).begins_with("@") or str(n).begins_with("creed")))


func _sign() -> void:
	var seen_does := {}
	for sd in range(1, 40):
		var w: Dictionary = Gen.generate(sd)
		for org in w.orgs:
			var kindred: Dictionary = Defs.ORG_TYPES[w.objs[org].sub]
			if org == w.orgs[0]:      # 第一家没有招牌设施：多一处出素材的
				continue
			var mine: Array = w.objs.keys().filter(func(o): return w.objs[o].kind == "place" and w.objs[o].does == kindred.sign[1] and Gen.slot_edges(w, o, "owner").any(func(e): return Gen.other(w.edges[e], o) == org))
			if mine.size() != 1:
				check("sign: every organisation has exactly one place only its trade has", false)
				return
			seen_does[kindred.sign[1]] = true
	check("sign: every organisation has exactly one place only its trade has; all of them turn up", seen_does.size() == Defs.ORG_TYPES.size() - Defs.ASSEMBLERS.size() + 1 - 1)      # 有装配间的几行共用一种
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
	onto(need("chem"), dock)
	run(Defs.WORKS.dock.time + 0.5)
	var goods: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "goods")
	check("sign: a dock turns one material into three of the same", goods.size() == 3 and goods.all(func(g): return st.cards[g].mat == "chem"))
	st.intent(1, "take", a)
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	var ph: int = make.call("pharmacy")
	onto(a, ph)
	onto(goods[0], ph)
	onto(thing("force"), ph)
	run(Defs.WORKS.pharmacy.time + 0.5)
	for g in goods:
		if st.cards.has(g):
			st._remove_card(g)
	var dose: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.cards[c].sub == Defs.DOSE)
	check("sign: a pharmacy makes a dose that carries force, whoever does the work", dose.size() == 1 and st.cards[dose[0]].icon == "force" and int(st.carries(dose[0]).get("force", 0)) == Defs.THING_PTS + 1)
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
	check("grow: five organisations, levels one to five; the small ones are nobody's, the rest are under the creed", st.world.orgs.size() == 10 and st.world.orgs.map(func(o): return int(st.world.objs[o].level)) == Defs.LEVELS and Defs.LEVELS.slice(0, 5) == [1, 2, 3, 4, 5]
		and st.seats(st.world.faction) == st.world.orgs.filter(func(o): return int(st.world.objs[o].level) >= Defs.CAUSE_FROM) and st.seats(st.world.faction).size() >= 4)
	var a := agent()
	st._send(st.world.orgs[4], a)
	check("grow: before the command post stands even the largest sends one, and a weak one", st.hunts.size() == 1 and st.points(st.hunts.keys()[0]) == Defs.HUNT_CALM)
	for h in st.hunts.keys():
		st._call_off(h)
	hq()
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
	var crew0: int = st.my_people().size() + st.my_staff().size()
	var h0: int = st.hunts.keys()[0]
	plain(h0)
	st.cards[a].icons = {"talk": 50}
	onto(a, h0)
	run(Defs.TAKE_TIME + 0.5)
	check("grow: someone sent after you, talked round, leaves and is not yours", not st.cards.has(h0) and st.my_people().size() + st.my_staff().size() == crew0)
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
		run(Defs.RANSOM_WAIT + 0.5)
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
		if w.orgs.size() != Defs.LEVELS.size() or not Gen.check(w).is_empty():
			check("grow: every world is sound with ten organisations", false)
			return


func _talent() -> void:
	for sd in [1, 2, 3, 4, 5, 6]:      # 第一件委托结了：线索板上放出第一个有底子的人
		fresh(sd)
		st.stage = Defs.S_TAKE
		st.stage_t = Defs.STAGE_HOLD
		st.tale.taken = 2
		st._next_stage()
		check("talent: the part about recruiting puts someone with the makings on the board (world %d)" % sd, st.stage == Defs.S_HIRE
			and st.cards.keys().any(func(c): return st.cards[c].type == "person" and not st.cards[c].own and st.cards[c].has("able") and not st._hidden(c)))
	fresh()
	st.stage = Defs.S_DONE      # 第二次说服是引导以后的事；引导里说服一次就成（下面另测）
	var star := -1
	var plain_two := false
	for obj in st.world.objs:
		var o: Dictionary = st.world.objs[obj]
		if o.kind == "person" and not o.get("able", false) and not o.icons.is_empty() and o.icons.values()[0] >= 2:
			plain_two = true
		if star == -1 and o.kind == "person" and not st.gone.has(obj) and not st.card_of.has(obj) and st.org_of(obj) != -1 and o.get("able", false):
			star = st._put(obj, Defs.BOARD.get_center())
	plain(star)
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
		and st.snapshot().ex[star].dots == [rounds + Defs.RECRUIT_EXTRA, 0, 0, 0, ""])
	check("able: what counts is drawn like on any other card: what they answer to, force left out", st.snapshot().ex[star].takes == ["talk", "cash"])
	var boss_ := star
	st.cards[boss_].sub = "负责人"      # 负责人认声望和权谋，不收现金
	var three := hire("talk", rounds + Defs.RECRUIT_EXTRA - 1)
	st._give("cash", 1, Defs.DESK)
	onto(st.purse()[-1], three)
	st.intent(1, "take", three)
	var sn: Dictionary = st.snapshot()
	check("able: one who takes no cash is one point short, and is not ringed", sn.ex[boss_].takes == ["talk", "plot"] and sn.ex[boss_].can[1] == rounds + Defs.RECRUIT_EXTRA - 1
		and sn.ex[boss_].use[1] == ["talk"] and not sn.drops[1].has(st.cards[boss_].stack))
	plain(boss_)
	sn = st.snapshot()
	check("able: one who takes cash is won over by the same stack, and is ringed", sn.ex[boss_].can[1] == rounds + Defs.RECRUIT_EXTRA and sn.ex[boss_].use[1].has("cash") and sn.drops[1].has(st.cards[boss_].stack))
	st.intent(1, "drop", null)
	for c3 in st.stacks[st.cards[three].stack].cards.duplicate():
		st._drop_card(c3)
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
			st.cards[who].sub = PLAIN.person      # 抽到谁都行：换成认声望的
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
	_piles()


## 做出来的卡自己叠成一摞；再长下去会压住下面的卡，才挨着另起一摞
func _piles() -> void:
	fresh()
	var a := thing("plot")
	st._to(st.cards[a].stack, Vector2(2400, 1300))
	for i in 3:
		thing("plot")
	var pile: int = st.cards[a].stack
	check("pile: made things of one kind stack by themselves", st.stacks[pile].cards.size() == 4)
	var gun := thing("force")
	check("pile: another kind starts its own", st.cards[gun].stack != pile and st.stacks[pile].cards.size() == 4)
	# 下面放一张：只剩再叠一张的地方
	st._to(st.cards[gun].stack, Vector2(2400, 1300 + Defs.CARD_H + Defs.STRIP * 4 + 10))
	thing("plot")
	check("pile: it grows until it would cover the card below", st.stacks[pile].cards.size() == 5)
	var b := thing("plot")
	var next: int = st.cards[b].stack
	check("pile: then a new one starts right beside it", next != pile and st.stacks[pile].cards.size() == 5 \
		and st.card_pos(b) == Vector2(2400 + Defs.DESK_STEP.x, 1300))
	thing("plot")
	check("pile: and the new one grows", st.stacks[next].cards.size() == 2)
	# 旁边挨得很近的卡不算挡着；拿在手里路过的也不算
	st._to(st.cards[gun].stack, Vector2(2400 - Defs.CARD_W - 1, 1300))
	thing("plot")
	check("pile: a neighbour at its side does not stop it", st.stacks[pile].cards.size() == 6)
	st.intent(1, "take", gun)
	st.intent(1, "move", Vector2(2400, 1300 + Defs.CARD_H + Defs.STRIP * 5 + 10))
	thing("plot")
	check("pile: nor does a card held over it", st.stacks[pile].cards.size() == 7)
	st.intent(1, "take", a)
	var c := thing("plot")
	check("pile: a pile in someone's hand is left alone", st.stacks[pile].cards.size() == 7 and st.cards[c].stack == next)
	st.intent(1, "drop", null)
	# 黑市那一栏挪到了它下面：不往栏里长
	st._to(st.cards[gun].stack, Vector2(2900, 1900))
	st.zones[1] = Vector2(2380, 1300 + Defs.CARD_H + Defs.STRIP * 6 + 10) - Defs.SHOP.position
	thing("plot")
	check("pile: it does not grow into a column moved below it", st.stacks[pile].cards.size() == 7)
	st.zones[1] = Vector2.ZERO
	thing("plot")
	check("pile: and grows again once the column is gone", st.stacks[pile].cards.size() == 8)
	# 名字不同的不混；被追踪的现金和普通现金不混；方法各是各的
	st._give("item", 1, Vector2.ZERO, "plot", {"name": "@made.vault", "sub": Defs.WORKS.vault.made})
	var fake: int = st.cards.keys()[-1]
	check("pile: things with a name of their own do not mix", st.stacks[st.cards[fake].stack].cards == [fake])
	st._give_marked(2, Vector2.ZERO)
	st._give("cash", 1, Vector2.ZERO)
	check("pile: traced cash and clean cash do not mix", st.stacks.values().all(func(s): \
		return s.cards.filter(func(k): return st.cards[k].has("marked")).size() in [0, s.cards.size()]))
	for i in Defs.STACK_MAX * 2:
		thing("tech")
	check("pile: no pile is taller than the limit", st.stacks.values().all(func(s): return s.cards.size() <= Defs.STACK_MAX))
	for x in st.stacks:
		for y in st.stacks:
			if x < y and st._stack_rect(st.stacks[x]).intersects(st._stack_rect(st.stacks[y])) and st.stacks[x].cards.any(func(k): return st.cards[k].icon == "tech"):
				check("pile: piles do not cover anything", false)

	_near()
	_change()


## 付账剩下的、没花掉的：同一处拿来的同种卡在原处叠回一摞，不散开，也不飞去别的摞（作者 2027-01-02）
func _change() -> void:
	for price_ in [0, 3]:      # 白送的一张不花；要价 3 的退两张
		fresh()
		st.stage = Defs.S_DONE
		st._stock()
		var good: int = st.cards.keys().filter(func(x): return st.cards[x].has("offer"))[0]
		st.cards[good].erase("fame")
		st.cards[good].erase("must")
		st.cards[good].erase("free")
		if price_ == 0:
			st.cards[good].free = true
		st.cards[good].level = price_ - 1
		for c in st.purse():
			st._remove_card(c)
		var spot: Vector2 = st._desk_near(Vector2(2400, 1300), Defs.STACK_MAX)
		var far: Vector2 = spot + Vector2(Defs.DESK_STEP.x * 3, 0)
		var other := coin()
		st._to(st.cards[other].stack, far)
		var mine_: Array = []
		for i in 5:
			mine_.append(st._make("cash"))
		var sid: int = st._new_stack(spot)
		for c in mine_:
			st._add_to_stack(c, sid)
		var a := agent()
		onto(a, good)
		st.intent(1, "take", mine_[0])
		st.intent(1, "move", st.card_pos(good))
		st.intent(1, "drop", null)
		check("change: the cash went along (%d)" % price_, st.base(mine_[0]) == good)
		run(Defs.TAKE_TIME + 0.5)
		var back: Array = mine_.filter(func(c): return st.cards.has(c))
		check("change: bought, the rest comes back (%d)" % price_, st.cards[good].own and back.size() == 5 - price_)
		check("change: in one pile, where it was (%d)" % price_, st.stacks[st.cards[back[0]].stack].cards == back and st.card_pos(back[0]) == spot)
		check("change: not onto another pile (%d)" % price_, st.stacks[st.cards[other].stack].cards == [other])


## 新出的卡就近落位：飞进最近的同种一摞；附近没有，就落在产出的地方旁边（作者 2027-01-01）
func _near() -> void:
	fresh()
	var l := thing("plot")
	st._to(st.cards[l].stack, Vector2(2400, 1300))
	var r: int = st._make("item", "plot")
	st._add_to_stack(r, st._new_stack(Vector2(3240, 1300)))
	var left: int = st.cards[l].stack
	var right: int = st.cards[r].stack
	st._give("item", 1, Vector2(3100, 1700), "plot")
	st._give("item", 2, Vector2(2300, 1700), "plot")
	check("near: a made thing flies to the nearest pile of its kind", st.stacks[right].cards.size() == 2 and st.stacks[left].cards.size() == 3)
	while st.stacks[left].cards.size() < Defs.STACK_MAX:
		st._add_to_stack(st._make("item", "plot"), left)
	st._give("item", 1, Vector2(2300, 1700), "plot")
	var over: int = st.cards.keys()[-1]
	check("near: that one full, it flies to the next nearest", st.cards[over].stack == right)
	while st.stacks[right].cards.size() < Defs.STACK_MAX:
		st._add_to_stack(st._make("item", "plot"), right)
	st._give("item", 1, Vector2(2300, 1700), "plot")
	over = st.cards.keys()[-1]
	check("near: all full, a new one starts beside the nearest", not [left, right].has(st.cards[over].stack) \
		and st.card_pos(over).distance_to(Vector2(2400, 1300)) <= Defs.DESK_STEP.x + 1.0)
	fresh()
	for c in st.cards.keys():      # 桌上没有同类：落在出它的那张卡旁边
		if st.cards.has(c) and st.cards[c].type == "goods":
			st._remove_card(c)
	var yard: int = st._new_card("place", "x")
	st.cards[yard].own = true
	st._add_to_stack(yard, st._new_stack(Vector2(2700, 1500)))
	st._give("goods", 1, st.card_center(yard), "chem")
	var out: int = st.cards.keys()[-1]
	check("near: the first of its kind lands right beside what made it", st.card_pos(out).distance_to(Vector2(2700, 1500)) <= Defs.DESK_STEP.y + 1.0)
	# 眼前几排摆满了，请一摞现金给筹建卡让位：整摞挪到放得下的地方，不压着谁
	fresh()
	for c in st.cards.keys():
		if st.cards.has(c) and st.cards[c].own and st.cards[c].type == "cash":
			st._remove_card(c)
	var wad: int = st._new_stack(Defs.DESK if not st._blocked(Defs.DESK, 5) else st._desk_spot(5))
	for i in 5:
		st._add_to_stack(st._make("cash"), wad)
	var front := Vector2(st.stacks[wad].x, st.stacks[wad].y)
	for i in 12:
		st._add_to_stack(st._new_card("place", "x"), st._new_stack(st._desk_spot()))
	st._add_to_stack(st._new_card("place", "x"), st._new_stack(st._seen_spot()))
	check("near: a pile that gives up its place for a plan covers nothing", Vector2(st.stacks[wad].x, st.stacks[wad].y) != front \
		and st.stacks.keys().all(func(i): return i == wad or st._hidden(st.stacks[i].cards[0]) or not st._stack_rect(st.stacks[i]).intersects(st._stack_rect(st.stacks[wad]))))
	# 别人的组织摆开：挨着的回原位，散在远处的收到它身边
	fresh()
	var org := -1
	for o in st.world.orgs:
		if st.seats(o).size() >= 3 and not st.gone.has(o) and (org == -1 or st.seats(o).size() > st.seats(org).size()):
			org = o
	var oc: int = st._put(org, Defs.BOARD.get_center())
	for o in st.seats(org):
		st._put(o, Defs.BOARD.get_center())
	for c in st.cards.keys():      # 只留这一家，数得清
		if not st.cards[c].own and c != oc and st.cards[c].obj != -1 and st.org_of(st.cards[c].obj) != org and st.cards[c].type != "job":
			st._to(st.cards[c].stack, Vector2(40, 2200))
	st._to(st.cards[oc].stack, Defs.BOARD.position + Defs.BOARD_PAD + Defs.BOARD_STEP * Vector2(1, 1))
	var kin: Array = st._members(org)
	var beside: Vector2 = st.card_pos(oc) + Vector2(Defs.BOARD_STEP.x, 0)
	for i in kin.size():      # 一张挨着它，别的都在老远
		st._to(st.cards[kin[i]].stack, beside if i == 0 else Vector2(20 + 140 * i, 1900))
	st.fold(oc)
	check("near: they all go in", st.folded.has(org) and kin.size() >= 3)
	st.fold(oc)
	check("near: opened, the one beside it is back where it was", st.card_pos(kin[0]) == beside)
	check("near: and the ones far away are gathered round it", kin.all(func(c): return st.card_pos(c).distance_to(st.card_pos(oc)) < Defs.BOARD_STEP.length() * 2.1))
	check("near: none on top of another", kin.all(func(c): return kin.all(func(d): return c == d or not st._stack_rect(st.stacks[st.cards[c].stack]).intersects(st._stack_rect(st.stacks[st.cards[d].stack])))))
	var laid: Array = kin.map(func(c): return st.card_pos(c))
	st.fold(oc)
	st.fold(oc)
	check("near: closed and opened again, nothing has moved", laid == kin.map(func(c): return st.card_pos(c)))
	# 亲手拖过的回原处，别的照旧就近（作者 2027-01-01）
	var far_one: int = kin[1]
	st.intent(1, "take", far_one)
	st.intent(1, "move", Vector2(700, 1700))
	st.intent(1, "drop", null)
	st.fold(oc)
	st._to(st.cards[oc].stack, st.card_pos(oc) + Vector2(0, Defs.BOARD_STEP.y))
	st.fold(oc)
	check("laid: the one you dragged away comes back to where you put it", st.card_pos(far_one) == Vector2(700, 1700))
	check("laid: the others are gathered round the organisation", kin.all(func(c): return c == far_one or st.card_pos(c).distance_to(st.card_pos(oc)) < Defs.BOARD_STEP.length() * 2.1))
	st.fold(oc)
	var squat: int = st._new_card("person", "x")
	st._add_to_stack(squat, st._new_stack(Vector2(700, 1700)))
	st.fold(oc)
	var nudged: Vector2 = st.card_pos(far_one)
	check("laid: its place taken, it lands beside it", nudged != Vector2(700, 1700) and nudged.distance_to(Vector2(700, 1700)) < Defs.BOARD_STEP.length() * 1.6)
	st._remove_card(squat)
	var shift: Vector2 = st.board_rect().position
	st.intent(1, "zone", [0, Vector2(60, 40)])
	shift = st.board_rect().position - shift
	nudged = st.card_pos(far_one)
	st.fold(oc)
	st.fold(oc)
	check("laid: it still counts after the board is moved", shift != Vector2.ZERO and st.card_pos(far_one) == nudged)
	st.fold(oc)
	st.intent(1, "zone", [0, Vector2(-60, -40)])
	var moved_to: Vector2 = st.card_pos(far_one)
	st.fold(oc)
	check("laid: and when the board is moved while it is in", st.card_pos(far_one) == moved_to and moved_to != nudged)
	# 你自己的组织也一样
	var home_: int = st.card_of[st.hub]
	var clerk_ := hire("talk")
	var mate_ := hire("plot")
	st.cards[clerk_].staff = true
	st.cards[mate_].staff = true
	st.intent(1, "take", clerk_)
	st.intent(1, "move", Vector2(3100, 1900))
	st.intent(1, "drop", null)
	st._to(st.cards[mate_].stack, Vector2(3100, 2150))
	if not st.inside(home_).is_empty():      # 里面本来就收着人手：先摆出来
		st.fold(home_)
	st.fold(home_)
	check("laid: both staff go in", st.boxed.has(clerk_) and st.boxed.has(mate_))
	st.fold(home_)
	check("laid: your own: the one you dragged goes back, the other comes out beside the agency", st.card_pos(clerk_) == Vector2(3100, 1900) \
		and st.card_pos(mate_).distance_to(st.card_pos(home_)) < st.card_pos(mate_).distance_to(Vector2(3100, 2150)))
	# 正在挪的那一摞先放到桌子外面，板子不跟着伸过去
	var rim: Rect2 = st.board_rect()
	st.stacks[st.cards[kin[0]].stack].x = -9999.0
	check("near: the board does not stretch after a card being moved", st.board_rect().position.x >= minf(rim.position.x, Defs.BOARD.position.x))


## 按住标题挪线索板、黑市、收购：上面的卡一起走，不压别的栏，不出桌子
func _zones() -> void:
	fresh()
	var boxes := func() -> Array:
		return range(3).filter(func(k): return st._zone_shown(k)).map(func(k): return st.zone_rect(k))
	var apart := func() -> bool:
		var b: Array = boxes.call()
		return range(b.size()).all(func(i): return Rect2(Vector2.ZERO, Defs.TABLE_SIZE).encloses(b[i]) and range(i).all(func(j): return not b[i].intersects(b[j])))
	var market: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	var shop: Vector2 = st.zone_rect(1).position
	var at: Vector2 = st.card_pos(market)
	var near := Vector2(400, 340)
	var mine := coin()
	st._to(st.cards[mine].stack, shop + near + Vector2(40, 60))
	st.intent(1, "zone", [1, near])
	var step: Vector2 = st.zone_rect(1).position - shop
	check("zones: the market goes where its title is dragged", step.distance_to(near) < 40.0 and apart.call())
	check("zones: the cards on it go along", st.card_pos(market) == at + step)
	check("zones: a card of yours that was in the way makes room", st.mine(mine) and not st.zone_rect(1).intersects(Rect2(st.card_pos(mine), Vector2(Defs.CARD_W, Defs.CARD_H))))
	st.stage = Defs.S_DONE
	if not st._zone_shown(2):
		st._orders([])
	shop = st.zone_rect(1).position
	st.intent(1, "zone", [1, Vector2(0, 200)])
	check("zones: the purchase orders make way for the market", st._zone_shown(2) and st.zone_rect(1).position == shop + Vector2(0, 200) and apart.call())
	st._stock()
	var offers: Array = st.cards.keys().filter(func(c): return st.cards[c].has("offer"))
	# 收购没露面的时候跟着黑市走；露面时底下有你的卡，让开
	for x in st.cards.keys():
		if st.cards.has(x) and st.cards[x].has("asks"):
			st._remove_card(x)
	var under := coin()
	st._to(st.cards[under].stack, st.zone_rect(2).position + Vector2(200, 60))
	st._orders([])
	check("zones: the purchase orders do not come up over a card of yours", st._zone_shown(2) and not st.zone_rect(2).intersects(Rect2(st.card_pos(under), Vector2(Defs.CARD_W, Defs.CARD_H))))
	check("zones: new goods are laid out on the market where it is now", not offers.is_empty() and offers.all(func(c): return st.zone_rect(1).has_point(st.card_center(c))))
	fresh()
	var theirs: Array = st.cards.keys().filter(func(c): return not st.cards[c].own and st.cards[c].obj != -1)
	var was: Array = theirs.map(func(c): return st.card_pos(c))
	var board: Rect2 = st.board_rect()
	st.intent(1, "zone", [0, Vector2(150, 120)])
	step = st.board_rect().position - board.position
	check("zones: the clue board moves with everything on it", step != Vector2.ZERO and range(theirs.size()).all(func(i): return st.card_pos(theirs[i]) == was[i] + step) and apart.call())
	var one: int = theirs[0]
	st.intent(1, "take", one)
	st.intent(1, "move", Vector2(st._edge() + 300.0, 900))
	st.intent(1, "drop", null)
	check("zones: someone else's card still stays on the board", st.card_center(one).x < st._edge())
	check("zones: a new clue is dealt onto it", st.board_rect().has_point(st._board_spot(st.board_rect().get_center()) + Vector2(10, 10)))
	# 收起来的一家，因为新线索自己摆开：原来的位置被占了就让开
	for org_ in st.world.orgs:
		if not st.card_of.has(org_) or st._members(org_).is_empty():
			continue
		st.fold(st.card_of[org_])
		if not st.folded.has(org_):
			continue
		var back: int = st._members(org_)[0]
		var block: int = st._new_card("person", "x")
		st._add_to_stack(block, st._new_stack(st.card_pos(back)))
		st._unfold(org_)
		check("fold: opened again, nobody lands on a card that took the place", st.card_pos(back) != st.card_pos(block))
		st._remove_card(block)
		break
	st.intent(1, "zone", [0, Vector2(-9999, -9999)])
	check("zones: it cannot leave the table", apart.call())
	# 板子在最右边，又有别人的卡在最左边：整张桌子都算板子，你的新卡照样不压着别的卡
	fresh()
	st.intent(1, "zone", [0, Vector2(9999, 0)])
	var far_off: int = st.cards.keys().filter(func(c): return not st.cards[c].own and st.cards[c].obj != -1 and st.base(c) == c and not st._hidden(c))[0]
	st._to(st.cards[far_off].stack, Vector2(40, 400))
	var clear := true
	for i in 30:
		var spot: Vector2 = st._desk_spot()
		clear = clear and not st._blocked(spot)
		st._add_to_stack(st._new_card("item", "x"), st._new_stack(spot))
	check("zones: with no room left on your side, a new card still lands on nothing", clear)
	fresh()
	st.intent(1, "zone", [0, st.zone_rect(1).position - st.board_rect().position])
	check("zones: nor cover another one", apart.call())
	var kept: Array = st.zones.duplicate()
	var two = State.new(99)
	check("zones: saved with the game", two.restore(bytes_to_var(var_to_bytes(st.dump()))) and two.zones == kept)
	for bad in [null, [], [7, Vector2.ONE], [-1, Vector2.ONE], [1, Vector2(NAN, 0)], [1, "x"], ["a", Vector2.ONE]]:
		st.intent(1, "zone", bad)
	check("zones: nonsense moves nothing", st.zones == kept)
	st.reset()
	check("zones: a new world starts in the usual place", st.zones.all(func(z): return z == Vector2.ZERO))


## 左栏写的每次清查要付多少，和到时候真收的一样
func _upkeep() -> void:
	fresh()
	hire("tech", 2)
	hire("force", 3)
	var pupil := hire("talk", 4)
	var all_: int = st.upkeep()
	st.cards[pupil].train = 30.0
	check("upkeep: someone still in training costs nothing", all_ - st.upkeep() == st.points(pupil))
	for i in 20:
		coin()
	var had: int = st.purse().size()
	var due: int = st.snapshot().upkeep
	st._payday()
	check("upkeep: the left column says what the sweep then takes (%d)" % due, due > 0 and had - st.purse().size() == due)


## 开场从头走到指定的地方：接头 → 他的死 → 设备拿安全屋、现金说服保安 → 追查 → 蛰伏
func _opening(until: int, two := false) -> void:
	st = State.new(7)
	if two:
		st.intent(2, "cursor", Vector2.ZERO)
	var a := agent()
	onto(a, st.stranger)
	run(Defs.TAKE_TIME + 0.5)
	st.intent(1, "link", [a, st.stranger, st.open_slots(st.stranger)[0]])
	run(Defs.PROBE_TIME + 0.5)
	var oc: int = st.card_of[st.hub]
	onto(oc, st.job.card)
	for i in 2:
		st.intent(1, "link", [a, oc, st.open_slots(oc)[0]])
		run(Defs.PROBE_TIME + 0.5)
	if until < Defs.S_TAIL:
		return
	var den := seat(func(c): return c.does == "house")
	onto(a, den)
	onto(gear(), den)
	run(Defs.TAKE_TIME + 0.5)
	var guard := seat(func(c): return c.sub == Defs.CLERK)
	onto(a, guard)
	while st.price(guard) > st.power(guard, st.stacks[st.cards[guard].stack].cards.filter(func(c): return c != guard))[0] and not st.purse().is_empty():
		onto(st.purse().filter(func(c): return st.base(c) != guard)[-1], guard)
	run(Defs.TAKE_TIME + 0.5)


func seat(want: Callable) -> int:
	for c in st.cards:
		if want.call(st.cards[c]):
			return c
	return -1


## 开场给的那套设备
func gear() -> int:
	return seat(func(c): return c.own and c.type == "item" and c.icon == Defs.CASE_GEAR)


func primer() -> int:
	var c := thing("tech")
	st.cards[c].merge({"icon": "", "sub": Defs.PRIMER}, true)
	return c


## 指挥所建成了
func hq() -> void:
	st.world.objs[st.hub].hq = {"plot": 12}


func said() -> Array:
	return st.lesson().map(func(m): return Loc.tx(m))


func _intro() -> void:
	st = State.new(7)
	var man: int = st.stranger
	var a := agent()
	check("opening: it starts with a stranger, no commission, no cash, no office", st.stage == Defs.S_MEET and st.cards.has(man) and st.job.is_empty() and st.purse().is_empty()
		and st.takeable(man) and st.price(man) == 1 and st.hub == -1 and st.cards.size() == 2)
	check("opening: there is no black market yet", not st.cards.values().any(func(c): return c.does == "market") and not st.snapshot().boards.has(1))
	run(3.0)
	check("opening: nothing arrives until they have met", st.job.is_empty() and not st.cards.values().any(func(c): return c.type == "job"))
	onto(a, man)
	run(Defs.TAKE_TIME + 0.5)
	check("opening: meet him and he dies; nothing is handed over", st.stage == Defs.S_CASE and st.cards.has(man) and st.cards[man].has("dead") and not st.cards[man].own and not st.takeable(man)
		and st.purse().is_empty() and st.my_people().size() == 1 and st.tale.get("taken", 0) == 0 and not st.card_of.has(st.hub))
	check("opening: his death is the first case, and his card can be looked into", not st.job.is_empty() and st.job.subject == st.cards[man].obj and st.open_slots(man).size() == 1
		and st.card_pos(man).x < Defs.BOARD.end.x)
	st.intent(1, "link", [a, man, st.open_slots(man)[0]])
	run(Defs.PROBE_TIME + 0.5)
	var oc: int = st.card_of.get(st.hub, -1)
	check("opening: a thread to him brings out the office he worked for", oc != -1 and not st.cards[oc].own and st.answers().has(oc))
	check("marks: an organization shows one mark per position still hidden", st.probes_left(oc) == 2 and int(st.snapshot().ex[oc].dots[1]) == 2)
	onto(oc, st.job.card)
	check("opening: the office closes the case and turns up the retainer and the equipment; it is not counted as a commission", st.job.is_empty() and st.purse().size() == Defs.CASE_CASH and gear() != -1
		and st.jobs_done == 0 and st.picks.is_empty())
	run(Defs.JOB_GAP + 3.0)
	check("opening: no outside commission until the office is yours", st.job.is_empty() and st.stage == Defs.S_CASE)
	st.intent(1, "link", [a, oc, st.open_slots(oc)[0]])
	run(Defs.PROBE_TIME + 0.5)
	check("marks: one look, one mark fewer", st.probes_left(oc) == 1 and int(st.snapshot().ex[oc].dots[1]) == 1)
	var den := seat(func(c): return c.does == "house")
	check("opening: the first look turns up the safehouse, and the text is about it alone", den != -1 and seat(func(c): return c.sub == Defs.CLERK) == -1 and said() == [Loc.t("stage.-1.text.3")])
	# 安全屋：钱付不进去，一个人不够，加上设备正好
	onto(a, den)
	run(Defs.TAKE_TIME + 0.5)
	check("opening: the operative alone is not enough for the safehouse", not st.cards[den].own)
	check("opening: money does not count there", st.power(den, [a, st.purse()[-1]])[0] == st.power(den, [a])[0])
	check("opening: the equipment makes up the points", onto(gear(), den))
	run(Defs.TAKE_TIME + 0.5)
	check("opening: the safehouse is yours, by the equipment", st.cards[den].own and not st.cards[oc].own and st.stage == Defs.S_CASE)
	st.intent(1, "link", [a, oc, st.open_slots(oc)[0]])
	run(Defs.PROBE_TIME + 0.5)
	var guard := seat(func(c): return c.sub == Defs.CLERK)
	check("opening: the second look turns up the guard, and the text is about money", guard != -1 and said() == [Loc.t("stage.-1.text.4")] and st.probes_left(oc) == 0 and not st.snapshot().ex.get(oc, {}).has("dots"))
	st.intent(1, "link", [a, oc])
	check("marks: a card with no mark cannot be looked into", not st.busy(a))
	check("opening: the guard takes one kind of thing from you: standing and money", st.price(guard) - 1 <= Defs.CASE_CASH and st.price(guard) > 1)
	onto(a, guard)
	for i in st.price(guard) - 1:
		onto(st.purse().filter(func(c): return st.base(c) != guard)[-1], guard)
	run(Defs.TAKE_TIME + 0.5)
	check("opening: money wins over the guard; every position is yours and so is the office", st.cards[guard].own and st.cards[oc].own and st.stage == Defs.S_TAIL and st.card_pos(oc).x > Defs.BOARD.end.x)
	check("opening: still no outside commission: first someone comes looking", st.job.is_empty() and st.hunts.is_empty())

	# 追查：没赶上不会输；蛰伏以后取名
	run(Defs.TAIL_WAIT + 0.5)
	check("tail: someone comes looking for the operative", st.hunts.size() == 1 and st.hunts.values()[0].tied == a and st.cards[a].has("hot"))
	check("tail: the text names who is being looked for", said().size() == 1 and said()[0].contains(Loc.tx(st.cards[a].name)))
	run(float(Defs.HUNT[1][1]) + 1.0)
	check("tail: running out of time costs nothing here, the search goes on", st.result == "" and st.cards.has(a) and st.cards[a].own and st.hunts.size() == 1 and st.log.has("@log.tail_again"))
	var was: String = st.cards[a].name
	check("tail: a passport came with the search", _made(Defs.ID_KIT).size() == 1)
	check("tail: the safehouse takes them in", onto(a, den))
	run(Defs.LAY_FIRST + 0.5)
	check("tail: without the passport nothing happens", st.cards[a].has("hot") and st.naming.is_empty())
	check("tail: the safehouse takes the passport too", onto(kit(), den))
	run(Defs.LAY_FIRST + 0.5)
	check("tail: the passport is spent", _made(Defs.ID_KIT).is_empty())
	check("tail: gone to ground, the search breaks off and a new name is due", st.hunts.is_empty() and not st.cards[a].has("hot") and st.naming.size() == 1 and st.naming[0].cid == a and st.stage == Defs.S_TAIL)
	check("tail: a name is suggested, and the table says who is asked", st.cards[a].name != was and st.snapshot().naming == [[a, 1, was, st.cards[a].name]])
	run(5.0)
	check("tail: the game waits for the name", st.stage == Defs.S_TAIL and st.job.is_empty())
	st.intent(1, "name", [a, "  @夜莺 "])
	run(0.5)
	check("tail: the name is what the player typed, and the commissions begin", st.cards[a].name == "夜莺" and st.naming.is_empty() and st.stage == Defs.S_JOB
		and not st.job.is_empty() and Defs.ACCOUNTS.has(st.world.objs[st.job.subject].sub) and st.purse().size() >= Defs.START_CASH)
	check("tail: nothing done in the opening counts towards the later parts", st.tale.get("taken", 0) == 0 and st.tale.get("taken_place", 0) == 0 and st.boxed.get(guard, -1) == st.hub)

	# 空着就用替他起好的；两个人玩也只有一名特工被追查，只问送他去的那一位
	_opening(Defs.S_TAIL, true)
	run(Defs.TAIL_WAIT + 0.5)
	var hot: Array = st.my_people().filter(func(c): return st.cards[c].has("hot"))
	check("tail: with two players it is still one operative who is looked for", st.my_people().size() == 2 and hot.size() == 1 and st.hunts.size() == 1)
	den = seat(func(c): return c.does == "house")
	st.intent(2, "take", hot[0])
	st.intent(2, "move", st.card_pos(den) + Vector2(4, 6))
	st.intent(2, "drop", null)
	onto(kit(), den)
	run(Defs.LAY_FIRST + 0.5)
	check("tail: only the player who sent them is asked", st.naming.size() == 1 and st.naming[0].peer == 2)
	var given: String = st.cards[hot[0]].name
	st.intent(2, "name", [hot[0], "   "])
	run(0.5)
	check("tail: left blank, the suggested name stays", st.cards[hot[0]].name == given and st.naming.is_empty() and st.stage == Defs.S_JOB)
	_opening(Defs.S_TAIL, true)
	run(Defs.TAIL_WAIT + 0.5)
	hot = st.my_people().filter(func(c): return st.cards[c].has("hot"))
	den = seat(func(c): return c.does == "house")
	st.intent(2, "take", hot[0])
	st.intent(2, "move", st.card_pos(den) + Vector2(4, 6))
	st.intent(2, "drop", null)
	onto(kit(), den)
	run(Defs.LAY_FIRST + 0.5)
	st.intent(2, "leave", null)
	run(0.5)
	check("tail: if that player leaves, the game does not wait for them", st.naming.is_empty() and st.stage == Defs.S_JOB)

	# 第一个案子不交，先把事务所拿到手：案子不会自己办成
	st = State.new(7)
	a = agent()
	onto(a, st.stranger)
	run(Defs.TAKE_TIME + 0.5)
	st.intent(1, "link", [a, st.stranger, st.open_slots(st.stranger)[0]])
	run(Defs.PROBE_TIME + 0.5)
	oc = st.card_of.get(st.hub, -1)
	for i in 2:
		st.intent(1, "link", [a, oc, st.open_slots(oc)[0]])
		run(Defs.PROBE_TIME + 0.5)
	st.cards[a].icons = {"talk": 9, "tech": 9}
	for c in st.cards.keys():
		if st.takeable(c) and st.cards[c].obj != -1 and st.org_of(st.cards[c].obj) == st.hub:
			onto(a, c)
			run(Defs.TAKE_TIME + 0.5)
	check("case: taking the office does not close the first case by itself", st.cards[oc].own and st.stage == Defs.S_TAIL and st.job.get("case", false) and st.cards.has(st.job.card))
	onto(oc, st.job.card)
	check("case: it closes when the answer is put on it", not st.job.get("case", false) and st.log.has("@log.case"))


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
	check("3 one kind: standing and a weapon do not add up", st.power(outside("place", 1), [a, gun]).max() <= Defs.THING_PTS)
	check("3 method: with one, only force counts, neither standing nor cash", st.power(t2, [a, gun, mk]) == [0, Defs.THING_PTS] and st.power(t2, [a, gun, mk, coin()]) == [0, Defs.THING_PTS])
	st.cards[a].icons = {"talk": 9}
	st.cards[t2].level = 4
	check("3 method: standing alone does not carry out a killing, with or without a weapon too small for it", st.power(t2, [a])[0] >= st.price(t2)
		and st.reach(t2, [a, mk]) == 0 and st.reach(t2, [a, gun, mk]) < st.price(t2))
	st.cards[t2].level = 0
	_guard_shown()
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
	for k in st.hunts.keys():
		st._call_off(k)
	# 来杀的
	var b := hire("talk", 1)
	st._send(org1, b)
	h = st.hunts.keys()[0]
	st.cards[h].icons = {"force": 2}
	onto(gun, b)
	run(Defs.HUNT_TIME + 0.5)
	check("7 strike: one who carries force kills, weapon on them or not", not st.cards.has(b) and st.tale.get("killed", 0) == 1 and st.tale.get("repelled", 0) == 0)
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
	st.stage = Defs.S_DONE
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
		st._drop_card(x)      # 酬劳里有的是世界里的一处地点：连它的记录一起收走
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
		st.cards[bombed].does = "src_parts"
		st.got[st.cards[bombed].obj] = true
		st._to(st.cards[bombed].stack, st._desk_spot())
		var wk := hire("tech", 1)
		st.cards[wk].erase("staff")
		onto(wk, bombed)
		check("idle: a place works while nobody is after it", st.job_at(st.cards[bombed].stack) == "src_parts")
		st._send(oz1, bombed)
		var hz5: int = st.hunts.keys().filter(func(k): return st.hunts[k].tied == bombed)[0]
		check("idle: a place somebody is after stops working", st.job_at(st.cards[bombed].stack) == "")
		st.cards[hz5].sub = Defs.BOMBER
		st.cards[hz5].icons = {"force": 9}
		run(float(Defs.HUNT[int(st.world.objs[oz1].level)][1]) + 0.5)
		check("bomb: a bomber does not take the place back, it is gone; the person in it lives", not st.cards.has(bombed) and st.cards.has(wk))
		for k in st.hunts.keys():
			st._call_off(k)
	var tz6 := hire("plot", 1)
	st.cards[tz6].icons = {"force": 50}
	st.cards[tz6].erase("staff")
	st.cards[tz6].hot = true
	var hand6 := hire("plot", 1)
	st.cards[hand6].staff = true
	var was6 := [st.world.objs[oz1].sub, st.world.objs[oz1].level, st.stage]
	st.world.objs[oz1].sub = Defs.ORG_TYPES.keys().filter(func(k): return Defs.ORG_TYPES[k].icon == "force")[0]
	st.world.objs[oz1].level = Defs.SNIPER_LEVEL
	var hq6: bool = st.world.objs[st.hub].has("hq")      # 指挥所建成以后，来人才按那一家的级别算
	st.world.objs[st.hub].hq = true
	var roles6 := []
	for who6 in [hand6, tz6]:
		st._send_one(oz1, who6, 30.0)
		roles6.append(st.cards[st.hunts.keys()[-1]].sub)
	check("sniper: sent only after an operative; a hand gets a plain killer", st._menace(oz1) >= Defs.SNIPER_LEVEL and roles6 == [Defs.HUNTER, Defs.SNIPER])
	if not hq6:
		st.world.objs[st.hub].erase("hq")
	st.world.objs[oz1].sub = was6[0]
	st.world.objs[oz1].level = was6[1]
	for k in st.hunts.keys():
		st._call_off(k)
	st._drop_card(hand6)
	st._send(oz1, tz6)
	var hz6: int = st.hunts.keys()[0]
	st.cards[hz6].sub = Defs.SNIPER
	st.cards[hz6].icons = {"force": 1}
	var rich := hire("talk", 50)
	st.cards[rich].erase("staff")
	check("sniper: nothing counts on him: no price, nothing to say, nothing to bring", not st.takeable(hz6) and st.accepts(hz6, []).is_empty() and not st.snapshot().ex[hz6].has("dots") and not onto(rich, hz6))
	var den6 := site("house")
	check("sniper: the one he is after can go into a safehouse", onto(tz6, den6) and st.sheltered(tz6))
	run(st.hunts[hz6].left + 0.5)
	check("sniper: in a safehouse when he is done, he finds no shot and leaves", st.cards.has(tz6) and not st.hunts.has(hz6) and int(st.tale.get("sheltered", 0)) == 1)
	st._home([tz6])
	for k in st.hunts.keys():
		st._call_off(k)
	st._send(oz1, tz6)
	hz6 = st.hunts.keys()[0]
	st.cards[hz6].sub = Defs.SNIPER
	st.cards[hz6].icons = {"force": 1}
	var vest: int = gizmo("armor")
	onto(vest, tz6)
	run(st.hunts[hz6].left + 0.5)
	check("sniper: armour still takes one shot", st.cards.has(tz6) and not st.cards.has(vest) and not st.hunts.has(hz6))
	for k in st.hunts.keys():
		st._call_off(k)
	st._send(oz1, tz6)
	hz6 = st.hunts.keys()[0]
	st.cards[hz6].sub = Defs.SNIPER
	st.cards[hz6].icons = {"force": 1}
	run(st.hunts[hz6].left + 0.5)
	check("sniper: out in the open, force does not hold him off", not st.cards.has(tz6))
	for k in st.hunts.keys():
		st._call_off(k)
	# 来人一开始身份不明：拉线查明
	var keep_stage: int = st.stage
	st.stage = Defs.S_DONE
	var tzq := hire("talk", 1)
	var agq := hire("talk", 2)
	st.cards[agq].erase("staff")
	st.world.objs[oz1].erase("rival")
	st._send_one(oz1, tzq, 60.0)
	var hzq: int = st.hunts.keys()[-1]
	var snapq: Dictionary = st.snapshot()
	var rowq: Array = snapq.stacks.filter(func(x): return x.c[0][0] == hzq)[0].c[0]
	check("unknown: whoever comes is not identified: no name, nothing he carries, nothing he takes, no word of what he will do",
		st.unknown(hzq) and rowq[6] == "@hunt.unknown" and rowq[9][1] == "" and snapq.ex[hzq].get("unknown", false) and not snapq.ex[hzq].has("icons")
		and int(snapq.ex[hzq].q) >= 1 and st._lines(hzq).contains("note.hunt.unknown") and Loc.t("hunt.unknown") != "hunt.unknown")
	st.intent(1, "link", [agq, hzq])
	check("unknown: an operative pulls a thread to him", st.links.values().any(func(l): return l.a == agq and l.b == hzq and l.slot == "hunt"))
	run(Defs.PROBE_TIME + 0.5)
	snapq = st.snapshot()
	rowq = snapq.stacks.filter(func(x): return x.c[0][0] == hzq)[0].c[0]
	check("unknown: once looked into he is known: name, what he carries, what he will do", not st.unknown(hzq) and rowq[6] == st.cards[hzq].name and snapq.ex[hzq].has("icons")
		and not snapq.ex[hzq].has("unknown") and not st._lines(hzq).contains("note.hunt.unknown") and int(st.tale.get("identified", 0)) == 1)
	for k in st.hunts.keys():
		st._call_off(k)
	st.stage = Defs.S_TAIL
	st._send_one(oz1, tzq, 60.0)
	check("unknown: the one in the opening is known from the start", not st.unknown(st.hunts.keys()[-1]))
	for k in st.hunts.keys():
		st._call_off(k)
	st.stage = keep_stage
	st._drop_card(agq)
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
	check("foe: the card shows only what works on them", st.accepts(foe, []) == ["force"] and st.snapshot().ex[foe].takes == ["force"] and st.snapshot().ex[foe].get("foe", false))
	st._to(st.cards[foe].stack, st._board_spot(st.board_rect().get_center()))
	st.cards[fa].home = st.card_pos(fa)
	check("foe: force alone moves nothing", onto(fa, foe) and st.reach(foe, [fa]) == 0)
	run(Defs.TAKE_TIME * 2.0)
	check("foe: and they are still there", st.cards.has(foe) and not st.cards[foe].own)
	onto(kl, foe)
	run(Defs.TAKE_TIME * 2.0)
	check("foe: with a killing method they are removed", not st.cards.has(foe) and st.cards.has(kl))
	# 方法和名声用不掉：收东西的地方不收，旁边有货也只卖货
	for does in ["market", "depot", "exchange"]:
		var buyer_: int = -1
		for x in st.cards:
			if st.cards[x].does == does and st.cards[x].own:      # 板上别人的那一处不算
				buyer_ = x
		if buyer_ == -1:
			buyer_ = st._new_card("place", does)
			st.cards[buyer_].own = true
			st.cards[buyer_].does = does
			st._add_to_stack(buyer_, st._new_stack(st._desk_spot()))
		var renown: int = st._make("item", "talk")
		st.cards[renown].fame = "charm"
		st._add_to_stack(renown, st._new_stack(st._desk_spot()))
		var purse_: int = st.purse().size()
		check("keep: %s takes no method and no renown" % does, not onto(kl, buyer_) and not onto(renown, buyer_))
		run(Defs.WORK_TIME * 2.0)
		check("keep: %s sells neither" % does, st.cards.has(kl) and st.cards.has(renown) and st.purse().size() == purse_)
		st._remove_card(renown)
		if does != "market":
			st._remove_card(buyer_)
	st._remove_card(ab)
	st._remove_card(kl)
	# 黑市的货
	st.stage = Defs.S_DONE
	st._stock()
	var shelf := func() -> Array: return st.cards.keys().filter(func(x): return st.cards[x].has("offer"))
	check("shop: the black market lays out goods for cash", shelf.call().size() == int(Defs.SHOP_TIERS[0].offers) and shelf.call().all(func(x): return not st.cards[x].own and st.wants(x).any == ["cash"]))
	var good: int = shelf.call()[0]
	st.cards[good].erase("fame")      # 要名声的货另有一条测试
	st.cards[good].erase("free")      # 白送的那一件另有一条测试
	st.cards[good].level = 3      # 抽到哪一件都行：价定成手里付得起的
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
	if st.cards[good].type == "place":      # 刚买的要是一处能进货的设施，货架已经长了：换成不相干的，只看下面这一处
		st.cards[good].does = "src_parts"
	st._stock()
	check("shop: a new lot every sweep, as many as the market's level shows; one of them is free", shelf.call().size() == int(Defs.SHOP_TIERS[0].offers) and not shelf.call().has(good) \
		and shelf.call().filter(func(c): return st.cards[c].has("free") and st.price(c) == 0).size() == 1)
	check("shop: goods of a higher market level are not on the shelf yet", shelf.call().all(func(c): return not ["民用车间", "精工车间", "电子车间", "装配间", "制毒间", "机房"].has(st.cards[c].sub)))
	var had_yard: int = st._pay_card({"what": "place", "does": "src_parts", "sub": "零件库"})      # 干同一件事的地点已经有了，货架和酬劳里就不再来一处
	st.cards[had_yard].own = true
	st._add_to_stack(had_yard, st._new_stack(st._own_spot("place")))
	for x in st.cards.keys():      # 货架是抽的：正摆着的那一处也算有了，先收走，只看手里有没有
		if st.cards.has(x) and st.cards[x].has("offer") and st.cards[x].does == "press":
			st._remove_card(x)
	check("same: a place like one you hold is not offered again; another kind still is", st._same_place({"what": "place", "does": "src_parts"}) and not st._same_place({"what": "place", "does": "press"}) and not st._same_place({"what": "goods"}))
	var again := false
	for i in 40:
		st._stock()
		again = again or st.cards.values().any(func(c): return c.has("offer") and c.does == "src_parts")
	check("same: forty lots later the shelf still has not brought a second one", not again)
	st._remove_card(had_yard)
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
			if r.does == "src_parts":
				onto(w2, oc)
				check("shop: a place bought there works like any other", st.job_at(st.cards[oc].stack) == "src_parts")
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
	var step2: int = 2 * 3 * Defs.XP_STEP
	st._xp(ag, step2 - 1)
	check("xp: experience piles up; not enough, no level", st.cards[ag].icons == {"talk": 2} and int(st.cards[ag].xp) == step2 - 1 and st.xp_need(ag) == step2)
	st._xp(ag, 1)
	check("xp: enough, and the one thing they do goes up", st.cards[ag].icons == {"talk": 3} and int(st.cards[ag].xp) == 0)
	check("xp: each level costs more than the last", st.xp_need(ag) > step2)
	st._xp(ag, 999)
	check("xp: an office takes its people no further than its limit; what they learned waits", st.points(ag) == Defs.LEVEL_CAP[0] and int(st.cards[ag].xp) == st.xp_need(ag))
	check("xp: nor does a primer", st._quick([primer()], st.cards[ag].stack) != "primer")
	st.world.objs[st.hub].hq = {"tech": 12}      # 指挥所建成了
	st._xp(ag, 0)
	check("xp: at three, the next level is a second skill", st.cards[ag].icons.size() == 2 and int(st.cards[ag].icons.talk) == 3 and st.points(ag) == 4)
	for i in 6:
		st._xp(ag, st.xp_need(ag))
	check("xp: never more than two skills", st.cards[ag].icons.size() == Defs.SKILLS_MAX and st.points(ag) == Defs.LEVEL_CAP[1])
	check("xp: it is written on the card's detail", str(st._lines(ag)).contains("note.xp"))
	st._drop_card(ag)
	st.world.objs[st.hub].erase("hq")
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
	for route0 in Defs.MOODS:      # 三条路线当作得的一样多：走在前面的来得慢，另有一条测试
		st.tale["mood_" + route0] = 0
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
	for route in Defs.MOODS:      # 这条测试看的是攒够分就来：三条路线当作得的一样多
		st.tale["mood_" + route] = 0
	var calm_was: int = st.tale.get("path_calm", 0)
	st._deed("make", Vector2.ZERO, "test.thing")
	var calm_once: int = st.tale.get("path_calm", 0)
	st.tale["path_calm"] = 0
	st._deed("make", Vector2.ZERO, "test.thing")
	check("path: making a kind of thing counts the first time only", (calm_once > calm_was or moods.call("calm").size() == 2) and int(st.tale.get("path_calm", 0)) == 0)
	st.tale["mood_charm"] = 50
	st.tale["path_charm"] = 1
	var ahead := 0
	for i in 40:
		st.tale["path_charm"] = 1
		var n0: int = moods.call("charm").size()
		st._deed("rescue", Vector2.ZERO)
		ahead += moods.call("charm").size() - n0
		st.tale["mood_charm"] = 50
	check("path: the route far ahead of the others comes slowly %d" % ahead, ahead <= 6)
	for x in st.cards.keys().filter(func(k): return st.cards[k].get("mood", "") == "charm"):
		st._remove_card(x)
	for route2 in Defs.MOODS:
		st.tale["mood_" + route2] = 0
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
	st.cards[den2].level = 1 + Defs.FAME_LESS      # 价比两张现金多 FAME_LESS
	onto(coin(), den2)
	onto(coin(), den2)
	run(Defs.TAKE_TIME + 0.5)
	check("repute: short of the price, not bought", not st.cards[den2].own)
	check("repute: the matching repute goes onto the deal", onto(fames.call("cold")[0], den2))
	run(Defs.TAKE_TIME + 0.5)
	check("repute: with it the same cash is enough, and the repute is kept", st.cards[den2].own and fames.call("cold").size() >= 1)
	var den3: int = st._pay_card({"what": "place", "does": "cook", "sub": "制毒间"})
	st.cards[den3].merge({"own": false, "offer": true, "fame": "cold", "level": 1}, true)
	st._add_to_stack(den3, st._new_stack(st._desk_spot()))
	onto(b3, den3)
	onto(coin(), den3)
	onto(coin(), den3)
	run(Defs.TAKE_TIME + 0.5)
	check("repute: without it, paying the full price still buys", st.cards[den3].own)
	# 不法的人：说服要带冷酷
	var crook := outside("person")
	for o in range(1, st.world.orgs.size()):      # 第一家的人都用过了，就找别家的
		if crook == -1:
			crook = outside("person", o)
	st.cards[crook].erase("foe")      # 抽到主张名下的人也行：这里只看行业
	var crook_org: int = st.org_of(st.cards[crook].obj)
	var was_sub: String = st.world.objs[crook_org].sub
	st.world.objs[crook_org].sub = Defs.OUTLAW[0]
	var talker := hire("talk", 1)
	st.cards[talker].erase("staff")
	st.cards[talker].icons = {"talk": 30}
	check("outlaw: persuasion counts on an outlaw like on anyone", st.outlaw(crook) and st.accepts(crook, [talker]).has("talk") and st.power(crook, [talker])[0] == 30)
	check("outlaw: Coldness carried makes it easier", st.power(crook, [talker, fames.call("cold")[0]])[0] >= 30 + Defs.FAME_LESS)
	st.world.objs[crook_org].sub = "bank"
	check("outlaw: anyone else is persuaded as before", not st.outlaw(crook) and st.accepts(crook, [talker]).has("talk"))
	st.world.objs[crook_org].sub = was_sub
	check("repute: Progress and Prestige each open a kind of goods", Defs.OFFERS.any(func(r): return r.get("fame", "") == "calm") and Defs.OFFERS.any(func(r): return r.get("fame", "") == "charm"))
	st._drop_card(talker)
	# 一次性手机、护甲
	var hotman := hire("talk", 1)
	st.cards[hotman].erase("staff")
	st._expose(hotman, -1)
	var phone: int = st._pay_card({"what": "thing", "key": "idkit", "sub": Defs.ID_KIT})
	st.cards[phone].own = true
	st._add_to_stack(phone, st._new_stack(st._own_spot("item")))
	check("identity: one of yours is exposed and someone is on the way", st.cards[hotman].has("hot") and st.hunts.values().any(func(x): return x.tied == hotman))
	check("identity: a passport is an everyday thing, a mask a rare one", not st.rare(phone) and Defs.RARE_SUBS.has(Defs.MASK))
	onto(phone, hotman)
	check("identity: stacked on him, nothing happens: it is carried", st.cards[hotman].has("hot") and st.cards.has(phone) and st.base(phone) == hotman)
	onto(hotman, st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].does == "house")[0])
	run(Defs.LAY_TIME + 0.5)
	check("identity: taken to the safehouse, the exposure ends after a while and it is spent", not st.cards[hotman].has("hot") and not st.cards.has(phone) and not st.hunts.values().any(func(x): return x.tied == hotman))
	var vestc: int = st._pay_card({"what": "thing", "key": "armor", "sub": Defs.ARMOR})
	st.cards[vestc].own = true
	st._add_to_stack(vestc, st._new_stack(st._own_spot("item")))
	check("armour: it goes onto a person", onto(vestc, hotman))
	var org_k: int = st.world.orgs.filter(func(o): return not st.owned(o))[0]
	st._send(org_k, hotman)
	var killer: int = st.hunts.keys().filter(func(x): return st.hunts[x].tied == hotman)[0]
	st.cards[killer].icons = {"force": 9}
	st.cards[killer].sub = Defs.HUNTER
	st._strike(killer)
	check("armour: it stops one attempt on his life, and is spent", st.cards.has(hotman) and st.cards[hotman].own and not st.cards.has(vestc) and not st.hunts.has(killer))
	for hq8 in st.hunts.keys():
		st._call_off(hq8)
		st.hunts.erase(hq8)
	st._drop_card(hotman)
	# 人脉
	for tsub in Defs.TIES:
		var had_t: Array = st.cards.keys()
		var tie: int = st._pay_card({"what": "thing", "key": "tie", "sub": tsub})
		st.cards[tie].own = true
		st._add_to_stack(tie, st._new_stack(st._own_spot("item")))
		var rare_t: bool = st.rare(tie)
		onto(tie, agent())
		var on_agent: bool = st.cards.has(tie)
		if st.cards.has(tie):
			st._home([tie])
		onto(tie, st.card_of[st.hub])
		var waits: bool = st.cards.has(tie)
		run(Defs.TIE_TIME + 0.5)
		var came: Array = st.cards.keys().filter(func(c): return not had_t.has(c) and st.cards.has(c) and st.cards[c].type == "person")
		check("tie: %s is rare, does nothing on an agent; left on your organisation for a while, it is spent and brings one able person of its kind" % tsub, rare_t and on_agent and waits and not st.cards.has(tie) and came.size() == 1 and st.cards[came[0]].own and st.cards[came[0]].get("able", false) and st.cards[came[0]].icons == {Defs.TIES[tsub]: Defs.TIE_PTS})
		for c in came:
			st._drop_card(c)
	# 稀有的东西：反器材步枪、外骨骼、金条、速成手册
	var rows5: Array = Defs.PAY_LATE.filter(func(r): return r.what == "thing" and ["amr", "exosuit", "bullion", "primer", "drone"].has(r.key))
	var got5 := {}
	for r5 in rows5:
		var c5: int = st._pay_card(r5)
		st.cards[c5].own = true
		st._add_to_stack(c5, st._new_stack(st._own_spot("item")))
		got5[r5.key] = c5
	check("rare things: all five are on the list and all are rare", got5.size() == 5 and got5.values().all(func(c): return st.rare(c)))
	check("rare things: the rifle and the exosuit carry more force than a plain weapon", int(st.carries(got5.amr).get("force", 0)) > int(st.carries(got5.exosuit).get("force", 0)) and int(st.carries(got5.exosuit).get("force", 0)) >= Defs.RARE_THING)
	check("rare things: a gold bar carries no skill and sells for more than anything else", st.cards[got5.bullion].icon == "" and Defs.WORTH[st.cards[got5.bullion].sub] == Defs.WORTH.values().max())
	var pupil := agent()
	var lv0: int = st.points(pupil)
	st.cards[pupil].icons = {"talk": 1}
	lv0 = 1
	onto(got5.primer, pupil)
	check("rare things: a crash course raises one of your agents a level and is spent", st.points(pupil) == lv0 + 1 and not st.cards.has(got5.primer))
	var mk5: int = st.cards.keys().filter(func(x): return st.cards[x].does == "market")[0]
	var cold_n := func() -> int: return int(st.tale.get("path_cold", 0)) + 100 * st.cards.values().filter(func(c): return c.get("mood", "") == "cold").size()
	var cold0: int = cold_n.call()
	var purse5: int = st.purse().size()
	onto(got5.bullion, mk5)
	run(6.0)
	check("gold: sold at the black market it pays its worth and leaves no ill name", not st.cards.has(got5.bullion) and st.purse().size() == purse5 + Defs.WORTH["金条"] and cold_n.call() == cold0)
	for hs in Defs.WORTH.keys().filter(func(k): return not Defs.ILLICIT.has(k)):
		var hc: int = st._pay_card({"what": "thing", "key": "x", "sub": hs})
		st.cards[hc].own = true
		st._add_to_stack(hc, st._new_stack(st._own_spot("item")))
		onto(hc, mk5)
		run(6.0)
	check("gold: nor does any other thing of worth that is not contraband", cold_n.call() == cold0)
	var pl5: int = st._pay_card({"what": "thing", "key": "plasma", "sub": "血浆"})
	st.cards[pl5].own = true
	st._add_to_stack(pl5, st._new_stack(st._own_spot("item")))
	onto(pl5, mk5)
	run(6.0)
	check("gold: contraband sold there still does", cold_n.call() > cold0)
	for k5 in ["amr", "exosuit", "drone"]:
		st._drop_card(got5[k5])
	# 金库：和账户一类，认武力和技术，拿下得金条
	var vts: Array = st.world.objs.keys().filter(func(o): return Defs.VAULTS.has(st.world.objs[o].sub) and st.world.objs[o].kind == "item")
	var banks_n: int = st.world.orgs.filter(func(o): return Defs.ORG_TYPES.has(st.world.objs[o].sub) and Defs.ORG_TYPES[st.world.objs[o].sub].has("keeps")).size()
	check("vault: every house of a trade that keeps one has one", vts.size() == banks_n)
	check("vault: it yields to force and to technology, and to nothing else", Defs.accepts("item", "金库") == Defs.VAULT_BY)
	if vts.is_empty():      # 这个世界里没有那一行：现造一个
		var nv: int = Gen._obj(st.world, "item", "金库 0001", "金库")
		Gen._edge(st.world, "owns_i", st.world.orgs[1], nv, "直接名下")
		vts = [nv]
	if not vts.is_empty():
		var vc: int = st.card_of[vts[0]] if st.card_of.has(vts[0]) else st._put(vts[0], Defs.BOARD.get_center())
		var cracker := hire("tech", 1)
		st.cards[cracker].erase("staff")
		st.cards[cracker].icons = {"tech": 50}
		var bars0: int = st.cards.values().filter(func(c): return c.sub == "金条").size()
		st.world.objs[st.cards[vc].obj].watch = false      # 这里只看金条，不看警戒
		onto(cracker, vc)
		run(Defs.TAKE_TIME + 0.5)
		check("vault: cracked, it is gone and its gold bars are yours", not st.cards.has(vc) and st.cards.values().filter(func(c): return c.sub == "金条" and c.own).size() > bars0)
		for c in st.cards.keys():
			if st.cards[c].sub == "金条":
				st._drop_card(c)
		st._drop_card(cracker)
	# 用时按收益定
	var tm := func(d: String) -> float: return float(Defs.WORKS[d].time)
	var two_same: Dictionary = Defs.recipes("shop_tech").filter(func(r): return r.out == "item")[0]
	var per := func(d: String, pay: float) -> float: return pay / float(Defs.WORKS[d].time)
	check("time: what takes longest still pays most by the second", per.call("cook", Defs.WORTH[Defs.WORKS.cook.made]) > 2.9 * 1.0 / float(two_same.time) and per.call("rig", Defs.WORTH[Defs.WORKS.rig.made]) == per.call("cook", Defs.WORTH[Defs.WORKS.cook.made]) and float(Defs.recipes("press")[0].n) / float(Defs.recipes("press")[0].time) == per.call("cook", Defs.WORTH[Defs.WORKS.cook.made]))
	check("time: nothing on the shelf sells for more than it costs", Defs.OFFERS.all(func(r): return r.what != "made" or not Defs.WORTH.has(Defs.WORKS[r.does].made) or int(r.price) > int(Defs.WORTH[Defs.WORKS[r.does].made])) and Defs.OFFERS.all(func(r): return r.what != "thing" or not Defs.WORTH.has(r.sub) or int(r.price) >= int(Defs.WORTH[r.sub])))
	check("time: every job takes a whole number of steps", Defs.WORKS.keys().all(func(d): return Defs.recipes(d).all(func(r): return is_equal_approx(fmod(float(r.time), Defs.WORK_UNIT), 0.0))))
	check("time: a deal is quickest, a make is next, a dock takes longer, and what pays most takes longest", tm.call("market") < float(two_same.time) and tm.call("pharmacy") == float(two_same.time) and float(two_same.time) < tm.call("dock") and tm.call("dock") < tm.call("cook") and tm.call("cook") == tm.call("rig"))
	# 桌面这一侧的别人的卡：点一下还在原处
	st.stage = Defs.S_DONE
	st._stock()
	var off1: int = st.cards.keys().filter(func(x): return st.cards[x].has("offer"))[0]
	var at1: Vector2 = st.card_pos(off1)
	st.intent(1, "take", off1)
	st.intent(1, "drop", null)
	check("shop: a lot says what it costs in cash and nothing about skills", str(st._lines(off1)).contains(Loc.msg("note.offer", [st.price(off1)])) and not str(st._lines(off1)).contains(Loc.msg("note.price", [st.price(off1), st.solid(off1), 0])) and st.snapshot().ex[off1].get("offer", false))
	st.intent(1, "name", [agent(), "  @白鸦  "])
	check("name: your agent takes the name you give", st.cards[agent()].name == "白鸦" and st.snapshot().ex[agent()].get("names", false))
	st.intent(1, "name", [off1, "x"])
	check("name: a card that is not yours keeps its own", st.cards[off1].name != "x")
	# 称号：到 TITLE_AT 点才有；改名只动名字
	var ta := agent()
	var ta_icons: Dictionary = st.cards[ta].icons.duplicate()
	st.cards[ta].icons = {"talk": Defs.TITLE_AT - 2}
	st._level(ta)
	check("title: below the mark an operative has none", not st.cards[ta].has("title") and not st.snapshot().ex[ta].has("title"))
	st._level(ta)
	var tt: String = st.cards[ta].get("title", "")
	check("title: at the mark they earn one, shown apart from the name", tt.begins_with("@title.") and st.snapshot().ex[ta].get("title", "") == tt and st.cards[ta].name == "白鸦" and Loc.tx(st.called(ta)) == "【%s】白鸦" % Loc.tx(tt))
	st.intent(1, "name", [ta, "灰雀"])
	st._level(ta)
	check("title: a new name or another level leaves the title as it was", st.cards[ta].name == "灰雀" and st.cards[ta].title == tt)
	var seen_t := {}
	for l in Loc.LANGS:
		for id in Names.titles():
			seen_t["%s:%s" % [l, Names.title(id, l)]] = true
	check("title: every title is written in three languages, no two alike", seen_t.size() == Names.titles().size() * Loc.LANGS.size() and Names.titles().size() >= 30)
	st.cards[ta].icons = ta_icons
	var deck := {}
	for n in Names.titles().size() * 2:
		deck[Loc.tx(st.title_at(n))] = true
	check("title: no two in one game are alike, even past the end of the list", deck.size() == Names.titles().size() * 2 and Names.titles().size() >= 300)
	var th: int = st._new_card("person", "来人", -1)
	st._add_to_stack(th, st._new_stack(st.card_pos(ta) + Vector2(300, 0)))
	st.cards[th].icons = {"force": Defs.TITLE_AT}
	st._entitle(th)
	check("title: a stranger who is not after you gets none", not st.cards[th].has("title"))
	st.cards[th].foe = true
	st._entitle(th)
	check("title: someone set against you gets one, not the same as yours", st.cards[th].get("title", "") != "" and st.cards[th].title != tt and st.snapshot().ex[th].get("title", "") == st.cards[th].title)
	st._remove_card(th)
	check("line: every agent is tied to the office in the snapshot", st.my_people().all(func(a): return st.snapshot().mine.has([a, st.card_of[st.hub]])))
	if not st.hunts.is_empty():
		var hh: int = st.hunts.keys()[0]
		check("line: someone sent after you is tied to the house that sent him", not st.card_of.has(int(st.hunts[hh].org)) or st.snapshot().links.any(func(l): return l[0] == State.SENT_ID + hh))
	check("click: a lot on the shelf stays where it is", st.card_pos(off1).distance_to(at1) < 1.0 and at1.x > Defs.BOARD.end.x)
	for c in st.purse():
		st._remove_card(c)
	st._stock()
	var lots: Array = st.cards.keys().filter(func(c): return st.cards[c].has("offer") and st.stacks[st.cards[c].stack].cards.size() == 1)
	check("shelf: with empty pockets, nothing far out of reach is put out", not lots.is_empty() and lots.all(func(c): return st.price(c) <= Defs.OFFER_FLOOR))
	for i in 6:
		coin()
	st._stock()
	lots = st.cards.keys().filter(func(c): return st.cards[c].has("offer") and st.stacks[st.cards[c].stack].cards.size() == 1)
	check("shelf: with more cash, dearer lots come, still within reach", lots.all(func(c): return st.price(c) <= st.purse().size() + Defs.OFFER_REACH))
	var looks: Array = Defs.CARDS.values() + [Defs.DEAD_LOOK, Defs.CAPTIVE_LOOK, Defs.MOOD_LOOK, Defs.METHOD_LOOK, Defs.CAUSE_LOOK]
	check("text: every look a card can take has a name and a line of help", looks.all(func(d): return Loc.t("kind.%s.name" % d.kind) != "kind.%s.name" % d.kind and Loc.t("kind.%s.help" % d.kind) != "kind.%s.help" % d.kind))
	if st.cards.has(st.stranger) and st.cards[st.stranger].has("dead"):
		var dl: String = str(st._lines(st.stranger))
		check("dead: his card says so once, and says nothing about what he might be good for", dl.count("@note.dead") == 1 and not dl.contains("@note.unvetted"))
	check("dead: the stranger's card is marked dead", not st.cards.has(st.stranger) or st.snapshot().ex.get(st.stranger, {}).get("dead", false))
	var hid_org: Array = st.cards.keys().filter(func(x): return st.cards[x].type == "org" and not st.cards[x].own and st.seats(st.cards[x].obj).any(func(o): return not st.card_of.has(o) and not st.got.has(o)))
	if not hid_org.is_empty():
		var hn: int = st.seats(st.cards[hid_org[0]].obj).filter(func(o): return not st.card_of.has(o) and not st.got.has(o)).size()
		check("unseen: a house with places not yet found says how many", str(st._lines(hid_org[0])).contains(Loc.msg("note.unseen", [hn])))
	# 血浆当化学品用
	st.cards[den2].does = "cook"
	st._home(st.stacks[st.cards[den2].stack].cards.slice(1))
	var blood3: int = st._pay_card({"what": "thing", "key": "plasma", "sub": "血浆"})
	st.cards[blood3].own = true
	st._add_to_stack(blood3, st._new_stack(st._own_spot("item")))
	onto(hire("talk", 1), den2)
	onto(blood3, den2)
	run(Defs.WORKS.cook.time + 0.5)
	check("chem: plasma stands for two chemicals", not st.cards.has(blood3) and st.cards.values().any(func(c): return c.own and c.sub == Defs.WORKS.cook.made))
	for x in st.cards.keys().filter(func(k): return st.cards[k].sub == Defs.WORKS.cook.made):
		st._remove_card(x)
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
	check("order: a buy order hangs by the black market, for a thing on the table", slips.size() == int(Defs.SHOP_TIERS[0].orders) and st.cards[slips[0]].asks == "血浆")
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
	# 他带着方法去找来查他的那个人，叠在一起的时候对方动手（作者 2026-12-29：人卡在了暗杀卡上，拿不下来）
	for trade in ["plot", "talk"]:
		var goer := hire("tech", 1)
		st._send(org1, goer)
		h = st.hunts.keys()[0]
		st.cards[h].icons = {trade: 2}
		var tool_ := method("kill")
		onto(tool_, goer)
		onto(goer, h)
		st.intent(1, "take", tool_)      # 方法在上、人在下，和作者那一局一样
		st.intent(1, "move", Vector2(2400, 1500))
		st.intent(1, "drop", null)
		onto(goer, tool_)
		onto(tool_, h)
		if st.stacks[st.cards[h].stack].cards != [h, tool_, goer]:      # 单独一张方法叠不上来人：直接摆成这个样子
			for x in [tool_, goer]:
				var was_: int = st.cards[x].stack
				st.stacks[was_].cards.erase(x)
				if st.stacks[was_].cards.is_empty():
					st.stacks.erase(was_)
				st._add_to_stack(x, st.cards[h].stack)
		run(Defs.HUNT_TIME + 0.5)
		if trade == "talk":
			check("7 turn: he is turned while stacked on the one after him", st.cards.has(goer) and not st.cards[goer].own and not st.cards.has(h) and st.cards[tool_].stack != st.cards[goer].stack)
		else:
			check("7 abduct: he is held right under the one who took him, not under your cards", st.stacks[st.cards[h].stack].cards.slice(0, 2) == [h, goer])
			st.intent(1, "take", tool_)
			st.intent(1, "move", Vector2(2400, 1500))
			st.intent(1, "drop", null)
			check("7 abduct: your cards come off without him", st.stacks[st.cards[tool_].stack].cards == [tool_] and st.cards[goer].stack == st.cards[h].stack)
		for k in st.hunts.keys():
			st._call_off(k)
		for cq8 in st.cards.keys():
			st.cards[cq8].erase("hot")
		st.tale.erase("freed")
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
	check("7 paid: he takes the ransom and leaves, he is not yours", not st.cards.has(h) and not st.hunts.has(h) and st.cards.has(payer) and st.log.any(func(m): return m.contains("log.paid_off")))
	for k in st.hunts.keys():
		st._call_off(k)
	# 来查你的人是职业的：花钱、说服都只是让他走
	st._send(org1, c)
	h = st.hunts.keys()[0]
	plain(h)
	check("7 paid: his help says how to deal with him, not what he does once yours", st.snapshot().ex[h].get("sent", false) and Loc.has("kind.individual.sent"))
	var staff0: int = st.my_staff().size()
	var charm0: int = st.tale.get("deed_spare", 0)
	var coaxer := hire("talk", st.price(h) - 1)
	onto(coaxer, h)
	onto(coin(), h)
	run(Defs.TAKE_TIME + 0.5)
	check("7 paid: one card of cash to top it up is still paying, and he leaves", not st.cards.has(h) and st.hunts.is_empty() and st.my_staff().size() == staff0 and st.cards.has(coaxer) and st.cards[c].own)
	st._send(org1, c)
	h = st.hunts.keys()[0]
	plain(h)
	st.cards[coaxer].icons = {"talk": 50}
	onto(coaxer, h)
	run(Defs.TAKE_TIME + 0.5)
	check("7 paid: talking him round earns charm; paying him did not", st.tale.get("deed_spare", 0) == charm0 + 1)
	check("7 paid: talked round with no cash, he leaves just the same", not st.cards.has(h) and st.my_staff().size() == staff0 and st.log.any(func(m): return m.contains("log.sent_off")))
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
		st.cards[bc].erase("foe")      # 他要是已经敌对，就只认武力：这里查的是收手，不是敌对
		var envoy := hire("talk", 50)
		st.cards[envoy].icons = {"talk": 50, "plot": 50, "tech": 50}      # 派他来的人是什么身份跟着世界走：哪一样他认，就用哪一样
		onto(envoy, bc)
		run(Defs.TAKE_TIME + 0.5)
		check("7 call off: bring whoever sent him under control and he stands down", st.cards[bc].own and not st.cards.has(h) and st.tale.get("stood_down", 0) == 1 and st.cards[d].own)
	for k in st.hunts.keys():
		st._call_off(k)
	# 强夺来的地方，他们来夺回去
	var p := outside("place", 1)
	onto(hire("force", 50), p)
	run(Defs.TAKE_TIME + 0.5)
	check("6 red: a place taken by force is what they come for", st.cards[p].own and st.hunts.size() == 1 and st.hunts.values()[0].tied == p)
	for k in st.hunts.keys():      # 那家是哪一行跟着世界走；带武力的行业来的是爆破手（另有一段查），这里查的是夺回去
		st.cards[k].sub = Defs.HUNTER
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
	run(2.0)
	check("lie low: without a passport he stays exposed", st.cards[hot[0]].has("hot") and st.cards[hot[0]].name == old and not st.stacks[st.cards[den].stack].has("lay"))
	onto(kit(), den)
	run(Defs.LAY_TIME + 0.5)
	check("lie low: out under a new name, no longer exposed, nobody after them", not st.cards[hot[0]].has("hot") and st.cards[hot[0]].name != old and st.hunts.is_empty() and st.base(hot[0]) == hot[0])
	check("lie low: past the opening nobody is asked for a name; the table shows the change", st.naming.is_empty() and st.snapshot().naming.is_empty()
		and st.fx.any(func(f): return f[1] == "name" and f[4] == "%d|%s" % [hot[0], old]) and st.log.has(Loc.msg("log.cleaned", [old, st.cards[hot[0]].name])))
	# 清查时付清的解除暴露，来的人扑空；付不起的还暴露着，没人在查就再派人来
	st._expose(b, -1)
	check("8 sweep: exposed, with someone on the way", st.cards[b].has("hot") and st.hunts.values().any(func(h): return h.tied == b))
	check("8 sweep: the card says cover will end it", st._lines(b).contains("note.hot_person"))
	var name_b: String = st.cards[b].name
	st._use(st.purse(), Vector2.ZERO)
	for i in st.upkeep():
		coin()
	st.pay_left = 0.2
	run(0.5)
	check("8 sweep: cover paid in full ends the exposure, whoever was after them leaves, the name stays", not st.cards[b].has("hot") and not st.cards[a].has("hot")
		and st.hunts.is_empty() and st.cards[b].name == name_b and st.purse().is_empty() and st.tale.get("covered", 0) == 1)
	st.cards[b].hot = true
	st.pay_left = 0.2
	run(0.5)
	check("8 sweep: cover not paid: still exposed, and they send someone again", st.cards[a].has("hot") and st.cards[b].has("hot") and st.hunts.size() == 1 and st.hunts.values()[0].tied in [a, b])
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
	for k in st.hunts.keys():
		st._call_off(k)
	check("trail: once he stands down the trail goes cold", st.result == "" and not st.cards[office].has("hot") and st.hunts.is_empty())
	st._send(org1, office)
	run(float(Defs.HUNT[int(st.world.objs[org1].level)][1]) + 0.5)
	check("trail: they reach an unguarded office and you lose", st.result == "lose")
	# 两个来人盯着事务所，说服了一个，他走了；另一个死在守事务所的人手里：没有凭空多出人，日志写明是谁守住的、死的是谁
	fresh()
	st.cards[agent()].icons = {"talk": 50}
	var sender_org: int = st.world.orgs[2]
	hq()
	var desk_: int = st.card_of[st.hub]
	st._send(sender_org, desk_)
	var two_sent: Array = st.hunts.keys()
	for x in two_sent:
		st.hunts[x].tied = desk_
		st.cards[x].icons = {"force": 4}
		st.world.objs[st.cards[x].obj].able = false
	onto(agent(), two_sent[0])
	run(Defs.TAKE_TIME + 0.5)
	check("trail: one of the two is talked round and leaves; the office gains nobody", not st.cards.has(two_sent[0]) and st.hunts.has(two_sent[1]) and not st.boxed.has(two_sent[0]))
	var keeper := hire("force", 9)
	st.cards[keeper].staff = true
	st.boxed[keeper] = st.hub
	run(float(Defs.HUNT[int(st.world.objs[sender_org].level)][1]) + 0.5)
	check("trail: the other is left alone, and force inside the office does not stop him: it is found", st.result == "lose")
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
	check("manage: at each sweep it pays half its level, rounded up; most kinds pay traced cash", dirty.size() == st.income(oc) and st.income(oc) == ceili(int(st.world.objs[st.cards[oc].obj].level) / 2.0) and st.purse().size() == had - st.points(a))
	var t := outside("person", 1)
	check("traced cash: cannot be spent on anyone, and does not count as cover", st.power(t, [a, dirty[0]]) == st.power(t, [a]) and not st.purse().has(dirty[0]))
	den = st.cards.keys().filter(func(x): return st.cards[x].own and st.cards[x].does == "house")[0]
	onto(a, den)
	onto(dirty[0], den)
	had = st.purse().size()
	run(Defs.WASH_TIME + 0.5)
	check("traced cash: a person at the safehouse washes it into ordinary cash", not st.cards.has(dirty[0]) and st.purse().size() == had + 1)
	for x in dirty:
		if st.cards.has(x):
			st._remove_card(x)
	st.cards[oc].sub = "bank"
	had = st.purse().size()
	st.pay_left = 0.2
	run(0.5)
	check("manage: a bank pays ordinary cash", st.purse().size() == had + st.income(oc) - st.points(a) and not st.cards.values().any(func(x): return x.has("marked")))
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
	st.cards[dose].sub = Defs.QUIET[1]
	v = outside("person", 1)
	onto(a, v)
	onto(method("kill"), v)
	onto(dose, v)
	run(Defs.TAKE_TIME + 0.5)
	check("loud: a quiet means never exposes", not st.cards.has(v) and st.hunts.is_empty() and not st.cards[a].has("hot"))
	var sed := thing("force")
	st.cards[sed].sub = Defs.DOSE
	st.cards[a].icons = {"force": 9}
	v = outside("person", 2)
	var km := method("kill")
	check("balance: a thing with a use of its own carries less than a plain one", int(st.carries(sed).get("force", 0)) == Defs.THING_PTS - Defs.SPECIAL_LESS and int(st.carries(thing("force")).get("force", 0)) == Defs.THING_PTS)
	check("dose: it does not count toward a killing", st.tally(v, [a, km, sed]).all(func(r): return r[0] != sed or r[1] + r[2] == 0))
	check("dose: it is not the force a killing asks for either", st.method_for(v, [hire("talk", 1), km, sed]) == -1)
	check("dose: held without a way to take someone alive, it adds nothing to the sum", not st.total([hire("talk", 1), sed]).has("force") and int(st.total([hire("talk", 1), sed, method("abduct")]).get("force", 0)) == Defs.THING_PTS - Defs.SPECIAL_LESS)
	check("dose: it holds nobody off", st.might(sed) == 0)
	var am := method("abduct")
	check("dose: it counts toward taking someone alive", st.tally(v, [a, am, sed]).any(func(r): return r[0] == sed and r[1] + r[2] > 0))
	onto(a, v)
	onto(am, v)
	onto(sed, v)
	run(Defs.TAKE_TIME + 0.5)
	check("dose: and then nobody is exposed", st.cards[v].own and st.hunts.is_empty() and not st.cards[a].has("hot"))
	st.cards[a].icons = {"force": 9}
	var w := outside("item", 1, true)
	st.world.objs[st.cards[w].obj].watch = true
	check("guarded: not before the stage that teaches being looked for", not st.watched(w))
	st.stage = Defs.WATCH_STAGE
	for eid in st.world.adj[st.cards[w].obj]:
		st.seen.erase(eid)
	check("guarded: the card shows it", st.snapshot().ex[w].get("watch", false))
	var caller := hire("talk", 1)
	st.cards[caller].erase("staff")
	var caught := 0
	var spent_all := true
	for i in 40:
		var ph: int = st._pay_card({"what": "thing", "key": "burner", "sub": Defs.BURNER})
		st.cards[ph].own = true
		st._add_to_stack(ph, st._new_stack(st._own_spot("item")))
		onto(ph, caller)
		if st._touch_watched(caller, w):
			caught += 1
		spent_all = spent_all and not st.cards.has(ph)
		st.cards[caller].erase("hot")
		for hx in st.hunts.keys():
			st._call_off(hx)
			st.hunts.erase(hx)
	check("burner: carried while looking into a guarded card, it is spent, and mostly he is not traced", spent_all and caught > 0 and caught < 20 and not st.rare(st._pay_card({"what": "thing", "key": "burner", "sub": Defs.BURNER})))
	# 拿起绕得过警戒的人：那张卡的条纹变绿。没有线的人、只带手机的人不算
	var slip := func(who: int) -> Array:
		st.intent(1, "take", who)
		var out: Array = st.snapshot().ex[w].get("slip", [])
		st._to(st.cards[who].stack, st._desk_spot())
		st.stacks[st.cards[who].stack].holder = 0
		return out
	check("guarded: someone with no thread to it does not slip past", slip.call(caller).is_empty())
	var tie: int = st.world.next
	st.world.next += 1
	st.world.edges[tie] = {"id": tie, "rel": "handles", "a": st.cards[caller].obj, "b": st.cards[w].obj, "attr": "", "hide": ""}
	st.world.adj[st.cards[caller].obj] = st.world.adj.get(st.cards[caller].obj, []) + [tie]
	st.seen[tie] = true
	check("guarded: held, the one joined to it turns its border, for whoever holds him", slip.call(caller) == [1])
	check("guarded: put down, it is as before", not st.snapshot().ex[w].has("slip"))
	onto(caller, w)
	check("guarded: and it stays so once he is on it", st.snapshot().ex[w].get("slip", []).has(0))
	st._to(st.cards[w].stack, st._desk_spot())
	st.stacks[st.cards[w].stack].cards.erase(caller)
	st._add_to_stack(caller, st._new_stack(st._desk_spot()))
	st.seen.erase(tie)
	st._drop_card(caller)
	st.cards[a].icons = {"talk": 30, "tech": 30, "plot": 30}
	st.intent(1, "link", [a, w])
	run(Defs.PROBE_TIME * 5.0)
	check("guarded: looking into it exposes nobody", st.links.is_empty() and not st.cards[a].has("hot") and st.hunts.is_empty())
	var wo: int = st.cards[w].obj
	onto(a, w)
	run(Defs.TAKE_TIME + 0.5)
	check("guarded: taking it exposes whoever leads", st.got.has(wo) and st.cards[a].has("hot") and st.hunts.values().any(func(h): return h.tied == a))
	for hx in st.hunts.keys():
		st._call_off(hx)
	st.cards[a].erase("hot")
	# 带着假护照去拿警戒的卡：护照在半路用掉，这一回照样办完（2026-12-31 那一把在这里报错）
	var w2 := outside("item", 2, true)      # 另一家的：这一家剩下的账户后面还要用
	var w2o: int = st.cards[w2].obj
	st.world.objs[w2o].watch = true
	st.held.erase(w2o)
	for eid in st.world.adj[w2o]:
		st.seen.erase(eid)
	var pass_: int = st._pay_card({"what": "thing", "key": "mask", "sub": Defs.MASK})
	st.cards[pass_].own = true
	st._add_to_stack(pass_, st._new_stack(st._own_spot("item")))
	onto(pass_, a)
	onto(a, w2)
	run(Defs.TAKE_TIME + 0.5)
	check("guarded: a mask spent halfway through the take does not break it", st.got.has(w2o) and not st.cards.has(pass_) and not st.cards[a].has("hot"))
	var friend := outside("item", 1, true)
	var fo: int = st.cards[friend].obj
	st.world.objs[fo].watch = true
	st.held.erase(fo)
	var insider := hire("talk", 1)
	var ie: int = st.world.next
	st.world.next += 1
	st.world.edges[ie] = {"id": ie, "rel": "handles", "a": st.cards[insider].obj, "b": st.cards[friend].obj, "attr": "", "hide": ""}
	st.world.adj[st.cards[insider].obj].append(ie)
	st.world.adj[st.cards[friend].obj].append(ie)
	st.seen[ie] = true
	st.cards[insider].erase("staff")
	onto(a, friend)
	onto(insider, friend)
	var knows := st.tied(insider, friend) as bool
	run(Defs.TAKE_TIME + 0.5)
	check("guarded: with someone along who knows it, nobody is exposed", knows and st.got.has(fo) and not st.cards[a].has("hot") and st.hunts.is_empty())


# ---------------------------------------------------------------- 引导：指挥所建成以前，板是定好的

## 作者 2026-12-30：“一开始是一个假的线索板，由脚本安排好。玩家把这一串新人引导做完后，才开始引出更多公司和调查”
## “能得到的设施、钱、账户之类的也都是设定好的”“时间是正常流逝，但是不收那个掩护的钱”。种类和数量固定，名字每局生成。
func _guide() -> void:
	var shapes := {}
	var names := {}
	for seed_ in range(1, 13):
		var s2 = State.new(seed_)
		var first: int = s2.world.orgs[0]
		var kinds: Array = s2.seats(first).map(func(o): return "%s/%s" % [s2.world.objs[o].kind, s2.world.objs[o].get("does", "账户" if Defs.ACCOUNTS.has(s2.world.objs[o].sub) else "")])
		kinds.sort()
		shapes[[s2.world.objs[first].sub, int(s2.world.objs[first].level), kinds]] = true
		names[s2.world.objs[first].name] = true
	check("guide: the first organisation is the same sort with the same things in it in every world", shapes.size() == 1 and shapes.keys()[0][0] == Defs.FIRST_TYPE and shapes.keys()[0][1] == 1)
	check("guide: two people, two yards, a shop that makes passports of what they yield, one account and one thing", shapes.keys()[0][2] == ["item/", "item/账户", "person/", "person/", "place/shop_plot", "place/src_info", "place/" + str(Defs.FIRST_SRC.does)])
	check("guide: but who and where they are is made up each time", names.size() > 1)
	var sized = State.new(7)      # 组织有多大画在卡上：只看级别，只有三档
	var seen_sizes := {}
	for o in sized.world.orgs:
		if not sized.card_of.has(o):
			sized._put(o, sized._desk_spot())
		var level := int(sized.world.objs[o].level)
		seen_sizes[level] = sized.org_size(sized.card_of[o])
		var drawn: Dictionary = sized.snapshot().ex.get(sized.card_of[o], {})
		check("look: an organisation of level %d is drawn at its size" % level, int(drawn.get("size", 1)) == (3 if level >= Defs.RARE_ORG else 2 if level >= Defs.MID_ORG else 1))
	check("look: small, middling and large organisations all exist, and the middling ones are those that need a command post", seen_sizes.values().has(1) and seen_sizes.values().has(2) and seen_sizes.values().has(3) and Defs.WALL.keys().min() == Defs.MID_ORG)
	check("look: your own office has no size", sized.cards.keys().filter(func(c): return sized.cards[c].type == "org" and sized.cards[c].obj == -1).all(func(c): return sized.org_size(c) == 0))
	st = State.new(7)
	st.skip_intro()
	st.luck = 0.0
	var rest: Dictionary = st.world.rest
	var touches := func(eid: int) -> bool: return rest.has(st.world.edges[eid].a) or rest.has(st.world.edges[eid].b)
	var open_out := func() -> int:
		var n := 0
		for obj in st.world.objs:
			if not rest.has(obj):
				for slot in Defs.SLOTS.get({"person": "person", "place": "place", "item": "item", "org": "org"}[st.world.objs[obj].kind], []):
					n += st._unseen(obj, slot).filter(touches).size()
		return n
	check("guide: until the command post stands, nothing on the first organisation leads outside it", st.guided() and not rest.is_empty() and open_out.call() == 0)
	var asked := 0
	var strayed := 0
	for i in 60:      # 引导里的委托只问第一家的事，而且问得完
		if not st.job.is_empty():
			asked += 1
			if rest.has(st.job.subject) or st.job.all.keys().any(func(o): return rest.has(o)):
				strayed += 1
			st._remove_card(st.job.card)
			st.job = {}
		st._next_job()
		if st.job.is_empty():
			break
	check("guide: commissions ask only about the first organisation, and there are only so many", asked >= 2 and asked < 40 and strayed == 0 and st.job.is_empty())
	check("guide: nobody is charged for cover yet", st.pay_left < 0.0)
	# 酬劳是定好的：现金，和筹建第一级要的那两种东西
	fresh()
	var ans: int = st.job.all.keys()[0]
	st._learn(st.job.all[ans])
	onto(st.card_of[ans], st.job.card)
	var got_: Array = st.picks.map(func(sid): return st.cards[st.stacks[sid].cards[0]].icon if st.cards[st.stacks[sid].cards[0]].type == "item" else st.cards[st.stacks[sid].cards[0]].type)
	got_.sort()
	var want: Array = ["cash"] + Defs.HQ_FIRST
	want.sort()
	check("guide: the pay is set: cash, or one of the two things the command post will ask for", got_ == want)
	st._open_project()
	var plan: int = st.cards.keys().filter(func(c): return st.cards[c].does == "project")[0]
	check("guide: the first command post always asks for the same two", st.cards[plan].need.keys() == Defs.HQ_FIRST and st.cards[plan].need.values().all(func(n): return int(n) == Defs.HQ_PTS))
	# 引导做完：别家开始露面，委托先带向小的
	st.world.rest = rest
	st.stage = Defs.S_SWEEP
	st.world.objs[st.hub].hq = {"tech": 4}
	var off: Dictionary = st._off()
	var levels_off: Array = st.world.orgs.filter(func(o): return off.has(o)).map(func(o): return int(st.world.objs[o].level))
	check("guide: after it, commissions lead to the small organisations first and the largest stay out of them", not st.guided() and not levels_off.is_empty() and levels_off.all(func(l): return l > st.hq_tier() + Defs.JOB_LEVELS) \
		and st.world.orgs.filter(func(o): return not off.has(o)).all(func(o): return int(st.world.objs[o].level) <= st.hq_tier() + Defs.JOB_LEVELS))


# ---------------------------------------------------------------- 委托

func _jobs() -> void:
	fresh()      # 第一件办完、酬劳挑好，不用等满一段的时间（作者 2026-12-30 的日志：挑完以后干等了 12 秒）
	var first: int = st.job.all.keys()[0]
	st._learn(st.job.all[first])
	onto(st.card_of[first], st.job.card)
	run(1.0)
	check("stage: with the pay still unpicked, part one waits", st.stage == Defs.S_JOB and st.picks.size() == 3)
	st.intent(1, "take", st.stacks[st.picks[0]].cards[0])
	st.intent(1, "drop", null)
	run(0.5)
	check("stage: the first commission done and the pay picked, part two comes at once", st.stage == Defs.S_TAKE and st.stage_t < 1.0)
	st.stage = Defs.S_HIRE      # 招募那一段也不出委托（作者 2026-12-30：“找到任务和教程不对应，导致了困惑”）
	st.job_t = 0.0
	run(2.0)
	check("stage: no commission comes during the part about recruiting", st.stage == Defs.S_HIRE and st.job.is_empty())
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
	# 同一问不问第二次；已经有一个答案查明了的也不问（作者 2026-12-30 的日志：同一问连出两次，同一张卡交了两次）
	var again := 0
	var ready := 0
	var asked_n := 0
	for sd in range(1, 11):
		var w: Dictionary = Gen.generate(sd)
		var r := RandomNumberGenerator.new()
		r.seed = sd
		var used := {}
		var known_edges: Array = []
		var asked := {}
		for i in 60:
			var j: Dictionary = Gen.make_job(w, w.objs.keys(), known_edges, used, r)
			if j.is_empty():
				break
			asked_n += 1
			var all: Dictionary = Gen.answers(w, j.tpl, j.subject)
			again += 1 if asked.has([j.tpl, j.subject]) else 0
			ready += 1 if all.values().any(func(e): return known_edges.has(e)) else 0
			asked[[j.tpl, j.subject]] = true
			used[j.edge] = true
			known_edges.append(all.values()[all.size() - 1])      # 玩家交的不一定是挑中的那一个答案
	check("job: a question is not asked twice, nor when one of its answers is already known (%d asked, %d again, %d ready)" % [asked_n, again, ready], asked_n > 20 and again == 0 and ready == 0)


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
	check("end: the goal is a bloc with the larger organisations under it", st.seats(st.world.faction).size() < st.world.orgs.size() and st.seats(st.world.faction).has(last) and not st.seats(st.world.faction).has(st.world.orgs[0]))
	var other_org: int = st.world.orgs[-2]
	var other_final: int = st.seats(other_org).filter(func(o): return st.world.objs[o].kind == "person")[0]
	for org in st.world.orgs:      # 别的几家：除了第一家差一个人，都归你了
		if org == last:
			continue
		for o in st.seats(org):
			if o != other_final:
				st.got[o] = true
		if org != other_org:
			st.got[org] = true
	hq()
	st.world.objs[st.hub].tier = 9      # 名额够
	st._put(st.world.faction, Defs.BOARD.get_center())      # 主张已经露面
	st.world.objs[st.world.tech].watch = false
	onto(a, st._put(final, Defs.BOARD.get_center()))
	run(Defs.TAKE_TIME + 0.5)
	check("end: the biggest organisation alone is not a win", st.result == "" and st.got.has(last) and st.cards[st.card_of[last]].own)
	st.cards[a].icons = {"talk": 50}
	onto(a, st._put(other_final, Defs.BOARD.get_center()))
	run(Defs.TAKE_TIME + 0.5)
	check("end: every organisation under the bloc is yours, and you win", st.result == "win")


# ---------------------------------------------------------------- 教学的几段

## 这一段的条件满足了，走到下一段（跳过每段至少待的那一会儿）
func _step_on(set_: Dictionary, sweep := false) -> void:
	st.tale.merge(set_, true)
	if sweep:
		st.paydays += 1
		st.pay_left = 60.0
	st.stage_t = Defs.STAGE_HOLD
	st._next_stage()


func _stages() -> void:
	for l in Loc.LANGS:      # 每一段的标题和正文都取得到字，不露出键
		Loc.set_lang(l, false)
		check("stages: every title reads as text (%s)" % l, range(Defs.S_MEET, Defs.S_DONE + 1).all(func(i): return Loc.has("stage.%d.title" % i) and Loc.has("stage.%d.text.0" % i)))
	Loc.set_lang("zh", false)
	st = State.new(7)
	st.skip_intro()
	st.pay_left = -1.0
	var has := func(want: Callable) -> bool: return st.cards.values().any(want)
	var knows := func(key: String) -> bool: return has.call(func(c): return c.own and c.get("method", "") == key)
	var stall := func(c): return c.does == "market"
	var most := 0
	check("stage job: no sweep, no gun, no market, the goal is out of sight", st.stage == Defs.S_JOB and st.pay_left < 0.0 and not st.card_of.has(st.world.faction) and not has.call(stall))
	st.jobs_done = 1
	_step_on({})
	check("stage take: after the first commission", st.stage == Defs.S_TAKE)
	st._remove_card(st.job.card) if not st.job.is_empty() else null
	st.job = {}
	for sid_ in st.picks.duplicate():
		st._choose(sid_) if st.has_method("_choose") else st.picks.erase(sid_)
	st.picks.clear()
	st.job_t = 0.0
	run(Defs.JOB_GAP + 2.0)
	check("stage take: no commission comes while the first takeover is still to do", st.job.is_empty() and st.stage == Defs.S_TAKE)
	check("stage take: the panel says who has enough of what for that card", str(st.lesson()).contains("lesson.take."))
	check("stage take: the card to take stays pointed at", st.hints().any(func(h): return h[1] == "card" and st.takeable(h[0])))
	_step_on({"taken": 1})
	check("stage hire: one card taken is enough, and someone with the makings is on the board", st.stage == Defs.S_HIRE and has.call(func(c): return c.type == "person" and not c.own and c.has("able")))
	st._next_stage()
	check("stages: a new part never follows on the heels of the last", st.stage == Defs.S_HIRE)
	var rookie: int = st.cards.keys().filter(func(c): return st.cards[c].type == "person" and not st.cards[c].own and st.cards[c].has("able"))[0]
	var was_: Dictionary = st.cards[rookie].duplicate(true)
	st.cards[rookie].icons = {"tech": 3, "plot": 2}
	st._enlist(rookie)
	check("recruit: whoever agrees to train starts at one point of what they were best at, and trains for that long", st.cards[rookie].icons == {"tech": Defs.RECRUIT_START} and is_equal_approx(st.cards[rookie].train, Defs.TRAIN_TIME * Defs.RECRUIT_START))
	st.cards[rookie] = was_
	check("stage hire: until it is known who has the makings, the pin and that person stay pointed at", st.hints().any(func(h): return h[1] == "pin") and st.hints().any(func(h): return h[1] == "card" and st.cards[h[0]].has("able")))
	_step_on({"taken": Defs.HIRE_TAKEN, "worked": 1})
	check("stage place: one part at a time, even when later ones are already met", st.stage == Defs.S_PLACE and not has.call(stall))
	var pair_: Array = st.seats(st.world.orgs[0]).filter(func(o): return str(st.world.objs[o].get("does", "")).begins_with("src_") or str(st.world.objs[o].get("does", "")).begins_with("shop_"))
	check("stage place: the yards and the shop of the first organisation are all there to take", pair_.size() == 3 and pair_.all(func(o): return st.card_of.has(o)))
	_step_on({})
	st.stage_t = 9999.0
	st._next_stage()
	check("stage place: it waits until a shop has made something out of a material, however long", st.stage == Defs.S_PLACE)
	_step_on({"crafted": 1})
	check("stage market: it opens with something to sell and nothing on the shelf", st.stage == Defs.S_MARKET and has.call(stall) and st.snapshot().boards.has(1) and has.call(func(c): return c.own and c.type == "item" and Defs.WORTH.has(c.sub))
		and not has.call(func(c): return c.has("offer")) and st.pay_left < 0.0)
	_step_on({"market": 1})
	var plan_: int = st.cards.keys().filter(func(c): return st.cards[c].does == "project")[0]
	check("stage build: the plan lies in the rows seen without moving the view", st.stacks[st.cards[plan_].stack].y <= Defs.DESK.y + (Defs.DESK_SEEN - 1) * Defs.DESK_STEP.y)
	for i_ in Defs.DESK_COLS * 8:      # 你这边摆满了也一样：一摞现金让到后面去
		var c_: int = st._make("cash", "")
		st.cards[c_].own = true
		st._add_to_stack(c_, st._new_stack(st._desk_spot()))
	st._remove_card(plan_)
	st._open_project()
	plan_ = st.cards.keys().filter(func(c): return st.cards[c].does == "project")[0]
	check("stage build: and still does when the near rows are full", st.stacks[st.cards[plan_].stack].y <= Defs.DESK.y + (Defs.DESK_SEEN - 1) * Defs.DESK_STEP.y)
	check("stage build: a plan on the table, still no sweep and no method", st.stage == Defs.S_BUILD and has.call(func(c): return c.does == "project") and st.pay_left < 0.0 and st.guided() and not has.call(func(c): return c.has("method")))
	_step_on({}, true)
	check("stage build: nothing further until it is built", st.stage == Defs.S_BUILD)
	st.world.objs[st.hub].hq = {"tech": 12}
	_step_on({})
	check("stage sweep: built, the guide is over: now there are sweeps, and still no method", st.stage == Defs.S_SWEEP and st.pay_left > 0.0 and not st.guided() and not has.call(func(c): return c.has("method")))
	_step_on({}, true)
	check("stage sell: after a sweep it gives one method, and no gun yet", st.stage == Defs.S_SELL and knows.call("offload") and not knows.call("kill"))
	_step_on({"offloaded": 1})
	check("stage arms: a gun and one method, and the clue board has no more on it", st.stage == Defs.S_ARMS and knows.call("kill") and not knows.call("abduct")
		and has.call(func(c): return c.own and c.icon == "force") and not st.card_of.has(st.world.faction))
	st.pay_left = Defs.PAYDAY - 1.0
	st.tale.red = 1
	st.stage_t = Defs.STAGE_HOLD
	st._next_stage()
	check("stages: nothing new right after a sweep, while the goods change", st.stage == Defs.S_ARMS)
	_step_on({}, true)
	check("stage hold: one more method", st.stage == Defs.S_HOLD and knows.call("abduct") and not st.card_of.has(st.world.faction))
	_step_on({}, true)
	check("stage done: no new method, and the bloc is still out of sight", st.stage == Defs.S_DONE and not st.card_of.has(st.world.faction))
	var creed: String = Loc.tx(str(st.world.objs[st.world.faction].name))
	check("cause: until it shows itself, nothing on the left names it", not st.at_war() and not said().any(func(s): return s.contains(creed)))
	# 主张藏在它名下那几家的背后：整家拿下两家、它名下查出两家，而且你有了自己的主张，才露面
	var under: Array = st.seats(st.world.faction)
	st._put(under[0], Defs.BOARD.get_center())
	st._put(under[1], Defs.BOARD.get_center())
	for org in st.world.orgs.slice(0, Defs.CAUSE_OWNED):
		for o in st.seats(org):
			st.got[o] = true
	st.tick(0.25)
	check("cause: two held and two of its own found is not enough: it does not take you for a rival until you have a cause of your own", not st.at_war())
	# 氛围码成一摞照样并成名声、照样消退（有人反馈“攒了一大堆没合成”：以前只认单独放着的）
	var pile: Array = []
	for i in Defs.MOOD_MERGE + 1:
		pile.append(st._give_mood("charm", Defs.DESK + Vector2(140 * i, 300)))
	for m in pile.slice(1):
		onto(m, pile[0])
	st.tick(0.25)
	var charm_fame: Array = st.cards.keys().filter(func(c): return st.cards[c].get("fame", "") == "charm")
	var charm_left: Array = st.cards.keys().filter(func(c): return st.cards[c].get("mood", "") == "charm" and st.cards[c].has("left"))
	check("mood: three of a kind piled in one stack still become a reputation, the fourth stays", charm_fame.size() == 1 and charm_left.size() == 1)
	if not charm_left.is_empty():
		var other_: int = st._give_mood("calm", Defs.DESK + Vector2(0, 300))
		onto(charm_left[0], other_)
		st.cards[charm_left[0]].left = 0.1
		st.tick(0.5)
		check("mood: one lying in a pile fades all the same", not st.cards.has(charm_left[0]))
		st._remove_card(other_)
	for c in charm_fame:
		st._remove_card(c)
	# 建立自己的主张：指挥所升到 CREED_AT 级。是得到最多的那一种氛围（作者 2027-01-01）
	var office: int = st.card_of[st.hub]
	var main_ := func() -> bool: return st.lesson().any(func(m): return str(m).contains("stage.%d.text.1" % Defs.S_DONE))
	st.hunts.clear()
	check("found: on the left the main line says what to build up to", main_.call())
	for i in Defs.MOOD_MERGE - 1:
		st._give_mood("calm", Defs.DESK + Vector2(140 * i, 0))
	var rise := func() -> void:
		if st.project() == -1:
			st._open_project()
		st.cards[st.project()].put = st.cards[st.project()].need.duplicate()
		st._establish(st.project())
	while st.hq_tier() < Defs.CREED_AT - 1:
		rise.call()
	st.tick(0.25)
	check("found: one level short, there is no cause, and the next build says it brings one", st.creed == "" and not st.at_war() and st._lines(st.project()).contains("note.project.creed"))
	rise.call()
	check("found: at that level your cause is founded, of the kind you earned most of", st.hq_tier() == Defs.CREED_AT and st.creed == "charm" and st.tale.get("founded", 0) == 1 and st._lines(office).contains("note.creed"))
	check("found: nothing on the left asks for it any more, nor does the next build", not main_.call() and not st._lines(st.project()).contains("note.project.creed"))
	st.tick(0.25)
	var fc: int = st.card_of.get(st.world.faction, -1)
	check("cause: now it shows itself from behind the ones you found", st.at_war() and st.tale.get("surfaced", 0) == 1 and said().any(func(s): return s.contains(creed)))
	check("cause: the ones already found are tied to it; the rest are still ? on it", fc != -1 and st.probes_left(fc) == under.size() - 2 and under.size() >= 4)
	# 开战：它名下还没归你的一家隔一阵就派人来，找你从主张手里拿走的东西。动手以前先有人筹划
	st.hunts.clear()
	st.tick(Defs.CAUSE_WAR + 0.25)
	check("war: with nothing of theirs in your hands, nobody plans anything and nobody comes", st.hunts.is_empty() and st.plot.is_empty())
	var prize: int = st._put(st.seats(under[0]).filter(func(o): return st.world.objs[o].kind == "place")[0], Defs.BOARD.get_center())
	st.cards[prize].own = true
	st.got[st.cards[prize].obj] = true
	st.war_t = Defs.CAUSE_WAR - Defs.CAUSE_WARN
	st.tick(0.25)
	check("plot: before a move, someone in one of its organisations plans it, and nobody has come yet", not st.plot.is_empty() and st.hunts.is_empty() and under.has(st.plot.org) and st.plot.tied == prize)
	var schemer: int = st.plot.boss
	var sc: int = st._put(schemer, Defs.BOARD.get_center())
	check("plot: with his card on the board you see what he is after", st.plots(sc) == prize and st._lines(sc).contains("note.plot") and st.snapshot().ex[sc].has("hunter"))
	st.got[schemer] = true
	st.tick(0.25)
	check("plot: take him before the time is up and the move is called off", st.plot.is_empty() and st.hunts.is_empty() and st.tale.get("foiled", 0) == 1)
	st.got.erase(schemer)
	st.war_t = Defs.CAUSE_WAR - Defs.CAUSE_WARN
	st.tick(0.25)
	st.war_t = Defs.CAUSE_WAR
	st.tick(0.25)
	check("war: left alone, the move goes ahead: one of its organisations sends for what you took, unasked", st.hunts.size() == 1 and st.hunts.values().all(func(h): return under.has(h.org) and not st.owned(h.org) and h.tied == prize))
	var sender: int = st.hunts.values()[0].org
	check("tech: while the bloc holds its technology, those it sends are stronger", st.points(st.hunts.keys()[0]) == int(st.world.objs[sender].level) + Defs.CAUSE_EDGE)
	st.hunts.clear()
	st.got[st.world.tech] = true
	st._send(sender, prize)
	check("tech: taken from them, the edge is gone", st.points(st.hunts.keys()[0]) == int(st.world.objs[sender].level))
	check("tech: it is one thing, watched, in the hands of the largest organisation", st.world.objs[st.world.tech].sub == Defs.CAUSE_TECH and st.world.objs[st.world.tech].get("watch", false) and st.seats(st.world.orgs[4]).has(st.world.tech) and int(st.world.objs[st.world.orgs[4]].level) == Defs.LEVELS.max())
	st.hunts.clear()
	st.got.clear()
	for n in range(Defs.S_MEET, Defs.S_DONE + 1):      # 左栏同时最多三句
		st.stage = n
		st.hunts.clear()
		most = maxi(most, st.lesson().size())
	check("stages: at most three sentences at a time (%d)" % most, most <= 3)


## 筹建：喂进去带属性的物品，凑齐了事务所成为指挥所；之后接着扩建。能吞并几家组织，看它几级
func _project() -> void:
	fresh()
	st.stage = Defs.S_SWEEP
	st.pay_left = 9999.0
	st._open_project()
	var b: int = st.project()
	var oc: int = st.card_of[st.hub]
	var a := agent()
	st.cards[b].need = {"tech": 5, "talk": 4}
	check("project: people do not go in, nor do methods, cash or materials", not onto(a, b) and not onto(method("kill"), b) and not onto(coin(), b))
	st._give("goods", 1, Vector2.ZERO)
	check("project: a material has no skill, so it does not go in", not onto(st.cards.keys()[-1], b))
	check("project: nor does a thing of a skill it does not ask for", not onto(thing("plot"), b))
	var tool := thing("tech")
	var pts: int = st.worth(tool)
	check("project: it is ringed for a thing it can take", st.lands([tool], st.cards[b].stack))
	onto(tool, b)
	run(Defs.PROJECT.time + 0.5)
	check("project: a thing goes in, is used up, and counts its points", not st.cards.has(tool) and int(st.cards[b].put.tech) == pts and st.lacks(b) == {"tech": 5 - pts, "talk": 4})
	st.cards[a].icons = {"talk": Defs.LEVEL_CAP[0]}
	st.cards[a].xp = st.xp_need(a)
	check("project: until it is full the office is the office", not st.built() and st.hq_tier() == 0 and st.org_cap() == Defs.ORG_CAP and st.carries(oc).get("plot", 0) == Defs.OFFICE.base and st.result == "")
	# 名额满了：整家拿下的先不归你
	var three: Array = st.world.orgs.slice(0, 3)
	for o in three:
		for x in st.seats(o):
			st.got[x] = true
	three.sort_custom(func(p, q): return int(st.world.objs[p].level) > int(st.world.objs[q].level) if st.world.objs[p].level != st.world.objs[q].level else p < q)
	var small: int = three[2]
	st._absorb(Vector2.ZERO)
	check("room: the office has room for two; the third waits, the higher level first", Defs.ORG_CAP == 2 and st.my_orgs().size() == 2 and not st.my_orgs().has(small) and st.waiting_orgs() == [small])
	st._put(small, Vector2.ZERO)
	check("room: its card says why", str(st._lines(st.card_of[small])).contains("note.org_full") and not st.cards[st.card_of[small]].own)
	var in_: int = st.my_orgs()[0]
	var in_c: int = st.card_of[in_] if st.card_of.has(in_) else st._put(in_, Vector2.ZERO)
	check("carry: before the command post one of your houses does not go on an operative, and the log says why", st.cards[in_c].own and not onto(in_c, a) and st.log.any(func(m): return m.contains("log.org_wait")) and onto(oc, a))
	st._to(st.cards[oc].stack, Vector2(900, 900))
	check("room: the one that waits is marked as yours but out of use, the ones taken in are not", st.snapshot().ex.get(st.card_of[small], {}).has("wait") and st.my_orgs().all(func(o): return not st.card_of.has(o) or not st.snapshot().ex.get(st.card_of[o], {}).has("wait")))
	check("room: the numbers and what they mean are there to read", st.snapshot().orgs == [2, 2] and str(st.snapshot().tips.orgs).contains("tip.orgs.wait") and str(st.snapshot().tips.orgs).contains("tip.orgs.lack") and str(st.snapshot().tips.cash).contains("tip.cash.due"))
	st.paydays = Defs.REGROW_EVERY - 1
	st._payday()
	st.pay_left = 9999.0
	check("room: a house that waits does not grow back", st.waiting_orgs() == [small])
	for guard_ in 20:
		if st.built():
			break
		for k in st.lacks(b):
			onto(thing(k), b)
		run(Defs.PROJECT.time * 3.0)
	check("project: full, the office is a command post with the points that went into it", st.hq_tier() == 1 and not st.cards.has(b) and st.carries(oc).get("tech", 0) == 5 and st.carries(oc).get("talk", 0) == 4 and st._face(oc)[1] == Defs.HQ.label and st.cards[oc].name == "@hq.name")
	check("project: and those who had learned enough go up at once", st.points(a) == Defs.LEVEL_CAP[0] + 1)
	check("room: the one that waited is taken in at once", st.waiting_orgs().is_empty() and st.my_orgs().size() == 3 and st.cards[st.card_of[small]].own and not st.snapshot().ex.get(st.card_of[small], {}).has("wait"))
	# 扩建：接着就有，要得更多，没有最高一级
	b = st.project()
	check("expand: the next one is on the table, and asks for more kinds and more of each", b != -1 and st.cards[b].name == "@project.more" and st.cards[b].need.size() == 3 + Defs.HQ_KINDS and st.cards[b].need.keys().all(func(k): return int(st.cards[b].need[k]) == (Defs.HQ_CASH if k == "cash" else Defs.HQ_PTS + Defs.HQ_PTS_MORE)))
	var c1 := coin()
	check("expand: from the second level it takes cash too", onto(c1, b))
	run(Defs.PROJECT.time + 0.5)
	check("expand: the cash is spent on it", not st.cards.has(c1) and int(st.cards[b].put.get("cash", 0)) == 1)
	var plans: Array = st.cards.keys().filter(func(c): return st.cards[c].has("plan"))
	check("plan: at the first level a build that takes cash only is on the table", plans.size() == 1 and st.cards[plans[0]].need == {"cash": int(Defs.PLANS[0].cash)} and not onto(thing("tech"), plans[0]) and st.project() == b)
	st.cards[plans[0]].put = {"cash": int(Defs.PLANS[0].cash) - 1}
	onto(coin(), plans[0])
	run(Defs.PROJECT.time + 0.5)
	check("plan: filled, what it builds is yours and the plan is gone", not st.cards.has(plans[0]) and st.cards.values().any(func(c): return c.own and c.get("method", "") == Defs.PLANS[0].row.method))
	for tier in [2, 3, 4, 5, 6, 7]:
		b = st.project()
		st.cards[b].put = st.cards[b].need.duplicate()
		st._establish(b)
	check("expand: there is no last level, and each makes room", st.hq_tier() == 7 and st.project() != -1 and st.org_cap() == Defs.ORG_CAP_HQ + 6 * Defs.ORG_CAP_MORE and st.org_cap(1) == Defs.ORG_CAP_HQ and st.world.objs[st.hub].hq.force == Defs.HQ_PTS + 6 * Defs.HQ_PTS_MORE)
	check("expand: cash is not points of the command post; the second level brings the next build", not st.world.objs[st.hub].hq.has("cash") and st.cards.values().any(func(c): return c.has("plan") and int(c.plan) == 1))
	# 主张下面的都拿下了，名额不够，还不算赢；够了就赢
	st.world.objs[st.hub].tier = 1
	st.got.clear()
	for o in st.world.orgs:
		for x in st.seats(o):
			st.got[x] = true
	st._absorb(Vector2.ZERO)
	check("end: every house beaten but no room for them all is not a win", st.my_orgs().size() == st.org_cap() and st.result == "")
	st.world.objs[st.hub].tier = 9
	st._absorb(Vector2.ZERO)
	check("end: with room, but before their cause has shown itself, it is not yet", st.owned(st.world.faction) and st.result == "")
	st.creed = "calm"
	st._surface()
	check("end: once it shows itself with everything under it yours, you win", st.at_war() and st.result == "win")


## 脱手一家组织：换现金，腾出名额，等着的归入；那家由别人接手，新来的人一次比一次难对付
func _sell_house() -> void:
	fresh()
	st.stage = Defs.S_DONE
	st.pay_left = 9999.0
	var small: int = st.world.orgs[0]
	var big: int = st.world.orgs[1]
	var fill: int = st.world.orgs[2]      # 先占掉一个名额：事务所有两个
	var mine_ := func(): return st.my_orgs().filter(func(o): return o != fill)
	for x in st.seats(fill):
		st.got[x] = true
	st._absorb(Vector2.ZERO)
	for o in [small, big]:
		st._put(o, Vector2.ZERO)
	for x in st.seats(small):
		st.got[x] = true
	st._absorb(Vector2.ZERO)
	for x in st.seats(big):
		st.got[x] = true
	st._absorb(Vector2.ZERO)
	var sc: int = st.card_of[small]
	var off: int = st._give_method("offload", Vector2.ZERO)
	var a := agent()
	check("sell: the room is taken, so the bigger one waits", mine_.call() == [small] and st.waiting_orgs() == [big] and str(st.snapshot().tips.orgs).contains("tip.orgs.sell"))
	check("sell: an operative alone has nothing to do on an organisation", not onto(a, sc))
	check("sell: your own office and someone else's house are not for sale", not onto(off, st.card_of[st.hub]) and not onto(off, st.card_of[big]))
	st.manage[a] = sc
	st.cards[sc].hot = true
	var all_: Array = st.seats(small)
	var tiers: Array = []
	for n in range(all_.size() + 1):      # 留着的东西一件一件少下去
		tiers.append(st.resale(sc))
		if n < all_.size():
			st.gone[all_[n]] = true
	check("sell: the more of it you still hold, the more it brings, in steps", tiers[-1] == int(Defs.ORG_SALE[-1][1]) and range(1, tiers.size()).all(func(i): return tiers[i] <= tiers[i - 1]) and Defs.ORG_SALE.all(func(r): return int(r[0]) > all_.size() or tiers.has(int(r[1]))))
	for o in all_:
		st.gone.erase(o)
	var place_: int = st.world.objs.keys().filter(func(o): return st.world.objs[o].kind == "place" and st.org_of(o) == big)[0]
	var pc: int = st._put(place_, Vector2.ZERO)
	check("sell: a place goes by the level of the house it came from, a bought one counts as the lowest", st.resale(pc) == int(st.world.objs[big].level) + Defs.OFFLOAD_CASH and st.resale(st._new_card("place", "x")) == 1 + Defs.OFFLOAD_CASH)
	var worth_: int = st.resale(sc)
	st._send(big, sc)
	var purse0: int = st.purse().size()
	check("sell: the method goes on, then the operative", onto(off, sc) and st.lands([a], st.cards[sc].stack) and onto(a, sc))
	run(Defs.TAKE_TIME + 0.5)
	check("sell: cash as its note said, one mood, the method and the operative stay", st.purse().size() == purse0 + worth_ and st.cards.values().filter(func(c): return c.get("mood", "") == Defs.ORG_SALE_MOOD).size() == 1 and st.cards.has(off) and st.my_people().has(a) and st.base(a) == a)
	check("sell: its room goes to the one that waited", mine_.call() == [big] and st.waiting_orgs().is_empty() and st.cards[st.card_of[big]].own)
	check("sell: someone else runs it, nobody manages it, and whoever was after it gives up", not st.cards[sc].own and not st.owned(small) and not st.manage.values().has(sc) and st.hunts.is_empty() and not st.cards[sc].has("hot"))
	var left: Array = st.seats(small).filter(func(o): return not st.got.has(o))
	check("sell: one new person holds it, and can be looked up", left.size() == 1 and st.world.objs[left[0]].kind == "person" and not st.open_slots(sc).is_empty())
	var who: int = st._put(left[0], Vector2.ZERO)
	var first: int = st.solid(who)
	st.got[left[0]] = true
	st.world.objs[st.hub].tier = 9
	for i in 2:      # 再拿回来、再卖
		st.world.objs[small].erase("x")
		for x in st.seats(small):
			st.got[x] = true
		st._absorb(Vector2.ZERO)
		st._purge(sc, true)
	left = st.seats(small).filter(func(o): return not st.got.has(o))
	check("sell: each sale puts a harder one in charge", left.size() == 1 and st.solid(st._put(left[0], Vector2.ZERO)) == first + 2 * Defs.RESOLD)
	for guard_ in 5:
		st._step(0.1)
		st.snapshot()
	check("sell: the table still draws", st.dump().base.has("world"))


## 热点：有前置才可能来；投得越多越可能中，投满必中；人回来，别的用掉；不理它没有损失
func _buzz() -> void:
	var bare := func() -> void:      # 手上什么都没有，一名一点声望的特工
		fresh()
		st.stage = Defs.S_DONE
		st.pay_left = 99999.0
		for c in st.cards.keys():
			if st.cards.has(c) and st.cards[c].own and c != agent() and ["cash", "goods", "item"].has(st.cards[c].type):
				st._remove_card(c)
	var card := func() -> int: return seat(func(c): return c.has("buzz"))
	bare.call()
	check("buzz: with nothing it asks for, none can come", Defs.BUZZ.keys().all(func(k): return not st.buzz_ready(k)))
	st.buzz_t = 0.0
	run(Defs.BUZZ_TRY * 6.0)
	check("buzz: and none does", card.call() == -1 and int(st.tale.get("buzz", 0)) == 0)
	# 每一件：手上有了它要的，才可能来
	var give := {"cash": func(): coin(), "goods": func(): st._give("goods", 1, Vector2.ZERO), "设备": func(): st._give("item", 1, Vector2.ZERO, "tech", {"sub": "设备"}),
		"虚拟货币": func(): own_thing({"what": "made", "does": "rig"}), "血浆": func(): own_thing({"what": "thing", "key": "plasma", "sub": "血浆"})}
	var wrong := []
	for key in Defs.BUZZ:
		for need in Defs.BUZZ[key].has:
			bare.call()
			for k in need:
				if Defs.ICONS.has(k):
					st.cards[agent()].icons = {k: int(need[k])}
				elif k.begins_with("site."):
					own_place(k.trim_prefix("site."))
				else:
					for i in int(need[k]):
						give[k].call()
			if not st.buzz_ready(key):
				wrong.append([key, need])
	check("buzz: each can come once its own needs are held %s" % [wrong], wrong.is_empty())
	bare.call()
	st.stage = Defs.BUZZ_STAGE - 1
	st.cards[agent()].icons = {"talk": 3}
	check("buzz: not before its stage", not st.buzz_ready("scandal"))
	check("buzz: none until every part of the teaching is over", Defs.BUZZ_STAGE == Defs.S_DONE and Defs.BUZZ.values().all(func(b): return int(b.get("from", Defs.BUZZ_STAGE)) <= Defs.S_DONE))
	st.stage = Defs.S_DONE
	st.luck = 0.9
	st.buzz_t = 0.0
	run(Defs.BUZZ_TRY * 4.0)
	check("buzz: held, it still comes only by chance", card.call() == -1)
	st.luck = 0.0
	run(Defs.BUZZ_TRY + 1.0)
	var b: int = card.call()
	check("buzz: and when it comes it is one whose needs are held", b != -1 and st.cards[b].buzz == "scandal")
	run(5.0)
	check("buzz: one at a time", st.cards.values().filter(func(c): return c.has("buzz")).size() == 1)
	run(Defs.BUZZ_TIME)
	check("buzz: ignored, it goes and nothing is lost", card.call() == -1 and int(st.tale.get("buzz_spent", 0)) == 0 and st.cards.has(agent()))
	run(Defs.BUZZ_GAP + Defs.BUZZ_TRY * 4.0)
	check("buzz: the same one does not come twice", int(st.tale.buzz) == 1)
	# 投、取回、投满
	bare.call()
	var a := agent()
	st.cards[a].icons = {"force": 3}
	b = st._open_buzz("fight")
	var loose := func() -> int:      # 单独放着的一张，拿起来不带走别的
		var c: int = st._make("cash")
		st._add_to_stack(c, st._new_stack(st._desk_spot()))
		return c
	var c1: int = loose.call()
	check("buzz: a stake alone does not go on, someone must bring it", not onto(c1, b))
	check("buzz: it is ringed for the one it can use", st.lands([a], st.cards[b].stack) and onto(a, b))
	check("buzz: what the person brings already counts, with no stake yet", st.buzz_share(b, st.stacks[st.cards[b].stack].cards.slice(1)) > 0.0)
	var coins := [c1, loose.call(), loose.call(), loose.call(), loose.call()]
	var shares := []
	for c in coins.slice(0, 4):
		onto(c, b)
		shares.append(st.buzz_share(b, st.stacks[st.cards[b].stack].cards.slice(1)))
	check("buzz: each thing put in makes it surer %s" % [shares], shares[0] > 0.0 and shares[1] > shares[0] and shares[2] > shares[1] and shares[3] == 1.0)
	check("buzz: full, it takes no more", not onto(coins[4], b))
	st.intent(1, "take", coins[3])
	st.intent(1, "move", st._desk_spot())
	st.intent(1, "drop", null)
	check("buzz: what was put in can be taken back", st.cards[coins[3]].stack != st.cards[b].stack and st.buzz_share(b, st.stacks[st.cards[b].stack].cards.slice(1)) < 1.0)
	onto(coins[3], b)
	st.luck = 0.999
	var had: int = st.purse().size()
	run(Defs.BUZZ_TIME + 1.0)
	check("buzz: filled up it cannot fail; the stake doubles and the person is back", st.purse().size() == had + 4 and st.cards.has(a) and st.base(a) == a and not st.cards.has(coins[0]) and card.call() == -1)
	# 落空
	bare.call()
	a = agent()
	b = st._open_buzz("wreck")
	onto(a, b)
	st._give("goods", 2, Vector2.ZERO)
	for c in st.cards.keys().filter(func(x): return st.cards[x].type == "goods"):
		onto(c, b)
	st.luck = 0.999
	run(Defs.BUZZ_TIME + 1.0)
	check("buzz: part filled it pays a part: things are spent, the person is back, a little cash instead of the prize", not st.cards.values().any(func(c): return c.type == "goods" or c.sub == "金条" or c.sub == "藏品") \
		and st.cards.has(a) and st.base(a) == a and int(st.tale.get("buzz_part", 0)) == 1 and st.purse().size() >= 1 and st.purse().size() < Defs.BUZZ_PART)
	# 缺一样：什么都不少
	bare.call()
	a = agent()
	b = st._open_buzz("wreck")
	onto(a, b)
	run(Defs.BUZZ_TIME + 1.0)
	check("buzz: a person alone already earns a little; nothing has to be full", st.cards.has(a) and st.base(a) == a and int(st.tale.get("buzz_part", 0)) == 1)
	bare.call()      # 押得越多，拿回来的越多
	var gains := []
	for stake in [2, 4]:
		bare.call()
		a = agent()
		st.cards[a].icons = {"force": 3}
		b = st._open_buzz("fight")
		onto(a, b)
		for i in stake:
			onto(loose.call(), b)
		st._close_buzz(b)
		gains.append(st.purse().size())
	check("buzz: the more put in, the better the return %s" % [gains], gains[1] > gains[0] and gains[1] == 8)
	# 十件都投得满，投满都有东西到手
	wrong = []
	for key in Defs.BUZZ:
		for hq in [false, true]:
			bare.call()
			if hq:
				st.world.objs[st.hub].hq = {"tech": 12}
			b = st._open_buzz(key)
			for p in Defs.BUZZ[key].puts:
				var k: String = p.of[-1]
				if Defs.ICONS.has(k) or k == "person":
					var who := hire("force" if k == "person" else k, int(p.n[int(hq)]))
					onto(who, b)
				else:
					for i in int(p.n[int(hq)]):
						give[k].call()
						onto(st.cards.keys()[-1], b)
			var before: int = st.cards.values().filter(func(c): return c.own and ["cash", "item", "person"].has(c.type)).size()      # 人也算：有一件给的是人
			var full: float = st.buzz_share(b, st.stacks[st.cards[b].stack].cards.slice(1))
			st.luck = 0.999
			var put: int = st.stacks[st.cards[b].stack].cards.slice(1).filter(func(c): return ["cash", "item"].has(st.cards[c].type)).size()
			st._close_buzz(b)
			var after: int = st.cards.values().filter(func(c): return c.own and ["cash", "item", "person"].has(c.type)).size()
			if full != 1.0 or after <= before - put or int(st.tale.get("buzz_won", 0)) != 1:
				wrong.append([key, hq, full, before, put, after])
	check("buzz: every one can be filled, and pays when it is %s" % [wrong], wrong.is_empty())
	bare.call()      # 投满带一份氛围，没投满不带
	a = agent()
	st.cards[a].icons = {"tech": 1}
	b = st._open_buzz("safe")
	onto(a, b)
	st._close_buzz(b)
	var airs := func() -> int: return st.cards.values().filter(func(c): return c.has("mood") and c.has("left")).size()
	var part_airs: int = airs.call()
	st.cards[a].icons = {"tech": 12}
	b = st._open_buzz("debris")
	onto(a, b)
	st._close_buzz(b)
	check("buzz: filled in full it also leaves a mood; part filled it does not", part_airs == 0 and airs.call() == 1 and Defs.BUZZ.values().all(func(r): return r.has("mood") or r.wins.any(func(w): return w.what == "mood")))
	# 只认同一种；存档
	bare.call()
	b = st._open_buzz("debris")
	onto(hire("force", 2), b)
	onto(hire("tech", 2), b)
	check("buzz: skills are not mixed", st.buzz_fill(b, st.stacks[st.cards[b].stack].cards.slice(1))[0].got == 2)
	run(10.0)
	var copy = State.new(1)
	# 专门的一栏：有热点才打开，不挤开桌上任何一张卡，卡也不离开它
	fresh()
	check("buzz: its column stays shut until there is one", not st.snapshot().boards.has(3))
	var in_way := coin()
	st._to(st.cards[in_way].stack, Defs.BUZZ_ZONE.position + Vector2(90, 200))
	var stood := {}
	for id in st.stacks:
		stood[id] = Vector2(st.stacks[id].x, st.stacks[id].y)
	b = st._open_buzz("debris")
	check("buzz: it opens in a column of its own", st.snapshot().boards.has(3) and st.zone_rect(3).has_point(st.card_center(b)) and range(3).all(func(k): return not st._zone_shown(k) or not st.zone_rect(k).intersects(st.zone_rect(3))))
	check("buzz: no card already on the table is pushed aside", stood.keys().all(func(id): return Vector2(st.stacks[id].x, st.stacks[id].y) == stood[id] and (st._hidden(st.stacks[id].cards[0]) or not st._stack_rect(st.stacks[id]).intersects(st.zone_rect(3)))))
	var seat_: Vector2 = st.card_pos(b)
	st.intent(1, "take", b)
	st.intent(1, "move", Vector2(1700, 1500))
	st.intent(1, "drop", null)
	check("buzz: dragged off, it goes back to its column", st.card_pos(b) == seat_)
	st.intent(1, "zone", [3, Vector2(300, -200)])
	check("buzz: the column can be moved, and the card goes with it", st.card_pos(b) != seat_ and st.card_pos(b) == Defs.BUZZ_POS + st.zones[3])
	for i in 60:
		var spot_: Vector2 = st._desk_spot()
		if st._zoned(spot_):
			wrong.append("spot")
		st._add_to_stack(st._new_card("item", "x"), st._new_stack(spot_))
	check("buzz: new cards of yours are never dealt into its column", not wrong.has("spot"))
	var older: Dictionary = st.dump().duplicate(true)
	older.base.zones.resize(3)
	var again = State.new(98)
	check("buzz: a game saved before it had a column still opens, with the card in it", again.restore(older) and again.zones.size() == 4 and again.zone_rect(3).has_point(again.card_center(b)))
	# 线索板长过来盖住了黑市：挪板子，黑市的卡留在自己那一栏
	fresh()
	st._open_market()
	var shop_: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
	st.move_zone(1, Vector2(600, 1400) - st.zone_rect(1).position)
	st._to(st.cards[outside("person", 1)].stack, Vector2(400, 2200))
	var over: bool = st.board_rect().encloses(st.zone_rect(1))
	var at_: Vector2 = st.card_pos(shop_)
	var edge_: float = st.board_rect().end.x
	st.move_zone(0, Vector2(0, -200))
	check("zones: a board grown over the market is moved without taking the market's card", over and st.board_rect().end.x != edge_ and st.card_pos(shop_) == at_ and st.zone_rect(1).has_point(st.card_center(shop_)))
	# 线索板铺满了整张桌子，老地方又摆着黑市：开在板上空着的地方，不压着黑市和收购，也不挤开卡
	fresh()
	st._open_market()
	st.zones[0] = Vector2(Defs.TABLE_SIZE.x - Defs.BOARD.end.x, -Defs.BOARD.position.y)
	st._to(st.cards[outside("person", 1)].stack, Vector2(20, 64))
	st._to(st.cards[outside("place", 1)].stack, Vector2(20, Defs.TABLE_SIZE.y - Defs.CARD_H))
	st.zones[1] = Defs.BUZZ_ZONE.position - Defs.SHOP.position
	st.zones[2] = Vector2(600, 0)
	stood = {}
	for id in st.stacks:
		stood[id] = Vector2(st.stacks[id].x, st.stacks[id].y)
	b = st._open_buzz("debris")
	check("buzz: with the board over the whole table it still opens clear of the market and the orders", st.board_rect().encloses(Rect2(Vector2(0, 0), Defs.TABLE_SIZE)) and range(1, 3).all(func(k): return not st.zone_rect(k).intersects(st.zone_rect(3))))
	check("buzz: and pushes no card aside there either", stood.keys().all(func(id): return Vector2(st.stacks[id].x, st.stacks[id].y) == stood[id]))
	fresh()
	b = st._open_buzz("debris")
	check("buzz: a saved game keeps it", copy.restore(st.dump().duplicate(true)) and copy.cards[b].buzz == "debris" and is_equal_approx(copy.cards[b].ends, st.cards[b].ends) and copy.buzzed.has("debris"))
	check("buzz: thirteen of them, three that take only force, none longer than one sweep", Defs.BUZZ.size() == 13 and Defs.BUZZ.values().filter(func(b): return b.puts.size() == 1 and b.puts[0].of == ["force"]).size() == 3 and Defs.BUZZ_TIME <= Defs.PAYDAY)


func own_thing(row: Dictionary) -> int:
	var c: int = st._pay_card(row)
	st.cards[c].own = true
	st._add_to_stack(c, st._new_stack(st._own_spot("item")))
	return c


func own_place(does: String) -> int:
	var c: int = st._new_card("place", "测试")
	st.cards[c].merge({"own": true, "does": does}, true)
	st._add_to_stack(c, st._new_stack(st._desk_spot()))
	return c


# ---------------------------------------------------------------- 上限：防止又长回去（docs/design/two-verbs.md 第 8 节）

func _limits() -> void:
	check("limit: at most four icons", Defs.ICONS.size() <= 4)
	check("limit: at most three numbers in the left column", load("res://game/table_view.gd").STAT_NAMES.size() <= 3)
	var rules := FileAccess.get_file_as_string("res://../docs/design/current-rules.md")
	var n := 0
	for line in rules.get_slice("## 八句", 1).get_slice("\n## ", 0).split("\n"):
		n += int(line.length() > 2 and line[0].is_valid_int() and line[1] == ".")
	check("limit: the whole game is at most eight sentences (%d)" % n, n > 0 and n <= 8)
	check("limit: at most ten parts, each with at most three sentences", Defs.S_DONE <= 11 and not Loc.has("stage.%d.title" % (Defs.S_DONE + 1)) and range(Defs.S_JOB, Defs.S_DONE + 1).all(func(i): return Loc.count("stage.%d.text" % i) <= 3))
	var acts := func(l: String, k: String) -> int:      # 左上角：「# 」开头的一行是要动手的那一句，三种语言标的要一样多
		Loc.lang = l
		return Array(Loc.t(k).split("\n")).filter(func(r): return r.begins_with("# ")).size()
	var spoke: String = Loc.lang
	for i in range(Defs.S_MEET, Defs.S_DONE + 1):
		var keys: Array = range(Loc.count("stage.%d.text" % i)).map(func(j): return "stage.%d.text.%d" % [i, j])
		check("lesson: part %d marks what to do, the same in every language" % i, keys.any(func(k): return acts.call("zh", k) > 0) and keys.all(func(k): return acts.call("zh", k) == acts.call("en", k) and acts.call("zh", k) == acts.call("ja", k)))
	Loc.lang = spoke
	check("text: knowing someone, a place and a thing are worded apart", ["person", "place", "item"].all(func(k): return Loc.has("note.inside." + k)))
	check("limit: a part teaches at most one method", Defs.STAGE_METHODS.values().all(func(v): return v.size() <= 1))
	check("limit: a card belongs to one of at most seven kinds, organizations and commissions included", Defs.CARDS.size() <= 7)
	var miss := Loc.missing()
	print("  缺的文字：", miss)
	check("text: nothing missing in any language", miss.values().all(func(v): return v.is_empty()))
	var took := []      # 每种身份认的每一样，拿到手时都有一句话
	for type in Defs.TAKES_DEFAULT.keys() + ["item"]:
		for sub in [""] + Defs.TAKES.keys() + Defs.VAULTS.keys():
			for k in Defs.accepts(type, sub):
				if not took.has("log.took.%s.%s" % [k, type]):
					took.append("log.took.%s.%s" % [k, type])
	var untold: Array = took.filter(func(key): return ["zh", "en", "ja"].any(func(l): return not Loc.has(key, l)))
	print("  拿到手没有话说的：", untold)
	check("text: every way of taking every kind of card has its line", untold.is_empty())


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
	var od := thing("force")      # 改名以前存的麻醉药，读进来还是麻醉药
	st.cards[od].sub = "药剂"
	var three = State.new(1)
	three.restore(bytes_to_var(var_to_bytes(st.dump())))
	check("save: the sedative of an older save keeps its use", three.cards[od].sub == Defs.DOSE)
	check("save: an old save is refused, not half loaded", not State.new(1).restore({"v": 4}))


# ---------------------------------------------------------------- 给画面的提示：教学看哪儿、哪一片出事、卡从哪儿出来

func _points(kind := "card") -> Array:
	return st.snapshot().hints.filter(func(h): return h[1] == kind).map(func(h): return h[0])


func _acts() -> Array:
	return st.fx.filter(func(f): return f[1] == "act").map(func(f): return f[4])


func _signals() -> void:
	# 开场每一步都指着眼下要动的卡，动了就不指
	st = State.new(7)
	var a := agent()
	var man: int = st.stranger
	check("hint: first the operative and the stranger", _points() == [a, man])
	onto(a, man)
	run(1.0)
	check("hint: nothing while it is under way", st.hints().is_empty())
	run(Defs.TAKE_TIME)
	check("hint: his death is marked for the table to show", _acts() == ["kill|%d" % man])
	check("hint: then the pin to pull from and the body", _points("pin") == [a] and _points() == [man])
	st.intent(1, "link", [a, man])
	check("hint: nothing while the thread runs", st.hints().is_empty())
	run(Defs.PROBE_TIME + 0.5)
	var oc: int = st.card_of[st.hub]
	check("hint: the answer and the case", _points() == [oc, st.job.card])
	onto(oc, st.job.card)
	check("hint: the office", _points() == [oc] and _points("pin") == [a])
	st.intent(1, "link", [a, oc])
	run(Defs.PROBE_TIME + 0.5)
	var den := seat(func(c): return c.does == "house")
	check("hint: the operative goes first", _points() == [a, den])
	onto(a, den)
	check("hint: then the equipment", _points() == [gear(), den])
	onto(gear(), den)
	run(Defs.TAKE_TIME + 0.5)
	st.intent(1, "link", [a, oc])
	run(Defs.PROBE_TIME + 0.5)
	var guard := seat(func(c): return c.sub == Defs.CLERK)
	onto(a, guard)
	check("hint: cash for the guard", _points().size() == 2 and st.cards[_points()[0]].type == "cash" and _points()[1] == guard)
	while st.price(guard) > st.power(guard, st.stacks[st.cards[guard].stack].cards.slice(1))[0]:
		onto(_points()[0], guard)
	run(Defs.TAKE_TIME + 0.5)
	check("sign: the whole house changing hands is marked", _acts().has("org|%d" % oc))
	run(Defs.TAIL_WAIT + 0.5)
	check("hint: the one being looked for, the passport, and the safehouse", _points() == [a, kit(), den])
	onto(a, den)
	run(0.5)
	check("hint: without the passport he is not lying low", not st.hints().is_empty())
	onto(kit(), den)
	run(0.5)
	check("hint: nothing while lying low", st.hints().is_empty())

	# 组织里出来的卡挨着组织；人手看得出不知情
	fresh()
	oc = st.card_of[st.hub]
	st._to(st.cards[oc].stack, Vector2(1784, 948))
	for i in 5:
		var h := hire("talk")
		st.cards[h].staff = true
		st.boxed[h] = st.hub
	var inn: Array = st.inside(oc)
	st.intent(1, "open", oc)
	check("lay out: cards come out beside their organization", inn.size() >= 5 and inn.all(func(c): return st.card_pos(c).distance_to(st.card_pos(oc)) < Defs.DESK_STEP.length() * 2.5))
	check("lay out: none on top of another", inn.all(func(c): return inn.all(func(d): return c == d or st.card_pos(c).distance_to(st.card_pos(d)) > 60.0)))
	var snap: Dictionary = st.snapshot()
	check("lay out: and are tied to it", inn.all(func(c): return snap.mine.has([c, oc])))
	check("staff: marked as unwitting, operatives are not", inn.all(func(c): return snap.ex[c].has("unaware")) and st.my_people().all(func(c): return not snap.ex.get(c, {}).has("unaware")))

	# 别人的组织收着的时候挪了地方，摆开时它的卡跟过去
	var org: int = st.org_of(st.job.subject)
	var their: int = st.card_of[org]
	var acc: int = st.card_of[st.job.subject]
	st.intent(1, "open", their)
	var gap: Vector2 = st.card_pos(acc) - st.card_pos(their)
	st._to(st.cards[their].stack, st.card_pos(their) + Vector2(0, 312))
	st.intent(1, "open", their)
	check("fold: moved while folded, its cards come out around where it is now", st.card_pos(acc).distance_to(st.card_pos(their) + gap) < 200.0 and st.card_center(acc).x < st._edge())

	# 黑市那一段：框住要卖的那件和黑市，不框干活用的东西
	fresh()
	thing("tech")
	st._goto(Defs.S_MARKET)
	var ware: int = st._pay_card(Defs.MARKET_GIFT)
	st.cards[ware].own = true
	st._stow([ware], Defs.JOB_POS)
	check("hint: the thing to sell and the market", _points() == [ware, seat(func(c): return c.does == "market")])

	# 动手：读条的时候那一摞有标记，办成了报一声
	for way in ["kill", "abduct"]:
		fresh()
		a = agent()
		st.cards[a].icons = {"force": 30}
		var t := outside("person", 1)
		onto(a, t)
		check("act: a method is what marks it (%s)" % way, st.act_at(st.cards[t].stack) == "")
		onto(method(way), t)
		run(2.0)
		check("act: under way, the pile says what is being done (%s)" % way, st.snapshot().stacks.any(func(s): return s.w == way and s.c[0][0] == t))
		run(Defs.TAKE_TIME)
		check("act: done, the table is told (%s)" % way, _acts().has("%s|%d" % [way, t]) and st.snapshot().stacks.all(func(s): return s.w == ""))

	# 行动记录：做了什么、出动谁、得到什么，记成一条，细节挂在下面；画面拿到的是最近几条
	fresh()
	a = agent()
	var got := outside("person")
	st.cards[got].level = 1
	onto(a, got)
	onto(coin(), got)
	run(Defs.TAKE_TIME + 2.0)
	var rows: Array = st.book.filter(func(e): return e[3] == got and e[5].any(func(m): return m.contains("log.d.by")))
	check("record: taking a card leaves one entry on it, with who went under it", st.cards[got].own and rows.size() == 1)
	check("record: and what it cost", rows.size() == 1 and rows[0][5].any(func(m): return m.contains("log.d.spent")))
	check("record: no entry is left without words", st.book.all(func(e): return e[2] != ""))
	check("record: what was found out on the way is filed under what caused it", st.book.all(func(e): return e[4] == -1 or e[4] < e[0]))
	var sent: Array = st.snapshot().log
	check("record: the view is sent the count and the last few", sent[0] == st.book_n and sent[1].size() <= st.BOOK_TAIL and sent[1][-1][0] == st.book_n)
	check("record: the old list of lines is still there to read", st.log.size() == st.book.size() and st.log[-1] == st.book[-1][2])

	var n0: int = st.book.size()
	st._end(st._by(st.say("@log.won")))
	st._end(st._by(st.say("@log.won")))
	check("record: the same thing twice in a row is one entry, counted", st.book.size() == n0 + 1 and st.book[-1][6] == 2)
	st._end(st._by(st.say("")))
	check("record: an entry opened for nothing is taken back", st.book.size() == n0 + 1)


# ---------------------------------------------------------------- 联机打包

func _wire() -> void:
	fresh()
	run(5.0)
	var d: Dictionary = st.snapshot()
	var packed: Array = Wire.pack(d)
	check("wire: a snapshot comes out of the packet exactly as it went in", Wire.unpack(packed[0], packed[1]) == d)
	check("wire: and is less than half the size", packed[1].size() * 2 < packed[0])
	check("wire: an empty packet or a wild size gives nothing", Wire.unpack(packed[0], PackedByteArray()).is_empty() and Wire.unpack(1 << 30, packed[1]).is_empty())


# ---------------------------------------------------------------- 素材、车间、装配间，和做出来的东西

## 一处你的设施
func site(does: String) -> int:
	var cid: int = st._pay_card({"what": "place", "does": does, "sub": "车间"})
	st.cards[cid].own = true
	st._add_to_stack(cid, st._new_stack(st._desk_spot()))
	return cid


## 蛰伏要用的那一本假护照：手里有就用现成的
func kit() -> int:
	var have := _made(Defs.ID_KIT)
	return have[0] if not have.is_empty() else gizmo("idkit")


## 一件有名字的东西，在你手里
func gizmo(key: String) -> int:
	var c: int = st._pay_card({"what": "thing", "key": key})
	st.cards[c].own = true
	st._add_to_stack(c, st._new_stack(st._desk_spot()))
	return c


func _made(sub: String) -> Array:
	return st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].type == "item" and st.cards[c].sub == sub)


func _crafts() -> void:
	fresh()
	st.stage = Defs.S_DONE
	st.stage_t = 0.0
	# 车间：放什么出什么，谁来做都一样；一趟只出一件
	var wrong := []
	for kind in Defs.GEAR:
		var shop := site("shop_" + kind)
		var rows: Array = Defs.recipes("shop_" + kind)
		for row in rows:
			var w := hire("tech" if kind != "tech" else "talk", 3)
			onto(w, shop)
			for k in row.needs:
				for i in int(row.needs[k]):
					if k != "person":
						onto(need(k), shop)
			var want: String = Defs.THINGS[row.key].sub if row.has("key") else Defs.MADE[kind]
			var had: int = _made(want).size()
			run(float(row.time) + 0.5)
			if _made(want).size() != had + 1 or st.stacks[st.cards[shop].stack].cards.size() != 2:
				wrong.append("%s %s" % [kind, row.needs])
			st._drop_card(w)
			for c in st.cards.keys().filter(func(c): return st.cards[c].own and (st.cards[c].type == "item" or st.cards[c].type == "goods")):
				st._remove_card(c)
		st._remove_card(shop)
	print("  做错的：", wrong)
	check("shops: every mix makes its own thing, one at a time, whoever works there", wrong.is_empty())
	var names := {}
	for kind in Defs.GEAR:
		for row in Defs.recipes("shop_" + kind):
			names[row.get("key", row.get("icon", ""))] = true
	check("shops: twenty-three different things from three materials", names.size() == 3 + 4 + 16)
	# 剩一份不接着做；再放一份又开工
	var sh := site("shop_tech")
	onto(hire("talk", 1), sh)
	for i in 3:
		onto(need("parts"), sh)
	run(40.0)
	check("shops: the odd one left over is not turned into something cheap", _made("设备").size() == 1 and _made("一次性手机").is_empty() and st.stacks[st.cards[sh].stack].cards.size() == 3)
	onto(need("parts"), sh)
	run(11.0)
	check("shops: one more and the work goes on", _made("设备").size() == 2)
	check("shops: what was made there is written on the card", str(st._lines(sh)).contains("note.tried"))
	check("shops: one part and two parts are two recipes, each listed", str(st._lines(sh)).count("note.tried") == Defs.recipes("shop_tech").size())
	# 做着便宜的，再添一份：改做基础的，从头读条
	var sp := site("shop_plot")
	onto(hire("talk", 1), sp)
	onto(need("info"), sp)
	run(4.0)
	onto(need("info"), sp)
	run(3.0)
	check("shops: adding a second part starts the longer job over", _made("假证件").is_empty() and _made("门禁卡").is_empty())
	run(8.0)
	check("shops: and then it is made", _made("假证件").size() == 1 and _made("门禁卡").is_empty())
	# 器官一张顶两份：和一份化学品放在一起，只用器官，化学品留着
	var ck := site("cook")
	onto(hire("talk", 1), ck)
	onto(need("chem"), ck)
	var organ := thing("talk")
	st.cards[organ].merge({"icon": "", "sub": "器官"}, true)
	onto(organ, ck)
	run(Defs.WORKS.cook.time + 0.5)
	check("cook: an organ covers both shares; the spare chemical is not taken with it", _made("毒品").size() == 1 and not st.cards.has(organ) and st.stacks[st.cards[ck].stack].cards.filter(func(c): return st.cards[c].type == "goods").size() == 1)
	for c in _made("毒品") + _made("假证件"):
		st._remove_card(c)
	# 加工：同一件多 2 点，只加一次
	var lab := site("lab")
	onto(hire("talk", 1), lab)
	onto(_made("设备")[0], lab)
	onto(need("chem"), lab)
	run(Defs.WORKS.lab.time + 0.5)
	var fine: Array = _made("设备").filter(func(c): return st.cards[c].has("done"))
	check("improve: a lab makes the same piece two points better", fine.size() == 1 and st.worth(fine[0]) == Defs.THING_PTS + 2)
	check("improve: once per piece", not fine.is_empty() and not st.fits([fine[0]], st.cards[lab].stack))
	# 联络站：一名特工加 2 份情报，出一条专线
	var relay := site("relay")
	onto(hire("talk", 1), relay)
	st._give("goods", 2, Vector2.ZERO, "info")
	for g_ in st.cards.keys().filter(func(c): return st.cards[c].type == "goods" and st.cards[c].own and st.cards[c].mat == "info" and st.base(c) != relay).slice(0, 2):
		onto(g_, relay)
	run(Defs.WORKS.relay.time + 0.5)
	check("relay: an operative and two intel make a line", _made(Defs.LINE).size() == 1)
	for x_ in _made(Defs.LINE):
		st._remove_card(x_)
	# 出情报的地点归你：里面留着一条专线，每处一次
	var arch := outside("place", 1)
	st.cards[arch].does = Defs.LINE_DROP
	st._win(arch, 0, [])
	check("relay: a place that yields intel leaves a line when it becomes yours", st.cards[arch].own and _made(Defs.LINE).size() == 1 and st.tale.get("lines", 0) == 1)
	st.cards[arch].own = false
	st._win(arch, 0, [])
	check("relay: once a place", _made(Defs.LINE).size() == 1)
	for x_ in _made(Defs.LINE):
		st._remove_card(x_)
	# 装配间
	var bay := site("assembly")
	onto(hire("talk", 1), bay)
	onto(thing("force"), bay)
	onto(thing("force"), bay)
	run(11.0)
	check("assembly: two weapons make a modular weapon", _made(Defs.MODULAR).size() == 1 and st.worth(_made(Defs.MODULAR)[0]) == 3)
	onto(thing("tech"), bay)
	onto(thing("tech"), bay)
	run(11.0)
	check("assembly: two pieces of equipment make an account breaker", _made(Defs.BREAKER).size() == 1)
	for x in st.cards.keys().filter(func(c): return st.cards[c].type == "place" and st.cards[c].own and st.cards[c].obj == -1 and not ["market", "order"].has(st.cards[c].does)):
		st._home(st.stacks[st.cards[x].stack].cards.slice(1))
		st._remove_card(x)
	# 放上去管一阵的东西
	var a := agent()
	onto(gizmo("booster"), a)
	check("boost: an enhancer lends a point of force and is spent", int(st.carries(a).get("force", 0)) == int(st.cards[a].icons.get("force", 0)) + 1 and _made("神经增强剂").is_empty())
	check("boost: a second of the same does not go on", st.boost_at(st.cards[a].stack, "booster") == -1)
	check("boost: the card shows what is on it and how long is left", st.snapshot().ex[a].has("fade") and str(st._face(a)).contains("神经增强剂"))
	run(Defs.BOOST_TIME + 1.0)
	check("boost: and it wears off", not st.boosted(a, "booster") and not st.cards[a].has("boosts"))
	var yard := site("src_parts")
	onto(hire("talk", 1), yard)
	onto(gizmo("gas"), yard)
	check("boost: tear gas goes on a place of yours", st.boosted(yard, "gas"))
	var org: int = st.world.orgs[1]
	st._send(org, yard)
	var h: int = st.hunts.keys()[0]
	st.cards[h].icons = {"force": 5}
	check("boost: and takes force off whoever comes", st.foe_pts(h) == 5 - Defs.GAS_LESS)
	var jam0: int = _made(Defs.THINGS.jammer.sub).size()      # 手里碰巧已经有一件的，不算进去
	onto(gizmo("jammer"), yard)
	var left: float = st.hunts[h].left
	run(4.0)
	check("boost: a jammer slows him by half", absf(left - st.hunts[h].left - 4.0 * Defs.JAM_SPEED) < 0.3)
	var far_: int = site("src_parts")
	st._to(st.cards[far_].stack, st.card_pos(yard) + Vector2(Defs.JAM_RADIUS * 3.0, 0.0))
	var near_: int = site("src_parts")
	st._to(st.cards[near_].stack, st.card_pos(yard) + Vector2(Defs.DESK_STEP.x, 0.0))
	check("jammer: it is used up and leaves a circle on the table where the card was", st.jams.size() == 1 and _made(Defs.THINGS.jammer.sub).size() == jam0 and not st.boosted(yard, "jammer")
		and st.snapshot().jams.size() == 1 and is_equal_approx(st.snapshot().jams[0][2], Defs.JAM_RADIUS))
	check("jammer: the one looking into a card inside is shown as jammed, on his card and on his line", st.snapshot().ex[h].has("jam") and st.snapshot().links.any(func(l): return l[1] == h and l[5] == "@tag.hunt.jam"))
	check("lines: a jammed pursuer's line is marked as such", st.snapshot().links.any(func(l): return l[4] == "aim" and l[1] == h and l[6] == "jam"))
	check("jammer: every card inside the circle is covered, one outside is not", st.jammed(yard) and st.jammed(near_) and not st.jammed(far_))
	check("jammer: a second one does not go on a card already inside", st.boost_at(st.cards[yard].stack, "jammer") == -1)
	st._to(st.cards[yard].stack, st.card_pos(far_) + Vector2(0.0, Defs.DESK_STEP.y))
	left = st.hunts[h].left
	run(4.0)
	check("jammer: the circle stays where it is: carried out of it, the card is searched at full speed", not st.jammed(yard) and absf(left - st.hunts[h].left - 4.0) < 0.3)
	st.jams[0].left = 0.2
	run(0.5)
	check("jammer: after a while the circle is gone", st.jams.is_empty())
	for c in [far_, near_]:
		st._drop_card(c)
	# 模块化武器：守不住时挡一次
	onto(gizmo("modular"), yard)
	st.cards[h].icons = {"force": 50}
	st.hunts[h].left = 0.2
	run(0.5)
	check("modular: stops one raid it cannot hold, and is spent", st.cards.has(yard) and st.cards[yard].own and not st.stacks[st.cards[yard].stack].cards.any(func(c): return st.cards[c].sub == Defs.MODULAR))
	for k in st.hunts.keys():
		st._call_off(k)
	# 加密芯片
	onto(gizmo("chip"), st.card_of[st.hub])
	var due: int = st.covered().reduce(func(n, p): return n + st.points(p), 0)
	check("chip: the next sweep costs less, once", st.boosted(st.card_of[st.hub], "chip") and st._discount() == Defs.CHIP_LESS and due > 0)
	for i in 20:
		coin()
	st.pay_left = 0.2
	run(0.5)
	check("chip: and is gone after it", not st.boosted(st.card_of[st.hub], "chip"))
	# 行情终端
	var mk: int = seat(func(c): return c.does == "market")
	onto(gizmo("ticker"), mk)
	var had2: int = st.purse().size()
	onto(thing("talk"), mk)
	run(Defs.WORKS.market.time + 0.5)
	check("ticker: a sale pays one more", st.purse().size() == had2 + 2)
	# 勒索软件、无人机
	var mark := outside("person", 1)
	var boss: int = st.org_of(st.cards[mark].obj)
	st.world.objs[boss].level = 3
	var ocard: int = st.card_of[boss] if st.card_of.has(boss) else st._put(boss, Defs.BOARD.get_center())
	var was: int = st.solid(mark)
	onto(gizmo("ransom"), ocard)
	check("ransomware: every card of that house costs one less", st.solid(mark) == was - 1)
	var shut: int = seat(func(c): return c.type == "place" and not c.own and c.obj != -1 and not c.has("offer"))
	if shut == -1:
		for o in st.world.objs:
			if st.world.objs[o].kind == "place" and not st.card_of.has(o) and shut == -1:
				shut = st._put(o, Defs.BOARD.get_center())
	var closed: int = st.open_slots(shut).size()
	st.world.objs[st.cards[shut].obj].watch = true
	if closed > 0:
		onto(gizmo("drone"), shut)
	check("drone: turns over everything on a card, exposes nobody, and is spent", closed > 0 and st.open_slots(shut).is_empty() and _made(Defs.DRONE).is_empty() and not st.cards.values().any(func(c): return c.own and c.has("hot")))
	# 仿真面具：带着它，挡下一次暴露，名字不换
	var bearer := hire("plot", 2)
	st.cards[bearer].erase("staff")
	var bname: String = st.cards[bearer].name
	onto(gizmo("mask"), bearer)
	st._expose(bearer, org)
	check("mask: carried, it turns aside one exposure and is spent", not st.cards[bearer].has("hot") and _made(Defs.MASK).is_empty() and st.cards[bearer].name == bname)
	st._expose(bearer, org)
	check("mask: the next exposure lands", st.cards[bearer].has("hot"))
	st._unexpose(bearer)
	# 烟幕弹带 1 点武力；假护照是两种素材的那一档，面具是三种齐的
	var face := gizmo("mask")
	check("mask: it carries three standing and nothing else", int(st.carries(face).get("talk", 0)) == 3 and int(st.carries(face).get("force", 0)) == 0)
	st._use([face], st.card_center(face))
	var dirt := gizmo("report")
	check("report: it carries four plot", int(st.carries(dirt).get("plot", 0)) == 4 and int(st.carries(dirt).get("talk", 0)) == 0)
	st._use([dirt], st.card_center(dirt))
	check("smoke: it carries one force", int(st.carries(gizmo("smoke")).get("force", 0)) == 1)
	check("recipes: the passport takes two materials, the mask all three", Defs.GEAR.plot["parts+info"] == "idkit" and Defs.GEAR.plot["parts+chem+info"] == "mask")
	# 帮手的名额：每名特工带得动一件出点数的东西、一条专线；多一名特工，多一份
	var mark_ := outside("person", 1)
	var kind_: String = st.accepts(mark_, []).filter(func(k): return Defs.ICONS.has(k) and not Defs.ICONS[k].get("red", false))[0]      # 他认的那一种
	var op1 := hire(kind_, 2)
	var op2 := hire(kind_, 2)
	for o_ in [op1, op2]:
		st.cards[o_].erase("staff")
	var kits_: Array = []
	for i_ in 2:
		var k_: int = st._make("item", kind_)
		st.cards[k_].own = true
		st.cards[k_].worth = 1
		st._add_to_stack(k_, st._new_stack(st._desk_spot()))
		kits_.append(k_)
	var k1: int = kits_[0]
	var k2: int = kits_[1]
	var w1 := gizmo("line")
	var w2 := gizmo("line")
	var alone: int = st.power(mark_, [op1])[0]
	check("aid: one operative, one thing: it counts", st.power(mark_, [op1, k1])[0] == alone + 1 and st.spare([op1, k1]).is_empty())
	check("aid: a second thing with the same operative does not count", st.power(mark_, [op1, k1, k2])[0] == alone + 1 and st.spare([op1, k1, k2]).size() == 1)
	check("aid: a second operative carries a second thing", st.power(mark_, [op1, op2, k1, k2])[0] == st.power(mark_, [op1, op2])[0] + 2 and st.spare([op1, op2, k1, k2]).is_empty())
	check("aid: cash is not limited", st.spare([op1, coin(), coin(), coin()]).is_empty())
	check("line: it carries a point of whatever is being counted", st.power(mark_, [op1, w1])[0] == alone + Defs.LINE_PTS)
	check("line: it goes along with another thing, counted apart", st.power(mark_, [op1, k1, w1])[0] == alone + 1 + Defs.LINE_PTS and st.spare([op1, k1, w1]).is_empty())
	check("line: one line an operative", st.power(mark_, [op1, w1, w2])[0] == alone + Defs.LINE_PTS and st.spare([op1, w1, w2]).size() == 1)
	check("line: it has its own mark and a line of help", st.snapshot().ex[w1].get("line", false) and Loc.has("note.line", "zh"))
	for x_ in [k1, k2, w1, w2]:
		st._remove_card(x_)
	# 假产权证：叠到暴露的地点上，当场解除
	st._expose(yard, org)
	var after: int = st.hunts.size()
	check("deed: an exposed place draws someone", st.cards[yard].has("hot") and after > 0)
	onto(gizmo("deed"), yard)
	check("deed: on an exposed place it clears it, calls them off, and is spent", not st.cards[yard].has("hot") and not st.hunts.values().any(func(x): return x.tied == yard) and _made(Defs.DEED).is_empty())
	st._expose(yard, org)
	for k in st.hunts.keys():
		st._call_off(k)
	check("call off: once nobody is looking into a place, it is no longer exposed", not st.cards[yard].has("hot"))
	st._expose(bearer, org)
	for k in st.hunts.keys():
		st._call_off(k)
	check("call off: an operative stays exposed until they lie low", st.cards[bearer].has("hot"))
	st._unexpose(bearer)
	check("deed: not rare", not Defs.RARE_SUBS.has(Defs.DEED))
	var kept := gizmo("deed")
	check("deed: it does nothing for a place that is not exposed, or for a person", st._quick([kept], st.cards[yard].stack) == "" and st._quick([kept], st.cards[bearer].stack) == "")
	for dc in _made(Defs.DEED):
		st._use([dc], Vector2.ZERO)
	# 账户破解器：查警戒的账户不暴露，点数只对账户算
	var acc := -1
	for o in st.world.objs:
		if st.world.objs[o].sub == Defs.OFFSHORE:
			acc = st._put(o, Defs.BOARD.get_center()) if not st.card_of.has(o) else st.card_of[o]
	check("offshore: every house from OFFSHORE_AT up has one, always watched", st.world.orgs.filter(func(o): return st.seats(o).any(func(x): return st.world.objs[x].sub == Defs.OFFSHORE)).size() == Defs.LEVELS.filter(func(l): return l >= Defs.OFFSHORE_AT).size() and st.watched(acc))
	var key := gizmo("breaker")
	check("breaker: its points count on accounts and nowhere else", st.power(acc, [bearer, key])[0] > st.power(acc, [bearer])[0] and st.power(shut, [bearer, key])[0] == st.power(shut, [bearer])[0])
	check("breaker: with it the watch on an account is slipped for certain, on nothing else", st.slips(acc, [bearer, key]) and not st.slips(acc, [bearer]) and not st.slips(acc, [key]) and not st.slips(shut, [bearer, key]))
	onto(key, bearer)
	st._touch_watched(bearer, acc)
	check("breaker: carried, a watched account raises no alarm; it is spent", not st.cards[bearer].has("hot") and not st.cards.has(key))
	for slot in st.open_slots(acc):
		st._open(acc, slot)
	var red0: int = st.cards.values().filter(func(c): return c.has("marked")).size()
	var due2: int = st.worth(acc) * Defs.OFFSHORE_TIMES
	var off_face: Array = st._face(acc)[2]
	st.cards[bearer].icons = {"tech": 50}
	onto(bearer, acc)
	run(Defs.TAKE_TIME + 1.0)
	check("face: only an account shows an amount, and it is what comes out", off_face == [[["cash", due2]]] and st._face(gizmo("drone"))[2].is_empty())
	check("offshore: emptied, it pays traced cash", not st.cards.has(acc) and st.cards.values().filter(func(c): return c.has("marked")).size() == red0 + due2)
	# 炸药：地点没了，不归你；你得一张恶名
	var target := outside("place", 1)
	var tobj: int = st.cards[target].obj
	var bomber := hire("force", 50)
	st.cards[bomber].erase("staff")
	st.cards[bomber].home = st.card_pos(bomber)
	var stick := gizmo("bomb")
	var ocard_man := outside("person", 1)
	check("bomb: its force counts on places, not on people", st.power(target, [stick, bomber])[1] == 53 and st.power(ocard_man, [stick, bomber]) == st.power(ocard_man, [bomber]))
	onto(stick, bomber)
	onto(bomber, target)
	run(Defs.TAKE_TIME + 1.0)
	check("bomb: the place is destroyed, not taken, and leaves you infamy", not st.cards.has(target) and not st.cards.has(stick) and st.got.has(tobj) and st.cards.has(bomber) and st.cards.values().any(func(c): return c.get("mood", "") == "cold"))
	# 假钞卖给不法组织
	var gang: int = st.world.orgs[2]
	st.world.objs[gang].sub = Defs.OUTLAW[0]
	var gc: int = st.card_of[gang] if st.card_of.has(gang) else st._put(gang, Defs.BOARD.get_center())
	st.cards[gc].sub = Defs.OUTLAW[0]
	for i in 2:
		gizmo("fake")
	var cash3: int = st.purse().size()
	for c in _made(Defs.FAKE):
		onto(c, gc)
	run(Defs.FAKE_TIME * 2.0 + 1.0)
	check("counterfeit: an unlawful house takes it one for one", st.purse().size() == cash3 + 2 and _made(Defs.FAKE).is_empty())
	check("counterfeit: a lawful one does not", not st.fences(ocard) or Defs.OUTLAW.has(st.cards[ocard].sub))


## 扩建黑市：投现金、素材、点数，后面还要冷酷和虚拟货币；升一级多摆货、多挂单、卖新货。货架每批有一件白送
func _bazaar() -> void:
	fresh(31)
	st.skip_intro()
	st._open_market()
	st.stage = Defs.S_DONE
	st.world.objs[st.hub].hq = {}
	st.world.objs[st.hub].tier = 1
	st._stock()
	var jobs: Array = st.cards.keys().filter(func(c): return st.cards[c].has("shop"))
	check("bazaar: once the command post stands, a card to expand the black market is on the table", jobs.size() == 1 and st.shop_tier() == 1 and st.project() != jobs[0])
	if jobs.is_empty():
		return
	var b: int = jobs[0]
	check("bazaar: it asks for cash, materials and a few points", st.cards[b].need == Defs.SHOP_TIERS[1].need)
	var feed := func(cid: int, b: int) -> void:
		var old: int = st.cards[cid].stack
		st.stacks[old].cards.erase(cid)
		if st.stacks[old].cards.is_empty():
			st.stacks.erase(old)
		st._add_to_stack(cid, st.cards[b].stack)
	var make := func(row: Dictionary) -> int:
		var c: int = st._pay_card(row)
		st.cards[c].own = true
		st._add_to_stack(c, st._new_stack(st._desk_spot()))
		return c
	var fill := func(b: int) -> void:      # 这一级要的每样都摆上去
		var need: Dictionary = st.cards[b].need
		for k in need:
			for i in int(need[k]) + 1:
				if not st.cards.has(b) or not st.lacks(b).has(k):
					break
				var c := -1
				if k == "cash":
					c = coin()
				elif k == "goods":
					st._give("goods", 1, Defs.DESK, "info")
					c = st.cards.keys().filter(func(x): return st.cards[x].type == "goods" and st.cards[x].own and st.stacks[st.cards[x].stack].cards[0] != b)[-1]
				elif k == "coin":
					c = make.call({"what": "made", "does": "rig"})
				elif k == "cold":
					c = st._make("item", str(Defs.MOODS.cold.fame))
					st.cards[c].merge({"own": true, "name": "@fame.infamy", "sub": Defs.FAME_SUB, "fame": "cold", "mood": "cold", "worth": 1}, true)
					st._add_to_stack(c, st._new_stack(st._desk_spot()))
				else:
					c = make.call({"what": k, "n": 1})
				feed.call(c, b)
				run(Defs.PROJECT.time + 0.2)
	var fame: int = st._make("item", str(Defs.MOODS.cold.fame))
	st.cards[fame].merge({"own": true, "name": "@fame.infamy", "sub": Defs.FAME_SUB, "fame": "cold", "mood": "cold", "worth": 1}, true)
	st._add_to_stack(fame, st._new_stack(st._desk_spot()))
	check("bazaar: what it does not ask for stays out (fame at level 2)", not st.stores(b, fame))
	fill.call(b)
	var shelf := func() -> Array: return st.cards.keys().filter(func(c): return st.cards[c].has("offer"))
	var slips := func() -> Array: return st.cards.keys().filter(func(c): return st.cards[c].has("asks"))
	check("bazaar: filled, the market is level 2: three goods, the next card is out", st.shop_tier() == 2 and shelf.call().size() == 3 and st.tale.get("shop_up", 0) == 1)
	check("bazaar: two buy orders now", slips.call().size() == 2)
	check("bazaar: each expansion leaves one Infamy mood", st.cards.values().filter(func(c): return c.get("mood", "") == Defs.SHOP_MOOD and c.has("left")).size() == 1)
	check("bazaar: points asked are always even; one coin at a time", Defs.SHOP_TIERS.all(func(t): return t.get("need", {}).keys().all(func(k): return (not Defs.ICONS.has(k) or int(t.need[k]) % 2 == 0) and (k != "coin" or int(t.need[k]) == 1))))
	jobs = st.cards.keys().filter(func(c): return st.cards[c].has("shop"))
	check("bazaar: level 3 asks for coldness", jobs.size() == 1 and st.cards[jobs[0]].need.has("cold"))
	if jobs.is_empty():
		return
	b = jobs[0]
	check("bazaar: now the fame goes in", st.stores(b, fame))
	for lv in range(3, Defs.SHOP_TIERS.size() + 1):
		jobs = st.cards.keys().filter(func(c): return st.cards[c].has("shop"))
		if jobs.is_empty():
			break
		b = jobs[0]
		fill.call(b)
	check("bazaar: the last level: seven goods, four orders, no more cards", st.shop_tier() == Defs.SHOP_TIERS.size() and st.cards.keys().filter(func(c): return st.cards[c].has("shop")).is_empty() \
		and slips.call().size() == 4)
	for i in 30:      # 货是抽的，买得起的才摆：现金给够，多换几批，看得到后面几级的货
		st._give("cash", 2, Defs.DESK)
		st._stock()
		if shelf.call().size() == 7:
			break
	check("bazaar: seven goods on the shelf, exactly one free", shelf.call().size() == 7 and shelf.call().filter(func(c): return st.cards[c].has("free")).size() == 1)
	var gift: int = shelf.call().filter(func(c): return st.cards[c].has("free"))[0]
	var who: int = st.my_people()[0]
	st._home([who])
	onto(who, gift)
	run(Defs.TAKE_TIME + 0.5)
	check("bazaar: an operative alone takes the free one", st.cards.has(gift) and st.cards[gift].own and not st.cards[gift].has("free"))
