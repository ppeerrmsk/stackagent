extends RefCounted
## 世界生成：开局一次性生成整张“真相图”，案子再从图里挑。不依赖节点。
##
## world = {
##   objs:   id -> {id, kind, name, sub}         人另有 from（来处）、past（履历）；组织另有 cities（总部在前）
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
		if not Defs.RELS[w.edges[eid].rel].get("extra", false):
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
	return slot == "pos" or slot == "" or Defs.RELS[rel].get("extra", false) or load_of(w, obj, slot) < Defs.SLOT_CAP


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
	var w := {"objs": {}, "edges": {}, "adj": {}, "chains": [], "next": 1, "seed": seed_value}
	var used_names := {}
	var pasts := _shuffled(rng, range(Loc.count("past")))      # 履历一人一条，用完了再从头来
	var person := func(sub: String, home: Array) -> int:
		var who: Dictionary = Names.person(rng, used_names, home if rng.randf() < Defs.HOME_SHARE else [])
		var pid := _obj(w, "person", who.name, sub)
		w.objs[pid].from = who.from
		w.objs[pid].past = pasts.pop_back()
		pasts.push_front(w.objs[pid].past)
		return pid
	var taken := {}
	var acc_no := func() -> String:
		var n := rng.randi_range(1000, 9999)
		while taken.has(n):
			n = rng.randi_range(1000, 9999)
		taken[n] = true
		return "账户 尾号 %04d" % n

	var keep_types: Array = Defs.ORG_TYPES.keys().filter(func(t): return Defs.ORG_TYPES[t].get("keeps", false))
	var types: Array = []
	for k in rng.randi_range(Defs.ORG_KEEPERS[0], Defs.ORG_KEEPERS[1]):
		types.append(keep_types[k % keep_types.size()])
	var n_keep := types.size()
	types.append_array(_shuffled(rng, Defs.ORG_TYPES.keys().filter(func(t): return not keep_types.has(t))).slice(0, Defs.ORG_NORMAL))
	var keepers: Array = []
	var firms := _shuffled(rng, Db.ids("orgs"))
	var org_members := {}       # 组织 -> [人]
	var org_accounts: Array = []
	var member_org := {}
	var used_cities := {}       # 一座城里只有一处，地点才不会重名
	for i in types.size():
		var type: String = types[i]
		var firm: Dictionary = Db.row("orgs", firms.filter(func(f): return Db.row("orgs", f).type == type)[0])
		firms.erase(firm.id)
		var oid := _obj(w, "org", Names.org(firm.id), type)
		w.objs[oid].cities = firm.cities.map(func(c): return Names.city(c))
		if i < n_keep:
			keepers.append(oid)
		w.objs[oid].staff = rng.randi_range(2, 30) * 10      # 普通雇员只是一个数，不生成卡
		var positions: Array = Defs.SIGNERS.duplicate()
		if rng.randf() < 0.5:
			positions.append(Defs.KEY_POSITIONS[rng.randi_range(0, Defs.KEY_POSITIONS.size() - 1)])
		var members: Array = []
		for p in positions:
			var pid: int = person.call(p, firm.home)
			_edge(w, "works", pid, oid, p)
			members.append(pid)
			member_org[pid] = oid
		org_members[oid] = members
		var place_names := _shuffled(rng, Defs.ORG_TYPES[type].places)
		var free_members := _shuffled(rng, members)
		for k in rng.randi_range(1, 2):
			var free_cities: Array = _shuffled(rng, firm.cities).filter(func(c): return not used_cities.has(c))
			if free_cities.is_empty():
				free_cities = _shuffled(rng, Db.ids("cities")).filter(func(c): return not used_cities.has(c))
			used_cities[free_cities[0]] = true
			var plid := _obj(w, "place", "%s %s" % [Names.city(free_cities[0]), place_names[k]], place_names[k])
			_edge(w, "owns_p", oid, plid, _attr(rng, "owns_p"))
			for n in rng.randi_range(1, 2):
				# 人手不够分时，同一个人可以在两处出没
				var who: int = free_members.pop_back() if not free_members.is_empty() else members[rng.randi_range(0, members.size() - 1)]
				_edge(w, "at", who, plid, _attr(rng, "at"))
		for k in rng.randi_range(1, 2):
			var acc := _obj(w, "item", acc_no.call(), "账户")
			_edge(w, "owns_i", oid, acc, _attr(rng, "owns_i"))
			_edge(w, "handles", members[rng.randi_range(0, 1)], acc, Defs.SIGN)
			org_accounts.append(acc)

	# 不属于任何组织的人，和他们的私人账户
	var roles := _shuffled(rng, Defs.FREE_ROLES)
	var orgs: Array = org_members.keys()
	var sinks: Array = []
	for i in 5:
		var pid: int = person.call(roles[i], [])
		# 有的人替组织的账户跑腿
		if rng.randf() < 0.6:
			_edge(w, "handles", pid, org_accounts[rng.randi_range(0, org_accounts.size() - 1)], Defs.RUN)
		if i < 3:
			var acc := _obj(w, "item", acc_no.call(), "私人账户")
			_edge(w, "handles", pid, acc, Defs.SIGN)
			sinks.append(acc)
		var picks := _shuffled(rng, orgs)
		for k in 2:
			var ms: Array = org_members[picks[k]]
			_edge(w, "contact", pid, ms[rng.randi_range(0, ms.size() - 1)], _attr(rng, "contact"))

	# 不同组织的人之间的接触
	for i in 6:
		var picks := _shuffled(rng, orgs)
		var ma: Array = org_members[picks[0]]
		var mb: Array = org_members[picks[1]]
		_edge(w, "contact", ma[rng.randi_range(0, ma.size() - 1)], mb[rng.randi_range(0, mb.size() - 1)], _attr(rng, "contact"))

	# 大额付款链：从一个组织账户出发，经过一两个别的账户，落进一个私人账户
	for sink in sinks:
		for attempt in 6:
			var pool := _shuffled(rng, org_accounts).filter(func(a): return not _big_out(w, a))
			var n := rng.randi_range(2, 3)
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
	for i in 7:
		var pool := _shuffled(rng, org_accounts)
		_edge(w, "pays", pool[0], pool[1], Defs.SMALL)

	# 每样东西都由一家保管方保管着记录
	for id in w.objs.keys():
		if w.objs[id].kind == "item":
			_edge(w, "keeps", keepers[rng.randi_range(0, keepers.size() - 1)], id, "")

	# 掩盖：某一头把关系藏起来，只能从另一头查到
	for eid in w.edges:
		var e: Dictionary = w.edges[eid]
		if Defs.HIDE.has(e.rel) and rng.randf() < Defs.HIDE[e.rel][1]:
			if e.rel == "handles" and w.objs[e.b].sub == "私人账户":
				continue
			e.hide = Defs.HIDE[e.rel][0]

	# 不留孤岛：每个对象至少连两条线
	var people: Array = w.objs.keys().filter(func(id): return w.objs[id].kind == "person")
	for id in w.objs.keys():
		if w.adj[id].size() >= 2:
			continue
		var o: Dictionary = w.objs[id]
		if o.kind == "person":
			for other_id in _shuffled(rng, people):
				_edge(w, "contact", id, other_id, _attr(rng, "contact"))
				if w.adj[id].size() >= 2:
					break
		elif o.kind == "item":
			for acc in _shuffled(rng, org_accounts):
				_edge(w, "pays", acc, id, Defs.SMALL)
				if w.adj[id].size() >= 2:
					break
	_things(w, org_members, keepers)
	return w


## 每家组织手里一两样自己那一行的东西（Defs.ORG_TYPES 的 things）：组织持有，里面的一个人经手，保管方记着。
## 用自己的随机数，不动上面那些步骤的走向。
static func _things(w: Dictionary, org_members: Dictionary, keepers: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(w.seed) ^ 0x51ed
	var taken := {}
	for oid in org_members:
		var kinds := _shuffled(rng, Defs.ORG_TYPES[w.objs[oid].sub].things)
		for k in rng.randi_range(1, 2):
			var n := rng.randi_range(1000, 9999)
			while taken.has(n):
				n = rng.randi_range(1000, 9999)
			taken[n] = true
			var tid := _obj(w, "item", "%s %04d" % [kinds[k], n], kinds[k])
			w.objs[tid].cls = Defs.THING
			_edge(w, "owns_i", oid, tid, _attr(rng, "owns_i"))
			for who in _shuffled(rng, org_members[oid]):
				var hid := _edge(w, "handles", who, tid, _attr(rng, "handles"))
				if hid != -1:
					if rng.randf() < Defs.HIDE.handles[1]:
						w.edges[hid].hide = Defs.HIDE.handles[0]
					break
			_edge(w, "keeps", keepers[rng.randi_range(0, keepers.size() - 1)], tid, "")


# ---------------------------------------------------------------- 解一个案子（生成和体检用）

## 只从 starts 这几个对象出发、只算 given 这几条线已知，最少查几轮能翻出 target。
## 返回 {d, sig}：d = 轮数（-1 = 查不到），sig = 一条最短路径上依次经过的关系种类。
static func solve(w: Dictionary, starts: Array, given: Array, target: int) -> Dictionary:
	var known := {}
	var seen := {}
	var via := {}          # 对象 -> 把它带出来的那条边
	for s in starts:
		known[s] = true
	for g in given:
		seen[g] = true
	for d in range(1, 16):
		var fresh: Array = []
		for eid in w.edges:
			if seen.has(eid):
				continue
			var e: Dictionary = w.edges[eid]
			if known.has(e.a) and can_see(e, e.a):
				fresh.append([eid, e.a])
			elif known.has(e.b) and can_see(e, e.b):
				fresh.append([eid, e.b])
		if fresh.is_empty():
			return {"d": -1, "sig": ""}
		var hit := -1
		for f in fresh:
			seen[f[0]] = true
			if f[0] == target:
				hit = f[1]
		if hit != -1:
			var path: Array = [w.edges[target].rel]
			var cur: int = hit
			while via.has(cur):
				var pe: Dictionary = w.edges[via[cur]]
				path.push_front(pe.rel)
				cur = via[cur + 100000]
			return {"d": d, "sig": ">".join(path)}
		for f in fresh:
			var nb: int = other(w.edges[f[0]], f[1])
			if not known.has(nb):
				known[nb] = true
				via[nb] = f[0]
				via[nb + 100000] = f[1]
	return {"d": -1, "sig": ""}


# ---------------------------------------------------------------- 生成案子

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
	var seen := {}
	for subject in w.objs:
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
			if not seen.has([subject, f[1]]):
				seen[[subject, f[1]]] = true
				out.append([subject, f[1], f[0]])
	return out


## 从真相图里挑一个案子：答案是一条还没用过的线，起点离答案 dmin..dmax 轮。
## 光凭问的那个对象查不到时，再多给一样和它相连的东西当起点（比如他交出来的一个账户）。
## 返回 {tpl, q, subject, answer_edge, answer_obj, starts, given, depth, sig}；挑不出来返回 {}。
static func make_case(w: Dictionary, tpl: String, dmin: int, dmax: int, rng: RandomNumberGenerator, exclude: Dictionary) -> Dictionary:
	var good: Array = []
	var spare: Array = []
	for c in _candidates(w, tpl):
		if exclude.has(c[1]):
			continue
		var options: Array = [[[c[0]], []]]
		if solve(w, [c[0]], [], c[1]).d == -1:
			options = []
			for hid in w.adj[c[0]]:
				var nb: int = other(w.edges[hid], c[0])
				if hid != c[1] and nb != c[2] and not Defs.RELS[w.edges[hid].rel].get("extra", false):
					options.append([[c[0], nb], [hid]])
		for op in options:
			var r := solve(w, op[0], op[1], c[1])
			if r.d == -1:
				continue
			var entry := {"tpl": tpl, "q": Defs.TEMPLATES[tpl].q % w.objs[c[0]].name, "subject": c[0],
				"answer_edge": c[1], "answer_obj": c[2], "starts": op[0], "given": op[1], "depth": r.d, "sig": r.sig}
			if r.d >= dmin and r.d <= dmax:
				good.append(entry)
			else:
				spare.append(entry)
	if not good.is_empty():
		return good[rng.randi_range(0, good.size() - 1)]
	if spare.is_empty():
		return {}
	spare.sort_custom(func(x, y): return absi(x.depth - dmin) < absi(y.depth - dmin))
	return spare[0]


# ---------------------------------------------------------------- 体检

## 检查一个生成好的世界有没有坏的地方。返回问题列表，空 = 没问题。
static func check(w: Dictionary) -> Array:
	var bad: Array = []
	for id in w.objs:
		var o: Dictionary = w.objs[id]
		if w.adj[id].size() < 2:
			bad.append("孤岛：%s 只连了 %d 条线" % [o.name, w.adj[id].size()])
		for slot in Defs.SLOTS[o.kind]:
			if load_of(w, id, slot) > Defs.SLOT_CAP:
				bad.append("过载：%s 的「%s」里有 %d 条线" % [o.name, Defs.SLOT_NAMES[slot], load_of(w, id, slot)])
		if o.kind == "item" and slot_edges(w, id, "owner").filter(func(eid): return w.edges[eid].rel == "keeps").size() != 1:
			bad.append("没人保管：%s" % o.name)
	for eid in w.edges:
		var e: Dictionary = w.edges[eid]
		var r: Dictionary = Defs.RELS[e.rel]
		if w.objs[e.a].kind != r.a or w.objs[e.b].kind != r.b:
			bad.append("种类不对：%s" % e.rel)
	var names := {}
	for id in w.objs:
		if names.has(w.objs[id].name):
			bad.append("重名：%s" % w.objs[id].name)
		names[w.objs[id].name] = true
	return bad
