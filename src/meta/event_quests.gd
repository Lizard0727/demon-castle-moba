class_name EventQuests
extends RefCounted
## 活动限时任务 (docs/events.md): per-event quests counted from finished matches, each with its own reward.
## Data: event `quests` = [{id, label, count, goal: {hero: "featured"?, win: bool?, mode: "ranked"?, party: bool?},
##   items: [{type: gold|essence|xp, amount}]}] plus optional event `quest_modes_excluded` (default ["practice"]).
## Profile: data["events"]["state"][<event id>]["quests"] = {<quest id>: {n, claimed}}.
## Matches count only while the event is active; rewards can be claimed until the event ends. Shipped events only
## (LiveEvents.sanitize_remote drops `quests`). Every `at` parameter is an injectable unix time (tests).


static func quests_of(ev: Dictionary) -> Array:
	var out = []
	for q in ev.get("quests", []):
		if q is Dictionary and str(q.get("id", "")) != "" and int(q.get("count", 0)) > 0:
			out.append(q)
	return out


static func _qstate(profile: ProfileStore, ev_id: String) -> Dictionary:
	var s: Dictionary = LiveEvents._state(profile, ev_id)
	if not (s.get("quests") is Dictionary):
		s["quests"] = {}
	return s["quests"]


static func _entry(profile: ProfileStore, ev_id: String, qid: String) -> Dictionary:
	var qs = _qstate(profile, ev_id)
	if not (qs.get(qid) is Dictionary):
		qs[qid] = {"n": 0, "claimed": false}
	var e: Dictionary = qs[qid]
	e["n"] = int(e.get("n", 0))
	e["claimed"] = bool(e.get("claimed", false))
	return e


## Resolved roster ids of the event's featured heroes.
static func featured_ids(ev: Dictionary) -> Array:
	var out = []
	for f in ev.get("featured", []):
		for cand in f.get("ids", []):
			if not MetaData.hero(str(cand)).is_empty():
				out.append(str(cand))
				break
	return out


## True when a finished match (normalized MatchResult + reward summary rw {hero, win, mode}) counts for quest q.
static func matches(q: Dictionary, ev: Dictionary, result: Dictionary, rw: Dictionary) -> bool:
	var g: Dictionary = q.get("goal", {}) if q.get("goal") is Dictionary else {}
	var mode = str(rw.get("mode", result.get("mode", "5v5")))
	if (ev.get("quest_modes_excluded", ["practice"]) as Array).has(mode):
		return false
	if str(g.get("hero", "")) == "featured" and not featured_ids(ev).has(str(rw.get("hero", ""))):
		return false
	if bool(g.get("win", false)) and not bool(rw.get("win", false)):
		return false
	if str(g.get("mode", "")) != "" and str(g["mode"]) != mode:
		return false
	if bool(g.get("party", false)) and not bool(result.get("party", false)):
		return false
	return true


## Called by ProfileStore.add_rewards (which saves). Advances every matching quest of every active event.
## Returns [{event, quest, label, n, count, done}] for the quests that moved.
static func on_match(profile: ProfileStore, result: Dictionary, rw: Dictionary, at: int = -1, build: int = -1) -> Array:
	var out = []
	for ev in LiveEvents.all(profile):
		var qs = quests_of(ev)
		if qs.is_empty() or not LiveEvents._build_ok(ev, build) or str(LiveEvents.status(profile, ev, at)["phase"]) != "active":
			continue
		for q in qs:
			var e = _entry(profile, str(ev["id"]), str(q["id"]))
			var cnt = int(q["count"])
			if int(e["n"]) >= cnt or not matches(q, ev, result, rw):
				continue
			e["n"] = int(e["n"]) + 1
			out.append({"event": str(ev["id"]), "quest": str(q["id"]), "label": str(q.get("label", "")), "n": int(e["n"]),
				"count": cnt, "done": int(e["n"]) >= cnt})
	return out


static func reward_text(q: Dictionary) -> String:
	var parts = []
	for it in q.get("items", []):
		parts.append(LiveEvents.item_label(it))
	return "，".join(parts)


## [{id, label, n, count, done, claimed, can_claim, reward}] for the UI.
static func progress(profile: ProfileStore, ev: Dictionary, at: int = -1) -> Array:
	var active = str(LiveEvents.status(profile, ev, at)["phase"]) == "active"
	var out = []
	for q in quests_of(ev):
		var e = _entry(profile, str(ev["id"]), str(q["id"]))
		var cnt = int(q["count"])
		var done = int(e["n"]) >= cnt
		out.append({"id": str(q["id"]), "label": str(q.get("label", "")), "n": mini(int(e["n"]), cnt), "count": cnt, "done": done,
			"claimed": bool(e["claimed"]), "can_claim": done and not bool(e["claimed"]) and active, "reward": reward_text(q)})
	return out


static func claimable_count(profile: ProfileStore, ev: Dictionary, at: int = -1) -> int:
	var n = 0
	for p in progress(profile, ev, at):
		if bool(p["can_claim"]):
			n += 1
	return n


## Claims a finished quest's reward (gold / essence / xp only). One atomic save.
## Returns {ok, granted:{gold,essence,xp}} or {ok: false, error: unknown_event|unknown_quest|ended|not_done|claimed|save_failed}.
static func claim(profile: ProfileStore, ev_id: String, qid: String, at: int = -1) -> Dictionary:
	var ev = LiveEvents.find(profile, ev_id)
	if ev.is_empty():
		return {"ok": false, "error": "unknown_event"}
	var q: Dictionary = {}
	for x in quests_of(ev):
		if str(x["id"]) == qid:
			q = x
	if q.is_empty():
		return {"ok": false, "error": "unknown_quest"}
	if str(LiveEvents.status(profile, ev, at)["phase"]) != "active":
		return {"ok": false, "error": "ended"}
	var snapshot = profile.data.duplicate(true)
	var e = _entry(profile, ev_id, qid)
	if bool(e["claimed"]):
		return {"ok": false, "error": "claimed"}
	if int(e["n"]) < int(q["count"]):
		return {"ok": false, "error": "not_done"}
	var granted = {"gold": 0, "essence": 0, "xp": 0}
	for it in q.get("items", []):
		var ty = str(it.get("type", ""))
		if granted.has(ty):
			granted[ty] += maxi(0, int(it.get("amount", 0)))
	profile.data["gold"] = profile.gold() + int(granted["gold"])
	profile.data["essence"] = profile.essence() + int(granted["essence"])
	profile.data["xp"] = profile.xp_total() + int(granted["xp"])
	e["claimed"] = true
	if not profile.save():
		profile.data = snapshot
		return {"ok": false, "error": "save_failed"}
	profile.changed.emit()
	return {"ok": true, "granted": granted}
