extends "res://core/ops/module.gd"
## 特工：出身、属性、方法、特质、成长、负伤，以及装备、背包两种配置位。
##
## 一名特工的档案记在他那张卡上（cards[cid].agent）：
##   {code, bg, who, traits[], methods[], grow{属性: 长了多少}, focus, lvl, xp, hurt}
##   who = 护照上的 {name, from}；无名者没有，是空的
## 七项属性（ATTRS）是整数：出身给底数，学会的方法、成长、特质和身上配置的卡往上加。
##   属性够不够决定一件事能不能做（活上写的 min，不写 = 1），也决定做得快慢。
## 方法（methods.json）是学得会的动词：有的活要会某种方法才能做，有的装备要会某种方法才配得上。
## 消耗品（cards.json 里写着 use 的卡）叠到自己人身上就用掉：use.xp = 当场长多少经验；
##   use.time + use.mods = 这么多秒里给他这些修正（同一种再用一次只是重新计时）。
## 修正的写法（traits.json、cards.json 的 mods）：
##   {"stat": 名字, "add": 加多少, "mul": 乘多少, "if": {"kind"/"stake"/"skill": 条件}}
## 个人的数：七项属性，以及 probe_time heat work_time heal covers gear_slots pack_slots
## 全队的数（所有能干活的特工加起来）：bribe market dividend cool intel payout

const Names = preload("res://data/names.gd")

const SLOTS := ["gear", "pack"]
const ATTRS := ["probe", "ops", "force", "tech", "sci", "finance", "social"]

var used_codes := {}


func reset() -> void:
	used_codes = {}


func dump() -> Dictionary:
	return {"used_codes": used_codes}


func restore(d: Dictionary) -> void:
	used_codes = d.get("used_codes", {})


# ---------------------------------------------------------------- 生成

func roster() -> Array:
	return st.cards.keys().filter(func(cid): return st.cards[cid].type == "agent" and st.cards[cid].own and st.cards[cid].has("agent"))


## 摇一份档案。不指定出身时按权重挑；ord 是现在的章节序号，有的出身后期才出现。
func roll(bg_id: String = "", ord: int = 0) -> Dictionary:
	var rng: RandomNumberGenerator = st.rng
	if bg_id == "":
		var pool: Array = []
		for id in Db.ids("backgrounds"):
			var b: Dictionary = Db.row("backgrounds", id)
			if ord >= int(b.get("min", 0)):
				for k in int(b.get("w", 1)):
					pool.append(id)
		bg_id = pool[rng.randi_range(0, pool.size() - 1)]
	var bg: Dictionary = Db.row("backgrounds", bg_id)
	var traits: Array = bg.sig.duplicate()
	if bg_id != "ghost" and not bg.pool.is_empty():
		traits.append(bg.pool[rng.randi_range(0, bg.pool.size() - 1)])
	var n: int = 0
	while Loc.has("codename.%d" % n, "zh"):
		n += 1
	var code := rng.randi_range(0, maxi(0, n - 1))
	for k in n:
		if not used_codes.has(code):
			break
		code = (code + 1) % n
	used_codes[code] = true
	return {"code": code, "bg": bg_id, "who": {} if bg_id == "ghost" else _passport(), "traits": traits,
		"methods": bg.get("methods", []).duplicate(), "grow": {}, "focus": "", "lvl": 1, "xp": 0, "hurt": 0.0}


## 护照上的名字和来处：不和这个世界里的人、别的特工重名。
func _passport() -> Dictionary:
	var taken := {}
	for id in st.world.get("objs", {}):
		taken[st.world.objs[id].name] = true
	for cid in st.cards:
		taken[st.cards[cid].get("agent", {}).get("who", {}).get("name", "")] = true
	return Names.person(st.rng, taken)


## 事务所里出来的人成为正式特工。第一个人固定是“无官方记录”的那一位。
func enlist(cid: int, bg_id: String = "") -> void:
	if bg_id == "" and roster().is_empty():
		bg_id = "ghost"
	var p := roll(bg_id, st.sys.campaign.rank())
	st.cards[cid].agent = p
	st.cards[cid].name = "@codename.%d" % p.code
	st.emit("seen", {"id": "bg:" + p.bg})


## 一个中立的人才出现在桌上（限时）。direct = 不用接触，付钱就来（没有官方记录、被人引见的那种）。
## 普通的人才：派会接触的人去谈（本事大的要两个人），谈成以后摆出三种入会考核，选一种；过不了，这张卡就没了。
func spawn_talent(at: Vector2, bg_id: String = "", direct := false) -> int:
	var cid: int = give("talent", 1, at)[0]
	var p := roll(bg_id, st.sys.campaign.rank())
	var c: Dictionary = st.cards[cid]
	c.agent = p
	c.name = "@codename.%d" % p.code
	c.until = st.elapsed + Db.num("candidate_life")
	if direct:
		p.who = {}
		var cost: int = maxi(1, int(Db.num("candidate_price")) + int(Db.row("backgrounds", p.bg).salary) - 1)
		c.jobs = [{"id": "hire", "in": {"cash": cost}, "time": 0.0, "out": {}, "special": {"hire": 1}, "keep": true}]
	else:
		if st.rng.randf() < 0.5:
			p.tie = str(Db.val("bg_tie", {}).get(p.bg, ""))
		c.jobs = [{"id": "approach", "in": {}, "worker": "social", "time": Db.num("approach_time"), "out": {},
			"crew": 2 if feat("vetting") and _top(cid)[1] >= int(Db.num("talent_crew_at")) and roster().size() >= 3 else 1,
			"special": {"approach": 1}, "keep": true}]
	st.emit("talent", {})
	return cid


## 他最强的一项：[属性, 多少]
func _top(cid: int) -> Array:
	var best := "probe"
	for a in ATTRS:
		if attr(cid, a) > attr(cid, best):
			best = a
	return [best, attr(cid, best)]


## 三种考核他各自过不过得了
func tests(cid: int) -> Array:
	var p := profile(cid)
	return [{"id": "oath", "ok": attr(cid, "ops") >= 2 or attr(cid, "force") >= 2},
		{"id": "task", "ok": _top(cid)[1] >= 3},
		{"id": "pledge", "ok": str(p.get("tie", "")) != "" and feat("ties")}]


## 成为自己人
func _join(cid: int) -> void:
	var c: Dictionary = st.cards[cid]
	c.type = "agent"
	c.own = true
	c.erase("jobs")
	c.erase("until")
	st.say(Loc.msg("log.hired", [c.name, "@bg.%s.name" % c.agent.bg]))
	for m in c.agent.get("methods", []).slice(0, 1):      # 他带来的本事：一份别人也学得会的教材
		if cards_of(Catalog.LESSON + str(m)).is_empty() and feat("drill"):
			give(Catalog.LESSON + str(m), 1, st.card_pos(cid) + Vector2(Defs.CARD_W + 16.0, 0.0), st.card_pos(cid))
			st.say(Loc.msg("log.brought", [c.name, "@method.%s.name" % m]))
	st.emit("recruit", {"agent": cid})
	st.emit("seen", {"id": "bg:" + c.agent.bg})


func _tested(cid: int, opt: String, ok: bool) -> void:
	var c: Dictionary = st.cards[cid]
	if not ok:
		st.say(Loc.msg("log.test_failed", [c.name]))
		st._fx("hit", st.card_center(cid), st.card_center(cid), "")
		st._remove_card(cid)
		st.emit("test_failed", {})
		return
	var p: Dictionary = c.agent
	match opt:
		"oath":          # 投名状：他手上从此不干净，人也更敢动手
			p.grow["force"] = int(p.grow.get("force", 0)) + 1
			st.sys.threat.leave_crime(st.card_pos(cid), 1)
		"task":          # 办事：最擅长的那一项再长一点
			var up: String = _top(cid)[0]
			p.grow[up] = int(p.grow.get(up, 0)) + 1
			p.focus = up
		"pledge":        # 交底：他那个圈子的门路归你
			st.sys.growth.give_tie(str(p.tie), st.card_pos(cid) + Vector2(Defs.CARD_W + 16.0, 0.0), st.card_pos(cid))
			p.tie = ""
	p.test = opt
	_join(cid)
	st.emit("test:" + opt, {})


# ---------------------------------------------------------------- 现算的数

func profile(cid: int) -> Dictionary:
	return st.cards[cid].get("agent", {}) if st.cards.has(cid) else {}


func _mods(cid: int) -> Array:
	var out: Array = []
	var p := profile(cid)
	for tid in p.get("traits", []):
		out.append_array(Db.row("traits", tid).get("mods", []))
	for t in st.cards[cid].inside:
		out.append_array(Catalog.card(t).get("mods", []))
	for b in p.get("buffs", []):          # 刚用过的消耗品，还在起作用
		if float(b[1]) > st.elapsed:
			out.append_array(Catalog.card(str(b[0])).get("use", {}).get("mods", []))
	return out


func flags(cid: int) -> Array:
	var out: Array = []
	for tid in profile(cid).get("traits", []):
		out.append_array(Db.row("traits", tid).get("flags", []))
	for t in st.cards[cid].inside:
		out.append_array(Catalog.card(t).get("flags", []))
	return out


static func _fits(m: Dictionary, ctx: Dictionary) -> bool:
	for k in m.get("if", {}):
		if ctx.get(k) != m["if"][k]:
			return false
	return true


func stat(cid: int, name: String, base: float, ctx: Dictionary = {}) -> float:
	if not st.cards.has(cid) or not st.cards[cid].has("agent"):
		return base
	var add := 0.0
	var mul := 1.0
	for m in _mods(cid):
		if m.stat == name and _fits(m, ctx):
			add += float(m.get("add", 0.0))
			mul *= float(m.get("mul", 1.0))
	return (base + add) * mul


func bg(cid: int) -> Dictionary:
	return Db.row("backgrounds", profile(cid).get("bg", "ghost"))


## 一项属性现在是多少
func attr(cid: int, name: String, ctx: Dictionary = {}) -> int:
	var p := profile(cid)
	if p.is_empty():
		return 0
	var n: float = float(bg(cid).attrs.get(name, 0)) + float(p.get("grow", {}).get(name, 0))
	for mid in p.get("methods", []):
		var m: Dictionary = Db.row("methods", mid)
		if m.get("attr", "") == name:
			n += float(m.get("gain", 0))
	# 武力的顶比别的高：重装备把人推到常人到不了的地方
	return clampi(int(stat(cid, name, n, ctx)), 0, int(Db.num("force_cap")) if name == "force" else int(Db.num("attr_cap")) + 4)


func knows(cid: int, method: String) -> bool:
	return profile(cid).get("methods", []).has(method)


## 学会一种方法。已经会了返回 false。
func learn(cid: int, method: String) -> bool:
	var p := profile(cid)
	if p.is_empty() or p.methods.has(method) or not Db.has("methods", method):
		return false
	p.methods.append(method)
	st.say(Loc.msg("log.learned", [st.cards[cid].name, "@method.%s.name" % method]))
	st._fx("link", st.card_center(cid), st.card_center(cid), "")
	st.emit("learn", {"agent": cid, "method": method})
	st.emit("seen", {"id": "method:" + method})
	return true


## 这个活他做不做得了：属性够，要的方法会。
func can_do(cid: int, job: Dictionary) -> bool:
	if job.has("method") and not knows(cid, job.method):
		return false
	var w: String = job.get("worker", "*")
	return w == "*" or attr(cid, w) >= int(job.get("min", 1))


## 动手时算数的武力。ctx.kind = defend / raid / final。
func force(cid: int, ctx: Dictionary = {}) -> int:
	return attr(cid, "force", ctx)


func slots(cid: int, slot: String) -> int:
	return int(stat(cid, slot + "_slots", float(bg(cid).slots.get(slot, 0))))


func slots_used(cid: int, slot: String) -> int:
	var n := 0
	for t in st.cards[cid].inside:
		if Catalog.card(t).get("slot", "") == slot:
			n += 1
	return n


## 干某一类活的快慢（1 = 普通，越大越快）。"*" = 谁都能干的活。
func skill(cid: int, name: String) -> float:
	if not st.cards.has(cid) or not st.cards[cid].has("agent"):
		return 1.0
	var base := 1.0 if name == "*" else Db.num("skill_base") + Db.num("skill_step") * float(attr(cid, name))
	return base / stat(cid, "work_time", 1.0, {"skill": name})


## 干不了活：负伤，或者被对方扣着
func blocked(cid: int) -> bool:
	var p: Dictionary = st.cards[cid].get("agent", {}) if st.cards.has(cid) else {}
	return p.get("hurt", 0.0) > 0.0 or p.get("held", false) or float(p.get("strike", 0.0)) > 0.0


## 能干活的自己人
func able() -> Array:
	return roster().filter(func(cid): return not blocked(cid))


## 全队加起来的修正（只算加法）
func team(name: String) -> float:
	var n := float(st.sys.growth.perks.get(name, 0.0))
	for cid in able():
		n += stat(cid, name, 0.0)
	return n


## 全队一共能替多少家外面的组织挂名
func covers() -> int:
	var n := 0
	for cid in roster():
		n += int(stat(cid, "covers", float(bg(cid).covers)))
	return n


func payroll() -> int:
	var n := 0
	for cid in roster():
		n += wage(cid)
	return n


## 一个人每次发薪要多少：出身的底薪，每升一级多一截。越能干越贵。
func wage(cid: int) -> int:
	return int(bg(cid).salary) + int((int(profile(cid).get("lvl", 1)) - 1) * Db.num("wage_per_level"))


# ---------------------------------------------------------------- 成长、负伤

## 长经验。focus = 这次练的是哪项属性；升级时长在最近练的那一项上。
func add_xp(cid: int, n: int, focus: String = "") -> void:
	var p := profile(cid)
	if p.is_empty():
		return
	if focus != "" and focus != "*":
		p.focus = focus
	p.xp += n
	var levels: Array = Db.val("xp_levels", [3, 7, 12])
	while p.lvl - 1 < levels.size() and p.xp >= int(levels[p.lvl - 1]):
		p.lvl += 1
		var up: String = p.get("focus", "")
		if up == "":
			for a in ATTRS:
				if up == "" or int(bg(cid).attrs.get(a, 0)) > int(bg(cid).attrs.get(up, 0)):
					up = a
		if attr(cid, up) < int(Db.num("attr_cap")):
			p.grow[up] = int(p.grow.get(up, 0)) + 1
		var got := ""
		if p.lvl % 2 == 0:        # 双数级多一个特质：先从出身的备选里拿，拿完了给通用的
			var left: Array = bg(cid).pool.filter(func(t): return not p.traits.has(t))
			for t in ["veteran", "drilled"]:
				if left.is_empty() and not p.traits.has(t):
					left.append(t)
			if not left.is_empty():
				got = left[st.rng.randi_range(0, left.size() - 1)]
				p.traits.append(got)
		st.say(Loc.msg("log.level", [st.cards[cid].name, p.lvl, "@skill." + up]) if got == "" else
			Loc.msg("log.level_trait", [st.cards[cid].name, p.lvl, "@skill." + up, "@trait.%s.name" % got]))
		st._fx("link", st.card_center(cid), st.card_center(cid), "")
		st.emit("level", {"agent": cid, "lvl": p.lvl})
		if p.lvl >= 3:
			st.emit("lvl3", {})


## 这个人走了：身上的东西留在桌上，人不再回来。
func leave(cid: int) -> void:
	if not st.cards.has(cid):
		return
	var at: Vector2 = st.card_pos(cid)
	for lid in st.links.keys():
		if st.links[lid].a == cid:
			st.links.erase(lid)
	for t in st.cards[cid].inside:
		give(t, 1, at + Vector2(Defs.CARD_W + 16.0, 0.0))
	st.say(Loc.msg("log.walked", [st.cards[cid].name]))
	st._fx("hit", st.card_center(cid), st.card_center(cid), "")
	st._remove_card(cid)
	st.emit("left", {})


## 没领到钱：这阵子不干活（手上的调查停掉；已经开工的活做完）。
func strike(cid: int, secs: float) -> void:
	var p := profile(cid)
	if p.is_empty():
		return
	p["strike"] = maxf(float(p.get("strike", 0.0)), secs)
	for lid in st.links.keys():
		if st.links[lid].state == "run" and st.links[lid].a == cid:
			st.links.erase(lid)
	st.say(Loc.msg("log.strike", [st.cards[cid].name]))


func hurt(cid: int, secs: float, detain := false) -> bool:
	var p := profile(cid)
	if p.is_empty() or (detain and flags(cid).has("no_detain")):
		return false
	p.hurt = maxf(p.hurt, secs)
	for lid in st.links.keys():       # 手上的调查停掉
		if st.links[lid].state == "run" and st.links[lid].a == cid:
			st.links.erase(lid)
	return true


func tick(dt: float) -> void:
	for cid in roster():
		var p: Dictionary = st.cards[cid].agent
		if p.has("buffs"):
			p.buffs = p.buffs.filter(func(b): return float(b[1]) > st.elapsed)
			if p.buffs.is_empty():
				p.erase("buffs")
		if float(p.get("strike", 0.0)) > 0.0:
			p["strike"] = maxf(0.0, float(p.strike) - dt)
		if p.hurt <= 0.0 or p.get("held", false):
			continue
		var rate := 1.0
		for other in st.stacks[st.cards[cid].stack].cards:       # 躺在能养伤的设施里好得快
			rate = maxf(rate, float(Catalog.card(st.cards[other].type).get("heal", 1.0)))
		p.hurt = maxf(0.0, p.hurt - dt * rate * stat(cid, "heal", 1.0))
		if p.hurt == 0.0:
			st.say(Loc.msg("log.recovered", [st.cards[cid].name]))
	for cid in cards_of("talent"):
		var s: Dictionary = st.stacks[st.cards[cid].stack]
		if st.cards[cid].get("until", INF) < st.elapsed and s.holder == 0 and not st.sys.economy.work.has(st.cards[cid].stack):
			st.sys.growth.withdraw("test", cid)
			st._remove_card(cid)


# ---------------------------------------------------------------- 配置：装备、背包

## 一摞里如果正好是一名自己的特工加若干能配置的卡，返回 [特工, [那些卡]]；否则 []。
func _loadout(card_ids: Array) -> Array:
	var agent := -1
	var items: Array = []
	for cid in card_ids:
		var c: Dictionary = st.cards[cid]
		if c.type == "agent" and c.own and c.has("agent"):
			if agent != -1:
				return []
			agent = cid
		elif Catalog.card(c.type).has("slot") or Catalog.tagged(c.type, "heal") or Catalog.card(c.type).has("intro") or Catalog.card(c.type).has("use"):
			items.append(cid)
		else:
			return []
	return [] if agent == -1 or items.is_empty() else [agent, items]


func _room(agent: int, items: Array) -> bool:
	return _swap(agent, items) != null


## 这些卡配到他身上要换下哪几样（种类）。配不上返回 null。
## 栏位满了：换下这个栏位里最早配上、而且和新来的不是同一种的那件；没有这样的就配不上。
func _swap(agent: int, items: Array) -> Variant:
	var want := {}
	var coming: Array = []
	for cid in items:
		var d: Dictionary = Catalog.card(st.cards[cid].type)
		if d.has("slot"):
			if d.has("req") and not knows(agent, d.req):
				return null          # 没学过对应的方法，配不上
			want[d.slot] = want.get(d.slot, 0) + 1
			coming.append(st.cards[cid].type)
		elif d.has("intro"):         # 人脉：让他去引见一个人，这份人情就用掉了
			pass
		elif d.has("use"):           # 消耗品：谁都能用
			pass
		elif not blocked(agent):
			return null          # 没受伤的人用不上药
	var out: Array = []
	for slot in want:
		var over: int = slots_used(agent, slot) + want[slot] - slots(agent, slot)
		if over <= 0:
			continue
		if want[slot] > slots(agent, slot):
			return null
		for t in st.cards[agent].inside:
			if over > 0 and Catalog.card(t).get("slot", "") == slot and not coming.has(t):
				out.append(t)
				over -= 1
		if over > 0:
			return null
	return out


func accepts(cids: Array, target: int) -> int:
	var all: Array = st.stacks[target].cards + cids
	var touches := false
	for cid in all:
		var c: Dictionary = st.cards[cid]
		touches = touches or Catalog.card(c.type).has("slot") or Catalog.tagged(c.type, "heal") or Catalog.card(c.type).has("intro") or Catalog.card(c.type).has("use")
	if not touches or not all.any(func(cid): return st.cards[cid].type == "agent"):
		return 0
	if st.stacks[target].cards.any(func(cid): return Catalog.tagged(st.cards[cid].type, "host")):
		return 0          # 这一摞是设施或出击：归别的系统管
	var lo := _loadout(all)
	return 1 if not lo.is_empty() and _room(lo[0], lo[1]) else -1


func on_stack(sid: int, _cids: Array) -> void:
	var lo := _loadout(st.stacks[sid].cards)
	if lo.is_empty() or not _room(lo[0], lo[1]):
		return
	var agent: int = lo[0]
	var at: Vector2 = st.card_pos(agent)
	for t in _swap(agent, lo[1]):          # 换下来的放回桌上，就在他旁边
		st.cards[agent].inside.erase(t)
		give(t, 1, at + Vector2(Defs.CARD_W + 16.0, 0.0))
	st._fx_cards("in", lo[1], at)
	for cid in lo[1]:
		var type: String = st.cards[cid].type
		st._remove_card(cid)
		if Catalog.card(type).has("slot"):
			st.cards[agent].inside.append(type)
			st.emit("equip", {"agent": agent, "type": type})
			st.emit("seen", {"id": "card:" + type})
		elif Catalog.card(type).has("intro"):          # 人脉 + 自己人：引见那个圈子里的一个人
			var bgs: Array = Catalog.card(type).intro
			spawn_talent(at + Vector2(Defs.CARD_W + 16.0, 0.0), bgs[st.rng.randi_range(0, bgs.size() - 1)], Catalog.card(type).get("direct", false))
			st.say("@log.introduced")
			st.emit("intro", {})
		elif Catalog.card(type).has("use"):            # 消耗品：当场见效（长经验），或者管一阵子（加成）
			var u: Dictionary = Catalog.card(type).use
			var p: Dictionary = st.cards[agent].agent
			if u.has("xp"):
				add_xp(agent, int(u.xp))
			if u.has("time"):
				p.buffs = p.get("buffs", []).filter(func(b): return str(b[0]) != type) + [[type, st.elapsed + float(u.time)]]
			st._fx("link", st.card_center(agent), st.card_center(agent), "")
			st.emit("used", {"type": type})
			st.emit("seen", {"id": "card:" + type})
		else:
			st.cards[agent].agent.hurt = 0.0
			st._fx("link", st.card_center(agent), st.card_center(agent), "")
			st.say(Loc.msg("log.recovered", [st.cards[agent].name]))


func on_event(ev: String, d: Dictionary) -> void:
	match ev:
		"case":
			for cid in able():
				add_xp(cid, int(Db.num("xp_case")))
		"produce":
			if d.get("worker", -1) != -1 and st.cards.has(d.worker):
				add_xp(d.worker, 0, str(d.get("attr", "")))
		"job:xp":
			if d.worker != -1:
				add_xp(d.worker, int(d.n), str(d.job.get("worker", "")))
		"job:hire":
			_join(d.host)
		"job:talent":            # 放出风声：联络人那里来一个人
			spawn_talent(spot_in(zone("market")))
		"job:approach":          # 谈成了。早期直接入伙；有了考核以后，摆出三种考核
			if roster().size() >= crew_cap():      # 谈的时候还有位子，谈完没了：人留在桌上，等你腾出地方
				st.sys.threat._eject_agents(d.host)
				st.say("@log.crew_full")
				return
			if not feat("vetting"):
				st.sys.threat._eject_agents(d.host)
				_join(d.host)
				return
			var c: Dictionary = st.cards[d.host]
			c.erase("jobs")
			c.until = st.elapsed + Db.num("candidate_life")
			st.sys.threat._eject_agents(d.host)
			st.sys.growth.offer("test", d.host, tests(d.host), st.card_pos(d.host) + Vector2(0.0, Defs.CARD_H + 36.0))
			st.say(Loc.msg("log.approached", [c.name]))
		"pick":
			if d.group == "test" and st.cards.has(d.owner):
				_tested(d.owner, d.opt, d.ok)
		"job:lesson":       # 把自己会的一种方法写成别人学得会的东西
			if d.worker != -1:
				var own: Array = profile(d.worker).methods
				if not own.is_empty():
					give(Catalog.LESSON + own[st.rng.randi_range(0, own.size() - 1)], 1, st.card_pos(d.host))
					st.emit("made:lesson", {})
		"job:learn":        # 这一摞里的自己人都学会这一摞里的教材
			var s: Dictionary = st.stacks[st.cards[d.host].stack]
			for lid in s.cards:
				var m: String = Catalog.card(st.cards[lid].type).get("method", "")
				if m == "":
					continue
				for cid in s.cards:
					if st.cards[cid].type == "agent" and st.cards[cid].own and st.cards[cid].has("agent"):
						learn(cid, m)


## 这一摞现在做这个活有没有意义。学习：得有人还不会。
## 养得起几个人：底数，加上你名下每处设施（自己的和借来的）写明的 crew。
func crew_cap() -> int:
	var n: int = int(Db.num("crew_base")) + int(st.sys.growth.perks.get("crew", 0))
	for cid in cards_of("base") + cards_of("lent"):
		n += int(Catalog.card(st.cards[cid].type).get("crew", 0))
	return n


func job_ok(job: Dictionary, sid: int) -> bool:
	if (job.get("special", {}).has("hire") or job.get("special", {}).has("approach")) and roster().size() >= crew_cap():
		return false          # 住不下了：先扩设施
	for t in job.get("out", {}):          # 教材用不完：桌上已经有这一份，不再印第二份
		if str(t).begins_with(Catalog.LESSON) and not cards_of(str(t)).is_empty():
			return false
	if not job.get("special", {}).has("learn"):
		return true
	var s: Dictionary = st.stacks[sid]
	for lid in s.cards:
		var m: String = Catalog.card(st.cards[lid].type).get("method", "")
		if m == "":
			continue
		for cid in s.cards:
			if st.cards[cid].type == "agent" and st.cards[cid].own and st.cards[cid].has("agent") and not knows(cid, m):
				return true
	return false


func debug(cmd: String, arg: Variant) -> void:
	if cmd == "recruit":          # 测试用：凭空多几个自己人
		for i in int(arg):
			_join(spawn_talent(home()))
	elif cmd == "heal":
		for cid in roster():
			st.cards[cid].agent.hurt = 0.0
	elif cmd == "xp":
		for cid in roster():
			add_xp(cid, int(arg))


# ---------------------------------------------------------------- 同步

func note(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if not c.has("agent"):
		return null
	var p: Dictionary = c.agent
	var line2 := Loc.msg("note.stats", [force(cid)])
	if c.type == "talent":
		var top := _top(cid)
		return "%s\n%s\n%s" % ["@bg.%s.name" % p.bg, Loc.msg("+", ["@skill." + top[0], " %d" % top[1]]),
			Loc.msg("note.left", [int(maxf(0.0, c.until - st.elapsed))])]
	var state := "@note.idle"
	if p.get("held", false):
		state = "@note.held"
	elif p.hurt > 0.0:
		state = Loc.msg("note.hurt", [int(ceil(p.hurt))])
	elif float(p.get("strike", 0.0)) > 0.0:
		state = Loc.msg("note.strike", [int(ceil(float(p.strike)))])
	elif st.sys.economy.working(cid):
		state = "@note.working"
	elif st.agent_busy(cid):
		state = "@note.probing"
	return "%s\n%s\n%s" % ["@bg.%s.name" % p.bg, line2, state]


func face(cid: int) -> Variant:
	var c: Dictionary = st.cards[cid]
	if not c.has("agent"):
		var rows := Catalog.effect_rows(c.type)      # 装备、消耗品：加什么直接画在卡上
		return [c.type, "", rows] if not rows.is_empty() else null
	var p: Dictionary = c.agent
	var rows: Array = [[["blade", force(cid)]]]
	if c.type == "talent":
		var top := _top(cid)
		rows = [[["skill." + top[0], top[1]]], [["time", int(maxf(0.0, c.until - st.elapsed))]]]
		if c.has("jobs") and c.jobs[0].id == "hire":
			rows.append([["cash", c.jobs[0]["in"].cash]])
	elif p.get("held", false):
		rows.append([["lock", ""]])
	elif p.hurt > 0.0:
		rows.append([["hurt", int(ceil(p.hurt))]])
	elif float(p.get("strike", 0.0)) > 0.0:
		rows.append([["off", int(ceil(float(p.strike)))]])
	elif st.sys.economy.working(cid):
		rows.append([["work", ""]])
	elif st.agent_busy(cid):
		rows.append([["probe", ""]])
	if c.type == "agent" and not p.get("buffs", []).is_empty():
		rows.append([[str(p.buffs[0][0]), int(ceil(float(p.buffs[0][1]) - st.elapsed))]])
	return [c.type, "@bg.%s.name" % p.bg, rows]


func card_extra(cid: int, ex: Dictionary) -> void:
	var c: Dictionary = st.cards[cid]
	if not c.has("agent"):
		return
	var p: Dictionary = c.agent
	var sl := {}
	for s in SLOTS:
		sl[s] = [slots_used(cid, s), slots(cid, s)]
	var levels: Array = Db.val("xp_levels", [])
	var at := {}
	for a in ATTRS:
		at[a] = attr(cid, a)
	ex["agent"] = {"bg": p.bg, "who": p.get("who", {}), "traits": p.traits, "lvl": p.lvl, "xp": p.xp,
		"next": int(levels[p.lvl - 1]) if p.lvl - 1 < levels.size() else -1,
		"attrs": at, "methods": p.get("methods", []), "slots": sl,
		"covers": int(stat(cid, "covers", float(bg(cid).covers))), "salary": wage(cid), "hurt": p.hurt,
		"tie": str(p.get("tie", ""))}
	ex["busy"] = c.type != "agent" or st.agent_busy(cid)
	ex["fl"] = "@bg.%s.flavor" % p.bg
