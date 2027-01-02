extends Node2D
## 经营桌面：把快照画出来，把鼠标手势变成意图。不含任何规则。
##
## 基础交互（都是左键）：
##   叠      拖一张卡 = 连同它下面的所有卡一起拿走，放到别的卡上就叠起来
##   连      你的人右上角有图钉，从图钉拖到别人卡上的「?」= 派他去查；点线中间的结 = 叫停
##   框选    在空桌面上拖出一个框 = 选中框里的牌摞，可以一起拖走
##   收起    点一下组织，它的卡收进去；再点一下摆出来
##   弹球    拖球 = 移动；拖球下方的小把手向后拉、松开 = 发射
## 卡上方那排点是拿下它的价：实心 = 级别，空心 = 还没翻开的「?」，黄 = 已经叠上去的点数。
## 鼠标停在卡上：右上角显示这张卡是什么、每个问号的状态。
## 样子和动效按 docs/design/ui-guidelines.md，字体颜色都从 ui/ui.gd 取。
## 右键/中键拖动平移，滚轮缩放，空格暂停，H 收起操作说明，L 打开行动记录。

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")
const Loc = preload("res://core/loc.gd")
const Save = preload("res://core/save.gd")
const Journal = preload("res://core/journal.gd")
const UI = preload("res://ui/ui.gd")
const W = preload("res://ui/widgets.gd")
const BuzzArt = preload("res://game/buzz_art.gd")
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
var journal: Journal = null      # 这一把的日志，仅主机
var snap := {}
var incoming := {}        # 刚收到、还没换上的快照。只在每帧开头换：联机时它会在算完位置和画之间到
var cam: Camera2D
var disp := {}            # sid -> 显示位置（插值）
var spots := {}           # sid -> 上一份快照里它在哪
var slip := {}            # cid -> 离它该在的位置还差多少，慢慢归零（叠上去、补位、飞出来、拖动时落在后面）
var rest := {}            # cid -> 到这个时刻才开始归位
var seat := {}            # cid -> [牌摞, 第几张]
var lift := {}            # cid -> 0 在桌上，1 被拿起来了
var pop := {}             # cid -> true 从别的卡里飞出来的，飞到了就删
var flips := {}           # cid -> [开始翻面的时刻, 翻之前的样子]
var renames := {}         # cid -> [开始的时刻, 旧名字]：特工换了名字，卡上方一块小牌
var was := {}             # 上一帧的 card_data、card_at、毛线、线索板：没了的东西要照原样退场
var was_at := {}
var was_links: Array = []
var tide := {}            # 热点卡 -> 颜色眼下涨到几成
var buzz := {}            # 正在进行的热点 {key, cid, full, left, since}；没有就是空的
var banner := {}          # 画面顶上的横幅 {key, title, text, at 点了镜头去哪, t, won}
var was_boards := {}
var ghosts: Array = []    # 正在退场的东西 {kind, t, ...}
var card_at := {}         # cid -> 卡的左上角
var card_type := {}
var card_data := {}       # cid -> [快照里的卡, 所在牌摞的 why, 是不是露出整张的那一张]
var g := {}               # 当前手势 {kind: drag/pack/yarn/region/ball/aim, ...}
var sel := {}             # 框选 {rect, sids}
var focus := {}           # 说明面板显示的卡 {cid, type}
var panning := false
var mid_from := Vector2.ZERO      # 中键按下的位置：松开时没挪动就是点
var move_acc := 0.0
var cur_acc := 0.0
var mouse_screen := Vector2.ZERO
var fx_seen := -1
var anims: Array = []
var acts: Array = []       # 刚出的大事 {kind, cid, at, t}：那一片染色，卡上有动静
var cuts := {}             # 这一帧被除掉的卡 -> 怎么没的
var walks: Array = []      # 排查的人走过的路 {a, b, t}：一串脚印
var trails: Array = []     # 飞得远的卡身后的线 {a 从哪儿, cid, b 去哪儿（卡没了才用）, hue, t}
var hinted := {}           # 教学眼下要玩家看的卡 -> true
var marks: Control         # 画在界面层上的：左栏的框，画面外的东西在哪个方向
var clock := 0.0          # 动效用的时间
var born := {}            # 卡、线、线索板、小牌 -> 出现或变化的时刻
var tags := {}            # 线 -> 线上的字占的框
var tags_key := 0
var looks := {}           # 卡和小牌上次的状态，变了就闪一下
var ex_was := {}          # 上一份 ex：退场的卡照它原来的样子画
var mats := {}            # 栏 -> 现在画在哪（跟着拖、滑到落定的地方）
var ex := {}              # cid -> 这张卡另外的样子（snap.ex）：go 能派出去、dots 价、red 红边、hunter 来找你的人……
var pan_to: Variant = null
var last_t := 0.0
var book := {}            # 编号 -> 一条记录 [编号, 时刻, 话, 卡, 起因, [细节], 几次]。快照只带最近几条，这里攒成全部
var book_top := 0         # 快照说这一局一共说过几条
var book_rows := {}       # 编号 -> [面板里那一行, 画它时这一条的样子]
var arrows: Array = []    # 画面边上指着被盯上的卡的箭头 [在屏幕上占的框, 桌面上那一点]：点它，镜头过去
var raid_t := -99.0       # 上一次有人来查你是什么时刻：画面四边红一下
var sift: Array = []      # 眼下要亮出来的是哪几样（图标，现金算 "cash"）：你这边不带这几样的卡暗下去
var sift_t := 0.0         # 从什么时刻起是这几样
var sift_pin := ""        # 截图用：当作按住了这一种的键（--sift=force）
var sift_keyed := false  # 是按键要的（马上暗），不是鼠标停出来的（停一会儿才暗）
var ears := TableSound.new(self)     # 桌面上动了什么就响什么


## 用事件里的屏幕坐标换算，不读系统光标（这样合成输入也能测）。
func _mouse_world() -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * mouse_screen


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse_screen = event.position


func _ready() -> void:
	if main.is_host():
		var seed_value := int(main.args.get("seed", "-1"))
		state = TableState.new(seed_value)
		if main.resume:
				Save.load_into(state)
		for e in state.book:      # 接着存档玩：以前的记录都在主机手里，先攒上。之后只看快照
			book[e[0]] = e.duplicate(true)
		book_top = state.book_n
		if main.journal_dir() != "":
			journal = Journal.new(state, main.journal_dir())
			if main.journal_dir() != Journal.DIR:      # 自测和机器人：告诉看输出的人日志在哪
				print("日志：", journal.where())
	cam = Camera2D.new()
	cam.position = Defs.CAM_CORNER + get_viewport_rect().size * 0.5 / Defs.CAM_ZOOM
	cam.zoom = Vector2(Defs.CAM_ZOOM, Defs.CAM_ZOOM)
	add_child(cam)
	cam.make_current()
	_build_hud()


func _exit_tree() -> void:
	if journal != null:
		journal.close("离开桌面")


## 导出日志：在这一刻记下整张桌子，然后在文件夹里指给玩家看
func export_journal() -> void:
	if journal != null:
		OS.shell_show_in_file_manager(journal.mark())


func host_tick(dt: float) -> void:
	state.tick(dt)


func host_snapshot() -> Dictionary:
	return state.snapshot()


func host_intent(peer: int, kind: String, arg: Variant) -> void:
	state.intent(peer, kind, arg)


func apply_snapshot(d: Dictionary) -> void:
	incoming = d


func _def(type: String) -> Dictionary:
	return Defs.CARDS[type]


## 这张卡照哪一类画：方法卡是东西，但有自己的颜色
func _def_card(c: Array) -> Dictionary:
	var e: Dictionary = ex.get(c[0], {})
	return Defs.DEAD_LOOK if e.has("dead") else Defs.CAPTIVE_LOOK if e.has("captive") else Defs.MOOD_LOOK if e.has("mood") else Defs.BUZZ_LOOK if e.has("buzz") else Defs.METHOD_LOOK if e.has("method") else Defs.CAUSE_LOOK if e.has("cause") else Defs.CARDS[c[1]]


func _t(s: String) -> String:
	return Loc.tx(s)


# ---------------------------------------------------------------- HUD
# 左栏：这一段多了什么、三个数（现金、组织和名额、离清查几秒），鼠标停在数上看说明。右栏：工具栏（在 main 里）、卡的说明、调试、操作说明。底部：最近发生的事，点开是行动记录。
# 每一栏里的字都落在同一组竖线上：第 k 条线在 k * CELL。

const CELL := UI.INNER / 4.0
const LOG_X := UI.EDGE     # 左栏最下面：那里没有卡
const BOOK_W := CELL * 8.0      # 行动记录的面板多宽：第一格是时刻，往右是那句话
const BOOK_KEEP := 300          # 最多攒几条
const BOOK_GAP := 14            # 两条之间：要明显大过一条里面的行距
const STAT_NAMES := ["ui.cash", "ui.orgs", "ui.payday"]      # 左栏最多三个数（作者 2026-12-30：上限和持有的数量都要显示）。一行两个

var hud: CanvasLayer
var lesson: W.Tile
var stats := {}            # 名字 -> 数字
var stat_tile: W.Tile
var stat_row: Control
var tip_on := ""          # 截图用：当作鼠标停在这个数上（--tip=orgs）
var tip_tile: W.Tile       # 鼠标停在左栏的数上：它旁边的说明
var ask_tile: W.Tile
var detail: W.Tile
var log_tile: W.Tile
var help_tile: W.Tile
var debug_box: W.Tile
var speed_label: W.Txt
var pause_btn: W.Btn
var help_btn: W.Btn
var result_tile: W.Tile
var name_tile: W.Tile       # 蛰伏完的特工取新名字。只在送他去的那位玩家的屏幕上弹出来
var name_edit: LineEdit
var chart_tile: W.Tile      # 组织图：谁是特工、谁管哪家、哪家没人管、谁暴露了
var chart_btn: W.Btn
var book_tile: W.Tile       # 行动记录：这一局发生过的每一件事，新的在上
var book_scroll: ScrollContainer
var book_list: VBoxContainer
var result_label: W.Txt
var result_title: W.Txt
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


func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)

	var left := _column(hud, UI.EDGE, UI.EDGE)
	lesson = _tile(left)
	lesson.body.add_theme_constant_override("separation", 24)      # 一条一段，段距要明显大过行距
	ask_tile = _tile(left)      # 眼下这件委托问的是什么
	ask_tile.visible = false
	stat_tile = _tile(left)
	stat_row = Control.new()
	stat_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stat_tile.body.add_child(stat_row)
	for k in STAT_NAMES:
		var num := W.Txt.new("0", UI.F_TITLE, true)
		var cap := W.Txt.new(Loc.t(k), UI.F_NOTE, false, Color(UI.WHITE, UI.DIM))
		stat_row.add_child(num)
		stat_row.add_child(cap)
		stats[k] = [num, cap]
	_lay_stats(["ui.cash"])
	stat_tile.reveal(UI.T_STAGGER * 2)
	tip_tile = _tile(hud)
	tip_tile.visible = false

	var right_x := -UI.EDGE - UI.COL
	detail = _tile(_column(hud, right_x, UI.EDGE + UI.BAR_H + UI.GAP))
	_text(detail, Loc.t("ui.hint"), UI.F_BODY, false, true)
	detail.reveal(UI.T_STAGGER * 4)

	var low := _column(hud, right_x, UI.EDGE, true)
	_build_debug(low)
	help_tile = _tile(low)
	for h in Defs.HELP:
		_pair(help_tile, Loc.t("help.%s.k" % h), Loc.t("help.%s.v" % h), 2, UI.F_NOTE)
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
	result_title = W.Txt.new(Loc.t("ui.win"), UI.F_TITLE, true)
	result_tile.body.add_child(result_title)
	_space(result_tile)
	var again := W.Btn.new(Loc.t("ui.again"), func(): main.send("restart"))
	again.primary = true
	again.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	result_tile.body.add_child(again)
	result_tile.visible = false
	chart_tile = _tile(center, 0.0)
	chart_tile.bg = UI.BOARD      # 一块板，上面摆的是你的卡：和线索板同一层
	chart_art = Control.new()
	chart_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chart_art.draw.connect(_draw_chart)
	chart_tile.body.add_child(chart_art)
	chart_tile.visible = false
	name_tile = _tile(center)
	name_tile.visible = false
	book_tile = _tile(center, BOOK_W)
	_heading(book_tile, Loc.t("ui.log.sub"), Loc.t("ui.log.title"), UI.WHITE, BOOK_W)
	book_scroll = ScrollContainer.new()      # 滚轮翻；不画滚动条
	book_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	book_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	book_list = VBoxContainer.new()
	book_list.add_theme_constant_override("separation", BOOK_GAP)
	book_scroll.add_child(book_list)
	book_tile.body.add_child(book_scroll)
	book_tile.visible = false

	marks = Control.new()
	marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marks.draw.connect(_draw_marks)
	hud.add_child(marks)

	# 工具栏在 main 里，这个场景的按钮排在最前面
	pause_btn = W.Btn.new(_t("暂停"), func(): main.send("pause"))
	help_btn = W.Btn.new(_t("操作"), _toggle_help)
	chart_btn = W.Btn.new(_t("组织图"), func():
		if not chart_tile.visible and book_tile.visible:
			book_tile.dismiss()
		_toggle(chart_tile))
	main.add_tools([pause_btn, chart_btn, help_btn])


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
	if journal != null:
		var export := W.Btn.new(Loc.t("ui.journal.export"), export_journal)
		export.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		debug_box.body.add_child(export)
	debug_box.visible = false


func toggle_debug() -> void:
	_toggle(debug_box)


func _toggle_help() -> void:
	_toggle(help_tile)


## 行动记录和组织图都摆在正中：开一块，另一块收起
func _toggle_book() -> void:
	var opening: bool = not book_tile.visible or book_tile.closing
	if opening and chart_tile.visible:
		chart_tile.dismiss()
	if opening:
		_fill_book(true)
	_toggle(book_tile)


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
	if snap.solved > 0 and _changed("help_done", true) and help_tile.visible:
		help_tile.dismiss()      # 第一课过了，把桌面让出来；想看再点「操作」

	if _changed("ask", [snap.ask, snap.bring]):
		ask_tile.clear()
		if snap.ask == "":
			ask_tile.visible = false
		else:
			_text(ask_tile, Loc.t("job.bring" if snap.bring else "job.find"), UI.F_NOTE, false, true)
			_text(ask_tile, _t(snap.ask), UI.F_HEAD, true)
			ask_tile.reveal()
	if _changed("cash", snap.cash):
		stats["ui.cash"][0].count_to(snap.cash)
	var due: int = snap.get("upkeep", 0) if snap.pay >= 0 else 0      # 每次清查要付几张：写在现金下面，不另占一个数
	if _changed("upkeep", due):
		stats["ui.cash"][1].text = Loc.t("ui.cash_upkeep", [due]) if due > 0 else Loc.t("ui.cash")
	var room: Array = snap.get("orgs", [])
	var on: Array = ["ui.cash"] + (["ui.orgs"] if not room.is_empty() else []) + (["ui.payday"] if snap.pay >= 0 else [])      # 还没用上的数不出现
	if _changed("stats", on):
		_lay_stats(on)
	if _changed("orgs", room) and not room.is_empty():
		stats["ui.orgs"][0].text = "%d / %d" % room
		stats["ui.orgs"][0].color = UI.YELLOW if room[0] >= room[1] else UI.WHITE      # 满了
	if _changed("pay", snap.pay):
		stats["ui.payday"][0].text = str(snap.pay)
	_update_tip()

	if _changed("paused", snap.paused):
		pause_btn.text = _t("继续" if snap.paused else "暂停")
		pause_btn.primary = snap.paused
	speed_label.text = _t("时间 ×%d" % int(snap.ts))

	_update_book()
	_update_lesson()

	_update_detail()

	var room_: Vector2 = get_viewport_rect().size - Vector2.ONE * (UI.EDGE + UI.PAD) * 2.0
	if _changed("chart", [snap.get("chart", []), room_]):      # 组织图：一棵树，排好每一项的位置再画
		_lay_chart(snap.get("chart", []), room_)
		if chart_tile.visible:
			chart_tile.refresh()

	_update_naming()


## 左上角的教学。下面的委托、数字和左下的日志占掉多少，剩下的就是它能用的高度；放不下就排紧一档
func _update_lesson() -> void:
	var room: float = get_viewport_rect().size.y - UI.EDGE * 2.0
	for t in [ask_tile, stat_tile, log_tile]:
		if t.visible:
			room -= t.get_combined_minimum_size().y + UI.GAP
	var said: Array = [snap.guide.title, snap.guide.text, Loc.lang]
	if not _changed("lesson", [said, room]):
		return
	_fill_lesson(false)
	if lesson.get_combined_minimum_size().y > room:
		_fill_lesson(true)
	if _changed("lesson_said", said):
		lesson.reveal()


## 一条一段。「# 」开头的是要动手的那一句：大一档、粗体；其余是说明。tight：都用正文那一档，段距减半，动手的仍是粗体
func _fill_lesson(tight: bool) -> void:
	lesson.clear()
	lesson.body.add_theme_constant_override("separation", 12 if tight else 24)
	var parts: PackedStringArray = _t(snap.guide.title).split("　", true, 1)
	var head := VBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", int(UI.GAP))
	if parts.size() > 1:      # 段名和说明同一档字号：这一块一共三档
		head.add_child(W.Txt.new(parts[0], UI.F_BODY, false, Color(UI.WHITE, UI.DIM)))
	head.add_child(W.Txt.new(parts[parts.size() - 1], UI.F_TITLE, true, UI.WHITE, UI.INNER))
	lesson.body.add_child(head)
	for line in snap.guide.text:
		var part := VBoxContainer.new()
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.add_theme_constant_override("separation", 7 if tight else 12)
		for row in _t(line).split("\n"):
			var act: bool = row.begins_with("# ")
			part.add_child(W.Txt.new(row.trim_prefix("# "), UI.F_HEAD if act and not tight else UI.F_BODY, act, UI.WHITE, UI.INNER))
		lesson.body.add_child(part)


# ---------------------------------------------------------------- 行动记录
# 左下那一块是最近三条；点它（或按 L）在正中打开全部：每一条下面是它用掉了什么、得到了什么、查明了什么，是哪件事引起的。
# 说的那张卡还在桌上的，点那一条，镜头过去。

func _update_book() -> void:
	var lg: Array = snap.log
	if int(lg[0]) < book_top:      # 换了一局
		book.clear()
		shown.erase("log")
	book_top = int(lg[0])
	for e in lg[1]:
		book[int(e[0])] = e
	var ns: Array = book.keys()
	ns.sort()
	for n in ns.slice(0, maxi(0, ns.size() - BOOK_KEEP)):
		book.erase(n)
	var recent: Array = ns.slice(-3).map(func(n): return [n, book[n][2], book[n][6]])
	recent.reverse()
	if _changed("log", recent) and not recent.is_empty():
		var old: bool = log_tile.visible
		log_tile.clear()
		for i in recent.size():
			log_tile.body.add_child(W.Txt.new(_said(book[recent[i][0]]), UI.F_HEAD if i == 0 else UI.F_NOTE, i == 0,
				UI.WHITE if i == 0 else Color(UI.WHITE, UI.DIM)))
		log_tile.body.add_child(W.Txt.new(Loc.t("ui.log.more"), UI.F_NOTE, false, Color(UI.WHITE, UI.DIM)))
		if old:
			log_tile.refresh()
			log_tile.flash()
		else:
			log_tile.reveal(UI.T_STAGGER * 5)
	if book_tile.visible and not book_tile.closing:
		_fill_book(false)


## 一条的那句话；同样的事连着出了几次，后面写几次
func _said(e: Array) -> String:
	return _t(e[2]) + ("　×%d" % int(e[6]) if int(e[6]) > 1 else "")


## 面板里的行跟上现在的记录。all = 全部重排（刚打开：哪些卡还指得到，这时候才看）
func _fill_book(all: bool) -> void:
	if all:
		for n in book_rows:
			book_rows[n][0].queue_free()
		book_rows.clear()
	var ns: Array = book.keys()
	ns.sort()
	for n in book_rows.keys():
		if not book.has(n):
			book_rows[n][0].queue_free()
			book_rows.erase(n)
	for n in ns:
		var e: Array = book[n]
		if book_rows.has(n):
			if book_rows[n][1] == e:
				continue
			var at: int = book_rows[n][0].get_index()
			book_list.remove_child(book_rows[n][0])
			book_rows[n][0].queue_free()
			book_rows[n] = [_book_row(e), e.duplicate(true)]
			book_list.add_child(book_rows[n][0])
			book_list.move_child(book_rows[n][0], at)
		else:
			book_rows[n] = [_book_row(e), e.duplicate(true)]
			book_list.add_child(book_rows[n][0])
			book_list.move_child(book_rows[n][0], 0)      # 新的在上
	var room: float = get_viewport_rect().size.y - (UI.EDGE + UI.PAD) * 2.0 - 96.0
	book_scroll.custom_minimum_size = Vector2(BOOK_W, minf(book_list.get_combined_minimum_size().y, room))


## 一条：时刻、那句话；下面每行细节是名字一列、内容一列
func _book_row(e: Array) -> W.Entry:
	var cid := int(e[3])
	var row := W.Entry.new(_go_to.bind(cid) if card_at.has(cid) else Callable())
	var t := int(e[1])
	row.put(W.Txt.new("%02d:%02d" % [t / 60, t % 60], UI.F_NOTE, false, Color(UI.WHITE, UI.DIM)), Vector2(0, 2))
	var head := W.Txt.new(_said(e), UI.F_BODY, true, UI.WHITE, BOOK_W - CELL)
	row.put(head, Vector2(CELL, 0))
	var y: float = head.custom_minimum_size.y + 6.0
	var more: Array = e[5].map(func(m): return _t(m))
	if book.has(int(e[4])):      # 是哪件事引起的
		more.push_front("%s　%s" % [Loc.t("ui.log.from"), _t(book[int(e[4])][2])])
	for m in more:
		var parts: PackedStringArray = m.split("　", true, 1)
		if parts.size() > 1:
			row.put(W.Txt.new(parts[0], UI.F_NOTE, true, UI.WHITE), Vector2(CELL, y))
		var body := W.Txt.new(parts[parts.size() - 1], UI.F_NOTE, false, Color(UI.WHITE, UI.DIM), BOOK_W - CELL * 2.0)
		row.put(body, Vector2(CELL * 2.0, y))
		y += body.custom_minimum_size.y + 4.0
	row.custom_minimum_size = Vector2(BOOK_W, row.custom_minimum_size.y)
	return row


## 点了记录里的一条：面板收起，镜头去看它说的那张卡
func _go_to(cid: int) -> void:
	if not card_at.has(cid):
		return
	book_tile.dismiss()
	var mid: Vector2 = card_at[cid] + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5
	pan_to = _into_view(Rect2(card_at[cid], Vector2(Defs.CARD_W, Defs.CARD_H)))
	anims.append({"kind": "link", "a": mid, "b": mid, "type": "", "t": 0.0})


# ---------------------------------------------------------------- 组织图
# 一棵从上往下长的树：每一项是一张小卡，线从上面那一项的底边接到它的顶边。人手和地点是往下排的一列，左边一根线串着。

const NODE := Vector2(132, 54)      # 树上的一项：色条写名字，下面一行图标
const NODE_CAP := 20.0             # 色条多高
const NODE_GAP := Vector2(12, 28)   # 左右两项之间、上下两层之间
const LEAF_H := 24.0               # 一列里的一行
const LEAF_GAP := 4.0
const LEAF_ROWS := 8               # 一列最多几行
const LEAF_IN := 14.0              # 一列比它上面那一项缩进多少，让出左边那根线

var chart_art: Control
var chart_at: Array = []      # 每一项画在哪（Rect2），和快照里的 chart 一一对应
var chart_k := 1.0            # 树太大时整棵缩小到放得下


func _lay_chart(nodes: Array, room: Vector2) -> void:
	var kids := {}
	chart_at.resize(nodes.size())
	for i in nodes.size():
		if nodes[i][0] != -1:
			kids.get_or_add(nodes[i][0], []).append(i)
	var x := 0.0
	for i in nodes.size():
		if nodes[i][0] == -1:
			x += _lay_node(nodes, kids, i, x, 0) + NODE_GAP.x
	var full := Vector2.ZERO
	for r in chart_at:
		full = full.max(r.end)
	chart_k = minf(1.0, minf(room.x / maxf(full.x, 1.0), room.y / maxf(full.y, 1.0)))
	chart_art.custom_minimum_size = (full * chart_k).ceil()
	chart_art.queue_redraw()


## 排第 i 项和它下面的全部，从 x 起往右排；返回一共占多宽
func _lay_node(nodes: Array, kids: Dictionary, i: int, x: float, depth: int) -> float:
	var y := depth * (NODE.y + NODE_GAP.y)
	var w := 0.0
	var mids: Array = []
	var leaves: Array = kids.get(i, []).filter(func(k): return nodes[k][4].has("leaf"))
	for k in leaves.size():      # 一列排满 LEAF_ROWS 行，就在右边另起一列
		if k % LEAF_ROWS == 0:
			w += NODE_GAP.x if w > 0.0 else 0.0
			mids.append(x + w + NODE.x * 0.5)
			w += NODE.x
		chart_at[leaves[k]] = Rect2(x + w - NODE.x + LEAF_IN, y + NODE.y + NODE_GAP.y + (k % LEAF_ROWS) * (LEAF_H + LEAF_GAP), NODE.x - LEAF_IN, LEAF_H)
	for k in kids.get(i, []):
		if not nodes[k][4].has("leaf"):
			w += NODE_GAP.x if w > 0.0 else 0.0
			w += _lay_node(nodes, kids, k, x + w, depth + 1)
			mids.append(chart_at[k].get_center().x)
	w = maxf(w, NODE.x)
	var mid: float = x + w * 0.5 if mids.is_empty() else (mids[0] + mids[-1]) * 0.5
	chart_at[i] = Rect2(roundf(mid - NODE.x * 0.5), y, NODE.x, NODE.y)
	return w


func _draw_chart() -> void:
	var nodes: Array = snap.get("chart", [])
	if nodes.size() != chart_at.size():
		return
	UI.pose(chart_art, Vector2.ZERO, Vector2(chart_k, chart_k))
	var kids := {}
	for i in nodes.size():
		if nodes[i][0] != -1:
			kids.get_or_add(nodes[i][0], []).append(i)
	for i in kids:      # 线：从上面那一项的底边下来，横着分开，再落到每一项的顶边
		var from: Rect2 = chart_at[i]
		var bus := from.end.y + NODE_GAP.y * 0.5
		var cx := from.get_center().x
		var span := [cx, cx]
		for k in kids[i]:
			var r: Rect2 = chart_at[k]
			var at_x := r.get_center().x
			if nodes[k][4].has("leaf"):      # 一列左边的那根线，从上面一直串到这一行
				at_x = r.position.x - LEAF_IN + 6.0
				chart_art.draw_line(Vector2(at_x, r.get_center().y), Vector2(r.position.x, r.get_center().y), UI.WHITE, 2.0)
				chart_art.draw_line(Vector2(at_x, bus), Vector2(at_x, r.get_center().y + 1.0), UI.WHITE, 2.0)
			else:
				chart_art.draw_line(Vector2(at_x, bus), Vector2(at_x, r.position.y), UI.WHITE, 2.0)
			span = [minf(span[0], at_x), maxf(span[1], at_x)]
		chart_art.draw_line(Vector2(cx, from.end.y), Vector2(cx, bus), UI.WHITE, 2.0)
		chart_art.draw_line(Vector2(span[0] - 1.0, bus), Vector2(span[1] + 1.0, bus), UI.WHITE, 2.0)
	for i in nodes.size():
		_draw_chart_node(nodes[i], chart_at[i])
	UI.unpose(chart_art)


## 树上的一项：色条是种类的颜色、写名字，卡身黑 = 你的、浅灰 = 不知情的人手；暴露了的画警告条纹。和桌上的卡同一套画法，只是小
func _draw_chart_node(n: Array, r: Rect2) -> void:
	var look: Dictionary = n[4]
	var hue := UI.kind((Defs.CAUSE_LOOK if look.has("cause") else Defs.CARDS[n[1]]).kind)
	var paper := UI.STAFF if look.has("staff") else UI.TILE
	var ink := UI.WHITE if paper == UI.TILE else UI.BLACK
	var pic: String = Icons.SPECIAL["cause"] if look.has("cause") else Icons.of_card(n[3][0], n[2], n[3][1])
	var red := UI.kind("event")
	if look.has("leaf"):      # 一列里的一行：左边一块颜色画图标，右边写名字
		var hot_w: float = UI.WARN_W * 2.0 if look.has("hot") else 0.0
		UI.fill(chart_art, r, paper, UI.R_CHIP)
		UI.fill(chart_art, Rect2(r.position, Vector2.ONE * r.size.y), hue, UI.R_CHIP)
		Icons.draw(chart_art, pic, r.position + Vector2(4, 4), r.size.y - 8.0, UI.BLACK)
		UI.write(chart_art, r.position + Vector2(r.size.y + 6.0, 16.0), _trim(_t(n[2]), UI.F_NOTE, r.size.x - r.size.y - 10.0 - hot_w), UI.F_NOTE, true, ink)
		if hot_w > 0.0:
			UI.hazard(chart_art, Rect2(r.end.x - hot_w, r.position.y, hot_w, r.size.y), red, UI.BLACK)
		return
	UI.fill(chart_art, Rect2(r.position.x, r.position.y + UI.R_CARD, r.size.x, r.size.y - UI.R_CARD), paper)
	UI.cap(chart_art, Rect2(r.position, Vector2(r.size.x, NODE_CAP)), hue)
	UI.write(chart_art, r.position + Vector2(CPAD, 15.0), _trim(_t(n[2]), UI.F_BODY, r.size.x - CPAD * 2.0 - PIC_STRIP - 2.0), UI.F_BODY, true, UI.BLACK)
	Icons.draw(chart_art, pic, Vector2(r.end.x - CPAD - PIC_STRIP + 2.0, r.position.y + (NODE_CAP - PIC_STRIP) * 0.5), PIC_STRIP, UI.BLACK)
	var body := Rect2(r.position + Vector2(0, NODE_CAP), r.size - Vector2(0, NODE_CAP))
	if look.has("hot"):
		UI.hazard(chart_art, body, red, UI.BLACK)
	var edge: float = UI.WARN_W + 4.0 if look.has("hot") else CPAD
	if not n[3][2].is_empty():
		Icons.row(chart_art, body.position + Vector2(edge, (body.size.y - TIGHT) * 0.5), n[3][2][0], r.size.x - edge * 2.0, TIGHT, 0.0, UI.F_BODY, ink)

	if _changed("done", snap.done):
		if snap.done:
			result_label.text = Loc.t("ui.done_jobs", [snap.solved])
			result_title.text = Loc.t("ui." + snap.result)
			result_tile.reveal()
		elif result_tile.visible:
			result_tile.dismiss()



## 左栏的数排成一行两个，只排眼下有的
func _lay_stats(on: Array) -> void:
	for k in STAT_NAMES:
		var i := on.find(k)
		for c in stats[k]:
			c.visible = i != -1
		if i != -1:
			stats[k][0].position = Vector2(CELL * 2.0 * (i % 2), (_stat_h() + UI.PAD) * floorf(i / 2.0))
			stats[k][1].position = stats[k][0].position + Vector2(0, UI.F_TITLE + 8.0)
	var lines := ceilf(on.size() / 2.0)
	stat_row.custom_minimum_size = Vector2(UI.INNER, _stat_h() * lines + UI.PAD * (lines - 1.0))


func _stat_h() -> float:
	return UI.F_TITLE + 8.0 + UI.F_NOTE


## 左栏一个数占的地方，画面坐标
func _stat_rect(k: String) -> Rect2:
	return Rect2(stats[k][0].global_position, Vector2(CELL * 2.0 - 16.0, _stat_h() + 4.0))


## 鼠标停在左栏的一个数上：旁边展开它的说明；移开就收
func _update_tip() -> void:
	var at := get_viewport().get_mouse_position()
	var on := "ui." + tip_on if tip_on != "" else ""
	for k in STAT_NAMES:
		if stats[k][0].is_visible_in_tree() and _stat_rect(k).grow(6.0).has_point(at):
			on = k
	var was: String = shown.get("tip_on", "")
	var lines: Array = snap.get("tips", {}).get(on.trim_prefix("ui."), [])
	if lines.is_empty():
		on = ""
	shown.tip_on = on
	if on == "":
		if was != "":
			tip_tile.dismiss()
		return
	if _changed("tip", [on, lines, Loc.lang]):
		tip_tile.clear()
		for i in lines.size():
			_text(tip_tile, _t(lines[i]), UI.F_BODY, i == 0, i > 0)
		tip_tile.reset_size()
	tip_tile.position = Vector2(stat_tile.get_global_rect().end.x + UI.GAP, stat_tile.global_position.y)
	if on != was:
		tip_tile.reveal()


## 有特工等着你取新名字：弹出面板，填着替他起好的那个，改不改都行
func _update_naming() -> void:
	var due: Array = snap.get("naming", []).filter(func(n): return n[1] == main.my_id())
	if not _changed("naming", due[0] if not due.is_empty() else []):
		return
	if due.is_empty():
		if name_tile.visible:
			name_tile.dismiss()
		return
	var n: Array = due[0]
	name_tile.clear()
	_text(name_tile, Loc.t("ui.name.note", [_t(n[2])]), UI.F_NOTE, false, true)
	_text(name_tile, Loc.t("ui.name.title"), UI.F_TITLE, true)
	var done := func(_t_ = ""): main.send("name", [int(n[0]), name_edit.text])
	name_edit = _line_edit()
	name_edit.text = _t(n[3]).left(Defs.NAME_MAX)
	name_edit.custom_minimum_size = Vector2(UI.INNER, 36)
	name_edit.text_submitted.connect(done)
	name_tile.body.add_child(name_edit)
	var ok := W.Btn.new(Loc.t("ui.name.ok"), done)
	ok.primary = true
	ok.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_tile.body.add_child(ok)
	name_tile.reveal()
	Snd.play("open")
	name_edit.grab_focus()
	name_edit.select_all()


## 填名字用的输入框：白底黑字
func _line_edit() -> LineEdit:
	var e := LineEdit.new()
	e.max_length = Defs.NAME_MAX
	for k in ["normal", "focus"]:
		var sb: StyleBoxFlat = UI.box(UI.WHITE, UI.R_CHIP).duplicate()
		sb.content_margin_left = 8
		e.add_theme_stylebox_override(k, sb)
	e.add_theme_color_override("font_color", UI.BLACK)
	e.add_theme_color_override("caret_color", UI.BLACK)
	e.add_theme_color_override("selection_color", UI.YELLOW)
	e.add_theme_color_override("font_selected_color", UI.BLACK)
	e.add_theme_font_size_override("font_size", UI.F_BODY)
	return e


## 卡上的说明：一行一条消息，译完以后一条里还可能有几行。
func _note_lines(note: String) -> Array:
	var out: Array = []
	for raw in note.split("\n"):
		out.append_array(_t(raw).split("\n"))
	return out


func _kind_name(kind: String) -> String:
	return Loc.t("kind.%s.name" % kind)


func _kind_help(kind: String) -> String:
	return Loc.t("kind.%s.help" % kind)


func _update_detail() -> void:
	if focus.is_empty() or not card_data.has(focus.cid):
		return
	var c: Array = card_data[focus.cid][0]
	var e: Dictionary = ex.get(c[0], {})
	var last: int = shown.get("detail", [-1])[0]
	if not _changed("detail", [c[0], c[1], c[5], c[6], c[7].map(func(r): return [r[2]]), e.get("icons", {}), e.get("title", ""), Loc.lang]):
		return
	var kind: String = _def_card(c).kind
	detail.clear()
	_heading(detail, _kind_name(kind) if not e.has("buzz") else Loc.t("buzz.sub"), _called(c))
	detail.body.get_child(0).color = UI.kind(kind)      # 类名用这一类的颜色，和卡顶上那一条对得上
	# 从上到下：现在怎么样、会什么、它认什么、怎么用、还不知道的事
	for line in _note_lines(c[5]):
		_text(detail, line, UI.F_BODY, true)
	if not e.get("icons", {}).is_empty():
		_pair(detail, Loc.t("ui.can" if c[1] == "person" else "ui.gives"), "　".join(e.icons.keys().map(func(k): return "%s %d" % [Loc.t("icon." + k), e.icons[k]])), 1, UI.F_BODY)
	if e.has("dots") and not e.has("unknown"):
		var takes: Array = [Loc.t("icon.cash")] if e.has("offer") else e.get("takes", Defs.accepts(c[1], str(c[9][1]))).map(func(k): return Loc.t("icon." + k))      # 和卡头上画的是同一张表
		_pair(detail, Loc.t("ui.takes"), "　".join(takes) + (" + " + Loc.t("method.kill.name") if e.has("foe") else ""), 1, UI.F_BODY)
	_space(detail)
	_text(detail, Loc.t("does." + e.does) if e.has("does") and (c[8] == 2 or e.has("offer") or (not e.has("dots") and c[1] != "org")) else ("" if e.has("offer") else Loc.t("kind.individual.sent") if e.has("sent") and e.has("dots") and not e.has("unknown") else "" if e.has("sent") else Loc.t("kind.individual.foe") if e.has("foe") else _kind_help(kind) if not (c[1] == "person" and c[8] == 2) else Loc.t("kind.individual.own") if c[9][1] == Defs.AGENT else ""))      # 还不归你的组织：不讲它能干什么，讲怎么拿下
	if not c[7].is_empty():
		_space(detail)
	for row in c[7]:
		_pair(detail, _t(row[1]), (Loc.t("ui.lock_q", [Loc.t("icon." + row[4][0]), row[4][1]]) if row[2] == "lock" else Loc.t("ui.empty_q")), 1, UI.F_BODY)
	if c[0] != last:
		detail.refresh()


# ---------------------------------------------------------------- 每帧

func _process(delta: float) -> void:
	clock += delta
	if not incoming.is_empty():
		snap = incoming
		ex_was = ex
		ex = snap.get("ex", {})
		incoming = {}
	_update_hud()
	if snap.is_empty():
		return
	var wp := _mouse_world()
	if snap.t < last_t:      # 换了一个世界：编号从头来过，上一局的东西不接着动
		for m in [disp, spots, card_at, card_data, looks, born, slip, rest, seat, lift, pop, flips, renames, ghosts, anims, mats, acts, trails]:
			m.clear()
		buzz = {}
		banner = {}
		was_links = []
		was_boards = {}
		fx_seen = -1
	last_t = snap.t

	# 一次性效果（先处理，飞出来的卡要从那张卡的位置出发）
	var fly_from := {}        # 牌摞的位置 -> 从哪儿飞来
	var out_from := {}        # cid -> 从哪张卡里出来
	var into := {}            # cid -> 收进哪张卡
	cuts.clear()
	for f in snap.fx:
		if f[0] > fx_seen:
			if fx_seen >= 0:
				if f[1] == "fly":
					fly_from[f[3]] = f[2]
				elif f[1] == "in" or f[1] == "out":
					for id in f[4].split(","):
						(into if f[1] == "in" else out_from)[int(id)] = f[2]
				elif f[1] == "name":         # 特工换了名字：先划掉旧的，再翻面
					var who := int(f[4].get_slice("|", 0))
					if card_data.has(who):
						var before: Array = card_data[who][0].duplicate()
						before[6] = f[4].substr(f[4].find("|") + 1)
						renames[who] = [clock, before[6]]
						flips[who] = [clock + UI.T_STRIKE, before]
				elif f[1] == "act":
					var whom := int(f[4].get_slice("|", 1))
					acts.append({"kind": f[4].get_slice("|", 0), "cid": whom, "at": f[2], "t": clock})
					cuts[whom] = acts[-1].kind
				elif f[1] == "buzz":         # 热点来了：横幅报一声，镜头过去一次
					banner = {"key": f[4], "title": "@buzz.%s.name" % f[4], "text": "@buzz.sub", "at": snap.boards.get(BUZZ_ID, Rect2(f[2], CARD)), "t": clock, "go": true}
				elif f[1] == "scout":        # 排查的人动身去下一张：路上留一串脚印
					walks.append({"a": f[2], "b": f[3], "t": clock})
				elif f[1] == "shot":         # 猎手小屋开了一枪：一道红线打过去，慢慢淡掉
					trails.append({"a": f[2], "b": f[3], "cid": -1, "hue": UI.ACT.kill, "t": clock})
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
	acts = acts.filter(func(a): return clock - a.t < UI.T_ACT)
	trails = trails.filter(func(d): return clock - d.t < UI.T_TRAIL)
	walks = walks.filter(func(d): return clock - d.t < UI.T_WALK)
	hinted.clear()
	for h in snap.get("hints", []):
		if h[1] == "card":
			hinted[h[0]] = true

	if banner.get("go", false) and not panning and g.is_empty():      # 手上正拿着东西、正在拖画面：等松手再过去；横幅收了还没松手就算了
		banner.go = false
		pan_to = _into_view(banner.at)
	if pan_to != null:
		if panning or not g.is_empty():
			pan_to = null
		else:
			cam.position = cam.position.lerp(pan_to, 1.0 - exp(-delta * 6.0))
			if cam.position.distance_to(pan_to) < 2.0:
				pan_to = null

	for id in mats.keys():
		if not snap.boards.has(id):
			mats.erase(id)
	for id in snap.boards:
		var want: Rect2 = snap.boards[id]
		if not g.is_empty() and g.kind == "zone" and g.id == id:
			want.position += wp - g.press
			mats[id] = want
		elif mats.has(id) and mats[id].position.distance_to(want.position) > 0.5:
			var k := minf(1.0, delta * 25.0)
			mats[id] = Rect2(mats[id].position.lerp(want.position, k), mats[id].size.lerp(want.size, k))
		else:
			mats[id] = want

	var seen := {}
	var jumps: Array = []      # 规则把哪几摞挪走了 [牌摞, 从哪儿]
	for s in snap.stacks:
		var target := Vector2(s.x, s.y)
		if s.h == 0 and spots.has(s.i) and disp.has(s.i) and spots[s.i] != target and disp[s.i].distance_to(target) >= UI.TRAIL_MIN:
			jumps.append([s, disp[s.i]])
		var sid: int = s.i
		seen[sid] = true
		if not disp.has(sid):
			disp[sid] = target
		elif s.h == main.my_id() and not g.is_empty() and g.kind == "drag":
			disp[sid] = wp - g.off      # 松手以后从手里的位置接着走
		else:
			disp[sid] = disp[sid].lerp(target, minf(1.0, delta * (25.0 if s.h != 0 else lerpf(25.0, 7.0, clampf((disp[sid].distance_to(target) - 200.0) / 900.0, 0.0, 1.0)))))
	spots.clear()
	for s in snap.stacks:
		spots[s.i] = Vector2(s.x, s.y)
	if jumps.size() == 1 or jumps.any(func(j): return (spots[j[0].i] - j[1]).distance_to(spots[jumps[0][0].i] - jumps[0][1]) > 2.0):      # 一起平移同样远的是整栏、整组在挪，不留线
		for j in jumps:
			for i in j[0].c.size():
				_trail(j[0].c[i][0], j[1] + Vector2(0, i * Defs.STRIP), spots[j[0].i] + Vector2(0, i * Defs.STRIP), j[0].c[i])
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
					_trail(cid, home + slip[cid], home, s.c[i])
			_settle(cid, home, s, i, delta)
			card_at[cid] = home + slip.get(cid, Vector2.ZERO)
			card_type[cid] = s.c[i][1]
			card_data[cid] = [s.c[i], s.w, i == s.c.size() - 1]
	if not sel.is_empty():
		sel.sids = sel.sids.filter(func(sid): return seen.has(sid))
	for cid in tide.keys():
		if not card_data.has(cid) or not ex.get(cid, {}).has("full"):
			tide.erase(cid)
	for s in snap.stacks:      # 整摞一起涨：刚投进去的那张接着原来的高度
		if ex.get(s.c[0][0], {}).has("full"):
			var was_up: float = s.c.reduce(func(n, c): return maxf(n, tide.get(c[0], 0.0)), 0.0) if s.c.size() > 1 else tide.get(s.c[0][0], 0.0)
			var up := lerpf(was_up, float(ex[s.c[0][0]].full), 1.0 - exp(-delta * 6.0))
			for c in s.c:
				tide[c[0]] = up
	_track_buzz()
	_track_changes()
	_track_gone(into)
	_track_raids()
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
	var want := _sift(wp)
	if want != sift:
		sift = want
		sift_t = clock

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
	marks.queue_redraw()


## 一张卡这一帧离自己的位置差多少、抬起来多少。
func _settle(cid: int, home: Vector2, s: Dictionary, i: int, delta: float) -> void:
	var now := [s.i, i]
	var held: bool = s.h != 0
	if was_at.has(cid) and seat.has(cid):
		if seat[cid] != now:      # 换了一摞，或者上面少了一张：从原来的地方滑过去
			slip[cid] = was_at[cid] - home
			if not held:
				_trail(cid, was_at[cid], home, s.c[i])
			if seat[cid][0] == s.i and i < seat[cid][1]:      # 上面有卡没了：等它退完再补位
				rest[cid] = clock + UI.T_GONE * 0.7
			if not held and seat[cid][0] != s.i and i > 0 and lift.get(cid, 0.0) > 0.5 and not anims.any(func(a): return a.kind == "land" and a.a == s.i):
				anims.append({"kind": "land", "a": s.i, "b": i, "type": "", "t": 0.0})
		elif held and i > 0:      # 拖着一摞走：越靠下的越跟不上
			var move: Vector2 = home + slip.get(cid, Vector2.ZERO) - was_at[cid]
			slip[cid] = (slip.get(cid, Vector2.ZERO) - move * minf(0.2 * i, 0.8)).limit_length(7.0 * i)
	seat[cid] = now
	if slip.has(cid) and clock >= maxf(born.get(cid, 0.0), rest.get(cid, 0.0)):
		var far := clampf((slip[cid].length() - 200.0) / 900.0, 0.0, 1.0)      # 飞得远的慢一点：眼睛跟得上
		slip[cid] *= exp(-delta * lerpf(13.0 if pop.has(cid) else 25.0, 7.0, far))
		if slip[cid].length() < 0.5:
			slip.erase(cid)
			rest.erase(cid)
	lift[cid] = lerpf(lift.get(cid, 0.0), 1.0 if held else 0.0, 1.0 - exp(-delta * 28.0))
	if lift[cid] < 0.01:
		lift.erase(cid)


## 飞得远的卡，身后留一条线，慢慢淡掉：看得出从哪儿来、到哪儿去
func _trail(cid: int, from: Vector2, to: Vector2, c: Array) -> void:
	if from.distance_to(to) >= UI.TRAIL_MIN:
		trails.append({"a": from + CARD * 0.5, "b": to + CARD * 0.5, "cid": cid, "hue": UI.kind(_def_card(c).kind), "t": clock})


## 上一帧还在、这一帧没了的东西：收进别处的缩过去，没了的合上，线和线索板退回去。
func _track_gone(into: Dictionary) -> void:
	var n := 0
	for cid in was:
		if card_data.has(cid):
			continue
		var d := {"kind": "gone", "t": clock + minf(n * UI.T_STAGGER, 0.3), "len": UI.T_GONE, "c": was[cid][0], "at": was_at[cid], "last": was[cid][2]}
		if ex_was.has(cid):
			d.ex = ex_was[cid]
		if into.has(cid):
			d.kind = "in"
			d.to = into[cid]
			d.len = lerpf(UI.T_FOLD, UI.T_FOLD * 2.0, clampf((d.to.distance_to(d.at) - UI.TRAIL_MIN) / 900.0, 0.0, 1.0))
			_trail(-1, d.at, d.to, d.c)
		elif cuts.has(cid) and HOW_GONE.has(cuts[cid]):
			d.kind = HOW_GONE[cuts[cid]]
			d.t = clock
			d.len = UI.T_CUT
		ghosts.append(d)
		n += 1
		for m in [slip, rest, seat, lift, pop, flips, renames]:
			m.erase(cid)
	var ids := {}
	for l in snap.links:
		ids[l[0]] = true
	for l in was_links:
		if not ids.has(l[0]) and was_at.has(l[1]) and was_at.has(l[2]):
			ghosts.append({"kind": "line", "t": clock, "len": UI.T_OUT, "yellow": l[4] == "ans", "ink": _ink(l),
				"pts": _curve(l, true, was_at) if l[4] != "run" else PackedVector2Array([was_at[l[1]] + CARD * 0.5, was_at[l[2]] + CARD * 0.5])})
	for id in was_boards:
		if not snap.boards.has(id) and not ghosts.any(func(d): return d.kind == "buzz" and d.t == clock):      # 热点有结果：框由收场那一段来收
			ghosts.append({"kind": "board", "t": clock, "len": UI.T_FOLD, "rect": was_boards[id]})


## 哪一件热点正开着、投到几成、还剩多久。没了就演收场
func _track_buzz() -> void:
	var now := {}
	for s in snap.stacks:
		var e: Dictionary = ex.get(s.c[0][0], {})
		if e.has("buzz"):
			now = {"key": str(e.buzz), "cid": int(s.c[0][0]), "full": float(tide.get(s.c[0][0], e.get("full", 0.0))), "left": float(e.get("fade", 1.0)),
				"since": buzz.since if buzz.get("cid", -1) == int(s.c[0][0]) else clock, "late": buzz.get("late", -1.0) if buzz.get("cid", -1) == int(s.c[0][0]) else -1.0}
			if now.late < 0.0 and now.full > 0.0 and now.left * Defs.BUZZ_TIME < UI.BUZZ_NEAR:      # 投了东西、快收场了：提醒一次
				now.late = clock
	if now.is_empty() and not buzz.is_empty():
		var how: String = cuts.get(buzz.cid, "")
		if how != "" and was_boards.has(BUZZ_ID):
			ghosts.append({"kind": "buzz", "t": clock, "len": UI.T_FINISH, "rect": was_boards[BUZZ_ID], "key": buzz.key, "won": how == "boom"})
			banner = {"key": buzz.key, "title": "@buzz.%s.name" % buzz.key, "text": "@log.buzz.%s.won" % buzz.key if how == "boom" and float(buzz.get("full", 0.0)) >= 1.0 else Loc.msg("log.buzz_part", ["@buzz.%s.name" % buzz.key]),
				"at": was_boards[BUZZ_ID], "t": clock, "won": how == "boom"}
		elif not banner.is_empty() and not banner.has("raid"):      # 过去了：还停着的横幅收走
			banner.t = minf(banner.t, clock - UI.T_BUZZ + UI.T_IN)
	buzz = now


## 有人来查你了：画面顶上的横幅报一声，写明来了几个、冲着谁，四边红一下。点横幅，镜头过去。
## 同一刻来几个只报一次；冲着事务所来的另有一句。接着存档、换世界时桌上本来就有的不报。
func _track_raids() -> void:
	var old := {}
	for l in was_links:
		old[l[0]] = true
	var came: Array = snap.links.filter(func(l): return l[4] == "aim" and not old.has(l[0]) and card_data.has(l[2]))
	if came.is_empty() or was.is_empty():
		return
	var whom: Array = []
	for l in came:
		var called: String = _called(card_data[l[2]][0])
		if not whom.has(called):
			whom.append(called)
	var home: bool = came.any(func(l): return snap.get("mine", []).any(func(m): return m[1] == l[2] and card_data.has(m[0]) and card_data[m[0]][0][9][1] == Defs.AGENT))
	raid_t = clock
	banner = {"key": "raid", "raid": true, "n": came.size(), "title": Loc.t("alert.raid.home" if home else "alert.raid", [came.size()]), "text": "　".join(whom),
		"at": Rect2(card_at[came[0][2]], CARD), "t": clock}


## 眼下要亮出来的是哪几样。按住 1 到 4：那一种属性。手上空着、鼠标停在别人一张还差点数的卡上：它认的那几样，和卡头上画的是同一张表。
func _sift(wp: Vector2) -> Array:
	sift_keyed = sift_pin != ""
	if sift_keyed:
		return [sift_pin]
	if get_viewport().gui_get_focus_owner() == null:
		for i in Defs.ICONS.size():
			if Input.is_physical_key_pressed(KEY_1 + i):
				sift_keyed = true
				return [Defs.ICONS.keys()[i]]
	if not g.is_empty():
		return []
	var hit := _hit(wp)
	if hit.is_empty() or not card_data.has(hit.cid):
		return []
	var top: Array = snap.stacks.filter(func(s): return s.c.any(func(c): return c[0] == hit.cid))[0].c[0]
	var e: Dictionary = ex.get(top[0], {})
	var price: Array = e.get("dots", [])
	if top[8] == 2 or price.is_empty() or int(price[0]) == 0 or int(price[0]) + int(price[1]) - int(price[2]) <= 0:
		return []
	return [] if e.has("unknown") else ["force"] if e.has("foe") else ["cash"] if e.has("offer") else e.get("takes", Defs.accepts(top[1], str(top[9][1])))


## 你的这张卡带不带眼下要亮出来的那几样
func _sifted(c: Array) -> bool:
	if c[1] == "cash":
		return sift.has("cash") and not ex.get(c[0], {}).get("marked", false)
	var icons: Dictionary = ex.get(c[0], {}).get("icons", {})
	return sift.any(func(k): return int(icons.get(k, 0)) > 0)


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
		now["m%d" % cid] = [c[1], c[8], c[9][1] if c[1] == "person" else ""]      # 人换了身份（待训 → 特工）也翻面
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
	if not g.is_empty() and g.kind == "zone" and g.sids.has(s.i):
		return disp.get(s.i, Vector2(s.x, s.y)) + (_mouse_world() - g.press)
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


## 能派出去的人右上角有图钉：从这里拉线出去 = 派他去查。
func _has_pin(cid: int, _type: String, _card_pos: Vector2) -> bool:
	return ex.get(cid, {}).get("go", false)


## 卡底第 k 张小牌的位置
func _chip_rect(card_pos: Vector2, k: int) -> Rect2:
	return Rect2(card_pos.x + CPAD + k * (CHIP.x + 2), card_pos.y + Defs.CARD_H - CHIP.y - CPAD, CHIP.x, CHIP.y)


## 拉线时松手在 wp：会查哪张卡的哪个问号。[cid, 问号]；这里查不了则 []。
func _yarn_target(wp: Vector2) -> Array:
	var hit := _hit(wp)
	if hit.is_empty() or not card_data.has(hit.cid):
		return []
	# 线拉到卡上就行，不用对准哪一个「?」：翻哪一个由点数从左到右填
	if ex.get(hit.cid, {}).get("wire", false) and hit.cid != g.get("a", -1):      # 你自己的一家组织：从特工拉线过去，这家归他管
		return [hit.cid, ""]
	return [hit.cid, ""] if _yarn_reach(g.get("a", -1), hit.cid) > 0 else []


## 从 who 拉线到 cid，他带的点数能翻开几个「?」：不带锁的谁都行，带锁的要他查得开
func _yarn_reach(who: int, cid: int) -> int:
	var e: Dictionary = ex.get(cid, {})
	var q := int(e.get("q", 0))
	if q <= 0 or who == cid:
		return 0
	var shut := int(e.dots[3]) if e.has("dots") and e.dots.size() > 3 else 0
	var pts := 0
	for k in ex.get(who, {}).get("icons", {}):
		pts += int(ex[who].icons[k])
	return mini(pts, q - (0 if _opens(who, cid) else shut))


## 卡底第 k 张收在里面的卡，一共 n 张。太多就挤一挤，不伸到卡外面。
func _badge_rect(card_pos: Vector2, k: int, n: int) -> Rect2:
	return Rect2(card_pos.x + CPAD + k * minf(BADGE + 2, (ROOM - BADGE) / maxi(1, n - 1)), card_pos.y + Defs.CARD_H - BADGE - CPAD, BADGE, BADGE)


## 小项一共排几行、每行有什么。卡底有收在里面的卡（inside 张）、小牌（chips 张）或剩余时间那一条（bar）时，只排到它们上面为止；
## 排不下就排密一档（line_size），再排不下就把最后两行并成一行。
static func lines(rows: Array, inside: int, chips: int, bar := false) -> Array:
	var low := Defs.CARD_H - CPAD - (CHIP.y if chips > 0 else (BADGE if inside > 0 else (8.0 if bar else 0.0)))
	var most := maxi(1, floori((low - ITEM_Y - ITEM) / ITEM_H) + 1)
	if rows.size() > most:
		most = maxi(most, floori((low - ITEM_Y - TIGHT) / TIGHT_H) + 1)
	var out := rows.duplicate()
	while out.size() > most:
		var tail: Array = out.pop_back()
		out[-1] = out[-1] + tail
	return out


## n 行小项的图标多大、行距多少：三行起排密一档
static func line_size(n: int) -> Array:
	return [ITEM, ITEM_H] if n <= 2 else [TIGHT, TIGHT_H]


## 特殊的卡：图案画多大，左边空出来的地方小项怎么排（最多两行）。实在排不下就是 []，照普通的卡画
static func beside(rows: Array) -> Array:
	var items: Array = []
	for row in rows:
		items.append_array(row)
	for size in [PIC_BIG, PIC_MID]:
		var room: float = ROOM - size - 4.0
		var out: Array = []
		for it in items:
			if not out.is_empty() and Icons.layout(out[-1] + [it], room, ITEM, 0.0, UI.F_BODY)[0] == ITEM and Icons.layout(out[-1] + [it], room, ITEM, 0.0, UI.F_BODY)[3] <= room:
				out[-1].append(it)
			else:
				out.append([it])
		if out.size() <= 2 and out.all(func(row): return Icons.layout(row, room, ITEM, 0.0, UI.F_BODY)[3] <= room):
			return [size, out]
	return []


## 栏的标题占的地方：按住它拖，整栏跟着走
func _title_rect(id: int) -> Rect2:
	var r: Rect2 = mats[id]
	return Rect2(r.position + Vector2(16, 16), Vector2(UI.width(_t(snap.btitle.get(id, "")), UI.F_HEAD, true), UI.F_HEAD)).grow(8.0)


func _title_at(wp: Vector2) -> int:
	for id in mats:
		if snap.btitle.has(id) and _title_rect(id).has_point(wp) and _hit(wp).is_empty():
			return id
	return -1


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
			if event.pressed and log_tile.visible and log_tile.get_global_rect().has_point(event.position):      # 点最近那几条：打开全部
				_toggle_book()
			elif event.pressed and not banner.is_empty() and _banner_rect().has_point(event.position):
				pan_to = _into_view(banner.at)
				banner = {}
				Snd.play("press")
			elif event.pressed and arrows.any(func(w): return w[0].has_point(event.position)):      # 点画面边上的箭头：镜头到被盯上的那张卡
				var to: Array = arrows.filter(func(w): return w[0].has_point(event.position))[0]
				pan_to = _into_view(Rect2(to[1] - CARD * 0.5, CARD))
				Snd.play("press")
			elif event.pressed:
				_press()
			else:
				_release()
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.button_index == MOUSE_BUTTON_MIDDLE:      # 中键点一张卡（没拖动）：标记它，它那家组织收起时留在桌上
				if event.pressed:
					mid_from = event.position
				elif mid_from.distance_to(event.position) < 6.0 and not snap.is_empty() and snap.result == "":
					var hit := _hit(_mouse_world())
					if not hit.is_empty():
						main.send("mark", hit.cid)
			panning = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(1.1)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0 / 1.1)
	elif event is InputEventMouseMotion:
		if panning:
			cam.position -= event.relative / cam.zoom.x
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			main.send("pause")
		elif event.keycode == KEY_H:
			_toggle_help()
		elif event.keycode == KEY_L:
			_toggle_book()
		elif event.keycode == KEY_F1:
			toggle_debug()
		elif event.keycode == KEY_F2:
			_rename()
		elif event.keycode == KEY_F3:
			export_journal()


## 给指着的那张卡起名字（你的特工、你的组织）：卡上出一个输入框，回车定
var namer: LineEdit

func _rename() -> void:
	if focus.is_empty() or not ex.get(focus.cid, {}).get("names", false) or not card_at.has(focus.cid):
		return
	if namer == null:
		namer = _line_edit()
		namer.text_submitted.connect(func(t: String):
			main.send("name", [int(namer.get_meta("cid")), t])
			namer.hide())
		namer.focus_exited.connect(func(): namer.hide())
		hud.add_child(namer)
	namer.set_meta("cid", focus.cid)
	namer.text = ""
	namer.position = get_viewport().get_canvas_transform() * card_at[focus.cid]
	namer.size = Vector2(maxf(160.0, Defs.CARD_W * cam.zoom.x), 36)
	namer.show()
	namer.grab_focus()


func _zoom(f: float) -> void:
	var z := clampf(cam.zoom.x * f, UI.MIN_ZOOM, 2.0)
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
	if snap.is_empty() or snap.result != "":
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
		var cp: Vector2 = hit.pos
		if _has_pin(hit.cid, hit.type, cp) and (cp + PIN_OFF).distance_to(wp) <= PIN_R + 4.0:
			g = {"kind": "yarn", "a": hit.cid}
			return
		_start_drag(hit, wp)
		# 能打开的卡：按下后没怎么动就松手 = 点一下
		if _def(hit.type).get("open", false) or ex.get(hit.cid, {}).get("tap", false):      # 收纳的卡也是点一下：弹出一张
			g.click = hit.cid
			g.press = wp
		return
	sel = {}
	var zone := _title_at(wp)
	if zone != -1:      # 按住栏的标题：栏和上面的卡一起走
		var on: Rect2 = snap.boards[zone]
		g = {"kind": "zone", "id": zone, "press": wp, "sids": snap.stacks.filter(func(s): return s.h == 0 and s.c[0][1] != "job" \
			and not ex.get(s.c[0][0], {}).has("pick") and on.has_point(Vector2(s.x, s.y) + CARD * 0.5)).map(func(s): return s.i)}
		Snd.play("pick", wp)
		return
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
		"zone":
			var by: Vector2 = wp - g.press
			for sid in g.sids:
				if disp.has(sid):
					disp[sid] += by
			if by.length() > CLICK_SLOP:
				main.send("zone", [g.id, by])
			Snd.play("drop", wp)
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
					if r.intersects(_stack_rect(s)):
						sids.append(s.i)
				sel = {"rect": r, "sids": sids}
	g = {}


# ---------------------------------------------------------------- 绘制
# 卡的底色只有三种意思：黑 = 外面的人和东西，白 = 你的，黄 = 现在要用它。

const CARD := Vector2(Defs.CARD_W, Defs.CARD_H)
const PIC := 26.0          # 右上角的图标
const PIC_BIG := 52.0      # 卡上没有别的东西时，图标放大
const PIC_MID := 40.0      # 特殊的卡，小项多的时候图案小一档
const PIC_FLOOD := 36.0    # 整列染色的卡，图案多大
const RANK_LOOK := ["plain", "plate", "flood"]      # 方法 1、2、3 级：只有图案、图案垫一块颜色、右边整列都是颜色。不用点，点只表示价（作者 2026-12-29）
const PIC_STRIP := 16.0    # 叠在摞里时，色条右边的图标
const ITEM := 18.0         # 小项的图标：四种本事画在这里，要认得清
const ITEM_H := 21.0
const TIGHT := 16.0        # 三行起：小项排密一档
const TIGHT_H := 17.0
const ITEM_Y := 57.0      # 第一行小项离卡顶多远
const ITEM_COL := 44.0     # 小项一格多宽
const TICKING := ["time", "hurt"]      # 倒计时每秒都在变，不算“变了”
const LIFT_SHADE := 8.0
const BUZZ_ID := 3            # 热点那一栏的编号
const HOW_GONE := {"kill": "cut", "purge": "burn", "blast": "burst", "boom": "burst", "flop": "ash"}      # 被除掉的劈成两半，清洗的烧掉，炸掉的碎开；热点中了也碎开，落空的褪成灰再碎
const NEAR_END := 0.6      # 来人查到这么多成，他盯上的那一片开始发红
const DOT := 5.0           # 价的一个点
const CPAD := 8.0          # 卡的内边距：卡上所有字和小牌的左边线
const TAG_GAP := 5.0       # 称号的黑牌和后面的名字隔多远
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
## 卡上怎么称呼：有称号的是“【称号】名字”
func _called(c: Array) -> String:
	var e: Dictionary = ex.get(c[0], {})
	return Loc.t("title.fmt", [_t(e.title), _t(c[6])]) if e.has("title") else _t(c[6])


func _fit(text: String, room: float) -> int:
	for size in [UI.F_HEAD, UI.F_BODY]:
		if UI.width(text, size, true) <= room:
			return size
	return UI.F_NOTE


## 最小一档还放不下的名字：截短加省略号，全名在右上的说明里。
## 把一行字折成最多 n 行，每行不超过 room 宽；最后一行放不下就截断
func _wrap(text: String, size: int, room: float, n: int) -> Array:
	var out: Array = []
	var line := ""
	for word in text.replace("·", " ").split(" ", false):      # 先在空格和间隔号处折（间隔号不画）；一个词自己就太长，再按字折
		var joined: String = word if line == "" else line + " " + word
		if UI.width(joined, size, true) <= room:
			line = joined
			continue
		if line != "":
			out.append(line)
		line = ""
		for ch in word:
			if line != "" and UI.width(line + ch, size, true) > room:
				out.append(line)
				line = ""
			line += ch
	if line != "":
		out.append(line)
	if out.size() > n:
		out[n - 1] = _trim(out[n - 1] + out[n], size, room)
		out.resize(n)
	return out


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


## 查明的线。一头是你的人的线，平时不画（板上那张卡的价旁边有个小人），拿起他、或者鼠标停在哪一头时才亮出来：
## 他能带人进那张卡（规则第 3 句）。别人之间的线淡一些，不抢眼。
func _tie(l: Array) -> void:
	var pts := _curve(l)
	if l[4] == "ans":
		_track(pts, true)
	elif _inside(l):
		if _handy(l):
			draw_polyline(pts, UI.PAGE, 6.0, true)
			draw_polyline(pts, UI.WHITE, 3.0, true)
	else:
		draw_polyline(pts, Color(UI.WHITE, UI.OFF if not _focused(l) else 1.0), 2.0, true)


func _inside(l: Array) -> bool:
	return card_data.has(l[1]) and card_data.has(l[2]) and (card_data[l[1]][0][8] == 2 or card_data[l[2]][0][8] == 2)


## 线上的字：答案、来找你的人一直写着，别的只在鼠标停在哪一头时写
func _named(l: Array) -> bool:
	return l[4] != "yes" or _focused(l)


## 一头是你的人的线，现在要不要亮出来
func _handy(l: Array) -> bool:
	if l[4] != "yes" or not _inside(l):
		return true
	if not g.is_empty() and g.kind == "drag":
		for s in snap.stacks:
			if s.h == main.my_id():
				return s.c.any(func(c): return c[0] == l[1] or c[0] == l[2])
	return _focused(l)


func _focused(l: Array) -> bool:
	return not focus.is_empty() and (l[1] == focus.cid or l[2] == focus.cid)


func _track(pts: PackedVector2Array, yellow: bool, ink := UI.WHITE) -> void:
	if yellow:      # 拉线时会经过白卡，外面包一圈黑
		draw_polyline(pts, UI.BLACK, 6.0, true)
	draw_polyline(pts, UI.YELLOW if yellow else ink, 3.0 if yellow else 2.0, true)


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


## 线的颜色：来查你的人伸过来的是红的，和暴露的卡那圈条纹同一个红（作者 2026-12-30）；别的是白的
static func _ink(l: Array) -> Color:
	return UI.kind("event") if l[4] == "aim" else UI.WHITE


## 这根线是哪一种（快照的第七项，table_state.gd 的 _line_of、_aim_of）
static func _style(l: Array) -> String:
	return str(l[6]) if l.size() > 6 else ""


## 线上离起点 d 远的那一点
static func _along(pts: PackedVector2Array, d: float) -> Vector2:
	return pts[0] + (pts[-1] - pts[0]).normalized() * d


## 你拉的线。平常的：白细线，黄粗线是查到哪儿了。
## 查得快的（"fast"）：没查到的那一截上一排黄箭头往前赶。查明来人的（"hunt"）：没查到的那一截是往前走的虚线
func _draw_run(a: Vector2, b: Vector2, k: float, style: String) -> void:
	var head := a.lerp(b, k)
	var dir := (b - a).normalized()
	var rest := head.distance_to(b)
	if style == "hunt":
		var skip := fposmod(clock * UI.LINE_FLOW * 0.5, 16.0)
		if rest > skip:
			draw_dashed_line(head + dir * skip, b, UI.WHITE, 2.0, 8.0)
	else:
		draw_line(a, b, UI.WHITE, 2.0, true)
	draw_line(a, head, UI.YELLOW, 6.0, true)
	if style == "fast":
		var side := dir.orthogonal()
		for i in int(rest / UI.LINE_GAP) + 1:
			var d := fposmod(i * UI.LINE_GAP + clock * UI.LINE_FLOW * 2.0, maxf(rest, 1.0))
			var tip := head + dir * d
			var wing := PackedVector2Array([tip - dir * 7.0 + side * 7.0, tip, tip - dir * 7.0 - side * 7.0])
			draw_polyline(wing, UI.BLACK, 6.0, true)
			draw_polyline(wing, UI.YELLOW, 3.0, true)


## 狙击手的准星：套在他瞄着的那张卡上，画在卡的上面。刚来时大，越查越小，缩到头就开枪
func _draw_sights(links: Array) -> void:
	for l in links:
		if l[4] != "aim" or _style(l) != "snipe":
			continue
		var mid := _center(l[2])
		var r: float = UI.SCAN_R * lerpf(UI.AIM_WIDE, 1.0, clampf(l[3], 0.0, 1.0))
		draw_arc(mid, r, 0.0, TAU, 40, UI.PAGE, 6.0, true)
		draw_arc(mid, r, 0.0, TAU, 40, UI.ACT.kill, 3.0, true)
		for k in 4:
			var out := Vector2.from_angle(k * PI * 0.5)
			draw_line(mid + out * (r - 8.0), mid + out * (r + 10.0), UI.PAGE, 5.0)
			draw_line(mid + out * (r - 8.0), mid + out * (r + 10.0), UI.ACT.kill, 2.0)
		_dot(mid, 5.0, UI.ACT.kill, UI.PAGE)


## 一张卡冲着另一张去。黄色只给你能动的东西，所以不是黄的。粗的那一截从事态往它盯上的卡走，走到头就动手。
func _draw_point(l: Array) -> void:
	var pts := _curve(l)
	var style := _style(l)
	var jam: bool = style == "jam"
	if jam:      # 他查的卡在干扰圈里（作者 2027-01-01：“线改成无线电扰动一样的感觉。线上有一些格子在波动”）
		# 线是一道往前走的电波，一团一团地起伏；线上隔一段一个小方格，跟着波一格一格地上下跳，明暗不齐
		var red: Color = _ink(l).darkened(UI.JAM_DARK)      # 红得暗一些：他慢下来了（作者 2027-01-01）
		var a := pts[0]
		var way := pts[-1] - a
		var far := way.length()
		var dir := way / maxf(far, 1.0)
		var side := dir.orthogonal()
		var wave := func(d: float) -> float:
			var ends := minf(minf(d, far - d) / 40.0, 1.0)      # 两头收住，接在卡边上
			var pack := 0.35 + 0.65 * absf(sin(d * 0.012 - clock * 1.7))      # 一团一团
			return sin(d * 0.19 - clock * 9.0) * UI.JAM_WAVE * pack * ends
		var line := PackedVector2Array()
		var n := maxi(2, int(far / 4.0))
		for k in n + 1:
			var d := far * k / n
			line.append(a + dir * d + side * wave.call(d))
		draw_polyline(line, UI.PAGE, 5.0, true)
		draw_polyline(line, red, 2.0, true)
		if l[3] > 0.0:
			var done := line.slice(0, maxi(2, int(n * l[3]) + 1))
			draw_polyline(done, UI.PAGE, 8.0, true)
			draw_polyline(done, red, 5.0, true)
		var beat := floorf(clock / UI.JAM_TICK)
		var cell := UI.JAM_CELL
		for k in int(far / (cell * 2.5)):
			var d := cell * 2.5 * (k + 0.5)
			var lift: float = snappedf(wave.call(d) * 2.2, cell)      # 一格一格地跳
			var lit: float = fposmod(sin(k * 127.1 + beat * 311.7 + l[0] * 17.0) * 43758.5453, 1.0)
			var box := Rect2(a + dir * d + side * lift - Vector2(cell, cell) * 0.5, Vector2(cell, cell))
			draw_set_transform(box.get_center(), dir.angle())
			var r := Rect2(-Vector2(cell, cell) * 0.5, Vector2(cell, cell))
			draw_rect(r, UI.PAGE)
			if lit > 0.45:
				draw_rect(r.grow(-1.0), Color(UI.KIND.equipment, 0.55 + 0.45 * lit))
			else:
				draw_rect(r.grow(-1.5), Color(UI.KIND.equipment, 0.7), false, 1.5)
			draw_set_transform(Vector2.ZERO)
		_dot(pts[-1], 8.0, red, UI.PAGE)
		return
	if style == "snipe":      # 狙击手：一根细细的瞄准线，不带进度；进度看套在目标上的准星（画在卡的上面，见 _draw_sights）
		draw_polyline(pts, UI.PAGE, 4.0, true)
		draw_polyline(pts, _ink(l), 1.5, true)
		var glint := _along(pts, fposmod(clock * UI.LINE_FLOW * 4.0, maxf(pts[0].distance_to(pts[-1]), 1.0)))      # 一点亮光顺着线打过去
		draw_circle(glint, 3.0, UI.WHITE)
		return
	if style == "hack":      # 黑客：线还是那根红线，一个个小块从你的东西那头往他那头走：他在往回吸
		draw_polyline(pts, UI.PAGE, 5.0, true)
		draw_polyline(pts, _ink(l), 2.0, true)
		if l[3] > 0.0:
			var took := _part(_curve(l, true), l[3])
			draw_polyline(took, UI.PAGE, 9.0, true)
			draw_polyline(took, _ink(l), 6.0, true)
		var span := pts[0].distance_to(pts[-1])
		var turn := (pts[-1] - pts[0]).angle()
		for k in int(span / UI.LINE_GAP):
			var d := span - fposmod(k * UI.LINE_GAP + clock * UI.LINE_FLOW, span)
			draw_set_transform(_along(pts, d), turn)
			draw_rect(Rect2(-5.0, -5.0, 10.0, 10.0), UI.PAGE)
			draw_rect(Rect2(-3.5, -3.5, 7.0, 7.0), UI.WHITE)
			draw_set_transform(Vector2.ZERO)
		_dot(pts[-1], 8.0, _ink(l), UI.PAGE)
		return
	if style == "bomb":      # 爆破手：一根引线。烧过的一截暗下去，没烧的是虚线，烧到哪儿哪儿有一点火星
		var whole := _curve(l, true)
		var burnt := _part(whole, l[3])
		draw_polyline(pts, UI.PAGE, 5.0, true)
		draw_dashed_line(pts[0], pts[-1], _ink(l), 3.0, 8.0)
		draw_polyline(burnt, UI.PAGE, 5.0, true)
		draw_polyline(burnt, _ink(l).darkened(UI.JAM_DARK), 3.0, true)
		var head := burnt[-1]
		var tick := floorf(clock / UI.JAM_TICK)
		for k in 5:
			var ray := Vector2.from_angle(fposmod(sin(k * 127.1 + tick * 311.7) * 43758.5453, 1.0) * TAU)
			draw_line(head + ray * 4.0, head + ray * (9.0 + 7.0 * fposmod(sin(k * 91.7 + tick * 57.3) * 43758.5453, 1.0)), UI.ACT.blast, 2.0, true)
		_dot(head, 6.0, UI.ACT.blast, UI.PAGE)
		_dot(pts[-1], 8.0, _ink(l), UI.PAGE)
		return
	draw_polyline(pts, UI.PAGE, 5.0, true)      # 从白卡上面过时，外面有一条缝才看得见
	_track(pts, false, _ink(l))
	if l[4] == "aim":
		if l[3] > 0.0:
			var done := _part(_curve(l, true), l[3])
			draw_polyline(done, UI.PAGE, 9.0, true)
			draw_polyline(done, _ink(l), 6.0, true)
		_dot(pts[-1], 8.0, _ink(l), UI.PAGE)


## 线上的字放在哪儿：从线的中间往两头找，第一个不压住卡、也不压住别的字的地方。
## 牌没动就不重算。
func _place_tags(links: Array) -> void:
	var now := hash([card_at, links.map(func(l): return [l[0], l[4], l[5], _named(l)]), Loc.lang])
	if now == tags_key:
		return
	tags_key = now
	tags.clear()
	var solid: Array = []
	for cid in card_at:
		solid.append(Rect2(card_at[cid], CARD))
	for l in links:
		if l[4] == "run" or l[5] == "" or not _named(l):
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
	var lit := _title_at(wp) if g.is_empty() else int(g.id) if g.kind == "zone" else -1
	var order: Array = mats.keys()
	order.sort_custom(func(a, b): return (a if a != lit else 99) < (b if b != lit else 99))      # 正拖着的那一栏在最上面
	for id in order:
		var r: Rect2 = mats[id]
		var t := _since("b%d" % id)
		if t >= UI.T_IN:      # 栏压着栏：中间留一条桌面底色的缝
			UI.fill(self, r.grow(2.0), UI.PAGE, UI.R_TILE + 2)
		if id == BUZZ_ID and not buzz.is_empty():      # 热点：每件有自己的框和画面。刚打开时四周亮一下
			var fresh := clock - float(buzz.since)
			if fresh < UI.T_ACT:
				UI.glow(self, r.grow(UI.ACT_R * (0.6 + 0.5 * UI.ease_out(fresh / UI.T_ACT))), Color(BuzzArt.hue(buzz.key), 0.8 * (1.0 - fresh / UI.T_ACT)))
			BuzzArt.frame(self, r, buzz.key, clock, buzz.full, buzz.left, UI.ease_out(t / UI.T_IN))
			for from in [buzz.since, buzz.since + 0.18, buzz.late if buzz.late >= 0.0 else clock]:      # 来的时候两圈光，快收场时一圈
				var k := UI.ease_out((clock - from) / 0.9)
				if k > 0.0 and k < 0.98:
					UI.ring(self, r, Color(BuzzArt.hue(buzz.key), snappedf(1.0 - k, 0.05)), roundf(60.0 * k), 4.0, UI.R_TILE)
			_w(r.position + Vector2(16, 16 + UI.F_HEAD * 0.88), _t(snap.btitle.get(id, "")), UI.F_HEAD, true,
				Color(UI.YELLOW if id == lit else BuzzArt.hue(buzz.key), UI.flicker(t / UI.T_IN - 0.4)))
			continue
		UI.fill(self, Rect2(r.position, Vector2(r.size.x * UI.ease_out(t / UI.T_IN), r.size.y)), UI.BOARD, UI.R_TILE)
		_w(r.position + Vector2(16, 16 + UI.F_HEAD * 0.88), _t(snap.btitle.get(id, "")), UI.F_HEAD, true,
			Color(UI.YELLOW if id == lit else UI.WHITE, UI.flicker(t / UI.T_IN - 0.4)))

	for g in snap.get("picks", []):      # 几样里留一样：框在一起，写明
		var pr: Rect2 = g[0].grow(12.0)
		pr.position.y -= UI.F_HEAD + 12.0
		pr.size.y += UI.F_HEAD + 12.0
		UI.fill(self, pr, UI.BOARD, UI.R_TILE)
		_w(pr.position + Vector2(12, 12 + UI.F_HEAD * 0.88), Loc.t("ui.pick_one"),
			UI.F_HEAD, true, UI.YELLOW)

	for d in ghosts:
		if d.kind == "buzz":
			BuzzArt.finish(self, d.rect, d.key, clock, d.won, _gone(d))
	_draw_heat()
	for d in trails:
		_draw_trail(d)
	for d in walks:
		_draw_walk(d)
	for j in snap.get("jams", []):      # 干扰圈：淡淡一片，外面一圈；亮着的那一段弧是还管多久
		_draw_jam(Vector2(j[0], j[1]), float(j[2]), float(j[3]), false)
	for cid in ex:
		if ex[cid].has("scout"):
			_draw_scan(int(ex[cid].scout))
		if ex[cid].has("aim") and card_at.has(cid) and card_at.has(int(ex[cid].aim)):      # 猎手小屋瞄着的人：一根红虚线，准星套在他身上
			var to := _center(int(ex[cid].aim))
			draw_dashed_line(_center(cid), to, UI.ACT.kill, 3.0, 14.0)
			draw_arc(to, UI.SCAN_R, 0.0, TAU, 32, UI.ACT.kill, 3.0, true)
			draw_line(to - Vector2(UI.SCAN_R * 1.4, 0.0), to + Vector2(UI.SCAN_R * 1.4, 0.0), UI.ACT.kill, 2.0)
			draw_line(to - Vector2(0.0, UI.SCAN_R * 1.4), to + Vector2(0.0, UI.SCAN_R * 1.4), UI.ACT.kill, 2.0)

	# 线在卡的下面，不压住卡上的字；线上的字和「停」在卡的上面
	var links: Array = snap.links.filter(func(l): return card_at.has(l[1]) and card_at.has(l[2]))
	if not focus.is_empty():      # 指着事务所或一名特工：画出特工都在事务所名下
		for m in snap.get("mine", []):
			if (focus.cid == m[0] or focus.cid == m[1]) and card_at.has(m[0]) and card_at.has(m[1]):
				links.append([-1000 - int(m[0]), m[0], m[1], -1.0, "tie", ""])
	for l in links:
		if l[4] == "run":
			var a := _edge(card_at[l[1]], _center(l[2]))
			var b := _edge(card_at[l[2]], _center(l[1]))
			_draw_run(a, b, clampf(l[3], 0.0, 1.0), _style(l))
		elif _points(l):
			_draw_point(l)
		else:
			_tie(l)
	for d in ghosts:
		if d.kind == "line":      # 线收回起点那一头
			_track(_part(d.pts, 1.0 - UI.ease_out(_gone(d))), d.yellow, d.ink)

	_place_tags(links)

	var ringed := false
	for s in _ordered():
		if s.h != 0 and not ringed:      # 在桌上的卡之上、手里的卡之下
			ringed = true
			_draw_drops()
		_draw_stack(s)
	for d in ghosts:
		if d.kind != "line" and d.kind != "board" and d.kind != "buzz":
			_draw_ghost(d)
	for a in acts:
		_draw_act(a)
	for j in snap.get("jams", []):      # 圈的边、杂波、电弧在卡的上面：圈里摆满了卡也看得见
		_draw_jam(Vector2(j[0], j[1]), float(j[2]), float(j[3]), true)
	_draw_sights(links)
	_draw_hints()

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
		elif tags.has(l[0]) and _named(l):
			var tag: Rect2 = tags[l[0]]
			var alpha := UI.flicker(_since("l%d" % l[0]) / UI.T_IN - 0.4)
			var paper: Color = {"ans": UI.YELLOW, "aim": _ink(l)}.get(l[4], UI.BOARD)
			if l[4] == "aim":      # 贴在被盯上的卡旁边，常压着别的卡：红底，外面留一条缝
				UI.fill(self, tag.grow(2.0), Color(UI.PAGE, alpha), UI.R_CHIP + 2)
			UI.fill(self, tag, Color(paper, alpha), UI.R_CHIP)
			_w(tag.position + Vector2(6, 13), _t(l[5]), UI.F_NOTE, true, Color(UI.WHITE if paper == UI.BOARD else UI.BLACK, alpha))
	if not g.is_empty() and g.kind == "yarn" and card_at.has(g.a):
		_track(PackedVector2Array([card_at[g.a] + PIN_OFF, wp]), true)
		var t := _yarn_target(wp)
		if not t.is_empty() and card_at.has(t[0]):
			UI.ring_yellow(self, Rect2(card_at[t[0]], CARD), 1.0)

	for s in snap.stacks:      # 在线的上面：线不压住数字
		if s.h != 0 and ex.get(s.c[0][0], {}).get("dots", []).is_empty():
			_draw_sum(_pos(s) + Vector2(0, -UI.LIFT_Y * lift.get(s.c[0][0], 0.0) - 12.0 * s.p.size()), snap.get("sums", {}).get(s.h, {}))

	for cid in renames.keys():
		if card_at.has(cid) and clock - renames[cid][0] < UI.T_NAMED:
			_draw_rename(cid)
		else:
			renames.erase(cid)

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
		elif a.kind == "level":      # 升级：两圈黄框散开
			UI.ring(self, Rect2(a.a - CARD * 0.5, CARD), Color(UI.YELLOW, snappedf(1.0 - k, 0.05)), roundf(28.0 * k), 4.0)
			UI.ring(self, Rect2(a.a - CARD * 0.5, CARD), Color(UI.YELLOW, snappedf(1.0 - k, 0.05)), roundf(12.0 * k), 3.0)
		elif a.kind == "hit" or a.kind == "link" or a.kind == "knock":
			UI.ring(self, Rect2(a.a - CARD * 0.5, CARD), Color(UI.WHITE, snappedf(1.0 - k, 0.05)), roundf(16.0 * k), 3.0)

	for id in snap.cur:
		if id != me:
			var pc: Color = main.peer_color(id)
			_dot(snap.cur[id], 8.0, pc, UI.BLACK)


## 桌面上哪一片正要出事、刚出了事：那一片染上颜色，在卡和线的下面
func _draw_heat() -> void:
	for s in snap.stacks:
		if s.w != "" and card_at.has(s.c[0][0]):      # 正在动手、扣着人：越到最后越浓
			var k: float = s.p.max() if not s.p.is_empty() else 1.0 - float(ex.get(s.c[0][0], {}).get("fade", 0.5))
			_heat(_shown_rect(s), s.w, k)
	for l in snap.links:
		if l[4] == "aim" and l[3] > NEAR_END and card_at.has(l[2]):
			_heat(Rect2(card_at[l[2]], CARD), "kill", (l[3] - NEAR_END) / (1.0 - NEAR_END))
	for a in acts:
		var t: float = (clock - a.t) / UI.T_ACT
		var big: float = UI.ACT_R * (1.0 + 0.5 * UI.ease_out(t)) * (1.6 if a.kind == "found" else 1.0)
		UI.glow(self, Rect2(a.at - CARD * 0.5, CARD).grow(big), Color(UI.ACT[a.kind], 0.75 * (1.0 - t) * (1.0 - t)))


func _heat(r: Rect2, kind: String, k: float) -> void:
	k = clampf(k, 0.0, 1.0)
	var beat := 0.8 + 0.2 * sin(clock * 5.0)
	UI.glow(self, r.grow(UI.ACT_R * lerpf(0.6, 1.0, k)), Color(UI.ACT[kind], lerpf(0.35, 0.75, k) * beat))


## 排查的人走过的路：一串脚印，左一个右一个，从出发的那头先淡掉
func _draw_walk(d: Dictionary) -> void:
	var hue := UI.kind(Defs.METHOD_LOOK.kind)
	var way: Vector2 = d.b - d.a
	var n := int(way.length() / UI.WALK_STEP)
	var side := way.normalized().orthogonal() * 7.0
	var k: float = (clock - d.t) / UI.T_WALK
	for i in range(1, n):
		var a := clampf((float(i) / n - k) * 3.0 + 1.0 - k, 0.0, 1.0)
		if a > 0.0:
			draw_circle(d.a + way * (float(i) / n) + side * (1.0 if i % 2 == 0 else -1.0), 4.0, Color(hue, a))


## 带着排查的人：卡外面一圈虚线，一段亮的弧绕着它转，像在一处处看
## 干扰圈（作者 2027-01-01：“一圈做一点干扰 emp 效果”）。颜色是装备那一类的。
## 边：断成一小段一小段，每段里外抖，不时缺一段；从正上方顺时针亮着的那一部分是还管多久。
## 圈里：一道道波从中心推到边上，越往外越淡；几条横的杂波一闪一闪；边上不时打一道小电弧
func _draw_jam(mid: Vector2, r: float, left: float, over: bool) -> void:
	var hue: Color = UI.KIND.equipment
	var beat := floorf(clock / UI.JAM_TICK)
	var noise := func(a: float, b: float) -> float: return fposmod(sin(a * 127.1 + b * 311.7 + mid.x * 0.013) * 43758.5453, 1.0)
	if not over:      # 卡的下面：一片淡底，和推出去的波
		draw_circle(mid, r, Color(hue, 0.06))
		for k in 2:
			var t := fposmod(clock / UI.T_JAM + k * 0.5, 1.0)
			draw_arc(mid, maxf(r * t, 1.0), 0.0, TAU, 64, Color(hue, 0.5 * (1.0 - t)), 2.0 + 4.0 * (1.0 - t), true)
		return
	var n := 72
	for i in n:
		if noise.call(i, beat) < 0.1:
			continue
		var a0 := -PI * 0.5 + TAU * i / n
		var rr: float = r + (noise.call(i + 0.5, beat) - 0.5) * 9.0
		var lit: bool = float(i) / n < left
		draw_arc(mid, rr, a0 + 0.008, a0 + TAU / n - 0.008, 3, Color(hue, 1.0 if lit else 0.28), 3.0 if lit else 2.0, true)
	for i in 12:
		var at := Vector2.from_angle(noise.call(i, beat + 7.0) * TAU) * r * sqrt(noise.call(i + 3.0, beat))
		var w: float = 10.0 + 44.0 * noise.call(i + 9.0, beat)
		w = minf(w, sqrt(maxf(r * r - at.y * at.y, 0.0)) - at.x)
		if w > 4.0:
			draw_line(mid + at, mid + at + Vector2(w, 0.0), Color(hue, 0.12 + 0.22 * noise.call(i + 5.0, beat)), 2.0)
	for i in 3:
		if noise.call(i + 40.0, floorf(beat / 2.0)) < 0.45:
			continue
		var ang: float = noise.call(i + 20.0, floorf(beat / 2.0)) * TAU
		var pts := PackedVector2Array()
		for s in 5:
			var side: float = (noise.call(i * 10.0 + s, beat) - 0.5) * 22.0 if s > 0 and s < 4 else 0.0
			pts.append(mid + Vector2.from_angle(ang) * (r - s * 15.0) + Vector2.from_angle(ang + PI * 0.5) * side)
		draw_polyline(pts, Color(hue, 0.9), 2.0, true)


func _draw_scan(who: int) -> void:
	if not card_at.has(who):
		return
	var hue := UI.kind(Defs.METHOD_LOOK.kind)
	var mid := _center(who)
	var r := CARD.length() * 0.5 + UI.SCAN_R
	draw_arc(mid, r, 0.0, TAU, 48, Color(hue, 0.22), 2.0, true)
	var at := clock * 2.2
	draw_arc(mid, r, at, at + 1.1, 16, hue, 4.0, true)
	draw_circle(mid + Vector2.from_angle(at + 1.1) * r, 6.0, hue)


func _draw_trail(d: Dictionary) -> void:
	var a: float = 1.0 - (clock - d.t) / UI.T_TRAIL
	var to: Vector2 = _center(d.cid) if card_at.has(d.cid) else d.b
	draw_polyline_colors(PackedVector2Array([d.a, d.a.lerp(to, 0.5), to]), PackedColorArray([Color(d.hue, 0.0), Color(d.hue, 0.5 * a), Color(d.hue, a)]), 4.0, true)


## 出了大事，卡上面的动静。卡还在就跟着卡走
func _draw_act(a: Dictionary) -> void:
	var t: float = clock - a.t
	var hue: Color = UI.ACT[a.kind]
	var r := Rect2(a.at - CARD * 0.5, CARD)
	if card_at.has(a.cid):
		r.position = card_at[a.cid]
	var out := clampf((t - 0.5) / 0.5, 0.0, 1.0)      # 收尾：淡掉
	match a.kind:
		"kill":      # 一刀从右上划到左下
			var cut := _cut_line(r, 26.0)
			var tip := UI.ease_out(t / 0.16)
			if out < 1.0 and tip > 0.02:
				draw_line(cut[0], cut[0].lerp(cut[1], tip), Color(UI.PAGE, 1.0 - out), 9.0, true)
				draw_line(cut[0], cut[0].lerp(cut[1], tip), Color(hue, 1.0 - out), 5.0, true)
		"abduct":      # 栅栏落下来把卡关住，和它一起走
			var bars := 5
			var cage := r.grow(5.0)
			for i in bars:
				var drop := UI.ease_out((t - i * UI.T_STAGGER) / 0.3)
				var x := cage.position.x + cage.size.x * (i + 0.5) / bars
				if drop > 0.02 and out < 1.0:
					draw_line(Vector2(x, cage.position.y), Vector2(x, cage.position.y + cage.size.y * drop), Color(UI.PAGE, 1.0 - out), 10.0)
					draw_line(Vector2(x, cage.position.y), Vector2(x, cage.position.y + cage.size.y * drop), Color(hue, 1.0 - out), 5.0)
			UI.ring(self, r, Color(hue, snappedf(1.0 - out, 0.05)), 3.0, 4.0)
	if a.kind != "purge":
		for late in [0.0, 0.14]:
			var k := UI.ease_out((t - late) / 0.8)
			if k > 0.0 and k < 0.98:
				UI.ring(self, Rect2(a.at - CARD * 0.5, CARD), Color(hue, snappedf(1.0 - k, 0.05)), roundf((90.0 if a.kind == "found" else 44.0) * k), 4.0)


## 劈开一张卡的那一刀：[上头, 下头]，两头各伸出去 more
func _cut_line(r: Rect2, more := 0.0) -> Array:
	var a := r.position + Vector2(r.size.x * 0.78, 0)
	var b := r.position + Vector2(r.size.x * 0.22, r.size.y)
	var d := (b - a).normalized() * more
	return [a - d, b + d]


## 被除掉的（劈成两半）、清洗的（从下往上烧掉）、炸掉的（碎开）
func _draw_wreck(d: Dictionary) -> void:
	var r := Rect2(d.at, CARD)
	var t: float = clock - d.t
	var paper := _paper(d.c)
	var hue := UI.kind(_def_card(d.c).kind) if d.kind != "ash" else UI.ACT.flop
	if d.kind == "cut":
		if t < 0.12:
			_draw_card(d.c, r, d.last, false, true)
			return
		var k := (t - 0.12) / (UI.T_CUT - 0.12)
		var a := 1.0 - k * k
		var cut := _cut_line(r)
		var low: Vector2 = cut[0].lerp(cut[1], Defs.STRIP / r.size.y)
		for side in [-1.0, 1.0]:
			var off := Vector2(side, -side * 0.5) * 34.0 * UI.ease_out(k)
			var x: float = r.position.x if side < 0.0 else r.end.x
			draw_colored_polygon(PackedVector2Array([Vector2(x, low.y) + off, low + off, cut[1] + off, Vector2(x, r.end.y) + off]), Color(paper, a))
			draw_colored_polygon(PackedVector2Array([Vector2(x, r.position.y) + off, cut[0] + off, low + off, Vector2(x, low.y) + off]), Color(hue, a))
	elif d.kind == "burn":
		var k := _gone(d)
		var h := r.size.y * (1.0 - k)
		if h > 2.0:
			draw_rect(Rect2(r.position, Vector2(r.size.x, h)), paper)
			draw_rect(Rect2(r.position, Vector2(r.size.x, minf(h, Defs.STRIP))), hue)
			draw_rect(Rect2(r.position.x, r.position.y + h - 4.0, r.size.x, 4.0), UI.kind("facility"))      # 烧到哪儿了
		for i in 12:      # 火星往上飘
			var u := fmod(k * 1.4 + i * 0.37, 1.0)
			var at := Vector2(r.position.x + r.size.x * fmod(i * 0.618, 1.0) + sin(u * 6.0 + i) * 6.0, r.position.y + h - 90.0 * u)
			draw_rect(Rect2(at, Vector2.ONE * 4.0 * (1.0 - u) + Vector2.ONE), Color(UI.kind("facility"), (1.0 - u) * (1.0 - k)))
	else:
		var k := _gone(d)
		var cell := Vector2(r.size.x / 4.0, r.size.y / 5.0)
		for i in 20:
			var from := r.position + Vector2(i % 4, i / 4) * cell
			var way := (from + cell * 0.5 - r.get_center()) * (0.8 + fmod(i * 0.618, 1.0) * 1.6)
			draw_rect(Rect2(from + way * UI.ease_out(k) + cell * 0.5 * k, cell * (1.0 - k)), Color(hue if i < 4 else paper, 1.0 - k * k))


## 教学眼下要玩家看的地方：一圈黄框一亮一暗。正拿在手里的不框；放得下去的已经有黄框，不再加
func _draw_hints() -> void:
	var a := UI.blink(clock)
	for h in snap.get("hints", []):
		var cid: int = h[0]
		if not card_at.has(cid) or lift.has(cid):
			continue
		if h[1] == "pin":
			if not g.is_empty():
				continue
			var at: Vector2 = card_at[cid] + PIN_OFF
			draw_arc(at, 15.0, 0.0, TAU, 32, Color(UI.BLACK, a), 7.0, true)
			draw_arc(at, 15.0, 0.0, TAU, 32, Color(UI.YELLOW, a), 4.0, true)
		elif not snap.get("drops", {}).get(main.my_id(), []).has(seat[cid][0]):
			var r := Rect2(card_at[cid], CARD if card_data[cid][2] else Vector2(CARD.x, Defs.STRIP))
			if ex.get(cid, {}).has("dots"):      # 把头上的价也框进去，不压着它
				r = r.grow_side(SIDE_TOP, 22.0)
			UI.ring_yellow(self, r, 4.0, a)


## 界面层上的：左栏里要看的数，画面外的东西在哪个方向
func _draw_marks() -> void:
	if snap.is_empty() or snap.done:
		return
	var a := UI.blink(clock)
	var pay: Control = stats["ui.payday"][0]
	if snap.get("hints", []).any(func(h): return h[1] == "pay") and pay.is_visible_in_tree():
		UI.ring_yellow(marks, Rect2(pay.global_position, Vector2(CELL * 2.0 - 16.0, UI.F_TITLE + 12.0 + UI.F_NOTE)), 4.0, a)
	for cid in hinted:
		if card_at.has(cid) and not lift.has(cid):
			_point_to(_center(cid), UI.YELLOW, a)
	arrows.clear()
	var rush := false
	for l in snap.links:      # 被盯上的卡不在画面里：从来人到的那一刻起就有箭头指着，旁边写离动手几秒；过了大半开始闪，最后几秒闪得快
		if l[4] == "aim" and card_at.has(l[2]):
			var secs := int(ex.get(l[1], {}).get("secs", -1))
			var near: bool = secs >= 0 and secs <= UI.RAID_NEAR
			rush = rush or near
			_point_to(_center(l[2]), UI.ACT.kill, UI.blink(clock * 2.0) if near else a if l[3] > NEAR_END else 1.0, str(secs) if secs >= 0 else "", true)
	var red := maxf(1.0 - (clock - raid_t) / UI.T_ACT, UI.blink(clock * 2.0) * 0.6 if rush else 0.0)      # 刚来人：四边红一下；快动手了：一直闪到完
	if red > 0.0:
		marks.draw_rect(Rect2(Vector2.ZERO, marks.get_rect().size), Color(UI.ACT.kill, snappedf(red, 0.05)), false, UI.WARN_W * 2.0)
	for d in acts:
		_point_to(d.at, UI.ACT[d.kind], 1.0 - (clock - d.t) / UI.T_ACT)
	if not buzz.is_empty() and snap.boards.has(BUZZ_ID) and (clock - buzz.since < UI.BUZZ_NEAR or buzz.late >= 0.0):
		_point_to(snap.boards[BUZZ_ID].position + CARD, BuzzArt.hue(buzz.key), a)
	_draw_banner()
	_draw_paused()


## 停着的时候：画面顶上正中一块，不动。停着时放下的卡不会读条，得让人一眼看出是停着
func _draw_paused() -> void:
	if not snap.paused:
		return
	var title := _t("已暂停")
	var sub := _t("按空格继续")
	var wide := maxf(UI.width(title, UI.F_TITLE, true), UI.width(sub, UI.F_BODY)) + UI.PAD * 4.0
	var top := UI.EDGE + (64.0 + UI.PAD if not banner.is_empty() else 0.0)      # 有横幅就排在它下面
	var r := Rect2(roundf((marks.get_rect().size.x - wide) * 0.5), top, wide, 64.0)
	UI.fill(marks, r, UI.YELLOW, UI.R_TILE)      # 和右上那颗「继续」同一个黄：这是眼下能按的
	UI.write(marks, r.position + Vector2(UI.PAD * 2.0, 32), title, UI.F_TITLE, true, UI.BLACK)
	UI.write(marks, r.position + Vector2(UI.PAD * 2.0, 53), sub, UI.F_BODY, false, UI.BLACK)


## 镜头挪到哪儿，r 才整块露在两边面板之间。只挪够用的那么多，你手边的卡尽量留在画面里；本来就看得全就不动
func _into_view(r: Rect2) -> Vector2:
	var half := get_viewport_rect().size * 0.5 / cam.zoom
	var side := (UI.EDGE * 2.0 + UI.COL) / cam.zoom.x
	var top := (UI.EDGE * 2.0 + 64.0) / cam.zoom.y      # 上面留给横幅
	var from := Vector2(r.end.x + side, r.end.y + UI.EDGE * 2.0 / cam.zoom.y) - half
	var to := Vector2(r.position.x - side, r.position.y - top) + half
	return Vector2(clampf(cam.position.x, from.x, to.x) if from.x <= to.x else r.get_center().x,
		clampf(cam.position.y, from.y, to.y) if from.y <= to.y else r.get_center().y)


## 横幅占的地方：画面顶上正中
func _banner_rect() -> Rect2:
	var wide := maxf(UI.width(_t(banner.title), UI.F_TITLE, true), UI.width(_t(banner.text), UI.F_BODY)) + 64.0 + UI.PAD * 2.0
	return Rect2(roundf((marks.get_rect().size.x - wide) * 0.5), UI.EDGE, wide, 64.0)


## 热点来了、有结果了：从左边线拉开一条，图标、名字、一句话。点它，镜头过去
func _draw_banner() -> void:
	if banner.is_empty():
		return
	var t: float = clock - banner.t
	if t >= UI.T_BUZZ:
		banner = {}
		return
	var r := _banner_rect()
	var open := UI.ease_out(t / UI.T_IN) * (1.0 - UI.ease_out((t - UI.T_BUZZ + UI.T_OUT) / UI.T_OUT))
	var hue: Color = UI.kind("event") if banner.has("raid") else UI.ACT.flop if not banner.get("won", true) else BuzzArt.hue(banner.key)
	var over := r.has_point(marks.get_local_mouse_position())
	UI.fill(marks, Rect2(r.position, Vector2(r.size.x * open, r.size.y)), UI.YELLOW if over else UI.TILE, UI.R_TILE)
	UI.fill(marks, Rect2(r.position, Vector2(minf(64.0, r.size.x * open), r.size.y)), hue, UI.R_TILE)
	if open < 0.98:
		return
	var a := UI.flicker(t / UI.T_IN - 0.6)
	var ink := UI.BLACK if over else UI.WHITE
	if banner.has("raid"):      # 来人：和被盯着的卡同一圈警告条纹，中间写来了几个
		var block := Rect2(r.position, Vector2(64.0, r.size.y)).grow(-6.0)
		UI.hazard(marks, block, UI.kind("event"), UI.BLACK)
		var n := str(banner.n)
		UI.write(marks, block.get_center() + Vector2(-UI.width(n, UI.F_TITLE, true) * 0.5, UI.F_TITLE * 0.36), n, UI.F_TITLE, true, Color(UI.BLACK, a))
	else:
		Icons.draw(marks, "buzz." + banner.key, r.position + Vector2(14, 14), 36.0, Color(UI.BLACK, a))
	UI.write(marks, r.position + Vector2(64.0 + UI.PAD, 32), _t(banner.title), UI.F_TITLE, true, Color(ink, a))
	UI.write(marks, r.position + Vector2(64.0 + UI.PAD, 53), _t(banner.text), UI.F_BODY, false, Color(ink, a * UI.dim(not over)))


## 这一点在画面外，或者被面板盖住：在画面边上画一个箭头指过去。看得见就不画
## note：写在箭头里侧的一个数。go：记下它占的地方，点它镜头过去。
func _point_to(at: Vector2, color: Color, a: float, note := "", go := false) -> void:
	var p: Vector2 = get_viewport().get_canvas_transform() * at
	var view := marks.get_rect()
	if view.has_point(p) and not [lesson, ask_tile, stat_tile, detail, help_tile, log_tile, book_tile].any(func(t): return t.is_visible_in_tree() and t.get_global_rect().has_point(p)):
		return
	var side := UI.EDGE + UI.COL + 28.0      # 不压着左右两栏
	var free := Rect2(side, 28.0, view.size.x - side * 2.0, view.size.y - 56.0)
	var tip := p.clamp(free.position, free.end)
	var d := (p - tip).normalized()
	if d == Vector2.ZERO:
		return
	var n := d.orthogonal()
	marks.draw_colored_polygon(PackedVector2Array([tip + d * 16.0, tip - d * 12.0 + n * 16.0, tip - d * 12.0 - n * 16.0]), Color(UI.BLACK, a))
	marks.draw_colored_polygon(PackedVector2Array([tip + d * 11.0, tip - d * 9.0 + n * 11.0, tip - d * 9.0 - n * 11.0]), Color(color, a))
	var hot := Rect2(tip - Vector2(22, 22), Vector2(44, 44))
	if note != "":
		var wide := UI.width(note, UI.F_HEAD, true) + 12.0
		var chip := Rect2(tip - d * 40.0 - Vector2(wide, 24.0) * 0.5, Vector2(wide, 24.0))
		UI.fill(marks, chip.grow(2.0), UI.BLACK, UI.R_CHIP + 2)
		UI.fill(marks, chip, color, UI.R_CHIP)
		UI.write(marks, chip.position + Vector2(6.0, 18.0), note, UI.F_HEAD, true, UI.BLACK)
		hot = hot.merge(chip)
	if go:
		arrows.append([hot, at])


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
	var veil := 0.0 if sift.is_empty() or held else clampf((clock - sift_t - (0.0 if sift_keyed else UI.T_SIFT)) / UI.T_HOVER, 0.0, 1.0)
	if veil > 0.0:      # 在找带某几样的卡：你这边不带的暗下去，带的照原样
		for i in n:
			if s.c[i][8] == 2 and not _sifted(s.c[i]):
				UI.fill(self, Rect2(card_at[s.c[i][0]], CARD if i == n - 1 else Vector2(CARD.x, Defs.STRIP)), Color(UI.PAGE, UI.SIFT * veil), UI.R_CARD if i == n - 1 else 0)
	if held:
		var out := CARD * UI.LIFT * 0.5 * up
		_peer_ring(Rect2(whole.position - Vector2(0, UI.LIFT_Y * up), whole.size).grow_individual(out.x, out.y, out.x, out.y), s.h)
	elif not sel.is_empty() and sel.sids.has(s.i):
		UI.ring(self, whole, UI.WHITE, 3.0, 3.0)
	var price: Array = ex.get(s.c[0][0], {}).get("dots", [])
	if not price.is_empty():
		_draw_dots(p + Vector2(DOT, -DOT - 5.0 - 12.0 * s.p.size()), price, ex[s.c[0][0]].get("inside", false), _yarn_reach(g.a, s.c[0][0]) if not g.is_empty() and g.kind == "yarn" else int(ex[s.c[0][0]].get("can", {}).get(main.my_id(), 0)))
		var left := int(price[0]) + int(price[1]) - int(price[2])
		# 还差几点、认哪几种：只在用得上的时候画——手上拿着牌，或者鼠标停在它上面
		if left > 0 and cam.zoom.x >= UI.FAR_ZOOM and (not _in_hand().is_empty() or whole.grow(20.0).has_point(_mouse_world())):
			_draw_wants(p + Vector2(0, -32.0), s.c[0][1], left, str(s.c[0][9][1]), ex[s.c[0][0]].has("offer"), int(price[0]) == 0 or ex[s.c[0][0]].has("unknown"), ex[s.c[0][0]].get("use", {}).get(main.my_id(), []), ex[s.c[0][0]].get("takes", []), ex[s.c[0][0]].has("foe"))
	if ex.get(s.c[0][0], {}).has("buzz") and n > 1 and cam.zoom.x >= UI.FAR_ZOOM:      # 热点被投进去的卡盖住了：每样投了几份，写在头上
		var needs: Array = []
		for row in s.c[0][9][2]:
			needs.append_array(row)
		Icons.row(self, p + Vector2(0, -ITEM - 5.0), needs, Defs.CARD_W, ITEM, 0.0, UI.F_BODY, UI.WHITE, cam.zoom.x)
	for i in s.p.size():      # 同时做两件事就两条，往上摞
		var bar := Rect2(p.x, p.y - 12 * (i + 1) - (UI.LIFT_Y + CARD.y * UI.LIFT * 0.5) * up, Defs.CARD_W, 8)      # 拿起来了，跟着卡一起抬
		UI.fill(self, bar, UI.TILE, UI.R_CHIP)
		UI.fill(self, Rect2(bar.position, Vector2(bar.size.x * clampf(s.p[i], 0.0, 1.0), 8)), UI.YELLOW, UI.R_CHIP)


## 手上这一摞放上去会有事发生的地方：一圈黄框。框选后一起搬的只挪位置，不圈
func _draw_drops() -> void:
	if g.is_empty() or g.kind != "drag" or not g.group.is_empty():
		return
	var to: Array = snap.get("drops", {}).get(main.my_id(), [])
	for s in snap.stacks:
		if to.has(s.i) and card_at.has(s.c[0][0]):
			UI.ring_yellow(self, _shown_rect(s), 1.0)


## 拿在手里的一摞各样加起来几点：写在这一摞的正上方
func _draw_sum(at: Vector2, sum: Dictionary) -> void:
	if sum.is_empty():
		return
	var wide := 0.0
	for k in sum:
		wide += 20.0 + UI.width(str(sum[k]), UI.F_HEAD, true) + 8.0
	var r := Rect2(at + Vector2(0, -34.0), Vector2(wide + 4.0, 26.0))
	UI.fill(self, r.grow(2.0), UI.PAGE, UI.R_CHIP + 2)
	UI.fill(self, r, UI.TILE, UI.R_CHIP)
	var x := r.position.x + 6.0
	for k in sum:
		_icon(Vector2(x, r.position.y + 5.0), "cash" if k == "cash" else Defs.ICONS[k].pic, 16.0, UI.WHITE)
		_w(Vector2(x + 20.0, r.position.y + 19.0), str(sum[k]), UI.F_HEAD, true, UI.WHITE)
		x += 20.0 + UI.width(str(sum[k]), UI.F_HEAD, true) + 8.0


## 他查不查得开这张卡上锁着的「?」
func _opens(who: int, cid: int) -> bool:
	return ex.get(cid, {}).get("opens", []).has(who)


## 手上正拿着的牌里有哪些图标（现金算 "cash"）
func _in_hand() -> Array:
	var out: Array = []
	if not g.is_empty() and g.kind == "drag":
		for s in snap.stacks:
			if s.h == main.my_id():
				for c in s.c:
					out.append_array(["cash"] if c[1] == "cash" else ex.get(c[0], {}).get("icons", {}).keys())
	return out


## 价上面的一行：还差几点，它认哪几种。手上拿着的在它身上真算点的那几样（use）变黄。
func _draw_wants(at: Vector2, type: String, left: int, sub := "", cash_only := false, only_count := false, use := [], takes := [], way := false) -> void:
	_w(at + Vector2(0, UI.F_NOTE * 0.88), str(left), UI.F_NOTE, true, UI.WHITE)
	if only_count:      # 拿不走、只能查的卡（组织、死人）：只写还能查几次，不画认哪几样
		return
	var x := at.x + 14.0
	for k in (["cash"] if cash_only else takes if not takes.is_empty() else Defs.accepts(type, sub)):
		if true:
			_icon(Vector2(x, at.y - 1.0), "cash" if k == "cash" else Defs.ICONS[k].pic, 13.0, UI.YELLOW if use.has(k) else UI.WHITE)
			x += 17.0
	if way:      # 敌对的人：光有武力不够，还要带着除掉人的方法
		_w(Vector2(x, at.y + UI.F_NOTE * 0.88), "+", UI.F_NOTE, true, UI.WHITE)
		_icon(Vector2(x + 10.0, at.y - 1.0), Icons.SPECIAL["way.kill"], 13.0, UI.YELLOW if use.has("way") else UI.WHITE)


## 拿下它的价。从左到右：里面还没翻出来的卡画成露出一角的小牌（写着「?」；他们在瞒的那几张写着要的那种本事），先填它们；然后是实心的点 = 级别。
## 叠上去的点数从左边开始把它们填黄。
## 手上拿着牌的时候，这手牌叠上来付得起的那几格（can）也先亮起来：整排都亮 = 叠上去就拿得下。
func _draw_dots(at: Vector2, price: Array, inside: bool, can := 0) -> void:
	var solid := int(price[0])
	var hollow := int(price[1])
	var shut := int(price[3]) if price.size() > 3 else 0
	var pic: String = price[4] if price.size() > 4 else ""
	# 一排放不下：小牌最多占一半，点缩小，点和点不重叠
	var room := Defs.CARD_W - DOT * 2.0 - (22.0 if inside else 0.0)
	var wide := DOT * 2.0 + 5.0
	var tight := (solid + hollow) * wide > room
	var tab := minf(wide, room * 0.5 / maxi(hollow, 1)) if tight and solid > 0 else minf(wide, room / maxi(hollow, 1))
	var gap := minf(wide, (room - tab * hollow) / maxi(solid, 1))
	var r := minf(DOT, gap * 0.4)
	for i in solid + hollow:
		var c := at + Vector2(i * tab if i < hollow else hollow * tab + (i - hollow) * gap, 0)
		var col: Color = UI.YELLOW if i < maxi(int(price[2]), can) else UI.WHITE
		if i < hollow:      # 一张还没翻出来的卡：从卡后面露出一个角
			UI.fill(self, Rect2(c.x - 6.5, c.y - 9.0, 13.0, 19.0), col, 3)
			if i >= hollow - shut and pic != "":
				_icon(c + Vector2(-5.0, -6.5), pic, 10.0, UI.BLACK)
			else:
				_w(c + Vector2(-3.0, 2.5), "?", UI.F_NOTE, true, UI.BLACK)
		else:
			draw_circle(c, r, col, true, -1.0, true)
	if inside:      # 你有人和它有线相连
		_icon(at + Vector2(Defs.CARD_W - DOT - 16.0, -9.0), "ally", 16.0, UI.WHITE)


## 特工换了名字：卡上方一块白底小牌。先是旧名字，一道红线把它划掉；卡翻过来以后换成新名字，同时两圈白框散开
func _draw_rename(cid: int) -> void:
	var t: float = clock - renames[cid][0]
	var late := t - UI.T_STRIKE
	var r := Rect2(card_at[cid], CARD)
	var text: String = _t(renames[cid][1]) if late < 0.0 else Loc.t("ui.renamed", [_t(card_data[cid][0][6])])
	var size := Vector2(UI.width(text, UI.F_HEAD, true) + 16.0, 26.0)
	var open := UI.ease_out(t / UI.T_IN) * (1.0 - UI.ease_out((t - UI.T_NAMED + UI.T_IN) / UI.T_IN))
	var tag := Rect2(r.position.x + (CARD.x - size.x) * 0.5, r.position.y - size.y - 10.0, size.x * open, size.y)
	UI.fill(self, tag.grow(2.0), UI.PAGE, UI.R_CHIP + 2)
	UI.fill(self, tag, UI.WHITE, UI.R_CHIP)
	if open > 0.95:
		_w(tag.position + Vector2(8, 19), text, UI.F_HEAD, true, UI.BLACK)
	if late < 0.0:
		var k := UI.ease_out((t - UI.T_IN) / (UI.T_STRIKE - UI.T_IN))
		if k > 0.0:
			draw_line(tag.position + Vector2(5, 13), tag.position + Vector2(5.0 + (size.x - 10.0) * k, 13), UI.kind("event"), 3.0, true)
	else:
		for d in [0.0, 0.15]:
			var k := UI.ease_out((late - d) / 0.6)
			if k > 0.0 and k < 1.0:
				UI.ring(self, r, Color(UI.WHITE, snappedf(1.0 - k, 0.05)), roundf(28.0 * k), 4.0)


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
		if t < 0.0:      # 还没轮到翻：旧的样子
			c = flips[cid][1]
		elif t >= 1.0:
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
	if d.has("ex") and not ex.has(d.c[0]):      # 照它没了之前的样子画
		ex[d.c[0]] = d.ex
		_draw_ghost_at(d)
		ex.erase(d.c[0])
		return
	_draw_ghost_at(d)


func _draw_ghost_at(d: Dictionary) -> void:
	if HOW_GONE.values().has(d.kind):
		_draw_wreck(d)
		return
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
		UI.fill(self, Rect2(r.position, Vector2(r.size.x * (1.0 - back), Defs.STRIP)), UI.kind(_def_card(d.c).kind))
		_w(r.position + Vector2(CPAD, 22), _t(d.c[6]) if back <= 0.0 and UI.width(_t(d.c[6]), UI.F_HEAD, true) < r.size.x - CPAD * 2.0 else "", UI.F_HEAD, true, UI.BLACK)


## 卡身的底色。plain = 不管它现在是不是要用的
func _paper(c: Array, plain := false) -> Color:
	if c[8] == 1 and not plain:
		return UI.YELLOW
	if ex.get(c[0], {}).has("unaware"):      # 你组织里的人手：不知情，不是特工
		return UI.STAFF
	return UI.TILE if c[8] == 2 or c[1] == "job" or ex.get(c[0], {}).has("wait") else UI.WHITE      # 等名额的那家也是你的：黑底


## 卡面上的主图标
func _pic(c: Array) -> String:
	if ex.get(c[0], {}).has("dead"):
		return "dead"
	if ex.get(c[0], {}).has("captive"):
		return "captive"
	var own := Icons.special(ex.get(c[0], {}), c[9][1])
	if own != "":
		return Icons.SPECIAL[own]
	return Icons.of_card(c[9][0], c[6], c[9][1])


## 特殊的卡：大图案占右边，每一类有自己的画法，一眼认得出是哪一类、哪一张。普通的卡、地点和组织返回 []
## 名声 = 实心圆章（留得住）；氛围 = 只有线条（会散）；方法 = 看几级：颜色一级比一级铺得大；来查你的人 = 红色准星框；其余有自己用法的 = 大图案（热点也是，卡身的颜色另外从下往上涨）
func _special(c: Array) -> Array:
	var e: Dictionary = ex.get(c[0], {})
	var own := Icons.special(e, c[9][1])
	var shape: String = "seal" if own.begins_with("fame.") else "mood" if own.begins_with("mood.") else RANK_LOOK[clampi(int(e.get("rank", 1)), 1, RANK_LOOK.size()) - 1] if own.begins_with("way.") \
		else "sight" if own.begins_with("foe.") else "plain" if own.begins_with("buzz.") or own in ["double", "line"] or (c[1] == "item" and (Defs.gadget(c[9][1]) or e.get("rare", false))) else ""
	if shape == "":
		return []
	var by := beside(c[9][2])
	if shape == "flood" and by.size() == 2:      # 整列都是颜色：图案收一点，左边留给小字
		by[0] = PIC_FLOOD
	return by + [shape]


## 画特殊卡的图案，r 是它占的方框
func _draw_art(c: Array, r: Rect2, shape: String, hue: Color, glow: Color, pen: Color, lit: float) -> void:
	var pic := _pic(c)
	var solid := Color(hue if pen != Color(UI.BLACK, pen.a) else UI.BLACK, lit)      # 黄卡上：黑底黄图案
	var cut := Color(UI.BLACK if solid != Color(UI.BLACK, lit) else UI.YELLOW, lit)
	match shape:
		"seal", "plate":
			UI.fill(self, r, solid, roundi(r.size.x * 0.5) if shape == "seal" else UI.R_CARD)
			var inner := r.grow(-r.size.x * 0.18)
			_icon(inner.position, pic, inner.size.x, cut)
		"flood":      # 从色条往下整列都是颜色；色条有渐变，这一列接着它的颜色
			var card := Rect2(r.end + Vector2(CPAD, CPAD) - CARD, CARD)
			var col := Rect2(r.position.x - CPAD, card.position.y + Defs.STRIP, r.size.x + CPAD * 2.0, CARD.y - Defs.STRIP)
			var far := glow if solid != Color(UI.BLACK, lit) else UI.BLACK
			var from := Color(solid, 1.0).lerp(far, clampf((col.position.x - card.position.x - UI.R_CARD) / (CARD.x - UI.R_CARD * 2.0), 0.0, 1.0))
			UI.flood(self, col, Color(from, lit), Color(far, lit))
			_icon(r.position, pic, r.size.x, cut)
		"sight":
			var arm := r.size.x * 0.24
			for corner in [[r.position, Vector2(1, 1)], [Vector2(r.end.x, r.position.y), Vector2(-1, 1)], [r.end, Vector2(-1, -1)], [Vector2(r.position.x, r.end.y), Vector2(1, -1)]]:
				draw_polyline(PackedVector2Array([corner[0] + Vector2(arm * corner[1].x, 0), corner[0], corner[0] + Vector2(0, arm * corner[1].y)]), pen, 2.0, true)
			var inner := r.grow(-r.size.x * 0.16)
			_icon(inner.position, pic, inner.size.x, pen)
		_:
			_icon(r.position, pic, r.size.x, pen)


## last = 牌摞里露出整张的那一张；over = 压在别的卡上，要和下面那张隔开一条缝。
func _draw_card(c: Array, r: Rect2, last: bool, over: bool, held: bool) -> void:
	var def: Dictionary = _def_card(c)
	var paper := _paper(c)
	var ink := UI.WHITE if paper == UI.TILE else UI.BLACK
	var age := _since(c[0]) / UI.T_IN
	var lit := UI.flicker(age - 0.4)
	var pin: bool = _has_pin(c[0], c[1], r.position) and not held

	# 现在要用的卡：一圈黄框向外散开，隔一会儿一次
	if c[8] == 1 and last and not held and not hinted.has(c[0]):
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
	var hue := UI.kind("event" if ex.get(c[0], {}).has("hunter") else def.kind)      # 来找你的人：色条是红的
	if ex.get(c[0], {}).get("marked", false):      # 被追踪的现金：浅绿
		hue = UI.TRACED
	var glow := UI.rare(def.kind) if ex.get(c[0], {}).get("rare", false) and not ex.get(c[0], {}).has("hunter") else hue      # 只有稀有的卡有渐变
	if glow != hue and paper != UI.YELLOW and wide >= r.size.x - 0.5 and last:      # 颜色从色条往下淡开；黄卡不染，黄色只有一个意思
		UI.fade(self, Rect2(r.position.x, r.position.y + Defs.STRIP, r.size.x, minf(UI.TINT_H, r.size.y - Defs.STRIP - UI.R_CARD)),
			Color(hue, UI.TINT[paper == UI.TILE]), Color(glow, UI.TINT[paper == UI.TILE]), true)
	if ex.get(c[0], {}).has("full") and last and wide >= r.size.x - 0.5:      # 热点：投得越多，颜色从下往上铺得越高
		var gold := UI.kind(Defs.BUZZ_LOOK.kind)
		var up: float = (r.size.y - Defs.STRIP) * float(tide.get(c[0], ex[c[0]].full))
		if up >= 1.0:
			UI.fill(self, Rect2(r.position.x, r.end.y - up, r.size.x, up), Color(gold, UI.TIDE), mini(UI.R_CARD, int(up * 0.5)))
			draw_rect(Rect2(r.position.x, r.end.y - up, r.size.x, 2.0), gold)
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
	var title := _called(c)
	var size := _fit(title, room)
	var far: bool = cam.zoom.x < UI.FAR_ZOOM and last and not held      # 拉远了：只画颜色和名字，名字放大写在卡面上
	if not far and ex.get(c[0], {}).has("title"):      # 有称号的特工：称号反白写在一块黑牌上。名字整个放得下才接在后面，放不下就只写称号（认人靠称号，全名在说明里）
		var tag := Loc.t("title.tag", [_t(ex[c[0]].title)])
		var whole := true
		size = _fit(title, room - TAG_GAP)
		if size == UI.F_NOTE:
			whole = false
			size = UI.F_HEAD if UI.width(tag, UI.F_HEAD, true) <= room else UI.F_BODY
		tag = _trim(tag, size, room)
		var tw := UI.width(tag, size, true)
		var base_y := y + 22.0 - (UI.F_HEAD - size) / 2.0
		UI.fill(self, Rect2(x - 3.0, y + 5.0, tw + 6.0, 20.0), Color(UI.BLACK, lit), UI.R_CHIP)
		_w(Vector2(x, base_y), tag, size, true, Color(UI.WHITE, lit))
		if whole:
			_w(Vector2(x + tw + TAG_GAP, base_y), _t(c[6]), size, true, Color(UI.BLACK, lit))
	elif not far:
		_w(Vector2(x, y + 22), _trim(title, size, room), size, true, Color(UI.BLACK, lit))
	if side:
		_icon(Vector2(r.end.x - CPAD - PIC_STRIP + 2.0, y + (Defs.STRIP - PIC_STRIP) * 0.5), _pic(c), PIC_STRIP, Color(UI.BLACK, lit))
	if far and wide >= r.size.x - 0.5:      # 卡身还在从左边展开的时候不写：白字会先落在底下那张卡上，和它的字叠在一起
		var big: bool = cam.zoom.x < UI.FARTHEST_ZOOM
		var fs: int = UI.F_TITLE if big else UI.F_HEAD
		var rows_ := _wrap(title, fs, r.size.x - CPAD * 2.0, 3 if big else 4)
		for i in rows_.size():
			_w(Vector2(x, y + Defs.STRIP + (26.0 + i * 29.0 if big else 20.0 + i * 20.0)), rows_[i], fs, true, Color(ink, lit))
	elif last:
		var face: Array = c[9]
		var pen := Color(ink if paper == UI.YELLOW else UI.kind_ink(def.kind, paper == UI.TILE), lit)
		var label: String = _t(face[1]) if face[1] != "" else _kind_name(def.kind)
		var bare: bool = face[2].is_empty() and c[4].is_empty() and c[7].is_empty()
		room = r.size.x - CPAD * 2.0 - (0.0 if bare or _special(c).size() == 3 else PIC + 2.0)
		_w(Vector2(x, y + 46), _trim(label, UI.F_NOTE, room), UI.F_NOTE, false, Color(ink, UI.dim(paper == UI.TILE) * lit))
		var art := _special(c)
		var bar: bool = ex.get(c[0], {}).has("fade")
		var rows: Array = []
		if art.size() == 3:      # 特殊的卡：小项靠左，大图案靠右
			var s: float = art[0]
			var red: bool = art[2] == "sight"
			_draw_art(c, Rect2(r.end.x - CPAD - s, r.end.y - s - (18.0 if bar else CPAD), s, s), art[2], UI.kind(def.kind), glow,
				Color(UI.kind_ink("event", paper == UI.TILE), lit) if red and paper != UI.YELLOW else pen, lit)
			rows = art[1]
		else:      # 没有别的要说：图标放大，底边和小牌的底边在同一条线上；有的话缩到右上角
			var spot := Rect2(x, r.end.y - CPAD - PIC_BIG, PIC_BIG, PIC_BIG) if bare else Rect2(r.end.x - CPAD - PIC, y + Defs.STRIP + 6.0, PIC, PIC)
			if int(ex.get(c[0], {}).get("size", 1)) > 1:      # 中的、大的组织：图标垫一块颜色，和方法一样，级别高颜色就铺得大
				_draw_art(c, spot, "plate", UI.kind(def.kind), glow, pen, lit)
			else:
				_icon(spot.position, _pic(c), spot.size.x, pen)
		if art.size() != 3:
			rows = lines(face[2], c[4].size(), c[7].size(), bar)
		var pitch := line_size(rows.size())
		for i in rows.size():
			var boxes := Icons.row(self, Vector2(x, y + ITEM_Y + i * pitch[1]), rows[i], ROOM if art.size() != 3 else ROOM - float(art[0]) - 4.0, pitch[0], ITEM_COL if art.size() != 3 else 0.0, UI.F_BODY, Color(ink, lit), cam.zoom.x)
			for j in boxes.size():
				_wipe(boxes[j], "i%d:%s" % [c[0], rows[i][j][0]], UI.R_CHIP)
		for k in c[4].size():      # 收在里面的卡：底色是它的种类
			var br := _badge_rect(r.position, k, c[4].size())
			UI.fill(self, br, Color(UI.kind(_def(c[4][k]).kind), lit), UI.R_CHIP)
			_icon(br.position + Vector2(2, 2), Icons.of_card(c[4][k]), BADGE - 4.0, Color(UI.BLACK, lit))
			_wipe(br, "g%d:%d" % [c[0], k], UI.R_CHIP)
		for k in c[7].size():
			_draw_chip(c[0], c[7][k], _chip_rect(r.position, k), paper, ink, lit)

	if ex.get(c[0], {}).has("unaware") and last and not far:
		_w(Vector2(r.position.x + CPAD, r.end.y - CPAD), _trim(Loc.t("ui.unaware"), UI.F_NOTE, ROOM), UI.F_NOTE, true, Color(ink, UI.dim(false) * lit))
	if ex.get(c[0], {}).has("fade") and last and wide >= r.size.x - 0.5:      # 会消失的卡：底下一条，越来越短
		var fr := Rect2(r.position.x + 8.0, r.end.y - 14.0, r.size.x - 16.0, 6.0)
		UI.fill(self, fr, Color(ink, 0.2), UI.R_CHIP)
		UI.fill(self, Rect2(fr.position, Vector2(maxf(6.0, fr.size.x * float(ex[c[0]].fade)), 6.0)), ink, UI.R_CHIP)
	if ex.get(c[0], {}).get("watch", false) and wide >= r.size.x - 0.5:      # 警告条纹：别人的是警戒的卡，你的是暴露了。手上拿着的绕得过它的警戒：变绿
		var by: Array = ex[c[0]].get("slip", [])
		UI.hazard(self, Rect2(r.position + Vector2(0, Defs.STRIP), Vector2(r.size.x, r.size.y - Defs.STRIP)) if last else Rect2(r.position + Vector2(0, Defs.STRIP - UI.WARN_W), Vector2(r.size.x, UI.WARN_W * 2.0)), UI.SAFE if by.has(0) or by.has(main.my_id()) else UI.kind("event"), UI.BLACK)
	if ex.get(c[0], {}).get("idle", false) or ex.get(c[0], {}).has("wait"):      # 办不成事的方法、等名额的组织：压暗到现在用不了的那一档
		UI.fill(self, Rect2(r.position, Vector2(r.size.x, r.size.y if last else Defs.STRIP + UI.R_CARD)), Color(UI.PAGE, 1.0 - UI.OFF), UI.R_CARD)
	# 说明面板正在写的那张卡：白框从外面收拢过来
	if not focus.is_empty() and focus.cid == c[0] and not held:
		var part_r := Rect2(r.position, Vector2(r.size.x, r.size.y if last else Defs.STRIP))
		var k := UI.ease_out(_since("focus") / UI.T_HOVER)
		UI.ring(self, part_r, Color(UI.WHITE, snappedf(k, 0.1)), roundf(lerpf(12.0, 3.0, k)), 2.0)
	if pin:
		var near: bool = (r.position + PIN_OFF).distance_to(_mouse_world()) <= PIN_R + 4.0
		_dot(r.position + PIN_OFF, PIN_R + (2.0 if near else 0.0), UI.YELLOW, UI.BLACK)
	elif ex.get(c[0], {}).get("pinned", false) and last and not held:      # 钉住的地点：右上角一个白钉
		_dot(r.position + PIN_OFF, PIN_R, UI.WHITE, UI.BLACK)


## 卡底的小牌：关于这张卡，一件还不知道的事。实心带「?」= 谁都能查；空心 = 他们在瞒，里面是图标和点数：要有这样本事的人去查。
func _draw_chip(cid: int, row: Array, r: Rect2, paper: Color, ink: Color, lit: float) -> void:
	var locked: bool = row[2] == "lock"
	var busy: bool = row[3] >= 0.0
	var target: bool = not g.is_empty() and g.kind == "yarn" and not busy and (not locked or _opens(g.a, cid))
	var fg := ink if locked else paper
	UI.fill(self, r, Color(ink, lit), UI.R_CHIP)
	if locked:      # 空心：他们在瞒，里面画的是要什么人才查得开
		UI.fill(self, r.grow(-1.5), Color(paper, lit), UI.R_CHIP)
	var edge := r.position.x      # 进度走到哪儿：走过的地方是黄底，字要换成黑的
	if target and paper != UI.YELLOW:      # 正在拉线：能接这根线的小牌变黄；外面一圈黑，在白卡上也看得清
		UI.fill(self, r.grow(1.0), UI.BLACK, UI.R_CHIP)
		UI.fill(self, r, UI.YELLOW, UI.R_CHIP)
		fg = UI.BLACK
	elif busy:
		edge += r.size.x * clampf(row[3], 0.0, 1.0)
		UI.fill(self, Rect2(r.position, Vector2(edge - r.position.x, r.size.y)), UI.YELLOW, UI.R_CHIP)
		fg = UI.BLACK if ink == UI.WHITE or locked else UI.WHITE
	_wipe(r, "%d:%s" % [cid, row[0]], UI.R_CHIP)
	fg.a *= lit
	var title := _t(row[1])
	while title.length() > 1 and UI.width(title, UI.F_NOTE) > r.size.x - 4.0:      # 外文名字长：截到放得下，全名在说明面板里
		title = title.left(-1)
	_w_over(r.position + Vector2(3, 13), title, UI.F_NOTE, false, fg, edge)
	if locked and not busy:
		_icon(r.position + Vector2(2, 17), Defs.ICONS[row[4][0]].pic, 13.0, fg)
		_w(r.position + Vector2(17, 28), str(row[4][1]), UI.F_NOTE, true, fg)
	else:
		_w_over(r.position + Vector2(3, 28), "…" if busy else "?", UI.F_BODY, true, fg, edge)
