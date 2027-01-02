extends RefCounted
## 专名：公司、城市、人名、称号。内容在 data/content/orgs.json、cities.json、people.json、titles.json。
## 这三张表是“文字不写在表里”的例外：专名三种语言写在同一行，加一家公司只动一处。
##
## 规则层只拿中文名（和以前一样直接写进对象），界面换语言时由 core/loc.gd 用 table() 翻。

const Db = preload("res://data/db.gd")
const LANG_AT := {"zh": 0, "en": 1, "ja": 2}      # 人名表里每个名字三段的顺序


static func city(id: String, lang := "zh") -> String:
	return Db.row("cities", id).name[lang]


static func org(id: String, lang := "zh") -> String:
	return Db.row("orgs", id).name[lang]


## 称号：特工到了一定级别得一个，三种语言写在 titles.json 的同一行
static func titles() -> Array:
	return Db.ids("titles")


static func title(id: String, lang := "zh") -> String:
	return Db.row("titles", id).name[lang]


## 一个全名。姓和名谁在前、中间用什么隔开，由这个地方的 fmt 决定。
static func full(culture: String, given: int, family: int, lang := "zh") -> String:
	var p: Dictionary = Db.row("people", culture)
	return p.fmt[lang].format({"g": p.given[given][LANG_AT[lang]], "f": p.family[family][LANG_AT[lang]]})


## 随便生成一个人：{name, from}。taken 里是已经用过的全名、姓和名，尽量都不重复，好让一桌人一眼分得清；会把新的加进去。
## cultures 不为空时只从这几个地方挑。
static func person(rng: RandomNumberGenerator, taken: Dictionary, cultures: Array = []) -> Dictionary:
	var pool: Array = Db.ids("people") if cultures.is_empty() else cultures
	var out := {}
	for attempt in 60:
		var id: String = pool[rng.randi_range(0, pool.size() - 1)]
		var p: Dictionary = Db.row("people", id)
		var f := rng.randi_range(0, p.family.size() - 1)
		var g := rng.randi_range(0, p.given.size() - 1)
		var name := full(id, g, f)
		var family := "姓:" + str(p.family[f][0])
		var given := "名:" + str(p.given[g][0])
		out = {"name": name, "from": city(p.cities[rng.randi_range(0, p.cities.size() - 1)])}
		if taken.has(name) or ((taken.has(family) or taken.has(given)) and attempt < 30):
			continue
		taken[name] = true
		taken[family] = true
		taken[given] = true
		return out
	return out if cultures.is_empty() else person(rng, taken)


## 中文专名 -> 这种语言里的写法。人名是所有姓名组合。
static func table(lang: String) -> Dictionary:
	var out := {}
	for id in Db.ids("cities"):
		out[city(id)] = city(id, lang)
	for id in Db.ids("orgs"):
		out[org(id)] = org(id, lang)
	for id in Db.ids("people"):
		var p: Dictionary = Db.row("people", id)
		for g in p.given.size():
			for f in p.family.size():
				out[full(id, g, f)] = full(id, g, f, lang)
	return out


# ---------------------------------------------------------------- 体检

static func check(org_types: Dictionary) -> Array:
	var bad: Array = []
	var seen := {}
	var whole := func(name: Dictionary, what: String) -> void:
		for lang in LANG_AT:
			if str(name.get(lang, "")) == "":
				bad.append("%s 缺 %s 的名字" % [what, lang])
		if seen.has(name.get("zh", "")):
			bad.append("专名重复：%s" % name.get("zh", ""))
		seen[name.get("zh", "")] = true
	for id in Db.ids("cities"):
		whole.call(Db.row("cities", id).get("name", {}), "城市 " + id)
	var count := {}
	for id in Db.ids("orgs"):
		var o: Dictionary = Db.row("orgs", id)
		whole.call(o.get("name", {}), "公司 " + id)
		count[o.type] = count.get(o.type, 0) + 1
		if not org_types.has(o.type):
			bad.append("公司 %s 的行业不存在：%s" % [id, o.type])
		if o.cities.size() != 3:
			bad.append("公司 %s 要写三个城市（第一个是总部）" % id)
		for c in o.cities:
			if not Db.has("cities", c):
				bad.append("公司 %s 的城市不存在：%s" % [id, c])
		for h in o.home:
			if not Db.has("people", h):
				bad.append("公司 %s 的人名来源不存在：%s" % [id, h])
	for t in org_types:
		if count.get(t, 0) < 2:
			bad.append("行业 %s 的公司不够" % t)
	for id in Db.ids("titles"):
		whole.call(Db.row("titles", id).get("name", {}), "称号 " + id)
	for id in Db.ids("people"):
		var p: Dictionary = Db.row("people", id)
		for c in p.cities:
			if not Db.has("cities", c):
				bad.append("人名表 %s 的城市不存在：%s" % [id, c])
		for part in p.given + p.family:
			if part.size() != LANG_AT.size():
				bad.append("人名表 %s 有名字没写全三种语言：%s" % [id, part])
	return bad
