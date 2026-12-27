extends RefCounted
## 内容数据库。经营、特工、战斗、战役的内容全在 data/content/*.json 里，一张表一个文件；
## 代码只认字段，不认某一行。加内容 = 往表里加一行，再到 data/loc/ 里补上文字。
##
## 每张表是 {id: 行}。文字不写在表里：名字、说明、风味文本都按约定的键去 core/loc.gd 里找，
## 例如卡 "workshop" 的名字是 card.workshop.name，风味文本是 card.workshop.flavor。
## 例外是专名（cities、people、orgs），三种语言写在同一行，见 data/names.gd。

const Defs = preload("res://data/defs.gd")
const DIR := "res://data/content/"
const TABLES := ["kinds", "cards", "recipes", "problems", "deeds", "missions", "backgrounds", "traits", "methods", "hypos", "stimuli", "boons", "events", "combos", "enemies",
	"factions", "threats", "chapters", "features", "offers", "lore", "tuning",
	"cities", "people", "orgs"]

static var _t := {}


static func _ensure() -> void:
	if not _t.is_empty():
		return
	for name in TABLES:
		var f := FileAccess.open(DIR + name + ".json", FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text()) if f != null else null
		if not (parsed is Dictionary):
			push_error("内容表读不出来：" + name)
			parsed = {}
		for id in parsed:
			if parsed[id] is Dictionary:
				parsed[id]["id"] = id
		_t[name] = parsed


static func table(name: String) -> Dictionary:
	_ensure()
	return _t[name]


static func has(name: String, id: String) -> bool:
	_ensure()
	return _t[name].has(id)


static func row(name: String, id: String) -> Dictionary:
	_ensure()
	return _t[name].get(id, {})


static func ids(name: String) -> Array:
	_ensure()
	return _t[name].keys()


## 调好的数：tuning.json 里的一个值。
static func num(id: String, fallback: float = 0.0) -> float:
	_ensure()
	return float(_t.tuning.get(id, fallback))


static func val(id: String, fallback: Variant = null) -> Variant:
	_ensure()
	return _t.tuning.get(id, fallback)


## 带某个标签的卡的种类
static func cards_tagged(tag: String) -> Array:
	_ensure()
	var out: Array = []
	for id in _t.cards:
		if _t.cards[id].get("tags", []).has(tag):
			out.append(id)
	return out


## 一个 JSON 数（总是 float）当下标用
static func i(v: Variant) -> int:
	return int(v)


# ---------------------------------------------------------------- 体检

## 表与表之间的引用是不是都对得上，该有的文字键是不是都有。返回问题列表，空 = 没问题。
static func check(loc) -> Array:
	_ensure()
	var bad: Array = []
	var need_key := func(key: String) -> void:
		if not loc.has(key, "zh"):
			bad.append("缺文字：" + key)
	var is_card := func(id: String) -> bool:
		return _t.cards.has(id) or id == "cash" or id == "agent" or (id.begins_with("m:") and _t.methods.has(id.substr(2))) or id.begins_with("#")
	var _room := func(needs: Dictionary, worker: bool) -> int:      # 场所 + 投入 + 干活的人，一共几张
		var n := 2 if worker else 1
		for t in needs:
			n += int(needs[t])
		return n
	for fid in _t.tuning.get("plan_cost", {}):
		if _t.tuning.plan_cost[fid] is Dictionary and _room.call(_t.tuning.plan_cost[fid], true) > Defs.STACK_MAX:
			bad.append("筹建 %s 的投入叠不下（一摞最多 %d 张）" % [fid, Defs.STACK_MAX])
	for id in _t.offers:
		if _room.call(_t.offers[id].get("wants", {}), false) > Defs.STACK_MAX:
			bad.append("订单 %s 要的东西叠不下" % id)
	for k in _t.kinds:
		need_key.call("kind.%s.name" % k)
		need_key.call("kind.%s.help" % k)
	for id in _t.cards:
		var c: Dictionary = _t.cards[id]
		if not _t.kinds.has(c.get("kind", "")):
			bad.append("卡 %s 的种类不存在：%s" % [id, c.get("kind", "")])
		need_key.call("card.%s.name" % id)
		need_key.call("card.%s.flavor" % id)
		for m in c.get("mods", []) + c.get("use", {}).get("mods", []):
			if not m.has("stat"):
				bad.append("卡 %s 的修正没有 stat" % id)
			elif not loc.has("skill." + m.stat, "zh"):      # 每一条修正都要能写成玩家看得懂的话
				need_key.call("fx.%s.name" % m.stat)
		for f in c.get("flags", []):
			need_key.call("fx.%s.name" % f)
		if c.has("req") and not _t.methods.has(c.req):
			bad.append("卡 %s 要的方法不存在：%s" % [id, c.req])
	for id in _t.recipes:
		var r: Dictionary = _t.recipes[id]
		if not r.has("tag") and not is_card.call(r.get("at", "")):
			bad.append("配方 %s 的场所不存在：%s" % [id, r.get("at", "")])
		if r.has("method") and not _t.methods.has(r.method):
			bad.append("配方 %s 要的方法不存在：%s" % [id, r.method])
		for src in r.get("in", {}):
			if not is_card.call(src):
				bad.append("配方 %s 的投入不存在：%s" % [id, src])
		for dst in r.get("out", {}):
			if not is_card.call(dst):
				bad.append("配方 %s 的产出不存在：%s" % [id, dst])
		if r.has("feat") and not _t.features.has(r.feat):
			bad.append("配方 %s 的功能不存在：%s" % [id, r.feat])
		need_key.call("recipe.%s.name" % id)
		if _room.call(r.get("in", {}), r.has("worker")) > Defs.STACK_MAX:
			bad.append("配方 %s 的投入叠不下（一摞最多 %d 张）" % [id, Defs.STACK_MAX])
	for id in _t.deeds:
		var dd: Dictionary = _t.deeds[id]
		if not Defs.SLOTS.has(dd.get("on", "")):
			bad.append("动手的办法 %s 冲着的种类不存在：%s" % [id, dd.get("on", "")])
		if dd.get("ways", []).is_empty() or not dd.ways.any(func(w): return w.get("in", {}).is_empty() and w.get("need", {}).is_empty() and int(w.get("from", 0)) == 0):
			bad.append("动手的办法 %s 没有一种只靠人就能办的做法" % id)      # 接下的任务不能因为缺一样东西而办不了
		for w in dd.get("ways", []):
			for t in w.get("in", {}).keys() + w.get("need", {}).keys() + w.get("out", {}).keys():
				if not is_card.call(t):
					bad.append("做法 %s 里的卡不存在：%s" % [w.id, t])
			if w.get("out", {}).has("cash"):
				bad.append("做法 %s 直接给现金" % w.id)
			if not w.has("worker"):
				bad.append("做法 %s 没写要哪类本事的人" % w.id)
			need_key.call("recipe.%s.name" % w.id)
			if _room.call(w.get("in", {}), true) + w.get("need", {}).size() > Defs.STACK_MAX:
				bad.append("做法 %s 的投入叠不下" % w.id)
	for id in _t.missions:
		var mi: Dictionary = _t.missions[id]
		if not _t.deeds.has(mi.get("do", "")):
			bad.append("任务 %s 的办法不存在：%s" % [id, mi.get("do", "")])
			continue
		if int(mi.get("n", 1)) < 1 or int(mi.get("n", 1)) > 3:
			bad.append("任务 %s 的目标数不在 1–3 之间" % id)
		for tpl in mi.get("tpl", []):
			if not Defs.TEMPLATES.has(tpl) or Defs.answer_kind(tpl) != _t.deeds[mi.do].on:
				bad.append("任务 %s 的问法 %s 问不出它要的那一类目标" % [id, tpl])
		need_key.call("mission.%s.name" % id)
		need_key.call("mission.%s.flavor" % id)
	for id in _t.backgrounds:
		var b: Dictionary = _t.backgrounds[id]
		for tid in b.get("sig", []) + b.get("pool", []):
			if not _t.traits.has(tid):
				bad.append("出身 %s 的特质不存在：%s" % [id, tid])
		for mid in b.get("methods", []):
			if not _t.methods.has(mid):
				bad.append("出身 %s 的方法不存在：%s" % [id, mid])
		need_key.call("bg.%s.name" % id)
		need_key.call("bg.%s.flavor" % id)
	for id in _t.traits:
		need_key.call("trait.%s.name" % id)
		need_key.call("trait.%s.desc" % id)
	for id in _t.hypos:
		need_key.call("hypo.%s.name" % id)
		need_key.call("hypo.%s.desc" % id)
		for gid in _t.hypos[id].get("gives", {}):
			if not is_card.call(gid):
				bad.append("假说 %s 给的卡不存在：%s" % [id, gid])
	for id in _t.combos:
		need_key.call("combo.%s.name" % id)
		need_key.call("combo.%s.desc" % id)
	for id in ["oath", "task", "pledge"]:
		need_key.call("test.%s.name" % id)
		need_key.call("test.%s.desc" % id)
	for id in _t.methods:
		need_key.call("method.%s.name" % id)
		need_key.call("method.%s.desc" % id)
	for id in _t.enemies:
		need_key.call("enemy.%s.name" % id)
		need_key.call("enemy.%s.flavor" % id)
	for id in _t.factions:
		var fa: Dictionary = _t.factions[id]
		for eid in fa.get("roster", []) + fa.get("elite", []) + fa.get("boss", []):
			if not _t.enemies.has(eid):
				bad.append("势力 %s 的敌人不存在：%s" % [id, eid])
		need_key.call("faction.%s.kind" % id)
		need_key.call("faction.%s.flavor" % id)
		need_key.call("faction.%s.names.0" % id)
	for id in _t.threats:
		need_key.call("threat.%s.name" % id)
		for part in ["flavor", "now", "tag", "loss", "use"]:
			need_key.call("threat.%s.%s" % [id, part])
	for id in _t.features:
		need_key.call("feat.%s.title" % id)
		for n in int(_t.features[id].get("lines", 0)):
			need_key.call("feat.%s.text.%d" % [id, n])
	var prev := ""
	for id in _t.chapters:
		var ch: Dictionary = _t.chapters[id]
		for fid in ch.get("unlock", []):
			if not _t.features.has(fid):
				bad.append("章节 %s 解锁的功能不存在：%s" % [id, fid])
		for gid in ch.get("grant", {}):
			if not is_card.call(gid):
				bad.append("章节 %s 发的卡不存在：%s" % [id, gid])
		for fid in ch.get("factions", []):
			if not _t.factions.has(fid):
				bad.append("章节 %s 的势力不存在：%s" % [id, fid])
		for lid in ch.get("lore", []):
			if not _t.lore.has(lid):
				bad.append("章节 %s 的档案不存在：%s" % [id, lid])
		if ch.get("goals", []).is_empty() and ch.get("next", "") != "":
			bad.append("章节 %s 没有目标" % id)
		if ch.get("next", "") != "" and not _t.chapters.has(ch.next):
			bad.append("章节 %s 的下一章不存在：%s" % [id, ch.next])
		need_key.call("chapter.%s.title" % id)
		need_key.call("chapter.%s.brief" % id)
		prev = id
	for id in _t.offers:
		var o: Dictionary = _t.offers[id]
		for wid in o.get("wants", {}).keys() + o.get("pay", {}).keys():
			if not is_card.call(wid):
				bad.append("订单 %s 里的卡不存在：%s" % [id, wid])
		if o.get("type", "") == "sell" and not is_card.call(o.get("card", "")):
			bad.append("报价 %s 卖的卡不存在：%s" % [id, o.get("card", "")])
	for id in _t.lore:
		need_key.call("lore.%s.title" % id)
		need_key.call("lore.%s.text" % id)
	return bad
