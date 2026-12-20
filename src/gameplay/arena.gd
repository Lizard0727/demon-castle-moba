class_name Arena
extends Node3D
## The 5v5 three-lane map and match rules (see design/game-brief.md, design/roadmap-v2.md).
## Builds the world in code from assets/data so the scene file stays trivial.
## Contracts: start(MatchConfig), signal match_ended(MatchResult), signal game_event(type, data).

signal match_ended(result)
signal notice(text)
signal game_event(type, data)

const AiRoles = preload("res://src/ai/ai_roles.gd")
const StructureRules = preload("res://src/gameplay/structure_rules.gd")
const StructureShieldFx = preload("res://src/gameplay/structure_shield_fx.gd")
const AttackMove = preload("res://src/gameplay/attack_move.gd")

var balance = {}
var heroes_data = []
var items_data = []
var units = []
var heroes = []
var hero_by_slot = {}
var running = false
var finished = false
var player = null
var player_team = 0
var match_config: Dictionary = {}
var camera = null
var geo = null            # MapGeo
var terrain = null        # MapTerrain: obstacles (collision, path finding) and bushes (hiding); see docs/maps.md
var map = null            # MapData: per-map positions (lanes, structures, spawns, camps, river); chosen by match_config["map"]
var elapsed = 0.0
var towers = {0: [], 1: []}       # lane towers + nexus towers still standing
var seals = {0: {}, 1: {}}        # lane index -> seal unit
var thrones = {}
var slots = []   # neutral slots: {kind, type, pos, unit, timer, warned}
var _font = null
var _pending_fountains = false
var fountains = []
var tower_rings = null   # TowerRings: tower range circles + threat colours
var atmo = null   # Atmosphere: scenery, particles, blood pools
var _shake = 0.0
var _kick = Vector3.ZERO      # directional camera kick (springs back), see kick()
var _kick_v = Vector3.ZERO
var _kick_hold := 0.0         # hit stop: seconds the camera kick stays at its peak (hold_kick)
var _shake_noise: FastNoiseLite = null
var _shake_t := 0.0
var _cam_base := Vector3.INF
var audio = null   # AudioFx
var announcer = null   # Announcer (voice + banners)
var combat_left = 0.0   # seconds of 'combat music' remaining
var wave_timer = 0.0
var wave_count = 0
var _spawn_queue = []
var beast_stacks = {0: 0, 1: 0}
var empower_left = {0: 0.0, 1: 0.0}   # boss buff: empowered minions for this team
var empower_lords = {0: [], 1: []}    # shadow lords that keep empower_left up (balance boss.empower_until_lord_dies)
var dark_tide_left = 0.0
var _dark_tide_next = 0.0
var _dark_tide_warned = false
var team_kills = [0, 0]
var team_towers = [0, 0]
var team_dragons = [0, 0]
var team_bosses = [0, 0]
var team_altars = [0, 0]    # lane altars (祭坛) each team has destroyed
var first_blood_slot = -1
var spectate_target = null
var cam_free = false           ## true: the camera is detached from the followed unit and looks at cam_free_pos (drag / edge pan)
var cam_free_pos = Vector3.ZERO ## world point a detached camera looks at
var cam_zoom := 1.3             ## camera distance multiplier (default +30% over the old view; mouse wheel changes it)
const CAM_ZOOM_MIN := 0.85
const CAM_ZOOM_MAX := 1.75
var _peek_t := -1.0             ## >=0 while a minimap press (camera peek) is held: seconds held
var cam_locked = false         ## true: panning is disabled and the camera always follows (touch lock toggle / Y key)
var _cam_drag = false          ## a left-drag camera pan (Alt + drag, or a touch drag on empty ground) is in progress
var _cam_drag_moved = false
var _cam_drag_start = Vector2.ZERO
var _tap_pending = false       ## touch mode: a world tap waits for its release (a drag becomes a camera pan instead of an order)
var _tap_pos = Vector2.ZERO
var aim_idx = -1               ## smart_cast off: the skill (0-3) that is being aimed with the mouse, else -1
var hold_idx = -1              ## hold-to-aim: the skill key (0-3) that is currently held down, else -1
var _hold_t0 = 0.0             ## ticks (ms) when the held skill key went down
var _aim_node = null          ## SkillPreview (pooled desktop skill / attack-range indicator)
var focus_target = null       ## enemy locked by a right click (red ring + marker while it stays the attack target)
var amove_pending := false    ## attack-move: A was pressed, the next left click on the ground is an attack-move order
var _amove_hint = null        ## pooled AttackMove.Hint (red ring under the cursor while amove_pending)
var _hold_btn := 0            ## hold-to-move: the mouse button that issued the last walk order while it stays held, else 0
var _hold_move_t := 0.0       ## seconds until the held walk order is re-issued toward the cursor
var cursor_override = null    ## tests: a fixed cursor position (screen px) used instead of the real mouse position
var _mouse_in_window := true  ## edge pan: false after the OS reports that the mouse left the window
var _focus_mark = null        ## pooled red target marker node (FocusMark)
var orders = {0: [], 1: []}   # player commands for AI teammates, see issue_command()
var ping_list = []          # recent pings: {pos, type, team, slot, time}
var _vision_t = 0.0
var chat_log = []
var cam_focus = Vector3.ZERO   # world point the camera looks at (visual culling)
var _last_kill_time = {}      # slot -> time of the last kill (multikill)
var _multi = {}               # slot -> current multikill count
var is_client = false         # true in ClientArena (online replica: no simulation, puppets fed by snapshots)
var net_tap: Callable = Callable()   # host side: NetHost installs it to mirror vfx/popups/rings to clients (src/net/net_host.gd)
var _net_next_id = 0          # net ids: structures + heroes get deterministic ids on host and client (same spawn order)


## Online hooks (overridden by ClientArena): send an input command to the host / per-frame puppet update.
func net_send(_cmd):
	pass


func puppet_tick(_u, _delta):
	pass


## Starts a match. `config_or_hero` is a MatchConfig Dictionary (design/roadmap-v2.md) or a hero id (practice shortcut).
func start(config_or_hero):
	balance = GameData.load_json(GameData.BALANCE_PATH)
	heroes_data = GameData.heroes()
	items_data = GameData.items()
	if config_or_hero is Dictionary:
		match_config = config_or_hero
	else:
		match_config = _default_config(config_or_hero)
	player_team = 0
	for pl in match_config["players"]:
		if pl.get("is_player", false):
			player_team = int(pl["team"])
	_font = load(GameData.FONT_PATH)
	map = MapData.new(str(match_config.get("map", "classic")), balance)
	balance["map"] = map.cfg   # merged map numbers: every balance["map"] reader sees the selected map
	# per-map structure toughness (docs/balance-v0.7.md): the compact classic map needs sturdier buildings than the canyon
	var shp := float(map.cfg.get("structure_hp_mult", 1.0))
	for sk in ["tower", "seal", "nexus_tower", "throne"]:
		if balance.has(sk):
			balance[sk]["hp"] = float(balance[sk]["hp"]) * shp
	StructureRules.prepare_balance(balance)   # crystal shot numbers derived from the nexus tower (docs/towers.md)
	geo = map.geo
	terrain = MapTerrain.new(map)
	audio = AudioFx.new()
	audio.fog_check = Callable(self, "fx_hidden")
	add_child(audio)
	audio.start_music()
	announcer = Announcer.new()
	add_child(announcer)
	announcer.setup(self, audio)
	atmo = Atmosphere.new()
	add_child(atmo)
	atmo.build(balance, _half(), geo, map)
	terrain.decals = atmo.bush_mats
	tower_rings = TowerRings.new()
	add_child(tower_rings)
	tower_rings.setup(self)
	_pending_fountains = true
	_build_camera()
	_spawn_structures()
	_spawn_heroes()
	audio.listener = player
	_setup_neutrals()
	wave_timer = balance["match"]["first_wave"]
	_dark_tide_next = balance["dark_tide"]["first"]
	spectate_target = null
	running = true
	game_event.connect(func(t, d):
		if t == "ai_ack" and hero_by_slot.has(d["slot"]):
			_ai_say(hero_by_slot[d["slot"]], "ack"))
	game_event.emit("match_start", {})


## Builds a default 5v5 config: chosen hero for the player, random heroes and AI levels for everyone else.
func _default_config(hero_id):
	var pool = []
	for h in heroes_data:
		if h["id"] != hero_id:
			pool.append(h["id"])
	pool.shuffle()
	var players = []
	var n = 0
	for team in [0, 1]:
		for i in 5:
			var is_pl = team == 0 and i == 0
			var hid = hero_id if is_pl else pool[(n) % pool.size()]
			if not is_pl:
				n += 1
			players.append({"slot": team * 5 + i, "team": team, "name": "你" if is_pl else "旅人%d" % (team * 5 + i), "hero": hid,
				"is_player": is_pl, "ai_level": "" if is_pl else AiLevels.pick(), "spells": []})
	return {"mode": "practice", "player_slot": 0, "players": players, "seed": 0}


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
	_tick_waves(delta)
	_tick_neutrals(delta)
	_tick_respawns(delta)
	_tick_events(delta)
	_tick_separation(delta)
	_vision_t -= delta
	if _vision_t <= 0.0:
		_vision_t = 0.2
		update_vision()
	_update_camera(delta)
	combat_left = max(0.0, combat_left - delta)
	_tick_empower(delta)
	StructureRules.tick(self, delta)
	if audio != null:
		var low = balance["sanity"]["low_threshold"]
		var heart = 0.0
		if player != null and not player.dead:
			heart = clamp((low - player.sanity) / low, 0.0, 1.0)
		audio.update_music(delta, combat_left > 0.0, heart)
		audio.set_boss_alert(_boss_alert_active())


## Boss-kill interlude music: on while a boss blessing is running and its shadow lord still marches; returns to the
## battle music as soon as either the blessing expires or the shadow lord dies.
var boss_alerts = []      # [{team, lord}]


func _boss_alert_active() -> bool:
	var live = []
	for e in boss_alerts:
		var lord = e["lord"]
		if empower_left.get(e["team"], 0.0) > 0.0 and lord != null and is_instance_valid(lord) and not lord.dead:
			live.append(e)
	boss_alerts = live
	return not live.is_empty()


## Boss minion buff: with boss.empower_until_lord_dies it lasts while a shadow lord of that team is alive and ends the
## moment the last one dies; a team without a lord (none spawned) falls back to the buff_secs timer.
func _tick_empower(delta):
	var until_lord = bool(balance.get("boss", {}).get("empower_until_lord_dies", false))
	for t in empower_left.keys():
		var live = []
		for l in empower_lords.get(t, []):
			if is_instance_valid(l) and not l.dead:
				live.append(l)
		var had = not empower_lords.get(t, []).is_empty()
		empower_lords[t] = live
		if until_lord and not live.is_empty():
			empower_left[t] = maxf(empower_left[t], 1.0)
		elif until_lord and had:
			empower_left[t] = 0.0
		else:
			empower_left[t] = max(0.0, empower_left[t] - delta)


# ---------------------------------------------------------------- world build

func _half():
	var h = balance["map"]["half_size"]
	return [float(h[0]), float(h[1])]


## Plays a sound cue at a world position; also marks combat for the music mixer.
func sfx(cue, pos = null):
	if audio != null:
		audio.play(cue, pos)


## Call when damage happens at `pos`: keeps the battle music layer up while the player is near it.
func note_combat(pos):
	if player != null and is_instance_valid(player) and player.global_position.distance_to(pos) < 16.0:
		combat_left = balance["audio"]["combat_window"] if balance.has("audio") else 6.0


## Death sound by unit kind.
func _death_sound(unit):
	var cue = "death_minion"
	match unit.kind:
		"hero":
			cue = "death_hero"
		"tower", "throne", "seal":
			cue = "tower_fall"
		"boss", "beast":
			cue = "boss_roar"
	if audio != null:
		audio.play(cue, unit.global_position)
	note_combat(unit.global_position)


## Adds camera shake (world units, decays quickly). Scaled by the player's screen-shake setting.
func shake(amount):
	_shake = min(_shake + amount * float(Settings.get_value("screen_shake")), 0.8)


## Punches the camera along a world vector (springs back).
func kick(v: Vector3) -> void:
	_kick_v += v * 14.0 * float(Settings.get_value("screen_shake"))


## Hit stop (CombatFx.hit_stop, visual only): the pending camera kick jumps to about its peak and stays there for `secs`,
## then springs back. Nothing else is slowed.
func hold_kick(secs: float) -> void:
	if _kick_hold <= 0.0:
		_kick += _kick_v * 0.03
		_kick_v = Vector3.ZERO
	_kick_hold = maxf(_kick_hold, secs)


## Blood/ichor burst and stain for a hit or kill. Neutral monsters bleed dark green.
func spawn_blood(unit, count, stain):
	if atmo == null or (unit.team != player_team and not unit.seen and unit.kind not in ["tower", "seal", "throne"]):
		return
	var col = Color(0.55, 0.04, 0.06)
	if unit.team == -1:
		col = Color(0.2, 0.45, 0.25)
	elif unit.kind in ["tower", "throne", "seal"]:
		col = Color(0.5, 0.45, 0.4)
	var pos = unit.global_position + Vector3(0, 1.0, 0)
	atmo.burst(pos, col, count, 6.0 if stain else 4.0)
	if stain:
		atmo.blood_pool(unit.global_position, col.darkened(0.3), 0.3 + count * 0.01)


func _build_camera():
	camera = Camera3D.new()
	camera.fov = 45.0
	camera.far = 260.0
	add_child(camera)
	camera.global_position = Vector3(0, 20, 14)
	camera.look_at(Vector3.ZERO)


var _cam_tgt = null


## Detaches the camera (if needed) and moves its focus by a world vector, clamped to the map. No-op while locked.
func cam_pan_world(d: Vector3) -> void:
	if cam_locked or camera == null:
		return
	if not cam_free:
		var tgt = camera_target()
		if tgt == null:
			return
		cam_free = true
		cam_free_pos = tgt.global_position
		_cam_tgt = tgt
	var half = _half()
	cam_free_pos = Vector3(clampf(cam_free_pos.x + d.x, -half[0], half[0]), 0.0, clampf(cam_free_pos.z + d.z, -half[1], half[1]))


## Pans the camera so the ground under the screen point `from` ends up under `to` (finger / mouse drag).
func cam_pan_screen(from: Vector2, to: Vector2, gain := 1.0) -> void:
	var a = ground_point(from)
	var b = ground_point(to)
	if a == null or b == null:
		return
	cam_pan_world(Vector3(a.x - b.x, 0.0, a.z - b.z) * gain)


## Player setting 视角灵敏度 (drag-pan gain, mouse and touch).
func cam_gain() -> float:
	return clampf(float(Settings.get_value("cam_sensitivity")), 0.5, 3.0)


## Mouse wheel zoom (delta > 0 zooms in).
func cam_zoom_step(delta: float) -> void:
	cam_zoom = clampf(cam_zoom - delta * 0.07, CAM_ZOOM_MIN, CAM_ZOOM_MAX)


## Minimap peek: the camera looks at `world_pos` without touching the hero's orders (unlocks a locked camera).
func cam_peek(world_pos: Vector3) -> void:
	if camera == null:
		return
	if cam_locked:
		cam_locked = false
	var tgt = camera_target()
	if tgt == null:
		return
	cam_free = true
	_cam_tgt = tgt
	var half = _half()
	cam_free_pos = Vector3(clampf(world_pos.x, -half[0], half[0]), 0.0, clampf(world_pos.z, -half[1], half[1]))


## Puts the camera back on the followed hero ("视角回到英雄", Space, portrait double click, touch button).
func cam_recenter() -> void:
	cam_free = false
	_cam_drag = false


## True while the camera is detached from the followed unit.
func cam_detached() -> bool:
	return cam_free


## Locks (follow, no panning) or unlocks the camera.
func cam_set_locked(v: bool) -> void:
	cam_locked = v
	if v:
		cam_recenter()


## The unit the camera follows: the player, or (while dead / spectating) an ally.
func camera_target():
	if player != null and is_instance_valid(player) and not player.dead and spectate_target == null:
		return player
	if spectate_target != null and is_instance_valid(spectate_target) and not spectate_target.dead:
		return spectate_target
	spectate_target = null
	if player != null and is_instance_valid(player) and not player.dead:
		return player
	return _pick_spectate(0)


func _pick_spectate(dirn):
	var list = []
	for h in heroes:
		if h.team == player_team and not h.dead and h != player:
			list.append(h)
	if list.is_empty():
		for h in heroes:
			if not h.dead and h != player:
				list.append(h)
	if list.is_empty():
		return player
	var idx = list.find(spectate_target)
	if idx == -1:
		return list[0]
	return list[(idx + dirn + list.size()) % list.size()]


## Switch the spectated hero (dirn +1 / -1). Used by the HUD while the player is dead.
func cycle_spectate(dirn = 1):
	spectate_target = _pick_spectate(dirn)
	return spectate_target


func _update_camera(delta):
	var tgt = camera_target()
	if tgt == null:
		return
	var offset = Vector3(0, balance["map"]["camera_height"], balance["map"]["camera_back"]) * cam_zoom
	_tick_aim()
	_tick_focus()
	_tick_controls(delta)
	if cam_free and (cam_locked or tgt != _cam_tgt):
		cam_free = false   # locked, or the followed unit changed (spectate / respawn): snap back
	_cam_tgt = tgt
	if cam_free:
		cam_focus = cam_free_pos
	else:
		cam_focus = tgt.global_position
	var target = cam_focus + offset
	# the follow position is kept apart from the shake / kick offsets, so offsets never accumulate
	if _cam_base == Vector3.INF:
		_cam_base = camera.global_position
	_cam_base = _cam_base.lerp(target, clamp(delta * 8.0, 0.0, 1.0))
	camera.global_position = _cam_base
	camera.look_at(camera.global_position - offset)
	var rd = clampf(delta / maxf(Engine.time_scale, 0.001), 0.0, 0.05)
	if _kick_hold > 0.0:
		_kick_hold -= rd   # hit stop: the kick stays where it is
	else:
		_kick_v += (-_kick * 320.0 - _kick_v * 26.0) * rd
		_kick += _kick_v * rd
	var off = _kick
	if _shake > 0.0:
		if _shake_noise == null:
			_shake_noise = FastNoiseLite.new()
			_shake_noise.frequency = 0.08
		_shake_t += rd * 60.0
		var k = _shake * _shake * 0.9
		off += Vector3(_shake_noise.get_noise_2d(_shake_t, 0.0), _shake_noise.get_noise_2d(0.0, _shake_t), _shake_noise.get_noise_2d(_shake_t, 50.0)) * k
		_shake = max(0.0, _shake - rd * 1.8)
	camera.global_position += off


# ----------------------------------------------------------------- spawning

func _add_unit(u):
	u.net_id = _net_next_id
	_net_next_id += 1
	units.append(u)
	add_child(u)
	u.died.connect(_on_unit_died)
	if net_tap.is_valid():
		net_tap.call("spawn", u)
	return u


func _light(parent, color, energy, rng, y):
	var light = OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = rng
	light.position = Vector3(0, y, 0)
	parent.add_child(light)


func _spawn_structures():
	var m = balance["map"]
	for team in [0, 1]:
		var side = -1.0 if team == 0 else 1.0
		var throne = Unit.new()
		throne.unit_name = "水晶"
		throne.setup_simple("throne", team, balance["throne"], self, Color(0.35, 0.3, 0.45), Vector3(3.0, 3.0, 3.0), true)
		throne.position = map.throne_pos(team)
		_add_unit(throne)
		_add_shield_fx(throne, 3.4, 3.4)
		thrones[team] = throne
		_light(throne, Color(0.6, 0.4, 0.9), 1.6, 12.0, 3.5)
		var nexus = []
		for np in map.nexus_positions(team):
			var nt = Unit.new()
			nt.unit_name = "水晶卫塔"
			nt.setup_simple("tower", team, balance["nexus_tower"], self, Color(0.45, 0.4, 0.3), Vector3(1.4, 5.0, 1.4), false)
			nt.tier = 3
			nt.set_meta("nexus", true)   # 水晶卫塔: once one falls, the other loses the no-minion protection (tower_backdoor_on)
			nt.position = np
			_add_unit(nt)
			towers[team].append(nt)
			nexus.append(nt)
			_light(nt, Color(1.0, 0.7, 0.35), 1.4, 10.0, 5.2)
		throne.req_all = nexus
		for lane in geo.lanes.size():
			var prev = null
			var lane_seal = null
			# seal (inhibitor) deepest, then inner and outer tower
			var s_list = ["seal", "t2", "t1"]
			for ti in s_list.size():
				var pos = map.structure_pos(team, lane, s_list[ti])
				var u = Unit.new()
				if ti == 0:
					u.unit_name = "祭坛"
					u.setup_simple("seal", team, balance["seal"], self, Color(0.5, 0.3, 0.6), Vector3(1.6, 3.4, 1.6), false)
					_add_shield_fx(u, 2.3, 3.4)
					u.set_meta("lane", lane)
					seals[team][lane] = u
					lane_seal = u
					_light(u, Color(0.7, 0.4, 1.0), 1.2, 9.0, 2.5)
				else:
					u.unit_name = "防御塔"
					u.setup_simple("tower", team, balance["tower"], self, Color(0.45, 0.4, 0.3), Vector3(1.4, 5.0, 1.4), false)
					u.tier = 3 - ti
					towers[team].append(u)
					_light(u, Color(1.0, 0.7, 0.35), 1.4, 10.0, 5.2)
				u.position = pos
				u.set_meta("lane", lane)
				# outer tower first, inner needs outer dead, seal needs inner dead
				u.shielded_by = prev if ti > 0 else null
				_add_unit(u)
				if ti == 0:
					pass
				prev = u
			# chain: outer (ti=2) has no shield; inner (ti=1) shielded by outer; seal (ti=0) shielded by inner
			var outer = null
			var inner = null
			for t in towers[team]:
				if t.get_meta("lane", -1) == lane and t.tier == 1:
					outer = t
				if t.get_meta("lane", -1) == lane and t.tier == 2:
					inner = t
			if outer != null:
				outer.shielded_by = null
			if inner != null:
				inner.shielded_by = outer
			lane_seal.shielded_by = inner
		# nexus towers need any seal dead
		var seal_list = seals[team].values()
		for nt in nexus:
			nt.req_any = seal_list


## Shield dome (StructureShieldFx) on a lane altar / the crystal; shows while its Unit.shield > 0.
func _add_shield_fx(u, r, h):
	var fx = StructureShieldFx.new()
	fx.name = "ShieldFx"
	u.add_child(fx)
	fx.setup(u, r, h)


func spawn_point(team, index):
	return map.spawn_point(team, index)


func _spawn_heroes():
	var by_team = {0: [], 1: []}
	for pl in match_config["players"]:
		var data = null
		for h in heroes_data:
			if h["id"] == pl["hero"]:
				data = h
		if data == null:
			data = heroes_data[0]
		var u = _make_hero(data, pl)
		by_team[int(pl["team"])].append(u)
		if pl.get("is_player", false):
			player = u
	for team in [0, 1]:
		_assign_lanes(by_team[team])
	_apply_runes()


## Lane assignment for a team: heroes' preferred lane (roster key "lane": top/mid/bot/jungle/support).
func _assign_lanes(list):
	var free = ["top", "jungle", "mid", "bot", "support"]
	var order = list.duplicate()
	order.sort_custom(func(a, b): return a.is_player and not b.is_player)
	for u in order:
		var pref = u.hero_data.get("lane", "mid")
		var pick = pref if pref in free else free[0]
		free.erase(pick)
		u.brain["role"] = pick
		u.lane = map.lane_for_role(pick)
		var idx = {"top": 0, "jungle": 1, "mid": 2, "bot": 3, "support": 4}[pick]
		u.set_meta("spawn_index", idx)
		u.position = spawn_point(u.team, idx)


## 铭文徽记: every hero gets the rune of the lane it was assigned (brain.role) from its player's loadout
## (MatchConfig player "runes", src/meta/runes.gd). Players without a loadout (old configs / tests) get none.
func _apply_runes():
	for u in heroes:
		apply_rune(u)


## (Re)applies `u`'s rune for its current role; AiRoles.apply_team calls it again after re-assigning AI roles.
func apply_rune(u):
	if bool(match_config.get("no_runes", false)):
		return
	var loadout = u.get_meta("rune_loadout", {})
	if not (loadout is Dictionary) or loadout.is_empty():
		return
	var lane = str(u.brain.get("role", u.hero_data.get("lane", "mid")))
	var res = Runes.resolve(lane, loadout.get(lane, {}))
	var hp_ratio = u.hp / maxf(u.max_hp, 1.0)
	u.rune_bonus = res["bonus"]
	u.rune_passive = res["passive"]
	u.rune_info = {"rune": res["rune"], "level": res["level"], "effect": res["effect"], "stats": res["stats"], "lane": lane} if str(res["rune"]) != "" else {}
	u.rebuild_item_bonus()
	u.hp = u.max_hp * hp_ratio


func _make_hero(data, pl):
	var u = Unit.new()
	u.slot = int(pl["slot"])
	u.display_name = pl.get("name", data["name"])
	u.ai_level = pl.get("ai_level", "")
	u.setup_hero(data, int(pl["team"]), pl.get("is_player", false), self)
	if pl.get("remote", false):
		u.remote_human = true   # online human on the host: obeys net commands instead of HeroAI (see src/net/net_host.gd)
		u.remote_auto_learn = bool(pl.get("auto_learn", true))
	var rng_sp = RandomNumberGenerator.new()
	rng_sp.seed = int(pl["slot"]) * 7919 + 13
	for sid in SummonerSpells.fix_choice(pl.get("spells", []), data, rng_sp, not bool(pl.get("is_player", false)) and not bool(pl.get("remote", false))):
		u.spells.append({"id": sid, "cd_left": 0.0})
	if pl.get("runes", null) is Dictionary:
		u.set_meta("rune_loadout", pl["runes"])
	u.set_meta("spawn_index", int(pl["slot"]) % 5)
	u.position = spawn_point(u.team, int(pl["slot"]) % 5)
	_add_unit(u)
	heroes.append(u)
	hero_by_slot[u.slot] = u
	return u


# ------------------------------------------------------------- minion waves

func _tick_waves(delta):
	wave_timer -= delta
	if wave_timer <= 0.0:
		wave_timer = balance["match"]["wave_interval"]
		wave_count += 1
		_queue_wave()
	var stag = balance["match"]["stagger"]
	for q in _spawn_queue:
		q["delay"] -= delta
	while not _spawn_queue.is_empty() and _spawn_queue[0]["delay"] <= 0.0:
		var q = _spawn_queue.pop_front()
		_spawn_minion(q["team"], q["lane"], q["kind"])
	if wave_count == 0 and wave_timer <= 2.0 and not _warned_wave:
		_warned_wave = true
		game_event.emit("minions_soon", {})


var _warned_wave = false


func _queue_wave():
	sfx("horn")
	game_event.emit("minions_spawn", {"wave": wave_count})
	var cfg = balance["match"]
	for team in [0, 1]:
		for lane in geo.lanes.size():
			var kinds = []
			for i in int(cfg["wave_size"]):
				kinds.append("minion")
			kinds.append("ranged_minion")
			if wave_count % int(cfg["cannon_every"]) == 0:
				kinds.append("cannon")
			var enemy_seal = seals[1 - team].get(lane, null)
			if not is_instance_valid(enemy_seal) or enemy_seal.dead:
				kinds.append("super_minion")
			if empower_left[team] > 0.0:
				kinds.append("super_minion")
			if StructureRules.guards_active(self, team):   # all lane altars down: 保塔兵 in every lane
				for i in int(balance["guard_minion"].get("per_lane", 2)):
					kinds.append("guard_minion")
			var d = 0.0
			for k in kinds:
				_spawn_queue.append({"team": team, "lane": lane, "kind": k, "delay": d})
				d += cfg["stagger"]
	_spawn_queue.sort_custom(func(a, b): return a["delay"] < b["delay"])


func _spawn_minion(team, lane, kind):
	var u = Unit.new()
	var st = balance[kind].duplicate()
	var guard = kind == "guard_minion"
	if guard:   # 保塔兵: a super minion body with its own stats and name
		kind = "super_minion"
		u.unit_name = str(st.get("name", "保塔兵"))
		u.set_meta("guard", true)
	var scale_w = 1.0 + 0.04 * wave_count
	st["hp"] *= scale_w
	st["atk"] *= 1.0 + 0.03 * wave_count
	if empower_left[team] > 0.0 and kind != "super_minion":
		st["hp"] *= 1.3
		st["atk"] *= 1.3
	var shade = Color(0.3, 0.55, 0.35) if team == player_team else Color(0.6, 0.25, 0.25)
	var size = Vector3(0.8, 1.0, 0.8)
	if kind == "ranged_minion":
		size = Vector3(0.5, 1.2, 0.5)
	elif kind == "super_minion":
		size = Vector3(1.1, 1.6, 1.1) if not guard else Vector3(1.2, 1.7, 1.2)
	elif kind == "cannon":
		size = Vector3(0.9, 1.3, 0.9)
	u.setup_simple(kind, team, st, self, shade, size, false)
	u.lane = lane
	var pos = geo.sample(lane, balance["map"]["minion_s"] if team == 0 else 1.0 - balance["map"]["minion_s"])
	u.position = pos + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6))
	u.wp_index = 1
	_add_unit(u)


## Spawns a skill summon (see Skills._summon): spec {hp, atk, range, atk_cd, speed, secs, style, ai, count}.
func spawn_summon(owner_unit, spec, pos, power):
	var u = Unit.new()
	var st = {"hp": spec.get("hp", 300.0) * power, "atk": spec.get("atk", 30.0) * power, "range": spec.get("range", 2.0),
		"atk_cd": spec.get("atk_cd", 1.0), "speed": spec.get("speed", 5.0), "armor": spec.get("armor", 0.0), "gold": 0.0, "xp": 0.0}
	u.unit_name = spec.get("name", "召唤物")
	u.summon_owner = owner_unit
	u.summon_ai = spec.get("ai", "melee")
	u.life_left = spec.get("secs", 10.0)
	u.model_key = "summon_" + spec.get("style", "wisp")
	var hs = spec.get("size", 1.0)
	u.setup_simple("summon", owner_unit.team, st, self, Color(0.7, 0.5, 1.0), Vector3(0.8 * hs, 1.2 * hs, 0.8 * hs), false)
	u.position = clamp_point(pos)
	_add_unit(u)
	if not _kit_poof("_summon", owner_unit, u.position):   # smoke and dust (the pixel poof read as a white ball)
		PixelFx.play(self, "poof", u.position, {"scale": 0.6})
	return u


func remove_summon(u):
	units.erase(u)
	if is_instance_valid(u):
		if not _kit_poof("_unsummon", u.summon_owner, u.global_position):
			PixelFx.play(self, "poof", u.global_position, {"scale": 0.5, "minor": true})
		u.queue_free()


func _kit_poof(key: String, owner_unit, pos: Vector3) -> bool:
	if not FxKit.has_recipe(key):
		return false
	var col = Color(0.7, 0.7, 0.8)
	if owner_unit != null and is_instance_valid(owner_unit) and "_color" in owner_unit:
		col = owner_unit._color
	var c = Vector3(pos.x, 0, pos.z)
	return FxKit.play(self, key, col, VfxStyle.accent_of(owner_unit, col) if owner_unit != null and is_instance_valid(owner_unit) else col,
		{"center": c, "origin": c, "radius": 1.0, "dir": Vector3.FORWARD, "from": c, "to": c})


# ---------------------------------------------------------------- neutrals

func _setup_neutrals():
	for c in map.camps():
		slots.append({"kind": "camp", "type": c["type"], "side": c.get("side", -1), "pos": c["pos"],
			"unit": null, "timer": 25.0, "warned": false})
	slots.append({"kind": "beast", "type": "beast", "pos": map.beast_pos(), "unit": null,
		"timer": balance["beast"]["first_spawn"], "warned": false})
	slots.append({"kind": "boss", "type": "boss", "pos": map.boss_pos(), "unit": null,
		"timer": balance["boss"]["first_spawn"], "warned": false})


func _tick_neutrals(delta):
	for s in slots:
		if s["unit"] == null:
			s["timer"] -= delta
			if s["kind"] in ["beast", "boss"] and not s["warned"] and s["timer"] <= balance[s["kind"]]["warn_secs"]:
				s["warned"] = true
				game_event.emit("dragon_spawn_soon" if s["kind"] == "beast" else "boss_spawn_soon", {"secs": int(maxf(s["timer"], 0.0))})
			if s["timer"] <= 0.0:
				_spawn_slot(s)


func _spawn_slot(s):
	var u = Unit.new()
	match s["kind"]:
		"boss":
			u.unit_name = "沉眠魔王"
			u.setup_simple("boss", -1, balance["boss"], self, Color(0.4, 0.1, 0.35), Vector3(3.0, 3.6, 3.0), true)
			game_event.emit("boss_spawned", {})
			notice.emit("魔王苏醒了！")
		"beast":
			u.unit_name = "深渊巨兽"
			u.setup_simple("beast", -1, balance["beast"], self, Color(0.1, 0.4, 0.45), Vector3(2.8, 3.2, 2.8), true)
			game_event.emit("dragon_spawned", {})
			notice.emit("深渊巨兽浮出水面！")
		_:
			if s["type"] == "small":
				u.unit_name = "异种"
				u.model_key = "camp_small_a" if (int(s["pos"].x + s["pos"].z) % 2 == 0) else "camp_small_b"
				u.setup_simple("camp", -1, balance["camp"], self, Color(0.5, 0.2, 0.45), Vector3(1.2, 1.2, 1.2), false)
			else:
				u.unit_name = "灯魂守卫" if s["type"] == "buff_light" else "血怒兽"
				u.model_key = "camp_" + s["type"]
				u.buff_kind = "clarity" if s["type"] == "buff_light" else "fury"
				u.setup_simple("camp", -1, balance["camp_buff"], self, Color(0.3, 0.5, 0.7) if s["type"] == "buff_light" else Color(0.7, 0.2, 0.2), Vector3(1.6, 1.6, 1.6), true)
	u.position = s["pos"]
	u.home = s["pos"]
	_add_unit(u)
	s["unit"] = u
	s["warned"] = false


func _tick_respawns(delta):
	for h in heroes:
		if h.dead:
			h.respawn_left -= delta
			if h.respawn_left <= 0.0:
				h.revive(spawn_point(h.team, int(h.get_meta("spawn_index"))))
				PixelFx.play(self, "respawn", h.global_position, {"scale": 0.9})
				if h == player:
					spectate_target = null
					game_event.emit("player_revived", {})
					sfx("buy")
				else:
					game_event.emit("hero_revived", {"slot": h.slot, "team": h.team})


func _tick_events(delta):
	var dt = balance["dark_tide"]
	if dark_tide_left > 0.0:
		dark_tide_left -= delta
		if dark_tide_left <= 0.0:
			dark_tide_left = 0.0
			game_event.emit("dark_tide_end", {})
			_dark_tide_next = elapsed + dt["interval"]
			_dark_tide_warned = false
			if atmo != null:
				atmo.set_darkness(0.0)
	else:
		if not _dark_tide_warned and elapsed >= _dark_tide_next - dt["warn_secs"]:
			_dark_tide_warned = true
			game_event.emit("dark_tide_soon", {"secs": int(dt["warn_secs"])})
		if elapsed >= _dark_tide_next:
			dark_tide_left = dt["duration"]
			game_event.emit("dark_tide_start", {})
			notice.emit("黑潮来袭：黑暗中的理智流失加剧！")
			if atmo != null:
				atmo.set_darkness(1.0)


# ------------------------------------------------------------------ events

## Hook for Unit.take_damage: attacker is already resolved to a hero for summons.
func on_damage(attacker, victim, amount):
	if victim.kind == "camp" and attacker.kind == "hero" and amount > 0.0:
		_assist_hint(victim, attacker)
	if victim.kind == "throne" and attacker.team != victim.team:
		var t = float(victim.get_meta("warn_t", -100.0))
		if elapsed - t > 25.0:
			victim.set_meta("warn_t", elapsed)
			game_event.emit("nexus_attacked", {"team": victim.team})


const ACK_LINES = ["收到", "好的", "来了", "马上到", "OK", "走起"]
const KILL_LINES = ["漂亮", "nice", "拿下", "这个简单"]


## AI teammate chat reaction (kind: death, kill, ack). Style depends on the AI level's chat lines.
func _ai_say(h, kind):
	if h == null or h.is_player or h.ai_level == "" or h.ai_level == "afk":
		return
	var lines
	match kind:
		"ack":
			lines = ACK_LINES
		"kill":
			lines = KILL_LINES
		_:
			lines = AiLevels.get_level(h.ai_level).get("chat", [])
	if lines.is_empty():
		return
	if elapsed - h.brain.get("last_chat", -100.0) < 12.0:
		return
	h.brain["last_chat"] = elapsed
	send_chat(h.slot, lines[randi() % lines.size()], true)


func team_buff_damage(team):
	return beast_stacks.get(team, 0) * balance["beast"]["stack_dmg"]


## Active team-wide neutral buffs for the HUD: [{id, name, desc, color, secs_left, stacks}].
func team_buffs(team):
	var out = []
	if beast_stacks.get(team, 0) > 0:
		out.append({"id": "beast", "name": balance["beast"]["buff_name"], "desc": balance["beast"]["buff_desc"], "color": Color(0.2, 0.8, 0.85),
			"secs_left": -1.0, "stacks": beast_stacks[team]})
	var left = 0.0
	for h in heroes:
		if h.team == team and not h.dead:
			left = maxf(left, h.team_buff_left)
	if left > 0.0:
		out.append({"id": "boss", "name": balance["boss"]["buff_name"], "desc": balance["boss"]["buff_desc"], "color": Color(0.75, 0.3, 0.85),
			"secs_left": left, "stacks": 1})
	return out


## Gold each team has earned in the match so far ([team 0, team 1], ints), for the scoreboard's 经济差.
func team_gold_totals() -> Array:
	var tg = [0, 0]
	for h in heroes:
		if is_instance_valid(h) and h.team >= 0 and h.team <= 1:
			tg[h.team] += int(h.stats.get("gold_earned", 0))
	return tg


func give_gold(h, amount):
	if h == null or not is_instance_valid(h) or h.kind != "hero":
		return
	h.gold += amount
	h.stats["gold_earned"] += amount


func _credit_hero(killer):
	if killer == null or not is_instance_valid(killer):
		return null
	if killer.kind == "summon" and killer.summon_owner != null and is_instance_valid(killer.summon_owner):
		killer = killer.summon_owner
	return killer if killer.kind == "hero" else null


func _on_unit_died(unit, killer):
	_death_sound(unit)
	spawn_blood(unit, 24 if unit.kind in ["hero", "boss", "beast", "camp"] else 12, true)
	var kh = _credit_hero(killer)
	if unit.kind == "hero":
		_on_hero_died(unit, killer, kh)
		return
	if unit.kind == "summon":
		units.erase(unit)
		unit.queue_free()
		return
	var helper = null
	if unit.kind == "camp" and kh != null:
		var pair = jungle_assist_pair(unit, kh)   # early-game jungle assist (docs/jungle.md): credit goes to the jungler
		if not pair.is_empty():
			helper = pair["helper"]
			_log_camp_kill(unit, kh, pair["jungler"])
			kh = pair["jungler"]
		else:
			_log_camp_kill(unit, kh, kh)
	elif unit.kind == "camp":
		_log_camp_kill(unit, null, null)
	_reward_for(unit, killer, kh, helper)
	if kh != null:
		if unit.kind in ["minion", "ranged_minion", "super_minion", "cannon"]:
			kh.stats["minions"] += 1
		elif unit.team == -1:
			kh.stats["monsters"] += 1
		elif unit.kind == "tower":
			kh.stats["towers"] += 1
	_jungle_kill_heal(unit, kh)
	match unit.kind:
		"throne":
			units.erase(unit)
			_finale(unit)
			return
		"tower", "seal":
			_on_structure_died(unit, killer, kh)
			if unit.kind == "tower" and int(unit.tier) == 2:   # inner tower down: the lane altar behind it gets its shield
				StructureRules.on_front_tower_down(self, seals[unit.team].get(int(unit.get_meta("lane", -1)), null))
		"beast":
			_on_beast_died(unit, killer, kh)
		"boss":
			_on_boss_died(unit, killer, kh)
		"camp":
			if unit.buff_kind != "" and kh != null:
				kh.add_status(unit.buff_kind, balance["camp_buff"]["buff_secs"])
				spawn_popup(kh.global_position + Vector3(0, 3.2, 0), "获得 " + unit.unit_name + " 之力", Color(0.6, 0.9, 1.0))
	for s in slots:
		if s["unit"] == unit:
			s["unit"] = null
			var key = "camp_buff" if (s["kind"] == "camp" and s["type"] != "small") else s["kind"]
			s["timer"] = balance[key]["respawn"]
			s["warned"] = false
	units.erase(unit)
	if unit.kind == "tower":
		towers[unit.team].erase(unit)
	if unit.kind == "minion" or unit.kind == "ranged_minion" or unit.kind == "camp" or unit.kind == "cannon" or unit.kind == "super_minion":
		PixelFx.play(self, "poof", unit.global_position, {"scale": 0.7, "minor": true})
		unit.queue_free()
	else:
		_collapse(unit)


## Camp kill log for tests / balance: [{t, killer (slot), role, credited (slot)}]. Capped.
var camp_log: Array = []


func _log_camp_kill(unit, kh, credited):
	if camp_log.size() < 400:
		camp_log.append({"t": elapsed, "killer": kh.slot if kh != null else -1, "role": AiRoles.role_of(kh) if kh != null else "",
			"credited": credited.slot if credited != null else -1, "buff": unit.buff_kind != ""})


## True for a jungler: lane role jungle AND carries 猎杀 (docs/jungle.md `jungle.assist`).
static func is_jungler(h) -> bool:
	return h != null and is_instance_valid(h) and h.kind == "hero" and AiRoles.role_of(h) == "jungle" and has_smite(h)


## Early-game jungle assist (balance `jungle.assist`): before `early_secs`, a camp killed with the jungler present
## (alive, within `range` of the camp, hit the camp within `recent_secs`) pays the jungler: {jungler, helper (a non-jungler
## ally who also hit it, or null)} credited by kill `kh`. {} = normal rules (late game, no jungler nearby, kh not involved).
func jungle_assist_pair(camp, kh) -> Dictionary:
	var a = balance.get("jungle", {}).get("assist", {})
	if a.is_empty() or camp.kind != "camp" or kh == null or not is_instance_valid(kh) or elapsed >= float(a.get("early_secs", 120.0)):
		return {}
	var rng = float(a.get("range", 12.0))
	var recent = elapsed - float(a.get("recent_secs", 8.0))
	var jg = null
	var helper = null
	for h in heroes:
		if h.dead or h.team != kh.team or h.distance_to(camp) > rng or float(camp._damage_log.get(h.get_instance_id(), -1.0e9)) < recent:
			continue
		if Arena.is_jungler(h):
			jg = h
		elif helper == null or h == kh:
			helper = h
	if jg == null or helper == null:
		return {}   # nobody to help (or only the jungler fought it): normal rules
	if kh != jg and kh != helper:
		helper = kh
	return {"jungler": jg, "helper": helper}


## Floating hint for a human helper (throttled): the camp's rewards go to the jungler. Host side; popups are replicated.
func _assist_hint(camp, attacker):
	if attacker.kind != "hero" or not (attacker.is_player or attacker.remote_human) or Arena.is_jungler(attacker):
		return
	var a = balance.get("jungle", {}).get("assist", {})
	if elapsed - float(attacker.get_meta("assist_hint_t", -100.0)) < float(a.get("hint_every", 6.0)):
		return
	if jungle_assist_pair(camp, attacker).is_empty():
		return
	attacker.set_meta("assist_hint_t", elapsed)
	spawn_popup(attacker.global_position + Vector3(0, 3.6, 0), str(a.get("hint", "野怪收益归拾荒者")), Color(1.0, 0.85, 0.4))


## Jungle kill heal (docs/jungle.md): the killer hero alone heals `kill_heal_pct_camp` (plain camps) / `kill_heal_pct_buff`
## (buff camps and the 深渊巨兽) of MAX HP; 魔王 and everything else heal 0. A dead killer gets nothing.
func _jungle_kill_heal(unit, kh):
	if kh == null or not is_instance_valid(kh) or kh.dead or kh.kind != "hero":
		return
	var j = balance.get("jungle", {})
	var pct = 0.0
	match unit.kind:
		"camp":
			pct = float(j.get("kill_heal_pct_buff", 0.1)) if unit.buff_kind != "" else float(j.get("kill_heal_pct_camp", 0.25))
		"beast":
			pct = float(j.get("kill_heal_pct_buff", 0.1))
		"boss":
			pct = float(j.get("kill_heal_pct_boss", 0.0))
	if pct <= 0.0:
		return
	var before = kh.hp
	kh.heal(kh.max_hp * pct)
	var got = kh.hp - before
	if got >= 1.0:
		spawn_popup(kh.global_position + Vector3(0, 2.8, 0), "+%d" % int(round(got)), Color(0.45, 1.0, 0.5))
		PixelFx.play(self, "soul_rise", kh.global_position, {"scale": 0.5, "minor": true, "tint": Color(0.4, 1.0, 0.5)})


## Chinese display name of whatever landed the killing blow (hero, minion, jungle camp, boss, tower ...); "" when unknown.
func killer_label(k) -> String:
	if k == null or not is_instance_valid(k):
		return ""
	if k.kind == "hero":
		return k.display_name if k.display_name != "" else k.unit_name
	if k.kind == "summon" and k.summon_owner != null and is_instance_valid(k.summon_owner):
		return "%s的召唤物" % killer_label(k.summon_owner)
	if bool(k.get_meta("shadow_lord", false)):
		return "魔王之影"
	if bool(k.get_meta("guard", false)):
		return "保塔兵"
	var by_kind = {"minion": "小兵", "ranged_minion": "远程小兵", "super_minion": "超级小兵", "cannon": "炮车", "camp": "野怪", "boss": "魔王", "beast": "深渊巨兽", "tower": "防御塔", "throne": "水晶", "seal": "祭坛", "inhibitor": "祭坛", "fountain": "泉水"}
	if by_kind.has(k.kind):
		return by_kind[k.kind] if k.kind in ["minion", "ranged_minion", "super_minion", "cannon", "boss", "beast"] or k.unit_name == "" else k.unit_name
	return k.unit_name


func _on_hero_died(unit, killer, kh):
	var hc = balance["hero"]
	var victim_streak = unit.stats["streak"]
	unit.stats["deaths"] += 1
	unit.stats["streak"] = 0
	unit.visible = false
	unit.clear_death_state()   # no recall / dash / recast window left over for after the respawn
	unit.respawn_left = minf(balance["match"]["respawn_max"], balance["match"]["respawn_base"] + balance["match"]["respawn_per_level"] * unit.level + elapsed / 60.0 * 1.5)
	if unit.team_buff_left > 0.0:
		unit.respawn_left *= balance["boss"]["buff_respawn_mult"]
	PixelFx.play(self, "shatter", unit.global_position, {"scale": 1.0, "height": 0.6})
	PixelFx.play(self, "soul_rise", unit.global_position, {"scale": 0.9})
	SkillVfx.play(self, "death", unit._color if "_color" in unit else Color.WHITE, VfxStyle.decorate({"center": unit.global_position, "amount": 1.0}, unit, Color.WHITE))
	announcer.hero_voice(unit, "death")
	var killer_team = -2
	if killer != null and is_instance_valid(killer):
		killer_team = killer.team
	var data = {"victim_slot": unit.slot, "victim_team": unit.team, "killer_slot": -1, "killer_team": killer_team, "assists": [],
		"streak": 0, "multikill": 0, "first_blood": false, "shutdown": false, "ace": false, "killer_kind": killer.kind if killer != null and is_instance_valid(killer) else "", "killer_name": killer_label(killer)}
	if killer_team != -2 and killer_team != unit.team:
		team_kills[killer_team] += 1
	if kh != null and kh.team != unit.team:
		kh.stats["kills"] += 1
		kh.stats["streak"] += 1
		kh.stats["best_streak"] = max(kh.stats["best_streak"], kh.stats["streak"])
		var bounty = hc["gold_kill"] + hc["streak_gold"] * min(victim_streak, 5)
		if victim_streak >= 3:
			bounty += hc["shutdown_gold"]
			data["shutdown"] = true
		give_gold(kh, bounty)
		_grant_xp(kh, hc["xp_kill"])
		kh.on_scored_kill(unit)
		data["killer_slot"] = kh.slot
		data["streak"] = kh.stats["streak"]
		if first_blood_slot == -1:
			first_blood_slot = kh.slot
			data["first_blood"] = true
		var last = _last_kill_time.get(kh.slot, -100.0)
		_multi[kh.slot] = (_multi.get(kh.slot, 0) + 1) if elapsed - last <= hc["multikill_window"] else 1
		_last_kill_time[kh.slot] = elapsed
		data["multikill"] = _multi[kh.slot]
		for h in heroes:
			if h == kh or h.team != kh.team:
				continue
			if unit._damage_log.has(h.get_instance_id()) and elapsed - unit._damage_log[h.get_instance_id()] <= hc["assist_window"]:
				h.stats["assists"] += 1
				give_gold(h, hc["assist_gold"])
				_grant_xp(h, hc["xp_kill"] * float(hc["xp_support_assist_ratio"] if is_support_hero(h) else hc["xp_assist_ratio"]))
				data["assists"].append(h.slot)
				h.on_scored_kill(unit, true)
		spawn_popup(unit.global_position + Vector3(0, 3.4, 0), "击杀！", Color(1.0, 0.35, 0.3))
	var all_dead = true
	for h in heroes:
		if h.team == unit.team and not h.dead:
			all_dead = false
	data["ace"] = all_dead and killer_team != -2 and killer_team != unit.team
	if unit != player and randf() < 0.22:
		_ai_say(unit, "death")
	if kh != null and kh != player and randf() < 0.12:
		_ai_say(kh, "kill")
	if unit == player:
		game_event.emit("player_died", {"killer_slot": data["killer_slot"], "respawn": unit.respawn_left})
		spectate_target = null
	game_event.emit("kill", data)


func _on_structure_died(unit, killer, kh):
	var other = 1 - unit.team
	var lane = int(unit.get_meta("lane", -1))
	if unit.kind == "tower":
		team_towers[other] += 1
		for h in heroes:
			if h.team == other:
				give_gold(h, balance["hero"]["tower_team_gold"])
		game_event.emit("tower_destroyed", {"team": unit.team, "lane": lane, "tier": unit.tier, "killer_slot": kh.slot if kh != null else -1})
	else:
		team_altars[other] += 1
		game_event.emit("inhibitor_destroyed", {"team": unit.team, "lane": lane})
		notice.emit("%s %s被破坏，%s超级小兵出击" % ["我方" if unit.team == player_team else "敌方", Announcer.place_name(self, lane, "祭坛"), "敌方" if unit.team == player_team else "我方"])
		seals[unit.team].erase(lane)


func _on_beast_died(unit, killer, kh):
	var team = killer.team if killer != null and is_instance_valid(killer) and killer.team >= 0 else -1
	if team < 0 and kh != null:
		team = kh.team
	if team < 0:
		return
	beast_stacks[team] = mini(int(balance["beast"]["max_stacks"]), beast_stacks[team] + 1)
	team_dragons[team] += 1
	for h in heroes:
		if h.team == team:
			give_gold(h, balance["beast"]["stack_gold"])
	game_event.emit("dragon_slain", {"team": team, "stacks": beast_stacks[team]})


func _on_boss_died(unit, killer, kh):
	var team = killer.team if killer != null and is_instance_valid(killer) and killer.team >= 0 else -1
	if team < 0 and kh != null:
		team = kh.team
	if team < 0:
		return
	team_bosses[team] += 1
	for h in heroes:
		if h.team == team:
			h.team_buff_left = balance["boss"]["buff_secs"]
			give_gold(h, 150)
	empower_left[team] = balance["boss"]["buff_secs"]
	var lord = _spawn_shadow_lord(team, unit.global_position)
	boss_alerts.append({"team": team, "lord": lord})
	if lord != null:
		empower_lords[team].append(lord)
	notice.emit("%s击败魔王：%s，魔王之影为他们推线！" % ["我方" if team == player_team else "敌方", balance["boss"]["buff_name"]])
	game_event.emit("boss_slain", {"team": team})


## 魔王之影: a giant allied lord that marches down the most advanced lane after a boss kill.
func _spawn_shadow_lord(team, from_pos):
	var cfg = balance["boss"]["shadow"]
	var enemy = 1 - team
	var best_lane = 1
	var best_score = 1e9
	for lane in range(3):
		var left = 0
		for t in towers[enemy]:
			if is_instance_valid(t) and not t.dead and t.lane == lane:
				left += 1
		var d = geo.sample(lane, geo.project(lane, from_pos)).distance_to(from_pos)
		var score = left * 100.0 + d
		if score < best_score:
			best_score = score
			best_lane = lane
	var st = cfg.duplicate()
	st["hp"] *= 1.0 + 0.03 * wave_count
	var u = Unit.new()
	u.unit_name = cfg["name"]
	u.model_key = "boss"
	var sz = cfg["size"]
	u.setup_simple("super_minion", team, st, self, Color(0.55, 0.2, 0.6), Vector3(sz[0], sz[1], sz[2]), true)
	u.lane = best_lane
	u.set_meta("shadow_lord", true)
	var path = geo.path_for(team, best_lane)
	var pos = geo.sample(best_lane, geo.project(best_lane, from_pos))
	var idx = 0
	var bd = 1e9
	for i in range(path.size()):
		var dd = Vector2(path[i].x - pos.x, path[i].z - pos.z).length()
		if dd < bd:
			bd = dd
			idx = i
	u.wp_index = mini(idx + 1, path.size() - 1)
	u.position = pos
	_add_unit(u)
	PixelFx.play(self, "dark_explosion", pos, {"scale": 1.4})
	shake(0.3)
	sfx("boss_roar")
	return u


## Tower/seal collapse: the structure sinks and breaks apart in a dust and ember burst.
func _collapse(unit):
	shake(0.35 if unit.kind == "tower" else 0.5)
	PixelFx.play(self, "explosion_big", unit.global_position, {"scale": 1.3 if unit.kind == "tower" else 1.0})
	PixelFx.play(self, "dark_explosion", unit.global_position, {"scale": 1.0, "height": 1.0})
	if atmo != null:
		atmo.burst(unit.global_position + Vector3(0, 1.5, 0), Color(0.45, 0.4, 0.35), 40, 9.0)
		atmo.rubble(unit.global_position, 2.0 if unit.kind == "tower" else 1.6)
	var tw = create_tween()
	tw.tween_property(unit, "position:y", -4.0, 1.4).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(unit, "rotation:z", 0.25, 1.4)
	tw.tween_callback(unit.queue_free)
	for c in unit.get_children():
		if c is OmniLight3D:
			c.queue_free()


func _reward_for(unit, killer, kh, helper = null):
	if unit.reward_gold <= 0.0 and unit.reward_xp <= 0.0:
		return
	var team = -2
	if killer != null and is_instance_valid(killer):
		team = killer.team
	if helper != null and kh != null and Unit.valid(helper):   # jungle assist: the jungler gets it all, the helper a small bonus
		var a = balance["jungle"]["assist"]
		_grant_xp(kh, unit.reward_xp)
		_grant_xp(helper, unit.reward_xp * float(a.get("helper_xp_pct", 0.15)))
		give_gold(kh, unit.reward_gold * (1.0 + (kh.item_bonus["camp_gold"] if unit.team == -1 else 0.0)))
		give_gold(helper, unit.reward_gold * float(a.get("helper_gold_pct", 0.15)))
		return
	var near = []
	for h in heroes:
		if not h.dead and h.team == team and h.team != unit.team and h.distance_to(unit) <= balance["hero"]["xp_range"]:
			near.append(h)
	for h in near:
		_grant_xp(h, unit.reward_xp / near.size())
	if kh != null and kh.team != unit.team:
		give_gold(kh, unit.reward_gold * (1.0 + (kh.item_bonus["camp_gold"] if unit.team == -1 else 0.0)))
	else:
		for h in near:
			give_gold(h, unit.reward_gold * 0.5 / near.size())


## Experience needed to go from `lvl` to `lvl + 1` (data-driven: xp_base + xp_step * level).
func xp_needed(lvl):
	var cfg = balance["hero"]
	return float(cfg["xp_base"]) + float(cfg["xp_step"]) * lvl


## True for lamp-keeper / healer style heroes (they get a faster passive XP trickle and full assist XP).
func is_support_hero(hero):
	var role = str(hero.hero_data.get("role", ""))
	return role.contains("辅助") or role.contains("守灯") or role.contains("治疗")


## XP multiplier that helps heroes who are behind the average level of the enemy team.
func xp_catchup(hero):
	var cfg = balance["hero"]
	var sum = 0.0
	var n = 0
	for h in heroes:
		if h.team != hero.team:
			sum += h.level
			n += 1
	if n == 0:
		return 1.0
	var behind = maxf(0.0, sum / n - hero.level)
	return 1.0 + minf(behind * float(cfg["xp_catchup_per_level"]), float(cfg["xp_catchup_max"]))


## Passive experience over time so nobody has to rely on last hits to level (called by Unit for living heroes).
func tick_passive_xp(hero, delta):
	var cfg = balance["hero"]
	var rate = float(cfg["xp_passive_per_sec"])
	if is_support_hero(hero):
		rate *= float(cfg["xp_support_passive_mult"])
	_grant_xp(hero, rate * delta, true)


func _grant_xp(hero, amount, passive = false):
	if not passive:
		amount *= xp_catchup(hero)
	hero.xp += amount
	var cfg = balance["hero"]
	while hero.level < cfg["level_cap"] and hero.xp >= xp_needed(hero.level):
		hero.xp -= xp_needed(hero.level)
		hero.level += 1
		hero.recalc_stats()
		spawn_popup(hero.global_position + Vector3(0, 3.2, 0), "升级 " + str(hero.level), Color(1, 1, 0.4))
		PixelFx.play(self, "level_up", hero.global_position, {"scale": 0.8, "minor": true})
		SkillVfx.play(self, "level", hero._color if "_color" in hero else Color.WHITE, VfxStyle.decorate({"center": hero.global_position, "amount": 1.0, "minor": true}, hero, Color.WHITE))
		if hero.is_player:
			sfx("level_up")
	if hero.level >= cfg["level_cap"]:
		hero.xp = 0.0


## Final sequence: nexus collapse with chained explosions, then the result is published.
func _finale(throne):
	running = false
	finished = true
	var winner = 1 - throne.team
	game_event.emit("nexus_destroyed", {"team": throne.team})
	if audio != null:
		audio.stop_music()
	sfx("tower_fall", throne.global_position)
	spectate_target = null
	for i in range(8):
		get_tree().create_timer(i * 0.35).timeout.connect(func():
			if not is_instance_valid(throne):
				return
			var off = Vector3(randf_range(-2.5, 2.5), randf_range(0.0, 3.5), randf_range(-2.5, 2.5))
			PixelFx.play(self, "explosion_big" if i % 2 == 0 else "dark_explosion", throne.global_position + off, {"scale": randf_range(0.9, 1.5)})
			shake(0.45)
			sfx("tower_hit", throne.global_position))
	var tw = create_tween()
	tw.tween_interval(2.4)
	tw.tween_property(throne, "position:y", -6.0, 1.2).set_ease(Tween.EASE_IN)
	for h in heroes:
		if h.team == throne.team:
			h.add_status("stun", 0.0)
	get_tree().create_timer(3.6).timeout.connect(func():
		if is_instance_valid(throne):
			throne.queue_free()
		sfx("victory" if winner == player_team else "defeat")
		for t in towers[throne.team]:
			pass
		match_ended.emit(_build_result(winner)))


## Rating 0..10 from KDA, damage share, objectives and economy.
func _score(h, team_dmg, winner):
	var st = h.stats
	var kda = (st["kills"] + st["assists"] * 0.6) / maxf(1.0, st["deaths"])
	var s = 3.2 + clampf(kda, 0.0, 9.0) * 0.42
	s += clampf(st["damage_dealt"] / maxf(team_dmg, 1.0) * 5.0, 0.0, 2.2)
	s += st["towers"] * 0.25 + st["monsters"] * 0.03 + st["minions"] * 0.008
	s += clampf(st["healing"] / 4000.0, 0.0, 0.8)
	s -= st["deaths"] * 0.12
	if h.team == winner:
		s += 0.7
	return clampf(s, 0.0, 10.0)


func _build_result(winner):
	var team_dmg = [0.0, 0.0]
	for h in heroes:
		team_dmg[h.team] += h.stats["damage_dealt"]
	var players = []
	var best = {0: -1, 1: -1}
	var best_score = {0: -1.0, 1: -1.0}
	for h in heroes:
		var sc = _score(h, team_dmg[h.team], winner)
		var item_ids = []
		for it in h.items:
			item_ids.append(it["id"])
		players.append({"slot": h.slot, "team": h.team, "name": h.display_name if h.display_name != "" else h.unit_name, "hero": h.hero_data["id"],
			"ai_level": h.ai_level, "level": h.level, "kills": h.stats["kills"], "deaths": h.stats["deaths"], "assists": h.stats["assists"],
			"gold_earned": int(h.stats["gold_earned"]), "damage_dealt": int(h.stats["damage_dealt"]), "damage_taken": int(h.stats["damage_taken"]),
			"healing": int(h.stats["healing"]), "minions": h.stats["minions"], "monsters": h.stats["monsters"], "towers": h.stats["towers"],
			"items": item_ids, "score": snappedf(sc, 0.1), "best_streak": h.stats["best_streak"],
			"role": str(h.brain.get("role", "")), "rune": h.rune_info.duplicate()})
		if sc > best_score[h.team]:
			best_score[h.team] = sc
			best[h.team] = h.slot
	return {"winner": winner, "duration": elapsed, "player_team": player_team, "players": players, "team_kills": team_kills.duplicate(),
		"team_towers": team_towers.duplicate(), "dragons": team_dragons.duplicate(), "bosses": team_bosses.duplicate(),
		"mvp_slot": best[winner], "svp_slot": best[1 - winner], "first_blood_slot": first_blood_slot}


## Ends the match immediately for `loser_team` (surrender).
func surrender(loser_team):
	if finished:
		return
	if net_tap.is_valid() and not net_tap.call("surrender", loser_team):
		return   # online: NetHost turns it into a team vote
	_finale(thrones[loser_team])


# ------------------------------------------------------------------ queries

func is_enemy(a, b):
	return a.team != b.team


## Nearest living, targetable enemy within radius. prefer_kind gives that kind a distance bonus.
func nearest_enemy(u, radius, include_neutral, prefer_kind = ""):
	var best = null
	var best_score = radius
	for e in units:
		if e.dead or e == u or not is_enemy(u, e):
			continue
		if e.team == -1 and not include_neutral and u.team != -1:
			continue
		if not e.is_targetable() or not e.visible_to(u):
			continue
		var d = u.distance_to(e) - e.radius
		if d > radius:
			continue
		var score = d
		if prefer_kind != "" and e.kind == prefer_kind:
			score -= balance["ai"]["prefer_bonus"]
		if best == null or score < best_score:
			best = e
			best_score = score
	return best


## True when items can be bought / sold anywhere on the map (match_balance.json `shop.anywhere`). When false the
## old rule applies: only at the fountain / base, or while dead.
func shop_anywhere() -> bool:
	return bool((balance.get("shop", {}) as Dictionary).get("anywhere", false))


## Whether `hero` may use the shop right now: always when `shop.anywhere` (alive or dead), otherwise only dead or at the base.
func can_shop(hero) -> bool:
	return shop_anywhere() or hero.dead or near_base(hero)


## Command entry point for the UI: tries to buy an item for a hero.
## Returns "ok", "far" (shop.anywhere is off and the hero is away from the base) or "poor" (gold or slots).
func request_buy(hero, item, replace_idx = -1):
	if not can_shop(hero):
		return "far"
	var ok = hero.replace_item(replace_idx, item) if replace_idx >= 0 else hero.buy_item(item)
	if not ok:
		return "poor"
	sfx("buy")
	return "ok"


## Request to sell the item in slot `idx` (anywhere when `shop.anywhere`, otherwise only at the base / fountain or while dead).
func request_sell(hero, idx):
	if not can_shop(hero):
		return "far"
	if hero.sell_item(idx) <= 0.0:
		return "none"
	sfx("buy")
	return "ok"


func pick_enemy(player_unit, point):
	var best = null
	var best_d = balance["ai"]["click_pick_radius"]
	for e in units:
		if e.dead or not is_enemy(player_unit, e) or not e.is_targetable() or not e.visible_to(player_unit):
			continue
		var d = Vector3(e.global_position.x - point.x, 0, e.global_position.z - point.z).length() - e.radius
		if d < best_d:
			best = e
			best_d = d
	return best


func clamp_point(p):
	var half = _half()
	var q = Vector3(clamp(p.x, -half[0], half[0]), 0.0, clamp(p.z, -half[1], half[1]))
	return terrain.push_out(q) if terrain != null else q   # obstacles block movement


func throne_point(team):
	return thrones[team].global_position


## Centre of a team's fountain (behind its throne). The map data may override it with map["fountain"] = {"0": [x,z], "1": [x,z]}.
func fountain_point(team):
	var fo = balance["map"].get("fountain", null)
	if fo is Dictionary and fo.has(str(team)):
		return Vector3(float(fo[str(team)][0]), 0.0, float(fo[str(team)][1]))
	var t = thrones[team].global_position if (thrones.size() > team and is_instance_valid(thrones[team])) else base_point(team)
	var side = -1.0 if team == 0 else 1.0
	return Vector3(t.x + side * balance["map"]["fountain_offset"], 0.0, t.z)


func fountain_radius():
	return float(balance["map"].get("fountain_radius", 4.2))


func base_point(team):
	return spawn_point(team, 2)


func near_base(u):
	if u.global_position.distance_to(fountain_point(u.team)) <= fountain_radius() + 3.0:
		return true
	return u.global_position.distance_to(thrones[u.team].global_position) <= balance["map"]["shop_radius"] + 3.0 \
		or u.global_position.distance_to(base_point(u.team)) <= balance["map"]["shop_radius"]


func near_friendly_light(u):
	var r = balance["map"]["light_radius"]
	if is_instance_valid(thrones[u.team]) and not thrones[u.team].dead and u.distance_to(thrones[u.team]) <= r:
		return true
	for t in towers[u.team]:
		if is_instance_valid(t) and not t.dead and u.distance_to(t) <= r:
			return true
	return false


func near_boss(u):
	for s in slots:
		if s["kind"] == "boss" and s["unit"] != null and is_instance_valid(s["unit"]) and u.distance_to(s["unit"]) <= balance["map"]["boss_aura"]:
			return true
	return false


## True in the jungle / river (far from every lane) and not under a friendly light.
func in_dark(u):
	return geo.dist_to_lanes(u.global_position) > balance["map"]["lane_width"] * 0.5 + balance["map"]["lane_dark_margin"] and not near_friendly_light(u)


## Sanity drained per second by darkness at this unit's position (jungle plus the Dark Tide event).
func dark_drain(u):
	var d = 0.0
	if in_dark(u):
		d += balance["sanity"]["drain_dark"]
	if dark_tide_left > 0.0 and not near_friendly_light(u):
		d += balance["dark_tide"]["drain"]
	return d


# ------------------------------------------------------------ vision / chat

## Fog of war: an enemy unit is `seen` when within sight range of any living allied unit or structure.
func update_vision():
	if terrain != null:
		terrain.tick(self)
	var allies = sight_list(player_team)
	_sight_cache = allies
	for u in units:
		u.seen = seen_by(u, player_team, allies) and not u.has_meta("fogged")
		if u.team != player_team and u.team != -1 and u.kind in ["hero", "minion", "ranged_minion", "super_minion", "cannon", "summon"] and not u.dead:
			u.visible = u.seen   # one place hides the whole node tree (model, disc, bars, tags, lights)


## Sight circles [pos, r^2] of every living unit / structure of `team` (meter forms can shrink a hero's sight).
func sight_list(team) -> Array:
	var sight = balance["map"].get("vision", 15.0)
	var allies = []
	for u in units:
		if u.team == team and not u.dead:
			var sm = SkillExt.sight_mult(u) if u.kind == "hero" else 1.0
			allies.append([u.global_position, sight * sight * sm * sm])
	return allies


## True when a unit of `team`'s enemy `u` would be visible to `team` (bush + stealth rules included).
func seen_by(u, team, allies = null) -> bool:
	if u.team == team or u.kind in ["tower", "seal", "throne"]:
		return true
	if allies == null:
		allies = sight_list(team)
	var p = u.global_position
	var near = false
	var close = false
	for a in allies:
		var d2 = Vector2(a[0].x - p.x, a[0].z - p.z).length_squared()
		if d2 <= a[1]:
			near = true
			if d2 < 9.0:
				close = true
				break
	if not near:
		return false
	if u.kind == "hero" and terrain != null and terrain.hides(u, team):
		return false   # heroes in a bush stay hidden
	if u.status.has("stealth") and not u.status.has("revealed") and not close:
		return false
	return true


var _sight_cache: Array = []


## True when an effect / sound at `pos` happens outside the local team's vision (must not be drawn or heard).
func fx_hidden(pos) -> bool:
	if _sight_cache.is_empty() or not running:
		return false
	for a in _sight_cache:
		if Vector2(a[0].x - pos.x, a[0].z - pos.z).length_squared() <= a[1]:
			return false
	return true


## Sends a chat line from `slot` (the player's slot for typed messages) to team chat; AI teammates may
## react to command keywords (进攻 / 撤退 / 集合 / 防守 / 推塔 / 打龙 / 打魔王 / 发育) from the player.
func send_chat(slot, text, team_only = true):
	if text.strip_edges() == "":
		return
	var team = hero_by_slot[slot].team if hero_by_slot.has(slot) else player_team
	var entry = {"slot": slot, "team": team, "text": text, "time": elapsed, "team_only": team_only}
	chat_log.append(entry)
	if chat_log.size() > 60:
		chat_log.pop_front()
	game_event.emit("chat", entry)
	if player != null and slot == player.slot:
		for h in heroes:
			if h.team == team and h != player and randf() < 0.18:
				get_tree().create_timer(randf_range(0.8, 2.5)).timeout.connect(_ai_say.bind(h, "ack" if parse_chat_command(text) != "" else "death"))
		var cmd = parse_chat_command(text)
		if cmd != "":
			issue_command(team, cmd, null, slot)


const CHAT_COMMANDS = {
	"进攻": "attack", "冲": "attack", "打团": "attack", "开团": "attack", "撤退": "retreat", "撤": "retreat", "回城": "retreat",
	"集合": "gather", "集合了": "gather", "防守": "defend", "回防": "defend", "守塔": "defend", "推塔": "push", "推线": "push",
	"推": "push", "打龙": "objective", "打魔王": "objective", "打大龙": "objective", "打巨兽": "objective", "发育": "farm", "farm": "farm"}


func parse_chat_command(text):
	for k in CHAT_COMMANDS.keys():
		if text.find(k) != -1:
			return CHAT_COMMANDS[k]
	return ""


## Drops a ping on the map for a team (minimap + world marker + chat line).
func add_ping(pos, type, team, slot = -1):
	var p = {"pos": pos, "type": type, "team": team, "slot": slot, "time": elapsed}
	ping_list.append(p)
	if ping_list.size() > 12:
		ping_list.pop_front()
	var col = Color(0.4, 0.7, 1.0) if team == player_team else Color(1.0, 0.4, 0.4)
	spawn_ring(pos, 2.0, col)
	PixelFx.play(self, "level_up", pos, {"scale": 0.7, "tint": col, "minor": true})
	game_event.emit("ping", p)


# --------------------------------------------------------------- commands

## Player order to AI teammates. type: attack, retreat, gather, defend, objective, push, farm.
## pos: world point (or null), lane: lane index (or -1). Returned order is read by HeroAI.
func issue_command(team, type, pos, from_slot = -1, lane = -1):
	var o = {"type": type, "pos": pos, "lane": lane, "time": elapsed, "from": from_slot}
	orders[team].append(o)
	if orders[team].size() > 8:
		orders[team].pop_front()
	game_event.emit("command", {"team": team, "type": type, "slot": from_slot})
	return o


## Most recent order for a team that has not expired (secs), else null.
func latest_order(team, secs = 25.0):
	if orders[team].is_empty():
		return null
	var o = orders[team][orders[team].size() - 1]
	if elapsed - o["time"] > secs:
		return null
	return o


# ---------------------------------------------------------------------- vfx

var _popup_live: Array = []     ## [[Label3D, spawn pos, width]] popups still rising (spawn_popup keeps them apart)


const POPUP_H := 0.6   ## height of one popup line in world units (font 44 px x pixel_size 0.012, with outline)


## Top of a hero's overhead stack (hp bar, the player's passive meter, name tag) over its feet, on the camera's up axis.
func overhead_top(h) -> float:
	var top = float(h._sprite_h) * absf(h.scale.y) + float(h.bar_lift) + 0.45 + OverheadLayout.NAME_UP + OverheadLayout.NAME_H * 0.5
	if h.is_player:
		for c in h.get_children():
			if c is PassiveMeter3D and c.visible:
				top += OverheadLayout.NAME_OVER_METER
				break
	return top


func spawn_popup(pos, text, color):
	if net_tap.is_valid():
		net_tap.call("popup", pos, text, color)
	if not Settings.get_value("show_damage_numbers") and text.is_valid_int():
		return
	if fx_hidden(pos):
		return
	var l = Label3D.new()
	l.text = text
	l.font = _font
	l.font_size = 44
	l.pixel_size = 0.012
	l.modulate = color
	l.outline_size = 10
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	add_child(l)
	# Callers give a height over the unit's feet. Sprites are billboards, so measure it on the camera's up axis. Over a
	# hero the text starts above its whole overhead stack (bar, passive meter, name tag), never on it. Popups that come
	# on one spot while others are still rising take the first free place (centre, right, left, then higher): all of
	# them rise at the same speed, so two texts placed apart never run into each other later.
	var cb: Basis = camera.global_transform.basis.orthonormalized() if camera != null else Basis.IDENTITY
	var up = cb.y
	var spot = Vector3(pos.x, 0.0, pos.z)
	var base = pos.y + 0.6
	for h in heroes:
		if is_instance_valid(h) and not h.dead and Vector2(h.global_position.x - pos.x, h.global_position.z - pos.z).length_squared() < 1.44:
			base = maxf(base, overhead_top(h) + POPUP_H * 0.5 + 0.08)
	var w = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x * l.pixel_size + 0.12 if _font != null else 0.3 * text.length()
	_popup_live = _popup_live.filter(func(q): return is_instance_valid(q[0]) and not q[0].is_queued_for_deletion())
	var near = []   ## [x offset along cb.x, height along up, width] of the live popups around this spot
	for q in _popup_live:
		var d = (q[0] as Label3D).position - spot
		if Vector2(q[1].x - pos.x, q[1].z - pos.z).length_squared() < 2.25:
			near.append([d.dot(cb.x), d.dot(up), float(q[2])])
	var start = spot + up * base
	var found = false
	for row in range(12):
		var hgt = base + row * POPUP_H * 0.5
		var cols = [0.0] if w > 1.6 else [0.0, w + 0.2, -(w + 0.2)]   # long words stack, short numbers sit side by side
		for cx in cols:
			var free = true
			for e in near:
				if absf(e[1] - hgt) < POPUP_H and absf(e[0] - cx) < (e[2] + w) * 0.5 + 0.12:
					free = false
					break
			if free:
				start = spot + up * hgt + cb.x * cx
				found = true
				break
		if found:
			break
	l.position = start
	_popup_live.append([l, pos, w])
	var tw = create_tween()
	tw.tween_property(l, "position", start + up * 1.2, 0.8)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


## Classifies what `tower` is shooting for the viewed hero: "you" (the viewer is the target), "ally" (a teammate or a
## friendly minion of the viewer), "enemy" (our tower hitting an enemy), or "own"/"idle" without a target.
func tower_threat(tower, target):
	var viewer = camera_target()
	if viewer == null or target == null:
		return "idle"
	if tower.team == viewer.team:
		return "enemy" if target.team != viewer.team else "own"
	if target == viewer:
		return "you"
	if target.team == viewer.team:
		return "ally"
	return "idle"


## Raw (pre-armor) damage of one shot from `tower` at `target`. Heroes take flat damage scaling with game time plus a
## small percent of max hp (config `tower.hero_dmg`, tier multiplier or `nexus_tower.hero_dmg_mult`); everything else
## (minions, summons, super minions, ...) takes the tower's `atk` x `minion_dmg_mult`, so waves still push at the old pace.
## One real shot of a tower / the crystal at `target`: tower_shot_damage x the consecutive-hit ramp on heroes
## (StructureRules.ramp_mult, updates the ramp state, so call it once per shot).
func structure_shot_damage(s, target):
	return tower_shot_damage(s, target) * StructureRules.ramp_mult(self, s, target)


## Seconds between shots of a tower / the crystal at `target` (heroes: hero_atk_cd, else atk_cd).
func structure_shot_interval(s, target):
	return StructureRules.shot_interval(self, s, target)


func tower_shot_damage(tower, target):
	var st = tower.net_setup.get("st", balance["tower"])
	if target.kind != "hero":
		return tower.atk * float(st.get("minion_dmg_mult", 1.0))
	var c = balance["tower"]["hero_dmg"]
	var mins = minf(elapsed / 60.0, float(c["flat_cap_min"]))
	var raw = float(c["flat_base"]) + float(c["flat_per_min"]) * mins + float(c["pct_max_hp"]) * target.max_hp
	if st.has("hero_dmg_mult"):
		raw *= float(st["hero_dmg_mult"])
	else:
		var tm = c["tier_mult"]
		raw *= float(tm[clampi(tower.tier - 1, 0, tm.size() - 1)])
	return raw


## Hero-side attacker of a damage `source` (a hero, or a summon owned by one); null for minions, bosses, towers, ...
static func hero_side(source):
	if source == null or not is_instance_valid(source):
		return null
	if source.kind == "hero":
		return source
	if source.kind == "summon" and Unit.valid(source.summon_owner) and source.summon_owner.kind == "hero":
		return source.summon_owner
	return null


## True when a living minion / super minion of `team` is inside `tower`'s attack range (the ring TowerRings draws).
## AI helper: heroes deal only `tower.no_minion_hero_dmg_mult` of their damage to a tower while this is false.
func tower_has_friendly_minion(tower, team):
	var kinds = balance["tower"]["minion_kinds"]
	var reach = tower.atk_range + tower.radius
	var r2 = reach * reach
	var tp = tower.global_position
	for u in units:
		if u.team != team or u.dead or not (u.kind in kinds):
			continue
		var dx = u.global_position.x - tp.x
		var dz = u.global_position.z - tp.z
		if dx * dx + dz * dz <= r2:
			return true
	return false


## True for a 水晶卫塔 (base tower): host units carry meta "nexus"; online clients only know the replicated name.
static func is_nexus_tower(t) -> bool:
	return t != null and is_instance_valid(t) and t.kind == "tower" and (t.has_meta("nexus") or t.tier == 3 or t.unit_name == "水晶卫塔")


## False when the no-minion protection is off for `tower`: a 水晶卫塔 whose partner has already fallen
## (`nexus_tower.partner_down_no_backdoor`, default true; v0.12.3 crystal-phase fix). Every other tower: true.
func tower_backdoor_on(tower) -> bool:
	if not Arena.is_nexus_tower(tower):
		return true
	if not bool(balance.get("nexus_tower", {}).get("partner_down_no_backdoor", true)):
		return true
	var living = 0
	for t in towers.get(tower.team, []):
		if Arena.is_nexus_tower(t) and not t.dead:
			living += 1
	return living >= map.nexus_positions(tower.team).size()


## Multiplier on `source`'s damage to `tower`: `no_minion_hero_dmg_mult` for hero-owned damage while no friendly minion
## is in the tower's range, else 1. Minions, super minions, the shadow lord, towers and neutrals are never reduced.
## The second 水晶卫塔 (its partner already down) is never protected (tower_backdoor_on).
func tower_hero_dmg_mult(tower, source):
	var h = Arena.hero_side(source)
	if h == null or h.team == tower.team:
		return 1.0
	if not tower_backdoor_on(tower):
		return 1.0
	if tower_has_friendly_minion(tower, h.team):
		return 1.0
	return float(balance["tower"].get("no_minion_hero_dmg_mult", 0.3))


## Multiplier on a minion's damage to `target` once that team's base is open (检讨会 P4): the second 水晶卫塔 (partner down)
## and the crystal take `nexus_tower.base_open_minion_mult` from enemy minions. Else 1.
func base_open_minion_mult(target, source) -> float:
	if source == null or not is_instance_valid(source) or not (source.kind in Skills.MINION_KINDS) or source.team == target.team:
		return 1.0
	var open = false
	if target.kind == "throne":
		open = true   # the crystal is only targetable once both 水晶卫塔 are down
	elif target.kind == "tower" and Arena.is_nexus_tower(target) and not tower_backdoor_on(target):
		open = true
	if not open:
		return 1.0
	return float(balance.get("nexus_tower", {}).get("base_open_minion_mult", 1.0))


## True when `h` carries 猎杀 (smite) in one of its D / F summoner slots.
static func has_smite(h) -> bool:
	if h == null or not is_instance_valid(h):
		return false
	for sp in h.spells:
		if str(sp.get("id", "")) == "smite":
			return true
	return false


## Jungle rule (docs/jungle.md, balance `jungle`): hero-owned damage to a camp is x`camp_dmg_mult_no_smite`, to the two
## abyss bosses (魔王 `boss`, 深渊巨兽 `beast`) x`boss_dmg_taken_mult_no_smite`, unless the hero carries 猎杀. Else 1.
func jungle_dmg_mult(target, source):
	if not (target.kind in ["camp", "boss", "beast"]):
		return 1.0
	var h = Arena.hero_side(source)
	if h == null or Arena.has_smite(h):
		return 1.0
	var j = balance.get("jungle", {})
	if target.kind == "camp":
		return float(j.get("camp_dmg_mult_no_smite", 0.7))
	return float(j.get("boss_dmg_taken_mult_no_smite", 0.6))


## Set by 猎杀 while it resolves: the 6 m smite is allowed to hit a boss from outside its melee reach.
var reach_exempt = false


## True for the two abyss bosses whose damage is gated by the attacker's distance (docs/jungle.md).
static func is_reach_boss(u) -> bool:
	return u != null and (u.kind == "boss" or u.kind == "beast")


## Hero must stand within boss.atk_range + boss.radius + `jungle.boss_reach_margin` (flat distance) to damage `boss`.
func boss_reach_ok(boss, hero) -> bool:
	var margin = float(balance.get("jungle", {}).get("boss_reach_margin", 1.5))
	return boss.distance_to(hero) - boss.radius <= boss.atk_range + margin


## Reach gate for damage `source` (hero, or summon / zone / projectile owned by one) deals to `boss`. Hero-owned only;
## the caster's position at the moment of damage counts. Returns false = nullify the hit.
func boss_reach_allows(boss, source) -> bool:
	if reach_exempt or not Arena.is_reach_boss(boss):
		return true
	var h = Arena.hero_side(source)
	if h == null or h.team == boss.team:
		return true
	return boss_reach_ok(boss, h)


## Throttled (4 s per hero) floating hint to the blocked attacker; popups are replicated to online clients.
func boss_reach_hint(boss, source):
	var h = Arena.hero_side(source)
	if h == null:
		return
	var last = float(h.get_meta("reach_hint_t", -100.0))
	if elapsed - last < 4.0:
		return
	h.set_meta("reach_hint_t", elapsed)
	spawn_popup(h.global_position + Vector3(0, 3.0, 0), "需进入魔王攻击范围", Color(1.0, 0.45, 0.35))


func spawn_beam(a, b, color):
	if net_tap.is_valid():
		net_tap.call("beam", a, b, color)
	if fx_hidden(a) and fx_hidden(b):
		return
	CombatFx.tracer(self, a, b, color)


func spawn_ring(center, radius, color):
	if fx_hidden(center):
		return
	var m = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.05
	m.mesh = cyl
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, 0.4)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material_override = mat
	add_child(m)
	m.position = Vector3(center.x, 0.08, center.z)
	var tw = create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.tween_callback(m.queue_free)


# -------------------------------------------------------------------- input

## Cursor position in viewport pixels (tests can pin it with `cursor_override`).
func cursor_screen() -> Vector2:
	if cursor_override != null:
		return cursor_override
	return get_viewport().get_mouse_position()


func ground_point(screen_pos = null):
	var mp = cursor_screen()
	if screen_pos != null:
		mp = screen_pos
	var origin = camera.project_ray_origin(mp)
	var dir = camera.project_ray_normal(mp)
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)
	if hit == null:
		return null
	return hit


## The player's click on the ground (mouse click, or a tap in touch mode): attack the enemy there, else walk there.
## Online clients turn the resulting move_target / attack_target into net commands (ClientArena._player_intent).
func order_ground(p, ring = true):
	if player == null or player.dead or player.madness_left > 0.0:
		return
	player.amove_point = null
	var target = pick_enemy(player, p)
	if target != null:
		player.attack_target = target
		player.move_target = null
		set_focus(target)
	else:
		player.attack_target = null
		player.move_target = clamp_point(p)
		if ring:
			spawn_ring(p, 0.6, Color(0.9, 0.9, 0.9))


## Mouse order at ground point `p` for `button` (MOUSE_BUTTON_LEFT / RIGHT). Scheme "lol": left = walk (never attacks),
## right = attack the enemy under the cursor (red highlight), or walk when there is none. Classic / touch: both buttons
## attack an enemy under the cursor, else walk (order_ground).
func click_order(p, button: int) -> void:
	if Settings.lol_controls():
		if button == MOUSE_BUTTON_LEFT:
			order_move(p)
			spawn_ring(p, 0.6, Color(0.9, 0.9, 0.9))
		else:
			order_ground(p)
	else:
		order_ground(p)


## Walk order without the click ring (virtual joystick, minimap taps).
func order_move(p):
	if player == null or player.dead or player.madness_left > 0.0:
		return
	player.amove_point = null
	player.attack_target = null
	player.move_target = clamp_point(p)


## Attack-move order (A + left click, Shift + right click): an enemy within `controls.amove_cursor_radius` of `p` is
## attacked at once (the one nearest to the cursor); otherwise the hero walks to `p` and attacks the first enemy that
## comes into attack range on the way (Unit._player_update, AttackMove.acquire). Online clients send an "amove" command.
func order_attack_move(p):
	if player == null or player.dead or player.madness_left > 0.0 or p == null:
		return
	var t = AttackMove.pick_near_cursor(self, player, p)
	if t != null:
		order_attack(t)
		return
	clear_focus()
	player.attack_target = null
	player.move_target = null
	player.amove_point = clamp_point(p)
	spawn_ring(p, 0.6, Color(1.0, 0.35, 0.28))


## Attack order on a specific unit (attack button, auto target).
func order_attack(target):
	if player == null or player.dead or player.madness_left > 0.0 or target == null:
		return
	player.amove_point = null
	player.attack_target = target
	player.move_target = null
	if is_enemy(player, target):
		set_focus(target)


## Stops walking / attacking (key S, joystick released).
func order_stop():
	if player == null:
		return
	player.attack_target = null
	player.move_target = null
	player.amove_point = null


## Camera input (works while dead / spectating, offline and online): Space recentres, Y locks, middle mouse or
## modifier (Alt) + left drag pans, in touch mode a one-finger drag on empty ground pans and a plain tap orders.
## Returns true when the event was consumed.
func _camera_input(event) -> bool:
	if Settings.is_pressed(event, "center_cam"):
		cam_recenter()
		return true
	if Settings.is_pressed(event, "cam_lock"):
		cam_set_locked(not cam_locked)
		notice.emit("视角已锁定（跟随英雄）" if cam_locked else "视角已解锁（可拖动）")
		return true
	var touch = TouchMode.enabled()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed and get_viewport().gui_get_hovered_control() != null:
				return false   # a HUD panel / the minimap owns the press: the camera must not steal it
			_cam_drag = event.pressed and not cam_locked
			return true
		if (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN) and not touch:
			if event.pressed and get_viewport().gui_get_hovered_control() == null:
				cam_zoom_step(1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
				return true
			return false
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if get_viewport().gui_get_hovered_control() != null:
					return false
				if Input.is_key_pressed(Settings.key_for("cam_drag")) and Settings.key_for("cam_drag") != KEY_NONE and not touch:
					_cam_drag = not cam_locked
					return true
				if touch and aim_idx < 0:
					_tap_pending = true
					_tap_pos = event.position
					_cam_drag_moved = false
					return true
			else:
				if _cam_drag:
					_cam_drag = false
					return true
				if _tap_pending:
					_tap_pending = false
					if not _cam_drag_moved:
						if player != null and not player.dead:
							var p = ground_point(event.position)
							if p != null:
								order_ground(p)
					_cam_drag_moved = false
					return true
	elif event is InputEventMouseMotion:
		if _tap_pending and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			if not _cam_drag_moved and event.position.distance_to(_tap_pos) > 14.0 * TouchMode.scale():
				_cam_drag_moved = true
				if not cam_locked:
					_cam_drag = true
					_cam_drag_start = _tap_pos
					cam_pan_screen(_tap_pos, event.position, cam_gain())
				return true
		if _cam_drag:
			cam_pan_screen(event.position - event.relative, event.position, cam_gain())
			return true
	return false


## Cancels a tap that is waiting for its release (a second finger went down: recentre gesture).
func cancel_tap() -> void:
	_tap_pending = false
	_cam_drag = false


## smart_cast off: starts aiming a skill with the mouse (indicator follows the cursor).
func start_aim(idx: int) -> void:
	aim_idx = idx
	sfx("click")
	_ensure_preview()


func _ensure_preview() -> void:
	if _aim_node == null:
		_aim_node = SkillPreview.new()
		add_child(_aim_node)


## The skill dict that a press of skill `idx` would cast now (the recast half while its window is open).
func _skill_for_preview(idx: int) -> Dictionary:
	var sk = Skills.normalize(player.skills[idx]["data"])
	if player.skills[idx].get("recast_left", 0.0) > 0.0 and sk.has("recast"):
		sk = Skills.normalize(sk["recast"]["skill"])
	return sk


## Quick cast feedback: briefly shows the shape of the skill that was just cast at the cursor.
func flash_preview(idx: int, at_point: Vector3) -> void:
	if player == null or idx < 0 or idx >= player.skills.size() or TouchMode.enabled():
		return
	_ensure_preview()
	_aim_node.show_skill(player, _skill_for_preview(idx), at_point, false, 0.4)


## Stops aiming without casting. Returns true when an aim was active.
func cancel_aim() -> bool:
	var was = aim_idx >= 0 or hold_idx >= 0
	aim_idx = -1
	hold_idx = -1
	if _aim_node != null:
		_aim_node.visible = false
	return was


func _aim_needed(idx: int) -> bool:
	var at = str(_skill_for_preview(idx).get("at", "self"))
	return at == "dir" or at == "point" or at == "target" or at == "ally" or at == "any"


const HOLD_TAP := 0.18   ## seconds: a skill key held shorter than this is a tap (old behaviour)


## Hold-to-aim: polls the held skill key. Past HOLD_TAP the preview follows the cursor; releasing the key casts at the cursor.
func _tick_hold() -> void:
	if hold_idx < 0:
		return
	var k = Settings.key_for("skill_%d" % (hold_idx + 1))
	var held = k != KEY_NONE and Input.is_key_pressed(k)
	if player == null or player.dead or hold_idx >= player.skills.size() or not Skills.can_cast(player, hold_idx):
		cancel_aim()
		return
	var long = (Time.get_ticks_msec() - _hold_t0) / 1000.0 >= HOLD_TAP
	if held:
		if long and aim_idx < 0:
			aim_idx = hold_idx
			_ensure_preview()
		return
	var i = hold_idx
	var smart = Settings.get_value("smart_cast")
	hold_idx = -1
	if not smart and not long:
		return   # tap with smart cast off: keeps aiming (click confirms)
	cancel_aim()
	var gp = ground_point()
	if gp != null:
		if not TouchMode.enabled():
			flash_preview(i, gp)
		player.cast_skill(i, gp)


func _tick_aim() -> void:
	_tick_hold()
	if aim_idx < 0:
		_tick_range_key()
		return
	if player == null or player.dead or aim_idx >= player.skills.size() or not Skills.can_cast(player, aim_idx):
		cancel_aim()
		return
	var gp = ground_point()
	if gp == null:
		return
	_ensure_preview()
	_aim_node.show_skill(player, _skill_for_preview(aim_idx), gp)


## Basic-attack range ring (only when no skill is being aimed): while the attack_range key is held, while an enemy is
## locked as the attack target (right click / touch select) or the touch attack button is held, or always (setting
## `show_attack_range` = "always"). The ring radius is read from `player.atk_range` every frame, so forms / items / buffs apply live.
func _tick_range_key() -> void:
	var held := false
	var k = Settings.key_for("attack_range")
	if k != KEY_NONE and Input.is_key_pressed(k) and not _range_typing():
		held = true
	var show = held or str(Settings.get_value("show_attack_range")) == "always" or focus_target != null
	if attack_held_fn.is_valid() and attack_held_fn.call():
		show = true
	show = show and player != null and not player.dead
	if show:
		_ensure_preview()
		_aim_node.show_attack_range(player)
		_range_shown = true
	elif _range_shown:
		_range_shown = false
		if _aim_node != null:
			_aim_node.hide_all()


var attack_held_fn: Callable = Callable()   ## touch: returns true while the attack button is held (set by Hud)


func _range_typing() -> bool:
	var f = get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


var _range_shown := false


## Red target highlight: follows `focus_target` while it is still the player's attack target, alive and visible.
func _tick_focus() -> void:
	var t = focus_target
	if t != null and (player == null or player.attack_target != t or not Unit.valid(t) or t.dead or not t.seen or not t.visible_to(player)):
		clear_focus()
		t = null
	if t == null:
		return
	_focus_mark.follow(t)


## Locks `t` as the highlighted attack target (right click on an enemy).
func set_focus(t) -> void:
	if _focus_mark == null:
		_focus_mark = FocusMark.new()
		add_child(_focus_mark)
	focus_target = t
	_focus_mark.follow(t)


func clear_focus() -> void:
	focus_target = null
	if _focus_mark != null:
		_focus_mark.visible = false


## The player's own input: orders, skill keys, camera. Mouse + keyboard; touch mode reuses the click path for taps.
func _unhandled_input(event):
	if not running or player == null:
		return
	if _camera_input(event):
		get_viewport().set_input_as_handled()
		return
	if player.dead:
		if Settings.is_pressed(event, "spectate_next"):
			cycle_spectate(1)
		return
	if amove_pending and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and get_viewport().gui_get_hovered_control() == null:
			var amp = ground_point(event.position)
			cancel_attack_move()
			_hold_btn = 0
			if amp != null:
				order_attack_move(amp)
			get_viewport().set_input_as_handled()
			return
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			cancel_attack_move()   # LoL: a right click drops the pending A and is then an ordinary right click
	if (aim_idx >= 0 or hold_idx >= 0) and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and aim_idx >= 0 and get_viewport().gui_get_hovered_control() == null:
			var ap = ground_point(event.position)
			var ai = aim_idx
			cancel_aim()
			if ap != null:
				player.cast_skill(ai, ap)
			get_viewport().set_input_as_handled()
			return
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			cancel_aim()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and (event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT):
		if get_viewport().gui_get_hovered_control() != null:
			return
		var p = ground_point(event.position)
		if p == null:
			return
		if event.button_index == MOUSE_BUTTON_RIGHT and event.shift_pressed and not TouchMode.enabled():
			_hold_btn = 0
			order_attack_move(p)   # Shift + right click: attack-move at once
			return
		click_order(p, event.button_index)
		# hold-to-move: a walk order keeps following the cursor while this button stays held (_tick_hold_move)
		if player.attack_target == null and player.move_target != null and not TouchMode.enabled():
			_hold_btn = event.button_index
			_hold_move_t = _ctl("hold_move_interval", 0.1)
		else:
			_hold_btn = 0
	elif event is InputEventKey and event.pressed and not event.echo:
		var idx = -1
		for i in 4:
			if Settings.is_pressed(event, "skill_%d" % (i + 1)):
				idx = i
		if Settings.is_pressed(event, "attack_move") and not event.ctrl_pressed and not TouchMode.enabled():
			cancel_aim()
			start_attack_move()
			return
		if Settings.is_pressed(event, "cancel_cast"):
			if cancel_attack_move():
				return
			if not cancel_aim():
				player.cancel_cast()
			return
		if Settings.is_pressed(event, "stop"):
			player.attack_target = null
			player.move_target = null
			player.amove_point = null
			cancel_attack_move()
			_hold_btn = 0
			cancel_aim()
			if player.is_channeling():
				player.cancel_cast()
		if idx >= 0 and event.ctrl_pressed:
			if player.learn_skill(idx):
				sfx("level_up")
			return
		if Settings.is_pressed(event, "passive_skill"):
			var pgp = ground_point()
			player.cast_passive(pgp if pgp != null else player.global_position)   # passive active key (disguise / F abyss mark at the cursor), SkillExt
		for si in 2:
			if Settings.is_pressed(event, "spell_%d" % (si + 1)):
				var gps = ground_point()
				if gps != null:
					player.cast_spell(si, gps)
		if Settings.is_pressed(event, "recall"):
			player.start_recall()
		if idx >= 0:
			var holdable = Settings.get_value("hold_aim") and not TouchMode.enabled() and idx < player.skills.size() and _aim_needed(idx) and Skills.can_cast(player, idx)
			if holdable and (Settings.get_value("smart_cast") or aim_idx != idx):
				cancel_aim()
				hold_idx = idx
				_hold_t0 = Time.get_ticks_msec()
				if not Settings.get_value("smart_cast"):
					start_aim(idx)
				return
			if not Settings.get_value("smart_cast") and idx < player.skills.size() and _aim_needed(idx):
				if aim_idx == idx:
					cancel_aim()
				elif Skills.can_cast(player, idx):
					start_aim(idx)
				return
			cancel_aim()
			var gp = ground_point()
			if gp != null:
				if not TouchMode.enabled():
					flash_preview(idx, gp)
				player.cast_skill(idx, gp)


## Esc while an attack-move waits for its click cancels it (before the pause menu sees the key).
func _input(event):
	if amove_pending and TouchMode.is_cancel_key(event):
		cancel_attack_move()
		get_viewport().set_input_as_handled()


## A pressed: the next left click on the ground is an attack-move order (red ring + cross cursor until then).
func start_attack_move() -> void:
	if player == null or player.dead or TouchMode.enabled():
		return
	amove_pending = true
	_hold_btn = 0
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)
	_tick_amove_hint()


## Drops a pending attack-move (Esc, X, S, right click, death). Returns true when one was pending.
func cancel_attack_move() -> bool:
	var was = amove_pending
	amove_pending = false
	if _amove_hint != null:
		_amove_hint.visible = false
	if was:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	return was


func _ctl(key: String, def: float) -> float:
	return float(balance.get("controls", {}).get(key, def))


## Per-frame desktop control helpers (called from _update_camera, so offline and online clients both run them).
func _tick_controls(delta: float) -> void:
	if not running or finished:
		if amove_pending:
			cancel_attack_move()
		_hold_btn = 0
		return
	_tick_amove_hint()
	_tick_hold_move(delta)
	tick_edge_pan(delta, cursor_screen())


func _tick_amove_hint() -> void:
	if not amove_pending:
		return
	if player == null or player.dead or player.madness_left > 0.0:
		cancel_attack_move()
		return
	if _amove_hint == null:
		_amove_hint = AttackMove.Hint.new()
		add_child(_amove_hint)
	var gp = ground_point()
	if gp == null:
		_amove_hint.visible = false
		return
	_amove_hint.show_at(gp, _ctl("amove_cursor_radius", 2.2))


## Hold-to-move: while the button that issued a walk stays held, the walk order is re-issued toward the cursor every
## `controls.hold_move_interval` s (online: at most that many move commands). Nothing is re-issued while the cursor sits
## on the hero's spot, within `hold_move_min_step` of the current goal, over a HUD control, or (for a button that can
## attack) while the cursor stays near the enemy being attacked; over a new enemy that button switches to attacking it once.
func _tick_hold_move(delta: float) -> void:
	if _hold_btn == 0:
		return
	if not Input.is_mouse_button_pressed(_hold_btn) or player == null or player.dead or player.madness_left > 0.0 \
			or aim_idx >= 0 or hold_idx >= 0 or amove_pending or TouchMode.enabled() or _cam_drag:
		_hold_btn = 0
		return
	_hold_move_t -= delta
	if _hold_move_t > 0.0:
		return
	_hold_move_t = _ctl("hold_move_interval", 0.1)
	if get_viewport().gui_get_hovered_control() != null:
		return
	var p = ground_point()
	if p == null:
		return
	var can_attack = not (Settings.lol_controls() and _hold_btn == MOUSE_BUTTON_LEFT)
	if can_attack:
		var at = player.attack_target
		if at != null and Unit.valid(at) and is_enemy(player, at) \
				and Vector2(at.global_position.x - p.x, at.global_position.z - p.z).length() < _ctl("hold_keep_radius", 2.4):
			return   # keep attacking: no move order that would cancel the attack
		var e = pick_enemy(player, p)
		if e != null:
			if player.attack_target != e:
				order_attack(e)
			return
	if player.move_target == null and player.attack_target == null and player.distance_to_point(p) < 0.6:
		return   # standing on the cursor
	if player.move_target != null and player.attack_target == null \
			and Vector2(player.move_target.x - p.x, player.move_target.z - p.z).length() < _ctl("hold_move_min_step", 0.3):
		return
	order_move(p)


## Edge pan (setting 镜头贴边滚动 `cam_edge_pan`, default off; desktop only): the mouse within `controls.edge_pan_margin`
## (fraction of the window's short side) of an edge pans the camera at `edge_pan_speed` x 视角灵敏度 (world units / s),
## detaching it from the hero until Space. Never while the camera is locked (Y), the mouse is over a HUD control,
## outside the window or the window is not focused. Returns the pan direction used (zero = none).
func tick_edge_pan(delta: float, mp: Vector2) -> Vector2:
	if not bool(Settings.get_value("cam_edge_pan")) or TouchMode.enabled() or cam_locked or camera == null or _cam_drag:
		return Vector2.ZERO
	if not _mouse_in_window or not DisplayServer.window_is_focused():
		return Vector2.ZERO
	var rect = get_viewport().get_visible_rect()
	if not rect.has_point(mp):
		return Vector2.ZERO
	if cursor_override == null and get_viewport().gui_get_hovered_control() != null:
		return Vector2.ZERO
	var m = maxf(2.0, minf(rect.size.x, rect.size.y) * _ctl("edge_pan_margin", 0.025))
	var dir = Vector2.ZERO
	if mp.x <= rect.position.x + m:
		dir.x = -1.0
	elif mp.x >= rect.end.x - m:
		dir.x = 1.0
	if mp.y <= rect.position.y + m:
		dir.y = -1.0
	elif mp.y >= rect.end.y - m:
		dir.y = 1.0
	if dir == Vector2.ZERO:
		return dir
	var b = camera.global_transform.basis
	var right = Vector3(b.x.x, 0.0, b.x.z).normalized()
	var down = Vector3(b.z.x, 0.0, b.z.z).normalized()   # screen-down on the ground (the camera looks along -z)
	var speed = _ctl("edge_pan_speed", 16.0) * cam_gain() * delta
	cam_pan_world((right * dir.x + down * dir.y).normalized() * speed)
	return dir


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_in_window = false
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		_mouse_in_window = true
	elif what == NOTIFICATION_EXIT_TREE and amove_pending:
		cancel_attack_move()   # leaving the match: put the normal cursor back


## Soft hero separation (host / offline only; match_balance.json `hero_separation`): overlapping living heroes, allies and
## enemies alike, are pushed apart along the line between them at `stiffness` x overlap per second, capped at
## `max_speed` world units / s per hero (lighter than LoL's unit collision: a walking hero still slides through slowly).
## A hero that is dashing / displaced, airborne, in stasis or channel-rooted is not moved (the other one takes the whole
## push). Every move goes through clamp_point, so terrain push-out keeps heroes out of walls. Puppets never run it.
func _tick_separation(delta: float) -> void:
	if is_client or delta <= 0.0:
		return
	var cfg = balance.get("hero_separation", {})
	if not bool(cfg.get("enabled", true)):
		return
	var mult = float(cfg.get("dist_mult", 1.0))
	var k = float(cfg.get("stiffness", 5.0))
	var vmax = float(cfg.get("max_speed", 1.6))
	var list = []
	var fixed = []
	for h in heroes:
		if h == null or not is_instance_valid(h) or h.dead or h.puppet or not h.is_inside_tree():
			continue
		list.append(h)
		fixed.append(h._disp_left > 0.0 or h.status.has("channel_root") or h.status.has("airborne") or h.status.has("stasis"))
	var n = list.size()
	for i in n:
		for j in range(i + 1, n):
			if fixed[i] and fixed[j]:
				continue
			var a = list[i]
			var b = list[j]
			var d = Vector2(b.global_position.x - a.global_position.x, b.global_position.z - a.global_position.z)
			var md = (float(a.radius) + float(b.radius)) * mult
			var dl = d.length()
			if dl >= md:
				continue
			var dir: Vector2
			if dl > 0.001:
				dir = d / dl
			else:   # exactly on top of each other: a fixed direction per pair, so both machines agree and they part at once
				dir = Vector2.from_angle(float((int(a.net_id) * 7 + int(b.net_id) * 13) % 360) * PI / 180.0)
			# each hero moves at most max_speed; alone (the other is fixed) it covers the whole overlap
			var share = 1.0 if (fixed[i] or fixed[j]) else 0.5
			var step = minf((md - dl) * share * k, vmax) * delta
			var off = Vector3(dir.x, 0.0, dir.y) * step
			if not fixed[i]:
				a.global_position = clamp_point(a.global_position - off)
			if not fixed[j]:
				b.global_position = clamp_point(b.global_position + off)


## Red target highlight for the enemy the player locked with a right click: a red ring on the ground under it plus a small
## red marker (down-pointing cone) bobbing above it. One pooled node, re-used for every target.
class FocusMark extends Node3D:
	var ring: MeshInstance3D
	var arrow: MeshInstance3D
	var _t := 0.0

	func _init() -> void:
		visible = false
		var tor = TorusMesh.new()
		tor.rings = 40
		tor.ring_segments = 4
		ring = _mk(tor, UiStyle.color("enemy", Color(0.85, 0.25, 0.24)))
		ring.scale.y = 0.15
		var cone = CylinderMesh.new()
		cone.top_radius = 0.2
		cone.bottom_radius = 0.0
		cone.height = 0.36
		cone.radial_segments = 4
		arrow = _mk(cone, UiStyle.color("enemy", Color(0.85, 0.25, 0.24)))

	func _mk(mesh, col: Color) -> MeshInstance3D:
		var mi = MeshInstance3D.new()
		mi.mesh = mesh
		var m = StandardMaterial3D.new()
		m.albedo_color = col
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.no_depth_test = mesh is CylinderMesh   # the floating marker stays visible; the ground ring is depth tested (below units)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		return mi

	## Places the mark on unit `u` (call every frame while it is the target).
	func follow(u) -> void:
		visible = true
		var r = maxf(float(u.radius), 0.6) + 0.35
		var tor = ring.mesh as TorusMesh
		tor.outer_radius = r + 0.045
		tor.inner_radius = r - 0.045
		var op = UiStyle.opacity()
		var ta = UiStyle.g("target_alpha", 0.8)
		(ring.material_override as StandardMaterial3D).albedo_color.a = clampf(ta * op, 0.0, 1.0)
		(arrow.material_override as StandardMaterial3D).albedo_color.a = clampf(ta * op, 0.0, 1.0)
		var p = u.global_position
		ring.global_position = Vector3(p.x, 0.12, p.z)
		_t += 0.05
		arrow.global_position = OverheadLayout.head_point(u, (1.55 if u.kind == "hero" else 0.95) + sin(_t * 6.0) * 0.12)   # above bar + name
		arrow.rotation.x = PI
