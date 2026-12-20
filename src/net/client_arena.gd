class_name ClientArena
extends Arena
## Online client replica of the Arena. The host runs the real simulation; this subclass keeps the same world, camera,
## atmosphere, HUD contract and Unit visuals but never simulates:
##  - every Unit is a `puppet` (Unit._process only updates visuals and calls puppet_tick)
##  - NetSnapshot data is applied to the puppets (hp, flags, hero details) and positions are interpolated
##    `interp_delay` seconds behind the newest snapshot
##  - the host's reliable event stream is replayed through the normal channels (game_event, notice, vfx, sfx, popups)
##  - input never touches the world: Unit.cast_skill / learn_skill / start_recall, Arena.request_buy / send_chat ...
##    become commands (net_send); moving / attacking is detected by diffing player.move_target / attack_target
## Gameplay code on the host is unchanged. Docs: docs/netplay.md.

var session: NetSession = null
var net_by_id: Dictionary = {}
var snap_seq: int = -1
var stats_net: Dictionary = {"snaps": 0, "events": 0, "cmds": 0, "bytes": 0, "stale": 0}
var last_snap_time: float = 0.0
var ended_by_host: bool = false

var _spawn_id: int = -1
var _sent_move = null
var _sent_attack = null
var _sent_amove = null
var _interp: float = 0.12
var _tp_dist: float = 8.0
var _player_dead_prev: bool = false
var _host_team: int = 0   # the host's player_team (notice texts are written from that side)
var _net_team_gold: Array = []   # host's team_gold_totals() from the snapshot ("tg"); empty from older hosts


func _init() -> void:
	is_client = true


func attach_session(p_session: NetSession, host_team: int = 0) -> void:
	session = p_session
	_host_team = host_team
	_interp = float(NetConfig.value("interp_delay", 0.12))
	_tp_dist = float(NetConfig.value("teleport_snap_dist", 8.0))
	session.snapshot_received.connect(_on_snapshot_bytes)
	session.events_received.connect(_on_events)
	session.match_end_received.connect(_on_match_end)
	session.notice_received.connect(func(t): notice.emit(t))
	last_snap_time = _now()
	session.report_match_ready()


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# ------------------------------------------------------------------------------------------------ Arena overrides

## Scoreboard 经济差 on the client: the host's per-team totals (the puppets' own stats are a fallback).
func team_gold_totals() -> Array:
	if _net_team_gold.size() == 2:
		return [int(_net_team_gold[0]), int(_net_team_gold[1])]
	return super.team_gold_totals()


func _add_unit(u):
	u.puppet = true
	if _spawn_id >= 0:
		u.net_id = _spawn_id
	else:
		u.net_id = _net_next_id
		_net_next_id += 1
	net_by_id[u.net_id] = u
	units.append(u)
	add_child(u)
	u.died.connect(_client_unit_died)
	return u


func _process(delta):
	if finished and camera != null:
		_update_camera(delta)
		return
	if not running:
		return
	if _pending_fountains:
		_pending_fountains = false
		for ft in [0, 1]:
			var f = Fountain.new()
			add_child(f)
			f.setup(self, ft)
			fountains.append(f)
	elapsed += delta
	_vision_t -= delta
	if _vision_t <= 0.0:
		_vision_t = 0.2
		update_vision()
	_update_camera(delta)
	combat_left = max(0.0, combat_left - delta)
	for t in empower_left.keys():
		empower_left[t] = max(0.0, empower_left[t] - delta)
	dark_tide_left = max(0.0, dark_tide_left - delta)
	if audio != null:
		var low = balance["sanity"]["low_threshold"]
		var heart = 0.0
		if player != null and not player.dead:
			heart = clamp((low - player.sanity) / low, 0.0, 1.0)
		audio.update_music(delta, combat_left > 0.0, heart)
		audio.set_boss_alert(_boss_alert_active())


## Input -> host. Optimistic checks only; the host is the judge and the result arrives with the next snapshot.
func net_send(cmd):
	if session != null:
		stats_net["cmds"] += 1
		session.send_command(cmd)


func request_buy(hero, item, replace_idx = -1):
	if not can_shop(hero):
		return "far"
	if replace_idx < 0 and hero.gold < hero.price_of(item):
		return "poor"
	net_send({"t": "buy", "item": str(item["id"]), "rep": int(replace_idx)})
	return "ok"


func request_sell(hero, idx):
	if not can_shop(hero):
		return "far"
	if idx < 0 or idx >= hero.items.size():
		return "none"
	net_send({"t": "sell", "i": int(idx)})
	return "ok"


func send_chat(_slot, text, _team_only = true):
	if text.strip_edges() != "":
		net_send({"t": "chat", "text": text.strip_edges().substr(0, int(NetConfig.ac("max_chat_len", 80)))})


func add_ping(pos, type, _team, _slot = -1):
	net_send({"t": "ping", "p": Vector3(pos.x, 0.0, pos.z), "k": str(type)})


func issue_command(_team, _type, _pos, _from_slot = -1, _lane = -1):
	return null   # the "ping" command already carries the order (host: add_ping + issue_command)


func surrender(_loser_team):
	net_send({"t": "surrender"})


# ------------------------------------------------------------------------------------------------ per-puppet tick

func puppet_tick(u, delta):
	var buf = u.brain.get("nb", null)
	if buf != null and buf.size() > 0 and not (u.dead and u.kind == "hero"):
		var rt = _now() - _interp
		var a = buf[0]
		var b = buf[0]
		for i in range(buf.size()):
			if buf[i][0] <= rt:
				a = buf[i]
				b = buf[mini(i + 1, buf.size() - 1)]
			else:
				if i == 0:
					a = buf[0]
					b = buf[0]
				break
		var x = a[1]
		var z = a[2]
		var rot = a[3]
		if b[0] > a[0] and rt > a[0]:
			var f = clampf((rt - a[0]) / (b[0] - a[0]), 0.0, 1.0)
			if Vector2(a[1] - b[1], a[2] - b[2]).length() > _tp_dist:
				f = 1.0 if f > 0.5 else 0.0
			x = lerpf(a[1], b[1], f)
			z = lerpf(a[2], b[2], f)
			rot = lerp_angle(a[3], b[3], f)
		while buf.size() > 3 and buf[1][0] < rt - 0.4:
			buf.pop_front()
		var old = u.global_position
		u.global_position = Vector3(x, old.y, z)
		u.rotation.y = rot
		u.velocity = (u.global_position - old) / maxf(delta, 0.0001)
	if u.kind == "hero":
		for s in u.spells:
			s["cd_left"] = maxf(0.0, float(s["cd_left"]) - delta)
		for s in u.skills:
			s["cd_left"] = maxf(0.0, float(s["cd_left"]) - delta)
		if u.dead:
			u.respawn_left = maxf(0.0, u.respawn_left - delta)
		if u.recall_left > 0.0:
			u.recall_left = maxf(0.0001, u.recall_left - delta)
	if u == player and not u.dead:
		_player_intent(u)


## Turns edits of player.move_target / attack_target / amove_point (made by the unchanged Arena input code and the HUD
## minimap) into move / attack / amove / stop commands. An attack-move whose click was near an enemy is a plain "attack"
## (Arena.order_attack_move); a ground attack-move sends {"t": "amove", "p"} and the host picks the targets on the way,
## so the local amove_point is only a marker of what was sent.
func _player_intent(u) -> void:
	if u.attack_target != null and not Unit.valid(u.attack_target):
		u.attack_target = null
		_sent_attack = null
	if u.move_target != null and u.attack_target == null and u.distance_to_point(u.move_target) < 0.6:
		u.move_target = null
		_sent_move = null
	if u.amove_point != null and u.move_target == null and u.attack_target == null and u.distance_to_point(u.amove_point) < 0.6:
		u.amove_point = null
		_sent_amove = null
	if u.move_target == _sent_move and u.attack_target == _sent_attack and u.amove_point == _sent_amove:
		return
	_sent_move = u.move_target
	_sent_attack = u.attack_target
	_sent_amove = u.amove_point
	if u.attack_target != null:
		net_send({"t": "attack", "id": int(u.attack_target.net_id)})
	elif u.move_target != null:
		net_send({"t": "move", "p": Vector3(u.move_target.x, 0.0, u.move_target.z)})
	elif u.amove_point != null:
		net_send({"t": "amove", "p": Vector3(u.amove_point.x, 0.0, u.amove_point.z)})
	else:
		net_send({"t": "stop"})


# ------------------------------------------------------------------------------------------------ snapshots

func _on_snapshot_bytes(bytes: PackedByteArray) -> void:
	var snap = NetSnapshot.decode(bytes)
	if snap.is_empty():
		return
	if int(snap["seq"]) <= snap_seq:
		stats_net["stale"] += 1
		return
	apply_snapshot(snap)
	stats_net["snaps"] += 1
	stats_net["bytes"] += bytes.size()


func apply_snapshot(snap: Dictionary) -> void:
	snap_seq = int(snap["seq"])
	last_snap_time = _now()
	var now = last_snap_time
	elapsed = float(snap["elapsed"])
	var g: Dictionary = snap["g"]
	team_kills = g["tk"]
	team_towers = g["tt"]
	team_dragons = g["td"]
	team_bosses = g["tb"]
	team_altars = g.get("ta", team_altars)   # older hosts send neither field
	_net_team_gold = g.get("tg", [])
	beast_stacks = {0: int(g["bs"][0]), 1: int(g["bs"][1])}
	empower_left = {0: float(g["em"][0]), 1: float(g["em"][1])}
	dark_tide_left = float(g["dt"])
	wave_count = int(g["wc"])
	first_blood_slot = int(g["fb"])
	var sl: Array = g["sl"]
	for i in range(mini(sl.size(), slots.size())):
		slots[i]["timer"] = float(sl[i][0])
		slots[i]["unit"] = net_by_id.get(int(sl[i][1]), null)
		if slots[i]["unit"] != null and not is_instance_valid(slots[i]["unit"]):
			slots[i]["unit"] = null
	var seen_ids = {}
	for hid in g.get("hid", []):   # fogged by the host: keep the puppet, hide it, forget its stale track
		var hu = net_by_id.get(int(hid), null)
		if hu != null and is_instance_valid(hu):
			seen_ids[int(hid)] = true
			hu.brain.erase("nb")
			hu.seen = false
			hu.set_meta("fogged", true)
			if hu.team != player_team and hu.team != -1:
				hu.visible = false
	var died_now = []
	var revived_now = []
	for r in snap["units"]:
		var id = int(r[0])
		seen_ids[id] = true
		var u = net_by_id.get(id, null)
		if u == null or not is_instance_valid(u):
			continue
		if u.has_meta("fogged"):
			u.remove_meta("fogged")   # re-entered vision: start a fresh track at the real position
			u.global_position = Vector3(r[1], u.global_position.y, r[2])
		var buf = u.brain.get("nb", null)
		if buf == null:
			buf = []
			u.brain["nb"] = buf
		buf.append([now, r[1], r[2], r[3]])
		if buf.size() > 12:
			buf.pop_front()
		if buf.size() == 1:
			u.global_position = Vector3(r[1], u.global_position.y, r[2])
		var hp = float(r[4])
		if hp < u.hp - 0.5 and not u.dead:
			u._flash = 0.1
			u._hit = 1.0
			Juice.hit(self, u, null, u.hp - hp)   # same hit feel as the host (attacker unknown here)
		u.hp = hp
		u.max_hp = float(r[5])
		u.shield = float(r[7])
		var fl = int(r[6])
		if u.kind != "hero":
			u.stun_left = 1.0 if (fl & NetSnapshot.F_STUN) != 0 else 0.0
			_flag_status(u, "slow", fl & NetSnapshot.F_SLOW)
			_flag_status(u, "root", fl & NetSnapshot.F_ROOT)
			_flag_status(u, "silence", fl & NetSnapshot.F_SILENCE)
			_flag_status(u, "stealth", fl & NetSnapshot.F_STEALTH)
			_flag_status(u, "fear", fl & NetSnapshot.F_FEAR)
		var is_dead = (fl & NetSnapshot.F_DEAD) != 0
		if is_dead and not u.dead:
			died_now.append(u)
		elif not is_dead and u.dead and u.kind == "hero":
			revived_now.append(u)
	for d in g["h"]:
		var h = hero_by_slot.get(int(d["s"]), null)
		if h != null:
			_apply_hero_detail(h, d)
	for u in died_now:
		_client_mark_dead(u)
	for u in revived_now:
		_client_revive(u)
	# units the host no longer lists were removed there (minion died, tower fell ...)
	for id in net_by_id.keys():
		if seen_ids.has(id):
			continue
		var u2 = net_by_id[id]
		if not is_instance_valid(u2):
			net_by_id.erase(id)
			continue
		if snap_seq >= int(u2.get_meta("born", 0)):
			_client_remove(u2)


func _flag_status(u, sname: String, on) -> void:
	if on != 0:
		if not u.status.has(sname):
			u.status[sname] = {"left": 1.0}
	else:
		u.status.erase(sname)


func _apply_hero_detail(h, d: Dictionary) -> void:
	var lvl_changed = int(d["lv"]) != h.level
	h.level = int(d["lv"])
	h.xp = float(d["xp"])
	h.gold = float(d["gold"])
	h.shield = float(d["sh"])
	h.sanity = float(d["san"])
	h.madness_left = float(d["mad"])
	h.frenzy_left = float(d["fr"])
	h.stun_left = float(d["stun"])
	if not h.dead:
		h.respawn_left = float(d["resp"])
	else:
		h.respawn_left = maxf(float(d["resp"]), 0.0)
	h.recall_left = float(d["rec"])
	h.dmg_buff_left = float(d["db"])
	h.team_buff_left = float(d["tb"])
	h.speed_buff_left = float(d["sb"])
	h.skill_cast_count = int(d["scc"])
	for i in range(mini(h.spells.size(), d["sp"].size())):
		h.spells[i]["cd_left"] = float(d["sp"][i])
	for i in range(mini(h.skills.size(), d["sk"].size())):
		var sk = d["sk"][i]
		h.skills[i]["level"] = int(sk[0])
		h.skills[i]["cd_left"] = float(sk[1])
		h.skills[i]["recast_left"] = float(sk[2])
		h.skills[i]["recast_pending"] = bool(sk[3])
	var ids: Array = d["it"]
	var cur = []
	for it in h.items:
		cur.append(str(it["id"]))
	var items_changed = cur != ids
	if items_changed:
		h.items = []
		for id in ids:
			for it in items_data:
				if str(it["id"]) == id:
					h.items.append(it)
					break
		h.rebuild_item_bonus()
	if lvl_changed or items_changed:
		var hp_keep = h.hp
		h.recalc_stats()
		h.hp = hp_keep
	for k in h.status.keys():
		if not d["st"].has(k):
			h.status.erase(k)
	for k in d["st"].keys():
		if h.status.has(k):
			h.status[k]["left"] = float(d["st"][k])
		else:
			h.status[k] = {"left": float(d["st"][k])}
	for k in d["stats"].keys():
		h.stats[k] = d["stats"][k]
	var ro = str(d.get("ro", ""))
	if ro != "" and ro != str(h.rune_info.get("lane", "")):   # 铭文徽记: follow the host's lane (AI roles are re-assigned there)
		h.brain["role"] = ro
		var hp_keep2 = h.hp
		apply_rune(h)
		h.hp = hp_keep2
	SkillExt.apply_net(h, d.get("pz", {}))   # meter + disguise look slot (skill primitives v4)
	SkillExtE.apply_net(h, d.get("pe", {}))   # fusion lit window, 墨魂, evolved cd, barrier blocks (batch E)
	SkillExtF.apply_net(h)   # batch F: frenzy / giant body size from the replicated statuses


func _client_mark_dead(u) -> void:
	u.dead = true
	u.died.emit(u, null)
	if u.kind == "hero" and u == player:
		_player_dead_prev = true
		spectate_target = null
		game_event.emit("player_died", {"killer_slot": -1, "respawn": u.respawn_left})


func _client_revive(h) -> void:
	h.dead = false
	h.visible = true
	h.status.clear()
	# Puppet_tick does not interpolate a dead hero, so its track still holds the samples from where it died: start a
	# fresh track at the newest (respawn) sample instead of showing the hero at the death spot for the interp delay.
	var buf = h.brain.get("nb", null)
	if buf != null and buf.size() > 0:
		var last = buf[buf.size() - 1]
		h.global_position = Vector3(last[1], h.global_position.y, last[2])
		h.rotation.y = last[3]
		buf.clear()
		buf.append(last)
	# orders clicked before / during death must not be re-sent: the host would walk the hero back to its death spot
	h.move_target = null
	h.attack_target = null
	h.amove_point = null
	if h == player:
		_player_dead_prev = false
		spectate_target = null
		game_event.emit("player_revived", {})
		_sent_move = null
		_sent_attack = null
		_sent_amove = null


## Visual-only death handling (sounds, shatter, poof ... arrive as mirrored events from the host).
func _client_unit_died(unit, _killer) -> void:
	spawn_blood(unit, 24 if unit.kind in ["hero", "boss", "beast", "camp"] else 12, true)
	if unit.kind == "hero":
		unit.visible = false


func _client_remove(u) -> void:
	net_by_id.erase(u.net_id)
	if not u.dead:
		u.dead = true
		u.died.emit(u, null)
	units.erase(u)
	for s in slots:
		if s["unit"] == u:
			s["unit"] = null
	match u.kind:
		"throne":
			running = false
			finished = true
			_client_collapse(u, 2.4)
		"tower", "seal":
			towers[u.team].erase(u)
			if u.kind == "seal":
				seals[u.team].erase(int(u.get_meta("lane", -1)))
			_client_collapse(u, 0.0)
		_:
			u.queue_free()


func _client_collapse(unit, delay: float) -> void:
	shake(0.35)
	if atmo != null:
		atmo.burst(unit.global_position + Vector3(0, 1.5, 0), Color(0.45, 0.4, 0.35), 40, 9.0)
		atmo.rubble(unit.global_position, 2.0 if unit.kind == "tower" else 1.6)
	var tw = create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(unit, "position:y", -4.0, 1.4).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(unit, "rotation:z", 0.25, 1.4)
	tw.tween_callback(unit.queue_free)
	for c in unit.get_children():
		if c is OmniLight3D:
			c.queue_free()


# ------------------------------------------------------------------------------------------------ events

func _flip_sides(text: String) -> String:
	if player_team == _host_team:
		return text
	return text.replace("我方", "\u0001").replace("敌方", "我方").replace("\u0001", "敌方")


func _on_events(events: Array) -> void:
	for ev in events:
		stats_net["events"] += 1
		_apply_event(ev)


func _apply_event(ev: Array) -> void:
	match str(ev[0]):
		"spawn":
			_client_spawn(ev[1])
		"ev":
			var type = str(ev[1])
			var data = ev[2] if ev[2] != null else {}
			match type:
				"ping":
					_show_ping(data)
				"chat":
					chat_log.append(data)
					if chat_log.size() > 60:
						chat_log.pop_front()
				"dark_tide_start":
					if atmo != null:
						atmo.set_darkness(1.0)
				"dark_tide_end":
					if atmo != null:
						atmo.set_darkness(0.0)
				"illusion":   # curse illusion: only the cursed player's own view (SkillExt.on_event)
					SkillExt.on_event(self, type, data)
				"net_takeover":
					var h = hero_by_slot.get(int(data.get("slot", -1)), null)
					if h != null and not h.display_name.ends_with("(AI)"):
						h.display_name += "(AI)"
			game_event.emit(type, data)
		"notice":
			notice.emit(_flip_sides(str(ev[1])))
		"px":
			PixelFx.play(self, str(ev[1]), ev[2], ev[3] if ev[3] != null else {})
		"svfx":
			if ev[3] != null:
				SkillVfx.play(self, str(ev[1]), ev[2], ev[3])
		"popup":
			spawn_popup(ev[1], str(ev[2]), ev[3])
		"beam":
			spawn_beam(ev[1], ev[2], ev[3])
		"bolt":
			var bt = net_by_id.get(int(ev[2]), null)
			if bt != null and ev[3] is Array and ev[3].size() >= 2:
				AttackBolt.show_only(self, ev[1], bt, ev[3][0], float(ev[3][1]))
		"sfx":
			if audio != null:
				audio.play(str(ev[1]), ev[2])
		"anim":
			var u = net_by_id.get(int(ev[1]), null)
			if u != null and is_instance_valid(u) and ev[3] != null:
				if terrain != null:
					terrain.reveal(u)   # attacking / casting from a bush reveals the hero (same rule as the host)
				if str(ev[2]) == "cast":
					u._cast = 0.45
				else:
					u._swing = 0.3
					if u.atk_range <= 3.0:
						CombatFx.melee_swing(self, u, ev[3])
				u._atk_dir = 1.0 if ev[3].x >= u.global_position.x else -1.0
				u.face_point(ev[3])


func _show_ping(p: Dictionary) -> void:
	var team = int(p.get("team", 0))
	var e = {"pos": p["pos"], "type": p.get("type", "danger"), "team": team, "slot": int(p.get("slot", -1)), "time": elapsed}
	ping_list.append(e)
	if ping_list.size() > 12:
		ping_list.pop_front()
	var col = Color(0.4, 0.7, 1.0) if team == player_team else Color(1.0, 0.4, 0.4)
	spawn_ring(e["pos"], 2.0, col)
	PixelFx.play(self, "level_up", e["pos"], {"scale": 0.7, "tint": col, "minor": true})


func _client_spawn(d: Dictionary) -> void:
	var id = int(d["id"])
	if net_by_id.has(id) and is_instance_valid(net_by_id[id]):
		return
	var u = Unit.new()
	u.unit_name = str(d["nm"])
	u.model_key = str(d["mk"])
	u.buff_kind = str(d["bk"])
	u.lane = int(d["ln"])
	var col: Color = d["co"]
	if str(d["k"]) in ["minion", "ranged_minion", "cannon"]:
		col = Color(0.3, 0.55, 0.35) if int(d["tm"]) == player_team else Color(0.6, 0.25, 0.25)
	u.setup_simple(str(d["k"]), int(d["tm"]), d["st"], self, col, d["sz"], bool(d["sh"]))
	u.position = d["pos"]
	u.home = d["home"]
	u.set_meta("born", int(d["born"]))
	if bool(d.get("sl", false)):
		u.set_meta("shadow_lord", true)
		boss_alerts.append({"team": int(d["tm"]), "lord": u})
	_spawn_id = id
	_add_unit(u)
	_spawn_id = -1


func _on_match_end(result: Dictionary) -> void:
	if ended_by_host:
		return
	ended_by_host = true
	var r = result.duplicate(true)
	r["player_team"] = player_team
	running = false
	finished = true
	sfx("victory" if int(r.get("winner", 0)) == player_team else "defeat")
	match_ended.emit(r)
