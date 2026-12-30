extends RefCounted
## 联机时快照怎么打包：转成字节再压缩。主机和加入方用同一对函数，换哪家联机服务都不用改。

const LIMIT := 1 << 22      # 解开以后最多 4 MB，超过的当坏包（平时二三十 KB）


## [压缩前多大, 压缩后的字节]。解的时候要知道原来多大，所以一起发
static func pack(d: Dictionary) -> Array:
	var raw := var_to_bytes(d)
	return [raw.size(), raw.compress(FileAccess.COMPRESSION_ZSTD)]


## 解不开就给空的，这一份不用，等下一份
static func unpack(size: int, bytes: PackedByteArray) -> Dictionary:
	if size <= 0 or size > LIMIT or bytes.is_empty():
		return {}
	var raw := bytes.decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return {}
	var d: Variant = bytes_to_var(raw)
	return d if d is Dictionary else {}
