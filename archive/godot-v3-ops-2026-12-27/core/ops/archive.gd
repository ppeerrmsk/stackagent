extends "res://core/ops/module.gd"
## 档案库：见过的东西记下来，随时能翻。条目的文字都在 data/loc/ 里。
##
## 条目的 id 是 “类别:名字”：card:workshop、bg:clergy、trait:no_record、faction:pmc、
## enemy:praetorian、threat:audit、chapter:c3、lore:l_ledger。别的系统发 "seen" 事件，这里记。
## 档案跨局保留（user://archive.json）：这一局没见过、以前见过的条目，照样能翻。

const PATH := "user://archive.json"

var seen := {}          # 这一局见过的
var ever := {}          # 历来见过的
var dirty := false
var scan_t := 0.0
var persist := true     # 测试里关掉，不写盘


func setup(state) -> void:
	super.setup(state)
	if FileAccess.file_exists(PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if d is Dictionary:
			ever = d


func reset() -> void:
	seen = {}
	var camp = st.sys.campaign       # 开局所在的那一章（战役比档案库先重置，它发的事件这里收不到）
	see("chapter:" + camp.chap)
	for l in camp.chapter().get("lore", []):
		see("lore:" + l)


func dump() -> Dictionary:
	return {"seen": seen}


func restore(d: Dictionary) -> void:
	seen = d.get("seen", {})


func see(id: String) -> void:
	if seen.has(id):
		return
	seen[id] = true
	if not ever.has(id):
		ever[id] = true
		dirty = true


func on_event(ev: String, d: Dictionary) -> void:
	match ev:
		"seen":
			see(d.id)
		"loot":      # 打下一个据点，有时能翻到一页别人的东西
			var pool: Array = []
			for id in Db.ids("lore"):
				var l: Dictionary = Db.row("lore", id)
				if l.has("drop") and int(l.drop) <= st.sys.campaign.rank() and not seen.has("lore:" + id):
					pool.append(id)
			if not pool.is_empty() and st.rng.randf() < 0.6:
				var id: String = pool[st.rng.randi_range(0, pool.size() - 1)]
				see("lore:" + id)
				st.say(Loc.msg("log.lore", ["@lore.%s.title" % id]))
				st.emit("lore", {})


func tick(dt: float) -> void:
	scan_t -= dt
	if scan_t > 0.0:
		return
	scan_t = 1.0
	for cid in st.cards:
		var c: Dictionary = st.cards[cid]
		if Catalog.is_ops(c.type) and not c.type.begins_with(Catalog.LESSON):
			see("card:" + c.type)
		if c.has("agent") and c.own:
			for t in c.agent.traits:
				see("trait:" + t)
			for m in c.agent.get("methods", []):
				see("method:" + m)
	if dirty and persist:
		dirty = false
		var f := FileAccess.open(PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(ever))


func snapshot(d: Dictionary) -> void:
	d["arch"] = {"seen": seen.keys(), "ever": ever.size()}
