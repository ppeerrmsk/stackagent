extends SceneTree
## 逻辑测试：不开窗口，直接驱动 TableState。
## 运行：godot --headless --path . -s tests/test_loop.gd

const Defs = preload("res://data/defs.gd")
const Gen = preload("res://core/world_gen.gd")
const TableState = preload("res://core/table_state.gd")

var failed := 0


func check(name: String, cond: bool) -> void:
	print(("PASS  " if cond else "FAIL  ") + name)
	if not cond:
		failed += 1


func agents(st) -> Array:
	return st.cards.keys().filter(func(id): return st.cards[id].type == "agent")


func idle(st) -> int:
	for cid in agents(st):
		if not st.agent_busy(cid):
			return cid
	return -1


func put(st, cid: int, pos: Vector2) -> void:
	st.intent(1, "take", cid)
	st.intent(1, "move", pos)
	st.intent(1, "drop", null)


## 理想玩家走一步（规则层自带，只发意图）。返回做了什么："answer" / "show" / "probe" / ""。
func step(st) -> String:
	return st.auto_step()


func runs(st) -> Array:
	return st.links.values().filter(func(l): return l.state == "run")


func cash_piles(st) -> Array:
	return st.stacks.keys().filter(func(sid): return st.cards[st.stacks[sid].cards[0]].type == "cash")


func solve_one(st) -> int:
	var before: int = st.solved
	var n := 0
	while st.solved == before and n < 60:
		if step(st) == "":
			break
		n += 1
	return n


func _init() -> void:
	# ---- 世界生成 ----
	var bad: Array = []
	var sizes: Array = []
	var sigs := {}
	var made := 0
	var unsolvable := 0
	var staff_ok := true
	for seed_value in range(1, 201):
		var w := Gen.generate(seed_value)
		sizes.append(w.objs.size())
		for msg in Gen.check(w):
			bad.append("seed %d: %s" % [seed_value, msg])
		for id in w.objs:
			var o: Dictionary = w.objs[id]
			if o.kind == "person" and not (Defs.SIGNERS + Defs.KEY_POSITIONS + Defs.FREE_ROLES).has(o.sub):
				staff_ok = false
			if o.kind == "org" and o.get("staff", 0) < 20:
				staff_ok = false
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for tpl in Defs.TEMPLATES:
			var c := Gen.make_case(w, tpl, 1, 6, rng, {})
			if c.is_empty():
				continue
			made += 1
			sigs[tpl + ":" + c.sig] = true
			if Gen.solve(w, c.starts, c.given, c.answer_edge).d < 0:
				unsolvable += 1
	for line in bad.slice(0, 5):
		print("  " + line)
	sizes.sort()
	print("  200 个世界：对象数 %d..%d，生成案子 %d 个，路径形状 %d 种" % [sizes[0], sizes[-1], made, sigs.size()])
	check("world: no islands, no overloaded slots, kinds match, no duplicate names (200 seeds)", bad.is_empty())
	check("world: every person is someone with influence; ordinary staff are only a head count", staff_ok)
	check("world: every generated case can be solved from its own starting cards", unsolvable == 0 and made >= 900)
	check("world: cases take many different routes", sigs.size() >= 20)
	var w1 := Gen.generate(7)
	var w2 := Gen.generate(7)
	var w3 := Gen.generate(8)
	check("world: the same seed gives the same world, another seed a different one",
		str(w1.objs) == str(w2.objs) and str(w1.edges) == str(w2.edges) and str(w1.objs) != str(w3.objs))
	var concrete := false
	for key in Defs.CARDS:
		concrete = concrete or not ["agent", "office", "person", "place", "item", "org", "slot", "case", "cash"].has(key)
	check("rules: the card table only has kinds, no named cards", not concrete)

	# ---- 摆满了也不重叠 ----
	var full := TableState.new(5)
	var spots := {}
	for i in 90:
		var spot: Vector2 = full._free_spot(Vector2(1466, 1462))
		spots[spot] = true
		full.spawn("cash", spot)
	check("table: with everything nearby taken, a new card still gets a spot of its own", spots.size() == 90)

	# ---- 叠放：叠满为止，剩下的留在旁边 ----
	var heap := TableState.new(5)
	heap._pay(8, Vector2(300, 1600))
	heap._pay(7, Vector2(300, 1600))
	var hp: Array = cash_piles(heap)
	check("pay: two payments are two piles; the table is not tidied for you", hp.size() == 2
		and heap.stacks[hp[0]].cards.size() == 8 and heap.stacks[hp[1]].cards.size() == 7)
	put(heap, heap.stacks[hp[1]].cards[0], Vector2(heap.stacks[hp[0]].x, heap.stacks[hp[0]].y) + Vector2(4, 4))
	hp = cash_piles(heap)
	var sizes2: Array = hp.map(func(id): return heap.stacks[id].cards.size())
	check("stack: a pile fills up to the limit and the rest stays beside it", sizes2.has(Defs.STACK_MAX) and sizes2.has(15 - Defs.STACK_MAX)
		and hp.size() == 2 and heap.cash() == 15 and heap.held_by(1) == -1)
	var lost := heap.cards.keys().filter(func(id): return not heap.stacks.has(heap.cards[id].stack) or not heap.stacks[heap.cards[id].stack].cards.has(id))
	check("stack: every card still knows its pile after a split", lost.is_empty())

	# ---- 开局 ----
	var st := TableState.new(11)
	check("start: the table has the office, one case file and that case's starting cards",
		st.cards[st.office].type == "office" and st.active_cases().size() == 1 and agents(st).is_empty()
		and st.cases["c1"].cards.size() == st.cases["c1"].starts.size())
	check("start: the first lesson is one step deep", st.cases["c1"].depth == 1 and st.cases["c1"].tpl == "handler")
	var c1: Dictionary = st.cases["c1"]
	var subject: int = c1.cards[c1.starts[0]]
	check("board: a case's cards lie on its own board", st.boards[c1.board].has_point(st.card_center(subject)))

	# ---- 容器：事务所 ----
	st.intent(1, "open", st.office)
	check("container: opening the office puts its agent on the table", agents(st).size() == 1 and st.cards[st.office].inside_n == 0)
	st.intent(1, "open", st.office)
	check("container: an empty office gives nothing more", agents(st).size() == 1)
	var a1: int = agents(st)[0]

	# ---- 缺东西就不允许行动 ----
	var log_n: int = st.log.size()
	st.intent(1, "link", [a1, st.office, ""])
	st.intent(1, "link", [a1, c1.card, ""])
	st.intent(1, "link", [a1, a1, ""])
	st.intent(1, "link", [subject, a1, ""])
	st.intent(1, "link", [a1, subject, "no_such_slot"])
	st.intent(1, "link", [a1, 99999, ""])
	check("gate: lines to things that cannot be investigated do nothing and say nothing",
		st.links.is_empty() and st.log.size() == log_n)
	var wrong_at: Vector2 = st.card_pos(subject)
	put(st, subject, st.card_pos(c1.card) + Vector2(4, 4))
	check("gate: before the answer is found no card can be stacked on the case file",
		st.solved == 0 and st.cards[subject].stack != st.cards[c1.card].stack and st.log.size() == log_n)
	put(st, subject, wrong_at)

	# ---- 调查 ----
	st.intent(1, "link", [a1, subject, ""])
	var run: Array = st.links.values().filter(func(l): return l.state == "run")
	check("probe: a line from an agent to a card starts investigating its first open question",
		run.size() == 1 and run[0].a == a1 and run[0].b == subject and st.agent_busy(a1))
	st.intent(1, "link", [a1, subject, ""])
	check("probe: a busy agent cannot start a second one", st.links.values().filter(func(l): return l.state == "run").size() == 1)
	for i in 50:
		st.tick(0.1)
	check("probe: nothing is known before the time is up", st.known.size() == c1.given.size() and st.agent_busy(a1))
	st.intent(1, "unlink", st.links.keys()[0])
	check("probe: cutting the line calls it off", not st.agent_busy(a1) and st.links.is_empty())
	st.intent(1, "link", [a1, subject, ""])
	for i in 70:
		st.tick(0.1)
	var n_known: int = st.known.size()
	check("probe: after 6 seconds the question is answered, new cards land on the board, yarn joins them",
		not st.agent_busy(a1) and n_known > c1.given.size() and c1.cards.size() > c1.starts.size()
		and st.links.values().any(func(l): return l.state == "yes"))
	var fact_id: int = st.links.keys()[0]
	st.intent(1, "unlink", fact_id)
	check("yarn: a relation that has been found cannot be cut", st.links.has(fact_id))
	var new_card := -1
	for obj in c1.cards:
		if c1.cards[obj] != subject:
			new_card = c1.cards[obj]
	check("card: a found object is a real card with a generated name", st.cards[new_card].name == st.world.objs[st.cards[new_card].obj].name
		and st.boards[c1.board].has_point(st.card_center(new_card)))

	# ---- 卡牌底层 ----
	var at: Vector2 = st.card_pos(new_card)
	put(st, a1, at + Vector2(5, 5))
	check("stack: a card dropped on another joins its pile", st.cards[a1].stack == st.cards[new_card].stack)
	put(st, new_card, at + Vector2(0, 170))
	check("stack: taking the bottom card carries the pile", st.cards[a1].stack == st.cards[new_card].stack
		and st.card_pos(new_card) == at + Vector2(0, 170))
	put(st, a1, Vector2(1040, 700))
	check("stack: taking the top card splits it off", st.cards[a1].stack != st.cards[new_card].stack)
	var s_office: int = st.cards[st.office].stack
	var s_agent: int = st.cards[a1].stack
	var p_office: Vector2 = st.card_pos(st.office)
	st.intent(1, "take", st.office)
	st.intent(1, "gdrop", [[s_agent], Vector2(0, 30)])
	check("group: a group drop shifts the other piles by the same amount", st.card_pos(a1) == Vector2(1040, 730)
		and st.card_pos(st.office) == p_office and st.held_by(1) == -1 and st.stacks.has(s_office))

	# ---- 收起线索板 ----
	var shown := func() -> int:
		var n := 0
		for s in st.snapshot().stacks:
			for c in s.c:
				if not ["agent", "office", "case"].has(c[1]):
					n += 1
		return n
	var before: int = shown.call()
	st.intent(1, "open", c1.card)
	check("fold: the view is told which cards went into the case file", st.fx[-1][1] == "in" and st.fx[-1][4] != "" and st.fx[-1][2] == st.card_pos(c1.card))
	check("fold: clicking the case file hides its board, cards and yarn", shown.call() == 0 and st.snapshot().boards.is_empty()
		and st.snapshot().links.is_empty())
	st.intent(1, "link", [a1, subject, ""])
	check("fold: a folded board cannot be investigated", not st.agent_busy(a1))
	st.intent(1, "open", c1.card)
	check("fold: and that they came back out of it", st.fx[-1][1] == "out" and st.fx[-1][4] != "")
	check("fold: clicking again brings everything back", shown.call() == before and st.snapshot().boards.size() == 1)

	# ---- 结案 ----
	var guard := 0
	while not st.lit("c1") and guard < 20:
		guard += 1
		step(st)
	check("case: the first lesson's answer is found", st.lit("c1"))
	var ans: int = c1.cards[c1.answer_obj]
	var snap := st.snapshot()
	var marks := 0
	for s in snap.stacks:
		for c in s.c:
			marks += c[8]
	check("case: the case file and every card that answers it are marked", marks == 1 + st.answers("c1").size() and snap.cases[0][1])
	var wrong := -1
	for obj in c1.cards:
		if obj != c1.answer_obj:
			wrong = c1.cards[obj]
	put(st, wrong, st.card_pos(c1.card) + Vector2(4, 4))
	check("case: a wrong card cannot be stacked on the case file", st.solved == 0 and st.cards[wrong].stack != st.cards[c1.card].stack)
	put(st, a1, st.card_pos(c1.card) + Vector2(4, 4))
	check("case: neither can an agent", st.solved == 0 and st.cards[a1].stack != st.cards[c1.card].stack)
	put(st, ans, st.card_pos(c1.card) + Vector2(4, 4))
	check("case: stacking the answer card on the case file closes it; file, board and cards are put away",
		st.solved == 1 and not st.cards.has(ans) and not st.cards.has(c1.card) and not st.boards.has(c1.board)
		and st.cards.has(a1) and st.cards.has(st.office))
	check("case: the next case arrives", st.active_cases().size() == 1 and st.cases[st.active_cases()[0]].tpl == "who")
	var piles: Array = cash_piles(st)
	check("reward: closing a case pays cash cards, lying in one pile", st.cash() == Defs.CASE_PAY and piles.size() == 1
		and st.stacks[piles[0]].cards.size() == Defs.CASE_PAY and st.snapshot().cash == Defs.CASE_PAY)

	# ---- 四课 ----
	var steps: Array = []
	steps.append(solve_one(st))
	check("lesson 2: a chain of several steps", st.solved == 2 and steps[-1] >= 2)
	check("lesson 3: asks where someone goes", st.cases[st.active_cases()[0]].tpl == "where")
	steps.append(solve_one(st))
	check("lesson 4: follows money", st.solved == 3 and st.cases[st.active_cases()[0]].tpl == "money")
	steps.append(solve_one(st))
	check("free: after four cases two run at once and a new agent waits in the office",
		st.solved == 4 and st.active_cases().size() == 2 and st.cards[st.office].inside_n == 1 and st.snapshot().stage == 4)
	st.intent(1, "open", st.office)
	check("free: opening the office brings the new agent out", agents(st).size() == 2)
	var b0: Rect2 = st.boards[st.cases[st.active_cases()[0]].board]
	var b1: Rect2 = st.boards[st.cases[st.active_cases()[1]].board]
	check("free: the two boards do not overlap", not b0.intersects(b1))

	# ---- 组织是容器 ----
	var org := -1
	guard = 0
	while guard < 400 and org == -1:
		guard += 1
		for cid in st.cards:
			if st.cards[cid].type != "org":
				continue
			var free := 0
			for eid in Gen.slot_edges(st.world, st.cards[cid].obj, "pos"):
				if st.slot_state(st.cards[cid].case, st.cards[cid].obj, "pos:%d" % eid) == "q":
					free += 1
			if free >= 2 and st._slot_cards(cid).is_empty() and st.cases.has(st.cards[cid].case):
				org = cid
		if org == -1 and step(st) == "":
			break
	check("org: an organization with unknown positions turns up", org != -1)
	if org != -1:
		var a := idle(st)
		st.intent(1, "link", [a, org, ""])
		check("org: an organization cannot be investigated directly", not st.agent_busy(a))
		st.intent(1, "open", org)
		var slots: Array = st._slot_cards(org)
		check("org: opening it deals its unknown positions out as face-down cards", slots.size() >= 2
			and slots.all(func(id): return st.cards[id].type == "slot" and st.cards[id].name != ""))
		st.intent(1, "open", org)
		check("org: opening it again takes them back", st._slot_cards(org).is_empty())
		st.intent(1, "open", org)
		slots = st._slot_cards(org)
		var sc: int = slots[0]
		st.intent(1, "link", [a, sc, ""])
		check("org: a line to a face-down position investigates it", st.agent_busy(a))
		st.intent(1, "debug", ["finish", 0])
		check("org: the position turns over into a real card joined to the organization",
			st.cards.has(sc) and st.cards[sc].type != "slot" and st.cards[sc].obj != st.cards[org].obj
			and st.links.values().any(func(l): return l.state == "yes" and (l.a == sc or l.b == sc) and (l.a == org or l.b == org)))
		check("org: the others stay face down", st._slot_cards(org).size() == slots.size() - 1)

	# ---- 掩盖 ----
	var dark := false
	var reachable := true
	var st2 := TableState.new(5)
	guard = 0
	while guard < 2000 and not (st2.exhausted and st2.active_cases().is_empty()):
		guard += 1
		for key in st2.active_cases():
			for obj in st2.cases[key].cards:
				for slot in Defs.SLOTS[st2.world.objs[obj].kind]:
					if st2.slot_state(key, obj, slot) == "dark":
						dark = true
						st2.intent(1, "open", st2.office)
						var a := idle(st2)
						st2.intent(1, "link", [a, st2.cases[key].cards[obj], slot])
						reachable = reachable and not st2.agent_busy(a)
		if step(st2) == "":
			break
	check("hidden: hidden questions show up and cannot be investigated from that side", dark and reachable)
	check("end: a world is played until no case is left, never getting stuck", st2.exhausted and st2.active_cases().is_empty()
		and st2.snapshot().done and st2.solved >= 8)
	print("  这个世界一共出了 %d 个案子，查明了 %d / %d 条线" % [st2.solved, st2.known.size(), st2.world.edges.size()])
	var leftovers := 0
	for cid in st2.cards:
		if not ["agent", "office", "cash"].has(st2.cards[cid].type):
			leftovers += 1
	check("end: nothing but the office, the agents and the cash is left on the table", leftovers == 0 and st2.boards.is_empty() and st2.links.is_empty())

	# ---- 以前查到过的事：点一下摆出来，不用再查 ----
	var st3 := TableState.new(3)
	var have: Array = []
	guard = 0
	while guard < 400 and have.is_empty():
		guard += 1
		for key in st3.active_cases():
			for obj in st3.cases[key].cards:
				for slot in Defs.SLOTS[st3.world.objs[obj].kind]:
					if st3.slot_state(key, obj, slot) == "have":
						have = [key, obj, slot]
		if have.is_empty() and step(st3) == "":
			break
	check("known: something found in an earlier case shows as already known on a later board", not have.is_empty())
	if not have.is_empty():
		var hc: Dictionary = st3.cases[have[0]]
		var n_cards: int = hc.cards.size()
		var k3: int = st3.known.size()
		var t0: float = st3.elapsed
		st3.intent(1, "link", [idle(st3), hc.cards[have[1]], have[2]])
		check("known: it needs no agent (a line to it does nothing)", runs(st3).is_empty())
		st3.intent(1, "show", [hc.cards[have[1]], have[2]])
		check("known: one click lays it out at once, with its yarn, without investigating again",
			hc.cards.size() > n_cards and st3.known.size() == k3 and st3.elapsed == t0 and runs(st3).is_empty()
			and st3.slot_state(have[0], have[1], have[2]) != "have")

	# ---- 别人保管的记录：锁、蹲守、收买 ----
	var lock: Array = []
	guard = 0
	while guard < 600 and lock.is_empty():
		guard += 1
		for key in st3.active_cases():
			for obj in st3.cases[key].cards:
				if st3.world.objs[obj].kind != "item":
					continue
				for slot in ["from", "to"]:
					if st3.slot_state(key, obj, slot) == "lock":
						lock = [key, obj, slot]
		if lock.is_empty() and step(st3) == "":
			break
	check("lock: an account's money trail is locked while nobody inside its keeper is yours", not lock.is_empty())
	if not lock.is_empty():
		var lc: Dictionary = st3.cases[lock[0]]
		var item: int = lc.cards[lock[1]]
		var kp: int = st3.keeper(lock[1])
		var ag := idle(st3)
		st3.intent(1, "link", [ag, item, lock[2]])
		check("lock: an agent can still stake it out, five times slower", runs(st3).size() == 1
			and runs(st3)[0].total == Defs.STAKE_TIME and Defs.STAKE_TIME >= Defs.PROBE_TIME * 5)
		st3.intent(1, "unlink", st3.links.keys().filter(func(id): return st3.links[id].state == "run")[0])
		var row: Array = st3._rows(item).filter(func(r): return r[0] == lock[2])[0]
		check("lock: the chip says why it is locked", row[2] == "lock" and row[4] != "")
		# 找到保管方，翻出里面的一个人
		match st3.slot_state(lock[0], lock[1], "owner"):
			"q":
				st3.intent(1, "link", [ag, item, "owner"])
				st3.intent(1, "debug", ["finish", 0])
			"have":
				st3.intent(1, "show", [item, "owner"])
		check("lock: the account's own questions lead to its keeper", lc.cards.has(kp))
		var seat: Array = st3.seats(kp)[0]
		var insider: int = seat[1]
		if not lc.cards.has(insider):
			var bank: int = lc.cards[kp]
			for id in st3._slot_cards(bank):
				st3._remove_card(id)
			st3.intent(1, "open", bank)
			for id in st3._slot_cards(bank):
				if st3.cards[id].slot == "pos:%d" % seat[0]:
					st3.intent(1, "link", [ag, id, ""])
					st3.intent(1, "debug", ["finish", 0])
		check("lock: opening the keeper and turning a seat over finds someone inside", lc.cards.has(insider))
		var who: int = lc.cards[insider]
		var cost: int = st3.price(insider)
		check("bribe: the price is on the card and grows with what they can sign for", cost >= Defs.BRIBE_BASE and cost <= Defs.BRIBE_MAX
			and st3._note(who) == "收买 %d" % cost)
		for sid in cash_piles(st3):           # 测试里把现金清零再发，数目好算
			for cid in st3.stacks[sid].cards.duplicate():
				st3._remove_card(cid)
		st3._pay(cost + 2, Vector2.ZERO)
		var pile: Array = st3.stacks[cash_piles(st3)[0]].cards.duplicate()
		var where: Vector2 = st3.card_pos(who) + Vector2(4, 4)
		log_n = st3.log.size()
		if cost > 1:
			put(st3, pile[pile.size() - (cost - 1)], where)
			check("bribe: too little cash just sits on the card; nothing happens and nothing is said",
				not st3.allies.has(insider) and st3.cash() == cost + 2 and st3.cards[pile[-1]].stack == st3.cards[who].stack
				and st3.log.size() == log_n)
		var known_before: int = st3.known.size()
		put(st3, pile[0], where)
		check("bribe: enough cash on a person makes them yours and the price is taken", st3.allies.has(insider) and st3.cash() == 2)
		var told := true
		for slot in Defs.SLOTS.person:
			told = told and st3.slot_state(lock[0], insider, slot) != "dark"
		var own_known := true
		for own in st3.world.adj[insider]:
			own_known = own_known and st3.known.has(own)
		check("ally: they tell you everything about themselves", told and own_known and st3.known.size() >= known_before)
		check("ally: with someone inside the keeper, the trail is no longer locked", st3.access(kp)
			and st3.slot_state(lock[0], lock[1], lock[2]) == "q")
		st3.intent(1, "link", [ag, item, lock[2]])
		check("ally: it is now an ordinary investigation", runs(st3).size() == 1 and runs(st3)[0].total == Defs.PROBE_TIME)
		st3.intent(1, "debug", ["finish", 0])
		var marked := false
		for s in st3.snapshot().stacks:
			for c in s.c:
				marked = marked or (c[0] == who and c[8] == 2 and c[5] == "你的人")
		check("ally: the card is marked as yours", marked)
		var paid0: int = st3.paid
		for seat2 in st3.seats(kp):
			if not st3.allies.has(seat2[1]):
				st3._turn(seat2[1])
		check("own: when every seat is yours the organization answers to you, and mapping it pays a bounty",
			st3.owned.has(kp) and st3.mapped.has(kp) and st3.paid >= paid0 + Defs.MAP_PAY)
		var before_n: int = st3.solved
		var want_pay := "报酬 %d。" % (Defs.CASE_PAY + Defs.OWN_PAY * st3.owned.size())
		var saw_pay := false
		guard = 0
		while st3.solved == before_n and guard < 80:
			guard += 1
			if step(st3) == "":
				break
			saw_pay = saw_pay or st3.log.has(want_pay)
		check("own: each organization that answers to you adds a share to every case's pay", st3.solved == before_n + 1 and saw_pay)
		check("ally: people and organizations stay yours after the case is closed", st3.allies.has(insider) and st3.owned.has(kp))

	# ---- 双人 ----
	var st4 := TableState.new(11)
	st4.intent(1, "open", st4.office)
	st4.intent(2, "cursor", Vector2(10, 10))
	check("2p: a second player brings a second agent into the office", st4.cards[st4.office].inside_n == 1 and st4.snapshot().players == 2)
	st4.intent(2, "open", st4.office)
	st4.intent(3, "cursor", Vector2(10, 10))
	check("2p: only one partner counts", agents(st4).size() == 2 and st4.cards[st4.office].inside_n == 0)
	var d1: Dictionary = st4.cases["c1"]
	var sub: int = d1.cards[d1.starts[0]]
	var ag1: int = agents(st4)[0]
	var ag2: int = agents(st4)[1]
	st4.intent(1, "link", [ag1, sub, ""])
	st4.intent(2, "link", [ag1, sub, ""])
	check("2p: both sending the same agent starts one investigation", runs(st4).size() == 1)
	st4.intent(2, "link", [ag2, sub, runs(st4)[0].slot])
	check("2p: a question someone is already on cannot be doubled up", runs(st4).size() == 1 and not st4.agent_busy(ag2))
	st4.intent(1, "take", ag2)
	st4.intent(2, "take", ag2)
	check("2p: the later grab takes the card", st4.held_by(2) == st4.cards[ag2].stack and st4.held_by(1) == -1)
	st4.intent(2, "drop", null)
	st4.intent(1, "open", d1.card)
	st4.intent(2, "open", d1.card)
	check("2p: two clicks at the same moment do not fold a board and unfold it again", not d1.open)
	OS.delay_msec(Defs.OPEN_GUARD_MS + 60)
	st4.intent(2, "open", d1.card)
	check("2p: a moment later the partner can open it", d1.open)
	st4.intent(1, "restart", null)
	check("2p: a restart keeps both agents", st4.cards[st4.office].inside_n == 2)

	# ---- 重新开始 ----
	st.intent(1, "restart", null)
	check("restart: a new world, back to the first lesson", st.solved == 0 and st.active_cases().size() == 1 and agents(st).is_empty())

	print("RESULT: %s (%d failed)" % ["OK" if failed == 0 else "FAIL", failed])
	quit(1 if failed > 0 else 0)
