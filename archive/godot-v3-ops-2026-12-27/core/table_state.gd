extends RefCounted
## 桌面的权威状态，只在主机上存在。全部规则都在这里，界面只发意图、收快照。
## 上半部分是卡牌底层（牌摞、拖放、叠放、框选搬动、毛线、弹球），和第一版一样；
## 下半部分是调查：开局生成一张真相图，案子从图里挑，查出来的东西都是桌上的卡。

const Defs = preload("res://data/defs.gd")
const Gen = preload("res://core/world_gen.gd")

var cards := {}    # id -> {type, name, stack, own, inside, obj, case, slot, ...}
var stacks := {}   # id -> {x, y, holder, cards[], progress}
var next_id := 1
var elapsed := 0.0
var paused := false
var result := ""   # 这一版没有输赢，一直是 ""
var log: Array = []
var cursors := {}
var rng := RandomNumberGenerator.new()
var boards := {}   # id -> Rect2            线索板，一个案子一块
var links := {}    # id -> 毛线。state "run" = 特工正在查（a 是特工）；"yes" = 查明的关系
var balls: Array = []   # {x, y, vx, vy, holder, aimer, moving, slow}
var fx: Array = []      # [id, kind, from, to, type] 给界面播的一次性效果
var fx_id := 0
var phys_acc := 0.0
var time_scale := 1.0  # 调试用的时间倍速

var world := {}        # 真相图
var known := {}        # 已经查明的边
var used := {}         # 当过答案的边
var cases := {}        # key -> {q, tpl, answer_edge, answer_obj, card, board, open, solved, cards{obj: cid}}
var solved := 0
var case_seq := 0
var exhausted := false # 真相图里再也挑不出新案子
var office := 0        # 事务所那张卡
var agent_seq := 0
var allies := {}       # 对象 -> true：被收买的人，换了案子也还是你的人
var owned := {}        # 对象 -> true：席位上全是你的人的组织
var mapped := {}       # 对象 -> true：席位全部查明、已经领过赏金的组织
var paid := 0          # 一共进过多少现金
var peers := {}        # 发过意图的玩家
var opened := {}       # 卡 -> [谁, 什么时候] 上一次点开或收起


func _init(seed_value: int = -1) -> void:
	reset(seed_value)


func reset(seed_value: int = -1) -> void:
	if seed_value < 0:
		rng.randomize()
		seed_value = rng.randi() & 0x7fffffff
	rng.seed = seed_value
	world = Gen.generate(seed_value)
	time_scale = 1.0
	cards.clear()
	stacks.clear()
	next_id = 1
	elapsed = 0.0
	paused = false
	result = ""
	log.clear()
	boards.clear()
	links.clear()
	balls.clear()
	phys_acc = 0.0
	known = {}
	used = {}
	cases = {}
	solved = 0
	case_seq = 0
	exhausted = false
	agent_seq = 0
	allies = {}
	owned = {}
	mapped = {}
	paid = 0
	opened = {}
	for p in Defs.BALL_START:
		balls.append({"x": p.x, "y": p.y, "vx": 0.0, "vy": 0.0, "holder": 0, "aimer": 0, "moving": false, "slow": 0})
	office = stacks[spawn("office", Defs.OFFICE_POS)].cards[0]
	cards[office].inside_n = maxi(1, peers.size())     # 每位玩家带一名特工
	say("事务所开张。")
	_fill_cases()


func say(msg: String) -> void:
	log.append(msg)
	while log.size() > 6:
		log.pop_front()


# ---------------------------------------------------------------- 卡牌底层：基础操作

func _new_card(type: String) -> int:
	var id := next_id
	next_id += 1
	var d: Dictionary = Defs.CARDS[type]
	cards[id] = {"type": type, "name": d.name, "hp": 0, "uses": 0, "stack": 0, "inside": [],
		"own": d.get("own", false), "obj": -1, "case": "", "slot": ""}
	return id


func _new_stack(pos: Vector2) -> int:
	var id := next_id
	next_id += 1
	stacks[id] = {"x": pos.x, "y": pos.y, "holder": 0, "cards": [], "progress": 0.0,
		"recipe": -1, "combat_t": 0.0, "idle_t": 0.0, "why": ""}
	return id


func _add_to_stack(cid: int, sid: int) -> void:
	stacks[sid].cards.append(cid)
	cards[cid].stack = sid
	_touch(sid)


func spawn(type: String, pos: Vector2) -> int:
	var sid := _new_stack(pos)
	_add_to_stack(_new_card(type), sid)
	return sid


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


func _is_member(cid: int) -> bool:
	return cards[cid].type == "agent" and cards[cid].own


func _stack_rect(s: Dictionary) -> Rect2:
	return Rect2(s.x, s.y, Defs.CARD_W, Defs.CARD_H + Defs.STRIP * (s.cards.size() - 1))


func _has_enemy(s: Dictionary) -> bool:
	for cid in s.cards:
		if Defs.is_enemy(cards[cid].type):
			return true
	return false


func _clamp_pos(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 0.0, Defs.TABLE_SIZE.x - Defs.CARD_W),
		clampf(p.y, 0.0, Defs.TABLE_SIZE.y - Defs.CARD_H))


func _blocked(p: Vector2) -> bool:
	var r := Rect2(p, Vector2(Defs.CARD_W, Defs.CARD_H)).grow(6.0)
	if r.intersects(Defs.SELL_RECT):
		return true
	for k in Defs.PACK_ZONES:
		if r.intersects(Defs.PACK_ZONES[k]):
			return true
	for sid in stacks:
		if r.intersects(_stack_rect(stacks[sid])):
			return true
	return false


func _on_board(p: Vector2) -> bool:
	var r := Rect2(p, Vector2(Defs.CARD_W, Defs.CARD_H))
	return Defs.BOARD_SLOTS.any(func(b): return r.intersects(b) or r.intersects(Rect2(b.position + Defs.CASE_OFF, r.size)))


## 离 near 最近的空位。off_boards = 不占留给线索板和案卷的那几块（现在空着也不占，免得板子展开时压住卡）。
func _free_spot(near: Vector2, off_boards := false) -> Vector2:
	for dy in [0, 1, -1, 2, -2, 3]:
		for dx in [0, 1, -1, 2, -2, 3, -3, 4]:
			var p := _clamp_pos(near + Vector2(dx * (Defs.CARD_W + 16.0), dy * (Defs.CARD_H + 16.0)))
			if not _blocked(p) and not (off_boards and _on_board(p)):
				return p
	# 附近全满了：一圈一圈往外找，免得新卡正好压在别的卡上面，看不见也叠不准
	for ring in range(4, 30):
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) == ring:
					var p := _clamp_pos(near + Vector2(dx * (Defs.CARD_W + 16.0), dy * (Defs.CARD_H + 16.0)))
					if not _blocked(p) and not (off_boards and _on_board(p)):
						return p
	return _clamp_pos(near)


func held_by(peer: int) -> int:
	for sid in stacks:
		if stacks[sid].holder == peer:
			return sid
	return -1


func release(peer: int) -> void:
	var sid := held_by(peer)
	if sid != -1:
		stacks[sid].holder = 0


# ---------------------------------------------------------------- 玩家意图

func intent(peer: int, kind: String, arg: Variant) -> void:
	if kind != "leave" and not peers.has(peer) and peers.size() < 2:
		peers[peer] = true
		if peers.size() > 1:
			cards[office].inside_n += 1
			say("搭档到了，事务所里多一名特工。")
	match kind:
		"take":
			if typeof(arg) == TYPE_INT:
				take(peer, arg)
		"move":
			if arg is Vector2:
				move(peer, arg)
		"drop":
			drop(peer)
		"debug":
			if arg is Array and arg.size() == 2:
				debug(str(arg[0]), arg[1])
		"gdrop":
			if arg is Array and arg.size() == 2 and arg[0] is Array and arg[1] is Vector2:
				group_drop(peer, arg[0], arg[1])
		"open":
			open_card(int(arg), peer)
		"show":
			if arg is Array and arg.size() == 2:
				show_known(int(arg[0]), str(arg[1]))
		"pause":
			paused = not paused
		"restart":
			reset()
		"cursor":
			if arg is Vector2:
				cursors[peer] = arg
		"link":
			if arg is Array and arg.size() >= 2:
				add_link(int(arg[0]), int(arg[1]), str(arg[2]) if arg.size() > 2 else "")
		"unlink":
			if links.has(arg) and links[arg].state == "run":
				links.erase(arg)   # 叫停一次调查。查明的关系剪不掉
		"eject":
			if arg is Array and arg.size() == 2:
				eject(peer, int(arg[0]), int(arg[1]))
		"bgrab", "bmove", "bdrop", "baim", "blaunch":
			_ball_intent(peer, kind, arg)
		"leave":
			release(peer)
			cursors.erase(peer)
			for b in balls:
				if b.holder == peer:
					b.holder = 0
				if b.aimer == peer:
					b.aimer = 0


# ---------------------------------------------------------------- 调试指令

func debug(cmd: String, arg: Variant) -> void:
	match cmd:
		"speed":
			time_scale = clampf(float(arg), 1.0, 10.0)
		"finish":
			for lid in links.keys():
				if links.has(lid) and links[lid].state == "run":
					_finish(lid)


## 拿起一张卡会连同它下面（牌摞里排在它之后）的所有卡一起拿走；拿最上面一张就是整摞。
## 新的拿取总是成功并覆盖旧持有者（抢夺）。
func take(peer: int, cid: int) -> void:
	if result != "" or not cards.has(cid):
		return
	var sid: int = cards[cid].stack
	var s: Dictionary = stacks[sid]
	var idx: int = s.cards.find(cid)
	for i in range(idx, s.cards.size()):
		if Defs.is_enemy(cards[s.cards[i]].type):
			return   # 敌人不能被拖动
	release(peer)
	if idx == 0:
		s.holder = peer
		s.progress = 0.0
		return
	var pos := Vector2(s.x, s.y + idx * Defs.STRIP)
	var moved: Array = s.cards.slice(idx)
	s.cards.resize(idx)
	s.holder = 0   # 从别人拿着的牌摞里分走一部分，会取消对方的拖动
	_touch(sid)
	var nsid := _new_stack(pos)
	for c in moved:
		stacks[nsid].cards.append(c)
		cards[c].stack = nsid
	_touch(nsid)
	stacks[nsid].holder = peer


func move(peer: int, pos: Vector2) -> void:
	var sid := held_by(peer)
	if sid == -1:
		return
	var p := _clamp_pos(pos)
	stacks[sid].x = p.x
	stacks[sid].y = p.y


func drop(peer: int) -> void:
	var sid := held_by(peer)
	if sid == -1:
		return
	var s: Dictionary = stacks[sid]
	s.holder = 0
	var center := Vector2(s.x + Defs.CARD_W * 0.5, s.y + Defs.CARD_H * 0.5)
	# 放到案卷上 = 交答案。只有答案那张卡叠得上去，别的卡放不上（挪到旁边）
	var ckey := _case_at(sid, center)
	if ckey != "":
		if s.cards.size() == 1 and can_answer(ckey, s.cards[0]):
			var given: int = int(cards[s.cards[0]].obj)          # 交上来的是哪一个，这个案子的答案就是哪一个
			cases[ckey].answer_edge = answers(ckey)[given]
			cases[ckey].answer_obj = given
			_answer(ckey)
		else:
			var p := _free_spot(Vector2(s.x, s.y))
			s.x = p.x
			s.y = p.y
		return
	var target := _merge_target(sid, center)
	if target != -1:
		var room: int = Defs.STACK_MAX - stacks[target].cards.size()
		if s.cards.size() > room:      # 叠满为止，剩下的另放一摞在旁边
			var rest := _new_stack(_free_spot(Vector2(s.x, s.y)))
			for cid in s.cards.slice(room):
				_add_to_stack(cid, rest)
			s.cards.resize(room)
		for cid in s.cards:
			stacks[target].cards.append(cid)
			cards[cid].stack = target
		stacks.erase(sid)
		_touch(target)
		_bribe(target)


## 框选后一起搬：手里那摞原地放下，其余各摞平移同样的距离。
## 整组只挪位置，不叠放、不买卖、不交付。
func group_drop(peer: int, sids: Array, delta: Vector2) -> void:
	release(peer)
	for sid in sids:
		if not stacks.has(sid):
			continue
		var s: Dictionary = stacks[sid]
		if s.holder != 0 or _has_enemy(s):
			continue
		var p := _clamp_pos(Vector2(s.x, s.y) + delta)
		s.x = p.x
		s.y = p.y


func _solo(s: Dictionary) -> bool:
	for cid in s.cards:
		if Defs.CARDS[cards[cid].type].get("solo", false):
			return true
	return false


## 一摞里的卡是不是全都收起来了（属于某个收起了线索板的案子）
func _folded(s: Dictionary) -> bool:
	for cid in s.cards:
		if not _hidden(cid):
			return false
	return true


func _hidden(cid: int) -> bool:
	var c: Dictionary = cards[cid]
	return c.case != "" and c.type != "case" and cases.has(c.case) and not cases[c.case].open


func _merge_target(sid: int, center: Vector2) -> int:
	var s: Dictionary = stacks[sid]
	if _solo(s):
		return -1
	var best := -1
	var best_d := INF
	for oid in stacks:
		if oid == sid:
			continue
		var o: Dictionary = stacks[oid]
		if o.holder != 0 or _solo(o) or _folded(o):
			continue
		if not _stack_rect(o).has_point(center):
			continue
		if o.cards.size() >= Defs.STACK_MAX:
			continue
		var d := Vector2(o.x, o.y).distance_to(Vector2(s.x, s.y))
		if d < best_d:
			best_d = d
			best = oid
	return best


## center 压在哪个案卷上（sid 自己除外）
func _case_at(sid: int, center: Vector2) -> String:
	for k in cases:
		var c: Dictionary = cases[k]
		if c.solved or not cards.has(c.card) or cards[c.card].stack == sid:
			continue
		var cs: Dictionary = stacks[cards[c.card].stack]
		if cs.holder == 0 and _stack_rect(cs).has_point(center):
			return k
	return ""


# ---------------------------------------------------------------- 时间推进

func tick(dt: float) -> void:
	if paused:
		return
	dt *= time_scale
	elapsed += dt
	for lid in links.keys():
		if not links.has(lid):
			continue
		var l: Dictionary = links[lid]
		if not cards.has(l.a) or not cards.has(l.b):
			links.erase(lid)
			continue
		if l.state != "run":
			continue
		l.left -= dt
		if l.left <= 0.0:
			_finish(lid)
	phys_acc += dt
	while phys_acc >= Defs.BALL_STEP:
		phys_acc -= Defs.BALL_STEP
		_ball_step(Defs.BALL_STEP)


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


func board_of(cid: int) -> int:
	var c := card_center(cid)
	for id in boards:
		if boards[id].has_point(c):
			return id
	return -1


## 把体内的一张卡吐出来，直接交到玩家手里。（这一版没有能配置进去的卡，底层留着）
func eject(peer: int, cid: int, idx: int) -> void:
	if result != "" or not cards.has(cid):
		return
	var ins: Array = cards[cid].inside
	if idx < 0 or idx >= ins.size():
		return
	var t: String = ins[idx]
	ins.remove_at(idx)
	release(peer)
	var sid := spawn(t, card_pos(cid))
	stacks[sid].holder = peer


# ---------------------------------------------------------------- 弹球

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


## 弹球把桌上所有没被拿着的牌摞、出售区和卡包区当作固定挡板。只有物理效果，没有玩法效果。
func _ball_step(h: float) -> void:
	var R: float = Defs.SLING_RADIUS
	var e: float = Defs.SLING_BOUNCE
	var rects: Array = [Defs.SELL_RECT]
	for k in Defs.PACK_ZONES:
		rects.append(Defs.PACK_ZONES[k])
	for sid in stacks:
		if stacks[sid].holder == 0:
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


# ---------------------------------------------------------------- 能打开的卡：事务所、组织、案卷

## 点一下一张能打开的卡。事务所和组织是容器；案卷收起或展开它的线索板。
## 双人：一张卡刚被另一个人点开或收起，紧跟着的这一下不算（两人同时点，不会开了又关）。
func open_card(cid: int, peer: int = 1) -> void:
	if not cards.has(cid) or stacks[cards[cid].stack].holder != 0:
		return
	if cards[cid].type == "office":
		_open_office()
		return
	var now := Time.get_ticks_msec()
	if opened.has(cid) and opened[cid][0] != peer and now - opened[cid][1] < Defs.OPEN_GUARD_MS:
		return
	opened[cid] = [peer, now]
	match cards[cid].type:
		"org":
			_toggle_org(cid)
		"case":
			var c: Dictionary = cases[cards[cid].case]
			c.open = not c.open
			_fx_cards("out" if c.open else "in", cards.keys().filter(func(id): return id != cid and cards[id].case == cards[cid].case), card_pos(cid))


## 事务所里的特工出来，摆到桌上。
func _open_office() -> void:
	var from := card_pos(office)
	while cards[office].inside_n > 0:
		cards[office].inside_n -= 1
		var to := _free_spot(from + Vector2(0.0, Defs.CARD_H + 16.0))
		for k in range(1, 6):   # 优先在事务所正下方排成一列
			if not _blocked(_clamp_pos(from + Vector2(0.0, (Defs.CARD_H + 16.0) * k))):
				to = _clamp_pos(from + Vector2(0.0, (Defs.CARD_H + 16.0) * k))
				break
		var cid: int = stacks[spawn("agent", to)].cards[0]
		cards[cid].name = Defs.AGENT_NAMES[agent_seq % Defs.AGENT_NAMES.size()]
		agent_seq += 1
		_fx("fly", from, to, "agent")


func _slot_cards(org_cid: int) -> Array:
	return cards.keys().filter(func(id): return cards[id].type == "slot" and cards[id].org == org_cid)


## 组织是容器：打开 = 把还不知道的位置摆出来（扣着的牌）；再点一下 = 收回去。
func _toggle_org(cid: int) -> void:
	var c: Dictionary = cards[cid]
	if c.case == "" or not cases.has(c.case):
		return
	var out := _slot_cards(cid)
	if not out.is_empty():
		_fx_cards("in", out, card_pos(cid))
		for id in out:
			_remove_card(id)
		return
	var from := card_pos(cid)
	for eid in Gen.slot_edges(world, c.obj, "pos"):
		var slot := "pos:%d" % eid
		var e: Dictionary = world.edges[eid]
		var state := slot_state(c.case, c.obj, slot)
		if state == "have":      # 已经知道坐在这个位置上的是谁：直接摆出来
			_put(c.case, Gen.other(e, c.obj), from)
		if state != "q":
			continue
		var nb: Dictionary = world.objs[Gen.other(e, c.obj)]
		var to := _board_spot(c.case, from)
		var id: int = stacks[spawn("slot", to)].cards[0]
		cards[id].name = e.attr if Defs.RELS[e.rel].get("seat", false) else nb.sub
		cards[id].obj = c.obj
		cards[id].case = c.case
		cards[id].slot = slot
		cards[id].org = cid
		_fx("fly", from, to, "slot")
	_sync(c.case)


# ---------------------------------------------------------------- 案子

func stage() -> int:
	return mini(solved, Defs.STAGES.size())


func active_cases() -> Array:
	return cases.keys().filter(func(k): return not cases[k].solved)


## 保持该有的案子数量：前四课一次一个，之后同时两个。
func _fill_cases() -> void:
	var want: int = 1 if solved < Defs.STAGES.size() else Defs.FREE.cases
	while active_cases().size() < want and not exhausted:
		if not _new_case():
			exhausted = true


func _new_case() -> bool:
	var exclude := known.duplicate()
	exclude.merge(used)
	var made := _pick_case(exclude)
	if made.is_empty():
		return false
	return _open_case(made)


## 从真相图里挑下一个案子（还没摆上桌）。挑不出来返回 {}。
func _pick_case(exclude: Dictionary) -> Dictionary:
	var made := {}
	if solved < Defs.STAGES.size():
		var st: Dictionary = Defs.STAGES[solved]
		made = Gen.make_case(world, st.tpl, st.depth[0], st.depth[1], rng, exclude)
	if made.is_empty():
		var tpls: Array = Defs.TEMPLATES.keys()
		var first := rng.randi_range(0, tpls.size() - 1)
		for i in tpls.size():
			made = Gen.make_case(world, tpls[(first + i) % tpls.size()], Defs.FREE.depth[0], Defs.FREE.depth[1], rng, exclude)
			if not made.is_empty():
				break
	return made


## 把挑好的案子摆上桌：案卷、线索板、起点的卡。
func _open_case(made: Dictionary) -> bool:
	case_seq += 1
	var key := "c%d" % case_seq
	var taken := {}
	for k in active_cases():
		taken[cases[k].place] = true
	made.place = 0
	while taken.has(made.place):
		made.place += 1
	var rect: Rect2 = Defs.BOARD_SLOTS[made.place % Defs.BOARD_SLOTS.size()]
	made.board = next_id
	next_id += 1
	boards[made.board] = rect
	made.key = key
	made.open = true
	made.solved = false
	made.cards = {}
	cases[key] = made
	used[made.answer_edge] = true
	made.card = stacks[spawn("case", _free_spot(rect.position + Defs.CASE_OFF))].cards[0]
	cards[made.card].case = key
	for eid in made.given:
		known[eid] = true
	for i in made.starts.size():
		_put(key, made.starts[i], rect.position + Vector2(16.0 - Defs.BOARD_STEP.x, 76.0 + i * Defs.BOARD_STEP.y))
	_sync(key)
	say("新案子：" + made.q)
	return true


## 线索板上离 near 右边最近的一个空位；板满了就放在附近。
func _board_spot(ckey: String, near: Vector2) -> Vector2:
	var r: Rect2 = boards[cases[ckey].board]
	var want := near + Vector2(Defs.BOARD_STEP.x, 0.0)
	var best := Vector2.ZERO
	var best_d := INF
	var y := r.position.y + 76.0
	while y + Defs.CARD_H <= r.end.y - 8.0:
		var x := r.position.x + 16.0
		while x + Defs.CARD_W <= r.end.x - 8.0:
			var p := Vector2(x, y)
			var d := absf(p.x - want.x) + absf(p.y - want.y) * 1.3
			if d < best_d and not _blocked(p):
				best_d = d
				best = p
			x += Defs.BOARD_STEP.x
		y += Defs.BOARD_STEP.y
	return best if best_d < INF else _free_spot(near)


## 把一个对象作为一张卡放到这个案子的线索板上（已经在了就不再放）。
func _put(ckey: String, obj: int, near: Vector2) -> int:
	var c: Dictionary = cases[ckey]
	if c.cards.has(obj) and cards.has(c.cards[obj]):
		return c.cards[obj]
	var o: Dictionary = world.objs[obj]
	var to := _board_spot(ckey, near)
	var cid: int = stacks[spawn(o.kind, to)].cards[0]
	cards[cid].name = o.name
	cards[cid].obj = obj
	cards[cid].case = ckey
	c.cards[obj] = cid
	_fx("fly", near, to, o.kind)
	return cid


## 让这块线索板和已经查明的事对上：两头都在板上的线拉上毛线，已经没用的位置牌收掉。
func _sync(ckey: String) -> void:
	var c: Dictionary = cases[ckey]
	for obj in c.cards.keys():
		if not cards.has(c.cards[obj]):
			c.cards.erase(obj)
	var have := {}
	for lid in links:
		if links[lid].state != "run" and links[lid].case == ckey:
			have[links[lid].eid] = true
	for eid in known:
		var e: Dictionary = world.edges[eid]
		if have.has(eid) or not c.cards.has(e.a) or not c.cards.has(e.b):
			continue
		var id := next_id
		next_id += 1
		links[id] = {"a": c.cards[e.a], "b": c.cards[e.b], "state": "yes", "case": ckey, "eid": eid,
			"label": Defs.edge_label(e.rel, e.attr)}
	for cid in cards.keys():
		if cards[cid].type == "slot" and cards[cid].case == ckey and slot_state(ckey, cards[cid].obj, cards[cid].slot) != "q":
			_remove_card(cid)


func lit(ckey: String) -> bool:
	return not answers(ckey).is_empty()


## 这个案子现在交得上去的答案：{对象: 认定它的那条线}。
## 一句问话可能有不止一个说得通的答案（他经手的东西不止一样）：从问的那个对象出发，
## 顺着问法的每一步，走的都是已经查到的线，走得到的对象就都算。不只认出题时选的那一个。
func answers(ckey: String) -> Dictionary:
	var c: Dictionary = cases[ckey]
	var out := {}
	if known.has(c.answer_edge):
		out[int(c.answer_obj)] = int(c.answer_edge)
	var path: Array = Defs.TEMPLATES.get(str(c.get("tpl", "")), {}).get("path", [])
	if path.is_empty() or not c.has("subject") or c.has("hunt") or c.has("problem"):
		return out          # 找某一个特定的人的案子（盯上你的那个、惹事的那个）只认他
	var front: Array = [[int(c.subject), -1]]
	for hop in path:
		var nxt: Array = []
		for f in front:
			for eid in Gen._hops(world, f[0], hop):
				var to: int = Gen.other(world.edges[eid], f[0])
				if known.has(eid) and to != int(c.subject):
					nxt.append([to, eid])
		front = nxt
	for f in front:
		if not out.has(f[0]) and not allies.has(f[0]):
			out[f[0]] = f[1]
	return out


# ---------------------------------------------------------------- 问号

func _eids(obj: int, slot: String) -> Array:
	return [int(slot.trim_prefix("pos:"))] if slot.begins_with("pos:") else Gen.slot_edges(world, obj, slot)


## 替这样东西保管记录的组织，没有则 -1
func keeper(obj: int) -> int:
	for eid in world.adj.get(obj, []):
		var e: Dictionary = world.edges[eid]
		if Defs.RELS[e.rel].get("keeper", false) and e.b == obj:
			return e.a
	return -1


## 这家组织的席位：[[边, 人]]
func seats(org: int) -> Array:
	var out: Array = []
	for eid in world.adj.get(org, []):
		var e: Dictionary = world.edges[eid]
		if Defs.RELS[e.rel].get("seat", false) and e.b == org:
			out.append([eid, e.a])
	return out


## 这家组织里有没有你的人（或者它整个听你的）
func access(org: int) -> bool:
	if owned.has(org):
		return true
	for st in seats(org):
		if allies.has(st[1]):
			return true
	return false


## 一个问号（或组织里的位置 "pos:<边>"）里的关系，在这块线索板上各是什么情况：
## open = 派人能查；lock = 记在保管方手里，只能蹲守；have = 早就知道，只是没摆到这块板上；dark = 被这一头掩盖的条数。
func parts(ckey: String, obj: int, slot: String) -> Dictionary:
	var c: Dictionary = cases[ckey]
	var out := {"open": [], "lock": [], "have": [], "dark": 0, "n": 0}
	for eid in _eids(obj, slot):
		if not world.edges.has(eid):
			continue
		var e: Dictionary = world.edges[eid]
		if e.a != obj and e.b != obj:
			continue
		out.n += 1
		if known.has(eid):
			if not c.cards.has(Gen.other(e, obj)):
				out.have.append(eid)
		elif e.hide == Gen.side(e, obj) and not allies.has(obj):     # 你的人不再瞒你
			out.dark += 1
		elif Defs.RELS[e.rel].get("kept", false) and not access(keeper(obj)):
			out.lock.append(eid)
		else:
			out.open.append(eid)
	return out


## "q" = 能查；"lock" = 记在保管方手里，只能蹲守；"have" = 早就知道，点一下摆出来；
## "dark" = 被掩盖，从这一头查不到；"known" = 都在板上了；"none" = 这里什么都没有。
func slot_state(ckey: String, obj: int, slot: String) -> String:
	var p := parts(ckey, obj, slot)
	if p.n == 0:
		return "none"
	if not p.open.is_empty():
		return "q"
	if not p.lock.is_empty():
		return "lock"
	if not p.have.is_empty():
		return "have"
	if p.dark > 0:
		return "none" if slot.begins_with("pos:") else "dark"
	return "known"


## 派人去查这个问号，会翻出哪些边：能查的；没有能查的才轮到锁着的；顺带把早就知道的摆出来。
func open_edges(ckey: String, obj: int, slot: String) -> Array:
	var p := parts(ckey, obj, slot)
	var out: Array = p.open if not p.open.is_empty() else p.lock
	return out + p.have


## 正在查这个问号的那根线，没有则 {}
func _busy(ckey: String, obj: int, slot: String) -> Dictionary:
	for lid in links:
		var l: Dictionary = links[lid]
		if l.state == "run" and l.case == ckey and l.obj == obj and l.slot == slot:
			return l
	return {}


func agent_busy(cid: int) -> bool:
	for lid in links:
		if links[lid].state == "run" and links[lid].a == cid:
			return true
	return false


## 把线拉到这张卡上（可以指定卡底的哪张小牌）会去查什么：[案子, 对象, 问号]；查不了则 []。
func probe_target(cid: int, slot: String) -> Array:
	if not cards.has(cid):
		return []
	var c: Dictionary = cards[cid]
	if c.case == "" or not cases.has(c.case) or cases[c.case].solved or _hidden(cid) or c.obj < 0:
		return []
	var slots: Array = []
	if c.type == "slot":
		slots = [c.slot]
	elif c.type != "org":   # 组织不能直接查：打开它，查里面的位置牌
		slots = Defs.SLOTS[world.objs[c.obj].kind] if slot == "" else [slot]
	for want in ["q", "lock"]:      # 没指定小牌时，先查不用蹲守的
		for s in slots:
			if (c.type == "slot" or Defs.SLOTS[world.objs[c.obj].kind].has(s)) \
					and slot_state(c.case, c.obj, s) == want and _busy(c.case, c.obj, s).is_empty():
				return [c.case, c.obj, s]
	return []


## 从特工的图钉拉一根线到一张卡上 = 派他去查。条件不够就什么都不发生。
func add_link(a: int, b: int, slot: String = "") -> void:
	if a == b or not cards.has(a) or not _is_member(a) or agent_busy(a):
		return
	var t := probe_target(b, slot)
	if t.is_empty():
		return
	var stake: bool = parts(t[0], t[1], t[2]).open.is_empty()
	var total: float = Defs.STAKE_TIME if stake else Defs.PROBE_TIME
	var id := next_id
	next_id += 1
	links[id] = {"a": a, "b": b, "state": "run", "case": t[0], "obj": t[1], "slot": t[2], "left": total, "total": total,
		"label": "蹲守" if stake else "在查"}


func _learn(eid: int, who: String) -> void:
	if known.has(eid):
		return
	known[eid] = true
	var e: Dictionary = world.edges[eid]
	say("%s：%s —%s— %s" % [who, world.objs[e.a].name, Defs.edge_label(e.rel, e.attr), world.objs[e.b].name])


func _finish(lid: int) -> void:
	var l: Dictionary = links[lid]
	links.erase(lid)
	if not cases.has(l.case) or cases[l.case].solved or not cards.has(l.b):
		return
	var c: Dictionary = cases[l.case]
	var who: String = (cards[l.a].name if cards.has(l.a) else "") + " 查明"
	for eid in open_edges(l.case, l.obj, l.slot):
		var e: Dictionary = world.edges[eid]
		var nb: int = Gen.other(e, l.obj)
		_learn(eid, who)
		if cards.has(l.b) and cards[l.b].type == "slot" and not c.cards.has(nb):
			# 扣着的位置牌翻开，变成那个对象
			var card: Dictionary = cards[l.b]
			var o: Dictionary = world.objs[nb]
			card.type = o.kind
			card.name = o.name
			card.obj = nb
			card.slot = ""
			card.erase("org")
			c.cards[nb] = l.b
		else:
			_put(l.case, nb, card_pos(l.b) if cards.has(l.b) else card_pos(c.card))
	_after_known()


## 点一下「早就知道」的小牌：把那几样东西摆到这块线索板上。不用派人，不用等。
func show_known(cid: int, slot: String) -> void:
	if not cards.has(cid):
		return
	var c: Dictionary = cards[cid]
	if c.case == "" or not cases.has(c.case) or cases[c.case].solved or _hidden(cid) or c.obj < 0 \
			or not Defs.SLOTS.get(c.type, []).has(slot):
		return
	for eid in parts(c.case, c.obj, slot).have:
		_put(c.case, Gen.other(world.edges[eid], c.obj), card_pos(cid))
	_sync(c.case)


## 有新的事被查明之后：答案的两头摆上板，毛线对上，摸清的组织发赏金。
func _after_known() -> void:
	for k in active_cases():
		var cc: Dictionary = cases[k]
		if known.has(cc.answer_edge):
			var ae: Dictionary = world.edges[cc.answer_edge]
			var anchor: int = cc.cards.get(ae.a, cc.cards.get(ae.b, cc.card))
			_put(k, ae.a, card_pos(anchor))
			_put(k, ae.b, card_pos(anchor))
		_sync(k)
	for org in world.objs:
		if world.objs[org].kind != "org" or mapped.has(org):
			continue
		var all: Array = Gen.slot_edges(world, org, "pos")
		if not all.is_empty() and all.all(func(eid): return known.has(eid)):
			mapped[org] = true
			say("摸清了「%s」：赏金 %d。" % [world.objs[org].name, Defs.MAP_PAY])
			_pay(Defs.MAP_PAY, _obj_pos(org))


func _obj_pos(obj: int) -> Vector2:
	for cid in cards:
		if cards[cid].obj == obj and cards[cid].type != "slot" and not _hidden(cid):
			return card_pos(cid)
	return card_pos(office)


# ---------------------------------------------------------------- 现金、收买、你的人

## 进账：一次进的账是一摞，落在付钱的地方旁边。不替玩家并到别的现金上。
func _pay(n: int, from: Vector2) -> void:
	paid += n
	while n > 0:
		var sid := _new_stack(_free_spot(from, true))
		while n > 0 and stacks[sid].cards.size() < Defs.STACK_MAX:
			_add_to_stack(_new_card("cash"), sid)
			n -= 1
		_fx("fly", from, Vector2(stacks[sid].x, stacks[sid].y), "cash")


func cash() -> int:
	var n := 0
	for cid in cards:
		if cards[cid].type == "cash":
			n += 1
	return n


## 收买这个人要几张现金：他有签字权的东西越多越贵。
func price(obj: int) -> int:
	var n: int = Defs.BRIBE_BASE
	for eid in world.adj.get(obj, []):
		if world.edges[eid].attr == Defs.SIGN and world.edges[eid].a == obj:
			n += Defs.BRIBE_SIGN
	return mini(n, Defs.BRIBE_MAX)


## 一摞里有一个还不是你的人的人，又有够数的现金：收买成立，现金收走。不够数就什么都不发生。
func _bribe(sid: int) -> void:
	if not stacks.has(sid):
		return
	var s: Dictionary = stacks[sid]
	var money: Array = s.cards.filter(func(cid): return cards[cid].type == "cash")
	for cid in s.cards.duplicate():
		var c: Dictionary = cards[cid]
		if c.type != "person" or c.obj < 0 or allies.has(c.obj) or money.size() < price(c.obj):
			continue
		var cost := price(c.obj)
		_fx_cards("in", money.slice(0, cost), card_pos(cid))
		for i in cost:
			_remove_card(money[i])
		# 找回来的零钱不压在他身上：另放一摞在旁边
		var rest: Array = money.slice(cost)
		if not rest.is_empty():
			for m in rest:
				s.cards.erase(m)
			var nsid := _new_stack(_free_spot(Vector2(s.x + Defs.CARD_W + 16.0, s.y)))
			for m in rest:
				_add_to_stack(m, nsid)
			_touch(sid)
		_fx("link", card_center(cid), card_center(cid), "")
		_turn(c.obj)
		return


## 这个人成了你的人：他自己的事全告诉你（他为谁做事、在哪落脚、经手什么、和谁来往，都算查到了，
## 线索板上点「早就知道」摆出来）；他坐的组织里从此有你的人，它保管的记录不再上锁。
## 别人的事他不知道：那些还得派人去查。
func _turn(obj: int) -> void:
	allies[obj] = true
	var name: String = world.objs[obj].name
	say("%s 成了你的人。" % name)
	for own in world.adj[obj]:
		_learn(own, name + " 交代")
	for eid in world.adj[obj]:
		var e: Dictionary = world.edges[eid]
		if Defs.RELS[e.rel].get("seat", false) and e.a == obj:
			var org: int = e.b
			if not owned.has(org) and seats(org).all(func(st): return allies.has(st[1])):
				owned[org] = true
				say("「%s」现在听你的。" % world.objs[org].name)
				for oe in world.adj[org]:
					_learn(oe, world.objs[org].name + " 的档案")
	_after_known()


## 这张卡是不是这个案子现在能交的答案
func can_answer(ckey: String, cid: int) -> bool:
	if not cases.has(ckey) or cases[ckey].solved or not lit(ckey) or not cards.has(cid):
		return false
	var c: Dictionary = cards[cid]
	return c.case == ckey and c.type != "slot" and c.type != "case" and answers(ckey).has(int(c.obj))


## 结一个案子给多少现金。经营层开着的时候给的是成果，不是现金。
func _case_pay() -> int:
	return Defs.CASE_PAY + Defs.OWN_PAY * owned.size()


func _answer(ckey: String) -> void:
	var c: Dictionary = cases[ckey]
	c.solved = true
	solved += 1
	var e: Dictionary = world.edges[c.answer_edge]
	say("结案：%s —%s— %s" % [world.objs[e.a].name, Defs.edge_label(e.rel, e.attr), world.objs[e.b].name])
	var at := card_pos(c.card)
	# 这个案子的案卷、线索板和板上的卡一起归档
	_fx_cards("in", cards.keys().filter(func(id): return id != c.card and cards[id].case == ckey), at)
	for cid in cards.keys():
		if cards.has(cid) and cards[cid].case == ckey:
			_remove_card(cid)
	for lid in links.keys():
		if links[lid].case == ckey:
			links.erase(lid)
	boards.erase(c.board)
	c.cards = {}
	var pay: int = _case_pay()
	if pay > 0:
		say("报酬 %d。" % pay)
		_pay(pay, at)
	if Defs.NEW_AGENT_AT.has(solved):
		cards[office].inside_n += 1
		say("事务所里来了一名新特工。")
	_fill_cases()


## 调试和测试用的“理想玩家”：看着真相图，挑离答案最近的一个问号。返回 [对象, 问号] 或 []。
func hint(ckey: String) -> Array:
	var c: Dictionary = cases[ckey]
	var best: Array = []
	var best_d := 1 << 30
	for obj in c.cards.keys():
		var slots: Array = Defs.SLOTS[world.objs[obj].kind].duplicate()
		for eid in Gen.slot_edges(world, obj, "pos"):
			slots.append("pos:%d" % eid)
		for slot in slots:
			var state := slot_state(ckey, obj, slot)
			if state == "have":
				return [obj, slot, state]     # 早就知道的事：先摆出来，不花时间
			if not ["q", "lock"].has(state) or not _busy(ckey, obj, slot).is_empty():
				continue
			var objs: Array = c.cards.keys()
			var given: Array = known.keys()
			var d := -2
			for eid in open_edges(ckey, obj, slot):
				if eid == c.answer_edge:
					d = 0
				given.append(eid)
				objs.append(Gen.other(world.edges[eid], obj))
			if d != 0:
				d = Gen.solve(world, objs, given, c.answer_edge).d
				d = 999 if d == -1 else d
			if d < best_d:
				best_d = d
				best = [obj, slot, state]
	return best


## 理想玩家走一步，只发意图（调查立刻完成）。返回做了什么："answer" / "show" / "probe" / ""。演示和测试用。
func auto_step(peer: int = 1) -> String:
	intent(peer, "open", office)
	for key in active_cases():
		var c: Dictionary = cases[key]
		c.open = true
		var ready: Array = answers(key).keys().filter(func(o): return c.cards.has(o) and cards.has(c.cards[o]) and cards[c.cards[o]].type != "slot")
		if not ready.is_empty():          # 说得通的答案已经摆在这块板上：交上去。只是查到了、还没摆出来的，先去摆
			intent(peer, "take", c.cards[ready[0]])
			intent(peer, "move", card_pos(c.card) + Vector2(4, 4))
			intent(peer, "drop", null)
			return "answer"
		var h: Array = hint(key)
		if h.is_empty():
			continue
		var target: int = c.cards[h[0]]
		var pos: bool = str(h[1]).begins_with("pos:")
		if h[2] == "have":
			if pos:
				for id in _slot_cards(target):
					_remove_card(id)
				_toggle_org(target)
			else:
				intent(peer, "show", [target, h[1]])
			return "show"
		if pos:
			if _slot_cards(target).is_empty():
				_toggle_org(target)
			for id in _slot_cards(target):
				if cards[id].slot == h[1]:
					target = id
		for cid in cards.keys():
			if cards[cid].type == "agent" and not agent_busy(cid):
				intent(peer, "link", [cid, target, "" if pos else h[1]])
				debug("finish", 0)
				return "probe"
	return ""


# ---------------------------------------------------------------- 同步

func _note(cid: int) -> String:
	var c: Dictionary = cards[cid]
	match c.type:
		"agent":
			return "调查中" if agent_busy(cid) else "空闲"
		"office":
			return "里面 %d 人\n点一下" % c.inside_n if c.inside_n > 0 else "你的组织"
		"case":
			var cs: Dictionary = cases[c.case]
			return "%s\n%s\n%s" % [Defs.TEMPLATES[cs.tpl].short, "答案出现了" if lit(c.case) else "答案 ?",
				"点一下收起" if cs.open else "点一下展开"]
		"slot":
			return "?\n扣着"
		"org":
			var n := _seats(cid)
			var o: Dictionary = world.objs[c.obj]
			return "%s\n位置 %d/%d%s\n%s" % [Defs.ORG_TYPES[o.sub].label, n[1], n[0], " ＋%d" % n[2] if n[2] > 0 else "",
				"听你的" if owned.has(c.obj) else ("有你的人" if access(c.obj) else "约 %d 人" % o.get("staff", 0))]
		"place", "item":
			return world.objs[c.obj].sub
		"person":
			if allies.has(c.obj):
				return "你的人"
			return "收买 %d" % price(c.obj) if paid > 0 else ""
		"cash":
			return "叠到人身上"
	return ""


## 卡面上画什么：[图标, 一行小字, 几行小项]。小项是 [图标, 数字或 ""]，图标的名字见 ui/icons.gd。
## 说明文字（_note）给右上角的说明面板用；卡面上能画成图标的都画成图标。小字留空时界面写种类的名字。
func _face(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	match c.type:
		"agent":
			return ["agent", "", [[["probe", ""]]] if agent_busy(cid) else []]
		"office":
			return ["office", "", [[["agent", c.inside_n]]] if c.inside_n > 0 else []]
		"case":
			var cs: Dictionary = cases[c.case]
			return ["case", Defs.TEMPLATES[cs.tpl].short, [[["fold" if cs.open else "open", ""]]]]
		"org":
			var n := _seats(cid)
			var o: Dictionary = world.objs[c.obj]
			var rows: Array = [[["seat", "%d/%d" % [n[1], n[0]]]]]
			if n[2] > 0:
				rows.append([["unfold", n[2]]])
			rows.append([["ally", ""]] if access(c.obj) or owned.has(c.obj) else [["people", o.get("staff", 0)]])
			return ["org", Defs.ORG_TYPES[o.sub].label, rows]
		"place", "item":
			return [c.type, world.objs[c.obj].sub, []]
		"person":
			return ["person", "", [[["cash", price(c.obj)]]] if paid > 0 and not allies.has(c.obj) else []]
	return [c.type, "", []]


## 一家组织的位置：[一共几个, 查明几个, 点开能摆出几张（还不知道的，加上早就知道但没摆上这块板的）]
func _seats(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	var out := [0, 0, 0]
	for eid in Gen.slot_edges(world, c.obj, "pos"):
		out[0] += 1
		if known.has(eid):
			out[1] += 1
		if cases.has(c.case) and ["q", "have"].has(slot_state(c.case, c.obj, "pos:%d" % eid)):
			out[2] += 1
	return out


## 卡底的小牌：这张卡身上每个问号的状态。[问号, 名字, 状态, 进度]
func _rows(cid: int) -> Array:
	var c: Dictionary = cards[cid]
	var out: Array = []
	if c.case == "" or c.obj < 0 or c.type == "slot" or c.type == "org":
		return out
	for slot in Defs.SLOTS[world.objs[c.obj].kind]:
		var st := slot_state(c.case, c.obj, slot)
		if st == "none":
			continue
		var j := _busy(c.case, c.obj, slot)
		var why := ""
		if st == "lock":
			var kp := keeper(c.obj)
			var seen := false
			for eid in world.adj[c.obj]:
				seen = seen or (known.has(eid) and Gen.other(world.edges[eid], c.obj) == kp)
			why = "记在「%s」手里，那里没有你的人：只能蹲守" % world.objs[kp].name if seen else "记在保管方手里：先查「归属」找到是谁，或者直接蹲守"
		out.append([slot, Defs.SLOT_NAMES[slot], st, -1.0 if j.is_empty() else 1.0 - j.left / j.total, why])
	return out


func snapshot() -> Dictionary:
	var arr: Array = []
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		var cs: Array = []
		for cid in s.cards:
			if _hidden(cid):
				continue
			var c: Dictionary = cards[cid]
			var mark := 0
			if c.case != "" and cases.has(c.case) and lit(c.case) and (c.type == "case" or can_answer(c.case, cid)):
				mark = 1
			elif c.obj >= 0 and c.type != "slot" and (allies.has(c.obj) or owned.has(c.obj)):
				mark = 2
			cs.append([cid, c.type, c.hp, c.uses, c.inside, _note(cid), c.name, _rows(cid), mark, _face(cid)])
		if not cs.is_empty():
			arr.append({"i": sid, "x": s.x, "y": s.y, "h": s.holder, "p": -1.0, "c": cs, "w": ""})
	var larr: Array = []
	for lid in links:
		var l: Dictionary = links[lid]
		if not cards.has(l.a) or not cards.has(l.b) or _hidden(l.a) or _hidden(l.b):
			continue
		var st: String = l.state
		if st == "yes" and cases[l.case].answer_edge == l.eid:
			st = "ans"
		larr.append([lid, l.a, l.b, 1.0 - l.left / l.total if st == "run" else 0.0, st, l.label])
	var barr: Array = []
	for b in balls:
		barr.append([b.x, b.y, b.moving, b.holder, b.aimer])
	var bshow := {}
	var btitle := {}
	var clist: Array = []
	for k in active_cases():
		var c: Dictionary = cases[k]
		clist.append([c.q, lit(k), c.open])
		if c.open:
			bshow[c.board] = boards[c.board]
			btitle[c.board] = c.q
	var st_i := stage()
	var guide: Dictionary = Defs.STAGES[st_i] if st_i < Defs.STAGES.size() else Defs.FREE
	return {"scene": "table", "paused": paused, "result": result, "ts": time_scale, "log": log.duplicate(),
		"stacks": arr, "cur": cursors.duplicate(), "t": elapsed, "boards": bshow, "btitle": btitle, "links": larr,
		"balls": barr, "fx": fx.duplicate(), "tut": {}, "shop": false,
		"solved": solved, "stage": st_i, "guide": {"title": guide.title, "text": guide.text}, "cases": clist,
		"done": exhausted and active_cases().is_empty(),
		"cash": cash(), "allies": allies.size(), "owned": owned.size(), "players": maxi(1, peers.size())}
