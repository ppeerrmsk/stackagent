extends RefCounted
## 机器人：只发意图，只看桌面上看得见的东西（价、问号、查明的线）。通关测试、--demo 和截图用。
##
## 几种打法用来回答 docs/design/two-verbs.md 第 9 节的问题：
##   plain    查清一些再拿，不碰红边，除非来人了没有别的办法
##   hasty    点数一够就拿，不先查
##   thorough 查到没有「?」才拿
##   force    能动武就动武，来了人就地拿下
##   hermit   不靠“有线相连”（只用图标对得上的人），看这条规则有没有分量

const Defs = preload("res://data/defs.gd")
const STYLES := ["plain", "hasty", "thorough", "force", "hermit"]

var st
var style := "plain"
var me := 1
var moves := 0
var cap := 99      # 最多养几名特工（通关测试的 --cap=，看人数值多少）
var said := {}
## 会犯的错（通关测试的 --human= 打开，数在 tests/human.gd）。都是 0 的时候机器人和以前一模一样，不掷骰子。
##   slip   拖歪了：这一下没放到那张卡上，落在桌面上
##   wrong  挑错了：凑一摞的时候不挑最省的，凑得出的里面随手拿一种
##   miss   没想起来：这一步漏掉一类事（躲、洗钱、拿、训练、买卖……各自掷一次）
##   notice 来了人，平均过几秒才发现
var err := {"slip": 0.0, "wrong": 0.0, "miss": 0.0, "notice": 0.0}
var rng := RandomNumberGenerator.new()
var errs := {"slip": 0, "wrong": 0, "miss": 0, "late": 0.0}      # 各犯了几次；late = 发现来人一共晚了几秒
var _noticed := {}      # 来人（卡）-> 游戏里第几秒才看见他      # 每种意图发过几次：算手速用（tests/human.gd）。drop = 拖了一次卡，link = 拉了一根线


func _init(state, style_ := "plain", peer := 1) -> void:
	st = state
	style = style_
	me = peer


# ---------------------------------------------------------------- 手

func _say(kind: String, arg: Variant = null) -> void:
	moves += 1
	said[kind] = said.get(kind, 0) + 1
	st.intent(me, kind, arg)


## 这一步漏不漏掉这一类事
func _miss() -> bool:
	if err.miss > 0.0 and rng.randf() < err.miss:
		errs.miss += 1
		return true
	return false


## 来人看见了没有（别的卡一直看得见）
func _sees(c: int) -> bool:
	if err.notice <= 0.0 or not (st.hunts.has(c) or st.cards[c].has("foe")):
		return true
	if not _noticed.has(c):
		var wait: float = -log(maxf(0.0001, rng.randf())) * err.notice
		_noticed[c] = st.elapsed + wait
		errs.late += wait
	return st.elapsed >= _noticed[c]


## 只拿起这一张：先把压在它下面的几张放到一边
func _lift(cid: int) -> void:
	var s: Dictionary = st.stacks[st.cards[cid].stack]
	var i: int = s.cards.find(cid)
	if i + 1 < s.cards.size():
		_say("take", s.cards[i + 1])
		_say("move", st._desk_spot())
		_say("drop")
	_say("take", cid)


func _onto(cid: int, target: int) -> bool:
	_lift(cid)
	if err.slip > 0.0 and rng.randf() < err.slip:      # 拖歪了：落在桌面上，下一步再来
		errs.slip += 1
		_say("move", st._desk_spot())
		_say("drop")
		return false
	_say("move", st.card_pos(target) + Vector2(4, 6))
	_say("drop")
	return st.cards.has(cid) and st.cards.has(target) and st.cards[cid].stack == st.cards[target].stack


# ---------------------------------------------------------------- 眼

func idle() -> Array:
	return st.my_people().filter(func(c): return st.can_go(c))


## 一次清查要付的掩护费：每名特工几点就几张
func payroll() -> int:
	return st.my_people().filter(func(p): return not st.cards[p].has("train")).reduce(func(n, p): return n + st.points(p), 0)


## 主张最大的那一家
func crown() -> int:
	return st.world.orgs.filter(func(o): return int(st.world.objs[o].level) == Defs.LEVELS.max())[0]


func things() -> Array:
	return st.cards.keys().filter(func(c): return st.cards[c].type == "item" and st.mine(c) and st.mine(st.base(c)) and not st.cards[c].has("method"))


## 手里闲着的、对 target 用得上的方法卡（要 g 里有人带得动）。来人用“没了”的那种，别人用“扣着”的那种；没有就是 -1
func _method(target: int, g: Array) -> int:
	var best := -1
	for c in st.cards:
		if not st.cards[c].has("method") or not st.mine(c) or st.stacks[st.cards[c].stack].cards.size() != 1:
			continue
		var d: Dictionary = Defs.METHODS[st.cards[c].method]
		if d.own or not d.on.has(st.cards[target].type) or (st.cards[target].has("foe") and d.result != "gone"):
			continue
		if best == -1 or (d.result == "gone") == (st.hunts.has(target) or st.cards[target].has("foe")):
			best = c
	return best


## 手里散着的某样素材、东西，能拿去干活的
func _loose(k: String) -> Array:
	return st.cards.keys().filter(func(c): return ["goods", "item"].has(st.cards[c].type) and st.mine(c) and int(st.carries(c).get(k, 0)) > 0 \
		and ["goods", "item"].has(st.cards[st.base(c)].type) and not (k in Defs.MATS and st.cards[c].type == "item" and st.cards[c].icon != ""))


## 你的组织：自己带点数，叠上去一起用，用完回来
func orgs() -> Array:
	return st.cards.keys().filter(func(c): return st.cards[c].type == "org" and st.mine(c) and st.stacks[st.cards[c].stack].cards.size() == 1)


func visible_targets() -> Array:
	return st.cards.keys().filter(func(c): return st.takeable(c) and not st.cards[c].has("offer") and not st._hidden(c) and st.stacks[st.cards[c].stack].cards.slice(1).all(func(k): return st.cards[k].has("hostage")))


## 手上的现金里，留出发薪的，还能花几张
func spare() -> int:
	var keep: int = payroll() if st.pay_left >= 0.0 else 0
	if st.purse().size() < keep and st.paydays >= 2:      # 反正盖不住所有人：不攒了，钱拿去办事（攒着只会每次清查被吃掉）
		return st.purse().size()
	return maxi(0, st.purse().size() - keep)


## 拿下 target 最省的一摞。cash = 最多花几张现金；没有办法就是 []
func crew_for(target: int, cash: int, red: bool) -> Array:
	var need: int = st.price(target)
	var best: Array = []
	var best_cost := 999.0
	var hands := idle()
	var sloppy: bool = err.wrong > 0.0 and rng.randf() < err.wrong      # 这一回不挑最省的
	var ways := 0
	var groups: Array = []
	for a in hands.size():
		groups.append([hands[a]])
		for b in range(a + 1, hands.size()):
			groups.append([hands[a], hands[b]])
	if hands.size() > 2:      # 两个人不够，就能出力的全上（有带路的话谁都能出力）
		var all: Array = hands if style != "hermit" else hands.filter(func(p): return not st.tied(p, target))
		var rows: Array = st.tally(target, all)
		groups.append(all.filter(func(p): return rows.any(func(r): return r[0] == p and r[1] + r[2] > 0)))
	var stuff := things().filter(func(i): return st.cards[i].sub != Defs.FAKE and (st.cards[i].sub != Defs.BOMB or style == "force")) + orgs()
	for g in groups:
		if g.is_empty():
			continue
		if style == "hermit" and g.any(func(p): return st.tied(p, target)):
			continue
		var arms: Array = stuff.filter(func(i): return st.cards[i].type == "item" and int(st.carries(i).get("force", 0)) > 0)
		var packs: Array = [[]] + stuff.map(func(i): return [i]) + ([stuff] if stuff.size() > 1 else [])
		var same := {}      # 同一种属性的几样一起带：几家组织、几件东西凑一种点数
		for r in st.tally(target, g + stuff):
			if st.cards[r[0]].type != "person" and r[1] > 0:
				same[r[3]] = same.get(r[3], []) + [r[0]]
		packs.append_array(same.values().filter(func(v): return v.size() > 1))
		if style == "force" and red and not arms.is_empty():      # 爱动武的：只带武器去（不带组织），干净的凑不够，就走武力
			packs.append(arms)
			if arms.size() > 2:
				packs.append(arms.slice(0, 2))
		for extra in packs:
			var crew: Array = g + extra
			var m := _method(target, g) if red and st.cards[target].type == "person" else -1
			for way in ([-1] if m == -1 else [-1, m]):      # 对人两条路：不带方法（谈、花钱），或者带方法（只数武力，现金补不了）
				var rows: Array = st.tally(target, crew + ([way] if way != -1 else []))
				if rows.any(func(r): return st.cards[r[0]].type != "person" and r[1] + r[2] == 0 and r[0] != way):
					continue
				var clean := 0
				var hot := 0
				for r in rows:
					clean += r[1]
					hot += r[2]
				var pays: bool = way == -1 and st.accepts(target, []).has("cash")
				var more := mini(cash, need - clean) if clean < need and pays else 0
				if style == "force" and red and hot >= need and clean < need:      # 爱动武的：武力够就不掏钱
					more = 0
				var dirty: bool = clean + more < need      # 只认同一种：干净的不够，就整个改走武力（对地点和东西，现金两边都能补）
				if dirty:
					more = maxi(0, need - hot)
					if not red or more > (cash if pays else 0) or (st.cards[target].type == "person" and way == -1):
						continue
				if 1 + crew.size() + more + int(way != -1) > Defs.STACK_MAX:      # 一摞放不下这么多张
					continue
				var cost: float = more * 1.0 + extra.reduce(func(n, i): return n + (1.5 if st.cards[i].type == "item" else 0.2), 0.0) + g.size() * 0.3 + (4.0 if dirty and style != "force" else 0.0) - (6.0 if dirty and style == "force" else 0.0)
				ways += 1
				if (rng.randi() % ways == 0) if sloppy else cost < best_cost:
					best_cost = cost
					best = crew + st.purse().slice(0, more) + ([way] if way != -1 else [])
	if sloppy and ways > 1:
		errs.wrong += 1
	return best


func take_down(target: int, crew: Array) -> void:
	crew.sort_custom(func(a, b): return _rank(a, target) < _rank(b, target))
	for c in crew:
		if not st.cards.has(target) or st.cards[target].own or not st.cards.has(c):
			return
		_onto(c, target)


## 叠的先后：和它相连的人先上，别人才算得上数
func _rank(c: int, target: int) -> int:
	if st.cards[c].type == "person":
		return 0 if st.tied(c, target) else 1
	return 2


# ---------------------------------------------------------------- 走一步。返回做了什么（"" = 没事可做）

func step() -> String:
	if st.result != "":
		return ""
	if not st.naming.is_empty():      # 蛰伏完了要取名：空着，用替他起好的那个
		_say("name", [st.naming[0].cid, ""])
		return "name"
	if not st.picks.is_empty():
		return _pick()
	if not st.job.is_empty():
		var ans: Array = st.answers().keys().filter(func(c): return not st._hidden(c) and st.stacks[st.cards[c].stack].cards.size() == 1)
		if not ans.is_empty() and (not st.job.bring or st.my_people().size() > 2):
			_onto(ans[0], st.job.card)
			return "answer"
	for p in st.my_people():      # 叠在别人的卡上却什么也没在进行（查完了、点数不够）：叫回来
		var b: int = st.base(p)
		if b != p and not st.cards[b].own and st.cards[b].type != "job" and st.stacks[st.cards[b].stack].progress == 0.0 and st.stacks[st.cards[b].stack].holder == 0:
			return _recall(p)
	for c in st.cards.keys():      # 方法卡压在自己的卡上、又什么都没在进行（用完落回去的）：拿下来。压着就带不出去，敌对的人永远除不掉
		if st.cards[c].has("method") and st.mine(c) and st.base(c) != c and st.cards[st.base(c)].own and st.cards[st.base(c)].type != "person" \
				and st.stacks[st.cards[c].stack].holder == 0 and st.stacks[st.cards[c].stack].progress == 0.0 and st.bars(st.cards[c].stack).is_empty():
			_lift(c)
			_say("move", st._desk_spot())
			_say("drop")
			return "clear"
	var did := ""
	if _siege() and not _miss():      # 指挥所被盯上：查明一个就先打发一个，不等全查明（一个个查完再动手，时间不够）
		did = _guard()
		if did != "":
			return did
	did = "" if _miss() else _identify()      # 来了身份不明的人：先查明
	if did != "":
		return did
	did = "" if _miss() else _guard()      # 有人在查指挥所：别的都放下
	if did != "":
		return did
	did = "" if _miss() else _use_things()
	if did != "":
		return did
	did = "" if _miss() else _cover()
	if did != "":
		return did
	did = "" if _miss() else _build()      # 大目标先喂饱，再去扩张
	if did == "" and not _miss():
		did = _bazaar()
	if did != "":
		return did
	did = "" if _miss() else _take()
	if did != "":
		return did
	did = "" if _miss() else _train()
	if did != "":
		return did
	did = "" if _miss() else _shop()
	if did != "":
		return did
	did = "" if _miss() else _buzz()
	if did != "":
		return did
	if st.links.is_empty() and idle().size() > 1:      # 闲着两个以上、又没人在查：先派一个去查。不然做工和卖货天天有，永远轮不到查
		did = _probe()
		if did != "":
			return did
	did = "" if _miss() else _work()
	if did != "":
		return did
	did = _leave_den()
	if did != "":
		return did
	return _probe()


## 人手少（能干活的特工不超过两名）：先招人，钱可以花得紧一些
func _few() -> bool:
	return st.my_people().filter(func(p): return not st.cards[p].has("train")).size() <= 2


## 别的都没得做了，还有人干坐在安全屋里：不暴露、不在受训、不是在躲狙击手，屋里也没有别的东西在办，就出来
func _leave_den() -> String:
	for p in st.my_people():
		var b: int = st.base(p)
		if b == p or not st.mine(b) or not Defs.TRAINS.has(st.cards[b].does) or st.cards[p].has("hot") or st.cards[p].has("train") or _sniped(p):
			continue
		if st.stacks[st.cards[b].stack].cards.slice(1).all(func(k): return k == p or st.cards[k].sub == Defs.ID_KIT):
			return _recall(p)
	return ""


## 掩护：暴露的人去安全屋躲；没人管的组织拉一根线；被追踪的现金拿去洗
func _cover() -> String:
	var dens: Array = st.cards.keys().filter(func(c): return st.mine(c) and Defs.TRAINS.has(st.cards[c].does) \
		and not st.stacks[st.cards[c].stack].cards.slice(1).any(func(k): return st.cards[k].type == "person"))
	var tailed := func(p): return st.hunts.values().any(func(h): return h.tied == p)
	var hot: Array = st.my_people().filter(func(p): return st.cards[p].has("hot") and not st.cards[p].has("train"))
	var sniped := func(p): return st.hunts.keys().any(func(h): return st.hunts[h].tied == p and st.cards[h].sub == Defs.SNIPER and _sees(h) and not st.unknown(h))      # 狙击手盯着的：只有安全屋躲得过
	hot.sort_custom(func(x, y): return (int(sniped.call(x)) * 2 + int(tailed.call(x))) > (int(sniped.call(y)) * 2 + int(tailed.call(y))))      # 有人追着的先躲，狙击手盯着的最先
	if dens.is_empty() and not hot.is_empty() and tailed.call(hot[0]) and not Defs.TRAINS.has(st.cards[st.base(hot[0])].does):      # 安全屋里坐着没人追的：让出来
		for d in st.cards.keys():
			if not (st.mine(d) and Defs.TRAINS.has(st.cards[d].does)):
				continue
			var inside: Array = st.stacks[st.cards[d].stack].cards.slice(1).filter(func(k): return st.cards[k].type == "person")
			if inside.size() == 1 and not st.cards[inside[0]].has("train") and not tailed.call(inside[0]):
				return _recall(inside[0])
	for p in hot:      # 暴露了：手上在查的先放下，去安全屋躲。指挥所正被盯着的时候不躲：人要留着对付来人
		if _siege() or not st.cards[p].has("hot") or st.cards[p].has("train") or dens.is_empty() or st.sheltered(p) or (not sniped.call(p) and st.mine(st.base(p)) and st.cards[st.base(p)].type == "place" and not st.cards[st.base(p)].has("buzz")):
			continue
		for lid in st.links.keys():
			if st.links[lid].a == p:
				_say("unlink", lid)
		if st.base(p) != p:
			_recall(p)
		if _onto(p, dens[0]):
			return "hide"
	for oc in st.cards.keys():
		if st.mine(oc) and st.cards[oc].type == "org" and st.cards[oc].obj != st.hub and st.cards[oc].obj != st.world.faction and not st.manage.values().has(oc):
			var free: Array = st.my_people().filter(func(p): return not st.manage.has(p) and not st.cards[p].has("train"))
			if not free.is_empty():
				_say("link", [free[0], oc])
				return "manage"
	# 脱手：有人在查的地点，卖掉（要手里有这种方法，安全屋和钉住的不卖）
	var offs: Array = st.cards.keys().filter(func(c): return st.mine(c) and st.cards[c].get("method", "") == "offload" and st.stacks[st.cards[c].stack].cards.size() == 1)
	if not offs.is_empty():
		var chased: Array = st.hunts.values().map(func(h): return h.tied).filter(func(c): return st.cards.has(c) and st.cards[c].type == "place" and st.mine(c) \
			and not Defs.TRAINS.has(st.cards[c].does) and not st.cards[c].has("pin") and not str(st.cards[c].does).begins_with("shop_") and st.stacks[st.cards[c].stack].cards.size() == 1)
		var free: Array = idle().filter(func(p): return st.base(p) == p and st.stacks[st.cards[p].stack].cards.size() == 1)
		if not chased.is_empty() and not free.is_empty():
			_onto(free[0], chased[0])
			_onto(offs[0], chased[0])
			return "offload"
		# 两处干同一件事的，多出来的一处卖掉
		var spare_: Array = st.cards.keys().filter(func(c): return st.mine(c) and st.cards[c].type == "place" and Defs.WORKS.has(st.cards[c].does) and not ["market", "order", "project"].has(st.cards[c].does) \
			and not Defs.TRAINS.has(st.cards[c].does) and not st.cards[c].has("pin") and not st._hidden(c) and st.stacks[st.cards[c].stack].cards.size() == 1 \
			and st.cards.keys().any(func(o): return o != c and st.mine(o) and st.cards[o].type == "place" and st.cards[o].does == st.cards[c].does))
		if not spare_.is_empty() and not free.is_empty():
			_onto(free[0], spare_[0])
			_onto(offs[0], spare_[0])
			return "offload"
		# 名额满了，外面又等着更大的一家：卖掉最小的
		var mine_: Array = st.my_orgs().filter(func(o): return st.stacks[st.cards[st.card_of[o]].stack].cards.size() == 1)
		mine_.sort_custom(func(x, y): return int(st.world.objs[x].level) < int(st.world.objs[y].level))
		var wait_: Array = st.waiting_orgs()
		if not wait_.is_empty() and not mine_.is_empty() and not free.is_empty() and int(st.world.objs[wait_[0]].level) > int(st.world.objs[mine_[0]].level):
			_onto(offs[0], st.card_of[mine_[0]])
			_onto(free[0], st.card_of[mine_[0]])
			return "sell_org"
	# 清洗：掩护费差得远、人又多，就舍掉最贵的那个（要手里有这种方法）
	var purges: Array = st.cards.keys().filter(func(c): return st.mine(c) and st.cards[c].get("method", "") == "purge" and st.stacks[st.cards[c].stack].cards.size() == 1)
	if not purges.is_empty() and st.pay_left >= 0.0 and st.pay_left < 40.0 and st.my_people().size() >= 4 and st.purse().size() * 2 < payroll():
		var loose: Array = idle().filter(func(p): return st.base(p) == p and st.stacks[st.cards[p].stack].cards.size() == 1)
		loose.sort_custom(func(x, y): return st.points(x) > st.points(y))
		if loose.size() >= 2:
			_onto(loose[-1], loose[0])
			_onto(purges[0], loose[0])
			return "purge"
	var dirty: Array = st.cards.keys().filter(func(c): return st.cards[c].has("marked") and st.mine(st.base(c)) and st.cards[st.base(c)].type == "cash")
	if not dirty.is_empty():
		var manned: Array = st.cards.keys().filter(func(c): return st.mine(c) and Defs.TRAINS.has(st.cards[c].does) \
			and st.stacks[st.cards[c].stack].cards.slice(1).any(func(k): return st.cards[k].type == "person" and not st.cards[k].has("train")) \
			and not st.stacks[st.cards[c].stack].cards.slice(1).any(func(k): return st.cards[k].has("train")))
		var hands: Array = idle().filter(func(p): return st.base(p) == p)
		if manned.is_empty() and not dens.is_empty() and hands.size() >= 2 and dirty.size() >= 2:
			_onto(hands[-1], dens[0])
			manned = [dens[0]]
		if not manned.is_empty():
			var room: int = Defs.STACK_MAX - st.stacks[st.cards[manned[0]].stack].cards.size()
			var put := 0
			if room >= mini(dirty.size(), 4):      # 一次放一把，放完去干别的；不是洗掉一张补一张地守着
				for d in dirty:
					if st.cards.has(d) and st.stacks[st.cards[manned[0]].stack].cards.size() < Defs.STACK_MAX and _onto(d, manned[0]):
						put += 1
			if put > 0:
				return "wash"
	return ""


## 身份不明的来人：看见了就派一名特工拉线查明，冲着指挥所来的、快查完的先查。没查明以前不对付他，也不知道他是不是狙击手。
## 没有闲着的人：把一个在查别的东西的人叫下来，再不行把一个在地点上干活的人叫回来
func _identify() -> String:
	var office: int = st.card_of.get(st.hub, -1) if st.hub != -1 else -1
	var marks: Array = st.hunts.keys().filter(func(h): return st.unknown(h) and _sees(h) and not st.links.values().any(func(l): return l.b == h))
	if marks.is_empty():
		return ""
	marks.sort_custom(func(x, y): return [int(st.hunts[x].tied != office), st.hunts[x].left] < [int(st.hunts[y].tied != office), st.hunts[y].left])
	for lid in st.links.keys():      # 刚查明一个的那根线还挂在他身上（接着翻他的「?」）：还有没查明的，先去查那个
		var l0: Dictionary = st.links[lid]
		if st.hunts.has(l0.b) and not st.unknown(l0.b) and st.my_people().has(l0.a):
			_say("unlink", lid)
			_say("link", [l0.a, marks[0]])
			return "identify"
	var tailed := func(p): return st.hunts.values().any(func(h): return h.tied == p)
	var free: Array = idle().filter(func(p): return not tailed.call(p))
	if free.is_empty():
		free = idle()
	if not free.is_empty():
		_say("link", [free[0], marks[0]])
		return "identify"
	for lid in st.links.keys():      # 在查别的东西的：先放下
		var l: Dictionary = st.links[lid]
		if st.my_people().has(l.a) and not st.hunts.has(l.b):
			_say("unlink", lid)
			_say("link", [l.a, marks[0]])
			return "identify"
	for p in st.my_people():      # 在地点上干活的：叫回来
		var b: int = st.base(p)
		if b != p and st.mine(b) and st.cards[b].type == "place" and not st.cards[p].has("train") and (not st.sheltered(p) or (_siege() and not _sniped(p))):      # 指挥所被盯上：躲着的也叫出来
			return _recall(p)
	return ""


## 有人在查指挥所（查到就输）
func _siege() -> bool:
	return st.hub != -1 and st.card_of.has(st.hub) and st.hunts.values().any(func(h): return h.tied == st.card_of[st.hub])


func _sniped(p: int) -> bool:
	return st.hunts.keys().any(func(h): return st.hunts[h].tied == p and st.cards[h].sub == Defs.SNIPER)


## 有人在查指挥所（查到就输）：看见了就先对付他，洗钱、做工都往后排
func _guard() -> String:
	if st.hub == -1 or not st.card_of.has(st.hub):
		return ""
	for h in st.hunts.keys():
		if st.hunts[h].tied != st.card_of[st.hub] or not st.cards.has(h) or not _sees(h) or st.unknown(h) or st.stacks[st.cards[h].stack].cards.size() > 1:
			continue
		var crew := crew_for(h, st.purse().size(), true)
		if not crew.is_empty():
			take_down(h, crew)
			return "guard"
		for p in st.my_people():      # 手头的人不够：在地点上干活的、在安全屋躲着的，都叫回来（躲狙击手的除外）
			var b: int = st.base(p)
			if b != p and st.mine(b) and st.cards[b].type == "place" and not st.cards[p].has("train") and not _sniped(p):
				return _recall(p)
	for h in st.hunts.keys():      # 冲着还在受训的人来的：他出不了安全屋，那里也放不了武器，只能把来人打发走
		var who: int = st.hunts[h].tied
		if not st.cards.has(h) or not st.cards.has(who) or not st.cards[who].has("train") or not st.takeable(h) or not _sees(h) or st.unknown(h) or st.stacks[st.cards[h].stack].cards.size() > 1:
			continue
		var crew2 := crew_for(h, st.purse().size(), true)
		if not crew2.is_empty():
			take_down(h, crew2)
			return "guard"
	return ""


## 手里的道具：用得上就放上去
func _use_things() -> String:
	var hunted: Array = st.hunts.values().map(func(h): return h.tied).filter(func(c): return st.cards.has(c) and st.mine(c) and not st._hidden(c))
	for c in things():
		if not st.cards.has(c) or st.cards[st.base(c)].type != "item":
			continue
		var key: String = Defs.thing_of(st.cards[c].sub)
		var spots: Array = []
		if Defs.BOOSTS.has(key):
			var agents: Array = st.my_people()
			spots = {"agent": agents, "own": hunted, "hunted": hunted, "place": hunted, "market": st.cards.keys().filter(func(m): return st.cards[m].does == "market"),
				"office": [st.card_of[st.hub]] if st.card_of.has(st.hub) and st.pay_left >= 0.0 and st.pay_left < 60.0 else [],
				"org": st.cards.keys().filter(func(o): return st.cards[o].type == "org" and not st.cards[o].own and not st._hidden(o) and visible_targets().any(func(t): return st.org_of(st.cards[t].obj) == st.cards[o].obj))}[Defs.BOOSTS[key]]
			spots = spots.filter(func(t): return st.boost_at(st.cards[t].stack, key) == t)
		elif key == "drone":
			spots = visible_targets().filter(func(t): return st.open_slots(t).size() >= 2)
		elif key == "idkit":
			spots = st.cards.keys().filter(func(d): return st.mine(d) and Defs.TRAINS.has(st.cards[d].does) \
				and st.stacks[st.cards[d].stack].cards.any(func(k): return st.cards[k].type == "person" and st.cards[k].has("hot")) \
				and not st.stacks[st.cards[d].stack].cards.any(func(k): return st.cards[k].sub == Defs.ID_KIT))      # 蛰伏要一本：送到有暴露的人躲着的安全屋
		elif key == "deed":
			spots = st.cards.keys().filter(func(p): return st.cards[p].own and st.cards[p].type == "place" and st.cards[p].has("hot"))
		elif key == "modular" or key == "armor":
			spots = hunted.filter(func(t): return st.cards[t].type == ("person" if key == "armor" else st.cards[t].type) and st.stacks[st.cards[t].stack].cards.size() < 6)
		elif key == "fake":
			spots = st.cards.keys().filter(func(o): return st.fences(o) and not st._hidden(o))
			for o in st.cards:
				if st.cards[o].get("asks", "") == Defs.FAKE:
					spots.push_front(o)
		if not spots.is_empty():
			_onto(c, spots[0])
			return "use"
	return ""


## 劝过来的人要受训：新人、一名带教的特工、学费，一起叠到自己的一处地点上
func _train() -> String:
	for c in st.cards.keys():      # 绑来的普通人：留着，位置才算拿掉（每一家都要拿下）；只有一张现金都没有了才拿去换赎金
		if st.cards.has(c) and st.cards[c].has("captive") and not st.cards[c].has("train") and st.mine(c) and st.purse().is_empty() \
				and st.stacks[st.cards[c].stack].cards.size() == 1 and st.purse().size() < payroll() * 2:
			var market: Array = st.cards.keys().filter(func(m): return st.cards[m].does == "market")
			if not market.is_empty():
				_onto(c, market[0])
				return "ransom"
	for c in st.cards.keys():      # 有底子的职员：再说服一次（特工叠上去，不够用现金补）
		if not st.cards.has(c) or st.recruit_price(c) == 0 or not st.mine(c) or st._hidden(c) or st.my_people().size() >= cap:
			continue
		var need: int = st.recruit_price(c)
		var on: Array = st.stacks[st.cards[c].stack].cards
		if on[0] != c:
			continue
		if st.power(c, on.slice(1))[0] >= need:
			return ""      # 在谈了，等着
		var loose: Array = st.purse().filter(func(m): return st.base(m) != c)
		if not st.accepts(c, []).has("cash"):      # 他不认现金：只能一个人的点数就够
			loose = []
			if on.size() == 1 and not idle().any(func(p): return st.power(c, [p])[0] >= need):
				continue
		if not on.slice(1).any(func(x): return st.cards[x].type == "person"):
			var talkers: Array = idle().filter(func(p): return st.power(c, [p])[0] > 0)
			if talkers.is_empty() or (st.accepts(c, []).has("cash") and loose.size() < need + payroll() * 2):
				continue
			talkers.sort_custom(func(x, y): return st.power(c, [x])[0] > st.power(c, [y])[0])
			if _onto(talkers[0], c):
				return "recruit"
			continue
		if not loose.is_empty() and _onto(loose[-1], c):
			return "recruit"
	for n in st.cards.keys().filter(func(c): return st.cards[c].has("train") and st.mine(c)):
		if st.training(st.cards[n].stack) != -1:
			continue
		if st.cards[st.base(n)].does != "house" and st.covered().size() >= cap:      # 人够了：不再送去受训
			continue
		var cost: int = st.points(n)
		var at: int = st.base(n)
		if st.cards[at].does != "house":      # 还没送去：找一处自己的地点，把上面的人先叫回来
			var places: Array = st.cards.keys().filter(func(c): return st.cards[c].does == "house" \
				and not st.stacks[st.cards[c].stack].cards.any(func(x): return st.cards[x].has("train")))
			if places.is_empty() or st.purse().size() < cost + payroll() or idle().is_empty():
				continue
			var hand: Array = st.stacks[st.cards[places[0]].stack].cards.filter(func(c): return st.cards[c].type == "person")
			if not hand.is_empty():
				return _recall(hand[0])
			if _onto(n, places[0]):
				return "train"
			continue
		var s: Array = st.stacks[st.cards[at].stack].cards
		if not s.any(func(c): return st.cards[c].type == "person" and c != n):
			if not idle().is_empty() and _onto(idle()[0], at):
				return "train"
			continue
		var tone: Array = things().filter(func(i): return st.cards[i].has("mood") and st.cards[st.base(i)].type == "item" and st.cards[i].icon != st.best_icon(n))
		if not st.cards[n].has("second") and not s.any(func(c): return st.cards[c].has("mood")) and not tone.is_empty():      # 手里有氛围或名声：放上去，定他的副属性
			tone.sort_custom(func(x, y): return int(st.cards[x].has("left")) > int(st.cards[y].has("left")))
			if _onto(tone[0], at):
				return "train"
		var loose: Array = st.purse().filter(func(c): return st.base(c) != at)
		if s.filter(func(c): return st.cards[c].type == "cash").size() < cost and not loose.is_empty():
			if _onto(loose[-1], at):
				return "train"
	return ""


## 黑市：手里有收购单要的东西就交单；别的违禁品卖掉；余钱够就买货
func _shop() -> String:
	if st.pay_left < 0.0:
		return ""
	var orders: Array = st.cards.keys().filter(func(c): return st.cards[c].has("asks") and st.stacks[st.cards[c].stack].cards.size() == 1)
	var asked: Array = orders.map(func(c): return st.cards[c].asks)
	var loose: Array = things().filter(func(c): return Defs.WORTH.has(st.cards[c].sub) and st.cards[st.base(c)].type != "place" and st.cards[st.base(c)].type != "person")
	for o in orders:
		for c in loose:
			if st.cards[c].sub == st.cards[o].asks and _onto(c, o):
				return "order"
	var market: Array = st.cards.keys().filter(func(m): return st.cards[m].does == "market")
	for c in loose:      # 没有单子收的违禁品：卖给黑市
		if not asked.has(st.cards[c].sub) and not market.is_empty() and _onto(c, market[0]):
			return "fence"
	var free := idle()
	var lack := _lacking() if free.size() < 2 else ""      # 拿不下、查不了，自己又没有做得出那一种的车间：腾一个人去买
	var shelf: Array = st.cards.keys().filter(func(c): return st.cards[c].has("offer") and st.cards[c].type == "place" and str(st.cards[c].does).begins_with("shop_") and st.stacks[st.cards[c].stack].cards.size() == 1 \
		and not st.cards.values().any(func(m): return m.own and m.does == st.cards[c].does) and st.price(c) <= st.purse().size() - payroll())
	if lack != "" and not shelf.is_empty() and free.is_empty():
		for p in st.my_people():
			if st.base(p) != p and st.mine(st.base(p)) and st.cards[st.base(p)].type == "place" and not st.cards[p].has("hot") and not st.cards[p].has("train"):
				return _recall(p)
	var kitless: bool = st.my_people().any(func(a): return st.cards[a].has("hot")) and not st.cards.values().any(func(k): return k.own and k.sub == Defs.ID_KIT)
	if free.size() < (1 if kitless or _few() or (lack != "" and not shelf.is_empty()) else 2):      # 留一个人干正事；缺护照、人手少时一个人也去买
		return ""
	var coins: Array = st.cards.keys().filter(func(c): return st.cards[c].has("marked") and st.mine(c) and st.cards[st.base(c)].type == "cash")      # 黑市收被追踪的：先花它
	coins.append_array(st.purse().filter(func(c): return st.cards[st.base(c)].type == "cash"))
	var budget: int = coins.size() - payroll() - 2      # 留够下一次清查的掩护费
	var mine_does: Array = st.cards.values().filter(func(c): return c.own and c.type == "place").map(func(c): return c.does)
	var arms: int = things().filter(func(i): return int(st.carries(i).get("force", 0)) > 0).size()
	for g in st.cards.keys():
		if not st.cards.has(g) or not st.cards[g].has("offer") or st.stacks[st.cards[g].stack].cards.size() > 1:
			continue
		var c: Dictionary = st.cards[g]
		var price: int = st.price(g)
		if price > budget:
			continue
		var fame := -1
		if c.has("fame"):      # 要名声的货：手里得有那一种
			var have: Array = things().filter(func(i): return st.cards[i].get("fame", "") == c.fame and st.cards[st.base(i)].type == "item")
			if not have.is_empty():      # 有就带上，少付一点；没有也买
				fame = have[0]
		if c.has("must"):      # 不带那一种名声不卖：没有就不买
			var have_: Array = things().filter(func(i): return st.cards[i].get("fame", "") == c.must and st.cards[st.base(i)].type == "item")
			if have_.is_empty():
				continue
			fame = have_[0]
		var want := false
		if c.type == "item" and asked.has(c.sub):      # 有单子收它：买来交单
			want = true
		elif c.type == "item" and c.sub == Defs.ID_KIT:      # 有人暴露、手里没有护照：买一本去蛰伏
			want = st.my_people().any(func(a): return st.cards[a].has("hot")) and not st.cards.values().any(func(k): return k.own and k.sub == Defs.ID_KIT)
		elif c.type == "item" and gaps().has(c.icon):      # 扩建要的
			want = true
		elif c.type == "place" and str(c.does).begins_with("shop_") and gaps().has(str(c.does).trim_prefix("shop_")) and not mine_does.has(c.does):      # 扩建要的那一种，自己还没有车间做
			want = true
		elif c.type == "item" and c.has("method"):
			want = style == "force" or budget >= price + 6
		elif c.type == "item" and int(st.carries(g).get("force", 0)) > 0:
			want = arms < (2 if style == "force" else 1)
		elif c.type == "person":
			want = st.my_people().size() < mini(5, cap)
		elif c.type == "place":
			want = not mine_does.has(c.does)
		if not want:
			continue
		if not _onto(free[-1], g):
			continue
		if fame != -1:
			_onto(fame, g)
		for coin in coins.slice(0, price):
			_onto(coin, g)
		return "buy"
	return ""


func _pick() -> String:
	var want := ["cash", "talk", "tech", "plot", "goods", "force"]
	if style == "force":
		want = ["force", "cash", "talk", "tech", "plot", "goods"]
	var b := _project()
	if b != -1:      # 筹建缺什么先挑什么
		for k in st.lacks(b):
			want.push_front(k)
	var best := -1
	var rank := 99
	for sid in st.picks:
		var c: Dictionary = st.cards[st.stacks[sid].cards[0]]
		var r: int = want.find(c.icon if c.icon != "" else c.type)
		if r == -1 or c.has("marked") or c.type == "person":      # 新花样机器人不认：排最后
			r = 50
		if r < rank:
			rank = r
			best = st.stacks[sid].cards[0]
	_say("take", best)
	_say("move", st._desk_spot())
	_say("drop")
	return "pick"


func _take() -> String:
	var all := visible_targets()
	var last: int = crown()
	all.sort_custom(func(a, b): return _worth(a, last) > _worth(b, last))
	for t in all:
		if not _sees(t) or st.unknown(t):      # 还没发现来了人；身份不明的先查明
			continue
		var hunter: bool = st.hunts.has(t) or st.cards[t].has("foe")      # 敌对的人和来人一样对付：动武
		var open: int = st.open_slots(t).filter(func(s): return st.slot_state(st.cards[t].obj, s) == "q").size()
		if not hunter and st.pay_left >= 0.0 and st.cards[t].type == "person" and st.purse().size() < payroll():
			continue      # 养不起
		if not hunter and ((style == "thorough" and open > 0) or (style in ["plain", "hermit"] and open > 1)):
			continue
		var red: bool = (style == "force" and not (hunter and st.tale.get("ropes", 0) > 6)) or hunter and style != "force" or (st.org_of(st.cards[t].obj) == last and open == 0 and st.hunts.is_empty())
		var foe: bool = st.cards[t].has("foe")      # 敌对的人：现金没用，只能动武
		var crew := crew_for(t, 0 if foe else st.purse().size() if hunter else spare(), red or foe)
		if not crew.is_empty():
			take_down(t, crew)
			return "take"
	return ""


func _worth(c: int, last: int) -> float:
	var v := {"person": 3.0, "place": 4.0, "item": 2.0}[st.cards[c].type] as float
	if st.hunts.has(c):
		v += 100.0
	if st.org_of(st.cards[c].obj) == last:
		v += 5.0 if st.stage >= Defs.S_DONE else -1.0
	return v - st.price(c) * 0.5


## 指挥所扩建还差哪几种属性
func gaps() -> Dictionary:
	var b := _project()
	return st.lacks(b) if b != -1 else {}


## 筹建卡（没有就是 -1）
func _project() -> int:
	if st.built() and st.org_cap() > st.world.orgs.size():      # 名额已经比世上的组织还多：不再扩建，人手和东西留着去拿剩下的卡（不然造了喂、喂了造，永远轮不到查和拿）
		return -1
	for c in st.cards:
		if st.cards[c].does == "project" and not st.cards[c].has("plan") and not st.cards[c].has("shop"):
			return c
	return -1


## 筹建：手里带着它要的属性的物品喂进去
func _build() -> String:
	var b := _project()
	if b == -1 or st.stacks[st.cards[b].stack].cards.size() > 1:
		return ""
	for c in st.cards.keys():
		if st.cards[c].type == "item" and st.mine(c) and st.cards[st.base(c)].type == "item" and st.stores(b, c) and _onto(c, b):
			return "build"
	if spare() > 0 and st.lacks(b).has("cash"):      # 扩建还要现金：多余的一张一张投进去，掩护费留着
		for c in st.purse():
			if st.stacks[st.cards[c].stack].cards[-1] == c and st.cards[st.base(c)].type == "cash" and st.stacks[st.cards[c].stack].holder == 0 and _onto(c, b):
				return "build"
	return ""


## 扩建黑市：指挥所的扩建不要的东西、多余的现金和素材、冷酷、币，一张一张投进去。隐士不理它
func _bazaar() -> String:
	if OS.get_environment("NO_BAZAAR") != "":
		return ""
	if style == "hermit" or not st.hunts.is_empty():
		return ""
	var jobs: Array = st.cards.keys().filter(func(c): return st.cards[c].has("shop"))
	if jobs.is_empty() or st.stacks[st.cards[jobs[0]].stack].cards.size() > 1 or st.stacks[st.cards[jobs[0]].stack].holder != 0:
		return ""
	var b: int = jobs[0]
	var hq := _project()
	if st.purse().size() < payroll() * 2 + 2:      # 手头紧：东西留着卖钱，先不扩建
		return ""
	var loose := func(c: int, type: String) -> bool:      # 闲放着的：自己一摞，或者和同类码在一起
		return st.mine(c) and st.base(c) != b and st.cards[st.base(c)].type == type and st.stacks[st.cards[c].stack].holder == 0 and st.stacks[st.cards[c].stack].cards[-1] == c
	var give: Array = st.cards.keys().filter(func(c): return st.cards[c].type != "cash" and st.stores(b, c) and loose.call(c, str(st.cards[c].type)) \
		and not (st.cards[c].type == "item" and hq != -1 and st.stores(hq, c)))      # 指挥所也要的，先给指挥所
	var lack: Dictionary = st.lacks(b)
	var have := {}
	for c in give:
		var k: String = st._feeds(b, c)
		have[k] = int(have.get(k, 0)) + (st.worth(c) if Defs.ICONS.has(k) else 1)
	have["goods"] = int(have.get("goods", 0)) - 4      # 素材留几份干活
	have["cash"] = 0 if hq != -1 and st.lacks(hq).has("cash") else spare() - payroll() - 4      # 掩护费之外再留一笔应付来人
	if lack.keys().any(func(k): return int(have.get(k, 0)) < int(lack[k])):      # 凑不齐这一级就一张都不投：投进去拿不回来
		return ""
	for c in give:
		if _onto(c, b):
			return "bazaar"
	for c in st.purse():
		if loose.call(c, "cash") and _onto(c, b):
			return "bazaar"
	return ""


## 热点：闲着的人、多余的现金和素材投进去，自己留够用的。隐士不理它
func _buzz() -> String:
	if style == "hermit" or not st.hunts.is_empty():      # 有人在查：人和钱都留着自保
		return ""
	for b in st.cards.keys():
		if not st.cards[b].has("buzz") or st.stacks[st.cards[b].stack].holder != 0:
			continue
		var on: Array = st.stacks[st.cards[b].stack].cards.slice(1)
		var led: bool = on.any(func(c): return st.cards[c].type == "person")
		var free: Array = idle() if idle().size() > 1 else []      # 留一个人干正事
		var spare_: Array = st.purse().filter(func(c): return st.cards[st.base(c)].type == "cash")
		spare_ = spare_.slice(0, maxi(0, spare_.size() - payroll() - 1))
		var stock: Array = st.cards.keys().filter(func(c): return st.mine(c) and st.base(c) != b and ((st.cards[c].type == "goods" and st.cards[st.base(c)].type == "goods") \
			or (st.cards[c].type == "item" and [Defs.MADE.tech, "虚拟货币", "血浆"].has(st.cards[c].sub) and st.cards[st.base(c)].type == "item")))
		var staked: bool = Defs.BUZZ[st.cards[b].buzz].puts.any(func(p): return p.of.has("cash"))
		for c in free + (spare_ if led or not st._buzz_led(b) else []) + stock:
			if staked and not led and st.cards[c].type == "person" and spare_.is_empty():      # 没钱可押，人也不用去
				continue
			if st.fits([c], st.cards[b].stack) and _onto(c, b):
				return "buzz"
	return ""


func _work() -> String:
	if st.stage < Defs.S_PLACE:
		return ""
	var need := _lacking()
	var b_ := _project()
	if b_ != -1:      # 筹建还缺东西：自己的车间做得出的，先做差得最多的那一种
		var gap: Dictionary = st.lacks(b_)
		var can_: Array = st.cards.values().filter(func(c): return c.own and str(c.does).begins_with("shop_")).map(func(c): return str(c.does).trim_prefix("shop_")).filter(func(k): return gap.has(k))
		can_.sort_custom(func(x, y): return gap[x] > gap[y])
		if not can_.is_empty():
			need = can_[0]
	if need == "" and st.stage == Defs.S_PLACE:      # 第四段等的是车间做出一件东西：有钱也得去做
		var shops: Array = st.cards.values().filter(func(c): return c.own and str(c.does).begins_with("shop_"))
		if not shops.is_empty():
			need = str(shops[0].does).trim_prefix("shop_")
	var poor: bool = st.purse().size() < payroll() * 1.5
	var alone: bool = _next_probe().is_empty()      # 没别的可查：只有一个人也去干活
	var rich: bool = need == "" and st.purse().size() >= payroll() * 2 + 2
	var free := idle()
	var gap_: Dictionary = gaps()
	var first := func(p): return gap_.has(str(st.cards[p].does).trim_prefix("shop_"))      # 做得出扩建要的东西的车间先用料
	for p in st.cards.keys().filter(first) + st.cards.keys().filter(func(p): return not first.call(p)):
		if not st.cards.has(p) or st.cards[p].type != "place" or not st.mine(p) or st.cards[p].has("buzz"):
			continue
		var s: Array = st.stacks[st.cards[p].stack].cards
		var hand: Array = s.filter(func(c): return st.cards[c].type == "person")
		if s.any(func(c): return st.cards[c].has("train") or st.cards[c].has("method") or (st.cards[c].type == "person" and st.cards[c].has("hot") and st.sheltered(c))):      # 在受训、在对它用方法、躲在安全屋里：别动
			continue
		if rich:      # 钱够了：把人叫回来干正事
			if not hand.is_empty() and not s.any(func(c): return st.cards[c].has("marked")):      # 正在洗钱的不叫：叫回来又会被派去，来回打转
				return _recall(hand[0])
			continue
		var does: String = st.cards[p].does
		var sell := things().filter(func(c): return st.cards[st.base(c)].type != "place" and st.carries(c).has("item") and (need == "" or st.cards[c].icon != need) and not gaps().has(st.cards[c].icon) and not (style == "force" and st.cards[c].icon == "force") and not st.cards[c].has("mood") and not Defs.WORTH.has(st.cards[c].sub) and st.cards[c].sub != Defs.ID_KIT)      # 假护照留着蛰伏用
		if sell.size() <= 2 and not poor:
			sell = []
		if ["market", "depot", "exchange"].has(does):      # 收东西的，不用人
			if not hand.is_empty() and st.job_at(st.cards[p].stack) == "" and sell.is_empty():
				return _recall(hand[0])
			if not sell.is_empty():
				_onto(sell[0], p)
				return "sell"
		elif does.begins_with("src_"):
			var pile := _loose(does.trim_prefix("src_")).size()
			if hand.is_empty() and free.size() > (0 if alone else 1) and pile < 4:
				_onto(free[-1], p)
				return "work"
			if not hand.is_empty() and (pile >= 6 or free.is_empty() and st.my_people().size() < 3 and not alone):      # 没别的可查时不叫回来：引导里常常只有一个人，叫回来又派去，一份也做不出
				return _recall(hand[0])
		elif Defs.WORKS.has(does) and does != "order":
			var did := _craft(p, need, poor, free, 1 if alone else 2)
			if did != "":
				return did
	return ""


## 在一处设施里做东西：挑眼下凑得齐、最想要的那一种，把料和人放上去
func _craft(p: int, need: String, poor: bool, free: Array, few: int) -> String:
	if st.job_at(st.cards[p].stack) != "":
		return ""
	var s: Array = st.stacks[st.cards[p].stack].cards
	var hand: Array = s.filter(func(c): return st.cards[c].type == "person")
	var rest: Array = s.slice(1).filter(func(c): return st.cards[c].type != "person")
	if not rest.is_empty():      # 上一趟剩下的：拿开，免得混进下一趟
		_lift(rest[0])
		_say("move", st._desk_spot())
		_say("drop")
		return "clear"
	var best := 0.0
	var pick: Array = []
	for row in st.rows_of(p):
		var v := _want(row, need, poor)
		if v <= best or (row.needs.has("person") and hand.is_empty() and free.size() < few):
			continue
		var bring: Array = []
		var ok := true
		for k in row.needs:
			var n := int(row.needs[k])
			if k == "person":
				continue
			var pool: Array = []
			if k == "cash" or k == "money":
				if k == "money":
					pool = st.cards.keys().filter(func(c): return st.cards[c].has("marked") and st.mine(c) and st.cards[st.base(c)].type == "cash")
				pool.append_array(st.purse().filter(func(c): return st.cards[st.base(c)].type == "cash").slice(0, maxi(0, spare() - 2)))
			else:
				pool = _loose(k)
				if k == "goods":      # 哪种最少就换哪种
					pool.sort_custom(func(a, b): return _loose(st.cards[a].mat).size() < _loose(st.cards[b].mat).size())
			for c in pool:
				if n > 0 and not bring.has(c):
					bring.append(c)
					n -= int(st.carries(c).get(k, 0))
			ok = ok and n <= 0
		if ok:
			best = v
			pick = bring
	if best <= 0.0:
		return _recall(hand[0]) if not hand.is_empty() else ""
	if hand.is_empty() and st.rows_of(p)[0].needs.has("person"):
		_onto(free[0], p)
	for c in pick:
		_onto(c, p)
	return "craft"


## 机器人有多想要这一种（0 = 不做）
func _want(row: Dictionary, need: String, poor: bool) -> float:
	match str(row.out):
		"goods":
			return 2.0 if Defs.MATS.keys().any(func(m): return _loose(m).size() in [1, 2, 3]) else 0.0
		"point":
			return 1.0 if spare() > 8 else 0.0
		"better":
			return 2.0
		"item":
			if row.has("made"):
				return 5.0 if Defs.WORTH.has(row.made) else 2.0
			var held: int = things().filter(func(i): return st.cards[i].icon == row.icon).size()
			return 4.0 if gaps().has(row.icon) else 2.5 if need == row.icon else 1.0 if poor or (held < 3 and gaps().is_empty()) else 0.0
		"thing":
			var sub: String = Defs.THINGS[row.key].sub
			if things().any(func(i): return st.cards[i].sub == sub):
				return 0.0
			if row.key == "fake":
				return 4.0 if st.cards.keys().any(func(o): return st.fences(o) and not st._hidden(o)) else 0.0
			if row.has("small"):
				return 0.5 if need != "" and Defs.THINGS[row.key].get("icon", "") == need else 0.0
			var hot: bool = not st.hunts.is_empty()
			return {"report": 3.0, "drone": 3.0, "idkit": 4.5 if st.my_people().any(func(a): return st.cards[a].has("hot")) else 3.0, "deed": 2.0, "sniper": 3.0, "modular": 2.5, "breaker": 2.0, "chip": 2.4, "stim": 2.0, "booster": 2.0, "camera": 2.0, "ransom": 2.0,
				"jammer": 2.6 if hot else 0.0, "gas": 2.6 if hot else 0.0, "ticker": 1.5, "armor": 1.2, "bomb": 2.0 if style == "force" else 0.0}.get(row.key, 0.0)
	return 0.0


## 看得见的都拿不下、也没有可查的了：还缺哪种图标（工坊能做）
func _lacking() -> String:
	if not _next_probe().is_empty():
		return ""
	for t in visible_targets():
		if crew_for(t, 99, true).is_empty():
			var takes: Array = Defs.ICONS.keys().filter(func(k): return st.accepts(t, []).has(k) and not Defs.ICONS[k].get("red", false))
			for k in takes:      # 自己的车间做得出的那一种优先
				if st.cards.values().any(func(c): return c.own and c.does == "shop_" + k):
					return k
			if not takes.is_empty():
				return takes[0]
	return ""


func _recall(who: int) -> String:
	if st.sheltered(who) and st.hunts.keys().any(func(h): return st.hunts[h].tied == who and st.cards[h].sub == Defs.SNIPER):      # 躲着狙击手的：谁叫也不出来
		return ""
	_lift(who)
	_say("move", st._desk_spot())
	_say("drop")
	return "recall"


func _probe() -> String:
	var free := idle()
	var best := _next_probe()
	if free.is_empty() or best.is_empty():
		return ""
	_say("link", [best[2], best[0], best[1]])
	return "probe"


## 最想查的问号 [卡, 哪一个, 派谁]，没有就是 []
func _next_probe() -> Array:
	var free := idle()
	var best: Array = []
	var top := -1.0
	for c in st.cards:
		if st.cards[c].own or st._hidden(c) or st.cards[c].has("pick"):
			continue
		for s in st.open_slots(c):
			var who: Array = free if st.slot_state(st.cards[c].obj, s) == "q" else free.filter(func(p): return st.can_open(p, c))
			if who.is_empty() or st.links.values().any(func(l): return l.b == c and l.slot == s):
				continue
			var v: float = 2.0 if st.cards[c].type == "org" else 1.0
			if not st.job.is_empty() and st.cards[c].obj == st.job.subject:
				v += 3.0
			if st.stage >= Defs.S_DONE and (st.org_of(st.cards[c].obj) == crown() or st.cards[c].obj == st.world.faction):
				v += 2.0
			v -= c * 0.0001
			if v > top:
				top = v
				best = [c, s, who[0]]
	return best
