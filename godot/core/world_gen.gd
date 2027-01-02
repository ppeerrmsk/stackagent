extends RefCounted
## 世界生成：开局一次性生成整张“真相图”，案子再从图里挑。不依赖节点。
##
## world = {
##   objs:   id -> {id, kind, name, sub}         人另有 icons（图标 -> 几个）、from、past；地点另有 does；东西另有 icon；组织另有 level、cities
##   orgs:   [组织]                               教学先碰到的在前，要拿下的那家在最后
##   edges:  id -> {id, rel, a, b, attr, hide}     hide: "" / "a" / "b" = 哪一头把这条关系掩盖了
##   adj:    对象 id -> [边 id]
##   chains: [[账户, 账户, ..., 最后的私人账户]]      大额付款链
## }

const Defs = preload("res://data/defs.gd")
const Db = preload("res://data/db.gd")
const Names = preload("res://data/names.gd")
const Loc = preload("res://core/loc.gd")


# ---------------------------------------------------------------- 读图

static func side(e: Dictionary, obj: int) -> String:
	return "a" if e.a == obj else "b"


static func other(e: Dictionary, obj: int) -> int:
	return e.b if e.a == obj else e.a


## 这个对象在某个问号（或组织的位置 "pos"）里的全部关系。
static func slot_edges(w: Dictionary, obj: int, slot: String) -> Array:
	var out: Array = []
	for eid in w.adj.get(obj, []):
		var e: Dictionary = w.edges[eid]
		if Defs.slot_of(e.rel, side(e, obj)) == slot:
			out.append(eid)
	return out


## 这个问号里占名额的关系有几条（标了 extra 的不算）。
static func load_of(w: Dictionary, obj: int, slot: String) -> int:
	var n := 0
	for eid in slot_edges(w, obj, slot):
		n += 1
	return n


## 从 obj 这一头能不能查到这条关系：没被这一头掩盖，而且这一头有问号装它。
static func can_see(e: Dictionary, obj: int) -> bool:
	var sd := side(e, obj)
	return e.hide != sd and Defs.slot_of(e.rel, sd) != ""


# ---------------------------------------------------------------- 生成

static func _shuffled(rng: RandomNumberGenerator, src: Array) -> Array:
	var a := src.duplicate()
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t
	return a


static func _obj(w: Dictionary, kind: String, name: String, sub: String) -> int:
	var id: int = w.next
	w.next += 1
	w.objs[id] = {"id": id, "kind": kind, "name": name, "sub": sub}
	w.adj[id] = []
	return id


static func _room(w: Dictionary, obj: int, rel: String, sd: String) -> bool:
	var slot := Defs.slot_of(rel, sd)
	return slot == "pos" or slot == "" or load_of(w, obj, slot) < Defs.SLOT_CAP


static func _linked(w: Dictionary, rel: String, a: int, b: int) -> bool:
	for eid in w.adj[a]:
		var e: Dictionary = w.edges[eid]
		if e.rel == rel and other(e, a) == b:
			return true
	return false


## 加一条关系。问号里放不下、或者已经有同样的关系时不加，返回 -1。
static func _edge(w: Dictionary, rel: String, a: int, b: int, attr: String) -> int:
	if a == b or _linked(w, rel, a, b) or not _room(w, a, rel, "a") or not _room(w, b, rel, "b"):
		return -1
	var id: int = w.next
	w.next += 1
	w.edges[id] = {"id": id, "rel": rel, "a": a, "b": b, "attr": attr, "hide": ""}
	w.adj[a].append(id)
	w.adj[b].append(id)
	return id


static func _attr(rng: RandomNumberGenerator, rel: String) -> String:
	var pool: Array = Defs.RELS[rel].attrs
	return pool[rng.randi_range(0, pool.size() - 1)]


static func _big_out(w: Dictionary, acc: int) -> bool:
	for eid in slot_edges(w, acc, "to"):
		if w.edges[eid].attr == Defs.BIG:
			return true
	return false


static func generate(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var w := {"objs": {}, "edges": {}, "adj": {}, "chains": [], "orgs": [], "next": 1, "seed": seed_value}
	var used_names := {}
	var pasts := _shuffled(rng, range(Loc.count("past")))      # 履历一人一条，用完了再从头来
	var person := func(sub: String, home: Array, trade: String) -> int:
		var pid := add_person(w, rng, sub, home if rng.randf() < Defs.HOME_SHARE else [], trade, used_names)
		if not pasts.is_empty():
			w.objs[pid].past = pasts.pop_back()
			pasts.push_front(w.objs[pid].past)
		return pid
	var taken := {}
	var serial := func() -> int:
		var n := rng.randi_range(1000, 9999)
		while taken.has(n):
			n = rng.randi_range(1000, 9999)
		taken[n] = true
		return n

	var types := _first(_shuffled(rng, Defs.ORG_TYPES.keys()))
	while not _mix_ok(types.slice(0, Defs.LEVELS.size())):
		types = _first(_shuffled(rng, types))
	types = types.slice(0, Defs.LEVELS.size())
	for i in types.size():      # 不该一开头碰到的行业排在了最小的组织里：和一家大一些的对调（不另掷随机数）
		if Defs.LATE_TYPES.has(types[i]) and Defs.LEVELS[i] < Defs.LATE_FROM:
			for j in types.size():
				var swapped: Array = types.duplicate()
				swapped[i] = types[j]
				swapped[j] = types[i]
				if Defs.LEVELS[j] >= Defs.LATE_FROM and not Defs.LATE_TYPES.has(types[j]) and _mix_ok(swapped):
					types = swapped
					break
	for t in Defs.EARLY_TYPES:      # 前中期就该碰得到的行业：不在这个世界里，或者排得太大、太小，就换到中小的一家去
		var at: int = types.find(t)
		if at > 0 and Defs.EARLY_LEVELS.has(Defs.LEVELS[at]):
			continue
		for j in range(1, types.size()):
			if j == at or not Defs.EARLY_LEVELS.has(Defs.LEVELS[j]) or Defs.LATE_TYPES.has(types[j]) or Defs.EARLY_TYPES.has(types[j]):
				continue
			var moved: Array = types.duplicate()
			moved[j] = t
			if at != -1:
				moved[at] = types[j]
			if _mix_ok(moved):
				types = moved
				break
	var plan := _plan(types, rng)
	var firms := _shuffled(rng, Db.ids("orgs"))
	var org_members := {}       # 组织 -> [人]
	var org_accounts: Array = []
	var used_cities := {}       # 一座城里只有一处，地点才不会重名
	for i in types.size():
		var type: String = types[i]
		var kindred: Dictionary = Defs.ORG_TYPES[type]
		var firm: Dictionary = Db.row("orgs", firms.filter(func(f): return Db.row("orgs", f).type == type)[0])
		firms.erase(firm.id)
		var oid := _obj(w, "org", Names.org(firm.id), type)
		w.orgs.append(oid)
		w.objs[oid].level = Defs.LEVELS[i]
		w.objs[oid].cities = firm.cities.map(func(c): return Names.city(c))
		var positions: Array = Defs.SIGNERS.duplicate()
		if i > 0 and rng.randf() < 0.5:      # 第一家是引导用的，里面有什么是定好的：两个人、每处地点一个人、一个账户、一件东西
			positions.append(Defs.KEY_POSITIONS[rng.randi_range(0, Defs.KEY_POSITIONS.size() - 1)])
		var members: Array = []
		for p in positions:
			var pid: int = person.call(p, firm.home, kindred.icon)
			_edge(w, "works", pid, oid, p)
			members.append(pid)
		org_members[oid] = members
		var free_members := _shuffled(rng, members)
		for does in plan[i]:      # 0 出素材的地点，1 车间
			var free_cities: Array = _shuffled(rng, firm.cities).filter(func(c): return not used_cities.has(c))
			if free_cities.is_empty():
				free_cities = _shuffled(rng, Db.ids("cities")).filter(func(c): return not used_cities.has(c))
			used_cities[free_cities[0]] = true
			var plid := _obj(w, "place", "%s %s" % [Names.city(free_cities[0]), kindred.places[does]], kindred.places[does])
			w.objs[plid].does = "src_" + str(kindred.mat) if does == 0 else "shop_" + str(kindred.shop)
			_edge(w, "owns_p", oid, plid, _attr(rng, "owns_p"))
			for n in (rng.randi_range(1, 2) if i > 0 else 1):
				# 人手不够分时，同一个人可以在两处出没
				var who: int = free_members.pop_back() if not free_members.is_empty() else members[rng.randi_range(0, members.size() - 1)]
				_edge(w, "at", who, plid, _attr(rng, "at"))
		# 招牌设施：每家一处，是它那一行才有的
		var sign_city: Array = _shuffled(rng, Db.ids("cities")).filter(func(c): return not used_cities.has(c))
		used_cities[sign_city[0]] = true
		var sign_sub: String = Defs.FIRST_SRC.sub if i == 0 else kindred.sign[0]
		var sign := _obj(w, "place", "%s %s" % [Names.city(sign_city[0]), sign_sub], sign_sub)
		w.objs[sign].does = Defs.FIRST_SRC.does if i == 0 else kindred.sign[1]
		_edge(w, "owns_p", oid, sign, _attr(rng, "owns_p"))
		_edge(w, "at", members[rng.randi_range(0, members.size() - 1)], sign, _attr(rng, "at"))
		for k in (rng.randi_range(1, 2) if i > 0 else 1):
			var acc := _obj(w, "item", "账户 尾号 %04d" % serial.call(), "账户")
			_edge(w, "owns_i", oid, acc, _attr(rng, "owns_i"))
			_edge(w, "handles", members[rng.randi_range(0, 1)], acc, Defs.SIGN)
			org_accounts.append(acc)
		if kindred.has("keeps"):      # 这一行每家一个金库：和账户一样有人经手
			var vid := _obj(w, "item", "%s %04d" % [kindred.keeps, serial.call()], kindred.keeps)
			_edge(w, "owns_i", oid, vid, _attr(rng, "owns_i"))
			_edge(w, "handles", members[rng.randi_range(0, 1)], vid, Defs.SIGN)
		var kinds := _shuffled(rng, kindred.things)      # 手里一两样自己那一行的东西，里面的一个人经手
		for k in (rng.randi_range(1, 2) if i > 0 else 1):
			var tid := _obj(w, "item", "%s %04d" % [kinds[k], serial.call()], kinds[k])
			w.objs[tid].icon = Defs.THING_ICON[kinds[k]]
			_edge(w, "owns_i", oid, tid, _attr(rng, "owns_i"))
			for who in _shuffled(rng, members):
				if _edge(w, "handles", who, tid, _attr(rng, "handles")) != -1:
					break

	# 不属于任何组织的人，和他们的私人账户
	var sinks: Array = []
	var roles := _shuffled(rng, Defs.FREE_ROLES)
	for i in roles.size():
		var pid: int = person.call(roles[i], [], "")
		if rng.randf() < 0.6:      # 有的人替组织的账户跑腿
			var theirs: Array = org_accounts.filter(func(x): return not slot_edges(w, x, "owner").any(func(e): return other(w.edges[e], x) == w.orgs[0]))      # 第一家的账户不让外人经手：引导里的委托只问得到第一家的人
			if not theirs.is_empty():
				_edge(w, "handles", pid, theirs[rng.randi_range(0, theirs.size() - 1)], Defs.RUN)
		if i < 2:
			var acc := _obj(w, "item", "账户 尾号 %04d" % serial.call(), "私人账户")
			_edge(w, "handles", pid, acc, Defs.SIGN)
			sinks.append(acc)
		var picks := _shuffled(rng, w.orgs)
		for k in 2:
			var ms: Array = org_members[picks[k]]
			_edge(w, "contact", pid, ms[rng.randi_range(0, ms.size() - 1)], _attr(rng, "contact"))

	# 不同组织的人之间的接触
	for i in 3:
		var picks := _shuffled(rng, w.orgs)
		var ma: Array = org_members[picks[0]]
		var mb: Array = org_members[picks[1]]
		_edge(w, "contact", ma[rng.randi_range(0, ma.size() - 1)], mb[rng.randi_range(0, mb.size() - 1)], _attr(rng, "contact"))

	# 大额付款链：从一个组织账户出发，经过一两个别的账户，落进一个私人账户
	for sink in sinks:
		for attempt in 6:
			var pool := _shuffled(rng, org_accounts).filter(func(a): return not _big_out(w, a))
			var n := rng.randi_range(1, 2)
			if pool.size() < n:
				break
			var chain: Array = pool.slice(0, n)
			chain.append(sink)
			var ok := true
			for k in chain.size() - 1:
				if not _room(w, chain[k], "pays", "a") or not _room(w, chain[k + 1], "pays", "b") or _linked(w, "pays", chain[k], chain[k + 1]):
					ok = false
			if ok:
				for k in chain.size() - 1:
					_edge(w, "pays", chain[k], chain[k + 1], Defs.BIG)
				w.chains.append(chain)
				break

	# 日常的小额付款：岔路
	for i in 3:
		var pool := _shuffled(rng, org_accounts)
		_edge(w, "pays", pool[0], pool[1], Defs.SMALL)

	# 掩盖：某一头把关系藏起来，只能从另一头查到
	for eid in w.edges:
		var e: Dictionary = w.edges[eid]
		if Defs.HIDE.has(e.rel) and rng.randf() < Defs.HIDE[e.rel][1]:
			if e.rel == "handles" and w.objs[e.b].sub == "私人账户":
				continue
			e.hide = Defs.HIDE[e.rel][0]

	_join_up(w, rng)
	# 终点是一个阵营，不是一家公司：世界里的每一家组织都在它下面。它和组织一样查（拉线上去，一次翻出一家），一样算（每个位置都归你才归你）
	for oid in w.orgs:      # 警戒的卡：直接拉线去查，拉线的人就暴露
		for eid in slot_edges(w, oid, "pos"):
			var m: int = other(w.edges[eid], oid)
			var odds: float = Defs.WATCH[int(w.objs[oid].level)] * (1.0 if Defs.ACCOUNTS.has(w.objs[m].sub) or Defs.VAULTS.has(w.objs[m].sub) else 0.5)
			if w.objs[m].kind != "person" and rng.randf() < odds:
				w.objs[m].watch = true
	for oid in w.orgs:
		if int(w.objs[oid].level) >= Defs.OFFSHORE_AT:      # 高级别的组织各有一个离岸账户，一定是警戒的
			var far := _obj(w, "item", "离岸账户 %04d" % serial.call(), Defs.OFFSHORE)
			w.objs[far].watch = true
			_edge(w, "owns_i", oid, far, _attr(rng, "owns_i"))
			_edge(w, "handles", org_members[oid][rng.randi_range(0, 1)], far, Defs.SIGN)
	# 主张的特色：一件核心技术，在它最大的那一家手里，有人经手，警戒
	var crown: int = w.orgs.filter(func(o): return int(w.objs[o].level) == Defs.LEVELS.max())[0]
	var tech := _obj(w, "item", Defs.CAUSE_TECH, Defs.CAUSE_TECH)
	w.objs[tech].icon = "tech"
	w.objs[tech].watch = true
	_edge(w, "owns_i", crown, tech, _attr(rng, "owns_i"))
	_edge(w, "handles", org_members[crown][rng.randi_range(0, 1)], tech, Defs.SIGN)
	w.tech = tech
	var top := _obj(w, "org", "@creed.%d" % Defs.CREED, "faction")
	w.objs[top].level = Defs.LEVELS.max()
	w.faction = top
	for oid in w.orgs:      # 级别低的几家自己过日子；到了 CAUSE_FROM 的才在主张下面
		if int(w.objs[oid].level) < Defs.CAUSE_FROM:
			continue
		var eid: int = w.next
		w.next += 1
		w.edges[eid] = {"id": eid, "rel": "part", "a": oid, "b": top, "attr": "", "hide": ""}
		w.adj[oid].append(eid)
		w.adj[top].append(eid)
	# 主张名下的几家藏得深（作者 2026-12-30）：从外面通到它们里面的每一条线，外面那一头都瞒着，是带锁的「?」
	var inner := {}
	for oid in w.orgs:
		if int(w.objs[oid].level) >= Defs.CAUSE_FROM:
			inner[oid] = true
			for eid in slot_edges(w, oid, "pos"):
				inner[other(w.edges[eid], oid)] = true
	for eid in w.edges:
		var e: Dictionary = w.edges[eid]
		if e.rel != "part" and inner.has(e.a) != inner.has(e.b):
			e.hide = "b" if inner.has(e.a) else "a"
	# 引导用的板只有第一家：别的对象记在 rest 里，指挥所建成以前不露面、不被问到（table_state.gd 的 guided）
	var start := {w.orgs[0]: true}
	for eid in slot_edges(w, w.orgs[0], "pos"):
		start[other(w.edges[eid], w.orgs[0])] = true
	w.rest = {}
	for id in w.objs:
		if not start.has(id):
			w.rest[id] = true
	return w


## 第一家永远是 FIRST_TYPE 那一行
static func _first(types: Array) -> Array:
	types.erase(Defs.FIRST_TYPE)
	types.push_front(Defs.FIRST_TYPE)
	return types


## 这几行凑不凑得成一个世界：第一家不靠武力吃饭（红边是 S_ARMS 才教的），三种素材都有人出，车间至少 SHOPS_MIN 种，
## 有装配间的只有一家、排在第 2 或第 3
static func _mix_ok(types: Array) -> bool:
	var mats := {}
	var shops := {}
	var at: Array = []
	for i in types.size():
		var t: Dictionary = Defs.ORG_TYPES[types[i]]
		mats[t.mat] = true
		shops[t.shop] = true
		if Defs.ASSEMBLERS.has(types[i]):
			at.append(i)
	return Defs.ORG_TYPES[types[0]].icon != "force" and mats.size() == Defs.MATS.size() and shops.size() >= Defs.SHOPS_MIN and (at == [1] or at == [2])


## 每家有哪几处普通地点：0 出素材的地点，1 车间。先保证三种素材都有、每种车间都有一处，再随机补，不超过 SRC_MAX、SHOP_MAX
static func _plan(types: Array, rng: RandomNumberGenerator) -> Array:
	var out: Array = types.map(func(_t): return [])
	var had := {str(Defs.FIRST_SRC.does): 1}      # 第一家多出的那一处也算数
	for i in types.size():      # 每种素材，头一家出它的一定有那处地点；第一家也就一定有
		var mat := "src_" + str(Defs.ORG_TYPES[types[i]].mat)
		if not had.has(mat):
			had[mat] = 1
			out[i].append(0)
	for i in types.size():      # 每种车间，头一家。第一家一定有：引导里它的车间把素材做成筹建要的东西
		var shop := "shop_" + str(Defs.ORG_TYPES[types[i]].shop)
		if not had.has(shop):
			had[shop] = Defs.SHOP_MAX
			out[i].append(1)
	for i in types.size():      # 还空着的位置：再来一处同样的素材
		var mat := "src_" + str(Defs.ORG_TYPES[types[i]].mat)
		if not out[i].has(0) and int(had[mat]) < Defs.SRC_MAX and (out[i].is_empty() or rng.randf() < 0.5):
			had[mat] += 1
			out[i].push_front(0)
	return out


## 一家组织自己带几点：级别定范围，名字定落在哪（同一家永远一样，不动随机数）
static func might(o: Dictionary) -> int:
	var band: Array = Defs.ORG_PTS[int(o.level)]
	return int(band[0]) + int(hash(str(o.name)) % (int(band[1]) - int(band[0]) + 1))


## 别人的组织长回一个位置：what = "person" 来个新的管事的，"account" 开个新账户。返回新对象。
static func regrow(w: Dictionary, rng: RandomNumberGenerator, org: int, what: String, used_names: Dictionary) -> int:
	var staff: Array = slot_edges(w, org, "pos").map(func(eid): return other(w.edges[eid], org)).filter(func(o): return w.objs[o].kind == "person")
	if what == "person":
		var sub: String = Defs.SIGNERS[rng.randi_range(0, Defs.SIGNERS.size() - 1)]
		var pid := add_person(w, rng, sub, [], str(Defs.ORG_TYPES[w.objs[org].sub].icon), used_names)
		_edge(w, "works", pid, org, sub)
		return pid
	var name_ := "账户 尾号 %04d" % rng.randi_range(1000, 9999)
	while used_names.has(name_):
		name_ = "账户 尾号 %04d" % rng.randi_range(1000, 9999)
	var acc := _obj(w, "item", name_, Defs.ACCOUNTS[0])
	_edge(w, "owns_i", org, acc, _attr(rng, "owns_i"))
	if not staff.is_empty():
		_edge(w, "handles", staff[rng.randi_range(0, staff.size() - 1)], acc, Defs.SIGN)
	return acc


## 生成一个人，放进世界。trade = 他那一行的图标
static func add_person(w: Dictionary, rng: RandomNumberGenerator, sub: String, home: Array, trade: String, used_names: Dictionary) -> int:
	var who: Dictionary = Names.person(rng, used_names, home)
	var pid := _obj(w, "person", who.name, sub)
	w.objs[pid].from = who.from
	w.objs[pid].icons = {(trade if trade != "" and rng.randf() < Defs.TRADE_ICON else Defs.ROLE_ICON[sub]): 1}      # 只有一种本事，长也只长这一种
	var able := rng.randf() < Defs.TALENT      # 有当特工的底子：单独的标记
	var strong := rng.randf() < Defs.STRONG
	var more := rng.randf() < 0.4
	if able:
		w.objs[pid].able = true
	for k in w.objs[pid].icons:
		w.objs[pid].icons[k] = (3 if more else 2) if able else (2 if strong else 1)
	return pid


## 整张图连成一片、没有只连一条线的人：不够的地方补一条接触。
static func _join_up(w: Dictionary, rng: RandomNumberGenerator) -> void:
	var people: Array = w.objs.keys().filter(func(id): return w.objs[id].kind == "person")
	var seen := reach(w, w.orgs[0])
	for id in people:
		var near := seen.has(id)
		if near and w.adj[id].size() >= 2:
			continue
		for to in _shuffled(rng, people):
			if to != id and seen.has(to) and _edge(w, "contact", id, to, _attr(rng, "contact")) != -1:
				seen.merge(reach(w, id))
				break


## 不管掩盖，从 from 顺着线走得到的所有对象
static func reach(w: Dictionary, from: int) -> Dictionary:
	var seen := {from: true}
	var todo: Array = [from]
	while not todo.is_empty():
		var id: int = todo.pop_back()
		for eid in w.adj[id]:
			var to: int = other(w.edges[eid], id)
			if not seen.has(to):
				seen[to] = true
				todo.append(to)
	return seen


# ---------------------------------------------------------------- 解一件委托

## 从 starts 这几个对象出发、shut 这几条线不走，每条线最少第几轮翻得出来：边 -> 轮数。只算到第 JOB_DEPTH 轮，翻不出来的不在里面。
## 从几处一起出发，等于各算各的再取小的那个，所以桌上已有的那些只用算一遍（make_job）
static func rounds(w: Dictionary, starts: Array, shut: Dictionary) -> Dictionary:
	var out := {}
	var known := {}
	for s in starts:
		known[s] = true
	var front: Array = known.keys()
	for d in range(1, Defs.JOB_DEPTH + 1):
		var next: Array = []
		for id in front:
			for eid in w.adj[id]:
				if out.has(eid) or shut.has(eid):
					continue
				var e: Dictionary = w.edges[eid]
				if not can_see(e, id):
					continue
				out[eid] = d
				var nb := other(e, id)
				if not known.has(nb):
					known[nb] = true
					next.append(nb)
		front = next
	return out


# ---------------------------------------------------------------- 生成委托

## 从 obj 出发、沿着 hop = [关系, 出发的那一头] 能走的线
static func _hops(w: Dictionary, obj: int, hop: Array) -> Array:
	var out: Array = []
	for eid in w.adj[obj]:
		var e: Dictionary = w.edges[eid]
		if e.rel == hop[0] and (hop[1] == "*" or e[hop[1]] == obj):
			out.append(eid)
	return out


static func _candidates(w: Dictionary, tpl: String) -> Array:
	var out: Array = []        # [subject, answer_edge, answer_obj]
	if tpl == "money":
		for chain in w.chains:
			var sink: int = chain[chain.size() - 1]
			for eid in slot_edges(w, sink, "owner"):
				var e: Dictionary = w.edges[eid]
				if e.rel == "handles" and e.attr == Defs.SIGN:
					out.append([chain[0], eid, e.a])
		return out
	var path: Array = Defs.TEMPLATES[tpl].path
	for subject in w.objs:
		var seen := {}      # 这个对象已经算过的最后一条线
		var front: Array = [[subject, -1]]          # [走到哪了, 最后走的那条线]
		for hop in path:
			var nxt: Array = []
			for f in front:
				for eid in _hops(w, f[0], hop):
					var to: int = other(w.edges[eid], f[0])
					if to != subject:
						nxt.append([to, eid])
			front = nxt
		for f in front:
			if not seen.has(f[1]):
				seen[f[1]] = true
				out.append([subject, f[1], f[0]])
	return out


## 挑一件委托：known = 桌上有的对象，seen = 查明的边，used = 不能再用的边和对象（编号不会重）。
## 先挑问的那个对象已经在桌上的；fresh = 反过来，先挑还没露过面的（带来一条新线头）。
## 返回 {tpl, subject, edge, answer, depth}；挑不出来返回 {}。
## off = 眼下不该问到的对象（引导里是第一家以外的，之后是级别太高的组织名下的）：不当问的、不当答案，路也不从它们身上过。
static func make_job(w: Dictionary, known: Array, seen: Array, used: Dictionary, rng: RandomNumberGenerator, only := "", fresh := false, off := {}) -> Dictionary:
	var near: Array = []
	var far: Array = []
	var here := {}
	for o in known:
		here[o] = true
	var found := {}
	for eid in seen:
		found[eid] = true
	var shut: Dictionary = found.duplicate()      # 碰着 off 的线当成已经查过：算路的时候不走
	if not off.is_empty():
		for eid in w.edges:
			if off.has(w.edges[eid].a) or off.has(w.edges[eid].b):
				shut[eid] = true
	var from_here := rounds(w, known, shut)      # 从桌上已有的出发
	var from_it := {}                            # 没露过面的对象 -> 从它自己出发（用到才算）
	for tpl in ([only] if only != "" else Defs.TEMPLATES.keys()):
		var all: Array = _candidates(w, tpl)
		var spent := {}      # 这一问问过了，或者已经有一个答案查明了：不再问，免得一出来就能交
		for c in all:
			if used.has(c[1]) or found.has(c[1]):
				spent[c[0]] = true
		for c in all:
			if used.has(c[0]) or used.has(c[2]) or spent.has(c[0]) or off.has(c[0]) or off.has(c[2]):
				continue
			var had := here.has(c[0])
			if not from_here.has(c[1]):
				if had:
					continue
				if not from_it.has(c[0]):
					from_it[c[0]] = rounds(w, [c[0]], shut)
				if not from_it[c[0]].has(c[1]):
					continue
			(far if had == fresh else near).append([tpl, c])
	var pool := near if not near.is_empty() else far
	if pool.is_empty():
		return {}
	var pick: Array = pool[rng.randi_range(0, pool.size() - 1)]
	var it: Array = pick[1]
	var starts: Array = known if here.has(it[0]) else known + [it[0]]
	return {"tpl": pick[0], "subject": it[0], "edge": it[1], "answer": it[2], "depth": int(rounds(w, starts, shut)[it[1]])}


## 这个问法所有说得通的答案：对象 -> 那条边
static func answers(w: Dictionary, tpl: String, subject: int) -> Dictionary:
	var out := {}
	for c in _candidates(w, tpl):
		if c[0] == subject:
			out[c[2]] = c[1]
	return out


# ---------------------------------------------------------------- 体检

## 检查一个生成好的世界有没有坏的地方。返回问题列表，空 = 没问题。
static func check(w: Dictionary) -> Array:
	var bad: Array = []
	var names := {}
	if reach(w, w.orgs[0]).size() != w.objs.size():
		bad.append("有走不到的对象")
	for id in w.objs:
		var o: Dictionary = w.objs[id]
		if names.has(o.name):
			bad.append("重名：" + o.name)
		names[o.name] = true
		for slot in Defs.SLOTS[o.kind]:
			if slot != "pos" and slot_edges(w, id, slot).size() > Defs.SLOT_CAP:
				bad.append("过载：%s 的「%s」" % [o.name, Defs.SLOT_NAMES[slot]])
		if o.kind == "person" and o.icons.is_empty():
			bad.append("什么都不会：" + o.name)
		if o.kind == "place" and not (Defs.WORKS.has(o.does) or Defs.TRAINS.has(o.does)):
			bad.append("没有用处的地点：" + o.name)
		if o.kind == "item" and not o.has("icon") and not Defs.ACCOUNTS.has(o.sub) and not Defs.VAULTS.has(o.sub):
			bad.append("没有图标的东西：" + o.name)
	var n := {}
	for o in w.objs.values():
		if o.has("does"):
			n[o.does] = n.get(o.does, 0) + 1
	for d in Defs.DOES:
		if n.get(d, 0) == 0 and d.begins_with("src_"):
			bad.append("没有一处出" + d)
		if n.get(d, 0) > (Defs.SRC_MAX if d.begins_with("src_") else Defs.SHOP_MAX):
			bad.append("一模一样的地点太多：" + d)
	if Defs.DOES.filter(func(d): return d.begins_with("shop_") and n.has(d)).size() < Defs.SHOPS_MIN:
		bad.append("车间的种类不够")
	if n.get("assembly", 0) != 1:
		bad.append("装配间不是刚好一处")
	if w.objs[w.orgs[0]].level != 1:
		bad.append("第一家不是 1 级")
	return bad
