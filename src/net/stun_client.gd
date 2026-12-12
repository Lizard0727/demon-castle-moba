class_name StunClient
extends RefCounted
## Minimal RFC 5389 STUN client: asks one or more STUN servers (over the caller's already-bound PacketPeerUDP) which public
## ip:port the NAT mapped that socket to. Poll with poll(delta) until done. If two servers report different ports the NAT
## is "symmetric" (address-dependent mapping): hole punching will very likely fail.

const MAGIC := 0x2112A442

var done: bool = false
var failed: bool = false
var mapped: Array = []          ## [{"ip": String, "port": int, "server": String}]
var symmetric: bool = false

var _sock: PacketPeerUDP
var _servers: Array = []        ## [{"name", "ip", "port", "res_id", "tid"}]
var _t: float = 0.0
var _next_send: float = 0.0
var _t_first: float = -1.0
var _timeout: float


func _init(sock: PacketPeerUDP, server_names: Array, timeout: float = 4.0) -> void:
	_sock = sock
	_timeout = timeout
	for s in server_names:
		var host = str(s).get_slice(":", 0)
		var port = int(str(s).get_slice(":", 1)) if str(s).contains(":") else 3478
		var e = {"name": str(s), "ip": "", "port": port, "res_id": -1, "tid": PackedByteArray()}
		if host.is_valid_ip_address():
			e["ip"] = host
		else:
			e["res_id"] = IP.resolve_hostname_queue_item(host, IP.TYPE_IPV4)
		var tid = PackedByteArray()
		for i in 12:
			tid.append(randi() % 256)
		e["tid"] = tid
		_servers.append(e)


static func build_request(tid: PackedByteArray) -> PackedByteArray:
	var b = PackedByteArray()
	b.append_array(PackedByteArray([0x00, 0x01, 0x00, 0x00, 0x21, 0x12, 0xA4, 0x42]))
	b.append_array(tid)
	return b


## Parses a binding response. Returns {"ip","port"} or {} when it is not a valid response for tid.
static func parse_response(b: PackedByteArray, tid: PackedByteArray) -> Dictionary:
	if b.size() < 20 or b[0] != 0x01 or b[1] != 0x01:
		return {}
	if b.slice(8, 20) != tid:
		return {}
	var total = 20 + ((b[2] << 8) | b[3])
	var i = 20
	var fallback = {}
	while i + 4 <= mini(total, b.size()):
		var at = (b[i] << 8) | b[i + 1]
		var al = (b[i + 2] << 8) | b[i + 3]
		var v = i + 4
		if (at == 0x0020 or at == 0x0001) and al >= 8 and b[v + 1] == 0x01 and v + 8 <= b.size():
			var port = (b[v + 2] << 8) | b[v + 3]
			var a = [b[v + 4], b[v + 5], b[v + 6], b[v + 7]]
			if at == 0x0020:
				port ^= (MAGIC >> 16) & 0xFFFF
				a[0] ^= 0x21
				a[1] ^= 0x12
				a[2] ^= 0xA4
				a[3] ^= 0x42
				return {"ip": "%d.%d.%d.%d" % a, "port": port}
			fallback = {"ip": "%d.%d.%d.%d" % a, "port": port}
		i = v + ((al + 3) & ~3)
	return fallback


func poll(delta: float) -> void:
	if done:
		return
	_t += delta
	for e in _servers:
		if e["ip"] == "" and e["res_id"] != -1 and IP.get_resolve_item_status(e["res_id"]) == IP.RESOLVER_STATUS_DONE:
			e["ip"] = IP.get_resolve_item_address(e["res_id"])
			IP.erase_resolve_item(e["res_id"])
			e["res_id"] = -1
	if _t >= _next_send:
		_next_send = _t + 0.4
		for e in _servers:
			if e["ip"] != "":
				_sock.set_dest_address(e["ip"], e["port"])
				_sock.put_packet(build_request(e["tid"]))
	while _sock.get_available_packet_count() > 0:
		var pkt = _sock.get_packet()
		if _sock.get_packet_error() != OK:
			continue
		for e in _servers:
			var r = parse_response(pkt, e["tid"])
			if not r.is_empty() and not _has(e["name"]):
				r["server"] = e["name"]
				mapped.append(r)
				if _t_first < 0.0:
					_t_first = _t
	# finish when every server answered, or 0.8 s after the first answer (a slow second server must not block), or timeout
	if mapped.size() >= _servers.size() or (_t_first >= 0.0 and _t - _t_first > 0.8) or _t > _timeout:
		done = true
		failed = mapped.is_empty()
		if mapped.size() >= 2:
			symmetric = int(mapped[0]["port"]) != int(mapped[1]["port"]) or str(mapped[0]["ip"]) != str(mapped[1]["ip"])


func _has(server: String) -> bool:
	for m in mapped:
		if m["server"] == server:
			return true
	return false


## Port allocation step between two mappings (symmetric NATs that allocate sequentially): 0 = unknown / random.
func port_delta() -> int:
	if mapped.size() < 2:
		return 0
	var d = absi(int(mapped[1]["port"]) - int(mapped[0]["port"]))
	return d if d > 0 and d <= 64 else 0


## Highest mapped port (base for port prediction).
func max_port() -> int:
	var m = 0
	for e in mapped:
		m = maxi(m, int(e["port"]))
	return m


## Human-readable NAT classification. kind: open | cone | cone_pp (port preserving) | symmetric | unknown | blocked.
func classify(local_ips: Array, local_port: int) -> Dictionary:
	if mapped.is_empty():
		return {"kind": "blocked", "text": "UDP 被屏蔽或 STUN 服务器全部无响应（无法打洞，只能走中继 / IP 直连）"}
	var ip0 = str(mapped[0]["ip"])
	if local_ips.has(ip0):
		return {"kind": "open", "text": "公网 IP，无 NAT（最容易连接）"}
	if mapped.size() < 2:
		return {"kind": "unknown", "text": "无法判断（只有 1 个 STUN 服务器响应；映射 %s）" % public_endpoint()}
	if symmetric:
		var d = port_delta()
		var how = ("端口按 %d 递增，可尝试端口预测" % d) if d > 0 else "端口随机分配"
		if str(mapped[0]["ip"]) != str(mapped[1]["ip"]):
			how = "多个出口 IP（负载均衡 / 运营商大内网）"
		return {"kind": "symmetric", "text": "对称型 NAT（每个目标映射不同端口：%s；打洞多半失败，需要中继）" % how}
	if int(mapped[0]["port"]) == local_port:
		return {"kind": "cone_pp", "text": "锥形 NAT，端口保持（映射一致，适合打洞）"}
	return {"kind": "cone", "text": "锥形 NAT（映射一致，适合打洞）"}


## [ip, port] of the first resolved STUN server (for NAT keepalives), or [].
func server_endpoint() -> Array:
	for e in _servers:
		if e["ip"] != "":
			return [e["ip"], e["port"]]
	return []


func public_endpoint() -> String:
	return "%s:%d" % [mapped[0]["ip"], mapped[0]["port"]] if not mapped.is_empty() else ""
