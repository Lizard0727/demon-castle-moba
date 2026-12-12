class_name RelayPeer
extends MultiplayerPeerExtension
## MultiplayerPeer that tunnels Godot's multiplayer packets through the relay server (tools/relay/server.js) over one
## WebSocket (TCP/TLS, so it passes symmetric NAT, CGNAT, mobile data and UDP-blocking firewalls; wss:// on 443).
## To SceneMultiplayer it looks exactly like the ENet path: host id 1, clients get server-assigned ids, peer_connected /
## peer_disconnected fire as people join / leave, so NetSession / NetHost / ClientArena run unchanged.
## The same socket also carries the hole-punching address exchange ("sig"), so a joining client opens it at t=0, uses
## it for signaling and, if direct UDP fails, upgrades to relaying in one round trip (join_room on the open socket).
## Host side it is wrapped in HybridPeer together with the ENet server. Wire format: docs/netplay.md "Relay protocol".

signal opened                                  ## socket open and the server said welcome
signal hosted(code: String)                    ## host: room registered (also after reclaiming it)
signal joined_room(id: int)                    ## client: joined as relay member
signal failed(reason: String, err_code: String)  ## any fatal problem (err_code: net, no_room, bad_pass, full, code_taken, closed, kicked, timeout ...)
signal sig_received(from, d: Dictionary)       ## host: from = connection id (int); client: from = "host"
signal sig_error(err_code: String)             ## client: signaling target room does not exist on the relay
signal host_lost                               ## client: host's relay socket dropped (server keeps the room for a grace period)
signal host_back

const CTRL_CH := 255
const HEADER := 7

var url: String = ""
var role: String = ""                ## "" (signaling only) | "host" | "client"
var code: String = ""
var my_id: int = 0
var is_open: bool = false
var relay_rtt_ms: int = -1           ## round trip to the relay server
var dropped: int = 0

var _ws: WebSocketPeer = null
var _status: int = MultiplayerPeer.CONNECTION_DISCONNECTED
var _peers: Dictionary = {}          ## id -> {"rtt": int}
var _inq: Array = []                 ## [from, channel, mode, bytes]
var _target: int = 0
var _mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel: int = 0
var _pass: String = ""
var _hk: String = ""
var _ping_t: float = 0.0
var _ctrl_t: float = 0.0
var _last_tick: int = 0
var _reconnect_until: int = 0        ## host: msec deadline for reclaiming the room after a socket drop
var _reconnect_next: int = 0
var _want_host: bool = false
var _closed_by_us: bool = false
var _connect_started: int = 0
var _connect_timeout_ms: int = 8000
var _was_open: bool = false


## Opens the WebSocket (asynchronous: opened / failed).
func open(p_url: String, timeout_s: float = 8.0) -> Error:
	url = p_url
	_connect_timeout_ms = int(timeout_s * 1000.0)
	return _open_socket()


func _open_socket() -> Error:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 4 << 20
	_ws.outbound_buffer_size = 4 << 20
	_ws.max_queued_packets = 8192
	_ws.heartbeat_interval = 10.0
	is_open = false
	_was_open = false
	_closed_by_us = false
	_connect_started = Time.get_ticks_msec()
	_last_tick = _connect_started
	var err = _ws.connect_to_url(url)
	if err != OK:
		_ws = null
	return err


func is_connecting() -> bool:
	return _ws != null and not is_open


## Host: registers room `p_code` (code chosen by the host so it matches the PeerJS id). hk lets us reclaim it after a drop.
func host_room(p_code: String, p_pass: String = "", max_peers: int = 10) -> void:
	role = "host"
	code = p_code
	_pass = p_pass
	_want_host = true
	if _hk == "":
		_hk = "%08x%08x%08x" % [randi(), randi(), randi()]
	my_id = 1
	_peers.clear()
	_status = MultiplayerPeer.CONNECTION_CONNECTED
	if is_open:
		_send_json({"t": "host", "code": code, "pass": _pass, "hk": _hk, "max": max_peers})


## Client: becomes a relay member of room `p_code` (status CONNECTING until joined).
func join_room(p_code: String, p_pass: String = "") -> void:
	role = "client"
	code = p_code
	_pass = p_pass
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	if is_open:
		_send_json({"t": "join", "code": code, "pass": _pass})


## Client: signaling message to the host of `p_code` (before / instead of joining).
func send_sig(p_code: String, d: Dictionary) -> void:
	_send_json({"t": "sig", "code": p_code, "d": d})


## Host: signaling reply to a connection id from sig_received.
func reply_sig(cid: int, d: Dictionary) -> void:
	_send_json({"t": "sig", "to": cid, "d": d})


func peer_rtt(id: int) -> int:
	return int(_peers.get(id, {}).get("rtt", -1))


func has_peer(id: int) -> bool:
	return _peers.has(id)


func peer_ids() -> Array:
	return _peers.keys()


func _send_json(o: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(o))


# ------------------------------------------------------------------------------------------------ polling

func _poll() -> void:
	var now = Time.get_ticks_msec()
	var dt = (now - _last_tick) / 1000.0
	_last_tick = now
	if _ws == null:
		if role == "host" and _reconnect_until > 0:
			_try_reclaim(now)
		return
	_ws.poll()
	var st = _ws.get_ready_state()
	if st == WebSocketPeer.STATE_CONNECTING:
		if now - _connect_started > _connect_timeout_ms:
			_ws.close()
			_ws = null
			_socket_lost("连接中继服务器超时", "timeout")
		return
	if st == WebSocketPeer.STATE_CLOSED or st == WebSocketPeer.STATE_CLOSING:
		if st == WebSocketPeer.STATE_CLOSED:
			var why = "中继连接已断开（%d %s）" % [_ws.get_close_code(), _ws.get_close_reason()] if _was_open else "无法连接中继服务器"
			_ws = null
			if not _closed_by_us:
				_socket_lost(why, "net")
		return
	_was_open = true
	while _ws != null and _ws.get_available_packet_count() > 0:
		var pkt = _ws.get_packet()
		if _ws.was_string_packet():
			_on_text(pkt.get_string_from_utf8())
		else:
			_on_binary(pkt)
	if _ws == null:
		return
	_ping_t -= dt
	if _ping_t <= 0.0 and is_open:
		_ping_t = 5.0
		_send_json({"t": "ping", "ts": Time.get_ticks_msec()})
	if role == "host":
		_ctrl_t -= dt
		if _ctrl_t <= 0.0:
			_ctrl_t = 1.0
			var p = PackedByteArray([0x50])
			p.resize(9)
			p.encode_u64(1, Time.get_ticks_msec())
			for id in _peers.keys():
				_send_bin(int(id), CTRL_CH, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, p)


func _socket_lost(why: String, err_code: String) -> void:
	is_open = false
	if role == "host" and _want_host and _hk != "" and _reconnect_until == 0 and err_code == "net" and _was_open:
		_reconnect_until = Time.get_ticks_msec() + 18000      # server keeps the room 20 s
		_reconnect_next = Time.get_ticks_msec() + 500
		return
	if role == "host" and _reconnect_until > 0:
		return                                                 # keep retrying until the deadline
	_drop_all()
	failed.emit(why, err_code)


func _try_reclaim(now: int) -> void:
	if now > _reconnect_until:
		_reconnect_until = 0
		_drop_all()
		failed.emit("中继连接断开且无法恢复", "net")
		return
	if now >= _reconnect_next:
		_reconnect_next = now + 1500
		_open_socket()


func _drop_all() -> void:
	for id in _peers.keys():
		peer_disconnected.emit(int(id))
	_peers.clear()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED


func _on_text(txt: String) -> void:
	var m = JSON.parse_string(txt)
	if typeof(m) != TYPE_DICTIONARY:
		return
	match str(m.get("t", "")):
		"welcome":
			is_open = true
			opened.emit()
			if role == "host" and _want_host:
				_send_json({"t": "host", "code": code, "pass": _pass, "hk": _hk, "max": 10})
			elif role == "client":
				_send_json({"t": "join", "code": code, "pass": _pass})
		"pong":
			relay_rtt_ms = maxi(0, Time.get_ticks_msec() - int(m.get("ts", 0)))
		"hosted":
			code = str(m.get("code", code))
			_reconnect_until = 0
			if bool(m.get("reclaimed", false)):
				var now_ids = {}
				for p in m.get("peers", []):
					now_ids[int(p)] = true
				for id in _peers.keys():
					if not now_ids.has(id):
						_peers.erase(id)
						peer_disconnected.emit(int(id))
				for id in now_ids.keys():
					if not _peers.has(id):
						_peers[id] = {"rtt": -1}
						peer_connected.emit(int(id))
			hosted.emit(code)
		"joined":
			my_id = int(m.get("id", 0))
			_peers = {1: {"rtt": -1}}
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			peer_connected.emit(1)
			joined_room.emit(my_id)
		"peer":
			var pid = int(m.get("id", 0))
			if bool(m.get("on", false)):
				if not _peers.has(pid):
					_peers[pid] = {"rtt": -1}
					peer_connected.emit(pid)
			elif _peers.has(pid):
				_peers.erase(pid)
				peer_disconnected.emit(pid)
		"sig":
			var d = m.get("d", {})
			if typeof(d) == TYPE_DICTIONARY:
				sig_received.emit(m.get("from", ""), d)
		"host_lost":
			host_lost.emit()
		"host_back":
			host_back.emit()
		"closed", "kicked":
			var k = str(m.get("t"))
			_drop_all()
			failed.emit("房主关闭了房间" if k == "closed" else "你被房主移出了房间", k)
		"err":
			var op = str(m.get("op", ""))
			var e = str(m.get("e", ""))
			if op == "sig":
				sig_error.emit(e)
			elif op == "join" or op == "host":
				_status = MultiplayerPeer.CONNECTION_DISCONNECTED
				failed.emit(_err_text(e), e)


static func _err_text(e: String) -> String:
	match e:
		"no_room": return "中继服务器上没有这个房间"
		"bad_pass": return "房间密码错误"
		"full": return "房间已满"
		"code_taken": return "房间码已被占用"
		"host_away": return "房主暂时掉线，请稍后再试"
		"too_many_rooms": return "中继服务器繁忙（房间数已满）"
	return "中继服务器拒绝：" + e


func _on_binary(b: PackedByteArray) -> void:
	if b.size() < HEADER or b[0] != 0x01:
		return
	var from = (b[1] << 24) | (b[2] << 16) | (b[3] << 8) | b[4]
	var ch = b[5]
	var md = b[6]
	var payload = b.slice(HEADER)
	if ch == CTRL_CH:
		if payload.size() >= 9 and payload[0] == 0x50:          # ping -> pong
			payload[0] = 0x51
			_send_bin(from, CTRL_CH, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, payload)
		elif payload.size() >= 9 and payload[0] == 0x51 and _peers.has(from):
			_peers[from]["rtt"] = maxi(0, Time.get_ticks_msec() - int(payload.decode_u64(1)))
		return
	if role == "host" and not _peers.has(from):
		return
	_inq.append([from, ch, md, payload])


func _send_bin(to: int, ch: int, md: int, payload: PackedByteArray) -> Error:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNAVAILABLE
	if md != MultiplayerPeer.TRANSFER_MODE_RELIABLE and _ws.get_current_outbound_buffered_amount() > 256 * 1024:
		dropped += 1
		return OK            # congested: drop unreliable traffic (snapshots) rather than queueing it
	var h = PackedByteArray([0x01, (to >> 24) & 0xFF, (to >> 16) & 0xFF, (to >> 8) & 0xFF, to & 0xFF, ch & 0xFF, md & 0xFF])
	h.append_array(payload)
	return _ws.send(h)


# ------------------------------------------------------------------------------------------------ MultiplayerPeer API

func _get_available_packet_count() -> int:
	return _inq.size()


func _get_packet_peer() -> int:
	return int(_inq[0][0]) if not _inq.is_empty() else 0


func _get_packet_channel() -> int:
	return int(_inq[0][1]) if not _inq.is_empty() else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return int(_inq[0][2]) if not _inq.is_empty() else MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_packet_script() -> PackedByteArray:
	if _inq.is_empty():
		return PackedByteArray()
	return _inq.pop_front()[3]


func _put_packet_script(buf: PackedByteArray) -> Error:
	var to = _target
	if role == "client":
		to = 1
	elif to < 0:
		var err = OK
		for id in _peers.keys():                  # "everyone except -to"
			if int(id) != -to:
				err = _send_bin(int(id), _channel, _mode, buf)
		return err
	return _send_bin(to, _channel, _mode, buf)


func _get_max_packet_size() -> int:
	return 200000


func _set_transfer_channel(ch: int) -> void:
	_channel = ch


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(md: MultiplayerPeer.TransferMode) -> void:
	_mode = md


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_target_peer(p: int) -> void:
	_target = p


func _is_server() -> bool:
	return role == "host"


func _get_unique_id() -> int:
	return my_id if my_id > 0 else 1


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _is_server_relay_supported() -> bool:
	return false


func _close() -> void:
	_closed_by_us = true
	_want_host = false
	_reconnect_until = 0
	if _ws != null:
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_send_json({"t": "leave"})
		_ws.close()
	_ws = null
	is_open = false
	_peers.clear()
	_inq.clear()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED


func _disconnect_peer(p: int, _force: bool) -> void:
	if role == "host":
		if _peers.has(p):
			_send_json({"t": "kick", "id": p})
			_peers.erase(p)
			peer_disconnected.emit(p)
	else:
		_close()


func _is_refusing_new_connections() -> bool:
	return false


func _set_refuse_new_connections(_e: bool) -> void:
	pass
