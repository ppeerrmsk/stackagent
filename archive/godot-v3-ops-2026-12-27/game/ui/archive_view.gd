extends Control
## 档案库：见过的东西都记在这里。左边选类别，右边是这一类的条目；没见过的只写“？？？”。
## 条目从内容表里列（data/content/*.json），文字从 data/loc/ 取；这里不写任何具体内容。

const UI = preload("res://ui/ui.gd")
const W = preload("res://ui/widgets.gd")
const Loc = preload("res://core/loc.gd")
const Snd = preload("res://ui/snd.gd")
const Db = preload("res://data/db.gd")
const Catalog = preload("res://data/catalog.gd")

## 类别：[id, 内容表, 标题的键, 正文的键]。%s = 条目的名字。
const CATS := [
	["chapter", "chapters", "chapter.%s.title", "chapter.%s.brief"],
	["lore", "lore", "lore.%s.title", "lore.%s.text"],
	["bg", "backgrounds", "bg.%s.name", "bg.%s.flavor"],
	["trait", "traits", "trait.%s.name", "trait.%s.desc"],
	["card", "cards", "card.%s.name", "card.%s.flavor"],
	["method", "methods", "method.%s.name", "method.%s.desc"],
	["combo", "combos", "combo.%s.name", "combo.%s.desc"],
	["faction", "factions", "faction.%s.kind", "faction.%s.flavor"],
	["enemy", "enemies", "enemy.%s.name", "enemy.%s.flavor"],
	["threat", "threats", "threat.%s.name", "threat.%s.flavor"],
]
const WIDE := UI.VIEW.x - UI.EDGE * 2.0 - UI.COL - UI.GAP - UI.PAD * 2.0

var seen := {}
var cat := 0
var side: W.Tile
var page: W.Tile
var scroll: ScrollContainer
var key: Variant = null


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	side = W.Tile.new()
	side.position = Vector2(UI.EDGE, UI.EDGE)
	add_child(side)
	scroll = ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = UI.EDGE + UI.COL + UI.GAP
	scroll.offset_top = UI.EDGE
	scroll.offset_right = -UI.EDGE
	scroll.offset_bottom = -UI.EDGE
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	page = W.Tile.new(WIDE, 12.0)
	page.open = 1.0
	scroll.add_child(page)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UI.PAGE)


func toggle() -> void:
	visible = not visible
	Snd.play("open" if visible else "close")
	if visible:
		key = null
		_fill()
		side.reveal()


func _known(c: Array, id: String) -> bool:
	return seen.has("%s:%s" % [c[0], id])


func _ids(c: Array) -> Array:
	return Db.ids(c[1]).filter(func(id): return Loc.has(c[2] % id))


func apply(list: Array) -> void:
	if list.size() == seen.size():
		return
	seen = {}
	for id in list:
		seen[id] = true
	if visible:
		_fill()


func _fill() -> void:
	var now := [cat, seen.size(), Loc.lang]
	if key == now:
		return
	key = now
	side.clear()
	side.body.add_child(W.Txt.new(Loc.t("ui.entries", [seen.size()]), UI.F_NOTE, false, Color(UI.WHITE, UI.DIM)))
	side.body.add_child(W.Txt.new(Loc.t("ui.archive"), UI.F_TITLE, true))
	side.body.add_child(Control.new())
	for i in CATS.size():
		var c: Array = CATS[i]
		var ids := _ids(c)
		var n: int = ids.filter(func(id): return _known(c, id)).size()
		var b := W.Btn.new("%s　%d / %d" % [Loc.t("ui.cat." + c[0]), n, ids.size()], func():
			cat = i
			_fill())
		b.primary = i == cat
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		side.body.add_child(b)
	side.body.add_child(Control.new())
	var close := W.Btn.new(Loc.t("ui.close"), toggle)
	close.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	side.body.add_child(close)
	side.refresh()

	page.clear()
	var c: Array = CATS[cat]
	page.body.add_child(W.Txt.new(Loc.t("ui.cat." + c[0]), UI.F_TITLE, true))
	for id in _ids(c):
		page.body.add_child(Control.new())
		if not _known(c, id):
			page.body.add_child(W.Txt.new(Loc.t("ui.locked"), UI.F_HEAD, true, Color(UI.WHITE, UI.OFF)))
			continue
		page.body.add_child(W.Txt.new(Loc.t(c[2] % id), UI.F_HEAD, true))
		if c[0] == "card":      # 用法和加什么写在前面（白），背景在后面（淡）
			var fx: Array = Catalog.effects(id).map(func(f): return (Loc.tx(f[1]) + " " + f[2]).strip_edges())
			if not fx.is_empty():
				page.body.add_child(W.Txt.new("　".join(fx), UI.F_BODY, true, UI.WHITE, WIDE))
			if Catalog.usage(id) != "":
				for para in Loc.tx(Catalog.usage(id)).split("\n", false):
					page.body.add_child(W.Txt.new(para, UI.F_BODY, false, UI.WHITE, WIDE))
		if Loc.has(c[3] % id):
			for para in Loc.t(c[3] % id).split("\n", false):
				page.body.add_child(W.Txt.new(para, UI.F_BODY, false, Color(UI.WHITE, UI.DIM), WIDE))
	scroll.scroll_vertical = 0
	page.refresh()
