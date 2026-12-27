extends Node2D
## 调查桌面：把快照画出来，把鼠标手势变成意图。不含任何规则。
##
## 手势（都是左键）：
##   连线    按住特工右边的线头，拖到线索板上一个带「?」的行上 = 派他去查
##   打开    点一下案子卡 = 展开 / 收起它的线索板；点一下组织卡或事务所 = 打开看里面的位置
##   结案    答案槽亮了以后，把答案那张卡拖到案子卡上
##   搬动    拖特工、案卷、事务所的卡身 = 挪位置（案卷的线索板跟着走）；线索板上的卡也可以拿起来挪
## 右键/中键拖动平移，滚轮缩放，空格暂停，F1 调试面板。

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")

const PIN_R := 13.0
const CLICK_SLOP := 8.0
const TRAY_COLS := 2
const YARN := Color(0.78, 0.2, 0.18)
const CORK := Color(0.27, 0.2, 0.14)
const PAPER := Color(0.16, 0.17, 0.19)
const LEFT_W := 300.0
const PANEL_BG := Color(0.07, 0.08, 0.09, 0.9)
const GUIDE := Color(0.35, 1.0, 0.75)
const GOLD := Color(1.0, 0.82, 0.3)
const INK := Color(0.93, 0.93, 0.9)
const DIM := Color(0.62, 0.64, 0.66)

var main: Node
var state = null          # 仅主机
var snap := {}
var cam: Camera2D
var g := {}               # 当前手势 {kind: line/obj/card, ...}
var open_case := {}       # 案子键 -> 线索板是否展开（各看各的，不同步）
var open_org := {}        # "案子键:对象" -> true
var office_open := false
var auto_pan := true
var panning := false
var mouse_screen := Vector2.ZERO
var move_acc := 0.0
var boxes := {}           # 画卡用的样式缓存

var top_label: Label
var pause_btn: Button
var task_text: RichTextLabel
var log_label: Label
var debug_box: Control
var speed_label: Label
var done_box: PanelContainer


func _mouse_world() -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * mouse_screen


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse_screen = event.position


func _ready() -> void:
	if main.is_host():
		state = TableState.new()
	cam = Camera2D.new()
	cam.position = Defs.CAM_START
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
	var fresh: Array = d.cases.filter(func(c): return not open_case.has(c.key))
	if not fresh.is_empty():
		# 来了新案子：展开没结的，收起已经结掉的，镜头移到新案子上
		var first_time := open_case.is_empty()
		for c in d.cases:
			open_case[c.key] = not c.solved
		var target: Dictionary = fresh[fresh.size() - 1]
		for c in fresh:
			if not c.solved:
				target = c
				break
		if auto_pan and not (first_time and d.cases.size() == 1):
			cam.position = Vector2(target.x, target.y) + Vector2(110, 360)
	snap = d


# ---------------------------------------------------------------- HUD

func _panel(hud: Node, width: float) -> VBoxContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(width, 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(p)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	p.add_child(box)
	return box


func _btn(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var top := HBoxContainer.new()
	top.position = Vector2(12, 8)
	top.add_theme_constant_override("separation", 10)
	hud.add_child(top)
	top_label = Label.new()
	top_label.add_theme_font_size_override("font_size", 20)
	top.add_child(top_label)
	pause_btn = _btn(top, "暂停", func(): main.send("pause"))

	var left := _panel(hud, LEFT_W)
	left.get_parent().position = Vector2(12, 46)
	task_text = RichTextLabel.new()
	task_text.bbcode_enabled = true
	task_text.fit_content = true
	task_text.scroll_active = false
	task_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	task_text.add_theme_font_size_override("normal_font_size", 13)
	task_text.custom_minimum_size = Vector2(LEFT_W - 20, 0)
	left.add_child(task_text)

	log_label = Label.new()
	log_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	log_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_label.position += Vector2(LEFT_W + 28, -10)
	log_label.add_theme_font_size_override("font_size", 13)
	log_label.add_theme_color_override("font_color", DIM)
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(log_label)

	var dbg := _panel(hud, 300.0)
	debug_box = dbg.get_parent()
	debug_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	debug_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	debug_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	debug_box.position += Vector2(-12, -12)
	debug_box.mouse_filter = Control.MOUSE_FILTER_STOP
	debug_box.visible = false
	var row := HBoxContainer.new()
	dbg.add_child(row)
	speed_label = Label.new()
	speed_label.add_theme_font_size_override("font_size", 12)
	row.add_child(speed_label)
	for sp in [1, 3, 10]:
		_btn(row, "×%d" % sp, func(): main.send("debug", ["speed", sp]))
	_btn(row, "立刻查完", func(): main.send("debug", ["finish", 0]))

	done_box = PanelContainer.new()
	done_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	done_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	done_box.position += Vector2(0, 60)
	done_box.visible = false
	hud.add_child(done_box)
	var box := VBoxContainer.new()
	done_box.add_child(box)
	var lab := Label.new()
	lab.text = "这个世界已经查清了。"
	lab.add_theme_font_size_override("font_size", 22)
	lab.custom_minimum_size = Vector2(300, 50)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(lab)
	_btn(box, "换一个世界", func(): main.send("restart"))


func _tasks_bb() -> String:
	var bb := "[b]%s[/b]\n" % snap.guide.title
	for line in snap.guide.text:
		bb += "· %s\n" % line
	bb += "\n[b]案子[/b]\n"
	for c in snap.cases:
		if c.solved:
			continue
		bb += "[color=#ffd24d]%s[/color]\n　%s\n" % [c.q, "答案已经出现，把它拖到案子卡上" if c.lit else "还在查"]
	return bb


func _update_hud() -> void:
	top_label.text = "已结案 %d" % snap.solved
	pause_btn.text = "继续" if snap.paused else "暂停"
	speed_label.text = "时间 ×%d" % int(snap.ts)
	log_label.text = "\n".join(snap.log.slice(-3))
	var tb := _tasks_bb()
	if task_text.text != tb:
		task_text.text = tb
	done_box.visible = snap.done


# ---------------------------------------------------------------- 几何（测试也用）

func _case(key: String) -> Dictionary:
	for c in snap.cases:
		if c.key == key:
			return c
	return {}


func _obj(ckey: String, id: int) -> Dictionary:
	for o in _case(ckey).get("objs", []):
		if o.id == id:
			return o
	return {}


func _agent(key: String) -> Dictionary:
	for a in snap.agents:
		if a.key == key:
			return a
	return {}


func _agent_rect(a: Dictionary) -> Rect2:
	return Rect2(Vector2(a.x, a.y), Defs.AGENT_SIZE)


func _pin(a: Dictionary) -> Vector2:
	return Vector2(a.x + Defs.AGENT_SIZE.x + 2.0, a.y + Defs.AGENT_SIZE.y * 0.5)


func _case_rect(c: Dictionary) -> Rect2:
	return Rect2(Vector2(c.x, c.y), Defs.CASE_SIZE)


func _office_rect() -> Rect2:
	return Rect2(Vector2(snap.office.x, snap.office.y), Defs.OFFICE_SIZE)


func _obj_rect(o: Dictionary) -> Rect2:
	return Rect2(Vector2(o.x, o.y), Defs.CARD)


func _is_open_org(ckey: String, o: Dictionary) -> bool:
	return o.kind == "org" and open_org.has("%s:%d" % [ckey, o.id])


## 组织打开后的托盘：里面一张张扣着的位置牌。
func _pop_rect(o: Dictionary) -> Rect2:
	var lines: int = (o.rows.size() + TRAY_COLS - 1) / TRAY_COLS
	return Rect2(Vector2(o.x, o.y + Defs.CARD.y + 6.0),
		Vector2(TRAY_COLS * (Defs.MINI.x + 6.0) + 6.0, lines * (Defs.MINI.y + 6.0) + 6.0))


## 一张小牌的位置。人、地点、物件的小牌扣在卡底下；组织的位置牌在它打开后的托盘里。
func _row_rect(o: Dictionary, i: int) -> Rect2:
	if o.kind == "org":
		var p := _pop_rect(o)
		return Rect2(p.position + Vector2(6 + (i % TRAY_COLS) * (Defs.MINI.x + 6.0), 6 + (i / TRAY_COLS) * (Defs.MINI.y + 6.0)), Defs.MINI)
	return Rect2(Vector2(o.x + 5.0 + i * (Defs.CHIP.x + 4.0), o.y + Defs.CARD.y - Defs.CHIP.y * 0.62), Defs.CHIP)


func _row_visible(ckey: String, o: Dictionary) -> bool:
	return open_case.get(ckey, false) and (o.kind != "org" or _is_open_org(ckey, o))


## 现在能连线的全部目标：[{case, obj, k, rect}]
func _targets() -> Array:
	var out: Array = []
	for c in snap.cases:
		for o in c.objs:
			if not _row_visible(c.key, o):
				continue
			for i in o.rows.size():
				var r: Dictionary = o.rows[i]
				if r.st == "q" and r.p < 0.0:
					out.append({"case": c.key, "obj": o.id, "k": r.k, "rect": _row_rect(o, i)})
	return out


func _target_at(wp: Vector2) -> Dictionary:
	for tg in _targets():
		if tg.rect.grow(3.0).has_point(wp):
			return tg
	return {}


# ---------------------------------------------------------------- 输入

func _unhandled_input(event: InputEvent) -> void:
	if snap.is_empty():
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(_mouse_world())
			else:
				_release(_mouse_world())
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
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
		elif event.keycode == KEY_F1:
			debug_box.visible = not debug_box.visible


func _zoom(f: float) -> void:
	var z := clampf(cam.zoom.x * f, 0.35, 2.0)
	cam.zoom = Vector2(z, z)


func _press(wp: Vector2) -> void:
	g = {}
	# 打开的组织栏盖在最上面：按在上面不穿透
	for c in snap.cases:
		for o in c.objs:
			if _row_visible(c.key, o) and o.kind == "org" and _pop_rect(o).has_point(wp):
				return
	for a in snap.agents:
		if a.job.is_empty() and _pin(a).distance_to(wp) <= PIN_R + 5.0:
			g = {"kind": "line", "agent": a.key}
			return
	for a in snap.agents:
		if _agent_rect(a).has_point(wp):
			_grab(a.key, Vector2(a.x, a.y), wp)
			return
	for c in snap.cases:
		if not open_case.get(c.key, false):
			continue
		for o in c.objs:
			if _obj_rect(o).has_point(wp):
				g = {"kind": "obj", "case": c.key, "obj": o.id, "press": wp, "off": wp - Vector2(o.x, o.y)}
				return
	for c in snap.cases:
		if _case_rect(c).has_point(wp):
			_grab(c.key, Vector2(c.x, c.y), wp)
			return
	if _office_rect().has_point(wp):
		_grab("office", Vector2(snap.office.x, snap.office.y), wp)


func _grab(key: String, pos: Vector2, wp: Vector2) -> void:
	g = {"kind": "card", "key": key, "off": wp - pos, "press": wp, "moved": false}
	main.send("take", key)


func _release(wp: Vector2) -> void:
	var was := g
	g = {}
	if was.is_empty():
		return
	if was.kind == "line":
		var tg := _target_at(wp)
		if not tg.is_empty():
			main.send("probe", [was.agent, tg.case, tg.obj, tg.k])
	elif was.kind == "obj":
		var o := _obj(was.case, was.obj)
		if was.press.distance_to(wp) <= CLICK_SLOP:
			if o.get("kind", "") == "org":
				var key := "%s:%d" % [was.case, was.obj]
				if open_org.has(key):
					open_org.erase(key)
				else:
					open_org[key] = true
		elif _case_rect(_case(was.case)).has_point(wp):
			main.send("answer", [was.case, was.obj])
		else:
			main.send("place", [was.case, was.obj, wp - was.off])
	elif was.kind == "card":
		if was.moved:
			main.send("move", wp - was.off)
		main.send("drop")
		if not was.moved:
			if was.key == "office":
				office_open = not office_open
			elif open_case.has(was.key):
				open_case[was.key] = not open_case[was.key]


func _process(delta: float) -> void:
	if snap.is_empty():
		return
	_update_hud()
	if not g.is_empty() and g.kind == "card":
		var wp := _mouse_world()
		if g.press.distance_to(wp) > CLICK_SLOP:
			g.moved = true
		move_acc += delta
		if g.moved and move_acc >= 0.03:
			move_acc = 0.0
			main.send("move", wp - g.off)
	queue_redraw()


# ---------------------------------------------------------------- 画

func _text(pos: Vector2, width: float, text: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(main.font, pos, text, align, width, size, color)


func _box(r: Rect2, fill: Color, edge: Color, width := 1.5) -> void:
	draw_rect(r, fill)
	draw_rect(r, edge, false, width)


## 画一张卡：圆角、有一点投影。
func _card(r: Rect2, fill: Color, edge: Color, width := 2.0, shadow := 5) -> void:
	var key := "%s|%s|%s|%d" % [fill, edge, width, shadow]
	if not boxes.has(key):
		var sb := StyleBoxFlat.new()
		sb.bg_color = fill
		sb.border_color = edge
		sb.set_border_width_all(int(width))
		sb.set_corner_radius_all(9)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = shadow
		sb.shadow_offset = Vector2(2, 3)
		boxes[key] = sb
	draw_style_box(boxes[key], r)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Defs.TABLE_SIZE), Color(0.12, 0.17, 0.15))
	if snap.is_empty():
		return
	var wp := _mouse_world()
	var lining: bool = not g.is_empty() and g.kind == "line"
	var hot := _target_at(wp) if lining else {}

	for c in snap.cases:
		if open_case.get(c.key, false):
			_draw_board(c, lining, hot)
	_draw_office()
	for c in snap.cases:
		_draw_case(c)
	for a in snap.agents:
		_draw_agent(a, lining and g.agent == a.key)
	# 正在进行的调查：从特工到他在查的那一行
	for a in snap.agents:
		if a.job.is_empty():
			continue
		var c := _case(a.job.case)
		var o := _obj(a.job.case, a.job.obj)
		var to: Vector2 = _case_rect(c).get_center() if not c.is_empty() else _pin(a)
		if not o.is_empty() and _row_visible(a.job.case, o):
			for i in o.rows.size():
				if o.rows[i].k == a.job.slot:
					to = _row_rect(o, i).get_center()
		elif not o.is_empty() and open_case.get(a.job.case, false):
			to = _obj_rect(o).get_center()
		draw_line(_pin(a), to, Color(0.45, 0.75, 1.0, 0.85), 2.5, true)
		draw_circle(to, 4.0, Color(0.45, 0.75, 1.0))
	# 打开的组织栏画在最上面
	for c in snap.cases:
		for o in c.objs:
			if _row_visible(c.key, o) and o.kind == "org":
				_draw_pop(c, o, lining, hot)
	if lining:
		var a := _agent(g.agent)
		draw_line(_pin(a), wp, GUIDE if not hot.is_empty() else Color(0.85, 0.85, 0.85, 0.8), 3.0, true)
	elif not g.is_empty() and g.kind == "obj" and g.press.distance_to(wp) > CLICK_SLOP:
		var o := _obj(g.case, g.obj)
		if not o.is_empty():
			# 拿在手里的卡
			var held := o.duplicate()
			held.x = wp.x - g.off.x
			held.y = wp.y - g.off.y
			held.rows = []
			_draw_obj(_case(g.case), held, false, {})


func _pin_of(o: Dictionary) -> Vector2:
	return Vector2(o.x + Defs.CARD.x * 0.5, o.y + 11.0)


## 线索板：一块软木板，上面钉着卡，卡之间拉着毛线。
func _draw_board(c: Dictionary, lining: bool, hot: Dictionary) -> void:
	var frame := Rect2(Vector2(c.x, c.y) + Defs.BOARD_OFF - Vector2(40, 60), Vector2(Defs.CARD.x + 80, 10))
	for o in c.objs:
		frame = frame.merge(_obj_rect(o).grow_individual(40, 60, 40, 50))
		if _is_open_org(c.key, o):
			frame = frame.merge(_pop_rect(o).grow(30))
	_card(frame, CORK, CORK.lightened(0.25), 3.0, 8)
	draw_line(_case_rect(c).get_center(), Vector2(frame.position.x + 110, frame.position.y), CORK.lightened(0.25), 3.0)
	for o in c.objs:
		_draw_obj(c, o, lining, hot)
	# 毛线和线上的字画在卡的上面：线从图钉拉到图钉
	var at := {}
	for o in c.objs:
		at[o.id] = _pin_of(o)
	for e in c.edges:
		var col: Color = GOLD if e.ans else YARN
		var mid := _draw_edge(at[e.a], at[e.b], col, 3.5 if e.ans else 2.5)
		var w: float = main.font.get_string_size(e.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 12.0
		var r := Rect2(mid - Vector2(w * 0.5, 10), Vector2(w, 20))
		_card(r, Color(0.93, 0.9, 0.8), col, 1.0, 2)
		_text(r.position + Vector2(6, 14), w, e.label, 12, Color(0.2, 0.15, 0.1))
	for o in c.objs:
		draw_circle(_pin_of(o), 5.0, Color(0.85, 0.85, 0.8))
		draw_circle(_pin_of(o), 2.5, Color(0.4, 0.4, 0.4))


## 拉一根毛线，返回放字的位置。同一行里隔着别的卡时从上面拱过去。
func _draw_edge(a: Vector2, b: Vector2, col: Color, width: float) -> Vector2:
	var d := b - a
	var sag := Vector2(0, 14.0)
	if absf(d.y) < 40.0 and absf(d.x) > Defs.CELL.x * 1.5:
		sag = Vector2(0, -(40.0 + 10.0 * absf(d.x) / Defs.CELL.x))
	var p1 := a.lerp(b, 0.5) + sag * 2.0
	var pts := PackedVector2Array()
	for k in 17:
		var t := k / 16.0
		pts.append(a.lerp(p1, t).lerp(p1.lerp(b, t), t))
	draw_polyline(pts, col, width, true)
	return pts[8]


func _draw_obj(c: Dictionary, o: Dictionary, lining: bool, hot: Dictionary) -> void:
	var r := _obj_rect(o)
	var base: Color = Defs.KINDS[o.kind].color
	var is_ans: bool = c.get("lit", false) and not c.solved and c.ans == o.id
	_card(r, PAPER, GOLD if is_ans else base.lightened(0.25), 4.0 if is_ans else 2.0)
	draw_rect(Rect2(r.position + Vector2(4, 22), Vector2(r.size.x - 8, 30)), base.darkened(0.1))
	_text(r.position + Vector2(0, 43), r.size.x, Defs.KINDS[o.kind].name, 14, INK, HORIZONTAL_ALIGNMENT_CENTER)
	draw_multiline_string(main.font, r.position + Vector2(8, 80), o.name, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 16, 17, 2, INK)
	if o.kind == "org":
		_text(r.position + Vector2(0, 126), r.size.x, o.get("note", ""), 12, DIM, HORIZONTAL_ALIGNMENT_CENTER)
		var n_known := 0
		for row in o.rows:
			if row.st == "known":
				n_known += 1
		_text(r.position + Vector2(0, 148), r.size.x, "关键位置 %d / %d" % [n_known, o.rows.size()], 12, DIM, HORIZONTAL_ALIGNMENT_CENTER)
		_text(r.position + Vector2(0, 170), r.size.x, "点一下收起" if _is_open_org(c.key, o) else "点一下打开", 12, base.lightened(0.5), HORIZONTAL_ALIGNMENT_CENTER)
		return
	if o.kind != "person" and o.sub != "":
		_text(r.position + Vector2(0, 126), r.size.x, o.sub, 12, DIM, HORIZONTAL_ALIGNMENT_CENTER)
	for i in o.rows.size():
		_draw_row(c, o, i, lining, hot)


## 一张小牌。扣着 = 还不知道（能查）；带锁 = 被掩盖；翻开 = 已查明。
func _draw_row(c: Dictionary, o: Dictionary, i: int, lining: bool, hot: Dictionary) -> void:
	var row: Dictionary = o.rows[i]
	var r := _row_rect(o, i)
	var wide: bool = o.kind == "org"
	var who: String = row.get("who", "")
	if row.st == "q":
		var is_hot: bool = not hot.is_empty() and hot.case == c.key and hot.obj == o.id and hot.k == row.k
		var free: bool = row.p < 0.0
		_card(r, Color(0.2, 0.42, 0.36) if is_hot else Color(0.2, 0.25, 0.36), GUIDE if lining and free else Color(0.6, 0.68, 0.85), 3.0 if lining and free else 1.0, 3)
		if not free:
			draw_rect(Rect2(r.position + Vector2(3, r.size.y - 8), Vector2((r.size.x - 6) * row.p, 5)), Color(0.45, 0.75, 1.0))
		if wide:
			_text(r.position + Vector2(0, 20), r.size.x, row.name, 13, INK, HORIZONTAL_ALIGNMENT_CENTER)
			_text(r.position + Vector2(0, 38), r.size.x, "?" if free else "调查中", 13, INK, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			_text(r.position + Vector2(0, 17), r.size.x, row.name, 12, INK, HORIZONTAL_ALIGNMENT_CENTER)
			_text(r.position + Vector2(0, 36), r.size.x, "?" if free else "…", 17, INK, HORIZONTAL_ALIGNMENT_CENTER)
	elif row.st == "dark":
		_card(r, Color(0.2, 0.2, 0.21), Color(0.35, 0.35, 0.36), 1.0, 2)
		_text(r.position + Vector2(0, 17), r.size.x, row.name, 12, Color(0.5, 0.5, 0.52), HORIZONTAL_ALIGNMENT_CENTER)
		_text(r.position + Vector2(0, 35), r.size.x, "锁", 13, Color(0.5, 0.5, 0.52), HORIZONTAL_ALIGNMENT_CENTER)
	elif wide:
		_card(r, Color(0.9, 0.88, 0.8), Color(0.5, 0.48, 0.4), 1.0, 2)
		_text(r.position + Vector2(0, 19), r.size.x, row.name, 12, Color(0.4, 0.35, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
		_text(r.position + Vector2(4, 38), r.size.x - 8, who, 13, Color(0.15, 0.12, 0.1), HORIZONTAL_ALIGNMENT_CENTER)
	else:
		_card(r, Color(0.2, 0.3, 0.23), Color(0.4, 0.55, 0.42), 1.0, 2)
		_text(r.position + Vector2(0, 17), r.size.x, row.name, 12, Color(0.7, 0.9, 0.75), HORIZONTAL_ALIGNMENT_CENTER)
		_text(r.position + Vector2(0, 35), r.size.x, "已知", 12, Color(0.7, 0.9, 0.75), HORIZONTAL_ALIGNMENT_CENTER)


func _draw_pop(c: Dictionary, o: Dictionary, lining: bool, hot: Dictionary) -> void:
	_card(_pop_rect(o), Color(0.14, 0.11, 0.15, 0.98), Defs.KINDS.org.color.lightened(0.25), 2.0, 6)
	for i in o.rows.size():
		_draw_row(c, o, i, lining, hot)


## 案子：一份案卷。
func _draw_case(c: Dictionary) -> void:
	var r := _case_rect(c)
	var hot: bool = c.lit and not c.solved
	_card(r, Color(0.36, 0.29, 0.18) if not c.solved else Color(0.22, 0.24, 0.2), GOLD if hot else Color(0.75, 0.65, 0.42), 4.0 if hot else 2.0, 6)
	_text(r.position + Vector2(12, 22), r.size.x - 24, "案卷　%s" % ("点一下收起线索板" if open_case.get(c.key, false) else "点一下展开线索板"), 12, Color(0.85, 0.8, 0.65))
	draw_multiline_string(main.font, r.position + Vector2(12, 48), c.q, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 24, 16, 3, INK)
	var slot := Rect2(r.position + Vector2(10, r.size.y - 38), Vector2(r.size.x - 20, 28))
	if c.solved:
		_card(slot, Color(0.2, 0.32, 0.22), Color(0.4, 0.55, 0.42), 1.0, 0)
		_text(slot.position + Vector2(8, 19), slot.size.x - 16, "已结案", 13, Color(0.7, 0.9, 0.75))
	elif c.lit:
		_card(slot, Color(0.45, 0.35, 0.1), GOLD, 2.0, 0)
		_text(slot.position + Vector2(8, 19), slot.size.x - 16, "答案出现了：把金边的卡拖到这里", 13, GOLD)
	else:
		_card(slot, Color(0.24, 0.2, 0.14), Color(0.5, 0.42, 0.3), 1.0, 0)
		_text(slot.position + Vector2(8, 19), slot.size.x - 16, "答案　?", 13, Color(0.7, 0.62, 0.48))


func _draw_agent(a: Dictionary, lining: bool) -> void:
	var r := _agent_rect(a)
	var busy: bool = not a.job.is_empty()
	_card(r, PAPER, Color(0.5, 0.75, 0.95))
	draw_rect(Rect2(r.position + Vector2(4, 22), Vector2(r.size.x - 8, 30)), Color(0.2, 0.42, 0.6))
	_text(r.position + Vector2(0, 43), r.size.x, "你的人", 14, INK, HORIZONTAL_ALIGNMENT_CENTER)
	_text(r.position + Vector2(0, 86), r.size.x, a.name, 17, INK, HORIZONTAL_ALIGNMENT_CENTER)
	_text(r.position + Vector2(0, 116), r.size.x, "调查中" if busy else "空闲", 13, Color(0.6, 0.8, 1.0) if busy else DIM, HORIZONTAL_ALIGNMENT_CENTER)
	if busy:
		draw_rect(Rect2(r.position + Vector2(6, r.size.y - 14), Vector2((r.size.x - 12) * a.job.p, 6)), Color(0.4, 0.7, 1.0))
	var p := _pin(a)
	draw_circle(p, PIN_R, Color(0.25, 0.27, 0.3) if busy else (GUIDE if lining else YARN))
	draw_arc(p, PIN_R, 0.0, TAU, 24, INK, 1.5, true)
	if not busy:
		_text(p + Vector2(-PIN_R, 5), PIN_R * 2.0, "查", 13, Color(0.1, 0.1, 0.1) if lining else INK, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_office() -> void:
	var r := _office_rect()
	var base: Color = Defs.KINDS.org.color
	_card(r, PAPER, base.lightened(0.25))
	draw_rect(Rect2(r.position + Vector2(4, 22), Vector2(r.size.x - 8, 30)), base.darkened(0.1))
	_text(r.position + Vector2(0, 43), r.size.x, "你的组织", 14, INK, HORIZONTAL_ALIGNMENT_CENTER)
	_text(r.position + Vector2(0, 86), r.size.x, "帷幕事务所", 17, INK, HORIZONTAL_ALIGNMENT_CENTER)
	_text(r.position + Vector2(0, 126), r.size.x, "点一下收起" if office_open else "点一下打开", 12, base.lightened(0.5), HORIZONTAL_ALIGNMENT_CENTER)
	if not office_open:
		return
	var n: int = snap.agents.size()
	var pop := Rect2(Vector2(r.position.x, r.end.y + 6), Vector2(Defs.MINI.x + 60.0 + 12.0, n * (Defs.MINI.y + 6.0) + 6.0))
	_card(pop, Color(0.14, 0.11, 0.15, 0.98), base.lightened(0.25), 2.0, 6)
	for i in n:
		var a: Dictionary = snap.agents[i]
		var row := Rect2(pop.position + Vector2(6, 6 + i * (Defs.MINI.y + 6.0)), Vector2(pop.size.x - 12, Defs.MINI.y))
		_card(row, Color(0.9, 0.88, 0.8), Color(0.5, 0.48, 0.4), 1.0, 2)
		var doing := "空闲"
		if not a.job.is_empty():
			doing = "在查 " + _obj(a.job.case, a.job.obj).get("name", "")
		_text(row.position + Vector2(0, 19), row.size.x, a.name, 13, Color(0.15, 0.12, 0.1), HORIZONTAL_ALIGNMENT_CENTER)
		_text(row.position + Vector2(4, 38), row.size.x - 8, doing, 12, Color(0.4, 0.35, 0.3), HORIZONTAL_ALIGNMENT_CENTER)


