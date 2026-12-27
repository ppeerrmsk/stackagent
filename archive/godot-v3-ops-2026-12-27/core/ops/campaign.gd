extends "res://core/ops/module.gd"
## 战役：章节、目标、分阶段解锁、每样新机制的教学。
##
## 章节表在 chapters.json。每一章：解锁哪些功能、发哪些卡、要完成哪些目标、敌对势力是谁。
## 目标只认“计数”：别的系统发事件（case、build、contract、raid……），这里按名字记数；
## 一章的目标数的是进入这一章以后新增的次数。全部达成就进下一章。
##
## 功能（features.json）解锁以前，它的卡、区域、界面都不出现。每个功能带一段做法，
## 排队显示在左侧任务栏里：玩家自己做成一次（done 里写的那个计数涨了），这一段就撤掉，换下一段。
##
## 失败只有一种：一个自己人都不剩（付不出薪水走光了，或者被杀光了）。那时弹出结束的简报，点一下重开。
##
## 开场也是一章（START）：它发的卡、教的东西和别的章一样写在表里。调查本身是一个功能（"case"），
## 解锁以前桌上没有案子。一章还可以写 take（进章时从桌上收走哪几种卡）和 zone（发的卡落在哪块区）。

const START := "c0"

var chap := "c0"
var feats := {}          # 功能 -> true
var stats := {}          # 事件名 -> 次数
var base := {}           # 进入这一章时的 stats
var lessons: Array = []  # [[功能, 那时的计数]] 还没做过的新机制，排着队教
var brief := ""          # 还没看的章节简报
var ended := false
var over := false        # 人走光了：这一局结束
var pending := false     # 有计数变了，下一拍看看目标齐了没有


func reset() -> void:
	chap = START
	feats = {}
	stats = {}
	base = {}
	lessons = []
	brief = ""
	ended = false
	over = false
	pending = false


func dump() -> Dictionary:
	return {"chap": chap, "feats": feats, "stats": stats, "base": base, "lessons": lessons, "brief": brief, "ended": ended, "over": over}


func restore(d: Dictionary) -> void:
	for k in d:
		set(k, d[k])


## 开新的一局：进第一章（发开场的卡、弹简报）。
func begin() -> void:
	_enter(START)


func chapter() -> Dictionary:
	return Db.row("chapters", chap)


func rank() -> int:
	return int(chapter().get("ord", 0))


func count(stat: String) -> int:
	return int(stats.get(stat, 0))


func goals() -> Array:
	var out: Array = []
	for g in chapter().get("goals", []):
		out.append([g.stat, mini(int(g.n), count(g.stat) - int(base.get(g.stat, 0))), int(g.n)])
	return out


func on_event(ev: String, d: Dictionary) -> void:
	if ev == "seen" or ev == "feature" or ev == "chapter":
		return
	stats[ev] = count(ev) + (int(d.get("n", 1)) if ev.begins_with("made:") else 1)
	while not lessons.is_empty():
		var done: Dictionary = Db.row("features", lessons[0][0]).get("done", {})
		if not done.is_empty() and count(done.stat) - int(lessons[0][1]) < int(done.n):
			break
		lessons.pop_front()
		if not lessons.is_empty():
			lessons[0][1] = count(Db.row("features", lessons[0][0]).get("done", {}).get("stat", ""))
	pending = true
	if (ev == "left" or ev == "killed") and st.sys.agents.roster().is_empty() and int(st.cards[st.office].get("inside_n", 0)) <= 0:
		over = true          # 一个自己人都不剩
		brief = "over"
		st.say("@log.over")
	if ev == "job:lead":
		_hand_over(d)


## 接头：对方交出一个账户。它就是下一个案子要查的那一个，所以先把案子挑好，账户用它的名字。
func _hand_over(d: Dictionary) -> void:
	var made: Dictionary = st.plan_lead()
	var at: Vector2 = st.card_pos(d.host) + Vector2(Defs.CARD_W + 16.0, 0.0)
	for cid in give(str(Db.val("lead_card", "account")), 1, at, st.card_pos(d.host)):
		st.cards[cid].charges = int(d.n)
		if not made.is_empty():
			st.cards[cid].name = st.world.objs[made.starts[0]].name
		st.emit("seen", {"id": "card:" + st.cards[cid].type})


## 换章放到下一拍：事件是在别的动作半路上发的，那时候换世界、发卡都不安全。
func tick(_dt: float) -> void:
	if pending:
		pending = false
		_check()


func _check() -> void:
	var guard := 0
	while guard < 4 and not ended:
		guard += 1
		var gs := goals()
		if gs.is_empty() or not gs.all(func(g): return g[1] >= g[2]):
			return
		_enter(chapter().next)


func _enter(id: String) -> void:
	if not Db.has("chapters", id):
		return
	chap = id
	base = stats.duplicate()
	brief = id
	var ch := chapter()
	st.say(Loc.msg("log.chapter", ["@chapter.%s.title" % id]))
	if ch.get("end", false):
		ended = true
	if ch.get("theater", false):
		st._next_theater()
	for t in ch.get("take", []):
		for cid in cards_of(t):
			st._fx("hit", st.card_center(cid), st.card_center(cid), "")
			st._remove_card(cid)
	for f in ch.get("unlock", []):
		feats[f] = true
		if int(Db.row("features", f).get("lines", 0)) > 0:      # 没有做法可写的功能不占任务栏
			lessons.append([f, count(Db.row("features", f).get("done", {}).get("stat", ""))])
	st._fill_cases()
	for f in ch.get("unlock", []):
		st.emit("feature", {"id": f})
	var at := spot_in(zone(str(ch.zone))) if ch.has("zone") else home()
	for t in ch.get("grant", {}):
		give(t, int(ch.grant[t]), at, st.card_pos(st.office))
	for fid in ch.get("plans", []):
		st.sys.economy.spawn_plan(fid, home())
	for i in int(ch.get("candidates", 0)):
		st.sys.agents.spawn_talent(spot_in(zone("market")))
	st.emit("chapter", {"id": id, "reveal": ch.reveal} if ch.has("reveal") else {"id": id})
	st.emit("seen", {"id": "chapter:" + id})
	for l in ch.get("lore", []):
		st.emit("seen", {"id": "lore:" + l})
	if not ch.get("unlock", []).is_empty() and not ch.has("zone"):      # 新东西在事务所那边：镜头移过去
		st._fx("pan", at, at, "")


func intent(_peer: int, kind: String, _arg: Variant) -> bool:
	if kind == "brief_ok":
		if over:             # 结束了：点一下重新开一局
			st.reset()
			return true
		brief = ""
		return true
	return false


func debug(cmd: String, _arg: Variant) -> void:
	if cmd == "chapter" and not ended:
		_enter(chapter().next)


func snapshot(d: Dictionary) -> void:
	var gl: Array = []
	for g in goals():
		gl.append(["@goal." + g[0], g[1], g[2]])
	d["camp"] = {"chapter": chap, "ord": rank(), "title": "@chapter.%s.title" % chap, "goals": gl, "feats": feats.keys(),
		"brief": brief, "ended": ended, "over": over}
	if not lessons.is_empty():          # 刚解锁的机制先教；教完了，调查那边没上完的课接着上
		var f: String = lessons[0][0]
		var text: Array = []
		for i in int(Db.row("features", f).get("lines", 0)):
			text.append("@feat.%s.text.%d" % [f, i])
		d["guide"] = {"title": "@feat.%s.title" % f, "text": text}
	elif st.stage() >= Defs.STAGES.size():
		d["guide"] = {"title": "@chapter.%s.title" % chap, "text": ["@chapter.%s.hint" % chap]}
