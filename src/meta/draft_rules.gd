class_name DraftRules
extends RefCounted
## Shared champion-select rules (单机 draft screens, 联机房间, 组队选人): who sees which picks / spells, seat order, turn plan.
## 匹配 (mode "5v5"): only teammates' heroes are visible during the pick; everything is revealed on the loading screen.
## 排位 (mode "ranked"): MLBB style, bans first, then 1-2-2-2-2-1 picks (Ranked.draft_plan); enemy picks are visible, enemy
## summoner spells only from the loading screen. Seats change every game.


## True when `viewer_team` may see the hero picked by a player of `owner_team` during champion select.
static func hero_visible(mode: String, viewer_team: int, owner_team: int) -> bool:
	if viewer_team == owner_team:
		return true
	return mode != "5v5"


## True when `viewer_team` may see the summoner spells of a player of `owner_team` during champion select
## (the loading screen and the in-match scoreboard always show both teams).
static func spells_visible(_mode: String, viewer_team: int, owner_team: int) -> bool:
	return viewer_team == owner_team


## Copy of a roster / player list for one viewer: hidden enemy heroes become "?" (picked) or stay "" (not yet), hidden spells
## are emptied. Entries need "team" and "hero" (and optionally "spells").
static func masked_for(mode: String, players: Array, viewer_team: int) -> Array:
	var out = players.duplicate(true)
	for e in out:
		var t = int(e["team"])
		if not hero_visible(mode, viewer_team, t) and str(e.get("hero", "")) != "":
			e["hero"] = "?"
		if not spells_visible(mode, viewer_team, t) and e.has("spells"):
			e["spells"] = []
	return out


## A team's slots in a random seat order for this game (same seed -> same order).
static func seat_order(players: Array, team: int, seed_value: int) -> Array:
	var out = []
	for p in players:
		if int(p["team"]) == team:
			out.append(int(p["slot"]))
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + team + 7
	for i in range(out.size() - 1, 0, -1):
		var j = rng.randi() % (i + 1)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


## Turn plan. 匹配: [] (everyone picks at once). 排位: Ranked.draft_plan(tier, seed, players, player_slot) ->
## {first_team, bans_per_team, turns: [{kind: "ban"|"pick", team, slot, player}]}; slot -1 = a ban with no seat.
## For several humans, give each human its own `player` flag by checking turn.slot against their slot.
static func plan(mode: String, tier: int, seed_value: int, players: Array, player_slot: int = 0) -> Dictionary:
	if mode != "ranked":
		return {"first_team": -1, "bans_per_team": 0, "turns": []}
	return Ranked.draft_plan(tier, seed_value, players, player_slot)


## "我方先选" / "敌方先选" for the top bar.
static func first_pick_text(first_team: int, viewer_team: int) -> String:
	return ("我方" if first_team == viewer_team else "敌方") + "先选"
