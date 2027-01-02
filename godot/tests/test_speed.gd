extends SceneTree
## 测速：机器人打到后期的一张大桌子，量每帧的快照和出一件委托各要多少毫秒。取中位数，和电脑快慢有关；别的测试在跑时不准，要单独跑。
## 运行：godot --headless --path . -s tests/test_speed.gd -- [--save=存档的完整路径]（不写就现打一局，约 15 秒）
const State = preload("res://core/table_state.gd")
const Gen = preload("res://core/world_gen.gd")
const Save = preload("res://core/save.gd")
const Bot = preload("res://tests/bot.gd")
const STEPS := 450
const LIMIT := {"快照": 12.0, "出委托": 5.0}      # 毫秒。60 帧一帧是 16.7


func _med(n: int, f: Callable) -> float:
	var all: Array = []
	for i in n:
		var t := Time.get_ticks_usec()
		f.call()
		all.append((Time.get_ticks_usec() - t) / 1000.0)
	all.sort()
	return all[n / 2]


func _init() -> void:
	var st = State.new(1)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--save=") and not Save.load_into(st, a.trim_prefix("--save=")):
			print("test_speed: 存档读不了")
			quit(1)
			return
	if st.elapsed == 0.0:
		var bot = Bot.new(st, "plain")
		for i in STEPS:
			if st.result != "":
				break
			bot.step()
			for k in 16:
				st.tick(0.25)
	var got := {
		"快照": _med(60, func(): st.snapshot()),
		"出委托": _med(20, func(): Gen.make_job(st.world, st.card_of.keys(), st.seen.keys(), st.gone, st.rng, "", false, st._off())),
	}
	print("桌上 %d 张卡，%d 家组织，%d 个对象，第 %.0f 分钟" % [st.cards.size(), st.world.orgs.size(), st.world.objs.size(), st.elapsed / 60.0])
	var slow := 0
	for k in got:
		slow += int(got[k] > LIMIT[k])
		print("  %s %.2f 毫秒（上限 %.0f）" % [k, got[k], LIMIT[k]])
	print("test_speed: ", "OK" if slow == 0 else "%d 项太慢" % slow)
	quit(slow)
