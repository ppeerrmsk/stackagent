extends RefCounted
## 界面控件：一段字、一块面板、一个按钮。样子和动效都按 docs/design/ui-guidelines.md。

const UI = preload("res://ui/ui.gd")
const Snd = preload("res://ui/snd.gd")


## 一段字。wrap = 0 是单行；大于 0 就在这个宽度里换行。每一行的第一笔都对齐左边线。
class Txt extends Control:
	var text := "":
		set(v):
			if v != text:
				text = v
				_shape()
	var color := UI.WHITE:
		set(v):
			color = v
			queue_redraw()
	var fs := UI.F_BODY
	var bold := false
	var wrap := 0.0
	var lh := 1.5
	var para := TextParagraph.new()

	func _init(t: String, size_: int, bold_ := false, color_ := UI.WHITE, wrap_ := 0.0) -> void:
		fs = size_
		bold = bold_
		color = color_
		wrap = wrap_
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		text = t
		_shape()

	func _shape() -> void:
		para.clear()
		para.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		para.width = wrap if wrap > 0.0 else -1.0
		para.add_string(text, UI.font(bold), fs)
		var n := maxi(1, para.get_line_count())
		custom_minimum_size = Vector2(wrap if wrap > 0.0 else ceilf(para.get_size().x), ceilf((n - 1) * lh * fs + fs))
		queue_redraw()

	func _draw() -> void:
		var ts := TextServerManager.get_primary_interface()
		for i in para.get_line_count():
			var rid := para.get_line_rid(i)
			ts.shaped_text_draw(rid, get_canvas_item(), Vector2(-UI.glyph_left(rid), roundf(i * lh * fs + fs * 0.88)), -1, -1, color)

	## 数字变了：滚到新的数，同时闪一下黄。
	func count_to(n: int) -> void:
		var from := int(text)
		if from == n:
			return
		var base := color
		var tw := create_tween()
		tw.tween_method(func(k: float):
			text = str(roundi(lerpf(from, n, UI.ease_out(k))))
			color = UI.YELLOW if k < 1.0 else base, 0.0, 1.0, UI.T_FLASH * 1.5)


## 一块面板：圆角实心色块，里面从上到下排。出现时从左边线拉开，字再逐条通电。
class Tile extends MarginContainer:
	var bg := UI.TILE
	var open := 0.0
	var wipe := 1.0       # 黄色从左往右退走，1 = 已经退完
	var body: VBoxContainer
	var tween: Tween
	var closing := false

	func _init(inner := UI.INNER, gap := UI.GAP, bg_ := UI.TILE) -> void:
		bg = bg_
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for side in ["left", "right", "top", "bottom"]:
			add_theme_constant_override("margin_" + side, int(UI.PAD))
		body = VBoxContainer.new()
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.custom_minimum_size.x = inner
		body.add_theme_constant_override("separation", int(gap))
		add_child(body)

	func _draw() -> void:
		var r := Rect2(0, 0, size.x * open, size.y)
		if open > 0.0:      # 盖在同色的卡上时，留一条桌面底色的缝
			UI.fill(self, r.grow(2.0), UI.PAGE, UI.R_TILE + 2)
		UI.fill(self, r, bg, UI.R_TILE)
		if wipe < 1.0:
			UI.fill(self, Rect2(size.x * wipe, 0, size.x * (1.0 - wipe), size.y), UI.YELLOW, UI.R_TILE)

	func _set_open(k: float) -> void:
		open = UI.ease_out(k)
		queue_redraw()

	func reveal(delay := 0.0) -> void:
		if tween != null:
			tween.kill()
		visible = true
		closing = false
		open = 0.0
		queue_redraw()
		tween = create_tween().set_parallel()
		tween.tween_method(_set_open, 0.0, 1.0, UI.T_IN).set_delay(delay)
		_light(delay + UI.T_IN * 0.4)

	## 面板不动，只把换掉的字重新点亮。
	func refresh() -> void:
		if tween != null:
			tween.kill()
		open = 1.0
		tween = create_tween().set_parallel()
		_light(0.0)
		queue_redraw()

	func _light(delay: float) -> void:
		var i := 0
		for c in body.get_children():
			c.modulate.a = 0.0
			tween.tween_method(func(k: float): c.modulate.a = UI.flicker(k), 0.0, 1.0, UI.T_IN) \
				.set_delay(delay + i * UI.T_STAGGER)
			i += 1

	## 收起比展开快一倍，原路退回左边线。
	func dismiss() -> void:
		closing = true
		if tween != null:
			tween.kill()
		for c in body.get_children():
			c.modulate.a = 0.0
		tween = create_tween()
		tween.tween_method(func(k: float): _set_open(1.0 - k), 0.0, 1.0, UI.T_OUT)
		tween.tween_callback(hide)

	func flash() -> void:
		create_tween().tween_method(func(k: float):
			wipe = UI.ease_out(k)
			queue_redraw(), 0.0, 1.0, UI.T_FLASH)

	## 换内容。动画还没播完就直接到位，免得它去动已经删掉的字。
	func clear() -> void:
		if tween != null and tween.is_running():
			tween.kill()
			open = 1.0
			queue_redraw()
		for c in body.get_children():
			body.remove_child(c)
			c.queue_free()


## 按钮。平时只是一行字；鼠标进来时黄色从左边扫满、字变黑，离开时向右退走。
## tile = true 时是一整块面板：大字是名字，下面一行小字是说明。
class Btn extends BaseButton:
	var text := "":
		set(v):
			text = v
			_measure()
	var note := "":
		set(v):
			note = v
			_measure()
	var primary := false:
		set(v):
			primary = v
			queue_redraw()
	var tile := false
	var fs := UI.F_BODY
	var sweep := 0.0
	var open := 1.0
	var leaving := false
	var tween: Tween

	func _init(t: String, cb: Callable, tile_ := false, note_ := "") -> void:
		tile = tile_
		fs = UI.F_TITLE if tile else UI.F_BODY
		text = t
		note = note_
		focus_mode = Control.FOCUS_NONE
		pressed.connect(cb)
		mouse_entered.connect(_sweep.bind(false))
		mouse_entered.connect(func(): Snd.play("hover"))
		button_down.connect(func(): Snd.play("press"))
		mouse_exited.connect(_sweep.bind(true))
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _measure() -> void:
		if not tile:
			custom_minimum_size = Vector2(ceilf(UI.width(text, fs, true)), fs + 4.0)
		queue_redraw()

	## 整块的按钮和面板一样从左边线拉开。
	func reveal(delay := 0.0) -> void:
		open = 0.0
		queue_redraw()
		create_tween().tween_method(func(k: float):
			open = k
			queue_redraw(), 0.0, 1.0, UI.T_IN * 1.6).set_delay(delay)

	func _sweep(out: bool) -> void:
		if tween != null:
			tween.kill()
		leaving = out
		sweep = 1.0 if out else 0.0
		tween = create_tween()
		tween.tween_method(func(k: float):
			sweep = 1.0 - UI.ease_out(k) if out else UI.ease_out(k)
			queue_redraw(), 0.0, 1.0, UI.T_HOVER)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size) if tile else Rect2(Vector2.ZERO, size).grow_individual(6, 4, 6, 4)
		var radius := UI.R_TILE if tile else UI.R_CHIP
		var hot := UI.WHITE if (primary or button_pressed) else UI.YELLOW
		if primary or tile:
			UI.fill(self, Rect2(r.position, Vector2(r.size.x * UI.ease_out(open * 1.6), r.size.y)), UI.YELLOW if primary else UI.TILE, radius)
		var w := r.size.x * sweep
		UI.fill(self, Rect2(r.position.x + (r.size.x - w if leaving else 0.0), r.position.y, w, r.size.y), hot, radius)
		var ink := UI.BLACK if (primary or sweep > 0.5) else UI.WHITE
		if tile:
			ink.a = UI.flicker((open - 0.3) / 0.7)
			UI.write(self, Vector2(UI.PAD, UI.PAD + fs * 0.88), text, fs, true, ink)
			UI.write(self, Vector2(UI.PAD, UI.PAD + fs + 12.0 + UI.F_BODY * 0.88), note, UI.F_BODY, false, Color(ink, UI.DIM * ink.a))
		else:
			UI.write(self, Vector2(0, 2.0 + fs * 0.88), text, fs, true, ink)


## 记录里的一条：几段字摆在各自的竖线上（时刻、那句话、下面的细节）。
## 指得到卡的那一条，鼠标进来时黄色从左扫满、字变黑，点一下去看那张卡；指不到的只是字。
class Entry extends BaseButton:
	var live := false
	var sweep := 0.0
	var leaving := false
	var tween: Tween
	var inks: Array = []      # [那段字, 平时的颜色]

	func _init(cb := Callable()) -> void:
		focus_mode = Control.FOCUS_NONE
		live = cb.is_valid()
		if not live:
			mouse_filter = Control.MOUSE_FILTER_IGNORE
			return
		pressed.connect(cb)
		mouse_entered.connect(_sweep.bind(false))
		mouse_entered.connect(func(): Snd.play("hover"))
		button_down.connect(func(): Snd.play("press"))
		mouse_exited.connect(_sweep.bind(true))

	## 放一段字，左上角在 at
	func put(t: Txt, at: Vector2) -> void:
		t.position = at
		add_child(t)
		inks.append([t, t.color])
		custom_minimum_size = custom_minimum_size.max(at + t.custom_minimum_size)

	func _sweep(out: bool) -> void:
		if tween != null:
			tween.kill()
		leaving = out
		tween = create_tween()
		tween.tween_method(func(k: float):
			sweep = 1.0 - UI.ease_out(k) if out else UI.ease_out(k)
			for i in inks:
				i[0].color = Color(UI.BLACK, 1.0 if i[1].a >= 1.0 else UI.DIM_LIGHT) if sweep > 0.5 else i[1]
			queue_redraw(), 0.0, 1.0, UI.T_HOVER)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size).grow_individual(6, 4, 6, 4)
		var w := r.size.x * sweep
		UI.fill(self, Rect2(r.position.x + (r.size.x - w if leaving else 0.0), r.position.y, w, r.size.y), UI.YELLOW, UI.R_CHIP)
