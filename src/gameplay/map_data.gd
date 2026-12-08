class_name MapData
extends RefCounted
## Everything map-specific for a match: lane polylines (via MapGeo), structure / spawn / fountain / camp / pit positions,
## river path and scenery hints. Two maps ship: "classic" (horizontal, numbers in match_balance.json -> map) and
## "canyon" (diagonal, assets/data/map_canyon.json). See docs/maps.md for the schema and how to add a map.
##
## Usage: `var map = MapData.new(map_id, balance)`; afterwards `balance["map"] = map.cfg` holds the merged dictionary, so
## legacy readers of balance["map"] (lane_width, shop_radius, light_radius, boss_aura ...) keep working on every map.

const CLASSIC = "classic"
const CANYON = "canyon"
const CANYON_PATH = "res://assets/data/map_canyon.json"
const CLASSIC_PATH = "res://assets/data/map_classic.json"   # terrain layer only (bushes, obstacles); geometry stays in match_balance.json
const MAPS = {
	"classic": {"name": "经典", "path": CLASSIC_PATH},
	"canyon": {"name": "峡谷", "path": CANYON_PATH},
}

var id: String = CLASSIC
var cfg: Dictionary = {}     # merged map dictionary (same shape as match_balance.json -> map)
var geo: MapGeo = null


## `balance` is the already loaded match_balance dictionary. Unknown ids fall back to the classic map.
func _init(map_id: String, balance: Dictionary):
	id = map_id if MAPS.has(map_id) else CLASSIC
	cfg = (balance["map"] as Dictionary).duplicate(true)
	var extra = GameData.load_json(MAPS[id]["path"])
	if extra is Dictionary:
		for k in extra.keys():
			cfg[k] = extra[k]
	geo = MapGeo.new(cfg)


## Selectable maps for the lobby: [{id, name}], classic first.
static func list_maps() -> Array:
	var out = []
	for k in MAPS.keys():
		out.append({"id": k, "name": MAPS[k]["name"]})
	return out


## Short Chinese name of a map id ("经典" / "峡谷").
static func display_name(map_id: String) -> String:
	return str(MAPS.get(map_id, MAPS[CLASSIC])["name"])


## Next map id in the selector cycle.
static func next_id(map_id: String) -> String:
	var keys = MAPS.keys()
	var i = keys.find(map_id)
	return keys[(i + 1) % keys.size()]


func half() -> Array:
	var h = cfg["half_size"]
	return [float(h[0]), float(h[1])]


func is_classic() -> bool:
	return id == CLASSIC


func lane_count() -> int:
	return geo.lanes.size()


func _v(p) -> Vector3:
	return Vector3(float(p[0]), 0.0, float(p[1]))


func has_structures() -> bool:
	return cfg.has("structures")


## Throne (祭坛) position of a team.
func throne_pos(team: int) -> Vector3:
	if has_structures():
		return _v(cfg["structures"][str(team)]["throne"])
	var side = -1.0 if team == 0 else 1.0
	return Vector3(side * float(cfg["throne_x"]), 0.0, 0.0)


## The two nexus towers (祭坛卫塔) of a team.
func nexus_positions(team: int) -> Array:
	var out = []
	if has_structures():
		for p in cfg["structures"][str(team)]["nexus_towers"]:
			out.append(_v(p))
		return out
	var side = -1.0 if team == 0 else 1.0
	for p in cfg["nexus_towers"]:
		out.append(Vector3(side * float(p[0]), 0.0, float(p[1])))
	return out


## Lane structure position: key "t1" (outer tower), "t2" (inner tower) or "seal".
func structure_pos(team: int, lane: int, key: String) -> Vector3:
	if has_structures():
		return _v(cfg["structures"][str(team)]["lanes"][lane][key])
	var frac = 0.0
	match key:
		"seal":
			frac = float(cfg["seal_s"])
		"t2":
			frac = float(cfg["tower_s"][1])
		_:
			frac = float(cfg["tower_s"][0])
	return geo.sample(lane, frac if team == 0 else 1.0 - frac)


## Hero spawn / respawn point `index` (0..4) of a team.
func spawn_point(team: int, index: int) -> Vector3:
	if cfg.has("spawn_points"):
		var list = cfg["spawn_points"][str(team)]
		return _v(list[clampi(index, 0, list.size() - 1)])
	var side = -1.0 if team == 0 else 1.0
	return Vector3(side * float(cfg["spawn_x"]), 0.0, (index - 2) * 2.4)


## Fountain centre of a team: explicit when the map defines it, otherwise the base point.
func fountain_pos(team: int) -> Vector3:
	if cfg.has("fountain"):
		return _v(cfg["fountain"][str(team)])
	return spawn_point(team, 2)


func beast_pos() -> Vector3:
	return _v(cfg["beast_pos"])


func boss_pos() -> Vector3:
	return _v(cfg["boss_pos"])


## Jungle camps as [{pos: Vector3, type, side}].
func camps() -> Array:
	var out = []
	for c in cfg["camps"]:
		out.append({"pos": _v(c["pos"]), "type": str(c["type"]), "side": int(c.get("side", -1))})
	return out


## River dictionary {width, points:[[x,z]...], bridge_lanes:[lane idx]} or an empty dictionary (classic keeps its own river).
func river() -> Dictionary:
	var r = cfg.get("river", {})
	return r if r is Dictionary else {}


func scenery() -> Dictionary:
	var s = cfg.get("scenery", {})
	return s if s is Dictionary else {}


## Bush (草丛) list: [{id, shape: "circle"|"poly", pos / r | points}] (see docs/maps.md). Empty when the map has none.
func bushes() -> Array:
	var b = cfg.get("bushes", [])
	return b if b is Array else []


## Obstacle list (movement blockers): [{id, shape: "circle"|"box"|"wall", visual, ...}] (see docs/maps.md).
func obstacles() -> Array:
	var o = cfg.get("obstacles", [])
	return o if o is Array else []


## Terrain tuning: reveal_range, reveal_time, unit_margin, nav_cell (defaults when the key is absent).
func terrain_cfg() -> Dictionary:
	var d = {"reveal_range": 3.5, "reveal_time": 1.5, "unit_margin": 0.45, "nav_cell": 1.5}
	var t = cfg.get("terrain", {})
	if t is Dictionary:
		for k in t.keys():
			d[k] = t[k]
	return d


func river_points() -> Array:
	var out = []
	for p in river().get("points", []):
		out.append(Vector2(float(p[0]), float(p[1])))
	return out


## Distance from world point p (x,z plane) to the river centre line; 1e9 when the map has no explicit river.
func dist_to_river(p: Vector3) -> float:
	var pts = river_points()
	var best = 1e9
	for i in range(pts.size() - 1):
		best = minf(best, _seg_dist(Vector2(p.x, p.z), pts[i], pts[i + 1]))
	return best


## Lane index for a hero role (top / mid / bot / support / jungle).
func lane_for_role(role: String) -> int:
	var idx = {"top": 0, "mid": 1, "bot": 2, "support": 2, "jungle": 1}.get(role, 1)
	return mini(int(idx), lane_count() - 1)


## Minimap aspect (height / width of the world rectangle).
func aspect() -> float:
	var h = half()
	return h[1] / h[0]


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab = b - a
	var t = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return p.distance_to(a + ab * t)
