extends RefCounted
## 经营层的机器人：只读状态、只发意图，把整条战役打通。测试和演示用。
## 它不聪明，只保证“每一章的目标都有办法做到”：缺什么就去做什么、买什么。

const Db = preload("res://data/db.gd")
const Catalog = preload("res://data/catalog.gd")
const Defs = preload("res://data/defs.gd")
const Combat = preload("res://core/ops/combat.gd")

var st
var peer := 1
var acts := {}        # 动作 -> 次数
const BETTER := ["amr", "exosuit", "rifle", "plate"]      # 后期要换上的装备，按先后

var claimed := {}      # 这一步里自己要用的东西（种类）
var claiming := false
var rest_until := 0.0  # 主动出击输了以后歇到什么时候
var tried := -1        # 上一次主动出击前赢过几场
var outgunned := false # 这一步里有非打不可、却打不过的目标：该多招人了

## 极端打法：每一种只拧一两个开关，看这套规则被这样玩会怎样（docs/design/bot-styles.md）。
const STYLES := {
	"base": {},
	"thief": {"no_contract": true, "steal_first": true},        # 只偷不接单
	"factory": {"no_mark": true},                                 # 只接单生产，从不下手
	"nocase": {"no_commission": true},                            # 不接委托
	"payoff": {"settle_now": true},                               # 事端一来就花钱了事，从不查
	"ostrich": {"ignore_problem": true},                          # 事端放着不管
	"loud": {"no_scrub": true},                                   # 不抹痕迹、不善后、不消证据
	"broke": {"no_reserve": true},                                # 不留发薪的钱，有钱就花
	"skeleton": {"min_crew": true},                               # 人能少就少
	"army": {"max_crew": true},                                   # 人能多就多
	"dealer": {"deal": true},                                     # 贩毒：有货就做、做了就卖，证据有钱再消
	"dealer_loud": {"deal": true, "no_scrub": true},              # 贩毒，证据也不管
	"pawn": {"dump_all": true},                                   # 多出来的东西全拿去变卖
	"lazy": {"no_contract": true, "no_mark": true, "no_commission": true, "ignore_problem": true, "min_crew": true, "no_scrub": true},      # 能不做的都不做
}
var style: Dictionary = {}
## 这一章点名要做的事照做：开关只管“不是非做不可”的时候。
const STYLE_YIELDS := {"no_mark": ["job:steal"], "no_contract": ["contract"], "ignore_problem": ["resolved"], "no_commission": ["case", "access", "job:steal", "resolved"]}
func _s(key: String) -> bool:
	if not bool(style.get(key, false)):
		return false
	for stat in STYLE_YIELDS.get(key, []):
		if _goal_left(stat) > 0:
			return false
	return true


func _init(state) -> void:
	st = state


var log: Array = []     # [时间, 动作]：量“做了几种事”用
func _act(name: String) -> void:
	acts[name] = acts.get(name, 0) + 1
	log.append([st.elapsed, name])


# ---------------------------------------------------------------- 读

func _of(type: String) -> Array:
	return st.cards.keys().filter(func(cid): return st.cards[cid].type == type and st.stacks[st.cards[cid].stack].holder == 0)


## 桌上闲着的这种卡（不在任何场所的牌摞里）
func _loose(type: String) -> Array:
	var out: Array = []
	for cid in _of(type):
		var free: bool = st.sys.economy.host_of(st.stacks[st.cards[cid].stack].cards) == -1
		if type.begins_with("m:") and not st.sys.economy.work.has(st.cards[cid].stack):
			free = true          # 教材放在训练的地方：没在用就可以拿去当方法卡
		if free and st.cards[cid].case == "":
			out.append(cid)
	return out


func _idle_agents() -> Array:
	var out: Array = []
	for cid in _of("agent"):
		if st.cards[cid].has("agent") and not st.agent_busy(cid) and st.sys.economy.host_of(st.stacks[st.cards[cid].stack].cards) == -1:
			out.append(cid)
	return out


func _feat(id: String) -> bool:
	return st.sys.campaign.feats.has(id)


func _goal_left(stat: String) -> int:
	for g in st.sys.campaign.goals():
		if g[0] == stat:
			return g[2] - g[1]
	return 0


# ---------------------------------------------------------------- 做

## 把一张卡（连同压在它下面的）叠到另一张卡所在的牌摞上。返回叠上去了没有。
func _put(cid: int, onto: int) -> bool:
	if not st.cards.has(cid) or not st.cards.has(onto) or st.cards[cid].stack == st.cards[onto].stack:
		return false
	st.intent(peer, "take", cid)
	st.intent(peer, "move", st.card_pos(onto) + Vector2(4, 4))
	st.intent(peer, "drop", null)
	return st.cards.has(cid) and st.cards.has(onto) and st.cards[cid].stack == st.cards[onto].stack or not st.cards.has(cid)


## 从桌上闲着的 type 里拿 n 张叠到 host 上。不够就不动，返回 false。
func _feed(type: String, n: int, host: int) -> bool:
	var have = 0
	for cid in st.stacks[st.cards[host].stack].cards:
		if st.cards[cid].type == type:
			have += 1
	var need = n - have
	if need <= 0:
		return true
	var loose = _loose(type)
	if loose.size() < need:
		return false
	for i in need:
		loose = _loose(type)
		if loose.is_empty():
			return false
		# 一摞里最后一张：只带走它自己
		var pick: int = loose[0]
		for cid in loose:
			var s: Dictionary = st.stacks[st.cards[cid].stack]
			if s.cards[s.cards.size() - 1] == cid:
				pick = cid
				break
		if not _put(pick, host) and st.cards.has(pick):
			return false
	return true


## 让 host 做 job：投入和人都叠上去。返回是否已经在做（或已经成交）。
func _run(host: int, job: Dictionary) -> bool:
	if not st.cards.has(host):
		return true
	for t in job.get("in", {}):
		if _loose(t).size() + _in_stack(host, t) < int(job["in"][t]):
			return false
	for t in job.get("in", {}):
		if not st.cards.has(host):
			return true
		if not _feed(t, int(job["in"][t]), host):
			return false
	for t in job.get("need", {}):       # 要在场、不消耗的（方法卡）
		if not st.cards.has(host):
			return true
		if not _feed(t, int(job.need[t]), host):
			return false
	if job.has("worker") and st.cards.has(host):
		var has = st.stacks[st.cards[host].stack].cards.any(func(cid): return st.cards[cid].type == "agent")
		if not has:
			var idle = _idle_agents().filter(func(a): return st.sys.agents.can_do(a, job))
			if idle.is_empty():
				return false
			idle.sort_custom(func(a, b): return st.sys.agents.skill(a, job.worker) > st.sys.agents.skill(b, job.worker))
			_put(idle[0], host)
	return true


## 可下手的要够格的人：桌上一张没人够格的，就给最接近的那个闲人配上加这一项的东西（一次一件）。
func _qualify() -> void:
	if _s("no_mark"):
		return
	for cid in _of("mark"):
		var job: Dictionary = st.cards[cid].jobs[0]
		var w: String = job.get("worker", "*")
		if w == "*" or st.sys.agents.roster().filter(func(a): return st.sys.agents.can_do(a, job)).size() >= 2:
			continue
		var pool: Array = _idle_agents().filter(func(a): return not st.sys.agents.blocked(a) and st.stacks[st.cards[a].stack].cards.size() == 1 and not st.sys.agents.can_do(a, job))
		if pool.is_empty():
			return
		pool.sort_custom(func(a, b): return st.sys.agents.attr(a, w) > st.sys.agents.attr(b, w))
		var who: int = pool[0]
		for type in Db.ids("cards"):
			var d: Dictionary = Catalog.card(type)
			if not d.has("slot") or st.cards[who].inside.has(type) or st.sys.agents.slots(who, d.slot) < 1:
				continue
			if not d.get("mods", []).any(func(m): return m.get("stat", "") == w and float(m.get("add", 0)) > 0.0):
				continue
			if d.has("req") and not st.sys.agents.knows(who, d.req):
				continue
			if _want(type, 1):
				if _put(_loose(type)[0], who):
					_act("qualify")
				return
		return


## 留着发薪的钱：付不出，人就走；走光了就输了。
func _reserve() -> int:
	if _s("no_reserve"):
		return 0
	return st.sys.economy.due() * 2 if _feat("upkeep") else 0      # 手上留够两次发薪：一次发不出，走的不止一个人


func _in_stack(host: int, type: String) -> int:
	var n = 0
	for cid in st.stacks[st.cards[host].stack].cards:
		if st.cards[cid].type == type:
			n += 1
	return n


func _busy_host(host: int) -> bool:
	return st.sys.economy.work.has(st.cards[host].stack)


## 想办法弄到 n 张 type：有配方就做，没有就等报价。depth 防止绕圈。
## 扩建只在真的不够用时才做：仓库看库存，厂房看人手。每一处都要付开销。
func _worth_building(cid: int) -> bool:
	var fid: String = st.cards[cid].get("builds", "")
	if not Catalog.tagged(fid, "extend"):
		return true
	var d: Dictionary = Catalog.card(fid)
	if int(d.get("crew", 0)) > 0:
		return st.sys.agents.roster().size() >= st.sys.agents.crew_cap() and st.sys.agents.roster().size() < mini(8, 2 + st.sys.campaign.rank() / 2)
	return st.sys.economy.store_used() >= st.sys.economy.store_cap() - 2


func _want(type: String, n: int, depth: int = 0) -> bool:
	if type != "cash":
		if claiming:
			claimed[type] = true
		elif claimed.has(type):
			return false          # 自己正要用的：订单不许动
	if _loose(type).size() >= n:
		return true
	if depth > 3:
		return false
	# 报价
	for cid in _of("offer"):
		var c: Dictionary = st.cards[cid]
		if c.get("sells", "") == type and _loose("cash").size() >= int(c.jobs[0]["in"].cash) + _reserve():
			if _run(cid, c.jobs[0]):
				_act("buy")
				return false
	# 配方
	for host in st.cards.keys():
		if not st.cards.has(host) or not st.sys.economy.is_host(host) or st.cards[host].has("jobs") or st.sys.economy.dormant(host):
			continue
		if _busy_host(host):
			continue
		for job in st.sys.economy.jobs_of(host):
			if not job.get("out", {}).has(type):
				continue
			var ok = true
			for t in job.get("in", {}):
				ok = _want(t, int(job["in"][t]), depth + 1) and ok
			if ok and _run(host, job):
				_act("work")
				return false
	return false


func _clear_done_hosts() -> void:
	# 干完活的人从设施上下来，好去做别的
	for cid in _of("agent"):
		if not st.cards[cid].has("agent"):
			continue
		var s: Dictionary = st.stacks[st.cards[cid].stack]
		var host: int = st.sys.economy.host_of(s.cards)
		if host == -1 or host == cid or st.sys.economy.work.has(st.cards[cid].stack) or st.agent_busy(cid):
			continue
		if Catalog.tagged(st.cards[host].type, "sortie"):
			continue
		if _of("threat").any(func(t): return st.cards[t].op.get("site", -1) == host and st.sys.threat.stage(t) != "recon" and st.cards[t].until - st.elapsed <= 20.0):
			continue          # 正守着这处设施
		st.intent(peer, "take", cid)
		st.intent(peer, "move", st._free_spot(Vector2(1040, 700)))
		st.intent(peer, "drop", null)


## 这几个人去动这张卡，会落在哪一档
func _odds(team: Array, cid: int) -> String:
	var op: Dictionary = st.cards[cid].op
	var n: int = int(op.get("aid", 0))
	for a in team:
		if op.kind != "final" or st.sys.agents.flags(a).has("no_dominate"):
			n += st.sys.agents.force(a, {"kind": op.kind})
	return Combat.band(n, st.sys.threat.theirs(cid))


## 桌上有教材、有人还不会：送去学。
func _train() -> bool:
	var hosts: Array = st.cards.keys().filter(func(c): return Catalog.tagged(st.cards[c].type, "train") and not st.sys.economy.dormant(c) and not _busy_host(c))
	if hosts.is_empty() or not _feat("drill"):
		return false
	for lid in st.cards.keys():
		var m: String = Catalog.card(st.cards[lid].type).get("method", "")
		if m == "" or st.stacks[st.cards[lid].stack].holder != 0:
			continue
		var pupils: Array = _idle_agents().filter(func(a): return not st.sys.agents.knows(a, m))
		if pupils.is_empty():
			continue
		var host: int = hosts[hosts.size() - 1]
		if st.cards[lid].stack != st.cards[host].stack and not _put(lid, host):
			continue
		for a in pupils.slice(0, 3):
			_put(a, host)
		_act("train")
		return true
	return false


## 走一步。返回这一步有没有做成什么。
func step() -> bool:
	if st.sys.campaign.over:
		return false
	if st.sys.campaign.brief != "":
		st.intent(peer, "brief_ok", null)
	_clear_done_hosts()
	var did = false
	claimed = {}
	claiming = true
	var wins: int = st.sys.campaign.count("raid") + st.sys.campaign.count("final")
	if tried != -1:
		if wins == tried:
			rest_until = st.elapsed + 240.0
		tried = -1
	if _s("steal_first"):          # 先下手：有可下手的就把人派过去
		for cid in _of("mark"):
			if _busy_host(cid):
				continue
			for job in st.cards[cid].jobs:
				if _run(cid, job):
					_act("incident")
					break
	# 对方的人：查明，然后带走
	for h in _of("hostile"):
		if _busy_host(h):
			continue
		for job in st.sys.economy.jobs_of(h):
			if job.id in ["identify", "abduct"] and _run(h, job):
				_act(job.id)
				break
	# 在押的人：问话
	for cid in _of("captive"):
		if not _busy_host(cid) and _run(cid, st.cards[cid].jobs[0]):
			_act("debrief")
	# 违法行为：善后；证据：钱够就消掉
	for cid in _of("crime"):
		if not _s("no_scrub") and not _busy_host(cid) and _run(cid, st.cards[cid].jobs[0]):
			_act("clean")
	for cid in _of("evidence"):
		if not _s("no_scrub") and _loose("cash").size() >= int(st.cards[cid].jobs[0]["in"].cash) + 6 and _run(cid, st.cards[cid].jobs[0]):
			_act("erase")
	# 敌方行动：快到点了，把最能打的闲人放进那处设施；守不住就花钱
	for cid in _of("threat"):
		var op: Dictionary = st.cards[cid].op
		if op.has("path"):          # 对方的调查：人来不及解决，就在最后一步前舍掉线上最后一张
			if st.cards[cid].until - st.elapsed < 10.0 and int(op.stage) == op.path.size() - 1 and st.cards.has(op.path[op.stage]):
				if _put(op.path[op.stage], cid):
					_act("cut")
			continue
		if st.sys.threat.stage(cid) == "recon" or st.cards[cid].until - st.elapsed > 20.0 or not st.cards.has(op.site):
			continue
		var idle = _idle_agents()
		idle.sort_custom(func(a, b): return st.sys.agents.force(a) > st.sys.agents.force(b))
		var team: Array = st.sys.threat.defenders(cid) + idle.slice(0, 3)
		var n := 0
		for a in team:
			n += st.sys.agents.force(a, {"kind": "defend"})
		if not team.is_empty() and Combat.band(n, st.sys.threat.theirs(cid)) != "loss":
			for a in idle.slice(0, 3):
				_put(a, op.site)
			_act("defend")
		elif st.cards[cid].has("jobs"):
			_run(cid, st.cards[cid].jobs[0])
	# 现场：挖两次就走
	for cid in _of("site"):
		if int(st.cards[cid].op.alarm) >= 2:
			st.intent(peer, "open", cid)
			_act("raze")
		elif not _busy_host(cid) and _run(cid, st.cards[cid].jobs[0]):
			_act("dig")
	# 工地：东西齐了先盖
	for cid in _of("plan"):
		if _busy_host(cid) or not _worth_building(cid):
			continue
		var pj: Dictionary = st.cards[cid].jobs[0]
		if _loose("cash").size() < int(pj["in"].get("cash", 0)) + _reserve():      # 盖了就多一份维护费：发薪的钱不动
			continue
		var enough = not _idle_agents().is_empty()
		for t in pj["in"]:
			enough = enough and _loose(t).size() + _in_stack(cid, t) >= int(pj["in"][t])
		if enough and _run(cid, pj):
			_act("build")
			return true
	# 行动目标：这一章要打才去打
	outgunned = false
	var must = _goal_left("raid") > 0 or _goal_left("dismantle") > 0 or (_feat("dream") and _loose("sample").size() < 2)
	for cid in _of("target") + _of("final"):
		if not st.cards[cid].has("op") or (st.cards[cid].type == "target" and not must):
			continue
		if st.elapsed < rest_until:
			continue
		var idle = _idle_agents().filter(func(a): return not st.sys.agents.blocked(a))      # 带伤的不带去
		var need: int = mini(3, _of("agent").size())
		if st.cards[cid].type == "final":      # 梦里只带戴了手环的人，凑满一队再去
			idle = idle.filter(func(a): return st.sys.agents.flags(a).has("no_dominate"))
			need = mini(int(Db.num("sortie_max")), _of("agent").size())
		idle.sort_custom(func(a, b): return st.sys.agents.force(a) > st.sys.agents.force(b))
		# 打不过：先借人手、先削它，再动手
		if idle.size() >= need and need > 0 and _odds(idle.slice(0, int(Db.num("sortie_max"))), cid) == "loss" and not _busy_host(cid):
			var helped := false
			for job in st.cards[cid].get("jobs", []):
				if (job.id == "muscle" or job.id == "heavy") and not helped and not st.cards[cid].op.get("lent_" + job.id, false):
					var ties = st.cards.keys().filter(func(c): return Catalog.tagged(st.cards[c].type, job.id) and st.stacks[st.cards[c].stack].holder == 0)
					st.cards[cid].op["lent_" + job.id] = not ties.is_empty()
					if not ties.is_empty() and _put(ties[0], cid):
						_act("muscle")
						helped = true
				elif job.id == "scout" and not helped and not _loose("intel").is_empty() and _run(cid, job):
					_act("scout")
					helped = true
				elif job.id == "tamper" and not helped and _run(cid, job):
					_act("tamper")
					helped = true
			if helped:
				return true
			outgunned = true
		if idle.size() >= need and need > 0 and _odds(idle.slice(0, int(Db.num("sortie_max"))), cid) != "loss":
			tried = wins
			for a in idle.slice(0, int(Db.num("sortie_max"))):
				_put(a, cid)
			st.intent(peer, "open", cid)
			_act("raid")
			return true
	if _train():
		return true
	# 后期的装备要先学会对应的方法
	if _feat("tier2") and not _of("range").is_empty():
		for m in ["firearms", "cqc"]:
			if st.cards.values().all(func(c): return c.type != "m:" + m) and _of("agent").any(func(a): return st.cards[a].has("agent") and not st.sys.agents.knows(a, m)):
				_want("m:" + m, 1)
	# 负伤的人：有药就用
	for cid in _of("agent"):
		if st.cards[cid].has("agent") and st.sys.agents.blocked(cid) and st.stacks[st.cards[cid].stack].cards.size() == 1:
			var meds = _loose("meds")
			if not meds.is_empty():
				_put(meds[meds.size() - 1], cid)
	# 装备、教范：叠到有位子的人身上
	for type in st.cards.keys().map(func(c): return st.cards[c].type if st.cards.has(c) else ""):
		if type == "" or not Catalog.card(type).has("slot"):
			continue
		for item in _loose(type):
			var slot: String = Catalog.card(type).slot
			for a in _idle_agents():
				var free = st.sys.agents.slots_used(a, slot) < st.sys.agents.slots(a, slot)
				if type == "anchor_band":
					free = not st.cards[a].inside.has(type) and st.sys.agents.slots(a, slot) > 0
				elif BETTER.has(type):      # 有空位，或者身上有比它差的可以换下来
					var worse = st.cards[a].inside.any(func(t): return Catalog.card(t).get("slot", "") == slot and (not BETTER.has(t) or BETTER.find(t) > BETTER.find(type)))
					free = not st.cards[a].inside.has(type) and st.sys.agents.slots(a, slot) > 0 and (st.sys.agents.slots_used(a, slot) < st.sys.agents.slots(a, slot) or worse)
				if Catalog.card(type).has("req") and not st.sys.agents.knows(a, Catalog.card(type).req):
					free = false
				elif _feat("tier2") and slot == "gear" and not BETTER.has(type):
					free = free and st.sys.agents.slots(a, slot) > 2
				elif _feat("dream") and slot == "pack":
					free = free and (st.cards[a].inside.has("anchor_band") or st.sys.agents.slots(a, slot) > 1)
				if free and st.stacks[st.cards[a].stack].cards.size() == 1:
					if _put(item, a):
						_act("equip")
						did = true
					break
	# 工地
	for cid in _of("plan"):
		if _busy_host(cid) or not _worth_building(cid):
			continue
		var job: Dictionary = st.cards[cid].jobs[0]
		if _loose("cash").size() < int(job["in"].get("cash", 0)) + _reserve():
			continue
		var ok = true
		for t in job["in"]:
			ok = _want(t, int(job["in"][t])) and ok
		if ok and _run(cid, job):
			_act("build")
			did = true
	# 人选
	var team: int = _of("agent").size()
	var want_more: bool = (_goal_left("recruit") > 0 or team < 2 + st.sys.campaign.rank() / 2) and team < 8
	if outgunned and team < 8:      # 手上的人打不下非打不可的目标：再招
		want_more = true
	if _s("min_crew"):
		want_more = _goal_left("recruit") > 0
	elif _s("max_crew"):
		want_more = team < 8
	for cid in _of("talent"):
		if not want_more or not st.cards[cid].has("jobs") or _busy_host(cid):
			continue
		var job: Dictionary = st.cards[cid].jobs[0]
		if job.id == "hire":
			if _loose("cash").size() >= int(job["in"].cash) + 2 and _run(cid, job):
				_act("recruit")
				did = true
				break
		else:          # 接触：要几个人就叠几个会谈的
			var able = _idle_agents().filter(func(a): return st.sys.agents.can_do(a, job))
			if able.size() >= int(job.get("crew", 1)):
				for a in able.slice(0, int(job.get("crew", 1))):
					_put(a, cid)
				_act("approach")
				did = true
				break
	# 三选一：考核挑过得了的；假说轮着押，不押同一路
	for cid in _of("choice"):
		if not st.cards.has(cid):
			continue
		var p: Dictionary = st.cards[cid].pick
		if p.group == "test":
			var ok = _of("choice").filter(func(c): return str(st.cards[c].pick.owner) == str(p.owner) and st.cards[c].pick.ok)
			_put(ok[0] if not ok.is_empty() else cid, int(p.owner))
			_act("test")
		elif p.group == "boon":          # 送上门的三样：钱紧拿钱，不然拿第一样
			var mine = _of("choice").filter(func(c): return st.cards[c].pick.group == "boon")
			var pick: int = mine[0]
			if _loose("cash").size() < st.sys.economy.due() + 3:
				for c in mine:
					if Db.row("boons", str(st.cards[c].pick.opt)).get("gives", {}).has("cash"):
						pick = c
			_put(pick, int(st.cards[pick].pick.owner))
			_act("boon")
			did = true
		elif p.group == "hypo":
			var mine = _of("choice").filter(func(c): return str(st.cards[c].pick.owner) == str(p.owner))
			if st.cases.has(p.owner):
				_put(mine[st.sys.campaign.count("pick") % mine.size()], st.cases[p.owner].card)
			_act("hypo")
	# 事件：办得起就办（留够下一次发薪的钱）
	# 缺钱：先洗手上被追踪的钱
	if _feat("upkeep") and _loose("cash").size() < _reserve() and not _loose("hot_cash").is_empty():
		for host in _of("vault") + _of("safehouse"):
			if _busy_host(host):
				continue
			for job in st.sys.economy.jobs_of(host):
				if job.get("in", {}).has("hot_cash") and _run(host, job):
					_act("launder")
					did = true
					break
	# 委托：线索板有空就接
	for cid in _of("commission"):
		if not _s("no_commission") and st.cards.has(cid) and st.active_cases().size() < int(Db.num("commission_cases")):
			st.open_card(cid, peer)
			_act("commission")
			did = true
	_qualify()
	for cid in _of("problem") + _of("trouble") + _of("mark") + _of("incident") + _of("mission") + _of("quarry"):
		if _busy_host(cid):
			continue
		var kind: String = st.cards[cid].type
		if (kind == "problem" and _s("ignore_problem")) or (kind == "mark" and _s("no_mark")):
			continue
		for job in st.cards[cid].jobs:
			if job.id == "settle" and int(st.cards[cid].grown) < 2 and not _s("settle_now"):      # 花钱了事是最后的办法：先查
				continue
			if kind == "problem" and _s("settle_now") and job.id != "settle":
				continue
			if _loose("cash").size() < int(job.get("in", {}).get("cash", 0)) + (st.sys.economy.due() if _feat("upkeep") else 0):
				continue
			if job.get("in", {}).keys().any(func(t): return t != "cash" and claimed.has(t)):
				continue
			if _run(cid, job):
				_act("incident")
				did = true
				break
	# 缺钱：手上同一种东西多出来的，拿到变卖窗口贱卖（每种留 3 张）
	var crowded: bool = st.sys.economy.store_used() >= st.sys.economy.store_cap() - 2      # 库存快满了：不卖，设施就停工
	if not _of("pawn").is_empty() and ((_feat("upkeep") and _loose("cash").size() < _reserve()) or _s("dump_all") or crowded):
		var win: int = _of("pawn")[0]
		for cid in st.cards.keys():
			if not st.cards.has(cid) or cid == win:
				continue
			var c: Dictionary = st.cards[cid]
			var stack: Dictionary = st.stacks[c.stack]
			if claimed.has(c.type) or c.case != "" or stack.holder != 0 or st.sys.economy.host_of(stack.cards) != -1 \
					or stack.cards.any(func(x): return st.cards[x].has("agent")) or Catalog.kind(c.type) == "intel":
				continue
			if st.sys.director.dump_value(cid) <= 0.0 or _loose(c.type).size() <= (1 if _s("dump_all") else 3):
				continue
			if _put(cid, win):
				_act("dump")
				did = true
				break
	# 消耗品：用在闲着的人身上
	for cid in st.cards.keys():
		if st.cards.has(cid) and Catalog.card(st.cards[cid].type).has("use") and st.stacks[st.cards[cid].stack].holder == 0 \
				and st.sys.economy.host_of(st.stacks[st.cards[cid].stack].cards) == -1 and not claimed.has(st.cards[cid].type):
			var idle = _idle_agents().filter(func(a): return st.stacks[st.cards[a].stack].cards.size() == 1 and st.cards[a].agent.get("buffs", []).is_empty())
			if not idle.is_empty():
				var s: Dictionary = st.stacks[st.cards[cid].stack]
				if _put(s.cards[s.cards.size() - 1], idle[0]):
					_act("use")
					did = true
				break
	# 发射窗口：有载荷就上；没有就去做
	for cid in _of("window"):
		if _loose("payload").is_empty():
			claiming = true          # 载荷的料先留着，别拿去做装备
			_want("payload", 1)
			_want("data", 2)
			claiming = false
		elif _loose("cash").size() >= int(Db.num("window_cash")) + _reserve() and _run(cid, st.cards[cid].jobs[0]):
			_act("launch")
	# 加密货币：行情不是最低就卖
	for cid in st.cards.keys():
		if not st.cards.has(cid) or not Catalog.card(st.cards[cid].type).has("sell") or st.stacks[st.cards[cid].stack].holder != 0:
			continue
		var band: Array = Catalog.card(st.cards[cid].type).sell
		if int(Catalog.card(st.cards[cid].type).get("evidence", 0)) > 0 and not _s("deal") and _loose("cash").size() >= st.sys.economy.due():
			continue          # 卖了留把柄的货：不到发不出薪水不卖
		if st.sys.director.rate(st.cards[cid].type) * 2 >= int(band[0]) + int(band[1]) or _loose("cash").size() < _reserve():      # 缺钱就不等行情
			st.intent(peer, "open", cid)
			_act("sell")
	# 人情债：派个闲人去还
	for cid in _of("favor"):
		if not _busy_host(cid) and _run(cid, st.cards[cid].jobs[0]):
			_act("repay")
	# 人脉：缺人就让它引见；有违法行为就拿去平
	for cid in st.cards.keys().filter(func(c): return Catalog.tagged(st.cards[c].type, "tie") and st.stacks[st.cards[c].stack].holder == 0):
		if not st.cards.has(cid):
			continue
		var d: Dictionary = Catalog.card(st.cards[cid].type)
		var dirty = (_of("crime") + _of("evidence")).filter(func(c): return not _busy_host(c))
		if Catalog.tagged(st.cards[cid].type, "fixer") and not dirty.is_empty() and not _s("no_scrub"):
			_put(cid, dirty[0])
			_act("fix")
		elif want_more and _of("talent").is_empty() and not _idle_agents().is_empty():
			_put(cid, _idle_agents()[0])
			_act("intro")
	# 这一章点名要做的东西
	for g in st.sys.campaign.goals():
		if g[1] >= g[2]:
			continue
		var stat: String = g[0]
		if stat.begins_with("made:"):
			var t: String = stat.substr(5)
			if t == "lesson":
				for host in _of("range"):
					if not _busy_host(host) and _want("dossier", 1):
						for job in st.sys.economy.jobs_of(host):
							if job.id == "write_lesson" and _run(host, job):
								_act("work")
			else:
				_want(t, 99)
		elif stat == "raid" or stat == "dismantle":
			if _of("target").is_empty():
				_want("target", 1)
		elif stat == "final":
			if _of("final").is_empty():
				_want("final", 1)
		elif stat == "equip":
			for t in ["sidearm", "vest", "terminal", "medkit"]:
				if _want(t, 1):
					break
		elif stat == "produce":
			_want("parts", 99)
		elif stat == "access":
			_bribe()
	if must and _of("target").is_empty():
		_want("target", 1)
	# 给有空位的人配东西：先武器后护具，后期换好的
	var saving = _of("plan").any(func(c): return _worth_building(c)) or (_feat("upkeep") and _loose("cash").size() < st.sys.economy.due() * 2 + 3)      # 有工地没盖：先攒钱
	if _feat("gear") and _loose("cash").size() >= 4 and not saving:
		var asked = false
		for a in _of("agent"):
			if asked or not st.cards[a].has("agent"):
				continue
			var inside: Array = st.cards[a].inside
			var lacking: Array = []          # 有了重型装备以后：把旧的换下来
			if _feat("tier2"):
				var usable: Array = BETTER.filter(func(t):      # 只要他配得上、现在做得出来的
					var d: Dictionary = Catalog.card(t)
					return (not d.has("req") or st.sys.agents.knows(a, d.req)) and (_feat("army") or not ["amr", "exosuit"].has(t)))
				for t in usable.slice(0, st.sys.agents.slots(a, "gear")):
					if not inside.has(t) and _loose(t).is_empty():
						lacking.append(t)
			if not lacking.is_empty():
				if not _want(lacking[0], 1):
					asked = true
			elif st.sys.agents.slots_used(a, "gear") < st.sys.agents.slots(a, "gear"):
				var wish: Array = ["sidearm", "vest"]
				for t in wish:
					if not inside.has(t):
						if not _want(t, 1):
							asked = true
						break
			elif _feat("dream") and st.sys.agents.slots(a, "pack") > 0 and not inside.has("anchor_band"):
				if not _want("anchor_band", 1):
					asked = true
			elif _feat("threat") and not _feat("dream") and st.sys.agents.slots_used(a, "pack") < st.sys.agents.slots(a, "pack") and not inside.has("medkit") and not _of("infirmary").is_empty():
				if not _want("medkit", 1):
					asked = true
	# 订单：放在最后，自己正要用的东西不拿去交
	claiming = false
	for cid in _of("contract"):
		var job: Dictionary = st.cards[cid].jobs[0]
		if _s("no_contract") or job["in"].keys().any(func(t): return claimed.has(t)):
			continue
		var ok = true
		for t in job["in"]:
			ok = _want(t, int(job["in"][t])) and ok
		if ok and _run(cid, job):
			_act("contract")
			did = true
	# 闲钱多：送人去练
	if _loose("cash").size() >= maxi(20, st.sys.economy.due() * 3) and not saving:
		for host in _of("range") + _of("barracks"):
			if not _busy_host(host):
				for job in st.sys.economy.jobs_of(host):
					if job.get("special", {}).has("xp") and _run(host, job):
						_act("train")
	# 暴露太高：抹痕迹
	if _feat("threat") and st.sys.threat.heat > 30.0 and not _s("no_scrub"):
		for host in _of("analysis"):
			if not _busy_host(host):
				for job in st.sys.economy.jobs_of(host):
					if job.id == "scrub" and _run(host, job):
						_act("scrub")
	# 开场：去见那个人
	for cid in _of("patron"):
		var meet: Array = st.sys.economy.jobs_of(cid)
		if not meet.is_empty() and not _busy_host(cid) and _run(cid, meet[0]):
			_act("meet")
	# 遗物：打开
	for cid in _of("bequest"):
		var open_it: Array = st.sys.economy.jobs_of(cid)
		if not open_it.is_empty() and not _busy_host(cid) and _run(cid, open_it[0]):
			_act("bequest")
	# 账户：提款
	for cid in _of("account"):
		if not _busy_host(cid) and st.cards[cid].case == "":
			var jobs: Array = st.sys.economy.jobs_of(cid)
			if not jobs.is_empty():
				_run(cid, jobs[0])
	# 贩毒：一直备着货
	if _s("deal") and _loose("narcotics").is_empty():
		_want("narcotics", 1)
	# 备货
	if _feat("market") and _loose("supplies").size() < 3:
		_want("supplies", 4)
	if _feat("threat") and _feat("intel") and _loose("meds").size() < 1 and not _of("infirmary").is_empty():
		_want("meds", 1)
	# 试一试没试出来的做法（一次试一种）
	if true:
		for host in st.cards.keys():
			if not st.cards.has(host) or not st.sys.economy.is_host(host) or st.cards[host].has("jobs") or _busy_host(host):
				continue
			for job in st.sys.economy.jobs_of(host):
				if st.sys.economy.secret(job) and not (saving and job.get("in", {}).has("cash")) and _run(host, job):
					_act("experiment")
					did = true
					break
	# 没人可谈：放出风声
	if _feat("recruit") and _of("talent").is_empty() and st.sys.agents.roster().size() < st.sys.agents.crew_cap() and not saving:
		for host in _of("safehouse"):
			for job in st.sys.economy.jobs_of(host):
				if job.id == "word_out" and not _busy_host(host) and _run(host, job):
					_act("word_out")
					did = true
	# 被追踪的钱：洗
	if not _loose("hot_cash").is_empty():
		for host in _of("vault") + _of("safehouse"):
			if _busy_host(host):
				continue
			for job in st.sys.economy.jobs_of(host):
				if job.get("in", {}).has("hot_cash") and _run(host, job):
					_act("launder")
					did = true
					break
	# 查案
	var r: String = "" if (_s("no_commission") and st.by_request() and st.active_cases().is_empty()) else st.auto_step(peer)
	if r != "":
		_act("case_" + r)
		did = true
	return did


## 收买线索板上一个有席位的人
func _bribe() -> void:
	for cid in st.cards.keys():
		var c: Dictionary = st.cards[cid]
		if c.type != "person" or c.obj < 0 or st.allies.has(c.obj) or st._hidden(cid):
			continue
		var on: Array = st.stacks[c.stack].cards.filter(func(x): return x != cid)      # 上次没付够、留在他身上的钱也算
		if on.any(func(x): return st.cards[x].type != "cash"):
			continue
		var seat = false
		for eid in st.world.adj[c.obj]:
			seat = seat or (Defs.RELS[st.world.edges[eid].rel].get("seat", false) and st.world.edges[eid].a == c.obj)
		if not seat:
			continue
		var cost: int = st.price(c.obj) - on.size()
		var money = _loose("cash").filter(func(m): return not on.has(m))
		if money.size() < cost + 1 + _reserve():
			return
		for i in cost:
			if not st.cards.has(cid):
				break
			money = _loose("cash").filter(func(m): return st.cards[m].stack != st.cards[cid].stack)
			if money.is_empty():
				break
			_put(money[money.size() - 1], cid)
		_act("bribe")
		return
