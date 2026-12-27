extends SceneTree
## 战役通关：机器人只发意图，从序幕打到结局。确认整条长线走得通，并量每一章花多少游戏内时间。
## 运行：godot --headless --path . -s tests/test_campaign.gd [-- --seeds=3 --verbose]

const GameState = preload("res://core/game_state.gd")
const Bot = preload("res://tests/ops_bot.gd")
const Db = preload("res://data/db.gd")
const Loc = preload("res://core/loc.gd")
const Icons = preload("res://ui/icons.gd")
const UI = preload("res://ui/ui.gd")
const View = preload("res://game/table_view.gd")

var spill := {}      # 卡面上排不下、伸到卡外面的小项：卡的种类 + 图标 → 有多宽


## 这时候桌上每张卡的小项，是不是都在卡里面
func look(st) -> void:
	for cid in st.cards:
		if st._hidden(cid):
			continue
		for row in View.lines(st._face(cid)[2], st.cards[cid].inside.size(), st._rows(cid).size()):
			var wide: float = Icons.layout(row, View.ROOM, View.ITEM, View.ITEM_COL, UI.F_BODY)[3]
			if wide > View.ROOM:
				spill["%s %s" % [st.cards[cid].type, str(row)]] = wide


var LIMIT := 90000.0       # 一局最多走这么多游戏内秒数（--until=秒 可以改短）
const STALL := 9000.0      # 一章最多这么久，再久算卡住


## 一段时间里的体验数字。
##   得手间隔：两次“拿到东西 / 办成事”之间隔多久（中位、最长）——爽不爽
##   新事间隔：两件新的事之间最长隔多久——三分钟一个刺激
##   挨打：这一段被对方得手几次
##   空转：机器人想不出任何可做的事的时间占比——干等
## 乐趣的五个数（docs/design/opening-rebuild.md）：学到新东西的间隔、每 3 分钟做了几种事、连线占比、发薪日有多紧、选择的次数。
const LINKING := ["case_probe"]
const NOISE := ["case_show", "case_answer", "hypo", "equip"]      # 机器人会重复点的；不算进“做了几件事”的分母
const CHOICES := ["hypo", "test", "bribe", "sell", "fix", "repay"]
func fun(bot, news: Array, pays: Array, from: float, to: float, picks: Array = []) -> String:
	var gaps: Array = []
	var last := from
	for t in news:
		if t >= from and t <= to:
			gaps.append(t - last)
			last = t
	gaps.append(to - last)
	gaps.sort()
	var kinds := {}
	var link := 0
	var all := 0
	var pick := 0
	var per_win: Array = []
	var w0 := from
	var cur := {}
	for e in bot.log:
		if e[0] < from or e[0] > to:
			continue
		while e[0] >= w0 + 180.0:
			per_win.append(cur.size())
			cur = {}
			w0 += 180.0
		cur[e[1]] = true
		kinds[e[1]] = true
		if NOISE.has(e[1]):
			continue
		all += 1
		if LINKING.has(e[1]):
			link += 1
		pass
	per_win.append(cur.size())
	per_win.sort()
	var tight := 0
	var n := 0
	var share := 0.0
	for p in pays:
		if p[0] >= from and p[0] <= to:
			n += 1
			share += float(p[2]) / maxf(1.0, float(p[1] + p[2]))
			if p[1] < p[2]:
				tight += 1
	pick = picks.filter(func(t): return t >= from and t <= to).size()
	return "新东西 间隔中位 %.0f 最长 %.0f｜每 3 分钟 %d 种事｜连线 %d%%｜发薪 %d 次、吃紧 %d 次、占手上的钱 %d%%｜选择 %.1f/5分" % [
		gaps[gaps.size() / 2], gaps[-1], per_win[per_win.size() / 2], (link * 100 / all) if all > 0 else 0, n, tight, int(share * 100.0 / maxf(1.0, n)),
		float(pick) * 300.0 / maxf(1.0, to - from)]


func feel(st, from: float, to: float, idle: float, ops: int = -1) -> String:
	var wins: Array = []
	var news: Array = []
	var hits := 0
	for b in st.sys.director.beats:
		if b[0] < from or b[0] > to:
			continue
		match b[1]:
			"win": wins.append(b[0])
			"new": news.append(b[0])
			"hit": hits += 1
	var gaps := func(ts: Array) -> Array:
		var out: Array = []
		var last := from
		for t in ts + [to]:
			out.append(t - last)
			last = t
		out.sort()
		return out
	var wg: Array = gaps.call(wins)
	var ng: Array = gaps.call(news)
	var mins: float = maxf(0.01, (to - from) / 60.0)
	return "操作 %s/分｜得手 %.1f/分 间隔中位 %.0f 最长 %.0f｜新事最长隔 %.0f｜挨打 %d｜空转 %.0f%%" % [
		"-" if ops < 0 else "%.1f" % (ops / mins), wins.size() / mins, wg[wg.size() / 2], wg[-1],
		ng[-1], hits, 100.0 * idle / maxf(1.0, to - from)]


var STYLE := "base"        # --style=名字：机器人用哪种极端打法（ops_bot.gd 的 STYLES）
func play(seed_value: int, verbose: bool, skip: int = 0) -> Dictionary:
	var st = GameState.new(seed_value)
	st.sys.archive.persist = false
	var bot = Bot.new(st)
	bot.style = Bot.STYLES.get(STYLE, {})
	var marks: Array = []
	var chap: String = st.sys.campaign.chap
	var t0 := 0.0
	var guard := 0
	var stuck_t := 0.0
	var idle := 0.0
	var ops0 := 0          # 这一章开始时机器人已经做过几次操作（给线索板翻卡不算）
	var ops_now := func() -> int:
		var n := 0
		for k in bot.acts:
			if k != "case_show":
				n += int(bot.acts[k])
		return n
	for i in skip:           # --from=N：前 N 章直接跳过，给一点家底，单看后面的章节
		st.debug("chapter", 0)
		st.intent(1, "brief_ok", null)
	if skip > 0:
		st.debug("give", ["cash", 60])
		for i in 4:
			st.sys.agents.spawn_talent(Vector2(900 + i * 120, 500), "", true)
	var peak := 0
	var news: Array = []       # 第一次见到一样东西的时刻
	var seen_n: int = st.sys.archive.seen.size()
	var pays: Array = []       # [时刻, 付完剩多少, 应付]
	var cyc: int = 0
	var picks: Array = []      # 做了一次三选一的时刻
	var pick_n: int = 0
	var boosted := skip == 0
	while not st.sys.campaign.ended and not st.sys.campaign.over and st.elapsed < LIMIT and st.elapsed - t0 < STALL and guard < 400000:
		guard += 1
		var acts0: int = bot.acts.values().reduce(func(a, b): return a + b, 0)
		bot.step()
		if bot.acts.values().reduce(func(a, b): return a + b, 0) == acts0:
			idle += 2.0
		if verbose and guard % 100 == 0:
			var kinds := {}
			for c in st.cards.values():
				kinds[c.type] = kinds.get(c.type, 0) + 1
			var big := {}
			for k in kinds:
				if kinds[k] >= 8:
					big[k] = kinds[k]
			print("    … %s  %.0f 秒  卡 %d  %s  %s" % [chap, st.elapsed, st.cards.size(), str(st.sys.campaign.goals()), str(big)])
			print("      钱 %d  被追踪 %d  应付 %d  人 %d  暴露 %d  走人 %d  对方 %s" % [st.cash(), kinds.get("hot_cash", 0), st.sys.economy.due(),
				st.sys.agents.roster().size(), int(st.sys.threat.heat), st.sys.campaign.count("left"),
				str(st.cards.values().filter(func(c): return c.type == "target").map(func(c): return int(st.sys.threat.theirs(c.get("id", -1))) if false else c.get("name", "")))])
			var cc = st.sys.campaign
			print("      进账 %d  卖 %d  贱卖 %d  结案 %d  委托 %d  下手 %d  订单 %d  买 %d  建 %d  洗 %d  发薪 %d  查封 %d  事端害 %d  打 %d 输 %d" % [cc.count("made:cash"), cc.count("sold"), cc.count("resold"), cc.count("case"), cc.count("commission"), cc.count("job:steal"), cc.count("contract"), cc.count("buy"), cc.count("build"), cc.count("job:launder"), cc.count("payday"), cc.count("sealed"), cc.count("harmed"), cc.count("raid"), cc.count("lost")])
			var mk: Array = []
			for mc in st.cards.keys().filter(func(c): return st.cards[c].type == "mark"):
				var mj: Dictionary = st.cards[mc].jobs[0]
				mk.append("%s≥%d 能做 %d 闲且能做 %d" % [mj.worker, int(mj.get("min", 0)), st.sys.agents.roster().filter(func(a): return st.sys.agents.can_do(a, mj)).size(), bot._idle_agents().filter(func(a): return st.sys.agents.can_do(a, mj)).size()])
			print("      可下手 出 %d 过期 %d  线索 %d 查 %d 开案 %d 线索板 %d  现在 %s  闲人 %d 伤 %d" % [cc.count("mark"), cc.count("lapsed"), cc.count("clue"), cc.count("probe"), cc.count("case_open"), st.active_cases().size(), str(mk), bot._idle_agents().size(), st.sys.agents.roster().filter(func(a): return st.sys.agents.blocked(a)).size()])
			if not st.cards.values().filter(func(c): return c.type == "final").is_empty():      # 最后一战迟迟不打：看看人都在干什么
				var who: Array = []
				for a in st.sys.agents.roster():
					who.append("%s%s%s 武%d" % ["环" if st.sys.agents.flags(a).has("no_dominate") else "-",
						"伤" if st.sys.agents.blocked(a) else "", "忙" if st.agent_busy(a) else "", st.sys.agents.force(a)])
				print("      人 %s  歇到 %.0f  输 %d" % [str(who), bot.rest_until, st.sys.campaign.count("lost")])
		for i in 4:
			st.tick(0.5)
		if guard % 15 == 0:
			look(st)
		peak = maxi(peak, st.sys.economy.store_used())
		if st.sys.archive.seen.size() > seen_n:
			seen_n = st.sys.archive.seen.size()
			news.append(st.elapsed)
		if st.sys.campaign.count("pick") > pick_n:
			pick_n = st.sys.campaign.count("pick")
			picks.append(st.elapsed)
		if st.sys.campaign.count("cycle") > cyc:
			cyc = st.sys.campaign.count("cycle")
			pays.append([st.elapsed, st.cash(), st.sys.economy.due()])
		if not boosted and st.elapsed > 400.0:      # 跳章的局：补上这时候该有的等级
			boosted = true
			st.debug("xp", 12 + skip * 3)
		if st.sys.campaign.chap != chap:
			marks.append([chap, st.elapsed - t0])
			if verbose:
				print("  %s 用时 %.0f 秒  人 %d  钱 %d  暴露 %.0f  失手 %d" % [chap, st.elapsed - t0,
					st.sys.agents.roster().size(), st.cash(), st.sys.threat.heat, st.sys.threat.pressure])
				print("      ", feel(st, t0, st.elapsed, idle, ops_now.call() - ops0))
				print("      ", fun(bot, news, pays, t0, st.elapsed, picks), "  走人 ", st.sys.campaign.count("quit"))
				print("      库存 %d/%d（本章最高 %d）  人手 %d/%d  贱卖 %d 次  仓库 %d 厂房 %d" % [st.sys.economy.store_used(), st.sys.economy.store_cap(), peak,
					st.sys.agents.roster().size(), st.sys.agents.crew_cap(), st.sys.campaign.count("overflow"),
					st.cards.values().filter(func(c): return c.type == "warehouse").size(), st.cards.values().filter(func(c): return c.type == "plant").size()])
				peak = 0
			idle = 0.0
			ops0 = ops_now.call()
			chap = st.sys.campaign.chap
			t0 = st.elapsed
	if verbose:
		print("  （%s 没打完）%.0f 秒  %s" % [chap, st.elapsed - t0, feel(st, t0, st.elapsed, idle)])
		print("  全程  ", feel(st, 0.0, st.elapsed, 0.0, ops_now.call()))
	return {"gap": st.sys.director.max_gap, "ok": st.sys.campaign.ended, "chap": chap, "time": st.elapsed, "marks": marks, "acts": bot.acts,
		"goals": st.sys.campaign.goals(), "stats": st.sys.campaign.stats, "st": st, "bot": bot}


func _init() -> void:
	var seeds := 3
	var verbose := false
	var skip := 0
	var first := 101      # --first=N：从哪个种子开始
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		if a.begins_with("--from="):
			skip = int(a.substr(7))
		if a.begins_with("--first="):
			first = int(a.substr(8))
		if a.begins_with("--until="):
			LIMIT = float(a.substr(8))
		if a.begins_with("--style="):
			STYLE = a.substr(8)
		if a == "--verbose":
			verbose = true
	var bad: Array = Db.check(Loc)
	for b in bad:
		print("BAD ", b)
	var won := 0
	var total := 0.0
	for i in seeds:
		var r := play(first + i * 17, verbose, skip)
		print("世界 %d：%s  停在 %s  游戏内 %.0f 秒（%.1f 小时）  最长安静 %.0f 秒" % [first + i * 17, "通关" if r.ok else "没通", r.chap, r.time, r.time / 3600.0, r.get("gap", 0.0)])
		var pays: int = int(r.stats.get("cycle", 0))
		print("SUMMARY ", JSON.stringify({"style": STYLE, "seed": first + i * 17, "ok": r.ok, "chap": r.chap, "t": int(r.time), "cash": r.st.cash(), "crew": r.st.sys.agents.roster().size(),
			"heat": int(r.st.sys.threat.heat), "pays": pays, "stats": r.stats, "acts": r.acts}))
		if verbose:
			print("STATS ", JSON.stringify(r.stats))
			print("ACTS ", JSON.stringify(r.acts))
		if not r.ok:
			print("  目标 ", r.goals)
			print("  计数 ", r.stats)
			print("  动作 ", r.acts)
			var kinds := {}
			for cid in r.st.cards:
				kinds[r.st.cards[cid].type] = kinds.get(r.st.cards[cid].type, 0) + 1
			print("  桌面 ", kinds)
			for cid in r.st.cards:
				if r.st.cards[cid].type == "target" and r.st.cards[cid].has("op"):
					print("  目标卡 对方 %d  %s  削 %d 借 %d" % [r.st.sys.threat.theirs(cid), str(r.st.cards[cid].op.crew), int(r.st.cards[cid].op.get("cut", 0)), int(r.st.cards[cid].op.get("aid", 0))])
			var who: Array = []
			for a in r.st.sys.agents.roster():
				who.append("%d%s %s" % [r.st.sys.agents.force(a, {"kind": "raid"}), "伤" if r.st.sys.agents.blocked(a) else "", str(r.st.cards[a].inside)])
			for cid in r.st.cards:
				if r.st.cards[cid].type == "talent":
					print("  人选 ", r.st.cards[cid].get("jobs", []), "  上限 ", r.st.sys.agents.crew_cap(), "  级 ", r.st.sys.campaign.rank(), "  会谈的 ", r.st.sys.agents.roster().filter(func(a): return r.st.cards[cid].has("jobs") and r.st.sys.agents.can_do(a, r.st.cards[cid].jobs[0])).size())
			print("  我方 ", who, "  歇到 ", r.bot.rest_until, " 现在 ", r.st.elapsed)
		else:
			won += 1
			total += r.time
	print("RESULT: %d / %d 通关%s" % [won, seeds, "" if won == 0 else "，平均游戏内 %.1f 小时（机器人不停手、不犹豫）" % (total / won / 3600.0)])
	print("伸到卡外面的小项：", spill)
	quit(0 if won == seeds and bad.is_empty() and spill.is_empty() else 1)
