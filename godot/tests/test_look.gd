extends SceneTree
## 卡面不能太像：每种卡自己的图标，画出来互相分得开；类和类的颜色分得开；字看得清，小项不伸出去。
## 运行：godot --headless --path . -s tests/test_look.gd

const Defs = preload("res://data/defs.gd")
const Icons = preload("res://ui/icons.gd")
const UI = preload("res://ui/ui.gd")
const View = preload("res://game/table_view.gd")

const PX := 16              # 缩到这么大来比
const READ := 4.5           # 字和底的对比度至少这么多
const ALIKE := 0.84         # 两个图标的重合度到这里就算太像

var fails := 0


func check(name: String, ok: bool) -> void:
	print(("  ok    " if ok else "  FAIL  ") + name)
	if not ok:
		fails += 1


## 图标画出来，糊一点再缩小：差一两个像素的线也算重合。去掉平均值、长度化成 1，两个一乘就是相关系数。
func _ink(name: String) -> PackedFloat32Array:
	var img := Icons.image(name, PX * 2)
	var out := PackedFloat32Array()
	var sum := 0.0
	for y in PX:
		for x in PX:
			var s := 0.0
			for dy in range(-1, 3):
				for dx in range(-1, 3):
					s += img.get_pixel(clampi(x * 2 + dx, 0, PX * 2 - 1), clampi(y * 2 + dy, 0, PX * 2 - 1)).a
			out.append(s)
			sum += s
	var size := 0.0
	for i in out.size():
		out[i] -= sum / out.size()
		size += out[i] * out[i]
	size = sqrt(maxf(size, 0.000001))
	for i in out.size():
		out[i] /= size
	return out


## 两个图标的重合度：1 = 一样，0 = 没关系
func _same(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var ab := 0.0
	for i in a.size():
		ab += a[i] * b[i]
	return ab


## 两个颜色看上去差多远（OKLab 里的距离）
func _far(a: Color, b: Color) -> float:
	return _lab(a).distance_to(_lab(b))


## 字在底上看不看得清：对比度，1 = 一样，21 = 黑和白。半透明的字先和底混在一起
func _contrast(ink: Color, paper: Color) -> float:
	var a := paper.lerp(Color(ink, 1.0), ink.a).srgb_to_linear().get_luminance() + 0.05
	var b := paper.srgb_to_linear().get_luminance() + 0.05
	return maxf(a, b) / minf(a, b)


func _lab(c: Color) -> Vector3:
	c = c.srgb_to_linear()
	var l := pow(0.4122214708 * c.r + 0.5363325363 * c.g + 0.0514459929 * c.b, 1.0 / 3.0)
	var m := pow(0.2119034982 * c.r + 0.6806995451 * c.g + 0.1073969566 * c.b, 1.0 / 3.0)
	var s := pow(0.0883024619 * c.r + 0.2817188376 * c.g + 0.6299787005 * c.b, 1.0 / 3.0)
	return Vector3(0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s)


func _init() -> void:
	var types: Array = Defs.CARDS.keys()
	var owner := {}      # 图标 → 谁在用
	var shared := []
	for t in types:
		var pic: String = Icons.SAME.get(Icons.of_card(t), Icons.of_card(t))
		if not Icons.ART.has(pic) or owner.has(pic):
			shared.append("%s → %s" % [t, owner.get(pic, "（没有自己的图标）")])
		owner[pic] = t
	print("  借用别人图标的卡：", shared)
	check("look: every kind of card draws its own icon", shared.is_empty())
	for pic in owner.keys():
		if not Icons.ART.has(pic):
			owner.erase(pic)

	var subs := []
	for o in Defs.ORG_TYPES.values():
		for s in [o.label] + o.places + [o.sign[0]] + o.things + ([Defs.WORKS[o.sign[1]].made] if Defs.WORKS.get(o.sign[1], {}).has("made") else []):
			if not Icons.ART.has(Icons.OF_SUB.get(s, "")):
				subs.append(s)
	for s in Defs.ACCOUNTS + Defs.MADE.values() + Defs.MATS.values() + Defs.THINGS.values().map(func(t): return t.sub) + Defs.OFFERS.filter(func(r): return r.has("sub")).map(func(r): return r.sub):
		if not Icons.ART.has(Icons.OF_SUB.get(s, "")):
			subs.append(s)
	for k in Icons.SPECIAL:      # 氛围、名声、方法、来查你的人……各画各的
		if not Icons.ART.has(Icons.SPECIAL[k]) or owner.has(Icons.SPECIAL[k]):
			subs.append(k)
		owner[Icons.SPECIAL[k]] = k
	for k in Defs.MOODS.keys().map(func(m): return "mood." + m) + Defs.MOODS.keys().map(func(m): return "fame." + m) \
			+ Defs.METHODS.keys().map(func(m): return "way." + m) + (Defs.HUNTERS.values() + [Defs.BOMBER, Defs.SNIPER]).map(func(s): return "foe." + s) + Defs.BUZZ.keys().map(func(m): return "buzz." + m):
		if not Icons.SPECIAL.has(k):
			subs.append(k)
	for k in Defs.ICONS:      # 四种本事
		owner[Defs.ICONS[k].pic] = k
	for s in Icons.OF_SUB.values() + range(1, Icons.PEOPLE).map(func(i): return "person.%d" % i):
		owner[s] = s
	print("  没有图标的组织、地点、东西：", subs)
	check("look: every sort of organization, place and item has an icon", subs.is_empty())

	var ink := {}
	for pic in owner:
		ink[pic] = _ink(pic)
	var names: Array = ink.keys()
	var pairs := []
	for i in names.size():
		for j in i:
			pairs.append([_same(ink[names[i]], ink[names[j]]), names[j], names[i]])
	pairs.sort_custom(func(a, b): return a[0] > b[0])
	print("  最像的几对：", pairs.slice(0, int(OS.get_environment("LOOK_N")) if OS.has_environment("LOOK_N") else 6).map(func(p): return "%s/%s %.2f" % [p[1], p[2], p[0]]))
	check("look: no two icons look alike", pairs[0][0] < ALIKE)

	# ---- 颜色 ----
	var close := []
	var ks: Array = UI.KIND.keys()
	for i in ks.size():
		for j in i:
			var d := _far(UI.KIND[ks[i]], UI.KIND[ks[j]])
			if d < 0.1:
				close.append("%s/%s %.3f" % [ks[j], ks[i], d])
	print("  太近的两类：", close)
	check("look: kinds are far apart", close.is_empty())
	# ---- 白卡、黄卡上的字和图标，色条上的字 ----
	var pale := []
	for paper in [UI.WHITE, UI.YELLOW, UI.STAFF]:
		for a in [UI.dim(false), UI.off(false)]:
			if _contrast(Color(UI.BLACK, a), paper) < READ:
				pale.append("浅底上 %.2f 浓的字 %.1f" % [a, _contrast(Color(UI.BLACK, a), paper)])
	for k in ks:
		if _contrast(UI.kind_ink(k, false), UI.WHITE) < READ:
			pale.append("白卡上 %s 的图标 %.1f" % [k, _contrast(UI.kind_ink(k, false), UI.WHITE)])
		for c in [UI.KIND[k]]:
			if _contrast(UI.BLACK, c) < READ:
				pale.append("%s 色条上的字 %.1f" % [k, _contrast(UI.BLACK, c)])
	print("  看不清的字：", pale)
	check("look: text on light cards and strips is easy to read", pale.is_empty())
	# ---- 卡上的小项和小牌不能伸到卡外面。真玩时出现的每一行在下面量 ----
	var out := []
	var rows := []
	var clocks := []      # 卡面上不写时间（作者 2026-12-29）
	var add := func(face: Array, bar: bool, e: Dictionary) -> void:
		for row in face:
			if row.any(func(it): return it[0] == "time"):
				clocks.append(str(row))
		var drawn: Array = View.lines(face, 0, 0, bar)
		if e.has("mood") or e.has("method") or e.has("sent") or e.has("buzz"):      # 特殊的卡：图案旁边那一列
			var by: Array = View.beside(face)
			if by.is_empty():
				out.append("%s 图案旁边放不下" % str(face))
			else:
				for row in by[1]:
					if Icons.layout(row, View.ROOM - by[0] - 4.0, View.ITEM, 0.0, UI.F_BODY)[3] > View.ROOM - by[0] - 4.0:
						out.append("%s 压到图案" % str(row))
		var size: Array = View.line_size(drawn.size())
		if not drawn.is_empty() and View.ITEM_Y + (drawn.size() - 1) * size[1] + size[0] > Defs.CARD_H - View.CPAD - (8.0 if bar else 0.0):
			out.append("%s 太高" % str(face))
		for row in drawn:      # 并过行的才是真画出来的
			if not rows.has([row, size[0]]):
				rows.append([row, size[0]])
	var some = load("res://core/table_state.gd").new(7)
	var faces: Array = load("res://tools/card_sheet_view.gd").specials(some)
	var more: Dictionary = some.snapshot().ex
	for c in faces:
		add.call(c[9][2], more.get(c[0], {}).has("fade"), more.get(c[0], {}))
	for s in range(1, 7):      # 机器人玩几局，把出现过的每一行都量一遍
		var st = load("res://core/table_state.gd").new(s)
		var bot = load("res://tests/bot.gd").new(st, load("res://tests/bot.gd").STYLES[s % 5])
		for i in 90:
			bot.step()
			for k in 12:
				st.tick(0.25)
			var shot: Dictionary = st.snapshot()
			for x in shot.stacks:
				for c in x.c:
					add.call(c[9][2], shot.ex.get(c[0], {}).has("fade"), shot.ex.get(c[0], {}))
	print("  真玩时出现过的小项：%d 种" % rows.size())
	for pair in rows:
		var row: Array = pair[0]
		var wide: float = Icons.layout(row, View.ROOM, pair[1], View.ITEM_COL, UI.F_BODY)[3]
		if wide > View.ROOM:
			out.append("%s %.0f" % [str(row), wide])
	print("  伸到卡外面的小项：", out)
	check("look: small items stay inside the card", out.is_empty())
	check("look: every level of a method has its own look", View.RANK_LOOK.size() == Defs.METHOD_MAX)
	print("  卡面上写着的时间：", clocks)
	check("look: no card face carries a time", clocks.is_empty())
	# ---- 小项的最后一行和卡底的装备、小牌不能叠在一起，也不能少画一项 ----
	var hit := []
	var three := [[["blade", 10]], [["hurt", 120]], [["stim", 90]]]
	for low in [[0, 0, 0.0, 3], [7, 0, View.BADGE, 3], [0, 3, View.CHIP.y, 2]]:
		for n in range(1, low[3] + 1):      # 有小牌的卡最多两行
			var got: Array = View.lines(three.slice(0, n), low[0], low[1])
			var pitch: Array = View.line_size(got.size())
			var end: float = View.ITEM_Y + (got.size() - 1) * pitch[1] + pitch[0]
			var items := 0
			for row in got:
				items += row.size()
				if Icons.layout(row, View.ROOM, View.ITEM, View.ITEM_COL, UI.F_BODY)[3] > View.ROOM:
					hit.append("%s 太宽" % str(row))
			if end > Defs.CARD_H - View.CPAD - low[2] or items != n:
				hit.append("%d 行，装备 %d 件、小牌 %d 张" % [n, low[0], low[1]])
	print("  和卡底叠在一起的小项：", hit)
	check("look: small items keep clear of what sits at the bottom", hit.is_empty())
	print("test_look: ", "OK" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails > 0 else 0)
