extends "res://game/table_view.gd"
## 总表的画面（见 card_sheet.gd）：直接用桌面自己的画卡函数，不另写一套。

const Db = preload("res://data/db.gd")
const COLS := 14


func _ready() -> void:
	cam = Camera2D.new()
	cam.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	add_child(cam)
	snap = {"links": []}
	clock = 100.0


func _process(_delta: float) -> void:
	pass


func _unhandled_input(_event: InputEvent) -> void:
	pass


## 全部种类，同一类的排在一起
static func types() -> Array:
	var all: Array = Defs.CARDS.keys() + Db.ids("cards").filter(func(t): return t != "lesson")
	for m in Db.ids("methods"):
		all.append(Catalog.LESSON + m)
	var kinds: Array = UI.KIND.keys()
	all.sort_custom(func(a, b):
		var ka := kinds.find(UI.KIND_SAME.get(Catalog.kind(a), Catalog.kind(a)))
		var kb := kinds.find(UI.KIND_SAME.get(Catalog.kind(b), Catalog.kind(b)))
		if Catalog.rare(a) != Catalog.rare(b):      # 稀有的排在最前面
			return Catalog.rare(a)
		return ka < kb if ka != kb else a < b)
	return all


## 全部卡面，分成几段：[标题, [[种类, 名字, 小字]……]]。生成的那几种，每个样子各来一张
func parts() -> Array:
	var rare := []
	var plain := []
	for t in types():
		(rare if Catalog.rare(t) else plain).append([t, _def(t).name, ""])
	var who := []
	for bg in Db.ids("backgrounds"):
		who.append(["agent", "@bg.%s.name" % bg, "@bg.%s.name" % bg])
	var seen := {}
	for i in 60:      # 人的长相按名字挑：找齐每一种
		var pic := Icons.of_card("person", "人 %d" % i)
		if not seen.has(pic):
			seen[pic] = true
			who.append(["person", "人 %d" % i, ""])
	var world := []
	for t in Icons.OF_SUB:
		var type := "item" if t.ends_with("账户") else "org"
		for o in Defs.ORG_TYPES.values():
			if o.places.has(t):
				type = "place"
		world.append([type, t, t])
	return [["稀有的卡", rare], ["普通的卡", plain], ["特工（按出身）和人", who], ["组织、地点、物件", world]]


func _draw() -> void:
	draw_rect(Rect2(0, 0, 4000, 4000), UI.PAGE)
	var y := 16.0
	var n := 0
	for part in parts():
		_w(Vector2(16, y + 14), part[0], UI.F_HEAD, true, UI.WHITE)
		y += 26.0
		for i in part[1].size():
			var at := Vector2(16.0 + (i % COLS) * (CARD.x + 8.0), y + (i / COLS) * (CARD.y + 8.0))
			_draw_card(_blank(n, part[1][i]), Rect2(at, CARD), true, false, false)
			n += 1
		y += ceilf(float(part[1].size()) / COLS) * (CARD.y + 8.0) + 16.0
	_w(Vector2(16, y + 14), "叠成一摞", UI.F_HEAD, true, UI.WHITE)
	y += 26.0
	var list: Array = parts()[0][1] + parts()[1][1]
	for i in mini(list.size(), COLS * 6):
		var at := Vector2(16.0 + (i / 6) * (CARD.x + 8.0), y + (i % 6) * Defs.STRIP)
		_draw_card(_blank(n + i, list[i]), Rect2(at, CARD), i % 6 == 5, i % 6 > 0, false)


func _blank(i: int, f: Array) -> Array:
	return [i, f[0], 0, 0, [], "", f[1], [], 0, [f[0], f[2], []]]
