extends RefCounted
## 权威桌面状态与经营循环。只有主机持有；客户端只看 snapshot()。
## 不依赖任何节点，可在无头测试里直接跑。

const Defs = preload("res://data/defs.gd")

var cards := {}    # id -> {type, hp, uses, stack}
var stacks := {}   # id -> {x, y, holder, cards[], progress, recipe, combat_t, idle_t}
var next_id := 1
var moon := 1
var moon_t := 0.0
var elapsed := 0.0
var paused := false
var result := ""   # "" / "won" / "lost"
var log: Array = []
var cursors := {}
var rng := RandomNumberGenerator.new()
var boards := {}   # id -> Rect2            案情板
var links := {}    # id -> {a, b, progress, recipe}   毛线
var balls: Array = []   # {x, y, vx, vy, holder, aimer, moving, slow}
var fx: Array = []      # [id, kind, from, to, type] 给界面播的一次性效果
var fx_id := 0
var phys_acc := 0.0
var facts := {}        # "类型a|类型b" -> true/false  已经验证过的关系
var known := {}        # 已经可以打交道的组织
var coop_uses := 0     # 合作协议剩余的调用次数
var coop_done := false
var time_scale := 1.0  # 调试用的时间倍速
var tut := 0           # 新手引导做到第几步（Defs.TUTORIAL 的下标）
var tut_done := false  # 引导结束：开始计月，开放黑市、购买区和弹球
var flags := {}        # 已经做过一次的工作（配方 id）


func _init() -> void:
	rng.randomize()
	reset()


func reset() -> void:
	time_scale = 1.0
	cards.clear()
	stacks.clear()
	next_id = 1
	moon = 1
	moon_t = 0.0
	elapsed = 0.0
	paused = false
	result = ""
	log.clear()
	boards.clear()
	links.clear()
	balls.clear()
	phys_acc = 0.0
	facts.clear()
	known.clear()
	coop_uses = 0
	coop_done = false
	tut = 0
	tut_done = false
	flags.clear()
	for e in Defs.START:
		var sid := spawn(e[0], e[1])
		for i in range(1, e[2]):
			_add_to_stack(_new_card(e[0]), sid)
	say("一个不肯报名字的男人在约好的地方等着。派你的特工过去。")


func say(msg: String) -> void:
	log.append(msg)
	while log.size() > 6:
		log.pop_front()


# ---------------------------------------------------------------- 基础操作

func _new_card(type: String) -> int:
	var id := next_id
	next_id += 1
	var d: Dictionary = Defs.CARDS[type]
	cards[id] = {"type": type, "hp": d.get("hp", 0), "uses": d.get("uses", 0), "stack": 0,
		"inside": [], "own": not d.get("npc", false), "got": []}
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


func _counts(s: Dictionary) -> Dictionary:
	var out := {}
	for cid in s.cards:
		var t: String = cards[cid].type
		out[t] = out.get(t, 0) + 1
	return out


## 牌摞内容变化后调用：进度清零并重新匹配配方。
func _touch(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	s.progress = 0.0
	s.recipe = _match(s)


func _match(s: Dictionary) -> int:
	s.why = ""
	var worker := -1
	var workers := 0
	var others := {}
	for cid in s.cards:
		var t: String = cards[cid].type
		var k: String = Defs.kind(t)
		if k == "enemy" or k == "pack":
			return -1
		if k == "individual" and not Defs.CARDS[t].get("npc", false):
			workers += 1
			worker = cid
		else:
			others[t] = others.get(t, 0) + 1
	if workers != 1:
		return -1
	for i in Defs.RECIPES.size():
		var r: Dictionary = Defs.RECIPES[i]
		if others.get(r.host, 0) != 1:
			continue
		var why := ""
		if not cards[worker].own:
			why = "未归属，不能调用"
		for t in others:
			if t != r.host and not r.inputs.has(t):
				why = "有用不上的卡"
		for t in r.inputs:
			if others.get(t, 0) < r.inputs[t]:
				why = "缺 " + Defs.CARDS[t].name
		var host := _find_in(s, r.host)
		for n in r.get("need", []):
			if not cards[host].inside.has(n):
				why = "缺 " + Defs.CARDS[n].name
		if why == "":
			if r.get("coop", 0) > 0 and coop_uses <= 0:
				why = "合作次数用完"
			elif (r.has("once") and _exists(r.once)) or (r.get("once_run", false) and flags.has(r.id)):
				why = "已经做过"
			elif r.id == "withdraw" and cards[host].uses <= 0:
				why = "账户已空"
			elif r.id == "heal" and cards[worker].hp >= int(Defs.CARDS[cards[worker].type].hp):
				why = "没有受伤"
		if why == "":
			s.why = ""
			return i
		s.why = why
	return -1


func _find_in(s: Dictionary, type: String) -> int:
	for cid in s.cards:
		if cards[cid].type == type:
			return cid
	return -1


func _exists(type: String) -> bool:
	for cid in cards:
		if cards[cid].type == type:
			return true
	return false


func _is_member(cid: int) -> bool:
	return Defs.kind(cards[cid].type) == "individual" and cards[cid].own


func _speed(s: Dictionary) -> float:
	if Defs.RECIPES[s.recipe].id == "assay" and _find_in(s, "researcher") != -1:
		return 2.0   # 研究员做检验快一倍
	return 1.0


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


func _free_spot(near: Vector2) -> Vector2:
	for dy in [0, 1, -1, 2, -2, 3]:
		for dx in [0, 1, -1, 2, -2, 3, -3, 4]:
			var p := _clamp_pos(near + Vector2(dx * 96.0, dy * 136.0))
			if not _blocked(p):
				return p
	return _clamp_pos(near)


## 产出一张卡：附近有同类纯牌摞就并进去，否则另放一个空位。
func _emit(type: String, near: Vector2) -> void:
	if Defs.kind(type) == "resource":
		for sid in stacks:
			var s: Dictionary = stacks[sid]
			if s.holder != 0 or s.cards.size() >= Defs.STACK_MAX:
				continue
			if Vector2(s.x, s.y).distance_to(near) > 230.0:
				continue
			var cnt := _counts(s)
			if cnt.size() == 1 and cnt.has(type):
				_add_to_stack(_new_card(type), sid)
				return
	spawn(type, _free_spot(near))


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
		"skiptut":
			skip_tutorial()
		"gdrop":
			if arg is Array and arg.size() == 2 and arg[0] is Array and arg[1] is Vector2:
				group_drop(peer, arg[0], arg[1])
		"open":
			open_pack(int(arg))
		"pause":
			if result == "":
				paused = not paused
		"restart":
			reset()
		"cursor":
			if arg is Vector2:
				cursors[peer] = arg
		"board":
			if arg is Rect2:
				add_board(arg)
		"unboard":
			boards.erase(arg)
		"link":
			if arg is Array and arg.size() == 2:
				add_link(int(arg[0]), int(arg[1]))
		"unlink":
			links.erase(arg)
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

	_progress()


# ---------------------------------------------------------------- 调试指令

## 调试用，不是玩法：
##   spawn [类型, 位置]  调出一张卡（事态会连同它带的敌人一起出现）
##   kill  卡 id         删掉一张卡
##   speed 倍数          时间倍速
##   moon  -             立刻到月末（付薪水、来敌人）
##   finish -            正在进行的工作和核验立刻完成
func debug(cmd: String, arg: Variant) -> void:
	match cmd:
		"spawn":
			if arg is Array and arg.size() == 2 and arg[1] is Vector2 and Defs.CARDS.has(arg[0]):
				var t: String = arg[0]
				if Defs.EVENTS.has(t):
					spawn_event(t)
				else:
					spawn(t, _free_spot(arg[1]))
				say("[调试] 调出 %s" % Defs.CARDS[t].name)
		"kill":
			if typeof(arg) == TYPE_INT and cards.has(arg):
				say("[调试] 删除 %s" % Defs.CARDS[cards[arg].type].name)
				_remove_card(arg)
				_check_lost()
		"speed":
			time_scale = clampf(float(arg), 0.1, 20.0)
		"moon":
			moon_t = Defs.MOON_SECONDS
			say("[调试] 跳到月末")
		"finish":
			for sid in stacks:
				if stacks[sid].recipe >= 0:
					stacks[sid].progress = Defs.RECIPES[stacks[sid].recipe].time
			for lid in links:
				if links[lid].state == "run":
					links[lid].progress = Defs.VERIFY_SECONDS
			say("[调试] 进行中的工作和核验立刻完成")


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
	if _try_verify(sid, center):
		return
	if tut_done:   # 黑市和购买区在引导结束后才开放
		if Defs.SELL_RECT.has_point(center):
			_sell(sid)
			return
		for pack in Defs.PACK_ZONES:
			if Defs.PACK_ZONES[pack].has_point(center):
				_buy(sid, pack)
				return
	var target := _merge_target(sid, center)
	if target != -1:
		for cid in s.cards:
			stacks[target].cards.append(cid)
			cards[cid].stack = target
		stacks.erase(sid)
		_touch(target)
		_absorb_in_stack(target)
		if stacks.has(target):
			_receive(target)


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


func _merge_target(sid: int, center: Vector2) -> int:
	var s: Dictionary = stacks[sid]
	var best := -1
	var best_d := INF
	for oid in stacks:
		if oid == sid:
			continue
		var o: Dictionary = stacks[oid]
		if o.holder != 0:
			continue
		if not _stack_rect(o).has_point(center):
			continue
		if s.cards.size() + o.cards.size() > Defs.STACK_MAX:
			continue
		if _has_pack(s) or _has_pack(o):
			continue
		var d := Vector2(o.x, o.y).distance_to(Vector2(s.x, s.y))
		if d < best_d:
			best_d = d
			best = oid
	return best


func _has_pack(s: Dictionary) -> bool:
	for cid in s.cards:
		if Defs.is_pack(cards[cid].type):
			return true
	return false


func _below_zone(zone: Rect2) -> Vector2:
	return _free_spot(Vector2(zone.position.x + 40.0, zone.end.y + 30.0))


func _sell(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var coins := 0
	for cid in s.cards.duplicate():
		var v: int = Defs.CARDS[cards[cid].type].get("sell", -1)
		if v >= 0:
			coins += v
			_remove_card(cid)
	if stacks.has(sid):
		# 剩下的是不可卖的卡，弹回区域下方
		s.x = -9999.0
		var p := _below_zone(Defs.SELL_RECT)
		s.x = p.x
		s.y = p.y
	for i in coins:
		_emit("cash", Vector2(Defs.SELL_RECT.position.x - 110.0, Defs.SELL_RECT.end.y + 30.0))
	if coins > 0:
		say("出售得到 %d 现金。" % coins)


func _buy(sid: int, pack: String) -> void:
	var s: Dictionary = stacks[sid]
	var cost: int = Defs.PACKS[pack].cost
	var cnt := _counts(s)
	var ok: bool = cnt.size() == 1 and cnt.get("cash", 0) >= cost
	var zone: Rect2 = Defs.PACK_ZONES[pack]
	if ok:
		for i in cost:
			_remove_card(s.cards[s.cards.size() - 1])
		spawn(pack, _below_zone(zone))
		say("买了%s，点一下它就飞出一张卡。" % Defs.CARDS[pack].name)
	else:
		say("%s需要 %d 张现金（只放现金）。" % [Defs.CARDS[pack].name, cost])
	if stacks.has(sid):
		s.x = -9999.0
		var p := _below_zone(zone)
		s.x = p.x
		s.y = p.y


## 点一下卡包：飞出一张卡，拿完为止。里面有什么在第一次点开时定下来。
func open_pack(cid: int) -> void:
	if result != "" or not cards.has(cid):
		return
	var c: Dictionary = cards[cid]
	var type: String = c.type
	if not Defs.is_pack(type) or stacks[c.stack].holder != 0:
		return
	if not c.has("loot"):
		c.loot = Defs.PACKS[type].fixed.duplicate()
		for i in Defs.PACKS[type].rolls:
			c.loot.append(_roll(Defs.PACKS[type].table))
	var from := card_pos(cid)
	var t: String = c.loot.pop_front()
	var to := _free_spot(from + Vector2(0.0, 136.0))
	var nsid := spawn(t, to)
	if Defs.kind(t) == "individual":
		cards[stacks[nsid].cards[0]].own = false
	_fx("fly", from, to, t)
	say("%s里飞出：%s" % [Defs.CARDS[type].name, Defs.CARDS[t].name])
	if c.loot.is_empty():
		_remove_card(cid)


## 卡包里还剩几张
func pack_left(cid: int) -> int:
	var c: Dictionary = cards[cid]
	if c.has("loot"):
		return c.loot.size()
	return Defs.PACKS[c.type].fixed.size() + Defs.PACKS[c.type].rolls


func _roll(table: Array) -> String:
	var total := 0
	for e in table:
		total += e[1]
	var r := rng.randi_range(1, total)
	for e in table:
		r -= e[1]
		if r <= 0:
			return e[0]
	return table[0][0]


# ---------------------------------------------------------------- 时间推进

func tick(dt: float) -> void:
	if result != "" or paused:
		return
	dt *= time_scale
	elapsed += dt
	if tut_done:   # 引导期间不计月：没有薪水，也没有敌人
		moon_t += dt
		if moon_t >= Defs.MOON_SECONDS:
			_end_moon()
	for sid in stacks.keys():
		if result != "":
			return
		if not stacks.has(sid):
			continue
		var s: Dictionary = stacks[sid]
		if _has_enemy(s):
			if _agents_in(s).is_empty():
				if Defs.CARDS[cards[s.cards[0]].type].get("lair", false):
					continue   # 守巢的敌人不主动出击
				s.idle_t += dt
				if s.idle_t >= Defs.RAID_SECONDS and _enemy_raid(sid):
					s.idle_t = 0.0
				elif s.idle_t >= Defs.ENEMY_JUMP_SECONDS:
					s.idle_t = 0.0
					_enemy_jump(sid)
			else:
				s.idle_t = 0.0
				_combat(sid, dt)
		elif s.holder == 0 and s.cards.size() >= 2:
			# 条件会被别处改变（合作次数、账户余额……），所以每次都重新核对
			var m := _match(s)
			if m != s.recipe:
				s.recipe = m
				s.progress = 0.0
			elif m >= 0:
				s.progress += dt * _speed(s)
				if s.progress >= Defs.RECIPES[m].time:
					_complete(sid)
	_tick_links(dt)
	_progress()
	phys_acc += dt
	while phys_acc >= Defs.BALL_STEP:
		phys_acc -= Defs.BALL_STEP
		_ball_step(Defs.BALL_STEP)


## 牌摞里的本方成员
func _agents_in(s: Dictionary) -> Array:
	var out: Array = []
	for cid in s.cards:
		if _is_member(cid):
			out.append(cid)
	return out


func _complete(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var r: Dictionary = Defs.RECIPES[s.recipe]
	var near := Vector2(s.x + 96.0, s.y)
	var host := _find_in(s, r.host)
	var worker: int = _agents_in(s)[0]
	coop_uses -= int(r.get("coop", 0))
	for t in r.consume:
		for i in r.consume[t]:
			_remove_card(_find_in(s, t))
	var outs: Array = r.out.duplicate()
	if r.has("first") and not flags.has(r.id):
		outs.append_array(r.first)
	match r.id:
		"meet":
			say("神秘男人：“这个账户归你，里面的钱随便用。条件只有一个——查出我是谁。”")
		"read":
			say("收款方有两个名字：白鹭生物、灰塔基金会。特工也摸出了看账的门道。")
		"refer":
			say("线人：“这个人信得过。”拖到帷幕事务所上才算入伙。")
		"tip":
			say("线人从厂里顺出来一份原料。")
		"withdraw":
			if not flags.has(r.id):
				say("柜台随现金附了一份转账记录。")
			cards[host].uses -= 1
		"heal":
			cards[worker].hp = int(Defs.CARDS[cards[worker].type].hp)
			say("%s在安全屋里恢复了。" % Defs.CARDS[cards[worker].type].name)
		"produce":
			if cards[host].inside.has("stdprod"):
				outs.append("serum")
		"inspect":
			say("顺着交接单找到了一处血清工坊。它归谁运营，还得上案情板证实。")
		"assay":
			say("检测报告出来了：样本里有不属于人类的血液成分。")
	flags[r.id] = true
	for t in outs:
		if Defs.kind(t) == "resource":
			_emit(t, near)
		else:
			var nsid := spawn(t, _free_spot(near))
			if Defs.kind(t) == "individual":
				cards[stacks[nsid].cards[0]].own = false   # 只是认识了，还没雇
			elif Defs.EVENTS.has(t):
				say("新事态：%s —— %s" % [Defs.CARDS[t].name, Defs.EVENTS[t].text])
	if stacks.has(sid):
		_touch(sid)
	_check_events()


func _combat(sid: int, dt: float) -> void:
	var s: Dictionary = stacks[sid]
	s.combat_t += dt
	if s.combat_t < Defs.COMBAT_INTERVAL:
		return
	s.combat_t = 0.0
	var agents := _agents_in(s)
	var enemies: Array = []
	for cid in s.cards:
		if Defs.is_enemy(cards[cid].type):
			enemies.append(cid)
	var dmg := 0
	for a in agents:
		dmg += attack_of(a, agents)
	# 敌人打摞里最后一名成员；护具每次少受 1 点
	var target: int = agents[agents.size() - 1]
	var block: int = cards[target].inside.count("armor")
	for e in enemies:
		cards[target].hp -= maxi(0, int(Defs.CARDS[cards[e].type].atk) - block)
	cards[enemies[0]].hp -= dmg
	var pos := Vector2(s.x, s.y)
	if cards[enemies[0]].hp <= 0:
		var etype: String = cards[enemies[0]].type
		_remove_card(enemies[0])
		say("打败了%s。" % Defs.CARDS[etype].name)
		for i in int(Defs.CARDS[etype].get("reward", 0)):
			_emit("cash", pos + Vector2(96.0, 0.0))
		for cid in cards:
			var ev: Dictionary = Defs.EVENTS.get(cards[cid].type, {})
			for i in ev.get("need", []).size():
				if ev.need[i][0] == "kill" and ev.need[i][1] == etype:
					_got(cid)[i] = 1
	if cards[target].hp <= 0:
		var tname: String = Defs.CARDS[cards[target].type].name
		_spill(target)
		_remove_card(target)
		say("一名%s倒下了。" % tname)
	_check_events()
	_check_lost()


## 一名成员的攻击：自身 + 配枪；同摞里只要有人会交叉火力，每人再 +1
func attack_of(cid: int, team: Array) -> int:
	var a: int = int(Defs.CARDS[cards[cid].type].atk) + cards[cid].inside.count("sidearm")
	for m in team:
		if cards[m].inside.has("crossfire"):
			return a + 1
	return a


func _enemy_jump(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var from := Vector2(s.x, s.y)
	var best := -1
	var best_d := INF
	for oid in stacks:
		if oid == sid:
			continue
		var o: Dictionary = stacks[oid]
		if o.holder != 0 or _agents_in(o).is_empty():
			continue
		var d := Vector2(o.x, o.y).distance_to(from)
		if d < best_d:
			best_d = d
			best = oid
	if best == -1:
		return
	for cid in s.cards.duplicate():
		if Defs.is_enemy(cards[cid].type):
			s.cards.erase(cid)
			stacks[best].cards.insert(0, cid)
			stacks[best].y -= Defs.STRIP
			cards[cid].stack = best
	if s.cards.is_empty():
		stacks.erase(sid)
	else:
		_touch(sid)
	_touch(best)
	stacks[best].combat_t = 0.0
	say("敌人缠上了一名特工！")


func _end_moon() -> void:
	moon_t = 0.0
	var agents: Array = []
	var cash: Array = []
	for cid in cards:
		if _is_member(cid):
			agents.append(cid)
		elif cards[cid].type == "cash":
			cash.append(cid)
	# 发薪：生命最低的先领。领到的回满生命；没领到的不回血，并且每欠一人就有人找上门。
	agents.sort_custom(func(a, b): return cards[a].hp < cards[b].hp)
	var paid := mini(agents.size(), cash.size() / Defs.WAGE)
	for i in paid * Defs.WAGE:
		_remove_card(cash[i])
	for i in paid:
		cards[agents[i]].hp = int(Defs.CARDS[cards[agents[i]].type].hp)
	var owed := agents.size() - paid
	if owed > 0:
		var names: Array = []
		for i in owed:
			var dt: String = Defs.DEBT_ENEMIES[i % Defs.DEBT_ENEMIES.size()]
			spawn(dt, _free_spot(Defs.ENEMY_SPAWN))
			names.append(Defs.CARDS[dt].name)
		say("第 %d 月结束：欠 %d 人薪水，%s找上门了！" % [moon, owed, "、".join(names)])
	else:
		say("第 %d 月结束：薪水发齐，生命回满。" % moon)
	if Defs.ENEMY_SCHEDULE.has(moon):
		var et: String = Defs.ENEMY_SCHEDULE[moon]
		spawn(et, _free_spot(Defs.ENEMY_SPAWN))
		say("%s找上门了！把特工叠上去迎战。" % Defs.CARDS[et].name)
	moon += 1
	_check_lost()


## 没人拦着的调查员/破坏者：走到最近的目标旁边毁掉一张卡。没有可毁的东西时返回 false。
func _enemy_raid(sid: int) -> bool:
	var s: Dictionary = stacks[sid]
	var etype := ""
	for cid in s.cards:
		if Defs.CARDS[cards[cid].type].has("raid"):
			etype = cards[cid].type
			break
	if etype == "":
		return false
	var types: Array = Defs.CARDS[etype].raid
	var from := Vector2(s.x, s.y)
	var best := -1
	var best_d := INF
	for cid in cards:
		if not types.has(cards[cid].type):
			continue
		var o: Dictionary = stacks[cards[cid].stack]
		if o.holder != 0 or _has_enemy(o):
			continue
		var d := Vector2(o.x, o.y).distance_to(from)
		if d < best_d:
			best_d = d
			best = cid
	if best == -1:
		return false
	var tpos := card_pos(best)
	var tname: String = Defs.CARDS[cards[best].type].name
	_remove_card(best)
	s.x = -9999.0
	var p := _free_spot(tpos + Vector2(96.0, 0.0))
	s.x = p.x
	s.y = p.y
	_fx("hit", tpos + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5, tpos, "")
	say("%s%s了一张%s！派特工去拦住。" % [Defs.CARDS[etype].name, Defs.CARDS[etype].raid_verb, tname])
	return true


func _check_lost() -> void:
	if result != "":
		return
	for cid in cards:
		if _is_member(cid):
			return
	result = "lost"
	say("事务所已经无人可用。")


# ---------------------------------------------------------------- 效果事件

func _fx(kind: String, a: Vector2, b: Vector2, type: String) -> void:
	fx_id += 1
	fx.append([fx_id, kind, a, b, type])
	while fx.size() > 12:
		fx.pop_front()


func card_pos(cid: int) -> Vector2:
	var s: Dictionary = stacks[cards[cid].stack]
	return Vector2(s.x, s.y + s.cards.find(cid) * Defs.STRIP)


func card_center(cid: int) -> Vector2:
	return card_pos(cid) + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5


# ---------------------------------------------------------------- 案情板（拉区域）

func add_board(r: Rect2) -> void:
	r = r.abs().intersection(Rect2(Vector2.ZERO, Defs.TABLE_SIZE))
	if r.size.x < Defs.BOARD_MIN.x or r.size.y < Defs.BOARD_MIN.y:
		say("框太小，放不下案情板。")
		return
	if boards.size() >= Defs.BOARD_MAX_COUNT:
		say("案情板最多 %d 块。" % Defs.BOARD_MAX_COUNT)
		return
	var zones: Array = Defs.PACK_ZONES.values() + [Defs.SELL_RECT]
	for z in zones:
		if r.intersects(z):
			say("案情板不能盖住黑市和购买区。" if tut_done else "桌面上方那一带要留给以后的黑市和购买区，往下一点拉。")
			return
	var id := next_id
	next_id += 1
	boards[id] = r


func board_of(cid: int) -> int:
	var c := card_center(cid)
	for id in boards:
		if boards[id].has_point(c):
			return id
	return -1


# ---------------------------------------------------------------- 毛线（连线）

func _fkey(ta: String, tb: String) -> String:
	return ta + "|" + tb if ta < tb else tb + "|" + ta


func fact(ta: String, tb: String) -> bool:
	return facts.get(_fkey(ta, tb), false)


## 连线 = 提出一条假说。不改变任何真实归属，也不占用任何人。
func add_link(a: int, b: int) -> void:
	if result != "" or a == b or not cards.has(a) or not cards.has(b):
		return
	var r := Defs.relation(cards[a].type, cards[b].type)
	if r == -1:
		say("这两张卡之间提不出可以核验的关系。")
		return
	var ba := board_of(a)
	if ba == -1 or ba != board_of(b):
		say("连线的两张卡要放在同一块案情板上。")
		return
	for lid in links:
		var l: Dictionary = links[lid]
		if (l.a == a and l.b == b) or (l.a == b and l.b == a):
			return
	var state := "hyp"
	var key := _fkey(cards[a].type, cards[b].type)
	if facts.has(key):
		state = "yes" if facts[key] else "no"
	var id := next_id
	next_id += 1
	links[id] = {"a": a, "b": b, "progress": 0.0, "rel": r, "state": state, "verifier": 0}
	if state == "hyp":
		say("假说：%s 与 %s 存在%s关系。把一名成员拖到线中间的结上去核验。" % [
			Defs.CARDS[cards[a].type].name, Defs.CARDS[cards[b].type].name, Defs.RELATIONS[r].rel])


func _link_mid(l: Dictionary) -> Vector2:
	return (card_center(l.a) + card_center(l.b)) * 0.5


## 把单独一名成员放到线中间的结上 = 派他核验这条假说。
func _try_verify(sid: int, center: Vector2) -> bool:
	var s: Dictionary = stacks[sid]
	if s.cards.size() != 1 or not _is_member(s.cards[0]):
		return false
	for lid in links:
		var l: Dictionary = links[lid]
		var mid := _link_mid(l)
		if center.distance_to(mid) > 50.0:
			continue
		if l.state == "yes" or l.state == "no":
			say("这条关系已经有结论了，没有新依据再查也不会有新发现。")
			continue
		if l.state == "run":
			continue
		l.state = "run"
		l.progress = 0.0
		l.verifier = s.cards[0]
		var p := _clamp_pos(mid + Vector2(-Defs.CARD_W * 0.5, 14.0))
		s.x = p.x
		s.y = p.y
		return true
	return false


func _tick_links(dt: float) -> void:
	for lid in links.keys():
		var l: Dictionary = links[lid]
		var ba := board_of(l.a)
		if ba == -1 or ba != board_of(l.b):
			links.erase(lid)   # 有一张被拿出了案情板：线断（已有的结论仍然记着）
			continue
		if l.state != "run":
			continue
		var v: int = l.verifier
		var ok: bool = cards.has(v) and _is_member(v)
		if ok:
			var vs: Dictionary = stacks[cards[v].stack]
			ok = vs.cards.size() == 1 and vs.holder == 0 and card_center(v).distance_to(_link_mid(l)) < 95.0
		if not ok:
			l.state = "hyp"    # 核验者被拿走或被缠住：这次核验作废
			l.progress = 0.0
			l.verifier = 0
			continue
		l.progress += dt * (2.0 if cards[v].inside.has("terminal") else 1.0)
		if l.progress >= Defs.VERIFY_SECONDS:
			_conclude(lid, ba)


func _on_board_type(board: int, type: String) -> bool:
	for cid in cards:
		if cards[cid].type == type and board_of(cid) == board:
			return true
	return false


## 核验结束：成立 / 排除 / 证据不足，并说明依据。
func _conclude(lid: int, board: int) -> void:
	var l: Dictionary = links[lid]
	var r: Dictionary = Defs.RELATIONS[l.rel]
	var v: int = l.verifier
	l.verifier = 0
	l.progress = 0.0
	var pair := "%s—%s" % [Defs.CARDS[cards[l.a].type].name, Defs.CARDS[cards[l.b].type].name]
	if r.practice != "" and not cards[v].inside.has(r.practice):
		l.state = "lack"
		say("证据不足（%s）：核验的人没有配置「%s」。" % [pair, Defs.CARDS[r.practice].name])
	elif r.evidence != "" and not _on_board_type(board, r.evidence):
		l.state = "lack"
		say("证据不足（%s）：这块板上没有能核对这条关系的记录。" % pair)
	else:
		facts[_fkey(cards[l.a].type, cards[l.b].type)] = r.truth
		l.state = "yes" if r.truth else "no"
		say("%s（%s，%s）：%s" % ["成立" if r.truth else "排除", pair, r.rel, r.why])
		_fx("link", _link_mid(l), _link_mid(l), "")
		if r.truth:
			if r.has("turn"):
				for c in [l.a, l.b]:
					if cards[c].type == r.turn[0]:
						cards[c].type = r.turn[1]
						say("%s亮明了身份：从现在起他是你的%s。" % [Defs.CARDS[r.turn[0]].name, Defs.CARDS[r.turn[1]].name])
			for o in r.get("known", []):
				known[o] = true
				say("摸清了%s的底细：放 %d 现金上去可以建立合作。" % [Defs.CARDS[o].name, Defs.COOP.cost])
	_check_events()


# ---------------------------------------------------------------- 事态与组织

func _got(cid: int) -> Array:
	var got: Array = cards[cid].got
	var n: int = Defs.EVENTS[cards[cid].type].need.size()
	while got.size() < n:
		got.append(0)
	return got


func _need_count(n: Array) -> int:
	return int(n[2]) if n[0] == "card" else 1


func spawn_event(type: String) -> void:
	spawn(type, _free_spot(Defs.EVENT_POS))
	var ev: Dictionary = Defs.EVENTS.get(type, {})
	say("新事态：%s —— %s" % [Defs.CARDS[type].name, ev.get("text", "随时可以派人去做，换现金")])
	if ev.has("enemy"):
		spawn(ev.enemy, _free_spot(Defs.ENEMY_SPAWN))


func _check_events() -> void:
	if result != "":
		return
	for cid in cards.keys():
		if not cards.has(cid) or not Defs.EVENTS.has(cards[cid].type):
			continue
		var ev: Dictionary = Defs.EVENTS[cards[cid].type]
		var got := _got(cid)
		var done := true
		for i in ev.need.size():
			var n: Array = ev.need[i]
			if n[0] == "fact":
				got[i] = 1 if fact(n[1], n[2]) else 0
			elif n[0] == "config":
				got[i] = 1 if _configured(n[1], n[2]) else 0
			if got[i] < _need_count(n):
				done = false
		if done:
			_settle(cid)


## 事态结算：只结一次，发奖励，引出后续事态。
func _settle(cid: int) -> void:
	var type: String = cards[cid].type
	var ev: Dictionary = Defs.EVENTS[type]
	var pos := card_pos(cid)
	_remove_card(cid)
	say("事态完成：%s。" % Defs.CARDS[type].name)
	_fx("link", pos + Vector2(40, 50), pos, "")
	for t in ev.reward:
		if Defs.kind(t) == "resource":
			_emit(t, pos + Vector2(96.0, 0.0))
		else:
			var sid := spawn(t, _free_spot(pos + Vector2(96.0, 0.0)))
			if Defs.kind(t) == "individual":
				cards[stacks[sid].cards[0]].own = false   # 只是认识了这个人，还没雇
				say("认识了一名%s。拖到帷幕事务所上才算入伙。" % Defs.CARDS[t].name)
	for o in ev.get("known", []):
		known[o] = true
		say("现在可以和%s打交道了：放 %d 现金上去建立合作。" % [Defs.CARDS[o].name, Defs.COOP.cost])
	if ev.get("win", false):
		result = "won"
		say("夜裔在这座城市的据点被拔掉了。")
		return
	for t in ev.get("next", []):
		spawn_event(t)


func _split_out(cid: int) -> void:
	var sid: int = cards[cid].stack
	var s: Dictionary = stacks[sid]
	s.cards.erase(cid)
	var n := _new_stack(Vector2(-9999, -9999))
	stacks[n].cards.append(cid)
	cards[cid].stack = n
	var p := _free_spot(Vector2(s.x + 96.0, s.y))
	stacks[n].x = p.x
	stacks[n].y = p.y
	_touch(n)
	_touch(sid)


## 有东西被放到事态或组织上：该收的收，其余弹回桌面。组织和事态都没有工位。
func _receive(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	var host := -1
	for cid in s.cards:
		var k: String = Defs.kind(cards[cid].type)
		if k == "event" or k == "organization":
			host = cid
			break
	if host == -1:
		return
	var ht: String = cards[host].type
	var cash_n := 0
	for cid in s.cards:
		if cards[cid].type == "cash":
			cash_n += 1
	var pay := 0
	if ht == Defs.COOP.org:
		if not known.has(ht):
			say("还摸不清%s的底细：先查清它实际在运营什么。" % Defs.CARDS[ht].name)
		elif cash_n >= Defs.COOP.cost:
			pay = Defs.COOP.cost
			_cooperate(host)
		elif cash_n > 0:
			say("和%s合作需要 %d 现金。" % [Defs.CARDS[ht].name, Defs.COOP.cost])
	for cid in s.cards.duplicate():
		if cid == host or not cards.has(cid):
			continue
		var t: String = cards[cid].type
		if t == "cash" and pay > 0:
			pay -= 1
			_remove_card(cid)
			continue
		if ht == "agency" and Defs.kind(t) == "individual" and not cards[cid].own \
				and not Defs.CARDS[t].get("npc", false):
			cards[cid].own = true
			say("%s加入了帷幕事务所，月末要多发一份薪水。" % Defs.CARDS[t].name)
		if ht == "ev_routine" and _is_member(cid):
			continue   # 留在委托上干活
		if Defs.EVENTS.has(ht) and _submit(host, cid):
			continue
		_split_out(cid)
	if ht == "tower":
		say("灰塔基金会没有任何回应。")
	_check_events()


## 向事态提交一张卡。返回 true 表示这张卡已经被处理掉（消耗）。
func _submit(ev_cid: int, cid: int) -> bool:
	var ev: Dictionary = Defs.EVENTS[cards[ev_cid].type]
	var got := _got(ev_cid)
	var t: String = cards[cid].type
	for i in ev.need.size():
		var n: Array = ev.need[i]
		if n[1] != t or got[i] >= _need_count(n):
			continue
		if n[0] == "card":
			got[i] += 1
			_remove_card(cid)
			return true
		if n[0] == "ref":
			got[i] = 1     # 只是出示，原件留着
			return false
	return false


func _cooperate(org: int) -> void:
	coop_uses += Defs.COOP.uses
	var pos := card_pos(org)
	var oname: String = Defs.CARDS[cards[org].type].name
	if coop_done:
		say("续签了与%s的合作，调用次数 +%d。" % [oname, Defs.COOP.uses])
		return
	coop_done = true
	for t in Defs.COOP.first:
		spawn(t, _free_spot(pos + Vector2(0.0, 150.0)))
		if Defs.kind(t) == "facility":
			facts[_fkey(cards[org].type, t)] = true
	say("与%s建立了合作：得到合作协议（%d 次调用）、实验室的位置和检验方法。" % [oname, Defs.COOP.uses])


# ---------------------------------------------------------------- 新手引导

func _find_type(type: String) -> int:
	for cid in cards:
		if cards[cid].type == type:
			return cid
	return -1


## 某种宿主体内配置了某张卡。宿主写 "member" 表示任意一名本方成员。
func _configured(host: String, item: String) -> bool:
	for cid in cards:
		if cards[cid].inside.has(item) and (cards[cid].type == host or (host == "member" and _is_member(cid))):
			return true
	return false


func _member_count() -> int:
	var n := 0
	for cid in cards:
		if _is_member(cid):
			n += 1
	return n


func _newcomer() -> int:
	for cid in cards:
		if Defs.kind(cards[cid].type) == "individual" and not cards[cid].own \
				and not Defs.CARDS[cards[cid].type].get("npc", false):
			return cid
	return -1


func _link_between(a: int, b: int) -> Dictionary:
	for lid in links:
		var l: Dictionary = links[lid]
		if (l.a == a and l.b == b) or (l.a == b and l.b == a):
			return l
	return {}


func _tut_met(d: Array) -> bool:
	match d[0]:
		"exists":
			return _exists(d[1])
		"inside":
			return _configured(d[1], d[2])
		"boards":
			return not boards.is_empty()
		"sameboard":
			var bid := -2
			for t in d[1]:
				var c := _find_type(t)
				var b := board_of(c) if c != -1 else -1
				if b == -1 or (bid != -2 and b != bid):
					return false
				bid = b
			return true
		"link":
			if facts.has(_fkey(d[1], d[2])):
				return true
			var a := _find_type(d[1])
			var b := _find_type(d[2])
			return a != -1 and b != -1 and not _link_between(a, b).is_empty()
		"fact":
			return fact(d[1], d[2])
		"recruit":
			return _newcomer() != -1 or _member_count() >= 2
		"members":
			return _member_count() >= int(d[1])
		"coop":
			return coop_done
	return false


## 事态结算和引导步骤都在这里推进；每帧、每次玩家操作之后都会调用。
func _progress() -> void:
	if result != "":
		return
	_check_events()
	while not tut_done:
		if tut >= Defs.TUTORIAL.size():
			_graduate()
		elif _tut_met(Defs.TUTORIAL[tut].done):
			tut += 1
		else:
			break


func _graduate() -> void:
	tut_done = true
	moon_t = 0.0
	for bp in Defs.BALL_START:
		balls.append({"x": bp.x, "y": bp.y, "vx": 0.0, "vy": 0.0, "holder": 0, "aimer": 0,
			"moving": false, "slow": 0})
	say("序章结束。从现在起时间开始走：每月要给每名成员发 1 现金薪水；桌面上方的黑市和购买区开张了。")


## 跳过引导：直接摆出做完引导之后的场面。
func skip_tutorial() -> void:
	if tut_done or result != "":
		return
	cards.clear()
	stacks.clear()
	boards.clear()
	links.clear()
	facts.clear()
	cursors.clear()
	log.clear()
	for e in Defs.SKIP_START:
		var sid := spawn(e[0], e[1])
		cards[stacks[sid].cards[0]].inside = e[2].duplicate()
	for r in Defs.RECIPES:
		if r.has("first") or r.get("once_run", false):
			flags[r.id] = true
	var account := _find_type("account")
	cards[account].uses -= Defs.COOP.cost
	for f in Defs.SKIP_FACTS:
		facts[_fkey(f[0], f[1])] = true
	known[Defs.COOP.org] = true
	coop_done = true
	coop_uses = Defs.COOP.uses
	spawn("ev_base", Defs.EVENT_POS)
	tut = Defs.TUTORIAL.size()
	_progress()


## 引导里“派一个人去”的那个人：优先挑闲着的。已经有人在目标那一摞里就返回 -1。
func _tut_actor(type: String, target: int) -> int:
	if type != "agent":
		return _find_type(type)
	var best := -1
	for cid in cards:
		if not _is_member(cid):
			continue
		var s: Dictionary = stacks[cards[cid].stack]
		if target != -1 and cards[cid].stack == cards[target].stack:
			return -1
		if best == -1 or (s.cards.size() == 1 and not _verifying(cid)):
			best = cid
	return best


func _verifying(cid: int) -> bool:
	for lid in links:
		if links[lid].state == "run" and links[lid].verifier == cid:
			return true
	return false


## 当前这一步在桌面上的指引，给界面画箭头用。
## 每项 {m: "card"/"pin"/"region", a: 要拖的卡, b: 目标卡（0 = 用 p）, p: 目标位置, r: 框, t: 文字}
func _tut_pts() -> Array:
	if tut_done or tut >= Defs.TUTORIAL.size():
		return []
	var p: Array = Defs.TUTORIAL[tut].point
	var region := [{"m": "region", "r": Defs.TUT_BOARD, "t": "在空桌面上按住左键，拖出这样一个框"}]
	match p[0]:
		"region":
			return region
		"drag":
			var b := _tut_actor(p[2], -1)
			if b == -1:
				return []
			var a := _tut_actor(p[1], b)
			if a == -1 or cards[a].stack == cards[b].stack:
				return []
			return [{"m": "card", "a": a, "b": b, "t": p[3]}]
		"hire":
			var a := _newcomer()
			var b := _find_type("agency")
			if a == -1 or b == -1:
				return []
			return [{"m": "card", "a": a, "b": b, "t": "拖到事务所上"}]
		"pay":
			var org := _find_type(Defs.COOP.org)
			var piles: Array = []
			for sid in stacks:
				var s: Dictionary = stacks[sid]
				var cnt := _counts(s)
				if cnt.size() == 1 and cnt.has("cash"):
					piles.append(s)
					if cnt.cash >= Defs.COOP.cost:
						return [{"m": "card", "a": s.cards[s.cards.size() - Defs.COOP.cost], "b": org,
							"t": "拖 %d 张现金上去" % Defs.COOP.cost}]
			if piles.size() >= Defs.COOP.cost:
				return [{"m": "card", "a": piles[0].cards[0], "b": piles[1].cards[0], "t": "先把现金叠成一摞"}]
			var acc := _find_type("account")
			var who := _tut_actor("agent", acc)
			if who == -1:
				return []
			return [{"m": "card", "a": who, "b": acc, "t": "现金不够，先提款"}]
		"probe":
			var a := _find_type(p[1])
			var b := _find_type(p[2])
			if a == -1 or b == -1 or facts.has(_fkey(p[1], p[2])):
				return []
			if boards.is_empty():
				return region
			var bid := board_of(a)
			if bid == -1:
				bid = board_of(b)
			if bid == -1:
				bid = boards.keys()[0]
			var br: Rect2 = boards[bid]
			var pts: Array = []
			var k := 0
			for t in [p[1], p[2]] + p[3]:
				var c := _find_type(t)
				if c != -1 and board_of(c) != bid:
					pts.append({"m": "card", "a": c, "b": 0, "t": "拖进案情板",
						"p": br.position + Vector2(80.0 + k * 110.0, minf(br.size.y * 0.5, 110.0))})
				k += 1
			if not pts.is_empty():
				return pts
			var l := _link_between(a, b)
			if l.is_empty():
				return [{"m": "pin", "a": a, "b": b, "t": "从图钉拖到这张卡上"}]
			if l.state == "run":
				return []
			var who := _tut_actor("agent", -1)
			if who == -1:
				return []
			var need: String = Defs.RELATIONS[l.rel].practice
			if need != "" and not cards[who].inside.has(need):
				var pc := _find_type(need)
				if pc != -1:
					return [{"m": "card", "a": pc, "b": who, "t": "核验的人要先配置它"}]
			return [{"m": "card", "a": who, "b": 0, "p": _link_mid(l), "t": "把人单独拖到结上"}]
	return []


# ---------------------------------------------------------------- 吸取

## 牌摞里有能吸取的卡（如特工）和可被吸的卡（如武器）时，后者被吸进前者体内。
func _absorb_in_stack(sid: int) -> void:
	var s: Dictionary = stacks[sid]
	for host in s.cards.duplicate():
		if not cards.has(host):
			continue
		var cap: Dictionary = Defs.CARDS[cards[host].type].get("absorb", {})
		if cap.is_empty():
			continue
		for cid in s.cards.duplicate():
			if cid == host or not cards.has(cid):
				continue
			var t: String = cards[cid].type
			if t == "coop" and cap.has(t) and not fact(Defs.COOP.org, cards[host].type):
				say("还没证实%s归%s运营，协议用不到它头上。" % [Defs.CARDS[cards[host].type].name,
					Defs.CARDS[Defs.COOP.org].name])
				continue
			if cap.has(t) and cards[host].inside.count(t) < cap[t]:
				var from := card_pos(cid)
				cards[host].inside.append(t)
				_remove_card(cid)
				_fx("absorb", from, card_pos(host), t)


## 把体内的一张卡吐出来，直接交到玩家手里。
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


## 特工离场时，体内的东西掉回桌面。
func _spill(cid: int) -> void:
	var pos := card_pos(cid)
	for t in cards[cid].inside:
		spawn(t, _free_spot(pos))
	cards[cid].inside = []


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
					_fx("hit", q, q, "")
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


# ---------------------------------------------------------------- 同步

func _note(cid: int) -> String:
	var c: Dictionary = cards[cid]
	var t: String = c.type
	match Defs.kind(t):
		"individual":
			if Defs.CARDS[t].get("npc", false):
				return "身份不明" if t == "stranger" else "白鹭生物\n财务主管"
			var team: Array = _agents_in(stacks[c.stack]) if c.own else [cid]
			return ("" if c.own else "未归属\n") + "命 %d  攻 %d" % [c.hp, attack_of(cid, team)]
		"enemy":
			return "命 %d  攻 %d" % [c.hp, Defs.CARDS[t].atk]
		"pack":
			return "点一下\n还剩 %d 张" % pack_left(cid)
		"asset":
			return "余额 %d" % c.uses
		"organization":
			if t == Defs.COOP.org:
				if not known.has(t):
					return "底细不明"
				return ("合作中" if coop_done else "可合作") + "\n%d 现金" % Defs.COOP.cost
			return "本方" if t == "agency" else "底细不明"
		"event":
			if not Defs.EVENTS.has(t):
				return "派人盯梢\n换现金"
			var ev: Dictionary = Defs.EVENTS[t]
			var got := _got(cid)
			var parts: Array = []
			for i in ev.need.size():
				parts.append("%d/%d" % [got[i], _need_count(ev.need[i])])
			return "进度 " + " ".join(parts)
	if t == "coop":
		return "余 %d 次" % coop_uses
	if Defs.CARDS[t].has("sell"):
		return "黑市 %d" % Defs.CARDS[t].sell
	return ""


func power() -> int:
	var n := 0
	for cid in cards:
		if _is_member(cid):
			n += attack_of(cid, [cid]) + cards[cid].inside.size()
	return n + facts.size() * 2


func snapshot() -> Dictionary:
	var arr: Array = []
	for sid in stacks:
		var s: Dictionary = stacks[sid]
		var cs: Array = []
		for cid in s.cards:
			var c: Dictionary = cards[cid]
			cs.append([cid, c.type, c.hp, c.uses, c.inside, _note(cid)])
		var p := -1.0
		if s.recipe >= 0:
			p = s.progress / Defs.RECIPES[s.recipe].time
		arr.append({"i": sid, "x": s.x, "y": s.y, "h": s.holder, "p": p, "c": cs, "w": s.why})
	var larr: Array = []
	for lid in links:
		var l: Dictionary = links[lid]
		larr.append([lid, l.a, l.b, l.progress / Defs.VERIFY_SECONDS, l.state, Defs.RELATIONS[l.rel].rel])
	var barr: Array = []
	for b in balls:
		barr.append([b.x, b.y, b.moving, b.holder, b.aimer])
	var goals: Array = []   # 桌上的事态：[类型, 进度说明]
	var members := 0
	for cid in cards:
		if Defs.kind(cards[cid].type) == "event":
			goals.append([cards[cid].type, _note(cid)])
		if _is_member(cid):
			members += 1
	return {"scene": "table", "moon": moon, "mt": moon_t / Defs.MOON_SECONDS, "paused": paused,
		"result": result, "ts": time_scale, "log": log.duplicate(), "stacks": arr, "cur": cursors.duplicate(),
		"t": elapsed, "boards": boards.duplicate(), "links": larr, "balls": barr, "fx": fx.duplicate(),
		"tut": {} if tut_done else {"i": tut, "pts": _tut_pts()}, "shop": tut_done,
		"goals": goals, "stats": "成员 %d · 实力 %d · 已查明关系 %d" % [members, power(), facts.size()]}
