extends SceneTree
## Map data validation for every shipped map (classic + canyon): structures, camps, spawns, fountains and pits are inside
## the bounds; lane polylines connect base to base; structures are symmetric between the teams; camps do not sit on lanes.
## Run: godot --headless --path . --script res://tests/integration/map_test.gd   (exit code 1 on failure)

var failures: Array = []
var checks = 0
var logic_pending = false
var sim_maps: Array = []        # map ids still to simulate (300 s AI match each, see _process)
var sim_arena = null
var sim_id = ""
var sim_t = 0.0
var sim_started = false
var sim_samples = {}            # unit instance id -> {pos, t, stuck}
var sim_next_sample = 0.0
var sim_stuck_max = 0.0
var sim_stuck_who = ""
var sim_lane_max = [0.0, 0.0, 0.0]
var sim_lane_min = [1.0, 1.0, 1.0]
var sim_contacts = 0
const SIM_SECONDS = 300.0
const STUCK_LIMIT = 14.0


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures.append(msg)
		print("FAIL: ", msg)


func _inside(p: Vector3, half: Array, margin: float = 0.0) -> bool:
	return absf(p.x) <= half[0] - margin and absf(p.z) <= half[1] - margin


func _initialize() -> void:
	var balance = GameData.load_json(GameData.BALANCE_PATH)
	var classic_mid = 0.0
	for id in MapData.MAPS.keys():
		var map = MapData.new(id, balance)
		_check_map(id, map)
		if id == "classic":
			classic_mid = map.geo.lane_len[1]
		else:
			print(id, ": mid lane ", int(map.geo.lane_len[1]), " u (x", snappedf(map.geo.lane_len[1] / classic_mid, 0.01), " classic), side lanes ",
				int(map.geo.lane_len[0]), " / ", int(map.geo.lane_len[2]))
			_ok(map.geo.lane_len[1] / classic_mid >= 1.4, "%s: mid lane at least 1.4x classic" % id)
	# MatchConfig plumbing
	var lobby = MatchBuilder.make_lobby("practice", 1, "x", {"map": "canyon"})
	_ok(str(lobby["map"]) == "canyon", "make_lobby keeps the map override")
	var lobby_default = MatchBuilder.make_lobby("practice", 1, "x")
	_ok(str(lobby_default["map"]) == "classic", "default map is classic")
	var bogus = MatchBuilder.make_lobby("practice", 1, "x", {"map": "nowhere"})
	_ok(str(bogus["map"]) == "classic", "unknown map id falls back to classic")
	_ok(str(MatchBuilder.finalize(lobby)["map"]) == "canyon", "finalize carries the map into the MatchConfig")
	for id in MapData.MAPS.keys():
		_check_terrain_data(id, MapData.new(id, balance))
	logic_pending = true   # the logic checks need arenas inside the running tree: first _process frame


func _finish() -> void:
	print("map_test: ", checks, " checks, ", failures.size(), " failures")
	quit(1 if not failures.is_empty() else 0)


## 300 s AI-vs-AI simulation per map; fails when a unit sits in contact with an obstacle without moving for STUCK_LIMIT seconds.
func _next_sim() -> void:
	if sim_arena != null:
		_end_sim()
	if sim_maps.is_empty():
		_finish()
		return
	sim_id = sim_maps.pop_front()
	sim_arena = Arena.new()
	root.add_child(sim_arena)
	sim_arena.heroes_data = GameData.heroes()
	var cfg = sim_arena._default_config("selena")
	cfg["map"] = sim_id
	sim_arena.start(cfg)
	sim_arena.player.is_player = false
	sim_arena.player.ai_level = "normal"
	sim_t = 0.0
	sim_next_sample = 1.0
	sim_samples = {}
	sim_stuck_max = 0.0
	sim_stuck_who = ""
	sim_lane_max = [0.0, 0.0, 0.0]
	sim_lane_min = [1.0, 1.0, 1.0]
	sim_contacts = 0


func _end_sim() -> void:
	var ok_lane = true
	for l in range(3):
		if sim_lane_max[l] < 0.3 or sim_lane_min[l] > 0.7:
			ok_lane = false
	_ok(sim_stuck_max < STUCK_LIMIT, "%s: sim: nobody stuck at an obstacle for %.0f s (worst %.1f s: %s)" % [sim_id, STUCK_LIMIT, sim_stuck_max, sim_stuck_who])
	_ok(ok_lane, "%s: sim: waves advanced in all lanes (%s / %s)" % [sim_id, sim_lane_max, sim_lane_min])
	_ok(sim_arena.terrain.plans > 0 or sim_id == "never", "%s: sim: detours were planned (%d)" % [sim_id, sim_arena.terrain.plans])
	print(sim_id, " sim: ", int(sim_t), " s, kills ", sim_arena.team_kills, ", detours planned ", sim_arena.terrain.plans, ", worst contact-stall ", snappedf(sim_stuck_max, 0.1), " s (", sim_stuck_who, "), unit-obstacle contacts sampled ", sim_contacts)
	sim_arena.queue_free()
	sim_arena = null


func _process(delta: float) -> bool:
	if logic_pending:
		logic_pending = false
		for id in MapData.MAPS.keys():
			_check_terrain_logic(id)
		if "--no-sim" in OS.get_cmdline_user_args():
			_finish()
			return false
		Engine.time_scale = 6.0
		sim_maps = MapData.MAPS.keys()
		_next_sim()
		return false
	if sim_arena == null or not sim_arena.running:
		return false
	sim_t += delta
	var a = sim_arena
	if sim_t >= sim_next_sample:
		sim_next_sample += 1.0
		_sample_units(a)
	if sim_t >= SIM_SECONDS or a.finished:
		_next_sim()
	return false


func _sample_units(a) -> void:
	var ter = a.terrain
	for u in a.units:
		if not is_instance_valid(u) or u.dead:
			continue
		if u.kind in ["tower", "seal", "throne", "camp", "boss", "beast", "summon"]:   # summon: turrets stand still by design
			continue
		if u.kind in ["minion", "ranged_minion", "cannon", "super_minion"] and u.lane >= 0 and u.lane < 3:
			var sp = a.geo.project(u.lane, u.global_position)
			if u.team == 0:
				sim_lane_max[u.lane] = maxf(sim_lane_max[u.lane], sp)
			else:
				sim_lane_min[u.lane] = minf(sim_lane_min[u.lane], sp)
		var id = u.get_instance_id()
		var pos = u.global_position
		var rec = sim_samples.get(id, null)
		var touching = ter.clearance(pos) < ter.margin + 0.6
		if touching:
			sim_contacts += 1
		if rec == null:
			sim_samples[id] = {"pos": pos, "stuck": 0.0}
			continue
		var moved = pos.distance_to(rec["pos"])
		rec["pos"] = pos
		var busy = u.stun_left > 0.0 or u.recall_left > 0.0 or u.has_status("root") or u.has_status("fear") or u.attack_target != null and u.in_reach(u.attack_target)
		if touching and moved < 0.2 and not busy:
			rec["stuck"] += 1.0
		else:
			rec["stuck"] = 0.0
		if rec["stuck"] > sim_stuck_max:
			sim_stuck_max = rec["stuck"]
			sim_stuck_who = "%s %s at %s" % [u.kind, u.name, pos]


func _check_map(id: String, map: MapData) -> void:
	var half = map.half()
	var geo = map.geo
	var lane_w = float(map.cfg["lane_width"])
	_ok(geo.lanes.size() == 3, "%s: three lanes" % id)
	for lane in range(geo.lanes.size()):
		var pts = geo.lanes[lane]
		_ok(pts.size() >= 2, "%s: lane %d has points" % [id, lane])
		for p in pts:
			_ok(_inside(p, half), "%s: lane %d point %s inside bounds" % [id, lane, p])
		# the lane runs from team 0's base to team 1's base
		_ok(pts[0].distance_to(map.throne_pos(0)) < pts[0].distance_to(map.throne_pos(1)), "%s: lane %d starts at team 0 base" % [id, lane])
		_ok(pts[pts.size() - 1].distance_to(map.throne_pos(1)) < pts[pts.size() - 1].distance_to(map.throne_pos(0)), "%s: lane %d ends at team 1 base" % [id, lane])
		_ok(pts[0].distance_to(map.throne_pos(0)) < 26.0, "%s: lane %d start is near its base" % [id, lane])
		_ok(pts[pts.size() - 1].distance_to(map.throne_pos(1)) < 26.0, "%s: lane %d end is near the enemy base" % [id, lane])
	# waves meet in the middle: equal-length halves around the lane midpoint
	for team in [0, 1]:
		var thr = map.throne_pos(team)
		_ok(_inside(thr, half, 3.0), "%s: throne %d inside" % [id, team])
		_ok(map.nexus_positions(team).size() == 2, "%s: two nexus towers for team %d" % [id, team])
		for np in map.nexus_positions(team):
			_ok(_inside(np, half, 1.0), "%s: nexus tower inside" % id)
			_ok(np.distance_to(thr) < 12.0, "%s: nexus tower close to its throne" % id)
		_ok(map.spawn_point(team, 0) != map.spawn_point(team, 4), "%s: spawn points differ" % id)
		for i in range(5):
			_ok(_inside(map.spawn_point(team, i), half, 1.0), "%s: spawn %d/%d inside" % [id, team, i])
			_ok(map.spawn_point(team, i).distance_to(thr) < 12.0, "%s: spawn %d/%d near the throne" % [id, team, i])
		var fp = map.cfg["fountain"][str(team)] if map.cfg.has("fountain") else null
		if fp != null:
			var f = Vector3(fp[0], 0, fp[1])
			_ok(_inside(f, half, float(map.cfg.get("fountain_radius", 4.2))), "%s: fountain %d inside bounds incl. radius" % [id, team])
			_ok(f.distance_to(thr) >= 8.0, "%s: fountain %d is >= 8 behind the throne" % [id, team])
			# behind the throne: farther from the enemy throne than the throne itself
			_ok(f.distance_to(map.throne_pos(1 - team)) > thr.distance_to(map.throne_pos(1 - team)), "%s: fountain %d is behind its throne" % [id, team])
	# symmetric throne / structures: lane fraction of team 0 + team 1 structure = 1 on the same lane
	for lane in range(geo.lanes.size()):
		for key in ["t1", "t2", "seal"]:
			var a = map.structure_pos(0, lane, key)
			var b = map.structure_pos(1, lane, key)
			_ok(_inside(a, half, 1.0) and _inside(b, half, 1.0), "%s: lane %d %s inside" % [id, lane, key])
			var sa = geo.project(lane, a)
			var sb = geo.project(lane, b)
			_ok(absf(sa + sb - 1.0) < 0.01, "%s: lane %d %s symmetric (%.3f + %.3f)" % [id, lane, key, sa, sb])
			_ok(geo.dist_to_lane(lane, a) < 0.5, "%s: lane %d %s sits on its lane" % [id, lane, key])
		# order along the lane from the base: seal < t2 < t1
		var s_seal = geo.project(lane, map.structure_pos(0, lane, "seal"))
		var s_t2 = geo.project(lane, map.structure_pos(0, lane, "t2"))
		var s_t1 = geo.project(lane, map.structure_pos(0, lane, "t1"))
		_ok(s_seal < s_t2 and s_t2 < s_t1 and s_t1 < 0.5, "%s: lane %d structure order seal<t2<t1<middle" % [id, lane])
	_ok(absf(geo.lane_len[0] - geo.lane_len[2]) < 1.0 or id == "classic", "%s: side lanes equally long" % id)
	_ok(absf(map.throne_pos(0).distance_to(Vector3.ZERO) - map.throne_pos(1).distance_to(Vector3.ZERO)) < 0.1, "%s: thrones equidistant from the centre" % id)
	# camps
	var by_side = {0: {}, 1: {}}
	for c in map.camps():
		_ok(_inside(c["pos"], half, 2.0), "%s: camp %s inside" % [id, c["pos"]])
		_ok(geo.dist_to_lanes(c["pos"]) > lane_w * 0.5 + 3.0, "%s: camp %s is off the lanes" % [id, c["pos"]])
		var side = int(c["side"])
		_ok(side == 0 or side == 1, "%s: camp has a side" % id)
		by_side[side][c["type"]] = int(by_side[side].get(c["type"], 0)) + 1
		# a camp belongs to its owner's half: closer to its own throne than the enemy's
		if id == "canyon":
			_ok(c["pos"].distance_to(map.throne_pos(side)) < c["pos"].distance_to(map.throne_pos(1 - side)), "%s: camp %s on its own side" % [id, c["pos"]])
	_ok(by_side[0] == by_side[1], "%s: both sides have the same camp mix %s vs %s" % [id, by_side[0], by_side[1]])
	_ok(by_side[0].has("buff_light") and by_side[0].has("buff_fury") and by_side[0].has("small"), "%s: each side has small + both buff camps" % id)
	# pits
	for pit in [map.boss_pos(), map.beast_pos()]:
		_ok(_inside(pit, half, 6.0), "%s: pit inside" % id)
	_ok(map.boss_pos().distance_to(map.beast_pos()) > 20.0, "%s: pits are apart" % id)
	# canyon specifics: river separates the bases, perpendicular to the mid diagonal
	if id == "canyon":
		var rp = map.river_points()
		_ok(rp.size() > 4, "canyon: river polyline")
		for p in rp:
			_ok(absf(p.x) <= half[0] + 60.0, "canyon: river points sane")
		_ok(map.dist_to_river(Vector3.ZERO) < 3.0, "canyon: river crosses the map centre")
		_ok(map.dist_to_river(map.boss_pos()) < 3.0 and map.dist_to_river(map.beast_pos()) < 3.0, "canyon: both pits sit on the river")
		_ok(map.dist_to_river(map.throne_pos(0)) > 60.0 and map.dist_to_river(map.throne_pos(1)) > 60.0, "canyon: bases far from the river")
		# bases in opposite corners as seen by the camera: team 0 bottom-left (-x, +z), team 1 top-right
		_ok(map.throne_pos(0).x < 0 and map.throne_pos(0).z > 0, "canyon: team 0 bottom-left")
		_ok(map.throne_pos(1).x > 0 and map.throne_pos(1).z < 0, "canyon: team 1 top-right")
		# lane roles: top lane goes up the left edge, bot lane along the bottom
		_ok(geo.sample(0, 0.25).x < -60.0, "canyon: top lane hugs the left edge first")
		_ok(geo.sample(2, 0.25).z > 60.0, "canyon: bot lane hugs the bottom edge first")
		_ok(absf(geo.sample(1, 0.5).length()) < 1.0, "canyon: mid lane crosses the centre")
	for role in ["top", "mid", "bot", "support", "jungle"]:
		_ok(map.lane_for_role(role) >= 0 and map.lane_for_role(role) < 3, "%s: role %s maps to a lane" % [id, role])


# ---------------------------------------------------------------- terrain: bushes and obstacles (data)

## Maps are symmetric under a group of four transforms (docs/maps.md): classic mirrors x and z, canyon swaps the teams (point
## reflection) and the top / bottom lanes (reflection across the main diagonal).
func _transforms(id: String) -> Array:
	if id == "canyon":
		return [func(p): return Vector2(-p.x, -p.y), func(p): return Vector2(-p.y, -p.x)]
	return [func(p): return Vector2(-p.x, p.y), func(p): return Vector2(p.x, -p.y)]


func _centres(list: Array) -> Array:
	var out = []
	for o in list:
		var c = Vector2.ZERO
		if o.has("pos"):
			c = Vector2(float(o["pos"][0]), float(o["pos"][1]))
		else:
			for p in o["points"]:
				c += Vector2(float(p[0]), float(p[1]))
			c /= float(o["points"].size())
		out.append(c)
	return out


func _symmetric(centres: Array, tf: Callable) -> int:
	var missing = 0
	for c in centres:
		var m = tf.call(c)
		var found = false
		for d in centres:
			if m.distance_to(d) < 0.35:
				found = true
				break
		if not found:
			missing += 1
	return missing


func _check_terrain_data(id: String, map: MapData) -> void:
	var half = map.half()
	var geo = map.geo
	var lane_w = float(map.cfg["lane_width"])
	var bushes = map.bushes()
	var obstacles = map.obstacles()
	_ok(bushes.size() >= 40, "%s: at least 40 bushes (%d)" % [id, bushes.size()])
	_ok(obstacles.size() >= 20, "%s: at least 20 obstacles (%d)" % [id, obstacles.size()])
	var key_points = []   # things that must stay clear of obstacles
	for team in [0, 1]:
		key_points.append([map.throne_pos(team), 5.0])
		key_points.append([map.fountain_pos(team), 4.0])
		for np in map.nexus_positions(team):
			key_points.append([np, 3.0])
		for i in range(5):
			key_points.append([map.spawn_point(team, i), 2.0])
		for lane in range(3):
			for key in ["t1", "t2", "seal"]:
				key_points.append([map.structure_pos(team, lane, key), 3.5])
	for c in map.camps():
		key_points.append([c["pos"], 4.0])
	key_points.append([map.boss_pos(), 4.5])
	key_points.append([map.beast_pos(), 4.5])
	var ids = {}
	for b in bushes:
		_ok(not ids.has(b["id"]), "%s: bush id %s unique" % [id, b["id"]])
		ids[b["id"]] = true
		var c = Vector2.ZERO
		if b["shape"] == "circle":
			c = Vector2(b["pos"][0], b["pos"][1])
			_ok(float(b["r"]) >= 1.5 and float(b["r"]) <= 6.0, "%s: bush %s radius sane" % [id, b["id"]])
			_ok(absf(c.x) + b["r"] <= half[0] and absf(c.y) + b["r"] <= half[1], "%s: bush %s inside bounds" % [id, b["id"]])
		else:
			_ok(b["points"].size() >= 4, "%s: bush %s polygon has points" % [id, b["id"]])
			for p in b["points"]:
				c += Vector2(p[0], p[1])
				_ok(absf(p[0]) <= half[0] and absf(p[1]) <= half[1], "%s: bush %s point inside bounds" % [id, b["id"]])
			c /= b["points"].size()
		_ok(geo.dist_to_lanes(Vector3(c.x, 0, c.y)) > lane_w * 0.5, "%s: bush %s centre is off the lane stone" % [id, b["id"]])
		for kp in key_points:
			_ok(Vector2(kp[0].x, kp[0].z).distance_to(c) > 1.5, "%s: bush %s not on a structure / camp" % [id, b["id"]])
	for o in obstacles:
		_ok(not ids.has(o["id"]), "%s: obstacle id %s unique" % [id, o["id"]])
		ids[o["id"]] = true
		var samples = []
		var rad = 0.0
		match str(o["shape"]):
			"circle":
				samples = [Vector2(o["pos"][0], o["pos"][1])]
				rad = float(o["r"])
			"box":
				var c = Vector2(o["pos"][0], o["pos"][1])
				var sz = Vector2(o["size"][0], o["size"][1])
				var a = deg_to_rad(float(o["rot"]))
				var ux = Vector2(cos(a), sin(a)) * sz.x * 0.5
				var vx = Vector2(-sin(a), cos(a)) * sz.y * 0.5
				samples = [c, c + ux, c - ux, c + vx, c - vx, c + ux + vx, c + ux - vx, c - ux + vx, c - ux - vx]
				rad = 0.0
			"wall":
				for p in o["points"]:
					samples.append(Vector2(p[0], p[1]))
				rad = float(o["r"])
		for sp in samples:
			var p3 = Vector3(sp.x, 0, sp.y)
			_ok(absf(sp.x) <= half[0] and absf(sp.y) <= half[1], "%s: obstacle %s inside bounds" % [id, o["id"]])
			# the lane stone (minion path) stays free, with room for the unit radius
			_ok(geo.dist_to_lanes(p3) - rad >= lane_w * 0.5 + 0.4, "%s: obstacle %s keeps clear of the lane (%.1f)" % [id, o["id"], geo.dist_to_lanes(p3) - rad - lane_w * 0.5])
			for kp in key_points:
				_ok(Vector2(kp[0].x, kp[0].z).distance_to(sp) - rad >= float(kp[1]) - 0.5, "%s: obstacle %s keeps clear of %s" % [id, o["id"], kp[0]])
	# symmetry between the teams / lanes
	for tf in _transforms(id):
		_ok(_symmetric(_centres(bushes), tf) == 0, "%s: bushes are symmetric" % id)
		_ok(_symmetric(_centres(obstacles), tf) == 0, "%s: obstacles are symmetric" % id)
	# per-half counts equal
	var left = 0
	var right = 0
	for c in _centres(bushes):
		if id == "canyon":
			if c.x - c.y < 0.0:
				left += 1
			else:
				right += 1
		elif c.x < 0.0:
			left += 1
		else:
			right += 1
	_ok(left == right, "%s: both teams' halves have the same number of bushes (%d / %d)" % [id, left, right])


# ---------------------------------------------------------------- terrain: logic (collision, path finding, bush vision)

func _new_arena(id: String):
	var a = Arena.new()
	root.add_child(a)
	a.heroes_data = GameData.heroes()
	var cfg = a._default_config("selena")
	cfg["map"] = id
	a.start(cfg)
	for h in a.heroes:
		h.process_mode = Node.PROCESS_MODE_DISABLED   # we drive the units by hand
	return a


func _check_terrain_logic(id: String) -> void:
	var a = _new_arena(id)
	var ter: MapTerrain = a.terrain
	var hero = a.heroes[0]
	var foe = a.heroes[5]
	var ally = a.heroes[1]
	# --- collision: push-out and blocked movement
	var circle_ob = null
	for o in a.map.obstacles():
		if o["shape"] == "circle" and float(o["r"]) >= 1.6:
			circle_ob = o
			break
	var c3 = Vector3(circle_ob["pos"][0], 0, circle_ob["pos"][1])
	var pushed = a.clamp_point(c3)
	_ok(ter.clearance(pushed) >= ter.margin - 0.05, "%s: a point inside an obstacle is pushed out" % id)
	_ok(pushed.distance_to(c3) >= float(circle_ob["r"]) + ter.margin - 0.1, "%s: pushed to the surface of the circle (%.2f)" % [id, pushed.distance_to(c3)])
	var worst = 99.0
	var pos = c3 + Vector3(-1, 0, 0.15) * (float(circle_ob["r"]) + 3.5)
	var dir = Vector3(1, 0, -0.0).normalized()
	for i in 80:   # walk straight through the rock without steering: collision alone must hold the line
		pos = a.clamp_point(pos + dir * 0.54)
		worst = minf(worst, ter.clearance(pos))
	_ok(worst >= ter.margin - 0.05, "%s: walking straight at an obstacle never enters it (%.2f)" % [id, worst])
	var wall_ob = null
	for o in a.map.obstacles():
		if o["shape"] == "box":
			wall_ob = o
			break
	var wc = Vector3(wall_ob["pos"][0], 0, wall_ob["pos"][1])
	_ok(ter.clearance(wc) < 0.0, "%s: box obstacle centre is solid" % id)
	_ok(not ter.segment_clear(wc + Vector3(-9, 0, 0), wc + Vector3(9, 0, 0)) or not ter.segment_clear(wc + Vector3(0, 0, -9), wc + Vector3(0, 0, 9)), "%s: a segment through a box is not clear" % id)
	# --- units: a hero walks around obstacles to a goal behind them (steering + collision, no stalls)
	var goals = _route_points(a)
	var walks = 0
	var walk_fail = []
	for k in range(goals.size()):
		var from: Vector3 = goals[k]
		var to: Vector3 = goals[(k * 5 + 3) % goals.size()]
		if from.distance_to(to) < 12.0:
			continue
		hero.global_position = from
		var steps = 0
		var budget = int(from.distance_to(to) / 0.5 * 2.2) + 80
		var arrived = false
		while steps < budget:
			a.elapsed += 0.1
			ter.now = a.elapsed
			if hero.move_toward_point(to, 0.1):
				arrived = true
				break
			steps += 1
		walks += 1
		if not arrived:
			walk_fail.append("%s -> %s ended %s" % [from, to, hero.global_position])
	_ok(walk_fail.is_empty(), "%s: hero reaches %d / %d goals around obstacles: %s" % [id, walks - walk_fail.size(), walks, walk_fail.slice(0, 3)])
	# --- reachability from both thrones to every camp / pit / tower, and the same effort for both teams
	for team in [0, 1]:
		var thr = a.map.throne_pos(team)
		for c in a.map.camps():
			var path = ter.find_path(thr, c["pos"])
			_ok(not path.is_empty() or ter.segment_clear(thr, c["pos"]), "%s: team %d can reach camp %s" % [id, team, c["pos"]])
		for pit in [a.map.boss_pos(), a.map.beast_pos()]:
			_ok(not ter.find_path(thr, pit).is_empty() or ter.segment_clear(thr, pit), "%s: team %d can reach pit %s" % [id, team, pit])
	var tf0 = _transforms(id)[0]
	var worst_ratio = 1.0
	for c in a.map.camps():
		var m2 = tf0.call(Vector2(c["pos"].x, c["pos"].z))
		var mirror = Vector3(m2.x, 0, m2.y)
		var l0 = _path_len(ter, a.map.throne_pos(0), c["pos"])
		var l1 = _path_len(ter, a.map.throne_pos(1), mirror)
		worst_ratio = maxf(worst_ratio, maxf(l0, l1) / maxf(minf(l0, l1), 1.0))
	_ok(worst_ratio < 1.08, "%s: path lengths to mirrored camps match between teams (worst ratio %.3f)" % [id, worst_ratio])
	# --- bush vision rules
	var bi = _bush_with_room(ter)
	var bc = Vector3(ter.bushes[bi]["c"].x, 0, ter.bushes[bi]["c"].y)
	var far = bc
	for off in [Vector3(30, 0, 0), Vector3(-30, 0, 0), Vector3(0, 0, 30), Vector3(0, 0, -30), Vector3(22, 0, 22), Vector3(-22, 0, -22)]:
		var q = a.clamp_point(bc + off)
		if q.distance_to(bc) > 20.0 and ter.bush_at(q) < 0 and ter.clearance(q) > 3.0:
			far = q
			break
	_ok(far.distance_to(bc) > 20.0, "%s: found open ground away from the test bush" % id)
	for h in a.heroes:   # park everybody far away from the test bush first
		h.global_position = Vector3(a.map.throne_pos(h.team)) + Vector3(0, 0, 0)
	hero.global_position = bc
	foe.global_position = far
	ally.global_position = far + Vector3(0, 0, 4)
	a.elapsed += 1.0
	a.update_vision()
	_ok(ter.in_bush(hero), "%s: hero stands in bush %d" % [id, bi])
	_ok(not hero.visible_to(foe), "%s: a hero in a bush is invisible to far enemies" % id)
	_ok(foe.visible_to(hero), "%s: ... but not the other way round (foe in the open)" % id)
	_ok(hero.visible_to(ally), "%s: allies always see a hero in a bush" % id)
	_ok(a.nearest_enemy(foe, 40.0, false) != hero, "%s: enemies cannot auto-target a hidden hero" % id)
	# fog: the local team sees an ENEMY hero in a bush only through the reveal rules
	foe.global_position = bc + Vector3(0.0, 0, 9.0)
	a.player_team = 0
	hero.team = 1 if hero.team == 0 else 0     # now the bush hero is the enemy of the local team (team 0 player)
	hero.global_position = bc
	foe.global_position = bc + Vector3(0, 0, 9.0)
	var local_ally = a.heroes[1]
	local_ally.team = 0
	local_ally.global_position = bc + Vector3(0, 0, 12.0)    # 12 u away: inside the sight range (15) but outside the reveal range
	a.update_vision()
	_ok(not hero.seen, "%s: an enemy hero in a bush stays hidden (seen=false) within sight range" % id)
	local_ally.global_position = bc + Vector3(0, 0, ter.reveal_range - 0.8)
	a.update_vision()
	_ok(hero.seen, "%s: ... but is revealed by an enemy hero within the reveal range" % id)
	local_ally.global_position = bc + Vector3(0, 0, 12.0)
	a.update_vision()
	_ok(not hero.seen, "%s: hidden again once the enemy leaves" % id)
	local_ally.global_position = bc + Vector3(0, 0, 12.0)
	ter.reveal(hero)    # attacked / cast
	a.update_vision()
	_ok(hero.seen and hero.visible_to(local_ally), "%s: attacking from a bush reveals the hero" % id)
	a.elapsed += ter.reveal_time + 0.2
	a.update_vision()
	_ok(not hero.seen and not hero.visible_to(local_ally), "%s: the reveal wears off after %.1f s" % [id, ter.reveal_time])
	# same bush reveals
	local_ally.global_position = bc + Vector3(0.5, 0, 0.0)
	a.update_vision()
	_ok(hero.visible_to(local_ally), "%s: an enemy in the same bush sees the hero" % id)
	# a minion standing in a bush is not hidden (only heroes hide)
	a.queue_free()
	a = null


func _bush_with_room(ter: MapTerrain) -> int:
	for i in ter.bushes.size():
		var b = ter.bushes[i]
		if b["shape"] == "circle" and float(b["r"]) >= 2.5 and ter.clearance(Vector3(b["c"].x, 0, b["c"].y)) > 4.0 and absf(b["c"].x) < 40.0:
			return i
	return 0


func _path_len(ter: MapTerrain, a: Vector3, b: Vector3) -> float:
	var pts = ter.find_path(a, b)
	if pts.is_empty():
		return a.distance_to(b)
	var l = 0.0
	var prev = a
	for p in pts:
		l += prev.distance_to(p)
		prev = p
	return l


## Spread of points to walk between: camps, pits, tower positions, spawn points (all open ground by construction).
func _route_points(a) -> Array:
	var pts = []
	for c in a.map.camps():
		pts.append(c["pos"])
	pts.append(a.map.boss_pos())
	pts.append(a.map.beast_pos())
	for team in [0, 1]:
		pts.append(a.map.spawn_point(team, 2))
		for lane in range(3):
			pts.append(a.map.structure_pos(team, lane, "t1"))
	return pts
