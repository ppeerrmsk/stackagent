extends SceneTree
## 机器人通关：只发意图，从开局打到拿下最后那家组织。五种打法各打几个世界，打印用时和几个比例。
## 运行：godot --headless --path . -s tests/test_playthrough.gd -- [--style=plain] [--seeds=6] [--first=1] [--verbose] [--journal=文件夹|off]
## 像人的手：--human=expert|steady|casual|novice（tests/human.gd）。不加就是老样子：每 4 秒一步，一步不花时间。
## 加了 --human 就会犯错（拖歪、挑错、漏掉一类事、晚发现来人）：--err=几倍（默认 1，0 = 不犯错），--only=slip|wrong|miss|notice 只留一种。
## --runs=K 每个世界跑 K 遍（世界一样，手上的乱数不一样），末尾打印误差：标准差和 95% 区间。
## --cap=N 最多养 N 名特工（看人数值多少）；--data=文件夹 每局存一份一分钟一行的时间线（csv）。
## 每种打法最后打印一份细账（tests/meter.gd）：特工的时间花在哪、有几名特工时每分钟进出多少、各段、各处设施。
## 每一局都写一份日志（默认在 user://journal_bot/playthrough），没赢的那几局会打印日志在哪。
## 通过 = 每一局都不卡死、不出错；plain 打法至少九成通关。

const State = preload("res://core/table_state.gd")
const Defs = preload("res://data/defs.gd")
const Bot = preload("res://tests/bot.gd")
const Journal = preload("res://core/journal.gd")
const Human = preload("res://tests/human.gd")
const Meter = preload("res://tests/meter.gd")
const ARMS := 8      # 动武打法到 S_ARMS 时额外拿到几件武器
const LIMIT := 5400.0       # 游戏里一个半小时还没分出胜负就算卡住
const PACE := 4.0           # 机器人多久动一下手（游戏里的秒），和不熟的人差不多

var args := {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var styles: Array = [args.style] if args.has("style") else Bot.STYLES
	var runs := maxi(1, int(args.get("runs", "1")))      # 每个世界跑几遍：世界一样，手上的乱数不一样
	var n := int(args.get("seeds", "6")) * runs
	var first := int(args.get("first", "1"))
	var bad := 0
	for style in styles:
		var won := 0
		var lost := 0
		var time: Array = []
		var sum := {}
		var meter = null
		var hands: Array = []
		var games: Array = []      # 每一局的几个数，算误差用
		var errs := {}
		for k in n:
			var r := _play(first + k / runs, style, k % runs)
			var mins: float = maxf(0.1, r.t / 60.0)
			var cash_in := 0
			for key in Meter.CASH_IN:
				cash_in += int(r.tale.get(key, 0))
			games.append({"win": float(r.result == "win"), "mins": mins, "in": cash_in / mins, "cover": int(r.tale.get("$cover", 0)) / mins, "ropes": int(r.tale.get("ropes", 0)) * 10.0 / mins,
				"exposed": int(r.tale.get("exposed", 0)) * 10.0 / mins, "unpaid": float(r.tale.get("unpaid", 0)), "snatched": float(r.tale.get("snatched", 0)), "taken": float(r.tale.get("taken", 0))})
			for e in r.errs:
				errs[e] = errs.get(e, 0.0) + r.errs[e]
			if meter == null:
				meter = r.meter
			else:
				meter.merge(r.meter)
			if r.human != null:
				hands.append(r.human)
			won += int(r.result == "win")
			lost += int(r.result == "lose")
			if r.result == "win":
				time.append(r.t / 60.0)
			for key in r.tale:
				sum[key] = sum.get(key, 0) + r.tale[key]
			if args.has("verbose") or r.result != "win":
				print("  %s 世界 %d：%s，%.0f 分钟，第 %d 段，%s" % [style, first + k / runs, r.result if r.result != "" else "卡住", r.t / 60.0, r.stage, r.tale])
				if r.log != "":
					print("    日志：", r.log)
				if r.human != null:
					print("    手：", r.human.report())
		time.sort()
		var took: int = maxi(1, sum.get("taken", 0))
		print("%-9s 赢 %d 输 %d 卡住 %d / %d　用时 %s 分钟　每局拿下 %.1f 张：带人进去 %d%%　花现金 %d%%　动武 %d%%　每局来人 %.1f　被抓走 %.1f 张　长 %.1f 次　欠薪 %.1f 人次" % [
			style, won, lost, n - won - lost, n, "-" if time.is_empty() else "%.0f–%.0f" % [time[0], time[-1]], took / float(n),
			sum.get("inside", 0) * 100 / took, sum.get("bought", 0) * 100 / took, sum.get("red", 0) * 100 / took,
			sum.get("ropes", 0) / float(n), sum.get("snatched", 0) / float(n), sum.get("grown", 0) / float(n), sum.get("unpaid", 0) / float(n)])
		print("          掩护：每局暴露 %.1f 次（没付上掩护费 %.1f）　躲过风头 %.1f　躲过狙击 %.1f　组织出钱 %.1f 张　洗钱 %.1f 张　对手长回 %.1f 个\n          方法：绑架 %.1f　暗杀 %.1f　狙击 %.1f　清洗 %.1f　学会 %.1f　长级 %.1f　查明死因 %d/%d\n          产业：挖币 %.1f　制毒 %.1f　消音武器 %.1f　高价卖出 %.1f　脱手设施 %.1f" % [
			sum.get("exposed", 0) / float(n), sum.get("unpaid", 0) / float(n), sum.get("cleaned", 0) / float(n), sum.get("sheltered", 0) / float(n), sum.get("income", 0) / float(n), sum.get("washed", 0) / float(n), sum.get("regrown", 0) / float(n),
			sum.get("method_abduct", 0) / float(n), sum.get("method_kill", 0) / float(n), sum.get("method_snipe", 0) / float(n), sum.get("purged", 0) / float(n), sum.get("learned", 0) / float(n), sum.get("method_grown", 0) / float(n), sum.get("death_known", 0), n,
			sum.get("rig", 0) / float(n), sum.get("cook", 0) / float(n), sum.get("armory", 0) / float(n), sum.get("sold_dear", 0) / float(n), sum.get("offloaded", 0) / float(n)])
		var g := func(k: String) -> float: return sum.get(k, 0) / float(n)
		var cin: float = g.call("$job") + g.call("$account") + g.call("$sale") + g.call("$ransom") + g.call("$offload") + g.call("$income") + g.call("$case") + g.call("$washed") + g.call("$fake") + g.call("$buzz")
		print("          资金：每局进 %.1f 张（委托 %.1f　账户 %.1f　卖东西 %.1f　赎金 %.1f　脱手 %.1f　组织 %.1f　开局 %.1f　洗出 %.1f）　出 %.1f 张（掩护费 %.1f　其余 %.1f）　被追踪的进 %.1f　局末剩 %.1f\n          资源：素材 进 %.1f 用 %.1f　东西 进 %.1f 用 %.1f　每局 %.1f 分钟，清查 %.1f 次，局末 %.1f 人" % [
			cin, g.call("$job"), g.call("$account"), g.call("$sale"), g.call("$ransom"), g.call("$offload"), g.call("$income"), g.call("$case"), g.call("$washed"),
			g.call("$out"), g.call("$cover"), g.call("$out") - g.call("$cover"), g.call("$marked"), g.call("_cash"),
			g.call("+goods"), g.call("-goods"), g.call("+item"), g.call("-item"), g.call("_mins"), g.call("_paydays"), g.call("_people")])
		var kinds: Array = Defs.THINGS.keys().filter(func(k): return sum.has("made_" + k))
		print("          造的：%s　加工 实验室 %.1f 会所 %.1f 药房 %.1f 军械铺 %.1f 保管库 %.1f　码头 %.1f 暗港 %.1f　假钞卖出 %.1f 张" % ["　".join(kinds.map(func(k): return "%s %.1f" % [Defs.THINGS[k].sub, g.call("made_" + k)])),
			g.call("lab"), g.call("club"), g.call("pharmacy"), g.call("armory"), g.call("vault"), g.call("dock"), g.call("port"), g.call("$fake")])
		print("          黑市：每局买货 %.1f 件花 %.1f 张　交单 %.1f　氛围 恶名 %.1f 达观 %.1f 感召 %.1f　名声 冷酷 %.1f 进步 %.1f 威望 %.1f　费曼得到 %d/%d" % [
			g.call("shopped"), g.call("$shop"), g.call("order"), g.call("mood_cold"), g.call("mood_calm"), g.call("mood_charm"), g.call("fame_cold"), g.call("fame_calm"), g.call("fame_charm"), sum.get("_feynman", 0), n])
		print("          热点：每局来 %.1f 件　投满 %.1f　没投满 %.1f　投进 %.1f 张　得现金 %.1f 张　%s" % [g.call("buzz"), g.call("buzz_won"), g.call("buzz_part"), g.call("buzz_spent"), g.call("$buzz"),
			"　".join(Defs.BUZZ.keys().map(func(k): return "%s %d/%d" % [k, sum.get("buzz_won_" + k, 0), sum.get("buzz_won_" + k, 0) + sum.get("buzz_part_" + k, 0)]))])
		if not hands.is_empty():
			var real := 0.0
			var game := 0.0
			var acts := 0
			var stops := 0
			for h in hands:
				real += h.real
				game += h.game
				acts += h.acts
				stops += h.pauses
			print("          手（%s）：每局现实 %.0f 分钟，游戏里 %.0f 分钟（暂停着 %d%%，每分钟现实时间停 %.1f 次）　每局拖卡和拉线 %.0f 次，每次隔 %.1f 秒现实时间、%.1f 秒游戏时间" % [
				args.human, real / 60.0 / n, game / 60.0 / n, roundi(100.0 * (1.0 - game / maxf(1.0, real))), stops * 60.0 / maxf(1.0, real), acts / float(n), real / maxf(1.0, acts), game / maxf(1.0, acts)])
			print("          错（%s 倍%s）：每局拖歪 %.1f 次　挑的不是最省的 %.1f 次　漏掉一类事 %.1f 次　发现来人平均晚 %.1f 秒" % [args.get("err", "1"), "，只留 " + str(args.only) if args.has("only") else "",
				errs.get("slip", 0.0) / n, errs.get("wrong", 0.0) / n, errs.get("miss", 0.0) / n, errs.get("late", 0.0) / maxf(1.0, sum.get("ropes", 0))])
		print("          误差（%d 局；± 后面是局与局之间的标准差，括号里是平均数的 95%% 区间）：" % n)
		var wins := 0.0
		for gm in games:
			wins += gm.win
		var wl := _wilson(wins, n)
		print("            通关 %d%%（%d%%–%d%%）" % [roundi(100.0 * wins / n), roundi(100.0 * wl[0]), roundi(100.0 * wl[1])])
		for row in [["mins", "一局几分钟"], ["in", "每分钟进账"], ["cover", "每分钟掩护费"], ["ropes", "每 10 分钟来人"], ["exposed", "每 10 分钟暴露"], ["unpaid", "欠掩护费人次"], ["snatched", "被抓走的卡"], ["taken", "拿下的卡"]]:
			var m := 0.0
			for gm in games:
				m += gm[row[0]]
			m /= n
			var v := 0.0
			for gm in games:
				v += (gm[row[0]] - m) * (gm[row[0]] - m)
			var sd := sqrt(v / maxf(1.0, n - 1.0))
			var half := 1.96 * sd / sqrt(n)
			print("            %s %.2f ± %.2f（%.2f–%.2f）" % [row[1], m, sd, m - half, m + half])
		print(meter.report(n, sum))
		if style == "plain" and not args.has("human") and not args.has("cap") and won * 10 < n * 9:
			bad += 1
	print("RESULT: %s" % ("OK" if bad == 0 else "FAIL"))
	quit(bad)


## 通关率的 95% 区间（威尔逊）
func _wilson(wins: float, n: int) -> Array:
	var z := 1.96
	var p := wins / n
	var mid := (p + z * z / (2.0 * n)) / (1.0 + z * z / n)
	var half := z * sqrt(p * (1.0 - p) / n + z * z / (4.0 * n * n)) / (1.0 + z * z / n)
	return [maxf(0.0, mid - half), minf(1.0, mid + half)]


## 游戏里的钟走 wait 秒
func _run(st, meter, wait: float) -> void:
	while wait > 0.001:
		var dt := minf(0.25, wait)
		wait -= dt
		st.tick(dt)
		meter.tick(dt)


func _play(seed_value: int, style: String, run := 0) -> Dictionary:
	var st = State.new(seed_value)
	var to := Journal.bot_dir(args, "playthrough")
	var journal = Journal.new(st, to, style) if to != "" else null
	var bot = Bot.new(st, "plain" if style in ["slow", "afk"] else style)      # slow：手慢，五下里只动一下；afk：玩五分钟，挂机三分钟
	var human = Human.new(args.human, seed_value * 1000 + run) if args.has("human") else null
	if human != null:      # 会犯的错：--err=几倍（0 不犯错），--only=只留哪一种
		human.arm(bot, float(args.get("err", "1")), str(args.get("only", "")))
	var meter = Meter.new(st)
	if args.has("cap"):
		bot.cap = int(args.cap)
	var beat := 0
	var armed := false
	var mark := 0
	var acts := {}
	while st.result == "" and st.elapsed < LIMIT:
		if style == "force" and st.stage >= Defs.S_ARMS and not armed:      # 动武打法是给“来人”做的压力测试：到了红边那一段，多给它几件武器，不然它手里没东西可动武
			armed = true
			st._give("item", ARMS, st._desk_spot(), "force")
		beat += 1
		if st.hq_tier() > int(st.tale.get("_tier", 0)):      # 指挥所每一级是第几分钟建成的
			st.tale["_tier"] = st.hq_tier()
			st.tale["_hq%d" % st.hq_tier()] = roundi(st.elapsed / 60.0)
		if not st.tale.has("_full") and st.waiting_orgs().size() > 0:      # 名额头一回不够是第几分钟、第几段
			st.tale["_full"] = roundi(st.elapsed / 60.0)
			st.tale["_full_stage"] = st.stage
		if human != null:      # 像人的手：先看、先想，游戏里的钟照走
			_run(st, meter, human.before(st, bot))
			if st.result != "":
				break
		var did: String = "" if (style == "slow" and beat % 5 != 0) or (style == "afk" and fmod(st.elapsed, 480.0) > 300.0) or (human != null and human.forgets()) else bot.step()
		meter.stepped(did)
		if journal != null and did != "":
			journal.note("机器人", "上面几步是在 " + did)
		if args.has("trace"):
			acts[did] = acts.get(did, 0) + 1
			var every := float(args.get("every", "300"))
			if int(st.elapsed / every) != mark:
				mark = int(st.elapsed / every)
				print("    %d 秒：第 %d 段 特工 %d（掩护费 %d，暴露 %d）人手 %d 现金 %d 被追踪 %d 组织 %d 来人 %d　%s" % [int(st.elapsed), st.stage, st.my_people().size(), bot.payroll(), st.my_people().filter(func(c): return st.cards[c].has("hot")).size(),
					st.my_staff().size(), st.purse().size(), st.cards.values().filter(func(c): return c.has("marked")).size(), st.cards.values().filter(func(c): return c.own and c.type == "org").size(), st.hunts.size(), acts])
				for h in st.hunts:
					print("        来人 %s（%s，价 %d）→ %s，还有 %.0f 秒%s" % [st.cards[h].name, st.cards[h].icons, st.price(h), st.cards[st.hunts[h].tied].name, st.hunts[h].left, "，扣着人" if st.hunts[h].hold else ""])
				acts = {}
		_run(st, meter, PACE if human == null else human.after(bot, did))      # 像人的手：拖这几下花了多久
	if journal != null and human != null:
		journal.note("机器人", "手（%s）：%s" % [args.human, human.report()])
	if journal != null:
		journal.close("机器人（%s）：%s" % [style, st.result if st.result != "" else "卡住"])
	st.tale["_people"] = st.my_people().size()
	st.tale["_mins"] = st.elapsed / 60.0
	st.tale["_paydays"] = st.paydays
	st.tale["_cash"] = st.purse().size()
	st.tale["_feynman"] = 1 if st.cards.values().any(func(c): return c.get("method", "") == "feynman") else 0
	if st.result == "":      # 卡住了：说清楚卡在什么样子
		st.tale["_owed"] = st.my_people().filter(func(c): return st.cards[c].has("hot")).size()
		st.tale["_orgs"] = st.world.orgs.filter(func(o): return st.owned(o)).size()
		st.tale["_hunts"] = st.hunts.size()
		var plan: int = st.project()
		if plan != -1:      # 卡住时指挥所还差什么
			for k in st.lacks(plan):
				st.tale["_lacks_" + k] = st.lacks(plan)[k]
	if args.has("data"):
		DirAccess.make_dir_recursive_absolute(args.data)
		var f := FileAccess.open("%s/%s%s%s_seed%d.csv" % [args.data, style, "_" + str(args.human) if human != null else "", "_cap" + str(args.cap) if args.has("cap") else "", seed_value * 10 + run], FileAccess.WRITE)
		f.store_string(meter.csv())
		f.close()
	return {"result": st.result, "t": st.elapsed, "tale": st.tale, "stage": st.stage, "log": journal.where() if journal != null else "", "meter": meter, "human": human, "errs": bot.errs}
