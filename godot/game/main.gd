extends Node
## 入口：菜单、联机、场景切换。主机权威：客户端只发 intent，主机广播 snap。
##
## 调试参数（写在 `--` 之后）：
##   --autostart=single|sling|host|join   跳过菜单（room 网上开房，code 配 --code=<房间码> 加入；加 --eosg-transport=enet 只在本机走一遍流程）
##   --seed=<整数>                        固定这一局的世界
##   --debug                              开局就打开调试面板（游戏里按 F1）
##   --shot=<png 路径>                    2 秒后截图并退出
##   --size=<宽>x<高>                     自测和截图用多大的窗口（默认是设计尺寸）
##   --selftest=input                     用合成鼠标把手势做一遍，打印结果后退出（不写 =input 只测联机同步）
##   --selftest=net                       在加入方跑：待 25 秒，一直搬卡，看掉不掉线、画面最久停多久（tests/test_net.gd 用）
##   --port=<端口>                        联机不用 7777（同时测几对时用）
##   --stay                               配 --play：打到以后不退出，留着给人加入
##   --life=<秒>                          到时退出
##   --lang=zh|en|ja                      这一次用哪种语言（不记住）
##   --resume                             配合 --autostart=single：接着存档玩
##   --journal=<文件夹>                   日志写到这里；off = 不写（自测和机器人默认写到 user://journal_bot/，纯截图不写）
##   --sound                              自测、截图和 --life 默认静音，加上这个才出声
##   --book                               配 --play：打开行动记录
##   --cover                              配 --play：摆出暴露的人、被追踪的现金，并打开组织图；加 --creed 当作已经建立了主张
##   --trades                             配 --play：摆出新行业的招牌设施、它们出的东西、每种方法卡
##   --act=kill|abduct|purge|blast|raid|org|found|doing|staff  配 --play、--shot：看动手的特效；--at=<秒> 截的是第几秒
##   --film=<文件夹>                      配 --play：机器人慢慢打，每隔几帧存一张半尺寸的图，拼动图用（--frames 存几张，--speed 每帧走几秒，--from 从第几段开始存）
##   --play=N                             机器人打到第 N 段，画面照常画；配 --shot 打完截图，--style 换打法，--focus=<卡的种类> 让说明面板写它，--tip=cash|orgs|payday 展开左栏那个数的说明

const TableView = preload("res://game/table_view.gd")
const SlingScene = preload("res://sling/sling_scene.gd")
const Defs = preload("res://data/defs.gd")
const Loc = preload("res://core/loc.gd")
const Save = preload("res://core/save.gd")
const Journal = preload("res://core/journal.gd")
const Wire = preload("res://core/wire.gd")
const Online = preload("res://game/online.gd")
const UI = preload("res://ui/ui.gd")
const W = preload("res://ui/widgets.gd")
const Snd = preload("res://ui/snd.gd")
const PORT := 7777
const SAVE_EVERY := 30.0
const SNAP_INTERVAL := 0.05
const SNAP_AHEAD := 3      # 发出去还没说收到的快照最多几份。网慢就少发，不在路上越堵越旧
const SNAP_SLOW := 250     # 上一份来回超过这么多毫秒就是网慢：一次只发一份，等它到了再发下一份
const SNAP_STALE := [600, 1500]   # 发出去这么久（毫秒）没回音（上一份来回的两倍，最少、最多）：先敲门，对方应了就换一条路再发一份。可靠的包丢了以后一次比一次等得久，同一条路上后面的都得排在它后面
const SNAP_KNOCK := 500    # 隔多久敲一次门。敲门是丢了也不要紧的小包：没应就不发快照，免得白占着可靠那边的额度
const SNAP_LANES := [&"snap", &"snap_b", &"snap_c"]
const PATIENCE := [15000, 40000]      # 对方没回音，多久（毫秒）算掉线：最早、最晚。引擎默认五秒，网抖一下就断

var view: Node = null
var mode := ""
var online := false
var shared := false        # 这一局是两个人开的：房间断了自己接着玩也不存，免得盖掉单人的存档
var room := ""             # 房间码；用 IP 连的是空的
var rooms: Online          # 网上开房
var busy := false          # 正在开房或找房，别的先不理
var typed := ""            # 上次填的房间码或 IP，掉线回到菜单不用重填
var snap_acc := 0.0
var snaps_seen := 0
var snap_sent: Array = []      # 发出去还没说收到的：[第几份, 什么时候发的（毫秒）]
var snap_no := 0        # 主机发到第几份
var snap_got := 0       # 加入方用过的最新一份；晚到的旧快照不用
var snap_lane := 0      # 现在走哪条路
var snap_last := 0      # 上一份什么时候发的（毫秒）
var snap_knock := 0     # 上一次什么时候敲的门
var snap_heard := 0     # 上一次什么时候听到对方回话
var snap_trip := SNAP_SLOW + 1      # 上一份来回用了多久（毫秒）。还没量过就先当网慢
var snap_bytes := [0, 0]      # 收到的快照一共多大：压缩前、压缩后（自测打印用）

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
	rooms = Online.new()
	add_child(rooms)
	rooms.lost.connect(_on_room_lost)
	_build_ui()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func():
		status.text = Loc.tx("已连接，等待主机数据…")
		snap_got = 0
		_be_patient(1))
	multiplayer.connection_failed.connect(func():
		if not busy:      # 找房间的时候由 _enter_room 自己说为什么
			_to_menu("连接失败。"))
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
	tools.pre_sort_children.connect(_fit_tools)
	bar.body.add_child(tools)
	switch_btn = W.Btn.new(Loc.tx("场景"), _switch_scene)
	tools.add_child(switch_btn)
	tools.add_child(W.Btn.new(Loc.tx("菜单"), func(): _to_menu("")))


## 工具栏的按钮排在一行里：放得下就隔 20，放不下（有的语言字长）就挤近，不把面板撑出屏幕
func _fit_tools() -> void:
	var btns := tools.get_children().filter(func(b): return b.visible and not b.is_queued_for_deletion())
	var room := UI.INNER
	for b in btns:
		room -= b.get_combined_minimum_size().x
	var gap := int(clampf(room / maxf(1.0, btns.size() - 1.0), UI.GAP, 20.0))
	if tools.get_theme_constant("separation") != gap:
		tools.add_theme_constant_override("separation", gap)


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
	if Journal.latest() != "":
		var logs := W.Btn.new(Loc.t("ui.journal.open"), _show_journal)
		logs.position = lang_btn.position + Vector2(0.0, (UI.F_BODY + 4.0 + UI.GAP) * 2.0)
		face.add_child(logs)
	if saved:
		var fresh := W.Btn.new(Loc.t("ui.menu.new"), func(): start_local("table"))
		fresh.position.x = 2.0 * (col + UI.GAP)
		face.add_child(fresh)
	if rooms.usable():      # 网上开房以外的老办法：对方填 IP
		var lan := W.Btn.new(Loc.t("ui.menu.lan"), host)
		lan.position = Vector2(2.0 * (col + UI.GAP), UI.F_BODY + 4.0 + UI.GAP if saved else 0.0)
		face.add_child(lan)
	var title := W.Txt.new(Loc.tx("特工事务所"), UI.F_HERO, true)
	title.position.y = inner_h - UI.F_HERO
	face.add_child(title)
	menu_tiles = [top]

	var y := edge + top.size.y + UI.GAP
	var picks := [
		[Loc.t("ui.menu.load"), "", _continue] if saved else [Loc.tx("单人开始"), "", func(): start_local("table")],
		[Loc.tx("建房"), Loc.tx("等另一人加入"), open_room if rooms.usable() else host],
		[Loc.tx("加入"), "", func(): enter(ip_edit.text)],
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
	ip_edit.text = typed if typed != "" or rooms.usable() else "127.0.0.1"
	ip_edit.placeholder_text = Loc.t("ui.room.code")
	ip_edit.text_submitted.connect(enter)
	ip_edit.position = menu_tiles[3].position + Vector2(UI.PAD, UI.PAD + UI.F_TITLE + 12.0)
	ip_edit.size = Vector2(col - UI.PAD * 2.0, 32)
	for k in ["normal", "focus"]:
		var sb: StyleBoxFlat = UI.box(UI.WHITE, UI.R_CHIP).duplicate()
		sb.content_margin_left = 8
		ip_edit.add_theme_stylebox_override(k, sb)
	ip_edit.add_theme_color_override("font_color", UI.BLACK)
	ip_edit.add_theme_color_override("font_placeholder_color", Color(UI.BLACK, UI.off(false)))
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
	return view != null and mode == "table" and not online and not shared and view.state != null and view.state.has_method("dump") and not _scripted()


## 自测、截图、机器人打的：不是人在玩
func _scripted() -> bool:
	return ["selftest", "shot", "life", "play"].any(func(k): return args.has(k))


## 日志写到哪个文件夹，"" = 不写。自测和机器人的单独放，不和人玩的混在一起；纯截图不写。--journal=<文件夹> 指定别处
func journal_dir() -> String:
	if args.has("selftest") or args.has("play"):
		return Journal.bot_dir(args, "selftest" if args.has("selftest") else "play")
	return Journal.bot_dir(args, "") if args.has("journal") else "" if _scripted() else Journal.DIR


## 菜单上的「日志」：打开文件夹，指着最近的一份
func _show_journal() -> void:
	var last := Journal.latest()
	if last != "":
		OS.shell_show_in_file_manager(last)


func _save() -> void:
	if _can_save():
		Save.write(view.state)


# ---------------------------------------------------------------- 开始 / 结束

func start_local(scene: String) -> void:
	if busy:
		return
	_reset_peer()
	status.text = Loc.tx("单人")
	_set_scene(scene)


func port() -> int:
	return int(args.get("port", PORT))


func host() -> void:
	if busy:
		return
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port(), 1)
	if err != OK:
		menu_msg.text = Loc.tx("建房失败（端口 %d 被占用？）" % port())
		return
	multiplayer.multiplayer_peer = peer
	online = true
	shared = true
	status.text = Loc.tx("主机 · 端口 %d · 等待加入" % port())
	_set_scene("table")


## 网上开房：把房间码告诉对方就行
func open_room() -> void:
	if busy:
		return
	_reset_peer()
	busy = true
	menu_msg.text = Loc.t("ui.room.opening")
	var code: String = await rooms.open(port())
	busy = false
	if code == "":
		menu_msg.text = Loc.tx(rooms.why)
		return
	room = code
	online = true
	shared = true
	print("ROOM ", code)
	_set_scene("table")
	status.text = Loc.t("ui.room.wait", [room])


## 菜单上填的是房间码还是 IP，看样子就知道
func enter(text: String) -> void:
	if busy:
		return
	typed = text.strip_edges()
	if rooms.usable() and Online.is_code(text):
		_enter_room(text)
	else:
		join(text)


func _enter_room(code: String) -> void:
	_reset_peer()
	busy = true
	online = true      # 接通的那一下第一份快照可能就到了
	menu_msg.text = Loc.t("ui.room.finding")
	var ok: bool = await rooms.enter(code, port())
	busy = false
	if not ok:
		_reset_peer()
		menu_msg.text = Loc.tx(rooms.why)
		return
	room = Online.clean(code)
	_joining()


## 房间自己断了。加入方回菜单；主机手上有整张桌子，留着自己接着玩
func _on_room_lost(partner: int) -> void:
	if not online or busy:
		return
	if view == null or view.state == null:
		_to_menu("主机已断开。")
		return
	online = false
	room = ""
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if partner != 0:
		view.host_intent(partner, "leave", null)
	status.text = Loc.t("ui.room.lost")


func join(ip: String) -> void:
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), port())
	if err != OK:
		menu_msg.text = Loc.tx("无法连接。")
		return
	multiplayer.multiplayer_peer = peer
	online = true
	status.text = Loc.tx("连接中…")
	_joining()


func _joining() -> void:
	menu.visible = false
	bar.reveal()
	switch_btn.visible = false


func _reset_peer() -> void:
	rooms.leave()
	if online and multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	shared = false
	room = ""
	snaps_seen = 0
	snap_got = 0
	snap_sent.clear()
	snap_trip = SNAP_SLOW + 1
	snap_bytes = [0, 0]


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
		snap_sent.clear()
		snap_trip = SNAP_SLOW + 1
		_be_patient(id)
		status.text = Loc.t("ui.room.joined", [room]) if room != "" else Loc.tx("主机 · 玩家已加入")
		print("peer connected: ", id)


func _be_patient(id: int) -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer != null and peer.get_peer(id) != null:
		peer.get_peer(id).set_timeout(32, PATIENCE[0], PATIENCE[1])      # 32 是引擎默认的倍数


func _on_peer_disconnected(id: int) -> void:
	if is_host():
		status.text = Loc.t("ui.room.left", [room]) if room != "" else Loc.tx("主机 · 对方已离开")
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
		var now := Time.get_ticks_msec()
		var quiet: bool = not snap_sent.is_empty() and now - snap_last > clampi(snap_trip * 2, SNAP_STALE[0], SNAP_STALE[1])
		if quiet and now - snap_knock > SNAP_KNOCK and not multiplayer.get_peers().is_empty():
			snap_knock = now
			knock.rpc()
		var stale: bool = quiet and now - snap_heard < SNAP_KNOCK * 2
		if snap_acc >= SNAP_INTERVAL and (stale or snap_sent.size() < (1 if snap_trip > SNAP_SLOW else SNAP_AHEAD)) and not multiplayer.get_peers().is_empty():
			snap_acc = 0.0
			if stale:
				snap_lane = (snap_lane + 1) % SNAP_LANES.size()
			snap_no += 1
			snap_last = now
			snap_sent.append([snap_no, now])
			var packed: Array = Wire.pack(d)
			rpc(SNAP_LANES[snap_lane], snap_no, packed[0], packed[1])


## 玩家输入的唯一出口。
func send(kind: String, arg: Variant = null) -> void:
	if is_host():
		if view != null:
			view.host_intent(my_id(), kind, arg)
	elif kind == "cursor":
		cursor.rpc_id(1, arg)
	else:
		intent.rpc_id(1, kind, arg)


@rpc("any_peer", "call_remote", "reliable")
func intent(kind: String, arg: Variant) -> void:
	if not is_host() or view == null:
		return
	view.host_intent(multiplayer.get_remote_sender_id(), kind, arg)


## 鼠标在哪：丢了就丢了，下一个马上就来，不占可靠的那条路。
## 不写 unreliable_ordered：EOS 的插件把它当成必须送到，网差时又会堵
@rpc("any_peer", "call_remote", "unreliable", 1)
func cursor(at: Vector2) -> void:
	if is_host() and view != null:
		view.host_intent(multiplayer.get_remote_sender_id(), "cursor", at)


## 加入方收到了第几份快照。自己走一条路，不排在玩家的操作后面；晚到的一句会连前面的一起销掉
@rpc("any_peer", "call_remote", "reliable", 5)
func got(no: int) -> void:
	snap_heard = Time.get_ticks_msec()
	while not snap_sent.is_empty() and int(snap_sent[0][0]) <= no:
		var e: Array = snap_sent.pop_front()
		if int(e[0]) == no:
			snap_trip = Time.get_ticks_msec() - int(e[1])


## 主机敲门：好久没回音了，你还在吗。加入方把用到第几份再说一遍
@rpc("authority", "call_remote", "unreliable", 1)
func knock() -> void:
	if not is_host():
		here.rpc_id(1, snap_got)


## 加入方应门：丢了不要紧，主机还会再敲
@rpc("any_peer", "call_remote", "unreliable", 1)
func here(no: int) -> void:
	got(no)


## 快照有三条路，各排各的队：一条路上有包丢了，换一条发的不用等它
@rpc("authority", "call_remote", "reliable", 2)
func snap(no: int, size: int, bytes: PackedByteArray) -> void:
	_snap_in(no, size, bytes)


@rpc("authority", "call_remote", "reliable", 3)
func snap_b(no: int, size: int, bytes: PackedByteArray) -> void:
	_snap_in(no, size, bytes)


@rpc("authority", "call_remote", "reliable", 4)
func snap_c(no: int, size: int, bytes: PackedByteArray) -> void:
	_snap_in(no, size, bytes)


func _snap_in(no: int, size: int, bytes: PackedByteArray) -> void:
	if is_host():
		return
	got.rpc_id(1, no)
	if no <= snap_got:
		return
	snap_got = no
	var d: Dictionary = Wire.unpack(size, bytes)
	if d.is_empty():
		push_error("快照解不开：%d 字节，原来 %d" % [bytes.size(), size])
		return
	if mode != d.get("scene", ""):
		_set_scene(d.scene)
		status.text = Loc.tx("已加入")
	view.apply_snapshot(d)
	snaps_seen += 1
	snap_bytes[0] += size
	snap_bytes[1] += bytes.size()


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
		"room":
			await open_room()
		"code":
			await _enter_room(args.get("code", ""))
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
	if args.has("paused"):      # 看停着时的提示
		st.paused = true
	if args.has("titled"):      # 看称号的样子：每名特工、每个来找你的人都长到得称号的点数
		for p in st.my_people() + st.hunts.keys():      # 来找你的人也算
			var k: String = st.cards[p].icons.keys()[0]
			st.cards[p].icons[k] = maxi(int(st.cards[p].icons[k]), Defs.TITLE_AT)
			st._entitle(p)
	if args.has("newname"):      # 看取名的面板
		var who: int = st.my_people()[0]      # --newname=0.5：截图时特效正演到第 0.5 秒（_shot 自己先等 2 秒）
		get_tree().create_timer(maxf(0.05, 2.0 - float(args["newname"]))).timeout.connect(func(): st._clean(who))
	if args.has("act"):      # 看动手的特效：--act=kill（abduct、purge、blast、org、cut…照 UI.ACT），--at=0.3 截的是第 0.3 秒；--act=doing 截正在动手的样子
		await _show_act(st, str(args["act"]))
	if args.has("cover"):      # 看掩护那一套的样子：一个人暴露、几张被追踪的现金、打开组织图
		st._expose(st.my_people()[0], -1)
		st._give_marked(3, st._desk_spot())
		if args.has("creed") and st.creed == "":      # 当作已经建立了主张：组织图顶上多一项
			st.creed = Defs.MOODS.keys()[0]
		view._toggle(view.chart_tile)
		await get_tree().create_timer(1.5).timeout      # 等面板展开完
	if args.has("trades"):      # 看新行业和方法卡的样子：每种招牌设施一处、它出的东西、每种方法一张
		for key in ["defense", "cartel", "forgery", "arms"]:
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
	if args.has("buzz"):      # 看热点：--buzz=fight，投进去一名特工和几张现金；--done=won、lost 截收场的那一下（--at 是第几秒）
		_show_buzz(st, str(args["buzz"]))
	if args.has("room"):      # 看名额：整家拿下三家，事务所只容得下两家，第三家在等。三张并排摆在桌上
		var trio: Array = st.world.orgs.slice(0, 3)
		for o in trio:
			for x in st.seats(o):
				st.got[x] = true
		st._absorb(st._desk_spot())
		var spot: Vector2 = st._desk_spot()
		for i in trio.size():
			if not st.card_of.has(trio[i]):
				st._put(trio[i], spot)
			var sid: int = st.cards[st.card_of[trio[i]]].stack
			st.stacks[sid].x = spot.x + i * (Defs.CARD_W + 16.0)
			st.stacks[sid].y = spot.y
	if args.has("hack"):      # 看黑客和收纳的卡：一张安全账户、一张加密钱包并排，桌上散着币和现金，来一个黑客把它们锁住
		var at2: Vector2 = st._desk_spot()
		var k := 0
		for row in [{"what": "thing", "key": "account", "sub": "安全账户"}, {"what": "thing", "key": "wallet", "sub": "加密钱包"}]:
			var w: int = st._pay_card(row)
			st.cards[w].own = true
			st.cards[w].holds = [12, 4][k]
			st._add_to_stack(w, st._new_stack(at2 + Vector2(k * (Defs.CARD_W + 16.0), 0)))
			k += 1
		for i in int(Defs.HACK.at):
			var coin: int = st._pay_card({"what": "made", "does": "rig"})
			st.cards[coin].own = true
			st._stow([coin], at2)
		st._give("cash", 3, at2)
		for i in 200:
			if st.hacked():
				break
			st.hack_t = 0.0
			st._hackers(0.1)
	if args.has("sizes"):      # 看组织有多大：每个级别摆一家别人的组织，从小到大排成一行
		var row: Array = []
		for level in range(1, Defs.RARE_ORG + 1):
			var of_level: Array = st.world.orgs.filter(func(o): return int(st.world.objs[o].level) == level and not (st.card_of.has(o) and st.cards[st.card_of[o]].own))
			if not of_level.is_empty():
				row.append(of_level[0])
		var at: Vector2 = st.board_rect().position + Vector2(48.0, 96.0)
		for i in row.size():
			if not st.card_of.has(row[i]):
				st._put(row[i], at)
			var sid_: int = st.cards[st.card_of[row[i]]].stack
			st.stacks[sid_].x = at.x + i * (Defs.CARD_W + 16.0)
			st.stacks[sid_].y = at.y
	if args.has("raid"):      # 看来人的提示：--raid=3 一次来三个；--soon 只剩几秒；--far 把镜头挪开，看画面边上的箭头
		var theirs: Array = st.world.orgs.filter(func(o): return not (st.card_of.has(o) and st.cards[st.card_of[o]].own))
		var folk: Array = st.my_people()
		for i in int(args["raid"]):
			st._send_one(theirs[-1], folk[i % folk.size()], 8.0 if args.has("soon") else 60.0)
		if args.has("far"):
			view.cam.position.y -= 1100.0
	if args.has("jam"):      # 看信号干扰器的圈：三名特工摆成一堆，两个被人查着，圈落在第一个身上
		var out_: Array = st.my_people().filter(func(c): return not st.boxed.has(c) and st.stacks[st.cards[c].stack].cards.size() == 1).slice(0, 3)
		var rivals: Array = st.world.orgs.filter(func(o): return not (st.card_of.has(o) and st.cards[st.card_of[o]].own))
		var at3: Vector2 = st.card_pos(out_[0])
		for i in out_.size():
			st._to(st.cards[out_[i]].stack, at3 + (Vector2(i * Defs.DESK_STEP.x, 0.0) if i < 2 else Vector2(0.0, Defs.DESK_STEP.y * 2.0)))      # 第三个摆在圈外：线不受干扰，好比
			st._send_one(rivals[-1], out_[i], 60.0)
		var n3 := 0
		for h in st.hunts:      # 来人摆在左边一列，线都看得见；已经查了一半
			st._to(st.cards[h].stack, Vector2(at3.x - Defs.DESK_STEP.x * 3.5, at3.y + (n3 - 1) * Defs.DESK_STEP.y * 1.5))
			n3 += 1
			st.hunts[h].left = float(st.hunts[h].time) * 0.5
		var mid3: Vector2 = st.card_center(out_[0])
		st.jams.append({"x": mid3.x, "y": mid3.y, "left": Defs.JAM_TIME * 0.7})
		view.cam.position = mid3
	if args.has("lines"):      # 看各种线：左边一列是你拉的（平常的、查得快的、查明来人的），右边一列是来人的（平常的、受干扰的、狙击手、黑客、爆破手）
		for h in st.hunts.keys():
			st._call_off(h)
		for lid in st.links.keys():
			st._end_link(lid)
		var us: Array = st.my_people().filter(func(c): return not st.boxed.has(c) and not st.cards[c].has("train"))
		for c in st.cards.keys():      # 特工不够四个：从桌上别人的人里拉几个过来
			if us.size() < 4 and not st.cards[c].own and st.cards[c].type == "person" and not st._hidden(c) and not st.hunts.has(c) and st.stacks[st.cards[c].stack].cards.size() == 1:
				st._enlist(c)
				us = st.my_people().filter(func(k): return not st.boxed.has(k) and not st.cards[k].has("train"))
		var sites: Array = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].type == "place" and not st._hidden(c) and st.stacks[st.cards[c].stack].cards[0] == c)
		var marks: Array = st.cards.keys().filter(func(c): return not st.cards[c].own and st.cards[c].type in ["person", "place"] and not st._hidden(c) and not st.open_slots(c).is_empty() and st.stacks[st.cards[c].stack].cards.size() == 1)
		var foes: Array = st.world.orgs.filter(func(o): return not (st.card_of.has(o) and st.cards[st.card_of[o]].own))
		var at4: Vector2 = Vector2(float(args.get("x", "1500")), float(args.get("y", "1560")))
		var put := func(c: int, col: float, row: int) -> void:
			var sid4: int = st.cards[c].stack
			if st.stacks[sid4].cards.size() > 1:
				st._home([c])
			st._to(st.cards[c].stack, at4 + Vector2(col * Defs.DESK_STEP.x, row * Defs.DESK_STEP.y * 1.25))
		var sent := func(target: int, role: String, known: bool, col: float, row: int) -> int:
			var before: Array = st.hunts.keys()
			st._send_one(foes[-1], target, 60.0, -1, false, role)
			var h: int = st.hunts.keys().filter(func(k): return not before.has(k))[0]
			st.hunts[h].known = known
			st.hunts[h].left = 33.0
			put.call(h, col, row)
			return h
		var coin4: int = st._pay_card({"what": "made", "does": "rig"})
		st.cards[coin4].own = true
		st._add_to_stack(coin4, st._new_stack(at4))
		# 右边一列：来人 → 你的卡
		var hits: Array = [[sites[3 % sites.size()], Defs.HUNTERS.force], [sites[0], Defs.HUNTERS.force], [us[0], Defs.SNIPER], [coin4, Defs.HACKER], [sites[1], Defs.BOMBER]]
		for i in hits.size():
			put.call(hits[i][0], 10.5, i)
			sent.call(hits[i][0], hits[i][1], true, 7.0, i)
		var mid4: Vector2 = st.card_center(sites[0])
		st.jams.append({"x": mid4.x, "y": mid4.y, "left": Defs.JAM_TIME * 0.7})
		# 左边一列：你的人 → 别人的卡、身份不明的来人
		var who4: Array = us.slice(1, 4)
		put.call(sites[2], 6.2, 6)      # 身份不明的那个查的东西摆到一边去
		var blind: int = sent.call(sites[2], Defs.HUNTERS.force, false, 3.5, 2)
		var goals: Array = [marks[0], marks[1], blind]
		for i in who4.size():
			put.call(who4[i], 0.0, i)
			if i < 2:
				put.call(goals[i], 3.5, i)
			if i == 1:
				st.cards[who4[i]].get_or_add("boosts", {})["camera"] = Defs.BOOST_TIME
			st.add_link(who4[i], goals[i])
		for lid in st.links:
			st.links[lid].left = Defs.PROBE_TIME * 0.6
		st.paused = true      # 停着看：线上的动效照走，进度不走
		view.cam.position = at4 + Vector2(5.2 * Defs.DESK_STEP.x + Defs.CARD_W * 0.5, 2.0 * Defs.DESK_STEP.y * 1.25 + Defs.CARD_H * 0.5)
	if args.has("scout"):      # 看排查：给一张排查，叠在一名闲着的特工身上，让他动身；镜头跟过去
		var free_: Array = st.my_people().filter(func(c): return st.can_go(c) and st.stacks[st.cards[c].stack].cards.size() == 1)
		if not free_.is_empty():
			var sm: int = st._give_method("scout", Defs.DESK)
			st.intent(1, "take", sm)
			st.intent(1, "move", st.card_pos(free_[0]) + Vector2(4, 6))
			st.intent(1, "drop", null)
			st.scout_t = 0.0
			st.tick(0.1)
			view.cam.position = st.card_center(free_[0])
	if args.has("new"):      # 看炒币、猎手小屋、扣着的人：各摆一摞，来一个人让小屋瞄上
		st._home(st.my_people().filter(func(c): return not st.boxed.has(c)))
		var idle: Array = st.my_people().filter(func(c): return st.can_go(c) and st.stacks[st.cards[c].stack].cards.size() == 1)
		var on := func(c: int, target: int) -> void:
			st.intent(1, "take", c)
			st.intent(1, "move", st.card_pos(target) + Vector2(4, 6))
			st.intent(1, "drop", null)
		var lay := func(c: int) -> int:
			st.cards[c].own = true
			st._add_to_stack(c, st._new_stack(st._desk_spot()))
			return c
		if idle.size() >= 2:
			var lodge: int = lay.call(st._pay_card({"what": "place", "does": Defs.LODGE.does, "sub": "猎手小屋"}))
			on.call(idle[0], lodge)
			on.call(lay.call(st._make("item", "force")), lodge)
			on.call(lay.call(st._make("item", "force")), lodge)
			on.call(st._give_method("trade", Defs.DESK), idle[1])
			on.call(lay.call(st._pay_card({"what": "made", "does": "rig"})), idle[1])
			var held: Array = st.cards.keys().filter(func(c): return st.cards[c].type == "person" and not st.cards[c].own and st.cards[c].obj >= 0 and not st.hunts.has(c) and not st._hidden(c) and st.stacks[st.cards[c].stack].cards.size() == 1)
			if not held.is_empty():
				st.cards[held[0]].own = true
				st.cards[held[0]].captive = true
				var hs: int = st.cards[held[0]].stack
				var spot: Vector2 = st._desk_spot()
				st.stacks[hs].x = spot.x
				st.stacks[hs].y = spot.y
				if idle.size() >= 3:
					on.call(idle[2], held[0])
			var theirs_: Array = st.world.orgs.filter(func(o): return not (st.card_of.has(o) and st.cards[st.card_of[o]].own))
			st._send_one(theirs_[0], idle[1], 60.0)
			st.tick(0.5)
			view.cam.position = st.card_center(idle[1] if args["new"] == "trade" else st.cards[lodge].aim if args["new"] == "aim" and st.cards[lodge].has("aim") else lodge)
			print("NEW lodge aim %s, trading %s, captive %s" % [st.cards[lodge].get("aim", -1), st.cards.keys().filter(func(c): return st.cards[c].get("method", "") == "trade").map(func(c): return st.trading(c)), held.slice(0, 1)])
	if args.has("sift"):      # 看按住 1 到 4 时的样子：--sift=force
		view.sift_pin = args["sift"]
	if args.has("tip"):
		view.tip_on = args["tip"]
	if args.has("focus"):
		for cid in st.cards:
			if st.cards[cid].type == args["focus"] and not st._hidden(cid):
				view.focus = {"cid": cid, "type": args["focus"]}
	if args.has("book"):      # 打开行动记录
		view._toggle_book()
	if args.has("hold"):      # 拿起一个自己人，看拿着牌时的样子
		if args["hold"] == "slip":      # --hold=slip：板上一张东西警戒着，拿起的那个人和它有线相连（--bare：没有线）
			var him: Array = st.my_people().filter(func(p): return st.stacks[st.cards[p].stack].cards.size() == 1)
			var theirs_: Array = st.world.orgs.filter(func(o): return not st.owned(o)).reduce(func(all, o): return all + st.seats(o), []).filter(func(o): return st.world.objs[o].kind in ["place", "item"] and not st.card_of.has(o) and not st.got.has(o))
			var it: Array = [] if theirs_.is_empty() else [st._put(theirs_[0], st.board_rect().get_center())]
			if not him.is_empty() and not it.is_empty():
				st.world.objs[st.cards[it[0]].obj].watch = true
				if st.cards[him[0]].obj == -1:
					st.cards[him[0]].obj = preload("res://core/world_gen.gd")._obj(st.world, "person", st.cards[him[0]].name, "掮客")
				if not args.has("bare"):
					var eid: int = st.world.next
					st.world.next += 1
					st.world.edges[eid] = {"id": eid, "rel": "handles" if st.cards[it[0]].type == "item" else "at", "a": st.cards[him[0]].obj, "b": st.cards[it[0]].obj, "attr": "", "hide": ""}
					st.world.adj[st.cards[him[0]].obj].append(eid)
					st.seen[eid] = true
				await _wait(0.5)
				view.cam.position += st.card_center(it[0]) - view.cam.get_screen_center_position()
				st.intent(view.main.my_id(), "take", him[0])
				print("SLIP ", st.cards[it[0]].name, " ", st.snapshot().ex[it[0]].get("slip", []))
		if Defs.METHODS.has(args["hold"]):
			st._home([st.my_people()[0]])
		var mine: Array = st.my_people().filter(func(p): return st.stacks[st.cards[p].stack].cards.size() == 1)
		if not mine.is_empty() and Defs.METHODS.has(args["hold"]):      # --hold=kill：他带着这种方法和一件武器（--bare：不带武器，办不成），用鼠标拿起整摞
			var with := [st._give_method(args["hold"], st._desk_spot()), st._make("cash" if args.has("bare") else "item", "" if args.has("bare") else "force")]
			st._add_to_stack(with[1], st._new_stack(st._desk_spot()))
			for c in with:
				st._merge(st.cards[c].stack, st.cards[mine[0]].stack)
			await _wait(1.0)
			var at: Vector2 = view.card_at[mine[0]] + Vector2(20, 12)
			await _drag(at, at + Vector2(float(args.get("dx", "60")), float(args.get("dy", "60"))), false)
		elif not mine.is_empty() and args["hold"] != "slip":
			st.intent(view.main.my_id(), "take", mine[0])
	print("PLAY stage %d after %.0f s, cards %d" % [st.stage, st.elapsed, st.cards.size()])
	if args.has("shot"):
		await _shot(args["shot"])
	elif not args.has("stay"):
		get_tree().quit()


## 摆出一次行动，好截图：镜头对着它，截图时正演到第 --at 秒
func _show_act(st, kind: String) -> void:
	view.focus = {}
	if kind == "staff":      # 事务所摊开：人手和特工的底色
		for i in 3:
			var hand: int = st._new_card("person", "人手 %d" % i)
			st.cards[hand].merge({"own": true, "staff": true, "sub": Defs.CLERK, "icons": {"force": 1}}, true)
			st._add_to_stack(hand, st._new_stack(st._desk_spot()))
			st.boxed[hand] = st.hub
		view.cam.position += st.card_center(st.card_of[st.hub]) - view.cam.get_screen_center_position()
		get_tree().create_timer(maxf(0.05, 2.0 - float(args.get("at", "1.5")))).timeout.connect(func(): st._unbox(st.hub))
		return
	var theirs: Array = st.cards.keys().filter(func(c): return st.takeable(c) and st.cards[c].type == "person" and not st._hidden(c) and not st.cards[c].has("offer") and st.stacks[st.cards[c].stack].cards.size() == 1)
	var ours: Array = st.cards.keys().filter(func(c): return st.cards[c].own and st.cards[c].type == "place" and st.cards[c].obj != -1 and not st._hidden(c) and st.stacks[st.cards[c].stack].cards.size() == 1)
	var who: int = (ours if kind in ["purge", "blast"] else theirs)[0]
	view.cam.position += st.card_center(who) - view.cam.get_screen_center_position()
	if kind == "doing":
		var a: int = st._make("item", "force")
		st._add_to_stack(a, st._new_stack(st._desk_spot()))
		st.cards[a].icon = "force"
		var crew := [st.my_people()[0], a, st._give_method("kill", st._desk_spot())]
		st.cards[crew[0]].icons = {"force": 99}
		st._home([crew[0]])
		for c in crew:
			st._merge(st.cards[c].stack, st.cards[who].stack)
		return
	get_tree().create_timer(maxf(0.05, 2.0 - float(args.get("at", "0.3")))).timeout.connect(func():
		if kind in ["purge", "blast"]:
			st._purge(who, false, true, kind)
			return
		st._act(kind, who, st.card_center(who))
		if kind == "kill":
			st._drop_card(who)
		elif kind == "abduct":
			st.cards[who].own = true
			st._to(st.cards[who].stack, st._desk_spot()))


func _show_buzz(st, key: String) -> void:
	st.buzz_t = 9999.0
	if str(args.get("done", "")) == "open":      # 看刚来的那一下：横幅、光圈，镜头正在过去
		get_tree().create_timer(maxf(0.05, 2.0 - float(args.get("at", "0.3")))).timeout.connect(func(): st._open_buzz(key))
		return
	var b: int = st._open_buzz(key)
	view.cam.position += st.zone_rect(3).get_center() - view.cam.get_screen_center_position()
	for p in Defs.BUZZ[key].puts:
		var k: String = p.of[0]
		for i in (1 if Defs.ICONS.has(k) or k == "person" else int(p.n[0]) - 1):
			var c: int = st.my_people()[0]
			if Defs.ICONS.has(k):
				st.cards[c].icons = {k: 2}
			elif k == "cash":
				c = st._make("cash")
			elif k == "goods":
				c = st._make("goods", "parts")
			elif k != "person":
				c = st._pay_card({"what": "made", "does": "rig"})
			if st.stacks.has(st.cards[c].stack):
				st._home([c])
				st._merge(st.cards[c].stack, st.cards[b].stack)
			else:
				st.cards[c].own = true
				st._add_to_stack(c, st.cards[b].stack)
	view.focus = {"cid": b, "type": "place"}
	if args.has("done"):
		st.luck = 0.0 if args["done"] == "won" else 0.999
		get_tree().create_timer(maxf(0.05, 2.0 - float(args.get("at", "0.3")))).timeout.connect(func(): st.cards[b].ends = 0.0)


func _shot(path: String) -> void:
	if args.has("zoom") and view != null:      # --zoom=0.5：截拉远以后的样子
		view.cam.zoom = Vector2.ONE * float(args["zoom"])
	await get_tree().create_timer(2.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	var held: Vector2 = view.cam.position if view != null else Vector2.ZERO
	for i in int(args.get("more", "0")):      # --more=N：接着每 0.1 秒再存一张，文件名后面加序号，镜头不动。看会动的东西
		await get_tree().create_timer(0.1).timeout
		if view != null:
			view.cam.position = held
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%02d.png" % [path.get_basename(), i])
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
	if view != null and view.journal != null:      # 每一项都在日志里留个记号：没过的那一项，往上看就是它之前发生了什么
		view.journal.note("自测", ("过　" if cond else "没过　") + name, not cond)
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
	st.cards[agent].xp = st.xp_need(agent) - 1      # 再办成一件就升级
	st.cards[ans].erase("able")      # 手势自测要一回就过来、过来就能用的人；多轮劝诱和职员在逻辑测试里
	st.cards[ans].erase("staff")
	st.cards[ans].sub = "掮客"      # 认哪两样按身份分工（Defs.TAKES）：自测要一个认声望和现金的人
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
		var key: String = Defs.opener("person", st.cards[shut].sub)      # 他认的第一样本事，才打听得出他瞒的事
		var dud: String = Defs.ICONS.keys().filter(func(k): return not Defs.accepts("person", st.cards[shut].sub).has(k))[0]
		for icons in [{dud: 9}, {key: 9}]:
			st.cards[agent].icons = icons
			await _wait(0.2)
			await _drag(st.card_pos(agent) + pin, st.card_pos(shut) + Vector2(40, 40))
			var right: bool = icons.has(key)
			all = _report("lock: a skill he does not answer to cannot open what a person hides" if not right else "lock: the one he answers to can",
				(st.links.size() == 1) == right) and all
		st.links.clear()
		st.cards[agent].icons = grown

	# 叠：用。黑市
	st._give("item", 1, st.card_pos(agent), "talk")
	await _wait(0.6)
	var gift: int = find.call("item", true)[-1]
	var market: int = st.cards.keys().filter(func(c): return st.cards[c].does == "market")[0]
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

	# 按住标题挪栏
	var shop: Rect2 = view.snap.boards[1]
	var stall: Vector2 = st.card_pos(market)
	var grab := Vector2(30, 28)
	await _drag(shop.position + grab, shop.position + grab + Vector2(0, 260))
	var went: Vector2 = st.zone_rect(1).position - shop.position
	all = _report("zone: dragging the market by its title moves it and the cards on it", went.distance_to(Vector2(0, 260)) < 40.0
		and st.card_pos(market) == stall + went and view.snap.boards[1] == st.zone_rect(1)) and all
	await _drag(st.zone_rect(1).position + grab, shop.position + grab)
	all = _report("zone: and back again", st.zone_rect(1).position.distance_to(shop.position) < 4.0) and all
	var clues: Rect2 = st.board_rect()
	await _drag(clues.position + grab, clues.position + grab + Vector2(0, 90))
	all = _report("zone: so does the clue board", st.board_rect().position != clues.position) and all
	await _drag(st.board_rect().position + grab, clues.position + grab)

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
	# 热点：开在自己的栏里，横幅报一声，点横幅镜头过去；拖出去会回来；中了、落空各演一遍
	for won in [true, false]:
		var shown := func() -> bool:
			return view.snap.boards.has(3) and view.get_viewport_rect().encloses(get_viewport().get_canvas_transform() * view.snap.boards[3])
		var b: int
		if won:
			view.cam.position = st.zone_rect(3).get_center() + Vector2(-700, -900)
			await _wait(0.1)
			b = st._open_buzz("hoard")
			await _wait(1.5)
			all = _report("buzz: the camera goes to it by itself", shown.call()) and all
			var settled: Vector2 = view.cam.position
			view.cam.position += Vector2(-300, 0)
			await _wait(0.5)
			all = _report("buzz: only once", view.cam.position == settled + Vector2(-300, 0)) and all
		else:
			view.cam.position = st.zone_rect(3).get_center() + Vector2(-700, -900)
			await _wait(0.1)
			var still: Vector2 = view.cam.position
			var grip: Vector2 = st.card_pos(agent) + body
			await _drag(grip, grip + Vector2(0, 40), false)
			b = st._open_buzz("wreck")
			await _wait(0.6)
			all = _report("buzz: with a card in hand the camera waits", view.cam.position == still) and all
			_mouse(grip + Vector2(0, 40), false)
			await _wait(1.5)
			all = _report("buzz: and goes once it is put down", shown.call()) and all
		all = _report("buzz: it opens a column of its own, with a banner", view.snap.boards.has(3) and view.buzz.get("cid", -1) == b and not view.banner.is_empty()) and all
		var seat: Vector2 = st.card_pos(b)
		if won:
			view.cam.position += Vector2(-900, 0)
			await _wait(0.1)
			await click.call(get_viewport().get_canvas_transform().affine_inverse() * view._banner_rect().get_center())
			await _wait(1.2)
			all = _report("buzz: clicking the banner brings it into view", view.banner.is_empty() and view.get_viewport_rect().has_point(get_viewport().get_canvas_transform() * (seat + half))) and all
			await _drag(seat + body, seat + body + Vector2(-60, 160))
			await _wait(0.3)
			all = _report("buzz: dragged out, the card goes back to its column", st.card_pos(b) == seat) and all
		for i in (int(Defs.BUZZ.hoard.puts[0].n[0]) if won else 1):
			st._add_to_stack(st._make("goods", "parts"), st.cards[b].stack)
		if not won:
			st._merge(st.cards[agent].stack, st.cards[b].stack)
		st.cards[b].ends = 5.0
		await _wait(0.4)
		if won:
			st._close_buzz(b)
		else:      # 落空要看运气：直接演
			st._act("flop", b, st.card_center(b))
			st._home(st.stacks[st.cards[b].stack].cards.slice(1))
			st._remove_card(b)
		await _wait(0.4)
		all = _report("buzz: %s, the column plays its ending and is gone" % ("won" if won else "lost"), not view.snap.boards.has(3) and view.banner.get("won", not won) == won
			and view.ghosts.any(func(d): return d.kind == "buzz" and d.won == won)) and all
		await _wait(UI.T_FINISH)
	await _wait(1.0)
	all = _report("anim: once things settle nothing is left mid-motion", view.ghosts.is_empty() and view.slip.is_empty()
		and view.pop.is_empty() and view.flips.is_empty() and view.lift.is_empty()) and all
	var silent: Array = ["pick", "drop", "stack", "yarn", "reel", "catch", "link", "cut", "slack", "found",
		"out", "in", "good", "solved", "select", "cash", "buzz_hoard", "buzz_wreck", "buzz_late", "buzz_won", "buzz_lost"].filter(func(id): return not Snd.heard.has(id))
	all = _report("sound: every gesture above made its sound %s" % [silent], silent.is_empty()) and all
	print("SELFTEST gestures: %s" % ("OK" if all else "FAIL"))
	return all


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## 网络不好的时候撑不撑得住：一直搬一张卡，记下两份快照之间最久隔了多久
func _net_test() -> void:
	var worst := 0
	var seen := snaps_seen
	var last := Time.get_ticks_msec()
	var end := last + 25000
	var cid := -1
	var n := 0
	while Time.get_ticks_msec() < end and online:
		await _wait(0.05)
		if snaps_seen != seen:
			seen = snaps_seen
			last = Time.get_ticks_msec()
		worst = maxi(worst, Time.get_ticks_msec() - last)
		if view == null or view.snap.is_empty():
			continue
		n += 1
		if cid == -1:
			for s in view.snap.stacks:
				if s.c[0][1] == "person" and s.c[0][8] == 2:
					cid = s.c[0][0]
		send("cursor", Vector2(n, n))
		match n % 20:
			0: send("take", cid)
			19: send("drop")
			_: send("move", Vector2(1500 + n % 20 * 10, 900))
	print("NET %s　收到 %d 份，最久停 %.1f 秒，平均每份 %.1f KB" % ["OK" if online and seen > 0 else "掉线", seen, worst / 1000.0, snap_bytes[1] / 1024.0 / maxi(1, seen)])
	get_tree().quit(0 if online and seen > 0 else 1)


func _selftest() -> void:
	var waited := 0.0
	while view == null and waited < 5.0:
		await _wait(0.1)
		waited += 0.1
	if args["selftest"] == "net":
		await _net_test()
		return
	if view == null:
		print("SELFTEST FAIL: no scene")
		get_tree().quit(1)
		return
	if view.state != null and view.state.has_method("skip_intro"):      # 手势自测从第一段开始，黑市先开着；开场另有逻辑测试
		view.state.skip_intro()
		view.state._open_market()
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
		if snaps_seen > 0:
			print("收到快照 %d 份，平均每份 %.1f KB，压缩前 %.1f KB" % [snaps_seen, snap_bytes[1] / 1024.0 / snaps_seen, snap_bytes[0] / 1024.0 / snaps_seen])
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
