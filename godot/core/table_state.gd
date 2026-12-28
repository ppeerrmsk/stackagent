extends "res://core/table_base.gd"
## 桌面的权威状态，只在主机上存在。八句规则都在这里（全文见 docs/design/current-rules.md），界面只发意图、收快照。
##
## 1 连：从你的人拉线到别人卡上的「?」，翻开，露出和它相连的卡；带锁的要对得上的人   can_open /            add_link / _finish / _learn
## 2 叠：叠到别人的卡上是拿，叠到自己的地点上是用                          _dropped / _try_take / _work
## 3 人认谈和现金，地点认潜，东西认技，武都认；有个和它有线相连的人，整摞都算   tally
## 4 人会回来，东西和现金用掉                                              _win
## 5 拿下比自己强的，带头的人就长一点                                              _win
## 6 碰红的会暴露：响的武力、警戒的卡                                    _expose
## 7 他们顺着你的线一站一站查，每站查完就动手；查到事务所你就输。进安全屋蛰伏、换个名字，线就断了   _hunt / _strike / upline / _clean
## 8 清查：每名特工几点就付几张现金，付不起的暴露；管着的组织这时出钱    _payday

const Gen = preload("res://core/world_gen.gd")
const Names = preload("res://data/names.gd")
const Loc = preload("res://core/loc.gd")

const SAVE_VERSION := 7
const SAVE_SKIP := ["rng", "cursors", "peers", "fx"]
const EDGE_ID := 1000000      # 快照里线的编号：查明的边、对方的线，和正在查的线错开
const HUNT_ID := 2000000
const JOB_ID := 3000000
const BUF_ID := 6000000       # 特工和他的隔断之间的线
const MAN_ID := 5000000       # 你的特工管着一家组织的那根线
const OF_ID := 4000000        # 一张卡和它那家组织之间还没查明的那条线：桌上两张都在，就画一条直线连着，看得出它是谁家的

var world := {}        # 真相图
var seen := {}         # 查明的边
var card_of := {}      # 对象 -> 它的那一张卡（全局只有一张）
var gone := {}         # 用掉、交出去的对象，和问过的边：不再出现
var got := {}          # 拿下过、还没被抢走的对象
var held := {}         # 被抓走的对象 -> 在哪家手里
var folded := {}       # 收起来的组织
var boxed := {}        # 收在你自己的组织里的卡 -> 那家组织
var bosses := {}       # 你的组织 -> 带着它的那个人（权限）
var death := 0         # 陌生男人的死因：0 还没问，1 案子在桌上，2 查明了
var buffer := {}       # 你的特工（卡） -> 他的隔断（你的一个人手或一处地点）：追查先走到这一站
var manage := {}       # 你的特工（卡） -> 他管的那家组织（卡）：一根留着不收的线
var luck := -1.0       # 测试用：不小于 0 时，掷骰子都用这个数
var hunts := {}        # 来找你的人（卡） -> {org, tied, left, boss 派他来的那个人（对象）, hold 人已经扣在他手里}
var stranger := -1     # 开场那个陌生男人的卡；接上头以后就没有了
var hub := -1          # 你的事务所（对象）：陌生男人留下的第一家组织。归你的普通职员都收在它里面
var job := {}          # 眼下的委托 {card, tpl, subject, bring, all（说得通的答案 -> 那条边）}
var job_t := 0.0
var jobs_done := 0
var jobs_out := 0
var picks: Array = []  # 三选一：[牌摞]
var stage := 1
var pay_left := -1.0   # 离发薪还有几秒；-1 = 还没开始发薪
var paydays := 0
var tale := {}         # 数一数发生过什么：taken、grown、inside、red、ropes、snatched、cash……给教学、测试和机器人用


func _init(seed_value: int = -1) -> void:
	reset(seed_value)


func reset(seed_value: int = -1) -> void:
	if seed_value < 0:
		rng.randomize()
		seed_value = rng.randi() & 0x7fffffff
	rng.seed = seed_value
	world = Gen.generate(seed_value)
	for d in [cards, stacks, links, seen, card_of, gone, got, held, folded, boxed, bosses, hunts, job, tale]:
		d.clear()
	log.clear()
	balls.clear()
	picks.clear()
	next_id = 1
	time_scale = 1.0
	elapsed = 0.0
	phys_acc = 0.0
	paused = false
	result = ""
	job_t = 0.0
	jobs_done = 0
	jobs_out = 0
	stage = 1
	pay_left = -1.0
	paydays = 0
	for p in Defs.BALL_START:
		balls.append({"x": p.x, "y": p.y, "vx": 0.0, "vy": 0.0, "holder": 0, "aimer": 0, "moving": false, "slow": 0})
	var market := _new_card("place", "@market.name")
	cards[market].merge({"own": true, "does": "market"}, true)
	_add_to_stack(market, _new_stack(Defs.MARKET_POS))
	for i in maxi(1, peers.size()):
		_add_agent(i)
	# 开场永远从这里开始：一个不报名字的男人要见你的人。接上头，他就死了；他的死是第一个案子（_died），查下去拿到事务所（_begin）。
	stage = -1
	var man := Gen._obj(world, "person", "@stranger.name", Defs.STRANGER)
	world.objs[man].icons = {}
	gone[man] = true
	stranger = _new_card("person", "@stranger.name", man)
	_add_to_stack(stranger, _new_stack(Defs.JOB_POS))
	say("@log.start")


func _count(what: String, n := 1) -> void:
	tale[what] = tale.get(what, 0) + n


func _joined() -> void:
	_add_agent(peers.size() - 1)
	say("@log.joined")


# ---------------------------------------------------------------- 卡和位置

func _new_card(type: String, name_: String, obj := -1) -> int:
	var id := next_id
	next_id += 1
	cards[id] = {"type": type, "name": name_, "stack": 0, "own": false, "obj": obj, "sub": "", "icons": {}, "icon": "",
		"does": "", "level": 0, "home": Vector2.ZERO}
	if obj != -1:
		var o: Dictionary = world.objs[obj]
		cards[id].sub = o.sub
		cards[id].icons = o.get("icons", {}).duplicate()
		cards[id].icon = o.get("icon", "")
		cards[id].does = o.get("does", "")
		if o.has("method"):
			cards[id].method = o.method
			cards[id].rank = 1
		card_of[obj] = id
	return id


## 特工也是人：在真相图里没有线，归你。
func _add_agent(i: int) -> void:
	var a: Array = Defs.AGENTS[i % Defs.AGENTS.size()]
	var obj := Gen._obj(world, "person", a[0], Defs.AGENT)
	world.objs[obj].icons = {a[1]: 1}
	gone[obj] = true      # 委托不会问到他
	got[obj] = true
	var cid := _new_card("person", a[0], obj)
	cards[cid].own = true
	_add_to_stack(cid, _new_stack(_desk_spot()))


## 你这边多出 n 张没有来历的卡（现金、物资、做出来的东西）。旁边有同一种的散摞就放上去。
func _give(type: String, n: int, near: Vector2, icon := "") -> void:
	var sid := -1
	if type != "item":
		for id in stacks:
			var s: Dictionary = stacks[id]
			if s.holder == 0 and s.cards.size() + n <= Defs.STACK_MAX and not picks.has(id) \
					and s.cards.all(func(c): return cards[c].type == type and cards[c].own and not cards[c].has("marked")) \
					and not _blocked(Vector2(s.x, s.y), s.cards.size() + n, id):      # 再长下去会压住别的卡，就另起一摞
				sid = id
				break
	if sid == -1:
		sid = _new_stack(_own_spot(type, maxi(n, 2)))
	var fresh: Array = []
	if type != "cash":
		_count("+goods" if type == "goods" else "+item", n)
	for k in n:
		fresh.append(_make(type, icon))
		_add_to_stack(fresh[-1], sid)
	_fx_cards("out", fresh, near)


## 一张方法卡到你手里
func _give_method(key: String, near: Vector2) -> int:
	var cid := _new_card("item", "@method.%s.name" % key)
	cards[cid].own = true
	cards[cid].sub = Defs.METHOD_SUB
	cards[cid].method = key
	cards[cid].rank = 1
	_add_to_stack(cid, _new_stack(_own_spot("item")))
	_fx_cards("out", [cid], near)
	return cid


## 这一摞里对 target 用得上的方法卡（没有是 -1）：认这种卡、对的是别人的还是自己的、有一名特工去，摞里有它要的那一样（会的人或带着的东西都算）
func method_for(target: int, crew: Array) -> int:
	for m in crew:
		if not cards.has(m) or not cards[m].has("method") or not cards[m].own:
			continue
		var d: Dictionary = Defs.METHODS[cards[m].method]
		if d.own != cards[target].own or not d.on.has(cards[target].type) or (cards[target].has("foe") and d.result != "gone"):
			continue
		if crew.any(func(p): return p != target and cards[p].own and cards[p].type == "person" and not cards[p].has("staff") and not cards[p].has("train") and not cards[p].has("captive")) \
				and (d.icon == "" or crew.any(func(k): return k != target and cards[k].own and int(carries(k).get(d.icon, 0)) > 0)):
			return m
	return -1


func _make(type: String, icon := "") -> int:
	var cid := _new_card(type, "@card.%s" % type if icon == "" else "@item.%s" % icon)
	cards[cid].own = true
	cards[cid].icon = icon
	if icon != "":
		cards[cid].sub = Defs.MADE[icon]
	return cid


func _hidden(cid: int) -> bool:
	if boxed.has(cid):
		return true
	var c: Dictionary = cards[cid]
	return not c.own and c.type != "org" and c.obj != -1 and not hunts.has(cid) and folded.has(org_of(c.obj))


## 板上离 near 最近的空格。板子现在多大就在多大里找；满了往左、往下各长一圈（右边是你的桌面，不动）。
func _board_spot(near: Vector2) -> Vector2:
	var org: Vector2 = Defs.BOARD.position + Defs.BOARD_PAD
	var r := board_rect()
	var x1 := int((Defs.BOARD.size.x - Defs.BOARD_PAD.x) / Defs.BOARD_STEP.x)
	var x0 := int(floor((r.position.x + Defs.BOARD_PAD.x - org.x) / Defs.BOARD_STEP.x + 0.01))
	var y0 := int(floor((r.position.y + Defs.BOARD_PAD.y - org.y) / Defs.BOARD_STEP.y + 0.01))
	var y1 := int((r.end.y - org.y) / Defs.BOARD_STEP.y)
	for more in [0, 1, 2, 4, 8]:
		var best := Vector2.INF
		for y in range(y0, y1 + more):
			for x in range(x0 - more, x1):
				var p: Vector2 = org + Vector2(x, y) * Defs.BOARD_STEP
				if p.x >= Defs.BOARD_PAD.x and p.y >= Defs.BOARD_PAD.y and p == _clamp_pos(p) and not _blocked(p) \
						and p.distance_squared_to(near) < best.distance_squared_to(near):
					best = p
		if best != Vector2.INF:
			return best
	return _clamp_pos(near)


## 你这边新来的一张卡放哪：挨着你自己摆的同一种卡；还没有，才用默认的位置（作者 2026-12-27：资源摆在哪里让玩家自己定）
func _own_spot(type: String, n := 1) -> Vector2:
	var best := -1
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		var b: Dictionary = cards[s.cards[0]]
		if b.own and b.type == type and not (b.does == "market" or b.does == "order" or Defs.TRAINS.has(b.does)) and s.holder == 0 and s.x > Defs.BOARD.end.x and not picks.has(sid) and sid > best:
			best = sid
	return _desk_near(Vector2(stacks[best].x, stacks[best].y), n) if best != -1 else _desk_spot(n)


func _desk_spot(n := 1) -> Vector2:
	for y in 14:
		for x in Defs.DESK_COLS:
			var p: Vector2 = Defs.DESK + Vector2(x, y) * Defs.DESK_STEP
			if not _blocked(p, n) and not Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 3, Defs.CARD_H)).has_point(p + Vector2(10, 10)):
				return p
	return Defs.DESK


func _aside(near: Vector2, n := 1) -> Vector2:
	return _board_spot(near) if near.x < Defs.BOARD.end.x - Defs.CARD_W * 0.5 else _desk_near(near, n)


func _desk_near(near: Vector2, n := 1) -> Vector2:
	for ring in range(0, 12):
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) == ring:
					var p := _clamp_pos(near + Vector2(dx, dy) * Defs.DESK_STEP)
					if p.x > Defs.BOARD.end.x and p.y >= Defs.JOB_POS.y and not _blocked(p, n) \
							and not Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 3, Defs.CARD_H)).has_point(p + Vector2(10, 10)):
						return p
	return _desk_spot(n)


## 线索板现在有多大：不小于开局那一块，再把别人的卡都框进去。板子就是别人那些卡外面的框，
## 卡摆到哪儿它就长到哪儿（往左、往上、往下；右边是你的桌面，不动），挪回来它就缩回去。
func board_rect() -> Rect2:
	var r := Defs.BOARD
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		var b: int = s.cards[0]
		if not cards[b].own and cards[b].type != "job" and s.holder == 0 and not picks.has(sid) and not _hidden(b) \
				and s.x + Defs.CARD_W * 0.5 < Defs.BOARD.end.x:
			var sr := _stack_rect(s)
			r = r.merge(Rect2(sr.position - Defs.BOARD_PAD, sr.size + Defs.BOARD_PAD + Vector2(Defs.BOARD_PAD.x, 20.0)))
	r.size.x = Defs.BOARD.end.x - r.position.x
	return r


## 把一个对象摆到线索板上（已经在桌上就不动）
func _put(obj: int, near: Vector2) -> int:
	if card_of.has(obj):
		return card_of[obj]
	if gone.has(obj):
		return -1
	var o: Dictionary = world.objs[obj]
	var cid := _new_card(o.kind, o.name, obj)
	if o.kind == "person":
		cards[cid].level = Defs.PERSON_EXTRA
		pass
	if o.get("pin", false):
		cards[cid].pin = true
	if o.kind == "person":
		cards[cid].staff = true      # 说服过来的人都先是职员：在组织里干活，不是特工
		if o.get("able", false):
			cards[cid].able = true      # 有当特工的底子：摸透了才看得出来，再说服一次才能送去受训
		if o.get("foe", false):
			cards[cid].foe = true      # 敌对：认得你，拉拢不了
	var home := org_of(obj)
	if home != -1:
		folded.erase(home)
	# 板上的卡都归在它那家组织下面：那家的卡已经在板上，就摆到它旁边；还不在，就一起摆上来。
	# 这样每张卡都收得进一家组织里（点一下组织收起、再点摆出），不会有孤零零的账户。
	if home != -1 and home != obj and card_of.has(home) and not cards[card_of[home]].own:
		near = card_center(card_of[home])
	_add_to_stack(cid, _new_stack(_board_spot(near)))
	if home != -1 and home != obj and not card_of.has(home) and not gone.has(home):
		_put(home, card_center(cid))
	_fx_cards("out", [cid], near)
	return cid


# ---------------------------------------------------------------- 读桌子

func mine(cid: int) -> bool:
	return cards.has(cid) and cards[cid].own


## 你的特工（受训中的也算）。普通职员不在里面：他们不领你的薪水，不替你出手，只在组织里干活
## 这个人的替身是哪张卡；没有就是 -1
func double_of(who: int) -> int:
	for c in cards:
		if cards[c].own and int(cards[c].get("double", -1)) == who:
			return c
	return -1


func my_people() -> Array:
	return cards.keys().filter(func(id): return cards[id].own and cards[id].type == "person" and not cards[id].has("staff") and not cards[id].has("captive"))


func my_staff() -> Array:
	return cards.keys().filter(func(id): return cards[id].own and cards[id].type == "person" and cards[id].has("staff"))


## 桌上散着的现金（压在别人卡上的不算）
func purse() -> Array:
	return cards.keys().filter(func(id): return cards[id].type == "cash" and cards[id].own and not cards[id].has("marked") and mine(base(id)))


func base(cid: int) -> int:
	return stacks[cards[cid].stack].cards[0]


func points(cid: int) -> int:
	var n := 0
	for k in cards[cid].icons:
		n += cards[cid].icons[k]
	return n


## 这个对象归哪家组织：抓走它的那家，或者它本来的那家。没有就是 -1
func org_of(obj: int) -> int:
	if obj == -1 or not world.objs.has(obj):      # 不在真相图里的卡（黑市的货、买来的设施）
		return -1
	if held.has(obj):
		return held[obj]
	if world.objs[obj].kind == "org":
		return obj
	for eid in world.adj[obj]:
		var e: Dictionary = world.edges[eid]
		if Defs.slot_of(e.rel, Gen.side(e, Gen.other(e, obj))) == "pos":
			return Gen.other(e, obj)
	return -1


## 一家组织的全部位置（对象）
func seats(org: int) -> Array:
	return Gen.slot_edges(world, org, "pos").map(func(eid): return Gen.other(world.edges[eid], org))


func owned(org: int) -> bool:
	return seats(org).all(func(o): return got.has(o))


## 一个问号现在怎么样："q" 能查，"lock" 这头查不到，"" 没有要查的了
func slot_state(obj: int, slot: String) -> String:
	var left := Gen.slot_edges(world, obj, slot).filter(func(eid): return not seen.has(eid))
	if left.is_empty():
		return ""
	return "q" if left.any(func(eid): return Gen.can_see(world.edges[eid], obj)) else "lock"


func open_slots(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	if c.own or c.obj == -1:
		return []
	return Defs.SLOTS[c.type].filter(func(s): return slot_state(c.obj, s) != "")


## 这个人的底细查清了没有：他的「?」全翻开了，或者已经当面劝过他一回。没查清，看不出他有几点、有没有当特工的底子
func vetted(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	return c.type != "person" or c.own or c.obj == -1 or hunts.has(cid) or open_slots(cid).is_empty()


func solid(cid: int) -> int:
	var c: Dictionary = cards[cid]
	var org := org_of(c.obj) if not hunts.has(cid) else int(hunts[cid].org)
	return (int(world.objs[org].level) if org != -1 else 1) + int(c.level)


## 拿下它的价：实心（组织的级别）+ 空心（卡底还没翻开的问号）
func price(cid: int) -> int:
	return solid(cid) + open_slots(cid).size()


func takeable(cid: int) -> bool:
	return cards.has(cid) and not cards[cid].own and ["person", "place", "item"].has(cards[cid].type) and not cards[cid].has("pick") and not cards[cid].has("hostage") and not cards[cid].has("dead")


## 两张卡之间有没有一根查明的线
func tied(a: int, b: int) -> bool:
	var oa: int = cards[a].obj
	var ob: int = cards[b].obj
	if oa == -1 or ob == -1:
		return false
	return world.adj[oa].any(func(eid): return seen.has(eid) and Gen.other(world.edges[eid], oa) == ob) \
		or world.adj[ob].any(func(eid): return seen.has(eid) and Gen.other(world.edges[eid], ob) == oa)


## 所有检查都是同一个问题：这一摞**带的**，够不够这张卡**要的**。
## 一张卡带什么（名字 -> 几个）：它自己这一种算 1 个，再加它的图标。
## 人带他的本事；东西带它那一样图标 THING_PTS 个；现金、物资就只是它自己。
func carries(cid: int) -> Dictionary:
	var c: Dictionary = cards[cid]
	var out := {c.type: 1}
	if c.has("marked"):      # 被追踪的现金：对谁都花不了，只能洗
		return {"marked": 1}
	if c.type == "person":
		for k in c.icons:
			out[k] = c.icons[k]
	elif c.icon != "":
		out[c.icon] = worth(cid)
	elif c.type == "org" and c.own:      # 你的组织：它自己那一行的点数（Gen.might：3 到 20），再加收在里面的人。东西不算，那是库存
		var o: Dictionary = world.objs[c.obj]
		var kind: Dictionary = Defs.OFFICE if c.sub == "office" else Defs.ORG_TYPES[c.sub]
		out[kind.icon] = int(kind.get("base", Gen.might(o)))
		for k in inside(cid):
			if cards[k].type == "person":
				for name in cards[k].icons:
					out[name] = int(out.get(name, 0)) + int(cards[k].icons[name])
	return out


## 一件东西顶几点、一个账户里有几张现金：越难到手的越值（作者 2026-12-27：“拿到的报酬应该跟难度相对应”）。
## 有来历的 = 它那家的级别 + LOOT_EXTRA；没来历的（酬劳、工坊做的）= THING_PTS。
func worth(cid: int) -> int:
	var obj: int = cards[cid].obj
	if cards[cid].has("worth"):
		return int(cards[cid].worth)
	if obj == -1:
		return Defs.THING_PTS
	var org := org_of(obj) if not held.has(obj) else -1
	return (int(world.objs[org].level) if org != -1 else 1) + Defs.LOOT_EXTRA


## 收在这家组织里的卡
func inside(org_cid: int) -> Array:
	return boxed.keys().filter(func(c): return boxed[c] == cards[org_cid].obj)


## 这张卡在这一摞里能不能出力：人和东西都能；组织要有权限，也就是带着它的那个人也在这一摞里
func wields(cid: int, crew: Array) -> bool:
	return cards[cid].type != "org" or crew.any(func(c): return cards[c].own and cards[c].type == "person" and not cards[c].has("staff"))      # 你的组织，你的特工都带得动


## 用完会回来的卡：人，和装着人的组织（第 4 句）
func stays(cid: int) -> bool:
	return cards[cid].type == "person" or cards[cid].type == "org" or cards[cid].has("method") or cards[cid].has("fame")      # 名声不消耗；氛围是东西，用了就没


## 一张卡要什么。别人的卡：{"any": 认的那几样, "n": 价}，认的里面随便凑够 n。
## 自己的地点：{"all": {名字 -> 几个}}，每一样都要够。别的卡什么都不要。
func wants(cid: int) -> Dictionary:
	var c: Dictionary = cards[cid]
	if takeable(cid):
		return {"any": ["cash"] if c.has("offer") else accepts(cid, stacks[c.stack].cards.slice(1)), "n": price(cid)}
	if c.own and Defs.WORKS.has(c.does):      # 你的地点，和你的事务所：要什么、出什么
		return {"all": Defs.WORKS[c.does].needs}
	return {}


## 这几张卡一共带了多少 what
func carried(crew: Array, what: String) -> int:
	var n := 0
	for cid in crew:
		n += int(carries(cid).get(what, 0))
	return n


## 规则第 3 句：这几张卡用在 target 上，各出几点。返回 [[卡, 干净的点, 红边的点, 出力的图标]]
## 带的东西里，目标认的才算点；一摞里有个和目标有线相连的人，四种图标就都认。
## **只认同一种属性**（作者 2026-12-27：“需求是 6 点，应该用同一个属性凑 6 点，而不是 4 点武力、2 点谋略”）：
## 干净的那一列只算这一摞里凑得最多的那一种；红边（武力）另算一列，两列不相加。现金是资源，哪一列都能补。
## 不法行业的人
func outlaw(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	if c.type != "person" or c.own or c.obj == -1 or stage < Defs.OUTLAW_STAGE:      # 和警戒的卡一样，第四段以后才算数
		return false
	var org := int(hunts[cid].org) if hunts.has(cid) else org_of(c.obj)
	return org != -1 and Defs.OUTLAW.has(world.objs[org].sub)


## 这张卡认哪几样。不法行业的人：这一摞里没带着冷酷，声望就不算
func accepts(target: int, crew: Array) -> Array:
	var out: Array = Defs.accepts(cards[target].type, cards[target].sub)
	if outlaw(target) and not crew.any(func(c): return cards.has(c) and cards[c].get("fame", "") == Defs.OUTLAW_FAME):
		out = out.filter(func(k): return k != Defs.OUTLAW_ICON)
	return out


func tally(target: int, crew: Array) -> Array:
	var foe: bool = cards[target].has("foe")      # 敌对的人：什么都不认，只剩动武
	var shop: bool = cards[target].has("offer")      # 黑市的货：只认现金
	var ok: Array = ["cash"] if shop else accepts(target, crew) if not foe else []
	var inside := not foe and not shop and crew.any(func(c): return cards[c].own and cards[c].type == "person" and tied(c, target))
	var no_red: bool = Defs.ACCOUNTS.has(cards[target].sub) or (cards[target].type == "person" and method_for(target, crew) == -1)      # 对人动武要带一种方法：绑架、暗杀……
	var has_of := {}
	var sums := {}
	for cid in crew:
		has_of[cid] = carries(cid) if cards[cid].own and wields(cid, crew) else {}
		for k in has_of[cid]:
			if Defs.ICONS.has(k) and not Defs.ICONS[k].get("red", false) and (ok.has(k) or inside):
				sums[k] = int(sums.get(k, 0)) + int(has_of[cid][k])
	var best := ""
	for k in Defs.ICONS:
		if int(sums.get(k, 0)) > int(sums.get(best, 0)):
			best = k
	var out: Array = []
	for cid in crew:
		var has: Dictionary = has_of[cid]
		var row := [cid, 0, 0, ""]
		for k in has:
			if k == best:
				row[1] += has[k]
				row[3] = k
			elif k == "cash" and ok.has(k):
				row[1] += has[k]
			elif Defs.ICONS.has(k) and Defs.ICONS[k].get("red", false) and (ok.has(k) or inside or foe) and not no_red:
				row[2] += has[k]
				if row[3] == "":
					row[3] = k
		out.append(row)
	return out


## 这一摞用在 target 上一共几点：[走干净的那一种（加现金）, 走红边（加现金）]。两条路不相加。
func power(target: int, crew: Array) -> Array:
	var clean := 0
	var hot := 0
	for r in tally(target, crew):
		clean += r[1]
		hot += r[2] + (r[1] if cards[r[0]].type == "cash" else 0)
	return [clean, hot]


## 这张卡带去对 target 有没有用（叠不叠得上）：它带的东西里有目标认的
func helps(target: int, cid: int, crew: Array) -> bool:
	if not wields(cid, crew):
		return false
	if cards[target].has("offer"):      # 黑市的货：只有现金带得上去；要名声的，那一种名声也带得上去
		return carries(cid).has("cash") or (cards[cid].get("fame", "") != "" and cards[cid].fame == cards[target].get("fame", "-"))
	if cards[target].has("foe"):      # 敌对的人：只有武力带得上去
		return carries(cid).keys().any(func(k): return Defs.ICONS.has(k) and Defs.ICONS[k].get("red", false))
	var ok: Array = accepts(target, crew)
	if cards[cid].get("fame", "") == Defs.OUTLAW_FAME and outlaw(target):      # 冷酷带得到不法的人身上
		return true
	var inside := crew.any(func(c): return cards[c].own and cards[c].type == "person" and tied(c, target))
	return carries(cid).keys().any(func(k): return ok.has(k) or (inside and Defs.ICONS.has(k) and not (Defs.ICONS[k].get("red", false) and Defs.ACCOUNTS.has(cards[target].sub))))


## 这一摞要是叠到它上面，价那一排能亮到第几格。不是新规则：就是第 1、3 句先算一遍，画面拿起牌时用它把付得起的点亮。
func reach(target: int, crew: Array) -> int:
	var p := power(target, crew)
	return mini(price(target), maxi(p[0], p[1]))


func busy(cid: int) -> bool:
	return links.values().any(func(l): return l.a == cid)


## 带锁的「?」（他们在瞒）谁查得开：他一个人的点数盖得过实心点。算法和拿下它是同一个，第 3 句。红边不算：查东西不靠动武。
func can_open(who: int, target: int) -> bool:
	return tied(who, target) or tally(target, [who])[0][1] >= solid(target)      # 他认识的卡，瞒不住他


## 这个人现在能不能派出去查
func can_go(cid: int) -> bool:
	if not mine(cid) or cards[cid].type != "person" or busy(cid) or cards[cid].has("staff") or cards[cid].has("train") or cards[cid].has("captive"):
		return false
	var b := base(cid)
	return cards[b].own and cards[b].type != "place"


# ---------------------------------------------------------------- 意图

func _intent(_peer: int, kind: String, arg: Variant) -> void:
	match kind:
		"link":
			if arg is Array and arg.size() >= 2:
				add_link(int(arg[0]), int(arg[1]), str(arg[2]) if arg.size() > 2 else "")
		"unlink":
			links.erase(arg)
		"open":
			fold(int(arg))
		"debug":
			if arg is Array and arg.size() == 2:
				debug(str(arg[0]), arg[1])


func debug(cmd: String, arg: Variant) -> void:
	match cmd:
		"speed":
			time_scale = clampf(float(arg), 1.0, 10.0)
		"finish":
			for lid in links.keys():
				if links.has(lid):
					_finish(lid)


func take(peer: int, cid: int) -> void:
	if result != "" or not cards.has(cid) or _hidden(cid):
		return
	var sid: int = cards[cid].stack
	if picks.has(sid):
		_choose(sid)
		cid = stacks[sid].cards[0]
	if cards[cid].own and cards[base(cid)].own:      # 记住从哪儿拿起来的：人会回到这里
		var s: Dictionary = stacks[sid]
		for c in s.cards.slice(s.cards.find(cid)):
			cards[c].home = Vector2(s.x, s.y)
	super.take(peer, cid)


## 组织：点一下收起，再点一下摆出来
func fold(org_cid: int) -> void:
	if not cards.has(org_cid) or cards[org_cid].type != "org":
		return
	var org: int = cards[org_cid].obj
	var at := card_center(org_cid)
	if cards[org_cid].own:      # 你的组织：点一下把名下闲着的卡收进去（钉住的地点留下），再点一下摆出来。职员都收在事务所
		if stacks[cards[org_cid].stack].cards.size() > 1:
			return
		if not inside(org_cid).is_empty():
			_unbox(org)
			return
		var idle_: Array = cards.keys().filter(func(c): return cards[c].own and c != org_cid and not cards[c].has("pin") and not _hidden(c) \
			and stacks[cards[c].stack].cards.size() == 1 and stacks[cards[c].stack].holder == 0 \
			and ((org == hub and cards[c].has("staff") and not cards[c].has("able")) \
				or (cards[c].obj != -1 and cards[c].type in ["place", "item"] and org_of(cards[c].obj) == org)))
		for c in idle_:
			boxed[c] = org
		_fx_cards("in", idle_, at)
		return
	if folded.has(org):
		folded.erase(org)
		var out: Array = _members(org)
		for cid in out:
			var s: Dictionary = stacks[cards[cid].stack]
			var here := Vector2(s.x, s.y)
			s.x = -9999.0      # 先挪开，不挡自己
			var p := here if not _blocked(here) else _board_spot(here)
			s.x = p.x
			s.y = p.y
		_fx_cards("out", out, at)
	else:
		var all := _members(org)
		if all.is_empty() or all.any(func(c): return stacks[cards[c].stack].cards.size() > 1 or stacks[cards[c].stack].holder != 0 \
				or links.values().any(func(l): return l.b == c)):
			return      # 有人正忙着的，收不起来
		_fx_cards("in", all, at)
		folded[org] = true


## 你的组织摆开：里面的卡回到桌上
func _unbox(org: int) -> void:
	folded.erase(org)
	var out: Array = boxed.keys().filter(func(c): return boxed[c] == org)
	for c in out:
		boxed.erase(c)
		if cards.has(c):
			_to(cards[c].stack, _desk_spot())
	if card_of.has(org) and not out.is_empty():
		_fx_cards("out", out.filter(func(c): return cards.has(c)), card_center(card_of[org]))


func _members(org: int) -> Array:
	return cards.keys().filter(func(c): return not cards[c].own and cards[c].type != "org" and cards[c].obj != -1 \
		and not hunts.has(c) and org_of(cards[c].obj) == org)


# ---------------------------------------------------------------- 规则 1：连

func add_link(a: int, b: int, slot: String = "") -> void:
	if result == "" and cards.has(a) and cards.has(b) and my_people().has(a) and cards[b].own and cards[b].type == "org" and cards[b].obj != hub and cards[b].obj != world.faction:
		for other in manage.keys():      # 从你的特工拉线到你的一家组织：这家归他管。线留着；一人管一家，一家一个人管
			if manage[other] == b:
				manage.erase(other)
		manage[a] = b
		_count("managed")
		_fx("link", card_center(a), card_center(b), "")
		return
	if result == "" and cards.has(a) and cards.has(b) and my_people().has(a) and can_buffer(b):      # 拉线到你的一个人手或一处地点：它是他的隔断。再拉一次到别的卡就换
		buffer[a] = b
		_count("buffered")
		_fx("link", card_center(a), card_center(b), "")
		return
	if result != "" or a == b or not cards.has(b) or not can_go(a) or cards[b].own or _hidden(b):
		return
	var open := open_slots(b).filter(func(s): return (slot_state(cards[b].obj, s) == "q" or can_open(a, b)) \
		and not links.values().any(func(l): return l.b == b and l.slot == s))
	if slot == "" and not open.is_empty():
		slot = open[0]
	if not open.has(slot):
		return
	links[next_id] = {"a": a, "b": b, "slot": slot, "left": Defs.PROBE_TIME, "spent": 0}
	next_id += 1
	if watched(b) and not tied(a, b):      # 警戒的卡：直接去查，拉线的人暴露
		say(Loc.msg("log.watch", [cards[b].name, cards[a].name]))
		_expose(a, org_of(cards[b].obj))


## 一根线查到头：翻开那一个「?」，引出和它相连的卡。这个人带几点，这根线就能接着翻几个；点数用完线就收回。
func _finish(lid: int) -> void:
	var l: Dictionary = links[lid]
	_count("dug")
	_open(l.b, l.slot)
	l.spent = int(l.get("spent", 0)) + 1
	var open: Array = []
	if cards.has(l.a) and cards.has(l.b) and not cards[l.b].own and (l.spent < points(l.a) or tied(l.a, l.b)):
		open = open_slots(l.b).filter(func(s): return (slot_state(cards[l.b].obj, s) == "q" or can_open(l.a, l.b)) \
			and not links.values().any(func(o): return o != l and o.b == l.b and o.slot == s))
	if open.is_empty():
		links.erase(lid)
	else:
		l.slot = open[0]
		l.left = Defs.PROBE_TIME


## 翻开一张卡上的一个「?」：露出和它相连的卡
func _open(cid: int, slot: String) -> void:
	var obj: int = cards[cid].obj
	var fresh := Gen.slot_edges(world, obj, slot).filter(func(eid): return not seen.has(eid))      # 一格翻开就全翻开：翻一个，价就少一个
	if slot == "pos":
		fresh = [fresh[rng.randi_range(0, fresh.size() - 1)]] if not fresh.is_empty() else []      # 组织的位置一次翻一个
	for eid in fresh:
		_learn(eid)
	_count("probes")
	_fx("link", card_center(cid), card_center(cid), "")


func _learn(eid: int) -> void:
	if seen.has(eid):
		return
	seen[eid] = true
	if job.get("death", false) and job.all.values().has(eid):      # 死因查明了：他是被自己人灭口的。这件案子不用交，查到就算
		var at := card_center(job.card)
		_remove_card(job.card)
		job = {}
		job_t = Defs.JOB_GAP
		death = 2
		_count("death_known")
		say("@log.death")
		_give_method(Defs.DEATH_METHOD, at)
	var e: Dictionary = world.edges[eid]
	for pair in [[e.a, e.b], [e.b, e.a]]:
		if not card_of.has(pair[0]):
			var near: Vector2 = card_center(card_of[pair[1]]) if card_of.has(pair[1]) else Defs.BOARD.get_center()
			_put(pair[0], near)
	say(Loc.msg("log.link", [world.objs[e.a].name, Defs.RELS[e.rel].name, world.objs[e.b].name]))


# ---------------------------------------------------------------- 规则 2：叠

func _dropped(sid: int, target: int) -> void:
	var s: Dictionary = stacks[sid]
	var top: int = s.cards[0]
	if target != -1:
		var b: int = stacks[target].cards[0]
		if cards[b].type == "job":
			_answer(sid)
			return
		if s.cards.size() == 1 and cards[top].has("method") and stacks[target].cards.size() == 1 and cards[b].has("method") and cards[b].own \
				and cards[b].method == cards[top].method and maxi(int(cards[b].rank), int(cards[top].rank)) < Defs.METHOD_MAX:
			cards[b].rank = maxi(int(cards[b].rank), int(cards[top].rank)) + 1      # 两张同一种的方法合成一张，高一级
			_count("method_merged")
			_use([top], card_center(b))
			_fx("link", card_center(b), card_center(b), "")
			say(Loc.msg("log.merged", [cards[b].name, int(cards[b].rank)]))
			return
		if s.cards.size() == 1 and cards[top].has("line") and cards[b].own and cards[b].type == "place" and not ["market", "order"].has(cards[b].does):
			if cards[b].has("pin"):      # 已经钉着：不浪费
				_to(sid, _desk_near(Vector2(s.x, s.y)))
				return
			cards[b].pin = true      # 专线叠到你的地点上：用掉，这处地点从此钉住
			_count("pinned")
			say(Loc.msg("log.pinned", [cards[b].name]))
			_fx("link", card_center(b), card_center(b), "")
			_use([top], card_center(b))
			return
		if cards[b].does == "market" and s.cards.size() == 1 and cards[top].has("captive"):      # 绑来的人拿到黑市：换赎金，人放回去
			var back := points(top) + Defs.RANSOM_EXTRA
			var at := card_center(b)
			say(Loc.msg("log.ransomed", [cards[top].name, back]))
			_count("ransomed")
			for k in ["captive", "train"]:
				cards[top].erase(k)
			cards[top].own = false
			cards[top].level = int(cards[top].level) + Defs.PERSON_EXTRA + 1      # 吃过一次亏：以后更难动他
			cards[top].staff = true
			got.erase(cards[top].obj)
			if org_of(cards[top].obj) == -1:      # 他在哪家都没有位置（派来的人）：放了就走，不回桌上
				_drop_card(top)
			else:
				_to(sid, _board_spot(Defs.BOARD.get_center()))
			_count("$ransom", back)
			_give("cash", back, at)
			return
		if s.cards.size() == 1 and cards[top].own and int(cards[top].get("double", 0)) == -1 and my_people().has(b) and double_of(b) == -1:      # 没主的替身叠到你的特工身上：从此连着他
			cards[top].double = b
			cards[top].name = Loc.msg("double.name", [cards[b].name])
			_count("doubles")
			_fx("link", card_center(b), card_center(top), "")
			return
		if cards[b].type == "org" and cards[b].own and cards[b].obj == hub and s.cards.all(func(c): return cards[c].own and cards[c].has("staff")):
			for c in s.cards:      # 把职员拖到事务所上：收进去
				boxed[c] = hub
			_fx_cards("in", s.cards, card_center(b))
			return
		if fits(s.cards, target):
			_merge(sid, target)
			return
	# 没叠上：你的卡留在原地或挪到旁边；别人的卡只能待在板上
	var here := Vector2(s.x, s.y)
	if not cards[top].own and here.x + Defs.CARD_W * 0.5 > Defs.BOARD.end.x and not cards[top].type == "job":      # 板子左边、上边、下边随你摆，板子跟着长
		_to(sid, _board_spot(here))
	elif target != -1:
		_to(sid, _aside(here, s.cards.size()))


func _to(sid: int, p: Vector2) -> void:
	stacks[sid].x = p.x
	stacks[sid].y = p.y


## 这几张卡能不能叠到这一摞上。缺东西就不允许：叠不上去，不出文字。
func fits(moved: Array, target: int) -> bool:
	var t: Array = stacks[target].cards
	var b: int = t[0]
	if picks.has(target) or moved.any(func(c): return not cards[c].own or cards[c].type in ["place", "job"]):
		return false
	var all: Array = t.slice(1) + moved
	if takeable(b):
		if moved.any(func(c): return cards[c].type == "person" and (busy(c) or cards[c].has("staff") or cards[c].has("train") or cards[c].has("captive"))):
			return false      # 欠着薪的、正在查的、普通职员、还在受训的：不去碰别人的卡
		# 你的人哪儿都能去，东西和现金由他带着；带去没用的东西叠不上
		all = all.filter(func(c): return cards[c].own)      # 被扣着的人不算
		return all.any(func(c): return cards[c].type == "person") \
			and all.all(func(c): return cards[c].type == "person" or helps(b, c, all) \
				or (cards[c].has("method") and not Defs.METHODS[cards[c].method].own and Defs.METHODS[cards[c].method].on.has(cards[b].type)))      # 没权限的组织出不了力，也叠不上
	if cards[b].own and cards[b].type == "org" and Defs.WORKS.has(cards[b].does):      # 事务所也干活：一名特工带着它要的东西
		var crew := all.filter(func(c): return cards[c].type == "person")
		return crew.size() <= 1 and crew.all(func(c): return my_people().has(c) and not cards[c].has("train") and not busy(c)) \
			and all.all(func(c): return (wants(b).all.has(cards[c].type) and not cards[c].has("line")) or (cards[c].type == "item" and int(carries(c).get("force", 0)) > 0))      # 带武力的东西也放得上：守着这里
	if not cards[b].own or cards[b].type == "org":
		return false
	if moved.any(func(c): return cards[c].type == "org") and (cards[b].type != "person" or not wields(moved.filter(func(c): return cards[c].type == "org")[0], [b] + all)):
		return false      # 组织只叠到你的特工身上：由他带着
	if cards[b].type == "place":
		var hands := all.filter(func(c): return cards[c].type == "person")
		if Defs.TRAINS.has(cards[b].does):      # 安全屋和训练场只做一件事，受训：一个新人、一名带教的特工、学费
			return hands.filter(func(c): return cards[c].has("train")).size() <= 1 and hands.filter(func(c): return not cards[c].has("train")).size() <= 1 \
				and hands.all(func(c): return cards[c].has("train") or not (cards[c].has("staff") or busy(c))) \
				and all.all(func(c): return cards[c].type in ["person", "cash"] or cards[c].has("mood") or cards[c].get("method", "") == "feynman")
		if hands.any(func(c): return cards[c].has("train") or cards[c].has("captive")):
			return false
		if hands.size() > 1 or hands.any(func(c): return busy(c)):
			return false
		if cards[b].has("asks"):      # 收购单：只收它写着的那一样
			return all.all(func(c): return cards[c].type == "item" and cards[c].sub == cards[b].asks)
		if Defs.CLINICS.has(cards[b].does) and moved.size() == 1 and Defs.CLINIC_TAKES.has(cards[moved[0]].sub):
			return true      # 医院、实验室收血浆、器官
		var needs: Dictionary = wants(b).get("all", {})      # 地点要的东西才叠得上
		return all.all(func(c): return (needs.has(cards[c].type) and not cards[c].has("marked")) or int(carries(c).get("force", 0)) > 0 \
			or (cards[c].has("marked") and Defs.WASHERS.has(cards[b].does)) \
			or (cards[c].has("method") and Defs.METHODS[cards[c].method].own))      # 带武力的东西也放得上：守着这里。对自己的卡用的方法也放得上
	return true


func _step(dt: float) -> void:
	if result != "":
		return
	for lid in links.keys():
		var l: Dictionary = links.get(lid, {})
		if l.is_empty():
			continue
		if not cards.has(l.a) or not cards.has(l.b) or cards[l.b].own \
				or slot_state(cards[l.b].obj, l.slot) == "" or (slot_state(cards[l.b].obj, l.slot) == "lock" and not can_open(l.a, l.b)):
			links.erase(lid)
			continue
		l.left -= dt * (Defs.KNOWS_SPEED if tied(l.a, l.b) else 1.0)
		if l.left <= 0.0:
			_finish(lid)
	for sid in stacks.keys():
		if stacks.has(sid) and stacks[sid].cards.size() > 1 and stacks[sid].holder == 0:
			if not cards[stacks[sid].cards[0]].own:      # 别人的卡：查它、拿它
				_try_take(sid, dt)
			elif method_for(stacks[sid].cards[0], stacks[sid].cards.slice(1)) != -1:      # 对自己的卡用方法（清洗）：等一会儿，它就没了
				stacks[sid].progress += dt / Defs.TAKE_TIME
				if stacks[sid].progress >= 1.0:
					stacks[sid].progress = 0.0
					var mcard: int = method_for(stacks[sid].cards[0], stacks[sid].cards.slice(1))
					_purge(stacks[sid].cards[0], Defs.METHODS[cards[mcard].method].result == "sold")
			elif _learning(sid, dt):      # 在设施里学一种方法
				pass
			elif _clinic(sid, dt):      # 医院、实验室收血浆、器官
				pass
			elif recruit_price(stacks[sid].cards[0]) > 0:      # 你的职员里有底子的：再说服一次
				_try_recruit(sid, dt)
			else:
				_work(sid, dt)
	for sid in stacks.keys():      # 受训：凑齐了才往下走
		var who := training(sid) if stacks.has(sid) else -1
		if who == -1:
			continue
		var feynman: bool = stacks[sid].cards.any(func(c): return cards[c].get("method", "") == "feynman")
		cards[who].train -= dt / (Defs.FEYNMAN_SLOW if feynman else 1.0)
		if cards[who].train <= 0.0:
			var at := card_center(stacks[sid].cards[0])
			var crew: Array = stacks[sid].cards.filter(func(c): return cards[c].type == "person")
			var fames_: Array = stacks[sid].cards.filter(func(c): return cards[c].has("mood"))
			if not fames_.is_empty() and cards[fames_[0]].icon != best_icon(who):      # 受训时放着一张氛围或名声：他以后长出来的第二样就是它带的那一样
				cards[who].second = cards[fames_[0]].icon
				if cards[fames_[0]].has("left"):      # 氛围用了就没；名声留着
					_use([fames_[0]], at)
			if feynman:      # 费曼学习法：带教的人得经验
				for m in crew:
					if m != who and my_people().has(m):
						_xp(m, points(who) * Defs.XP_STEP)
						break
			_use(stacks[sid].cards.filter(func(c): return cards[c].type == "cash" and not cards[c].has("marked")).slice(0, points(who)), at)
			cards[who].erase("train")
			cards[who].erase("captive")      # 绑来的人训完，也是你的特工了
			_count("trained")
			say(Loc.msg("log.trained", [cards[who].name]))
			if int(tale.get("trained", 0)) == Defs.FEYNMAN_AT and not cards.values().any(func(c): return c.get("method", "") == "feynman"):
				_give_method("feynman", at)
				say(Loc.msg("log.learned", ["@method.feynman.name"]))
			_fx("link", at, at, "")
			_home(crew)
	for sid in stacks.keys():      # 安全屋的另外两个用处：暴露的特工蛰伏；一个人洗被追踪的现金
		if not stacks.has(sid):
			continue
		var s: Dictionary = stacks[sid]
		var b: int = s.cards[0]
		if not cards[b].own or not Defs.TRAINS.has(cards[b].does) or s.holder != 0 or training(sid) != -1:
			continue
		var crew: Array = s.cards.slice(1).filter(func(c): return cards[c].type == "person" and cards[c].own and not cards[c].has("train"))
		var hot_: Array = crew.filter(func(c): return cards[c].has("hot"))
		var dirty: Array = s.cards.filter(func(c): return cards[c].has("marked"))
		if crew.is_empty() or (hot_.is_empty() and dirty.is_empty()):
			s.erase("lay")
			s.erase("wash")
			continue
		if not hot_.is_empty():      # 蛰伏
			s.lay = float(s.get("lay", 0.0)) + dt / Defs.LAY_TIME
			if s.lay >= 1.0:
				s.lay = 0.0
				_clean(hot_[0])
				continue
		else:
			s.erase("lay")
		if not dirty.is_empty():      # 洗钱：躲着的人也顺手洗
			s.wash = float(s.get("wash", 0.0)) + dt / Defs.WASH_TIME
			if s.wash >= 1.0:
				s.wash = 0.0
				var at := card_center(b)
				_use([dirty[0]], at)
				_give("cash", 1, at)
				_count("washed")
				if dirty.size() == 1 and hot_.is_empty():      # 洗完了：人回去
					_home(crew)
		else:
			s.erase("wash")
	for sid in stacks.keys():      # 自己洗钱的设施：被追踪的现金叠着就洗，不用人
		if not stacks.has(sid) or stacks[sid].holder != 0 or not cards[stacks[sid].cards[0]].own or not Defs.WASHERS.has(cards[stacks[sid].cards[0]].does):
			continue
		var s2: Dictionary = stacks[sid]
		var dirty2: Array = s2.cards.filter(func(c): return cards[c].has("marked"))
		if dirty2.is_empty():
			s2.erase("wash")
			continue
		s2.wash = float(s2.get("wash", 0.0)) + dt / Defs.WASH_TIME
		if s2.wash >= 1.0:
			s2.wash = 0.0
			_use([dirty2[0]], card_center(s2.cards[0]))
			_give("cash", 1, card_center(s2.cards[0]))
			_count("washed")
	_hunt(dt)
	if pay_left >= 0.0:
		pay_left -= dt
		if pay_left <= 0.0:
			_payday()
	_job_step(dt)
	_moods(dt)
	_next_stage()


## 用自己的地点：人在、东西够，就一直干下去。
## 招他当特工的价（第二次说服）。只有归了你、有底子、还是职员的人才有；别的卡是 0
func recruit_price(cid: int) -> int:
	var c: Dictionary = cards[cid]
	return points(cid) + Defs.RECRUIT_EXTRA if c.type == "person" and c.own and c.has("able") and c.has("staff") else 0


## 第二次说服：和第 3 句一样凑点，只是对象是你自己的职员。要有一名特工在场；够了，他就不再是职员，可以送去受训
func _try_recruit(sid: int, dt: float) -> void:
	var s: Dictionary = stacks[sid]
	var who: int = s.cards[0]
	var crew: Array = s.cards.slice(1)
	var need := recruit_price(who)
	if not crew.any(func(c): return my_people().has(c) and not cards[c].has("train")) or power(who, crew)[0] < need:
		s.progress = 0.0
		return
	s.progress += dt / Defs.TAKE_TIME
	if s.progress < 1.0:
		return
	var at := card_center(who)
	var left := need
	var spent: Array = []
	for people in [true, false]:      # 人先出力，东西和现金补到够为止
		for r in tally(who, crew):
			if stays(r[0]) != people or r[1] <= 0 or (left <= 0 and not people):
				continue
			left -= r[1]
			if not people:
				spent.append(r[0])
	_use(spent, at)
	s.progress = 0.0
	cards[who].erase("staff")
	cards[who].train = Defs.TRAIN_TIME * points(who)
	_count("recruited")
	say(Loc.msg("log.recruited", [cards[who].name]))
	_fx("link", at, at, "")
	_home(stacks[sid].cards.slice(1).filter(func(c): return cards.has(c)))


## 这一摞是不是在受训：安全屋上，一个新人、一名带教的特工、够数的学费。是就返回那个新人
func training(sid: int) -> int:
	var s: Array = stacks[sid].cards
	if not Defs.TRAINS.has(cards[s[0]].does) or stacks[sid].holder != 0:
		return -1
	var new_: Array = s.filter(func(c): return cards[c].has("train"))
	if new_.size() != 1 or not s.any(func(c): return cards[c].type == "person" and not cards[c].has("train") and not cards[c].has("staff")):
		return -1
	return new_[0] if s.filter(func(c): return cards[c].type == "cash" and not cards[c].has("marked")).size() >= points(new_[0]) else -1


func job_at(sid: int) -> String:
	var s: Array = stacks[sid].cards
	var b: Dictionary = cards[s[0]]
	var needs: Dictionary = wants(s[0]).get("all", {})
	if needs.is_empty() or needs.keys().any(func(k): return carried(s.slice(1), k) < int(needs[k])):
		return ""
	if hunts.values().any(func(x): return x.tied == s[0]):
		return ""      # 被人盯上的地点瘫痪：查完之前不干活
	if Defs.WORKS[b.does].out == "point" and s.slice(1).any(func(c): return cards[c].type == "person" and points(c) >= Defs.DRILL_MAX):
		return ""      # 练到头了
	return b.does


## 学方法：一名会这一样的特工 + 学费，叠在会教的设施上，过一阵出来一张方法卡。已经有这一种就不再教
func _learning(sid: int, dt: float) -> bool:
	var s: Dictionary = stacks[sid]
	var b: int = s.cards[0]
	if not Defs.LEARN.has(cards[b].does) or s.cards.any(func(c): return cards[c].has("train")):
		return false
	var row: Dictionary = Defs.LEARN[cards[b].does]
	var icon: String = Defs.METHODS[row.method].icon
	var who: Array = s.cards.slice(1).filter(func(c): return my_people().has(c))
	if icon != "" and not s.cards.slice(1).any(func(c): return cards[c].own and int(carries(c).get(icon, 0)) > 0):
		who = []
	var fee: Array = s.cards.filter(func(c): return cards[c].type == "cash" and not cards[c].has("marked"))
	if who.is_empty() or fee.size() < int(row.cash) or cards.values().any(func(c): return c.own and c.get("method", "") == row.method):
		s.erase("learn")
		return false
	s.learn = float(s.get("learn", 0.0)) + dt / float(row.time)
	s.progress = s.learn
	if s.learn >= 1.0:
		s.erase("learn")
		s.progress = 0.0
		var at := card_center(b)
		_use(fee.slice(0, int(row.cash)), at)
		_home(who)
		_give_method(row.method, at)
		_count("learned")
		_deed("learn", at)
		say(Loc.msg("log.learned", ["@method.%s.name" % row.method]))
	return true


func _work(sid: int, dt: float) -> void:
	var does := job_at(sid)
	var s: Dictionary = stacks[sid]
	if does == "":
		s.progress = 0.0
		return
	s.progress += dt / Defs.WORKS[does].time
	if s.progress < 1.0:
		return
	var at := card_center(s.cards[0])
	var hands_: Array = s.cards.filter(func(c): return cards[c].type == "person")
	var who: int = hands_[0] if not hands_.is_empty() else -1      # 黑市不用人：东西拖上去就卖
	# 要的东西用掉（人会回来，第 4 句），出它写着的那一样
	var needs: Dictionary = Defs.WORKS[does].needs
	var worth := 1      # 卖掉的东西值几张（Defs.WORTH）
	for k in needs:
		if k != "person":
			var spent: Array = s.cards.filter(func(c): return cards[c].type == k and not cards[c].has("marked")).slice(0, int(needs[k]))
			for c in spent:
				worth = maxi(worth, int(Defs.WORTH.get(cards[c].sub, 1)))
			_use(spent, at)
	var base: int = s.cards[0]
	if ["market", "order"].has(does) and worth > 1:      # 在黑市卖了一件违禁品
		_vice(at)
	if cards[base].has("asks"):
		worth = int(cards[base].pays)
	var out: String = Defs.WORKS[does].out
	if out == "point":      # 练出来的是他身上的一点
		if who != -1:
			cards[who].icons[best_icon(who)] += 1
			_count("drilled")
			_fx("link", card_center(who), card_center(who), "")
	elif out == "marked":      # 印出来的钱：被追踪的现金
		_give_marked(int(Defs.WORKS[does].get("n", 1)), at)
		_count(does)
	elif out == "line":      # 专线：一件没有图标的东西，只对你的地点有用
		var lc := _make("item")
		cards[lc].name = "@line.name"
		cards[lc].sub = "@line.sub"
		cards[lc].line = true
		_add_to_stack(lc, _new_stack(_own_spot("item")))
		_fx_cards("out", [lc], at)
	else:
		var row: Dictionary = Defs.WORKS[does]
		var had := cards.keys()
		if out == "cash":
			_count("$sale", int(row.get("n", 1)) + worth - 1)
		_give(out, int(row.get("n", 1)) + (worth - 1 if out == "cash" else 0), at, str(row.get("icon", best_icon(who) if who != -1 else "")) if out == "item" else "")
		if out == "cash" and worth > 1:
			_count("sold_dear")
		if out == "item":
			_deed("make", at)
		if row.has("made"):      # 这处设施出的东西有自己的名字
			for c in cards:
				if not had.has(c):
					cards[c].name = "@made." + does
					cards[c].sub = row.made
	_count(does)
	if cards.has(base) and cards[base].has("asks"):      # 收到了：单子撤掉
		_home(stacks[sid].cards.slice(1))
		_remove_card(base)
	if stacks.has(sid):
		stacks[sid].progress = 0.0


func best_icon(who: int) -> String:
	var best := ""
	for k in cards[who].icons:
		if best == "" or cards[who].icons[k] > cards[who].icons[best]:
			best = k
	return best


## 用掉几张卡：收进 at 那里，从此没有了
func _use(cids: Array, at: Vector2) -> void:
	_fx_cards("in", cids, at)
	for cid in cids:
		var u: Dictionary = cards[cid]      # 流量的账：每种卡用掉多少（只给统计看）
		if u.own and u.obj == -1 and not u.has("method"):
			_count(("$washed" if u.has("marked") else "$out") if u.type == "cash" else "-goods" if u.type == "goods" else "-item" if u.type == "item" else "-other")
		_drop_card(cid)


## 一张卡离开桌子。它是谁就再也不出现。
func _drop_card(cid: int) -> void:
	var obj: int = cards[cid].obj
	if obj != -1:
		card_of.erase(obj)
		gone[obj] = true
	hunts.erase(cid)
	_remove_card(cid)


# ---------------------------------------------------------------- 规则 3、4、5：点数够了就归你

func _try_take(sid: int, dt: float) -> void:
	var s: Dictionary = stacks[sid]
	var target: int = s.cards[0]
	if s.cards.size() < 2 or not takeable(target):
		return
	var need := price(target)
	var rows := tally(target, s.cards.slice(1))
	var pw := power(target, s.cards.slice(1))
	var clean: int = pw[0]
	if cards[target].has("fame") and not s.cards.slice(1).any(func(c): return cards[c].get("fame", "") == cards[target].fame):
		s.progress = 0.0      # 要名声的货：没带着那一种名声，谈不成
		return
	if maxi(pw[0], pw[1]) < need:      # 叠是接触：点数不够，什么都不发生。要查，从远处拉线
		s.progress = 0.0
		return
	s.progress += dt / Defs.TAKE_TIME
	if s.progress < 1.0:
		return
	if cards[target].has("offer"):      # 黑市的货：付够了就是买下
		_buy(sid)
		return
	var red_ok := clean < need      # 干净的够就不动红边
	# 人先出力，东西和现金补到够为止
	var left := need
	var used: Array = []            # 出了力的 [卡, 图标, 动没动红边]
	for people in [true, false]:
		for r in rows:
			if stays(r[0]) != people or (left <= 0 and not people):
				continue
			var pts: int = r[1] if not red_ok else r[2] + (r[1] if cards[r[0]].type == "cash" else 0)
			if pts <= 0:
				continue
			left -= pts
			used.append([r[0], r[3], red_ok and r[2] > 0])
	_win(target, need, used)


func _win(target: int, need: int, used: Array) -> void:
	var at := card_center(target)
	var c: Dictionary = cards[target]
	var hunter: bool = hunts.has(target)
	var org: int = int(hunts[target].org) if hunter else org_of(c.obj)
	var freed: int = int(hunts[target].tied) if hunter and hunts[target].hold else -1      # 他手里扣着的人
	var crew: Array = stacks[c.stack].cards.slice(1).filter(func(id): return id != freed)
	if hunter:      # 来人控制住，和别人一样先是职员（不发薪，进事务所，点数算给事务所）；有底子的再说服一次、受训，才是特工
		c.staff = true
		if world.objs[c.obj].get("able", false):
			c.able = true
	var people: Array = crew.filter(func(id): return cards[id].type == "person")
	_count("taken")
	_count("taken_" + c.type)
	# 日志照这一回是怎么得手的写行话：动了红边、花了现金、用的是它认的本事；都不是，就是靠线进去的
	var how := "inside"
	if used.any(func(u): return u[2]):
		how = "force." + c.type
	elif used.any(func(u): return cards[u[0]].type == "cash"):
		how = "cash." + c.type
	else:
		for u in used:
			if Defs.accepts(c.type, c.sub).has(u[1]):
				how = u[1] + "." + c.type
				break
	if target == stranger:
		how = "meet"
	if people.any(func(id): return tied(id, target)):
		_count("inside")
	if used.any(func(u): return cards[u[0]].type == "cash"):
		_count("bought")
	# 5 拿下比自己强的，带头的人（最先叠上去的）就长一点
	for u in used:
		if cards[u[0]].type == "person":
			_xp(u[0], need)
			break
	# 6 红边用到外面，留一根线
	var red: Array = used.filter(func(u): return u[2])
	var bait := -1
	if not red.is_empty():
		var hot: Array = red.filter(func(u): return cards[u[0]].type == "person")
		bait = hot[0][0] if not hot.is_empty() else people[0]
		if c.type == "place":      # 强夺来的地方，他们会来夺回去
			bait = target
		_count("red")
	# 带着方法，就是方法说的那件事：扣着（绑架）或者没了（暗杀、狙击）。不带方法，对人动不了武
	var arms: Array = crew.filter(func(id): return cards[id].type == "item" and int(carries(id).get("force", 0)) > 0)
	var odds: float = 0.0 if arms.any(func(id): return Defs.QUIET.has(cards[id].sub)) else float(Defs.LOUD.weapon if not arms.is_empty() else Defs.LOUD.bare)
	var fate := ""
	var mc := method_for(target, crew) if target != stranger else -1
	if mc != -1:      # 来人也一样：没有例外
		var d: Dictionary = Defs.METHODS[cards[mc].method]
		fate = "kill" if d.result == "gone" else "abduct"
		how = fate
		odds = 0.0 if arms.any(func(id): return Defs.QUIET.has(cards[id].sub)) else loud(mc)
		if bait == -1:      # 没动红边也一样：带了方法，出手的人就可能暴露
			bait = people[0]
			_count("red")
		_count("method_" + str(cards[mc].method))
		if int(cards[mc].rank) < Defs.METHOD_MAX and need >= int(cards[mc].rank) * Defs.METHOD_GROW:      # 办成一件比它强的事，方法也长一级
			cards[mc].rank += 1
			_count("method_grown")
			_deed("refine", at)
			_fx("link", card_center(mc), card_center(mc), "")
	# 4 东西和现金用掉，人回去
	_use(used.filter(func(u): return not stays(u[0])).map(func(u): return u[0]), at)
	hunts.erase(target)
	c.own = true
	c.level = 0
	got[c.obj] = true
	held.erase(c.obj)
	say(Loc.msg("log.took." + how, [c.name]))
	if hunter and mc == -1 and red.is_empty():      # 来查你的人，没动武就收服了
		_deed("spare", at)
	if freed != -1:      # 被扣走的自己人带回来了
		_deed("rescue", at)
	if freed != -1 and cards.has(freed):
		_free(freed)
	_home(crew.filter(func(id): return cards.has(id)))
	for h in hunts.keys():      # 派他来的人归你了：他收手
		if hunts.has(h) and int(hunts[h].boss) == c.obj:
			say(Loc.msg("log.stood_down", [c.name, cards[h].name]))
			_count("stood_down")
			_call_off(h)
	var known: Array = world.adj[c.obj].duplicate() if target != stranger else []      # 归你了，就什么都不瞒你（接头不算：他什么都没来得及说）
	if Defs.ACCOUNTS.has(c.sub):
		for eid in known:
			_learn(eid)
		var cash := worth(target)
		_drop_card(target)
		_count("$account", cash)
		_give("cash", cash, at)
	else:
		_to(c.stack, _own_spot(c.type))
		if fate != "":      # 绑来的人不是你的人：扣在你手里。有底子的可以送去安全屋策反
			c.erase("staff")
			c.captive = true
			_count("abducted" if fate == "abduct" else "killed_theirs")
			if c.has("able"):
				c.train = Defs.TRAIN_TIME * points(target)
		elif c.has("staff") and not c.has("able") and hub != -1 and card_of.has(hub):      # 普通职员：进事务所。有底子的留在外面，等你再说服一次
			boxed[target] = hub
			_fx_cards("in", [target], card_center(card_of[hub]))
		for eid in known:
			_learn(eid)
		if c.type == "person":      # 他是你的人了：他来往的那些人是哪家的，他也说得出（作者 2026-12-27：招募了他，他应该把他知道的都告诉我）
			for eid in known:
				if world.edges[eid].rel == "contact":
					for e2 in world.adj[Gen.other(world.edges[eid], c.obj)].duplicate():
						if world.edges[e2].rel == "works":
							_learn(e2)
	_fx("link", at, at, "")
	if org != -1 and owned(org) and not (card_of.has(org) and cards[card_of[org]].own):
		if not card_of.has(org):      # 那家的卡还没上过桌：这时候摆出来
			_put(org, at)
		cards[card_of[org]].own = true
		got[org] = true
		folded.erase(org)
		_to(cards[card_of[org]].stack, _desk_spot())
		say(Loc.msg("log.org", [world.objs[org].name]))
		for h in hunts.keys():
			if hunts[h].org == org:      # 他们没有人可派了
				_call_off(h)
		if owned(world.faction):      # 阵营下面的每一家都归你了
			result = "win"
			links.clear()
	if bait != -1 and c.type != "place":      # 动武暴不暴露，看用的办法：静的不暴露，普通武器和空手各有机会；强夺地方，地方必定暴露
		if _roll() >= odds:
			say("@log.unseen")
			bait = -1
	if bait != -1 and org != -1 and not owned(org):
		_expose(bait, org)
	if fate == "kill" and cards.has(target):      # 人没了：那个位置空出来（算拿掉了），卡从桌上消失
		_fx("hit", at, at, "")
		_drop_card(target)


## 人（和没用上的东西）回到拿起来之前的地方
func _home(crew: Array) -> void:
	for cid in crew:
		var old: int = cards[cid].stack
		stacks[old].cards.erase(cid)
		if stacks[old].cards.is_empty():
			stacks.erase(old)
		var h: Vector2 = cards[cid].home
		_add_to_stack(cid, _new_stack(h if h.x > Defs.BOARD.end.x and not _blocked(h) else _desk_spot()))


# ---------------------------------------------------------------- 规则 6、7：线和来的人

func _rope(org: int, who: int) -> void:
	_expose(who, org)


## 警戒的卡：别人的、带标记的。第四段教过“他们会派人来”以后才算数，之前不画也不咬人
func watched(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	return stage >= 4 and not c.own and c.obj != -1 and world.objs[c.obj].get("watch", false)


## 这张方法卡现在有多大机会让带它的人暴露：每高一级降一档，到顶不暴露
func loud(mc: int) -> float:
	return float(Defs.METHODS[cards[mc].method].loud) * float(Defs.METHOD_MAX - int(cards[mc].rank)) / float(Defs.METHOD_MAX - 1)


## 清洗：你自己的一个人或一处地点没了，查到它的线断在这儿。不暴露：这本身就是代价
func _purge(target: int, sold := false, quiet := false) -> void:
	var at := card_center(target)
	if not quiet and not sold and cards[target].own and ["person", "place"].has(cards[target].type):      # 除掉自己人、毁掉自己的地方：冷酷
		_deed("purge", at)
	if not quiet:
		_count("offloaded" if sold else "purged")
		say(Loc.msg("log.offloaded" if sold else "log.purged", [cards[target].name]))
	if sold:      # 脱手：换回现金
		_count("$offload", int(cards[target].get("level", 1)) + Defs.OFFLOAD_CASH)
		_give("cash", int(cards[target].get("level", 1)) + Defs.OFFLOAD_CASH, at)
	_home(stacks[cards[target].stack].cards.filter(func(id): return id != target))
	for h in hunts.keys():
		if hunts.has(h) and hunts[h].tied == target and not hunts[h].hold:
			_call_off(h)
	for a in buffer.keys():
		if a == target or buffer[a] == target:
			buffer.erase(a)
	manage.erase(target)
	for o in bosses.keys():
		if bosses[o] == target:
			bosses.erase(o)
	for lid in links.keys():
		if links[lid].a == target:
			links.erase(lid)
	boxed.erase(target)
	_fx("hit", at, at, "")
	_drop_card(target)
	if my_people().is_empty():
		result = "lose"
		links.clear()


func _roll() -> float:
	return luck if luck >= 0.0 else rng.randf()


## 你的一张卡暴露了：那家派人来查它。org = -1（掩护费没付上）就由还没归你的里面级别最低的那家来查。
func _expose(who: int, org: int) -> void:
	if not cards.has(who) or not cards[who].own:
		return
	if boxed.has(who):      # 收在事务所里的人手被查到：他得出来
		var from: int = boxed[who]
		boxed.erase(who)
		_to(cards[who].stack, _desk_spot())
		if card_of.has(from):
			_fx_cards("out", [who], card_center(card_of[from]))
	cards[who].hot = true
	_count("exposed")
	if org == -1 or owned(org):
		var left: Array = world.orgs.filter(func(o): return not owned(o))
		if left.is_empty():
			return
		left.sort_custom(func(x, y): return int(world.objs[x].level) < int(world.objs[y].level))
		org = left[0]      # 先注意到你的是离你最近的那家：还没归你的里面级别最低的
	_count("ropes")
	for h in hunts:
		if hunts[h].org == org and not hunts[h].hold and (hunts[h].tied == who or cards[who].type == "person"):      # 线还没了结又来一次：来的人多一个实心点，也多一点本事
			cards[h].level += 1
			for k in cards[h].icons:
				cards[h].icons[k] += 1
			_fx("hit", card_center(h), card_center(h), "")
			say(Loc.msg("log.rope_more", [world.objs[org].name]))
			return
	_send(org, who)


## 能当隔断的卡：你的人手（没收进事务所的也行），或者你的一处地点
func can_buffer(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	return c.own and ((c.type == "person" and c.has("staff") and not c.has("captive")) or c.type == "place")


## 追查顺着你的线走到的下一站：特工 → 他的隔断 → 事务所；你的地点 → 它那家（归你的）组织；你的组织 → 管它的特工。没有下一站是 -1
func upline(cid: int) -> int:
	var c: Dictionary = cards[cid]
	var office: int = card_of[hub] if hub != -1 and card_of.has(hub) and cards[card_of[hub]].own else -1
	if buffer.values().has(cid):
		return office
	if c.type == "person":
		if my_people().has(cid) and buffer.has(cid) and cards.has(buffer[cid]) and can_buffer(buffer[cid]):
			return buffer[cid]
		return office if my_people().has(cid) else -1
	if c.type == "place":
		var o := org_of(c.obj)
		return card_of[o] if o != -1 and o != hub and card_of.has(o) and cards[card_of[o]].own else -1
	if c.type == "org" and cid != office:
		for a in manage:
			if manage[a] == cid and cards.has(a) and my_people().has(a):
				return a
	return -1


## 躲完风头：换个名字，不再暴露，追他的人扑空
func _clean(who: int) -> void:
	var old: String = cards[who].name
	var names := {}
	for o in world.objs.values():
		names[o.name] = true
	for c in cards.values():
		names[c.name] = true
	cards[who].name = Names.person(rng, names).name
	cards[who].erase("hot")
	_count("cleaned")
	for h in hunts.keys():
		if hunts.has(h) and hunts[h].tied == who and not hunts[h].hold:
			_call_off(h)
	say(Loc.msg("log.cleaned", [old, cards[who].name]))
	_fx("link", card_center(who), card_center(who), "")
	_home([who])


## 那家派一个人来查 who（你的人或你的地方）。查完就动手（_strike）。
## 他带什么本事，就是来干什么的：带武力的来杀人、来夺地方；带权谋的来绑人。本事几点 = 那家的级别。
func _send(org: int, who: int) -> void:
	if stage >= Defs.FOE_STAGE:      # 他们派人来了：那家有一个人从此认得你
		var know: Array = seats(org).filter(func(o): return world.objs[o].kind == "person" and not got.has(o) and not gone.has(o) and not world.objs[o].get("foe", false))
		if not know.is_empty():
			var f: int = know[rng.randi_range(0, know.size() - 1)]
			world.objs[f].foe = true
			_count("foes")
			if card_of.has(f):
				cards[card_of[f]].foe = true
				_fx("hit", card_center(card_of[f]), card_center(card_of[f]), "")
	var plan: Array = Defs.HUNT[int(world.objs[org].level)]
	var also: Array = cards.keys().filter(func(c): return c != who and mine(c) and cards[c].obj != -1 and cards[c].type in ["person", "place"] \
		and org_of(cards[c].obj) == org and not cards[c].has("captive") and not hunts.values().any(func(h): return h.tied == c))
	for k in int(plan[0]):      # 级别高的一次来几个：第一个找这一张，其余的找你从他们那儿弄来的别的；没有别的，就都冲这一张来
		_send_one(org, who if k == 0 or also.is_empty() else also[(k - 1) % also.size()], float(plan[1]))
	say(Loc.msg("log.rope" if int(plan[0]) == 1 else "log.rope_many", [world.objs[org].name, cards[who].name, int(plan[0])]))


func _send_one(org: int, who: int, time: float) -> void:
	var names := {}
	for o in world.objs.values():
		names[o.name] = true
	var kind: String = str(Defs.ORG_TYPES[world.objs[org].sub].icon) if cards[who].type == "person" and Defs.ORG_TYPES.has(world.objs[org].sub) else "force"
	var role: String = Defs.HUNTERS[kind]
	if Defs.ORG_TYPES.has(world.objs[org].sub) and Defs.ORG_TYPES[world.objs[org].sub].icon == "force":
		if cards[who].type == "place":
			role = Defs.BOMBER
		elif cards[who].type == "person" and int(world.objs[org].level) >= Defs.SNIPER_LEVEL:
			role = Defs.SNIPER
	var obj := Gen.add_person(world, rng, role, [], "", names)
	gone[obj] = true
	world.objs[obj].icons = {kind: int(world.objs[org].level)}
	var boss := -1
	var contacts := seats(org).filter(func(o): return world.objs[o].kind == "person" and not got.has(o))
	if not contacts.is_empty():      # 他也有一个问号：派他来的是谁。线只记在他这一头。把那个人控制住，他就收手
		var to: int = contacts[rng.randi_range(0, contacts.size() - 1)]
		boss = to
		var eid: int = world.next
		world.next += 1
		world.edges[eid] = {"id": eid, "rel": "contact", "a": obj, "b": to, "attr": Defs.RELS.contact.attrs[0], "hide": ""}
		world.adj[obj].append(eid)
	var cid := _new_card("person", world.objs[obj].name, obj)
	cards[cid].level = Defs.HUNT_EXTRA
	hunts[cid] = {"org": org, "tied": who, "left": time, "time": time, "boss": boss, "hold": false}
	var from: Vector2 = card_center(card_of[org]) if card_of.has(org) else Defs.BOARD.get_center()
	_add_to_stack(cid, _new_stack(_board_spot(Vector2(Defs.BOARD.end.x, card_pos(who).y))))
	_fx_cards("out", [cid], from)
	_fx("hit", card_center(who), card_center(who), "")


func _hunt(dt: float) -> void:
	for h in hunts.keys():
		if not hunts.has(h):
			continue
		if hunts[h].hold:      # 人扣在他手里：到时间没赎、没抢回来，就撕票
			hunts[h].left -= dt
			if hunts[h].left <= 0.0:
				var who: int = hunts[h].tied
				hunts[h].hold = false
				say(Loc.msg("log.killed", [world.objs[hunts[h].org].name, cards[who].name]))
				_kill(who)
				_call_off(h)
			continue
		if not mine(hunts[h].tied):
			_call_off(h)
			continue
		var hid: bool = cards[h].sub == Defs.SNIPER and cards[base(hunts[h].tied)].own and cards[base(hunts[h].tied)].type == "place"
		hunts[h].left -= dt * (Defs.SNIPER_HIDE if hid else 1.0)
		if hunts[h].left <= 0.0:
			_strike(h)


func _call_off(h: int) -> void:
	if hunts.has(h) and hunts[h].hold and cards.has(hunts[h].tied):
		_free(hunts[h].tied)
	_home(stacks[cards[h].stack].cards.slice(1))
	_drop_card(h)


## 被扣着的人回来了
func _free(who: int) -> void:
	cards[who].own = true
	cards[who].erase("hostage")
	_home([who])
	_count("freed")
	say(Loc.msg("log.freed", [cards[who].name]))


## 一个人没了：卡从桌上收走，再也回不来
func _kill(who: int) -> void:
	var at := card_center(who)
	_count("killed")
	for o in bosses.keys():
		if bosses[o] == who:
			bosses.erase(o)
	_fx("hit", at, at, "")
	_drop_card(who)
	if my_people().is_empty():
		result = "lose"
		links.clear()


## 查完了，动手。先比武力：线那头那一摞的武力不少于他的本事，他空手回去。
## 守不住：来杀的，人没了；来绑的，人被带走压在他那张卡上，付够他的价（现金就是赎金，武力就是抢）才回得来；来夺地方的，地方归回他们。
## 得手以后，他们顺着这一个，再去查你从他们那儿弄来的别的人和地方。
func _strike(h: int) -> void:
	if result != "":
		return
	var org: int = hunts[h].org
	var who: int = hunts[h].tied
	if boxed.has(who):
		_unbox(boxed[who])
	var sid: int = cards[who].stack
	stacks[sid].holder = 0
	var name_: String = cards[who].name
	if cards[h].sub != Defs.SNIPER and carried(stacks[sid].cards.filter(func(c): return cards[c].own), "force") >= points(h):
		say(Loc.msg("log.repelled", [name_, world.objs[org].name]))
		_count("repelled")
		_fx("hit", card_center(h), card_center(h), "")      # 守住了：来的人死在这儿
		_call_off(h)
		if not my_people().has(who) and not hunts.values().any(func(x): return x.tied == who):      # 地方、组织、人手守住了，线索就断了；特工身上的要去安全屋躲掉
			cards[who].erase("hot")
		return
	var bait := -1      # 反制的卡：他带的本事认哪一样，你手里又有，他拿走的就是它
	if cards[who].type == "person":
		for k in Defs.DECOYS:
			if cards[h].icons.has(k):
				for c in cards.keys():
					if c != who and cards[c].own and cards[c].sub == Defs.DECOYS[k] and not cards[c].has("captive") \
							and (not cards[c].has("double") or int(cards[c].double) == who):      # 替身只顶他连着的那个人
						bait = c
						break
	if bait != -1:
		say(Loc.msg("log.decoy", [world.objs[org].name, cards[bait].name]))
		_count("decoyed")
		var sender: int = int(hunts[h].boss)
		_call_off(h)
		_purge(bait, false, true)
		if result == "" and sender != -1 and not got.has(sender) and not gone.has(sender):      # 反过来查明了：派他来的人是谁、连着什么
			if not card_of.has(sender):
				_put(sender, Defs.BOARD.get_center())
			for eid in world.adj[sender].duplicate():
				_learn(eid)
		return
	_count("snatched")
	_fx("hit", card_center(who), card_center(who), "")
	var next := upline(who)
	for a in buffer.keys():      # 隔断没守住：这一站没了
		if buffer[a] == who:
			buffer.erase(a)
	if cards[who].type == "org":
		_call_off(h)
		if cards[who].obj == hub:      # 查到事务所：你的老巢暴露了
			say("@log.found")
			_count("found")
			result = "lose"
			links.clear()
			return
		cards[who].erase("hot")
		var seats_: Array = seats(cards[who].obj).filter(func(o): return card_of.has(o) and cards[card_of[o]].own and world.objs[o].kind != "item")
		seats_.sort_custom(func(x, y): return world.objs[x].kind == "place" and world.objs[y].kind != "place")
		if not seats_.is_empty():      # 那家少一个位置（先是地方），就不再全归你
			var lost: int = card_of[seats_[0]]
			say(Loc.msg("log.retaken", [world.objs[org].name, cards[lost].name]))
			if boxed.has(lost):
				boxed.erase(lost)
			_retake(lost, cards[who].obj)
	elif cards[who].type == "place" and cards[h].sub == Defs.BOMBER:      # 爆破：地方没了
		say(Loc.msg("log.blasted", [world.objs[org].name, name_]))
		_count("blasted")
		_call_off(h)
		_purge(who, false, true)
	elif cards[who].type == "place":
		say(Loc.msg("log.retaken", [world.objs[org].name, name_]))
		_call_off(h)
		_retake(who, org)
	elif cards[h].icons.has("force"):
		say(Loc.msg("log.killed", [world.objs[org].name, name_]))
		_call_off(h)
		_kill(who)
	elif cards[h].icons.has("tech"):      # 查账的：不动人，冻结你的现金（变成被追踪的，要洗过才能花）
		var frozen: Array = purse().slice(0, points(h))
		say(Loc.msg("log.frozen", [world.objs[org].name, frozen.size()]))
		_count("frozen", frozen.size())
		_call_off(h)
		_use(frozen, card_center(who))
		if not frozen.is_empty():
			_give_marked(frozen.size(), card_center(who))
	elif cards[h].icons.has("talk") and cards[who].obj != -1:      # 说客：他不再是你的人，回到线索板上
		say(Loc.msg("log.turned", [world.objs[org].name, name_]))
		_count("turned")
		_call_off(h)
		for lid in links.keys():
			if links[lid].a == who:
				links.erase(lid)
		if stacks[sid].cards.size() > 1:
			stacks[sid].cards.erase(who)
			_touch(sid)
			_add_to_stack(who, _new_stack(card_pos(who)))
		for k in ["hot", "staff", "train", "able"]:
			cards[who].erase(k)
		buffer.erase(who)
		manage.erase(who)
		cards[who].level = int(cards[who].level) + Defs.PERSON_EXTRA + 1
		_retake(who, org)
		if my_people().is_empty():
			result = "lose"
			links.clear()
	else:
		say(Loc.msg("log.snatched", [world.objs[org].name, name_]))
		for lid in links.keys():
			if links[lid].a == who:
				links.erase(lid)
		stacks[sid].cards.erase(who)
		if stacks[sid].cards.is_empty():
			stacks.erase(sid)
		else:
			_touch(sid)
		cards[who].own = false
		cards[who].hostage = true
		_add_to_stack(who, cards[h].stack)
		hunts[h].hold = true
		hunts[h].left = Defs.RANSOM_TIME
		if my_people().is_empty():
			result = "lose"
			links.clear()
	if result == "":
		if next != -1 and cards.has(next) and cards[next].own:      # 顺着线走到下一站
			say(Loc.msg("log.trail", [cards[next].name]))
			_expose(next, org)
		else:
			_chase(org, who)


## 一处地方（或一个人）归回他们，回到线索板上
func _retake(place: int, org: int) -> void:
	var c: Dictionary = cards[place]
	var at := card_center(place)
	_home(stacks[c.stack].cards.slice(1))
	c.own = false
	got.erase(c.obj)
	folded.erase(org)
	_to(c.stack, _board_spot(at))
	for o in world.orgs:      # 少了一个位置，那家就不算全归你
		if card_of.has(o) and cards[card_of[o]].own and not owned(o):
			_unbox(o)
			bosses.erase(o)
			cards[card_of[o]].own = false
			_to(cards[card_of[o]].stack, _board_spot(Defs.BOARD.position))


## 他们顺着刚得手的这一个，去查你从他们那儿弄来的别的人和地方（一次一个）
func _chase(org: int, was: int) -> void:
	if owned(org) or hunts.values().any(func(x): return x.org == org and not x.hold):
		return
	var assets: Array = cards.keys().filter(func(c): return c != was and cards[c].own and ["person", "place"].has(cards[c].type) \
		and cards[c].obj != -1 and org_of(cards[c].obj) == org and not hunts.values().any(func(x): return x.tied == c))
	if not assets.is_empty():
		_send(org, assets[rng.randi_range(0, assets.size() - 1)])


# ---------------------------------------------------------------- 规则 8：发薪

func _payday() -> void:
	pay_left = Defs.PAYDAY
	paydays += 1
	var short := 0
	var people := my_people()
	for i in range(people.size() - 1, 0, -1):      # 钱不够时谁暴露是随机的
		var j := rng.randi_range(0, i)
		var t: int = people[i]
		people[i] = people[j]
		people[j] = t
	for who in people:      # 掩护费：他几点就几张。付不起的暴露
		var money := purse()
		var cost := points(who)
		if money.size() < cost:
			short += 1
			_expose(who, -1)
		else:
			_count("$cover", cost)
			_use(money.slice(money.size() - cost), card_center(who))
	_count("unpaid", short)
	for c in cards.keys():      # 还暴露着、眼下没人在查的：他们再派人来
		if cards.has(c) and cards[c].own and cards[c].has("hot") and not hunts.values().any(func(x): return x.tied == c):
			_expose(c, -1)
	for a in manage.keys():      # 管着的组织慢慢出钱：有的是普通现金，有的是被追踪的
		var oc: int = manage[a]
		if not cards.has(a) or not my_people().has(a) or not cards.has(oc) or not cards[oc].own:
			manage.erase(a)
			continue
		if Defs.CLEAN_INCOME.has(cards[oc].sub):
			_count("$income")
			_give("cash", 1, card_center(oc))
		else:
			_give_marked(1, card_center(oc))
		_count("income")
	_stock()      # 黑市换一批货
	if paydays % Defs.REGROW_EVERY == 0:      # 别人的组织长回来：账户被拿走了开个新的，人没了来个新的。归你的组织不长
		var names := {}
		for o in world.objs.values():
			names[o.name] = true
		for org in world.orgs:
			if got.has(org) or int(world.objs[org].get("regrown", 0)) >= Defs.REGROW_MAX:
				continue
			var lost: Array = seats(org).filter(func(o): return got.has(o) or gone.has(o))
			var accounts: Array = lost.filter(func(o): return Defs.ACCOUNTS.has(world.objs[o].sub))
			var folk: Array = lost.filter(func(o): return world.objs[o].kind == "person")
			if accounts.is_empty() and folk.is_empty():
				continue
			var what := "account" if not accounts.is_empty() and (folk.is_empty() or int(world.objs[org].get("regrown", 0)) % 2 == 0) else "person"
			Gen.regrow(world, rng, org, what, names)
			world.objs[org].regrown = int(world.objs[org].get("regrown", 0)) + 1
			_count("regrown")
			if card_of.has(org) and not _hidden(card_of[org]):
				say(Loc.msg("log.regrow", [world.objs[org].name]))
				_fx("hit", card_center(card_of[org]), card_center(card_of[org]), "")
	if not job.is_empty() and jobs_done > 0 and paydays - job.day >= 2 and not job.get("death", false):      # 过了两次清查还没办成：换一件
		_remove_card(job.card)
		job = {}
		job_t = Defs.JOB_GAP
	say("@log.payday" if short == 0 else Loc.msg("log.short", [short]))


## 被追踪的现金：浅绿色，对谁都花不了，洗过才是普通现金
func _give_marked(n: int, near: Vector2) -> void:
	var sid := -1
	for id in stacks:
		var st_: Dictionary = stacks[id]
		if st_.holder == 0 and st_.cards.size() + n <= Defs.STACK_MAX and st_.cards.all(func(c): return cards[c].has("marked") and cards[c].own):
			sid = id
			break
	if sid == -1:
		sid = _new_stack(_own_spot("cash", 2))
	var fresh: Array = []
	for k in n:
		var cid := _make("cash")
		_count("$marked")
		cards[cid].name = "@card.marked"
		cards[cid].marked = true
		_add_to_stack(cid, sid)
		fresh.append(cid)
	_fx_cards("out", fresh, near)


# ---------------------------------------------------------------- 委托

## 委托卡上问的那句话
func _ask() -> String:
	if job.has("q"):
		return Loc.msg(str(job.q), [world.objs[job.subject].name])
	return str(Defs.TEMPLATES[job.tpl].q % world.objs[job.subject].name)


## 第四段以后的一件案子：是谁对陌生男人下的手。答案是他自己那一家的人；查明了，得到“清洗”这种方法
func _death_job() -> bool:
	if death != 0 or stage < 4 or stranger == -1 or not cards.has(stranger) or hub == -1:
		return false
	var man: int = cards[stranger].obj
	var inside: Array = seats(hub).filter(func(o): return o != man and world.objs[o].kind == "person")
	if inside.is_empty():
		return false
	var eid: int = world.next
	world.next += 1
	world.edges[eid] = {"id": eid, "rel": "contact", "a": man, "b": inside[0], "attr": Defs.RELS.contact.attrs[0], "hide": ""}
	world.adj[man].append(eid)
	world.adj[inside[0]].append(eid)
	var cid := _new_card("job", "@job.death.short")
	_add_to_stack(cid, _new_stack(Defs.JOB_POS))
	job = {"card": cid, "tpl": "meets", "subject": man, "bring": false, "day": paydays, "all": {inside[0]: eid}, "death": true, "q": "job.death.q"}
	death = 1
	jobs_out += 1
	return true


func _next_job() -> void:
	if _death_job():
		return
	var known: Array = card_of.keys()
	var made := {}
	var bring := jobs_out > 0 and jobs_out % Defs.BRING_EVERY == Defs.BRING_EVERY - 1 and my_people().size() >= Defs.BRING_CREW
	if jobs_out == 0:      # 开场：第一家的一个账户，经手人从账户这头查得到
		for c in Gen._candidates(world, Defs.FIRST_JOB):
			if made.is_empty() and org_of(c[0]) == world.orgs[0] and Defs.ACCOUNTS.has(world.objs[c[0]].sub) and org_of(c[2]) == world.orgs[0]:
				made = {"tpl": Defs.FIRST_JOB, "subject": c[0], "edge": c[1], "answer": c[2]}
				world.edges[c[1]].hide = ""
				for eid in world.adj[c[2]]:      # 第一个人查得到底：身上没有锁
					if world.edges[eid].hide == Gen.side(world.edges[eid], c[2]):
						world.edges[eid].hide = ""
	else:
		var tpls: Array = Defs.TEMPLATES.keys()
		if bring:      # 带来的是人
			for k in 8:
				var tpl: String = tpls[rng.randi_range(0, tpls.size() - 1)]
				if tpl == "money" or not Defs.TEMPLATES[tpl].path.is_empty():
					var j := Gen.make_job(world, known, seen.keys(), gone, rng, tpl, k % 2 == 0)
					if not j.is_empty() and world.objs[j.answer].kind == "person":
						made = j
						break
		if made.is_empty():
			bring = false
			made = Gen.make_job(world, known, seen.keys(), gone, rng, "", jobs_out % 2 == 1)
	if made.is_empty():      # 没查过的都问完了：拿桌上现成的再问，隔得久一点
		job_t = Defs.JOB_GAP_LATE
		made = _old_job()
		if made.is_empty():
			return
	jobs_out += 1
	gone[made.edge] = true
	var cid := _new_card("job", str(Defs.TEMPLATES[made.tpl].short))
	_add_to_stack(cid, _new_stack(Defs.JOB_POS if not _blocked(Defs.JOB_POS) else _desk_near(Defs.JOB_POS)))
	job = {"card": cid, "tpl": made.tpl, "subject": made.subject, "bring": bring, "day": paydays, "all": Gen.answers(world, made.tpl, made.subject)}
	_put(made.subject, card_center(cid))
	_fx("link", card_center(cid), card_center(cid), "")


## 答案已经查明、而且还在桌上的一问
func _old_job() -> Dictionary:
	var pool: Array = []
	for tpl in Defs.TEMPLATES:
		for c in Gen._candidates(world, tpl):
			if seen.has(c[1]) and card_of.has(c[0]) and card_of.has(c[2]):
				pool.append({"tpl": tpl, "subject": c[0], "edge": c[1], "answer": c[2]})
	return {} if pool.is_empty() else pool[rng.randi_range(0, pool.size() - 1)]


## 现在交得上去的答案（卡 -> 那条边）
func answers() -> Dictionary:
	var out := {}
	if job.is_empty():
		return out
	var all: Dictionary = job.all
	for obj in all:
		if seen.has(all[obj]) and card_of.has(obj):
			var cid: int = card_of[obj]
			if not job.bring or (cards[cid].own and not hunts.values().any(func(h): return h.tied == cid)):
				out[cid] = all[obj]
	return out


func _job_step(dt: float) -> void:
	if stage <= 0:      # 开场：只有他的死这一个案子
		return
	if not job.is_empty():
		if job.all.keys().all(func(o): return gone.has(o) and not card_of.has(o)):      # 答案已经不在了：换一件
			_remove_card(job.card)
			job = {}
			job_t = Defs.JOB_GAP
	elif picks.is_empty():
		job_t -= dt
		if job_t <= 0.0:
			_next_job()


## 把卡叠到委托上。「找到」看完还回来；「带来」交出去就没了。
func _answer(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var cid: int = s.cards[0]
	var here := Vector2(s.x, s.y)
	if s.cards.size() != 1 or not answers().has(cid):
		_to(sid, _desk_near(here) if cards[cid].own else _board_spot(here))
		return
	var at := card_center(job.card)
	if job.bring:
		_use([cid], at)
	else:
		_to(sid, _desk_near(here) if cards[cid].own else _board_spot(here))
	var twice := 2 if job.bring else 1
	_use([job.card], at)
	if job.get("case", false):      # 第一个案子：查出他是事务所的人，找到他留下的定金。不算一件委托
		job = {}
		say("@log.case")
		_count("$case", Defs.CASE_CASH)
		_give("cash", Defs.CASE_CASH, at)
		return
	job = {}
	jobs_done += 1
	job_t = Defs.JOB_GAP if jobs_out < Defs.JOBS_FRESH else Defs.JOB_GAP_LATE
	say("@log.job")
	var late: Array = Defs.PAY_LATE.filter(func(r): return stage >= int(r.from) and not (r.what == "double" and my_people().all(func(p): return double_of(p) != -1)))
	var base: Array = Gen._shuffled(rng, Defs.PAY_BASE)
	var pool: Array = [Defs.PAY[0], base[0], base[1] if late.is_empty() else late[rng.randi_range(0, late.size() - 1)]]      # 总有一样是现金：再穷也有路走
	pool = Gen._shuffled(rng, pool)
	for k in 3:
		var nsid := _new_stack(Defs.PICK_POS + Vector2(k * Defs.DESK_STEP.x, 0))
		var row: Dictionary = pool[k]
		for i in (int(row.n) + (1 if row.get("grow", false) and stage >= Defs.PAY_GROW else 0)) * (1 if row.get("one", false) else twice):
			var c := _pay_card(row)
			cards[c].own = false
			cards[c].pick = true
			_add_to_stack(c, nsid)
		picks.append(nsid)
		_fx_cards("out", stacks[nsid].cards, at)
	if my_people().is_empty():
		result = "lose"


## 一张氛围卡：带 1 点那一样，过一阵消退
func _give_mood(key: String, near: Vector2) -> int:
	var cid := _make("item", str(Defs.MOODS[key].icon))
	cards[cid].name = "@mood." + key
	cards[cid].sub = Defs.MOOD_SUB
	cards[cid].mood = key
	cards[cid].worth = 1
	cards[cid].left = Defs.MOOD_LIFE
	_add_to_stack(cid, _new_stack(_own_spot("item")))
	_fx_cards("out", [cid], near)
	_count("mood_" + key)
	say(Loc.msg("log.mood", ["@mood." + key]))
	return cid


## 做了一件算路线的事（Defs.DEEDS）：那条路线攒够分，来一张它的氛围
func _deed(key: String, near: Vector2) -> void:
	var row: Array = Defs.DEEDS[key]
	_count("deed_" + key)
	var k := "path_" + str(row[0])
	tale[k] = int(tale.get(k, 0)) + int(row[1])
	if rng.randf() < Defs.mood_odds(int(tale[k])):      # 不是攒够就给：攒得越多越可能来
		tale[k] = 0
		_give_mood(str(row[0]), near)


## 升一级要多少经验
func xp_need(who: int) -> int:
	return maxi(1, points(who)) * Defs.XP_STEP


## 得了经验；攒够就升级
func _xp(who: int, n: int) -> void:
	cards[who].xp = int(cards[who].get("xp", 0)) + n
	while int(cards[who].xp) >= xp_need(who):
		cards[who].xp = int(cards[who].xp) - xp_need(who)
		_level(who)


## 升一级：长哪一样
func _level(who: int) -> void:
	var icons: Dictionary = cards[who].icons
	var mine: Array = icons.keys().filter(func(k): return int(icons[k]) > 0)
	var k := best_icon(who)
	if k == "" or int(icons[k]) >= Defs.SECOND_AT:
		var pool: Array = mine
		if mine.size() < Defs.SKILLS_MAX:      # 擅长的到头了：长出另一样。受训时定过的，就是那一样
			pool = Defs.ICONS.keys().filter(func(x): return not mine.has(x))
			if pool.has(cards[who].get("second", "")):
				pool = [cards[who].second]
		k = pool[rng.randi_range(0, pool.size() - 1)]
	icons[k] = int(icons.get(k, 0)) + 1
	_count("grown")
	_fx("level", card_center(who), card_center(who), "")
	say(Loc.msg("log.levelup", [cards[who].name, "@icon." + k, int(icons[k])]))


func _vice(near: Vector2) -> void:
	_deed("vice", near)


## 氛围消退；同一种凑够了并成名声
func _moods(dt: float) -> void:
	var by := {}
	for c in cards.keys():
		if not cards.has(c) or not cards[c].has("left"):
			continue
		cards[c].left -= dt
		if cards[c].left <= 0.0 and stacks[cards[c].stack].cards.size() == 1:      # 正带着用的，用完再退
			_fx("hit", card_center(c), card_center(c), "")
			_remove_card(c)
			continue
		if stacks[cards[c].stack].cards.size() == 1 and stacks[cards[c].stack].holder == 0:
			by[cards[c].mood] = by.get(cards[c].mood, []) + [c]
	for key in by:
		if by[key].size() < Defs.MOOD_MERGE:
			continue
		var at := card_center(by[key][0])
		var spot := Vector2(stacks[cards[by[key][0]].stack].x, stacks[cards[by[key][0]].stack].y)
		for c in by[key].slice(0, Defs.MOOD_MERGE):
			_fx_cards("out", [c], at)
			_remove_card(c)
		var into: String = Defs.MOODS[key].into
		var f := _make("item", str(Defs.MOODS[key].fame))
		cards[f].name = "@fame." + into
		cards[f].sub = Defs.FAME_SUB
		cards[f].mood = key
		cards[f].fame = key
		cards[f].worth = 1
		_add_to_stack(f, _new_stack(spot))
		_fx("link", at, at, "")
		_count("fame_" + key)
		say(Loc.msg("log.fame", ["@fame." + into]))


## 你的医院、实验室收血浆、器官：不用人，钱比黑市少，不算黑市买卖
func _clinic(sid: int, dt: float) -> bool:
	var s: Dictionary = stacks[sid]
	var b: Dictionary = cards[s.cards[0]]
	if not (b.own and b.type == "place" and Defs.CLINICS.has(b.does)):
		return false
	var got_: Array = s.cards.slice(1).filter(func(c): return cards[c].type == "item" and Defs.CLINIC_TAKES.has(cards[c].sub))
	if got_.is_empty():
		return false
	s.progress += dt / 5.0
	if s.progress >= 1.0:
		s.progress = 0.0
		var at := card_center(s.cards[0])
		var n: int = maxi(1, int(Defs.WORTH[cards[got_[0]].sub]) - Defs.CLINIC_LESS)
		_use([got_[0]], at)
		_give("cash", n, at)
		_count("$sale", n)
		_count("clinic")
		_deed("lab" if b.does == "lab" else "heal", at)
	return true


## 黑市换一批货：没人在谈的旧货收走，按格子摆新的。你有几处能进货的设施，就多摆几件
func _stock() -> void:
	if stage < Defs.OFFER_STAGE:
		return
	for c in cards.keys():
		if cards.has(c) and cards[c].has("offer") and stacks[cards[c].stack].cards.size() == 1:
			_remove_card(c)
	var n: int = mini(Defs.OFFER_MAX, Defs.OFFER_BASE + cards.values().filter(func(c): return c.own and c.type == "place" and Defs.OFFER_MORE.has(c.does)).size())
	var rows: Array = Gen._shuffled(rng, Defs.OFFERS.filter(func(r): return stage >= int(r.from) \
		and not (r.what == "method" and cards.values().any(func(c): return c.get("method", "") == r.method))))
	n -= cards.values().filter(func(c): return c.has("offer")).size()      # 还有人在谈的那几件留着
	for slot in Defs.OFFER_SLOTS + range(Defs.OFFER_MAX).map(func(_i): return null):      # 黑市周围摆不下，就摆到你这边的空位上
		var pos: Vector2 = Defs.MARKET_POS + slot * Defs.DESK_STEP if slot != null else _desk_spot()
		if rows.is_empty() or n <= 0:
			break
		if slot != null and _blocked(pos):
			continue      # 这一格有卡
		n -= 1
		var row: Dictionary = rows.pop_back()
		var c := _pay_card(row)
		cards[c].own = false
		cards[c].offer = true
		if row.has("fame"):
			cards[c].fame = row.fame
		cards[c].level = int(row.price) - 1
		_add_to_stack(c, _new_stack(pos))
		_fx_cards("out", [c], Defs.MARKET_POS)
	_orders([])


## 黑市旁边挂收购单：没人理的旧单撤掉，再挂新的。收的是值钱的东西（WORTH）里，桌上见得到的那几样
func _orders(skip: Array) -> void:
	for c in cards.keys():
		if cards.has(c) and cards[c].has("asks") and stacks[cards[c].stack].cards.size() == 1:
			_remove_card(c)
	var seen_subs: Array = Defs.WORTH.keys().filter(func(k): return cards.values().any(func(c): return c.type == "item" and c.sub == k and (c.own or c.has("offer"))))
	var subs: Array = Gen._shuffled(rng, seen_subs if not seen_subs.is_empty() else Defs.WORTH.keys())
	var n: int = Defs.ORDERS - cards.values().filter(func(c): return c.has("asks")).size()
	for slot in Defs.OFFER_SLOTS + range(Defs.ORDERS).map(func(_i): return null):
		var pos: Vector2 = Defs.MARKET_POS + slot * Defs.DESK_STEP if slot != null else _desk_spot()
		if n <= 0 or subs.is_empty():
			break
		if slot != null and (_blocked(pos) or skip.has(pos)):
			continue
		n -= 1
		var sub: String = subs.pop_back()
		var c := _new_card("place", Loc.msg("order.name", [sub]))
		cards[c].merge({"own": true, "does": "order", "asks": sub, "pays": int(Defs.WORTH[sub]) + Defs.ORDER_MORE}, true)
		_add_to_stack(c, _new_stack(pos))
		_fx_cards("out", [c], Defs.MARKET_POS)


## 买下黑市的一件货：现金用掉，卡归你
func _buy(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var target: int = s.cards[0]
	var at := card_center(target)
	var need := price(target)
	_use(s.cards.slice(1).filter(func(c): return cards[c].type == "cash" and not cards[c].has("marked")).slice(0, need), at)
	if Defs.WORTH.has(cards[target].sub):
		_vice(at)
	_count("shopped")
	_count("$shop", need)
	say(Loc.msg("log.bought", [cards[target].name]))
	_home(stacks[sid].cards.slice(1))
	var c: Dictionary = cards[target]
	c.own = true
	c.level = 0
	c.erase("offer")
	c.erase("fame")
	if c.obj != -1:
		got[c.obj] = true
	stacks[sid].progress = 0.0
	_to(c.stack, _own_spot(c.type))
	_fx("link", at, at, "")


## 酬劳里的一张卡（PAY 的一行）
func _pay_card(row: Dictionary) -> int:
	var c := -1
	match str(row.what):
		"marked":
			c = _make("cash")
			cards[c].name = "@card.marked"
			cards[c].marked = true
		"made":
			var w: Dictionary = Defs.WORKS[row.does]
			c = _make("item", str(w.icon))
			cards[c].name = "@made." + str(row.does)
			cards[c].sub = w.made
		"thing":
			c = _make("item")      # 没有图标：不出点数，拿去卖
			cards[c].name = "@thing." + str(row.key)
			cards[c].sub = row.sub
		"place":
			c = _new_card("place", "@site." + str(row.does))
			cards[c].does = row.does
			cards[c].sub = row.sub
		"method":
			c = _new_card("item", "@method.%s.name" % row.method)
			cards[c].sub = Defs.METHOD_SUB
			cards[c].method = row.method
			cards[c].rank = 1
		"talent":
			var names := {}
			for o in world.objs.values():
				names[o.name] = true
			var obj := Gen.add_person(world, rng, Defs.TALENT_SUB, [], "", names)
			world.objs[obj].icons = {Defs.ICONS.keys()[rng.randi_range(0, Defs.ICONS.size() - 1)]: int(row.get("pts", 2))}
			world.objs[obj].able = true
			gone[obj] = true      # 不在真相图里：委托不会问到他
			c = _new_card("person", world.objs[obj].name, obj)
			cards[c].sub = Defs.TALENT_SUB
			cards[c].icons = world.objs[obj].icons.duplicate()
			cards[c].staff = true
			cards[c].able = true
		"double":
			c = _new_card("person", "@double.unbound")
			cards[c].staff = true      # 不是特工：不付掩护费
			cards[c].sub = Defs.DECOYS.force
			cards[c].double = -1      # 还没连着谁
		_:
			var icon: String = str(row.what) if Defs.ICONS.has(row.what) else ""
			c = _make("item" if icon != "" else str(row.what), icon)
	return c


## 三样里拿起哪一样，另外两样就没了
func _choose(sid: int) -> void:
	for id in picks:
		for c in stacks[id].cards.duplicate():
			if id == sid:
				_count("$marked" if cards[c].has("marked") else "$job" if cards[c].type == "cash" else "+goods" if cards[c].type == "goods" else "+item")
				cards[c].own = true
				cards[c].erase("pick")
			else:
				_remove_card(c)
	picks.clear()


# ---------------------------------------------------------------- 四段教学

func _next_stage() -> void:
	match stage:
		-1:
			if cards.has(stranger) and cards[stranger].own:
				_died()
		0:
			if hub != -1 and owned(hub):
				_begin()
		1:
			if jobs_done >= 1:      # 第一个案子（他在为谁做事）不算在里面
				stage = 2
				for p in my_people():      # 第一张要去控制的卡，得是开局特工的本行
					_lead(p)
				_scout()
		2:
			if tale.get("taken", 0) >= 2 or (tale.get("grown", 0) >= 1 and tale.get("taken", 0) >= 1):
				stage = 3
				_stock()
				for key in Defs.STAGE_METHODS.get(3, []):      # 开始有地点了：脱手
					_give_method(key, Defs.JOB_POS)
				pay_left = Defs.FIRST_PAYDAY
		3:
			if paydays >= 1 and tale.get("taken_place", 0) >= 1:
				stage = 4
				_give("item", 1, Defs.JOB_POS, "force")
				for key in Defs.STAGE_METHODS.get(4, []):      # 和枪一起出现的两种方法
					_give_method(key, Defs.JOB_POS)
				_put(world.faction, Defs.BOARD.end)      # 终点露面：一个阵营。拉线上去，把它下面的每一家翻出来
				say("@log.gun")
		4:
			if tale.get("red", 0) >= 1 and hunts.is_empty():
				stage = 5


## 事务所这一小家：陌生男人在它里面做事，它名下一处安全屋、一个留守的职员。都是真相图里的对象和线，和别的组织一样查、一样拿
func _office() -> Array:
	var man: int = cards[stranger].obj if cards.has(stranger) else -1
	hub = Gen._obj(world, "org", "@office.name", "office")
	world.objs[hub].does = "office"
	world.objs[hub].level = 1
	var den := Gen._obj(world, "place", "@house.name", "@house.sub")
	world.objs[den].does = "house"
	world.objs[den].pin = true      # 安全屋一开始就钉着
	var clerk := Gen._obj(world, "person", "@clerk.name", Defs.CLERK)
	world.objs[clerk].icons = {"plot": 1}
	var eid := -1
	if man != -1:
		eid = Gen._edge(world, "works", man, hub, "")
	Gen._edge(world, "owns_p", hub, den, "直接名下")
	Gen._edge(world, "works", clerk, hub, "")
	return [man, eid, den, clerk]


## 接上头了，他死了。什么都没留在你手上：他的卡留在线索板上，他的死是第一个案子（他在为谁做事）
func _died() -> void:
	var c: Dictionary = cards[stranger]
	var at := card_center(stranger)
	var made := _office()
	c.own = false
	c.dead = true
	got[c.obj] = true      # 他那个位置空了
	for k in ["taken", "taken_person", "inside", "bought", "grown"]:      # 接头不算进后面几段的进度
		tale.erase(k)
	_to(c.stack, _board_spot(Defs.BOARD.get_center()))
	_fx("hit", at, at, "")
	say("@log.died")
	var cid := _new_card("job", str(Defs.TEMPLATES["who"].short))
	_add_to_stack(cid, _new_stack(Defs.JOB_POS))
	job = {"card": cid, "tpl": "who", "subject": c.obj, "bring": false, "day": paydays, "all": {hub: made[1]}, "case": true}
	stage = 0


## 事务所的两个位置都归你了：它是你的第一家组织。这才开始接外面的委托
func _begin() -> void:
	for obj in seats(hub) + [hub]:
		gone[obj] = true      # 以后的委托不会问到自己家
	if not job.is_empty() and job.get("case", false):      # 案子没交就拿下了：算办成
		_use([job.card], card_center(job.card))
		job = {}
		_give("cash", Defs.CASE_CASH, Defs.DESK)
	_count("$case", Defs.START_CASH)
	_give("cash", Defs.START_CASH, Defs.DESK)
	job_t = 0.0
	_next_job()
	say("@log.office")
	stage = 1


## 测试和自测用：跳过开场，直接到事务所归你、第一件委托来了
func skip_intro() -> void:
	if stage > 0:
		return
	if stage == -1:
		cards[stranger].own = true
		_died()
	if not job.is_empty():
		_remove_card(job.card)
		job = {}
		_give("cash", Defs.CASE_CASH, Defs.DESK)
	for obj in seats(hub) + [hub]:
		var cid: int = _put(obj, Defs.BOARD.get_center()) if not card_of.has(obj) else card_of[obj]
		for eid in world.adj[obj]:
			seen[eid] = true
		if obj == cards[stranger].obj:
			continue
		got[obj] = true
		cards[cid].own = true
		cards[cid].level = 0
		_to(cards[cid].stack, _desk_spot())
		if cards[cid].has("staff"):
			boxed[cid] = hub
	_begin()



## 桌上要有一张这个人的本行认得的卡（第一家的，不算账户）。没有就顺着已经查到的线引出一张；没有线可引就直接摆上来。
## 第二段：线索板上放出第一个有底子的人，提示可以把他劝过来。那家没有这样的人，就让一个人有
func _scout() -> void:
	var pool: Array = seats(world.orgs[0]).filter(func(o): return world.objs[o].kind == "person" and not gone.has(o) and not got.has(o) and not (card_of.has(o) and cards[card_of[o]].own))
	if pool.is_empty():
		return
	var able: Array = pool.filter(func(o): return world.objs[o].get("able", false))
	var obj: int = able[0] if not able.is_empty() else pool[0]
	world.objs[obj].able = true
	var cid: int = card_of[obj] if card_of.has(obj) else _put(obj, Defs.BOARD.get_center())
	cards[cid].able = true
	say("@log.talent")      # 不点名：是谁，要查清了才知道


func _lead(person: int) -> void:
	var kind: String = Defs.ICONS[cards[person].icons.keys()[0]].on[0]
	var fits := func(obj: int) -> bool:
		return world.objs[obj].kind == kind and not Defs.ACCOUNTS.has(world.objs[obj].sub) and not gone.has(obj) and org_of(obj) == world.orgs[0]
	if card_of.keys().any(func(obj): return fits.call(obj) and takeable(card_of[obj])):
		return
	for obj in card_of.keys():
		for eid in world.adj[obj]:
			if not seen.has(eid) and fits.call(Gen.other(world.edges[eid], obj)):
				world.edges[eid].hide = ""
				_learn(eid)
				return
	for obj in world.objs:
		if fits.call(obj):
			_put(obj, Defs.BOARD.get_center())
			return


# ---------------------------------------------------------------- 快照

func _lines(cid: int) -> String:
	var c: Dictionary = cards[cid]
	var out: Array = []
	if c.type == "job":
		out.append(_ask())
		out.append("@note.bring" if job.bring else ("@note.death" if job.get("death", false) else "@note.find"))
	elif c.type == "org":
		var all := seats(c.obj)
		out.append(Loc.msg("note.org", [all.filter(func(o): return got.has(o)).size(), all.size()]))
	elif hunts.has(cid):
		out.append(Loc.msg("note.hold" if hunts[cid].hold else ("note.killer" if c.icons.has("force") else "note.hunter"), [world.objs[hunts[cid].org].name, cards[hunts[cid].tied].name]))
	elif c.has("marked"):
		out.append("@note.marked")
	elif c.has("method"):
		out.append(Loc.msg("note.method." + str(c.method), [int(c.rank), int(round(loud(cid) * 100.0))]))
	elif c.has("line"):
		out.append("@note.line")
	elif c.has("dead"):
		out.append("@note.dead")
	elif c.has("captive"):
		out.append("@note.captive_able" if c.has("train") else "@note.captive")
	elif c.has("train"):
		out.append("@note.train")
	elif c.has("foe") and not c.own:
		out.append("@note.foe")
	if outlaw(cid) and not c.has("foe"):
		out.append(Loc.msg("note.outlaw", ["@fame." + str(Defs.MOODS[Defs.OUTLAW_FAME].into)]))
	elif c.has("double"):
		out.append("@note.double" if int(c.double) != -1 else "@note.double_free")
	elif c.type == "person" and not vetted(cid):
		out.append("@note.unvetted")
	elif recruit_price(cid) > 0:
		out.append(Loc.msg("note.able_mine", [recruit_price(cid)]))
	elif c.type == "person" and c.has("able") and c.has("staff"):
		out.append("@note.able")
	elif c.type == "person" and c.has("staff") and not hunts.has(cid):
		out.append("@note.staff")
	if c.own and c.type == "person" and my_people().has(cid):
		out.append(Loc.msg("note.xp", [int(c.get("xp", 0)), xp_need(cid)]))
		if c.has("second") and c.icons.size() < Defs.SKILLS_MAX:
			out.append(Loc.msg("note.second", ["@icon." + str(c.second)]))
	if c.own and c.has("hot"):
		out.append("@note.hot_person" if c.type == "person" else "@note.hot")
	if watched(cid):
		out.append("@note.watch")
	if c.has("offer") and c.has("fame"):
		out.append(Loc.msg("note.fame_need", ["@fame." + str(Defs.MOODS[c.fame].into)]))
	if c.own and c.type == "org" and c.obj != hub and not manage.values().has(cid):
		out.append("@note.unmanaged")
	if c.own and buffer.values().has(cid):
		out.append("@note.buffer")
	if c.own and c.type == "person" and buffer.has(cid) and cards.has(buffer[cid]):
		out.append(Loc.msg("note.buffered", [cards[buffer[cid]].name]))
	if c.own and c.type == "person" and manage.has(cid) and cards.has(manage[cid]):
		out.append(Loc.msg("note.manages", [cards[manage[cid]].name]))
	if c.own and c.type == "person" and my_people().has(cid) and pay_left >= 0.0:
		out.append(Loc.msg("note.cover", [points(cid)]))
	if takeable(cid):
		out.append(Loc.msg("note.price", [price(cid), solid(cid), open_slots(cid).size()]))
		var inn := my_people().filter(func(p): return tied(p, cid)).map(func(p): return cards[p].name)
		if not inn.is_empty():
			out.append(Loc.msg("note.inside", ["、".join(inn)]))
	for h in hunts.values():
		if h.tied == cid:
			out.append(Loc.msg("note.tied", [world.objs[h.org].name]))
	return "\n".join(out)


func _face(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	var row: Array = []
	if c.type == "person":
		var many := points(cid) > 4
		for k in c.icons:
			for i in (1 if many else c.icons[k]):
				row.append([Defs.ICONS[k].pic, c.icons[k] if many else ""])
	elif c.icon != "":
		var lots := worth(cid) > 4      # 和人一样：多了就画一个图标加数字
		for i in (1 if lots else worth(cid)):
			row.append([Defs.ICONS[c.icon].pic, worth(cid) if lots else ""])
	elif c.has("method"):      # 方法要什么，画在卡上：一名特工，和它要的那一样
		row.append(["person", ""])
		if Defs.METHODS[c.method].icon != "":
			row.append([Defs.ICONS[Defs.METHODS[c.method].icon].pic, ""])
	elif c.type == "item":
		row.append(["cash", worth(cid)])
	var rows: Array = [] if row.is_empty() else [row]
	if c.type == "place" and Defs.WORKS.has(c.does):      # 地点要什么、出什么：照 WORKS 里那一行画
		var w: Dictionary = Defs.WORKS[c.does]
		var line: Array = []
		if w.needs.has("goods"):
			line.append(["supplies", w.needs.goods])
		if w.needs.has("item"):
			line.append(["item", ""])
		line.append(["arrow", ""])
		match w.out:
			"goods": line.append(["supplies", int(w.get("n", 1))])
			"cash": line.append(["cash", int(c.get("pays", w.get("n", 1)))])
			"item": line.append([Defs.ICONS[w.icon].pic if w.has("icon") else "item", ""])
		rows = [line]
	elif Defs.TRAINS.has(c.does):
		rows = [[["person", 2], ["cash", ""], ["arrow", ""], ["person", ""]]]
	if c.type == "org":
		rows = [[["people", "%d/%d" % [seats(c.obj).filter(func(o): return got.has(o)).size(), seats(c.obj).size()] if not (c.sub == "office" and c.own) else str(inside(cid).size())]]]
		if c.own and Defs.WORKS.has(c.does):      # 事务所能造专线：要什么画在卡上
			rows.append([["person", ""], ["supplies", Defs.CRAFT_GOODS], ["arrow", ""], ["wire", ""]])
		var unseen: int = seats(c.obj).filter(func(o): return not card_of.has(o) and not got.has(o)).size()
		if unseen > 0 and not c.own:      # 还有几个位置没翻出来
			rows[0].append(["unseen", unseen])
		var box: Dictionary = carries(cid)      # 收起来：画出里面一共带着什么
		box.erase("org")
		var ks: Array = box.keys()
		ks.sort_custom(func(x, y): return box[x] > box[y])      # 多的在前；一行两样，放得下
		for i in range(0, ks.size(), 2):
			rows.append(ks.slice(i, i + 2).map(func(k): return [Defs.ICONS[k].pic, box[k]]))
	if hunts.has(cid):
		rows.append([["time", ceili(hunts[cid].left)]])
	if c.type == "person" and c.has("able") and c.has("staff") and vetted(cid):      # 有底子的标记：摸透了才画。归你以后旁边写第二次说服的价
		rows.append([["candidate", recruit_price(cid) if c.own else ""]])
	if c.has("train"):      # 受训要什么，画在他身上：一处地点、一名特工、几张现金、多久
		rows.append([["place", ""], ["person", ""], ["cash", points(cid)]])
		rows.append([["time", ceili(c.train)]])
	var sub: String = c.sub
	if c.type == "org":
		sub = Defs.OFFICE.label if c.sub == "office" else Defs.FACTION.label if c.sub == "faction" else Defs.ORG_TYPES[c.sub].label
	elif c.type == "job":
		sub = "@job.bring" if job.bring else "@job.find"
	elif c.does == "market":
		sub = "@market.sub"
	elif c.does == "order":
		sub = "@order.sub"
	elif c.does == "house":
		sub = "@house.sub"
	return [c.type, sub, rows]


## 稀有的卡（只影响画法，只分稀有和不稀有）：比同一类的基础卡厉害才算（作者 2026-12-28）。
## 人：有特工资质（基础是普通人）。地点：招牌设施（基础是货场、工坊）。东西：比工坊做的一件值得多、卖得贵、或者动武不暴露。
## 方法：升过级（基础是 1 级）。组织：级别到了 RARE_ORG。现金、物资、委托没有稀有的。
func rare(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	match c.type:
		"person":
			return c.has("able") and vetted(cid)
		"place":
			return Defs.ORG_TYPES.values().any(func(o): return o.sign[1] == c.does)
		"item":
			if c.has("method"):
				return int(c.rank) > 1
			return Defs.WORTH.has(c.sub) or (c.icon != "" and (worth(cid) >= Defs.RARE_THING or Defs.QUIET.has(c.sub)))
		"org":
			return c.obj != -1 and c.sub != "faction" and c.sub != "office" and int(world.objs[c.obj].get("level", 0)) >= Defs.RARE_ORG
	return false


func _rows(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	var out: Array = []
	for slot in open_slots(cid):
		var p := -1.0
		for l in links.values():
			if l.b == cid and l.slot == slot:
				p = 1.0 - l.left / Defs.PROBE_TIME
		var how := slot_state(c.obj, slot)
		out.append([slot, Defs.SLOT_NAMES[slot], how, p, [Defs.opener(c.type), solid(cid)] if how == "lock" else []])      # 最后一项：锁着的要哪种图标、几点
	return out


func snapshot() -> Dictionary:
	var ans := answers()
	var ss: Array = []
	var ex := {}
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		if _hidden(s.cards[0]):
			continue
		var cs: Array = []
		for cid in s.cards:
			var c: Dictionary = cards[cid]
			var mark := 2 if c.own or c.has("pick") else 0
			if ans.has(cid) or (c.type == "job" and not ans.is_empty()):
				mark = 1
			cs.append([cid, c.type, 0, 0, [], _lines(cid), c.name, [], mark, _face(cid)])      # 卡底不再摆带字的「?」：没翻开的就是价里那几个空心点
			var x := {}
			if c.type == "org" and c.sub == "faction":
				x.cause = true      # 主张：画法和组织不同
			if c.has("foe") and not c.own:
				x.hunter = true      # 敌对的人和来找你的人一样画：色条是红的
			if rare(cid):
				x.rare = true      # 稀有：色条渐变，卡身上半染一层
			if can_go(cid):
				x.go = true      # 右上角有图钉：能从他这儿拉线出去查
			if not c.own and not open_slots(cid).is_empty():
				x.q = open_slots(cid).size()      # 还有几个「?」没翻开：线能拉到它上面
			if c.type == "person":
				x.icons = c.icons
			elif c.icon != "":
				x.icons = {c.icon: worth(cid)}
			elif c.type == "org" and c.own:
				x.icons = carries(cid)
				x.icons.erase("org")
			if hunts.has(cid):
				x.hunter = true
			if c.does != "":
				x.does = c.does
			if c.has("pin"):
				x.pinned = true
			if c.has("method"):
				x.method = c.method
				x.rank = int(c.rank)
			if c.has("mood"):
				x.mood = c.mood
				if c.has("left"):
					x.left = int(ceil(float(c.left)))
			if c.has("marked"):
				x.marked = true
			if (c.own and c.type == "org" and c.obj != hub and c.obj != world.faction) or can_buffer(cid):
				x.wire = true      # 你的特工可以拉线到这张卡上：管这家，或者拿它当隔断
			if (c.own and c.has("hot")) or watched(cid):
				x.watch = true      # 警告条纹：别人的是警戒的卡，你的是暴露了
			if c.has("pick"):
				x.pick = true
			if not x.is_empty():
				ex[cid] = x
		var b: int = s.cards[0]
		if cards[b].type == "org" and not cards[b].own and not open_slots(b).is_empty():      # 别人的组织还有没翻出来的位置：也画成「?」，拉线上去翻
			ex.get_or_add(b, {}).dots = [0, open_slots(b).size(), 0, open_slots(b).filter(func(sl): return slot_state(cards[b].obj, sl) == "lock").size(), ""]
		if takeable(b):
			var pw := power(b, s.cards.slice(1))
			var paid: int = maxi(pw[0], pw[1])
			var shut: int = open_slots(b).filter(func(sl): return slot_state(cards[b].obj, sl) == "lock").size()
			# 价：[实心几个, 没翻开的几个, 叠上去的点数, 其中他们在瞒的几个, 瞒着的要哪种本事]
			ex.get_or_add(b, {}).dots = [solid(b), open_slots(b).size(), paid, shut, Defs.ICONS[Defs.opener(cards[b].type)].pic if Defs.opener(cards[b].type) != "" else ""]
			var can := {}      # 谁手上拿着的那一摞，叠上来能亮到第几格
			for hid in stacks:
				if stacks[hid].holder != 0 and hid != sid:
					can[stacks[hid].holder] = reach(b, s.cards.slice(1) + stacks[hid].cards)
			if not can.is_empty():
				ex[b].can = can
			if cards.keys().any(func(p): return cards[p].own and cards[p].type == "person" and tied(p, b)):
				ex[b].inside = true      # 你有人和它有线相连：能带别人进去
			if open_slots(b).any(func(s): return slot_state(cards[b].obj, s) == "lock"):
				ex[b].opens = my_people().filter(func(p): return can_open(p, b))      # 锁着的「?」谁查得开
		ss.append({"i": sid, "x": s.x, "y": s.y, "h": s.holder, "p": s.progress if recruit_price(b) > 0 and s.progress > 0.0 else (1.0 - cards[training(sid)].train / (Defs.TRAIN_TIME * points(training(sid)))) if training(sid) != -1 else s.progress if job_at(sid) != "" or (takeable(b) and s.progress > 0.0) else -1.0, "c": cs, "w": ""})
	var ls: Array = []
	for lid in links:
		ls.append([lid, links[lid].a, links[lid].b, 1.0 - links[lid].left / Defs.PROBE_TIME, "run", ""])
	for eid in seen:
		var e: Dictionary = world.edges[eid]
		if not card_of.has(e.a) or not card_of.has(e.b):
			continue
		var a: int = card_of[e.a]
		var b: int = card_of[e.b]
		if (cards[a].own and cards[b].own) or _hidden(a) or _hidden(b):
			continue
		ls.append([EDGE_ID + eid, a, b, -1.0, "ans" if ans.values().has(eid) else "yes", Defs.edge_label(e.rel, e.attr)])
	if not job.is_empty() and card_of.has(job.subject) and not _hidden(card_of[job.subject]):
		ls.append([JOB_ID, job.card, card_of[job.subject], -1.0, "tie", ""])
	for oc in cards:      # 别人的组织和它名下已经在桌上的卡：线没查明，也连着
		if cards[oc].type != "org" or cards[oc].own or _hidden(oc):
			continue
		for eid in Gen.slot_edges(world, cards[oc].obj, "pos"):
			var m: int = Gen.other(world.edges[eid], cards[oc].obj)
			if not seen.has(eid) and card_of.has(m) and not _hidden(card_of[m]) and not cards[card_of[m]].own:
				ls.append([OF_ID + eid, oc, card_of[m], -1.0, "tie", ""])
	for a in buffer:      # 特工和他的隔断
		if cards.has(a) and cards.has(buffer[a]) and not _hidden(a):
			var bc: int = buffer[a]
			if boxed.has(bc) and card_of.has(boxed[bc]):
				bc = card_of[boxed[bc]]
			if not _hidden(bc) and bc != a:
				ls.append([BUF_ID + a, a, bc, -1.0, "tie", "@tag.buffer"])
	for a in manage:      # 你的特工管着哪家：一根留着的人脉线
		if cards.has(a) and cards.has(manage[a]) and not _hidden(a) and not _hidden(manage[a]):
			ls.append([MAN_ID + a, a, manage[a], -1.0, "tie", ""])
	for h in hunts:
		if not hunts[h].hold:
			ls.append([HUNT_ID + h, h, hunts[h].tied, 1.0 - hunts[h].left / float(hunts[h].get("time", Defs.HUNT_TIME)), "aim", "@tag.hunt"])
	var text: Array = []
	for i in Loc.count("stage.%d.text" % stage):
		text.append(Loc.msg("stage.%d.text.%d" % [stage, i], [Loc.tx(str(world.objs[world.faction].name))]))
	return {"scene": "table", "paused": paused, "result": result, "ts": time_scale, "t": elapsed, "log": log.duplicate(),
		"stacks": ss, "ex": ex, "links": ls, "cur": cursors.duplicate(), "fx": fx.duplicate(),
		"boards": {0: board_rect()}, "btitle": {0: "@board.title"},
		"balls": balls.map(func(b): return [b.x, b.y, b.moving, b.holder, b.aimer]),
		"picks": [] if picks.is_empty() else [[Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 2 + Defs.CARD_W,
			Defs.CARD_H + Defs.STRIP * (picks.map(func(id): return stacks[id].cards.size()).max() - 1))), 3]],
		"stage": stage, "ask": "" if job.is_empty() else _ask(), "bring": job.get("bring", false), "guide": {"title": "@stage.%d.title" % stage, "text": text},
		"chart": chart(), "cash": purse().size(), "pay": ceili(pay_left) if pay_left >= 0.0 else -1, "solved": jobs_done, "done": result != "",
		"players": maxi(1, peers.size())}


## 组织图：一行是 [第几层, 名字, 说明, 暴露了没有]。事务所在上，下面是特工和人手，特工下面是他管的那家；最后是没人管的。
func chart() -> Array:
	var rows: Array = []
	if hub == -1 or not card_of.has(hub) or not cards[card_of[hub]].own:
		return rows
	var office: int = card_of[hub]
	var hands: Array = my_staff()
	var guard := 0
	for k in inside(office):
		guard += int(carries(k).get("force", 0))
	rows.append([0, cards[office].name, Loc.msg("chart.office", [my_people().size(), hands.size(), guard]), cards[office].has("hot")])
	for a in my_people():
		var k: String = cards[a].icons.keys()[0] if not cards[a].icons.is_empty() else ""
		var what := "chart.trainee" if cards[a].has("train") else ("chart.agent_hot" if cards[a].has("hot") else "chart.agent")
		rows.append([1, cards[a].name, Loc.msg(what, ["@icon." + k, points(a)]), cards[a].has("hot")])
		if buffer.has(a) and cards.has(buffer[a]):
			rows.append([2, cards[buffer[a]].name, "@chart.buffer", cards[buffer[a]].has("hot")])
		if manage.has(a) and cards.has(manage[a]):
			var oc: int = manage[a]
			rows.append([2, cards[oc].name, "@chart.clean" if Defs.CLEAN_INCOME.has(cards[oc].sub) else "@chart.traced", cards[oc].has("hot")])
	for oc in cards:
		if cards[oc].own and cards[oc].type == "org" and oc != office and cards[oc].obj != world.faction and not manage.values().has(oc):
			rows.append([1, cards[oc].name, "@chart.unmanaged", cards[oc].has("hot")])
	return rows


# ---------------------------------------------------------------- 存档

func dump() -> Dictionary:
	var out := {}
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not SAVE_SKIP.has(p.name):
			out[p.name] = get(p.name)
	return {"v": SAVE_VERSION, "base": out, "rng": [rng.seed, rng.state]}


func restore(d: Dictionary) -> bool:
	if d.get("v", 0) != SAVE_VERSION:
		return false
	for k in d.base:
		if k in self:
			set(k, d.base[k])
	rng.seed = d.rng[0]
	rng.state = d.rng[1]
	for sid in stacks:
		stacks[sid].holder = 0
	return true
