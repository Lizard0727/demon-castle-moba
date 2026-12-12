class_name RoomLink
extends RefCounted
## Room-code connection ladder (host and client side). Tries, in parallel where possible, with fast fallbacks:
##   1. LAN / IPv6 / UPnP / NAT-PMP / STUN-public candidates, raced by an ICE-style UDP connectivity check;
##   2. UDP hole punching: the host fires punch datagrams from its ENet socket at every client candidate (plus predicted
##      ports for sequential symmetric NATs); the client learns "peer-reflexive" host addresses from those punches;
##   3. the RELAY (tools/relay/server.js over WebSocket) as the guaranteed last resort, picked automatically when the
##      direct path fails or is not up within `relay_fallback_secs` (8 s). Needs room.relay_url in net_config.json.
## Signaling (the address exchange) runs over BOTH the relay socket and the public PeerJS server, whichever answers.
## Every step is logged to NetDiag (the 连接诊断 panel). Driven by NetSession: poll(delta) each frame.
## Host: start_host -> host_ready(code) -> NetSession opens the HybridPeer -> set_hybrid(hp).
## Client: start_join -> join_ready(ip, port, local_port) [direct] or use_relay(rp) [relay] or failed(msg).

signal phase(text: String)
signal host_ready(code: String)
signal join_ready(ip: String, port: int, local_port: int)
signal use_relay(rp: RelayPeer)
signal failed(msg: String)

const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const HOST_PREFIX := "dcm-"
const PUNCH := "DCPUNCH1"
const PROBE := "DCPROBE1"

var is_host: bool = false
var code: String = ""
var password: String = ""
var port: int = 0
var active: bool = false
var symmetric: bool = false
var my_endpoint: String = ""
var nat_kind: String = "unknown"
var method: String = ""             ## final: lan | ipv6 | upnp | public | prflx | predicted | relay
var diag: NetDiag = null

var hybrid: HybridPeer = null       ## host: set by NetSession once the server runs
var relay: RelayPeer = null
var _relay_attached: bool = false
var _relay_hosted: bool = false
var _relay_dead: bool = false
var _relay_noroom: bool = false

var _sock: PacketPeerUDP = null
var _stun: StunClient = null
var _stun_logged: bool = false
var _pm: PortMapper = null
var _pm_logged: bool = false
var _sig: SignalingPeerJS = null
var _sig_open: bool = false
var _sig_dead: bool = false
var _sig_expired: bool = false
var _sig_retry_t: float = -1.0
var _sig_backoff: float = 2.0
var _my_id: String = ""
var _t: float = 0.0
var _announced: bool = false
var _state: String = ""             ## client: gather | offer | check | enet | relay | done
var _state_t: float = 0.0
var _offer_t: float = -10.0
var _answer: Dictionary = {}
var _cands: Array = []              ## client: host candidates [{"a","p","k"}]
var _local_port: int = 0
var _punch: Dictionary = {}         ## host: client key -> {"targets": [[ip, port]], "until": float}
var _punch_t: float = 0.0
var _keepalive_t: float = 0.0
var _probe_t: float = 0.0
var _offers_seen: Dictionary = {}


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


## Global IPv6 addresses of this machine (2000::/3), for direct v6 paths (no NAT on most v6 networks).
static func global_v6() -> Array:
	var out = []
	for a in IP.get_local_addresses():
		var s = str(a).to_lower()
		if s.contains(":") and (s.begins_with("2") or s.begins_with("3")) and not s.contains("%"):
			out.append(s)
	return out


static func pass_hash(p_code: String, p_pass: String) -> String:
	if p_pass == "":
		return ""
	return (p_code + "|" + p_pass).sha256_text().substr(0, 32)


func _cfg(key: String, default):
	return NetConfig.room(key, default)


func _sim(what: String) -> bool:
	return (_cfg("sim_fail", []) as Array).has(what)


func relay_url() -> String:
	return str(_cfg("relay_url", "")).strip_edges()


# ------------------------------------------------------------------------------------------------ start / stop

func start_host(p_port: int, p_pass: String = "") -> String:
	is_host = true
	password = p_pass
	code = make_code()
	return _begin(p_port)


func start_join(p_code: String, p_pass: String = "") -> String:
	is_host = false
	password = p_pass
	code = normalize_code(p_code)
	if code.length() < 3:
		return "房间码无效"
	return _begin(0)


func _begin(bind_port: int) -> String:
	if diag == null:
		diag = NetDiag.new()
	diag.begin("host" if is_host else "join", "房间码 %s" % code if not is_host else "创建房间")
	diag.set_fact("code", code)
	active = true
	_sock = PacketPeerUDP.new()
	var err = _sock.bind(bind_port)
	if err != OK and bind_port != 0:
		diag.warn("udp", "端口 %d 被占用，改用随机端口" % bind_port)
		err = _sock.bind(0)
	if err != OK:
		active = false
		diag.error("udp", "无法绑定 UDP 端口")
		return "无法占用 UDP 端口 %d（可能已被占用）" % bind_port
	port = _sock.get_local_port()
	_local_port = port
	var v6 = global_v6()
	diag.set_fact("local", "%s  UDP 端口 %d" % ["、".join(NetSession.local_ips()), port])
	diag.set_fact("ipv6", "、".join(v6) if not v6.is_empty() else "无全局 IPv6")
	diag.add("udp", "绑定 UDP 端口 %d" % port)
	var servers = [] if _sim("stun") else NetConfig.room("stun_servers", [])
	_stun = StunClient.new(_sock, servers, float(_cfg("stun_timeout", 2.5)))
	diag.add("stun", "向 %d 个 STUN 服务器查询公网地址" % servers.size())
	if relay_url() != "" and not _sim("relay"):
		_open_relay()
	else:
		diag.set_fact("relay", "未配置（net_config.json 的 room.relay_url 为空）——直连失败时无法兜底" if relay_url() == "" else "已禁用（测试）")
	if bool(_cfg("use_peerjs", true)) and not _sim("peerjs"):
		_connect_signaling()
	else:
		_sig_dead = true
		diag.add("peerjs", "公共 PeerJS 信令已禁用")
	if is_host and bool(_cfg("upnp", true)) and not _sim("upnp"):
		_pm = PortMapper.new()
		_pm.start(port, int(_cfg("upnp_timeout_ms", 1500)), true, bool(_cfg("natpmp", true)))
		diag.add("portmap", "尝试 UPnP / NAT-PMP 自动端口映射")
	if is_host:
		_set_phase("正在创建房间：获取公网地址 / 连接信令与中继 …")
	else:
		_state = "gather"
		_set_phase("连接信令服务器 / 获取公网地址 …")
	return ""


func _open_relay() -> void:
	relay = RelayPeer.new()
	diag.set_fact("relay", relay_url())
	diag.add("relay", "连接中继服务器 %s" % relay_url())
	relay.opened.connect(func():
		diag.add("relay", "中继服务器已连接"))
	relay.failed.connect(_on_relay_failed)
	relay.hosted.connect(func(c: String):
		_relay_hosted = true
		diag.add("relay", "中继房间已登记 %s" % c))
	relay.sig_received.connect(_on_relay_sig)
	relay.sig_error.connect(func(e: String):
		if e == "no_room":
			_relay_noroom = true
			diag.warn("relay", "中继服务器上没有房间 %s（房主可能没有配置中继）" % code))
	relay.host_lost.connect(func(): diag.warn("relay", "房主的中继连接暂时断开"))
	if is_host:
		relay.host_room(code, pass_hash(code, password))
	if relay.open(relay_url(), float(_cfg("relay_connect_timeout", 6.0))) != OK:
		_on_relay_failed("无法连接中继服务器（地址无效）", "net")


func _on_relay_failed(reason: String, err_code: String) -> void:
	if not active and not _relay_attached:
		return
	if is_host and err_code == "code_taken" and not _announced:
		diag.warn("relay", "房间码 %s 已被占用，换一个" % code)
		_rename()
		return
	if err_code == "no_room":
		_relay_noroom = true
	_relay_dead = true
	diag.warn("relay", reason)
	if not is_host and _state == "relay":
		_fail("中继连接失败：" + reason)


func _connect_signaling() -> void:
	if _sig != null:
		_sig.close()
	_sig = SignalingPeerJS.new()
	_sig_open = false
	_my_id = (HOST_PREFIX + code) if is_host else "dcc-" + make_code() + make_code()
	_sig.opened.connect(func():
		_sig_open = true
		_sig_backoff = 2.0
		diag.add("peerjs", "公共信令服务器已连接（id %s）" % _my_id))
	_sig.id_taken.connect(_on_id_taken)
	_sig.message.connect(_on_message)
	_sig.closed.connect(_on_sig_closed)
	var e = _sig.connect_to(str(_cfg("signaling_url", "")), str(_cfg("signaling_key", "peerjs")), _my_id)
	if e != OK:
		_on_sig_closed("无法连接信令服务器")


## Host: pick a new room code and re-register everywhere (code collision on relay or PeerJS before announcing).
func _rename() -> void:
	code = make_code()
	diag.set_fact("code", code)
	if relay != null and not _relay_dead:
		relay.host_room(code, pass_hash(code, password))
	if not _sig_dead:
		_connect_signaling()


func _set_phase(text: String) -> void:
	phase.emit(text)


func _fail(msg: String) -> void:
	if not active:
		return
	diag.error("fail", msg)
	diag.set_fact("failure", msg)
	diag.set_fact("method", "失败")
	stop()
	failed.emit(msg)


## Releases the UDP socket (so ENet can bind the same port).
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
	if relay != null and not _relay_attached:
		relay.close()
	relay = null
	if _pm != null:
		_pm.release()
		_pm = null
	_punch.clear()
	hybrid = null


## Host: NetSession created the HybridPeer on `port`; we attach the relay to it and start punching / keepalives.
func set_hybrid(hp: HybridPeer) -> void:
	hybrid = hp
	if relay != null and not _relay_dead:
		hp.attach_relay(relay)
		_relay_attached = true


# ------------------------------------------------------------------------------------------------ signaling events

func _on_id_taken() -> void:
	if is_host and not _announced:
		diag.warn("peerjs", "房间码 %s 在公共信令服务器上被占用，换一个" % code)
		_rename()
	else:
		diag.warn("peerjs", "信令 id 仍被旧连接占用，稍后重试")
		_sig_retry_t = _t + _sig_backoff
		_sig_backoff = minf(_sig_backoff * 2.0, 15.0)
		if _sig != null:
			_sig.close()
			_sig = null


func _on_sig_closed(reason: String) -> void:
	if not active:
		return
	_sig_open = false
	_sig = null
	if is_host:
		diag.warn("peerjs", reason + "，%.0f 秒后重连" % _sig_backoff)
		_sig_retry_t = _t + _sig_backoff
		_sig_backoff = minf(_sig_backoff * 2.0, 15.0)
	else:
		_sig_dead = true
		diag.warn("peerjs", reason + "（公共 PeerJS 信令服务器可能不可用或被屏蔽）")


func _on_message(type: String, src: String, payload: Dictionary) -> void:
	if not active:
		return
	if is_host and type == "OFFER" and src.begins_with("dcc-"):
		var ans = _handle_offer(src, payload, "peerjs")
		if not ans.is_empty() and _sig != null:
			_sig.send_msg("ANSWER", src, ans)
	elif not is_host and type == "ANSWER" and src == HOST_PREFIX + code:
		_on_answer(payload, "公共信令")
	elif not is_host and type == "EXPIRE" and src == HOST_PREFIX + code:
		if not _sig_expired:
			_sig_expired = true
			diag.warn("peerjs", "公共信令服务器上没有房间 %s" % code)


func _on_relay_sig(from, d: Dictionary) -> void:
	if not active:
		return
	if is_host and str(d.get("k", "")) == "offer":
		var ans = _handle_offer("r%s" % str(from), d, "relay")
		if not ans.is_empty() and relay != null:
			relay.reply_sig(int(from), ans)
	elif not is_host and str(d.get("k", "")) == "answer":
		_on_answer(d, "中继信令")


# ------------------------------------------------------------------------------------------------ host side

func _host_cands() -> Array:
	var c = []
	for ip in NetSession.local_ips():
		c.append({"a": ip, "p": port, "k": "lan"})
	for ip in global_v6():
		c.append({"a": ip, "p": port, "k": "ipv6"})
	if _pm != null and _pm.usable_endpoint() != "":
		var ue = _pm.usable_endpoint()
		c.append({"a": ue.get_slice(":", 0), "p": int(ue.get_slice(":", 1)), "k": "upnp"})
	if my_endpoint != "":
		c.append({"a": my_endpoint.get_slice(":", 0), "p": int(my_endpoint.get_slice(":", 1)), "k": "public"})
	return c


## Validates an offer, starts punching at the client's candidates and returns the answer payload ({} = ignore).
func _handle_offer(key: String, d: Dictionary, via: String) -> Dictionary:
	var cands = d.get("cands", [])
	if typeof(cands) != TYPE_ARRAY:
		cands = []
	if cands.is_empty() and str(d.get("ep", "")).contains(":"):       # v1 client (older game version)
		var ep = str(d.get("ep"))
		cands = [{"a": ep.get_slice(":", 0), "p": int(ep.get_slice(":", 1)), "k": "public"}]
		for l in d.get("lan", []):
			cands.append({"a": str(l).get_slice(":", 0), "p": int(str(l).get_slice(":", 1)), "k": "lan"})
	var first = not _offers_seen.has(key)
	_offers_seen[key] = true
	if password != "" and str(d.get("pw", "")) != pass_hash(code, password):
		if first:
			diag.warn("offer", "收到密码错误的加入请求（%s）" % via)
		return {"k": "answer", "err": "bad_pass", "v": 2}
	var targets = []
	for c in cands:
		if typeof(c) == TYPE_DICTIONARY and str(c.get("a", "")) != "" and int(c.get("p", 0)) > 0:
			targets.append([str(c["a"]), int(c["p"])])
	var pd = clampi(int(d.get("pd", 0)), 0, 64)
	if bool(d.get("sym", false)) and pd > 0 and int(d.get("pmax", 0)) > 0:
		var pub = ""
		for c in cands:
			if typeof(c) == TYPE_DICTIONARY and str(c.get("k", "")) == "public":
				pub = str(c["a"])
		if pub != "":
			for i in range(1, int(_cfg("predict_ports", 16)) + 1):
				var pp = int(d["pmax"]) + pd * i
				if pp < 65536:
					targets.append([pub, pp])
	if targets.is_empty():
		return {}
	if first:
		diag.add("offer", "玩家请求加入（%s），对方 NAT：%s，候选 %d 个，开始打洞" % [via, str(d.get("nat", "?")), targets.size()])
		_set_phase("有玩家正在加入：打洞中 …")
	_punch[key] = {"targets": targets, "until": _t + float(_cfg("punch_secs", 20.0))}
	var ans = {"k": "answer", "v": 2, "cands": _host_cands(), "nat": nat_kind, "sym": symmetric}
	if my_endpoint != "":           # v1 fields so older clients can still connect
		ans["ep"] = my_endpoint
		ans["lan"] = lan_endpoints(port)
		ans["port"] = port
	return ans


func _poll_host_after(delta: float) -> void:
	_punch_t -= delta
	var enet_host = hybrid.enet_connection() if hybrid != null else null
	if enet_host == null:
		return
	if _punch_t <= 0.0:
		_punch_t = 0.2
		for id in _punch.keys():
			var e = _punch[id]
			if _t > float(e["until"]):
				_punch.erase(id)
				continue
			for t in e["targets"]:
				enet_host.socket_send(str(t[0]), int(t[1]), (PUNCH + code).to_utf8_buffer())
	_keepalive_t -= delta
	if _keepalive_t <= 0.0:
		# Keep the NAT mapping that STUN measured alive while waiting for players (home routers drop idle UDP
		# mappings after 30-120 s; afterwards the advertised public port would be dead). The STUN reply lands in
		# ENet's socket and is ignored there, which is fine: only the outgoing packet matters.
		_keepalive_t = float(_cfg("keepalive_secs", 15.0))
		var s = _stun.server_endpoint() if _stun != null else []
		if not s.is_empty():
			enet_host.socket_send(str(s[0]), int(s[1]), StunClient.build_request(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])))


# ------------------------------------------------------------------------------------------------ polling

func poll(delta: float) -> void:
	if not active:
		return
	_t += delta
	if _stun != null and not _stun.done and _sock != null:
		_stun.poll(delta)
	if _stun != null and _stun.done and not _stun_logged:
		_stun_logged = true
		_on_stun_done()
	if _pm != null:
		_pm.poll(delta)
		if _pm.done and not _pm_logged:
			_pm_logged = true
			diag.set_fact("upnp", _pm.info)
			if _pm.double_nat:
				diag.warn("portmap", _pm.info)
			else:
				diag.add("portmap", _pm.info)
	if _sig != null:
		_sig.poll(delta)
		if not active:
			return
	elif _sig_retry_t > 0.0 and _t >= _sig_retry_t and not _sig_dead:
		_sig_retry_t = -1.0
		_connect_signaling()
	if relay != null and not _relay_attached:
		relay.poll()
		if not active:
			return
	_update_signal_fact()
	if is_host:
		if _announced:
			_poll_host_after(delta)
			return
		var stun_ok = _stun != null and _stun.done
		if stun_ok and (_relay_hosted or _sig_open):
			_announce()
		elif _t > float(_cfg("signal_timeout", 6.0)) + float(_cfg("stun_timeout", 2.5)) and (_relay_dead or relay == null) and not _sig_open:
			_fail("无法连接信令服务器或中继服务器（公共 PeerJS 服务器可能不可用或被屏蔽）。请改用 IP 直连，或在 net_config.json 配置 relay_url")
		return
	_poll_client(delta)


func _update_signal_fact() -> void:
	var parts = []
	if _sig_open:
		parts.append("公共 PeerJS ✓")
	elif _sig_dead:
		parts.append("公共 PeerJS ✗")
	else:
		parts.append("公共 PeerJS …")
	if relay != null:
		parts.append("中继 ✓" if relay.is_open else ("中继 ✗" if _relay_dead else "中继 …"))
	var s = "  ".join(parts)
	if str(diag.fact("signal")) != s:
		diag.set_fact("signal", s)


func _on_stun_done() -> void:
	var cls = _stun.classify(NetSession.local_ips(), port)
	nat_kind = str(cls["kind"])
	symmetric = _stun.symmetric
	my_endpoint = _stun.public_endpoint()
	var maps = []
	for m in _stun.mapped:
		maps.append("%s:%d（%s）" % [m["ip"], m["port"], m["server"]])
	diag.set_fact("nat", str(cls["text"]))
	diag.set_fact("public", my_endpoint if my_endpoint != "" else "未知")
	if _stun.failed:
		diag.warn("stun", "STUN 无响应（UDP 可能被屏蔽）：只能尝试局域网 / IPv6 / 中继")
	else:
		diag.add("stun", "映射 " + "、".join(maps) + " → " + str(cls["text"]))
	if my_endpoint != "" and PortMapper.is_cgnat_v4(my_endpoint.get_slice(":", 0)):
		diag.warn("stun", "公网地址在 100.64.0.0/10（运营商级 NAT）")


func _announce() -> void:
	_announced = true
	release_socket()
	diag.add("room", "房间已创建：%s（%s%s）" % [code, "中继 ✓ " if _relay_hosted else "", "公共信令 ✓" if _sig_open else ""])
	_set_phase("房间已创建，等待玩家加入")
	host_ready.emit(code)


# ------------------------------------------------------------------------------------------------ client side

func _channels_open() -> bool:
	return _sig_open or (relay != null and relay.is_open and not _relay_noroom)


func _poll_client(delta: float) -> void:
	var st = _t - _state_t
	match _state:
		"gather":
			var stun_ready = _stun != null and _stun.done
			if stun_ready and _channels_open():
				_go("offer")
				_set_phase("交换地址 …")
			elif _sig_dead and (relay == null or _relay_dead):
				_fallback("无法连接任何信令服务器")
				return
			elif _t > float(_cfg("signal_timeout", 6.0)) + float(_cfg("stun_timeout", 2.5)):
				_fallback("连接信令服务器超时（公共 PeerJS 服务器可能不可用或被屏蔽）")
				return
		"offer":
			if _t - _offer_t >= 1.5:
				_offer_t = _t
				_send_offer()
			var no_room_peerjs = _sig_expired or _sig_dead
			var no_room_relay = relay == null or _relay_noroom or _relay_dead
			# grace period: a host whose signaling socket is reconnecting (or registered a moment later) answers EXPIRE too
			if no_room_peerjs and no_room_relay and st > float(_cfg("no_room_grace", 3.0)):
				_fail("房间 %s 不存在或房主已关闭（请检查房间码）" % code)
				return
			if st > float(_cfg("signal_timeout", 6.0)):
				_fallback("房主没有回应地址交换（房间码 %s 不存在、房主已关闭，或房主的信令连接已断开）" % code)
				return
		"check":
			_poll_check(delta)
			if _state == "check" and st > float(_cfg("probe_timeout", 3.0)):
				_blind_attempt()
	if _state in ["gather", "offer", "check", "enet"] and _t > float(_cfg("relay_fallback_secs", 8.0)) and relay != null and not _relay_dead and not _relay_noroom:
		_fallback("%.0f 秒内未能直连" % float(_cfg("relay_fallback_secs", 8.0)))


func _go(s: String) -> void:
	_state = s
	_state_t = _t


func _my_cands() -> Array:
	var c = []
	for ip in NetSession.local_ips():
		c.append({"a": ip, "p": port, "k": "lan"})
	for ip in global_v6():
		c.append({"a": ip, "p": port, "k": "ipv6"})
	if my_endpoint != "":
		c.append({"a": my_endpoint.get_slice(":", 0), "p": int(my_endpoint.get_slice(":", 1)), "k": "public"})
	return c


func _send_offer() -> void:
	var d = {"k": "offer", "v": 2, "cands": _my_cands(), "sym": symmetric, "nat": nat_kind,
		"pd": _stun.port_delta() if _stun != null else 0, "pmax": _stun.max_port() if _stun != null else 0, "pw": pass_hash(code, password)}
	if my_endpoint != "":
		d["ep"] = my_endpoint
		d["lan"] = lan_endpoints(port)
	var via = []
	if _sig_open and _sig != null:
		_sig.send_msg("OFFER", HOST_PREFIX + code, d)
		via.append("公共信令")
	if relay != null and relay.is_open and not _relay_noroom:
		relay.send_sig(code, d)
		via.append("中继信令")
	if not diag.has_tag("offer"):
		diag.add("offer", "发送地址（%s），本机候选 %d 个" % ["+".join(via), d["cands"].size()])


func _on_answer(d: Dictionary, via: String) -> void:
	if _state != "offer":
		return
	if str(d.get("err", "")) == "bad_pass":
		_fail("房间密码错误")
		return
	var cands = d.get("cands", [])
	if typeof(cands) != TYPE_ARRAY or cands.is_empty():
		cands = []
		if str(d.get("ep", "")).contains(":"):              # v1 host
			var ep = str(d["ep"])
			cands.append({"a": ep.get_slice(":", 0), "p": int(ep.get_slice(":", 1)), "k": "public"})
			for l in d.get("lan", []):
				cands.append({"a": str(l).get_slice(":", 0), "p": int(str(l).get_slice(":", 1)), "k": "lan"})
	_answer = d
	_cands = []
	var prefer_public = bool(_cfg("prefer_public", false))
	for c in cands:
		if typeof(c) != TYPE_DICTIONARY or str(c.get("a", "")) == "" or int(c.get("p", 0)) <= 0:
			continue
		if prefer_public and str(c.get("k", "")) == "lan":
			continue
		if str(c.get("k", "")) == "ipv6" and global_v6().is_empty():
			continue
		_cands.append({"a": str(c["a"]), "p": int(c["p"]), "k": str(c.get("k", "?"))})
	# host behind a sequential symmetric NAT: also try a few ports above its STUN mapping
	diag.set_fact("peer_nat", str(d.get("nat", "?")))
	if _cands.is_empty():
		_fallback("房主回复的地址无效")
		return
	var ks = []
	for c in _cands:
		ks.append("%s %s:%d" % [c["k"], c["a"], c["p"]])
	diag.add("answer", "收到房主地址（%s）：%s" % [via, "、".join(ks)])
	_set_phase("打洞中 …")
	_go("check")
	_probe_t = 0.0


## ICE-style connectivity check on the raw UDP socket (before ENet owns it): the client sprays probe datagrams at
## every host candidate (opening its own NAT) while the host punches every client candidate from its ENet socket.
## The first host punch that ARRIVES proves a working path and carries the host's real source address (covers
## "peer-reflexive" ports of hosts whose NAT re-maps); the client then connects ENet to exactly that address.
## (One ENetConnection cannot dial several peers at once in Godot, so the race is done here instead.)
func _poll_check(delta: float) -> void:
	if _sock == null:
		return
	_probe_t -= delta
	if _probe_t <= 0.0:
		_probe_t = 0.1
		if not _sim("direct"):
			for c in _cands:
				_sock.set_dest_address(c["a"], c["p"])
				_sock.put_packet((PROBE + code).to_utf8_buffer())
	while _sock.get_available_packet_count() > 0:
		var pkt = _sock.get_packet()
		var ip = _sock.get_packet_ip()
		var p = _sock.get_packet_port()
		if _sim("direct") or not pkt.get_string_from_ascii().begins_with(PUNCH):
			continue
		var kind = "prflx"
		for c in _cands:
			if c["a"] == ip and int(c["p"]) == p:
				kind = str(c["k"])
		if kind == "prflx":
			diag.add("check", "从房主的打洞包发现新地址 %s:%d" % [ip, p])
		_direct_to(ip, p, kind, "收到房主的打洞包，路径可用：%s %s:%d（%.0f ms）" % [kind, ip, p, (_t - _state_t) * 1000.0])
		return


## No punch arrived in time. A host with a public IP / UPnP mapping / full-cone NAT may still accept us even if its
## punches cannot reach us (our NAT re-maps per destination), so try ENet once at the best candidate.
func _blind_attempt() -> void:
	var best = {}
	for k in ["upnp", "public", "ipv6", "lan"]:
		for c in _cands:
			if best.is_empty() and c["k"] == k:
				best = c
	if best.is_empty() or _sim("direct"):
		_fallback("打洞失败：%.0f 秒内没有收到房主的打洞包（对称型 NAT / 运营商大内网 / 防火墙屏蔽 UDP）" % float(_cfg("probe_timeout", 3.0)))
		return
	diag.warn("check", "没有收到房主的打洞包，盲试 ENet 连接 %s %s:%d" % [best["k"], best["a"], best["p"]])
	_direct_to(str(best["a"]), int(best["p"]), str(best["k"]), "")


func _direct_to(ip: String, p: int, kind: String, msg: String) -> void:
	if msg != "":
		diag.add("check", msg)
	method = kind
	release_socket()
	_go("enet")
	_set_phase("直连握手中 …")
	join_ready.emit(ip, p, _local_port)


## Client: NetSession's ENet client connected (direct path confirmed).
func direct_connected() -> void:
	if is_host:
		return
	_go("done")
	diag.set_fact("method", _method_text(method))
	diag.add("done", "已连接：" + _method_text(method))
	active = false
	if _sig != null:
		_sig.close()
		_sig = null
	if relay != null:
		relay.close()
		relay = null


## Client: the ENet handshake after a successful probe failed / timed out.
func direct_failed(reason: String) -> void:
	if _state == "enet":
		_fallback(reason)


## True when a relay fallback is still possible.
func can_relay() -> bool:
	return relay != null and not _relay_dead and not _relay_noroom


func _fallback(reason: String) -> void:
	if not active or _state in ["relay", "done"]:
		return
	diag.warn("direct", reason)
	if not can_relay():
		var why = "未配置中继服务器（net_config.json 的 room.relay_url）" if relay_url() == "" else ("中继服务器上没有这个房间（房主没有连上中继）" if _relay_noroom else "中继服务器不可用")
		_fail("连接失败：%s；%s。可改用 IP 直连 / Tailscale，详见“连接诊断”" % [reason, why])
		return
	_go("relay")
	release_socket()
	if _sig != null:
		_sig.close()
		_sig = null
	method = "relay"
	diag.add("relay", "改用中继服务器（直连失败的保底方案）")
	_set_phase("直连失败，改用中继服务器 …")
	use_relay.emit(relay)


## Client: relay member joined (called by NetSession).
func relay_joined() -> void:
	_go("done")
	diag.set_fact("method", _method_text("relay"))
	diag.add("done", "已连接：" + _method_text("relay"))
	active = false
	relay = null      # owned by NetSession now


static func _method_text(m: String) -> String:
	match m:
		"lan": return "局域网直连"
		"ipv6": return "IPv6 直连"
		"upnp": return "直连（房主 UPnP/NAT-PMP 端口映射）"
		"public": return "直连（UDP 打洞）"
		"prflx": return "直连（UDP 打洞，对方端口经打洞包发现）"
		"predicted": return "直连（端口预测）"
		"relay": return "中继服务器转发"
	return m
