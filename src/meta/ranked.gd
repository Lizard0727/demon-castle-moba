class_name Ranked
extends RefCounted
## Ranked mode (排位赛) pure logic: tiers / divisions / stars, win-loss-streak rules, protection, promotion and demotion,
## top-tier points ladder, seasons (soft reset + rewards), first-reach rewards, entry gate, AI strength by tier,
## ban / pick draft plan and AI ban / pick choices. No scene dependencies; every number lives in
## assets/data/ranked_config.json (see docs/ranked.md). Persistence is ProfileStore's job (`data["ranked"]`).
##
## A rank position is {tier, div, stars, points}: `div` counts up from 0 (= lowest division, shown IV) to
## divisions-1 (shown I). The ladder tier (深渊之主) ignores div / stars and uses `points`.

const CONFIG_PATH := "res://assets/data/ranked_config.json"

static var _config = null
## Tests may assign a full config here; empty = use the file.
static var override: Dictionary = {}


## ranked_config.json as a Dictionary.
static func cfg() -> Dictionary:
	if not override.is_empty():
		return override
	if _config == null:
		var d = GameData.load_json(CONFIG_PATH)
		_config = d if d is Dictionary else {}
	return _config


## Drops cached config and any override (tests / hot reload).
static func reload() -> void:
	_config = null
	override = {}


# ----------------------------------------------------------------------------- tiers

static func tiers() -> Array:
	return cfg().get("tiers", [])


static func tier_count() -> int:
	return tiers().size()


static func top_tier() -> int:
	return maxi(tier_count() - 1, 0)


static func tier_def(t: int) -> Dictionary:
	var arr = tiers()
	if arr.is_empty():
		return {}
	return arr[clampi(t, 0, arr.size() - 1)]


static func is_ladder(t: int) -> bool:
	return bool(tier_def(t).get("ladder", false))


static func div_count(t: int) -> int:
	return 1 if is_ladder(t) else maxi(int(tier_def(t).get("divisions", 4)), 1)


static func stars_cap(t: int) -> int:
	return 0 if is_ladder(t) else maxi(int(tier_def(t).get("stars", 3)), 1)


static func tier_name(t: int) -> String:
	return str(tier_def(t).get("name", "?"))


static func tier_id(t: int) -> String:
	return str(tier_def(t).get("id", "t%d" % t))


static func tier_color(t: int) -> Color:
	return Color.from_string(str(tier_def(t).get("color", "#cccccc")), Color(0.8, 0.8, 0.8))


static func tier_glyph(t: int) -> String:
	return str(tier_def(t).get("glyph", ""))


static func roman(n: int) -> String:
	return ["", "I", "II", "III", "IV", "V", "VI"][clampi(n, 0, 6)]


## Division numeral shown to the player (lowest division of a 4-division tier = IV). Empty for the ladder tier.
static func division_label(t: int, d: int) -> String:
	if is_ladder(t):
		return ""
	return roman(div_count(t) - clampi(d, 0, div_count(t) - 1))


## "提灯守夜人 III" / "深渊之主".
static func rank_title(s: Dictionary) -> String:
	var t = int(s.get("tier", 0))
	var lab = division_label(t, int(s.get("div", 0)))
	return tier_name(t) + ((" " + lab) if lab != "" else "")


## "★★☆" for star tiers, "128 点" for the ladder.
static func stars_text(s: Dictionary) -> String:
	var t = int(s.get("tier", 0))
	if is_ladder(t):
		return "%d 点" % int(s.get("points", 0))
	var cap = stars_cap(t)
	var n = clampi(int(s.get("stars", 0)), 0, cap)
	return "★".repeat(n) + "☆".repeat(cap - n)


## Flattened division index (0 = lowest division of the lowest tier).
static func flat(t: int, d: int) -> int:
	var n = 0
	for i in range(clampi(t, 0, top_tier())):
		n += div_count(i)
	return n + clampi(d, 0, div_count(t) - 1)


## Inverse of `flat`: {tier, div}.
static func from_flat(i: int) -> Dictionary:
	var left = maxi(i, 0)
	for t in range(tier_count()):
		var n = div_count(t)
		if left < n:
			return {"tier": t, "div": left}
		left -= n
	return {"tier": top_tier(), "div": 0}


## Position dictionary {tier, div, stars, points} of a state.
static func pos(s: Dictionary) -> Dictionary:
	return {"tier": int(s.get("tier", 0)), "div": int(s.get("div", 0)), "stars": int(s.get("stars", 0)), "points": int(s.get("points", 0))}


## Pseudo leaderboard placement for ladder points (smaller = better).
static func ladder_rank(points: int) -> int:
	var t = cfg().get("top", {})
	var size = float(t.get("ladder_size", 2000))
	var scale = maxf(float(t.get("ladder_scale", 160)), 1.0)
	return maxi(1, int(round(size * exp(-float(maxi(points, 0)) / scale))))


## Total stars needed to climb from the very bottom to the top tier (for docs / sanity checks).
static func total_stars_to_top() -> int:
	var n = 0
	for t in range(top_tier()):
		n += div_count(t) * stars_cap(t)
	return n


# ----------------------------------------------------------------------------- state

## Fresh ranked state for `season_id`.
static func default_state(season_id: int = 1) -> Dictionary:
	return {
		"season": season_id, "tier": 0, "div": 0, "stars": 0, "points": 0,
		"win_streak": 0, "loss_streak": 0, "best_tier": 0, "best_ever": 0,
		"games": 0, "wins": 0,
		"shields": int(cfg().get("shields", {}).get("start", 0)), "shield_armed": false,
		"demote_guard": 0, "fresh": false,
		"reached": [tier_id(0)], "pending_season": {},
	}


## Fills missing keys with defaults, fixes types and clamps values (old / hand-edited saves).
static func migrate(raw) -> Dictionary:
	var base = default_state(int(raw.get("season", 1)) if raw is Dictionary else 1)
	if not (raw is Dictionary):
		return base
	for k in base.keys():
		if raw.has(k):
			var a = raw[k]
			var b = base[k]
			var num = [TYPE_INT, TYPE_FLOAT]
			if typeof(a) == typeof(b) or (typeof(a) in num and typeof(b) in num):
				base[k] = a
	for k in ["season", "tier", "div", "stars", "points", "win_streak", "loss_streak", "best_tier", "best_ever", "games", "wins", "shields", "demote_guard"]:
		base[k] = int(base[k])
	base["tier"] = clampi(int(base["tier"]), 0, top_tier())
	base["div"] = clampi(int(base["div"]), 0, div_count(int(base["tier"])) - 1)
	base["stars"] = clampi(int(base["stars"]), 0, stars_cap(int(base["tier"])))
	base["points"] = maxi(int(base["points"]), 0)
	base["best_tier"] = clampi(maxi(int(base["best_tier"]), int(base["tier"])), 0, top_tier())
	base["best_ever"] = clampi(maxi(int(base["best_ever"]), int(base["best_tier"])), 0, top_tier())
	base["shields"] = clampi(int(base["shields"]), 0, int(cfg().get("shields", {}).get("max", 5)))
	return base


# ----------------------------------------------------------------------------- entry gate

## {ok, kind, owned, need, level, need_level, message, hint} for the entry requirements: account Lv.`entry.min_level`
## (检讨会改革 P24, checked first) and "own at least N heroes". `kind` = "" (open) / "level" / "heroes".
## `account_level` defaults to a high value so callers that only know the hero count keep the old behaviour.
static func gate(owned_count: int, account_level: int = 999) -> Dictionary:
	var e = cfg().get("entry", {})
	var need = int(e.get("min_owned", 4))
	var need_lv = int(e.get("min_level", 1))
	var out = {"ok": true, "kind": "", "owned": owned_count, "need": need, "level": account_level, "need_level": need_lv,
		"message": "", "hint": ""}
	if account_level < need_lv:
		out["ok"] = false
		out["kind"] = "level"
		out["message"] = str(e.get("level_message", "排位赛 Lv.%d 开放")).replace("{lv}", str(need_lv))
		out["hint"] = str(e.get("level_hint", "")).replace("{lv}", str(need_lv)).replace("{now}", str(account_level))
	elif owned_count < need:
		out["ok"] = false
		out["kind"] = "heroes"
		out["message"] = str(e.get("message", "需要拥有至少 %d 位英雄才能进入排位赛" % need))
		out["hint"] = "%s（当前拥有 %d / %d 位）" % [str(e.get("hint", "")), owned_count, need]
	return out


static func can_enter(owned_count: int) -> bool:
	return bool(gate(owned_count)["ok"])


# ----------------------------------------------------------------------------- result application

## Pulls {win, mvp, svp} for the human player out of a normalised MatchResult. `svp` = best player of the losing team
## (result["svp_slot"], else the best score on the team) with at least best_loser.min_score.
static func outcome_from_result(result: Dictionary) -> Dictionary:
	var me = ProfileStore.player_entry(result)
	var slot = int(me.get("slot", result.get("player_slot", 0)))
	var team = int(me.get("team", result.get("player_team", 0)))
	var win = int(result.get("winner", -1)) == team
	var mvp = win and int(result.get("mvp_slot", -2)) == slot
	var svp = false
	if not win:
		var min_score = float(cfg().get("stars", {}).get("best_loser", {}).get("min_score", 6.0))
		var best_slot = int(result.get("svp_slot", -1))
		if best_slot < 0:
			var best = -1.0
			for p in result.get("players", []):
				if int(p.get("team", -1)) == team and float(p.get("score", 0.0)) > best:
					best = float(p.get("score", 0.0))
					best_slot = int(p.get("slot", -1))
		svp = best_slot == slot and float(me.get("score", 0.0)) >= min_score
	return {"win": win, "mvp": mvp, "svp": svp}


## Applies one finished ranked match. `outcome` = {win, mvp, svp}. Pure: returns {state: new state, change: summary}.
## change = {win, from, to, stars_delta, points_delta, promoted, tier_up, demoted, tier_down, protected ("" | low_tier |
## best_loser | first_loss | shield | tier_floor | demote_guard), shield_used, streak_bonus, mvp_bonus, first_reach [tier idx],
## rewards {gold, essence, xp, shields}, win_streak, loss_streak, notes [String]}.
static func apply_result(state: Dictionary, outcome: Dictionary) -> Dictionary:
	var s: Dictionary = migrate(state)
	var win = bool(outcome.get("win", false))
	var ch = {"win": win, "from": pos(s), "stars_delta": 0, "points_delta": 0, "promoted": false, "tier_up": false,
		"demoted": false, "tier_down": false, "protected": "", "shield_used": false, "streak_bonus": false,
		"mvp_bonus": false, "first_reach": [], "rewards": {"gold": 0, "essence": 0, "xp": 0, "shields": 0}, "notes": []}
	s["games"] = int(s["games"]) + 1
	if win:
		s["wins"] = int(s["wins"]) + 1
		s["win_streak"] = int(s["win_streak"]) + 1
		s["loss_streak"] = 0
		_apply_win(s, ch, bool(outcome.get("mvp", false)))
	else:
		s["loss_streak"] = int(s["loss_streak"]) + 1
		s["win_streak"] = 0
		_apply_loss(s, ch, bool(outcome.get("svp", false)))
	s["shield_armed"] = false
	var t = int(s["tier"])
	s["best_tier"] = maxi(int(s["best_tier"]), t)
	s["best_ever"] = maxi(int(s["best_ever"]), t)
	if not (tier_id(t) in s["reached"]):
		(s["reached"] as Array).append(tier_id(t))
		ch["first_reach"].append(t)
		var fr: Dictionary = _table(cfg().get("first_reach", []), t)
		for k in ["gold", "essence", "xp", "shields"]:
			ch["rewards"][k] = int(ch["rewards"][k]) + int(fr.get(k, 0))
		s["shields"] = mini(int(s["shields"]) + int(fr.get("shields", 0)), int(cfg().get("shields", {}).get("max", 5)))
		ch["notes"].append("首次到达「%s」" % tier_name(t))
	ch["to"] = pos(s)
	ch["win_streak"] = int(s["win_streak"])
	ch["loss_streak"] = int(s["loss_streak"])
	ch["tier_before"] = int(ch["from"]["tier"])
	return {"state": s, "change": ch}


static func _table(arr: Array, i: int) -> Dictionary:
	if arr.is_empty():
		return {}
	var v = arr[clampi(i, 0, arr.size() - 1)]
	return v if v is Dictionary else {}


static func _streak_applies(s: Dictionary, t: int) -> bool:
	var sc = cfg().get("stars", {}).get("streak", {})
	return int(s["win_streak"]) >= int(sc.get("min_wins", 3)) and t >= int(sc.get("from_tier", 0))


static func _apply_win(s: Dictionary, ch: Dictionary, mvp: bool) -> void:
	var c = cfg()
	var t = int(s["tier"])
	if is_ladder(t):
		var tc = c.get("top", {})
		var pts = int(tc.get("win", 25))
		if _streak_applies(s, t):
			pts += int(tc.get("streak_extra", 0))
			ch["streak_bonus"] = true
		if mvp:
			pts += int(tc.get("win_mvp", 0))
			ch["mvp_bonus"] = true
		s["points"] = int(s["points"]) + pts
		ch["points_delta"] = pts
		return
	var sc = c.get("stars", {})
	var gain = int(sc.get("win", 1))
	if _streak_applies(s, t):
		gain += int(sc.get("streak", {}).get("extra", 1))
		ch["streak_bonus"] = true
	var mc = sc.get("win_mvp", {})
	if mvp and t <= int(mc.get("max_tier", 99)):
		gain += int(mc.get("bonus", 1))
		ch["mvp_bonus"] = true
	gain = mini(gain, int(sc.get("max_gain", 3)))
	ch["stars_delta"] = gain
	s["stars"] = int(s["stars"]) + gain
	var guard = int(sc.get("demotion_guard_games", 1))
	while int(s["stars"]) > stars_cap(int(s["tier"])):
		var over = int(s["stars"]) - stars_cap(int(s["tier"]))
		if not bool(sc.get("promotion_carry", true)):
			over = 1
		if int(s["div"]) < div_count(int(s["tier"])) - 1:
			s["div"] = int(s["div"]) + 1
			s["stars"] = over
			ch["promoted"] = true
		elif int(s["tier"]) < top_tier():
			s["tier"] = int(s["tier"]) + 1
			s["div"] = 0
			s["stars"] = over
			ch["promoted"] = true
			ch["tier_up"] = true
			s["demote_guard"] = guard
			if is_ladder(int(s["tier"])):
				s["stars"] = 0
				s["points"] = 0
				s["fresh"] = true
				break
		else:
			s["stars"] = stars_cap(int(s["tier"]))
			break
		s["fresh"] = true


static func _apply_loss(s: Dictionary, ch: Dictionary, svp: bool) -> void:
	var c = cfg()
	var sc = c.get("stars", {})
	var t = int(s["tier"])
	var ladder = is_ladder(t)
	var loss_pts = int(c.get("top", {}).get("loss", 20))
	# 1. free protections (never wasted resources first)
	if bool(tier_def(t).get("protect", false)):
		ch["protected"] = "low_tier"
		return
	var bl = sc.get("best_loser", {})
	if svp and bool(bl.get("saves_star", true)) and t >= int(bl.get("from_tier", 0)):
		if ladder:
			loss_pts = int(c.get("top", {}).get("best_loser_loss", loss_pts / 2))
			ch["notes"].append("败方最佳：扣分减半")
		else:
			ch["protected"] = "best_loser"
			return
	if bool(sc.get("first_loss_free", true)) and bool(s["fresh"]):
		s["fresh"] = false
		ch["protected"] = "first_loss"
		return
	# 2. saved shield (armed before the match)
	if bool(s["shield_armed"]) and int(s["shields"]) > 0:
		s["shields"] = int(s["shields"]) - 1
		ch["protected"] = "shield"
		ch["shield_used"] = true
		return
	# 3. the loss itself
	if ladder:
		if int(s["points"]) > 0:
			var before = int(s["points"])
			s["points"] = maxi(0, before - loss_pts)
			ch["points_delta"] = int(s["points"]) - before
			return
		if int(s["demote_guard"]) > 0:
			s["demote_guard"] = int(s["demote_guard"]) - 1
			ch["protected"] = "demote_guard"
			return
		s["tier"] = t - 1
		s["div"] = div_count(t - 1) - 1
		s["stars"] = maxi(stars_cap(t - 1) - int(c.get("top", {}).get("demote_stars_below_cap", 1)), 0)
		s["points"] = 0
		ch["demoted"] = true
		ch["tier_down"] = true
		return
	var loss = int(sc.get("loss", 1))
	if int(s["stars"]) >= loss:
		s["stars"] = int(s["stars"]) - loss
		ch["stars_delta"] = -loss
		return
	# at 0 stars: demotion rules
	var tdef = tier_def(t)
	if int(s["div"]) == 0 and (bool(tdef.get("floor", false)) or t == 0):
		ch["protected"] = "tier_floor"
		return
	if int(s["demote_guard"]) > 0:
		s["demote_guard"] = int(s["demote_guard"]) - 1
		ch["protected"] = "demote_guard"
		return
	var below = int(sc.get("demote_stars_below_cap", 1))
	if int(s["div"]) > 0:
		s["div"] = int(s["div"]) - 1
	else:
		s["tier"] = t - 1
		s["div"] = div_count(t - 1) - 1
		ch["tier_down"] = true
	s["stars"] = maxi(stars_cap(int(s["tier"])) - below, 0)
	s["fresh"] = false
	ch["demoted"] = true


## Arms / disarms the 保星 shield for the next ranked match (needs a shield in stock to arm).
static func set_shield_armed(state: Dictionary, on: bool) -> Dictionary:
	var s = state.duplicate(true)
	s["shield_armed"] = on and int(s.get("shields", 0)) > 0
	return s


# ----------------------------------------------------------------------------- seasons

static func _date_unix(text: String) -> int:
	var parts = text.split("-")
	if parts.size() < 3:
		return 0
	return int(Time.get_unix_time_from_datetime_dict({"year": int(parts[0]), "month": int(parts[1]), "day": int(parts[2]), "hour": 0, "minute": 0, "second": 0}))


## Season containing unix time `now` (-1 = system time): {id, name, start, end, days_left}.
static func season_at(now: int = -1) -> Dictionary:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var sc = cfg().get("season", {})
	var start = _date_unix(str(sc.get("start", "2026-01-01")))
	var span = maxi(int(sc.get("days", 90)), 1) * 86400
	var idx = maxi(0, int(floor(float(now - start) / float(span))))
	var id = int(sc.get("id_base", 1)) + idx
	return {"id": id, "name": season_name(id), "start": start + idx * span, "end": start + (idx + 1) * span,
		"days_left": maxi(0, int(ceil(float(start + (idx + 1) * span - now) / 86400.0)))}


static func season_name(id: int) -> String:
	var names: Array = cfg().get("season", {}).get("names", [])
	var base = int(cfg().get("season", {}).get("id_base", 1))
	var label = "第%d赛季" % id
	if not names.is_empty():
		label += "·" + str(names[posmod(id - base, names.size())])
	return label


## Soft reset at a season boundary: drops `divisions` divisions (or one tier), clears stars / points / streaks.
static func soft_reset(state: Dictionary, new_season: int) -> Dictionary:
	var s: Dictionary = migrate(state)
	var sr = cfg().get("soft_reset", {})
	var g = flat(int(s["tier"]), int(s["div"]))
	var ng = g
	if str(sr.get("mode", "divisions")) == "tier":
		var t = maxi(int(s["tier"]) - int(sr.get("tiers", 1)), 0)
		ng = flat(t, mini(int(s["div"]), div_count(t) - 1))
		if is_ladder(int(s["tier"])):
			ng = flat(t, div_count(t) - 1)
	else:
		ng = maxi(g - int(sr.get("divisions", 2)), 0)
	var p = from_flat(ng)
	s["season"] = new_season
	s["tier"] = int(p["tier"])
	s["div"] = int(p["div"])
	s["stars"] = mini(int(s["stars"]), stars_cap(int(s["tier"]))) if bool(sr.get("keep_stars", false)) and ng != g else 0
	s["points"] = 0
	s["win_streak"] = 0
	s["loss_streak"] = 0
	s["best_tier"] = int(s["tier"])
	s["games"] = 0
	s["wins"] = 0
	s["fresh"] = false
	s["demote_guard"] = 0
	s["shield_armed"] = false
	return s


## Season-end reward for the best tier of the finished season: {gold, essence, shields}.
static func season_reward(best_tier: int) -> Dictionary:
	var r = _table(cfg().get("season_end", []), best_tier)
	return {"gold": int(r.get("gold", 0)), "essence": int(r.get("essence", 0)), "shields": int(r.get("shields", 0))}


## Moves a state into `season_id` when it is behind. Returns {state, summary}; summary is empty when nothing changed:
## {from_season, to_season, season_name, best_tier, from, to, rewards {gold, essence, shields}}.
static func sync_season(state: Dictionary, season_id: int) -> Dictionary:
	var s: Dictionary = migrate(state)
	if int(s["season"]) >= season_id:
		return {"state": s, "summary": {}}
	var old = int(s["season"])
	var from = pos(s)
	var best = int(s["best_tier"])
	var rw = season_reward(best)
	var ns = soft_reset(s, season_id)
	ns["shields"] = mini(int(ns["shields"]) + int(rw["shields"]) + int(cfg().get("soft_reset", {}).get("shields", 0)), int(cfg().get("shields", {}).get("max", 5)))
	var summary = {"from_season": old, "to_season": season_id, "season_name": season_name(old), "best_tier": best,
		"from": from, "to": pos(ns), "rewards": rw}
	return {"state": ns, "summary": summary}


# ----------------------------------------------------------------------------- tier scaling

static func _arr_at(key_path: Array, t: int, default) :
	var node = cfg()
	for k in key_path:
		if not (node is Dictionary) or not node.has(k):
			return default
		node = node[k]
	if node is Array and not node.is_empty():
		return node[clampi(t, 0, node.size() - 1)]
	return default


## Reward multiplier (gold / xp / essence / mastery) of ranked matches at `tier`.
static func reward_mult(t: int) -> float:
	return float(_arr_at(["reward_mult"], t, 1.0))


## Bans per team at `tier` (0 = no ban phase).
static func ban_count(t: int) -> int:
	return int(_arr_at(["bans", "per_team"], t, 0))


## How many of the player team's bans the human makes (the rest go to AI teammates).
static func player_ban_count(t: int) -> int:
	return mini(int(_arr_at(["bans", "player_share"], t, 0)), ban_count(t))


static func ban_smart(t: int) -> float:
	return float(_arr_at(["bans", "smart"], t, 0.0))


## Level-id -> weight table for AI opponents at `tier`; a loss streak moves it down `tier_drop` tiers.
static func ai_weights(t: int, loss_streak: int = 0) -> Dictionary:
	var relief = cfg().get("ai", {}).get("loss_streak_relief", {})
	var eff = t
	if loss_streak >= int(relief.get("after", 99)):
		eff = maxi(t - int(relief.get("tier_drop", 1)), 0)
	var w = _arr_at(["ai", "by_tier"], eff, {})
	return w if w is Dictionary else {}


static func level_power(id: String) -> float:
	return float(cfg().get("ai", {}).get("level_power", {}).get(id, 3.0))


static func _weighted(w: Dictionary, rng: RandomNumberGenerator) -> String:
	var total = 0.0
	for k in w.keys():
		total += float(w[k])
	if total <= 0.0:
		return "normal"
	var r = rng.randf() * total
	var last = ""
	for k in w.keys():
		last = str(k)
		r -= float(w[k])
		if r <= 0.0:
			return last
	return last


## AI levels for the 9 bots of a lobby: {slot: level_id}. The human is slot `player_slot` on team 0. Levels are drawn from the
## tier's weight table and dealt out so both teams end up with close total strength (the human counts as the tier average).
static func ai_levels_for(t: int, rng: RandomNumberGenerator, loss_streak: int = 0, team_size: int = 5, player_slot: int = 0) -> Dictionary:
	var w = ai_weights(t, loss_streak)
	var drawn = []
	for _i in range(team_size * 2 - 1):
		drawn.append(_weighted(w, rng))
	var mean = 0.0
	var total = 0.0
	for k in w.keys():
		mean += level_power(str(k)) * float(w[k])
		total += float(w[k])
	mean = mean / total if total > 0.0 else 3.0
	drawn.sort_custom(func(a, b): return level_power(a) > level_power(b))
	var sums = [mean, 0.0]
	var left = [team_size - 1, team_size]
	var teams = [[], []]
	for lv in drawn:
		var tm = 0 if (sums[0] <= sums[1] and left[0] > 0) or left[1] <= 0 else 1
		teams[tm].append(lv)
		sums[tm] += level_power(lv)
		left[tm] -= 1
	for tm in range(2):
		for i in range(teams[tm].size() - 1, 0, -1):
			var j = rng.randi() % (i + 1)
			var tmp = teams[tm][i]
			teams[tm][i] = teams[tm][j]
			teams[tm][j] = tmp
	var out = {}
	var ia = 0
	var ib = 0
	for slot in range(team_size * 2):
		if slot == player_slot:
			continue
		if slot / team_size == 0:
			out[slot] = teams[0][ia]
			ia += 1
		else:
			out[slot] = teams[1][ib]
			ib += 1
	return out


## Average level power of a lobby's bots on one team (for tests / UI).
static func team_power(levels: Dictionary, team: int, team_size: int = 5) -> float:
	var n = 0.0
	for slot in levels.keys():
		if int(slot) / team_size == team:
			n += level_power(str(levels[slot]))
	return n


# ----------------------------------------------------------------------------- draft plan

## Ban + pick sequence. `players` = lobby players (slot, team). Returns {first_team, bans_per_team, turns: [{kind, team, slot,
## player}]}. Bans alternate (first team first); the human makes `player_ban_count` of the own team's bans, AI teammates the rest.
## Picks follow `draft.pick_pattern` (default 1-2-2-2-2-1 snake) with each team's order shuffled by the seed.
static func draft_plan(t: int, seed_value: int, players: Array, player_slot: int = 0) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var dc = cfg().get("draft", {})
	var first = rng.randi() % 2 if bool(dc.get("first_team_random", true)) else 0
	var team_slots = [[], []]
	for p in players:
		team_slots[int(p["team"])].append(int(p["slot"]))
	var my_team = 0
	for p in players:
		if int(p["slot"]) == player_slot:
			my_team = int(p["team"])
	var turns = []
	var n = ban_count(t)
	var bots = [[], []]
	for tm in range(2):
		for sl in team_slots[tm]:
			if sl != player_slot:
				bots[tm].append(sl)
	var counters = [0, 0]
	var human_bans = player_ban_count(t)
	for _i in range(n):
		for k in range(2):
			var tm = first if k == 0 else 1 - first
			var idx = counters[tm]
			counters[tm] += 1
			var slot = -1
			if tm == my_team and idx < human_bans:
				slot = player_slot
			elif not bots[tm].is_empty():
				slot = bots[tm][idx % bots[tm].size()]
			turns.append({"kind": "ban", "team": tm, "slot": slot, "player": slot == player_slot})
	var orders = [team_slots[0].duplicate(), team_slots[1].duplicate()]
	for tm in range(2):
		var o: Array = orders[tm]
		for i in range(o.size() - 1, 0, -1):
			var j = rng.randi() % (i + 1)
			var tmp = o[i]
			o[i] = o[j]
			o[j] = tmp
	var cur = first
	var used = [0, 0]
	for cnt in dc.get("pick_pattern", [1, 2, 2, 2, 2, 1]):
		for _k in range(int(cnt)):
			if used[cur] >= orders[cur].size():
				continue
			var slot2 = int(orders[cur][used[cur]])
			used[cur] += 1
			turns.append({"kind": "pick", "team": cur, "slot": slot2, "player": slot2 == player_slot})
		cur = 1 - cur
	# any left-over seats (odd patterns)
	for tm in range(2):
		while used[tm] < orders[tm].size():
			var slot3 = int(orders[tm][used[tm]])
			used[tm] += 1
			turns.append({"kind": "pick", "team": tm, "slot": slot3, "player": slot3 == player_slot})
	return {"first_team": first, "bans_per_team": n, "turns": turns}


# ----------------------------------------------------------------------------- heroes: power / counters / lanes

static func role_cat(id: String) -> String:
	return MetaData.role_category(MetaData.hero(id))


static func hero_lane(id: String) -> String:
	return str(MetaData.hero(id).get("lane", ""))


## 0..1 strength estimate plus per-hero bonus (config `power`). When `power.winrate` lists the hero (measured win rate from
## the latest balance sims, 0..1), that drives it: `winrate_mid` + `winrate_scale` * (wr - 0.5); otherwise the roster
## hp / atk formula (heroes added after the last sim).
static func hero_power(id: String) -> float:
	var h = MetaData.hero(id)
	if h.is_empty():
		return 0.0
	var pc0 = cfg().get("power", {})
	var wr_table = pc0.get("winrate", {})
	if wr_table.has(id):
		var wv = float(pc0.get("winrate_mid", 0.75)) + float(pc0.get("winrate_scale", 2.0)) * (float(wr_table[id]) - 0.5)
		wv += float(pc0.get("bonus", {}).get(id, 0.0))
		return clampf(wv, 0.0, 1.5)
	var max_hp = 1.0
	var max_atk = 1.0
	for x in MetaData.heroes():
		max_hp = maxf(max_hp, float(x.get("hp", 1)))
		max_atk = maxf(max_atk, float(x.get("atk", 1)))
	var pc = cfg().get("power", {})
	var v = float(pc.get("hp", 0.5)) * float(h.get("hp", 0)) / max_hp + float(pc.get("atk", 0.5)) * float(h.get("atk", 0)) / max_atk
	v += float(pc.get("bonus", {}).get(id, 0.0))
	return clampf(v, 0.0, 1.5)


## +1 when `id`'s role counters `vs`'s role, -0.5 when it is countered, else 0.
static func counter_score(id: String, vs: String) -> float:
	var table = cfg().get("role_counters", {})
	var a = role_cat(id)
	var b = role_cat(vs)
	if (table.get(a, []) as Array).has(b):
		return 1.0
	if (table.get(b, []) as Array).has(a):
		return -0.5
	return 0.0


## {hero_id: 0..1} pick frequency over a match history (profile.history()).
static func popularity_from_history(history: Array) -> Dictionary:
	var counts = {}
	var top = 0
	for e in history:
		for p in (e.get("result", {}) as Dictionary).get("players", []):
			var h = str(p.get("hero", ""))
			if h == "":
				continue
			counts[h] = int(counts.get(h, 0)) + 1
			top = maxi(top, int(counts[h]))
	var out = {}
	for h in counts.keys():
		out[h] = float(counts[h]) / float(maxi(top, 1))
	return out


# ----------------------------------------------------------------------------- bans

## Error text for a ban the human wants to make ("" = valid). `owned` = heroes the human may pick.
static func ban_error(hero_id: String, banned: Array, owned: Array) -> String:
	if MetaData.hero(hero_id).is_empty():
		return "未知英雄"
	if banned.has(hero_id):
		return "该英雄已被禁用"
	if owned.has(hero_id):
		var left = 0
		for o in owned:
			if o != hero_id and not banned.has(o):
				left += 1
		if left < int(cfg().get("bans", {}).get("player_pool_min", 1)):
			return "至少要保留一位自己可用的英雄"
	return ""


## Shared hero pool (data switch `draft.shared_hero_pool`): a hero picked by either side cannot be picked by the other.
static func shared_pool() -> bool:
	return bool(cfg().get("draft", {}).get("shared_hero_pool", true))


## Error text for a pick ("" = valid). `owned` empty = no ownership check (AI). `enemy_picked` only matters when the pool
## is shared (`shared_pool()`; callers pass [] for casual / practice modes, where mirror picks stay legal).
static func pick_error(hero_id: String, banned: Array, team_picked: Array, owned: Array = [], enemy_picked: Array = []) -> String:
	if MetaData.hero(hero_id).is_empty():
		return "未知英雄"
	if banned.has(hero_id):
		return "该英雄已被禁用"
	if team_picked.has(hero_id):
		return "该英雄已被我方选择"
	if enemy_picked.has(hero_id):
		return "该英雄已被敌方选择"
	if not owned.is_empty() and not owned.has(hero_id):
		return "尚未拥有该英雄"
	return ""


## Heroes the human could still pick: owned minus bans minus teammates' picks.
static func player_pool(owned: Array, banned: Array, team_picked: Array, enemy_picked: Array = []) -> Array:
	var out = []
	for id in owned:
		if not banned.has(id) and not team_picked.has(id) and not enemy_picked.has(id):
			out.append(id)
	return out


## Ranked candidates for an AI ban, best first: [{id, score, why}]. ctx = {banned, tier, side ("enemy" bans the player's
## strengths, "ally" bans counters to the player's likely pick), owned (human's heroes), mastery {id: xp},
## popularity {id: 0..1}, likely [ids the human is likely to play], rng}. The human's pool is never reduced below
## `bans.protect_pool_min`.
static func ban_ranking(ctx: Dictionary) -> Array:
	var bc = cfg().get("bans", {})
	var w = bc.get("weights", {})
	var banned: Array = ctx.get("banned", [])
	var owned: Array = ctx.get("owned", [])
	var mastery: Dictionary = ctx.get("mastery", {})
	var pop: Dictionary = ctx.get("popularity", {})
	var likely: Array = ctx.get("likely", [])
	var rng: RandomNumberGenerator = ctx.get("rng", null)
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var ally = str(ctx.get("side", "enemy")) == "ally"
	var smart = ban_smart(int(ctx.get("tier", 0)))
	var max_m = 1.0
	for k in mastery.keys():
		max_m = maxf(max_m, float(mastery[k]))
	var pool_left = 0
	for o in owned:
		if not banned.has(o):
			pool_left += 1
	var out = []
	for id in MetaData.hero_ids():
		if banned.has(id):
			continue
		var mine = owned.has(id)
		if mine and ally and (likely.has(id) or pool_left <= int(bc.get("ally_protect_pool", 6))):
			continue   # teammates never ban the human's likely picks, nor any own hero while the human owns only a few
		if mine and not ally and pool_left - 1 < int(bc.get("protect_pool_min", 2)):
			continue
		var parts = {"meta": float(w.get("power", 1.0)) * hero_power(id) + float(w.get("popularity", 0.6)) * float(pop.get(id, 0.0))}
		var cscore = 0.0
		for lk in likely:
			cscore = maxf(cscore, counter_score(id, str(lk)))
		parts["counter"] = smart * float(w.get("counter", 0.9)) * cscore * (1.4 if ally else 1.0)
		parts["player"] = 0.0 if (ally or not mine) else smart * float(w.get("player_mastery", 1.4)) * (0.35 + float(mastery.get(id, 0)) / max_m)
		parts["noise"] = (1.0 - smart * 0.7) * float(w.get("noise", 0.6)) * rng.randf()
		var score = 0.0
		for k in parts.keys():
			score += float(parts[k])
		var why = "meta"
		var best = parts["meta"]
		for k in ["counter", "player"]:
			if float(parts[k]) > best + 0.05:
				best = float(parts[k])
				why = k
		if why == "meta" and float(parts["noise"]) > float(parts["meta"]):
			why = "random"
		out.append({"id": id, "score": score, "why": why})
	out.sort_custom(func(a, b): return float(a["score"]) > float(b["score"]))
	return out


## Single AI ban: {id, why} ("" id when nothing is left).
static func ai_ban(ctx: Dictionary) -> Dictionary:
	var r = ban_ranking(ctx)
	if r.is_empty():
		return {"id": "", "why": "meta"}
	return {"id": r[0]["id"], "why": r[0]["why"]}


## Chinese reason text for a ban.
static func ban_why_text(why: String) -> String:
	match why:
		"player": return "针对你的常用英雄"
		"counter": return "克制你可能选择的英雄"
		"meta": return "当前强势英雄"
		"mine": return "你的选择"
		"random": return "随手一禁"
		"system": return "超时，系统代禁"
	return ""


# ----------------------------------------------------------------------------- picks

## AI hero pick for a bot. ctx = {banned, team_picked, enemy_picked, ai_level, rng, guard_pool ([ids]: the human's remaining
## pool while the human has not locked; the bot will not take the last `draft.protect_pool_min` of them)}. Prefers heroes
## for lanes the team has not covered (stronger levels care more), strong heroes, and counters to the enemy's picks.
static func ai_pick(ctx: Dictionary) -> String:
	var dc = cfg().get("draft", {})
	var w = dc.get("weights", {})
	var banned: Array = ctx.get("banned", [])
	var mine: Array = ctx.get("team_picked", [])
	var enemy: Array = ctx.get("enemy_picked", [])
	var guard: Array = ctx.get("guard_pool", [])
	var shared: bool = bool(ctx.get("shared_pool", false))   # ranked drafts pass shared_pool(); casual keeps mirror picks
	var rng: RandomNumberGenerator = ctx.get("rng", null)
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var smart = float(dc.get("pick_smart", {}).get(str(ctx.get("ai_level", "normal")), 0.4))
	var covered = {}
	for id in mine:
		covered[hero_lane(str(id))] = true
	var guard_min = int(dc.get("protect_pool_min", 1))
	var best_id = ""
	var best_score = -1e9
	var fallback = ""
	for id in MetaData.hero_ids():
		if banned.has(id) or mine.has(id) or (shared and enemy.has(id)):
			continue
		if fallback == "":
			fallback = id
		if guard.has(id) and guard.size() - 1 < guard_min:
			continue
		var lane = hero_lane(id)
		var s = 0.0
		s += smart * (float(w.get("lane_open", 1.6)) if not covered.has(lane) else float(w.get("lane_taken", -1.4)))
		s += (0.4 + 0.6 * smart) * float(w.get("power", 0.9)) * hero_power(id)
		var c = 0.0
		for e in enemy:
			c += counter_score(id, str(e))
		s += smart * float(w.get("counter", 0.7)) * c
		s += (1.0 - smart * 0.6) * float(w.get("noise", 0.5)) * rng.randf() * 2.0
		if s > best_score:
			best_score = s
			best_id = id
	return best_id if best_id != "" else fallback


## Seconds a bot thinks before acting on its turn (afk bots never act: the turn times out).
static func bot_think_secs(ai_level: String, rng: RandomNumberGenerator) -> float:
	var t = cfg().get("draft", {}).get("bot_think", {})
	var r: Array = t.get(ai_level, t.get("default", [2.0, 5.0]))
	return rng.randf_range(float(r[0]), float(r[1]))


static func bot_ban_think_secs(rng: RandomNumberGenerator) -> float:
	var r: Array = cfg().get("draft", {}).get("bot_ban_think", [1.8, 4.0])
	return rng.randf_range(float(r[0]), float(r[1]))


# ----------------------------------------------------------------------------- config sanity

## List of problems in the loaded config (empty = fine). Used by tests.
static func config_errors() -> Array:
	var errs = []
	var n = tier_count()
	if n < 7:
		errs.append("至少需要 7 个大段位")
	var ladder_seen = 0
	for i in range(n):
		var d = tier_def(i)
		for k in ["id", "name", "color", "divisions", "stars"]:
			if not d.has(k):
				errs.append("段位 %d 缺少 %s" % [i, k])
		if bool(d.get("ladder", false)):
			ladder_seen += 1
			if i != n - 1:
				errs.append("积分段位必须是最高段位")
		elif int(d.get("stars", 0)) < 1 or int(d.get("divisions", 0)) < 1:
			errs.append("段位 %d 的小段或星数无效" % i)
	if ladder_seen != 1:
		errs.append("需要恰好一个积分段位")
	for key in [["reward_mult"], ["bans", "per_team"], ["bans", "player_share"], ["bans", "smart"], ["ai", "by_tier"], ["first_reach"], ["season_end"]]:
		var node = cfg()
		for k in key:
			node = node.get(k, {}) if node is Dictionary else {}
		if not (node is Array) or node.size() != n:
			errs.append("%s 长度必须等于段位数 %d" % ["/".join(key), n])
	for t in range(n):
		for lv in ai_weights(t).keys():
			if MetaData.ai_level(str(lv)).is_empty():
				errs.append("段位 %d 引用了未知 AI 等级 %s" % [t, lv])
	var pat = 0
	for c in cfg().get("draft", {}).get("pick_pattern", []):
		pat += int(c)
	if pat != 10:
		errs.append("pick_pattern 之和必须为 10")
	if shared_pool():
		for i in range(n):
			if MetaData.hero_ids().size() < 10 + 2 * ban_count(i):
				errs.append("共享英雄池：英雄数量不足以容纳 10 个选人 + 段位 %d 的禁用" % i)
	return errs
