extends Node2D
## 弹射测试场景：与经营循环无关，只验证手感。
## 主机用 Godot 自带物理模拟，客户端只画快照。
## 拖圆本体=移动（静止时），拖圆下方的小把手向后拉、松开=发射。

const Defs = preload("res://data/defs.gd")
const UI = preload("res://ui/ui.gd")
const W = preload("res://ui/widgets.gd")
const BallSound = preload("res://game/ball_sound.gd")
const R := Defs.SLING_RADIUS
const HANDLE_OFFSET := Vector2(0, 36)
const HANDLE_R := 10.0

var main: Node
var snap := {}
var circles: Array = []     # 仅主机：{body, shape, holder, aimer, origin, moving, slow}
var cursors := {}
var act := {}               # 本地手势：{kind: "grab"/"aim", id, off, press}
var move_acc := 0.0
var cur_acc := 0.0
var balls := BallSound.new()
var clock := 0.0


var mouse_screen := Vector2.ZERO


## 用事件里的屏幕坐标换算，不读系统光标（这样合成输入也能测）。
func _mouse_world() -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * mouse_screen


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse_screen = event.position


func _ready() -> void:
	var cam := Camera2D.new()
	cam.position = Defs.SLING_TABLE * 0.5 - Vector2(0, 22)
	cam.zoom = Vector2(1.16, 1.16)
	add_child(cam)
	cam.make_current()
	if main.is_host():
		_build_world()
	var hud := CanvasLayer.new()
	add_child(hud)
	var tip := W.Tile.new()
	tip.position = Vector2(UI.EDGE, UI.EDGE)
	tip.body.add_child(W.Txt.new("弹射测试", UI.F_TITLE, true))
	tip.body.add_child(W.Txt.new("拖圆本体，移动它。", UI.F_BODY))
	tip.body.add_child(W.Txt.new("拖圆下方的把手向后拉，松开发射。", UI.F_BODY))
	hud.add_child(tip)
	tip.reveal()
	main.add_tools([W.Btn.new("重置桌面", func(): main.send("reset"))])


# ---------------------------------------------------------------- 主机：物理世界

func _material() -> PhysicsMaterial:
	# Godot 把接触双方的 bounce 相加，所以每个物体各取一半
	var m := PhysicsMaterial.new()
	m.bounce = Defs.SLING_BOUNCE * 0.5
	m.friction = 0.0
	return m


func _static_rect(r: Rect2) -> void:
	var b := StaticBody2D.new()
	b.position = r.get_center()
	b.physics_material_override = _material()
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = r.size
	cs.shape = sh
	b.add_child(cs)
	add_child(b)


func _build_world() -> void:
	var t: Vector2 = Defs.SLING_TABLE
	var w := 200.0
	_static_rect(Rect2(-w, -w, t.x + 2 * w, w))
	_static_rect(Rect2(-w, t.y, t.x + 2 * w, w))
	_static_rect(Rect2(-w, -w, w, t.y + 2 * w))
	_static_rect(Rect2(t.x, -w, w, t.y + 2 * w))
	for r in Defs.SLING_RECTS:
		_static_rect(r)
	for p in Defs.SLING_CIRCLES:
		var b := RigidBody2D.new()
		b.position = p
		b.gravity_scale = 0.0
		b.lock_rotation = true
		b.can_sleep = false
		b.continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
		b.linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
		b.linear_damp = 0.0
		b.physics_material_override = _material()
		var cs := CollisionShape2D.new()
		var sh := CircleShape2D.new()
		sh.radius = R
		cs.shape = sh
		b.add_child(cs)
		add_child(b)
		circles.append({"body": b, "shape": cs, "holder": 0, "aimer": 0, "origin": p,
			"moving": false, "slow": 0})


func _physics_process(delta: float) -> void:
	if not main.is_host():
		return
	for c in circles:
		if c.holder != 0:
			continue
		var b: RigidBody2D = c.body
		var v := b.linear_velocity
		var sp := v.length()
		if sp < 1.0:
			if sp > 0.0:
				b.linear_velocity = Vector2.ZERO
			c.moving = false
			c.slow = 0
			continue
		c.moving = true
		c.aimer = 0   # 瞄准中被撞动：取消瞄准
		v = v.limit_length(Defs.SLING_SPEED_CAP).move_toward(Vector2.ZERO, Defs.SLING_DECEL * delta)
		if v.length() < Defs.SLING_STOP_SPEED:
			c.slow += 1
			if c.slow >= Defs.SLING_STOP_TICKS:
				v = Vector2.ZERO
				c.moving = false
				c.slow = 0
		else:
			c.slow = 0
		b.linear_velocity = v


func host_tick(_dt: float) -> void:
	pass


func host_snapshot() -> Dictionary:
	var arr: Array = []
	for c in circles:
		var p: Vector2 = c.body.position
		arr.append([p.x, p.y, c.moving, c.holder, c.aimer])
	return {"scene": "sling", "c": arr, "cur": cursors.duplicate()}


func apply_snapshot(d: Dictionary) -> void:
	snap = d


func _release(peer: int) -> void:
	for c in circles:
		if c.aimer == peer:
			c.aimer = 0
		if c.holder == peer:
			_put_down(c)


func _legal(c: Dictionary, p: Vector2) -> bool:
	var t: Vector2 = Defs.SLING_TABLE
	if p.x < R or p.y < R or p.x > t.x - R or p.y > t.y - R:
		return false
	for r in Defs.SLING_RECTS:
		var q := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
		if q.distance_to(p) < R + 0.5:
			return false
	for o in circles:
		if o != c and o.holder == 0 and o.body.position.distance_to(p) < 2 * R + 0.5:
			return false
	return true


func _put_down(c: Dictionary) -> void:
	c.holder = 0
	var b: RigidBody2D = c.body
	if not _legal(c, b.position):
		b.position = c.origin
	b.linear_velocity = Vector2.ZERO
	b.freeze = false
	c.shape.set_deferred("disabled", false)


func host_intent(peer: int, kind: String, arg: Variant) -> void:
	match kind:
		"grab":
			var c := _circle(arg)
			if c.is_empty() or c.moving:
				return
			_release(peer)
			if c.holder == 0:
				c.origin = c.body.position
			c.holder = peer      # 覆盖旧持有者 = 抢夺
			c.aimer = 0
			c.body.freeze = true
			c.shape.set_deferred("disabled", true)
		"move":
			if arg is Vector2:
				for c in circles:
					if c.holder == peer:
						c.body.position = arg.clamp(Vector2(R, R), Defs.SLING_TABLE - Vector2(R, R))
		"drop":
			for c in circles:
				if c.holder == peer:
					_put_down(c)
		"aim":
			var c := _circle(arg)
			if c.is_empty() or c.moving or c.holder != 0:
				return
			_release(peer)
			c.aimer = peer       # 覆盖旧瞄准者 = 抢夺
		"launch":
			if not (arg is Array and arg.size() == 2 and arg[1] is Vector2):
				return
			var c := _circle(arg[0])
			if c.is_empty() or c.aimer != peer or c.moving:
				return
			c.aimer = 0
			var pull: Vector2 = arg[1]
			var d := pull.length()
			if d <= Defs.SLING_DEADZONE:
				return
			var u := clampf((d - Defs.SLING_DEADZONE) / Defs.SLING_DRAG_RANGE, 0.0, 1.0)
			c.body.linear_velocity = pull / d * (Defs.SLING_SPEED_MIN + Defs.SLING_SPEED_RANGE * u)
			c.moving = true
			c.slow = 0
		"reset":
			for i in circles.size():
				var c: Dictionary = circles[i]
				c.holder = 0
				c.aimer = 0
				c.moving = false
				c.body.linear_velocity = Vector2.ZERO
				c.body.position = Defs.SLING_CIRCLES[i]
				c.body.freeze = false
				c.shape.set_deferred("disabled", false)
		"cursor":
			if arg is Vector2:
				cursors[peer] = arg
		"leave":
			_release(peer)
			cursors.erase(peer)


func _circle(idx: Variant) -> Dictionary:
	if typeof(idx) != TYPE_INT or idx < 0 or idx >= circles.size():
		return {}
	return circles[idx]


# ---------------------------------------------------------------- 输入

func _unhandled_input(event: InputEvent) -> void:
	if snap.is_empty():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var wp := _mouse_world()
		if event.pressed:
			for i in snap.c.size():
				var c: Array = snap.c[i]
				var p := Vector2(c[0], c[1])
				if c[2]:
					continue
				if (p + HANDLE_OFFSET).distance_to(wp) <= HANDLE_R + 4.0:
					act = {"kind": "aim", "id": i, "press": wp}
					main.send("aim", i)
					return
				if p.distance_to(wp) <= R:
					act = {"kind": "grab", "id": i, "off": wp - p}
					main.send("grab", i)
					return
		elif not act.is_empty():
			if act.kind == "aim":
				main.send("launch", [act.id, act.press - wp])
			else:
				main.send("move", wp - act.off)
				main.send("drop")
			act = {}


func _process(delta: float) -> void:
	clock += delta
	if not snap.is_empty():
		balls.hear(snap.c, clock)
	var wp := _mouse_world()
	if not act.is_empty() and act.kind == "grab":
		move_acc += delta
		if move_acc >= 1.0 / 30.0:
			move_acc = 0.0
			main.send("move", wp - act.off)
	cur_acc += delta
	if cur_acc >= 1.0 / 15.0:
		cur_acc = 0.0
		main.send("cursor", wp)
	queue_redraw()


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Defs.SLING_TABLE), UI.PAGE)
	for r in Defs.SLING_RECTS:
		UI.fill(self, r, UI.WHITE)
		UI.write(self, r.position + Vector2(8, 22), "固定卡", UI.F_HEAD, true, UI.BLACK)
	if snap.is_empty():
		return
	var wp := _mouse_world()
	var me: int = main.my_id()
	for i in snap.c.size():
		var c: Array = snap.c[i]
		var p := Vector2(c[0], c[1])
		if c[3] == me and not act.is_empty() and act.kind == "grab" and act.id == i:
			p = wp - act.off
		var user: int = c[3] if c[3] != 0 else c[4]
		if user != 0:      # 有人拿着或瞄着：外面多一圈他的颜色
			draw_circle(p, R + 6.0, main.peer_color(user), true, -1.0, true)
			draw_circle(p, R + 3.0, UI.PAGE, true, -1.0, true)
		draw_circle(p, R, UI.WHITE, true, -1.0, true)
		if i > 0:
			draw_circle(p, R - 3.0, UI.PAGE, true, -1.0, true)
		if not c[2] and c[3] == 0:
			draw_circle(p + HANDLE_OFFSET, HANDLE_R, UI.BLACK, true, -1.0, true)
			draw_circle(p + HANDLE_OFFSET, HANDLE_R - 3.0, UI.YELLOW, true, -1.0, true)
		if not act.is_empty() and act.kind == "aim" and act.id == i and c[4] == me:
			var pull: Vector2 = act.press - wp
			var d := pull.length()
			if d > Defs.SLING_DEADZONE:
				# 线越长，力越大
				var u := clampf((d - Defs.SLING_DEADZONE) / Defs.SLING_DRAG_RANGE, 0.0, 1.0)
				var tip := p + pull / d * (40.0 + 160.0 * u)
				draw_line(p, tip, UI.BLACK, 6.0, true)
				draw_line(p, tip, UI.YELLOW, 3.0, true)
	for id in snap.cur:
		if id != me:
			draw_circle(snap.cur[id], 8.0, UI.BLACK, true, -1.0, true)
			draw_circle(snap.cur[id], 5.0, main.peer_color(id), true, -1.0, true)
