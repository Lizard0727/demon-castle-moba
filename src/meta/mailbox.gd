class_name Mailbox
extends RefCounted
## 信箱 (docs/mailbox.md): mails live in the profile (`data["mailbox"]`), so they share its atomic save. Pure logic on a
## ProfileStore, no scene dependencies; all numbers and mail texts are in assets/data/mail_config.json.
##
## Mail = {id, title, body, sender, time, expires (0 = never), read, claimed, source ("system" | "remote"),
##         rewards: [{type: "gold"|"essence"|"xp", amount} | {type: "hero_pick_box", count}], picked: [hero ids], granted: {}}
## Delivery is deduplicated by id forever (`mailbox.delivered`), even after the mail was deleted.
## Claiming is all-or-nothing: grants + `claimed = true` are saved in one atomic write (ProfileStore.save).

const CONFIG_PATH := "res://assets/data/mail_config.json"
const REWARD_TYPES := ["gold", "essence", "xp", "hero_pick_box"]
const DAY := 86400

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


static func now() -> int:
	return int(Time.get_unix_time_from_system())


# ----------------------------------------------------------------------------- storage helpers

static func _box(profile: ProfileStore) -> Dictionary:
	var b = profile.data.get("mailbox")
	if not (b is Dictionary):
		b = {}
		profile.data["mailbox"] = b
	if not (b.get("mails") is Array):
		b["mails"] = []
	if not (b.get("delivered") is Array):
		b["delivered"] = []
	return b


## All stored mails (live array, oldest first). Use `list()` for the display order.
static func mails(profile: ProfileStore) -> Array:
	return _box(profile)["mails"]


static func find(profile: ProfileStore, id: String) -> Dictionary:
	for m in mails(profile):
		if str(m.get("id", "")) == id:
			return m
	return {}


static func was_delivered(profile: ProfileStore, id: String) -> bool:
	return (_box(profile)["delivered"] as Array).has(id)


static func expired(m: Dictionary, at: int = -1) -> bool:
	var e = int(m.get("expires", 0))
	return e > 0 and e <= (now() if at < 0 else at)


## Mails newest first, expired ones removed (saved when something was removed).
static func list(profile: ProfileStore, at: int = -1) -> Array:
	purge_expired(profile, at)
	var out = mails(profile).duplicate()
	out.sort_custom(func(a, b): return int(a.get("time", 0)) > int(b.get("time", 0)))   # stable enough: equal times keep order
	return out


## Removes expired mails. Returns how many were dropped.
static func purge_expired(profile: ProfileStore, at: int = -1) -> int:
	var arr: Array = mails(profile)
	var keep = []
	for m in arr:
		if not expired(m, at):
			keep.append(m)
	var n = arr.size() - keep.size()
	if n > 0:
		_box(profile)["mails"] = keep
		profile.save()
		profile.changed.emit()
	return n


static func has_rewards(m: Dictionary) -> bool:
	return not (m.get("rewards", []) as Array).is_empty()


## Attachment still waiting to be claimed.
static func is_pending(m: Dictionary) -> bool:
	return has_rewards(m) and not bool(m.get("claimed", false))


static func is_deletable(m: Dictionary) -> bool:
	if not bool(m.get("read", false)):
		return false
	return not is_pending(m)


static func unread_count(profile: ProfileStore) -> int:
	var n = 0
	for m in mails(profile):
		if not bool(m.get("read", false)) and not expired(m):
			n += 1
	return n


static func pending_count(profile: ProfileStore) -> int:
	var n = 0
	for m in mails(profile):
		if is_pending(m) and not expired(m):
			n += 1
	return n


## Number on the main-menu badge: mails that are unread or still hold an unclaimed attachment.
static func badge_count(profile: ProfileStore) -> int:
	var n = 0
	for m in mails(profile):
		if expired(m):
			continue
		if not bool(m.get("read", false)) or is_pending(m):
			n += 1
	return n


# ----------------------------------------------------------------------------- reward helpers

static func pick_box_of(m: Dictionary) -> Dictionary:
	for r in m.get("rewards", []):
		if str(r.get("type", "")) == "hero_pick_box":
			return r
	return {}


## Heroes of the whole roster (incl. ext) the player does not own yet, in roster order.
static func missing_heroes(profile: ProfileStore) -> Array:
	var out = []
	for id in MetaData.hero_ids():
		if not profile.owns(id):
			out.append(id)
	return out


## {count, need, fallback_count, fallback_amount, currency}: what claiming the pick box of `m` asks for right now.
## need = heroes to pick (min(count, missing)); the rest of the box is paid in currency.
static func pick_plan(profile: ProfileStore, m: Dictionary) -> Dictionary:
	var box = pick_box_of(m)
	if box.is_empty():
		return {"count": 0, "need": 0, "fallback_count": 0, "fallback_amount": 0, "currency": ""}
	var count = int(box.get("count", 0))
	var need = mini(count, missing_heroes(profile).size())
	var fb = (cfg().get("pick_box", {}) as Dictionary).get("fallback", {})
	var per = int(fb.get("amount_per_hero", 0))
	if per <= 0:
		per = int(MetaData.config().get("default_price", 1350))
	var cur = str(fb.get("currency", "gold"))
	if cur != "gold" and cur != "essence":
		cur = "gold"
	return {"count": count, "need": need, "fallback_count": count - need, "fallback_amount": (count - need) * per, "currency": cur}


static func reward_label(r: Dictionary) -> String:
	match str(r.get("type", "")):
		"gold":
			return "旧印 ×%d" % int(r.get("amount", 0))
		"essence":
			return "精粹 ×%d" % int(r.get("amount", 0))
		"xp":
			return "经验 ×%d" % int(r.get("amount", 0))
		"hero_pick_box":
			return "英雄任选箱（任选 %d 位）" % int(r.get("count", 0))
	return "未知奖励"


# ----------------------------------------------------------------------------- validation

## Parses "expires" values: unix number, or "YYYY-MM-DD" / "YYYY-MM-DDTHH:MM:SS" (UTC). -1 = unusable.
static func parse_time(v) -> int:
	if v is float or v is int:
		return int(v)
	if v is String and v != "":
		var s = (v as String).strip_edges().replace(" ", "T")
		if s.length() == 10:
			s += "T00:00:00"
		var t = Time.get_unix_time_from_datetime_string(s)
		if t > 0:
			return int(t)
	return -1


static func _fill(text: String, vars: Dictionary) -> String:
	var s = text
	for k in vars.keys():
		s = s.replace("{%s}" % k, str(vars[k]))
	return s


## Validates and normalises a raw mail from `source` ("system" = shipped config, "remote" = manifest).
## Returns {ok: true, mail} or {ok: false, reason}. Remote mails may only carry whitelisted reward types.
static func sanitize(raw, source: String, at: int = -1) -> Dictionary:
	var t = now() if at < 0 else at
	if not (raw is Dictionary):
		return {"ok": false, "reason": "not a dictionary"}
	var c = cfg()
	var remote = source == "remote"
	var rc: Dictionary = c.get("remote", {})
	var id = str(raw.get("id", "")).strip_edges()
	var re = RegEx.new()
	re.compile("^[A-Za-z0-9_.:\\-]{1,64}$")
	if re.search(id) == null:
		return {"ok": false, "reason": "bad id", "id": id.left(64)}
	var title = str(raw.get("title", "")).strip_edges().left(int(c.get("title_max", 40)))
	if title == "":
		return {"ok": false, "reason": "empty title", "id": id}
	var body = str(raw.get("body", "")).strip_edges().left(int(c.get("body_max", 1000)))
	var sender = str(raw.get("sender", "系统")).strip_edges().left(20)
	if sender == "":
		sender = "系统"
	var max_att = int(rc.get("max_attachments", 3)) if remote else int(c.get("max_attachments", 6))
	var allowed: Dictionary = rc.get("allowed_rewards", {})
	var rewards = []
	var raw_rewards = raw.get("rewards", [])
	if not (raw_rewards is Array):
		return {"ok": false, "reason": "rewards not an array", "id": id}
	var boxes = 0
	for r in raw_rewards:
		if not (r is Dictionary):
			return {"ok": false, "reason": "bad reward", "id": id}
		var ty = str(r.get("type", ""))
		if not REWARD_TYPES.has(ty):
			return {"ok": false, "reason": "unknown reward type %s" % ty.left(24), "id": id}
		var rule: Dictionary = {}
		if remote:
			rule = allowed.get(ty, {}) if allowed.get(ty) is Dictionary else {}
			if not bool(rule.get("enabled", false)):
				return {"ok": false, "reason": "reward type %s not allowed" % ty, "id": id}
		if rewards.size() >= max_att:
			continue   # attachment cap: extra attachments are dropped
		if ty == "hero_pick_box":
			boxes += 1
			if boxes > 1:
				return {"ok": false, "reason": "more than one hero_pick_box", "id": id}
			var cap = int(rule.get("max_count", 99)) if remote else int((c.get("pick_box", {}) as Dictionary).get("max_count", 5))
			var n = clampi(int(r.get("count", (c.get("pick_box", {}) as Dictionary).get("default_count", 3))), 1, maxi(cap, 1))
			rewards.append({"type": ty, "count": n})
		else:
			var amt = int(r.get("amount", 0))
			if amt <= 0:
				return {"ok": false, "reason": "bad amount", "id": id}
			if remote:
				amt = mini(amt, int(rule.get("max_amount", 0)))
			amt = mini(amt, 1000000)
			if amt <= 0:
				return {"ok": false, "reason": "amount capped to zero", "id": id}
			rewards.append({"type": ty, "amount": amt})
	var sent = parse_time(raw.get("time", raw.get("date", -1)))
	if sent <= 0 or sent > t:
		sent = t
	var expires = 0
	if raw.has("expires"):
		expires = parse_time(raw["expires"])
		if expires < 0:
			expires = 0
	elif raw.has("expire_days"):
		expires = sent + int(raw["expire_days"]) * DAY if int(raw["expire_days"]) > 0 else 0
	if remote:
		var maxe = t + int(rc.get("max_expire_days", 180)) * DAY
		if expires <= 0:
			expires = sent + int(rc.get("default_expire_days", 60)) * DAY
		expires = mini(expires, maxe)
	return {"ok": true, "mail": {"id": id, "title": title, "body": body, "sender": sender, "time": sent, "expires": maxi(expires, 0),
		"read": false, "claimed": false, "source": source, "rewards": rewards, "picked": []}}


# ----------------------------------------------------------------------------- delivery

## Puts a validated mail into the mailbox unless its id was delivered before. Returns {ok, reason}; saves unless `save` is false.
static func deliver(profile: ProfileStore, raw, source: String = "system", save: bool = true, at: int = -1) -> Dictionary:
	var s = sanitize(raw, source, at)
	if not bool(s["ok"]):
		return s
	var m: Dictionary = s["mail"]
	var b = _box(profile)
	if (b["delivered"] as Array).has(m["id"]):
		return {"ok": false, "reason": "duplicate", "id": m["id"]}
	if expired(m, at):
		return {"ok": false, "reason": "expired", "id": m["id"]}
	var arr: Array = b["mails"]
	var cap = int(cfg().get("max_mails", 60))
	while arr.size() >= cap:
		var drop = -1
		for i in range(arr.size()):   # oldest finished mail first
			if is_deletable(arr[i]):
				drop = i
				break
		if drop < 0:
			if source == "remote":
				return {"ok": false, "reason": "mailbox full", "id": m["id"]}
			drop = 0   # system mails (update compensation) push out the oldest mail
		arr.remove_at(drop)
	arr.append(m)
	var dl: Array = b["delivered"]
	dl.append(m["id"])
	var dcap = int(cfg().get("delivered_cap", 1000))
	while dl.size() > dcap:
		dl.pop_front()
	if save:
		profile.save()
		profile.changed.emit()
	return {"ok": true, "id": m["id"]}


## Mail built from a template of mail_config.json plus overrides ({title, body, sender, rewards, expire_days, version, build}).
static func from_template(id: String, template: String, o: Dictionary, vars: Dictionary, at: int = -1) -> Dictionary:
	var tpl: Dictionary = (cfg().get("templates", {}) as Dictionary).get(template, {})
	var t = now() if at < 0 else at
	var days = int(o.get("expire_days", 0))
	var m = {"id": id, "title": _fill(str(o.get("title", tpl.get("title", "系统邮件"))), vars),
		"body": _fill(str(o.get("body", tpl.get("body", ""))), vars), "sender": str(o.get("sender", tpl.get("sender", "系统"))),
		"time": t, "rewards": (o.get("rewards", []) as Array).duplicate(true)}
	if days > 0:
		m["expires"] = t + days * DAY
	return m


## Called once when the game starts (MetaFlow). First-ever install: welcome mail only. Otherwise one update mail per
## release newer than profile.last_seen_build. Returns the delivered mail ids. `version` / `build` default to version.json.
static func on_launch(profile: ProfileStore, version: String = "", build: int = -1, at: int = -1) -> Array:
	var local = Updater.local_version()
	if build < 0:
		build = int(local["build"])
		version = str(local["version"])
	var t = now() if at < 0 else at
	var out = []
	var c = cfg()
	var changed = purge_expired(profile, t) > 0
	var last = int(profile.data.get("last_seen_build", -1))
	var was_fresh = profile.fresh_install
	profile.fresh_install = false
	if was_fresh:
		var w: Dictionary = c.get("welcome", {})
		if bool(w.get("enabled", false)):
			var r = deliver(profile, from_template("welcome", str(w.get("template", "welcome")), w, {"version": version, "build": build}, t), "system", false, t)
			if bool(r["ok"]):
				out.append("welcome")
		profile.data["last_seen_build"] = build
		changed = true
	elif build > last:
		var uc: Dictionary = c.get("update_compensation", {})
		if bool(uc.get("enabled", false)):
			var baseline = last if last >= 0 else build - 1   # pre-mailbox saves: only the current release
			var releases = (uc.get("releases", []) as Array).duplicate()
			releases.sort_custom(func(a, b): return int(a.get("build", 0)) < int(b.get("build", 0)))
			var have_current = false
			for rel in releases:
				var rb = int(rel.get("build", 0))
				if rb == build:
					have_current = true
				if rb <= baseline or rb > build or not bool(rel.get("enabled", true)):
					continue
				out.append_array(_deliver_release(profile, rel, str(rel.get("version", version)), rb, t))
			if not have_current and uc.get("default") is Dictionary and bool((uc["default"] as Dictionary).get("enabled", true)):
				out.append_array(_deliver_release(profile, uc["default"], version, build, t))
		profile.data["last_seen_build"] = build
		changed = true
	if changed or not out.is_empty():
		profile.save()
		profile.changed.emit()
	return out


static func release_mail_id(version: String, build: int) -> String:
	return "update-%s-%d" % [version, build]


static func _deliver_release(profile: ProfileStore, rel: Dictionary, version: String, build: int, t: int) -> Array:
	var id = release_mail_id(version, build)
	var m = from_template(id, str(rel.get("template", "update")), rel, {"version": version, "build": build}, t)
	var r = deliver(profile, m, "system", false, t)
	return [id] if bool(r["ok"]) else []


## Merges mails from the update manifest. Per mail: optional min_build / max_build (skipped silently outside the range),
## expires / expire_days, dedup by id, reward whitelist (mail_config.json "remote"). Never throws on bad input.
## Returns {added: [ids], rejected: [{id, reason}], skipped: [ids]}.
static func merge_remote(profile: ProfileStore, raw_mails, build: int = -1, at: int = -1) -> Dictionary:
	var res = {"added": [], "rejected": [], "skipped": []}
	var rc: Dictionary = cfg().get("remote", {})
	if not bool(rc.get("enabled", false)) or not (raw_mails is Array):
		return res
	if build < 0:
		build = int(Updater.local_version()["build"])
	var t = now() if at < 0 else at
	var n = 0
	for raw in raw_mails:
		n += 1
		if n > int(rc.get("max_per_fetch", 20)):
			break
		if raw is Dictionary:
			var rid = str(raw.get("id", ""))
			if raw.has("min_build") and build < int(raw["min_build"]):
				res["skipped"].append(rid)
				continue
			if raw.has("max_build") and build > int(raw["max_build"]):
				res["skipped"].append(rid)
				continue
		var r = deliver(profile, raw, "remote", false, t)
		if bool(r["ok"]):
			res["added"].append(r["id"])
		elif str(r["reason"]) in ["duplicate", "expired"]:
			res["skipped"].append(str(r.get("id", "")))
		else:
			res["rejected"].append({"id": str(r.get("id", "")), "reason": str(r["reason"])})
	if not (res["added"] as Array).is_empty():
		profile.save()
		profile.changed.emit()
	return res


# ----------------------------------------------------------------------------- read / delete

static func mark_read(profile: ProfileStore, id: String) -> bool:
	var m = find(profile, id)
	if m.is_empty():
		return false
	if not bool(m.get("read", false)):
		m["read"] = true
		profile.save()
		profile.changed.emit()
	return true


static func mark_all_read(profile: ProfileStore) -> int:
	var n = 0
	for m in mails(profile):
		if not bool(m.get("read", false)):
			m["read"] = true
			n += 1
	if n > 0:
		profile.save()
		profile.changed.emit()
	return n


## Deletes one mail that is read and has no unclaimed attachment. Returns {ok, error}.
static func delete(profile: ProfileStore, id: String) -> Dictionary:
	var m = find(profile, id)
	if m.is_empty():
		return {"ok": false, "error": "not_found"}
	if is_pending(m):
		return {"ok": false, "error": "unclaimed"}
	if not bool(m.get("read", false)):
		return {"ok": false, "error": "unread"}
	(_box(profile)["mails"] as Array).erase(m)
	profile.save()
	profile.changed.emit()
	return {"ok": true}


## Deletes every read mail that has no unclaimed attachment. Returns how many.
static func delete_done(profile: ProfileStore) -> int:
	var arr: Array = mails(profile)
	var keep = []
	for m in arr:
		if not is_deletable(m):
			keep.append(m)
	var n = arr.size() - keep.size()
	if n > 0:
		_box(profile)["mails"] = keep
		profile.save()
		profile.changed.emit()
	return n


# ----------------------------------------------------------------------------- claim

## Applies the grants of mail `m` to profile.data (no save). `picks` = hero ids for the pick box.
## Returns {ok: true, granted: {...}} or {ok: false, error, need?}.
static func _apply_claim(profile: ProfileStore, m: Dictionary, picks: Array, at: int) -> Dictionary:
	if bool(m.get("claimed", false)):
		return {"ok": false, "error": "already_claimed"}
	if expired(m, at):
		return {"ok": false, "error": "expired"}
	var plan = pick_plan(profile, m)
	var need = int(plan["need"])
	var missing = missing_heroes(profile)
	if picks.size() != need:
		return {"ok": false, "error": "need_pick", "need": need}
	var seen = {}
	for p in picks:
		if seen.has(str(p)) or not missing.has(str(p)):
			return {"ok": false, "error": "bad_pick", "need": need}
		seen[str(p)] = true
	var granted = {"gold": 0, "essence": 0, "xp": 0, "heroes": [], "fallback": {}}
	for r in m.get("rewards", []):
		match str(r.get("type", "")):
			"gold":
				granted["gold"] += int(r["amount"])
			"essence":
				granted["essence"] += int(r["amount"])
			"xp":
				granted["xp"] += int(r["amount"])
	if int(plan["fallback_count"]) > 0:
		granted["fallback"] = {"currency": plan["currency"], "amount": int(plan["fallback_amount"]), "heroes": int(plan["fallback_count"])}
		granted[str(plan["currency"])] += int(plan["fallback_amount"])
	for p in picks:
		(profile.data["heroes"] as Array).append(str(p))
		(granted["heroes"] as Array).append(str(p))
	profile.data["gold"] = profile.gold() + int(granted["gold"])
	profile.data["essence"] = profile.essence() + int(granted["essence"])
	profile.data["xp"] = profile.xp_total() + int(granted["xp"])
	m["claimed"] = true
	m["read"] = true
	m["picked"] = (granted["heroes"] as Array).duplicate()
	m["granted"] = granted
	m["claimed_at"] = at
	return {"ok": true, "granted": granted}


static func _commit(profile: ProfileStore, snapshot: Dictionary) -> bool:
	if profile.save():
		profile.changed.emit()
		return true
	profile.data = snapshot   # disk write failed: undo the grants so memory matches the save
	return false


## Claims the attachment of one mail. Pass the chosen hero ids for a hero_pick_box (exactly pick_plan().need of them).
## Idempotent: a claimed mail returns {ok: false, error: "already_claimed"} and grants nothing.
static func claim(profile: ProfileStore, id: String, picks: Array = [], at: int = -1) -> Dictionary:
	var t = now() if at < 0 else at
	var m = find(profile, id)
	if m.is_empty():
		return {"ok": false, "error": "not_found"}
	if not has_rewards(m):
		mark_read(profile, id)
		return {"ok": false, "error": "no_attachment"}
	var snapshot = profile.data.duplicate(true)
	var r = _apply_claim(profile, m, picks, t)
	if not bool(r["ok"]):
		return r
	if not _commit(profile, snapshot):
		return {"ok": false, "error": "save_failed"}
	return r


## Claims every mail that needs no hero picking in one atomic save. Boxes that still need a pick are left alone.
## Returns {claimed: n, gold, essence, xp, heroes: [], needs_pick: [ids]}.
static func claim_all(profile: ProfileStore, at: int = -1) -> Dictionary:
	var t = now() if at < 0 else at
	var out = {"claimed": 0, "gold": 0, "essence": 0, "xp": 0, "heroes": [], "needs_pick": []}
	var snapshot = profile.data.duplicate(true)
	for m in mails(profile):
		if not is_pending(m) or expired(m, t):
			continue
		var r = _apply_claim(profile, m, [], t)
		if not bool(r["ok"]):
			if str(r["error"]) in ["need_pick", "bad_pick"]:
				(out["needs_pick"] as Array).append(str(m["id"]))
			continue
		var g: Dictionary = r["granted"]
		out["claimed"] += 1
		for k in ["gold", "essence", "xp"]:
			out[k] += int(g[k])
	if int(out["claimed"]) > 0 and not _commit(profile, snapshot):
		return {"claimed": 0, "gold": 0, "essence": 0, "xp": 0, "heroes": [], "needs_pick": [], "error": "save_failed"}
	return out


# ----------------------------------------------------------------------------- display helpers

## "2026-12-12 09:30" in local time.
static func fmt_date(t: int, with_time: bool = true) -> String:
	var bias = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var dt = Time.get_datetime_dict_from_unix_time(t + bias)
	if not with_time:
		return "%04d-%02d-%02d" % [dt["year"], dt["month"], dt["day"]]
	return "%04d-%02d-%02d %02d:%02d" % [dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"]]


## "剩余 12 天" / "剩余 5 小时" / "永久保留".
static func fmt_left(expires: int, at: int = -1) -> String:
	if expires <= 0:
		return "永久保留"
	var left = expires - (now() if at < 0 else at)
	if left >= DAY:
		return "剩余 %d 天" % int(left / DAY)
	if left >= 3600:
		return "剩余 %d 小时" % int(left / 3600)
	return "剩余不足 1 小时"
