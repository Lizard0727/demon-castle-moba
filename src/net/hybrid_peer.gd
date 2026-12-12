class_name HybridPeer
extends MultiplayerPeerExtension
## Host-side MultiplayerPeer: the ENet UDP server (LAN / IP direct / UPnP / hole-punched clients) and, optionally, a
## RelayPeer (clients that could only reach us through the relay server) presented to SceneMultiplayer as ONE server
## with peer id 1. Packets are routed by destination id; broadcasts go to both. The relay can be attached after the
## room is already running (it registers in the background). NetSession also uses the helpers below instead of
## poking ENetPacketPeer directly (RTT, timeouts, kick), so the same code works for both kinds of clients.

var enet: ENetMultiplayerPeer = null
var relay: RelayPeer = null

var _target: int = 0
var _mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel: int = 0
var _closed: bool = false
var _relay_ids: Dictionary = {}


## Creates the ENet server. Returns the ENet error.
func create_server(port: int, max_clients: int) -> Error:
	enet = ENetMultiplayerPeer.new()
	var err = enet.create_server(port, max_clients)
	if err != OK:
		enet = null
		return err
	enet.peer_connected.connect(func(id: int): peer_connected.emit(id))
	enet.peer_disconnected.connect(func(id: int): peer_disconnected.emit(id))
	return OK


## Adds relay clients (the RelayPeer must be in host role).
func attach_relay(rp: RelayPeer) -> void:
	relay = rp
	rp.peer_connected.connect(func(id: int):
		_relay_ids[id] = true
		peer_connected.emit(id))
	rp.peer_disconnected.connect(func(id: int):
		_relay_ids.erase(id)
		peer_disconnected.emit(id))


## The ENet host socket (for punching / NAT keepalives), or null.
func enet_connection() -> ENetConnection:
	return enet.host if enet != null else null


func is_relay_peer(id: int) -> bool:
	return _relay_ids.has(id)


func relay_peer_count() -> int:
	return _relay_ids.size()


## Round trip to a client in ms (-1 unknown).
func peer_rtt(id: int) -> int:
	if _relay_ids.has(id):
		return relay.peer_rtt(id)
	var pp = enet.get_peer(id) if enet != null else null
	return int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if pp != null else -1


func set_peer_timeout(id: int, timeout_ms: int) -> void:
	if _relay_ids.has(id) or enet == null:
		return
	var pp = enet.get_peer(id)
	if pp != null:
		pp.set_timeout(32, 4000, timeout_ms)


## Disconnects a client after queued reliable packets (e.g. the h_closed reason) went out.
func kick_later(id: int) -> void:
	if _relay_ids.has(id):
		relay.disconnect_peer(id)
	elif enet != null:
		var pp = enet.get_peer(id)
		if pp != null:
			pp.peer_disconnect_later(0)


func _poll() -> void:
	if enet != null:
		enet.poll()
	if relay != null:
		relay.poll()


func _src():
	if enet != null and enet.get_available_packet_count() > 0:
		return enet
	if relay != null and relay.get_available_packet_count() > 0:
		return relay
	return null


func _get_available_packet_count() -> int:
	return (enet.get_available_packet_count() if enet != null else 0) + (relay.get_available_packet_count() if relay != null else 0)


func _get_packet_peer() -> int:
	var s = _src()
	return s.get_packet_peer() if s != null else 0


func _get_packet_channel() -> int:
	var s = _src()
	return s.get_packet_channel() if s != null else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	var s = _src()
	return s.get_packet_mode() if s != null else MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_packet_script() -> PackedByteArray:
	var s = _src()
	return s.get_packet() if s != null else PackedByteArray()


func _send_via(p: MultiplayerPeer, target: int, buf: PackedByteArray) -> Error:
	p.transfer_channel = _channel
	p.transfer_mode = _mode
	p.set_target_peer(target)
	return p.put_packet(buf)


func _put_packet_script(buf: PackedByteArray) -> Error:
	if _target > 0:
		if _relay_ids.has(_target):
			return _send_via(relay, _target, buf)
		return _send_via(enet, _target, buf) if enet != null else ERR_UNAVAILABLE
	var err = OK
	if enet != null:
		err = _send_via(enet, _target, buf)   # 0 = all ENet peers; -id excludes id (harmless if id is a relay peer)
	if relay != null and not _relay_ids.is_empty():
		var e2 = _send_via(relay, _target, buf)
		if err == OK:
			err = e2
	return err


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
	return true


func _get_unique_id() -> int:
	return 1


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return MultiplayerPeer.CONNECTION_DISCONNECTED if _closed else MultiplayerPeer.CONNECTION_CONNECTED


func _is_server_relay_supported() -> bool:
	return false


func _close() -> void:
	_closed = true
	if enet != null:
		enet.close()
	if relay != null:
		relay.close()
	_relay_ids.clear()


func _disconnect_peer(p: int, force: bool) -> void:
	if _relay_ids.has(p):
		relay.disconnect_peer(p, force)
	elif enet != null:
		enet.disconnect_peer(p, force)


func _is_refusing_new_connections() -> bool:
	return enet.refuse_new_connections if enet != null else false


func _set_refuse_new_connections(e: bool) -> void:
	if enet != null:
		enet.refuse_new_connections = e
