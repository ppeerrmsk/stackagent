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
## 鼠标停在卡上：右上角显示这张卡怎么用、从哪来，和它有关的卡亮黄边。
## 右键/中键拖动平移，滚轮缩放，空格暂停，H 收起操作说明。

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")

const BALL_R := Defs.SLING_RADIUS
const HANDLE_OFF := Vector2(0, 36)
const HANDLE_R := 10.0
const PIN_OFF := Vector2(Defs.CARD_W - 11, 12)
const PIN_R := 7.0
const LINK_COLORS := {"hyp": Color(0.78, 0.12, 0.12), "run": Color(0.78, 0.12, 0.12),
	"yes": Color(0.25, 0.75, 0.35), "no": Color(0.5, 0.5, 0.5), "lack": Color(0.9, 0.55, 0.15)}
const LINK_TAGS := {"hyp": "？", "run": " 核验中", "yes": " 成立", "no": " 排除", "lack": " 证据不足"}
const BADGE := 14.0
const CLICK_SLOP := 8.0       # 按下后移动不超过这么多算“点一下”
const SEL_MIN := 12.0
const SEL_MENU := [["board", "建案情板"], ["clear", "取消框选"]]
const MENU_ITEM := Vector2(110, 30)
const PANEL_BG := Color(0.07, 0.08, 0.09, 0.9)
const LEFT_W := 280.0
const RIGHT_W := 270.0
const GUIDE := Color(0.35, 1.0, 0.75)     # 桌面引导的颜色

var main: Node
var state = null          # 仅主机
var snap := {}
var cam: Camera2D
var disp := {}            # sid -> 显示位置（插值）
var flying := {}          # sid -> true 刚从卡包里飞出来，慢一点飞
var card_at := {}         # cid -> 卡的左上角
var card_type := {}
var card_data := {}       # cid -> [快照里的卡, 所在牌摞的 why]
var g := {}               # 当前手势 {kind: drag/pack/yarn/region/ball/aim, ...}
var sel := {}             # 框选 {rect, sids}
var focus := {}           # 说明面板显示的卡 {cid, type}
var focus_rel := {}       # 和它有关的卡牌类型
var info_cache := {}
var panning := false
var move_acc := 0.0
var cur_acc := 0.0
var mouse_screen := Vector2.ZERO
var fx_seen := -1
var anims: Array = []
var clock := 0.0          # 引导动画用的时间

var moon_label: Label
var moon_bar: ProgressBar
var pause_btn: Button
var log_label: Label
var task_text: RichTextLabel
var help_btn: Button
var help_text: Label
var skip_btn: Button
var detail_text: RichTextLabel
var debug_box: Control
var speed_label: Label
var result_box: PanelContainer
var result_label: Label


## 用事件里的屏幕坐标换算，不读系统光标（这样合成输入也能测）。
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


func _rich(parent: Node, size: int) -> RichTextLabel:
	var t := RichTextLabel.new()
	t.bbcode_enabled = true
	t.fit_content = true
	t.scroll_active = false
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.add_theme_font_size_override("normal_font_size", size)
	parent.add_child(t)
	return t


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)

	var top := HBoxContainer.new()
	top.position = Vector2(12, 8)
	top.add_theme_constant_override("separation", 10)
	hud.add_child(top)
	moon_label = Label.new()
	moon_label.add_theme_font_size_override("font_size", 20)
	top.add_child(moon_label)
	moon_bar = ProgressBar.new()
	moon_bar.custom_minimum_size = Vector2(150, 22)
	moon_bar.max_value = 1.0
	moon_bar.show_percentage = false
	moon_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(moon_bar)
	pause_btn = Button.new()
	pause_btn.focus_mode = Control.FOCUS_NONE
	pause_btn.pressed.connect(func(): main.send("pause"))
	top.add_child(pause_btn)

	# 左边：任务和引导
	var left := _panel(hud, LEFT_W)
	left.get_parent().position = Vector2(12, 46)
	task_text = _rich(left, 13)
	task_text.custom_minimum_size = Vector2(LEFT_W - 20, 0)
	skip_btn = Button.new()
	skip_btn.text = "跳过引导"
	skip_btn.focus_mode = Control.FOCUS_NONE
	skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	skip_btn.add_theme_font_size_override("font_size", 12)
	skip_btn.pressed.connect(func(): main.send("skiptut"))
	left.add_child(skip_btn)
	help_btn = Button.new()
	help_btn.focus_mode = Control.FOCUS_NONE
	help_btn.flat = true
	help_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	help_btn.add_theme_font_size_override("font_size", 13)
	help_btn.pressed.connect(_toggle_help)
	left.add_child(help_btn)
	help_text = Label.new()
	help_text.add_theme_font_size_override("font_size", 12)
	help_text.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	help_text.custom_minimum_size = Vector2(LEFT_W - 20, 0)
	help_text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	left.add_child(help_text)
	_toggle_help()
	_toggle_help()

	# 右上：卡牌说明（main 的状态栏在它上面）
	var right := _panel(hud, RIGHT_W)
	var rp: Control = right.get_parent()
	rp.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	rp.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	rp.position += Vector2(-12, 46)
	detail_text = _rich(right, 13)

	_build_debug(hud)

	log_label = Label.new()
	log_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	log_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_label.position += Vector2(LEFT_W + 28, -10)
	log_label.add_theme_font_size_override("font_size", 14)
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(log_label)

	result_box = PanelContainer.new()
	result_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	result_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	result_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	result_box.visible = false
	hud.add_child(result_box)
	var box := VBoxContainer.new()
	result_box.add_child(box)
	result_label = Label.new()
	result_label.add_theme_font_size_override("font_size", 28)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.custom_minimum_size = Vector2(320, 90)
	box.add_child(result_label)
	var again := Button.new()
	again.text = "再来一局"
	again.focus_mode = Control.FOCUS_NONE
	again.pressed.connect(func(): main.send("restart"))
	box.add_child(again)


## 调试面板（F1）：调卡、删卡、改时间。只发 debug 意图，规则都在主机上。
func _build_debug(hud: Node) -> void:
	var box := _panel(hud, 470.0)
	debug_box = box.get_parent()
	debug_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	debug_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	debug_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	debug_box.position += Vector2(-12, -12)
	debug_box.mouse_filter = Control.MOUSE_FILTER_STOP
	debug_box.visible = false
	var title := Label.new()
	title.text = "调试（F1 关闭）　点卡名 = 调到画面中央　鼠标停在卡上按 Delete = 删除"
	title.add_theme_font_size_override("font_size", 12)
	box.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	box.add_child(grid)
	for t in Defs.CARDS:
		var b := Button.new()
		b.text = Defs.CARDS[t].name
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(74, 0)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 12)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Defs.color(t).darkened(0.25)
		sb.set_content_margin_all(3)
		b.add_theme_stylebox_override("normal", sb)
		b.pressed.connect(func(): main.send("debug", ["spawn", [t, cam.position - Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5]]))
		grid.add_child(b)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	box.add_child(row)
	speed_label = Label.new()
	speed_label.add_theme_font_size_override("font_size", 12)
	row.add_child(speed_label)
	for sp in [1, 3, 10]:
		_dbg_btn(row, "×%d" % sp, func(): main.send("debug", ["speed", sp]))
	_dbg_btn(row, "跳到月末", func(): main.send("debug", ["moon", 0]))
	_dbg_btn(row, "工作/核验立刻完成", func(): main.send("debug", ["finish", 0]))
	_dbg_btn(row, "删除说明面板里的卡", _debug_kill)


func _dbg_btn(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(cb)
	parent.add_child(b)


func _debug_kill() -> void:
	if not focus.is_empty() and card_data.has(focus.cid):
		main.send("debug", ["kill", focus.cid])


## 操作说明只列已经学过的：引导做到哪一步，就多出哪一条。
func _help() -> String:
	var lines: Array = []
	var tut: Dictionary = snap.get("tut", {})
	for i in Defs.TUTORIAL.size():
		if (tut.is_empty() or i <= tut.i) and Defs.TUTORIAL[i].has("teach"):
			lines.append(Defs.TUTORIAL[i].teach)
	if tut.is_empty():
		lines.append_array(Defs.HELP_AFTER)
	lines.append(Defs.HELP_ALWAYS)
	return "\n".join(lines)


func _toggle_help() -> void:
	help_text.visible = not help_text.visible
	help_btn.text = ("▾ 操作说明（H 收起）" if help_text.visible else "▸ 操作说明（H 展开）")


func _info(type: String) -> Dictionary:
	if not info_cache.has(type):
		info_cache[type] = Defs.info(type)
	return info_cache[type]


## 引导期间左边只显示引导：做完的步骤打勾，当前一步写明要做什么。
func _tutorial_bb(tut: Dictionary) -> String:
	var n: int = Defs.TUTORIAL.size()
	var i: int = mini(tut.i, n - 1)
	var out := "[color=#9aa]序章 · 引导 %d / %d[/color]" % [i + 1, n]
	for k in i:
		out += "\n[color=#6f9f7c]√ %s[/color]" % Defs.TUTORIAL[k].title
	var st: Dictionary = Defs.TUTORIAL[i]
	out += "\n\n[color=#ffe08a][font_size=17]▸ %s[/font_size][/color]" % st.title
	if st.story != "":
		out += "\n[color=#a9b4c4]%s[/color]" % st.story
	out += "\n" + st.text
	return out


func _tasks_bb() -> String:
	var tut: Dictionary = snap.get("tut", {})
	if not tut.is_empty():
		return _tutorial_bb(tut)
	var out := "[color=#9aa]%s[/color]" % snap.stats
	var goals: Array = snap.goals.duplicate()
	goals.sort_custom(func(a, b): return Defs.EVENTS.has(a[0]) and not Defs.EVENTS.has(b[0]))
	for gl in goals:
		var t: String = gl[0]
		out += "\n\n[color=#ffe08a][font_size=15]%s[/font_size][/color]" % Defs.CARDS[t].name
		if Defs.EVENTS.has(t):
			var ev: Dictionary = Defs.EVENTS[t]
			out += "  [color=#9aa]%s[/color]\n%s" % [gl[1], ev.text]
			var k := 1
			for st in ev.get("steps", []):
				out += "\n[color=#b8c0c0] %d  %s[/color]" % [k, st]
				k += 1
		else:
			out += "  [color=#9aa]随时可做[/color]\n" + _info(t).use[0]
	return out


func _detail_bb() -> String:
	if focus.is_empty():
		return "[color=#9aa]把鼠标停在一张卡上，这里会写它怎么用、从哪来。[/color]"
	var t: String = focus.type
	var def: Dictionary = Defs.CARDS[t]
	var col: Color = Defs.color(t).lightened(0.35)
	var out := "[font_size=18][color=#%s]%s[/color][/font_size]  [color=#9aa]%s[/color]" % [
		col.to_html(false), def.name, Defs.KIND_NAMES[def.kind]]
	out += "\n[color=#b8c0c0]%s[/color]" % Defs.KIND_HELP[def.kind]
	if card_data.has(focus.cid):
		var c: Array = card_data[focus.cid][0]
		var note: String = c[5]
		if note != "":
			out += "\n" + note.replace("\n", " · ")
		if not c[4].is_empty():
			var names: Array = []
			for it in c[4]:
				names.append(Defs.CARDS[it].name)
			out += "\n[color=#ffe08a]已配置[/color] " + "、".join(names)
		var why: String = card_data[focus.cid][1]
		if why != "":
			out += "\n[color=#ffb04d]这一摞现在：%s[/color]" % why
	var info := _info(t)
	if not info.use.is_empty():
		out += "\n\n[color=#ffe08a]怎么用[/color]"
		for l in info.use:
			out += "\n· " + l
	if not info.src.is_empty():
		out += "\n\n[color=#ffe08a]从哪来[/color]"
		for l in info.src:
			out += "\n· " + l
		if Defs.unique(t):
			out += "\n[color=#ffb04d]整局只会得到这一次[/color]"
	return out


func _update_hud() -> void:
	if snap.is_empty():
		return
	var in_tut: bool = not snap.get("tut", {}).is_empty()
	moon_label.text = "序章" if in_tut else "第 %d 月" % snap.moon
	moon_bar.visible = not in_tut
	skip_btn.visible = in_tut
	var ht := _help()
	if help_text.text != ht:
		help_text.text = ht
	moon_bar.value = snap.mt
	pause_btn.text = "继续" if snap.paused else "暂停"
	speed_label.text = "时间 ×%d" % int(snap.ts)
	# 引导期间左边已经写明要做什么，日志只留最近两条，少挡桌面
	log_label.text = "\n".join(snap.log.slice(-2) if in_tut else snap.log)
	var tb := _tasks_bb()
	if task_text.text != tb:
		task_text.text = tb
	var db := _detail_bb()
	if detail_text.text != db:
		detail_text.text = db
	result_box.visible = snap.result != ""
	if snap.result == "won":
		result_label.text = "通关！用时 %d 秒" % int(snap.t)
	elif snap.result == "lost":
		result_label.text = "失败：事务所已无人可用\n撑到第 %d 月" % snap.moon


# ---------------------------------------------------------------- 每帧

func _process(delta: float) -> void:
	clock += delta
	_update_hud()
	if snap.is_empty():
		return
	var wp := _mouse_world()

	# 一次性效果（先处理，卡包飞出的卡要从卡包的位置出发）
	var fly_from := {}
	for f in snap.fx:
		if f[0] > fx_seen:
			if fx_seen >= 0:
				if f[1] == "fly":
					fly_from[f[3]] = f[2]
				else:
					anims.append({"kind": f[1], "a": f[2], "b": f[3], "type": f[4], "t": 0.0})
			fx_seen = f[0]
	if fx_seen < 0:
		fx_seen = 0
	for a in anims:
		a.t += delta
	anims = anims.filter(func(a): return a.t < 0.35)

	var seen := {}
	for s in snap.stacks:
		var target := Vector2(s.x, s.y)
		var sid: int = s.i
		seen[sid] = true
		if not disp.has(sid):
			disp[sid] = target
			if fly_from.has(target):
				disp[sid] = fly_from[target]
				flying[sid] = true
		else:
			disp[sid] = disp[sid].lerp(target, minf(1.0, delta * (7.0 if flying.has(sid) else 25.0)))
			if flying.has(sid) and disp[sid].distance_to(target) < 2.0:
				flying.erase(sid)
	for sid in disp.keys():
		if not seen.has(sid):
			disp.erase(sid)
			flying.erase(sid)
	card_at.clear()
	card_type.clear()
	card_data.clear()
	for s in snap.stacks:
		var p := _pos(s)
		for i in s.c.size():
			card_at[s.c[i][0]] = p + Vector2(0, i * Defs.STRIP)
			card_type[s.c[i][0]] = s.c[i][1]
			card_data[s.c[i][0]] = [s.c[i], s.w]
	if not sel.is_empty():
		sel.sids = sel.sids.filter(func(sid): return seen.has(sid))

	# 说明面板跟着鼠标下的卡走；鼠标移开后保留最后一张
	if g.is_empty():
		var hit := _hit(wp)
		if not hit.is_empty() and (focus.is_empty() or focus.cid != hit.cid):
			focus = {"cid": hit.cid, "type": hit.type}
			focus_rel = _info(hit.type).rel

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


func _linkable(type: String) -> bool:
	return Defs.linkable(type)


func _on_board(card_pos: Vector2) -> bool:
	var c := card_pos + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5
	for id in snap.boards:
		if snap.boards[id].has_point(c):
			return true
	return false


func _has_pin(_cid: int, type: String, card_pos: Vector2) -> bool:
	return _linkable(type) and _on_board(card_pos)


func _badge_rect(card_pos: Vector2, k: int) -> Rect2:
	return Rect2(card_pos.x + 3 + k * (BADGE + 1), card_pos.y + Defs.CARD_H - BADGE - 3, BADGE, BADGE)


func _stack_rect(s: Dictionary) -> Rect2:
	return Rect2(_pos(s), Vector2(Defs.CARD_W, Defs.CARD_H + Defs.STRIP * (s.c.size() - 1)))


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
			debug_box.visible = not debug_box.visible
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
			if ((_center(l[1]) + _center(l[2])) * 0.5).distance_to(wp) <= 10.0:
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
		if hit.last:
			for k in hit.inside.size():
				if _badge_rect(cp, k).has_point(wp):
					main.send("eject", [hit.cid, k])
					sel = {}
					g = {"kind": "drag", "off": wp - cp, "origin": cp, "group": []}
					return
		if Defs.is_pack(hit.type):
			g = {"kind": "pack", "hit": hit, "press": wp}
			return
		_start_drag(hit, wp)
		return
	# 案情板右上角的关闭钮
	for id in snap.boards:
		var r: Rect2 = snap.boards[id]
		if Rect2(r.end.x - 24, r.position.y + 4, 20, 20).has_point(wp):
			main.send("unboard", id)
			return
	sel = {}
	g = {"kind": "region", "a": wp}


func _menu_pick(what: String) -> void:
	if what == "board":
		var r: Rect2 = sel.rect
		r.size = Vector2(maxf(r.size.x, Defs.BOARD_MIN.x), maxf(r.size.y, Defs.BOARD_MIN.y))
		main.send("board", r)
	sel = {}


func _release() -> void:
	if g.is_empty():
		return
	var wp := _mouse_world()
	match g.kind:
		"drag":
			main.send("move", wp - g.off)
			if g.group.is_empty():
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
			var hit := _hit(wp)
			if not hit.is_empty() and hit.cid != g.a:
				main.send("link", [g.a, hit.cid])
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

func _text(pos: Vector2, width: float, text: String, size: int, color: Color) -> void:
	draw_string(main.font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Defs.TABLE_SIZE), Color(0.13, 0.16, 0.15))
	draw_rect(Rect2(Vector2.ZERO, Defs.TABLE_SIZE), Color(0.3, 0.34, 0.32), false, 4.0)
	if snap.is_empty():
		return
	if snap.get("shop", true):   # 黑市和购买区在引导结束后才出现
		_zone(Defs.SELL_RECT, "黑市", "血清、装备可脱手", Color(0.5, 0.42, 0.2))
		for k in Defs.PACK_ZONES:
			_zone(Defs.PACK_ZONES[k], Defs.CARDS[k].name, "%d 现金" % Defs.PACKS[k].cost, Color(0.26, 0.34, 0.48))
	var wp := _mouse_world()
	var me: int = main.my_id()

	for id in snap.boards:
		var r: Rect2 = snap.boards[id]
		draw_rect(r, Color(0.45, 0.33, 0.22, 0.75))
		draw_rect(r, Color(0.25, 0.17, 0.10), false, 6.0)
		draw_string(main.font, r.position + Vector2(12, 24), "案情板", HORIZONTAL_ALIGNMENT_LEFT, -1, 16,
			Color(1, 1, 1, 0.6))
		var x := Rect2(r.end.x - 24, r.position.y + 4, 20, 20)
		draw_rect(x, Color(0.25, 0.17, 0.10))
		_text(x.position + Vector2(0, 16), 20, "×", 16, Color(1, 1, 1, 0.8))

	for s in _ordered():
		_draw_stack(s)

	# 毛线
	for l in snap.links:
		if not (card_at.has(l[1]) and card_at.has(l[2])):
			continue
		var a: Vector2 = card_at[l[1]] + PIN_OFF
		var b: Vector2 = card_at[l[2]] + PIN_OFF
		var lc: Color = LINK_COLORS[l[4]]
		draw_line(a, b, lc, 3.0)
		if l[4] == "run":
			draw_line(a, a.lerp(b, clampf(l[3], 0.0, 1.0)), Color(1.0, 0.85, 0.3), 3.0)
		draw_circle(a, PIN_R, Color(0.85, 0.15, 0.15))
		draw_circle(b, PIN_R, Color(0.85, 0.15, 0.15))
		# 结画在两张卡中心的连线中点上：把成员拖到这里就是核验
		var knot: Vector2 = (_center(l[1]) + _center(l[2])) * 0.5
		draw_line((a + b) * 0.5, knot, lc, 2.0)
		draw_circle(knot, 9.0, lc)
		draw_arc(knot, 9.0, 0.0, TAU, 20, Color(0.95, 0.9, 0.85), 2.0)
		var tag: String = l[5] + LINK_TAGS[l[4]]
		draw_string(main.font, knot + Vector2(-60, -14), tag, HORIZONTAL_ALIGNMENT_CENTER, 120, 14,
			Color(1, 1, 1, 0.95))
	if not g.is_empty() and g.kind == "yarn" and card_at.has(g.a):
		draw_line(card_at[g.a] + PIN_OFF, wp, Color(0.9, 0.2, 0.2), 3.0)

	# 弹球
	for i in snap.balls.size():
		var b: Array = snap.balls[i]
		var p := Vector2(b[0], b[1])
		if b[3] == me and not g.is_empty() and g.kind == "ball" and g.id == i:
			p = wp - g.off
		draw_circle(p, BALL_R, Color(0.92, 0.92, 0.88))
		var ring := Color(0.05, 0.05, 0.08)
		if b[3] != 0:
			ring = main.peer_color(b[3])
		elif b[4] != 0:
			ring = main.peer_color(b[4])
		draw_arc(p, BALL_R, 0.0, TAU, 32, ring, 3.0 if (b[3] != 0 or b[4] != 0) else 1.5)
		if not b[2] and b[3] == 0:
			draw_circle(p + HANDLE_OFF, HANDLE_R, Color(0.6, 0.75, 0.95))
			draw_arc(p + HANDLE_OFF, HANDLE_R, 0.0, TAU, 20, Color(0.1, 0.1, 0.1), 1.5)
		if not g.is_empty() and g.kind == "aim" and g.id == i:
			var pull: Vector2 = g.press - wp
			var d := pull.length()
			if d > Defs.SLING_DEADZONE:
				var u := clampf((d - Defs.SLING_DEADZONE) / Defs.SLING_DRAG_RANGE, 0.0, 1.0)
				draw_line(p, p + pull / d * (40.0 + 160.0 * u), Color(1, 1, 0.6), 3.0)
				draw_rect(Rect2(p + Vector2(-30, -BALL_R - 22), Vector2(60, 7)), Color(0, 0, 0, 0.6))
				draw_rect(Rect2(p + Vector2(-30, -BALL_R - 22), Vector2(60 * u, 7)), Color(1.0, 0.8, 0.2))

	# 框选：拖动中的框
	var box_col := Color(0.55, 0.8, 1.0)
	if not g.is_empty() and g.kind == "region":
		var r := Rect2(g.a, wp - g.a).abs()
		draw_rect(r, Color(box_col.r, box_col.g, box_col.b, 0.12))
		draw_rect(r, box_col, false, 2.0)
	# 框选：选好之后的框和菜单
	if not sel.is_empty():
		var dragging: bool = not g.is_empty() and g.kind == "drag"
		if not dragging:
			draw_rect(sel.rect, Color(box_col.r, box_col.g, box_col.b, 0.07))
			draw_rect(sel.rect, Color(box_col.r, box_col.g, box_col.b, 0.8), false, 2.0)
			draw_string(main.font, sel.rect.position + Vector2(4, -6), "已选 %d 摞，拖其中一摞可一起搬走" % sel.sids.size()
				if sel.sids.size() > 1 else "已框选", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, box_col)
			for k in SEL_MENU.size():
				var mr := _menu_rect(k)
				var hot: bool = mr.has_point(wp)
				draw_rect(mr, Color(0.2, 0.34, 0.48) if hot else Color(0.1, 0.13, 0.16, 0.95))
				draw_rect(mr, box_col, false, 1.5)
				_text(mr.position + Vector2(0, 20), MENU_ITEM.x, SEL_MENU[k][1], 14, Color.WHITE)

	_draw_guide(wp)

	# 一次性效果
	for a in anims:
		var k: float = a.t / 0.35
		if a.kind == "absorb":
			var size := Vector2(Defs.CARD_W, Defs.CARD_H) * (1.0 - 0.8 * k)
			var c: Color = Defs.color(a.type)
			draw_rect(Rect2(a.a.lerp(a.b + Vector2(4, Defs.CARD_H - BADGE - 4), k), size), Color(c.r, c.g, c.b, 1.0 - k * 0.5))
		elif a.kind == "hit":
			draw_arc(a.a, 6.0 + 26.0 * k, 0.0, TAU, 24, Color(1, 1, 1, 1.0 - k), 2.0)
		elif a.kind == "link":
			draw_arc(a.a, 10.0 + 50.0 * k, 0.0, TAU, 32, Color(1.0, 0.8, 0.3, 1.0 - k), 3.0)

	for id in snap.cur:
		if id != me:
			var c: Vector2 = snap.cur[id]
			draw_circle(c, 7.0, main.peer_color(id))
			draw_arc(c, 7.0, 0.0, TAU, 20, Color.WHITE, 1.5)


# ---------------------------------------------------------------- 桌面引导

## 把快照里的指引画在桌面上：要拖的卡亮框，目标亮框，中间一条流动的虚线和箭头。
## 指什么由主机决定（snap.tut.pts），这里只管画。
func _draw_guide(wp: Vector2) -> void:
	var tut: Dictionary = snap.get("tut", {})
	if tut.is_empty():
		return
	var pulse := 0.5 + 0.5 * sin(clock * 5.0)
	var size := Vector2(Defs.CARD_W, Defs.CARD_H)
	var dragging: bool = not g.is_empty() and (g.kind == "drag" or g.kind == "yarn")
	for pt in tut.pts:
		if pt.m == "region":
			if not g.is_empty() and g.kind == "region":
				continue
			if not sel.is_empty():
				# 框已经拉好：指向菜单里的「建案情板」
				var mr := _menu_rect(0)
				draw_rect(mr.grow(4.0 + 3.0 * pulse), GUIDE, false, 3.0)
				_guide_label(mr.position + Vector2(mr.size.x * 0.5, mr.size.y + 26.0), "点这里")
				continue
			var r: Rect2 = pt.r
			draw_rect(r, Color(GUIDE.r, GUIDE.g, GUIDE.b, 0.05 + 0.04 * pulse))
			for e in [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
					[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]:
				draw_dashed_line(e[0], e[1], GUIDE, 2.0, 12.0)
			_guide_flow(r.position + Vector2(20, 20), r.end - Vector2(20, 20))
			_guide_label(r.position + Vector2(r.size.x * 0.5, -10.0), pt.t)
			continue
		if not card_at.has(pt.a):
			continue
		var from: Vector2 = card_at[pt.a] + (PIN_OFF if pt.m == "pin" else size * 0.5)
		var to: Vector2
		if pt.b != 0:
			if not card_at.has(pt.b):
				continue
			to = card_at[pt.b] + size * 0.5
			draw_rect(Rect2(card_at[pt.b], size).grow(5.0 + 3.0 * pulse), GUIDE, false, 3.0)
		else:
			to = pt.p
			draw_arc(to, 16.0 + 5.0 * pulse, 0.0, TAU, 28, GUIDE, 3.0)
		_guide_label(to + Vector2(0, -size.y * 0.5 - 14.0) if pt.b != 0 else to + Vector2(0, -30.0), pt.t)
		if dragging:
			continue   # 已经拿起来了：只留目标
		if pt.m == "pin":
			draw_arc(from, PIN_R + 5.0 + 3.0 * pulse, 0.0, TAU, 20, GUIDE, 3.0)
		else:
			draw_rect(Rect2(card_at[pt.a], size).grow(4.0 + 3.0 * pulse), Color(1, 1, 1, 0.9), false, 3.0)
		_guide_flow(from, to)


## 从 a 流向 b 的虚线、箭头和一个沿线移动的光点
func _guide_flow(a: Vector2, b: Vector2) -> void:
	var d := b - a
	var dist := d.length()
	if dist < 30.0:
		return
	var u := d / dist
	var tip := b - u * 26.0
	draw_dashed_line(a, tip, GUIDE, 3.0, 10.0)
	var side := Vector2(-u.y, u.x)
	draw_colored_polygon(PackedVector2Array([tip + u * 14.0, tip - u * 4.0 + side * 9.0, tip - u * 4.0 - side * 9.0]), GUIDE)
	var k := fmod(clock * 0.7, 1.0)
	draw_circle(a.lerp(tip, k), 7.0, Color(1, 1, 1, 0.95 * (1.0 - k * 0.5)))
	draw_arc(a.lerp(tip, k), 7.0, 0.0, TAU, 16, GUIDE, 2.0)


func _guide_label(center: Vector2, text: String) -> void:
	var w: float = main.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 16.0
	var r := Rect2(center.x - w * 0.5, center.y - 18.0, w, 24.0)
	draw_rect(r, Color(0.04, 0.1, 0.09, 0.92))
	draw_rect(r, GUIDE, false, 1.5)
	draw_string(main.font, r.position + Vector2(8, 17), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)


func _zone(r: Rect2, title: String, sub: String, color: Color) -> void:
	draw_rect(r, color.darkened(0.3))
	draw_rect(r, color.lightened(0.3), false, 3.0)
	_text(r.position + Vector2(0, 58), r.size.x, title, 24, Color.WHITE)
	_text(r.position + Vector2(0, 88), r.size.x, sub, 15, Color(1, 1, 1, 0.75))


func _draw_stack(s: Dictionary) -> void:
	var p := _pos(s)
	var n: int = s.c.size()
	var held: bool = s.h != 0
	var picked: bool = not sel.is_empty() and sel.sids.has(s.i)
	var agents := 0
	var fighting := false
	for c in s.c:
		if Defs.kind(c[1]) == "individual":
			agents += 1
		elif Defs.is_enemy(c[1]):
			fighting = true
	fighting = fighting and agents > 0
	if held:
		draw_rect(Rect2(p + Vector2(6, 8), Vector2(Defs.CARD_W, Defs.CARD_H + Defs.STRIP * (n - 1))),
			Color(0, 0, 0, 0.35))
	for i in n:
		var c: Array = s.c[i]
		var def: Dictionary = Defs.CARDS[c[1]]
		var col: Color = Defs.color(c[1])
		var r := Rect2(p + Vector2(0, i * Defs.STRIP), Vector2(Defs.CARD_W, Defs.CARD_H))
		draw_rect(r, col)
		draw_rect(Rect2(r.position, Vector2(Defs.CARD_W, Defs.STRIP)), col.darkened(0.3))
		var border: Color = main.peer_color(s.h) if held else Color(0.08, 0.08, 0.1)
		if fighting:
			border = Color(1.0, 0.3, 0.2)
		draw_rect(r, border, false, 3.0 if (held or fighting) else 1.5)
		_text(r.position + Vector2(0, 17), Defs.CARD_W, def.name, 14, Color.WHITE)
		var ink := Color(1, 1, 1, 0.9) if col.get_luminance() < 0.3 else Color(0, 0, 0, 0.82)
		_text(r.position + Vector2(0, 38), Defs.CARD_W, Defs.KIND_NAMES[def.kind], 11, Color(ink.r, ink.g, ink.b, 0.6))
		var line := 0
		for part in c[5].split("\n"):
			_text(r.position + Vector2(0, 56 + line * 15), Defs.CARD_W, part, 12, ink)
			line += 1
		# 配置在体内的卡：底部的小方块
		for k in c[4].size():
			var br := _badge_rect(r.position, k)
			draw_rect(br, Defs.color(c[4][k]))
			draw_rect(br, Color(0.1, 0.1, 0.1), false, 1.0)
			_text(br.position + Vector2(0, 11), BADGE, Defs.CARDS[c[4][k]].name.substr(0, 1), 10, Color.WHITE)
		# 说明面板正在看的卡（白边）和与它有关的卡（黄边）；只描露出来的部分
		var shown := Rect2(r.position, Vector2(Defs.CARD_W, Defs.CARD_H if i == n - 1 else Defs.STRIP))
		if not focus.is_empty() and not held:
			if c[0] == focus.cid:
				draw_rect(shown.grow(2.0), Color(1, 1, 1, 0.95), false, 2.0)
			elif focus_rel.has(c[1]):
				draw_rect(shown.grow(2.0), Color(1.0, 0.85, 0.25, 0.95), false, 2.5)
		# 图钉
		if _has_pin(c[0], c[1], r.position) and not held:
			draw_circle(r.position + PIN_OFF, PIN_R, Color(0.85, 0.15, 0.15))
			draw_circle(r.position + PIN_OFF, 2.5, Color(1, 0.8, 0.8))
	if picked:
		draw_rect(_stack_rect(s).grow(5.0), Color(0.55, 0.8, 1.0), false, 2.0)
	if s.w != "" and not held:
		draw_string(main.font, p + Vector2(-40, -6), s.w, HORIZONTAL_ALIGNMENT_CENTER, Defs.CARD_W + 80, 13,
			Color(1.0, 0.7, 0.3))
	if s.p >= 0.0 and not held:
		var bar := Rect2(p.x, p.y - 12, Defs.CARD_W, 8)
		draw_rect(bar, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bar.position, Vector2(Defs.CARD_W * clampf(s.p, 0.0, 1.0), 8)), Color(0.5, 0.95, 0.5))
