extends RefCounted
## 弹球的声音：球走的是直线，忽然拐弯就是撞上了东西。只从快照里的位置听，联机的两边都一样。

const Snd = preload("res://ui/snd.gd")
const Defs = preload("res://data/defs.gd")

const TURN := 0.06        # 方向偏了这么多（弧度）才算拐弯
const REST := 0.12        # 同一个球两次碰撞至少隔多久
const LOUD := 600.0       # 这么快撞上去最响

var was: Array = []       # 每个球 {p, v, go, t, hit}


## list：每个球 [x, y, 在不在动, 谁拿着, ...]；now：画面的时刻（秒）
func hear(list: Array, now: float) -> void:
	if was.size() != list.size():
		was = list.map(func(b): return {"p": Vector2(b[0], b[1]), "v": Vector2.ZERO, "go": b[2], "h": b[3], "t": now, "hit": -9.0})
		return
	for i in list.size():
		var b: Array = list[i]
		var o: Dictionary = was[i]
		var p := Vector2(b[0], b[1])
		var step: Vector2 = p - o.p
		if b[3] != o.h:
			Snd.play("pick" if b[3] != 0 else "drop", p, 1.25, -4.0)
		if b[2] and not o.go and b[3] == 0 and o.h == 0:      # 原来停着，动起来了：被别的球撞的，或者被弹出去的
			if range(list.size()).any(func(j): return j != i and was[j].go and was[j].p.distance_to(o.p) < Defs.SLING_RADIUS * 4.0):
				_knock(o, p, 400.0, now)
			else:
				Snd.play("launch", p)
			o.v = Vector2.ZERO
		elif b[2] and o.go and step.length() > 1.0 and now > o.t:
			var v: Vector2 = step / (now - o.t)
			if o.v != Vector2.ZERO and absf(o.v.angle_to(v)) > TURN:
				_knock(o, p, maxf(v.length(), o.v.length()), now)
			o.v = v
		if p != o.p or b[2] != o.go:
			o.t = now
		o.p = p
		o.go = b[2]
		o.h = b[3]


func _knock(o: Dictionary, p: Vector2, speed: float, now: float) -> void:
	if now - o.hit >= REST:
		o.hit = now
		Snd.play("ball", p, 1.0, lerpf(-14.0, 0.0, clampf(speed / LOUD, 0.0, 1.0)))
