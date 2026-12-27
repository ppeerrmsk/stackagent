extends RefCounted
## 卡的种类的唯一查询口。调查那一层的卡在 defs.gd，其余的在内容表 cards.json；
## 规则层和界面都从这里查，不直接翻那两处。

const Defs = preload("res://data/defs.gd")
const Db = preload("res://data/db.gd")
const Loc = preload("res://core/loc.gd")

## 不是属性的那几项修正画什么图标
const FX_ICON := {"probe_time": "probe", "stake": "lock", "work_time": "work", "heat": "special.heat", "heal": "hurt", "bribe": "cash"}
const LESSON := "m:"      # 教材卡：一种方法一种卡，种类是现拼的

static var _made := {}


static func has(type: String) -> bool:
	return Defs.CARDS.has(type) or Db.has("cards", type) or type.begins_with(LESSON)


## 是不是经营层的卡（不在 defs.gd 里的）
static func is_ops(type: String) -> bool:
	return not Defs.CARDS.has(type)


## 一种卡的定义：至少有 name（一条消息）和 kind。
static func card(type: String) -> Dictionary:
	if Defs.CARDS.has(type):
		return Defs.CARDS[type]
	if _made.has(type):
		return _made[type]
	var d := {}
	if type.begins_with(LESSON):
		var mid := type.substr(LESSON.length())
		d = Db.row("cards", "lesson").duplicate(true)
		d["method"] = mid
		d["name"] = Loc.msg("card.lesson.title", ["@method.%s.name" % mid])
	else:
		d = Db.row("cards", type).duplicate(true)
		d["name"] = "@card.%s.name" % type
	if not d.has("kind"):
		d["kind"] = "unknown"
	_made[type] = d
	return d


static func kind(type: String) -> String:
	return card(type).kind


static func tags(type: String) -> Array:
	return card(type).get("tags", [])


static func tagged(type: String, tag: String) -> bool:
	return card(type).get("tags", []).has(tag)


## 稀有的卡：后面才有、只此一份、或者养起来最贵的。写在内容表里（rare），界面用渐变标出来。
static func rare(type: String) -> bool:
	return card(type).get("rare", false)


static func kind_name(k: String) -> String:
	return Loc.t("kind.%s.name" % k)


static func kind_help(k: String) -> String:
	return Loc.t("kind.%s.help" % k)


## 这一类卡是不是“你的东西”（界面上是黑底）。卡自己写了就按卡的，没写按它的种类。
static func own(type: String) -> bool:
	var d := card(type)
	return d.get("own", Db.row("kinds", d.kind).get("own", false))


## 一种卡在桌上能待多久、怎么没的。按种类成立，写在卡上给玩家看：
##   unique  唯一：同种只留一张，新的来了旧的自动变卖（人脉、教材）
##   timed   限时：到点自己消失（报价、订单、人才、敌方行动、违法行为、人情债、选项）
##   charges 次数：能用几次，用完就没（账户、银行卡、在押人员）
##   use     消耗品：用一次就没（物资、器材、药、数据、情报、档案、样本、伪装包、检查证、加密货币）
##   keep    耐用：一直在，除非被毁掉（设施、装备、人、证据、现场）
## 单张卡可以在定义里写 life 改掉默认。
static func life(type: String) -> String:
	if not is_ops(type):
		return ""
	var d := card(type)
	if d.has("life"):
		return str(d.life)
	if d.get("unique", false):
		return "unique"
	if tagged(type, "timed") or type == "choice":
		return "timed"
	if d.has("charges"):
		return "charges"
	if ["resource", "intel", "fund"].has(str(d.kind)) or (str(d.kind) == "right" and tagged(type, "goods")):
		return "use"
	return "keep"


## 风味文本的键（没有则 ""）。
static func flavor(type: String) -> String:
	if type.begins_with(LESSON):
		return "@card.lesson.flavor"
	var key := "card.%s.flavor" % type
	return "@" + key if Loc.has(key, "zh") else ""


## 怎么用这张卡（一条消息）。卡自己写了 card.X.use 就用它；没写按它有什么（能用掉、能卖）；都没有返回 ""，界面写种类的用法。
## 风味文本里不写用法，用法里不写风味。
static func usage(type: String) -> String:
	var key := "card.%s.use" % type
	if Loc.has(key, "zh"):
		return "@" + key
	var d := card(type)
	if d.has("use"):
		return "@use.consume"
	if d.has("sell"):
		return "@use.sell"
	return ""


## 这些数在哪一项上、加多少：全部从内容表算出来，不另写一份文字。
## 返回 [[图标, 名字, 数值, 一句解释（可以是 ""）]]，名字和解释是消息。
static func effects(type: String) -> Array:
	var d := card(type)
	var out: Array = []
	for m in d.get("mods", []) + d.get("use", {}).get("mods", []):
		out.append(_effect(m))
	if d.get("use", {}).has("xp"):
		out.append(["special.xp", "@fx.xp.name", "+%d" % int(d.use.xp), ""])
	if d.has("method"):
		var me: Dictionary = Db.row("methods", d.method)
		if int(me.get("gain", 0)) > 0:
			out.append(_effect({"stat": me.attr, "add": me.gain}))
	for f in d.get("flags", []):
		out.append(["shield", "@fx.%s.name" % f, "", "@fx.%s.why" % f])
	if d.kind == "facility":
		for k in ["store", "crew", "contracts"]:
			if int(d.get(k, 0)) > 0:
				out.append(["check", "@fx.%s.name" % k, "+%d" % int(d[k]), ""])
		if float(d.get("heal", 1.0)) > 1.0:
			out.append(["hurt", "@fx.mend.name", "×%s" % _num(d.heal), ""])
		if d.has("cool"):
			out.append(["special.cool", "@fx.cool.name", "", ""])
		if int(d.get("upkeep", 0)) > 0:
			out.append(["cash", "@fx.upkeep.name", str(int(d.upkeep)), ""])
		if tagged(type, "extend"):
			out.append(["check", "@fx.extend.name", "", ""])
	return out


## 一条修正写成人话。带条件的，解释里写的就是条件。
static func _effect(m: Dictionary) -> Array:
	var cond: Dictionary = m.get("if", {})
	var id: String = "stake" if cond.get("stake", false) else str(m.stat)
	var skill: bool = Loc.has("skill." + id, "zh")
	var why := ""
	if cond.has("kind"):
		why = "@fx.if.%s" % cond.kind
	elif Loc.has("fx.%s.why" % id, "zh"):
		why = "@fx.%s.why" % id
	var value := ""
	if m.has("add"):
		value = ("+%s" if float(m.add) >= 0.0 else "−%s") % _num(absf(float(m.add)))
	elif float(m.mul) >= 1.0:
		value = "×" + _num(m.mul)
	else:
		value = "−%d%%" % roundi((1.0 - float(m.mul)) * 100.0)
	return [FX_ICON.get(id, "skill." + id), "@skill." + id if skill else "@fx.%s.name" % id, value, why]


static func _num(v: Variant) -> String:
	return str(int(v)) if float(v) == floorf(float(v)) else str(v)


## 占哪一栏、要先会什么：[[名字, 说明]]
static func terms(type: String) -> Array:
	var d := card(type)
	var out: Array = []
	if d.has("slot"):
		out.append(["@fx.slot.name", "@fx.slot.%s" % d.slot])
	if d.has("req"):
		out.append(["@fx.req.name", "@method.%s.name" % d.req])
	return out


## 卡面上那几项：图标 + 数值，条件画成图标；管一阵子的多一行多少秒。没有属性返回 []。
static func effect_rows(type: String) -> Array:
	var d := card(type)
	var mods: Array = d.get("mods", []) + d.get("use", {}).get("mods", [])
	var rows: Array = []
	for m in mods:
		var e := _effect(m)
		var row: Array = [[e[0], e[2]]]
		if m.get("if", {}).has("kind"):
			row.append([{"defend": "shield", "raid": "target"}.get(m["if"].kind, "check"), ""])
		rows.append(row)
	if d.get("use", {}).has("xp"):
		rows.append([["special.xp", "+%d" % int(d.use.xp)]])
	if d.get("use", {}).has("time"):
		rows.append([["time", int(d.use.time)]])
	return rows
