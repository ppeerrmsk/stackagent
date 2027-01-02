extends "res://core/table_base.gd"
## 桌面的权威状态，只在主机上存在。八句规则都在这里（全文见 docs/design/current-rules.md），界面只发意图、收快照。
##
## 1 连：从你的人拉线到别人卡上的「?」，翻开，露出和它相连的卡；带锁的要对得上的人   can_open /            add_link / _finish / _learn
## 2 叠：叠到别人的卡上是拿，叠到自己的地点上是用                          _dropped / _try_take / _work
## 3 人认谈和现金，地点认潜，东西认技，武都认；有个和它有线相连的人，整摞都算；带了对人的方法只数武力   tally / armed
## 4 人会回来，东西和现金用掉                                              _win
## 5 拿下比自己强的，带头的人就长一点                                              _win
## 6 碰红的会暴露：响的武力、警戒的卡                                    _expose
## 7 他们顺着你的线一站一站查，每站查完就动手；查到事务所你就输。进安全屋蛰伏、换个名字，线就断了   _hunt / _strike / upline / _clean
## 8 清查：每名特工几点就付几张现金，付不起的暴露；管着的组织这时出钱    _payday

const Gen = preload("res://core/world_gen.gd")
const Names = preload("res://data/names.gd")
const Loc = preload("res://core/loc.gd")

const SAVE_VERSION := 11
const SAVE_SKIP := ["rng", "cursors", "peers", "fx", "log", "cause", "learnt", "memo"]
const EDGE_ID := 1000000      # 快照里线的编号：查明的边、对方的线，和正在查的线错开
const HUNT_ID := 2000000
const SENT_ID := 6000000      # 来查你的人和派他来的那家之间的线
const JOB_ID := 3000000
const MAN_ID := 5000000       # 你的特工管着一家组织的那根线
const OF_ID := 4000000        # 一张卡和它那家组织之间还没查明的那条线：桌上两张都在，就画一条直线连着，看得出它是谁家的

var world := {}        # 真相图
var seen := {}         # 查明的边
var card_of := {}      # 对象 -> 它的那一张卡（全局只有一张）
var gone := {}         # 用掉、交出去的对象，和问过的边：不再出现
var got := {}          # 拿下过、还没被抢走的对象
var held := {}         # 被抓走的对象 -> 在哪家手里
var folded := {}       # 收起来的组织 -> 收的时候它的卡在哪
var boxed := {}        # 收在你自己的组织里的卡 -> 那家组织
var bosses := {}       # 你的组织 -> 带着它的那个人（权限）
var death := 0         # 陌生男人的死因：0 还没问，1 案子在桌上，2 查明了
var manage := {}       # 你的特工（卡） -> 他管的那家组织（卡）：一根留着不收的线
var luck := -1.0       # 测试用：不小于 0 时，掷骰子都用这个数
var hunts := {}        # 来找你的人（卡） -> {org, tied, left, boss 派他来的那个人（对象）, hold 人已经扣在他手里}
var stranger := -1     # 开场那个陌生男人的卡；接上头以后就没有了
var hub := -1          # 你的事务所（对象）：陌生男人留下的第一家组织。归你的普通人手都收在它里面
var job := {}          # 眼下的委托 {card, tpl, subject, bring, all（说得通的答案 -> 那条边）}
var job_t := 0.0
var jobs_done := 0
var jobs_out := 0
var picks: Array = []  # 三选一：[牌摞]
var stage := 1         # 第几段（Defs.S_…）
var stage_t := 0.0     # 这一段过了多久
var stage_from := 0    # 进这一段时清查过几次
var war_t := 0.0       # 主张露面以后，离它上一次派人过了多久
var plot := {}         # 主张名下正在筹划的下一次进攻：{org 哪一家, boss 筹划的那个人（对象）, tied 冲着你的哪张卡}
var creed := ""        # 你自己的主张是哪一种（Defs.MOODS 的键）：指挥所升到 CREED_AT 级时建立；"" = 还没建立
var naming: Array = [] # 等着取新名字的特工：{cid, peer 谁来取, was 原来叫什么}
var hands_on := {}     # 卡 -> 最后拿过它的玩家
var pay_left := -1.0   # 离发薪还有几秒；-1 = 还没开始发薪
var paydays := 0
var zones := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]      # 四块栏（线索板、黑市、收购、热点）被玩家从开局的位置挪开了多少
var tried := {}        # 做成过的配方："哪种地点|要什么" -> 做出来的叫什么。说明里列出来，不用背
var jams: Array = []     # 桌上的干扰圈：[{"x", "y", "left" 还管几秒}]
var hack_t := 0.0        # 离下一次看来不来黑客还有几秒
var scout_t := 0.0       # 排查的人离下一次动身还有几秒
var memo := {}           # 画一帧快照的时候记下的查询结果。画的时候状态不变，同一句只用问一遍；画完就清，平时是空的
var buzz_t := 0.0        # 离下一次看来不来热点还有几秒
var buzzed := {}         # 这一局来过的热点
var learnt: Array = [] # 刚查明的几条边：记录里说查明了几项时用
var tale := {}         # 数一数发生过什么：taken、grown、inside、red、ropes、snatched、cash……给教学、测试和机器人用


func _init(seed_value: int = -1) -> void:
	reset(seed_value)


func reset(seed_value: int = -1) -> void:
	if seed_value < 0:
		rng.randomize()
		seed_value = rng.randi() & 0x7fffffff
	rng.seed = seed_value
	world = Gen.generate(seed_value)
	for d in [cards, stacks, links, seen, card_of, gone, got, held, folded, boxed, bosses, hunts, job, tale, tried, hands_on, buzzed]:
		d.clear()
	book.clear()
	book_n = 0
	cause = -1
	balls.clear()
	picks.clear()
	zones = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	next_id = 1
	time_scale = 1.0
	elapsed = 0.0
	phys_acc = 0.0
	paused = false
	result = ""
	run = ""
	job_t = 0.0
	war_t = 0.0
	plot = {}
	creed = ""
	buzz_t = Defs.BUZZ_FIRST
	jobs_done = 0
	jobs_out = 0
	naming = []
	pay_left = -1.0
	paydays = 0
	for p in Defs.BALL_START:
		balls.append({"x": p.x, "y": p.y, "vx": 0.0, "vy": 0.0, "holder": 0, "aimer": 0, "moving": false, "slow": 0})
	for i in maxi(1, peers.size()):
		_add_agent(i)
	# 开场永远从这里开始：一个不报名字的男人要见你的人。接上头，他就死了；他的死是第一个案子（_died），查下去拿到事务所（_begin）。
	_goto(Defs.S_MEET)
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


# ---------------------------------------------------------------- 记录里的写法

## 几张卡的名字：同名的并成“名字 ×n”
func _list(cids: Array) -> String:
	var by := {}
	for c in cids:
		if cards.has(c):
			var n: String = called(c)
			by[n] = int(by.get(n, 0)) + 1
	var parts: Array = ["+"]
	for n in by:
		if parts.size() > 1:
			parts.append("@log.sep")
		parts.append(n)
		if by[n] > 1:
			parts.append(" ×%d" % by[n])
	return "@" + JSON.stringify(parts)


## 一样东西几份：“现金 ×3”
func _amount(key: String, n: int) -> String:
	return "@" + JSON.stringify(["+", key, " ×%d" % n])


## 几种属性各几点：“技术 2、声望 1”
func _pts(d: Dictionary) -> String:
	var parts: Array = ["+"]
	for k in d:
		if parts.size() > 1:
			parts.append("@log.sep")
		parts.append("@icon." + str(k))
		parts.append(" %d" % int(d[k]))
	return "@" + JSON.stringify(parts)


## 从编号 id0 起新到你手里的卡（氛围不算：它自己有一条）
func _fresh(id0: int) -> Array:
	return range(id0, next_id).filter(func(c): return cards.has(c) and cards[c].own and not cards[c].has("mood"))


## 记一条，往后的事都算它引起的。只在外面有人负责收尾（_end）的地方用
func _head(msg: String, cid := -1) -> void:
	cause = say(msg, cid)


## 没有特工可用了：输
func _strand() -> void:
	if not stranded():
		return
	if result != "lose":
		say("@log.stranded")
	result = "lose"
	links.clear()


## 走了的人没取完的名字，就用替他起好的那个
func _left(peer: int) -> void:
	for c in hands_on.keys():
		if hands_on[c] == peer:
			hands_on.erase(c)
	for n in naming.filter(func(x): return x.peer == peer):
		_named(n)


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


## 你这边多出 n 张没有来历的卡（现金、物资、做出来的东西）。look：这批东西另有自己的样子（name / sub / line）
func _give(type: String, n: int, near: Vector2, icon := "", look := {}) -> void:
	if type != "cash":
		_count("+goods" if type == "goods" else "+item", n)
	var fresh: Array = []
	for k in n:
		fresh.append(_make(type, icon))
		cards[fresh[-1]].merge(look, true)
	_stow(fresh, near)


## 新出来的卡落位：飞到离 near 最近的、同一种的散摞下面；再长下去会压住下面的卡，才挨着它另起一摞
func _stow(fresh: Array, near: Vector2) -> void:
	for cid in fresh:
		var sid := _pile_for(cid, near)
		_add_to_stack(cid, sid if sid != -1 else _new_stack(_pile_spot(cid, near)))
	_fx_cards("out", fresh, near)


## 这张新卡该叠到哪一摞：离 near 最近的、还长得下的一摞同样的卡。哪一摞都长不下就是 -1，另起一摞
func _pile_for(cid: int, near: Vector2) -> int:
	var best := -1
	var least := INF
	for id in stacks:
		var s: Dictionary = stacks[id]
		if s.holder != 0 or s.cards.size() >= Defs.STACK_MAX or picks.has(id) or _hidden(s.cards[0]) or not s.cards.all(func(c): return _alike(c, cid)):
			continue
		var far := card_center(s.cards[0]).distance_to(near)
		if far < least and not _covers(id):
			best = id
			least = far
	return best


## 两张卡是不是同一种、换着用没有区别：都是你的，没有来历，种类、名字、本事都一样。方法和氛围各是各的，不算
func _alike(a: int, b: int) -> bool:
	var x: Dictionary = cards[a]
	var y: Dictionary = cards[b]
	return x.own and y.own and x.obj == -1 and y.obj == -1 and x.type == y.type and x.name == y.name and x.sub == y.sub and x.icon == y.icon \
		and x.get("worth", -1) == y.get("worth", -1) and not x.has("method") and not x.has("mood") and x.has("marked") == y.has("marked")


## 这一摞再多一张，多出来的那一截会不会压住别的卡、伸进别的栏。拿在手里路过的不算
func _covers(sid: int) -> bool:
	var r := _stack_rect(stacks[sid])
	var more := Rect2(r.position.x, r.end.y, r.size.x, Defs.STRIP + 6.0)
	if more.end.y > Defs.TABLE_SIZE.y:
		return true
	for k in zones.size():      # 栏挪到了它下面：不往栏里长。本来就摆在栏里的照叠
		if _zone_shown(k) and zone_rect(k).intersects(more) and not zone_rect(k).intersects(r):
			return true
	for id in stacks:
		var s: Dictionary = stacks[id]
		if id != sid and s.holder == 0 and not _hidden(s.cards[0]) and more.intersects(_stack_rect(s)):
			return true
	return false


## 新起的一摞放哪：挨着离 near 最近的一摞同样的卡；没有，就挨着最近的同类；也没有，就在 near 旁边。先找下面空得多的位置，好接着往下叠
func _pile_spot(cid: int, near: Vector2) -> Vector2:
	var from := _nearest_own(near, func(c): return _alike(c, cid))
	if from == Vector2.INF:
		from = _nearest_own(near, _sorts.bind(cards[cid].type))
	if from == Vector2.INF:
		from = _corner(near)
	for room in Defs.PILE_ROOM:
		for step in _rings():
			if absf(step.x) > 3.0 or absf(step.y) > 2.0:
				continue
			var p: Vector2 = from + step * Defs.DESK_STEP
			if p == _clamp_pos(p) and _desk_free(p, room):
				return p
	return _own_spot(cards[cid].type, near, 2)


## 你的桌面上离 near 最近的一摞在哪（只看最底下那张合不合 want）。near = INF 就是最近起的那一摞；没有就是 INF
func _nearest_own(near: Vector2, want: Callable) -> Vector2:
	var best := Vector2.INF
	var least := INF
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		var at := Vector2(s.x, s.y)
		if s.holder != 0 or picks.has(sid) or _hidden(s.cards[0]) or not want.call(s.cards[0]) or not _yours(at):
			continue
		var far := card_center(s.cards[0]).distance_to(near) if near != Vector2.INF else float(-sid)
		if far < least:
			best = at
			least = far
	return best


## 是你自己摆的一张 type 类的卡。黑市、收购、筹建、热点、送训的地方不算
func _sorts(c: int, type: String) -> bool:
	return cards[c].own and cards[c].type == type and not ["market", "order", "project", "buzz"].has(cards[c].does) and not Defs.TRAINS.has(cards[c].does)


## 从 near 往外找空位，从哪个角算起：那儿正摆着你的一张卡，就和它对齐；没有，就对齐桌面的格子
func _corner(near: Vector2) -> Vector2:
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		if s.holder == 0 and not _hidden(s.cards[0]) and _yours(Vector2(s.x, s.y)) and _stack_rect(s).has_point(near):
			return Vector2(s.x, s.y)
	return _grid(near)


## 桌面的格子里离 p 最近的一格
func _grid(p: Vector2) -> Vector2:
	return Defs.DESK + ((p - Defs.DESK) / Defs.DESK_STEP).round() * Defs.DESK_STEP


## 一张方法卡到你手里
func _give_method(key: String, near: Vector2) -> int:
	var cid := _new_card("item", "@method.%s.name" % key)
	cards[cid].own = true
	cards[cid].sub = Defs.METHOD_SUB
	cards[cid].method = key
	cards[cid].rank = 1
	_add_to_stack(cid, _new_stack(_own_spot("item", near)))
	_fx_cards("out", [cid], near)
	return cid


## 这一摞里对 target 用得上的方法卡（没有是 -1）：认这种卡、对的是别人的还是自己的、有一名特工去，摞里有它要的那一样（会的人或带着的东西都算）
func method_for(target: int, crew: Array) -> int:
	for m in crew:
		if not cards.has(m) or not cards[m].has("method") or not cards[m].own:
			continue
		var d: Dictionary = Defs.METHODS[cards[m].method]
		if d.own != cards[target].own or ["project", "buzz"].has(cards[target].does) or not d.on.has(cards[target].type) or (cards[target].has("foe") and d.result != "gone") \
				or (cards[target].type == "org" and cards[target].obj in [hub, world.faction]):      # 自己的事务所和主张不是拿来卖的
			continue
		if _ready(m, crew.filter(func(k): return k != target)):
			return m
	return -1


## 这一摞里带了一种对别人的这类卡用的方法（齐不齐都算）：带了就只数武力
func armed(target: int, crew: Array) -> bool:
	if cards[target].own:
		return false
	for m in crew:
		if cards[m].own and cards[m].has("method"):
			var d: Dictionary = Defs.METHODS[cards[m].method]
			if not d.own and d.on.has(cards[target].type):
				return true
	return false


## 一张方法要的齐不齐：有一名特工去，摞里有它要的那一样。麻醉药只有扣人的方法认
func _ready(m: int, crew: Array) -> bool:
	var icon: String = Defs.METHODS[cards[m].method].icon
	crew = crew.filter(func(k): return cards[k].sub != Defs.BOMB and (cards[k].sub != Defs.DOSE or Defs.METHODS[cards[m].method].result == "hold"))
	return crew.any(func(p): return cards[p].own and cards[p].type == "person" and not cards[p].has("staff") and not cards[p].has("train") and not cards[p].has("captive")) \
		and (icon == "" or crew.any(func(k): return cards[k].own and int(carries(k).get(icon, 0)) > 0))


## 和人叠在一起的方法卡，眼下办不成事：缺特工、缺武力，或者对这张卡点数不够。画面把它压暗，不让人以为在动手。没和人叠在一起的只是放着，不算
func idle_method(m: int) -> bool:
	var s: Array = stacks[cards[m].stack].cards
	if not cards[m].has("method") or not cards[m].own or not s.any(func(c): return cards[c].type == "person"):
		return false
	var b: int = s[0]
	var crew: Array = s.slice(1)
	if takeable(b):
		return method_for(b, crew) != m or reach(b, crew) < price(b)
	return method_for(b, crew) != m and not _ready(m, s)


## 没有来历的一张卡。素材的 icon 写的是哪一种（Defs.MATS）
func _make(type: String, icon := "") -> int:
	if type == "goods":
		var mat := icon if icon != "" else str(Defs.MATS.keys()[0])
		var g := _new_card("goods", "@mat." + mat)
		cards[g].merge({"own": true, "sub": Defs.MATS[mat], "mat": mat}, true)
		return g
	var cid := _new_card(type, "@card.%s" % type if icon == "" else "@item.%s" % icon)
	cards[cid].own = true
	cards[cid].icon = icon
	if icon != "":
		cards[cid].sub = Defs.MADE[icon]
	return cid


func _hidden(cid: int) -> bool:
	if memo.is_empty():
		return _hidden_now(cid)
	var m: Dictionary = memo["hidden"]
	if not m.has(cid):
		m[cid] = _hidden_now(cid)
	return m[cid]


func _hidden_now(cid: int) -> bool:
	if boxed.has(cid):
		return true
	var c: Dictionary = cards[cid]
	return not c.own and c.type != "org" and c.obj != -1 and not hunts.has(cid) and not c.has("pin") and folded.has(org_of(c.obj))      # 标记过的留在桌上


## 板上离 near 最近的空格。附近满了，板子就往左、往下长（右边是你的桌面，不动）：往外长一格当作远 BOARD_GROW_COST 格，
## 所以先填板子里的空，又不为了填一个老远的空格把卡送过去。
func _board_spot(near: Vector2) -> Vector2:
	var org: Vector2 = Defs.BOARD.position + zones[0] + Defs.BOARD_PAD
	var r := board_rect()
	var x1 := int((Defs.BOARD.size.x - Defs.BOARD_PAD.x) / Defs.BOARD_STEP.x)
	var x0 := int(floor((r.position.x + Defs.BOARD_PAD.x - org.x) / Defs.BOARD_STEP.x + 0.01))
	var y0 := int(floor((r.position.y + Defs.BOARD_PAD.y - org.y) / Defs.BOARD_STEP.y + 0.01))
	var y1 := int((r.end.y - org.y) / Defs.BOARD_STEP.y)
	var best := Vector2.INF
	var least := INF
	for y in range(y0, y1 + Defs.BOARD_GROW):
		for x in range(x0 - Defs.BOARD_GROW, x1):
			var p: Vector2 = org + Vector2(x, y) * Defs.BOARD_STEP
			var far := p.distance_to(near) + (maxi(0, x0 - x) + maxi(0, y - y1 + 1)) * Defs.BOARD_GROW_COST * Defs.BOARD_STEP.y
			if far < least and p.x >= Defs.BOARD_PAD.x and p.y >= Defs.BOARD_PAD.y and p == _clamp_pos(p) and not _blocked(p) and not _yours(p):
				best = p
				least = far
	return best if best != Vector2.INF else _free_spot(near)      # 板子被挪到角落、格子都出了桌子


## 该摆的那一侧没有空格了：整张桌子上离 near 最近的空地，不分哪一侧，总之不压着别的摞
func _free_spot(near: Vector2, n := 1) -> Vector2:
	var free := Vector2.INF
	for y in range(0, int(Defs.TABLE_SIZE.y - Defs.CARD_H) + 1, 40):
		for x in range(0, int(Defs.TABLE_SIZE.x - Defs.CARD_W) + 1, 40):
			var q := Vector2(x, y)
			if q.distance_squared_to(near) < free.distance_squared_to(near) and not _blocked(q, n):
				free = q
	return free if free != Vector2.INF else _clamp_pos(near)


## 你这边新来的一张卡放哪：挨着你自己摆的同一种卡，有几处就挑离 near 最近的（作者 2026-12-27：资源摆在哪里让玩家自己定）；
## 还没有同类，就摆在离 near 最近的空位。不说 near（INF），挨着最近摆的那一张，没有就用默认的位置
func _own_spot(type: String, near := Vector2.INF, n := 1) -> Vector2:
	var at := _nearest_own(near, _sorts.bind(type))
	if at == Vector2.INF and near != Vector2.INF:
		at = _corner(near)
	return _desk_near(at, n) if at != Vector2.INF else _desk_spot(n)


## 一开局就看得见的那几排里的一个空位。排满了，就请一摞闲着的现金让到后面去（筹建卡得摆在眼前，不能要人往下拖才找得到）
func _seen_spot() -> Vector2:
	var p := _desk_spot()
	var floor_y: float = Defs.DESK.y + (Defs.DESK_SEEN - 1) * Defs.DESK_STEP.y
	if p.y <= floor_y and p.x < Defs.DESK.x + Defs.DESK_COLS * Defs.DESK_STEP.x:
		return p
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		var at := Vector2(s.x, s.y)
		if cards[s.cards[0]].own and s.cards.all(func(c): return cards[c].type == "cash") and s.holder == 0 and s.progress == 0.0 and not picks.has(sid) \
				and at.y <= floor_y and at.y >= Defs.DESK.y and at.x >= Defs.DESK.x and at.x < Defs.DESK.x + Defs.DESK_COLS * Defs.DESK_STEP.x and not _zoned(at):
			_to(sid, _desk_spot(s.cards.size()))      # 整摞放得下的地方，不压着下面的卡
			return at
	return p


func _desk_spot(n := 1) -> Vector2:
	for y in 12:
		for x in Defs.DESK_COLS:
			var p: Vector2 = Defs.DESK + Vector2(x, y) * Defs.DESK_STEP
			if not _blocked(p, n) and _yours(p) and not _zoned(p, n) and not Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 3, Defs.CARD_H)).has_point(p + Vector2(10, 10)):
				return p
	for y in 12:      # 这边摆满了：摆到黑市那一栏的右边
		for x in 4:
			var q := Vector2(Defs.SHOP.end.x + 24.0 + x * Defs.DESK_STEP.x, Defs.JOB_POS.y + y * Defs.DESK_STEP.y)
			if not _blocked(q, n) and _yours(q) and not _zoned(q, n):
				return q
	for y in range(0, int(Defs.TABLE_SIZE.y - Defs.CARD_H), 40):      # 还是没有：整张桌子上随便哪处空地
		for x in range(0, int(Defs.TABLE_SIZE.x - Defs.CARD_W), 40):
			if _yours(Vector2(x, y)) and not _blocked(Vector2(x, y), n):
				return Vector2(x, y)
	return _free_spot(Defs.DESK, n)      # 板子挪到右边又长到左边，你这一侧一格不剩


## 这一摞会不会伸进哪一栏里：你自己的卡不自动往栏里摆
func _zoned(p: Vector2, n := 1) -> bool:
	var r := Rect2(p, Vector2(Defs.CARD_W, Defs.CARD_H + Defs.STRIP * (n - 1)))
	return range(zones.size()).any(func(k): return zone_rect(k).intersects(r))


## 左上角在 p 的一张卡算不算在你这一侧：线索板右边那条边以右都是你的。
## 板子挪到右边去了，它左边原来的桌面仍然是你的；黑市和收购两栏挪到哪儿都不算板上。
func _yours(p: Vector2) -> bool:
	var mid := p + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5
	return mid.x > _edge() or zone_rect(1).has_point(mid) or zone_rect(2).has_point(mid) or (_zone_shown(3) and zone_rect(3).has_point(mid)) \
		or (mid.x > Defs.BOARD.end.x and mid.x < board_rect().position.x)


## 线索板右边那条边：不随卡长，只跟着板子挪
func _edge() -> float:
	return Defs.BOARD.end.x + zones[0].x


## 第 k 栏现在占的地方：0 线索板，1 黑市，2 收购，3 热点
func zone_rect(k: int) -> Rect2:
	if k == 0:
		return board_rect()
	var r: Rect2 = [Defs.SHOP, Defs.ORDER_BOARD, Defs.BUZZ_ZONE][k - 1]
	return Rect2(r.position + zones[k], r.size)


## 黑市开张了、收购那一栏挂着单子、热点来了，才画出来
func _zone_shown(k: int) -> bool:
	if k == 1:
		return cards.values().any(func(c): return c.does == "market")
	if k == 3:
		return cards.values().any(func(c): return c.has("buzz"))
	return k != 2 or cards.values().any(func(c): return c.has("asks"))


## 第 k 栏想放到 at：离那儿最近的空地。不出桌子，不压别的栏、委托和三选一的位置。哪儿都放不下就留在原处；
## 原处已经有别的栏了（它没露面的时候搬来的），就开到线索板上空着的地方：板子长到铺满桌子也只有它能让
func _zone_fit(k: int, at: Vector2, on_board := false) -> Vector2:
	var size := zone_rect(k).size
	var solid: Array = [Rect2(Defs.JOB_POS, Vector2(Defs.CARD_W, Defs.CARD_H)), Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 2 + Defs.CARD_W, Defs.CARD_H))]
	for j in zones.size():
		if j != k and _zone_shown(j) and not (k == 1 and j == 2) and not (j == 0 and on_board):      # 挪黑市时收购给它让位
			solid.append(zone_rect(j))
	var far: Vector2 = (Defs.TABLE_SIZE - size).max(Vector2.ZERO)
	at = at.clamp(Vector2.ZERO, far).round()
	var xs := [at.x]
	var ys := [at.y]
	for r in solid:      # 最近的空地不是原地，就是紧挨着某一块的某一边
		xs.append_array([r.position.x - size.x - Defs.ZONE_GAP, r.end.x + Defs.ZONE_GAP])
		ys.append_array([r.position.y - size.y - Defs.ZONE_GAP, r.end.y + Defs.ZONE_GAP])
	var best := Vector2.INF
	for x in xs:
		for y in ys:
			var p := Vector2(x, y)
			if p == p.clamp(Vector2.ZERO, far) and p.distance_squared_to(at) < best.distance_squared_to(at) \
					and not solid.any(func(r): return r.intersects(Rect2(p, size))):
				best = p
	if best != Vector2.INF:
		return best
	if k != 0 and not on_board and range(1, zones.size()).any(func(j): return j != k and _zone_shown(j) and not (k == 1 and j == 2) and zone_rect(j).intersects(zone_rect(k))):
		return _zone_fit(k, at, true)
	return zone_rect(k).position


## 热点那一栏在哪儿打开：老地方。那儿摆着玩家的卡，就换到最近的一块空地，不挤开任何一张。线索板外面没有这么大的空地，就开在板上空着的地方；
## 整张桌子都没有才回老地方
func _buzz_place(on_board := false) -> Vector2:
	var at := zone_rect(3).position
	var size := Defs.BUZZ_ZONE.size
	var solid: Array = [Rect2(Defs.JOB_POS, Vector2(Defs.CARD_W, Defs.CARD_H)), Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 2 + Defs.CARD_W, Defs.CARD_H))]
	for k in range(1 if on_board else 0, 3):
		solid.append(zone_rect(k))
	for sid in stacks:
		if not _hidden(stacks[sid].cards[0]):
			solid.append(_stack_rect(stacks[sid]))
	var free := func(p: Vector2) -> bool: return not solid.any(func(r): return r.intersects(Rect2(p, size)))
	if free.call(at):
		return at
	var best := Vector2.INF
	for y in range(0, int(Defs.TABLE_SIZE.y - size.y) + 1, 40):
		for x in range(0, int(Defs.TABLE_SIZE.x - size.x) + 1, 40):
			var p := Vector2(x, y)
			if p.distance_squared_to(at) < best.distance_squared_to(at) and free.call(p):
				best = p
	if best != Vector2.INF:
		return best
	return _zone_fit(3, at) if on_board else _buzz_place(true)


## 第 k 栏上摆着的摞：挪栏的时候跟着走。线索板连收起来的卡一起
func _on_zone(k: int) -> Array:
	var r := zone_rect(k)
	return stacks.keys().filter(func(sid):
		var s: Dictionary = stacks[sid]
		var b: int = s.cards[0]
		if s.holder != 0 or picks.has(sid) or cards[b].type == "job" or (cards[b].has("buzz") and k != 3):      # 热点只跟它自己那一栏走：线索板长过来盖住它，挪板子也不带走它
			return false
		if _hidden(b):
			return k == 0 and not cards[b].own
		var mid := Vector2(s.x, s.y) + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5
		if k == 0 and range(1, zones.size()).any(func(j): return _zone_shown(j) and zone_rect(j).has_point(mid)):      # 板子盖着别的栏：那一栏的卡归那一栏，不跟板子走
			return false
		return r.has_point(mid))


## 挪一栏：栏和上面的卡一起走。落下的地方原来摆着的卡让到旁边
func move_zone(k: int, delta: Vector2) -> void:
	if result != "" or k < 0 or k >= zones.size() or not _zone_shown(k) or not delta.is_finite():
		return
	var was := zone_rect(k)
	var step := _zone_fit(k, was.position + delta) - was.position
	if step == Vector2.ZERO:
		return
	var along := _on_zone(k)
	for sid in stacks:      # 正拿在手里的，松手要回的地方也跟着走
		var s: Dictionary = stacks[sid]
		if s.holder != 0 and s.has("from") and was.has_point(s.from + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5):
			s.from += step
	zones[k] += step
	if k == 0:      # 收着的卡跟着板子挪了，记着的位置也跟着挪
		for org in folded:
			if folded[org] is Vector2:
				folded[org] += step
	for sid in along:
		var by_hand := _laid(stacks[sid].cards[0])
		_to(sid, Vector2(stacks[sid].x, stacks[sid].y) + step)
		if by_hand:      # 亲手摆的，跟着栏挪了也还算
			cards[stacks[sid].cards[0]].laid += step
	if not _zone_shown(2):      # 收购还没露面：跟着黑市，挂出来时不压着谁
		zones[2] = _zone_fit(2, Defs.ORDER_BOARD.position + zones[1]) - Defs.ORDER_BOARD.position
	elif k == 1 and zone_rect(1).grow(Defs.ZONE_GAP - 1.0).intersects(zone_rect(2)):
		var held_at := zone_rect(2).position
		var under := Rect2(zone_rect(1).position + Vector2(0, zone_rect(1).size.y + Defs.ZONE_GAP), zone_rect(2).size)      # 先试黑市正下面，和开局一样
		move_zone(2, (under.position if Rect2(Vector2.ZERO, Defs.TABLE_SIZE).encloses(under) else held_at) - held_at)
	_make_way(k, along)


## 第 k 栏刚落到这儿，或者刚露面：压着的卡让到旁边。along 是跟着它来的，不动
func _make_way(k: int, along := []) -> void:
	var taken: Array = [zone_rect(k)] + along.filter(func(sid): return not _hidden(stacks[sid].cards[0])).map(func(sid): return _stack_rect(stacks[sid]))      # 跟来的卡可能有半截伸在栏外面
	for sid in stacks.keys():
		var s: Dictionary = stacks[sid]
		if along.has(sid) or s.holder != 0 or picks.has(sid) or _hidden(s.cards[0]) or cards[s.cards[0]].has("buzz") or not taken.any(func(r): return r.intersects(_stack_rect(s))):
			continue
		var here := Vector2(s.x, s.y)
		s.x = -9999.0      # 先挪开，不挡自己
		var p := _desk_near(here, s.cards.size())
		_to(sid, p)


func _aside(near: Vector2, n := 1) -> Vector2:
	return _desk_near(near, n) if _yours(near) else _board_spot(near)


## 你的桌面上 p 处摆不摆得下一摞 n 张：不压着谁，也不在线索板、黑市、收购单、三选一那几处
func _desk_free(p: Vector2, n := 1) -> bool:
	return p.x > minf(_edge(), Defs.BOARD.end.x) and p.y >= Defs.JOB_POS.y and not _blocked(p, n) and _yours(p) and not _zoned(p, n) \
		and not Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 3, Defs.CARD_H)).has_point(p + Vector2(10, 10))


## 你的桌面上离 near 最近的空位：先左右和下面，再往上。附近都满了才摆到别处
func _desk_near(near: Vector2, n := 1) -> Vector2:
	if not _yours(near):      # 从板上过来的：对齐桌面的格子
		near = _grid(near)
	for step in _rings():
		var p: Vector2 = near + step * Defs.DESK_STEP
		if p == _clamp_pos(p) and _desk_free(p, n):
			return p
	return _desk_spot(n)


## 从一格往外一圈圈的步子，近的在前。往上的算远一点；一样近的先右、再下、再左
static var rings: Array = []
static func _rings() -> Array:
	if rings.is_empty():
		var all: Array = []
		for dy in range(-12, 13):
			for dx in range(-12, 13):
				all.append([dx * dx + dy * dy + (1.5 if dy < 0 else 0.0) + (0.1 if dx < 0 else 0.05 if dx == 0 else 0.0), all.size(), Vector2(dx, dy)])
		all.sort()
		rings = all.map(func(r): return r[2])
	return rings


## 线索板现在有多大：不小于开局那一块，再把别人的卡都框进去。板子就是别人那些卡外面的框，
## 卡摆到哪儿它就长到哪儿（往左、往上、往下；右边是你的桌面，不动），挪回来它就缩回去。
func board_rect() -> Rect2:
	var r := Rect2(Defs.BOARD.position + zones[0], Defs.BOARD.size)
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		var b: int = s.cards[0]
		if not cards[b].own and cards[b].type != "job" and s.holder == 0 and not picks.has(sid) and not _hidden(b) \
				and not cards[b].has("offer") and not (b == stranger and stage == Defs.S_MEET) and s.x >= 0.0 and s.x + Defs.CARD_W * 0.5 < _edge():      # s.x < 0：正在挪的那一摞，还没落下
			var sr := _stack_rect(s)
			r = r.merge(Rect2(sr.position - Defs.BOARD_PAD, sr.size + Defs.BOARD_PAD + Vector2(Defs.BOARD_PAD.x, 20.0)))
	r.size.x = _edge() - r.position.x
	return r


## 把一个对象摆到线索板上（已经在桌上就不动）
func _put(obj: int, near: Vector2) -> int:
	if card_of.has(obj):
		return card_of[obj]
	if gone.has(obj):
		return -1
	var home := org_of(obj)
	_unfold(home)
	var o: Dictionary = world.objs[obj]
	var cid := _new_card(o.kind, o.name, obj)
	if o.kind == "person":
		cards[cid].level = Defs.PERSON_EXTRA
	cards[cid].level += int(o.get("extra", 0))
	if o.get("pin", false):
		cards[cid].pin = true
	if o.kind == "person":
		cards[cid].staff = true      # 说服过来的人都先是人手：在组织里干活，不是特工
		if o.get("able", false):
			cards[cid].able = true      # 有当特工的底子：摸透了才看得出来，再说服一次才能送去受训
		if o.get("foe", false):
			cards[cid].foe = true      # 敌对：认得你，拉拢不了
			_entitle(cid)
	# 板上的卡都归在它那家组织下面：那家的卡已经在板上，就摆到它旁边；还不在，就一起摆上来。
	# 这样每张卡都收得进一家组织里（点一下组织收起、再点摆出），不会有孤零零的账户。
	if home != -1 and home != obj and card_of.has(home) and not cards[card_of[home]].own:
		near = card_center(card_of[home])
	_add_to_stack(cid, _new_stack(_board_spot(near - Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5)))      # near 是那张卡的中心
	if home != -1 and home != obj and not card_of.has(home) and not gone.has(home):
		_put(home, card_center(cid))
	_fx_cards("out", [cid], near)
	return cid


# ---------------------------------------------------------------- 读桌子

func mine(cid: int) -> bool:
	return cards.has(cid) and cards[cid].own


## 你的特工（受训中的也算）。普通人手不在里面：他们不领你的薪水，不替你出手，只在组织里干活
## 这个人的替身是哪张卡；没有就是 -1
func double_of(who: int) -> int:
	for c in cards:
		if cards[c].own and int(cards[c].get("double", -1)) == who:
			return c
	return -1


func my_people() -> Array:
	if memo.is_empty():
		return _my_people_now()
	if not memo.has("people"):
		memo["people"] = _my_people_now()
	return memo["people"]


func _my_people_now() -> Array:
	return cards.keys().filter(func(id): return cards[id].own and cards[id].type == "person" and not cards[id].has("staff") and not cards[id].has("captive"))


## 一名能带教的特工都不剩：只剩待受训的人也算，没人教得了他们，再也派不出人
func stranded() -> bool:
	return my_people().all(func(id): return cards[id].has("train"))


## 你这边的每一个人：特工、人手、扣着的都算
func _folk() -> Array:
	if memo.is_empty():
		return _folk_now()
	if not memo.has("folk"):
		memo["folk"] = _folk_now()
	return memo["folk"]


func _folk_now() -> Array:
	return cards.keys().filter(func(p): return cards[p].own and cards[p].type == "person")


func my_staff() -> Array:
	return cards.keys().filter(func(id): return cards[id].own and cards[id].type == "person" and cards[id].has("staff"))


## 桌上散着的现金（压在别人卡上的不算）
func purse() -> Array:
	return cards.keys().filter(func(id): return cards[id].type == "cash" and cards[id].own and not cards[id].has("marked") and mine(base(id)) and not locked(id))


## 收纳的卡里一共存着几张 k（Defs.WALLETS 的 keeps）
func banked(k: String) -> int:
	return cards.values().reduce(func(n, c): return n + (int(c.get("holds", 0)) if c.own and Defs.WALLETS.has(c.sub) and Defs.WALLETS[c.sub].keeps == k else 0), 0)


## 花得出去的现金一共几张：桌上散着的，加上安全账户里的
func funds() -> int:
	return purse().size() + banked("cash")


## 这张卡是不是收纳的卡（安全账户、加密钱包）
func wallet(cid: int) -> bool:
	return cards[cid].own and Defs.WALLETS.has(cards[cid].sub)


## 桌上有没有黑客
func hacked() -> bool:
	if memo.is_empty():
		return _hacked_now()
	if not memo.has("hacked"):
		memo["hacked"] = _hacked_now()
	return memo["hacked"]


func _hacked_now() -> bool:
	return hunts.keys().any(func(h): return cards[h].sub == Defs.HACKER)


## 被黑客锁住的卡：他在的时候，你散在桌上的、他会拿的那几样。拿不动、用不掉、不算数
func locked(cid: int) -> bool:
	if not cards[cid].own or not hacked():
		return false
	var has := _raw(cid)
	return Defs.HACK.takes.any(func(k): return has.has(k))


func base(cid: int) -> int:
	return stacks[cards[cid].stack].cards[0]


func points(cid: int) -> int:
	var n := 0
	for k in cards[cid].icons:
		n += cards[cid].icons[k]
	return n


## 这个对象归哪家组织：抓走它的那家，或者它本来的那家。没有就是 -1
func org_of(obj: int) -> int:
	if memo.is_empty():
		return _org_of_now(obj)
	var m: Dictionary = memo["org"]
	if not m.has(obj):
		m[obj] = _org_of_now(obj)
	return m[obj]


func _org_of_now(obj: int) -> int:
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
	if memo.is_empty():
		return _seats_now(org)
	var m: Dictionary = memo["seats"]
	if not m.has(org):
		m[org] = _seats_now(org)
	return m[org]


func _seats_now(org: int) -> Array:
	return Gen.slot_edges(world, org, "pos").map(func(eid): return Gen.other(world.edges[eid], org))


func owned(org: int) -> bool:
	return seats(org).all(func(o): return got.has(o))


## 一个问号现在怎么样："q" 能查，"lock" 这头查不到，"" 没有要查的了
func slot_state(obj: int, slot: String) -> String:
	if memo.is_empty():
		return _slot_state_now(obj, slot)
	var m: Dictionary = memo["slot"].get_or_add(obj, {})
	if not m.has(slot):
		m[slot] = _slot_state_now(obj, slot)
	return m[slot]


func _slot_state_now(obj: int, slot: String) -> String:
	var left := _unseen(obj, slot)
	if left.is_empty():
		return ""
	return "q" if left.any(func(eid): return Gen.can_see(world.edges[eid], obj)) else "lock"


## 这张卡还能查几次：一个「?」一次；组织的位置一次翻一个，还剩几个位置就是几次。画出来的「?」就是这个数
func probes_left(cid: int) -> int:
	var n := 0
	for s in open_slots(cid):
		n += _unseen(cards[cid].obj, s).size() if s == "pos" else 1
	return n


func open_slots(cid: int) -> Array:
	if memo.is_empty():
		return _open_slots_now(cid)
	var m: Dictionary = memo["open"]
	if not m.has(cid):
		m[cid] = _open_slots_now(cid)
	return m[cid]


func _open_slots_now(cid: int) -> Array:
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
	var less: int = Defs.RANSOM_LESS if org != -1 and not hunts.has(cid) and card_of.has(org) and boosted(card_of[org], "ransom") else 0
	return maxi(1, (int(world.objs[org].level) if org != -1 else 1) + int(c.level) + wall(cid) - less)


## 大组织守得更严：多出来的那几个实心点。只拦控制，不拦查（瞒着的「?」不看它）
func wall(cid: int) -> int:
	var c: Dictionary = cards[cid]
	if c.own or c.obj == -1 or hunts.has(cid) or c.has("foe") or not ["person", "place", "item"].has(c.type):
		return 0
	var org := org_of(c.obj)
	return int(Defs.WALL.get(int(world.objs[org].level), 0)) if org != -1 else 0


## 拿下它的价：实心（组织的级别）+ 空心（卡底还没翻开的问号）
func price(cid: int) -> int:
	if cards[cid].has("free"):      # 货架上白送的那一件
		return 0
	return solid(cid) + open_slots(cid).size()


func takeable(cid: int) -> bool:
	return cards.has(cid) and not cards[cid].own and ["person", "place", "item"].has(cards[cid].type) and not cards[cid].has("pick") and not cards[cid].has("hostage") and not cards[cid].has("dead") \
		and not (hunts.has(cid) and cards[cid].sub == Defs.SNIPER)      # 狙击手：什么点数都不认，没有价（作者 2026-12-31）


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
	return {} if locked(cid) else _raw(cid)


## 不管锁没锁，这张卡本来带什么
func _raw(cid: int) -> Dictionary:
	var c: Dictionary = cards[cid]
	var out := {} if c.type == "item" and stays(cid) else {"coin": 1} if Defs.SWING.has(c.sub) else {c.type: 1}      # 行情不定的东西不顶「一件东西」：只有场外交易点收      # 方法和名声用不掉，不是货：不顶「一件东西」，哪儿都卖不掉
	if c.has("marked"):      # 被追踪的现金：买不通人，只在收它的地方当钱用
		return {"marked": 1, "money": 1}
	if c.sub == Defs.FAKE:      # 假钞：哪儿都不当东西、不当钱
		return {"fake": 1}
	if c.sub == Defs.LINE:      # 专线：哪一种属性都顶得上的点
		out.wild = Defs.LINE_PTS
	if c.type == "cash":
		out.money = 1
	elif c.type == "goods":
		out[c.mat] = 1
	if Defs.CHEM_OF.has(c.sub):
		out.chem = Defs.CHEM_OF[c.sub]
	if c.type == "person":
		out.merge(skills(cid))
	elif c.icon != "":
		out[c.icon] = worth(cid)
		if basic(cid):
			out["a." + str(c.icon)] = 1
	elif c.type == "org" and c.own:      # 你的组织：它自己那一行的点数（Gen.might：3 到 20），再加收在里面的人。东西不算，那是库存
		var o: Dictionary = world.objs[c.obj]
		if c.sub == "office" and built():      # 指挥所：喂进去几点就带几点
			for k in o.hq:
				out[k] = int(o.hq[k])
		else:
			var kind: Dictionary = Defs.OFFICE if c.sub == "office" else Defs.ORG_TYPES[c.sub]
			out[kind.icon] = int(kind.get("base", Gen.might(o)))
		for k in inside(cid):
			if cards[k].type == "person":
				for name in cards[k].icons:
					out[name] = int(out.get(name, 0)) + int(cards[k].icons[name])
	return out


## 只留四种属性
func _attrs(has: Dictionary) -> Dictionary:
	var out := {}
	for k in has:
		if Defs.ICONS.has(k):
			out[k] = has[k]
	return out


## 这个人眼下的属性：自己的，加上神经增强剂给的
func skills(cid: int) -> Dictionary:
	var out: Dictionary = cards[cid].icons.duplicate()
	if boosted(cid, "booster"):
		out.force = int(out.get("force", 0)) + 1
	if lodged(cid):
		out.force = int(out.get("force", 0)) + int(Defs.LODGE.force)
	return out


## 能拿去加工、装配的东西：没加工过、没有别的用处、点数在 BASIC_PTS 里
func basic(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	return c.type == "item" and c.icon != "" and not stays(cid) and not c.has("mood") and not c.has("done") \
		and not Defs.gadget(c.sub) and not Defs.QUIET.has(c.sub) and worth(cid) >= Defs.BASIC_PTS[0] and worth(cid) <= Defs.BASIC_PTS[1]


func built() -> bool:
	return hub != -1 and world.objs[hub].has("hq")


## 指挥所几级。还是事务所就是 0
func hq_tier() -> int:
	return int(world.objs[hub].get("tier", 1)) if built() else 0


## 还在引导里：指挥所建成、清查开始以前。板上只有第一家，酬劳是定好的，不收掩护费（作者 2026-12-30）
func guided() -> bool:
	return stage < Defs.S_SWEEP


## 眼下不露面、也不被问到的对象：引导里是第一家以外的全部；之后是级别高过 指挥所级别 + JOB_LEVELS 的组织和它名下的
func _off() -> Dictionary:
	if guided():
		return world.get("rest", {})
	var out := {}
	for o in world.orgs:
		if int(world.objs[o].level) > hq_tier() + Defs.JOB_LEVELS and not card_of.has(o):
			out[o] = true
			for m in seats(o):
				out[m] = true
	return out


## 这个「?」里还没翻开的线。引导里通到第一家外面的不算：那个问号先不在
func _unseen(obj: int, slot: String) -> Array:
	var rest: Dictionary = world.get("rest", {}) if guided() else {}
	return Gen.slot_edges(world, obj, slot).filter(func(eid): return not seen.has(eid) and not rest.has(world.edges[eid].a) and not rest.has(world.edges[eid].b))


## 名下最多容得下几家组织（事务所自己不算）
func org_cap(tier := -1) -> int:
	tier = hq_tier() if tier == -1 else tier
	return Defs.ORG_CAP if tier == 0 else Defs.ORG_CAP_HQ + Defs.ORG_CAP_MORE * (tier - 1)


## 归在你名下的组织
func my_orgs() -> Array:
	return world.orgs.filter(func(o): return got.has(o))


## 整家都拿下了，名下却没有名额：等扩建。级别高的排前面
func waiting_orgs() -> Array:
	if memo.is_empty():
		return _waiting_orgs_now()
	if not memo.has("waiting"):
		memo["waiting"] = _waiting_orgs_now()
	return memo["waiting"]


func _waiting_orgs_now() -> Array:
	var out: Array = world.orgs.filter(func(o): return not got.has(o) and owned(o))
	out.sort_custom(func(a, b): return int(world.objs[a].level) > int(world.objs[b].level) if world.objs[a].level != world.objs[b].level else a < b)
	return out


## 有几个名额就归入几家
func _absorb(at: Vector2) -> void:
	for org in waiting_orgs():
		if my_orgs().size() >= org_cap():
			break
		_claim(org, at)
	_won()


## 这家归你了
func _claim(org: int, at: Vector2) -> void:
	if not card_of.has(org):      # 那家的卡还没上过桌：这时候摆出来
		_put(org, at)
	cards[card_of[org]].own = true
	got[org] = true
	folded.erase(org)
	_home(stacks[cards[card_of[org]].stack].cards.slice(1))      # 正卖给他们的假钞退回来
	_to(cards[card_of[org]].stack, _own_spot("org", at))
	_act("org", card_of[org], card_center(card_of[org]))
	say(Loc.msg("log.org", [world.objs[org].name]), card_of[org])


## 特工一共最多练到几点：看事务所建到了哪一步
func level_cap() -> int:
	return Defs.LEVEL_CAP[1 if built() else 0]


## 一件东西顶几点、一个账户里有几张现金：越难到手的越值（作者 2026-12-27：“拿到的报酬应该跟难度相对应”）。
## 有来历的 = 它那家的级别 + LOOT_EXTRA；没来历的（酬劳、工坊做的）= THING_PTS。
func worth(cid: int) -> int:
	var obj: int = cards[cid].obj
	if cards[cid].has("worth"):
		return int(cards[cid].worth)
	var less: int = Defs.SPECIAL_LESS if Defs.special(str(cards[cid].sub)) else 0
	if obj == -1:
		return maxi(1, Defs.THING_PTS - less)
	var org := org_of(obj) if not held.has(obj) else -1
	return maxi(1, (int(world.objs[org].level) if org != -1 else 1) + Defs.LOOT_EXTRA - less)


## 收在这家组织里的卡
func inside(org_cid: int) -> Array:
	return boxed.keys().filter(func(c): return boxed[c] == cards[org_cid].obj)


## 这张卡在这一摞里能不能出力：人和东西都能；组织要有权限，也就是带着它的那个人也在这一摞里
func wields(cid: int, crew: Array) -> bool:
	if cards[cid].type == "org" and cards[cid].obj != hub and not built():      # 事务所只带得动它自己；调动名下别的组织，要等指挥所建成
		return false
	return cards[cid].type != "org" or crew.any(func(c): return cards[c].own and cards[c].type == "person" and not cards[c].has("staff"))      # 你的组织，你的特工都带得动


## 用完会回来的卡：人，和装着人的组织（第 4 句）
func stays(cid: int) -> bool:
	return cards[cid].type == "person" or cards[cid].type == "org" or cards[cid].has("method") or cards[cid].has("fame") or Defs.WALLETS.has(cards[cid].sub)      # 名声不消耗；氛围是东西，用了就没。收纳的卡用不掉、卖不掉


## 一张卡要什么。别人的卡：{"any": 认的那几样, "n": 价}，认的里面随便凑够 n。
## 自己的地点：{"all": {名字 -> 几个}}，每一样都要够。别的卡什么都不要。
func wants(cid: int) -> Dictionary:
	var c: Dictionary = cards[cid]
	if takeable(cid):
		return {"any": ["cash"] if c.has("offer") else accepts(cid, stacks[c.stack].cards.slice(1)), "n": price(cid)}
	if c.own and Defs.WORKS.has(c.does):      # 你的地点，和你的事务所：要什么、出什么。有几种做法的，看眼下齐了的那一种，还没有就看头一种
		var row := recipe(c.stack)
		return {"all": (row if not row.is_empty() else rows_of(cid)[0]).needs}
	return {}


## 这张卡干活有哪几种做法。收购单要什么写在单子上
func rows_of(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	if c.has("asks") and c.asks == Defs.FAKE:
		return [{"time": Defs.WORKS.order.time, "needs": {"fake": Defs.FAKE_ORDER[0]}, "out": "cash"}]
	return Defs.recipes(c.does).filter(func(row): return stage >= int(row.get("from", stage)))      # 有的做法到了某一段才有


## 一种做法的记号：在哪种地方、要哪几样各几份。份数也算：一份零件和两份零件是两种做法
func _tag(does: String, row: Dictionary) -> String:
	return "%s|%s" % [does, "+".join(row.needs.keys().map(func(k): return "%s%d" % [k, int(row.needs[k])]))]


## 这一摞眼下做的是哪一种：从上往下，头一种东西齐了的。没有就是 {}
## 读条读到一半的先做完，后添的排在后面；只有新的那一种要用到手上正用着的素材（补一样，做更好的），才改做它
## 一趟做完只剩一份素材，就留着，不接着做成便宜的；再放一份上去，或者拿走重放，才算新的一趟（s.rest）
func recipe(sid: int) -> Dictionary:
	var s: Array = stacks[sid].cards
	if not cards[s[0]].own:
		return {}
	var crew: Array = s.slice(1)
	var can: Array = rows_of(s[0]).filter(func(row): return row.needs.keys().all(func(k): return carried(crew, k) >= int(row.needs[k])) \
		and not (row.has("small") and crew.has(stacks[sid].get("rest", -1))))
	if can.is_empty():
		return {}
	if can.size() > 1 and stacks[sid].progress > 0.0:
		for row in can:
			if _tag(cards[s[0]].does, row) == stacks[sid].get("doing", "") and not row.needs.keys().any(func(k): return k != "person" and can[0].needs.has(k)):
				return row
	return can[0]


## 这几张卡一共带了多少 what
func carried(crew: Array, what: String) -> int:
	var n := 0
	for cid in crew:
		n += int(carries(cid).get(what, 0))
	return n


## 这张卡守得住几点：它的武力。麻醉药、炸药不管守
func might(cid: int) -> int:
	return 0 if cards[cid].sub in [Defs.DOSE, Defs.BOMB] else int(carries(cid).get("force", 0))


## 规则第 3 句：这几张卡用在 target 上，各出几点。返回 [[卡, 干净的点, 红边的点, 出力的图标]]
## 带的东西里，目标认的才算点；一摞里有个和目标有线相连的人，四种图标就都认。
## **只认同一种属性**（作者 2026-12-27：“需求是 6 点，应该用同一个属性凑 6 点，而不是 4 点武力、2 点谋略”）：
## 干净的那一列只算这一摞里凑得最多的那一种；红边（武力）另算一列，两列不相加。现金是资源，哪一列都能补。
## 带了对人用的方法（armed）就只数武力：别的本事、现金、名声都不算（作者 2026-12-30）。
## 麻醉药是扣人用的：这一摞不是去扣人，它就不算
## 炸药只对地点算，账户破解器只对账户算
func idle_dose(cid: int, target: int, crew: Array) -> bool:
	if cards[cid].sub == Defs.BOMB:
		return cards[target].type != "place"
	if cards[cid].sub == Defs.BREAKER:
		return not Defs.ACCOUNTS.has(cards[target].sub) and not Defs.VAULTS.has(cards[target].sub)
	if cards[cid].sub != Defs.DOSE:
		return false
	var mc: int = method_for(target, crew) if cards[target].type == "person" else -1
	return mc == -1 or Defs.METHODS[cards[mc].method].result != "hold"


## 带着炸药去动一处地点：只算武力和现金，够了就炸掉
func blasting(target: int, crew: Array) -> bool:
	return cards[target].type == "place" and not cards[target].has("offer") and crew.any(func(c): return cards[c].own and cards[c].sub == Defs.BOMB)


## 放在这张卡上的这样东西还管不管用
func boosted(cid: int, key: String) -> bool:
	return cards[cid].get("boosts", {}).has(key)


## 这样东西（Defs.BOOSTS）放到这一摞上，管的是哪张卡；放不上是 -1。同一样不叠
func boost_at(target: int, key: String) -> int:
	var s: Array = stacks[target].cards
	var b: int = s[0]
	var c: Dictionary = cards[b]
	var site: bool = c.own and c.type == "place" and not ["market", "order", "project", "buzz"].has(c.does)
	var hit := -1
	match str(Defs.BOOSTS[key]):
		"agent":
			for p in s:
				if my_people().has(p) and not cards[p].has("train") and not boosted(p, key):
					return p
		"own":
			if site or my_people().has(b):
				hit = b
		"hunted":      # 正被追查的、你的人、地点、组织；已经在圈里的不再放
			if c.own and c.type in ["person", "place", "org"] and hunts.values().any(func(h): return h.tied == b and not h.hold) and not jammed(b):
				hit = b
		"place":
			if site:
				hit = b
		"market":
			if c.does == "market":
				hit = b
		"office":
			if c.own and c.type == "org" and c.obj == hub:
				hit = b
		"org":
			if c.type == "org" and not c.own and c.obj != hub and c.obj != world.faction:
				hit = b
	return hit if hit == -1 or not boosted(hit, key) else -1


## 你拉的这根线是哪一种，画面照着画（作者 2027-01-01：“各种不同的线的表现都做出区别”）：
## "hunt" 在查明一个身份不明的来人，"fast" 查得快（查的是他认识的卡，或者带着针孔相机），"" 平常的
func _line_of(lid: int) -> String:
	var l: Dictionary = links[lid]
	if str(l.get("slot", "")) == "hunt":
		return "hunt"
	return "fast" if tied(l.a, l.b) or boosted(l.a, "camera") else ""


## 来人伸过来的这根线是哪一种："jam" 他查的卡在干扰圈里，"snipe" 狙击手，"hack" 黑客在吸你的东西，"bomb" 爆破手，"" 别的。
## 身份不明的来人只有 "jam" 和 ""：不然看线就知道他是谁
func _aim_of(h: int) -> String:
	if jammed(hunts[h].tied):
		return "jam"
	if unknown(h):
		return ""
	return str({Defs.SNIPER: "snipe", Defs.HACKER: "hack", Defs.BOMBER: "bomb"}.get(cards[h].sub, ""))


## 这张卡在不在干扰圈里：看卡的中心。收在组织里的看那家组织的卡
func jammed(cid: int) -> bool:
	var at: int = card_of.get(boxed[cid], cid) if boxed.has(cid) else cid
	if not cards.has(at) or not stacks.has(cards[at].stack):
		return false
	var p := card_center(at)
	return jams.any(func(j): return p.distance_to(Vector2(j.x, j.y)) <= Defs.JAM_RADIUS)


## 来动手的人几点：催泪瓦斯会削掉几点
func foe_pts(h: int) -> int:
	return maxi(0, points(h) - (Defs.GAS_LESS if cards.has(hunts[h].tied) and boosted(hunts[h].tied, "gas") else 0))


## 不法组织收假钞：还没归你的才收
func fences(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	return c.type == "org" and not c.own and Defs.OUTLAW.has(c.sub)


## 不法行业的人
func outlaw(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	if c.type != "person" or c.own or c.obj == -1 or stage < Defs.OUTLAW_STAGE:      # OUTLAW_STAGE 以后才算数
		return false
	var org := int(hunts[cid].org) if hunts.has(cid) else org_of(c.obj)
	return org != -1 and Defs.OUTLAW.has(world.objs[org].sub)


## 这张卡认哪几样。算点、卡头上画的、说明里写的都从这里出。敌对的人只剩武力，还要带一种除掉人的方法（method_for）
func accepts(target: int, _crew: Array) -> Array:
	if cards[target].has("foe"):
		return ["force"]
	if cards[target].sub == Defs.HACKER:      # 黑客：钱和话都没用
		return ["tech", "force"]
	if hunts.has(target) and cards[target].sub == Defs.SNIPER:
		return []
	return Defs.accepts(cards[target].type, cards[target].sub)


## 名声对得上的时候好说话：带着它，多算 FAME_LESS 点。不法行业的人认冷酷；货架上标了名声的货认那一种。没有名声照样办得成
func eases(target: int, cid: int) -> bool:
	var f: String = str(cards[cid].get("fame", ""))
	return f != "" and cards[cid].own and (f == str(cards[target].get("fame", "-")) or (f == Defs.OUTLAW_FAME and outlaw(target)))


## 凑点数时这张卡算哪一类帮手："" = 不限（特工、现金、方法、不出点数的东西）。每一类，一名特工带得动 AID_EACH 张
func aid(cid: int) -> String:
	var c: Dictionary = cards[cid]
	if not c.own or c.type == "person" or c.type == "cash" or c.has("method"):
		return ""
	if c.sub == Defs.LINE:
		return "line"
	if c.has("fame") or c.has("mood"):
		return "mood"
	if c.type == "org":
		return "org"
	return "item" if c.type == "item" and Defs.ICONS.has(c.icon) else ""


func _aid_pts(cid: int) -> int:
	var has := carries(cid)
	var n := 0
	for k in has:
		if Defs.ICONS.has(k):
			n += int(has[k])
	return n


## 这一摞里超出名额、不算数的帮手。同一类里点数高的先算
func spare(crew: Array) -> Array:
	var room: int = Defs.AID_EACH * maxi(1, crew.filter(func(c): return cards[c].own and cards[c].type == "person" and not cards[c].has("staff")).size())
	var by := {}
	for cid in crew:
		var k := aid(cid)
		if k != "":
			by[k] = by.get(k, []) + [cid]
	var out: Array = []
	for k in by:
		var row: Array = by[k]
		row.sort_custom(func(a, b): return _aid_pts(a) > _aid_pts(b) if _aid_pts(a) != _aid_pts(b) else a < b)
		out.append_array(row.slice(room))
	return out


func tally(target: int, crew: Array) -> Array:
	var foe: bool = cards[target].has("foe")      # 敌对的人：只剩动武，有线相连也说不动
	var shop: bool = cards[target].has("offer")      # 黑市的货：只认现金
	var ok: Array = ["cash"] if shop else accepts(target, crew)
	var inside := not foe and not shop and crew.any(func(c): return cards[c].own and cards[c].type == "person" and tied(c, target))
	var no_red: bool = Defs.ACCOUNTS.has(cards[target].sub) or (cards[target].type == "person" and method_for(target, crew) == -1)      # 对人动武要带一种方法：绑架、暗杀……
	var only_red := armed(target, crew)
	var blow := blasting(target, crew)
	var has_of := {}
	var sums := {}
	var over := spare(crew)
	var plain: bool = (inside or ok.any(func(k): return Defs.ICONS.has(k) and not Defs.ICONS[k].get("red", false))) and not only_red and not blow
	var red: bool = (inside or ok.any(func(k): return Defs.ICONS.has(k) and Defs.ICONS[k].get("red", false))) and not no_red and not blow
	for cid in crew:
		has_of[cid] = carries(cid) if cards[cid].own and wields(cid, crew) and not idle_dose(cid, target, crew) and not over.has(cid) else {}
		for k in has_of[cid]:
			if Defs.ICONS.has(k) and not Defs.ICONS[k].get("red", false) and (ok.has(k) or inside) and not only_red and not blow:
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
			elif k == "cash" and ok.has(k) and not only_red:
				row[1] += has[k]
			elif Defs.ICONS.has(k) and Defs.ICONS[k].get("red", false) and (ok.has(k) or inside) and not no_red:
				row[2] += has[k]
				if row[3] == "":
					row[3] = k
		if has.has("wild"):      # 专线：走哪一条路都顶得上
			row[1] += int(has.wild) if plain else 0
			row[2] += int(has.wild) if red else 0
		if shop and has.has("marked"):      # 黑市的货：被追踪的现金也收
			row[1] += 1
		if eases(target, cid) and not over.has(cid) and not foe and not only_red and not blow:
			row[1] += Defs.FAME_LESS
		out.append(row)
	return out


## 这一摞用在 target 上一共几点：[走干净的那一种（加现金）, 走红边（加现金）]。两条路不相加。
func power(target: int, crew: Array) -> Array:
	var clean := 0
	var hot := 0
	if cards[target].has("must") and not crew.any(func(c): return cards[c].own and str(cards[c].get("fame", "")) == str(cards[target].must)):      # 货架上要名声才卖的货：没带着，多少现金都不算
		return [0, 0]
	for r in tally(target, crew):
		clean += r[1]
		hot += r[2] + (r[1] if cards[r[0]].type == "cash" else 0)
	if cards[target].sub == Defs.HACKER and veiled(target):      # 黑客：没查明他是谁，动不了武
		hot = 0
	return [clean, hot]


## 来人还没查明：不知道他是哪一路、认什么、查完要做什么（作者 2027-01-01）。从特工拉一根线到他身上，查完这一回就明了
func unknown(h: int) -> bool:
	return hunts.has(h) and not hunts[h].get("known", true)


## 这张卡还有没翻开的「?」
func veiled(cid: int) -> bool:
	return cards[cid].obj != -1 and open_slots(cid).any(func(sl): return slot_state(cards[cid].obj, sl) == "q")


## 这一摞要是叠到它上面，价那一排能亮到第几格。不是新规则：就是第 1、3 句先算一遍，画面拿起牌时用它把付得起的点亮。
func reach(target: int, crew: Array) -> int:
	var p := power(target, crew)
	return mini(price(target), maxi(p[0], p[1]))


func busy(cid: int) -> bool:
	return links.values().any(func(l): return l.a == cid)


## 带锁的「?」（他们在瞒）谁查得开：他一个人的点数盖得过实心点。算法和拿下它是同一个，第 3 句。红边不算：查东西不靠动武。
func can_open(who: int, target: int) -> bool:
	return tied(who, target) or tally(target, [who])[0][1] >= solid(target) - wall(target)      # 他认识的卡，瞒不住他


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
			if arg is int:
				_end_link(arg)
		"zone":
			if arg is Array and arg.size() == 2 and arg[0] is int and arg[1] is Vector2:
				move_zone(arg[0], arg[1])
		"name":
			if arg is Array and arg.size() == 2 and arg[1] is String:
				rename(int(arg[0]), arg[1])
		"open":
			if cards.has(int(arg)) and wallet(int(arg)):
				_pop(int(arg))
			else:
				fold(int(arg))
		"mark":
			mark(int(arg))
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
	release(peer)
	if result != "" or not cards.has(cid) or _hidden(cid):
		return
	var sid: int = cards[cid].stack
	if picks.has(sid):
		_choose(sid)
		cid = stacks[sid].cards[0]
	if locked(cid):      # 被黑客锁住的：拿不动
		_fx("knock", card_center(cid), card_center(cid), "")
		return
	var stuck: Array = stacks[sid].cards.slice(stacks[sid].cards.find(cid) + 1).filter(func(c): return locked(c))
	if not stuck.is_empty():      # 压在上面的锁着的卡不跟着走：留在旁边
		var rest := _new_stack(_aside(Vector2(stacks[sid].x, stacks[sid].y), stuck.size()))
		for c in stuck:
			stacks[sid].cards.erase(c)
			_add_to_stack(c, rest)
	if cards[cid].own and cards[base(cid)].own:      # 记住从哪儿拿起来的：人会回到这里
		var s: Dictionary = stacks[sid]
		for c in s.cards.slice(s.cards.find(cid)):
			cards[c].home = Vector2(s.x, s.y)
	super.take(peer, cid)
	if held_by(peer) != -1:
		for c in stacks[held_by(peer)].cards:
			hands_on[c] = peer


## 你的特工、你的组织，名字随你起
func can_name(cid: int) -> bool:
	return cards.has(cid) and cards[cid].own and (my_people().has(cid) or (cards[cid].type == "org" and cards[cid].obj != world.faction))


func rename(cid: int, text: String) -> void:
	var name_ := text.strip_edges().replace("@", "").left(Defs.NAME_MAX)
	if can_name(cid) and name_ != "":
		cards[cid].name = name_
		if cards[cid].obj != -1:
			world.objs[cards[cid].obj].name = name_
		_count("named")
		_fx("link", card_center(cid), card_center(cid), "")
	for n in naming.filter(func(x): return x.cid == cid):      # 正等着他的新名字：空着就用替他起好的那个
		_named(n)


## 一个新名字定下来了
func _named(n: Dictionary) -> void:
	naming.erase(n)
	if cards.has(n.cid):
		_renamed(n.cid, n.was)


## 你的一名特工换了身份：日志一句，卡上演一遍（旧名字划掉，翻面，亮出新名字）
func _renamed(cid: int, was: String) -> void:
	say(Loc.msg("log.cleaned", [was, called(cid)]), cid)
	_fx("name", card_center(cid), card_center(cid), "%d|%s" % [cid, was])


## 标记（中键）：标记过的卡，它那家组织收起的时候留在桌上。再点一下取消。组织、委托、现金、素材、货架上的、来找你的人不标
func mark(cid: int) -> void:
	if not cards.has(cid) or ["org", "job", "cash", "goods"].has(cards[cid].type) or hunts.has(cid) or cards[cid].has("offer") or cards[cid].has("pick") or _hidden(cid):
		return
	if cards[cid].has("pin"):
		cards[cid].erase("pin")
	else:
		cards[cid].pin = true
	_count("marked")
	_fx("link", card_center(cid), card_center(cid), "")


## 亲手拖到哪儿放下的，记着（laid）：它那家组织收起再摆开，它回原处。没挪地方的不算；叠上去了、被规则送回别处的也不算
func drop(peer: int) -> void:
	var sid := held_by(peer)
	if sid == -1:
		return
	var at := Vector2(stacks[sid].x, stacks[sid].y)
	var from: Vector2 = stacks[sid].get("from", at)
	super.drop(peer)
	_lay(sid, from, at)


func group_drop(peer: int, sids: Array, delta: Vector2) -> void:
	var from := {}
	for sid in sids:
		if stacks.has(sid) and stacks[sid].holder == 0:
			from[sid] = Vector2(stacks[sid].x, stacks[sid].y)
	var lead := held_by(peer)
	var at := Vector2(stacks[lead].x, stacks[lead].y) if lead != -1 else Vector2.ZERO
	super.group_drop(peer, sids, delta)
	for sid in from:
		_lay(sid, from[sid], from[sid] + delta)
	if lead != -1:
		_lay(lead, stacks[lead].get("from", at) if stacks.has(lead) else at, at)


func _lay(sid: int, from: Vector2, at: Vector2) -> void:
	if not stacks.has(sid) or stacks[sid].holder != 0 or _hidden(stacks[sid].cards[0]):
		return
	var now := Vector2(stacks[sid].x, stacks[sid].y)
	if not now.is_equal_approx(from) and now.distance_to(at) <= Defs.BOARD_STEP.length():      # 压着别的卡、让开一格的，还算摆在这儿
		cards[stacks[sid].cards[0]].laid = now


## 这张卡现在的位置是不是玩家亲手摆的。后来被规则挪走了，位置对不上，就不算了
func _laid(cid: int) -> bool:
	var s: Dictionary = stacks[cards[cid].stack]
	return cards[cid].has("laid") and cards[cid].laid.is_equal_approx(Vector2(s.x, s.y))


## 组织：点一下收起，再点一下摆出来
func fold(org_cid: int) -> void:
	if not cards.has(org_cid) or cards[org_cid].type != "org":
		return
	var org: int = cards[org_cid].obj
	var at := card_center(org_cid)
	if cards[org_cid].own:      # 你的组织：点一下把名下闲着的卡收进去（钉住的地点留下），再点一下摆出来。人手都收在事务所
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
		_fx_cards("out", _unfold(org), at)
	else:
		var all := _members(org).filter(func(c): return not cards[c].has("pin"))      # 标记过的不跟着收起
		if all.is_empty() or all.any(func(c): return stacks[cards[c].stack].cards.size() > 1 or stacks[cards[c].stack].holder != 0 \
				or links.values().any(func(l): return l.b == c)):
			return      # 有人正忙着的，收不起来
		_fx_cards("in", all, at)
		folded[org] = card_pos(org_cid)


## 别人的组织摆开：它的卡都围着它摆（作者 2027-01-01：“展开的卡会就近选空位而不是乱飞”）。
## 玩家亲手拖过的回原处，原处被占了就在原处旁边（作者 2027-01-01：“拖过的留原位”）；没拖过的，挨着组织的回原位（组织挪了，跟着挪），
## 离得远的、位置被占了的，挑离组织最近的空格。返回摆出来的卡
func _unfold(org: int) -> Array:
	if not folded.has(org):
		return []
	var was: Variant = folded[org]
	folded.erase(org)
	var out: Array = _members(org).filter(func(c): return not cards[c].has("pin"))
	if out.is_empty():
		return out
	var at: Vector2 = card_pos(card_of[org]) if card_of.has(org) else was if was is Vector2 else card_pos(out[0])
	var spots := {}
	var by_hand: Array = out.filter(_laid)
	for cid in by_hand:
		stacks[cards[cid].stack].x = -9999.0
	out = out.filter(func(c): return not by_hand.has(c))
	for cid in out:
		var s: Dictionary = stacks[cards[cid].stack]
		spots[cid] = Vector2(s.x, s.y) + (at - was if was is Vector2 else Vector2.ZERO)
		s.x = -9999.0      # 先都挪开，不挡自己
	out.sort_custom(func(a, b): return [spots[a].distance_squared_to(at), a] < [spots[b].distance_squared_to(at), b])
	for cid in by_hand:      # 亲手摆的先占位置
		var q: Vector2 = cards[cid].laid
		cards[cid].laid = q if not _blocked(q) and not _yours(q) else _board_spot(q)
		_to(cards[cid].stack, cards[cid].laid)
	var rest: Array = []
	for cid in out:
		var p: Vector2 = spots[cid]
		var off := ((p - at) / Defs.BOARD_STEP).abs()
		if maxf(off.x, off.y) <= Defs.FOLD_KEEP and p == _clamp_pos(p) and not _blocked(p) and not _yours(p):
			_to(cards[cid].stack, p)
		else:
			rest.append(cid)
	for cid in rest:      # 远处的挑离组织最近的空格；它原来那格同样近、又空着，就留在原处：收起再摆开，谁也不换位置
		var p: Vector2 = spots[cid]
		var q: Vector2 = _board_spot(at)
		var stay: bool = p == _clamp_pos(p) and not _blocked(p) and not _yours(p) and p.distance_squared_to(at) <= q.distance_squared_to(at)
		_to(cards[cid].stack, p if stay else q)
	return by_hand + out


## 你的组织摆开：里面的卡围着它摆
func _unbox(org: int) -> void:
	folded.erase(org)
	_lay_out(boxed.keys().filter(func(c): return boxed[c] == org), org)


## 几张收着的卡从一家组织里出来，挨着那家摆：从哪儿出来的，就在哪儿找得到。玩家亲手拖过的回原处，原处被占了、有栏打开了，就在原处旁边
func _lay_out(out: Array, org: int) -> void:
	var by_hand: Array = out.filter(func(c): return cards.has(c) and _laid(c))
	for c in by_hand:      # 亲手摆的先占位置
		stacks[cards[c].stack].x = -9999.0      # 先挪开，不挡自己
		boxed.erase(c)
		var q: Vector2 = cards[c].laid
		cards[c].laid = q if not _blocked(q) and not _zoned(q) else _aside(q)
		_to(cards[c].stack, cards[c].laid)
	for c in out:
		boxed.erase(c)
		if cards.has(c) and not by_hand.has(c):
			stacks[cards[c].stack].x = -9999.0      # 先挪开，不挡自己
			_to(cards[c].stack, _desk_near(card_pos(card_of[org])) if card_of.has(org) else _desk_spot())
	if card_of.has(org):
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
		say(Loc.msg("log.manage", [called(a), cards[b].name]), b)
		_fx("link", card_center(a), card_center(b), "")
		return
	if result != "" or a == b or not cards.has(b) or not can_go(a) or cards[b].own or _hidden(b):
		return
	if unknown(b):      # 身份不明的来人：先查他是谁
		if not links.values().any(func(l): return l.b == b and l.slot == "hunt"):
			links[next_id] = {"a": a, "b": b, "slot": "hunt", "left": Defs.PROBE_TIME, "spent": 0}
			next_id += 1
		return
	var open := open_slots(b).filter(func(s): return (slot_state(cards[b].obj, s) == "q" or can_open(a, b)) \
		and not links.values().any(func(l): return l.b == b and l.slot == s))
	if slot == "" and not open.is_empty():
		slot = open[0]
	if not open.has(slot):
		return
	links[next_id] = {"a": a, "b": b, "slot": slot, "left": Defs.PROBE_TIME, "spent": 0}
	next_id += 1


## 排查（方法）：和这张方法叠在一起的特工闲着的时候，自己走到线索板上，挨着一张还有「?」的卡去查；查完换离他最近的下一张，都查完了回原处。
## 只是替你拉线（规则第 1 句）：查多久、翻得开什么、一根线翻几个，都照平常的算。把方法卡拿开，他查完手上这一张就停。
func _canvass(dt: float) -> void:
	scout_t -= dt
	if scout_t > 0.0:
		return
	scout_t = Defs.SCOUT_STEP
	if built():
		_open_plans()      # 等着“手里有了才出”的筹建卡：隔一阵看一次
	for m in cards.keys():
		if not cards.has(m) or not cards[m].own or cards[m].get("method", "") != "scout" or boxed.has(m):
			continue
		var sid: int = cards[m].stack
		var s: Dictionary = stacks[sid]
		var who: int = scouting(m)
		if who == -1 or busy(who):
			continue
		var goal := _scout_goal(who)
		if goal == -1:
			if cards[m].has("out"):      # 板上没有他查得动的了：回去
				cards[m].erase("out")
				var from0 := card_center(who)
				var h: Vector2 = cards[who].home
				s.x = -9999.0      # 先挪开，不挡自己
				_to(sid, h if _yours(h) and not _blocked(h, s.cards.size()) else _desk_near(h, s.cards.size()))
				_fx("scout", from0, card_center(who), "")
			continue
		var from := card_center(who)
		s.x = -9999.0      # 先挪开，不挡自己
		_to(sid, _board_spot(card_pos(goal) + Vector2(Defs.BOARD_STEP.x, 0.0)))
		cards[m].out = true
		add_link(who, goal)
		_count("scouted")
		_fx("scout", from, card_center(who), "")


## 审问：扣在你手里的人和你的一名特工叠在一起，每过一阵说出他那家的一个「?」（那家自己的、它名下各张卡的），说完为止。
## 翻开的照平常的算（规则第 1 句的结果），只是不用拉线、不看谁翻得开：他是里面的人。
func _quiz(dt: float) -> void:
	for who in cards.keys():
		if not cards.has(who) or not cards[who].has("captive") or not cards[who].own:
			continue
		var s: Dictionary = stacks[cards[who].stack]
		if s.holder != 0:      # 拿在手里：停着，放下接着问
			continue
		var b: int = s.cards[0]
		var men: Array = s.cards.filter(func(c): return cards[c].own and cards[c].type == "person" and not cards[c].has("staff") and not cards[c].has("captive") and not cards[c].has("train") and not busy(c))
		var asks: Array = [] if men.is_empty() or not cards[b].own or cards[b].type != "person" or s.cards.filter(func(c): return cards[c].has("captive"))[0] != who else to_ask(who)
		if asks.is_empty():
			if s.has("quiz") and s.cards.filter(func(c): return cards[c].has("captive"))[0] == who:
				s.erase("quiz")
				s.progress = 0.0
			continue
		s.quiz = float(s.get("quiz", 0.0)) + dt / Defs.QUIZ_TIME
		s.progress = s.quiz
		if s.quiz < 1.0:
			continue
		s.quiz = 0.0
		s.progress = 0.0
		var was := _by(say(Loc.msg("log.quiz", [called(men[0]), cards[who].name]), who))
		_learn(asks[0])
		_count("quizzed")
		_fx("link", card_center(who), card_center(who), "")
		_end(was)


## 扣着的这个人还说得出什么：他那家和它名下各张卡上还没翻开的线
func to_ask(who: int) -> Array:
	var org := org_of(cards[who].obj)
	if org == -1:
		return []
	var out: Array = []
	for obj in [org] + seats(org):
		if not world.objs.has(obj) or gone.has(obj):
			continue
		for slot in Defs.SLOTS.get(world.objs[obj].kind, []):
			for eid in _unseen(obj, slot):
				if not out.has(eid):
					out.append(eid)
	return out


## 炒币（方法）：一名特工带着这张方法，身上叠着几枚虚拟货币。每过一阵看一次行情：多一枚，或者少一枚。
func _trade(dt: float) -> void:
	for m in cards.keys():
		if not cards.has(m) or not cards[m].own or cards[m].get("method", "") != "trade" or boxed.has(m):
			continue
		if stacks[cards[m].stack].holder != 0:      # 拿在手里：停着，放下接着算
			continue
		var who := trading(m)
		if who == -1:
			cards[m].erase("t")
			continue
		cards[m].t = float(cards[m].get("t", 0.0)) + dt
		if float(cards[m].t) < float(Defs.TRADE.time):
			continue
		cards[m].t = 0.0
		var sid: int = cards[m].stack
		var coins: Array = stacks[sid].cards.filter(func(c): return cards[c].own and cards[c].sub == Defs.TRADE.sub and not locked(c))
		var at := card_center(who)
		if rng.randf() < trade_odds(who):
			var c := _make("item", str(cards[coins[0]].icon))      # 和手上那一枚一样的一枚
			for k in ["name", "sub", "worth", "done"]:
				if cards[coins[0]].has(k):
					cards[c][k] = cards[coins[0]][k]
			_add_to_stack(c, sid)
			_fx_cards("out", [c], at)
			_count("trade_up")
			say(Loc.msg("log.trade.up", [called(who), cards[c].name]), who)
		else:
			_count("trade_down")
			say(Loc.msg("log.trade.down", [called(who), cards[coins[-1]].name]), who)
			_use([coins[-1]], at)


## 他炒币多一枚的机会：技术越高越大
func trade_odds(who: int) -> float:
	return minf(float(Defs.TRADE.top), float(Defs.TRADE.odds) + float(Defs.TRADE.more) * int(skills(who).get(Defs.TRADE.skill, 0)))


## 带着这张炒币在炒的是谁：这一摞垫底的是你的一名特工，没被拿着，摞里至少有一枚虚拟货币。没有是 -1
func trading(m: int) -> int:
	var s: Dictionary = stacks[cards[m].stack]
	var b: int = s.cards[0]
	if cards[b].own and cards[b].does == "otc":      # 在场外交易点里炒：炒的是守在那儿的特工
		var men: Array = s.cards.filter(func(c): return my_people().has(c))
		b = men[0] if not men.is_empty() else -1
	if s.holder != 0 or not my_people().has(b) or cards[b].has("train") or busy(b):
		return -1
	return b if s.cards.any(func(c): return cards[c].own and cards[c].sub == Defs.TRADE.sub and not locked(c)) else -1


## 这个人在不在猎手小屋里：垫底的是你的一处猎手小屋
func lodged(cid: int) -> bool:
	if boxed.has(cid) or not stacks.has(cards[cid].stack):
		return false
	var b: int = stacks[cards[cid].stack].cards[0]
	return b != cid and cards[cid].own and cards[cid].type == "person" and cards[b].own and cards[b].type == "place" and cards[b].does == Defs.LODGE.does


## 猎手小屋：里面的人和带武力的东西加起来够除掉一个来人，就自己瞄上他（画面上是一根线），瞄够了他就没了。
## 人先出力，不够的拿东西补，补上去的东西用掉（规则第 4 句）。点数不够不动手。出手的人不暴露。
func _lodge(dt: float) -> void:
	for l in cards.keys():
		if not cards.has(l) or not cards[l].own or cards[l].type != "place" or cards[l].does != Defs.LODGE.does:
			continue
		var s: Dictionary = stacks[cards[l].stack]
		var crew: Array = s.cards.slice(1).filter(func(c): return cards[c].own)
		var men: Array = crew.filter(func(c): return my_people().has(c) and not cards[c].has("train"))
		var aim: int = int(cards[l].get("aim", -1))
		if s.cards[0] != l or men.is_empty() or result != "":
			cards[l].erase("aim")
			continue
		var total: int = crew.reduce(func(n, c): return n + might(c), 0)
		if aim != -1 and (not hunts.has(aim) or total < foe_pts(aim)):
			cards[l].erase("aim")
			aim = -1
		if s.holder != 0:      # 拿在手里：瞄到几成停在几成，放下接着瞄
			continue
		if aim == -1:
			var marks: Array = hunts.keys().filter(func(h): return not _hidden(h) and takeable(h) and total >= foe_pts(h) \
				and not cards.values().any(func(o): return int(o.get("aim", -1)) == h))
			if marks.is_empty():
				continue
			marks.sort_custom(func(a, b): return hunts[a].left < hunts[b].left)      # 先打最快要动手的
			cards[l].aim = marks[0]
			cards[l].aim_t = float(Defs.LODGE.time)
			continue
		cards[l].aim_t = float(cards[l].aim_t) - dt
		if float(cards[l].aim_t) > 0.0:
			continue
		cards[l].erase("aim")
		men.sort_custom(func(a, b): return might(a) > might(b))
		var left: int = foe_pts(aim) - men.reduce(func(n, c): return n + might(c), 0)
		var spent: Array = []
		var arms: Array = crew.filter(func(c): return cards[c].type == "item" and not stays(c) and might(c) > 0)
		arms.sort_custom(func(a, b): return might(a) > might(b))
		for c in arms:
			if left <= 0:
				break
			left -= might(c)
			spent.append(c)
		var at := card_center(aim)
		var was := cause
		_head(Loc.msg("log.lodge", [called(men[0]), cards[aim].name, cards[l].name]), men[0])
		_count("lodge_kills")
		_xp(men[0], points(aim))
		if not spent.is_empty():
			_note(Loc.msg("log.d.spent", [_list(spent)]))
			_use(spent, card_center(l))
		_spoils(aim, card_center(l))
		world.objs[cards[aim].obj].slain = true
		_fx("shot", card_center(l), at, "")
		_act("kill", aim, at)
		_call_off(aim)
		_end(was)


## 带着这张排查的是谁：同一摞里一名派得出去的特工，这一摞没被拿着，也没压在别的卡上。没有是 -1
func scouting(m: int) -> int:
	var s: Dictionary = stacks[cards[m].stack]
	var b: int = s.cards[0]
	if s.holder != 0 or not cards[b].own or not (b == m or cards[b].type == "person"):
		return -1
	for c in s.cards:
		if my_people().has(c) and not cards[c].has("train"):
			return c
	return -1


## 他接着去查哪一张：板上露着的、还有他翻得开的「?」的卡里，离他最近的那张
func _scout_goal(who: int) -> int:
	var best := -1
	var least := INF
	for c in cards:
		if cards[c].own or cards[c].obj == -1 or _hidden(c) or cards[c].has("pick") or cards[c].has("hostage"):
			continue
		if not open_slots(c).any(func(k): return (slot_state(cards[c].obj, k) == "q" or can_open(who, c)) and not links.values().any(func(l): return l.b == c and l.slot == k)):
			continue
		var far := card_pos(c).distance_squared_to(card_pos(who))
		if far < least:
			least = far
			best = c
	return best


## 一次调查到此为止：线收回。调查什么都不会暴露，警戒的卡也一样（作者 2026-12-30）
func _end_link(lid: int) -> void:
	links.erase(lid)


func _breakers(crew: Array) -> Array:
	return crew.filter(func(c): return cards[c].own and cards[c].sub == Defs.BREAKER)


## 这一摞去拿这张警戒的卡，一定不惊动人：里面有人和它有线相连，或者它是账户、带着账户破解器。一次性手机靠运气，不算
func slips(target: int, crew: Array) -> bool:
	var people: Array = crew.filter(func(id): return cards[id].own and cards[id].type == "person")
	return people.any(func(id): return tied(id, target)) \
		or (not people.is_empty() and (Defs.ACCOUNTS.has(cards[target].sub) or Defs.VAULTS.has(cards[target].sub)) and not _breakers(crew).is_empty())


## 拿走了一张警戒的卡。身上带着一次性手机：多半查不回来，手机用掉。返回暴露了没有
func _touch_watched(a: int, b: int) -> bool:
	if Defs.ACCOUNTS.has(cards[b].sub) or Defs.VAULTS.has(cards[b].sub):      # 账户破解器：绕过账户的警戒
		var keys: Array = _breakers(stacks[cards[a].stack].cards)
		if not keys.is_empty():
			_use([keys[0]], card_center(a))
			_count("cracked")
			say(Loc.msg("log.breaker", [cards[a].name]), a)
			return false
	var phones: Array = stacks[cards[a].stack].cards.filter(func(c): return cards[c].own and cards[c].sub == Defs.BURNER)
	if not phones.is_empty():
		_use([phones[0]], card_center(a))
		_count("burned")
		if rng.randf() < Defs.BURNER_SAFE:
			say(Loc.msg("log.burner", [cards[a].name]), a)
			return false
	say(Loc.msg("log.watch", [cards[b].name, cards[a].name]), a)
	_expose(a, org_of(cards[b].obj))
	return true


## 一根线查到头：翻开那一个「?」，引出和它相连的卡。这个人带几点，这根线就能接着翻几个；点数用完线就收回。
func _finish(lid: int) -> void:
	var l: Dictionary = links[lid]
	_count("dug")
	var who: String = called(l.a) if cards.has(l.a) else ""
	var whom: String = cards[l.b].name
	learnt.clear()
	if l.slot == "hunt":      # 查明来人是谁
		hunts[l.b].known = true
		_count("identified")
		_end(_by(say(Loc.msg("log.identified", [who, called(l.b)]), l.b)))
		_fx("link", card_center(l.b), card_center(l.b), "")
		_finish_more(lid)
		return
	var entry := say("", l.b)      # 谁查了谁；查明的一项一项记在下面
	var was := _by(entry)
	_open(l.b, l.slot)
	if learnt.size() == 1:      # 只查明一项：直接写在这一句里
		var e: Dictionary = world.edges[learnt[0]]
		var row := _entry(entry)
		row[5] = row[5].filter(func(m): return not m.contains("log.d.link"))
		_reword(entry, Loc.msg("log.probe.one", [who, world.objs[e.a].name, Defs.RELS[e.rel].name, world.objs[e.b].name]))
	elif learnt.size() > 1:
		_reword(entry, Loc.msg("log.probe.many", [who, whom, learnt.size()]))
	else:
		_reword(entry, Loc.msg("log.probe.none", [who, whom]))
	_end(was)
	_finish_more(lid)


## 这根线还翻不翻得动下一个：这个人带几点，就能接着翻几个；翻不动就收回
func _finish_more(lid: int) -> void:
	var l: Dictionary = links[lid]
	l.spent = int(l.get("spent", 0)) + 1
	var open: Array = []
	if cards.has(l.a) and cards.has(l.b) and not cards[l.b].own and (l.spent < points(l.a) or tied(l.a, l.b) or boosted(l.a, "camera")):
		open = open_slots(l.b).filter(func(s): return (slot_state(cards[l.b].obj, s) == "q" or can_open(l.a, l.b)) \
			and not links.values().any(func(o): return o != l and o.b == l.b and o.slot == s))
	if open.is_empty():
		_end_link(lid)
	else:
		l.slot = open[0]
		l.left = Defs.PROBE_TIME


## 翻开一张卡上的一个「?」：露出和它相连的卡
func _open(cid: int, slot: String) -> void:
	var obj: int = cards[cid].obj
	var fresh := _unseen(obj, slot)      # 一格翻开就全翻开：翻一个，价就少一个
	if slot == "pos":
		fresh = [fresh[0 if obj == hub else rng.randi_range(0, fresh.size() - 1)]] if not fresh.is_empty() else []      # 组织的位置一次翻一个。事务所先翻安全屋，再翻保安
	for eid in fresh:
		_learn(eid)
	_count("probes")
	_fx("link", card_center(cid), card_center(cid), "")
	_bury()


## 死人身上的事都查完了、案子也结了：他的卡离开桌子
func _bury() -> void:
	if death == 2 and cards.has(stranger) and cards[stranger].has("dead") and open_slots(stranger).is_empty() \
			and not links.values().any(func(l): return l.b == stranger):
		_fx("hit", card_center(stranger), card_center(stranger), "")
		_drop_card(stranger)


func _learn(eid: int) -> void:
	if seen.has(eid):
		return
	if guided() and (world.get("rest", {}).has(world.edges[eid].a) or world.get("rest", {}).has(world.edges[eid].b)):
		return      # 引导里通到第一家外面的线先不露：到手的人也还不说
	seen[eid] = true
	if job.get("death", false) and job.all.values().has(eid):      # 死因查明了：下手的人要是收在事务所里，他出来，好叠到案子上
		for obj in job.all:
			if card_of.has(obj) and boxed.has(card_of[obj]):
				_lay_out([card_of[obj]], boxed[card_of[obj]])
	var e: Dictionary = world.edges[eid]
	var fresh: Array = []
	for pair in [[e.a, e.b], [e.b, e.a]]:
		if not card_of.has(pair[0]):
			var near: Vector2 = card_center(card_of[pair[1]]) if card_of.has(pair[1]) else board_rect().get_center()
			_put(pair[0], near)
			fresh.append(pair[0])
	learnt.append(eid)
	var line: Array = [world.objs[e.a].name, Defs.RELS[e.rel].name, world.objs[e.b].name]
	var was := cause
	if was == -1:      # 没有谁在查：自己算一条
		_head(Loc.msg("log.link", line), card_of.get(e.b, -1))
	else:
		_note(Loc.msg("log.d.link", line))
	for obj in fresh:      # 线索板上多了一张卡
		_note(Loc.msg("log.d.new", [world.objs[obj].name]))
	if was == -1:
		_end(was)


# ---------------------------------------------------------------- 规则 2：叠

## 放下就成、不用等的几种：合成方法、钉住地点、升级、换身份、认替身、人手收进事务所。都不是就是 ""
func _quick(moved: Array, target: int) -> String:
	var top: int = moved[0]
	var b: int = stacks[target].cards[0]
	var one: bool = moved.size() == 1
	if wallet(b) and stacks[target].cards.all(func(c): return wallet(c)) and moved.all(func(c): return _bank_at(target, c) != -1):
		return "bank"      # 收得进去的卡叠到收纳的卡上：存进去
	if moved.all(func(c): return wallet(c)) and moved.any(func(c): return int(cards[c].get("holds", 0)) > 0 and _owed(target, str(Defs.WALLETS[cards[c].sub].keeps)) > 0):
		return "pay"      # 收纳的卡放到要付钱的卡上：飞出够数的
	if one and cards[top].has("method") and stacks[target].cards.size() == 1 and cards[b].has("method") and cards[b].own \
			and cards[b].method == cards[top].method and maxi(int(cards[b].rank), int(cards[top].rank)) < Defs.METHOD_MAX:
		return "merge"
	if one and cards[top].own and cards[top].sub == Defs.PRIMER and my_people().has(b) and points(b) < level_cap():
		return "primer"
	if one and cards[top].own and cards[top].sub == Defs.DEED and cards[b].own and cards[b].type == "place" and cards[b].has("hot"):
		return "deed"
	var key: String = Defs.thing_of(cards[top].sub) if one and cards[top].own and cards[top].type == "item" else ""
	if key == "drone" and not cards[b].own and not cards[b].has("offer") and ["person", "place", "item"].has(cards[b].type) and not open_slots(b).is_empty():
		return "drone"
	if Defs.BOOSTS.has(key) and boost_at(target, key) != -1:
		return "boost"
	if one and cards[top].own and int(cards[top].get("double", 0)) == -1 and my_people().has(b) and double_of(b) == -1:
		return "double"
	if cards[b].type == "org" and cards[b].own and cards[b].obj == hub and moved.all(func(c): return cards[c].own and cards[c].has("staff") and not cards[c].has("able")):      # 有底子的不进事务所：他等的是再说服一次（和 fold 一样）
		return "staff"
	return ""


## 这一摞放到 target 上，会不会有事发生：办得成，或者补上了它正缺的。画面照它把能放的地方圈出来。
## 只是叠得上、放着没用的不算。用的都是放下以后要过的那几个检查，不另立规则。
func lands(moved: Array, target: int) -> bool:
	var t: Array = stacks[target].cards
	var b: int = t[0]
	if cards[b].type == "job":
		return moved.size() == 1 and answers().has(moved[0])
	var quick := _quick(moved, target)
	if quick != "":
		return true
	if not fits(moved, target):
		return false
	var was: Array = t.slice(1)
	var crew: Array = was + moved
	if takeable(b):      # 别人的卡：点数够了才算。原来就够的，再加没有用，除非带来了一种方法
		var purse_: Array = crew.filter(func(m): return wallet(m) and Defs.WALLETS[cards[m].sub].keeps == "cash")      # 跟着来的安全账户：差的现金它会付上，也算够得着
		var rest_: Array = crew.filter(func(m): return not wallet(m))
		var banked_: int = 0
		if not purse_.is_empty() and rest_.any(func(m): return cards[m].own and cards[m].type == "person") and not armed(b, rest_) \
				and (cards[b].has("offer") or accepts(b, rest_).has("cash")) \
				and (not cards[b].has("must") or rest_.any(func(m): return cards[m].own and str(cards[m].get("fame", "")) == str(cards[b].must))):
			banked_ = purse_.reduce(func(n, m): return n + int(cards[m].get("holds", 0)), 0)
		return reach(b, crew) + banked_ >= price(b) and spare(crew).is_empty() and (was.is_empty() or reach(b, was) < price(b) or method_for(b, was) != method_for(b, crew))      # 带多了的帮手不算数，也放不上去
	var c: Dictionary = cards[b]
	if method_for(b, crew) != -1:      # 对自己的卡用的方法
		return method_for(b, was) == -1
	if recruit_price(b) > 0:      # 再说服一次
		return coaxed(b, crew) >= recruit_price(b) and coaxed(b, was) < recruit_price(b)
	if c.type == "org" and (Defs.TIES.has(cards[moved[0]].sub) or fences(b)):
		return true
	if c.does == "market" and moved.any(func(m): return cards[m].has("captive")):      # 换赎金
		return true
	var dirty := func(m): return cards[m].has("marked")
	if Defs.WASHERS.has(c.does) and moved.any(dirty):
		return true
	var person := func(m): return cards[m].type == "person" and not cards[m].has("train")
	if Defs.TRAINS.has(c.does):
		if crew.any(func(m): return cards[m].has("train")):      # 受训：新人来了，或者补上带教的、学费、一起用的方法和氛围
			return true
		if moved.any(func(m): return cards[m].has("hot") and person.call(m)) or (crew.any(dirty) and crew.any(person)):      # 蛰伏、洗钱
			return true
	if Defs.LEARN.has(c.does):      # 学方法：补上人或学费，手里还没有这一种
		var row: Dictionary = Defs.LEARN[c.does]
		if not cards.values().any(func(k): return k.own and k.get("method", "") == row.method):
			return (carried(was, "cash") < int(row.cash) and carried(moved, "cash") > 0) \
				or moved.any(func(m): return person.call(m) and int(carries(m).get(Defs.METHODS[row.method].icon, 0)) > 0)
	if hunts.values().any(func(x): return x.tied == b):      # 被人盯上的地点不干活
		return false
	if c.does == "project":
		return moved.any(func(m): return stores(b, m))
	if c.has("buzz"):      # 热点：叠得上就是有用
		return true
	return rows_of(b).any(func(row): return row.needs.keys().any(func(k): return carried(was, k) < int(row.needs[k]) and carried(moved, k) > 0) \
		and not (row.out == "point" and moved.any(func(m): return cards[m].type == "person" and points(m) >= mini(Defs.DRILL_MAX, level_cap()))))      # 干活：补上了它正缺的一样


## 一摞里各样加起来几点（只算带得动的）：拿在手里的时候写在上面
func total(crew: Array) -> Dictionary:
	var out := {}
	var holds: bool = crew.any(func(m): return cards[m].has("method") and Defs.METHODS[cards[m].method].result == "hold")      # 没带扣人的方法，麻醉药不算
	for k in Defs.ICONS.keys() + ["cash"]:
		var n := 0
		for cid in crew:
			if cards[cid].own and wields(cid, crew) and (holds or cards[cid].sub != Defs.DOSE):
				n += int(carries(cid).get(k, 0))
		if n > 0:
			out[k] = n
	return out


func _dropped(sid: int, target: int) -> void:
	var s: Dictionary = stacks[sid]
	var top: int = s.cards[0]
	if target != -1:
		var b: int = stacks[target].cards[0]
		if cards[b].type == "job":
			_answer(sid)
			return
		var quick := _quick(s.cards, target)
		if quick == "bank":
			for c in s.cards.duplicate():
				var w := _bank_at(target, c)
				if w != -1:
					cards[w].holds = int(cards[w].get("holds", 0)) + 1
					_fx_cards("in", [c], card_center(w))
					_drop_card(c)
			_count("banked")
			return
		if quick == "pay":
			_pay_out(s.cards.duplicate(), target)
			if stacks.has(sid):
				_to(sid, s.get("from", Vector2(s.x, s.y)))
			return
		if quick == "merge":
			cards[b].rank = maxi(int(cards[b].rank), int(cards[top].rank)) + 1      # 两张同一种的方法合成一张，高一级
			_count("method_merged")
			_use([top], card_center(b))
			_fx("link", card_center(b), card_center(b), "")
			say(Loc.msg("log.merged", [cards[b].name, int(cards[b].rank)]), b)
			return
		if quick == "primer":      # 速成手册：他升一级
			var was := _by(say(Loc.msg("log.used", [cards[top].name, called(b)]), b))
			_use([top], card_center(b))
			_xp(b, xp_need(b) - int(cards[b].get("xp", 0)))
			_count("primed")
			_end(was)
			return
		if quick == "deed":      # 新产权：地点立刻解除暴露
			_use([top], card_center(b))
			_redeed(b)
			return
		if quick == "drone":      # 无人机：自己去查，一次翻完，锁着的也翻得开，不暴露
			var was := _by(say(Loc.msg("log.drone", [cards[b].name]), b))
			_use([top], card_center(b))
			for slot in open_slots(b):
				_open(b, slot)
			_count("droned")
			_end(was)
			return
		if quick == "boost":      # 放上去管一阵的东西
			var key: String = Defs.thing_of(cards[top].sub)
			var on: int = boost_at(target, key)
			if key == "jammer":      # 信号干扰器：不挂在卡上，在桌上这个位置留一个圈
				var mid := card_center(on)
				jams.append({"x": mid.x, "y": mid.y, "left": Defs.JAM_TIME})
				say(Loc.msg("log.jammed", [called(on)]), on)
				_use([top], mid)
				_count("boost_" + key)
				_fx("hit", mid, mid, "")
				return
			cards[on].get_or_add("boosts", {})[key] = Defs.BOOST_TIME
			say(Loc.msg("log.used", [cards[top].name, called(on)]), on)
			_use([top], card_center(on))
			_count("boost_" + key)
			_fx("link", card_center(on), card_center(on), "")
			return
		if quick == "double":      # 没主的替身叠到你的特工身上：从此连着他
			cards[top].double = b
			cards[top].name = Loc.msg("double.name", [cards[b].name])
			_count("doubles")
			say(Loc.msg("log.double", [called(b)]), b)
			_fx("link", card_center(b), card_center(top), "")
			return
		if quick == "staff":
			for c in s.cards:      # 把人手拖到事务所上：收进去
				boxed[c] = hub
			_fx_cards("in", s.cards, card_center(b))
			return
		if fits(s.cards, target):
			if takeable(b):      # 人亲自去了：他手上那根远程的线收回来。一个人同一时间只做一件事
				for lid in links.keys():
					if links.has(lid) and s.cards.has(links[lid].a):
						_end_link(lid)
			_merge(sid, target)
			_pay_out(stacks[target].cards.filter(func(c): return wallet(c)), target)      # 跟着一起来的收纳的卡：把这里要的钱付上
			return
	# 没叠上：你的卡留在原地或挪到旁边；别人的卡只能待在板上
	if target != -1 and not built() and my_people().has(stacks[target].cards[0]):      # 名下的组织叠到特工身上，指挥所还没建成：说一句为什么
		var orgs_: Array = s.cards.filter(func(c): return cards[c].own and cards[c].type == "org" and cards[c].obj != hub)
		if not orgs_.is_empty():
			say(Loc.msg("log.org_wait", [cards[orgs_[0]].name]), orgs_[0])
			_count("org_refused")
	var here := Vector2(s.x, s.y)
	if not cards[top].own and (_yours(here) or cards[top].has("offer")) and not cards[top].type == "job":      # 板子左边、上边、下边随你摆，板子跟着长
		var from: Vector2 = s.get("from", here)      # 本来就摆在桌面这一侧的（黑市的货、三选一）：回原处，不送上板
		_to(sid, from if _yours(from) else _board_spot(here))
	elif target != -1:
		_to(sid, _aside(here, s.cards.size()))


func _settle(sid: int) -> void:
	if not stacks.has(sid) or stacks[sid].holder != 0 or stacks[sid].cards.is_empty() or _hidden(stacks[sid].cards[0]) or picks.has(sid):
		return
	var s: Dictionary = stacks[sid]
	if cards[s.cards[0]].has("buzz"):      # 热点只待在它那一栏里
		_to(sid, Defs.BUZZ_POS + zones[3])
		return
	_part_orgs(sid)
	if _under(sid, Vector2(s.x, s.y) + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5) == -1:
		return
	var here := Vector2(s.x, s.y)
	s.x = -9999.0      # 先挪开，不挡自己
	var p := _aside(here, s.cards.size())
	s.x = here.x
	_to(sid, p)


## 组织只由人带着（fits）。从一摞中间连着拿起来、放到空处的那一截，最底下不是人：压在上面的组织各自摆到旁边，不叠在别的卡上
func _part_orgs(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var b: Dictionary = cards[s.cards[0]]
	if b.type == "person" or not b.own:
		return
	for c in s.cards.slice(1).filter(func(k): return cards[k].type == "org"):
		s.cards.erase(c)
		_add_to_stack(c, _new_stack(_aside(Vector2(s.x, s.y))))


func _to(sid: int, p: Vector2) -> void:
	p = _clamp_pos(p)      # 卡不出桌子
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
		if moved.any(func(c): return cards[c].type == "person" and (cards[c].has("staff") or cards[c].has("train") or cards[c].has("captive"))):
			return false      # 普通人手、还没受训的、被扣着的：不去碰别人的卡。正在远程查的特工可以去：人到了，线就收了
		# 你的人哪儿都能去，手上带着什么就带着什么。带去没用的卡不出力、不亮点、也不消耗：有没有用，看价那一排亮了几格
		all = all.filter(func(c): return cards[c].own)      # 被扣着的人不算
		return all.any(func(c): return cards[c].type == "person")
	if cards[b].own and cards[b].type == "org" and cards[b].obj != world.faction and all.size() == 1 and Defs.TIES.has(cards[all[0]].sub):
		return true      # 人脉放到你的一家组织上：等一会儿，人才上门
	if cards[b].own and cards[b].type == "org" and cards[b].obj != hub and all.any(func(c): return cards[c].has("method") and cards[c].own and Defs.METHODS[cards[c].method].own and Defs.METHODS[cards[c].method].on.has("org")):      # 对你的一家组织用的方法：方法先到，再来一名特工
		return cards[b].obj != world.faction and all.all(func(c): return cards[c].has("method") or (my_people().has(c) and not cards[c].has("train") and not busy(c))) \
			and all.filter(func(c): return cards[c].type == "person").size() <= 1
	if cards[b].own and cards[b].type == "org" and cards[b].obj == hub:      # 事务所：一名特工
		var crew := all.filter(func(c): return cards[c].type == "person")
		return crew.size() <= 1 and crew.all(func(c): return my_people().has(c) and not cards[c].has("train") and not busy(c)) \
			and all.all(func(c): return cards[c].type == "person" or cards[c].sub == Defs.MODULAR)      # 模块化武器放得上：替这里挡一次
	if fences(b):      # 不法组织：只收假钞
		return all.all(func(c): return cards[c].sub == Defs.FAKE)
	if not cards[b].own or cards[b].type == "org":
		return false
	if moved.any(func(c): return cards[c].type == "org") and (cards[b].type != "person" or not wields(moved.filter(func(c): return cards[c].type == "org")[0], [b] + all)):
		return false      # 组织只叠到你的特工身上：由他带着
	if cards[b].does == "project":      # 筹建：只收它还缺的
		return moved.any(func(c): return stores(b, c)) and moved.all(func(c): return ["cash", "goods", "item"].has(cards[c].type))
	if cards[b].has("buzz"):      # 热点：只收它还缺的；看点数的要有人带着去
		return moved.all(func(c): return _buzz_takes(b, c)) and (not _buzz_led(b) or all.any(func(c): return cards[c].type == "person")) \
			and buzz_share(b, all, true) > buzz_share(b, t.slice(1), true)
	if cards[b].type == "place":
		var hands := all.filter(func(c): return cards[c].type == "person")
		if Defs.TRAINS.has(cards[b].does):      # 安全屋和训练场只做一件事，受训：一个新人、一名带教的特工、学费
			return hands.filter(func(c): return cards[c].has("train")).size() <= 1 and hands.filter(func(c): return not cards[c].has("train")).size() <= 1 \
				and hands.all(func(c): return cards[c].has("train") or not (cards[c].has("staff") or busy(c))) \
				and all.all(func(c): return cards[c].type in ["person", "cash"] or cards[c].has("mood") or cards[c].get("method", "") == "feynman" or cards[c].sub == Defs.ID_KIT)
		if cards[b].does == "market":      # 黑市不用人，只收扣着的人：换赎金
			hands = hands.filter(func(c): return not cards[c].has("captive"))
			all = all.filter(func(c): return not cards[c].has("captive"))
		if hands.any(func(c): return cards[c].has("train") or cards[c].has("captive") or cards[c].has("staff")):
			return false      # 没受训的、被扣着的、人手：不驻守地点。人手只给组织出力
		if hands.size() > 1 or hands.any(func(c): return busy(c)):
			return false
		if cards[b].has("asks"):      # 收购单：只收它写着的那一样
			return all.all(func(c): return cards[c].type == "item" and cards[c].sub == cards[b].asks)
		var needs := {}      # 地点要的东西才叠得上：哪一种做法用得上都算
		for row in rows_of(b):
			needs.merge(row.needs)
		return all.all(func(c): return carries(c).keys().any(func(k): return needs.has(k)) or cards[c].sub == Defs.MODULAR \
			or ((cards[c].type == "person" or might(c) > 0) and cards[b].does == Defs.LODGE.does) \
			or (cards[c].type == "person" and all.any(func(m): return cards[m].has("method") and Defs.METHODS[cards[m].method].own)) \
			or (cards[c].has("marked") and Defs.WASHERS.has(cards[b].does)) \
			or (cards[c].has("method") and Defs.METHODS[cards[c].method].own))      # 模块化武器放得上（替这里挡一次）；猎手小屋收人和带武力的东西；对自己的卡用的方法也放得上
	return true


func _step(dt: float) -> void:
	cause = -1
	if result != "":
		return
	for lid in links.keys():
		var l: Dictionary = links.get(lid, {})
		if l.is_empty():
			continue
		if not cards.has(l.a) or not cards.has(l.b) or cards[l.b].own or (l.slot == "hunt" and not unknown(l.b)) \
				or (l.slot != "hunt" and (slot_state(cards[l.b].obj, l.slot) == "" or (slot_state(cards[l.b].obj, l.slot) == "lock" and not can_open(l.a, l.b)))):
			_end_link(lid)
			continue
		l.left -= dt * (Defs.KNOWS_SPEED if tied(l.a, l.b) or boosted(l.a, "camera") else 1.0)      # 针孔相机：查谁都像查认识的人
		if l.left <= 0.0:
			_finish(lid)
	for sid in stacks.keys():
		if stacks.has(sid) and stacks[sid].holder != 0:      # 拿在手里：读到几成就停在几成，放下接着读
			continue
		if stacks.has(sid) and (stacks[sid].cards.size() == 1 or not cards[stacks[sid].cards[0]].own or training(sid) != -1):
			if stacks[sid].has("learn"):
				stacks[sid].progress = 0.0
			for k in ["learn"] + SIDE:      # 另记时间的几种和普通读条一样：人走了、改做别的了，就清零
				stacks[sid].erase(k)
		if stacks.has(sid) and stacks[sid].cards.size() > 1:
			if fences(stacks[sid].cards[0]):      # 不法组织收假钞
				_fence(sid, dt)
			elif not cards[stacks[sid].cards[0]].own:      # 别人的卡：查它、拿它
				_try_take(sid, dt)
			elif cards[stacks[sid].cards[0]].has("buzz"):      # 热点：放着，收场时开结果（_buzz）
				pass
			elif method_for(stacks[sid].cards[0], stacks[sid].cards.slice(1)) != -1:      # 对自己的卡用方法（清洗）：等一会儿，它就没了
				_on(stacks[sid], "method|" + str(cards[method_for(stacks[sid].cards[0], stacks[sid].cards.slice(1))].method))
				stacks[sid].progress += dt / Defs.TAKE_TIME
				if stacks[sid].progress >= 1.0:
					stacks[sid].progress = 0.0
					var mcard: int = method_for(stacks[sid].cards[0], stacks[sid].cards.slice(1))
					_purge(stacks[sid].cards[0], Defs.METHODS[cards[mcard].method].result == "sold")
			elif cards[stacks[sid].cards[0]].does == "project":      # 筹建：叠上来的一张一张存进去
				_store(sid, dt)
			elif _learning(sid, dt):      # 在设施里学一种方法
				pass
			elif _intro(sid, dt):      # 人脉放在你的组织上：等人才上门
				pass
			elif recruit_price(stacks[sid].cards[0]) > 0:      # 你的人手里有底子的：再说服一次
				_try_recruit(sid, dt)
			else:
				_work(sid, dt)
			if stacks.has(sid):
				stacks[sid].progress = clampf(stacks[sid].progress, 0.0, 1.0)
		elif stacks.has(sid) and stacks[sid].progress != 0.0:
			stacks[sid].progress = 0.0      # 读条只属于正在做事的一摞：人走了，就清零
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
			var fee: Array = stacks[sid].cards.filter(func(c): return cards[c].type == "cash" and not cards[c].has("marked") and not locked(c)).slice(0, points(who))
			var was := _by(say(Loc.msg("log.trained", [cards[who].name]), who))
			_note(Loc.msg("log.d.by", [_list(crew.filter(func(m): return m != who))]))
			if not fee.is_empty():
				_note(Loc.msg("log.d.spent", [_list(fee)]))
			if not fames_.is_empty() and cards[fames_[0]].icon != best_icon(who):      # 受训时放着一张氛围或名声：他以后长出来的第二样就是它带的那一样
				cards[who].second = cards[fames_[0]].icon
				if cards[fames_[0]].has("left"):      # 氛围用了就没；名声留着
					_use([fames_[0]], at)
			if feynman:      # 费曼学习法：带教的人得经验
				for m in crew:
					if m != who and my_people().has(m):
						_xp(m, points(who) * Defs.XP_STEP)
						break
			_use(fee, at)
			cards[who].erase("train")
			cards[who].erase("captive")      # 绑来的人训完，也是你的特工了
			_count("trained")
			_entitle(who)
			if int(tale.get("trained", 0)) == Defs.FEYNMAN_AT and not cards.values().any(func(c): return c.get("method", "") == "feynman"):
				_give_method("feynman", at)
				say(Loc.msg("log.learned", ["@method.feynman.name"]))
			_fx("link", at, at, "")
			_home(crew)
			_end(was)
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
		var kits: Array = s.cards.filter(func(c): return cards[c].own and cards[c].sub == Defs.ID_KIT)
		if not hot_.is_empty() and not kits.is_empty():      # 蛰伏：要一本假护照，出来时用掉
			s.lay = float(s.get("lay", 0.0)) + dt / (Defs.LAY_TIME if stage > Defs.S_TAIL else Defs.LAY_FIRST)
			if s.lay >= 1.0:
				s.lay = 0.0
				_use([kits[0]], card_center(b))
				_count("reborn")
				_clean(hot_[0])
				continue
		elif hot_.is_empty():      # 人还在、护照拿走了：停着等，补上接着读
			s.erase("lay")
		if not dirty.is_empty():      # 洗钱：躲着的人也顺手洗
			s.wash = float(s.get("wash", 0.0)) + dt / Defs.WASH_TIME
			if s.wash >= 1.0:
				s.wash = 0.0
				var at := card_center(b)
				_use([dirty[0]], at)
				_give("cash", 1, at)
				_count("washed")
				_end(_by(say(Loc.msg("log.washed", [cards[b].name]), b)))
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
			_end(_by(say(Loc.msg("log.washed", [cards[s2.cards[0]].name]), s2.cards[0])))
	for sid in stacks.keys():
		if stacks.has(sid) and stacks[sid].holder == 0 and cards[stacks[sid].cards[0]].does == "market":
			_ransom(sid, dt)
	_wear(dt)
	_hunt(dt)
	_canvass(dt)
	_quiz(dt)
	_trade(dt)
	_lodge(dt)
	_hackers(dt)
	if pay_left >= 0.0:
		pay_left -= dt
		if pay_left <= 0.0:
			_payday()
	_job_step(dt)
	_moods(dt)
	_buzz(dt)
	for n in naming.duplicate():      # 等名字的时候人没了
		if not can_name(n.cid):
			_named(n)
	stage_t += dt
	_next_stage()
	_surface()
	_war(dt)


## 用自己的地点：人在、东西够，就一直干下去。
## 招他当特工的价（第二次说服）。只有归了你、有底子、还是人手的人才有；别的卡是 0
func recruit_price(cid: int) -> int:
	var c: Dictionary = cards[cid]
	return points(cid) + Defs.RECRUIT_EXTRA if c.type == "person" and c.own and c.has("able") and c.has("staff") else 0


## 答应受训的那一刻：他从头学起，只留擅长的那一样，1 点（作者 2026-12-30：招来的不该比开局的特工强）。学费和时间也就按 1 点算
func _enlist(who: int) -> void:
	cards[who].icons = {best_icon(who): Defs.RECRUIT_START}
	cards[who].train = Defs.TRAIN_TIME * points(who)


## 有底子的人归你的那一刻：有的当场答应受训，有的还要再说服一次（RECRUIT_TWICE）。
## 引导里的人是定好的：说服一次就答应（作者 2026-12-30：“教程里这个人只要说服一次就可以了”）
func _agree(who: int) -> void:
	if not cards[who].has("able") or not cards[who].has("staff"):
		return
	if not guided() and _roll() < Defs.RECRUIT_TWICE:
		say(Loc.msg("log.coax", [cards[who].name]), who)
		return
	cards[who].erase("staff")
	_enlist(who)
	_count("recruited")
	say(Loc.msg("log.recruited", [cards[who].name]), who)


## 第二次说服，这一摞一共几点：要有一名特工在场；动武不算
func coaxed(who: int, crew: Array) -> int:
	return power(who, crew)[0] if crew.any(func(c): return my_people().has(c) and not cards[c].has("train")) else 0


## 第二次说服：和第 3 句一样凑点，只是对象是你自己的人手。要有一名特工在场；够了，他就不再是人手，可以送去受训
func _try_recruit(sid: int, dt: float) -> void:
	var s: Dictionary = stacks[sid]
	var who: int = s.cards[0]
	var crew: Array = s.cards.slice(1)
	var need := recruit_price(who)
	if coaxed(who, crew) < need:
		s.progress = 0.0
		return
	_on(s, "recruit")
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
	var was := _by(say(Loc.msg("log.recruited", [cards[who].name]), who))
	_note(Loc.msg("log.d.by", [_list(crew.filter(func(c): return cards[c].type == "person"))]))
	if not spent.is_empty():
		_note(Loc.msg("log.d.spent", [_list(spent)]))
	_use(spent, at)
	s.progress = 0.0
	cards[who].erase("staff")
	_enlist(who)
	_count("recruited")
	_fx("link", at, at, "")
	_home(stacks[sid].cards.slice(1).filter(func(c): return cards.has(c)))
	_end(was)


## 这一摞是不是在受训：安全屋上，一个新人、一名带教的特工、够数的学费。是就返回那个新人
## 拿在手里的不算（不往下走）；held = true 时照样认，给画面画停着的那一条
func training(sid: int, held := false) -> int:
	var s: Array = stacks[sid].cards
	if not Defs.TRAINS.has(cards[s[0]].does) or (stacks[sid].holder != 0 and not held):
		return -1
	var new_: Array = s.filter(func(c): return cards[c].has("train"))
	if new_.size() != 1 or not s.any(func(c): return cards[c].type == "person" and not cards[c].has("train") and not cards[c].has("staff")):
		return -1
	return new_[0] if s.filter(func(c): return cards[c].type == "cash" and not cards[c].has("marked") and not locked(c)).size() >= points(new_[0]) else -1


const SIDE := ["lay", "wash", "ransom"]      # 不占普通读条、自己记时间的几种


## 这一摞在做 what。读条跟着做的事走：换了一件事才从头读；挪地方、添减用不上的卡，都接着读
func _on(s: Dictionary, what: String) -> void:
	if s.get("doing", what) != what:
		s.progress = 0.0
	s.doing = what


## 自己的地点上活干到一半，素材（学费）被拿走了、人还在：停着等，补上接着读
func _waiting(s: Dictionary) -> bool:
	var b: Dictionary = cards[s.cards[0]]
	return b.own and b.type == "place" and (s.has("learn") or str(s.get("doing", "")).begins_with(b.does + "|")) \
		and recipe(b.stack).is_empty() and s.cards.slice(1).any(func(c): return cards[c].type == "person")


## 这一摞眼下在读的条，各走到几成；没在读就是空的。画面只认这一处：以后加新的读条，也要在这里交出来。
## 多半只有一条；蛰伏的人顺手洗钱、兑换点一边卖一边洗、黑市一边卖一边谈赎金，是两件事同时走，各一条
func bars(sid: int) -> Array:
	var s: Dictionary = stacks[sid]
	var out: Array = []
	var who := training(sid, true)
	if who != -1:
		out.append(1.0 - cards[who].train / (Defs.TRAIN_TIME * points(who)))
	elif s.progress > 0.0 or job_at(sid) != "":
		out.append(s.progress)
	for k in SIDE:
		if s.has(k):
			out.append(s[k])
	return out


func job_at(sid: int) -> String:
	var s: Array = stacks[sid].cards
	var b: Dictionary = cards[s[0]]
	var row := recipe(sid)
	if row.is_empty():
		return ""
	if hunts.values().any(func(x): return x.tied == s[0]):
		return ""      # 被人盯上的地点瘫痪：查完之前不干活
	if row.out == "point" and s.slice(1).any(func(c): return cards[c].type == "person" and points(c) >= mini(Defs.DRILL_MAX, level_cap())):
		return ""      # 练到头了
	if b.does == "otc" and s.any(func(c): return cards[c].get("method", "") == "trade"):
		return ""      # 带着炒币：不卖，在这儿炒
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
	var fee: Array = s.cards.filter(func(c): return cards[c].type == "cash" and not cards[c].has("marked") and not locked(c))
	if who.is_empty() or cards.values().any(func(c): return c.own and c.get("method", "") == row.method):
		if s.has("learn"):
			s.erase("learn")
			s.progress = 0.0
		return false
	if fee.size() < int(row.cash):
		return false
	_on(s, "learn")
	s.learn = float(s.get("learn", 0.0)) + dt / float(row.time)
	s.progress = s.learn
	if s.learn >= 1.0:
		s.erase("learn")
		s.progress = 0.0
		var at := card_center(b)
		var was := _by(say(Loc.msg("log.learned", ["@method.%s.name" % row.method]), b))
		_note(Loc.msg("log.d.by", [_list(who)]))
		if int(row.cash) > 0:
			_note(Loc.msg("log.d.spent", [_list(fee.slice(0, int(row.cash)))]))
		_use(fee.slice(0, int(row.cash)), at)
		_home(who)
		_give_method(row.method, at)
		_count("learned")
		_deed("learn", at)
		_end(was)
	return true


func _work(sid: int, dt: float) -> void:
	var does := job_at(sid)
	var s: Dictionary = stacks[sid]
	if s.has("rest") and not s.cards.has(s.rest):
		s.erase("rest")
	if does == "":
		if not _waiting(s):
			s.progress = 0.0
		return
	var row := recipe(sid)
	var needs: Dictionary = row.needs
	var tag := _tag(does, row)
	_on(s, tag)      # 补了一样，改做别的：从头来
	var hands_: Array = s.cards.filter(func(c): return cards[c].type == "person")
	var who: int = hands_[0] if not hands_.is_empty() else -1      # 黑市不用人：东西拖上去就卖
	s.progress += dt / float(row.time) * (Defs.STIM_SPEED if who != -1 and boosted(who, "stim") else 1.0)
	if s.progress < 1.0:
		return
	var base: int = s.cards[0]
	var at := card_center(base)
	var here: String = cards[base].name
	var entry := say("", base)      # 这一趟做成了什么：做完才知道怎么说
	var was := _by(entry)
	# 要的东西用掉（人会回来，第 4 句），出它写着的那一样
	var spent: Array = []
	for k in needs:
		if k != "person":
			spent.append_array(_pay_in(s.cards.slice(1), k, int(needs[k])))
	var worth_ := 1      # 卖掉的东西值几张（Defs.WORTH）
	for c in spent:
		if cards[c].type == "item" and row.out == "cash":
			if Defs.SWING.has(cards[c].sub) and not cards[base].has("asks"):      # 行情不定：这一件卖几张，卖的时候才知道
				worth_ = maxi(worth_, rng.randi_range(int(Defs.SWING[cards[c].sub][0]), int(Defs.SWING[cards[c].sub][1])))
			else:
				worth_ = maxi(worth_, int(Defs.WORTH.get(cards[c].sub, 1)))
			if Defs.ILLICIT.has(cards[c].sub) and ["market", "order"].has(does):      # 在黑市卖了一件违禁品
				_vice(at)
		elif Defs.CHEM_OF.has(cards[c].sub) and does in ["lab", "pharmacy"]:
			_deed("lab" if does == "lab" else "heal", at)
	var pts := 0      # 拿来加工的那件几点
	var part := -1
	var mat := ""
	for c in spent:
		if basic(c):
			part = c
			pts = worth(c)
		elif cards[c].type == "goods":
			mat = cards[c].mat
	if row.out == "better":      # 加工：还是那一件，多几点
		spent.erase(part)
	var used_: String = _list(spent)
	if who != -1 and row.out != "point":
		_note(Loc.msg("log.d.by", [_list([who])]))
	if not spent.is_empty() and row.out != "cash":      # 卖掉的东西写在那一句里
		_note(Loc.msg("log.d.spent", [used_]))
	_use(spent, at)
	var id0 := next_id
	var n := int(row.get("n", 1))
	match str(row.out):
		"point":      # 练出来的是他身上的一点
			if who != -1:
				cards[who].icons[best_icon(who)] += 1
				_count("drilled")
				_fx("link", card_center(who), card_center(who), "")
		"goods":
			_give("goods", n, at, str(row.get("mat", mat)))
		"cash":
			if cards[base].has("asks"):
				worth_ = int(cards[base].pays)
			elif does == "market" and boosted(base, "ticker") and needs.has("item"):      # 行情只抬东西的价，不抬素材的
				worth_ += 1
			_count("$sale", n + worth_ - 1)
			_give("cash", n + worth_ - 1, at)
			if worth_ > 1:
				_count("sold_dear")
		"better":
			cards[part].worth = mini(Defs.CRAFT_CAP, pts + int(row.add))
			cards[part].done = true
			_home([part])
			_fx("link", card_center(part), card_center(part), "")
			_deed("make", at, "better." + does)
		"thing":
			_count("made_" + str(row.key))
			_give_thing(str(row.key), n, at)
			if row.key != "fake":
				_deed("make", at, str(row.key))
		_:
			var look: Dictionary = {"name": "@made." + does, "sub": row.made} if row.has("made") else {}      # 这处设施出的东西有自己的名字
			if row.has("add"):
				look.merge({"worth": mini(Defs.CRAFT_CAP, pts + int(row.add)), "done": true})
			_give("item", n, at, str(row.icon), look)
			_deed("make", at, "%s.%s" % [does, row.icon])
	var made: Array = _fresh(id0)
	match str(row.out):
		"point":
			if who != -1:
				_reword(entry, Loc.msg("log.work.drill", [called(who), here, "@icon." + best_icon(who), int(cards[who].icons[best_icon(who)])]))
		"cash":
			_reword(entry, Loc.msg("log.work.sold", [here, used_, made.size()]))
		"better":
			_reword(entry, Loc.msg("log.work.better", [here, cards[part].name, int(cards[part].worth)]))
		"goods":
			_reword(entry, Loc.msg("log.work.goods", [here, _list(made)]))
		_:
			_reword(entry, Loc.msg("log.work.made", [here, _list(made)]))
	_end(was)
	if (cards[base].does.begins_with("shop_") or Defs.WORKS[does].has("any")) and (row.has("icon") or row.has("key")):      # 换现金的那几行没有做出来的东西，不记
		tried[tag] = {"needs": needs, "name": "@item." + str(row.icon) if row.has("icon") else "@thing." + str(row.key)}
	_count(does)
	if cards.has(base) and cards[base].type == "place" and not ["market", "order"].has(does):
		_count("worked")
		if does.begins_with("shop_"):
			_count("crafted")      # 车间把素材做成了东西：引导的第四段等的就是这一下
	if cards.has(base) and cards[base].has("asks"):      # 收到了：单子撤掉
		_home(stacks[sid].cards.slice(1))
		_remove_card(base)
	if stacks.has(sid):
		stacks[sid].progress = 0.0
		var left: Array = stacks[sid].cards.slice(1).filter(func(c): return cards[c].type != "person" and Defs.MATS.keys().any(func(m): return int(carries(c).get(m, 0)) > 0))
		if left.size() == 1:      # 只剩一份：留着，不接着做成便宜的
			stacks[sid].rest = left[0]


## 这几张卡里拿哪几张去顶 n 份 k。被追踪的现金先花，血浆、器官后用
func _pay_in(crew: Array, k: String, n: int) -> Array:
	var pool: Array = crew.filter(func(c): return cards[c].type != "person" and int(carries(c).get(k, 0)) > 0)
	pool = pool.filter(func(c): return cards[c].has("marked") or cards[c].type == "goods") + pool.filter(func(c): return not (cards[c].has("marked") or cards[c].type == "goods"))
	var out: Array = []
	var got_ := 0
	for c in pool:
		if got_ < n:
			out.append(c)
			got_ += int(carries(c)[k])
	for c in out.duplicate():      # 一张顶几份的（血浆、器官）凑进来以后多了：前面那几张就不用了，不白扣
		if got_ - int(carries(c)[k]) >= n:
			out.erase(c)
			got_ -= int(carries(c)[k])
	return out


## 做出来的有名字的东西到你手里
func _give_thing(key: String, n: int, near: Vector2) -> void:
	var fresh: Array = []
	for i in n:
		fresh.append(_pay_card({"what": "thing", "key": key}))
		cards[fresh[-1]].own = true
	if key != "fake":
		_count("+item", n)
	_stow(fresh, near)


## 放上去管一阵的东西，一点点过去。加密芯片等清查（_payday）
func _wear(dt: float) -> void:
	for j in jams.duplicate():
		j.left -= dt
		if j.left <= 0.0:
			jams.erase(j)
			say("@log.jam_off")
	for c in cards:
		if not cards[c].has("boosts"):
			continue
		var on: Dictionary = cards[c].boosts
		for k in on.keys():
			if k != "chip":
				on[k] -= dt
				if on[k] <= 0.0:
					on.erase(k)
					if cards[c].own:
						say(Loc.msg("log.boost_off", [called(c), "@thing." + str(k)]), c)
		if on.is_empty():
			cards[c].erase("boosts")


## 假钞叠在一家不法组织上：一张换一张普通现金
func _fence(sid: int, dt: float) -> void:
	var s: Dictionary = stacks[sid]
	_on(s, "fence")
	s.progress += dt / Defs.FAKE_TIME
	if s.progress < 1.0:
		return
	s.progress = 0.0
	var at := card_center(s.cards[0])
	_use([s.cards[1]], at)
	_count("$fake")
	_give("cash", 1, at)
	_end(_by(say(Loc.msg("log.fenced", [cards[s.cards[0]].name]), s.cards[0])))


# ---------------------------------------------------------------- 筹建

## 升到第 tier 级要什么：{属性 -> 几点}。要哪几种是随机的
func _hq_need(tier: int) -> Dictionary:
	var pool: Array = Defs.ICONS.keys().filter(func(k): return tier > 1 or k != "force")
	var out := {}
	if tier == 1:      # 第一级是引导的终点：要哪两种是定好的
		for k in Defs.HQ_FIRST:
			out[k] = Defs.HQ_PTS
		return out
	for i in mini(tier + Defs.HQ_KINDS, pool.size()):
		out[pool.pop_at(rng.randi_range(0, pool.size() - 1))] = Defs.HQ_PTS + Defs.HQ_PTS_MORE * (tier - 1)
	out.cash = Defs.HQ_CASH * (tier - 1)      # 第二级起还要现金
	return out


## 这张卡喂不喂得进筹建：它带的那种属性还没凑够；要现金的，现金也收（被追踪的也收）。方法、名声、氛围、没有属性的东西不收
func stores(b: int, cid: int) -> bool:
	return _feeds(b, cid) != ""


## 这张卡喂进筹建，顶的是它要的哪一样；喂不进就是 ""。素材、名声、虚拟货币只在它写明了要的时候收
func _feeds(b: int, cid: int) -> String:
	var c: Dictionary = cards[cid]
	var lack := lacks(b)
	if not c.own or locked(cid):
		return ""
	if c.type == "cash":
		return "cash" if c.sub != Defs.FAKE and lack.has("cash") else ""
	if c.type == "goods":
		return "goods" if lack.has("goods") else ""
	if c.has("fame"):
		return str(c.fame) if lack.has(str(c.fame)) else ""
	if _raw(cid).has("coin") and lack.has("coin"):
		return "coin"
	return str(c.icon) if c.type == "item" and not stays(cid) and not c.has("left") and lack.has(c.icon) else ""


## 黑市扩建到了第几级（从 1 起）
func shop_tier() -> int:
	return mini(Defs.SHOP_TIERS.size(), 1 + int(tale.get("shop_up", 0)))


## 桌上出现扩建黑市的卡：货架开张、指挥所建成以后；一级接一级，到头就不出了
func _open_shop() -> void:
	if stage < Defs.OFFER_STAGE or not built() or shop_tier() >= Defs.SHOP_TIERS.size() or cards.values().any(func(c): return c.has("shop")):
		return
	var cid := _new_card("place", "@project.shop")
	cards[cid].merge({"own": true, "does": "project", "sub": Defs.PROJECT.sub, "put": {}, "need": Defs.SHOP_TIERS[shop_tier()].need.duplicate(), "shop": shop_tier() + 1}, true)
	_add_to_stack(cid, _new_stack(_seen_spot()))
	_fx_cards("out", [cid], Defs.MARKET_POS + zones[1])


## 投满了：黑市升一级，货架当场换一批
func _shop_done(b: int) -> void:
	var at := card_center(b)
	_home(stacks[cards[b].stack].cards.slice(1))
	_remove_card(b)
	_count("shop_up")
	var row: Dictionary = Defs.SHOP_TIERS[shop_tier() - 1]
	_fx("level", Defs.MARKET_POS + zones[1], Defs.MARKET_POS + zones[1], "")
	say(Loc.msg("log.shop_up", [shop_tier(), int(row.offers), int(row.orders)]))
	_give_mood(Defs.SHOP_MOOD, at)
	_stock()


## 桌上那张筹建（或扩建）还差什么；没有这张卡，或者已经够了，就是 {}
func _lack() -> Dictionary:
	var b := project()
	return lacks(b) if b != -1 else {}


## 筹建还差什么：{属性 -> 几点}
func lacks(b: int) -> Dictionary:
	var out := {}
	for k in cards[b].need:
		if int(cards[b].put.get(k, 0)) < int(cards[b].need[k]):
			out[k] = int(cards[b].need[k]) - int(cards[b].put.get(k, 0))
	return out


## 桌上指挥所的那张筹建（或扩建）卡。没有就是 -1。花钱筹建别的东西的卡不算
func project() -> int:
	for c in cards:
		if cards[c].does == "project" and not cards[c].has("plan") and not cards[c].has("shop"):
			return c
	return -1


## 一张一张存进去；用不上的退回来
func _store(sid: int, dt: float) -> void:
	var s: Dictionary = stacks[sid]
	var b: int = s.cards[0]
	var due: Array = s.cards.slice(1).filter(func(c): return stores(b, c))
	if due.is_empty():
		s.progress = 0.0
		_home(s.cards.slice(1))
		return
	_on(s, "store")
	s.progress += dt / Defs.PROJECT.time
	if s.progress < 1.0:
		return
	s.progress = 0.0
	var c: int = due[0]
	var k := _feeds(b, c)
	cards[b].put[k] = int(cards[b].put.get(k, 0)) + (worth(c) if Defs.ICONS.has(k) else 1)
	_count("stored")
	if k == "cash":
		_count("$build")
	var was := _by(say(Loc.msg("log.stored", [cards[c].name, cards[b].name]), b))
	_use([c], card_center(b))
	if lacks(b).is_empty():
		if cards[b].has("plan"):
			_plan_done(b)
		elif cards[b].has("shop"):
			_shop_done(b)
		else:
			_establish(b)
	else:
		_note(Loc.msg("log.d.lack", [_pts(lacks(b))]))
	_end(was)


## 桌上出现筹建卡；建成以后是扩建，一级接一级
func _open_project() -> void:
	var cid := _new_card("place", "@project.more" if built() else "@project.name")
	cards[cid].merge({"own": true, "does": "project", "sub": Defs.PROJECT.sub, "put": {}, "need": _hq_need(hq_tier() + 1)}, true)
	_add_to_stack(cid, _new_stack(_seen_spot()))
	_fx_cards("out", [cid], card_center(card_of[hub]) if card_of.has(hub) else Defs.DESK)


## 凑齐了：事务所成了指挥所，或者指挥所升一级。喂了几点，它就带几点；等着归入的组织这时候归入
func _establish(b: int) -> void:
	var first := not built()
	var tier := hq_tier() + 1
	var has: Dictionary = {} if first else world.objs[hub].hq
	for k in cards[b].need:
		if k != "cash":      # 现金只是花掉，不算指挥所带的点数
			has[k] = maxi(int(has.get(k, 0)), int(cards[b].need[k]))
	world.objs[hub].hq = has
	world.objs[hub].tier = tier
	_home(stacks[cards[b].stack].cards.slice(1))
	var at := card_center(b)
	_remove_card(b)
	var oc: int = card_of[hub]
	if cards[oc].name == "@office.name":      # 你起过名字的，名字留着
		cards[oc].name = "@hq.name"
		world.objs[hub].name = "@hq.name"
	_count("built")
	_fx("link", at, card_center(oc), "")
	_fx("level", card_center(oc), card_center(oc), "")
	say("@log.built" if first else Loc.msg("log.grown_hq", [tier, org_cap()]), oc)
	_count("hq_" + str(tier))
	for p in my_people():      # 早就攒够经验、被上限压着的，这时候升
		_xp(p, 0)
	_found()
	_absorb(at)
	_open_project()
	_open_plans()


## 指挥所到了那一级，桌上多一张花钱筹建的卡：每样只出一次，手里已经有的不出
func _open_plans() -> void:
	for i in Defs.PLANS.size():
		var plan: Dictionary = Defs.PLANS[i]
		var row: Dictionary = plan.row
		if hq_tier() < int(plan.tier) or tale.get("plan_%d" % i, 0) > 0:
			continue
		if plan.has("has") and not cards.keys().any(func(c): return cards[c].own and carries(c).has(plan.has)):
			continue
		_count("plan_%d" % i)
		if cards.values().any(func(c): return c.own and ((row.has("method") and c.get("method", "") == row.method) or (row.has("does") and c.does == row.does))):
			continue
		var cid := _new_card("place", "@" + JSON.stringify(["+", "@project.plan", "@method.%s.name" % row.method if row.has("method") else "@site." + str(row.does)]))
		cards[cid].merge({"own": true, "does": "project", "sub": Defs.PROJECT.sub, "put": {}, "need": {"cash": int(plan.cash)}, "plan": i}, true)
		_add_to_stack(cid, _new_stack(_seen_spot()))
		_fx_cards("out", [cid], card_center(card_of[hub]) if card_of.has(hub) else Defs.DESK)


## 钱投满了：筹建的那一样到手，筹建卡撤掉
func _plan_done(b: int) -> void:
	var row: Dictionary = Defs.PLANS[int(cards[b].plan)].row
	var at := card_center(b)
	_home(stacks[cards[b].stack].cards.slice(1))
	_remove_card(b)
	var c := -1
	if row.has("method"):
		c = _give_method(row.method, at)
	else:
		c = _pay_card(row)
		cards[c].own = true
		_add_to_stack(c, _new_stack(_own_spot(cards[c].type, at)))
		_fx_cards("out", [c], at)
	_count("planned")
	_fx("level", card_center(c), card_center(c), "")
	say(Loc.msg("log.planned", [cards[c].name]), c)


# ---------------------------------------------------------------- 热点

## 手上有没有它要的：有，它才可能来
func buzz_ready(key: String) -> bool:
	var row: Dictionary = Defs.BUZZ[key]
	return stage >= int(row.get("from", Defs.BUZZ_STAGE)) and row.has.any(func(d): return d.keys().all(func(k): return _have(k) >= int(d[k])))


## 你有多少这一样：属性看最强的那名特工，现金、素材和东西看几张，site.X 看几处
func _have(k: String) -> int:
	if Defs.ICONS.has(k):
		return my_people().filter(func(p): return not cards[p].has("train")).reduce(func(n, p): return maxi(n, int(skills(p).get(k, 0))), 0)
	if k == "cash":
		return purse().size()
	return cards.values().filter(func(c): return c.own and (c.type == "goods" if k == "goods" else c.does == k.trim_prefix("site.") if k.begins_with("site.") else c.sub == k)).size()


## 这张卡当 k 用，顶几份
func _buzz_worth(cid: int, k: String) -> int:
	return int(carries(cid).get(k, 1 if cards[cid].sub == k else 0))


## 这张卡它收不收：你的特工，和用得掉的东西
func _buzz_takes(b: int, cid: int) -> bool:
	var c: Dictionary = cards[cid]
	if not c.own or not ["person", "cash", "goods", "item"].has(c.type):
		return false
	if c.type == "person" and (not my_people().has(cid) or c.has("train") or busy(cid)):
		return false
	if c.type == "item" and (stays(cid) or c.has("left") or [Defs.DOSE, Defs.BREAKER].has(c.sub)):      # 方法、名声、氛围，和只在一处算点的东西
		return false
	return Defs.BUZZ[cards[b].buzz].puts.any(func(p): return p.of.any(func(k): return _buzz_worth(cid, k) > 0))


## 每一样投到哪儿了：[{of 要哪几种, got 几份, need 要几份, used 算进去的是哪几张}]。人先算，东西补到够为止
func buzz_fill(b: int, crew: Array) -> Array:
	var sorted_: Array = crew.filter(func(c): return stays(c)) + crew.filter(func(c): return not stays(c))
	return Defs.BUZZ[cards[b].buzz].puts.map(func(p):
		var need: int = p.n[int(cards[b].big)]
		var best := {"of": p.of, "got": 0, "need": need, "used": []}
		for kinds in ([p.of] if p.has("mix") else p.of.map(func(k): return [k])):      # 只认同一种，不混着凑
			var got_ := 0
			var used := []
			for c in sorted_:
				var n: int = kinds.map(func(k): return _buzz_worth(c, k)).max()
				if n > 0 and got_ < need:
					got_ += n
					used.append(c)
			if got_ > best.got:
				best.got = mini(got_, need)
				best.used = used
		return best)


## 投到几成：一共投了多少 / 一共收多少。没有哪一样非投不可（作者 2026-12-31：“不是硬性限时的线要求，而是通过贡献的属性给奖励，给的越多，奖励就越好”）。
## 看点数的没有人带着去就是 0；loose = 连这个也不管
func buzz_share(b: int, crew: Array, loose := false) -> float:
	var fill := buzz_fill(b, crew)
	if not loose and _buzz_led(b) and not crew.any(func(c): return cards[c].type == "person"):
		return 0.0
	return fill.reduce(func(n, f): return n + f.got, 0) / float(fill.reduce(func(n, f): return n + f.need, 0))


## 看点数的，要有一名特工带着去
func _buzz_led(b: int) -> bool:
	return Defs.BUZZ[cards[b].buzz].puts.any(func(p): return p.of.any(func(k): return Defs.ICONS.has(k)))


## 卡面上这一样画哪个图标
func _buzz_pic(k: String) -> String:
	return Defs.ICONS[k].pic if Defs.ICONS.has(k) else "supplies" if k == "goods" else k


## 每一帧：桌上有一件就等它收场；没有就隔一阵看一次来不来
func _buzz(dt: float) -> void:
	if stage < Defs.BUZZ_STAGE or result != "":
		return
	for b in cards.keys():
		if cards[b].has("buzz"):
			cards[b].ends = maxf(0.0, cards[b].ends - dt)
			if cards[b].ends <= 0.0 and stacks[cards[b].stack].holder == 0:
				_close_buzz(b)
			return
	buzz_t -= dt
	if buzz_t > 0.0:
		return
	buzz_t = Defs.BUZZ_TRY
	var pool: Array = Defs.BUZZ.keys().filter(func(k): return not buzzed.has(k) and buzz_ready(k))
	if not pool.is_empty() and _roll() < Defs.BUZZ_ODDS:
		_open_buzz(pool[rng.randi_range(0, pool.size() - 1)])


## 桌上冒出一件热点
func _open_buzz(key: String) -> int:
	zones[3] = _buzz_place() - Defs.BUZZ_ZONE.position
	var b := _new_card("place", "@buzz.%s.name" % key)
	cards[b].merge({"own": true, "does": "buzz", "buzz": key, "big": built(), "ends": Defs.BUZZ_TIME}, true)
	buzzed[key] = true
	_make_way(3)
	_add_to_stack(b, _new_stack(Defs.BUZZ_POS + zones[3]))
	_fx("buzz", card_center(b), card_center(b), key)
	_count("buzz")
	say(Loc.msg("log.buzz", [cards[b].name]), b)
	return b


## 收场：没有输赢，投到几成就给几成的奖励，投满给最好的。算进去的用掉，人和多出来的回来
func _close_buzz(b: int) -> void:
	var was := cause
	_close_buzz_(b)
	_end(was)


func _close_buzz_(b: int) -> void:
	buzz_t = Defs.BUZZ_GAP
	var key: String = cards[b].buzz
	var crew: Array = stacks[cards[b].stack].cards.slice(1)
	var share := buzz_share(b, crew)
	if share <= 0.0:      # 没人理它：散了，什么都不少
		_home(crew)
		say(Loc.msg("log.buzz_over", [cards[b].name]))
		_remove_card(b)
		return
	var won: bool = share >= 1.0      # 投满了：说的话、给的东西都是最好的那一档
	var at := card_center(b)
	var fill := buzz_fill(b, crew)
	var spent: Array = []
	for f in fill:
		spent.append_array(f.used.filter(func(c): return not stays(c) and not spent.has(c)))
	_count("buzz_spent", spent.size())
	_head("@log.buzz.%s.won" % key if won else Loc.msg("log.buzz_part", [cards[b].name]))
	if not spent.is_empty():
		_note(Loc.msg("log.d.spent", [_list(spent)]))
	_use(spent, at)
	_home(stacks[cards[b].stack].cards.slice(1))
	_count("buzz_won" if won else "buzz_part")
	_count(("buzz_won_" if won else "buzz_part_") + key)
	_act("boom", b, at)
	var big: bool = cards[b].big
	_remove_card(b)
	for row in Defs.BUZZ[key].wins:
		_buzz_pay(row, fill, big, at, share)
	if won and Defs.BUZZ[key].has("mood"):      # 投满了，事情传开：另落一份氛围
		_give_mood(str(Defs.BUZZ[key].mood), at)


## 给一行：有数的按投到几成给；给不了半件的（一件东西、一个人、一份氛围），投满才给，没投满换成几张现金
func _buzz_pay(row: Dictionary, fill: Array, big: bool, at: Vector2, share := 1.0) -> void:
	if row.has("odds") and (share < 1.0 or _roll() >= float(row.odds)):
		return
	var n: int = row.n[int(big)] if row.has("n") else 1
	var things: bool = not ["cash", "times"].has(str(row.what))
	if share < 1.0 and (["one", "mood"].has(str(row.what)) or (things and int(n * share) < 1)):      # 凑不出一整件：换成现金
		row = {"what": "cash"}
		n = roundi(Defs.BUZZ_PART * share)
	elif row.what == "times":
		n = roundi(int(fill[row.by].got) * int(row.x) * share)
	else:
		n = int(n * share) if things else roundi(n * share)
	n = maxi(1, n)
	match str(row.what):
		"one":
			_buzz_pay(row.of[rng.randi_range(0, row.of.size() - 1)], fill, big, at)
		"mood":
			_give_mood(str(row.key), at)
		"cash", "times":
			_count("$buzz", n)
			_give("cash", n, at)
			_note(Loc.msg("log.d.gain", [_amount("@icon.cash", n)]))
		_:
			var fresh: Array = range(n).map(func(_i): return _pay_card(row))
			for c in fresh:
				cards[c].own = true
			_count("+item", n)
			_note(Loc.msg("log.d.gain", [_list(fresh)]))
			_stow(fresh, at)


## 赢：对手的主张露了面，它下面的每一家也都归你了。没露面不算：主线要走到建立自己的主张（作者 2027-01-01）
func _won() -> void:
	if result == "" and built() and at_war() and owned(world.faction):
		result = "win"
		links.clear()
		say("@log.won")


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
	if maxi(pw[0], pw[1]) < need:      # 叠是接触：点数不够，什么都不发生。要查，从远处拉线
		s.progress = 0.0
		return
	var way := method_for(target, s.cards.slice(1))
	_on(s, "take|%s|%s" % ["" if way == -1 else str(cards[way].method), blasting(target, s.cards.slice(1))])      # 换了一种对付法：从头来
	s.progress += dt / Defs.TAKE_TIME
	if s.progress < 1.0:
		return
	s.progress = 0.0
	if cards[target].has("offer"):      # 黑市的货：付够了就是买下
		_buy(sid)
		return
	var red_ok := clean < need      # 干净的够就不动红边
	# 人先出力，东西和现金补到够为止
	var left := need
	var used: Array = []            # 出了力的 [卡, 图标, 动没动红边]
	for people in [true, false]:
		for r in rows:
			if stays(r[0]) != people or (left <= 0 and not people and not (cards[r[0]].sub == Defs.BOMB and r[2] > 0)):      # 带了炸药就是要炸：一定用掉
				continue
			var pts: int = r[1] if not red_ok else r[2] + (r[1] if cards[r[0]].type == "cash" else 0)
			if pts <= 0:
				continue
			left -= pts
			used.append([r[0], r[3], red_ok and r[2] > 0])
	_win(target, need, used)


func _win(target: int, need: int, used: Array) -> void:
	var was := cause
	_win_(target, need, used)
	_end(was)


func _win_(target: int, need: int, used: Array) -> void:
	var at := card_center(target)
	var c: Dictionary = cards[target]
	var hunter: bool = hunts.has(target)
	var org: int = int(hunts[target].org) if hunter else org_of(c.obj)
	var freed: int = int(hunts[target].tied) if hunter and hunts[target].hold else -1      # 他手里扣着的人
	var crew: Array = stacks[c.stack].cards.slice(1).filter(func(id): return id != freed)
	var leaves: bool = hunter and method_for(target, crew) == -1      # 来查你的人是职业的：不带方法（说服、设局、花钱），只是让他走，不归你
	if hunter and not leaves:      # 落在你手里了：不会再回来
		world.objs[c.obj].slain = true
	if hunter and world.objs[c.obj].get("able", false):      # 绑来的来人里有底子的，也能送去安全屋策反
		c.able = true
	var people: Array = crew.filter(func(id): return cards[id].type == "person")
	var entry := say("", target)      # 这一回是怎么得手的，到下面才知道；先占一条，后面的事都记在它下面
	cause = entry
	if not leaves:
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
	var blast: bool = not red.is_empty() and blasting(target, crew)      # 炸药：炸掉，不归你
	if blast:
		how = "blast"
	var bait := -1
	var veiled := false      # 放了烟幕弹：不知道是谁干的
	if not red.is_empty():
		var hot: Array = red.filter(func(u): return cards[u[0]].type == "person")
		bait = hot[0][0] if not hot.is_empty() else people[0]
		if c.type == "place" and not blast:      # 强夺来的地方，他们会来夺回去；放了烟幕弹，就不知道是谁夺的
			bait = target
			var smoke: Array = crew.filter(func(id): return cards[id].sub == Defs.SMOKE)
			if not smoke.is_empty():
				_use([smoke[0]], at)
				crew.erase(smoke[0])
				_count("smoked")
				_note("@log.d.unseen")
				bait = -1
				veiled = true
		_count("red")
	# 拿走警戒的卡，带头的人暴露。这一摞里有人和它有线相连：从里面拿的，没人发觉
	if watched(target) and not veiled and not people.is_empty() and not people.any(func(id): return tied(id, target)):
		_count("alarm")
		if _touch_watched(people[0], target) and bait == people[0]:      # 同一回不算两次
			bait = -1
		used = used.filter(func(u): return cards.has(u[0]))
		crew = crew.filter(func(id): return cards.has(id))      # 手机、破解器、假护照这时候可能已经用掉了
	# 带着方法，就是方法说的那件事：扣着（绑架）或者没了（暗杀、狙击）。不带方法，对人动不了武
	var arms: Array = crew.filter(func(id): return cards[id].type == "item" and int(carries(id).get("force", 0)) > 0 and not idle_dose(id, target, crew))
	var odds: float = 0.0 if arms.any(func(id): return Defs.QUIET.has(cards[id].sub)) else float(Defs.LOUD.weapon if not arms.is_empty() else Defs.LOUD.bare)
	var fate := ""
	var mc := method_for(target, crew) if target != stranger else -1
	if mc != -1:      # 来人也一样：没有例外
		var d: Dictionary = Defs.METHODS[cards[mc].method]
		fate = "kill" if d.result == "gone" else "abduct"
		how = fate
		odds = 0.0 if arms.any(func(id): return Defs.QUIET.has(cards[id].sub)) else loud(mc)
		_count("method_" + str(cards[mc].method))
		if int(cards[mc].rank) < Defs.METHOD_MAX and need >= int(cards[mc].rank) * Defs.METHOD_GROW:      # 办成一件比它强的事，方法也长一级
			cards[mc].rank += 1
			_count("method_grown")
			_deed("refine", at)
			_fx("link", card_center(mc), card_center(mc), "")
	# 4 东西和现金用掉，人回去
	var spent_: Array = used.filter(func(u): return not stays(u[0])).map(func(u): return u[0])
	if not people.is_empty():
		_note(Loc.msg("log.d.by", [_list(people)]))
	if not spent_.is_empty():
		_note(Loc.msg("log.d.spent", [_list(spent_)]))
	_use(spent_, at)
	if leaves:
		_reword(entry, Loc.msg("log.paid_off" if how.begins_with("cash") else "log.sent_off", [c.name]))
		_count("sent_off")
		if how.begins_with("talk"):      # 说服走的才算感召；花钱、设局不算
			_deed("spare", at)
		if freed != -1:      # 赎回来的
			_deed("rescue", at)
		_fx("link", at, at, "")
		_call_off(target)
		return
	hunts.erase(target)
	c.own = true
	c.level = 0
	got[c.obj] = true
	held.erase(c.obj)
	_reword(entry, Loc.msg("log.took." + how, [c.name]))
	if freed != -1:      # 被扣走的自己人带回来了
		_deed("rescue", at)
	if freed != -1 and cards.has(freed):
		_free(freed)
	_home(crew.filter(func(id): return cards.has(id)))
	for h in hunts.keys():      # 派他来的人归你了：他收手
		if hunts.has(h) and int(hunts[h].boss) == c.obj:
			say(Loc.msg("log.stood_down", [c.name, cards[h].name]), target)
			_count("stood_down")
			_call_off(h)
	var known: Array = world.adj[c.obj].duplicate() if target != stranger else []      # 归你了，就什么都不瞒你（接头不算：他什么都没来得及说）
	if Defs.ACCOUNTS.has(c.sub):
		for eid in known:
			_learn(eid)
		var cash := worth(target)
		var off: bool = c.sub == Defs.OFFSHORE
		_drop_card(target)
		if off:      # 离岸账户：多，但是被追踪的
			_give_marked(cash * Defs.OFFSHORE_TIMES, at)
			_note(Loc.msg("log.d.gain", [_amount("@card.marked", cash * Defs.OFFSHORE_TIMES)]))
		else:
			_count("$account", cash)
			_give("cash", cash, at)
			_note(Loc.msg("log.d.gain", [_amount("@icon.cash", cash)]))
	elif c.type == "item" and Defs.VAULTS.has(c.sub):      # 金库：里面的金条到手，越难开的越多
		for eid in known:
			_learn(eid)
		var bars: int = maxi(1, int(ceil(worth(target) / 3.0)))
		_drop_card(target)
		_count("vaults")
		_count("+bars", bars)
		for i in bars:
			var bc: int = _pay_card(Defs.BAR)
			cards[bc].own = true
			if i == 0:
				_note(Loc.msg("log.d.gain", [_amount(str(cards[bc].name), bars)]))
			_stow([bc], at)
			_fx("link", at, card_center(bc), "")
	elif blast:
		_blast(target, org, at)
	else:
		_to(c.stack, _own_spot(c.type, at))
		if fate != "":      # 绑来的人不是你的人：扣在你手里。有底子的可以送去安全屋策反
			c.erase("staff")
			c.captive = true
			_count("abducted" if fate == "abduct" else "killed_theirs")
			if fate == "abduct":
				_note("@log.d.captive")
			if c.has("able"):
				_enlist(target)
		elif c.has("staff") and c.has("able"):      # 有底子的留在外面：有的当场答应，有的还要再说服一次
			_agree(target)
		elif c.has("staff") and hub != -1 and card_of.has(hub):      # 普通人手：进事务所
			boxed[target] = hub
			_fx_cards("in", [target], card_center(card_of[hub]))
			_note(Loc.msg("log.d.boxed", [world.objs[hub].name]))
		for eid in known:
			_learn(eid)
		if c.type == "place" and c.does == Defs.LINE_DROP and c.obj != -1 and not world.objs[c.obj].get("lined", false):      # 情报类的地点：里面留着一条专线
			world.objs[c.obj].lined = true
			var wire: int = _pay_card({"what": "thing", "key": "line"})
			cards[wire].own = true
			_stow([wire], at)
			_fx("link", at, card_center(wire), "")
			_count("lines")
			_note(Loc.msg("log.d.gain", [str(cards[wire].name)]))
		if c.type == "person":      # 他是你的人了：他来往的那些人是哪家的，他也说得出（作者 2026-12-27：招募了他，他应该把他知道的都告诉我）
			for eid in known:
				if world.edges[eid].rel == "contact":
					for e2 in world.adj[Gen.other(world.edges[eid], c.obj)].duplicate():
						if world.edges[e2].rel == "works":
							_learn(e2)
	if fate == "abduct":
		_act("abduct", target, at)
	elif fate == "" and c.type == "place" and not red.is_empty() and not blast:
		_act("raid", target, at)
	elif fate == "" and not blast:
		_fx("link", at, at, "")
	if org != -1 and owned(org) and not (card_of.has(org) and cards[card_of[org]].own):
		if org == hub:      # 事务所自己不占名额
			_claim(org, at)
		_absorb(at)
		if not got.has(org):      # 名额满了：卡摆出来，等扩建
			_count("org_waits")
			if not card_of.has(org):
				_put(org, at)
			say(Loc.msg("log.org_full", [world.objs[org].name, my_orgs().size(), org_cap()]), card_of[org])
		for h in hunts.keys():
			if hunts.has(h) and hunts[h].org == org:      # 他们没有人可派了
				say(Loc.msg("log.org_off", [world.objs[org].name, cards[h].name]))
				_call_off(h)
	if bait != -1 and (c.type != "place" or blast):      # 动武暴不暴露，看用的办法：静的不暴露，普通武器和空手各有机会；强夺地方，地方必定暴露
		if _roll() >= odds:
			_note("@log.d.unseen")
			bait = -1
	if bait != -1 and org != -1 and not owned(org):
		_expose(bait, org, crew)
	if fate == "kill" and cards.has(target):      # 人没了：那个位置空出来（算拿掉了），卡从桌上消失
		if hunter:
			_spoils(target, at)
		_act("kill", target, at)
		_drop_card(target)


## 炸掉别人的一处地点：那个位置空出来（算拿掉了），在那儿出没的人可能一起死，你得一张恶名
func _blast(target: int, org: int, at: Vector2) -> void:
	_count("bombed")
	_act("blast", target, at)
	var odds: float = Defs.BLAST_KILL[int(world.objs[org].level)] if org != -1 else 0.0
	for eid in world.adj[cards[target].obj].duplicate():
		var e: Dictionary = world.edges[eid]
		var who: int = Gen.other(e, cards[target].obj)
		if e.rel != "at" or got.has(who) or gone.has(who) or _roll() >= odds:
			continue
		got[who] = true
		gone[who] = true
		_count("blast_killed")
		say(Loc.msg("log.blast_dead", [world.objs[who].name]), card_of.get(who, -1))
		for h in hunts.keys():
			if hunts.has(h) and int(hunts[h].boss) == who:
				_call_off(h)
		if card_of.has(who):
			var cid: int = card_of[who]
			_unfold(org)
			_home(stacks[cards[cid].stack].cards.slice(1))
			_act("kill", cid, card_center(cid))
			_drop_card(cid)
	_drop_card(target)
	if stage >= Defs.MOOD_STAGE:
		_give_mood("cold", at)


## 人（和没用上的东西）回到拿起来之前的地方。从同一处拿来的同种卡，在那儿叠回一摞，不飞去别的摞
func _home(crew: Array) -> void:
	var left := crew.duplicate()
	while not left.is_empty():
		var cid: int = left[0]
		var h: Vector2 = cards[cid].home
		var pile: Array = left.filter(func(c): return c == cid or (cards[c].home == h and _alike(c, cid)))
		for c in pile:
			left.erase(c)
			var old: int = cards[c].stack
			stacks[old].cards.erase(c)
			if stacks[old].cards.is_empty():
				stacks.erase(old)
		var n := pile.size()
		var sid := _new_stack(h if _yours(h) and not _blocked(h, n) else _desk_near(h, n))
		for c in pile:
			_add_to_stack(c, sid)


# ---------------------------------------------------------------- 规则 6、7：线和来的人

func _rope(org: int, who: int) -> void:
	_expose(who, org)


## 警戒的卡：别人的、带标记的。WATCH_STAGE 以后才算数，之前不画也不咬人
func watched(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	return stage >= Defs.WATCH_STAGE and not c.own and c.obj != -1 and world.objs[c.obj].get("watch", false)


## 这张方法卡现在有多大机会让带它的人暴露：每高一级降一档，到顶不暴露
func loud(mc: int) -> float:
	return float(Defs.METHODS[cards[mc].method].loud) * float(Defs.METHOD_MAX - int(cards[mc].rank)) / float(Defs.METHOD_MAX - 1)


## 清洗：你自己的一个人或一处地点没了，查到它的线断在这儿。不暴露：这本身就是代价
func _purge(target: int, sold := false, quiet := false, act := "purge") -> void:
	var was := cause
	_purge_(target, sold, quiet, act)
	_end(was)


func _purge_(target: int, sold: bool, quiet: bool, act: String) -> void:
	var at := card_center(target)
	if sold and cards[target].type == "org":
		_sell_org(target, at)
		return
	if not quiet and not sold and cards[target].own and ["person", "place"].has(cards[target].type):      # 除掉自己人、毁掉自己的地方：冷酷
		_deed("purge", at)
	if not quiet:
		_count("offloaded" if sold else "purged")
		_head(Loc.msg("log.offloaded" if sold else "log.purged", [cards[target].name]))
	if sold:      # 脱手：换回现金
		_count("$offload", resale(target))
		_give("cash", resale(target), at)
		_note(Loc.msg("log.d.gain", [_amount("@icon.cash", resale(target))]))
	_home(stacks[cards[target].stack].cards.filter(func(id): return id != target))
	for h in hunts.keys():
		if hunts.has(h) and hunts[h].tied == target and not hunts[h].hold:
			_call_off(h)
	manage.erase(target)
	for o in bosses.keys():
		if bosses[o] == target:
			bosses.erase(o)
	for lid in links.keys():
		if links[lid].a == target:
			links.erase(lid)
	boxed.erase(target)
	if sold:
		_fx("hit", at, at, "")
	else:
		_act(act, target, at)
	_drop_card(target)
	_strand()


## 脱手换几张现金。地点看它那家的级别；组织看那家的东西还有几件留着：用掉的、换成钱的、已经卖掉的不算
func resale(cid: int) -> int:
	var org := org_of(cards[cid].obj)
	if cards[cid].type != "org":
		return (int(world.objs[org].level) if org != -1 else 1) + Defs.OFFLOAD_CASH
	var left: int = seats(org).filter(func(o): return not gone.has(o)).size()
	return int(Defs.ORG_SALE.filter(func(r): return left >= int(r[0]))[0][1])


## 脱手一家组织：换现金和一张感召，腾出名额。那家由别人接手，新来一个人守着；要再拿回来，就得过他那一关
func _sell_org(oc: int, at: Vector2) -> void:
	var org: int = cards[oc].obj
	var cash := resale(oc)
	_count("offloaded")
	_count("org_sold")
	_count("$offload", cash)
	_head(Loc.msg("log.org_sold", [cards[oc].name]))
	_note(Loc.msg("log.d.gain", [_amount("@icon.cash", cash)]))
	_unexpose(oc)
	_home(stacks[cards[oc].stack].cards.slice(1))
	var names := {}
	for o in world.objs.values():
		names[o.name] = true
	world.objs[org].sold = int(world.objs[org].get("sold", 0)) + 1
	world.objs[Gen.regrow(world, rng, org, "person", names)].extra = Defs.RESOLD * int(world.objs[org].sold)
	_release(org)
	_give("cash", cash, at)
	_give_mood(Defs.ORG_SALE_MOOD, at)
	_absorb(at)      # 空出一个名额，等着的归入


## 一家组织不再归你：收在里面的卡摆出来，管它的人撒手，它的卡回到线索板上
func _release(org: int) -> void:
	var oc: int = card_of[org]
	_unbox(org)
	bosses.erase(org)
	got.erase(org)
	for a in manage.keys():
		if manage[a] == oc:
			manage.erase(a)
	cards[oc].own = false
	_to(cards[oc].stack, _board_spot(board_rect().position))


## 告诉画面这张卡身上出了大事，那一片要有动静：kill 没了，abduct 被带走，purge 清洗，blast 炸了，raid 强夺，org 整家归你，found 查到事务所
func _act(kind: String, cid: int, at: Vector2) -> void:
	_fx("act", at, at, "%s|%d" % [kind, cid])


## 这一摞正在出什么事：对谁动手（kill / abduct / purge），还是扣着人（hold）。没有就是 ""
func act_at(sid: int) -> String:
	var s: Dictionary = stacks[sid]
	var b: int = s.cards[0]
	if hunts.has(b) and hunts[b].hold:
		return "hold"
	if s.holder != 0 or s.progress <= 0.0 or s.cards.size() < 2:
		return ""
	var m := method_for(b, s.cards.slice(1))
	if m == -1:
		return ""
	match Defs.METHODS[cards[m].method].result:
		"gone": return "purge" if cards[b].own else "kill"
		"hold": return "abduct"
	return ""


func _roll() -> float:
	return luck if luck >= 0.0 else rng.randf()


## 你的一张卡暴露了：那家派人来查它。org = -1（掩护费没付上）就由还没归你的里面级别最低的那家来查。
## crew：这时候已经散开的那一摞，里面可能有他带着的仿真面具
func _expose(who: int, org: int, crew := []) -> void:
	if not cards.has(who) or not cards[who].own:
		return
	if my_people().has(who):
		var kits: Array = (crew + stacks[cards[who].stack].cards).filter(func(c): return cards.has(c) and cards[c].own and cards[c].sub == Defs.MASK)
		if not kits.is_empty():      # 带着仿真面具：这一次没人认出他
			_use([kits[0]], card_center(who))
			_count("masked")
			return
	if boxed.has(who):      # 收在事务所里的人手被查到：他得出来
		_lay_out([who], boxed[who])
	cards[who].hot = true
	_count("exposed")
	if cause != -1:
		_note(Loc.msg("log.d.hot", [called(who)]))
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
			say(Loc.msg("log.rope_more", [world.objs[org].name]), h)
			return
	_send(org, who)


## 追查顺着你的线走到的下一站：特工 → 事务所；你的地点 → 它那家（归你的）组织；你的组织 → 管它的特工。没有下一站是 -1
func upline(cid: int) -> int:
	var c: Dictionary = cards[cid]
	var office: int = card_of[hub] if hub != -1 and card_of.has(hub) and cards[card_of[hub]].own else -1
	if c.type == "person":
		return office if my_people().has(cid) else -1
	if c.type == "place":
		var o := org_of(c.obj)
		return card_of[o] if o != -1 and o != hub and card_of.has(o) and cards[card_of[o]].own else -1
	if c.type == "org" and cid != office:
		for a in manage:
			if manage[a] == cid and cards.has(a) and my_people().has(a):
				return a
	return -1


## 解除暴露：追他的人扑空。蛰伏、新身份、清查时付清掩护费，都是这一件事
func _unexpose(who: int) -> void:
	if cause != -1 and cards[who].has("hot"):
		_note(Loc.msg("log.d.cool", [called(who)]))
	cards[who].erase("hot")
	for h in hunts.keys():
		if hunts.has(h) and hunts[h].tied == who and not hunts[h].hold:
			_call_off(h)
	_fx("link", card_center(who), card_center(who), "")


## 地点换了产权：不再暴露，追它的人扑空。名字不换
func _redeed(place: int) -> void:
	_count("redeeded")
	say(Loc.msg("log.redeeded", [cards[place].name]), place)
	_fx("hit", card_center(place), card_center(place), "")
	_unexpose(place)


## 躲完风头：不再暴露，换个名字。先替他起好一个，再请把他送来的那位玩家自己取
func _clean(who: int) -> void:
	var old: String = cards[who].name
	var names := {}
	for o in world.objs.values():
		names[o.name] = true
	for c in cards.values():
		names[c.name] = true
	cards[who].name = Names.person(rng, names).name
	_count("cleaned")
	_unexpose(who)
	_home([who])
	if stage <= Defs.S_TAIL:      # 开场那一次由玩家取名，以后自动换（作者 2026-12-30）
		naming.append({"cid": who, "peer": int(hands_on.get(who, 1)), "was": old})
	else:
		_renamed(who, old)


## 那家派一个人来查 who（你的人或你的地方）。查完就动手（_strike）。
## 他带什么本事，就是来干什么的：带武力的来杀人、来夺地方；带权谋的来绑人。本事几点 = 那家的级别。
func _send(org: int, who: int) -> void:
	if stage >= Defs.FOE_STAGE and tale.get("red", 0) >= 1:      # 你动过武以后， 他们派人来了：那家有一个人从此认得你
		var know: Array = seats(org).filter(func(o): return world.objs[o].kind == "person" and not got.has(o) and not gone.has(o) and not world.objs[o].get("foe", false))
		if not know.is_empty():
			var f: int = know[rng.randi_range(0, know.size() - 1)]
			world.objs[f].foe = true
			_count("foes")
			if card_of.has(f):
				cards[card_of[f]].foe = true
				say(Loc.msg("log.foe", [cards[card_of[f]].name]), card_of[f])
				_entitle(card_of[f])
				_fx("hit", card_center(card_of[f]), card_center(card_of[f]), "")
	var plan: Array = Defs.HUNT[_menace(org)]
	var also: Array = cards.keys().filter(func(c): return c != who and mine(c) and cards[c].obj != -1 and cards[c].type in ["person", "place"] \
		and org_of(cards[c].obj) == org and not cards[c].has("captive") and not hunts.values().any(func(h): return h.tied == c))
	for k in int(plan[0]):      # 级别高的一次来几个：第一个找这一张，其余的找你从他们那儿弄来的别的；没有别的，就都冲这一张来
		_send_one(org, who if k == 0 or also.is_empty() else also[(k - 1) % also.size()], float(plan[1]))
	say(Loc.msg("log.rope" if int(plan[0]) == 1 else "log.rope_many", [world.objs[org].name, cards[who].name, int(plan[0])]), who)


## 那家派来的人按几级算：开战以前，大组织只当你是小麻烦
func _menace(org: int) -> int:
	return int(world.objs[org].level) if built() else mini(int(world.objs[org].level), Defs.HUNT_CALM)


## armed：开战以后主张名下派来的，冲着人来的都是动手的（作者 2026-12-31）
func _send_one(org: int, who: int, time: float, by := -1, armed := false, as_ := "") -> void:
	var names := {}
	for o in world.objs.values():
		names[o.name] = true
	var kind: String = str(Defs.ORG_TYPES[world.objs[org].sub].icon) if cards[who].type == "person" and Defs.ORG_TYPES.has(world.objs[org].sub) else "force"
	if cards[who].type == "person" and (armed or (kind == Defs.AUDIT and world.objs[org].get("audited", false))):      # 查过一次账还不收手的那一家、开了战的主张：不再查账、游说，直接来人动手
		kind = "force"
	var role: String = Defs.HUNTERS[kind]
	if Defs.ORG_TYPES.has(world.objs[org].sub) and Defs.ORG_TYPES[world.objs[org].sub].icon == "force":
		if cards[who].type == "place":
			role = Defs.BOMBER
		elif my_people().has(who) and not cards[who].has("train") and _menace(org) >= Defs.SNIPER_LEVEL:      # 狙击手只找特工（作者 2027-01-01）；人手、没受训的，来的还是打手
			role = Defs.SNIPER
	if as_ != "":      # 指定来的是哪一路（黑客）
		role = as_
		kind = str(Defs.HACK.icon)
	# 上次从你手里活着走掉的那个人：这一家再派同一路的人，来的还是他，每回多一点，带着称号（作者 2026-12-31）
	var old: int = int(world.objs[org].get("rival", -1))
	var back: bool = old != -1 and world.objs.has(old) and world.objs[old].sub == role and not got.has(old) and not card_of.has(old)
	var obj: int = old if back else Gen.add_person(world, rng, role, [], "", names)
	world.objs[org].erase("rival")
	gone[obj] = true
	world.objs[obj].icons = {kind: _menace(org) + tech_edge(org) + int(world.objs[obj].get("back", 0)) * Defs.RIVAL_MORE}
	var boss := -1
	for e in world.adj[obj] if back else []:      # 他上头还是那个人
		if world.edges.has(e) and world.edges[e].rel == "contact" and not got.has(world.edges[e].b):
			boss = int(world.edges[e].b)
	var contacts := seats(org).filter(func(o): return world.objs[o].kind == "person" and not got.has(o))
	if boss == -1 and not contacts.is_empty() and stage > Defs.S_TAIL and role != Defs.SNIPER:      # 他也有一个问号：派他来的是谁。线只记在他这一头。把那个人控制住，他就收手
		var to: int = by if contacts.has(by) else contacts[rng.randi_range(0, contacts.size() - 1)]
		boss = to
		var eid: int = world.next
		world.next += 1
		world.edges[eid] = {"id": eid, "rel": "contact", "a": obj, "b": to, "attr": Defs.RELS.contact.attrs[0], "hide": ""}
		world.adj[obj].append(eid)
	var cid := _new_card("person", world.objs[obj].name, obj)
	cards[cid].level = Defs.HUNT_EXTRA
	hunts[cid] = {"org": org, "tied": who, "left": time, "time": time, "boss": boss, "hold": false, "known": stage <= Defs.S_TAIL or back}      # 开场那一次、回来的老对头：认得
	_entitle(cid, back)
	if back:
		_count("rivals")
		say(Loc.msg("log.rival", [called(cid), world.objs[org].name]), cid)
	var from: Vector2 = card_center(card_of[org]) if card_of.has(org) else board_rect().get_center()
	_add_to_stack(cid, _new_stack(_board_spot(Vector2(_edge(), card_pos(who).y))))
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
				var was := _by(say(Loc.msg("log.killed", [world.objs[hunts[h].org].name, cards[who].name])))
				_kill(who)
				cause = was
				_call_off(h)
			continue
		if cards[h].sub == Defs.HACKER and not (cards.has(hunts[h].tied) and mine(hunts[h].tied)):      # 黑客盯着的那一样没了：换下一样；什么都不剩，他走
			var next_ := _hack_aim()
			if next_ != -1:
				hunts[h].tied = next_
		if not mine(hunts[h].tied):
			say(Loc.msg("log.lost_aim", [cards[h].name]))
			_call_off(h)
			continue
		hunts[h].left -= dt * (Defs.JAM_SPEED if jammed(hunts[h].tied) else 1.0)
		if hunts[h].left <= 0.0 and stage <= Defs.S_TAIL:      # 开场那一次是用来学蛰伏的：没赶上，他接着查
			hunts[h].left = hunts[h].time
			say("@log.tail_again")
		elif hunts[h].left <= 0.0 and cards[h].sub == Defs.HACKER:
			_siphon(h)
		elif hunts[h].left <= 0.0:
			_strike(h)


## 黑客眼下该盯哪一张：你手里的一枚币，没有就是一份情报；都没有是 -1
func _hack_aim() -> int:
	for k in Defs.HACK.takes:
		var pool: Array = cards.keys().filter(func(c): return mine(c) and _raw(c).has(k) and not cards[c].has("pick") and not hunts.values().any(func(x): return x.tied == c))
		if not pool.is_empty():
			return pool[-1]
	return -1


## 有几枚行情不定的东西在你手里
func coins() -> int:
	return cards.keys().filter(func(c): return mine(c) and _raw(c).has(Defs.HACK.takes[0])).size()


## 隔一阵看一次：币多了，可能招来一个黑客。桌上一次只有一个；派他来的是一家还没归你的组织，先挑带技术的
func _hackers(dt: float) -> void:
	hack_t -= dt
	if hack_t > 0.0:
		return
	hack_t = float(Defs.HACK.try)
	if stage < Defs.S_DONE or not built() or coins() < int(Defs.HACK.at) or hunts.keys().any(func(h): return cards[h].sub == Defs.HACKER) or rng.randf() >= float(Defs.HACK.odds):
		return
	var from: Array = world.orgs.filter(func(o): return not owned(o) and not _off().has(o))
	var techs: Array = from.filter(func(o): return Defs.ORG_TYPES.has(world.objs[o].sub) and Defs.ORG_TYPES[world.objs[o].sub].icon == str(Defs.HACK.icon))
	from = techs if not techs.is_empty() else from
	var aim := _hack_aim()
	if from.is_empty() or aim == -1:
		return
	var org: int = from[rng.randi_range(0, from.size() - 1)]
	_send_one(org, aim, float(Defs.HACK.time), -1, false, Defs.HACKER)
	for sid in stacks.keys():      # 正拿在手里的、被他锁住的：就地放下
		if stacks.has(sid) and stacks[sid].holder != 0 and stacks[sid].cards.any(func(c): return locked(c)):
			stacks[sid].holder = 0
			_settle(sid)
	_count("hackers")
	say(Loc.msg("log.hacker", [world.objs[org].name]), aim)


## 黑客得手一次：盯着的那一样没了，接着盯下一样，倒计时从头走
func _siphon(h: int) -> void:
	var c: int = hunts[h].tied
	var was := _by(say(Loc.msg("log.hacked", [cards[h].name, cards[c].name]), h))
	_count("hacked")
	_fx("hit", card_center(c), card_center(c), "")
	_use([c], card_center(h))
	hunts[h].left = hunts[h].time
	var next_ := _hack_aim()
	if next_ == -1:
		_end(was)
		_call_off(h)
		return
	hunts[h].tied = next_
	_end(was)


## 来人收手（派他来的人被控制了、那一家归你了……）。地方、组织、人手身上没人再查，线索就断了；特工身上的要去安全屋躲掉
func _call_off(h: int) -> void:
	var who: int = int(hunts[h].tied) if hunts.has(h) else -1
	var ho: int = cards[h].obj
	if hunts.has(h) and ho != -1 and not world.objs[ho].get("slain", false) and not owned(hunts[h].org):      # 没死在你手里：那一家记着他，下回还派他
		world.objs[ho].back = int(world.objs[ho].get("back", 0)) + 1
		world.objs[hunts[h].org].rival = ho
	if hunts.has(h) and hunts[h].hold and cards.has(hunts[h].tied):
		_free(hunts[h].tied)
	_home(stacks[cards[h].stack].cards.slice(1))
	_drop_card(h)
	if cards.has(who) and cards[who].own and cards[who].has("hot") and not my_people().has(who) and not hunts.values().any(func(x): return x.tied == who):
		cards[who].erase("hot")


## 被扣着的人回来了
func _free(who: int) -> void:
	cards[who].own = true
	cards[who].erase("hostage")
	_home([who])
	_count("freed")
	say(Loc.msg("log.freed", [cards[who].name]), who)


## 一个人没了：卡从桌上收走，再也回不来
func _kill(who: int) -> void:
	var at := card_center(who)
	_count("killed")
	for o in bosses.keys():
		if bosses[o] == who:
			bosses.erase(o)
	_act("kill", who, at)
	_drop_card(who)
	_strand()


## 查完了，动手。没有“守住”这回事（作者 2027-01-01：“玩家不进行对应就一定会出事”）：查完以前没把他遣走、除掉、躲开，就出事。
## 来杀的，人没了；来绑的，人被带走压在他那张卡上，付够他的价（现金就是赎金，武力就是抢）才回得来；来夺地方的，地方归回他们。
## 得手以后，他们顺着这一个，再去查你从他们那儿弄来的别的人和地方。
func _strike(h: int) -> void:
	var was := cause
	_strike_(h)
	_end(was)


func _strike_(h: int) -> void:
	if result != "":
		return
	var org: int = hunts[h].org
	var who: int = hunts[h].tied
	if boxed.has(who):
		_unbox(boxed[who])
	var sid: int = cards[who].stack
	stacks[sid].holder = 0
	var name_: String = cards[who].name
	if cards[h].sub == Defs.SNIPER and sheltered(who):      # 狙击手：目标在安全屋里，他扑空，走人（作者 2026-12-31：“只能去安全屋躲”）
		_head(Loc.msg("log.sheltered", [name_, cards[base(who)].name, world.objs[org].name]), who)
		_count("sheltered")
		_call_off(h)
		return
	var plates: Array = stacks[sid].cards.filter(func(c): return cards[c].own and ((cards[c].sub == Defs.ARMOR and cards[who].type == "person") or cards[c].sub == Defs.MODULAR))
	if cards[h].icons.has("force") and not plates.is_empty():      # 护甲（只护人）、模块化武器：替他挡下这一次，用掉
		_head(Loc.msg("log.armor", [cards[plates[0]].name, name_]))
		_count("armored")
		_use([plates[0]], card_center(who))
		_call_off(h)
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
		_head(Loc.msg("log.decoy", [world.objs[org].name, cards[bait].name]))
		_count("decoyed")
		var sender: int = int(hunts[h].boss)
		_call_off(h)
		_purge(bait, false, true, "kill" if cards[bait].type == "person" else "purge")
		if result == "" and sender != -1 and not got.has(sender) and not gone.has(sender):      # 反过来查明了：派他来的人是谁、连着什么
			if not card_of.has(sender):
				_put(sender, board_rect().get_center())
			for eid in world.adj[sender].duplicate():
				_learn(eid)
		return
	_count("snatched")
	_fx("hit", card_center(who), card_center(who), "")
	var next := upline(who)
	if cards[who].type == "org":
		_call_off(h)
		if cards[who].obj == hub:      # 查到事务所：你的老巢暴露了
			_act("found", who, card_center(who))
			_head("@log.found")
			_count("found")
			result = "lose"
			links.clear()
			return
		cards[who].erase("hot")
		var seats_: Array = seats(cards[who].obj).filter(func(o): return card_of.has(o) and cards[card_of[o]].own and world.objs[o].kind != "item")
		seats_.sort_custom(func(x, y): return world.objs[x].kind == "place" and world.objs[y].kind != "place")
		if not seats_.is_empty():      # 那家少一个位置（先是地方），就不再全归你
			var lost: int = card_of[seats_[0]]
			_head(Loc.msg("log.retaken", [world.objs[org].name, cards[lost].name]), lost)
			if boxed.has(lost):
				boxed.erase(lost)
				_fx_cards("out", [lost], card_center(who))
			_retake(lost, cards[who].obj)
	elif cards[who].type == "place" and cards[h].sub == Defs.BOMBER:      # 爆破：地方没了
		_head(Loc.msg("log.blasted", [world.objs[org].name, name_]))
		_count("blasted")
		_call_off(h)
		_purge(who, false, true, "blast")
	elif cards[who].type == "place":
		_head(Loc.msg("log.retaken", [world.objs[org].name, name_]))
		_call_off(h)
		_retake(who, org)
	elif cards[h].icons.has("force"):
		_head(Loc.msg("log.killed", [world.objs[org].name, name_]))
		_call_off(h)
		_kill(who)
	elif cards[h].icons.has("tech"):      # 查账的：不动人，冻结你的现金（变成被追踪的，要洗过才能花）
		world.objs[org].audited = true      # 账查过了：这一家再派人来，来的是打手
		var frozen: Array = purse().slice(0, points(h))
		if not frozen.is_empty():      # 你手里没有现金：没什么可冻结的，他只是走了
			_head(Loc.msg("log.frozen", [world.objs[org].name, frozen.size()]))
		_count("frozen", frozen.size())
		_call_off(h)
		_use(frozen, card_center(who))
		if not frozen.is_empty():
			_give_marked(frozen.size(), card_center(who))
	elif cards[h].icons.has("talk") and cards[who].obj != -1:      # 说客：他不再是你的人，回到线索板上
		_head(Loc.msg("log.turned", [world.objs[org].name, name_]))
		_count("turned")
		_call_off(h)
		for lid in links.keys():
			if links[lid].a == who:
				links.erase(lid)
		sid = cards[who].stack      # 他可能正叠在来人那张卡上：来人一走，那一摞就散了
		if stacks[sid].cards.size() > 1:
			stacks[sid].cards.erase(who)
			_add_to_stack(who, _new_stack(card_pos(who)))
		for k in ["hot", "staff", "train", "able"]:
			cards[who].erase(k)
		manage.erase(who)
		cards[who].level = int(cards[who].level) + Defs.PERSON_EXTRA + 1
		_retake(who, org)
		_strand()
	else:
		_head(Loc.msg("log.snatched", [world.objs[org].name, name_]))
		_act("abduct", who, card_center(who))
		for lid in links.keys():
			if links[lid].a == who:
				links.erase(lid)
		stacks[sid].cards.erase(who)
		if stacks[sid].cards.is_empty():
			stacks.erase(sid)
		cards[who].own = false
		cards[who].hostage = true
		var hs: int = cards[h].stack      # 紧挨着压在来人那张卡上：上面还叠着你的卡也一样，拿走那些卡不会把他带出来
		stacks[hs].cards.insert(1, who)
		cards[who].stack = hs
		hunts[h].hold = true
		hunts[h].left = Defs.RANSOM_TIME
		_strand()
	if result == "":
		if next != -1 and cards.has(next) and cards[next].own:      # 顺着线走到下一站
			_head(Loc.msg("log.trail", [cards[next].name]))
			_expose(next, org)
		else:
			_chase(org, who)


## 这个人在不在你的安全屋这一类地点里（能蛰伏的那几种）
func sheltered(who: int) -> bool:
	var b := base(who)
	return b != who and cards[b].own and cards[b].type == "place" and Defs.TRAINS.has(cards[b].does)


## 他查完要做什么，和 _strike 里的那几种一一对应：说明里照这个写
func _aim(h: int) -> String:
	var who: Dictionary = cards[hunts[h].tied]
	if who.type == "org":
		return "found" if who.obj == hub else "org"
	if who.type == "place":
		return "blast" if cards[h].sub == Defs.BOMBER else "raid"
	if cards[h].sub == Defs.SNIPER:
		return "snipe"
	if cards[h].sub == Defs.HACKER:
		return "hack"
	if cards[h].icons.has("force"):
		return "kill"
	if cards[h].icons.has("tech"):
		return "freeze"
	return "turn" if cards[h].icons.has("talk") and who.obj != -1 else "grab"


## 来人死在你手里（带着方法除掉了，或者猎手小屋打掉了）：他身上带的那一样留下，一件基础的东西。
## 作者 2026-12-31：报复留着，但它得是打得赢、有收获的战斗，不是罚款。
func _spoils(h: int, at: Vector2) -> void:
	var kinds: Array = cards[h].icons.keys().filter(func(k): return Defs.MADE.has(k))
	if kinds.is_empty():
		return
	_count("spoils")
	var id0 := next_id
	_give("item", 1, at, str(kinds[0]))
	_note(Loc.msg("log.d.gain", [_list(_fresh(id0))]))




## 一处地方（或一个人）归回他们，回到线索板上
func _retake(place: int, org: int) -> void:
	var c: Dictionary = cards[place]
	var at := card_center(place)
	_unfold(org)
	_home(stacks[c.stack].cards.slice(1))
	c.own = false
	got.erase(c.obj)
	_to(c.stack, _board_spot(at))
	for o in world.orgs:      # 少了一个位置，那家就不算全归你
		if card_of.has(o) and cards[card_of[o]].own and not owned(o):
			say(Loc.msg("log.org_lost", [world.objs[o].name]), card_of[o])
			_release(o)
	_absorb(at)      # 空出一个名额，等着的归入


## 他们顺着刚得手的这一个，去查你从他们那儿弄来的别的人和地方（一次一个）
func _chase(org: int, was: int) -> void:
	if owned(org) or hunts.values().any(func(x): return x.org == org and not x.hold):
		return
	var assets: Array = cards.keys().filter(func(c): return c != was and cards[c].own and ["person", "place"].has(cards[c].type) \
		and cards[c].obj != -1 and org_of(cards[c].obj) == org and not hunts.values().any(func(x): return x.tied == c))
	if not assets.is_empty():
		_send(org, assets[rng.randi_range(0, assets.size() - 1)])


# ---------------------------------------------------------------- 规则 8：发薪

## 下一次清查要付几张掩护费
func upkeep() -> int:
	return maxi(0, covered().reduce(func(n, p): return n + points(p), 0) - _discount())


## 加密芯片：下次清查一共少付几张
func _discount() -> int:
	return Defs.CHIP_LESS if hub != -1 and card_of.has(hub) and boosted(card_of[hub], "chip") else 0


## 要付掩护费的人。还没受训的不用：他还没出过门
func covered() -> Array:
	return my_people().filter(func(p): return not cards[p].has("train"))


## 管着的一家组织每次清查出几张：级别的一半，向上取整
func income(oc: int) -> int:
	return ceili(int(world.objs[cards[oc].obj].level) / 2.0)


func _payday() -> void:
	var was := cause
	_payday_()
	cause = was


func _payday_() -> void:
	var entry := say("")      # 话等结果出来再补（付清了还是有人没付上）。这一次清查：谁付了几张、谁没付上、哪家上缴，都记在它下面
	cause = entry
	pay_left = Defs.PAYDAY
	paydays += 1
	var short := 0
	var people := covered()
	for i in range(people.size() - 1, 0, -1):      # 钱不够时谁暴露是随机的
		var j := rng.randi_range(0, i)
		var t: int = people[i]
		people[i] = people[j]
		people[j] = t
	var off := _discount()
	if off > 0:
		cards[card_of[hub]].boosts.erase("chip")
	for who in people:      # 掩护费：他几点就几张。付清的解除暴露，付不起的暴露
		var money := purse()
		var cost := maxi(0, points(who) - off)
		off -= points(who) - cost
		if money.size() < cost and money.size() + banked("cash") >= cost:      # 桌上的不够：差的从安全账户里出
			_unbank("cash", cost - money.size())
			_count("$cover", cost)
			_note(Loc.msg("log.d.cover", [called(who), cost]))
			_use(money, card_center(who))
			if cards[who].has("hot"):
				_count("covered")
				_unexpose(who)
		elif money.size() < cost:
			short += 1
			_note(Loc.msg("log.d.unpaid", [called(who)]))
			_expose(who, -1)
		else:
			_count("$cover", cost)
			if cost > 0:
				_note(Loc.msg("log.d.cover", [called(who), cost]))
			_use(money.slice(money.size() - cost), card_center(who))
			if cards[who].has("hot"):
				_count("covered")
				_unexpose(who)
	_count("unpaid", short)
	for c in cards.keys():      # 还暴露着、眼下没人在查的：他们再派人来
		if cards.has(c) and cards[c].own and cards[c].has("hot") and not hunts.values().any(func(x): return x.tied == c):
			_expose(c, -1)
	for a in manage.keys():      # 管着的组织慢慢出钱：有的是普通现金，有的是被追踪的
		var oc: int = manage[a]
		if not cards.has(a) or not my_people().has(a) or not cards.has(oc) or not cards[oc].own:
			manage.erase(a)
			continue
		var gain := income(oc)
		_note(Loc.msg("log.d.income", [cards[oc].name, _amount("@icon.cash" if Defs.CLEAN_INCOME.has(cards[oc].sub) else "@card.marked", gain)]))
		if Defs.CLEAN_INCOME.has(cards[oc].sub):
			_count("$income", gain)
			_give("cash", gain, card_center(oc))
		else:
			_give_marked(gain, card_center(oc))
		_count("income")
	_stock()      # 黑市换一批货
	if paydays % Defs.REGROW_EVERY == 0:      # 别人的组织长回来：账户被拿走了开个新的，人没了来个新的。归你的组织不长
		var names := {}
		for o in world.objs.values():
			names[o.name] = true
		for org in world.orgs:
			if owned(org) or int(world.objs[org].get("regrown", 0)) >= Defs.REGROW_MAX:      # 整家拿下、等着归入的也不长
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
				say(Loc.msg("log.regrow", [world.objs[org].name]), card_of[org])
				_fx("hit", card_center(card_of[org]), card_center(card_of[org]), "")
	if not job.is_empty() and jobs_done > 0 and paydays - job.day >= 2 and not job.get("death", false) and not job.get("case", false):      # 过了两次清查还没办成：换一件，说一声
		_remove_card(job.card)
		job = {}
		say("@log.job_late")
		job_t = Defs.JOB_GAP
	_reword(entry, "@log.payday" if short == 0 else Loc.msg("log.short", [short]))


## 被追踪的现金：浅绿色，对谁都花不了，洗过才是普通现金
func _give_marked(n: int, near: Vector2) -> void:
	_count("$marked", n)
	_give("cash", n, near, "", {"name": "@card.marked", "marked": true})


# ---------------------------------------------------------------- 委托

## 委托卡上问的那句话
func _ask() -> String:
	if job.has("q"):
		return Loc.msg(str(job.q), [world.objs[job.subject].name])
	return str(Defs.TEMPLATES[job.tpl].q % world.objs[job.subject].name)


## DEATH_STAGE 以后的一件案子：是谁对陌生男人下的手。答案是他自己那一家的人；查明了，得到“清洗”这种方法
func _death_job() -> bool:
	if death != 0 or stage < Defs.DEATH_STAGE or stranger == -1 or not cards.has(stranger) or hub == -1:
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
	_add_to_stack(cid, _new_stack(Defs.JOB_POS if not _blocked(Defs.JOB_POS) else _desk_near(Defs.JOB_POS)))
	job = {"card": cid, "tpl": "meets", "subject": man, "bring": false, "day": paydays, "all": {inside[0]: eid}, "death": true, "q": "job.death.q"}
	death = 1
	jobs_out += 1
	say(Loc.msg("log.job_new", [_ask()]), cid)
	return true


func _next_job() -> void:
	if _death_job():
		return
	var known: Array = card_of.keys()
	var made := {}
	var off := _off()
	var again := false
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
					var j := Gen.make_job(world, known, seen.keys(), gone, rng, tpl, k % 2 == 0, off)
					if not j.is_empty() and world.objs[j.answer].kind == "person":
						made = j
						break
		if made.is_empty():
			bring = false
			made = Gen.make_job(world, known, seen.keys(), gone, rng, "", jobs_out % 2 == 1, off)
	if made.is_empty():      # 没查过的都问完了：拿桌上现成的再问，隔得久一点
		job_t = Defs.JOB_GAP_LATE
		if guided() and _lack().is_empty():      # 引导里能问的就这么多：问完了不再出，除非筹建还缺东西
			return
		again = true
		made = _old_job()
		if made.is_empty():
			return
	jobs_out += 1
	gone[made.edge] = true
	var cid := _new_card("job", str(Defs.TEMPLATES[made.tpl].short))
	_add_to_stack(cid, _new_stack(Defs.JOB_POS if not _blocked(Defs.JOB_POS) else _desk_near(Defs.JOB_POS)))
	job = {"card": cid, "tpl": made.tpl, "subject": made.subject, "bring": bring, "day": paydays, "all": Gen.answers(world, made.tpl, made.subject), "again": again}
	_put(made.subject, card_center(cid))
	_fx("link", card_center(cid), card_center(cid), "")
	if jobs_out > 1:      # 第一件由开场自己交代
		say(Loc.msg("log.job_new", [_ask()]), cid)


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
	if stage < Defs.S_JOB:      # 开场：只有他的死这一个案子
		return
	if not job.is_empty():
		if job.all.keys().all(func(o): return gone.has(o) and not card_of.has(o)):      # 答案已经不在了：换一件，说一声
			_remove_card(job.card)
			job = {}
			say("@log.job_void")
			job_t = Defs.JOB_GAP
		elif not job.get("laid", false):      # 答案查明了，可他收在你的组织里：摆出来一次，好叠到委托上（死因的案子本来就这样）
			for cid in answers():
				if boxed.has(cid):
					_lay_out([cid], boxed[cid])
					job.laid = true
	elif picks.is_empty() and not [Defs.S_TAKE, Defs.S_HIRE].has(stage) and not (stage == Defs.S_JOB and jobs_done >= 1):      # 第一件办完、等着进第二段时也不出；第二、三段不出委托：先学会拿下一张卡、招一个人，别的不插进来（作者 2026-12-30：“找到任务和教程不对应，导致了困惑”）
		job_t -= dt
		if job_t <= 0.0:
			_next_job()


## 把卡叠到委托上。「找到」看完还回来；「带来」交出去就没了。
func _answer(sid: int) -> void:
	var was := cause
	_answer_(sid)
	_end(was)


func _answer_(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var cid: int = s.cards[0]
	var given: String = called(cid)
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
	if job.get("death", false):      # 死因：他是被自己人灭口的。交了，得到这种做法；不算一件委托
		job = {}
		job_t = Defs.JOB_GAP
		death = 2
		_count("death_known")
		if cards.has(cid) and cards[cid].type == "person":
			_head(Loc.msg("log.death_by", [cards[cid].name]), cid)
			if cards[cid].own and cards[cid].has("staff") and not cards[cid].has("able") and hub != -1 and card_of.has(hub):      # 他是人手：问完了，回事务所里去。人手只给组织出力
				boxed[cid] = hub
				_fx_cards("in", [cid], card_center(card_of[hub]))
		else:
			_head("@log.death")
		_note(Loc.msg("log.d.gain", ["@method.%s.name" % Defs.DEATH_METHOD]))
		_give_method(Defs.DEATH_METHOD, at)
		_bury()
		return
	if job.get("case", false):      # 第一个案子：查出他是事务所的人，找到他留下的定金。不算一件委托
		job = {}
		_head("@log.case")
		var id0 := next_id
		_count("$case", Defs.CASE_CASH)
		_give("cash", Defs.CASE_CASH, at)
		_give("item", 1, at, Defs.CASE_GEAR)
		_note(Loc.msg("log.d.gain", [_list(_fresh(id0))]))
		return
	var again_: bool = job.get("again", false)
	job = {}
	jobs_done += 1
	job_t = Defs.JOB_GAP if jobs_out < Defs.JOBS_FRESH else Defs.JOB_GAP_LATE
	_head("@log.job")
	_note(Loc.msg("log.d.answer", [given]))
	_note("@log.d.pay")
	var late: Array = Defs.PAY_LATE.filter(func(r): return stage >= int(r.from) and not _same_place(r) and not (r.what == "double" and my_people().all(func(p): return double_of(p) != -1)))
	var base: Array = Gen._shuffled(rng, Defs.PAY_BASE)
	var pool: Array = [Defs.PAY[0], base[0], base[1] if late.is_empty() else late[rng.randi_range(0, late.size() - 1)]]      # 总有一样是现金：再穷也有路走
	if guided():      # 引导里的酬劳是定好的：现金，和筹建第一级要的那两种东西。问过的再问一遍，只给筹建还缺的那一种
		var lack := _lack().keys()
		pool = [{"what": lack[0], "n": 1, "one": true}] if again_ and not lack.is_empty() else [Defs.PAY[0]] + Defs.HQ_FIRST.map(func(k): return {"what": k, "n": 1})
	pool = Gen._shuffled(rng, pool)
	for k in pool.size():
		var nsid := _new_stack(Defs.PICK_POS + Vector2(k * Defs.DESK_STEP.x, 0))
		var row: Dictionary = pool[k]
		if row.what == "goods":      # 几份都是同一种素材
			row = row.merged({"mat": Defs.MATS.keys()[rng.randi_range(0, Defs.MATS.size() - 1)]})
		for i in (int(row.n) + (1 if row.get("grow", false) and stage >= Defs.PAY_GROW else 0)) * (1 if row.get("one", false) else twice):
			var c := _pay_card(row)
			cards[c].own = false
			cards[c].pick = true
			_add_to_stack(c, nsid)
		picks.append(nsid)
		_fx_cards("out", stacks[nsid].cards, at)
	_strand()


## 一张氛围卡：带 1 点那一样，过一阵消退
func _give_mood(key: String, near: Vector2) -> int:
	var cid := _make("item", str(Defs.MOODS[key].icon))
	cards[cid].name = "@mood." + key
	cards[cid].sub = Defs.MOOD_SUB
	cards[cid].mood = key
	cards[cid].worth = 1
	cards[cid].left = Defs.MOOD_LIFE
	_add_to_stack(cid, _new_stack(_own_spot("item", near)))
	_fx_cards("out", [cid], near)
	_count("mood_" + key)
	say(Loc.msg("log.mood", ["@mood." + key]), cid)
	return cid


## 做了一件算路线的事（Defs.DEEDS）：那条路线攒够分，来一张它的氛围
func _deed(key: String, near: Vector2, what := "") -> void:
	var row: Array = Defs.DEEDS[key]
	_count("deed_" + key)
	if stage < Defs.MOOD_STAGE:
		return
	if Defs.DEED_ONCE.has(key):      # 只算头一回
		if tale.get("first_" + what, 0) > 0:
			return
		_count("first_" + what)
	var k := "path_" + str(row[0])
	tale[k] = int(tale.get(k, 0)) + int(row[1])
	var got := func(m: String) -> int: return int(tale.get("mood_" + m, 0))
	var lead: int = got.call(str(row[0])) - int(Defs.MOODS.keys().map(got).min())
	if rng.randf() < Defs.mood_odds(int(tale[k])) / (1.0 + Defs.MOOD_LEAD * lead):      # 不是攒够就给：攒得越多越可能来；这条路线走在前面，来得慢
		tale[k] = 0
		_give_mood(str(row[0]), near)


## 升一级要多少经验
func xp_need(who: int) -> int:
	var n := maxi(1, points(who))
	return n * (n + 1) * Defs.XP_STEP


## 得了经验；攒够就升级
func _xp(who: int, n: int) -> void:
	cards[who].xp = int(cards[who].get("xp", 0)) + n
	if points(who) >= level_cap():      # 到了上限：经验攒到够升一级为止，等指挥所建起来
		cards[who].xp = mini(int(cards[who].xp), xp_need(who))
		return
	while int(cards[who].xp) >= xp_need(who) and points(who) < level_cap():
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
	say(Loc.msg("log.levelup", [called(who), "@icon." + k, int(icons[k])]), who)
	_entitle(who)


## 到了 TITLE_AT 点的人得一个称号：你的特工，还有冲着你来的人（来找你的、敌对的）。
## 称号跟他一辈子：换身份、改名都只动后面的名字（作者 2026-12-30）。
## 一局里不重复：词库按世界编号洗一遍，第几个得称号的就拿第几个；整个词库用完了，再从头拿，后面带上第几轮。
## 洗牌用自己的乱数，不动 rng：加了称号，同一个世界里别的事照旧。
func _entitle(who: int, anyway := false) -> void:
	var c: Dictionary = cards[who]
	if c.has("title") or c.type != "person" or (points(who) < Defs.TITLE_AT and not anyway):
		return
	var yours: bool = my_people().has(who) and not c.has("train")
	if not yours and not hunts.has(who) and not (c.has("foe") and not c.own):
		return
	if c.obj != -1 and world.objs[c.obj].has("title"):      # 这个人以前在桌上有过称号：还是那一个
		c.title = world.objs[c.obj].title
		return
	c.title = title_at(int(tale.get("titled", 0)))
	if c.obj != -1:
		world.objs[c.obj].title = c.title
	_count("titled")
	if yours:
		say(Loc.msg("log.titled", [c.name, called(who)]), who)


## 这一局第 n 个称号
func title_at(n: int) -> String:
	var pool: Array = Names.titles()
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([int(world.get("seed", 0)), "titles"])
	var title_deck: Array = pool.duplicate()
	for i in range(title_deck.size() - 1, 0, -1):
		var j := dice.randi_range(0, i)
		var t = title_deck[i]
		title_deck[i] = title_deck[j]
		title_deck[j] = t
	var key := "@title." + str(title_deck[n % pool.size()])
	return key if n < pool.size() else Loc.msg("title.again", [key, n / pool.size() + 1])


## 怎么称呼这张卡：有称号的是“【称号】名字”，没有的就是名字
func called(cid: int) -> String:
	return Loc.msg("title.fmt", [cards[cid].title, cards[cid].name]) if cards[cid].has("title") else str(cards[cid].name)


func _vice(near: Vector2) -> void:
	_deed("vice", near)


## 这张卡闲放着：单独一张，或者和别的东西码成一摞（底下不是人、地点、别人的卡）。码在一起的氛围照样消退、照样并成名声
func _lying(cid: int) -> bool:
	var base: Dictionary = cards[stacks[cards[cid].stack].cards[0]]
	return base.own and base.type == "item" and stacks[cards[cid].stack].progress == 0.0


## 氛围消退；同一种凑够了并成名声
func _moods(dt: float) -> void:
	var by := {}
	for c in cards.keys():
		if not cards.has(c) or not cards[c].has("left"):
			continue
		cards[c].left -= dt
		if cards[c].left <= 0.0 and _lying(c):      # 正带着用的，用完再退
			_fx("hit", card_center(c), card_center(c), "")
			say(Loc.msg("log.mood_gone", [cards[c].name]))
			_remove_card(c)
			continue
		if _lying(c) and stacks[cards[c].stack].holder == 0:
			by[cards[c].mood] = by.get(cards[c].mood, []) + [c]
	for key in by:
		if by[key].size() < Defs.MOOD_MERGE:
			continue
		var at := card_center(by[key][0])
		var spot := Vector2(stacks[cards[by[key][0]].stack].x, stacks[cards[by[key][0]].stack].y)
		for c in by[key].slice(0, Defs.MOOD_MERGE):
			_fx_cards("out", [c], at)
			_remove_card(c)
		if stacks.values().any(func(o): return Vector2(o.x, o.y) == spot):      # 那一摞里还剩别的卡：名声摆到旁边
			spot = _own_spot("item", at)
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
		say(Loc.msg("log.fame", ["@fame." + into]), f)


## 扣着的人放在黑市上：过一阵换来赎金，人放回去。几个人一起放就一个一个来；不耽误黑市卖东西
func _ransom(sid: int, dt: float) -> void:
	var s: Dictionary = stacks[sid]
	var held_: Array = s.cards.slice(1).filter(func(c): return cards[c].has("captive"))
	if held_.is_empty():
		s.erase("ransom")
		return
	s.ransom = float(s.get("ransom", 0.0)) + dt / Defs.RANSOM_WAIT
	if s.ransom < 1.0:
		return
	s.erase("ransom")
	var who: int = held_[0]
	var c: Dictionary = cards[who]
	var at := card_center(s.cards[0])
	var back := points(who) + Defs.RANSOM_EXTRA
	say(Loc.msg("log.ransomed", [c.name, back]))
	_count("ransomed")
	for k in ["captive", "train"]:
		c.erase(k)
	c.own = false
	c.level = int(c.level) + Defs.PERSON_EXTRA + 1      # 吃过一次亏：以后更难动他
	c.staff = true
	got.erase(c.obj)
	if org_of(c.obj) == -1:      # 他在哪家都没有位置（派来的人）：放了就走，不回桌上
		_drop_card(who)
	else:
		s.cards.erase(who)
		_add_to_stack(who, _new_stack(_board_spot(board_rect().get_center())))
	_count("$ransom", back)
	_give("cash", back, at)


## 人脉放在你的一家组织上：过一阵，引见一个会那一样的人，人脉用掉
func _intro(sid: int, dt: float) -> bool:
	var s: Dictionary = stacks[sid]
	var b: Dictionary = cards[s.cards[0]]
	if not (b.own and b.type == "org"):
		return false
	var ties: Array = s.cards.slice(1).filter(func(c): return Defs.TIES.has(cards[c].sub))
	if ties.is_empty():
		return false
	_on(s, "tie|" + str(cards[ties[0]].sub))
	s.progress += dt / Defs.TIE_TIME
	if s.progress >= 1.0:
		s.progress = 0.0
		var at := card_center(s.cards[0])
		var kind: String = Defs.TIES[cards[ties[0]].sub]
		_use([ties[0]], at)
		var who: int = _pay_card({"what": "talent", "pts": Defs.TIE_PTS, "icon": kind})
		cards[who].own = true
		_add_to_stack(who, _new_stack(_own_spot("person", at)))
		_count("introduced")
		say(Loc.msg("log.tie", [cards[who].name]), who)
		_fx("link", at, card_center(who), "")
	return true


## 这一行给的是一处设施，而干同一件事的你已经有了（或者正摆在货架上、酬劳里）：不再给一处一模一样的
func _same_place(row: Dictionary) -> bool:
	return row.what == "place" and cards.values().any(func(c): return c.type == "place" and c.does == row.does and (c.own or c.has("offer") or c.has("pick")))


## 这张卡存进 target 那一摞的哪张收纳卡：收这一样、还没满的头一张。存不进去是 -1。加工过的、被追踪的、假的不收
func _bank_at(target: int, cid: int) -> int:
	var c: Dictionary = cards[cid]
	if not c.own or locked(cid) or c.has("done") or c.type == "person":
		return -1
	var has := _raw(cid)
	for w in stacks[target].cards:
		if wallet(w) and has.has(Defs.WALLETS[cards[w].sub].keeps) and int(cards[w].get("holds", 0)) < int(Defs.WALLETS[cards[w].sub].cap):
			return w
	return -1


## 从收纳的卡里拿出 n 张 k，不摆到桌上（清查时直接付掉）。返回拿出了几张
func _unbank(k: String, n: int) -> int:
	var out := 0
	for c in cards:
		if wallet(c) and Defs.WALLETS[cards[c].sub].keeps == k:
			var m: int = mini(n - out, int(cards[c].get("holds", 0)))
			cards[c].holds = int(cards[c].get("holds", 0)) - m
			out += m
	return out


## 收纳的卡里出来的一张
func _from_wallet(w: int) -> int:
	var c := _pay_card(Defs.WALLETS[cards[w].sub].row)
	cards[c].own = true
	cards[c].home = _own_spot(cards[c].type, card_center(w))
	cards[w].holds = int(cards[w].holds) - 1
	return c


## 点一下收纳的卡：弹出一张，落到同样的那一摞上
func _pop(w: int) -> void:
	if int(cards[w].get("holds", 0)) <= 0 or stacks[cards[w].stack].holder != 0:
		return
	_stow([_from_wallet(w)], card_center(w))
	_count("unbanked")


## target 那一摞眼下还差几张 k（"cash" 现金 / "coin" 行情不定的东西）才办得成。不差、不收就是 0
func _owed(target: int, k: String) -> int:
	var t: Array = stacks[target].cards
	var b: int = t[0]
	var c: Dictionary = cards[b]
	var was: Array = t.slice(1).filter(func(m): return not wallet(m))
	var cash := k == "cash"
	if picks.has(target) or c.type == "job" or c.type == "org":
		return 0
	if takeable(b):      # 别人的卡、黑市的货：现金补到够价为止。现金要人带着
		if not cash or not was.any(func(m): return cards[m].own and cards[m].type == "person") or armed(b, was):
			return 0
		if not c.has("offer") and not accepts(b, was).has("cash"):
			return 0
		if c.has("must") and not was.any(func(m): return cards[m].own and str(cards[m].get("fame", "")) == str(c.must)):
			return 0
		var pw := power(b, was)
		return maxi(0, price(b) - maxi(pw[0], pw[1]))
	if not c.own:
		return 0
	if c.does == "project":
		var key: String = "cash" if cash else "coin"
		return maxi(0, int(lacks(b).get(key, 0)) - was.filter(func(m): return _feeds(b, m) == key).size())
	if c.has("buzz"):
		var key: String = "cash" if cash else str(Defs.TRADE.sub)
		return buzz_fill(b, was).reduce(func(n, f): return maxi(n, int(f.need) - int(f.got)) if f.of.has(key) else n, 0)
	if recruit_price(b) > 0:
		return maxi(0, recruit_price(b) - coaxed(b, was)) if cash and accepts(b, was).has("cash") and coaxed(b, was) > 0 else 0
	if c.type == "person":      # 带着炒币的特工：给他一枚
		return 1 if not cash and my_people().has(b) and was.any(func(m): return cards[m].get("method", "") == "trade") and carried(was, "coin") == 0 else 0
	if c.type != "place" or hunts.values().any(func(x): return x.tied == b):
		return 0
	var room: int = Defs.STACK_MAX - t.size()
	var n := 0
	if cash and Defs.TRAINS.has(c.does):      # 受训的学费
		for m in was:
			if cards[m].has("train"):
				n = maxi(n, points(m) - carried(was, "cash"))
	if cash and Defs.LEARN.has(c.does) and not cards.values().any(func(m): return m.own and m.get("method", "") == Defs.LEARN[c.does].method):
		n = maxi(n, int(Defs.LEARN[c.does].cash) - carried(was, "cash"))
	for row in rows_of(b):
		for kk in (["cash", "money"] if cash else ["coin"]):
			if row.needs.has(kk):
				n = maxi(n, room if row.out == "cash" else int(row.needs[kk]) - carried(was, kk))      # 拿去卖的：有多少放多少
	return mini(n, room)


## 这几张收纳的卡往 target 那一摞上付：各自飞出它还差的那么多张，叠上去。叠不上就不付
func _pay_out(ws: Array, target: int) -> void:
	for w in ws:
		if not cards.has(w) or not stacks.has(target):
			return
		var n: int = mini(mini(_owed(target, str(Defs.WALLETS[cards[w].sub].keeps)), int(cards[w].get("holds", 0))), Defs.STACK_MAX - stacks[target].cards.size())
		if n <= 0:
			continue
		var out: Array = []
		for i in n:
			out.append(_from_wallet(w))
		var tmp := _new_stack(card_pos(w))
		for c in out:
			_add_to_stack(c, tmp)
		if not fits(out, target):
			for c in out:
				_remove_card(c)
			cards[w].holds = int(cards[w].holds) + n
			continue
		_merge(tmp, target)
		_fx_cards("out", out, card_center(w))
		_count("wallet_paid", n)


## 黑市换一批货：没人在谈的旧货收走，按格子摆新的。你有几处能进货的设施，就多摆几件
func _stock() -> void:
	if stage < Defs.OFFER_STAGE:
		return
	for c in cards.keys():
		if cards.has(c) and cards[c].has("offer") and stacks[cards[c].stack].cards.size() == 1:
			_remove_card(c)
	_open_shop()
	var n: int = int(Defs.SHOP_TIERS[shop_tier() - 1].offers)
	var gift: bool = not cards.values().any(func(c): return c.has("free"))      # 每换一批货，有一件白送（作者 2026-12-31：“每次刷新都有个免费商品”）
	var reach: int = maxi(funds() + Defs.OFFER_REACH, Defs.OFFER_FLOOR)      # 循序渐进：远远买不起的不摆
	var rows: Array = Gen._shuffled(rng, Defs.OFFERS.filter(func(r): return stage >= int(r.from) and shop_tier() >= int(r.get("lv", 1)) and int(r.price) <= reach and not _same_place(r) \
		and not (r.what == "method" and cards.values().any(func(c): return c.get("method", "") == r.method))))
	var sold_here: Array = rows.filter(func(r): return r.what == "place" and Defs.WORKS.get(r.does, {}).has("shop") and not cards.values().any(func(c): return c.type == "place" and c.does == r.does) \
		and not world.objs.values().any(func(o): return o.get("does", "") == r.does and not gone.has(o.id)))      # 哪家都没有的那种车间，只能在这儿买：隔三差五先摆它
	if not sold_here.is_empty() and rng.randf() < Defs.SHOP_LOT:
		rows.erase(sold_here[0])
		rows.append(sold_here[0])
	n -= cards.values().filter(func(c): return c.has("offer")).size()      # 还有人在谈的那几件留着
	for slot in Defs.OFFER_SLOTS + range(Defs.OFFER_MAX).map(func(_i): return null):      # 黑市周围摆不下，就摆到你这边的空位上
		var pos: Vector2 = Defs.MARKET_POS + zones[1] + slot * Defs.DESK_STEP if slot != null else _desk_spot()
		if rows.is_empty() or n <= 0:
			break
		if slot != null and _blocked(pos):
			continue      # 这一格有卡
		n -= 1
		var row: Dictionary = rows.pop_back()
		var c := _pay_card(row)
		cards[c].own = false
		cards[c].offer = true
		cards[c].shelf_cash = funds()
		if row.has("fame"):
			cards[c].fame = row.fame
		if row.has("must"):
			cards[c].must = row.must
		cards[c].level = int(row.price) - 1
		if gift and not row.has("must"):
			gift = false
			cards[c].free = true
		_add_to_stack(c, _new_stack(pos))
		_fx_cards("out", [c], Defs.MARKET_POS + zones[1])
	_orders([])


## 黑市旁边挂收购单：没人理的旧单撤掉，再挂新的。收的是值钱的东西（WORTH）里，桌上见得到的那几样
func _orders(skip: Array) -> void:
	var shown := _zone_shown(2)
	for c in cards.keys():
		if cards.has(c) and cards[c].has("asks") and stacks[cards[c].stack].cards.size() == 1:
			_remove_card(c)
	var seen_subs: Array = Defs.WORTH.keys().filter(func(k): return not Defs.SWING.has(k) and cards.values().any(func(c): return c.type == "item" and c.sub == k and (c.own or c.has("offer"))))
	if cards.values().any(func(c): return c.own and c.sub == Defs.FAKE):
		seen_subs.append(Defs.FAKE)
	var asked: Array = cards.values().filter(func(c): return c.has("asks")).map(func(c): return c.asks)
	var rest: Array = Defs.WORTH.keys().filter(func(k): return not Defs.SWING.has(k) and not seen_subs.has(k))
	var subs: Array = (Gen._shuffled(rng, rest) + Gen._shuffled(rng, seen_subs)).filter(func(k): return not asked.has(k))      # 先收桌上见得到的；单子多了不够分，再收别的。不挂两张一样的
	var most: int = int(Defs.SHOP_TIERS[shop_tier() - 1].orders)
	var n: int = most - cards.values().filter(func(c): return c.has("asks")).size()
	if not shown and n > 0 and not subs.is_empty():      # 这一栏没露面的时候是跟着黑市走的，底下可能有你的卡
		_make_way(2)
	for slot in Defs.ORDER_SLOTS + range(most).map(func(_i): return null):
		var pos: Vector2 = Defs.ORDER_POS + zones[2] + slot * Defs.DESK_STEP if slot != null else _desk_spot()
		if n <= 0 or subs.is_empty():
			break
		if slot != null and (_blocked(pos) or skip.has(pos)):
			continue
		n -= 1
		var sub: String = subs.pop_back()
		var c := _new_card("place", Loc.msg("order.name", [sub]))
		cards[c].merge({"own": true, "does": "order", "asks": sub, "pays": int(Defs.WORTH[sub]) + Defs.ORDER_MORE if sub != Defs.FAKE else Defs.FAKE_ORDER[1]}, true)
		_add_to_stack(c, _new_stack(pos))
		_fx_cards("out", [c], Defs.ORDER_POS + zones[2])


## 买下黑市的一件货：现金用掉，卡归你
func _buy(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var target: int = s.cards[0]
	var at := card_center(target)
	var need := price(target)
	var need_: int = need - s.cards.slice(1).reduce(func(n, c): return n + (Defs.FAME_LESS if eases(target, c) else 0), 0)      # 名声对得上，少付几张
	var paid: Array = _pay_in(s.cards.slice(1), "money", need_)
	var was := _by(say(Loc.msg("log.bought", [cards[target].name]), target))
	if not paid.is_empty():
		_note(Loc.msg("log.d.spent", [_list(paid)]))
	_use(paid, at)
	if Defs.ILLICIT.has(cards[target].sub):
		_vice(at)
	_count("shopped")
	_count("$shop", need)
	_home(stacks[sid].cards.slice(1))
	var c: Dictionary = cards[target]
	c.own = true
	c.level = 0
	c.erase("offer")
	c.erase("free")
	c.erase("fame")
	c.erase("must")
	if c.type == "person":
		_agree(target)
	if c.obj != -1:
		got[c.obj] = true
	stacks[sid].progress = 0.0
	_to(c.stack, _own_spot(c.type, at))
	_fx("link", at, at, "")
	_end(was)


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
			if w.has("add"):      # 和自己加工出来的一样
				cards[c].worth = Defs.MADE_PTS
				cards[c].done = true
		"thing":
			row = Defs.THINGS.get(str(row.key), {}).merged(row, true)
			c = _make("item", str(row.get("icon", "")))      # 没写图标：不出点数
			cards[c].name = "@thing." + str(row.key)
			cards[c].sub = row.sub
			if row.has("pts"):
				cards[c].worth = int(row.pts)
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
			world.objs[obj].icons = {str(row.get("icon", Defs.ICONS.keys()[rng.randi_range(0, Defs.ICONS.size() - 1)])): int(row.get("pts", 2))}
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
			c = _make("item" if icon != "" else str(row.what), icon if icon != "" else str(row.get("mat", "")))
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
	say(Loc.msg("log.picked", [_list(stacks[sid].cards)]), stacks[sid].cards[0])
	picks.clear()


# ---------------------------------------------------------------- 教学的几段

func _goto(n: int) -> void:
	stage = n
	stage_t = 0.0
	stage_from = paydays
	for key in Defs.STAGE_METHODS.get(n, []):
		_give_method(key, Defs.JOB_POS)
		say(Loc.msg("log.learned", ["@method.%s.name" % key]))


## 每段只多一样东西，而且隔开来：一段至少待 STAGE_HOLD 秒，清查刚过（黑市正换货）也不进下一段。
## 第一段例外：第一件委托办完、酬劳挑好以后桌上不再来东西，干等没有意义，挑完就进（作者 2026-12-30：“有一段时间延迟什么都没发生”）
func _next_stage() -> void:
	var idle: bool = stage == Defs.S_JOB and jobs_done >= 1
	if idle and not picks.is_empty():      # 酬劳还没挑：先挑完
		return
	if stage >= Defs.S_JOB and not idle and (stage_t < Defs.STAGE_HOLD or (paydays > 0 and pay_left > Defs.PAYDAY - Defs.STAGE_HOLD)):
		return
	var swept: bool = paydays > stage_from      # 进了这一段以后，又过了一次清查
	match stage:
		Defs.S_MEET:
			if cards.has(stranger) and cards[stranger].own:
				_died()
		Defs.S_CASE:
			if hub != -1 and owned(hub):
				say("@log.office")
				_goto(Defs.S_TAIL)
		Defs.S_TAIL:
			if not tale.has("tailed"):
				if stage_t >= Defs.TAIL_WAIT:
					_tail()
			elif naming.is_empty() and not my_people().any(func(p): return cards[p].has("hot")):
				_begin()
		Defs.S_JOB:
			if jobs_done >= 1:      # 第一个案子（他在为谁做事）不算在里面
				_goto(Defs.S_TAKE)
				for p in my_people():      # 第一张要去控制的卡，得是开局特工的本行
					_lead(p)
		Defs.S_TAKE:
			if tale.get("taken", 0) >= 1:      # 拿下一张就过：这一段教的就是这一下（作者 2026-12-30）
				_goto(Defs.S_HIRE)
				_scout()
		Defs.S_HIRE:
			if tale.get("trained", 0) >= 1 or tale.get("taken", 0) >= Defs.HIRE_TAKEN:
				_goto(Defs.S_PLACE)
				_pair()
		Defs.S_PLACE:
			if tale.get("crafted", 0) >= 1:      # 出素材、做成东西，这一对走通一次才往下
				_goto(Defs.S_MARKET)
				_open_market()
				var ware := _pay_card(Defs.MARKET_GIFT)      # 一件只拿来卖的东西：黑市一开张就用得上
				cards[ware].own = true
				_stow([ware], Defs.JOB_POS)
				_count("+item")
				say("@log.market")
		Defs.S_MARKET:
			if tale.get("market", 0) >= 1 or stage_t >= Defs.MARKET_WAIT:
				_goto(Defs.S_BUILD)
				_open_project()
				say("@log.project")
		Defs.S_BUILD:
			if built():      # 引导到这里为止：清查开始计时，别的组织开始露面
				_goto(Defs.S_SWEEP)
				pay_left = Defs.FIRST_PAYDAY
		Defs.S_SWEEP:
			if swept:
				_goto(Defs.S_SELL)
		Defs.S_SELL:
			if swept or tale.get("offloaded", 0) >= 1 or stage_t >= Defs.SELL_WAIT:
				_goto(Defs.S_ARMS)
				_give("item", 1, Defs.JOB_POS, "force")
				say("@log.gun")
		Defs.S_ARMS:
			if swept or (tale.get("red", 0) >= 1 and hunts.is_empty()):
				_goto(Defs.S_HOLD)
		Defs.S_HOLD:
			if swept or (tale.get("abducted", 0) >= 1 and hunts.is_empty()):
				_goto(Defs.S_DONE)


## 开战了没有：主张已经露面
func at_war() -> bool:
	return card_of.has(world.faction)


## 主张藏在它名下那几家的背后：整家拿下的够多、它名下查出来的也够多，它才露面（作者 2026-12-30）。
## 从它名下已经在板上的一家旁边出来，那几家的隶属当场连上；剩下的还是拉线上去一家一家翻
func _surface() -> void:
	if at_war() or result != "" or creed == "":      # 不看第几段。你有了自己的主张，它才把你当对手（作者 2026-12-30）
		return
	var under: Array = seats(world.faction).filter(func(o): return card_of.has(o))
	if under.size() < Defs.CAUSE_SEEN or world.orgs.filter(owned).size() < Defs.CAUSE_OWNED:
		return
	var cid := _put(world.faction, card_center(card_of[under[0]]))
	for eid in Gen.slot_edges(world, world.faction, "pos"):
		if under.has(Gen.other(world.edges[eid], world.faction)):
			seen[eid] = true
	war_t = 0.0
	_count("surfaced")
	_fx("hit", card_center(cid), card_center(cid), "")
	say(Loc.msg("log.cause", [world.objs[world.faction].name]), cid)
	_won()      # 露面以前就把它下面的全拿下了


## 开战以后，主张名下还没归你的一家隔一阵就派人来：找你从主张手里拿走的人和地方，整家归了你的也算
func _war(dt: float) -> void:
	if not at_war() or result != "":
		return
	war_t += dt
	if plot.is_empty():      # 动手以前先有人筹划：那一家里的一个人。他的卡在板上，你就看得见他要对什么下手
		if war_t < Defs.CAUSE_WAR - Defs.CAUSE_WARN:
			return
		var under: Array = seats(world.faction)
		var left: Array = under.filter(func(o): return not owned(o) and not hunts.values().any(func(x): return x.org == o and not x.hold) and not _planners(o).is_empty())
		var assets: Array = cards.keys().filter(func(c): return cards[c].own and ["person", "place"].has(cards[c].type) and cards[c].obj != -1 \
			and under.has(org_of(cards[c].obj)) and not cards[c].has("captive") and not hunts.values().any(func(x): return x.tied == c))
		if left.is_empty() or assets.is_empty():
			war_t = 0.0
			return
		var org: int = left[rng.randi_range(0, left.size() - 1)]
		var who: Array = _planners(org)
		var known: Array = who.filter(func(o): return card_of.has(o))      # 你查到过的人先轮到：查得多，才看得见
		if not known.is_empty():
			who = known
		plot = {"org": org, "boss": who[rng.randi_range(0, who.size() - 1)], "tied": assets[rng.randi_range(0, assets.size() - 1)]}
		if card_of.has(plot.boss):
			_count("warned")
			_fx("hit", card_center(card_of[plot.boss]), card_center(card_of[plot.boss]), "")
			say(Loc.msg("log.plot", [world.objs[plot.boss].name, cards[plot.tied].name]), card_of[plot.boss])
		return
	if not _planners(plot.org).has(plot.boss):      # 筹划的人被你控制住、扣住、除掉了：这一次不来了
		_count("foiled")
		say(Loc.msg("log.foiled", [world.objs[plot.org].name]))
		plot = {}
		war_t = 0.0
		return
	if war_t < Defs.CAUSE_WAR:
		return
	war_t = 0.0
	var p: Dictionary = plot
	plot = {}
	if not cards.has(p.tied) or not cards[p.tied].own or owned(p.org):
		return
	_count("war")
	_send_one(p.org, p.tied, float(Defs.HUNT[_menace(p.org)][1]), p.boss, true)      # 一次只来一个：你去惹它的时候，它才按级别成群地来
	say(Loc.msg("log.rope", [world.objs[p.org].name, cards[p.tied].name]), p.tied)


## 这一家里还能筹划动手的人：还在它手里，没被你扣着
func _planners(org: int) -> Array:
	return seats(org).filter(func(o): return world.objs[o].kind == "person" and not got.has(o) and not gone.has(o) \
		and not (card_of.has(o) and cards[card_of[o]].has("captive")))


## 这个人正在筹划的那一次，冲着你的哪张卡；没有就是 -1
func plots(cid: int) -> int:
	return int(plot.tied) if not plot.is_empty() and cards[cid].obj == plot.boss and cards.has(plot.tied) else -1


## 指挥所升到 CREED_AT 级：你自己的主张建立，只有一次。是哪一种，看哪一种氛围你得到的最多；一样多就随机
func _found() -> void:
	if creed != "" or hq_tier() < Defs.CREED_AT:
		return
	var had := func(k: String) -> int: return int(tale.get("mood_" + k, 0))
	var top: int = Defs.MOODS.keys().map(had).max()
	var tied: Array = Defs.MOODS.keys().filter(func(k): return had.call(k) == top)
	creed = tied[rng.randi_range(0, tied.size() - 1)]
	var at := card_center(card_of[hub])
	_count("founded")
	_fx("level", at, at, "")
	say(Loc.msg("log.founded", ["@fame." + str(Defs.MOODS[creed].into)]))


## 核心技术还在主张手里：开战以后它名下派来的人多几点。指挥所建成以前，大组织还不把你当对手，不算
func tech_edge(org: int) -> int:
	return Defs.CAUSE_EDGE if at_war() and built() and world.has("tech") and not got.has(world.tech) and seats(world.faction).has(org) else 0


## 开场：有人来追查你的一名特工。两个人玩也只挑一名
func _tail() -> void:
	_count("tailed")
	var kit: int = _pay_card({"what": "thing", "key": "idkit", "sub": Defs.ID_KIT})      # 这一次要用的那一本：和追查一起到
	cards[kit].own = true
	_add_to_stack(kit, _new_stack(_desk_spot()))
	var all := my_people()
	_expose(all[rng.randi_range(0, all.size() - 1)], -1)


## 黑市开张：这一栏露面，压着的卡让到旁边
func _open_market() -> void:
	if _zone_shown(1):
		return
	zones[1] = _zone_fit(1, Defs.SHOP.position + zones[1]) - Defs.SHOP.position
	var market := _new_card("place", "@market.name")
	cards[market].merge({"own": true, "does": "market"}, true)
	_make_way(1)
	_add_to_stack(market, _new_stack(Defs.MARKET_POS + zones[1]))
	if not _zone_shown(2):
		zones[2] = _zone_fit(2, Defs.ORDER_BOARD.position + zones[1]) - Defs.ORDER_BOARD.position


## 左栏眼下写哪几句：只写用得上的。有人来查、有人被扣着，才讲怎么应付
func lesson() -> Array:
	var who: String = str(world.objs[world.faction].name)
	if stage == Defs.S_TAIL:
		var hot_: Array = my_people().filter(func(p): return cards[p].has("hot"))
		who = str(naming[0].was) if not naming.is_empty() else str(cards[hot_[0]].name) if not hot_.is_empty() else ""
	var out: Array = []
	for i in Loc.count("stage.%d.text" % stage):
		if _says(i):
			out.append(Loc.msg("stage.%d.text.%d" % [stage, i], [Loc.tx(who), Defs.LEVEL_CAP[1], Defs.GOODS_SALE, Defs.CREED_AT]))
	if stage == Defs.S_TAKE and tale.get("taken", 0) == 0 and _goal() != -1 and not my_people().is_empty():      # 第二段：照着眼前这张卡说，谁够、够几点、叠上去
		var goal := _goal()
		var best: Array = [my_people()[0], 0, ""]
		for p in my_people():
			for r in tally(goal, [p]):
				if r[0] == p and int(r[1]) > int(best[1]):
					best = [p, int(r[1]), str(r[3])]
		var key: String = "lesson.take.short" if int(best[1]) < price(goal) else "lesson.take.person" if cards[goal].type == "person" else "lesson.take.other"
		out.append(Loc.msg(key, [cards[best[0]].name, int(best[1]), "@icon." + str(best[2]) if str(best[2]) != "" else "", cards[goal].name, price(goal)]))
	if stage == Defs.S_HIRE:      # 第三段：新人等着受训、还缺带教的，点名说是谁
		for c in cards:
			if cards[c].own and cards[c].has("train") and training(cards[c].stack) == -1 and _tutor(c) != -1:
				out.append(Loc.msg("lesson.hire.tutor", [cards[_tutor(c)].name, cards[c].name]))
				break
	if at_war() and stage != Defs.S_DONE and out.size() < 3:      # 主张露面得早：这时候就说怎么算赢
		out.append(Loc.msg("stage.%d.text.0" % Defs.S_DONE, [Loc.tx(who)]))
	if stage == Defs.S_DONE and creed != "" and not at_war():      # 自己的主张有了，对手的还没查出来
		out.append("@lesson.cause")
	if stage >= Defs.S_SWEEP and not hunts.is_empty():
		var held_: bool = hunts.values().any(func(h): return h.hold)
		out.append("@lesson.held" if held_ else "@lesson.hunt.0")
		if not held_:
			out.append("@lesson.hunt.1")
	return out


func _says(i: int) -> bool:
	match stage:
		Defs.S_CASE:      # 一步一句：查他 → 交案子 → 查事务所 → 安全屋 → 保安
			var here := func(sub: String) -> bool: return cards.values().any(func(c): return c.sub == sub and not c.own and c.obj != -1 and org_of(c.obj) == hub)
			return i == (0 if not card_of.has(hub) else 1 if not job.is_empty() else 3 if here.call("@house.sub") else 4 if here.call(Defs.CLERK) else 2)
		Defs.S_TAIL:      # 刚到手 → 有人来查 → 正躲着 → 取名
			if not tale.has("tailed"):
				return i == 0
			if not naming.is_empty():
				return i == 3
			return i == (2 if stacks.values().any(func(s): return s.has("lay")) else 1)
		Defs.S_SWEEP:      # 先讲清查；清查过了，黑市上了货，再讲买
			return i == 2 or i == (1 if paydays > stage_from else 0)      # 第三句（黑市开始收素材）一直在
		Defs.S_DONE:      # 主线：扩建到 CREED_AT 级，建立自己的主张 → 对手露面，说怎么算赢。露面以前不提它的名字
			return i == 2 or (i == 0 and at_war()) or (i == 1 and creed == "")
	return true


## 受训还缺带教的特工时，该叠上去的那一名（不缺、没有就是 -1）
func _tutor(pupil: int) -> int:
	if stacks[cards[pupil].stack].cards.any(func(c): return my_people().has(c) and c != pupil and not cards[c].has("train")):
		return -1
	var free: Array = my_people().filter(func(p): return p != pupil and not cards[p].has("train"))
	return free[0] if not free.is_empty() else -1


## 第二段叫玩家去拿的那一张：板上最好拿的（没有就是 -1）
func _goal() -> int:
	var goal := -1
	for c in cards:
		if takeable(c) and not _hidden(c) and not hunts.has(c) and not cards[c].has("offer") and (goal == -1 or price(c) < price(goal)):
			goal = c
	return goal


## 左栏眼下说的那一步，要玩家看桌上的哪几处：[[卡, "card" 整张 / "pin" 右上角的图钉]]，[-1, "pay"] 是左栏的数。
## 已经在做了就不再指；开场以后每一段只指新来的那一样，碰过就停
func hints() -> Array:
	var out: Array = []
	if result != "":
		return out
	var idle := func(cid: int) -> bool: return bars(cards[cid].stack).is_empty() and not links.values().any(func(l): return l.b == cid)
	var find := func(want: Callable) -> int:
		for c in cards:
			if want.call(c) and not _hidden(c):
				return c
		return -1
	var card := func(cid: int) -> void:
		if cid != -1 and cards.has(cid) and not _hidden(cid):
			out.append([cid, "card"])
	var dig := func(cid: int) -> void:      # 去查这张卡：图钉和它
		if cid != -1 and idle.call(cid) and not open_slots(cid).is_empty():
			for p in my_people().filter(can_go):
				out.append([p, "pin"])
			card.call(cid)
	var send := func(cid: int, with: Callable) -> void:      # 去拿这张卡：先叠特工，再叠东西
		if cid == -1 or not idle.call(cid):
			return
		var there: bool = stacks[cards[cid].stack].cards.any(func(c): return my_people().has(c))
		card.call(find.call(with) if there else my_people()[0])
		card.call(cid)
	var on_shelf := func(key: String) -> int: return find.call(func(c): return cards[c].own and cards[c].get("method", "") == key)
	var den: int = find.call(func(c): return cards[c].own and cards[c].does == "house")
	if my_people().is_empty() or (stage >= Defs.S_SELL and stage_t > Defs.HINT_TIME):
		return out
	match stage:
		Defs.S_MEET:
			if cards.has(stranger):
				send.call(stranger, func(_c): return false)
		Defs.S_CASE:
			match range(5).filter(_says).front():
				0: dig.call(stranger)
				1:
					for c in answers():
						card.call(c)
					card.call(job.card)
				2: dig.call(card_of[hub])
				3: send.call(find.call(func(c): return not cards[c].own and cards[c].does == "house"), func(c): return cards[c].own and cards[c].type == "item" and base(c) == c)
				4: send.call(find.call(func(c): return not cards[c].own and cards[c].sub == Defs.CLERK), func(c): return cards[c].own and cards[c].type == "cash" and cards[base(c)].own)
		Defs.S_TAIL:
			if _says(1) and den != -1:
				for p in my_people():
					if cards[p].has("hot"):
						card.call(p)
				for k in cards:      # 蛰伏要带的那一本
					if cards[k].own and cards[k].sub == Defs.ID_KIT and base(k) != den:
						card.call(k)
				card.call(den)
		Defs.S_JOB:
			for sid in picks:
				card.call(stacks[sid].cards[0])
			if not answers().is_empty():
				for c in answers():
					card.call(c)
				card.call(job.card)
			elif not job.is_empty() and card_of.has(job.subject):
				dig.call(card_of[job.subject])
		Defs.S_TAKE:
			for sid in picks:
				card.call(stacks[sid].cards[0])
			var goal := _goal()
			if tale.get("taken", 0) == 0 and goal != -1 and idle.call(goal):      # 一直指着，拿下为止
				card.call(goal)
		Defs.S_HIRE:
			var pupil: int = find.call(func(c): return cards[c].own and cards[c].has("train"))
			var half: int = find.call(func(c): return recruit_price(c) > 0)
			var star: int = find.call(func(c): return takeable(c) and cards[c].has("able") and vetted(c))
			if pupil != -1:
				if training(cards[pupil].stack) == -1:
					card.call(pupil)
					card.call(den)
					card.call(_tutor(pupil))      # 还缺带教的：把你的特工也圈出来
			elif half != -1 or star != -1:
				var who: int = half if half != -1 else star
				if idle.call(who):
					card.call(who)
			else:      # 还没查清谁有资质：一直指着图钉和那个人，叫他拉线去查
				dig.call(find.call(func(c): return not cards[c].own and cards[c].has("able") and not vetted(c)))
		Defs.S_PLACE:
			if tale.get("worked", 0) == 0:
				card.call(find.call(func(c): return cards[c].own and cards[c].type == "place" and Defs.WORKS.has(cards[c].does) and idle.call(c)))
			elif tale.get("crafted", 0) == 0:      # 素材有了：指给他车间
				card.call(find.call(func(c): return cards[c].own and cards[c].type == "place" and str(cards[c].does).begins_with("shop_") and idle.call(c)))
		Defs.S_MARKET:
			var stall: int = find.call(func(c): return cards[c].does == "market")
			if tale.get("market", 0) == 0 and stall != -1 and idle.call(stall):
				card.call(find.call(func(c): return cards[c].own and cards[c].type == "item" and Defs.WORTH.has(cards[c].sub)))
				card.call(stall)
		Defs.S_SWEEP:
			if _says(0):
				out.append([-1, "pay"])
			elif tale.get("shopped", 0) == 0:
				card.call(find.call(func(c): return cards[c].has("offer")))
		Defs.S_BUILD:
			if tale.get("stored", 0) == 0:
				card.call(find.call(func(c): return cards[c].does == "project" and idle.call(c)))
		Defs.S_SELL:
			if tale.get("offloaded", 0) == 0:
				card.call(on_shelf.call("offload"))
		Defs.S_ARMS:
			if tale.get("method_kill", 0) == 0:
				card.call(on_shelf.call("kill"))
		Defs.S_HOLD:
			if tale.get("method_abduct", 0) == 0:
				card.call(on_shelf.call("abduct"))
		Defs.S_DONE:
			dig.call(card_of.get(world.faction, -1))
	return out


## 事务所这一小家：陌生男人在它里面做事，它名下一处安全屋、一个留守的保安。都是真相图里的对象和线，和别的组织一样查、一样拿
func _office() -> Array:
	var man: int = cards[stranger].obj if cards.has(stranger) else -1
	hub = Gen._obj(world, "org", "@office.name", "office")
	world.objs[hub].does = "office"
	world.objs[hub].level = 1
	var den := Gen._obj(world, "place", "@house.name", "@house.sub")
	world.objs[den].does = "house"
	world.objs[den].extra = Defs.SEAT_EXTRA
	world.objs[den].pin = true      # 安全屋一开始就钉着
	var clerk := Gen._obj(world, "person", "@clerk.name", Defs.CLERK)
	world.objs[clerk].icons = {"force": 1}
	world.objs[clerk].extra = Defs.SEAT_EXTRA
	var eid := -1
	if man != -1:
		eid = Gen._edge(world, "works", man, hub, "")
	Gen._edge(world, "owns_p", hub, den, "直接名下")
	Gen._edge(world, "works", clerk, hub, "")
	return [man, eid, den, clerk]


## 接上头了，他死了。什么都没留在你手上：他的卡留在线索板上，他的死是第一个案子（他在为谁做事）
func _died() -> void:
	var c: Dictionary = cards[stranger]
	var made := _office()
	c.own = false
	c.dead = true
	got[c.obj] = true      # 他那个位置空了
	for k in ["taken", "taken_person", "inside", "bought", "grown"]:      # 接头不算进后面几段的进度
		tale.erase(k)
	_to(c.stack, _board_spot(board_rect().get_center()))
	_act("kill", stranger, card_center(stranger))
	say("@log.died")
	var cid := _new_card("job", str(Defs.TEMPLATES["who"].short))
	_add_to_stack(cid, _new_stack(Defs.JOB_POS))
	job = {"card": cid, "tpl": "who", "subject": c.obj, "bring": false, "day": paydays, "all": {hub: made[1]}, "case": true}
	_goto(Defs.S_CASE)


## 事务所归你了，追查也甩掉了：开始接外面的委托
func _begin() -> void:
	for k in ["taken", "taken_person", "taken_place", "taken_item", "inside", "bought", "grown"]:      # 开场做过的不算进后面几段的进度，不然后面的段会一起跳过去
		tale.erase(k)
	for obj in seats(hub) + [hub]:
		gone[obj] = true      # 以后的委托不会问到自己家
	_count("$case", Defs.START_CASH)
	_give("cash", Defs.START_CASH, Defs.DESK)
	job_t = 0.0
	if job.is_empty():      # 第一个案子还没交：留着，交了才来下一件。委托不会自己办成
		_next_job()
	say("@log.begin")
	_goto(Defs.S_JOB)


## 测试和自测用：跳过开场，直接到事务所归你、第一件委托来了
func skip_intro() -> void:
	if stage >= Defs.S_JOB:
		return
	if stage == Defs.S_MEET:
		cards[stranger].own = true
		_died()
	if not job.is_empty():
		_remove_card(job.card)
		job = {}
		_give("cash", Defs.CASE_CASH, Defs.DESK)
	for obj in seats(hub) + [hub]:
		var cid: int = _put(obj, board_rect().get_center()) if not card_of.has(obj) else card_of[obj]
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
## 招募那一段：线索板上放出第一个有底子的人，提示可以把他劝过来。那家没有这样的人，就让一个人有
## 第四段：第一家出素材的地点和它的车间，还没露面的摆到板上。一对都拿得到，才走得通“出素材、做成东西”
func _pair() -> void:
	for obj in seats(world.orgs[0]):
		var does: String = str(world.objs[obj].get("does", ""))
		if (does.begins_with("src_") or does.begins_with("shop_")) and not card_of.has(obj) and not gone.has(obj):
			_put(obj, board_rect().get_center())


func _scout() -> void:
	var pool: Array = seats(world.orgs[0]).filter(func(o): return world.objs[o].kind == "person" and not gone.has(o) and not got.has(o) and not (card_of.has(o) and cards[card_of[o]].own))
	if pool.is_empty():
		return
	var able: Array = pool.filter(func(o): return world.objs[o].get("able", false))
	var obj: int = able[0] if not able.is_empty() else pool[0]
	world.objs[obj].able = true
	var cid: int = card_of[obj] if card_of.has(obj) else _put(obj, board_rect().get_center())
	cards[cid].able = true
	say("@log.talent")      # 不点名：是谁，要查清了才知道


func _lead(person: int) -> void:
	var icon: String = cards[person].icons.keys()[0]
	var kind: String = Defs.ICONS[icon].on[0]
	var fits := func(obj: int) -> bool:      # 他那一行的卡，而且这张卡的身份认他这一样（Defs.TAKES）
		return world.objs[obj].kind == kind and not Defs.ACCOUNTS.has(world.objs[obj].sub) and not gone.has(obj) and org_of(obj) == world.orgs[0] \
			and Defs.accepts(kind, str(world.objs[obj].sub)).has(icon)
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
			_put(obj, board_rect().get_center())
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
		if c.own and c.obj == hub and creed != "":
			out.append(Loc.msg("note.creed", ["@fame." + str(Defs.MOODS[creed].into)]))
		var hid: int = all.filter(func(o): return not card_of.has(o) and not got.has(o)).size()
		if hid > 0 and not c.own:
			out.append(Loc.msg("note.unseen", [hid]))
	elif hunts.has(cid):
		out.append(Loc.msg("note.hold" if hunts[cid].hold else "note.hunt.unknown" if unknown(cid) else "note.hunt." + _aim(cid), [world.objs[hunts[cid].org].name, cards[hunts[cid].tied].name]))
	elif c.has("marked"):
		out.append("@note.marked")
	elif c.has("method"):
		out.append(Loc.msg("note.method." + str(c.method), [int(c.rank), int(round(loud(cid) * 100.0))]))
	elif c.does == "project" and c.has("plan"):
		out.append("@note.plan")
	elif c.has("shop"):
		out.append(Loc.msg("note.shop", [int(c.shop), int(Defs.SHOP_TIERS[int(c.shop) - 1].offers), int(Defs.SHOP_TIERS[int(c.shop) - 1].orders)]))
	elif c.does == "project":
		out.append(Loc.msg("note.project", [hq_tier() + 1, org_cap(), org_cap(hq_tier() + 1)]))
		if creed == "" and hq_tier() + 1 == Defs.CREED_AT:
			out.append("@note.project.creed")
	elif c.has("buzz"):
		out.append("@note.buzz." + str(c.buzz))
		if Defs.BUZZ[c.buzz].has("mood"):
			out.append(Loc.msg("note.buzz_mood", ["@mood." + str(Defs.BUZZ[c.buzz].mood)]))
	elif c.has("dead"):
		out.append("@note.dead")
	elif c.has("captive"):
		out.append(Loc.msg("note.captive_able" if c.has("train") else "note.captive", [int(Defs.RANSOM_WAIT)]))
	elif c.has("train"):
		out.append(Loc.msg("note.train", [int(Defs.TRAIN_TIME * points(cid))]))
	elif c.has("foe") and not c.own:
		out.append("@note.foe")
	if c.type == "item" and Defs.VAULTS.has(c.sub) and not c.own:
		out.append("@note.vault")
	if c.sub == Defs.OFFSHORE and not c.own:
		out.append("@note.offshore")
	if plots(cid) != -1:
		out.append(Loc.msg("note.plot", [cards[plots(cid)].name]))
	if c.sub == Defs.CAUSE_TECH and not c.own:
		out.append("@note.cause_tech")
	if c.sub == Defs.DOSE:
		out.append("@note.dose")
	elif Defs.QUIET.has(c.sub):
		out.append("@note.quiet")
	if c.sub == Defs.PRIMER:
		out.append("@note.primer")
	if Defs.TIES.has(c.sub):
		out.append("@note.tie." + str(Defs.TIES[c.sub]))
	if Defs.CHEM_OF.has(c.sub):
		out.append(Loc.msg("note.chem", [int(Defs.CHEM_OF[c.sub])]))
	if Loc.has("note." + Defs.thing_of(c.sub), "zh"):      # 有名字的东西各有各的用法（Defs.THINGS）
		out.append("@note." + Defs.thing_of(c.sub))
	if c.has("done"):
		out.append("@note.done")
	for k in c.get("boosts", {}):
		out.append(Loc.msg("note.boosted", ["@thing." + str(k)]))
	if c.own and Defs.WORKS.has(c.does):      # 这种地方做成过什么：列出来，不用背
		for tag in tried:
			if tag.get_slice("|", 0) == c.does:
				out.append(Loc.msg("note.tried", [" + ".join(tried[tag].needs.keys().filter(func(k): return k != "person").map(func(k): return _need_text(k, int(tried[tag].needs[k])))), tried[tag].name]))
	if outlaw(cid) and not c.has("foe"):
		out.append(Loc.msg("note.outlaw", ["@fame." + str(Defs.MOODS[Defs.OUTLAW_FAME].into)]))
	elif c.has("double"):
		out.append("@note.double" if int(c.double) != -1 else "@note.double_free")
	elif c.type == "person" and not vetted(cid) and not c.has("dead"):      # 死人谈不上资质
		out.append("@note.unvetted")
	elif recruit_price(cid) > 0:
		out.append(Loc.msg("note.able_mine", [recruit_price(cid)]))
	elif c.type == "person" and c.has("able") and c.has("staff"):
		out.append("@note.able")
	elif c.type == "person" and c.has("staff") and not hunts.has(cid):
		out.append("@note.staff")
	if c.own and c.type == "person" and my_people().has(cid):
		out.append(Loc.msg("note.xp" if points(cid) < level_cap() else "note.xp_cap" if not built() else "note.xp_top", [int(c.get("xp", 0)), xp_need(cid), level_cap()]))
		if c.has("second") and c.icons.size() < Defs.SKILLS_MAX:
			out.append(Loc.msg("note.second", ["@icon." + str(c.second)]))
	if locked(cid):
		out.append("@note.locked")
	if c.own and c.has("hot"):
		out.append("@note.hot_person" if my_people().has(cid) else "@note.hot")
	if watched(cid):
		out.append("@note.watch")
	if c.has("offer") and c.has("must"):
		out.append(Loc.msg("note.must", ["@fame." + str(Defs.MOODS[c.must].into)]))
	if c.has("free"):
		out.append("@note.free")
	if c.has("offer") and c.has("fame"):
		out.append(Loc.msg("note.fame_eases", ["@fame." + str(Defs.MOODS[c.fame].into)]))
	if c.own and c.type == "org" and c.obj != hub and c.obj != world.faction and not built():
		out.append("@note.org_wait")
	if c.type == "org" and not c.own and waiting_orgs().has(c.obj):
		out.append(Loc.msg("note.org_full", [my_orgs().size(), org_cap()]))
	if c.own and c.type == "org" and c.obj != hub and not manage.values().has(cid):
		out.append("@note.unmanaged")
	if c.own and c.type == "person" and manage.has(cid) and cards.has(manage[cid]):
		out.append(Loc.msg("note.manages", [cards[manage[cid]].name]))
	if can_name(cid):
		out.append("@note.rename")
	if c.own and ((c.type == "org" and not c.obj in [hub, world.faction]) or (c.type == "place" and not c.has("pin") and not c.does in ["market", "order", "project"] and not c.has("buzz"))) \
			and cards.values().any(func(m): return m.own and m.get("method", "") == "offload"):      # 手里有脱手：眼下卖得几张
		out.append(Loc.msg("note.resale_org" if c.type == "org" else "note.resale", [resale(cid)]))
	if c.own and c.type == "person" and my_people().has(cid) and not c.has("train") and pay_left >= 0.0:
		out.append(Loc.msg("note.cover", [points(cid)]))
	if takeable(cid) and c.has("offer"):
		out.append(Loc.msg("note.offer", [price(cid)]))
	elif takeable(cid):
		out.append(Loc.msg("note.price", [price(cid), solid(cid), open_slots(cid).size()]))
		var inn := my_people().filter(func(p): return tied(p, cid)).map(func(p): return cards[p].name)
		if not inn.is_empty():
			out.append(Loc.msg("note.inside." + str(c.type), ["、".join(inn)]))
	for h in hunts.values():
		if h.tied == cid:
			out.append(Loc.msg("note.tied", [world.objs[h.org].name]))
	return "\n".join(out)


## 配方里的一样东西怎么写：「2 零件」。用中文原文拼，界面再翻译
func _need_text(k: String, n: int) -> String:
	var name_: String = Defs.MATS[k] if Defs.MATS.has(k) else "现金" if k == "cash" else str(Defs.MADE[k.trim_prefix("a.")])
	return name_ if n == 1 else "%d %s" % [n, name_]


## 一种做法画成一行：要什么 → 出什么。人不画，每处都要
func _recipe_row(row: Dictionary, base: int) -> Array:
	var line: Array = []
	for k in row.needs:
		var n := int(row.needs[k])
		var pic: String = {"goods": "supplies", "money": "cash", "cash": "cash", "item": "item", "fake": Defs.FAKE}.get(k, Defs.MATS.get(k, Defs.ICONS[k.trim_prefix("a.")].pic if k.begins_with("a.") else ""))
		if pic != "":
			line.append([pic, "" if n == 1 else n])
	line.append(["arrow", ""])
	var n := int(row.get("n", 1))
	match str(row.out):
		"goods": line.append([Defs.MATS.get(row.get("mat", ""), "supplies"), "" if n == 1 else n])
		"cash": line.append(["cash", int(cards[base].get("pays", n + (1 if boosted(base, "ticker") and row.needs.has("item") else 0)))])
		"item": line.append([row.get("made", Defs.ICONS[row.icon].pic), ""])
		"thing": line.append([Defs.THINGS[row.key].sub, "" if n == 1 else n])
		"better": line.append([Defs.ICONS[row.icon].pic, "+%d" % int(row.add)])
		"point": line.append(["xp", "+1"])
	return line


func _face(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	var row: Array = []
	if c.type == "person":
		var has_ := skills(cid)
		var many: bool = has_.values().reduce(func(a, b): return a + b, 0) > 4
		for k in has_:
			for i in (1 if many else has_[k]):
				row.append([Defs.ICONS[k].pic, has_[k] if many else ""])
	elif c.icon != "":
		var lots := worth(cid) > 4      # 和人一样：多了就画一个图标加数字
		for i in (1 if lots else worth(cid)):
			row.append([Defs.ICONS[c.icon].pic, worth(cid) if lots else ""])
	elif c.has("method"):      # 方法要什么，画在卡上：一名特工，和它要的那一样
		row.append(["person", "" if Defs.METHODS[c.method].icon == "" else "+"])      # 「人 + 武力」是要什么，不是它带几点：方法自己 0 点
		if Defs.METHODS[c.method].icon != "":
			row.append([Defs.ICONS[Defs.METHODS[c.method].icon].pic, ""])
	elif Defs.WALLETS.has(c.sub):      # 收纳的卡：存了几张、最多几张
		var w: Dictionary = Defs.WALLETS[c.sub]
		row.append(["cash" if w.keeps == "cash" else str(Defs.WORKS[w.row.does].made), "%d/%d" % [int(c.get("holds", 0)), int(w.cap)]])
	elif Defs.ACCOUNTS.has(c.sub):      # 账户：里面有几张现金。别的东西不出点数，也不写数
		row.append(["cash", worth(cid) * (Defs.OFFSHORE_TIMES if c.sub == Defs.OFFSHORE else 1)])
	var rows: Array = [] if row.is_empty() else [row]
	if c.type == "place" and Defs.WORKS.has(c.does):      # 地点要什么、出什么：照 WORKS 里那一行画
		var now := recipe(c.stack) if c.own and c.stack != -1 and stacks.has(c.stack) and stacks[c.stack].cards[0] == cid else {}
		if not now.is_empty():      # 放齐了：画眼下做的这一种
			rows = [_recipe_row(now, cid)]
		elif Defs.WORKS[c.does].has("shop"):      # 车间：放什么出什么要自己试，只画它出哪一种属性的东西
			rows = [[["supplies", "1-3"], ["arrow", ""], [Defs.ICONS[Defs.WORKS[c.does].shop].pic, ""]]]
		else:
			rows = rows_of(cid).map(func(w): return _recipe_row(w, cid))
	elif c.does == "project":      # 筹建：要哪几种属性，每一种喂了几点、一共要几点。一行两种
		var ns: Array = c.need.keys().map(func(k): return [Defs.ICONS[k].pic if Defs.ICONS.has(k) else str(Defs.NEED_PICS[k]), "%d/%d" % [mini(int(c.put.get(k, 0)), int(c.need[k])), int(c.need[k])]])
		for i in range(0, ns.size(), 2):
			rows.append(ns.slice(i, i + 2))
	elif c.has("buzz"):      # 热点：每一样投了几份、一共要几份
		rows = buzz_fill(cid, stacks[c.stack].cards.slice(1)).map(func(f): return f.of.slice(0, -1).map(func(k): return [_buzz_pic(k), ""]) + [[_buzz_pic(f.of[-1]), "%d/%d" % [f.got, f.need]]])
	elif Defs.TRAINS.has(c.does):
		rows = [[["person", 2], ["cash", ""], ["arrow", ""], ["person", ""]]]
	if c.type == "org":
		rows = [[["people", "%d/%d" % [seats(c.obj).filter(func(o): return got.has(o)).size(), seats(c.obj).size()] if not (c.sub == "office" and c.own) else str(inside(cid).size())]]]
		var unseen: int = seats(c.obj).filter(func(o): return not card_of.has(o) and not got.has(o)).size()
		if unseen > 0 and not c.own:      # 还有几个位置没翻出来
			rows[0].append(["unseen", unseen])
		if not c.own and waiting_orgs().has(c.obj):      # 整家拿下了，名额却满了：指挥所的图标加名额
			rows.append([["org", "%d/%d" % [my_orgs().size(), org_cap()]]])
		var box: Dictionary = carries(cid)      # 收起来：画出里面一共带着什么
		box = _attrs(box)
		var ks: Array = box.keys()
		ks.sort_custom(func(x, y): return box[x] > box[y])      # 多的在前；一行两样，放得下
		if rows.size() > 1 and not ks.is_empty():      # 已经有一行在讲它能造什么：最多的那一样并到第一行，别的不画，免得画出卡外
			rows[0].append([Defs.ICONS[ks[0]].pic, box[ks[0]]])
			ks = []
		for i in range(0, ks.size(), 2):
			rows.append(ks.slice(i, i + 2).map(func(k): return [Defs.ICONS[k].pic, box[k]]))
	if c.type == "person" and c.has("able") and c.has("staff") and vetted(cid):      # 有底子的标记：摸透了才画。第二次说服的价画在卡头上，和别人的卡一样
		rows.append([["candidate", ""]])
	if c.has("train"):      # 受训要什么，画在他身上：一处地点、一名特工、几张现金。要多久写在说明面板里，卡面不写时间
		rows.append([["place", ""], ["person", ""], ["cash", points(cid)]])
	if c.has("boosts") and c.type != "place":      # 正管着用的东西
		rows.append(c.boosts.keys().map(func(k): return [Defs.THINGS[k].sub, ""]))
	elif c.has("boosts") and not rows.is_empty():
		rows = [rows[0], c.boosts.keys().map(func(k): return [Defs.THINGS[k].sub, ""])]
	var sub: String = c.sub
	if c.type == "org":
		sub = (Defs.HQ.label if c.own and built() else Defs.OFFICE.label) if c.sub == "office" else Defs.FACTION.label if c.sub == "faction" else Defs.ORG_TYPES[c.sub].label
	elif c.type == "person" and my_people().has(cid):      # 称呼跟着身份走：能外派的是特工，答应了还没受训的是待训
		sub = Defs.TRAINEE if c.has("train") else Defs.AGENT
	elif c.type == "job":
		sub = "@job.bring" if job.bring else "@job.find"
	elif c.does == "market":
		sub = "@market.sub"
	elif c.does == "order":
		sub = "@order.sub"
	elif c.does == "house":
		sub = "@house.sub"
	elif c.has("buzz"):
		sub = "@buzz.sub"
	return [c.type, sub, rows]


## 一家组织有多大（只影响画法）：1 小、2 中、3 大，看级别。事务所、主张和别的卡是 0
func org_size(cid: int) -> int:
	var c: Dictionary = cards[cid]
	if c.type != "org" or c.obj == -1 or c.sub == "office" or c.sub == "faction":
		return 0
	var level := int(world.objs[c.obj].get("level", 0))
	return 3 if level >= Defs.RARE_ORG else 2 if level >= Defs.MID_ORG else 1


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
			return Defs.WORTH.has(c.sub) or Defs.RARE_SUBS.has(c.sub) or (c.icon != "" and (worth(cid) >= Defs.RARE_THING or Defs.QUIET.has(c.sub)))
		"org":
			if c.sub == "office":
				return built()
			return c.obj != -1 and c.sub != "faction" and int(world.objs[c.obj].get("level", 0)) >= Defs.RARE_ORG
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
		out.append([slot, Defs.SLOT_NAMES[slot], how, p, [Defs.opener(c.type, c.sub), solid(cid) - wall(cid)] if how == "lock" else []])      # 最后一项：锁着的要哪种图标、几点
	return out


func snapshot() -> Dictionary:
	memo = {"org": {}, "seats": {}, "open": {}, "slot": {}, "hidden": {}}
	var out := _snapshot()
	memo = {}
	return out


func _snapshot() -> Dictionary:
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
			cs.append([cid, c.type, 0, 0, [], _lines(cid), "@hunt.unknown" if unknown(cid) else c.name, [], mark, [c.type, "", [[["unseen", ""]]]] if unknown(cid) else _face(cid)])      # 卡底不再摆带字的「?」：没翻开的就是价里那几个空心点
			var x := {}
			if c.type == "org" and c.sub == "faction":
				x.cause = true      # 主张：画法和组织不同
			if c.has("foe") and not c.own:
				x.hunter = true      # 敌对的人和来找你的人一样画：色条是红的
				x.foe = true      # 卡头上画武力加暗杀，说明里写怎么除掉他
			if plots(cid) != -1:      # 正在筹划对你动手的人：和来找你的人一样画，淡下去的是离动手还有多久
				x.hunter = true
				x.fade = clampf((Defs.CAUSE_WAR - war_t) / Defs.CAUSE_WARN, 0.0, 1.0)
			if rare(cid):
				x.rare = true      # 稀有：色条渐变，卡身上半染一层
			if org_size(cid) > 1:
				x.size = org_size(cid)      # 别人的组织有多大：中的、大的图标垫一块颜色
			if can_go(cid):
				x.go = true      # 右上角有图钉：能从他这儿拉线出去查
			if not c.own and (not open_slots(cid).is_empty() or unknown(cid)):
				x.q = open_slots(cid).size() + int(unknown(cid))      # 还有几个「?」没翻开：线能拉到它上面。身份不明的来人也算一个
			if unknown(cid):
				x.unknown = true      # 身份不明：不画他带什么、认什么
			elif c.type == "person":
				x.icons = skills(cid)
			elif c.icon != "":
				x.icons = {c.icon: worth(cid)}
			elif c.type == "org" and c.own:
				x.icons = _attrs(carries(cid))
			if hunts.has(cid):
				x.hunter = true
				x.fade = clampf(hunts[cid].left / (Defs.RANSOM_TIME if hunts[cid].hold else float(hunts[cid].get("time", Defs.HUNT_TIME))), 0.0, 1.0)      # 还剩多久动手（扣着人的：多久撕票）
				if not hunts[cid].hold:
					x.secs = ceili(hunts[cid].left)      # 离动手还有几秒：画面边上的箭头旁边写着
					if jammed(hunts[cid].tied):
						x.jam = true      # 他查的那张卡在干扰圈里：线画成受干扰的样子
				x.sent = true      # 派来查你的：说明里写怎么对付他，不写归你以后能干什么
			if c.does != "" and not (c.type == "org" and stage < Defs.S_DONE):
				x.does = c.does
			if c.has("pin"):
				x.pinned = true
			if c.has("aim") and cards.has(int(c.aim)):
				x.aim = int(c.aim)      # 猎手小屋瞄着谁：画一根线过去
			if c.has("method"):
				if idle_method(cid):
					x.idle = true      # 眼下办不成事：压暗
				x.method = c.method
				x.rank = int(c.rank)
				if c.method == "scout" and scouting(cid) != -1:
					x.scout = scouting(cid)      # 谁带着它在排查：他的卡上画一圈扫着的光
				if c.method == "trade" and trading(cid) != -1:
					x.scout = trading(cid)       # 在炒币的人：一样的一圈光
					x.turn = float(c.get("t", 0.0)) / float(Defs.TRADE.time)
			if c.has("mood"):
				x.mood = c.mood
				if c.has("left"):
					x.left = int(ceil(float(c.left)))
					x.fade = clampf(float(c.left) / Defs.MOOD_LIFE, 0.0, 1.0)      # 还剩多少：卡底下画一条
			if c.has("buzz"):
				x.buzz = c.buzz
			if cards[s.cards[0]].has("buzz"):      # 投进去的卡盖住了热点：这两样每张都带着，画在露出来的那一张上
				x.full = buzz_share(s.cards[0], s.cards.slice(1))      # 投到几成：颜色铺多高
				x.fade = clampf(float(cards[s.cards[0]].ends) / Defs.BUZZ_TIME, 0.0, 1.0)      # 还有多久收场
			if c.has("boosts"):      # 放上去的东西还管多久：画先到头的那一样
				var left_: Array = c.boosts.keys().filter(func(k): return k != "chip").map(func(k): return float(c.boosts[k]))
				if not left_.is_empty():
					x.fade = clampf(left_.min() / Defs.BOOST_TIME, 0.0, 1.0)
			if (c.has("offer") or c.has("asks")) and pay_left >= 0.0:
				x.fade = clampf(pay_left / Defs.PAYDAY, 0.0, 1.0)      # 下次清查换一批
			if c.has("hostage") and hunts.has(s.cards[0]):      # 被扣着的人盖在来人上面：多久撕票画在他身上
				x.fade = clampf(hunts[s.cards[0]].left / Defs.RANSOM_TIME, 0.0, 1.0)
			if c.has("marked"):
				x.marked = true
			if wallet(cid):
				x.tap = true      # 点一下弹出一张
			if locked(cid):
				x.idle = true     # 被黑客锁住：压暗
			if c.has("dead"):
				x.dead = true
			if c.has("captive") and c.own:
				x.captive = true      # 扣在你手里的人：卡面另画
			if c.has("double"):
				x.double = true
			if c.sub == Defs.LINE:
				x.line = true
			if c.has("offer"):
				x.offer = true      # 黑市的货：只认现金
			if can_name(cid):
				x.names = true      # 名字随你起
			if c.has("title") and not unknown(cid):
				x.title = c.title      # 称号：画在名字前面，改名不动它
			if c.own and c.type == "org" and c.obj != hub and c.obj != world.faction:
				x.wire = true      # 你的特工可以拉线到这张卡上：管这家，或者拿它当隔断
			if (c.own and c.has("hot")) or watched(cid):
				x.watch = true      # 警告条纹：别人的是警戒的卡，你的是暴露了
			if c.has("pick"):
				x.pick = true
			if c.type == "org" and not c.own and waiting_orgs().has(c.obj):
				x.wait = true      # 整家拿下了，在等名额：是你的，现在用不了
			if c.own and c.type == "person" and c.has("staff"):
				x.unaware = true      # 在组织里做事，不知道自己在替谁做事：不是特工，底色不同
			if not x.is_empty():
				ex[cid] = x
		var b: int = s.cards[0]
		if (cards[b].type == "org" or cards[b].has("dead")) and not cards[b].own and not open_slots(b).is_empty():      # 别人的组织还有没翻出来的位置：也画成「?」，拉线上去翻
			ex.get_or_add(b, {}).dots = [0, probes_left(b), 0, open_slots(b).filter(func(sl): return slot_state(cards[b].obj, sl) == "lock").size(), ""]
		if recruit_price(b) > 0:      # 你的人手里有底子的：第二次说服的价，和别人的卡一样画在头上。动武不算，所以不画武力
			var x2: Dictionary = ex.get_or_add(b, {})
			x2.dots = [recruit_price(b), 0, mini(recruit_price(b), coaxed(b, s.cards.slice(1))), 0, ""]
			x2.takes = accepts(b, []).filter(func(k): return k != "force")
			for hid in stacks:
				if stacks[hid].holder != 0 and hid != sid:
					var all_: Array = s.cards.slice(1) + stacks[hid].cards
					var on: bool = fits(stacks[hid].cards, sid) and coaxed(b, all_) > 0
					x2.get_or_add("can", {})[stacks[hid].holder] = mini(recruit_price(b), coaxed(b, all_)) if on else 0
					x2.get_or_add("use", {})[stacks[hid].holder] = [] if not on else tally(b, all_).filter(func(r): return r[1] > 0 and stacks[hid].cards.has(r[0])).map(func(r): return "cash" if cards[r[0]].type == "cash" else r[3])
		if takeable(b):
			var pw := power(b, s.cards.slice(1))
			var paid: int = maxi(pw[0], pw[1])
			var shut: int = open_slots(b).filter(func(sl): return slot_state(cards[b].obj, sl) == "lock").size()
			# 价：[实心几个, 没翻开的几个, 叠上去的点数, 其中他们在瞒的几个, 瞒着的要哪种本事]
			ex.get_or_add(b, {}).dots = [solid(b), open_slots(b).size(), paid, shut, Defs.ICONS[Defs.opener(cards[b].type, cards[b].sub)].pic if Defs.opener(cards[b].type, cards[b].sub) != "" else ""]
			if cards[b].has("foe"):
				ex[b].takes = accepts(b, [])
				if shut > 0:
					ex[b].dots[4] = "ally"      # 他瞒着的「?」，只有和他有线相连的人查得开
			var can := {}      # 谁手上拿着的那一摞，叠上来能亮到第几格
			var use := {}      # 那一摞里哪几样在它身上算点
			for hid in stacks:
				if stacks[hid].holder != 0 and hid != sid:
					can[stacks[hid].holder] = reach(b, s.cards.slice(1) + stacks[hid].cards) if fits(stacks[hid].cards, sid) else 0      # 叠不上去的一摞，一格也不亮：预告和放下是同一个判断
					var ks := {}
					if can[stacks[hid].holder] > 0:
						for r in tally(b, s.cards.slice(1) + stacks[hid].cards):
							if stacks[hid].cards.has(r[0]):
								if r[1] > 0:
									ks["cash" if cards[r[0]].type == "cash" else r[3]] = true
								if r[2] > 0:
									ks["force"] = true
						if cards[b].has("foe") and stacks[hid].cards.has(method_for(b, s.cards.slice(1) + stacks[hid].cards)):
							ks["way"] = true
					use[stacks[hid].holder] = ks.keys()
			if not can.is_empty():
				ex[b].can = can
				ex[b].use = {} if unknown(b) else use      # 身份不明：不告诉你手上哪几样算数
			if watched(b):      # 谁手上拿着的那一摞绕得过它的警戒；0 = 已经叠在上面的那些就绕得过
				var by: Array = [0] if slips(b, s.cards.slice(1)) else []
				for hid in stacks:
					if stacks[hid].holder != 0 and hid != sid and fits(stacks[hid].cards, sid) and slips(b, s.cards.slice(1) + stacks[hid].cards):
						by.append(stacks[hid].holder)
				if not by.is_empty():
					ex[b].slip = by
			if _folk().any(func(p): return tied(p, b)):
				ex[b].inside = true      # 你有人和它有线相连：能带别人进去
			if open_slots(b).any(func(s): return slot_state(cards[b].obj, s) == "lock"):
				ex[b].opens = my_people().filter(func(p): return can_open(p, b))      # 锁着的「?」谁查得开
		ss.append({"i": sid, "x": s.x, "y": s.y, "h": s.holder, "p": bars(sid), "c": cs, "w": act_at(sid)})
	var drops := {}      # 谁手上拿着的那一摞，放到哪几摞上会有事发生
	var sums := {}      # 他手上那一摞各样加起来几点
	for hid in stacks:
		if stacks[hid].holder != 0:
			drops[stacks[hid].holder] = stacks.keys().filter(func(o): return o != hid and stacks[o].holder == 0 and not _hidden(stacks[o].cards[0]) and lands(stacks[hid].cards, o))
			if stacks[hid].cards.size() > 1:
				sums[stacks[hid].holder] = total(stacks[hid].cards)
	var ls: Array = []
	for lid in links:
		ls.append([lid, links[lid].a, links[lid].b, 1.0 - links[lid].left / Defs.PROBE_TIME, "run", "", _line_of(lid)])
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
	for a in manage:      # 你的特工管着哪家：一根留着的人脉线
		if cards.has(a) and cards.has(manage[a]) and not _hidden(a) and not _hidden(manage[a]):
			ls.append([MAN_ID + a, a, manage[a], -1.0, "tie", ""])
	for h in hunts:      # 来查你的人：和派他来的那家连着
		var from_: int = int(hunts[h].org)
		if card_of.has(from_) and cards.has(h) and not _hidden(h) and not _hidden(card_of[from_]):
			ls.append([SENT_ID + h, h, card_of[from_], -1.0, "tie", ""])
	for h in hunts:
		if not hunts[h].hold:
			ls.append([HUNT_ID + h, h, hunts[h].tied, 1.0 - hunts[h].left / float(hunts[h].get("time", Defs.HUNT_TIME)), "aim", "@tag.hunt.jam" if jammed(hunts[h].tied) else "@tag.hunt", _aim_of(h)])
	var boards_ := {}
	for k in zones.size():
		if _zone_shown(k):
			boards_[k] = zone_rect(k)
	return {"scene": "table", "paused": paused, "result": result, "ts": time_scale, "t": elapsed, "log": [book_n, book.slice(-BOOK_TAIL).duplicate(true)],
		"mine": _kin(), "hints": hints(),
		"stacks": ss, "ex": ex, "drops": drops, "sums": sums, "links": ls, "jams": jams.map(func(j): return [j.x, j.y, Defs.JAM_RADIUS, clampf(j.left / Defs.JAM_TIME, 0.0, 1.0)]), "cur": cursors.duplicate(), "fx": fx.duplicate(),
		"boards": boards_, "btitle": {0: "@board.title", 1: "@shop.title", 2: "@orders.title", 3: "@buzz.sub"},
		"balls": balls.map(func(b): return [b.x, b.y, b.moving, b.holder, b.aimer]),
		"picks": [] if picks.is_empty() else [[Rect2(Defs.PICK_POS, Vector2(Defs.DESK_STEP.x * 2 + Defs.CARD_W,
			Defs.CARD_H + Defs.STRIP * (picks.map(func(id): return stacks[id].cards.size()).max() - 1))), 3]],
		"naming": naming.map(func(n): return [n.cid, n.peer, n.was, cards[n.cid].name if cards.has(n.cid) else ""]), "stage": stage, "ask": "" if job.is_empty() else _ask(), "bring": job.get("bring", false), "guide": {"title": "@stage.%d.title" % stage, "text": lesson()},
		"chart": chart(), "orgs": [my_orgs().size(), org_cap()] if stage >= Defs.S_BUILD or world.orgs.any(owned) else [], "tips": tips(), "cash": funds(), "upkeep": upkeep(), "pay": ceili(pay_left) if pay_left >= 0.0 else -1, "solved": jobs_done, "done": result != "",
		"players": maxi(1, peers.size())}


## 你这边哪张卡是哪家名下的：[[卡, 组织的卡]]。特工和人手在事务所，地点和东西在它那家。指着其中一头时才画线
func _kin() -> Array:
	var out: Array = []
	for cid in cards:
		var c: Dictionary = cards[cid]
		if not c.own or c.type == "org" or _hidden(cid):
			continue
		var org := hub if my_people().has(cid) or c.has("staff") else org_of(c.obj) if c.obj != -1 and c.type in ["place", "item"] else -1
		if org != -1 and card_of.has(org) and cards.has(card_of[org]) and cards[card_of[org]].own:
			out.append([cid, card_of[org]])
	return out


## 左栏每个数的说明，鼠标停在数上时看：{数的名字 -> 几行字}
func tips() -> Dictionary:
	var out := {}
	var traced: int = cards.values().filter(func(c): return c.own and c.has("marked")).size()
	out.cash = [Loc.msg("tip.cash", [funds()])]
	if traced > 0:
		out.cash.append(Loc.msg("tip.cash.marked", [traced]))
	if pay_left >= 0.0:
		out.cash.append(Loc.msg("tip.cash.due", [upkeep()]))
		if funds() < upkeep():
			out.cash.append(Loc.msg("tip.cash.short", [upkeep() - funds()]))
		var gain := 0
		for a in manage:
			if cards.has(manage[a]) and cards[manage[a]].own:
				gain += income(manage[a])
		out.payday = ["@tip.payday"]
		if gain > 0:
			out.payday.append(Loc.msg("tip.payday.gain", [gain]))
	out.orgs = [Loc.msg("tip.orgs", [my_orgs().size(), org_cap()])]
	for o in my_orgs():
		out.orgs.append(Loc.msg("tip.orgs.mine", [world.objs[o].name]))
	for o in waiting_orgs():
		out.orgs.append(Loc.msg("tip.orgs.wait", [world.objs[o].name]))
	var b := project()
	if b != -1:
		out.orgs.append(Loc.msg("tip.orgs.more", [org_cap(hq_tier() + 1)]))
		var gap: Dictionary = lacks(b)
		for k in gap:
			out.orgs.append(Loc.msg("tip.orgs.lack", ["@icon." + k, gap[k]]))
	if not my_orgs().is_empty() and my_orgs().size() >= org_cap() and cards.values().any(func(c): return c.own and c.get("method", "") == "offload"):
		out.orgs.append("@tip.orgs.sell")
	return out


## 组织图：一棵树。一项是 [挂在第几项下面（-1 = 最顶上）, 种类, 名字, 卡面（照 _face）, 另外的样子]。
## 最顶上是你的主张（还没建立就是事务所）；事务所下面是特工，特工下面是他管的那家，没人管的直接挂在事务所下面；
## 每一家下面是它的人手和地点（leaf：画成往下排的一列）。另外的样子：cause 主张、hot 暴露了、staff 不知情的人手。
func chart() -> Array:
	var out: Array = []
	if hub == -1 or not card_of.has(hub) or not cards[card_of[hub]].own:
		return out
	var office: int = card_of[hub]
	var at := {}      # 卡 -> 它是第几项
	if creed != "":
		out.append([-1, "org", "@fame." + str(Defs.MOODS[creed].into), ["org", "", [[["org", "%d/%d" % [my_orgs().size(), org_cap()]]]]], {"cause": true}])
	_chart_add(out, at, office, out.size() - 1, {})
	for a in my_people():
		_chart_add(out, at, a, at[office], {})
	for a in my_people():
		if manage.has(a) and cards.has(manage[a]) and not at.has(manage[a]):
			_chart_add(out, at, manage[a], at[a], {})
	for oc in cards:
		if cards[oc].own and cards[oc].type == "org" and cards[oc].obj != world.faction and not at.has(oc):
			_chart_add(out, at, oc, at[office], {})
	for cid in cards:
		var c: Dictionary = cards[cid]
		if not c.own or at.has(cid) or c.has("captive") or not ((c.type == "person" and c.has("staff")) or c.type == "place"):
			continue
		var home: int = at.get(card_of.get(org_of(c.obj), -1), -1)
		if home != -1 or c.type == "person":      # 人手都算：他那家不归你，就挂在事务所下面。地点只画归在你哪一家名下的
			_chart_add(out, at, cid, home if home != -1 else at[office], {"leaf": true})
	return out


func _chart_add(out: Array, at: Dictionary, cid: int, up: int, look: Dictionary) -> void:
	var c: Dictionary = cards[cid]
	if c.has("hot"):
		look.hot = true
	if c.type == "person" and c.has("staff"):
		look.staff = true
	var face := _face(cid)
	at[cid] = out.size()
	out.append([up, c.type, c.name, [face[0], face[1], [] if look.has("leaf") else face[2].slice(0, 1)], look])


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
	while zones.size() < 4:      # 2026-12-30 热点有自己的栏以前的存档：正摆着的那件搬进栏里
		zones.append(Vector2.ZERO)
		for b in cards:
			if cards[b].has("buzz"):
				stacks[cards[b].stack].x = -9999.0      # 先挪开，不挡自己
				zones[3] = _buzz_place() - Defs.BUZZ_ZONE.position
				_to(cards[b].stack, Defs.BUZZ_POS + zones[3])
				_make_way(3, [cards[b].stack])
	var one_mat := func(o: Dictionary, org: int) -> void:      # 2026-12-30 素材分成三种以前的存档：货场、工坊照那家的行业换成现在的
		var kindred: Dictionary = Defs.ORG_TYPES.get(world.objs[org].sub, {}) if org != -1 else {}
		if o.get("does", "") == "yard":
			o.does = "src_" + str(kindred.get("mat", "parts"))
		elif o.get("does", "") == "shop":
			o.does = "shop_" + str(kindred.get("shop", "talk"))
	for o in world.objs.values():
		if o.kind == "place":
			one_mat.call(o, org_of(o.id))
	for c in cards.values():
		if c.sub == "药剂":
			c.sub = Defs.DOSE
		if c.type == "place":
			one_mat.call(c, org_of(c.obj) if c.obj != -1 else -1)
		elif c.type == "goods" and not c.has("mat"):
			c.merge({"mat": "parts", "sub": Defs.MATS.parts, "name": "@mat.parts"}, true)
	if built():      # 2026-12-31 扩建要现金、有了花钱筹建的卡以前的存档：桌上那张扩建补上现金，该有的筹建卡摆出来
		var b := project()
		if b != -1 and hq_tier() >= 1 and not cards[b].need.has("cash"):
			cards[b].need.cash = Defs.HQ_CASH * hq_tier()
		_open_plans()
		_found()      # 2027-01-01 以前的存档：级别已经够了的，这时候建立
	rng.seed = d.rng[0]
	rng.state = d.rng[1]
	for sid in stacks:
		stacks[sid].holder = 0
	for n in naming:      # 上次在玩的人不一定还在：由主机来取
		n.peer = 1
	return true
