extends RefCounted
## 卡牌手感：牌摞、拖放、框选搬动、效果事件、弹球。不含任何玩法规则，规则在 table_state.gd。
## 子类要给的几个函数在下面「子类给的」那一段。

const Defs = preload("res://data/defs.gd")

# 给日志听的（core/journal.gd）。没人听也照常
signal said(msg: String)
signal acting(peer: int, kind: String, arg: Variant)      # 一个意图执行之前
signal acted(peer: int, kind: String, arg: Variant)       # 执行完
signal ticked

var cards := {}    # id -> {type, name, stack, own, obj, ...}
var stacks := {}   # id -> {x, y, holder, cards[], progress}
var next_id := 1
var elapsed := 0.0
var paused := false
var result := ""   # "" / "win" / "lose"
var log: Array = []
var cursors := {}
var rng := RandomNumberGenerator.new()
var links := {}    # id -> 正在查的线 {a: 你的人, b: 那张卡, slot, left}
var balls: Array = []   # {x, y, vx, vy, holder, aimer, moving, slow}
var fx: Array = []      # [id, kind, from, to, type] 给界面播的一次性效果
var fx_id := 0
var phys_acc := 0.0
var time_scale := 1.0  # 调试用的时间倍速
var peers := {}        # 发过意图的玩家
var run := ""          # 这一把在日志里的名字，由日志起。跟着存档走，接着玩就接着写同一份


func say(msg: String) -> void:
	log.append(msg)
	while log.size() > 6:
		log.pop_front()
	said.emit(msg)


func _new_stack(pos: Vector2) -> int:
	var id := next_id
	next_id += 1
	pos = _clamp_pos(pos)      # 卡不出桌子
	stacks[id] = {"x": pos.x, "y": pos.y, "holder": 0, "cards": [], "progress": 0.0}
	return id


func _add_to_stack(cid: int, sid: int) -> void:
	stacks[sid].cards.append(cid)
	cards[cid].stack = sid
	_touch(sid)


func _remove_card(cid: int) -> void:
	var sid: int = cards[cid].stack
	cards.erase(cid)
	for lid in links.keys():
		if links[lid].a == cid or links[lid].b == cid:
			links.erase(lid)
	if not stacks.has(sid):
		return
	stacks[sid].cards.erase(cid)
	if stacks[sid].cards.is_empty():
		stacks.erase(sid)
	else:
		_touch(sid)


## 牌摞内容变化后调用。
func _touch(sid: int) -> void:
	stacks[sid].progress = 0.0


func _stack_rect(s: Dictionary) -> Rect2:
	return Rect2(s.x, s.y, Defs.CARD_W, Defs.CARD_H + Defs.STRIP * (s.cards.size() - 1))


func _clamp_pos(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 0.0, Defs.TABLE_SIZE.x - Defs.CARD_W),
		clampf(p.y, 0.0, Defs.TABLE_SIZE.y - Defs.CARD_H))


## p 处放不放得下一摞 n 张
func _blocked(p: Vector2, n := 1, skip := -1) -> bool:
	var r := Rect2(p, Vector2(Defs.CARD_W, Defs.CARD_H + Defs.STRIP * (n - 1))).grow(6.0)
	for sid in stacks:
		if sid != skip and not stacks[sid].cards.is_empty() and not _hidden(stacks[sid].cards[0]) and r.intersects(_stack_rect(stacks[sid])):
			return true
	return false


func held_by(peer: int) -> int:
	for sid in stacks:
		if stacks[sid].holder == peer:
			return sid
	return -1


## 手上的一摞不管怎么脱手（放下、去拿别的、掉线），都按“放下”算：只有一条路
func release(peer: int) -> void:
	drop(peer)


## 拿起一张卡会连同它下面（牌摞里排在它之后）的所有卡一起拿走；拿最上面一张就是整摞。
## 新的拿取总是成功并覆盖旧持有者（抢夺）。
func take(peer: int, cid: int) -> void:
	release(peer)      # 先把手上的放下：放下可能把卡叠走、用掉，所以之后再看这张卡在哪
	if result != "" or not cards.has(cid) or cards[cid].has("hostage"):      # 被扣着的人拿不动
		return
	var sid: int = cards[cid].stack
	var s: Dictionary = stacks[sid]
	var idx: int = s.cards.find(cid)
	if idx == 0:
		s.holder = peer
		s.progress = 0.0
		s.from = Vector2(s.x, s.y)      # 从哪拿起来的：放不下去就回这里
		return
	var pos := Vector2(s.x, s.y + idx * Defs.STRIP)
	var moved: Array = s.cards.slice(idx)
	var dragged: bool = s.holder != 0
	s.cards.resize(idx)
	s.holder = 0   # 从别人拿着的牌摞里分走一部分，会取消对方的拖动
	_touch(sid)
	if dragged:      # 对方那一摞就地离了手：和放下一样，不压在别的摞正上方
		_settle(sid)
	var nsid := _new_stack(pos)
	for c in moved:
		stacks[nsid].cards.append(c)
		cards[c].stack = nsid
	_touch(nsid)
	stacks[nsid].holder = peer
	stacks[nsid].from = pos


func move(peer: int, pos: Vector2) -> void:
	var sid := held_by(peer)
	if sid == -1:
		return
	var p := _clamp_pos(pos)
	stacks[sid].x = p.x
	stacks[sid].y = p.y


## 框选后一起搬：手里那摞原地放下，其余各摞平移同样的距离。
## 整组只挪位置，不叠放、不买卖、不交付。
func group_drop(peer: int, sids: Array, delta: Vector2) -> void:
	var lead := held_by(peer)      # 一起搬是纯搬动：带头的那一摞不走“放下”的叠放，只松手
	if lead != -1:
		stacks[lead].holder = 0
	for sid in sids:
		if not stacks.has(sid):
			continue
		var s: Dictionary = stacks[sid]
		if s.holder != 0:
			continue
		var p := _clamp_pos(Vector2(s.x, s.y) + delta)
		s.x = p.x
		s.y = p.y
	for sid in sids + [lead]:      # 都搬完了再看：谁也不压在别的摞正上方
		if stacks.has(sid):
			_settle(sid)


## center 压着哪一摞（sid 自己、拿在手里的、收起来的除外）。没有就是 -1
func _under(sid: int, center: Vector2) -> int:
	var best := -1
	var best_d := INF
	for oid in stacks:
		var o: Dictionary = stacks[oid]
		if oid == sid or o.holder != 0 or _hidden(o.cards[0]) or not _stack_rect(o).has_point(center):
			continue
		var d := Vector2(o.x, o.y).distance_to(Vector2(stacks[sid].x, stacks[sid].y))
		if d < best_d:
			best_d = d
			best = oid
	return best


## 把 sid 整摞叠到 target 上，叠满为止；剩下的另放一摞在旁边
func _merge(sid: int, target: int) -> void:
	var s: Dictionary = stacks[sid]
	var room: int = Defs.STACK_MAX - stacks[target].cards.size()
	if s.cards.size() > room:
		var rest := _new_stack(_aside(Vector2(s.x, s.y)))
		for cid in s.cards.slice(room):
			_add_to_stack(cid, rest)
		s.cards.resize(room)
	for cid in s.cards:
		_add_to_stack(cid, target)
	stacks.erase(sid)


func drop(peer: int) -> void:
	var sid := held_by(peer)
	if sid == -1:
		return
	var s: Dictionary = stacks[sid]
	s.holder = 0
	_dropped(sid, _under(sid, Vector2(s.x, s.y) + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5))
	_settle(sid)


## 放下以后的总规矩：没叠成的一摞不压在别的摞正上方。子类说挪到哪
func _settle(_sid: int) -> void:
	pass


func intent(peer: int, kind: String, arg: Variant) -> void:
	acting.emit(peer, kind, arg)
	if kind != "leave" and not peers.has(peer) and peers.size() < 2:
		peers[peer] = true
		if peers.size() > 1:
			_joined()
	match kind:
		"take":
			if typeof(arg) == TYPE_INT:
				take(peer, arg)
		"move":
			if arg is Vector2:
				move(peer, arg)
		"drop":
			drop(peer)
		"gdrop":
			if arg is Array and arg.size() == 2 and arg[0] is Array and arg[1] is Vector2:
				group_drop(peer, arg[0], arg[1])
		"pause":
			paused = not paused
		"restart":
			reset()
		"cursor":
			if arg is Vector2:
				cursors[peer] = arg
		"bgrab", "bmove", "bdrop", "baim", "blaunch":
			_ball_intent(peer, kind, arg)
		"leave":
			release(peer)
			cursors.erase(peer)
			_ball_release(peer)
			_left(peer)
		_:
			_intent(peer, kind, arg)
	acted.emit(peer, kind, arg)


func tick(dt: float) -> void:
	if paused:
		return
	dt *= time_scale
	elapsed += dt
	_step(dt)
	phys_acc += dt
	while phys_acc >= Defs.BALL_STEP:
		phys_acc -= Defs.BALL_STEP
		if not balls.is_empty():
			_ball_step(Defs.BALL_STEP)
	ticked.emit()


# ---------------------------------------------------------------- 子类给的

func reset(_seed_value: int = -1) -> void:
	pass

func _step(_dt: float) -> void:
	pass

func _intent(_peer: int, _kind: String, _arg: Variant) -> void:
	pass

func _joined() -> void:
	pass

## 这名玩家走了
func _left(_peer: int) -> void:
	pass

## 手里那摞刚放下，压着 target（-1 = 没压着）
func _dropped(_sid: int, _target: int) -> void:
	pass

func _hidden(_cid: int) -> bool:
	return false

func _aside(near: Vector2) -> Vector2:
	return near


# ---------------------------------------------------------------- 效果事件

func _fx(kind: String, a: Vector2, b: Vector2, type: String) -> void:
	fx_id += 1
	fx.append([fx_id, kind, a, b, type])
	while fx.size() > 12:
		fx.pop_front()


## 告诉界面这几张卡收进了 at 处的那张卡（"in"），或者从那里出来（"out"）。没报过的卡消失 = 没了。
func _fx_cards(kind: String, cids: Array, at: Vector2) -> void:
	if not cids.is_empty():
		_fx(kind, at, at, ",".join(cids.map(func(id): return str(id))))


func card_pos(cid: int) -> Vector2:
	var s: Dictionary = stacks[cards[cid].stack]
	return Vector2(s.x, s.y + s.cards.find(cid) * Defs.STRIP)


func card_center(cid: int) -> Vector2:
	return card_pos(cid) + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5


func _ball_intent(peer: int, kind: String, arg: Variant) -> void:
	if result != "":
		return
	match kind:
		"bgrab":
			if typeof(arg) != TYPE_INT or arg < 0 or arg >= balls.size() or balls[arg].moving:
				return
			_ball_release(peer)
			balls[arg].holder = peer    # 覆盖旧持有者
			balls[arg].aimer = 0
		"bmove":
			if arg is Vector2:
				for b in balls:
					if b.holder == peer:
						b.x = clampf(arg.x, Defs.SLING_RADIUS, Defs.TABLE_SIZE.x - Defs.SLING_RADIUS)
						b.y = clampf(arg.y, Defs.SLING_RADIUS, Defs.TABLE_SIZE.y - Defs.SLING_RADIUS)
		"bdrop":
			for b in balls:
				if b.holder == peer:
					b.holder = 0
		"baim":
			if typeof(arg) != TYPE_INT or arg < 0 or arg >= balls.size():
				return
			var b: Dictionary = balls[arg]
			if b.moving or b.holder != 0:
				return
			_ball_release(peer)
			b.aimer = peer              # 覆盖旧瞄准者
		"blaunch":
			if not (arg is Array and arg.size() == 2 and arg[1] is Vector2):
				return
			var i: int = arg[0]
			if i < 0 or i >= balls.size():
				return
			var b: Dictionary = balls[i]
			if b.aimer != peer or b.moving:
				return
			b.aimer = 0
			var pull: Vector2 = arg[1]
			var d := pull.length()
			if d <= Defs.SLING_DEADZONE:
				return
			var u := clampf((d - Defs.SLING_DEADZONE) / Defs.SLING_DRAG_RANGE, 0.0, 1.0)
			var v: Vector2 = pull / d * (Defs.SLING_SPEED_MIN + Defs.SLING_SPEED_RANGE * u)
			b.vx = v.x
			b.vy = v.y
			b.moving = true
			b.slow = 0


func _ball_release(peer: int) -> void:
	for b in balls:
		if b.holder == peer:
			b.holder = 0
		if b.aimer == peer:
			b.aimer = 0


## 弹球把桌上所有没被拿着的牌摞当作固定挡板。只有物理效果，没有玩法效果。
func _ball_step(h: float) -> void:
	var R: float = Defs.SLING_RADIUS
	var e: float = Defs.SLING_BOUNCE
	var rects: Array = []
	for sid in stacks:
		if stacks[sid].holder == 0 and not _hidden(stacks[sid].cards[0]):
			rects.append(_stack_rect(stacks[sid]))
	for b in balls:
		if b.holder != 0:
			continue
		var p := Vector2(b.x, b.y)
		var v := Vector2(b.vx, b.vy)
		p += v * h
		if p.x < R:
			p.x = R
			v.x = absf(v.x) * e
		elif p.x > Defs.TABLE_SIZE.x - R:
			p.x = Defs.TABLE_SIZE.x - R
			v.x = -absf(v.x) * e
		if p.y < R:
			p.y = R
			v.y = absf(v.y) * e
		elif p.y > Defs.TABLE_SIZE.y - R:
			p.y = Defs.TABLE_SIZE.y - R
			v.y = -absf(v.y) * e
		for r in rects:
			var q := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
			var d := p - q
			var dist := d.length()
			if dist >= R:
				continue
			var n: Vector2
			if dist > 0.0001:
				n = d / dist
			else:
				# 圆心在矩形里（比如卡被放到了球上）：从最近的边挤出去
				var dl: float = p.x - r.position.x
				var dr: float = r.end.x - p.x
				var dt: float = p.y - r.position.y
				var db: float = r.end.y - p.y
				var m: float = minf(minf(dl, dr), minf(dt, db))
				if m == dl:
					n = Vector2.LEFT
					q = Vector2(r.position.x, p.y)
				elif m == dr:
					n = Vector2.RIGHT
					q = Vector2(r.end.x, p.y)
				elif m == dt:
					n = Vector2.UP
					q = Vector2(p.x, r.position.y)
				else:
					n = Vector2.DOWN
					q = Vector2(p.x, r.end.y)
			p = q + n * R
			var vn := v.dot(n)
			if vn < 0.0:
				v -= (1.0 + e) * vn * n
				if vn < -60.0:
					_fx("knock", q, q, "")
		b.x = p.x
		b.y = p.y
		b.vx = v.x
		b.vy = v.y
	# 球与球：等质量
	for i in balls.size():
		for j in range(i + 1, balls.size()):
			var a: Dictionary = balls[i]
			var c: Dictionary = balls[j]
			if a.holder != 0 or c.holder != 0:
				continue
			var d := Vector2(c.x - a.x, c.y - a.y)
			var dist := d.length()
			if dist >= 2.0 * R or dist < 0.0001:
				continue
			var n := d / dist
			var push := (2.0 * R - dist) * 0.5
			a.x -= n.x * push
			a.y -= n.y * push
			c.x += n.x * push
			c.y += n.y * push
			var rel := Vector2(c.vx - a.vx, c.vy - a.vy).dot(n)
			if rel < 0.0:
				var imp := -(1.0 + e) * rel * 0.5
				a.vx -= n.x * imp
				a.vy -= n.y * imp
				c.vx += n.x * imp
				c.vy += n.y * imp
	# 减速与停球
	for b in balls:
		if b.holder != 0:
			continue
		var v := Vector2(b.vx, b.vy)
		var sp := v.length()
		if sp < 1.0:
			b.vx = 0.0
			b.vy = 0.0
			b.moving = false
			b.slow = 0
			continue
		if not b.moving:
			b.aimer = 0     # 瞄准中被撞动：取消瞄准
		b.moving = true
		var sp2 := maxf(0.0, minf(sp, Defs.SLING_SPEED_CAP) - Defs.SLING_DECEL * h)
		if sp2 < Defs.SLING_STOP_SPEED:
			b.slow += 1
			if b.slow >= Defs.SLING_STOP_TICKS:
				sp2 = 0.0
				b.moving = false
				b.slow = 0
		else:
			b.slow = 0
		v = v / sp * sp2
		b.vx = v.x
		b.vy = v.y
