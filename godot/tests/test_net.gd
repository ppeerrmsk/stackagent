extends SceneTree
## 差网络下联机撑不撑得住。每种网络开一对真的主机和加入方，中间隔一个转发，由它来延迟、丢包、限速、断一会儿。
## 运行：godot --headless --path . -s tests/test_net.gd -- [--only=名字]
## 主机先让机器人打到第 9 段（S_ARMS），桌子够大。应以 test_net: OK 结束，约一分钟。

const WARM := 20.0      # 主机打到第 8 段要的时间
const LATE := 1.5       # 线路上最多堵几秒：堵多久，加入方看到的就旧多久
const NETS := [
	# 名字，单程延迟（毫秒），丢包，每秒最多多少字节（0 = 不限），断网从第几秒起，断几秒，画面最久可以停几秒
	["far", 54, 0.0, 0, 0.0, 0.0, 1.0],
	["lossy", 54, 0.05, 0, 0.0, 0.0, 2.0],
	["narrow", 54, 0.0, 40000, 0.0, 0.0, 2.0],
	["thin", 54, 0.02, 20000, 0.0, 0.0, 3.0],
	["blip", 54, 0.0, 0, 10.0, 7.0, 12.0],
	["room", 54, 0.0, 0, 0.0, 0.0, 1.0],      # 走网上开房那条路（game/online.gd），只是底下换成本机直连
]

var rows: Array = []
var t0 := 0
var joined := false
var stop_at := 0.0


func _init() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	t0 = Time.get_ticks_msec()
	for i in NETS.size():
		var n: Array = NETS[i]
		if only != "" and n[0] != only:
			continue
		var r := {"net": n, "port": 17800 + i * 2, "in": UDPServer.new(), "client": null, "out": PacketPeerUDP.new(), "q": [[], []], "free": [0.0, 0.0], "peak": 0.0, "log": OS.get_user_data_dir() + "/net_%s_" % n[0]}
		r["in"].listen(r.port + 1, "127.0.0.1")
		r.out.bind(0, "127.0.0.1", 1 << 20)
		r.out.set_dest_address("127.0.0.1", r.port)
		r.host = _spawn(r, "host", ["--autostart=room" if n[0] == "room" else "--autostart=host", "--eosg-transport=enet", "--seed=%d" % (i + 1), "--port=%d" % r.port, "--play=9", "--stay", "--life=60"])
		rows.append(r)


func _spawn(r: Dictionary, who: String, more: Array) -> int:
	var path: String = r.log + who + ".log"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return OS.create_process(OS.get_executable_path(), ["--headless", "--max-fps", "60", "--log-file", path, "--path", ProjectSettings.globalize_path("res://"), "--", "--journal=off"] + more)


func _process(_dt: float) -> bool:
	var now := (Time.get_ticks_msec() - t0) / 1000.0
	if not joined and now > WARM:
		joined = true
		for r in rows:
			r.join = _spawn(r, "join", ["--autostart=code" if r.net[0] == "room" else "--autostart=join", "--code=ABC234", "--eosg-transport=enet", "--port=%d" % (r.port + 1), "--selftest=net"])
	for r in rows:
		_relay(r, now)
	if joined and now > WARM + 3.0 and (rows.all(func(r): return not OS.is_process_running(r.join)) or now > 70.0):
		_finish()
		return true
	OS.delay_msec(1)
	return false


func _relay(r: Dictionary, now: float) -> void:
	r["in"].poll()
	if r["in"].is_connection_available():
		r.client = r["in"].take_connection()
		r.begin = now
	if r.client != null:
		while r.client.get_available_packet_count() > 0:
			_queue(r, 0, r.client.get_packet(), now)
	while r.out.get_available_packet_count() > 0:
		_queue(r, 1, r.out.get_packet(), now)
	for way in 2:
		while not r.q[way].is_empty() and r.q[way][0][0] <= now:
			var p: PackedByteArray = r.q[way].pop_front()[1]
			if way == 0:
				r.out.put_packet(p)
			elif r.client != null:
				r.client.put_packet(p)


func _queue(r: Dictionary, way: int, p: PackedByteArray, now: float) -> void:
	var n: Array = r.net
	var on: float = now - r.get("begin", now)
	if randf() < n[2] or (n[5] > 0.0 and on > n[4] and on < n[4] + n[5]):
		return
	r.free[way] = maxf(r.free[way], now)
	if n[3] > 0:
		r.free[way] += float(p.size()) / n[3]      # 限速：排队，不丢。中转走 TCP 时就是这样，越堵越慢
	r.peak = maxf(r.peak, r.free[way] - now)
	r.q[way].append([r.free[way] + n[1] / 1000.0, p])


func _finish() -> void:
	var bad := 0
	for r in rows:
		var said := ""
		for line in FileAccess.get_file_as_string(r.log + "join.log").split("\n"):
			if line.begins_with("NET "):
				said = line.strip_edges()
		var stuck := float(said.get_slice("最久停 ", 1).get_slice(" 秒", 0)) if said != "" else 999.0
		var ok: bool = said.begins_with("NET OK") and stuck <= r.net[6] and r.peak <= LATE
		bad += int(not ok)
		print("  %s  %-7s %s　线路上最多堵 %.1f 秒" % ["ok  " if ok else "FAIL", r.net[0], said if said != "" else "加入方没有结果，看 " + r.log + "join.log", r.peak])
		for pid in [r.host, r.get("join", 0)]:      # 只关自己开的
			if pid > 0 and OS.is_process_running(pid):
				OS.kill(pid)
	print("test_net: ", "OK" if bad == 0 else "%d FAILED" % bad)
	quit(1 if bad > 0 else 0)
