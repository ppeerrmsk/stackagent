extends RefCounted
## 权威桌面状态和全部规则。不依赖节点，只有主机持有。
##
## 桌面上是“你拥有和正在用的东西”：特工、事务所、案子卡。
## 线索板上是“你知道的东西”：每个案子一块，查出来的对象和线都画在上面。
## 调查 = 从特工连一条线到线索板上某个对象的一个问号（或组织里的一个位置），
## 等一段时间，把真相图里的那几条线翻出来。
##
## 缺东西就不允许行动：条件不够的意图直接忽略，不产生任何提示。

const Defs = preload("res://data/defs.gd")
const Gen = preload("res://core/world_gen.gd")

var rng := RandomNumberGenerator.new()
var world := {}
var known := {}          # 已经查明的边 id -> true
var used := {}           # 已经当过答案的边 id -> true
var agents := {}         # 键 -> {key, name, x, y, h, job}   job = {} 或 {case, obj, slot, left, total}
var cases := {}          # 键 -> {key, tpl, q, subject, answer_edge, answer_obj, cells, x, y, h, solved, depth, sig}
var office := {"x": 0.0, "y": 0.0, "h": 0}
var held := {}           # peer -> 桌面卡的键
var log: Array = []
var t := 0.0
var speed := 1.0
var paused := false
var solved := 0
var case_seq := 0
var exhausted := false   # 真相图里已经挑不出新案子


func _init(seed_value: int = -1) -> void:
	reset(seed_value)


func reset(seed_value: int = -1) -> void:
	if seed_value < 0:
		rng.randomize()
		seed_value = rng.randi() & 0x7fffffff
	rng.seed = seed_value
	world = Gen.generate(seed_value)
	known = {}
	used = {}
	agents = {}
	cases = {}
	held = {}
	log = []
	t = 0.0
	speed = 1.0
	paused = false
	solved = 0
	case_seq = 0
	exhausted = false
	office = {"x": Defs.OFFICE_POS.x, "y": Defs.OFFICE_POS.y, "h": 0}
	_add_agent()
	_say("事务所开张。")
	_fill_cases()


# ---------------------------------------------------------------- 小工具

func _say(text: String) -> void:
	log.append(text)
	if log.size() > 6:
		log.pop_front()


func _add_agent() -> void:
	var n := agents.size()
	var key := "a%d" % (n + 1)
	agents[key] = {"key": key, "name": Defs.AGENT_NAMES[n % Defs.AGENT_NAMES.size()],
		"x": Defs.AGENT_START.x, "y": Defs.AGENT_START.y - n * (Defs.AGENT_SIZE.y + 16.0), "h": 0, "job": {}}


func stage() -> int:
	return mini(solved, Defs.STAGES.size())


func card_pos(key: String) -> Vector2:
	var c: Dictionary = _table_card(key)
	return Vector2(c.x, c.y)


func _table_card(key: String) -> Dictionary:
	if key == "office":
		return office
	if agents.has(key):
		return agents[key]
	return cases.get(key, {})


func obj_pos(ckey: String, obj: int) -> Vector2:
	var c: Dictionary = cases[ckey]
	return Vector2(c.x, c.y) + Defs.BOARD_OFF + c.cells[obj]


func active_cases() -> Array:
	return cases.keys().filter(func(k): return not cases[k].solved)


# ---------------------------------------------------------------- 案子

## 保持该有的案子数量：前四课一次一个，之后同时两个。
func _fill_cases() -> void:
	var want: int = 1 if solved < Defs.STAGES.size() else Defs.FREE.cases
	while active_cases().size() < want and not exhausted:
		if not _new_case():
			exhausted = true


func _new_case() -> bool:
	var exclude := known.duplicate()
	exclude.merge(used)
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
	if made.is_empty():
		return false
	case_seq += 1
	var key := "c%d" % case_seq
	var n := case_seq - 1
	made.key = key
	made.x = Defs.CASE_START.x + (n % 2) * Defs.CASE_STEP.x
	made.y = Defs.CASE_START.y + (n / 2) * Defs.CASE_STEP.y
	made.h = 0
	made.solved = false
	made.cells = {}
	cases[key] = made
	used[made.answer_edge] = true
	for i in made.starts.size():
		made.cells[made.starts[i]] = Vector2(0, i * Defs.CELL.y)
	for eid in made.given:
		known[eid] = true
	_say("新案子：" + made.q)
	return true


## 新卡落在线索板上：离 near 最近的空位，优先往右。之后玩家可以随手挪。
func _place(c: Dictionary, obj: int, near: Vector2) -> void:
	if c.cells.has(obj):
		return
	var taken := {}
	for o in c.cells:
		taken[Vector2i((c.cells[o] / Defs.CELL).round())] = true
	var from := Vector2i((near / Defs.CELL).round())
	var best := Vector2i.ZERO
	var best_d := 1e9
	for y in range(-2, 60):
		for x in range(-2, Defs.BOARD_COLS + 4):
			var cell := Vector2i(x, y)
			if taken.has(cell):
				continue
			var d: float = absf(x - from.x - 0.6) + absf(y - from.y) * 1.2
			if y < 0 or x < 0:
				d += 3.0
			if d < best_d:
				best_d = d
				best = cell
	c.cells[obj] = Vector2(best.x * Defs.CELL.x, best.y * Defs.CELL.y)


## 答案那条线已经查明了吗（亮起答案槽）。
func lit(ckey: String) -> bool:
	return known.has(cases[ckey].answer_edge)


# ---------------------------------------------------------------- 问号

## 这个问号（或组织里的位置 "pos:<边>"）在这块线索板上现在能翻出来的边。
func open_edges(ckey: String, obj: int, slot: String) -> Array:
	var c: Dictionary = cases[ckey]
	var out: Array = []
	var eids: Array = [int(slot.trim_prefix("pos:"))] if slot.begins_with("pos:") else Gen.slot_edges(world, obj, slot)
	for eid in eids:
		if not world.edges.has(eid):
			continue
		var e: Dictionary = world.edges[eid]
		if e.a != obj and e.b != obj:
			continue
		if e.hide == Gen.side(e, obj):
			continue
		if not known.has(eid) or not c.cells.has(Gen.other(e, obj)):
			out.append(eid)
	return out


## "q" = 能查；"dark" = 被掩盖，从这一头查不到；"known" = 都查明了；"none" = 这里什么都没有。
func slot_state(ckey: String, obj: int, slot: String) -> String:
	var eids: Array = [int(slot.trim_prefix("pos:"))] if slot.begins_with("pos:") else Gen.slot_edges(world, obj, slot)
	if eids.is_empty():
		return "none"
	if not open_edges(ckey, obj, slot).is_empty():
		return "q"
	for eid in eids:
		if not known.has(eid):
			return "none" if slot.begins_with("pos:") else "dark"
	return "known"


func _busy(ckey: String, obj: int, slot: String) -> Dictionary:
	for k in agents:
		var j: Dictionary = agents[k].job
		if not j.is_empty() and j.case == ckey and j.obj == obj and j.slot == slot:
			return j
	return {}


func can_probe(akey: String, ckey: String, obj: int, slot: String) -> bool:
	if not agents.has(akey) or not agents[akey].job.is_empty() or not cases.has(ckey):
		return false
	if not cases[ckey].cells.has(obj) or not _busy(ckey, obj, slot).is_empty():
		return false
	if world.objs[obj].kind == "org" != slot.begins_with("pos:"):
		return false
	return slot_state(ckey, obj, slot) == "q"


func _probe(akey: String, ckey: String, obj: int, slot: String) -> void:
	if not can_probe(akey, ckey, obj, slot):
		return
	var total := Defs.RECALL_TIME
	for eid in open_edges(ckey, obj, slot):
		if not known.has(eid):
			total = Defs.PROBE_TIME
	agents[akey].job = {"case": ckey, "obj": obj, "slot": slot, "left": total, "total": total}


func _finish(akey: String) -> void:
	var j: Dictionary = agents[akey].job
	agents[akey].job = {}
	if not cases.has(j.case):
		return
	var c: Dictionary = cases[j.case]
	for eid in open_edges(j.case, j.obj, j.slot):
		var e: Dictionary = world.edges[eid]
		var nb: int = Gen.other(e, j.obj)
		if not known.has(eid):
			known[eid] = true
			_say("%s 查明：%s —%s— %s" % [agents[akey].name, world.objs[e.a].name, Defs.edge_label(e.rel, e.attr), world.objs[e.b].name])
		_place(c, nb, c.cells[j.obj])
	# 答案那条线一旦查明，它的两头都放到自己案子的线索板上
	for k in active_cases():
		var cc: Dictionary = cases[k]
		if known.has(cc.answer_edge):
			var ae: Dictionary = world.edges[cc.answer_edge]
			var anchor: Vector2 = cc.cells.get(ae.a, cc.cells.get(ae.b, Vector2.ZERO))
			_place(cc, ae.a, anchor)
			_place(cc, ae.b, anchor)


func can_answer(ckey: String, obj: int) -> bool:
	return cases.has(ckey) and not cases[ckey].solved and lit(ckey) and cases[ckey].answer_obj == obj


func _answer(ckey: String, obj: int) -> void:
	if not can_answer(ckey, obj):
		return
	var c: Dictionary = cases[ckey]
	c.solved = true
	solved += 1
	var e: Dictionary = world.edges[c.answer_edge]
	_say("结案：%s —%s— %s" % [world.objs[e.a].name, Defs.edge_label(e.rel, e.attr), world.objs[e.b].name])
	if Defs.NEW_AGENT_AT.has(solved) and agents.size() < Defs.AGENT_NAMES.size():
		_add_agent()
		_say("总部派来一名新特工。")
	_fill_cases()


## 调试和测试用的“理想玩家”：看着真相图，挑离答案最近的一个问号。返回 [对象, 问号] 或 []。
func hint(ckey: String) -> Array:
	var c: Dictionary = cases[ckey]
	var best: Array = []
	var best_d := 1 << 30
	for obj in c.cells.keys():
		var slots: Array = Defs.SLOTS[world.objs[obj].kind].duplicate()
		for eid in Gen.slot_edges(world, obj, "pos"):
			slots.append("pos:%d" % eid)
		for slot in slots:
			if slot_state(ckey, obj, slot) != "q" or not _busy(ckey, obj, slot).is_empty():
				continue
			var objs: Array = c.cells.keys()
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
				best = [obj, slot]
	return best


# ---------------------------------------------------------------- 意图

func intent(peer: int, kind: String, arg: Variant) -> void:
	match kind:
		"take":
			take(peer, arg)
		"move":
			move(peer, arg)
		"drop":
			drop(peer)
		"leave":
			drop(peer)
		"probe":
			if arg is Array and arg.size() == 4:
				_probe(str(arg[0]), str(arg[1]), int(arg[2]), str(arg[3]))
		"answer":
			if arg is Array and arg.size() == 2:
				_answer(str(arg[0]), int(arg[1]))
		"place":
			# 把线索板上的一张卡挪到别处
			if arg is Array and arg.size() == 3 and arg[2] is Vector2 and cases.has(str(arg[0])) and cases[str(arg[0])].cells.has(int(arg[1])):
				var pc: Dictionary = cases[str(arg[0])]
				pc.cells[int(arg[1])] = (arg[2] as Vector2).clamp(Vector2.ZERO, Defs.TABLE_SIZE - Defs.CARD) - Vector2(pc.x, pc.y) - Defs.BOARD_OFF
		"pause":
			paused = not paused
		"restart":
			reset()
		"debug":
			if arg is Array and arg.size() == 2:
				if arg[0] == "speed":
					speed = clampf(float(arg[1]), 1.0, 10.0)
				elif arg[0] == "finish":
					for k in agents:
						if not agents[k].job.is_empty():
							agents[k].job.left = 0.0


func take(peer: int, key: Variant) -> void:
	var c := _table_card(str(key))
	if c.is_empty() or c.h != 0 or held.has(peer):
		return
	c.h = peer
	held[peer] = str(key)


func move(peer: int, pos: Variant) -> void:
	if not held.has(peer) or not pos is Vector2:
		return
	var c := _table_card(held[peer])
	c.x = clampf(pos.x, 0.0, Defs.TABLE_SIZE.x - 100.0)
	c.y = clampf(pos.y, 0.0, Defs.TABLE_SIZE.y - 100.0)


func drop(peer: int) -> void:
	if held.has(peer):
		_table_card(held[peer]).h = 0
		held.erase(peer)


# ---------------------------------------------------------------- 时间

func tick(dt: float) -> void:
	if paused:
		return
	dt *= speed
	t += dt
	for k in agents.keys():
		var j: Dictionary = agents[k].job
		if j.is_empty():
			continue
		j.left -= dt
		if j.left <= 0.0:
			_finish(k)


# ---------------------------------------------------------------- 快照

func _row(ckey: String, obj: int, slot: String, name: String) -> Dictionary:
	var st := slot_state(ckey, obj, slot)
	var j := _busy(ckey, obj, slot)
	return {"k": slot, "name": name, "st": st, "p": -1.0 if j.is_empty() else 1.0 - j.left / j.total}


func _obj_snap(ckey: String, obj: int) -> Dictionary:
	var o: Dictionary = world.objs[obj]
	var pos := obj_pos(ckey, obj)
	var rows: Array = []
	if o.kind == "org":
		# 组织是容器：每一行是它的一个位置
		for eid in Gen.slot_edges(world, obj, "pos"):
			var e: Dictionary = world.edges[eid]
			var r := _row(ckey, obj, "pos:%d" % eid, "")
			if r.st == "none":
				continue
			var nb: Dictionary = world.objs[Gen.other(e, obj)]
			var what: String = e.attr if e.rel == "works" else nb.sub
			r.name = what
			r.who = nb.name if r.st == "known" else ""
			rows.append(r)
	else:
		for slot in Defs.SLOTS[o.kind]:
			var r := _row(ckey, obj, slot, Defs.SLOT_NAMES[slot])
			if r.st != "none":
				rows.append(r)
	return {"id": obj, "kind": o.kind, "name": o.name, "sub": o.sub, "x": pos.x, "y": pos.y, "rows": rows,
		"note": "雇员约 %d 人" % o.staff if o.has("staff") else ""}


func snapshot() -> Dictionary:
	var st := stage()
	var guide: Dictionary = Defs.STAGES[st] if st < Defs.STAGES.size() else Defs.FREE
	var d := {"scene": "table", "t": t, "paused": paused, "ts": speed, "solved": solved, "stage": st,
		"guide": {"title": guide.title, "text": guide.text}, "log": log.duplicate(), "done": exhausted and active_cases().is_empty(),
		"office": {"x": office.x, "y": office.y, "h": office.h}, "agents": [], "cases": []}
	for k in agents:
		var a: Dictionary = agents[k]
		var job := {}
		if not a.job.is_empty():
			job = {"case": a.job.case, "obj": a.job.obj, "slot": a.job.slot, "p": 1.0 - a.job.left / a.job.total}
		d.agents.append({"key": k, "name": a.name, "x": a.x, "y": a.y, "h": a.h, "job": job})
	for k in cases:
		var c: Dictionary = cases[k]
		var is_lit := lit(k)
		var cs := {"key": k, "q": c.q, "x": c.x, "y": c.y, "h": c.h, "solved": c.solved, "lit": is_lit,
			"ans": c.answer_obj if is_lit else -1, "objs": [], "edges": []}
		for obj in c.cells:
			cs.objs.append(_obj_snap(k, obj))
		for eid in known:
			var e: Dictionary = world.edges[eid]
			if c.cells.has(e.a) and c.cells.has(e.b):
				cs.edges.append({"a": e.a, "b": e.b, "label": Defs.edge_label(e.rel, e.attr), "ans": eid == c.answer_edge})
		d.cases.append(cs)
	return d
