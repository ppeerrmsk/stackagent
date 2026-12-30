extends "res://game/table_view.gd"
## 总表的画面（见 card_sheet.gd）：直接用桌面自己的画卡函数，不另写一套。

const COLS := 14
const State = preload("res://core/table_state.gd")

var real: Array = []      # 特殊的卡：摆一张真桌子，照快照画


func _ready() -> void:
	cam = Camera2D.new()
	cam.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	add_child(cam)
	snap = {"links": []}
	clock = 100.0
	real = specials(State.new(7), self)


func _process(_delta: float) -> void:
	pass


func _unhandled_input(_event: InputEvent) -> void:
	pass


## 特殊的卡各来一张（真的规则层做出来的），返回快照里的卡；这些卡另外的样子写进 view.ex。test_look 也用它
static func specials(st, view = null) -> Array:
	st.skip_intro()
	st._open_market()
	st.stage = Defs.S_DONE
	st._open_project()
	st.pay_left = 90.0
	var made: Array = []
	var add := func(c: int) -> int:
		if st.cards[c].stack == 0:
			st._add_to_stack(c, st._new_stack(st._desk_spot()))
		made.append(c)
		return c
	for k in Defs.MOODS:
		st.cards[add.call(st._give_mood(k, Vector2.ZERO))].left = Defs.MOOD_LIFE * (0.25 + 0.25 * made.size())
		var f: int = st._make("item", str(Defs.MOODS[k].fame))
		st.cards[f].merge({"name": "@fame." + str(Defs.MOODS[k].into), "sub": Defs.FAME_SUB, "mood": k, "fame": k, "worth": 1}, true)
		add.call(f)
	for k in Defs.METHODS:      # 每种方法、每一级各一张
		for n in Defs.METHOD_MAX:
			st.cards[add.call(st._give_method(k, Vector2.ZERO))].rank = n + 1
	var gear: Array = Defs.THINGS.keys().map(func(k): return {"what": "thing", "key": k, "sub": Defs.THINGS[k].sub})      # 做得出来的每一样
	for row in Defs.PAY_LATE + Defs.OFFERS + gear:
		if row.what == "thing" or row.what == "double" or (row.what == "made" and row.does == "vault"):
			var c: int = st._pay_card(row)
			if made.any(func(m): return st.cards[m].name == st.cards[c].name):
				st.cards.erase(c)
				continue
			st.cards[c].own = true
			add.call(c)
	st._give_marked(1, Vector2.ZERO)
	add.call(st.cards.keys()[-1])
	var org: int = st.world.orgs[4]
	for sub in Defs.HUNTERS.values() + [Defs.BOMBER, Defs.SNIPER]:      # 来查你的人：点数从 1 到 6 都有
		var h: int = st._new_card("person", sub)
		var n := 1 + made.size() % 6
		st.cards[h].merge({"sub": sub, "icons": {Defs.ROLE_ICON[sub]: n}, "level": n}, true)
		st.cards[h].obj = st.world.orgs[0]
		add.call(h)
		st.hunts[h] = {"org": org, "tied": st.my_people()[0], "left": 40.0, "time": 60.0, "boss": -1, "hold": false}
	for n in [2, 3, 4, 5]:      # 待训的人：几点都放得下
		var who: int = st._pay_card({"what": "talent", "pts": n})
		st.cards[who].own = true
		st.cards[who].train = Defs.TRAIN_TIME * n
		add.call(who)
	add.call(st._put(st.world.faction, Vector2.ZERO))
	for c in st.cards:
		if st.cards[c].does in ["house", "market", "project"]:
			add.call(c)
	for k in Defs.BUZZ:      # 热点：十件各一张，投到不同的几成
		var b: int = add.call(st._open_buzz(k))
		var put: Array = []
		if k in ["crypto", "wreck", "hoard"]:
			for i in 2:
				put.append(st._pay_card({"what": "made", "does": "rig"}) if k == "crypto" else st._make("goods", "parts"))
			if k == "wreck":
				put.append(st._pay_card({"what": "talent"}))
		for c in put:
			st.cards[c].own = true
			st.cards[c].erase("staff")
			st._add_to_stack(c, st.cards[b].stack)
	st._orders([])
	add.call(st.cards.keys()[-1])
	var snap_: Dictionary = st.snapshot()
	var out: Array = []
	for m in made:
		for s in snap_.stacks:
			for c in s.c:
				if c[0] == m:
					out.append(c)
	if view != null:
		view.ex = snap_.ex
	return out


## 全部卡面，分成几段：[标题, [[种类, 名字, 小字]……]]。生成的那几种，每个样子各来一张
func parts() -> Array:
	var kinds := []
	for t in Defs.CARDS:
		kinds.append([t, Loc.t("kind.%s.name" % Defs.CARDS[t].kind), ""])
	var who := []
	var seen := {}
	for i in 60:      # 人的长相按名字挑：找齐每一种
		var pic := Icons.of_card("person", "人 %d" % i)
		if not seen.has(pic):
			seen[pic] = true
			who.append(["person", "人 %d" % i, ""])
	var world := []
	for o in Defs.ORG_TYPES.values():
		world.append(["org", o.label, o.label])
		for x in o.places:
			world.append(["place", x, x])
		for x in o.things:
			world.append(["item", x, x])
	for x in Defs.ACCOUNTS + Defs.MADE.values():
		world.append(["item", x, x])
	return [["特殊的卡", real], ["种类", kinds], ["人", who], ["组织、地点、东西", world]]


func _draw() -> void:
	draw_rect(Rect2(0, 0, 4000, 4000), UI.PAGE)
	var y := 16.0
	var n := 0
	for part in parts():
		_w(Vector2(16, y + 14), part[0], UI.F_HEAD, true, UI.WHITE)
		y += 26.0
		for i in part[1].size():
			var at := Vector2(16.0 + (i % COLS) * (CARD.x + 8.0), y + (i / COLS) * (CARD.y + 8.0))
			_draw_card(part[1][i] if part[1][i].size() > 3 else _blank(100000 + n, part[1][i]), Rect2(at, CARD), true, false, false)
			n += 1
		y += ceilf(float(part[1].size()) / COLS) * (CARD.y + 8.0) + 16.0
	_w(Vector2(16, y + 14), "叠成一摞", UI.F_HEAD, true, UI.WHITE)
	y += 26.0
	var list: Array = parts()[1][1] + parts()[2][1]
	for i in mini(list.size(), COLS * 6):
		var at := Vector2(16.0 + (i / 6) * (CARD.x + 8.0), y + (i % 6) * Defs.STRIP)
		_draw_card(_blank(100000 + n + i, list[i]), Rect2(at, CARD), i % 6 == 5, i % 6 > 0, false)


func _blank(i: int, f: Array) -> Array:
	return [i, f[0], 0, 0, [], "", f[1], [], 0, [f[0], f[2], []]]
