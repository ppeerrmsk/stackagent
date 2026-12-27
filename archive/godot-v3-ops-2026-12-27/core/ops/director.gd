extends "res://core/ops/module.gd"
## 节奏和行情。
##
## 节奏：桌上隔一阵就该有一件新的事——一场行动、一个人才、一个新案子、一次行情变化、一个便宜货。
##   这些事发生时别的模块会发事件（tuning.stimulus_events 列着哪些算）。安静超过 stim_gap 秒，
##   这里按顺序补一件现在合适的（stimuli.json）。max_gap 记下最长安静了多久，机器人通关时报出来。
## 事件（incident 卡，events.json）：隔一阵桌上来一件限时的事——路过的卖家、找上门的麻烦、一次机会。
##   它和报价一样是一张场所卡：把写明的东西（或人）叠上去就办了。有的写着两种办法（付钱，或者派够格的人）。
##   有的写着 lapse：到点没人理，按写的扣（现金、暴露、官方注意）。
## 行情：卡的定义里写着 sell 的东西（加密货币）点一下就按当前行情卖成现金，卖的时候招来一点官方注意。
##   行情每隔一阵变一次。

var quiet := 0.0
var max_gap := 0.0
var turn := 0             # 轮到补哪一种
var rates := {}           # 卡的种类 -> 现在一张卖多少现金
var rate_t := 0.0
var fired := {}           # 补过的每一种各几次
var event_t := 0.0        # 离下一件事还有多久
var beats: Array = []     # [时刻, "win" / "new" / "hit"]：得手、新东西、挨打。只给体验体检用，不进存档


func reset() -> void:
	quiet = 0.0
	max_gap = 0.0
	turn = 0
	rates = {}
	rate_t = 0.0
	fired = {}
	event_t = 0.0
	beats = []


func dump() -> Dictionary:
	return {"quiet": quiet, "max_gap": max_gap, "turn": turn, "rates": rates, "rate_t": rate_t, "fired": fired, "event_t": event_t}


func restore(d: Dictionary) -> void:
	reset()
	for k in d:
		set(k, d[k])


func rate(type: String) -> int:
	return int(rates.get(type, Catalog.card(type).get("sell", [1, 1])[0]))


func _swing() -> void:
	for type in Db.ids("cards"):
		var d: Dictionary = Catalog.card(type)
		if not d.has("sell"):
			continue
		var was := rate(type)
		var now := was
		while now == was:
			now = st.rng.randi_range(int(d.sell[0]), int(d.sell[1]))
		rates[type] = now
		if not cards_of(type).is_empty():
			st.say(Loc.msg("log.rate", [d.name, now]))
			for cid in cards_of(type):
				st._fx("link", st.card_center(cid), st.card_center(cid), "")
			st.emit("rate", {})


func tick(dt: float) -> void:
	if not feat("facility"):
		return
	rate_t -= dt
	if rate_t <= 0.0:
		rate_t = Db.num("rate_gap")
		_swing()
	if feat("market"):
		event_t += dt
		if event_t >= Db.num("event_gap"):
			event_t = 0.0
			spawn_incident()
	_lapse()
	if cards_of("pawn").is_empty():          # 变卖窗口：一直摆在桌子最上面
		var at: Array = Db.val("pawn_at", [1000, 90])
		st.cards[give("pawn", 1, Vector2(at[0], at[1]))[0]].acc = 0.0
	quiet += dt
	max_gap = maxf(max_gap, quiet)
	if quiet >= Db.num("stim_gap"):
		_fire()


## 来一件事：按章数和已经解锁的功能筛，按权重抽；桌上已经有的那一种不重复来。id 不写 = 随机。
func spawn_incident(id: String = "") -> int:
	if id == "":
		if _incidents().size() >= int(Db.num("event_max")):
			return -1
		var have: Array = _incidents().map(func(cid): return st.cards[cid].get("eid", ""))
		var pool: Array = []
		for eid in Db.ids("events"):
			var e: Dictionary = Db.row("events", eid)
			if st.sys.campaign.rank() < int(e.get("min", 0)) or (e.has("feat") and not feat(e.feat)) or have.has(eid):
				continue
			for k in int(e.get("w", 1)):
				pool.append(eid)
		if pool.is_empty():
			return -1
		id = pool[st.rng.randi_range(0, pool.size() - 1)]
	var row: Dictionary = Db.row("events", id)
	# 不理会有代价的是「麻烦」（事态，红的）；没有代价的是「事件」（机会）。一眼分得出先管哪张。
	var cid: int = give("trouble" if row.has("lapse") else "incident", 1, spot_in(zone("market")))[0]
	var c: Dictionary = st.cards[cid]
	c.eid = id
	c.pic = str(row.get("pic", "incident"))
	c.name = "@event.%s.name" % id
	c.jobs = row.jobs.duplicate(true)
	c.until = st.elapsed + float(row.get("life", Db.num("event_life")))
	st._fx("link", st.card_center(cid), st.card_center(cid), "")
	st.say(Loc.msg("log.incident", [c.name]))
	st.emit("incident", {"id": id})
	return cid


func _incidents() -> Array:
	return cards_of("trouble") + cards_of("incident")


## 到点没人理的事：撤掉；写着 lapse 的按写的扣。
func _lapse() -> void:
	for cid in _incidents() + cards_of("mark"):
		if not st.cards.has(cid):
			continue
		var c: Dictionary = st.cards[cid]
		if c.until > st.elapsed or st.stacks[c.stack].holder != 0 or st.sys.economy.work.has(c.stack):
			continue
		var lapse: Dictionary = Db.row("events", str(c.eid)).get("lapse", {})
		if not lapse.is_empty():
			var money: Array = st.cards.keys().filter(func(m): return st.cards[m].type == "cash" and st.stacks[st.cards[m].stack].holder == 0)
			for i in mini(int(lapse.get("cash", 0)), money.size()):
				st._remove_card(money[i])
			st.sys.threat.add_heat(float(lapse.get("heat", 0)))
			st.sys.threat.add_law(float(lapse.get("law", 0)))
			st._fx("hit", st.card_center(cid), st.card_center(cid), "")
			st.say(Loc.msg("log.incident_lapsed", [c.name]))
			st.emit("lapsed", {})
		st.sys.threat._eject_agents(cid)
		st._remove_card(cid)


## 补一件事：从轮到的那一种开始找，第一种现在合适的。
func _fire() -> void:
	var ids: Array = Db.ids("stimuli")
	for k in ids.size():
		var id: String = ids[(turn + k) % ids.size()]
		var row: Dictionary = Db.row("stimuli", id)
		if row.has("feat") and not feat(row.feat):
			continue
		var ok := false
		match id:
			"talent":
				ok = cards_of("talent").size() < 3
				if ok:
					st.sys.agents.spawn_talent(spot_in(zone("market")))
					st.say("@log.stim.talent")
			"deal":
				ok = st.sys.economy.special_offer()
				if ok:
					st.say("@log.stim.deal")
			"tip":
				ok = true
				give(str(row.card), 1, home())
				st.say("@log.stim.tip")
		if ok:
			turn = (turn + k + 1) % ids.size()
			fired[id] = int(fired.get(id, 0)) + 1
			quiet = 0.0
			st.emit("stim", {"id": id})
			return
	quiet = 0.0


## 一张卡在变卖窗口值多少现金（可以不到 1）。0 = 不收。
## 绝大多数东西都收，价钱很低：按种类（tuning.dump_kind），个别卡自己写（dump）。能按行情卖的（sell）按行情的最低价。
## 钱、被追踪的钱、人、权限、人脉、教材、场所不收。
func dump_value(cid: int) -> float:
	var c: Dictionary = st.cards[cid]
	var d: Dictionary = Catalog.card(c.type)
	if c.type == "cash" or c.type == "hot_cash" or c.has("agent") or Catalog.tagged(c.type, "host") or d.get("unique", false):
		return 0.0
	if d.has("dump"):
		return float(d.dump)
	if d.has("sell"):
		return float(d.sell[0])
	return float(Db.val("dump_kind", {}).get(Catalog.kind(c.type), 0.0))


func accepts(cids: Array, target: int) -> int:
	if not st.stacks[target].cards.any(func(cid): return st.cards[cid].type == "pawn"):
		return -1 if cids.any(func(cid): return st.cards[cid].type == "pawn") else 0
	return 1 if cids.all(func(cid): return dump_value(cid) > 0.0) else -1


func on_stack(sid: int, cids: Array) -> void:
	var win: Array = st.stacks[sid].cards.filter(func(cid): return st.cards[cid].type == "pawn")
	if win.is_empty():
		return
	var w: Dictionary = st.cards[win[0]]
	var at: Vector2 = st.card_pos(win[0])
	var gone: Array = []
	for cid in cids:
		if st.cards.has(cid) and cid != win[0]:
			w.acc = float(w.get("acc", 0.0)) + dump_value(cid)
			gone.append(cid)
	st._fx_cards("in", gone, at)
	for cid in gone:
		st._remove_card(cid)
	var pay: int = int(floor(float(w.acc) + 0.001))
	w.acc = float(w.acc) - pay
	if pay > 0:
		give("cash", pay, at + Vector2(Defs.CARD_W + 16.0, 0.0), at)
	st.emit("dumped", {"n": gone.size(), "cash": pay})


func open(cid: int, _peer: int) -> bool:
	var c: Dictionary = st.cards[cid]
	if not Catalog.card(c.type).has("sell"):
		return false
	var at: Vector2 = st.card_pos(cid)
	var type: String = c.type
	st._remove_card(cid)
	give("cash", rate(type), at)
	st.sys.threat.add_law(Db.num("law_sell"))
	st.sys.threat.leave_evidence(at, int(Catalog.card(type).get("evidence", 0)))      # 有的货卖出去就是把柄
	st.emit("sold", {"type": type})
	return true


func on_event(ev: String, _d: Dictionary) -> void:
	if Db.val("stimulus_events", []).has(ev):
		quiet = 0.0
		beats.append([st.elapsed, "new"])
	if Db.val("beat_win", []).has(ev) or ev.begins_with("hypo:") or ev.begins_with("test:"):
		beats.append([st.elapsed, "win"])
	elif Db.val("beat_hit", []).has(ev):
		beats.append([st.elapsed, "hit"])


func note(cid: int) -> Variant:
	var type: String = st.cards[cid].type
	if type == "pawn":
		return Loc.msg("note.pawn_acc", [int(round(float(st.cards[cid].get("acc", 0.0)) * 100.0))])
	if Catalog.card(type).has("sell"):
		var ev: int = int(Catalog.card(type).get("evidence", 0))
		if ev > 0:
			return Loc.msg("+", [Loc.msg("note.sell", [rate(type)]), "\n", Loc.msg("note.sell_evidence", [ev])])
		return Loc.msg("note.sell", [rate(type)])
	return null


func card_extra(cid: int, ex: Dictionary) -> void:
	var c: Dictionary = st.cards[cid]
	if Catalog.tagged(c.type, "incident") and str(c.get("eid", "")) != "":
		ex["fl"] = "@event.%s.flavor" % c.eid
		var lapse: Dictionary = Db.row("events", str(c.eid)).get("lapse", {})
		if not lapse.is_empty():
			var parts: Array = ["@kind.%s.help" % Catalog.kind(c.type), "\n", "@note.lapse"]
			for k in lapse:
				parts.append_array([" ", Loc.msg("harm." + k, [int(lapse[k])])])
			ex["use"] = Loc.msg("+", parts)
	elif c.type == "pawn":
		var parts: Array = ["@card.pawn.use"]
		var rates: Dictionary = Db.val("dump_kind", {})
		for k in rates:
			if k == "id":          # 内容表读进来时补的行名，不是一类卡
				continue
			parts.append_array(["\n", Loc.msg("note.pawn_rate", ["@kind.%s.name" % k, str(rates[k])])])
		ex["use"] = Loc.msg("+", parts)


func face(cid: int) -> Variant:
	var type: String = st.cards[cid].type
	if type == "pawn":
		return ["pawn", "", [[["cash", ""]]]]
	if Catalog.card(type).has("sell"):
		var row: Array = [["cash", rate(type)]]
		if int(Catalog.card(type).get("evidence", 0)) > 0:
			row.append(["evidence", int(Catalog.card(type).evidence)])
		return [type, "", [row]]
	return null


func debug(cmd: String, arg: Variant) -> void:
	if cmd == "quiet":
		quiet = float(arg)
	elif cmd == "swing":
		_swing()
	elif cmd == "incident":
		spawn_incident(str(arg))
