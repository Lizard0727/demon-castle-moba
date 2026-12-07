class_name RoomLink
extends RefCounted
## Room-code rendezvous: STUN (own public ip:port) + PeerJS-style signaling (exchange endpoints) + UDP hole punching.
## The result is handed to ENet: the host keeps its ENet server bound to the port it asked STUN about and keeps firing
## small "punch" datagrams from that very socket at each joining client (ENetConnection.socket_send), so the host NAT
## accepts the client's ENet packets; the client connects ENet from the same local port it asked STUN about.
## Works for cone NATs (full / restricted / port-restricted). Symmetric NAT and carrier-grade NAT usually fail (no relay / TURN).
## Host usage: start_host(port) -> signal host_ready (NetSession creates the ENet server, then sets enet_host).
## Client usage: start_join(code) -> signal join_ready(ip, port, local_port) (NetSession starts ENet from local_port).

signal phase(text: String)
signal host_ready(code: String)
signal join_ready(ip: String, port: int, local_port: int)
signal failed(msg: String)

const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const HOST_PREFIX := "dcm-"
const PUNCH := "DCPUNCH1"

var is_host: bool = false
var code: String = ""
var port: int = 0
var enet_host: ENetConnection = null       ## host: set by NetSession once the ENet server runs (used for punching)
var symmetric: bool = false
var my_endpoint: String = ""
var active: bool = false

var _sock: PacketPeerUDP = null
var _stun: StunClient = null
var _sig: SignalingPeerJS = null
var _sig_ready: bool = false
var _t: float = 0.0
var _phase_t: float = 0.0
var _offer_t: float = 0.0
var _announced: bool = false
var _punch: Dictionary = {}              ## host: client peer id -> {"targets": [[ip, port]], "until": float}
var _punch_t: float = 0.0
var _reconnect_t: float = -1.0
var _my_id: String = ""


static func normalize_code(raw: String) -> String:
	var s = ""
	for ch in raw.strip_edges().to_upper():
		if ALPHABET.contains(ch):
			s += ch
	return s


static func make_code() -> String:
	var s = ""
	for i in int(NetConfig.room("code_length", 5)):
		s += ALPHABET[randi() % ALPHABET.length()]
	return s


static func lan_endpoints(p: int) -> Array:
	var out = []
	for ip in NetSession.local_ips():
		out.append("%s:%d" % [ip, p])
	return out


func start_host(p_port: int) -> String:
	is_host = true
	code = make_code()
	return _begin(p_port)


func start_join(p_code: String) -> String:
	is_host = false
	code = normalize_code(p_code)
	if code.length() < 3:
		return "房间码无效"
	return _begin(0)


func _begin(bind_port: int) -> String:
	active = true
	_sock = PacketPeerUDP.new()
	var err = _sock.bind(bind_port)
	if err != OK:
		active = false
		return "无法占用 UDP 端口 %d（可能已被占用）" % bind_port
	port = _sock.get_local_port()
	_stun = StunClient.new(_sock, NetConfig.room("stun_servers", []))
	_connect_signaling()
	_set_phase("连接信令服务器 / 获取公网地址 …")
	return ""


func _connect_signaling() -> void:
	if _sig != null:
		_sig.close()
	_sig = SignalingPeerJS.new()
	_sig_ready = false
	_my_id = (HOST_PREFIX + code) if is_host else "dcc-" + make_code() + make_code()
	_sig.opened.connect(func(): _sig_ready = true)
	_sig.id_taken.connect(_on_id_taken)
	_sig.message.connect(_on_message)
	_sig.closed.connect(_on_sig_closed)
	var e = _sig.connect_to(str(NetConfig.room("signaling_url", "")), str(NetConfig.room("signaling_key", "peerjs")), _my_id)
	if e != OK:
		_fail("无法连接信令服务器")


func _set_phase(text: String) -> void:
	_phase_t = _t
	phase.emit(text)


func _fail(msg: String) -> void:
	if not active:
		return
	stop()
	failed.emit(msg)


## Releases the UDP socket (so ENet can bind the same port). Host: call right after host_ready; client: after join_ready.
func release_socket() -> void:
	if _sock != null:
		_sock.close()
		_sock = null


func stop() -> void:
	active = false
	release_socket()
	if _sig != null:
		_sig.close()
		_sig = null
	_punch.clear()
	enet_host = null


func _on_id_taken() -> void:
	if is_host and not _announced:
		code = make_code()
		_connect_signaling()


func _on_sig_closed(reason: String) -> void:
	if not active:
		return
	if is_host and _announced:
		_reconnect_t = _t + 3.0          # keep the room alive; just try to register again
		_sig = null
	else:
		_fail(reason + "（公共信令服务器可能不可用，请改用 IP 直连）")


func poll(delta: float) -> void:
	if not active:
		return
	_t += delta
	if _stun != null and not _stun.done and _sock != null:
		_stun.poll(delta)
		if _stun.done:
			if _stun.failed:
				_fail("无法获取公网地址（STUN 无响应，网络可能屏蔽了 UDP）")
				return
			my_endpoint = _stun.public_endpoint()
			symmetric = _stun.symmetric
	if _sig != null:
		_sig.poll(delta)
		if not active:
			return
	if is_host and _announced:
		_poll_punch(delta)
		if _reconnect_t > 0.0 and _t >= _reconnect_t:
			_reconnect_t = -1.0
			_connect_signaling()
		return
	var ready = _sig_ready and _stun != null and _stun.done
	if not ready:
		if _t - _phase_t > float(NetConfig.room("signal_timeout", 8.0)) + 4.0:
			_fail("连接信令服务器超时（公共信令服务器可能不可用或被屏蔽，请改用 IP 直连）")
		return
	if is_host:
		_announced = true
		_set_phase("房间已创建，等待玩家加入")
		host_ready.emit(code)
		return
	# client: send the OFFER (repeat every 2 s) and wait for the ANSWER
	if _offer_t == 0.0:
		_set_phase("交换地址 …")
		_offer_t = _t
		_send_offer()
	elif _t - _offer_t >= 2.0:
		_offer_t = _t
		_send_offer()
	if _t - _phase_t > float(NetConfig.room("signal_timeout", 8.0)):
		_fail("房主没有响应（房间码 %s 不存在、房主已关闭房间，或房主的信令连接已断开）" % code)


func _send_offer() -> void:
	_sig.send_msg("OFFER", HOST_PREFIX + code, {"ep": my_endpoint, "lan": lan_endpoints(port), "sym": symmetric, "v": 1})


func _on_message(type: String, src: String, payload: Dictionary) -> void:
	if not active:
		return
	if is_host and type == "OFFER" and src.begins_with("dcc-"):
		var targets = []
		var ep = str(payload.get("ep", ""))
		if ep.contains(":"):
			targets.append([ep.get_slice(":", 0), int(ep.get_slice(":", 1))])
		for l in payload.get("lan", []):
			if str(l).contains(":") and ep.get_slice(":", 0) == my_endpoint.get_slice(":", 0):
				targets.append([str(l).get_slice(":", 0), int(str(l).get_slice(":", 1))])   # same NAT: LAN paths too
		if targets.is_empty():
			return
		if not _punch.has(src):
			_set_phase("打洞中 …")
		_punch[src] = {"targets": targets, "until": _t + float(NetConfig.room("punch_secs", 10.0))}
		_sig.send_msg("ANSWER", src, {"ep": my_endpoint, "lan": lan_endpoints(port), "port": port, "sym": symmetric, "v": 1})
	elif not is_host and type == "ANSWER" and src == HOST_PREFIX + code:
		var target = pick_target(payload, my_endpoint, bool(NetConfig.room("prefer_public", false)))
		if target.is_empty():
			_fail("房主回复的地址无效")
			return
		_set_phase("打洞中 …")
		var local_port = _sock.get_local_port()
		symmetric = symmetric or bool(payload.get("sym", false))
		active = false
		release_socket()
		if _sig != null:
			_sig.close()
			_sig = null
		join_ready.emit(target[0], int(target[1]), local_port)
	elif not is_host and type == "EXPIRE" and src == HOST_PREFIX + code:
		_fail("房间 %s 不存在或房主已关闭（请检查房间码）" % code)


## Which address of the host should the client dial? Same public IP (same NAT / same machine): the host's LAN address
## (hairpinning rarely works); otherwise the host's public ip:port from STUN.
static func pick_target(answer: Dictionary, my_ep: String, prefer_public: bool) -> Array:
	var ep = str(answer.get("ep", ""))
	if not ep.contains(":"):
		return []
	var pub = [ep.get_slice(":", 0), int(ep.get_slice(":", 1))]
	if not prefer_public and my_ep.get_slice(":", 0) == str(pub[0]):
		var my_lans = lan_endpoints(0)
		var lans = answer.get("lan", [])
		for l in lans:
			var lip = str(l).get_slice(":", 0)
			for m in my_lans:
				if str(m).get_slice(".", 0) == lip.get_slice(".", 0) and str(m).get_slice(".", 1) == lip.get_slice(".", 1) and str(m).get_slice(".", 2) == lip.get_slice(".", 2):
					return [lip, int(str(l).get_slice(":", 1))]
		if not lans.is_empty():
			return [str(lans[0]).get_slice(":", 0), int(str(lans[0]).get_slice(":", 1))]
	return pub


func _poll_punch(delta: float) -> void:
	_punch_t -= delta
	if _punch_t > 0.0 or enet_host == null:
		return
	_punch_t = 0.2
	for id in _punch.keys():
		var e = _punch[id]
		if _t > float(e["until"]):
			_punch.erase(id)
			continue
		for t in e["targets"]:
			enet_host.socket_send(str(t[0]), int(t[1]), PUNCH.to_utf8_buffer())
