extends "res://core/ops/module.gd"
## 案子的来由，和会反过来查你的对手。
##
## 案子不自己冒出来。结过第一个案子以后，只有三种来由：
##   委托（commission）：有人托你办一件事，黄色的机会卡，点一下接下；不接它自己走。
##                      绝大多数委托是一件任务（mission，missions.json）：暗杀、绑走、营救、偷、毁、策反、曝光……
##                      任务 = 找到目标（线索板上一个案子）+ 对目标动手（deeds.json 里按目标的种类写的几种做法）。
##                      接下以后这张卡留在桌上：结了案，卡上写上目标的名字和几种做法，把人和东西叠上去就动手。
##                      目标不止一个的（最多三个），一个办完再查下一个；全部办成才给酬劳（东西，不是钱）。
##                      这个行动区里问不出那一类目标时，退回成单纯打听一件事的委托：结案就给谢礼。
##   难度（tuning.tiers，三档）：每一种任务都可能以任何一档来，章数越高能来的档越高。
##                      档决定：找目标要查几步、动手的人要多够格、要多久、留多少痕迹、多给多少。写在卡上。
##   目标（quarry）：  线索板上的一个人、一处地点、一样东西、一家组织，关于它的事全查清了，
##                      它就多出一张独立的卡，落在线索板外面，结案也不收走。它是一处场所：
##                      按它是哪一类，列出几种能对它做的事（deeds.json 里冲着这一类的办法），做一次，这张卡就没了。
##                      它有多难看它牵连多少（连着几条线）。你的人、听你的组织不会变成目标。
##   麻烦（problem）：  出了事，红色，不会自己走。每个周期按 problems.json 里写的 harm 害你一次，一次比一次重。
##                      它一来，线索板上就多一个案子：是谁干的。查到以前只有一条路——花钱了事（一次比一次贵）；
##                      查到以后，这张卡写上那个人 / 地方 / 组织的名字，多出几种了结的办法（ways），各有各的代价和好处。
##                      调查是解决这件事的一种办法，不是目的。
##   追查（threat.gd）： 敌方行动的执行人是谁。
##
## 会反调查的对手（wary）：写着 wary 的麻烦，和所有追查的案子。每查一次，对方警觉一分（蹲守两分，乘上去的人的痕迹系数）；
## 警觉越高，这个案子上的每一次查得越慢；满了，他们反过来动手（暴露猛涨，桌上有行动就提前，没有就来一场），警觉清零。
## 把痕迹抹掉（任何写着 cool 的活）能让最警觉的那个案子松一截。
##
## 规则数据：problems.json（哪一类答案 want、harm、ways、wary、min、w）、tuning.json（problem_* commission_* mission_* wary_*）、
##   missions.json（do 哪一种办法、n 几个目标、tpl 用哪几种问法找、min 第几章起、w 权重）、
##   deeds.json（on 冲着哪一类目标、ways 几种做法、wary 目标会不会察觉、pic）。表里只写种类，目标是谁每局现挑。

var prob_t := 0.0
var comm_t := 0.0
var settled := 0          # 花钱了事过几次
var retry_t := 0.0        # 等线索板腾出位置的任务，隔一会儿再试
var cleared := {}         # 已经查清、出过目标卡的对象


func reset() -> void:
	prob_t = 0.0
	comm_t = 0.0
	settled = 0


func dump() -> Dictionary:
	return {"prob_t": prob_t, "comm_t": comm_t, "settled": settled, "cleared": cleared}


func restore(d: Dictionary) -> void:
	prob_t = float(d.get("prob_t", 0.0))
	comm_t = float(d.get("comm_t", 0.0))
	settled = int(d.get("settled", 0))
	cleared = {}
	for k in d.get("cleared", {}):
		cleared[int(k)] = true


# ---------------------------------------------------------------- 时间

func tick(dt: float) -> void:
	if not st.by_request():
		return
	for cid in cards_of("commission"):
		var c: Dictionary = st.cards[cid]
		if c.until <= st.elapsed and st.stacks[c.stack].holder == 0:
			st.used.erase(c.made.answer_edge)          # 没人接：这件事以后还会有人来问
			st._remove_card(cid)
	# 手上一个案子都没有、桌上也没有委托：下一份来得快
	comm_t += dt * (Db.num("commission_hurry") if st.active_cases().is_empty() and cards_of("commission").is_empty() else 1.0)
	if comm_t >= Db.num("commission_gap"):
		comm_t = 0.0
		spawn_commission()
	retry_t += dt
	if retry_t >= Db.num("mission_retry"):
		retry_t = 0.0
		for cid in cards_of("mission"):
			if st.cards.has(cid) and not st.cards[cid].known and str(st.cards[cid].about) == "":
				_next_target(cid)
		_scan_cleared()
	if feat("problem"):
		prob_t += dt
		if prob_t >= Db.num("problem_gap"):
			prob_t = 0.0
			spawn_problem()


# ---------------------------------------------------------------- 委托

## 现在能来的任务：按章数筛，桌上已经有的那一种不重复；一种任务按权重占几个位置。
func _mission_pool() -> Array:
	var rank: int = st.sys.campaign.rank()
	var have: Array = (cards_of("commission") + cards_of("mission")).map(func(cid): return str(st.cards[cid].get("mid", "")))
	var pool: Array = []
	for mid in Db.ids("missions"):
		var m: Dictionary = Db.row("missions", mid)
		if rank < int(m.get("min", 0)) or have.has(mid):
			continue
		for k in int(m.get("w", 1)):
			pool.append(mid)
	return pool


func _deed(mid: String) -> Dictionary:
	return Db.row("deeds", str(Db.row("missions", mid).do))


# ---- 难度 ----

## 现在最高能来第几档（0 起）：每过 tuning.tier_rank 章多开一档。
func tier_max() -> int:
	return mini(Db.val("tiers", []).size() - 1, st.sys.campaign.rank() / int(Db.num("tier_rank", 3)))


func _tier(n: int) -> Dictionary:
	var all: Array = Db.val("tiers", [])
	return all[clampi(n, 0, all.size() - 1)]


## 冲着一类目标的一种办法，在某一档难度下的几种做法：还没出现的东西（按章数）不写进去；
## 档越高，人要越够格、要越久、留的痕迹越多、拿得也越多。flag 是办成以后发的事件名（mission / quarry）。
func _ways(deed: Dictionary, tier: int, flag: String, keep: bool) -> Array:
	var rank: int = st.sys.campaign.rank()
	var tr: Dictionary = _tier(tier)
	var jobs: Array = []
	for w0 in deed.ways:
		if rank < int(w0.get("from", 0)):
			continue
		var w: Dictionary = w0.duplicate(true)
		w.erase("from")
		var sp := {}
		for k in w.get("special", {}):          # 敌意、官方注意这些数出现以前，不往卡上写，也不算
			if (k == "law" and feat("law")) or (k != "law" and feat("threat")):
				sp[k] = int(ceil(float(w.special[k]) * (1.0 if k == "cool" else float(tr.heat))))
		sp[flag] = 1
		w["special"] = sp
		var out := {}
		var first := true
		for t in w.get("out", {}):          # 情报这种卡出现以前，先折成物资
			var t2: String = "supplies" if t == "intel" and not feat("intel") else str(t)
			out[t2] = int(out.get(t2, 0)) + int(w.out[t]) + (int(tr.loot) if first else 0)
			first = false
		w["out"] = out
		if not w.has("in"):
			w["in"] = {}
		w["min"] = int(w.get("min", 1)) + int(tr.min) + rank / int(Db.num("problem_min_step"))
		w["time"] = float(w.time) * float(tr.time)
		if keep:
			w["keep"] = true
		jobs.append(w)
	return jobs


## 来一份委托。mid 指定哪一种任务；plain = 只打听一件事，不用动手（测试和“理想玩家”用）。
## tier 指定难度（0 起），不写就在现在能来的档里随机。
## 手上的任务够多了（tuning.mission_max）就不再来新的：先把接下的办完。
func spawn_commission(mid: String = "", plain: bool = false, tier: int = -1) -> int:
	if cards_of("commission").size() >= int(Db.num("commission_max")):
		return -1
	var made := {}
	if not plain and mid == "" and st.rng.randf() >= Db.num("mission_share", 1.0):
		plain = true          # 委托里有多少是任务（tuning.mission_share）；其余只打听一件事
	if not plain:
		if mid == "" and cards_of("mission").size() >= int(Db.num("mission_max")):
			return -1
		var pool: Array = [mid] if mid != "" else _mission_pool()
		if tier < 0:
			tier = st.rng.randi_range(0, tier_max())
		mid = ""
		for i in 6:          # 这个行动区里问不出那一类目标的，换一种任务
			if pool.is_empty():
				break
			var pick: String = pool[st.rng.randi_range(0, pool.size() - 1)]
			pool = pool.filter(func(x): return x != pick)
			made = st.pick_about(str(_deed(pick).on), Db.row("missions", pick).get("tpl", []), _tier(tier).depth)
			if not made.is_empty():
				mid = pick
				break
	if made.is_empty():
		made = st.pick_case()
		if made.is_empty():
			return -1
	var cid: int = give("commission", 1, spot_in(zone("market")))[0]
	var c: Dictionary = st.cards[cid]
	c.made = made
	c.line = st.rng.randi_range(1, int(Db.num("commission_lines")))
	c.pay = int(Db.num("commission_pay")) + (1 if int(made.get("depth", 1)) >= 3 else 0)      # 谢礼是东西，不是钱：几件 tuning.commission_gives
	c.until = st.elapsed + Db.num("offer_life")
	if mid != "":
		c.mid = mid
		c.n = int(Db.row("missions", mid).get("n", 1))
		c.step = 0
		c.tier = tier
		c.pay = int(c.pay) + int(c.n) + int(_tier(tier).pay)          # 目标越多、越难，酬劳越多
		c.name = "@mission.%s.name" % mid
		c.pic = str(_deed(mid).get("pic", "commission"))
	st.emit("commission", {})
	return cid


func open(cid: int, _peer: int) -> bool:
	if st.cards[cid].type != "commission":
		return false
	var c: Dictionary = st.cards[cid]
	if c.has("mid"):
		_take_mission(cid)
		return true
	if st.known.has(c.made.answer_edge):          # 别的案子里已经查到了：答案现成，酬金照拿
		var at: Vector2 = st.card_pos(cid)
		st._remove_card(cid)
		give(str(Db.val("commission_gives")), int(c.pay), at)
		st.say("@log.commission_known")
		st.emit("paid_case", {})
		return true
	if st.active_cases().size() >= int(Db.num("commission_cases")):
		st.say("@log.board_full")
		return true
	var key: String = st.take_case(c.made)
	if key == "":
		return true
	st.cases[key].pay = int(c.pay)
	st._remove_card(cid)
	st.emit("taken", {})
	return true


# ---------------------------------------------------------------- 任务

## 接下一件任务：这张卡从「委托」变成「任务」，留在桌上，直到办完。
func _take_mission(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	var known: bool = st.known.has(c.made.answer_edge)          # 目标是谁，别的案子里早查到了：直接动手
	if not known and st.active_cases().size() >= int(Db.num("commission_cases")):
		st.say("@log.board_full")
		return
	var made: Dictionary = c.made
	var key: String = "" if known else st.take_case(made)
	if not known and key == "":
		return
	c.type = "mission"
	c.erase("until")
	c.erase("made")
	c.jobs = []
	c.known = false
	c.about = ""
	st.say(Loc.msg("log.mission_taken", [c.name]))
	st.emit("taken", {})
	st.emit("seen", {"id": "card:mission"})
	if known:
		_aim(cid, str(st.world.objs[made.answer_obj].name))
	else:
		_bind(cid, key)


func _bind(cid: int, key: String) -> void:
	var c: Dictionary = st.cards[cid]
	c.about = key
	st.cases[key].mission = cid
	if _deed(str(c.mid)).get("wary", false):
		st.cases[key].wary = true


## 目标查出来了：卡上写上名字，摆出这一类目标的几种做法。还没出现的东西（按章数）不写在做法里。
func _aim(cid: int, name: String) -> void:
	var c: Dictionary = st.cards[cid]
	c.known = true
	c.about = ""
	c.name = Loc.msg("card.mission.known", ["@mission.%s.name" % c.mid, name])
	c.jobs = _ways(_deed(str(c.mid)), int(c.get("tier", 0)), "mission", true)      # 办完一个目标，这张卡还在：收不收走由 job:mission 定
	st._fx("link", st.card_center(cid), st.card_center(cid), "")
	st.say(Loc.msg("log.mission_aim", [name]))
	st.emit("aimed", {})


## 找下一个目标：挑一个案子摆上线索板。板满了就等（tick 里隔一会儿再试）；这个行动区里再也挑不出来，有几个算几个。
func _next_target(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	if not c.has("made"):
		var row: Dictionary = Db.row("missions", str(c.mid))
		var made: Dictionary = st.pick_about(str(_deed(str(c.mid)).on), row.get("tpl", []), _tier(int(c.get("tier", 0))).depth)
		if made.is_empty():
			made = st.pick_about(str(_deed(str(c.mid)).on))
		if made.is_empty():
			_finish(cid)
			return
		c.made = made
	var next: Dictionary = c.made
	if st.known.has(next.answer_edge):
		c.erase("made")
		_aim(cid, str(st.world.objs[next.answer_obj].name))
		return
	var key: String = st.take_case(next)
	if key == "":
		return
	c.erase("made")
	_bind(cid, key)


func _finish(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	var at: Vector2 = st.card_pos(cid)
	var title: String = "@mission.%s.name" % c.mid
	st.sys.threat._eject_agents(cid)
	st._remove_card(cid)
	give(str(Db.val("commission_gives")), int(c.pay), at)
	st.say(Loc.msg("log.mission_done", [title]))
	st.emit("paid_case", {})
	st.emit("mission", {"id": str(c.mid)})


# ---------------------------------------------------------------- 查清的对象：线索板外面的目标卡

## 关于这个对象的事是不是全查清了：它身上每个问号（组织是每个位置）里的线都已经知道。
func is_cleared(obj: int) -> bool:
	var any := false
	for eid in st.world.adj.get(obj, []):
		var e: Dictionary = st.world.edges[eid]
		if Defs.slot_of(e.rel, "a" if e.a == obj else "b") == "":
			continue
		if not st.known.has(eid):
			return false
		any = true
	return any


## 它有多难动：看它牵连多少（连着几条线）。返回第几档（0 起）。
func quarry_tier(obj: int) -> int:
	var n: int = st.world.adj.get(obj, []).size()
	var cuts: Array = Db.val("quarry_edges", [3, 5])
	var t := 0
	for c in cuts:
		if n >= int(c):
			t += 1
	return t


## 线索板上的对象里，刚查清的那些各出一张目标卡。桌上的目标卡有上限（tuning.quarry_max），满了这一个就先不出。
func _scan_cleared() -> void:
	if not st.by_request():
		return
	var seen := {}
	for cid in st.cards.keys():
		if not st.cards.has(cid):
			continue
		var c: Dictionary = st.cards[cid]
		var obj: int = int(c.get("obj", -1))
		if obj < 0 or str(c.get("case", "")) == "" or c.type == "slot" or seen.has(obj) or cleared.has(obj):
			continue
		seen[obj] = true
		if st.allies.has(obj) or st.owned.has(obj) or not is_cleared(obj):
			continue
		if cards_of("quarry").size() >= int(Db.num("quarry_max")):
			return
		spawn_quarry(obj)


func spawn_quarry(obj: int) -> int:
	var o: Dictionary = st.world.objs[obj]
	var deeds: Array = Db.ids("deeds").filter(func(id): return Db.row("deeds", id).on == o.kind)
	if deeds.is_empty():
		return -1
	cleared[obj] = true
	var tier: int = quarry_tier(obj)
	var jobs: Array = []
	for i in mini(int(Db.num("quarry_deeds")), deeds.size()):          # 能对它做的事：这一类的办法里抽几种
		var pick: String = deeds[st.rng.randi_range(0, deeds.size() - 1)]
		deeds.erase(pick)
		jobs.append_array(_ways(Db.row("deeds", pick), tier, "quarry", false))
	var cid: int = give("quarry", 1, home())[0]
	var c: Dictionary = st.cards[cid]
	c.obj = obj
	c.tier = tier
	c.pic = str(o.kind)
	c.name = Loc.msg("card.quarry.title", [str(o.name)])
	c.jobs = jobs
	st._fx("fly", st._obj_pos(obj), st.card_pos(cid), str(o.kind))
	st.say(Loc.msg("log.quarry", [str(o.name)]))
	st.emit("quarry", {"kind": str(o.kind)})
	st.emit("seen", {"id": "card:quarry"})
	return cid


# ---------------------------------------------------------------- 麻烦

func _settle_job() -> Dictionary:
	return {"id": "settle", "in": {"cash": int(Db.num("problem_buy")) + st.sys.campaign.rank() / 2 + settled * 2}, "time": 0.0, "out": {},
		"special": {"resolve": 1}}


## 来一件麻烦：按章数筛、按权重抽，桌上已经有的那一种不重复。它问的那个案子开不出来就不来。
func spawn_problem(id: String = "") -> int:
	if id == "":
		if cards_of("problem").size() >= int(Db.num("problem_max")):
			return -1
		var have: Array = cards_of("problem").map(func(cid): return st.cards[cid].pid)
		var pool: Array = []
		for pid in Db.ids("problems"):
			var p: Dictionary = Db.row("problems", pid)
			if st.sys.campaign.rank() < int(p.get("min", 0)) or have.has(pid):
				continue
			for k in int(p.get("w", 1)):
				pool.append(pid)
		if pool.is_empty():
			return -1
		id = pool[st.rng.randi_range(0, pool.size() - 1)]
	var row: Dictionary = Db.row("problems", id)
	var key: String = st.open_about(str(row.want))
	if key == "":
		return -1
	var cid: int = give("problem", 1, spot_in(zone("alert")))[0]
	var c: Dictionary = st.cards[cid]
	c.pid = id
	c.about = key
	c.grown = 0
	c.known = false
	c.pic = str(row.get("pic", "problem"))
	c.name = "@problem.%s.name" % id
	c.jobs = [_settle_job()]
	st.cases[key].problem = cid
	if row.get("wary", false):
		st.cases[key].wary = true
	st._fx("pan", st.card_center(cid), st.card_center(cid), "")
	st.say(Loc.msg("log.problem", [c.name]))
	st.emit("problem", {"id": id})
	return cid


## 这件麻烦现在一个周期害你多少：{哪一样: 多少}
func harm(cid: int) -> Dictionary:
	var c: Dictionary = st.cards[cid]
	var out := {}
	var src: Dictionary = Db.row("problems", str(c.pid)).get("harm", {})
	for k in src:
		out[k] = int(ceil(float(src[k]) * (1.0 + Db.num("problem_grow") * int(c.grown))))
	if int(c.grown) >= int(Db.num("problem_break")):      # 拖得太久：开始有人走
		out["quit"] = 1
	return out


func _hurt_cycle() -> void:
	for cid in cards_of("problem"):
		var c: Dictionary = st.cards[cid]
		var h := harm(cid)
		for k in h:
			match k:
				"heat":
					st.sys.threat.add_heat(float(h[k]))
				"law":
					st.sys.threat.add_law(float(h[k]))
				"cash":
					var money: Array = st.cards.keys().filter(func(m): return st.cards[m].type == "cash" and st.stacks[st.cards[m].stack].holder == 0)
					for i in mini(int(h[k]), money.size()):
						st._remove_card(money[i])
				"quit":
					st.emit("left:problem", {})
					st.sys.economy._walk_out(int(h[k]))
				"hurt":
					var who: Array = st.sys.agents.able()
					if who.size() > 1:
						st.sys.agents.hurt(who[st.rng.randi_range(0, who.size() - 1)], Db.num("hurt_time") * 0.5)
		c.grown = mini(int(c.grown) + 1, int(Db.num("problem_grow_max")))
		st._fx("hit", st.card_center(cid), st.card_center(cid), "")
		st.say(Loc.msg("log.problem_harm", [c.name]))
		st.emit("harmed", {})


## 查到是谁了：这张卡写上他的名字，多出几种了结的办法。越往后，办法对人的要求越高。
func _expose(cid: int, name: String) -> void:
	var c: Dictionary = st.cards[cid]
	var row: Dictionary = Db.row("problems", str(c.pid))
	c.known = true
	c.name = Loc.msg("card.problem.known", ["@problem.%s.name" % c.pid, name])
	var jobs: Array = []
	for w0 in row.get("ways", []):
		var w: Dictionary = w0.duplicate(true)
		var extra: Dictionary = w.get("special", {}).duplicate()      # 办法自己带的后果（降暴露之类）留着
		extra["resolve"] = 1
		w["special"] = extra
		if not w.has("in"):
			w["in"] = {}
		if not w.has("out"):
			w["out"] = {}
		if str(w.get("worker", "*")) != "*":
			w["min"] = int(w.get("min", 1)) + st.sys.campaign.rank() / int(Db.num("problem_min_step"))
		jobs.append(w)
	jobs.append(_settle_job())
	c.jobs = jobs
	st._fx("link", st.card_center(cid), st.card_center(cid), "")
	st.say(Loc.msg("log.problem_known", [name]))
	st.emit("exposed", {})


# ---------------------------------------------------------------- 会反调查的对手

func _wary(key: String) -> bool:
	if not st.cases.has(key) or st.cases[key].solved:
		return false
	return st.cases[key].get("wary", false) or st.cases[key].has("hunt")


func alert(key: String) -> float:
	return float(st.cases[key].get("alert", 0.0)) if _wary(key) else 0.0


## 这个案子上查一次要多花几倍的时间
func probe_mul(key: String) -> float:
	return 1.0 + Db.num("wary_slow") * alert(key)


func _strike(key: String) -> void:
	var cs: Dictionary = st.cases[key]
	cs.alert = 0.0
	st.sys.threat.add_heat(Db.num("wary_heat"))
	var ops: Array = cards_of("threat")
	if ops.is_empty():
		if feat("threat") and not st.sys.threat._live().is_empty():
			st.sys.threat._raise(true)
	else:
		for op in ops:
			st.cards[op].until -= Db.num("wary_rush")
	if st.cards.has(cs.card):
		st._fx("hit", st.card_center(cs.card), st.card_center(cs.card), "")
	st.say("@log.wary_strike")
	st.emit("countered", {})


func on_event(ev: String, d: Dictionary) -> void:
	match ev:
		"feature":
			if d.id == "problem":
				prob_t = Db.num("problem_gap") - Db.num("problem_first")
		"closed":
			if st.solved == 1:
				comm_t = Db.num("commission_gap") - 4.0
		"cycle":
			_hurt_cycle()
		"case":
			var cs: Dictionary = st.cases.get(d.key, {})
			if cs.has("pay"):
				give(str(Db.val("commission_gives")), int(cs.pay), d.at)
				st.emit("paid_case", {})
			var pc: int = int(cs.get("problem", -1))
			if pc != -1 and st.cards.has(pc):
				_expose(pc, str(d.obj.name))
			var mc: int = int(cs.get("mission", -1))
			if mc != -1 and st.cards.has(mc):
				_aim(mc, str(d.obj.name))
		"clue", "ally":
			_scan_cleared()
		"job:quarry":
			var qs: Dictionary = d.job.get("special", {})
			st.sys.threat.add_heat(float(qs.get("heat", 0)) * (st.sys.agents.stat(int(d.worker), "heat", 1.0) if st.cards.has(int(d.worker)) else 1.0))
			st.sys.threat.add_law(float(qs.get("law", 0)))
			st.say(Loc.msg("log.quarry_done", [st.cards[d.host].name if st.cards.has(d.host) else "", "@recipe.%s.name" % d.job.id]))
			st.emit("deed", {"how": d.job.id})
		"job:mission":
			if not st.cards.has(d.host):
				return
			var c: Dictionary = st.cards[d.host]
			var sp: Dictionary = d.job.get("special", {})
			st.sys.threat.add_heat(float(sp.get("heat", 0)) * (st.sys.agents.stat(int(d.worker), "heat", 1.0) if st.cards.has(int(d.worker)) else 1.0))
			st.sys.threat.add_law(float(sp.get("law", 0)))
			c.step = int(c.step) + 1
			st.emit("deed", {"how": d.job.id})
			if int(c.step) >= int(c.n):
				_finish(d.host)
				return
			st.sys.threat._eject_agents(d.host)
			c.known = false
			c.jobs = []
			c.name = Loc.msg("card.mission.count", ["@mission.%s.name" % c.mid, int(c.step) + 1, int(c.n)])
			st.say(Loc.msg("log.mission_step", ["@mission.%s.name" % c.mid, int(c.n) - int(c.step)]))
			_next_target(d.host)
		"job:resolve":
			if not st.cards.has(d.host):
				return
			var job: Dictionary = d.job
			if job.id == "settle":
				settled += 1
			st.sys.threat.add_heat(float(job.get("special", {}).get("heat", 0)))      # 办法上写的后果，写了就算
			st.sys.threat.add_law(float(job.get("special", {}).get("law", 0)))
			st.say(Loc.msg("log.problem_done", [st.cards[d.host].name, "@recipe.%s.name" % job.id]))
			st.emit("resolved", {"how": job.id})
		"probe":
			var key: String = str(d.get("case", ""))
			if _wary(key):
				var cs: Dictionary = st.cases[key]
				cs.alert = float(cs.get("alert", 0.0)) + (2.0 if d.stake else 1.0) * st.sys.agents.stat(d.agent, "heat", 1.0)
				if cs.alert >= Db.num("wary_max"):
					_strike(key)
		"job:cool":
			var best := ""
			for key in st.cases:
				if alert(key) > 0.0 and (best == "" or alert(key) > alert(best)):
					best = key
			if best != "":
				st.cases[best].alert = maxf(0.0, alert(best) - Db.num("wary_calm"))
		"theater":
			cleared = {}
			for cid in cards_of("commission") + cards_of("problem") + cards_of("mission") + cards_of("quarry"):      # 那边的事留在那边
				st.sys.threat._eject_agents(cid)
				st._remove_card(cid)


# ---------------------------------------------------------------- 给画面

## 案卷上多说的几句：为什么查它、对方警觉到哪了
func case_note(key: String) -> String:
	var cs: Dictionary = st.cases[key]
	var lines: Array = []
	if cs.has("pay"):
		lines.append(Loc.msg("note.case_pay", [int(cs.pay)]))
	if cs.has("problem") and st.cards.has(int(cs.problem)):
		lines.append(Loc.msg("note.case_problem", [st.cards[int(cs.problem)].name]))
	if cs.has("mission") and st.cards.has(int(cs.mission)):
		lines.append(Loc.msg("note.case_mission", [st.cards[int(cs.mission)].name]))
	if _wary(key):
		lines.append(Loc.msg("note.wary", [int(alert(key)), int(Db.num("wary_max"))]))
	return "\n".join(lines)


func note(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if c.type == "commission" and c.has("mid"):
		return "%s\n%s\n%s\n%s" % [c.made.q, "@note.tier.%d" % int(c.tier), Loc.msg("note.mission_offer", [int(c.n), int(c.pay)]), Loc.msg("note.left", [int(maxf(0.0, c.until - st.elapsed))])]
	if c.type == "commission":
		return "%s\n%s\n%s" % [c.made.q, Loc.msg("note.case_pay", [int(c.pay)]), Loc.msg("note.left", [int(maxf(0.0, c.until - st.elapsed))])]
	return null


func face(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if c.type == "commission" and c.has("mid"):          # 任务：画的是要办的那件事，几个目标，办成给什么
		return [str(c.pic), "", [[["target", int(c.n)], [str(Db.val("commission_gives")), int(c.pay)]], [["tier", int(c.tier) + 1], ["probe", int(c.made.get("depth", 1))]], [["time", int(maxf(0.0, c.until - st.elapsed))]]]]
	if c.type == "commission":
		return ["case", Defs.TEMPLATES[c.made.tpl].short, [[["probe", int(c.made.get("depth", 1))], [str(Db.val("commission_gives")), int(c.pay)]], [["time", int(maxf(0.0, c.until - st.elapsed))]]]]
	return null


func card_extra(cid: int, ex: Dictionary) -> void:
	var c: Dictionary = st.cards[cid]
	if c.type == "commission":
		ex["fl"] = ("@mission.%s.flavor" % c.mid) if c.has("mid") else "@commission.%d" % int(c.line)
		ex["state"] = note(cid)
	elif c.type == "mission":
		ex["fl"] = "@mission.%s.flavor" % c.mid
		ex["use"] = Loc.msg("+", ["@note.tier.%d" % int(c.get("tier", 0)), "\n", "@note.mission_act" if c.known else ("@note.mission_find" if str(c.about) != "" else "@note.mission_wait")])
	elif c.type == "quarry":
		ex["fl"] = "@card.quarry.flavor"
		ex["use"] = Loc.msg("+", ["@note.tier.%d" % int(c.get("tier", 0)), "\n", "@note.quarry"])
	elif c.type == "problem":
		ex["fl"] = "@problem.%s.flavor" % c.pid
		ex["use"] = "@note.problem_known" if c.known else "@note.problem_unknown"
		var parts: Array = ["@note.harm"]
		var h := harm(cid)
		for k in h:
			parts.append_array([" ", Loc.msg("harm." + k, [h[k]])])
		if not st.sys.economy.work.has(c.stack):
			ex["state"] = Loc.msg("+", parts)


## 事端、敌方行动里领头的那个人：各连到问“是谁”的那个案子。
func snapshot(d: Dictionary) -> void:
	for key in st.cases:
		var cs: Dictionary = st.cases[key]
		if cs.solved:
			continue
		if cs.has("problem"):
			point(d, int(cs.problem), cs.card, "@link.case")
		if cs.has("mission") and st.cards.has(int(cs.mission)):
			point(d, int(cs.mission), cs.card, "@link.mission")
		if cs.has("hunt") and st.cards.has(int(cs.hunt)):
			for h in st.sys.threat.crew_of(int(cs.hunt)):
				if st.cards[h].get("lead", false):
					point(d, h, cs.card, "@link.case")


func debug(cmd: String, arg: Variant) -> void:
	match cmd:
		"problem":
			spawn_problem(str(arg))
		"commission":
			spawn_commission("", true)
		"mission":          # "任务名" 或 ["任务名", 第几档]
			if arg is Array:
				spawn_commission(str(arg[0]), false, int(arg[1]))
			else:
				spawn_commission(str(arg), false, 0)
		"quarry":
			spawn_quarry(int(arg))
		"alert":
			for key in st.cases:
				if _wary(key):
					st.cases[key].alert = float(arg)
