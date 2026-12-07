class_name SignalingPeerJS
extends RefCounted
## Client for the PeerJS signaling protocol (WebSocket, JSON). Used only to exchange the two endpoints (ip:port) for
## hole punching; the free public PeerJS cloud server (wss://0.peerjs.com/peerjs) relays our OFFER / ANSWER messages
## by peer id. No game data goes through it. Server -> client: OPEN, ID-TAKEN, ERROR, EXPIRE(src), and relayed
## messages with "src". Client -> server: {"type","dst","payload"} and HEARTBEAT every 5 s.

signal opened
signal id_taken
signal message(type: String, src: String, payload: Dictionary)
signal closed(reason: String)

var my_id: String = ""
var is_open: bool = false

var _ws: WebSocketPeer = null
var _hb: float = 0.0
var _was_connected: bool = false
var _dead: bool = false


func connect_to(url: String, key: String, id: String) -> int:
	my_id = id
	is_open = false
	_dead = false
	_was_connected = false
	_ws = WebSocketPeer.new()
	var token = "%x%x" % [randi(), randi()]
	var full = "%s?key=%s&id=%s&token=%s" % [url, key, id, token]
	return _ws.connect_to_url(full)


func close() -> void:
	if _ws != null:
		_ws.close()
	_dead = true
	is_open = false


func send_msg(type: String, dst: String, payload: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify({"type": type, "dst": dst, "payload": payload}))


func poll(delta: float) -> void:
	if _ws == null or _dead:
		return
	_ws.poll()
	var st = _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		_was_connected = true
		_hb -= delta
		if _hb <= 0.0:
			_hb = 5.0
			_ws.send_text('{"type":"HEARTBEAT"}')
		while _ws.get_available_packet_count() > 0:
			_handle(_ws.get_packet().get_string_from_utf8())
	elif st == WebSocketPeer.STATE_CLOSED:
		_dead = true
		is_open = false
		closed.emit("信令连接已断开" if _was_connected else "无法连接信令服务器")


func _handle(text: String) -> void:
	var d = JSON.parse_string(text)
	if typeof(d) != TYPE_DICTIONARY:
		return
	var t = str(d.get("type", ""))
	match t:
		"OPEN":
			is_open = true
			opened.emit()
		"ID-TAKEN":
			id_taken.emit()
		"ERROR", "INVALID-KEY":
			closed.emit("信令服务器返回错误")
		_:
			var p = d.get("payload", {})
			message.emit(t, str(d.get("src", "")), p if typeof(p) == TYPE_DICTIONARY else {})
