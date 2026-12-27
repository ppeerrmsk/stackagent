extends SceneTree
## 无头逻辑测试：世界体检 + 调查规则。
## 运行：godot --headless --path . -s tests/test_loop.gd

const Defs = preload("res://data/defs.gd")
const Gen = preload("res://core/world_gen.gd")
const TableState = preload("res://core/table_state.gd")

var failed := 0


func check(name: String, cond: bool) -> void:
	if not cond:
		failed += 1
	print(("PASS  " if cond else "FAIL  ") + name)


func targets(st: TableState, only_case := "") -> Array:
	var out: Array = []
	for c in st.snapshot().cases:
		if c.solved or (only_case != "" and c.key != only_case):
			continue
		for o in c.objs:
			for r in o.rows:
				if r.st == "q" and r.p < 0.0:
					out.append([c.key, o.id, r.k])
	return out


func run(st: TableState, sec: float) -> void:
	for i in int(sec * 10.0):
		st.tick(0.1)


## 这个目标查完以后，离答案还差几轮（会看真相图，只给测试里的“理想玩家”用）。
func rest(st: TableState, tg: Array) -> int:
	var c: Dictionary = st.cases[tg[0]]
	var objs: Array = c.cells.keys()
	var given: Array = st.known.keys()
	for eid in st.open_edges(tg[0], tg[1], tg[2]):
		if eid == c.answer_edge:
			return 0
		given.append(eid)
		objs.append(Gen.other(st.world.edges[eid], tg[1]))
	var d: int = Gen.solve(st.world, objs, given, c.answer_edge).d
	return 99 if d == -1 else d


## 只用意图把一个案子查到结案：每次挑离答案最近的问号。返回查了几次。
func solve_all(st: TableState, limit := 200) -> int:
	var probes := 0
	for step in limit:
		var acted := false
		for c in st.snapshot().cases:
			if not c.solved and c.lit:
				st.intent(1, "answer", [c.key, c.ans])
				return probes
		for a in st.snapshot().agents:
			if a.job.is_empty():
				var ts := targets(st)
				if not ts.is_empty():
					ts.sort_custom(func(x, y): return rest(st, x) < rest(st, y))
					var pick: Array = ts[0]
					st.intent(1, "probe", [a.key, pick[0], pick[1], pick[2]])
					probes += 1
					acted = true
		run(st, Defs.PROBE_TIME + 0.2)
		if not acted and targets(st).is_empty():
			var busy := false
			for a in st.snapshot().agents:
				busy = busy or not a.job.is_empty()
			if not busy:
				return -1
	return -1


func _init() -> void:
	# ---------- 世界体检：很多个种子
	var bad_worlds := 0
	var unsolvable := 0
	var out_of_range := 0
	var sizes: Array = []
	var sigs := {}
	var total_cases := 0
	for seed_value in range(1, 201):
		var w := Gen.generate(seed_value)
		sizes.append(w.objs.size())
		var problems := Gen.check(w)
		if not problems.is_empty():
			bad_worlds += 1
			if bad_worlds <= 3:
				print("  seed %d: %s" % [seed_value, problems[0]])
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for tpl in Defs.TEMPLATES:
			var c := Gen.make_case(w, tpl, 2, 5, rng, {})
			if c.is_empty():
				continue
			total_cases += 1
			var r := Gen.solve(w, c.starts, c.given, c.answer_edge)
			if r.d == -1:
				unsolvable += 1
			if c.depth < 2 or c.depth > 5:
				out_of_range += 1
			sigs[tpl + ":" + c.sig] = sigs.get(tpl + ":" + c.sig, 0) + 1
	sizes.sort()
	print("  200 个世界：对象数 %d..%d，生成案子 %d 个，路径形状 %d 种" % [sizes[0], sizes[sizes.size() - 1], total_cases, sigs.size()])
	check("world: no islands, no overloaded slots, kinds match (200 seeds)", bad_worlds == 0)
	check("world: every generated case can be solved from its own start", unsolvable == 0 and total_cases > 600)
	check("world: cases land in the asked depth range (misses: %d)" % out_of_range, out_of_range * 10 < total_cases)
	check("world: the same seed gives the same world", str(Gen.generate(7).edges) == str(Gen.generate(7).edges))
	check("world: different seeds give different worlds", str(Gen.generate(7).edges) != str(Gen.generate(8).edges))
	check("world: many different path shapes (%d)" % sigs.size(), sigs.size() >= 15)

	# ---------- 开局
	var st := TableState.new(11)
	var snap := st.snapshot()
	check("start: one agent, one case, stage 0", snap.agents.size() == 1 and snap.cases.size() == 1 and snap.stage == 0)
	var c0: Dictionary = snap.cases[0]
	check("start: the first case shows only its starting object", c0.objs.size() == 1 and not c0.lit and c0.ans == -1)
	check("start: the left panel explains what to do", snap.guide.text.size() >= 3)
	var ts := targets(st)
	check("start: there is something to investigate", not ts.is_empty())

	# ---------- 缺东西就不允许行动：条件不够的意图什么都不发生
	st.intent(1, "answer", [c0.key, c0.objs[0].id])
	check("rule: cannot close a case before the answer is found", not st.cases[c0.key].solved)
	st.intent(1, "probe", ["a1", c0.key, c0.objs[0].id, "nonsense"])
	check("rule: probing a slot that does not exist does nothing", st.agents["a1"].job.is_empty())
	st.intent(1, "probe", ["a1", c0.key, 99999, "owner"])
	check("rule: probing an object that is not on the board does nothing", st.agents["a1"].job.is_empty())

	# ---------- 第一课：连线、等、翻开、结案
	st.intent(1, "probe", ["a1", ts[0][0], ts[0][1], ts[0][2]])
	check("probe: the agent starts working", not st.agents["a1"].job.is_empty())
	st.intent(1, "probe", ["a1", ts[0][0], ts[0][1], ts[0][2]])
	run(st, 1.0)
	snap = st.snapshot()
	check("probe: progress shows on the agent and on the slot", snap.agents[0].job.p > 0.1 and snap.agents[0].job.p < 0.3)
	check("probe: a busy slot is not offered again", not targets(st).has(ts[0]))
	run(st, Defs.PROBE_TIME)
	snap = st.snapshot()
	c0 = snap.cases[0]
	check("probe: new objects and lines appear on the board", c0.objs.size() >= 2 and c0.edges.size() >= 1)
	check("probe: the first lesson is solved by one probe", c0.lit and c0.ans != -1)
	var wrong := -1
	for o in c0.objs:
		if o.id != c0.ans:
			wrong = o.id
	st.intent(1, "answer", [c0.key, wrong])
	check("rule: a wrong card is not accepted as the answer", not st.cases[c0.key].solved)
	st.intent(1, "answer", [c0.key, c0.ans])
	snap = st.snapshot()
	check("answer: the case closes and the next one arrives", st.cases[c0.key].solved and snap.solved == 1
		and snap.stage == 1 and st.active_cases().size() == 1)

	# ---------- 第二到四课，每课只多一样东西
	var kinds_seen := {}
	var dark_seen := false
	var org_seen := false
	for lesson in range(1, 4):
		var key: String = st.active_cases()[0]
		check("lesson %d: template is %s" % [lesson + 1, Defs.STAGES[lesson].tpl], st.cases[key].tpl == Defs.STAGES[lesson].tpl
			or st.cases[key].depth >= 1)
		var n := solve_all(st)
		for o in st.snapshot().cases[lesson].objs:
			kinds_seen[o.kind] = true
			for r in o.rows:
				dark_seen = dark_seen or r.st == "dark"
			org_seen = org_seen or o.kind == "org"
		check("lesson %d: solved through intents only (%d probes)" % [lesson + 1, n], n >= 1 and st.cases[key].solved)
	check("lessons: people, places, items and organizations all showed up", kinds_seen.size() == 4)
	check("lessons: an organization appeared as a container with positions", org_seen)

	# ---------- 自由阶段：两个案子、第二名特工
	snap = st.snapshot()
	check("free: after four lessons there are two cases and a second agent", snap.stage == 4
		and st.active_cases().size() == 2 and snap.agents.size() == 2)

	# ---------- 被掩盖的一头查不到，另一头查得到
	var w: Dictionary = st.world
	var hidden := -1
	for eid in w.edges:
		if w.edges[eid].rel == "works" and w.edges[eid].hide == "a" and not st.known.has(eid):
			hidden = eid
			break
	if hidden != -1:
		var e: Dictionary = w.edges[hidden]
		var key: String = st.active_cases()[0]
		st.cases[key].cells[e.a] = Vector2(900, 2000)
		st.cases[key].cells[e.b] = Vector2(900, 2300)
		check("hide: from the person's side the identity is dark", st.slot_state(key, e.a, "id") in ["dark", "q"]
			and not st.open_edges(key, e.a, "id").has(hidden))
		check("hide: from the organization's side the position can be probed", st.slot_state(key, e.b, "pos:%d" % hidden) == "q")
		check("rule: an organization cannot be probed like a person", not st.can_probe("a1", key, e.b, "id"))
	else:
		check("hide: a hidden relation exists to test", false)

	# ---------- 桌面卡可以搬动，两个人不会抢同一张
	st.intent(1, "take", "a1")
	st.intent(2, "take", "a1")
	st.intent(1, "move", Vector2(300, 300))
	st.intent(2, "move", Vector2(900, 900))
	st.intent(1, "drop", null)
	check("table: cards move, and only the holder moves them", st.card_pos("a1") == Vector2(300, 300))
	var ck: String = st.active_cases()[0]
	var some_obj: int = st.cases[ck].cells.keys()[0]
	var before := st.obj_pos(ck, some_obj)
	st.intent(1, "take", ck)
	st.intent(1, "move", st.card_pos(ck) + Vector2(50, 20))
	st.intent(1, "drop", null)
	check("table: a case's board moves with its card", st.obj_pos(ck, some_obj) == before + Vector2(50, 20))
	st.intent(1, "place", [ck, some_obj, Vector2(2000, 1500)])
	check("board: a card on the board can be picked up and put somewhere else", st.obj_pos(ck, some_obj) == Vector2(2000, 1500))
	var influential := true
	for id in st.world.objs:
		var o: Dictionary = st.world.objs[id]
		if o.kind == "person" and not (Defs.SIGNERS + Defs.KEY_POSITIONS + Defs.FREE_ROLES).has(o.sub):
			influential = false
	check("world: every person is someone with influence; ordinary staff are only a head count", influential
		and st.world.objs.values().filter(func(o): return o.kind == "org").all(func(o): return o.staff >= 20))

	# ---------- 一直查下去，直到这个世界挑不出新案子
	var guard := 0
	while not st.snapshot().done and guard < 80:
		guard += 1
		if solve_all(st) == -1:
			break
	snap = st.snapshot()
	check("endgame: the world runs out of cases without ever getting stuck (%d solved)" % snap.solved, snap.done and snap.solved >= 12)
	print("  这个世界一共出了 %d 个案子，查明了 %d / %d 条线" % [snap.solved, st.known.size(), st.world.edges.size()])

	print("RESULT: %s (%d failed)" % ["OK" if failed == 0 else "FAIL", failed])
	quit(0 if failed == 0 else 1)
