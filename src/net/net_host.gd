class_name NetHost
extends Node
## Host side of an online match. Attached as a child of the (unmodified, authoritative) Arena.
## - mirrors cosmetic output (game events, notices, vfx, popups, sfx, attack/cast animations, new units) to clients
## - sends a snapshot (NetSnapshot) every 1 / snapshot_hz seconds to clients whose replica is ready
## - validates client commands (anti-cheat sanity checks) and applies them to that player's hero through the same
##   code paths the local player uses (Unit.cast_skill / learn_skill / Arena.request_buy ...)
## - hands the hero of a dropped human to the AI
## Docs: docs/netplay.md.

const SKIP_EVENTS := ["player_died", "player_revived", "ai_ack", "spell_cast", "match_start"]
const SKIP_SFX := ["victory", "defeat", "buy", "level_up", "madness", "shot_player"]
const PING_KINDS := ["attack", "retreat", "gather", "defend", "push", "objective", "farm", "danger"]

var arena = null
var session: NetSession = null
var by_id: Dictionary = {}          ## net_id -> Unit
var gate_open: bool = false         ## the arena stays frozen until every client built its replica (or a timeout)
var stats: Dictionary = {"cmds": 0, "rejected": 0, "snaps": 0, "bytes": 0}

var _seq: int = 0
var _acc: float = 0.0
var _gate_t: float = 0.0
var _events: Array = []
var _spawned: Dictionary = {}       ## net_id -> descriptor of live dynamic units (sent again to late clients)
var _sent_ready: Dictionary = {}
var _vfx_n: int = 0
var _sfx_n: int = 0
var _sfx_seen: Dictionary = {}
var _votes: Dictionary = {0: {}, 1: {}}
var _applying_surrender: bool = false
var _chat_t: Dictionary = {}
var _ping_t: Dictionary = {}
var _items: Dictionary = {}
var _ended: bool = false


func setup(p_arena, p_session: NetSession) -> void:
	arena = p_arena
	session = p_session
	for u in arena.units:
		by_id[u.net_id] = u
	for it in arena.items_data:
		_items[str(it["id"])] = it
	arena.net_tap = Callable(self, "_tap")
	if arena.audio != null:
		arena.audio.net_tap = Callable(self, "_tap")
	arena.game_event.connect(_on_game_event)
	arena.notice.connect(_on_notice)
	arena.match_ended.connect(_on_match_ended)
	session.command_received.connect(_on_command)
	session.peer_left.connect(_on_peer_left)
	var remote = false
	for h in arena.heroes:
		if h.remote_human:
			remote = true
	gate_open = not remote
	if not gate_open:
		arena.running = false   # freeze the world until the clients are in (released in _process)


# ------------------------------------------------------------------------------------------------ taps (arena -> clients)

func _tap(kind, a = null, b = null, c = null):
	match kind:
		"spawn":
			_on_spawn(a)
		"px":
			if _vfx_n < int(NetConfig.value("max_vfx_per_tick", 48)):
				_vfx_n += 1
				var o = _clean(c)
				if o is Dictionary:
					o.erase("follow")
				_events.append(["px", a, b, o])
		"svfx":
			if _vfx_n < int(NetConfig.value("max_vfx_per_tick", 48)):
				_vfx_n += 1
				_events.append(["svfx", a, b, _clean(c)])
		"popup":
			_events.append(["popup", a, str(b), c])
		"beam":
			_events.append(["beam", a, b, c])
		"bolt":   # ranged hero basic-attack bolt (AttackBolt): from position, target net id, [colour, speed]
			_events.append(["bolt", a, b, c])
		"sfx":
			if SKIP_SFX.has(a) or _sfx_n >= int(NetConfig.value("max_sfx_per_tick", 16)):
				return null
			var key = "%s@%s" % [a, str(Vector2(b.x, b.z).snapped(Vector2(4, 4))) if b != null else ""]
			if _sfx_seen.has(key):
				return null
			_sfx_seen[key] = true
			_sfx_n += 1
			_events.append(["sfx", a, b])
		"anim":
			if is_instance_valid(a) and a.net_id >= 0:
				_events.append(["anim", a.net_id, b, c])
		"surrender":
			if _applying_surrender:
				return true
			if arena.player != null:
				_vote(arena.player.slot)
			return false
	return null


func _on_spawn(u) -> void:
	by_id[u.net_id] = u
	if u.kind == "hero" or u.net_setup.is_empty():
		return
	var d = {"id": u.net_id, "k": u.kind, "tm": u.team, "st": u.net_setup["st"], "co": u.net_setup["color"], "sz": u.net_setup["size"],
		"sh": u.net_setup["show"], "nm": u.unit_name, "mk": u.model_key, "bk": u.buff_kind, "ln": u.lane, "pos": u.global_position,
		"born": _seq + 1, "home": u.home, "sl": bool(u.get_meta("shadow_lord", false))}
	_spawned[u.net_id] = d
	_events.append(["spawn", d])


func _on_game_event(type, data) -> void:
	if SKIP_EVENTS.has(type):
		return
	_events.append(["ev", str(type), _clean(data)])


func _on_notice(text) -> void:
	_events.append(["notice", str(text), arena.player_team])


func _on_match_ended(result) -> void:
	if _ended:
		return
	_ended = true
	_flush()
	session.send_end(_clean(result))


## Strips anything that cannot cross the wire (Objects, Callables ...).
static func _clean(v):
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_COLOR, TYPE_STRING_NAME:
			return v
		TYPE_DICTIONARY:
			var out = {}
			for k in v.keys():
				var cv = _clean(v[k])
				if cv != null or v[k] == null:
					out[k] = cv
			return out
		TYPE_ARRAY:
			var arr = []
			for e in v:
				arr.append(_clean(e))
			return arr
	return null


# ------------------------------------------------------------------------------------------------ tick

func _process(delta: float) -> void:
	if arena == null or session == null:
		return
	if not gate_open:
		_gate_t += delta
		var all_ready = true
		for e in session.roster:
			if e["kind"] == "human" and int(e["peer"]) > 1 and not session.match_ready.has(int(e["peer"])):
				all_ready = false
		if all_ready or _gate_t > 15.0:
			gate_open = true
			arena.running = true
	_acc += delta
	var interval = 1.0 / maxf(1.0, float(NetConfig.value("snapshot_hz", 15.0)))
	if _acc >= interval:
		_acc = 0.0
		_flush()


## Drops positional events (vfx, popups, beams, sounds, animations) that happen outside `team`'s vision.
func filter_events(events: Array, team: int, sight: Array) -> Array:
	var out = []
	for e in events:
		var pos = null
		match e[0]:
			"px", "sfx":
				pos = e[2] if e[0] == "px" else e[2]
			"popup", "beam", "bolt":
				pos = e[1]
			"svfx":
				var o = e[3]
				if o is Dictionary:
					pos = o.get("center", o.get("origin", o.get("from", null)))
			"anim":
				var au = by_id.get(int(e[1]), null)
				if au != null and is_instance_valid(au) and not arena.seen_by(au, team, sight):
					continue
		if pos is Vector3 and not _in_sight(pos, sight) and not (e[0] == "sfx" and e[1] in ["tower_fall", "tower_hit", "boss_roar", "horn", "victory", "defeat"]):
			continue
		out.append(e)
	return out


static func _in_sight(pos: Vector3, sight: Array) -> bool:
	for a in sight:
		if Vector2(a[0].x - pos.x, a[0].z - pos.z).length_squared() <= a[1]:
			return true
	return false


func _flush() -> void:
	for pid in session.match_ready.keys():
		if not _sent_ready.has(pid):
			_sent_ready[pid] = true
			var all = []
			for id in _spawned.keys():
				if is_instance_valid(by_id.get(id, null)):
					all.append(["spawn", _spawned[id]])
			if not all.is_empty():
				session.rpc_id(int(pid), "h_events", all)
	for id in _spawned.keys():
		if not is_instance_valid(by_id.get(id, null)):
			_spawned.erase(id)
	if session.match_ready.is_empty():
		_events.clear()
	else:
		_seq += 1
		var by_team = {}
		var sights = {}
		for pid in session.match_ready.keys():
			var tm = session.team_of_peer(int(pid))
			if tm < 0:
				continue
			if not by_team.has(tm):
				by_team[tm] = NetSnapshot.encode(arena, _seq, tm)
				sights[tm] = arena.sight_list(tm)
				stats["snaps"] += 1
				stats["bytes"] += by_team[tm].size()
			if not _events.is_empty():
				session.send_events_to(int(pid), filter_events(_events, tm, sights[tm]))
			session.send_snapshot_to(int(pid), by_team[tm])
		_events = []
	_vfx_n = 0
	_sfx_n = 0
	_sfx_seen.clear()


# ------------------------------------------------------------------------------------------------ commands (clients -> host)

static func _num_ok(v) -> bool:
	return (typeof(v) == TYPE_INT) or (typeof(v) == TYPE_FLOAT and is_finite(v))


## A world point from a command, or null when malformed / outside the plausible map range.
func _point(cmd: Dictionary, key: String):
	var p = cmd.get(key, null)
	if typeof(p) != TYPE_VECTOR3:
		return null
	if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
		return null
	var lim = float(NetConfig.ac("max_point_abs", 200.0))
	if absf(p.x) > lim or absf(p.z) > lim:
		return null
	return Vector3(p.x, 0.0, p.z)


func _int_in(cmd: Dictionary, key: String, lo: int, hi: int) -> int:
	var v = cmd.get(key, null)
	if typeof(v) != TYPE_INT or v < lo or v > hi:
		return lo - 1
	return v


func _reject(slot: int) -> void:
	stats["rejected"] += 1
	session.note_violation(slot)


func _on_command(slot: int, cmd) -> void:
	if arena == null or not (cmd is Dictionary) or arena.finished or not arena.running:
		return
	var h = arena.hero_by_slot.get(slot, null)
	if h == null or not is_instance_valid(h) or not h.remote_human:
		return
	if cmd.size() > 8 or typeof(cmd.get("t", null)) != TYPE_STRING:
		_reject(slot)
		return
	stats["cmds"] += 1
	var t = str(cmd["t"])
	match t:
		"move":
			var p = _point(cmd, "p")
			if p == null:
				_reject(slot)
			elif not h.dead:
				h.attack_target = null
				h.amove_point = null
				h.move_target = arena.clamp_point(p)
		"amove":   # attack-move to a ground point (docs/controls.md): Unit._player_update picks targets on the way
			var pa = _point(cmd, "p")
			if pa == null:
				_reject(slot)
			elif not h.dead and h.madness_left <= 0.0:
				h.attack_target = null
				h.move_target = null
				h.amove_point = arena.clamp_point(pa)
		"stop":
			h.attack_target = null
			h.move_target = null
			h.amove_point = null
		"attack":
			var id = _int_in(cmd, "id", 0, 65535)
			if id < 0:
				_reject(slot)
				return
			var u = by_id.get(id, null)
			if not h.dead and Unit.valid(u) and arena.is_enemy(h, u) and u.is_targetable() and u.visible_to(h):
				h.attack_target = u
				h.move_target = null
				h.amove_point = null
		"cast", "spell":
			var i = _int_in(cmd, "i", 0, 3 if t == "cast" else 1)
			var p2 = _point(cmd, "p")
			if i < 0 or p2 == null:
				_reject(slot)
				return
			if h.dead:
				return
			var off = p2 - Vector3(h.global_position.x, 0.0, h.global_position.z)
			p2 = h.global_position + off.limit_length(float(NetConfig.ac("max_cast_distance", 60.0)))
			p2.y = 0.0
			if t == "cast":
				h.cast_skill(i, p2)
			elif i < h.spells.size():
				h.cast_spell(i, p2)
		"passive":   # hero passive active key (SkillExt.activate_passive, e.g. disguise); validated there
			if not h.dead:
				h.cast_passive()
		"learn":
			var li = _int_in(cmd, "i", 0, 3)
			if li < 0:
				_reject(slot)
			else:
				h.learn_skill(li)
		"buy":
			var item = _items.get(str(cmd.get("item", "")), null)
			var rep = _int_in(cmd, "rep", -1, 5)
			if item == null or rep < -1:
				_reject(slot)
				return
			_notice_result(slot, arena.request_buy(h, item, rep))
		"sell":
			var si = _int_in(cmd, "i", 0, 5)
			if si < 0:
				_reject(slot)
				return
			_notice_result(slot, arena.request_sell(h, si))
		"recall":
			if not h.dead:
				h.start_recall()
		"cancel":
			if not h.dead and cmd.size() == 1:
				h.cancel_cast()
		"ping":
			var pp = _point(cmd, "p")
			var kind = str(cmd.get("k", ""))
			var now = Time.get_ticks_msec() / 1000.0
			if pp == null or not PING_KINDS.has(kind):
				_reject(slot)
				return
			if now - float(_ping_t.get(slot, -10.0)) < 0.35:
				return
			_ping_t[slot] = now
			var lane = arena.geo.nearest_lane(pp) if arena.geo.dist_to_lanes(pp) < 14.0 else -1
			arena.add_ping(pp, kind, h.team, slot)
			if kind != "danger":
				arena.issue_command(h.team, kind, pp, slot, lane)
		"chat":
			var text = str(cmd.get("text", ""))
			var now2 = Time.get_ticks_msec() / 1000.0
			if now2 - float(_chat_t.get(slot, -10.0)) < float(NetConfig.ac("chat_cooldown", 0.6)):
				return
			_chat_t[slot] = now2
			text = _clean_text(text)
			if text != "":
				arena.send_chat(slot, text, true)
		"surrender":
			_vote(slot)
		"auto_learn":
			h.remote_auto_learn = bool(cmd.get("v", true))
		_:
			_reject(slot)


static func _clean_text(raw: String) -> String:
	var s = ""
	for ch in raw.strip_edges():
		var code = ch.unicode_at(0)
		if code >= 32 and code != 127:
			s += ch
	return s.substr(0, int(NetConfig.ac("max_chat_len", 80)))


func _notice_result(slot: int, result) -> void:
	var msg = ""
	match str(result):
		"far":
			msg = "当前不能使用商店（需在泉水/基地）"
		"poor":
			msg = "金币或装备栏不足"
		"none":
			msg = "该装备栏没有装备"
	if msg != "":
		session.send_notice_to(slot, msg)


# ------------------------------------------------------------------------------------------------ surrender vote

func _humans_on_team(team: int) -> Array:
	var out = []
	for h in arena.heroes:
		if h.team == team and (h.remote_human or h == arena.player):
			out.append(h.slot)
	return out


func _vote(slot: int) -> void:
	var h = arena.hero_by_slot.get(slot, null)
	if h == null or arena.finished:
		return
	var min_secs = float(NetConfig.ac("surrender_min_secs", 180.0))
	if arena.elapsed < min_secs:
		_tell(slot, "开局 %d 秒后才能投降" % int(min_secs))
		return
	var team = h.team
	_votes[team][slot] = true
	var need = _humans_on_team(team)
	var have = 0
	for s in need:
		if _votes[team].has(s):
			have += 1
	if have >= need.size():
		_applying_surrender = true
		arena.surrender(team)
		_applying_surrender = false
	else:
		arena.send_chat(slot, "【投降】赞成 %d/%d" % [have, need.size()], true)


func _tell(slot: int, text: String) -> void:
	if arena.player != null and arena.player.slot == slot:
		arena.notice.emit(text)
	else:
		session.send_notice_to(slot, text)


# ------------------------------------------------------------------------------------------------ disconnect -> AI

func _on_peer_left(slot: int) -> void:
	if arena == null:
		return
	var h = arena.hero_by_slot.get(slot, null)
	if h == null or not is_instance_valid(h) or not h.remote_human:
		return
	h.remote_human = false
	h.is_player = false
	h.ai_level = str(NetConfig.value("disconnect_ai_level", "normal"))
	h.move_target = null
	h.attack_target = null
	var nm = h.display_name
	h.display_name = nm + "(AI)"
	_votes[h.team].erase(slot)
	_events.append(["ev", "net_takeover", {"slot": slot}])
	arena.notice.emit("%s 已断线，英雄由 AI 接管" % nm)
