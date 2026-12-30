extends Node
## 网上开房：借 Epic（EOS）把两台电脑接起来，直连不通时由它中转。只管开房、找房、离开；桌子怎么同步还是 main.gd 的事。
## 凭证在 eos.json（不进 git，会跟着导出的包走）。没填好就当没有这项功能，菜单照旧用 IP。

signal lost(partner: int)      # 房间自己断了（不是我们要走的）

const PATH := "res://eos.json"
const FIELDS := ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]
const BUCKET := "stackagent:6"      # 同步的写法改了就加一：旧包和新包互相找不到，好过连上以后才出错
const LETTERS := "23456789ABCDEFGHJKMNPQRSTUVWXYZ"      # 去掉了容易看错的 0 O 1 I L
const CODE_LEN := 6

var why := ""       # 上一次没成的原因（一条消息）
var partner := 0


func _ready() -> void:
	HMultiplayer.ended.connect(func(reason: int):
		if reason != HMultiplayer.EndReason.LEFT:
			lost.emit(partner))
	multiplayer.peer_connected.connect(func(id: int): partner = id)


## 自测用：--eosg-transport=enet 时整套流程走本机，不登录、不找房（EOS 把同一台电脑当成同一个人，没法双开）
func practice() -> bool:
	return OS.get_cmdline_user_args().has("--eosg-transport=enet")


func usable() -> bool:
	return practice() or FIELDS.all(func(k): return _creds().get(k, "") != "")


static func _creds() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var out := {}
	if d is Dictionary:
		for k in FIELDS:
			out[k] = str(d.get(k, "")).strip_edges()
	return out


## 像不像房间码：不是就当 IP
static func is_code(text: String) -> bool:
	return clean(text).length() == CODE_LEN and not text.contains(".") and not text.contains(":")


static func clean(text: String) -> String:
	return text.strip_edges().to_upper().replace(" ", "").replace("-", "")


static func new_code() -> String:
	var bytes := Crypto.new().generate_random_bytes(CODE_LEN)
	var out := ""
	for b in bytes:
		out += LETTERS[b % LETTERS.length()]
	return out


## 开一间房，给出房间码；没成给空的
func open(port: int) -> String:
	if not await _login(port):
		return ""
	var code := new_code()
	if await HMultiplayer.host_async({"max_players": 2, "bucket_id": BUCKET, "attributes": {"code": code}}):
		return code
	why = _told("ui.room.fail", HMultiplayer.last_result)
	return ""


func enter(code: String, port: int) -> bool:
	if not await _login(port):
		return false
	var target: Variant = "127.0.0.1:%d" % port
	if not practice():
		var found: Array = await HLobbies.search_by_attribute_async([{"key": EOS.Lobby.SEARCH_BUCKET_ID, "value": BUCKET}, {"key": "code", "value": clean(code)}])
		if found.is_empty():
			why = "@ui.room.none" if HLobbies.last_result == EOS.Result.Success else _told("ui.room.fail", HLobbies.last_result)
			return false
		target = found[0]
	if await HMultiplayer.join_async(target):
		return true
	why = _told("ui.room.fail", HMultiplayer.last_result)
	return false


func leave() -> void:
	partner = 0
	if HMultiplayer.is_active():
		HMultiplayer.leave_async()


func _login(port: int) -> bool:
	if practice():
		HMultiplayer.enet_port = port
		return true
	HMultiplayer.transport = HMultiplayer.Transport.EOS
	if not HPlatform.is_ready():
		var c := HCredentials.new()
		c.product_name = "StackAgent"
		c.product_version = "1.0"
		var d := _creds()
		for k in FIELDS:
			c.set(k, d.get(k, ""))
		HPlatform.flags = EOS.Platform.PlatformFlags.DisableOverlay | EOS.Platform.PlatformFlags.DisableSocialOverlay      # 不用 Epic 的浮层
		if not await HPlatform.setup_eos_async(c):
			why = _told("ui.room.login", HPlatform.last_result)
			return false
	if not HAuth.is_logged_in() and not await HAuth.login_anonymous_async("Player"):      # 匿名：Epic 只看到这台设备，看不到名字
		why = _told("ui.room.login", HAuth.last_result)
		return false
	return true


func _told(key: String, code: int) -> String:
	return "@" + JSON.stringify([key, str(EOS.result_str(code))])
