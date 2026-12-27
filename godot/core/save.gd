extends RefCounted
## 存档：整局一个文件。内容是 table_state.dump() 的结果。

const PATH := "user://save.dat"


static func has_save(path: String = PATH) -> bool:
	return FileAccess.file_exists(path)


## 战斗中不存（打完再存）。
static func write(state, path: String = PATH) -> bool:
	if state == null:
		return false
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_var(state.dump())
	return true


static func load_into(state, path: String = PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var d = f.get_var()
	return d is Dictionary and state.restore(d)


static func erase(path: String = PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
