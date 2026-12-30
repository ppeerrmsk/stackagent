extends Logger
## 把引擎和脚本的报错攒起来，等日志（journal.gd）来取。报错可能来自别的线程，所以这里只攒，不写文件。

const MAX := 50      # 两次来取之间最多攒几条

var lock := Mutex.new()
var got: Array = []


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	var trace := ""
	for b in script_backtraces:
		trace += b.format() + "\n"
	lock.lock()
	if got.size() < MAX:
		got.append({"where": "%s:%d %s" % [file, line, function], "text": ("警告：" if error_type == ERROR_TYPE_WARNING else "") + (rationale if rationale != "" else code), "trace": trace})
	lock.unlock()


func drain() -> Array:
	lock.lock()
	var out := got
	got = []
	lock.unlock()
	return out
