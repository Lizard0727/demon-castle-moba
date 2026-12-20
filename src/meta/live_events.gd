class_name LiveEvents
extends RefCounted
## 活动 (docs/events.md): data-driven events with a 7-day (N-day) login-reward calendar. Pure logic on a ProfileStore, no
## scene dependencies; all content is in assets/data/events.json, plus optional validated overrides from the update manifest.
##
## Profile block `data["events"]` = {last_seen: unix, state: {<event id>: {start, claimed: [days], last_claim: unix}},
##   coupons: [{event, hero?, pct, used}], remote: [validated event dicts]}.
## Rules: UTC calendar days; day N needs day N-1 claimed and a new UTC day since the last claim (no streak needed);
## now = max(clock, last_seen) so winding the clock back never allows a second claim; claims lock at the event end.
## Every `at` parameter is an injectable unix time (tests). Claim = grants + state + summary mail in ONE atomic save.

const CONFIG_PATH := "res://assets/data/events.json"
const DAY := 86400
const ITEM_TYPES := ["gold", "essence", "xp", "hero_coupon"]   ## what a manifest (remote) event may grant
## Shipped events may also grant `hero_choice` (pick one featured hero, see choose_hero); never from the manifest.
const ICON_DIR := "res://assets/ui/events/"
const ICONS := ["day1", "day2", "day3", "day4", "day5", "day6", "day7", "coupon",
	"nx_day1", "nx_day2", "nx_day3", "nx_day4", "nx_day5", "nx_day6", "nx_day7"]

static var _config = null
## Tests may assign a full config here; empty = use the file.
static var config_override: Dictionary = {}


static func cfg() -> Dictionary:
	if not config_override.is_empty():
		return config_override
	if _config == null:
		var d = GameData.load_json(CONFIG_PATH)
		_config = d if d is Dictionary else {}
	return _config


static func caps() -> Dictionary:
	return cfg().get("caps", {}) if cfg().get("caps") is Dictionary else {}


static func real_now() -> int:
	return int(Time.get_unix_time_from_system())


# ----------------------------------------------------------------------------- storage

static func _block(profile: ProfileStore) -> Dictionary:
	var b = profile.data.get("events")
	if not (b is Dictionary):
		b = {}
		profile.data["events"] = b
	if not (b.get("state") is Dictionary):
		b["state"] = {}
	if not (b.get("coupons") is Array):
		b["coupons"] = []
	if not (b.get("remote") is Array):
		b["remote"] = []
	b["last_seen"] = int(b.get("last_seen", 0))
	return b


static func _state(profile: ProfileStore, id: String) -> Dictionary:
	var st: Dictionary = _block(profile)["state"]
	if not (st.get(id) is Dictionary):
		st[id] = {"start": 0, "claimed": [], "last_claim": 0}
	var s: Dictionary = st[id]
	if not (s.get("claimed") is Array):
		s["claimed"] = []
	s["start"] = int(s.get("start", 0))
	s["last_claim"] = int(s.get("last_claim", 0))
	return s


static func claimed_days(profile: ProfileStore, id: String) -> Array:
	var out = []
	for d in _state(profile, id)["claimed"]:
		out.append(int(d))
	return out


## The clock the rules use: never earlier than the newest time this profile has seen.
static func effective_now(profile: ProfileStore, at: int = -1) -> int:
	var t = real_now() if at < 0 else at
	return maxi(t, int(_block(profile)["last_seen"]))


## Records the clock (call on launch / opening the hub). Saves only when it moved forward.
static func touch(profile: ProfileStore, at: int = -1) -> int:
	var t = effective_now(profile, at)
	var b = _block(profile)
	if t > int(b["last_seen"]):
		b["last_seen"] = t
		profile.save()
	return t


# ----------------------------------------------------------------------------- event list

static func _shipped() -> Array:
	var out = []
	var arr = cfg().get("events", [])
	if arr is Array:
		for e in arr:
			if e is Dictionary and str(e.get("id", "")) != "":
				out.append(e)
	return out


## Shipped events, with manifest overrides (stored in the profile) replacing / adding by id. Disabled ones are dropped.
static func all(profile: ProfileStore = null) -> Array:
	var by_id = {}
	var order = []
	for e in _shipped():
		by_id[str(e["id"])] = e
		order.append(str(e["id"]))
	if profile != null:
		for e in _block(profile)["remote"]:
			if e is Dictionary:
				var id = str(e.get("id", ""))
				if not by_id.has(id):
					order.append(id)
				by_id[id] = e
	var out = []
	for id in order:
		if bool((by_id[id] as Dictionary).get("enabled", true)):
			out.append(by_id[id])
	return out


static func find(profile: ProfileStore, id: String) -> Dictionary:
	for e in all(profile):
		if str(e["id"]) == id:
			return e
	return {}


static func days_of(ev: Dictionary) -> int:
	return (ev.get("rewards", []) as Array).size()


## {start, end} unix; relative events anchor at the first time the profile saw them. end = 0 -> never.
static func window(profile: ProfileStore, ev: Dictionary, at: int = -1) -> Dictionary:
	var rel = int(ev.get("relative_days", 0))
	if rel > 0:
		var s = int(_state(profile, str(ev["id"]))["start"])
		if s <= 0:
			s = effective_now(profile, at)
		return {"start": s, "end": s + rel * DAY}
	var st = Mailbox.parse_time(ev.get("start", 0))
	var en = Mailbox.parse_time(ev.get("end", 0))
	return {"start": maxi(st, 0), "end": maxi(en, 0)}


# ----------------------------------------------------------------------------- status

## {phase: upcoming|active|ended|hidden, days: n, claimed: [days], next_day (0 = all claimed), can_claim, reason, start, end,
##  seconds_left, next_in (seconds until a new UTC day when waiting), day_states: ["claimed"|"available"|"waiting"|"locked"]}
## reason when !can_claim: "upcoming" "ended" "all_claimed" "wait_next_day".
static func status(profile: ProfileStore, ev: Dictionary, at: int = -1) -> Dictionary:
	var t = effective_now(profile, at)
	var id = str(ev["id"])
	var w = window(profile, ev, t)
	var n = days_of(ev)
	var claimed = claimed_days(profile, id)
	var phase = "active"
	if int(w["start"]) > t:
		phase = "upcoming"
	elif int(w["end"]) > 0 and t >= int(w["end"]):
		phase = "ended"
		if t >= int(w["end"]) + int(ev.get("visible_after_end_days", 0)) * DAY:
			phase = "hidden"
	var next_day = claimed.size() + 1 if claimed.size() < n else 0
	var last = int(_state(profile, id)["last_claim"])
	var new_day = claimed.is_empty() or int(t / DAY) > int(last / DAY)
	var reason = ""
	if phase == "upcoming":
		reason = "upcoming"
	elif phase != "active":
		reason = "ended"
	elif next_day == 0:
		reason = "all_claimed"
	elif not new_day:
		reason = "wait_next_day"
	var states = []
	for d in range(1, n + 1):
		if d <= claimed.size():
			states.append("claimed")
		elif d == next_day and reason == "":
			states.append("available")
		elif d == next_day and reason == "wait_next_day":
			states.append("waiting")
		else:
			states.append("locked")
	return {"phase": phase, "days": n, "claimed": claimed, "next_day": next_day, "can_claim": reason == "", "reason": reason,
		"start": int(w["start"]), "end": int(w["end"]), "seconds_left": maxi(int(w["end"]) - t, 0) if int(w["end"]) > 0 else -1,
		"next_in": (int(t / DAY) + 1) * DAY - t, "day_states": states, "now": t}


## Events the main menu shows (active, or ended but still within visible_after_end_days).
## Ordered by `priority` (higher first, default 0; ties keep file order), so the newest event opens first.
static func visible(profile: ProfileStore, at: int = -1, build: int = -1) -> Array:
	var out = []
	for e in all(profile):
		if not _build_ok(e, build):
			continue
		var s = status(profile, e, at)
		if s["phase"] in ["active", "ended"]:
			out.append(e)
	var idx = {}
	for i in out.size():
		idx[str(out[i]["id"])] = i
	out.sort_custom(func(a, b):
		var pa = int(a.get("priority", 0))
		var pb = int(b.get("priority", 0))
		return pa > pb if pa != pb else int(idx[str(a["id"])]) < int(idx[str(b["id"])]))
	return out


static func has_claimable(profile: ProfileStore, at: int = -1) -> bool:
	for e in visible(profile, at):
		if bool(status(profile, e, at)["can_claim"]) or choice_pending(profile, str(e["id"])) \
				or EventQuests.claimable_count(profile, e, at) > 0:
			return true
	return false


static func _build_ok(ev: Dictionary, build: int) -> bool:
	if build < 0:
		build = int(Updater.local_version()["build"])
	if ev.has("min_build") and build < int(ev["min_build"]):
		return false
	if ev.has("max_build") and build > int(ev["max_build"]):
		return false
	return true


# ----------------------------------------------------------------------------- rewards

static func item_label(it: Dictionary) -> String:
	match str(it.get("type", "")):
		"gold":
			return "旧印 ×%d" % int(it.get("amount", 0))
		"essence":
			return "精粹 ×%d" % int(it.get("amount", 0))
		"xp":
			return "经验 ×%d" % int(it.get("amount", 0))
		"hero_coupon":
			return "英雄折扣券 -%d%%" % int(it.get("pct", 0))
		"hero_choice":
			return "联动英雄三选一"
	return "未知奖励"


static func reward_of(ev: Dictionary, day: int) -> Dictionary:
	for r in ev.get("rewards", []):
		if int(r.get("day", 0)) == day:
			return r
	return {}


static func reward_text(r: Dictionary) -> String:
	var parts = []
	for it in r.get("items", []):
		parts.append(item_label(it))
	return "，".join(parts)


static func icon_path(r: Dictionary) -> String:
	var ic = str(r.get("icon", "day%d" % int(r.get("day", 1))))
	if not ICONS.has(ic):
		ic = "day%d" % clampi(int(r.get("day", 1)), 1, 7)
	return ICON_DIR + ic + ".png"


## Claims the next day's reward. Idempotent per UTC day. Returns {ok, day, granted:{gold,essence,xp,coupon}, summary_mail}
## or {ok: false, error: unknown_event|upcoming|ended|all_claimed|wait_next_day|save_failed}.
static func claim(profile: ProfileStore, id: String, at: int = -1) -> Dictionary:
	var ev = find(profile, id)
	if ev.is_empty():
		return {"ok": false, "error": "unknown_event"}
	var st = status(profile, ev, at)
	if not bool(st["can_claim"]):
		return {"ok": false, "error": str(st["reason"])}
	var t = int(st["now"])
	var snapshot = profile.data.duplicate(true)
	var day = int(st["next_day"])
	var granted = {"gold": 0, "essence": 0, "xp": 0, "coupon": 0, "hero_choice": false}
	for it in reward_of(ev, day).get("items", []):
		var ty = str(it.get("type", ""))
		match ty:
			"gold", "essence", "xp":
				granted[ty] += int(it.get("amount", 0))
			"hero_coupon":
				granted["coupon"] = maxi(int(granted["coupon"]), int(it.get("pct", 0)))
			"hero_choice":
				if str(ev.get("source", "")) != "remote":
					granted["hero_choice"] = true
	profile.data["gold"] = profile.gold() + int(granted["gold"])
	profile.data["essence"] = profile.essence() + int(granted["essence"])
	profile.data["xp"] = profile.xp_total() + int(granted["xp"])
	var b = _block(profile)
	if int(granted["coupon"]) > 0:
		(b["coupons"] as Array).append({"event": id, "pct": int(granted["coupon"]), "used": false, "day": day})
	var s = _state(profile, id)
	if bool(granted["hero_choice"]):
		s["choice"] = {"pending": true, "hero": "", "gold": 0, "day": day}
	if int(s["start"]) <= 0:
		s["start"] = int(window(profile, ev, t)["start"]) if int(ev.get("relative_days", 0)) > 0 else t
	(s["claimed"] as Array).append(day)
	s["last_claim"] = t
	b["last_seen"] = t
	var mail = false
	if day >= days_of(ev):
		mail = _deliver_done_mail(profile, ev, t)
	if not profile.save():
		profile.data = snapshot
		return {"ok": false, "error": "save_failed"}
	profile.changed.emit()
	return {"ok": true, "day": day, "granted": granted, "summary_mail": mail}


## Totals of every claimed day: {gold, essence, xp, coupon_pct}.
static func totals(profile: ProfileStore, ev: Dictionary) -> Dictionary:
	var out = {"gold": 0, "essence": 0, "xp": 0, "coupon_pct": 0, "hero_choice": false}
	for d in claimed_days(profile, str(ev["id"])):
		for it in reward_of(ev, int(d)).get("items", []):
			var ty = str(it.get("type", ""))
			if ty == "hero_choice":
				out["hero_choice"] = true
			elif ty == "hero_coupon":
				out["coupon_pct"] = maxi(int(out["coupon_pct"]), int(it.get("pct", 0)))
			elif out.has(ty):
				out[ty] += int(it.get("amount", 0))
	return out


static func _deliver_done_mail(profile: ProfileStore, ev: Dictionary, t: int) -> bool:
	var tt = totals(profile, ev)
	var lines = []
	for k in [["gold", "旧印"], ["essence", "精粹"], ["xp", "经验"]]:
		if int(tt[k[0]]) > 0:
			lines.append("%s ×%d" % [k[1], int(tt[k[0]])])
	if int(tt["coupon_pct"]) > 0:
		lines.append("英雄折扣券 -%d%%" % int(tt["coupon_pct"]))
	if bool(tt["hero_choice"]):
		lines.append("联动英雄三选一（在活动页选择）")
	var m: Dictionary = ev.get("mail_done", {}) if ev.get("mail_done") is Dictionary else {}
	var title = str(m.get("title", "%s签到完成" % str(ev.get("title", "活动"))))
	var body = str(m.get("body", "签到已全部完成，累计获得：\n{summary}")).replace("{summary}", "\n".join(lines))
	var r = Mailbox.deliver(profile, {"id": "event-%s-done" % str(ev["id"]), "title": title, "body": body,
		"sender": str(m.get("sender", "魔王城运营")), "time": t, "expire_days": int(m.get("expire_days", 0)), "rewards": []}, "system", false, t)
	return bool(r["ok"])


# ----------------------------------------------------------------------------- launch / announce

## Once per launch: records the clock, anchors relative events, and delivers the opening mail (once ever per event id).
## Returns the delivered mail ids.
static func on_launch(profile: ProfileStore, at: int = -1, build: int = -1) -> Array:
	var t = effective_now(profile, at)
	var b = _block(profile)
	var out = []
	var dirty = t > int(b["last_seen"])
	b["last_seen"] = maxi(t, int(b["last_seen"]))
	for ev in all(profile):
		if not _build_ok(ev, build):
			continue
		var s = _state(profile, str(ev["id"]))
		var st = status(profile, ev, t)
		if int(ev.get("relative_days", 0)) > 0 and int(s["start"]) <= 0 and st["phase"] == "active":
			s["start"] = t
			dirty = true
		if st["phase"] != "active":
			continue
		var m: Dictionary = ev.get("mail_open", {}) if ev.get("mail_open") is Dictionary else {}
		var title = str(m.get("title", "%s联动开启" % str(ev.get("title", "活动"))))
		var body = str(m.get("body", "%s\n\n%s" % [str(ev.get("banner_text", "")), str(ev.get("info", ""))]))
		var r = Mailbox.deliver(profile, {"id": "event-%s-open" % str(ev["id"]), "title": title, "body": body,
			"sender": str(m.get("sender", "魔王城运营")), "time": t, "expire_days": int(m.get("expire_days", 0)), "rewards": []}, "system", false, t)
		if bool(r["ok"]):
			out.append(str(r["id"]))
			dirty = true
	if dirty:
		profile.save()
		profile.changed.emit()
	return out


# ----------------------------------------------------------------------------- featured heroes / coupons

## [{id (resolved roster id or ""), name, cls, live, price (gold now, with coupon), base_price, coupon_pct, owned}].
## Heroes are validated lazily: an event hero without roster data shows as 未上线 (live = false).
static func featured(profile: ProfileStore, ev: Dictionary) -> Array:
	var out = []
	for f in ev.get("featured", []):
		var rid = ""
		for cand in f.get("ids", []):
			if not MetaData.hero(str(cand)).is_empty():
				rid = str(cand)
				break
		var e = {"id": rid, "name": str(f.get("name", rid)), "cls": str(f.get("cls", "")), "live": rid != "", "price": 0, "base_price": 0,
			"coupon_pct": 0, "owned": false}
		if rid != "":
			e["name"] = MetaData.hero_name(rid)
			if MetaData.hero(rid).has("short_name"):   # crossover heroes: 凯恩（AEGIS） fits the card, 凯恩·沃克（AEGIS） does not
				e["short"] = str(MetaData.hero(rid)["short_name"])
			e["base_price"] = MetaData.hero_price(rid)
			e["price"] = profile.hero_price(rid) if profile != null else int(e["base_price"])
			e["coupon_pct"] = coupon_pct(profile, rid) if profile != null else 0
			e["owned"] = profile != null and profile.owns(rid)
		out.append(e)
	return out


## Gold price override of a featured hero while its (shipped) event is running; -1 = none. Uses the real clock.
static func price_override(hero_id: String) -> int:
	var t = real_now()
	for ev in _shipped():
		if not bool(ev.get("enabled", true)) or int(ev.get("relative_days", 0)) > 0:
			continue
		var st = Mailbox.parse_time(ev.get("start", 0))
		var en = Mailbox.parse_time(ev.get("end", 0))
		if st > t or (en > 0 and t >= en):
			continue
		for f in ev.get("featured", []):
			if f.get("price_override") != null and (f.get("ids", []) as Array).has(hero_id):
				return int(f["price_override"])
	return -1


static func _is_featured_of(ev: Dictionary, hero_id: String) -> bool:
	for f in ev.get("featured", []):
		if (f.get("ids", []) as Array).has(hero_id):
			return true
	return false


## Best unused coupon % that applies to `hero_id` (a featured hero of the coupon's event); 0 = none.
static func coupon_pct(profile: ProfileStore, hero_id: String) -> int:
	var best = 0
	for c in _block(profile)["coupons"]:
		if bool(c.get("used", false)):
			continue
		var ev = find(profile, str(c.get("event", "")))
		if not ev.is_empty() and _is_featured_of(ev, hero_id):
			best = maxi(best, int(c.get("pct", 0)))
	return best


static func coupons_left(profile: ProfileStore) -> int:
	var n = 0
	for c in _block(profile)["coupons"]:
		if not bool(c.get("used", false)):
			n += 1
	return n


## Marks the best coupon for `hero_id` used (no save: ProfileStore.buy_hero saves). Returns its pct.
static func consume_coupon(profile: ProfileStore, hero_id: String) -> int:
	var best = null
	for c in _block(profile)["coupons"]:
		if bool(c.get("used", false)):
			continue
		var ev = find(profile, str(c.get("event", "")))
		if not ev.is_empty() and _is_featured_of(ev, hero_id) and (best == null or int(c["pct"]) > int(best["pct"])):
			best = c
	if best == null:
		return 0
	best["used"] = true
	return int(best["pct"])


# ----------------------------------------------------------------------------- hero choice (三选一)

## The event's hero choice: {pending (claimed, not chosen yet), hero (chosen id or ""), gold (fallback paid), day}; {} = none.
static func choice_state(profile: ProfileStore, id: String) -> Dictionary:
	var c = _state(profile, id).get("choice")
	return c if c is Dictionary else {}


static func choice_pending(profile: ProfileStore, id: String) -> bool:
	return bool(choice_state(profile, id).get("pending", false))


## Featured heroes the player can pick: live in the roster and not owned yet (featured() entries).
static func choice_options(profile: ProfileStore, ev: Dictionary) -> Array:
	var out = []
	for f in featured(profile, ev):
		if bool(f["live"]) and not bool(f["owned"]):
			out.append(f)
	return out


## 旧印 given instead when no featured hero can be picked (all owned): hero_choice item `fallback_gold`, default 3000.
static func choice_fallback_gold(ev: Dictionary) -> int:
	for r in ev.get("rewards", []):
		for it in r.get("items", []):
			if str(it.get("type", "")) == "hero_choice":
				return int(it.get("fallback_gold", 3000))
	return 3000


## Resolves a pending hero choice. `hero_id` must be one of choice_options(); pass "" only when there are no options
## (then the fallback 旧印 is paid). Works after the event ended (like a coupon). One atomic save.
## Returns {ok, hero, gold} or {ok: false, error: unknown_event|no_choice|bad_hero|save_failed}.
static func choose_hero(profile: ProfileStore, id: String, hero_id: String) -> Dictionary:
	var ev = find(profile, id)
	if ev.is_empty():
		return {"ok": false, "error": "unknown_event"}
	if not choice_pending(profile, id):
		return {"ok": false, "error": "no_choice"}
	var opts = choice_options(profile, ev)
	var ids = []
	for o in opts:
		ids.append(str(o["id"]))
	var snapshot = profile.data.duplicate(true)
	var c = choice_state(profile, id)
	var gold = 0
	if hero_id == "":
		if not ids.is_empty():
			return {"ok": false, "error": "bad_hero"}
		gold = choice_fallback_gold(ev)
		profile.data["gold"] = profile.gold() + gold
	else:
		if not ids.has(hero_id):
			return {"ok": false, "error": "bad_hero"}
		(profile.data["heroes"] as Array).append(hero_id)
	c["pending"] = false
	c["hero"] = hero_id
	c["gold"] = gold
	if not profile.save():
		profile.data = snapshot
		return {"ok": false, "error": "save_failed"}
	profile.changed.emit()
	return {"ok": true, "hero": hero_id, "gold": gold}


# ----------------------------------------------------------------------------- remote override

static func _fail(id: String, reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "id": id}


## Validates one manifest event. Currency rewards only, within caps(); returns {ok, event} or {ok: false, reason, id}.
static func sanitize_remote(raw, at: int = -1) -> Dictionary:
	if not (raw is Dictionary):
		return _fail("", "not a dictionary")
	var c = caps()
	var id = str(raw.get("id", "")).strip_edges()
	var re = RegEx.new()
	re.compile("^[A-Za-z0-9_.:\\-]{1,48}$")
	if re.search(id) == null:
		return _fail(id.left(48), "bad id")
	var base: Dictionary = {}
	for e in _shipped():
		if str(e["id"]) == id:
			base = e
	var title = str(raw.get("title", base.get("title", ""))).strip_edges().left(24)
	if title == "":
		return _fail(id, "empty title")
	var ev = {"id": id, "enabled": bool(raw.get("enabled", true)), "title": title, "source": "remote"}
	if not bool(ev["enabled"]):
		return {"ok": true, "event": ev}
	ev["subtitle"] = str(raw.get("subtitle", base.get("subtitle", ""))).strip_edges().left(24)
	ev["banner_text"] = str(raw.get("banner_text", base.get("banner_text", ""))).strip_edges().left(120)
	ev["info"] = str(raw.get("info", base.get("info", ""))).strip_edges().left(600)
	ev["banner"] = str(base.get("banner", ICON_DIR + "banner_ancient.jpg"))
	var rel = int(raw.get("relative_days", 0))
	if rel > 0:
		ev["relative_days"] = clampi(rel, 1, 90)
	else:
		var st = Mailbox.parse_time(raw.get("start", -1))
		var en = Mailbox.parse_time(raw.get("end", -1))
		if st <= 0 or en <= st:
			return _fail(id, "bad start/end")
		ev["start"] = int(st)
		ev["end"] = int(en)
	ev["visible_after_end_days"] = clampi(int(raw.get("visible_after_end_days", 3)), 0, 14)
	for k in ["min_build", "max_build"]:
		if raw.has(k):
			ev[k] = int(raw[k])
	var feats = []
	var fr = raw.get("featured", [])
	if not (fr is Array):
		return _fail(id, "featured not an array")
	for f in fr:
		if feats.size() >= int(c.get("max_featured", 6)):
			break
		if not (f is Dictionary):
			return _fail(id, "bad featured entry")
		var ids = []
		for hid in (f.get("ids", [f.get("id", "")]) as Array):
			if re.search(str(hid)) == null:
				return _fail(id, "bad hero id")
			ids.append(str(hid))
		if ids.is_empty():
			return _fail(id, "bad hero id")
		feats.append({"ids": ids, "name": str(f.get("name", ids[0])).left(12), "cls": str(f.get("cls", "")).left(16), "price_override": null})
	ev["featured"] = feats
	var rw = raw.get("rewards", [])
	if not (rw is Array) or (rw as Array).is_empty() or (rw as Array).size() > int(c.get("max_days", 14)):
		return _fail(id, "bad reward count")
	var days = []
	var total_gold = 0
	var coupons = 0
	var d = 0
	for r in rw:
		d += 1
		if not (r is Dictionary) or not (r.get("items") is Array) or (r["items"] as Array).is_empty() or (r["items"] as Array).size() > 4:
			return _fail(id, "bad reward day %d" % d)
		var items = []
		for it in r["items"]:
			if not (it is Dictionary):
				return _fail(id, "bad item")
			var ty = str(it.get("type", ""))
			if not ITEM_TYPES.has(ty):
				return _fail(id, "reward type %s not allowed" % ty.left(20))
			if ty == "hero_coupon":
				coupons += 1
				var pct = int(it.get("pct", 0))
				if pct <= 0 or coupons > 1:
					return _fail(id, "bad coupon")
				items.append({"type": ty, "pct": mini(pct, int(c.get("coupon_pct", 0)))})
				if int(c.get("coupon_pct", 0)) <= 0:
					return _fail(id, "coupons disabled")
			else:
				var amt = int(it.get("amount", 0))
				if amt <= 0:
					return _fail(id, "bad amount")
				amt = mini(amt, int(c.get(ty, 0)))
				if amt <= 0:
					return _fail(id, "amount capped to zero")
				if ty == "gold":
					total_gold += amt
				items.append({"type": ty, "amount": amt})
		days.append({"day": d, "label": str(r.get("label", "第%d天奖励" % d)).left(10), "icon": "day%d" % clampi(d, 1, 7), "items": items})
	if total_gold > int(c.get("max_total_gold", 0)):
		return _fail(id, "total gold over cap")
	ev["rewards"] = days
	for k in ["mail_open", "mail_done"]:
		if base.get(k) is Dictionary:
			ev[k] = base[k]
	return {"ok": true, "event": ev}


## Merges the manifest `events` array into the profile (replaces earlier remote events; shipped ones are overridden by id).
## Returns {added: [ids], rejected: [{id, reason}], skipped: [ids]}; never throws. Offline launches keep the stored copy.
static func merge_remote(profile: ProfileStore, raw_events, build: int = -1, at: int = -1) -> Dictionary:
	var res = {"added": [], "rejected": [], "skipped": []}
	if not (raw_events is Array):
		return res
	if build < 0:
		build = int(Updater.local_version()["build"])
	var keep = []
	var n = 0
	for raw in raw_events:
		n += 1
		if n > int(caps().get("max_events", 4)):
			break
		var s = sanitize_remote(raw, at)
		if not bool(s["ok"]):
			res["rejected"].append({"id": str(s.get("id", "")), "reason": str(s["reason"])})
			continue
		var ev: Dictionary = s["event"]
		if not _build_ok(ev, build):
			res["skipped"].append(str(ev["id"]))
			continue
		keep.append(ev)
		res["added"].append(str(ev["id"]))
	if (res["added"] as Array).is_empty():
		return res
	_block(profile)["remote"] = keep
	on_launch(profile, at, build)   # opening mail of newly enabled events, then save
	profile.save()
	profile.changed.emit()
	return res


# ----------------------------------------------------------------------------- display helpers

## "3天 04:12:09" / "04:12:09".
static func fmt_countdown(sec: int) -> String:
	if sec < 0:
		return "长期"
	var d = int(sec / DAY)
	var r = sec % DAY
	var hms = "%02d:%02d:%02d" % [int(r / 3600), int((r % 3600) / 60), r % 60]
	return "%d天 %s" % [d, hms] if d > 0 else hms
