extends SceneTree
## 自动通关测试：机器人只用玩家意图（take / move / drop / open / board / link / eject）打完整局，
## 正常开局从序章（只有特工和神秘男人）开始，把引导也走一遍。
## godot --headless --path . -s tests/test_playthrough.gd
## 正常开局 20 局 + 困难开局 5 局（跳过引导，只剩 1 张现金、账户是空的），全部通关才算过。

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")

const SEEDS := 20
const HARSH_SEEDS := 5
const BOARD := Rect2(300, 900, 700, 500)
const SLOT := {"account": Vector2(340, 940), "company": Vector2(700, 940), "transfer": Vector2(500, 1250),
	"waybill": Vector2(340, 1250), "plant": Vector2(880, 1120), "stranger": Vector2(700, 1200)}
const PLANT_POS := Vector2(1200, 1050)
const LAB_POS := Vector2(1400, 1050)
const ASSAULT_TEAM := 5
const HOST_KINDS := ["facility", "asset", "event", "organization", "enemy", "individual"]

var events: Array = []
var harsh := false


func note(st, what: String) -> void:
	if events.is_empty() or not events[events.size() - 1].ends_with(what):
		events.append("%d秒 %s" % [int(st.elapsed), what])


func find(st, type: String) -> int:
	for cid in st.cards:
		if st.cards[cid].type == type:
			return cid
	return -1


func count(st, type: String) -> int:
	var n := 0
	for cid in st.cards:
		if st.cards[cid].type == type:
			n += 1
	return n


func stk(st, cid: int) -> Dictionary:
	return st.stacks[st.cards[cid].stack]


func pos_of(st, cid: int) -> Vector2:
	var s: Dictionary = stk(st, cid)
	return Vector2(s.x, s.y)


func place(st, cid: int, pos: Vector2) -> void:
	st.intent(1, "take", cid)
	st.intent(1, "move", pos)
	st.intent(1, "drop", null)


func onto(st, cid: int, target: int) -> void:
	place(st, cid, pos_of(st, target))


## 只拿走这一张：它下面还压着别的卡时，先把下面的挪开（否则会被一起带走）
func solo(st, cid: int) -> void:
	var cs: Array = stk(st, cid).cards
	var i: int = cs.find(cid)
	if i < cs.size() - 1:
		place(st, cs[i + 1], st._free_spot(Vector2(1150, 1330)))


func send(st, who: int, target: int) -> void:
	solo(st, who)
	onto(st, who, target)


func members(st, only_agents := false) -> Array:
	var out: Array = []
	for cid in st.cards:
		if st._is_member(cid) and (not only_agents or st.cards[cid].type == "agent"):
			out.append(cid)
	return out


func verifying(st, cid: int) -> bool:
	for lid in st.links:
		if st.links[lid].state == "run" and st.links[lid].verifier == cid:
			return true
	return false


func staffed(st, host: int) -> bool:
	return not st._agents_in(stk(st, host)).is_empty()


## 没在干活、没在核验、没被缠住的成员
func is_free(st, cid: int) -> bool:
	var s: Dictionary = stk(st, cid)
	return s.recipe == -1 and not st._has_enemy(s) and not verifying(st, cid) and st._agents_in(s).size() == 1


func get_worker(st, prefer := "") -> int:
	var free: Array = []
	for m in members(st):
		if is_free(st, m):
			free.append(m)
	for m in free:
		if st.cards[m].type == prefer:
			return m
	if not free.is_empty():
		return free[0]
	for host_type in ["ev_routine", "account"]:
		var h := find(st, host_type)
		if h != -1:
			for c in stk(st, h).cards:
				if st._is_member(c):
					return c
	return -1


## 没被配置、也没叠在别的东西上的散卡
func loose(st, type: String) -> int:
	for cid in st.cards:
		if st.cards[cid].type != type:
			continue
		var ok := true
		for c in stk(st, cid).cards:
			if Defs.kind(st.cards[c].type) in HOST_KINDS:
				ok = false
		if ok:
			return cid
	return -1


func piles(st, type: String) -> Array:
	var out: Array = []
	for sid in st.stacks:
		var cnt: Dictionary = st._counts(st.stacks[sid])
		if cnt.size() == 1 and cnt.has(type):
			out.append(sid)
	return out


## 从纯牌摞底部取 k 张：返回要抓的那张卡
func pile_grab(st, type: String, k: int) -> int:
	for sid in piles(st, type):
		var cs: Array = st.stacks[sid].cards
		if cs.size() >= k:
			return cs[cs.size() - k]
	return -1


func link_of(st, a: int, b: int) -> Dictionary:
	for lid in st.links:
		var l: Dictionary = st.links[lid]
		if (l.a == a and l.b == b) or (l.a == b and l.b == a):
			return l
	return {}


func on_board(st, cid: int, slot: String) -> bool:
	if st.board_of(cid) != -1:
		return true
	place(st, stk(st, cid).cards[0], SLOT[slot])
	return false


func do_verify(st, a: int, b: int, practice: String) -> void:
	st.intent(1, "link", [a, b])
	var l := link_of(st, a, b)
	if l.is_empty() or l.state == "yes" or l.state == "no" or l.state == "run":
		return
	var who := -1
	for m in members(st):
		if verifying(st, m) or st._has_enemy(stk(st, m)):
			continue
		if practice == "" or st.cards[m].inside.has(practice):
			who = m
			break
	if who == -1:
		return
	solo(st, who)
	place(st, who, (st.card_center(a) + st.card_center(b)) * 0.5 - Vector2(40, 50))
	note(st, "核验 %s—%s" % [Defs.CARDS[st.cards[a].type].name, Defs.CARDS[st.cards[b].type].name])


func pay(st, target: int, k: int) -> bool:
	var c := pile_grab(st, "cash", k)
	if c == -1:
		return false
	onto(st, c, target)
	return true


func coop_host(st) -> int:
	for cid in st.cards:
		if st.cards[cid].inside.has("coop"):
			return cid
	return -1


func move_coop(st, target: int) -> void:
	var c := loose(st, "coop")
	if c != -1:
		onto(st, c, target)
		return
	var h := coop_host(st)
	if h != -1 and h != target and staffed(st, h):
		# 先把正在那边干活的人撤下来
		var m: int = st._agents_in(stk(st, h))[0]
		solo(st, m)
		place(st, m, st._free_spot(Vector2(1150, 1330)))
	elif h != -1 and h != target:
		st.intent(1, "eject", [h, st.cards[h].inside.find("coop")])
		st.intent(1, "move", pos_of(st, target))
		st.intent(1, "drop", null)
		note(st, "把合作协议挪到%s" % Defs.CARDS[st.cards[target].type].name)


func bot(st) -> void:
	for cid in st.cards.keys():
		if st.cards.has(cid) and Defs.is_pack(st.cards[cid].type):
			st.intent(1, "open", cid)
	if st.boards.is_empty():
		st.intent(1, "board", BOARD)

	# 一摞里挤了两名成员：把最下面那张拿开
	for sid in st.stacks.keys():
		var s: Dictionary = st.stacks[sid]
		if not st._has_enemy(s) and st._agents_in(s).size() >= 2:
			place(st, s.cards[s.cards.size() - 1], st._free_spot(Vector2(1150, 1330)))
			return

	# 同类资源并成一摞
	for t in ["cash", "serum", "reagent"]:
		var ps := piles(st, t)
		if ps.size() >= 2 and st.stacks[ps[0]].cards.size() + st.stacks[ps[1]].cards.size() <= Defs.STACK_MAX:
			place(st, st.stacks[ps[0]].cards[0], Vector2(st.stacks[ps[1]].x, st.stacks[ps[1]].y))

	# 配置装备与实践
	var ags := members(st, true)
	for t in ["finance", "terminal", "sidearm", "armor", "crossfire"]:
		var c := loose(st, t)
		if c == -1:
			continue
		var order: Array = ags.duplicate()
		if t == "armor":
			order.reverse()
		for a in order:
			if not st.cards[a].inside.has(t):
				onto(st, c, a)
				note(st, "配置%s" % Defs.CARDS[t].name)
				break

	# 雇人
	for cid in st.cards.keys():
		if Defs.kind(st.cards[cid].type) == "individual" and not st.cards[cid].own \
				and not Defs.CARDS[st.cards[cid].type].get("npc", false) and find(st, "agency") != -1:
			onto(st, cid, find(st, "agency"))
			note(st, "雇佣%s" % Defs.CARDS[st.cards[cid].type].name)

	# 有敌人：特工全上。守巢的长老要等人手和装备齐了再打
	var wages: int = 0 if harsh else members(st).size() * Defs.WAGE
	for cid in st.cards:
		if not Defs.is_enemy(st.cards[cid].type):
			continue
		var es: int = st.cards[cid].stack
		if Defs.CARDS[st.cards[cid].type].get("lair", false) and st._agents_in(st.stacks[es]).is_empty():
			var armed := 0
			for a in ags:
				if st.cards[a].inside.has("sidearm"):
					armed += 1
			if armed < ASSAULT_TEAM:
				continue
			note(st, "%d 人强攻巢穴" % ags.size())
		for a in ags:
			if st.cards[a].stack != es:
				solo(st, a)
				place(st, a, Vector2(st.stacks[es].x, st.stacks[es].y))
		return

	# 为最后一战扩充人手和军火
	if find(st, "ev_nest") != -1:
		var unarmed := 0
		for a in ags:
			if not st.cards[a].inside.has("sidearm"):
				unarmed += 1
		var want := ""
		if unarmed > 0 and loose(st, "sidearm") == -1 and count(st, "pack_arms") == 0:
			want = "pack_arms"
		elif ags.size() < ASSAULT_TEAM and count(st, "pack_recruit") == 0:
			want = "pack_recruit"
		if want != "" and count(st, "cash") >= Defs.PACKS[want].cost + wages:
			var c := pile_grab(st, "cash", Defs.PACKS[want].cost)
			if c != -1:
				place(st, c, Defs.PACK_ZONES[want].position + Vector2(20, 10))
				note(st, "买%s" % Defs.CARDS[want].name)
				return

	# 序章：接头 -> 授权 -> 提款 -> 研读记录
	var account := find(st, "account")
	var stranger := find(st, "stranger")
	if account == -1:
		if stranger != -1 and not staffed(st, stranger):
			send(st, get_worker(st), stranger)
			note(st, "接头")
		return
	var company := find(st, "company")
	var auth := loose(st, "auth")
	if auth != -1:
		onto(st, auth, account)
	var transfer := find(st, "transfer")
	if company == -1:
		if transfer != -1 and not staffed(st, transfer):
			var w := get_worker(st)
			if w != -1:
				send(st, w, transfer)
				note(st, "研读转账记录")
	else:
		# 主线一：查账，再查那个男人是谁
		if not st.fact("account", "company"):
			if on_board(st, account, "account") and on_board(st, company, "company") \
					and on_board(st, transfer, "transfer"):
				do_verify(st, account, company, "finance")
		elif stranger != -1:
			if on_board(st, stranger, "stranger") and on_board(st, company, "company") \
					and on_board(st, transfer, "transfer"):
				do_verify(st, stranger, company, "")
	var informant := find(st, "informant")
	if informant != -1 and not st.flags.has("refer") and not staffed(st, informant):
		var w := get_worker(st)
		if w != -1:
			send(st, w, informant)
			note(st, "请线人引荐")
	if company == -1:
		withdraw_or_watch(st)
		return

	# 建立或续签合作
	if st.known.has("company") and (not st.coop_done or st.coop_uses <= 0):
		if pay(st, company, Defs.COOP.cost):
			note(st, "向白鹭生物付合作费")

	# 主线二：顺着交接单找到工坊并证实归属
	var waybill := find(st, "waybill")
	var plant := find(st, "plant")
	if waybill != -1 and plant == -1:
		if on_board(st, waybill, "waybill") and not staffed(st, waybill):
			var w := get_worker(st)
			if w != -1:
				send(st, w, waybill)
				note(st, "追查交接单")
	if plant != -1 and not st.fact("company", "plant"):
		if on_board(st, plant, "plant") and on_board(st, waybill, "waybill") and on_board(st, company, "company"):
			do_verify(st, company, plant, "")
	if plant != -1 and st.fact("company", "plant") and st.board_of(plant) != -1:
		place(st, stk(st, plant).cards[0], PLANT_POS)
	var lab := find(st, "lab")
	if lab != -1 and st.board_of(lab) != -1:
		place(st, stk(st, lab).cards[0], LAB_POS)

	# 协议放哪：能做检验时先给实验室，否则给工坊
	var lab_ready: bool = lab != -1 and find(st, "ev_sample") != -1 and find(st, "report") == -1 \
		and (find(st, "analyzer") != -1 or st.cards[lab].inside.has("analyzer"))
	var plant_ok: bool = plant != -1 and st.fact("company", "plant") and st.board_of(plant) == -1
	if lab_ready:
		if not st.cards[lab].inside.has("coop"):
			move_coop(st, lab)
		for t in ["analyzer", "assay"]:
			var c := loose(st, t)
			if c != -1:
				onto(st, c, lab)
		var sample := find(st, "sample")
		if st.cards[sample].stack != st.cards[lab].stack:
			onto(st, stk(st, sample).cards[stk(st, sample).cards.find(sample)], lab)
		elif st.cards[lab].inside.size() == 3 and st.coop_uses > 0 and not staffed(st, lab):
			var w := get_worker(st, "researcher")
			if w != -1:
				send(st, w, lab)
				note(st, "检验样本")
	elif plant_ok and not st.cards[plant].inside.has("coop"):
		move_coop(st, plant)

	var report := find(st, "report")
	if report != -1 and find(st, "ev_sample") != -1:
		onto(st, report, find(st, "ev_sample"))
		note(st, "出示检测报告")

	# 生产与交付
	var order := find(st, "ev_order")
	if order == -1:
		order = find(st, "ev_order2")
	if order != -1 and plant_ok and st.cards[plant].inside.has("coop") and not lab_ready:
		var sg := pile_grab(st, "serum", 2)
		if sg != -1:
			onto(st, sg, order)
			note(st, "交付血清")
		var in_plant: int = st._counts(stk(st, plant)).get("reagent", 0)
		var lr := loose(st, "reagent")
		if lr != -1:
			onto(st, stk(st, lr).cards[0], plant)
		elif in_plant == 0 and count(st, "pack_supply") == 0:
			var c := pile_grab(st, "cash", Defs.PACKS["pack_supply"].cost)
			# 原料是回本最快的投入，不为它留薪水；招人和买军火才留
			if c != -1:
				place(st, c, Defs.PACK_ZONES["pack_supply"].position + Vector2(20, 10))
				note(st, "买物资箱")
		if in_plant > 0 and st.coop_uses > 0 and not staffed(st, plant):
			var w := get_worker(st)
			if w != -1:
				send(st, w, plant)
				note(st, "生产血清")

	withdraw_or_watch(st)


## 剩下的人：提款、盯梢
func withdraw_or_watch(st) -> void:
	for host_type in ["account", "ev_routine"]:
		var h := find(st, host_type)
		if h == -1 or staffed(st, h):
			continue
		if host_type == "account" and (st.cards[h].uses <= 0 or not st.cards[h].inside.has("auth")):
			continue
		for m in members(st):
			if is_free(st, m):
				send(st, m, h)
				break


func play(seed_value: int, verbose: bool) -> Dictionary:
	var st = TableState.new()
	st.rng.seed = seed_value
	if harsh:
		# 相当于老规则下的困难开局：手里没有现金，合作费已经付掉，只剩 1 张
		st.skip_tutorial()
		var spare := 1
		for cid in st.cards.keys():
			if st.cards[cid].type == "cash":
				if spare > 0:
					spare -= 1
				else:
					st._remove_card(cid)
		st.cards[find(st, "account")].uses = 0
	events.clear()
	var debt := 0
	var seen := {}
	var last_moon := 1
	var acc := 0.0
	var max_moon := 40 if harsh else 16
	while st.result == "" and st.moon <= max_moon and st.elapsed < Defs.MOON_SECONDS * (max_moon + 4):
		st.tick(0.1)
		acc += 0.1
		if st.result == "" and acc >= 0.5:
			acc = 0.0
			bot(st)
		for cid in st.cards:
			if not seen.has(cid) and st.cards[cid].type in Defs.DEBT_ENEMIES:
				seen[cid] = true
				debt += 1
		if st.moon != last_moon:
			last_moon = st.moon
			if verbose:
				print("  进入第 %d 月：成员 %d  实力 %d  已查明关系 %d  现金 %d  账户余额 %d  合作次数 %d  桌上 %d 张卡" % [
					st.moon, members(st).size(), st.power(), st.facts.size(), count(st, "cash"),
					st.cards[find(st, "account")].uses, st.coop_uses, st.cards.size()])
	if verbose or st.result != "won":
		print("  动作：" + "，".join(events.slice(0, 40)))
		print("  最后几条日志：" + " | ".join(st.log))
		if st.result != "won":
			var whys: Array = []
			for sid in st.stacks:
				if st.stacks[sid].why != "":
					whys.append(st.stacks[sid].why)
			var evs: Array = []
			for cid in st.cards:
				if Defs.kind(st.cards[cid].type) == "event":
					evs.append(Defs.CARDS[st.cards[cid].type].name)
			print("  卡住时的事态：%s  牌摞提示：%s" % ["、".join(evs), "、".join(whys)])
	return {"result": st.result, "moon": st.moon, "time": st.elapsed, "members": members(st).size(),
		"power": st.power(), "debt": debt}


func _init() -> void:
	var bad := 0
	for mode in [false, true]:
		harsh = mode
		var n := HARSH_SEEDS if harsh else SEEDS
		print("==== %s ====" % ("困难开局（跳过引导，只剩 1 张现金，账户是空的）" if harsh else "正常开局"))
		var wins := 0
		for i in range(1, n + 1):
			if i == 1:
				print("种子 1 的详细过程：")
			var r := play(i, i == 1)
			var label: String = {"won": "通关", "lost": "失败", "": "超时"}[r.result]
			print("种子 %2d：%s  第 %d 月  用时 %.0f 秒  成员 %d  实力 %d  欠薪上门 %d 次" % [
				i, label, r.moon, r.time, r.members, r.power, r.debt])
			if r.result == "won":
				wins += 1
		print("RESULT: %d / %d 通关" % [wins, n])
		bad += n - wins
	quit(0 if bad == 0 else 1)
