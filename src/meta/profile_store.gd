class_name ProfileStore
extends RefCounted
## Persistent player profile (user://profile.json): account, level/xp, currencies, owned heroes,
## hero mastery, match history (last 30) and lifetime stats. No scene dependencies.
## Use `ProfileStore.shared()` in the game; tests create `ProfileStore.new("user://x.json")`.
## Currencies: gold = "旧印", essence = "精粹". Settings are delegated to the Settings class.

signal changed

const DEFAULT_PATH := "user://profile.json"
const HISTORY_MAX := 30
const VERSION := 1
const TMP_SUFFIX := ".tmp"

var path: String = DEFAULT_PATH
var data: Dictionary = {}
## Optional config override (tests); defaults to meta_config.json.
var config_override: Dictionary = {}
## True when no save file existed at load time (first-ever install, or after reset()); read once by Mailbox.on_launch.
var fresh_install: bool = false

static var _shared = null


## Process-wide profile instance (loaded from DEFAULT_PATH on first use).
static func shared() -> ProfileStore:
	if _shared == null:
		_shared = ProfileStore.new(DEFAULT_PATH)
	return _shared


func _init(p_path: String = DEFAULT_PATH, auto_load: bool = true) -> void:
	path = p_path
	data = default_data()
	if auto_load:
		load_profile()


func cfg() -> Dictionary:
	return config_override if not config_override.is_empty() else MetaData.config()


## Fresh profile content.
func default_data() -> Dictionary:
	var c = cfg()
	var acc = c.get("account", {})
	return {
		"version": VERSION,
		"name": str(acc.get("default_name", "无名旅人")),
		"xp": 0,
		"gold": int(acc.get("start_gold", 0)),
		"essence": int(acc.get("start_essence", 0)),
		"heroes": [],
		"builds": {},          # hero id -> item ids of the selected 出装方案 (kept in sync with build_presets)
		"build_presets": {},   # hero id -> {sel: 1..3, lists: [[ids] x3]}
		"mastery": {},
		"history": [],
		"stats": {"matches": 0, "wins": 0, "kills": 0, "deaths": 0, "assists": 0, "seconds": 0,
			"minions": 0, "damage": 0, "healing": 0, "towers": 0, "mvps": 0},
		"last_map": "classic",
		"ranked": Ranked.default_state(int(Ranked.season_at()["id"])),
		"last_seen_build": -1,                      # newest build this profile has launched (-1 = never; Mailbox.on_launch)
		"mailbox": {"mails": [], "delivered": []},  # 信箱 (docs/mailbox.md): mails + every id ever delivered (dedup)
		"events": {"last_seen": 0, "state": {}, "coupons": [], "remote": []},   # 活动 (docs/events.md, LiveEvents)
		"runes": {},          # 铭文徽记: lane -> {xp, effect, stats: [id, id]} (src/meta/runes.gd)
		"created": int(Time.get_unix_time_from_system()),
	}


## Loads from disk; returns false (and keeps defaults) when the file is missing or invalid.
func load_profile() -> bool:
	fresh_install = not FileAccess.file_exists(path) and not FileAccess.file_exists(path + TMP_SUFFIX)
	var parsed = _read_json(path)
	if parsed.is_empty():
		parsed = _read_json(path + TMP_SUFFIX)   # killed between "tmp written" and "tmp renamed" (non-atomic rename platforms)
	if parsed.is_empty():
		return false
	var base = default_data()
	for k in base.keys():
		if parsed.has(k) and _same_kind(parsed[k], base[k]):
			base[k] = parsed[k]
	# JSON gives floats; normalise integer fields.
	for k in ["xp", "gold", "essence", "last_seen_build"]:
		base[k] = int(base[k])
	var st = base["stats"]
	for k in st.keys():
		st[k] = int(st[k])
	# ranked block: older saves have none (defaults = current season); newer ones are clamped / completed
	base["ranked"] = Ranked.migrate(parsed["ranked"]) if parsed.get("ranked") is Dictionary else base["ranked"]
	var defaults_stats = default_data()["stats"]
	for k in defaults_stats.keys():
		if not st.has(k):
			st[k] = 0
	data = base
	fresh_install = false
	return true


static func _read_json(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var f = FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


static func _same_kind(a, b) -> bool:
	var num = [TYPE_INT, TYPE_FLOAT]
	return typeof(a) == typeof(b) or (typeof(a) in num and typeof(b) in num)


## Writes to disk atomically (temp file, then rename over the save); returns success. A kill mid-write leaves the old
## save intact, so mailbox claims (hero grants) are all-or-nothing.
func save() -> bool:
	var tmp = path + TMP_SUFFIX
	var f = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.flush()
	f.close()
	var ok = DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) == OK
	if not ok:   # platform refused to replace the target: fall back to a direct write
		var g = FileAccess.open(path, FileAccess.WRITE)
		if g == null:
			return false
		g.store_string(JSON.stringify(data, "\t"))
		g.close()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	return true


## Resets to a fresh profile (does not touch settings).
func reset() -> void:
	data = default_data()
	fresh_install = true
	save()
	changed.emit()


# ----------------------------------------------------------------------------- account

const BUILD_MAX := 8        ## saved slots (6 inventory slots + spare entries; the editor warns above 6)
const BUILD_PRESETS := 3


## Player-defined item build for a hero: ordered array of item ids of the selected preset. Empty when none was saved
## (the in-match strip then uses ShopPanel.recommended_build).
func get_build(hero_id: String) -> Array:
	var b = data.get("builds", {})
	var arr = b.get(hero_id, []) if b is Dictionary else []
	return arr.duplicate() if arr is Array else []


## Drops duplicates / unknown item ids and caps at BUILD_MAX.
static func clean_build(ids: Array) -> Array:
	var out: Array = []
	for i in ids:
		var id = str(i)
		if not out.has(id) and not MetaData.item(id).is_empty() and out.size() < BUILD_MAX:
			out.append(id)
	return out


func _preset_block(hero_id: String) -> Dictionary:
	if not (data.get("build_presets", null) is Dictionary):
		data["build_presets"] = {}
	var all: Dictionary = data["build_presets"]
	var blk = all.get(hero_id, null)
	if not (blk is Dictionary) or not (blk.get("lists", null) is Array) or (blk["lists"] as Array).size() != BUILD_PRESETS:
		var lists = []
		for i in range(BUILD_PRESETS):
			lists.append([])
		var legacy = (data.get("builds", {}) as Dictionary).get(hero_id, []) if data.get("builds", {}) is Dictionary else []
		lists[0] = clean_build(legacy) if legacy is Array else []
		blk = {"sel": 1, "lists": lists}
		all[hero_id] = blk
	return blk


## Saves `ids` into the selected preset (empty = back to the system recommendation).
func set_build(hero_id: String, ids: Array) -> void:
	var blk = _preset_block(hero_id)
	var clean = clean_build(ids)
	blk["lists"][int(blk["sel"]) - 1] = clean
	_sync_build(hero_id)
	save()


func _sync_build(hero_id: String) -> void:
	if not (data.get("builds", null) is Dictionary):
		data["builds"] = {}
	var blk = _preset_block(hero_id)
	var cur: Array = blk["lists"][int(blk["sel"]) - 1]
	if cur.is_empty():
		(data["builds"] as Dictionary).erase(hero_id)
	else:
		data["builds"][hero_id] = cur.duplicate()


## Selected preset 1..3 of a hero (default 1).
func build_preset(hero_id: String) -> int:
	return clampi(int(_preset_block(hero_id).get("sel", 1)), 1, BUILD_PRESETS)


func select_build_preset(hero_id: String, n: int) -> void:
	var blk = _preset_block(hero_id)
	blk["sel"] = clampi(n, 1, BUILD_PRESETS)
	_sync_build(hero_id)
	save()


## The three preset lists of a hero (copies).
func preset_builds(hero_id: String) -> Array:
	var out = []
	for l in _preset_block(hero_id)["lists"]:
		out.append((l as Array).duplicate())
	return out


## Map picked last time in the practice / queue screens ("classic" or "canyon", see MapData.MAPS).
func last_map() -> String:
	var m = str(data.get("last_map", "classic"))
	return m if MapData.MAPS.has(m) else "classic"


func set_last_map(map_id: String) -> void:
	if MapData.MAPS.has(map_id) and last_map() != map_id:
		data["last_map"] = map_id
		save()


func account_name() -> String:
	return str(data["name"])


func set_account_name(n: String) -> void:
	var clean = n.strip_edges().substr(0, 12)
	if clean == "":
		return
	data["name"] = clean
	save()
	changed.emit()


func gold() -> int:
	return int(data["gold"])


func essence() -> int:
	return int(data["essence"])


func xp_total() -> int:
	return int(data["xp"])


# ----------------------------------------------------------------------------- level curve

## XP needed to go from `lvl` to `lvl + 1`.
func xp_to_next(lvl: int) -> int:
	var c = cfg().get("xp", {})
	return int(c.get("base", 100)) + int(c.get("per_level", 50)) * (lvl - 1)


func level_cap() -> int:
	return int(cfg().get("xp", {}).get("level_cap", 60))


## Account level for a total xp amount.
func level_for_xp(total: int) -> int:
	return level_progress(total)["level"]


## {level, into, need, frac}: progress inside the current level (need = 0 at the cap).
func level_progress(total: int) -> Dictionary:
	var lvl = 1
	var left = total
	var cap = level_cap()
	while lvl < cap and left >= xp_to_next(lvl):
		left -= xp_to_next(lvl)
		lvl += 1
	if lvl >= cap:
		return {"level": lvl, "into": 0, "need": 0, "frac": 1.0}
	var need = xp_to_next(lvl)
	return {"level": lvl, "into": left, "need": need, "frac": float(left) / float(need)}


func level() -> int:
	return level_for_xp(xp_total())


# ----------------------------------------------------------------------------- heroes

## True when the hero is in the free rotation or has been bought.
func owns(id: String) -> bool:
	if MetaData.free_rotation_ids().has(id):
		return true
	return (data["heroes"] as Array).has(id)


func is_free(id: String) -> bool:
	return MetaData.free_rotation_ids().has(id)


## Gold price for this player: shop price minus an unused event coupon (LiveEvents), rounded up.
func hero_price(id: String) -> int:
	var base = MetaData.hero_price(id)
	var pct = LiveEvents.coupon_pct(self, id)
	return base if pct <= 0 else int(ceil(base * (100 - pct) / 100.0))


func can_afford(id: String) -> bool:
	return gold() >= hero_price(id)


## Buys a hero with gold. False if unknown, already owned or too expensive.
func buy_hero(id: String) -> bool:
	if MetaData.hero(id).is_empty() or owns(id):
		return false
	var price = hero_price(id)
	if gold() < price:
		return false
	LiveEvents.consume_coupon(self, id)
	data["gold"] = gold() - price
	(data["heroes"] as Array).append(id)
	save()
	changed.emit()
	return true


## Ids the player may pick in champion select.
func owned_ids() -> Array:
	var out = []
	for id in MetaData.hero_ids():
		if owns(id):
			out.append(id)
	return out


# ----------------------------------------------------------------------------- mastery

func mastery_to_next(lvl: int) -> int:
	var c = cfg().get("mastery", {})
	return int(c.get("base", 80)) + int(c.get("per_level", 40)) * (lvl - 1)


## {level, xp, into, need, frac} for a hero.
func hero_mastery(id: String) -> Dictionary:
	var total = int((data["mastery"] as Dictionary).get(id, 0))
	var cap = int(cfg().get("mastery", {}).get("level_cap", 10))
	var lvl = 1
	var left = total
	while lvl < cap and left >= mastery_to_next(lvl):
		left -= mastery_to_next(lvl)
		lvl += 1
	if lvl >= cap:
		return {"level": lvl, "xp": total, "into": 0, "need": 0, "frac": 1.0}
	var need = mastery_to_next(lvl)
	return {"level": lvl, "xp": total, "into": left, "need": need, "frac": float(left) / float(need)}


# ----------------------------------------------------------------------------- rewards

## Finds the player's entry in a MatchResult. `player_slot` defaults to result["player_slot"] or 0.
static func player_entry(result: Dictionary) -> Dictionary:
	var slot = int(result.get("player_slot", 0))
	for p in result.get("players", []):
		if int(p.get("slot", -1)) == slot:
			return p
	return {}


## Pure reward computation for a MatchResult (no mutation). Mode comes from result["mode"] ("5v5" default).
func compute_rewards(result: Dictionary) -> Dictionary:
	var rw = cfg().get("rewards", {})
	var p = player_entry(result)
	var team = int(p.get("team", result.get("player_team", 0)))
	var win = int(result.get("winner", -1)) == team
	var mode = str(result.get("mode", "5v5"))
	var mult = float(rw.get("mode_mult", {}).get(mode, 1.0))
	if mode == "ranked":
		mult *= Ranked.reward_mult(int((result.get("ranked", {}) as Dictionary).get("tier", ranked_state()["tier"])))   # 排位赛：按段位加成
	var kills = int(p.get("kills", 0))
	var assists = int(p.get("assists", 0))
	var towers = int(p.get("towers", 0))
	var dur = float(result.get("duration", 0.0))
	var xc = rw.get("xp", {})
	var gc = rw.get("gold", {})
	var ec = rw.get("essence", {})
	var mc = rw.get("mastery_xp", {})
	var mins_x = minf(dur / 60.0, float(xc.get("cap_minutes", 45)))
	var mins_g = minf(dur / 60.0, float(gc.get("cap_minutes", 45)))
	var mins_m = minf(dur / 60.0, float(mc.get("cap_minutes", 45)))
	var xp = float(xc.get("base", 0)) + (float(xc.get("win_bonus", 0)) if win else 0.0) + mins_x * float(xc.get("per_minute", 0)) + kills * float(xc.get("per_kill", 0)) + assists * float(xc.get("per_assist", 0))
	var gold = float(gc.get("base", 0)) + (float(gc.get("win_bonus", 0)) if win else 0.0) + mins_g * float(gc.get("per_minute", 0)) + kills * float(gc.get("per_kill", 0)) + assists * float(gc.get("per_assist", 0)) + towers * float(gc.get("per_tower", 0))
	var ess = float(ec.get("win", 0)) if win else float(ec.get("loss", 0))
	var is_mvp = int(result.get("mvp_slot", -2)) == int(p.get("slot", -3))
	if is_mvp:
		ess += float(ec.get("mvp_bonus", 0))
	var mas = float(mc.get("base", 0)) + (float(mc.get("win_bonus", 0)) if win else 0.0) + mins_m * float(mc.get("per_minute", 0)) + kills * float(mc.get("per_kill", 0))
	return {
		"win": win, "mode": mode, "mvp": is_mvp,
		"xp": int(floor(xp * mult)), "gold": int(floor(gold * mult)),
		"essence": int(round(ess * mult)), "mastery_xp": int(floor(mas * mult)),
		"hero": str(p.get("hero", "")),
	}


## Applies the rewards of a finished match: xp, currencies, hero mastery, stats and history.
## Returns the reward summary plus xp / level before and after (for the result screen animation).
func add_rewards(result: Dictionary) -> Dictionary:
	var rw = compute_rewards(result)
	var before = level_progress(xp_total())
	var mastery_before = hero_mastery(rw["hero"]) if rw["hero"] != "" else {}
	data["xp"] = xp_total() + int(rw["xp"])
	data["gold"] = gold() + int(rw["gold"])
	data["essence"] = essence() + int(rw["essence"])
	if rw["hero"] != "":
		var m = data["mastery"] as Dictionary
		m[rw["hero"]] = int(m.get(rw["hero"], 0)) + int(rw["mastery_xp"])
	var after = level_progress(xp_total())
	var p = player_entry(result)
	var st = data["stats"] as Dictionary
	st["matches"] = int(st["matches"]) + 1
	st["wins"] = int(st["wins"]) + (1 if rw["win"] else 0)
	st["kills"] = int(st["kills"]) + int(p.get("kills", 0))
	st["deaths"] = int(st["deaths"]) + int(p.get("deaths", 0))
	st["assists"] = int(st["assists"]) + int(p.get("assists", 0))
	st["seconds"] = int(st["seconds"]) + int(result.get("duration", 0))
	st["minions"] = int(st["minions"]) + int(p.get("minions", 0)) + int(p.get("monsters", 0))
	st["damage"] = int(st["damage"]) + int(p.get("damage_dealt", 0))
	st["healing"] = int(st["healing"]) + int(p.get("healing", 0))
	st["towers"] = int(st["towers"]) + int(p.get("towers", 0))
	st["mvps"] = int(st["mvps"]) + (1 if rw["mvp"] else 0)
	rw["xp_before"] = before
	rw["xp_after"] = after
	rw["leveled_up"] = int(after["level"]) > int(before["level"])
	rw["mastery_before"] = mastery_before
	rw["mastery_after"] = hero_mastery(rw["hero"]) if rw["hero"] != "" else {}
	if rw["mode"] == "ranked":
		rw["ranked"] = _apply_ranked(result, rw)
	rw["rune"] = _apply_rune_xp(result, rw)
	rw["quests"] = EventQuests.on_match(self, result, rw)   # 活动限时任务 (docs/events.md)
	_push_history(result, rw)
	save()
	changed.emit()
	return rw


# ----------------------------------------------------------------------------- 铭文徽记 (src/meta/runes.gd)

## Stored entry of one lane's rune ({xp, effect, stats}); a legal default when nothing is saved.
func rune_entry(lane: String) -> Dictionary:
	var all_r = data.get("runes", {})
	var e: Dictionary = (all_r.get(lane, {}) if all_r is Dictionary else {}) as Dictionary
	var xp := maxi(0, int(e.get("xp", 0)))
	var lvl := Runes.level_for_xp(xp)
	var fixed := Runes.fix_choice(lane, lvl, str(e.get("effect", "")), e.get("stats", []) if e.get("stats", []) is Array else [])
	return {"xp": xp, "level": lvl, "effect": fixed["effect"], "stats": fixed["stats"]}


func _store_rune(lane: String, e: Dictionary) -> void:
	if not (data.get("runes", null) is Dictionary):
		data["runes"] = {}
	data["runes"][lane] = {"xp": int(e["xp"]), "effect": str(e["effect"]), "stats": (e["stats"] as Array).duplicate()}


## Loadout for a match (MatchConfig player "runes"): every lane at its saved level and gems.
func rune_loadout() -> Dictionary:
	var out := {}
	for r in Runes.all():
		var lane := str(r["lane"])
		var e := rune_entry(lane)
		out[lane] = {"level": e["level"], "effect": e["effect"], "stats": e["stats"]}
	return out


## Equips gems on a lane's rune (locked / unknown ones are replaced by legal defaults). Returns the saved entry.
func set_rune_gems(lane: String, effect: String, stats: Array) -> Dictionary:
	var e := rune_entry(lane)
	var fixed := Runes.fix_choice(lane, int(e["level"]), effect, stats)
	e["effect"] = fixed["effect"]
	e["stats"] = fixed["stats"]
	_store_rune(lane, e)
	save()
	changed.emit()
	return rune_entry(lane)


## Adds rune xp to a lane. Returns {lane, xp, before, after} progress dictionaries.
func add_rune_xp(lane: String, amount: int) -> Dictionary:
	var e := rune_entry(lane)
	var before := Runes.progress(int(e["xp"]))
	var cap_xp := Runes.xp_for_level(Runes.level_cap())
	e["xp"] = mini(int(e["xp"]) + maxi(0, amount), cap_xp)
	_store_rune(lane, e)
	return {"lane": lane, "xp": amount, "before": before, "after": Runes.progress(int(e["xp"]))}


## Spends essence on rune xp (Runes.essence_xp per essence; never past the level cap). Returns essence spent.
func buy_rune_xp(lane: String, essence_amount: int) -> int:
	if Runes.for_lane(lane).is_empty():
		return 0
	var e := rune_entry(lane)
	var room := Runes.xp_for_level(Runes.level_cap()) - int(e["xp"])
	var per := maxi(1, Runes.essence_xp())
	var spend := mini(mini(essence_amount, essence()), int(ceil(float(room) / float(per))))
	if spend <= 0:
		return 0
	data["essence"] = essence() - spend
	add_rune_xp(lane, spend * per)
	save()
	changed.emit()
	return spend


## Match rune xp goes to the lane the player was assigned (result player "role"). {} when unknown.
func _apply_rune_xp(result: Dictionary, rw: Dictionary) -> Dictionary:
	var p = player_entry(result)
	var lane = str(p.get("role", ""))
	if lane == "" or Runes.for_lane(lane).is_empty():
		return {}
	var mult = float(cfg().get("rewards", {}).get("mode_mult", {}).get(str(rw["mode"]), 1.0))
	return add_rune_xp(lane, Runes.match_xp(bool(rw["win"]), float(result.get("duration", 0.0)), mult))


func _push_history(result: Dictionary, rw: Dictionary) -> void:
	var entry = {"time": int(Time.get_unix_time_from_system()), "mode": rw["mode"], "win": rw["win"],
		"hero": rw["hero"], "rewards": {"xp": rw["xp"], "gold": rw["gold"], "essence": rw["essence"], "mastery_xp": rw["mastery_xp"]},
		"result": JSON.parse_string(JSON.stringify(result))}
	if rw.has("ranked"):
		entry["rank"] = JSON.parse_string(JSON.stringify(rw["ranked"]))
	var h = data["history"] as Array
	h.push_front(entry)
	while h.size() > HISTORY_MAX:
		h.pop_back()


func history() -> Array:
	return data["history"]


func stats() -> Dictionary:
	return data["stats"]


## Win rate 0..1 over recorded matches (0 when none).
func win_rate() -> float:
	var m = int(data["stats"]["matches"])
	return float(data["stats"]["wins"]) / float(m) if m > 0 else 0.0


# ----------------------------------------------------------------------------- ranked (排位赛)

## The ranked block (live dictionary, see Ranked.default_state).
func ranked_state() -> Dictionary:
	if not (data.get("ranked") is Dictionary):
		data["ranked"] = Ranked.default_state(int(Ranked.season_at()["id"]))
	return data["ranked"]


## {ok, kind, owned, need, level, need_level, message, hint}: ranked needs account Lv.`entry.min_level` and at least
## `entry.min_owned` owned heroes (Ranked.gate).
func ranked_gate() -> Dictionary:
	return Ranked.gate(owned_ids().size(), level())


## Moves the profile into the current season (soft reset + season reward). Returns the summary, empty when nothing changed.
## The summary is kept in ranked["pending_season"] until the menu has shown it (ranked_clear_pending_season).
func ranked_sync_season(now: int = -1) -> Dictionary:
	var res = Ranked.sync_season(ranked_state(), int(Ranked.season_at(now)["id"]))
	if (res["summary"] as Dictionary).is_empty():
		return {}
	data["ranked"] = res["state"]
	var rw: Dictionary = res["summary"]["rewards"]
	data["gold"] = gold() + int(rw["gold"])
	data["essence"] = essence() + int(rw["essence"])
	data["ranked"]["pending_season"] = res["summary"]
	save()
	changed.emit()
	return res["summary"]


func ranked_pending_season() -> Dictionary:
	var p = ranked_state().get("pending_season", {})
	return p if p is Dictionary else {}


func ranked_clear_pending_season() -> void:
	ranked_state()["pending_season"] = {}
	save()


## Arms / disarms the 保星 shield for the next ranked match.
func ranked_set_shield(on: bool) -> void:
	data["ranked"] = Ranked.set_shield_armed(ranked_state(), on)
	save()
	changed.emit()


## Leaving a ranked draft after the match was found counts as a loss (no shield, no MVP). Returns the rank change.
func ranked_dodge() -> Dictionary:
	ranked_sync_season()
	var res = Ranked.apply_result(Ranked.set_shield_armed(ranked_state(), false), {"win": false, "mvp": false, "svp": false})
	data["ranked"] = res["state"]
	save()
	changed.emit()
	return res["change"]


## Applies a ranked MatchResult to the rank (called by add_rewards) and pays first-reach rewards.
func _apply_ranked(result: Dictionary, rw: Dictionary) -> Dictionary:
	ranked_sync_season()
	var res = Ranked.apply_result(ranked_state(), Ranked.outcome_from_result(result))
	var ch: Dictionary = res["change"]
	data["ranked"] = res["state"]
	var bonus: Dictionary = ch["rewards"]
	data["gold"] = gold() + int(bonus["gold"])
	data["essence"] = essence() + int(bonus["essence"])
	data["xp"] = xp_total() + int(bonus["xp"])
	ch["reward_mult"] = Ranked.reward_mult(int((result.get("ranked", {}) as Dictionary).get("tier", ch["from"]["tier"])))
	ch["mvp"] = bool(Ranked.outcome_from_result(result)["mvp"])
	ch["svp"] = bool(Ranked.outcome_from_result(result)["svp"])
	return ch


# ----------------------------------------------------------------------------- settings (delegated)

func get_setting(key: String):
	return Settings.get_value(key)


func set_setting(key: String, value) -> void:
	Settings.set_value(key, value)
	Settings.save()
