extends "res://core/ops/module.gd"
## 经济：建设、生产、买卖、订单、招募、提款，全部是同一条规则——
##
##   一张“场所”卡 + 叠在它身上的投入（+ 一名干活的特工）→ 过一段时间 → 产出。
##
## 场所 = 带 host 标签的卡。它能做的活（job）有两个来源：
##   1. recipes.json 里 at 等于它这种卡的配方（设施、账户）；
##   2. 这张卡自己身上带的 jobs（工地、报价、订单、人选——每张的价码不一样）。
## 配方写 at（哪一种卡）或 tag（带这个标签的卡都能做）。
## 投入的键写卡的种类，或者 "#标签"（带这个标签的任何卡）。
## 一个活的写法：{id, in{卡: 张数}, worker: 要哪项属性（不写 = 不用人，"*" = 谁都行）, min: 属性至少多少（不写 = 1）,
##   method: 干活的人要会哪种方法, crew: 要几个做得了的人在场（不写 = 1）, time, out{卡: 张数},
##   need{卡: 张数}（要在场，但不消耗：凭证、钥匙这一类）,
##   special{名字: 数}（做完发一个 "job:名字" 事件，由别的系统接）, charge, keep, once}
##
## 缺东西就不允许行动：场所只收它的活用得上的卡，别的卡叠不上去；
## 投入不齐时什么都不发生，要什么写在卡面和右上角的说明里，叠之前就看得见。

var work := {}        # 牌摞 -> {job, t, total, worker}
var cycle_t := 0.0    # 这个周期过了多久
var market_t := 0.0
var done_once := {}   # 只能做一次的活
var found := {}       # 试出来的做法（recipes 里 hidden 的那些：不列在场所上，叠对了才知道）


func reset() -> void:
	work = {}
	cycle_t = 0.0
	market_t = 0.0
	done_once = {}
	found = {}


func dump() -> Dictionary:
	return {"cycle_t": cycle_t, "market_t": market_t, "done_once": done_once, "found": found, "arrears": arrears}


func restore(d: Dictionary) -> void:
	work = {}
	cycle_t = d.get("cycle_t", 0.0)
	market_t = d.get("market_t", 0.0)
	done_once = d.get("done_once", {})
	found = d.get("found", {})
	arrears = int(d.get("arrears", 0))


# ---------------------------------------------------------------- 场所和它的活

func is_host(cid: int) -> bool:
	return Catalog.tagged(st.cards[cid].type, "host")


func host_of(card_ids: Array) -> int:
	for cid in card_ids:
		if is_host(cid):
			return cid
	return -1


## 外面借来的设施，超出全队能挂名的数量就用不了
func dormant(cid: int) -> bool:
	var c: Dictionary = st.cards[cid]
	if c.get("off", 0.0) > st.elapsed:
		return true
	if not Catalog.tagged(c.type, "lent"):
		return false
	var lent: Array = cards_of("lent")
	lent.sort()
	return lent.find(cid) >= st.sys.agents.covers()


## 这张场所卡现在能做的活，按优先顺序
func jobs_of(cid: int) -> Array:
	var c: Dictionary = st.cards[cid]
	if c.has("jobs"):
		return c.jobs
	var out: Array = []
	for rid in Db.ids("recipes"):
		var r: Dictionary = Db.row("recipes", rid)
		if not (r.get("at", "") == c.type or (r.has("tag") and Catalog.tagged(c.type, r.tag))) or (r.has("feat") and not feat(r.feat)) or (r.get("once", false) and done_once.has(rid)):
			continue
		out.append(r)
	return out


## 还没试出来的做法
func secret(job: Dictionary) -> bool:
	return job.get("hidden", false) and not found.has(job.get("id", ""))


## key 是卡的种类，或者 "#标签"
static func _is(type: String, key: String) -> bool:
	return type == key or (key.begins_with("#") and Catalog.tagged(type, key.substr(1)))


func _count(sid: int, host: int, key: String) -> int:
	var n := 0
	for cid in st.stacks[sid].cards:
		if cid != host and _is(st.cards[cid].type, key):
			n += 1
	return n


func _key_name(key: String) -> String:
	return "@tag." + key.substr(1) if key.begins_with("#") else Catalog.card(key).name


func _is_worker(cid: int) -> bool:
	var c: Dictionary = st.cards[cid]
	return c.type == "agent" and c.own and c.has("agent") and not st.sys.agents.blocked(cid) \
		and not st.links.values().any(func(l): return l.state == "run" and l.a == cid)


## 这一摞现在在做哪个活：投入齐了的里面用料最多的那个（并列取表里靠前的）。返回 [活, 干活的人]；没有则 []。
## 这样“器材 4 + 现金 2”做的是步枪，不会被只要“器材 2 + 现金 1”的手枪抢走。
func _pick(sid: int) -> Array:
	var s: Dictionary = st.stacks[sid]
	var host := host_of(s.cards)
	if host == -1 or s.holder != 0 or dormant(host):
		return []
	var out: Array = []
	var most := -1
	for job in jobs_of(host):
		var ok := true
		var size := 0
		for t in job.get("in", {}):
			ok = ok and _count(sid, host, t) >= int(job["in"][t])
			size += int(job["in"][t])
		for t in job.get("need", {}):
			ok = ok and _count(sid, host, t) >= int(job.need[t])
			size += int(job.need[t])
		if not ok or size <= most or _full_blocks(host, job):
			continue
		var best := -1
		if job.has("worker"):
			var best_s := 0.0
			for cid in s.cards:
				if _is_worker(cid) and st.sys.agents.can_do(cid, job) and st.sys.agents.skill(cid, job.worker) > best_s:
					best_s = st.sys.agents.skill(cid, job.worker)
					best = cid
			if best == -1:
				continue
			if s.cards.filter(func(cid): return _is_worker(cid) and st.sys.agents.can_do(cid, job)).size() < int(job.get("crew", 1)):
				continue          # 这件事要不止一个做得了的人
		if not st.order.all(func(m): return m.job_ok(job, sid)):
			continue
		most = size
		out = [job, best]
	return out


func working(cid: int) -> bool:
	for sid in work:
		if work[sid].worker == cid:
			return true
	return false


func progress(sid: int) -> float:
	if not work.has(sid) or work[sid].total <= 0.0:
		return -1.0
	return clampf(work[sid].t / work[sid].total, 0.0, 1.0)


func _scan(sid: int, dt: float) -> void:
	var p := _pick(sid)
	if p.is_empty():
		work.erase(sid)
		return
	var job: Dictionary = p[0]
	var w: Dictionary = work.get(sid, {})
	if w.is_empty() or w.job != job.id or w.worker != p[1]:
		var total := float(job.get("time", 0.0))
		if p[1] != -1:
			total /= st.sys.agents.skill(p[1], job.worker)
		w = {"job": job.id, "t": 0.0, "total": total, "worker": p[1]}
		work[sid] = w
		_people_on_top(sid)
	w.t += dt
	if w.t >= w.total:
		work.erase(sid)
		_complete(sid, job, p[1])


func tick(dt: float) -> void:
	full = store_used() >= store_cap()
	for sid in work.keys():
		if not st.stacks.has(sid):
			work.erase(sid)
	for sid in st.stacks.keys():
		if st.stacks.has(sid) and host_of(st.stacks[sid].cards) != -1:
			_scan(sid, dt)
	_expire()
	_extend()
	if feat("market"):
		market_t -= dt
		if market_t <= 0.0:
			market_t = Db.num("offer_life") * 0.5
			_stock()
	if feat("upkeep"):
		cycle_t += dt
		if cycle_t >= Db.num("cycle"):
			cycle_t = 0.0
			_settle()


func _complete(sid: int, job: Dictionary, worker: int) -> void:
	var s: Dictionary = st.stacks[sid]
	var host := host_of(s.cards)
	var hc: Dictionary = st.cards[host]
	var at: Vector2 = st.card_pos(host)
	var spent: Array = []
	for t in job.get("in", {}):
		var n: int = int(job["in"][t])
		for cid in s.cards.duplicate():
			if n > 0 and cid != host and _is(st.cards[cid].type, t):
				n -= 1
				spent.append(cid)
				st._remove_card(cid)
	st._fx_cards("in", spent, at)
	if job.get("once", false):
		done_once[job.id] = true
	if secret(job):
		found[job.id] = true
		st.say(Loc.msg("log.discover", [job_name(job)]))
		st._fx("link", at, at, "")
		st.emit("discover", {"id": job.id})
		st.emit("seen", {"id": "recipe:" + str(job.id)})
	for t in job.get("out", {}):
		var n: int = int(job.out[t])
		if t == "cash" and hc.type == "contract":
			n += int(st.sys.agents.team("payout"))
		if t == "cash" and job.get("taint", false) and feat("launder"):      # 从别人账上拿的钱，有的被记了号：要先洗
			var hot := 0
			for i in n:
				if st.rng.randf() < Db.num("taint_rate"):
					hot += 1
			if hot > 0:
				give("hot_cash", hot, at + Vector2(2.0 * (Defs.CARD_W + 16.0), 0), at)
				st.emit("made:hot_cash", {"n": hot})
				st.emit("seen", {"id": "card:hot_cash"})
				n -= hot
				if n <= 0:
					continue
		give(t, n, at + Vector2(Defs.CARD_W + 16.0, 0), at)
		st.emit("made:" + t, {"n": n})
		st.emit("seen", {"id": "card:" + t})
	for k in job.get("special", {}):
		if k == "build":
			var fid: String = hc.builds
			hc.type = fid
			hc.name = Catalog.card(fid).name
			hc.erase("jobs")
			hc.erase("builds")
			st.say(Loc.msg("log.built", [hc.name]))
			st._fx("link", st.card_center(host), st.card_center(host), "")
			st.emit("build", {"type": fid})
			st.emit("seen", {"id": "card:" + fid})
		else:
			st.emit("job:" + k, {"host": host, "worker": worker, "n": job.special[k], "job": job})
	match hc.type:
		"contract":
			st.say(Loc.msg("log.contract", [hc.name]))
			st.emit("contract", {})
		"offer":
			st.emit("buy", {})
		"incident", "trouble":
			st.emit("handled", {"id": hc.get("eid", "")})
	st.emit("did:" + str(job.id), {})          # 每一种活各做了几次：量化用（战役机器人的报告）
	if job.has("worker"):
		st.emit("produce", {"job": job.id, "worker": worker, "attr": job.worker})
	if job.has("charge") and st.cards.has(host):
		hc.charges = hc.get("charges", 1) - int(job.charge)
		if hc.charges <= 0:
			st.sys.threat._eject_agents(host)      # 东家没了：剩下的卡各自散开，不粘成一摞
			st._remove_card(host)
	elif st.cards.has(host) and Catalog.tagged(hc.type, "deal") and not job.get("keep", false):
		st.sys.threat._eject_agents(host)
		st._remove_card(host)


# ---------------------------------------------------------------- 什么能叠到场所上

func _wanted(host: int) -> Dictionary:
	var out := {"worker": false}
	for job in jobs_of(host):
		for t in job.get("in", {}):
			out[t] = true
		for t in job.get("need", {}):
			out[t] = true
		out.worker = out.worker or job.has("worker")
	return out


func accepts(cids: Array, target: int) -> int:
	var all: Array = st.stacks[target].cards + cids
	var hosts: Array = all.filter(func(cid): return is_host(cid))
	if hosts.is_empty():
		return 0
	if hosts.any(func(cid): return Catalog.tagged(st.cards[cid].type, "sortie")):
		return 0            # 行动、目标这些卡归冲突系统管
	if hosts.size() > 1:
		return -1
	var host: int = hosts[0]
	var want := _wanted(host)
	for cid in all:
		if cid == host:
			continue
		var c: Dictionary = st.cards[cid]
		if c.type == "agent" and c.own:
			if not want.worker:
				return -1
		elif not want.keys().any(func(k): return _is(c.type, k)):
			return -1
	return 1


func on_stack(sid: int, _cids: Array) -> void:
	if st.stacks.has(sid) and host_of(st.stacks[sid].cards) != -1:
		_scan(sid, 0.0)       # 不花时间的买卖当场成交


# ---------------------------------------------------------------- 工地、借来的设施

## 能扩建的设施（仓库、厂房）：到了章数图纸就出现；能有几处跟着章数涨，每两章多一处。
func extend_limit(fid: String) -> int:
	var from: int = int(Db.val("extend_from", {}).get(fid, 99))
	var rank: int = st.sys.campaign.rank()
	return 0 if rank < from else 1 + (rank - from) / 2


func _extend() -> void:
	for fid in Db.val("extend_from", {}):
		if fid == "id" or cards_of_type(fid) >= extend_limit(fid):
			continue
		if st.cards.values().any(func(c): return c.type == "plan" and c.get("builds", "") == fid):
			continue
		spawn_plan(fid, home())


func cards_of_type(type: String) -> int:
	return st.cards.values().filter(func(c): return c.type == type).size()


func spawn_plan(fid: String, at: Vector2) -> int:
	var cid: int = give("plan", 1, at)[0]
	var c: Dictionary = st.cards[cid]
	c.builds = fid
	c.name = Loc.msg("card.plan.title", [Catalog.card(fid).name])
	var cost: Dictionary = Db.val("plan_cost", {}).get(fid, {"cash": 3}).duplicate()
	if Catalog.tagged(fid, "extend"):      # 每多一处，贵一截，有顶
		cost.cash = mini(int(cost.cash) + int(Db.num("extend_step")) * cards_of_type(fid), int(Db.num("extend_max")))
	c.jobs = [{"id": "build", "in": cost, "worker": "tech",
		"time": Db.num("plan_time"), "out": {}, "special": {"build": 1}, "keep": true}]
	return cid


func on_event(ev: String, d: Dictionary) -> void:
	match ev:
		"access":
			if not feat("rights"):
				return
			var org: Dictionary = st.world.objs[d.org]
			for fid in cards_of("lent"):
				if st.cards[fid].get("org", -1) == d.org:
					return
			for type in Db.cards_tagged("lent"):
				if Db.row("cards", type).get("from", "") == org.sub:
					var cid: int = give(type, 1, home())[0]
					st.cards[cid].org = d.org
					st.cards[cid].name = Loc.msg("card.lent.title", [org.name, "@card.%s.name" % type])
					st.say(Loc.msg("log.lent", [org.name, "@card.%s.name" % type]))
					st.emit("seen", {"id": "card:" + type})
		"theater":
			for cid in cards_of("lent"):      # 换了行动区，那边的带不走
				st.say(Loc.msg("log.lent_gone", [st.cards[cid].name]))
				st._remove_card(cid)
		"case":
			var bonus := int(st.sys.agents.team("dividend"))
			if bonus > 0 and not st.allies.is_empty():
				give("cash", bonus, d.at)
			if feat("intel") and cards_of("intel").size() < int(Db.num("intel_cap")):      # 手上压着太多就不再往回带
				give("intel", int(Db.num("case_intel")) + int(st.sys.agents.team("intel")), d.at)
		"feature":
			if d.id == "market":
				market_t = 0.0


# ---------------------------------------------------------------- 市场：报价和订单

func _expire() -> void:
	for cid in cards_of("offer") + cards_of("contract"):
		var c: Dictionary = st.cards[cid]
		var s: Dictionary = st.stacks[c.stack]
		if c.get("until", INF) < st.elapsed and s.holder == 0 and s.cards.size() == 1:
			st._remove_card(cid)


func _draw_offer(type: String, skip: Dictionary) -> String:
	var ord: int = st.sys.campaign.rank()
	var pool: Array = []
	for id in Db.ids("offers"):
		var o: Dictionary = Db.row("offers", id)
		if o.type != type or ord < int(o.get("min", 0)) or skip.has(id):
			continue
		if type == "contract" and not o.wants.keys().all(func(t): return _makeable(t)):
			continue
		for k in int(o.get("w", 1)):
			pool.append(id)
	return "" if pool.is_empty() else pool[st.rng.randi_range(0, pool.size() - 1)]


## 现在有没有一个解锁了的配方能做出这种卡（订单不要现在做不出来的东西）
func _makeable(type: String) -> bool:
	if not cards_of(type).is_empty():
		return true
	for rid in Db.ids("recipes"):
		var r: Dictionary = Db.row("recipes", rid)
		if r.get("out", {}).has(type) and (not r.has("feat") or feat(r.feat)) and r.has("at") and not Catalog.tagged(r.at, "lent") \
				and not cards_of(r.at).is_empty():
			return true
	return false


## 同时摆着几张订单：起步一张，每一处接得了生意的设施（卡表里写着 contracts）多一张。
func contract_cap() -> int:
	var n: int = int(Db.num("contract_slots")) + int(st.sys.growth.perks.get("orders", 0))
	for cid in st.cards:
		if st.cards[cid].own and not st.cards[cid].has("agent"):
			n += int(Catalog.card(st.cards[cid].type).get("contracts", 0))
	return mini(n, int(Db.num("contract_max")))


func _stock() -> void:
	var have := {}
	for cid in cards_of("offer") + cards_of("contract"):
		have[st.cards[cid].get("oid", "")] = true
	var r := zone("market")
	while cards_of("offer").size() < int(Db.num("market_slots")):
		var id := _draw_offer("sell", have)
		if id == "":
			break
		have[id] = true
		var o: Dictionary = Db.row("offers", id)
		var cid: int = give("offer", 1, spot_in(r))[0]
		var c: Dictionary = st.cards[cid]
		var n: int = int(o.get("n", 1))
		c.oid = id
		c.sells = o.card
		c.name = Catalog.card(o.card).name if n == 1 else Loc.msg("+", [Catalog.card(o.card).name, "×%d" % n])
		c.jobs = [{"id": "buy", "in": {"cash": maxi(1, int(o.price) + int(st.sys.agents.team("market")))}, "time": 0.0, "out": {o.card: n}}]
		c.until = st.elapsed + Db.num("offer_life")
	while cards_of("contract").size() < contract_cap():
		var id := _draw_offer("contract", have)
		if id == "":
			break
		have[id] = true
		var o: Dictionary = Db.row("offers", id)
		var cid: int = give("contract", 1, spot_in(Rect2(r.position + Vector2(0, Defs.CARD_H + 50.0), r.size - Vector2(0, Defs.CARD_H + 50.0))))[0]
		var c: Dictionary = st.cards[cid]
		c.oid = id
		c.name = "@card.contract.name"
		c.jobs = [{"id": "deliver", "in": o.wants, "time": 0.0, "out": o.pay}]
		c.until = st.elapsed + Db.num("offer_life") * 2.0


## 一个限时的便宜货：比平时少一枚现金，只等一半的时间。没有可卖的返回 false。
func special_offer() -> bool:
	var have := {}
	for cid in cards_of("offer"):
		have[st.cards[cid].get("oid", "")] = true
	var id := _draw_offer("sell", have)
	if id == "":
		return false
	var o: Dictionary = Db.row("offers", id)
	var cid: int = give("offer", 1, spot_in(zone("market")))[0]
	var c: Dictionary = st.cards[cid]
	var n: int = int(o.get("n", 1)) + 1
	c.oid = id
	c.sells = o.card
	c.name = Loc.msg("+", [Catalog.card(o.card).name, "×%d" % n])
	c.jobs = [{"id": "buy", "in": {"cash": maxi(1, int(o.price))}, "time": 0.0, "out": {o.card: n}}]
	c.until = st.elapsed + Db.num("offer_life") * 0.5
	st._fx("link", st.card_center(cid), st.card_center(cid), "")
	return true


# ---------------------------------------------------------------- 周期：薪水和维持

var arrears := 0          # 上次没发出去的薪水：这次一起补

func due() -> int:
	var n: int = st.sys.agents.payroll() + arrears
	for cid in cards_of("base"):
		n += int(Catalog.card(st.cards[cid].type).get("upkeep", 0))
	return n


# ---------------------------------------------------------------- 上限：库存

## 算进库存的卡：消耗品（现金不算）和没配在人身上的装备。
func stored(type: String) -> bool:
	if type == "cash" or not Catalog.is_ops(type):
		return false
	return Catalog.life(type) == "use" or Catalog.kind(type) == "equipment"


func store_used() -> int:
	var n := 0
	for cid in st.cards:
		if stored(st.cards[cid].type):
			n += 1
	return n


## 放得下多少：底数，加上你名下每处设施（自己的和借来的）写明的 store。
func store_cap() -> int:
	var n: int = int(Db.num("store_base")) + int(st.sys.growth.perks.get("store", 0))
	for cid in cards_of("base") + cards_of("lent"):
		n += int(Catalog.card(st.cards[cid].type).get("store", 0))
	return n


## 库存满了没有：满了以后，你自己的设施不再做会让库存变多的东西。不替你卖：卖什么由你挑（变卖窗口）。
var full := false

func _full_blocks(host: int, job: Dictionary) -> bool:
	if not full or not Catalog.tagged(st.cards[host].type, "base"):
		return false
	var net := 0
	for t in job.get("out", {}):
		if stored(str(t)):
			net += int(job.out[t])
	for t in job.get("in", {}):
		if stored(str(t)):
			net -= int(job["in"][t])
	return net > 0


## 周期结算：库存满了只提醒一声。
func _warn_full() -> void:
	if store_used() >= store_cap():
		st.say(Loc.msg("log.store_full", [store_used(), store_cap()]))
		st.emit("overflow", {"n": store_used() - store_cap()})


## 有人走：最贵的先走，走到 short 这个数为止。发薪不用它（付不出不走人）；拖着不管的事端、被策反才会。
func _walk_out(short: int) -> void:
	var ag = st.sys.agents
	while short > 0:
		var pool: Array = ag.roster().filter(func(a): return not ag.profile(a).get("held", false))
		if pool.is_empty():
			break
		var who: int = pool[0]
		for a in pool:
			if ag.wage(a) > ag.wage(who):
				who = a
		short -= maxi(1, ag.wage(who))
		ag.leave(who)


## 付不出：没有人走。欠的数记着，下次发薪一起补；没领到钱的人（最贵的先，凑够欠的数）这阵子不干活；
## 欠薪的事传出去，暴露涨一截，找上门的人要占你的人手去应付。
func _unpaid(short: int) -> void:
	var ag = st.sys.agents
	st.sys.threat.add_heat(float(short) * Db.num("unpaid_heat"))
	var pool: Array = ag.roster().filter(func(a): return not ag.profile(a).get("held", false))
	pool.sort_custom(func(a, b): return ag.wage(a) > ag.wage(b))
	var left: int = short
	for who in pool:
		if left <= 0:
			break
		left -= maxi(1, ag.wage(who))
		ag.strike(who, Db.num("unpaid_strike"))


## 开工时把人排到一摞的最上面：之后拖人走，只带走人，不会连着钥匙、材料一起拖走。
func _people_on_top(sid: int) -> void:
	var s: Dictionary = st.stacks[sid]
	var people: Array = s.cards.filter(func(cid): return st.cards[cid].type == "agent" and st.cards[cid].get("own", false))
	if people.is_empty():
		return
	s.cards = s.cards.filter(func(cid): return not people.has(cid)) + people


func _settle() -> void:
	_warn_full()
	if st.sys.campaign.count("cycle") == 0:      # 头一次不收
		st.say("@log.cycle_free")
		st.emit("cycle", {})
		st.emit("payday", {})
		return
	var need := due()
	var money: Array = st.cards.keys().filter(func(cid): return st.cards[cid].type == "cash")
	var paid: int = mini(need, money.size())
	for i in paid:
		st._remove_card(money[i])
	if paid < need:
		st.say(Loc.msg("log.cycle_short", [paid, need]))
		st.emit("unpaid", {})
		arrears = need - paid
		_unpaid(need - paid)
	else:
		arrears = 0
		st.say(Loc.msg("log.cycle_paid", [need]))
	st.emit("cycle", {})
	if paid >= need:
		st.emit("payday", {})


func debug(cmd: String, arg: Variant) -> void:
	match cmd:
		"finish":
			for sid in work.keys():
				if work.has(sid):
					work[sid].t = work[sid].total
			tick(0.0)
		"cycle":
			cycle_t = Db.num("cycle")
		"give":
			if arg is Array and arg.size() == 2 and (Catalog.has(str(arg[0]))):
				give(str(arg[0]), int(arg[1]), home())
		"stock":
			market_t = 0.0


# ---------------------------------------------------------------- 同步

## 一个活要什么：例 “器材×2 现金×1 + 人”
func needs_msg(job: Dictionary) -> String:
	var parts: Array = []
	for t in job.get("in", {}):      # 一样一行，卡上才放得下
		if not parts.is_empty():
			parts.append("\n")
		parts.append(_key_name(t))
		parts.append("×%d" % int(job["in"][t]))
	for t in job.get("need", {}):    # 要在场、不消耗的
		if not parts.is_empty():
			parts.append("\n")
		parts.append(_key_name(t))
		parts.append("@ui.kept")
	if job.has("worker"):
		parts.append("\n+ " if not parts.is_empty() else "")
		parts.append("@method.%s.name" % job.method if job.has("method") else "@skill.%s" % job.worker)
		if int(job.get("min", 1)) > 1:
			parts.append(" %d" % int(job.min))
		if int(job.get("crew", 1)) > 1:
			parts.append(" ×%d" % int(job.crew))
	return Loc.msg("+", parts)


func gives_msg(job: Dictionary) -> String:
	var parts: Array = []
	for t in job.get("out", {}):
		if not parts.is_empty():
			parts.append(" ")
		parts.append(Catalog.card(t).name)
		if int(job.out[t]) > 1:
			parts.append("×%d" % int(job.out[t]))
	for k in job.get("special", {}):
		if not parts.is_empty():
			parts.append(" ")
		parts.append(Loc.msg("special." + k, [job.special[k]]))
	return Loc.msg("+", parts)


func job_name(job: Dictionary) -> String:
	return "@recipe.%s.name" % job.id


func note(cid: int) -> Variant:
	if not is_host(cid) or Catalog.tagged(st.cards[cid].type, "sortie") or st.cards[cid].has("agent"):
		return null
	var c: Dictionary = st.cards[cid]
	if dormant(cid):
		return "@note.off" if c.get("off", 0.0) > st.elapsed else "@note.no_cover"
	var w: Dictionary = work.get(c.stack, {})
	var jobs := jobs_of(cid)
	if not w.is_empty():
		for job in jobs:
			if job.id == w.job:
				# 在做哪一件、做完得什么，两样都写：同一处场所里的活不能看着一个样
				return Loc.msg("note.doing_job", [job_name(job)]) + ("\n" + gives_msg(job) if not job.get("out", {}).is_empty() or job.has("special") else "")
	if jobs.is_empty():
		return ""
	var tail := _countdown(c)
	if tail != "":
		tail = "\n" + tail
	if Catalog.tagged(c.type, "incident") or Catalog.tagged(c.type, "ways"):          # 一件事可以有不止一种办法：一种一行
		var lines: Array = []
		for j in jobs:
			if not lines.is_empty():
				lines.append_array(["\n", "@ui.or", "\n"])
			lines.append(needs_msg(j))
			if not j.get("out", {}).is_empty() or j.has("special"):
				lines.append_array([" → ", gives_msg(j)])
		return "%s%s" % [Loc.msg("+", lines), tail]
	if Catalog.tagged(c.type, "deal"):
		var job: Dictionary = jobs[0]
		if c.type == "contract":
			return "%s\n%s%s" % [needs_msg(job), Loc.msg("+", ["@ui.gives", " ", gives_msg(job)]), tail]
		return "%s%s" % [needs_msg(job), tail]
	return Loc.msg("note.jobs", [jobs.filter(func(j): return not secret(j)).size()]) + tail


## 一个活要的东西画成图标：两样一行，最后是要哪类本事的人
func _need_rows(job: Dictionary) -> Array:
	var items: Array = []
	for t in job.get("in", {}):
		items.append(["tag." + t.substr(1) if t.begins_with("#") else t, int(job["in"][t])])
	for t in job.get("need", {}):          # 要在场的：方法卡画成教材
		items.append(["lesson" if str(t).begins_with(Catalog.LESSON) else t, ""])
	if job.has("worker"):
		items.append(["skill.%s" % job.worker, int(job.min) if int(job.get("min", 1)) > 1 else ""])
	var out: Array = []
	for i in range(0, items.size(), 2):
		out.append(items.slice(i, i + 2))
	return out


func _give_row(job: Dictionary) -> Array:
	var out: Array = [["arrow", ""]]
	for t in job.get("out", {}):
		out.append([t, int(job.out[t]) if int(job.out[t]) > 1 else ""])
	for k in job.get("special", {}):
		out.append(["special." + k, ""])
	return out


func _countdown(c: Dictionary) -> String:
	if c.has("until"):
		return Loc.msg("note.left", [int(maxf(0.0, c.until - st.elapsed))])
	return Loc.msg("note.charges", [c.charges]) if c.has("charges") else ""


func face(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if not is_host(cid) or Catalog.tagged(c.type, "sortie") or c.has("agent"):
		return null
	var pic: String = c.get("pic", c.get("sells", c.get("builds", c.type)))      # 报价画卖的东西，工地画要建的设施
	if dormant(cid):
		return [pic, "", [[["off" if c.get("off", 0.0) > st.elapsed else "no_cover", ""]]]]
	var w: Dictionary = work.get(c.stack, {})
	var jobs := jobs_of(cid)
	var rows: Array = []
	if not w.is_empty():
		for job in jobs:
			if job.id == w.job:
				return [pic, "", [_give_row(job)]]
	if not jobs.is_empty() and Catalog.tagged(c.type, "deal"):
		rows = _need_rows(jobs[0])
		if c.type == "contract" or (Catalog.tagged(c.type, "incident") and (not jobs[0].get("out", {}).is_empty() or jobs[0].has("special"))):
			rows.append(_give_row(jobs[0]))
	if c.has("until"):
		rows.append([["time", int(maxf(0.0, c.until - st.elapsed))]])
	elif c.has("charges"):
		rows.append([["take", c.charges]])
	return [pic, "", rows]


## 查出来的人和组织有自己的一段背景：从哪来、以前做什么；总部和办公室在哪。没有则 ""。
func _bio(c: Dictionary) -> String:
	if c.obj < 0 or not (c.type in ["person", "org"]) or not st.world.objs.has(c.obj):
		return ""
	var o: Dictionary = st.world.objs[c.obj]
	if o.has("past"):
		return Loc.msg("bio.person", [o.from, "@past.%d" % o.past])
	if o.has("cities"):
		return Loc.msg("bio.org", o.cities + ["@card.org.flavor"])
	return ""


func card_extra(cid: int, ex: Dictionary) -> void:
	var c: Dictionary = st.cards[cid]
	if not ex.has("fl"):
		var fl: String = _bio(c)
		if fl == "":
			fl = Catalog.flavor(c.get("sells", c.get("builds", c.type)))
		if fl != "":
			ex["fl"] = fl
	if c.has("sells") or c.has("builds"):      # 报价和工地：说明里写的是买到手、建成以后的那样东西有什么用
		ex["of"] = str(c.get("sells", c.get("builds", "")))
	if not is_host(cid):
		return
	if (Catalog.tagged(c.type, "deal") or Catalog.tagged(c.type, "incident") or Catalog.tagged(c.type, "ways") or Catalog.kind(c.type) == "facility") and not work.has(c.stack) and not dormant(cid):
		ex["state"] = _countdown(c)      # 要什么、得什么下面都列着，最上面只写还剩多久
	var list: Array = []
	var unknown := 0
	for job in jobs_of(cid):
		if secret(job):
			unknown += 1
			continue
		list.append([job_name(job), needs_msg(job), gives_msg(job), float(job.get("time", 0.0))])
	ex["jobs"] = list
	if unknown > 0:
		ex["unknown"] = unknown
	ex["dormant"] = dormant(cid)
	if work.has(c.stack):
		ex["job"] = job_name({"id": work[c.stack].job})


func snapshot(d: Dictionary) -> void:
	if feat("facility"):
		d["cap"] = {"store": [store_used(), store_cap()], "crew": [st.sys.agents.roster().size(), st.sys.agents.crew_cap()]}
	d["eco"] = {"upkeep": feat("upkeep"), "cycle": cycle_t / Db.num("cycle"), "left": maxi(0, int(ceil(Db.num("cycle") - cycle_t))), "due": due() if feat("upkeep") else 0,
		"covers": [cards_of("lent").size(), st.sys.agents.covers()] if feat("rights") else []}
