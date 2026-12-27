extends "res://core/ops/module.gd"
## 冲突：对方的破坏行动、对方的调查、敌对特工、违法行为和证据、反过来打对方的据点。
##
## 两个压力：
##   敌意（heat）  你越动对方，对方越想动你。涨过线，一支敌对势力发起一场行动。它自己会慢慢退。
##   官方注意（law）来自落到对方手里的违法证据。涨满，你的一处设施被查封。
##
## 破坏行动（threat 卡）：盯着你的一处设施，旁边站着执行它的人（hostile 卡，身份不明）。
##   它一级一级走（tuning.op_ladder，每一级的时限和后果在 threats.json）：侦察 → 破坏 → 绑架 → 暗杀。
##   每一级到点生效。那一刻设施里有你的人，就自动打一场（core/ops/combat.gd）：打赢，行动结束。
##   执行人全部被解决，行动也结束。放着不管是一种选择：吃下每一级的损失。
## 对方的调查（也是 threat 卡，op.path 不为空）：他们顺着你的一张卡查到下一张——一个有护照的特工、
##   他待过的设施、再下一个人——查到头，你的组织就落了两份证据在他们手里。
##   切断的办法：解决掉来查的人；或者趁他们还没查到，把线上后面的一张卡叠到这张卡上——
##   特工是灭口，设施是销毁。那张卡就没了，线也断了。
## 敌对特工（hostile）：行动开始时线索板上多一个案子（game_state.open_hunt），和别的案子一样查问号；
##   案子问的就是领头的那个人：结案翻出来的人物卡就是他，他有了名字，等于得到了他的卡。跟着来的，带走他以后问得出。
##   之后对他做的事是一次堆叠合成——方法卡（教材）+ 自己的人 + 他那张卡：「绑架」/「暗杀」→ 带走 / 灭口。
##   （世界里挑不出案子时退回：「盯梢」+ 人 + 身份不明 → 查明。）
##   方法卡要在场，不消耗；干活的人自己不用先学会。绑一个，问出同一场行动里其余的人。
##   动了手就留下违法行为（crime，带时效）。时效内对方会把它拿走，变成违法证据（evidence），不会自己消失。
## 反击：行动目标（target）叠上特工点一下动手，卡上事先标着会落在哪一档。会篡改日程的人可以先削它的防御。
##   打下来变成现场（site）：叠人深挖，每挖一次拿一样东西、援兵近一步；点一下销毁，到此为止。
##
## 势力只写种类（factions.json）。每个行动区里具体是哪一支、叫什么名字，是现挑的。

const Combat = preload("res://core/ops/combat.gd")

var heat := 0.0
var law := 0.0
var cells: Array = []        # [{fac, name, strength, max, down}]
var cool_t := 0.0            # 离下一场行动最少还有多久
var quiet_t := 0.0           # 已经多久没来过
var pressure := 0            # 被得手过几次
var paid := 0                # 花钱了事过几次：一次比一次贵
var raised := 0              # 一共来过几场
var revealed := {}           # 势力 -> true：身份已经揭开
var rival := 0               # 对方抢到的发射窗口：每一个，他们的人处处强一截
var window_t := 0.0          # 离下一个发射窗口还有多久


func reset() -> void:
	heat = 0.0
	law = 0.0
	cells = []
	cool_t = 0.0
	quiet_t = 0.0
	pressure = 0
	paid = 0
	raised = 0
	revealed = {}
	rival = 0
	window_t = 0.0


func dump() -> Dictionary:
	return {"heat": heat, "law": law, "cells": cells, "cool_t": cool_t, "quiet_t": quiet_t, "pressure": pressure, "paid": paid,
		"raised": raised, "revealed": revealed, "rival": rival, "window_t": window_t}


func restore(d: Dictionary) -> void:
	reset()
	for k in d:
		set(k, d[k])


# ---------------------------------------------------------------- 势力

func _new_cell(fac: String) -> Dictionary:
	var ch: Dictionary = st.sys.campaign.chapter()
	var n: int = int(Db.row("factions", fac).get("names", 1))
	var s: int = int(ch.get("strength", 3))
	return {"fac": fac, "name": "@faction.%s.names.%d" % [fac, st.rng.randi_range(0, n - 1)], "strength": s, "max": s, "down": 0.0}


func _set_cells() -> void:
	cells = []
	for fac in st.sys.campaign.chapter().get("factions", []):
		cells.append(_new_cell(fac))


func _live() -> Array:
	return cells.filter(func(c): return c.down <= 0.0)


func _cell(op: Dictionary) -> Dictionary:
	return cells[op.cell] if op.cell >= 0 and op.cell < cells.size() else {}


func cell_name(c: Dictionary) -> String:
	if Db.row("factions", c.fac).get("hidden", false) and not revealed.has(c.fac):
		return "@faction.unknown"
	return c.name


func add_heat(n: float) -> void:
	if feat("threat"):
		heat = clampf(heat + n, 0.0, Db.num("heat_max"))


func add_law(n: float) -> void:
	if feat("law"):
		law = clampf(law + n, 0.0, Db.num("law_max"))


## 对方这一次出的人：档次高了混进精锐；boss = 带头目。
func _crew(fac: String, n: int, tier: int, boss: bool) -> Array:
	var f: Dictionary = Db.row("factions", fac)
	var out: Array = []
	for i in n:
		if tier >= 2 and not f.elite.is_empty() and st.rng.randf() < 0.2 + 0.08 * tier:
			out.append(f.elite[st.rng.randi_range(0, f.elite.size() - 1)])
		else:
			out.append(f.roster[st.rng.randi_range(0, f.roster.size() - 1)])
	if boss:
		out.append(f.boss[0])
	return out


# ---------------------------------------------------------------- 时间

func tick(dt: float) -> void:
	if not feat("threat"):
		return
	var cool: float = Db.num("heat_cool") + st.sys.agents.team("cool")
	for cid in cards_of("base"):
		if not st.sys.economy.dormant(cid):
			cool += float(Catalog.card(st.cards[cid].type).get("cool", 0.0))
	heat = maxf(0.0, heat - cool * dt)
	for c in cells:
		if c.down > 0.0:
			c.down -= dt
			if c.down <= 0.0:
				var fresh := _new_cell(c.fac)
				for k in fresh:
					c[k] = fresh[k]
				st.say(Loc.msg("log.cell_back", [cell_name(c)]))
	for cid in cards_of("target") + cards_of("final"):      # 刚定位出来的目标：挂到一支势力名下
		if not st.cards[cid].has("op"):
			_init_target(cid)
	var active: Array = cards_of("threat")
	for cid in active:
		if not st.cards.has(cid):
			continue
		if st.cards[cid].op.has("path") and _cut(cid):
			continue
		if st.cards[cid].until <= st.elapsed:
			_fire(cid)
	for cid in cards_of("crime"):
		_crime_tick(cid)
	if feat("orbit"):
		_windows(dt)
	cool_t -= dt
	quiet_t += dt
	if active.is_empty() and cool_t <= 0.0 and not _live().is_empty():
		if heat >= Db.num("threat_at") or quiet_t >= Db.num("threat_gap") * 1.2:
			_raise()


# ---------------------------------------------------------------- 破坏行动

## 行动会走到哪几级。冲着人来的那几级，要等对方的人露面以后（hostile）才有。
func _ladder() -> Array:
	return Db.val("op_ladder", ["recon", "sabotage", "kidnap", "kill"]).filter(func(id):
		return feat("hostile") or not ["hold", "kill"].has(Db.row("threats", id).get("hit", "")))


func stage(cid: int) -> String:
	if st.cards[cid].op.has("path"):
		return "trace"
	var l := _ladder()
	return l[clampi(int(st.cards[cid].op.stage), 0, l.size() - 1)]


func _raise(force_trace := false) -> void:
	var sites: Array = cards_of("base").filter(func(cid): return not st.sys.economy.dormant(cid))
	if sites.is_empty():
		return
	var live := _live()
	var cell: Dictionary = live[st.rng.randi_range(0, live.size() - 1)]
	var tier: int = int(st.sys.campaign.chapter().get("tier", 1)) + mini(pressure, 2)
	var path: Array = _trace_path() if feat("trace") and (force_trace or raised % 2 == 1) else []
	raised += 1
	var cid: int = give("threat", 1, spot_in(zone("alert")))[0]
	var c: Dictionary = st.cards[cid]
	c.op = {"kind": "defend", "cell": cells.find(cell), "tier": tier, "stage": 0, "held": -1, "p0": pressure,
		"site": sites[st.rng.randi_range(0, sites.size() - 1)]}
	c.jobs = [{"id": "buyoff", "in": {"cash": int(Db.num("op_buy")) + tier / 2 + paid * 2}, "time": 0.0, "out": {},
		"special": {"dismiss": 1}, "keep": true}]
	if feat("ties"):
		c.jobs.append(_muscle_job())
	if feat("army"):
		c.jobs.append(_heavy_job())
	c.op.crew = _crew(cell.fac, int(Db.num("op_crew")), tier, false)
	if not path.is_empty():
		c.op.path = path
		c.op.names = path.map(func(p): return st.cards[p].name)
		c.op.site = -1
		c.erase("jobs")             # 调查不是钱和人手能打发的
	for eid in (c.op.crew if feat("hostile") else []):      # 对方的人露面以后，执行人才摆在桌上
		c.op.shown = true
		var hid: int = give("hostile", 1, st.card_pos(cid) + Vector2(Defs.CARD_W + 16.0, 0.0))[0]
		var h: Dictionary = st.cards[hid]
		h.op = cid
		h.foe = eid
		h.known = false
		h.jobs = []
	if c.op.get("shown", false):          # 他们是谁，要在线索板上查：多开一个案子，查到头就得到他们的卡
		c.op.hunt = st.open_hunt(cid)
		if c.op.hunt == "":               # 这个世界里已经挑不出案子：退回老办法，盯梢的方法卡 + 人 + 他
			for hid in crew_of(cid):
				st.cards[hid].jobs = [{"id": "identify", "in": {}, "need": {Catalog.LESSON + "tail": 1}, "worker": "probe",
					"time": Db.num("identify_time"), "out": {}, "special": {"identify": 1}, "keep": true}]
		else:
			st.cards[crew_of(cid)[0]].lead = true      # 案子问的是领头的这个；跟着来的，带走他以后问得出
			st.say("@log.hunt")
	_set_stage(cid, 0)
	cool_t = Db.num("threat_gap")
	quiet_t = 0.0
	st.say(Loc.msg("log.trace", [cell_name(cell)]) if not path.is_empty() else Loc.msg("log.threat", [cell_name(cell), st.cards[c.op.site].name]))
	st._fx("pan", st.card_center(cid), st.card_center(cid), "")
	st.emit("seen", {"id": "faction:" + cell.fac})
	st.emit("op", {"trace": not path.is_empty()})


func _set_stage(cid: int, n: int) -> void:
	var c: Dictionary = st.cards[cid]
	c.op.stage = n
	if c.has("jobs"):         # 除了花钱，还有一张卡能让他们撤：动手以前是巡逻警车，扣了人以后是偷拍照片。都不让下一次花钱涨价
		var by: String = "patrol" if int(c.op.held) == -1 else "photos"
		c.jobs = c.jobs.filter(func(j): return not ["patrol", "photos"].has(j.id))
		c.jobs.insert(1, {"id": by, "in": {by: 1}, "time": 0.0, "out": {}, "special": {"dismiss": 1}, "keep": true})
	var id := stage(cid)
	c.name = "@threat.%s.name" % id
	c.until = st.elapsed + float(Db.row("threats", id).timer)
	st.emit("seen", {"id": "threat:" + id})


## 这场行动还在场的执行人（hostile 卡）
func crew_of(cid: int) -> Array:
	return cards_of("hostile").filter(func(h): return st.cards[h].get("op", -1) == cid)


## 这一刻在那处设施里、能动手的自己人
func defenders(cid: int) -> Array:
	var site: int = st.cards[cid].op.site
	if not st.cards.has(site):
		return []
	return st.stacks[st.cards[site].stack].cards.filter(func(a):
		var c: Dictionary = st.cards[a]
		return c.type == "agent" and c.own and c.has("agent") and not st.sys.agents.blocked(a))


## 对方在这张卡上的武力
func theirs(cid: int) -> int:
	var op: Dictionary = st.cards[cid].op
	# 天上的眼睛：对方每抢到一个窗口，处处 +rival_add；你每有一份在轨资产，对方处处 -orbit_cut
	var sky: int = rival * int(Db.num("rival_add")) - cards_of("orbit").size() * int(Db.num("orbit_cut"))
	if op.kind == "defend":
		return maxi(1, sky + Combat.crew_force(crew_of(cid).map(func(h): return st.cards[h].foe) if op.get("shown", false) else op.crew))
	var base: int = Combat.crew_force(op.crew)
	if op.kind == "final":      # 梦里是他的地方：他和近卫都比醒着的时候强
		base = int(base * Db.num("final_mult"))
	return maxi(0, sky + base - int(op.get("cut", 0)))


## 我方现在算得上的武力：守的时候是设施里的人，打的时候是叠在卡上的人。梦里只有锚得住自己的人算数。
func ours(cid: int) -> int:
	var op: Dictionary = st.cards[cid].op
	var n: int = int(op.get("aid", 0))
	for a in (defenders(cid) if op.kind == "defend" else _fighters(cid)):
		if op.kind == "final" and not st.sys.agents.flags(a).has("no_dominate"):
			continue
		n += st.sys.agents.force(a, {"kind": op.kind})
	return n


## 一级到点了。
func _fire(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	var op: Dictionary = c.op
	if op.has("path"):
		_trace_step(cid)
		return
	var id := stage(cid)
	var hit: String = Db.row("threats", id).get("hit", "")
	var site: int = op.site if st.cards.has(op.site) else -1
	var guard := defenders(cid)
	if hit != "" and hit != "kill" and site != -1 and (not guard.is_empty() or int(op.get("aid", 0)) > 0):
		var result: String = Combat.band(ours(cid), theirs(cid))
		st.say(Loc.msg("log.fight." + result, [c.name]))
		for eid in crew_of(cid):
			st.emit("seen", {"id": "enemy:" + st.cards[eid].foe})
		_wound(guard, result)
		if result != "loss":
			if result == "crush":      # 压倒：留下一个活口
				var left := crew_of(cid)
				if not left.is_empty():
					var at: Vector2 = st.card_pos(cid)      # 来的只有一个人时，带走他这场行动就没了，先记下位置
					_capture(left[0], false)
					_combo("live_one", at)
			if st.cards.has(cid):
				_end_op(cid, true)
			return
	match hit:
		"":
			st.say(Loc.msg("log.op.recon", [st.cards[site].name]) if site != -1 else "@log.op.gone")
		"off":
			if site != -1:
				st.cards[site].off = st.elapsed + Db.num("cycle")
				st._fx("hit", st.card_center(site), st.card_center(site), "")
				st.say(Loc.msg("log.op.off", [st.cards[site].name]))
				_hit()
		"hold":
			var who := _victim(cid)
			if who == -1:
				st.say("@log.op.gone")
				_end_op(cid, false)
				return
			_hold(cid, who)
			_hit()
		"kill":
			var who: int = op.held
			if who != -1 and st.cards.has(who):
				if st.sys.agents.roster().size() >= int(Db.num("kill_min")):
					st.say(Loc.msg("log.op.kill", [st.cards[who].name]))
					st._fx("hit", st.card_center(who), st.card_center(who), "")
					st.sys.agents.hurt(who, 1.0)
					st._remove_card(who)
					op.held = -1
					st.emit("killed", {})
				else:
					st.say(Loc.msg("log.op.dumped", [st.cards[who].name]))
				_hit()
			_end_op(cid, false)
			return
	if site == -1 or op.stage + 1 >= _ladder().size():
		_end_op(cid, false)
		return
	_set_stage(cid, op.stage + 1)
	st._fx("hit", st.card_center(cid), st.card_center(cid), "")


func _hit() -> void:
	pressure += 1
	st.emit("lost", {})


## 负伤：压倒没人伤；险胜伤最弱的一个；落败都伤。
func _wound(who: Array, result: String) -> void:
	var down: Array = []
	if result == "edge" and not who.is_empty():
		var weak: int = who[0]
		for a in who:
			if st.sys.agents.force(a) < st.sys.agents.force(weak):
				weak = a
		down = [weak]
	elif result == "loss":
		down = who.duplicate()
	for a in who:
		if down.has(a):
			st.sys.agents.hurt(a, Db.num("hurt_time"))
		st.sys.agents.add_xp(a, int(Db.num("xp_fight")) if result != "loss" else 1, "force")


## 被带走的是谁：设施里的人优先，其次任何一个自由的人。只剩一个人时不动他。
func _victim(cid: int) -> int:
	var ag = st.sys.agents
	var free: Array = ag.roster().filter(func(a): return not ag.profile(a).get("held", false))
	if free.size() <= 1:
		return -1
	var site: int = st.cards[cid].op.site
	var pool: Array = st.stacks[st.cards[site].stack].cards.filter(func(a): return free.has(a))
	if pool.is_empty():
		pool = free
	var best: int = pool[0]       # 本事最大的那个最值得带走
	for a in pool:
		if _worth(a) > _worth(best):
			best = a
	return best


func _worth(a: int) -> int:
	var n := 0
	for k in st.sys.agents.ATTRS:
		n = maxi(n, st.sys.agents.attr(a, k))
	return n


func _hold(cid: int, who: int) -> void:
	var ag = st.sys.agents
	ag.hurt(who, 0.0)            # 手上的调查停掉
	ag.profile(who).held = true
	st.cards[cid].op.held = who
	_move_alone(who, st.card_pos(cid) + Vector2(0.0, Defs.CARD_H + 36.0))
	st.say(Loc.msg("log.op.hold", [st.cards[who].name]))
	st._fx("hit", st.card_center(who), st.card_center(who), "")
	st.emit("held", {"agent": who})


## 把一张卡从它那一摞里单拿出来，放到 near 附近
func _move_alone(cid: int, near: Vector2) -> void:
	st.take(0, cid)
	var ns: Dictionary = st.stacks[st.cards[cid].stack]
	ns.holder = 0
	var p: Vector2 = st._free_spot(near)
	ns.x = p.x
	ns.y = p.y


## 行动结束：执行人撤走，扣着的人放回来。won = 是被你挡下、拆掉或切断的。
func _end_op(cid: int, won: bool) -> void:
	var op: Dictionary = st.cards[cid].op
	for h in crew_of(cid):
		st._remove_card(h)
	if op.held != -1 and st.cards.has(op.held):
		st.sys.agents.profile(op.held).held = false
		st.sys.agents.hurt(op.held, Db.num("hurt_time"))
		_move_alone(op.held, st.card_pos(cid))
		st.say(Loc.msg("log.op.freed", [st.cards[op.held].name]))
	_eject_agents(cid)
	st._remove_card(cid)
	cool_t = Db.num("threat_gap")
	quiet_t = 0.0
	if won:
		heat = maxf(0.0, heat - Db.num("threat_cool"))
		st.say("@log.repelled")
		st.emit("repel", {})
	else:
		heat = maxf(0.0, heat - Db.num("threat_ignored"))


# ---------------------------------------------------------------- 对方的调查

## 他们能顺着查的线：有护照的特工和你的设施交替着排，至少两张。排不出来返回 []。
func _trace_path() -> Array:
	var ag = st.sys.agents
	var people: Array = ag.roster().filter(func(a): return not ag.profile(a).get("who", {}).is_empty() and not ag.profile(a).get("held", false))
	var places: Array = cards_of("base").filter(func(c): return st.cards[c].type != "safehouse")
	var out: Array = []
	var n: int = int(Db.num("trace_len"))
	while out.size() < n and not (people.is_empty() and places.is_empty()):
		var from: Array = people if (out.size() % 2 == 0 and not people.is_empty()) or places.is_empty() else places
		var pick: int = from[st.rng.randi_range(0, from.size() - 1)]
		from.erase(pick)
		out.append(pick)
	return out if out.size() >= 2 else []


## 线上还没查到的卡少了一张：线断了。
func _cut(cid: int) -> bool:
	var op: Dictionary = st.cards[cid].op
	for i in range(int(op.stage), op.path.size()):
		if not st.cards.has(op.path[i]):
			st.say("@log.trace_cut")
			st.emit("cut", {})
			_end_op(cid, true)
			return true
	return false


func _trace_step(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	var op: Dictionary = c.op
	var node: int = op.path[op.stage]
	st.say(Loc.msg("log.trace_step", [st.cards[node].name]))
	st._fx("hit", st.card_center(node), st.card_center(node), "")
	if op.stage + 1 < op.path.size():
		_set_stage(cid, op.stage + 1)
		return
	# 查到头了：两份证据直接落在他们手里
	for e in give("crime", int(Db.num("trace_evidence")), spot_in(zone("alert"))):
		_to_evidence(e)
	st.say("@log.trace_done")
	_hit()
	_end_op(cid, false)


# ---------------------------------------------------------------- 运力：发射窗口

## 发射窗口隔一阵开一个，限时。把一份载荷和现金叠上去，它就是你的一份在轨资产；
## 到点没人用，对方用了：从此他们的人处处强一截。
func _windows(dt: float) -> void:
	window_t -= dt
	if window_t <= 0.0 and cards_of("window").is_empty():
		window_t = Db.num("window_gap")
		var cid: int = give("window", 1, spot_in(zone("market")))[0]
		var c: Dictionary = st.cards[cid]
		c.until = st.elapsed + Db.num("window_life")
		c.jobs = [{"id": "launch", "in": {"payload": 1, "cash": int(Db.num("window_cash"))}, "time": 0.0, "out": {"orbit": 1}}]
		st.say("@log.window")
		st._fx("pan", st.card_center(cid), st.card_center(cid), "")
		st.emit("window", {})
	for cid in cards_of("window"):
		var c: Dictionary = st.cards[cid]
		var s: Dictionary = st.stacks[c.stack]
		if c.until <= st.elapsed and s.holder == 0 and not st.sys.economy.work.has(c.stack):
			_eject_agents(cid)
			st._fx("hit", st.card_center(cid), st.card_center(cid), "")
			st._remove_card(cid)
			rival = mini(rival + 1, int(Db.num("rival_max")))
			st.say("@log.window_lost")
			st.emit("rival", {})


# ---------------------------------------------------------------- 敌对特工

func _known_jobs() -> Array:
	return [{"id": "abduct", "in": {}, "need": {Catalog.LESSON + "abduct": 1}, "worker": "ops", "min": 2, "time": Db.num("abduct_time"), "out": {},
			"special": {"abduct": 1}, "keep": true},
		{"id": "kill", "in": {}, "need": {Catalog.LESSON + "wetwork": 1}, "worker": "ops", "min": 2, "time": Db.num("abduct_time"), "out": {},
			"special": {"kill": 1}, "keep": true}]


func _identify(hid: int, name := "") -> void:
	var h: Dictionary = st.cards[hid]
	if h.get("known", false):
		return
	_eject_agents(hid)          # 查明以后怎么处置，是下一个决定：人先撤下来
	h.known = true
	h.name = name if name != "" else st.sys.agents._passport().name
	h.jobs = _known_jobs()
	st.say(Loc.msg("log.identified", [h.name, "@enemy.%s.name" % h.foe]))
	st._fx("link", st.card_center(hid), st.card_center(hid), "")
	st.emit("seen", {"id": "enemy:" + h.foe})
	st.emit("identify", {})


## 这个人到了你手里。crime = 是你主动去绑的（留下违法行为）；守设施时抓到的活口不算。
func _capture(hid: int, crime: bool) -> void:
	var h: Dictionary = st.cards[hid]
	var op: int = h.get("op", -1)
	_identify(hid)
	_eject_agents(hid)
	h.type = "captive"
	h.own = true
	h.erase("op")
	h.charges = 1
	h.jobs = [{"id": "debrief", "in": {}, "worker": "social", "time": Db.num("debrief_time"), "out": {"intel": 2}, "charge": 1}]
	_move_alone(hid, st.card_pos(hid))
	st.say(Loc.msg("log.captured", [h.name]))
	if st.cards.has(op):
		for other in crew_of(op):      # 他认得一起来的人
			_identify(other)
	if crime:
		leave_crime(st.card_pos(hid), 1)
		add_heat(Db.num("heat_abduct"))
	st.emit("abduct", {})
	_check_foiled(op)


func _check_foiled(op: int) -> void:
	if st.cards.has(op) and crew_of(op).is_empty():
		var o: Dictionary = st.cards[op].op
		if o.has("path"):                      # 没舍一张卡，把来查的人全解决了
			var cell := _cell(o)
			if not cell.is_empty() and cell.down <= 0.0 and cell.strength > 1:
				cell.strength -= 1
			_combo("counter_trace", st.card_pos(op))
		elif Db.row("threats", stage(op)).get("hit", "") in ["", "off"] and pressure == int(o.get("p0", pressure)):
			_combo("first_move", st.card_pos(op))      # 对方还没得手一次，人就没了
		_end_op(op, true)


## 手法：一次打得漂亮的配合。给一点额外的东西，记进档案库。条件写在各处，给什么写在 combos.json。
func _combo(id: String, at: Vector2) -> void:
	var row: Dictionary = Db.row("combos", id)
	for t in row.get("gives", {}):
		give(t, int(row.gives[t]), at)
	st.say(Loc.msg("log.combo", ["@combo.%s.name" % id]))
	st._fx("link", at + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5, at + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5, "")
	st.emit("seen", {"id": "combo:" + id})
	st.emit("combo", {"id": id})


# ---------------------------------------------------------------- 违法行为和证据

func leave_crime(at: Vector2, n: int) -> void:
	if not feat("law"):
		return
	for cid in give("crime", n, at):
		var c: Dictionary = st.cards[cid]
		c.until = st.elapsed + Db.num("crime_life")
		c.grab = st.elapsed + Db.num("crime_grab")
		c.jobs = [{"id": "clean", "in": {"cash": 1}, "worker": "*", "time": Db.num("clean_time"), "out": {}, "charge": 1}, _fixer_job()]
		c.charges = 1
	st.say("@log.crime")
	st.emit("crime", {})


## 直接落在对方手里的证据（卖了不该卖的东西）。
func leave_evidence(at: Vector2, n: int) -> void:
	if n <= 0:
		return
	for cid in give("crime", n, at):
		_to_evidence(cid)
	st.say("@log.sold_evidence")


func _to_evidence(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	c.type = "evidence"
	c.name = "@card.evidence.name"
	c.erase("until")
	c.erase("grab")
	c.erase("charges")
	c.jobs = [{"id": "buy_back", "in": {"cash": int(Db.num("evidence_price")) + paid * 2}, "time": 0.0, "out": {},
		"special": {"erase": 1}, "keep": true}, _fixer_job()]
	add_law(Db.num("law_evidence"))
	st._fx("hit", st.card_center(cid), st.card_center(cid), "")
	st.emit("evidence", {})
	st.emit("seen", {"id": "card:evidence"})


func _crime_tick(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	if st.stacks[c.stack].holder != 0 or st.sys.economy.work.has(c.stack):
		return
	if c.grab <= st.elapsed and not _live().is_empty():      # 对方把它拿走了
		_to_evidence(cid)
		st.say("@log.evidence")
	elif c.until <= st.elapsed:
		st._remove_card(cid)


## 官方注意涨满：一处设施被查封。证据还在对方手里——不消掉，就一直封下去。
## 已经没有设施可封：带走一个人。
func _seal() -> void:
	var fac: Array = cards_of("base").filter(func(cid): return not st.sys.economy.dormant(cid))
	if not fac.is_empty():
		var cid: int = fac[st.rng.randi_range(0, fac.size() - 1)]
		st.cards[cid].off = st.elapsed + Db.num("cycle") * maxf(1.0, Db.num("seal_cycles") * float(cards_of("evidence").size()))      # 把柄越多，封得越久
		st._fx("hit", st.card_center(cid), st.card_center(cid), "")
		st.say(Loc.msg("log.sealed", [st.cards[cid].name]))
	else:
		st.say("@log.sealed_none")
		st.emit("left:sealed", {})
		st.sys.economy._walk_out(1)
	law = Db.num("law_max") * Db.num("seal_reset")
	st.emit("sealed", {})


# ---------------------------------------------------------------- 反击：目标和现场

func _init_target(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	var final: bool = c.type == "final"
	var live := _live()
	if live.is_empty():
		if cells.is_empty():
			_set_cells()
		for cl in cells:
			cl.down = 0.0
		live = cells
	if live.is_empty():      # 这一章没有敌对势力：目标作废
		st._remove_card(cid)
		return
	var cell: Dictionary = live[st.rng.randi_range(0, live.size() - 1)]
	var tier: int = int(st.sys.campaign.chapter().get("tier", 1)) + (int(Db.num("final_tier")) if final else 0)
	c.op = {"kind": "final" if final else "raid", "cell": cells.find(cell), "tier": tier, "cut": 0,
		"crew": _crew(cell.fac, 2 if final else 2 + (tier + 1) / 2, tier, final or cell.strength <= 1)}      # 梦里人少：头目和两个近卫
	if final:      # 梦里只有情报用得上
		c.jobs = [{"id": "scout", "in": {"intel": 1}, "time": 0.0, "out": {}, "special": {"scout": 1}, "keep": true}]
	if not final:
		c.name = Loc.msg("card.target.title", [cell_name(cell)])
		c.jobs = [{"id": "tamper", "in": {}, "worker": "tech", "method": "intrusion", "time": Db.num("tamper_time"), "out": {},
			"special": {"cut": int(Db.num("tamper_cut"))}, "keep": true},
			# 摸底：一份情报削它 1 点，最多削 2 + 档次 次
			{"id": "scout", "in": {"intel": 1}, "time": 0.0, "out": {}, "special": {"scout": 1}, "keep": true}]
		if feat("ties"):
			c.jobs.append(_muscle_job())
		if feat("army"):
			c.jobs.append(_heavy_job())


## 借来的人手：能出人的人脉叠上来，我方多这么多武力。
## 重火力支援：军方的人脉叠上来。
func _heavy_job() -> Dictionary:
	return {"id": "heavy", "in": {"#heavy": 1}, "time": 0.0, "out": {}, "special": {"aid": int(Db.num("heavy_force"))}, "keep": true}


func _muscle_job() -> Dictionary:
	return {"id": "muscle", "in": {"#muscle": 1}, "time": 0.0, "out": {}, "special": {"aid": int(Db.num("tie_force"))}, "keep": true}


## 能平事的人脉叠上来：这张违法行为或证据没了。
func _fixer_job() -> Dictionary:
	return {"id": "fix", "in": {"#fixer": 1}, "time": 0.0, "out": {}, "special": {"fix": 1}, "keep": true}


func _sortie(cid: int) -> bool:
	return Catalog.tagged(st.cards[cid].type, "sortie")


func _fighters(host: int) -> Array:
	return st.stacks[st.cards[host].stack].cards.filter(func(cid):
		var c: Dictionary = st.cards[cid]
		return c.type == "agent" and c.own and c.has("agent") and not st.agent_busy(cid))


func _eject_agents(host: int) -> void:
	var s: Dictionary = st.stacks[st.cards[host].stack]
	for cid in s.cards.duplicate():
		if cid != host:
			_move_alone(cid, Vector2(s.x, s.y + Defs.CARD_H + 36.0))


func accepts(cids: Array, target: int) -> int:
	var all: Array = st.stacks[target].cards + cids
	var hosts: Array = all.filter(func(cid): return _sortie(cid))
	if hosts.is_empty():
		return 0
	if hosts.size() > 1 or not st.cards[hosts[0]].has("op"):
		return -1
	var hc: Dictionary = st.cards[hosts[0]]
	if hc.op.has("path"):          # 对方的调查：只收线上还没查到的卡
		var ahead: Array = hc.op.path.slice(int(hc.op.stage))
		return 1 if all.all(func(cid): return cid == hosts[0] or ahead.has(cid)) else -1
	var want := {}
	for job in hc.get("jobs", []):
		for t in job["in"]:
			want[t] = true
	var agents := 0
	for cid in all:
		if cid == hosts[0]:
			continue
		var c: Dictionary = st.cards[cid]
		if c.type == "agent" and c.own and not st.sys.agents.blocked(cid):
			if hc.op.kind == "defend":
				return -1          # 守是把人放进那处设施，不是叠在这张卡上
			agents += 1
		elif not want.keys().any(func(k): return st.sys.economy._is(c.type, k)):
			return -1
	return 1 if agents <= int(Db.num("sortie_max")) else -1


## 把线上的一张卡叠到对方的调查上：这张卡没了。特工是灭口，设施是销毁（折一点现金回来）。
func on_stack(sid: int, cids: Array) -> void:
	var host := -1
	for cid in st.stacks[sid].cards:
		if st.cards[cid].type == "threat" and st.cards[cid].get("op", {}).has("path"):
			host = cid
	if host == -1:
		return
	var at: Vector2 = st.card_pos(host)
	for cid in cids:
		if cid == host or not st.cards.has(cid):
			continue
		var c: Dictionary = st.cards[cid]
		if c.has("agent"):
			st.say(Loc.msg("log.cut.agent", [c.name]))
			st.sys.agents.hurt(cid, 1.0)
			st.emit("silenced", {})
		else:
			st.say(Loc.msg("log.cut.site", [c.name]))
			give("cash", int(Db.num("scrap_cash")), at)
			st.emit("scrapped", {})
		st._fx_cards("in", [cid], at)
		st._remove_card(cid)
	_cut(host)


## 点一下行动目标：叠在上面的特工动手，当场结算。点一下现场：销毁。
func open(cid: int, _peer: int) -> bool:
	var c: Dictionary = st.cards[cid]
	if c.type == "site":
		_raze(cid)
		return true
	if not _sortie(cid) or not c.has("op"):
		return false
	if c.op.kind == "defend":
		return true
	var who := _fighters(cid)
	if who.is_empty():
		return true
	_engage(cid, who)
	return true


func _engage(cid: int, who: Array) -> void:
	var c: Dictionary = st.cards[cid]
	var op: Dictionary = c.op
	var cell := _cell(op)
	var fac: String = cell.get("fac", "brokers")
	var result: String = Combat.band(ours(cid), theirs(cid))
	st.emit("seen", {"id": "faction:" + fac})
	for eid in op.crew:
		st.emit("seen", {"id": "enemy:" + eid})
	st.say(Loc.msg("log.fight." + result, [c.name]))
	_wound(who, result)
	var at: Vector2 = st.card_pos(cid)
	if op.kind == "final":
		_eject_agents(cid)
		if result != "loss":
			st._remove_card(cid)
			st.emit("final", {})
		else:
			st.say("@log.raid_failed")
		return
	var aid: int = int(op.get("aid", 0))
	var cut: int = int(op.get("cut", 0))
	var lent: bool = result != "loss" and aid > 0 and Combat.band(ours(cid) - aid, theirs(cid)) == "loss"
	if not lent:           # 靠借来的人手打赢的：账不记在你头上
		add_heat(Db.num("heat_raid"))
	if result == "loss":
		_eject_agents(cid)
		st.say("@log.raid_failed")
		return
	if lent:
		_combo("borrowed_knife", st.card_pos(cid))
	if cut > 0 and Combat.band(ours(cid), theirs(cid) + cut) == "loss":
		_combo("soft_target", st.card_pos(cid))        # 不先削它，这一仗打不下来
	if op.get("again", false):      # 援兵也打退了：这地方到此为止
		give("cash", 3 + int(op.tier), at)
		st.say("@log.site_held")
		_eject_agents(cid)
		st._remove_card(cid)
		return
	give("cash", 2 + int(op.tier), at)
	if feat("intel"):
		give("intel", 1, at)
	for t in Db.row("factions", fac).get("loot", {}):
		give(t, int(Db.row("factions", fac).loot[t]), at)
	if result == "crush":
		_combo("clean_sweep", at)                 # 压倒：不留痕迹
	else:
		leave_crime(at, 1)
	st.say("@log.raid_won")
	st.emit("raid", {})
	st.emit("loot", {"tier": op.tier})
	if not cell.is_empty() and cell.down <= 0.0:
		cell.strength -= 1
		if cell.strength <= 0:
			cell.down = Db.num("cell_respawn")
			give("cash", 4 + int(op.tier), at)
			st.say(Loc.msg("log.dismantled", [cell_name(cell)]))
			st.emit("dismantle", {"fac": cell.fac})
	# 打下来的地方留在桌上：深挖，或者销毁
	_eject_agents(cid)
	c.type = "site"
	c.name = Loc.msg("card.site.title", [cell_name(cell) if not cell.is_empty() else ""])
	op.kind = "site"
	op.alarm = 0
	c.jobs = [{"id": "dig", "in": {}, "worker": "*", "time": Db.num("dig_time"), "out": {}, "special": {"dig": 1}, "keep": true}]
	st.emit("seen", {"id": "card:site"})


func _raze(cid: int) -> void:
	_eject_agents(cid)
	st._fx("hit", st.card_center(cid), st.card_center(cid), "")
	st._remove_card(cid)
	st.say("@log.razed")
	st.emit("raze", {})


## 在现场挖了一次：拿一样东西，援兵近一步。挖到头，援兵到了，在场的人当场接战。
func _dig(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	var op: Dictionary = c.op
	var loot: Array = Db.val("dig_loot", [["cash", 3]])
	var got: Array = loot[mini(int(op.alarm), loot.size() - 1)]
	give(str(got[0]), int(got[1]), st.card_pos(cid))
	op.alarm += 1
	st.emit("dig", {})
	if op.alarm < int(Db.num("dig_max")):
		if not op.get("covered", false) and c.jobs.size() == 1:      # 援兵动了才有得退；同一处只骗得过一次
			c.jobs.append({"id": "courier", "in": {"courier": 1}, "time": 0.0, "out": {}, "special": {"cover": 1}, "keep": true})
		return
	var cell := _cell(op)
	c.type = "target"
	op.kind = "raid"
	op.again = true
	op.cut = 0
	op.crew = _crew(cell.get("fac", "brokers"), 3 + int(op.tier), int(op.tier) + 1, false)
	c.jobs = [_muscle_job()] if feat("ties") else []
	c.name = "@card.target.again"
	st.say("@log.reinforced")
	st._fx("hit", st.card_center(cid), st.card_center(cid), "")
	var who: Array = st.stacks[c.stack].cards.filter(func(a): return st.cards[a].type == "agent" and st.cards[a].own and not st.sys.agents.blocked(a))
	if not who.is_empty():
		_engage(cid, who)


func on_event(ev: String, d: Dictionary) -> void:
	match ev:
		"chapter":
			_set_cells()
			if d.has("reveal"):
				revealed[d.reveal] = true
		"theater":
			if cells.is_empty():      # 换了行动区，对方的网还是那几张：打到一半的不会回满
				_set_cells()
		"feature":
			if d.id == "threat":
				cool_t = Db.num("threat_first")
				quiet_t = Db.num("threat_gap") * 1.2 - cool_t      # 头一次不等敌意涨上来：说来就来
		"probe":
			add_heat((Db.num("heat_stake") if d.stake else Db.num("heat_probe")) * st.sys.agents.stat(d.agent, "heat", 1.0))
		"ally":
			add_heat(Db.num("heat_bribe"))
		"debt":
			add_heat(Db.num("heat_debt") * float(d.n))
		"cycle":
			add_heat(Db.num("heat_cycle"))
			add_law(Db.num("law_cycle") * float(cards_of("evidence").size()))
			if law >= Db.num("law_max"):
				_seal()
		"job:cool":
			heat = maxf(0.0, heat - float(d.n))
		"job:dismiss":
			if st.cards.has(d.host):
				if d.job.id == "buyoff":
					paid += 1
					st.emit("bought", {})
				st.say("@log.threat_bought" if d.job.id == "buyoff" else "@log.threat_" + str(d.job.id))
				_end_op(d.host, false)
		"job:identify":
			if st.cards.has(d.host):
				_identify(d.host)
		"case":                  # 追查执行人的案子结了：答案那个人就是他
			var hunted: int = int(st.cases.get(d.key, {}).get("hunt", -1))
			if hunted != -1 and st.cards.has(hunted):
				for hid in crew_of(hunted):
					if st.cards[hid].get("lead", false):
						_identify(hid, str(d.obj.name))
		"job:abduct":
			if st.cards.has(d.host):
				_capture(d.host, true)
		"job:kill":
			if st.cards.has(d.host):
				var op: int = st.cards[d.host].get("op", -1)
				var at: Vector2 = st.card_pos(d.host)
				st.say(Loc.msg("log.killed", [st.cards[d.host].name]))
				_eject_agents(d.host)
				st._remove_card(d.host)
				leave_crime(at, 2)
				add_heat(Db.num("heat_kill"))
				st.emit("kill", {})
				if st.cards.has(op):          # 领头的没了，没人供出剩下的：退回盯梢的办法
					for hid in crew_of(op):
						if not st.cards[hid].get("known", false) and st.cards[hid].get("jobs", []).is_empty():
							st.cards[hid].jobs = [{"id": "identify", "in": {}, "need": {Catalog.LESSON + "tail": 1}, "worker": "probe",
								"time": Db.num("identify_time"), "out": {}, "special": {"identify": 1}, "keep": true}]
				_check_foiled(op)
		"job:erase":
			if st.cards.has(d.host):
				paid += 1
				st._remove_card(d.host)
				law = maxf(0.0, law - Db.num("law_evidence"))
				st.emit("erase", {})
		"job:aid":
			if st.cards.has(d.host) and st.cards[d.host].has("op"):
				st.cards[d.host].op.aid = int(st.cards[d.host].op.get("aid", 0)) + int(d.n)
				st.emit("muscle", {})
		"job:fix":
			if st.cards.has(d.host):
				if st.cards[d.host].type == "evidence":
					law = maxf(0.0, law - Db.num("law_evidence"))
				st._remove_card(d.host)
				st.emit("fixed", {})
		"job:scout":
			if st.cards.has(d.host) and st.cards[d.host].has("op"):
				var c: Dictionary = st.cards[d.host]
				c.op.cut = int(c.op.get("cut", 0)) + 1
				c.op.scouted = int(c.op.get("scouted", 0)) + 1
				if c.op.scouted >= 2 + int(c.op.tier):
					c.jobs = c.jobs.filter(func(j): return j.id != "scout")
				st.emit("scout", {})
		"job:cut":
			if st.cards.has(d.host) and st.cards[d.host].has("op"):
				var c: Dictionary = st.cards[d.host]
				c.op.cut = int(c.op.get("cut", 0)) + int(d.n)
				c.jobs = c.jobs.filter(func(j): return j.id != "tamper")          # 同一处只能削一次
				st.say(Loc.msg("log.tampered", [c.name]))
				st.emit("tamper", {})
		"job:dig":
			if st.cards.has(d.host):
				_dig(d.host)
		"job:cover":
			if st.cards.has(d.host):
				var c: Dictionary = st.cards[d.host]
				c.op.alarm = maxi(0, int(c.op.alarm) - int(d.n))
				c.op.covered = true
				c.jobs = c.jobs.filter(func(j): return j.id != "courier")
				st.say("@log.covered")
				st.emit("cover", {})


func debug(cmd: String, arg: Variant) -> void:
	match cmd:
		"heat":
			heat = clampf(float(arg), 0.0, Db.num("heat_max"))
		"threat", "trace":
			if feat("threat") and not _live().is_empty() and cards_of("threat").is_empty():
				_raise(cmd == "trace")
		"expire":
			for cid in cards_of("threat"):
				st.cards[cid].until = st.elapsed
		"aid":        # 测试用：桌上每一处要动手的地方，我方凭空多出这么多武力
			for cid in cards_of("sortie"):
				if st.cards[cid].has("op"):
					st.cards[cid].op.aid = int(arg)


# ---------------------------------------------------------------- 同步

func _band(cid: int) -> String:
	return Combat.band(ours(cid), theirs(cid))


func _left(c: Dictionary) -> int:
	return int(maxf(0.0, c.until - st.elapsed))


## 这场行动现在冲着哪张卡：被盯上的设施；要灭口时是扣着的那个人；调查时是正在查的那一张。没有了返回 -1。
func aim(cid: int) -> int:
	var op: Dictionary = st.cards[cid].op
	var to: int = op.path[op.stage] if op.has("path") else (op.held if stage(cid) == "kill" and op.held != -1 else op.site)
	return to if st.cards.has(to) else -1


func note(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if c.type == "site":
		return "%s\n%s" % [Loc.msg("note.alarm", [int(c.op.alarm), int(Db.num("dig_max"))]), "@note.raze"]
	if c.type == "crime":
		return Loc.msg("note.grab", [int(maxf(0.0, c.grab - st.elapsed))])
	if not _sortie(cid):
		return null
	if not c.has("op"):
		return ""
	if c.op.has("path"):
		return Loc.msg("threat.trace.now", [c.op.names[c.op.stage], _left(c)])
	if c.op.kind == "defend":
		var to := aim(cid)
		return Loc.msg("threat.%s.now" % stage(cid), [st.cards[to].name if to != -1 else "", _left(c)])
	return Loc.msg("note.go", ["@band." + _band(cid)]) if not _fighters(cid).is_empty() else "@note.need_agents"


func face(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if c.type == "site":
		return ["site", "", [[["alarm", "%d/%d" % [int(c.op.alarm), int(Db.num("dig_max"))]]]]]
	if c.type == "crime":
		return ["crime", "", [[["time", int(maxf(0.0, c.grab - st.elapsed))]]]]
	if not _sortie(cid):
		return null
	if not c.has("op"):
		return [c.type, "", []]
	var rows: Array = []
	if c.op.has("path"):
		return [c.type, "", [[["time", _left(c)]], [["stage.trace", "%d/%d" % [int(c.op.stage), c.op.path.size()]]]]]
	if c.op.kind == "defend":
		rows.append([["time", _left(c)], ["stage." + stage(cid), ""]])
		rows.append([["foe", theirs(cid)]])
		rows.append([["blade", ours(cid)], ["band." + _band(cid), ""]] if not defenders(cid).is_empty() else [["agent", 0]])
		return [c.type, "", rows]
	rows.append([["foe", theirs(cid)]])
	rows.append([["blade", ours(cid)], ["band." + _band(cid), ""]] if not _fighters(cid).is_empty() else [["agent", 0]])
	return [c.type, "", rows]


func card_extra(cid: int, ex: Dictionary) -> void:
	var c: Dictionary = st.cards[cid]
	if c.type == "hostile":
		ex["fl"] = "@enemy.%s.flavor" % c.foe if c.get("known", false) else "@card.hostile.flavor"
		return
	if not _sortie(cid) or not c.has("op"):
		return
	var op: Dictionary = c.op
	var cell := _cell(op)
	var defend: bool = op.kind == "defend"
	var has_team: bool = not (defenders(cid) if defend else _fighters(cid)).is_empty()
	var e := {"kind": op.kind, "tier": op.tier, "who": "" if cell.is_empty() else cell_name(cell),
		"crew": crew_of(cid).filter(func(h): return st.cards[h].get("known", false)).map(func(h): return st.cards[h].foe) if defend and op.get("shown", false) else op.crew,
		"theirs": theirs(cid), "ours": ours(cid), "band": _band(cid) if has_team else ""}
	if defend:
		var id := stage(cid)
		e["left"] = maxf(0.0, c.until - st.elapsed)
		e["frac"] = clampf((c.until - st.elapsed) / float(Db.row("threats", id).timer), 0.0, 1.0)
		e["loss"] = Loc.msg("threat.%s.loss" % id, [int(Db.num("cycle"))])
		ex["use"] = "@threat.%s.use" % id
		ex["fl"] = "@threat.%s.flavor" % id
		if op.has("path"):
			e["path"] = op.names
			e["at"] = int(op.stage)
			e["ids"] = op.path
	ex["sortie"] = e


func snapshot(d: Dictionary) -> void:
	if not feat("threat"):
		d["threat"] = {}
		return
	for cid in cards_of("threat"):          # 行动连到它盯上的那张卡，线上走的是还剩多久
		var c: Dictionary = st.cards[cid]
		if not c.has("op"):
			continue
		var id := stage(cid)
		point(d, cid, aim(cid), "@threat.%s.tag" % id, clampf(1.0 - (c.until - st.elapsed) / float(Db.row("threats", id).timer), 0.0, 1.0))
		if c.op.has("path"):                # 对方的调查：后面还要查谁，一张连一张
			for i in range(int(c.op.stage), c.op.path.size() - 1):
				point(d, c.op.path[i], c.op.path[i + 1], "", -1.0, i + 1)
	var list: Array = []
	for c in cells:
		list.append([cell_name(c), "@faction.%s.kind" % c.fac, c.strength, c.max, c.down > 0.0])
	d["threat"] = {"heat": heat / Db.num("heat_max"), "at": Db.num("threat_at") / Db.num("heat_max"), "cells": list,
		"pressure": pressure, "rival": rival}
	if feat("law"):
		d.threat["law"] = law / Db.num("law_max")
