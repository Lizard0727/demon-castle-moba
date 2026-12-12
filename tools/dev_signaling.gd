class_name DevSignaling
extends RefCounted
## Local stand-in for the public PeerJS signaling server + a STUN server, for tests and offline dev.
## WebSocket (hand-rolled RFC 6455 server side) speaking the PeerJS cloud protocol subset: ?id= registration,
## OPEN / ID-TAKEN, relay of OFFER / ANSWER / CANDIDATE / LEAVE by "dst" (adds "src"), EXPIRE for unknown dst.
## UDP: RFC 5389 binding responses (XOR-MAPPED-ADDRESS = the sender's address as seen here).
## Usage: var s = DevSignaling.new(); s.start(ws_port, stun_port); call s.poll() every frame.
## Standalone: godot --headless --script res://tools/dev_signaling_server.gd -- --ws=9000 --stun=3478

var _tcp := TCPServer.new()
var _udp := PacketPeerUDP.new()
var _pending: Array = []             ## {"s": StreamPeerTCP, "buf": PackedByteArray}
var _clients: Dictionary = {}        ## id -> {"s": StreamPeerTCP, "buf": PackedByteArray}
var relayed: int = 0


func start(ws_port: int, stun_port: int, bind_ip: String = "127.0.0.1") -> bool:
	return _tcp.listen(ws_port, bind_ip) == OK and _udp.bind(stun_port, bind_ip) == OK


func stop() -> void:
	_tcp.stop()
	_udp.close()
	for c in _clients.values():
		c["s"].disconnect_from_host()
	_clients.clear()
	_pending.clear()


func poll() -> void:
	while _tcp.is_connection_available():
		_pending.append({"s": _tcp.take_connection(), "buf": PackedByteArray()})
	for p in _pending.duplicate():
		_poll_handshake(p)
	for id in _clients.keys():
		_poll_client(id)
	_poll_stun()


func _poll_stun() -> void:
	while _udp.get_available_packet_count() > 0:
		var pkt = _udp.get_packet()
		var ip = _udp.get_packet_ip()
		var port = _udp.get_packet_port()
		if pkt.size() < 20 or pkt[0] != 0x00 or pkt[1] != 0x01:
			continue
		var r = PackedByteArray([0x01, 0x01, 0x00, 0x0C, 0x21, 0x12, 0xA4, 0x42])
		r.append_array(pkt.slice(8, 20))
		r.append_array(PackedByteArray([0x00, 0x20, 0x00, 0x08, 0x00, 0x01, ((port >> 8) & 0xFF) ^ 0x21, (port & 0xFF) ^ 0x12]))
		var parts = ip.split(".")
		var x = [0x21, 0x12, 0xA4, 0x42]
		for i in 4:
			r.append(int(parts[i]) ^ x[i])
		_udp.set_dest_address(ip, port)
		_udp.put_packet(r)


func _poll_handshake(p: Dictionary) -> void:
	var s: StreamPeerTCP = p["s"]
	s.poll()
	if s.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		if s.get_status() == StreamPeerTCP.STATUS_ERROR or s.get_status() == StreamPeerTCP.STATUS_NONE:
			_pending.erase(p)
		return
	var n = s.get_available_bytes()
	if n > 0:
		p["buf"].append_array(s.get_data(n)[1])
	var txt: String = p["buf"].get_string_from_utf8()
	if not txt.contains("\r\n\r\n"):
		return
	_pending.erase(p)
	var line = txt.get_slice("\r\n", 0)          # GET /peerjs?key=..&id=..&token=.. HTTP/1.1
	var query = line.get_slice(" ", 1).get_slice("?", 1)
	var id = ""
	for kv in query.split("&"):
		if kv.begins_with("id="):
			id = kv.substr(3)
	var wskey = ""
	for l in txt.split("\r\n"):
		if l.to_lower().begins_with("sec-websocket-key:"):
			wskey = l.substr(18).strip_edges()
	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update((wskey + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").to_utf8_buffer())
	var accept = Marshalls.raw_to_base64(ctx.finish())
	s.put_data(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n" % accept).to_utf8_buffer())
	if id == "":
		s.disconnect_from_host()
		return
	if _clients.has(id):
		_send(s, {"type": "ID-TAKEN", "payload": {"msg": "ID `%s` is taken" % id}})
		s.disconnect_from_host()
		return
	_clients[id] = {"s": s, "buf": PackedByteArray()}
	_send(s, {"type": "OPEN"})


static func _frame(text: String) -> PackedByteArray:
	var d = text.to_utf8_buffer()
	var f = PackedByteArray([0x81])
	if d.size() < 126:
		f.append(d.size())
	else:
		f.append(126)
		f.append((d.size() >> 8) & 0xFF)
		f.append(d.size() & 0xFF)
	f.append_array(d)
	return f


func _send(s: StreamPeerTCP, msg: Dictionary) -> void:
	s.put_data(_frame(JSON.stringify(msg)))


func _poll_client(id: String) -> void:
	var c = _clients[id]
	var s: StreamPeerTCP = c["s"]
	s.poll()
	if s.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_clients.erase(id)
		return
	var n = s.get_available_bytes()
	if n > 0:
		c["buf"].append_array(s.get_data(n)[1])
	var b: PackedByteArray = c["buf"]
	while b.size() >= 2:
		var op = b[0] & 0x0F
		var masked = (b[1] & 0x80) != 0
		var len = b[1] & 0x7F
		var off = 2
		if len == 126:
			if b.size() < 4:
				break
			len = (b[2] << 8) | b[3]
			off = 4
		elif len == 127:
			s.disconnect_from_host()
			_clients.erase(id)
			return
		var need = off + (4 if masked else 0) + len
		if b.size() < need:
			break
		var payload = b.slice(off + (4 if masked else 0), need)
		if masked:
			for i in payload.size():
				payload[i] ^= b[off + (i % 4)]
		b = b.slice(need)
		if op == 0x8:
			s.disconnect_from_host()
			_clients.erase(id)
			return
		if op == 0x1:
			_on_text(id, payload.get_string_from_utf8())
	c["buf"] = b


func _on_text(id: String, text: String) -> void:
	var d = JSON.parse_string(text)
	if typeof(d) != TYPE_DICTIONARY:
		return
	var t = str(d.get("type", ""))
	if t in ["OFFER", "ANSWER", "CANDIDATE", "LEAVE"]:
		var dst = str(d.get("dst", ""))
		if _clients.has(dst):
			relayed += 1
			_send(_clients[dst]["s"], {"type": t, "src": id, "payload": d.get("payload", {})})
		else:
			_send(_clients[id]["s"], {"type": "EXPIRE", "src": dst})
