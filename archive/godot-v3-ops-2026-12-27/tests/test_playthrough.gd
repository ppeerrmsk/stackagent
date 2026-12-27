extends SceneTree
## 机器人通关：只看快照、只发意图，在 20 个不同的世界里各查 8 个案子。
## 机器人不看真相图，见到能查的就随便查（最笨的玩家）。用来确认不会卡死，并量三样东西：
## 重复程度、玩家要花多少精力（每个案子几次操作、多少时间、多少时间在干等）、几种打法差多少。
## 运行：godot --headless --path . -s tests/test_playthrough.gd

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")

const WORLDS := 20
const GOAL := 8
const KEEPER_LABEL := "替人保管"
## 打法：只蹲守 = 从不收买；买保管方 = 只收买保管方里的人；见人就买 = 买得起谁就买谁
const POLICIES := ["只蹲守", "买保管方", "见人就买"]


func new_stats() -> Dictionary:
	return {"sigs": {}, "free": 0, "solved": 0, "time": 0.0, "boards": [], "ok": 0,
		"drag": 0, "click": 0, "stack": 0, "stake": 0, "bribe": 0, "show": 0, "idle_ticks": 0, "ticks": 0,
		"case_time": [], "case_acts": [], "by_tpl": {}, "with_lock": 0, "with_bribe": 0, "with_show": 0, "allies": 0, "owned": 0, "cash_left": 0}


func play(seed_value: int, policy: String, players: int, stats: Dictionary) -> bool:
	var st := TableState.new(seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919
	var turn := [0]      # lambda 按值捕获局部变量，计数放在数组里
	var peer := func() -> int:
		turn[0] += 1
		return 1 + turn[0] % players
	if players > 1:
		st.intent(2, "cursor", Vector2.ZERO)
	var guard := 0
	var mark := {"t": 0.0, "acts": 0, "stake": 0, "bribe": 0, "show": 0}
	while st.solved < GOAL and guard < 9000:
		guard += 1
		var snap := st.snapshot()
		if snap.done:
			break
		var case_card := {}      # 案卷的卡 id -> 位置
		var answers: Array = []  # 金边的答案卡
		var idle: Array = []
		var busy := false
		var targets: Array = []  # [cid, 问号]
		var locks: Array = []
		var haves: Array = []
		var to_open: Array = []
		var people := {}         # cid -> 价钱
		var note := {}
		var pos := {}
		var piles: Array = []    # 每摞现金的卡 id（从上到下）
		var on_board := 0
		for l in snap.links:
			busy = busy or l[4] == "run"
		for s in snap.stacks:
			var money: Array = []
			for i in s.c.size():
				var c: Array = s.c[i]
				note[c[0]] = c[5]
				pos[c[0]] = Vector2(s.x, s.y + i * Defs.STRIP)
				if c[8] == 1 and c[1] != "case":
					answers.append(c[0])
				match c[1]:
					"case":
						case_card[c[0]] = Vector2(s.x, s.y)
						if c[5].find("展开") != -1:
							to_open.append(c[0])
					"office":
						if c[5].find("里面") != -1:
							to_open.append(c[0])
					"agent":
						if c[5] == "空闲":
							idle.append(c[0])
					"cash":
						money.append(c[0])
					"slot":
						targets.append([c[0], ""])
						on_board += 1
					"org":
						on_board += 1
						if c[5].find("＋") != -1:      # 点开还能摆出东西
							to_open.append(-c[0])   # 负号：组织，下面再决定开不开
					_:
						on_board += 1
						if c[1] == "person" and c[5].begins_with("收买"):
							people[c[0]] = int(c[5].trim_prefix("收买 "))
						for row in c[7]:
							if row[3] >= 0.0:
								continue
							if row[2] == "q":
								targets.append([c[0], row[0]])
							elif row[2] == "lock":
								locks.append([c[0], row[0]])
							elif row[2] == "have":
								haves.append([c[0], row[0]])
			if not money.is_empty():
				piles.append(money)
		var acted := false
		for cid in to_open:
			if cid > 0:
				st.intent(peer.call(), "open", cid)
				stats.click += 1
				acted = true
		if acted:
			continue
		# 交答案：把金边的卡叠到金边的案卷上（哪一个案卷，快照里只能一个个试）
		for a in answers:
			for cc in case_card:
				var before: int = st.solved
				var p: int = peer.call()
				st.intent(p, "take", a)
				st.intent(p, "move", case_card[cc] + Vector2(4, 4))
				st.intent(p, "drop", null)
				if st.solved > before:
					stats.stack += 1
					stats.boards.append(on_board)
					var acts: int = stats.drag + stats.click + stats.stack
					stats.case_time.append(st.elapsed - mark.t)
					stats.case_acts.append(acts - mark.acts)
					stats.with_lock += 1 if stats.stake > mark.stake else 0
					stats.with_bribe += 1 if stats.bribe > mark.bribe else 0
					stats.with_show += 1 if stats.show > mark.show else 0
					mark = {"t": st.elapsed, "acts": acts, "stake": stats.stake, "bribe": stats.bribe, "show": stats.show}
					acted = true
					break
			if acted:
				break
		if acted:
			continue
		# 以前查到过的事：没有别的可查时，点一下摆出来
		if targets.is_empty() and not haves.is_empty():
			st.intent(peer.call(), "show", haves[rng.randi_range(0, haves.size() - 1)])
			stats.click += 1
			stats.show += 1
			continue
		# 收买
		if policy != "只蹲守" and not piles.is_empty() and not people.is_empty():
			piles.sort_custom(func(x, y): return x.size() > y.size())
			var total := 0
			for pl in piles:
				total += pl.size()
			var want: Array = []
			for cid in people:
				if people[cid] > total:
					continue
				if policy == "见人就买":
					want.append(cid)
					continue
				for l in snap.links:      # 只买和保管方有毛线相连的人
					var o: int = l[2] if l[1] == cid else (l[1] if l[2] == cid else -1)
					if l[4] != "run" and o != -1 and note.get(o, "").begins_with(KEEPER_LABEL) and note[o].find("有你的人") == -1 \
							and note[o].find("听你的") == -1:
						want.append(cid)
			if not want.is_empty():
				var who: int = want[rng.randi_range(0, want.size() - 1)]
				var p: int = peer.call()
				if piles[0].size() < people[who]:      # 现金分成了几摞：先并成一摞
					st.intent(p, "take", piles[1][0])
					st.intent(p, "move", pos[piles[0][0]] + Vector2(4, 4))
				else:                                  # 从一摞现金里数出够数的几张，叠到他身上
					st.intent(p, "take", piles[0][piles[0].size() - people[who]])
					st.intent(p, "move", pos[who] + Vector2(4, 4))
					stats.bribe += 1
				st.intent(p, "drop", null)
				stats.stack += 1
				acted = true
		if acted:
			continue
		# 板上没有扣着的位置牌时，把组织打开看看
		if targets.is_empty() or rng.randf() < 0.3:
			for cid in to_open:
				if cid < 0 and not snap.stacks.any(func(s): return s.c.any(func(c): return c[1] == "slot")):
					st.intent(peer.call(), "open", -cid)
					stats.click += 1
					acted = true
		for a in idle:
			var pool: Array = targets if not targets.is_empty() else locks
			if pool.is_empty():
				break
			var pick: Array = pool.pop_at(rng.randi_range(0, pool.size() - 1))
			st.intent(peer.call(), "link", [a, pick[0], pick[1]])
			stats.drag += 1
			if targets.is_empty() and pool == locks:
				stats.stake += 1
			acted = true
		if not acted and not busy:
			print("  seed %d（%s）: 卡住了，已结案 %d，案子 %s，空闲 %d，锁 %d，可开 %s" % [seed_value, policy, st.solved, snap.cases, idle.size(), locks.size(), to_open])
			return false
		stats.ticks += 1
		if not acted:
			stats.idle_ticks += 1
		for i in 10:
			st.tick(0.1)
	if st.solved < GOAL and not st.snapshot().done:
		print("  seed %d（%s）: 没走完，已结案 %d，用时 %.0f" % [seed_value, policy, st.solved, st.elapsed])
	var keys: Array = st.cases.keys()
	for i in keys.size():
		var c: Dictionary = st.cases[keys[i]]
		if c.solved and i >= Defs.STAGES.size():
			var sig: String = c.tpl + ":" + c.sig
			stats.sigs[sig] = stats.sigs.get(sig, 0) + 1
			stats.free += 1
	stats.solved += st.solved
	stats.time += st.elapsed
	stats.allies += st.allies.size()
	stats.owned += st.owned.size()
	stats.cash_left += st.cash()
	return st.solved >= GOAL or st.snapshot().done


## 看得见真相的玩家（用规则层的 hint）：每一步都查离答案最近的那个问号，时间照实走。
## 这是精力的下限。buy = 碰到锁着的记录时，去找保管方里的人并收买他；否则一律蹲守。
func play_ideal(seed_value: int, buy: bool, stats: Dictionary) -> bool:
	var st := TableState.new(seed_value)
	var guard := 0
	var mark := {"t": 0.0, "acts": 0}
	var acts := func() -> int:
		return stats.drag + stats.click + stats.stack
	st.intent(1, "open", st.office)
	stats.click += 1
	while st.solved < GOAL and guard < 9000 and not st.snapshot().done:
		guard += 1
		var acted := false
		if st.cards[st.office].inside_n > 0:
			st.intent(1, "open", st.office)
			stats.click += 1
		for key in st.active_cases():
			var c: Dictionary = st.cases[key]
			var ready: Array = st.answers(key).keys().filter(func(o): return c.cards.has(o) and st.cards.has(c.cards[o]) and st.cards[c.cards[o]].type != "slot")
			if not ready.is_empty():
				st.intent(1, "take", c.cards[ready[0]])
				st.intent(1, "move", st.card_pos(c.card) + Vector2(4, 4))
				st.intent(1, "drop", null)
				stats.stack += 1
				stats.case_time.append(st.elapsed - mark.t)
				stats.case_acts.append(acts.call() - mark.acts)
				stats.by_tpl[c.tpl] = stats.by_tpl.get(c.tpl, []) + [st.elapsed - mark.t]
				mark = {"t": st.elapsed, "acts": acts.call()}
				acted = true
				break
			var agent := -1
			for cid in st.cards:
				if st.cards[cid].type == "agent" and not st.agent_busy(cid):
					agent = cid
			var h: Array = st.hint(key)
			if h.is_empty():
				continue
			var target: int = c.cards[h[0]]
			var pos: bool = str(h[1]).begins_with("pos:")
			if h[2] == "have":
				st.intent(1, "open" if pos else "show", target if pos else [target, h[1]])
				stats.click += 1
				acted = true
				break
			if h[2] == "lock" and buy:
				# 先想办法在保管方里安一个人
				var kp: int = st.keeper(h[0])
				var owner_state: String = st.slot_state(key, h[0], "owner")
				if not c.cards.has(kp):
					if owner_state == "have":
						st.intent(1, "show", [target, "owner"])
						stats.click += 1
						acted = true
						break
					if owner_state == "q" and agent != -1 and st._busy(key, h[0], "owner").is_empty():
						st.intent(1, "link", [agent, target, "owner"])
						stats.drag += 1
						acted = true
						break
					if owner_state == "q":
						continue      # 正在查保管方是谁：等
				else:
					var cheapest := -1
					for seat in st.seats(kp):
						if c.cards.has(seat[1]) and (cheapest == -1 or st.price(seat[1]) < st.price(cheapest)):
							cheapest = seat[1]
					if cheapest != -1 and st.cash() >= st.price(cheapest):
						var need: int = st.price(cheapest)
						var pile: Array = []
						var purses: Array = st.stacks.values().map(func(s): return s.cards.filter(func(id): return st.cards[id].type == "cash"))
						purses = purses.filter(func(cs): return not cs.is_empty())
						purses.sort_custom(func(x, y): return x.size() > y.size())
						if not purses.is_empty():
							pile = purses[0]
						if pile.size() < need and purses.size() > 1:      # 钱是一笔一摞落下来的：自己并起来
							st.intent(1, "take", purses[1][0])
							st.intent(1, "move", st.card_pos(pile[0]) + Vector2(4, 4))
							st.intent(1, "drop", null)
							stats.stack += 1
							acted = true
							break
						if pile.size() >= need:
							st.intent(1, "take", pile[pile.size() - need])
							st.intent(1, "move", st.card_pos(c.cards[cheapest]) + Vector2(4, 4))
							st.intent(1, "drop", null)
							stats.stack += 1
							stats.bribe += 1
							acted = true
							break
					elif cheapest == -1:
						var bank: int = c.cards[kp]
						var slots: Array = st._slot_cards(bank)
						if slots.is_empty():
							st.intent(1, "open", bank)
							stats.click += 1
							acted = true
							break
						var seat_ids: Array = st.seats(kp).map(func(x): return "pos:%d" % x[0])
						var going := false
						for id in slots:
							going = going or (seat_ids.has(st.cards[id].slot) and not st._busy(key, kp, st.cards[id].slot).is_empty())
						if going:
							continue
						for id in slots:
							if seat_ids.has(st.cards[id].slot) and agent != -1:
								st.intent(1, "link", [agent, id, ""])
								stats.drag += 1
								acted = true
								break
						if acted:
							break
			if agent == -1:
				continue
			if pos:
				if st._slot_cards(target).is_empty():
					st.intent(1, "open", target)
					stats.click += 1
				for id in st._slot_cards(target):
					if st.cards[id].slot == h[1]:
						target = id
			st.intent(1, "link", [agent, target, "" if pos else h[1]])
			stats.drag += 1
			if h[2] == "lock":
				stats.stake += 1
			acted = true
			break
		if acted:
			continue
		stats.ticks += 1
		stats.idle_ticks += 1
		for i in 10:
			st.tick(0.1)
	stats.solved += st.solved
	stats.time += st.elapsed
	stats.allies += st.allies.size()
	stats.owned += st.owned.size()
	stats.cash_left += st.cash()
	return st.solved >= GOAL or st.snapshot().done


func run(policy: String, players: int) -> Dictionary:
	var stats := new_stats()
	for seed_value in range(1, WORLDS + 1):
		if play(seed_value, policy, players, stats):
			stats.ok += 1
	return stats


func pct(a: int, b: int) -> int:
	return a * 100 / maxi(b, 1)


func report(name: String, s: Dictionary) -> void:
	var n: int = maxi(s.solved, 1)
	s.case_time.sort()
	s.case_acts.sort()
	var m: int = s.case_time.size()
	print("  【%s】结案 %d 个　每案 %.0f 秒（中位 %.0f，九成以内 %.0f）　每案操作 %.1f 次（拉线 %.1f，点击 %.1f，叠放 %.1f）" % [
		name, s.solved, s.time / n, s.case_time[m / 2], s.case_time[m * 9 / 10],
		float(s.drag + s.click + s.stack) / n, float(s.drag) / n, float(s.click) / n, float(s.stack) / n])
	if not s.by_tpl.is_empty():
		print("      每局收买 %.1f 人，剩现金 %.1f" % [float(s.allies) / WORLDS, float(s.cash_left) / WORLDS])
		return
	print("      干等的时间占 %d%%　每分钟操作 %.1f 次　用到蹲守的案子 %d%%　用到收买的 %d%%　用到旧线索的 %d%%　每局收买 %.1f 人、拿下 %.1f 家，剩现金 %.1f" % [
		pct(s.idle_ticks, s.ticks), float(s.drag + s.click + s.stack) * 60.0 / maxf(s.time, 1.0),
		pct(s.with_lock, m), pct(s.with_bribe, m), pct(s.with_show, m),
		float(s.allies) / WORLDS, float(s.owned) / WORLDS, float(s.cash_left) / WORLDS])


func _init() -> void:
	var all_ok := true
	var base := {}
	for policy in POLICIES:
		var s := run(policy, 1)
		report("单人 · " + policy, s)
		all_ok = all_ok and s.ok == WORLDS
		if policy == "买保管方":
			base = s
	for buy in [false, true]:
		var s := new_stats()
		for seed_value in range(1, WORLDS + 1):
			if play_ideal(seed_value, buy, s):
				s.ok += 1
		s.ticks = maxi(s.ticks, 1)
		report("看得见真相 · " + ("收买保管方" if buy else "只蹲守"), s)
		var line := "      各类案子的中位用时："
		for tpl in s.by_tpl:
			var arr: Array = s.by_tpl[tpl]
			arr.sort()
			line += "%s %.0f 秒（最长 %.0f，%d 个）　" % [Defs.TEMPLATES[tpl].short, arr[arr.size() / 2], arr[-1], arr.size()]
		print(line)
		all_ok = all_ok and s.ok == WORLDS
	var duo := run("买保管方", 2)
	report("双人 · 买保管方", duo)
	all_ok = all_ok and duo.ok == WORLDS
	var top := 0
	for k in base.sigs:
		top = maxi(top, base.sigs[k])
	base.boards.sort()
	var n: int = base.boards.size()
	if n > 0:
		print("  结案时桌上的线索卡数：中位 %d，最多 %d" % [base.boards[n / 2], base.boards[n - 1]])
	print("  自由阶段 %d 个案子里有 %d 种不同的路径形状，最常见的一种占 %d%%" % [base.free, base.sigs.size(), top * 100 / maxi(base.free, 1)])
	print("RESULT: %d / %d 通关" % [base.ok if all_ok else 0, WORLDS])
	quit(0 if all_ok else 1)
