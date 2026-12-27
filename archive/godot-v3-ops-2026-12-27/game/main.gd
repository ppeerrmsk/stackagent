extends Node
## 入口：菜单、联机、场景切换。主机权威：客户端只发 intent，主机广播 snap。
##
## 调试参数（写在 `--` 之后）：
##   --autostart=single|sling|host|join   跳过菜单
##   --seed=<整数>                        固定这一局的世界
##   --demo=N                             自动结掉 N 个案子再查两步（截图用）
##   --debug                              开局就打开调试面板（游戏里按 F1）
##   --shot=<png 路径>                    2 秒后截图并退出
##   --size=<宽>x<高>                     自测和截图用多大的窗口（默认是设计尺寸）
##   --selftest                           跑一段自动操作并打印结果后退出（=input 手势；=ops 经营层的界面）
##   --life=<秒>                          到时退出
##   --lang=zh|en|ja                      这一次用哪种语言（不记住）
##   --ops=off                            只留调查那一层，不开经营层（手势自测默认这样）
##   --resume                             配合 --autostart=single：接着存档玩
##   --sound                              自测、截图和 --life 默认静音，加上这个才出声
##   --play=N                             经营层自测：机器人打 N 章，画面照常画（见 tests/ops_bot.gd）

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
		and not (args.has("selftest") or args.has("shot") or args.has("demo") or args.has("life") or args.has("play"))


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
	if args.get("selftest", "") == "input" and not args.has("ops"):
		args["ops"] = "off"      # 手势自测只测卡牌底层和调查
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
	if args.has("demo") and view != null and mode == "table":
		_demo.call_deferred()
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


## 一名“理想玩家”走一步（规则层自带，只发意图）。返回这一步有没有做成什么。演示和自测用。
func _auto_step(st) -> bool:
	return st.auto_step() != ""


## --demo=N：自动结掉 N 个案子，再往下查两步，并把板上的组织打开。截图用。
func _demo() -> void:
	var st = view.state
	var n := int(args["demo"]) if args["demo"] != "" else 0
	var guard := 0
	while st.solved < n and guard < 400:
		guard += 1
		if not _auto_step(st):
			break
	for i in 2:
		_auto_step(st)
	for cid in st.cards.keys():
		if st.cards.has(cid) and st.cards[cid].type == "org" and st._slot_cards(cid).is_empty():
			st.open_card(cid)


## --play=N：机器人只发意图打到第 N 章，画面照常画；中途的简报、战斗都会经过。
## 配 --shot 时打完截图；--open=archive|brief 让那一屏留在画面上；--focus=<卡的种类> 让说明面板写它。
func _play() -> void:
	var st = view.state
	var bot = load("res://tests/ops_bot.gd").new(st)
	var want := int(args["play"])
	var guard := 0
	var hold: String = args.get("open", "")
	while st.sys.campaign.rank() < want and guard < 40000:
		guard += 1
		bot.step()
		for i in 4:
			st.tick(0.5)
		if guard % 20 == 0:
			await get_tree().process_frame
	if hold != "brief" and st.sys.campaign.brief != "":
		st.intent(1, "brief_ok", null)
	await _wait(0.5)
	if hold == "archive":
		view.archive_view.toggle()
	if args.has("focus"):
		for cid in st.cards:
			if st.cards[cid].type == args["focus"] and not st._hidden(cid):
				view.focus = {"cid": cid, "type": args["focus"]}
				view.cam.position = st.card_center(cid) + Vector2(-200, 100)
				break
	print("PLAY reached %s after %.0f s, cards %d" % [st.sys.campaign.chap, st.elapsed, st.cards.size()])
	if args.has("shot"):
		await _shot(args["shot"])
	else:
		get_tree().quit()


func _shot(path: String) -> void:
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
	var pin := Vector2(Defs.CARD_W - 11, 12)
	var agents := func() -> Array:
		return st.cards.keys().filter(func(id): return st.cards[id].type == "agent")
	var runs := func() -> Array:
		return st.links.values().filter(func(l): return l.state == "run")
	var click := func(pos: Vector2) -> void:
		await _drag(pos, pos + Vector2(2, 1))

	# 容器：点一下事务所，特工出来
	all = _report("start: only the office and the first case are on the table", agents.call().is_empty()
		and st.active_cases().size() == 1) and all
	await click.call(st.card_pos(st.office) + half)
	all = _report("container: clicking the office deals its agent out", agents.call().size() == 1
		and st.cards[st.office].inside_n == 0) and all
	var agent: int = agents.call()[0]
	var key: String = st.active_cases()[0]
	var c: Dictionary = st.cases[key]
	var subject: int = c.cards[c.starts[0]]

	# 搬动（等飞出来的卡落定）
	await _wait(1.0)
	var from: Vector2 = st.card_pos(agent)
	await _drag(from + Vector2(30, 60), from + Vector2(30, 60) + Vector2(10, 170))
	all = _report("drag: an agent card moves with the mouse", st.card_pos(agent).distance_to(from + Vector2(10, 170)) < 2.0) and all
	var office_at: Vector2 = st.card_pos(st.office)
	await _drag(office_at + half, office_at + half + Vector2(6, -40))
	all = _report("drag: an openable card can still be carried", st.card_pos(st.office).distance_to(office_at + Vector2(6, -40)) < 2.0) and all

	# 缺东西就不允许行动
	await _drag(st.card_pos(agent) + pin, st.card_pos(st.office) + half)
	await _drag(st.card_pos(agent) + pin, st.card_pos(c.card) + half)
	await _drag(st.card_pos(agent) + pin, st.card_pos(agent) + Vector2(300, 400))
	all = _report("yarn: a line dropped on the office, the case file or empty table does nothing", runs.call().is_empty()
		and st.log.size() == view.snap.log.size()) and all
	var log_before: int = st.log.size()

	# 调查 = 从特工的图钉拉线到卡上
	await _drag(st.card_pos(agent) + pin, st.card_pos(subject) + Vector2(40, 40))
	all = _report("yarn: a line from the agent's pin to a card starts an investigation", runs.call().size() == 1
		and runs.call()[0].a == agent and runs.call()[0].b == subject) and all
	all = _report("sound: a line that catches sounds once, one that does not goes slack", Snd.heard.get("link", 0) == 1
		and Snd.heard.get("slack", 0) == 3) and all
	var a_at: Vector2 = st.card_pos(agent)
	await _drag(a_at + pin, st.card_pos(subject) + Vector2(40, 40))
	all = _report("yarn: a busy agent has no pin (the same drag only moves the card)", runs.call().size() == 1
		and st.card_pos(agent) != a_at) and all
	var lid: int = st.links.keys().filter(func(id): return st.links[id].state == "run")[0]
	await click.call((st.card_center(agent) + st.card_center(subject)) * 0.5)
	all = _report("yarn: clicking the knot calls the investigation off", not st.links.has(lid) and runs.call().is_empty()) and all
	await _drag(st.card_pos(agent) + Vector2(30, 60), Vector2(1080, 700))

	# 指定查哪一张小牌
	var rows: Array = st._rows(subject)
	var k := -1
	for i in rows.size():
		if rows[i][2] == "q":
			k = i
	await _drag(st.card_pos(agent) + pin, view._chip_rect(st.card_pos(subject), k).get_center())
	all = _report("yarn: dropping the line on one chip investigates that question", runs.call().size() == 1
		and runs.call()[0].slot == rows[k][0]) and all
	send("debug", ["finish", 0])
	await _wait(0.5)
	all = _report("probe: finishing flips the chip, a new card flies out, yarn joins the two cards",
		c.cards.size() >= 2 and st.links.values().any(func(l): return l.state == "yes") and st.log.size() > log_before) and all

	# 叠放（卡牌底层）
	var other := -1
	for obj in c.cards:
		if c.cards[obj] != subject:
			other = c.cards[obj]
	var o_at: Vector2 = st.card_pos(other)
	await _drag(st.card_pos(agent) + Vector2(30, 60), o_at + half)
	all = _report("stack: dropping a card on another card stacks them", st.cards[agent].stack == st.cards[other].stack) and all
	await _drag(st.card_pos(other) + Vector2(30, 10), st.card_pos(other) + Vector2(30, 10) + Vector2(0, 160))
	all = _report("stack: dragging the bottom card carries the pile", st.cards[agent].stack == st.cards[other].stack
		and st.card_pos(other).distance_to(o_at + Vector2(0, 160)) < 2.0) and all
	await _drag(st.card_pos(agent) + Vector2(30, 60), Vector2(1080, 700))
	all = _report("stack: dragging the top card takes it off the pile", st.cards[agent].stack != st.cards[other].stack) and all

	# 结案：答案出现后把答案卡叠到案卷上
	var guard := 0
	while not st.lit(key) and guard < 30:
		guard += 1
		st.auto_step()
	await _wait(0.4)
	var ans: int = c.cards[c.answer_obj]
	var wrong := -1
	for obj in c.cards:
		if obj != c.answer_obj:
			wrong = c.cards[obj]
	await _drag(st.card_pos(wrong) + Vector2(30, 60), st.card_pos(c.card) + half)
	all = _report("answer: a wrong card cannot be stacked on the case file", st.solved == 0 and st.cards.has(wrong)
		and st.cards[wrong].stack != st.cards[c.card].stack) and all

	# 点案卷：收起 / 展开线索板
	var shown := func() -> int:
		var n := 0
		for s in view.snap.stacks:
			for card in s.c:
				if card[1] != "agent" and card[1] != "office" and card[1] != "case":
					n += 1
		return n
	var before: int = shown.call()
	await click.call(st.card_pos(c.card) + half)
	await _wait(1.0)
	all = _report("anim: once things settle nothing is left mid-motion", view.ghosts.is_empty() and view.slip.is_empty()
		and view.pop.is_empty() and view.flips.is_empty() and view.lift.is_empty()) and all
	all = _report("fold: clicking the case file puts its board away", shown.call() == 0 and view.snap.boards.is_empty()
		and view.snap.links.is_empty()) and all
	await click.call(st.card_pos(c.card) + half)
	all = _report("fold: clicking it again lays the board out as it was", shown.call() == before and view.snap.boards.size() == 1) and all

	await _drag(st.card_pos(ans) + Vector2(30, 60), st.card_pos(c.card) + half)
	all = _report("answer: stacking the answer card on the case file closes the case", st.solved == 1
		and not st.cards.has(ans) and st.active_cases().size() == 1 and st.active_cases()[0] != key) and all

	# 框选后一起搬
	var p1: Vector2 = st.card_pos(agent)
	var p2: Vector2 = st.card_pos(st.office)
	var box := Rect2(p1, Vector2(Defs.CARD_W, Defs.CARD_H)).merge(Rect2(p2, Vector2(Defs.CARD_W, Defs.CARD_H))).grow(20.0)
	await _drag(box.position, box.end)
	await _drag(st.card_pos(agent) + Vector2(30, 60), st.card_pos(agent) + Vector2(30, 60) + Vector2(0, 90))
	all = _report("group: box-select, then dragging one pile moves them all", st.card_pos(agent).distance_to(p1 + Vector2(0, 90)) < 2.0
		and st.card_pos(st.office).distance_to(p2 + Vector2(0, 90)) < 2.0) and all
	await click.call(Vector2(700, 300))

	# 组织是容器
	guard = 0
	var org := -1
	while org == -1 and guard < 300:
		guard += 1
		for cid in st.cards:
			if st.cards[cid].type == "org" and st.cases.has(st.cards[cid].case) and st._slot_cards(cid).is_empty() \
					and st.snapshot().stacks.any(func(s): return s.c[0][0] == cid and s.c[0][5].find("位置 0/") == -1 or true):
				var free := 0
				for eid in st.Gen.slot_edges(st.world, st.cards[cid].obj, "pos"):
					if st.slot_state(st.cards[cid].case, st.cards[cid].obj, "pos:%d" % eid) == "q":
						free += 1
				if free >= 2:
					org = cid
		if org == -1 and not _auto_step(st):
			break
	await _wait(0.5)
	all = _report("setup: an organization with unknown positions is on a board", org != -1) and all
	if org != -1:
		var idle := -1
		for cid in agents.call():
			if not st.agent_busy(cid):
				idle = cid
		await _drag(st.card_pos(idle) + pin, st.card_pos(org) + half)
		all = _report("org: an organization cannot be investigated directly", runs.call().is_empty()) and all
		await click.call(st.card_pos(org) + half)
		var slots: Array = st._slot_cards(org)
		all = _report("org: clicking it deals its unknown positions out face down", slots.size() >= 2) and all
		await click.call(st.card_pos(org) + half)
		all = _report("org: clicking it again takes them back in", st._slot_cards(org).is_empty()) and all
		await click.call(st.card_pos(org) + half)
		slots = st._slot_cards(org)
		var slot_card: int = slots[0]
		for sc in slots:      # 位置上的人已经在板上时，翻开后用的是他原来那张卡；这里要看的是翻成新卡，挑一张人还没上板的
			var se: Dictionary = st.world.edges[int(st.cards[sc].slot.substr(4))]
			if not st.cases[st.cards[sc].case].cards.has(st.Gen.other(se, st.cards[sc].obj)):
				slot_card = sc
				break
		await _drag(st.card_pos(idle) + pin, st.card_pos(slot_card) + half)
		all = _report("org: a line to a face-down position investigates it", runs.call().size() == 1 and runs.call()[0].b == slot_card) and all
		send("debug", ["finish", 0])
		await _wait(0.5)
		all = _report("org: the position turns over into a real card joined to the organization by yarn",
			st.cards.has(slot_card) and st.cards[slot_card].type != "slot" and st.links.values().any(func(l):
				return l.state == "yes" and (l.a == slot_card or l.b == slot_card))) and all

	# 收买：现金叠到人身上；你的人交代过的事，点一下小牌就摆出来
	guard = 0
	var mark := -1
	while guard < 300 and mark == -1:
		guard += 1
		for cid in st.cards:
			var pc: Dictionary = st.cards[cid]
			if pc.type == "person" and st.cases.has(pc.case) and not st.allies.has(pc.obj) and st.price(pc.obj) <= st.cash() \
					and st.stacks[pc.stack].cards.size() == 1:
				mark = cid
		if mark == -1 and not _auto_step(st):
			break
	await _wait(0.8)
	all = _report("setup: someone on a board can be afforded", mark != -1) and all
	if mark != -1:
		var purses := func() -> Array:
			return st.stacks.values().filter(func(s): return st.cards[s.cards[0]].type == "cash").map(func(s): return s.cards[0])
		for i in 2:
			st._pay(1, st.card_pos(st.office))
		await _wait(0.6)
		all = _report("cash: each payment is its own pile, nobody tidies them for you", purses.call().size() > 1) and all
		while purses.call().size() > 1:      # 自己把现金并成一摞
			var p: Array = purses.call()
			view.cam.position = (st.card_center(p[0]) + st.card_center(p[1])) * 0.5
			await _wait(0.1)
			var many: int = p.size()
			await _drag(st.card_pos(p[1]) + Vector2(30, 10), st.card_pos(p[0]) + Vector2(34, 14))
			if purses.call().size() >= many:
				break
		var money: int = purses.call()[0]
		all = _report("cash: dropping one pile on another merges them", purses.call().size() == 1) and all
		view.cam.position = (st.card_center(money) + st.card_center(mark)) * 0.5
		await _wait(0.1)
		var had: int = st.cash()
		var cost: int = st.price(st.cards[mark].obj)
		await _drag(st.card_pos(money) + Vector2(30, 10), st.card_pos(mark) + half)
		all = _report("bribe: a pile of cash dropped on a person makes them yours and takes the price",
			st.allies.has(st.cards[mark].obj) and st.cash() == had - cost) and all
		await _wait(0.4)
		# 剩下的现金还压在他身上：先拿开，露出小牌
		if st.stacks[st.cards[mark].stack].cards.size() > 1:
			var top: int = st.stacks[st.cards[mark].stack].cards[1]
			await _drag(st.card_pos(top) + Vector2(30, 10), Vector2(1300, 330))
	# 以前查到过的事：「…」小牌，点一下就摆出来
	guard = 0
	var pale: Array = []
	while guard < 300 and pale.is_empty():
		guard += 1
		for cid in st.cards:
			if st.cards[cid].case == "" or not st.cases.has(st.cards[cid].case) or st.stacks[st.cards[cid].stack].cards.size() != 1:
				continue
			var prow: Array = st._rows(cid)
			for i in prow.size():
				if prow[i][2] == "have":
					pale = [cid, i]
		if pale.is_empty() and not _auto_step(st):
			break
	await _wait(0.8)
	all = _report("setup: a later board shows something found before as a pale chip", not pale.is_empty()) and all
	if not pale.is_empty():
		var mc: Dictionary = st.cases[st.cards[pale[0]].case]
		var n_before: int = mc.cards.size()
		var t_before: float = st.elapsed
		await click.call(view._chip_rect(st.card_pos(pale[0]), pale[1]).get_center())
		all = _report("known: clicking a pale chip lays out what is already known, no agent needed",
			mc.cards.size() > n_before and runs.call().is_empty() and st.elapsed - t_before < 2.0) and all
	var silent: Array = ["pick", "drop", "stack", "yarn", "reel", "catch", "link", "cut", "slack", "found", "answer",
		"out", "in", "flip", "good", "solved", "select"].filter(func(id): return not Snd.heard.has(id))
	all = _report("sound: every gesture above made its sound %s" % [silent], silent.is_empty()) and all
	print("SELFTEST gestures: %s" % ("OK" if all else "FAIL"))
	return all


## 在屏幕坐标上点一下（面板、按钮用；桌面上的卡用 _drag）
func _tap(sp: Vector2) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = sp
	mv.global_position = sp
	get_viewport().push_input(mv)
	await _wait(0.08)
	for down in [true, false]:
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = down
		b.position = sp
		b.global_position = sp
		get_viewport().push_input(b)
		await _wait(0.08)
	await _wait(0.3)


func _buttons(root: Node) -> Array:
	var out: Array = []
	for c in root.get_children():
		if c is W.Btn:
			out.append(c)
		out.append_array(_buttons(c))
	return out


func _tap_btn(root: Node, k: int) -> void:
	await _tap(_buttons(root)[k].get_global_rect().get_center())


## 经营层的界面自测：简报、叠人出击、战斗里出牌和结束回合、领教范、档案库，都用合成鼠标点一遍。
func _ops_test() -> bool:
	var st = view.state
	var all := true
	var half := Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5
	st.intent(1, "brief_ok", null)      # 开场的简报
	await _wait(0.3)
	await _drag(st.card_pos(st.office) + half, st.card_pos(st.office) + half + Vector2(2, 1))
	await _wait(1.0)
	var agent: int = st.sys.agents.roster()[0]
	while st.sys.campaign.rank() < 4:
		st.intent(1, "brief_ok", null)
		st.debug("chapter", 0)
	await _wait(0.8)
	all = _report("brief: a new chapter opens with its briefing on screen", view.brief_tile.visible and st.sys.campaign.brief != "") and all
	var at: Vector2 = st.card_pos(agent)
	view.pan_to = null
	view.cam.position = st.card_center(agent) + Vector2(-100, 0)
	await _wait(0.3)
	await _drag(st.card_pos(agent) + Vector2(30, 60), st.card_pos(agent) + Vector2(30, 160))
	all = _report("brief: the table does not take input while the briefing is up", st.card_pos(agent) == at) and all
	await _tap_btn(view.brief_tile, 0)
	all = _report("brief: its button puts it away", st.sys.campaign.brief == "") and all

	if not st.cards.values().any(func(c): return c.type == "safehouse"):      # 跳章过来的：安全屋要自己建，这里直接给
		st.sys.economy.give("safehouse", 1, st.sys.economy.home())
	st.sys.threat.cool_t = 0.0
	st.debug("threat", 0)
	st.debug("give", ["target", 1])
	await _wait(0.5)
	var th := -1
	var tg := -1
	for cid in st.cards:
		if st.cards[cid].type == "threat":
			th = cid
		if st.cards[cid].type == "target":
			tg = cid
	all = _report("op: a hostile operation is on the table", th != -1) and all
	view.pan_to = null
	view.cam.position = (st.card_center(agent) + st.card_center(tg)) * 0.5 + Vector2(-120, 0)
	view.cam.zoom = Vector2(0.6, 0.6)
	await _wait(0.4)
	await _drag(st.card_pos(agent) + Vector2(30, 60), st.card_pos(tg) + half)
	all = _report("sortie: an agent can be stacked on the target", st.cards[agent].stack == st.cards[tg].stack) and all
	st.debug("aid", 99)
	await _drag(st.card_pos(tg) + Vector2(30, 10), st.card_pos(tg) + Vector2(32, 11))
	await _wait(0.5)
	all = _report("sortie: clicking the card settles it on the spot and leaves a cleared site", st.cards.has(tg) and st.cards[tg].type == "site") and all
	await _drag(st.card_pos(tg) + Vector2(30, 10), st.card_pos(tg) + Vector2(32, 11))
	await _wait(0.5)
	all = _report("site: clicking the cleared site destroys it", not st.cards.has(tg)) and all
	await _tap_btn(view.goals_tile, 0)
	all = _report("archive: its button opens the archive", view.archive_view.visible) and all
	await _tap_btn(view.archive_view.side, 2)
	all = _report("archive: picking a category lists it", view.archive_view.cat == 2) and all
	var close: Array = _buttons(view.archive_view.side)
	await _tap(close[close.size() - 1].get_global_rect().get_center())
	all = _report("archive: the close button puts it away", not view.archive_view.visible) and all
	print("SELFTEST ops: %s" % ("OK" if all else "FAIL"))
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
	await _wait(0.3)
	var ok := false
	if args["selftest"] == "input":
		ok = await _gesture_test()
	elif args["selftest"] == "ops":
		ok = await _ops_test()
	elif mode == "table":
		# 把第一张特工拖到固定位置，再从快照里确认
		var cid := -1
		for s in view.snap.stacks:
			if s.c[0][1] == "office":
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
