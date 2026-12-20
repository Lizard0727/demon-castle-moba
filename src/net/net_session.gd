class_name NetSession
extends Node
## Peer-to-peer online session (ENetMultiplayerPeer, no dedicated server): one player HOSTS, others JOIN by IP:port.
## Owns the connection, the lobby roster, hero picks, MatchConfig distribution, the RPC transport and ping.
## The node always lives at /root/NetSession so RPC paths match on every peer (see NetSession.shared()).
## Match-time logic lives in NetHost (host side) and ClientArena (client side); this class only transports.
## Design: docs/netplay.md.

enum Role { NONE, HOST, CLIENT }

signal connected_ok                      ## client: handshake finished, we have a slot
signal connect_failed(reason: String)    ## client: could not join
signal session_closed(reason: String)    ## client: lost the host / kicked; host: never
signal roster_changed
signal match_starting(config: Dictionary)
signal command_received(slot: int, cmd: Dictionary)   ## host: a validated-by-rate-limit client command (NetHost checks semantics)
signal peer_left(slot: int)              ## host: a human dropped (lobby: slot reopened; match: NetHost hands the hero to AI)
signal match_ready_changed               ## host: a client reported its replica is built
signal snapshot_received(bytes: PackedByteArray)
signal events_received(events: Array)
signal match_end_received(result: Dictionary)
signal notice_received(text: String)
signal lobby_chat(who: String, text: String)
signal room_phase(text: String)          ## room-code mode: connection phase text for the UI
signal room_ready(code: String)          ## host: room registered, share the code
signal room_failed(msg: String)          ## room-code mode: could not create / reach the room
signal party_changed                     ## 组队: party flag / phase / mode changed (party_h_state), see docs/netplay.md "Party"
signal draft_changed                     ## 组队 hero select: draft_state changed (PartyDraft on the host, party_h_draft on members)
signal draft_error(text: String)         ## 组队 hero select: our own action was refused (shown as a toast)

const NODE_NAME := "NetSession"
const TEAM_SIZE := 5

var role: int = Role.NONE
var my_name: String = "玩家"
var my_slot: int = -1
var map_id: String = "classic"
var state: String = "idle"          ## idle | lobby | match
var roster: Array = []              ## 10 dicts: slot, team, kind (open|bot|human), peer, name, hero, ready, ping
var ping_ms: int = -1               ## client: round trip to the host; host: worst client ping
var auto_learn: bool = true
var last_error: String = ""
var violations: Dictionary = {}     ## peer -> rate-limit violations
var match_ready: Dictionary = {}    ## host: peer -> true once the client built its replica
var host_config: Dictionary = {}
## 组队 (party): a room-code room whose humans all play on team 0 and queue together for 5v5 匹配 / 排位赛.
## party_info = {"phase": "idle" | "queue" | "pick", "mode": "5v5" | "ranked", "map": map id}; the host owns it.
var party: bool = false
var party_info: Dictionary = {"phase": "idle", "mode": "5v5", "map": "classic"}
const PARTY_MAX := 5
## 组队 hero select (host: the authoritative PartyDraft; everyone: draft_state = what this player may see).
var draft: PartyDraft = null
var draft_state: Dictionary = {}
var draft_time_scale: float = 1.0       ## tests: >1 runs the pick timers faster (host)
var _draft_sync_t: float = 0.0
var _draft_rev: int = -1

var room: RoomLink = null           ## room-code rendezvous (STUN + signaling + hole punching), see room_link.gd
var room_code: String = ""
var room_password: String = ""
var diag: NetDiag = NetDiag.new()   ## connection diagnostics (连接诊断 panel), see net_diag.gd
var _connect_limit: float = 6.0
var _via_room: bool = false
var _peer: MultiplayerPeer = null      ## host: HybridPeer (ENet server + relay); client: ENetMultiplayerPeer or RelayPeer
var _peer_slot: Dictionary = {}     ## host: peer id -> slot
var _connecting: bool = false
var _connect_t: float = 0.0
var _ping_t: float = 0.0
var _bucket: Dictionary = {}        ## host: peer -> {tokens, t}
var _chat_t: Dictionary = {}


## The shared instance (created on first use, parented to the root so paths agree between processes).
static func shared(tree: SceneTree) -> NetSession:
	var n = tree.root.get_node_or_null(NODE_NAME)
	if n == null:
		n = NetSession.new()
		n.name = NODE_NAME
		if tree.root.is_node_ready():
			tree.root.add_child.call_deferred(n)
		else:
			tree.root.add_child(n)
	return n


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_host() -> bool:
	return role == Role.HOST


func is_client() -> bool:
	return role == Role.CLIENT


func is_active() -> bool:
	return role != Role.NONE


# ------------------------------------------------------------------------------------------------ host / join / leave

static func local_ips() -> Array:
	var out = []
	for a in IP.get_local_addresses():
		var s = str(a)
		if s.count(".") == 3 and not s.begins_with("127.") and not s.begins_with("169.254."):
			out.append(s)
	return out


static func sanitize_name(raw: String) -> String:
	var s = ""
	for ch in raw.strip_edges():
		var code = ch.unicode_at(0)
		if code >= 32 and code != 127 and ch != "[" and ch != "]":
			s += ch
	s = s.substr(0, int(NetConfig.value("lobby_name_max", 12)))
	return s if s != "" else "玩家"


## Opens a room. Returns "" on success or an error text.
func host(port: int, player_name: String, p_map: String = "classic") -> String:
	leave()
	diag.begin("ip_host", "IP 直连房间，端口 %d" % port)
	var err = _host_enet(port, player_name, p_map)
	if err != "":
		diag.error("enet", err)
		diag.set_fact("failure", err)
	else:
		diag.set_fact("local", "%s  UDP 端口 %d" % ["、".join(local_ips()), port])
		diag.set_fact("method", "IP 直连（等待玩家连接 UDP %d；外网需端口转发 / Tailscale）" % port)
		diag.add("enet", "ENet 服务器已监听 UDP %d" % port)
	return err


## Opens a room reachable by ROOM CODE across NATs (asynchronous: room_phase / room_ready / room_failed).
## p_pass: optional room password (checked by the host for direct joins and by the relay server for relay joins).
func host_room(port: int, player_name: String, p_map: String = "classic", p_pass: String = "") -> String:
	leave()
	_via_room = true
	room = RoomLink.new()
	room.diag = diag
	room.phase.connect(func(t: String): room_phase.emit(t))
	room.failed.connect(_on_room_failed)
	room.host_ready.connect(func(code: String):
		room.release_socket()          # ENet must own the port that STUN measured
		var err = _host_enet(room.port, player_name, p_map)
		if err != "":
			room.stop()
			_on_room_failed(err)
			return
		room_code = code
		room_password = p_pass
		room.set_hybrid(_peer as HybridPeer)
		diag.set_fact("method", "等待玩家（直连 UDP %d%s）" % [room.port, " + 中继" if room.can_relay() else ""])
		room_ready.emit(code))
	var e = room.start_host(port, p_pass)
	if e != "":
		room = null
		_via_room = false
		last_error = e
	return e


## Opens a 组队 party: a room-code room (asynchronous like host_room) where every member joins team 0.
func host_party(player_name: String, p_map: String = "classic") -> String:
	var err = host_room(0, player_name, p_map, "")
	if err == "":
		party = true
		party_info = {"phase": "idle", "mode": "5v5", "map": p_map if MapData.MAPS.has(p_map) else "classic"}
	return err


## True while we are in a 组队 party (host or member, connected).
func in_party() -> bool:
	return party and role != Role.NONE


## True while host_party() is still registering the room (no roster yet).
func party_creating() -> bool:
	return party and role == Role.NONE and room != null and room.is_host


## Party leader = the room host.
func party_leader_name() -> String:
	return str(roster[0]["name"]) if not roster.is_empty() else ""


## Joins by ROOM CODE across NATs (asynchronous: room_phase, then connected_ok / connect_failed).
## Runs the connection ladder (direct candidates / hole punching, relay fallback): see room_link.gd.
func join_room(code: String, player_name: String, p_pass: String = "") -> String:
	leave()
	_via_room = true
	room = RoomLink.new()
	room.diag = diag
	room.phase.connect(func(t: String): room_phase.emit(t))
	room.failed.connect(_on_room_failed)
	room.join_ready.connect(func(ip: String, port: int, local_port: int):
		diag.add("enet", "ENet 连接 %s:%d（本地端口 %d）" % [ip, port, local_port])
		var err = _join_enet(ip, port, player_name, local_port)
		if err != "":
			if room != null and room.can_relay():
				room.direct_failed(err)
			else:
				_on_room_failed(err)
		else:
			_connect_limit = float(NetConfig.room("enet_handshake_secs", 4.0)))
	room.use_relay.connect(func(rp: RelayPeer): _join_relay(rp, player_name, code, p_pass))
	var e = room.start_join(code, p_pass)
	if e != "":
		room = null
		_via_room = false
		last_error = e
	else:
		room_code = RoomLink.normalize_code(code)     # clients show / share it too (邀请好友)
		room_password = p_pass
	return e


## Client: switch the session to the relay transport (RoomLink found no direct path).
func _join_relay(rp: RelayPeer, player_name: String, code: String, p_pass: String) -> void:
	if _peer != null:
		_peer.close()
		_peer = null
		multiplayer.multiplayer_peer = null
	rp.failed.connect(func(reason: String, _c: String):
		if _peer == rp:
			diag.error("relay", reason)
			if _connecting:
				_connecting = false
				_on_room_failed("中继连接失败：" + reason))
	rp.joined_room.connect(func(id: int):
		diag.add("relay", "已作为中继成员加入（id %d），中继延迟 %d ms" % [id, rp.relay_rtt_ms])
		if room != null:
			room.relay_joined())
	rp.join_room(RoomLink.normalize_code(code), RoomLink.pass_hash(RoomLink.normalize_code(code), p_pass))
	_peer = rp
	multiplayer.multiplayer_peer = rp
	role = Role.CLIENT
	state = "lobby"
	my_name = sanitize_name(player_name)
	my_slot = -1
	_connecting = true
	_connect_t = 0.0
	_connect_limit = float(NetConfig.room("relay_join_secs", 10.0))
	roster = []


## How this client is connected: "relay", "direct" or "" (host / not connected).
func transport() -> String:
	if _peer is RelayPeer:
		return "relay"
	if _peer is ENetMultiplayerPeer:
		return "direct"
	return ""


func _on_room_failed(msg: String) -> void:
	last_error = msg
	if str(diag.fact("failure")) == "":
		diag.set_fact("failure", msg)
	var was_host = (room != null and room.is_host) or role == Role.HOST
	leave()
	if was_host:
		room_failed.emit(msg)
	else:
		connect_failed.emit(msg)
		room_failed.emit(msg)


func _host_enet(port: int, player_name: String, p_map: String) -> String:
	var hp = HybridPeer.new()
	_peer = hp
	var err = hp.create_server(port, int(NetConfig.value("max_players", 10)) - 1)
	if err != OK:
		_peer = null
		last_error = "无法监听端口 %d（可能已被占用）" % port
		return last_error
	multiplayer.multiplayer_peer = _peer
	role = Role.HOST
	state = "lobby"
	my_name = sanitize_name(player_name)
	map_id = p_map if MapData.MAPS.has(p_map) else "classic"
	my_slot = 0
	_peer_slot.clear()
	match_ready.clear()
	violations.clear()
	roster = []
	for s in range(TEAM_SIZE * 2):
		roster.append({"slot": s, "team": s / TEAM_SIZE, "kind": "open", "peer": 0, "name": "", "hero": "", "ready": false, "ping": -1})
	var me = roster[0]
	me["kind"] = "human"
	me["peer"] = 1
	me["name"] = my_name
	me["ready"] = true
	roster_changed.emit()
	return ""


## Joins a room (asynchronous: watch connected_ok / connect_failed).
func join(ip: String, port: int, player_name: String) -> String:
	leave()
	diag.begin("ip_join", "IP 直连 %s:%d" % [ip.strip_edges(), port])
	diag.set_fact("local", "、".join(local_ips()))
	var err = _join_enet(ip, port, player_name, 0)
	if err != "":
		diag.error("enet", err)
		diag.set_fact("failure", err)
	else:
		diag.add("enet", "ENet 连接 %s:%d …" % [ip.strip_edges(), port])
		_connect_limit = float(NetConfig.value("connect_timeout", 6.0))
	return err


func _join_enet(ip: String, port: int, player_name: String, local_port: int) -> String:
	ip = ip.strip_edges()
	if ip == "" or port <= 0 or port > 65535:
		last_error = "地址或端口无效"
		return last_error
	_peer = ENetMultiplayerPeer.new()
	var err = _peer.create_client(ip, port, 0, 0, 0, local_port)
	if err != OK:
		_peer = null
		last_error = "无法发起连接（%s）" % error_string(err)
		return last_error
	multiplayer.multiplayer_peer = _peer
	role = Role.CLIENT
	state = "lobby"
	my_name = sanitize_name(player_name)
	my_slot = -1
	_connecting = true
	_connect_t = 0.0
	roster = []
	return ""


## Leaves the room / closes it (host). Safe to call in any state.
func leave() -> void:
	if room != null:
		room.stop()
	room = null
	room_code = ""
	room_password = ""
	_via_room = false
	if _peer != null:
		_peer.close()
	_peer = null
	if is_inside_tree() and multiplayer.multiplayer_peer != null:   # may run before the deferred add to /root
		multiplayer.multiplayer_peer = null
	role = Role.NONE
	state = "idle"
	_connecting = false
	my_slot = -1
	ping_ms = -1
	roster = []
	_peer_slot.clear()
	match_ready.clear()
	_bucket.clear()
	party = false
	party_info = {"phase": "idle", "mode": "5v5", "map": "classic"}
	draft = null
	draft_state = {}


func _process(delta: float) -> void:
	if room != null:
		room.poll(delta)
	if role == Role.CLIENT:
		if _connecting:
			_connect_t += delta
			if _connect_t > _connect_limit:
				if _via_room and _peer is ENetMultiplayerPeer and room != null and room.can_relay():
					_connecting = false
					room.direct_failed("ENet 握手超时（%.0f 秒）" % _connect_limit)
					return
				_connecting = false
				var msg = "连接超时：请检查 IP、端口、防火墙或端口转发"
				if _via_room:
					msg = ("中继加入超时" if _peer is RelayPeer else "打洞后握手超时：对方网络可能是对称型 NAT / 运营商大内网") + "，详见“连接诊断”"
				diag.error("timeout", msg)
				diag.set_fact("failure", msg)
				leave()
				connect_failed.emit(msg)
				return
		elif _peer != null:
			_ping_t -= delta
			if _ping_t <= 0.0:
				_ping_t = float(NetConfig.value("ping_interval", 1.0))
				rpc_id(1, "c_ping", Time.get_ticks_msec())
	elif role == Role.HOST:
		_ping_t -= delta
		if _ping_t <= 0.0:
			_ping_t = float(NetConfig.value("ping_interval", 1.0))
			_update_host_pings()
		_draft_tick(delta)


func _update_host_pings() -> void:
	var worst = -1
	var changed = false
	for e in roster:
		if e["kind"] == "human" and int(e["peer"]) > 1 and _peer != null:
			var rtt = (_peer as HybridPeer).peer_rtt(int(e["peer"])) if _peer is HybridPeer else -1
			if rtt >= 0:
				if abs(rtt - int(e["ping"])) >= 5:
					changed = true
				e["ping"] = rtt
				worst = maxi(worst, rtt)
	ping_ms = worst
	if changed and state == "lobby":
		_broadcast_roster()


# ------------------------------------------------------------------------------------------------ connection callbacks

func _on_peer_connected(id: int) -> void:
	if role == Role.HOST and _peer is HybridPeer:
		(_peer as HybridPeer).set_peer_timeout(id, int(NetConfig.value("peer_timeout_ms", 8000)))


func _on_peer_disconnected(id: int) -> void:
	if role != Role.HOST:
		return
	_bucket.erase(id)
	match_ready.erase(id)
	if not _peer_slot.has(id):
		return
	var slot = int(_peer_slot[id])
	_peer_slot.erase(id)
	var e = roster[slot]
	e.erase("rank")
	if state == "lobby":
		e["kind"] = "open"
		e["peer"] = 0
		e["name"] = ""
		e["hero"] = ""
		e["ready"] = false
		e["ping"] = -1
		e.erase("runes")
		if party and str(party_info.get("phase", "idle")) == "pick":
			var rng = RandomNumberGenerator.new()
			rng.randomize()
			var names = []
			for o in roster:
				if o["kind"] != "open":
					names.append(str(o["name"]))
			e["kind"] = "bot"          # left during hero select: an AI takes the seat
			e["name"] = BotNames.generate(rng, names)
			e["ai_level"] = MatchBuilder.weighted_ai_level(rng)
			if draft != null:
				draft.make_bot(slot, str(e["ai_level"]))
	else:
		e["kind"] = "bot"
		e["peer"] = 0
	peer_left.emit(slot)
	roster_changed.emit()
	if state == "lobby":
		_broadcast_roster()


func _on_connected_to_server() -> void:
	_connecting = false
	if _via_room:
		if room != null and _peer is ENetMultiplayerPeer:
			room.direct_connected()
		room_phase.emit("已连接")
	elif diag.kind == "ip_join":
		diag.set_fact("method", "IP 直连")
		diag.add("done", "已连接")
	if _peer is ENetMultiplayerPeer:
		var pp = (_peer as ENetMultiplayerPeer).get_peer(1)
		if pp != null:
			pp.set_timeout(32, 4000, int(NetConfig.value("peer_timeout_ms", 8000)))
	rpc_id(1, "c_hello", my_name, int(NetConfig.value("protocol_version", 1)), auto_learn)
	rpc_id(1, "c_set_runes", ProfileStore.shared().rune_loadout())   # 铭文徽记 (src/meta/runes.gd)


func _on_connection_failed() -> void:
	_connecting = false
	if _via_room and _peer is ENetMultiplayerPeer and room != null and room.can_relay():
		room.direct_failed("ENet 握手失败")
		return
	var why = "打洞失败：对方网络可能是对称型 NAT / 运营商大内网（详见“连接诊断”）" if _via_room else "连接失败：找不到房主（检查 IP / 端口 / 防火墙）"
	diag.error("enet", why)
	diag.set_fact("failure", why)
	leave()
	connect_failed.emit(why)


func _on_server_disconnected() -> void:
	var was_match = state == "match"
	leave()
	session_closed.emit("与房主的连接已断开" + ("，本局无法继续" if was_match else ""))


# ------------------------------------------------------------------------------------------------ lobby: host API

func slot_of_peer(peer_id: int) -> int:
	return int(_peer_slot.get(peer_id, -1))


func humans() -> Array:
	var out = []
	for e in roster:
		if e["kind"] == "human":
			out.append(e)
	return out


func human_count() -> int:
	return humans().size()


func _team_humans(team: int) -> int:
	var n = 0
	for e in roster:
		if e["kind"] == "human" and int(e["team"]) == team:
			n += 1
	return n


func _first_open_slot() -> int:
	if party:        # party: team 0 only (PARTY_MAX players), the rest is filled with AI when the party queues
		for s in range(PARTY_MAX):
			if roster[s]["kind"] == "open":
				return s
		return -1
	var order = [0, 1] if _team_humans(0) <= _team_humans(1) else [1, 0]
	for t in order:
		for s in range(TEAM_SIZE):
			if roster[t * TEAM_SIZE + s]["kind"] == "open":
				return t * TEAM_SIZE + s
	return -1


## Host: toggles an empty slot between 空位 (a human may take it) and 机器人.
func host_toggle_slot(slot: int) -> void:
	if role != Role.HOST or state != "lobby" or slot <= 0 or slot >= roster.size():
		return
	var e = roster[slot]
	if e["kind"] == "open":
		e["kind"] = "bot"
		e["name"] = ""
	elif e["kind"] == "bot":
		e["kind"] = "open"
	_after_roster_edit()


func host_fill_bots() -> void:
	if role != Role.HOST or state != "lobby":
		return
	for e in roster:
		if e["kind"] == "open":
			e["kind"] = "bot"
	_after_roster_edit()


func host_kick(slot: int) -> void:
	if role != Role.HOST or slot <= 0 or slot >= roster.size() or roster[slot]["kind"] != "human":
		return
	var pid = int(roster[slot]["peer"])
	rpc_id(pid, "h_closed", "你被房主移出了房间")
	if _peer is HybridPeer:
		(_peer as HybridPeer).kick_later(pid)


func host_set_map(id: String) -> void:
	if role != Role.HOST or state != "lobby" or not MapData.MAPS.has(id):
		return
	map_id = id
	_after_roster_edit()


func _after_roster_edit() -> void:
	roster_changed.emit()
	_broadcast_roster()


func _broadcast_roster() -> void:
	if role != Role.HOST or _peer == null:
		return
	for pid in _peer_slot.keys():
		if int(pid) > 1:
			rpc_id(int(pid), "h_roster", roster_for(int(_peer_slot[pid])), map_id, int(_peer_slot[pid]))


## 匹配 rule: a player sees only teammates' heroes before the match; enemy picks read "?" (picked) or "" (not yet) and
## are revealed on the loading screen.
func roster_for(slot: int) -> Array:
	var team = int(roster[slot]["team"]) if slot >= 0 and slot < roster.size() else -1
	return DraftRules.masked_for("5v5", roster, team)


## Pick my hero (host: applies locally; client: asks the host). Same-team duplicates are refused by the host.
func set_my_hero(hero_id: String) -> void:
	if drafting():
		draft_action("select", hero_id)
		return
	if role == Role.HOST:
		_apply_hero(0, hero_id)
	elif role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_set_hero", hero_id)


func set_my_ready(on: bool) -> void:
	if drafting():
		if on:
			draft_action("lock")      # 组队 hero select: 准备 = lock the selected hero
		return
	if role == Role.HOST:
		roster[0]["ready"] = true
	elif role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_set_ready", on)


func request_slot(slot: int) -> void:
	if role == Role.HOST:
		_apply_move(0, slot)
	elif role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_set_slot", slot)


func send_lobby_chat(text: String) -> void:
	text = text.strip_edges().substr(0, int(NetConfig.ac("max_chat_len", 80)))
	if text == "":
		return
	if role == Role.HOST:
		_relay_lobby_chat(my_name, text)
	elif role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_lobby_chat", text)


func hero_taken(team: int, hero_id: String, except_slot: int) -> bool:
	for e in roster:
		if e["kind"] == "human" and int(e["team"]) == team and int(e["slot"]) != except_slot and e["hero"] == hero_id:
			return true
	return false


func _apply_hero(slot: int, hero_id: String) -> void:
	var e = roster[slot]
	if hero_id != "" and (MetaData.hero(hero_id).is_empty() or hero_taken(int(e["team"]), hero_id, slot)):
		return
	e["hero"] = hero_id
	if slot != 0:
		e["ready"] = false
	_after_roster_edit()


func _apply_move(slot: int, target: int) -> void:
	if state != "lobby" or target < 0 or target >= roster.size() or roster[target]["kind"] != "open" or roster[slot]["kind"] != "human":
		return
	var src = roster[slot]
	var dst = roster[target]
	for k in ["kind", "peer", "name", "hero", "ready", "ping"]:
		dst[k] = src[k]
	dst["runes"] = src.get("runes", {})
	src.erase("runes")
	if int(dst["team"]) != int(src["team"]) and hero_taken(int(dst["team"]), str(dst["hero"]), target):
		dst["hero"] = ""
	src["kind"] = "open"
	src["peer"] = 0
	src["name"] = ""
	src["hero"] = ""
	src["ready"] = false
	src["ping"] = -1
	if int(dst["peer"]) == 1:
		my_slot = target
	_peer_slot[int(dst["peer"])] = target
	_after_roster_edit()
	if int(dst["peer"]) > 1:
		rpc_id(int(dst["peer"]), "h_roster", roster, map_id, target)


func can_start() -> String:
	if role != Role.HOST or state != "lobby":
		return "不是房主"
	if party and str(party_info.get("phase", "")) != "pick":
		return "队伍还没有找到对局"
	if party and draft != null:
		return "" if draft.done() else "选人还没有结束"
	if roster[0]["hero"] == "":
		return "请先选择你的英雄"
	for e in roster:
		if e["kind"] == "human" and int(e["peer"]) > 1 and not bool(e["ready"]):
			return "有玩家尚未准备"
	return ""


## Host: fills empty slots with bots, builds the MatchConfig and tells everyone to start. Returns "" or an error.
func host_start() -> String:
	var why = can_start()
	if why != "":
		return why
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	var taken = [[], []]
	for e in roster:
		if e["kind"] == "human" and e["hero"] != "":
			taken[int(e["team"])].append(e["hero"])
	var used = []
	for e in roster:
		if e["kind"] == "human" or (party and e["kind"] == "bot" and str(e["name"]) != ""):
			used.append(e["name"])
	var players = []
	var dr = draft if party and draft != null and draft.done() else null
	if dr != null:
		taken = [dr._team_heroes(0), dr._team_heroes(1)]
	for e in roster:
		var t = int(e["team"])
		var p = {"slot": int(e["slot"]), "team": t, "name": "", "hero": "", "is_player": false, "ai_level": "", "spells": ["flash", "ignite"]}
		if dr != null and dr.heroes.has(int(e["slot"])):
			e["hero"] = str(dr.heroes[int(e["slot"])])
		if e["kind"] == "human":
			p["name"] = str(e["name"])
			var h = str(e["hero"])
			if h == "":
				h = MatchBuilder.pick_bot_hero(rng, taken[t])
				taken[t].append(h)
			p["hero"] = h
			p["spells"] = SummonerSpells.fix_choice(["flash", "barrier"], MetaData.hero(h), rng)   # rooms have no spell picker yet
			p["is_player"] = int(e["peer"]) == 1
			p["remote"] = int(e["peer"]) != 1
			p["auto_learn"] = bool(e.get("auto_learn", true))
			if int(e["peer"]) != 1 and e.get("runes", null) is Dictionary and not (e["runes"] as Dictionary).is_empty():
				p["runes"] = (e["runes"] as Dictionary).duplicate(true)
		else:
			e["kind"] = "bot"
			var h2 = str(e["hero"]) if dr != null and str(e["hero"]) != "" else MatchBuilder.pick_bot_hero(rng, taken[t])
			if dr == null:
				taken[t].append(h2)
			p["hero"] = h2
			if party and str(e["name"]) != "":       # 组队: names / levels drawn when the queue found the match
				p["name"] = str(e["name"])
			else:
				p["name"] = MatchBuilder.random_name(rng, used)
				used.append(p["name"])
			var lv = str(e.get("ai_level", ""))
			p["ai_level"] = lv if party and not MetaData.ai_level(lv).is_empty() else MatchBuilder.weighted_ai_level(rng)
			p["spells"] = MatchBuilder.random_spells(rng)
			p["runes"] = MatchBuilder.bot_runes(str(p["ai_level"]), rng.randi(), int(p["slot"]))
		if dr != null and dr.spells.has(int(e["slot"])):
			p["spells"] = (dr.spells[int(e["slot"])] as Array).duplicate()
		players.append(p)
	var mode = str(party_info.get("mode", "5v5")) if party else "5v5"
	host_config = {"mode": mode, "player_slot": 0, "players": players, "seed": rng.randi(), "map": map_id, "online": true}
	for p in players:   # the host's own runes now (MetaFlow adds them again only when missing), so the bot cap sees every human
		if bool(p.get("is_player", false)) and not (p.get("runes", null) is Dictionary):
			p["runes"] = ProfileStore.shared().rune_loadout()
	MatchBuilder.cap_bot_runes(host_config)   # bots: at most the highest human lane rune level in the room + 5
	if party:
		host_config["party"] = true
		host_config["bans"] = dr.bans.duplicate(true) if dr != null else [[], []]
		if dr != null:
			host_config["seat_order"] = dr.seats.duplicate(true)
		var info = party_info.duplicate()
		info["phase"] = "game"
		_set_party(info)
	state = "match"
	match_ready.clear()
	for e in roster:
		if e["kind"] == "human" and int(e["peer"]) > 1:
			var cfg = client_config(int(e["slot"]))
			rpc_id(int(e["peer"]), "h_start", cfg)
	match_starting.emit(host_config)
	return ""


# ------------------------------------------------------------------------------------------------ 组队 (party): host API

## Host: 组队 -> 开始匹配 / 开始排位. Everyone in the party sees the queue. Returns "" or an error.
func party_queue(mode: String, p_map: String = "") -> String:
	if role != Role.HOST or not party or state != "lobby":
		return "只有队长可以开始"
	if not mode in ["5v5", "ranked"]:
		return "未知模式"
	if MapData.MAPS.has(p_map):
		map_id = p_map
	_set_party({"phase": "queue", "mode": mode, "map": map_id})
	_after_roster_edit()
	return ""


## Host: the queue found a match: every free slot becomes an AI player with a player-like name (BotNames), all humans
## pick heroes again. `levels` = {slot: ai level id} (排位: Ranked.ai_levels_for); missing slots get a weighted level.
func party_pick(levels: Dictionary = {}, seed_value: int = -1) -> void:
	if role != Role.HOST or not party or state != "lobby":
		return
	var rng = RandomNumberGenerator.new()
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	var used = []
	for e in roster:
		if e["kind"] == "human":
			used.append(str(e["name"]))
			e["hero"] = ""
			e["ready"] = int(e["peer"]) == 1
	for e in roster:
		if e["kind"] != "human":
			e["kind"] = "bot"
			e["peer"] = 0
			e["name"] = BotNames.generate(rng, used)
			used.append(e["name"])
			var lv = str(levels.get(int(e["slot"]), levels.get(str(e["slot"]), "")))
			e["ai_level"] = lv if not MetaData.ai_level(lv).is_empty() else MatchBuilder.weighted_ai_level(rng)
			e["hero"] = ""
			e["ready"] = false
	draft = PartyDraft.new()
	draft.setup(str(party_info.get("mode", "5v5")), party_top_tier(), rng.randi(), roster)
	_draft_rev = -1
	_set_party({"phase": "pick", "mode": str(party_info.get("mode", "5v5")), "map": map_id})
	_after_roster_edit()
	_draft_broadcast()


## Host: back to 组队 (queue cancelled, or after the result screen): AI slots open again, humans unready.
func party_reset() -> void:
	if role != Role.HOST or not party:
		return
	state = "lobby"
	match_ready.clear()
	for e in roster:
		if e["kind"] == "human":
			e["hero"] = ""
			e["ready"] = int(e["peer"]) == 1
		else:
			e["kind"] = "open"
			e["peer"] = 0
			e["name"] = ""
			e["hero"] = ""
			e["ready"] = false
			e.erase("ai_level")
	draft = null
	draft_state = {}
	_draft_broadcast()
	_set_party({"phase": "idle", "mode": str(party_info.get("mode", "5v5")), "map": map_id})
	_after_roster_edit()


# ------------------------------------------------------------------------------------------------ 组队 hero select (draft)

## True while the 组队 hero select runs (PartyDraft on the host, its state on members).
func drafting() -> bool:
	return party and not draft_state.is_empty() and str(draft_state.get("phase", "done")) != "done" and state == "lobby"


## My action in the party draft: "select" a hero (pre-select) or "lock" it (ranked ban turn: ban it).
func draft_action(what: String, hero_id: String = "") -> void:
	if role == Role.HOST:
		if draft == null:
			return
		var err = draft.act(0, what, hero_id)
		if err != "":
			draft_error.emit(err)
		_draft_broadcast()
	elif role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_draft_act", what, hero_id)


## My two summoner spells in the party draft.
func draft_set_spells(arr: Array) -> void:
	if role == Role.HOST:
		if draft == null:
			return
		var err = draft.set_spells(0, arr)
		if err != "":
			draft_error.emit(err)
		_draft_broadcast()
	elif role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_draft_spells", arr)


func _draft_tick(delta: float) -> void:
	if draft == null or not party or state != "lobby":
		return
	var changed = draft.tick(delta * draft_time_scale)
	_draft_sync_t -= delta
	if changed or _draft_sync_t <= 0.0:
		_draft_broadcast()
	if draft.done():
		var err = host_start()
		if err != "":
			push_warning("party draft finished but the match could not start: " + err)
			draft = null


## Host: sends each member the draft as that member may see it (DraftRules) and updates its own view.
func _draft_broadcast() -> void:
	if role != Role.HOST:
		return
	_draft_sync_t = 0.5
	var my_team = int(roster[0]["team"]) if not roster.is_empty() else 0
	draft_state = draft.state_for(my_team) if draft != null else {}
	for pid in _peer_slot.keys():
		if int(pid) > 1:
			var sl = int(_peer_slot[pid])
			var st = draft.state_for(int(roster[sl]["team"])) if draft != null else {}
			rpc_id(int(pid), "party_h_draft", st)
	draft_changed.emit()


func _set_party(info: Dictionary) -> void:
	party_info = info
	for pid in _peer_slot.keys():
		if int(pid) > 1:
			rpc_id(int(pid), "party_h_state", true, info)
	party_changed.emit()


## Ranked eligibility of a member, {"ok", "tier", "text"} (排位 needs everyone to pass the hero-count gate).
func set_my_party_info(info: Dictionary) -> void:
	if role == Role.HOST:
		if not roster.is_empty():
			roster[0]["rank"] = _clean_rank(info)
			_after_roster_edit()
	elif role == Role.CLIENT and _peer != null:
		rpc_id(1, "party_c_info", info)


static func _clean_rank(info: Dictionary) -> Dictionary:
	return {"ok": bool(info.get("ok", true)), "tier": clampi(int(info.get("tier", 0)), 0, 30), "text": str(info.get("text", "")).substr(0, 16)}


## "" when every member may play 排位, else the first member (name) who may not.
func party_rank_blocker() -> String:
	for e in roster:
		if e["kind"] == "human" and not bool((e.get("rank", {}) as Dictionary).get("ok", true)):
			return str(e["name"])
	return ""


## Highest ranked tier in the party (排位 opponents scale with it).
func party_top_tier() -> int:
	var t = 0
	for e in roster:
		if e["kind"] == "human":
			t = maxi(t, int((e.get("rank", {}) as Dictionary).get("tier", 0)))
	return t


## The MatchConfig a given client receives: only its own slot is_player, no remote flags.
func client_config(slot: int) -> Dictionary:
	var cfg = host_config.duplicate(true)
	cfg["player_slot"] = slot
	for p in cfg["players"]:
		p["is_player"] = int(p["slot"]) == slot
		p.erase("remote")
		p.erase("auto_learn")
	return cfg


# ------------------------------------------------------------------------------------------------ host -> clients transport

func send_snapshot(bytes: PackedByteArray) -> void:
	for pid in match_ready.keys():
		rpc_id(int(pid), "h_snap", bytes)


func send_snapshot_to(pid: int, bytes: PackedByteArray) -> void:
	rpc_id(pid, "h_snap", bytes)


func team_of_peer(pid: int) -> int:
	var s = slot_of_peer(pid)
	for e in roster:
		if int(e["slot"]) == s:
			return int(e["team"])
	return -1


func send_events_to(pid: int, events: Array) -> void:
	rpc_id(pid, "h_events", events)


func send_events(events: Array) -> void:
	for pid in match_ready.keys():
		rpc_id(int(pid), "h_events", events)


func send_notice_to(slot: int, text: String) -> void:
	for e in roster:
		if int(e["slot"]) == slot and e["kind"] == "human" and int(e["peer"]) > 1:
			rpc_id(int(e["peer"]), "h_notice", text)


func send_end(result: Dictionary) -> void:
	for pid in match_ready.keys():
		rpc_id(int(pid), "h_end", result)


func report_match_ready() -> void:
	if role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_match_ready")


func send_command(cmd: Dictionary) -> void:
	if role == Role.CLIENT and _peer != null:
		rpc_id(1, "c_cmd", cmd)


# ------------------------------------------------------------------------------------------------ RPCs: client -> host

@rpc("any_peer", "call_remote", "reliable")
func c_hello(p_name: String, version: int, p_auto_learn: bool) -> void:
	if role != Role.HOST:
		return
	var id = multiplayer.get_remote_sender_id()
	if version != int(NetConfig.value("protocol_version", 1)):
		_reject(id, "版本不一致（房主 v%d，你 v%d）" % [int(NetConfig.value("protocol_version", 1)), version])
		return
	if state != "lobby":
		_reject(id, "比赛已经开始")
		return
	if party and str(party_info.get("phase", "idle")) != "idle":
		_reject(id, "队伍正在匹配或选英雄，请稍后再加入")
		return
	if _peer_slot.has(id):
		return
	var slot = _first_open_slot()
	if slot < 0:
		_reject(id, "队伍已满（最多 %d 人）" % PARTY_MAX if party else "房间已满")
		return
	var e = roster[slot]
	var nm = sanitize_name(p_name)
	for o in roster:
		if o["kind"] == "human" and o["name"] == nm:
			nm = sanitize_name(nm.substr(0, 9) + "#%d" % slot)
	e["kind"] = "human"
	e["peer"] = id
	e["name"] = nm
	e["hero"] = ""
	e["ready"] = false
	e["auto_learn"] = p_auto_learn
	_peer_slot[id] = slot
	rpc_id(id, "party_h_state", party, party_info)     # before h_welcome (same reliable channel): connected_ok sees `party`
	rpc_id(id, "h_welcome", slot, nm)
	_after_roster_edit()


func _reject(id: int, reason: String) -> void:
	rpc_id(id, "h_closed", reason)
	if _peer is HybridPeer:
		(_peer as HybridPeer).kick_later(id)


## 铭文徽记 loadout of a remote human (src/meta/runes.gd). Only lanes / levels / gem ids are kept; Runes.resolve
## clamps levels and replaces unknown or locked gems when the match starts.
@rpc("any_peer", "call_remote", "reliable")
func c_set_runes(loadout: Dictionary) -> void:
	if role != Role.HOST:
		return
	var slot = slot_of_peer(multiplayer.get_remote_sender_id())
	if slot <= 0:
		return
	var clean = {}
	for lane in Runes.LANES:
		var e = loadout.get(lane, null)
		if not (e is Dictionary):
			continue
		var st = []
		for sid in (e.get("stats", []) if e.get("stats", []) is Array else []):
			if st.size() < 2:
				st.append(str(sid).substr(0, 32))
		clean[lane] = {"level": clampi(int(e.get("level", 1)), 1, Runes.level_cap()), "effect": str(e.get("effect", "")).substr(0, 32), "stats": st}
	roster[slot]["runes"] = clean


@rpc("any_peer", "call_remote", "reliable")
func c_set_hero(hero_id: String) -> void:
	if role != Role.HOST or state != "lobby":
		return
	var slot = slot_of_peer(multiplayer.get_remote_sender_id())
	if slot > 0:
		_apply_hero(slot, hero_id)


@rpc("any_peer", "call_remote", "reliable")
func c_set_ready(on: bool) -> void:
	if role != Role.HOST or state != "lobby":
		return
	var slot = slot_of_peer(multiplayer.get_remote_sender_id())
	if slot > 0:
		roster[slot]["ready"] = on and roster[slot]["hero"] != ""
		_after_roster_edit()


@rpc("any_peer", "call_remote", "reliable")
func c_set_slot(target: int) -> void:
	if role != Role.HOST:
		return
	var slot = slot_of_peer(multiplayer.get_remote_sender_id())
	if slot > 0:
		_apply_move(slot, target)


@rpc("any_peer", "call_remote", "reliable")
func c_lobby_chat(text: String) -> void:
	if role != Role.HOST:
		return
	var id = multiplayer.get_remote_sender_id()
	var slot = slot_of_peer(id)
	var now = Time.get_ticks_msec() / 1000.0
	if slot < 0 or now - float(_chat_t.get(id, -10.0)) < float(NetConfig.ac("chat_cooldown", 0.6)):
		return
	_chat_t[id] = now
	_relay_lobby_chat(str(roster[slot]["name"]), text.substr(0, int(NetConfig.ac("max_chat_len", 80))))


func _relay_lobby_chat(who: String, text: String) -> void:
	lobby_chat.emit(who, text)
	for pid in _peer_slot.keys():
		if int(pid) > 1:
			rpc_id(int(pid), "h_lobby_chat", who, text)


@rpc("any_peer", "call_remote", "reliable")
func c_match_ready() -> void:
	if role != Role.HOST:
		return
	var id = multiplayer.get_remote_sender_id()
	if _peer_slot.has(id):
		match_ready[id] = true
		match_ready_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func c_draft_act(what: String, hero_id: String) -> void:
	if role != Role.HOST or draft == null or not what in ["select", "lock"]:
		return
	var pid = multiplayer.get_remote_sender_id()
	if not _take_token(pid):
		return
	var slot = slot_of_peer(pid)
	if slot <= 0 or not draft.is_human(slot):
		return
	var err = draft.act(slot, what, str(hero_id).substr(0, 32))
	if err != "":
		rpc_id(pid, "h_notice", err)
	_draft_broadcast()


@rpc("any_peer", "call_remote", "reliable")
func c_draft_spells(arr: Array) -> void:
	if role != Role.HOST or draft == null:
		return
	var pid = multiplayer.get_remote_sender_id()
	if not _take_token(pid):
		return
	var slot = slot_of_peer(pid)
	if slot <= 0 or not draft.is_human(slot):
		return
	var clean = []
	for x in arr.slice(0, 2):
		clean.append(str(x).substr(0, 16))
	var err = draft.set_spells(slot, clean)
	if err != "":
		rpc_id(pid, "h_notice", err)
	_draft_broadcast()


@rpc("authority", "call_remote", "reliable")
func party_h_draft(st: Dictionary) -> void:
	if role != Role.CLIENT:
		return
	draft_state = st
	draft_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func party_c_info(info: Dictionary) -> void:
	if role != Role.HOST or not party:
		return
	var slot = slot_of_peer(multiplayer.get_remote_sender_id())
	if slot > 0:
		roster[slot]["rank"] = _clean_rank(info)
		_after_roster_edit()


@rpc("any_peer", "call_remote", "reliable")
func c_cmd(cmd: Dictionary) -> void:
	if role != Role.HOST or state != "match":
		return
	var id = multiplayer.get_remote_sender_id()
	var slot = slot_of_peer(id)
	if slot < 0 or not _take_token(id):
		return
	command_received.emit(slot, cmd)


## Token bucket per peer: commands above the budget are dropped; persistent spammers are kicked.
func _take_token(id: int) -> bool:
	var now = Time.get_ticks_msec() / 1000.0
	var b = _bucket.get(id, {"tokens": float(NetConfig.ac("cmd_burst", 30)), "t": now})
	b["tokens"] = minf(float(NetConfig.ac("cmd_burst", 30)), float(b["tokens"]) + (now - float(b["t"])) * float(NetConfig.ac("max_cmds_per_sec", 40.0)))
	b["t"] = now
	_bucket[id] = b
	if float(b["tokens"]) < 1.0:
		violations[id] = int(violations.get(id, 0)) + 1
		if int(violations[id]) >= int(NetConfig.ac("violations_before_kick", 60)):
			var s = slot_of_peer(id)
			if s > 0:
				host_kick(s)
		return false
	b["tokens"] = float(b["tokens"]) - 1.0
	return true


## Client-reported violation from NetHost (bad command): counts like spam.
func note_violation(slot: int) -> void:
	for e in roster:
		if int(e["slot"]) == slot and e["kind"] == "human":
			var id = int(e["peer"])
			violations[id] = int(violations.get(id, 0)) + 1
			if int(violations[id]) >= int(NetConfig.ac("violations_before_kick", 60)) and id > 1:
				host_kick(slot)


@rpc("any_peer", "call_remote", "unreliable")
func c_ping(t: int) -> void:
	if role == Role.HOST:
		rpc_id(multiplayer.get_remote_sender_id(), "h_pong", t)


# ------------------------------------------------------------------------------------------------ RPCs: host -> client

@rpc("authority", "call_remote", "reliable")
func h_welcome(slot: int, nm: String) -> void:
	my_slot = slot
	my_name = nm
	connected_ok.emit()


@rpc("authority", "call_remote", "reliable")
func party_h_state(p_party: bool, info: Dictionary) -> void:
	if role != Role.CLIENT:
		return
	party = p_party
	party_info = info
	if str(info.get("phase", "")) == "idle" and state == "match":
		state = "lobby"
	party_changed.emit()


@rpc("authority", "call_remote", "reliable")
func h_roster(p_roster: Array, p_map: String, p_slot: int) -> void:
	if role != Role.CLIENT:
		return
	roster = p_roster
	map_id = p_map
	my_slot = p_slot
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func h_closed(reason: String) -> void:
	if role != Role.CLIENT:
		return
	var joined = my_slot >= 0 and not _connecting
	leave()
	if not joined:
		connect_failed.emit(reason)
	else:
		session_closed.emit(reason)


@rpc("authority", "call_remote", "reliable")
func h_lobby_chat(who: String, text: String) -> void:
	lobby_chat.emit(who, text)


@rpc("authority", "call_remote", "reliable")
func h_start(config: Dictionary) -> void:
	if role != Role.CLIENT:
		return
	state = "match"
	match_starting.emit(config)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func h_snap(bytes: PackedByteArray) -> void:
	if role == Role.CLIENT:
		snapshot_received.emit(bytes)


@rpc("authority", "call_remote", "reliable")
func h_events(events: Array) -> void:
	if role == Role.CLIENT:
		events_received.emit(events)


@rpc("authority", "call_remote", "reliable")
func h_end(result: Dictionary) -> void:
	if role == Role.CLIENT:
		match_end_received.emit(result)


@rpc("authority", "call_remote", "reliable")
func h_notice(text: String) -> void:
	if role == Role.CLIENT:
		notice_received.emit(text)


@rpc("authority", "call_remote", "unreliable")
func h_pong(t: int) -> void:
	ping_ms = maxi(0, Time.get_ticks_msec() - t)
