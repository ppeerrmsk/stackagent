extends SceneTree
## 日志：记得全不全、会不会改动状态、换局和接着存档时文件对不对、脚本报错进不进得去。
## 运行：godot --headless --path . -s tests/test_journal.gd -- [--keep]（--keep 留下写出来的文件，好打开看）
const State = preload("res://core/table_state.gd")
const Journal = preload("res://core/journal.gd")
const Bot = preload("res://tests/bot.gd")
const DIR := "user://journal_test"

var bad := 0


func check(name: String, ok: bool) -> void:
	print(("PASS  " if ok else "FAIL  ") + name)
	bad += int(not ok)


func text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func _init() -> void:
	_clear()
	_hands()
	_same()
	_files()
	_errors()
	_wild()
	if not OS.get_cmdline_user_args().has("--keep"):
		_clear()
	print("test_journal: ", "OK" if bad == 0 else "%d FAILED" % bad)
	quit(mini(bad, 1))


func _clear() -> void:
	if not DirAccess.dir_exists_absolute(DIR):
		return
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR.path_join(f)))


## 一只手能做的事，每样都有一行，而且写得出结果
func _hands() -> void:
	var st = State.new(7)
	var j = Journal.new(st, DIR)
	var me: int = st.my_people()[0]
	var man: int = st.stranger
	st.intent(1, "take", me)
	st.intent(1, "drop", null)
	check("a card picked up and put back is one click", text(j.path).contains("点　" + j._card(me)) and not text(j.path).contains("] 拿起"))
	st.intent(1, "take", me)
	st.intent(1, "move", st.card_pos(man) + Vector2(4, 6))
	st.intent(1, "drop", null)
	check("stacking says what went where, and the points", text(j.path).contains("放下　%s → %s：叠上了（" % [j._card(me), j._card(man)]))
	for i in 80:
		st.tick(0.25)
	check("what the rules did is there too: stage, message, new card", text(j.path).contains("第几段：-2 → -1") and text(j.path).contains("出现") and text(j.path).contains("] 说　"))
	st.intent(1, "link", [me, man])
	check("a line that goes on", text(j.path).contains("拉线　%s → %s" % [j._card(me), j._card(man)]))
	st.intent(1, "link", [me, me])
	check("a line that does not says why", text(j.path).contains("没拉上　") and text(j.path).contains("那张卡是你的"))
	st.intent(1, "take", man)
	st.intent(1, "move", Vector2(1900, 900))
	st.intent(1, "drop", null)
	check("a card that does not stay where it was let go says where it ended up", text(j.path).contains("放下　%s 到 (1900, 900)，落在 " % j._card(man)))
	st.intent(1, "take", 99999)
	check("a card that is not there", text(j.path).contains("没拿起来　"))
	var where: String = j.mark()
	check("export: a mark and the whole table, in a file that is there", FileAccess.file_exists(where) and text(j.path).get_slice("导出　", 1).contains("整桌"))
	j.close("测完")


## 记日志不改变这一局：同一个世界、同一个机器人，有没有日志都走到同一个样子
func _same() -> void:
	var ends: Array = []
	var took: Array = []
	for with in [false, true]:
		var st = State.new(5)
		var j = Journal.new(st, DIR) if with else null
		var bot = Bot.new(st)
		var t := Time.get_ticks_usec()
		for i in 150:
			bot.step()
			for k in 16:
				st.tick(0.25)
		took.append((Time.get_ticks_usec() - t) / 1000)
		st.run = ""
		ends.append(var_to_str(st.dump()))
		if with:
			st.run = j.run
			check("ten minutes of a bot: a file of a sane size (%d KB, %d lines)" % [text(j.path).length() / 1024, text(j.path).count("\n")], text(j.path).length() < 2000000)
			var n: int = st.cards.size()
			var t0 := Time.get_ticks_usec()
			for i in 200:
				j._diff()
			print("  一帧比较一次要 %.2f 毫秒（%d 张卡）" % [(Time.get_ticks_usec() - t0) / 200000.0, n])
			j.close("测完")
	print("  没有日志 %d 毫秒，有日志 %d 毫秒" % took)
	check("the journal only watches: the game ends up the same with and without it", ends[0] == ends[1])


## 换一局另起一个文件；接着存档写回同一份
func _files() -> void:
	var st = State.new(3)
	var j = Journal.new(st, DIR)
	var first: String = j.path
	st.intent(1, "restart", null)
	check("a new game is a new file", j.path != first and text(first).contains("换了一局") and text(j.path).contains("开局："))
	st.tick(1.0)
	var d: Dictionary = bytes_to_var(var_to_bytes(st.dump()))
	j.close("离开")
	var two = State.new(1)
	two.restore(d)
	var j2 = Journal.new(two, DIR)
	check("a loaded game goes on in the same file", j2.path == j.path and text(j2.path).contains("离开") and text(j2.path).contains("接着存档玩"))
	check("the latest one is found", Journal.latest(DIR) != "")
	j2.close("离开")


func _errors() -> void:
	var st = State.new(2)
	var j = Journal.new(st, DIR)
	if j.errors == null:
		print("  这个引擎版本听不到脚本报错，跳过")
	else:
		for i in 3:
			push_error("故意报的错")
			st.tick(0.1)
		j.close("测完")
		check("script errors land in the file, once, with a count", text(j.path).count("故意报的错") == 1 and text(j.path).contains("一共出现 3 次"))


## 两个人乱来：不出错，编号都认得
func _wild() -> void:
	for s in [1, 2, 3, 4]:
		var st = State.new(s)
		if s % 2 == 0:
			st.skip_intro()
		var j = Journal.new(st, DIR)
		var rng := RandomNumberGenerator.new()
		rng.seed = s
		for i in 800:
			var ids: Array = st.cards.keys()
			var a: int = ids[rng.randi_range(0, ids.size() - 1)]
			var b: int = ids[rng.randi_range(0, ids.size() - 1)]
			var peer := rng.randi_range(1, 2)
			match rng.randi_range(0, 6):
				0, 1, 2:
					st.intent(peer, "take", a)
					if st.cards.has(b):
						st.intent(peer, "move", st.card_pos(b) + Vector2(4, 6))
					st.intent(peer, "drop", null)
				3:
					st.intent(peer, "take", a)
				4:
					var mine: Array = st.my_people()
					if not mine.is_empty():
						st.intent(peer, "link", [mine[0], b])
				5:
					st.intent(peer, "open", a)
				6:
					st.intent(peer, "gdrop", [[st.cards[a].stack], Vector2(30, 0)])
			st.tick(rng.randf_range(0.05, 1.5))
		check("two people doing anything at all, world %d: every card has a name, no script errors" % s, not text(j.path).contains("不认识的卡") and j.error_n.is_empty())
		j.close("测完")
