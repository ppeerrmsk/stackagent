extends "res://core/table_state.gd"
## 完整的一局 = 卡牌底层和调查（table_state.gd，原样继承）+ 经营层的各个系统。
##
## 这个文件只做接线：在底层的几个动作前后叫一下各系统的钩子，自己不写规则。
## 系统在 core/ops/ 下，一个系统一个文件，样子见 core/ops/module.gd；
## 内容在 data/content/*.json，文字在 data/loc/*.json。
## 调查那一层的测试直接用 table_state.gd，不受这里影响。

const Db = preload("res://data/db.gd")
const Catalog = preload("res://data/catalog.gd")
const Loc = preload("res://core/loc.gd")

## 系统和它们被叫到的顺序。加一个系统 = 在这里加一行。
const SYSTEMS := [
	["campaign", preload("res://core/ops/campaign.gd")],
	["growth", preload("res://core/ops/growth.gd")],
	["agents", preload("res://core/ops/agents.gd")],
	["economy", preload("res://core/ops/economy.gd")],
	["threat", preload("res://core/ops/threat.gd")],
	["intrigue", preload("res://core/ops/intrigue.gd")],
	["director", preload("res://core/ops/director.gd")],
	["archive", preload("res://core/ops/archive.gd")],
]
const SAVE_SKIP := ["rng", "sys", "order", "cursors", "peers", "opened", "fx", "veto", "booting"]
const SAVE_VERSION := 4

# 下面几个变量故意不写初始值：底层的 _init 里就会调 reset()，那时本类的初始值可能还没轮到。
var sys         # 名字 -> 系统
var order       # [系统]，调用顺序
var veto        # 这一次放下：有系统说“叠不上去”
var booting     # 正在开新的一局
var theater     # 第几个行动区（换一次生成一个新世界）
var ops_on      # 经营层开没开（--ops=off 时只剩调查，给底层的自测用）
var lead        # 预先挑好、还没摆上桌的案子（开场那个男人留下的线索）


func _build() -> void:
	sys = {}
	order = []
	for pair in SYSTEMS:
		var m = pair[1].new()
		m.setup(self)
		sys[pair[0]] = m
		order.append(m)
	if ops_on == null:
		ops_on = true


func reset(seed_value: int = -1) -> void:
	if sys == null:
		_build()
	veto = false
	theater = 0
	booting = true
	lead = {}
	super.reset(seed_value)
	booting = false
	for m in order:
		m.reset()
	if ops_on:
		sys.campaign.begin()


## 发一个事件：战役系统记数，其他系统各自反应。
func emit(ev: String, d: Dictionary = {}) -> void:
	if booting:
		return
	for m in order:
		m.on_event(ev, d)


# ---------------------------------------------------------------- 卡牌底层的接线

func _new_card(type: String) -> int:
	if Defs.CARDS.has(type):
		return super._new_card(type)
	var id: int = super._new_card("cash")      # 借底层的结构，再换成这种卡
	var d: Dictionary = Catalog.card(type)
	cards[id].type = type
	cards[id].name = d.name
	cards[id].own = d.get("own", false)
	if d.has("charges"):
		cards[id].charges = int(d.charges)
	return id


func _solo(s: Dictionary) -> bool:
	for cid in s.cards:
		if Catalog.card(cards[cid].type).get("solo", false):
			return true
	return false


func _merge_target(sid: int, center: Vector2) -> int:
	var t: int = super._merge_target(sid, center)
	if t == -1 or not ops_on:
		return t
	for m in order:
		var v: int = m.accepts(stacks[sid].cards, t)
		if v < 0:
			veto = true
			return -1
		if v > 0:
			break
	return t


func drop(peer: int) -> void:
	var sid := held_by(peer)
	if sid == -1:
		return
	var moved: Array = stacks[sid].cards.duplicate()
	if ops_on and moved.size() == 1 and cards[moved[0]].type == "choice":
		# 选项只能叠到它的主人身上（案卷平时不收别的卡，所以在这里单独接住）
		var oc: int = sys.growth._owner_card(cards[moved[0]].pick)
		if cards.has(oc) and stacks[cards[oc].stack].holder == 0 and _stack_rect(stacks[cards[oc].stack]).has_point(card_center(moved[0])) \
				and sys.growth.accepts(moved, cards[oc].stack) > 0:
			stacks[sid].holder = 0
			sys.growth.on_stack(cards[oc].stack, moved)
			return
	veto = false
	super.drop(peer)
	if stacks.has(sid):
		if veto:       # 叠不上去：挪到旁边，不出任何文字
			var p := _free_spot(Vector2(stacks[sid].x, stacks[sid].y))
			stacks[sid].x = p.x
			stacks[sid].y = p.y
		return
	var alive: Array = moved.filter(func(c): return cards.has(c))
	if alive.is_empty() or not ops_on:
		return
	var target: int = cards[alive[0]].stack
	alive = alive.filter(func(c): return cards[c].stack == target)      # 叠不下、留在旁边的不算
	for m in order:
		if not stacks.has(target):
			break
		m.on_stack(target, alive)


func open_card(cid: int, peer: int = 1) -> void:
	if cards.has(cid) and Catalog.is_ops(cards[cid].type):
		if stacks[cards[cid].stack].holder != 0:
			return
		for m in order:
			if m.open(cid, peer):
				return
		return
	super.open_card(cid, peer)


func _open_office() -> void:
	var before := {}
	for cid in cards:
		before[cid] = true
	super._open_office()
	for cid in cards.keys():
		if not before.has(cid) and cards[cid].type == "agent":
			sys.agents.enlist(cid)


func agent_busy(cid: int) -> bool:
	return super.agent_busy(cid) or sys.agents.blocked(cid) or sys.economy.working(cid)


func _is_member(cid: int) -> bool:
	return super._is_member(cid) and not sys.agents.blocked(cid)


# ---------------------------------------------------------------- 调查的接线

func add_link(a: int, b: int, slot: String = "") -> void:
	var before := {}
	for lid in links:
		before[lid] = true
	super.add_link(a, b, slot)
	for lid in links:
		if before.has(lid) or links[lid].state != "run":
			continue
		var l: Dictionary = links[lid]
		var stake: bool = l.total > Defs.PROBE_TIME + 0.01
		var mul: float = sys.agents.stat(a, "probe_time", 1.0, {"kind": cards[b].type, "stake": stake})
		mul /= sys.agents.skill(a, "probe")
		mul *= sys.intrigue.probe_mul(str(l.case))      # 被惊动的对手藏得更深
		l.left *= mul
		l.total *= mul
		emit("probe", {"agent": a, "stake": stake, "case": str(l.case)})


## 每翻开一条线索，告诉经营层：那一头是什么。
func _learn(eid: int, who: String) -> void:
	var fresh: bool = not known.has(eid)
	super._learn(eid, who)
	if fresh:
		var e: Dictionary = world.edges[eid]
		emit("clue", {"kind": str(world.objs[e.b].get("cls", world.objs[e.b].kind)), "name": str(world.objs[e.b].name), "sub": str(world.objs[e.b].get("sub", ""))})


func price(obj: int) -> int:
	return maxi(1, super.price(obj) + int(sys.agents.team("bribe")))


func _turn(obj: int) -> void:
	var had := {}
	for o in world.objs:
		if world.objs[o].kind == "org" and access(o):
			had[o] = true
	var owned_before: Dictionary = owned.duplicate()
	super._turn(obj)
	emit("ally", {"obj": obj})
	for o in world.objs:
		if world.objs[o].kind == "org" and access(o) and not had.has(o):
			emit("access", {"org": o})
	for o in owned:
		if not owned_before.has(o):
			emit("own", {"org": o})


func _answer(ckey: String) -> void:
	var n: int = solved
	var at := card_pos(cases[ckey].card)
	var was: Dictionary = cases[ckey]          # 结了的案子、甚至整个世界都可能当场换掉，先记下来
	var ans: Dictionary = world.objs[was.answer_obj].duplicate()
	super._answer(ckey)
	if solved > n:
		emit("case", {"key": ckey, "at": at, "obj": ans, "depth": int(was.get("depth", 1))})
		emit("closed", {})


func _case_pay() -> int:
	return 0 if ops_on and sys.campaign.feats.has("outcome") else super._case_pay()


func _open_case(made: Dictionary) -> bool:
	var ok: bool = super._open_case(made)
	if ok and ops_on and not booting:
		emit("case_open", {"key": made.key})
	return ok


## 追查一场敌方行动的执行人：线索板上多开一个案子，和别的案子一样一层层查。
## 案子问的就是这个人：只挑答案是一个人（而且不是你的人）的案子，结案翻出来的那张人物卡就是他。
## 真相图里挑不出这样的案子时返回 ""。
func open_hunt(op: int) -> String:
	var key := open_about("person")
	if key != "":
		cases[key].hunt = op
	return key


## 为一件事开一个案子：答案是 kind 这一类的东西（人 / 地点 / 组织），而且不是你的人。
## 线索板摆满了、或者真相图里挑不出来，返回 ""。
func open_about(kind: String) -> String:
	if active_cases().size() >= Defs.BOARD_SLOTS.size():
		return ""
	var made: Dictionary = pick_about(kind)
	if made.is_empty() or not _open_case(made):
		return ""
	return str(made.key)


## 只挑、不摆：一个答案是 kind 这一类东西（而且不是你的人）的案子。tpls 不为空时只从这几种问法里挑。
## depth = [最少查几步, 最多查几步]，不写按自由调查的范围；凑不出这个范围时挑最接近的。
## 挑不出来返回 {}。挑中的那条线记进 used，别的案子不会再问它。
func pick_about(kind: String, tpls: Array = [], depth: Array = []) -> Dictionary:
	if depth.is_empty():
		depth = Defs.FREE.depth
	var exclude: Dictionary = known.duplicate()
	exclude.merge(used)
	var pool: Array = (Defs.TEMPLATES.keys() if tpls.is_empty() else tpls).filter(func(t): return Defs.answer_kind(t) == kind)
	if pool.is_empty():
		return {}
	var first: int = rng.randi_range(0, pool.size() - 1)
	for i in pool.size():
		var made: Dictionary = Gen.make_case(world, pool[(first + i) % pool.size()], int(depth[0]), int(depth[1]), rng, exclude)
		if made.is_empty() or allies.has(made.answer_obj):
			continue
		used[made.answer_edge] = true
		return made
	return {}


## 案子不自己冒出来（经营层开着、结过第一个案子以后）：有人托你查（委托），或者出了事要查。
## 这里只挑、不摆：挑不出来说明这个行动区查完了。
func pick_case() -> Dictionary:
	var exclude: Dictionary = known.duplicate()
	exclude.merge(used)
	var made: Dictionary = _pick_case(exclude)
	if made.is_empty():
		exhausted = true
		if active_cases().is_empty():
			_next_theater()
		return {}
	used[made.answer_edge] = true
	return made


func take_case(made: Dictionary) -> String:
	if active_cases().size() >= Defs.BOARD_SLOTS.size() or not _open_case(made):
		return ""
	return str(made.key)


func by_request() -> bool:
	return ops_on and sys != null and solved >= 1


func _fill_cases() -> void:
	if ops_on and (booting or sys == null or not sys.campaign.feats.has("case")):
		return          # 调查还没开始：开场要先接头
	if not by_request():
		super._fill_cases()
	if booting or sys == null:
		return
	# 这个行动区查完了：不结束，换一个行动区接着干。
	if exhausted and active_cases().is_empty():
		_next_theater()


## 调试和测试用的“理想玩家”：手上没有案子，就把桌上的委托接下来（没有就催一份）。
func auto_step(peer: int = 1) -> String:
	if by_request() and active_cases().is_empty():
		if sys.intrigue.cards_of("commission").is_empty():
			sys.intrigue.spawn_commission("", true)      # 只打听一件事的那种：理想玩家只会查，不会动手
		for cid in sys.intrigue.cards_of("commission"):
			if active_cases().is_empty():
				open_card(cid, peer)
	return super.auto_step(peer)


## 先把下一个案子挑好，不摆上桌：别的系统要提前知道它问的是什么（开场交到你手里的那个账户）。
func plan_lead() -> Dictionary:
	if lead.is_empty():
		lead = super._pick_case({})
	return lead


func _pick_case(exclude: Dictionary) -> Dictionary:
	if lead.is_empty():
		return super._pick_case(exclude)
	var made: Dictionary = lead
	lead = {}
	return made


## 换一个行动区：生成一张新的真相图。事务所、特工、现金和经营层的卡都留着；
## 上一个行动区里查到的事、收买的人留在那边。
func _next_theater() -> void:
	theater += 1
	for cid in cards.keys():
		if cards.has(cid) and (cards[cid].case != "" or cards[cid].type == "slot"):
			_remove_card(cid)
	links.clear()
	boards.clear()
	cases = {}
	known = {}
	used = {}
	allies = {}
	owned = {}
	mapped = {}
	world = Gen.generate(rng.randi() & 0x7fffffff)
	exhausted = false
	say(Loc.msg("log.theater", [theater + 1]))
	emit("theater", {"n": theater})
	_fill_cases()


# ---------------------------------------------------------------- 时间、意图、调试

func tick(dt: float) -> void:
	if paused or (ops_on and sys.campaign.over):
		return
	super.tick(dt)
	if not ops_on:
		return
	var sdt: float = dt * time_scale
	for m in order:
		m.tick(sdt)


func intent(peer: int, kind: String, arg: Variant) -> void:
	for m in order:
		if m.intent(peer, kind, arg):
			return
	super.intent(peer, kind, arg)


func debug(cmd: String, arg: Variant) -> void:
	super.debug(cmd, arg)
	for m in order:
		m.debug(cmd, arg)


# ---------------------------------------------------------------- 同步

func _note(cid: int) -> String:
	for m in order:
		var v = m.note(cid)
		if v != null:
			return str(v)
	return super._note(cid)


func _face(cid: int) -> Array:
	for m in order:
		var v = m.face(cid)
		if v != null:
			return v
	return super._face(cid)


func snapshot() -> Dictionary:
	var d: Dictionary = super.snapshot()
	var ex := {}
	for cid in cards:
		if _hidden(cid):
			continue
		var e := {}
		for m in order:
			m.card_extra(cid, e)
		var life: String = Catalog.life(cards[cid].type)
		if life != "":
			e["life"] = life
		if not e.is_empty():
			ex[cid] = e
	d["ex"] = ex
	for s in d.stacks:
		var p: float = sys.economy.progress(s.i)
		if p >= 0.0:
			s.p = p
	for m in order:
		m.snapshot(d)
	d["theater"] = theater
	d["ops"] = ops_on
	return d


# ---------------------------------------------------------------- 存档

## 把整局变成一个字典。底层和各系统的变量都是纯数据，按名字原样存，
## 所以底层以后加了变量，这里不用跟着改。
func dump() -> Dictionary:
	var base := {}
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not SAVE_SKIP.has(p.name):
			base[p.name] = get(p.name)
	var mods := {}
	for name in sys:
		mods[name] = sys[name].dump()
	return {"v": SAVE_VERSION, "base": base, "rng": [rng.seed, rng.state], "sys": mods}


## 旧存档里的卡换过种类名的（卡表里写着 was），换成现在的。
func _renamed() -> void:
	var to := {}
	for id in Db.ids("cards"):
		if Db.row("cards", id).has("was"):
			to[Db.row("cards", id).was] = id
	for cid in cards:
		var c: Dictionary = cards[cid]
		for key in ["type", "sells"]:
			if to.has(c.get(key, "")):
				c[key] = to[c[key]]
				c.name = Catalog.card(c[key]).name
		for job in c.get("jobs", []):
			job.id = to.get(job.id, job.id)
			for side in ["in", "out"]:
				var had: Dictionary = job.get(side, {})
				for old in to:
					if had.has(old):
						had = had.duplicate()
						had[to[old]] = had[old]
						had.erase(old)
						job[side] = had


func restore(d: Dictionary) -> bool:
	if d.get("v", 0) != SAVE_VERSION:
		return false
	for k in d.base:
		if k in self:
			set(k, d.base[k])
	_renamed()
	rng.seed = d.rng[0]
	rng.state = d.rng[1]
	for sid in stacks:
		stacks[sid].holder = 0
	for name in d.sys:
		if sys.has(name):
			sys[name].restore(d.sys[name])
	paused = false
	return true
