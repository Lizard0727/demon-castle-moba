extends SceneTree
## Map data validation for every shipped map (classic + canyon): structures, camps, spawns, fountains and pits are inside
## the bounds; lane polylines connect base to base; structures are symmetric between the teams; camps do not sit on lanes.
## Run: godot --headless --path . --script res://tests/integration/map_test.gd   (exit code 1 on failure)

var failures: Array = []
var checks = 0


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
	print("map_test: ", checks, " checks, ", failures.size(), " failures")
	quit(1 if not failures.is_empty() else 0)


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
