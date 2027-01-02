extends RefCounted
## 内容表：data/content/*.json，每张表是 {id: 行}。现在只剩专名（公司、城市、人名、称号），三种语言写在同一行，见 data/names.gd。
## 规则和数值都在 data/defs.gd，文字在 data/loc/。

const DIR := "res://data/content/"
const TABLES := ["cities", "people", "orgs", "titles"]

static var _t := {}


static func _ensure() -> void:
	if not _t.is_empty():
		return
	for name in TABLES:
		var f := FileAccess.open(DIR + name + ".json", FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text()) if f != null else null
		if not (parsed is Dictionary):
			push_error("内容表读不出来：" + name)
			parsed = {}
		for id in parsed:
			if parsed[id] is Dictionary:
				parsed[id]["id"] = id
		_t[name] = parsed


static func row(name: String, id: String) -> Dictionary:
	_ensure()
	return _t[name].get(id, {})


static func ids(name: String) -> Array:
	_ensure()
	return _t[name].keys()


static func has(name: String, id: String) -> bool:
	_ensure()
	return _t[name].has(id)
