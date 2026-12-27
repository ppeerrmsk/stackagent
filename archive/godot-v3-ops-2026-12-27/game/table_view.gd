extends Node2D
## 经营桌面：把快照画出来，把鼠标手势变成意图。不含任何规则。
##
## 基础交互（都是左键）：
##   堆叠    拖一张卡 = 连同它下面的所有卡一起拿走，放到别的卡上就叠起来
##   框选    在空桌面上拖出一个框 = 选中框里的牌摞；可以一起拖走，或在旁边的菜单里选「建案情板」
##   连毛线  案情板上可调查的卡右上角有图钉，从图钉拖到另一张卡 = 提出假说；
##           把一名成员拖到线中间的结上 = 核验
##   吸取    装备/实践/权利放到宿主上 = 配置进去；拖卡底部的小方块 = 卸下来
##   开包    点一下物资箱 = 飞出一张卡
##   弹球    拖球 = 移动；拖球下方的小把手向后拉、松开 = 发射
## 鼠标停在卡上：右上角显示这张卡是什么、每个问号的状态。
## 样子和动效按 docs/design/ui-guidelines.md，字体颜色都从 ui/ui.gd 取。
## 右键/中键拖动平移，滚轮缩放，空格暂停，H 收起操作说明。

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")
const GameState = preload("res://core/game_state.gd")
const Catalog = preload("res://data/catalog.gd")
const Loc = preload("res://core/loc.gd")
const Save = preload("res://core/save.gd")
const ArchiveView = preload("res://game/ui/archive_view.gd")
const UI = preload("res://ui/ui.gd")
const W = preload("res://ui/widgets.gd")
const Icons = preload("res://ui/icons.gd")
const Snd = preload("res://ui/snd.gd")
const TableSound = preload("res://game/table_sound.gd")

const BALL_R := Defs.SLING_RADIUS
const HANDLE_OFF := Vector2(0, 36)
const HANDLE_R := 10.0
const PIN_OFF := Vector2(Defs.CARD_W - 11, 12)
const PIN_R := 7.0
const KNOT_R := 10.0           # 线中间的「停」
const CHIP := Vector2(28, 32)   # 卡底扣着的小牌：一个问号
const BADGE := 14.0
const CLICK_SLOP := 8.0       # 按下后移动不超过这么多算“点一下”
const SEL_MIN := 12.0
const SEL_MENU := [["clear", "取消框选"]]
const MENU_ITEM := Vector2(110, 30)

var main: Node
var state = null          # 仅主机
var snap := {}
var incoming := {}        # 刚收到、还没换上的快照。只在每帧开头换：联机时它会在算完位置和画之间到
var cam: Camera2D
var disp := {}            # sid -> 显示位置（插值）
var slip := {}            # cid -> 离它该在的位置还差多少，慢慢归零（叠上去、补位、飞出来、拖动时落在后面）
var rest := {}            # cid -> 到这个时刻才开始归位
var seat := {}            # cid -> [牌摞, 第几张]
var lift := {}            # cid -> 0 在桌上，1 被拿起来了
var pop := {}             # cid -> true 从别的卡里飞出来的，飞到了就删
var flips := {}           # cid -> [开始翻面的时刻, 翻之前的样子]
var was := {}             # 上一帧的 card_data、card_at、毛线、线索板：没了的东西要照原样退场
var was_at := {}
var was_links: Array = []
var was_boards := {}
var ghosts: Array = []    # 正在退场的东西 {kind, t, ...}
var card_at := {}         # cid -> 卡的左上角
var card_type := {}
var card_data := {}       # cid -> [快照里的卡, 所在牌摞的 why, 是不是露出整张的那一张]
var g := {}               # 当前手势 {kind: drag/pack/yarn/region/ball/aim, ...}
var sel := {}             # 框选 {rect, sids}
var focus := {}           # 说明面板显示的卡 {cid, type}
var panning := false
var move_acc := 0.0
var cur_acc := 0.0
var mouse_screen := Vector2.ZERO
var fx_seen := -1
var anims: Array = []
var clock := 0.0          # 动效用的时间
var born := {}            # 卡、线、线索板、小牌 -> 出现或变化的时刻
var tags := {}            # 线 -> 线上的字占的框
var tags_key := 0
var looks := {}           # 卡和小牌上次的状态，变了就闪一下
var ex := {}              # cid -> 经营层给这张卡附的东西（snap.ex）
var pan_to: Variant = null
var last_t := 0.0
var ears := TableSound.new(self)      # 桌面上动了什么就响什么


## 用事件里的屏幕坐标换算，不读系统光标（这样合成输入也能测）。
func _mouse_world() -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * mouse_screen


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse_screen = event.position


func _ready() -> void:
	if main.is_host():
		var seed_value := int(main.args.get("seed", "-1"))
		if main.args.get("ops", "") == "off":      # 只留调查那一层（底层自测用）
			state = TableState.new(seed_value)
		else:
			state = GameState.new(seed_value)
			if ["selftest", "shot", "demo", "life", "play"].any(func(k): return main.args.has(k)):      # 调试启动不写玩家的档案库，和不存档的条件一样
				state.sys.archive.persist = false
			if main.resume:
				Save.load_into(state)
	cam = Camera2D.new()
	cam.position = Defs.CAM_CORNER + get_viewport_rect().size * 0.5 / Defs.CAM_ZOOM
	cam.zoom = Vector2(Defs.CAM_ZOOM, Defs.CAM_ZOOM)
	add_child(cam)
	cam.make_current()
	_build_hud()


func host_tick(dt: float) -> void:
	state.tick(dt)


func host_snapshot() -> Dictionary:
	return state.snapshot()


func host_intent(peer: int, kind: String, arg: Variant) -> void:
	state.intent(peer, kind, arg)


func apply_snapshot(d: Dictionary) -> void:
	incoming = d


## 这张卡的种类定义（调查层的在 defs.gd，经营层的在内容表）
func _def(type: String) -> Dictionary:
	return Catalog.card(type)


func _t(s: String) -> String:
	return Loc.tx(s)


## 有盖住桌面的东西（简报、战斗、档案库）时，桌面不接收输入
func _blocked() -> bool:
	return archive_view.visible or (brief_tile != null and brief_tile.visible and not brief_tile.closing)


# ---------------------------------------------------------------- HUD
# 左栏：这一课、数目、本章目标、案子。右栏：工具栏（在 main 里）、卡的说明、调试、操作说明。底部：最近发生的事。
# 盖在最上面的一层：章节简报、战斗、档案库。
# 每一栏里的字都落在同一组竖线上：第 k 条线在 k * CELL。

const CELL := UI.INNER / 4.0
const LOG_X := 418.0       # 和开局时案卷、线索板的左边线对齐，让开左边那列现金
const BRIEF_W := 520.0
const STAT_NAMES := ["已结案", "现金", "你的人", "听你的组织"]

var hud: CanvasLayer
var over: CanvasLayer
var lesson: W.Tile
var stats := {}            # 名字 -> 数字
var ops_row: Control       # 经营层的数：周期、应付、暴露、挂名
var goals_tile: W.Tile
var cases_box: VBoxContainer
var detail: W.Tile
var log_tile: W.Tile
var help_tile: W.Tile
var debug_box: W.Tile
var speed_label: W.Txt
var pause_btn: W.Btn
var help_btn: W.Btn
var result_tile: W.Tile
var result_label: W.Txt
var brief_tile: W.Tile
var archive_view: ArchiveView
var shown := {}            # 每块面板现在画的是什么，变了才重排


## x 小于 0：贴着画面右边，从右往左数
func _column(parent: Node, x: float, y: float, at_bottom := false) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.anchor_left = 1.0 if x < 0.0 else 0.0
	v.offset_left = x
	v.offset_top = y
	v.offset_right = -UI.EDGE
	v.offset_bottom = -UI.EDGE
	v.alignment = BoxContainer.ALIGNMENT_END if at_bottom else BoxContainer.ALIGNMENT_BEGIN
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", int(UI.GAP))
	parent.add_child(v)
	return v


func _tile(parent: Node, inner := UI.INNER) -> W.Tile:
	var t := W.Tile.new(inner)
	t.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(t)
	return t


## 小字在上、大字在下，左边对齐：所有面板的开头都是这个样子。
func _heading(t: W.Tile, small: String, big: String, ink := UI.WHITE, wide := UI.INNER) -> void:
	if small != "":
		t.body.add_child(W.Txt.new(small, UI.F_NOTE, false, Color(ink, UI.DIM)))
	t.body.add_child(W.Txt.new(big, UI.F_TITLE, true, ink, wide))
	_space(t)


func _space(t: W.Tile) -> void:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.body.add_child(gap)


func _text(t: W.Tile, text: String, size := UI.F_BODY, bold := false, dim := false, wide := UI.INNER) -> void:
	t.body.add_child(W.Txt.new(text, size, bold, Color(UI.WHITE, UI.DIM if dim else 1.0), wide))


## 两列：左边是名字，右边是它的说明，说明从第 col 条竖线开始。
func _pair(t: W.Tile, name_: String, desc: String, col: int, size: int) -> void:
	var row := Control.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var a := W.Txt.new(name_, size, true, UI.WHITE)
	var b := W.Txt.new(desc, size, false, Color(UI.WHITE, UI.DIM), UI.INNER - CELL * col)
	b.position.x = CELL * col
	row.add_child(a)
	row.add_child(b)
	row.custom_minimum_size = Vector2(UI.INNER, b.custom_minimum_size.y)
	t.body.add_child(row)


## 几个数：大字是数，下面一行小字是它叫什么。每个数占一格，太宽的占两格，四格一行。
func _numbers(row: Control, items: Array, keep: Dictionary = {}) -> void:
	var high := UI.F_TITLE + 8.0 + UI.F_NOTE
	var col := 0
	var line := 0
	for it in items:
		var num := W.Txt.new(str(it[1]), UI.F_TITLE, true)
		var span := mini(4, ceili((num.custom_minimum_size.x + 4.0) / CELL))
		if col + span > 4:
			col = 0
			line += 1
		num.position = Vector2(CELL * col, (high + UI.GAP) * line)
		var cap := W.Txt.new(it[0], UI.F_NOTE, false, Color(UI.WHITE, UI.DIM))
		cap.position = num.position + Vector2(0, UI.F_TITLE + 8)
		row.add_child(num)
		row.add_child(cap)
		keep[it[0]] = num
		col += span
	row.custom_minimum_size = Vector2(UI.INNER, high + (high + UI.GAP) * line)


func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)

	var left := _column(hud, UI.EDGE, UI.EDGE)
	lesson = _tile(left)
	lesson.body.add_theme_constant_override("separation", 12)      # 一条一段，段距要明显大过行距
	var st := _tile(left)
	var row := Control.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st.body.add_child(row)
	var named := {}
	_numbers(row, STAT_NAMES.map(func(n): return [_t(n), 0]), named)
	for n in STAT_NAMES:
		stats[n] = named[_t(n)]
	ops_row = Control.new()
	ops_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ops_row.visible = false
	st.body.add_child(ops_row)
	st.reveal(UI.T_STAGGER * 2)
	goals_tile = _tile(left)
	goals_tile.visible = false
	cases_box = VBoxContainer.new()
	cases_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cases_box.add_theme_constant_override("separation", int(UI.GAP))
	left.add_child(cases_box)

	var right_x := -UI.EDGE - UI.COL
	detail = _tile(_column(hud, right_x, UI.EDGE + UI.BAR_H + UI.GAP))
	_text(detail, _t("鼠标停在卡上，这里写它是什么。"), UI.F_BODY, false, true)
	detail.reveal(UI.T_STAGGER * 4)

	var low := _column(hud, right_x, UI.EDGE, true)
	_build_debug(low)
	help_tile = _tile(low)
	for h in Defs.HELP:
		_pair(help_tile, _t(h[0]), _t(h[1]), 2, UI.F_NOTE)
	if snap.get("solved", 0) > 0:
		help_tile.visible = false
	else:
		help_tile.reveal(UI.T_STAGGER * 6)

	log_tile = _tile(_column(hud, LOG_X, UI.EDGE, true), 0.0)
	log_tile.visible = false

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(center)
	result_tile = _tile(center)
	result_label = W.Txt.new("", UI.F_NOTE, false, Color(UI.WHITE, UI.DIM))
	result_tile.body.add_child(result_label)
	result_tile.body.add_child(W.Txt.new(_t("这个世界查清了"), UI.F_TITLE, true))
	_space(result_tile)
	var again := W.Btn.new(_t("换一个世界"), func(): main.send("restart"))
	again.primary = true
	again.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	result_tile.body.add_child(again)
	result_tile.visible = false

	# 盖在工具栏上面的一层
	over = CanvasLayer.new()
	over.layer = 11
	add_child(over)
	var mid := CenterContainer.new()
	mid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.add_child(mid)
	brief_tile = _tile(mid, BRIEF_W)
	brief_tile.visible = false
	archive_view = ArchiveView.new()
	over.add_child(archive_view)

	# 工具栏在 main 里，这个场景的按钮排在最前面
	pause_btn = W.Btn.new(_t("暂停"), func(): main.send("pause"))
	help_btn = W.Btn.new(_t("操作"), _toggle_help)
	main.add_tools([pause_btn, help_btn])


## 调试面板（F1）：改时间。只发 debug 意图，规则都在主机上。
func _build_debug(parent: Node) -> void:
	debug_box = _tile(parent)
	speed_label = W.Txt.new("", UI.F_NOTE, false, Color(UI.WHITE, UI.DIM))
	debug_box.body.add_child(speed_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(UI.PAD))
	debug_box.body.add_child(row)
	for sp in [1, 3, 10]:
		row.add_child(W.Btn.new("×%d" % sp, func(): main.send("debug", ["speed", sp])))
	row.add_child(W.Btn.new(_t("调查立刻完成"), func(): main.send("debug", ["finish", 0])))
	debug_box.visible = false


func toggle_debug() -> void:
	_toggle(debug_box)


func _toggle_help() -> void:
	_toggle(help_tile)


func _toggle(t: W.Tile) -> void:
	if t.visible and not t.closing:
		t.dismiss()
		Snd.play("close")
	else:
		t.reveal()
		Snd.play("open")


## 内容和上次画的不一样才返回 true。
func _changed(key: String, value: Variant) -> bool:
	if shown.has(key) and shown[key] == value:
		return false
	shown[key] = value
	return true


func _update_hud() -> void:
	if snap.is_empty():
		return
	var camp: Dictionary = snap.get("camp", {})
	if _changed("lesson", [snap.guide.title, snap.guide.text]):
		var title: String = _t(snap.guide.title)
		var parts: PackedStringArray = title.split("　", true, 1)
		lesson.clear()
		_heading(lesson, parts[0] if parts.size() > 1 else "", parts[parts.size() - 1])
		for line in snap.guide.text:
			lesson.body.add_child(W.Txt.new(_t(line), UI.F_BODY, false, UI.WHITE, UI.INNER))
		lesson.reveal()
	if snap.solved > 0 and _changed("help_done", true) and help_tile.visible:
		help_tile.dismiss()      # 第一课过了，把桌面让出来；想看再点「操作」

	for pair in [["已结案", snap.solved], ["现金", snap.cash], ["你的人", snap.allies], ["听你的组织", snap.owned]]:
		if _changed(pair[0], pair[1]):
			stats[pair[0]].count_to(pair[1])
	_update_ops(camp)

	if _changed("cases", snap.cases.map(func(c): return [c[0], c[1]])):
		for c in cases_box.get_children():
			cases_box.remove_child(c)
			c.queue_free()
		var i := 0
		for c in snap.cases:
			var ink := UI.BLACK if c[1] else UI.WHITE
			var t := _tile(cases_box)
			t.bg = UI.YELLOW if c[1] else UI.TILE
			t.body.add_child(W.Txt.new(_t("答案出现了：把黄色的卡叠到案卷上" if c[1] else "还在查"), UI.F_NOTE, c[1], ink if c[1] else Color(ink, UI.DIM)))
			t.body.add_child(W.Txt.new(_t(c[0]), UI.F_HEAD, true, ink, UI.INNER))
			t.reveal(UI.T_STAGGER * (3 + i))
			i += 1

	if _changed("paused", snap.paused):
		pause_btn.text = _t("继续" if snap.paused else "暂停")
		pause_btn.primary = snap.paused
	speed_label.text = _t("时间 ×%d" % int(snap.ts))

	var recent: Array = snap.log.slice(-3)
	recent.reverse()
	if _changed("log", recent) and not recent.is_empty():
		var old: bool = log_tile.visible
		log_tile.clear()
		for i in recent.size():
			log_tile.body.add_child(W.Txt.new(_t(recent[i]), UI.F_HEAD if i == 0 else UI.F_NOTE, i == 0,
				UI.WHITE if i == 0 else Color(UI.WHITE, UI.DIM)))
		if old:
			log_tile.refresh()
			log_tile.flash()
		else:
			log_tile.reveal(UI.T_STAGGER * 5)

	_update_detail()

	if _changed("done", snap.done):
		if snap.done:
			result_label.text = _t("一共结了 %d 个案子" % snap.solved)
			result_tile.reveal()
		elif result_tile.visible:
			result_tile.dismiss()

	archive_view.apply(snap.get("arch", {}).get("seen", []))


## 经营层的数、本章目标、章节简报。没有经营层（--ops=off）时什么都不画。
func _update_ops(camp: Dictionary) -> void:
	if camp.is_empty():
		return
	var eco: Dictionary = snap.get("eco", {})
	var threat: Dictionary = snap.get("threat", {})
	var items: Array = []
	if eco.get("upkeep", false):
		items.append([Loc.t("ui.due"), eco.due])
	if not threat.is_empty():
		items.append([Loc.t("ui.heat"), int(threat.heat * 100.0)])
		if threat.has("law"):
			items.append([Loc.t("ui.law"), int(threat.law * 100.0)])
	if not eco.get("covers", []).is_empty():
		items.append([Loc.t("ui.covers"), "%d/%d" % eco.covers])
	if snap.has("cap"):          # 上限：库存和人手
		items.append([Loc.t("ui.store"), "%d/%d" % snap.cap.store])
		items.append([Loc.t("ui.crew"), "%d/%d" % snap.cap.crew])
	if eco.get("upkeep", false):          # 最宽的一个数放最后，不压到别的
		items.append([Loc.t("ui.cycle"), Loc.t("ui.secs", [int(eco.get("left", 0))])])
	if _changed("ops", items):
		for c in ops_row.get_children():
			ops_row.remove_child(c)
			c.queue_free()
		ops_row.visible = not items.is_empty()
		_numbers(ops_row, items)

	var goals: Array = camp.get("goals", [])
	if _changed("goals", [camp.chapter, goals, camp.ended]):
		var first: bool = _changed("goals_of", camp.chapter)
		goals_tile.clear()
		goals_tile.visible = camp.ord > 0 and not (goals.is_empty() and not camp.ended)
		var head := Control.new()          # 小字一行；档案库的入口在同一行的第三条竖线上
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.custom_minimum_size = Vector2(UI.INNER, UI.F_BODY + 4.0)
		var cap := W.Txt.new(Loc.t("ui.goals"), UI.F_NOTE, false, Color(UI.WHITE, UI.DIM))
		cap.position.y = 3.0
		head.add_child(cap)
		var arch := W.Btn.new(Loc.t("ui.archive"), func(): archive_view.toggle())
		arch.position.x = CELL * 3
		head.add_child(arch)
		goals_tile.body.add_child(head)
		if camp.ended:
			_text(goals_tile, Loc.t("ui.ended"), UI.F_BODY)
		for gl in goals:
			var met: bool = gl[1] >= gl[2]
			var row := Control.new()
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var a := W.Txt.new("%d/%d" % [mini(gl[1], gl[2]), gl[2]], UI.F_BODY, true, Color(UI.WHITE, UI.DIM if met else 1.0))
			var b := W.Txt.new(_t(gl[0]), UI.F_BODY, false, Color(UI.WHITE, UI.DIM if met else 1.0), UI.INNER - CELL)
			b.position.x = CELL
			row.add_child(a)
			row.add_child(b)
			row.custom_minimum_size = Vector2(UI.INNER, b.custom_minimum_size.y)
			goals_tile.body.add_child(row)
		if goals_tile.visible:
			if first:
				goals_tile.reveal()
			else:
				goals_tile.refresh()

	if _changed("brief", camp.brief):
		if camp.brief == "":
			if brief_tile.visible:
				brief_tile.dismiss()
		else:
			brief_tile.clear()
			var title: PackedStringArray = Loc.t("chapter.%s.title" % camp.brief).split("　", true, 1)
			_heading(brief_tile, title[0] if title.size() > 1 else Loc.t("ui.briefing"), title[title.size() - 1], UI.WHITE, BRIEF_W)
			for para in Loc.t("chapter.%s.brief" % camp.brief).split("\n", false):
				_text(brief_tile, para, UI.F_BODY, false, false, BRIEF_W)
			_space(brief_tile)
			var go := W.Btn.new(Loc.t("ui.restart" if camp.get("over", false) else "ui.continue"), func(): main.send("brief_ok"))
			go.primary = true
			go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			brief_tile.body.add_child(go)
			brief_tile.reveal()


## 卡上的说明：一行一条消息，译完以后一条里还可能有几行。
func _note_lines(note: String) -> Array:
	var out: Array = []
	for raw in note.split("\n"):
		out.append_array(_t(raw).split("\n"))
	return out


func _kind_name(kind: String) -> String:
	return Loc.t("kind.%s.name" % kind) if Loc.has("kind.%s.name" % kind) else _t(Defs.KIND_NAMES.get(kind, ""))


func _kind_help(kind: String) -> String:
	return Loc.t("kind.%s.help" % kind) if Loc.has("kind.%s.help" % kind) else _t(Defs.KIND_HELP.get(kind, ""))


func _update_detail() -> void:
	if focus.is_empty() or not card_data.has(focus.cid):
		return
	var c: Array = card_data[focus.cid][0]
	var e: Dictionary = ex.get(c[0], {})
	var last: int = shown.get("detail", [-1])[0]
	if not _changed("detail", [c[0], c[1], c[5], c[6], c[7].map(func(r): return [r[2], r[4]]), e.get("agent", {}), e.get("jobs", []),
			e.get("sortie", {}), e.get("use", ""), e.get("state", ""), _marked_by(c[0]), Loc.lang]):
		return
	var kind: String = _def(c[1]).kind
	detail.clear()
	_heading(detail, _kind_name(kind), _t(c[6]))
	detail.body.get_child(0).color = UI.kind(kind)      # 类名用这一类的颜色，和卡顶上那一条对得上
	# 从上到下：现在怎么样、有什么用、怎么用、能做的事；风味文字单独放在最底下，不和用法混在一起
	var now: String = e.get("state", c[5])
	if now != "":
		_text(detail, " · ".join(_note_lines(now)), UI.F_BODY, true)
	for name_ in _marked_by(c[0]):
		_pair(detail, Loc.t("ui.marked"), _t(name_), 2, UI.F_BODY)
	if e.has("agent"):
		_detail_agent(e.agent)
		_detail_carry(c[4])
	if e.has("sortie"):
		_detail_sortie(e.sortie)
	var of: String = e.get("of", c[1])
	_detail_effects(of)
	var use: String = e.get("use", Catalog.usage(c[1]))
	_space(detail)
	_text(detail, Loc.t("ui.use"), UI.F_NOTE, false, true)
	for para in _t(use if use != "" else _kind_help(kind)).split("\n", false):
		_text(detail, para)
	if e.has("life"):          # 这张卡能待多久：消耗品、次数、限时、唯一、耐用
		_text(detail, Loc.t("life." + e.life), UI.F_NOTE, false, true)
	if not e.get("jobs", []).is_empty():
		_space(detail)
	for job in e.get("jobs", []):       # 这个场所能做的事：要什么、得什么、多久。名字和它的一行贴紧，做法多的场所也放得下
		var one := VBoxContainer.new()
		one.mouse_filter = Control.MOUSE_FILTER_IGNORE
		one.add_theme_constant_override("separation", 3)
		one.add_child(W.Txt.new(_t(job[0]), UI.F_BODY, true, UI.WHITE, UI.INNER))
		var line: String = _t(job[1]).replace("\n+ ", " + ").replace("\n", " ")
		if line != "":
			line = Loc.t("ui.needs") + " " + line
		if _t(job[2]) != "":
			line += ("　" if line != "" else "") + Loc.t("ui.gives") + " " + _t(job[2])
		if job[3] > 0.0:
			line += "　" + Loc.t("ui.secs", [int(job[3])])
		one.add_child(W.Txt.new(line, UI.F_NOTE, false, Color(UI.WHITE, UI.DIM), UI.INNER))
		detail.body.add_child(one)
	if int(e.get("unknown", 0)) > 0:      # 还有没试出来的做法：只说有几种，不说是什么
		_space(detail)
		_text(detail, Loc.t("ui.unknown_jobs", [int(e.unknown)]), UI.F_NOTE, false, true)
	if not c[7].is_empty():
		_space(detail)
	for row in c[7]:
		_pair(detail, _t(row[1]), _t({"q": "还不知道，可以查", "dark": "被掩盖，从这一头查不到", "known": "已查明",
			"have": "以前查到过，点一下小牌摆出来", "lock": row[4]}[row[2]]), 1, UI.F_BODY)
	if e.has("fl"):
		_space(detail)
		_text(detail, Loc.t("ui.flavor"), UI.F_NOTE, false, true)
		_text(detail, _t(e.fl), UI.F_NOTE, false, true)
	if c[0] != last:
		detail.refresh()


## 哪些行动正盯着这张卡（它们的名字）
func _marked_by(cid: int) -> Array:
	return snap.links.filter(func(l): return l[4] == "aim" and l[2] == cid and card_data.has(l[1])).map(func(l): return card_data[l[1]][0][6])


## 这种卡加什么、占哪一栏、要先会什么。数都从内容表来（catalog.gd 的 effects）。
func _detail_effects(type: String) -> void:
	var fx: Array = Catalog.effects(type)
	var terms: Array = Catalog.terms(type)
	if fx.is_empty() and terms.is_empty():
		return
	_space(detail)
	var use: Dictionary = Catalog.card(type).get("use", {})
	var when: String = Loc.t("fx.on.use_time", [int(use.time)]) if use.has("time") else Loc.t("fx.on.use" if not use.is_empty() else "fx.on." + _def(type).kind)
	_text(detail, when, UI.F_NOTE, false, true)
	var plain: Array = []      # 不用解释的几项接成一段
	for f in fx:
		var what: String = (_t(f[1]) + " " + f[2]).strip_edges()
		if f[3] == "":
			plain.append(what)
		else:
			_pair(detail, what, _t(f[3]), 2, UI.F_BODY)
	if not plain.is_empty():
		_text(detail, "　".join(plain), UI.F_BODY, true)
	for t in terms:
		_pair(detail, _t(t[0]), _t(t[1]), 2, UI.F_BODY)


## 特工身上带的东西，各加什么
func _detail_carry(inside: Array) -> void:
	if inside.is_empty():
		return
	_space(detail)
	_text(detail, Loc.t("ui.carry"), UI.F_NOTE, false, true)
	for type in inside:
		var parts: Array = Catalog.effects(type).map(func(f): return (_t(f[1]) + " " + f[2]).strip_edges())
		_pair(detail, _t(_def(type).name), "　".join(parts), 2, UI.F_NOTE)


## 特工的档案：出身和特质、等级、七项属性、会的方法、能带多少东西。
func _detail_agent(a: Dictionary) -> void:
	_space(detail)
	_pair(detail, Loc.t("ui.bg"), Loc.t("bg.%s.name" % a.bg), 2, UI.F_BODY)
	var who: Dictionary = a.get("who", {})
	_pair(detail, Loc.t("ui.passport"), Loc.t("ui.no_passport") if who.is_empty() else "%s　%s" % [_t(who.name), _t(who.from)], 2, UI.F_BODY)
	for tr in a.traits:
		_pair(detail, Loc.t("trait.%s.name" % tr), Loc.t("trait.%s.desc" % tr), 2, UI.F_NOTE)
	_space(detail)
	_text(detail, Loc.t("ui.level", [a.lvl, a.xp, a.next]) if a.next >= 0 else Loc.t("ui.level_max", [a.lvl]), UI.F_NOTE)
	var good: Array = []
	for at in a.attrs:
		good.append("%s %d" % [Loc.t("skill." + at), a.attrs[at]])
	_text(detail, "　".join(good), UI.F_NOTE, false, true)
	var names: Array = []
	for mid in a.methods:
		names.append(Loc.t("method.%s.name" % mid))
	if not names.is_empty():
		_text(detail, Loc.t("ui.methods") + "　" + "　".join(names), UI.F_NOTE, false, true)
	_text(detail, Loc.t("ui.slots", [a.slots.gear[0], a.slots.gear[1], a.slots.pack[0], a.slots.pack[1]]), UI.F_NOTE)
	_text(detail, Loc.t("ui.cover_salary", [a.covers, a.salary]), UI.F_NOTE)


func _detail_sortie(s: Dictionary) -> void:
	_space(detail)
	var foes := {}
	for id in s.crew:
		foes[Loc.t("enemy.%s.name" % id)] = true
	if s.who != "":
		_pair(detail, Loc.t("ui.sortie"), _t(s.who), 2, UI.F_BODY)
	_pair(detail, "%s %d" % [Loc.t("ui.force_theirs"), s.theirs], "　".join(foes.keys()), 2, UI.F_BODY)
	if s.has("path"):          # 对方的调查：一条线，查到哪了
		var line: Array = []
		for i in s.path.size():
			line.append(("✓ " if i < s.at else "") + _t(s.path[i]))
		_pair(detail, Loc.t("ui.trace"), " → ".join(line), 2, UI.F_BODY)
	else:
		_pair(detail, "%s %d" % [Loc.t("ui.force_ours"), s.ours],
			Loc.t("band." + s.band) if s.band != "" else Loc.t("ui.nobody" if s.kind == "defend" else "ui.nobody_go"), 2, UI.F_BODY)
	if s.has("loss"):
		_pair(detail, Loc.t("ui.loss"), _t(s.loss), 2, UI.F_BODY)


# ---------------------------------------------------------------- 每帧

func _process(delta: float) -> void:
	clock += delta
	if not incoming.is_empty():
		snap = incoming
		ex = snap.get("ex", {})
		incoming = {}
	_update_hud()
	if snap.is_empty():
		return
	var wp := _mouse_world()
	if snap.t < last_t:      # 换了一个世界：编号从头来过，上一局的东西不接着动
		for m in [disp, card_at, card_data, looks, born, slip, rest, seat, lift, pop, flips, ghosts, anims]:
			m.clear()
		was_links = []
		was_boards = {}
		fx_seen = -1
	last_t = snap.t

	# 一次性效果（先处理，飞出来的卡要从那张卡的位置出发）
	var fly_from := {}        # 牌摞的位置 -> 从哪儿飞来
	var out_from := {}        # cid -> 从哪张卡里出来
	var into := {}            # cid -> 收进哪张卡
	for f in snap.fx:
		if f[0] > fx_seen:
			if fx_seen >= 0:
				if f[1] == "fly":
					fly_from[f[3]] = f[2]
				elif f[1] == "in" or f[1] == "out":
					for id in f[4].split(","):
						(into if f[1] == "in" else out_from)[int(id)] = f[2]
				elif f[1] == "pan":          # 桌面别处出了要看的事：镜头过去
					pan_to = f[2]
				else:
					anims.append({"kind": f[1], "a": f[2], "b": f[3], "type": f[4], "t": 0.0})
			fx_seen = f[0]
	if fx_seen < 0:
		fx_seen = 0
	for a in anims:
		a.t += delta
	anims = anims.filter(func(a): return a.t < 0.35)

	if pan_to != null:
		if panning or not g.is_empty():
			pan_to = null
		else:
			cam.position = cam.position.lerp(pan_to, 1.0 - exp(-delta * 6.0))
			if cam.position.distance_to(pan_to) < 2.0:
				pan_to = null

	var seen := {}
	for s in snap.stacks:
		var target := Vector2(s.x, s.y)
		var sid: int = s.i
		seen[sid] = true
		if not disp.has(sid):
			disp[sid] = target
		elif s.h == main.my_id() and not g.is_empty() and g.kind == "drag":
			disp[sid] = wp - g.off      # 松手以后从手里的位置接着走
		else:
			disp[sid] = disp[sid].lerp(target, minf(1.0, delta * 25.0))
	for sid in disp.keys():
		if not seen.has(sid):
			disp.erase(sid)
	was = card_data.duplicate()
	was_at = card_at.duplicate()
	card_at.clear()
	card_type.clear()
	card_data.clear()
	for s in snap.stacks:
		var p := _pos(s)
		for i in s.c.size():
			var cid: int = s.c[i][0]
			var home := p + Vector2(0, i * Defs.STRIP)
			if not was_at.has(cid):
				if out_from.has(cid) or fly_from.has(Vector2(s.x, s.y)):
					slip[cid] = out_from.get(cid, fly_from.get(Vector2(s.x, s.y))) - home
					pop[cid] = true
			_settle(cid, home, s, i, delta)
			card_at[cid] = home + slip.get(cid, Vector2.ZERO)
			card_type[cid] = s.c[i][1]
			card_data[cid] = [s.c[i], s.w, i == s.c.size() - 1]
	if not sel.is_empty():
		sel.sids = sel.sids.filter(func(sid): return seen.has(sid))
	_track_changes()
	_track_gone(into)
	ghosts = ghosts.filter(func(d): return clock - d.t < d.len)
	ears.hear(into)
	was_links = snap.links
	was_boards = snap.boards

	# 说明面板跟着鼠标下的卡走；鼠标移开后保留最后一张
	if g.is_empty():
		var hit := _hit(wp)
		if not hit.is_empty() and (focus.is_empty() or focus.cid != hit.cid):
			focus = {"cid": hit.cid, "type": hit.type}
			born["focus"] = clock

	if not g.is_empty():
		move_acc += delta
		if move_acc >= 1.0 / 30.0:
			move_acc = 0.0
			if g.kind == "drag":
				main.send("move", wp - g.off)
			elif g.kind == "ball":
				main.send("bmove", wp - g.off)
	cur_acc += delta
	if cur_acc >= 1.0 / 15.0:
		cur_acc = 0.0
		main.send("cursor", wp)
	queue_redraw()


## 一张卡这一帧离自己的位置差多少、抬起来多少。
func _settle(cid: int, home: Vector2, s: Dictionary, i: int, delta: float) -> void:
	var now := [s.i, i]
	var held: bool = s.h != 0
	if was_at.has(cid) and seat.has(cid):
		if seat[cid] != now:      # 换了一摞，或者上面少了一张：从原来的地方滑过去
			slip[cid] = was_at[cid] - home
			if seat[cid][0] == s.i and i < seat[cid][1]:      # 上面有卡没了：等它退完再补位
				rest[cid] = clock + UI.T_GONE * 0.7
			if not held and seat[cid][0] != s.i and i > 0 and lift.get(cid, 0.0) > 0.5 and not anims.any(func(a): return a.kind == "land" and a.a == s.i):
				anims.append({"kind": "land", "a": s.i, "b": i, "type": "", "t": 0.0})
		elif held and i > 0:      # 拖着一摞走：越靠下的越跟不上
			var move: Vector2 = home + slip.get(cid, Vector2.ZERO) - was_at[cid]
			slip[cid] = (slip.get(cid, Vector2.ZERO) - move * minf(0.2 * i, 0.8)).limit_length(7.0 * i)
	seat[cid] = now
	if slip.has(cid) and clock >= maxf(born.get(cid, 0.0), rest.get(cid, 0.0)):
		slip[cid] *= exp(-delta * (13.0 if pop.has(cid) else 25.0))
		if slip[cid].length() < 0.5:
			slip.erase(cid)
			rest.erase(cid)
	lift[cid] = lerpf(lift.get(cid, 0.0), 1.0 if held else 0.0, 1.0 - exp(-delta * 28.0))
	if lift[cid] < 0.01:
		lift.erase(cid)


## 上一帧还在、这一帧没了的东西：收进别处的缩过去，没了的合上，线和线索板退回去。
func _track_gone(into: Dictionary) -> void:
	var n := 0
	for cid in was:
		if card_data.has(cid):
			continue
		var d := {"kind": "gone", "t": clock + minf(n * UI.T_STAGGER, 0.3), "len": UI.T_GONE, "c": was[cid][0], "at": was_at[cid], "last": was[cid][2]}
		if into.has(cid):
			d.kind = "in"
			d.len = UI.T_FOLD
			d.to = into[cid]
		ghosts.append(d)
		n += 1
		for m in [slip, rest, seat, lift, pop, flips]:
			m.erase(cid)
	var ids := {}
	for l in snap.links:
		ids[l[0]] = true
	for l in was_links:
		if not ids.has(l[0]) and was_at.has(l[1]) and was_at.has(l[2]):
			ghosts.append({"kind": "line", "t": clock, "len": UI.T_OUT, "yellow": l[4] == "ans",
				"pts": _curve(l, true, was_at) if l[4] != "run" else PackedVector2Array([was_at[l[1]] + CARD * 0.5, was_at[l[2]] + CARD * 0.5])})
	for id in was_boards:
		if not snap.boards.has(id):
			ghosts.append({"kind": "board", "t": clock, "len": UI.T_FOLD, "rect": was_boards[id]})


## 退到第几成了：0 = 刚开始，1 = 没了
func _gone(d: Dictionary) -> float:
	return clampf((clock - d.t) / d.len, 0.0, 1.0)


## 记下谁刚出现、谁刚变了样，绘制时据此播动效。
func _track_changes() -> void:
	var now := {}
	var fresh := 0
	for cid in card_data:
		var c: Array = card_data[cid][0]
		now[cid] = 0
		now["m%d" % cid] = [c[1], c[8]]
		for row in c[7]:
			now["%d:%s" % [cid, row[0]]] = row[2]
		for row in c[9][2]:
			for it in row:
				now["i%d:%s" % [cid, it[0]]] = "" if TICKING.has(it[0]) else str(it[1])
		for k in c[4].size():
			now["g%d:%d" % [cid, k]] = c[4][k]
	for l in snap.links:
		now["l%d" % l[0]] = l[4] if l[4] != "aim" else l[4] + l[5]      # 行动换了一级：线重新拉一遍
	for id in snap.boards:
		now["b%d" % id] = 0
	for key in now:
		if not looks.has(key):
			if key is int or key.begins_with("l") or key.begins_with("b"):
				born[key] = clock + minf(fresh * UI.T_STAGGER, 0.4)      # 一起出现的，一张接一张
				fresh += 1
			elif (key.begins_with("i") or key.begins_with("g")) and looks.has(int(key.substr(1))):
				born[key] = clock      # 本来就在桌上的卡，多了一项
		elif looks[key] != now[key]:
			born[key] = clock
			if key is String and key.begins_with("m") and (looks[key][0] != now[key][0] or now[key][1] == 2):
				var cid := int(key.substr(1))      # 换了种类，或者成了你的人：翻面
				if was.has(cid):
					flips[cid] = [clock, was[cid][0]]
	for key in looks:
		if not now.has(key):
			born.erase(key)
	looks = now


func _pos(s: Dictionary) -> Vector2:
	if not g.is_empty() and g.kind == "drag":
		if s.h == main.my_id():
			return _mouse_world() - g.off
		if g.group.has(s.i):
			return disp.get(s.i, Vector2(s.x, s.y)) + (_mouse_world() - g.off - g.origin)
	return disp.get(s.i, Vector2(s.x, s.y))


func _center(cid: int) -> Vector2:
	return card_at[cid] + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5


func _ordered() -> Array:
	var arr: Array = snap.stacks.duplicate()
	arr.sort_custom(func(a, b):
		if (a.h != 0) != (b.h != 0):
			return a.h == 0
		return a.y < b.y if a.y != b.y else a.i < b.i)
	return arr


## 空闲的自己人右上角有图钉：从这里拉线出去 = 派他去查。
func _has_pin(cid: int, type: String, _card_pos: Vector2) -> bool:
	if type != "agent" or ex.get(cid, {}).get("busy", false):
		return false
	for l in snap.links:
		if l[4] == "run" and l[1] == cid:
			return false
	return true


## 卡底第 k 张小牌的位置
func _chip_rect(card_pos: Vector2, k: int) -> Rect2:
	return Rect2(card_pos.x + CPAD + k * (CHIP.x + 2), card_pos.y + Defs.CARD_H - CHIP.y - CPAD, CHIP.x, CHIP.y)


## 拉线时松手在 wp：会查哪张卡的哪个问号。[cid, 问号]；这里查不了则 []。
func _yarn_target(wp: Vector2) -> Array:
	var hit := _hit(wp)
	if hit.is_empty() or not card_data.has(hit.cid):
		return []
	var c: Array = card_data[hit.cid][0]
	if c[1] == "slot":
		return [hit.cid, ""]
	var first := ""
	var slow := ""
	for k in c[7].size():
		var row: Array = c[7][k]
		if not ["q", "lock"].has(row[2]) or row[3] >= 0.0:
			continue
		if hit.last and _chip_rect(hit.pos, k).has_point(wp):
			return [hit.cid, row[0]]
		if first == "" and row[2] == "q":
			first = row[0]
		if slow == "" and row[2] == "lock":
			slow = row[0]
	if first == "":
		first = slow     # 只剩锁着的：蹲守
	return [] if first == "" else [hit.cid, first]


## 卡底第 k 张收在里面的卡，一共 n 张。太多就挤一挤，不伸到卡外面。
func _badge_rect(card_pos: Vector2, k: int, n: int) -> Rect2:
	return Rect2(card_pos.x + CPAD + k * minf(BADGE + 2, (ROOM - BADGE) / maxi(1, n - 1)), card_pos.y + Defs.CARD_H - BADGE - CPAD, BADGE, BADGE)


## 小项一共排几行、每行有什么。卡底有收在里面的卡（inside 张）或小牌（chips 张）时，只排到它们上面为止；
## 排不下就把最后两行并成一行。
static func lines(rows: Array, inside: int, chips: int) -> Array:
	var low := Defs.CARD_H - CPAD - (CHIP.y if chips > 0 else (BADGE if inside > 0 else 0.0))
	var most := maxi(1, floori((low - ITEM_Y - ITEM) / ITEM_H) + 1)
	var out := rows.duplicate()
	while out.size() > most:
		var tail: Array = out.pop_back()
		out[-1] = out[-1] + tail
	return out


func _stack_rect(s: Dictionary) -> Rect2:
	return Rect2(_pos(s), Vector2(Defs.CARD_W, Defs.CARD_H + Defs.STRIP * (s.c.size() - 1)))


## 从第 from 张往下，这些卡现在画出来占的框（滑动和拖动时比 _stack_rect 准）
func _shown_rect(s: Dictionary, from := 0) -> Rect2:
	var r := Rect2(card_at[s.c[from][0]], CARD)
	for i in range(from + 1, s.c.size()):
		r = r.merge(Rect2(card_at[s.c[i][0]], CARD))
	return r


## 框选菜单的第 k 项（画在框的右上角外侧）
func _menu_rect(k: int) -> Rect2:
	var r: Rect2 = sel.rect
	return Rect2(Vector2(r.end.x + 8, r.position.y + k * (MENU_ITEM.y + 4)), MENU_ITEM)


# ---------------------------------------------------------------- 输入

func _hit(wp: Vector2) -> Dictionary:
	var arr := _ordered()
	for k in range(arr.size() - 1, -1, -1):
		var s: Dictionary = arr[k]
		var p := _pos(s)
		var n: int = s.c.size()
		for i in range(n - 1, -1, -1):
			var cp := p + Vector2(0, i * Defs.STRIP)
			if Rect2(cp, Vector2(Defs.CARD_W, Defs.CARD_H)).has_point(wp):
				return {"cid": s.c[i][0], "type": s.c[i][1], "pos": cp, "inside": s.c[i][4],
					"last": i == n - 1, "sid": s.i, "idx": i}
	return {}


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press()
			else:
				_release()
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			panning = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(1.1)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0 / 1.1)
	elif event is InputEventMouseMotion:
		if panning:
			cam.position -= event.relative / cam.zoom.x
		if not g.is_empty() and g.kind == "pack" and g.press.distance_to(_mouse_world()) > CLICK_SLOP:
			# 按住拖开：其实是想搬走卡包
			_start_drag(g.hit, g.press)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			main.send("pause")
		elif event.keycode == KEY_H:
			_toggle_help()
		elif event.keycode == KEY_F1:
			toggle_debug()
		elif event.keycode == KEY_DELETE and debug_box.visible:
			var hit := _hit(_mouse_world())
			if not hit.is_empty():
				main.send("debug", ["kill", hit.cid])


func _zoom(f: float) -> void:
	var z := clampf(cam.zoom.x * f, 0.4, 2.0)
	cam.zoom = Vector2(z, z)


## 开始拖一张卡。它所在的牌摞在框选里、且拿的是整摞时，框选的其他牌摞跟着一起走。
func _start_drag(hit: Dictionary, wp: Vector2) -> void:
	var group: Array = []
	if not sel.is_empty() and hit.idx == 0 and sel.sids.has(hit.sid):
		group = sel.sids.filter(func(sid): return sid != hit.sid)
	else:
		sel = {}
	g = {"kind": "drag", "off": wp - hit.pos, "origin": hit.pos, "group": group}
	main.send("take", hit.cid)


func _press() -> void:
	if snap.is_empty() or snap.result != "" or _blocked():
		return
	var wp := _mouse_world()
	# 弹球
	for i in snap.balls.size():
		var b: Array = snap.balls[i]
		var bp := Vector2(b[0], b[1])
		if b[2]:
			continue
		if b[3] == 0 and (bp + HANDLE_OFF).distance_to(wp) <= HANDLE_R + 4.0:
			g = {"kind": "aim", "id": i, "press": wp}
			main.send("baim", i)
			return
		if bp.distance_to(wp) <= BALL_R:
			g = {"kind": "ball", "id": i, "off": wp - bp}
			main.send("bgrab", i)
			return
	# 框选菜单
	if not sel.is_empty():
		for k in SEL_MENU.size():
			if _menu_rect(k).has_point(wp):
				_menu_pick(SEL_MENU[k][0])
				return
	# 毛线中间的结：点一下剪断
	for l in snap.links:
		if card_at.has(l[1]) and card_at.has(l[2]):
			if l[4] == "run" and ((_center(l[1]) + _center(l[2])) * 0.5).distance_to(wp) <= KNOT_R:
				main.send("unlink", l[0])
				return
	var hit := _hit(wp)
	if not hit.is_empty():
		if Defs.is_enemy(hit.type):
			return
		var cp: Vector2 = hit.pos
		if _has_pin(hit.cid, hit.type, cp) and (cp + PIN_OFF).distance_to(wp) <= PIN_R + 4.0:
			g = {"kind": "yarn", "a": hit.cid}
			return
		if hit.last and card_data.has(hit.cid):
			# 「…」小牌：以前查到过的事，点一下摆出来
			var rows: Array = card_data[hit.cid][0][7]
			for k in rows.size():
				if rows[k][2] == "have" and _chip_rect(cp, k).has_point(wp):
					main.send("show", [hit.cid, rows[k][0]])
					return
		if hit.last:
			for k in hit.inside.size():
				if _badge_rect(cp, k, hit.inside.size()).has_point(wp):
					main.send("eject", [hit.cid, k])
					sel = {}
					g = {"kind": "drag", "off": wp - cp, "origin": cp, "group": []}
					return
		if Defs.is_pack(hit.type):
			g = {"kind": "pack", "hit": hit, "press": wp}
			return
		_start_drag(hit, wp)
		# 能打开的卡：按下后没怎么动就松手 = 点一下
		if _def(hit.type).get("open", false):
			g.click = hit.cid
			g.press = wp
		return
	sel = {}
	g = {"kind": "region", "a": wp}


func _menu_pick(_what: String) -> void:
	sel = {}


func _release() -> void:
	if g.is_empty():
		return
	var wp := _mouse_world()
	match g.kind:
		"drag":
			main.send("move", wp - g.off)
			if g.has("click") and g.press.distance_to(wp) <= CLICK_SLOP:
				main.send("move", g.origin)
				main.send("drop")
				main.send("open", g.click)
			elif g.group.is_empty():
				main.send("drop")
			else:
				# 整组只挪位置，不触发叠放和买卖
				var delta: Vector2 = wp - g.off - g.origin
				main.send("gdrop", [g.group, delta])
				for sid in g.group:
					if disp.has(sid):
						disp[sid] += delta
				var moved: Rect2 = sel.rect
				moved.position += delta
				sel.rect = moved
		"pack":
			main.send("open", g.hit.cid)
		"ball":
			main.send("bmove", wp - g.off)
			main.send("bdrop")
		"aim":
			main.send("blaunch", [g.id, g.press - wp])
		"yarn":
			var t := _yarn_target(wp)
			if not t.is_empty() and t[0] != g.a:
				main.send("link", [g.a, t[0], t[1]])
		"region":
			var r := Rect2(g.a, wp - g.a).abs()
			if r.size.x >= SEL_MIN and r.size.y >= SEL_MIN:
				var sids: Array = []
				for s in snap.stacks:
					var enemy := false
					for c in s.c:
						enemy = enemy or Defs.is_enemy(c[1])
					if not enemy and r.intersects(_stack_rect(s)):
						sids.append(s.i)
				sel = {"rect": r, "sids": sids}
	g = {}


# ---------------------------------------------------------------- 绘制
# 卡的底色只有三种意思：黑 = 外面的人和东西，白 = 你的，黄 = 现在要用它。

const CARD := Vector2(Defs.CARD_W, Defs.CARD_H)
const PIC := 26.0          # 右上角的图标
const PIC_BIG := 52.0      # 卡上没有别的东西时，图标放大
const PIC_STRIP := 16.0    # 叠在摞里时，色条右边的图标
const ITEM := 14.0         # 小项的图标
const ITEM_H := 18.0
const ITEM_Y := 60.0      # 第一行小项离卡顶多远
const ITEM_COL := 44.0     # 小项一格多宽
const TICKING := ["time", "hurt"]      # 倒计时每秒都在变，不算“变了”
const LIFT_SHADE := 8.0
const CPAD := 8.0          # 卡的内边距：卡上所有字和小牌的左边线
const ROOM := Defs.CARD_W - CPAD * 2.0      # 卡里面有多宽


func _w(pos: Vector2, text: String, size: int, bold: bool, color: Color) -> void:
	UI.write(self, pos, text, size, bold, color, cam.zoom.x)


func _icon(pos: Vector2, name: String, size: float, color: Color) -> void:
	Icons.draw(self, name, pos, size, color, cam.zoom.x)


## 压在进度上的字：黄色走过的那几个字是黑的，其余是 color。
func _w_over(pos: Vector2, text: String, size: int, bold: bool, color: Color, edge: float) -> void:
	if edge <= pos.x or color == Color(UI.BLACK, color.a):
		_w(pos, text, size, bold, color)
		return
	var x := pos.x - UI.bearing(text, size, bold)
	for ch in text:
		var w := UI.width(ch, size, bold)
		_w(Vector2(x + UI.bearing(ch, size, bold), pos.y), ch, size, bold, Color(UI.BLACK, color.a) if x + w * 0.5 < edge else color)
		x += w


## 能放进这个宽度的最大一档字号
func _fit(text: String, room: float) -> int:
	for size in [UI.F_HEAD, UI.F_BODY]:
		if UI.width(text, size, true) <= room:
			return size
	return UI.F_NOTE


## 最小一档还放不下的名字：截短加省略号，全名在右上的说明里。
func _trim(text: String, size: int, room: float) -> String:
	if UI.width(text, size, true) <= room:
		return text
	while text.length() > 1 and UI.width(text + "…", size, true) > room:
		text = text.left(-1).strip_edges(false, true)
	return text + "…"


func _since(key: Variant) -> float:
	return clock - float(born.get(key, -10.0))


## 刚变过的东西：黄色盖住它，再向右退走。
func _wipe(r: Rect2, key: Variant, radius: int) -> void:
	var k := UI.ease_out(_since(key) / UI.T_FLASH)
	if k < 0.99:
		UI.fill(self, Rect2(r.position.x + r.size.x * k, r.position.y, r.size.x * (1.0 - k), r.size.y), UI.YELLOW, radius)


## 两名玩家：主机是白，加入的人是黄。
func _peer_ring(r: Rect2, id: int) -> void:
	if main.peer_color(id) == UI.YELLOW:
		UI.ring_yellow(self, r, 2.0)
	else:
		UI.ring(self, r, UI.WHITE, 3.0, 3.0)


func _dot(c: Vector2, r: float, inner: Color, outer: Color) -> void:
	draw_circle(c, r, outer, true, -1.0, true)
	draw_circle(c, r - 3.0, inner, true, -1.0, true)


func _track(pts: PackedVector2Array, yellow: bool) -> void:
	if yellow:      # 拉线时会经过白卡，外面包一圈黑
		draw_polyline(pts, UI.BLACK, 6.0, true)
	draw_polyline(pts, UI.YELLOW if yellow else UI.WHITE, 3.0 if yellow else 2.0, true)


## 从卡的中心往 to 走，走出卡边的那一点
func _edge(card_pos: Vector2, to: Vector2) -> Vector2:
	var c := card_pos + CARD * 0.5
	var d := to - c
	var k := minf(CARD.x * 0.5 / maxf(absf(d.x), 0.001), CARD.y * 0.5 / maxf(absf(d.y), 0.001))
	return c + d * minf(k, 1.0)


## 不是调查的线：一张卡冲着另一张去（"aim" 带进度，"tie" 只表示有关系），从卡边到卡边走直线
static func _points(l: Array) -> bool:
	return l[4] == "aim" or l[4] == "tie"


## 查明的线：同一排的两张卡从上方拱过去
func _curve(l: Array, whole := false, at := card_at) -> PackedVector2Array:
	if _points(l):
		var from := _edge(at[l[1]], at[l[2]] + CARD * 0.5)
		var full := PackedVector2Array()
		for k in 25:
			full.append(from.lerp(_edge(at[l[2]], at[l[1]] + CARD * 0.5), k / 24.0))
		return full if whole else _part(full, UI.ease_out(_since("l%d" % l[0]) / UI.T_IN))
	var a: Vector2 = at[l[1]] + PIN_OFF
	var b: Vector2 = at[l[2]] + PIN_OFF
	var mid: Vector2 = (a + b) * 0.5
	if absf(a.y - b.y) < 40.0:
		mid.y = minf(a.y, b.y) - 26.0 - 0.05 * absf(a.x - b.x)
	var ctrl: Vector2 = mid * 2.0 - (a + b) * 0.5
	var pts := PackedVector2Array()
	var n := 24 if whole else maxi(1, roundi(24 * UI.ease_out(_since("l%d" % l[0]) / UI.T_IN)))
	for k in n + 1:
		var u := k / 24.0
		pts.append(a.lerp(ctrl, u).lerp(ctrl.lerp(b, u), u))
	return pts


## 一张卡冲着另一张去。白的：黄色只给你能动的东西。粗的那一截从事态往它盯上的卡走，走到头就动手。
func _draw_point(l: Array) -> void:
	var pts := _curve(l)
	draw_polyline(pts, UI.PAGE, 5.0, true)      # 从白卡上面过时，外面有一条缝才看得见
	_track(pts, false)
	if l[4] == "aim":
		if l[3] > 0.0:
			var done := _part(_curve(l, true), l[3])
			draw_polyline(done, UI.PAGE, 9.0, true)
			draw_polyline(done, UI.WHITE, 6.0, true)
		_dot(pts[-1], 8.0, UI.WHITE, UI.PAGE)


## 线上的字放在哪儿：从线的中间往两头找，第一个不压住卡、也不压住别的字的地方。
## 牌没动就不重算。
func _place_tags(links: Array) -> void:
	var now := hash([card_at, links.map(func(l): return [l[0], l[4], l[5]]), Loc.lang])
	if now == tags_key:
		return
	tags_key = now
	tags.clear()
	var solid: Array = []
	for cid in card_at:
		solid.append(Rect2(card_at[cid], CARD))
	for l in links:
		if l[4] == "run" or l[5] == "":
			continue
		var size := Vector2(UI.width(_t(l[5]), UI.F_NOTE, true) + 12.0, 18.0)
		var pts := _curve(l, true)
		if l[4] == "aim":      # 写在线头上，紧挨着被盯上的卡：看那张卡就知道它出了什么事
			var out := (pts[0] - pts[24]).normalized()
			tags[l[0]] = Rect2(pts[24] + out * (size * 0.5).dot(out.abs()) + out * 8.0 - size * 0.5, size)
			solid.append(tags[l[0]])
			continue
		var best := Rect2(pts[12] - size * 0.5, size)
		for k in [12, 10, 14, 8, 16, 6, 18, 4, 20]:
			var r := Rect2(pts[k] - size * 0.5, size)
			if not solid.any(func(o): return o.intersects(r)):
				best = r
				break
		tags[l[0]] = best
		solid.append(best)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Defs.TABLE_SIZE), UI.PAGE)
	if snap.is_empty():
		return
	var wp := _mouse_world()
	var me: int = main.my_id()

	for d in ghosts:
		if d.kind == "board":
			UI.fill(self, Rect2(d.rect.position, Vector2(d.rect.size.x * (1.0 - UI.ease_out(_gone(d))), d.rect.size.y)), UI.BOARD, UI.R_TILE)
	for id in snap.boards:
		var r: Rect2 = snap.boards[id]
		var t := _since("b%d" % id)
		UI.fill(self, Rect2(r.position, Vector2(r.size.x * UI.ease_out(t / UI.T_IN), r.size.y)), UI.BOARD, UI.R_TILE)
		_w(r.position + Vector2(16, 16 + UI.F_HEAD * 0.88), _t(snap.btitle.get(id, "")), UI.F_HEAD, true,
			Color(UI.WHITE, UI.flicker(t / UI.T_IN - 0.4)))

	for g in snap.get("picks", []):      # 几样里留一样：框在一起，写明
		var pr: Rect2 = g[0].grow(12.0)
		pr.position.y -= UI.F_HEAD + 12.0
		pr.size.y += UI.F_HEAD + 12.0
		UI.fill(self, pr, UI.BOARD, UI.R_TILE)
		_w(pr.position + Vector2(12, 12 + UI.F_HEAD * 0.88), Loc.t("ui.pick_one") if int(g[1]) == 3 else Loc.msg("ui.pick_one_of", [int(g[1])]),
			UI.F_HEAD, true, UI.YELLOW)

	# 线在卡的下面，不压住卡上的字；线上的字和「停」在卡的上面
	var links: Array = snap.links.filter(func(l): return card_at.has(l[1]) and card_at.has(l[2]))
	for l in links:
		if l[4] == "run":
			var a := _edge(card_at[l[1]], _center(l[2]))
			var b := _edge(card_at[l[2]], _center(l[1]))
			draw_line(a, b, UI.WHITE, 2.0, true)
			draw_line(a, a.lerp(b, clampf(l[3], 0.0, 1.0)), UI.YELLOW, 6.0, true)
		elif _points(l):
			_draw_point(l)
		else:
			_track(_curve(l), l[4] == "ans")
	for d in ghosts:
		if d.kind == "line":      # 线收回起点那一头
			_track(_part(d.pts, 1.0 - UI.ease_out(_gone(d))), d.yellow)

	_place_tags(links)

	for s in _ordered():
		_draw_stack(s)
	for d in ghosts:
		if d.kind == "in" or d.kind == "gone":
			_draw_ghost(d)

	for l in links:      # 说明面板写着线的哪一头，这条线就提到卡的上面，从头到尾看得见
		if _points(l) and not focus.is_empty() and (l[1] == focus.cid or l[2] == focus.cid):
			_draw_point(l)
	for l in links:
		if l[4] == "run":
			var knot: Vector2 = (_center(l[1]) + _center(l[2])) * 0.5
			var hot: bool = g.is_empty() and knot.distance_to(wp) <= KNOT_R
			draw_circle(knot, KNOT_R, UI.TILE, true, -1.0, true)
			if hot:
				draw_circle(knot, KNOT_R - 2.0, UI.YELLOW, true, -1.0, true)
			_w(knot + Vector2(-UI.F_NOTE * 0.46, UI.F_NOTE * 0.38), _t("停"), UI.F_NOTE, true, UI.BLACK if hot else UI.WHITE)
		elif tags.has(l[0]):
			var tag: Rect2 = tags[l[0]]
			var alpha := UI.flicker(_since("l%d" % l[0]) / UI.T_IN - 0.4)
			var paper: Color = {"ans": UI.YELLOW, "aim": UI.WHITE}.get(l[4], UI.BOARD)
			if l[4] == "aim":      # 贴在被盯上的卡旁边，常压着别的卡：白底，外面留一条缝
				UI.fill(self, tag.grow(2.0), Color(UI.PAGE, alpha), UI.R_CHIP + 2)
			UI.fill(self, tag, Color(paper, alpha), UI.R_CHIP)
			_w(tag.position + Vector2(6, 13), _t(l[5]), UI.F_NOTE, true, Color(UI.WHITE if paper == UI.BOARD else UI.BLACK, alpha))
	if not g.is_empty() and g.kind == "yarn" and card_at.has(g.a):
		_track(PackedVector2Array([card_at[g.a] + PIN_OFF, wp]), true)
		var t := _yarn_target(wp)
		if not t.is_empty() and card_at.has(t[0]):
			UI.ring_yellow(self, Rect2(card_at[t[0]], CARD), 1.0)

	_draw_balls(wp, me)
	_draw_select(wp)

	# 一次性效果
	for a in anims:
		var k := UI.ease_out(a.t / 0.35)
		if a.kind == "land":      # 叠上了：从叠上去的那张往下，一圈白框散开
			for s in snap.stacks:
				if s.i == a.a:
					var r := _shown_rect(s, mini(a.b, s.c.size() - 1))
					UI.ring(self, r, Color(UI.WHITE, snappedf(1.0 - k, 0.05)), roundf(10.0 * k), 3.0)
		elif a.kind == "hit" or a.kind == "link" or a.kind == "knock":
			UI.ring(self, Rect2(a.a - CARD * 0.5, CARD), Color(UI.WHITE, snappedf(1.0 - k, 0.05)), roundf(16.0 * k), 3.0)

	for id in snap.cur:
		if id != me:
			var pc: Color = main.peer_color(id)
			_dot(snap.cur[id], 8.0, pc, UI.BLACK)


func _draw_balls(wp: Vector2, me: int) -> void:
	for i in snap.balls.size():
		var b: Array = snap.balls[i]
		var p := Vector2(b[0], b[1])
		if b[3] == me and not g.is_empty() and g.kind == "ball" and g.id == i:
			p = wp - g.off
		var user: int = b[3] if b[3] != 0 else b[4]
		_dot(p, BALL_R, UI.PAGE if user == 0 else main.peer_color(user), UI.WHITE)      # 没人碰是空心，有人拿着就填上他的颜色
		if not b[2] and b[3] == 0:
			_dot(p + HANDLE_OFF, HANDLE_R, UI.YELLOW, UI.BLACK)
		if not g.is_empty() and g.kind == "aim" and g.id == i:
			var pull: Vector2 = g.press - wp
			var d := pull.length()
			if d > Defs.SLING_DEADZONE:
				var u := clampf((d - Defs.SLING_DEADZONE) / Defs.SLING_DRAG_RANGE, 0.0, 1.0)
				_track(PackedVector2Array([p, p + pull / d * (40.0 + 160.0 * u)]), true)


## 框选：拖动中的框、选好之后的框和旁边的选项
func _draw_select(wp: Vector2) -> void:
	if not g.is_empty() and g.kind == "region":
		var r := Rect2(g.a, wp - g.a).abs()
		draw_rect(r, Color(UI.WHITE, 0.08))
		draw_rect(r, UI.WHITE, false, 2.0)
	if sel.is_empty() or (not g.is_empty() and g.kind == "drag"):
		return
	draw_rect(sel.rect, Color(UI.WHITE, 0.05))
	draw_rect(sel.rect, UI.WHITE, false, 2.0)
	_w(sel.rect.position + Vector2(0, -8), _t("已选 %d 摞，拖其中一摞可一起搬走" % sel.sids.size()
		if sel.sids.size() > 1 else "已框选"), UI.F_BODY, true, UI.WHITE)
	for k in SEL_MENU.size():
		var mr := _menu_rect(k)
		var hot: bool = mr.has_point(wp)
		UI.fill(self, mr, UI.YELLOW if hot else UI.TILE, UI.R_CHIP)
		_w(mr.position + Vector2(CPAD, 20), _t(SEL_MENU[k][1]), UI.F_BODY, true, UI.BLACK if hot else UI.WHITE)


func _draw_stack(s: Dictionary) -> void:
	var p := _pos(s)
	var n: int = s.c.size()
	var held: bool = s.h != 0
	var whole := _shown_rect(s)
	var up: float = lift.get(s.c[0][0], 0.0)
	if up > 0.0:      # 离开桌面：底下留一块暗的
		UI.fill(self, Rect2(whole.position + Vector2(0, LIFT_SHADE * up), whole.size), UI.SHADE)
	for i in n:
		_draw_posed(s.c[i], Rect2(card_at[s.c[i][0]], CARD), i == n - 1, i > 0, held)
	if held:
		var out := CARD * UI.LIFT * 0.5 * up
		_peer_ring(Rect2(whole.position - Vector2(0, UI.LIFT_Y * up), whole.size).grow_individual(out.x, out.y, out.x, out.y), s.h)
	elif not sel.is_empty() and sel.sids.has(s.i):
		UI.ring(self, whole, UI.WHITE, 3.0, 3.0)
	if s.w != "" and not held:
		_w(p + Vector2(0, -8), _t(s.w), UI.F_BODY, true, UI.WHITE)
	if s.p >= 0.0 and not held:
		var bar := Rect2(p.x, p.y - 12, Defs.CARD_W, 8)
		UI.fill(self, bar, UI.TILE, UI.R_CHIP)
		UI.fill(self, Rect2(bar.position, Vector2(bar.size.x * clampf(s.p, 0.0, 1.0), 8)), UI.YELLOW, UI.R_CHIP)


## 一条线的前 k 成
func _part(pts: PackedVector2Array, k: float) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	var far := k * (pts.size() - 1)
	for i in range(1, pts.size()):
		if i <= far:
			out.append(pts[i])
		else:
			out.append(pts[i - 1].lerp(pts[i], maxf(far - (i - 1), 0.001)))
			break
	return out


## 按这张卡现在的动作（拿起、飞出来、翻面）摆好再画。
func _draw_posed(c: Array, r: Rect2, last: bool, over: bool, held: bool) -> void:
	var cid: int = c[0]
	var up: float = lift.get(cid, 0.0)
	var k := Vector2.ONE * (1.0 + UI.LIFT * up)
	if pop.has(cid):
		var t := _since(cid) / UI.T_FOLD
		if t < 0.0:      # 还没轮到它出来
			return
		k *= lerpf(0.3, 1.0, UI.ease_out(t))
		if t >= 1.0 and not slip.has(cid):
			pop.erase(cid)
			born[cid] = -10.0
	if flips.has(cid):
		var t: float = (clock - flips[cid][0]) / UI.T_FLIP
		if t >= 1.0:
			flips.erase(cid)
		else:
			k.x *= absf(cos(t * PI))
			if t < 0.5:
				c = flips[cid][1]
	if k == Vector2.ONE and up == 0.0:
		_draw_card(c, r, last, over, held)
		return
	UI.pose(self, r.get_center(), k, Vector2(0, -UI.LIFT_Y * up))
	_draw_card(c, r, last, over, held)
	UI.unpose(self)


## 退场的卡。收进别的卡：缩着飞过去。没了：卡身先合进色条，色条再退回左边线。
func _draw_ghost(d: Dictionary) -> void:
	var k := _gone(d)
	var r := Rect2(d.at, CARD)
	if d.kind == "in":
		var e := UI.ease_out(k)
		UI.pose(self, r.get_center(), Vector2.ONE * lerpf(1.0, 0.2, e), (d.to - d.at) * e)
		_draw_card(d.c, r, d.last, false, true)
		UI.unpose(self)
		return
	if k <= 0.0:
		_draw_card(d.c, r, d.last, false, true)
		return
	var shut := UI.ease_out(k / 0.55) if d.last else 1.0
	var back := UI.ease_out((k - 0.45) / 0.55)
	if shut < 0.99:
		UI.fill(self, Rect2(r.position, Vector2(r.size.x, lerpf(r.size.y, Defs.STRIP, shut))), _paper(d.c))
	if back < 0.99:
		UI.fill(self, Rect2(r.position, Vector2(r.size.x * (1.0 - back), Defs.STRIP)), UI.kind(_def(d.c[1]).kind))
		_w(r.position + Vector2(CPAD, 22), _t(d.c[6]) if back <= 0.0 and UI.width(_t(d.c[6]), UI.F_HEAD, true) < r.size.x - CPAD * 2.0 else "", UI.F_HEAD, true, UI.BLACK)


## 卡身的底色。plain = 不管它现在是不是要用的
func _paper(c: Array, plain := false) -> Color:
	if c[8] == 1 and not plain:
		return UI.YELLOW
	return UI.TILE if c[8] == 2 or Catalog.own(c[1]) else UI.WHITE


## 卡面上的主图标
func _pic(c: Array) -> String:
	return Icons.of_card(c[9][0], c[6], c[9][1])


## last = 牌摞里露出整张的那一张；over = 压在别的卡上，要和下面那张隔开一条缝。
func _draw_card(c: Array, r: Rect2, last: bool, over: bool, held: bool) -> void:
	var def: Dictionary = _def(c[1])
	var paper := _paper(c)
	var ink := UI.WHITE if paper == UI.TILE else UI.BLACK
	var age := _since(c[0]) / UI.T_IN
	var lit := UI.flicker(age - 0.4)
	var pin: bool = _has_pin(c[0], c[1], r.position) and not held

	# 现在要用的卡：一圈黄框向外散开，隔一会儿一次
	if c[8] == 1 and last and not held:
		var beat := fmod(clock, 1.6) / 0.8
		if beat < 1.0:
			UI.ring(self, r, Color(UI.YELLOW, snappedf(1.0 - beat, 0.05)), roundf(14.0 * UI.ease_out(beat)), 2.0)
	if over:
		UI.fill(self, r.grow_individual(0, 2, 0, 0), UI.PAGE)
	if pop.has(c[0]) or held:      # 飞出来的、拿在手里的、正在退场的：一直是完整的
		age = 1.0 if held else maxf(age, 1.0)
		lit = 1.0
	var wide := r.size.x * UI.ease_out(age)
	UI.fill(self, Rect2(r.position.x, r.position.y + 14.0, wide, r.size.y - 14.0), paper)      # 从色条后面开始，圆角外不露边
	var hue := UI.kind(def.kind)
	var glow := UI.rare(def.kind) if Catalog.rare(c[1]) else hue      # 只有稀有的卡有渐变
	if glow != hue and paper != UI.YELLOW and wide >= r.size.x - 0.5:      # 颜色从色条往下淡开；黄卡不染，黄色只有一个意思
		UI.fade(self, Rect2(r.position.x, r.position.y + Defs.STRIP, r.size.x, minf(UI.TINT_H, r.size.y - Defs.STRIP - UI.R_CARD)),
			Color(hue, UI.TINT[paper == UI.TILE]), Color(glow, UI.TINT[paper == UI.TILE]), true)
	if glow == hue:
		UI.cap(self, Rect2(r.position, Vector2(wide, Defs.STRIP)), hue)
	else:
		UI.cap_fade(self, Rect2(r.position, Vector2(wide, Defs.STRIP)), hue, glow, r.size.x)
	var turned := UI.ease_out(_since("m%d" % c[0]) / UI.T_FLASH)
	if turned < 0.99 and not flips.has(c[0]):
		var body := Rect2(r.position + Vector2(0, Defs.STRIP), r.size - Vector2(0, Defs.STRIP))
		if c[8] == 1:      # 现在能用了：黄色从左边线漫过来
			UI.fill(self, Rect2(body.position + Vector2(body.size.x * turned, 0), Vector2(body.size.x * (1.0 - turned), body.size.y)), _paper(c, true))
		else:
			_wipe(r, "m%d" % c[0], UI.R_CARD)

	var x := r.position.x + CPAD
	var y := r.position.y
	var side := not last and not pin      # 叠在摞里只露色条：图标缩到色条右边，不看字也认得出
	var room := r.size.x - CPAD * 2.0 - (14.0 if pin else (PIC_STRIP + 2.0 if side else 0.0))
	var title := _t(c[6])
	var size := _fit(title, room)
	_w(Vector2(x, y + 22), _trim(title, size, room), size, true, Color(UI.BLACK, lit))
	if side:
		_icon(Vector2(r.end.x - CPAD - PIC_STRIP + 2.0, y + (Defs.STRIP - PIC_STRIP) * 0.5), _pic(c), PIC_STRIP, Color(UI.BLACK, lit))
	if last:
		var face: Array = c[9]
		var pen := Color(ink if paper == UI.YELLOW else UI.kind_ink(def.kind, paper == UI.TILE), lit)
		var label: String = _t(face[1]) if face[1] != "" else _kind_name(def.kind)
		var bare: bool = face[2].is_empty() and c[4].is_empty() and c[7].is_empty()
		room = r.size.x - CPAD * 2.0 - (0.0 if bare else PIC + 2.0)
		_w(Vector2(x, y + 46), _trim(label, UI.F_NOTE, room), UI.F_NOTE, false, Color(ink, UI.dim(paper == UI.TILE) * lit))
		if bare:      # 没有别的要说：图标放大，底边和小牌的底边在同一条线上
			_icon(Vector2(x, r.end.y - CPAD - PIC_BIG), _pic(c), PIC_BIG, pen)
		else:
			_icon(Vector2(r.end.x - CPAD - PIC, y + Defs.STRIP + 6.0), _pic(c), PIC, pen)
		var rows := lines(face[2], c[4].size(), c[7].size())
		for i in rows.size():
			var boxes := Icons.row(self, Vector2(x, y + ITEM_Y + i * ITEM_H), rows[i], ROOM, ITEM, ITEM_COL, UI.F_BODY, Color(ink, lit), cam.zoom.x)
			for j in boxes.size():
				_wipe(boxes[j], "i%d:%s" % [c[0], rows[i][j][0]], UI.R_CHIP)
		for k in c[4].size():      # 收在里面的卡：底色是它的种类
			var br := _badge_rect(r.position, k, c[4].size())
			UI.fill(self, br, Color(UI.kind(_def(c[4][k]).kind), lit), UI.R_CHIP)
			_icon(br.position + Vector2(2, 2), Icons.of_card(c[4][k]), BADGE - 4.0, Color(UI.BLACK, lit))
			_wipe(br, "g%d:%d" % [c[0], k], UI.R_CHIP)
		for k in c[7].size():
			_draw_chip(c[0], c[7][k], _chip_rect(r.position, k), paper, ink, lit)

	# 说明面板正在写的那张卡：白框从外面收拢过来
	if not focus.is_empty() and focus.cid == c[0] and not held:
		var part_r := Rect2(r.position, Vector2(r.size.x, r.size.y if last else Defs.STRIP))
		var k := UI.ease_out(_since("focus") / UI.T_HOVER)
		UI.ring(self, part_r, Color(UI.WHITE, snappedf(k, 0.1)), roundf(lerpf(12.0, 3.0, k)), 2.0)
	if pin:
		var near: bool = (r.position + PIN_OFF).distance_to(_mouse_world()) <= PIN_R + 4.0
		_dot(r.position + PIN_OFF, PIN_R + (2.0 if near else 0.0), UI.YELLOW, UI.BLACK)


## 卡底的小牌：这张卡身上的一件事。
## 实心 = 现在就能动它（「?」能查，「…」点一下摆出来）；空心 = 锁着，能蹲守；没有底 = 动不了（锁）或已经查明（√）。
func _draw_chip(cid: int, row: Array, r: Rect2, paper: Color, ink: Color, lit: float) -> void:
	var state: String = row[2]
	var busy: bool = row[3] >= 0.0
	var target: bool = not g.is_empty() and g.kind == "yarn" and not busy and (state == "q" or state == "lock")
	var solid: bool = state == "q" or state == "have"
	var fg := paper if solid else ink
	if solid:
		UI.fill(self, r, Color(ink, lit), UI.R_CHIP)
	elif state == "lock":
		UI.ring(self, r, Color(ink, lit), -1.0, 1.0, UI.R_CHIP)
	else:
		fg = Color(ink, UI.off(paper == UI.TILE) if state == "dark" else UI.dim(paper == UI.TILE))
	var edge := r.position.x      # 进度走到哪儿：走过的地方是黄底，字要换成黑的
	if target and paper != UI.YELLOW:      # 正在拉线：能接这根线的小牌变黄；外面一圈黑，在白卡上也看得清
		UI.fill(self, r.grow(1.0), UI.BLACK, UI.R_CHIP)
		UI.fill(self, r, UI.YELLOW, UI.R_CHIP)
		fg = UI.BLACK
	elif busy:
		edge += r.size.x * clampf(row[3], 0.0, 1.0)
		UI.fill(self, r, ink, UI.R_CHIP)
		UI.fill(self, Rect2(r.position, Vector2(edge - r.position.x, r.size.y)), UI.YELLOW, UI.R_CHIP)
		fg = UI.BLACK if ink == UI.WHITE else UI.WHITE
	_wipe(r, "%d:%s" % [cid, row[0]], UI.R_CHIP)
	fg.a *= lit
	_w_over(r.position + Vector2(3, 13), _t(row[1]), UI.F_NOTE, false, fg, edge)
	var pic: String = {"lock": "lock", "dark": "lock", "known": "check"}.get(state, "") if not busy else ""
	if pic != "":
		_icon(r.position + Vector2(3, 17), pic, 12.0, fg)
	else:
		_w_over(r.position + Vector2(3, 28), "…" if busy or state == "have" else "?", UI.F_BODY, true, fg, edge)
