extends RefCounted
## 热点那一栏的框和画面。十件各画各的，只有画法，不含规则。
## 画面跟着投进去的多少变：s = 投到几成（0 到 1），投得越多画得越满、越亮。t 是走动的时间，a 是整体的不透明度。
## 框的一圈边线就是剩下的时间：绕着栏一圈，收场时走完。

const UI = preload("res://ui/ui.gd")


static func hue(key: String) -> Color:
	return UI.BUZZ.get(key, UI.kind("chance"))


## 整个框。open = 打开了几成（0 到 1），left = 还剩几成时间
static func frame(ci: CanvasItem, r: Rect2, key: String, t: float, s: float, left: float, open: float, a := 1.0) -> void:
	var c := hue(key)
	var now := Rect2(r.position, Vector2(r.size.x * open, r.size.y))
	UI.fill(ci, now, Color(UI.BOARD, a), UI.R_TILE)
	if open < 0.98:
		return
	var up := r.size.y * lerpf(0.25, 0.9, s)      # 底下涌上来的颜色：投得越多越高
	var deep := lerpf(0.16, 0.42, s) * a
	var rad := float(UI.R_TILE)
	var pts := PackedVector2Array([Vector2(r.position.x, r.end.y - up), Vector2(r.end.x, r.end.y - up)])
	for i in 14:      # 底下两个角跟着框是圆的
		var right := i < 7
		pts.append(Vector2(r.end.x - rad if right else r.position.x + rad, r.end.y - rad) + Vector2.from_angle((i if right else i - 1) / 12.0 * PI) * rad)
	var shades := PackedColorArray()
	for p in pts:
		shades.append(Color(c, deep * (p.y - r.end.y + up) / up))
	ci.draw_polygon(pts, shades)
	art(ci, key, Rect2(r.position + Vector2(132, 64), Vector2(r.size.x - 148.0, r.size.y - 88.0)), c, t, s, a)
	edge(ci, r, Color(c, 0.22 * a), 1.0)
	edge(ci, r, Color(c, a), left)


## 绕着框走 k 成的一圈线，从左上角起顺时针
static func edge(ci: CanvasItem, r: Rect2, color: Color, k: float) -> void:
	var rad := float(UI.R_TILE)
	var q := r.grow(-1.5)
	var pts := PackedVector2Array()
	for i in 4:
		var mid: Vector2 = [Vector2(q.end.x - rad, q.position.y + rad), q.end - Vector2(rad, rad), Vector2(q.position.x + rad, q.end.y - rad), q.position + Vector2(rad, rad)][i]
		if i == 0:
			pts.append(q.position + Vector2(rad, 0))
		for j in 7:
			pts.append(mid + Vector2.from_angle(-PI * 0.5 + (i + j / 6.0) * PI * 0.5) * rad)
	var whole := 0.0
	for i in range(1, pts.size()):
		whole += pts[i].distance_to(pts[i - 1])
	var room := whole * clampf(k, 0.0, 1.0)
	var out := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		var d := pts[i].distance_to(pts[i - 1])
		if d >= room:
			out.append(pts[i - 1].lerp(pts[i], room / maxf(d, 0.01)))
			break
		out.append(pts[i])
		room -= d
	if out.size() > 1 and k > 0.002:
		ci.draw_polyline(out, color, 3.0, true)


## 0 到 1 之间一个固定的乱数
static func _r(i: int, salt := 0) -> float:
	return fposmod(sin(i * 127.1 + salt * 311.7) * 43758.5453, 1.0)


static func art(ci: CanvasItem, key: String, q: Rect2, c: Color, t: float, s: float, a: float) -> void:
	var lit := Color(c, lerpf(0.55, 1.0, s) * a)      # 投进去的那一部分
	var low := Color(c, 0.24 * a)                     # 还没投的
	var w := q.size.x
	var h := q.size.y
	var o := q.position
	match key:
		"crypto":      # 行情图：一根根往左走，投得越多冲得越高
			var n := 8
			var step := w / n
			var at := t * 0.7
			for i in n + 1:
				var id := int(floor(at)) + i
				var x := o.x + (i - fposmod(at, 1.0)) * step
				if x < o.x or x + step * 0.6 > q.end.x:
					continue
				var climb := (float(i) / n) * lerpf(0.12, 0.72, s)
				var mid := h * (0.86 - climb - 0.1 * _r(id))
				var tall := h * (0.04 + 0.09 * _r(id, 1))
				var body := Color(lit if _r(id, 2) < 0.35 + 0.6 * s else low)
				ci.draw_line(Vector2(x + step * 0.3, o.y + mid - tall * 0.8), Vector2(x + step * 0.3, o.y + mid + tall * 1.6), body, 2.0)
				ci.draw_rect(Rect2(x, o.y + mid, step * 0.6, tall), body)
		"fight":      # 拳台：两盏灯来回扫，底下三道围绳
			for i in 2:
				var top := o + Vector2(w * (0.2 + 0.6 * i), 0)
				var to := o + Vector2(w * (0.5 + 0.32 * sin(t * (0.7 + 0.25 * i) + i * 2.4)), h * 0.72)
				var wide := w * 0.2
				ci.draw_polygon(PackedVector2Array([top + Vector2(-3, 0), top + Vector2(3, 0), to + Vector2(wide, 0), to + Vector2(-wide, 0)]),
					PackedColorArray([Color(c, 0.5 * a), Color(c, 0.5 * a), Color(c, lerpf(0.05, 0.22, s) * a), Color(c, lerpf(0.05, 0.22, s) * a)]))
			for i in 3:
				var y := o.y + h * (0.74 + 0.085 * i)
				var rope := PackedVector2Array()
				for j in 13:
					rope.append(Vector2(o.x + w * j / 12.0, y + sin(j / 12.0 * PI) * sin(t * 5.0 + i) * 3.0 * s))
				ci.draw_polyline(rope, lit if s * 3.0 > 2 - i else low, 4.0, true)
			for x in [o.x, q.end.x]:
				ci.draw_line(Vector2(x, o.y + h * 0.7), Vector2(x, q.end.y), lit, 5.0)
		"wreck":      # 船从水底一点点吊上来
			var deep := o.y + h * lerpf(0.84, 0.38, s) + sin(t * 1.1) * 3.0
			var mid := o.x + w * 0.5
			ci.draw_line(Vector2(mid, o.y), Vector2(mid, deep - 34.0), lit, 2.0)
			var tilt := lerpf(0.5, 0.08, s)
			var hull := PackedVector2Array()
			for p in [Vector2(-46, -10), Vector2(46, -10), Vector2(32, 16), Vector2(-34, 16)]:
				hull.append(Vector2(mid, deep) + p.rotated(tilt))
			ci.draw_colored_polygon(hull, lit)
			ci.draw_line(Vector2(mid, deep) + Vector2(-8, -10).rotated(tilt), Vector2(mid, deep) + Vector2(-8, -38).rotated(tilt), lit, 4.0)
			ci.draw_line(Vector2(mid, deep) + Vector2(14, -10).rotated(tilt), Vector2(mid, deep) + Vector2(14, -26).rotated(tilt), lit, 8.0)
			for i in 5:
				var wave := PackedVector2Array()
				for j in 15:
					wave.append(Vector2(o.x + w * j / 14.0, o.y + h * (0.3 + 0.16 * i) + sin(j * 0.9 + t * (1.4 - 0.18 * i) + i) * 4.0))
				ci.draw_polyline(wave, low, 2.0, true)
		"hoard":      # 货箱一层层码起来
			var cell := Vector2(w / 3.0, w / 3.0)
			var rows := int(h / cell.y)
			var full := int(roundf(s * rows * 3))
			for i in rows * 3:
				var box := Rect2(o.x + (i % 3) * cell.x, q.end.y - (i / 3 + 1) * cell.y, cell.x, cell.y).grow(-3.0)
				if i < full:
					ci.draw_rect(box, Color(c, lerpf(0.55, 0.9, _r(i)) * a))
					ci.draw_line(box.position + Vector2(0, box.size.y * 0.5), box.position + Vector2(box.size.x, box.size.y * 0.5), Color(UI.BOARD, a), 2.0)
				else:
					ci.draw_rect(box, Color(c, (0.4 + 0.3 * sin(t * 4.0) if i == full else 0.14) * a), false, 2.0)
		"safe":      # 密码盘：拨一格停一下；开到几成，外圈亮到几成
			var mid := o + Vector2(w * 0.5, h * 0.34)
			var big := w * 0.46
			var turn := 1.1 * lerpf(absf(fposmod(floorf(t), 10.0) - 5.0), absf(fposmod(floorf(t) + 1.0, 10.0) - 5.0), UI.ease_out(fposmod(t, 1.0) * 2.0))      # 正着拨五格，再倒着拨回来
			for i in 24:
				var way := Vector2.from_angle(turn + i / 24.0 * TAU)
				ci.draw_line(mid + way * big * (0.72 if i % 6 == 0 else 0.8), mid + way * big * 0.9, lit, 3.0 if i % 6 == 0 else 1.5, true)
			ci.draw_arc(mid, big, 0.0, TAU, 48, low, 5.0, true)
			if s > 0.01:
				ci.draw_arc(mid, big, -PI * 0.5, -PI * 0.5 + TAU * s, 48, lit, 5.0, true)
			ci.draw_circle(mid, big * 0.42, Color(c, 0.3 * a), true, -1.0, true)
			ci.draw_line(mid, mid + Vector2.from_angle(turn) * big * 0.6, lit, 5.0, true)
			for i in 3:      # 三道锁舌，投够一截缩回一道
				var bolt := Rect2(o.x, o.y + h * (0.68 + 0.11 * i), w, h * 0.06)
				ci.draw_rect(bolt, low, false, 2.0)
				ci.draw_rect(Rect2(bolt.position, Vector2(w * (0.3 if s * 3.0 > i + 0.99 else 1.0), bolt.size.y)).grow(-4.0), lit)
		"scandal":      # 一张张偷拍的照片，闪光灯随处亮一下
			for i in 5:
				var mid := o + Vector2(w * (0.36 + 0.28 * (i % 2)), h * (0.12 + 0.19 * i))
				var tilt := (_r(i, 3) - 0.5) * 0.5
				var shown := s * 5.0 > i + 0.01
				for part in [[Vector2(34, 30), lit if shown else low], [Vector2(28, 19), Color(UI.BOARD, a)]]:
					var sheet := PackedVector2Array()
					for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
						sheet.append(mid + (p * part[0] + Vector2(0, -6 if part[0].x < 30.0 else 0)).rotated(tilt))
					ci.draw_colored_polygon(sheet, part[1])
				if shown:
					ci.draw_circle(mid + Vector2(0, -11).rotated(tilt), 7.0, lit, true, -1.0, true)
			var beat := int(t / 1.3)
			var glow := 1.0 - fposmod(t / 1.3, 1.0) * 5.0
			if glow > 0.0:
				UI.glow(ci, Rect2(o + Vector2(w * _r(beat, 5), h * _r(beat, 6)) - Vector2.ONE * 60.0, Vector2.ONE * 120.0), Color(UI.WHITE, 0.8 * glow * a))
		"bounty":      # 一行行代码往上滚，准星在找漏洞；找到几成亮几成
			var rows := 22
			var tall := h / rows
			for i in rows:
				var id := i + int(t * 3.0)
				var x := o.x + 10.0 * int(_r(id, 1) * 3.0)
				for j in 3:
					var long := w * (0.1 + 0.22 * _r(id * 3 + j, 2))
					if x + long > q.end.x or _r(id, 4) < 0.12:
						break
					ci.draw_rect(Rect2(x, o.y + i * tall + 4.0, long, 5.0), lit if _r(id * 3 + j, 7) < s else low)
					x += long + 6.0
			var aim := o + Vector2(w * (0.5 + 0.34 * sin(t * 0.9)), h * (0.5 + 0.36 * sin(t * 0.61 + 1.0)))
			ci.draw_circle(aim, 21.0, Color(UI.BOARD, 0.7 * a), true, -1.0, true)
			ci.draw_arc(aim, 20.0, 0.0, TAU, 32, Color(c, a), 3.0, true)
			for i in 4:
				var way := Vector2.from_angle(i * PI * 0.5)
				ci.draw_line(aim + way * 11.0, aim + way * 28.0, Color(c, a), 3.0, true)
		"insider":      # 窃听到的声音：投得越多，听得越清楚
			var n := 34
			for i in n:
				var loud := absf(sin(t * 3.1 + i * 0.7) * sin(t * 1.7 + i * 0.23)) * (0.35 + 0.65 * _r(i + int(t * 6.0)))
				var half := w * 0.5 * maxf(0.05, loud * lerpf(0.3, 1.0, s))
				var y := o.y + h * (i + 0.5) / n
				ci.draw_line(Vector2(o.x + w * 0.5 - half, y), Vector2(o.x + w * 0.5 + half, y), lit if i < n * s or s <= 0.0 and i % 3 == 0 else low, 5.0)
		"debris":      # 残片拖着火尾往下掉，底下的雷达一圈圈扫
			for i in 7:
				var fall := fposmod(t * (0.22 + 0.16 * _r(i)) + _r(i, 1), 1.0)
				var head := o + Vector2(w * (0.95 - 0.75 * fall - 0.2 * _r(i, 2)) , h * 0.72 * fall)
				var tail := Vector2(26, -52) * (0.6 + _r(i, 3))
				tail = tail * minf(1.0, minf((q.end.x - head.x) / tail.x, (head.y - o.y) / -tail.y))
				ci.draw_polyline_colors(PackedVector2Array([head, head + tail]), PackedColorArray([Color(c, minf(1.0, (1.0 - fall) * 3.0) * a), Color(c, 0.0)]), 5.0, true)
			var dish := Vector2(o.x + w * 0.5, q.end.y)
			for i in 3:
				ci.draw_arc(dish, w * 0.48 * (i + 1) / 3.0, PI, TAU, 32, lit if s * 3.0 > i + 0.01 else low, 3.0, true)
			ci.draw_line(dish, dish + Vector2.from_angle(PI + PI * (0.5 + 0.5 * sin(t * 1.2))) * w * 0.48, lit, 3.0, true)
		"convoy":      # 押运车沿路开过来，前面一道路障；投得越多，路障越密
			var road := o.y + h * 0.78
			ci.draw_line(Vector2(o.x, road), Vector2(q.end.x, road), low, 3.0)
			for i in 9:      # 路面的虚线往后退
				var x := o.x + fposmod(w * i / 9.0 - t * 60.0, w)
				ci.draw_line(Vector2(x, road + 14.0), Vector2(minf(x + 16.0, q.end.x), road + 14.0), low, 3.0)
			var van := Vector2(o.x + w * (0.08 + 0.03 * sin(t * 1.3)), road - 46.0)
			ci.draw_rect(Rect2(van, Vector2(64, 40)), lit)
			ci.draw_rect(Rect2(van + Vector2(64, 14), Vector2(22, 26)), lit)
			for i in 2:
				ci.draw_circle(van + Vector2(14 + 50 * i, 44), 8.0, Color(UI.BOARD, a))
				ci.draw_arc(van + Vector2(14 + 50 * i, 44), 8.0, 0.0, TAU, 16, lit, 3.0, true)
			var bars := 1 + int(roundf(s * 4.0))
			for i in 5:
				var bx := q.end.x - 18.0 - i * 20.0
				ci.draw_line(Vector2(bx, road), Vector2(bx - 14.0, road - 38.0), lit if i < bars else low, 5.0, true)
		"turf":      # 两边对射：弹道横着飞，投得越多你这边的越密
			var mine := 3 + int(roundf(s * 9.0))
			for i in 16:
				var ours := i < mine
				var go := fposmod(t * (0.9 + 0.7 * _r(i)) + _r(i, 1), 1.0)
				var y := o.y + h * (0.08 + 0.84 * _r(i, 2))
				var x := o.x + w * (go if ours else 1.0 - go)
				var len_ := 22.0 + 20.0 * _r(i, 3)
				var from := clampf(x - (len_ if ours else -len_), o.x, q.end.x)
				ci.draw_line(Vector2(from, y), Vector2(clampf(x, o.x, q.end.x), y), lit if ours else low, 3.0, true)
			for i in 2:      # 两头的掩体
				ci.draw_rect(Rect2(o.x + (0.0 if i == 0 else w - 12.0), o.y + h * 0.3, 12.0, h * 0.4), lit if i == 0 else low)
		"break":      # 一排铁栏，探照灯来回扫；投得越多，撬开的越多
			var n := 9
			var bent := int(roundf(s * 5.0))
			for i in n:
				var x := o.x + w * (i + 0.5) / n
				var open_ := i >= 2 and i < 2 + bent
				ci.draw_line(Vector2(x, o.y), Vector2(x + (10.0 if open_ else 0.0), o.y + h * 0.5), lit if open_ else low, 5.0, true)
				ci.draw_line(Vector2(x + (10.0 if open_ else 0.0), o.y + h * 0.5), Vector2(x, q.end.y), lit if open_ else low, 5.0, true)
			var beam := o.x + w * (0.5 + 0.42 * sin(t * 0.9))
			ci.draw_polygon(PackedVector2Array([Vector2(o.x + w * 0.5 - 3.0, o.y), Vector2(o.x + w * 0.5 + 3.0, o.y), Vector2(beam + w * 0.14, q.end.y), Vector2(beam - w * 0.14, q.end.y)]),
				PackedColorArray([Color(c, 0.45 * a), Color(c, 0.45 * a), Color(c, 0.06 * a), Color(c, 0.06 * a)]))
		"relief":      # 十字往上飘，投得越多飘起来的越多
			var n := 5 + int(roundf(s * 13.0))
			for i in n:
				var rise := fposmod(t * (0.07 + 0.06 * _r(i)) + _r(i, 1), 1.0)
				var mid := o + Vector2(w * (0.12 + 0.76 * _r(i, 2)) + sin(t + i) * 4.0, h * (1.0 - rise))
				var arm := 6.0 + 9.0 * _r(i, 3)
				var shade := Color(c, sin(rise * PI) * lerpf(0.5, 1.0, s) * a)
				ci.draw_rect(Rect2(mid - Vector2(arm, arm * 0.32), Vector2(arm * 2.0, arm * 0.64)), shade)
				ci.draw_rect(Rect2(mid - Vector2(arm * 0.32, arm), Vector2(arm * 0.64, arm * 2.0)), shade)


## 收场。k 从 0 到 1：中了，一圈光线往外射、整个框亮起来；落空，颜色抽掉，框塌下去
static func finish(ci: CanvasItem, r: Rect2, key: String, t: float, won: bool, k: float) -> void:
	var c := hue(key)
	if won:
		var a := 1.0 - clampf((k - 0.7) / 0.3, 0.0, 1.0)
		UI.glow(ci, r.grow(UI.ACT_R * (0.6 + 0.6 * UI.ease_out(k))), Color(c, 0.8 * (1.0 - k)))
		frame(ci, r, key, t, 1.0, 1.0, 1.0, a)
		for i in 20:
			var way := Vector2.from_angle(i / 20.0 * TAU + 0.15)
			var from := r.get_center() + way * lerpf(70.0, 380.0, UI.ease_out(k))
			ci.draw_line(from, from + way * 70.0 * (1.0 - k), Color(c if i % 2 == 0 else UI.WHITE, 1.0 - k), 5.0, true)
		UI.fill(ci, r, Color(UI.WHITE, 0.75 * maxf(0.0, 1.0 - k * 6.0)), UI.R_TILE)
	else:
		var fall := clampf((k - 0.3) / 0.7, 0.0, 1.0)
		var h := r.size.y * (1.0 - UI.ease_out(fall))
		var left := Rect2(r.position.x, r.end.y - h, r.size.x, h)
		if h > UI.R_TILE * 2.0:
			UI.fill(ci, left, UI.BOARD, UI.R_TILE)
			edge(ci, left, Color(UI.ACT.flop, 1.0 - fall), 1.0)
			for i in 3:      # 一道裂纹
				var y := left.position.y + h * (0.25 + 0.25 * i)
				var crack := PackedVector2Array()
				for j in 7:
					crack.append(Vector2(lerpf(r.position.x + 8.0, r.end.x - 8.0, (j + (_r(i * 7 + j) - 0.5) * 0.7 * float(j % 6 != 0)) / 6.0), y + (_r(i * 7 + j, 1) - 0.5) * h * 0.2))
				ci.draw_polyline(crack, Color(UI.ACT.flop, (1.0 - fall) * UI.ease_out(k * 4.0)), 3.0, true)
