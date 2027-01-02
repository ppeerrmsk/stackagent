extends SceneTree
## 不走最优解的检查：挂机、乱点、两个人同时乱点。不看输赢，只看规矩有没有破：
## 状态自己对不对得上（每张卡在它那一摞里、线和来人指着的卡都在）、读条不越界、快照画得出来、
## 两摞不会不声不响地摆在同一个位置、货架上没有远远买不起的货。
## 运行：godot --headless --path . -s tests/test_chaos.gd -- [--seeds=4] [--first=1] [--steps=1500] [--journal=文件夹|off]
## 每一局都写一份日志（默认在 user://journal_bot/chaos），破了规矩会打印是哪一份，日志里那一刻有「破了规矩」一行。
const State = preload("res://core/table_state.gd")
const Defs = preload("res://data/defs.gd")
const Journal = preload("res://core/journal.gd")

var bad := {}      # 哪一条规矩 -> 第一次破的时候是什么样
var last := ""     # 上一步做了什么（查是哪一步弄坏的）
var to := ""       # 日志放哪
var tried := [0, 0, 0]
var journal = null # 正在玩的这一局的日志
var kept := {}     # 这一局到过手的方法和名声：用不掉，不该没
var every := 25    # 每几步查一次；--every=1 每步都查


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var seeds := int(args.get("seeds", "4"))
	var steps := int(args.get("steps", "1500"))
	every = int(args.get("every", "25"))
	to = Journal.bot_dir(args, "chaos")
	var first := int(args.get("first", "1"))
	for s in range(first, first + seeds):
		_idle(s, false)
		_idle(s, true)
		_wild(s, steps, [1])
		_wild(s + 100, steps, [1, 2])
		_wild(s + 200, steps, [1], true)
	if journal != null:
		journal.close("这一局完了")
	for k in bad:
		print("  FAIL  ", k, "　", bad[k])
	print("  试放：没圈 %d 次，圈了别人的卡 %d 次，圈了自己的卡 %d 次" % tried)
	print("  后期的桌面：", met)
	print("test_chaos: ", "OK" if bad.is_empty() else "%d FAILED" % bad.size())
	quit(1 if not bad.is_empty() else 0)


var met := {"hackers": 0, "hacked": 0, "banked": 0, "unbanked": 0, "wallet_paid": 0, "shopped": 0, "otc": 0}      # 后期那几局里这些事各发生了几次：一次都没有，就是没点到


func _note(rule: String, what: String) -> void:
	if not bad.has(rule):
		bad[rule] = what
		if journal != null:
			journal.note("破了规矩", "%s：%s" % [rule, what], true)
			bad[rule] += "\n        日志：" + journal.where()


func _start(seed_value: int, label: String):
	var st = State.new(seed_value)
	kept = {}
	if journal != null:
		journal.close("这一局完了")
	journal = Journal.new(st, to, label) if to != "" else null
	return st


## 挂机：什么都不做，放 25 分钟。开场不动的那种，和教学过后不动的那种
func _idle(seed_value: int, started: bool) -> void:
	var st = _start(seed_value, "idle_late" if started else "idle")
	if started:
		st.skip_intro()
		st._open_market()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	if started:      # 教学过后乱打一阵，把局面弄复杂，再放着不管
		for i in 300:
			_act(st, rng, 1)
			st.tick(0.5)
	for i in 3000:
		st.tick(0.5)
		if i % 100 == 0:
			_audit(st, "挂机 世界 %d" % seed_value)
	if not started and st.stage != Defs.S_MEET:
		_note("挂机：没接头，故事不会自己往前走", "世界 %d 到了第 %d 段" % [seed_value, st.stage])


## 乱点：随机拿、随机放、随机拉线、随机收起、随机改名
## late：指挥所建成以后的桌面，摆上后期才有的卡（收纳的卡、币、场外交易点、花钱筹建、货架），中途来一个黑客
func _wild(seed_value: int, steps: int, peers: Array, late := false) -> void:
	var st = _start(seed_value, "late" if late else "wild%d" % peers.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919
	if late:
		st.skip_intro()
		st._open_market()
		st.stage = Defs.S_DONE
		st.world.objs[st.hub].hq = {}
		st.world.objs[st.hub].tier = 1
		st._open_project()
		st._open_plans()
		st._give_method("kill", Vector2.ZERO)
		st._give_method("trade", Vector2.ZERO)
		st._give("cash", 14, Defs.DESK)
		st._give("goods", 3, Defs.DESK, "info")
		for row in [{"what": "place", "does": "otc", "sub": "场外交易点"}, {"what": "thing", "key": "account", "sub": "安全账户"}, {"what": "thing", "key": "wallet", "sub": "加密钱包"},
				{"what": "thing", "key": "account", "sub": "安全账户"}, {"what": "made", "does": "rig"}, {"what": "made", "does": "rig"}, {"what": "made", "does": "rig"},
				{"what": "made", "does": "rig"}, {"what": "made", "does": "rig"}, {"what": "made", "does": "rig"}]:
			var c: int = st._pay_card(row)
			st.cards[c].own = true
			if Defs.WALLETS.has(st.cards[c].sub):
				st.cards[c].holds = 3
			st._add_to_stack(c, st._new_stack(st._desk_spot()))
		st._stock()
	elif seed_value % 2 == 0:
		st.skip_intro()
		st._open_market()
		st._open_project()
		st._open_buzz(Defs.BUZZ.keys()[seed_value % Defs.BUZZ.size()])
		st._give_method("kill", Vector2.ZERO)
	for i in steps:
		if late and i % 300 == 150 and not st.hacked():      # 隔一阵来一个黑客
			st.luck = 0.0
			st.hack_t = 0.0
			for c in range(maxi(0, int(Defs.HACK.at) - st.coins())):
				var k: int = st._pay_card({"what": "made", "does": "rig"})
				st.cards[k].own = true
				st._add_to_stack(k, st._new_stack(st._desk_spot()))
			for t in 40:
				if st.hacked():
					break
				st.hack_t = 0.0
				st._hackers(0.1)
			st.luck = -1.0
		if late and i % 300 == 0:      # 过一阵他走了：没人锁着的时候存钱、买东西也要点到
			for h in st.hunts.keys():
				if st.cards[h].sub == Defs.HACKER:
					st._call_off(h)
		_act(st, rng, peers[rng.randi_range(0, peers.size() - 1)])
		st.tick(rng.randf_range(0.05, 1.5))
		if i % every == 0:
			_audit(st, "乱点 世界 %d 第 %d 步（%d 人）%s" % [seed_value, i, peers.size(), last])
			_try_drops(st, rng, "乱点 世界 %d 第 %d 步" % [seed_value, i])
	if late:
		for k in met:
			met[k] += int(st.tale.get(k, 0))


func _act(st, rng: RandomNumberGenerator, peer: int) -> void:
	var ids: Array = st.cards.keys()
	if ids.is_empty():
		return
	var a: int = ids[rng.randi_range(0, ids.size() - 1)]
	var b: int = ids[rng.randi_range(0, ids.size() - 1)]
	var kind := rng.randi_range(0, 10)
	last = "　上一步：%d 号玩家 做法 %d，%s（%s）→ %s（%s）" % [peer, kind, st.cards[a].name, st.cards[a].type, st.cards[b].name, st.cards[b].type]
	match kind:
		0, 1, 2, 3:
			st.intent(peer, "take", a)
			st.intent(peer, "move", st.card_pos(b) + Vector2(4, 6) if st.cards.has(b) else Vector2(rng.randf_range(900, 2600), rng.randf_range(200, 1800)))
			st.intent(peer, "drop", null)
		4:
			st.intent(peer, "take", a)
			st.intent(peer, "move", Vector2(rng.randf_range(-200, 3800), rng.randf_range(-200, 2600)))
			st.intent(peer, "drop", null)
		5, 6:
			var mine: Array = st.my_people()
			if not mine.is_empty():
				st.intent(peer, "link", [mine[rng.randi_range(0, mine.size() - 1)], b])
		7:
			st.intent(peer, "open", a)      # 点一下：组织收起、摆开，收纳的卡弹出一张
			if rng.randf() < 0.3:
				st.intent(peer, "mark", b)
		8:
			st.intent(peer, "name", [a, "名字%d" % rng.randi_range(0, 99)])
		9:
			st.intent(peer, "zone", [rng.randi_range(-1, 3), Vector2(rng.randf_range(-900, 900), rng.randf_range(-700, 700))])
		10:
			st.intent(peer, "take", a)      # 拿起来不放：下一步别的操作会顶掉


## 圈出来的就是放下去会动的：随便挑一摞你的卡和一张别的卡，在另一份一模一样的桌子上真放一次，对一对
func _try_drops(st, rng: RandomNumberGenerator, where: String) -> void:
	if st.result != "":
		return
	var mine: Array = st.stacks.keys().filter(func(s): return st.stacks[s].holder == 0 and not st._hidden(st.stacks[s].cards[0]) and st.cards[st.stacks[s].cards[0]].own and not st.picks.has(s))
	var others: Array = st.stacks.keys().filter(func(s): return st.stacks[s].holder == 0 and not st._hidden(st.stacks[s].cards[0]) and not st.picks.has(s))
	if mine.is_empty() or others.is_empty():
		return
	for i in 5:
		var from: int = mine[rng.randi_range(0, mine.size() - 1)]
		var to_: int = others[rng.randi_range(0, others.size() - 1)]
		if from == to_:
			continue
		var c = State.new(1)
		c.restore(st.dump().duplicate(true))
		var b: int = c.stacks[to_].cards[0]
		var was: float = c.stacks[to_].progress
		var idle = State.new(1)      # 什么都不放，让它自己走一步：本来就在动的，不算是这一放引起的
		idle.restore(st.dump().duplicate(true))
		idle._step(0.01)
		var going: bool = idle.stacks.has(to_) and (idle.stacks[to_].progress > 0.0 or idle.training(to_) != -1)
		var before: bool = c.stacks[to_].cards.size() > 1 and c.takeable(b) and c.reach(b, c.stacks[to_].cards.slice(1)) >= c.price(b)
		var top: int = c.stacks[from].cards[0]
		c.take(1, top)
		if c.held_by(1) != from:
			continue
		var said: bool = c.lands(c.stacks[from].cards, to_)
		c.move(1, Vector2(c.stacks[to_].x + 1.0, c.stacks[to_].y + 1.0))
		if c._under(from, Vector2(c.stacks[from].x, c.stacks[from].y) + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5) != to_:
			continue
		var quick: bool = c._quick(c.stacks[from].cards, to_) != "" or c.cards[b].type == "job"
		var what := "%s：%s → %s" % [where, str(c.stacks[from].cards.map(func(k): return c.cards[k].name)), str(c.stacks[to_].cards.map(func(k): return c.cards[k].name))]
		var takes: bool = c.takeable(b)
		c.drop(1)
		if quick:
			continue
		c._step(0.01)
		var runs: bool = c.stacks.has(to_) and ((c.stacks[to_].progress > 0.0 and c.stacks[to_].progress != was) or c.training(to_) != -1)      # 停着等素材的不算在动
		if takes and not before and said != runs:
			_note("圈出来的就是放下去会动的（别人的卡）", "%s　圈了 %s，动了 %s" % [what, said, runs])
		if not takes and not said and not going and runs:
			_note("放下去会动的都圈出来了（自己的卡）", what)
		tried[0 if not said else 1 if takes else 2] += 1


func _audit(st, where: String) -> void:
	for sid in st.stacks:
		var s: Dictionary = st.stacks[sid]
		if s.cards.is_empty():
			_note("没有空的摞", where)
		for c in s.cards:
			if not st.cards.has(c) or st.cards[c].stack != sid:
				_note("每张卡都在它说的那一摞里", "%s 卡 %d" % [where, c])
		if float(s.progress) < -0.001 or float(s.progress) > 1.001:
			_note("读条在 0 到 1 之间", "%s %.2f：%s" % [where, s.progress, str(s.cards.map(func(c): return "%s/%s%s" % [st.cards[c].name, st.cards[c].type, "/own" if st.cards[c].own else ""]))])
	for c in st.cards:
		if not st.stacks.has(st.cards[c].stack) or not st.stacks[st.cards[c].stack].cards.has(c):
			_note("每张卡都在一摞里", "%s 卡 %d %s" % [where, c, st.cards[c].name])
	for l in st.links.values():
		if not st.cards.has(l.a) or not st.cards.has(l.b):
			_note("调查的线两头的卡都在", where)
	for c in st.cards:      # 收纳的卡：存的张数在 0 和容量之间；锁着的卡不在谁手里
		if Defs.WALLETS.has(st.cards[c].sub) and (int(st.cards[c].get("holds", 0)) < 0 or int(st.cards[c].get("holds", 0)) > int(Defs.WALLETS[st.cards[c].sub].cap)):
			_note("收纳的卡存的张数在 0 和容量之间", "%s %d" % [where, int(st.cards[c].holds)])
		if st.locked(c) and st.stacks[st.cards[c].stack].holder != 0:
			_note("被锁住的卡拿不起来", "%s %s" % [where, st.cards[c].name])
	for h in st.hunts:
		if not st.cards.has(h) or not st.cards.has(st.hunts[h].tied):
			_note("来人和他找的卡都在", where)
		elif st.hunts[h].hold and st.stacks[st.cards[h].stack].cards.find(st.hunts[h].tied) != 1:
			_note("被扣着的人紧挨着压在来人那张卡上", "%s 卡 %d %s" % [where, st.hunts[h].tied, st.cards[st.hunts[h].tied].name])
	for c in st.boxed:
		if not st.cards.has(c):
			_note("收起来的卡都在", where)
	for a in st.manage:
		if st.cards.has(a) and st.cards.has(st.manage[a]) and not st.cards[st.manage[a]].own:
			_note("管着的组织是你的", where)
	for k in st.zones.size():      # 三块栏不压着别的栏，也不出桌子（板子跟着卡长大不算挪）
		if k > 0 and st._zone_shown(k) and not Rect2(Vector2.ZERO, Defs.TABLE_SIZE).encloses(st.zone_rect(k)):
			_note("栏都在桌子里", "%s 栏 %d %s" % [where, k, st.zone_rect(k)])
	for two in [[1, 2], [1, 3], [2, 3]]:
		if two.all(func(k): return st._zone_shown(k)) and st.zone_rect(two[0]).intersects(st.zone_rect(two[1])):
			_note("黑市、收购、热点三栏谁也不压着谁", "%s 栏 %s" % [where, two])
	for c in st.cards:
		if st.cards[c].has("buzz") and st.stacks[st.cards[c].stack].holder == 0 and not st.zone_rect(3).has_point(st.card_center(c)):
			_note("热点只待在它那一栏里", "%s 栏 %s 卡 %s" % [where, st.zone_rect(3), st.card_pos(c)])
	if st._zone_shown(2) and st.zone_rect(1).intersects(st.zone_rect(2)):
		_note("黑市和收购不叠着", where)
	for sid in st.stacks:      # 组织只由人带着：你的一摞最底下不是人，上面就没有组织
		var o: Dictionary = st.stacks[sid]
		if o.holder == 0 and st.cards[o.cards[0]].own and st.cards[o.cards[0]].type != "person" and o.cards.slice(1).any(func(c): return st.cards[c].type == "org"):
			_note("组织不压在别的卡上", "%s：%s" % [where, str(o.cards.map(func(c): return st.cards[c].name))])
	# 两摞不声不响叠在同一个位置：看得见的、没人拿着的
	var at := {}
	for sid in st.stacks:
		var s: Dictionary = st.stacks[sid]
		if s.holder != 0 or st._hidden(s.cards[0]) or st.picks.has(sid):
			continue
		var key := "%d,%d" % [int(round(s.x / 8.0)), int(round(s.y / 8.0))]
		if at.has(key):
			_note("两摞不摆在同一个位置", "%s：%s 和 %s 在 (%d, %d) %s %s under=%d" % [where, st.cards[s.cards[0]].name, st.cards[st.stacks[at[key]].cards[0]].name, int(s.x), int(s.y), str(s), str(st.stacks[at[key]]), st._under(sid, Vector2(s.x, s.y) + Vector2(52, 60))])
		at[key] = sid
		if s.x < -1.0 or s.y < -1.0 or s.x + Defs.CARD_W > Defs.TABLE_SIZE.x + 1.0 or s.y + Defs.CARD_H > Defs.TABLE_SIZE.y + 1.0:
			_note("卡不出桌子", "%s：%s 在 (%d, %d)" % [where, st.cards[s.cards[0]].name, int(s.x), int(s.y)])
	# 方法和名声用不掉：到过手的那一种，一直都在（两张同一种的合成一张，还是那一种）
	var now := {}
	for c in st.cards:
		if st.cards[c].own and (st.cards[c].has("method") or (st.cards[c].has("fame") and st.cards[c].has("mood"))):
			now[st.cards[c].name] = true
	for k in kept:
		if not now.has(k):
			_note("方法和名声不会不见", "%s：%s" % [where, k])
	kept = now
	# 货架：没有远远买不起的货
	var cash: int = st.purse().size()
	for c in st.cards:
		if st.cards[c].has("offer") and st.stacks[st.cards[c].stack].cards.size() == 1 and st.cards[c].has("shelf_cash") \
				and st.price(c) > maxi(int(st.cards[c].shelf_cash) + Defs.OFFER_REACH, Defs.OFFER_FLOOR):
			_note("货架上摆的是摆的时候够得着的价", "%s：%s 价 %d，当时现金 %d" % [where, st.cards[c].name, st.price(c), int(st.cards[c].shelf_cash)])
	var snap: Dictionary = st.snapshot()
	if snap != st._snapshot():      # 快照把问过的记下来不重问（memo）；不记、句句重问，画出来得一模一样
		_note("记着查和重新查，快照一样", where)
	if not st.memo.is_empty():
		_note("快照画完，记下的都清掉", where)
	for c in st.cards:      # 能查的卡都画着问号，画几个就能查几次
		if st.cards[c].own or st._hidden(c) or st.open_slots(c).is_empty() or st.base(c) != c:
			continue
		var dots: Array = snap.ex.get(c, {}).get("dots", [])
		if dots.is_empty() or int(dots[1]) != st.probes_left(c):
			_note("能查的卡都画着问号，画几个就能查几次", "%s　%s：画了 %s，能查 %d 次" % [where, st.cards[c].name, str(dots), st.probes_left(c)])
	for x in snap.stacks:
		if x.p.any(func(v): return float(v) > 1.001):
			_note("画出来的读条不超过满格", "%s %s" % [where, x.p])
		var runs: int = (["progress"] + State.SIDE).filter(func(k): return float(st.stacks[x.i].get(k, 0.0)) > 0.0).size()
		if x.p.size() < runs:
			_note("在读条的一摞都画进度条", "%s　在读 %d 样，画了 %d 条" % [where, runs, x.p.size()])
	for l in snap.links:
		if not st.cards.has(l[1]) or not st.cards.has(l[2]):
			_note("画出来的线两头的卡都在", where)
	var shown := {}
	for x in snap.stacks:
		for k in x.c:
			shown[k[0]] = true
	for h in snap.hints:
		if h[1] != "pay" and not shown.has(h[0]):
			_note("教学的框只框桌上看得见的卡", "%s %s" % [where, h])
	var seen_lines := {}
	for l in snap.links:
		if l[4] == "run":
			continue
		var k2 := "%d-%d-%s" % [mini(l[1], l[2]), maxi(l[1], l[2]), l[4]]
		if seen_lines.has(k2) and l[4] != "yes" and l[4] != "ans":
			_note("两张卡之间同一种线只画一根", "%s：%s 和 %s（%s）" % [where, st.cards[l[1]].name, st.cards[l[2]].name, l[4]])
		seen_lines[k2] = true
