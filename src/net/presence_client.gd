class_name PresenceClient
extends Node
## Friends + real-time presence and invites over the relay server's presence channel (tools/relay/server.js `p_*`
## messages; needs room.relay_url). Sends only: friend code, a random per-install token (hashed on the server; it binds
## the code to this install), display name, status (menu / party / game), current room code, the friend-code list.
## The server only reveals a status to MUTUAL friends and only forwards invites between mutual friends.
## Without a relay everything stays local (FriendStore) and `available()` is false: the UI then offers copy-to-clipboard.
## In the scene tree it polls itself; tests may call poll() directly.

signal changed                                    ## friend list / statuses / connection changed
signal request_received(fc: String, nm: String)   ## someone wants to be friends
signal invite_received(inv: Dictionary)           ## {"from", "name", "code", "pass"}
signal notice(text: String)                       ## short UI feedback (toast)

const STATUS_NAMES := {"menu": "大厅", "party": "组队", "game": "对战", "off": "离线"}

var store: FriendStore
var display_name: String = "玩家"
var online: bool = false
var status: String = "menu"
var room_code: String = ""
var last_error: String = ""

var _ws: WebSocketPeer = null
var _url: String = ""
var _statuses: Dictionary = {}    ## fc -> {"on", "st", "name", "room"}
var _retry_t: float = -1.0
var _backoff: float = 2.0
var _ping_t: float = 0.0
var _stopped: bool = true
var _connect_t: float = 0.0


const NODE_NAME := "Presence"


func _init(p_store: FriendStore = null) -> void:
	store = p_store if p_store != null else FriendStore.new()


## The game-wide instance (/root/Presence, user://friends.json), created on first use. Call start() to go online.
static func shared(tree: SceneTree) -> PresenceClient:
	var n = tree.root.get_node_or_null(NODE_NAME)
	if n == null:
		n = PresenceClient.new()
		n.name = NODE_NAME
		if tree.root.is_node_ready():
			tree.root.add_child.call_deferred(n)
		else:
			tree.root.add_child(n)
	return n


## True while start() has been called and stop() has not.
func started() -> bool:
	return not _stopped


## Text for a status dict (大厅 / 组队 / 对战 / 离线).
static func status_text(s: Dictionary) -> String:
	if not bool(s.get("on", false)):
		return "离线"
	return str(STATUS_NAMES.get(str(s.get("st", "menu")), "在线"))


static func relay_url() -> String:
	return str(NetConfig.room("relay_url", "")).strip_edges()


## True when a relay is configured (real-time presence possible).
func available() -> bool:
	return relay_url() != ""


func start() -> void:
	_stopped = false
	if not available():
		return
	_open()


func stop() -> void:
	_stopped = true
	if _ws != null:
		_ws.close()
	_ws = null
	online = false


func _open() -> void:
	_url = relay_url()
	_ws = WebSocketPeer.new()
	_ws.heartbeat_interval = 15.0
	_connect_t = 0.0
	if _ws.connect_to_url(_url) != OK:
		_ws = null
		_schedule_retry("无法连接中继服务器")


func _schedule_retry(why: String) -> void:
	last_error = why
	var was = online
	online = false
	_retry_t = _backoff
	_backoff = minf(_backoff * 2.0, 30.0)
	if was:
		changed.emit()


func _process(delta: float) -> void:
	poll(delta)


func poll(delta: float) -> void:
	if _stopped:
		return
	if _ws == null:
		if _retry_t > 0.0:
			_retry_t -= delta
			if _retry_t <= 0.0 and available():
				_open()
		return
	_ws.poll()
	var st = _ws.get_ready_state()
	if st == WebSocketPeer.STATE_CONNECTING:
		_connect_t += delta
		if _connect_t > 8.0:
			_ws.close()
			_ws = null
			_schedule_retry("连接中继服务器超时")
		return
	if st == WebSocketPeer.STATE_CLOSED:
		_ws = null
		_schedule_retry("与中继服务器的连接断开")
		return
	if st != WebSocketPeer.STATE_OPEN:
		return
	while _ws != null and _ws.get_available_packet_count() > 0:
		var m = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
		if typeof(m) == TYPE_DICTIONARY:
			_on_msg(m)
	_ping_t -= delta
	if _ping_t <= 0.0 and _ws != null:
		_ping_t = 20.0
		_send({"t": "ping", "ts": Time.get_ticks_msec()})


func _send(o: Dictionary) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	_ws.send_text(JSON.stringify(o))
	return true


func _hello() -> void:
	_send({"t": "p_hello", "fc": store.my_code, "tok": store.token, "name": display_name, "st": status, "room": room_code, "friends": store.friend_codes()})
	for r in store.req_out:          # re-send pending requests (the server queues them for offline users)
		_send({"t": "p_req", "to": str(r["fc"])})


func _on_msg(m: Dictionary) -> void:
	var t = str(m.get("t", ""))
	var from = str(m.get("from", ""))
	var nm = str(m.get("name", "")).substr(0, 16)
	match t:
		"welcome":
			_hello()
		"p_ok":
			online = true
			_backoff = 2.0
			last_error = ""
			changed.emit()
		"p_replaced":
			last_error = "同一个好友码在另一处登录了"
			stop()
			changed.emit()
		"p_st":
			var fc = str(m.get("fc", ""))
			_statuses[fc] = {"on": bool(m.get("on", false)), "st": str(m.get("st", "off")), "name": nm, "room": str(m.get("room", ""))}
			if nm != "":
				store.set_friend_name(fc, nm)
			changed.emit()
		"p_req":
			if not FriendStore.valid_code(from):
				return
			if store.is_friend(from):
				_send({"t": "p_acc", "to": from})
			elif store.has_request_out(from):        # both added each other: done
				store.add_friend(from, nm)
				_sync_friends()
				_send({"t": "p_acc", "to": from})
			else:
				store.add_request_in(from, nm)
				request_received.emit(from, nm)
			changed.emit()
		"p_acc":
			if FriendStore.valid_code(from) and (store.has_request_out(from) or store.is_friend(from)):
				store.add_friend(from, nm)
				_sync_friends()
				notice.emit("%s 已同意加你为好友" % (nm if nm != "" else from))
				changed.emit()
		"p_dec":
			if store.has_request_out(from):
				store.remove_friend(from)
				notice.emit("%s 拒绝了好友申请" % (nm if nm != "" else from))
				changed.emit()
		"p_rm":
			if store.is_friend(from) or store.has_request_in(from):
				store.remove_friend(from)
				_statuses.erase(from)
				_sync_friends()
				changed.emit()
		"p_inv":
			if store.is_friend(from) and str(m.get("code", "")) != "":
				invite_received.emit({"from": from, "name": nm if nm != "" else store.friend_name(from), "code": str(m["code"]), "pass": str(m.get("pass", ""))})
		"p_inv_r":
			if not bool(m.get("ok", false)):
				notice.emit("%s 拒绝了邀请" % (nm if nm != "" else from))
		"err":
			var e = str(m.get("e", ""))
			match e:
				"offline": notice.emit("好友不在线")
				"not_friends": notice.emit("对方还不是你的好友（需要双方确认）")
				"fc_taken": last_error = "好友码冲突（已被另一台设备占用）"
				_: last_error = e
			changed.emit()


func _sync_friends() -> void:
	_send({"t": "p_friends", "friends": store.friend_codes()})


# ------------------------------------------------------------------------------------------------ public API

## Sends a friend request (or stores it locally when there is no relay). Returns "" or an error text.
func add_friend(raw: String) -> String:
	var fc = FriendStore.normalize(raw)
	if not FriendStore.valid_code(fc):
		return "好友码是 6 位字母和数字"
	if fc == store.my_code:
		return "这是你自己的好友码"
	if store.is_friend(fc):
		return "已经是好友了"
	if store.has_request_in(fc):
		accept(fc)
		return ""
	store.add_request_out(fc)
	_send({"t": "p_req", "to": fc})
	changed.emit()
	return ""


func accept(fc: String) -> void:
	var nm = store.request_name(fc)
	store.add_friend(fc, nm)
	_sync_friends()
	_send({"t": "p_acc", "to": fc})
	changed.emit()


func decline(fc: String) -> void:
	store.drop_request_in(fc)
	_send({"t": "p_dec", "to": fc})
	changed.emit()


func remove_friend(fc: String) -> void:
	store.remove_friend(fc)
	_statuses.erase(fc)
	_sync_friends()
	_send({"t": "p_rm", "to": fc})
	changed.emit()


## Invites a friend into room `code` (needs relay + mutual friendship + friend online).
func invite(fc: String, code: String, p_pass: String = "") -> bool:
	return _send({"t": "p_inv", "to": fc, "code": code, "pass": p_pass})


func reply_invite(fc: String, accepted: bool) -> void:
	_send({"t": "p_inv_r", "to": fc, "ok": accepted})


## Updates my status: "menu" (大厅) / "party" (组队, in an online room) / "game" (对战).
func set_status(st: String, p_room: String = "") -> void:
	if st == status and p_room == room_code:
		return
	status = st
	room_code = p_room
	_send({"t": "p_set", "st": st, "room": p_room, "name": display_name})


func set_display_name(nm: String) -> void:
	if nm == display_name:
		return
	display_name = nm
	_send({"t": "p_set", "st": status, "room": room_code, "name": nm})


func status_of(fc: String) -> Dictionary:
	return _statuses.get(fc, {"on": false, "st": "off"})
