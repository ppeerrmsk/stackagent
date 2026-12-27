extends "res://game/table_view.gd"
## 总表的画面（见 card_sheet.gd）：直接用桌面自己的画卡函数，不另写一套。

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
	return [["种类", kinds], ["人", who], ["组织、地点、东西", world]]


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
