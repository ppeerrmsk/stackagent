extends SceneTree
## 无头逻辑测试：godot --headless --path . -s tests/test_loop.gd
## 按 docs/design/current-rules.md 的主线把十类卡牌各用一遍。

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")

const BOARD := Rect2(300, 900, 700, 500)

var fails := 0


func check(name: String, cond: bool) -> void:
	print(("PASS  " if cond else "FAIL  ") + name)
	if not cond:
		fails += 1


func find_card(st, type: String, skip := -1) -> int:
	for cid in st.cards:
		if st.cards[cid].type == type and cid != skip:
			return cid
	return -1


func count(st, type: String) -> int:
	var n := 0
	for cid in st.cards:
		if st.cards[cid].type == type:
			n += 1
	return n


func place(st, cid: int, pos: Vector2, peer := 1) -> void:
	st.take(peer, cid)
	st.move(peer, pos)
	st.drop(peer)


func stack_onto(st, cid: int, target_cid: int) -> void:
	var t: Dictionary = st.stacks[st.cards[target_cid].stack]
	place(st, cid, Vector2(t.x, t.y))


func stack_of(st, cid: int) -> Dictionary:
	return st.stacks[st.cards[cid].stack]


func run(st, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		st.tick(0.1)
		t += 0.1


func link_state(st, a: int, b: int) -> String:
	for lid in st.links:
		var l: Dictionary = st.links[lid]
		if (l.a == a and l.b == b) or (l.a == b and l.b == a):
			return l.state
	return ""


## 把成员放到 a—b 连线中间的结上
func verify(st, who: int, a: int, b: int) -> void:
	var mid: Vector2 = (st.card_center(a) + st.card_center(b)) * 0.5
	place(st, who, mid - Vector2(40, 50))


func step(st) -> String:
	st._progress()
	if st.tut_done:
		return "done"
	return Defs.TUTORIAL[st.tut].id


func fresh():
	var st = TableState.new()
	st.skip_tutorial()
	return st


func kinds_seen(st) -> Dictionary:
	var kinds := {}
	for cid in st.cards:
		kinds[Defs.kind(st.cards[cid].type)] = true
		for t in st.cards[cid].inside:
			kinds[Defs.kind(t)] = true
	return kinds


func type_set(st) -> Dictionary:
	var out := {}
	for cid in st.cards:
		out[st.cards[cid].type] = true
		for t in st.cards[cid].inside:
			out[t] = true
	return out


func pts(st) -> Array:
	st._progress()
	return st.snapshot().tut.pts


func _init() -> void:
	var st = TableState.new()
	# ---- 序章：桌上只有特工和神秘男人，其余的卡一步步拿到 ----
	check("opening table holds only the agent and the stranger", st.cards.size() == 2 and count(st, "agent") == 1
		and count(st, "stranger") == 1 and step(st) == "meet")
	var snap0: Dictionary = st.snapshot()
	check("tutorial: snapshot hides the shop and points agent -> stranger", not snap0.shop and snap0.balls.is_empty()
		and snap0.tut.pts.size() == 1 and st.cards[snap0.tut.pts[0].a].type == "agent"
		and st.cards[snap0.tut.pts[0].b].type == "stranger")
	var a1 := find_card(st, "agent")
	var stranger := find_card(st, "stranger")
	stack_onto(st, stranger, a1)
	check("the stranger is not ours: he never counts as a worker", stack_of(st, a1).recipe >= 0
		and not st._is_member(stranger))
	place(st, stranger, Vector2(1080, 400))
	stack_onto(st, a1, stranger)
	check("tutorial: no pointer while the agent is already there", pts(st).is_empty())
	run(st, 5.3)
	check("meeting the stranger hands over account, authorization and his challenge", count(st, "account") == 1
		and count(st, "auth") == 1 and count(st, "ev_who") == 1 and step(st) == "auth")
	run(st, Defs.MOON_SECONDS + 1.0)
	check("no months pass during the tutorial", st.moon == 1 and st.moon_t == 0.0)
	place(st, a1, Vector2(900, 400))

	# ---- 资产 + 权利 + 个体：提款 ----
	var account := find_card(st, "account")
	stack_onto(st, a1, account)
	check("no authorization -> cannot withdraw, reason shown",
		stack_of(st, account).recipe == -1 and "账户授权" in stack_of(st, account).why)
	place(st, a1, Vector2(900, 400))
	stack_onto(st, find_card(st, "auth"), account)
	check("right is configured into the asset", st.cards[account].inside == ["auth"] and count(st, "auth") == 0
		and step(st) == "withdraw")
	stack_onto(st, a1, account)
	run(st, 6.3)
	check("first withdrawal: balance 7, 1 cash, and the transfer record comes with it", st.cards[account].uses == 7
		and count(st, "cash") == 1 and count(st, "transfer") == 1 and step(st) == "read")
	run(st, 6.0)
	check("later withdrawals give no second record", count(st, "cash") == 2 and count(st, "transfer") == 1)
	place(st, a1, Vector2(900, 400))
	var transfer := find_card(st, "transfer")
	stack_onto(st, a1, transfer)
	run(st, 8.3)
	check("reading the record reveals both payees and teaches the method", count(st, "company") == 1
		and count(st, "tower") == 1 and count(st, "finance") == 1 and step(st) == "method")
	place(st, a1, Vector2(900, 400))

	# ---- 线索板：假说 -> 证据不足 -> 成立 / 排除 ----
	st.intent(1, "board", BOARD)
	check("tutorial steps go in order: the board alone does not skip 'method'", step(st) == "method")
	var company := find_card(st, "company")
	var tower := find_card(st, "tower")
	place(st, account, Vector2(340, 940))
	place(st, company, Vector2(700, 940))
	place(st, tower, Vector2(700, 1200))
	st.add_link(account, company)
	check("a link is only a hypothesis", link_state(st, account, company) == "hyp" and st.facts.is_empty())
	verify(st, a1, account, company)
	check("dropping a member on the knot starts verification", link_state(st, account, company) == "run")
	run(st, Defs.VERIFY_SECONDS + 0.3)
	check("no practice -> insufficient evidence", link_state(st, account, company) == "lack" and st.facts.is_empty())
	place(st, a1, Vector2(1100, 1000))
	stack_onto(st, find_card(st, "finance"), a1)
	check("practice is configured into the individual; tutorial moves on to the evidence", st.cards[a1].inside == ["finance"]
		and step(st) == "pin")
	var pp: Array = pts(st)
	check("tutorial: points the missing evidence at the board", pp.size() == 1 and st.cards[pp[0].a].type == "transfer"
		and pp[0].b == 0 and BOARD.has_point(pp[0].p))
	verify(st, a1, account, company)
	run(st, Defs.VERIFY_SECONDS + 0.3)
	check("practice but no record on the board -> still insufficient", link_state(st, account, company) == "lack")
	place(st, a1, Vector2(1100, 1000))
	place(st, transfer, Vector2(500, 1250))
	check("evidence on the board and link drawn -> tutorial asks for verification", step(st) == "verify")
	pp = pts(st)
	check("tutorial: points a member at the knot", pp.size() == 1 and st.cards[pp[0].a].type == "agent" and pp[0].b == 0)
	verify(st, a1, account, company)
	run(st, Defs.VERIFY_SECONDS + 0.3)
	check("with evidence -> confirmed", link_state(st, account, company) == "yes" and st.fact("account", "company")
		and step(st) == "who")
	st.add_link(account, tower)
	verify(st, a1, account, tower)
	run(st, Defs.VERIFY_SECONDS + 0.3)
	check("decoy relation is ruled out", link_state(st, account, tower) == "no" and not st.fact("account", "tower"))
	place(st, a1, Vector2(1100, 1000))

	# ---- 组织：没有工位；摸清底细之前不谈合作 ----
	stack_onto(st, a1, company)
	check("organization has no work slot: the agent bounces off", st.cards[a1].stack != st.cards[company].stack)
	stack_onto(st, st.stacks[st.cards[find_card(st, "cash")].stack].cards[0], company)
	check("no cooperation before the company's business is known", not st.coop_done and count(st, "cash") == 2)

	# ---- 他是谁：核验结论改变一张卡的身份，事态给出后续 ----
	place(st, stranger, Vector2(880, 1250))
	st.add_link(stranger, company)
	verify(st, a1, stranger, company)
	run(st, Defs.VERIFY_SECONDS + 0.3)
	check("the stranger is identified and becomes the informant", st.cards[stranger].type == "informant"
		and count(st, "stranger") == 0 and st.fact("stranger", "company"))
	check("his challenge settles: waybill, our agency and a safehouse", count(st, "ev_who") == 0
		and count(st, "waybill") == 1 and count(st, "agency") == 1 and count(st, "safehouse") == 1
		and count(st, "ev_base") == 1 and step(st) == "refer")
	place(st, a1, Vector2(1100, 1000))
	stack_onto(st, stranger, find_card(st, "agency"))
	check("the informant cannot be hired", not st.cards[stranger].own)
	place(st, stranger, Vector2(880, 1250))
	stack_onto(st, a1, stranger)
	run(st, 8.3)
	var a2 := find_card(st, "agent", a1)
	check("the informant refers a contact, once", a2 != -1 and not st.cards[a2].own and step(st) == "hire")
	run(st, 20.3)
	check("after that he supplies reagent instead", count(st, "agent") == 2 and count(st, "reagent") == 1)
	place(st, a1, Vector2(1100, 1000))
	st._remove_card(find_card(st, "reagent"))
	stack_onto(st, a2, find_card(st, "agency"))
	check("dropping the contact on our organization hires them", st.cards[a2].own and step(st) == "trace")
	place(st, a2, Vector2(1100, 1150))

	# ---- 情报直接查验 -> 发现设施；未证实归属时协议用不上 ----
	var waybill := find_card(st, "waybill")
	place(st, waybill, Vector2(500, 1120))
	stack_onto(st, a1, waybill)
	run(st, 12.3)
	check("inspecting the waybill reveals the plant", count(st, "plant") == 1 and step(st) == "owner")
	place(st, a1, Vector2(1100, 1000))
	var plant := find_card(st, "plant")
	place(st, plant, Vector2(1200, 1000))
	var coop: int = st.stacks[st.spawn("coop", Vector2(1400, 1000))].cards[0]
	stack_onto(st, coop, plant)
	check("agreement does not cover an unverified facility", st.cards[plant].inside.is_empty())
	st._remove_card(coop)
	place(st, plant, Vector2(880, 1120))
	st.add_link(company, plant)
	verify(st, a2, company, plant)
	run(st, Defs.VERIFY_SECONDS + 0.3)
	check("company runs the plant: confirmed by the waybill, and now it will deal", st.fact("company", "plant")
		and st.known.has("company") and step(st) == "coop")
	place(st, a2, Vector2(1100, 1150))
	pp = pts(st)
	check("tutorial: scattered cash is first gathered into one pile", pp.size() == 1
		and st.cards[pp[0].a].type == "cash" and st.cards[pp[0].b].type == "cash")
	stack_onto(st, pp[0].a, pp[0].b)
	pp = pts(st)
	check("tutorial: points 2 cash at the company", pp.size() == 1 and st.cards[pp[0].a].type == "cash"
		and st.cards[pp[0].b].type == "company")
	var cash_before := count(st, "cash")
	stack_onto(st, pp[0].a, company)
	check("cooperation costs 2 cash and grants right + lab + practice", count(st, "cash") == cash_before - 2
		and count(st, "coop") == 1 and count(st, "lab") == 1 and count(st, "assay") == 1 and st.coop_uses == 4
		and step(st) == "right")
	place(st, plant, Vector2(1200, 1000))
	check("still in the prologue: shop closed", not st.tut_done and not st.snapshot().shop)
	stack_onto(st, find_card(st, "coop"), plant)
	check("now the agreement goes into the plant", st.cards[plant].inside == ["coop"])
	check("prologue over: reward, main events, clock, shop and balls", step(st) == "done" and count(st, "ev_base") == 0
		and count(st, "cash") == 3 and count(st, "sidearm") == 1 and count(st, "sample") == 1
		and count(st, "ev_routine") == 1 and count(st, "ev_order") == 1 and count(st, "ev_sample") == 1
		and st.snapshot().shop and st.balls.size() == 2 and st.snapshot().tut.is_empty())
	check("all ten card kinds have been handed out by now", kinds_seen(st).size() == 10)
	var skipped = fresh()
	check("skipping the tutorial lands in the same place", type_set(skipped) == type_set(st)
		and skipped.facts.keys().size() == st.facts.size() - 1 and skipped.known == st.known
		and skipped.coop_uses == 4 and skipped.tut_done and skipped.flags.has("refer") and skipped.flags.has("withdraw"))
	run(st, 1.0)
	check("now the months run", st.moon_t > 0.9)
	stack_onto(st, st.stacks[st.spawn("terminal", Vector2(300, 300))].cards[0], a2)
	place(st, plant, Vector2(880, 1120))
	st.add_link(tower, plant)
	verify(st, a2, tower, plant)
	run(st, Defs.VERIFY_SECONDS * 0.5 + 0.3)
	check("terminal halves verification time; the decoy owner is ruled out", link_state(st, tower, plant) == "no")
	place(st, a2, Vector2(300, 420))
	place(st, plant, Vector2(1200, 1000))

	# ---- 设施 + 资源：生产 ----
	stack_onto(st, a1, plant)
	check("no material -> cannot start", stack_of(st, plant).recipe == -1 and "原料" in stack_of(st, plant).why)
	var rs: int = st.spawn("reagent", Vector2(1500, 1300))
	st._add_to_stack(st._new_card("reagent"), rs)
	stack_onto(st, st.stacks[rs].cards[0], plant)
	run(st, 24.5)
	check("2 reagents -> 2 serum, 2 calls used", count(st, "serum") == 2 and count(st, "reagent") == 0 and st.coop_uses == 2)
	place(st, a1, Vector2(300, 300))

	# ---- 事态交付 ----
	cash_before = count(st, "cash")
	var serum := find_card(st, "serum")
	stack_onto(st, st.stacks[st.cards[serum].stack].cards[0], find_card(st, "ev_order"))
	check("delivering 2 serum settles the order", count(st, "ev_order") == 0 and count(st, "serum") == 0
		and count(st, "cash") == cash_before + 5 and count(st, "analyzer") == 1 and count(st, "ev_order2") == 1)

	# ---- 组织：雇佣 ----
	var res := find_card(st, "researcher")
	var lab := find_card(st, "lab")
	place(st, lab, Vector2(1400, 1200))
	stack_onto(st, res, lab)
	check("a contact who is not a member cannot work", stack_of(st, lab).recipe == -1 and not st.cards[res].own)
	stack_onto(st, res, find_card(st, "agency"))
	check("dropping the contact on our organization hires them", st.cards[res].own
		and st.cards[res].stack != st.cards[find_card(st, "agency")].stack)

	# ---- 设施需要 装备 + 实践 + 权利 ----
	stack_onto(st, find_card(st, "sample"), lab)
	stack_onto(st, res, lab)
	check("lab without agreement / device / method cannot start", stack_of(st, lab).recipe == -1)
	place(st, res, Vector2(300, 540))
	st.eject(1, plant, 0)
	st.move(1, Vector2(1400, 1200))
	st.drop(1)
	stack_onto(st, find_card(st, "analyzer"), lab)
	stack_onto(st, find_card(st, "assay"), lab)
	check("agreement moved from plant to lab; device and method configured",
		st.cards[plant].inside.is_empty() and st.cards[lab].inside.size() == 3)
	stack_onto(st, res, lab)
	run(st, 10.3)
	check("researcher finishes the assay in half the time; sample kept", count(st, "report") == 1
		and count(st, "sample") == 1 and st.coop_uses == 1)
	run(st, 25.0)
	check("the same assay is not repeated", count(st, "report") == 1 and st.coop_uses == 1)

	# ---- 证据是引用，不消耗 ----
	stack_onto(st, find_card(st, "report"), find_card(st, "ev_sample"))
	check("showing the report settles the event and keeps the report", count(st, "ev_sample") == 0
		and count(st, "report") == 1 and count(st, "crossfire") == 1 and count(st, "armor") == 1)
	check("final event arrives with its enemy", count(st, "ev_nest") == 1 and count(st, "elder") == 1)

	# ---- 续签合作 ----
	st.coop_uses = 0
	cash_before = count(st, "cash")
	for sid in st.stacks:
		if st._counts(st.stacks[sid]).get("cash", 0) >= 2 and st.stacks[sid].cards.size() == st._counts(st.stacks[sid]).get("cash", 0):
			var cs: Array = st.stacks[sid].cards
			stack_onto(st, cs[cs.size() - 2], company)
			break
	check("renewing cooperation restores calls", st.coop_uses == 4 and count(st, "cash") == cash_before - 2
		and count(st, "coop") + st.cards[lab].inside.count("coop") == 1)

	# ---- 变强：装备与实践进入战斗 ----
	place(st, a1, Vector2(300, 300))
	place(st, a2, Vector2(300, 420))
	check("bare agent attack is 1", st.attack_of(a1, [a1]) == 1)
	stack_onto(st, find_card(st, "sidearm"), a1)
	stack_onto(st, find_card(st, "sidearm"), a2)
	stack_onto(st, find_card(st, "crossfire"), a1)
	stack_onto(st, find_card(st, "armor"), a2)
	check("sidearm + crossfire: each of the two attacks for 3", st.attack_of(a1, [a1, a2]) == 3
		and st.attack_of(a2, [a1, a2]) == 3)
	var elder := find_card(st, "elder")
	var lair_pos: Vector2 = st.card_pos(elder)
	run(st, Defs.ENEMY_JUMP_SECONDS + 2.0)
	check("the elder waits in its lair until attacked", st.card_pos(elder) == lair_pos
		and st._agents_in(st.stacks[st.cards[elder].stack]).is_empty())
	stack_onto(st, a1, elder)
	stack_onto(st, a2, elder)
	run(st, Defs.COMBAT_INTERVAL + 0.2)
	check("armored agent at the back takes 2 instead of 3; team deals 6", st.cards[a2].hp == 4
		and st.cards[elder].hp == 24)
	check("two agents are not enough yet", st.result == "")
	st.cards[elder].hp = 6
	run(st, Defs.COMBAT_INTERVAL + 0.2)
	check("elder beaten -> won", st.result == "won" and st.cards.has(a1) and st.cards.has(a2))

	# ---- 治疗（血清的第二个用途）与盯梢委托 ----
	st = fresh()
	a1 = find_card(st, "agent")
	st.cards[a1].hp = 2
	var safe := find_card(st, "safehouse")
	stack_onto(st, st.stacks[st.spawn("serum", Vector2(300, 900))].cards[0], safe)
	stack_onto(st, a1, safe)
	run(st, 6.3)
	check("serum + safehouse heals", st.cards[a1].hp == 6 and count(st, "serum") == 0)
	stack_onto(st, a1, find_card(st, "ev_routine"))
	run(st, 30.3)
	check("routine contract always pays", count(st, "cash") == 4)

	# ---- 发薪与欠薪 ----
	st = fresh()
	st.cards[find_card(st, "agent")].hp = 2
	run(st, Defs.MOON_SECONDS + 0.3)
	check("wages paid: -2 cash, healed, nobody comes", count(st, "cash") == 1 and st.moon == 2
		and st.cards[find_card(st, "agent")].hp == 6 and count(st, "investigator") == 0)
	st.spawn("reagent", Vector2(300, 900))
	run(st, Defs.MOON_SECONDS + 0.3)
	check("1 unpaid -> investigator, no one leaves", count(st, "investigator") == 1 and count(st, "agent") == 2)
	st = fresh()
	for cid in st.cards.keys():
		if st.cards[cid].type == "cash":
			st._remove_card(cid)
	st.spawn("reagent", Vector2(300, 900))
	run(st, Defs.MOON_SECONDS + 0.3)
	check("2 unpaid -> investigator + saboteur", count(st, "investigator") == 1 and count(st, "saboteur") == 1)
	run(st, Defs.RAID_SECONDS + 0.3)
	check("saboteur wrecks a resource but never a unique card", count(st, "reagent") == 0
		and count(st, "transfer") == 1 and count(st, "account") == 1 and count(st, "sample") == 1)
	run(st, Defs.ENEMY_JUMP_SECONDS + 1.0)
	var jumped := 0
	for s2 in st.stacks:
		if st._has_enemy(st.stacks[s2]) and not st._agents_in(st.stacks[s2]).is_empty():
			jumped += 1
	check("nothing left to raid -> they jump members", jumped >= 1)

	# ---- 基础交互仍然成立 ----
	st = fresh()
	a1 = find_card(st, "agent")
	st.take(1, a1)
	st.take(2, a1)
	check("a new take steals the card", st.held_by(2) != -1 and st.held_by(1) == -1)
	st.drop(2)
	var thr: int = st.stacks[st.spawn("thrall", Vector2(600, 900))].cards[0]
	st.take(1, thr)
	check("enemy cannot be dragged", st.held_by(1) == -1)
	var routine := find_card(st, "ev_routine")
	stack_onto(st, a1, routine)
	place(st, routine, Vector2(300, 1300))
	check("dragging a card carries the ones below it", st.cards[a1].stack == st.cards[routine].stack)
	var n_cards: int = st.cards.size()
	st.intent(1, "baim", 0)
	st.intent(1, "blaunch", [0, Vector2(-240, 0)])
	run(st, 12.0)
	var resting := true
	for b in st.balls:
		if b.moving or b.x < 18 or b.y < 18 or b.x > Defs.TABLE_SIZE.x - 18 or b.y > Defs.TABLE_SIZE.y - 18:
			resting = false
	check("ball bounces around and changes no cards", resting and st.cards.size() == n_cards and st.balls[0].x != Defs.BALL_START[0].x)
	# 开包：点一下飞出一张，拿完为止
	var pk: int = st.stacks[st.spawn("pack_supply", Vector2(400, 300))].cards[0]
	var pk_total: int = st.pack_left(pk)
	var before: int = st.cards.size()
	st.intent(1, "open", pk)
	check("pack: one click gives exactly one card and the pack stays", st.cards.has(pk)
		and st.cards.size() == before + 1 and st.pack_left(pk) == pk_total - 1)
	for i in pk_total - 1:
		st.intent(1, "open", pk)
	check("pack: gone after the last card, total matches", not st.cards.has(pk)
		and st.cards.size() == before + pk_total - 1)
	var rk: int = st.stacks[st.spawn("pack_recruit", Vector2(400, 300))].cards[0]
	st.intent(1, "open", rk)
	var newcomer := -1
	for cid in st.cards:
		if st.cards[cid].type == "agent" and not st.cards[cid].own:
			newcomer = cid
	check("pack: a recruited agent comes out unaffiliated", newcomer != -1 and not st.cards.has(rk))
	# 框选后一起搬：只挪位置，不叠放
	var g1: int = st.spawn("reagent", Vector2(200, 200))
	var g2: int = st.spawn("reagent", Vector2(200, 400))
	st.intent(1, "take", st.stacks[g1].cards[0])
	st.intent(1, "move", Vector2(200, 400))
	st.intent(1, "gdrop", [[g2], Vector2(0, 200)])
	check("group move: stacks keep their spacing and do not merge", st.stacks.has(g1) and st.stacks.has(g2)
		and st.stacks[g1].holder == 0 and st.stacks[g1].y == 400.0 and st.stacks[g2].y == 600.0)
	var no_src: Array = []
	var only_start: Array = []
	for info_type in Defs.CARDS:
		var inf: Dictionary = Defs.info(info_type)
		if inf.src.is_empty():
			no_src.append(info_type)
		if Defs.unique(info_type):
			only_start.append(Defs.CARDS[info_type].name)
			if Defs.CARDS[info_type].has("sell"):
				check("start-only card '%s' cannot be sold away" % info_type, false)
	check("every card type has a source: missing %s" % str(no_src), no_src.is_empty())
	print("INFO  cards you only get once: " + "、".join(only_start))
	var dumped: Array = []
	for info_type in Defs.CARDS:
		var srcs: Array = Defs.info(info_type).src
		if srcs.has("开场就在桌上") and srcs.size() == 1 and info_type != "stranger":
			dumped.append(info_type)
	check("nothing but the stranger exists only because it was dealt at the start: %s" % str(dumped),
		dumped.is_empty() and Defs.START.size() == 2)
	var snap: Dictionary = st.snapshot()
	check("snapshot has stacks, goals and stats", snap.stacks.size() == st.stacks.size() and snap.goals.size() == 3
		and snap.stats != "")

	# 调试指令
	var dn: int = st.cards.size()
	st.intent(1, "debug", ["spawn", ["sidearm", Vector2(300, 300)]])
	var gun := -1
	for cid in st.cards:
		if st.cards[cid].type == "sidearm" and st.card_pos(cid).distance_to(Vector2(300, 300)) < 300.0:
			gun = cid
	check("debug: spawn adds the card", st.cards.size() == dn + 1 and gun != -1)
	st.intent(1, "debug", ["kill", gun])
	check("debug: kill removes it", st.cards.size() == dn and not st.cards.has(gun))
	var m0: int = st.moon
	st.intent(1, "debug", ["moon", 0])
	st.tick(0.1)
	check("debug: moon jumps to the end of the month", st.moon == m0 + 1)
	st.intent(1, "debug", ["speed", 10])
	var e0: float = st.elapsed
	st.tick(1.0)
	check("debug: speed scales time", absf(st.elapsed - e0 - 10.0) < 0.01)
	st.intent(1, "debug", ["speed", 1])
	var wk: int = st.stacks[st.spawn("agent", Vector2(300, 600))].cards[0]
	var job: int = st.stacks[st.spawn("ev_routine", Vector2(500, 600))].cards[0]
	stack_onto(st, wk, job)
	check("debug: the spawned agent starts working", st.stacks[st.cards[wk].stack].recipe >= 0)
	var cash0 := 0
	for cid in st.cards:
		if st.cards[cid].type == "cash":
			cash0 += 1
	st.intent(1, "debug", ["finish", 0])
	st.tick(0.1)
	var cash1 := 0
	for cid in st.cards:
		if st.cards[cid].type == "cash":
			cash1 += 1
	check("debug: finish completes running work at once", cash1 == cash0 + 1)

	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
