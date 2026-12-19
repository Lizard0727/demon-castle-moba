extends RefCounted
## AI lane / role data access and assignment (assets/data/ai_roles.json, docs/ai-roles.md).
## Pure static helpers: class -> lane scoring, conflict-free team assignment, tier lookup, bot draft fit.
## Used via `const AiRoles = preload("res://src/ai/ai_roles.gd")` (no class_name on purpose).

const PATH := "res://assets/data/ai_roles.json"
const ALL_ROLES := ["top", "jungle", "mid", "bot", "support"]

static var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var d = GameData.load_json(PATH)
		_cfg = d if d is Dictionary else {}
	return _cfg


static func reload() -> void:
	_cfg = {}


static func section(name: String) -> Dictionary:
	var s = cfg().get(name, {})
	return s if s is Dictionary else {}


static func role_cfg(role: String) -> Dictionary:
	return section("roles").get(role, {})


## Tier (AI level) parameters, falling back to `default` for unknown ids / missing keys.
static func tier(level_id: String) -> Dictionary:
	var tiers = section("tiers")
	var out = (tiers.get("default", {}) as Dictionary).duplicate()
	var own = tiers.get(level_id if level_id != "" else "normal", {})
	if own is Dictionary:
		for k in own.keys():
			out[k] = own[k]
	return out


## Push / siege tier (`push.levels`): the `default` entry overlaid by the entry of the AI level.
static func push_tier(level_id: String) -> Dictionary:
	return level_tier("push", level_id)


## Teamfight tier (`teamfight.levels`): reaction, help radius, mistakes, wipe / convert switches.
static func fight_tier(level_id: String) -> Dictionary:
	return level_tier("teamfight", level_id)


## `<section>.levels` entry of an AI level over the section's `default` entry.
static func level_tier(sec: String, level_id: String) -> Dictionary:
	var lv = section(sec).get("levels", {})
	var out = (lv.get("default", {}) as Dictionary).duplicate()
	var own = lv.get(level_id if level_id != "" else "normal", {})
	if own is Dictionary:
		for k in own.keys():
			out[k] = own[k]
	return out


# ------------------------------------------------------------------ class -> lane

## Fit (0..~2) of a hero (roster dictionary with `role` and `lane`) for a lane.
static func score(hero: Dictionary, lane: String) -> float:
	var a = section("assign")
	var weights: Array = a.get("pos_weights", [1.0, 0.6, 0.4])
	var table: Dictionary = a.get("class_lanes", {})
	var tokens = str(hero.get("role", "")).split("/")
	var s = 0.0
	for i in range(tokens.size()):
		var w = float(weights[mini(i, weights.size() - 1)])
		for cls in table.keys():
			if str(tokens[i]).contains(str(cls)):
				s += w * float((table[cls] as Dictionary).get(lane, 0.0))
	if str(hero.get("lane", "")) == lane:
		s += float(a.get("roster_lane_bonus", 0.9))
	return s


## Best conflict-free role for each hero of `heroes` (Array of roster dictionaries). `taken` = roles already used
## (humans). Returns Array of role ids, same order as `heroes`. Deterministic.
static func assign(heroes: Array, taken: Array = []) -> Array:
	var free = []
	for r in ALL_ROLES:
		if not taken.has(r):
			free.append(r)
	var n = heroes.size()
	var best = {"score": -1e9, "perm": []}
	_search(heroes, free, [], 0.0, n, best)
	var cur: Array = best["perm"]
	# more heroes than free roles (should not happen): pad with the first free role
	while cur.size() < n:
		cur.append(free[0] if not free.is_empty() else "mid")
	return cur


static func _search(heroes, free, perm, sc, n, best):
	var i = perm.size()
	if i >= n or i >= heroes.size() or free.is_empty():
		if sc > float(best["score"]) + 0.0001:
			best["score"] = sc
			best["perm"] = perm.duplicate()
		return
	for r in free:
		var rest = free.duplicate()
		rest.erase(r)
		perm.append(r)
		_search(heroes, rest, perm, sc + score(heroes[i], r), n, best)
		perm.pop_back()


## Roles still open for a team that already has `hero_ids` locked (best assignment of the taken heroes).
static func open_roles(hero_dicts: Array) -> Array:
	var roles = assign(hero_dicts)
	var out = []
	for r in ALL_ROLES:
		if not roles.has(r):
			out.append(r)
	return out


## Draft weight of a candidate hero for a team that holds `team_heroes` (roster dictionaries): high when the hero
## fits one of the lanes the team still lacks.
static func draft_weight(candidate: Dictionary, team_heroes: Array) -> float:
	var a = section("assign")
	var open = open_roles(team_heroes)
	if open.is_empty():
		return 1.0
	var fit = 0.0
	for r in open:
		fit = maxf(fit, score(candidate, r))
	return float(a.get("draft_fit_floor", 0.15)) + pow(minf(fit, 2.0), float(a.get("draft_fit_power", 3.0)))


# ------------------------------------------------------------------ runtime helpers

## Role of a hero unit (survives Unit.revive, which clears `brain`).
static func role_of(u) -> String:
	if u.has_meta("ai_role"):
		return str(u.get_meta("ai_role"))
	return str(u.brain.get("role", "mid"))


static func is_fixed(u) -> bool:
	return u.is_player or u.remote_human


## Re-assigns the AI heroes of `team` to the best conflict-free roles (humans keep theirs) and moves them to the
## spawn slot of the new role. Called once per team by TeamBrain at the first AI tick.
static func apply_team(arena, team: int) -> void:
	var fixed_roles = []
	var free_units = []
	for h in arena.heroes:
		if h.team != team:
			continue
		if is_fixed(h):
			fixed_roles.append(str(h.brain.get("role", "mid")))
			h.set_meta("ai_role", str(h.brain.get("role", "mid")))
		else:
			free_units.append(h)
	var datas = []
	for h in free_units:
		datas.append(h.hero_data)
	var roles = assign(datas, fixed_roles)
	var idx = {"top": 0, "jungle": 1, "mid": 2, "bot": 3, "support": 4}
	for i in range(free_units.size()):
		var h = free_units[i]
		var r = str(roles[i])
		h.brain["role"] = r
		h.set_meta("ai_role", r)
		h.lane = arena.map.lane_for_role(r)
		h.set_meta("spawn_index", idx[r])
		if arena.elapsed < 5.0:
			h.position = arena.spawn_point(team, idx[r])
		if arena.has_method("apply_rune"):
			arena.apply_rune(h)   # 铭文徽记 follow the lane (src/meta/runes.gd)


# ------------------------------------------------------------------ fight strength

static func _is_cc(sk: Dictionary) -> bool:
	var fx: Dictionary = sk.get("fx", {})
	for k in ["stun", "root", "taunt", "fear", "silence", "slow"]:
		var v = fx.get(k, null)
		if v is Dictionary or (v is bool and v) or ((v is float or v is int) and float(v) > 0.0):
			return true
	return false


## Fight strength of a hero: hp share x (level + item growth) x ult / cc ready bonuses (0 when dead). `teamfight.power` in the json.
static func power(h) -> float:
	if h.dead:
		return 0.0
	var c: Dictionary = section("teamfight").get("power", {})
	var p = (h.hp / h.max_hp) * (1.0 + float(c.get("level", 0.1)) * float(h.level - 1) + float(c.get("items", 0.05)) * float(h.items.size()))
	if h.skills.size() > 3 and Skills.can_cast(h, 3):
		p *= 1.0 + float(c.get("ult", 0.25))
	var cc = 0
	for i in range(h.skills.size()):
		if Skills.can_cast(h, i) and _is_cc(Skills.normalize(h.skills[i]["data"])):
			cc += 1
	p *= 1.0 + float(c.get("cc", 0.12)) * float(mini(cc, 2))
	if h.stun_left > 0.3:
		p *= float(c.get("stunned", 0.5))
	return p
