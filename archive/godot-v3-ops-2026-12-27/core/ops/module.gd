extends RefCounted
## 经营层一个系统的样子。core/game_state.gd 按顺序把下面这些钩子挨个叫一遍；
## 系统之间不直接互相调用规则，只通过 st.emit(事件) 通知、通过 st.sys.<名字> 读数据。

const Db = preload("res://data/db.gd")
const Catalog = preload("res://data/catalog.gd")
const Loc = preload("res://core/loc.gd")
const Defs = preload("res://data/defs.gd")

var st      # game_state


func setup(state) -> void:
	st = state


## 开新的一局
func reset() -> void:
	pass


func tick(_dt: float) -> void:
	pass


## 处理了就返回 true
func intent(_peer: int, _kind: String, _arg: Variant) -> bool:
	return false


func on_event(_ev: String, _d: Dictionary) -> void:
	pass


## 手里这几张卡能不能叠到 target 这一摞上：1 = 能，-1 = 不能，0 = 不归我管
func accepts(_cids: Array, _target: int) -> int:
	return 0


## 有卡叠到了 sid 这一摞上
func on_stack(_sid: int, _cids: Array) -> void:
	pass


## sid 这一摞现在做 job 这个活有没有意义（投入和人都齐了以后才问）。任何系统说 false 就不做。
func job_ok(_job: Dictionary, _sid: int) -> bool:
	return true


## 点了一下这张卡。处理了就返回 true
func open(_cid: int, _peer: int) -> bool:
	return false


## 说明面板里的那几句；不归我管返回 null
func note(_cid: int) -> Variant:
	return null


## 卡面上画什么：[图标, 一行小字, 几行小项]，写法见 table_state.gd 的 _face；不归我管返回 null
func face(_cid: int) -> Variant:
	return null


## 往这张卡的附加信息里填东西（界面右上角的说明面板和卡面角标用）
func card_extra(_cid: int, _ex: Dictionary) -> void:
	pass


func snapshot(_d: Dictionary) -> void:
	pass


## 这张卡冲着哪张卡去：桌上从 a 画一条线到 b。label 是线上的字（一条消息）。
## p >= 0：线上走进度（"aim"）；小于 0：只表示有关系（"tie"）。n 用来区分同一张卡发出的几条线。
func point(d: Dictionary, a: int, b: int, label: String, p := -1.0, n := 0) -> void:
	if st.cards.has(a) and st.cards.has(b) and a != b and not st._hidden(a) and not st._hidden(b):
		d.links.append([-(a * 10 + n + 1), a, b, maxf(p, 0.0), "aim" if p >= 0.0 else "tie", label])      # 负数：不和调查的线撞号


func debug(_cmd: String, _arg: Variant) -> void:
	pass


## 存档
func dump() -> Dictionary:
	return {}


func restore(_d: Dictionary) -> void:
	pass


# ---------------------------------------------------------------- 各系统共用的小工具

func feat(id: String) -> bool:
	return st.sys.campaign.feats.has(id)


## 外面来的东西（报价、人选、敌方行动）出现在桌上的哪一块。只管落点，桌上不画出来。
func zone(name: String) -> Rect2:
	var a: Array = Db.val(name + "_zone", [300, 262, 700, 300])
	return Rect2(a[0], a[1], a[2], a[3])


## 在一个区域里找个空位放一张新卡
func spot_in(r: Rect2) -> Vector2:
	var y := r.position.y + 12.0
	while y + Defs.CARD_H <= r.end.y:
		var x := r.position.x + 12.0
		while x + Defs.CARD_W <= r.end.x:
			if not st._blocked(Vector2(x, y)):
				return Vector2(x, y)
			x += Defs.CARD_W + 16.0
		y += Defs.CARD_H + 36.0
	return st._free_spot(r.position + Vector2(12, 12))


## 没有来处的东西（发下来的、教给你的）落在事务所旁边。事务所摆在哪儿由玩家定。
func home() -> Vector2:
	return st.card_pos(st.office)


## 往桌上放 n 张同一种卡：这一次给的是一摞，落在 near 旁边的空位。返回新卡的 id。
## 不并到桌上已有的牌摞里，也不按种类归到哪一块：整理桌子是玩家自己的事。
## 唯一的卡（定义里写着 unique）：桌上只留一张。新的来了，旧的那张自动变卖（worth 枚现金，不写按 tuning.unique_cash）。
func give(type: String, n: int, near: Vector2, from: Variant = null) -> Array:
	var out: Array = []
	if type == "cash":
		st._pay(n, near if from == null else from)
		return out
	if Catalog.card(type).get("unique", false):
		n = 1
		for old in cards_of(type):
			var at: Vector2 = st.card_pos(old)
			st.say(Loc.msg("log.unique", [st.cards[old].name]))
			st._remove_card(old)
			st._pay(int(Catalog.card(type).get("worth", Db.num("unique_cash"))), at)
			st.emit("resold", {"type": type})
	var solo: bool = Catalog.tagged(type, "host") or Catalog.kind(type) == "equipment" or Catalog.kind(type) == "practice" or Catalog.card(type).get("solo", false)
	while n > 0:
		var sid: int = st._new_stack(st._free_spot(near, true))
		while n > 0 and st.stacks[sid].cards.size() < (1 if solo else Defs.STACK_MAX):
			var cid: int = st._new_card(type)
			st._add_to_stack(cid, sid)
			out.append(cid)
			n -= 1
		st._fx("fly", near if from == null else from, Vector2(st.stacks[sid].x, st.stacks[sid].y), type)
	return out


## 桌上所有某种卡（按标签或种类名）的 id
func cards_of(what: String) -> Array:
	var out: Array = []
	for cid in st.cards:
		var t: String = st.cards[cid].type
		if t == what or Catalog.tagged(t, what):
			out.append(cid)
	return out
