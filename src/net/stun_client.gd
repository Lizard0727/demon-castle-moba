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


func public_endpoint() -> String:
	return "%s:%d" % [mapped[0]["ip"], mapped[0]["port"]] if not mapped.is_empty() else ""
