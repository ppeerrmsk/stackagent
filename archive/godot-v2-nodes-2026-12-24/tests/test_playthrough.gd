extends SceneTree
## 机器人通关：只看快照、只发意图，在 20 个不同的世界里各查 8 个案子。
## 机器人不看真相图，问号随便挑（最笨的玩家）。用来确认不会卡死，并统计重复程度。
## 运行：godot --headless --path . -s tests/test_playthrough.gd

const Defs = preload("res://data/defs.gd")
const TableState = preload("res://core/table_state.gd")

const WORLDS := 20
const GOAL := 8


func play(seed_value: int, stats: Dictionary, smart: bool) -> bool:
	var st := TableState.new(seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919
	var probes := 0
	var guard := 0
	while st.solved < GOAL and guard < 4000:
		guard += 1
		var snap := st.snapshot()
		if snap.done:
			break
		var acted := false
		for c in snap.cases:
			if not c.solved and c.lit:
				st.intent(1, "answer", [c.key, c.ans])
				acted = true
				stats.boards.append(c.objs.size())
		if acted:
			continue
		var targets: Array = []
		for c in snap.cases:
			if c.solved:
				continue
			for o in c.objs:
				for r in o.rows:
					if r.st == "q" and r.p < 0.0:
						targets.append([c.key, o.id, r.k])
		var busy := false
		for a in snap.agents:
			if not a.job.is_empty():
				busy = true
			elif not targets.is_empty():
				var pick: Array = targets.pop_at(rng.randi_range(0, targets.size() - 1))
				if smart:
					# 对照组：看着真相图走最短的路（玩家做不到，只用来量“最少要查几次”）
					for key in st.active_cases():
						var h: Array = st.hint(key)
						if not h.is_empty():
							pick = [key, h[0], h[1]]
							break
				st.intent(1, "probe", [a.key, pick[0], pick[1], pick[2]])
				probes += 1
				busy = true
		if not busy:
			print("  seed %d: 卡住了，已结案 %d" % [seed_value, st.solved])
			return false
		for i in 10:
			st.tick(0.1)
	for key in st.cases:
		var c: Dictionary = st.cases[key]
		if c.solved and st.cases.keys().find(key) >= Defs.STAGES.size():
			var sig: String = c.tpl + ":" + c.sig
			stats.sigs[sig] = stats.sigs.get(sig, 0) + 1
			stats.free += 1
	stats.probes += probes
	stats.solved += st.solved
	stats.time += st.t
	return st.solved >= GOAL or st.snapshot().done


func _init() -> void:
	var best := {"sigs": {}, "free": 0, "probes": 0, "solved": 0, "time": 0.0, "boards": []}
	for seed_value in range(1, WORLDS + 1):
		play(seed_value, best, true)
	best.boards.sort()
	print("  对照（走最短的路）：共结案 %d 个，平均每案查 %.1f 次；结案时线索板上的对象数中位 %d，最多 %d" % [best.solved,
		float(best.probes) / best.solved, best.boards[best.boards.size() / 2], best.boards[best.boards.size() - 1]])
	var stats := {"sigs": {}, "free": 0, "probes": 0, "solved": 0, "time": 0.0, "boards": []}
	var ok := 0
	for seed_value in range(1, WORLDS + 1):
		if play(seed_value, stats, false):
			ok += 1
	var top := 0
	for k in stats.sigs:
		top = maxi(top, stats.sigs[k])
	stats.boards.sort()
	var n: int = stats.boards.size()
	print("  乱点的机器人：共结案 %d 个，平均每案查 %.1f 次、%.0f 秒" % [stats.solved, float(stats.probes) / stats.solved, stats.time / stats.solved])
	print("  结案时线索板上的对象数：中位 %d，最多 %d" % [stats.boards[n / 2], stats.boards[n - 1]])
	print("  自由阶段 %d 个案子里有 %d 种不同的路径形状，最常见的一种占 %d%%" % [stats.free, stats.sigs.size(), top * 100 / maxi(stats.free, 1)])
	print("RESULT: %d / %d 通关" % [ok, WORLDS])
	quit(0 if ok == WORLDS else 1)
