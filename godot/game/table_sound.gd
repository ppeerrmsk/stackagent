extends RefCounted
## 桌面上的声音：拿这一帧和上一帧比，动了什么就响什么。只听，不改任何东西，也不含规则。
## 全部从快照里听出来，所以两个玩家听到的是同一张桌子。table_view 每帧调一次 hear()。

const Snd = preload("res://ui/snd.gd")
const UI = preload("res://ui/ui.gd")
const BallSound = preload("res://game/ball_sound.gd")

const REEL := 34.0          # 线拉长这么多，线轴响一格
const DEAL_MAX := 8         # 一次飞出来很多张，只听得见前几张
## 同一刻只听最要紧的那个：左边响了，右边的就不响
const OVER := {
	"brief": ["alert", "good", "out", "cash", "lit", "found"], "solved": ["in", "gone", "cash", "lit", "found", "out"],
	"answer": ["lit", "found"], "good": ["flip"], "stack": ["drop"], "cut": ["slack"], "in": ["cash"],
	"buzz_won": ["good", "bad", "cash", "out", "in", "gone", "drop"], "buzz_lost": ["good", "bad", "out", "in", "gone", "drop"],
}

var view: Node
var balls := BallSound.new()
var said: Array = []        # 这一帧要响的 [名字, 位置, 音高, 音量, 晚几秒]
var hold := {}              # 牌摞 -> 上一帧谁拿着
var fx_seen := -1
var last_t := -1.0
var before := {}            # 上一帧的几个数
var yarn := {}              # 正在拉的线 {len, hit}
var rushed := {}            # 哪几个来人已经到了最后几秒：只提醒一次
var picked := false        # 上一帧有没有框选


func _init(v: Node) -> void:
	view = v


func say(id: String, at: Variant = null, pitch := 1.0, db := 0.0, delay := 0.0) -> void:
	said.append([id, at, pitch, db, delay])


## into：这一帧收进别处的卡（cid -> 去哪儿）。要在 table_view 记下新的 was_links 之前调。
func hear(into: Dictionary) -> void:
	var snap: Dictionary = view.snap
	var fresh: bool = last_t < 0.0 or snap.t < last_t      # 刚开桌，或者换了一个世界：摆好的东西不出声
	last_t = snap.t
	said.clear()
	if fresh:
		hold.clear()
		before.clear()
		fx_seen = -1
	_numbers(snap, fresh)
	if fresh:
		for f in snap.fx:
			fx_seen = maxi(fx_seen, f[0])
		for s in snap.stacks:
			hold[s.i] = s.h
	else:
		_effects(snap)
		_hands(snap)
		_cards(into)
		_links(snap)
		_raids(snap)
		_yarn()
		if view.buzz.get("late", -1.0) == view.clock:
			say("buzz_late")
	balls.hear(snap.balls, view.clock)
	var mute := {}
	for w in said:
		for id in OVER.get(w[0], []):
			mute[id] = true
	for w in said:
		if not mute.has(w[0]) and (w[0] != "tick" or said.all(func(o): return o[0] == "tick")):      # 卡上一项变了：只在没有别的事时才听得见
			Snd.play(w[0], w[1], w[2], w[3], w[4])


func _numbers(snap: Dictionary, fresh: bool) -> void:
	var now := {"cash": snap.cash, "solved": snap.solved, "paused": snap.paused, "brief": snap.get("camp", {}).get("brief", ""), "done": snap.done}
	if now.brief != "" and now.brief != before.get("brief", ""):
		say("brief")
	if not fresh:
		if now.solved > before.solved or (now.done and not before.done):
			say("solved")
		if now.cash != before.cash:
			say("cash")
		if now.paused != before.paused:
			say("pause" if now.paused else "resume")
		if now.brief == "" and before.brief != "":
			say("close")
	before = now


## 规则层报的事：link = 好事，hit = 坏事，pan = 别处要看一眼
func _effects(snap: Dictionary) -> void:
	for f in snap.fx:
		if f[0] > fx_seen:
			fx_seen = f[0]
			match f[1]:
				"link", "name": say("good", f[2])
				"hit": say("bad", f[2])
				"pan": say("alert")
				"buzz": say("buzz_" + f[4])      # 热点来了：不分左右，在哪儿都听得见
				"act":      # 整家归你、强夺得手是好事；别的都沉下去
					if f[4].begins_with("boom"):
						say("buzz_won")
					elif f[4].begins_with("flop"):
						say("buzz_lost")
					elif f[4].begins_with("org") or f[4].begins_with("raid"):
						say("good", f[2])
					else:
						say("bad", f[2], 0.8, 3.0)


## 拿起、放下、叠上去。拿得越多越沉，叠得越高越脆。
func _hands(snap: Dictionary) -> void:
	var now := {}
	for s in snap.stacks:
		now[s.i] = s.h
		var old: int = hold.get(s.i, 0)
		var at: Vector2 = Vector2(s.x, s.y) + view.CARD * 0.5
		var who: int = s.h if s.h != 0 else old
		var db := 0.0 if who == view.main.my_id() else Snd.PEER_DB
		if s.h != 0 and s.h != old:
			say("pick", at, 1.0 - 0.025 * mini(s.c.size() - 1, 8), db)
		elif s.h == 0 and old != 0:
			say("drop", at, 1.0 - 0.025 * mini(s.c.size() - 1, 8), db)
	for a in view.anims:
		if a.kind == "land" and a.t == 0.0:
			for s in snap.stacks:
				if s.i == a.a:
					say("stack", Vector2(s.x, s.y) + view.CARD * 0.5, pow(2.0, mini(a.b - 1, 9) * 0.7 / 12.0))
	hold = now
	var sel: bool = not view.sel.is_empty() and not view.sel.sids.is_empty()
	if sel and not picked:
		say("select")
	picked = sel


func _cards(into: Dictionary) -> void:
	var n := 0
	for cid in view.card_data:
		var at: Vector2 = view._center(cid)
		if not view.was.has(cid):
			if n < DEAL_MAX:
				say("out", at, 1.0, 0.0 if view.pop.has(cid) else -4.0, maxf(0.0, view.born.get(cid, view.clock) - view.clock))
			n += 1
			continue
		if view.flips.has(cid) and view.flips[cid][0] == view.clock:
			say("flip", at)
			continue
		var old: Array = view.was[cid][0]
		var c: Array = view.card_data[cid][0]
		if c[8] == 1 and old[8] != 1:
			say("lit", at)
		elif _items(c) != _items(old):
			say("tick", at)
	n = 0
	for cid in view.was:
		if not view.card_data.has(cid):
			if n < DEAL_MAX:
				say("in" if into.has(cid) else "gone", view.was_at[cid] + view.CARD * 0.5, 1.0, 0.0, minf(n * UI.T_STAGGER, 0.3))
			n += 1


## 卡上那几项现在的数。倒计时不算；多一项少一项也不算。
func _items(c: Array) -> Array:
	var out: Array = []
	for row in c[9][2]:
		for it in row:
			if not view.TICKING.has(it[0]):
				out.append([it[0], str(it[1])])
	return out


## 线：接上、叫停、查明、答案。收起或展开线索板时一大片线一起变，那是卡的声音，线不出声。
func _links(snap: Dictionary) -> void:
	for id in snap.boards:
		if not view.was_boards.has(id):
			return
	for id in view.was_boards:
		if not snap.boards.has(id):
			return
	var old := {}
	for l in view.was_links:
		old[l[0]] = l
	for l in snap.links:
		var state: String = old[l[0]][4] if old.has(l[0]) else ""
		if l[4] == state or l[4] == "aim" or l[4] == "tie" or not view.card_at.has(l[1]) or not view.card_at.has(l[2]):
			continue
		var mid: Vector2 = (view._center(l[1]) + view._center(l[2])) * 0.5
		if l[4] == "ans":
			say("answer", mid)
		elif l[4] == "run":
			say("link", mid)
		else:
			say("found", mid)
	var now := {}
	for l in snap.links:
		now[l[0]] = true
	for id in old:
		var l: Array = old[id]
		if l[4] == "run" and not now.has(id) and view.was_at.has(l[1]) and view.was_at.has(l[2]):
			var mid: Vector2 = (view.was_at[l[1]] + view.was_at[l[2]] + view.CARD) * 0.5
			say("found" if l[3] > 0.95 or said.any(func(w): return w[0] == "found" or w[0] == "answer") else "cut", mid)


## 有人来查你：不分左右，镜头在哪儿都听得见；同一刻来几个只响一声。离动手只剩几秒时再响一声，高一些。
func _raids(snap: Dictionary) -> void:
	var old := {}
	for l in view.was_links:
		old[l[0]] = true
	var now := {}
	for l in snap.links:
		if l[4] != "aim":
			continue
		if not old.has(l[0]):
			say("alert")
		var secs := int(view.ex.get(l[1], {}).get("secs", -1))
		if secs >= 0 and secs <= UI.RAID_NEAR:
			now[l[0]] = true
			if not rushed.has(l[0]) and old.has(l[0]):
				say("alert", null, 1.3)
	rushed = now


## 手里正拉着的线：拿起线头、一格一格放线、停在能接的地方、松手没接上。
func _yarn() -> void:
	var g: Dictionary = view.g
	if g.is_empty() or g.kind != "yarn" or not view.card_at.has(g.a):
		if not yarn.is_empty() and yarn.hit.is_empty():
			say("slack", yarn.at)
		yarn = {}
		return
	var wp: Vector2 = view._mouse_world()
	var length: float = wp.distance_to(view.card_at[g.a] + view.PIN_OFF)
	var hit: Array = view._yarn_target(wp)
	if not hit.is_empty() and hit[0] == g.a:
		hit = []
	if yarn.is_empty():
		say("yarn", wp)
		yarn = {"len": length, "hit": hit, "at": wp}
		return
	if absf(length - yarn.len) >= REEL:
		yarn.len = length
		say("reel", wp, 1.0 + clampf(length / 900.0, 0.0, 1.0) * 0.5)
	if not hit.is_empty() and hit != yarn.hit:
		say("catch", wp)
	yarn.hit = hit
	yarn.at = wp
