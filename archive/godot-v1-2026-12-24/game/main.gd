extends Node
## 入口：菜单、联机、场景切换。主机权威：客户端只发 intent，主机广播 snap。
##
## 调试参数（写在 `--` 之后）：
##   --autostart=single|sling|host|join   跳过菜单
##   --demo                               摆出一个能同时看到六种交互的场面
##   --demo=tut                           序章做到一半的场面（看左侧引导和桌面指引）
##   --debug                              开局就打开调试面板（游戏里按 F1）
##   --shot=<png 路径>                    2 秒后截图并退出
##   --selftest                           跑一段自动操作并打印结果后退出
##   --life=<秒>                          到时退出

const TableView = preload("res://game/table_view.gd")
const SlingScene = preload("res://sling/sling_scene.gd")
const Defs = preload("res://data/defs.gd")
const PORT := 7777
const SNAP_INTERVAL := 0.05

var font: SystemFont
var view: Node = null
var mode := ""
var online := false
var snap_acc := 0.0
var snaps_seen := 0

var ui: CanvasLayer
var menu: Control
var bar: Control
var status: Label
var menu_msg: Label
var ip_edit: LineEdit
var switch_btn: Button
var args := {}


func _ready() -> void:
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "PingFang SC", "Noto Sans CJK SC"])
	var th := Theme.new()
	th.default_font = font
	th.default_font_size = 16
	get_tree().root.theme = th
	_build_ui()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func(): status.text = "已连接，等待主机数据…")
	multiplayer.connection_failed.connect(func(): _to_menu("连接失败。"))
	multiplayer.server_disconnected.connect(func(): _to_menu("主机已断开。"))
	_parse_args()


# ---------------------------------------------------------------- 身份

func is_host() -> bool:
	return multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


func peer_color(id: int) -> Color:
	return Color(0.25, 0.65, 1.0) if id == 1 else Color(1.0, 0.6, 0.2)


# ---------------------------------------------------------------- 界面

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)

	menu = PanelContainer.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu.custom_minimum_size = Vector2(360, 0)
	menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	ui.add_child(menu)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	menu.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	var title := Label.new()
	title.text = "特工事务所 · 叠牌原型"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_button(box, "单人开始", func(): start_local("table"))
	_button(box, "建房（等另一人加入）", host)
	var row := HBoxContainer.new()
	box.add_child(row)
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ip_edit)
	_button(row, "加入", func(): join(ip_edit.text))
	_button(box, "弹射测试场景", func(): start_local("sling"))
	menu_msg = Label.new()
	menu_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(menu_msg)

	bar = HBoxContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bar.position += Vector2(-10, 8)
	bar.visible = false
	ui.add_child(bar)
	status = Label.new()
	bar.add_child(status)
	switch_btn = _button(bar, "切换场景", _switch_scene)
	_button(bar, "返回菜单", func(): _to_menu(""))


func _button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ---------------------------------------------------------------- 开始 / 结束

func start_local(scene: String) -> void:
	_reset_peer()
	status.text = "单人"
	_set_scene(scene)


func host() -> void:
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, 1)
	if err != OK:
		menu_msg.text = "建房失败（端口 %d 被占用？）" % PORT
		return
	multiplayer.multiplayer_peer = peer
	online = true
	status.text = "主机 · 端口 %d · 等待加入" % PORT
	_set_scene("table")


func join(ip: String) -> void:
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), PORT)
	if err != OK:
		menu_msg.text = "无法连接。"
		return
	multiplayer.multiplayer_peer = peer
	online = true
	menu.visible = false
	bar.visible = true
	switch_btn.visible = false
	status.text = "连接中…"


func _reset_peer() -> void:
	if online:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	snaps_seen = 0


func _to_menu(msg: String) -> void:
	_reset_peer()
	if view != null:
		view.queue_free()
		view = null
	mode = ""
	menu.visible = true
	bar.visible = false
	menu_msg.text = msg


func _set_scene(scene: String) -> void:
	if view != null:
		view.queue_free()
	view = TableView.new() if scene == "table" else SlingScene.new()
	view.main = self
	add_child(view)
	mode = scene
	menu.visible = false
	bar.visible = true
	switch_btn.visible = is_host()


func _switch_scene() -> void:
	if is_host():
		_set_scene("sling" if mode == "table" else "table")


func _on_peer_connected(id: int) -> void:
	if is_host():
		status.text = "主机 · 玩家已加入"
		print("peer connected: ", id)


func _on_peer_disconnected(id: int) -> void:
	if is_host():
		status.text = "主机 · 对方已离开"
		if view != null:
			view.host_intent(id, "leave", null)


# ---------------------------------------------------------------- 同步

func _process(delta: float) -> void:
	if view == null or not is_host():
		return
	view.host_tick(delta)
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
		status.text = "已加入"
	view.apply_snapshot(d)
	snaps_seen += 1


# ---------------------------------------------------------------- 调试参数

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	match args.get("autostart", ""):
		"single":
			start_local("table")
		"sling":
			start_local("sling")
		"host":
			host()
		"join":
			join("127.0.0.1")
	if args.has("demo") and view != null and mode == "table":
		_demo.call_deferred()
	if args.has("debug") and view != null and mode == "table":
		view.debug_box.visible = true
	if args.has("shot"):
		_shot.call_deferred(args["shot"])
	if args.has("selftest"):
		_selftest.call_deferred()
	if args.has("life"):
		get_tree().create_timer(float(args["life"])).timeout.connect(func(): get_tree().quit())


## 摆出一个同时能看到六种交互的场面。
func _demo() -> void:
	var st = view.state
	var find := func(t: String) -> int:
		for cid in st.cards:
			if st.cards[cid].type == t:
				return cid
		return -1
	var put := func(cid: int, pos: Vector2) -> void:
		st.take(1, cid)
		st.move(1, pos)
		st.drop(1)
	if args["demo"] == "tut":
		# 序章做到一半：案情板已经建好，引导正指着要摆上去的证据
		var agent: int = find.call("agent")
		for host in ["stranger", "account", "account", "transfer"]:
			if host == "account":
				put.call(find.call("auth"), st.card_pos(find.call("account")))
			put.call(agent, st.card_pos(find.call(host)))
			for i in 90:
				st.tick(0.1)
			put.call(agent, Vector2(900, 560))
		put.call(find.call("finance"), st.card_pos(agent))
		st.add_board(Defs.TUT_BOARD)
		put.call(find.call("account"), Defs.TUT_BOARD.position + Vector2(40, 60))
		return
	st.skip_tutorial()
	st.add_board(Rect2(900, 830, 620, 330))
	put.call(find.call("account"), Vector2(940, 880))
	put.call(find.call("company"), Vector2(1300, 880))
	put.call(find.call("tower"), Vector2(1300, 1030))
	put.call(find.call("transfer"), Vector2(940, 1030))
	st.add_link(find.call("account"), find.call("company"))
	st.add_link(find.call("account"), find.call("tower"))
	put.call(find.call("agent"), Vector2(1120, 880))
	st.spawn("pack_supply", Vector2(1640, 520))
	view.cam.position += Vector2(0, 300)
	# 让说明面板显示离岸账户，并框住案情板外的两张卡，截图时能看到这两样
	view.focus = {"cid": find.call("account"), "type": "account"}
	view.focus_rel = view._info("account").rel
	view.sel = {"rect": Rect2(1400, 660, 120, 140), "sids": [st.cards[find.call("sample")].stack]}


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


## 用合成鼠标事件把六种基础交互各做一遍（仅主机/单人）。
func _gesture_test() -> bool:
	var st = view.state
	var half := Vector2(40, 50)
	var all := true
	var find := func(t: String, skip := -1) -> int:
		for cid in st.cards:
			if st.cards[cid].type == t and cid != skip:
				return cid
		return -1
	var put := func(cid: int, pos: Vector2) -> void:
		st.take(1, cid)
		st.move(1, pos)
		st.drop(1)
	view.cam.zoom = Vector2(0.6, 0.6)
	view.cam.position = Vector2(1000, 800)
	await _wait(0.3)

	var tut_id := func() -> String:
		return "done" if st.tut_done else Defs.TUTORIAL[st.tut].id
	var pass_time := func(sec: float) -> void:
		for i in int(sec * 10.0):
			st.tick(0.1)

	# 1 堆叠：序章第一步，把特工拖到神秘男人上 = 接头；桌面引导正指着这两张卡
	var agent: int = find.call("agent")
	var stranger: int = find.call("stranger")
	var pts: Array = view.snap.tut.pts
	all = _report("guide: the opening table has two cards and points agent -> stranger", st.cards.size() == 2
		and pts.size() == 1 and pts[0].a == agent and pts[0].b == stranger and view.skip_btn.visible) and all
	await _drag(st.card_pos(agent) + half, st.card_pos(stranger) + half)
	all = _report("stack: agent onto the stranger starts the meeting", st.cards[agent].stack == st.cards[stranger].stack
		and st.stacks[st.cards[agent].stack].recipe >= 0) and all
	pass_time.call(5.5)
	await _wait(0.2)
	all = _report("guide: the meeting hands over the account and moves to the next step",
		find.call("account") != -1 and tut_id.call() == "auth") and all
	await _drag(st.card_pos(stranger) + Vector2(40, 12), Vector2(600, 500) + Vector2(40, 12))
	all = _report("stack: dragging a card carries the ones below it",
		st.cards[agent].stack == st.cards[stranger].stack and st.card_pos(stranger).distance_to(Vector2(600, 500)) < 2.0) and all
	put.call(agent, Vector2(900, 560))

	# 2 吸取：权利配置到账户上；之后提款、研读记录，把实践配置给特工
	var account: int = find.call("account")
	await _drag(st.card_pos(find.call("auth")) + half, st.card_pos(account) + half)
	all = _report("absorb: authorization dropped on the account is configured", st.cards[account].inside == ["auth"]
		and tut_id.call() == "withdraw") and all
	put.call(agent, st.card_pos(account))
	pass_time.call(6.3)
	put.call(agent, st.card_pos(find.call("transfer")))
	pass_time.call(8.3)
	put.call(agent, Vector2(900, 560))
	await _wait(0.3)
	var finance: int = find.call("finance")
	await _drag(st.card_pos(finance) + half, st.card_pos(agent) + half)
	all = _report("absorb: practice dropped on agent is configured", st.cards[agent].inside == ["finance"]
		and tut_id.call() == "board") and all

	# 3 框选：拖出一个框只是选中，不会直接变成案情板；选中的牌摞能一起搬走
	var ra: int = st.stacks[st.spawn("reagent", Vector2(1150, 1000))].cards[0]
	var rb: int = st.stacks[st.spawn("reagent", Vector2(1310, 1000))].cards[0]
	await _wait(0.2)
	await _drag(Vector2(1110, 980), Vector2(1430, 1120))
	all = _report("select: dragging a box selects the stacks inside, no board yet",
		st.boards.is_empty() and view.sel.get("sids", []).size() == 2) and all
	await _drag(st.card_pos(ra) + half, st.card_pos(ra) + half + Vector2(160, -40))
	all = _report("select: dragging one selected stack moves the whole selection without stacking",
		st.card_pos(ra).distance_to(Vector2(1310, 960)) < 2.0 and st.card_pos(rb).distance_to(Vector2(1470, 960)) < 2.0
		and st.cards[ra].stack != st.cards[rb].stack) and all
	# 再框一块空地，在菜单里选「建案情板」
	await _drag(Vector2(440, 850), Vector2(1000, 1340))
	all = _report("select: an empty box still offers the menu", st.boards.is_empty() and not view.sel.is_empty()) and all
	var item: Vector2 = view._menu_rect(0).get_center()
	await _drag(item, item)
	all = _report("select: choosing 'case board' from the menu makes the board", st.boards.size() == 1
		and view.sel.is_empty() and tut_id.call() == "pin") and all

	# 4 连毛线：提出假说 -> 把人拖到结上核验 -> 引导进到下一步
	var company: int = find.call("company")
	put.call(account, Vector2(480, 940))
	put.call(company, Vector2(700, 940))
	put.call(find.call("transfer"), Vector2(520, 1200))
	await _wait(0.3)
	pts = view.snap.tut.pts
	all = _report("guide: with the evidence on the board it points at the pin", tut_id.call() == "link"
		and pts.size() == 1 and pts[0].m == "pin") and all
	await _drag(st.card_pos(account) + view.PIN_OFF, st.card_pos(company) + half)
	var lid := -1
	for k in st.links:
		lid = k
	all = _report("yarn: pin-drag proposes a hypothesis", lid != -1 and st.links[lid].state == "hyp"
		and tut_id.call() == "verify") and all
	var knot: Vector2 = (st.card_center(account) + st.card_center(company)) * 0.5
	await _drag(st.card_pos(agent) + half, knot)
	all = _report("yarn: dropping a member on the knot starts verification", lid != -1 and st.links[lid].state == "run") and all
	pass_time.call(16.0)
	await _wait(0.2)
	all = _report("yarn: the verified relation moves the tutorial on", st.fact("account", "company")
		and tut_id.call() == "who") and all

	# 5 跳过引导：左边的按钮；之后黑市、购买区、弹球都在
	view.skip_btn.pressed.emit()
	await _wait(0.3)
	all = _report("guide: the skip button lands in the main game", st.tut_done and view.snap.tut.is_empty()
		and view.snap.shop and st.balls.size() == 2 and not view.skip_btn.visible) and all
	agent = find.call("agent")
	company = find.call("company")

	# 组织：现金拖到公司上 = 续签合作
	var cash: int = find.call("cash")
	put.call(st.stacks[st.cards[cash].stack].cards[0], Vector2(1100, 1300))
	await _wait(0.3)
	await _drag(st.card_pos(st.stacks[st.cards[cash].stack].cards[0]) + Vector2(40, 12), st.card_pos(company) + half)
	all = _report("organization: cash on the company renews cooperation", st.coop_done and st.coop_uses == 8) and all

	# 6 开包：点一下飞出一张
	var pack: int = st.stacks[st.spawn("pack_supply", Vector2(1300, 1250))].cards[0]
	await _wait(0.2)
	var count_reagent := func() -> int:
		var n := 0
		for cid in st.cards:
			if st.cards[cid].type == "reagent":
				n += 1
		return n
	var n0: int = count_reagent.call()
	var total: int = st.pack_left(pack)
	var n_cards: int = st.cards.size()
	await _drag(st.card_pos(pack) + half, st.card_pos(pack) + half)
	all = _report("pack: one click sends out exactly one card", st.cards.has(pack)
		and st.pack_left(pack) == total - 1 and st.cards.size() == n_cards + 1) and all
	await _drag(st.card_pos(pack) + half, st.card_pos(pack) + half + Vector2(0, 150))
	all = _report("pack: press-and-drag moves the box instead of opening it", st.cards.has(pack)
		and st.pack_left(pack) == total - 1 and st.card_pos(pack).distance_to(Vector2(1300, 1400)) < 2.0) and all
	for i in total - 1:
		await _drag(st.card_pos(pack) + half, st.card_pos(pack) + half)
	all = _report("pack: the box is gone after the last card", not st.cards.has(pack)
		and count_reagent.call() >= n0 + 2 and st.cards.size() == n_cards + total - 1) and all

	# 7 卸下：拖小方块把配置取出来
	put.call(agent, Vector2(1300, 700))
	await _wait(0.2)
	var badge: Rect2 = view._badge_rect(st.card_pos(agent), 0)
	await _drag(badge.get_center(), badge.get_center() + Vector2(260, 0))
	all = _report("absorb: dragging the badge takes it back out", st.cards[agent].inside.is_empty()
		and find.call("finance") != -1) and all

	# 8 弹球：向右发射，应撞到挡路的牌摞并反弹
	st.balls[0].x = 520.0
	st.balls[0].y = 700.0
	st.spawn("reagent", Vector2(700, 650))
	await _wait(0.2)
	var handle: Vector2 = Vector2(520, 700) + view.HANDLE_OFF
	await _drag(handle, handle + Vector2(-4, 0))
	all = _report("ball: a tiny pull does not launch", not st.balls[0].moving) and all
	var fx0: int = st.fx_id
	await _drag(handle, handle + Vector2(-90, 0))
	all = _report("ball: pulling back launches it", st.balls[0].moving or st.balls[0].x != 520.0) and all
	var max_x := 520.0
	for i in 70:
		await _wait(0.1)
		max_x = maxf(max_x, st.balls[0].x)
	all = _report("ball: bounces off the card in its way and comes to rest (max x %.0f)" % max_x,
		max_x > 560.0 and max_x <= 700.0 - 17.0 and not st.balls[0].moving and st.fx_id > fx0) and all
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
	await _wait(0.3)
	var ok := false
	if args["selftest"] == "input":
		ok = await _gesture_test()
	elif mode == "table":
		# 把第一张特工拖到固定位置，再从快照里确认
		var cid := -1
		for s in view.snap.stacks:
			if s.c[0][1] == "agent":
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
