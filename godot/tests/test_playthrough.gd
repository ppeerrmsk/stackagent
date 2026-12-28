extends SceneTree
## 机器人通关：只发意图，从开局打到拿下最后那家组织。五种打法各打几个世界，打印用时和几个比例。
## 运行：godot --headless --path . -s tests/test_playthrough.gd -- [--style=plain] [--seeds=6] [--first=1] [--verbose]
## 通过 = 每一局都不卡死、不出错；plain 打法至少九成通关。

const State = preload("res://core/table_state.gd")
const Bot = preload("res://tests/bot.gd")
const ARMS := 8      # 动武打法到第四段时额外拿到几件武器
const LIMIT := 5400.0       # 游戏里一个半小时还没分出胜负就算卡住
const PACE := 4.0           # 机器人多久动一下手（游戏里的秒），和不熟的人差不多

var args := {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var styles: Array = [args.style] if args.has("style") else Bot.STYLES
	var n := int(args.get("seeds", "6"))
	var first := int(args.get("first", "1"))
	var bad := 0
	for style in styles:
		var won := 0
		var lost := 0
		var time: Array = []
		var sum := {}
		for k in n:
			var r := _play(first + k, style)
			won += int(r.result == "win")
			lost += int(r.result == "lose")
			if r.result == "win":
				time.append(r.t / 60.0)
			for key in r.tale:
				sum[key] = sum.get(key, 0) + r.tale[key]
			if args.has("verbose") or r.result != "win":
				print("  %s 世界 %d：%s，%.0f 分钟，第 %d 段，%s" % [style, first + k, r.result if r.result != "" else "卡住", r.t / 60.0, r.stage, r.tale])
		time.sort()
		var took: int = maxi(1, sum.get("taken", 0))
		print("%-9s 赢 %d 输 %d 卡住 %d / %d　用时 %s 分钟　每局拿下 %.1f 张：带人进去 %d%%　花现金 %d%%　动武 %d%%　每局来人 %.1f　被抓走 %.1f 张　长 %.1f 次　欠薪 %.1f 人次" % [
			style, won, lost, n - won - lost, n, "-" if time.is_empty() else "%.0f–%.0f" % [time[0], time[-1]], took / float(n),
			sum.get("inside", 0) * 100 / took, sum.get("bought", 0) * 100 / took, sum.get("red", 0) * 100 / took,
			sum.get("ropes", 0) / float(n), sum.get("snatched", 0) / float(n), sum.get("grown", 0) / float(n), sum.get("unpaid", 0) / float(n)])
		print("          掩护：每局暴露 %.1f 次（没付上掩护费 %.1f）　躲过风头 %.1f　守住 %.1f　组织出钱 %.1f 张　洗钱 %.1f 张　设隔断 %.1f 次　对手长回 %.1f 个\n          方法：绑架 %.1f　暗杀 %.1f　狙击 %.1f　清洗 %.1f　学会 %.1f　长级 %.1f　查明死因 %d/%d\n          产业：挖币 %.1f　制毒 %.1f　消音武器 %.1f　高价卖出 %.1f　脱手设施 %.1f" % [
			sum.get("exposed", 0) / float(n), sum.get("unpaid", 0) / float(n), sum.get("cleaned", 0) / float(n), sum.get("repelled", 0) / float(n), sum.get("income", 0) / float(n), sum.get("washed", 0) / float(n), sum.get("buffered", 0) / float(n), sum.get("regrown", 0) / float(n),
			sum.get("method_abduct", 0) / float(n), sum.get("method_kill", 0) / float(n), sum.get("method_snipe", 0) / float(n), sum.get("purged", 0) / float(n), sum.get("learned", 0) / float(n), sum.get("method_grown", 0) / float(n), sum.get("death_known", 0), n,
			sum.get("rig", 0) / float(n), sum.get("cook", 0) / float(n), sum.get("armory", 0) / float(n), sum.get("sold_dear", 0) / float(n), sum.get("offloaded", 0) / float(n)])
		var g := func(k: String) -> float: return sum.get(k, 0) / float(n)
		var cin: float = g.call("$job") + g.call("$account") + g.call("$sale") + g.call("$ransom") + g.call("$offload") + g.call("$income") + g.call("$case") + g.call("$washed")
		print("          资金：每局进 %.1f 张（委托 %.1f　账户 %.1f　卖东西 %.1f　赎金 %.1f　脱手 %.1f　组织 %.1f　开局 %.1f　洗出 %.1f）　出 %.1f 张（掩护费 %.1f　其余 %.1f）　被追踪的进 %.1f　局末剩 %.1f\n          资源：物资 进 %.1f 用 %.1f　东西 进 %.1f 用 %.1f　每局 %.1f 分钟，清查 %.1f 次，局末 %.1f 人" % [
			cin, g.call("$job"), g.call("$account"), g.call("$sale"), g.call("$ransom"), g.call("$offload"), g.call("$income"), g.call("$case"), g.call("$washed"),
			g.call("$out"), g.call("$cover"), g.call("$out") - g.call("$cover"), g.call("$marked"), g.call("_cash"),
			g.call("+goods"), g.call("-goods"), g.call("+item"), g.call("-item"), g.call("_mins"), g.call("_paydays"), g.call("_people")])
		print("          黑市：每局买货 %.1f 件花 %.1f 张　交单 %.1f　药房实验室收 %.1f　氛围 恶名 %.1f 达观 %.1f 感召 %.1f　名声 冷酷 %.1f 进步 %.1f 威望 %.1f　费曼得到 %d/%d" % [
			g.call("shopped"), g.call("$shop"), g.call("order"), g.call("clinic"), g.call("mood_cold"), g.call("mood_calm"), g.call("mood_charm"), g.call("fame_cold"), g.call("fame_calm"), g.call("fame_charm"), sum.get("_feynman", 0), n])
		if style == "plain" and won * 10 < n * 9:
			bad += 1
	print("RESULT: %s" % ("OK" if bad == 0 else "FAIL"))
	quit(bad)


func _play(seed_value: int, style: String) -> Dictionary:
	var st = State.new(seed_value)
	var bot = Bot.new(st, style)
	var armed := false
	var mark := 0
	var acts := {}
	while st.result == "" and st.elapsed < LIMIT:
		if style == "force" and st.stage >= 4 and not armed:      # 动武打法是给“来人”做的压力测试：到了红边那一段，多给它几件武器，不然它手里没东西可动武
			armed = true
			st._give("item", ARMS, st._desk_spot(), "force")
		var did: String = bot.step()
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
		for i in 16:
			st.tick(PACE / 16.0)
	st.tale["_people"] = st.my_people().size()
	st.tale["_mins"] = st.elapsed / 60.0
	st.tale["_paydays"] = st.paydays
	st.tale["_cash"] = st.purse().size()
	st.tale["_feynman"] = 1 if st.cards.values().any(func(c): return c.get("method", "") == "feynman") else 0
	if st.result == "":      # 卡住了：说清楚卡在什么样子
		st.tale["_owed"] = st.my_people().filter(func(c): return st.cards[c].has("hot")).size()
		st.tale["_orgs"] = st.world.orgs.filter(func(o): return st.owned(o)).size()
		st.tale["_hunts"] = st.hunts.size()
	return {"result": st.result, "t": st.elapsed, "tale": st.tale, "stage": st.stage}
