extends Node
## 入口：菜单、联机、场景切换。主机权威：客户端只发 intent，主机广播 snap。
##
## 调试参数（写在 `--` 之后）：
##   --autostart=single|sling|host|join   跳过菜单
##   --seed=<整数>                        固定这一局的世界
##   --debug                              开局就打开调试面板（游戏里按 F1）
##   --shot=<png 路径>                    2 秒后截图并退出
##   --size=<宽>x<高>                     自测和截图用多大的窗口（默认是设计尺寸）
##   --selftest=input                     用合成鼠标把手势做一遍，打印结果后退出（不写 =input 只测联机同步）
##   --life=<秒>                          到时退出
##   --lang=zh|en|ja                      这一次用哪种语言（不记住）
##   --resume                             配合 --autostart=single：接着存档玩
##   --sound                              自测、截图和 --life 默认静音，加上这个才出声
##   --cover                              配 --play：摆出暴露的人、被追踪的现金，并打开组织图
##   --trades                             配 --play：摆出新行业的招牌设施、它们出的东西、每种方法卡
##   --film=<文件夹>                      配 --play：机器人慢慢打，每隔几帧存一张半尺寸的图，拼动图用（--frames 存几张，--speed 每帧走几秒，--from 从第几段开始存）
##   --play=N                             机器人打到第 N 段，画面照常画；配 --shot 打完截图，--style 换打法，--focus=<卡的种类> 让说明面板写它

const TableView = preload("res://game/table_view.gd")
const SlingScene = preload("res://sling/sling_scene.gd")
const Defs = preload("res://data/defs.gd")
const Loc = preload("res://core/loc.gd")
const Save = preload("res://core/save.gd")
const UI = preload("res://ui/ui.gd")
const W = preload("res://ui/widgets.gd")
const Snd = preload("res://ui/snd.gd")
const PORT := 7777
const SAVE_EVERY := 30.0
const SNAP_INTERVAL := 0.05

var view: Node = null
var mode := ""
var online := false
var snap_acc := 0.0
var snaps_seen := 0

var ui: CanvasLayer
var menu: Control
var bar: W.Tile
var tools: HBoxContainer
var status: W.Txt
var sound_btns: Array = []      # 菜单和工具栏上各一个
var menu_msg: W.Txt
var ip_edit: LineEdit
var switch_btn: W.Btn
var menu_tiles: Array = []
var args := {}
var resume := false        # 这一次开桌面：接着存档
var save_acc := 0.0


func _ready() -> void:
	var th := Theme.new()
	th.default_font = UI.font()
	th.default_font_size = UI.F_BODY
	get_tree().root.theme = th
	RenderingServer.set_default_clear_color(UI.BOARD)
	add_child(Snd.new())
	_build_ui()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func(): status.text = Loc.tx("已连接，等待主机数据…"))
	multiplayer.connection_failed.connect(func(): _to_menu("连接失败。"))
	multiplayer.server_disconnected.connect(func(): _to_menu("主机已断开。"))
	_parse_args()


# ---------------------------------------------------------------- 身份

func is_host() -> bool:
	return multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


func peer_color(id: int) -> Color:
	return UI.WHITE if id == 1 else UI.YELLOW


# ---------------------------------------------------------------- 界面

func _build_ui() -> void:
	for a in OS.get_cmdline_user_args():       # 语言要在第一个字画出来之前定下
		if a.begins_with("--lang="):
			Loc.set_lang(a.substr(7), false)
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	_build_menu()
	_build_bar()


func _build_bar() -> void:
	if bar != null:
		bar.queue_free()
	bar = W.Tile.new()
	bar.anchor_left = 1.0
	bar.anchor_right = 1.0
	bar.offset_left = -UI.EDGE - UI.COL
	bar.offset_right = -UI.EDGE
	bar.offset_top = UI.EDGE
	bar.visible = false
	ui.add_child(bar)
	status = W.Txt.new("", UI.F_NOTE, false, Color(UI.WHITE, UI.DIM))
	var head := Control.new()      # 状态和音量在同一行，音量从第四条竖线开始
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.custom_minimum_size = Vector2(UI.INNER, UI.F_NOTE)
	head.add_child(status)
	head.add_child(_sound_btn(Vector2(UI.INNER / 4.0 * 3.0, -3.0)))
	bar.body.add_child(head)
	tools = HBoxContainer.new()
	tools.add_theme_constant_override("separation", 20)
	bar.body.add_child(tools)
	switch_btn = W.Btn.new(Loc.tx("切换场景"), _switch_scene)
	tools.add_child(switch_btn)
	tools.add_child(W.Btn.new(Loc.tx("返回菜单"), func(): _to_menu("")))


## 音量：点一下换一档（开、小、关），记在 user://sound.json。按 M 也行。
func _sound_btn(at: Vector2) -> W.Btn:
	var b := W.Btn.new(Loc.t(Snd.level_key()), _next_sound)
	b.position = at
	sound_btns = sound_btns.filter(is_instance_valid)
	sound_btns.append(b)
	return b


func _next_sound() -> void:
	Snd.next_level()
	for b in sound_btns.filter(is_instance_valid):
		b.text = Loc.t(Snd.level_key())
		b.size = b.custom_minimum_size
	Snd.play("press")


func _unhandled_key_input(event: InputEvent) -> void:
	if event.pressed and not event.echo and event.keycode == KEY_M:
		_next_sound()


## 场景把自己的按钮排到工具栏最前面；场景关掉时一起收走。
func add_tools(btns: Array) -> void:
	for i in btns.size():
		tools.add_child(btns[i])
		tools.move_child(btns[i], i)
		view.tree_exiting.connect(btns[i].queue_free)


## 菜单：一块大的写名字，下面四块是四个选择。
## 四块的左边线就是四条竖线，大块里的小字也落在这四条线上。
## 有存档时第一块是「继续」，「新的一局」退到上面那一排小字里。语言也在那一排。
func _build_menu() -> void:
	if menu != null:
		menu.queue_free()
	var saved := Save.has_save()
	menu = ColorRect.new()
	menu.color = UI.PAGE
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(menu)
	var page := Control.new()      # 菜单按设计尺寸排，整块放在画面正中
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.set_anchors_preset(Control.PRESET_CENTER)
	page.offset_left = -UI.VIEW.x * 0.5
	page.offset_right = UI.VIEW.x * 0.5
	page.offset_top = -UI.VIEW.y * 0.5
	page.offset_bottom = UI.VIEW.y * 0.5
	menu.add_child(page)
	var edge := 64.0
	var col := (UI.VIEW.x - edge * 2.0 - UI.GAP * 3.0) / 4.0
	var top := W.Tile.new()
	top.position = Vector2(edge, edge)
	top.size = Vector2(UI.VIEW.x - edge * 2.0, 556)
	top.body.custom_minimum_size = top.size - Vector2.ONE * UI.PAD * 2.0
	page.add_child(top)
	var face := Control.new()
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top.body.add_child(face)
	var inner_h := top.size.y - UI.PAD * 2.0
	face.add_child(W.Txt.new(Loc.tx("叠牌原型"), UI.F_HEAD, true))
	menu_msg = W.Txt.new("", UI.F_HEAD, true, UI.YELLOW)
	menu_msg.position.x = col + UI.GAP
	face.add_child(menu_msg)
	var lang_btn := W.Btn.new("%s　%s" % [Loc.t("ui.lang"), Loc.LANG_NAMES[Loc.lang]], _next_lang)
	lang_btn.position.x = 3.0 * (col + UI.GAP)
	face.add_child(lang_btn)
	face.add_child(_sound_btn(lang_btn.position + Vector2(0.0, UI.F_BODY + 4.0 + UI.GAP)))
	if saved:
		var fresh := W.Btn.new(Loc.t("ui.menu.new"), func(): start_local("table"))
		fresh.position.x = 2.0 * (col + UI.GAP)
		face.add_child(fresh)
	var title := W.Txt.new(Loc.tx("特工事务所"), UI.F_HERO, true)
	title.position.y = inner_h - UI.F_HERO
	face.add_child(title)
	menu_tiles = [top]

	var y := edge + top.size.y + UI.GAP
	var picks := [
		[Loc.t("ui.menu.load"), "", _continue] if saved else [Loc.tx("单人开始"), "", func(): start_local("table")],
		[Loc.tx("建房"), Loc.tx("等另一人加入"), host],
		[Loc.tx("加入"), "", func(): join(ip_edit.text)],
		[Loc.tx("弹射测试"), "", func(): start_local("sling")],
	]
	for i in picks.size():
		var b := W.Btn.new(picks[i][0], picks[i][2], true, picks[i][1])
		b.position = Vector2(edge + i * (col + UI.GAP), y)
		b.size = Vector2(col, UI.VIEW.y - edge - y)
		b.primary = i == 0      # 一屏里只有一个主要的选择是黄的
		page.add_child(b)
		menu_tiles.append(b)
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.position = menu_tiles[3].position + Vector2(UI.PAD, UI.PAD + UI.F_TITLE + 12.0)
	ip_edit.size = Vector2(col - UI.PAD * 2.0, 32)
	for k in ["normal", "focus"]:
		var sb: StyleBoxFlat = UI.box(UI.WHITE, UI.R_CHIP).duplicate()
		sb.content_margin_left = 8
		ip_edit.add_theme_stylebox_override(k, sb)
	ip_edit.add_theme_color_override("font_color", UI.BLACK)
	ip_edit.add_theme_color_override("caret_color", UI.BLACK)
	ip_edit.add_theme_color_override("selection_color", UI.YELLOW)
	ip_edit.add_theme_color_override("font_selected_color", UI.BLACK)
	page.add_child(ip_edit)
	_show_menu()


func _show_menu() -> void:
	menu.visible = true
	for i in menu_tiles.size():
		menu_tiles[i].reveal(i * UI.T_STAGGER)


func _next_lang() -> void:
	Loc.set_lang(Loc.LANGS[(Loc.LANGS.find(Loc.lang) + 1) % Loc.LANGS.size()])
	_build_menu()
	_build_bar()


func _continue() -> void:
	resume = true
	start_local("table")
	resume = false


## 单人的桌面才存档；自测和截图不存。
func _can_save() -> bool:
	return view != null and mode == "table" and not online and view.state != null and view.state.has_method("dump") \
		and not (args.has("selftest") or args.has("shot") or args.has("life") or args.has("play"))


func _save() -> void:
	if _can_save():
		Save.write(view.state)


# ---------------------------------------------------------------- 开始 / 结束

func start_local(scene: String) -> void:
	_reset_peer()
	status.text = Loc.tx("单人")
	_set_scene(scene)


func host() -> void:
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, 1)
	if err != OK:
		menu_msg.text = Loc.tx("建房失败（端口 %d 被占用？）" % PORT)
		return
	multiplayer.multiplayer_peer = peer
	online = true
	status.text = Loc.tx("主机 · 端口 %d · 等待加入" % PORT)
	_set_scene("table")


func join(ip: String) -> void:
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), PORT)
	if err != OK:
		menu_msg.text = Loc.tx("无法连接。")
		return
	multiplayer.multiplayer_peer = peer
	online = true
	menu.visible = false
	bar.reveal()
	switch_btn.visible = false
	status.text = Loc.tx("连接中…")


func _reset_peer() -> void:
	if online:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	snaps_seen = 0


func _to_menu(msg: String) -> void:
	_save()
	_reset_peer()
	if view != null:
		view.queue_free()
		view = null
	mode = ""
	_build_menu()
	bar.visible = false
	menu_msg.text = Loc.tx(msg)


func _set_scene(scene: String) -> void:
	if view != null:
		view.queue_free()
	view = TableView.new() if scene == "table" else SlingScene.new()
	view.main = self
	add_child(view)
	mode = scene
	menu.visible = false
	bar.reveal()
	switch_btn.visible = is_host()


func _switch_scene() -> void:
	if is_host():
		_set_scene("sling" if mode == "table" else "table")


func _on_peer_connected(id: int) -> void:
	if is_host():
		status.text = Loc.tx("主机 · 玩家已加入")
		print("peer connected: ", id)


func _on_peer_disconnected(id: int) -> void:
	if is_host():
		status.text = Loc.tx("主机 · 对方已离开")
		if view != null:
			view.host_intent(id, "leave", null)


# ---------------------------------------------------------------- 同步

func _process(delta: float) -> void:
	if view == null or not is_host():
		return
	view.host_tick(delta)
	save_acc += delta
	if save_acc >= SAVE_EVERY:
		save_acc = 0.0
		_save()
	var d: Dictionary = view.host_snapshot()
	view.apply_snapshot(d)
	if online:
		snap_acc += delta
		if snap_acc >= SNAP_INTERVAL and not multiplayer.get_peers().is_empty():
			snap_acc = 0.0
			snap.rpc(d)


## 玩家输入的唯一出口。
func send(kind: String, arg: Variant = null) -> void:
	if is_host():
		if view != null:
			view.host_intent(my_id(), kind, arg)
	else:
		intent.rpc_id(1, kind, arg)


@rpc("any_peer", "call_remote", "reliable")
func intent(kind: String, arg: Variant) -> void:
	if not is_host() or view == null:
		return
	view.host_intent(multiplayer.get_remote_sender_id(), kind, arg)


@rpc("authority", "call_remote", "reliable")
func snap(d: Dictionary) -> void:
	if is_host():
		return
	if mode != d.get("scene", ""):
		_set_scene(d.scene)
		status.text = Loc.tx("已加入")
	view.apply_snapshot(d)
	snaps_seen += 1


# ---------------------------------------------------------------- 调试参数

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	if not args.has("sound") and ["selftest", "shot", "play", "life"].any(func(k): return args.has(k)):
		AudioServer.set_bus_mute(0, true)
	if ["selftest", "shot", "play"].any(func(k): return args.has(k)) and DisplayServer.get_name() != "headless":      # 自测和截图固定用设计尺寸，不受显示器影响
		var wh: PackedStringArray = args.get("size", "%dx%d" % [UI.VIEW.x, UI.VIEW.y]).split("x")
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(int(wh[0]), int(wh[1]))
	match args.get("autostart", ""):
		"single":
			resume = args.has("resume")
			start_local("table")
			resume = false
		"sling":
			start_local("sling")
		"host":
			host()
		"join":
			join("127.0.0.1")
	if args.has("debug") and view != null and mode == "table":
		view.toggle_debug()
	if args.has("play") and view != null and mode == "table":
		_play.call_deferred()
	elif args.has("shot"):
		_shot.call_deferred(args["shot"])
	if args.has("selftest"):
		_selftest.call_deferred()
	if args.has("life"):
		get_tree().create_timer(float(args["life"])).timeout.connect(func(): get_tree().quit())


## --play=N：机器人只发意图打到第 N 段，画面照常画。
func _play() -> void:
	var st = view.state
	var bot = load("res://tests/bot.gd").new(st, args.get("style", "plain"))
	var want := int(args["play"])
	if args.has("film"):      # --film=<文件夹>：按看得清的速度打，每 0.2 秒存一帧（半尺寸），存够 --frames 帧就退出。拼动图用
		var n := 0
		var f := 0
		while n < int(args.get("frames", "200")) and st.result == "":
			if f % 10 == 0:
				bot.step()
			st.tick(float(args.get("speed", "0.1")))
			await RenderingServer.frame_post_draw
			if f % 12 == 0 and st.stage >= int(args.get("from", "-9")):
				var img := get_viewport().get_texture().get_image()
				img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_LANCZOS)
				img.save_png("%s/f%04d.png" % [args["film"], n])
				n += 1
			f += 1
		get_tree().quit()
		return
	var guard := 0
	while st.stage < want and st.result == "" and guard < 4000:
		guard += 1
		bot.step()
		for i in 12:
			st.tick(0.25)
		if guard % 4 == 0:
			await get_tree().process_frame
	if args.has("more"):      # 再走几步
		for i in int(args["more"]):
			bot.step()
			for k in 12:
				st.tick(0.25)
	if args.has("cover"):      # 看掩护那一套的样子：一个人暴露、几张被追踪的现金、打开组织图
		st._expose(st.my_people()[0], -1)
		st._give_marked(3, st._desk_spot())
		view._toggle(view.chart_tile)
		await get_tree().create_timer(1.5).timeout      # 等面板展开完
	if args.has("trades"):      # 看新行业和方法卡的样子：每种招牌设施一处、它出的东西、每种方法一张
		for key in ["crypto", "cartel", "arms", "hawala"]:
			var kindred: Dictionary = Defs.ORG_TYPES[key]
			var pl: int = st._new_card("place", kindred.sign[0])
			st.cards[pl].own = true
			st.cards[pl].sub = kindred.sign[0]
			st.cards[pl].does = kindred.sign[1]
			st._add_to_stack(pl, st._new_stack(st._desk_spot()))
			if Defs.WORKS[kindred.sign[1]].has("made"):
				var had: Array = st.cards.keys()
				st._give("item", 1, st._desk_spot(), str(Defs.WORKS[kindred.sign[1]].icon))
				for c in st.cards:
					if not had.has(c):
						st.cards[c].name = "@made." + str(kindred.sign[1])
						st.cards[c].sub = Defs.WORKS[kindred.sign[1]].made
		var shown := -1
		for key in Defs.METHODS:
			if not st.cards.values().any(func(c): return c.own and c.get("method", "") == key):
				shown = st._give_method(key, st._desk_spot())
		view.focus = {"cid": shown, "type": "item"}
		await get_tree().create_timer(1.5).timeout
	if args.has("focus"):
		for cid in st.cards:
			if st.cards[cid].type == args["focus"] and not st._hidden(cid):
				view.focus = {"cid": cid, "type": args["focus"]}
	if args.has("hold"):      # 拿起一个自己人，看拿着牌时的样子
		var mine: Array = st.my_people().filter(func(p): return st.stacks[st.cards[p].stack].cards.size() == 1)
		if not mine.is_empty():
			st.intent(view.main.my_id(), "take", mine[0])
	print("PLAY stage %d after %.0f s, cards %d" % [st.stage, st.elapsed, st.cards.size()])
	if args.has("shot"):
		await _shot(args["shot"])
	else:
		get_tree().quit()


func _shot(path: String) -> void:
	if args.has("zoom") and view != null:      # --zoom=0.5：截拉远以后的样子
		view.cam.zoom = Vector2.ONE * float(args["zoom"])
	await get_tree().create_timer(2.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()


func _mouse(world: Vector2, pressed: Variant) -> void:
	var sp: Vector2 = get_viewport().get_canvas_transform() * world
	var ev: InputEventMouse
	if pressed == null:
		ev = InputEventMouseMotion.new()
	else:
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = pressed
		ev = b
	ev.position = sp
	ev.global_position = sp
	get_viewport().push_input(ev)


func _drag(from: Vector2, to: Vector2, release := true) -> void:
	_mouse(from, null)
	await _wait(0.08)
	_mouse(from, true)
	await _wait(0.08)
	for k in [0.25, 0.5, 0.75, 1.0]:
		_mouse(from.lerp(to, k), null)
		await _wait(0.06)
	if release:
		_mouse(to, false)
	await _wait(0.4)


func _report(name: String, cond: bool) -> bool:
	print(("PASS  " if cond else "FAIL  ") + name)
	return cond


## 用合成鼠标事件把基础交互各做一遍（仅主机/单人）。
func _gesture_test() -> bool:
	var st = view.state
	var all := true
	var half := Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5
	var pin: Vector2 = view.PIN_OFF
	var body := Vector2(30, 60)
	var find := func(type: String, own: bool) -> Array:
		return st.cards.keys().filter(func(id): return st.cards[id].type == type and st.cards[id].own == own)
	var click := func(pos: Vector2) -> void:
		await _drag(pos, pos + Vector2(2, 1))
	var same := func(a: int, b: int) -> bool:
		return st.cards.has(a) and st.cards.has(b) and st.cards[a].stack == st.cards[b].stack
	await _wait(1.0)
	var agent: int = find.call("person", true)[0]
	var job: int = st.job.card
	var subject: int = st.card_of[st.job.subject]
	all = _report("start: one agent, some cash, one commission and the thing it asks about", st.my_people().size() == 1
		and find.call("cash", true).size() == Defs.START_CASH + Defs.CASE_CASH and not st.cards[subject].own) and all

	# 搬动
	var from: Vector2 = st.card_pos(agent)
	await _drag(from + body, from + body + Vector2(0, 330))
	all = _report("drag: a card moves with the mouse", st.card_pos(agent).distance_to(from + Vector2(0, 330)) < 2.0) and all
	var home: Vector2 = st.card_pos(subject)
	await _drag(home + body, st.card_pos(agent) + Vector2(250, 60))
	all = _report("drag: someone else's card stays on the board", st.card_pos(subject).x < Defs.BOARD.end.x) and all

	# 连：从图钉拉线到别人的卡上，远远地查。线拉到卡上就行，带几点就翻几个「?」
	await _drag(st.card_pos(agent) + pin, st.card_pos(job) + half)
	await _drag(st.card_pos(agent) + pin, st.card_pos(agent) + Vector2(150, 200))
	all = _report("link: a line dropped on the commission or on empty table does nothing", st.links.is_empty()) and all
	await _drag(st.card_pos(agent) + pin, st.card_pos(subject) + Vector2(40, 40))
	all = _report("link: a line dropped on someone else's card looks into it", st.links.size() == 1) and all
	await click.call((st.card_center(agent) + st.card_center(subject)) * 0.5)
	all = _report("link: clicking the knot calls it off", st.links.is_empty()) and all
	var before: int = st.price(subject)
	for i in 4:
		if not st.answers().is_empty():
			break
		await _drag(st.card_pos(agent) + pin, st.card_pos(subject) + Vector2(40, 40))
		send("debug", ["finish", 0])
		await _wait(0.3)
	await _wait(0.8)
	all = _report("link: a point on the line turns one “?”: the price drops and what it leads to is dealt out", st.price(subject) < before and not st.answers().is_empty()
		and view.snap.links.any(func(l): return l[4] == "ans")) and all
	all = _report("link: he never left your side, and the card is still theirs", not st.mine(subject) and not same.call(agent, subject)
		and st.card_pos(agent).x > Defs.BOARD.end.x) and all

	# 委托
	var ans: int = st.answers().keys()[0]
	await _drag(st.card_pos(subject) + body, st.card_pos(job) + half)
	all = _report("commission: a wrong card does not count and goes back to the board", st.jobs_done == 0 and st.card_pos(subject).x < Defs.BOARD.end.x) and all
	await _drag(st.card_pos(ans) + body, st.card_pos(job) + half)
	all = _report("commission: the answer does, and comes back", st.jobs_done == 1 and st.cards.has(ans) and st.card_pos(ans).x < Defs.BOARD.end.x
		and st.picks.size() == 3) and all
	await _wait(0.8)
	var pick: int = st.stacks[st.picks[1]].cards[0]
	var rest: Array = [st.stacks[st.picks[0]].cards[0], st.stacks[st.picks[2]].cards[0]]
	await _drag(st.card_pos(pick) + body, st.card_pos(pick) + body + Vector2(0, -160))
	all = _report("commission: picking one of three up lets the other two go", st.mine(pick) and st.picks.is_empty()
		and rest.all(func(c): return not st.cards.has(c))) and all

	# 叠：拿
	for sl in st.open_slots(ans):      # 先查清，只剩实心点
		if st.price(ans) > 2 and st.slot_state(st.cards[ans].obj, sl) == "q":
			st._open(ans, sl)
	if st.price(ans) < 2:
		st.cards[ans].level += 1      # 要正好差 1 点
	await _wait(0.6)
	var money: int = find.call("cash", true)[-1]
	st.cards[ans].erase("able")      # 手势自测要一回就过来、过来就能用的人；多轮劝诱和职员在逻辑测试里
	st.cards[ans].erase("staff")
	var alone: Vector2 = st.card_pos(money)
	await _drag(st.card_pos(money) + body, st.card_pos(ans) + half)
	all = _report("take: cash alone cannot be stacked on someone", not same.call(money, ans)) and all
	from = st.card_pos(agent)
	await _drag(from + body, st.card_pos(ans) + half)
	all = _report("take: a person can, and the price shows what is paid", same.call(agent, ans) and view.ex[ans].dots[2] == 1) and all
	money = find.call("cash", true)[-1]
	await _drag(st.card_pos(money) + body, st.card_pos(ans) + half)
	all = _report("take: with cash on top the points are enough", same.call(money, ans)) and all
	send("debug", ["speed", 10])
	await _wait(1.6)
	send("debug", ["speed", 1])
	all = _report("take: the card is yours, the cash is gone, your person is back and has grown", st.mine(ans) and not st.cards.has(money)
		and st.points(agent) == 2 and st.card_pos(agent).distance_to(from) < 2.0 and st.card_pos(ans).x > Defs.BOARD.end.x) and all

	# 组织：收起、摆出
	await _wait(0.8)
	var org: int = find.call("org", false)[0] if not find.call("org", false).is_empty() else -1
	all = _report("setup: taking a person turns up the organization they work for", org != -1) and all
	if org != -1:
		st._open(org, "pos")
		await _wait(0.6)
		var n: int = view.snap.stacks.size()
		await click.call(st.card_pos(org) + half)
		await _wait(0.5)
		all = _report("org: clicking it folds its cards away", view.snap.stacks.size() < n) and all
		await click.call(st.card_pos(org) + half)
		await _wait(0.5)
		all = _report("org: clicking again lays them out", view.snap.stacks.size() == n) and all

	# 锁：他们在瞒的空心点，要它认的本事才填得掉
	var shut := -1
	for obj in st.seats(st.world.orgs[0]):
		if st.world.objs[obj].kind == "person" and not st.got.has(obj) and shut == -1:
			shut = st._put(obj, Vector2(1100, 900))
			for eid in st.world.adj[obj]:
				st.world.edges[eid].hide = "a" if st.world.edges[eid].a == obj else "b"
	await _wait(0.8)
	all = _report("setup: a card with something hidden", shut != -1 and not st.open_slots(shut).is_empty()) and all
	if shut != -1:
		var grown: Dictionary = st.cards[agent].icons
		for icons in [{"tech": 9}, {"talk": 9}]:
			st.cards[agent].icons = icons
			await _wait(0.2)
			await _drag(st.card_pos(agent) + pin, st.card_pos(shut) + Vector2(40, 40))
			var right: bool = icons.has("talk")
			all = _report("lock: a %s cannot open what a person hides" % icons.keys()[0] if not right else "lock: someone with standing enough can",
				(st.links.size() == 1) == right) and all
		st.links.clear()
		st.cards[agent].icons = grown

	# 叠：用。黑市
	st._give("item", 1, st.card_pos(agent), "talk")
	await _wait(0.6)
	var gift: int = find.call("item", true)[-1]
	var market: int = find.call("place", true)[0]
	await _drag(st.card_pos(gift) + body, st.card_pos(market) + half)
	all = _report("use: a thing can be stacked on the market", same.call(gift, market)) and all
	await _drag(st.card_pos(ans) + body, st.card_pos(market) + half)
	all = _report("use: a second person cannot", not same.call(ans, market)) and all
	var had: int = st.purse().size()
	send("debug", ["speed", 10])
	await _wait(1.0)
	send("debug", ["speed", 1])
	all = _report("use: the thing is sold for cash", not st.cards.has(gift) and st.purse().size() == had + 1) and all
	await _drag(st.card_pos(agent) + body, Vector2(1700, 900) + body)

	# 框选后一起搬
	var p1: Vector2 = st.card_pos(agent)
	await _drag(st.card_pos(ans) + body, p1 + Vector2(130, 0) + body)
	var p2: Vector2 = st.card_pos(ans)
	await _drag(p1 - Vector2(20, 20), p2 + half * 2.0 + Vector2(10, 10))
	await _drag(p1 + body, p1 + body + Vector2(0, 90))
	all = _report("group: box-select, then dragging one pile moves them all", st.card_pos(agent).distance_to(p1 + Vector2(0, 90)) < 2.0
		and st.card_pos(ans).distance_to(p2 + Vector2(0, 90)) < 2.0) and all
	await click.call(Vector2(1652, 1220))
	await _drag(st.card_pos(ans) + body, st.card_pos(agent) + half)
	all = _report("stack: your own cards stack freely", same.call(ans, agent)) and all
	await _drag(st.card_pos(agent) + Vector2(30, 10), st.card_pos(agent) + Vector2(30, 10) + Vector2(0, -60))
	all = _report("stack: dragging the bottom card carries the pile", same.call(ans, agent)) and all
	await _wait(1.0)
	all = _report("anim: once things settle nothing is left mid-motion", view.ghosts.is_empty() and view.slip.is_empty()
		and view.pop.is_empty() and view.flips.is_empty() and view.lift.is_empty()) and all
	var silent: Array = ["pick", "drop", "stack", "yarn", "reel", "catch", "link", "cut", "slack", "found",
		"out", "in", "good", "solved", "select", "cash"].filter(func(id): return not Snd.heard.has(id))
	all = _report("sound: every gesture above made its sound %s" % [silent], silent.is_empty()) and all
	print("SELFTEST gestures: %s" % ("OK" if all else "FAIL"))
	return all


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _selftest() -> void:
	var waited := 0.0
	while view == null and waited < 5.0:
		await _wait(0.1)
		waited += 0.1
	if view == null:
		print("SELFTEST FAIL: no scene")
		get_tree().quit(1)
		return
	if view.state != null and view.state.has_method("skip_intro"):      # 手势自测从第一段开始，接头另有逻辑测试
		view.state.skip_intro()
	await _wait(0.3)
	var ok := false
	if args["selftest"] == "input":
		ok = await _gesture_test()
	elif mode == "table":
		# 把第一张特工拖到固定位置，再从快照里确认
		var cid := -1
		for s in view.snap.stacks:
			if s.c[0][1] == "person":
				cid = s.c[0][0]
				break
		send("take", cid)
		send("move", Vector2(300, 900))
		send("drop")
		await _wait(0.6)
		for s in view.snap.stacks:
			if s.c[0][0] == cid:
				ok = is_equal_approx(s.x, 300.0) and is_equal_approx(s.y, 900.0) and s.h == 0
		print("SELFTEST table (host=%s): %s" % [is_host(), "OK" if ok else "FAIL"])
	else:
		# 向右满力发射圆 A：应撞上固定卡 A 后弹回并最终停下
		var x0: float = view.snap.c[0][0]
		send("aim", 0)
		send("launch", [0, Vector2(240, 0)])
		await _wait(0.4)
		var moving: bool = view.snap.c[0][2]
		var max_x := x0
		for i in 80:
			await _wait(0.1)
			max_x = maxf(max_x, view.snap.c[0][0])
		var c: Array = view.snap.c[0]
		var inside: bool = c[0] > 18 and c[0] < 982 and c[1] > 18 and c[1] < 682
		ok = moving and not c[2] and inside and max_x > 500.0 and max_x < 590.0   # 高速时允许一帧内几像素的瞬时陷入
		print("SELFTEST sling: %s (start x=%.0f, max x=%.1f, rest at %.1f,%.1f, stopped=%s)"
			% ["OK" if ok else "FAIL", x0, max_x, c[0], c[1], not c[2]])
	get_tree().quit(0 if ok else 1)
