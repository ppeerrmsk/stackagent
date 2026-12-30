extends RefCounted
## 量一局：每隔几秒看一眼每名特工在干什么，把这段时间里进出的现金、拿下的卡、做出来的东西记到
## “当时有几名特工”“当时是第几段”两本账上。只读状态，不改。通关测试用（tests/test_playthrough.gd）。
##
## 回答三个问题：
##   特工的时间花在哪（acts）；人手够不够（闲着几个、一个闲的都没有的时间占多少）；
##   多一名特工多挣多少（by_n：有 n 名特工的那些分钟里，每分钟进出多少）；每处设施出一件要几个人分钟（works）。

const Defs = preload("res://data/defs.gd")
const CASH_IN := ["$job", "$account", "$sale", "$ransom", "$offload", "$income", "$case", "$washed", "$fake", "$buzz"]
const WATCH := ["$cover", "$out", "$shop", "$marked", "taken", "dug", "worked", "+goods", "-goods", "+item", "-item", "exposed", "ropes", "unpaid", "snatched", "killed", "recruited", "trained"]
const EVERY := 2.0        # 几秒看一眼
const ROW_EVERY := 60.0   # 时间线多久记一行

var st
var acts := {}        # 在干什么 -> 特工秒
var by_n := {}        # 能干活的特工数 -> {secs, idle, none_idle, hot, in, 以及 WATCH 里每一样}
var by_stage := {}    # 第几段 -> 同上，多一个 agents（特工秒）
var works := {}       # 设施干的哪一种 -> 特工秒
var have := {}        # 设施干的哪一种 -> 在你手里一共几秒（几处就算几份）
var busy := {}        # 设施干的哪一种 -> 其中在读条的几秒
var games_with := {}  # 设施干的哪一种 -> 这一局有过（1）
var rows: Array = []  # 时间线，一分钟一行
var steps := {}       # 机器人每一步做的是什么 -> 几次
var _last := {}
var _wait := 0.0
var _row_at := 0.0


func _init(state) -> void:
	st = state


func stepped(did: String) -> void:
	steps[did if did != "" else "（没事可做）"] = int(steps.get(did if did != "" else "（没事可做）", 0)) + 1


## 游戏里又过了 dt 秒
func tick(dt: float) -> void:
	_wait += dt
	if _wait < EVERY:
		return
	var span := _wait
	_wait = 0.0
	var people: Array = st.my_people()
	var able: Array = people.filter(func(p): return not st.cards[p].has("train"))
	var n := able.size()
	var idle := 0
	var hot := 0
	for p in people:
		var w := what(p)
		acts[w] = float(acts.get(w, 0.0)) + span
		if w == "闲着":
			idle += 1
		if w.begins_with("干活:"):
			works[w.trim_prefix("干活:")] = float(works.get(w.trim_prefix("干活:"), 0.0)) + span
		if st.cards[p].has("hot"):
			hot += 1
	for c in st.cards:      # 手里的每处设施：有多久，其中在干活的多久
		var card: Dictionary = st.cards[c]
		if card.type == "place" and card.own and Defs.WORKS.has(card.does) and not ["market", "order"].has(card.does) and st.base(c) == c:
			have[card.does] = float(have.get(card.does, 0.0)) + span
			games_with[card.does] = 1
			if st.job_at(card.stack) != "":
				busy[card.does] = float(busy.get(card.does, 0.0)) + span
	var gain := {}
	for key in CASH_IN + WATCH:
		var now := int(st.tale.get(key, 0))
		gain[key] = now - int(_last.get(key, 0))
		_last[key] = now
	for book in [_book(by_n, n), _book(by_stage, st.stage)]:
		book.secs += span
		book.agents += span * n
		book.idle += span * idle
		book.hot += span * hot
		book.none_idle += span if idle == 0 else 0.0
		book.hunted += span if not st.hunts.is_empty() else 0.0
		for key in gain:
			if CASH_IN.has(key):
				book["in"] += gain[key]
			book[key] = int(book.get(key, 0)) + gain[key]
	if st.elapsed >= _row_at:
		_row_at = st.elapsed + ROW_EVERY
		var cash_in := 0
		for key in CASH_IN:
			cash_in += int(st.tale.get(key, 0))
		rows.append([roundi(st.elapsed), st.stage, n, people.size() - n, st.upkeep(), st.purse().size(), st.cards.values().filter(func(c): return c.has("marked") and c.own).size(),
			idle, hot, st.hunts.size(), st.my_orgs().size(), st.my_staff().size(), cash_in, int(st.tale.get("$cover", 0)), int(st.tale.get("taken", 0)), int(st.tale.get("worked", 0)), ceili(st.pay_left)])


const ROW_HEAD := "秒,段,特工,待训,掩护费,现金,被追踪的现金,闲着,暴露,来人,组织,人手,累计进账,累计掩护费,累计拿下,累计干活,离清查"


func _book(books: Dictionary, key: int) -> Dictionary:
	if not books.has(key):
		books[key] = {"secs": 0.0, "agents": 0.0, "idle": 0.0, "hot": 0.0, "none_idle": 0.0, "hunted": 0.0, "in": 0}
	return books[key]


## 这名特工眼下在干什么
func what(p: int) -> String:
	var c: Dictionary = st.cards[p]
	if c.has("train"):
		return "受训" if st.training(c.stack) == p else "等着受训"
	if st.links.values().any(func(l): return l.a == p):
		return "查"
	var b: int = st.base(p)
	var s: Dictionary = st.stacks[c.stack]
	var on: Dictionary = st.cards[b]
	if b == p or (on.own and on.type != "place"):
		return "闲着" if st.can_go(p) else "占着"
	if on.has("buzz"):
		return "热点"
	if not on.own:
		if st.hunts.has(b):
			return "对付来人"
		if on.type == "job":
			return "交委托"
		if on.has("offer"):
			return "买货"
		return "拿" if s.progress > 0.0 else "叠着等"
	if Defs.TRAINS.has(on.does):
		if st.training(c.stack) != -1:
			return "带教"
		if s.has("lay") or c.has("hot"):
			return "蛰伏"
		if s.has("wash"):
			return "洗钱"
	if s.has("learn"):
		return "学方法"
	var does: String = st.job_at(c.stack)
	if does != "":
		return "干活:" + does
	return "在地点上没干活"


## 把另一局的账并进来
func merge(o) -> void:
	_add(acts, o.acts)
	_add(works, o.works)
	_add(have, o.have)
	_add(busy, o.busy)
	_add(games_with, o.games_with)
	_add(steps, o.steps)
	for pair in [[by_n, o.by_n], [by_stage, o.by_stage]]:
		for key in pair[1]:
			if not pair[0].has(key):
				pair[0][key] = {}
			_add(pair[0][key], pair[1][key])


func _add(a: Dictionary, b: Dictionary) -> void:
	for key in b:
		a[key] = a.get(key, 0) + b[key]


## 打印。games = 并了几局；tale = 这几局的计数加起来
func report(games: int, tale: Dictionary) -> String:
	var out: Array = []
	var total := 0.0
	var waiting := 0.0      # 待训的不算特工：单独说
	for w in acts:
		if ["受训", "等着受训"].has(w):
			waiting += acts[w]
		else:
			total += acts[w]
	var names: Array = acts.keys().filter(func(w): return not ["受训", "等着受训"].has(w))
	names.sort_custom(func(x, y): return acts[x] > acts[y])
	out.append("  特工的时间花在哪（每局 %.0f 个特工分钟）：" % [total / 60.0 / games])
	var work := 0.0
	for w in names:
		if str(w).begins_with("干活:"):
			work += acts[w]
	var line: Array = ["干活 %d%%" % roundi(100.0 * work / maxf(1.0, total))]
	for w in names:
		if not str(w).begins_with("干活:") and acts[w] / maxf(1.0, total) >= 0.005:
			line.append("%s %d%%" % [w, roundi(100.0 * acts[w] / total)])
	out.append("    " + "　".join(line))
	out.append("    另有待训的人每局 %.0f 个人分钟：在受训 %.0f，等着（没钱、没带教的、安全屋占着） %.0f" % [waiting / 60.0 / games, float(acts.get("受训", 0.0)) / 60.0 / games, float(acts.get("等着受训", 0.0)) / 60.0 / games])
	out.append("  有几名特工的时候（能干活的，不算待训）：")
	out.append("    特工  占全局  每局分钟  每分钟进  掩护费  净   每人每分钟进  拿下/分  查明/分  干活/分  闲着的人  没人闲着  暴露的人  有来人  暴露/10分  欠费/10分")
	out.append_array(_table(by_n, games, "%4d  "))
	out.append("  各段：")
	out.append("     段   占全局  每局分钟  每分钟进  掩护费  净   每人每分钟进  拿下/分  查明/分  干活/分  闲着的人  没人闲着  暴露的人  有来人  暴露/10分  欠费/10分　平均特工")
	out.append_array(_table(by_stage, games, "%5d  ", true))
	out.append("  设施（每局）：有过这种设施的局数、在手里几分钟、其中在干活的比例、做成几次")
	var ws: Array = have.keys()
	ws.sort_custom(func(x, y): return have[x] > have[y])
	for w in ws:
		var done := int(tale.get(w, 0))
		out.append("    %-10s %2d/%d 局有　在手里 %6.1f 分钟　在干活 %3d%%　做成 %5.1f 次　占 %5.1f 个特工分钟" % [w, int(games_with.get(w, 0)), games, have[w] / 60.0 / games,
			roundi(100.0 * float(busy.get(w, 0.0)) / maxf(1.0, have[w])), done / float(games), float(works.get(w, 0.0)) / 60.0 / games])
	for w in ["market", "order"]:      # 不是你的设施，不用人
		if int(tale.get(w, 0)) > 0:
			out.append("    %-10s 做成 %5.1f 次　不占人" % [w, int(tale.get(w, 0)) / float(games)])
	var st_: Array = steps.keys()
	st_.sort_custom(func(x, y): return steps[x] > steps[y])
	out.append("  每局动手（按一步算）：" + "　".join(st_.map(func(k_): return "%s %.0f" % [k_, steps[k_] / float(games)])))
	return "\n".join(out)


func _table(books: Dictionary, games: int, head: String, with_agents := false) -> Array:
	var out: Array = []
	var all := 0.0
	for key in books:
		all += books[key].secs
	var keys: Array = books.keys()
	keys.sort()
	for key in keys:
		var b: Dictionary = books[key]
		var m: float = maxf(0.01, b.secs / 60.0)
		if b.secs / all < 0.003:
			continue
		var per: float = float(b["in"]) / maxf(0.01, b.agents / 60.0)
		var row := (head % key) + "%4d%%  %7.1f  %7.2f  %6.2f  %5.2f  %10.2f  %7.2f  %7.2f  %7.2f  %8.2f  %7d%%  %8.2f  %5d%%  %8.2f  %8.2f" % [
			roundi(100.0 * b.secs / all), m / games, b["in"] / m, int(b.get("$cover", 0)) / m, (b["in"] - int(b.get("$cover", 0))) / m, per,
			int(b.get("taken", 0)) / m, int(b.get("dug", 0)) / m, int(b.get("worked", 0)) / m, b.idle / b.secs, roundi(100.0 * b.none_idle / b.secs), b.hot / b.secs, roundi(100.0 * b.hunted / b.secs),
			int(b.get("exposed", 0)) * 10.0 / m, int(b.get("unpaid", 0)) * 10.0 / m]
		if with_agents:
			row += "　%6.2f" % [b.agents / b.secs]
		out.append("    " + row)
	return out


func csv() -> String:
	return ROW_HEAD + "\n" + "\n".join(rows.map(func(r): return ",".join(r.map(func(x): return str(x)))))
