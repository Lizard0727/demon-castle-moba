class_name Runes
extends RefCounted
## 铭文徽记 (docs/runes.md, assets/data/runes.json). One rune per lane; a hero uses the rune of the lane it is
## assigned in the match (Arena._assign_lanes). A rune has a level (1..level_cap) that scales its `main` stats,
## one effect gem (an ItemPassives passive) and two different stat gems (flat item_bonus stats).
##
## Loadout (what a player brings into a match, MatchConfig player key "runes"):
##   {lane: {"level": int, "effect": gem id, "stats": [gem id, gem id]}}   lanes: top / mid / bot / jungle / support
## Profile storage (ProfileStore data["runes"]): {lane: {"xp": int, "effect": id, "stats": [id, id]}}
## Pure static helpers; no scene dependencies.

const PATH := "res://assets/data/runes.json"
const LANES := ["top", "jungle", "mid", "bot", "support"]

static var _cfg = null


static func reload() -> void:
	_cfg = null


static func config() -> Dictionary:
	if _cfg == null:
		var d = GameData.load_json(PATH)
		_cfg = d if d is Dictionary else {}
	return _cfg


static func level_cap() -> int:
	return int(config().get("level_cap", 40))


static func all() -> Array:
	return config().get("runes", [])


## Rune definition for a lane ({} when unknown).
static func for_lane(lane: String) -> Dictionary:
	for r in all():
		if str(r.get("lane", "")) == lane:
			return r
	return {}


static func by_id(id: String) -> Dictionary:
	for r in all():
		if str(r.get("id", "")) == id:
			return r
	return {}


static func effect_gem(rune: Dictionary, id: String) -> Dictionary:
	for g in rune.get("effects", []):
		if str(g.get("id", "")) == id:
			return g
	return {}


static func stat_gem(rune: Dictionary, id: String) -> Dictionary:
	for g in rune.get("stats", []):
		if str(g.get("id", "")) == id:
			return g
	return {}


# ----------------------------------------------------------------------------- xp / levels

## Xp needed to go from `lvl` to `lvl + 1`.
static func xp_to_next(lvl: int) -> int:
	var x: Dictionary = config().get("xp", {})
	return int(x.get("base", 60)) + int(x.get("per_level", 10)) * lvl


## Total xp needed to reach `lvl` from level 1.
static func xp_for_level(lvl: int) -> int:
	var total := 0
	for l in range(1, clampi(lvl, 1, level_cap())):
		total += xp_to_next(l)
	return total


static func level_for_xp(total: int) -> int:
	var lvl := 1
	var left := total
	while lvl < level_cap():
		var need := xp_to_next(lvl)
		if left < need:
			break
		left -= need
		lvl += 1
	return lvl


## {level, into, need, frac, maxed} for a total xp amount.
static func progress(total: int) -> Dictionary:
	var lvl := level_for_xp(total)
	var into := total - xp_for_level(lvl)
	if lvl >= level_cap():
		return {"level": lvl, "into": 0, "need": 0, "frac": 1.0, "maxed": true}
	var need := xp_to_next(lvl)
	return {"level": lvl, "into": into, "need": need, "frac": float(into) / float(need), "maxed": false}


## Rune xp earned for one match (lane played, win, duration in seconds, reward mode multiplier).
static func match_xp(win: bool, duration: float, mode_mult: float = 1.0) -> int:
	var x: Dictionary = config().get("xp", {})
	var mins := minf(duration / 60.0, float(x.get("cap_minutes", 40)))
	var v := float(x.get("match_base", 40)) + (float(x.get("win_bonus", 30)) if win else 0.0) + mins * float(x.get("per_minute", 3))
	return int(floor(v * mode_mult))


static func essence_xp() -> int:
	return int(config().get("xp", {}).get("essence_xp", 20))


# ----------------------------------------------------------------------------- gems

static func unlocked(gem: Dictionary, lvl: int) -> bool:
	return lvl >= int(gem.get("unlock", 1))


## Makes a gem choice legal for `lane` at `lvl`: a known, unlocked effect gem (else the first one) and two
## different unlocked stat gems (filled with the first unlocked ones). Returns {"effect": id, "stats": [id, id]}.
static func fix_choice(lane: String, lvl: int, effect: String, stats: Array) -> Dictionary:
	var r := for_lane(lane)
	if r.is_empty():
		return {"effect": "", "stats": []}
	var eff := effect
	var eg := effect_gem(r, eff)
	if eg.is_empty() or not unlocked(eg, lvl):
		eff = str(r["effects"][0]["id"])
	var out: Array = []
	for sid in stats:
		var sg := stat_gem(r, str(sid))
		if not sg.is_empty() and unlocked(sg, lvl) and not out.has(str(sid)) and out.size() < 2:
			out.append(str(sid))
	for g in r.get("stats", []):
		if out.size() >= 2:
			break
		if unlocked(g, lvl) and not out.has(str(g["id"])):
			out.append(str(g["id"]))
	return {"effect": eff, "stats": out}


## Random legal loadout for every lane at a given level (bots).
static func random_loadout(lvl: int, rng: RandomNumberGenerator) -> Dictionary:
	var out := {}
	for r in all():
		var lane := str(r["lane"])
		var effs: Array = []
		for g in r.get("effects", []):
			if unlocked(g, lvl):
				effs.append(str(g["id"]))
		var sts: Array = []
		for g in r.get("stats", []):
			if unlocked(g, lvl):
				sts.append(str(g["id"]))
		var pick_e := str(effs[rng.randi_range(0, effs.size() - 1)]) if not effs.is_empty() else ""
		var pick_s: Array = []
		while pick_s.size() < 2 and pick_s.size() < sts.size():
			var s := str(sts[rng.randi_range(0, sts.size() - 1)])
			if not pick_s.has(s):
				pick_s.append(s)
		out[lane] = {"level": lvl, "effect": pick_e, "stats": pick_s}
	return out


## Rune level a bot of AI level `ai_level` brings (runes.json bot_levels).
static func bot_level(ai_level: String) -> int:
	return clampi(int(config().get("bot_levels", {}).get(ai_level, 15)), 1, level_cap())


static func bot_loadout(ai_level: String, rng: RandomNumberGenerator) -> Dictionary:
	return random_loadout(bot_level(ai_level), rng)


# ----------------------------------------------------------------------------- match effect

## What one lane's rune gives in a match: {"rune": id, "level": int, "bonus": {stat: value}, "passive": {} or passive dict,
## "effect": gem id, "stats": [ids]}. `entry` is one lane entry of a loadout. Empty bonus when the lane has no rune / entry.
static func resolve(lane: String, entry: Dictionary) -> Dictionary:
	var r := for_lane(lane)
	if r.is_empty() or entry.is_empty():
		return {"rune": "", "level": 0, "bonus": {}, "passive": {}, "effect": "", "stats": []}
	var lvl := clampi(int(entry.get("level", 1)), 1, level_cap())
	var fixed := fix_choice(lane, lvl, str(entry.get("effect", "")), entry.get("stats", []))
	var bonus := {}
	var frac := float(lvl) / float(level_cap())
	var main: Dictionary = r.get("main", {})
	for k in main.keys():
		bonus[k] = float(bonus.get(k, 0.0)) + float(main[k]) * frac
	for sid in fixed["stats"]:
		var b: Dictionary = stat_gem(r, str(sid)).get("bonus", {})
		for k in b.keys():
			bonus[k] = float(bonus.get(k, 0.0)) + float(b[k])
	var passive := {}
	var eg := effect_gem(r, str(fixed["effect"]))
	if not eg.is_empty() and eg.get("passive", null) is Dictionary:
		passive = (eg["passive"] as Dictionary).duplicate(true)
		passive["id"] = str(eg["id"])
		passive["item"] = "rune:" + str(r["id"])
	return {"rune": str(r["id"]), "level": lvl, "bonus": bonus, "passive": passive, "effect": fixed["effect"], "stats": fixed["stats"]}


## Display text for a stat bonus ("生命 +110", "攻速 +7%").
static func stat_text(k: String, v: float) -> String:
	var names: Dictionary = config().get("stat_names", {})
	var pct: Array = config().get("pct_stats", [])
	var n := str(names.get(k, k))
	if pct.has(k):
		return "%s +%s%%" % [n, _num(v * 100.0)]
	return "%s +%s" % [n, _num(v)]


static func bonus_text(b: Dictionary) -> String:
	var parts: Array = []
	for k in b.keys():
		parts.append(stat_text(str(k), float(b[k])))
	return "，".join(parts)


static func _num(v: float) -> String:
	var r := snappedf(v, 0.01)
	if is_equal_approx(r, round(r)):
		return str(int(round(r)))
	var t := "%.2f" % r
	return t.rstrip("0")
