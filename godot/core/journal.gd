extends RefCounted
## 日志：一把一个文本文件，写下玩家做了什么、桌面因此变了什么、脚本报了什么错。用来定位 bug。
##
## 只看不改：听 table_base 的五个信号（acting、acted、ticked、said、noted），每次把状态和上一次比，不同的地方写成一行。
## 规则里加了新的卡、新的标记，这里不用跟着改：卡上的键变了就会记下来，KEYS 里没有名字的照原样写。
## 每写一行就落盘，游戏崩了、强关了，之前的都在。

const Defs = preload("res://data/defs.gd")
const Loc = preload("res://core/loc.gd")

const DIR := "user://journal"
const BOT_DIR := "user://journal_bot"      # 自测和机器人的，每项检查一个文件夹
const KEEP := 100                 # 文件夹里最多留几把，旧的先删
const TABLE_EVERY := 120.0        # 每隔多少秒（游戏里的）把整张桌子写一遍
const RULES := ["res://data/defs.gd", "res://core/world_gen.gd", "res://core/table_state.gd", "res://core/table_base.gd", "res://game/table_view.gd"]

const QUIET := ["move", "cursor", "bgrab", "bmove", "bdrop", "baim"]      # 每帧都在发的，不记
const SKIP := ["home", "stack", "laid"]                      # 卡上不用比的键：在哪一摞，由“叠”那一行说
const CLOCKS := ["left", "train", "ends"]                    # 一直在走的键：只记有没有
const TYPES := {"person": "人", "place": "地点", "item": "东西", "cash": "现金", "goods": "素材", "org": "组织", "job": "委托"}
const KEYS := {"own": "归你", "name": "名字", "sub": "种类", "icons": "本事", "level": "实心点加成", "hot": "暴露", "staff": "人手", "train": "待受训",
	"captive": "绑来的", "hostage": "被扣着", "able": "有底子", "dead": "死了", "pin": "钉住", "marked": "被追踪", "rank": "方法等级", "xp": "经验",
	"offer": "在货架上", "pick": "三选一", "foe": "敌对", "double": "替身", "mat": "哪种素材", "worth": "几点", "done": "加工过", "boosts": "放着的道具", "left": "会消退", "second": "定了第二样", "buzz": "哪一件热点", "ends": "会收场", "big": "建成指挥所以后的"}
const FACTS := {"stage": "第几段", "result": "结果", "jobs_done": "办成的委托", "paydays": "第几次清查", "death": "死因", "paused": "暂停", "time_scale": "倍速", "hub": "事务所"}

var st                            # 桌面状态。只读
var path := ""                    # 这一把的文件
var dir := DIR
var label := ""                   # 谁在玩（机器人的打法之类），写进文件名
var file: FileAccess = null
var run := ""                     # 正在记的是哪一把
var names := {}                   # 卡 -> 名字：没了的卡也叫得出来
var was := {}                     # 上一次的样子
var before := {}                  # 意图执行之前看到的
var lifted := {}                  # 玩家 -> 还没写下来的“拿起”：原地放下就合成一句“点一下”
var table_t := 0.0
var errors: Object = null         # 听脚本报错的（引擎 4.5 起才有）
var error_n := {}                 # 哪一处的错 -> 出现几次


func _init(state, dir_ := DIR, label_ := "") -> void:
	st = state
	dir = dir_
	label = label_
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if ClassDB.class_exists("Logger") and OS.has_method("add_logger"):
		errors = load("res://core/journal_errors.gd").new()
		OS.call("add_logger", errors)
	st.said.connect(_said)
	st.noted.connect(_noted)
	st.acting.connect(_acting)
	st.acted.connect(_acted)
	st.ticked.connect(_ticked)
	_begin()


## 不玩了：写上最后的样子，关文件
func close(why: String) -> void:
	if file == null:
		return
	_drain()
	_diff()
	_line("收", why)
	_table()
	_finish_file()
	for pair in [[st.said, _said], [st.noted, _noted], [st.acting, _acting], [st.acted, _acted], [st.ticked, _ticked]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])
	if errors != null:
		OS.call("remove_logger", errors)
		errors = null


## 测试在日志里留一句话；big = 顺便把整张桌子写下来
func note(kind: String, text: String, big := false) -> void:
	_drain()
	_diff()
	_line(kind, text)
	if big:
		_table()


func where() -> String:
	return ProjectSettings.globalize_path(path)


## 测试的日志放哪：默认 user://journal_bot/<哪项检查>，--journal=<文件夹> 换地方，--journal=off 不写（返回 ""）
static func bot_dir(args: Dictionary, test: String) -> String:
	var to: String = args.get("journal", "")
	return "" if to == "off" else to if to != "" else BOT_DIR.path_join(test)


## 玩家导出：在这一刻做个记号，把整张桌子写进去。返回文件在磁盘上的位置
func mark() -> String:
	_drain()
	_diff()
	_line("导出", "玩家在这里导出了日志（%s）" % Time.get_datetime_string_from_system(false, true))
	_table()
	return where()


## 最近的一份日志；一份都没有就是 ""
static func latest(dir_ := DIR) -> String:
	var all := _files(dir_)
	return "" if all.is_empty() else ProjectSettings.globalize_path(dir_.path_join(all[-1]))


static func _files(dir_: String) -> Array:      # 名字以时间开头：按名字排就是按时间排
	if not DirAccess.dir_exists_absolute(dir_):
		return []
	var all: Array = Array(DirAccess.get_files_at(dir_)).filter(func(f): return f.ends_with(".log"))
	all.sort()
	return all


# ---------------------------------------------------------------- 文件

func _begin() -> void:
	var resumed: bool = st.run != ""
	if not resumed:
		st.run = "%s_seed%d%s" % [Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_"), st.rng.seed, "_" + label if label != "" else ""]
		var n := 2
		var base: String = st.run
		while FileAccess.file_exists(dir.path_join(st.run + ".log")):      # 同一秒里开了两把
			st.run = "%s_%d" % [base, n]
			n += 1
	run = st.run
	path = dir.path_join(run.get_file() + ".log")
	var old: bool = resumed and FileAccess.file_exists(path)
	file = FileAccess.open(path, FileAccess.READ_WRITE if old else FileAccess.WRITE)
	if file == null:
		push_warning("日志写不进去：%s" % path)
		return
	names.clear()
	lifted.clear()
	error_n.clear()
	table_t = st.elapsed
	if old:
		file.seek_end()
		_raw("")
	else:
		_raw("特工事务所　日志")
		_raw("读法：[游戏里的分:秒] 哪一类　内容。名字后面的 #数字 是卡的编号，同一把里不变。")
		_raw("　　　玩家做的：拿起、放下、点、拉线……　规则引起的：说（左下角的消息；紧跟着的「细」是记在这一条下面的细节）、出现、没了、变、叠、挪、查、来人、计数……　报错：脚本出错")
		_trim()
	_raw("%s：%s　世界 %d（--seed=%d）　存档版本 %d　语言 %s　Godot %s" % ["接着存档玩" if resumed else "开局",
		Time.get_datetime_string_from_system(false, true), st.rng.seed, st.rng.seed, st.SAVE_VERSION, Loc.lang, Engine.get_version_info().string])
	_raw("代码：%s" % _code())
	_raw("")
	was = _look()
	for e in st.book:
		_line("说", Loc.tx(e[2]))
		for m in e[5]:
			_line("　细", Loc.tx(m))
	_table()


func _finish_file() -> void:
	for k in error_n:
		if error_n[k] > 1:
			_line("报错", "%s 一共出现 %d 次" % [k, error_n[k]])
	file.close()
	file = null


func _trim() -> void:
	var all := _files(dir)
	for f in all.slice(0, maxi(0, all.size() - KEEP)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(f)))


## 这份日志是哪一版代码打出来的：提交号，和规则、界面最后改动的时间
func _code() -> String:
	var commit := ""
	var git := "res://../.git/"
	if FileAccess.file_exists(git + "HEAD"):
		var head := FileAccess.get_file_as_string(git + "HEAD").strip_edges()
		if not head.begins_with("ref: "):
			commit = head
		elif FileAccess.file_exists(git + head.substr(5)):
			commit = FileAccess.get_file_as_string(git + head.substr(5)).strip_edges()
	var last := 0
	for f in RULES:
		if FileAccess.file_exists(f):
			last = maxi(last, FileAccess.get_modified_time(f))
	var zone: int = int(Time.get_time_zone_from_system().bias) * 60
	return "提交 %s，规则和界面最后改于 %s" % [commit.left(7) if commit != "" else "不明",
		Time.get_datetime_string_from_unix_time(last + zone, true) if last > 0 else "不明"]


func _raw(s: String) -> void:
	if file != null:
		file.store_line(s)
		file.flush()


func _stamp(t: float) -> String:
	return "[%02d:%04.1f]" % [int(t / 60.0), fmod(t, 60.0)]


func _line(kind: String, text: String) -> void:
	for p in lifted.keys():      # 拿着的时候发生了别的事：先把“拿起”写下来，顺序才对
		_raw(lifted[p].line)
		lifted.erase(p)
	_raw("%s %s　%s" % [_stamp(st.elapsed), kind, text])


# ---------------------------------------------------------------- 听到的

func _said(msg: String) -> void:
	if st.run == run:      # 正在换一局的时候说的话，由 _begin 一起写
		_line("说", Loc.tx(msg))


## 记在上一条下面的一行细节：用掉什么、得到什么、查明什么
func _noted(msg: String) -> void:
	if st.run == run:
		_line("　细", Loc.tx(msg))


func _ticked() -> void:
	_drain()
	if st.run != run:
		_next_run()
	_diff()
	if st.elapsed - table_t >= TABLE_EVERY:
		_table()


## 换了一局：上一把到此为止，另起一个文件
func _next_run() -> void:
	if file != null:
		_raw("—— 这一把到此为止，换了一局 ——")
		_finish_file()
	_begin()


func _acting(peer: int, kind: String, arg: Variant) -> void:
	if QUIET.has(kind):
		return
	_diff()      # 之前的变化先写完，后面的才算是这一下引起的
	before = {}
	match kind:
		"drop":
			var sid: int = st.held_by(peer)
			if sid == -1:
				return
			var s: Dictionary = st.stacks[sid]
			var target: int = st._under(sid, Vector2(s.x, s.y) + Vector2(Defs.CARD_W, Defs.CARD_H) * 0.5)
			before = {"cards": s.cards.duplicate(), "from": s.get("from", Vector2(s.x, s.y)), "at": Vector2(s.x, s.y), "onto": -1}
			if target != -1:
				before.onto = st.stacks[target].cards[0]
				before.why = _why_not_stack(s.cards, target)
		"link":
			if arg is Array and arg.size() >= 2:
				before = {"links": st.links.keys(), "manage": st.manage.duplicate(), "why": _why_not_link(int(arg[0]), int(arg[1]))}
		"restart":
			_line("操作", "%s换一局" % _who(peer))


func _acted(peer: int, kind: String, arg: Variant) -> void:
	if QUIET.has(kind):
		return
	_drain()
	if st.run != run:
		_next_run()
		return
	var who := _who(peer)
	match kind:
		"take":
			_took(peer, who, arg)
		"drop":
			if not before.is_empty():
				_dropped(peer, who)
		"gdrop":
			if arg is Array and arg.size() == 2 and arg[0] is Array:
				_line("一起搬", "%s%d 摞，挪动 %s" % [who, arg[0].size() + 1, _xy(arg[1])])
		"link":
			if arg is Array and arg.size() >= 2:
				_linked(who, arg)
		"unlink":
			_line("叫停", "%s线 %s" % [who, str(arg)])
		"open":
			_line("收起或摊开", who + _card(int(arg)))
		"name":
			if arg is Array and arg.size() == 2:
				_line("起名", "%s%s → 「%s」" % [who, _card(int(arg[0])), str(arg[1])])
		"zone":
			if arg is Array and arg.size() == 2 and arg[0] is int and arg[1] is Vector2:
				_line("挪栏", "%s%s，挪动 %s" % [who, ["线索板", "黑市", "收购", "热点"][clampi(arg[0], 0, 3)], _xy(arg[1])])
		"pause", "restart":
			pass      # 前者由“变”那一行说，后者已经写过
		_:
			_line("操作", "%s%s %s" % [who, kind, "" if arg == null else str(arg)])
	_diff()


func _who(peer: int) -> String:
	return "" if st.peers.size() < 2 else ("主机　" if peer == 1 else "加入方　")


func _took(peer: int, who: String, arg: Variant) -> void:
	if typeof(arg) != TYPE_INT:
		return
	var sid: int = st.held_by(peer)
	if sid == -1:
		_line("没拿起来", "%s%s（%s）" % [who, _card(arg), "这张卡不在了" if not st.cards.has(arg) else "这一局已经结束" if st.result != "" else "收着" if st._hidden(arg) else "被扣着" if st.cards[arg].has("hostage") else "原因不明"])
		return
	var s: Dictionary = st.stacks[sid]
	_diff()
	var rest: Array = s.cards.slice(1)
	lifted[peer] = {"cid": s.cards[0], "line": "%s 拿起　%s%s%s 从 %s" % [_stamp(st.elapsed), who, _card(s.cards[0]), "，连同 " + _list(rest) if not rest.is_empty() else "", _xy(Vector2(s.x, s.y))]}


func _dropped(peer: int, who: String) -> void:
	var top: int = before.cards[0]
	var from: Vector2 = before.from
	if before.onto == -1 and st.cards.has(top) and lifted.has(peer) and lifted[peer].cid == top and from.distance_to(before.at) < 2.0:
		lifted.erase(peer)
		_line("点", who + _card(top))
	elif before.onto == -1:
		var text := "%s%s 到 %s" % [who, _list(before.cards), _xy(before.at)]
		if st.cards.has(top):      # 松手的地方不一定留得住：别人的卡会回到板上
			var s: Dictionary = st.stacks[st.cards[top].stack]
			if Vector2(s.x, s.y).distance_to(before.at) > 1.0:
				text += "，落在 %s" % _xy(Vector2(s.x, s.y))
		_line("放下", text)
	else:
		var onto: int = before.onto
		var text := "%s%s → %s：" % [who, _list(before.cards), _card(onto)]
		if not st.cards.has(top):
			text += "用掉了"
		elif st.cards.has(onto) and st.cards[top].stack == st.cards[onto].stack:
			text += "叠上了" + _points(onto)
		else:
			var s: Dictionary = st.stacks[st.cards[top].stack]
			text += "没留在上面，落在 %s%s" % [_xy(Vector2(s.x, s.y)), "（%s）" % before.why if before.why != "" else ""]
		_line("放下", text)
	for sid in st.stacks:      # 是玩家搬的，不再写一遍“挪”
		if st.stacks[sid].cards.has(top) and was.stacks.has(sid):
			was.stacks[sid].at = Vector2(st.stacks[sid].x, st.stacks[sid].y)


func _linked(who: String, arg: Array) -> void:
	var a := int(arg[0])
	var b := int(arg[1])
	var text := "%s%s → %s" % [who, _card(a), _card(b)]
	if before.is_empty() or st.links.keys() != before.links:
		_line("拉线", text)
	elif st.manage != before.manage:
		_line("拉线", text + "：这家归他管")
	else:
		_line("没拉上", "%s（%s）" % [text, before.why if before.why != "" else "原因不明"])


## 叠在别人的卡上：出了几点、要几点
func _points(target: int) -> String:
	if not st.takeable(target):
		return ""
	var p: Array = st.power(target, st.stacks[st.cards[target].stack].cards.slice(1))
	return "（不动武 %d 点、动武 %d 点，要 %d 点）" % [p[0], p[1], st.price(target)]


## 只写看得见的事实，不另算一遍规则
func _why_not_stack(moved: Array, target: int) -> String:
	var b: int = st.stacks[target].cards[0]
	if st.cards[b].type == "job":
		return "" if st.answers().has(moved[0]) else "不是这件委托现在收的答案"
	return "" if st.fits(moved, target) else "规则不许叠"


func _why_not_link(a: int, b: int) -> String:
	if not st.cards.has(a) or not st.cards.has(b):
		return "有一头的卡不在了"
	var out: Array = []
	if not st.can_go(a):
		out.append("%s 现在派不出去%s" % [_card(a), "，手上还有一根线" if st.busy(a) else ""])
	if st.cards[b].own:
		out.append("那张卡是你的")
	elif st._hidden(b):
		out.append("那张卡收着")
	elif st.open_slots(b).is_empty():
		out.append("没有没翻开的「?」")
	elif not st.can_open(a, b):
		out.append("他的点数开不了锁")
	return "，".join(out)


# ---------------------------------------------------------------- 报错

func _drain() -> void:
	if errors == null:
		return
	for e in errors.drain():
		error_n[e.where] = int(error_n.get(e.where, 0)) + 1
		if error_n[e.where] == 1:      # 每帧都错的只写第一次，关文件时写一共几次
			_line("报错", "%s　%s" % [e.where, e.text])
			for l in str(e.trace).split("\n", false):
				_raw("　　　　" + l)


# ---------------------------------------------------------------- 比较

## 现在的样子。卡和摞先比哈希，没变的不细看
func _look() -> Dictionary:
	var out := {"cards": {}, "hash": {}, "stacks": {}, "links": {}, "hunts": {}, "facts": {}, "tale": st.tale.duplicate(),
		"folded": st.folded.keys(), "boxed": st.boxed.keys(), "manage": st.manage.duplicate(), "job": st.job.get("card", -1), "cash": st.purse().size()}
	for c in st.cards:
		out.cards[c] = st.cards[c].duplicate(true)
		out.hash[c] = st.cards[c].hash()
		names[c] = Loc.tx(st.cards[c].name)
	for sid in st.stacks:
		out.stacks[sid] = _stack(sid)
	for l in st.links:
		out.links[l] = st.links[l].slot
	for h in st.hunts:
		out.hunts[h] = [st.hunts[h].tied, st.hunts[h].hold]
	for f in FACTS:
		out.facts[f] = st.get(f)
	return out


func _stack(sid: int) -> Dictionary:
	var s: Dictionary = st.stacks[sid]
	return {"cards": s.cards.duplicate(), "at": Vector2(s.x, s.y), "p": float(s.progress), "held": s.holder != 0}


func _diff() -> void:
	if was.is_empty() or st.run != run:
		return
	var dirty := false
	# 卡：多了、少了、变了
	var lost: Array = was.cards.keys().filter(func(c): return not st.cards.has(c))
	var fresh: Array = []
	for c in st.cards:
		if not was.cards.has(c):
			fresh.append(c)
			names[c] = Loc.tx(st.cards[c].name)
			_keep(c)
			continue
		var h: int = st.cards[c].hash()
		if h == was.hash[c]:
			continue
		var bits := _changes(was.cards[c], st.cards[c])
		if not bits.is_empty():
			dirty = true
			_line("变", "%s：%s" % [_card(c), "，".join(bits)])      # 改名那一行里还是旧名字，新名字在后面
		names[c] = Loc.tx(st.cards[c].name)
		_keep(c)
	for c in fresh:
		_line("出现", "%s 在 %s" % [_face(c), _xy(st.card_pos(c))])
	if not lost.is_empty():
		_line("没了", _list(lost))
		for c in lost:
			was.cards.erase(c)
			was.hash.erase(c)
	dirty = dirty or not fresh.is_empty() or not lost.is_empty()
	# 摞：谁叠着谁、自己挪了地方、读条断了
	for sid in was.stacks.keys():
		if not st.stacks.has(sid):
			was.stacks.erase(sid)
	for sid in st.stacks:
		var s: Dictionary = st.stacks[sid]
		if not was.stacks.has(sid):
			if s.cards.size() > 1:
				_line("叠", _pile(s.cards))
			was.stacks[sid] = _stack(sid)
			continue
		var o: Dictionary = was.stacks[sid]
		if o.cards != s.cards:
			if s.cards.size() > 1 or o.cards.size() > 1:
				_line("叠", _pile(s.cards))
			o.cards = s.cards.duplicate()
		var p := float(s.progress)
		if p > 0.0 and o.p == 0.0 and not o.has("ran"):
			_line("读条", "%s 开始" % _pile(s.cards))
			o.ran = true      # 一处地方一直干下去：只写第一次开始
		elif p == 0.0 and o.p > 0.0 and o.p < 0.9:
			_line("读条", "%s 在 %d%% 断了" % [_pile(s.cards), int(o.p * 100.0)])
			o.erase("ran")
		o.p = p
		o.held = s.holder != 0
		if not o.held:
			var at := Vector2(s.x, s.y)
			if at.distance_to(o.at) > 1.0:
				_line("挪", "%s %s → %s" % [_list(s.cards), _xy(o.at), _xy(at)])
				o.at = at
	# 正在查的线、来找你的人
	for l in was.links.keys():
		if not st.links.has(l):
			_line("查", "线 %d 收了" % l)
			was.links.erase(l)
	for l in st.links:
		var d: Dictionary = st.links[l]
		if was.links.get(l, null) != d.slot:
			_line("查", "线 %d：%s → %s 的「%s」" % [l, _card(d.a), _card(d.b), d.slot])
			was.links[l] = d.slot
	for h in was.hunts.keys():
		if not st.hunts.has(h):
			_line("来人", "%s 不再找你" % _card(h))
			was.hunts.erase(h)
	for h in st.hunts:
		var d: Dictionary = st.hunts[h]
		var now := [d.tied, d.hold]
		if was.hunts.get(h, null) != now:
			_line("来人", _hunter(h))
			was.hunts[h] = now
	# 收起来的、管着的
	for k in [["folded", "收起的组织"], ["boxed", "收进组织的卡"]]:
		var now_: Array = st.get(k[0]).keys()
		if now_ != was[k[0]]:
			var call_it := func(x): return _obj(x) if k[0] == "folded" else _card(x)
			var plus: Array = now_.filter(func(x): return not was[k[0]].has(x)).map(call_it)
			var minus: Array = was[k[0]].filter(func(x): return not now_.has(x)).map(call_it)
			_line("收放", "%s%s%s" % [k[1], "　多了 " + "、".join(plus) if not plus.is_empty() else "", "　少了 " + "、".join(minus) if not minus.is_empty() else ""])
			was[k[0]] = now_
	if st.manage != was.manage:
		_line("管着", "、".join(st.manage.keys().map(func(a): return "%s → %s" % [_card(a), _card(st.manage[a])])) if not st.manage.is_empty() else "没有了")
		was.manage = st.manage.duplicate()
	# 整局的数
	if st.job.get("card", -1) != was.job:
		was.job = st.job.get("card", -1)
		_line("委托", _job())
	var stage_was: Variant = was.facts.stage
	var result_was: Variant = was.facts.result
	for f in FACTS:
		var v: Variant = st.get(f)
		if v != was.facts[f]:
			_line("变", "%s：%s → %s" % [FACTS[f], _val(was.facts[f]), _val(v)])
			was.facts[f] = v
	if dirty:
		var cash: int = st.purse().size()
		if cash != was.cash:
			_line("现金", "%d → %d" % [was.cash, cash])
			was.cash = cash
	if st.tale != was.tale:
		var bits: Array = []
		for k in st.tale:
			var by: int = int(st.tale[k]) - int(was.tale.get(k, 0))
			if by != 0:
				bits.append("%s %s%d" % [k, "+" if by > 0 else "", by])
		if not bits.is_empty():
			_line("计数", "，".join(bits))
		was.tale = st.tale.duplicate()
	if st.stage != stage_was or st.result != result_was:      # 进了下一段、分出胜负：整桌记一遍
		_table()


func _keep(c: int) -> void:
	was.cards[c] = st.cards[c].duplicate(true)
	was.hash[c] = st.cards[c].hash()


func _changes(a: Dictionary, b: Dictionary) -> Array:
	var out: Array = []
	for k in b:
		if SKIP.has(k) or (a.has(k) and (CLOCKS.has(k) or a[k] == b[k])):
			continue
		var name_: String = KEYS.get(k, k)
		out.append("%s %s → %s" % [name_, _val(a[k]), _val(b[k])] if a.has(k) else "＋%s%s" % [name_, "" if b[k] is bool else " " + _val(b[k])])
	for k in a:
		if not b.has(k) and not SKIP.has(k):
			out.append("－" + str(KEYS.get(k, k)))
	return out


# ---------------------------------------------------------------- 整张桌子

func _table() -> void:
	table_t = st.elapsed
	_line("整桌", "第 %d 段　现金 %d　离清查 %s　倍速 ×%d%s　办成委托 %d" % [st.stage, st.purse().size(), "%d 秒" % int(st.pay_left) if st.pay_left >= 0.0 else "还没开始",
		int(st.time_scale), "　暂停中" if st.paused else "", st.jobs_done])
	_raw("　　委托：" + _job())
	for h in st.hunts:
		_raw("　　来人：" + _hunter(h))
	for l in st.links:
		var d: Dictionary = st.links[l]
		_raw("　　在查：线 %d　%s → %s 的「%s」，还有 %.1f 秒" % [l, _card(d.a), _card(d.b), d.slot, d.left])
	for a in st.manage:
		_raw("　　管着：%s → %s" % [_card(a), _card(st.manage[a])])
	var parts := {"你的": [], "别人的": [], "收起来的": []}
	for sid in st.stacks:
		var s: Dictionary = st.stacks[sid]
		var b: int = s.cards[0]
		var more := ""
		if s.holder != 0:
			more += "　拿在手里"
		if float(s.progress) > 0.0:
			more += "　读条 %d%%" % int(float(s.progress) * 100.0)
		parts["收起来的" if st._hidden(b) else "你的" if st.cards[b].own else "别人的"].append("　　　%s %s%s" % [_xy(Vector2(s.x, s.y)), " ← ".join(s.cards.map(_face)), more])
	for k in parts:
		if not parts[k].is_empty():
			_raw("　　%s（%d 摞）" % [k, parts[k].size()])
			for row in parts[k]:
				_raw(row)


func _job() -> String:
	if st.job.is_empty():
		return "没有"
	return "%s%s　说得通的答案：%s" % [Loc.tx(st._ask()), "（要把人带来）" if st.job.bring else "", "、".join(st.job.all.keys().map(_obj))]


func _hunter(h: int) -> String:
	var d: Dictionary = st.hunts[h]
	return "%s（%s 派的）→ %s，%s，还有 %d 秒" % [_face(h), _obj(int(d.org)), _card(int(d.tied)), "扣着人" if d.hold else "在查", int(d.left)]


# ---------------------------------------------------------------- 写法

func _card(c: int) -> String:
	return "%s#%d" % [names.get(c, "不认识的卡"), c]


func _obj(o: int) -> String:
	return Loc.tx(st.world.objs[o].name) if st.world.objs.has(o) else "对象 %d" % o


## 同名的合在一起：现金×3（#8 #9 #10）
func _list(ids: Array) -> String:
	var by := {}
	for c in ids:
		by.get_or_add(names.get(c, "不认识的卡"), []).append("#%d" % c)
	return "、".join(by.keys().map(func(n): return n + by[n][0] if by[n].size() == 1 else "%s×%d（%s）" % [n, by[n].size(), " ".join(by[n])]))


func _pile(ids: Array) -> String:
	return _card(ids[0]) + (" ← " + _list(ids.slice(1)) if ids.size() > 1 else "")


## 一张卡的全部：名字、哪一类、会什么、身上有什么标记、别人的还写价
func _face(c: int) -> String:
	var d: Dictionary = st.cards[c]
	if d.type == "cash" and not d.has("offer"):
		return _card(c) + ("[被追踪]" if d.has("marked") else "")
	var bits: Array = [TYPES.get(d.type, d.type)]
	if d.sub != "":
		bits.append(Loc.tx(d.sub))
	for k in d.icons:
		bits.append("%s %d" % [Loc.t("icon." + k), int(d.icons[k])])
	if d.icon != "":
		bits.append(Loc.t("icon." + d.icon))
	for k in d:
		if KEYS.has(k) and not ["own", "name", "sub", "icons", "level"].has(k):
			bits.append(KEYS[k] if d[k] is bool else "%s %s" % [KEYS[k], _val(d[k])])
	if st.takeable(c):
		bits.append("价 %d" % st.price(c))
	var open: Array = st.open_slots(c)
	if not open.is_empty():
		bits.append("没翻开 " + "/".join(open))
	return "%s[%s]" % [_card(c), " ".join(bits)]


func _val(v: Variant) -> String:
	if v is bool:
		return "是" if v else "否"
	if v is String:
		return "「%s」" % Loc.tx(v)
	if v is float:
		return "%.1f" % v
	if v is Dictionary:
		return "｛%s｝" % "，".join(v.keys().map(func(k): return "%s %s" % [Loc.t("icon." + str(k)) if Defs.ICONS.has(k) else str(k), _val(v[k])]))
	return str(v)


func _xy(p: Variant) -> String:
	return "(%d, %d)" % [int(p.x), int(p.y)] if p is Vector2 else str(p)
