extends Node
## 音效的公共规则：每个声音多大声、多久能响一次、跟不跟着桌面上的位置走。说明见 docs/design/ui-guidelines.md 第 9 节。
## 声音本身由 tools/make_sounds.gd 合成，放在 ui/sounds/，同一个声音有几个版本，轮着用。
## 哪里要响就写 Snd.play("名字", 位置)。没有这个节点时（无头测试只跑规则）什么也不做。

const DIR := "res://ui/sounds/"
const BUS := "Sfx"
const SETTINGS := "user://sound.json"
const LEVELS := [1.0, 0.5, 0.0]        # 音量只有三档
const LEVEL_KEYS := ["ui.sound.on", "ui.sound.low", "ui.sound.off"]
const VOICES := 20                     # 最多同时响几个
const FAR := 2600.0                    # 桌面上隔这么远就听不见
const PEER_DB := -8.0                  # 另一个玩家手上的动作轻一些

## 常听到的（卡、放线、按钮）压低，大事（接上、查明、答案、结案、好坏消息）才突出。
## 名字 -> [几个版本, 音量 dB, 两次之间至少隔几秒, 音高随机上下浮动多少]
const LIST := {
	"pick": [3, -9.0, 0.04, 0.04], "drop": [3, -12.0, 0.04, 0.04], "stack": [3, -8.0, 0.04, 0.02],
	"out": [3, -13.0, 0.04, 0.05], "in": [3, -12.0, 0.05, 0.05], "gone": [2, -6.0, 0.09, 0.04],
	"flip": [3, -9.0, 0.06, 0.03], "lit": [1, -8.0, 0.25, 0.0], "tick": [2, -17.0, 0.2, 0.06], "cash": [2, -8.0, 0.3, 0.03],
	"yarn": [2, -9.0, 0.05, 0.02], "reel": [3, -15.0, 0.022, 0.03], "catch": [1, -11.0, 0.08, 0.0],
	"link": [2, -3.0, 0.08, 0.0], "cut": [2, -4.0, 0.08, 0.03], "slack": [2, -10.0, 0.08, 0.03],
	"found": [3, -4.0, 0.3, 0.0], "answer": [1, -3.0, 0.8, 0.0],
	"good": [1, -7.0, 0.4, 0.0], "bad": [2, -5.0, 0.3, 0.03], "alert": [1, -6.0, 1.0, 0.0],
	"buzz_crypto": [1, -5.0, 1.0, 0.0], "buzz_fight": [1, -5.0, 1.0, 0.0], "buzz_wreck": [1, -5.0, 1.0, 0.0], "buzz_hoard": [1, -5.0, 1.0, 0.0], "buzz_safe": [1, -5.0, 1.0, 0.0],
	"buzz_scandal": [1, -5.0, 1.0, 0.0], "buzz_bounty": [1, -5.0, 1.0, 0.0], "buzz_insider": [1, -5.0, 1.0, 0.0], "buzz_debris": [1, -5.0, 1.0, 0.0], "buzz_convoy": [1, -5.0, 1.0, 0.0], "buzz_turf": [1, -5.0, 1.0, 0.0], "buzz_break": [1, -5.0, 1.0, 0.0], "buzz_relief": [1, -5.0, 1.0, 0.0],
	"buzz_late": [1, -8.0, 1.0, 0.0], "buzz_won": [1, -3.0, 1.0, 0.0], "buzz_lost": [1, -4.0, 1.0, 0.0],
	"solved": [1, -3.0, 1.0, 0.0], "brief": [1, -3.0, 1.0, 0.0], "pause": [1, -6.0, 0.05, 0.0], "resume": [1, -6.0, 0.05, 0.0],
	"hover": [1, -11.0, 0.03, 0.03], "press": [1, -11.0, 0.03, 0.03], "open": [1, -10.0, 0.08, 0.02], "close": [1, -11.0, 0.08, 0.02],
	"select": [1, -9.0, 0.08, 0.0], "ball": [3, -4.0, 0.03, 0.03], "launch": [1, -5.0, 0.08, 0.03],
}

static var me: Node = null
static var heard := {}                 # 名字 -> 响过几次（自测用）

var level := 0                         # LEVELS 里的第几档
var streams := {}                      # 名字 -> [几个版本]
var last := {}                         # 名字 -> 上一次响的时刻
var turn := {}                         # 名字 -> 轮到第几个版本
var flat: Array = []                   # 界面的声音，不分左右
var placed: Array = []                 # 桌面上的声音，按位置分左右和远近
var queue: Array = []                  # 晚一点才响的 [时刻, 名字, 位置, 音高, 音量]
var clock := 0.0


func _init() -> void:
	me = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	for id in LIST:
		streams[id] = range(LIST[id][0]).map(func(k): return _load("%s%s_%d.wav" % [DIR, id, k]))
	if AudioServer.get_bus_index(BUS) == -1:
		AudioServer.add_bus()
		var b := AudioServer.bus_count - 1
		AudioServer.set_bus_name(b, BUS)
		AudioServer.add_bus_effect(b, AudioEffectHardLimiter.new())      # 很多声音撞在一起也不爆音
	for i in VOICES:
		if i < 6:
			flat.append(AudioStreamPlayer.new())
			add_child(flat[-1])
		else:
			var p := AudioStreamPlayer2D.new()
			p.max_distance = FAR
			p.panning_strength = 0.7
			placed.append(p)
			add_child(p)
	for p in flat + placed:
		p.bus = BUS
	if FileAccess.file_exists(SETTINGS):
		var s = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
		if s is Dictionary:
			level = clampi(int(s.get("level", 0)), 0, LEVELS.size() - 1)
	_apply()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and me == self:
		me = null


## 工程没导入过时直接读文件，和字体一样。
static func _load(path: String) -> AudioStream:
	if ResourceLoader.exists(path):
		var s = load(path)
		if s != null:
			return s
	return AudioStreamWAV.load_from_file(path)


func _apply() -> void:
	var b := AudioServer.get_bus_index(BUS)
	AudioServer.set_bus_mute(b, LEVELS[level] <= 0.0)
	AudioServer.set_bus_volume_db(b, linear_to_db(maxf(LEVELS[level], 0.001)))


## 换到下一档音量，并记住。
static func next_level(remember := true) -> void:
	if me == null:
		return
	me.level = (me.level + 1) % LEVELS.size()
	me._apply()
	if remember:
		var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"level": me.level}))


static func level_key() -> String:
	return LEVEL_KEYS[0 if me == null else me.level]


## 响一声。at = 桌面上的位置，不给就是界面的声音；delay = 晚几秒，和动效的错开对上。
static func play(id: String, at: Variant = null, pitch := 1.0, db := 0.0, delay := 0.0) -> void:
	if me == null:
		return
	var when: float = me.clock + delay
	if when < me.last.get(id, -9.0) + LIST[id][2]:
		return
	me.last[id] = when
	heard[id] = heard.get(id, 0) + 1
	if delay > 0.0:
		me.queue.append([when, id, at, pitch, db])
	else:
		me._start(id, at, pitch, db)


func _process(delta: float) -> void:
	clock += delta
	for q in queue:
		if q[0] <= clock:
			_start(q[1], q[2], q[3], q[4])
	queue = queue.filter(func(q): return q[0] > clock)


func _start(id: String, at: Variant, pitch: float, db: float) -> void:
	var spec: Array = LIST[id]
	turn[id] = (turn.get(id, -1) + 1) % int(spec[0])
	var p = _free(flat if at == null else placed)
	p.stream = streams[id][turn[id]]
	p.volume_db = spec[1] + db
	p.pitch_scale = pitch * (1.0 + randf_range(-spec[3], spec[3]))
	if at != null:
		p.position = at
	p.play()


## 找一个空着的；都在响就换掉响得最久的那个。
func _free(list: Array) -> Node:
	var old: Node = list[0]
	for p in list:
		if not p.playing:
			return p
		if p.get_playback_position() > old.get_playback_position():
			old = p
	return old
