class_name Arena
extends Node3D
## The single-lane map and match rules (see design/game-brief.md).
## Builds the world in code from assets/data so the scene file stays trivial.

signal match_ended(winner_team)
signal notice(text)

var balance = {}
var heroes_data = []
var items_data = []
var units = []
var heroes = []
var running = false
var player = null
var player_team = 0
var camera = null
var elapsed = 0.0
var wave_timer = 0.0
var towers = {0: [], 1: []}
var thrones = {}
var slots = []   # neutral respawn slots: {kind, pos, unit, timer}
var _font = null
var atmo = null   # Atmosphere: scenery, particles, blood pools
var _shake = 0.0
var audio = null   # AudioFx
var combat_left = 0.0   # seconds of 'combat music' remaining


## Starts a match with the chosen hero id for the player.
func start(player_hero_id):
	balance = GameData.load_json(GameData.BALANCE_PATH)
	heroes_data = GameData.load_json(GameData.HERO_PATH)
	items_data = GameData.load_json(GameData.ITEM_PATH)
	_font = load(GameData.FONT_PATH)
	audio = AudioFx.new()
	add_child(audio)
	audio.start_music()
	atmo = Atmosphere.new()
	add_child(atmo)
	atmo.build(balance, _half())
	_build_camera()
	_spawn_structures()
	_spawn_heroes(player_hero_id)
	audio.listener = player
	_spawn_neutrals()
	wave_timer = 3.0
	running = true


func _process(delta):
	if not running:
		return
	elapsed += delta
	wave_timer -= delta
	if wave_timer <= 0.0:
		wave_timer = balance["match"]["wave_interval"]
		_spawn_wave()
	_tick_respawns(delta)
	_update_camera(delta)
	combat_left = max(0.0, combat_left - delta)
	if audio != null:
		var low = balance["sanity"]["low_threshold"]
		var heart = 0.0
		if player != null:
			heart = clamp((low - player.sanity) / low, 0.0, 1.0)
		audio.update_music(delta, combat_left > 0.0, heart)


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
		"tower", "throne":
			cue = "tower_fall"
		"boss":
			cue = "boss_roar"
	if audio != null:
		audio.play(cue, unit.global_position)
	note_combat(unit.global_position)


## Adds camera shake (world units, decays quickly). Called when the player is hit.
func shake(amount):
	_shake = min(_shake + amount, 0.8)


## Blood/ichor burst and stain for a hit or kill. Neutral monsters bleed dark green.
func spawn_blood(unit, count, stain):
	if atmo == null:
		return
	var col = Color(0.55, 0.04, 0.06)
	if unit.team == -1:
		col = Color(0.2, 0.45, 0.25)
	elif unit.kind == "tower" or unit.kind == "throne":
		col = Color(0.5, 0.45, 0.4)
	var pos = unit.global_position + Vector3(0, 1.0, 0)
	atmo.burst(pos, col, count, 6.0 if stain else 4.0)
	if stain:
		atmo.blood_pool(unit.global_position, col.darkened(0.3), 0.3 + count * 0.01)


func _build_camera():
	camera = Camera3D.new()
	camera.fov = 45.0
	camera.far = 200.0
	add_child(camera)
	camera.global_position = Vector3(0, 20, 14)
	camera.look_at(Vector3.ZERO)


func _update_camera(delta):
	if player == null:
		return
	var offset = Vector3(0, balance["map"]["camera_height"], balance["map"]["camera_back"])
	var target = player.global_position + offset
	camera.global_position = camera.global_position.lerp(target, clamp(delta * 8.0, 0.0, 1.0))
	camera.look_at(camera.global_position - offset)
	if _shake > 0.0:
		camera.global_position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake
		_shake = max(0.0, _shake - delta * 2.0)


# ----------------------------------------------------------------- spawning

func _add_unit(u):
	units.append(u)
	add_child(u)
	u.died.connect(_on_unit_died)
	return u


func _spawn_structures():
	var m = balance["map"]
	for team in [0, 1]:
		var side = -1.0 if team == 0 else 1.0
		var throne = Unit.new()
		throne.unit_name = "祭坛"
		throne.setup_simple("throne", team, balance["throne"], self, Color(0.35, 0.3, 0.45), Vector3(3.0, 3.0, 3.0), true)
		throne.position = Vector3(side * m["throne_x"], 0, 0)
		_add_unit(throne)
		thrones[team] = throne
		var prev = null
		for x in m["tower_x"]:
			var tower = Unit.new()
			tower.unit_name = "防御塔"
			tower.setup_simple("tower", team, balance["tower"], self, Color(0.45, 0.4, 0.3), Vector3(1.4, 5.0, 1.4), false)
			tower.position = Vector3(side * x, 0, 0)
			tower.shielded_by = prev
			_add_unit(tower)
			towers[team].append(tower)
			var light = OmniLight3D.new()
			light.light_color = Color(1.0, 0.7, 0.35)
			light.light_energy = 1.4
			light.omni_range = 10.0
			light.position = Vector3(0, 5.2, 0)
			tower.add_child(light)
			prev = tower
		throne.shielded_by = prev
		var glow = OmniLight3D.new()
		glow.light_color = Color(0.6, 0.4, 0.9)
		glow.light_energy = 1.6
		glow.omni_range = 12.0
		glow.position = Vector3(0, 3.5, 0)
		throne.add_child(glow)


func spawn_point(team, index):
	var side = -1.0 if team == 0 else 1.0
	return Vector3(side * balance["map"]["spawn_x"], 0, (index - 1) * 2.5)


func _spawn_heroes(player_hero_id):
	var pool = []
	var chosen = null
	for h in heroes_data:
		if h["id"] == player_hero_id:
			chosen = h
		else:
			pool.append(h)
	pool.shuffle()
	var hero_index = 0
	player = _make_hero(chosen, player_team, true, hero_index)
	for i in range(2):
		hero_index += 1
		_make_hero(pool.pop_back(), player_team, false, hero_index)
	for i in range(3):
		_make_hero(pool.pop_back(), 1 - player_team, false, i)


func _make_hero(data, team, is_player, index):
	var u = Unit.new()
	u.setup_hero(data, team, is_player, self)
	u.position = spawn_point(team, index)
	u.set_meta("spawn_index", index)
	_add_unit(u)
	heroes.append(u)
	return u


func _spawn_wave():
	sfx("horn")
	var cfg = balance["match"]
	for team in [0, 1]:
		for i in range(int(cfg["wave_size"])):
			var ranged = i == cfg["wave_size"] - 1
			var u = Unit.new()
			var stats = balance["ranged_minion"] if ranged else balance["minion"]
			var shade = Color(0.3, 0.55, 0.35) if team == player_team else Color(0.6, 0.25, 0.25)
			var size = Vector3(0.5, 1.2, 0.5) if ranged else Vector3(0.8, 1.0, 0.8)
			u.setup_simple("ranged_minion" if ranged else "minion", team, stats, self, shade, size, false)
			var p = spawn_point(team, 1)
			var side = -1.0 if team == 0 else 1.0
			u.position = Vector3(p.x - side * i * 1.5, 0, (i - 1) * 1.2)
			_add_unit(u)


func _spawn_neutrals():
	var m = balance["map"]
	for pos in m["camp_positions"]:
		slots.append({"kind": "camp", "pos": Vector3(pos[0], 0, pos[1]), "unit": null, "timer": 0.0})
	slots.append({"kind": "boss", "pos": Vector3(m["boss_pos"][0], 0, m["boss_pos"][1]), "unit": null, "timer": 0.0})
	for s in slots:
		_spawn_slot(s)


func _spawn_slot(slot):
	var u = Unit.new()
	if slot["kind"] == "boss":
		u.unit_name = "沉眠魔王"
		u.setup_simple("boss", -1, balance["boss"], self, Color(0.4, 0.1, 0.35), Vector3(3.0, 3.6, 3.0), true)
	else:
		u.unit_name = "异种"
		u.setup_simple("camp", -1, balance["camp"], self, Color(0.5, 0.2, 0.45), Vector3(1.4, 1.4, 1.4), false)
	u.position = slot["pos"]
	u.home = slot["pos"]
	_add_unit(u)
	slot["unit"] = u


func _tick_respawns(delta):
	for s in slots:
		if s["unit"] == null:
			s["timer"] -= delta
			if s["timer"] <= 0.0:
				_spawn_slot(s)
	for h in heroes:
		if h.dead:
			h.respawn_left -= delta
			if h.respawn_left <= 0.0:
				h.revive(spawn_point(h.team, h.get_meta("spawn_index")))


# ------------------------------------------------------------------ events

func _on_unit_died(unit, killer):
	_death_sound(unit)
	spawn_blood(unit, 24 if unit.kind in ["hero", "boss", "camp"] else 12, true)
	var hero_cfg = balance["hero"]
	if unit.kind == "hero":
		unit.visible = false
		unit.respawn_left = balance["match"]["respawn_base"] + balance["match"]["respawn_per_level"] * unit.level
		if Unit.valid(killer) and killer.kind == "hero":
			killer.kills += 1
			killer.gold += hero_cfg["gold_kill"]
			_grant_xp(killer, hero_cfg["xp_kill"])
		return
	_reward_for(unit, killer)
	if unit.kind == "throne":
		_end_match(1 - unit.team)
		return
	if unit.kind == "boss":
		_give_boss_buff(killer)
	for s in slots:
		if s["unit"] == unit:
			s["unit"] = null
			s["timer"] = balance[unit.kind]["respawn"]
	units.erase(unit)
	if unit.kind == "tower":
		towers[unit.team].erase(unit)
	unit.queue_free()


func _reward_for(unit, killer):
	if unit.reward_gold <= 0.0 and unit.reward_xp <= 0.0:
		return
	var team = -2
	if Unit.valid(killer):
		team = killer.team
	elif killer != null and is_instance_valid(killer):
		team = killer.team
	var near = []
	for h in heroes:
		if not h.dead and h.team == team and h.team != unit.team and h.distance_to(unit) <= balance["hero"]["xp_range"]:
			near.append(h)
	for h in near:
		_grant_xp(h, unit.reward_xp / near.size())
	if Unit.valid(killer) and killer.kind == "hero":
		killer.gold += unit.reward_gold
	else:
		for h in near:
			h.gold += unit.reward_gold * 0.5 / near.size()


func _grant_xp(hero, amount):
	hero.xp += amount
	var cfg = balance["hero"]
	while hero.level < cfg["level_cap"] and hero.xp >= cfg["xp_per_level"] * hero.level:
		hero.xp -= cfg["xp_per_level"] * hero.level
		hero.level += 1
		hero.recalc_stats()
		spawn_popup(hero.global_position + Vector3(0, 3.2, 0), "升级 " + str(hero.level), Color(1, 1, 0.4))
		if hero.is_player:
			sfx("level_up")


func _give_boss_buff(killer):
	if killer == null or not is_instance_valid(killer):
		return
	for h in heroes:
		if h.team == killer.team:
			h.team_buff_left = balance["boss"]["buff_secs"]
	notice.emit("魔王倒下了，击杀方获得增益")


func _end_match(winner):
	running = false
	if audio != null:
		audio.stop_music()
	sfx("victory" if winner == player_team else "defeat")
	match_ended.emit(winner)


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
		if not e.is_targetable():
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


## Command entry point for the UI: tries to buy an item for a hero.
## Returns "ok", "dead", "far" (not at base) or "poor" (gold or slots).
func request_buy(hero, item):
	if hero.dead:
		return "dead"
	if not near_base(hero):
		return "far"
	if not hero.buy_item(item):
		return "poor"
	sfx("buy")
	return "ok"


func pick_enemy(player_unit, point):
	var best = null
	var best_d = balance["ai"]["click_pick_radius"]
	for e in units:
		if e.dead or not is_enemy(player_unit, e) or not e.is_targetable():
			continue
		var d = Vector3(e.global_position.x - point.x, 0, e.global_position.z - point.z).length() - e.radius
		if d < best_d:
			best = e
			best_d = d
	return best


func clamp_point(p):
	var half = _half()
	return Vector3(clamp(p.x, -half[0], half[0]), 0.0, clamp(p.z, -half[1], half[1]))


func throne_point(team):
	return thrones[team].global_position


func base_point(team):
	return spawn_point(team, 1)


func near_base(u):
	return u.global_position.distance_to(thrones[u.team].global_position) <= balance["map"]["shop_radius"]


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
		if s["kind"] == "boss" and s["unit"] != null and u.distance_to(s["unit"]) <= balance["map"]["boss_aura"]:
			return true
	return false


func in_dark(u):
	return abs(u.global_position.z) > balance["map"]["dark_z"] and not near_friendly_light(u)


## Where an AI hero should stand: just behind its own front-line minion, else its outer tower.
func lane_goal(u):
	var front = null
	for e in units:
		if e.dead or e.team != u.team or (e.kind != "minion" and e.kind != "ranged_minion"):
			continue
		if front == null or (u.team == 0 and e.global_position.x > front) or (u.team == 1 and e.global_position.x < front):
			front = e.global_position.x
	if front == null:
		if towers[u.team].is_empty():
			front = thrones[u.team].global_position.x
		else:
			front = towers[u.team][0].global_position.x
	var back = -balance["ai"]["follow_gap"] if u.team == 0 else balance["ai"]["follow_gap"]
	var idx = u.get_meta("spawn_index") if u.has_meta("spawn_index") else 1
	return Vector3(front + back, 0, (idx - 1) * 1.5)


# ---------------------------------------------------------------------- vfx

func spawn_popup(pos, text, color):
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
	l.position = pos
	var tw = create_tween()
	tw.tween_property(l, "position:y", pos.y + 1.5, 0.8)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


func spawn_beam(a, b, color):
	var from = Vector3(a.x, 1.2, a.z)
	var to = Vector3(b.x, 1.2, b.z)
	var length = from.distance_to(to)
	if length < 0.05:
		return
	var m = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = Vector3(0.14, 0.14, length)
	m.mesh = box
	var mat = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material_override = mat
	add_child(m)
	m.look_at_from_position((from + to) * 0.5, to, Vector3.UP)
	var tw = create_tween()
	tw.tween_interval(0.1)
	tw.tween_callback(m.queue_free)


func spawn_ring(center, radius, color):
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

func ground_point(screen_pos = null):
	var mp = get_viewport().get_mouse_position()
	if screen_pos != null:
		mp = screen_pos
	var origin = camera.project_ray_origin(mp)
	var dir = camera.project_ray_normal(mp)
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)
	if hit == null:
		return null
	return hit


func _unhandled_input(event):
	if not running or player == null or player.dead:
		return
	if event is InputEventMouseButton and event.pressed and (event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT):
		var p = ground_point(event.position)
		if p == null:
			notice.emit("点击没有落在地面上")
			return
		if player.madness_left > 0.0:
			return
		var target = pick_enemy(player, p)
		if target != null:
			player.attack_target = target
			player.move_target = null
			notice.emit("攻击 " + target.unit_name)
		else:
			player.attack_target = null
			player.move_target = clamp_point(p)
			spawn_ring(p, 0.6, Color(0.9, 0.9, 0.9))
			notice.emit("移动到 (%d, %d)" % [int(p.x), int(p.z)])
	elif event is InputEventKey and event.pressed and not event.echo:
		var idx = -1
		for i in 4:
			if Settings.is_pressed(event, "skill_%d" % (i + 1)):
				idx = i
		if Settings.is_pressed(event, "stop"):
			player.attack_target = null
			player.move_target = null
		if idx >= 0:
			var gp = ground_point()
			if gp != null:
				player.cast_skill(idx, gp)
