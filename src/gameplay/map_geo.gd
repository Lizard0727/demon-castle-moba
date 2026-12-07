class_name MapGeo
extends RefCounted
## Geometry of the 5v5 map: three lane polylines (top, mid, bottom), sampling and distances.
## Lane points run from the defenders' base (team 0, left) to the invaders' base (team 1, right).
## Data lives in match_balance.json -> map.lanes. Pure helpers, no scene access.

var lanes: Array = []        # Array of Array[Vector3]
var lane_len: Array = []
var lane_names: Array = []


func _init(map_cfg: Dictionary):
	for l in map_cfg["lanes"]:
		var pts = []
		for p in l["points"]:
			pts.append(Vector3(p[0], 0, p[1]))
		lanes.append(pts)
		lane_names.append(l["name"])
		var total = 0.0
		for i in range(pts.size() - 1):
			total += pts[i].distance_to(pts[i + 1])
		lane_len.append(total)


## Point at fraction s (0 = team 0 end, 1 = team 1 end) along lane `lane`.
func sample(lane: int, s: float) -> Vector3:
	var pts = lanes[lane]
	var target = clampf(s, 0.0, 1.0) * lane_len[lane]
	for i in range(pts.size() - 1):
		var seg = pts[i].distance_to(pts[i + 1])
		if target <= seg or i == pts.size() - 2:
			return pts[i].lerp(pts[i + 1], clampf(target / maxf(seg, 0.001), 0.0, 1.0))
		target -= seg
	return pts[pts.size() - 1]


## Lane fraction (0..1) of the point on the lane closest to p.
func project(lane: int, p: Vector3) -> float:
	var pts = lanes[lane]
	var best = 1e9
	var best_s = 0.0
	var acc = 0.0
	for i in range(pts.size() - 1):
		var a = pts[i]
		var b = pts[i + 1]
		var ab = b - a
		var t = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var c = a + ab * t
		var d = Vector2(c.x - p.x, c.z - p.z).length()
		if d < best:
			best = d
			best_s = (acc + ab.length() * t) / lane_len[lane]
		acc += ab.length()
	return best_s


func dist_to_lane(lane: int, p: Vector3) -> float:
	var pts = lanes[lane]
	var best = 1e9
	for i in range(pts.size() - 1):
		var a = pts[i]
		var ab = pts[i + 1] - a
		var t = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var c = a + ab * t
		best = minf(best, Vector2(c.x - p.x, c.z - p.z).length())
	return best


func dist_to_lanes(p: Vector3) -> float:
	var best = 1e9
	for i in lanes.size():
		best = minf(best, dist_to_lane(i, p))
	return best


## Nearest lane index to p.
func nearest_lane(p: Vector3) -> int:
	var best = 0
	var bd = 1e9
	for i in lanes.size():
		var d = dist_to_lane(i, p)
		if d < bd:
			bd = d
			best = i
	return best


## Lane waypoint list for a team marching to the enemy base (team 0 goes forward, team 1 reversed).
func path_for(team: int, lane: int) -> Array:
	var pts = lanes[lane].duplicate()
	if team == 1:
		pts.reverse()
	return pts
