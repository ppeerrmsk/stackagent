extends RefCounted
## 像人的手：机器人想好一步以后，这一步在现实里要花多久。只算时间，不改机器人怎么想、不碰规则。
## 通关测试用 --human=哪一种 打开（tests/test_playthrough.gd）。
##
## 一步 = 先看（读新出现的卡、想、偶尔走神），再动手（每拖一次卡、每拉一根线都花时间）。
## 机器人是在看完以后才决定的，所以桌上出了事，人要过一会儿才有反应。
## 暂停是一下一下的：停下来，做一两步，再放开。停着的时候游戏里的钟不走。来了人、进了新的一段、快清查了钱不够，更容易停。
## 忘事（forget）：想好了却没做，白花了想的时间。
##
## 三版是这样改过来的：
##   第一版 一步做完再等，等的时间按固定比例打折当作暂停。
##   第二版 改成先看后动，反应有了延迟。
##   第三版 暂停改成一下一下的，次数和比例都对着真人日志（33 分钟停了 75 次）。
##   第五版 会犯错：拖歪、挑的不是最省的一摞、一步里漏掉一类事、来了人过一会儿才发现（数在 KINDS，错在 bot.gd 里犯）。
##   第四版 没事可做就放开暂停；停着摆好一步以后放开看一眼。前一版停着时钟完全不走，机器人看不到进度，
##          把刚叠上去的人又叫回来，来回打转，测出来比不暂停的还差，是测试自己的毛病。
##
## 校准用的是作者 2026-12-29 那一把的日志：现实 33 分钟里游戏走了 14 分钟（57% 的时间暂停着），
## 一个人 426 次拖卡和拉线，平均每 5 秒现实时间一次。steady 对着这个数调。

## drag 拖一次卡几秒；link 拉一根线几秒；think 想一步几秒；read 读一张新卡几秒（一步最多读 read_max 秒）；
## scan 没事可做时扫一眼桌面几秒；lapse 每一步走神的概率，一走 lapse_for 秒；forget 忘事的概率；
## 犯的错（机器人照着这几个数出错，见 tests/bot.gd 的 err）：slip 拖歪的概率；wrong 凑一摞时不挑最省的概率；
## miss 一步里漏掉一类事的概率；notice 来了人平均过几秒才发现
## stop 平时每一步停下来的概率；alert 出了事（来人、新的一段、快清查了钱不够）停下来的概率；stay 一次停着做几步（平均）
const KINDS := {
	"expert": {"drag": 0.8, "link": 1.0, "think": 1.5, "read": 1.0, "read_max": 6.0, "scan": 2.0, "lapse": 0.02, "lapse_for": 8.0, "forget": 0.0, "slip": 0.01, "wrong": 0.03, "miss": 0.02, "notice": 3.0, "stop": 0.5, "alert": 0.9, "stay": 1.4},       # 熟手，会暂停
	"steady": {"drag": 1.2, "link": 1.5, "think": 3.0, "read": 2.0, "read_max": 12.0, "scan": 3.0, "lapse": 0.05, "lapse_for": 12.0, "forget": 0.03, "slip": 0.03, "wrong": 0.10, "miss": 0.06, "notice": 8.0, "stop": 0.5, "alert": 0.9, "stay": 1.4},    # 一般玩家，会暂停（照作者那一把调）
	"casual": {"drag": 1.2, "link": 1.5, "think": 3.0, "read": 2.0, "read_max": 12.0, "scan": 3.0, "lapse": 0.05, "lapse_for": 12.0, "forget": 0.03, "slip": 0.03, "wrong": 0.10, "miss": 0.06, "notice": 8.0, "stop": 0.0, "alert": 0.0, "stay": 0.0},    # 一般玩家，从不暂停
	"novice": {"drag": 1.8, "link": 2.2, "think": 6.0, "read": 4.0, "read_max": 20.0, "scan": 5.0, "lapse": 0.10, "lapse_for": 20.0, "forget": 0.08, "slip": 0.08, "wrong": 0.25, "miss": 0.15, "notice": 20.0, "stop": 0.05, "alert": 0.3, "stay": 1.0},   # 新手：慢，常走神，很少暂停
}

const BLINK := 0.25      # 停着做完一步，放开看一眼的那一下（秒）

var k: Dictionary
var rng := RandomNumberGenerator.new()
var seen := {}          # 读过的卡
var said := {}          # 上一步以前机器人发过的意图
var real := 0.0         # 现实里一共过了几秒
var game := 0.0         # 其中游戏里走了几秒
var acts := 0           # 拖卡和拉线一共几次
var forgot := 0
var lapses := 0
var pauses := 0         # 停了几次
var held := 0           # 这一次暂停还要停着做几步
var bored := false      # 上一步没找到事做
var warned := false     # 快清查了钱不够：已经为这事停过一次
var stage_seen := -99
var hunts_seen := 0


const ERRS := ["slip", "wrong", "miss", "notice"]


func _init(kind: String, seed_value: int) -> void:
	k = KINDS[kind]
	rng.seed = hash([kind, seed_value])


## 把这种玩家会犯的错交给机器人。scale = 乘几倍（0 = 不犯错）；only = 只留哪一种（"" = 都留）
func arm(bot, scale := 1.0, only := "") -> void:
	bot.rng.seed = hash([rng.seed, "err"])
	for e in ERRS:
		bot.err[e] = float(k[e]) * scale if only == "" or only == e else 0.0


## 这一步要不要忘掉（想好了没做）
func forgets() -> bool:
	if rng.randf() < float(k.forget):
		forgot += 1
		return true
	return false


## 动手以前：看桌面、读新卡、想。返回游戏里的钟先走几秒，机器人才决定这一步
func before(st, bot) -> float:
	var short: bool = st.pay_left >= 0.0 and st.pay_left < 30.0 and st.purse().size() < st.upkeep()
	var alarm: bool = st.hunts.size() > hunts_seen or st.stage != stage_seen or (short and not warned)      # 每件事只吓一跳：一直停着等不来钱
	warned = short
	hunts_seen = st.hunts.size()
	if held > 0:
		held -= 1
	elif not alarm and bored:      # 上一步没找到事做：放着让它走，不停
		held = -1
	elif rng.randf() < float(k.alert if alarm else k.stop):
		pauses += 1
		held = maxi(0, roundi(-log(maxf(0.0001, rng.randf())) * float(k.stay)))      # 这一步停着，后面再停着做几步
	else:
		held = -1      # 这一步没停
	var t := float(k.think) * _vary()
	var fresh := 0
	for c in st.cards:      # 桌上新出现的、看得见的卡：都要读一眼
		if not seen.has(c):
			seen[c] = true
			if not st._hidden(c):
				fresh += 1
	t += minf(float(k.read_max), fresh * float(k.read))
	if st.stage != stage_seen:      # 进了新的一段：左栏那几行字读一遍
		stage_seen = st.stage
		t += float(k.read) * 4.0
	if rng.randf() < float(k.lapse):
		lapses += 1
		t += float(k.lapse_for) * _vary()
	said = bot.said.duplicate()
	return _pass(t)


## 动完手：拖卡、拉线花的时间。did = 做了什么（"" = 没事可做或者忘了）
func after(bot, did: String) -> float:
	var drags := int(bot.said.get("drop", 0)) - int(said.get("drop", 0))
	var links := int(bot.said.get("link", 0)) + int(bot.said.get("unlink", 0)) - int(said.get("link", 0)) - int(said.get("unlink", 0))
	acts += drags + links
	var t := drags * float(k.drag) * _vary() + links * float(k.link) * _vary()
	bored = did == ""
	if bored:      # 没找到事做：放开暂停，多扫一眼，等桌上有动静
		held = -1
		t += float(k.scan) * _vary()
	var out := _pass(t)
	if did != "" and out < BLINK:      # 停着摆好了一步：放开看一眼它动起来没有。不然机器人看不到进度，会把刚叠上去的人又叫回来
		game += BLINK - out
		out = BLINK
	if held == -1:
		held = 0
	return out


## 现实里过了 t 秒；停着的时候游戏里的钟不走
func _pass(t: float) -> float:
	real += t
	if held >= 0:
		return 0.0
	game += t
	return t


## 每次不一样长：多数时候差不多，偶尔慢很多
func _vary() -> float:
	return clampf(exp(rng.randfn(0.0, 0.5)), 0.4, 4.0)


func report() -> String:
	return "现实 %.0f 分钟，游戏里 %.0f 分钟（暂停着 %d%%，停了 %d 次）　拖卡和拉线 %d 次，每次隔 %.1f 秒现实时间　忘事 %d 次　走神 %d 次" % [
		real / 60.0, game / 60.0, roundi(100.0 * (1.0 - game / maxf(1.0, real))), pauses, acts, real / maxf(1.0, acts), forgot, lapses]
