extends Node
## 入口：菜单、联机、场景切换。主机权威：客户端只发 intent，主机广播 snap。
##
## 调试参数（写在 `--` 之后）：
##   --autostart=single|sling|host|join   跳过菜单
##   --demo / --demo=N                    先自动结掉 N 个案子（默认 3），摆出一个看得到线索板的场面
##   --seed=<整数>                        固定这一局的世界
##   --debug                              开局就打开调试面板（游戏里按 F1）
##   --shot=<png 路径>                    2 秒后截图并退出
##   --selftest                           跑一段自动操作并打印结果后退出
##   --life=<秒>                          到时退出

const TableView = preload("res://game/table_view.gd")
const SlingScene = preload("res://sling/sling_scene.gd")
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
	title.text = "帷幕事务所 · 调查原型"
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
	if args.has("seed") and view != null and mode == "table" and view.state != null:
		view.state.reset(int(args["seed"]))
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


## 理想玩家往前走一步：能结案就结案，否则给空闲的特工各派一个最近的问号并立刻查完。
func _auto_step(st) -> void:
	for key in st.active_cases():
		if st.lit(key):
			st.intent(1, "answer", [key, st.cases[key].answer_obj])
			return
	for akey in st.agents:
		if st.agents[akey].job.is_empty():
			for key in st.active_cases():
				var h: Array = st.hint(key)
				if not h.is_empty():
					st.intent(1, "probe", [akey, key, h[0], h[1]])
					break
	st.intent(1, "debug", ["finish", 0])
	st.tick(0.1)


## --demo=N：先自动结掉 N 个案子（默认 3），再把当前的案子查两步，摆出一个看得到线索板的场面。
func _demo() -> void:
	var st = view.state
	var n: int = int(args["demo"]) if args["demo"] != "" else 3
	var guard := 0
	while st.solved < n and guard < 400:
		guard += 1
		_auto_step(st)
	for i in 2:
		var lit_any := false
		for key in st.active_cases():
			lit_any = lit_any or st.lit(key)
		if not lit_any:
			_auto_step(st)
	for key in st.active_cases():
		for obj in st.cases[key].cells:
			if st.world.objs[obj].kind == "org":
				view.open_org["%s:%d" % [key, obj]] = true
	view.office_open = true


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


## 用合成鼠标事件把全部手势各做一遍（仅主机/单人）。
func _gesture_test() -> bool:
	var st = view.state
	var all := true
	view.auto_pan = false
	view.cam.zoom = Vector2(0.6, 0.6)
	view.cam.position = Vector2(1350, 700)
	await _wait(0.3)
	var targets := func() -> Array:
		return view._targets()

	# 开局：一名特工、一个案子，线索板已经展开，左边写着做法
	var key: String = st.active_cases()[0]
	all = _report("start: one agent, one open case, the guide explains the first lesson", view.snap.agents.size() == 1
		and view.snap.cases.size() == 1 and view.open_case.get(key, false) and view.task_text.text.contains("线头")) and all
	var ts: Array = targets.call()
	all = _report("start: the board offers something to investigate", not ts.is_empty()) and all

	# 连线：拖到空地上什么都不发生；拖到「?」上开始调查
	var pin: Vector2 = view._pin(view._agent("a1"))
	await _drag(pin, pin + Vector2(60, -140))
	all = _report("line: dropping the line on nothing does nothing", st.agents["a1"].job.is_empty()) and all
	await _drag(pin, ts[0].rect.get_center())
	all = _report("line: dropping the line on a '?' starts the investigation", not st.agents["a1"].job.is_empty()
		and st.agents["a1"].job.slot == ts[0].k) and all
	await _drag(pin, ts[0].rect.get_center())
	all = _report("line: a busy agent cannot start a second line", targets.call().is_empty() or st.agents["a1"].job.slot == ts[0].k) and all
	for i in 70:
		st.tick(0.1)
	await _wait(0.2)
	all = _report("line: the result appears as a new card and the case lights up", view._case(key).objs.size() >= 2
		and view._case(key).lit) and all

	# 结案：拖错的卡没反应；把答案卡拖到案子卡上
	var case_center: Vector2 = view._case_rect(view._case(key)).get_center()
	var ans: Dictionary = view._obj(key, view._case(key).ans)
	var wrong := {}
	for o in view._case(key).objs:
		if o.id != ans.id:
			wrong = o
	var wrong_at: Vector2 = st.obj_pos(key, wrong.id)
	await _drag(Vector2(wrong.x + 30, wrong.y + 70), case_center)
	all = _report("answer: dragging the wrong card onto the case does nothing", not st.cases[key].solved
		and st.obj_pos(key, wrong.id) == wrong_at) and all
	await _drag(Vector2(wrong.x + 30, wrong.y + 70), Vector2(wrong.x + 30, wrong.y + 70) + Vector2(40, 330))
	all = _report("board: a card on the board can be picked up and put down elsewhere", st.obj_pos(key, wrong.id).distance_to(wrong_at + Vector2(40, 330)) < 2.0) and all
	await _drag(Vector2(ans.x + 30, ans.y + 70), case_center)
	all = _report("answer: dragging the answer card onto the case closes it and brings the next lesson",
		st.cases[key].solved and st.solved == 1 and view.snap.stage == 1) and all

	# 打开 / 收起：点案子卡
	key = st.active_cases()[0]
	case_center = view._case_rect(view._case(key)).get_center()
	all = _report("open: the new case opens by itself and the solved one folds", view.open_case.get(key, false)
		and not view.open_case.get("c1", true)) and all
	await _drag(case_center, case_center)
	all = _report("open: clicking a case card folds its board", not view.open_case[key] and targets.call().is_empty()) and all
	await _drag(case_center, case_center)
	all = _report("open: clicking again unfolds it", view.open_case[key] and not targets.call().is_empty()) and all

	# 搬动：拖特工的卡身；拖案子卡，线索板跟着走
	var a_pos: Vector2 = st.card_pos("a1")
	await _drag(a_pos + Vector2(30, 30), a_pos + Vector2(30, 30) + Vector2(-60, -100))
	all = _report("move: dragging an agent's body moves the card, no line", st.card_pos("a1").distance_to(a_pos + Vector2(-60, -100)) < 2.0
		and st.agents["a1"].job.is_empty()) and all
	var some: int = st.cases[key].cells.keys()[0]
	var o_pos: Vector2 = st.obj_pos(key, some)
	await _drag(case_center, case_center + Vector2(90, 40))
	all = _report("move: dragging a case card carries its board along", st.obj_pos(key, some).distance_to(o_pos + Vector2(90, 40)) < 2.0
		and view.open_case[key]) and all

	# 事务所也是组织：点一下打开
	var off: Vector2 = view._office_rect().get_center()
	await _drag(off, off)
	all = _report("office: clicking the office opens its roster", view.office_open) and all
	await _drag(off, off)

	# 组织是容器：往前查到线索板上出现组织，点开它，再把线拖到一个位置上
	var org := {}
	var org_case := ""
	var guard := 0
	while org.is_empty() and guard < 300:
		guard += 1
		_auto_step(st)
		for k in st.active_cases():
			for obj in st.cases[k].cells:
				if st.world.objs[obj].kind == "org" and st.hint(k).size() == 2 and str(st.hint(k)[1]).begins_with("pos:"):
					org = {"id": obj}
					org_case = k
	await _wait(0.3)
	all = _report("org: an organization shows up on a board", not org.is_empty()) and all
	if not org.is_empty():
		for akey in st.agents:
			st.agents[akey].job = {}
		view.cam.position = st.obj_pos(org_case, org.id) + Vector2(100, 150)
		await _wait(0.3)
		var before: int = targets.call().filter(func(tg): return str(tg.k).begins_with("pos:")).size()
		var oc: Vector2 = st.obj_pos(org_case, org.id) + Vector2(40, 70)
		await _drag(oc, oc)
		var rows: Array = targets.call().filter(func(tg): return tg.obj == org.id and str(tg.k).begins_with("pos:"))
		all = _report("org: its positions cannot be targeted until it is opened; clicking opens it", before == 0
			and view.open_org.has("%s:%d" % [org_case, org.id]) and not rows.is_empty()) and all
		if not rows.is_empty():
			pin = view._pin(view._agent("a1"))
			await _drag(pin, rows[0].rect.get_center())
			all = _report("org: a line to one position investigates that position", str(st.agents["a1"].job.get("slot", "")) == rows[0].k) and all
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
		# 把第一名特工拖到固定位置，再从快照里确认
		send("take", "a1")
		send("move", Vector2(300, 900))
		send("drop")
		await _wait(0.6)
		for a in view.snap.agents:
			if a.key == "a1":
				ok = is_equal_approx(a.x, 300.0) and is_equal_approx(a.y, 900.0) and a.h == 0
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
