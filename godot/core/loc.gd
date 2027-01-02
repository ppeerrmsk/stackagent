extends RefCounted
## 本地化。文字都在 data/loc/<语言>.json 里，代码里只出现键。
##
## 文件格式：{"keys": {键: 文字}, "src": {中文原句: 译文}, "parts": {中文片段: 译文}}
##   keys  新系统用的键。文字里的 {0} {1} 是参数。
##   src   调查那一层还直接写着中文的句子，整句对上就换。
##   parts 生成出来的名字按片段拼：最长的片段先配。公司、城市、人名不写在这里，从 data/names.gd 并进来。
##
## 快照里的一段文字（消息）有三种写法，界面一律用 tx() 变成当前语言：
##   "@键"                  一个键
##   "@[\"键\", 参数...]"    键加参数；参数自己也可以是消息
##   其余                   中文原文（旧代码），查 src，再按 parts 拼

const Names = preload("res://data/names.gd")

const DIR := "res://data/loc/"
const LANGS := ["zh", "en", "ja"]
const LANG_NAMES := {"zh": "中文", "en": "English", "ja": "日本語"}
const SETTINGS := "user://settings.json"

static var lang := "zh"
static var _data := {}       # 语言 -> {keys, src, parts}
static var _order := {}      # 语言 -> {首字: [parts 的键，长的在前]}
static var _cache := {}      # 语言 -> {原文: 译文}
static var _loaded := false
static var _token: RegEx = null


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for l in LANGS:
		var d := {"keys": {}, "src": {}, "parts": {}}
		var f := FileAccess.open(DIR + l + ".json", FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				for k in d.keys():
					if parsed.get(k) is Dictionary:
						d[k] = parsed[k]
		if l != "zh":
			d.parts.merge(Names.table(l))
		for id in Names.titles():      # 称号是专名，写在 titles.json；在这里当成键 title.<id>
			d["keys"]["title." + str(id)] = Names.title(id, l)
		_data[l] = d
		var by_first := {}
		for k in d.parts:
			by_first.get_or_add(k[0], []).append(k)
		for ch in by_first:
			by_first[ch].sort_custom(func(a, b): return a.length() > b.length())
		_order[l] = by_first
		_cache[l] = {}
	if FileAccess.file_exists(SETTINGS):
		var s = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
		if s is Dictionary and LANGS.has(s.get("lang", "")):
			lang = s.lang


static func set_lang(l: String, remember := true) -> void:
	_ensure()
	if not LANGS.has(l):
		return
	lang = l
	if remember:
		var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"lang": l}))


static func has(key: String, l := "") -> bool:
	_ensure()
	return _data[lang if l == "" else l].keys.has(key)


## 一个键在当前语言里的文字；没有就退回中文；中文也没有就把键原样给出来（一眼能看出漏了）。
static func t(key: String, args: Array = []) -> String:
	_ensure()
	var s: String
	if _data[lang].keys.has(key):
		s = _data[lang].keys[key]
	elif _data.zh.keys.has(key):
		s = _data.zh.keys[key]
	else:
		return key
	for i in args.size():
		s = s.replace("{%d}" % i, _arg(args[i]))
	return s


static func _han(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if c >= 0x4E00 and c <= 0x9FFF:
			return true
	return false


static func _arg(a: Variant) -> String:
	if a is String:
		return tx(a)
	if a is Array:
		return say(a)
	if a is float and a == floorf(a):
		return str(int(a))
	return str(a)


## 把 [键, 参数...] 变成文字。
static func say(m: Array) -> String:
	if m.is_empty():
		return ""
	if str(m[0]) == "+":        # 拼接：参数挨个接起来，普通字符串原样
		var out := ""
		for a in m.slice(1):
			out += a if a is String and not a.begins_with("@") and not _han(a) else _arg(a)
		return out
	return t(str(m[0]), m.slice(1))


## 把一条消息打包成一个字符串，可以放进快照、日志、卡名。
static func msg(key: String, args: Array = []) -> String:
	if args.is_empty():
		return "@" + key
	var a: Array = [key]
	a.append_array(args)
	return "@" + JSON.stringify(a)


## 同一个前缀下有几条：前缀.0、前缀.1……
static func count(prefix: String) -> int:
	_ensure()
	var n := 0
	while _data.zh["keys"].has("%s.%d" % [prefix, n]):
		n += 1
	return n


## 同一个前缀下有几条变体（前缀.0、前缀.1……），按 pick 挑一条；一条都没有时返回 ""。
static func variant(prefix: String, pick: int) -> String:
	var n := count(prefix)
	if n == 0:
		return "@" + prefix if _data.zh.keys.has(prefix) else ""
	return "@%s.%d" % [prefix, absi(pick) % n]


## 界面上任何一段文字都过这里。
static func tx(s: String) -> String:
	if s == "":
		return s
	_ensure()
	if s.begins_with("@["):
		var parsed = JSON.parse_string(s.substr(1))
		return say(parsed) if parsed is Array else s
	if s.find("@") != -1:
		if _token == null:
			_token = RegEx.new()
			_token.compile("@[a-z][a-z0-9_]*(\\.-?[a-z0-9_]+(:[a-z0-9_]+)?)+")
		var hit := _token.search(s)
		if hit != null and hit.get_start() == 0 and hit.get_end() == s.length():
			return t(s.substr(1))
		# 旧的中文句子里夹着键（比如日志里的特工代号）：先把键换成字
		var out0 := ""
		var at := 0
		for m in _token.search_all(s):
			out0 += s.substr(at, m.get_start() - at) + t(m.get_string().substr(1))
			at = m.get_end()
		s = out0 + s.substr(at)
	if lang == "zh":
		return s
	var cache: Dictionary = _cache[lang]
	if cache.has(s):
		return cache[s]
	var out: String
	if _data[lang].src.has(s):
		out = _data[lang].src[s]
	else:
		out = _segments(s)
	cache[s] = out
	return out


## 多行文字，每行各自是一条消息。
static func lines(s: String, sep := "\n") -> String:
	var out := PackedStringArray()
	for part in s.split("\n"):
		out.append(tx(part))
	return sep.join(out)


static func _segments(s: String) -> String:
	var parts: Dictionary = _data[lang].parts
	var order: Dictionary = _order[lang]
	if order.is_empty():
		return s
	var out := ""
	var i := 0
	var n := s.length()
	while i < n:
		var hit := false
		for k in order.get(s[i], []):
			var kl: int = k.length()
			if kl <= n - i and s.substr(i, kl) == k:
				out += str(parts[k])
				i += kl
				hit = true
				break
		if not hit:
			out += s[i]
			i += 1
	while out.find("  ") != -1:
		out = out.replace("  ", " ")
	return out.strip_edges()


## 体检：别的语言比中文少了哪些键。返回 {语言: [缺的键]}。
static func missing() -> Dictionary:
	_ensure()
	var out := {}
	for l in LANGS:
		if l == "zh":
			continue
		var miss: Array = []
		for k in _data.zh.keys:
			if not _data[l].keys.has(k):
				miss.append(k)
		out[l] = miss
	return out
