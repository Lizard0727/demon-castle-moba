class_name PortMapper
extends RefCounted
## Host-side automatic port mapping: UPnP-IGD (Godot UPNP class, run on a worker thread because discover() blocks)
## and NAT-PMP (RFC 6886, a 12-byte UDP request to the guessed gateway on port 5351) in parallel.
## A mapping makes the host's UDP port reachable from the internet without hole punching, *unless* the router's own
## WAN address is private (double NAT / carrier-grade NAT), which this class detects and reports.
## Usage: var pm = PortMapper.new(); pm.start(port); call pm.poll() each frame; read result / external.

signal finished(ok: bool, info: String)

var port: int = 0
var done: bool = false
var ok: bool = false
var method: String = ""           ## "upnp" | "natpmp"
var external_ip: String = ""
var external_port: int = 0
var info: String = ""
var double_nat: bool = false

var _thread: Thread = null
var _upnp_result: Dictionary = {}
var _mutex := Mutex.new()
var _upnp_done: bool = false
var _pmp: PacketPeerUDP = null
var _pmp_gws: Array = []
var _pmp_t: float = 0.0
var _pmp_next: float = 0.0
var _pmp_tries: int = 0
var _pmp_ext_ip: String = ""
var _pmp_done: bool = false
var _t: float = 0.0
var _upnp_obj: UPNP = null


static func is_private_v4(ip: String) -> bool:
	var p = ip.split(".")
	if p.size() != 4:
		return false
	var a = int(p[0])
	var b = int(p[1])
	return a == 10 or a == 127 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) or (a == 100 and b >= 64 and b <= 127) or (a == 169 and b == 254) or a == 0


static func is_cgnat_v4(ip: String) -> bool:
	var p = ip.split(".")
	return p.size() == 4 and int(p[0]) == 100 and int(p[1]) >= 64 and int(p[1]) <= 127


## Starts both attempts. timeout_ms bounds UPnP discovery.
func start(p_port: int, timeout_ms: int = 1500, use_upnp: bool = true, use_natpmp: bool = true) -> void:
	port = p_port
	_upnp_done = not use_upnp
	_pmp_done = not use_natpmp
	if use_upnp:
		_thread = Thread.new()
		_thread.start(_upnp_worker.bind(p_port, timeout_ms))
	if use_natpmp:
		_pmp = PacketPeerUDP.new()
		if _pmp.bind(0) != OK:
			_pmp_done = true
		else:
			for ip in NetSession.local_ips():
				if is_private_v4(ip) and not is_cgnat_v4(ip):
					var g = ip.substr(0, ip.rfind(".")) + ".1"
					if not _pmp_gws.has(g):
						_pmp_gws.append(g)
			if _pmp_gws.is_empty():
				_pmp_done = true


func _upnp_worker(p_port: int, timeout_ms: int) -> void:
	var r = {"ok": false, "info": ""}
	var u = UPNP.new()
	var err = u.discover(timeout_ms, 2, "InternetGatewayDevice")
	if err != UPNP.UPNP_RESULT_SUCCESS:
		r["info"] = "未发现 UPnP 路由器（%d）" % err
	elif u.get_gateway() == null or not u.get_gateway().is_valid_gateway():
		r["info"] = "路由器不支持 UPnP 端口映射"
	else:
		var ext = u.query_external_address()
		var e2 = u.add_port_mapping(p_port, p_port, "DemonCastle", "UDP", 7200)
		if e2 != UPNP.UPNP_RESULT_SUCCESS:
			e2 = u.add_port_mapping(p_port, p_port, "DemonCastle", "UDP", 0)   # some IGDs only accept permanent leases
		if e2 == UPNP.UPNP_RESULT_SUCCESS:
			r["ok"] = true
			r["ext"] = ext
			r["info"] = "UPnP 已映射 UDP %d（路由器外网地址 %s）" % [p_port, ext]
		else:
			r["info"] = "UPnP 映射被路由器拒绝（%d），外网地址 %s" % [e2, ext]
			r["ext_only"] = ext
	_mutex.lock()
	_upnp_result = r
	_upnp_obj = u if r["ok"] else null
	_upnp_done = true
	_mutex.unlock()


func poll(delta: float) -> void:
	if done:
		return
	_t += delta
	_poll_pmp()
	_mutex.lock()
	var ud = _upnp_done
	_mutex.unlock()
	if ud and _thread != null:
		_thread.wait_to_finish()
		_thread = null
		var r = _upnp_result
		if r.get("ok", false) and not ok:
			_succeed("upnp", str(r.get("ext", "")), port, str(r["info"]))
		elif r.has("ext_only"):
			double_nat = double_nat or is_private_v4(str(r["ext_only"]))
		if not ok:
			info = _join(info, str(r.get("info", "")))
	if ud and _pmp_done:
		done = true
		if _pmp != null:
			_pmp.close()
			_pmp = null
		if not ok and info == "":
			info = "无可用的端口映射"
		finished.emit(ok, info)


func _poll_pmp() -> void:
	if _pmp_done or _pmp == null:
		return
	_pmp_t += 0.0
	if _t >= _pmp_next and _pmp_tries < 4:
		_pmp_next = _t + 0.25 * pow(2, _pmp_tries)
		_pmp_tries += 1
		for g in _pmp_gws:
			_pmp.set_dest_address(g, 5351)
			_pmp.put_packet(PackedByteArray([0, 0]))                          # external address request
			var m = PackedByteArray([0, 1, 0, 0, (port >> 8) & 0xFF, port & 0xFF, (port >> 8) & 0xFF, port & 0xFF, 0, 0, 0x1C, 0x20])   # map UDP, 7200 s
			_pmp.put_packet(m)
	while _pmp.get_available_packet_count() > 0:
		var b = _pmp.get_packet()
		if b.size() < 8 or b[0] != 0:
			continue
		var op = b[1]
		var rc = (b[2] << 8) | b[3]
		if op == 128 and rc == 0 and b.size() >= 12:
			_pmp_ext_ip = "%d.%d.%d.%d" % [b[8], b[9], b[10], b[11]]
		elif op == 129 and b.size() >= 16:
			if rc == 0:
				var ext_port = (b[14] << 8) | b[15]
				if not ok:
					_succeed("natpmp", _pmp_ext_ip, ext_port, "NAT-PMP 已映射 UDP %d -> %d（外网地址 %s）" % [port, ext_port, _pmp_ext_ip if _pmp_ext_ip != "" else "?"])
			else:
				info = _join(info, "NAT-PMP 被拒绝（%d）" % rc)
			_pmp_done = true
	if _pmp_tries >= 4 and _t > _pmp_next:
		_pmp_done = true
		if not ok:
			info = _join(info, "无 NAT-PMP 响应")


func _succeed(m: String, ext_ip: String, ext_port: int, text: String) -> void:
	ok = true
	method = m
	external_ip = ext_ip
	external_port = ext_port
	info = text
	if ext_ip != "" and is_private_v4(ext_ip):
		double_nat = true
		info += "；但路由器外网地址是私有/运营商内网地址 → 双重 NAT / 运营商级 NAT，映射对外网无效"


## The mapped external endpoint if it is usable from the internet, else "".
func usable_endpoint() -> String:
	if not ok or external_ip == "" or is_private_v4(external_ip):
		return ""
	return "%s:%d" % [external_ip, external_port]


## Removes the mapping (threaded, fire and forget).
func release() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	if _upnp_obj != null and method == "upnp":
		var u = _upnp_obj
		var p = port
		_upnp_obj = null
		var th = Thread.new()
		th.start(func(): u.delete_port_mapping(p, "UDP"))
		for old in _cleanup_threads.duplicate():
			if not old.is_alive():
				old.wait_to_finish()
				_cleanup_threads.erase(old)
		_cleanup_threads.append(th)
	if _pmp != null:
		_pmp.close()
		_pmp = null


static var _cleanup_threads: Array = []


static func _join(a: String, b: String) -> String:
	if b == "":
		return a
	return b if a == "" else a + "；" + b
