extends "res://core/ops/module.gd"
## 成长：结案的成果、三选一、人情债。
##
## 成果：结案不给现金，给查到的那一类东西。给什么只看答案是哪一类对象（tuning.outcome），案子越深给得越多。
##   组织 → 一张人脉，哪一种看它的行业（tuning.tie_of）。
## 三选一（choice 卡）：一张卡在某个时刻摆出三个选项，点一个就定了，其余两个撤掉。
##   选项只决定这件事办成以后额外多出什么，不管这件事本身成不成。用在两处：
##   选的办法和别的事一样：把那张选项叠到它的主人（案卷、人才）身上。
##   假说（立案时选）——结案后额外给哪一路的东西，同时带来哪一种麻烦（hypos.json）；
##   入会考核（接触谈成以后选）——见 core/ops/agents.gd；
##   三样里有的是永久加成（special 里 perk_ 开头的）：库存上限、人手上限、买价、订单多付，这一局一直有效。
##   送上门的三样（boon）——开局打开遗物时一次，之后每发完一次薪水一次：三样东西里留一样，叠到安全屋上。
##   选项的写法：{id, ok（过不过得了，事先看得见）}；摆出来用 offer()，被点了发 "pick" 事件。
## 人情债（favor 卡）：选“为人”那一路带来的。限时内派一个人去还；不还，手上少一张人脉。

var hypo := {}        # 案子 -> 选了哪种假说
var perks := {}       # 这一局攒下的永久加成：名字 -> 加多少（store 库存上限、crew 人手上限，其余的名字算进全队的数）


func reset() -> void:
	hypo = {}
	perks = {}
	taught = {}


func dump() -> Dictionary:
	return {"hypo": hypo, "taught": taught, "perks": perks}


func restore(d: Dictionary) -> void:
	hypo = d.get("hypo", {})
	taught = d.get("taught", {})
	perks = d.get("perks", {})


# ---------------------------------------------------------------- 三选一

## 摆出选项。owner = 这次选择属于谁（一个案子的 key，或一张卡的 id）。
func offer(group: String, owner: Variant, opts: Array, near: Vector2) -> void:
	var i := 0
	for o in opts:
		var cid: int = give("choice", 1, near + Vector2(i * (Defs.CARD_W + 16.0), 0.0))[0]
		var c: Dictionary = st.cards[cid]
		c.pick = {"group": group, "owner": owner, "opt": o.id, "ok": o.get("ok", true)}
		c.name = boon_text(o.id) if group == "boon" else "@%s.%s.name" % [group, o.id]
		i += 1
	st.emit("choice", {"group": group})


func _choices(group: String, owner: Variant) -> Array:
	return cards_of("choice").filter(func(cid): return st.cards[cid].pick.group == group and st.cards[cid].pick.owner == owner)


func withdraw(group: String, owner: Variant) -> void:
	for cid in _choices(group, owner):
		st._remove_card(cid)


## 选项属于哪张卡：案子的案卷，或者那个人才
func _owner_card(p: Dictionary) -> int:
	if p.owner is String:
		return int(st.cases[p.owner].card) if st.cases.has(p.owner) else -1
	return int(p.owner)


## 选，就是把那张选项叠到它的主人身上。别的地方不收选项。
func accepts(cids: Array, target: int) -> int:
	var all: Array = st.stacks[target].cards + cids
	if not all.any(func(cid): return st.cards[cid].type == "choice"):
		return 0
	if cids.size() != 1 or st.cards[cids[0]].type != "choice":
		return -1
	var p: Dictionary = st.cards[cids[0]].pick
	if p.group == "hypo" and not p.ok:
		return -1
	return 1 if st.stacks[target].cards.has(_owner_card(p)) else -1


func on_stack(_sid: int, cids: Array) -> void:
	for cid in cids:
		if st.cards.has(cid) and st.cards[cid].type == "choice":
			var p: Dictionary = st.cards[cid].pick
			st._fx_cards("in", [cid], st.card_pos(_owner_card(p)))
			withdraw(p.group, p.owner)
			st.emit("pick", p)
			st.emit("pick:" + str(p.group), {})


func tick(_dt: float) -> void:
	for cid in cards_of("choice"):          # 主人没了，选项跟着撤
		var p: Dictionary = st.cards[cid].pick
		var alive: bool = st.cases.has(p.owner) and not st.cases[p.owner].solved if p.owner is String else st.cards.has(p.owner)
		if not alive:
			st._remove_card(cid)
	for cid in cards_of("favor"):
		var c: Dictionary = st.cards[cid]
		if c.until <= st.elapsed and st.stacks[c.stack].holder == 0 and not st.sys.economy.work.has(c.stack):
			var ties: Array = cards_of("tie")
			if not ties.is_empty():
				st._remove_card(ties[0])
			st.say("@log.favor_lapsed")
			st._remove_card(cid)
			st.emit("lapsed", {})


# ---------------------------------------------------------------- 送上门的三样

## 一样东西写成字：给的卡和张数，或者那件事的名字
func boon_text(id: String) -> String:
	var b: Dictionary = Db.row("boons", id)
	return st.sys.economy.gives_msg({"out": b.get("gives", {}), "special": b.get("special", {})})


## 摆出三样，只能留一样（boons.json：按章数和已经解锁的功能筛，按权重抽，不重样）。
## owner = 把选中的那张叠到哪张卡上。上一回没挑的先撤掉。
func draw_boons(owner: int) -> void:
	if not st.cards.has(owner):
		return
	withdraw("boon", owner)
	var pool: Array = []
	for id in Db.ids("boons"):
		var b: Dictionary = Db.row("boons", id)
		if st.sys.campaign.rank() < int(b.get("min", 0)) or (b.has("feat") and not feat(b.feat)):
			continue
		for k in int(b.get("w", 1)):
			pool.append(id)
	var opts: Array = []
	while opts.size() < 3 and not pool.is_empty():
		var id: String = pool[st.rng.randi_range(0, pool.size() - 1)]
		pool = pool.filter(func(x): return x != id)
		opts.append({"id": id})
	if opts.size() < 2:
		return
	offer("boon", owner, opts, st.card_pos(owner) + Vector2(0.0, -(Defs.CARD_H + 20.0)))
	st.emit("boon", {})


## 查到的东西不白给：桌上多一张「可下手」，要派人去拿，只等一阵子。拿什么按查到的是哪一类（tuning.mark_jobs）。
func _mark(kind: String, name: String, sub := "") -> void:
	var row: Dictionary = Db.val("mark_jobs", {}).get(kind, {}).duplicate(true)
	if kind == Defs.THING and not _thing_gives(sub).is_empty():      # 偷药得药，偷武器得武器：和结案得到的是同一张表
		row.out = _thing_gives(sub)
	if row.is_empty() or cards_of("mark").size() >= int(Db.num("mark_max")):
		return
	var cid: int = give("mark", 1, home())[0]
	var c: Dictionary = st.cards[cid]
	c.eid = ""
	c.pic = str(row.out.keys()[0])
	c.name = Loc.msg("card.mark.title", [name])
	var job: Dictionary = row.duplicate(true)
	job["id"] = "steal"
	job["in"] = {}
	job["special"] = {"steal": 1}
	job["min"] = 1 + st.sys.campaign.rank() / int(Db.num("mark_min_step"))      # 越往后越难下手：要够格的人，或者给他配上家伙
	c.jobs = [job]
	c.until = st.elapsed + Db.num("mark_life")
	st.emit("mark", {})


func _boon_note(c: Dictionary) -> String:
	return Loc.msg("note.boon", [st.cards[int(c.pick.owner)].name if st.cards.has(int(c.pick.owner)) else ""])


func _boon(id: String, at: Vector2) -> void:
	var b: Dictionary = Db.row("boons", id)
	for t in b.get("gives", {}):
		give(t, int(b.gives[t]), at)
		st.emit("seen", {"id": "card:" + t})
	for k in b.get("special", {}):
		if str(k).begins_with("perk_"):          # 永久加成：这一局一直有效，可以叠加
			var name: String = str(k).substr(5)
			perks[name] = float(perks.get(name, 0.0)) + float(b.special[k])
			st.say(Loc.msg("log.perk", [Loc.msg("special." + str(k), [b.special[k]])]))
			st.emit("perk", {})
			continue
		match k:
			"talent":
				st.sys.agents.spawn_talent(spot_in(zone("market")))
			"cool":
				st.sys.threat.add_heat(-float(b.special[k]))
			"xp":
				for cid in st.sys.agents.able():
					st.sys.agents.add_xp(cid, int(b.special[k]))


# ---------------------------------------------------------------- 成果和假说

## 一个组织给的是哪一种人脉
func tie_for(sub: String) -> String:
	return str(Db.val("tie_of", {}).get(sub, Db.val("tie_default", "tie_gang")))


## 给一条人脉。人脉是消耗品，用一次就没；同一种只留一张，新的来了旧的自动变卖（见 module.give）。
func give_tie(type: String, near: Vector2, from: Variant = null) -> void:
	give(type, 1, near, from)


func _outcome(key: String, at: Vector2, obj: Dictionary, depth: int) -> void:
	var bonus: int = 1 if depth >= 3 else 0
	if obj.kind == "org":      # 人脉这种卡出现以前，先给档案
		if feat("ties"):
			give_tie(tie_for(str(obj.get("sub", ""))), at)
		else:
			give("intel" if feat("intel") else "supplies", 2, at)
	var loot := _loot(obj)
	for t0 in loot:
		var t: String = t0 if feat("intel") or t0 != "intel" else "supplies"      # 情报这种卡出现以前，先折成物资：调查不直接给钱
		var got: Array = give(t, int(loot[t0]) + bonus, at)
		if t == "account":          # 查到的这笔钱：就叫它在板上的名字。每个账户配一张银行卡（同一张表里），一次取空
			for cid in got:
				st.cards[cid].name = obj.name
	st.emit("outcome", {"kind": obj.kind})
	var h: String = hypo.get(key, "")
	hypo.erase(key)
	withdraw("hypo", key)
	if h == "":
		return
	var row: Dictionary = Db.row("hypos", h)
	for t in row.get("gives", {}):
		give(t, int(row.gives[t]) + bonus, at)
	if row.has("tie"):
		give_tie(str(row.tie), at)
	if row.has("heat"):
		st.sys.threat.add_heat(float(row.heat))
	if row.has("law"):
		st.sys.threat.add_law(float(row.law))
	if row.has("favor"):
		for cid in give("favor", 1, at):
			var c: Dictionary = st.cards[cid]
			c.until = st.elapsed + float(row.favor)
			c.charges = 1
			c.jobs = [{"id": "repay", "in": {}, "worker": "*", "time": Db.num("favor_time"), "out": {}, "charge": 1}]
	st.say(Loc.msg("log.hypo", ["@hypo.%s.name" % h]))
	st.emit("hypo:" + h, {})


## 事情教会人：第一次做成某件事，留下一份教材。
var taught := {}


func _teach(ev: String) -> void:
	var m: String = str(Db.val("lesson_on", {}).get(ev, ""))
	if m == "" or taught.has(ev) or not feat("drill"):
		return
	taught[ev] = true
	give(Catalog.LESSON + m, 1, home())
	st.say(Loc.msg("log.taught", ["@method.%s.name" % m]))
	st._fx("link", st.card_pos(st.office), st.card_pos(st.office), "")


func on_event(ev: String, d: Dictionary) -> void:
	_teach(ev)
	if ev == "clue" and feat("outcome"):      # 翻开线索，查到的那样东西成了一处可以下手的地方：头几条每条都有，之后每隔几条一处
		var n: int = st.sys.campaign.count("clue")
		if n <= int(Db.num("mark_free")) or n % int(Db.num("mark_every")) == 0:
			_mark(str(d.kind), str(d.get("name", "")), str(d.get("sub", "")))
		return
	if ev == "cycle" and not cards_of("hot_cash").is_empty():      # 被追踪的钱压在手里：每个周期招来注意
		st.sys.threat.add_heat(Db.num("heat_hot") * cards_of("hot_cash").size())
	if ev == "job:steal":                     # 拿了别人的东西：留下痕迹
		# 留多少痕迹看是谁去的：压制器、消音器、伪装都管用
		st.sys.threat.add_heat(Db.num("heat_steal") * st.sys.agents.stat(int(d.worker), "heat", 1.0) if st.cards.has(int(d.get("worker", -1))) else Db.num("heat_steal"))
		return
	if ev == "job:bequest":
		st.say("@log.bequest")
		draw_boons(d.host)
		return
	if ev == "case" and feat("boon"):          # 奖励是挣来的：每结够几个案子（tuning.boon_cases），送上门三样，留一样
		var at: Array = cards_of(str(Db.val("boon_at", "")))
		at.sort()
		if not at.is_empty() and st.solved % int(Db.num("boon_cases")) == 0:
			draw_boons(at[0])
	match ev:
		"case_open":
			if feat("hypo"):
				var opts: Array = []
				for id in Db.ids("hypos"):
					opts.append({"id": id, "ok": true})
				offer("hypo", d.key, opts, st.card_pos(st.cases[d.key].card) + Vector2(0.0, -(Defs.CARD_H + 20.0)))
		"feature":          # 假说刚开：手上还没结的案子补上
			if d.id == "hypo":
				for key in st.cases:
					if not st.cases[key].solved and st.cards.has(st.cases[key].card):
						on_event("case_open", {"key": key})
		"pick":
			if d.group == "hypo":
				hypo[d.owner] = d.opt
			elif d.group == "boon":
				_boon(str(d.opt), st.card_pos(int(d.owner)) if st.cards.has(int(d.owner)) else home())
		"case":
			if feat("outcome"):
				_outcome(d.key, d.at, d.obj, int(d.depth))


func note(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if c.type == "choice":
		return _boon_note(c) if c.pick.group == "boon" else "@%s.%s.desc" % [c.pick.group, c.pick.opt]
	if c.type == "favor":
		return Loc.msg("note.left", [int(maxf(0.0, c.until - st.elapsed))])
	if c.type == "hostile" and not c.get("known", false) and c.get("jobs", []).is_empty():
		return "@note.hunt" if c.get("lead", false) else "@note.hunt_mate"          # 他是谁，要去线索板上查
	if c.type == "case" and feat("outcome") and st.cases.has(c.case):      # 边界先说清：问什么、至少几步、结案得什么
		var cs: Dictionary = st.cases[c.case]
		if cs.has("hunt"):
			return "%s\n%s\n%s\n%s" % [cs.q, "@note.case_lit" if st.lit(c.case) else Loc.msg("note.case_steps", [int(cs.get("depth", 1))]), "@note.hunt_case", st.sys.intrigue.case_note(c.case)]
		var why: String = st.sys.intrigue.case_note(c.case)
		return "%s\n%s%s" % [cs.q, "@note.case_lit" if st.lit(c.case) else Loc.msg("note.case_steps", [int(cs.get("depth", 1))]), "\n" + why if why != "" else ""]
	if c.type == "person" and c.obj >= 0 and not st.allies.has(c.obj) and st.paid > 0:      # 收买换来什么，写在他身上
		var lend := _lends(c.obj)
		if lend != "":
			return Loc.msg("note.bribe_lend", [st.price(c.obj), "@card.%s.name" % lend])
		return Loc.msg("note.bribe", [st.price(c.obj)])
	return null


## 成果按哪一类算：对象身上标了 cls 的（账户以外的物件）按 cls，别的按种类。
static func _loot_kind(obj: Dictionary) -> String:
	return str(obj.get("cls", obj.kind))


## 账户以外的物件按它是哪一种东西给卡（tuning.thing_gives）：取第一条已经用得上的（feat）。一条都用不上返回 {}。
func _thing_gives(sub: String) -> Dictionary:
	for row in Db.val("thing_gives", {}).get(sub, []):
		if not row.has("feat") or feat(row.feat):
			return row.out
	return {}


## 查到这样东西得到什么：{种类: 几张}。物件没有对得上又用得上的，就按这一类给（tuning.outcome）。
func _loot(obj: Dictionary) -> Dictionary:
	if _loot_kind(obj) == Defs.THING:
		var own := _thing_gives(str(obj.get("sub", "")))
		if not own.is_empty():
			return own
	return Db.val("outcome", {}).get(_loot_kind(obj), {})


## 结案会得到的东西：[[种类, 几张], …]。只看答案是哪一类对象，和 _outcome 用同一张表。
func case_gives(key: String) -> Array:
	var cs: Dictionary = st.cases[key]
	var obj: Dictionary = st.world.objs[cs.answer_obj]
	var bonus: int = 1 if int(cs.get("depth", 1)) >= 3 else 0
	var out: Array = []
	if obj.kind == "org":
		out.append([tie_for(str(obj.get("sub", ""))), 1] if feat("ties") else ["intel" if feat("intel") else "supplies", 2])
	var loot := _loot(obj)
	for t0 in loot:
		out.append([t0 if feat("intel") or t0 != "intel" else "supplies", int(loot[t0]) + bonus])
	return out


## 这个人有席位的那家组织，会借出哪种设施（没有、或者已经借到了，返回 ""）。
func _lends(obj: int) -> String:
	if not feat("rights"):
		return ""
	for eid in st.world.adj.get(obj, []):
		var e: Dictionary = st.world.edges[eid]
		if not (Defs.RELS[e.rel].get("seat", false) and e.a == obj) or st.access(e.b):
			continue
		for type in Db.cards_tagged("lent"):
			if Db.row("cards", type).get("from", "") == st.world.objs[e.b].get("sub", ""):
				return type
	return ""


func face(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if c.type == "choice":
		if c.pick.group == "boon":
			var b: Dictionary = Db.row("boons", str(c.pick.opt))
			var row: Array = []
			for t in b.get("gives", {}):
				row.append([t, int(b.gives[t])])
			for k in b.get("special", {}):
				row.append(["special." + k, ""])
			return [row[0][0] if not row.is_empty() else "choice", "", [row]]
		return ["%s.%s" % [c.pick.group, c.pick.opt], "", [[["check" if c.pick.ok else "off", ""]]]]
	if c.type == "favor":
		return ["favor", "", [[["time", int(maxf(0.0, c.until - st.elapsed))]]]]
	if c.type == "case" and feat("outcome") and st.cases.has(c.case):
		var cs: Dictionary = st.cases[c.case]
		var rows: Array = [[["probe", int(cs.get("depth", 1))]]]
		if cs.has("hunt"):
			rows[0].append(["hostile", ""])
		if cs.has("problem"):
			rows[0].append(["problem", ""])
		if st.sys.intrigue._wary(c.case):
			rows[0].append(["wary", "%d/%d" % [int(st.sys.intrigue.alert(c.case)), int(Db.num("wary_max"))]])
		if cs.has("pay"):
			rows[0].append([str(Db.val("commission_gives")), int(cs.pay)])
		var gives: Array = case_gives(c.case)
		if not gives.is_empty():
			rows.append(gives)
		rows.append([["fold" if cs.open else "open", ""]])
		return ["case", Defs.TEMPLATES[cs.tpl].short, rows]
	return null


func card_extra(cid: int, ex: Dictionary) -> void:
	var c: Dictionary = st.cards[cid]
	if c.type == "choice":
		if c.pick.group == "boon":
			ex["use"] = _boon_note(c)
			ex["state"] = ""


## 画面要把同一组选项框在一起：一眼看出这是“几样里留一样”。
func snapshot(d: Dictionary) -> void:
	var groups := {}
	for cid in cards_of("choice"):
		var p: Dictionary = st.cards[cid].pick
		var k := "%s/%s" % [p.group, str(p.owner)]
		var r := Rect2(st.card_pos(cid), Vector2(Defs.CARD_W, Defs.CARD_H))
		if groups.has(k):
			groups[k][0] = groups[k][0].merge(r)
			groups[k][1] += 1
		else:
			groups[k] = [r, 1]
	d["picks"] = groups.values()
