extends RefCounted
## 动手的结算。没有回合、没有牌：双方的武力比大小，落在三档里。
## 打之前就算得出来，所以桌上能事先标出会落在哪一档，玩家据此决定要不要再准备。
##
##   crush 压倒：我方 ≥ 对方 × tuning.crush
##   edge  险胜：我方 ≥ 对方
##   loss  落败：其余

const Db = preload("res://data/db.gd")


static func band(ours: int, theirs: int) -> String:
	if ours <= 0:
		return "loss"
	if theirs <= 0 or float(ours) >= float(theirs) * Db.num("crush", 1.5):
		return "crush"
	return "edge" if ours >= theirs else "loss"


## 一队敌人加起来的武力
static func crew_force(crew: Array) -> int:
	var n := 0
	for eid in crew:
		n += int(Db.row("enemies", eid).get("force", 1))
	return n
