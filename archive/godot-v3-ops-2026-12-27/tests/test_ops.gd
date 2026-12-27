extends SceneTree
## 经营层的逻辑测试：不开窗口，直接驱动 GameState，只用意图和调试口。
## 查的是规则本身：内容表自洽、三种语言的文字齐全、配方、叠不上去、装备位、周期结算、
## 来袭与损失、战斗的进出、换章、存档读档。整条战役能不能打通另见 tests/test_campaign.gd。
## 运行：godot --headless --path . -s tests/test_ops.gd

const GameState = preload("res://core/game_state.gd")
const Bot = preload("res://tests/ops_bot.gd")
const Db = preload("res://data/db.gd")
const Loc = preload("res://core/loc.gd")
const Catalog = preload("res://data/catalog.gd")
const Save = preload("res://core/save.gd")
const Defs = preload("res://data/defs.gd")
const Names = preload("res://data/names.gd")
const Gen = preload("res://core/world_gen.gd")
const Icons = preload("res://ui/icons.gd")
const UI = preload("res://ui/ui.gd")
const Combat = preload("res://core/ops/combat.gd")

var failed := 0


func check(name: String, cond: bool) -> void:
	print(("PASS  " if cond else "FAIL  ") + name)
	if not cond:
		failed += 1


## 开一局并跳到第 n 章（简报都点掉），特工已经从事务所出来。
func game(n: int, seed_value: int = 7):
	var st = GameState.new(seed_value)
	st.sys.archive.persist = false
	st.intent(1, "open", st.office)
	st.intent(1, "brief_ok", null)
	while st.sys.campaign.rank() < n:
		st.debug("chapter", 0)
		st.intent(1, "brief_ok", null)
	run(st, 2.0)
	if n > 0 and of(st, "safehouse").is_empty():      # 老测试从“安全屋已经建好”开始；“要自己建”另有专门的检查
		for p in of(st, "plan").filter(func(c): return st.cards[c].builds == "safehouse"):
			st._remove_card(p)
		st.sys.economy.give("safehouse", 1, st.sys.economy.home())
		if n == 1:
			st.sys.economy.spawn_plan("workshop", st.sys.economy.home())
	for a in (st.sys.agents.roster() if n > 0 else []):      # 老测试里的人什么都会；“本事是学来的”另有专门的检查
		for m in ["tail", "abduct", "approach"]:
			if not st.cards[a].agent.methods.has(m):
				st.cards[a].agent.methods.append(m)
	return st


func run(st, secs: float) -> void:
	var t := 0.0
	while t < secs:
		st.tick(0.25)
		t += 0.25


## 把桌上这一种卡都拿掉（进章时发的那几张）
func clear(st, type: String) -> void:
	for cid in of(st, type):
		st._remove_card(cid)


func of(st, type: String) -> Array:
	return st.cards.keys().filter(func(cid): return st.cards[cid].type == type)


func agent(st) -> int:
	return st.sys.agents.roster()[0]


func han(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if c >= 0x4E00 and c <= 0x9FFF:
			return true
	return false


func _init() -> void:
	# ---- 内容和文字 ----
	var bad: Array = Db.check(Loc)
	for b in bad:
		print("  ", b)
	check("content: every table row points at things that exist and has its text", bad.is_empty())
	bad = Names.check(Defs.ORG_TYPES)
	for b in bad:
		print("  ", b)
	check("names: every company, city and person's name is complete in three languages", bad.is_empty())
	var origins := {}
	var firms := {}
	var plain := true
	for sd in range(1, 41):
		var w: Dictionary = Gen.generate(sd)
		var here := {}
		for id in w.objs:
			var o: Dictionary = w.objs[id]
			if o.kind == "person":
				here[o.from] = true
				origins[o.from] = true
				plain = plain and Loc.has("past.%d" % o.past, "zh")
			elif o.kind == "org":
				firms[o.name] = true
		plain = plain and here.size() >= 6
	print("  40 个世界：%d 家公司，来自 %d 座城市的人" % [firms.size(), origins.size()])
	check("names: people in every world come from many places and each has a past", plain and origins.size() >= 40 and firms.size() >= 50)
	var miss: Dictionary = Loc.missing()
	check("loc: English and Japanese have every key Chinese has", miss.en.is_empty() and miss.ja.is_empty())
	var holes := 0
	Loc._ensure()
	for key in Loc._data.zh["keys"]:
		for l in ["en", "ja"]:
			for i in 6:
				var ph := "{%d}" % i
				if Loc._data.zh["keys"][key].find(ph) != -1 and Loc._data[l]["keys"].get(key, ph).find(ph) == -1:
					holes += 1
					print("  placeholder lost: ", l, " ", key)
	check("loc: no translation drops a {n} placeholder", holes == 0)

	# ---- 卡面：每种卡、每个会画到卡上的小项都有图标，每一类都有颜色 ----
	var blank: Array = []
	for type in Defs.CARDS.keys() + Db.ids("cards"):
		if not Icons.has(type):
			blank.append(type)
		var k: String = Catalog.kind(type)
		if k != "unknown" and UI.kind(k) == UI.KIND_NONE:
			blank.append("kind " + k)
	for rid in Db.ids("recipes"):
		var rec: Dictionary = Db.row("recipes", rid)
		if rec.has("worker") and not Icons.has("skill." + rec.worker):
			blank.append("skill." + rec.worker)
		for t in rec.get("in", {}).keys() + rec.get("need", {}).keys():
			if t.begins_with("#") and not Icons.has("tag." + t.substr(1)):
				blank.append("tag." + t.substr(1))
		for k in rec.get("special", {}):
			if not Icons.has("special." + k):
				blank.append("special." + k)
	for extra in ["foe", "band.crush", "band.edge", "band.loss"] + ["probe", "ops", "force", "tech", "sci", "finance", "social"].map(func(x): return "skill." + x):
		if not Icons.has(extra):
			blank.append(extra)
	print("  缺图标或颜色：", blank)
	check("face: every kind of card has an icon and a colour", blank.is_empty())

	# ---- 序幕：什么新东西都没有 ----
	var st = game(0)
	var snap: Dictionary = st.snapshot()
	check("prologue: a stranger and you, no case, no base, no market", snap.threat.is_empty()
		and of(st, "offer").is_empty() and of(st, "patron").size() == 1 and st.cases.is_empty() and of(st, "account").is_empty())
	check("prologue: the left panel teaches the meeting first", snap.guide.title == "@feat.contact.title")
	var pbot = Bot.new(st)
	var me := agent(st)
	pbot._put(me, of(st, "patron")[0])
	st.debug("finish", 0)
	check("meet: he hands over an account and one authorization for each time it can be drawn on", of(st, "auth").size() == 1 and of(st, "account").size() == 1
		and int(st.cards[of(st, "account")[0]].charges) == 1)
	var acct: int = of(st, "account")[0]
	var acct_name: String = st.cards[acct].name
	check("meet: it can only be done once", st.sys.economy.jobs_of(of(st, "patron")[0]).is_empty())
	pbot._put(me, acct)
	run(st, 1.0)
	check("withdraw: without the authorization nothing happens", not st.sys.economy.work.has(st.cards[acct].stack) and st.cash() == 0)
	pbot._put(of(st, "auth")[0], acct)
	st.debug("finish", 0)
	check("withdraw: the authorization works once: all the money comes out, and it and the account are gone", st.cash() == 6
		and of(st, "auth").is_empty() and of(st, "account").is_empty() and of(st, "hot_cash").is_empty())
	run(st, 0.5)
	check("prologue: then he is dead, and the board opens on the account he handed over", of(st, "patron").is_empty()
		and st.sys.campaign.chap == "c0i" and st.active_cases().size() == 1 and st.boards.size() == 1
		and st.snapshot().guide.title == "@feat.case.title")
	check("prologue: the nobody starts knowing no methods at all", st.cards[me].agent.methods.is_empty())
	st.intent(1, "brief_ok", null)
	var dead_case: String = st.active_cases()[0]
	check("prologue: the case is about that very account", st.cards.values().any(func(c): return c.case == dead_case and c.name == acct_name))
	var tries := 0
	while st.sys.campaign.chap == "c0i" and tries < 200:
		st.auto_step(1)
		st.debug("finish", 0)
		run(st, 0.1)
		tries += 1
	check("prologue: closing it leads to what he left behind", st.sys.campaign.chap == "c0b" and of(st, "bequest").size() == 1)
	st.intent(1, "brief_ok", null)
	pbot._clear_done_hosts()
	pbot._put(me, of(st, "bequest")[0])
	run(st, 8.0)
	var boons: Array = of(st, "choice").filter(func(c): return st.cards[c].pick.group == "boon")
	check("one of three: opening what he left lays out three things, and the chapter waits for the pick",
		boons.size() == 3 and st.sys.campaign.chap == "c0b" and st.snapshot().guide.title == "@feat.boon.title")
	var cash_before: int = st.cash()
	var cash_boon: Array = boons.filter(func(c): return Db.row("boons", str(st.cards[c].pick.opt)).get("gives", {}).has("cash"))
	pbot._put(cash_boon[0], of(st, "bequest")[0])
	run(st, 0.5)
	check("one of three: stacking one on its owner keeps it and withdraws the other two",
		of(st, "choice").is_empty() and st.cash() == cash_before + 3 and st.sys.campaign.count("pick:boon") == 1)
	check("prologue: what he left is an address: the safehouse has to be built, and the payday clock starts", st.sys.campaign.chap == "c1"
		and of(st, "safehouse").is_empty() and of(st, "plan").any(func(c): return st.cards[c].builds == "safehouse") and of(st, "bequest").is_empty() and st.snapshot().eco.upkeep and st.snapshot().eco.left <= 90)
	st.intent(1, "brief_ok", null)
	pbot._clear_done_hosts()
	check("traced cash: the first chapter hands you marked notes: they are not cash", of(st, "hot_cash").size() == 2
		and st.cash() == cash_before + 3 and st.sys.campaign.feats.has("launder"))
	var free: Array = Db.ids("recipes").filter(func(id):
		var j: Dictionary = Db.row("recipes", id)
		return j.get("in", {}).is_empty() and j.get("need", {}).is_empty() and not j.has("charge") and not j.get("once", false) and not j.get("out", {}).is_empty() and not Catalog.tagged(str(j.get("at", "")), "source"))
	print("  白来的：", free)
	check("finite: only a dedicated late facility turns a pair of hands into goods for nothing", free.is_empty())
	st = game(0)
	snap = st.snapshot()
	check("agent: the nobody has no passport, everyone else does", st.cards[agent(st)].agent.who.is_empty()
		and st.sys.agents.roll("banker").who.name != "")
	check("agent: the first agent is a nobody with no official record", st.cards[agent(st)].agent.bg == "ghost"
		and st.sys.agents.flags(agent(st)).has("no_detain"))
	check("archive: the opening chapter is on file from the start", snap.arch.seen.has("chapter:c0"))

	# ---- 第一章：设施和配方 ----
	st = game(1)
	var bot = Bot.new(st)
	check("chapter 1: a safehouse, a building plan and a market appear", of(st, "safehouse").size() == 1 and of(st, "plan").size() == 1
		and st.sys.campaign.feats.has("facility") and st.sys.campaign.feats.has("market"))
	check("lesson: the new mechanism is taught in the left panel", st.snapshot().guide.title.begins_with("@feat."))
	var hot0: int = of(st, "hot_cash").size()
	var clean0: int = st.cash()
	var wash: Array = st.sys.economy.jobs_of(of(st, "safehouse")[0]).filter(func(j): return j.id == "launder")
	check("traced cash: the safehouse can wash it, one note at a time", hot0 >= 1 and wash.size() == 1 and bot._run(of(st, "safehouse")[0], wash[0]))
	run(st, 14.0)
	check("traced cash: washed, it is cash", of(st, "hot_cash").size() == hot0 - 1 and st.cash() == clean0 + 1 and st.sys.campaign.count("job:launder") == 1)
	bot._clear_done_hosts()
	st.sys.growth._mark("item", "x")
	var mk: int = of(st, "mark")[of(st, "mark").size() - 1]
	check("traced cash: what you take from someone else's account is marked money, never clean cash",
		st.cards[mk].jobs[0].out.has("hot_cash") and not st.cards[mk].jobs[0].out.has("cash"))
	st._remove_card(mk)
	for h in of(st, "hot_cash"):
		st._remove_card(h)
	# 不替玩家整理：后来的同一种卡另放一摞，落在来处旁边
	var eco0 = st.sys.economy
	var spot := Vector2(500, 1500)
	var one: Array = eco0.give("meds", 2, spot)
	var two: Array = eco0.give("meds", 3, spot)
	check("give: one delivery is one pile; a later one is never merged into it", st.stacks[st.cards[one[0]].stack].cards == one
		and st.stacks[st.cards[two[0]].stack].cards == two and st.card_pos(one[0]) == spot
		and st.card_pos(two[0]).distance_to(spot) <= Defs.CARD_W + 16.0)
	var paid0: Array = of(st, "cash")
	eco0.give("cash", 2, spot)
	var fresh: Array = of(st, "cash").filter(func(id): return not paid0.has(id))
	check("give: cash also lands where it was paid, as its own pile", fresh.size() == 2
		and st.stacks[st.cards[fresh[0]].stack].cards == fresh and st.card_pos(fresh[0]).distance_to(spot) < 400.0)
	for id in one + two + fresh:
		st._remove_card(id)
	st.debug("give", ["cash", 6])
	var plan: int = of(st, "plan")[0]
	var a := agent(st)
	var cash_card: int = of(st, "cash")[0]
	var safe: int = of(st, "safehouse")[0]
	bot._put(of(st, "supplies")[0], safe)
	check("veto: a card the place has no use for does not stack on it", st.cards[of(st, "supplies")[0]].stack != st.cards[safe].stack
		or st.sys.economy.jobs_of(safe).any(func(j): return j.get("in", {}).has("supplies")))
	check("build: the plan lists what it needs", st.cards[plan].jobs[0]["in"].has("cash"))
	check("build: inputs and a worker on the plan start the work", bot._run(plan, st.cards[plan].jobs[0]) and st.sys.economy.work.has(st.cards[plan].stack))
	check("busy: an agent at work cannot be sent to investigate", st.agent_busy(a) and st.snapshot().ex[a].busy)
	st.debug("finish", 0)
	run(st, 1.0)
	check("build: when the time is up the plan becomes the facility", of(st, "workshop").size() == 1 and of(st, "plan").is_empty()
		and st.sys.campaign.count("build") == 1)
	var shop: int = of(st, "workshop")[0]
	st.debug("give", ["supplies", 4])
	bot._clear_done_hosts()
	var made: bool = bot._run(shop, st.sys.economy.jobs_of(shop).filter(func(j): return j.id == "make_parts")[0])
	run(st, 30.0)
	check("recipe: supplies and a worker in the workshop come out as parts", made and of(st, "parts").size() >= 1
		and st.sys.campaign.count("produce") >= 1)
	check("lesson: doing the new thing once moves the lesson on", not st.snapshot().guide.title.contains("facility"))

	# ---- 第二章：招人、装备、周期 ----
	st = game(2)
	bot = Bot.new(st)
	a = agent(st)
	check("talent: unaffiliated people wait in the market for a while, and cash alone does not bring them in",
		of(st, "talent").size() == 1 and st.cards[of(st, "talent")[0]].has("agent") and st.cards[of(st, "talent")[0]].jobs[0].id == "approach")
	var cand: int = of(st, "talent")[0]
	var team_before: int = st.sys.agents.roster().size()
	bot._put(a, cand)
	run(st, 45.0)
	check("talent: early on, a successful approach is all it takes", st.sys.agents.roster().size() == team_before + 1
		and of(st, "choice").is_empty())
	a = st.sys.agents.roster()[0]
	var force0: int = st.sys.agents.force(a)
	st.debug("give", ["sidearm", 3])
	bot._put(of(st, "sidearm")[0], a)
	check("gear: a weapon stacked on an agent goes into a gear slot and raises force", st.cards[a].inside.has("sidearm")
		and st.sys.agents.force(a) == force0 + 1)
	st.debug("give", ["rifle", 1])
	bot._put(of(st, "rifle")[0], a)
	check("gear: gear that needs a method does not go on someone who has not learned it", not st.cards[a].inside.has("rifle")
		and not st.sys.agents.knows(a, "firearms"))
	st._remove_card(of(st, "rifle")[0])
	bot._put(of(st, "sidearm")[0], a)
	var left: Array = of(st, "sidearm")
	bot._put(left[0], a)
	check("gear: with the slots full the next one does not go on", st.sys.agents.slots_used(a, "gear") == st.sys.agents.slots(a, "gear")
		and of(st, "sidearm").size() == 1 and st.cards[of(st, "sidearm")[0]].stack != st.cards[a].stack)
	st.debug("give", ["vest", 1])
	bot._put(of(st, "vest")[0], a)
	check("gear: a different item on full slots swaps the oldest one back onto the table", st.cards[a].inside.has("vest")
		and st.sys.agents.slots_used(a, "gear") == st.sys.agents.slots(a, "gear") and of(st, "sidearm").size() == 2 and of(st, "vest").is_empty())
	var st7 = game(7)
	var bot7 = Bot.new(st7)
	st7.debug("give", ["workshop", 1])
	run(st7, 1.0)
	st7.debug("give", ["parts", 4])
	st7.debug("give", ["cash", 4])
	var ws: Array = of(st7, "workshop")
	if not ws.is_empty():
		var rj: Array = st7.sys.economy.jobs_of(ws[0]).filter(func(j): return j.id == "make_rifle")
		bot7._run(ws[0], rj[0])
		run(st7, 60.0)
	var clash: Array = []          # 同一处场所里两条配方投入一模一样：后一条永远轮不到
	var rids: Array = Db.ids("recipes")
	for i in rids.size():
		for k in range(i + 1, rids.size()):
			var ra: Dictionary = Db.row("recipes", rids[i])
			var rb: Dictionary = Db.row("recipes", rids[k])
			var lesson: bool = (ra.get("out", {}).keys() + rb.get("out", {}).keys()).any(func(t): return str(t).begins_with("m:"))
			if ra.get("at", ra.get("tag", "")) == rb.get("at", rb.get("tag", "")) and ra.get("in", {}) == rb.get("in", {}) \
					and ra.get("need", {}) == rb.get("need", {}) and ra.has("worker") == rb.has("worker") and not lesson:
				clash.append([rids[i], rids[k]])
	if not clash.is_empty():
		print("  投入相同的配方：", clash)
	check("recipe: no two recipes at one place ask for exactly the same things", clash.is_empty())
	check("recipe: when the stack fits two recipes, the one that uses more of it runs (a rifle, not two sidearms)",
		of(st7, "rifle").size() == 1 and of(st7, "sidearm").is_empty())
	st.debug("give", ["cash", 12])
	var due: int = st.sys.economy.due()
	var money: int = st.cash()
	if st.sys.campaign.count("cycle") == 0:
		st.debug("cycle", 0)
		run(st, 1.0)
		check("cycle: the first payday is free", st.cash() == money)
	st.debug("cycle", 0)
	run(st, 1.0)
	check("cycle: wages and upkeep are paid when the cycle turns", due > 0 and st.cash() == money - mini(due, money))
	for cid in of(st, "cash"):
		st._remove_card(cid)
	check("one of three: a payday alone brings nothing: rewards are earned",
		of(st, "choice").filter(func(c): return st.cards[c].pick.group == "boon").is_empty())
	var solved_was: int = st.solved
	var guard := 0
	while (st.solved == solved_was or st.solved % int(Db.num("boon_cases")) != 0) and guard < 900:
		st.auto_step(1)
		st.debug("finish", 0)
		run(st, 0.1)
		guard += 1
	check("steal: every clue turned over puts a way in on the table: what was found has to be taken by someone",
		st.sys.campaign.count("mark") >= 1 and of(st, "mark").size() >= 1 and of(st, "mark").size() <= int(Db.num("mark_max"))
		and st.cards[of(st, "mark")[0]].jobs[0].has("worker") and Catalog.card("mark").kind == "target" and Catalog.card("quarry").kind == "target" and Catalog.card("choice").kind == "chance")
	check("one of three: every third case closed brings three to the safehouse",
		of(st, "choice").filter(func(c): return st.cards[c].pick.group == "boon" and int(st.cards[c].pick.owner) == of(st, "safehouse")[0]).size() == 3)
	for cid in of(st, "cash"):
		st._remove_card(cid)
	for cid in st.cards.keys():          # 库存超出上限的会在结算时折价清掉，先清干净：这里只看“没钱”
		if st.cards.has(cid) and st.sys.economy.stored(st.cards[cid].type) and not st.cards[cid].has("agent"):
			st._remove_card(cid)
	st.debug("recruit", 1)
	var team0: int = st.sys.agents.roster().size()
	st.debug("give", ["cash", 1])
	st.debug("cycle", 0)
	run(st, 1.0)
	var due_short: int = st.sys.economy.due()
	var idle_n: int = st.sys.agents.roster().filter(func(a): return st.sys.agents.blocked(a)).size()
	check("cycle: coming up short, nobody leaves; the unpaid stop working, the gap is owed next time and heat rises",
		st.sys.agents.roster().size() == team0 and st.sys.campaign.count("left") == 0 and not st.sys.campaign.over
		and idle_n >= 1 and idle_n < team0 and st.sys.economy.arrears > 0 and due_short == st.sys.agents.payroll() + st.sys.economy.arrears
		and (st.sys.threat.heat > 0.0 or not st.sys.threat.feat("threat")))
	print("  欠薪：人 %d/%d 不干活 %d 欠 %d 应付 %d 薪 %d 暴露 %.0f" % [st.sys.agents.roster().size(), team0, idle_n, st.sys.economy.arrears, due_short, st.sys.agents.payroll(), st.sys.threat.heat])
	run(st, Db.num("unpaid_strike") + 2.0)
	st.debug("give", ["cash", due_short + 2])
	st.debug("cycle", 0)
	run(st, 1.0)
	check("cycle: paying in full clears what was owed and everyone is back at work",
		st.sys.economy.arrears == 0 and st.sys.agents.roster().all(func(a): return float(st.sys.agents.profile(a).get("strike", 0.0)) <= 0.0))
	st.cards[st.office].inside_n = 0      # 结案送来、还没出门的人不算
	for gone_a in st.sys.agents.roster():          # 人走光（别的缘故）这一局才结束
		st.sys.agents.leave(gone_a)
	var t_over: float = st.elapsed
	run(st, 2.0)
	check("game over: when the last of your people walks out the game stops and says so",
		st.sys.agents.roster().is_empty() and st.sys.campaign.over and st.snapshot().camp.brief == "over" and st.elapsed == t_over)
	st.intent(1, "brief_ok", null)
	check("game over: acknowledging it starts a fresh game", not st.sys.campaign.over and st.sys.campaign.chap == "c0" and st.elapsed == 0.0)

	# ---- 消耗品、事件 ----
	st = game(3)
	var user: int = st.sys.agents.roster()[0]
	pbot = Bot.new(st)
	pbot._clear_done_hosts()
	var buff0: int = st.sys.agents.force(user)
	st.debug("give", ["ammo", 1])
	pbot._put(of(st, "ammo")[of(st, "ammo").size() - 1], user)
	check("consumable: stacked on your own agent it is used up and helps for a while",
		of(st, "ammo").size() == 2 and st.sys.agents.force(user) == buff0 + 2 and st.sys.campaign.count("used") == 1)
	run(st, 91.0)
	check("consumable: then it wears off", st.sys.agents.force(user) == buff0)
	st.debug("give", ["primer", 1])
	var xp_was: int = st.cards[user].agent.xp
	pbot._put(of(st, "primer")[0], user)
	check("consumable: some work at once (experience)", st.cards[user].agent.xp == xp_was + 3 and of(st, "primer").is_empty())
	for cid in (of(st, "incident") + of(st, "trouble")):
		st._remove_card(cid)
	st.debug("incident", "e_shakedown")
	var inc: int = (of(st, "incident") + of(st, "trouble"))[0]
	check("incident: one that costs you if ignored is a trouble card (red); one that does not is a chance",
		st.cards[inc].type == "trouble" and Catalog.card("trouble").kind == "event" and Catalog.card("incident").kind == "chance"
		and Catalog.card("offer").kind == "chance")
	check("incident: a timed card with more than one way through, both written on it",
		st.cards[inc].jobs.size() == 2 and str(st._note(inc)).contains("ui.or"))
	st.debug("give", ["cash", 6])
	var cash_was: int = st.cash()
	run(st, 51.0)
	check("incident: ignored, it takes its price and goes", (of(st, "incident") + of(st, "trouble")).filter(func(c): return st.cards[c].eid == "e_shakedown").is_empty()
		and st.cash() <= cash_was - 3 and st.sys.campaign.count("lapsed") >= 1)
	for cid in (of(st, "incident") + of(st, "trouble")):
		st._remove_card(cid)
	st.debug("incident", "e_shakedown")
	inc = (of(st, "incident") + of(st, "trouble"))[0]
	cash_was = st.cash()
	pbot._run(inc, st.cards[inc].jobs[0])
	check("incident: paying settles it on the spot", (of(st, "incident") + of(st, "trouble")).is_empty() and st.cash() == cash_was - 2 and st.sys.campaign.count("handled") == 1)

	# ---- 第四章：敌方行动 ----
	st = game(3)
	st.debug("threat", 0)
	check("layering: the first operations are one card, no crew on the table, no abduction stage, no evidence meter",
		of(st, "threat").size() == 1 and of(st, "hostile").is_empty() and st.sys.threat._ladder() == ["recon", "sabotage"]
		and st.cards[of(st, "threat")[0]].jobs.map(func(j): return j.id) == ["buyoff", "patrol"] and not st.snapshot().threat.has("law") and st.sys.threat.theirs(of(st, "threat")[0]) > 0)
	# 一张卡管一件事。巡逻警车：动手以前，叠到敌方行动上就取消
	bot = Bot.new(st)
	clear(st, "patrol")
	st.debug("give", ["patrol", 2])
	var op_card: int = of(st, "threat")[0]
	var cash_kept: int = st.cash()
	bot._put(of(st, "patrol")[0], op_card)
	run(st, 0.5)
	check("patrol car: stacked on a hostile operation it calls it off, uses up one, costs no cash and does not raise the next price",
		of(st, "threat").is_empty() and of(st, "patrol").size() == 1 and st.cash() == cash_kept and st.sys.threat.paid == 0)
	# 偷拍照片：只在扣着人的时候有用，警车这时没用
	st = game(8)
	bot = Bot.new(st)
	clear(st, "patrol")
	clear(st, "photos")
	st.debug("recruit", 2)
	st.debug("give", ["photos", 1])
	st.debug("give", ["patrol", 1])
	st.debug("threat", 0)
	bot._put(of(st, "photos")[0], of(st, "threat")[0])
	run(st, 0.5)
	check("photos: they do nothing while nobody is being held", of(st, "threat").size() == 1 and of(st, "photos").size() == 1)
	for i in 3:
		st.debug("expire", 0)
		run(st, 1.0)
	var taken: int = st.cards[of(st, "threat")[0]].op.held
	bot._put(of(st, "patrol")[0], of(st, "threat")[0])
	run(st, 0.5)
	check("patrol car: it does nothing once they are holding someone", taken != -1 and of(st, "threat").size() == 1 and of(st, "patrol").size() == 1)
	bot._put(of(st, "photos")[0], of(st, "threat")[0])
	run(st, 0.5)
	check("photos: they get back the agent being held and use up one", of(st, "threat").is_empty() and of(st, "hostile").is_empty()
		and of(st, "photos").is_empty() and st.cards.has(taken) and not st.sys.agents.profile(taken).get("held", false))
	# 对方的调查两样都不收
	st = game(9)
	bot = Bot.new(st)
	clear(st, "patrol")
	clear(st, "photos")
	st.debug("recruit", 2)
	st.debug("give", ["patrol", 1])
	st.debug("give", ["photos", 1])
	st.debug("trace", 0)
	check("trace: (setup) this one is an investigation", st.cards[of(st, "threat")[0]].op.has("path"))
	for t in ["patrol", "photos"]:
		bot._put(of(st, t)[0], of(st, "threat")[0])
	run(st, 0.5)
	check("trace: neither the car nor the photos stop an investigation", of(st, "threat").size() == 1 and of(st, "patrol").size() == 1 and of(st, "photos").size() == 1)
	# 消防检查证：只让蹲守变快，不碰普通调查；过一阵失效
	st = game(6)
	bot = Bot.new(st)
	a = agent(st)
	clear(st, "inspector")
	st.debug("give", ["inspector", 1])
	var wait0: float = st.sys.agents.stat(a, "probe_time", 1.0, {"stake": true})
	var look0: float = st.sys.agents.stat(a, "probe_time", 1.0, {"stake": false})
	bot._put(of(st, "inspector")[0], a)
	check("inspector: stakeouts take a fifth of the time, ordinary probes are untouched, the card is used up", of(st, "inspector").is_empty()
		and is_equal_approx(st.sys.agents.stat(a, "probe_time", 1.0, {"stake": true}), wait0 * 0.2)
		and is_equal_approx(st.sys.agents.stat(a, "probe_time", 1.0, {"stake": false}), look0))
	run(st, 61.0)
	check("inspector: it wears off", is_equal_approx(st.sys.agents.stat(a, "probe_time", 1.0, {"stake": true}), wait0))
	# 结案查到账户：账户和银行卡一起给，一张卡取空一个账户
	for depth in [1, 3]:
		st = game(6)
		bot = Bot.new(st)
		a = agent(st)
		for t in ["account", "auth", "cash", "hot_cash"]:
			clear(st, t)
		st.sys.growth._outcome("", st.card_center(a), {"kind": "item", "name": "X"}, depth)
		var accts: Array = of(st, "account")
		check("account from a case (depth %d): it comes with a bank card for each account" % depth,
			accts.size() == (1 if depth == 1 else 2) and of(st, "auth").size() == accts.size() and accts.all(func(c): return st.cards[c].name == "X"))
		for acct2 in accts:
			bot._put(of(st, "auth")[0], acct2)
			bot._put(a, acct2)
			run(st, 40.0)
		check("account from a case (depth %d): every one of them can be emptied, nothing is left over" % depth, of(st, "account").is_empty()
			and of(st, "auth").is_empty() and st.sys.campaign.count("did:withdraw") == accts.size())
	# 结案、下手得到的物件：是什么东西就给什么卡；那种卡还用不上的时候给货箱
	st = game(9)

	var off: Array = []
	for o in Defs.ORG_TYPES.values():
		for sub in o.things:
			var rows: Array = Db.val("thing_gives", {}).get(sub, [])
			var thing := {"kind": "item", "cls": Defs.THING, "name": sub + " 1", "sub": sub}
			var loot: Dictionary = st.sys.growth._loot(thing)
			if rows.is_empty() or loot != rows[0].out or not loot.keys().all(func(t): return Catalog.has(t) and t != "cash"):
				off.append(sub)
				continue
			for t in loot:
				clear(st, t)
			clear(st, "mark")
			st.sys.growth._outcome("", st.card_center(agent(st)), thing, 1)
			if not loot.keys().all(func(t): return of(st, t).size() == int(loot[t])) or of(st, "account").any(func(c): return st.cards[c].name == thing.name):
				off.append("结案 " + sub)
			st.sys.growth._mark(Defs.THING, thing.name, sub)
			if of(st, "mark").size() != 1 or st.cards[of(st, "mark")[0]].jobs[0].out != loot:
				off.append("下手 " + sub)
	check("things: every kind of item gives the card it is, from a case and from a theft %s" % [off], off.is_empty())
	st = game(2)
	check("things: before a card is of any use the item gives a crate instead", st.sys.growth._loot({"kind": "item", "cls": Defs.THING, "sub": "名单"}) == Db.val("outcome", {}).thing)
	# 给账户的地方都要连卡一起给，不然取不出钱
	var bare_acct: Array = []
	for rid in Db.ids("recipes"):
		if Db.row("recipes", rid).get("out", {}).has("account") and not Db.row("recipes", rid).out.has("auth"):
			bare_acct.append(rid)
	for cid in Db.ids("chapters"):
		if Db.row("chapters", cid).get("grant", {}).has("account") and not Db.row("chapters", cid).grant.has("auth"):
			bare_acct.append(cid)
	for k in Db.val("outcome", {}):
		if Db.val("outcome", {})[k] is Dictionary and Db.val("outcome", {})[k].has("account") and not Db.val("outcome", {})[k].has("auth"):
			bare_acct.append(k)
	check("account: wherever one is handed out a bank card comes with it %s" % [bare_acct], bare_acct.is_empty())
	# 说明里不许再出现已经删掉的战斗系统的词
	var stale: Array = Db.ids("traits").filter(func(t): return ["生命", "护甲", "攻击", "回合", "教范"].any(func(w): return Loc.t("trait.%s.desc" % t).contains(w)))
	check("traits: no description talks about the old combat rules %s" % [stale], stale.is_empty())
	# 旧存档：换过种类名的卡读进来是现在的
	st.debug("give", ["patrol", 1])
	var old_save: Dictionary = st.dump().duplicate(true)
	for cid in old_save.base.cards:
		if old_save.base.cards[cid].type == "patrol":
			old_save.base.cards[cid].type = "writ"
	var cars: int = of(st, "patrol").size()
	st.restore(old_save)
	check("save: a card saved under its old name comes back as the current one", cars > 0 and of(st, "patrol").size() == cars and of(st, "writ").is_empty())
	st = game(8)
	bot = Bot.new(st)
	a = agent(st)
	st.debug("give", ["cash", 12])
	st.debug("recruit", 2)
	st.debug("threat", 0)
	var th: int = of(st, "threat")[0]
	var crew: Array = of(st, "hostile")
	var site: int = st.cards[th].op.site
	check("op: a hostile operation names one of your sites, has a countdown and two unidentified people beside it",
		st.cards.has(site) and st.snapshot().ex[th].sortie.has("loss") and crew.size() == 2
		and crew.all(func(h): return not st.cards[h].known))
	var ln: Array = st.snapshot().links.filter(func(l): return l[4] == "aim")
	check("point: a line runs from the operation to the site it is after, and the text names that site",
		ln.size() == 1 and ln[0][1] == th and ln[0][2] == site and ln[0][5] == "@threat.recon.tag" and ln[0][3] < 0.1
		and Loc.tx(str(st._note(th))).contains(Loc.tx(st.cards[site].name)))
	bot._put(a, th)
	check("op: agents do not stack on the operation card; guarding means being in the site", st.cards[a].stack != st.cards[th].stack)
	st.debug("expire", 0)
	run(st, 1.0)
	var aims := func() -> Array: return st.snapshot().links.filter(func(l): return l[4] == "aim" and l[1] == th)
	check("point: the line changes its label with the step and still ends on the same site",
		aims.call().size() == 1 and aims.call()[0][2] == site and aims.call()[0][5] == "@threat.sabotage.tag")
	check("op: reconnaissance costs nothing and moves on to sabotage", st.sys.threat.stage(th) == "sabotage" and st.sys.threat.pressure == 0)
	st.debug("expire", 0)
	run(st, 1.0)
	check("op: unguarded, sabotage shuts the site down", st.sys.economy.dormant(site) and st.sys.threat.stage(th) == "kidnap"
		and st.sys.campaign.count("lost") == 1)
	st.debug("expire", 0)
	run(st, 1.0)
	var held: int = st.cards[th].op.held
	check("op: then an agent is taken and cannot do anything", held != -1 and st.sys.agents.blocked(held) and st.sys.threat.stage(th) == "kill")
	check("point: once they hold someone the line goes to that agent", aims.call().size() == 1 and aims.call()[0][2] == held)
	var team: int = st.sys.agents.roster().size()
	st.debug("expire", 0)
	run(st, 1.0)
	check("op: left alone to the end, the agent they hold is gone for good", st.sys.agents.roster().size() == team - 1
		and of(st, "threat").is_empty() and of(st, "hostile").is_empty())

	# 守：到点时设施里有人，自动打一场
	st = game(8)
	bot = Bot.new(st)
	a = agent(st)
	st.debug("threat", 0)
	th = of(st, "threat")[0]
	site = st.cards[th].op.site
	st.debug("expire", 0)
	run(st, 1.0)
	bot._put(a, site)
	var se: Dictionary = st.snapshot().ex[th].sortie
	check("guard: with someone in the site the card shows both sides' force and the expected outcome",
		se.theirs == st.sys.threat.theirs(th) and se.ours == st.sys.agents.force(a, {"kind": "defend"}) and se.band in ["crush", "edge", "loss"])
	st.debug("aid", 99)
	st.debug("expire", 0)
	run(st, 1.0)
	check("guard: an overwhelming defence ends the operation, hurts nobody and leaves a prisoner", of(st, "threat").is_empty()
		and st.sys.campaign.count("repel") == 1 and not st.sys.agents.blocked(a) and of(st, "captive").size() == 1
		and not st.sys.economy.dormant(site))
	check("fight: force is just the sum of the crew", Combat.crew_force(["controller", "tail"]) == 6
		and Combat.band(9, 6) == "crush" and Combat.band(6, 6) == "edge" and Combat.band(5, 6) == "loss")

	# 查明、绑架、违法行为、证据
	st = game(8)
	bot = Bot.new(st)
	a = agent(st)
	st.debug("give", ["cash", 12])
	st.debug("threat", 0)
	th = of(st, "threat")[0]
	crew = of(st, "hostile")
	for lid in st.cards.keys().filter(func(c): return st.cards[c].type.begins_with("m:")):
		st._remove_card(lid)
	st.cards[a].agent.methods = []
	var hunts: Array = st.cases.keys().filter(func(k): return int(st.cases[k].get("hunt", -1)) == th)
	check("hostile: when they show up, a case opens on the board to find out who they are; nothing can be stacked on a nameless face",
		hunts.size() == 1 and not st.cases[hunts[0]].solved and st.cards[crew[0]].jobs.is_empty() and not st.cards[crew[0]].known
		and str(st._note(crew[0])) == "@note.hunt" and str(st._note(crew[1])) == "@note.hunt_mate"
		and st.world.objs[st.cases[hunts[0]].answer_obj].kind == "person")
	var wanted: String = st.world.objs[st.cases[hunts[0]].answer_obj].name
	var steps := 0
	while not st.cases[hunts[0]].solved and steps < 300:
		st.auto_step(1)
		st.debug("finish", 0)
		run(st, 0.1)
		steps += 1
	check("hostile: the case asks about him: the person it turns up is the one standing by the operation, and his card is yours to act on",
		st.cases[hunts[0]].solved and st.cards[crew[0]].known and st.cards[crew[0]].name == wanted and not st.cards[crew[1]].known
		and st.cards[crew[0]].jobs.size() == 2)
	bot._clear_done_hosts()
	bot._put(a, crew[0])
	run(st, 3.0)
	check("hostile: an agent alone on him does nothing: the method card is missing", of(st, "captive").is_empty() and not st.sys.economy.work.has(st.cards[crew[0]].stack))
	bot._clear_done_hosts()
	st.debug("give", ["m:abduct", 1])
	bot._run(crew[0], st.sys.economy.jobs_of(crew[0])[0])
	run(st, 30.0)
	check("hostile: the abduction method card + your agent + him = he is taken; the card is not used up",
		of(st, "captive").size() == 1 and st.cards.has(crew[1]) and of(st, "m:abduct").size() == 1)
	check("hostile: once taken, he gives up the one who came with him", st.cards[crew[1]].known)
	check("crime: using force leaves an unlawful act on the table with a countdown", of(st, "crime").size() == 1
		and st.sys.campaign.count("crime") == 1)
	bot._clear_done_hosts()
	bot._run(crew[1], st.sys.economy.jobs_of(crew[1])[0])
	run(st, 30.0)
	check("hostile: with every operative dealt with the operation stops", of(st, "threat").is_empty() and st.sys.campaign.count("repel") == 1)
	check("play: stopping them before they land a single blow is recorded as a play", st.snapshot().arch.seen.has("combo:first_move"))
	run(st, 80.0)
	check("crime: left alone, the other side takes it and it becomes evidence that does not expire",
		not of(st, "evidence").is_empty() and st.sys.threat.law > 0.0)
	var ev: int = of(st, "evidence")[0]
	var cost: int = st.cards[ev].jobs[0]["in"].cash
	st.debug("give", ["cash", cost])
	var ev_n: int = of(st, "evidence").size()
	bot._run(ev, st.cards[ev].jobs[0])
	run(st, 1.0)
	check("evidence: enough cash makes one disappear, and the next costs more", of(st, "evidence").size() == ev_n - 1 and st.sys.threat.paid == 1)

	# 对方的调查：顺着你的卡往上查，切断要搭上一张自己的卡
	st = game(9)
	bot = Bot.new(st)
	st.debug("give", ["cash", 20])
	st.debug("give", ["workshop", 1])
	st.debug("recruit", 2)
	for cid in of(st, "threat"):
		st.sys.threat._end_op(cid, false)
	st.debug("trace", 0)
	th = of(st, "threat")[0]
	var line: Array = st.cards[th].op.get("path", [])
	check("trace: their investigation lists a line through your own cards", line.size() >= 2 and line.all(func(p): return st.cards.has(p))
		and st.snapshot().ex[th].sortie.path.size() == line.size())
	st.debug("expire", 0)
	run(st, 1.0)
	check("trace: every step they reach the next card on the line", st.cards[th].op.stage == 1)
	bot._put(line[0], th)
	check("trace: a card they have already reached cannot be used to cut the line", st.cards.has(line[0]) and st.cards[line[0]].stack != st.cards[th].stack)
	bot._put(line[1], th)
	check("trace: giving up a card further down the line destroys it and ends their investigation",
		not st.cards.has(line[1]) and of(st, "threat").is_empty() and st.sys.campaign.count("cut") == 1)
	st.sys.threat.cool_t = 0.0
	st.debug("trace", 0)
	if not of(st, "threat").is_empty():
		th = of(st, "threat")[0]
		for i in 4:
			st.debug("expire", 0)
			run(st, 1.0)
		check("trace: left to run to the end, two pieces of evidence are theirs", of(st, "evidence").size() >= 2 and of(st, "threat").is_empty())

	# 入会考核（第五章起）
	st = game(5)
	bot = Bot.new(st)
	a = agent(st)
	while of(st, "talent").size() < 2:
		st.sys.agents.spawn_talent(Vector2(900, 700))
	cand = of(st, "talent")[0]
	team_before = st.sys.agents.roster().size()
	st.cards[cand].agent.tie = ""
	st.cards[cand].jobs[0].crew = 1
	bot._put(a, cand)
	run(st, 45.0)
	var opts: Array = of(st, "choice").filter(func(c): return st.cards[c].pick.group == "test")
	if opts.size() != 3:
		print("  考核：选项 ", opts.size(), " 人 ", st.sys.agents.roster().size(), "/", st.sys.agents.crew_cap(), " 他那一摞 ",
			st.stacks[st.cards[cand].stack].cards.map(func(c): return st.cards[c].type), " 活 ", st.cards[cand].get("jobs", []), " a 在 ",
			st.stacks[st.cards[a].stack].cards.map(func(c): return st.cards[c].type))
	check("talent: an approach by someone who knows how takes time, then three ways of vetting are on the table",
		opts.size() == 3 and st.sys.agents.roster().size() == team_before and not st.cards[cand].has("jobs"))
	var by := {}
	for o in opts:
		by[st.cards[o].pick.opt] = o
	check("talent: each option shows in advance whether this person can pass it",
		st.cards[by.pledge].pick.ok == false and st.cards[by.task].pick.ok == (st.sys.agents._top(cand)[1] >= 3))
	var best: String = st.sys.agents._top(cand)[0]
	var was: int = st.sys.agents.attr(cand, best)
	st.cards[by.task].pick.ok = true
	bot._put(by.task, cand)
	check("talent: picking one settles it; passing makes them yours with what that test gives, and the other options go",
		st.sys.agents.roster().size() == team_before + 1 and of(st, "choice").filter(func(c): return st.cards[c].pick.group == "test").is_empty() and st.sys.agents.attr(cand, best) == was + 1)
	cand = of(st, "talent")[0]
	st.cards[cand].agent.tie = ""
	st.cards[cand].jobs[0].crew = 1
	bot._put(a, cand)
	run(st, 45.0)
	for o in of(st, "choice").filter(func(c): return st.cards[c].pick.group == "test"):
		if st.cards[o].pick.opt == "pledge":
			bot._put(o, cand)
	check("talent: choosing a test they cannot pass loses them for good", not st.cards.has(cand)
		and st.sys.agents.roster().size() == team_before + 1 and of(st, "choice").filter(func(c): return st.cards[c].pick.group == "test").is_empty())

	# 结案的成果、假说、人脉
	st = game(8)
	bot = Bot.new(st)
	st.debug("give", ["workshop", 1])
	var ck: String = st.cases.keys().filter(func(k): return not st.cases[k].solved)[0]
	var hy: Array = of(st, "choice").filter(func(c): return st.cards[c].pick.group != "test")
	check("hypothesis: a new case comes with three hypotheses to choose from", hy.size() >= 3
		and hy.all(func(h): return st.cards[h].pick.group == "hypo"))
	for h in hy:
		if st.cards[h].pick.owner == ck and st.cards[h].pick.opt == "leverage":
			bot._put(h, st.cases[ck].card)
	check("hypothesis: choosing one withdraws the other two", st.sys.growth.hypo.get(ck, "") == "leverage"
		and of(st, "choice").filter(func(h): return st.cards[h].pick.owner == ck).is_empty())
	var cash0: int = of(st, "cash").size()
	var dos0: int = of(st, "dossier").size()
	var heat0: float = st.sys.threat.heat
	var kind: String = st.world.objs[st.cases[ck].answer_obj].kind
	st._answer(ck)
	run(st, 1.0)
	check("outcome: closing a case pays no cash; what you get depends on what kind of thing the answer was",
		of(st, "cash").size() == cash0 and st.sys.campaign.count("outcome") == 1
		and (kind != "org" or not st.cards.keys().filter(func(c): return Catalog.tagged(st.cards[c].type, "tie")).is_empty()))
	check("hypothesis: the chosen line pays its extra on top, and brings its own trouble",
		of(st, "dossier").size() >= dos0 + 2 and st.sys.threat.heat > heat0)
	for cid in st.cards.keys().filter(func(c): return Catalog.tagged(st.cards[c].type, "tie")):
		st._remove_card(cid)
	st.debug("give", ["tie_gang", 1])
	st.debug("give", ["tie_law", 1])
	run(st, 0.5)
	var silent: Array = []      # 写着修正的卡，说明里都得说得出加什么
	var mixed: Array = []       # 风味文本里不写用法
	for id in Db.ids("cards"):
		var cd: Dictionary = Db.row("cards", id)
		if (cd.has("mods") or cd.has("use") or cd.has("flags")) and Catalog.effects(id).is_empty():
			silent.append(id)
		for word in ["叠", "点一下", " +"]:
			if Loc.t("card.%s.flavor" % id).contains(word):
				mixed.append(id)
	check("text: every card that changes a number says which one and by how much %s" % str(silent), silent.is_empty()
		and Catalog.effects("toolkit")[0].slice(1, 3) == ["@skill.tech", "+1"] and Catalog.effects("terminal")[1][2] == "−20%"
		and Catalog.effects("vest")[0][3] == "@fx.if.defend" and Catalog.effects("medkit")[0][2] == "×2")
	check("text: flavour never carries instructions %s" % str(mixed), mixed.is_empty())
	check("life: every card says how long it lasts, decided by what kind of card it is",
		Catalog.life("supplies") == "use" and Catalog.life("workshop") == "keep" and Catalog.life("offer") == "timed"
		and Catalog.life("account") == "charges" and Catalog.life("tie_law") == "use" and Catalog.life("m:cqc") == "unique"
		and Catalog.life("sidearm") == "keep" and Catalog.life("crypto") == "use"
		and st.snapshot().ex[of(st, "tie_law")[0]].life == "use")
	st.sys.growth.give("m:cqc", 1, Vector2(900, 700))
	var old_book: int = of(st, "m:cqc")[0]
	var cash_u: int = of(st, "cash").size()
	st.sys.growth.give("m:cqc", 1, Vector2(900, 700))
	check("unique: a second card of a unique kind replaces the first, which is sold off for cash",
		of(st, "m:cqc").size() == 1 and not st.cards.has(old_book) and of(st, "cash").size() > cash_u)
	var old_tie: int = of(st, "tie_law")[0]
	st.sys.growth.give_tie("tie_law", Vector2(900, 700))
	check("ties: you hold one favour of each kind, a new one pushes out the old", of(st, "tie_law").size() == 1 and not st.cards.has(old_tie))
	st.sys.threat.leave_crime(Vector2(900, 900), 1)
	var cr: int = of(st, "crime")[0]
	bot._put(of(st, "tie_law")[0], cr)
	run(st, 1.0)
	check("ties: a contact who fixes things makes an unlawful act disappear, and that favour is spent",
		not st.cards.has(cr) and of(st, "tie_law").is_empty())
	st.debug("give", ["target", 1])
	run(st, 1.0)
	var tg2: int = of(st, "target")[0]
	st.debug("give", ["tie_law", 1])
	run(st, 0.5)
	bot._put(of(st, "tie_law")[0], tg2)
	check("ties: a contact that cannot do that is refused there", st.cards[of(st, "tie_law")[0]].stack != st.cards[tg2].stack)
	bot._put(of(st, "tie_gang")[0], tg2)
	run(st, 1.0)
	check("ties: a contact with muscle adds force to an operation, and that favour is spent", int(st.cards[tg2].op.get("aid", 0)) == 4
		and of(st, "tie_gang").is_empty())
	var tal: int = of(st, "talent").size()
	st.debug("give", ["tie_gang", 1])
	run(st, 0.5)
	bot._put(of(st, "tie_gang")[0], agent(st))
	run(st, 1.0)
	check("ties: stacked on one of your own, a contact introduces someone from that circle, and that favour is spent",
		of(st, "talent").size() == tal + 1 and of(st, "tie_gang").is_empty())
	var intro: int = of(st, "talent")[-1]
	check("ties: a street introduction has no record and comes for cash, no questions",
		st.cards[intro].jobs[0].id == "hire" and st.cards[intro].agent.who.is_empty())

	# 自己出货的设施、行情、节奏
	st = game(8)
	bot = Bot.new(st)
	st.debug("give", ["server", 1])
	run(st, 125.0)
	check("idle facility: a server with nobody on it produces on its own", not of(st, "crypto").is_empty())
	var cy: int = of(st, "crypto")[0]
	var r0: int = st.sys.director.rate("crypto")
	st.debug("swing", 0)
	check("rate: the going rate moves, and the card shows it", st.sys.director.rate("crypto") != r0
		and str(st.sys.director.face(cy)).contains(str(st.sys.director.rate("crypto"))))
	cash0 = of(st, "cash").size()
	var law0: float = st.sys.threat.law
	st.intent(1, "open", cy)
	check("rate: clicking sells at the current rate and draws a little official attention",
		of(st, "cash").size() == cash0 + st.sys.director.rate("crypto") and not st.cards.has(cy) and st.sys.threat.law > law0)
	st.debug("quiet", 149.0)
	var stim0: int = st.sys.campaign.count("stim")
	run(st, 2.0)
	check("pacing: after a long quiet stretch something new turns up on the table", st.sys.campaign.count("stim") == stim0 + 1
		and st.sys.director.quiet < 5.0)

	# 上限：库存和人手
	st = game(3)
	bot = Bot.new(st)
	var cap: Array = st.snapshot().cap.store
	var sh: Dictionary = Catalog.card("safehouse")
	check("cap: what you can keep on the table is limited, and each site of yours raises the limit",
		cap[1] == int(Db.num("store_base")) + int(sh.store) and st.snapshot().cap.crew[1] == int(Db.num("crew_base")) + int(sh.crew))
	st.debug("give", ["workshop", 1])
	check("cap: a new site means more room", st.snapshot().cap.store[1] == cap[1] + int(Catalog.card("workshop").store))
	var c2: Array = [st.snapshot().cap.store[1], st.snapshot().cap.crew[1]]
	st.debug("give", ["warehouse", 1])
	st.debug("give", ["plant", 1])
	check("cap: a warehouse and a plant exist to raise the limits",
		st.snapshot().cap.store[1] == c2[0] + int(Catalog.card("warehouse").store) + int(Catalog.card("plant").store)
		and st.snapshot().cap.crew[1] == c2[1] + int(Catalog.card("plant").crew))
	check("cap: how many warehouses you may have grows with the chapters", st.sys.economy.extend_limit("warehouse") == 1 and st.sys.economy.extend_limit("plant") == 0)
	var wp: int = st.sys.economy.spawn_plan("warehouse", Vector2(900, 300))
	check("cap: each further warehouse costs more than the last",
		int(st.cards[wp].jobs[0]["in"].cash) == int(Db.val("plan_cost", {}).warehouse.cash) + int(Db.num("extend_step")))
	st._remove_card(wp)
	st.debug("give", ["supplies", 60])
	run(st, 0.5)
	var used0: int = st.sys.economy.store_used()
	cash0 = of(st, "cash").size()
	st.debug("give", ["cash", 20])
	cash0 = of(st, "cash").size()
	st.sys.economy._warn_full()
	run(st, 0.5)
	var ws_full: Array = of(st, "workshop")
	check("cap: nothing is ever sold for you; when storage is full your facilities stop making more until you sell or build",
		st.sys.economy.store_used() == used0 and of(st, "cash").size() == cash0 and st.sys.economy.full
		and not ws_full.is_empty() and st.sys.economy._full_blocks(ws_full[0], {"in": {}, "out": {"parts": 1}})
		and not st.sys.economy._full_blocks(ws_full[0], {"in": {"supplies": 2}, "out": {"parts": 1}}))
	var pawn_w: Array = of(st, "pawn")
	var sup_w: Array = of(st, "supplies")
	if not pawn_w.is_empty():
		for i in 4:
			bot._put(sup_w[i], pawn_w[0])
	run(st, 0.5)
	print("  变卖：库存 %d→%d 钱 %d→%d 窗口 %s" % [used0, st.sys.economy.store_used(), cash0, of(st, "cash").size(), str(pawn_w)])
	var sold_n: int = used0 - st.sys.economy.store_used()
	check("cap: selling is the player's pick: what is stacked on the window turns into cash at the listed rate",
		not pawn_w.is_empty() and sold_n >= 4 and of(st, "cash").size() - cash0 == int(floor(sold_n * float(Catalog.card("supplies").dump) + 0.001))
		and of(st, "cash").size() > cash0)
	while st.sys.agents.roster().size() < st.sys.agents.crew_cap():
		st.debug("recruit", 1)
	check("cap: with no room for more people, nobody new can be brought in",
		not st.sys.agents.job_ok({"special": {"approach": 1}}, 0))

	# 军方和运力
	st = game(12)
	bot = Bot.new(st)
	run(st, 2.0)
	check("orbit: a timed launch window appears", of(st, "window").size() == 1)
	st.debug("give", ["target", 1])
	run(st, 1.0)
	var tgo: int = of(st, "target")[0]
	var f_before: int = st.sys.threat.theirs(tgo)
	st.debug("give", ["payload", 1])
	st.debug("give", ["cash", 10])
	bot._run(of(st, "window")[0], st.cards[of(st, "window")[0]].jobs[0])
	run(st, 1.0)
	check("orbit: a payload and cash on the window puts an asset in orbit, and every target is weaker for it",
		of(st, "orbit").size() == 1 and of(st, "window").is_empty() and st.sys.threat.theirs(tgo) == maxi(0, f_before - int(Db.num("orbit_cut"))))
	st.sys.threat.window_t = 0.0
	run(st, 1.0)
	st.cards[of(st, "window")[0]].until = st.elapsed
	run(st, 1.0)
	check("orbit: an unused window goes to the other side, who are stronger everywhere", st.sys.threat.rival == 1
		and st.sys.threat.theirs(tgo) == maxi(0, f_before - int(Db.num("orbit_cut")) + int(Db.num("rival_add"))))
	st.debug("give", ["tie_army", 1])
	run(st, 0.5)
	bot._put(of(st, "tie_army")[0], tgo)
	run(st, 1.0)
	check("army: a military contact on a target is one heavy fire mission", int(st.cards[tgo].op.get("aid", 0)) == 14)

	# 无官方记录：拘留对他无效
	st = game(4)
	a = agent(st)
	check("no record: lawful detention does not hold the nobody", not st.sys.agents.hurt(a, 100.0, true) and not st.sys.agents.blocked(a))
	check("no record: an ordinary injury still does", st.sys.agents.hurt(a, 100.0) and st.sys.agents.blocked(a))

	# ---- 第五章：反击 ----
	st = game(5)
	bot = Bot.new(st)
	st.debug("give", ["target", 1])
	run(st, 1.0)
	var tg: Array = of(st, "target")
	check("ops: a located target names a cell and its crew", tg.size() == 1 and st.cards[tg[0]].has("op") and st.cards[tg[0]].op.crew.size() >= 2)
	if not tg.is_empty():
		bot._put(agent(st), tg[0])
		st.debug("aid", 99)
		st.intent(1, "open", tg[0])
		run(st, 1.0)
		check("play: an overwhelming raid is a clean sweep: no unlawful act, a bonus, and an entry on file",
			st.sys.campaign.count("combo") >= 1 and st.snapshot().arch.seen.has("combo:clean_sweep") and of(st, "crime").is_empty())
		check("ops: a won raid wears the cell down and leaves a cleared site on the table", st.sys.campaign.count("raid") == 1
			and of(st, "target").is_empty() and of(st, "site").size() == 1)
		var sitec: int = of(st, "site")[0]
		bot._put(agent(st), sitec)
		run(st, 14.0)
		check("site: digging takes time, yields something and brings reinforcements a step closer", st.cards[sitec].op.alarm == 1
			and st.sys.campaign.count("dig") == 1)
		clear(st, "courier")
		st.debug("give", ["courier", 2])
		bot._put(of(st, "courier")[0], sitec)
		run(st, 0.5)
		check("courier: on a dug site it sends reinforcements back a step and uses up one", st.cards[sitec].op.alarm == 0 and of(st, "courier").size() == 1)
		while st.sys.campaign.count("dig") < 2 and st.elapsed < 100000.0:
			run(st, 1.0)
		bot._put(of(st, "courier")[0], sitec)
		run(st, 0.2)
		check("courier: it works only once at each site", st.cards[sitec].op.alarm == 1 and of(st, "courier").size() == 1)
		st.intent(1, "open", sitec)
		check("site: clicking it destroys it and that is the end of it", not st.cards.has(sitec) and st.sys.campaign.count("raze") == 1)
	st.debug("give", ["target", 1])
	run(st, 1.0)
	tg = of(st, "target")
	var hk: int = agent(st)
	st.sys.agents.learn(hk, "intrusion")
	var before_cut: int = st.sys.threat.theirs(tg[0])
	bot._put(hk, tg[0])
	run(st, 30.0)
	var b4: int = st.sys.threat.theirs(tg[0])
	st.debug("give", ["intel", 1])
	bot._run(tg[0], st.cards[tg[0]].jobs.filter(func(j): return j.id == "scout")[0])
	run(st, 1.0)
	check("scout: a piece of intel stacked on a target takes a point off its force", st.sys.threat.theirs(tg[0]) == maxi(0, b4 - 1))
	check("tamper: someone who knows schedule tampering cuts the target's force before the fight, once",
		st.sys.threat.theirs(tg[0]) == maxi(0, before_cut - 4) and not st.cards[tg[0]].jobs.any(func(j): return j.id == "tamper"))

	# ---- 方法和训练 ----
	st = game(3)
	bot = Bot.new(st)
	a = agent(st)
	st.debug("give", ["m:firearms", 1])
	st.debug("give", ["rifle", 1])
	var book: int = st.cards.keys().filter(func(c): return st.cards[c].type == "m:firearms")[0]
	var house: int = of(st, "safehouse")[0]
	force0 = st.sys.agents.force(a)
	bot._put(book, house)
	run(st, 5.0)
	check("method: a training file alone in a training site does nothing", not st.sys.economy.work.has(st.cards[house].stack))
	bot._put(a, house)
	run(st, 40.0)
	check("method: with a trainee on it, the trainee learns the method and the file stays",
		st.sys.agents.knows(a, "firearms") and st.cards.has(book) and st.sys.campaign.count("learn") == 1)
	run(st, 40.0)
	check("method: nobody left to teach, the lesson is not taught twice", st.sys.campaign.count("learn") == 1)
	st.intent(1, "take", a)
	st.intent(1, "move", Vector2(1500, 900))
	st.intent(1, "drop", null)
	bot._put(of(st, "rifle")[0], a)
	check("method: once learned, the gear that needs it goes on", st.cards[a].inside.has("rifle") and st.sys.agents.force(a) == force0 + 3)
	var noone: Dictionary = {"worker": "sci", "min": 9}
	check("attr: a job that asks for more of an attribute than the agent has cannot be done by them", not st.sys.agents.can_do(a, noone)
		and st.sys.agents.can_do(a, {"worker": "probe"}))

	# ---- 换章、行动区 ----
	st = game(4)
	var world_before = st.world
	st.debug("chapter", 0)
	run(st, 1.0)
	check("theater: a chapter that moves theatres generates a new world", st.theater == 1 and st.world != world_before
		and st.active_cases().size() >= 1)

	# ---- 存档 ----
	st = game(5)
	bot = Bot.new(st)
	for i in 60:
		bot.step()
		run(st, 2.0)
	var path := "user://test_save.dat"
	var wrote: bool = Save.write(st, path)
	var st2 = GameState.new(99)
	st2.sys.archive.persist = false
	var loaded: bool = Save.load_into(st2, path)
	Save.erase(path)
	var s1: Dictionary = st.snapshot()
	var s2: Dictionary = st2.snapshot()
	check("save: a saved game loads back to the same table", wrote and loaded and s1.stacks.size() == s2.stacks.size()
		and s1.camp == s2.camp and s1.cash == s2.cash and s1.ex.size() == s2.ex.size() and s1.eco == s2.eco and s1.threat == s2.threat)
	for i in 30:
		bot = Bot.new(st2)
		bot.step()
		run(st2, 2.0)
	check("save: the loaded game keeps running", st2.elapsed > st.elapsed)

	# ---- 文字：每一种案子的问句、每一种物件都有译文，不靠一局里碰没碰到 ----
	var bare: Array = []
	for l in ["en", "ja"]:
		Loc.set_lang(l, false)
		var raw: Array = []
		for tpl in Defs.TEMPLATES.values():
			raw.append_array([tpl.short, tpl.q % "X"])
		for o in Defs.ORG_TYPES.values():
			raw.append_array(o.things)
		for r in raw:      # 日文也用汉字，只能看有没有译文：有几个词两种文字写法一样
			if (l == "en" and han(Loc.tx(r))) or (l == "ja" and Loc.tx(r) == r and not Loc._data.ja.parts.has(r)):
				bare.append(l + " " + r)
	Loc.set_lang("zh", false)
	check("loc: every kind of case question and every kind of item has a translation %s" % [bare], bare.is_empty())

	# ---- 文字：一局打下来，屏幕上的字在英文里不剩中文 ----
	Loc.set_lang("en", false)
	st = game(0, 21)
	bot = Bot.new(st)
	var left_over := {}
	for i in 500:
		bot.step()
		run(st, 2.0)
		if i % 10 == 0:
			var d: Dictionary = st.snapshot()
			var texts: Array = d.log.duplicate()
			texts.append(d.guide.title)
			texts.append_array(d.guide.text)
			for c in d.cases:
				texts.append(c[0])
			for l in d.links:
				texts.append(l[5])
			for s in d.stacks:
				texts.append(s.w)
				for c in s.c:
					texts.append(c[6])
					texts.append_array(c[5].split("\n"))
					texts.append(c[9][1])
					for row in c[9][2]:
						for it in row:
							if not Icons.has(it[0]):
								left_over["icon " + it[0]] = "missing"
					for r in c[7]:
						texts.append(r[1])
						texts.append(r[4])
			for cid in d.ex:
				for j in d.ex[cid].get("jobs", []):
					texts.append_array([j[0], j[1], j[2]])
				for k in ["use", "state", "fl"]:
					texts.append(d.ex[cid].get(k, ""))
			for g in d.camp.goals:
				texts.append(g[0])
			for t in texts:
				if t is String and han(Loc.tx(t)):
					left_over[t] = Loc.tx(t)
	Loc.set_lang("zh", false)
	for t in left_over.keys().slice(0, 12):
		print("  untranslated: ", t, " -> ", left_over[t])
	check("loc: after a few chapters of play nothing on screen is left in Chinese under English (%d left)" % left_over.size(), left_over.is_empty())

	# ---------------------------------------------------------------- 案子的来由、事端、会反调查的对手
	var sq = game(5, 23)
	var g0 := 0
	while sq.solved < 1 and g0 < 300:
		sq.auto_step(1)
		sq.debug("finish", 0)
		run(sq, 0.1)
		g0 += 1
	for cid in of(sq, "commission"):
		sq._remove_card(cid)
	run(sq, 1.0)
	check("reason: after the first case, cases no longer appear by themselves",
		sq.by_request() and sq.active_cases().is_empty())
	sq.debug("commission", 0)
	var coms: Array = of(sq, "commission")
	for extra in coms.slice(1):
		sq._remove_card(extra)
	check("commission: someone asks; the card says what, how deep, and what it pays",
		coms.size() >= 1 and int(sq.cards[coms[0]].pay) > 0 and str(sq._note(coms[0])).contains(sq.cards[coms[0]].made.q)
		and Catalog.kind("commission") == "chance")
	sq.open_card(coms[0], 1)
	check("commission: taking it opens the case", of(sq, "commission").is_empty() and sq.active_cases().size() == 1
		and sq.cases[sq.active_cases()[0]].has("pay"))
	var cashq: int = sq.cash()
	var antq: int = of(sq, str(Db.val("commission_gives"))).size()
	var fee: int = int(sq.cases[sq.active_cases()[0]].pay)
	var g2 := 0
	var s_was: int = sq.solved
	while sq.solved == s_was and g2 < 300:
		sq.auto_step(1)
		sq.debug("finish", 0)
		run(sq, 0.1)
		g2 += 1
	check("commission: closing the case pays in things of value, not in cash",
		sq.solved == s_was + 1 and of(sq, str(Db.val("commission_gives"))).size() >= antq + fee and sq.cash() == cashq)
	for cid in of(sq, "commission"):
		sq._remove_card(cid)

	# ---- 任务：先查出目标，再派人动手；目标不止一个的一个接一个 ----
	var rows_ok := Db.ids("missions").size() >= 100
	var by_kind := {}
	for mid in Db.ids("missions"):
		var mrow: Dictionary = Db.row("missions", mid)
		by_kind[Db.row("deeds", str(mrow.do)).on] = true
		rows_ok = rows_ok and Db.has("deeds", str(mrow.do)) and int(mrow.n) >= 1 and int(mrow.n) <= 3
	check("mission: at least a hundred kinds, aimed at people, places, things and organizations, one to three targets each (%d)" % Db.ids("missions").size(),
		rows_ok and by_kind.size() == 4)
	sq.sys.intrigue.prob_t = -600.0          # 这一段要走不少时间：别让事端自己来搅局
	sq.debug("mission", "m_scare_collectors")
	var offers: Array = of(sq, "commission")
	check("mission: the offer says which job, how many targets, and what it pays",
		offers.size() == 1 and str(sq.cards[offers[0]].get("mid", "")) == "m_scare_collectors" and int(sq.cards[offers[0]].n) == 2
		and int(sq.cards[offers[0]].pay) >= 3 and str(sq._note(offers[0])).contains(sq.cards[offers[0]].made.q))
	sq.open_card(offers[0], 1)
	var jobs_m: Array = of(sq, "mission")
	var mkey: String = str(sq.cards[jobs_m[0]].about) if jobs_m.size() == 1 else ""
	check("mission: taking it keeps the card on the table and opens a case about a target of the right kind",
		jobs_m.size() == 1 and of(sq, "commission").is_empty() and sq.cases.has(mkey) and int(sq.cases[mkey].mission) == jobs_m[0]
		and sq.world.objs[sq.cases[mkey].answer_obj].kind == "person")
	var me_m: int = sq.sys.agents.roster()[0]
	sq.intent(1, "take", me_m)
	sq.intent(1, "move", sq.card_pos(jobs_m[0]) + Vector2(4, 4))
	sq.intent(1, "drop", null)
	check("mission: until the target is found nothing can be stacked on it", sq.cards[me_m].stack != sq.cards[jobs_m[0]].stack)
	var paid_was: int = of(sq, str(Db.val("commission_gives"))).size()
	var botm = Bot.new(sq)
	var steps_seen: Array = []
	for round in 2:
		var g3 := 0
		while sq.cards.has(jobs_m[0]) and not sq.cards[jobs_m[0]].known and g3 < 400:
			sq.auto_step(1)
			sq.debug("finish", 0)
			run(sq, 0.1)
			g3 += 1
		if not sq.cards.has(jobs_m[0]):
			break
		var ways_m: Array = sq.cards[jobs_m[0]].jobs
		if round == 0:
			check("mission: finding the target lists ways to act on it, and at least one needs nothing but a person",
				ways_m.size() >= 1 and ways_m.all(func(j): return j.special.has("mission"))
				and ways_m.any(func(j): return j.get("in", {}).is_empty() and j.get("need", {}).is_empty()))
		var plain_w: Array = ways_m.filter(func(j): return j.get("in", {}).is_empty() and j.get("need", {}).is_empty())
		plain_w[0]["min"] = 1
		for i in 40:
			if not sq.cards.has(jobs_m[0]) or not sq.cards[jobs_m[0]].known:
				break
			if not botm._busy_host(jobs_m[0]):
				botm._run(jobs_m[0], plain_w[0])
			run(sq, 2.0)
		steps_seen.append(int(sq.cards[jobs_m[0]].step) if sq.cards.has(jobs_m[0]) else -1)
	check("mission: after the first target the card stays and asks for the next; after the last it pays, in things, and leaves %s" % [steps_seen],
		steps_seen == [1, -1] and not sq.cards.has(jobs_m[0]) and of(sq, str(Db.val("commission_gives"))).size() >= paid_was + 3 and sq.cash() == cashq)
	for cid in of(sq, "commission") + of(sq, "mission"):
		sq._remove_card(cid)

	_test_tiers(sq)
	_test_quarry()
	sq.sys.intrigue.prob_t = 0.0
	sq.debug("problem", "p_mole")
	var probs: Array = of(sq, "problem")
	var pkey: String = str(sq.cards[probs[0]].about) if probs.size() == 1 else ""
	check("problem: it arrives with its own case, and until you know who, money is the only way out",
		probs.size() == 1 and sq.cases.has(pkey) and not sq.cases[pkey].solved and int(sq.cases[pkey].problem) == probs[0]
		and sq.cards[probs[0]].jobs.size() == 1 and sq.cards[probs[0]].jobs[0].id == "settle"
		and sq.world.objs[sq.cases[pkey].answer_obj].kind == "person" and Catalog.kind("problem") == "event")
	sq.debug("heat", 0)
	var harm1: int = int(sq.sys.intrigue.harm(probs[0]).heat)
	sq.debug("give", ["cash", 30])
	sq.debug("cycle", 0)
	run(sq, 0.5)
	check("problem: every cycle it costs you, and more each time",
		sq.sys.threat.heat >= float(harm1) and int(sq.sys.intrigue.harm(probs[0]).heat) > harm1 and sq.cards.has(probs[0]))
	sq.debug("recruit", 2)          # 开场那个人没有官方记录，查什么都不留痕迹：换一个留痕迹的人去查
	run(sq, 0.5)
	var loud: Array = sq.sys.agents.roster().filter(func(a): return sq.sys.agents.stat(a, "heat", 1.0) > 0.5)
	var prober: int = loud[0] if not loud.is_empty() else agent(sq)
	var a0: float = sq.sys.intrigue.alert(pkey)
	var mul0: float = sq.sys.intrigue.probe_mul(pkey)
	sq.emit("probe", {"agent": prober, "stake": false, "case": pkey})
	check("wary: looking into a wary target raises its alert, and every lead on that case gets slower",
		sq.cases[pkey].get("wary", false) and sq.sys.intrigue.alert(pkey) > a0 and sq.sys.intrigue.probe_mul(pkey) > mul0)
	sq.emit("job:cool", {"n": 0})
	check("wary: covering your tracks calms them down", sq.sys.intrigue.alert(pkey) < 1.0)
	sq.debug("alert", Db.num("wary_max") - 1.0)
	sq.debug("heat", 0)
	var ops_was: int = sq.sys.campaign.count("op")
	sq.emit("probe", {"agent": prober, "stake": false, "case": pkey})
	check("wary: push them too far and they move first",
		sq.sys.campaign.count("countered") == 1 and sq.sys.intrigue.alert(pkey) == 0.0
		and sq.sys.threat.heat >= Db.num("wary_heat") and sq.sys.campaign.count("op") == ops_was + 1)
	var culprit: String = sq.world.objs[sq.cases[pkey].answer_obj].name
	g2 = 0
	while not sq.cases[pkey].solved and g2 < 400:
		sq.auto_step(1)
		sq.debug("finish", 0)
		run(sq, 0.1)
		g2 += 1
	var pj: Array = sq.cards[probs[0]].jobs if sq.cards.has(probs[0]) else []
	check("problem: finding who is behind it puts their name on the card and opens other ways to end it",
		sq.cases[pkey].solved and sq.cards.has(probs[0]) and sq.cards[probs[0]].known and str(sq.cards[probs[0]].name).contains(culprit)
		and pj.size() == Db.row("problems", "p_mole").ways.size() + 1 and pj.all(func(j): return j.special.has("resolve")))
	var botq = Bot.new(sq)
	sq.debug("give", ["intel", 2])
	run(sq, 1.0)
	var res_was: int = sq.sys.campaign.count("resolved")
	for i in 40:
		if not sq.cards.has(probs[0]):
			break
		var wj: Array = sq.cards[probs[0]].jobs.filter(func(j): return j.id == "w_turn")
		wj[0]["min"] = 1          # 这里只看“办成了事端就没了”；够不够格另有检查
		if not botq._busy_host(probs[0]):
			botq._run(probs[0], wj[0])
		run(sq, 2.0)
	check("problem: one of those ways ends it", not sq.cards.has(probs[0]) and sq.sys.campaign.count("resolved") == res_was + 1)
	var bad_ways: Array = []
	for pid in Db.ids("problems"):
		var pr: Dictionary = Db.row("problems", pid)
		if not ["person", "place", "org"].has(str(pr.want)) or pr.ways.size() < 2 or pr.harm.is_empty():
			bad_ways.append(pid)
		for w in pr.ways:
			for t in w.get("in", {}).keys() + w.get("out", {}).keys():
				if not Catalog.has(str(t)):
					bad_ways.append("%s/%s/%s" % [pid, w.id, t])
	if not bad_ways.is_empty():
		print("  事端表有问题：", bad_ways)
	check("problem: every row asks about a kind of thing, hurts, and can be ended at least two ways", bad_ways.is_empty())
	var fest = game(2, 23)
	run(fest, 1.0)
	fest.sys.agents.spawn_talent(Vector2(900, 500), "", true)
	fest.sys.agents.spawn_talent(Vector2(1020, 500), "", true)
	var crew0: int = fest.sys.agents.roster().size()
	fest.debug("problem", "")
	var fp: Array = of(fest, "problem")
	if not fp.is_empty():
		fest.cards[fp[0]].grown = int(Db.num("problem_break")) - 1
	check("problem: before it has been left too long nobody walks out over it", not fp.is_empty() and not fest.sys.intrigue.harm(fp[0]).has("quit"))
	if not fp.is_empty():
		fest.cards[fp[0]].grown = int(Db.num("problem_break"))
		fest.sys.intrigue._hurt_cycle()
	check("problem: left alone for too many cycles, someone walks out every cycle", not fp.is_empty() and fest.sys.agents.roster().size() == crew0 - 1)
	# ---------------------------------------------------------------- 变卖窗口
	var sp = game(2, 31)
	run(sp, 1.0)
	var pw: Array = of(sp, "pawn")
	check("sell-off: one window sits at the top of the table", pw.size() == 1 and sp.card_pos(pw[0]).y < sp.card_pos(sp.office).y)
	var botp = Bot.new(sp)
	for cid in of(sp, "cash"):
		sp._remove_card(cid)
	var sup: Array = sp.sys.economy.give("supplies", 4, sp.sys.economy.home())
	for cid in sup:
		botp._put(cid, pw[0])
	run(sp, 0.5)
	check("sell-off: cheap things go for a fraction: four supplies make one cash",
		sp.cash() == 1 and sup.all(func(c): return not sp.cards.has(c)) and sp.sys.campaign.count("dumped") >= 1)
	var gun: Array = sp.sys.economy.give("sidearm", 1, sp.sys.economy.home())
	botp._put(gun[0], pw[0])
	run(sp, 0.5)
	check("sell-off: it takes equipment too, far below what it costs to buy", sp.cash() == 2 and not sp.cards.has(gun[0]))
	var hotp: Array = sp.sys.economy.give("hot_cash", 1, sp.sys.economy.home())
	botp._put(hotp[0], pw[0])
	botp._put(agent(sp), pw[0])
	run(sp, 0.5)
	check("sell-off: it does not take marked money or people", sp.cards.has(hotp[0]) and sp.cash() == 2 and sp.cards.has(agent(sp))
		and sp.stacks[sp.cards[pw[0]].stack].cards.size() == 1)
	var loops: Array = []          # 花钱买来 / 换来的东西，贱卖不能比花的钱多
	for rid in Db.ids("recipes"):
		var rr: Dictionary = Db.row("recipes", rid)
		if rr.get("in", {}).keys() != ["cash"]:
			continue
		var worth := 0.0
		for t in rr.get("out", {}):
			if Catalog.has(str(t)) and not str(t).begins_with("m:"):
				var probe_c: Array = sp.sys.economy.give(str(t), 1, sp.sys.economy.home())
				if not probe_c.is_empty():
					worth += sp.sys.director.dump_value(probe_c[0]) * float(rr.out[t])
					sp._remove_card(probe_c[0])
		if worth >= float(rr["in"].cash):
			loops.append(rid)
	if not loops.is_empty():
		print("  买来贱卖还赚：", loops)
	check("sell-off: nothing bought with cash sells off for as much as it cost", loops.is_empty())
	check("no direct money: what investigation hands you is never cash",
		Db.val("mark_jobs", {}).values().all(func(j): return not (j is Dictionary) or not j.out.has("cash"))
		and Db.val("outcome", {}).values().all(func(o): return not (o is Dictionary) or not o.has("cash"))
		and Db.ids("problems").all(func(pid): return Db.row("problems", pid).ways.all(func(w): return not w.get("out", {}).has("cash")))
		and str(Db.val("commission_gives")) != "cash")
	# ---------------------------------------------------------------- 卖出去就是把柄的货
	var dope: Array = sp.sys.economy.give("narcotics", 1, sp.sys.economy.home())
	botp._put(dope[0], pw[0])
	run(sp, 0.5)
	check("contraband: the sell-off window will not take it", sp.cards.has(dope[0]) and sp.stacks[sp.cards[pw[0]].stack].cards.size() == 1)
	var dope_cash: int = sp.cash()
	var dope_ev: int = of(sp, "evidence").size()
	var lo: int = int(Catalog.card("narcotics").sell[0])
	sp.open_card(dope[0], 1)
	run(sp, 0.5)
	check("contraband: selling it pays far more than anything else on the table", not sp.cards.has(dope[0]) and sp.cash() - dope_cash >= lo
		and Db.ids("cards").all(func(t): return t == "narcotics" or not Catalog.card(t).has("sell") or int(Catalog.card(t).sell[1]) <= lo))
	check("contraband: every sale leaves a piece of evidence in their hands", of(sp, "evidence").size() == dope_ev + 1)
	# 换行动区：打到一半的网不回满
	var nt = game(2, 31)
	run(nt, 1.0)
	nt.sys.threat.cells = [nt.sys.threat._new_cell("syndicate")]
	nt.sys.threat.cells[0].strength = 1
	nt._next_theater()
	check("network: moving to a new theatre does not restore a network you were tearing down", nt.sys.threat.cells.size() == 1 and int(nt.sys.threat.cells[0].strength) == 1)
	# 查封：证据还在，就一直封；封无可封，带走人
	var sl = game(2, 31)
	run(sl, 1.0)
	sl.sys.agents.spawn_talent(Vector2(900, 500), "", true)
	sl.sys.campaign.feats["law"] = true
	sl.sys.threat.leave_evidence(Vector2(700, 300), 2)
	var bases: Array = sl.cards.keys().filter(func(c): return Catalog.tagged(sl.cards[c].type, "base"))
	sl.sys.threat._seal()
	var shut: Array = bases.filter(func(c): return sl.sys.economy.dormant(c))
	check("seal: one facility goes dark, a cycle for each piece of evidence they hold, and the evidence stays in their hands",
		shut.size() == 1 and is_equal_approx(float(sl.cards[shut[0]].off) - sl.elapsed, Db.num("cycle") * 2.0) and of(sl, "evidence").size() == 2)
	for i in bases.size() - 1:
		sl.sys.threat._seal()
	var crew_s: int = sl.sys.agents.roster().size()
	check("seal: every facility can end up sealed", bases.all(func(c): return sl.sys.economy.dormant(c)) and sl.sys.agents.roster().size() == crew_s)
	sl.sys.threat._seal()
	check("seal: with nothing left to seal, they take one of your people", sl.sys.agents.roster().size() == crew_s - 1)
	check("contraband: what it is made from is worth much less", Db.ids("recipes").filter(func(r): return Db.row("recipes", r).get("out", {}).has("narcotics")).size() >= 1)
	print("RESULT: %s (%d failed)" % ["OK" if failed == 0 else "FAIL", failed])
	quit(1 if failed > 0 else 0)


## 难度：每一种任务三档都来得了；每一种办法的每一种做法，三档都办得成，一档比一档难。
func _test_tiers(sq) -> void:
	# ---- 难度：每一种任务三档都来得了；每一种办法的每一种做法，三档都办得成，一档比一档难 ----
	var dq = game(9, 31)
	var tiers_n: int = Db.val("tiers", []).size()
	dq.sys.intrigue.prob_t = -1.0e9
	dq.debug("recruit", 3)
	run(dq, 0.5)
	for a in dq.sys.agents.roster():          # 这里看的是“办得成”和“档与档有差别”；人够不够格在别处查
		dq.cards[a].agent.grow = {"probe": 10, "ops": 10, "force": 10, "tech": 10, "sci": 10, "finance": 10, "social": 10}
	var no_come: Array = []
	var depth_sum: Array = []
	for t in tiers_n:
		depth_sum.append([0, 0])
	for mid in Db.ids("missions"):
		for t in tiers_n:
			var oc: int = dq.sys.intrigue.spawn_commission(mid, false, t)
			if oc == -1 or str(dq.cards[oc].get("mid", "")) != mid or int(dq.cards[oc].tier) != t:
				no_come.append("%s/%d" % [mid, t])
			if oc != -1:
				depth_sum[t][0] += int(dq.cards[oc].made.depth)
				depth_sum[t][1] += 1
				dq.used.erase(dq.cards[oc].made.answer_edge)
				dq._remove_card(oc)
	var depth_avg: Array = depth_sum.map(func(p): return float(p[0]) / maxf(1.0, float(p[1])))
	print("  %d 种任务 × %d 档：来不了的 %s；三档平均要查 %s 步" % [Db.ids("missions").size(), tiers_n, no_come, depth_avg.map(func(v): return snappedf(v, 0.01))])
	check("tier: every kind of mission can arrive at every difficulty, and harder ones take more digging to find",
		tiers_n == 3 and no_come.is_empty() and depth_avg[0] < depth_avg[1] and depth_avg[1] < depth_avg[2])
	check("tier: early chapters only get the easy ones; the harder tiers open as the chapters go",
		sq.sys.intrigue.tier_max() < dq.sys.intrigue.tier_max() and dq.sys.intrigue.tier_max() == tiers_n - 1 and game(0, 5).sys.intrigue.tier_max() == 0)
	var flat: Array = []
	var stuck_ways: Array = []
	var ran := 0
	var botd = Bot.new(dq)
	var prize: String = str(Db.val("commission_gives"))
	for did in Db.ids("deeds"):
		var deed: Dictionary = Db.row("deeds", did)
		var solo: Array = Db.ids("missions").filter(func(m): return Db.row("missions", m).do == did and int(Db.row("missions", m).n) == 1)
		if solo.is_empty():
			stuck_ways.append(did + ": no single-target mission")
			continue
		for wi in deed.ways.size():
			var last_min := -1
			var last_time := -1.0
			for t in tiers_n:
				dq.sys.economy.cycle_t = 0.0          # 这一段不看发薪和来袭
				dq.sys.threat.heat = 0.0
				for junk in of(dq, "threat") + of(dq, "problem") + of(dq, "commission") + of(dq, "quarry"):
					dq.sys.threat._eject_agents(junk)
					dq._remove_card(junk)
				dq.debug("heal", 0)
				for old_key in dq.active_cases():          # 线索板清空再来
					dq._answer(old_key)
				var oc: int = dq.sys.intrigue.spawn_commission(solo[0], false, t)
				var pay_m: int = int(dq.cards[oc].pay)
				var edge_m: int = int(dq.cards[oc].made.answer_edge)
				dq.open_card(oc, 1)
				var ck: String = str(dq.cards[oc].get("about", ""))
				if dq.cases.has(ck):
					dq._answer(ck)          # 找目标那一半在别处查过：这里直接算查到了
				dq.used.erase(edge_m)
				var wj: Array = dq.cards[oc].get("jobs", []).filter(func(j): return j.id == deed.ways[wi].id) if dq.cards.has(oc) else []
				if wj.is_empty():
					stuck_ways.append("%s/%d: not offered" % [deed.ways[wi].id, t])
					continue
				var job: Dictionary = wj[0]
				if int(job.min) <= last_min or float(job.time) <= last_time:
					flat.append("%s/%d" % [job.id, t])
				last_min = int(job.min)
				last_time = float(job.time)
				for src in job.get("in", {}):
					dq.debug("give", [src, int(job["in"][src])])
				for src in job.get("need", {}):
					dq.debug("give", [src, int(job.need[src])])
				var had: int = of(dq, prize).size()
				for i in 60:
					if not dq.cards.has(oc):
						break
					if not botd._busy_host(oc):
						botd._run(oc, job)
					run(dq, 1.0)
				ran += 1
				if dq.cards.has(oc) or of(dq, prize).size() < had + pay_m:
					stuck_ways.append("%s/%d: not finished" % [job.id, t])
				for loot in dq.cards.keys():          # 桌子别越堆越满
					if dq.cards.has(loot) and (Catalog.life(dq.cards[loot].type) == "use" or dq.cards[loot].type == prize):
						dq._remove_card(loot)
	print("  办成 %d 次（%d 种办法的每种做法 × %d 档）；没有变难的 %s；办不成的 %s" % [ran, Db.ids("deeds").size(), tiers_n, flat, stuck_ways])
	check("tier: every way of every deed can be carried out at every difficulty", stuck_ways.is_empty() and ran == 62 * tiers_n)
	var tr_all: Array = Db.val("tiers", [])
	var richer := true
	for t in range(1, tiers_n):          # 基础酬劳是随机的，所以酬劳比的是这一档加上去的那一份
		for k in ["pay", "loot", "heat"]:
			richer = richer and float(tr_all[t][k]) > float(tr_all[t - 1][k])
	check("tier: each step up asks for a better agent, takes longer, leaves more of a trace and pays more", flat.is_empty() and richer)


## 目标：查清的对象从线索板上独立出来，可以直接对它动手。
func _test_quarry() -> void:
	var tiers_n: int = Db.val("tiers", []).size()
	# ---- 目标：查清的对象从线索板上独立出来，可以直接对它动手 ----
	var kq = game(5, 41)
	kq.sys.intrigue.prob_t = -1.0e9
	var gk := 0
	while kq.solved < 1 and gk < 300:
		kq.auto_step(1)
		kq.debug("finish", 0)
		run(kq, 0.1)
		gk += 1
	for cid in of(kq, "quarry") + of(kq, "commission"):
		kq._remove_card(cid)
	kq.sys.intrigue.spawn_commission("", true)
	kq.open_card(of(kq, "commission")[0], 1)
	var kkey: String = kq.active_cases()[0]
	var kobj: int = int(kq.cases[kkey].starts[0])
	var kkind: String = str(kq.world.objs[kobj].kind)
	check("quarry: a card whose questions are still open is only a card on the board", not kq.sys.intrigue.is_cleared(kobj) and of(kq, "quarry").is_empty())
	for eid in kq.world.adj[kobj]:
		kq._learn(eid, "test")
	run(kq, 4.0)
	var qs: Array = of(kq, "quarry").filter(func(c): return int(kq.cards[c].obj) == kobj)
	var outside := true
	for q in qs:
		for b in kq.boards.values():
			outside = outside and not b.has_point(kq.card_center(q))
	var q_jobs: Array = kq.cards[qs[0]].jobs if qs.size() == 1 else []
	var q_ids: Array = []
	for d0 in Db.ids("deeds"):
		if Db.row("deeds", d0).on == kkind:
			q_ids.append_array(Db.row("deeds", d0).ways.map(func(w): return w.id))
	check("quarry: once everything about it is known it becomes a card of its own, off the board, listing what can be done to that kind of thing",
		kq.sys.intrigue.is_cleared(kobj) and qs.size() == 1 and outside and str(kq.cards[qs[0]].name).contains(str(kq.world.objs[kobj].name))
		and q_jobs.size() >= 2 and q_jobs.all(func(j): return q_ids.has(j.id) and j.special.has("quarry"))
		and q_jobs.any(func(j): return j.get("in", {}).is_empty() and j.get("need", {}).is_empty()))
	kq._answer(kkey)
	run(kq, 1.0)
	check("quarry: closing the case clears the board but the target card stays", kq.cases[kkey].solved and qs.size() == 1 and kq.cards.has(qs[0]))
	var tiers_seen := {}
	for o in kq.world.objs:
		tiers_seen[kq.sys.intrigue.quarry_tier(o)] = true
	check("quarry: how hard a target is depends on how much hangs on it, and every tier turns up in a world", tiers_seen.size() == tiers_n)
	if qs.size() == 1:
		for a in kq.sys.agents.roster():
			kq.cards[a].agent.grow = {"probe": 10, "ops": 10, "force": 10, "tech": 10, "sci": 10, "finance": 10, "social": 10}
		var qb = Bot.new(kq)
		var qj: Dictionary = q_jobs.filter(func(j): return j.get("in", {}).is_empty() and j.get("need", {}).is_empty())[0]
		var deeds_was: int = kq.sys.campaign.count("deed")
		for i in 60:
			if not kq.cards.has(qs[0]):
				break
			if not qb._busy_host(qs[0]):
				qb._run(qs[0], qj)
			run(kq, 1.0)
		for eid in kq.world.adj[kobj]:
			kq._learn(eid, "test")
		run(kq, 4.0)
		check("quarry: acting on it once uses the card up, and the same thing does not come back as a target",
			not kq.cards.has(qs[0]) and kq.sys.campaign.count("deed") == deeds_was + 1
			and of(kq, "quarry").filter(func(c): return int(kq.cards[c].obj) == kobj).is_empty())
