extends SceneTree
## 合成全部音效，写到 ui/sounds/。声音都是算出来的，没有外来素材。
##   godot --headless --path . -s tools/make_sounds.gd
## 改了某个声音就重跑一遍；同样的脚本每次得到同样的文件。
## 声音什么时候响、多大声在 ui/snd.gd，这里只管它听起来是什么样。
##
## 三种材质，听得出是哪一类事：
##   卡 = 纸和桌面（一阵过滤过的噪声 + 一下低沉的敲击）
##   线 = 图钉和绷紧的弦（金属短响 + 拨弦）
##   消息 = 干净的短音，都取自同一组音（A 小调五声），一起响也不打架。黄色的东西固定是 E 到 A

const RATE := 44100
const OUT := "res://ui/sounds/"

const A1 := 55.0
const E2 := 82.41
const A2 := 110.0
const D3 := 146.83
const E3 := 164.81
const G3 := 196.0
const A3 := 220.0
const D4 := 293.66
const E4 := 329.63
const G4 := 392.0
const A4 := 440.0
const D5 := 587.33
const E5 := 659.26
const A5 := 880.0
const E6 := 1318.5

var rng := RandomNumberGenerator.new()


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_cards()
	_lines()
	_events()
	_buzzes()
	_panels()
	_balls()
	quit()


# ---------------------------------------------------------------- 卡

func _cards() -> void:
	for v in 3:
		var j := 1.0 + (v - 1) * 0.07
		var b := _new("pick", v, 0.13)      # 抓起：纸离开桌面，往上扬
		_noise(b, 0.0, 0.09, 1900.0 * j, 5200.0 * j, 0.9, 0.5, 0.012, 0.022)
		_noise(b, 0.0, 0.012, 5200.0, 5200.0, 0.7, 0.35, 0.0005, 0.003)
		_tone(b, 0.0, 0.07, 190.0 * j, 290.0 * j, 0.25, 0.004, 0.02)
		_save(b, 0.4)

		b = _new("drop", v, 0.16)           # 放下：落在桌上
		_tone(b, 0.0, 0.12, 170.0 * j, 88.0 * j, 0.9, 0.001, 0.03)
		_noise(b, 0.0, 0.05, 1500.0 * j, 900.0, 0.8, 0.7, 0.0005, 0.011)
		_noise(b, 0.016, 0.03, 2600.0 * j, 2600.0, 1.0, 0.18, 0.001, 0.008)
		_save(b, 0.6)

		b = _new("stack", v, 0.16)          # 叠上去：卡碰卡，比落在桌上脆，随后滑齐
		_noise(b, 0.0, 0.03, 3400.0 * j, 2400.0, 1.1, 0.9, 0.0003, 0.006)
		_modes(b, 0.0, 0.08, [[820.0 * j, 0.35, 0.014], [1490.0 * j, 0.22, 0.009], [2350.0 * j, 0.12, 0.006]])
		_tone(b, 0.0, 0.08, 250.0 * j, 160.0 * j, 0.6, 0.0008, 0.018)
		_noise(b, 0.034, 0.04, 3000.0 * j, 4200.0, 1.2, 0.35, 0.002, 0.009)
		_save(b, 0.6)

		b = _new("out", v, 0.15)            # 从别的卡里出来：发牌
		_noise(b, 0.0, 0.1, 1500.0 * j, 4600.0 * j, 1.1, 0.6, 0.03, 0.025)
		_noise(b, 0.074, 0.03, 2600.0 * j, 2000.0, 1.0, 0.55, 0.0005, 0.007)
		_tone(b, 0.074, 0.05, 210.0 * j, 150.0 * j, 0.25, 0.001, 0.013)
		_save(b, 0.42)

		b = _new("in", v, 0.24)             # 收进别的卡：被吸进去，合上
		_noise(b, 0.0, 0.17, 4200.0 * j, 1300.0 * j, 1.2, 0.55, 0.12, 0.018)
		_noise(b, 0.166, 0.03, 1700.0 * j, 1200.0, 0.9, 0.7, 0.0005, 0.007)
		_tone(b, 0.166, 0.06, 185.0 * j, 120.0 * j, 0.55, 0.001, 0.017)
		_save(b, 0.45)

		b = _new("flip", v, 0.3)            # 翻面：合上，再啪地打开
		_noise(b, 0.0, 0.11, 1300.0 * j, 3100.0 * j, 1.0, 0.4, 0.06, 0.02)
		_noise(b, 0.13, 0.05, 3900.0 * j, 2600.0, 0.9, 1.0, 0.0004, 0.009)
		_modes(b, 0.13, 0.1, [[640.0 * j, 0.4, 0.016], [1180.0 * j, 0.25, 0.01]])
		_tone(b, 0.13, 0.08, 230.0 * j, 140.0 * j, 0.45, 0.0008, 0.02)
		_save(b, 0.55)

	for v in 2:
		var b := _new("gone", v, 0.36)      # 没了：进碎纸机
		var n := int(0.3 * RATE)
		var teeth := 62.0 + v * 6.0
		var band := Band.new()
		for i in n:
			var t := float(i) / RATE
			var k := t / 0.3
			band.tune(lerpf(3300.0, 700.0, k), 1.1)
			var bite := pow(0.5 + 0.5 * sin(TAU * t * lerpf(teeth, teeth * 0.6, k)), 3.0)
			b.d[i] += band.run(rng.randf_range(-1, 1)) * bite * (1.0 - k) * minf(1.0, t / 0.008) * 0.9
		_tone(b, 0.0, 0.32, 230.0, 70.0, 0.4, 0.006, 0.09)
		_save(b, 0.5)

	var c := _new("lit", 0, 0.42)           # 变成现在能用的：黄色的两个音
	_bell(c, 0.0, 0.2, E5, 0.5, 0.05)
	_bell(c, 0.075, 0.34, A5, 0.7, 0.09)
	_save(c, 0.38)

	for v in 2:
		c = _new("tick", v, 0.04)           # 卡上某一项变了
		_tone(c, 0.0, 0.03, 1900.0 + v * 260.0, 1500.0, 0.6, 0.0005, 0.005)
		_noise(c, 0.0, 0.01, 4500.0, 4500.0, 0.8, 0.3, 0.0003, 0.002)
		_save(c, 0.25)

	for v in 2:
		c = _new("cash", v, 0.26)           # 现金多了或少了：点钞
		for i in 4:
			_noise(c, i * 0.042, 0.035, 3000.0 + i * 350.0 + v * 200.0, 4800.0, 1.0, 0.6 + i * 0.1, 0.004, 0.008)
		_modes(c, 0.168, 0.08, [[1760.0, 0.25, 0.018], [2637.0, 0.18, 0.014]])
		_save(c, 0.4)


# ---------------------------------------------------------------- 线

func _lines() -> void:
	for v in 2:
		var j := 1.0 + v * 0.05
		var b := _new("yarn", v, 0.2)       # 从图钉上拉出线头
		_modes(b, 0.0, 0.1, [[3150.0 * j, 0.5, 0.016], [4810.0 * j, 0.3, 0.011], [7100.0 * j, 0.15, 0.007]])
		_pluck(b, 0.008, 0.19, D4 * j, 0.45, 0.35, 0.05)
		_save(b, 0.35)

		b = _new("link", v, 0.5)            # 接上了：图钉扎进板子，线绷紧
		_tone(b, 0.0, 0.09, 260.0 * j, 130.0 * j, 0.9, 0.0008, 0.02)
		_noise(b, 0.0, 0.03, 2100.0 * j, 1500.0, 0.9, 0.7, 0.0004, 0.007)
		_modes(b, 0.0, 0.12, [[3300.0 * j, 0.3, 0.02], [5150.0 * j, 0.16, 0.013]])
		_pluck(b, 0.03, 0.46, A3, 0.75, 0.55, 0.16)
		_save(b, 0.55)

		b = _new("cut", v, 0.3)             # 叫停：剪刀合上，线松掉
		_noise(b, 0.0, 0.05, 4200.0, 7200.0, 1.4, 0.5, 0.02, 0.012)
		_noise(b, 0.062, 0.03, 5200.0 * j, 3600.0, 0.8, 1.0, 0.0003, 0.006)
		_modes(b, 0.062, 0.1, [[2650.0 * j, 0.4, 0.017], [4230.0 * j, 0.25, 0.012]])
		_tone(b, 0.066, 0.2, A3 * 1.4, A3 * 0.55, 0.35, 0.001, 0.04)
		_save(b, 0.5)

		b = _new("slack", v, 0.2)           # 这里接不上：线弹回去
		_tone(b, 0.0, 0.17, 210.0 * j, 95.0 * j, 0.7, 0.002, 0.035)
		_noise(b, 0.0, 0.06, 900.0, 500.0, 0.8, 0.5, 0.002, 0.015)
		_save(b, 0.4)

	for v in 3:
		var b := _new("reel", v, 0.03)      # 拉着线走：线轴一格一格地响
		_modes(b, 0.0, 0.028, [[2300.0 + v * 170.0, 0.6, 0.004], [3900.0 + v * 210.0, 0.3, 0.003]])
		_noise(b, 0.0, 0.01, 3000.0, 3000.0, 1.0, 0.35, 0.0003, 0.002)
		_save(b, 0.25)

	var c := _new("catch", 0, 0.12)         # 线头停在能接的地方
	_bell(c, 0.0, 0.12, E5, 0.6, 0.025)
	_noise(c, 0.0, 0.01, 4200.0, 4200.0, 0.9, 0.3, 0.0003, 0.002)
	_save(c, 0.3)

	var up := [D4, G4, A4]
	for v in 3:                             # 查明了：新的关系线拉到两张卡之间
		c = _new("found", v, 0.6)
		_modes(c, 0.0, 0.08, [[3300.0, 0.25, 0.015], [5150.0, 0.12, 0.01]])
		_tone(c, 0.0, 0.06, 240.0, 150.0, 0.4, 0.0008, 0.015)
		_pluck(c, 0.01, 0.55, up[v] * 0.5, 0.6, 0.6, 0.16)
		_pluck(c, 0.085, 0.5, up[v], 0.55, 0.65, 0.15)
		_save(c, 0.48)

	c = _new("answer", 0, 1.1)              # 答案出现了：弦，接黄色的两个音，再高一层
	_pluck(c, 0.0, 0.9, A3, 0.6, 0.6, 0.28)
	_bell(c, 0.1, 0.4, E5, 0.45, 0.09)
	_bell(c, 0.2, 0.5, A5, 0.55, 0.13)
	_bell(c, 0.33, 0.75, E6, 0.4, 0.2)
	_save(c, 0.5)


# ---------------------------------------------------------------- 大事

func _events() -> void:
	var b := _new("good", 0, 0.7)           # 好事落定：学会、建成、升级、认出真身
	_tone(b, 0.0, 0.08, 220.0, 130.0, 0.45, 0.001, 0.02)
	_bell(b, 0.0, 0.5, D4, 0.5, 0.12)
	_bell(b, 0.07, 0.6, A4, 0.55, 0.15)
	_bell(b, 0.14, 0.55, D5, 0.35, 0.14)
	_save(b, 0.45)

	for v in 2:
		b = _new("bad", v, 0.5)             # 挨了一下：受伤、被查封、被带走
		_tone(b, 0.0, 0.4, 118.0 - v * 8.0, 44.0, 1.1, 0.001, 0.1)
		_noise(b, 0.0, 0.14, 700.0, 240.0, 0.7, 0.9, 0.001, 0.035)
		_buzz(b, 0.012, 0.34, [A2, A2 * 1.06], 520.0, 0.4, 0.09)
		_save(b, 0.65)

	b = _new("alert", 0, 0.75)              # 别处出事了：两声短促的警示
	for i in 2:
		_buzz(b, i * 0.17, 0.12, [E4, E4 * 1.006], 1900.0, 0.7, 0.08)
		_tone(b, i * 0.17, 0.1, E3, E3 * 0.98, 0.5, 0.002, 0.05)
	_buzz(b, 0.34, 0.38, [D4, D3 * 1.004], 900.0, 0.4, 0.1)
	_save(b, 0.5)

	b = _new("solved", 0, 1.8)              # 结案：盖章，再往上走
	_noise(b, 0.0, 0.05, 2500.0, 1200.0, 0.8, 0.6, 0.0004, 0.012)
	_tone(b, 0.0, 0.3, 130.0, 52.0, 1.0, 0.001, 0.07)
	_noise(b, 0.0, 0.12, 500.0, 260.0, 0.7, 0.7, 0.001, 0.03)
	var step := 0
	for f in [A3, E4, A4, E5, A5]:
		_bell(b, 0.2 + step * 0.075, 1.45 - step * 0.05, f, 0.5 - step * 0.05, 0.36)
		step += 1
	_save(b, 0.6)

	b = _new("brief", 0, 2.6)               # 新的一章：倒放的涌起，撞上一声低音
	var n := int(0.75 * RATE)
	var band := Band.new()
	for i in n:
		var k := float(i) / n
		band.tune(lerpf(240.0, 2600.0, k * k), 0.8)
		b.d[i] += band.run(rng.randf_range(-1, 1)) * pow(k, 4.0) * 0.55
		b.d[i] += sin(TAU * A2 * i / RATE) * pow(k, 5.0) * 0.4
	_tone(b, 0.75, 1.2, 96.0, 41.0, 1.0, 0.001, 0.22)
	_noise(b, 0.75, 0.2, 900.0, 300.0, 0.7, 0.6, 0.0006, 0.04)
	_buzz(b, 0.75, 1.8, [A1, A1 * 1.007, E2, A2 * 0.996], 420.0, 0.55, 0.5)
	_save(b, 0.62)

	b = _new("pause", 0, 0.2)               # 时间停下
	_bell(b, 0.0, 0.1, A4, 0.6, 0.03)
	_bell(b, 0.07, 0.13, E4, 0.6, 0.035)
	_save(b, 0.32)
	b = _new("resume", 0, 0.2)              # 时间接着走
	_bell(b, 0.0, 0.1, E4, 0.6, 0.03)
	_bell(b, 0.07, 0.13, A4, 0.6, 0.035)
	_save(b, 0.32)


# ---------------------------------------------------------------- 热点

## 十件热点来的时候各有各的一声：前半是这件事自己的动静，后半都是同样三个往上走的短音，一听就知道是热点来了
func _buzzes() -> void:
	var at := 0.42
	for key in ["crypto", "fight", "wreck", "hoard", "safe", "scandal", "bounty", "insider", "debris", "relief", "convoy", "turf", "break"]:
		var b := _new("buzz_" + key, 0, 1.25)
		match key:
			"crypto":      # 报价跳个不停，越跳越高
				for i in 7:
					_tone(b, i * 0.055, 0.045, 620.0 * pow(1.13, i), 620.0 * pow(1.13, i), 0.4, 0.001, 0.014)
			"fight":       # 拳台的铃，连敲两下
				for i in 2:
					_modes(b, i * 0.17, 0.5, [[1190.0, 0.55, 0.1], [1893.0, 0.35, 0.07], [2980.0, 0.22, 0.04]])
					_noise(b, i * 0.17, 0.02, 4200.0, 3000.0, 0.8, 0.5, 0.0004, 0.005)
			"wreck":       # 声呐一声，水泡冒上来
				_tone(b, 0.0, 0.4, 1240.0, 1200.0, 0.6, 0.002, 0.1)
				for i in 5:
					_tone(b, 0.14 + i * 0.05, 0.05, 260.0 + 60.0 * i, 520.0 + 90.0 * i, 0.35, 0.004, 0.018)
			"hoard":       # 货箱一只只落地
				for i in 3:
					_tone(b, i * 0.13, 0.14, 150.0 + 18.0 * i, 74.0, 0.9, 0.001, 0.035)
					_noise(b, i * 0.13, 0.07, 1100.0, 600.0, 0.8, 0.7, 0.0006, 0.018)
			"safe":        # 密码盘咔咔转，锁舌弹开
				for i in 6:
					_modes(b, i * 0.045, 0.03, [[2350.0, 0.4, 0.004], [3900.0, 0.2, 0.003]])
				_modes(b, 0.31, 0.2, [[310.0, 0.7, 0.04], [742.0, 0.4, 0.025]])
				_noise(b, 0.31, 0.04, 1500.0, 900.0, 0.8, 0.7, 0.0004, 0.01)
			"scandal":     # 快门响两下，闪光灯充电
				for i in 2:
					_noise(b, i * 0.16, 0.025, 3800.0, 2600.0, 0.9, 0.9, 0.0004, 0.006)
					_noise(b, i * 0.16 + 0.045, 0.03, 2300.0, 1700.0, 0.9, 0.7, 0.0004, 0.008)
				_tone(b, 0.2, 0.22, 2400.0, 5200.0, 0.12, 0.1, 0.05)
			"bounty":      # 一阵敲键盘
				for i in 8:
					_noise(b, i * 0.045 + rng.randf() * 0.015, 0.02, 2600.0 + 260.0 * (i % 3), 1900.0, 1.2, 0.8, 0.0004, 0.005)
					_modes(b, i * 0.045, 0.02, [[880.0 + 70.0 * (i % 4), 0.25, 0.005]])
			"insider":     # 电话那头的杂音，夹着两声拨号
				_noise(b, 0.0, 0.38, 1500.0, 1900.0, 2.2, 0.55, 0.05, 0.16)
				for i in 2:
					_tone(b, 0.06 + i * 0.15, 0.09, 770.0, 770.0, 0.3, 0.003, 0.06)
					_tone(b, 0.06 + i * 0.15, 0.09, 1336.0, 1336.0, 0.25, 0.003, 0.06)
			"debris":      # 从天上呼啸着掉下来，砸在地上
				_noise(b, 0.0, 0.32, 4200.0, 700.0, 2.0, 0.8, 0.12, 0.12)
				_tone(b, 0.0, 0.32, 1500.0, 260.0, 0.22, 0.05, 0.2)
				_tone(b, 0.31, 0.3, 120.0, 45.0, 1.1, 0.001, 0.07)
			"convoy":      # 引擎低声轰着过来，一声急刹
				_tone(b, 0.0, 0.3, 70.0, 96.0, 1.0, 0.03, 0.08)
				_noise(b, 0.0, 0.3, 420.0, 600.0, 1.4, 0.5, 0.04, 0.08)
				_tone(b, 0.27, 0.14, 1900.0, 1300.0, 0.3, 0.004, 0.05)
			"turf":        # 三声枪响，一声比一声近
				for i in 3:
					_noise(b, i * 0.11, 0.06, 2600.0, 500.0, 1.0, 0.7 + 0.15 * i, 0.0004, 0.02)
					_tone(b, i * 0.11, 0.08, 190.0, 60.0, 0.7 + 0.1 * i, 0.001, 0.03)
			"break":       # 铁门哐的一声，警铃跟着响
				_modes(b, 0.0, 0.3, [[210.0, 0.8, 0.06], [487.0, 0.5, 0.04], [1130.0, 0.25, 0.02]])
				_noise(b, 0.0, 0.05, 1200.0, 700.0, 0.9, 0.8, 0.0004, 0.012)
				for i in 4:
					_tone(b, 0.14 + i * 0.06, 0.05, 1480.0, 1480.0, 0.28, 0.003, 0.02)
			"relief":      # 两下钟声
				_bell(b, 0.0, 0.7, D4, 0.55, 0.2)
				_bell(b, 0.2, 0.6, G4, 0.5, 0.2)
		var step := 0
		for f in [G4, D5, G4 * 2.0]:
			_bell(b, at + step * 0.085, 0.8 - step * 0.09, f, 0.62 - step * 0.06, 0.16)
			step += 1
		_save(b, 0.55)

	var c := _new("buzz_late", 0, 0.5)      # 快收场了：秒针紧走三下
	for i in 3:
		_modes(c, i * 0.13, 0.08, [[1560.0, 0.5, 0.012], [2640.0, 0.25, 0.007]])
		_tone(c, i * 0.13, 0.1, D5, D5, 0.35, 0.002, 0.03)
	_save(c, 0.42)

	c = _new("buzz_won", 0, 1.7)            # 中了：砰的一声，一串音冲上去，尾巴亮晶晶地散开
	_tone(c, 0.0, 0.35, 150.0, 50.0, 1.0, 0.001, 0.08)
	_noise(c, 0.0, 0.2, 900.0, 5200.0, 0.8, 0.6, 0.002, 0.06)
	var n := 0
	for f in [D4, G4, D5, G4 * 2.0, D5 * 2.0]:
		_bell(c, 0.05 + n * 0.06, 1.5 - n * 0.06, f, 0.5 - n * 0.04, 0.34)
		n += 1
	for i in 9:
		_tone(c, 0.45 + i * 0.07, 0.12, [D5, G4 * 2.0, D5 * 2.0][i % 3] * 2.0, [D5, G4 * 2.0, D5 * 2.0][i % 3] * 2.0, 0.13 * (1.0 - i / 10.0), 0.002, 0.035)
	_save(c, 0.62)

	c = _new("buzz_lost", 0, 1.1)           # 落空：音往下滑，框塌下来
	n = 0
	for f in [D4, G3, D3]:
		_tone(c, n * 0.14, 0.4, f, f * 0.94, 0.5, 0.004, 0.09)
		_buzz(c, n * 0.14, 0.3, [f * 0.5, f * 0.503], 700.0, 0.35, 0.08)
		n += 1
	_tone(c, 0.5, 0.5, 96.0, 40.0, 1.0, 0.001, 0.11)
	_noise(c, 0.5, 0.3, 700.0, 220.0, 0.7, 0.8, 0.001, 0.07)
	_save(c, 0.58)


# ---------------------------------------------------------------- 面板和按钮

func _panels() -> void:
	var b := _new("hover", 0, 0.025)
	_tone(b, 0.0, 0.02, 2700.0, 3100.0, 0.5, 0.001, 0.004)
	_save(b, 0.12)
	b = _new("press", 0, 0.07)
	_noise(b, 0.0, 0.012, 3200.0, 2600.0, 0.9, 0.8, 0.0003, 0.003)
	_modes(b, 0.0, 0.06, [[1050.0, 0.5, 0.009], [1730.0, 0.25, 0.006]])
	_tone(b, 0.0, 0.05, 320.0, 200.0, 0.4, 0.0008, 0.011)
	_save(b, 0.4)
	b = _new("open", 0, 0.2)                # 面板从左边线拉开
	_noise(b, 0.0, 0.14, 700.0, 3600.0, 1.3, 0.5, 0.05, 0.03)
	_modes(b, 0.12, 0.06, [[1240.0, 0.35, 0.009], [2210.0, 0.2, 0.006]])
	_save(b, 0.32)
	b = _new("close", 0, 0.13)
	_noise(b, 0.0, 0.08, 3000.0, 700.0, 1.3, 0.5, 0.012, 0.022)
	_tone(b, 0.055, 0.05, 230.0, 150.0, 0.4, 0.001, 0.012)
	_save(b, 0.3)
	b = _new("select", 0, 0.1)              # 框选圈到了东西
	for i in 2:
		_modes(b, i * 0.04, 0.05, [[1500.0 + i * 500.0, 0.5, 0.008], [2900.0 + i * 700.0, 0.2, 0.005]])
	_save(b, 0.3)


# ---------------------------------------------------------------- 弹球

func _balls() -> void:
	for v in 3:
		var j := 1.0 + (v - 1) * 0.06
		var b := _new("ball", v, 0.14)      # 撞上东西
		_modes(b, 0.0, 0.13, [[1650.0 * j, 0.6, 0.02], [2870.0 * j, 0.35, 0.013], [4420.0 * j, 0.2, 0.008], [540.0 * j, 0.5, 0.018]])
		_noise(b, 0.0, 0.008, 3600.0, 3600.0, 0.8, 0.5, 0.0002, 0.0015)
		_save(b, 0.5)
	var c := _new("launch", 0, 0.24)        # 弹出去
	_tone(c, 0.0, 0.2, 150.0, 420.0, 0.7, 0.002, 0.045)
	_noise(c, 0.0, 0.12, 900.0, 3000.0, 1.0, 0.45, 0.006, 0.03)
	_modes(c, 0.0, 0.05, [[1200.0, 0.3, 0.008]])
	_save(c, 0.45)


# ---------------------------------------------------------------- 合成用的零件

class Buf:
	var name := ""
	var d := PackedFloat32Array()


## 带通滤波（RBJ biquad）
class Band:
	var b0 := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0

	func tune(f: float, q: float) -> void:
		var w := TAU * minf(f, 18000.0) / RATE
		var al := sin(w) / (2.0 * q)
		var a0 := 1.0 + al
		b0 = al / a0
		a1 = -2.0 * cos(w) / a0
		a2 = (1.0 - al) / a0

	func run(x: float) -> float:
		var y := b0 * x - b0 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		return y


func _new(name_: String, v: int, sec: float) -> Buf:
	rng.seed = hash(name_) + v      # 每个声音自己的随机数：改一个不影响别的
	var b := Buf.new()
	b.name = "%s_%d" % [name_, v]
	b.d.resize(int(sec * RATE))
	return b


## 包络：att 秒升到顶，然后按 dec 秒衰减到 1/e
func _env(t: float, att: float, dec: float) -> float:
	return t / att if t < att else exp(-(t - att) / dec)


## 每一层自己的收尾：还没衰减完就到头的，渐隐掉，不能硬切
func _tail(i: int, n: int, sec := 0.01) -> float:
	return minf(1.0, (n - i) / (sec * RATE))


func _span(b: Buf, at: float, sec: float) -> Array:
	var from := int(at * RATE)
	return [from, mini(int(sec * RATE), b.d.size() - from)]


func _noise(b: Buf, at: float, sec: float, f0: float, f1: float, q: float, amp: float, att: float, dec: float) -> void:
	var s := _span(b, at, sec)
	var band := Band.new()
	for i in s[1]:
		var t := float(i) / RATE
		if i % 16 == 0:
			band.tune(f0 * pow(f1 / f0, t / sec), q)
		b.d[s[0] + i] += band.run(rng.randf_range(-1, 1)) * _env(t, att, dec) * _tail(i, s[1]) * amp * 1.8


func _tone(b: Buf, at: float, sec: float, f0: float, f1: float, amp: float, att: float, dec: float) -> void:
	var s := _span(b, at, sec)
	var ph := 0.0
	for i in s[1]:
		var t := float(i) / RATE
		ph += TAU * f0 * pow(f1 / f0, minf(1.0, t / sec)) / RATE
		b.d[s[0] + i] += sin(ph) * _env(t, att, dec) * _tail(i, s[1]) * amp


## 一敲就响、各自衰减的几个频率：木头、金属、塑料。[频率, 音量, 衰减]
func _modes(b: Buf, at: float, sec: float, list: Array) -> void:
	for m in list:
		_tone(b, at, sec, m[0], m[0], m[1], 0.0004, m[2])


## 干净的短音：基音加一点点二、三次泛音，泛音先消失
func _bell(b: Buf, at: float, sec: float, f: float, amp: float, dec: float) -> void:
	_tone(b, at, sec, f, f, amp, 0.003, dec)
	_tone(b, at, sec, f * 2.0, f * 2.0, amp * 0.22, 0.002, dec * 0.45)
	_tone(b, at, sec, f * 3.0, f * 3.0, amp * 0.08, 0.002, dec * 0.25)


## 拨弦（Karplus-Strong）。bright 越大越亮，dec 是衰减
func _pluck(b: Buf, at: float, sec: float, f: float, amp: float, bright: float, dec: float) -> void:
	var s := _span(b, at, sec)
	var size := RATE / f - 0.5
	var n := int(size)
	var frac := size - n
	var ring := PackedFloat32Array()
	ring.resize(n + 1)
	var last := 0.0
	for i in n + 1:
		last = lerpf(last, rng.randf_range(-1, 1), bright)
		ring[i] = last
	var loss := exp(-1.0 / (f * dec * 2.2))
	var p := 0
	for i in s[1]:
		var a := ring[p]
		var c := ring[(p + 1) % (n + 1)]
		var e := ring[(p + 2) % (n + 1)]
		var out := lerpf(c, a, frac)
		ring[p] = (out * 0.5 + lerpf(e, c, frac) * 0.5) * loss
		p = (p + 1) % (n + 1)
		b.d[s[0] + i] += out * amp * minf(1.0, i / 40.0) * _tail(i, s[1], 0.12)


## 几条锯齿波叠在一起，过一个低通：警示和压迫感
func _buzz(b: Buf, at: float, sec: float, freqs: Array, cut: float, amp: float, dec: float) -> void:
	var s := _span(b, at, sec)
	var lp := 0.0
	var lp2 := 0.0
	var k := 1.0 - exp(-TAU * cut / RATE)
	for i in s[1]:
		var t := float(i) / RATE
		var x := 0.0
		for f in freqs:
			x += fposmod(t * f, 1.0) * 2.0 - 1.0
		lp += (x / freqs.size() - lp) * k
		lp2 += (lp - lp2) * k
		b.d[s[0] + i] += lp2 * _env(t, 0.006, dec) * _tail(i, s[1]) * amp * 2.0


## 去掉听不见的低频、压到 peak、头尾渐隐（不然会有“啪”的一声），写成 16 位单声道
func _save(b: Buf, peak: float) -> void:
	var n := b.d.size()
	var x1 := 0.0
	var y := 0.0
	var top := 0.0
	for i in n:
		y = 0.9957 * (y + b.d[i] - x1)      # 30 Hz 高通
		x1 = b.d[i]
		b.d[i] = tanh(y * 1.1)
		top = maxf(top, absf(b.d[i]))
	var fade := mini(int(0.008 * RATE), n / 4)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		var edge := minf(minf(1.0, i / 12.0), minf(1.0, float(n - 1 - i) / fade))
		bytes.encode_s16(i * 2, roundi(b.d[i] / top * peak * edge * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	var err := w.save_to_wav(OUT + b.name + ".wav")
	print("%-10s %.2f s  %s" % [b.name, float(n) / RATE, "ok" if err == OK else "FAIL %d" % err])
